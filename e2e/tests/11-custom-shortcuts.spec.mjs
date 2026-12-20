import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  createNewDocumentViaUi,
  getBaseUrl,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
} from '../helpers/live.mjs';

async function getEditorTextAndSelection(page) {
  return await page.evaluate(() => {
    const editor = globalThis.__tamatsuzura?.editor;
    if (!editor || !editor.view) {
      return null;
    }
    const st = editor.view.state;
    const sel = st.selection.main;
    return {
      text: st.doc.toString(),
      anchor: sel.anchor,
      head: sel.head,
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

test.describe('MT-45: Customizable Keyboard Shortcuts & Extension Bindings (M31)', () => {
  test('supports customizing standard & extension shortcuts, conflict resolution, reload persistence, zero-querySelector plain typing, and reset on desktop', async ({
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
      auth = await loginOrRegisterShared(page, api, 'm31d');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');

      await createNewDocumentViaUi(page);
      createdDocId = await page.evaluate(() => globalThis.__tamatsuzura?.editor?.currentDocId || null);
      await page.locator('.tt-title-input').fill('M31 カスタムショートカット検証');

      // 1. Open shortcuts modal in clean view-first mode (no reset-all or extension section initially)
      const headerHelpBtn = page.locator('.tt-header').getByRole('button', { name: 'ショートカット' });
      await headerHelpBtn.click();
      const modal = page.locator('.tt-shortcuts-modal');
      await expect(modal).toBeVisible();
      await expect(modal.locator('.tt-shortcuts-edit-toggle')).toBeVisible();
      await expect(modal.locator('.tt-shortcuts-reset-all')).toHaveCount(0);
      await expect(modal.locator('.tt-shortcuts-ext-section')).toHaveCount(0);

      // 2. Enter edit mode -> extension section appears
      await modal.locator('.tt-shortcuts-edit-toggle').click();
      await expect(modal.locator('.tt-shortcuts-ext-section')).toBeVisible();

      // 3. Recording Escape cancels recording WITHOUT closing the shortcuts modal
      const boldRow = modal.locator('[data-shortcut-target="builtin:bold"]');
      await boldRow.locator('.tt-shortcuts-btn-change').click();
      await expect(boldRow).toHaveAttribute('data-shortcut-recording', 'true');
      await page.keyboard.press('Escape');
      await expect(modal).toBeVisible();
      await expect(boldRow).not.toHaveAttribute('data-shortcut-recording', 'true');

      // 4. Forbidden reserved key (Ctrl+C) shows validation error without mutating binding
      await boldRow.locator('.tt-shortcuts-btn-change').click();
      await page.keyboard.press('Control+KeyC');
      await expect(modal.locator('.tt-shortcuts-error-box')).toBeVisible();
      await expect(boldRow).toContainText('Ctrl+B');

      // 5. Remap builtin:bold -> Ctrl+Shift+B and builtin:undo -> Ctrl+U (overrides CodeMirror historyKeymap)
      await boldRow.locator('.tt-shortcuts-btn-change').click();
      await page.keyboard.press('Control+Shift+KeyB');
      await expect(boldRow).toContainText('Ctrl+Shift+B');
      await expect(modal.locator('.tt-shortcuts-reset-all')).toBeVisible();

      const undoRow = modal.locator('[data-shortcut-target="builtin:undo"]');
      await undoRow.locator('.tt-shortcuts-btn-change').click();
      await page.keyboard.press('Control+KeyU');
      await expect(undoRow).toContainText('Ctrl+U');

      // 6. Disable builtin:indent_more auxiliary shortcut (Tab must stay fixed and active)
      const indentRow = modal.locator('[data-shortcut-target="builtin:indent_more"]');
      await indentRow.locator('.tt-shortcuts-btn-disable').click();
      await expect(indentRow.locator('.tt-shortcuts-badge-fixed')).toBeVisible();

      // 7. Close modal and verify remapped Bold, remapped Undo (no stale Ctrl+Z), and fixed Tab indent
      await modal.locator('[data-modal-close="true"]').click();
      await expect(modal).toBeHidden();

      await expect(page.locator('.tt-md-helper-bar').getByRole('button', { name: '太字' })).toHaveAttribute(
        'title',
        '太字 (Ctrl+Shift+B)'
      );
      await expect(page.locator('.tt-editor-toolbar').getByRole('button', { name: '戻す' })).toHaveAttribute(
        'title',
        '戻す (Ctrl+U)'
      );

      await setEditorTextAndSelection(page, 'hello world', 6, 11);
      // Old Ctrl+B must NOT fire
      await page.keyboard.press('Control+KeyB');
      expect((await getEditorTextAndSelection(page)).text).toBe('hello world');
      // New Ctrl+Shift+B MUST fire
      await page.keyboard.press('Control+Shift+KeyB');
      expect((await getEditorTextAndSelection(page)).text).toBe('hello **world**');

      // Old Ctrl+Z must neither leak through CodeMirror historyKeymap nor steal focus to native <input> undo
      await page.keyboard.press('Control+KeyZ');
      expect((await getEditorTextAndSelection(page)).text).toBe('hello **world**');
      await expect(page.locator('.tt-title-input')).toHaveValue('M31 カスタムショートカット検証');
      // New Ctrl+U MUST undo cleanly
      await page.keyboard.press('Control+KeyU');
      expect((await getEditorTextAndSelection(page)).text).toBe('hello world');

      // Disabled Ctrl+] must NOT indent, while fixed Tab MUST still indent
      await setEditorTextAndSelection(page, 'tabline', 0, 0);
      await page.keyboard.press('Control+BracketRight');
      expect((await getEditorTextAndSelection(page)).text).toBe('tabline');
      await page.keyboard.press('Tab');
      const afterTab = (await getEditorTextAndSelection(page)).text;
      expect(afterTab.length).toBeGreaterThan('tabline'.length);
      expect(afterTab.trim()).toBe('tabline');

      // 8. Conflict warning + overwrite (Italic takes Ctrl+Shift+B from Bold),
      //    assign extension command ruby-tools/strip-ruby -> Ctrl+Shift+R,
      //    and disable builtin:shortcuts_help (Mod+/)
      await headerHelpBtn.click();
      await expect(modal).toBeVisible();
      await modal.locator('.tt-shortcuts-edit-toggle').click();

      const italicRow = modal.locator('[data-shortcut-target="builtin:italic"]');
      await italicRow.locator('.tt-shortcuts-btn-change').click();
      await page.keyboard.press('Control+Shift+KeyB');
      await expect(modal.locator('.tt-shortcuts-conflict-box')).toBeVisible();
      await modal.locator('.tt-shortcuts-conflict-confirm').click();
      await expect(modal.locator('.tt-shortcuts-conflict-box')).toHaveCount(0);
      await expect(italicRow).toContainText('Ctrl+Shift+B');
      await expect(boldRow).toContainText('無効');

      const stripRubyRow = modal.locator('[data-shortcut-target="ext:ruby-tools/strip-ruby"]');
      await stripRubyRow.locator('.tt-shortcuts-btn-change').click();
      await page.keyboard.press('Control+Shift+KeyR');
      await expect(stripRubyRow).toContainText('Ctrl+Shift+R');

      const helpRow = modal.locator('[data-shortcut-target="builtin:shortcuts_help"]');
      await helpRow.locator('.tt-shortcuts-btn-disable').click();
      await expect(helpRow).toContainText('無効');

      await modal.locator('[data-modal-close="true"]').click();
      await expect(modal).toBeHidden();

      // Empty-key fallback on disabled buttons: no empty parens "()"
      await expect(headerHelpBtn).toHaveAttribute('title', 'ショートカット');
      await expect(page.locator('.tt-md-helper-bar').getByRole('button', { name: '太字' })).toHaveAttribute(
        'title',
        '太字'
      );

      // Disabled Ctrl+/ must neither open help modal nor trigger CodeMirror toggleComment
      await setEditorTextAndSelection(page, 'plain line', 0, 5);
      await page.keyboard.press('Control+Slash');
      await expect(modal).toBeHidden();
      expect((await getEditorTextAndSelection(page)).text).toBe('plain line');

      // Command palette displays the custom kbd badge for strip-ruby
      await page.keyboard.press('Control+Shift+KeyP');
      const palette = page.locator('.tt-command-palette');
      await expect(palette).toBeVisible();
      await expect(palette).toContainText('Ctrl+Shift+R');
      await page.keyboard.press('Escape');
      await expect(palette).toBeHidden();

      // Extension shortcut executes strip-ruby on editor content
      await setEditorTextAndSelection(page, '｜漢字《かんじ》', 0, 0);
      await page.keyboard.press('Control+Shift+KeyR');
      await expect
        .poll(async () => (await getEditorTextAndSelection(page))?.text)
        .toBe('漢字');

      // 9. Hot-path performance verification: plain character typing triggers 0 querySelector calls inside keydown
      await setEditorTextAndSelection(page, '', 0, 0);
      await page.evaluate(() => {
        const orig = document.querySelector.bind(document);
        globalThis.__ttQuerySelectorCount = 0;
        globalThis.__ttOrigQuerySelector = orig;
        document.querySelector = function (...args) {
          globalThis.__ttQuerySelectorCount += 1;
          return orig(...args);
        };
      });
      await page.keyboard.type('abcde');
      const qsDuringPlainTyping = await page.evaluate(() => {
        const count = globalThis.__ttQuerySelectorCount;
        if (globalThis.__ttOrigQuerySelector) {
          document.querySelector = globalThis.__ttOrigQuerySelector;
          delete globalThis.__ttOrigQuerySelector;
        }
        return count;
      });
      expect(qsDuringPlainTyping).toBe(0);
      expect((await getEditorTextAndSelection(page)).text).toBe('abcde');

      // Save document so reload restores cleanly, then reload and verify IndexedDB persistence
      await page.keyboard.press('Control+KeyS');
      await expect(page.locator('.tt-save-btn')).toBeDisabled({ timeout: 10000 });

      await page.reload({ waitUntil: 'domcontentloaded' });
      await expect(page.locator('.tt-cm-host .cm-content')).toBeVisible({ timeout: 20000 });
      await expect(headerHelpBtn).toHaveAttribute('title', 'ショートカット');
      await expect(page.locator('.tt-md-helper-bar').getByRole('button', { name: '斜体' })).toHaveAttribute(
        'title',
        '斜体 (Ctrl+Shift+B)'
      );

      // Re-open via header button (recovery path when Ctrl+/ is disabled) and reset all (confirming inline prompt)
      await headerHelpBtn.click();
      await expect(modal).toBeVisible();
      await modal.locator('.tt-shortcuts-reset-all').click();
      await expect(modal.locator('.tt-shortcuts-reset-all-confirm')).toBeVisible();
      await modal.locator('.tt-shortcuts-reset-all-confirm-btn').click();
      await expect(modal.locator('.tt-shortcuts-reset-all')).toHaveCount(0);
      await modal.locator('[data-modal-close="true"]').click();
      await expect(modal).toBeHidden();

      // Defaults restored: Ctrl+/ reopens modal, Ctrl+B bolds again
      await expect(headerHelpBtn).toHaveAttribute('title', 'ショートカット (Ctrl+/)');
      await page.keyboard.press('Control+Slash');
      await expect(modal).toBeVisible();
      await page.keyboard.press('Escape');
      await expect(modal).toBeHidden();

      await setEditorTextAndSelection(page, 'restored', 0, 8);
      await page.keyboard.press('Control+KeyB');
      expect((await getEditorTextAndSelection(page)).text).toBe('**restored**');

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

  test('keeps shortcuts modal read-only without edit controls on narrow touch smartphone viewport', async ({
    browser,
  }) => {
    const api = new LiveApiClient();
    const baseUrl = getBaseUrl();
    const ctx = await browser.newContext({
      viewport: { width: 360, height: 640 },
      hasTouch: true,
      isMobile: true,
      extraHTTPHeaders: getExtraHeaders(),
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
    });
    const page = await ctx.newPage();
    const errors = attachErrorCollectors(page);

    try {
      await openApp(page, baseUrl);
      const auth = await loginOrRegisterShared(page, api, 'm31m');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');

      // Open header menu -> shortcuts modal
      const menuBtn = page.locator('.tt-header').getByRole('button', { name: 'メニュー' });
      await expect(menuBtn).toBeVisible();
      await menuBtn.click();
      await page.locator('.tt-header').getByRole('button', { name: 'ショートカット' }).click();

      const modal = page.locator('.tt-shortcuts-modal');
      await expect(modal).toBeVisible();
      await expect(modal.locator('.tt-shortcuts-edit-toggle')).toHaveCount(0);
      await expect(modal.locator('.tt-shortcuts-reset-all')).toHaveCount(0);
      await expect(modal.locator('.tt-shortcuts-ext-section')).toHaveCount(0);
      await modal.locator('[data-modal-close="true"]').click();
      await expect(modal).toBeHidden();

      expect(errors.pageErrors).toEqual([]);
      expect(errors.consoleErrors).toEqual([]);
    } finally {
      await ctx.close();
    }
  });
});
