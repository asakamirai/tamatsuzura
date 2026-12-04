import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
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

async function clickHeaderMenuAction(page, locatorFn) {
  await page.locator('.tt-header').getByRole('button', { name: 'メニュー' }).click();
  const panel = page.locator('.tt-header .tt-overflow-panel.tt-overflow-open');
  await expect(panel).toBeVisible();
  await locatorFn(panel).click();
}

async function clickToolbarMenuAction(page, label) {
  await page.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' }).click();
  const panel = page.locator('.tt-editor-toolbar .tt-overflow-panel.tt-overflow-open');
  await expect(panel).toBeVisible();
  await panel.getByRole('button', { name: label }).click();
}

async function measureModal(page, cardSelector) {
  return await page.evaluate((sel) => {
    const backdrop = document.querySelector('.tt-modal-backdrop');
    const card = document.querySelector(sel);
    const btn = card ? card.querySelector('.tt-modal-actions .tt-btn') || card.querySelector('.tt-btn') : null;
    const btnXs = card ? card.querySelector('.tt-btn-xs') : null;
    const input = card ? card.querySelector('.tt-input, .tt-select') : null;
    const cardStyle = card ? window.getComputedStyle(card) : null;
    const backdropStyle = backdrop ? window.getComputedStyle(backdrop) : null;
    const cardRect = card ? card.getBoundingClientRect() : null;
    return {
      cardWidth: cardRect ? cardRect.width : 0,
      cardOverflowX: card ? card.scrollWidth - card.clientWidth : 0,
      cardPadLeft: cardStyle ? parseFloat(cardStyle.paddingLeft) : 0,
      backdropPadLeft: backdropStyle ? parseFloat(backdropStyle.paddingLeft) : 0,
      btnHeight: btn ? btn.getBoundingClientRect().height : 0,
      btnXsHeight: btnXs ? btnXs.getBoundingClientRect().height : 0,
      inputHeight: input ? input.getBoundingClientRect().height : 0,
    };
  }, cardSelector);
}

test.describe('MT-56: Compact Modal Dialogs — Shared Shell & All Specialized Modals (M42)', () => {
  test('compacts modal chrome, inner width, inputs, and buttons across all modals on 360px/320px touch viewports while preserving standard 44px', async ({
    browser,
  }) => {
    const api = new LiveApiClient();
    let docId = null;

    const mobileCtx = await browser.newContext({
      viewport: { width: 360, height: 640 },
      hasTouch: true,
      isMobile: true,
      locale: 'ja-JP',
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      extraHTTPHeaders: getExtraHeaders(),
    });
    const page = await mobileCtx.newPage();
    const errors = attachErrorCollectors(page);

    try {
      await openApp(page);
      const { creds: user } = await loginOrRegisterShared(page, api, 'm42');
      if (!user) {
        test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
        return;
      }
      await api.login(user.username, user.password);

      const created = await api.createDocument({
        title: '00-M42 モーダル検証文書',
        body: '共通1行目\n元の本文行\n共通最終行',
        format: 'markdown',
      });
      docId = created.id;

      await openApp(page);
      await expect(page.locator('.tt-doc-list')).toContainText('00-M42 モーダル検証文書');

      // 1. Version Info Modal (360px & 320px)
      await openDisplaySettingsOnViewport(page);
      await page.locator('.tt-display-settings-bar .tt-version-trigger-btn').click();
      await expect(page.locator('.tt-version-modal')).toBeVisible();
      const verCompact360 = await measureModal(page, '.tt-version-modal');
      expect(verCompact360.cardOverflowX).toBeLessThanOrEqual(2);
      expect(verCompact360.backdropPadLeft).toBeLessThanOrEqual(10);
      expect(verCompact360.cardPadLeft).toBeLessThanOrEqual(14);
      expect(verCompact360.cardWidth).toBeGreaterThanOrEqual(338);
      expect(verCompact360.btnHeight).toBeGreaterThan(0);
      expect(verCompact360.btnHeight).toBeLessThan(36);

      await page.setViewportSize({ width: 320, height: 568 });
      await page.waitForTimeout(200);
      const verCompact320 = await measureModal(page, '.tt-version-modal');
      expect(verCompact320.cardOverflowX).toBeLessThanOrEqual(2);
      expect(verCompact320.cardWidth).toBeGreaterThanOrEqual(305);

      await page.setViewportSize({ width: 360, height: 640 });
      await page.waitForTimeout(200);
      await page.locator('.tt-version-modal').getByRole('button', { name: '閉じる' }).click();
      await expect(page.locator('.tt-version-modal')).toHaveCount(0);

      // 2. Account Settings Modal
      await clickHeaderMenuAction(page, (panel) => panel.locator('.tt-user-pill-btn'));
      await expect(page.locator('.tt-account-modal')).toBeVisible();
      const acctCompact = await measureModal(page, '.tt-account-modal');
      expect(acctCompact.cardOverflowX).toBeLessThanOrEqual(2);
      expect(acctCompact.inputHeight).toBeGreaterThan(0);
      expect(acctCompact.inputHeight).toBeLessThan(38);
      expect(acctCompact.btnHeight).toBeGreaterThan(0);
      expect(acctCompact.btnHeight).toBeLessThan(36);
      await page.locator('.tt-account-modal').getByRole('button', { name: '閉じる' }).click();
      await expect(page.locator('.tt-account-modal')).toHaveCount(0);

      // 3. Keyboard Shortcuts Modal (verify subtitle margin: 0 & compact label font-size)
      await clickHeaderMenuAction(page, (panel) => panel.getByRole('button', { name: 'ショートカット' }));
      await expect(page.locator('.tt-shortcuts-modal')).toBeVisible();
      const shortcutsCompact = await page.evaluate(() => {
        const card = document.querySelector('.tt-shortcuts-modal');
        const sub = document.querySelector('.tt-shortcuts-subtitle');
        const label = document.querySelector('.tt-shortcuts-label');
        const btn = document.querySelector('.tt-shortcuts-modal .tt-btn');
        return {
          cardOverflowX: card ? card.scrollWidth - card.clientWidth : 0,
          subMarginBottom: sub ? parseFloat(window.getComputedStyle(sub).marginBottom) : -1,
          labelFontSize: label ? parseFloat(window.getComputedStyle(label).fontSize) : 0,
          btnHeight: btn ? btn.getBoundingClientRect().height : 0,
        };
      });
      expect(shortcutsCompact.cardOverflowX).toBeLessThanOrEqual(2);
      expect(shortcutsCompact.subMarginBottom).toBe(0);
      expect(shortcutsCompact.labelFontSize).toBeGreaterThan(0);
      expect(shortcutsCompact.labelFontSize).toBeLessThanOrEqual(13);
      expect(shortcutsCompact.btnHeight).toBeGreaterThan(0);
      expect(shortcutsCompact.btnHeight).toBeLessThan(36);
      await page.locator('.tt-shortcuts-modal').getByRole('button', { name: '閉じる' }).click();
      await expect(page.locator('.tt-shortcuts-modal')).toHaveCount(0);

      // Open document to test editor-scoped modals
      await page.locator(`.tt-doc-select-btn[href$="/documents/${docId}"]`).click();
      await page.locator('.cm-content').waitFor({ state: 'visible' });

      // 4. Command Palette Modal
      await clickToolbarMenuAction(page, 'コマンド');
      await expect(page.locator('.tt-command-palette')).toBeVisible();
      const paletteCompact = await measureModal(page, '.tt-command-palette');
      expect(paletteCompact.cardOverflowX).toBeLessThanOrEqual(2);
      expect(paletteCompact.inputHeight).toBeGreaterThan(0);
      expect(paletteCompact.inputHeight).toBeLessThan(38);
      expect(paletteCompact.btnHeight).toBeGreaterThan(0);
      expect(paletteCompact.btnHeight).toBeLessThan(36);
      await page.locator('.tt-command-palette').getByRole('button', { name: '閉じる' }).click();
      await expect(page.locator('.tt-command-palette')).toHaveCount(0);

      // 5. Export Conversion Modal
      await clickToolbarMenuAction(page, '形式変換出力');
      await expect(page.locator('.tt-export-modal')).toBeVisible();
      const exportCompact = await measureModal(page, '.tt-export-modal');
      expect(exportCompact.cardOverflowX).toBeLessThanOrEqual(2);
      expect(exportCompact.inputHeight).toBeGreaterThan(0);
      expect(exportCompact.inputHeight).toBeLessThan(38);
      expect(exportCompact.btnHeight).toBeGreaterThan(0);
      expect(exportCompact.btnHeight).toBeLessThan(36);
      await page.locator('.tt-export-modal').getByRole('button', { name: 'キャンセル' }).click();
      await expect(page.locator('.tt-export-modal')).toHaveCount(0);

      // 6. Unsaved Navigation Modal (3-button shared modal shell)
      await setEditorBody(page, '共通1行目\nローカル側の競合変更\n共通最終行');
      await page.locator('.tt-editor-toolbar').getByRole('button', { name: '一覧へ' }).click();
      await expect(page.locator('.tt-modal-card')).toBeVisible();
      const unsavedCompact = await measureModal(page, '.tt-modal-card');
      expect(unsavedCompact.cardOverflowX).toBeLessThanOrEqual(2);
      expect(unsavedCompact.btnHeight).toBeGreaterThan(0);
      expect(unsavedCompact.btnHeight).toBeLessThan(36);
      await page.locator('.tt-modal-card').getByRole('button', { name: 'キャンセル' }).click();
      await expect(page.locator('.tt-modal-card')).toHaveCount(0);

      // 7. 3-Way Conflict Merge Modal (trigger 409 via server-side API update, then save locally)
      await api.updateDocument(docId, {
        title: '00-M42 モーダル検証文書',
        body: '共通1行目\nサーバ側の競合変更\n共通最終行',
        format: 'markdown',
        tags: [],
        base_revision: created.revision,
      });
      await page.locator('.tt-editor-toolbar').getByRole('button', { name: '保存' }).click();
      await expect(page.locator('.tt-conflict-banner')).toBeVisible({ timeout: 15_000 });
      await page.locator('.tt-conflict-banner').getByRole('button', { name: '3-way マージで解決' }).click();
      await expect(page.locator('.tt-merge-modal')).toBeVisible({ timeout: 15_000 });
      await expect(page.locator('.tt-merge-conflict-card')).toBeVisible();

      const mergeCompact360 = await measureModal(page, '.tt-merge-modal');
      expect(mergeCompact360.cardOverflowX).toBeLessThanOrEqual(2);
      expect(mergeCompact360.btnXsHeight).toBeGreaterThan(0);
      expect(mergeCompact360.btnXsHeight).toBeLessThan(34);
      expect(mergeCompact360.btnHeight).toBeGreaterThan(0);
      expect(mergeCompact360.btnHeight).toBeLessThan(36);

      await page.setViewportSize({ width: 320, height: 568 });
      await page.waitForTimeout(200);
      const mergeCompact320 = await measureModal(page, '.tt-merge-modal');
      expect(mergeCompact320.cardOverflowX).toBeLessThanOrEqual(2);

      await page.setViewportSize({ width: 360, height: 640 });
      await page.waitForTimeout(200);
      await page.locator('.tt-merge-modal').getByRole('button', { name: '閉じる' }).click();
      await expect(page.locator('.tt-merge-modal')).toHaveCount(0);

      // 8. Standard mode 44px touch target & wider chrome restoration
      await openDisplaySettingsOnViewport(page);
      await page.getByRole('group', { name: 'レイアウト' }).getByRole('button', { name: '標準' }).click();
      await expect(page.locator('html')).toHaveAttribute('data-layout-density', 'standard');

      await page.locator('.tt-display-settings-bar .tt-version-trigger-btn').click();
      await expect(page.locator('.tt-version-modal')).toBeVisible();
      const verStandard = await measureModal(page, '.tt-version-modal');
      expect(verStandard.btnHeight).toBeGreaterThanOrEqual(44);
      expect(verStandard.backdropPadLeft).toBeGreaterThan(verCompact360.backdropPadLeft + 4);
      expect(verStandard.cardPadLeft).toBeGreaterThan(verCompact360.cardPadLeft + 4);
      await page.locator('.tt-version-modal').getByRole('button', { name: '閉じる' }).click();
      await expect(page.locator('.tt-version-modal')).toHaveCount(0);
      await closeDisplaySettingsOnViewport(page);

      expect(errors.pageErrors).toEqual([]);
      expect(errors.consoleErrors).toEqual([]);
    } finally {
      await mobileCtx.close();
      if (docId) {
        await api.softDeleteDocument(docId).catch(() => {});
        await api.permanentDeleteDocument(docId).catch(() => {});
      }
    }
  });
});
