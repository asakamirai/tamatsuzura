import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  closeSettingsModal,
  createNewDocumentViaUi,
  getEditorBody,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
  openSettingsModal,
  openToolbarMoreMenu,
  saveDocumentViaUi,
  setEditorBody,
} from '../helpers/live.mjs';

function parseCssRgb(raw) {
  const m = String(raw || '').match(/rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)/);
  if (!m) {
    throw new Error(`Unable to parse RGB color: ${raw}`);
  }
  return [Number(m[1]), Number(m[2]), Number(m[3])];
}

function relativeLuminance([r, g, b]) {
  const toLinear = (c) => {
    const s = c / 255;
    return s <= 0.03928 ? s / 12.92 : Math.pow((s + 0.055) / 1.055, 2.4);
  };
  return 0.2126 * toLinear(r) + 0.7152 * toLinear(g) + 0.0722 * toLinear(b);
}

function contrastRatio(rgb1, rgb2) {
  const l1 = relativeLuminance(rgb1);
  const l2 = relativeLuminance(rgb2);
  return (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05);
}

async function ensureListFiltersExpanded(page) {
  const toggleBtn = page.locator('.tt-filter-toggle-btn');
  await toggleBtn.waitFor({ state: 'visible', timeout: 10_000 });
  const expanded = await toggleBtn.getAttribute('aria-expanded');
  if (expanded !== 'true') {
    await toggleBtn.click();
    await expect(toggleBtn).toHaveAttribute('aria-expanded', 'true');
  }
}

test.describe('MT-75 / MT-76 / MT-77: M63 Quality Stabilization & Accessibility', () => {
  test('verifies CSS single-source dark/OS-dark/print tokens, WCAG AA search highlight contrast, prefers-reduced-motion, keyboard a11y (skip-link, tablist, tree, fold marker), multi-cursor status, trash tags/sort, shortcut reset guards, and text-transform protection', async ({
    page,
  }) => {
    test.setTimeout(180_000);
    await page.setViewportSize({ width: 1280, height: 860 });
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();

    await openApp(page);
    const { creds: user } = await loginOrRegisterShared(page, api, 'm63a');
    if (!user) {
      test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
      return;
    }

    await api.login(user.username, user.password);
    const origPrefs = await api.captureUserPreferencesForRestore();
    const runTag = Date.now().toString(36);
    const createdIds = [];
    const folderRoot = `m63dir_${runTag}`;
    const folderChild = `${folderRoot}/sub`;
    const trashOnlyTag = `m63trash_${runTag}`;

    try {
      // Seed documents via API for folder tree & trash verification
      const docTree1 = await api.createDocument({
        title: `M63 ツリー親 ${runTag}`,
        body: '# セクション1\n\n折りたたみ本文テスト alpha alpha\n\n# セクション2\n\n次の見出し',
        format: 'markdown',
        folder: folderRoot,
        tags: [],
      });
      createdIds.push(docTree1.id);

      const docTree2 = await api.createDocument({
        title: `M63 ツリー子 ${runTag}`,
        body: '# 子文書\n\n本文',
        format: 'markdown',
        folder: folderChild,
        tags: [],
      });
      createdIds.push(docTree2.id);

      const docTrashOld = await api.createDocument({
        title: `M63 ゴミ箱古 ${runTag}`,
        body: '先に削除される文書',
        format: 'markdown',
        folder: null,
        tags: [trashOnlyTag],
      });
      createdIds.push(docTrashOld.id);

      const docTrashNew = await api.createDocument({
        title: `M63 ゴミ箱新 ${runTag}`,
        body: '後から削除される文書',
        format: 'markdown',
        folder: null,
        tags: [trashOnlyTag],
      });
      createdIds.push(docTrashNew.id);

      await api.softDeleteDocument(docTrashOld.id);
      await page.waitForTimeout(1100);
      await api.softDeleteDocument(docTrashNew.id);

      // Reload app to observe seeded documents and open docTree1
      await openApp(page);
      await page.locator(`.tt-doc-select-btn[href$="/documents/${docTree1.id}"]`).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(`M63 ツリー親 ${runTag}`, { timeout: 15_000 });
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });

      // -----------------------------------------------------------------------
      // 1. Skip-to-main-content link & landmarks
      // -----------------------------------------------------------------------
      const skipLink = page.locator('a.tt-skip-link');
      await expect(skipLink).toHaveAttribute('href', '#tt-main-content');
      await skipLink.focus();
      const skipBox = await skipLink.boundingBox();
      expect(skipBox).not.toBeNull();
      expect(skipBox.y).toBeGreaterThanOrEqual(0);
      expect(skipBox.height).toBeGreaterThanOrEqual(24);
      await skipLink.click();
      const focusedAfterSkip = await page.evaluate(() => document.activeElement?.id || '');
      expect(focusedAfterSkip).toBe('tt-main-content');

      // -----------------------------------------------------------------------
      // 2. WAI-ARIA tablist keyboard navigation (Editor mode tabs & Status tabs)
      // -----------------------------------------------------------------------
      const editTab = page.getByRole('tab', { name: '編集' });
      const splitTab = page.getByRole('tab', { name: '分割' });
      const previewTab = page.getByRole('tab', { name: 'プレビュー' });
      await expect(editTab).toHaveAttribute('tabindex', '0');
      await expect(splitTab).toHaveAttribute('tabindex', '-1');
      await editTab.focus();
      await page.keyboard.press('ArrowRight');
      await expect(splitTab).toHaveAttribute('aria-selected', 'true');
      await expect(splitTab).toHaveAttribute('tabindex', '0');
      await expect(editTab).toHaveAttribute('tabindex', '-1');
      await page.keyboard.press('End');
      await expect(previewTab).toHaveAttribute('aria-selected', 'true');
      await page.keyboard.press('Home');
      await expect(editTab).toHaveAttribute('aria-selected', 'true');

      // Command Palette tablist arrow-key navigation must keep focus on the active tab (not steal back to input)
      await page.keyboard.press('ControlOrMeta+Shift+P');
      const paletteModal = page.locator('.tt-command-palette');
      await expect(paletteModal).toBeVisible();
      const paletteTabs = paletteModal.locator('.tt-palette-tabs [role="tab"]');
      await expect(paletteTabs).toHaveCount(2);
      const activePaletteTab = paletteModal.locator('.tt-palette-tabs [role="tab"][aria-selected="true"]');
      await activePaletteTab.focus();
      await page.keyboard.press('ArrowLeft');
      await page.waitForTimeout(100);
      const focusedAfterPaletteArrow = await page.evaluate(() => ({
        role: document.activeElement?.getAttribute('role') || '',
        selected: document.activeElement?.getAttribute('aria-selected') || '',
        isPaletteTab: Boolean(document.activeElement?.classList?.contains('tt-palette-tab')),
      }));
      expect(focusedAfterPaletteArrow).toEqual({
        role: 'tab',
        selected: 'true',
        isPaletteTab: true,
      });
      await page.keyboard.press('Escape');
      await expect(paletteModal).toHaveCount(0);

      // -----------------------------------------------------------------------
      // 3. WAI-ARIA folder tree keyboard navigation (ArrowDown/Left/Right/Home)
      // -----------------------------------------------------------------------
      await ensureListFiltersExpanded(page);
      const tree = page.locator('.tt-folder-tree[role="tree"]');
      await expect(tree).toBeVisible();
      const parentFolderBtn = tree.locator(`.tt-folder-tree-btn[data-folder-path="${folderRoot}"]`);
      const childFolderBtn = tree.locator(`.tt-folder-tree-btn[data-folder-path="${folderChild}"]`);
      await expect(parentFolderBtn).toBeVisible();
      await expect(childFolderBtn).toBeVisible();

      // Verify exactly one roving tabindex="0" inside the folder tree and toggle buttons have tabindex="-1"
      const initialTabStops = await tree.locator('.tt-folder-tree-btn[tabindex="0"]').count();
      expect(initialTabStops).toBe(1);
      await expect(tree.locator('.tt-folder-tree-toggle').first()).toHaveAttribute('tabindex', '-1');

      // Focus parent folder button via Arrow navigation from root, collapse with ArrowLeft, re-expand & descend with ArrowRight
      await parentFolderBtn.focus();
      await page.keyboard.press('ArrowLeft');
      await expect(childFolderBtn).toHaveCount(0);
      await expect.poll(() => page.evaluate(() => document.activeElement?.getAttribute('data-folder-path'))).toBe(
        folderRoot
      );
      await page.keyboard.press('ArrowRight');
      await expect(childFolderBtn).toBeVisible();
      await expect.poll(() => page.evaluate(() => document.activeElement?.getAttribute('data-folder-path'))).toBe(
        folderRoot
      );
      await page.keyboard.press('ArrowRight');
      await expect.poll(() => page.evaluate(() => document.activeElement?.getAttribute('data-folder-path'))).toBe(
        folderChild
      );
      await page.keyboard.press('ArrowLeft');
      await expect.poll(() => page.evaluate(() => document.activeElement?.getAttribute('data-folder-path'))).toBe(
        folderRoot
      );

      // -----------------------------------------------------------------------
      // 4. Fold gutter marker keyboard accessibility (tabindex=0, aria-expanded, Enter/Space)
      // -----------------------------------------------------------------------
      const firstFoldMarker = page.locator('.cm-foldGutter .tt-fold-marker-open').first();
      await expect(firstFoldMarker).toBeVisible({ timeout: 10_000 });
      await expect(firstFoldMarker).toHaveAttribute('tabindex', '0');
      await expect(firstFoldMarker).toHaveAttribute('aria-expanded', 'true');
      const foldMarkerBox = await firstFoldMarker.boundingBox();
      expect(foldMarkerBox).not.toBeNull();
      expect(foldMarkerBox.width).toBeGreaterThanOrEqual(24);
      expect(foldMarkerBox.height).toBeGreaterThanOrEqual(24);
      const foldGutterBox = await page.locator('.cm-foldGutter').first().boundingBox();
      expect(foldGutterBox).not.toBeNull();
      expect(foldGutterBox.width).toBeGreaterThanOrEqual(24);

      await firstFoldMarker.focus();
      await page.keyboard.press('Enter');
      await expect(page.locator('.cm-foldPlaceholder')).toBeVisible({ timeout: 5_000 });
      const closedFoldMarker = page.locator('.cm-foldGutter .tt-fold-marker-closed >> visible=true').first();
      await expect(closedFoldMarker).toHaveAttribute('aria-expanded', 'false');
      await page.keyboard.press('Space');
      await expect(page.locator('.cm-foldPlaceholder')).toHaveCount(0);
      await expect(page.locator('.cm-foldGutter .tt-fold-marker-open').first()).toHaveAttribute('aria-expanded', 'true');

      // -----------------------------------------------------------------------
      // 5. Multi-cursor statusbar indicator (M63 Phase 1) & Search highlight WCAG AA contrast (Light & Dark)
      // -----------------------------------------------------------------------
      await page.evaluate(() => {
        const view = globalThis.__tamatsuzura?.editor?.view;
        if (!view) throw new Error('CodeMirror view missing');
        const text = view.state.doc.toString();
        const idx = text.indexOf('alpha');
        view.focus();
        view.dispatch({ selection: { anchor: idx, head: idx + 5 } });
      });
      await page.keyboard.press('ControlOrMeta+d');
      await expect(page.locator('.tt-statusbar')).toContainText('2箇所', { timeout: 5_000 });

      // Open search panel and check WCAG AA contrast ratio (>= 4.5:1) in Light theme
      await page.keyboard.press('ControlOrMeta+f');
      const searchInput = page.locator('.tt-search-panel input').first();
      await expect(searchInput).toBeVisible();
      await searchInput.fill('alpha');
      await page.waitForTimeout(250);
      const selectedMatch = page.locator('.cm-searchMatch.cm-searchMatch-selected').first();
      await expect(selectedMatch).toBeVisible({ timeout: 5_000 });

      const lightColors = await page.evaluate(() => {
        const el = document.querySelector('.cm-searchMatch.cm-searchMatch-selected');
        const cs = getComputedStyle(el);
        const bodyBg = getComputedStyle(document.body).backgroundColor;
        const headerBg = getComputedStyle(document.querySelector('.tt-header')).backgroundColor;
        return { fg: cs.color, bg: cs.backgroundColor, bodyBg, headerBg };
      });
      expect(lightColors.bodyBg).toBe('rgb(246, 247, 249)');
      expect(lightColors.headerBg).toBe('rgb(255, 255, 255)');
      expect(contrastRatio(parseCssRgb(lightColors.fg), parseCssRgb(lightColors.bg))).toBeGreaterThanOrEqual(4.5);

      // Explicit dark theme via Settings modal (Display tab) -> verify CSS space-toggle colors & search contrast
      const displayModal = await openSettingsModal(page, 'display');
      await displayModal.getByRole('group', { name: 'テーマ' }).getByRole('button', { name: 'ダーク', exact: true }).click();
      await expect(page.locator('html')).toHaveAttribute('data-theme', 'dark');
      const darkColors = await page.evaluate(() => {
        const el = document.querySelector('.cm-searchMatch.cm-searchMatch-selected');
        const cs = getComputedStyle(el);
        const bodyBg = getComputedStyle(document.body).backgroundColor;
        const headerBg = getComputedStyle(document.querySelector('.tt-header')).backgroundColor;
        return { fg: cs.color, bg: cs.backgroundColor, bodyBg, headerBg };
      });
      expect(darkColors.bodyBg).toBe('rgb(17, 22, 29)');
      expect(darkColors.headerBg).toBe('rgb(24, 31, 41)');
      expect(contrastRatio(parseCssRgb(darkColors.fg), parseCssRgb(darkColors.bg))).toBeGreaterThanOrEqual(4.5);

      // Print media while dark theme is active -> must revert cleanly to white paper & light space-toggle tokens
      await page.emulateMedia({ media: 'print' });
      const printColors = await page.evaluate(() => {
        const bodyCs = getComputedStyle(document.body);
        const probe = document.createElement('span');
        probe.style.color = 'var(--tt-ok-text)';
        document.body.appendChild(probe);
        const successColor = getComputedStyle(probe).color;
        probe.remove();
        return {
          bodyBg: bodyCs.backgroundColor,
          bodyColor: bodyCs.color,
          successColor,
        };
      });
      expect(printColors.bodyBg).toBe('rgb(255, 255, 255)');
      expect(printColors.bodyColor).toBe('rgb(0, 0, 0)');
      // M78 print.css resets --tt-ok-text to print-safe high-contrast #14532d
      expect(printColors.successColor).toBe('rgb(20, 83, 45)');
      await page.emulateMedia({ media: 'screen' });

      // OS dark preference with system theme -> must activate dark tokens identically to explicit dark
      await displayModal.getByRole('group', { name: 'テーマ' }).getByRole('button', { name: '自動', exact: true }).click();
      await expect(page.locator('html')).toHaveAttribute('data-theme', 'system');
      await page.emulateMedia({ colorScheme: 'dark' });
      const osDarkBodyBg = await page.evaluate(() => getComputedStyle(document.body).backgroundColor);
      expect(osDarkBodyBg).toBe('rgb(17, 22, 29)');
      await page.emulateMedia({ colorScheme: 'light' });
      const osLightBodyBg = await page.evaluate(() => getComputedStyle(document.body).backgroundColor);
      expect(osLightBodyBg).toBe('rgb(246, 247, 249)');
      await closeSettingsModal(page);

      // prefers-reduced-motion: reduce suppresses global transition durations
      await page.emulateMedia({ reducedMotion: 'reduce' });
      const reducedDuration = await page.evaluate(() => {
        const btn = document.querySelector('.tt-btn');
        return btn ? parseFloat(getComputedStyle(btn).transitionDuration) : 1;
      });
      expect(reducedDuration).toBeLessThanOrEqual(0.001);
      await page.emulateMedia({ reducedMotion: 'no-preference' });

      // Close search panel
      await page.locator('.tt-search-panel').getByRole('button', { name: '閉じる' }).click();
      await expect(page.locator('.tt-search-panel')).toHaveCount(0);

      // -----------------------------------------------------------------------
      // 6. Trash tag filter, deleted timestamp display, and deleted_desc/deleted_asc sort (M63 Phase 2)
      // -----------------------------------------------------------------------
      const activeTab = page.getByRole('tab', { name: '文書' });
      const trashTab = page.getByRole('tab', { name: 'ゴミ箱' });
      await activeTab.focus();
      await page.keyboard.press('ArrowRight');
      await expect(trashTab).toHaveAttribute('aria-selected', 'true');
      await expect(page.locator('#tt-doc-list-panel[role="tabpanel"]')).toBeVisible();

      await ensureListFiltersExpanded(page);
      const tagSelect = page.getByRole('combobox', { name: 'タグ' });
      const sortSelect = page.getByRole('combobox', { name: '並び順' });
      await expect(tagSelect.locator(`option[value="${trashOnlyTag}"]`)).toHaveCount(1, { timeout: 10_000 });
      await tagSelect.selectOption(trashOnlyTag);

      // Both trashed docs match tag and display "削除:" timestamp
      const trashTitles = page.locator('.tt-doc-list .tt-doc-title');
      await expect(trashTitles).toHaveCount(2, { timeout: 10_000 });
      await expect(page.locator('.tt-doc-list')).toContainText('削除:');

      // Sort deleted_desc -> newest deleted first; deleted_asc -> oldest deleted first
      await sortSelect.selectOption('deleted_desc');
      await expect(trashTitles.nth(0)).toHaveText(`M63 ゴミ箱新 ${runTag}`, { timeout: 10_000 });
      await expect(trashTitles.nth(1)).toHaveText(`M63 ゴミ箱古 ${runTag}`);

      await sortSelect.selectOption('deleted_asc');
      await expect(trashTitles.nth(0)).toHaveText(`M63 ゴミ箱古 ${runTag}`, { timeout: 10_000 });
      await expect(trashTitles.nth(1)).toHaveText(`M63 ゴミ箱新 ${runTag}`);

      // Leaving Trash via ArrowLeft resets deleted sort and removes deleted_* options
      await trashTab.focus();
      await page.keyboard.press('ArrowLeft');
      await expect(activeTab).toHaveAttribute('aria-selected', 'true');
      await expect(sortSelect.locator('option[value="deleted_desc"]')).toHaveCount(0);
      await expect(sortSelect).toHaveValue('updated_desc');

      // Clear filter if any
      const clearBtn = page.locator('.tt-filter-subrow').getByRole('button', { name: '解除' });
      if (await clearBtn.isVisible().catch(() => false)) {
        await clearBtn.click();
      }

      // -----------------------------------------------------------------------
      // 7. TextTransform normalize-fullwidth-alnum context protection + dynamic toast summary (M63 Phase 2)
      // -----------------------------------------------------------------------
      await page.locator(`.tt-doc-select-btn[href$="/documents/${docTree1.id}"]`).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(`M63 ツリー親 ${runTag}`, { timeout: 15_000 });
      const sampleBody = '　ＡＢＣ `ＡＢＣ` https://example.com/ＡＢＣ\n```\nＡＢＣ\n```';
      await setEditorBody(page, sampleBody);

      const extModal = await openSettingsModal(page, 'extensions');
      const extPanel = extModal.locator('.tt-ext-panel');
      await expect(extPanel).toBeVisible();
      const transformCard = extPanel.locator('.tt-ext-card', { hasText: '行のソート' });
      const enableCheckbox = transformCard.locator('input[type="checkbox"]');
      if (!(await enableCheckbox.isChecked())) {
        await enableCheckbox.check();
      }
      await transformCard.getByRole('button', { name: '全角英数を半角へ統一' }).click();
      await expect(page.locator('.tt-toast')).toContainText('3 文字変換', { timeout: 10_000 });
      await closeSettingsModal(page);
      const transformed = await getEditorBody(page);
      expect(transformed).toBe('　ABC `ＡＢＣ` https://example.com/ＡＢＣ\n```\nＡＢＣ\n```');

      // -----------------------------------------------------------------------
      // 8. Shortcut individual reset conflict guard & Reset-All inline confirmation (M63 Phase 2)
      // -----------------------------------------------------------------------
      const scModal = await openSettingsModal(page, 'shortcuts');
      await expect(scModal).toBeVisible();
      await scModal.locator('.tt-shortcuts-edit-toggle').click();

      // Rebind Bold to Ctrl+Shift+B, then rebind Italic to Ctrl+B (no conflict since Bold moved)
      const boldRow = scModal.locator('[data-shortcut-target="builtin:bold"]');
      const italicRow = scModal.locator('[data-shortcut-target="builtin:italic"]');
      await boldRow.locator('.tt-shortcuts-btn-change').click();
      await page.keyboard.press('Control+Shift+KeyB');
      await expect(boldRow).toContainText('Ctrl+Shift+B');

      await italicRow.locator('.tt-shortcuts-btn-change').click();
      await page.keyboard.press('Control+KeyB');
      await expect(italicRow).toContainText('Ctrl+B');

      // Resetting Bold individually conflicts with Italic (now using Ctrl+B) -> must show conflict banner!
      await boldRow.locator('.tt-shortcuts-btn-reset').click();
      const conflictBox = scModal.locator('.tt-shortcuts-conflict-box').first();
      await expect(conflictBox).toBeVisible();
      // Cancel individual reset conflict -> Bold stays Ctrl+Shift+B
      await conflictBox.getByRole('button', { name: 'キャンセル' }).click();
      await expect(boldRow).toContainText('Ctrl+Shift+B');

      // Clicking Reset-All shows inline confirmation; Cancel preserves customizations; Confirm resets all
      await scModal.locator('.tt-shortcuts-reset-all').click();
      await expect(scModal.locator('.tt-shortcuts-reset-all-confirm')).toBeVisible();
      await scModal.locator('.tt-shortcuts-reset-all-cancel-btn').click();
      await expect(scModal.locator('.tt-shortcuts-reset-all-confirm')).toHaveCount(0);
      await expect(boldRow).toContainText('Ctrl+Shift+B');

      await scModal.locator('.tt-shortcuts-reset-all').click();
      await scModal.locator('.tt-shortcuts-reset-all-confirm-btn').click();
      await expect(scModal.locator('.tt-shortcuts-reset-all')).toHaveCount(0);
      await expect(boldRow).toContainText('Ctrl+B');
      await expect(italicRow).toContainText('Ctrl+I');
      await closeSettingsModal(page);

      // Save docTree1 cleanly before checking mobile target sizes
      await saveDocumentViaUi(page);

      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
    } finally {
      await page.emulateMedia({ media: 'screen', colorScheme: 'light', reducedMotion: 'no-preference' }).catch(() => {});
      await api.restoreUserPreferences(origPrefs).catch(() => {});
      for (const id of createdIds) {
        await api.softDeleteDocument(id).catch(() => {});
        await api.permanentDeleteDocument(id).catch(() => {});
      }
    }
  });

  test('enforces >= 24px WCAG 2.2 AA touch targets in narrow compact mode for folder toggle, fold marker, and macro stop button', async ({
    browser,
  }) => {
    test.setTimeout(120_000);
    const ctx = await browser.newContext({
      viewport: { width: 360, height: 640 },
      hasTouch: true,
      isMobile: true,
      extraHTTPHeaders: getExtraHeaders(),
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
    });
    const page = await ctx.newPage();
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();
    const runTag = Date.now().toString(36);
    const createdIds = [];
    let origPrefs = null;

    try {
      await openApp(page);
      const { creds: user } = await loginOrRegisterShared(page, api, 'm63m');
      if (!user) {
        test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
        return;
      }

      await api.login(user.username, user.password);
      origPrefs = await api.captureUserPreferencesForRestore();

      const folderRoot = `m63mob_${runTag}`;
      const doc1 = await api.createDocument({
        title: `M63 モバイル ${runTag}`,
        body: '# モバイル見出し\n\n本文行',
        format: 'markdown',
        folder: `${folderRoot}/child`,
        tags: [],
      });
      createdIds.push(doc1.id);

      await openApp(page);
      await ensureListFiltersExpanded(page);

      // Folder tree toggle button must be >= 24x24px in narrow compact mode
      const toggleBtn = page.locator('.tt-folder-tree-toggle').first();
      await expect(toggleBtn).toBeVisible({ timeout: 10_000 });
      const toggleBox = await toggleBtn.boundingBox();
      expect(toggleBox).not.toBeNull();
      expect(toggleBox.width).toBeGreaterThanOrEqual(24);
      expect(toggleBox.height).toBeGreaterThanOrEqual(24);

      // Open document -> check fold marker >= 24x24px and macro recording stop button >= 24x24px
      await page.locator(`.tt-doc-select-btn[href$="/documents/${doc1.id}"]`).click();
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });

      const foldMarker = page.locator('.cm-foldGutter .tt-fold-marker-open').first();
      await expect(foldMarker).toBeVisible({ timeout: 10_000 });
      const foldBox = await foldMarker.boundingBox();
      expect(foldBox).not.toBeNull();
      expect(foldBox.width).toBeGreaterThanOrEqual(24);
      expect(foldBox.height).toBeGreaterThanOrEqual(24);
      const mobileFoldGutterBox = await page.locator('.cm-foldGutter').first().boundingBox();
      expect(mobileFoldGutterBox).not.toBeNull();
      expect(mobileFoldGutterBox.width).toBeGreaterThanOrEqual(24);

      // Start macro recording via toolbar overflow menu
      const moreMenu = await openToolbarMoreMenu(page);
      await moreMenu.getByRole('button', { name: 'マクロ録画開始' }).click();
      const stopBtn = page.locator('.tt-macro-rec-stop-btn');
      await expect(stopBtn).toBeVisible({ timeout: 10_000 });
      const stopBox = await stopBtn.boundingBox();
      expect(stopBox).not.toBeNull();
      expect(stopBox.width).toBeGreaterThanOrEqual(24);
      expect(stopBox.height).toBeGreaterThanOrEqual(24);
      await stopBtn.click();
      await expect(stopBtn).toHaveCount(0);

      // Zero horizontal overflow at 360px
      const overflowX = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
      expect(overflowX).toBeLessThanOrEqual(1);

      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
    } finally {
      await api.restoreUserPreferences(origPrefs).catch(() => {});
      for (const id of createdIds) {
        await api.softDeleteDocument(id).catch(() => {});
        await api.permanentDeleteDocument(id).catch(() => {});
      }
      await ctx.close();
    }
  });

  test('M90: auto-closes opening brackets while Backspace deletes only the opening bracket (single, multi-cursor, and macro replay)', async ({
    page,
  }) => {
    test.setTimeout(120_000);
    await page.setViewportSize({ width: 1280, height: 860 });
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();

    await openApp(page);
    const { creds: user } = await loginOrRegisterShared(page, api, 'm90');
    if (!user) {
      test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
      return;
    }

    await api.login(user.username, user.password);
    const runTag = Date.now().toString(36);
    const createdIds = [];

    try {
      const doc = await api.createDocument({
        title: `M90 括弧削除テスト ${runTag}`,
        body: '',
        format: 'markdown',
        folder: null,
        tags: [],
      });
      createdIds.push(doc.id);

      await openApp(page);
      await page.locator(`.tt-doc-select-btn[href$="/documents/${doc.id}"]`).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(`M90 括弧削除テスト ${runTag}`, { timeout: 15_000 });
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });

      const focusEditorAt = async (text, selection) => {
        await page.evaluate(
          ({ body, sel }) => {
            const view = globalThis.__tamatsuzura?.editor?.view;
            if (!view) throw new Error('CodeMirror view missing');
            view.focus();
            view.dispatch({
              changes: { from: 0, to: view.state.doc.length, insert: body },
              selection: sel,
            });
          },
          { body: text, sel: selection }
        );
      };

      // 1. Typing "「" auto-closes to "「」" with caret inside, and Backspace leaves "」"
      await focusEditorAt('', { anchor: 0 });
      await page.keyboard.insertText('「');
      await expect.poll(() => getEditorBody(page)).toBe('「」');
      const caretAfterOpen = await page.evaluate(() => globalThis.__tamatsuzura?.editor?.view?.state.selection.main.from);
      expect(caretAfterOpen).toBe(1);
      await page.keyboard.press('Backspace');
      await expect.poll(() => getEditorBody(page)).toBe('」');

      // 2. Typing "(" auto-closes to "()" with caret inside, and Backspace leaves ")"
      await focusEditorAt('', { anchor: 0 });
      await page.keyboard.type('(');
      await expect.poll(() => getEditorBody(page)).toBe('()');
      await page.keyboard.press('Backspace');
      await expect.poll(() => getEditorBody(page)).toBe(')');

      // 3. Multi-cursor Backspace between matched "「」" pairs leaves closing "」" on every line
      await focusEditorAt('「」\n「」', { anchor: 0, head: 1 });
      await page.keyboard.press('ControlOrMeta+d');
      await expect(page.locator('.tt-statusbar')).toContainText('2箇所', { timeout: 5_000 });
      await page.keyboard.press('ArrowRight');
      await page.keyboard.press('Backspace');
      await expect.poll(() => getEditorBody(page)).toBe('」\n」');

      // 4. Macro recording of typing "「" + Backspace replays consistently as "」"
      await focusEditorAt('', { anchor: 0 });
      const moreMenu = await openToolbarMoreMenu(page);
      await moreMenu.getByRole('button', { name: 'マクロ録画開始' }).click();
      await expect(page.locator('.tt-macro-rec-stop-btn')).toBeVisible({ timeout: 10_000 });
      await page.locator('.cm-content').click();
      await page.keyboard.insertText('「');
      await expect.poll(() => getEditorBody(page)).toBe('「」');
      await page.keyboard.press('Backspace');
      await expect.poll(() => getEditorBody(page)).toBe('」');
      await page.locator('.tt-macro-rec-stop-btn').click();
      await expect(page.locator('.tt-macro-rec-stop-btn')).toHaveCount(0);

      await focusEditorAt('', { anchor: 0 });
      const moreMenu2 = await openToolbarMoreMenu(page);
      await moreMenu2.getByRole('button', { name: 'マクロ再生' }).click();
      await expect.poll(() => getEditorBody(page)).toBe('」');

      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
    } finally {
      for (const id of createdIds) {
        await api.softDeleteDocument(id).catch(() => {});
        await api.permanentDeleteDocument(id).catch(() => {});
      }
    }
  });

  test('M91: Enter on full-width space indented lines preserves U+3000 indentation across Markdown, PlainText, multi-cursor, and macro replay', async ({
    page,
  }) => {
    test.setTimeout(120_000);
    await page.setViewportSize({ width: 1280, height: 860 });
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();

    await openApp(page);
    const { creds: user } = await loginOrRegisterShared(page, api, 'm91');
    if (!user) {
      test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
      return;
    }

    await api.login(user.username, user.password);
    const runTag = Date.now().toString(36);
    const createdIds = [];

    try {
      const mdDoc = await api.createDocument({
        title: `M91 全角空白インデントMD ${runTag}`,
        body: '',
        format: 'markdown',
        folder: null,
        tags: [],
      });
      const txtDoc = await api.createDocument({
        title: `M91 全角空白インデントTXT ${runTag}`,
        body: '',
        format: 'plain_text',
        folder: null,
        tags: [],
      });
      createdIds.push(mdDoc.id, txtDoc.id);

      await openApp(page);
      await page.locator(`.tt-doc-select-btn[href$="/documents/${mdDoc.id}"]`).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(`M91 全角空白インデントMD ${runTag}`, { timeout: 15_000 });
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });

      const focusEditorAt = async (text, selection) => {
        await page.evaluate(
          ({ body, sel }) => {
            const view = globalThis.__tamatsuzura?.editor?.view;
            if (!view) throw new Error('CodeMirror view missing');
            view.focus();
            view.dispatch({
              changes: { from: 0, to: view.state.doc.length, insert: body },
              selection: sel,
            });
          },
          { body: text, sel: selection }
        );
      };

      // 1. Single full-width space line + Enter preserves U+3000 (not half-width space)
      await focusEditorAt('　ああああ', { anchor: 5 });
      await page.keyboard.press('Enter');
      await expect.poll(() => getEditorBody(page)).toBe('　ああああ\n　');
      // Pressing Enter again on whitespace-only U+3000 line clears line 2 and keeps U+3000 on line 3
      await page.keyboard.press('Enter');
      await expect.poll(() => getEditorBody(page)).toBe('　ああああ\n\n　');

      // 2. Multiple and mixed full-width spaces + Mod-Enter
      await focusEditorAt('　　あああ', { anchor: 5 });
      await page.keyboard.press('Enter');
      await expect.poll(() => getEditorBody(page)).toBe('　　あああ\n　　');

      await focusEditorAt('　ああああ', { anchor: 2 });
      await page.keyboard.press('ControlOrMeta+Enter');
      await expect.poll(() => getEditorBody(page)).toBe('　ああああ\n　');

      // 3. Existing ASCII indent and Markdown bullet continuation remain intact
      await focusEditorAt('  ascii', { anchor: 7 });
      await page.keyboard.press('Enter');
      await expect.poll(() => getEditorBody(page)).toBe('  ascii\n  ');

      await focusEditorAt('- item', { anchor: 6 });
      await page.keyboard.press('Enter');
      await expect.poll(() => getEditorBody(page)).toBe('- item\n- ');

      // 4. Multi-cursor full-width indentation via Ctrl/Cmd+D
      await focusEditorAt('　一行目\n　　一行目', { anchor: 1, head: 4 });
      await page.keyboard.press('ControlOrMeta+d');
      await expect(page.locator('.tt-statusbar')).toContainText('2箇所', { timeout: 5_000 });
      await page.keyboard.press('ArrowRight');
      await page.keyboard.press('Enter');
      await expect.poll(() => getEditorBody(page)).toBe('　一行目\n　\n　　一行目\n　　');

      // 5. Macro recording + replay preserves full-width indentation
      await focusEditorAt('　ああああ', { anchor: 5 });
      const moreMenu = await openToolbarMoreMenu(page);
      await moreMenu.getByRole('button', { name: 'マクロ録画開始' }).click();
      await expect(page.locator('.tt-macro-rec-stop-btn')).toBeVisible({ timeout: 10_000 });
      await page.evaluate(() => {
        const view = globalThis.__tamatsuzura?.editor?.view;
        if (!view) throw new Error('CodeMirror view missing');
        view.focus();
        view.dispatch({ selection: { anchor: 5 } });
      });
      await page.keyboard.press('Enter');
      await expect.poll(() => getEditorBody(page)).toBe('　ああああ\n　');
      await page.keyboard.insertText('次行');
      await expect.poll(() => getEditorBody(page)).toBe('　ああああ\n　次行');
      await page.locator('.tt-macro-rec-stop-btn').click();
      await expect(page.locator('.tt-macro-rec-stop-btn')).toHaveCount(0);

      const moreMenu2 = await openToolbarMoreMenu(page);
      await moreMenu2.getByRole('button', { name: 'マクロ再生' }).click();
      await expect.poll(() => getEditorBody(page)).toBe('　ああああ\n　次行\n　次行');

      // 6. PlainText format also preserves U+3000 indentation on Enter
      await expect(page.locator('.tt-save-btn')).toBeEnabled({ timeout: 10_000 });
      await page.locator(`.tt-doc-select-btn[href$="/documents/${txtDoc.id}"]`).click();
      await expect(page.locator('.tt-modal-card')).toContainText('未保存の変更があります', { timeout: 10_000 });
      await page.locator('.tt-modal-card').getByRole('button', { name: '変更を破棄して移動' }).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(`M91 全角空白インデントTXT ${runTag}`, { timeout: 15_000 });
      await focusEditorAt('　本文', { anchor: 3 });
      await page.keyboard.press('Enter');
      await expect.poll(() => getEditorBody(page)).toBe('　本文\n　');

      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
    } finally {
      for (const id of createdIds) {
        await api.softDeleteDocument(id).catch(() => {});
        await api.permanentDeleteDocument(id).catch(() => {});
      }
    }
  });
});
