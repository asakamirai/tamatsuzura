import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  createNewDocumentViaUi,
  getEditorBody,
  getExtraHeaders,
  loginOrRegisterShared,
  loginViaUi,
  openApp,
  openToolbarMoreMenu,
  saveDocumentViaUi,
  saveSharedTestUser,
  setEditorBody,
} from '../helpers/live.mjs';

test.describe('MT-8 / MT-9 / MT-10 / MT-12 / MT-17 / MT-20 / MT-25 / MT-27 / MT-34: PWA, Offline, 3-Way Merge, Multi-Tab, Pagination & Account', () => {
  test('PWA/SW, Offline create/sync/local-delete & 409 3-way merge (ChooseCustom)', async ({ page, context }) => {
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();

    await openApp(page);
    const { creds, usingExisting } = await loginOrRegisterShared(page, api, 'ui4');
    test.skip(!creds, 'registration_enabled=false and no existing credentials supplied');
    await api.login(creds.username, creds.password);

    const createdIds = [];
    try {
      // MT-8: Verify Service Worker registration when registered in a secure context
      const isSecureContext = await page.evaluate(() => window.isSecureContext);
      if (isSecureContext) {
        const swState = await page.evaluate(async () => {
          if (!('serviceWorker' in navigator)) return { supported: false };
          const existingReg = await navigator.serviceWorker.getRegistration();
          if (!existingReg) return { supported: false };
          const reg = await navigator.serviceWorker.ready;
          const cacheKeys = await caches.keys();
          let hasApiInCache = false;
          for (const k of cacheKeys) {
            const c = await caches.open(k);
            const reqs = await c.keys();
            if (reqs.some((r) => new URL(r.url).pathname.includes('/api/'))) {
              hasApiInCache = true;
            }
          }
          return {
            supported: true,
            activeState: reg.active ? reg.active.state : null,
            cacheCount: cacheKeys.length,
            hasApiInCache,
          };
        });
        if (swState.supported) {
          expect(swState.activeState).toBe('activated');
          expect(swState.cacheCount).toBeGreaterThan(0);
          expect(swState.hasApiInCache).toBe(false);
        }
      }

      // Create initial synced document
      await createNewDocumentViaUi(page);
      await page.locator('.tt-title-input').fill('同期マージ検証');
      await setEditorBody(page, '1行目\n共通の2行目\n3行目');
      await saveDocumentViaUi(page);
      await expect(page.locator('.tt-statusbar')).toContainText('r2');

      const docsAfterCreate = await api.listDocuments('q=' + encodeURIComponent('同期マージ検証'));
      const mergeDocId = docsAfterCreate.documents[0].id;
      createdIds.push(mergeDocId);

      // MT-9 / MT-25 / MT-34: Go offline -> offline local logout opens confirmation modal (cancellable), offline create + local delete, offline edit + online sync
      await context.setOffline(true);
      await expect(page.locator('.tt-badge-offline')).toContainText('オフライン');
      const offlineLogoutBtn = page.locator('.tt-header').getByRole('button', { name: 'ログアウト' });
      await expect(offlineLogoutBtn).toBeEnabled();
      await offlineLogoutBtn.click();
      await expect(page.locator('.tt-modal-card')).toContainText('オフラインでのローカルログアウト');
      await page.locator('.tt-modal-card').getByRole('button', { name: 'キャンセル' }).click();
      await expect(page.locator('.tt-modal-card')).toHaveCount(0);

      // MT-34: Create unsynced local document while offline and delete via "ローカル削除" modal
      await createNewDocumentViaUi(page);
      await page.locator('.tt-title-input').fill('オフライン仮文書');
      await setEditorBody(page, 'ローカルのみの本文');
      const localMoreMenu = await openToolbarMoreMenu(page);
      await expect(localMoreMenu.getByRole('button', { name: 'ローカル削除' })).toBeVisible();
      await localMoreMenu.getByRole('button', { name: 'ローカル削除' }).click();
      await expect(page.locator('.tt-modal-card')).toContainText('未同期のローカル文書を削除しますか？');
      await page.locator('.tt-modal-card').getByRole('button', { name: 'ローカルから完全削除' }).click();
      await expect(page.locator('.tt-toast')).toContainText('未同期のローカル文書を削除しました');

      // Edit synced document offline -> queued -> online auto-sync
      await page.locator('.tt-doc-select-btn', { hasText: '同期マージ検証' }).click();
      await page.locator('.cm-content').waitFor({ state: 'visible' });
      await setEditorBody(page, '1行目\nオフライン更新の2行目\n3行目');
      await page.locator('.tt-editor-toolbar').getByRole('button', { name: '保存', exact: true }).click();
      await expect(page.locator('.tt-badge-pending')).toContainText('未同期 1件');

      await context.setOffline(false);
      await expect(page.locator('.tt-badge-online')).toContainText('サーバ接続済み', { timeout: 20_000 });
      await expect(page.locator('.tt-statusbar')).toContainText('r3', { timeout: 20_000 });

      // MT-10 / MT-27: 409 conflict & 3-way merge with ChooseCustom trailing newline preservation
      await context.setOffline(true);
      await expect(page.locator('.tt-badge-offline')).toBeVisible();
      await setEditorBody(page, '1行目\nローカル競合の2行目\n3行目');
      await page.locator('.tt-editor-toolbar').getByRole('button', { name: '保存', exact: true }).click();
      await expect(page.locator('.tt-badge-pending')).toContainText('未同期 1件');

      await api.updateDocument(mergeDocId, {
        title: 'サーバ変更タイトル',
        body: '1行目\nサーバ競合の2行目\n3行目',
        format: 'markdown',
        folder: null,
        tags: [],
      });

      await context.setOffline(false);
      await expect(page.locator('.tt-conflict-banner')).toBeVisible({ timeout: 20_000 });
      await page.locator('.tt-conflict-banner').getByRole('button', { name: '3-way マージで解決' }).click();
      await expect(page.locator('.tt-modal-card')).toContainText('競合の 3-way マージ解決');
      await expect(page.locator('.tt-modal-card')).toContainText('共通祖先 (BASE)');
      await page.locator('.tt-modal-card').getByRole('button', { name: '手動編集' }).click();
      await page.locator('.tt-modal-card textarea').fill('手動マージ行2');
      await page.locator('.tt-modal-card').getByRole('button', { name: 'マージ結果を保存' }).click();
      await expect(page.locator('.tt-toast')).toContainText('3-way マージして保存しました', { timeout: 15_000 });

      const mergedBody = await getEditorBody(page);
      expect(mergedBody.split('\n')).toEqual(['1行目', '手動マージ行2', '3行目']);

      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
    } finally {
      await context.setOffline(false).catch(() => {});
      if (usingExisting) {
        for (const id of createdIds) {
          await api.softDeleteDocument(id).catch(() => {});
          await api.permanentDeleteDocument(id).catch(() => {});
        }
      }
    }
  });

  test('Multi-tab simultaneous edit notification & >50 documents pagination (MT-12 / MT-20)', async ({ page, context }) => {
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();

    await openApp(page);
    const { creds, usingExisting } = await loginOrRegisterShared(page, api, 'ui4');
    test.skip(!creds, 'registration_enabled=false and no existing credentials supplied');
    await api.login(creds.username, creds.password);

    const createdIds = [];
    try {
      // Create a dedicated doc for multi-tab test
      const mtDoc = await api.createDocument({
        title: 'マルチタブ検証文書',
        body: '1行目\n初期2行目\n3行目',
        format: 'markdown',
      });
      createdIds.push(mtDoc.id);

      await page.locator('.tt-header').getByRole('button', { name: '再読込' }).click();
      await page.locator('.tt-doc-select-btn', { hasText: 'マルチタブ検証文書' }).click();
      await page.locator('.cm-content').waitFor({ state: 'visible' });

      const pageB = await context.newPage();
      try {
        await openApp(pageB);
        await pageB.locator('.tt-doc-select-btn', { hasText: 'マルチタブ検証文書' }).click();
        await pageB.locator('.cm-content').waitFor({ state: 'visible' });
        await setEditorBody(pageB, '1行目\nタブBの未保存入力\n3行目');

        await setEditorBody(page, '1行目\nタブAの保存済み更新\n3行目');
        await saveDocumentViaUi(page);

        await expect(pageB.locator('.tt-toast')).toContainText('別のタブでこの文書が更新されました', { timeout: 15_000 });
        expect(await getEditorBody(pageB)).toContain('タブBの未保存入力');
      } finally {
        await pageB.close();
      }

      // MT-12: >50 documents pagination ("さらに読み込む")
      for (let i = 1; i <= 52; i += 1) {
        const d = await api.createDocument({
          title: `E2EPage-${String(i).padStart(2, '0')}`,
          body: `Body ${i}`,
          format: 'plain_text',
        });
        createdIds.push(d.id);
      }

      await page.locator('.tt-header').getByRole('button', { name: '再読込' }).click();
      await expect(page.locator('.tt-list-pagination')).toBeVisible({ timeout: 20_000 });
      for (let step = 0; step < 10; step += 1) {
        const btn = page.locator('.tt-list-pagination').getByRole('button', { name: 'さらに読み込む' });
        if (!(await btn.isVisible().catch(() => false))) break;
        await btn.click();
        await page.waitForTimeout(400);
      }
      await expect(page.locator('.tt-list-pagination')).toHaveCount(0, { timeout: 20_000 });

      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
    } finally {
      if (usingExisting) {
        for (const id of createdIds) {
          await api.softDeleteDocument(id).catch(() => {});
          await api.permanentDeleteDocument(id).catch(() => {});
        }
      }
    }
  });

  test('Account settings: display name, password rotation & revoke-all sessions (MT-17)', async ({ browser, page }) => {
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();

    await openApp(page);
    const { creds, usingExisting } = await loginOrRegisterShared(page, api, 'ui4');
    test.skip(!creds || usingExisting, 'skipped in existing-account mode to avoid mutating supplied credentials');

    const ctxOther = await browser.newContext({
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      locale: 'ja-JP',
      extraHTTPHeaders: getExtraHeaders(),
    });
    const pageOther = await ctxOther.newPage();
    try {
      await openApp(pageOther);
      await loginViaUi(pageOther, creds.username, creds.password);

      await page.locator('.tt-user-pill-btn').click();
      await expect(page.locator('.tt-settings-modal-account')).toBeVisible({ timeout: 10_000 });
      await expect(page.locator('.tt-settings-modal-account')).toContainText('アカウント・同期');

      const dispInput = page.locator('.tt-modal-card input[type="text"]').first();
      await dispInput.fill('更新後ユーザー');
      await page.locator('.tt-modal-card').getByRole('button', { name: '表示名を保存' }).click();
      await expect(page.locator('.tt-user-pill-btn')).toContainText('更新後ユーザー');

      const newPw = `${creds.password}New`;
      const pwInputs = page.locator('.tt-modal-card input[type="password"]');
      await pwInputs.nth(0).fill(creds.password);
      await pwInputs.nth(1).fill(newPw);
      await pwInputs.nth(2).fill(newPw);
      await page.locator('.tt-modal-card').getByRole('button', { name: 'パスワードを変更' }).click();
      await expect(page.locator('.tt-toast')).toContainText('パスワードを変更し、他端末のセッションを失効させました');
      saveSharedTestUser({ username: creds.username, password: newPw });

      await pageOther.locator('.tt-header').getByRole('button', { name: '再読込' }).click();
      await pageOther.locator('.tt-auth-card').waitFor({ state: 'visible', timeout: 15_000 });

      await page.locator('.tt-modal-card').getByRole('button', { name: '全端末からログアウト' }).click();
      await page.locator('.tt-modal-card').getByRole('button', { name: '本当に全端末からログアウトする' }).click();
      await page.locator('.tt-auth-card').waitFor({ state: 'visible', timeout: 15_000 });

      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
    } finally {
      await ctxOther.close();
    }
  });
});
