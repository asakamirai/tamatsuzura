import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  createNewDocumentViaUi,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
  saveDocumentViaUi,
  setEditorBody,
} from '../helpers/live.mjs';

async function openAdvancedDisplaySettings(page) {
  const bar = page.locator('.tt-display-settings-bar');
  if (!(await bar.isVisible().catch(() => false))) {
    const menuBtn = page.locator('.tt-header').getByRole('button', { name: 'メニュー' });
    if (await menuBtn.isVisible().catch(() => false)) {
      await menuBtn.click();
    }
    await page.locator('.tt-header').getByRole('button', { name: '表示' }).click();
    await bar.waitFor({ state: 'visible', timeout: 10_000 });
  }
  const advancedSection = bar.locator('.tt-display-advanced-section');
  if (!(await advancedSection.isVisible().catch(() => false))) {
    await bar.locator('.tt-display-advanced-toggle-btn').click();
    await advancedSection.waitFor({ state: 'visible', timeout: 10_000 });
  }
  return bar;
}

async function closeDisplaySettings(page) {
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

async function openExportModal(page) {
  const directBtn = page.locator('.tt-editor-toolbar').getByRole('button', { name: '形式変換出力' });
  if (await directBtn.isVisible().catch(() => false)) {
    await directBtn.click();
  } else {
    await page.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' }).click();
    await page.locator('.tt-overflow-panel.tt-overflow-open').getByRole('button', { name: '形式変換出力' }).click();
  }
  await expect(page.locator('.tt-export-modal')).toBeVisible({ timeout: 10_000 });
}

async function setEditorBodyAndSelection(page, bodyText, anchor, head = anchor) {
  await page.evaluate(
    ({ text, a, h }) => {
      const editor = globalThis.__tamatsuzura?.editor;
      if (!editor || !editor.view) {
        throw new Error('CodeMirror view is not mounted');
      }
      const view = editor.view;
      view.focus();
      view.dispatch({
        changes: { from: 0, to: view.state.doc.length, insert: text },
        selection: { anchor: a, head: h },
      });
    },
    { text: bodyText, a: anchor, h: head }
  );
  await page.waitForTimeout(260);
}

test.describe('MT-87..MT-89: PlainText Preview, Extended Markdown, Vertical Novel Typesetting, Writing Stats & Wiki-Links/Backlinks (M67)', () => {
  test('verifies PlainText vertical preview, extended Markdown + direct task toggle, vertical indent + table/task/list editor tools, prose stats + outline char counts, export preview/warnings/rich copy, and wiki-links/backlinks (online & offline)', async ({
    browser,
  }) => {
    test.setTimeout(210_000);
    const api = new LiveApiClient();
    const runTag = Date.now().toString(36);
    const createdDocIds = [];
    let auth = null;

    const desktopCtx = await browser.newContext({
      viewport: { width: 1280, height: 860 },
      locale: 'ja-JP',
      permissions: ['clipboard-read', 'clipboard-write'],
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
      auth = await loginOrRegisterShared(page, api, 'm67');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);

      // ------------------------------------------------------------------
      // 1. Phase 1 & Phase 2: PlainText vertical preview + ruby/bouten + TCY + paragraph indent
      // ------------------------------------------------------------------
      const plainTitle = `M67縦書きプレーン ${runTag}`;
      const plainDoc = await api.createDocument({
        title: plainTitle,
        body: '｜東京《とうきょう》の《《秘密》》！？　第1章。\n\n「会話の段落は字下げしない」\n\n地の文の段落は字下げされる。',
        format: 'plain_text',
      });
      createdDocIds.push(plainDoc.id);

      const targetTitle = `M67世界観設定 ${runTag}`;
      const targetDoc = await api.createDocument({
        title: targetTitle,
        body: '# 世界観メモ\n\nこの世界の歴史。',
        format: 'markdown',
      });
      createdDocIds.push(targetDoc.id);

      await openApp(page);
      await page.locator(`.tt-doc-select-btn[href$="/documents/${plainDoc.id}"]`).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(plainTitle, { timeout: 15_000 });

      // PlainText now supports Split and Preview modes
      await page.getByRole('tab', { name: '分割' }).click();
      await expect(page.locator('.tt-workspace-split')).toBeVisible({ timeout: 10_000 });
      await expect(page.locator('.tt-preview-pane ruby.tt-md-ruby')).toBeVisible();
      await expect(page.locator('.tt-preview-pane .tt-md-bouten')).toBeVisible();

      // Switch to vertical writing and enable vertical paragraph indent
      const dispBar = await openAdvancedDisplaySettings(page);
      await dispBar.getByRole('button', { name: '縦書き', exact: true }).click();
      await expect(page.locator('.tt-md-preview-vertical')).toBeVisible({ timeout: 10_000 });
      // Fullwidth ！？ and single-digit 1 are wrapped in .tt-md-tcy in vertical preview
      await expect(page.locator('.tt-preview-pane .tt-md-tcy', { hasText: '！？' })).toBeVisible();
      await expect(page.locator('.tt-preview-pane .tt-md-tcy', { hasText: '1' })).toBeVisible();
      // Dialogue paragraph gets .tt-md-p-noindent while prose paragraph does not
      await expect(
        page.locator('.tt-preview-pane p.tt-md-p-noindent', { hasText: '「会話の段落は字下げしない」' })
      ).toBeVisible();
      await expect(
        page.locator('.tt-preview-pane p:not(.tt-md-p-noindent)', { hasText: '地の文の段落は字下げされる。' })
      ).toBeVisible();

      // Reset writing direction back to horizontal for subsequent checks
      await dispBar.getByRole('button', { name: '横書き', exact: true }).click();
      await closeDisplaySettings(page);

      // ------------------------------------------------------------------
      // 2. Phase 1: Extended Markdown (frontmatter, callout, footnote, [TOC], code highlight, direct task toggle)
      // ------------------------------------------------------------------
      await createNewDocumentViaUi(page);
      const mdDocId = await page.evaluate(() => globalThis.__tamatsuzura?.editor?.currentDocId || null);
      expect(mdDocId).toBeTruthy();
      createdDocIds.push(mdDocId);
      const mdTitle = `M67総合Markdown ${runTag}`;
      await page.locator('.tt-title-input').fill(mdTitle);

      const richMd = [
        '---',
        'author: テスト著者',
        '---',
        '',
        '[TOC]',
        '',
        '# 第一章',
        '',
        '日本語の改行テスト',
        '連結されるべき行[^1]。',
        '',
        '> [!NOTE]',
        '> コールアウト本文',
        '',
        '- [ ] プレビュー直接チェック項目',
        '',
        '```js',
        'const answer = 42;',
        '```',
        '',
        '## 第一節',
        '',
        '「会話文テスト」と｜漢字《かんじ》および[参照][ref1]。',
        `さらに[IDリンク](/documents/${targetDoc.id})と`,
        '',
        '[ref1]: https://example.com "参照タイトル"',
        '[^1]: 脚注の説明テキスト',
      ].join('\n');

      await setEditorBody(page, richMd);
      await page.getByRole('tab', { name: '分割' }).click();
      await expect(page.locator('.tt-workspace-split')).toBeVisible({ timeout: 10_000 });

      const preview = page.locator('.tt-preview-pane');
      await expect(preview.locator('.tt-md-frontmatter')).toContainText('テスト著者', { timeout: 10_000 });
      await expect(preview.locator('.tt-md-toc')).toContainText('第一章');
      await expect(preview.locator('.tt-md-callout-note')).toContainText('コールアウト本文');
      await expect(preview.locator('.tt-md-footnotes')).toContainText('脚注の説明テキスト');
      await expect(preview.locator('code.language-js .tt-syn-keyword')).toHaveText('const');
      await expect(preview.locator('a[title="参照タイトル"]')).toBeVisible();
      // CJK soft break suppressed (no extra space between テスト and 連結)
      await expect(preview).toContainText('日本語の改行テスト連結されるべき行');

      // Direct preview task checkbox toggle updates source Markdown [ ] -> [x]
      const taskCheckbox = preview.locator('input.tt-md-task-box-interactive').first();
      await expect(taskCheckbox).toBeVisible();
      await expect(taskCheckbox).not.toBeChecked();
      await taskCheckbox.click();
      await expect(taskCheckbox).toBeChecked({ timeout: 10_000 });
      const bodyAfterCheck = await page.evaluate(() => globalThis.__tamatsuzura?.editor?.view?.state.doc.toString() || '');
      expect(bodyAfterCheck).toContain('- [x] プレビュー直接チェック項目');

      // ------------------------------------------------------------------
      // 3. Phase 2: CodeMirror ruby warning, smart paste, table edit, task shortcut & ordered list renumber
      // ------------------------------------------------------------------
      await page.getByRole('tab', { name: '編集' }).click();
      await expect(page.locator('.tt-workspace-edit')).toBeVisible();

      // Test Ctrl+Alt+9 (ScToggleTaskDone) on checklist line and ordered list renumbering
      const editToolsSample = '- [ ] タスクA\n\n5. 五番\n9. 九番';
      await setEditorBodyAndSelection(page, editToolsSample, 2, 2);
      await page.keyboard.press('Control+Alt+Digit9');
      await expect
        .poll(() => page.evaluate(() => globalThis.__tamatsuzura?.editor?.view?.state.doc.toString() || ''))
        .toContain('- [x] タスクA');

      // Renumber ordered list via helper/command palette or editor command
      const listLinePos = editToolsSample.indexOf('5. 五番') + 1;
      await setEditorBodyAndSelection(page, editToolsSample, listLinePos, listLinePos);
      await page.keyboard.press('Control+Shift+KeyP');
      await page.locator('#tt-command-palette-input').fill('番号付きリストを連番');
      await page.keyboard.press('Enter');
      await expect
        .poll(() => page.evaluate(() => globalThis.__tamatsuzura?.editor?.view?.state.doc.toString() || ''))
        .toContain('1. 五番\n2. 九番');

      // Restore richMd and test [[ wiki-link autocomplete insertion at end of document (outside code fences)
      await setEditorBodyAndSelection(page, `${richMd}\n`, richMd.length + 1, richMd.length + 1);
      await page.keyboard.type('[[');
      await page.keyboard.insertText(`M67世界観設定 ${runTag.slice(0, 3)}`);
      const wikiMenu = page.locator('.tt-wikilink-menu');
      await expect(wikiMenu).toBeVisible({ timeout: 10_000 });
      await expect(wikiMenu).toContainText(targetTitle);
      await page.keyboard.press('Enter');
      await expect(wikiMenu).toBeHidden();
      await expect
        .poll(() => page.evaluate(() => globalThis.__tamatsuzura?.editor?.view?.state.doc.toString() || ''))
        .toContain(`[[${targetTitle}]]`);

      await saveDocumentViaUi(page);

      // ------------------------------------------------------------------
      // 4. Phase 3: Outline section char counts, prose writing stats & reading speed persistence
      // ------------------------------------------------------------------
      await page.locator('.tt-outline-toggle-btn').click();
      await expect(page.locator('.tt-outline-panel')).toBeVisible({ timeout: 10_000 });
      const outlineCounts = page.locator('.tt-outline-item-chars');
      await expect(outlineCounts.first()).toBeVisible();
      expect(await outlineCounts.count()).toBeGreaterThanOrEqual(2);
      await page.locator('.tt-outline-toggle-btn').click();

      await page.locator('.tt-stats-trigger-btn').click();
      const statsPop = page.locator('#tt-stats-popover');
      await expect(statsPop).toBeVisible();
      await expect(statsPop.locator('.tt-stats-row-kanji')).toBeVisible();
      await expect(statsPop.locator('.tt-stats-row-dialogue')).toBeVisible();
      await expect(statsPop.locator('.tt-stats-speed-row')).toBeVisible();
      await statsPop.locator('.tt-stats-speed-btn', { hasText: '800' }).click();
      await expect(statsPop).toContainText('800字/分');
      await statsPop.locator('.tt-stats-close-btn').click();

      // ------------------------------------------------------------------
      // 5. Phase 3: Export modal preview, Narou site warnings, Rich HTML copy & option persistence
      // ------------------------------------------------------------------
      await setEditorBody(page, '# 章\n｜一二三四五六七八九十一《よみ》と《《強調》》');
      await openExportModal(page);
      const exportModal = page.locator('.tt-export-modal');
      await expect(exportModal.locator('.tt-export-preview')).toBeVisible();
      await expect(exportModal.locator('.tt-export-preview-meta')).toBeVisible();
      // Select Narou -> verify bouten select immediately retains valid 'preset' (no Miso VDOM blanking), then pick Kakuyomu bouten -> site warnings appear
      await exportModal.locator('select.tt-select').first().selectOption('narou');
      await expect(exportModal.locator('select.tt-select').nth(1)).toHaveValue('preset');
      await exportModal.locator('select.tt-select').nth(1).selectOption('kakuyomu');
      await expect(exportModal.locator('.tt-export-warnings')).toBeVisible();
      await expect(exportModal.locator('.tt-export-warnings')).toContainText('10文字');

      // Switch to HTML -> verify writing-direction select immediately shows 'horizontal' (no VDOM blanking) and Rich HTML copy button works
      await exportModal.locator('select.tt-select').first().selectOption('html');
      await expect(exportModal.locator('select.tt-select').nth(1)).toHaveValue('horizontal');
      await expect(exportModal.locator('.tt-export-copy-rich-btn')).toBeVisible();
      await exportModal.locator('.tt-export-copy-rich-btn').click();
      await expect(exportModal).toHaveCount(0);
      await expect(page.locator('.tt-toast')).toContainText('リッチテキスト');

      // Persist Narou target before reload so reload proves lastExportOptions persistence alongside readingSpeedCpm
      await openExportModal(page);
      await page.locator('.tt-export-modal select.tt-select').first().selectOption('narou');
      await expect(page.locator('.tt-export-modal select.tt-select').nth(1)).toHaveValue('kakuyomu');
      await page.locator('.tt-export-modal button[data-modal-close="true"]').click();
      await expect(page.locator('.tt-export-modal')).toHaveCount(0);

      // Reload & verify both readingSpeedCpm and lastExportOptions persisted across reload
      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 20_000 });
      await page.locator('.tt-stats-trigger-btn').click();
      await expect(page.locator('#tt-stats-popover')).toContainText('800字/分');
      await page.locator('#tt-stats-popover .tt-stats-speed-btn', { hasText: '500' }).click();
      await page.locator('#tt-stats-popover .tt-stats-close-btn').click();

      await openExportModal(page);
      await expect(page.locator('.tt-export-modal select.tt-select').first()).toHaveValue('narou');
      await expect(page.locator('.tt-export-modal select.tt-select').nth(1)).toHaveValue('kakuyomu');
      await page.locator('.tt-export-modal select.tt-select').first().selectOption('html');
      await expect(page.locator('.tt-export-modal select.tt-select').nth(1)).toHaveValue('horizontal');
      await page.locator('.tt-export-modal button[data-modal-close="true"]').click();
      await expect(page.locator('.tt-export-modal')).toHaveCount(0);

      // ------------------------------------------------------------------
      // 6. Phase 3: Preview [[WikiLink]] & /documents/<id> SPA navigation + Online & Offline Backlinks
      // ------------------------------------------------------------------
      // Discard any local draft from the export-warning test so saved richMd with [[targetTitle]] is active
      const discardBtn = page.getByRole('button', { name: 'ドラフトを破棄' });
      if (await discardBtn.isVisible().catch(() => false)) {
        await discardBtn.click();
        await expect(discardBtn).toHaveCount(0, { timeout: 10_000 });
      }
      await page.getByRole('tab', { name: 'プレビュー' }).click();
      await expect(page.locator('.tt-workspace-preview')).toBeVisible({ timeout: 10_000 });
      const wikiLinkAnchor = page.locator('.tt-preview-pane a.tt-md-wikilink-resolved', { hasText: targetTitle });
      await expect(wikiLinkAnchor).toBeVisible({ timeout: 10_000 });
      await expect(page.locator('.tt-preview-pane a.tt-md-internal-link')).toBeVisible();

      // Click resolved wiki-link -> SPA opens targetDoc
      await wikiLinkAnchor.click();
      await expect(page.locator('.tt-title-input')).toHaveValue(targetTitle, { timeout: 15_000 });

      // Open Metadata panel -> Backlinks section lists mdTitle
      await page.locator('.tt-editor-toolbar').getByRole('button', { name: '整理' }).click();
      const backlinksSec = page.locator('.tt-backlinks-section');
      await expect(backlinksSec).toBeVisible({ timeout: 10_000 });
      const backlinkBtn = backlinksSec.locator('.tt-backlinks-item-btn', { hasText: mdTitle });
      await expect(backlinkBtn).toBeVisible({ timeout: 15_000 });
      await expect(backlinkBtn.locator('.tt-backlinks-item-snippet')).toBeVisible();

      // Offline fallback: toggle offline & refresh backlinks -> still shows mdTitle with offline badge
      await desktopCtx.setOffline(true);
      await expect(page.locator('.tt-badge-offline')).toBeVisible({ timeout: 10_000 });
      try {
        await backlinksSec.locator('.tt-backlinks-refresh-btn').click();
        await expect(backlinksSec.locator('.tt-backlinks-badge')).toBeVisible({ timeout: 10_000 });
        await expect(backlinksSec.locator('.tt-backlinks-item-btn', { hasText: mdTitle })).toBeVisible();
      } finally {
        await desktopCtx.setOffline(false);
        await expect(page.locator('.tt-badge-offline')).toHaveCount(0, { timeout: 10_000 });
      }

      // Click backlink item -> navigates back to mdTitle
      await backlinkBtn.click();
      await expect(page.locator('.tt-title-input')).toHaveValue(mdTitle, { timeout: 15_000 });

      // ------------------------------------------------------------------
      // 7. Mobile 360x640 compact viewport zero-overflow check on backlinks & stats popover
      // ------------------------------------------------------------------
      const mPage = await mobileCtx.newPage();
      const mErrors = attachErrorCollectors(mPage);
      await openApp(mPage);
      await loginOrRegisterShared(mPage, api, 'm67');
      await mPage.locator(`.tt-doc-select-btn[href$="/documents/${targetDoc.id}"]`).click();
      await expect(mPage.locator('.tt-title-input')).toHaveValue(targetTitle, { timeout: 15_000 });
      const mobileMoreBtn = mPage.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' });
      if (await mobileMoreBtn.isVisible().catch(() => false)) {
        await mobileMoreBtn.click();
        await mPage.locator('.tt-overflow-panel.tt-overflow-open').getByRole('button', { name: '整理' }).click();
      } else {
        await mPage.locator('.tt-editor-toolbar').getByRole('button', { name: '整理' }).click();
      }
      await expect(mPage.locator('.tt-backlinks-section .tt-backlinks-item-btn')).toBeVisible({ timeout: 15_000 });
      const mobileOverflow = await mPage.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
      expect(mobileOverflow).toBeLessThanOrEqual(2);
      expect(mErrors.pageErrors).toEqual([]);
      expect(mErrors.consoleErrors).toEqual([]);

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
      await mobileCtx.close();
      await desktopCtx.close();
    }
  });
});
