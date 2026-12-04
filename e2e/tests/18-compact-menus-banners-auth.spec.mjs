import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getExtraHeaders,
  loginOrRegisterShared,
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

test.describe('MT-54: Compact Menus, Display Settings Bar, Banners, Toasts & Auxiliary Views (M40)', () => {
  test('aligns M38 version button, compacts overflow menus, banners, toast, auth screen, and preview padding while preserving standard 44px', async ({
    browser,
  }) => {
    const api = new LiveApiClient();
    let activeDocId = null;
    let trashDocId = null;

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
      // 1. Unauthenticated auth screen + display settings bar (M38 version button alignment)
      await openApp(page);
      await page.locator('.tt-auth-card').waitFor({ state: 'visible', timeout: 20_000 });

      // Check registration tab (largest auth form) on 360x640 and 320x568
      const regTab = page.locator('.tt-auth-card').getByRole('tab', { name: '新規登録' });
      const hasRegTab = await regTab.isVisible().catch(() => false);
      if (hasRegTab) {
        await regTab.click();
        await expect(page.locator('input[name="password_confirm"]')).toBeVisible();
      }

      const measureAuthCard = async () =>
        await page.evaluate(() => {
          const card = document.querySelector('.tt-auth-card');
          const seg = document.querySelector('.tt-auth-card .tt-segmented .tt-seg-btn');
          const input = document.querySelector('.tt-auth-form .tt-input');
          const submit = document.querySelector('.tt-auth-card .tt-auth-submit');
          return {
            cardHeight: card ? card.getBoundingClientRect().height : 0,
            cardOverflowX: card ? card.scrollWidth - card.clientWidth : 0,
            segHeight: seg ? seg.getBoundingClientRect().height : 0,
            inputHeight: input ? input.getBoundingClientRect().height : 0,
            submitHeight: submit ? submit.getBoundingClientRect().height : 0,
          };
        });

      const authCompact360 = await measureAuthCard();
      expect(authCompact360.cardOverflowX).toBeLessThanOrEqual(2);
      if (hasRegTab) {
        expect(authCompact360.segHeight).toBeGreaterThan(0);
        expect(authCompact360.segHeight).toBeLessThan(40);
      }
      expect(authCompact360.inputHeight).toBeGreaterThan(0);
      expect(authCompact360.inputHeight).toBeLessThan(40);
      expect(authCompact360.submitHeight).toBeGreaterThan(0);
      expect(authCompact360.submitHeight).toBeLessThan(40);

      // Extra-narrow 320x568 auth card safeguard
      await page.setViewportSize({ width: 320, height: 568 });
      await page.waitForTimeout(200);
      const authCompact320 = await measureAuthCard();
      expect(authCompact320.cardOverflowX).toBeLessThanOrEqual(2);
      expect(authCompact320.inputHeight).toBeGreaterThan(0);
      expect(authCompact320.inputHeight).toBeLessThan(40);
      expect(authCompact320.submitHeight).toBeGreaterThan(0);
      expect(authCompact320.submitHeight).toBeLessThan(40);

      await page.setViewportSize({ width: 360, height: 640 });
      await page.waitForTimeout(200);

      // Display settings bar: M38 .tt-version-trigger-btn matches .tt-seg-btn compact height
      await openDisplaySettingsOnViewport(page);
      const displayCompact = await page.evaluate(() => {
        const bar = document.querySelector('.tt-display-settings-bar');
        const seg = document.querySelector('.tt-display-settings-bar .tt-seg-btn');
        const verBtn = document.querySelector('.tt-display-settings-bar .tt-version-trigger-btn');
        return {
          barOverflowX: bar ? bar.scrollWidth - bar.clientWidth : 0,
          segHeight: seg ? seg.getBoundingClientRect().height : 0,
          verHeight: verBtn ? verBtn.getBoundingClientRect().height : 0,
        };
      });
      expect(displayCompact.barOverflowX).toBeLessThanOrEqual(2);
      expect(displayCompact.segHeight).toBeGreaterThan(0);
      expect(displayCompact.verHeight).toBeGreaterThan(0);
      expect(displayCompact.verHeight).toBeLessThan(36);
      expect(Math.abs(displayCompact.verHeight - displayCompact.segHeight)).toBeLessThanOrEqual(4);

      // Switch to Standard -> 44px restored on version button and auth inputs/submit
      await page.getByRole('group', { name: 'レイアウト' }).getByRole('button', { name: '標準' }).click();
      await expect(page.locator('html')).toHaveAttribute('data-layout-density', 'standard');
      const displayAndAuthStandard = await page.evaluate(() => {
        const card = document.querySelector('.tt-auth-card');
        const input = document.querySelector('.tt-auth-form .tt-input');
        const submit = document.querySelector('.tt-auth-card .tt-auth-submit');
        const verBtn = document.querySelector('.tt-display-settings-bar .tt-version-trigger-btn');
        return {
          cardHeight: card ? card.getBoundingClientRect().height : 0,
          inputHeight: input ? input.getBoundingClientRect().height : 0,
          submitHeight: submit ? submit.getBoundingClientRect().height : 0,
          verHeight: verBtn ? verBtn.getBoundingClientRect().height : 0,
        };
      });
      expect(displayAndAuthStandard.verHeight).toBeGreaterThanOrEqual(44);
      expect(displayAndAuthStandard.inputHeight).toBeGreaterThanOrEqual(44);
      expect(displayAndAuthStandard.submitHeight).toBeGreaterThanOrEqual(44);
      expect(displayAndAuthStandard.cardHeight).toBeGreaterThan(authCompact360.cardHeight + 40);

      // Switch back to Auto and close display settings bar
      await page.getByRole('group', { name: 'レイアウト' }).getByRole('button', { name: '自動' }).click();
      await expect(page.locator('html')).toHaveAttribute('data-layout-density', 'auto');
      await closeDisplaySettingsOnViewport(page);

      // 2. Log in and seed active Markdown doc + trashed doc
      const { creds: user } = await loginOrRegisterShared(page, api, 'm40');
      if (!user) {
        test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
        return;
      }
      await api.login(user.username, user.password);

      const activeDoc = await api.createDocument({
        title: '00-M40 コンパクト検証文書',
        body: '# M40 見出し\n\nプレビュー余白とメニュー圧縮の確認本文です。',
        format: 'markdown',
      });
      activeDocId = activeDoc.id;

      const trashDoc = await api.createDocument({
        title: '00-M40 ゴミ箱バナー文書',
        body: 'ゴミ箱閲覧専用バナー確認用',
        format: 'plain_text',
      });
      trashDocId = trashDoc.id;
      await api.softDeleteDocument(trashDocId);

      await openApp(page);
      await expect(page.locator('.tt-doc-list')).toContainText('00-M40 コンパクト検証文書');

      // 3. Header overflow menu compact sizing
      await page.locator('.tt-header').getByRole('button', { name: 'メニュー' }).click();
      await expect(page.locator('.tt-header .tt-overflow-panel.tt-overflow-open')).toBeVisible();
      const headerMenuCompact = await page.evaluate(() => {
        const panel = document.querySelector('.tt-header .tt-overflow-panel.tt-overflow-open');
        const btn = panel ? panel.querySelector('.tt-btn') : null;
        return {
          overflowX: panel ? panel.scrollWidth - panel.clientWidth : 0,
          btnHeight: btn ? btn.getBoundingClientRect().height : 0,
        };
      });
      expect(headerMenuCompact.overflowX).toBeLessThanOrEqual(2);
      expect(headerMenuCompact.btnHeight).toBeGreaterThan(0);
      expect(headerMenuCompact.btnHeight).toBeLessThan(38);
      await page.locator('.tt-overflow-backdrop').click({ position: { x: 10, y: 10 } });
      await expect(page.locator('.tt-overflow-backdrop')).toHaveCount(0);

      // 4. Trashed document read-only banner compact height
      await page.getByRole('tab', { name: 'ゴミ箱' }).click();
      await page.locator(`.tt-doc-select-btn[href$="/documents/${trashDocId}"]`).click();
      await expect(page.locator('.tt-editor-shell .tt-banner-warn')).toBeVisible();
      const bannerCompact = await page.evaluate(() => {
        const banner = document.querySelector('.tt-editor-shell .tt-banner-warn');
        return {
          height: banner ? banner.getBoundingClientRect().height : 0,
          overflowX: banner ? banner.scrollWidth - banner.clientWidth : 0,
        };
      });
      expect(bannerCompact.overflowX).toBeLessThanOrEqual(2);
      expect(bannerCompact.height).toBeGreaterThan(0);
      expect(bannerCompact.height).toBeLessThan(70);

      // Return to active doc
      await page.locator('.tt-editor-toolbar').getByRole('button', { name: '一覧へ' }).click();
      await page.getByRole('tab', { name: '文書' }).click();
      await page.locator(`.tt-doc-select-btn[href$="/documents/${activeDocId}"]`).click();
      await page.locator('.cm-content').waitFor({ state: 'visible' });

      // 5. Editor toolbar 8-item overflow menu compact sizing & viewport fit
      await page.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' }).click();
      await expect(page.locator('.tt-editor-toolbar .tt-overflow-panel.tt-overflow-open')).toBeVisible();
      const toolbarMenuCompact = await page.evaluate(() => {
        const panel = document.querySelector('.tt-editor-toolbar .tt-overflow-panel.tt-overflow-open');
        const btn = panel ? panel.querySelector('.tt-btn') : null;
        const rect = panel ? panel.getBoundingClientRect() : null;
        return {
          overflowX: panel ? panel.scrollWidth - panel.clientWidth : 0,
          btnHeight: btn ? btn.getBoundingClientRect().height : 0,
          bottom: rect ? rect.bottom : 0,
          viewportHeight: window.innerHeight,
        };
      });
      expect(toolbarMenuCompact.overflowX).toBeLessThanOrEqual(2);
      expect(toolbarMenuCompact.btnHeight).toBeGreaterThan(0);
      expect(toolbarMenuCompact.btnHeight).toBeLessThan(38);
      expect(toolbarMenuCompact.bottom).toBeLessThanOrEqual(toolbarMenuCompact.viewportHeight + 1);
      await page.locator('.tt-overflow-backdrop').click({ position: { x: 10, y: 10 } });
      await expect(page.locator('.tt-overflow-backdrop')).toHaveCount(0);

      // 6. Save -> verify compact floating toast sizing
      await setEditorBody(page, '# M40 見出し\n\n保存してトーストを確認します。');
      await saveDocumentViaUi(page);
      await expect(page.locator('.tt-toast')).toBeVisible();
      const toastCompact = await page.evaluate(() => {
        const toast = document.querySelector('.tt-toast');
        const closeBtn = document.querySelector('.tt-toast-close');
        return {
          toastHeight: toast ? toast.getBoundingClientRect().height : 0,
          closeHeight: closeBtn ? closeBtn.getBoundingClientRect().height : 0,
        };
      });
      expect(toastCompact.toastHeight).toBeGreaterThan(0);
      expect(toastCompact.toastHeight).toBeLessThan(44);
      expect(toastCompact.closeHeight).toBeGreaterThan(0);
      expect(toastCompact.closeHeight).toBeLessThanOrEqual(30);

      // 7. Preview pane padding compression on 360px and 320px vs Standard mode
      await page.getByRole('tab', { name: 'プレビュー' }).click();
      await expect(page.locator('.tt-preview-pane')).toBeVisible();

      const previewPadCompact360 = await page.evaluate(() => {
        const pane = document.querySelector('.tt-preview-pane');
        const style = pane ? window.getComputedStyle(pane) : null;
        return {
          padLeft: style ? parseFloat(style.paddingLeft) : 0,
          overflowX: pane ? pane.scrollWidth - pane.clientWidth : 0,
        };
      });
      expect(previewPadCompact360.overflowX).toBeLessThanOrEqual(2);
      expect(previewPadCompact360.padLeft).toBeGreaterThan(0);
      expect(previewPadCompact360.padLeft).toBeLessThanOrEqual(13);

      await page.setViewportSize({ width: 320, height: 568 });
      await page.waitForTimeout(200);
      const previewPadCompact320 = await page.evaluate(() => {
        const pane = document.querySelector('.tt-preview-pane');
        const style = pane ? window.getComputedStyle(pane) : null;
        return {
          padLeft: style ? parseFloat(style.paddingLeft) : 0,
          overflowX: pane ? pane.scrollWidth - pane.clientWidth : 0,
        };
      });
      expect(previewPadCompact320.overflowX).toBeLessThanOrEqual(2);
      expect(previewPadCompact320.padLeft).toBeGreaterThan(0);
      expect(previewPadCompact320.padLeft).toBeLessThanOrEqual(10);

      // Switch to Standard at 360x640 -> preview padding and toolbar overflow buttons restore standard sizes
      await page.setViewportSize({ width: 360, height: 640 });
      await page.waitForTimeout(200);
      await openDisplaySettingsOnViewport(page);
      await page.getByRole('group', { name: 'レイアウト' }).getByRole('button', { name: '標準' }).click();
      await expect(page.locator('html')).toHaveAttribute('data-layout-density', 'standard');
      await closeDisplaySettingsOnViewport(page);

      const previewPadStandard = await page.evaluate(() => {
        const pane = document.querySelector('.tt-preview-pane');
        return pane ? parseFloat(window.getComputedStyle(pane).paddingLeft) : 0;
      });
      expect(previewPadStandard).toBeGreaterThan(previewPadCompact360.padLeft + 4);

      await page.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' }).click();
      await expect(page.locator('.tt-editor-toolbar .tt-overflow-panel.tt-overflow-open')).toBeVisible();
      const toolbarMenuStandardBtn = await page.evaluate(() => {
        const btn = document.querySelector('.tt-editor-toolbar .tt-overflow-panel.tt-overflow-open .tt-btn');
        return btn ? btn.getBoundingClientRect().height : 0;
      });
      expect(toolbarMenuStandardBtn).toBeGreaterThanOrEqual(44);
      await page.locator('.tt-overflow-backdrop').click({ position: { x: 10, y: 10 } });
      await expect(page.locator('.tt-overflow-backdrop')).toHaveCount(0);

      expect(errors.pageErrors).toEqual([]);
      expect(errors.consoleErrors).toEqual([]);
    } finally {
      await mobileCtx.close();
      if (activeDocId) {
        await api.softDeleteDocument(activeDocId).catch(() => {});
        await api.permanentDeleteDocument(activeDocId).catch(() => {});
      }
      if (trashDocId) {
        await api.softDeleteDocument(trashDocId).catch(() => {});
        await api.permanentDeleteDocument(trashDocId).catch(() => {});
      }
    }
  });
});
