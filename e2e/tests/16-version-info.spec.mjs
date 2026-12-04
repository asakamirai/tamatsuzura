import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getBaseUrl,
  loginOrRegisterShared,
  openApp,
} from '../helpers/live.mjs';

async function openDisplaySettingsOnViewport(page) {
  const bar = page.locator('.tt-display-settings-bar');
  if (await bar.isVisible().catch(() => false)) {
    return;
  }
  const menuBtn = page.locator('.tt-header').getByRole('button', { name: 'メニュー' });
  if (await menuBtn.isVisible().catch(() => false)) {
    await menuBtn.click();
  }
  await page.locator('.tt-header').getByRole('button', { name: '表示' }).click();
  await bar.waitFor({ state: 'visible', timeout: 10_000 });
}

test.describe('MT-52: Version Info Modal, Client/Server Comparison, and SW Diagnostics (M38)', () => {
  test('protects /api/system/version, displays client/SW diagnostics before and after login, detects version mismatch, runs manual SW check, and fits narrow mobile viewport', async ({
    page,
  }) => {
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();

    // 1. Unauthenticated /api/system/version must return 401; /api/health must not expose commit/deploy details
    const unauthVer = await api.request('GET', '/api/system/version');
    expect(unauthVer.status).toBe(401);
    expect(unauthVer.json?.error).toBe('unauthorized');

    const health = await api.request('GET', '/api/health');
    expect(health.status).toBe(200);
    expect(health.json).toEqual({
      status: 'ok',
      registration_enabled: expect.any(Boolean),
    });

    // Track whether browser calls /api/system/version while unauthenticated
    const versionApiRequests = [];
    page.on('request', (req) => {
      if (new URL(req.url()).pathname.endsWith('/api/system/version')) {
        versionApiRequests.push(req.method());
      }
    });

    await openApp(page);

    // Read embedded meta values from the loaded index.html
    const clientMeta = await page.evaluate(() => {
      const read = (name) => {
        const el = document.querySelector(`meta[name="${name}"]`);
        return el ? (el.getAttribute('content') || '').trim() : '';
      };
      return {
        commit: read('tamatsuzura-client-commit'),
        cacheVersion: read('tamatsuzura-cache-version'),
        builtAt: read('tamatsuzura-client-built-at'),
      };
    });
    expect(clientMeta.commit.length).toBeGreaterThan(0);
    expect(clientMeta.cacheVersion.length).toBeGreaterThan(0);

    // 2. While unauthenticated, open Display Settings -> Version Info modal
    await openDisplaySettingsOnViewport(page);
    const triggerBtn = page.locator('.tt-display-settings-bar .tt-version-trigger-btn');
    await expect(triggerBtn).toBeVisible();
    await triggerBtn.click();

    const modal = page.locator('.tt-version-modal');
    await expect(modal).toBeVisible({ timeout: 10_000 });
    await expect(modal).toContainText('クライアント（動作中）');
    await expect(modal).toContainText(clientMeta.commit);
    await expect(modal).toContainText(clientMeta.cacheVersion);
    await expect(modal).toContainText('サーバ（接続先）');
    await expect(modal).toContainText('ログイン後にオンライン状態で確認できます。');
    await expect(modal).toContainText('Service Worker / 更新状態');

    // No unauthenticated /api/system/version request should have been sent by the browser
    expect(versionApiRequests).toEqual([]);

    // Trigger manual SW update check and confirm a structured status message appears without errors
    const checkSwBtn = modal.locator('.tt-version-sw-check-btn');
    await expect(checkSwBtn).toBeVisible();
    await checkSwBtn.click();
    const swOutcome = modal.locator('.tt-version-sw-outcome');
    await expect(swOutcome).toBeVisible({ timeout: 10_000 });

    // Escape closes the modal cleanly
    await page.keyboard.press('Escape');
    await expect(modal).toBeHidden({ timeout: 5_000 });

    // 3. Log in and verify authenticated /api/system/version display + mismatch warning
    const { creds: alice } = await loginOrRegisterShared(page, api, 'm38a');
    if (!alice) {
      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
      test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
      return;
    }

    await openDisplaySettingsOnViewport(page);
    const verRespPromise = page.waitForResponse(
      (res) => new URL(res.url()).pathname.endsWith('/api/system/version') && res.request().method() === 'GET',
      { timeout: 15_000 }
    );
    await page.locator('.tt-display-settings-bar .tt-version-trigger-btn').click();
    const verResp = await verRespPromise;
    expect(verResp.status()).toBe(200);
    const verJson = await verResp.json();
    expect(verJson).toHaveProperty('commit');
    expect(verJson).toHaveProperty('commit_date');
    expect(verJson).toHaveProperty('built_at');
    expect(verJson).toHaveProperty('deployed_at');

    await expect(modal).toBeVisible({ timeout: 10_000 });
    await expect(modal).not.toContainText('ログイン後にオンライン状態で確認できます。');
    await expect(modal).not.toContainText('サーバ情報を取得中...');

    // Simulate server/client version mismatch via route interception on refresh
    const mismatchCommit = clientMeta.commit === 'deadbee' ? 'feedbac' : 'deadbee';
    const basePath = new URL(getBaseUrl() + '/').pathname.replace(/\/+$/, '');
    const versionRoutePattern = `**${basePath}/api/system/version`;
    await page.route(versionRoutePattern, async (route) => {
      await route.fulfill({
        status: 200,
        contentType: 'application/json; charset=utf-8',
        headers: {
          'Cache-Control': 'no-store',
        },
        body: JSON.stringify({
          commit: mismatchCommit,
          commit_date: '2026-12-04T12:15:56+09:00',
          built_at: '2026-12-04T03:20:00Z',
          deployed_at: '2026-12-04T03:25:00Z',
        }),
      });
    });

    try {
      await modal.locator('.tt-version-refresh-btn').click();
      const mismatchBanner = modal.locator('.tt-version-status-mismatch');
      await expect(mismatchBanner).toBeVisible({ timeout: 10_000 });
      await expect(mismatchBanner).toHaveAttribute('role', 'alert');
      await expect(modal).toContainText(mismatchCommit);
    } finally {
      await page.unroute(versionRoutePattern);
    }

    // Close via explicit Close button and also collapse Display Settings bar before switching to mobile
    await modal.locator('[data-modal-close="true"]').click();
    await expect(modal).toBeHidden({ timeout: 5_000 });
    await page.locator('.tt-header').getByRole('button', { name: '表示' }).click();
    await expect(page.locator('.tt-display-settings-bar')).toBeHidden({ timeout: 5_000 });

    // 4. Narrow mobile viewport (360x640): open via Menu -> Display -> Version Info and verify no overflow
    await page.setViewportSize({ width: 360, height: 640 });
    await page.waitForTimeout(200);
    const mobileMenuBtn = page.locator('.tt-header').getByRole('button', { name: 'メニュー' });
    await expect(mobileMenuBtn).toBeVisible({ timeout: 5_000 });
    await openDisplaySettingsOnViewport(page);
    const mobileVerRespPromise = page.waitForResponse(
      (res) => new URL(res.url()).pathname.endsWith('/api/system/version') && res.request().method() === 'GET',
      { timeout: 15_000 }
    );
    await page.locator('.tt-display-settings-bar .tt-version-trigger-btn').click();
    const mobileVerResp = await mobileVerRespPromise;
    expect(mobileVerResp.status()).toBe(200);
    await expect(modal).toBeVisible({ timeout: 10_000 });
    await expect(modal).not.toContainText('サーバ情報を取得中...');

    const mobileMetrics = await page.evaluate(() => {
      const m = document.querySelector('.tt-version-modal');
      const r = m ? m.getBoundingClientRect() : null;
      return {
        innerWidth: window.innerWidth,
        docScrollWidth: document.documentElement.scrollWidth,
        modalLeft: r ? r.left : -1,
        modalRight: r ? r.right : -1,
        modalScrollWidth: m ? m.scrollWidth : -1,
        modalClientWidth: m ? m.clientWidth : -1,
      };
    });
    expect(mobileMetrics.docScrollWidth).toBeLessThanOrEqual(mobileMetrics.innerWidth + 1);
    expect(mobileMetrics.modalLeft).toBeGreaterThanOrEqual(0);
    expect(mobileMetrics.modalRight).toBeLessThanOrEqual(mobileMetrics.innerWidth + 1);
    expect(mobileMetrics.modalScrollWidth).toBeLessThanOrEqual(mobileMetrics.modalClientWidth + 2);

    await modal.locator('[data-modal-close="true"]').click();
    await expect(modal).toBeHidden({ timeout: 5_000 });

    expect(pageErrors).toEqual([]);
    expect(consoleErrors).toEqual([]);
  });
});
