import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  createNewDocumentViaUi,
  getExtraHeaders,
  loginOrRegisterShared,
  loginViaUi,
  openApp,
  saveDocumentViaUi,
  setEditorBody,
} from '../helpers/live.mjs';

async function measureTopChrome(page) {
  return await page.evaluate(() => {
    const rectOf = (selector) => {
      const el = document.querySelector(selector);
      if (!el) return null;
      const style = window.getComputedStyle(el);
      if (style.display === 'none' || style.visibility === 'hidden') return null;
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
      };
    };

    const visibleButtonsIn = (selector) => {
      const container = document.querySelector(selector);
      if (!container) return [];
      return Array.from(container.querySelectorAll('button'))
        .filter((btn) => {
          if (btn.closest('.tt-overflow-panel')) return false;
          const style = window.getComputedStyle(btn);
          if (style.display === 'none' || style.visibility === 'hidden') return false;
          const r = btn.getBoundingClientRect();
          return r.width > 0 && r.height > 0;
        })
        .map((btn) => {
          const r = btn.getBoundingClientRect();
          return {
            label: btn.getAttribute('aria-label') || btn.textContent?.trim() || '',
            top: r.top,
            bottom: r.bottom,
            left: r.left,
            right: r.right,
            width: r.width,
            height: r.height,
          };
        });
    };

    const header = rectOf('.tt-header');
    const toolbar = rectOf('.tt-editor-toolbar');
    const titleFields = rectOf('.tt-doc-header-fields');
    const helperBar = rectOf('.tt-md-helper-bar');
    const headerButtons = visibleButtonsIn('.tt-header');
    const toolbarButtons = visibleButtonsIn('.tt-editor-toolbar');
    const totalHeight =
      (header ? header.height : 0) +
      (toolbar ? toolbar.height : 0) +
      (titleFields ? titleFields.height : 0) +
      (helperBar ? helperBar.height : 0);

    return {
      densityAttr: document.documentElement.dataset.layoutDensity || '',
      viewportWidth: window.innerWidth,
      header,
      toolbar,
      titleFields,
      helperBar,
      headerButtons,
      toolbarButtons,
      totalHeight,
    };
  });
}

function assertSingleRowWithinViewport(containerRect, buttons, viewportWidth, maxHeight, label) {
  expect(containerRect, `${label} must be visible`).not.toBeNull();
  expect(buttons.length, `${label} must have visible buttons`).toBeGreaterThan(0);
  expect(containerRect.height, `${label} height must stay within single-row budget`).toBeLessThanOrEqual(maxHeight);

  const minTop = Math.min(...buttons.map((b) => b.top));
  const maxTop = Math.max(...buttons.map((b) => b.top));
  // All visible buttons sit on the same horizontal row (allow minor 1-4px alignment delta)
  expect(maxTop - minTop, `${label} buttons must not wrap onto multiple rows`).toBeLessThanOrEqual(4);

  const minLeft = Math.min(...buttons.map((b) => b.left));
  const maxRight = Math.max(...buttons.map((b) => b.right));
  expect(minLeft, `${label} buttons must not clip on left edge`).toBeGreaterThanOrEqual(-1);
  expect(maxRight, `${label} buttons must stay inside viewport`).toBeLessThanOrEqual(viewportWidth + 1);
  expect(
    containerRect.scrollWidth - containerRect.clientWidth,
    `${label} must not overflow horizontally`
  ).toBeLessThanOrEqual(2);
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

test.describe('MT-39: Compact Layout Settings, Single-Row Top Menus & Helper Bar Collapse (M26)', () => {
  test('auto compact on 360px/320px touch viewport, density switching & persistence, Markdown helper collapse, and desktop 2-pane consistency', async ({
    browser,
  }) => {
    const api = new LiveApiClient();

    // Use a touch-enabled mobile context so @media (pointer: coarse) is exercised realistically.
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
      const { creds: user } = await loginOrRegisterShared(page, api, 'm26');
      if (!user) {
        test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
        return;
      }
      authUser = user;

      // Create and save a uniquely named Markdown document to inspect the editor top chrome
      const docTitle = `M26 コンパクト検証文書 ${Date.now()}`;
      await createNewDocumentViaUi(page);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toMatch(/\/documents\/([A-Za-z0-9_-]{1,64})$/);
      const docMatch = new URL(page.url()).pathname.match(/\/documents\/([A-Za-z0-9_-]{1,64})$/);
      createdDocId = docMatch ? docMatch[1] : null;
      await page.locator('.tt-title-input').fill(docTitle);
      await setEditorBody(page, '# 見出し\n\n小型画面での執筆スペース確認');
      await saveDocumentViaUi(page);

      // 1. Default "auto" mode on 360x640 touch viewport applies compact single-row chrome
      const compact360 = await measureTopChrome(page);
      expect(compact360.densityAttr).toBe('auto');
      assertSingleRowWithinViewport(compact360.header, compact360.headerButtons, 360, 48, '360px auto header');
      assertSingleRowWithinViewport(compact360.toolbar, compact360.toolbarButtons, 360, 46, '360px auto toolbar');
      expect(compact360.helperBar).not.toBeNull();
      // Compact buttons must override @media (pointer: coarse) 44px floor
      const compactUndoBtn = compact360.toolbarButtons.find((b) => b.label === '戻す');
      expect(compactUndoBtn, 'Undo button must be visible on toolbar').toBeDefined();
      expect(compactUndoBtn.height).toBeLessThan(40);

      // Extra-narrow 320px safeguard: still single-row with no horizontal clipping
      await page.setViewportSize({ width: 320, height: 568 });
      await page.waitForTimeout(200);
      const compact320 = await measureTopChrome(page);
      assertSingleRowWithinViewport(compact320.header, compact320.headerButtons, 320, 48, '320px auto header');
      assertSingleRowWithinViewport(compact320.toolbar, compact320.toolbarButtons, 320, 46, '320px auto toolbar');

      // Back to 360x640 and switch to Standard mode via Display Settings
      await page.setViewportSize({ width: 360, height: 640 });
      await page.waitForTimeout(200);
      await openDisplaySettingsOnViewport(page);
      const layoutGroup = page.locator('.tt-display-settings-bar').getByRole('group', { name: 'レイアウト' });
      await expect(layoutGroup).toBeVisible();
      // Verify "レイアウト" group itself fits without horizontal overflow on 360px
      const settingsOverflow = await page.evaluate(() => {
        const el = document.querySelector('.tt-display-settings-bar');
        return el ? el.scrollWidth - el.clientWidth : 0;
      });
      expect(settingsOverflow).toBeLessThanOrEqual(2);

      await layoutGroup.getByRole('button', { name: '標準' }).click();
      await expect(page.locator('html')).toHaveAttribute('data-layout-density', 'standard');
      await closeDisplaySettingsOnViewport(page);

      const standard360 = await measureTopChrome(page);
      expect(standard360.densityAttr).toBe('standard');
      const standardUndoBtn = standard360.toolbarButtons.find((b) => b.label === '戻す');
      expect(standardUndoBtn).toBeDefined();
      // Standard mode preserves >= 44px touch targets
      expect(standardUndoBtn.height).toBeGreaterThanOrEqual(44);
      // Compact top chrome must save significant vertical space compared to Standard mode
      expect(standard360.totalHeight - compact360.totalHeight).toBeGreaterThanOrEqual(60);

      // 2. Reload verifies layoutDensity="standard" persists across reloads
      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
      await expect(page.locator('html')).toHaveAttribute('data-layout-density', 'standard', { timeout: 15_000 });

      // 3. Switch back to Auto, collapse Markdown helper bar, verify height drop & persistence
      await openDisplaySettingsOnViewport(page);
      await page
        .locator('.tt-display-settings-bar')
        .getByRole('group', { name: 'レイアウト' })
        .getByRole('button', { name: '自動' })
        .click();
      await expect(page.locator('html')).toHaveAttribute('data-layout-density', 'auto');
      await closeDisplaySettingsOnViewport(page);

      const hideHelperBtn = page
        .locator('.tt-editor-toolbar')
        .getByRole('button', { name: 'Markdown 入力補助を折りたたむ' });
      await expect(hideHelperBtn).toBeVisible();
      await expect(hideHelperBtn).toHaveAttribute('aria-expanded', 'true');
      await hideHelperBtn.click();

      await expect(page.locator('.tt-md-helper-bar')).toHaveCount(0);
      const showHelperBtn = page
        .locator('.tt-editor-toolbar')
        .getByRole('button', { name: 'Markdown 入力補助を表示' });
      await expect(showHelperBtn).toHaveAttribute('aria-expanded', 'false');
      const collapsed360 = await measureTopChrome(page);
      expect(collapsed360.helperBar).toBeNull();
      expect(collapsed360.totalHeight).toBeLessThan(compact360.totalHeight - 20);

      // Reload verifies mdHelperCollapsed persists (wait for editor toolbar toggle first to avoid false positive)
      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
      const reloadedShowHelperBtn = page
        .locator('.tt-editor-toolbar')
        .getByRole('button', { name: 'Markdown 入力補助を表示' });
      await reloadedShowHelperBtn.waitFor({ state: 'visible', timeout: 15_000 });
      await expect(reloadedShowHelperBtn).toHaveAttribute('aria-expanded', 'false');
      await expect(page.locator('.tt-md-helper-bar')).toHaveCount(0);

      // Re-expand helper bar
      await reloadedShowHelperBtn.click();
      await expect(page.locator('.tt-md-helper-bar')).toBeVisible();

      // 4. Desktop wide viewport (1280x800): Auto keeps Standard 2-pane, manual Compact keeps 2-pane while slimming chrome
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

        // Auto on 1280px uses normal desktop sizing with 2-pane sidebar and Split tab
        await expect(desktopPage.locator('.tt-sidebar')).toBeVisible();
        await expect(desktopPage.getByRole('tab', { name: '分割' })).toBeVisible();
        await expect(desktopPage.locator('.tt-editor-toolbar').getByRole('button', { name: '一覧へ' })).toBeHidden();
        const desktopAuto = await measureTopChrome(desktopPage);
        const desktopAutoSave = desktopAuto.toolbarButtons.find((b) => b.label === '保存');
        expect(desktopAutoSave, 'Save button must be visible on desktop toolbar').toBeDefined();
        expect(desktopAutoSave.height).toBeGreaterThanOrEqual(38);

        // Manual Compact on 1280px keeps 2-pane + Split tab + hidden 一覧へ, while slimming controls
        await desktopPage.locator('.tt-header').getByRole('button', { name: '表示' }).click();
        await desktopPage
          .locator('.tt-display-settings-bar')
          .getByRole('group', { name: 'レイアウト' })
          .getByRole('button', { name: 'コンパクト' })
          .click();
        await expect(desktopPage.locator('html')).toHaveAttribute('data-layout-density', 'compact');
        await desktopPage.locator('.tt-header').getByRole('button', { name: '表示' }).click();
        await desktopPage.locator('.tt-display-settings-bar').waitFor({ state: 'hidden', timeout: 10_000 });

        await expect(desktopPage.locator('.tt-sidebar')).toBeVisible();
        await expect(desktopPage.getByRole('tab', { name: '分割' })).toBeVisible();
        await expect(desktopPage.locator('.tt-editor-toolbar').getByRole('button', { name: '一覧へ' })).toBeHidden();
        const desktopCompact = await measureTopChrome(desktopPage);
        expect(desktopCompact.densityAttr).toBe('compact');
        const desktopCompactSave = desktopCompact.toolbarButtons.find((b) => b.label === '保存');
        expect(desktopCompactSave, 'Save button must be visible on desktop compact toolbar').toBeDefined();
        expect(desktopCompactSave.height).toBeLessThanOrEqual(34);
        expect(desktopCompact.totalHeight).toBeLessThan(desktopAuto.totalHeight - 15);

        // Clean up created test document via UI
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
