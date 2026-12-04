import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getExtraHeaders,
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

async function clickToolbarMenuAction(page, label) {
  await page.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' }).click();
  const panel = page.locator('.tt-editor-toolbar .tt-overflow-panel.tt-overflow-open');
  await expect(panel).toBeVisible();
  await panel.getByRole('button', { name: label }).click();
}

test.describe('MT-55: Compact Editor Sub-Panels — Search, Organize, Extensions & Revision History (M41)', () => {
  test('compacts all four editor sub-panels on 360px/320px touch viewports without horizontal overflow while preserving standard 44px', async ({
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
      const { creds: user } = await loginOrRegisterShared(page, api, 'm41');
      if (!user) {
        test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
        return;
      }
      await api.login(user.username, user.password);

      // Seed a document with folder/tag and 2 revisions so all 4 sub-panels have rich content
      const created = await api.createDocument({
        title: '00-M41 サブパネル検証文書',
        body: '# 初版見出し\n\n検索対象のキーワードを含む最初の本文です。',
        format: 'markdown',
        folder: 'work/notes',
        tags: ['重要', 'M41'],
      });
      docId = created.id;

      await api.updateDocument(docId, {
        title: '00-M41 サブパネル検証文書',
        body: '# 第2版見出し\n\n検索対象のキーワードを更新した2版目の本文です。\n追加行も含みます。',
        format: 'markdown',
        folder: 'work/notes',
        tags: ['重要', 'M41'],
        base_revision: created.revision,
      });

      await openApp(page);
      await page.locator(`.tt-doc-select-btn[href$="/documents/${docId}"]`).click();
      await page.locator('.cm-content').waitFor({ state: 'visible' });

      // 1. Search & Replace panel (360px & 320px)
      await clickToolbarMenuAction(page, '検索・置換');
      await expect(page.locator('.tt-search-panel')).toBeVisible();
      const replaceAllBtn = page.locator('.tt-search-panel').getByRole('button', { name: 'すべて置換' });
      if (!(await replaceAllBtn.isVisible().catch(() => false))) {
        await page.locator('.tt-search-panel').getByRole('button', { name: '置換欄' }).click();
      }
      await expect(replaceAllBtn).toBeVisible();

      const measureSearchPanel = async () =>
        await page.evaluate(() => {
          const panel = document.querySelector('.tt-search-panel');
          const field = document.querySelector('.tt-search-panel .tt-search-field');
          const btn = document.querySelector('.tt-search-panel .tt-btn-xs');
          return {
            height: panel ? panel.getBoundingClientRect().height : 0,
            overflowX: panel ? panel.scrollWidth - panel.clientWidth : 0,
            fieldHeight: field ? field.getBoundingClientRect().height : 0,
            btnHeight: btn ? btn.getBoundingClientRect().height : 0,
          };
        });

      const searchCompact360 = await measureSearchPanel();
      expect(searchCompact360.overflowX).toBeLessThanOrEqual(2);
      expect(searchCompact360.fieldHeight).toBeGreaterThan(0);
      expect(searchCompact360.fieldHeight).toBeLessThan(36);
      expect(searchCompact360.btnHeight).toBeGreaterThan(0);
      expect(searchCompact360.btnHeight).toBeLessThan(36);

      await page.setViewportSize({ width: 320, height: 568 });
      await page.waitForTimeout(200);
      await expect(replaceAllBtn).toBeVisible();
      const searchCompact320 = await measureSearchPanel();
      expect(searchCompact320.overflowX).toBeLessThanOrEqual(2);
      expect(searchCompact320.btnHeight).toBeGreaterThan(0);
      expect(searchCompact320.btnHeight).toBeLessThan(36);

      await page.setViewportSize({ width: 360, height: 640 });
      await page.waitForTimeout(200);
      await page.locator('.tt-search-panel').getByRole('button', { name: '閉じる' }).click();
      await expect(page.locator('.tt-search-panel')).toHaveCount(0);

      // 2. Metadata / Organize panel (completes M35 chips)
      await clickToolbarMenuAction(page, '整理');
      await expect(page.locator('.tt-metadata-panel')).toBeVisible();
      const metaCompact = await page.evaluate(() => {
        const panel = document.querySelector('.tt-metadata-panel');
        const sel = document.querySelector('.tt-metadata-panel .tt-select');
        const inp = document.querySelector('.tt-metadata-panel .tt-input');
        const chip = document.querySelector('.tt-metadata-panel .tt-suggestion-chip');
        return {
          overflowX: panel ? panel.scrollWidth - panel.clientWidth : 0,
          selectHeight: sel ? sel.getBoundingClientRect().height : 0,
          inputHeight: inp ? inp.getBoundingClientRect().height : 0,
          chipHeight: chip ? chip.getBoundingClientRect().height : 0,
        };
      });
      expect(metaCompact.overflowX).toBeLessThanOrEqual(2);
      expect(metaCompact.selectHeight).toBeGreaterThan(0);
      expect(metaCompact.selectHeight).toBeLessThan(36);
      expect(metaCompact.inputHeight).toBeGreaterThan(0);
      expect(metaCompact.inputHeight).toBeLessThan(36);
      expect(metaCompact.chipHeight).toBeGreaterThan(0);
      expect(metaCompact.chipHeight).toBeLessThan(36);

      await clickToolbarMenuAction(page, '整理');
      await expect(page.locator('.tt-metadata-panel')).toHaveCount(0);

      // 3. Extensions Management panel (M27 backlog + .tt-select-compact + 320px wrap safety)
      await clickToolbarMenuAction(page, '拡張機能');
      await expect(page.locator('.tt-ext-panel')).toBeVisible();
      // Ensure RubyTools (which exposes .tt-select-compact parameter controls) is enabled
      const rubyCard = page.locator('.tt-ext-card', { hasText: 'ルビ・傍点変換' });
      const rubyToggle = rubyCard.locator('.tt-ext-toggle input[type="checkbox"]');
      if (!(await rubyToggle.isChecked())) {
        await rubyToggle.click();
      }
      await expect(rubyCard.locator('.tt-select-compact').first()).toBeVisible();

      const measureExtPanel = async () =>
        await page.evaluate(() => {
          const panel = document.querySelector('.tt-ext-panel');
          const body = document.querySelector('.tt-ext-panel-body');
          const closeBtn = document.querySelector('.tt-ext-panel .tt-history-header .tt-btn-xs');
          const toggle = document.querySelector('.tt-ext-panel .tt-ext-toggle');
          const cmdBtn = document.querySelector('.tt-ext-panel .tt-ext-cmd-row .tt-btn-xs');
          const compactSelect = document.querySelector('.tt-ext-panel .tt-select-compact');
          return {
            panelOverflowX: panel ? panel.scrollWidth - panel.clientWidth : 0,
            bodyOverflowX: body ? body.scrollWidth - body.clientWidth : 0,
            closeBtnHeight: closeBtn ? closeBtn.getBoundingClientRect().height : 0,
            toggleHeight: toggle ? toggle.getBoundingClientRect().height : 0,
            cmdBtnHeight: cmdBtn ? cmdBtn.getBoundingClientRect().height : 0,
            compactSelectHeight: compactSelect ? compactSelect.getBoundingClientRect().height : 0,
          };
        });

      const extCompact360 = await measureExtPanel();
      expect(extCompact360.panelOverflowX).toBeLessThanOrEqual(2);
      expect(extCompact360.bodyOverflowX).toBeLessThanOrEqual(2);
      expect(extCompact360.closeBtnHeight).toBeGreaterThan(0);
      expect(extCompact360.closeBtnHeight).toBeLessThan(36);
      expect(extCompact360.toggleHeight).toBeGreaterThan(0);
      expect(extCompact360.toggleHeight).toBeLessThan(36);
      expect(extCompact360.cmdBtnHeight).toBeGreaterThan(0);
      expect(extCompact360.cmdBtnHeight).toBeLessThan(36);
      expect(extCompact360.compactSelectHeight).toBeGreaterThan(0);
      expect(extCompact360.compactSelectHeight).toBeLessThan(36);

      await page.setViewportSize({ width: 320, height: 568 });
      await page.waitForTimeout(200);
      const extCompact320 = await measureExtPanel();
      expect(extCompact320.panelOverflowX).toBeLessThanOrEqual(2);
      expect(extCompact320.bodyOverflowX).toBeLessThanOrEqual(2);

      await page.setViewportSize({ width: 360, height: 640 });
      await page.waitForTimeout(200);
      await page.locator('.tt-ext-panel').getByRole('button', { name: '閉じる' }).click();
      await expect(page.locator('.tt-ext-panel')).toHaveCount(0);

      // 4. Revision History & 2-version Compare panel (360px & 320px)
      await clickToolbarMenuAction(page, '履歴');
      await expect(page.locator('.tt-history-panel')).toBeVisible();
      await expect(page.locator('.tt-rev-tabs')).toBeVisible();
      await page.locator('.tt-rev-tabs').getByRole('tab', { name: '2版比較' }).click();
      await expect(page.locator('.tt-compare-bar')).toBeVisible();

      const measureHistoryPanel = async () =>
        await page.evaluate(() => {
          const panel = document.querySelector('.tt-history-panel');
          const listCol = document.querySelector('.tt-history-list-col');
          const tabBtn = document.querySelector('.tt-rev-tabs .tt-seg-btn');
          const cmpSel = document.querySelector('.tt-compare-bar .tt-select');
          const cmpBtn = document.querySelector('.tt-compare-bar .tt-btn');
          return {
            overflowX: panel ? panel.scrollWidth - panel.clientWidth : 0,
            listColHeight: listCol ? listCol.getBoundingClientRect().height : 0,
            tabBtnHeight: tabBtn ? tabBtn.getBoundingClientRect().height : 0,
            cmpSelHeight: cmpSel ? cmpSel.getBoundingClientRect().height : 0,
            cmpBtnHeight: cmpBtn ? cmpBtn.getBoundingClientRect().height : 0,
          };
        });

      const historyCompact360 = await measureHistoryPanel();
      expect(historyCompact360.overflowX).toBeLessThanOrEqual(2);
      expect(historyCompact360.listColHeight).toBeGreaterThan(0);
      expect(historyCompact360.listColHeight).toBeLessThanOrEqual(155);
      expect(historyCompact360.tabBtnHeight).toBeGreaterThan(0);
      expect(historyCompact360.tabBtnHeight).toBeLessThan(36);
      expect(historyCompact360.cmpSelHeight).toBeGreaterThan(0);
      expect(historyCompact360.cmpSelHeight).toBeLessThan(36);
      expect(historyCompact360.cmpBtnHeight).toBeGreaterThan(0);
      expect(historyCompact360.cmpBtnHeight).toBeLessThan(36);

      await page.setViewportSize({ width: 320, height: 568 });
      await page.waitForTimeout(200);
      const historyCompact320 = await measureHistoryPanel();
      expect(historyCompact320.overflowX).toBeLessThanOrEqual(2);

      // 5. Switch to Standard at 360x640 -> 44px touch targets restored on History & Search panels
      await page.setViewportSize({ width: 360, height: 640 });
      await page.waitForTimeout(200);
      await openDisplaySettingsOnViewport(page);
      await page.getByRole('group', { name: 'レイアウト' }).getByRole('button', { name: '標準' }).click();
      await expect(page.locator('html')).toHaveAttribute('data-layout-density', 'standard');
      await closeDisplaySettingsOnViewport(page);

      const historyStandard = await measureHistoryPanel();
      expect(historyStandard.tabBtnHeight).toBeGreaterThanOrEqual(44);
      expect(historyStandard.cmpSelHeight).toBeGreaterThanOrEqual(44);
      expect(historyStandard.cmpBtnHeight).toBeGreaterThanOrEqual(44);

      await page.locator('.tt-history-panel').getByRole('button', { name: '閉じる' }).click();
      await expect(page.locator('.tt-history-panel')).toHaveCount(0);

      // Verify Standard mode preserves 44px touch target on newly defined .tt-select-compact
      await clickToolbarMenuAction(page, '拡張機能');
      await expect(page.locator('.tt-ext-panel')).toBeVisible();
      const extStandard = await measureExtPanel();
      expect(extStandard.compactSelectHeight).toBeGreaterThanOrEqual(44);
      await page.locator('.tt-ext-panel').getByRole('button', { name: '閉じる' }).click();
      await expect(page.locator('.tt-ext-panel')).toHaveCount(0);

      await clickToolbarMenuAction(page, '検索・置換');
      await expect(page.locator('.tt-search-panel')).toBeVisible();
      const replaceAllBtnStd = page.locator('.tt-search-panel').getByRole('button', { name: 'すべて置換' });
      if (!(await replaceAllBtnStd.isVisible().catch(() => false))) {
        await page.locator('.tt-search-panel').getByRole('button', { name: '置換欄' }).click();
      }
      await expect(replaceAllBtnStd).toBeVisible();
      const searchStandard = await measureSearchPanel();
      expect(searchStandard.fieldHeight).toBeGreaterThanOrEqual(44);
      expect(searchStandard.btnHeight).toBeGreaterThanOrEqual(44);
      expect(searchStandard.height).toBeGreaterThan(searchCompact360.height + 30);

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
