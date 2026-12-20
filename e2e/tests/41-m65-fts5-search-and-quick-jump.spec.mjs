import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
} from '../helpers/live.mjs';

test.describe('MT-81..MT-83: FTS5 Full-Text Search, Snippets, Saved Searches, Preview Search & Quick Jump (M65)', () => {
  test('verifies FTS5 Japanese/exclusion/extended filters, snippets + click-to-jump, saved searches, ModePreview search, Quick Switcher full coverage + highlight + MRU reload, @ heading / : go-to-line / > command prefixes, and status-bar cursor jump', async ({
    browser,
  }) => {
    test.setTimeout(180_000);
    const api = new LiveApiClient();
    const createdIds = [];
    const shortId = Date.now().toString(36);
    const tagAlpha = `m65a-${shortId}`;
    const tagBeta = `m65b-${shortId}`;
    const tagSecret = `m65s-${shortId}`;
    const folderNovel = `m65-${shortId}/novel`;
    const folderDraft = `m65-${shortId}/draft`;
    const folderSecret = `m65-${shortId}/secret`;

    let auth = null;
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

    try {
      const page = await desktopCtx.newPage();
      const errors = attachErrorCollectors(page);
      await openApp(page);
      auth = await loginOrRegisterShared(page, api, 'm65');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);
      origPrefs = await api.captureUserPreferencesForRestore();

      const longParagraphs = [];
      for (let i = 1; i <= 265; i += 1) {
        longParagraphs.push(`中間段落 ${i} の本文テキスト。`);
      }
      const docMainBody = [
        '# 序章 旅の始まり',
        '星降る夜に青い列車が銀河鉄道を走る。',
        ...longParagraphs,
        '## 終章 銀河の果て',
        '終着駅で青い列車は静かに止まった。',
      ].join('\n\n');

      const docMain = await api.createDocument({
        title: `M65 銀河鉄道本編 ${shortId}`,
        body: docMainBody,
        format: 'markdown',
        folder: folderNovel,
        tags: [tagAlpha, tagBeta],
      });
      createdIds.push(docMain.id);
      const pinRes = await api.request('PUT', `/api/documents/${docMain.id}/pin`, {
        body: { is_pinned: true },
        includeCsrf: true,
      });
      expect(pinRes.status, `pin docMain failed: ${pinRes.text}`).toBe(200);

      const docDraft = await api.createDocument({
        title: `M65 銀河草稿メモ ${shortId}`,
        body: '銀河鉄道の草稿メモ。\n青い列車の没プロット。',
        format: 'markdown',
        folder: folderDraft,
        tags: [tagAlpha],
      });
      createdIds.push(docDraft.id);

      const docPlain = await api.createDocument({
        title: `M65 未分類星台本 ${shortId}`,
        body: '星と月のプレーンテキスト原稿。',
        format: 'plain_text',
        tags: [],
      });
      createdIds.push(docPlain.id);

      const docSecret = await api.createDocument({
        title: `M65 秘伝の設計書 ${shortId}`,
        body: '別フォルダにあるオフフィルタ文書。',
        format: 'markdown',
        folder: folderSecret,
        tags: [tagSecret],
      });
      createdIds.push(docSecret.id);

      await openApp(page);
      await expect(page.locator('.tt-doc-list')).toContainText(`M65 銀河鉄道本編 ${shortId}`);

      // Verify M61 layout preservation: with no saved searches and collapsed filters, saved-search strip is absent
      await expect(page.locator('.tt-saved-searches-strip')).toHaveCount(0);

      // ------------------------------------------------------------------
      // 1. Phase 1 & Phase 2: Debounced FTS5 search, exclusion, snippets, click-to-jump
      // ------------------------------------------------------------------
      const searchInput = page.locator('.tt-search-input');
      await searchInput.fill(`銀河鉄道 ${shortId} -草稿`);
      // Debounced search runs automatically without clicking submit
      await expect(page.locator('.tt-doc-list')).toContainText(`M65 銀河鉄道本編 ${shortId}`, { timeout: 10_000 });
      await expect(page.locator('.tt-doc-list')).not.toContainText(`M65 銀河草稿メモ ${shortId}`);
      // Snippet highlight & match count rendered
      await expect(page.locator('.tt-search-hit-mark').first()).toBeVisible();
      await expect(page.locator('.tt-doc-list')).toContainText('件一致');

      // Click search result -> opens document, auto-opens editor search panel, jumps to hit line
      await page.locator('.tt-doc-select-btn', { hasText: `M65 銀河鉄道本編 ${shortId}` }).click();
      await expect(page.locator('.tt-search-panel')).toBeVisible({ timeout: 10_000 });
      await expect(page.locator('#tt-search-query-input')).toHaveValue(/銀河鉄道/);
      // Close editor search panel cleanly before next checks
      await page.locator('.tt-search-panel button[aria-label="閉じる"], .tt-search-panel button:has-text("閉じる")').first().click();
      await expect(page.locator('.tt-search-panel')).toHaveCount(0);

      // 1-char Japanese LIKE fallback ("星") scoped by shortId
      await searchInput.fill(`${shortId} 星`);
      await expect(page.locator('.tt-doc-list')).toContainText(`M65 銀河鉄道本編 ${shortId}`, { timeout: 10_000 });
      await expect(page.locator('.tt-doc-list')).toContainText(`M65 未分類星台本 ${shortId}`);
      await expect(page.locator('.tt-doc-list')).not.toContainText(`M65 秘伝の設計書 ${shortId}`);

      // ------------------------------------------------------------------
      // 2. Extended filters + Saved Search (Smart View) lifecycle & reload persistence
      // ------------------------------------------------------------------
      await searchInput.fill(shortId);
      await expect(page.locator('.tt-doc-list')).toContainText(`M65 秘伝の設計書 ${shortId}`, { timeout: 10_000 });

      // Expand detail filters ("絞込")
      await page.locator('.tt-filter-toggle-btn').click();
      await expect(page.locator('#tt-list-filter-details')).toBeVisible();

      // Pin-only filter -> only docMain
      const pinnedToggle = page.locator('#tt-list-filter-details').getByRole('button', { name: /ピン/ });
      await pinnedToggle.click();
      await expect(page.locator('.tt-doc-list')).toContainText(`M65 銀河鉄道本編 ${shortId}`, { timeout: 10_000 });
      await expect(page.locator('.tt-doc-list')).not.toContainText(`M65 銀河草稿メモ ${shortId}`);

      // Save current filter as a Saved Search
      const savedName = `M65ピン ${shortId}`;
      await page.locator('.tt-saved-search-open-btn').click();
      await page.locator('.tt-saved-search-name-input').fill(savedName);
      await page.locator('.tt-saved-search-save-btn').click();
      await expect(page.locator('.tt-saved-searches-strip')).toBeVisible({ timeout: 10_000 });
      const savedChip = page.locator('.tt-saved-search-apply', { hasText: savedName });
      await expect(savedChip).toBeVisible();
      await expect(savedChip).toHaveAttribute('aria-pressed', 'true');

      // Reset filters -> all docs return; 1-click saved search -> restores pinned filter
      await page.locator('.tt-filter-subrow button', { hasText: '解除' }).click();
      await expect(page.locator('.tt-doc-list')).toContainText(`M65 秘伝の設計書 ${shortId}`, { timeout: 10_000 });
      await savedChip.click();
      await expect(page.locator('.tt-doc-list')).toContainText(`M65 銀河鉄道本編 ${shortId}`, { timeout: 10_000 });
      await expect(page.locator('.tt-doc-list')).not.toContainText(`M65 秘伝の設計書 ${shortId}`);

      // Reload verifies Saved Search persisted (IndexedDB + M54 server prefs)
      await page.reload({ waitUntil: 'domcontentloaded' });
      await expect(page.locator('.tt-saved-search-apply', { hasText: savedName })).toBeVisible({ timeout: 15_000 });

      // Delete saved search cleanly
      await page.locator('.tt-saved-search-chip', { hasText: savedName }).locator('.tt-saved-search-delete').click();
      await expect(page.locator('.tt-saved-search-apply', { hasText: savedName })).toHaveCount(0);

      // ------------------------------------------------------------------
      // 3. ModePreview search (Ctrl+F, highlights, 250-block wrap expansion, Escape, ModeEdit handoff)
      // ------------------------------------------------------------------
      await page.locator('.tt-doc-select-btn', { hasText: `M65 銀河鉄道本編 ${shortId}` }).click();
      await expect(page.locator('.tt-status-cursor')).toBeVisible({ timeout: 10_000 });
      // Switch to Preview mode
      await page.locator('.tt-editor-toolbar').getByRole('tab', { name: 'プレビュー' }).click();
      await expect(page.locator('.tt-workspace-preview .tt-preview-pane')).toBeVisible({ timeout: 10_000 });

      // Open search via Ctrl+F
      await page.keyboard.press('Control+f');
      await expect(page.locator('.tt-search-panel')).toBeVisible({ timeout: 10_000 });
      // Replace input is hidden & regex button is disabled in ModePreview
      await expect(page.locator('#tt-search-replace-input')).toHaveCount(0);
      await expect(page.locator('.tt-search-panel button', { hasText: '.*' })).toBeDisabled();

      // Search for "青い列車" (appears near top AND past 250 blocks near end)
      const editorSearchInput = page.locator('#tt-search-query-input');
      await editorSearchInput.fill('青い列車');
      await expect(page.locator('.tt-search-panel')).toContainText('1 / 2', { timeout: 10_000 });
      await expect(page.locator('.tt-preview-pane mark[data-preview-match-active="true"]')).toBeVisible();

      // Press Enter inside search input -> steps to 2 / 2 and auto-expands beyond 250 blocks!
      await editorSearchInput.press('Enter');
      await expect(page.locator('.tt-search-panel')).toContainText('2 / 2', { timeout: 10_000 });
      await expect(page.locator('.tt-preview-pane')).toContainText('終章 銀河の果て');

      // Switch to Edit mode -> query stays active
      await page.locator('.tt-editor-toolbar').getByRole('tab', { name: '編集' }).click();
      await expect(page.locator('.tt-search-panel')).toBeVisible();
      await expect(editorSearchInput).toHaveValue('青い列車');

      // Close search panel via Escape inside search input
      await editorSearchInput.focus();
      await page.keyboard.press('Escape');
      await expect(page.locator('.tt-search-panel')).toHaveCount(0);

      // ------------------------------------------------------------------
      // 4. Phase 3: Quick Switcher full coverage beyond sidebar filter + highlight + MRU reload
      // ------------------------------------------------------------------
      // Filter sidebar to folderNovel only so docSecret is NOT in the sidebar list
      await searchInput.fill(`M65 銀河鉄道本編 ${shortId}`);
      await expect(page.locator('.tt-doc-list')).not.toContainText(`M65 秘伝の設計書 ${shortId}`, { timeout: 10_000 });

      // Open Quick Switcher -> search "秘伝" -> finds off-filter docSecret with <mark> highlight!
      await page.locator('.tt-header .tt-launcher-trigger-btn').click();
      const paletteInput = page.locator('#tt-command-palette-input');
      await expect(paletteInput).toBeVisible({ timeout: 10_000 });
      await paletteInput.fill(`秘伝 ${shortId}`);
      const firstOption = page.locator('#tt-palette-opt-0');
      await expect(firstOption).toContainText(`M65 秘伝の設計書 ${shortId}`, { timeout: 10_000 });
      await expect(firstOption.locator('.tt-palette-match-mark').first()).toBeVisible();

      // Open docSecret from Quick Switcher
      await firstOption.locator('button').click();
      await expect(paletteInput).toHaveCount(0);
      await expect(page.locator('.tt-title-input')).toHaveValue(`M65 秘伝の設計書 ${shortId}`, { timeout: 10_000 });

      // Reload and confirm MRU history persisted in IndexedDB (docSecret stays ranked with "最近" badge!)
      await page.reload({ waitUntil: 'domcontentloaded' });
      await expect(page.locator('.tt-header .tt-launcher-trigger-btn')).toBeVisible({ timeout: 15_000 });
      await page.locator('.tt-header .tt-launcher-trigger-btn').click();
      await expect(page.locator('#tt-command-palette-listbox')).toContainText(`M65 秘伝の設計書 ${shortId}`, { timeout: 10_000 });
      await expect(page.locator('.tt-palette-badge-recent').first()).toBeVisible();
      await page.keyboard.press('Escape');

      // ------------------------------------------------------------------
      // 5. Phase 3: '@' heading jump, ':' go-to-line, '>' command prefix, and status bar cursor button
      // ------------------------------------------------------------------
      // Open docMain (long Markdown doc)
      await searchInput.fill('');
      await page.locator('.tt-doc-select-btn', { hasText: `M65 銀河鉄道本編 ${shortId}` }).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(`M65 銀河鉄道本編 ${shortId}`, { timeout: 10_000 });

      // Status bar cursor button opens ':' go-to-line mode with caret at end
      const statusCursorBtn = page.locator('.tt-status-cursor-btn');
      await expect(statusCursorBtn).toBeVisible();
      await statusCursorBtn.click();
      await expect(paletteInput).toBeVisible({ timeout: 10_000 });
      await expect(paletteInput).toHaveValue(':');
      await expect(paletteInput).toBeFocused({ timeout: 5_000 });
      // Typing "5" appends to ":" -> ":5" (proving caret was placed at end, not selecting ":")
      await page.keyboard.type('5');
      await expect(paletteInput).toHaveValue(':5');
      await expect(page.locator('#tt-palette-opt-0')).toContainText('行 5 へジャンプ');
      await paletteInput.press('Enter');
      await expect(paletteInput).toHaveCount(0);
      await expect(statusCursorBtn).toContainText('5:1', { timeout: 10_000 });

      // '@' heading jump to final heading ("## 終章 銀河の果て")
      await page.locator('.tt-header .tt-launcher-trigger-btn').click();
      await expect(paletteInput).toBeVisible({ timeout: 10_000 });
      await paletteInput.fill('@終章');
      await expect(page.locator('#tt-palette-opt-0')).toContainText('H2', { timeout: 10_000 });
      await expect(page.locator('#tt-palette-opt-0')).toContainText('終章 銀河の果て');
      await expect(page.locator('#tt-palette-opt-0 .tt-palette-match-mark')).toBeVisible();
      await paletteInput.press('Enter');
      await expect(paletteInput).toHaveCount(0);
      await expect(statusCursorBtn).toContainText(/53[0-9]:1|54[0-9]:1/, { timeout: 10_000 });

      // '>' command prefix from Quick Switcher switches into Command Palette
      await page.locator('.tt-header .tt-launcher-trigger-btn').click();
      await expect(paletteInput).toBeVisible({ timeout: 10_000 });
      await paletteInput.fill('>指定行');
      await expect(page.locator('#tt-palette-opt-0')).toContainText('指定行へジャンプ', { timeout: 10_000 });
      await paletteInput.press('Enter');
      await expect(paletteInput).toHaveValue(':');
      await page.keyboard.press('Escape');

      // Mobile 360px no horizontal overflow check for status cursor button & Quick Switcher
      const mPage = await mobileCtx.newPage();
      const mErrors = attachErrorCollectors(mPage);
      await openApp(mPage);
      await loginOrRegisterShared(mPage, api, 'm65');
      await openApp(mPage);
      await mPage.locator('.tt-doc-select-btn', { hasText: `M65 銀河鉄道本編 ${shortId}` }).click();
      await expect(mPage.locator('.tt-status-cursor-btn')).toBeVisible({ timeout: 10_000 });
      await mPage.locator('.tt-status-cursor-btn').click();
      await expect(mPage.locator('#tt-command-palette-input')).toBeVisible({ timeout: 10_000 });
      const overflowPx = await mPage.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
      expect(overflowPx).toBeLessThanOrEqual(1);
      await mPage.keyboard.press('Escape');

      expect(errors.pageErrors, 'Desktop pageErrors').toEqual([]);
      expect(errors.consoleErrors, 'Desktop consoleErrors').toEqual([]);
      expect(mErrors.pageErrors, 'Mobile pageErrors').toEqual([]);
      expect(mErrors.consoleErrors, 'Mobile consoleErrors').toEqual([]);
    } finally {
      if (origPrefs) {
        await api.restoreUserPreferences(origPrefs).catch(() => {});
      }
      for (const did of createdIds) {
        await api.softDeleteDocument(did).catch(() => {});
        await api.permanentDeleteDocument(did).catch(() => {});
      }
      await desktopCtx.close();
      await mobileCtx.close();
    }
  });
});
