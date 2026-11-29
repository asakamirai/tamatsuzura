import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  createNewDocumentViaUi,
  getEditorBody,
  getExtraHeaders,
  loginOrRegisterShared,
  loginViaUi,
  openApp,
  saveDocumentViaUi,
  setEditorBody,
} from '../helpers/live.mjs';

async function measureStatusBar(page) {
  return await page.evaluate(() => {
    const bar = document.querySelector('.tt-statusbar');
    if (!bar) return null;
    const style = window.getComputedStyle(bar);
    if (style.display === 'none' || style.visibility === 'hidden') return null;
    const r = bar.getBoundingClientRect();

    const toggleEl = bar.querySelector('.tt-ext-bar-toggle');
    let toggle = null;
    if (toggleEl) {
      const tr = toggleEl.getBoundingClientRect();
      const fullLabel = toggleEl.querySelector('.tt-label-full');
      const compactLabel = toggleEl.querySelector('.tt-label-compact');
      toggle = {
        ariaLabel: toggleEl.getAttribute('aria-label') || '',
        ariaExpanded: toggleEl.getAttribute('aria-expanded') || '',
        keepFocus: toggleEl.getAttribute('data-keep-editor-focus') || '',
        top: tr.top,
        bottom: tr.bottom,
        left: tr.left,
        right: tr.right,
        width: tr.width,
        height: tr.height,
        fullLabelVisible: fullLabel ? window.getComputedStyle(fullLabel).display !== 'none' : false,
        compactLabelVisible: compactLabel ? window.getComputedStyle(compactLabel).display !== 'none' : false,
      };
    }

    const cmdButtons = Array.from(bar.querySelectorAll('.tt-ext-cmd-btn')).map((btn) => {
      const br = btn.getBoundingClientRect();
      return {
        label: btn.textContent?.trim() || '',
        top: br.top,
        bottom: br.bottom,
        left: br.left,
        right: br.right,
        width: br.width,
        height: br.height,
      };
    });

    const actionsEl = bar.querySelector('.tt-ext-bar-actions');
    const actionsOverflowX = actionsEl ? window.getComputedStyle(actionsEl).overflowX : '';

    return {
      densityAttr: document.documentElement.dataset.layoutDensity || '',
      viewportWidth: window.innerWidth,
      className: bar.className,
      top: r.top,
      bottom: r.bottom,
      left: r.left,
      right: r.right,
      width: r.width,
      height: r.height,
      scrollWidth: bar.scrollWidth,
      clientWidth: bar.clientWidth,
      toggle,
      cmdButtons,
      actionsOverflowX,
    };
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

async function closeDisplaySettingsOnViewport(page) {
  const bar = page.locator('.tt-display-settings-bar');
  if (!(await bar.isVisible().catch(() => false))) {
    return;
  }
  const menuBtn = page.locator('.tt-header').getByRole('button', { name: 'メニュー' });
  if (await menuBtn.isVisible().catch(() => false)) {
    await menuBtn.click();
  }
  await page.locator('.tt-header').getByRole('button', { name: '表示' }).click();
  await bar.waitFor({ state: 'hidden', timeout: 10_000 });
}

test.describe('MT-40: Compact Editor Bottom Status Bar & Collapsible Extension Quick Bar (M27)', () => {
  test('auto collapsed 1-row on 360px/320px touch viewport, standard 44px fallback, 1-row horizontal-scroll expand & execute, reload persistence, and desktop wide consistency', async ({
    browser,
  }) => {
    const api = new LiveApiClient();

    const mobileCtx = await browser.newContext({
      viewport: { width: 360, height: 640 },
      hasTouch: true,
      isMobile: true,
      locale: 'ja-JP',
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      extraHTTPHeaders: getExtraHeaders(),
    });
    const page = await mobileCtx.newPage();
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);

    let authUser = null;
    let createdDocId = null;
    let cleanedUpViaUi = false;

    try {
      await openApp(page);
      const { creds: user } = await loginOrRegisterShared(page, api, 'm27');
      if (!user) {
        test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
        return;
      }
      authUser = user;

      const docTitle = `M27 下段コンパクト検証 ${Date.now()}`;
      await createNewDocumentViaUi(page);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toMatch(/\/documents\/([A-Za-z0-9_-]{1,64})$/);
      const docMatch = new URL(page.url()).pathname.match(/\/documents\/([A-Za-z0-9_-]{1,64})$/);
      createdDocId = docMatch ? docMatch[1] : null;
      await page.locator('.tt-title-input').fill(docTitle);
      await setEditorBody(page, '# 下段テスト   \n本文の行末スペース確認   ');
      await saveDocumentViaUi(page);

      // 1. Default Auto on 360x640 touch viewport collapses ext quick bar into a single compact row
      await expect(page.locator('.tt-statusbar.tt-statusbar-ext-collapsed')).toBeVisible({ timeout: 10_000 });
      const collapsed360 = await measureStatusBar(page);
      expect(collapsed360).not.toBeNull();
      expect(collapsed360.densityAttr).toBe('auto');
      expect(collapsed360.height).toBeLessThanOrEqual(42);
      expect(collapsed360.scrollWidth - collapsed360.clientWidth).toBeLessThanOrEqual(2);
      expect(collapsed360.toggle).not.toBeNull();
      expect(collapsed360.toggle.ariaLabel).toBe('拡張クイックバーを表示');
      expect(collapsed360.toggle.ariaExpanded).toBe('false');
      expect(collapsed360.toggle.keepFocus).toBe('true');
      expect(collapsed360.toggle.height).toBeLessThan(40);
      expect(collapsed360.toggle.right).toBeLessThanOrEqual(361);
      expect(collapsed360.toggle.compactLabelVisible).toBe(true);
      expect(collapsed360.toggle.fullLabelVisible).toBe(false);
      expect(collapsed360.cmdButtons).toHaveLength(0);

      // 2. Extra-narrow 320x568 with draft-saved badge keeps 1-row without pushing out the toggle
      await page.setViewportSize({ width: 320, height: 568 });
      await setEditorBody(page, '# 下段テスト   \n本文の行末スペース確認   \n追記');
      await expect(page.locator('.tt-statusbar')).toContainText('ドラフト退避済み', { timeout: 10_000 });
      const collapsed320 = await measureStatusBar(page);
      expect(collapsed320).not.toBeNull();
      expect(collapsed320.height).toBeLessThanOrEqual(42);
      expect(collapsed320.scrollWidth - collapsed320.clientWidth).toBeLessThanOrEqual(2);
      expect(collapsed320.toggle).not.toBeNull();
      expect(collapsed320.toggle.left).toBeGreaterThanOrEqual(0);
      expect(collapsed320.toggle.right).toBeLessThanOrEqual(321);
      await saveDocumentViaUi(page);

      // 3. Switching to Standard while extQuickBarMode is still Auto expands with >=44px touch targets
      await page.setViewportSize({ width: 360, height: 640 });
      await page.waitForTimeout(150);
      await openDisplaySettingsOnViewport(page);
      const layoutGroup = page.locator('.tt-display-settings-bar').getByRole('group', { name: 'レイアウト' });
      await layoutGroup.getByRole('button', { name: '標準' }).click();
      await expect(page.locator('html')).toHaveAttribute('data-layout-density', 'standard');
      await closeDisplaySettingsOnViewport(page);

      await expect(page.locator('.tt-statusbar.tt-statusbar-ext-expanded')).toBeVisible({ timeout: 10_000 });
      const standard360 = await measureStatusBar(page);
      expect(standard360).not.toBeNull();
      expect(standard360.cmdButtons.length).toBeGreaterThanOrEqual(2);
      expect(standard360.toggle.height).toBeGreaterThanOrEqual(44);
      expect(standard360.cmdButtons[0].height).toBeGreaterThanOrEqual(44);
      expect(standard360.height - collapsed360.height).toBeGreaterThanOrEqual(45);

      // Switch back to Auto -> automatically returns to 1-row collapsed state
      await openDisplaySettingsOnViewport(page);
      await page
        .locator('.tt-display-settings-bar')
        .getByRole('group', { name: 'レイアウト' })
        .getByRole('button', { name: '自動' })
        .click();
      await expect(page.locator('html')).toHaveAttribute('data-layout-density', 'auto');
      await closeDisplaySettingsOnViewport(page);
      await expect(page.locator('.tt-statusbar.tt-statusbar-ext-collapsed')).toBeVisible({ timeout: 10_000 });

      // 4. Tap toggle to expand on 360x640 -> 1-row non-wrapping horizontal-scroll strip, execute command, persist
      await page.locator('.tt-statusbar').getByRole('button', { name: '拡張クイックバーを表示' }).click();
      await expect(page.locator('.tt-statusbar.tt-statusbar-ext-expanded')).toBeVisible({ timeout: 10_000 });

      const expanded360 = await measureStatusBar(page);
      expect(expanded360).not.toBeNull();
      expect(expanded360.toggle.ariaLabel).toBe('拡張クイックバーを折りたたむ');
      expect(expanded360.toggle.ariaExpanded).toBe('true');
      expect(expanded360.toggle.height).toBeLessThan(40);
      expect(expanded360.cmdButtons.length).toBeGreaterThanOrEqual(2);
      // Toggle and all quick command buttons sit on one non-wrapping horizontal row
      const allRowButtons = [expanded360.toggle, ...expanded360.cmdButtons];
      const minTop = Math.min(...allRowButtons.map((b) => b.top));
      const maxTop = Math.max(...allRowButtons.map((b) => b.top));
      expect(maxTop - minTop).toBeLessThanOrEqual(4);
      for (const btn of expanded360.cmdButtons) {
        expect(btn.height).toBeLessThan(40);
      }
      expect(expanded360.actionsOverflowX).toBe('auto');
      expect(expanded360.height).toBeLessThanOrEqual(76);
      expect(standard360.height - expanded360.height).toBeGreaterThanOrEqual(25);

      // Execute quick extension command from expanded compact bar
      await page.locator('.tt-statusbar').getByRole('button', { name: '行末空白の除去' }).click();
      await expect(page.locator('.tt-banner-notice')).toContainText('行末の不要な空白を除去しました', { timeout: 10_000 });
      await expect.poll(() => getEditorBody(page)).not.toContain('   ');
      await saveDocumentViaUi(page);

      // Reload verifies expanded state persists
      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
      const reloadedCollapseToggle = page.locator('.tt-statusbar').getByRole('button', { name: '拡張クイックバーを折りたたむ' });
      await reloadedCollapseToggle.waitFor({ state: 'visible', timeout: 15_000 });
      await expect(reloadedCollapseToggle).toHaveAttribute('aria-expanded', 'true');
      await expect(page.locator('.tt-statusbar .tt-ext-cmd-btn').first()).toBeVisible();

      // Collapse again and verify collapsed state persists across reload
      await reloadedCollapseToggle.click();
      await expect(page.locator('.tt-statusbar.tt-statusbar-ext-collapsed')).toBeVisible({ timeout: 10_000 });
      await expect(page.locator('.tt-statusbar .tt-ext-cmd-btn')).toHaveCount(0);

      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
      const reloadedExpandToggle = page.locator('.tt-statusbar').getByRole('button', { name: '拡張クイックバーを表示' });
      await reloadedExpandToggle.waitFor({ state: 'visible', timeout: 15_000 });
      await expect(reloadedExpandToggle).toHaveAttribute('aria-expanded', 'false');
      await expect(page.locator('.tt-statusbar .tt-ext-cmd-btn')).toHaveCount(0);

      // 5. Desktop wide viewport (1280x800): Auto keeps expanded full-label bar; manual Compact slims & toggles
      const desktopCtx = await browser.newContext({
        viewport: { width: 1280, height: 800 },
        locale: 'ja-JP',
        ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
        extraHTTPHeaders: getExtraHeaders(),
      });
      const desktopPage = await desktopCtx.newPage();
      const desktopErrors = attachErrorCollectors(desktopPage);
      try {
        await openApp(desktopPage);
        if (await desktopPage.locator('.tt-auth-card').isVisible().catch(() => false)) {
          await loginViaUi(desktopPage, user.username, user.password);
        }
        await desktopPage.locator('.tt-doc-select-btn', { hasText: docTitle }).click();
        await desktopPage.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });

        await expect(desktopPage.locator('.tt-statusbar.tt-statusbar-ext-expanded')).toBeVisible({ timeout: 10_000 });
        const desktopAuto = await measureStatusBar(desktopPage);
        expect(desktopAuto).not.toBeNull();
        expect(desktopAuto.toggle.fullLabelVisible).toBe(true);
        expect(desktopAuto.toggle.compactLabelVisible).toBe(false);
        expect(desktopAuto.cmdButtons.length).toBeGreaterThanOrEqual(2);
        expect(desktopAuto.cmdButtons[0].height).toBeGreaterThanOrEqual(34);

        // Manual Compact on 1280px keeps bar expanded while slimming heights
        await desktopPage.locator('.tt-header').getByRole('button', { name: '表示' }).click();
        await desktopPage
          .locator('.tt-display-settings-bar')
          .getByRole('group', { name: 'レイアウト' })
          .getByRole('button', { name: 'コンパクト' })
          .click();
        await expect(desktopPage.locator('html')).toHaveAttribute('data-layout-density', 'compact');
        await desktopPage.locator('.tt-header').getByRole('button', { name: '表示' }).click();
        await desktopPage.locator('.tt-display-settings-bar').waitFor({ state: 'hidden', timeout: 10_000 });

        const desktopCompact = await measureStatusBar(desktopPage);
        expect(desktopCompact).not.toBeNull();
        expect(desktopCompact.cmdButtons.length).toBeGreaterThanOrEqual(2);
        expect(desktopCompact.cmdButtons[0].height).toBeLessThanOrEqual(32);
        expect(desktopCompact.height).toBeLessThan(desktopAuto.height - 6);

        // Desktop toggle collapse & re-expand
        await desktopPage.locator('.tt-statusbar').getByRole('button', { name: '拡張クイックバーを折りたたむ' }).click();
        await expect(desktopPage.locator('.tt-statusbar .tt-ext-cmd-btn')).toHaveCount(0);
        await desktopPage.locator('.tt-statusbar').getByRole('button', { name: '拡張クイックバーを表示' }).click();
        await expect(desktopPage.locator('.tt-statusbar .tt-ext-cmd-btn').first()).toBeVisible();

        // Clean up created document via UI
        await desktopPage.locator('.tt-editor-toolbar').getByRole('button', { name: 'ゴミ箱へ' }).click();
        await expect(desktopPage.locator('.tt-banner-notice')).toContainText('ゴミ箱へ移動しました', { timeout: 10_000 });
        await desktopPage.getByRole('tab', { name: 'ゴミ箱' }).click();
        await desktopPage
          .locator('.tt-doc-item', { hasText: docTitle })
          .getByRole('button', { name: '完全削除' })
          .click();
        await desktopPage.locator('.tt-modal-card').getByRole('button', { name: '完全に削除する' }).click();
        await expect(desktopPage.locator('.tt-banner-notice')).toContainText('完全に削除しました', { timeout: 10_000 });
        cleanedUpViaUi = true;

        expect(desktopErrors.pageErrors).toEqual([]);
        expect(desktopErrors.consoleErrors).toEqual([]);
      } finally {
        await desktopCtx.close();
      }

      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
    } finally {
      if (authUser && createdDocId && !cleanedUpViaUi) {
        await api.login(authUser.username, authUser.password).catch(() => {});
        await api.softDeleteDocument(createdDocId).catch(() => {});
        await api.permanentDeleteDocument(createdDocId).catch(() => {});
      }
      await mobileCtx.close();
    }
  });
});
