import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  createNewDocumentViaUi,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
} from '../helpers/live.mjs';

async function setEditorBodyAndCursor(page, text, cursorPos = 0) {
  await page.evaluate(
    ({ bodyText, pos }) => {
      const editor = globalThis.__tamatsuzura?.editor;
      if (!editor || !editor.view) {
        throw new Error('CodeMirror view is not mounted');
      }
      const view = editor.view;
      view.focus();
      view.dispatch({
        changes: { from: 0, to: view.state.doc.length, insert: bodyText },
        selection: { anchor: pos, head: pos },
      });
    },
    { bodyText: text, pos: cursorPos }
  );
  await page.waitForTimeout(350);
}

async function openDisplaySettingsOnViewport(page) {
  const bar = page.locator('.tt-display-settings-bar');
  if (await bar.isVisible().catch(() => false)) {
    return;
  }
  await page.locator('.tt-header').waitFor({ state: 'visible', timeout: 10_000 });
  const menuBtn = page.locator('.tt-header').getByRole('button', { name: 'メニュー' });
  if (await menuBtn.isVisible().catch(() => false)) {
    await menuBtn.click();
  }
  await page.locator('.tt-header').getByRole('button', { name: '表示' }).click();
  await bar.waitFor({ state: 'visible', timeout: 10_000 });
}

async function closeDisplaySettingsOnViewport(page) {
  const sheetClose = page.locator('.tt-display-advanced-sheet-close');
  if (await sheetClose.isVisible().catch(() => false)) {
    await sheetClose.click();
    await sheetClose.waitFor({ state: 'hidden', timeout: 10_000 });
  }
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

async function ensureAdvancedDisplayOpen(page) {
  await openDisplaySettingsOnViewport(page);
  const adv = page.locator('.tt-display-advanced-section');
  if (!(await adv.isVisible().catch(() => false))) {
    await page.locator('.tt-display-advanced-toggle-btn').click();
    await adv.waitFor({ state: 'visible', timeout: 10_000 });
  }
}

async function setDisplayOption(page, groupLabel, buttonLabel, { advanced = false, closeAfter = false } = {}) {
  if (advanced) {
    await ensureAdvancedDisplayOpen(page);
  } else {
    await openDisplaySettingsOnViewport(page);
  }
  await page
    .locator('.tt-display-settings-bar')
    .getByLabel(groupLabel, { exact: true })
    .getByRole('button', { name: buttonLabel, exact: true })
    .click();
  await page.waitForTimeout(180);
  if (closeAfter) {
    await closeDisplaySettingsOnViewport(page);
  }
}

async function clickToolbarAction(page, label) {
  const directBtn = page.locator('.tt-editor-toolbar').getByRole('button', { name: label, exact: true });
  if (await directBtn.isVisible().catch(() => false)) {
    await directBtn.click();
    return;
  }
  await page.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' }).click();
  await page
    .locator('.tt-overflow-panel.tt-overflow-open')
    .getByRole('button', { name: label, exact: true })
    .click();
}

test.describe('MT-62: Writing Typography, Editor Options, Zen Mode, Sidebar Collapse, Split Resize & Bidirectional Scroll Sync (M48)', () => {
  test('verifies typography/options persistence, Zen mode & Escape priority, desktop sidebar collapse, split resize, bidirectional scroll sync, click-to-jump, and mobile 360px/320px layouts', async ({
    browser,
  }) => {
    const api = new LiveApiClient();
    const createdDocIds = [];
    let auth = null;
    let origPrefs = null;

    try {
      const desktopCtx = await browser.newContext({
        viewport: { width: 1280, height: 800 },
        locale: 'ja-JP',
        extraHTTPHeaders: getExtraHeaders(),
        ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      });
      const page = await desktopCtx.newPage();
      const errors = attachErrorCollectors(page);

      try {
      await openApp(page);
      auth = await loginOrRegisterShared(page, api, 'm48');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);
      origPrefs = await api.resetDisplayPreferencesToDefault();
      await openApp(page);

      // 1. Create a long Markdown document with headings, long unwrapped lines, paragraphs, and a code block
      await createNewDocumentViaUi(page);
      const docId = await page.evaluate(() => globalThis.__tamatsuzura?.editor?.currentDocId || null);
      expect(docId).toBeTruthy();
      createdDocIds.push(docId);
      await page.locator('.tt-title-input').fill('M48 表示カスタマイズ＆分割同期検証');

      const longLine = '長い一行の折り返し検証テキスト '.repeat(35).trim();
      const sections = [];
      for (let i = 1; i <= 26; i += 1) {
        sections.push(`## セクション${i}`);
        sections.push(`セクション${i}の本文段落です。執筆表示の書体・行間・読書幅・双方向スクロール同期およびクリックジャンプを検証するための十分な長さを持つ段落文章です。`);
        sections.push('');
      }
      const sampleMd = [
        '# M48 総合検証ドキュメント',
        '',
        longLine,
        '',
        '```js',
        'const greeting = "hello M48";',
        '```',
        '',
        ...sections,
      ].join('\n');

      await setEditorBodyAndCursor(page, sampleMd, 0);

      // Pin a token on <tt-codemirror-editor> to prove toggles never remount CodeMirror
      await page.evaluate(() => {
        const host = document.getElementById('tt-cm-editor');
        if (host) {
          host.__ttM48MountToken = 'stable-cm-host';
        }
      });

      // Switch briefly to Split to compare baseline font size between editor and preview
      await page.locator('.tt-mode-switch').getByRole('tab', { name: '分割' }).click();
      await expect(page.locator('.tt-workspace-split')).toBeVisible();

      const baselineMetrics = await page.evaluate(() => {
        const cm = document.querySelector('.cm-content');
        const prev = document.querySelector('.tt-md-preview');
        return {
          cmFontSize: cm ? parseFloat(getComputedStyle(cm).fontSize) : 0,
          prevFontSize: prev ? parseFloat(getComputedStyle(prev).fontSize) : 0,
          cmLineHeight: cm ? parseFloat(getComputedStyle(cm).lineHeight) : 0,
        };
      });
      expect(baselineMetrics.cmFontSize).toBeGreaterThanOrEqual(15);
      expect(Math.abs(baselineMetrics.cmFontSize - baselineMetrics.prevFontSize)).toBeLessThanOrEqual(1);

      // 2. Writing typography & editor behavior options inside the collapsible Advanced accordion
      await openDisplaySettingsOnViewport(page);
      await expect(page.locator('.tt-display-advanced-section')).toHaveCount(0);
      await page.locator('.tt-display-advanced-toggle-btn').click();
      await expect(page.locator('.tt-display-advanced-section')).toBeVisible();

      await setDisplayOption(page, '文字サイズ', '大', { advanced: true });
      await setDisplayOption(page, '書体', '明朝', { advanced: true });
      await setDisplayOption(page, '行間', '広め', { advanced: true });
      await setDisplayOption(page, '本文幅', '読書幅', { advanced: true });
      await setDisplayOption(page, '行番号', '非表示', { advanced: true });
      await setDisplayOption(page, '折り返し', 'OFF', { advanced: true });
      await setDisplayOption(page, 'タイプライタースクロール', 'ON', { advanced: true, closeAfter: true });

      const styledMetrics = await page.evaluate(() => {
        const root = document.documentElement;
        const cm = document.querySelector('.cm-content');
        const scroller = document.querySelector('.cm-scroller');
        const prev = document.querySelector('.tt-md-preview');
        return {
          fontSize: root.dataset.fontSize,
          fontFamily: root.dataset.fontFamily,
          lineHeight: root.dataset.lineHeight,
          contentWidth: root.dataset.contentWidth,
          lineNumbers: root.dataset.lineNumbers,
          lineWrap: root.dataset.lineWrap,
          typewriterScroll: root.dataset.typewriterScroll,
          cmFontSize: cm ? parseFloat(getComputedStyle(cm).fontSize) : 0,
          prevFontSize: prev ? parseFloat(getComputedStyle(prev).fontSize) : 0,
          cmLineHeight: cm ? parseFloat(getComputedStyle(cm).lineHeight) : 0,
          cmPaddingTop: cm ? parseFloat(getComputedStyle(cm).paddingTop) : 0,
          cmScrollOverflowX: scroller ? scroller.scrollWidth - scroller.clientWidth : 0,
          lineNumbersCount: document.querySelectorAll('.cm-lineNumbers').length,
        };
      });

      expect(styledMetrics.fontSize).toBe('large');
      expect(styledMetrics.fontFamily).toBe('serif');
      expect(styledMetrics.lineHeight).toBe('relaxed');
      expect(styledMetrics.contentWidth).toBe('readable');
      expect(styledMetrics.lineNumbers).toBe('false');
      expect(styledMetrics.lineWrap).toBe('false');
      expect(styledMetrics.typewriterScroll).toBe('true');
      expect(styledMetrics.cmFontSize).toBeGreaterThan(baselineMetrics.cmFontSize);
      expect(styledMetrics.prevFontSize).toBeGreaterThan(baselineMetrics.prevFontSize);
      expect(styledMetrics.cmLineHeight).toBeGreaterThan(baselineMetrics.cmLineHeight);
      expect(styledMetrics.cmPaddingTop).toBeGreaterThan(150);
      expect(styledMetrics.cmScrollOverflowX).toBeGreaterThan(40);
      expect(styledMetrics.lineNumbersCount).toBe(0);

      // Save document and reload to verify every M48 Phase 1 option persists
      await page.locator('.tt-editor-toolbar').getByRole('button', { name: '保存' }).click();
      await expect(page.locator('.tt-state-saved')).toBeVisible({ timeout: 15_000 });

      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 20_000 });
      const persistedAfterReload = await page.evaluate(() => ({
        fontSize: document.documentElement.dataset.fontSize,
        fontFamily: document.documentElement.dataset.fontFamily,
        lineHeight: document.documentElement.dataset.lineHeight,
        contentWidth: document.documentElement.dataset.contentWidth,
        lineNumbers: document.documentElement.dataset.lineNumbers,
        lineWrap: document.documentElement.dataset.lineWrap,
        typewriterScroll: document.documentElement.dataset.typewriterScroll,
        lineNumbersCount: document.querySelectorAll('.cm-lineNumbers').length,
      }));
      expect(persistedAfterReload).toEqual({
        fontSize: 'large',
        fontFamily: 'serif',
        lineHeight: 'relaxed',
        contentWidth: 'readable',
        lineNumbers: 'false',
        lineWrap: 'false',
        typewriterScroll: 'true',
        lineNumbersCount: 0,
      });

      // Re-enable wrapping so readable-width max-width constraint applies cleanly, then verify & reset typography defaults
      await setDisplayOption(page, '折り返し', 'ON', { advanced: true });
      const readableMaxWidth = await page.evaluate(() => {
        const cm = document.querySelector('.cm-content');
        return cm ? getComputedStyle(cm).maxWidth : 'none';
      });
      expect(readableMaxWidth).not.toBe('none');

      await setDisplayOption(page, '文字サイズ', '標準', { advanced: true });
      await setDisplayOption(page, '書体', '等幅', { advanced: true });
      await setDisplayOption(page, '行間', '標準', { advanced: true });
      await setDisplayOption(page, '本文幅', '全幅', { advanced: true });
      await setDisplayOption(page, '行番号', '表示', { advanced: true });
      await setDisplayOption(page, 'タイプライタースクロール', 'OFF', { advanced: true, closeAfter: true });
      await expect(page.locator('.cm-lineNumbers')).toHaveCount(1);

      // Re-pin mount token after reload
      await page.evaluate(() => {
        const host = document.getElementById('tt-cm-editor');
        if (host) {
          host.__ttM48MountToken = 'stable-cm-host-2';
        }
      });

      // 3. Zen (focus) mode: toggle via toolbar & Ctrl+Alt+Z, Undo preservation, Search clearance, Escape priority
      await page.locator('.cm-content').click();
      await page.evaluate(() => {
        const view = globalThis.__tamatsuzura?.editor?.view;
        if (!view) throw new Error('CodeMirror view not mounted');
        view.dispatch({ changes: { from: 0, to: 0, insert: 'ZenUndo確認\n' } });
      });
      await expect(page.locator('.cm-content')).toContainText('ZenUndo確認');

      await clickToolbarAction(page, '集中');
      await expect(page.locator('.tt-app.tt-app-zen')).toBeVisible();
      await expect(page.locator('.tt-header')).toBeHidden();
      await expect(page.locator('.tt-sidebar')).toBeHidden();
      await expect(page.locator('.tt-editor-toolbar')).toBeHidden();
      await expect(page.locator('.tt-statusbar')).toBeHidden();
      const zenExitBtn = page.locator('[data-zen-exit="true"]');
      await expect(zenExitBtn).toBeVisible();

      // CodeMirror was NOT remounted and Undo still works inside Zen mode
      expect(
        await page.evaluate(() => document.getElementById('tt-cm-editor')?.__ttM48MountToken || null)
      ).toBe('stable-cm-host-2');
      await page.locator('.cm-content').click();
      await page.keyboard.press('Control+KeyZ');
      await expect(page.locator('.cm-content')).not.toContainText('ZenUndo確認');

      // Open Search panel inside Zen mode: verify no overlap with .tt-zen-exit-btn and Escape closes Search before Zen
      await page.keyboard.press('Control+KeyF');
      await expect(page.locator('.tt-search-panel')).toBeVisible();
      const overlapCheck = await page.evaluate(() => {
        const exitRect = document.querySelector('[data-zen-exit="true"]')?.getBoundingClientRect();
        const closeBtn = document.querySelector('.tt-search-panel .tt-btn-ghost');
        const closeRect = closeBtn?.getBoundingClientRect();
        if (!exitRect || !closeRect) return { ok: false };
        const overlaps = !(
          closeRect.right <= exitRect.left ||
          closeRect.left >= exitRect.right ||
          closeRect.bottom <= exitRect.top ||
          closeRect.top >= exitRect.bottom
        );
        return { ok: true, overlaps };
      });
      expect(overlapCheck.ok).toBe(true);
      expect(overlapCheck.overlaps).toBe(false);

      // Escape #1 closes Search panel ONLY (Zen remains active)
      await page.keyboard.press('Escape');
      await expect(page.locator('.tt-search-panel')).toHaveCount(0);
      await expect(page.locator('.tt-app.tt-app-zen')).toBeVisible();

      // Escape #2 exits Zen mode cleanly
      await page.keyboard.press('Escape');
      await expect(page.locator('.tt-app.tt-app-zen')).toHaveCount(0);
      await expect(page.locator('.tt-header')).toBeVisible();

      // Shortcut Ctrl+Alt+Z toggles Zen mode ON, and Shortcuts Help modal lists it & takes Escape priority
      await page.keyboard.press('Control+Alt+KeyZ');
      await expect(page.locator('.tt-app.tt-app-zen')).toBeVisible();
      await page.keyboard.press('Control+Slash');
      const shortcutsModal = page.locator('.tt-shortcuts-modal');
      await expect(shortcutsModal).toBeVisible();
      await expect(shortcutsModal).toContainText('集中（Zen）モードの切替');
      await expect(shortcutsModal).toContainText('Ctrl+Alt+Z');
      await page.keyboard.press('Escape');
      await expect(shortcutsModal).toHaveCount(0);
      await expect(page.locator('.tt-app.tt-app-zen')).toBeVisible();

      // Floating exit button always exits Zen mode cleanly
      await zenExitBtn.click();
      await expect(page.locator('.tt-app.tt-app-zen')).toHaveCount(0);
      await expect(page.locator('.tt-header')).toBeVisible();

      // 4. Desktop Sidebar Collapse (>= 900px) & reload persistence
      const sidebar = page.locator('#tt-doc-sidebar');
      const sidebarToggleBtn = page.locator('.tt-sidebar-toggle-btn');
      await expect(sidebar).toBeVisible();
      await expect(sidebarToggleBtn).toHaveAttribute('aria-expanded', 'true');
      const editorWidthExpanded = await page.evaluate(
        () => document.querySelector('.tt-editor-pane')?.getBoundingClientRect().width || 0
      );

      await sidebarToggleBtn.click();
      await expect(sidebar).toBeHidden();
      await expect(sidebarToggleBtn).toHaveAttribute('aria-expanded', 'false');
      await expect
        .poll(() => page.evaluate(() => document.documentElement.dataset.sidebarCollapsed))
        .toBe('true');
      const editorWidthCollapsed = await page.evaluate(
        () => document.querySelector('.tt-editor-pane')?.getBoundingClientRect().width || 0
      );
      expect(editorWidthCollapsed).toBeGreaterThan(editorWidthExpanded + 200);

      // Reload confirms desktop sidebar stays collapsed
      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 20_000 });
      await expect(sidebar).toBeHidden();
      await expect(sidebarToggleBtn).toHaveAttribute('aria-expanded', 'false');

      // Re-expand sidebar
      await sidebarToggleBtn.click();
      await expect(sidebar).toBeVisible();
      await expect(sidebarToggleBtn).toHaveAttribute('aria-expanded', 'true');

      // 5. Split Pane Drag Resize, Keyboard Adjustment, Double-Click Reset & Persistence
      await page.evaluate(() => {
        const host = document.getElementById('tt-cm-editor');
        if (host) {
          host.__ttM48MountToken = 'stable-cm-host-3';
        }
      });

      await page.locator('.tt-mode-switch').getByRole('tab', { name: '分割' }).click();
      await expect(page.locator('.tt-workspace-split')).toBeVisible();
      const resizer = page.locator('[data-split-resizer="true"]');
      await expect(resizer).toBeVisible();
      await expect(resizer).toHaveAttribute('aria-valuenow', '50');
      expect(
        await page.evaluate(() => document.getElementById('tt-cm-editor')?.__ttM48MountToken || null)
      ).toBe('stable-cm-host-3');

      // Drag resizer rightward to ~68%
      const dragGeom = await page.evaluate(() => {
        const r = document.querySelector('[data-split-resizer="true"]')?.getBoundingClientRect();
        const cm = document.querySelector('.tt-cm-pane')?.getBoundingClientRect();
        const pv = document.querySelector('.tt-preview-pane')?.getBoundingClientRect();
        return r && cm && pv
          ? {
              startX: r.left + r.width / 2,
              startY: r.top + r.height / 2,
              targetX: cm.left + (pv.right - cm.left) * 0.68,
            }
          : null;
      });
      expect(dragGeom).not.toBeNull();
      await page.mouse.move(dragGeom.startX, dragGeom.startY);
      await page.mouse.down();
      await page.mouse.move(dragGeom.targetX, dragGeom.startY, { steps: 6 });
      await page.mouse.up();
      await page.waitForTimeout(200);

      const ratioAfterDrag = Number(await resizer.getAttribute('aria-valuenow'));
      expect(ratioAfterDrag).toBeGreaterThanOrEqual(62);
      expect(ratioAfterDrag).toBeLessThanOrEqual(74);
      await expect
        .poll(() =>
          page.evaluate(() => {
            const raw = localStorage.getItem('tamatsuzura_device_layout_prefs');
            return raw ? JSON.parse(raw).splitRatioPercent : null;
          })
        )
        .toBe(ratioAfterDrag);
      const paneWidthsAfterDrag = await page.evaluate(() => ({
        cm: document.querySelector('.tt-cm-pane')?.getBoundingClientRect().width || 0,
        pv: document.querySelector('.tt-preview-pane')?.getBoundingClientRect().width || 0,
      }));
      expect(paneWidthsAfterDrag.cm).toBeGreaterThan(paneWidthsAfterDrag.pv + 120);

      // Reload & return to Split to confirm split ratio persisted
      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 20_000 });
      await page.locator('.tt-mode-switch').getByRole('tab', { name: '分割' }).click();
      await expect(resizer).toBeVisible();
      expect(Number(await resizer.getAttribute('aria-valuenow'))).toBe(ratioAfterDrag);

      // Keyboard resize: Home -> 20, ArrowRight -> 25, End -> 80, ArrowLeft -> 75
      await resizer.focus();
      await page.keyboard.press('Home');
      await expect(resizer).toHaveAttribute('aria-valuenow', '20');
      await page.keyboard.press('ArrowRight');
      await expect(resizer).toHaveAttribute('aria-valuenow', '25');
      await page.keyboard.press('End');
      await expect(resizer).toHaveAttribute('aria-valuenow', '80');
      await page.keyboard.press('ArrowLeft');
      await expect(resizer).toHaveAttribute('aria-valuenow', '75');

      // Double-click resets cleanly to 50:50
      await resizer.dblclick();
      await expect(resizer).toHaveAttribute('aria-valuenow', '50');
      expect(
        await page.evaluate(() => getComputedStyle(document.documentElement).getPropertyValue('--tt-split-ratio').trim())
      ).toBe('50');

      // 6. AST data-source-line, Bidirectional Scroll Sync (ON/OFF + Anti-Loop) & Preview Click-to-Jump
      const sourceBlockCount = await page.locator('.tt-md-preview [data-source-line]').count();
      expect(sourceBlockCount).toBeGreaterThan(30);

      const scrollSyncBtn = page.locator('.tt-scroll-sync-btn');
      await expect(scrollSyncBtn).toBeVisible();
      await expect(scrollSyncBtn).toHaveAttribute('aria-pressed', 'true');

      // Reset both panes to top first
      await page.evaluate(() => {
        const cmScroller = document.querySelector('.cm-scroller');
        const previewPane = document.querySelector('.tt-preview-pane');
        if (cmScroller) cmScroller.scrollTop = 0;
        if (previewPane) previewPane.scrollTop = 0;
      });
      await page.waitForTimeout(260);

      // Editor -> Preview scroll sync + anti-loop stability check
      const editorTargetScroll = await page.evaluate(() => {
        const cmScroller = document.querySelector('.cm-scroller');
        if (!cmScroller) return 0;
        const target = Math.min(700, Math.round((cmScroller.scrollHeight - cmScroller.clientHeight) * 0.55));
        cmScroller.scrollTop = target;
        cmScroller.dispatchEvent(new Event('scroll'));
        return target;
      });
      expect(editorTargetScroll).toBeGreaterThan(200);

      await expect
        .poll(() => page.evaluate(() => document.querySelector('.tt-preview-pane')?.scrollTop || 0))
        .toBeGreaterThan(180);

      // Wait beyond lock window to ensure no reverse feedback loop pulls editor back
      await page.waitForTimeout(260);
      const editorTopAfterSync = await page.evaluate(() => document.querySelector('.cm-scroller')?.scrollTop || 0);
      expect(Math.abs(editorTopAfterSync - editorTargetScroll)).toBeLessThanOrEqual(5);

      // Preview -> Editor scroll sync
      await page.evaluate(() => {
        const previewPane = document.querySelector('.tt-preview-pane');
        if (!previewPane) return;
        previewPane.scrollTop = 0;
        previewPane.dispatchEvent(new Event('scroll'));
      });
      await expect
        .poll(() => page.evaluate(() => document.querySelector('.cm-scroller')?.scrollTop || 0))
        .toBeLessThanOrEqual(20);

      // Toggle Scroll Sync OFF via toolbar quick button -> editor scroll must NOT move preview
      await scrollSyncBtn.click();
      await expect(scrollSyncBtn).toHaveAttribute('aria-pressed', 'false');
      await expect
        .poll(() => page.evaluate(() => document.documentElement.dataset.scrollSync))
        .toBe('false');
      await page.waitForTimeout(260);

      await page.evaluate(() => {
        const cmScroller = document.querySelector('.cm-scroller');
        const previewPane = document.querySelector('.tt-preview-pane');
        if (previewPane) previewPane.scrollTop = 0;
        if (cmScroller) {
          cmScroller.scrollTop = 450;
          cmScroller.dispatchEvent(new Event('scroll'));
        }
      });
      await page.waitForTimeout(220);
      const previewTopWhileSyncOff = await page.evaluate(() => document.querySelector('.tt-preview-pane')?.scrollTop || 0);
      expect(previewTopWhileSyncOff).toBeLessThanOrEqual(5);

      // Re-enable Scroll Sync
      await scrollSyncBtn.click();
      await expect(scrollSyncBtn).toHaveAttribute('aria-pressed', 'true');
      await expect
        .poll(() => page.evaluate(() => document.documentElement.dataset.scrollSync))
        .toBe('true');

      // Preview click-to-jump: clicking a section heading in preview moves editor caret to its exact source line
      const targetHeading = page.locator('.tt-md-preview h2', { hasText: 'セクション15' });
      const expectedSourceLine = Number(await targetHeading.getAttribute('data-source-line'));
      expect(expectedSourceLine).toBeGreaterThan(30);
      const cursorLineBeforeClick = await page.evaluate(() => {
        const view = globalThis.__tamatsuzura?.editor?.view;
        return view ? view.state.doc.lineAt(view.state.selection.main.head).number : -1;
      });
      expect(cursorLineBeforeClick).not.toBe(expectedSourceLine);
      await targetHeading.scrollIntoViewIfNeeded();
      await page.waitForTimeout(260);
      const previewTopBeforeClick = await page.evaluate(() => document.querySelector('.tt-preview-pane')?.scrollTop || 0);

      await targetHeading.click();
      await expect
        .poll(() =>
          page.evaluate(() => {
            const view = globalThis.__tamatsuzura?.editor?.view;
            return view ? view.state.doc.lineAt(view.state.selection.main.head).number : -1;
          })
        )
        .toBe(expectedSourceLine);

      // Preview click-to-jump suppresses reverse echo so preview stays calmly where the user clicked
      await page.waitForTimeout(260);
      const previewTopAfterClick = await page.evaluate(() => document.querySelector('.tt-preview-pane')?.scrollTop || 0);
      expect(Math.abs(previewTopAfterClick - previewTopBeforeClick)).toBeLessThanOrEqual(20);

      // Clicking interactive code-block copy button in preview does NOT jump editor caret back to line 5
      const codeCopyBtn = page.locator('.tt-md-code-copy-btn').first();
      await codeCopyBtn.scrollIntoViewIfNeeded();
      await page.waitForTimeout(260);
      await codeCopyBtn.click();
      await page.waitForTimeout(200);
      const cursorLineAfterCopyClick = await page.evaluate(() => {
        const view = globalThis.__tamatsuzura?.editor?.view;
        return view ? view.state.doc.lineAt(view.state.selection.main.head).number : -1;
      });
      expect(cursorLineAfterCopyClick).toBe(expectedSourceLine);

      expect(errors.consoleErrors).toEqual([]);
      expect(errors.pageErrors).toEqual([]);
      } finally {
        await desktopCtx.close();
      }

      // 7. Mobile 360x640 & 320x568 verification: desktop-only controls hidden, scrollable advanced bar, compact/standard Zen exit button
      if (auth?.creds && createdDocIds.length > 0) {
        const mobileCtx = await browser.newContext({
          viewport: { width: 360, height: 640 },
          hasTouch: true,
          isMobile: true,
          locale: 'ja-JP',
          extraHTTPHeaders: getExtraHeaders(),
          ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
        });
        const mobilePage = await mobileCtx.newPage();
        const mobileErrors = attachErrorCollectors(mobilePage);

        try {
        await openApp(mobilePage);
        await loginOrRegisterShared(mobilePage, api, 'm48');

        // Even if desktop sidebarCollapsed was previously stored true, mobile PaneList still displays the document list
        await mobilePage.evaluate(() => {
          const raw = localStorage.getItem('tamatsuzura_device_layout_prefs');
          const parsed = raw ? JSON.parse(raw) : {};
          parsed.sidebarCollapsed = true;
          localStorage.setItem('tamatsuzura_device_layout_prefs', JSON.stringify(parsed));
        });
        await mobilePage.reload({ waitUntil: 'domcontentloaded' });
        await mobilePage.locator('.tt-doc-list').waitFor({ state: 'visible', timeout: 20_000 });
        await expect(mobilePage.locator('.tt-sidebar-toggle-btn')).toBeHidden();

        // Open test document
        await mobilePage.locator('.tt-doc-select-btn', { hasText: 'M48 表示カスタマイズ＆分割同期検証' }).first().click();
        await mobilePage.locator('.cm-content').waitFor({ state: 'visible', timeout: 20_000 });
        await expect(mobilePage.locator('[data-split-resizer="true"]')).toHaveCount(0);

        // Expand Advanced display settings bar on 360x640 and 320x568: scrollable with zero horizontal overflow
        await ensureAdvancedDisplayOpen(mobilePage);
        const bar360 = await mobilePage.evaluate(() => {
          const bar = document.querySelector('.tt-display-settings-bar');
          return {
            overflowX: bar ? bar.scrollWidth - bar.clientWidth : 0,
            height: bar ? bar.getBoundingClientRect().height : 0,
            viewportH: window.innerHeight,
          };
        });
        expect(bar360.overflowX).toBeLessThanOrEqual(2);
        expect(bar360.height).toBeLessThanOrEqual(bar360.viewportH - 50);

        await mobilePage.setViewportSize({ width: 320, height: 568 });
        await mobilePage.waitForTimeout(200);
        const bar320 = await mobilePage.evaluate(() => {
          const bar = document.querySelector('.tt-display-settings-bar');
          return {
            overflowX: bar ? bar.scrollWidth - bar.clientWidth : 0,
            height: bar ? bar.getBoundingClientRect().height : 0,
            viewportH: window.innerHeight,
          };
        });
        expect(bar320.overflowX).toBeLessThanOrEqual(2);
        expect(bar320.height).toBeLessThanOrEqual(bar320.viewportH - 50);
        await closeDisplaySettingsOnViewport(mobilePage);

        // Enter Zen mode on 320x568 (auto-compact): compact label "集中解除" visible, slim height, no search overlap
        await clickToolbarAction(mobilePage, '集中');
        await expect(mobilePage.locator('.tt-app.tt-app-zen')).toBeVisible();
        const mobileZenCompact = await mobilePage.evaluate(() => {
          const btn = document.querySelector('[data-zen-exit="true"]');
          const full = btn?.querySelector('.tt-label-full');
          const compact = btn?.querySelector('.tt-label-compact');
          const rect = btn?.getBoundingClientRect();
          return {
            fullHidden: full ? getComputedStyle(full).display === 'none' : false,
            compactText: compact ? (compact.textContent || '').trim() : '',
            compactVisible: compact ? getComputedStyle(compact).display !== 'none' : false,
            height: rect ? rect.height : 0,
            overflowX: document.documentElement.scrollWidth - document.documentElement.clientWidth,
          };
        });
        expect(mobileZenCompact.fullHidden).toBe(true);
        expect(mobileZenCompact.compactVisible).toBe(true);
        expect(mobileZenCompact.compactText).toBe('集中解除');
        expect(mobileZenCompact.height).toBeGreaterThan(0);
        expect(mobileZenCompact.height).toBeLessThan(40);
        expect(mobileZenCompact.overflowX).toBeLessThanOrEqual(2);

        // Open Search panel inside mobile Zen mode and verify exit button does not overlap search close button
        await mobilePage.keyboard.press('Control+KeyF');
        await expect(mobilePage.locator('.tt-search-panel')).toBeVisible();
        const mobileSearchOverlap = await mobilePage.evaluate(() => {
          const exitRect = document.querySelector('[data-zen-exit="true"]')?.getBoundingClientRect();
          const closeRect = document.querySelector('.tt-search-panel .tt-btn-ghost')?.getBoundingClientRect();
          if (!exitRect || !closeRect) return { ok: false };
          const overlaps = !(
            closeRect.right <= exitRect.left ||
            closeRect.left >= exitRect.right ||
            closeRect.bottom <= exitRect.top ||
            closeRect.top >= exitRect.bottom
          );
          return { ok: true, overlaps };
        });
        expect(mobileSearchOverlap.ok).toBe(true);
        expect(mobileSearchOverlap.overlaps).toBe(false);
        // Click the Search panel's close button directly to prove .tt-zen-exit-btn does not intercept taps on 320x568
        await mobilePage.locator('.tt-search-panel').getByRole('button', { name: '閉じる' }).click();
        await expect(mobilePage.locator('.tt-search-panel')).toHaveCount(0);
        await expect(mobilePage.locator('.tt-app.tt-app-zen')).toBeVisible();

        // Exit Zen mode cleanly via floating exit button
        await mobilePage.locator('[data-zen-exit="true"]').click();
        await expect(mobilePage.locator('.tt-app.tt-app-zen')).toHaveCount(0);

        // Standard density restores >= 44px touch target on .tt-zen-exit-btn
        await mobilePage.setViewportSize({ width: 360, height: 640 });
        await setDisplayOption(mobilePage, 'レイアウト', '標準', { closeAfter: true });
        await clickToolbarAction(mobilePage, '集中');
        await expect(mobilePage.locator('.tt-app.tt-app-zen')).toBeVisible();
        const standardZenHeight = await mobilePage.evaluate(
          () => document.querySelector('[data-zen-exit="true"]')?.getBoundingClientRect().height || 0
        );
        expect(standardZenHeight).toBeGreaterThanOrEqual(44);
        await mobilePage.locator('[data-zen-exit="true"]').click();
        await expect(mobilePage.locator('.tt-app.tt-app-zen')).toHaveCount(0);
        await setDisplayOption(mobilePage, 'レイアウト', '自動', { closeAfter: true });

        expect(mobileErrors.consoleErrors).toEqual([]);
        expect(mobileErrors.pageErrors).toEqual([]);
        } finally {
          await mobileCtx.close();
        }
      }
    } finally {
      if (auth?.creds) {
        await api.login(auth.creds.username, auth.creds.password).catch(() => {});
        await api.restoreUserPreferences(origPrefs).catch(() => {});
        for (const id of createdDocIds) {
          await api.softDeleteDocument(id).catch(() => {});
          await api.permanentDeleteDocument(id).catch(() => {});
        }
      }
    }
  });
});
