import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  createNewDocumentViaUi,
  getBaseUrl,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
  openToolbarMoreMenu,
  saveDocumentViaUi,
  setEditorBody,
} from '../helpers/live.mjs';

function escapeRegExp(str) {
  return str.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function getBasePathPrefix() {
  const u = new URL(getBaseUrl() + '/');
  return u.pathname.replace(/\/+$/, '');
}

test.describe('MT-70: Browser Tab Title Synchronization with Open Document Title (M58)', () => {
  test('updates document.title across auth, untitled/titled open, unsaved edits, save, back/forward, trash, narrow mobile list return, and logout', async ({
    page,
    browser,
  }) => {
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();
    const baseUrl = getBaseUrl();
    const basePath = getBasePathPrefix();
    const docPathRe = new RegExp(`^${escapeRegExp(basePath)}/documents/([A-Za-z0-9_-]{1,64})$`);

    // 1. Unauthenticated auth screen uses default "TamaTsuzura"
    await openApp(page);
    await expect(page).toHaveTitle('TamaTsuzura', { timeout: 15_000 });

    const { creds: user } = await loginOrRegisterShared(page, api, 'm58');
    if (!user) {
      test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
      return;
    }
    await expect(page).toHaveTitle('TamaTsuzura', { timeout: 15_000 });

    const runTag = Date.now().toString(36);
    const titleA = `M58 タブ文書A ${runTag}`;
    const titleARenamed = `M58 タブ文書A改 ${runTag}`;
    const titleB = `M58 タブ文書B ${runTag}`;
    const createdIds = [];
    const trashedIds = new Set();
    try {
      // 2. Creating an untitled document sets "無題 - TamaTsuzura"
      await createNewDocumentViaUi(page);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toMatch(docPathRe);
      const idA = new URL(page.url()).pathname.match(docPathRe)[1];
      createdIds.push(idA);
      await expect(page).toHaveTitle('無題 - TamaTsuzura', { timeout: 15_000 });

      // 3. Typing into title input before saving keeps saved title ("無題") and adds "* "
      await page.locator('.tt-title-input').fill('未保存の仮タイトル');
      await expect(page).toHaveTitle('* 無題 - TamaTsuzura', { timeout: 10_000 });

      // Reverting title input back to empty removes "* "
      await page.locator('.tt-title-input').fill('');
      await expect(page).toHaveTitle('無題 - TamaTsuzura', { timeout: 10_000 });

      // 4. Saving with title & body updates tab title to "<saved title> - TamaTsuzura" and clears "* "
      await page.locator('.tt-title-input').fill(titleA);
      await expect(page).toHaveTitle('* 無題 - TamaTsuzura', { timeout: 10_000 });
      await setEditorBody(page, '# M58 テスト\n\n本文A');
      await expect(page).toHaveTitle('* 無題 - TamaTsuzura', { timeout: 10_000 });
      await saveDocumentViaUi(page);
      await expect(page).toHaveTitle(`${titleA} - TamaTsuzura`, { timeout: 15_000 });

      // 5. Editing body and renaming title keeps previous saved title with "* " until save completes
      await setEditorBody(page, '# M58 テスト\n\n本文A（追記）');
      await expect(page).toHaveTitle(`* ${titleA} - TamaTsuzura`, { timeout: 10_000 });
      await page.locator('.tt-title-input').fill(titleARenamed);
      await expect(page).toHaveTitle(`* ${titleA} - TamaTsuzura`, { timeout: 10_000 });
      await saveDocumentViaUi(page);
      await expect(page).toHaveTitle(`${titleARenamed} - TamaTsuzura`, { timeout: 15_000 });

      // 6. Creating Document B, switching via list, browser Back/Forward, and direct URL reload
      await createNewDocumentViaUi(page);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).not.toBe(`${basePath}/documents/${idA}`);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toMatch(docPathRe);
      const idB = new URL(page.url()).pathname.match(docPathRe)[1];
      createdIds.push(idB);
      await expect(page).toHaveTitle('無題 - TamaTsuzura', { timeout: 15_000 });

      await page.locator('.tt-title-input').fill(titleB);
      await setEditorBody(page, '本文B');
      await saveDocumentViaUi(page);
      await expect(page).toHaveTitle(`${titleB} - TamaTsuzura`, { timeout: 15_000 });

      await page.locator('.tt-doc-select-btn', { hasText: titleARenamed }).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(titleARenamed, { timeout: 15_000 });
      await expect(page).toHaveTitle(`${titleARenamed} - TamaTsuzura`, { timeout: 15_000 });

      await page.goBack();
      await expect(page.locator('.tt-title-input')).toHaveValue(titleB, { timeout: 15_000 });
      await expect(page).toHaveTitle(`${titleB} - TamaTsuzura`, { timeout: 15_000 });

      await page.goForward();
      await expect(page.locator('.tt-title-input')).toHaveValue(titleARenamed, { timeout: 15_000 });
      await expect(page).toHaveTitle(`${titleARenamed} - TamaTsuzura`, { timeout: 15_000 });

      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
      await expect(page.locator('.tt-title-input')).toHaveValue(titleARenamed, { timeout: 15_000 });
      await expect(page).toHaveTitle(`${titleARenamed} - TamaTsuzura`, { timeout: 15_000 });

      // 7. Soft deleting selected Document B reverts to "TamaTsuzura"; viewing it in trash shows saved title without "*"
      await page.locator('.tt-doc-select-btn', { hasText: titleB }).click();
      await expect(page).toHaveTitle(`${titleB} - TamaTsuzura`, { timeout: 15_000 });
      const overflowPanel = await openToolbarMoreMenu(page);
      await overflowPanel.getByRole('button', { name: 'ゴミ箱へ' }).click();
      await expect(page.locator('.tt-toast')).toContainText('ゴミ箱へ移動しました', { timeout: 10_000 });
      trashedIds.add(idB);
      await expect(page).toHaveTitle('TamaTsuzura', { timeout: 15_000 });

      await page.getByRole('tab', { name: 'ゴミ箱' }).click();
      await page.locator('.tt-doc-select-btn', { hasText: titleB }).click();
      await expect(page).toHaveTitle(`${titleB} - TamaTsuzura`, { timeout: 15_000 });
      await page.getByRole('tab', { name: '文書' }).click();

      // 8. Narrow mobile viewport (360x640): opening doc shows title, returning to list reverts to "TamaTsuzura", re-opening restores title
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
        await mPage.goto(`${baseUrl}/documents/${idA}`, { waitUntil: 'domcontentloaded' });
        await mPage.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
        await expect(mPage.locator('.tt-pane-editor')).toBeVisible({ timeout: 15_000 });
        await expect(mPage).toHaveTitle(`${titleARenamed} - TamaTsuzura`, { timeout: 15_000 });

        await mPage.locator('.tt-editor-toolbar').getByRole('button', { name: '一覧へ' }).click();
        await expect(mPage.locator('.tt-pane-list')).toBeVisible({ timeout: 15_000 });
        await expect(mPage).toHaveTitle('TamaTsuzura', { timeout: 15_000 });

        await mPage.locator('.tt-doc-select-btn', { hasText: titleARenamed }).click();
        await expect(mPage.locator('.tt-pane-editor')).toBeVisible({ timeout: 15_000 });
        await expect(mPage).toHaveTitle(`${titleARenamed} - TamaTsuzura`, { timeout: 15_000 });

        expect(mobileErrors.pageErrors).toEqual([]);
        expect(mobileErrors.consoleErrors).toEqual([]);
      } finally {
        await mobileCtx.close();
      }

      // 9. Logout while a document is open reverts document.title to "TamaTsuzura"
      await page.locator('.tt-doc-select-btn', { hasText: titleARenamed }).click();
      await expect(page).toHaveTitle(`${titleARenamed} - TamaTsuzura`, { timeout: 15_000 });
      await page.locator('.tt-header').getByRole('button', { name: 'ログアウト' }).click();
      await page.locator('.tt-auth-card:not(.tt-auth-checking)').waitFor({ state: 'visible', timeout: 20_000 });
      await expect(page).toHaveTitle('TamaTsuzura', { timeout: 15_000 });
    } finally {
      // Clean up created test documents via API (handles freshly logged-out session cleanly)
      if (createdIds.length > 0) {
        try {
          await api.login(user.username, user.password);
          for (const docId of createdIds) {
            if (!trashedIds.has(docId)) {
              await api.softDeleteDocument(docId).catch(() => {});
            }
            await api.permanentDeleteDocument(docId).catch(() => {});
          }
        } catch {
          // ignore cleanup errors if account/server is unavailable
        }
      }
    }

    expect(pageErrors).toEqual([]);
    expect(consoleErrors).toEqual([]);
  });
});
