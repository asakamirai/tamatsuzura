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
  await page.waitForTimeout(300);
}

async function moveCursorToLine(page, lineNumber) {
  await page.evaluate((ln) => {
    const editor = globalThis.__tamatsuzura?.editor;
    if (!editor || !editor.view) {
      throw new Error('CodeMirror view is not mounted');
    }
    const view = editor.view;
    const lineInfo = view.state.doc.line(ln);
    view.focus();
    view.dispatch({
      selection: { anchor: lineInfo.from, head: lineInfo.from },
      scrollIntoView: true,
    });
  }, lineNumber);
  await page.waitForTimeout(220);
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

async function setDisplayOption(page, groupLabel, buttonLabel) {
  await openDisplaySettingsOnViewport(page);
  await page
    .locator('.tt-display-settings-bar')
    .getByLabel(groupLabel)
    .getByRole('button', { name: buttonLabel, exact: true })
    .click();
  await page.waitForTimeout(200);
  await closeDisplaySettingsOnViewport(page);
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

test.describe('MT-61: Live Outline Panel, Code Folding & Invisible Whitespace Toggle (M47)', () => {
  test('verifies live outline, cursor tracking, shortcut, code folding/unfolding, invisible whitespace toggle & persistence, >250-block preview jump, PlainText guards, and 360px/320px mobile layouts', async ({
    browser,
  }) => {
    const api = new LiveApiClient();
    const desktopCtx = await browser.newContext({
      viewport: { width: 1280, height: 800 },
      locale: 'ja-JP',
      extraHTTPHeaders: getExtraHeaders(),
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
    });
    const page = await desktopCtx.newPage();
    const errors = attachErrorCollectors(page);
    const createdDocIds = [];
    let auth = null;

    try {
      await openApp(page);
      auth = await loginOrRegisterShared(page, api, 'm47');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);

      // 1. Create a Markdown document with headings, fenced code block with '#', blockquote heading,
      //    and all invisible whitespace types (fullwidth space, ASCII space, tab, trailing spaces).
      await createNewDocumentViaUi(page);
      const docId = await page.evaluate(() => globalThis.__tamatsuzura?.editor?.currentDocId || null);
      expect(docId).toBeTruthy();
      createdDocIds.push(docId);
      await page.locator('.tt-title-input').fill('M47 アウトライン＆折りたたみ検証');

      const sampleMd = [
        '# 第一章',
        '全角\u3000スペースと半角 space と\tタブと末尾空白  ',
        '',
        '```markdown',
        '# コード内見出しは無視',
        'const x = 1;',
        '```',
        '',
        '> # 引用見出し',
        '> 引用本文',
        '',
        '## 引用見出し',
        '二番目の本文行',
        '',
        '### 詳細セクション',
        '詳細の本文',
        '',
        '# 第二章',
        '最終段落',
      ].join('\n');

      await setEditorBodyAndCursor(page, sampleMd, 0);

      // Mark the mounted <tt-codemirror-editor> element to verify outline toggle never remounts it
      await page.evaluate(() => {
        const host = document.getElementById('tt-cm-editor');
        if (host) {
          host.__ttM47MountToken = 'stable-cm-host';
        }
      });

      // 2. Open Live Outline via toolbar button and verify heading extraction, hierarchy, and DOM stability
      await clickToolbarAction(page, 'アウトライン');
      const outlinePanel = page.locator('.tt-outline-panel');
      await expect(outlinePanel).toBeVisible();
      await expect(outlinePanel.locator('.tt-outline-count')).toHaveText('4');

      const outlineItems = await outlinePanel.locator('.tt-outline-item').evaluateAll((btns) =>
        btns.map((b) => ({
          text: (b.querySelector('.tt-outline-item-text')?.textContent || '').trim(),
          line: (b.querySelector('.tt-outline-item-line')?.textContent || '').trim(),
          level: b.getAttribute('data-outline-level'),
          active: b.getAttribute('aria-current'),
        }))
      );
      expect(outlineItems).toEqual([
        { text: '第一章', line: 'L1', level: '1', active: 'location' },
        { text: '引用見出し', line: 'L12', level: '2', active: null },
        { text: '詳細セクション', line: 'L15', level: '3', active: null },
        { text: '第二章', line: 'L18', level: '1', active: null },
      ]);

      // Confirm <tt-codemirror-editor> was NOT remounted when outline opened
      const mountTokenAfterOpen = await page.evaluate(
        () => document.getElementById('tt-cm-editor')?.__ttM47MountToken || null
      );
      expect(mountTokenAfterOpen).toBe('stable-cm-host');

      // 3. Cursor tracking updates active outline item dynamically
      await moveCursorToLine(page, 13);
      await expect(outlinePanel.locator('.tt-outline-item-active')).toContainText('引用見出し');
      await expect(outlinePanel.locator('.tt-outline-item-active')).toHaveAttribute('aria-current', 'location');

      await moveCursorToLine(page, 19);
      await expect(outlinePanel.locator('.tt-outline-item-active')).toContainText('第二章');

      // 4. Toggle Outline via keyboard shortcut (Ctrl+Alt+O), verify Undo history & DOM mount token
      //    remain intact across open/close, and verify Shortcuts Help modal lists it
      await page.locator('.cm-content').click();
      await page.evaluate(() => {
        const view = globalThis.__tamatsuzura?.editor?.view;
        if (!view) throw new Error('CodeMirror view not mounted');
        const end = view.state.doc.length;
        view.dispatch({ changes: { from: end, to: end, insert: '\nUndo確認行' } });
      });
      await expect(page.locator('.cm-content')).toContainText('Undo確認行');

      await page.keyboard.press('Control+Alt+KeyO');
      await expect(outlinePanel).toHaveCount(0);
      const mountTokenAfterClose = await page.evaluate(
        () => document.getElementById('tt-cm-editor')?.__ttM47MountToken || null
      );
      expect(mountTokenAfterClose).toBe('stable-cm-host');

      await page.keyboard.press('Control+Alt+KeyO');
      await expect(outlinePanel).toBeVisible();

      // Actual Undo works across outline close/reopen without losing CodeMirror history
      await page.locator('.cm-content').click();
      await page.keyboard.press('Control+KeyZ');
      await expect(page.locator('.cm-content')).not.toContainText('Undo確認行');

      await page.keyboard.press('Control+Slash');
      const shortcutsModal = page.locator('.tt-shortcuts-modal');
      await expect(shortcutsModal).toBeVisible();
      await expect(shortcutsModal).toContainText('アウトラインパネルの開閉');
      await expect(shortcutsModal).toContainText('Ctrl+Alt+O');
      await page.keyboard.press('Escape');
      await expect(shortcutsModal).toHaveCount(0);

      // 5. Code Folding: heading fold, standalone fenced code block fold, placeholder unfold + focus preservation,
      //    Fold All, and jumping to a folded child heading via Outline unfolds enclosing fold automatically
      await expect(page.locator('.cm-foldGutter .tt-fold-marker-open').first()).toBeVisible();
      await page.locator('.cm-foldGutter .tt-fold-marker-open').first().click();
      const foldPlaceholder = page.locator('.cm-foldPlaceholder.tt-fold-placeholder').first();
      await expect(foldPlaceholder).toBeVisible();

      // Clicking placeholder unfolds and keeps CodeMirror focused
      await foldPlaceholder.click();
      await expect(page.locator('.cm-foldPlaceholder.tt-fold-placeholder')).toHaveCount(0);
      await expect(page.locator('.cm-content')).toBeFocused();

      // Standalone fenced code block folding (2nd open marker = line 4 ```markdown):
      // hides '# コード内見出しは無視' while keeping surrounding headings visible, then unfolds cleanly
      await page.locator('.cm-foldGutter .tt-fold-marker-open').nth(1).click();
      await expect(page.locator('.cm-foldPlaceholder.tt-fold-placeholder')).toHaveCount(1);
      await expect(page.locator('.cm-content')).not.toContainText('# コード内見出しは無視');
      await expect(page.locator('.cm-content')).toContainText('# 第一章');
      await expect(page.locator('.cm-content')).toContainText('## 引用見出し');
      await page.locator('.cm-foldPlaceholder.tt-fold-placeholder').first().click();
      await expect(page.locator('.cm-foldPlaceholder.tt-fold-placeholder')).toHaveCount(0);
      await expect(page.locator('.cm-content')).toContainText('# コード内見出しは無視');

      // Fold All folds headings/fences; clicking nested heading '詳細セクション' in Outline unfolds it and jumps
      await clickToolbarAction(page, '全折畳');
      await expect
        .poll(() => page.locator('.cm-foldPlaceholder.tt-fold-placeholder').count())
        .toBeGreaterThan(0);

      await outlinePanel.getByRole('button', { name: /詳細セクション/ }).click();
      await expect(outlinePanel.locator('.tt-outline-item-active')).toContainText('詳細セクション');
      await expect(page.locator('.cm-content')).toContainText('### 詳細セクション');
      const cursorLineAfterJump = await page.evaluate(() => {
        const view = globalThis.__tamatsuzura?.editor?.view;
        return view ? view.state.doc.lineAt(view.state.selection.main.head).number : -1;
      });
      expect(cursorLineAfterJump).toBe(15);

      // Unfold All removes every fold placeholder
      await clickToolbarAction(page, '全展開');
      await expect(page.locator('.cm-foldPlaceholder.tt-fold-placeholder')).toHaveCount(0);

      // 6. Invisible Whitespace toggle: OFF -> ON -> fold boundary check -> save & reload persistence -> OFF
      await expect(page.locator('.tt-inv-fullwidth-space')).toHaveCount(0);
      await expect(page.locator('.tt-inv-tab')).toHaveCount(0);
      await expect(page.locator('.tt-inv-trailing')).toHaveCount(0);
      await expect(page.locator('.tt-inv-newline')).toHaveCount(0);

      await setDisplayOption(page, '不可視文字', '表示');
      await expect
        .poll(() => page.evaluate(() => document.documentElement.dataset.showInvisibles))
        .toBe('true');
      await expect(page.locator('.tt-inv-fullwidth-space').first()).toBeVisible();
      await expect(page.locator('.tt-inv-space').first()).toBeVisible();
      await expect(page.locator('.tt-inv-tab').first()).toBeVisible();
      await expect(page.locator('.tt-inv-trailing').first()).toBeVisible();
      await expect(page.locator('.tt-inv-newline').first()).toBeVisible();

      // Fold line 1 while showInvisibles=ON and verify no stray '↵' immediately precedes '[…]'
      await moveCursorToLine(page, 1);
      await page.locator('.cm-foldGutter .tt-fold-marker-open').first().click();
      await expect(page.locator('.cm-foldPlaceholder.tt-fold-placeholder').first()).toBeVisible();
      const strayNewlineBeforePlaceholder = await page.evaluate(() => {
        const placeholder = document.querySelector('.cm-foldPlaceholder.tt-fold-placeholder');
        if (!placeholder) return null;
        const prev = placeholder.previousElementSibling;
        return Boolean(prev && prev.classList.contains('tt-inv-newline'));
      });
      expect(strayNewlineBeforePlaceholder).toBe(false);
      await clickToolbarAction(page, '全展開');

      // Save document and reload to verify showInvisibles persists across reload
      await page.locator('.tt-editor-toolbar').getByRole('button', { name: '保存' }).click();
      await expect(page.locator('.tt-state-saved')).toBeVisible({ timeout: 15_000 });

      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 20_000 });
      await expect
        .poll(() => page.evaluate(() => document.documentElement.dataset.showInvisibles))
        .toBe('true');
      await expect(page.locator('.tt-inv-fullwidth-space').first()).toBeVisible();

      // Disable invisible whitespace again and confirm decorations disappear
      await setDisplayOption(page, '不可視文字', '非表示');
      await expect
        .poll(() => page.evaluate(() => document.documentElement.dataset.showInvisibles || ''))
        .toBe('false');
      await expect(page.locator('.tt-inv-fullwidth-space')).toHaveCount(0);
      await expect(page.locator('.tt-inv-newline')).toHaveCount(0);

      // 7. Split / Preview Outline Jump with >250 blocks:
      //    Early heading preserves 250-block cap; late heading expands preview without mutating URL hash.
      const largeParagraphs = Array.from({ length: 260 }, (_, idx) => `長文テスト段落 ${idx + 1}`);
      const largeMd = [
        '# 冒頭見出し',
        '',
        '> # 重複引用',
        '',
        '## 重複引用',
        '',
        ...largeParagraphs.flatMap((p) => [p, '']),
        '## 末尾ターゲット',
        '末尾の到達確認テキスト',
      ].join('\n');

      await setEditorBodyAndCursor(page, largeMd, 0);
      await page.locator('.tt-mode-switch').getByRole('tab', { name: 'プレビュー' }).click();
      await expect(page.locator('.tt-workspace-preview')).toBeVisible();
      await expect(page.locator('[data-preview-expand-all="true"]')).toBeVisible();

      await clickToolbarAction(page, 'アウトライン');
      await expect(page.locator('.tt-outline-panel')).toBeVisible();

      // Clicking early heading '# 冒頭見出し' keeps the 250-block cap active
      await page.locator('.tt-outline-panel').getByRole('button', { name: /冒頭見出し/ }).click();
      await expect(page.locator('[data-preview-expand-all="true"]')).toBeVisible();

      // Clicking duplicate heading '## 重複引用' in Outline matches preview DOM id='tt-md-h-重複引用-1'
      // and keeps the 250-block cap intact (proving extractOutlineHeadings & hasHeadingAnchorInBlocks slug parity)
      await page.locator('.tt-outline-panel').getByRole('button', { name: /重複引用/ }).click();
      await expect(page.locator('[data-preview-expand-all="true"]')).toBeVisible();
      await expect(page.locator('.tt-preview-pane #tt-md-h-重複引用-1')).toBeInViewport();

      // Clicking truncated late heading '## 末尾ターゲット' expands preview, actually scrolls it into view, and does NOT mutate hash
      const hashBeforeJump = await page.evaluate(() => window.location.hash);
      await page.locator('.tt-outline-panel').getByRole('button', { name: /末尾ターゲット/ }).click();
      await expect(page.locator('[data-preview-expand-all="true"]')).toHaveCount(0, { timeout: 10_000 });
      await expect(page.locator('.tt-preview-pane #tt-md-h-末尾ターゲット')).toBeInViewport({ timeout: 10_000 });
      await expect
        .poll(() => page.evaluate(() => document.querySelector('.tt-preview-pane')?.scrollTop ?? 0))
        .toBeGreaterThan(0);
      const hashAfterJump = await page.evaluate(() => window.location.hash);
      expect(hashAfterJump).toBe(hashBeforeJump);

      // Return to Edit mode and restore concise Markdown doc for PlainText & mobile checks
      await page.locator('.tt-mode-switch').getByRole('tab', { name: '編集' }).click();
      await expect(page.locator('.tt-workspace-edit')).toBeVisible();
      await setEditorBodyAndCursor(page, sampleMd, 0);

      // 8. PlainText format hides Outline & Folding controls/gutter while preserving invisible whitespace toggle
      await clickToolbarAction(page, '整理');
      await page.locator('#tt-meta-format-select').selectOption('plain_text');
      await expect(page.locator('.tt-outline-panel')).toHaveCount(0);
      await expect(page.locator('.tt-outline-toggle-btn')).toHaveCount(0);
      await expect(page.locator('.tt-fold-all-btn')).toHaveCount(0);
      await expect(page.locator('.cm-foldGutter')).toHaveCount(0);

      await setDisplayOption(page, '不可視文字', '表示');
      await expect(page.locator('.tt-inv-fullwidth-space').first()).toBeVisible();
      await setDisplayOption(page, '不可視文字', '非表示');

      // Switch back to Markdown (document matches last saved state cleanly -> already saved)
      await page.locator('#tt-meta-format-select').selectOption('markdown');
      await clickToolbarAction(page, '整理');
      await expect(page.locator('.tt-state-saved')).toBeVisible({ timeout: 15_000 });

      // 9. Mobile narrow (360x640 & 320x568, hasTouch: true) compact, standard 44px, and M28 bottom toolbar checks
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
        await loginOrRegisterShared(mobilePage, api, 'm47');
        await mobilePage.locator(`.tt-doc-select-btn[href$="/documents/${docId}"]`).click();
        await mobilePage.locator('.cm-content').waitFor({ state: 'visible', timeout: 20_000 });

        await clickToolbarAction(mobilePage, 'アウトライン');
        await expect(mobilePage.locator('.tt-outline-panel')).toBeVisible();

        for (const vp of [
          { width: 360, height: 640 },
          { width: 320, height: 568 },
        ]) {
          await mobilePage.setViewportSize(vp);
          await mobilePage.waitForTimeout(220);

          const compactMetrics = await mobilePage.evaluate(() => {
            const panel = document.querySelector('.tt-outline-panel');
            const item = panel ? panel.querySelector('.tt-outline-item') : null;
            const closeBtn = panel ? panel.querySelector('.tt-outline-close-btn') : null;
            return {
              docOverflow: document.documentElement.scrollWidth - window.innerWidth,
              panelOverflow: panel ? panel.scrollWidth - panel.clientWidth : 999,
              panelHeight: panel ? panel.getBoundingClientRect().height : 999,
              itemH: item ? item.getBoundingClientRect().height : 0,
              closeH: closeBtn ? closeBtn.getBoundingClientRect().height : 999,
            };
          });
          expect(compactMetrics.docOverflow).toBeLessThanOrEqual(2);
          expect(compactMetrics.panelOverflow).toBeLessThanOrEqual(2);
          expect(compactMetrics.panelHeight).toBeLessThanOrEqual(210);
          expect(compactMetrics.itemH).toBeGreaterThan(0);
          expect(compactMetrics.itemH).toBeLessThan(38);
          expect(compactMetrics.closeH).toBeLessThan(38);
        }

        // Tap an outline heading on mobile and verify active highlight updates
        await mobilePage.locator('.tt-outline-panel').getByRole('button', { name: /第二章/ }).click();
        await expect(mobilePage.locator('.tt-outline-panel .tt-outline-item-active')).toContainText('第二章');

        // Standard density restores >= 44px touch targets for outline items and close button
        await mobilePage.setViewportSize({ width: 360, height: 640 });
        await setDisplayOption(mobilePage, 'レイアウト', '標準');
        const stdMetrics = await mobilePage.evaluate(() => {
          const item = document.querySelector('.tt-outline-panel .tt-outline-item');
          const closeBtn = document.querySelector('.tt-outline-panel .tt-outline-close-btn');
          return {
            itemH: item ? item.getBoundingClientRect().height : 0,
            closeH: closeBtn ? closeBtn.getBoundingClientRect().height : 0,
          };
        });
        expect(stdMetrics.itemH).toBeGreaterThanOrEqual(44);
        expect(stdMetrics.closeH).toBeGreaterThanOrEqual(44);

        // M28 Bottom Toolbar compatibility with open Outline panel at 360x640
        await setDisplayOption(mobilePage, 'レイアウト', '自動');
        await setDisplayOption(mobilePage, '操作バー', '下部（右手）');
        await expect(mobilePage.locator('.tt-editor-bottom-dock')).toBeVisible();
        const bottomMetrics = await mobilePage.evaluate(() => {
          const panel = document.querySelector('.tt-outline-panel');
          const dock = document.querySelector('.tt-editor-bottom-dock');
          const panelRect = panel ? panel.getBoundingClientRect() : null;
          const dockRect = dock ? dock.getBoundingClientRect() : null;
          return {
            docOverflow: document.documentElement.scrollWidth - window.innerWidth,
            overlap: Boolean(panelRect && dockRect && panelRect.bottom > dockRect.top + 1),
          };
        });
        expect(bottomMetrics.docOverflow).toBeLessThanOrEqual(2);
        expect(bottomMetrics.overlap).toBe(false);

        // Close outline via close button and restore top toolbar
        await mobilePage.locator('.tt-outline-panel .tt-outline-close-btn').click();
        await expect(mobilePage.locator('.tt-outline-panel')).toHaveCount(0);
        await setDisplayOption(mobilePage, '操作バー', '上部（標準）');

        expect(
          mobileErrors.consoleErrors,
          `Mobile console errors: ${mobileErrors.consoleErrors.join('; ')}`
        ).toEqual([]);
        expect(
          mobileErrors.pageErrors,
          `Mobile page errors: ${mobileErrors.pageErrors.join('; ')}`
        ).toEqual([]);
      } finally {
        await mobileCtx.close();
      }

      expect(errors.consoleErrors, `Console errors: ${errors.consoleErrors.join('; ')}`).toEqual([]);
      expect(errors.pageErrors, `Page errors: ${errors.pageErrors.join('; ')}`).toEqual([]);
    } finally {
      if (auth?.creds) {
        await api.login(auth.creds.username, auth.creds.password).catch(() => {});
        for (const id of createdDocIds) {
          await api.softDeleteDocument(id).catch(() => {});
          await api.permanentDeleteDocument(id).catch(() => {});
        }
      }
      await desktopCtx.close();
    }
  });
});
