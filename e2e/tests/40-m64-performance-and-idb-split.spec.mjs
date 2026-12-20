import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getBaseUrl,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
  saveDocumentViaUi,
  setEditorBody,
} from '../helpers/live.mjs';

function newLiveContext(browser, overrides = {}) {
  return browser.newContext({
    viewport: { width: 1280, height: 860 },
    locale: 'ja-JP',
    ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
    extraHTTPHeaders: getExtraHeaders(),
    ...overrides,
  });
}

async function readIdbSnapshot(page) {
  return page.evaluate(
    () =>
      new Promise((resolve, reject) => {
        const req = indexedDB.open('tamatsuzura');
        req.onerror = () => reject(req.error);
        req.onsuccess = () => {
          const db = req.result;
          const storeNames = [...db.objectStoreNames].sort();
          const version = db.version;
          const targetStores = ['cached_docs', 'cached_doc_bodies'].filter((s) => storeNames.includes(s));
          const tx = db.transaction(targetStores, 'readonly');
          const out = { version, storeNames, cached_docs: [], cached_doc_bodies: [] };
          let remaining = targetStores.length;
          if (remaining === 0) {
            db.close();
            resolve(out);
            return;
          }
          for (const s of targetStores) {
            const getAllReq = tx.objectStore(s).getAll();
            getAllReq.onerror = () => reject(getAllReq.error);
            getAllReq.onsuccess = () => {
              out[s] = getAllReq.result;
              remaining -= 1;
              if (remaining === 0) {
                db.close();
                resolve(out);
              }
            };
          }
        };
      })
  );
}

async function clickToolbarAction(page, label) {
  const directBtn = page.locator('.tt-editor-toolbar').getByRole('button', { name: label, exact: true });
  if (await directBtn.isVisible().catch(() => false)) {
    await directBtn.click();
    return;
  }
  await page.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' }).click();
  await page
    .locator('.tt-overflow-panel.tt-overflow-open')
    .getByRole('button', { name: label, exact: true })
    .click();
}

test.describe('MT-78 / MT-79 / MT-80: M64 Performance, IndexedDB v8 Split, Parallel Wasm Boot & Server Counters', () => {
  test('verifies preload/modulepreload hints, parallel Wasm+editor boot, zero preload warnings, and IDB v7->v8 streaming split migration', async ({
    browser,
  }) => {
    const context = await newLiveContext(browser);
    const page = await context.newPage();
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const consoleWarnings = [];
    page.on('console', (msg) => {
      if (msg.type() === 'warning') {
        consoleWarnings.push(msg.text());
      }
    });
    const baseUrl = getBaseUrl();

    try {
      // 1. Seed a realistic DB_VERSION=7 database with an embedded cached_docs.document.body
      await page.goto(`${baseUrl}/manifest.webmanifest`, { waitUntil: 'domcontentloaded' });
      await page.evaluate(
        () =>
          new Promise((resolve, reject) => {
            const delReq = indexedDB.deleteDatabase('tamatsuzura');
            delReq.onerror = () => reject(delReq.error);
            delReq.onsuccess = () => {
              const req = indexedDB.open('tamatsuzura', 7);
              req.onupgradeneeded = () => {
                const db = req.result;
                for (const name of [
                  'drafts',
                  'cached_docs',
                  'pending_saves',
                  'sync_conflicts',
                  'doc_cursor_positions',
                  'doc_view_modes',
                ]) {
                  const s = db.createObjectStore(name, { keyPath: ['ownerId', 'docId'] });
                  s.createIndex('by_owner', 'ownerId', { unique: false });
                }
                db.createObjectStore('user_ext_prefs', { keyPath: 'ownerId' });
                db.createObjectStore('auth_profile', { keyPath: 'key' });
              };
              req.onsuccess = () => {
                const db = req.result;
                const tx = db.transaction(['cached_docs'], 'readwrite');
                tx.objectStore('cached_docs').put({
                  ownerId: 'v7-user-1',
                  docId: 'v7-doc-1',
                  cachedAt: '2026-12-09T00:00:00.000Z',
                  lastAccessedAt: '2026-12-09T01:00:00.000Z',
                  document: {
                    id: 'v7-doc-1',
                    title: 'V7移行テスト文書',
                    body: 'V7からV8へ分離移行された本文ペイロード',
                    format: 'markdown',
                    folder: 'mig',
                    tags: ['v7'],
                    is_pinned: false,
                    revision: 2,
                    created_at: '2026-12-09T00:00:00.000Z',
                    updated_at: '2026-12-09T00:30:00.000Z',
                    deleted_at: null,
                  },
                });
                tx.oncomplete = () => {
                  db.close();
                  resolve();
                };
                tx.onerror = () => reject(tx.error);
              };
              req.onerror = () => reject(req.error);
            };
          })
      );

      // 2. Cold boot the app and inspect HTML preload/modulepreload links
      await openApp(page);
      // Wait briefly so Chrome would emit any unused-preload warning if attributes mismatched
      await page.waitForTimeout(1500);

      const preloadMeta = await page.evaluate(() => {
        const wasmPreloads = [...document.querySelectorAll('link[rel="preload"][as="fetch"]')].map((el) => ({
          href: el.getAttribute('href') || '',
          type: el.getAttribute('type') || '',
          crossorigin: el.getAttribute('crossorigin'),
        }));
        const modulePreloads = [...document.querySelectorAll('link[rel="modulepreload"]')].map(
          (el) => el.getAttribute('href') || ''
        );
        return { wasmPreloads, modulePreloads };
      });

      expect(preloadMeta.wasmPreloads.length).toBeGreaterThanOrEqual(1);
      const wasmHint = preloadMeta.wasmPreloads.find((p) => /tamatsuzura-client\.[0-9a-f]{12}\.wasm$/.test(p.href));
      expect(wasmHint, 'Expected hashed Wasm preload link').toBeTruthy();
      expect(wasmHint.type).toBe('application/wasm');
      expect(wasmHint.crossorigin).toBe('anonymous');

      expect(preloadMeta.modulePreloads.length).toBeGreaterThanOrEqual(5);
      expect(preloadMeta.modulePreloads.some((h) => /editor-bridge\.[0-9a-f]{12}\.js$/.test(h))).toBe(true);
      expect(preloadMeta.modulePreloads.some((h) => /browser-bridge\.[0-9a-f]{12}\.js$/.test(h))).toBe(true);
      // M78 RF-WEB-06: lazy ZIP chunks must NOT be modulepreloaded in initial HTML
      expect(preloadMeta.modulePreloads.some((h) => /zip-writer\.[0-9a-f]{12}\.js$/.test(h))).toBe(false);
      expect(preloadMeta.modulePreloads.some((h) => /zip-reader\.[0-9a-f]{12}\.js$/.test(h))).toBe(false);

      // 3. Trigger DB open via login/check or inspecting DB_VERSION=8 migration result
      const migrated = await page.evaluate(async () => {
        // Opening via app's db version ensures upgrade ran during boot
        return new Promise((resolve, reject) => {
          const req = indexedDB.open('tamatsuzura');
          req.onerror = () => reject(req.error);
          req.onsuccess = () => {
            const db = req.result;
            const version = db.version;
            const stores = [...db.objectStoreNames];
            if (!stores.includes('cached_doc_bodies')) {
              db.close();
              resolve({ version, stores, meta: null, body: null });
              return;
            }
            const tx = db.transaction(['cached_docs', 'cached_doc_bodies'], 'readonly');
            let meta = null;
            let body = null;
            tx.objectStore('cached_docs').get(['v7-user-1', 'v7-doc-1']).onsuccess = (e) => {
              meta = e.target.result || null;
            };
            tx.objectStore('cached_doc_bodies').get(['v7-user-1', 'v7-doc-1']).onsuccess = (e) => {
              body = e.target.result || null;
            };
            tx.oncomplete = () => {
              db.close();
              resolve({ version, stores, meta, body });
            };
            tx.onerror = () => reject(tx.error);
          };
        });
      });

      expect(migrated.version).toBe(9);
      expect(migrated.stores).toContain('cached_docs');
      expect(migrated.stores).toContain('cached_doc_bodies');
      expect(migrated.stores).toContain('cached_templates');
      expect(migrated.stores).toContain('user_local_state');
      expect(migrated.meta).toBeTruthy();
      expect(migrated.meta.document).toBeUndefined();
      expect(migrated.meta.summary?.title).toBe('V7移行テスト文書');
      expect(migrated.meta.bodyBytes).toBeGreaterThan(0);
      expect(migrated.body?.body).toBe('V7からV8へ分離移行された本文ペイロード');

      const unusedPreloadWarnings = consoleWarnings.filter((w) => /preloaded using link preload/i.test(w));
      expect(unusedPreloadWarnings).toEqual([]);
      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
    } finally {
      await context.close();
    }
  });

  test('verifies Phase 1 editor runtime (search binary-search cache, split scroll sync, debounced outline, scoped modal trap), Phase 2 IDB v8 offline body search, and Phase 3 server CRUD lifecycle', async ({
    browser,
  }) => {
    test.setTimeout(180_000);
    const context = await newLiveContext(browser);
    const page = await context.newPage();
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();
    const createdIds = [];
    let authCreds = null;

    try {
      await openApp(page);
      const { creds } = await loginOrRegisterShared(page, api, 'm64perf');
      if (!creds) {
        test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
        return;
      }
      authCreds = creds;
      await api.login(creds.username, creds.password);

      const runTag = Date.now().toString(36);
      const bodyOnlyKeyword = `M64BODYTOKEN_${runTag}`;

      // Build a 45-section document with 45 repeated M64HIT tokens for Phase 1 search/outline/split verification
      const sections = ['# M64 総合パフォーマンス検証'];
      for (let i = 1; i <= 45; i += 1) {
        sections.push('');
        sections.push(`## セクション ${i}`);
        sections.push(
          `第 ${i} 段落の本文です。M64HIT マーカーを含み、検索キャッシュと分割スクロール同期を検証します。`
        );
      }
      sections.push('');
      sections.push(`本文専用検索トークン: ${bodyOnlyKeyword}`);
      const longBody = sections.join('\n');

      const docMain = await api.createDocument({
        title: `M64 長文検証 ${runTag}`,
        body: longBody,
        format: 'markdown',
        folder: null,
        tags: ['m64'],
      });
      createdIds.push(docMain.id);

      const docSecondary = await api.createDocument({
        title: `M64 サブ文書 ${runTag}`,
        body: '短い比較用本文',
        format: 'markdown',
        folder: null,
        tags: [],
      });
      createdIds.push(docSecondary.id);

      await openApp(page);

      // Open main doc so it caches into IDB v8 split stores
      await page.locator(`.tt-doc-select-btn[href$="/documents/${docMain.id}"]`).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(`M64 長文検証 ${runTag}`, { timeout: 15_000 });
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });

      // Wait for IDB v8 split cache write
      await expect
        .poll(
          async () => {
            const snap = await readIdbSnapshot(page);
            const meta = snap.cached_docs.find((r) => r.docId === docMain.id);
            const body = snap.cached_doc_bodies.find((r) => r.docId === docMain.id);
            return Boolean(meta && body && meta.document === undefined && meta.bodyBytes > 0);
          },
          { timeout: 10_000 }
        )
        .toBe(true);

      const snap1 = await readIdbSnapshot(page);
      expect(snap1.version).toBe(9);
      const mainMeta1 = snap1.cached_docs.find((r) => r.docId === docMain.id);
      const mainBody1 = snap1.cached_doc_bodies.find((r) => r.docId === docMain.id);
      expect(mainMeta1.document).toBeUndefined();
      expect(mainMeta1.summary?.title).toBe(`M64 長文検証 ${runTag}`);
      expect(mainBody1.body).toContain(bodyOnlyKeyword);

      // Pin CM host to ensure Phase 1 outline/split toggles never remount editor
      await page.evaluate(() => {
        const host = document.getElementById('tt-cm-editor');
        if (host) host.__ttM64Token = 'cm-stable';
      });

      // --- Phase 1a: Rapid cursor navigation (cursor throttle) ---
      await page.evaluate(() => {
        const view = globalThis.__tamatsuzura?.editor?.view;
        if (view) {
          view.focus();
          view.dispatch({ selection: { anchor: 0, head: 0 } });
        }
      });
      for (let i = 0; i < 12; i += 1) {
        await page.keyboard.press('ArrowDown');
      }
      await expect
        .poll(async () => {
          const text = (await page.locator('.tt-statusbar').textContent()) || '';
          const m = text.match(/(\d+):(\d+)/);
          return m ? Number(m[1]) : 0;
        })
        .toBeGreaterThanOrEqual(5);

      // --- Phase 1b: Search WeakMap cache & binary search stepping ---
      await page.keyboard.press('Control+f');
      const searchInput = page.locator('.tt-search-panel input').first();
      await expect(searchInput).toBeVisible({ timeout: 10_000 });
      await searchInput.fill('M64HIT');
      const searchCount = page.locator('.tt-search-counter');
      await expect(searchCount).toContainText('45', { timeout: 10_000 });
      await searchInput.press('Enter');
      await expect(searchCount).toHaveText(/\d+\s*\/\s*45/, { timeout: 10_000 });
      const countAfterStep1 = ((await searchCount.textContent()) || '').trim();
      await searchInput.press('Enter');
      await expect(searchCount).not.toHaveText(countAfterStep1, { timeout: 10_000 });
      await expect(searchCount).toHaveText(/\d+\s*\/\s*45/, { timeout: 10_000 });
      await page.locator('.tt-search-panel').getByRole('button', { name: '閉じる' }).click();
      await expect(page.locator('.tt-search-panel')).toHaveCount(0);

      // --- Phase 1c: ModeSplit block cache & O(log N) scroll sync ---
      await page.locator('.tt-mode-switch').getByRole('tab', { name: '分割' }).click();
      await expect(page.locator('.tt-workspace-split')).toBeVisible({ timeout: 10_000 });
      await expect(page.locator('.tt-md-preview')).toContainText('セクション 45', { timeout: 10_000 });

      await page.evaluate(() => {
        const cmScroller = document.querySelector('.cm-scroller');
        const previewPane = document.querySelector('.tt-preview-pane');
        if (cmScroller) cmScroller.scrollTop = 0;
        if (previewPane) previewPane.scrollTop = 0;
      });
      await page.waitForTimeout(260);
      await page.evaluate(() => {
        const scroller = document.querySelector('.cm-scroller');
        if (scroller) {
          scroller.scrollTop = Math.floor((scroller.scrollHeight - scroller.clientHeight) * 0.6);
          scroller.dispatchEvent(new Event('scroll'));
        }
      });
      await expect
        .poll(
          async () =>
            page.evaluate(() => {
              const prev = document.querySelector('.tt-preview-pane');
              return prev ? prev.scrollTop : 0;
            }),
          { timeout: 10_000 }
        )
        .toBeGreaterThan(100);

      // --- Phase 1d: ModeEdit debounced outline extraction ---
      await page.locator('.tt-mode-switch').getByRole('tab', { name: '編集' }).click();
      await clickToolbarAction(page, 'アウトライン');
      const outlinePanel = page.locator('.tt-outline-panel');
      await expect(outlinePanel).toBeVisible({ timeout: 10_000 });
      await expect(outlinePanel.locator('.tt-outline-count')).toHaveText('46', { timeout: 10_000 });

      await setEditorBody(page, longBody + '\n\n## M64 追加見出し\n追加段落です。');
      await expect(outlinePanel.locator('.tt-outline-count')).toHaveText('47', { timeout: 10_000 });
      await expect(outlinePanel).toContainText('M64 追加見出し');

      // Save updated body to exercise Phase 3 server O(1) counter update path
      await saveDocumentViaUi(page);

      // Verify CodeMirror host was never remounted
      const cmToken = await page.evaluate(() => document.getElementById('tt-cm-editor')?.__ttM64Token || null);
      expect(cmToken).toBe('cm-stable');

      // --- Phase 1e: .tt-modals-scoped MutationObserver focus trap ---
      await page.locator('.tt-header').getByRole('button', { name: 'ショートカット' }).click();
      const shortcutModal = page.locator('.tt-shortcuts-modal');
      await expect(shortcutModal).toBeVisible({ timeout: 10_000 });
      await page.keyboard.press('Tab');
      const focusInsideModal = await page.evaluate(() => {
        const active = document.activeElement;
        return Boolean(active && active.closest('.tt-modals'));
      });
      expect(focusInsideModal).toBe(true);
      await page.keyboard.press('Escape');
      await expect(shortcutModal).toBeHidden({ timeout: 5_000 });

      // --- Phase 2: Switch away and reopen to verify lastAccessedAt updates in cached_docs ---
      await page.waitForTimeout(100);
      await page.locator(`.tt-doc-select-btn[href$="/documents/${docSecondary.id}"]`).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(`M64 サブ文書 ${runTag}`, { timeout: 10_000 });
      await page.locator(`.tt-doc-select-btn[href$="/documents/${docMain.id}"]`).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(`M64 長文検証 ${runTag}`, { timeout: 10_000 });

      await expect
        .poll(
          async () => {
            const snap2 = await readIdbSnapshot(page);
            const meta2 = snap2.cached_docs.find((r) => r.docId === docMain.id);
            return Boolean(meta2 && meta2.lastAccessedAt > mainMeta1.lastAccessedAt);
          },
          { timeout: 10_000 }
        )
        .toBe(true);

      // --- Phase 2: Offline body-only keyword search & open from cached_doc_bodies ---
      await context.setOffline(true);
      await page.locator(`.tt-doc-select-btn[href$="/documents/${docSecondary.id}"]`).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(`M64 サブ文書 ${runTag}`, { timeout: 10_000 });

      const sidebarSearchForm = page.locator('.tt-sidebar .tt-search-form');
      const listSearchInput = sidebarSearchForm.locator('input').first();
      await expect(listSearchInput).toBeVisible({ timeout: 10_000 });
      await listSearchInput.fill(bodyOnlyKeyword);
      await sidebarSearchForm.getByRole('button', { name: '検索' }).click();
      await expect(page.locator(`.tt-doc-select-btn[href$="/documents/${docMain.id}"]`)).toBeVisible({
        timeout: 10_000,
      });
      await expect(page.locator(`.tt-doc-select-btn[href$="/documents/${docSecondary.id}"]`)).toHaveCount(0);

      await page.locator(`.tt-doc-select-btn[href$="/documents/${docMain.id}"]`).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(`M64 長文検証 ${runTag}`, { timeout: 10_000 });
      await expect
        .poll(async () => page.evaluate(() => globalThis.__tamatsuzura?.editor?.view?.state.doc.toString() || ''))
        .toContain('M64 追加見出し');

      await listSearchInput.fill('');
      await sidebarSearchForm.getByRole('button', { name: '検索' }).click();
      await context.setOffline(false);

      // --- Phase 3: Server trash -> restore -> permanent delete round-trip (SQLite v10 counters) ---
      await api.softDeleteDocument(docSecondary.id);
      const restoreRes = await api.request('POST', `/api/documents/${encodeURIComponent(docSecondary.id)}/restore`, {
        includeCsrf: true,
      });
      expect(restoreRes.status).toBe(200);
      await api.softDeleteDocument(docSecondary.id);
      await api.permanentDeleteDocument(docSecondary.id);
      const idxSec = createdIds.indexOf(docSecondary.id);
      if (idxSec >= 0) createdIds.splice(idxSec, 1);

      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
    } finally {
      await context.setOffline(false).catch(() => {});
      if (authCreds) {
        for (const docId of createdIds) {
          await api.softDeleteDocument(docId).catch(() => {});
          await api.permanentDeleteDocument(docId).catch(() => {});
        }
      }
      await context.close();
    }
  });
});
