import fs from 'node:fs';
import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
  saveDocumentViaUi,
  setEditorBody,
} from '../helpers/live.mjs';

async function openDiffBeforeSaveModal(page) {
  const directBtn = page.locator('.tt-editor-toolbar').getByRole('button', { name: '差分確認' });
  if (await directBtn.isVisible().catch(() => false)) {
    await directBtn.click();
  } else {
    await page.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' }).click();
    await page.locator('.tt-overflow-panel.tt-overflow-open').getByRole('button', { name: '差分確認' }).click();
  }
  await expect(page.locator('.tt-save-diff-modal')).toBeVisible({ timeout: 10_000 });
}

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

async function openDraftCenter(page) {
  const menuBtn = page.locator('.tt-header').getByRole('button', { name: 'メニュー' });
  if (await menuBtn.isVisible().catch(() => false)) {
    await menuBtn.click();
  }
  await page.locator('.tt-header-draft-center-btn').click();
  await expect(page.locator('.tt-draft-center-modal')).toBeVisible({ timeout: 10_000 });
}

test.describe('MT-90..MT-91: Revision Notes/Labels/Search/Context/Fork, Draft Center, Enhanced 3-way Merge, Idle Auto-Save & Full JSON Backup (M68)', () => {
  test('verifies M68 Phase 1 & Phase 2 end-to-end across desktop and mobile 360x640 viewports', async ({ browser }) => {
    test.setTimeout(210_000);
    const api = new LiveApiClient();
    const runTag = Date.now().toString(36);
    const createdDocIds = [];
    let auth = null;

    const desktopCtx = await browser.newContext({
      viewport: { width: 1280, height: 860 },
      acceptDownloads: true,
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
      auth = await loginOrRegisterShared(page, api, 'm68');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);

      // ------------------------------------------------------------------
      // 1. M68 Phase 1: Diff-before-Save note/label -> History filter/search ->
      //    single-rev ?context= -> Draft Diff tab -> Inline edit -> Fork
      // ------------------------------------------------------------------
      const revDocTitle = `M68履歴本編 ${runTag}`;
      const baseLines = Array.from({ length: 12 }, (_, idx) => `本文ライン ${String(idx + 1).padStart(2, '0')}`);
      const revDoc = await api.createDocument({
        title: revDocTitle,
        body: baseLines.join('\n') + '\n',
        format: 'markdown',
        folder: `m68-${runTag}/novel`,
      });
      createdDocIds.push(revDoc.id);

      const trashedDoc = await api.createDocument({
        title: `M68ゴミ箱対象 ${runTag}`,
        body: 'ゴミ箱バックアップ確認用本文',
        format: 'plain_text',
      });
      createdDocIds.push(trashedDoc.id);
      const trashRes = await api.request('DELETE', `/api/documents/${trashedDoc.id}`, { includeCsrf: true });
      expect(trashRes.status).toBe(200);

      await openApp(page);
      await page.locator(`.tt-doc-select-btn[href$="/documents/${revDoc.id}"]`).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(revDocTitle, { timeout: 15_000 });

      // Edit line 6 and save via Diff-before-Save modal with snapshot label & note (r2)
      const r2Lines = [...baseLines];
      r2Lines[5] = '改稿ライン 06（プロローグ加筆）';
      await setEditorBody(page, r2Lines.join('\n') + '\n');

      await openDiffBeforeSaveModal(page);
      const saveDiffModal = page.locator('.tt-save-diff-modal');
      await saveDiffModal.locator('.tt-save-diff-label-input').fill('第一稿');
      await saveDiffModal.locator('.tt-save-diff-note-input').fill('プロローグを加筆');
      await saveDiffModal.locator('.tt-save-diff-submit-btn').click();
      await expect(saveDiffModal).toBeHidden({ timeout: 15_000 });
      await expect(page.locator('.tt-statusbar')).toContainText('r2', { timeout: 15_000 });

      // Save an unnamed r3 so named & unnamed revisions coexist
      const r3Lines = [...r2Lines, '最終追記ライン 13'];
      await setEditorBody(page, r3Lines.join('\n') + '\n');
      await saveDocumentViaUi(page);
      await expect(page.locator('.tt-statusbar')).toContainText('r3', { timeout: 15_000 });

      // Open History panel -> verify label badge, note, line stats, named-only filter & search
      await page.locator('.tt-editor-toolbar').getByRole('button', { name: '履歴' }).click();
      const historyPanel = page.locator('.tt-history-panel');
      await expect(historyPanel).toBeVisible({ timeout: 15_000 });
      await expect(historyPanel.locator('.tt-rev-item')).toHaveCount(3, { timeout: 15_000 });
      await expect(historyPanel).toContainText('第一稿');
      await expect(historyPanel).toContainText('プロローグを加筆');

      // Toggle named-only filter -> only r2 remains
      await historyPanel.locator('.tt-history-named-only-btn').click();
      await expect(historyPanel.locator('.tt-rev-item')).toHaveCount(1, { timeout: 10_000 });
      await expect(historyPanel.locator('.tt-rev-item').first()).toContainText('r2');

      // Search & clear
      await historyPanel.locator('.tt-history-search-input').fill('プロローグ');
      await historyPanel.locator('.tt-history-search-btn').click();
      await expect(historyPanel.locator('.tt-rev-item')).toHaveCount(1, { timeout: 10_000 });
      await historyPanel.locator('.tt-history-clear-btn').click();
      await expect(historyPanel.locator('.tt-rev-item')).toHaveCount(3, { timeout: 10_000 });

      // Select r2 -> test single-revision ?context=0 vs ?context=10
      await historyPanel.locator('.tt-rev-item', { hasText: 'r2' }).locator('.tt-rev-select-btn').click();
      await historyPanel.locator('.tt-rev-tabs').getByRole('tab', { name: '差分' }).click();
      const revCtxSelect = historyPanel.locator('.tt-rev-detail-context-select');
      await expect(revCtxSelect).toBeVisible({ timeout: 10_000 });

      const [revCtx0Res] = await Promise.all([
        page.waitForResponse((r) => r.url().includes('/revisions/2?context=0') && r.status() === 200),
        revCtxSelect.selectOption('0'),
      ]);
      expect(revCtx0Res.status()).toBe(200);
      await expect(historyPanel.locator('.tt-diff-line.tt-diff-ctx')).toHaveCount(0);

      const [revCtx10Res] = await Promise.all([
        page.waitForResponse((r) => r.url().includes('/revisions/2?context=10') && r.status() === 200),
        revCtxSelect.selectOption('10'),
      ]);
      expect(revCtx10Res.status()).toBe(200);
      await expect(historyPanel.locator('.tt-diff-line.tt-diff-ctx')).toHaveCount(11);

      // Edit r2 metadata inline
      await historyPanel.locator('.tt-rev-edit-meta-btn').click();
      await historyPanel.locator('.tt-rev-edit-label-input').fill('改訂第一稿');
      await historyPanel.locator('.tt-rev-edit-note-input').fill('プロローグ推敲済み');
      await historyPanel.locator('.tt-rev-meta-save-btn').click();
      await expect(historyPanel.locator('.tt-rev-detail-annotations')).toContainText('改訂第一稿', { timeout: 10_000 });
      await expect(historyPanel.locator('.tt-rev-detail-annotations')).toContainText('プロローグ推敲済み');

      // Close History panel, make an unsaved edit in editor, then reopen History -> check 編集中と比較 tab
      await historyPanel.getByRole('button', { name: '閉じる' }).click();
      await expect(historyPanel).toBeHidden({ timeout: 10_000 });
      await setEditorBody(page, [...r3Lines, '未保存のライブ比較行'].join('\n') + '\n');
      await page.locator('.tt-editor-toolbar').getByRole('button', { name: '履歴' }).click();
      await expect(historyPanel).toBeVisible({ timeout: 15_000 });
      await historyPanel.locator('.tt-rev-item', { hasText: 'r2' }).locator('.tt-rev-select-btn').click();
      await historyPanel.locator('.tt-rev-tabs').getByRole('tab', { name: '編集中と比較' }).click();
      await expect(historyPanel.locator('.tt-diff-view')).toBeVisible({ timeout: 10_000 });
      await expect(historyPanel.locator('.tt-diff-view')).toContainText('未保存のライブ比較行');

      // Fork r2 while editor is dirty -> confirmation modal -> discard & continue -> opens forked doc
      await historyPanel.locator('.tt-rev-fork-btn').click();
      const unsavedModal = page.locator('.tt-modal-backdrop').last();
      await expect(unsavedModal).toBeVisible({ timeout: 10_000 });
      await unsavedModal.getByRole('button', { name: '変更を破棄して移動' }).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(`${revDocTitle} (r2 から複製)`, { timeout: 15_000 });
      const forkedId = page.url().match(/\/documents\/([^/?#]+)/)?.[1] || null;
      expect(forkedId).toBeTruthy();
      createdDocIds.push(forkedId);

      // ------------------------------------------------------------------
      // 2. M68 Phase 2: Draft Center (cross-folder badge & 2-step discard all)
      // ------------------------------------------------------------------
      await setEditorBody(page, 'ドラフトセンター確認用の未保存テキスト\n');
      await expect(page.locator('.tt-draft-center-count-badge')).toBeVisible({ timeout: 10_000 });
      await openDraftCenter(page);
      const dcModal = page.locator('.tt-draft-center-modal');
      await expect(dcModal).toContainText(`${revDocTitle} (r2 から複製)`);
      await dcModal.locator('.tt-draft-center-discard-all-btn').click();
      await dcModal.locator('.tt-draft-center-confirm-discard-all-btn').click();
      await expect(dcModal.locator('.tt-draft-center-empty')).toBeVisible({ timeout: 10_000 });
      await dcModal.locator('[data-modal-close="true"]').first().click();
      await expect(dcModal).toBeHidden();

      // ------------------------------------------------------------------
      // 3. M68 Phase 2: Opt-in Idle Auto-Save default Off & device-local persistence
      // ------------------------------------------------------------------
      const dispBar = await openAdvancedDisplaySettings(page);
      const idleGroup = dispBar.locator('.tt-display-idle-autosave-group');
      await expect(idleGroup.getByRole('button', { name: 'オフ', exact: true })).toHaveAttribute('aria-pressed', 'true');
      await idleGroup.getByRole('button', { name: '30秒', exact: true }).click();
      await expect(idleGroup.getByRole('button', { name: '30秒', exact: true })).toHaveAttribute('aria-pressed', 'true');

      await page.reload({ waitUntil: 'domcontentloaded' });
      await expect(page.locator('.tt-title-input')).toBeVisible({ timeout: 20_000 });
      const dispBarAfter = await openAdvancedDisplaySettings(page);
      await expect(
        dispBarAfter.locator('.tt-display-idle-autosave-group').getByRole('button', { name: '30秒', exact: true })
      ).toHaveAttribute('aria-pressed', 'true');
      // Reset back to default Off so it doesn't interfere with later steps
      await dispBarAfter.locator('.tt-display-idle-autosave-group').getByRole('button', { name: 'オフ', exact: true }).click();
      await closeDisplaySettings(page);

      // ------------------------------------------------------------------
      // 4. M68 Phase 2: Full JSON Backup options (include trashed + include revisions)
      // ------------------------------------------------------------------
      await page.locator('.tt-sidebar .tt-list-backup-zip-btn').click();
      const backupModal = page.locator('.tt-backup-zip-modal');
      await expect(backupModal).toBeVisible({ timeout: 10_000 });
      await backupModal.locator('.tt-backup-include-trashed-checkbox').check();
      await backupModal.locator('.tt-backup-include-revisions-checkbox').check();

      const [download] = await Promise.all([
        page.waitForEvent('download', { timeout: 30_000 }),
        backupModal.locator('.tt-json-backup-run-btn').click(),
      ]);
      const dlPath = await download.path();
      expect(dlPath).toBeTruthy();
      const backupJson = JSON.parse(fs.readFileSync(dlPath, 'utf8'));
      expect(backupJson.include_trashed).toBe(true);
      expect(backupJson.include_revisions).toBe(true);
      const exportedRevDoc = backupJson.documents.find((d) => d.id === revDoc.id);
      const exportedTrashed = backupJson.documents.find((d) => d.id === trashedDoc.id);
      expect(exportedRevDoc).toBeTruthy();
      expect(Array.isArray(exportedRevDoc.revisions)).toBe(true);
      expect(exportedRevDoc.revisions.length).toBeGreaterThanOrEqual(3);
      expect(exportedTrashed).toBeTruthy();
      expect(exportedTrashed.deleted_at).toBeTruthy();

      await backupModal.locator('[data-modal-close="true"]').first().click();
      await expect(backupModal).toBeHidden();

      // ------------------------------------------------------------------
      // 5. M68 Phase 2: Enhanced 3-way Merge UI (real 409 conflict)
      //    Base diff comparison, keyboard shortcut `e`, template paste,
      //    full Preview tab (Server / Base), and Save Merged as New Document
      // ------------------------------------------------------------------
      const mergeDocTitle = `M68マージ検証 ${runTag}`;
      const mergeDoc = await api.createDocument({
        title: mergeDocTitle,
        body: '共通冒頭\n競合対象行（元）\n共通末尾\n',
        format: 'markdown',
      });
      createdDocIds.push(mergeDoc.id);

      await openApp(page);
      await page.locator(`.tt-doc-select-btn[href$="/documents/${mergeDoc.id}"]`).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(mergeDocTitle, { timeout: 15_000 });

      // Go offline, edit & save locally to queue pendingSave with base_revision=1
      await desktopCtx.setOffline(true);
      await expect(page.locator('.tt-badge-offline')).toBeVisible({ timeout: 10_000 });
      await setEditorBody(page, '共通冒頭\nローカル側の変更行\n共通末尾\n');
      await saveDocumentViaUi(page);

      // Concurrently advance server revision to r2 with conflicting line
      const srvAdv = await api.request('PUT', `/api/documents/${mergeDoc.id}`, {
        includeCsrf: true,
        body: {
          title: mergeDocTitle,
          body: '共通冒頭\nサーバ側の変更行\n共通末尾\n',
          format: 'markdown',
          tags: [],
          base_revision: 1,
        },
      });
      expect(srvAdv.status).toBe(200);

      // Go online -> sync triggers 409 conflict -> open 3-way merge from Draft Center
      await desktopCtx.setOffline(false);
      await expect(page.locator('.tt-conflict-banner')).toBeVisible({ timeout: 20_000 });
      await openDraftCenter(page);
      await page.locator('.tt-draft-center-merge-btn').first().click();

      const mergeModal = page.locator('.tt-merge-modal');
      await expect(mergeModal).toBeVisible({ timeout: 15_000 });

      // Toggle Base comparison mode
      await mergeModal.locator('.tt-merge-compare-toggle').getByRole('button', { name: 'Base からの差分対比' }).click();
      await expect(mergeModal.locator('.tt-merge-sides-from-base')).toBeVisible();
      await expect(mergeModal).toContainText('Base → ローカルの変更');

      // Keyboard shortcut `e` opens expanded custom editor outside input; click 両方を貼付 template
      await page.locator('.tt-merge-modal .tt-modal-title').click();
      await page.keyboard.press('e');
      const customArea = mergeModal.locator('.tt-merge-custom-input');
      await expect(customArea).toBeVisible({ timeout: 5_000 });
      const fontFamily = await customArea.evaluate((el) => getComputedStyle(el).fontFamily);
      expect(fontFamily.toLowerCase()).toContain('mono');
      await mergeModal.locator('.tt-merge-custom-tpl-btn', { hasText: '両方を貼付' }).click();
      await expect(customArea).toHaveValue(/ローカル側の変更行[\s\S]*サーバ側の変更行/);

      // Switch to Result Preview tab and compare vs Server & vs Base
      await mergeModal.locator('.tt-merge-tabs').getByRole('tab', { name: '結果プレビュー' }).click();
      await expect(mergeModal.locator('.tt-merge-preview-pane')).toBeVisible();
      await expect(mergeModal.locator('.tt-merge-preview-pane .tt-diff-view')).toBeVisible();
      await mergeModal.locator('.tt-merge-preview-baseline').getByRole('button', { name: '共通祖先 (Base) との差分' }).click();
      await expect(mergeModal.locator('.tt-merge-preview-pane .tt-diff-view')).toBeVisible();

      // Save merged result as a new document
      await mergeModal.locator('.tt-merge-save-as-new-btn').click();
      await expect(mergeModal).toBeHidden({ timeout: 15_000 });
      await expect(page.locator('.tt-title-input')).toHaveValue(`${mergeDocTitle} (マージ保存)`, { timeout: 15_000 });
      await expect(page.locator('.tt-conflict-banner')).toHaveCount(0);
      const mergedNewId = page.url().match(/\/documents\/([^/?#]+)/)?.[1] || null;
      expect(mergedNewId).toBeTruthy();
      createdDocIds.push(mergedNewId);

      expect(errors.pageErrors, 'desktop pageErrors').toEqual([]);
      expect(errors.consoleErrors, 'desktop consoleErrors').toEqual([]);

      // ------------------------------------------------------------------
      // 6. Mobile 360x640 check: Draft Center & History 4-tab layout zero overflow
      // ------------------------------------------------------------------
      const mobilePage = await mobileCtx.newPage();
      const mobileErrors = attachErrorCollectors(mobilePage);
      await openApp(mobilePage);
      await loginOrRegisterShared(mobilePage, api, 'm68');

      await openDraftCenter(mobilePage);
      const mobileOverflowDc = await mobilePage.evaluate(
        () => document.documentElement.scrollWidth - document.documentElement.clientWidth
      );
      expect(mobileOverflowDc).toBeLessThanOrEqual(1);
      await mobilePage.locator('.tt-draft-center-modal [data-modal-close="true"]').first().click();

      await mobilePage.locator(`.tt-doc-select-btn[href$="/documents/${revDoc.id}"]`).click();
      await expect(mobilePage.locator('.tt-title-input')).toHaveValue(revDocTitle, { timeout: 15_000 });
      const mobileMoreBtn = mobilePage.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' });
      if (await mobileMoreBtn.isVisible().catch(() => false)) {
        await mobileMoreBtn.click();
        await mobilePage.locator('.tt-overflow-panel.tt-overflow-open').getByRole('button', { name: '履歴' }).click();
      } else {
        await mobilePage.locator('.tt-editor-toolbar').getByRole('button', { name: '履歴' }).click();
      }
      await expect(mobilePage.locator('.tt-history-panel')).toBeVisible({ timeout: 15_000 });
      const mobileOverflowHist = await mobilePage.evaluate(
        () => document.documentElement.scrollWidth - document.documentElement.clientWidth
      );
      expect(mobileOverflowHist).toBeLessThanOrEqual(1);

      expect(mobileErrors.pageErrors, 'mobile pageErrors').toEqual([]);
      expect(mobileErrors.consoleErrors, 'mobile consoleErrors').toEqual([]);
    } finally {
      await desktopCtx.close().catch(() => {});
      await mobileCtx.close().catch(() => {});
      if (auth?.creds) {
        for (const docId of createdDocIds) {
          await api.request('DELETE', `/api/documents/${docId}`, { includeCsrf: true }).catch(() => {});
          await api.request('DELETE', `/api/documents/${docId}/permanent`, { includeCsrf: true }).catch(() => {});
        }
      }
    }
  });
});
