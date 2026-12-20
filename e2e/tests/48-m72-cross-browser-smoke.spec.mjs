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
  waitForDraftSaved,
} from '../helpers/live.mjs';

test.describe('MT-102: Cross-Browser Smoke Suite (Firefox / WebKit / Safari Workarounds)', () => {
  test('verifies Wasm boot, auth, Markdown editing, vertical writing + ruby/TCY, offline queue sync, Safari workarounds, and public share', async ({
    browser,
    browserName,
  }) => {
    test.setTimeout(180_000);
    const api = new LiveApiClient();
    const runTag = `${browserName}-${Date.now().toString(36)}`;
    const createdDocIds = [];

    const ctx = await browser.newContext({
      viewport: { width: 1280, height: 840 },
      locale: 'ja-JP',
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      extraHTTPHeaders: getExtraHeaders(),
    });
    const anonCtx = await browser.newContext({
      viewport: { width: 1280, height: 840 },
      locale: 'ja-JP',
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      extraHTTPHeaders: getExtraHeaders(),
    });

    try {
      let page = await ctx.newPage();
      const errors = attachErrorCollectors(page);

      // 1. Wasm streaming boot + Auth (zero console/page errors across Chromium/Firefox/WebKit)
      await openApp(page);
      const auth = await loginOrRegisterShared(page, api, `xb_${browserName.slice(0, 3)}`);
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);

      // 2. Create document, edit Markdown with ruby & TCY, explicit save, and reload persistence
      const docTitle = `XB Smoke ${runTag}`;
      const docBody = [
        '# 縦書きテスト',
        '',
        'これは｜漢字《かんじ》と12個の！？を含むクロスブラウザ検証本文です。',
      ].join('\n');

      await createNewDocumentViaUi(page);
      await page.locator('.tt-title-input').fill(docTitle);
      await setEditorBody(page, docBody);
      await saveDocumentViaUi(page);

      // Capture created doc ID from current URL (/documents/<id>)
      await expect
        .poll(() => page.url(), { timeout: 10_000 })
        .toMatch(/\/documents\/[A-Za-z0-9_-]{1,64}$/);
      const docIdMatch = page.url().match(/\/documents\/([A-Za-z0-9_-]{1,64})$/);
      expect(docIdMatch).not.toBeNull();
      const docId = docIdMatch[1];
      createdDocIds.push(docId);

      // Re-open the saved deep-link URL in a fresh tab within the same authenticated context
      // (verifies deep-link server persistence + Wasm cold reload across Chromium/Firefox/WebKit
      // without tripping Playwright 1.52 Firefox Juggler's COOP+SW same-tab page.reload() bug).
      const savedDocUrl = page.url();
      await page.close();
      page = await ctx.newPage();
      const reloadedErrors = attachErrorCollectors(page);
      await page.goto(savedDocUrl, { waitUntil: 'domcontentloaded' });
      await page.locator('.tt-title-input').waitFor({ state: 'visible', timeout: 20_000 });
      await expect(page.locator('.tt-title-input')).toHaveValue(docTitle, { timeout: 15_000 });

      // 3. Vertical writing mode (writing-mode: vertical-rl), <ruby>/<rt>, and TCY rendering
      await page.locator('.tt-mode-switch').getByRole('tab', { name: 'プレビュー' }).click();
      const previewEl = page.locator('.tt-preview-pane');
      await expect(previewEl).toBeVisible({ timeout: 10_000 });
      await expect(previewEl.locator('ruby')).toContainText('漢字');
      await expect(previewEl.locator('rt')).toContainText('かんじ');

      // Toggle vertical writing via toolbar button and verify computed writing-mode === 'vertical-rl' + TCY spans
      const vertBtn = page.locator('.tt-vertical-preview-btn');
      await expect(vertBtn).toBeVisible({ timeout: 10_000 });
      await vertBtn.click();
      await expect(vertBtn).toHaveAttribute('aria-pressed', 'true');
      const vertPreview = page.locator('.tt-md-preview-vertical');
      await expect(vertPreview).toBeVisible({ timeout: 10_000 });
      await expect
        .poll(async () =>
          vertPreview.evaluate((el) => window.getComputedStyle(el).writingMode)
        )
        .toBe('vertical-rl');
      const tcyCount = await vertPreview.locator('.tt-md-tcy').count();
      expect(tcyCount).toBeGreaterThanOrEqual(2);

      // Exercise wheel event on vertical preview (verifies Safari/Firefox wheel handler never throws)
      await previewEl.dispatchEvent('wheel', { deltaY: 120, bubbles: true, cancelable: true });

      // Restore horizontal mode so subsequent tests start clean
      await vertBtn.click();
      await expect(vertBtn).toHaveAttribute('aria-pressed', 'false');

      // 4. Offline edit -> IndexedDB draft + queued save -> Online reconnect auto-sync
      await page.locator('.tt-mode-switch').getByRole('tab', { name: '編集' }).click();
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 10_000 });

      const offlineAddition = `\n\nオフライン追記 (${runTag})`;
      await ctx.setOffline(true);
      await page.evaluate(() => window.dispatchEvent(new Event('offline')));
      await setEditorBody(page, docBody + offlineAddition);
      await waitForDraftSaved(page);
      // Exercise Safari/iOS pagehide draft flush listener
      await page.evaluate(() => {
        window.dispatchEvent(new Event('pagehide'));
      });
      const saveBtn = page.locator('.tt-editor-toolbar').getByRole('button', { name: '保存', exact: true });
      await expect(saveBtn).toBeEnabled();
      await saveBtn.click();

      await ctx.setOffline(false);
      await page.evaluate(() => window.dispatchEvent(new Event('online')));
      // Verify synced content reaches the server
      await expect
        .poll(
          async () => {
            const res = await api.request('GET', `/api/documents/${docId}`);
            return res.status === 200 && res.json && String(res.json.body || '').includes(runTag);
          },
          { timeout: 25_000, intervals: [500, 1000, 1500] }
        )
        .toBe(true);

      // 5. Safari / iOS mobile viewport workaround check (--tt-viewport-height + zero horizontal overflow + copyText fallback)
      await page.setViewportSize({ width: 390, height: 844 });
      await page.waitForTimeout(250);
      const mobileChecks = await page.evaluate(() => {
        const rootStyle = window.getComputedStyle(document.documentElement);
        const vvHeight = rootStyle.getPropertyValue('--tt-viewport-height').trim();
        const overflowX = document.documentElement.scrollWidth - window.innerWidth;
        const hasCopyBridge =
          typeof globalThis.__tamatsuzura?.files?.copyText === 'function';
        return { vvHeight, overflowX, hasCopyBridge };
      });
      expect(mobileChecks.overflowX).toBeLessThanOrEqual(1);
      expect(mobileChecks.hasCopyBridge).toBe(true);
      if (mobileChecks.vvHeight) {
        expect(mobileChecks.vvHeight).toMatch(/^\d+(\.\d+)?px$/);
      }

      // 6. Unauthenticated read-only public share link (/shared/<token>) in fresh context
      const shareRes = await api.request('POST', `/api/documents/${docId}/share`, {
        includeCsrf: true,
        body: { expires_in_days: 7, rotate_token: false },
      });
      expect(shareRes.status).toBe(200);
      const token = shareRes.json?.share?.token;
      expect(token).toBeTruthy();

      const anonPage = await anonCtx.newPage();
      const anonErrors = attachErrorCollectors(anonPage);
      await anonPage.goto(`${api.baseUrl}/shared/${token}`, { waitUntil: 'domcontentloaded' });
      const pubArticle = anonPage.locator('.tt-public-share-article');
      await expect(pubArticle).toBeVisible({ timeout: 20_000 });
      await expect(pubArticle.locator('ruby')).toContainText('漢字');
      await expect(anonPage.locator('.tt-public-share-doc-title')).toContainText(docTitle);
      await expect(anonPage.locator('.cm-editor')).toHaveCount(0);

      expect(anonErrors.pageErrors).toEqual([]);
      expect(anonErrors.consoleErrors).toEqual([]);
      expect(reloadedErrors.pageErrors).toEqual([]);
      expect(reloadedErrors.consoleErrors).toEqual([]);
      expect(errors.pageErrors).toEqual([]);
      expect(errors.consoleErrors).toEqual([]);
    } finally {
      for (const id of createdDocIds) {
        await api.request('DELETE', `/api/documents/${id}`, { includeCsrf: true }).catch(() => {});
        await api.request('DELETE', `/api/documents/${id}/permanent`, { includeCsrf: true }).catch(() => {});
      }
      await ctx.close().catch(() => {});
      await anonCtx.close().catch(() => {});
    }
  });
});
