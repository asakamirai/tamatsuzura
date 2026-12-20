import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  createNewDocumentViaUi,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
} from '../helpers/live.mjs';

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
  await page.waitForTimeout(260);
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

async function setLayoutDensity(page, label) {
  await openDisplaySettingsOnViewport(page);
  await page
    .locator('.tt-display-settings-bar')
    .getByLabel('レイアウト')
    .getByRole('button', { name: label, exact: true })
    .click();
  await page.waitForTimeout(200);
  await closeDisplaySettingsOnViewport(page);
}

async function openExportModalOnViewport(page) {
  const directBtn = page.locator('.tt-editor-toolbar').getByRole('button', { name: '形式変換出力' });
  if (await directBtn.isVisible().catch(() => false)) {
    await directBtn.click();
  } else {
    await page.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' }).click();
    await page.locator('.tt-overflow-panel.tt-overflow-open').getByRole('button', { name: '形式変換出力' }).click();
  }
  await expect(page.locator('.tt-export-modal')).toBeVisible({ timeout: 10_000 });
}

test.describe('MT-60: Writing Statistics Popover, Per-Doc Goals & Export Conversion Clipboard Copy (M46)', () => {
  test('verifies Unicode/selection/ruby-excluded stats, 400-char manuscript pages, goal persistence, Escape priority, export modal clipboard copy, and 360px/320px compact & 44px layouts', async ({
    browser,
  }) => {
    const api = new LiveApiClient();
    const desktopCtx = await browser.newContext({
      viewport: { width: 1280, height: 800 },
      locale: 'ja-JP',
      extraHTTPHeaders: getExtraHeaders(),
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      permissions: ['clipboard-read', 'clipboard-write'],
    });
    const page = await desktopCtx.newPage();
    const errors = attachErrorCollectors(page);
    const createdDocIds = [];
    let auth = null;

    try {
      await openApp(page);
      auth = await loginOrRegisterShared(page, api, 'm46');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);

      // 1. Create document with surrogate pairs (𠀋😀), ruby, bouten, and fullwidth space
      await createNewDocumentViaUi(page);
      const docId = await page.evaluate(() => globalThis.__tamatsuzura?.editor?.currentDocId || null);
      expect(docId).toBeTruthy();
      createdDocIds.push(docId);
      await page.locator('.tt-title-input').fill('M46 執筆統計＆コピー検証');

      const sampleBody = '｜東京《とうきょう》の《《秘密》》と{銀河|ぎんが}\u3000𠀋😀\n次行';
      // UTF-16 offsets of "𠀋😀" (4 UTF-16 code units = 2 Unicode code points)
      const surrogateStart = sampleBody.indexOf('𠀋');
      const surrogateEnd = surrogateStart + '𠀋😀'.length;
      expect(surrogateEnd - surrogateStart).toBe(4);

      await setEditorTextAndSelection(page, sampleBody, surrogateStart, surrogateEnd);

      const triggerBtn = page.locator('.tt-stats-trigger-btn');
      await expect(triggerBtn).toBeVisible();
      await expect(triggerBtn.locator('.tt-status-chars')).toHaveText('32文字');
      await expect(triggerBtn.locator('.tt-status-selection')).toHaveText('選択 2');
      await expect(triggerBtn).toHaveAttribute('aria-haspopup', 'dialog');
      await expect(triggerBtn).toHaveAttribute('aria-controls', 'tt-stats-popover');
      const triggerAria = await triggerBtn.getAttribute('aria-label');
      expect(triggerAria || '').toContain('32文字');
      expect(triggerAria || '').toContain('選択 2');

      // 2. Open writing stats popover and verify all detailed metrics
      await triggerBtn.click();
      const popover = page.locator('#tt-stats-popover');
      await expect(popover).toBeVisible();
      await expect(triggerBtn).toHaveAttribute('aria-expanded', 'true');

      const rowValues = await popover.locator('.tt-stats-row').evaluateAll((rows) =>
        rows.map((r) => ({
          term: (r.querySelector('.tt-stats-term')?.textContent || '').trim(),
          val: (r.querySelector('.tt-stats-val')?.textContent || '').trim(),
        }))
      );
      expect(rowValues).toEqual([
        { term: '選択中', val: '2文字（原稿用紙 1枚）' },
        { term: '総文字数（改行含む）', val: '32文字' },
        { term: '空白・改行を除く', val: '30文字' },
        { term: '本文（記法・ルビ記号除く）', val: '12文字' },
        { term: '400字原稿用紙 (20×20)', val: '1枚（2行）' },
        { term: '漢字率', val: '75% (9文字)' },
        { term: '会話文比率', val: '0% (0文字)' },
        { term: '推定読了時間 (500字/分)', val: '約 1分' },
      ]);

      // 3. Validate 400-char manuscript paper boundary (501 chars => 2 pages / 26 lines / ~2 min)
      await setEditorTextAndSelection(page, 'あ'.repeat(501), 0, 0);
      await expect(triggerBtn.locator('.tt-status-chars')).toHaveText('501文字');
      await expect(triggerBtn.locator('.tt-status-selection')).toHaveCount(0);
      await expect(popover).toContainText('2枚（26行）');
      await expect(popover).toContainText('約 2分');

      // Restore ruby/bouten sample with Markdown heading for goal & export copy tests
      const fullSample = `# 第一章\n${sampleBody}`;
      await setEditorTextAndSelection(page, fullSample, 0, 0);
      await expect(popover).toContainText('15文字'); // M67 Phase 3: Markdown "# " stripped -> "第一章" (3) + 12 = 15 net body chars

      // 4. Writing goal validation (comma-only rejected), goal progress, preset, and persistence across reload
      const goalInput = popover.locator('#tt-stats-goal-input');
      await goalInput.fill(',');
      await popover.getByRole('button', { name: '設定' }).click();
      await expect(popover.locator('#tt-stats-goal-error')).toBeVisible();
      await expect(goalInput).toHaveAttribute('aria-invalid', 'true');
      await expect(goalInput).toHaveAttribute('aria-describedby', 'tt-stats-goal-error');

      await goalInput.fill('10');
      await popover.getByRole('button', { name: '設定' }).click();
      await expect(popover.locator('#tt-stats-goal-error')).toHaveCount(0);
      await expect(popover.locator('.tt-stats-goal-progress')).toBeVisible();
      await expect(popover.locator('.tt-stats-goal-achieved')).toHaveText('達成');
      await expect(triggerBtn.locator('.tt-status-goal-done')).toContainText('150% 達成');

      // Submitting invalid comma-only input while a goal is active must reject and preserve existing goal
      await goalInput.fill(',');
      await popover.getByRole('button', { name: '設定' }).click();
      await expect(popover.locator('#tt-stats-goal-error')).toBeVisible();
      await expect(triggerBtn.locator('.tt-status-goal-done')).toContainText('150% 達成');

      // Preset button updates goal and marks aria-pressed="true"
      const preset2000 = popover.getByRole('button', { name: '2,000' });
      await preset2000.click();
      await expect(preset2000).toHaveAttribute('aria-pressed', 'true');
      await expect(triggerBtn.locator('.tt-status-goal')).toHaveText('0%');

      // Save document and reload to verify IndexedDB per-doc goal persistence
      await popover.locator('.tt-stats-close-btn').click();
      await expect(popover).toHaveCount(0);
      await page.locator('.tt-editor-toolbar').getByRole('button', { name: '保存' }).click();
      await expect(page.locator('.tt-state-saved')).toBeVisible({ timeout: 15_000 });

      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 20_000 });
      await expect(page.locator('.tt-stats-trigger-btn .tt-status-goal')).toHaveText('0%', { timeout: 10_000 });

      // 5. Escape priority: stats popover closes BEFORE search panel behind it and restores focus to trigger
      await page.locator('.cm-content').click();
      await page.keyboard.press('Control+KeyF');
      await expect(page.locator('.tt-search-panel')).toBeVisible();
      await page.locator('.tt-stats-trigger-btn').click();
      await expect(page.locator('#tt-stats-popover')).toBeVisible();

      await page.keyboard.press('Escape');
      await expect(page.locator('#tt-stats-popover')).toHaveCount(0);
      await expect(page.locator('.tt-search-panel')).toBeVisible();
      await expect(page.locator('.tt-stats-trigger-btn')).toBeFocused();

      // Close search panel cleanly
      await page.locator('#tt-search-query-input').focus();
      await page.keyboard.press('Escape');
      await expect(page.locator('.tt-search-panel')).toHaveCount(0);

      // Clear goal and confirm removal
      await page.locator('.tt-stats-trigger-btn').click();
      await expect(page.locator('#tt-stats-popover')).toBeVisible();
      await page.locator('#tt-stats-popover').getByRole('button', { name: '解除' }).click();
      await expect(page.locator('.tt-stats-trigger-btn .tt-status-goal')).toHaveCount(0);
      await page.locator('#tt-stats-popover .tt-stats-close-btn').click();

      // 6. Export Conversion Modal clipboard copy (Narou + stripMarkdown, Standalone HTML, and error handling)
      await openExportModalOnViewport(page);
      const exportModal = page.locator('.tt-export-modal');
      await expect(exportModal.locator('.tt-export-copy-btn')).toBeVisible();
      await expect(exportModal.locator('.tt-export-copy-rich-btn')).toBeVisible();
      await expect(exportModal.getByRole('button', { name: 'HTML ソースをコピー' })).toBeVisible();

      // Copy as Narou plain text with Markdown stripped
      await exportModal.locator('select.tt-select').first().selectOption('narou');
      await expect(exportModal.getByRole('button', { name: '変換結果をコピー' })).toBeVisible();
      const stripCheckbox = exportModal.locator('input[type="checkbox"]');
      if (!(await stripCheckbox.isChecked())) {
        await stripCheckbox.check();
      }
      await exportModal.locator('.tt-export-copy-btn').click();
      await expect(exportModal).toHaveCount(0);
      await expect(page.locator('.tt-toast')).toContainText('変換結果をクリップボードにコピーしました。');
      const narouCopied = await page.evaluate(() => navigator.clipboard.readText());
      expect(narouCopied).toContain('東京《とうきょう》');
      expect(narouCopied).toContain('秘《・》密《・》');
      expect(narouCopied).toContain('銀河《ぎんが》');
      expect(narouCopied).not.toContain('# 第一章');

      // Dismiss Narou copy toast before testing Standalone HTML copy so we can observe the next toast cleanly
      const closeToastBtn = page.locator('.tt-toast [data-toast-close="true"]');
      if (await closeToastBtn.isVisible().catch(() => false)) {
        await closeToastBtn.click();
        await expect(page.locator('.tt-toast')).toHaveCount(0);
      }

      // Copy as Standalone HTML
      await openExportModalOnViewport(page);
      await page.locator('.tt-export-modal select.tt-select').first().selectOption('html');
      await expect(page.locator('.tt-export-modal .tt-export-copy-rich-btn')).toBeVisible();
      await expect(page.locator('.tt-export-modal').getByRole('button', { name: 'HTML ソースをコピー' })).toBeVisible();
      await page.locator('.tt-export-modal .tt-export-copy-btn').click();
      await expect(page.locator('.tt-export-modal')).toHaveCount(0);
      await expect(page.locator('.tt-toast')).toContainText('変換結果をクリップボードにコピーしました。');
      await expect
        .poll(() => page.evaluate(() => navigator.clipboard.readText()))
        .toContain('<!DOCTYPE html>');
      const htmlCopied = await page.evaluate(() => navigator.clipboard.readText());
      expect(htmlCopied).toContain('<!DOCTYPE html>');
      expect(htmlCopied).toContain('<ruby class="tt-md-ruby">');
      expect(htmlCopied).toContain('class="tt-md-bouten"');

      // Verify copy failure closes modal and surfaces error banner cleanly
      await page.evaluate(() => {
        globalThis.__ttOrigClipboardWrite = navigator.clipboard.writeText.bind(navigator.clipboard);
        globalThis.__ttOrigExecCommand = document.execCommand ? document.execCommand.bind(document) : null;
        navigator.clipboard.writeText = () => Promise.reject(new Error('Simulated clipboard denial'));
        document.execCommand = () => false;
      });
      await openExportModalOnViewport(page);
      await page.locator('.tt-export-modal .tt-export-copy-btn').click();
      await expect(page.locator('.tt-export-modal')).toHaveCount(0);
      await expect(page.locator('.tt-banner-error')).toContainText('クリップボードへのコピーに失敗しました:');
      await page.evaluate(() => {
        if (globalThis.__ttOrigClipboardWrite) {
          navigator.clipboard.writeText = globalThis.__ttOrigClipboardWrite;
        }
        if (globalThis.__ttOrigExecCommand) {
          document.execCommand = globalThis.__ttOrigExecCommand;
        }
      });
      await page.locator('.tt-banner-error button').click();

      // 7. Mobile narrow (360x640 & 320x568, hasTouch: true) compact & standard 44px layout verification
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
        await loginOrRegisterShared(mobilePage, api, 'm46');
        await mobilePage.locator(`.tt-doc-select-btn[href$="/documents/${docId}"]`).click();
        await mobilePage.locator('.cm-content').waitFor({ state: 'visible', timeout: 20_000 });

        // Select surrogate pair and set an achieved goal ("160% 達成") to verify statusbar stays compact <= 42px even at maximum badge density
        const mobileSurrStart = fullSample.indexOf('𠀋');
        const mobileSurrEnd = mobileSurrStart + '𠀋😀'.length;
        await setEditorTextAndSelection(mobilePage, fullSample, mobileSurrStart, mobileSurrEnd);
        await mobilePage.locator('.tt-stats-trigger-btn').click();
        await expect(mobilePage.locator('#tt-stats-popover')).toBeVisible();
        await mobilePage.locator('#tt-stats-goal-input').fill('10');
        await mobilePage.locator('#tt-stats-popover').getByRole('button', { name: '設定' }).click();
        await expect(mobilePage.locator('.tt-stats-trigger-btn .tt-status-selection')).toBeVisible();
        await expect(mobilePage.locator('.tt-stats-trigger-btn .tt-status-goal-done')).toContainText('150% 達成');

        for (const vp of [
          { width: 360, height: 640 },
          { width: 320, height: 568 },
        ]) {
          await mobilePage.setViewportSize(vp);
          await mobilePage.waitForTimeout(220);

          const compactMetrics = await mobilePage.evaluate(() => {
            const sb = document.querySelector('.tt-statusbar');
            const pop = document.querySelector('#tt-stats-popover');
            const popRect = pop ? pop.getBoundingClientRect() : null;
            const input = pop ? pop.querySelector('#tt-stats-goal-input') : null;
            const applyBtn = pop ? pop.querySelector('.tt-stats-goal-form button[type="submit"]') : null;
            const closeBtn = pop ? pop.querySelector('.tt-stats-close-btn') : null;
            return {
              sbHeight: sb ? sb.getBoundingClientRect().height : 999,
              sbOverflow: sb ? sb.scrollWidth - sb.clientWidth : 999,
              popOverflow: pop ? pop.scrollWidth - pop.clientWidth : 999,
              popLeft: popRect ? popRect.left : -1,
              popRight: popRect ? popRect.right : 9999,
              vw: window.innerWidth,
              inputH: input ? input.getBoundingClientRect().height : 0,
              btnH: applyBtn ? applyBtn.getBoundingClientRect().height : 0,
              closeW: closeBtn ? closeBtn.getBoundingClientRect().width : 999,
            };
          });
          expect(compactMetrics.sbHeight).toBeLessThanOrEqual(42);
          expect(compactMetrics.sbOverflow).toBeLessThanOrEqual(2);
          expect(compactMetrics.popOverflow).toBeLessThanOrEqual(2);
          expect(compactMetrics.popLeft).toBeGreaterThanOrEqual(0);
          expect(compactMetrics.popRight).toBeLessThanOrEqual(compactMetrics.vw + 1);
          expect(compactMetrics.inputH).toBeLessThan(38);
          expect(compactMetrics.btnH).toBeLessThan(38);
          expect(compactMetrics.closeW).toBeLessThan(40);
        }

        // Check export conversion modal on 320x568 compact
        await mobilePage.locator('#tt-stats-popover .tt-stats-close-btn').click();
        await openExportModalOnViewport(mobilePage);
        const exportCompact = await mobilePage.evaluate(() => {
          const card = document.querySelector('.tt-export-modal');
          const copyBtn = card ? card.querySelector('.tt-export-copy-btn') : null;
          return {
            overflow: card ? card.scrollWidth - card.clientWidth : 999,
            copyBtnH: copyBtn ? copyBtn.getBoundingClientRect().height : 0,
          };
        });
        expect(exportCompact.overflow).toBeLessThanOrEqual(2);
        expect(exportCompact.copyBtnH).toBeGreaterThan(0);
        expect(exportCompact.copyBtnH).toBeLessThan(38);
        await mobilePage.locator('.tt-export-modal').getByRole('button', { name: 'キャンセル' }).click();

        // Standard density restores >= 44px touch targets for both stats popover and export copy button
        await mobilePage.setViewportSize({ width: 360, height: 640 });
        await setLayoutDensity(mobilePage, '標準');
        await mobilePage.locator('.tt-stats-trigger-btn').click();
        await expect(mobilePage.locator('#tt-stats-popover')).toBeVisible();
        const stdStats = await mobilePage.evaluate(() => {
          const pop = document.querySelector('#tt-stats-popover');
          const input = pop ? pop.querySelector('#tt-stats-goal-input') : null;
          const btn = pop ? pop.querySelector('.tt-stats-goal-form button[type="submit"]') : null;
          return {
            inputH: input ? input.getBoundingClientRect().height : 0,
            btnH: btn ? btn.getBoundingClientRect().height : 0,
          };
        });
        expect(stdStats.inputH).toBeGreaterThanOrEqual(44);
        expect(stdStats.btnH).toBeGreaterThanOrEqual(44);
        await mobilePage.locator('#tt-stats-popover .tt-stats-close-btn').click();

        await openExportModalOnViewport(mobilePage);
        const stdExport = await mobilePage.evaluate(() => {
          const copyBtn = document.querySelector('.tt-export-modal .tt-export-copy-btn');
          return { copyBtnH: copyBtn ? copyBtn.getBoundingClientRect().height : 0 };
        });
        expect(stdExport.copyBtnH).toBeGreaterThanOrEqual(44);
        await mobilePage.locator('.tt-export-modal').getByRole('button', { name: 'キャンセル' }).click();
        await setLayoutDensity(mobilePage, '自動');

        expect(mobileErrors.consoleErrors, `Mobile console errors: ${mobileErrors.consoleErrors.join('; ')}`).toEqual([]);
        expect(mobileErrors.pageErrors, `Mobile page errors: ${mobileErrors.pageErrors.join('; ')}`).toEqual([]);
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
