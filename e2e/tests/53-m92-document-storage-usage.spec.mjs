import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
} from '../helpers/live.mjs';

test.describe('MT-124: On-demand per-document storage usage (incl. past revisions) (M92)', () => {
  test('never auto-fetches on boot/settings open, ranks revision-heavy docs first on demand, filters by status, and jumps to document', async ({ browser }) => {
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
      const docUsageRequests = [];
      page.on('request', (req) => {
        if (req.url().includes('/api/me/storage-usage/documents')) {
          docUsageRequests.push(req.url());
        }
      });

      await openApp(page);
      const auth = await loginOrRegisterShared(page, api, 'm92');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);

      // 1. Create a document with a large initial revision (40 KiB), then shrink current body to 10 B
      //    so past revision history dominates total storage_bytes.
      const historyDocTitle = `M92履歴大文書 ${runTag}`;
      const historyDoc = await api.createDocument({
        title: historyDocTitle,
        body: 'あ'.repeat(15_000),
        format: 'markdown',
        folder: `m92-folder-${runTag}`,
      });
      createdDocIds.push(historyDoc.id);

      const shrinkRes = await api.request('PUT', `/api/documents/${encodeURIComponent(historyDoc.id)}`, {
        includeCsrf: true,
        body: {
          title: historyDocTitle,
          body: '短い本文',
          format: 'markdown',
          folder: `m92-folder-${runTag}`,
          tags: [],
          base_revision: 1,
        },
      });
      expect(shrinkRes.status).toBe(200);

      // 2. Create a medium trashed document (8 KiB) and a tiny active document
      const trashedDocTitle = `M92ゴミ箱中文書 ${runTag}`;
      const trashedDoc = await api.createDocument({
        title: trashedDocTitle,
        body: 'b'.repeat(8_192),
        format: 'plain_text',
      });
      createdDocIds.push(trashedDoc.id);
      const softDelRes = await api.request('DELETE', `/api/documents/${encodeURIComponent(trashedDoc.id)}`, {
        includeCsrf: true,
      });
      expect(softDelRes.status).toBe(200);

      const smallDocTitle = `M92小文書 ${runTag}`;
      const smallDoc = await api.createDocument({
        title: smallDocTitle,
        body: 'tiny',
        format: 'markdown',
      });
      createdDocIds.push(smallDoc.id);

      // 3. Reload app and open Settings > Account tab: MUST NOT auto-fetch /api/me/storage-usage/documents
      docUsageRequests.length = 0;
      await page.reload({ waitUntil: 'domcontentloaded' });
      await expect(page.locator('.tt-shell')).toBeVisible({ timeout: 15_000 });
      await page.locator('.tt-user-pill-btn').click();
      const accModal = page.locator('.tt-settings-modal-account');
      await expect(accModal).toBeVisible({ timeout: 10_000 });
      await expect(accModal.locator('.tt-account-storage-section')).toContainText('サーバ保存容量', { timeout: 10_000 });

      const toggleBtn = accModal.locator('.tt-doc-storage-toggle-btn');
      await expect(toggleBtn).toBeVisible();
      await expect(toggleBtn).toHaveAttribute('aria-expanded', 'false');
      expect(docUsageRequests).toEqual([]);

      // 4. Expand on-demand breakdown -> fetches GET /api/me/storage-usage/documents?status=all...
      const [allResp] = await Promise.all([
        page.waitForResponse(
          (res) =>
            res.request().method() === 'GET' &&
            res.url().includes('/api/me/storage-usage/documents') &&
            res.status() === 200
        ),
        toggleBtn.click(),
      ]);
      const allJson = await allResp.json();
      expect(allJson.documents.length).toBeGreaterThanOrEqual(3);
      expect(allJson.documents[0].id).toBe(historyDoc.id);
      expect(allJson.documents[0].revision).toBe(2);
      expect(allJson.documents[0].history_bytes).toBeGreaterThan(40_000);
      expect(allJson.documents[0].current_bytes).toBeLessThan(100);

      await expect(toggleBtn).toHaveAttribute('aria-expanded', 'true');
      const list = accModal.locator('.tt-doc-storage-list');
      await expect(list).toBeVisible({ timeout: 10_000 });
      const firstItem = list.locator('.tt-doc-storage-item').first();
      await expect(firstItem).toContainText(historyDocTitle);
      await expect(firstItem).toContainText('2 リビジョン');
      await expect(firstItem).toContainText('過去リビジョン等');

      const trashedItem = list.locator('.tt-doc-storage-item', { hasText: trashedDocTitle });
      await expect(trashedItem).toBeVisible();
      await expect(trashedItem.locator('.tt-doc-storage-badge-trash')).toContainText('ゴミ箱');

      // 5. Switch status filter to Trashed
      const filters = accModal.locator('.tt-doc-storage-filters');
      await Promise.all([
        page.waitForResponse(
          (res) =>
            res.request().method() === 'GET' &&
            res.url().includes('/api/me/storage-usage/documents') &&
            res.url().includes('status=trashed') &&
            res.status() === 200
        ),
        filters.getByRole('button', { name: 'ゴミ箱', exact: true }).click(),
      ]);
      await expect(list).toContainText(trashedDocTitle, { timeout: 10_000 });
      await expect(list).not.toContainText(historyDocTitle);

      // 6. Switch back to Active and click historyDoc to jump directly to it
      await Promise.all([
        page.waitForResponse(
          (res) =>
            res.request().method() === 'GET' &&
            res.url().includes('/api/me/storage-usage/documents') &&
            res.url().includes('status=active') &&
            res.status() === 200
        ),
        filters.getByRole('button', { name: '稼働中', exact: true }).click(),
      ]);
      const historyBtn = list.locator('.tt-doc-storage-item-btn', { hasText: historyDocTitle });
      await expect(historyBtn).toBeVisible({ timeout: 10_000 });
      await historyBtn.click();

      await expect(accModal).toBeHidden({ timeout: 10_000 });
      await expect(page.locator('.tt-title-input')).toHaveValue(historyDocTitle, { timeout: 15_000 });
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
