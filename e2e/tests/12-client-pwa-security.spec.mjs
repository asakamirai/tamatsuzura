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
} from '../helpers/live.mjs';

const ALL_USER_STORES = [
  'drafts',
  'cached_docs',
  'cached_doc_bodies',
  'pending_saves',
  'sync_conflicts',
  'doc_cursor_positions',
  'doc_view_modes',
  'doc_undo_histories',
  'user_ext_prefs',
  'cached_templates',
  'user_local_state',
  'auth_profile',
];

async function dumpIndexedDbSnapshot(page) {
  return page.evaluate(
    (storeNames) =>
      new Promise((resolve, reject) => {
        const req = indexedDB.open('tamatsuzura');
        req.onerror = () => reject(req.error);
        req.onsuccess = () => {
          const db = req.result;
          const version = db.version;
          const keyPaths = {};
          const records = {};
          const existing = storeNames.filter((s) => db.objectStoreNames.contains(s));
          if (existing.length === 0) {
            db.close();
            resolve({ version, keyPaths, records });
            return;
          }
          const tx = db.transaction(existing, 'readonly');
          for (const name of existing) {
            const store = tx.objectStore(name);
            keyPaths[name] = store.keyPath;
            const getAllReq = store.getAll();
            getAllReq.onsuccess = () => {
              records[name] = Array.isArray(getAllReq.result) ? getAllReq.result : [];
            };
          }
          tx.oncomplete = () => {
            db.close();
            resolve({ version, keyPaths, records });
          };
          tx.onerror = () => {
            db.close();
            reject(tx.error);
          };
        };
      }),
    ALL_USER_STORES
  );
}

function countOwnerRecords(snapshot, ownerId) {
  let total = 0;
  for (const name of ALL_USER_STORES) {
    const rows = snapshot.records[name] || [];
    for (const r of rows) {
      if (name === 'auth_profile') {
        if (r?.user?.id === ownerId) total += 1;
      } else if (r?.ownerId === ownerId) {
        total += 1;
      }
    }
  }
  return total;
}

async function ensureServiceWorkerControlling(page) {
  const controlled = await page.evaluate(async () => {
    if (!window.isSecureContext || !('serviceWorker' in navigator)) return false;
    await navigator.serviceWorker.ready;
    return Boolean(navigator.serviceWorker.controller);
  });
  if (controlled) return true;
  const isSecure = await page.evaluate(() => window.isSecureContext && 'serviceWorker' in navigator);
  if (!isSecure) return false;
  await page.reload({ waitUntil: 'domcontentloaded' });
  await page.locator('.tt-shell, .tt-auth-card').first().waitFor({ state: 'visible', timeout: 30_000 });
  return page.evaluate(async () => {
    await navigator.serviceWorker.ready;
    return Boolean(navigator.serviceWorker.controller);
  });
}

test.describe('MT-47 / MT-48: Client, PWA & IndexedDB Security Hardening (M33)', () => {
  test('IndexedDB v5->v8 lossless composite-key migration, logout & revoke-all erasure, and composite-key isolation', async ({
    browser,
  }) => {
    const context = await browser.newContext({
      viewport: { width: 1280, height: 800 },
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      locale: 'ja-JP',
      extraHTTPHeaders: getExtraHeaders(),
    });
    const page = await context.newPage();
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();
    const baseUrl = getBaseUrl();
    const createdIds = [];
    let usingExisting = false;
    let authCreds = null;

    try {
      // 1. Seed a legacy DB_VERSION=5 database on the app origin before opening the app
      await page.goto(`${baseUrl}/manifest.webmanifest`, { waitUntil: 'domcontentloaded' });
      await page.evaluate(
        () =>
          new Promise((resolve, reject) => {
            const delReq = indexedDB.deleteDatabase('tamatsuzura');
            delReq.onerror = () => reject(delReq.error);
            delReq.onsuccess = () => {
              const req = indexedDB.open('tamatsuzura', 5);
              req.onupgradeneeded = () => {
                const db = req.result;
                for (const name of ['drafts', 'cached_docs', 'pending_saves', 'sync_conflicts']) {
                  const s = db.createObjectStore(name, { keyPath: 'docId' });
                  s.createIndex('by_owner', 'ownerId', { unique: false });
                }
                const cp = db.createObjectStore('doc_cursor_positions', { keyPath: ['ownerId', 'docId'] });
                cp.createIndex('by_owner', 'ownerId', { unique: false });
                db.createObjectStore('user_ext_prefs', { keyPath: 'ownerId' });
                db.createObjectStore('auth_profile', { keyPath: 'key' });
              };
              req.onsuccess = () => {
                const db = req.result;
                const tx = db.transaction(
                  ['drafts', 'cached_docs', 'pending_saves', 'sync_conflicts'],
                  'readwrite'
                );
                tx.objectStore('drafts').put({
                  docId: 'legacy-doc-1',
                  ownerId: 'legacy-u1',
                  title: '移行ドラフト',
                  body: 'v5本文',
                  format: 'markdown',
                  folder: '',
                  tags: '',
                  savedAt: '2026-11-01T00:00:00Z',
                });
                tx.objectStore('drafts').put({
                  docId: 'ownerless-doc-1',
                  title: '所有者なしドラフト',
                  body: '破棄対象',
                });
                tx.objectStore('cached_docs').put({
                  docId: 'legacy-doc-1',
                  ownerId: 'legacy-u1',
                  document: { id: 'legacy-doc-1', title: '移行キャッシュ', body: '本文' },
                  cachedAt: '2026-11-01T00:00:00Z',
                });
                tx.objectStore('cached_docs').put({
                  docId: 'ownerless-cache-1',
                  document: { id: 'ownerless-cache-1' },
                });
                tx.objectStore('pending_saves').put({
                  docId: 'legacy-doc-1',
                  ownerId: 'legacy-u1',
                  op: 'update',
                });
                tx.objectStore('sync_conflicts').put({
                  docId: 'legacy-doc-1',
                  ownerId: 'legacy-u1',
                  reason: 'conflict',
                });
                tx.oncomplete = () => {
                  db.close();
                  resolve();
                };
                tx.onerror = () => {
                  db.close();
                  reject(tx.error);
                };
              };
              req.onerror = () => reject(req.error);
            };
          })
      );

      // 2. Open app -> triggers v5 -> v8 upgrade; verify composite keyPaths & lossless migration (incl. cached_doc_bodies split)
      await openApp(page);
      const auth = await loginOrRegisterShared(page, api, 'm33a');
      usingExisting = auth.usingExisting;
      authCreds = auth.creds;
      test.skip(!auth.creds, 'registration_enabled=false and no existing credentials supplied');
      await api.login(auth.creds.username, auth.creds.password);

      const migrated = await dumpIndexedDbSnapshot(page);
      expect(migrated.version).toBe(10);
      for (const store of ['drafts', 'cached_docs', 'cached_doc_bodies', 'pending_saves', 'sync_conflicts', 'doc_cursor_positions', 'doc_view_modes', 'doc_undo_histories']) {
        expect(migrated.keyPaths[store]).toEqual(['ownerId', 'docId']);
      }
      expect(migrated.records.drafts.some((r) => r.ownerId === 'legacy-u1' && r.docId === 'legacy-doc-1')).toBe(true);
      expect(migrated.records.drafts.some((r) => r.docId === 'ownerless-doc-1')).toBe(false);
      expect(migrated.records.cached_docs.some((r) => r.ownerId === 'legacy-u1' && r.docId === 'legacy-doc-1')).toBe(
        true
      );
      expect(migrated.records.cached_docs.some((r) => r.docId === 'ownerless-cache-1')).toBe(false);
      expect(
        migrated.records.cached_doc_bodies.some(
          (r) => r.ownerId === 'legacy-u1' && r.docId === 'legacy-doc-1' && r.body === '本文'
        )
      ).toBe(true);
      expect(migrated.records.cached_doc_bodies.some((r) => r.docId === 'ownerless-cache-1')).toBe(false);
      expect(migrated.records.pending_saves.some((r) => r.ownerId === 'legacy-u1' && r.docId === 'legacy-doc-1')).toBe(
        true
      );
      expect(migrated.records.sync_conflicts.some((r) => r.ownerId === 'legacy-u1' && r.docId === 'legacy-doc-1')).toBe(
        true
      );

      // 3. Composite-key isolation: two distinct owners can hold identical docId in the same stores
      await page.evaluate(
        () =>
          new Promise((resolve, reject) => {
            const req = indexedDB.open('tamatsuzura', 10);
            req.onerror = () => reject(req.error);
            req.onsuccess = () => {
              const db = req.result;
              const tx = db.transaction(['drafts', 'cached_docs', 'cached_doc_bodies'], 'readwrite');
              tx.objectStore('drafts').put({
                ownerId: 'legacy-u1',
                docId: 'local-same-id',
                title: 'U1',
                body: 'u1-body',
              });
              tx.objectStore('drafts').put({
                ownerId: 'legacy-u2',
                docId: 'local-same-id',
                title: 'U2',
                body: 'u2-body',
              });
              tx.objectStore('cached_docs').put({
                ownerId: 'legacy-u1',
                docId: 'local-same-id',
                summary: { id: 'local-same-id', title: 'U1' },
                bodyBytes: 528,
              });
              tx.objectStore('cached_docs').put({
                ownerId: 'legacy-u2',
                docId: 'local-same-id',
                summary: { id: 'local-same-id', title: 'U2' },
                bodyBytes: 528,
              });
              tx.objectStore('cached_doc_bodies').put({
                ownerId: 'legacy-u1',
                docId: 'local-same-id',
                body: 'u1-cache',
              });
              tx.objectStore('cached_doc_bodies').put({
                ownerId: 'legacy-u2',
                docId: 'local-same-id',
                body: 'u2-cache',
              });
              tx.oncomplete = () => {
                db.close();
                resolve();
              };
              tx.onerror = () => {
                db.close();
                reject(tx.error);
              };
            };
          })
      );
      const afterComposite = await dumpIndexedDbSnapshot(page);
      expect(afterComposite.records.drafts.filter((r) => r.docId === 'local-same-id')).toHaveLength(2);
      expect(afterComposite.records.cached_docs.filter((r) => r.docId === 'local-same-id')).toHaveLength(2);
      expect(afterComposite.records.cached_doc_bodies.filter((r) => r.docId === 'local-same-id')).toHaveLength(2);

      // 4. Create doc, trigger debounced draft + cursor writes, and immediately log out
      await createNewDocumentViaUi(page);
      await page.locator('.tt-title-input').fill('M33 消去確認文書');
      await setEditorBody(page, '平文シークレット本文\n2行目');
      await saveDocumentViaUi(page);

      const docs = await api.listDocuments('q=' + encodeURIComponent('M33 消去確認文書'));
      if (docs.documents.length > 0) {
        createdIds.push(docs.documents[0].id);
      }

      const snapBeforeLogout = await dumpIndexedDbSnapshot(page);
      const aliceOwnerId = snapBeforeLogout.records.auth_profile[0]?.user?.id;
      expect(aliceOwnerId).toBeTruthy();
      expect(countOwnerRecords(snapBeforeLogout, aliceOwnerId)).toBeGreaterThan(0);

      // Edit immediately before logout to arm the 400ms draft & cursor debounce timers
      await setEditorBody(page, '平文シークレット本文\nデバウンス窓内の追記');
      await page.locator('.tt-header').getByRole('button', { name: 'ログアウト' }).click();
      await expect(page.locator('.tt-modal-card')).toBeVisible();
      await page.locator('.tt-modal-card').getByRole('button', { name: '変更を破棄してログアウト' }).click();
      await page.locator('.tt-auth-card:not(.tt-auth-checking)').waitFor({ state: 'visible', timeout: 15_000 });

      // Wait well past 400ms debounce window to ensure no pending timer writes back after logout
      await page.waitForTimeout(800);
      const snapAfterLogout = await dumpIndexedDbSnapshot(page);
      expect(countOwnerRecords(snapAfterLogout, aliceOwnerId)).toBe(0);
      expect(snapAfterLogout.records.auth_profile).toHaveLength(0);
      // Other owner's records remain untouched
      expect(snapAfterLogout.records.drafts.some((r) => r.ownerId === 'legacy-u1')).toBe(true);

      // 5. All Sessions Revoked (全端末からログアウト) also erases all 8 stores without timer write-back
      //    (skipped in existing-account mode to avoid revoking other concurrent sessions of the shared account)
      if (!usingExisting) {
        await loginViaUi(page, auth.creds.username, auth.creds.password);
        await page.locator('.tt-doc-select-btn', { hasText: 'M33 消去確認文書' }).click();
        await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });
        await expect
          .poll(async () => countOwnerRecords(await dumpIndexedDbSnapshot(page), aliceOwnerId), { timeout: 10_000 })
          .toBeGreaterThan(0);

        await page.locator('.tt-user-pill-btn').click();
        await expect(page.locator('.tt-modal-card')).toBeVisible();
        await page.locator('.tt-modal-card').getByRole('button', { name: '全端末からログアウト' }).click();
        await page.locator('.tt-modal-card').getByRole('button', { name: '本当に全端末からログアウトする' }).click();
        await page.locator('.tt-auth-card:not(.tt-auth-checking)').waitFor({ state: 'visible', timeout: 15_000 });

        await page.waitForTimeout(800);
        const snapAfterRevokeAll = await dumpIndexedDbSnapshot(page);
        expect(countOwnerRecords(snapAfterRevokeAll, aliceOwnerId)).toBe(0);
        expect(snapAfterRevokeAll.records.auth_profile).toHaveLength(0);
      }

      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
    } finally {
      if (usingExisting && authCreds && createdIds.length > 0) {
        api.cookies.clear();
        await api.login(authCreds.username, authCreds.password).catch(() => {});
        for (const id of createdIds) {
          await api.softDeleteDocument(id).catch(() => {});
          await api.permanentDeleteDocument(id).catch(() => {});
        }
      }
      await context.close();
    }
  });

  test('Offline local logout, offline auth expiry rejection, X-TamaTsuzura-User-Id mismatch, SW allowlist & TOC escaping', async ({
    browser,
  }) => {
    const context = await browser.newContext({
      viewport: { width: 1280, height: 800 },
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      locale: 'ja-JP',
      extraHTTPHeaders: getExtraHeaders(),
    });
    const page = await context.newPage();
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();
    const baseUrl = getBaseUrl();
    const createdIds = [];
    let usingExisting = false;
    let authCreds = null;

    try {
      await openApp(page);
      const auth = await loginOrRegisterShared(page, api, 'm33b');
      usingExisting = auth.usingExisting;
      authCreds = auth.creds;
      test.skip(!auth.creds, 'registration_enabled=false and no existing credentials supplied');
      await api.login(auth.creds.username, auth.creds.password);

      // 1. Create document with adversarial TOC heading to verify TOC label escaping in real Wasm
      await createNewDocumentViaUi(page);
      await page.locator('.tt-title-input').fill('M33 SW・オフライン検証');
      await setEditorBody(page, '# 見出し](https://evil.example)[攻撃\n\n本文テキスト');
      await saveDocumentViaUi(page);
      const docs = await api.listDocuments('q=' + encodeURIComponent('M33 SW・オフライン検証'));
      const docId = docs.documents[0].id;
      createdIds.push(docId);

      // Run bundled TOC extension via unified launcher -> Commands tab and check escaping + preview safety
      await page.locator('.tt-header .tt-launcher-trigger-btn').click();
      await expect(page.locator('.tt-command-palette')).toBeVisible();
      await page.locator('.tt-command-palette').getByRole('tab', { name: 'コマンド' }).click();
      await page.locator('.tt-command-palette').getByRole('button', { name: /目次 \(TOC\)/ }).click();
      await expect.poll(async () => getEditorBody(page), { timeout: 10_000 }).toContain('<!-- TOC -->');
      const bodyWithToc = await getEditorBody(page);
      expect(bodyWithToc).toContain('\\]');
      expect(bodyWithToc).toContain('\\[');
      // Switch to split preview and verify the generated TOC list contains only an internal anchor link (no injected external link)
      await page.getByRole('tab', { name: '分割' }).click();
      await expect(page.locator('.tt-md-preview')).toBeVisible();
      const tocEvilLinks = await page.locator('.tt-md-preview ul a[href*="evil.example"]').count();
      expect(tocEvilLinks).toBe(0);
      const tocInternalLinks = await page.locator('.tt-md-preview ul a[href^="#tt-md-h-"]').count();
      expect(tocInternalLinks).toBe(1);
      await saveDocumentViaUi(page);

      const snapOnline = await dumpIndexedDbSnapshot(page);
      const ownerId = snapOnline.records.auth_profile[0]?.user?.id;
      expect(ownerId).toBeTruthy();

      // 2. Service Worker strict App Shell allowlist and query-string / non-shell / api.cgi non-caching
      //    (Cache-Control: no-store / private / Set-Cookie on allowlisted shell assets is verified in src/client/web/sw.test.mjs,
      //     as standard Playwright context.route does not intercept outbound fetches initiated inside a Service Worker.)
      const isSecureWithSw = await page.evaluate(() => window.isSecureContext && 'serviceWorker' in navigator);
      const swControlling = await ensureServiceWorkerControlling(page);
      if (isSecureWithSw) {
        expect(swControlling).toBe(true);
      }
      if (swControlling) {
        await page.evaluate(async (originBase) => {
          const cssHref =
            document.querySelector('link[rel="stylesheet"]')?.getAttribute('href') || '/styles.css';
          const cssUrl = new URL(cssHref, window.location.origin);
          const targets = [
            `${cssUrl.origin}${cssUrl.pathname}?cache_bust=m33`,
            `${originBase}/nonexistent-secret-m33.txt`,
            `${originBase}/api/health`,
            `${originBase}/api.cgi/api/health`,
            `${originBase}/%61pi.cgi/api/health`,
          ];
          for (const url of targets) {
            await fetch(url, { credentials: 'include' }).catch(() => {});
          }
        }, baseUrl);

        const cachedUrls = await page.evaluate(async () => {
          const urls = [];
          const keys = await caches.keys();
          for (const k of keys) {
            const c = await caches.open(k);
            const reqs = await c.keys();
            for (const r of reqs) {
              urls.push(r.url);
            }
          }
          return urls;
        });
        expect(cachedUrls.length).toBeGreaterThan(0);
        for (const rawUrl of cachedUrls) {
          const u = new URL(rawUrl);
          expect(u.search).toBe('');
          expect(u.pathname.toLowerCase()).not.toContain('/api/');
          expect(u.pathname.toLowerCase()).not.toContain('/api.cgi');
          expect(u.pathname).not.toContain('nonexistent-secret-m33');
        }
      }

      // 3. Offline auth expiry rejection: tamper auth_profile to expired timestamp, go offline, reload
      if (swControlling) {
        await page.evaluate(
          () =>
            new Promise((resolve, reject) => {
              const req = indexedDB.open('tamatsuzura', 10);
              req.onerror = () => reject(req.error);
              req.onsuccess = () => {
                const db = req.result;
                const tx = db.transaction('auth_profile', 'readwrite');
                const store = tx.objectStore('auth_profile');
                const getReq = store.get('current');
                getReq.onsuccess = () => {
                  const rec = getReq.result;
                  if (rec) {
                    rec.cachedAt = '2020-01-01T00:00:00Z';
                    rec.sessionExpiresAt = '2020-01-02T00:00:00Z';
                    store.put(rec);
                  }
                };
                tx.oncomplete = () => {
                  db.close();
                  resolve();
                };
                tx.onerror = () => {
                  db.close();
                  reject(tx.error);
                };
              };
            })
        );
        await context.setOffline(true);
        await page.reload({ waitUntil: 'domcontentloaded' });
        await page.locator('.tt-auth-card:not(.tt-auth-checking)').waitFor({ state: 'visible', timeout: 30_000 });
        await expect(page.locator('.tt-banner-error')).toContainText('オフライン認証キャッシュの有効期限が切れたため');

        const snapAfterExpiry = await dumpIndexedDbSnapshot(page);
        expect(snapAfterExpiry.records.auth_profile).toHaveLength(0);
        expect(snapAfterExpiry.records.cached_docs.filter((r) => r.ownerId === ownerId)).toHaveLength(0);
        expect(snapAfterExpiry.records.cached_doc_bodies.filter((r) => r.ownerId === ownerId)).toHaveLength(0);

        await context.setOffline(false);
        await loginViaUi(page, auth.creds.username, auth.creds.password);
        await page.locator('.tt-doc-select-btn', { hasText: 'M33 SW・オフライン検証' }).click();
        await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });
      }

      // 4. Offline local logout clears all 8 IndexedDB stores for ownerId
      await context.setOffline(true);
      await expect(page.locator('.tt-badge-offline')).toBeVisible();
      await page.locator('.tt-header').getByRole('button', { name: 'ログアウト' }).click();
      await expect(page.locator('.tt-modal-card')).toContainText('オフラインでのローカルログアウト');
      await page.locator('.tt-modal-card').getByRole('button', { name: '端末データを消去してログアウト' }).click();
      await page.locator('.tt-auth-card:not(.tt-auth-checking)').waitFor({ state: 'visible', timeout: 15_000 });
      await page.waitForTimeout(700);

      const snapAfterOfflineLogout = await dumpIndexedDbSnapshot(page);
      expect(countOwnerRecords(snapAfterOfflineLogout, ownerId)).toBe(0);
      expect(snapAfterOfflineLogout.records.auth_profile).toHaveLength(0);

      // 5. X-TamaTsuzura-User-Id header mismatch resets workspace immediately without caching foreign doc
      await context.setOffline(false);
      await loginViaUi(page, auth.creds.username, auth.creds.password);

      await page.route(`**/api/documents/${docId}`, async (route) => {
        if (route.request().method() === 'GET') {
          await route.fulfill({
            status: 200,
            contentType: 'application/json',
            headers: {
              'X-TamaTsuzura-User-Id': 'user-foreign-999',
              'Cache-Control': 'no-store',
            },
            body: JSON.stringify({
              id: docId,
              title: 'FOREIGN SECRET TITLE',
              body: 'FOREIGN SECRET BODY',
              format: 'markdown',
              folder: null,
              tags: [],
              revision: 99,
              created_at: '2026-11-20T00:00:00Z',
              updated_at: '2026-11-20T00:00:00Z',
              deleted_at: null,
            }),
          });
        } else {
          await route.continue();
        }
      });

      await page.locator('.tt-doc-select-btn', { hasText: 'M33 SW・オフライン検証' }).click();
      await page.locator('.tt-auth-card:not(.tt-auth-checking)').waitFor({ state: 'visible', timeout: 15_000 });
      await expect(page.locator('.tt-banner-error')).toContainText(
        '別タブでログアウトまたはアカウント切替が行われたため、作業画面をリセットしました。'
      );

      const snapAfterMismatch = await dumpIndexedDbSnapshot(page);
      const hasForeignCached = ALL_USER_STORES.some((storeName) =>
        (snapAfterMismatch.records[storeName] || []).some((r) => JSON.stringify(r).includes('FOREIGN SECRET'))
      );
      expect(hasForeignCached).toBe(false);

      await page.unroute(`**/api/documents/${docId}`);
      expect(pageErrors).toEqual([]);
      // Ignore expected network errors caused by intentional offline reload / nonexistent fetch tests
      const unexpectedConsoleErrors = consoleErrors.filter(
        (msg) =>
          !msg.includes('Failed to load resource') &&
          !msg.includes('ERR_INTERNET_DISCONNECTED') &&
          !msg.includes('nonexistent-secret-m33') &&
          !msg.includes('404')
      );
      expect(unexpectedConsoleErrors).toEqual([]);
    } finally {
      await context.setOffline(false).catch(() => {});
      if (usingExisting && authCreds && createdIds.length > 0) {
        api.cookies.clear();
        await api.login(authCreds.username, authCreds.password).catch(() => {});
        for (const id of createdIds) {
          await api.softDeleteDocument(id).catch(() => {});
          await api.permanentDeleteDocument(id).catch(() => {});
        }
      }
      await context.close();
    }
  });

  test('Multi-tab auth switch (User A logout -> User B login) resets Tab 2 without leaking into User A IndexedDB', async ({
    browser,
  }) => {
    const api = new LiveApiClient();
    const health = await api.health();
    const context = await browser.newContext({
      viewport: { width: 1280, height: 800 },
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      locale: 'ja-JP',
      extraHTTPHeaders: getExtraHeaders(),
    });
    const tab1 = await context.newPage();
    const { pageErrors: tab1Errors, consoleErrors: tab1Console } = attachErrorCollectors(tab1);
    let tab2;
    let tab2Errors = [];
    let tab2Console = [];

    try {
      await openApp(tab1);
      const authA = await loginOrRegisterShared(tab1, api, 'm33mtA');
      test.skip(
        !authA.creds || authA.usingExisting || !health.registration_enabled,
        'Requires two distinct users with registration enabled'
      );

      // Prepare User A document
      await createNewDocumentViaUi(tab1);
      await tab1.locator('.tt-title-input').fill('M33 マルチタブA文書');
      await setEditorBody(tab1, 'ユーザーAの本文');
      await saveDocumentViaUi(tab1);

      const snapA = await dumpIndexedDbSnapshot(tab1);
      const userAId = snapA.records.auth_profile[0]?.user?.id;
      expect(userAId).toBeTruthy();

      // Open Tab 2 in the SAME browser context (shared cookies + BroadcastChannel + IndexedDB)
      tab2 = await context.newPage();
      const tab2Collectors = attachErrorCollectors(tab2);
      tab2Errors = tab2Collectors.pageErrors;
      tab2Console = tab2Collectors.consoleErrors;

      await openApp(tab2);
      await tab2.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
      await tab2.locator('.tt-doc-select-btn', { hasText: 'M33 マルチタブA文書' }).click();
      await tab2.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });
      await setEditorBody(tab2, 'タブ2の未保存追記');

      // In Tab 1: log out User A, then log in/register User B and create User B secret doc
      await tab1.locator('.tt-header').getByRole('button', { name: 'ログアウト' }).click();
      await tab1.locator('.tt-auth-card:not(.tt-auth-checking)').waitFor({ state: 'visible', timeout: 15_000 });

      // Tab 2 must immediately reset on TabAuthStateChanged(Nothing)
      await tab2.locator('.tt-auth-card:not(.tt-auth-checking)').waitFor({ state: 'visible', timeout: 15_000 });
      await expect(tab2.locator('.tt-banner-error')).toContainText(
        '別タブでログアウトまたはアカウント切替が行われたため、作業画面をリセットしました。'
      );

      const sharedBob = loadSharedSecondaryUser();
      const bob = sharedBob || makeTestUser('m33mtB');
      if (sharedBob) {
        await loginViaUi(tab1, bob.username, bob.password);
      } else {
        await registerViaUi(tab1, bob.username, bob.password, 'ボブM33');
        saveSharedSecondaryUser(bob);
      }

      await createNewDocumentViaUi(tab1);
      await tab1.locator('.tt-title-input').fill('ボブ極秘文書M33');
      await setEditorBody(tab1, 'BOB_ONLY_SECRET_PAYLOAD');
      await saveDocumentViaUi(tab1);

      await tab1.waitForTimeout(700);
      const snapAfterSwitch = await dumpIndexedDbSnapshot(tab1);
      const userBId = snapAfterSwitch.records.auth_profile[0]?.user?.id;
      expect(userBId).toBeTruthy();
      expect(userBId).not.toBe(userAId);
      // User B's document metadata is cached in cached_docs (without body) and body in cached_doc_bodies under User B's ownerId
      const cachedMetaForUserB = (snapAfterSwitch.records.cached_docs || []).some(
        (r) => r.ownerId === userBId && r.summary?.title === 'ボブ極秘文書M33' && r.document === undefined
      );
      const cachedBodyForUserB = (snapAfterSwitch.records.cached_doc_bodies || []).some(
        (r) => r.ownerId === userBId && r.body === 'BOB_ONLY_SECRET_PAYLOAD'
      );
      expect(cachedMetaForUserB).toBe(true);
      expect(cachedBodyForUserB).toBe(true);
      // User A must have 0 records and zero User B data under User A's ownerId
      expect(countOwnerRecords(snapAfterSwitch, userAId)).toBe(0);
      const leakedToUserA = ALL_USER_STORES.some((storeName) =>
        (snapAfterSwitch.records[storeName] || []).some(
          (r) => r.ownerId === userAId && JSON.stringify(r).includes('BOB_ONLY_SECRET_PAYLOAD')
        )
      );
      expect(leakedToUserA).toBe(false);

      expect(tab1Errors).toEqual([]);
      expect(tab1Console).toEqual([]);
      expect(tab2Errors).toEqual([]);
      expect(tab2Console).toEqual([]);
    } finally {
      await context.close();
    }
  });

  test('Trusted Types CSP locks down DOM XSS sinks while Service Worker, CodeMirror 6, and Markdown preview run cleanly', async ({
    browser,
  }) => {
    const context = await browser.newContext({
      viewport: { width: 1280, height: 800 },
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      locale: 'ja-JP',
      extraHTTPHeaders: getExtraHeaders(),
    });
    const page = await context.newPage();
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();
    const baseUrl = getBaseUrl();
    const createdIds = [];
    let usingExisting = false;
    let authCreds = null;

    try {
      await page.addInitScript(() => {
        window.__ttCspViolations = [];
        document.addEventListener('securitypolicyviolation', (ev) => {
          window.__ttCspViolations.push({
            effectiveDirective: ev.effectiveDirective,
            violatedDirective: ev.violatedDirective,
            blockedURI: ev.blockedURI,
            sample: ev.sample,
          });
        });
      });

      const rootResponse = await page.goto(`${baseUrl}/`, { waitUntil: 'domcontentloaded' });
      expect(rootResponse).toBeTruthy();
      const cspHeader = (await rootResponse.headerValue('content-security-policy')) || '';
      expect(cspHeader).toContain("require-trusted-types-for 'script'");
      expect(cspHeader).toContain('trusted-types tamatsuzura-sw');

      await page.locator('.tt-shell, .tt-auth-card').first().waitFor({ state: 'visible', timeout: 30_000 });

      // Ensure Service Worker registration completes cleanly under Trusted Types on secure contexts
      const swResult = await page.evaluate(async () => {
        if (!window.isSecureContext || !('serviceWorker' in navigator)) {
          return { checked: false, active: false };
        }
        const reg = await navigator.serviceWorker.ready;
        return { checked: true, active: Boolean(reg && reg.active) };
      });
      if (swResult.checked) {
        expect(swResult.active).toBe(true);
      }

      // Exercise CodeMirror 6 editor mounting, rich Markdown editing, and Split/Preview rendering
      // under active Trusted Types enforcement and securitypolicyviolation monitoring.
      const auth = await loginOrRegisterShared(page, api, 'm33tt');
      if (auth.creds) {
        usingExisting = auth.usingExisting;
        authCreds = auth.creds;
        await createNewDocumentViaUi(page);
        await page.locator('.tt-title-input').fill('Trusted Types 検証文書');
        await setEditorBody(
          page,
          [
            '# Trusted Types 見出し',
            '',
            '- [x] CodeMirror 6 入力',
            '- [ ] Markdown プレビュー描画',
            '',
            '```js',
            'const x = "<b>escaped</b>";',
            '```',
            '',
            '[安全リンク](https://example.com) と｜漢字《かんじ》',
          ].join('\n')
        );
        await saveDocumentViaUi(page);
        const urlDocMatch = page.url().match(/\/documents\/([A-Za-z0-9_-]{1,64})\/?$/);
        if (urlDocMatch) {
          createdIds.push(urlDocMatch[1]);
        }
        await page.locator('.tt-mode-switch').getByRole('tab', { name: '分割' }).click();
        const preview = page.locator('.tt-preview-pane');
        await preview.waitFor({ state: 'visible', timeout: 10_000 });
        await expect(preview).toContainText('Trusted Types 見出し');
        await expect(preview).toContainText('CodeMirror 6 入力');
        await expect(preview.locator('ruby rt')).toContainText('かんじ');
      }

      // Zero CSP / Trusted Types violations and zero console/page errors across boot, SW, editor, and preview
      const bootViolations = await page.evaluate(() => window.__ttCspViolations.slice());
      expect(bootViolations).toEqual([]);
      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);

      // Verify browser actively blocks raw innerHTML injection and unauthorized/duplicate policies
      // (eager policy initialization locks the tamatsuzura-sw slot even on non-secure HTTP origins)
      const ttChecks = await page.evaluate(() => {
        const hasTrustedTypes = Boolean(window.trustedTypes && typeof window.trustedTypes.createPolicy === 'function');
        let innerHtmlBlocked = false;
        let unauthorizedPolicyBlocked = false;
        let duplicatePolicyBlocked = false;
        try {
          const el = document.createElement('div');
          el.innerHTML = '<span>should-be-blocked</span>';
        } catch (err) {
          innerHtmlBlocked = err instanceof TypeError;
        }
        if (hasTrustedTypes) {
          try {
            window.trustedTypes.createPolicy('unauthorized-test-policy', { createHTML: (s) => s });
          } catch (err) {
            unauthorizedPolicyBlocked = err instanceof TypeError;
          }
          try {
            window.trustedTypes.createPolicy('tamatsuzura-sw', { createScriptURL: (s) => s });
          } catch (err) {
            duplicatePolicyBlocked = err instanceof TypeError;
          }
        }
        return {
          hasTrustedTypes,
          innerHtmlBlocked,
          unauthorizedPolicyBlocked,
          duplicatePolicyBlocked,
        };
      });

      expect(ttChecks.hasTrustedTypes).toBe(true);
      expect(ttChecks.innerHtmlBlocked).toBe(true);
      expect(ttChecks.unauthorizedPolicyBlocked).toBe(true);
      expect(ttChecks.duplicatePolicyBlocked).toBe(true);
      expect(pageErrors).toEqual([]);
    } finally {
      if (usingExisting && authCreds && createdIds.length > 0) {
        api.cookies.clear();
        await api.login(authCreds.username, authCreds.password).catch(() => {});
        for (const id of createdIds) {
          await api.softDeleteDocument(id).catch(() => {});
          await api.permanentDeleteDocument(id).catch(() => {});
        }
      }
      await context.close();
    }
  });
});
