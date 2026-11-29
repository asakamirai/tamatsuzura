import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  createNewDocumentViaUi,
  getBaseUrl,
  getEditorBody,
  getExtraHeaders,
  loadSharedSecondaryUser,
  loginOrRegisterShared,
  loginViaUi,
  makeTestUser,
  openApp,
  registerViaUi,
  saveDocumentViaUi,
  saveSharedSecondaryUser,
  setEditorBody,
  waitForDraftSaved,
} from '../helpers/live.mjs';

function escapeRegExp(str) {
  return str.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function getBasePathPrefix() {
  const u = new URL(getBaseUrl() + '/');
  return u.pathname.replace(/\/+$/, '');
}

test.describe('MT-38: Per-Document Unique URLs, Deep-Links, Owner Check & Browser History (M25)', () => {
  test('URL sync on open/create, direct deep-link reload, login-then-open, cross-user rejection, back/forward with unsaved guard, and TOC anchor non-collision', async ({
    page,
    browser,
  }) => {
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();
    const baseUrl = getBaseUrl();
    const basePath = getBasePathPrefix();
    const docPathRe = new RegExp(`^${escapeRegExp(basePath)}/documents/([A-Za-z0-9_-]{1,64})$`);

    await openApp(page);
    const { creds: alice, usingExisting } = await loginOrRegisterShared(page, api, 'm25a');
    if (!alice) {
      test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
      return;
    }

    const createdIds = [];
    try {
      // 1. Create & save Document A -> browser URL becomes <base>/documents/<idA>
      await createNewDocumentViaUi(page);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toMatch(docPathRe);
      const urlA = new URL(page.url());
      const idA = urlA.pathname.match(docPathRe)[1];
      createdIds.push(idA);
      await page.locator('.tt-title-input').fill('M25 URL文書A');
      await setEditorBody(page, '# セクション1\n\n[セクション1へ](#tt-md-h-セクション1)\n\n文書Aの本文');
      await saveDocumentViaUi(page);

      // 2. Create & save Document B -> browser URL changes to <base>/documents/<idB>
      await createNewDocumentViaUi(page);
      await expect
        .poll(() => new URL(page.url()).pathname, { timeout: 15_000 })
        .not.toBe(urlA.pathname);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toMatch(docPathRe);
      const urlB = new URL(page.url());
      const idB = urlB.pathname.match(docPathRe)[1];
      expect(idB).not.toBe(idA);
      createdIds.push(idB);
      await page.locator('.tt-title-input').fill('M25 URL文書B');
      await setEditorBody(page, '文書Bの本文');
      await saveDocumentViaUi(page);

      // 3. Browser Back / Forward switches between Document A and Document B cleanly
      await page.goBack();
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toBe(`${basePath}/documents/${idA}`);
      await expect(page.locator('.tt-title-input')).toHaveValue('M25 URL文書A', { timeout: 15_000 });

      await page.goForward();
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toBe(`${basePath}/documents/${idB}`);
      await expect(page.locator('.tt-title-input')).toHaveValue('M25 URL文書B', { timeout: 15_000 });

      // 4. Unsaved changes + Back triggers confirmation modal, keeps URL on B on cancel;
      //    subsequent navigation to Document A prompts discard and updates URL to /documents/<idA>.
      await page.locator('.tt-title-input').fill('M25 URL文書B (未保存)');
      await waitForDraftSaved(page);
      await page.goBack();
      await expect(page.locator('.tt-modal-card')).toContainText('未保存の変更があります', { timeout: 10_000 });
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 10_000 }).toBe(`${basePath}/documents/${idB}`);

      await page.locator('.tt-modal-card').getByRole('button', { name: 'キャンセル' }).click();
      await expect(page.locator('.tt-modal-card')).toHaveCount(0);
      await expect(page.locator('.tt-title-input')).toHaveValue('M25 URL文書B (未保存)');
      expect(new URL(page.url()).pathname).toBe(`${basePath}/documents/${idB}`);

      await page.locator('.tt-doc-select-btn', { hasText: 'M25 URL文書A' }).click();
      await expect(page.locator('.tt-modal-card')).toContainText('未保存の変更があります', { timeout: 10_000 });
      await page.locator('.tt-modal-card').getByRole('button', { name: '変更を破棄して移動' }).click();
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toBe(`${basePath}/documents/${idA}`);
      await expect(page.locator('.tt-title-input')).toHaveValue('M25 URL文書A', { timeout: 15_000 });

      // 5. Markdown preview TOC/in-page #anchor click preserves document pathname & hash without triggering unsaved modal
      await page.locator('.tt-title-input').fill('M25 URL文書A (未保存TOC確認)');
      await page.getByRole('tab', { name: 'プレビュー' }).click();
      const tocLink = page.locator('.tt-preview-pane a[href^="#"]').first();
      await tocLink.waitFor({ state: 'visible', timeout: 10_000 });
      await tocLink.click();
      await expect(page.locator('.tt-modal-card')).toHaveCount(0);
      expect(new URL(page.url()).pathname).toBe(`${basePath}/documents/${idA}`);
      expect(decodeURIComponent(new URL(page.url()).hash)).toContain('#tt-md-h-');
      await page.getByRole('tab', { name: '編集' }).click();
      await page.locator('.tt-title-input').fill('M25 URL文書A');

      // 6. Direct navigation / reload to Document B URL opens Document B immediately
      await page.goto(`${baseUrl}/documents/${idB}`, { waitUntil: 'domcontentloaded' });
      await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
      await expect(page.locator('.tt-title-input')).toHaveValue('M25 URL文書B', { timeout: 15_000 });
      expect(await getEditorBody(page)).toContain('文書Bの本文');
      expect(new URL(page.url()).pathname).toBe(`${basePath}/documents/${idB}`);

      // 7. Unauthenticated fresh context opening Document A URL directly -> login as Alice -> auto-opens A
      const ctxLogin = await browser.newContext({
        ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
        locale: 'ja-JP',
        extraHTTPHeaders: getExtraHeaders(),
      });
      const loginPage = await ctxLogin.newPage();
      const loginErrors = attachErrorCollectors(loginPage);
      try {
        await loginPage.goto(`${baseUrl}/documents/${idA}`, { waitUntil: 'domcontentloaded' });
        await loginPage.locator('.tt-auth-card:not(.tt-auth-checking)').waitFor({ state: 'visible', timeout: 30_000 });
        expect(new URL(loginPage.url()).pathname).toBe(`${basePath}/documents/${idA}`);
        await loginViaUi(loginPage, alice.username, alice.password);
        await expect(loginPage.locator('.tt-title-input')).toHaveValue('M25 URL文書A', { timeout: 20_000 });
        expect(await getEditorBody(loginPage)).toContain('文書Aの本文');
        expect(new URL(loginPage.url()).pathname).toBe(`${basePath}/documents/${idA}`);
        expect(loginErrors.pageErrors).toEqual([]);
        expect(loginErrors.consoleErrors).toEqual([]);
      } finally {
        await ctxLogin.close();
      }

      // 8. Cross-user isolation on direct URL (skipped in existing-account mode to avoid registering new users):
      //    reuse shared secondary user from spec 01 if available to keep total registrations <= 2 per E2E run.
      const health = await api.health();
      if (!usingExisting && health.registration_enabled) {
        const sharedBob = loadSharedSecondaryUser();
        const bob = sharedBob || makeTestUser('m25b');
        const ctxBob = await browser.newContext({
          ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
          locale: 'ja-JP',
          extraHTTPHeaders: getExtraHeaders(),
        });
        const bobPage = await ctxBob.newPage();
        const bobErrors = attachErrorCollectors(bobPage);
        try {
          await openApp(bobPage);
          if (sharedBob) {
            await loginViaUi(bobPage, bob.username, bob.password);
          } else {
            await registerViaUi(bobPage, bob.username, bob.password, 'ボブM25');
            saveSharedSecondaryUser(bob);
          }
          await bobPage.goto(`${baseUrl}/documents/${idA}`, { waitUntil: 'domcontentloaded' });
          await bobPage.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
          await expect(bobPage.locator('.tt-banner-error')).toContainText('見つからないか、現在のアカウントでは閲覧できません', {
            timeout: 15_000,
          });
          await expect.poll(() => new URL(bobPage.url()).pathname, { timeout: 15_000 }).toBe(`${basePath}/`);
          await expect(bobPage.locator('.tt-editor-shell')).toHaveCount(0);
          await expect(bobPage.locator('.tt-shell')).not.toContainText('文書Aの本文');
          expect(bobErrors.pageErrors).toEqual([]);
          expect(bobErrors.consoleErrors).toEqual([]);
        } finally {
          await ctxBob.close();
        }
      }

      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
    } finally {
      // Cleanup created docs when running against a pre-existing account
      if (usingExisting && createdIds.length > 0) {
        await api.login(alice.username, alice.password).catch(() => {});
        for (const id of createdIds) {
          await api.softDeleteDocument(id).catch(() => {});
          await api.permanentDeleteDocument(id).catch(() => {});
        }
      }
    }
  });
});
