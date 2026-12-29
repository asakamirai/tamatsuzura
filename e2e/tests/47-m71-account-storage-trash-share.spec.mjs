import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getExtraHeaders,
  loginOrRegisterShared,
  loginViaUi,
  makeTestUser,
  openApp,
  registerViaUi,
} from '../helpers/live.mjs';

async function openEditorOverflowAndClickShare(page) {
  const editorToolbar = page.locator('.tt-editor-toolbar');
  const shareBtn = page.locator('.tt-toolbar-share-btn');
  if (!(await shareBtn.isVisible().catch(() => false))) {
    await editorToolbar.getByRole('button', { name: 'その他' }).click();
    await expect(shareBtn).toBeVisible({ timeout: 10_000 });
  }
  await shareBtn.click();
  await expect(page.locator('.tt-share-modal')).toBeVisible({ timeout: 10_000 });
}

test.describe('MT-98..MT-100: Storage Usage, Trash Retention, Active Sessions, Account Deletion & Public Share Links (M71)', () => {
  test('verifies M71 Phases 1-3 end-to-end across authenticated owner and unauthenticated public viewer', async ({ browser }) => {
    test.setTimeout(240_000);
    const api = new LiveApiClient();
    const runTag = Date.now().toString(36);
    const createdDocIds = [];
    let origRetention = null;
    let restoreRetentionNeeded = false;

    const ownerCtx = await browser.newContext({
      viewport: { width: 1280, height: 860 },
      locale: 'ja-JP',
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      extraHTTPHeaders: getExtraHeaders(),
    });
    const anonCtx = await browser.newContext({
      viewport: { width: 1280, height: 860 },
      locale: 'ja-JP',
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      extraHTTPHeaders: getExtraHeaders(),
    });

    try {
      const page = await ownerCtx.newPage();
      const errors = attachErrorCollectors(page);
      await openApp(page);
      const auth = await loginOrRegisterShared(page, api, 'm71');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);

      const initUsageRes = await api.request('GET', '/api/me/storage-usage');
      expect(initUsageRes.status).toBe(200);
      const initUsage = initUsageRes.json || {};
      origRetention = initUsage.trash_retention_days ?? null;

      // ------------------------------------------------------------------
      // 1. M71 Phase 1 (MT-98): Storage usage & trash retention setting + remaining days badge
      // ------------------------------------------------------------------
      const shareDocTitle = `M71公開共有テスト ${runTag}`;
      const shareDoc = await api.createDocument({
        title: shareDocTitle,
        body: '# 第一章\n\nこれは｜漢字《かんじ》を含む読み取り専用公開テストです。',
        format: 'markdown',
        folder: `m71-private-${runTag}`,
        tags: [`m71secret${runTag}`],
      });
      createdDocIds.push(shareDoc.id);

      const trashDoc = await api.createDocument({
        title: `M71ゴミ箱保持テスト ${runTag}`,
        body: 'ゴミ箱保持期限バッジ確認用の文書です。',
        format: 'markdown',
      });
      createdDocIds.push(trashDoc.id);

      await page.locator('.tt-user-pill-btn').click();
      const accModal = page.locator('.tt-settings-modal-account');
      await expect(accModal).toBeVisible({ timeout: 10_000 });
      await expect(accModal.locator('.tt-account-storage-section')).toBeVisible({ timeout: 10_000 });
      await expect(accModal.locator('.tt-account-storage-section')).toContainText('件');
      await expect(accModal.locator('.tt-account-trash-section')).toBeVisible();

      // Set trash retention to 30 days and save (verifying canonical PUT /api/me/trash-retention & TrashRetentionResponse)
      await accModal.locator('.tt-trash-ret-presets').getByRole('button', { name: '30日', exact: true }).click();
      const [retResp] = await Promise.all([
        page.waitForResponse(
          (res) =>
            res.request().method() === 'PUT' &&
            res.url().includes('/api/me/trash-retention') &&
            res.status() === 200
        ),
        accModal.locator('.tt-trash-ret-save-btn').click(),
      ]);
      const retJson = await retResp.json();
      expect(retJson.trash_retention_days).toBe(30);
      expect(typeof retJson.purged_count).toBe('number');
      expect(retJson.purged_count).toBeGreaterThanOrEqual(0);
      await expect(page.locator('.tt-toast')).toContainText('30 日後に設定しました', { timeout: 10_000 });
      restoreRetentionNeeded = true;

      // Close Account Settings modal
      await accModal.getByRole('button', { name: '閉じる', exact: true }).click();
      await expect(accModal).toBeHidden({ timeout: 10_000 });

      // Soft delete trashDoc via API, switch to Trash filter in UI, verify remaining-days badge
      const softRes = await api.request('DELETE', `/api/documents/${encodeURIComponent(trashDoc.id)}`, { includeCsrf: true });
      expect(softRes.status).toBe(200);
      await page.reload({ waitUntil: 'domcontentloaded' });
      await expect(page.locator('.tt-shell')).toBeVisible({ timeout: 15_000 });
      await page.locator('.tt-sidebar').getByRole('tab', { name: 'ゴミ箱' }).click();
      await expect(page.locator('.tt-doc-list')).toContainText(trashDoc.title, { timeout: 10_000 });
      await expect(page.locator('.tt-doc-list')).toContainText(/あと\d+日/, { timeout: 10_000 });

      // Switch back to active docs and open shareDoc
      await page.locator('.tt-sidebar').getByRole('tab', { name: '文書' }).click();
      await page.goto(new URL(`/documents/${shareDoc.id}`, page.url()).toString(), { waitUntil: 'domcontentloaded' });
      await expect(page.locator('.cm-content')).toBeVisible({ timeout: 15_000 });

      // ------------------------------------------------------------------
      // 2. M71 Phase 3 (MT-100): Read-only public share link create, passcode unlock,
      //    vertical writing toggle, rotate token, and stop sharing
      // ------------------------------------------------------------------
      await openEditorOverflowAndClickShare(page);
      const shareModal = page.locator('.tt-share-modal');
      await expect(shareModal.locator('.tt-share-loading')).toBeHidden({ timeout: 10_000 });

      await shareModal.locator('.tt-share-expiry-group').getByRole('button', { name: '7日間', exact: true }).click();
      await shareModal.locator('#tt-share-passcode-input').fill('m71-e2e-pass');
      await shareModal.locator('.tt-share-submit-btn').click();
      await expect(shareModal.locator('#tt-share-url-input')).toBeVisible({ timeout: 10_000 });
      const shareUrl1 = await shareModal.locator('#tt-share-url-input').inputValue();
      expect(shareUrl1).toContain('/shared/');

      // Open shareUrl1 in an unauthenticated browser context
      const pubPage = await anonCtx.newPage();
      const pubErrors = attachErrorCollectors(pubPage);
      await pubPage.goto(shareUrl1, { waitUntil: 'domcontentloaded' });
      await expect(pubPage.locator('.tt-public-passcode-card')).toBeVisible({ timeout: 15_000 });
      await expect(pubPage.locator('.tt-sidebar')).toHaveCount(0);
      await expect(pubPage.locator('.cm-content')).toHaveCount(0);

      // M89: Verify public share header brand icon loads cleanly under /shared/<token>
      await expect
        .poll(
          async () =>
            pubPage.evaluate(() => {
              const img = document.querySelector('.tt-public-share-header .tt-header-brand-icon');
              return Boolean(img && img.complete && img.naturalWidth > 0);
            }),
          { timeout: 10_000 },
        )
        .toBe(true);

      // Wrong passcode -> inline error
      await pubPage.locator('#tt-public-passcode-input').fill('wrong-e2e-pass');
      await pubPage.locator('.tt-public-unlock-submit').click();
      await expect(pubPage.locator('.tt-public-passcode-error')).toBeVisible({ timeout: 10_000 });

      // Correct passcode -> read-only rendered Markdown with ruby, no editor/private metadata
      await pubPage.locator('#tt-public-passcode-input').fill('m71-e2e-pass');
      await pubPage.locator('.tt-public-unlock-submit').click();
      await expect(pubPage.locator('.tt-public-share-article')).toBeVisible({ timeout: 15_000 });
      await expect(pubPage.locator('.tt-public-share-doc-title')).toContainText(shareDocTitle);
      await expect(pubPage.locator('.tt-public-share-preview ruby')).toContainText('漢字');
      await expect(pubPage.locator('textarea')).toHaveCount(0);
      await expect(pubPage.locator('.cm-content')).toHaveCount(0);
      await expect(pubPage.locator('body')).not.toContainText(`m71-private-${runTag}`);
      await expect(pubPage.locator('body')).not.toContainText(`m71secret${runTag}`);
      await expect(pubPage).toHaveTitle(new RegExp(shareDocTitle));

      // Toggle horizontal <-> vertical writing direction in public viewer and assert computed CSS writing-mode
      await pubPage.locator('.tt-public-writing-btn').click();
      const vertPreview = pubPage.locator('.tt-public-share-article-vertical .tt-public-share-preview');
      await expect(vertPreview).toBeVisible({ timeout: 10_000 });
      const vertWritingMode = await vertPreview.evaluate((el) => getComputedStyle(el).writingMode);
      expect(vertWritingMode).toBe('vertical-rl');

      // Open public display settings modal -> verify reader-only controls (no version-info / auth sync buttons)
      await pubPage.locator('.tt-public-share-header').getByRole('button', { name: '表示', exact: true }).click();
      const pubDispModal = pubPage.locator('.tt-settings-modal');
      await expect(pubDispModal).toBeVisible({ timeout: 10_000 });
      await expect(pubDispModal.locator('.tt-settings-tabs')).toHaveCount(0);
      await expect(pubDispModal.locator('.tt-version-trigger-btn')).toHaveCount(0);
      await expect(pubDispModal.locator('.tt-display-sync-group')).toHaveCount(0);
      await pubDispModal.locator('[data-modal-close="true"]').click();
      await expect(pubDispModal).toBeHidden({ timeout: 5_000 });

      await pubPage.locator('.tt-public-writing-btn').click();
      await expect(pubPage.locator('.tt-public-share-article-vertical')).toHaveCount(0);
      const horizWritingMode = await pubPage
        .locator('.tt-public-share-preview')
        .evaluate((el) => getComputedStyle(el).writingMode);
      expect(horizWritingMode).toBe('horizontal-tb');

      // Owner rotates link -> old link becomes 404 not-found, new link still asks for passcode
      await shareModal.locator('.tt-share-rotate-btn').click();
      await shareModal.locator('.tt-share-rotate-confirm-btn').click();
      await expect
        .poll(async () => shareModal.locator('#tt-share-url-input').inputValue(), { timeout: 10_000 })
        .not.toBe(shareUrl1);
      const shareUrl2 = await shareModal.locator('#tt-share-url-input').inputValue();
      expect(shareUrl2).toContain('/shared/');

      await pubPage.goto(shareUrl1, { waitUntil: 'domcontentloaded' });
      await expect(pubPage.locator('.tt-public-share-notfound')).toBeVisible({ timeout: 15_000 });

      await pubPage.goto(shareUrl2, { waitUntil: 'domcontentloaded' });
      await expect(pubPage.locator('.tt-public-passcode-card')).toBeVisible({ timeout: 15_000 });

      // Owner stops sharing -> new link becomes 404 not-found
      await shareModal.locator('.tt-share-stop-btn').click();
      await shareModal.locator('.tt-share-stop-confirm-btn').click();
      await expect(shareModal.locator('#tt-share-url-input')).toHaveCount(0, { timeout: 10_000 });

      await pubPage.goto(shareUrl2, { waitUntil: 'domcontentloaded' });
      await expect(pubPage.locator('.tt-public-share-notfound')).toBeVisible({ timeout: 15_000 });

      // Escape key closes the Share modal via data-modal-close="true"
      await page.keyboard.press('Escape');
      await expect(shareModal).toBeHidden({ timeout: 10_000 });

      expect(pubErrors.pageErrors, `Public viewer page errors: ${pubErrors.pageErrors.join('\n')}`).toEqual([]);
      expect(pubErrors.consoleErrors, `Public viewer console errors: ${pubErrors.consoleErrors.join('\n')}`).toEqual([]);

      // ------------------------------------------------------------------
      // 3. M71 Phase 2 (MT-99): Active sessions list, revoke-others, and self-service account deletion
      //    (executed on a fresh disposable user when registration is enabled)
      // ------------------------------------------------------------------
      const health = await api.health();
      if (health.registration_enabled) {
        const ephemUser = makeTestUser('m71del');
        const ephemCtx1 = await browser.newContext({
          viewport: { width: 1280, height: 860 },
          locale: 'ja-JP',
          ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
          extraHTTPHeaders: getExtraHeaders(),
        });
        const ephemCtx2 = await browser.newContext({
          viewport: { width: 1280, height: 860 },
          locale: 'ja-JP',
          ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
          extraHTTPHeaders: getExtraHeaders(),
        });
        try {
          const epPage1 = await ephemCtx1.newPage();
          const epErrors = attachErrorCollectors(epPage1);
          await openApp(epPage1);
          await registerViaUi(epPage1, ephemUser.username, ephemUser.password, 'M71 退会テスト');

          const epPage2 = await ephemCtx2.newPage();
          await openApp(epPage2);
          await loginViaUi(epPage2, ephemUser.username, ephemUser.password);

          // Open Account Settings on device 1 -> verify 2 sessions -> revoke other sessions
          await epPage1.locator('.tt-user-pill-btn').click();
          const epModal = epPage1.locator('.tt-settings-modal-account');
          await expect(epModal).toBeVisible({ timeout: 10_000 });
          await expect(epModal.locator('.tt-sessions-list > li')).toHaveCount(2, { timeout: 10_000 });
          await expect(epModal.locator('.tt-sessions-list')).toContainText('現在の端末');

          await epModal.locator('.tt-session-revoke-others-btn').click();
          await epModal.locator('.tt-session-revoke-others-confirm-btn').click();
          await expect(epModal.locator('.tt-sessions-list > li')).toHaveCount(1, { timeout: 10_000 });

          // Device 2 reloads and is signed out
          await epPage2.reload({ waitUntil: 'domcontentloaded' });
          await expect(epPage2.locator('.tt-auth-card')).toBeVisible({ timeout: 15_000 });

          // Self-service account deletion: wrong password shows inline error, right password deletes & signs out
          await epModal.locator('#tt-account-delete-password').fill('wrong-delete-pass');
          await epModal.locator('.tt-account-delete-request-btn').click();
          await epModal.locator('.tt-account-delete-confirm-btn').click();
          await expect(epModal.locator('.tt-account-delete-error')).toBeVisible({ timeout: 10_000 });
          await expect(epModal).toBeVisible();

          await epModal.locator('#tt-account-delete-password').fill(ephemUser.password);
          await epModal.locator('.tt-account-delete-request-btn').click();
          await epModal.locator('.tt-account-delete-confirm-btn').click();
          await expect(epPage1.locator('.tt-auth-card')).toBeVisible({ timeout: 15_000 });

          // Verify deleted account can no longer log in via API
          const checkApi = new LiveApiClient();
          const reloginRes = await checkApi.request('POST', '/api/auth/login', {
            body: { username: ephemUser.username, password: ephemUser.password },
          });
          expect(reloginRes.status).toBe(401);

          expect(epErrors.pageErrors, `Ephemeral account page errors: ${epErrors.pageErrors.join('\n')}`).toEqual([]);
          expect(epErrors.consoleErrors, `Ephemeral account console errors: ${epErrors.consoleErrors.join('\n')}`).toEqual([]);
        } finally {
          await ephemCtx1.close();
          await ephemCtx2.close();
        }
      }

      expect(errors.pageErrors, `Owner page errors: ${errors.pageErrors.join('\n')}`).toEqual([]);
      expect(errors.consoleErrors, `Owner console errors: ${errors.consoleErrors.join('\n')}`).toEqual([]);
    } finally {
      if (restoreRetentionNeeded) {
        await api
          .request('PUT', '/api/me/trash-retention', {
            body: { trash_retention_days: origRetention },
            includeCsrf: true,
          })
          .catch(() => {});
      }
      for (const docId of createdDocIds) {
        await api.request('DELETE', `/api/documents/${encodeURIComponent(docId)}`, { includeCsrf: true }).catch(() => {});
        await api.request('DELETE', `/api/documents/${encodeURIComponent(docId)}/permanent`, { includeCsrf: true }).catch(() => {});
      }
      await ownerCtx.close();
      await anonCtx.close();
    }
  });
});
