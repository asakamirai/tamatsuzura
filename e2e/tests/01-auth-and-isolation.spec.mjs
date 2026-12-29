import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  createNewDocumentViaUi,
  getBaseUrl,
  getExistingCredentials,
  loginViaUi,
  makeTestUser,
  openApp,
  recordCreatedUser,
  registerViaUi,
  saveDocumentViaUi,
  saveSharedSecondaryUser,
  saveSharedTestUser,
  setEditorBody,
  waitForDraftSaved,
} from '../helpers/live.mjs';

test.describe('MT-1 / MT-3 / MT-16: Auth, Wasm Boot & User Isolation', () => {
  test('Wasm boot, registration tab linkage, signup/login/logout & user isolation', async ({ page }) => {
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();
    const health = await api.health();

    await openApp(page);
    await expect(page.locator('.tt-badge-online')).toContainText('サーバ接続済み');
    await expect(page.locator('.tt-auth-heading')).toContainText('TamaTsuzura へログイン');

    // M89: Verify formal favicon/manifest icon delivery and loaded in-app brand icons (header + auth card)
    const baseUrl = getBaseUrl();
    for (const iconPath of [
      '/favicon.ico',
      '/icons/icon-32.png',
      '/icons/icon-64.png',
      '/icons/apple-touch-icon.png',
      '/icons/icon-192.png',
      '/icons/icon-512.png',
      '/icons/icon-maskable-192.png',
      '/icons/icon-maskable-512.png',
    ]) {
      const iconRes = await page.request.get(`${baseUrl}${iconPath}`);
      expect(iconRes.status(), `expected HTTP 200 for ${iconPath}`).toBe(200);
    }
    await expect
      .poll(
        async () =>
          page.evaluate(() => {
            const imgs = [
              document.querySelector('.tt-header-brand-icon'),
              document.querySelector('.tt-auth-brand-icon'),
            ];
            return imgs.map((img) => Boolean(img && img.complete && img.naturalWidth > 0));
          }),
        { timeout: 10_000 },
      )
      .toEqual([true, true]);

    if (!health.registration_enabled) {
      // MT-16: registration tab must be hidden when ALLOW_REGISTRATION=false
      await expect(page.getByRole('tab', { name: '新規登録' })).toHaveCount(0);
      const existing = getExistingCredentials();
      if (!existing) {
        test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
        return;
      }
      await loginViaUi(page, existing.username, existing.password);
      await expect(page.locator('.tt-shell')).toBeVisible();
      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
      return;
    }

    // Registration tab must be visible when open
    await expect(page.getByRole('tab', { name: '新規登録' })).toBeVisible();

    const alice = makeTestUser('ui1a');
    const bob = makeTestUser('ui1b');

    // MT-1 Step 3: client-side password mismatch validation (no network error)
    await page.getByRole('tab', { name: '新規登録' }).click();
    await page.locator('input[name="username"]').fill(alice.username);
    await page.locator('input[name="display_name"]').fill('アリスE2E');
    await page.locator('input[name="password"]').fill(alice.password);
    await page.locator('input[name="password_confirm"]').fill('mismatch-password-999');
    await page.getByRole('button', { name: 'アカウント作成' }).click();
    await expect(page.locator('.tt-auth-error')).toContainText('確認用パスワードが一致しません');

    // MT-1 Step 4: successful registration (shared with specs 02-04 to avoid register-ip rate limit)
    await page.locator('input[name="password_confirm"]').fill(alice.password);
    await page.getByRole('button', { name: 'アカウント作成' }).click();
    await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 20_000 });
    recordCreatedUser(alice.username);
    saveSharedTestUser(alice);

    await expect(page.locator('.tt-user-pill-btn')).toContainText('アリスE2E');
    await expect(page.locator('.tt-count')).toContainText('0件');
    await expect
      .poll(
        async () =>
          page.evaluate(() => {
            const img = document.querySelector('.tt-header-brand-icon');
            return Boolean(img && img.complete && img.naturalWidth > 0);
          }),
        { timeout: 10_000 },
      )
      .toBe(true);

    // MT-1 Step 5 / MT-3 Step 4-5: create document, save, reload persistence
    await createNewDocumentViaUi(page);
    await page.locator('.tt-title-input').fill('アリスの秘密メモ');
    await setEditorBody(page, 'Alice のみの本文');
    await saveDocumentViaUi(page);

    await page.reload({ waitUntil: 'domcontentloaded' });
    await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
    await expect(page.locator('.tt-user-pill-btn')).toContainText('アリスE2E');
    await expect(page.locator('.tt-doc-list')).toContainText('アリスの秘密メモ');

    // MT-1 Step 6: unsaved change logout guard -> cancel -> discard and logout
    await page.locator('.tt-doc-select-btn', { hasText: 'アリスの秘密メモ' }).click();
    await page.locator('.cm-content').waitFor({ state: 'visible' });
    await setEditorBody(page, 'Alice のみの本文\n未保存の追記');
    await waitForDraftSaved(page);

    await page.locator('.tt-header').getByRole('button', { name: 'ログアウト' }).click();
    await expect(page.locator('.tt-modal-card')).toContainText('未保存の変更があります');
    await page.locator('.tt-modal-card').getByRole('button', { name: 'キャンセル' }).click();
    await expect(page.locator('.tt-modal-card')).toHaveCount(0);

    await page.locator('.tt-header').getByRole('button', { name: 'ログアウト' }).click();
    await page.locator('.tt-modal-card').getByRole('button', { name: '変更を破棄してログアウト' }).click();
    await page.locator('.tt-auth-card').waitFor({ state: 'visible', timeout: 15_000 });

    // MT-1 Step 7: register Bob -> must see 0 docs (isolation)
    await registerViaUi(page, bob.username, bob.password);
    saveSharedSecondaryUser(bob);
    await expect(page.locator('.tt-user-pill-btn')).toContainText(`@${bob.username}`);
    await expect(page.locator('.tt-count')).toContainText('0件');
    await expect(page.locator('.tt-sidebar')).not.toContainText('アリスの秘密メモ');

    // Logout Bob
    await page.locator('.tt-header').getByRole('button', { name: 'ログアウト' }).click();
    await page.locator('.tt-auth-card').waitFor({ state: 'visible', timeout: 15_000 });

    // MT-1 Step 8: wrong password error, then valid login as Alice
    await page.locator('input[name="username"]').fill(alice.username);
    await page.locator('input[name="password"]').fill('wrong-password-123');
    await page.locator('.tt-auth-submit').click();
    await expect(page.locator('.tt-auth-error')).toContainText('ユーザー名またはパスワードが正しくありません');

    await loginViaUi(page, alice.username, alice.password);
    await expect(page.locator('.tt-doc-list')).toContainText('アリスの秘密メモ');

    expect(pageErrors).toEqual([]);
    expect(consoleErrors).toEqual([]);
  });
});
