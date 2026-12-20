import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  createNewDocumentViaUi,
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
  await page.waitForTimeout(250);
}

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

test.describe('MT-59: Editor Core Polish, GFM/Code Highlighting, Copy, PlainText Ruby, Anchors, A11y & Print CSS (M45)', () => {
  test('verifies GFM/code highlight, preview code copy, PlainText ruby/bouten, macro regressions, >250-block #anchor jump, overflow Escape, filtered trash labels, and multi-page @media print', async ({
    browser,
  }) => {
    const api = new LiveApiClient();
    const ctx = await browser.newContext({
      viewport: { width: 1280, height: 800 },
      locale: 'ja-JP',
      extraHTTPHeaders: getExtraHeaders(),
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      permissions: ['clipboard-read', 'clipboard-write'],
    });
    const page = await ctx.newPage();
    const errors = attachErrorCollectors(page);
    const createdDocIds = [];
    let auth = null;

    try {
      await openApp(page);
      auth = await loginOrRegisterShared(page, api, 'm45');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);

      // 1. GFM & code-block syntax highlighting in CodeMirror + preview code copy button
      await createNewDocumentViaUi(page);
      const mdDocId = await page.evaluate(() => globalThis.__tamatsuzura?.editor?.currentDocId || null);
      if (mdDocId) createdDocIds.push(mdDocId);
      await page.locator('.tt-title-input').fill('M45 品質＆印刷検証');

      const gfmSample = [
        '# M45 見出しテスト',
        '',
        '~~打ち消し線~~ と [内部リンク](#M45%20見出しテスト)',
        '',
        '- [x] 完了タスク',
        '- [ ] 未完了タスク',
        '',
        '| 列A | 列B |',
        '| --- | --- |',
        '| 値1 | 値2 |',
        '',
        '```javascript',
        'const greeting = "hello";',
        'function greet(name) {',
        '  return greeting + " " + name;',
        '}',
        '```',
        '',
        '```',
        'plain fenced block',
        '```',
      ].join('\n');

      await setEditorTextAndSelection(page, gfmSample, 0, 0);
      await page.waitForTimeout(300);

      // Verify CodeMirror applies syntax highlight spans (including fenced JS keywords/strings and GFM tokens)
      const cmHighlightInfo = await page.evaluate(() => {
        const cmContent = document.querySelector('.cm-content');
        if (!cmContent) return { coloredSpans: 0, jsKeywordColored: false };
        const baseColor = window.getComputedStyle(cmContent).color;
        const spans = Array.from(cmContent.querySelectorAll('span'));
        let coloredSpans = 0;
        let jsKeywordColored = false;
        for (const sp of spans) {
          const style = window.getComputedStyle(sp);
          if (style.color && style.color !== baseColor) {
            coloredSpans += 1;
            const txt = (sp.textContent || '').trim();
            if (txt === 'const' || txt === 'function' || txt === 'return') {
              jsKeywordColored = true;
            }
          }
        }
        return { coloredSpans, jsKeywordColored };
      });
      expect(cmHighlightInfo.coloredSpans).toBeGreaterThan(3);
      expect(cmHighlightInfo.jsKeywordColored).toBe(true);

      // Verify Mod-Alt-g does NOT open CodeMirror's unstyled English goto-line dialog
      await page.locator('.cm-content').click();
      await page.keyboard.press('Control+Alt+KeyG');
      await page.waitForTimeout(150);
      await expect(page.locator('.cm-gotoLine')).toHaveCount(0);

      // Switch to Preview mode and verify code block header, language badge, and one-click copy
      await page.getByRole('tab', { name: 'プレビュー' }).click();
      const codeBlocks = page.locator('.tt-md-preview .tt-md-code-block');
      await expect(codeBlocks).toHaveCount(2);
      await expect(codeBlocks.nth(0).locator('.tt-md-code-lang')).toHaveText('javascript');
      await expect(codeBlocks.nth(1).locator('.tt-md-code-header')).toHaveClass(/tt-md-code-header-nolang/);

      // Spy on navigator.clipboard.writeText so copy works cleanly even on non-HTTPS localhost origins
      await page.evaluate(() => {
        globalThis.__m45Copied = [];
        try {
          Object.defineProperty(navigator, 'clipboard', {
            configurable: true,
            value: {
              writeText: async (text) => {
                globalThis.__m45Copied.push(text);
              },
            },
          });
        } catch {
          // Fallback to native clipboard if non-configurable
        }
      });

      await codeBlocks.nth(0).locator('.tt-md-code-copy-btn').click();
      await expect(page.locator('.tt-toast')).toContainText('コードをクリップボードにコピーしました。');
      const copiedText = await page.evaluate(async () => {
        if (Array.isArray(globalThis.__m45Copied) && globalThis.__m45Copied.length > 0) {
          return globalThis.__m45Copied[0];
        }
        if (navigator.clipboard && typeof navigator.clipboard.readText === 'function') {
          return await navigator.clipboard.readText();
        }
        return '';
      });
      expect(copiedText).toContain('const greeting = "hello";');
      expect(copiedText).toContain('return greeting + " " + name;');

      // 2. Overflow menu Escape close + focus restoration (overflow popover activates at <= 899px)
      await page.setViewportSize({ width: 700, height: 800 });
      await page.waitForTimeout(150);
      const moreBtn = page.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' });
      await expect(moreBtn).toBeVisible();
      await moreBtn.click();
      const overflowPanel = page.locator('.tt-editor-toolbar .tt-overflow-panel.tt-overflow-open');
      await expect(overflowPanel).toBeVisible();
      await page.keyboard.press('Escape');
      await expect(overflowPanel).toHaveCount(0);
      await expect(moreBtn).toBeFocused();
      await page.setViewportSize({ width: 1280, height: 800 });
      await page.waitForTimeout(150);

      // 3. Macro regressions (Markdown list Enter continuation, Ctrl+Shift+K deleteLine, Japanese/CJK Ext B word move)
      await page.getByRole('tab', { name: '編集' }).click();
      await setEditorTextAndSelection(page, '- first\n- second', 7, 7);
      const recIndicator = page.locator('.tt-macro-rec-indicator');
      await page.keyboard.press('Control+Alt+Shift+KeyR');
      await expect(recIndicator).toBeVisible();
      await page.keyboard.press('Enter');
      await page.keyboard.type('added');
      await page.keyboard.press('Control+Alt+Shift+KeyR');
      await expect(recIndicator).toHaveCount(0);
      expect((await getEditorTextAndSelection(page)).text).toBe('- first\n- added\n- second');

      // Replay list Enter macro once -> should insert another "- added" bullet line cleanly
      await page.keyboard.press('Control+Alt+KeyX');
      await expect
        .poll(async () => (await getEditorTextAndSelection(page))?.text)
        .toBe('- first\n- added\n- added\n- second');

      // deleteLine (Ctrl+Shift+K) recording & replay
      await setEditorTextAndSelection(page, 'drop1\ndrop2\nkeep3', 0, 0);
      await page.keyboard.press('Control+Alt+Shift+KeyR');
      await expect(recIndicator).toBeVisible();
      await page.keyboard.press('Control+Shift+KeyK');
      await page.keyboard.press('Control+Alt+Shift+KeyR');
      await expect(recIndicator).toHaveCount(0);
      expect((await getEditorTextAndSelection(page)).text).toBe('drop2\nkeep3');
      await page.keyboard.press('Control+Alt+KeyX');
      await expect
        .poll(async () => (await getEditorTextAndSelection(page))?.text)
        .toBe('keep3');

      // CJK Ext B surrogate pair (𠀋) word move macro replay must not corrupt surrogates
      await setEditorTextAndSelection(page, '𠀋漢字 テスト\n𠀋漢字 テスト', 0, 0);
      await page.keyboard.press('Control+Alt+Shift+KeyR');
      await expect(recIndicator).toBeVisible();
      await page.keyboard.press('Control+ArrowRight');
      await page.keyboard.type('!');
      await page.keyboard.press('ArrowDown');
      await page.keyboard.press('Home');
      await page.keyboard.press('Control+Alt+Shift+KeyR');
      await expect(recIndicator).toHaveCount(0);
      await page.keyboard.press('Control+Alt+KeyX');
      await expect
        .poll(async () => (await getEditorTextAndSelection(page))?.text)
        .toBe('𠀋漢字! テスト\n𠀋漢字! テスト');

      // 4. Preview #anchor normalization + >250-block truncated preview auto-expand + broken anchor URL protection
      const longParagraphs = Array.from({ length: 260 }, (_, idx) => `本文段落 ${idx + 1} のテスト文章です。`).join('\n\n');
      const longDocBody = [
        '[最終章へジャンプ](#最終章%20テスト)',
        '',
        '[存在しない見出し](#missing-anchor-target)',
        '',
        longParagraphs,
        '',
        '## 最終章 テスト',
        '',
        '```haskell',
        'main :: IO ()',
        'main = putStrLn "print test"',
        '```',
        '',
        '```',
        'no-lang-code',
        '```',
        '',
        '> 引用ブロックの印刷配色テスト',
      ].join('\n');

      await setEditorTextAndSelection(page, longDocBody, 0, 0);
      await page.getByRole('tab', { name: 'プレビュー' }).click();
      const expandAllBtn = page.locator('.tt-preview-pane [data-preview-expand-all="true"]');
      await expect(expandAllBtn).toBeVisible({ timeout: 10_000 });
      await expect(page.locator('#tt-md-h-最終章-テスト')).toHaveCount(0);

      // Valid percent-encoded anchor beyond 250 blocks auto-expands, reveals target heading, and updates hash via replaceState
      await page.locator('.tt-md-preview a', { hasText: '最終章へジャンプ' }).click();
      await expect(expandAllBtn).toHaveCount(0, { timeout: 10_000 });
      await expect(page.locator('#tt-md-h-最終章-テスト')).toBeVisible({ timeout: 10_000 });
      await expect
        .poll(async () => await page.evaluate(() => decodeURIComponent(window.location.hash)))
        .toBe('#tt-md-h-最終章-テスト');

      // Broken anchor after expansion must not pollute location.hash or push a History entry
      const histLenBeforeBroken = await page.evaluate(() => window.history.length);
      await page.locator('.tt-md-preview a', { hasText: '存在しない見出し' }).click();
      await page.waitForTimeout(100);
      expect(await page.evaluate(() => decodeURIComponent(window.location.hash))).toBe('#tt-md-h-最終章-テスト');
      expect(await page.evaluate(() => window.history.length)).toBe(histLenBeforeBroken);

      // 5a. @media print emulation under Dark theme + Desktop ModeSplit (deduplicated preview-only print)
      await openDisplaySettingsOnViewport(page);
      await page.getByRole('group', { name: 'テーマ' }).getByRole('button', { name: 'ダーク' }).click();
      await closeDisplaySettingsOnViewport(page);
      await expect(page.locator('html')).toHaveAttribute('data-theme', 'dark');

      await page.getByRole('tab', { name: '分割' }).click();
      await page.waitForTimeout(300);

      await page.emulateMedia({ media: 'print' });
      await page.waitForTimeout(200);

      const auditPrintLayout = async () =>
        await page.evaluate(() => {
          const cs = (sel) => {
            const el = document.querySelector(sel);
            return el ? window.getComputedStyle(el) : null;
          };
          const app = cs('.tt-app');
          const editorPane = cs('.tt-editor-pane');
          const previewPane = cs('.tt-preview-pane');
          const header = cs('.tt-header');
          const sidebar = cs('.tt-sidebar');
          const toolbar = cs('.tt-editor-toolbar');
          const statusbar = cs('.tt-statusbar');
          const splitCmPane = cs('.tt-workspace-split .tt-cm-pane');
          const copyBtn = cs('.tt-md-code-copy-btn');
          const noLangHeader = cs('.tt-md-code-header-nolang');
          const langHeader = cs('.tt-md-code-header:not(.tt-md-code-header-nolang)');
          const quote = cs('.tt-md-quote');
          const previewEl = document.querySelector('.tt-preview-pane');
          const appEl = document.querySelector('.tt-app');
          return {
            appDisplay: app?.display,
            appOverflow: app?.overflow,
            appBg: app?.backgroundColor,
            appColor: app?.color,
            appScrollHeight: appEl ? appEl.scrollHeight : 0,
            editorPaneDisplay: editorPane?.display,
            editorPaneOverflow: editorPane?.overflow,
            previewOverflow: previewPane?.overflow,
            previewScrollHeight: previewEl ? previewEl.scrollHeight : 0,
            headerDisplay: header?.display,
            sidebarDisplay: sidebar?.display,
            toolbarDisplay: toolbar?.display,
            statusbarDisplay: statusbar?.display,
            splitCmPaneDisplay: splitCmPane?.display,
            copyBtnDisplay: copyBtn?.display,
            noLangHeaderDisplay: noLangHeader?.display,
            langHeaderDisplay: langHeader?.display,
            quoteColor: quote?.color,
          };
        });

      const splitPrintAudit = await auditPrintLayout();
      expect(splitPrintAudit.appDisplay).toBe('block');
      expect(splitPrintAudit.appOverflow).toBe('visible');
      expect(splitPrintAudit.appBg).toBe('rgb(255, 255, 255)');
      expect(splitPrintAudit.appColor).toBe('rgb(0, 0, 0)');
      expect(splitPrintAudit.appScrollHeight).toBeGreaterThan(2000);
      expect(splitPrintAudit.editorPaneDisplay).toBe('block');
      expect(splitPrintAudit.editorPaneOverflow).toBe('visible');
      expect(splitPrintAudit.previewOverflow).toBe('visible');
      expect(splitPrintAudit.previewScrollHeight).toBeGreaterThan(2000);
      expect(splitPrintAudit.headerDisplay).toBe('none');
      expect(splitPrintAudit.sidebarDisplay).toBe('none');
      expect(splitPrintAudit.toolbarDisplay).toBe('none');
      expect(splitPrintAudit.statusbarDisplay).toBe('none');
      expect(splitPrintAudit.splitCmPaneDisplay).toBe('none');
      expect(splitPrintAudit.copyBtnDisplay).toBe('none');
      expect(splitPrintAudit.noLangHeaderDisplay).toBe('none');
      expect(splitPrintAudit.langHeaderDisplay).toBe('flex');
      expect(splitPrintAudit.quoteColor).toBe('rgb(31, 41, 55)');

      // 5b. @media print at A4 portrait width (794px <= 899px mobile media boundary) in Preview mode
      await page.emulateMedia({ media: 'screen' });
      await page.setViewportSize({ width: 794, height: 1123 });
      await page.waitForTimeout(200);
      await page.getByRole('tab', { name: 'プレビュー' }).click();
      await page.waitForTimeout(200);
      await page.emulateMedia({ media: 'print' });
      await page.waitForTimeout(200);

      const a4PrintAudit = await auditPrintLayout();
      expect(a4PrintAudit.appDisplay).toBe('block');
      expect(a4PrintAudit.appOverflow).toBe('visible');
      expect(a4PrintAudit.editorPaneDisplay).toBe('block');
      expect(a4PrintAudit.editorPaneOverflow).toBe('visible');
      expect(a4PrintAudit.previewOverflow).toBe('visible');
      expect(a4PrintAudit.previewScrollHeight).toBeGreaterThan(2000);

      // Restore screen media, viewport, and theme
      await page.emulateMedia({ media: 'screen' });
      await page.setViewportSize({ width: 1280, height: 800 });
      await openDisplaySettingsOnViewport(page);
      await page.getByRole('group', { name: 'テーマ' }).getByRole('button', { name: '自動' }).click();
      await closeDisplaySettingsOnViewport(page);

      // Save MD doc before switching so no unsaved modal appears
      await page.getByRole('tab', { name: '編集' }).click();
      await page.keyboard.press('Control+KeyS');
      await expect(page.locator('.tt-state-saved')).toBeVisible({ timeout: 15_000 });

      // 6. PlainText ruby (Mod+Alt+R) & bouten (Mod+Alt+D) shortcuts + desktop toolbar buttons without .tt-md-helper-bar
      const plainDoc = await api.createDocument({
        title: 'M45 プレーンテキスト検証',
        body: '漢字 強調',
        format: 'plain_text',
      });
      createdDocIds.push(plainDoc.id);

      await openApp(page);
      await page.locator(`.tt-doc-select-btn[href$="/documents/${plainDoc.id}"]`).click();
      await page.locator('.cm-content').waitFor({ state: 'visible' });

      // PlainText must preserve M28 invariant: no .tt-md-helper-bar
      await expect(page.locator('.tt-md-helper-bar')).toHaveCount(0);

      // Select "漢字" (0..2) and press Ctrl+Alt+R -> ruby snippet inserted
      await setEditorTextAndSelection(page, '漢字 強調', 0, 2);
      await page.keyboard.press('Control+Alt+KeyR');
      await expect
        .poll(async () => (await getEditorTextAndSelection(page))?.text)
        .toBe('｜漢字《》 強調');

      // Select "強調" and press Ctrl+Alt+D -> bouten markers applied
      await setEditorTextAndSelection(page, '漢字 強調', 3, 5);
      await page.keyboard.press('Control+Alt+KeyD');
      await expect
        .poll(async () => (await getEditorTextAndSelection(page))?.text)
        .toBe('漢字 《《強調》》');

      // Toolbar exposes enabled ルビ / 傍点 actions directly on desktop in PlainText
      const rubyBtn = page.locator('.tt-editor-toolbar').getByRole('button', { name: 'ルビ' });
      const boutenBtn = page.locator('.tt-editor-toolbar').getByRole('button', { name: '傍点' });
      await expect(rubyBtn).toBeVisible();
      await expect(rubyBtn).toBeEnabled();
      await expect(boutenBtn).toBeVisible();
      await expect(boutenBtn).toBeEnabled();

      // Save plain doc cleanly
      await page.keyboard.press('Control+KeyS');
      await expect(page.locator('.tt-state-saved')).toBeVisible({ timeout: 15_000 });

      // 7. Filtered trash bulk action labels prevent misreading filtered actions as all-trash
      const trashDoc = await api.createDocument({
        title: 'M45ゴミ箱フィルタ対象',
        body: 'trash filter body',
        format: 'markdown',
      });
      createdDocIds.push(trashDoc.id);
      await api.softDeleteDocument(trashDoc.id);

      await page.locator('.tt-sidebar').getByRole('tab', { name: 'ゴミ箱' }).click();
      const bulkBar = page.locator('.tt-trash-bulk-bar');
      await expect(bulkBar).toBeVisible({ timeout: 10_000 });
      await expect(bulkBar).toContainText('すべて復元');
      await expect(bulkBar).toContainText('ゴミ箱を空にする');

      const searchBox = page.locator('.tt-sidebar .tt-search-input');
      await searchBox.fill('M45ゴミ箱フィルタ対象');
      await page.locator('.tt-sidebar').getByRole('button', { name: '検索' }).click();
      await expect(bulkBar).toContainText('絞込結果を復元', { timeout: 10_000 });
      await expect(bulkBar).toContainText('絞込結果を完全削除');

      // Clear search and return to active tab cleanly
      await searchBox.fill('');
      await page.locator('.tt-sidebar').getByRole('button', { name: '検索' }).click();
      await page.locator('.tt-sidebar').getByRole('tab', { name: '文書' }).click();

      expect(errors.pageErrors).toEqual([]);
      expect(errors.consoleErrors).toEqual([]);
    } finally {
      if (auth?.creds) {
        await api.login(auth.creds.username, auth.creds.password).catch(() => {});
        for (const id of createdDocIds) {
          await api.softDeleteDocument(id).catch(() => {});
          await api.permanentDeleteDocument(id).catch(() => {});
        }
      }
      await ctx.close();
    }
  });
});
