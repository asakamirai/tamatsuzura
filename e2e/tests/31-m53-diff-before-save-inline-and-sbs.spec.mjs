import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
  setEditorBody,
} from '../helpers/live.mjs';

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

async function setDensity(page, label) {
  await openDisplaySettingsOnViewport(page);
  await page
    .locator('.tt-display-settings-bar')
    .getByLabel('レイアウト', { exact: true })
    .getByRole('button', { name: label, exact: true })
    .click();
  await page.waitForTimeout(180);
  await closeDisplaySettingsOnViewport(page);
}

test.describe('MT-67: Diff before Save, Char/Word Inline Diff, Side-by-Side, Gutters & Context Switching (M53)', () => {
  test('verifies Diff-before-Save direct online/offline save, Japanese inline char/word diff, Side-by-Side/gutters/context switching across modal/history/2-rev compare, 3-way merge inline diff, and compact/mobile 360px/320px Unified fallback', async ({
    browser,
  }) => {
    test.setTimeout(150_000);
    const api = new LiveApiClient();
    const runTag = `m53e2e-${Date.now().toString(36)}`;
    const origTitle = `M53差分検証_${runTag}`;
    const updatedTitle = `M53差分検証_改訂_${runTag}`;
    const origBody = [
      '導入段落1：朝の光が窓から差し込む。',
      '導入段落2：静かな机の上に原稿用紙を広げる。',
      '導入段落3：万年筆のインク残量を確かめる。',
      '導入段落4：時計の針がゆっくり進む。',
      '導入段落5：いよいよ本文の推敲を始める。',
      '吾輩は猫である。名前はまだ無い。英語の brown fox を確認する。',
      '結び段落1：夕暮れが近づき空が茜色に染まる。',
      '結び段落2：書き終えた原稿を読み返す。',
      '結び段落3：誤字脱字がないか細部まで点検する。',
      '結び段落4：明日の執筆予定をメモに書き留める。',
      '結び段落5：穏やかな夜が訪れる。',
    ].join('\n');
    const editedBody = [
      '導入段落1：朝の光が窓から差し込む。',
      '導入段落2：静かな机の上に原稿用紙を広げる。',
      '導入段落3：万年筆のインク残量を確かめる。',
      '導入段落4：時計の針がゆっくり進む。',
      '導入段落5：いよいよ本文の推敲を始める。',
      '吾輩は黒猫である。名前はもうある。英語の red fox を確認する。',
      '結び段落1：夕暮れが近づき空が茜色に染まる。',
      '結び段落2：書き終えた原稿を読み返す。',
      '結び段落3：誤字脱字がないか細部まで点検する。',
      '結び段落4：明日の執筆予定をメモに書き留める。',
      '結び段落5：穏やかな夜が訪れる。',
    ].join('\n');

    let auth = null;
    const createdIds = [];

    const desktopCtx = await browser.newContext({
      viewport: { width: 1280, height: 860 },
      locale: 'ja-JP',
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
      auth = await loginOrRegisterShared(page, api, 'm53');
      test.skip(!auth.creds, 'registration_enabled=false and no existing credentials supplied');
      await api.login(auth.creds.username, auth.creds.password);

      // Seed multi-paragraph Japanese document (r1) via API
      const seededDoc = await api.createDocument({
        title: origTitle,
        body: origBody,
        format: 'markdown',
        folder: null,
        tags: [runTag],
      });
      createdIds.push(seededDoc.id);

      // Reload list and open seeded document on desktop
      await page.locator('.tt-header').getByRole('button', { name: '再読込' }).click();
      const docItem = page.locator('.tt-doc-item').filter({ hasText: origTitle }).first();
      await expect(docItem).toBeVisible({ timeout: 15_000 });
      await docItem.click();
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });

      // Toolbar '差分確認' button is disabled while clean
      const diffToolbarBtn = page.locator('.tt-editor-toolbar .tt-diff-before-save-btn');
      await expect(diffToolbarBtn).toBeVisible();
      await expect(diffToolbarBtn).toHaveText('差分確認');
      await expect(diffToolbarBtn).toBeDisabled();

      // Edit title and Japanese + English middle paragraph
      await page.locator('.tt-title-input').fill(updatedTitle);
      await setEditorBody(page, editedBody);
      await expect(diffToolbarBtn).toBeEnabled({ timeout: 10_000 });

      // 1. Open Diff-before-Save modal -> verify metadata diff, gutters, Japanese/English inline <mark>, context switch, Side-by-Side, and direct save
      await diffToolbarBtn.click();
      const saveDiffModal = page.locator('.tt-save-diff-modal');
      await expect(saveDiffModal).toBeVisible({ timeout: 10_000 });
      await expect(saveDiffModal.locator('.tt-save-diff-meta')).toContainText(origTitle);
      await expect(saveDiffModal.locator('.tt-save-diff-meta')).toContainText(updatedTitle);
      await expect(saveDiffModal.locator('.tt-diff-stat-add')).toHaveText('+1 行');
      await expect(saveDiffModal.locator('.tt-diff-stat-del')).toHaveText('-1 行');

      // Verify Unified view gutters & inline char/word <mark> highlights
      await expect(saveDiffModal.locator('.tt-diff-view-unified')).toBeVisible();
      await expect(saveDiffModal.locator('.tt-diff-del .tt-diff-gutter-old')).toHaveText('6');
      await expect(saveDiffModal.locator('.tt-diff-add .tt-diff-gutter-new')).toHaveText('6');
      const delMarks = await saveDiffModal.locator('mark.tt-diff-inline-del').allTextContents();
      const addMarks = await saveDiffModal.locator('mark.tt-diff-inline-add').allTextContents();
      expect(delMarks).toContain('まだ無い');
      expect(delMarks).toContain('brown');
      expect(addMarks).toContain('黒');
      expect(addMarks).toContain('もうある');
      expect(addMarks).toContain('red');

      // Verify context-lines switching in Diff-before-Save modal (0 vs full)
      const saveDiffCtxSelect = saveDiffModal.locator('.tt-diff-context-select');
      await saveDiffCtxSelect.selectOption('0');
      await expect(saveDiffModal.locator('.tt-diff-line.tt-diff-ctx')).toHaveCount(0);
      await expect(saveDiffModal.locator('.tt-diff-line.tt-diff-del')).toHaveCount(1);
      await expect(saveDiffModal.locator('.tt-diff-line.tt-diff-add')).toHaveCount(1);

      await saveDiffCtxSelect.selectOption('full');
      await expect(saveDiffModal.locator('.tt-diff-line.tt-diff-ctx')).toHaveCount(10);

      // Toggle Side-by-Side on wide desktop (1280px)
      await saveDiffModal.locator('.tt-diff-mode-switch').getByRole('button', { name: '並べて比較' }).click();
      await expect(saveDiffModal.locator('.tt-diff-view-sbs')).toBeVisible();
      await expect(saveDiffModal.locator('.tt-diff-sbs-header')).toContainText('変更前');
      await expect(saveDiffModal.locator('.tt-diff-sbs-header')).toContainText('変更後');
      await expect(saveDiffModal.locator('.tt-diff-view-sbs mark.tt-diff-inline-del').first()).toBeVisible();
      await expect(saveDiffModal.locator('.tt-diff-view-sbs mark.tt-diff-inline-add').first()).toBeVisible();

      // Direct save from Diff-before-Save modal
      await saveDiffModal.locator('.tt-save-diff-submit-btn').click();
      await expect(saveDiffModal).toBeHidden({ timeout: 15_000 });
      await expect(page.locator('.tt-toast')).toContainText('文書を保存しました', { timeout: 15_000 });
      await expect(page.locator('.tt-statusbar')).toContainText('r2', { timeout: 15_000 });

      // Confirm persisted r2 via API
      const savedApiRes = await api.request('GET', `/api/documents/${seededDoc.id}`);
      expect(savedApiRes.status).toBe(200);
      expect(savedApiRes.json.revision).toBe(2);
      expect(savedApiRes.json.title).toBe(updatedTitle);
      expect(savedApiRes.json.body).toContain('吾輩は黒猫である');

      // 2. Revision History (RevTabDiff) & 2-Revision Compare (RevTabCompare) with Side-by-Side, gutters, inline diff, and API context switching
      await page.locator('.tt-editor-toolbar').getByRole('button', { name: '履歴' }).click();
      const historyPanel = page.locator('.tt-history-panel');
      await expect(historyPanel).toBeVisible({ timeout: 15_000 });
      await expect(historyPanel.locator('.tt-rev-detail')).toBeVisible({ timeout: 15_000 });

      // Switch to 差分 tab: Side-by-Side persists from session, with gutters & inline highlights
      await historyPanel.locator('.tt-rev-tabs').getByRole('tab', { name: '差分' }).click();
      await expect(historyPanel.locator('.tt-diff-view-sbs')).toBeVisible({ timeout: 10_000 });
      await expect(historyPanel.locator('mark.tt-diff-inline-del').first()).toBeVisible();
      await expect(historyPanel.locator('mark.tt-diff-inline-add').first()).toBeVisible();

      // Switch to Unified tab button and verify gutters
      await historyPanel.locator('.tt-diff-mode-switch').getByRole('button', { name: '統合 (Unified)' }).click();
      await expect(historyPanel.locator('.tt-diff-view-unified')).toBeVisible();
      await expect(historyPanel.locator('.tt-diff-del .tt-diff-gutter-old')).toHaveText('6');

      // Switch to 2版比較 tab and exercise context query (0 vs 10)
      await historyPanel.locator('.tt-rev-tabs').getByRole('tab', { name: '2版比較' }).click();
      await expect(historyPanel.locator('.tt-compare-tab .tt-diff-view-unified')).toBeVisible({ timeout: 15_000 });
      const cmpCtxSelect = historyPanel.locator('.tt-compare-bar .tt-diff-context-select');
      await expect(cmpCtxSelect).toHaveValue('3');

      const [ctx0Res] = await Promise.all([
        page.waitForResponse((r) => r.url().includes('/revisions/compare') && r.url().includes('context=0') && r.status() === 200),
        cmpCtxSelect.selectOption('0'),
      ]);
      expect(ctx0Res.status()).toBe(200);
      await expect(historyPanel.locator('.tt-compare-tab .tt-diff-view-unified')).toBeVisible({ timeout: 10_000 });
      await expect(historyPanel.locator('.tt-compare-tab .tt-diff-line.tt-diff-del')).toHaveCount(1);
      await expect(historyPanel.locator('.tt-compare-tab .tt-diff-line.tt-diff-ctx')).toHaveCount(0);

      const [ctx10Res] = await Promise.all([
        page.waitForResponse((r) => r.url().includes('/revisions/compare') && r.url().includes('context=10') && r.status() === 200),
        cmpCtxSelect.selectOption('10'),
      ]);
      expect(ctx10Res.status()).toBe(200);
      await expect(historyPanel.locator('.tt-compare-tab .tt-diff-view-unified')).toBeVisible({ timeout: 10_000 });
      await expect(historyPanel.locator('.tt-compare-tab .tt-diff-line.tt-diff-ctx')).toHaveCount(10);

      // Verify Desktop Compact density forces Side-by-Side fallback to Unified with status note
      await historyPanel.locator('.tt-diff-mode-switch').getByRole('button', { name: '並べて比較' }).click();
      await expect(historyPanel.locator('.tt-compare-tab .tt-diff-view-sbs')).toBeVisible();
      await setDensity(page, 'コンパクト');
      await expect(historyPanel.locator('.tt-compare-tab .tt-diff-view-unified')).toBeVisible();
      await expect(historyPanel.locator('.tt-diff-mode-switch').getByRole('button', { name: '並べて比較' })).toBeDisabled();
      await expect(historyPanel.locator('.tt-diff-fallback-note')).toBeVisible();
      await setDensity(page, '自動');
      await expect(historyPanel.locator('.tt-compare-tab .tt-diff-view-sbs')).toBeVisible();

      // Close history panel
      await historyPanel.getByRole('button', { name: '閉じる' }).click();
      await expect(historyPanel).toBeHidden();

      // 3. Offline Diff-before-Save via Command Palette -> direct offline save -> 409 3-way merge inline highlight
      await desktopCtx.setOffline(true);
      await expect(page.locator('.tt-badge-offline')).toBeVisible({ timeout: 10_000 });
      const offlineLocalBody = editedBody.replace('吾輩は黒猫である。', '吾輩は茶猫である。');
      await setEditorBody(page, offlineLocalBody);

      // Open via Command Palette (Ctrl+Shift+P)
      await page.keyboard.press('Control+Shift+KeyP');
      const palInput = page.locator('#tt-command-palette-input');
      await expect(palInput).toBeVisible({ timeout: 10_000 });
      await palInput.fill('保存前の差分');
      const firstOpt = page.locator('#tt-palette-opt-0');
      await expect(firstOpt).toContainText('保存前の差分を確認');
      await firstOpt.click();

      await expect(saveDiffModal).toBeVisible({ timeout: 10_000 });
      await expect(saveDiffModal.locator('.tt-save-diff-lead')).toContainText('オフライン中');
      await expect(saveDiffModal.locator('.tt-save-diff-submit-btn')).toHaveText('この内容でオフライン保存');
      await saveDiffModal.locator('.tt-save-diff-submit-btn').click();
      await expect(saveDiffModal).toBeHidden({ timeout: 10_000 });
      await expect(page.locator('.tt-badge-pending')).toContainText('未同期 1件', { timeout: 10_000 });

      // Update server copy via API to create a genuine 409 conflict on the same Japanese paragraph
      const serverConflictBody = editedBody.replace('吾輩は黒猫である。', '吾輩は白猫である。');
      await api.updateDocument(seededDoc.id, {
        title: updatedTitle,
        body: serverConflictBody,
        format: 'markdown',
        folder: null,
        tags: [runTag],
      });

      // Reconnect online -> 409 conflict banner -> 3-way merge modal inline highlights
      await desktopCtx.setOffline(false);
      await expect(page.locator('.tt-conflict-banner')).toBeVisible({ timeout: 25_000 });
      await page.locator('.tt-conflict-banner').getByRole('button', { name: '3-way マージで解決' }).click();
      const mergeModal = page.locator('.tt-merge-modal');
      await expect(mergeModal).toBeVisible({ timeout: 15_000 });
      await expect(mergeModal.locator('.tt-merge-conflict-card')).toBeVisible({ timeout: 15_000 });
      await expect(mergeModal.locator('mark.tt-merge-inline-ours').first()).toBeVisible({ timeout: 10_000 });
      await expect(mergeModal.locator('mark.tt-merge-inline-theirs').first()).toBeVisible({ timeout: 10_000 });

      const oursMarks = await mergeModal.locator('mark.tt-merge-inline-ours').allTextContents();
      const theirsMarks = await mergeModal.locator('mark.tt-merge-inline-theirs').allTextContents();
      expect(oursMarks).toContain('茶');
      expect(theirsMarks).toContain('白');

      await mergeModal.getByRole('button', { name: 'ローカルを採用', exact: true }).click();
      await mergeModal.getByRole('button', { name: 'マージ結果を保存' }).click();
      await expect(page.locator('.tt-toast')).toContainText('3-way マージして保存しました', { timeout: 15_000 });
      await expect(mergeModal).toBeHidden({ timeout: 10_000 });

      // 4. Mobile narrow (360x640 & 320x568) auto-fallback to Unified + zero overflow + Standard 44px touch targets
      const mPage = await mobileCtx.newPage();
      const mErrors = attachErrorCollectors(mPage);
      await openApp(mPage);
      await loginOrRegisterShared(mPage, api, 'm53');

      const mDocItem = mPage.locator('.tt-doc-item').filter({ hasText: updatedTitle }).first();
      await expect(mDocItem).toBeVisible({ timeout: 15_000 });
      await mDocItem.click();
      await mPage.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });
      await setEditorBody(mPage, offlineLocalBody.replace('吾輩は茶猫である。', '吾輩は三毛猫である。'));

      // Open overflow menu ('その他') and tap '差分確認'
      await mPage.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' }).click();
      await mPage.locator('.tt-diff-before-save-btn').click();
      const mModal = mPage.locator('.tt-save-diff-modal');
      await expect(mModal).toBeVisible({ timeout: 10_000 });

      // Side-by-Side must be disabled and Unified active on 360px
      await expect(mModal.locator('.tt-diff-mode-switch').getByRole('button', { name: '並べて比較' })).toBeDisabled();
      await expect(mModal.locator('.tt-diff-view-unified')).toBeVisible();
      await expect(mModal.locator('.tt-diff-view-sbs')).toHaveCount(0);
      await expect(mModal.locator('mark.tt-diff-inline-del').first()).toBeVisible();
      await expect(mModal.locator('mark.tt-diff-inline-add').first()).toBeVisible();

      const metrics360 = await mPage.evaluate(() => {
        const card = document.querySelector('.tt-save-diff-modal');
        return {
          docScroll: document.documentElement.scrollWidth,
          docClient: document.documentElement.clientWidth,
          cardClient: card ? card.clientWidth : 0,
          cardScroll: card ? card.scrollWidth : 0,
        };
      });
      expect(metrics360.docScroll).toBeLessThanOrEqual(metrics360.docClient);
      expect(metrics360.cardClient).toBeGreaterThan(0);
      expect(metrics360.cardScroll).toBeLessThanOrEqual(metrics360.cardClient + 1);

      // Ultra-narrow 320x568 zero-overflow check
      await mPage.setViewportSize({ width: 320, height: 568 });
      await mPage.waitForTimeout(180);
      const metrics320 = await mPage.evaluate(() => {
        const card = document.querySelector('.tt-save-diff-modal');
        return {
          docScroll: document.documentElement.scrollWidth,
          docClient: document.documentElement.clientWidth,
          cardClient: card ? card.clientWidth : 0,
          cardScroll: card ? card.scrollWidth : 0,
        };
      });
      expect(metrics320.docScroll).toBeLessThanOrEqual(metrics320.docClient);
      expect(metrics320.cardClient).toBeGreaterThan(0);
      expect(metrics320.cardScroll).toBeLessThanOrEqual(metrics320.cardClient + 1);

      // Standard density 44px touch-target check on 360x640
      await mModal.locator('[data-modal-close="true"]').click();
      await expect(mModal).toBeHidden();
      await mPage.setViewportSize({ width: 360, height: 640 });
      await setDensity(mPage, '標準');
      await mPage.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' }).click();
      await mPage.locator('.tt-diff-before-save-btn').click();
      await expect(mModal).toBeVisible({ timeout: 10_000 });

      const stdMetrics = await mPage.evaluate(() => {
        const submit = document.querySelector('.tt-save-diff-submit-btn');
        const sel = document.querySelector('.tt-save-diff-modal .tt-diff-context-select');
        const seg = document.querySelector('.tt-save-diff-modal .tt-diff-mode-switch .tt-seg-btn');
        return {
          submitH: submit ? submit.getBoundingClientRect().height : 0,
          selectH: sel ? sel.getBoundingClientRect().height : 0,
          segH: seg ? seg.getBoundingClientRect().height : 0,
          docScroll: document.documentElement.scrollWidth,
          docClient: document.documentElement.clientWidth,
        };
      });
      expect(stdMetrics.submitH).toBeGreaterThanOrEqual(44);
      expect(stdMetrics.selectH).toBeGreaterThanOrEqual(44);
      expect(stdMetrics.segH).toBeGreaterThanOrEqual(44);
      expect(stdMetrics.docScroll).toBeLessThanOrEqual(stdMetrics.docClient);

      expect(errors.pageErrors).toEqual([]);
      expect(errors.consoleErrors).toEqual([]);
      expect(mErrors.pageErrors).toEqual([]);
      expect(mErrors.consoleErrors).toEqual([]);
    } finally {
      await desktopCtx.setOffline(false).catch(() => {});
      if (auth?.creds) {
        try {
          await api.login(auth.creds.username, auth.creds.password);
          for (const id of createdIds) {
            await api.softDeleteDocument(id).catch(() => {});
            await api.permanentDeleteDocument(id).catch(() => {});
          }
        } catch {
          // Best-effort cleanup
        }
      }
      await mobileCtx.close().catch(() => {});
      await desktopCtx.close().catch(() => {});
    }
  });
});
