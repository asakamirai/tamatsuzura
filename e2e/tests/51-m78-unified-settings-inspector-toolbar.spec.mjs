import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  closeInspector,
  closeSettingsModal,
  closeToolbarMoreMenu,
  getEditorBody,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
  openInspectorTab,
  openSettingsModal,
  openToolbarMoreMenu,
  saveDocumentViaUi,
  setEditorBody,
} from '../helpers/live.mjs';

test.describe('M78 Phase 3: Unified Settings Modal, Document Inspector, Rationalized Toolbar, and Single-DOM Mobile Bars', () => {
  test('verifies RF-UI-01..RF-UI-04 across desktop, mobile 360px/320px, and unauthenticated/public-share contexts', async ({
    browser,
  }) => {
    test.setTimeout(180_000);
    const api = new LiveApiClient();
    const runTag = Date.now().toString(36);
    const createdDocIds = [];
    let origPrefs = null;

    const desktopCtx = await browser.newContext({
      viewport: { width: 1280, height: 860 },
      locale: 'ja-JP',
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      extraHTTPHeaders: getExtraHeaders(),
    });
    const mobileCtx = await browser.newContext({
      viewport: { width: 360, height: 640 },
      hasTouch: true,
      isMobile: true,
      locale: 'ja-JP',
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      extraHTTPHeaders: getExtraHeaders(),
    });
    const anonCtx = await browser.newContext({
      viewport: { width: 1280, height: 860 },
      locale: 'ja-JP',
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      extraHTTPHeaders: getExtraHeaders(),
    });

    try {
      // ------------------------------------------------------------------
      // 1. Unauthenticated: Settings modal shows 2 tabs (Display + About), zero legacy display bar
      // ------------------------------------------------------------------
      const page = await desktopCtx.newPage();
      const errors = attachErrorCollectors(page);
      await openApp(page);

      await expect(page.locator('.tt-display-settings-bar')).toHaveCount(0);
      await expect(page.locator('.tt-header .tt-header-theme-btn')).toBeVisible();
      await expect(page.locator('.tt-header .tt-header-settings-btn')).toBeVisible();

      const unauthModal = await openSettingsModal(page, 'display');
      await expect(unauthModal.locator('#tt-settings-tab-display')).toBeVisible();
      await expect(unauthModal.locator('#tt-settings-tab-about')).toBeVisible();
      await expect(unauthModal.locator('#tt-settings-tab-account')).toHaveCount(0);
      await expect(unauthModal.locator('#tt-settings-tab-extensions')).toHaveCount(0);
      await openSettingsModal(page, 'about');
      await expect(unauthModal).toContainText('クライアント（動作中）');
      await closeSettingsModal(page);

      // ------------------------------------------------------------------
      // 2. Authenticated Desktop: RF-UI-01 Settings Modal (5 tabs, CPM, single canonical sync control)
      // ------------------------------------------------------------------
      const auth = await loginOrRegisterShared(page, api, 'm78p3');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);
      origPrefs = await api.resetDisplayPreferencesToDefault();

      const docTitle = `M78検証文書 ${runTag}`;
      const docFolder = `m78-novel-${runTag}`;
      const doc = await api.createDocument({
        title: docTitle,
        body: [
          '# 第一章 はじまり',
          '',
          '見れる表現のテスト文です。',
          '',
          '## 第二節 展開',
          '',
          '本文の続き。',
        ].join('\n'),
        format: 'markdown',
        folder: docFolder,
        tags: ['M78', '検証'],
      });
      createdDocIds.push(doc.id);

      await openApp(page);
      await expect(page.locator('.tt-doc-list')).toContainText(docTitle, { timeout: 15_000 });

      // RF-UI-02: Single unified launcher & Track 2 Backup/Import button; zero legacy duplicate launchers
      await expect(page.locator('.tt-header .tt-launcher-trigger-btn')).toHaveCount(1);
      await expect(page.locator('.tt-quick-switcher-trigger-btn')).toHaveCount(0);
      await expect(page.locator('.tt-header-palette-btn')).toHaveCount(0);
      await expect(page.locator('.tt-list-quick-switcher-btn')).toHaveCount(0);
      await expect(page.locator('.tt-sidebar .tt-list-backup-zip-btn')).toBeVisible();

      // Both Ctrl+Alt+K and Ctrl+Shift+P open the right tab of the unified palette
      await page.keyboard.press('Control+Alt+KeyK');
      await expect(page.locator('.tt-command-palette').getByRole('tab', { name: '文書切替' })).toHaveAttribute(
        'aria-selected',
        'true'
      );
      await page.keyboard.press('Escape');
      await page.keyboard.press('Control+Shift+KeyP');
      await expect(page.locator('.tt-command-palette').getByRole('tab', { name: 'コマンド' })).toHaveAttribute(
        'aria-selected',
        'true'
      );
      await page.keyboard.press('Escape');

      // RF-UI-01: Header theme cycle button + 5-tab Settings modal
      await page.locator('.tt-header .tt-header-theme-btn').click();
      await expect(page.locator('html')).toHaveAttribute('data-theme', 'light');
      // Restore system theme via Settings modal Display tab
      const modal = await openSettingsModal(page, 'display');
      for (const tabKey of ['display', 'extensions', 'shortcuts', 'account', 'about']) {
        await expect(modal.locator(`#tt-settings-tab-${tabKey}`)).toBeVisible();
      }
      await modal.getByRole('group', { name: 'テーマ' }).getByRole('button', { name: '自動', exact: true }).click();
      await expect(page.locator('html')).toHaveAttribute('data-theme', 'system');

      // Reading speed CPM lives in Display tab (NOT inside stats popover) & sync toggle is NOT duplicated in Display tab
      await expect(modal.locator('.tt-display-reading-speed-group')).toBeVisible();
      await modal.locator('.tt-display-reading-speed-group [data-reading-speed="600"]').click();
      await expect(modal.locator('.tt-display-reading-speed-group [data-reading-speed="600"]')).toHaveAttribute('aria-pressed', 'true');
      await expect(modal.locator('.tt-sync-display-toggle')).toHaveCount(0);
      await expect(modal.locator('.tt-settings-sync-shortcut')).toBeVisible();

      // Clicking 1-line sync shortcut jumps directly to Account & Sync tab where canonical sync controls live
      await modal.locator('.tt-settings-sync-shortcut-btn').click();
      await expect(modal.locator('#tt-settings-panel-account')).toBeVisible();
      await expect(modal.locator('#tt-settings-tab-account')).toHaveAttribute('aria-selected', 'true');
      await expect(modal.locator('.tt-account-sync-section')).toBeVisible();

      // Check Extensions and Shortcuts tabs mount cleanly
      await openSettingsModal(page, 'extensions');
      await expect(modal.locator('.tt-settings-ext-tab')).toBeVisible();
      await openSettingsModal(page, 'shortcuts');
      await expect(modal.locator('#tt-settings-panel-shortcuts .tt-kbd').first()).toBeVisible();
      await closeSettingsModal(page);

      // ------------------------------------------------------------------
      // 3. Open document: RF-UI-02 PC Toolbar "…" Menu + Macro Manager Inline Repeat + Stats Popover CPM Removal
      // ------------------------------------------------------------------
      await page.locator('.tt-doc-select-btn', { hasText: docTitle }).click();
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });

      // Stats popover no longer embeds CPM presets
      await page.locator('.tt-statusbar .tt-stats-trigger-btn').click();
      await expect(page.locator('.tt-stats-popover')).toBeVisible();
      await expect(page.locator('.tt-stats-speed-row')).toHaveCount(0);
      await page.keyboard.press('Escape');
      await expect(page.locator('.tt-stats-popover')).toHaveCount(0);

      // PC Toolbar "…" button is visible on desktop (1280px) and opens floating dropdown with Track 1 Export + Macro Manager
      await expect(page.locator('.tt-editor-toolbar .tt-toolbar-more-btn')).toBeVisible();
      const moreMenu = await openToolbarMoreMenu(page);
      await expect(moreMenu).toContainText('エクスポート・変換');
      await expect(moreMenu).toContainText('マクロ管理・繰返');
      await moreMenu.getByRole('button', { name: 'マクロ管理・繰返' }).click();

      // Macro Manager modal includes inline repeat section (no separate .tt-macro-repeat-modal)
      const macroModal = page.locator('.tt-macro-manager-modal');
      await expect(macroModal).toBeVisible();
      await expect(macroModal.locator('.tt-macro-repeat-section')).toBeVisible();
      await expect(macroModal.locator('#tt-macro-repeat-count-input')).toBeVisible();
      await expect(page.locator('.tt-macro-repeat-modal')).toHaveCount(0);
      await macroModal.locator('[data-modal-close="true"]').click();
      await expect(macroModal).toHaveCount(0);
      await closeToolbarMoreMenu(page);

      // ------------------------------------------------------------------
      // 4. RF-UI-03: Unified Document Inspector (3 tabs + CodeMirror 6 Undo stack preserved!)
      // ------------------------------------------------------------------
      await page.waitForTimeout(650);
      const cmContent = page.locator('.cm-content');
      await cmContent.click();
      await page.keyboard.press('End');
      await page.keyboard.type(' Undo保持確認');
      await expect.poll(() => getEditorBody(page)).toContain('Undo保持確認');

      const inspector = await openInspectorTab(page, 'outline');
      await expect(inspector).toContainText('第一章 はじまり');
      await expect(inspector).toContainText('第二節 展開');

      // Verify .tt-cm-pane remains at invariant child index 1 of .tt-workspace across all 3 tabs
      for (const tabKey of ['outline', 'organize', 'diagnostics', 'outline']) {
        await openInspectorTab(page, tabKey);
        const cmIndex = await page.evaluate(() => {
          const ws = document.querySelector('.tt-workspace');
          if (!ws) return -1;
          return Array.from(ws.children).findIndex((c) => c.classList.contains('tt-cm-pane'));
        });
        expect(cmIndex, `.tt-cm-pane must stay at child index 1 on tab=${tabKey}`).toBe(1);
      }
      await closeInspector(page);

      // CodeMirror Undo reverts ONLY the last typed edit (proof CodeMirror never remounted!)
      await page.locator('.tt-editor-toolbar button[aria-label="戻す"]').click();
      await expect.poll(() => getEditorBody(page)).not.toContain('Undo保持確認');
      await expect.poll(() => getEditorBody(page)).toContain('# 第一章 はじまり');
      await saveDocumentViaUi(page).catch(() => {});

      // ------------------------------------------------------------------
      // 5. RF-UI-04: Bulk folder move uses inline folder suggestion chips (ZERO <datalist>)
      // ------------------------------------------------------------------
      await page.locator('.tt-sidebar .tt-bulk-select-toggle-btn').click();
      await page.locator('.tt-doc-item', { hasText: docTitle }).locator('input[type="checkbox"]').check();
      await page.locator('.tt-bulk-action-bar').getByRole('button', { name: '移動', exact: true }).click();
      const bulkPanel = page.locator('.tt-bulk-inline-panel');
      await expect(bulkPanel).toBeVisible();
      await expect(page.locator('datalist')).toHaveCount(0);
      await expect(bulkPanel.locator('.tt-folder-suggestions')).toBeVisible();
      await bulkPanel.locator('.tt-suggestion-chip', { hasText: docFolder }).click();
      await expect(bulkPanel.locator('input[type="text"]')).toHaveValue(docFolder);
      await page.locator('.tt-sidebar .tt-bulk-select-toggle-btn').click();

      // ------------------------------------------------------------------
      // 6. Mobile 360x640 & 320x568: Settings modal zero-overflow + Single-DOM bottom bar Undo preservation
      // ------------------------------------------------------------------
      const mobilePage = await mobileCtx.newPage();
      const mobileErrors = attachErrorCollectors(mobilePage);
      await openApp(mobilePage);
      await loginOrRegisterShared(mobilePage, api, 'm78p3');
      await mobilePage.locator('.tt-doc-select-btn', { hasText: docTitle }).click();
      await mobilePage.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });

      for (const vp of [
        { width: 360, height: 640 },
        { width: 320, height: 568 },
      ]) {
        await mobilePage.setViewportSize(vp);
        await mobilePage.waitForTimeout(150);
        const mobModal = await openSettingsModal(mobilePage, 'display');
        for (const tabKey of ['display', 'extensions', 'shortcuts', 'account', 'about']) {
          await openSettingsModal(mobilePage, tabKey);
          const m = await mobilePage.evaluate(() => {
            const card = document.querySelector('.tt-settings-modal');
            const r = card ? card.getBoundingClientRect() : null;
            return {
              innerWidth: window.innerWidth,
              docScrollWidth: document.documentElement.scrollWidth,
              left: r ? r.left : -1,
              right: r ? r.right : -1,
            };
          });
          expect(m.docScrollWidth, `vp=${vp.width} tab=${tabKey} doc overflow`).toBeLessThanOrEqual(m.innerWidth + 1);
          expect(m.left, `vp=${vp.width} tab=${tabKey} left`).toBeGreaterThanOrEqual(-1);
          expect(m.right, `vp=${vp.width} tab=${tabKey} right`).toBeLessThanOrEqual(m.innerWidth + 1);
        }
        await expect(mobModal).toBeVisible();
        await closeSettingsModal(mobilePage);
      }

      // Single-DOM mobile bottom bar: switch Top -> Bottom-Right -> Bottom-Left while preserving Undo stack
      await mobilePage.setViewportSize({ width: 360, height: 640 });
      await mobilePage.waitForTimeout(650);
      await mobilePage.locator('.cm-content').click();
      await mobilePage.keyboard.press('End');
      await mobilePage.keyboard.type(' 片手テスト');
      await expect.poll(() => getEditorBody(mobilePage)).toContain('片手テスト');

      const mModal = await openSettingsModal(mobilePage, 'display');
      await mModal.getByRole('group', { name: '操作バー' }).getByRole('button', { name: '下部（右手）' }).click();
      await closeSettingsModal(mobilePage);
      await expect(mobilePage.locator('.tt-editor-shell-bottom')).toBeVisible();

      const mModal2 = await openSettingsModal(mobilePage, 'display');
      await mModal2.getByRole('group', { name: '操作バー' }).getByRole('button', { name: '下部（左手）' }).click();
      await closeSettingsModal(mobilePage);
      await expect(mobilePage.locator('.tt-editor-shell-bottom-left')).toBeVisible();

      // Undo still reverts ONLY the last edit across both layout transitions!
      await mobilePage.locator('.tt-editor-toolbar button[aria-label="戻す"]').click();
      await expect.poll(() => getEditorBody(mobilePage)).not.toContain('片手テスト');

      // ------------------------------------------------------------------
      // 7. Public Share: Reader-only Settings modal (no tab bar, theme/font/direction controls only)
      // ------------------------------------------------------------------
      const shareRes = await api.request('POST', `/api/documents/${doc.id}/share`, {
        includeCsrf: true,
        body: { expires_in_days: 7, rotate_token: false },
      });
      expect(shareRes.status).toBe(200);
      const token = shareRes.json?.share?.token;
      expect(token).toBeTruthy();

      const pubPage = await anonCtx.newPage();
      const pubErrors = attachErrorCollectors(pubPage);
      await pubPage.goto(`${api.baseUrl}/shared/${token}`, { waitUntil: 'domcontentloaded' });
      await expect(pubPage.locator('.tt-public-share-article')).toBeVisible({ timeout: 20_000 });
      const pubSettings = await openSettingsModal(pubPage, null);
      await expect(pubSettings).toBeVisible();
      await expect(pubSettings.locator('.tt-settings-tabs')).toHaveCount(0);
      await expect(pubSettings.getByRole('group', { name: 'テーマ' })).toBeVisible();
      await expect(pubSettings.locator('.tt-display-reading-speed-group')).toHaveCount(0);
      await closeSettingsModal(pubPage);

      expect(pubErrors.pageErrors).toEqual([]);
      expect(pubErrors.consoleErrors).toEqual([]);
      expect(mobileErrors.pageErrors).toEqual([]);
      expect(mobileErrors.consoleErrors).toEqual([]);
      expect(errors.pageErrors).toEqual([]);
      expect(errors.consoleErrors).toEqual([]);
    } finally {
      if (origPrefs) {
        await api.restoreUserPreferences(origPrefs).catch(() => {});
      }
      for (const id of createdDocIds) {
        await api.softDeleteDocument(id).catch(() => {});
        await api.permanentDeleteDocument(id).catch(() => {});
      }
      await desktopCtx.close().catch(() => {});
      await mobileCtx.close().catch(() => {});
      await anonCtx.close().catch(() => {});
    }
  });
});
