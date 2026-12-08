import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getBaseUrl,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
  setEditorBody,
} from '../helpers/live.mjs';

function newLiveContext(browser, overrides = {}) {
  return browser.newContext({
    locale: 'ja-JP',
    ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
    extraHTTPHeaders: getExtraHeaders(),
    ...overrides,
  });
}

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

test.describe('MT-69: Pre-compressed Immutable Delivery, SW Hash-Diff Cache, and Wasm Boot/Crash Self-Recovery (M55)', () => {
  test('delivers content-hashed minified/pre-compressed immutable assets and precaches them via Service Worker', async ({
    browser,
  }) => {
    const context = await newLiveContext(browser, { viewport: { width: 1280, height: 860 } });
    const page = await context.newPage();
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const assetResponses = new Map();

    try {
      page.on('response', (res) => {
        const u = new URL(res.url());
        const baseName = u.pathname.split('/').pop() || '';
        if (
          /^styles\.[0-9a-f]{12}\.css$/.test(baseName) ||
          /^index\.[0-9a-f]{12}\.js$/.test(baseName) ||
          /^tamatsuzura-client\.[0-9a-f]{12}\.wasm$/.test(baseName) ||
          baseName === 'sw.js'
        ) {
          assetResponses.set(baseName, {
            status: res.status(),
            headers: res.headers(),
          });
        }
      });

      await openApp(page);

      // Verify hashed CSS, JS, and Wasm were delivered with pre-compressed encoding + immutable Cache-Control
      const cssEntry = [...assetResponses.entries()].find(([k]) => /^styles\.[0-9a-f]{12}\.css$/.test(k));
      const jsEntry = [...assetResponses.entries()].find(([k]) => /^index\.[0-9a-f]{12}\.js$/.test(k));
      const wasmEntry = [...assetResponses.entries()].find(([k]) =>
        /^tamatsuzura-client\.[0-9a-f]{12}\.wasm$/.test(k)
      );

      expect(cssEntry, 'Expected content-hashed styles.<12hex>.css response').toBeTruthy();
      expect(jsEntry, 'Expected content-hashed index.<12hex>.js response').toBeTruthy();
      expect(wasmEntry, 'Expected content-hashed tamatsuzura-client.<12hex>.wasm response').toBeTruthy();

      for (const [name, info] of [cssEntry, jsEntry, wasmEntry]) {
        expect(info.status, `${name} status`).toBe(200);
        const enc = (info.headers['content-encoding'] || '').toLowerCase();
        expect(['br', 'gzip'], `${name} Content-Encoding`).toContain(enc);
        expect((info.headers['vary'] || '').toLowerCase(), `${name} Vary`).toContain('accept-encoding');
        const cc = (info.headers['cache-control'] || '').toLowerCase();
        expect(cc, `${name} Cache-Control`).toContain('immutable');
        expect(cc, `${name} Cache-Control max-age`).toContain('max-age=31536000');
      }
      expect((wasmEntry[1].headers['content-type'] || '').toLowerCase()).toContain('application/wasm');

      // Wait for Service Worker registration + precaching of hashed assets
      const swState = await page.evaluate(async () => {
        if (!window.isSecureContext || !('serviceWorker' in navigator)) {
          return { supported: false };
        }
        const reg = await navigator.serviceWorker.ready;
        const keys = await caches.keys();
        const shellKeys = keys.filter((k) => k.startsWith('tamatsuzura-shell-'));
        const cachedPaths = [];
        for (const k of shellKeys) {
          const c = await caches.open(k);
          const reqs = await c.keys();
          for (const r of reqs) {
            cachedPaths.push(new URL(r.url).pathname);
          }
        }
        const swRes = await fetch(new URL('./sw.js', reg.scope).href, { cache: 'no-store' });
        const swText = await swRes.text();
        return {
          supported: true,
          scope: reg.scope,
          shellKeys,
          cachedPaths,
          swCacheControl: (swRes.headers.get('cache-control') || '').toLowerCase(),
          hasDiffReuse: swText.includes('findReusableHashedResponse') && swText.includes('isContentHashedAsset'),
        };
      });

      if (swState.supported) {
        expect(swState.shellKeys.length).toBeGreaterThan(0);
        expect(swState.cachedPaths.some((p) => /\/tamatsuzura-client\.[0-9a-f]{12}\.wasm$/.test(p))).toBe(true);
        expect(swState.cachedPaths.some((p) => /\/styles\.[0-9a-f]{12}\.css$/.test(p))).toBe(true);
        expect(swState.cachedPaths.some((p) => /\/index\.[0-9a-f]{12}\.js$/.test(p))).toBe(true);
        expect(swState.swCacheControl).toContain('no-cache');
        expect(swState.swCacheControl).not.toContain('immutable');
        expect(swState.hasDiffReuse).toBe(true);
      }

      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
    } finally {
      await context.close();
    }
  });

  test('renders boot failure, boot timeout, and fatal Wasm runtime crash recovery UI with working reload and cache-clear actions', async ({
    browser,
  }) => {
    const baseUrl = getBaseUrl();

    // 1. Boot HTTP 503 failure -> recovery UI (touch target >= 44px & zero narrow overflow) -> Reload recovers
    const bootErrContext = await newLiveContext(browser, {
      viewport: { width: 360, height: 640 },
      hasTouch: true,
      isMobile: true,
    });
    const bootErrPage = await bootErrContext.newPage();
    try {
      let failWasm = true;
      await bootErrPage.route('**/tamatsuzura-client.*.wasm', async (route) => {
        if (failWasm) {
          await route.fulfill({
            status: 503,
            contentType: 'text/plain; charset=utf-8',
            body: 'Service Temporarily Unavailable',
          });
        } else {
          await route.continue();
        }
      });

      await bootErrPage.goto(baseUrl + '/', { waitUntil: 'domcontentloaded' });
      const card = bootErrPage.locator('#tt-recovery-card[data-recovery-mode="boot"]');
      await expect(card).toBeVisible({ timeout: 15_000 });
      await expect(card).toContainText('TamaTsuzura の起動に失敗しました');
      await expect(card).toContainText('HTTP 503');
      await expect(card).toContainText('IndexedDB');

      const layoutMetrics = await bootErrPage.evaluate(() => {
        const reloadBtn = document.querySelector('[data-recovery-action="reload"]');
        const clearBtn = document.querySelector('[data-recovery-action="clear-cache"]');
        return {
          innerWidth: window.innerWidth,
          docScrollWidth: document.documentElement.scrollWidth,
          reloadHeight: reloadBtn ? reloadBtn.getBoundingClientRect().height : 0,
          clearHeight: clearBtn ? clearBtn.getBoundingClientRect().height : 0,
        };
      });
      expect(layoutMetrics.docScrollWidth).toBeLessThanOrEqual(layoutMetrics.innerWidth + 1);
      expect(layoutMetrics.reloadHeight).toBeGreaterThanOrEqual(44);
      expect(layoutMetrics.clearHeight).toBeGreaterThanOrEqual(44);

      // Unblock Wasm and click "再読み込み" -> app boots cleanly
      failWasm = false;
      await Promise.all([
        bootErrPage.waitForNavigation({ waitUntil: 'domcontentloaded', timeout: 20_000 }),
        card.locator('[data-recovery-action="reload"]').click(),
      ]);
      await bootErrPage.locator('.tt-app').waitFor({ state: 'visible', timeout: 30_000 });
    } finally {
      await bootErrContext.close();
    }

    // 2. Boot timeout -> localized timeout error recovery UI
    const timeoutContext = await newLiveContext(browser, { viewport: { width: 1280, height: 860 } });
    const timeoutPage = await timeoutContext.newPage();
    let releaseStalledWasm = null;
    let stallFallbackTimer = null;
    try {
      await timeoutPage.addInitScript(() => {
        globalThis.__TAMATSUZURA_BOOT_TIMEOUT_MS__ = 150;
      });
      await timeoutPage.route('**/tamatsuzura-client.*.wasm', async (route) => {
        await new Promise((resolve) => {
          releaseStalledWasm = resolve;
          stallFallbackTimer = setTimeout(resolve, 10_000);
        });
        await route.abort('timedout').catch(() => {});
      });

      await timeoutPage.goto(baseUrl + '/', { waitUntil: 'domcontentloaded' });
      const card = timeoutPage.locator('#tt-recovery-card[data-recovery-mode="boot"]');
      await expect(card).toBeVisible({ timeout: 10_000 });
      await expect(card).toContainText('タイムアウト');
      await expect(card).toContainText('IndexedDB');
    } finally {
      if (stallFallbackTimer !== null) {
        clearTimeout(stallFallbackTimer);
      }
      if (releaseStalledWasm) {
        releaseStalledWasm();
      }
      await timeoutContext.close();
    }

    // 3. Fatal runtime Wasm crash after boot -> #tt-recovery-overlay mounted on <html> -> clear-cache & restart recovers
    const crashContext = await newLiveContext(browser, { viewport: { width: 1280, height: 860 } });
    const crashPage = await crashContext.newPage();
    try {
      await openApp(crashPage);
      await crashPage.evaluate(async () => {
        if (window.isSecureContext && 'serviceWorker' in navigator) {
          await navigator.serviceWorker.ready;
        }
      });

      // Dispatch a synthetic fatal WebAssembly.RuntimeError on window
      await crashPage.evaluate(() => {
        window.dispatchEvent(
          new ErrorEvent('error', {
            error: new WebAssembly.RuntimeError('unreachable'),
            message: 'WebAssembly.RuntimeError: unreachable',
          })
        );
      });

      const overlay = crashPage.locator('#tt-recovery-overlay[role="alertdialog"]');
      await expect(overlay).toBeVisible({ timeout: 10_000 });
      await expect(overlay.locator('#tt-recovery-card[data-recovery-mode="crash"]')).toBeVisible();
      await expect(overlay).toContainText('アプリケーションの実行中に予期しないエラーが発生しました');
      await expect(overlay).toContainText('IndexedDB');

      await Promise.all([
        crashPage.waitForNavigation({ waitUntil: 'domcontentloaded', timeout: 20_000 }),
        overlay.locator('[data-recovery-action="clear-cache"]').click(),
      ]);
      await crashPage.locator('.tt-app').waitFor({ state: 'visible', timeout: 30_000 });
      await expect(crashPage.locator('#tt-recovery-overlay')).toHaveCount(0);
    } finally {
      await crashContext.close();
    }
  });

  test('supports Version Info modal cache rebuild with inline confirmation, unsaved-change warning, offline guard, and IndexedDB draft preservation', async ({
    browser,
  }) => {
    const context = await newLiveContext(browser, { viewport: { width: 1280, height: 860 } });
    const page = await context.newPage();
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();
    let createdDocId = null;

    try {
      await openApp(page);
      const { creds: alice } = await loginOrRegisterShared(page, api, 'm55a');
      if (!alice) {
        expect(pageErrors).toEqual([]);
        expect(consoleErrors).toEqual([]);
        test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
        return;
      }
      await api.login(alice.username, alice.password);

      // Create a temporary document via API and open it in UI
      const docTitle = `M55 キャッシュ再構築確認 ${Date.now()}`;
      const created = await api.createDocument({
        title: docTitle,
        body: '保存済みの本文',
        format: 'markdown',
      });
      createdDocId = created.id;

      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.tt-app').waitFor({ state: 'visible', timeout: 30_000 });
      await page.locator('.tt-doc-item', { hasText: docTitle }).first().click();
      await expect(page.locator('#tt-cm-editor')).toBeVisible({ timeout: 15_000 });

      // Wait for SW ready if supported so shell cache exists
      await page.evaluate(async () => {
        if (window.isSecureContext && 'serviceWorker' in navigator) {
          await navigator.serviceWorker.ready;
        }
      });

      // Make an unsaved edit (do NOT click save)
      const unsavedBody = 'キャッシュ再構築後も IndexedDB に残る未保存ドラフト本文';
      await setEditorBody(page, unsavedBody);

      // Open Version Info modal -> click "キャッシュを再構築" -> verify inline confirm + unsaved warning
      await openDisplaySettingsOnViewport(page);
      await page.locator('.tt-display-settings-bar .tt-version-trigger-btn').click();
      const modal = page.locator('.tt-version-modal');
      await expect(modal).toBeVisible({ timeout: 10_000 });

      const rebuildBtn = modal.locator('.tt-version-cache-rebuild-btn');
      await expect(rebuildBtn).toBeVisible();
      await rebuildBtn.click();

      const confirmBox = modal.locator('.tt-version-rebuild-confirm');
      await expect(confirmBox).toBeVisible();
      await expect(confirmBox).toContainText('ローカルに保存された未送信ドラフト・オフラインデータは保持されます');
      await expect(confirmBox).toContainText('未保存または保存処理中の変更があります');

      // Cancel closes inline confirmation cleanly
      await confirmBox.locator('.tt-version-cache-rebuild-cancel-btn').click();
      await expect(confirmBox).toBeHidden();

      // Offline guard refuses to wipe cache or reload
      await context.setOffline(true);
      try {
        await page.evaluate(() => window.dispatchEvent(new Event('offline')));
        await rebuildBtn.click();
        await expect(confirmBox).toBeVisible();
        await confirmBox.locator('.tt-version-cache-rebuild-confirm-btn').click();
        const rebuildOutcome = modal.locator('.tt-version-rebuild-outcome');
        await expect(rebuildOutcome).toBeVisible({ timeout: 5_000 });
        await expect(rebuildOutcome).toContainText('オフラインのためキャッシュを再構築できません');
      } finally {
        await context.setOffline(false);
        await page.evaluate(() => window.dispatchEvent(new Event('online')));
      }

      // Narrow 320px compact overflow check while inline confirmation is open
      await page.setViewportSize({ width: 320, height: 568 });
      await rebuildBtn.click();
      await expect(confirmBox).toBeVisible();
      const narrowMetrics = await page.evaluate(() => {
        const m = document.querySelector('.tt-version-modal');
        return {
          innerWidth: window.innerWidth,
          docScrollWidth: document.documentElement.scrollWidth,
          modalScrollWidth: m ? m.scrollWidth : 0,
          modalClientWidth: m ? m.clientWidth : 0,
        };
      });
      expect(narrowMetrics.docScrollWidth).toBeLessThanOrEqual(narrowMetrics.innerWidth + 1);
      expect(narrowMetrics.modalScrollWidth).toBeLessThanOrEqual(narrowMetrics.modalClientWidth + 2);

      // Confirm online cache rebuild -> flushes pending draft to IndexedDB, clears cache, reloads cleanly
      await page.setViewportSize({ width: 1280, height: 860 });
      await Promise.all([
        page.waitForNavigation({ waitUntil: 'domcontentloaded', timeout: 25_000 }),
        confirmBox.locator('.tt-version-cache-rebuild-confirm-btn').click(),
      ]);
      await page.locator('.tt-app').waitFor({ state: 'visible', timeout: 30_000 });

      // Verify the unsaved draft survived cache clearing in IndexedDB
      const preservedBody = await page.evaluate(async (targetDocId) => {
        const raw = await globalThis.__tamatsuzuraStorage.listDrafts();
        const parsed = JSON.parse(raw);
        if (!parsed.ok || !Array.isArray(parsed.drafts)) {
          return null;
        }
        const hit = parsed.drafts.find((d) => d.docId === targetDocId);
        return hit ? hit.body : null;
      }, createdDocId);
      expect(preservedBody).toBe(unsavedBody);

      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
    } finally {
      if (createdDocId) {
        try {
          await api.softDeleteDocument(createdDocId);
          await api.permanentDeleteDocument(createdDocId);
        } catch (_err) {
          // Best-effort cleanup
        }
      }
      await context.close();
    }
  });
});
