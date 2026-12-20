import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  closeInspector,
  createNewDocumentViaUi,
  getBaseUrl,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
  openInspectorTab,
  openSettingsModal,
  openToolbarMoreMenu,
  setEditorBody,
} from '../helpers/live.mjs';

async function getEditorTextAndSelection(page) {
  return await page.evaluate(() => {
    const editor = globalThis.__tamatsuzura?.editor;
    if (!editor || !editor.view) {
      return null;
    }
    const st = editor.view.state;
    const sel = st.selection.main;
    const activeEl = document.activeElement;
    const isFocused = Boolean(
      editor.view.hasFocus ||
        (activeEl && typeof activeEl.closest === 'function' && activeEl.closest('.cm-content'))
    );
    return {
      text: st.doc.toString(),
      anchor: sel.anchor,
      head: sel.head,
      selectedText: st.sliceDoc(Math.min(sel.anchor, sel.head), Math.max(sel.anchor, sel.head)),
      isFocused,
    };
  });
}

async function setEditorTextAndSelection(page, text, anchor, head = anchor) {
  await page.evaluate(
    ({ bodyText, selAnchor, selHead }) => {
      const editor = globalThis.__tamatsuzura?.editor;
      if (!editor || !editor.view) {
        throw new Error('CodeMirror view is not mounted');
      }
      const view = editor.view;
      view.focus();
      view.dispatch({
        changes: { from: 0, to: view.state.doc.length, insert: bodyText },
        selection: { anchor: selAnchor, head: selHead },
      });
    },
    { bodyText: text, selAnchor: anchor, selHead: head }
  );
}

test.describe('MT-44: Standard Keyboard Shortcuts on Desktop & Narrow Viewports (M30)', () => {
  test('supports Google Docs-based shortcuts, toggle formatting, preview cycle, help modal, and guards on desktop', async ({
    browser,
  }) => {
    const api = new LiveApiClient();
    const baseUrl = getBaseUrl();
    const ctx = await browser.newContext({
      viewport: { width: 1280, height: 800 },
      extraHTTPHeaders: getExtraHeaders(),
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
    });
    const page = await ctx.newPage();
    const errors = attachErrorCollectors(page);
    let createdDocId = null;
    let auth = null;

    try {
      await openApp(page, baseUrl);
      auth = await loginOrRegisterShared(page, api, 'm30d');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');

      // 1. Shortcuts Help tab opens via Ctrl+/ even with no document selected, closes via Escape and Settings modal
      await page.keyboard.press('Control+Slash');
      const helpModal = page.locator('.tt-shortcuts-modal');
      await expect(helpModal).toBeVisible();
      await expect(helpModal).toContainText('Ctrl+K');
      await expect(helpModal).toContainText('Ctrl+Shift+P');
      await page.keyboard.press('Escape');
      await expect(helpModal).toBeHidden();

      await openSettingsModal(page, 'shortcuts');
      await expect(helpModal).toBeVisible();
      // Pressing Ctrl+/ again toggles shortcuts modal closed
      await page.keyboard.press('Control+Slash');
      await expect(helpModal).toBeHidden();

      // 2. Create Markdown document and verify OS-aware tooltips without altering aria-label/text
      await createNewDocumentViaUi(page);
      createdDocId = await page.evaluate(() => globalThis.__tamatsuzura?.editor?.currentDocId || null);
      await page.locator('.tt-title-input').fill('M30 ショートカット検証');
      await expect(page.locator('.tt-save-btn')).toHaveAttribute('aria-label', '保存');
      await expect(page.locator('.tt-save-btn')).toHaveAttribute('title', '保存 (Ctrl+S)');
      await expect(page.locator('.tt-md-helper-bar').getByRole('button', { name: '太字' })).toHaveAttribute(
        'title',
        '太字 (Ctrl+B)'
      );
      await expect(page.locator('.tt-md-helper-bar').getByRole('button', { name: 'リンク' })).toHaveAttribute(
        'title',
        'リンク (Ctrl+K)'
      );
      await expect(page.locator('.tt-header .tt-launcher-trigger-btn')).toHaveAttribute(
        'title',
        '検索・コマンド (Ctrl+Alt+K)'
      );
      await expect(page.locator('.tt-editor-toolbar .tt-toolbar-search-btn')).toHaveAttribute(
        'title',
        '検索・置換 (Ctrl+F)'
      );

      // 3. Inline Markdown formatting + nested ***bold+italic*** + toggle off
      await setEditorTextAndSelection(page, 'hello world', 6, 11);
      await page.keyboard.press('Control+b');
      expect((await getEditorTextAndSelection(page)).text).toBe('hello **world**');

      // Italic inside bold -> ***world***, then toggle bold off -> *world*, then italic off -> world
      await page.keyboard.press('Control+i');
      expect((await getEditorTextAndSelection(page)).text).toBe('hello ***world***');
      await page.keyboard.press('Control+b');
      expect((await getEditorTextAndSelection(page)).text).toBe('hello *world*');
      await page.keyboard.press('Control+i');
      expect((await getEditorTextAndSelection(page)).text).toBe('hello world');

      // Strikethrough via Alt+Shift+5 (Google Docs Win/Linux) and toggle off via Ctrl+Shift+X
      await page.keyboard.press('Alt+Shift+Digit5');
      expect((await getEditorTextAndSelection(page)).text).toBe('hello ~~world~~');
      await page.keyboard.press('Control+Shift+KeyX');
      expect((await getEditorTextAndSelection(page)).text).toBe('hello world');

      // Inline code via Ctrl+E (apply + toggle off)
      await page.keyboard.press('Control+e');
      expect((await getEditorTextAndSelection(page)).text).toBe('hello `world`');
      await page.keyboard.press('Control+e');
      expect((await getEditorTextAndSelection(page)).text).toBe('hello world');

      // Link insertion via Ctrl+K (Google Docs standard; must NOT open command palette)
      await page.keyboard.press('Control+k');
      await expect(page.locator('.tt-command-palette')).toBeHidden();
      const afterLink = await getEditorTextAndSelection(page);
      expect(afterLink.text).toBe('hello [world](https://)');
      expect(afterLink.selectedText).toBe('https://');

      // Smart URL detection on Ctrl+K
      await setEditorTextAndSelection(page, 'https://example.com', 0, 19);
      await page.keyboard.press('Control+k');
      const afterUrlLink = await getEditorTextAndSelection(page);
      expect(afterUrlLink.text).toBe('[](https://example.com)');
      expect(afterUrlLink.anchor).toBe(1);

      // 4. Headings 1..6 switching, repeat toggle, and level 0 clear
      await setEditorTextAndSelection(page, 'Heading Target', 0, 0);
      await page.keyboard.press('Control+Alt+Digit1');
      expect((await getEditorTextAndSelection(page)).text).toBe('# Heading Target');
      await page.keyboard.press('Control+Alt+Digit3');
      expect((await getEditorTextAndSelection(page)).text).toBe('### Heading Target');
      await page.keyboard.press('Control+Alt+Digit3');
      expect((await getEditorTextAndSelection(page)).text).toBe('Heading Target');
      await page.keyboard.press('Control+Alt+Digit6');
      expect((await getEditorTextAndSelection(page)).text).toBe('###### Heading Target');
      await page.keyboard.press('Control+Alt+Digit0');
      expect((await getEditorTextAndSelection(page)).text).toBe('Heading Target');

      // 5. Lists (bullet / ordered sequential / checklist) + blockquote + indent/outdent
      await setEditorTextAndSelection(page, 'one\ntwo', 0, 7);
      await page.keyboard.press('Control+Shift+Digit8');
      expect((await getEditorTextAndSelection(page)).text).toBe('- one\n- two');
      await page.keyboard.press('Control+Shift+Digit7');
      expect((await getEditorTextAndSelection(page)).text).toBe('1. one\n2. two');
      await page.keyboard.press('Control+Shift+Digit9');
      expect((await getEditorTextAndSelection(page)).text).toBe('- [ ] one\n- [ ] two');
      await page.keyboard.press('Control+Shift+Digit9');
      expect((await getEditorTextAndSelection(page)).text).toBe('one\ntwo');

      await page.keyboard.press('Control+Shift+Period');
      expect((await getEditorTextAndSelection(page)).text).toBe('> one\n> two');
      await page.keyboard.press('Control+Shift+Period');
      expect((await getEditorTextAndSelection(page)).text).toBe('one\ntwo');

      // Indent / outdent via Ctrl+] / Ctrl+[ (Google Docs standard) and Tab / Shift+Tab
      await setEditorTextAndSelection(page, 'indent line', 0, 0);
      await page.keyboard.press('Control+BracketRight');
      const afterIndent = (await getEditorTextAndSelection(page)).text;
      expect(afterIndent.length).toBeGreaterThan('indent line'.length);
      expect(afterIndent.trim()).toBe('indent line');
      await page.keyboard.press('Control+BracketLeft');
      expect((await getEditorTextAndSelection(page)).text).toBe('indent line');

      // 6. Ruby (Ctrl+Alt+R) and Bouten toggle (Ctrl+Alt+D)
      await setEditorTextAndSelection(page, '漢字', 0, 2);
      await page.keyboard.press('Control+Alt+KeyR');
      expect((await getEditorTextAndSelection(page)).text).toBe('｜漢字《》');

      await setEditorTextAndSelection(page, '強調', 0, 2);
      await page.keyboard.press('Control+Alt+KeyD');
      expect((await getEditorTextAndSelection(page)).text).toBe('《《強調》》');
      await page.keyboard.press('Control+Alt+KeyD');
      expect((await getEditorTextAndSelection(page)).text).toBe('強調');

      // 7. Helper bar button uses the same smart toggle logic
      await setEditorTextAndSelection(page, 'btnToggle', 0, 9);
      const boldHelperBtn = page.locator('.tt-md-helper-bar').getByRole('button', { name: '太字' });
      await boldHelperBtn.click();
      expect((await getEditorTextAndSelection(page)).text).toBe('**btnToggle**');
      await boldHelperBtn.click();
      expect((await getEditorTextAndSelection(page)).text).toBe('btnToggle');

      // 8. Undo / Redo (typing immediately followed by formatting isolates into its own Undo step via isolateHistory)
      await setEditorTextAndSelection(page, '', 0, 0);
      await page.locator('.cm-content').click();
      await page.keyboard.type('typedWord');
      await page.keyboard.press('Control+Alt+Digit1');
      expect((await getEditorTextAndSelection(page)).text).toBe('# typedWord');
      // Immediate Undo reverts only the heading shortcut while keeping the freshly typed word intact
      await page.keyboard.press('Control+z');
      expect((await getEditorTextAndSelection(page)).text).toBe('typedWord');
      await page.keyboard.press('Control+y');
      expect((await getEditorTextAndSelection(page)).text).toBe('# typedWord');

      await setEditorTextAndSelection(page, 'btnToggle', 0, 9);
      await boldHelperBtn.click();
      expect((await getEditorTextAndSelection(page)).text).toBe('**btnToggle**');
      await page.keyboard.press('Control+z');
      expect((await getEditorTextAndSelection(page)).text).toBe('btnToggle');
      await page.keyboard.press('Control+y');
      expect((await getEditorTextAndSelection(page)).text).toBe('**btnToggle**');
      await page.keyboard.press('Control+z');
      expect((await getEditorTextAndSelection(page)).text).toBe('btnToggle');
      await page.keyboard.press('Control+Shift+KeyZ');
      expect((await getEditorTextAndSelection(page)).text).toBe('**btnToggle**');

      // Focus a non-input button and verify Ctrl+Z / Ctrl+Y still operate on editor safely
      const headerSettingsBtn = page.locator('.tt-header .tt-header-settings-btn');
      await headerSettingsBtn.focus();
      await page.keyboard.press('Control+z');
      expect((await getEditorTextAndSelection(page)).text).toBe('btnToggle');
      await headerSettingsBtn.focus();
      await page.keyboard.press('Control+y');
      expect((await getEditorTextAndSelection(page)).text).toBe('**btnToggle**');

      // 9. Save shortcut Ctrl+S (and Ctrl+Shift+S does not falsely save)
      await page.keyboard.press('Control+Shift+KeyS');
      await expect(page.locator('.tt-save-btn')).toBeEnabled();
      await page.keyboard.press('Control+s');
      await expect(page.locator('.tt-state-saved')).toBeVisible({ timeout: 15_000 });
      await expect(page.locator('.tt-statusbar')).toContainText('r2');

      // 10. Command palette migrated to Ctrl+Shift+P
      await page.keyboard.press('Control+Shift+KeyP');
      await expect(page.locator('.tt-command-palette')).toBeVisible();
      await page.keyboard.press('Escape');
      await expect(page.locator('.tt-command-palette')).toBeHidden();

      // 11. Preview toggle cycle Ctrl+Alt+P (desktop: Edit -> Split -> Preview -> Edit with auto-focus return)
      await expect(page.locator('.tt-workspace-edit')).toBeVisible();
      await page.keyboard.press('Control+Alt+KeyP');
      await expect(page.locator('.tt-workspace-split')).toBeVisible();
      await page.keyboard.press('Control+Alt+KeyP');
      await expect(page.locator('.tt-workspace-preview')).toBeVisible();
      await page.keyboard.press('Control+Alt+KeyP');
      await expect(page.locator('.tt-workspace-edit')).toBeVisible();
      await expect.poll(async () => (await getEditorTextAndSelection(page))?.isFocused).toBe(true);

      // 12. Native input guard: title field focus must NOT trigger Markdown shortcuts on editor body
      const titleInput = page.locator('.tt-title-input');
      await titleInput.click();
      await page.keyboard.press('Control+b');
      expect((await getEditorTextAndSelection(page)).text).toBe('**btnToggle**');

      // 13. Plain text guard: Markdown formatting shortcuts disabled; preview toggle (M67 Phase 1), indent/undo/save/help work
      await openInspectorTab(page, 'organize');
      const formatSelect = page.locator('.tt-metadata-panel select.tt-select');
      await expect(formatSelect).toBeVisible();
      await formatSelect.selectOption('plain_text');
      await setEditorTextAndSelection(page, 'plain text', 0, 5);
      await page.keyboard.press('Control+b');
      await page.keyboard.press('Control+i');
      await page.keyboard.press('Control+k');
      await page.keyboard.press('Control+Alt+Digit1');
      expect((await getEditorTextAndSelection(page)).text).toBe('plain text');
      // M67 Phase 1: PlainText supports Edit -> Split -> Preview -> Edit preview cycle
      await page.keyboard.press('Control+Alt+KeyP');
      await expect(page.locator('.tt-workspace-split')).toBeVisible();
      await page.keyboard.press('Control+Alt+KeyP');
      await expect(page.locator('.tt-workspace-preview')).toBeVisible();
      await page.keyboard.press('Control+Alt+KeyP');
      await expect(page.locator('.tt-workspace-edit')).toBeVisible();
      await expect.poll(async () => (await getEditorTextAndSelection(page))?.isFocused).toBe(true);

      // Indent + undo works in plain text
      await page.keyboard.press('Control+BracketRight');
      expect((await getEditorTextAndSelection(page)).text.trim()).toBe('plain text');
      expect((await getEditorTextAndSelection(page)).text.length).toBeGreaterThan('plain text'.length);
      await page.keyboard.press('Control+z');
      expect((await getEditorTextAndSelection(page)).text).toBe('plain text');

      // Switch back to Markdown, save, then move to Trash and verify read-only guard
      await formatSelect.selectOption('markdown');
      await closeInspector(page);
      await setEditorBody(page, 'Readonly Markdown Check');
      await page.keyboard.press('Control+s');
      await expect(page.locator('.tt-state-saved')).toBeVisible({ timeout: 15_000 });

      const trashMore = await openToolbarMoreMenu(page);
      await trashMore.getByRole('button', { name: 'ゴミ箱へ' }).click();
      await expect(page.locator('.tt-toast')).toContainText('ゴミ箱へ移動しました', { timeout: 10_000 });

      await page.getByRole('tab', { name: 'ゴミ箱' }).click();
      await page.locator('.tt-doc-select-btn', { hasText: 'M30 ショートカット検証' }).first().click();
      await expect(page.locator('.tt-state-readonly')).toBeVisible({ timeout: 10_000 });

      await page.locator('.cm-content').click();
      await page.keyboard.press('Control+b');
      expect((await getEditorTextAndSelection(page)).text).toBe('Readonly Markdown Check');
      // Preview toggle still works on read-only Markdown
      await page.keyboard.press('Control+Alt+KeyP');
      await expect(page.locator('.tt-workspace-split')).toBeVisible();

      expect(errors.pageErrors).toEqual([]);
      expect(errors.consoleErrors).toEqual([]);
    } finally {
      if (auth?.usingExisting && auth?.creds && createdDocId) {
        try {
          const cleanupApi = new LiveApiClient();
          await cleanupApi.login(auth.creds.username, auth.creds.password);
          await cleanupApi.softDeleteDocument(createdDocId).catch(() => {});
          await cleanupApi.permanentDeleteDocument(createdDocId).catch(() => {});
        } catch {
          // best-effort cleanup for shared existing account
        }
      }
      await ctx.close();
    }
  });

  test('works consistently on narrow viewport (360x640) even with compact layout and collapsed helper bar, while guarding PaneList', async ({
    browser,
  }) => {
    const api = new LiveApiClient();
    const baseUrl = getBaseUrl();
    const ctx = await browser.newContext({
      viewport: { width: 360, height: 640 },
      extraHTTPHeaders: getExtraHeaders(),
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
    });
    const page = await ctx.newPage();
    const errors = attachErrorCollectors(page);
    let createdDocId = null;
    let auth = null;

    try {
      await openApp(page, baseUrl);
      auth = await loginOrRegisterShared(page, api, 'm30n');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');

      await createNewDocumentViaUi(page);
      createdDocId = await page.evaluate(() => globalThis.__tamatsuzura?.editor?.currentDocId || null);
      await page.locator('.tt-title-input').fill('M30 狭幅キーボード');

      // Collapse Markdown helper bar in narrow compact layout
      const mdToggle = page.locator('.tt-md-helper-toggle-btn');
      await mdToggle.click();
      await expect(page.locator('.tt-md-helper-bar')).toBeHidden();

      // Physical keyboard shortcuts still work seamlessly on narrow viewport
      await setEditorTextAndSelection(page, 'narrow text', 0, 6);
      await page.keyboard.press('Control+b');
      expect((await getEditorTextAndSelection(page)).text).toBe('**narrow** text');
      await page.keyboard.press('Control+b');
      expect((await getEditorTextAndSelection(page)).text).toBe('narrow text');

      await page.keyboard.press('Control+Alt+Digit2');
      expect((await getEditorTextAndSelection(page)).text).toBe('## narrow text');

      await page.keyboard.press('Control+Shift+Digit8');
      expect((await getEditorTextAndSelection(page)).text).toBe('- ## narrow text');

      await page.keyboard.press('Control+BracketRight');
      expect((await getEditorTextAndSelection(page)).text.startsWith(' ')).toBe(true);
      await page.keyboard.press('Control+BracketLeft');
      expect((await getEditorTextAndSelection(page)).text).toBe('- ## narrow text');

      // Undo / Redo + Save via keyboard (verify actual body rollback and redo restoration)
      await page.keyboard.press('Control+BracketRight');
      const indentedNarrow = (await getEditorTextAndSelection(page)).text;
      expect(indentedNarrow.startsWith(' ')).toBe(true);
      await page.keyboard.press('Control+z');
      expect((await getEditorTextAndSelection(page)).text).toBe('- ## narrow text');
      await page.keyboard.press('Control+y');
      expect((await getEditorTextAndSelection(page)).text).toBe(indentedNarrow);
      await page.keyboard.press('Control+s');
      await expect(page.locator('.tt-state-saved')).toBeVisible({ timeout: 15_000 });

      // Narrow viewport preview toggle switches Edit <-> Preview directly (skips ModeSplit)
      await expect(page.locator('.tt-workspace-edit')).toBeVisible();
      await page.keyboard.press('Control+Alt+KeyP');
      await expect(page.locator('.tt-workspace-preview')).toBeVisible();
      await page.keyboard.press('Control+Alt+KeyP');
      await expect(page.locator('.tt-workspace-edit')).toBeVisible();

      // Command palette via Ctrl+Shift+P on narrow viewport
      await page.keyboard.press('Control+Shift+KeyP');
      await expect(page.locator('.tt-command-palette')).toBeVisible();
      await page.keyboard.press('Escape');
      await expect(page.locator('.tt-command-palette')).toBeHidden();

      // Shortcuts help tab in Settings modal on narrow 360px viewport: visible, single-column grid, header not squashed
      await page.keyboard.press('Control+Slash');
      const helpModal = page.locator('.tt-shortcuts-modal');
      await expect(helpModal).toBeVisible();
      const modalMetrics = await page.evaluate(() => {
        const modal = document.querySelector('.tt-settings-modal');
        const header = document.querySelector('.tt-settings-header');
        const grid = document.querySelector('.tt-shortcuts-grid');
        return {
          modalRight: modal ? modal.getBoundingClientRect().right : 999,
          headerHeight: header ? header.getBoundingClientRect().height : 0,
          gridCols: grid ? getComputedStyle(grid).gridTemplateColumns.split(' ').length : 0,
        };
      });
      expect(modalMetrics.modalRight).toBeLessThanOrEqual(360);
      expect(modalMetrics.headerHeight).toBeGreaterThanOrEqual(24);
      expect(modalMetrics.gridCols).toBe(1);
      await page.keyboard.press('Escape');
      await expect(helpModal).toBeHidden();

      // Return to list (PaneList) on narrow viewport:
      // M50 enables Command Palette on any authenticated screen including mobile PaneList,
      // while editor-only preview toggle (Ctrl+Alt+P) remains guarded when editor shell is hidden.
      await page.locator('.tt-editor-toolbar').getByRole('button', { name: '一覧へ' }).click();
      await expect(page.locator('.tt-pane-list')).toBeVisible();
      await page.keyboard.press('Control+Shift+KeyP');
      await expect(page.locator('.tt-command-palette')).toBeVisible();
      await page.keyboard.press('Escape');
      await expect(page.locator('.tt-command-palette')).toBeHidden();
      await page.keyboard.press('Control+Alt+KeyP');
      await expect(page.locator('.tt-workspace-preview')).toHaveCount(0);
      // Help modal via Ctrl+/ still opens on authenticated list screen
      await page.keyboard.press('Control+Slash');
      await expect(helpModal).toBeVisible();
      await page.keyboard.press('Escape');
      await expect(helpModal).toBeHidden();

      expect(errors.pageErrors).toEqual([]);
      expect(errors.consoleErrors).toEqual([]);
    } finally {
      if (auth?.usingExisting && auth?.creds && createdDocId) {
        try {
          const cleanupApi = new LiveApiClient();
          await cleanupApi.login(auth.creds.username, auth.creds.password);
          await cleanupApi.softDeleteDocument(createdDocId).catch(() => {});
          await cleanupApi.permanentDeleteDocument(createdDocId).catch(() => {});
        } catch {
          // best-effort cleanup for shared existing account
        }
      }
      await ctx.close();
    }
  });
});
