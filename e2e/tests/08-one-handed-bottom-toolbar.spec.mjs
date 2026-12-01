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

async function selectMobileToolbarPosition(page, fullLabel) {
  await openDisplaySettingsOnViewport(page);
  const group = page.locator('.tt-display-settings-bar').getByRole('group', { name: '操作バー' });
  await expect(group).toBeVisible({ timeout: 10_000 });
  await group.getByRole('button', { name: fullLabel }).click();
  await closeDisplaySettingsOnViewport(page);
}

async function selectLayoutDensity(page, label) {
  await openDisplaySettingsOnViewport(page);
  const group = page.locator('.tt-display-settings-bar').getByRole('group', { name: 'レイアウト' });
  await expect(group).toBeVisible({ timeout: 10_000 });
  await group.getByRole('button', { name: label }).click();
  await closeDisplaySettingsOnViewport(page);
}

async function measureEditorLayout(page) {
  return await page.evaluate(() => {
    const rectOf = (selector) => {
      const el = document.querySelector(selector);
      if (!el) return null;
      const st = window.getComputedStyle(el);
      if (st.display === 'none' || st.visibility === 'hidden') return null;
      const r = el.getBoundingClientRect();
      return {
        top: r.top,
        bottom: r.bottom,
        left: r.left,
        right: r.right,
        width: r.width,
        height: r.height,
        scrollWidth: el.scrollWidth,
        clientWidth: el.clientWidth,
        overflowX: st.overflowX,
      };
    };

    const btnRectByAria = (ariaLabel) => {
      const el = document.querySelector(`.tt-editor-toolbar button[aria-label="${ariaLabel}"]`);
      if (!el) return null;
      const st = window.getComputedStyle(el);
      if (st.display === 'none' || st.visibility === 'hidden') return null;
      const r = el.getBoundingClientRect();
      if (r.width === 0 && r.height === 0) return null;
      return {
        top: r.top,
        bottom: r.bottom,
        left: r.left,
        right: r.right,
        width: r.width,
        height: r.height,
        disabled: Boolean(el.disabled),
        keepFocus: el.getAttribute('data-keep-editor-focus') || '',
      };
    };

    const activeEl = document.activeElement;
    const editorHasFocus = Boolean(activeEl && typeof activeEl.closest === 'function' && activeEl.closest('.cm-content'));

    return {
      viewportWidth: window.innerWidth,
      viewportHeight: window.innerHeight,
      mobileToolbarAttr: document.documentElement.dataset.mobileToolbar || '',
      layoutDensityAttr: document.documentElement.dataset.layoutDensity || '',
      keyboardOpenAttr: document.documentElement.dataset.keyboardOpen || '',
      keyboardTargetAttr: document.documentElement.dataset.keyboardTarget || '',
      hasBottomShell: Boolean(document.querySelector('.tt-editor-shell-bottom')),
      hasAccessoryReady: Boolean(document.querySelector('.tt-editor-shell-accessory-ready')),
      editorHasFocus,
      header: rectOf('.tt-header'),
      workspace: rectOf('.tt-workspace'),
      statusbar: rectOf('.tt-statusbar'),
      dock: rectOf('.tt-editor-bottom-dock'),
      mdHelperBar: rectOf('.tt-md-helper-bar'),
      toolbar: rectOf('.tt-editor-toolbar'),
      overflowPanel: rectOf('.tt-editor-toolbar .tt-overflow-panel.tt-overflow-open'),
      backBtn: btnRectByAria('一覧へ'),
      moreBtn: btnRectByAria('その他'),
      undoBtn: btnRectByAria('戻す'),
      redoBtn: btnRectByAria('やり直す'),
      saveBtn: btnRectByAria('保存'),
      mdToggleHideBtn: btnRectByAria('Markdown 入力補助を折りたたむ'),
      mdToggleShowBtn: btnRectByAria('Markdown 入力補助を表示'),
    };
  });
}

test.describe('MT-41: One-Handed Mobile Bottom Toolbar Dock & 1-Row Keyboard Accessory Bar (M28)', () => {
  test('top default, right/left mirrored bottom dock with Undo preservation & upward overflow, 1-row keyboard accessory bar on body focus only, standard 44px 320px safeguard, reload persistence, and desktop invariance', async ({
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
      const { creds: user } = await loginOrRegisterShared(page, api, 'm28');
      if (!user) {
        test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
        return;
      }
      authUser = user;

      const docTitle = `M28 片手操作検証 ${Date.now()}`;
      await createNewDocumentViaUi(page);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toMatch(/\/documents\/([A-Za-z0-9_-]{1,64})$/);
      const docMatch = new URL(page.url()).pathname.match(/\/documents\/([A-Za-z0-9_-]{1,64})$/);
      createdDocId = docMatch ? docMatch[1] : null;
      await page.locator('.tt-title-input').fill(docTitle);
      await setEditorBody(page, '初期本文');
      await saveDocumentViaUi(page);

      // 1. Default "top" preserves legacy upper toolbar layout
      const topMetrics = await measureEditorLayout(page);
      expect(topMetrics.mobileToolbarAttr).toBe('top');
      expect(topMetrics.hasBottomShell).toBe(false);
      expect(topMetrics.dock).toBeNull();
      expect(topMetrics.toolbar).not.toBeNull();
      expect(topMetrics.workspace).not.toBeNull();
      expect(topMetrics.toolbar.bottom).toBeLessThanOrEqual(topMetrics.workspace.top + 2);

      // Type text after CodeMirror's 500ms history grouping window so Undo cleanly reverts only the appended edit
      await page.waitForTimeout(650);
      const cmContent = page.locator('.cm-content');
      await cmContent.click();
      await page.keyboard.press('End');
      await page.keyboard.type(' 追記テスト');
      await expect.poll(() => getEditorBody(page)).toBe('初期本文 追記テスト');

      // 2. Switch to Bottom-Right: mirrored coordinates, Undo history preserved across remount, upward overflow popover
      await selectMobileToolbarPosition(page, '下部（右手）');
      await expect(page.locator('html')).toHaveAttribute('data-mobile-toolbar', 'bottom-right');
      await expect(page.locator('.tt-editor-bottom-dock')).toBeVisible({ timeout: 10_000 });

      const rightMetrics = await measureEditorLayout(page);
      expect(rightMetrics.hasBottomShell).toBe(true);
      expect(rightMetrics.hasAccessoryReady).toBe(true);
      expect(rightMetrics.dock).not.toBeNull();
      expect(rightMetrics.dock.bottom).toBeGreaterThanOrEqual(636);
      expect(rightMetrics.dock.bottom).toBeLessThanOrEqual(641);
      expect(rightMetrics.toolbar.top).toBeGreaterThan(rightMetrics.workspace.top);
      expect(rightMetrics.backBtn).not.toBeNull();
      expect(rightMetrics.moreBtn).not.toBeNull();
      expect(rightMetrics.undoBtn).not.toBeNull();
      expect(rightMetrics.redoBtn).not.toBeNull();
      expect(rightMetrics.saveBtn).not.toBeNull();
      // Right-handed order: Back < More < Undo < Redo < Save (anchored on right edge)
      expect(rightMetrics.backBtn.left).toBeLessThan(rightMetrics.moreBtn.left);
      expect(rightMetrics.moreBtn.left).toBeLessThan(rightMetrics.undoBtn.left);
      expect(rightMetrics.undoBtn.left).toBeLessThan(rightMetrics.redoBtn.left);
      expect(rightMetrics.redoBtn.left).toBeLessThan(rightMetrics.saveBtn.left);
      expect(rightMetrics.saveBtn.right).toBeLessThanOrEqual(361);
      expect(rightMetrics.saveBtn.keepFocus).toBe('true');

      // Verify CodeMirror Undo/Redo history survived the DOM remount from Top -> Bottom-Right
      expect(rightMetrics.undoBtn.disabled).toBe(false);
      await page.locator('.tt-editor-toolbar button[aria-label="戻す"]').click();
      await expect.poll(() => getEditorBody(page)).toBe('初期本文');
      await page.locator('.tt-editor-toolbar button[aria-label="やり直す"]').click();
      await expect.poll(() => getEditorBody(page)).toBe('初期本文 追記テスト');
      await saveDocumentViaUi(page);

      // Upward overflow menu on Bottom-Right opens above toolbar and within left/right bounds
      await page.locator('.tt-editor-toolbar button[aria-label="その他"]').click();
      await expect(page.locator('.tt-editor-toolbar .tt-overflow-panel.tt-overflow-open')).toBeVisible({ timeout: 5_000 });
      const rightOverflow = await measureEditorLayout(page);
      expect(rightOverflow.overflowPanel).not.toBeNull();
      expect(rightOverflow.overflowPanel.bottom).toBeLessThanOrEqual(rightOverflow.toolbar.top + 4);
      expect(rightOverflow.overflowPanel.top).toBeGreaterThanOrEqual(0);
      expect(rightOverflow.overflowPanel.left).toBeGreaterThanOrEqual(0);
      expect(rightOverflow.overflowPanel.right).toBeLessThanOrEqual(361);
      await expect(page.locator('.tt-editor-toolbar .tt-overflow-panel').getByRole('button', { name: '検索' })).toBeVisible();
      await page.locator('.tt-editor-toolbar .tt-overflow-backdrop').click({ position: { x: 180, y: 120 } });
      await expect(page.locator('.tt-editor-toolbar .tt-overflow-panel.tt-overflow-open')).toHaveCount(0);

      // 3. Switch to Bottom-Left: mirrored coordinates (Save on far left, Undo < Redo preserved, Back on far right)
      await selectMobileToolbarPosition(page, '下部（左手）');
      await expect(page.locator('html')).toHaveAttribute('data-mobile-toolbar', 'bottom-left');

      const leftMetrics = await measureEditorLayout(page);
      expect(leftMetrics.backBtn).not.toBeNull();
      expect(leftMetrics.moreBtn).not.toBeNull();
      expect(leftMetrics.undoBtn).not.toBeNull();
      expect(leftMetrics.redoBtn).not.toBeNull();
      expect(leftMetrics.saveBtn).not.toBeNull();
      expect(leftMetrics.saveBtn.left).toBeGreaterThanOrEqual(0);
      expect(leftMetrics.saveBtn.left).toBeLessThan(leftMetrics.undoBtn.left);
      expect(leftMetrics.undoBtn.left).toBeLessThan(leftMetrics.redoBtn.left);
      expect(leftMetrics.redoBtn.left).toBeLessThan(leftMetrics.moreBtn.left);
      expect(leftMetrics.moreBtn.left).toBeLessThan(leftMetrics.backBtn.left);
      expect(leftMetrics.backBtn.right).toBeLessThanOrEqual(361);

      // Upward overflow menu on Bottom-Left opens above toolbar anchored on right
      await page.locator('.tt-editor-toolbar button[aria-label="その他"]').click();
      await expect(page.locator('.tt-editor-toolbar .tt-overflow-panel.tt-overflow-open')).toBeVisible({ timeout: 5_000 });
      const leftOverflow = await measureEditorLayout(page);
      expect(leftOverflow.overflowPanel).not.toBeNull();
      expect(leftOverflow.overflowPanel.bottom).toBeLessThanOrEqual(leftOverflow.toolbar.top + 4);
      expect(leftOverflow.overflowPanel.top).toBeGreaterThanOrEqual(0);
      expect(leftOverflow.overflowPanel.right).toBeLessThanOrEqual(361);
      expect(leftOverflow.overflowPanel.left).toBeGreaterThanOrEqual(0);
      await page.locator('.tt-editor-toolbar .tt-overflow-backdrop').click({ position: { x: 180, y: 120 } });
      await expect(page.locator('.tt-editor-toolbar .tt-overflow-panel.tt-overflow-open')).toHaveCount(0);

      // 4. Body focus + soft-keyboard viewport shrink (360x640 -> 360x380, keeping portrait orientation): 1-row keyboard accessory bar on Bottom-Left
      await cmContent.click();
      await page.setViewportSize({ width: 360, height: 380 });
      await expect(page.locator('html')).toHaveAttribute('data-keyboard-open', 'true', { timeout: 5_000 });
      await expect(page.locator('html')).toHaveAttribute('data-keyboard-target', 'editor', { timeout: 5_000 });

      const leftAccessory = await measureEditorLayout(page);
      expect(leftAccessory.header).toBeNull();
      expect(leftAccessory.statusbar).toBeNull();
      expect(leftAccessory.backBtn).toBeNull();
      expect(leftAccessory.moreBtn).toBeNull();
      expect(leftAccessory.mdToggleHideBtn).toBeNull();
      expect(leftAccessory.dock).not.toBeNull();
      expect(leftAccessory.dock.height).toBeLessThanOrEqual(44);
      expect(leftAccessory.dock.bottom).toBeLessThanOrEqual(381);
      expect(leftAccessory.dock.bottom).toBeGreaterThanOrEqual(374);
      expect(leftAccessory.toolbar).not.toBeNull();
      expect(leftAccessory.mdHelperBar).not.toBeNull();
      expect(leftAccessory.mdHelperBar.overflowX).toBe('auto');
      // On Bottom-Left 1-row accessory bar: pinned toolbar sits on left, scrollable MD helpers on right, same row
      expect(leftAccessory.toolbar.right).toBeLessThanOrEqual(leftAccessory.mdHelperBar.left + 6);
      expect(Math.abs(leftAccessory.toolbar.top - leftAccessory.mdHelperBar.top)).toBeLessThanOrEqual(8);

      // Insert Markdown snippet, undo, re-insert, and save without dropping CodeMirror focus
      await page.locator('.tt-md-helper-bar').getByRole('button', { name: '太字' }).click();
      await expect.poll(() => getEditorBody(page)).toContain('****');
      expect((await measureEditorLayout(page)).editorHasFocus).toBe(true);

      await page.locator('.tt-editor-toolbar button[aria-label="戻す"]').click();
      await expect.poll(() => getEditorBody(page)).not.toContain('****');
      expect((await measureEditorLayout(page)).editorHasFocus).toBe(true);

      await page.locator('.tt-md-helper-bar').getByRole('button', { name: '太字' }).click();
      await expect.poll(() => getEditorBody(page)).toContain('****');
      await page.locator('.tt-editor-toolbar button[aria-label="保存"]').click();
      await expect(page.locator('.tt-editor-toolbar button[aria-label="保存"]')).toBeDisabled({ timeout: 10_000 });
      expect((await measureEditorLayout(page)).editorHasFocus).toBe(true);

      // 5. Switch to Bottom-Right -> verify right-pinned 1-row accessory bar & mdHelperCollapsed 1-tap re-expansion
      await page.evaluate(() => {
        if (document.activeElement && typeof document.activeElement.blur === 'function') {
          document.activeElement.blur();
        }
      });
      await page.setViewportSize({ width: 360, height: 640 });
      await expect(page.locator('html')).not.toHaveAttribute('data-keyboard-open', 'true', { timeout: 5_000 });

      await selectMobileToolbarPosition(page, '下部（右手）');
      await expect(page.locator('html')).toHaveAttribute('data-mobile-toolbar', 'bottom-right');

      await cmContent.click();
      await page.setViewportSize({ width: 360, height: 380 });
      await expect(page.locator('html')).toHaveAttribute('data-keyboard-open', 'true', { timeout: 5_000 });
      await expect(page.locator('html')).toHaveAttribute('data-keyboard-target', 'editor', { timeout: 5_000 });

      const rightAccessory = await measureEditorLayout(page);
      expect(rightAccessory.dock.height).toBeLessThanOrEqual(44);
      expect(rightAccessory.mdHelperBar).not.toBeNull();
      expect(rightAccessory.toolbar).not.toBeNull();
      // On Bottom-Right 1-row accessory bar: scrollable MD helpers on left, pinned toolbar on right
      expect(rightAccessory.mdHelperBar.right).toBeLessThanOrEqual(rightAccessory.toolbar.left + 6);
      expect(rightAccessory.saveBtn.right).toBeLessThanOrEqual(361);

      // Collapse MD helper bar in normal mode -> open keyboard -> verify toggle stays visible and re-expands in-place
      await page.evaluate(() => {
        if (document.activeElement && typeof document.activeElement.blur === 'function') {
          document.activeElement.blur();
        }
      });
      await page.setViewportSize({ width: 360, height: 640 });
      await expect(page.locator('html')).not.toHaveAttribute('data-keyboard-open', 'true', { timeout: 5_000 });
      await page.locator('.tt-editor-toolbar button[aria-label="Markdown 入力補助を折りたたむ"]').click();
      await expect(page.locator('.tt-md-helper-bar')).toHaveCount(0);

      await cmContent.click();
      await page.setViewportSize({ width: 360, height: 380 });
      await expect(page.locator('html')).toHaveAttribute('data-keyboard-open', 'true', { timeout: 5_000 });
      await expect(page.locator('html')).toHaveAttribute('data-keyboard-target', 'editor', { timeout: 5_000 });

      const collapsedAccessory = await measureEditorLayout(page);
      expect(collapsedAccessory.mdHelperBar).toBeNull();
      expect(collapsedAccessory.mdToggleShowBtn).not.toBeNull();
      expect(collapsedAccessory.dock.height).toBeLessThanOrEqual(44);
      await page.locator('.tt-editor-toolbar button[aria-label="Markdown 入力補助を表示"]').click();
      await expect(page.locator('.tt-md-helper-bar')).toBeVisible({ timeout: 5_000 });
      expect((await measureEditorLayout(page)).editorHasFocus).toBe(true);

      // 6. Non-body input focus (title field) + keyboard shrink must NOT trigger editor accessory bar
      await page.locator('.tt-title-input').click();
      await expect(page.locator('html')).toHaveAttribute('data-keyboard-open', 'true', { timeout: 5_000 });
      await expect(page.locator('html')).toHaveAttribute('data-keyboard-target', 'other', { timeout: 5_000 });

      const titleFocusedMetrics = await measureEditorLayout(page);
      expect(titleFocusedMetrics.mdHelperBar).toBeNull();
      expect(titleFocusedMetrics.backBtn).not.toBeNull();
      expect(titleFocusedMetrics.moreBtn).not.toBeNull();

      // 7. Standard density (44px) on extra-narrow 320px keeps 44px height & single-row accessory bar without overflow
      await page.evaluate(() => {
        if (document.activeElement && typeof document.activeElement.blur === 'function') {
          document.activeElement.blur();
        }
      });
      await page.setViewportSize({ width: 320, height: 568 });
      await expect(page.locator('html')).not.toHaveAttribute('data-keyboard-open', 'true', { timeout: 5_000 });

      await selectLayoutDensity(page, '標準');
      await expect(page.locator('html')).toHaveAttribute('data-layout-density', 'standard');

      await cmContent.click();
      await page.setViewportSize({ width: 320, height: 340 });
      await expect(page.locator('html')).toHaveAttribute('data-keyboard-open', 'true', { timeout: 5_000 });
      await expect(page.locator('html')).toHaveAttribute('data-keyboard-target', 'editor', { timeout: 5_000 });

      const std320Accessory = await measureEditorLayout(page);
      expect(std320Accessory.dock).not.toBeNull();
      expect(std320Accessory.dock.scrollWidth - std320Accessory.dock.clientWidth).toBeLessThanOrEqual(2);
      expect(std320Accessory.saveBtn.height).toBeGreaterThanOrEqual(44);
      expect(std320Accessory.undoBtn.height).toBeGreaterThanOrEqual(44);
      expect(std320Accessory.saveBtn.right).toBeLessThanOrEqual(321);
      expect(std320Accessory.mdHelperBar).not.toBeNull();
      expect(std320Accessory.mdHelperBar.width).toBeGreaterThanOrEqual(90);

      // Restore Auto density & 360x640, then reload to verify Bottom-Right persists
      await page.evaluate(() => {
        if (document.activeElement && typeof document.activeElement.blur === 'function') {
          document.activeElement.blur();
        }
      });
      await page.setViewportSize({ width: 360, height: 640 });
      await expect(page.locator('html')).not.toHaveAttribute('data-keyboard-open', 'true', { timeout: 5_000 });
      await selectLayoutDensity(page, '自動');
      await expect(page.locator('html')).toHaveAttribute('data-layout-density', 'auto');

      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
      await expect(page.locator('html')).toHaveAttribute('data-mobile-toolbar', 'bottom-right');
      await expect(page.locator('.tt-editor-bottom-dock')).toBeVisible({ timeout: 15_000 });

      // 8. Desktop wide viewport (1280x800): ignores mobileToolbarPosition="bottom-right" & hides setting group
      const desktopCtx = await browser.newContext({
        viewport: { width: 1280, height: 800 },
        locale: 'ja-JP',
        ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
        extraHTTPHeaders: getExtraHeaders(),
      });
      const desktopPage = await desktopCtx.newPage();
      const desktopErrors = attachErrorCollectors(desktopPage);
      try {
        await desktopPage.addInitScript(() => {
          localStorage.setItem(
            'tamatsuzura_display_settings',
            JSON.stringify({
              theme: 'system',
              fontSize: 'medium',
              layoutDensity: 'auto',
              mdHelperCollapsed: false,
              extQuickBarMode: 'auto',
              mobileToolbarPosition: 'bottom-right',
            })
          );
        });
        await openApp(desktopPage);
        if (await desktopPage.locator('.tt-auth-card').isVisible().catch(() => false)) {
          await loginViaUi(desktopPage, user.username, user.password);
        }
        await desktopPage.locator('.tt-doc-select-btn', { hasText: docTitle }).click();
        await desktopPage.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });

        const desktopMetrics = await measureEditorLayout(desktopPage);
        expect(desktopMetrics.mobileToolbarAttr).toBe('bottom-right');
        expect(desktopMetrics.hasBottomShell).toBe(false);
        expect(desktopMetrics.dock).toBeNull();
        expect(desktopMetrics.toolbar).not.toBeNull();
        expect(desktopMetrics.workspace).not.toBeNull();
        expect(desktopMetrics.toolbar.bottom).toBeLessThanOrEqual(desktopMetrics.workspace.top + 2);
        await expect(desktopPage.locator('.tt-toolbar-group-primary')).toBeVisible();
        await expect(desktopPage.locator('.tt-editor-toolbar').getByRole('tab', { name: '分割' })).toBeVisible();

        // Display settings bar hides the mobile-only toolbar position group on desktop wide viewports
        await desktopPage.locator('.tt-header').getByRole('button', { name: '表示' }).click();
        await expect(desktopPage.locator('.tt-display-settings-bar')).toBeVisible({ timeout: 10_000 });
        await expect(
          desktopPage.locator('.tt-display-settings-bar').getByRole('group', { name: '操作バー' })
        ).toBeHidden();
        await desktopPage.locator('.tt-header').getByRole('button', { name: '表示' }).click();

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
