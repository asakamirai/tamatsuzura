import { readFile } from 'node:fs/promises';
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

test.describe('MT-63: Vertical Markdown Preview (writing-mode: vertical-rl) & Vertical Standalone HTML Export (M49)', () => {
  test('verifies vertical preview toggle, tate-chu-yoko, ruby/bouten, horizontal islands, wheel assist, Split scroll-sync policy & click-to-jump, dark/print CSS, standalone vertical HTML export, and mobile 360px/320px layouts', async ({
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
        acceptDownloads: true,
        extraHTTPHeaders: getExtraHeaders(),
        ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      });
      const page = await desktopCtx.newPage();
      const errors = attachErrorCollectors(page);

      try {
        await openApp(page);
        auth = await loginOrRegisterShared(page, api, 'm49');
        test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
        await api.login(auth.creds.username, auth.creds.password);
        origPrefs = await api.resetDisplayPreferencesToDefault();
        await openApp(page);

        // 1. Create a rich Japanese literary Markdown document with ruby, bouten, TCY targets/exclusions, code block, GFM table, blockquote, and long prose
        await createNewDocumentViaUi(page);
        const docId = await page.evaluate(() => globalThis.__tamatsuzura?.editor?.currentDocId || null);
        expect(docId).toBeTruthy();
        createdDocIds.push(docId);
        await page.locator('.tt-title-input').fill('M49 縦書きプレビュー＆縦書きHTML出力検証');

        const fillerParagraphs = [];
        for (let i = 1; i <= 18; i += 1) {
          fillerParagraphs.push(
            `第${String(i).padStart(2, '0')}段落。夜の｜銀河鉄道《ぎんがてつどう》は静かな星明かりの中を滑るように進み、車窓の向こうに淡い光の帯を描き続けていた。縦書きプレビューで横方向へ十分に溢れる本文量を確保するための日本語文芸サンプル文章です。`
          );
          fillerParagraphs.push('');
        }

        const sampleMd = [
          '# 第一章 銀河の12隻!?',
          '',
          '｜銀河《ぎんが》の12隻が《《決戦》》に臨む。｜番号《55》、西暦2026年、型番v34、距離56.7光年、警報!!!、残弾99発!!。インライン`42`は縦中横対象外。',
          '',
          '> 引用ブロック内の｜星屑《ほしくず》も縦書きと印刷コントラストを確認します。',
          '',
          '```js',
          'const fleetCode = 88;',
          '```',
          '',
          '| 番号 | 状態 |',
          '| --- | --- |',
          '| 77 | 確認!? |',
          '',
          ...fillerParagraphs,
          '## 第二節 終着駅の夜明け',
          '',
          'クリックジャンプ到達確認用の末尾段落です。',
        ].join('\n');

        await setEditorBodyAndCursor(page, sampleMd, 0);

        // 2. Switch to ModePreview and verify horizontal baseline first
        await page.locator('.tt-mode-switch').getByRole('tab', { name: 'プレビュー' }).click();
        await expect(page.locator('.tt-workspace-preview')).toBeVisible();
        await expect(page.locator('.tt-vertical-preview-btn')).toBeVisible();
        await expect(page.locator('.tt-vertical-preview-btn')).toHaveAttribute('aria-pressed', 'false');

        const horizBaseline = await page.evaluate(() => {
          const pane = document.querySelector('.tt-preview-pane');
          return {
            dataset: document.documentElement.dataset.previewWriting,
            writingMode: pane ? getComputedStyle(pane).writingMode : '',
            tcyCount: document.querySelectorAll('.tt-md-tcy').length,
          };
        });
        expect(horizBaseline.dataset).toBe('horizontal');
        expect(horizBaseline.writingMode).toBe('horizontal-tb');
        expect(horizBaseline.tcyCount).toBe(0);

        // 3. Toggle vertical preview via toolbar button and verify vertical-rl, TCY, ruby/bouten, and horizontal-tb islands
        await page.locator('.tt-vertical-preview-btn').click();
        await expect(page.locator('.tt-vertical-preview-btn')).toHaveAttribute('aria-pressed', 'true');
        await expect(page.locator('.tt-md-preview-vertical')).toBeVisible();

        const verticalMetrics = await page.evaluate(() => {
          const pane = document.querySelector('.tt-preview-pane');
          const preview = document.querySelector('.tt-md-preview-vertical');
          const tcyNodes = Array.from(document.querySelectorAll('.tt-md-tcy'));
          const codeBlock = document.querySelector('.tt-md-code-block');
          const tableWrap = document.querySelector('.tt-md-table-wrap');
          const inlineCode = document.querySelector('.tt-md-inline-code');
          const firstTcy = tcyNodes[0];
          return {
            dataset: document.documentElement.dataset.previewWriting,
            paneWritingMode: pane ? getComputedStyle(pane).writingMode : '',
            previewWritingMode: preview ? getComputedStyle(preview).writingMode : '',
            tcyTexts: tcyNodes.map((n) => (n.textContent || '').trim()),
            tcyCombine: firstTcy ? getComputedStyle(firstTcy).textCombineUpright : '',
            rubyCount: document.querySelectorAll('.tt-md-ruby').length,
            boutenCount: document.querySelectorAll('.tt-md-bouten').length,
            codeWritingMode: codeBlock ? getComputedStyle(codeBlock).writingMode : '',
            tableWritingMode: tableWrap ? getComputedStyle(tableWrap).writingMode : '',
            codeTcyCount: codeBlock ? codeBlock.querySelectorAll('.tt-md-tcy').length : -1,
            tableTcyCount: tableWrap ? tableWrap.querySelectorAll('.tt-md-tcy').length : -1,
            inlineCodeTcyCount: inlineCode ? inlineCode.querySelectorAll('.tt-md-tcy').length : -1,
            scrollWidth: pane ? pane.scrollWidth : 0,
            clientWidth: pane ? pane.clientWidth : 0,
            paneHeight: pane ? pane.getBoundingClientRect().height : 0,
            previewHeight: preview ? preview.getBoundingClientRect().height : 0,
          };
        });

        expect(verticalMetrics.dataset).toBe('vertical');
        expect(verticalMetrics.paneWritingMode).toBe('vertical-rl');
        expect(verticalMetrics.previewWritingMode).toBe('vertical-rl');
        expect(verticalMetrics.tcyTexts).toContain('12');
        expect(verticalMetrics.tcyTexts).toContain('!?');
        expect(verticalMetrics.tcyTexts).toContain('99');
        expect(verticalMetrics.tcyTexts).toContain('!!');
        expect(verticalMetrics.tcyTexts).not.toContain('20');
        expect(verticalMetrics.tcyTexts).not.toContain('26');
        expect(verticalMetrics.tcyTexts).not.toContain('34');
        expect(verticalMetrics.tcyTexts).not.toContain('55');
        expect(verticalMetrics.tcyTexts).not.toContain('56');
        expect(verticalMetrics.tcyTexts).not.toContain('42');
        expect(verticalMetrics.tcyTexts).not.toContain('77');
        expect(verticalMetrics.tcyTexts).not.toContain('88');
        expect(verticalMetrics.tcyTexts).not.toContain('!!!');
        expect(verticalMetrics.tcyCombine).toBe('all');
        expect(verticalMetrics.rubyCount).toBeGreaterThanOrEqual(3);
        expect(verticalMetrics.boutenCount).toBeGreaterThanOrEqual(1);
        expect(verticalMetrics.codeWritingMode).toBe('horizontal-tb');
        expect(verticalMetrics.tableWritingMode).toBe('horizontal-tb');
        expect(verticalMetrics.codeTcyCount).toBe(0);
        expect(verticalMetrics.tableTcyCount).toBe(0);
        expect(verticalMetrics.inlineCodeTcyCount).toBe(0);
        expect(verticalMetrics.scrollWidth).toBeGreaterThan(verticalMetrics.clientWidth + 100);

        // 4. Verify PC vertical mouse wheel translates cleanly into RTL horizontal scroll (scrollLeft decreases)
        const paneBox = await page.locator('.tt-preview-pane').boundingBox();
        expect(paneBox).toBeTruthy();
        const scrollBeforeWheel = await page.evaluate(() => document.querySelector('.tt-preview-pane')?.scrollLeft ?? 0);
        await page.mouse.move(paneBox.x + paneBox.width * 0.5, paneBox.y + paneBox.height * 0.5);
        await page.mouse.wheel(0, 220);
        await expect
          .poll(
            () => page.evaluate(() => document.querySelector('.tt-preview-pane')?.scrollLeft ?? 0),
            { timeout: 5_000 }
          )
          .toBeLessThan(scrollBeforeWheel - 50);

        // 5. Verify readable-width (本文幅: 読書幅) caps column height cleanly in vertical mode
        // Use height: 1280 so the preview pane exceeds 700px even with multi-row desktop toolbars
        await page.setViewportSize({ width: 1280, height: 1280 });
        await page.waitForTimeout(150);
        const fullVerticalHeight = await page.evaluate(
          () => document.querySelector('.tt-md-preview-vertical')?.getBoundingClientRect().height || 0
        );
        await setDisplayOption(page, '本文幅', '読書幅', { advanced: true, closeAfter: true });
        const readableVerticalHeight = await page.evaluate(
          () => document.querySelector('.tt-md-preview-vertical')?.getBoundingClientRect().height || 0
        );
        expect(fullVerticalHeight).toBeGreaterThan(700);
        expect(readableVerticalHeight).toBeLessThanOrEqual(650);
        expect(readableVerticalHeight).toBeLessThan(fullVerticalHeight - 40);
        await setDisplayOption(page, '本文幅', '全幅', { advanced: true, closeAfter: true });
        await page.setViewportSize({ width: 1280, height: 800 });

        // 6. Verify dark mode & @media print emulation while vertical writing is active
        await setDisplayOption(page, 'テーマ', 'ダーク', { closeAfter: true });
        const darkBg = await page.evaluate(() => {
          const pane = document.querySelector('.tt-preview-pane');
          return pane ? getComputedStyle(pane).backgroundColor : '';
        });
        expect(darkBg).not.toBe('rgb(255, 255, 255)');

        await page.emulateMedia({ media: 'print' });
        const printCheck = await page.evaluate(() => {
          const pane = document.querySelector('.tt-preview-pane');
          const preview = document.querySelector('.tt-md-preview-vertical');
          const header = document.querySelector('.tt-header');
          const toolbar = document.querySelector('.tt-editor-toolbar');
          return {
            writingMode: pane ? getComputedStyle(pane).writingMode : '',
            overflowX: pane ? getComputedStyle(pane).overflowX : '',
            paneBg: pane ? getComputedStyle(pane).backgroundColor : '',
            previewColor: preview ? getComputedStyle(preview).color : '',
            headerDisplay: header ? getComputedStyle(header).display : '',
            toolbarDisplay: toolbar ? getComputedStyle(toolbar).display : '',
          };
        });
        expect(printCheck.writingMode).toBe('vertical-rl');
        expect(printCheck.overflowX).toBe('visible');
        expect(printCheck.paneBg).toBe('rgb(255, 255, 255)');
        expect(printCheck.previewColor).toBe('rgb(0, 0, 0)');
        expect(printCheck.headerDisplay).toBe('none');
        expect(printCheck.toolbarDisplay).toBe('none');
        await page.emulateMedia({ media: 'screen' });
        await setDisplayOption(page, 'テーマ', '自動', { closeAfter: true });

        // Also exercise the Advanced Display Bar 'プレビュー組版' entry point (toggle horizontal -> vertical)
        await setDisplayOption(page, 'プレビュー組版', '横書き', { advanced: true });
        await expect(page.locator('.tt-vertical-preview-btn')).toHaveAttribute('aria-pressed', 'false');
        await setDisplayOption(page, 'プレビュー組版', '縦書き', { advanced: true, closeAfter: true });
        await expect(page.locator('.tt-vertical-preview-btn')).toHaveAttribute('aria-pressed', 'true');

        // 7. Save document & verify previewWritingDirection persists across reload
        await page.locator('.tt-editor-toolbar').getByRole('button', { name: '保存' }).click();
        await expect(page.locator('.tt-state-saved')).toBeVisible({ timeout: 15_000 });
        await expect
          .poll(
            () =>
              page.evaluate(() => {
                try {
                  return JSON.parse(localStorage.getItem('tamatsuzura_synced_display_prefs') || '{}').previewWritingDirection;
                } catch (_err) {
                  return null;
                }
              }),
            { timeout: 10_000 }
          )
          .toBe('vertical');

        await page.reload({ waitUntil: 'domcontentloaded' });
        await page.locator('.tt-workspace-preview').waitFor({ state: 'visible', timeout: 20_000 });
        expect(await page.evaluate(() => document.documentElement.dataset.previewWriting)).toBe('vertical');

        // 8. M48 Split integration policy: scroll-sync auto-paused/disabled in vertical ModeSplit, click-to-jump STILL works
        await page.locator('.tt-mode-switch').getByRole('tab', { name: '分割' }).click();
        await expect(page.locator('.tt-workspace-split')).toBeVisible();
        await expect(page.locator('.tt-vertical-preview-btn')).toHaveAttribute('aria-pressed', 'true');
        const scrollSyncBtn = page.locator('.tt-scroll-sync-btn');
        await expect(scrollSyncBtn).toBeDisabled();
        await expect(scrollSyncBtn).toHaveAttribute('aria-pressed', 'false');

        // Confirm preview click-to-jump still jumps CodeMirror to the exact data-source-line of ## 第二節
        const targetHeading = page.locator('.tt-md-preview-vertical h2', { hasText: '第二節' }).first();
        await targetHeading.scrollIntoViewIfNeeded();
        const targetSourceLine = Number(await targetHeading.getAttribute('data-source-line'));
        expect(targetSourceLine).toBeGreaterThan(20);
        await expect
          .poll(
            () =>
              page.evaluate(() => {
                const v = globalThis.__tamatsuzura?.editor?.view;
                return v ? v.state.doc.lineAt(v.state.selection.main.head).number : 0;
              }),
            { timeout: 5_000 }
          )
          .toBe(1);
        await targetHeading.click();
        await expect
          .poll(
            () =>
              page.evaluate(() => {
                const v = globalThis.__tamatsuzura?.editor?.view;
                return v ? v.state.doc.lineAt(v.state.selection.main.head).number : 0;
              }),
            { timeout: 10_000 }
          )
          .toBe(targetSourceLine);

        // Switching back to horizontal re-enables scroll-sync button and restores scrollSyncEnabled=true
        await page.locator('.tt-vertical-preview-btn').click();
        await expect(page.locator('.tt-vertical-preview-btn')).toHaveAttribute('aria-pressed', 'false');
        await expect(scrollSyncBtn).toBeEnabled();
        await expect(scrollSyncBtn).toHaveAttribute('aria-pressed', 'true');

        // 9. Vertical standalone HTML export: verify modal option, downloaded HTML contents, and rendered layout/print contrast
        await clickToolbarAction(page, '形式変換出力');
        await expect(page.locator('.tt-export-modal')).toBeVisible();
        await page.locator('.tt-export-modal select').first().selectOption('html');
        const writingSelect = page.locator('.tt-export-html-writing-select');
        await expect(writingSelect).toBeVisible();
        await writingSelect.selectOption('vertical');

        const downloadPromise = page.waitForEvent('download');
        await page.locator('.tt-export-modal').getByRole('button', { name: '変換してダウンロード' }).click();
        const download = await downloadPromise;
        expect(download.suggestedFilename()).toMatch(/\.html$/);
        const downloadedPath = await download.path();
        expect(downloadedPath).toBeTruthy();
        const exportedHtml = await readFile(downloadedPath, 'utf8');

        expect(exportedHtml).toContain('<!DOCTYPE html>');
        expect(exportedHtml).toContain('writing-mode: vertical-rl;');
        expect(exportedHtml).toContain('text-combine-upright: all;');
        expect(exportedHtml).toContain('<span class="tt-md-tcy">12</span>');
        expect(exportedHtml).toContain('<span class="tt-md-tcy">!?</span>');
        expect(exportedHtml).toContain('<ruby class="tt-md-ruby">銀河<rp>（</rp><rt>ぎんが</rt><rp>）</rp></ruby>');
        expect(exportedHtml).toContain('<span class="tt-md-bouten">決戦</span>');
        expect(exportedHtml).toContain('<div class="tt-md-table-wrap">');
        // M67 Phase 2: vertical standalone HTML includes print-only title header and static zero-interpolation wheel helper (no external scripts)
        expect(exportedHtml).toContain('class="tt-print-doc-title"');
        expect(exportedHtml).toContain('addEventListener("wheel"');
        expect(exportedHtml).not.toMatch(/<script[^>]*\ssrc=/i);

        // Render the exported standalone HTML in an isolated page to verify real browser CSS & dark-mode print contrast
        const exportPage = await desktopCtx.newPage();
        try {
          await exportPage.setContent(exportedHtml, { waitUntil: 'load' });
          const standaloneCheck = await exportPage.evaluate(() => {
            const html = document.documentElement;
            const tcy = document.querySelector('.tt-md-tcy');
            const tblWrap = document.querySelector('.tt-md-table-wrap');
            const pre = document.querySelector('pre');
            return {
              htmlWritingMode: getComputedStyle(html).writingMode,
              tcyCombine: tcy ? getComputedStyle(tcy).textCombineUpright : '',
              tableWrapWritingMode: tblWrap ? getComputedStyle(tblWrap).writingMode : '',
              preWritingMode: pre ? getComputedStyle(pre).writingMode : '',
            };
          });
          expect(standaloneCheck.htmlWritingMode).toBe('vertical-rl');
          expect(standaloneCheck.tcyCombine).toBe('all');
          expect(standaloneCheck.tableWrapWritingMode).toBe('horizontal-tb');
          expect(standaloneCheck.preWritingMode).toBe('horizontal-tb');

          // Dark OS + Print media: verify blockquote resets to dark readable ink on white paper
          await exportPage.emulateMedia({ media: 'print', colorScheme: 'dark' });
          const standalonePrint = await exportPage.evaluate(() => {
            const bq = document.querySelector('blockquote');
            return {
              bodyBg: getComputedStyle(document.body).backgroundColor,
              bodyColor: getComputedStyle(document.body).color,
              blockquoteColor: bq ? getComputedStyle(bq).color : '',
            };
          });
          expect(standalonePrint.bodyBg).toBe('rgb(255, 255, 255)');
          expect(standalonePrint.bodyColor).toBe('rgb(0, 0, 0)');
          expect(standalonePrint.blockquoteColor).toBe('rgb(31, 41, 55)');
        } finally {
          await exportPage.close();
        }

        expect(errors.consoleErrors).toEqual([]);
        expect(errors.pageErrors).toEqual([]);
      } finally {
        await desktopCtx.close();
      }

      // 10. Narrow mobile (360x640 & 320x568, hasTouch: true): vertical preview compact/standard layout & zero horizontal overflow
      if (auth?.creds) {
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
          await loginOrRegisterShared(mobilePage, api, 'm49');
          await mobilePage
            .locator('.tt-doc-select-btn', { hasText: 'M49 縦書きプレビュー＆縦書きHTML出力検証' })
            .first()
            .click();
          await mobilePage.locator('.cm-content').waitFor({ state: 'visible', timeout: 20_000 });

          // Switch to Preview mode and toggle vertical writing
          await mobilePage.locator('.tt-mode-switch').getByRole('tab', { name: 'プレビュー' }).click();
          await expect(mobilePage.locator('.tt-workspace-preview')).toBeVisible();
          const mobileVertBtn = mobilePage.locator('.tt-vertical-preview-btn');
          await expect(mobileVertBtn).toBeVisible();
          await mobileVertBtn.click();
          await expect(mobileVertBtn).toHaveAttribute('aria-pressed', 'true');

          for (const vp of [
            { width: 360, height: 640 },
            { width: 320, height: 568 },
          ]) {
            await mobilePage.setViewportSize(vp);
            await mobilePage.waitForTimeout(200);
            const mobileCheck = await mobilePage.evaluate(() => {
              const pane = document.querySelector('.tt-preview-pane');
              const btn = document.querySelector('.tt-vertical-preview-btn');
              const fullLbl = btn?.querySelector('.tt-label-full');
              const compactLbl = btn?.querySelector('.tt-label-compact');
              const tableWrap = document.querySelector('.tt-md-table-wrap');
              return {
                docOverflowX: document.documentElement.scrollWidth - document.documentElement.clientWidth,
                writingMode: pane ? getComputedStyle(pane).writingMode : '',
                paneHeight: pane ? pane.getBoundingClientRect().height : 0,
                paneWidth: pane ? pane.getBoundingClientRect().width : 0,
                paneScrollWidth: pane ? pane.scrollWidth : 0,
                paneClientWidth: pane ? pane.clientWidth : 0,
                fullHidden: fullLbl ? getComputedStyle(fullLbl).display === 'none' : false,
                compactText: compactLbl ? (compactLbl.textContent || '').trim() : '',
                tableWidth: tableWrap ? tableWrap.getBoundingClientRect().width : 0,
              };
            });
            expect(mobileCheck.docOverflowX).toBeLessThanOrEqual(2);
            expect(mobileCheck.writingMode).toBe('vertical-rl');
            expect(mobileCheck.paneHeight).toBeGreaterThanOrEqual(220);
            expect(mobileCheck.paneWidth).toBeLessThanOrEqual(vp.width);
            expect(mobileCheck.paneScrollWidth).toBeGreaterThan(mobileCheck.paneClientWidth);
            expect(mobileCheck.fullHidden).toBe(true);
            expect(mobileCheck.compactText).toBe('縦書');
            expect(mobileCheck.tableWidth).toBeLessThanOrEqual(vp.width);
          }

          // Open Display Settings bar on 320x568 while vertical preview is active: verify preview pane is NOT clipped by workspace
          await openDisplaySettingsOnViewport(mobilePage);
          const withBarOpen = await mobilePage.evaluate(() => {
            const ws = document.querySelector('.tt-workspace-preview');
            const pane = document.querySelector('.tt-preview-pane');
            return {
              wsHeight: ws ? ws.getBoundingClientRect().height : 0,
              paneHeight: pane ? pane.getBoundingClientRect().height : 0,
            };
          });
          expect(withBarOpen.wsHeight).toBeGreaterThanOrEqual(withBarOpen.paneHeight - 2);
          expect(withBarOpen.paneHeight).toBeGreaterThanOrEqual(220);

          // Standard density on 360x640 restores >= 44px touch target on .tt-vertical-preview-btn
          await mobilePage.setViewportSize({ width: 360, height: 640 });
          await setDisplayOption(mobilePage, 'レイアウト', '標準', { closeAfter: true });
          const stdBtnHeight = await mobilePage.evaluate(
            () => document.querySelector('.tt-vertical-preview-btn')?.getBoundingClientRect().height || 0
          );
          expect(stdBtnHeight).toBeGreaterThanOrEqual(44);

          // Reset to defaults cleanly
          await mobileVertBtn.click();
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
