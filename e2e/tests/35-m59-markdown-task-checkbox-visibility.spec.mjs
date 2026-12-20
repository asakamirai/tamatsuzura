import { readFile } from 'node:fs/promises';
import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  createNewDocumentViaUi,
  getBaseUrl,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
  saveDocumentViaUi,
  setEditorBody,
} from '../helpers/live.mjs';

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

async function setDisplayOption(page, groupLabel, buttonLabel, { closeAfter = false } = {}) {
  await openDisplaySettingsOnViewport(page);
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

async function inspectPreviewTasks(page) {
  return page.evaluate(() => {
    const items = Array.from(document.querySelectorAll('.tt-md-preview li.tt-md-task-item'));
    const findByText = (needle) =>
      items.find((li) => {
        const span = li.querySelector(':scope > .tt-md-task-text');
        return span && (span.textContent || '').includes(needle);
      }) || null;

    const readBox = (li) => {
      if (!li) return null;
      const box = li.querySelector(':scope > input.tt-md-task-box');
      const textSpan = li.querySelector(':scope > .tt-md-task-text');
      const secondPara = li.querySelector(':scope > p');
      const inlineCode = textSpan ? textSpan.querySelector('code') : null;
      const boxStyle = box ? getComputedStyle(box) : null;
      const beforeStyle = box ? getComputedStyle(box, '::before') : null;
      const textStyle = textSpan ? getComputedStyle(textSpan) : null;
      const paraStyle = secondPara ? getComputedStyle(secondPara) : null;
      const codeStyle = inlineCode ? getComputedStyle(inlineCode) : null;
      const rect = box ? box.getBoundingClientRect() : null;
      return {
        liClass: li.className,
        boxClass: box ? box.className : '',
        checked: box ? box.checked : null,
        disabled: box ? box.disabled : null,
        bg: boxStyle ? boxStyle.backgroundColor : '',
        borderColor: boxStyle ? boxStyle.borderTopColor : '',
        opacity: boxStyle ? boxStyle.opacity : '',
        writingMode: boxStyle ? boxStyle.writingMode : '',
        verticalAlign: boxStyle ? boxStyle.verticalAlign : '',
        marginRight: boxStyle ? boxStyle.marginRight : '',
        marginBottom: boxStyle ? boxStyle.marginBottom : '',
        printColorAdjust: boxStyle ? boxStyle.printColorAdjust : '',
        width: rect ? rect.width : 0,
        height: rect ? rect.height : 0,
        beforeTransform: beforeStyle ? beforeStyle.transform : '',
        beforeBg: beforeStyle ? beforeStyle.backgroundColor : '',
        beforeClipPath: beforeStyle ? beforeStyle.clipPath : '',
        textColor: textStyle ? textStyle.color : '',
        textDecorationLine: textStyle ? textStyle.textDecorationLine : '',
        paraColor: paraStyle ? paraStyle.color : '',
        codeColor: codeStyle ? codeStyle.color : '',
        codeBg: codeStyle ? codeStyle.backgroundColor : '',
      };
    };

    const parentDone = findByText('親タスク完了');
    const nestedTodo = findByText('未完了サブタスク');
    const upperDone = findByText('大文字X完了タスク');
    const soloTodo = findByText('単独未完了タスク');
    const orderedDone = findByText('番号付き完了タスク');
    const quotedDone = findByText('引用内完了タスク');
    const plainChildLi = Array.from(document.querySelectorAll('.tt-md-preview li:not(.tt-md-task-item)')).find(
      (li) => (li.textContent || '').trim() === '通常の小項目'
    );
    const emptyTextSpans = Array.from(document.querySelectorAll('.tt-md-preview .tt-md-task-text')).filter(
      (el) => (el.textContent || '').length === 0
    );

    return {
      parentDone: readBox(parentDone),
      nestedTodo: readBox(nestedTodo),
      upperDone: readBox(upperDone),
      soloTodo: readBox(soloTodo),
      orderedDone: readBox(orderedDone),
      quotedDone: readBox(quotedDone),
      plainChildColor: plainChildLi ? getComputedStyle(plainChildLi).color : '',
      emptyTextSpanCount: emptyTextSpans.length,
    };
  });
}

function isMatrixScaleOne(transformValue) {
  return /^matrix\(1,\s*0,\s*0,\s*1,/.test(transformValue || '');
}

function isMatrixScaleZero(transformValue) {
  return /^matrix\(0,\s*0,\s*0,\s*0,/.test(transformValue || '');
}

test.describe('MT-71: Markdown Task Checkbox State Visibility (M59)', () => {
  test('renders high-contrast green checked and crisp unchecked checkboxes across light/dark/vertical/print/split preview, standalone HTML exports, and narrow mobile', async ({
    browser,
  }) => {
    const api = new LiveApiClient();
    const baseUrl = getBaseUrl();
    const createdDocIds = [];
    let auth = null;
    let origPrefs = null;
    const runTag = Date.now().toString(36);
    const docTitle = `M59 タスク視認性検証 ${runTag}`;

    const baseTaskMd = [
      '# タスク視認性テスト',
      '',
      '- [x] 親タスク完了と `doneCode`',
      '',
      '  親タスク2段落目の補足',
      '',
      '  - [ ] 未完了サブタスク',
      '',
      '    サブタスク2段落目の補足',
      '  - 通常の小項目',
      '- [X] 大文字X完了タスク',
      '- [ ] 単独未完了タスク',
      '- [x]',
      '- [ ]',
      '',
      '1. [x] 番号付き完了タスク',
      '2. [ ] 番号付き未完了タスク',
      '',
      '> - [x] 引用内完了タスク',
      '> - [ ] 引用内未完了タスク',
    ].join('\n');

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
        auth = await loginOrRegisterShared(page, api, 'm59');
        if (!auth.creds) {
          test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
          return;
        }
        await api.login(auth.creds.username, auth.creds.password);
        origPrefs = await api.resetDisplayPreferencesToDefault();
        await openApp(page);

        await createNewDocumentViaUi(page);
        const docId = await page.evaluate(() => globalThis.__tamatsuzura?.editor?.currentDocId || null);
        expect(docId).toBeTruthy();
        createdDocIds.push(docId);

        await page.locator('.tt-title-input').fill(docTitle);
        await setEditorBody(page, baseTaskMd);
        await saveDocumentViaUi(page);

        // 1. Light mode preview verification
        await setDisplayOption(page, 'テーマ', 'ライト', { closeAfter: true });
        await page.locator('.tt-mode-switch').getByRole('tab', { name: 'プレビュー' }).click();
        await expect(page.locator('.tt-workspace-preview')).toBeVisible();
        await page.locator('.tt-md-task-box-checked').first().waitFor({ state: 'visible', timeout: 10_000 });

        const light = await inspectPreviewTasks(page);
        expect(light.emptyTextSpanCount).toBe(0);
        // Checked parent task (M67 Phase 1: active document preview checkboxes are directly interactive)
        expect(light.parentDone.checked).toBe(true);
        expect(light.parentDone.disabled).toBe(false);
        expect(light.parentDone.boxClass).toContain('tt-md-task-box-interactive');
        expect(light.parentDone.opacity).toBe('1');
        expect(light.parentDone.bg).toBe('rgb(21, 128, 61)');
        expect(light.parentDone.borderColor).toBe('rgb(21, 128, 61)');
        expect(isMatrixScaleOne(light.parentDone.beforeTransform)).toBe(true);
        expect(light.parentDone.beforeBg).toBe('rgb(255, 255, 255)');
        expect(light.parentDone.beforeClipPath).toContain('polygon(');
        expect(light.parentDone.printColorAdjust).toBe('exact');
        expect(light.parentDone.textColor).toBe('rgb(100, 116, 139)');
        expect(light.parentDone.textDecorationLine).toBe('none');
        expect(light.parentDone.paraColor).toBe('rgb(100, 116, 139)');
        expect(light.parentDone.codeColor).toBe('rgb(51, 65, 85)');
        expect(light.parentDone.codeBg).toBe('rgb(237, 242, 247)');
        // Uppercase [X], ordered, and quoted checked tasks share the same checked treatment
        expect(light.upperDone.bg).toBe('rgb(21, 128, 61)');
        expect(light.orderedDone.bg).toBe('rgb(21, 128, 61)');
        expect(light.quotedDone.bg).toBe('rgb(21, 128, 61)');
        // Nested unchecked subtask & normal child under checked parent must NOT inherit muted color
        expect(light.nestedTodo.checked).toBe(false);
        expect(light.nestedTodo.disabled).toBe(false);
        expect(light.nestedTodo.boxClass).toContain('tt-md-task-box-interactive');
        expect(light.nestedTodo.opacity).toBe('1');
        expect(light.nestedTodo.bg).toBe('rgb(255, 255, 255)');
        expect(light.nestedTodo.borderColor).toBe('rgb(100, 116, 139)');
        expect(isMatrixScaleZero(light.nestedTodo.beforeTransform)).toBe(true);
        expect(light.nestedTodo.textColor).toBe('rgb(28, 36, 48)');
        expect(light.nestedTodo.paraColor).toBe('rgb(28, 36, 48)');
        expect(light.plainChildColor).toBe('rgb(28, 36, 48)');
        // Unchecked solo task
        expect(light.soloTodo.checked).toBe(false);
        expect(light.soloTodo.bg).toBe('rgb(255, 255, 255)');
        expect(light.soloTodo.borderColor).toBe('rgb(100, 116, 139)');
        expect(light.soloTodo.textColor).toBe('rgb(28, 36, 48)');

        // 2. Dark mode preview verification
        await setDisplayOption(page, 'テーマ', 'ダーク', { closeAfter: true });
        const dark = await inspectPreviewTasks(page);
        expect(dark.parentDone.bg).toBe('rgb(34, 145, 68)');
        expect(dark.parentDone.borderColor).toBe('rgb(46, 160, 67)');
        expect(dark.parentDone.beforeBg).toBe('rgb(255, 255, 255)');
        expect(isMatrixScaleOne(dark.parentDone.beforeTransform)).toBe(true);
        expect(dark.parentDone.textColor).toBe('rgb(131, 149, 173)');
        expect(dark.parentDone.textDecorationLine).toBe('none');
        expect(dark.parentDone.paraColor).toBe('rgb(131, 149, 173)');
        expect(dark.parentDone.codeColor).toBe('rgb(215, 226, 239)');
        expect(dark.parentDone.codeBg).toBe('rgb(38, 50, 66)');
        expect(dark.nestedTodo.bg).toBe('rgb(24, 31, 41)');
        expect(dark.nestedTodo.borderColor).toBe('rgb(148, 163, 184)');
        expect(isMatrixScaleZero(dark.nestedTodo.beforeTransform)).toBe(true);
        expect(dark.nestedTodo.textColor).toBe('rgb(230, 237, 245)');
        expect(dark.nestedTodo.paraColor).toBe('rgb(230, 237, 245)');
        expect(dark.plainChildColor).toBe('rgb(230, 237, 245)');

        // 3. Print media emulation while Dark theme is active
        await page.emulateMedia({ media: 'print' });
        const printFromDark = await inspectPreviewTasks(page);
        expect(printFromDark.parentDone.bg).toBe('rgb(21, 128, 61)');
        expect(printFromDark.parentDone.borderColor).toBe('rgb(21, 128, 61)');
        expect(printFromDark.parentDone.beforeBg).toBe('rgb(255, 255, 255)');
        expect(printFromDark.parentDone.printColorAdjust).toBe('exact');
        expect(printFromDark.parentDone.textColor).toBe('rgb(71, 85, 105)');
        expect(printFromDark.parentDone.paraColor).toBe('rgb(71, 85, 105)');
        expect(printFromDark.nestedTodo.bg).toBe('rgb(255, 255, 255)');
        expect(printFromDark.nestedTodo.borderColor).toBe('rgb(51, 65, 85)');
        expect(printFromDark.nestedTodo.textColor).toBe('rgb(0, 0, 0)');
        await page.emulateMedia({ media: 'screen' });
        await setDisplayOption(page, 'テーマ', 'ライト', { closeAfter: true });

        // 4. Font-size scaling: box dimensions scale proportionally and stay square
        await setDisplayOption(page, '文字サイズ', '小', { closeAfter: false });
        const smallBox = await inspectPreviewTasks(page);
        await setDisplayOption(page, '文字サイズ', '大', { closeAfter: false });
        const largeBox = await inspectPreviewTasks(page);
        await setDisplayOption(page, '文字サイズ', '標準', { closeAfter: true });
        expect(largeBox.parentDone.width).toBeGreaterThan(smallBox.parentDone.width + 2);
        expect(Math.abs(smallBox.parentDone.width - smallBox.parentDone.height)).toBeLessThanOrEqual(0.5);
        expect(Math.abs(largeBox.parentDone.width - largeBox.parentDone.height)).toBeLessThanOrEqual(0.5);

        // 5. Split mode live toggle: editing "- [ ]" <-> "- [x]" updates checkbox styling & state live
        await page.locator('.tt-mode-switch').getByRole('tab', { name: '分割' }).click();
        await expect(page.locator('.tt-workspace-split')).toBeVisible();
        const toggledCheckedMd = baseTaskMd.replace('- [ ] 単独未完了タスク', '- [x] 単独未完了タスク');
        await setEditorBody(page, toggledCheckedMd);
        await expect
          .poll(async () => (await inspectPreviewTasks(page)).soloTodo?.bg, { timeout: 10_000 })
          .toBe('rgb(21, 128, 61)');
        const splitChecked = await inspectPreviewTasks(page);
        expect(splitChecked.soloTodo.checked).toBe(true);
        expect(splitChecked.soloTodo.liClass).toContain('tt-md-task-item-checked');
        expect(isMatrixScaleOne(splitChecked.soloTodo.beforeTransform)).toBe(true);
        expect(splitChecked.soloTodo.textColor).toBe('rgb(100, 116, 139)');

        // Revert back to unchecked in Split mode
        await setEditorBody(page, baseTaskMd);
        await expect
          .poll(async () => (await inspectPreviewTasks(page)).soloTodo?.bg, { timeout: 10_000 })
          .toBe('rgb(255, 255, 255)');
        const splitReverted = await inspectPreviewTasks(page);
        expect(splitReverted.soloTodo.checked).toBe(false);
        expect(splitReverted.soloTodo.liClass).toContain('tt-md-task-item-unchecked');
        expect(isMatrixScaleZero(splitReverted.soloTodo.beforeTransform)).toBe(true);
        expect(splitReverted.soloTodo.textColor).toBe('rgb(28, 36, 48)');

        // 6. Vertical preview mode: checkbox stays upright (horizontal-tb) and vertically centered on text line
        await page.locator('.tt-mode-switch').getByRole('tab', { name: 'プレビュー' }).click();
        const vertBtn = page.locator('.tt-vertical-preview-btn');
        await vertBtn.click();
        await expect(vertBtn).toHaveAttribute('aria-pressed', 'true');
        const vertical = await inspectPreviewTasks(page);
        const previewWritingMode = await page.evaluate(() => {
          const el = document.querySelector('.tt-md-preview');
          return el ? getComputedStyle(el).writingMode : '';
        });
        expect(previewWritingMode).toBe('vertical-rl');
        expect(vertical.parentDone.writingMode).toBe('horizontal-tb');
        expect(vertical.parentDone.verticalAlign).toBe('middle');
        expect(vertical.parentDone.marginRight).toBe('0px');
        expect(Number.parseFloat(vertical.parentDone.marginBottom)).toBeGreaterThan(0);
        expect(vertical.parentDone.bg).toBe('rgb(21, 128, 61)');
        expect(isMatrixScaleOne(vertical.parentDone.beforeTransform)).toBe(true);
        expect(vertical.nestedTodo.bg).toBe('rgb(255, 255, 255)');
        expect(vertical.nestedTodo.borderColor).toBe('rgb(100, 116, 139)');
        await vertBtn.click();
        await expect(vertBtn).toHaveAttribute('aria-pressed', 'false');

        // 7. Standalone HTML exports (both horizontal and vertical): verify rendered styles in light, dark OS, and print
        for (const writingOption of ['horizontal', 'vertical']) {
          await clickToolbarAction(page, '形式変換出力');
          await expect(page.locator('.tt-export-modal')).toBeVisible();
          await page.locator('.tt-export-modal select').first().selectOption('html');
          await page.locator('.tt-export-html-writing-select').selectOption(writingOption);

          const downloadPromise = page.waitForEvent('download');
          await page.locator('.tt-export-modal').getByRole('button', { name: '変換してダウンロード' }).click();
          const download = await downloadPromise;
          const downloadedPath = await download.path();
          expect(downloadedPath).toBeTruthy();
          const exportedHtml = await readFile(downloadedPath, 'utf8');
          expect(exportedHtml).not.toContain('data:image/svg+xml');
          expect(exportedHtml).not.toContain('line-through');

          const exportPage = await desktopCtx.newPage();
          try {
            await exportPage.emulateMedia({ colorScheme: 'light', media: 'screen' });
            await exportPage.setContent(exportedHtml, { waitUntil: 'load' });
            const stLight = await inspectPreviewTasks(exportPage);
            expect(stLight.emptyTextSpanCount).toBe(0);
            expect(stLight.parentDone.bg).toBe('rgb(21, 128, 61)');
            expect(stLight.parentDone.beforeBg).toBe('rgb(255, 255, 255)');
            expect(isMatrixScaleOne(stLight.parentDone.beforeTransform)).toBe(true);
            expect(stLight.parentDone.textColor).toBe('rgb(100, 116, 139)');
            expect(stLight.parentDone.textDecorationLine).toBe('none');
            expect(stLight.parentDone.paraColor).toBe('rgb(100, 116, 139)');
            expect(stLight.parentDone.codeColor).toBe('rgb(51, 65, 85)');
            expect(stLight.parentDone.codeBg).toBe('rgb(243, 244, 246)');
            expect(stLight.nestedTodo.bg).toBe('rgb(255, 255, 255)');
            expect(stLight.nestedTodo.borderColor).toBe('rgb(100, 116, 139)');
            expect(isMatrixScaleZero(stLight.nestedTodo.beforeTransform)).toBe(true);
            expect(stLight.nestedTodo.textColor).toBe('rgb(31, 41, 55)');
            expect(stLight.parentDone.writingMode).toBe('horizontal-tb');
            if (writingOption === 'vertical') {
              const htmlWm = await exportPage.evaluate(() => getComputedStyle(document.documentElement).writingMode);
              expect(htmlWm).toBe('vertical-rl');
              expect(stLight.parentDone.verticalAlign).toBe('middle');
              expect(stLight.parentDone.marginRight).toBe('0px');
              expect(Number.parseFloat(stLight.parentDone.marginBottom)).toBeGreaterThan(0);
            }

            // OS Dark scheme
            await exportPage.emulateMedia({ colorScheme: 'dark', media: 'screen' });
            const stDark = await inspectPreviewTasks(exportPage);
            expect(stDark.parentDone.bg).toBe('rgb(34, 145, 68)');
            expect(stDark.parentDone.borderColor).toBe('rgb(46, 160, 67)');
            expect(stDark.parentDone.textColor).toBe('rgb(156, 163, 175)');
            expect(stDark.parentDone.codeColor).toBe('rgb(229, 231, 235)');
            expect(stDark.parentDone.codeBg).toBe('rgb(31, 41, 55)');
            expect(stDark.nestedTodo.bg).toBe('rgb(17, 24, 39)');
            expect(stDark.nestedTodo.borderColor).toBe('rgb(148, 163, 184)');
            expect(stDark.nestedTodo.textColor).toBe('rgb(229, 231, 235)');

            // Dark OS + Print media
            await exportPage.emulateMedia({ colorScheme: 'dark', media: 'print' });
            const stPrint = await inspectPreviewTasks(exportPage);
            expect(stPrint.parentDone.bg).toBe('rgb(21, 128, 61)');
            expect(stPrint.parentDone.borderColor).toBe('rgb(21, 128, 61)');
            expect(stPrint.parentDone.printColorAdjust).toBe('exact');
            expect(stPrint.parentDone.textColor).toBe('rgb(71, 85, 105)');
            expect(stPrint.parentDone.codeColor).toBe('rgb(0, 0, 0)');
            expect(stPrint.nestedTodo.bg).toBe('rgb(255, 255, 255)');
            expect(stPrint.nestedTodo.borderColor).toBe('rgb(51, 65, 85)');
            expect(stPrint.nestedTodo.textColor).toBe('rgb(0, 0, 0)');
          } finally {
            await exportPage.close();
          }
        }

        // 8. Narrow mobile viewport (360x640, touch): verify crisp rendering and zero horizontal overflow
        const mobileCtx = await browser.newContext({
          viewport: { width: 360, height: 640 },
          hasTouch: true,
          isMobile: true,
          locale: 'ja-JP',
          ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
          extraHTTPHeaders: getExtraHeaders(),
        });
        const mPage = await mobileCtx.newPage();
        const mobileErrors = attachErrorCollectors(mPage);
        try {
          const sessionCookies = await page.context().cookies([`${baseUrl}/`]);
          if (sessionCookies.length > 0) {
            await mobileCtx.addCookies(sessionCookies);
          }
          await mPage.goto(`${baseUrl}/documents/${docId}`, { waitUntil: 'domcontentloaded' });
          await mPage.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
          await mPage.locator('.tt-mode-switch').getByRole('tab', { name: 'プレビュー' }).click();
          await mPage.locator('.tt-md-task-box-checked').first().waitFor({ state: 'visible', timeout: 10_000 });

          const mobileTasks = await inspectPreviewTasks(mPage);
          expect(mobileTasks.parentDone.bg).toBe('rgb(21, 128, 61)');
          expect(mobileTasks.nestedTodo.bg).toBe('rgb(255, 255, 255)');
          expect(mobileTasks.nestedTodo.borderColor).toBe('rgb(100, 116, 139)');

          const overflow = await mPage.evaluate(() => ({
            docScrollWidth: document.documentElement.scrollWidth,
            innerWidth: window.innerWidth,
          }));
          expect(overflow.docScrollWidth).toBeLessThanOrEqual(overflow.innerWidth);
          expect(mobileErrors.pageErrors).toEqual([]);
          expect(mobileErrors.consoleErrors).toEqual([]);
        } finally {
          await mobileCtx.close();
        }

        expect(errors.consoleErrors).toEqual([]);
        expect(errors.pageErrors).toEqual([]);
      } finally {
        await desktopCtx.close();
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
