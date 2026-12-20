import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  closeInspector,
  closeSettingsModal,
  createNewDocumentViaUi,
  getEditorBody,
  loginOrRegisterShared,
  openApp,
  openInspectorTab,
  openSettingsModal,
  openToolbarMoreMenu,
  saveDocumentViaUi,
  setEditorBody,
} from '../helpers/live.mjs';

test.describe('MT-4 / MT-13 / MT-21 / MT-22 / MT-30 / MT-35 / MT-36: Editor, Markdown, Search, Trash & Mobile UI', () => {
  test('Editing, Undo/Redo, Markdown preview edge cases, Search/Replace, Trash, Display settings & Mobile viewport', async ({ page }) => {
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();

    await openApp(page);
    const { creds } = await loginOrRegisterShared(page, api, 'ui2');
    test.skip(!creds, 'registration_enabled=false and no existing credentials supplied');
    await api.login(creds.username, creds.password);
    const origPrefs = await api.captureUserPreferencesForRestore();

    try {
    // MT-4 & MT-30 & MT-36: Create document with rich Markdown including edge cases
    await createNewDocumentViaUi(page);
    await page.locator('.tt-title-input').fill('議事録テスト');

    const mdBody = [
      '# 週次メモ',
      '',
      '# tt-cm-editor',
      '',
      '- [x] 要件確認',
      '  複数行の継続行',
      '  - [ ] サブタスク確認',
      '',
      '1. 一番目',
      '',
      '2. 二番目',
      '',
      '**重要** な内容と ***太字斜体***、日本語の_強調_です。',
      '詳細はhttps://example.com/pathをご覧ください。[相対](notes/foo.md)',
      '![ロゴ](https://example.com/logo.png)',
      '',
      '| 式 | 説明 |',
      '| - | -: |',
      '| `a | b` | パイプ含むコード |',
      '',
      '<!-- 未閉じコメント',
      '# 後半見出し',
      '後半の段落',
    ].join('\n');

    await setEditorBody(page, mdBody);
    await expect(page.locator('.tt-state-unsaved')).toBeVisible();

    // MT-4: Undo & Redo
    const undoBtn = page.locator('.tt-editor-toolbar').getByRole('button', { name: '戻す' });
    const redoBtn = page.locator('.tt-editor-toolbar').getByRole('button', { name: 'やり直す' });
    await expect(undoBtn).toBeEnabled();
    await undoBtn.click();
    await page.waitForTimeout(250);
    await expect(redoBtn).toBeEnabled();
    await redoBtn.click();
    await page.waitForTimeout(250);

    // Metadata panel (folder & tags inside unified Document Inspector) + Save
    await openInspectorTab(page, 'organize');
    await page.getByPlaceholder('例: work/notes（空欄でルート）').fill('work/weekly');
    await page.getByPlaceholder('例: メモ, アイデア（カンマ区切り）').fill('議事録, 重要');
    await saveDocumentViaUi(page);
    await closeInspector(page);

    // MT-22: Ctrl+S when clean must not issue unnecessary PUT
    let putCount = 0;
    const putListener = (req) => {
      if (req.method() === 'PUT' && req.url().includes('/api/documents/')) {
        putCount += 1;
      }
    };
    page.on('request', putListener);
    await page.locator('.cm-content').click();
    await page.keyboard.press('ControlOrMeta+s');
    await page.waitForTimeout(500);
    page.off('request', putListener);
    expect(putCount).toBe(0);

    // MT-4 / MT-30 / MT-36: Markdown preview checks
    await page.getByRole('tab', { name: 'プレビュー' }).click();
    const preview = page.locator('.tt-preview-pane');
    await expect(preview).toBeVisible();
    await expect(preview.locator('h1', { hasText: '週次メモ' })).toBeVisible();
    // Heading ID prefix avoids colliding with #tt-cm-editor
    await expect(preview.locator('#tt-md-h-tt-cm-editor')).toBeVisible();
    // Unclosed HTML comment must NOT swallow trailing heading/paragraph
    await expect(preview.locator('h1', { hasText: '後半見出し' })).toBeVisible();
    await expect(preview).toContainText('後半の段落');
    // Loose ordered list stays single <ol> with 2 items
    await expect(preview.locator('ol li')).toHaveCount(2);
    // Relative link opens in new tab (SPA navigation protection)
    await expect(preview.locator('a[href="notes/foo.md"]')).toHaveAttribute('target', '_blank');
    // Japanese _emphasis_ and bare URL
    await expect(preview.locator('em', { hasText: '強調' })).toBeVisible();
    await expect(preview.locator('a[href="https://example.com/path"]')).toBeVisible();
    // GFM 1-hyphen table with pipe inside code span
    await expect(preview.locator('table code', { hasText: 'a | b' })).toBeVisible();

    // Switch back to Edit mode & test Search/Replace (MT-4)
    await page.getByRole('tab', { name: '編集' }).click();
    await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 10_000 });
    await page.locator('.tt-editor-toolbar .tt-toolbar-search-btn').click();
    const searchInput = page.getByPlaceholder('検索語を入力');
    await expect(searchInput).toBeVisible();
    await searchInput.fill('重要');
    await page.waitForTimeout(250);
    await page.getByRole('button', { name: '置換欄' }).click();
    await page.getByPlaceholder('置換後の文字列').fill('最優先');
    await page.getByRole('button', { name: 'すべて置換' }).click();
    await page.waitForTimeout(300);
    const replacedBody = await getEditorBody(page);
    expect(replacedBody).toContain('**最優先**');
    await page.keyboard.press('Escape');
    await expect(searchInput).toHaveCount(0);

    // Save after replace
    await saveDocumentViaUi(page);

    // MT-4 & MT-22: List search & filter clear
    const listSearch = page.getByPlaceholder('タイトル・本文を検索');
    await listSearch.fill('最優先');
    await page.locator('.tt-search-form').getByRole('button', { name: '検索' }).click();
    await expect(page.locator('.tt-doc-list')).toContainText('議事録テスト');
    await page.locator('.tt-filters').getByRole('button', { name: '解除' }).click();
    await expect(listSearch).toHaveValue('');

    // MT-13 & MT-21: Display settings (dark mode + theme-color + font size persistence)
    const displayModal = await openSettingsModal(page, 'display');
    await displayModal.getByRole('group', { name: 'テーマ' }).getByRole('button', { name: 'ダーク', exact: true }).click();
    await displayModal.getByRole('group', { name: '文字サイズ' }).getByRole('button', { name: '大', exact: true }).click();
    await expect(page.locator('meta[name="theme-color"]')).toHaveAttribute('content', '#181f29');
    await page.reload({ waitUntil: 'domcontentloaded' });
    await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
    await expect(page.locator('meta[name="theme-color"]')).toHaveAttribute('content', '#181f29');

    // Reset theme & font size back to defaults so M54 server-synced prefs do not leak across specs
    const resetModal = await openSettingsModal(page, 'display');
    await resetModal.getByRole('group', { name: 'テーマ' }).getByRole('button', { name: 'ライト', exact: true }).click();
    await expect(page.locator('meta[name="theme-color"]')).toHaveAttribute('content', '#1f5f99');
    await resetModal
      .getByRole('group', { name: '文字サイズ' })
      .getByRole('button', { name: '標準', exact: true })
      .click();
    await resetModal
      .getByRole('group', { name: 'テーマ' })
      .getByRole('button', { name: '自動', exact: true })
      .click();
    await closeSettingsModal(page);
    await page.waitForTimeout(250);

    // MT-21 & MT-35: Narrow mobile viewport checks (ModeSplit fallback, overflow menu, tag/sort filter selects no horizontal overflow)
    await page.locator('.tt-doc-select-btn', { hasText: '議事録テスト' }).click();
    await page.locator('.cm-content').waitFor({ state: 'visible' });
    await page.getByRole('tab', { name: '分割' }).click();
    await expect(page.locator('.tt-preview-pane')).toBeVisible();

    await page.setViewportSize({ width: 390, height: 844 });
    await page.waitForTimeout(300);
    // Split mode must fall back to Edit mode on narrow width
    await expect(page.getByRole('tab', { name: '編集' })).toHaveAttribute('aria-selected', 'true');
    // Toolbar "その他" menu opens and contains ゴミ箱へ, then closes on backdrop tap
    await page.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' }).click();
    await expect(page.locator('.tt-editor-toolbar').getByRole('button', { name: 'ゴミ箱へ' })).toBeVisible();
    await page.locator('.tt-overflow-backdrop').click({ position: { x: 10, y: 10 } });
    await expect(page.locator('.tt-overflow-backdrop')).toHaveCount(0);

    // Return to list on mobile and verify filter selects fit within 390px
    await page.locator('.tt-editor-toolbar').getByRole('button', { name: '一覧へ' }).click();
    await page.locator('.tt-sidebar .tt-search-form').waitFor({ state: 'visible', timeout: 10_000 });
    const filterToggle = page.locator('.tt-filter-toggle-btn');
    if (await filterToggle.isVisible().catch(() => false)) {
      if ((await filterToggle.getAttribute('aria-expanded')) === 'false') {
        await filterToggle.click();
      }
    }
    await expect(page.locator('.tt-filter-selects')).toBeVisible();
    const overflowPx = await page.evaluate(() => {
      const el = document.querySelector('.tt-filter-selects');
      if (!el) return 0;
      return el.scrollWidth - el.clientWidth;
    });
    expect(overflowPx).toBeLessThanOrEqual(2);

    // Restore desktop viewport for trash lifecycle verification
    await page.setViewportSize({ width: 1280, height: 800 });
    await page.locator('.tt-doc-select-btn', { hasText: '議事録テスト' }).click();
    await page.locator('.cm-content').waitFor({ state: 'visible' });

    // MT-30: Unsaved changes trash confirmation modal
    await setEditorBody(page, replacedBody + '\n未保存行');
    const trashMore1 = await openToolbarMoreMenu(page);
    await trashMore1.getByRole('button', { name: 'ゴミ箱へ' }).click();
    await expect(page.locator('.tt-modal-card')).toContainText('未保存の変更があります。ゴミ箱へ移動しますか？');
    await page.locator('.tt-modal-card').getByRole('button', { name: '破棄してゴミ箱へ' }).click();
    await expect(page.locator('.tt-toast')).toContainText('ゴミ箱へ移動しました');

    // MT-4: Trash tab -> read-only banner -> restore -> trash again -> permanent delete
    await page.getByRole('tab', { name: 'ゴミ箱' }).click();
    await page.locator('.tt-doc-select-btn', { hasText: '議事録テスト' }).click();
    await expect(page.locator('.tt-state-readonly')).toBeVisible();
    await page.locator('.tt-editor-toolbar').getByRole('button', { name: '復元' }).click();
    await expect(page.locator('.tt-toast')).toContainText('復元しました');

    await page.getByRole('tab', { name: '文書' }).click();
    await page.locator('.tt-doc-select-btn', { hasText: '議事録テスト' }).click();
    const trashMore2 = await openToolbarMoreMenu(page);
    await trashMore2.getByRole('button', { name: 'ゴミ箱へ' }).click();
    await expect(page.locator('.tt-toast')).toContainText('ゴミ箱へ移動しました');
    await page.getByRole('tab', { name: 'ゴミ箱' }).click();
    await page.locator('.tt-doc-item', { hasText: '議事録テスト' }).getByRole('button', { name: '完全削除' }).click();
    await page.locator('.tt-modal-card').getByRole('button', { name: '完全に削除する' }).click();
    await expect(page.locator('.tt-toast')).toContainText('完全に削除しました');

    expect(pageErrors).toEqual([]);
    expect(consoleErrors).toEqual([]);
    } finally {
      await api.restoreUserPreferences(origPrefs).catch(() => {});
    }
  });
});
