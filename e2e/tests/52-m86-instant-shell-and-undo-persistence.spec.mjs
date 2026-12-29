import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getBaseUrl,
  getEditorBody,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
  openToolbarMoreMenu,
  saveDocumentViaUi,
} from '../helpers/live.mjs';

async function readDocUndoHistories(page) {
  return page.evaluate(
    () =>
      new Promise((resolve, reject) => {
        const req = indexedDB.open('tamatsuzura');
        req.onerror = () => reject(req.error);
        req.onsuccess = () => {
          const db = req.result;
          const version = db.version;
          if (!db.objectStoreNames.contains('doc_undo_histories')) {
            db.close();
            resolve({ version, rows: [] });
            return;
          }
          const tx = db.transaction('doc_undo_histories', 'readonly');
          const getAllReq = tx.objectStore('doc_undo_histories').getAll();
          let rows = [];
          getAllReq.onsuccess = () => {
            rows = Array.isArray(getAllReq.result) ? getAllReq.result : [];
          };
          tx.oncomplete = () => {
            db.close();
            resolve({ version, rows });
          };
          tx.onerror = () => {
            db.close();
            reject(tx.error);
          };
        };
      })
  );
}

async function waitForCachedDocAndAuthProfile(page, docId) {
  await expect
    .poll(
      () =>
        page.evaluate(
          (targetDocId) =>
            new Promise((resolve) => {
              const req = indexedDB.open('tamatsuzura');
              req.onerror = () => resolve(false);
              req.onsuccess = () => {
                const db = req.result;
                const needed = ['auth_profile', 'cached_docs', 'cached_doc_bodies'];
                if (!needed.every((s) => db.objectStoreNames.contains(s))) {
                  db.close();
                  resolve(false);
                  return;
                }
                const tx = db.transaction(needed, 'readonly');
                let hasAuth = false;
                let hasDoc = false;
                let hasBody = false;
                tx.objectStore('auth_profile').get('current').onsuccess = (ev) => {
                  hasAuth = Boolean(ev.target.result && ev.target.result.user && ev.target.result.user.id);
                };
                tx.objectStore('cached_docs').getAll().onsuccess = (ev) => {
                  const rows = Array.isArray(ev.target.result) ? ev.target.result : [];
                  hasDoc = rows.some((r) => r && r.docId === targetDocId);
                };
                tx.objectStore('cached_doc_bodies').getAll().onsuccess = (ev) => {
                  const rows = Array.isArray(ev.target.result) ? ev.target.result : [];
                  hasBody = rows.some((r) => r && r.docId === targetDocId && typeof r.body === 'string');
                };
                tx.oncomplete = () => {
                  db.close();
                  resolve(hasAuth && hasDoc && hasBody);
                };
                tx.onerror = () => {
                  db.close();
                  resolve(false);
                };
              };
            }),
          docId
        ),
      { timeout: 15_000 }
    )
    .toBe(true);
}

test.describe('MT-118 / MT-119 / MT-120: M87 Single-Paint Boot Unification (No Instant Shell), M86 Bounded Undo/Redo Persistence & PWA App Shortcuts', () => {
  test('renders Edit / Split / Preview modes in a single paint without #tt-instant-shell or auth-checking flash, persists bounded Undo+Redo across reload & ModePreview, rejects >256 KiB single step, and purges on remote mismatch / delete / logout', async ({
    browser,
  }) => {
    test.setTimeout(180_000);
    const context = await browser.newContext({
      viewport: { width: 1280, height: 820 },
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      locale: 'ja-JP',
      extraHTTPHeaders: getExtraHeaders(),
    });
    const page = await context.newPage();
    await page.addInitScript(() => {
      globalThis.__ttObservedInstantShellSnapshots = [];
      globalThis.__ttObservedAuthCheckingVisibleWithoutHandoff = 0;
      globalThis.__ttObservedHandoffRemovedBeforeTerminal = 0;
      globalThis.__ttObservedBootHandoffCount = 0;
      const containsNodeId = (node, id) =>
        Boolean(
          node &&
            node.nodeType === 1 &&
            (node.id === id || (typeof node.querySelector === 'function' && node.querySelector(`#${id}`)))
        );
      const checkAddedNode = (node) => {
        if (!node || node.nodeType !== 1) return;
        const instantEl =
          node.id === 'tt-instant-shell'
            ? node
            : typeof node.querySelector === 'function'
              ? node.querySelector('#tt-instant-shell')
              : null;
        if (instantEl) {
          globalThis.__ttObservedInstantShellSnapshots.push(instantEl.textContent || '');
        }
        if (containsNodeId(node, 'tt-boot-handoff')) {
          globalThis.__ttObservedBootHandoffCount += 1;
        }
        const checkingEl =
          node.classList && node.classList.contains('tt-auth-checking')
            ? node
            : typeof node.querySelector === 'function'
              ? node.querySelector('.tt-auth-checking')
              : null;
        if (checkingEl && !document.getElementById('tt-boot-handoff')) {
          const style = typeof getComputedStyle === 'function' ? getComputedStyle(checkingEl) : null;
          if (!style || Number.parseFloat(style.opacity || '1') > 0.01) {
            globalThis.__ttObservedAuthCheckingVisibleWithoutHandoff += 1;
          }
        }
      };
      const obs = new MutationObserver((records) => {
        for (const rec of records) {
          if (rec.addedNodes) {
            for (const n of rec.addedNodes) {
              checkAddedNode(n);
            }
          }
          if (rec.removedNodes) {
            for (const n of rec.removedNodes) {
              if (containsNodeId(n, 'tt-boot-handoff') && document.body?.querySelector('.tt-auth-checking')) {
                globalThis.__ttObservedHandoffRemovedBeforeTerminal += 1;
              }
            }
          }
        }
      });
      obs.observe(document, { childList: true, subtree: true });

      // Deterministically simulate mobile Wasm compile latency (> IndexedDB single-Tx preread)
      // when requested via sessionStorage, even when Service Worker Static Routing serves .wasm from Cache Storage.
      try {
        const delayMs = Number(sessionStorage.getItem('__ttSimulateWasmDelayMs') || '0');
        if (delayMs > 0 && typeof WebAssembly !== 'undefined') {
          if (typeof WebAssembly.instantiateStreaming === 'function') {
            const origStream = WebAssembly.instantiateStreaming.bind(WebAssembly);
            WebAssembly.instantiateStreaming = async (...args) => {
              const res = await origStream(...args);
              await new Promise((r) => setTimeout(r, delayMs));
              return res;
            };
          }
          if (typeof WebAssembly.instantiate === 'function') {
            const origInst = WebAssembly.instantiate.bind(WebAssembly);
            WebAssembly.instantiate = async (...args) => {
              const res = await origInst(...args);
              await new Promise((r) => setTimeout(r, delayMs));
              return res;
            };
          }
        }
      } catch {
        // Ignore sessionStorage restrictions on about:blank
      }
    });
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();
    const baseUrl = getBaseUrl();
    const createdIds = [];
    let authCreds = null;

    try {
      await openApp(page);
      const auth = await loginOrRegisterShared(page, api, 'm86p2');
      test.skip(!auth.creds, 'registration_enabled=false and no existing credentials supplied');
      authCreds = auth.creds;
      await api.login(authCreds.username, authCreds.password);

      const runTag = Date.now().toString(36);
      const doc = await api.createDocument({
        title: `M86 Undo検証 ${runTag}`,
        body: '初期行A',
        format: 'markdown',
        folder: null,
        tags: ['m86'],
      });
      createdIds.push(doc.id);

      const docOversized = await api.createDocument({
        title: `M86 超過検証 ${runTag}`,
        body: '先頭',
        format: 'markdown',
        folder: null,
        tags: ['m86'],
      });
      createdIds.push(docOversized.id);

      // 1. Open main document via deep-link and wait for IDB auth_profile + cached_doc_bodies
      await page.goto(`${baseUrl}/documents/${doc.id}`, { waitUntil: 'domcontentloaded' });
      await expect(page.locator('.tt-title-input')).toHaveValue(`M86 Undo検証 ${runTag}`, { timeout: 25_000 });
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });
      await waitForCachedDocAndAuthProfile(page, doc.id);

      // 2. Apply two distinct edit steps, then Undo once so BOTH Undo (depth 1) and Redo (depth 1) are active
      const cm = page.locator('.cm-content');
      await cm.click();
      await page.keyboard.press('End');
      await page.keyboard.insertText('\n追記ステップ1');
      // Separate CodeMirror history grouping via selection move before step 2
      await page.keyboard.press('Home');
      await page.keyboard.press('End');
      await page.keyboard.insertText('\n追記ステップ2');
      await expect.poll(() => getEditorBody(page), { timeout: 5_000 }).toBe('初期行A\n追記ステップ1\n追記ステップ2');

      await page.keyboard.press('ControlOrMeta+z');
      await expect.poll(() => getEditorBody(page), { timeout: 5_000 }).toBe('初期行A\n追記ステップ1');

      // Wait for draft + doc_undo_histories persistence
      await expect
        .poll(
          async () => {
            const snap = await readDocUndoHistories(page);
            const hit = snap.rows.find((r) => r.docId === doc.id);
            return hit
              ? {
                  version: snap.version,
                  hasUndo: (hit.history?.done?.length || 0) >= 1,
                  hasRedo: (hit.history?.undone?.length || 0) >= 1,
                }
              : null;
          },
          { timeout: 10_000 }
        )
        .toEqual({ version: 10, hasUndo: true, hasRedo: true });

      // Wait for debounced unsaved draft write in IndexedDB so reload restores "初期行A\n追記ステップ1"
      await expect
        .poll(
          () =>
            page.evaluate(
              (targetDocId) =>
                new Promise((resolve) => {
                  const req = indexedDB.open('tamatsuzura');
                  req.onerror = () => resolve('');
                  req.onsuccess = () => {
                    const db = req.result;
                    const tx = db.transaction('drafts', 'readonly');
                    tx.objectStore('drafts').getAll().onsuccess = (ev) => {
                      const rows = Array.isArray(ev.target.result) ? ev.target.result : [];
                      const hit = rows.find((r) => r && r.docId === targetDocId);
                      db.close();
                      resolve(hit ? hit.body : '');
                    };
                  };
                }),
              doc.id
            ),
          { timeout: 10_000 }
        )
        .toBe('初期行A\n追記ステップ1');

      // 3. Reload on /documents/<id> in ModeEdit with simulated 200ms mobile Wasm compile time:
      //    M87 guarantees #tt-instant-shell never mounts, #tt-boot-handoff bridges SessionBooting
      //    without auth-checking flash, firstEditorReadyMs is recorded without instantShellReadyMs,
      //    and Phase 2 Undo & Redo restoration remains intact.
      await page.evaluate(() => sessionStorage.setItem('__ttSimulateWasmDelayMs', '200'));
      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 25_000 });
      await page.evaluate(() => sessionStorage.removeItem('__ttSimulateWasmDelayMs'));

      await expect(page.locator('#tt-instant-shell')).toHaveCount(0);
      await expect(page.locator('#tt-boot-handoff')).toHaveCount(0);
      const editBootObs = await page.evaluate(() => ({
        instantSnapshots: globalThis.__ttObservedInstantShellSnapshots || [],
        authCheckingFlash: globalThis.__ttObservedAuthCheckingVisibleWithoutHandoff || 0,
        earlyHandoffRemovals: globalThis.__ttObservedHandoffRemovedBeforeTerminal || 0,
        handoffMounts: globalThis.__ttObservedBootHandoffCount || 0,
      }));
      expect(editBootObs.instantSnapshots).toEqual([]);
      expect(editBootObs.authCheckingFlash).toBe(0);
      expect(editBootObs.earlyHandoffRemovals).toBe(0);
      expect(editBootObs.handoffMounts).toBeGreaterThan(0);

      const diagAfterReload = await page.evaluate(async () => {
        const d = globalThis.__tamatsuzura?.diagnostics;
        return d && typeof d.readRuntimeDiagnosticsJson === 'function'
          ? JSON.parse(await d.readRuntimeDiagnosticsJson())
          : null;
      });
      expect(diagAfterReload).toBeTruthy();
      expect(diagAfterReload.bootPhases?.instantShellReadyMs).toBeUndefined();
      expect(typeof diagAfterReload.bootPhases?.firstEditorReadyMs).toBe('number');
      expect(diagAfterReload.bootPhases.firstEditorReadyMs).toBeGreaterThan(0);

      // Verify restored body, Redo (Ctrl+Y -> 追記ステップ2), and two Undos (Ctrl+Z x2 -> 初期行A)
      await expect.poll(() => getEditorBody(page), { timeout: 10_000 }).toBe('初期行A\n追記ステップ1');
      const undoBtn = page.locator('.tt-undo-redo-pair .tt-undo-redo-btn').nth(0);
      const redoBtn = page.locator('.tt-undo-redo-pair .tt-undo-redo-btn').nth(1);
      await expect(undoBtn).toBeEnabled({ timeout: 5_000 });
      await expect(redoBtn).toBeEnabled({ timeout: 5_000 });

      await redoBtn.click();
      await expect.poll(() => getEditorBody(page), { timeout: 5_000 }).toBe('初期行A\n追記ステップ1\n追記ステップ2');
      await undoBtn.click();
      await expect.poll(() => getEditorBody(page), { timeout: 5_000 }).toBe('初期行A\n追記ステップ1');
      // Undo remaining step(s) back to '初期行A', waiting for each step to settle before checking next click
      for (let guard = 0; guard < 8 && (await getEditorBody(page)) !== '初期行A'; guard += 1) {
        const prev = await getEditorBody(page);
        await undoBtn.click();
        await expect.poll(() => getEditorBody(page), { timeout: 5_000 }).not.toBe(prev);
      }
      await expect.poll(() => getEditorBody(page), { timeout: 5_000 }).toBe('初期行A');
      await expect(undoBtn).toBeDisabled({ timeout: 5_000 });
      for (let guard = 0; guard < 8 && (await getEditorBody(page)) !== '初期行A\n追記ステップ1'; guard += 1) {
        const prev = await getEditorBody(page);
        await redoBtn.click();
        await expect.poll(() => getEditorBody(page), { timeout: 5_000 }).not.toBe(prev);
      }
      await expect.poll(() => getEditorBody(page), { timeout: 5_000 }).toBe('初期行A\n追記ステップ1');

      // Save via UI, verify ModeSplit single-paint reload, then switch to ModePreview (unmounting CodeMirror),
      // reload in ModePreview (verifying single-paint Markdown HTML without raw <pre> instant shell), and switch back to Edit -> Undo still works!
      await saveDocumentViaUi(page);
      await page.getByRole('tab', { name: '分割' }).click();
      await expect(page.locator('.tt-workspace-split')).toBeVisible({ timeout: 10_000 });
      await expect(page.locator('.cm-content')).toBeVisible({ timeout: 10_000 });
      await expect(page.locator('.tt-preview-pane')).toContainText('追記ステップ1', { timeout: 10_000 });

      await page.evaluate(() => sessionStorage.setItem('__ttSimulateWasmDelayMs', '180'));
      await page.reload({ waitUntil: 'domcontentloaded' });
      await expect(page.locator('.tt-workspace-split')).toBeVisible({ timeout: 25_000 });
      await expect(page.locator('.cm-content')).toBeVisible({ timeout: 25_000 });
      await expect(page.locator('.tt-preview-pane')).toContainText('追記ステップ1', { timeout: 25_000 });
      await page.evaluate(() => sessionStorage.removeItem('__ttSimulateWasmDelayMs'));
      await expect(page.locator('#tt-boot-handoff')).toHaveCount(0);
      const splitBootObs = await page.evaluate(() => ({
        instantSnapshots: globalThis.__ttObservedInstantShellSnapshots || [],
        authCheckingFlash: globalThis.__ttObservedAuthCheckingVisibleWithoutHandoff || 0,
        earlyHandoffRemovals: globalThis.__ttObservedHandoffRemovedBeforeTerminal || 0,
        handoffMounts: globalThis.__ttObservedBootHandoffCount || 0,
      }));
      expect(splitBootObs.instantSnapshots).toEqual([]);
      expect(splitBootObs.authCheckingFlash).toBe(0);
      expect(splitBootObs.earlyHandoffRemovals).toBe(0);
      expect(splitBootObs.handoffMounts).toBeGreaterThan(0);

      await page.getByRole('tab', { name: 'プレビュー' }).click();
      await expect(page.locator('.tt-workspace-preview')).toBeVisible({ timeout: 10_000 });

      await page.evaluate(() => sessionStorage.setItem('__ttSimulateWasmDelayMs', '180'));
      await page.reload({ waitUntil: 'domcontentloaded' });
      await expect(page.locator('.tt-workspace-preview')).toBeVisible({ timeout: 25_000 });
      await expect(page.locator('.tt-workspace-preview')).toContainText('追記ステップ1');
      await page.evaluate(() => sessionStorage.removeItem('__ttSimulateWasmDelayMs'));
      await expect(page.locator('#tt-boot-handoff')).toHaveCount(0);
      const previewBootObs = await page.evaluate(() => ({
        instantSnapshots: globalThis.__ttObservedInstantShellSnapshots || [],
        authCheckingFlash: globalThis.__ttObservedAuthCheckingVisibleWithoutHandoff || 0,
        earlyHandoffRemovals: globalThis.__ttObservedHandoffRemovedBeforeTerminal || 0,
        handoffMounts: globalThis.__ttObservedBootHandoffCount || 0,
      }));
      expect(previewBootObs.instantSnapshots).toEqual([]);
      expect(previewBootObs.authCheckingFlash).toBe(0);
      expect(previewBootObs.earlyHandoffRemovals).toBe(0);
      expect(previewBootObs.handoffMounts).toBeGreaterThan(0);

      // M88 Phase 2: ModePreview boot defers CodeMirror 6 EditorState/EditorView mount while recording firstPreviewReadyMs
      // and exposing staged Undo/Redo availability on the toolbar!
      await expect(page.locator('#tt-cm-editor')).toHaveAttribute('data-view-mode', 'preview');
      await expect(page.locator('#tt-cm-editor .cm-editor')).toHaveCount(0);
      const previewDeferredState = await page.evaluate(async () => {
        const ed = globalThis.__tamatsuzura?.editor;
        const d = globalThis.__tamatsuzura?.diagnostics;
        const diag =
          d && typeof d.readRuntimeDiagnosticsJson === 'function'
            ? JSON.parse(await d.readRuntimeDiagnosticsJson())
            : null;
        return {
          hasEditorView: Boolean(ed && ed.view),
          hasDeferredHost: Boolean(ed && ed.deferredHostElement),
          firstPreviewReadyMs: diag?.bootPhases?.firstPreviewReadyMs ?? null,
          firstEditorReadyMs: diag?.bootPhases?.firstEditorReadyMs ?? null,
        };
      });
      expect(previewDeferredState.hasEditorView).toBe(false);
      expect(previewDeferredState.hasDeferredHost).toBe(true);
      expect(typeof previewDeferredState.firstPreviewReadyMs).toBe('number');
      expect(previewDeferredState.firstPreviewReadyMs).toBeGreaterThan(0);
      expect(previewDeferredState.firstEditorReadyMs).toBeNull();
      await expect(undoBtn).toBeEnabled({ timeout: 5_000 });

      // M88 Phase 3: Split CSS invariants — critical styles.css + deferred styles-deferred.css (ordered before print)
      // + media="print" styles-print.css, strict CSP (zero inline handlers), and styled modals/inspector without FOUC.
      await expect
        .poll(() => page.evaluate(() => document.documentElement.getAttribute('data-tt-deferred-css')), {
          timeout: 5_000,
        })
        .toBe('loaded');
      const cssSplitState = await page.evaluate(() => {
        const stylesheets = Array.from(document.querySelectorAll('link[rel="stylesheet"]'));
        const hrefs = stylesheets.map((el) => el.getAttribute('href') || '');
        const critIdx = hrefs.findIndex((h) => /\/styles\.[0-9a-f]{12}\.css$/.test(h));
        const defIdx = hrefs.findIndex((h) => /\/styles-deferred\.[0-9a-f]{12}\.css$/.test(h));
        const printIdx = hrefs.findIndex((h) => /\/styles-print\.[0-9a-f]{12}\.css$/.test(h));
        const printMedia = printIdx >= 0 ? stylesheets[printIdx].getAttribute('media') : null;
        const preloadDeferred = document.querySelector('link[rel="preload"][as="style"]')?.getAttribute('href') || '';
        const hasInlineOnload = stylesheets.some((el) => el.hasAttribute('onload'));
        return {
          critIdx,
          defIdx,
          printIdx,
          printMedia,
          preloadDeferred,
          hasInlineOnload,
          deferredLoaded: defIdx >= 0 ? Boolean(stylesheets[defIdx].sheet) : false,
        };
      });
      expect(cssSplitState.critIdx).toBeGreaterThanOrEqual(0);
      expect(cssSplitState.defIdx).toBeGreaterThan(cssSplitState.critIdx);
      expect(cssSplitState.printIdx).toBeGreaterThan(cssSplitState.defIdx);
      expect(cssSplitState.printMedia).toBe('print');
      expect(cssSplitState.preloadDeferred).toMatch(/\/styles-deferred\.[0-9a-f]{12}\.css$/);
      expect(cssSplitState.hasInlineOnload).toBe(false);
      expect(cssSplitState.deferredLoaded).toBe(true);

      await page.getByRole('tab', { name: '編集' }).click();
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });
      await expect(page.locator('#tt-cm-editor')).toHaveAttribute('data-view-mode', 'edit');
      const editMaterializedState = await page.evaluate(async () => {
        const ed = globalThis.__tamatsuzura?.editor;
        const d = globalThis.__tamatsuzura?.diagnostics;
        const diag =
          d && typeof d.readRuntimeDiagnosticsJson === 'function'
            ? JSON.parse(await d.readRuntimeDiagnosticsJson())
            : null;
        return {
          hasEditorView: Boolean(ed && ed.view),
          hasDeferredHost: Boolean(ed && ed.deferredHostElement),
          firstPreviewReadyMs: diag?.bootPhases?.firstPreviewReadyMs ?? null,
          firstEditorReadyMs: diag?.bootPhases?.firstEditorReadyMs ?? null,
        };
      });
      expect(editMaterializedState.hasEditorView).toBe(true);
      expect(editMaterializedState.hasDeferredHost).toBe(false);
      expect(editMaterializedState.firstPreviewReadyMs).toBe(previewDeferredState.firstPreviewReadyMs);
      expect(typeof editMaterializedState.firstEditorReadyMs).toBe('number');
      expect(editMaterializedState.firstEditorReadyMs).toBeGreaterThan(0);

      // Foreground round-trip Edit -> Preview -> Edit preserves the mounted EditorView instance and Undo history
      await page.getByRole('tab', { name: 'プレビュー' }).click();
      await expect(page.locator('.tt-workspace-preview')).toBeVisible({ timeout: 10_000 });
      expect(await page.evaluate(() => Boolean(globalThis.__tamatsuzura?.editor?.view))).toBe(true);
      await page.getByRole('tab', { name: '編集' }).click();
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 10_000 });

      await expect(undoBtn).toBeEnabled({ timeout: 5_000 });
      for (let guard = 0; guard < 8 && (await getEditorBody(page)) !== '初期行A'; guard += 1) {
        const prev = await getEditorBody(page);
        await undoBtn.click();
        await expect.poll(() => getEditorBody(page), { timeout: 5_000 }).not.toBe(prev);
      }
      await expect.poll(() => getEditorBody(page), { timeout: 5_000 }).toBe('初期行A');
      await expect(undoBtn).toBeDisabled({ timeout: 5_000 });
      for (let guard = 0; guard < 8 && (await getEditorBody(page)) !== '初期行A\n追記ステップ1'; guard += 1) {
        const prev = await getEditorBody(page);
        await redoBtn.click();
        await expect.poll(() => getEditorBody(page), { timeout: 5_000 }).not.toBe(prev);
      }
      await expect.poll(() => getEditorBody(page), { timeout: 5_000 }).toBe('初期行A\n追記ステップ1');
      // Body returned to the already-saved revision ('初期行A\n追記ステップ1'), so after the
      // 180ms editor debounce the UI settles back to clean saved state with Save disabled.
      const saveBtnAfterRedo = page.locator('.tt-editor-toolbar').getByRole('button', { name: '保存', exact: true });
      await expect(page.locator('.tt-state-saved')).toBeVisible({ timeout: 10_000 });
      await expect(saveBtnAfterRedo).toBeDisabled({ timeout: 5_000 });
      await expect
        .poll(async () => (await readDocUndoHistories(page)).rows.some((r) => r.docId === doc.id), {
          timeout: 10_000,
        })
        .toBe(true);

      // 4. Remote update on another device causes body-hash mismatch on reload -> rejects stale Undo & deletes IDB row
      const freshRes = await api.request('GET', `/api/documents/${doc.id}`);
      expect(freshRes.status).toBe(200);
      const freshRemote = freshRes.json;
      await api.updateDocument(doc.id, {
        title: freshRemote.title,
        body: '他端末で更新された最新本文',
        format: 'markdown',
        folder: null,
        tags: ['m86'],
        base_updated_at: freshRemote.updated_at,
      });
      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 25_000 });
      await expect.poll(() => getEditorBody(page), { timeout: 15_000 }).toBe('他端末で更新された最新本文');
      await expect(undoBtn).toBeDisabled({ timeout: 5_000 });
      await expect
        .poll(
          async () => {
            const snap = await readDocUndoHistories(page);
            return snap.rows.some((r) => r.docId === doc.id);
          },
          { timeout: 10_000 }
        )
        .toBe(false);

      // 5. Single oversized inverse step (>256 KiB deleted payload in done[last]) is bounded out and never persisted
      await page.goto(`${baseUrl}/documents/${docOversized.id}`, { waitUntil: 'domcontentloaded' });
      await expect(page.locator('.tt-title-input')).toHaveValue(`M86 超過検証 ${runTag}`, { timeout: 25_000 });
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });
      await page.evaluate(() => {
        const ed = globalThis.__tamatsuzura?.editor;
        if (ed && ed.view) {
          const baseLen = ed.view.state.doc.length;
          const huge = '\n' + 'あ'.repeat(100_000); // ~300 KiB UTF-8
          ed.view.dispatch({
            changes: { from: baseLen, to: baseLen, insert: huge },
            userEvent: 'input.paste',
          });
          // Separate history event via selection move, then delete the 300 KiB block in one step
          // so the newest undo step in `done` carries >256 KiB of deleted text and must be rejected.
          ed.view.dispatch({
            selection: { anchor: 0, head: 0 },
            userEvent: 'select',
          });
          ed.view.dispatch({
            changes: { from: baseLen, to: ed.view.state.doc.length, insert: '' },
            userEvent: 'delete.selection',
          });
          ed.flushHistorySnapshot({ closingOrHidden: false, keepStaged: false });
        }
      });
      await expect
        .poll(async () => (await readDocUndoHistories(page)).rows.some((r) => r.docId === docOversized.id), {
          timeout: 5_000,
        })
        .toBe(false);
      // Save clean small text on docOversized so we can test soft-delete & logout wipe without unsaved prompt
      await page.evaluate(() => {
        const ed = globalThis.__tamatsuzura?.editor;
        if (ed && ed.view) {
          ed.view.dispatch({
            changes: { from: 0, to: ed.view.state.doc.length, insert: '削除確認用本文' },
            userEvent: 'input.type',
          });
          ed.flushPendingBodySync();
          ed.flushHistorySnapshot({ closingOrHidden: false, keepStaged: false });
        }
      });
      await saveDocumentViaUi(page);

      // Add a small edit on main doc so both docs have undo entries, then soft-delete docOversized and verify its entry is wiped
      await page.goto(`${baseUrl}/documents/${doc.id}`, { waitUntil: 'domcontentloaded' });
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 20_000 });
      await page.locator('.cm-content').click();
      await page.keyboard.press('End');
      await page.keyboard.insertText('\nログアウト前編集');
      await saveDocumentViaUi(page);
      await expect
        .poll(async () => (await readDocUndoHistories(page)).rows.some((r) => r.docId === doc.id), {
          timeout: 10_000,
        })
        .toBe(true);

      // Soft-delete docOversized via UI (open it -> move to Trash) and confirm its doc_undo_histories row & RAM stage are purged
      await page.goto(`${baseUrl}/documents/${docOversized.id}`, { waitUntil: 'domcontentloaded' });
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 20_000 });
      await page.locator('.cm-content').click();
      await page.keyboard.press('End');
      await page.keyboard.insertText('!');
      await saveDocumentViaUi(page);
      await expect
        .poll(async () => (await readDocUndoHistories(page)).rows.some((r) => r.docId === docOversized.id), {
          timeout: 10_000,
        })
        .toBe(true);

      const moreMenu = await openToolbarMoreMenu(page);
      await moreMenu.locator('button.tt-btn-danger-ghost').click();
      const confirmTrashBtn = page.locator('.tt-modal-card button.tt-btn-danger');
      if (await confirmTrashBtn.isVisible({ timeout: 2_000 }).catch(() => false)) {
        await confirmTrashBtn.click();
      }
      await expect
        .poll(async () => (await readDocUndoHistories(page)).rows.some((r) => r.docId === docOversized.id), {
          timeout: 10_000,
        })
        .toBe(false);
      const stagedCountAfterTrash = await page.evaluate(
        () => globalThis.__tamatsuzura?.undoHistory?.stagedRecords?.size ?? 0
      );
      expect(stagedCountAfterTrash).toBe(0);

      // 6. Expired CachedAuthProfile in IndexedDB must fail closed (never leak cached body pre-Wasm)
      //    and recover cleanly via live server session without auth-checking flash or handoff residue (M33 / M87)
      await page.goto(`${baseUrl}/documents/${doc.id}`, { waitUntil: 'domcontentloaded' });
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 20_000 });
      await waitForCachedDocAndAuthProfile(page, doc.id);
      await page.evaluate(
        () =>
          new Promise((resolve, reject) => {
            const req = indexedDB.open('tamatsuzura');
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
      await page.evaluate(() => sessionStorage.setItem('__ttSimulateWasmDelayMs', '200'));
      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 25_000 });
      await page.evaluate(() => sessionStorage.removeItem('__ttSimulateWasmDelayMs'));
      const expiredBootObs = await page.evaluate(() => ({
        instantSnapshots: globalThis.__ttObservedInstantShellSnapshots || [],
        authCheckingFlash: globalThis.__ttObservedAuthCheckingVisibleWithoutHandoff || 0,
        earlyHandoffRemovals: globalThis.__ttObservedHandoffRemovedBeforeTerminal || 0,
        handoffMounts: globalThis.__ttObservedBootHandoffCount || 0,
      }));
      expect(expiredBootObs.instantSnapshots).toEqual([]);
      expect(expiredBootObs.authCheckingFlash).toBe(0);
      expect(expiredBootObs.earlyHandoffRemovals).toBe(0);
      expect(expiredBootObs.handoffMounts).toBeGreaterThan(0);
      const diagExpiredBoot = await page.evaluate(async () => {
        const d = globalThis.__tamatsuzura?.diagnostics;
        return d && typeof d.readRuntimeDiagnosticsJson === 'function'
          ? JSON.parse(await d.readRuntimeDiagnosticsJson())
          : null;
      });
      expect(diagExpiredBoot?.bootPhases?.instantShellReadyMs).toBeUndefined();
      await expect(page.locator('#tt-boot-handoff')).toHaveCount(0);

      // 7. Explicit logout wipes all remaining doc_undo_histories records in IndexedDB
      await page.locator('.tt-header').getByRole('button', { name: 'ログアウト' }).click();
      await page.locator('.tt-auth-card:not(.tt-auth-checking)').waitFor({ state: 'visible', timeout: 20_000 });
      const snapAfterLogout = await readDocUndoHistories(page);
      expect(snapAfterLogout.rows).toHaveLength(0);

      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
    } finally {
      if (authCreds) {
        try {
          await api.login(authCreds.username, authCreds.password);
          for (const id of createdIds) {
            await api.softDeleteDocument(id).catch(() => {});
            await api.permanentDeleteDocument(id).catch(() => {});
          }
        } catch {
          // Best-effort cleanup
        }
      }
      await context.close();
    }
  });

  test('MT-120: supports PWA App Shortcuts (?action=new & ?action=list) across manifest, cold boot (suppressing resume boot & pwaLastDoc), live launchQueue with PendingNavigation guard, and offline SW boot', async ({
    browser,
  }) => {
    test.setTimeout(180_000);
    const context = await browser.newContext({
      viewport: { width: 390, height: 844 },
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      locale: 'ja-JP',
      extraHTTPHeaders: getExtraHeaders(),
    });
    await context.addInitScript(() => {
      // 1. Emulate installed Android PWA standalone display-mode
      const origMatchMedia = window.matchMedia.bind(window);
      window.matchMedia = (query) => {
        if (typeof query === 'string' && query.includes('display-mode: standalone')) {
          return {
            matches: true,
            media: query,
            onchange: null,
            addEventListener() {},
            removeEventListener() {},
            addListener() {},
            removeListener() {},
            dispatchEvent() {
              return false;
            },
          };
        }
        return origMatchMedia(query);
      };

      // 2. Emulate Web App Launch Handler (`window.launchQueue.setConsumer`) including initial cold-boot launchParams.
      // Note: In Chromium 133+, `window.launchQueue` is a WebIDL readonly getter on Window.prototype,
      // so Object.defineProperty is required to shadow it cleanly.
      let activeConsumer = null;
      Object.defineProperty(window, 'launchQueue', {
        configurable: true,
        writable: true,
        value: {
          setConsumer(cb) {
            activeConsumer = cb;
            if (typeof cb === 'function') {
              Promise.resolve().then(() => {
                cb({ targetURL: window.location.href });
              });
            }
          },
        },
      });
      globalThis.__ttTriggerLiveLaunchQueue = (targetURL) => {
        if (typeof activeConsumer !== 'function') {
          throw new Error('launchQueue consumer was not registered');
        }
        activeConsumer({ targetURL });
      };

      // 3. Observe any #tt-instant-shell mount, auth-checking flash, handoff lifecycle, or resume boot presentation
      globalThis.__ttObservedInstantShellSnapshots = [];
      globalThis.__ttObservedAuthCheckingVisibleWithoutHandoff = 0;
      globalThis.__ttObservedHandoffRemovedBeforeTerminal = 0;
      globalThis.__ttObservedBootHandoffCount = 0;
      globalThis.__ttObservedResumeBootModes = [];
      const containsNodeId = (node, id) =>
        Boolean(
          node &&
            node.nodeType === 1 &&
            (node.id === id || (typeof node.querySelector === 'function' && node.querySelector(`#${id}`)))
        );
      const checkNode = (node) => {
        if (!node || node.nodeType !== 1) return;
        const target =
          node.id === 'tt-instant-shell'
            ? node
            : typeof node.querySelector === 'function'
              ? node.querySelector('#tt-instant-shell')
              : null;
        if (target) {
          globalThis.__ttObservedInstantShellSnapshots.push(target.textContent || '');
        }
        if (containsNodeId(node, 'tt-boot-handoff')) {
          globalThis.__ttObservedBootHandoffCount += 1;
        }
        const bootEl =
          node.id === 'tt-boot-status'
            ? node
            : typeof node.querySelector === 'function'
              ? node.querySelector('#tt-boot-status')
              : null;
        if (bootEl && bootEl.getAttribute('data-boot-mode') === 'resume') {
          globalThis.__ttObservedResumeBootModes.push('resume');
        }
        const checkingEl =
          node.classList && node.classList.contains('tt-auth-checking')
            ? node
            : typeof node.querySelector === 'function'
              ? node.querySelector('.tt-auth-checking')
              : null;
        if (checkingEl && !document.getElementById('tt-boot-handoff')) {
          const style = typeof getComputedStyle === 'function' ? getComputedStyle(checkingEl) : null;
          if (!style || Number.parseFloat(style.opacity || '1') > 0.01) {
            globalThis.__ttObservedAuthCheckingVisibleWithoutHandoff += 1;
          }
        }
      };
      const obs = new MutationObserver((records) => {
        for (const rec of records) {
          if (rec.type === 'attributes' && rec.target && rec.target.id === 'tt-boot-status') {
            if (rec.target.getAttribute('data-boot-mode') === 'resume') {
              globalThis.__ttObservedResumeBootModes.push('resume');
            }
          }
          if (rec.addedNodes) {
            for (const n of rec.addedNodes) {
              checkNode(n);
            }
          }
          if (rec.removedNodes) {
            for (const n of rec.removedNodes) {
              if (containsNodeId(n, 'tt-boot-handoff') && document.body?.querySelector('.tt-auth-checking')) {
                globalThis.__ttObservedHandoffRemovedBeforeTerminal += 1;
              }
            }
          }
        }
      });
      obs.observe(document, {
        childList: true,
        subtree: true,
        attributes: true,
        attributeFilter: ['data-boot-mode'],
      });

      try {
        const delayMs = Number(sessionStorage.getItem('__ttSimulateWasmDelayMs') || '0');
        if (delayMs > 0 && typeof WebAssembly !== 'undefined') {
          if (typeof WebAssembly.instantiateStreaming === 'function') {
            const origStream = WebAssembly.instantiateStreaming.bind(WebAssembly);
            WebAssembly.instantiateStreaming = async (...args) => {
              const res = await origStream(...args);
              await new Promise((r) => setTimeout(r, delayMs));
              return res;
            };
          }
          if (typeof WebAssembly.instantiate === 'function') {
            const origInst = WebAssembly.instantiate.bind(WebAssembly);
            WebAssembly.instantiate = async (...args) => {
              const res = await origInst(...args);
              await new Promise((r) => setTimeout(r, delayMs));
              return res;
            };
          }
        }
      } catch {
        // Ignore sessionStorage restrictions on about:blank
      }
    });

    const page = await context.newPage();
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();
    const baseUrl = getBaseUrl();
    const createdIds = [];
    let authCreds = null;

    try {
      // 1. Validate live /manifest.webmanifest shortcuts & shortcut icon HTTP 200
      const manifestRes = await page.request.get(`${baseUrl}/manifest.webmanifest`);
      expect(manifestRes.status()).toBe(200);
      const manifestJson = await manifestRes.json();
      expect(Array.isArray(manifestJson.shortcuts)).toBe(true);
      expect(manifestJson.shortcuts.map((s) => s.url)).toEqual(['./?action=new', './?action=list']);
      const iconUrl = new URL(manifestJson.shortcuts[0].icons[0].src, `${baseUrl}/manifest.webmanifest`).href;
      const iconRes = await page.request.get(iconUrl);
      expect(iconRes.status()).toBe(200);
      expect(iconRes.headers()['content-type'] || '').toContain('image/png');

      await openApp(page);
      const auth = await loginOrRegisterShared(page, api, 'm86p3');
      test.skip(!auth.creds, 'registration_enabled=false and no existing credentials supplied');
      authCreds = auth.creds;
      await api.login(authCreds.username, authCreds.password);

      // Ensure Service Worker is active for offline ?action=new navigation test later
      await page.evaluate(async () => {
        if ('serviceWorker' in navigator) {
          await navigator.serviceWorker.ready;
        }
      });

      const runTag = Date.now().toString(36);
      const seedDoc = await api.createDocument({
        title: `M86 Shortcut既存文書 ${runTag}`,
        body: '既存本文スナップショット',
        format: 'markdown',
        folder: null,
        tags: ['m86'],
      });
      createdIds.push(seedDoc.id);

      // Seed pwaLastDoc & IDB cached_doc_bodies by opening seedDoc in standalone mode
      await page.goto(`${baseUrl}/documents/${seedDoc.id}`, { waitUntil: 'domcontentloaded' });
      await expect(page.locator('.tt-title-input')).toHaveValue(`M86 Shortcut既存文書 ${runTag}`, { timeout: 25_000 });
      await waitForCachedDocAndAuthProfile(page, seedDoc.id);

      // 1b. M87: Cold PWA standalone resume on `/` (Edit mode and Preview mode) transitions cleanly
      //     from calm resume skeleton straight to the real screen without #tt-instant-shell or auth-checking flash
      await page.evaluate(() => sessionStorage.setItem('__ttSimulateWasmDelayMs', '180'));
      await page.goto(`${baseUrl}/`, { waitUntil: 'domcontentloaded' });
      await expect(page.locator('.tt-title-input')).toHaveValue(`M86 Shortcut既存文書 ${runTag}`, { timeout: 25_000 });
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 25_000 });
      await page.evaluate(() => sessionStorage.removeItem('__ttSimulateWasmDelayMs'));
      await expect(page.locator('#tt-instant-shell')).toHaveCount(0);
      await expect(page.locator('#tt-boot-handoff')).toHaveCount(0);
      const pwaEditObs = await page.evaluate(() => ({
        instantSnapshots: globalThis.__ttObservedInstantShellSnapshots || [],
        authCheckingFlash: globalThis.__ttObservedAuthCheckingVisibleWithoutHandoff || 0,
        earlyHandoffRemovals: globalThis.__ttObservedHandoffRemovedBeforeTerminal || 0,
        handoffMounts: globalThis.__ttObservedBootHandoffCount || 0,
        resumeModes: globalThis.__ttObservedResumeBootModes || [],
      }));
      expect(pwaEditObs.instantSnapshots).toEqual([]);
      expect(pwaEditObs.authCheckingFlash).toBe(0);
      expect(pwaEditObs.earlyHandoffRemovals).toBe(0);
      expect(pwaEditObs.handoffMounts).toBeGreaterThan(0);
      expect(pwaEditObs.resumeModes.length).toBeGreaterThan(0);

      // Switch to ModePreview on mobile standalone PWA, then cold-resume `/` -> real Markdown HTML in one paint
      await page.getByRole('tab', { name: 'プレビュー' }).click();
      await expect(page.locator('.tt-workspace-preview')).toBeVisible({ timeout: 10_000 });
      await page.evaluate(() => sessionStorage.setItem('__ttSimulateWasmDelayMs', '180'));
      await page.goto(`${baseUrl}/`, { waitUntil: 'domcontentloaded' });
      await expect(page.locator('.tt-workspace-preview')).toBeVisible({ timeout: 25_000 });
      await expect(page.locator('.tt-workspace-preview')).toContainText('既存本文スナップショット');
      await page.evaluate(() => sessionStorage.removeItem('__ttSimulateWasmDelayMs'));
      await expect(page.locator('#tt-instant-shell')).toHaveCount(0);
      await expect(page.locator('#tt-boot-handoff')).toHaveCount(0);
      const pwaPreviewObs = await page.evaluate(() => ({
        instantSnapshots: globalThis.__ttObservedInstantShellSnapshots || [],
        authCheckingFlash: globalThis.__ttObservedAuthCheckingVisibleWithoutHandoff || 0,
        earlyHandoffRemovals: globalThis.__ttObservedHandoffRemovedBeforeTerminal || 0,
        handoffMounts: globalThis.__ttObservedBootHandoffCount || 0,
        resumeModes: globalThis.__ttObservedResumeBootModes || [],
      }));
      expect(pwaPreviewObs.instantSnapshots).toEqual([]);
      expect(pwaPreviewObs.authCheckingFlash).toBe(0);
      expect(pwaPreviewObs.earlyHandoffRemovals).toBe(0);
      expect(pwaPreviewObs.handoffMounts).toBeGreaterThan(0);
      expect(pwaPreviewObs.resumeModes.length).toBeGreaterThan(0);

      // M88 Phase 3 (mobile < 900px deferred CSS path): verify deferred stylesheet activates post-paint
      // in canonical order before print stylesheet and styles deferred modals without FOUC.
      await expect
        .poll(() => page.evaluate(() => document.documentElement.getAttribute('data-tt-deferred-css')), {
          timeout: 5_000,
        })
        .toBe('loaded');
      const mobileCssSplit = await page.evaluate(() => {
        const stylesheets = Array.from(document.querySelectorAll('link[rel="stylesheet"]'));
        const hrefs = stylesheets.map((el) => el.getAttribute('href') || '');
        const critIdx = hrefs.findIndex((h) => /\/styles\.[0-9a-f]{12}\.css$/.test(h));
        const defIdx = hrefs.findIndex((h) => /\/styles-deferred\.[0-9a-f]{12}\.css$/.test(h));
        const printIdx = hrefs.findIndex((h) => /\/styles-print\.[0-9a-f]{12}\.css$/.test(h));
        return {
          critIdx,
          defIdx,
          printIdx,
          deferredLoaded: defIdx >= 0 ? Boolean(stylesheets[defIdx].sheet) : false,
        };
      });
      expect(mobileCssSplit.critIdx).toBeGreaterThanOrEqual(0);
      expect(mobileCssSplit.defIdx).toBeGreaterThan(mobileCssSplit.critIdx);
      expect(mobileCssSplit.printIdx).toBeGreaterThan(mobileCssSplit.defIdx);
      expect(mobileCssSplit.deferredLoaded).toBe(true);

      // Open Settings modal on mobile to verify deferred modals.css computed styles are applied cleanly
      await page.locator('.tt-header button[aria-label*="設定"], .tt-header button[title*="設定"]').first().click();
      await expect(page.locator('.tt-modal-backdrop')).toBeVisible({ timeout: 5_000 });
      const modalStyles = await page.evaluate(() => {
        const backdrop = document.querySelector('.tt-modal-backdrop');
        const card = document.querySelector('.tt-modal-card');
        return {
          backdropPosition: backdrop ? getComputedStyle(backdrop).position : null,
          cardRadius: card ? getComputedStyle(card).borderRadius : null,
        };
      });
      expect(modalStyles.backdropPosition).toBe('fixed');
      expect(modalStyles.cardRadius).not.toBe('0px');
      await page.keyboard.press('Escape');
      await expect(page.locator('.tt-modal-backdrop')).toHaveCount(0, { timeout: 5_000 });

      // Restore Edit mode before App Shortcut checks
      await page.getByRole('tab', { name: '編集' }).click();
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 10_000 });

      // 2. Cold boot via App Shortcut `/?action=list`:
      //    suppresses resume boot & pwaLastDoc, scrubs `?action=list`, and opens mobile document list
      await page.evaluate(() => sessionStorage.setItem('__ttSimulateWasmDelayMs', '180'));
      await page.goto(`${baseUrl}/?action=list`, { waitUntil: 'domcontentloaded' });
      await expect(page.locator('aside.tt-sidebar')).toBeVisible({ timeout: 25_000 });
      await page.evaluate(() => sessionStorage.removeItem('__ttSimulateWasmDelayMs'));
      await expect(page.locator('.tt-title-input')).toHaveCount(0);
      await expect(page.locator('#tt-boot-handoff')).toHaveCount(0);
      expect(new URL(page.url()).search).toBe('');
      const listBootObs = await page.evaluate(() => ({
        instantSnapshots: globalThis.__ttObservedInstantShellSnapshots || [],
        resumeModes: globalThis.__ttObservedResumeBootModes || [],
        authCheckingFlash: globalThis.__ttObservedAuthCheckingVisibleWithoutHandoff || 0,
        earlyHandoffRemovals: globalThis.__ttObservedHandoffRemovedBeforeTerminal || 0,
      }));
      expect(listBootObs.instantSnapshots).toEqual([]);
      expect(listBootObs.resumeModes).toEqual([]);
      expect(listBootObs.authCheckingFlash).toBe(0);
      expect(listBootObs.earlyHandoffRemovals).toBe(0);

      // Re-open seedDoc to re-seed pwaLastDoc, then cold boot via App Shortcut `/?action=new`
      await page.goto(`${baseUrl}/documents/${seedDoc.id}`, { waitUntil: 'domcontentloaded' });
      await expect(page.locator('.tt-title-input')).toHaveValue(`M86 Shortcut既存文書 ${runTag}`, { timeout: 25_000 });

      const docsBeforeNewRes = await api.request('GET', '/api/documents');
      const countBeforeNew = docsBeforeNewRes.json?.total ?? 0;

      await page.evaluate(() => sessionStorage.setItem('__ttSimulateWasmDelayMs', '180'));
      await page.goto(`${baseUrl}/?action=new`, { waitUntil: 'domcontentloaded' });
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 25_000 });
      await page.evaluate(() => sessionStorage.removeItem('__ttSimulateWasmDelayMs'));

      // Verify URL is `/documents/<newId>` (not seedDoc.id, no `?action=new`), resume boot & instant shell
      // were suppressed, and cold-boot launchQueue deduplication created strictly ONE document!
      await expect(page.locator('#tt-boot-handoff')).toHaveCount(0);
      await expect
        .poll(() => {
          const u = new URL(page.url());
          return u.search === '' && u.pathname.includes('/documents/') && !u.pathname.endsWith(seedDoc.id);
        })
        .toBe(true);
      const firstCreatedId = new URL(page.url()).pathname.split('/documents/')[1];
      expect(firstCreatedId).toBeTruthy();
      createdIds.push(firstCreatedId);

      const newBootObs = await page.evaluate(() => ({
        instantSnapshots: globalThis.__ttObservedInstantShellSnapshots || [],
        resumeModes: globalThis.__ttObservedResumeBootModes || [],
        authCheckingFlash: globalThis.__ttObservedAuthCheckingVisibleWithoutHandoff || 0,
        earlyHandoffRemovals: globalThis.__ttObservedHandoffRemovedBeforeTerminal || 0,
      }));
      expect(newBootObs.instantSnapshots).toEqual([]);
      expect(newBootObs.resumeModes).toEqual([]);
      expect(newBootObs.authCheckingFlash).toBe(0);
      expect(newBootObs.earlyHandoffRemovals).toBe(0);

      const docsAfterNewRes = await api.request('GET', '/api/documents');
      expect(docsAfterNewRes.json?.total).toBe(countBeforeNew + 1);

      // 3. Live `focus-existing` launchQueue with unsaved changes (`PendingNavigation` guard):
      await page.locator('.cm-content').click();
      await page.keyboard.insertText('未保存の編集メモ');
      await expect(page.locator('.tt-state-unsaved')).toBeVisible({ timeout: 10_000 });

      // Trigger live `?action=new` -> must open unsaved confirmation modal; Cancel keeps current document & dirty text
      await page.evaluate((u) => globalThis.__ttTriggerLiveLaunchQueue(u), `${baseUrl}/?action=new`);
      const confirmModal = page.locator('.tt-modal-card');
      await expect(confirmModal).toBeVisible({ timeout: 10_000 });
      await confirmModal.getByRole('button', { name: 'キャンセル' }).click();
      await expect(confirmModal).toHaveCount(0);
      expect(new URL(page.url()).pathname.endsWith(firstCreatedId)).toBe(true);
      expect(await getEditorBody(page)).toBe('未保存の編集メモ');

      // Trigger live `?action=new` again -> Discard creates a brand-new document
      await page.evaluate((u) => globalThis.__ttTriggerLiveLaunchQueue(u), `${baseUrl}/?action=new`);
      await expect(confirmModal).toBeVisible({ timeout: 10_000 });
      await confirmModal.locator('button.tt-btn-danger').click();
      await expect
        .poll(() => {
          const u = new URL(page.url());
          return (
            u.search === '' &&
            u.pathname.includes('/documents/') &&
            !u.pathname.endsWith(firstCreatedId) &&
            !u.pathname.endsWith(seedDoc.id)
          );
        })
        .toBe(true);
      const secondCreatedId = new URL(page.url()).pathname.split('/documents/')[1];
      createdIds.push(secondCreatedId);

      // Make secondCreatedId dirty, then trigger live `?action=list` -> Discard returns to mobile document list
      await page.locator('.cm-content').click();
      await page.keyboard.insertText('一覧遷移前の未保存テキスト');
      await expect(page.locator('.tt-state-unsaved')).toBeVisible({ timeout: 10_000 });
      await page.evaluate((u) => globalThis.__ttTriggerLiveLaunchQueue(u), `${baseUrl}/?action=list`);
      await expect(confirmModal).toBeVisible({ timeout: 10_000 });
      await confirmModal.locator('button.tt-btn-danger').click();
      await expect(page.locator('aside.tt-sidebar')).toBeVisible({ timeout: 15_000 });
      await expect(page.locator('.tt-title-input')).toHaveCount(0);
      expect(new URL(page.url()).search).toBe('');

      // 4. Offline cold navigation to `/?action=new` via Service Worker creates a `local-*` offline document
      await context.setOffline(true);
      await page.goto(`${baseUrl}/?action=new`, { waitUntil: 'domcontentloaded' });
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 25_000 });
      await expect
        .poll(() => {
          const u = new URL(page.url());
          return u.search === '' && /\/documents\/local-/.test(u.pathname);
        })
        .toBe(true);
      await context.setOffline(false);

      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
    } finally {
      await context.setOffline(false).catch(() => {});
      if (authCreds) {
        try {
          await api.login(authCreds.username, authCreds.password);
          for (const id of createdIds) {
            await api.softDeleteDocument(id).catch(() => {});
            await api.permanentDeleteDocument(id).catch(() => {});
          }
        } catch {
          // Best-effort cleanup
        }
      }
      await context.close();
    }
  });
});
