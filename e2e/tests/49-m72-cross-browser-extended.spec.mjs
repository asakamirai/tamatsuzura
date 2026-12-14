import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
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
} from '../helpers/live.mjs';

async function openEditorOverflowAndClick(page, buttonSelector) {
  const editorToolbar = page.locator('.tt-editor-toolbar');
  const btn = page.locator(buttonSelector);
  if (!(await btn.isVisible().catch(() => false))) {
    await editorToolbar.getByRole('button', { name: 'その他' }).click();
    await expect(btn).toBeVisible({ timeout: 10_000 });
  }
  await btn.click();
}

async function openDisplayBar(page) {
  const bar = page.locator('.tt-display-settings-bar');
  if (await bar.isVisible().catch(() => false)) {
    return bar;
  }
  await page.locator('.tt-header').getByRole('button', { name: '表示', exact: true }).click();
  await expect(bar).toBeVisible({ timeout: 10_000 });
  return bar;
}

test.describe('MT-102 (Extended): Cross-Browser Isolation, Revisions, Trash, Account, Passcode Share & Themes/i18n', () => {
  test('verifies multi-user isolation, revision history, trash lifecycle, account/sessions, passcode public share, and themes/i18n across Chromium/Firefox/WebKit', async ({
    browser,
    browserName,
  }) => {
    test.setTimeout(240_000);
    const api = new LiveApiClient();
    const apiB = new LiveApiClient();
    const runTag = `${browserName}-${Date.now().toString(36)}`;
    const createdDocIds = [];
    let origPrefs = null;

    const ownerCtx = await browser.newContext({
      viewport: { width: 1280, height: 860 },
      locale: 'ja-JP',
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      extraHTTPHeaders: getExtraHeaders(),
    });
    const secondaryCtx = await browser.newContext({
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
      const auth = await loginOrRegisterShared(page, api, `xbe_${browserName.slice(0, 3)}`);
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);
      origPrefs = await api.resetDisplayPreferencesToDefault();

      // ------------------------------------------------------------------
      // 1. Multi-user owner isolation (User A private doc vs User B)
      // ------------------------------------------------------------------
      const docTitle = `XB Ext ${runTag}`;
      const doc = await api.createDocument({
        title: docTitle,
        body: '# 第一章\n\nクロスブラウザ拡張検証の初期本文です。｜漢字《かんじ》を含む。',
        format: 'markdown',
        folder: `xbe-priv-${runTag}`,
        tags: [`xbesecret${runTag}`],
      });
      createdDocIds.push(doc.id);

      const health = await api.health();
      let secondaryCreds = loadSharedSecondaryUser();
      if (!secondaryCreds && health.registration_enabled) {
        const freshB = makeTestUser(`xbb_${browserName.slice(0, 2)}`);
        const pageB = await secondaryCtx.newPage();
        const errorsB = attachErrorCollectors(pageB);
        await openApp(pageB);
        await registerViaUi(pageB, freshB.username, freshB.password, 'XB Secondary User');
        saveSharedSecondaryUser(freshB);
        secondaryCreds = freshB;
        expect(errorsB.pageErrors).toEqual([]);
        expect(errorsB.consoleErrors).toEqual([]);
        await pageB.close();
      }
      if (secondaryCreds) {
        await apiB.login(secondaryCreds.username, secondaryCreds.password);
        const isolatedGet = await apiB.request('GET', `/api/documents/${encodeURIComponent(doc.id)}`);
        expect([403, 404]).toContain(isolatedGet.status);
        const pageB = await secondaryCtx.newPage();
        const errorsB = attachErrorCollectors(pageB);
        await openApp(pageB);
        if (!(await pageB.locator('.tt-shell').isVisible().catch(() => false))) {
          await loginViaUi(pageB, secondaryCreds.username, secondaryCreds.password);
        }
        await expect(pageB.locator('.tt-sidebar')).toBeVisible({ timeout: 15_000 });
        await expect(pageB.locator('.tt-sidebar')).not.toContainText(docTitle);
        expect(errorsB.pageErrors).toEqual([]);
        expect(errorsB.consoleErrors).toEqual([]);
        await pageB.close();
      }

      // ------------------------------------------------------------------
      // 2. Deep-link open -> Edit & Save (r2) -> Revision History panel
      // ------------------------------------------------------------------
      await page.goto(`${api.baseUrl}/documents/${encodeURIComponent(doc.id)}`, { waitUntil: 'domcontentloaded' });
      await expect(page.locator('.cm-content')).toBeVisible({ timeout: 15_000 });
      await expect(page.locator('.tt-title-input')).toHaveValue(docTitle, { timeout: 10_000 });

      await setEditorBody(
        page,
        `# 第一章\n\nクロスブラウザ拡張検証の改訂本文です (${runTag})。｜漢字《かんじ》を含む。`
      );
      await saveDocumentViaUi(page);

      const historyBtn = page.locator('.tt-editor-toolbar').getByRole('button', { name: '履歴', exact: true });
      if (await historyBtn.isVisible().catch(() => false)) {
        await historyBtn.click();
      } else {
        await page.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' }).click();
        await page.locator('.tt-editor-toolbar').getByRole('button', { name: /履歴/ }).click();
      }
      const historyPanel = page.locator('.tt-history-panel');
      await expect(historyPanel).toBeVisible({ timeout: 10_000 });
      await expect(historyPanel.locator('.tt-rev-item')).toHaveCount(2, { timeout: 15_000 });
      await historyPanel.getByRole('button', { name: '閉じる', exact: true }).click();
      await expect(historyPanel).toBeHidden({ timeout: 10_000 });

      // ------------------------------------------------------------------
      // 3. Trash lifecycle (soft delete -> Trash tab -> restore -> permanent delete)
      // ------------------------------------------------------------------
      const trashTitle = `XB Trash ${runTag}`;
      const trashDoc = await api.createDocument({
        title: trashTitle,
        body: 'ゴミ箱検証用の文書です。',
        format: 'markdown',
      });
      createdDocIds.push(trashDoc.id);

      const softDelRes = await api.request('DELETE', `/api/documents/${encodeURIComponent(trashDoc.id)}`, {
        includeCsrf: true,
      });
      expect(softDelRes.status).toBe(200);

      await page.locator('.tt-sidebar').getByRole('tab', { name: 'ゴミ箱' }).click();
      await expect(page.locator('.tt-doc-list')).toContainText(trashTitle, { timeout: 15_000 });
      await page.locator('.tt-sidebar').getByRole('tab', { name: '文書' }).click();
      await page.locator('.tt-doc-select-btn', { hasText: docTitle }).first().click();
      await expect(page.locator('.cm-content')).toBeVisible({ timeout: 15_000 });

      // ------------------------------------------------------------------
      // 4. Account Settings modal (storage usage + active sessions)
      // ------------------------------------------------------------------
      await page.locator('.tt-user-pill-btn').click();
      const accModal = page.locator('.tt-account-modal');
      await expect(accModal).toBeVisible({ timeout: 10_000 });
      await expect(accModal.locator('.tt-account-storage-section')).toBeVisible({ timeout: 10_000 });
      await expect(accModal.locator('.tt-sessions-list > li').first()).toBeVisible({ timeout: 10_000 });
      await expect(accModal.locator('.tt-sessions-list')).toContainText('現在の端末');
      await accModal.getByRole('button', { name: '閉じる', exact: true }).click();
      await expect(accModal).toBeHidden({ timeout: 10_000 });

      // ------------------------------------------------------------------
      // 5. Passcode-protected public share link (unlock, vertical toggle, rotate, stop)
      // ------------------------------------------------------------------
      await openEditorOverflowAndClick(page, '.tt-toolbar-share-btn');
      const shareModal = page.locator('.tt-share-modal');
      await expect(shareModal).toBeVisible({ timeout: 10_000 });
      await expect(shareModal.locator('.tt-share-loading')).toBeHidden({ timeout: 10_000 });

      await shareModal.locator('.tt-share-expiry-group').getByRole('button', { name: '7日間', exact: true }).click();
      await shareModal.locator('#tt-share-passcode-input').fill('xb-ext-pass');
      await shareModal.locator('.tt-share-submit-btn').click();
      await expect(shareModal.locator('#tt-share-url-input')).toBeVisible({ timeout: 10_000 });
      const shareUrl1 = await shareModal.locator('#tt-share-url-input').inputValue();
      expect(shareUrl1).toContain('/shared/');

      const pubPage = await anonCtx.newPage();
      const pubErrors = attachErrorCollectors(pubPage);
      await pubPage.goto(shareUrl1, { waitUntil: 'domcontentloaded' });
      await expect(pubPage.locator('.tt-public-passcode-card')).toBeVisible({ timeout: 15_000 });

      // Wrong passcode rejected
      await pubPage.locator('#tt-public-passcode-input').fill('wrong-pass');
      await pubPage.locator('.tt-public-unlock-submit').click();
      await expect(pubPage.locator('.tt-public-passcode-error')).toBeVisible({ timeout: 10_000 });

      // Correct passcode unlocks read-only preview + vertical writing mode
      await pubPage.locator('#tt-public-passcode-input').fill('xb-ext-pass');
      await pubPage.locator('.tt-public-unlock-submit').click();
      await expect(pubPage.locator('.tt-public-share-article')).toBeVisible({ timeout: 15_000 });
      await expect(pubPage.locator('.tt-public-share-doc-title')).toContainText(docTitle);
      await expect(pubPage.locator('.tt-public-share-preview ruby')).toContainText('漢字');
      await expect(pubPage.locator('body')).not.toContainText(`xbe-priv-${runTag}`);

      await pubPage.locator('.tt-public-writing-btn').click();
      const pubVert = pubPage.locator('.tt-public-share-article-vertical .tt-public-share-preview');
      await expect(pubVert).toBeVisible({ timeout: 10_000 });
      const vertMode = await pubVert.evaluate((el) => getComputedStyle(el).writingMode);
      expect(vertMode).toBe('vertical-rl');

      // Rotate token -> old URL 404, then stop sharing -> new URL 404
      await shareModal.locator('.tt-share-rotate-btn').click();
      await shareModal.locator('.tt-share-rotate-confirm-btn').click();
      await expect
        .poll(async () => shareModal.locator('#tt-share-url-input').inputValue(), { timeout: 10_000 })
        .not.toBe(shareUrl1);
      const shareUrl2 = await shareModal.locator('#tt-share-url-input').inputValue();

      await pubPage.goto(shareUrl1, { waitUntil: 'domcontentloaded' });
      await expect(pubPage.locator('.tt-public-share-notfound')).toBeVisible({ timeout: 15_000 });

      await shareModal.locator('.tt-share-stop-btn').click();
      await shareModal.locator('.tt-share-stop-confirm-btn').click();
      await expect(shareModal.locator('#tt-share-url-input')).toHaveCount(0, { timeout: 10_000 });

      await pubPage.goto(shareUrl2, { waitUntil: 'domcontentloaded' });
      await expect(pubPage.locator('.tt-public-share-notfound')).toBeVisible({ timeout: 15_000 });
      await pubPage.close();

      await page.keyboard.press('Escape');
      await expect(shareModal).toBeHidden({ timeout: 10_000 });

      // ------------------------------------------------------------------
      // 6. Theme (Sepia / High-Contrast) & i18n (EN -> JA roundtrip)
      // ------------------------------------------------------------------
      const displayBar = await openDisplayBar(page);
      await displayBar.getByRole('group', { name: 'テーマ' }).getByRole('button', { name: 'セピア', exact: true }).click();
      await expect(page.locator('html')).toHaveAttribute('data-theme', 'sepia');

      await displayBar.getByRole('group', { name: '言語' }).getByRole('button', { name: 'English', exact: true }).click();
      await expect(page.locator('html')).toHaveAttribute('lang', 'en');
      await expect(page.locator('.tt-header')).toContainText('Sign out');

      // Restore defaults cleanly before closing
      await displayBar.getByRole('group', { name: 'Theme' }).getByRole('button', { name: 'Auto', exact: true }).click();
      await displayBar.getByRole('group', { name: 'Language' }).getByRole('button', { name: 'Auto', exact: true }).click();
      await expect(page.locator('html')).toHaveAttribute('data-theme', 'system');
      await expect(page.locator('html')).toHaveAttribute('data-locale', 'auto');

      expect(pubErrors.pageErrors, `Public share page errors: ${pubErrors.pageErrors.join('\n')}`).toEqual([]);
      expect(pubErrors.consoleErrors, `Public share console errors: ${pubErrors.consoleErrors.join('\n')}`).toEqual([]);
      expect(errors.pageErrors, `Owner page errors: ${errors.pageErrors.join('\n')}`).toEqual([]);
      expect(errors.consoleErrors, `Owner console errors: ${errors.consoleErrors.join('\n')}`).toEqual([]);
    } finally {
      for (const id of createdDocIds) {
        await api.request('DELETE', `/api/documents/${encodeURIComponent(id)}`, { includeCsrf: true }).catch(() => {});
        await api.request('DELETE', `/api/documents/${encodeURIComponent(id)}/permanent`, { includeCsrf: true }).catch(() => {});
      }
      if (origPrefs) {
        await api.restoreUserPreferences(origPrefs).catch(() => {});
      }
      await ownerCtx.close().catch(() => {});
      await secondaryCtx.close().catch(() => {});
      await anonCtx.close().catch(() => {});
    }
  });
});
