import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
} from '../helpers/live.mjs';

test.describe('MT-125: Prune past revisions to reduce storage usage (M93)', () => {
  test('prunes old revisions from Account storage breakdown and Revision History panel with dry-run estimate, named snapshot warning, reduced usage, and intact remaining history', async ({ browser }) => {
    test.setTimeout(180_000);
    const api = new LiveApiClient();
    const runTag = Date.now().toString(36);
    const createdDocIds = [];

    const ctx = await browser.newContext({
      viewport: { width: 1280, height: 860 },
      locale: 'ja-JP',
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      extraHTTPHeaders: getExtraHeaders(),
    });

    try {
      const page = await ctx.newPage();
      const errors = attachErrorCollectors(page);
      const pruneRequests = [];
      page.on('request', (req) => {
        if (req.url().includes('/revisions/prune')) {
          pruneRequests.push(req.url());
        }
      });

      await openApp(page);
      const auth = await loginOrRegisterShared(page, api, 'm93');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);

      // 1. Seed a document with 5 revisions (r1 has a large 45 KiB body, r2 has a named snapshot, r5 is short)
      const docTitle = `M93履歴削減テスト ${runTag}`;
      const doc = await api.createDocument({
        title: docTitle,
        body: 'あ'.repeat(15_000) + '\n',
        format: 'markdown',
      });
      createdDocIds.push(doc.id);

      const updates = [
        { rev: 2, body: 'v2 ' + 'い'.repeat(12_000) + '\n', label: '第一稿' },
        { rev: 3, body: 'v3 中間版\nline 2\n', label: null },
        { rev: 4, body: 'v4 改訂版\nline 2\nline 3\n', label: '改訂前' },
        { rev: 5, body: 'v5 最新短縮版\n', label: null },
      ];
      for (const u of updates) {
        const res = await api.request('PUT', `/api/documents/${encodeURIComponent(doc.id)}`, {
          includeCsrf: true,
          body: {
            title: docTitle,
            body: u.body,
            format: 'markdown',
            folder: null,
            tags: [],
            base_revision: u.rev - 1,
            snapshot_label: u.label,
          },
        });
        expect(res.status).toBe(200);
      }

      // 2. Normal reload & opening Settings > Account must NOT trigger any /revisions/prune requests
      pruneRequests.length = 0;
      await page.reload({ waitUntil: 'domcontentloaded' });
      await expect(page.locator('.tt-shell')).toBeVisible({ timeout: 15_000 });
      await page.locator('.tt-user-pill-btn').click();
      const accModal = page.locator('.tt-settings-modal-account');
      await expect(accModal).toBeVisible({ timeout: 10_000 });
      expect(pruneRequests).toEqual([]);

      // 3. Expand per-document storage breakdown and launch Prune modal directly from the document row
      const beforeSummaryRes = await api.request('GET', '/api/me/storage-usage');
      expect(beforeSummaryRes.status).toBe(200);
      const beforeSummaryJson = beforeSummaryRes.json;

      const [beforeUsageRes] = await Promise.all([
        page.waitForResponse(
          (res) =>
            res.request().method() === 'GET' &&
            res.url().includes('/api/me/storage-usage/documents') &&
            res.status() === 200
        ),
        accModal.locator('.tt-doc-storage-toggle-btn').click(),
      ]);
      const beforeUsageJson = await beforeUsageRes.json();
      const targetBefore = beforeUsageJson.documents.find((d) => d.id === doc.id);
      expect(targetBefore).toBeTruthy();
      expect(targetBefore.storage_bytes).toBeGreaterThan(80_000);

      const targetRow = accModal.locator('.tt-doc-storage-item', { hasText: docTitle });
      const pruneRowBtn = targetRow.locator('.tt-doc-storage-prune-btn');
      await expect(pruneRowBtn).toBeVisible();

      await Promise.all([
        page.waitForResponse(
          (res) =>
            res.request().method() === 'POST' &&
            res.url().includes('/revisions/prune') &&
            res.status() === 200
        ),
        pruneRowBtn.click(),
      ]);

      const pruneModal = page.locator('.tt-prune-revisions-modal');
      await expect(pruneModal).toBeVisible({ timeout: 10_000 });
      // Default keep_latest=1 previews deleting 4 revisions including 2 named snapshots
      await expect(pruneModal.locator('.tt-prune-preview-summary')).toContainText('削除対象: 4 版');
      await expect(pruneModal.locator('.tt-prune-named-warning')).toContainText('2 件');

      // 4. Switch to custom keep_latest=3 (keeps r3..r5, deletes r1..r2 with 1 named snapshot)
      await pruneModal.locator('.tt-prune-custom-input').fill('3');
      await Promise.all([
        page.waitForResponse(
          (res) =>
            res.request().method() === 'POST' &&
            res.url().includes('/revisions/prune') &&
            res.status() === 200
        ),
        pruneModal.locator('.tt-prune-custom-apply-btn').click(),
      ]);
      await expect(pruneModal.locator('.tt-prune-preview-summary')).toContainText('削除対象: 2 版');
      await expect(pruneModal.locator('.tt-prune-preview-summary')).toContainText('r3〜r5');
      await expect(pruneModal.locator('.tt-prune-named-warning')).toContainText('1 件');

      // 5. Confirm prune -> returns to Account settings and refreshes storage breakdown with much smaller bytes
      const [afterUsageRes] = await Promise.all([
        page.waitForResponse(
          (res) =>
            res.request().method() === 'GET' &&
            res.url().includes('/api/me/storage-usage/documents') &&
            res.status() === 200
        ),
        pruneModal.locator('.tt-prune-confirm-btn').click(),
      ]);
      await expect(pruneModal).toBeHidden({ timeout: 10_000 });
      await expect(accModal).toBeVisible({ timeout: 10_000 });

      const afterUsageJson = await afterUsageRes.json();
      const targetAfter = afterUsageJson.documents.find((d) => d.id === doc.id);
      expect(targetAfter).toBeTruthy();
      expect(targetAfter.storage_bytes).toBeLessThan(targetBefore.storage_bytes - 70_000);
      expect(afterUsageJson.total_storage_bytes).toBeLessThan(beforeUsageJson.total_storage_bytes - 70_000);

      const afterSummaryRes = await api.request('GET', '/api/me/storage-usage');
      expect(afterSummaryRes.status).toBe(200);
      expect(afterSummaryRes.json.total_bytes).toBeLessThan(beforeSummaryJson.total_bytes - 70_000);

      // 6. Jump to document, open Revision History panel, verify r3..r5 remain viewable, then delete older than r4
      await accModal.locator('.tt-doc-storage-item-btn', { hasText: docTitle }).click();
      await expect(accModal).toBeHidden({ timeout: 10_000 });
      await expect(page.locator('.tt-title-input')).toHaveValue(docTitle, { timeout: 15_000 });

      await page.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' }).click();
      const overflowPanel = page.locator('.tt-editor-toolbar .tt-overflow-panel.tt-overflow-open');
      await expect(overflowPanel).toBeVisible();
      await Promise.all([
        page.waitForResponse(
          (res) =>
            res.request().method() === 'GET' &&
            res.url().includes(`/api/documents/${encodeURIComponent(doc.id)}/revisions`) &&
            res.status() === 200
        ),
        overflowPanel.getByRole('button', { name: '履歴' }).click(),
      ]);

      const historyPanel = page.locator('.tt-history-panel');
      await expect(historyPanel).toBeVisible({ timeout: 10_000 });
      await expect(historyPanel.locator('.tt-history-prune-btn')).toBeVisible();
      await expect(historyPanel.locator('.tt-rev-item')).toHaveCount(3);

      // Select r3 (pruned base revision) and verify its body still reconstructs cleanly
      const r3Row = historyPanel.locator('.tt-rev-item', { hasText: 'r3' }).first();
      await r3Row.locator('.tt-rev-select-btn').click();
      await expect(historyPanel.locator('.tt-rev-body-pre')).toContainText('v3 中間版', { timeout: 10_000 });
      // r3 is the oldest remaining revision -> no "Delete older" button on r3
      await expect(historyPanel.locator('.tt-rev-prune-before-btn')).toHaveCount(0);

      // Select r4 -> click "この版より前を削除" -> deletes r3
      const r4Row = historyPanel.locator('.tt-rev-item', { hasText: 'r4' }).first();
      await r4Row.locator('.tt-rev-select-btn').click();
      await expect(historyPanel.locator('.tt-rev-body-pre')).toContainText('v4 改訂版', { timeout: 10_000 });

      await Promise.all([
        page.waitForResponse(
          (res) =>
            res.request().method() === 'POST' &&
            res.url().includes('/revisions/prune') &&
            res.status() === 200
        ),
        historyPanel.locator('.tt-rev-prune-before-btn').click(),
      ]);
      await expect(pruneModal).toBeVisible({ timeout: 10_000 });
      await expect(pruneModal.locator('.tt-prune-preview-summary')).toContainText('削除対象: 1 版');
      await expect(pruneModal.locator('.tt-prune-preview-summary')).toContainText('r4〜r5');

      await Promise.all([
        page.waitForResponse(
          (res) =>
            res.request().method() === 'GET' &&
            res.url().includes(`/api/documents/${encodeURIComponent(doc.id)}/revisions`) &&
            res.status() === 200
        ),
        pruneModal.locator('.tt-prune-confirm-btn').click(),
      ]);
      await expect(pruneModal).toBeHidden({ timeout: 10_000 });
      await expect(historyPanel.locator('.tt-rev-item')).toHaveCount(2, { timeout: 10_000 });

      // 7. Close history, edit and save after pruning -> monotonic revision r6, then 2-revision compare (r4 vs r6) and restore (r4 -> r7)
      await historyPanel.getByRole('button', { name: '閉じる' }).click();
      await expect(historyPanel).toBeHidden({ timeout: 10_000 });

      const cmContent = page.locator('.tt-cm-pane .cm-content');
      await expect(cmContent).toBeVisible({ timeout: 10_000 });
      await cmContent.click();
      await page.keyboard.press('Control+End');
      await page.keyboard.type('\nv6 追記テスト\n');
      const [saveRes] = await Promise.all([
        page.waitForResponse(
          (res) =>
            res.request().method() === 'PUT' &&
            res.url().includes(`/api/documents/${encodeURIComponent(doc.id)}`) &&
            !res.url().includes('/revisions') &&
            res.status() === 200
        ),
        page.locator('.tt-editor-toolbar').getByRole('button', { name: '保存' }).click(),
      ]);
      const savedDoc = await saveRes.json();
      expect(savedDoc.revision).toBe(6);

      // Re-open history panel -> 3 revisions (r6, r5, r4)
      await page.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' }).click();
      await expect(overflowPanel).toBeVisible();
      await Promise.all([
        page.waitForResponse(
          (res) =>
            res.request().method() === 'GET' &&
            res.url().includes(`/api/documents/${encodeURIComponent(doc.id)}/revisions`) &&
            res.status() === 200
        ),
        overflowPanel.getByRole('button', { name: '履歴' }).click(),
      ]);
      await expect(historyPanel).toBeVisible({ timeout: 10_000 });
      await expect(historyPanel.locator('.tt-rev-item')).toHaveCount(3, { timeout: 10_000 });
      await expect(historyPanel.locator('.tt-rev-item').first()).toContainText('r6');

      // Select r4 and compare r4 vs r6
      const r4RowAfter = historyPanel.locator('.tt-rev-item', { hasText: 'r4' }).first();
      await r4RowAfter.locator('.tt-rev-select-btn').click();
      await expect(historyPanel.locator('.tt-rev-body-pre')).toContainText('v4 改訂版', { timeout: 10_000 });

      await historyPanel.getByRole('tab', { name: '2版比較' }).click();
      const compareSelects = historyPanel.locator('.tt-compare-bar select.tt-select');
      await compareSelects.nth(0).selectOption('4');
      await compareSelects.nth(1).selectOption('6');
      await Promise.all([
        page.waitForResponse(
          (res) =>
            res.request().method() === 'GET' &&
            res.url().includes(`/api/documents/${encodeURIComponent(doc.id)}/revisions/compare`) &&
            res.status() === 200
        ),
        historyPanel.getByRole('button', { name: '比較する' }).click(),
      ]);
      await expect(historyPanel.locator('.tt-compare-meta')).toContainText('r4', { timeout: 10_000 });
      await expect(historyPanel.locator('.tt-compare-tab')).toContainText('v6 追記テスト', { timeout: 10_000 });

      // Restore r4 -> creates monotonic r7 with v4 body
      await historyPanel.locator('.tt-rev-restore-btn').click();
      const restoreConfirmDialog = page.getByRole('dialog', { name: '過去のリビジョンへ復元しますか？' });
      await expect(restoreConfirmDialog).toBeVisible({ timeout: 10_000 });
      const [restoreRes] = await Promise.all([
        page.waitForResponse(
          (res) =>
            res.request().method() === 'POST' &&
            res.url().includes(`/api/documents/${encodeURIComponent(doc.id)}/revisions/4/restore`) &&
            res.status() === 200
        ),
        restoreConfirmDialog.locator('.tt-modal-actions .tt-btn-primary').click(),
      ]);
      const restoredDoc = await restoreRes.json();
      expect(restoredDoc.revision).toBe(7);
      expect(restoredDoc.body).toContain('v4 改訂版');
      if (await historyPanel.isVisible()) {
        await historyPanel.getByRole('button', { name: '閉じる' }).click();
        await expect(historyPanel).toBeHidden({ timeout: 10_000 });
      }
      await expect(cmContent).toContainText('v4 改訂版', { timeout: 10_000 });

      expect(errors.consoleErrors).toEqual([]);
      expect(errors.pageErrors).toEqual([]);
    } finally {
      for (const docId of createdDocIds) {
        await api.request('DELETE', `/api/documents/${encodeURIComponent(docId)}`, { includeCsrf: true }).catch(() => {});
        await api.request('DELETE', `/api/documents/${encodeURIComponent(docId)}/permanent`, { includeCsrf: true }).catch(() => {});
      }
      await ctx.close();
    }
  });
});
