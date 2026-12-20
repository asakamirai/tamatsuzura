import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  createNewDocumentViaUi,
  getBaseUrl,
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

function escapeRegExp(str) {
  return str.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function getBasePathPrefix() {
  const u = new URL(getBaseUrl() + '/');
  return u.pathname.replace(/\/+$/, '');
}

function buildLongDocumentBody(prefix, lineCount) {
  const lines = [];
  for (let i = 1; i <= lineCount; i += 1) {
    lines.push(`${prefix} 行${String(i).padStart(3, '0')}: 執筆テスト本文サンプルテキスト`);
  }
  return lines.join('\n');
}

async function moveCursorToLineCol(page, lineNumber, colOffset = 0) {
  return await page.evaluate(
    ({ ln, col }) => {
      const editor = globalThis.__tamatsuzura?.editor;
      if (!editor || !editor.view) {
        throw new Error('CodeMirror view is not mounted');
      }
      const view = editor.view;
      const line = view.state.doc.line(ln);
      const pos = Math.min(line.to, line.from + col);
      view.focus();
      view.dispatch({
        selection: { anchor: pos, head: pos },
        scrollIntoView: true,
      });
      return {
        offset: pos,
        line: ln,
        col: pos - line.from + 1,
      };
    },
    { ln: lineNumber, col: colOffset }
  );
}

async function getEditorCursorAndFocusState(page) {
  return await page.evaluate(() => {
    const editor = globalThis.__tamatsuzura?.editor;
    if (!editor || !editor.view) {
      return null;
    }
    const view = editor.view;
    const head = view.state.selection.main.head;
    const line = view.state.doc.lineAt(head);
    const activeEl = document.activeElement;
    const isFocused = Boolean(
      view.hasFocus || (activeEl && typeof activeEl.closest === 'function' && activeEl.closest('.cm-content'))
    );
    return {
      docId: editor.currentDocId,
      docLength: view.state.doc.length,
      offset: head,
      line: line.number,
      col: head - line.from + 1,
      scrollTop: view.scrollDOM ? Math.round(view.scrollDOM.scrollTop) : 0,
      isFocused,
    };
  });
}

async function readStoredCursorPositions(page) {
  return await page.evaluate(
    () =>
      new Promise((resolve, reject) => {
        const req = indexedDB.open('tamatsuzura');
        req.onerror = () => reject(req.error);
        req.onsuccess = () => {
          const db = req.result;
          if (!db.objectStoreNames.contains('doc_cursor_positions')) {
            db.close();
            resolve([]);
            return;
          }
          const tx = db.transaction('doc_cursor_positions', 'readonly');
          const getAll = tx.objectStore('doc_cursor_positions').getAll();
          getAll.onsuccess = () => {
            const items = Array.isArray(getAll.result) ? getAll.result : [];
            db.close();
            resolve(items);
          };
          getAll.onerror = () => {
            db.close();
            reject(getAll.error);
          };
        };
      })
  );
}

test.describe('MT-43: Per-Document Cursor & Scroll Position Persistence and Restoration (M29)', () => {
  test('restores per-document cursor/scroll across switches, immediate reload, deep-link, body shrink, offline, user isolation, and suppresses auto-focus on mobile touch', async ({
    browser,
  }) => {
    const api = new LiveApiClient();
    const baseUrl = getBaseUrl();
    const basePath = getBasePathPrefix();
    const docPathRe = new RegExp(`^${escapeRegExp(basePath)}/documents/([A-Za-z0-9_-]{1,64})$`);

    const desktopCtx = await browser.newContext({
      viewport: { width: 1280, height: 800 },
      hasTouch: false,
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      locale: 'ja-JP',
      extraHTTPHeaders: getExtraHeaders(),
    });
    const page = await desktopCtx.newPage();
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);

    const createdIds = [];
    let alice = null;
    let usingExisting = false;

    try {
      await openApp(page);
      const auth = await loginOrRegisterShared(page, api, 'm29a');
      alice = auth.creds;
      usingExisting = auth.usingExisting;
      if (!alice) {
        test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
        return;
      }

      // 1. Create and save two long documents (Doc A: 90 lines, Doc B: 80 lines)
      await createNewDocumentViaUi(page);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toMatch(docPathRe);
      const idA = new URL(page.url()).pathname.match(docPathRe)[1];
      createdIds.push(idA);
      await page.locator('.tt-title-input').fill('M29 長文文書A');
      await setEditorBody(page, buildLongDocumentBody('DocA', 90));
      await saveDocumentViaUi(page);

      await createNewDocumentViaUi(page);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).not.toBe(`${basePath}/documents/${idA}`);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toMatch(docPathRe);
      const idB = new URL(page.url()).pathname.match(docPathRe)[1];
      createdIds.push(idB);
      await page.locator('.tt-title-input').fill('M29 長文文書B');
      await setEditorBody(page, buildLongDocumentBody('DocB', 80));
      await saveDocumentViaUi(page);

      // 2. Move cursor & scroll in Doc B (line 45, col +6)
      const targetB = await moveCursorToLineCol(page, 45, 6);
      await expect
        .poll(async () => (await getEditorCursorAndFocusState(page))?.scrollTop ?? 0, { timeout: 10_000 })
        .toBeGreaterThan(100);
      const stateBBeforeSwitch = await getEditorCursorAndFocusState(page);
      expect(stateBBeforeSwitch.offset).toBe(targetB.offset);

      // 3. Switch to Doc A -> move cursor & scroll in Doc A (line 65, col +8)
      await page.locator('.tt-doc-select-btn', { hasText: 'M29 長文文書A' }).click();
      await expect(page.locator('.tt-title-input')).toHaveValue('M29 長文文書A', { timeout: 15_000 });
      const targetA1 = await moveCursorToLineCol(page, 65, 8);
      await expect
        .poll(async () => (await getEditorCursorAndFocusState(page))?.scrollTop ?? 0, { timeout: 10_000 })
        .toBeGreaterThan(200);
      const stateABeforeSwitch = await getEditorCursorAndFocusState(page);
      expect(stateABeforeSwitch.offset).toBe(targetA1.offset);

      // Wait for debounced IndexedDB persistence (250ms editor emit + 350ms IDB write)
      await expect
        .poll(
          async () => {
            const items = await readStoredCursorPositions(page);
            return items.find((r) => r.docId === idA)?.cursorOffset ?? -1;
          },
          { timeout: 10_000 }
        )
        .toBe(targetA1.offset);

      // 4. Switch back to Doc B -> verify Doc B cursor, scroll, and PC auto-focus restored independently
      await page.locator('.tt-doc-select-btn', { hasText: 'M29 長文文書B' }).click();
      await expect(page.locator('.tt-title-input')).toHaveValue('M29 長文文書B', { timeout: 15_000 });
      await expect
        .poll(async () => (await getEditorCursorAndFocusState(page))?.offset, { timeout: 10_000 })
        .toBe(targetB.offset);
      await expect
        .poll(async () => (await getEditorCursorAndFocusState(page))?.scrollTop ?? 0, { timeout: 10_000 })
        .toBeGreaterThan(100);
      const restoredB = await getEditorCursorAndFocusState(page);
      expect(restoredB.line).toBe(45);
      expect(restoredB.isFocused).toBe(true);

      // 5. Switch back to Doc A -> verify Doc A cursor, scroll, and PC auto-focus restored independently
      await page.locator('.tt-doc-select-btn', { hasText: 'M29 長文文書A' }).click();
      await expect(page.locator('.tt-title-input')).toHaveValue('M29 長文文書A', { timeout: 15_000 });
      await expect
        .poll(async () => (await getEditorCursorAndFocusState(page))?.offset, { timeout: 10_000 })
        .toBe(targetA1.offset);
      await expect
        .poll(async () => (await getEditorCursorAndFocusState(page))?.scrollTop ?? 0, { timeout: 10_000 })
        .toBeGreaterThan(200);
      const restoredA1 = await getEditorCursorAndFocusState(page);
      expect(restoredA1.line).toBe(65);
      expect(restoredA1.isFocused).toBe(true);

      // 6. Immediate reload within debounce window (< 250ms) verifies synchronous pagehide/beforeunload capture
      const targetA2 = await moveCursorToLineCol(page, 78, 5);
      await expect
        .poll(async () => (await getEditorCursorAndFocusState(page))?.offset, { timeout: 5_000 })
        .toBe(targetA2.offset);
      // Reload immediately without sleeping past the 250ms/350ms debounce timers
      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
      await expect(page.locator('.tt-title-input')).toHaveValue('M29 長文文書A', { timeout: 15_000 });
      await expect
        .poll(async () => (await getEditorCursorAndFocusState(page))?.offset, { timeout: 15_000 })
        .toBe(targetA2.offset);
      await expect
        .poll(async () => (await getEditorCursorAndFocusState(page))?.scrollTop ?? 0, { timeout: 10_000 })
        .toBeGreaterThan(200);
      const restoredAfterReload = await getEditorCursorAndFocusState(page);
      expect(restoredAfterReload.line).toBe(78);
      expect(restoredAfterReload.isFocused).toBe(true);

      // 7. Offline switching & restoration
      await desktopCtx.setOffline(true);
      await expect(page.locator('.tt-badge-offline')).toBeVisible({ timeout: 10_000 });
      await page.locator('.tt-doc-select-btn', { hasText: 'M29 長文文書B' }).click();
      await expect(page.locator('.tt-title-input')).toHaveValue('M29 長文文書B', { timeout: 15_000 });
      await expect
        .poll(async () => (await getEditorCursorAndFocusState(page))?.offset, { timeout: 10_000 })
        .toBe(targetB.offset);
      const targetBOffline = await moveCursorToLineCol(page, 55, 4);
      await expect
        .poll(
          async () => {
            const items = await readStoredCursorPositions(page);
            return items.find((r) => r.docId === idB)?.cursorOffset ?? -1;
          },
          { timeout: 10_000 }
        )
        .toBe(targetBOffline.offset);
      await page.locator('.tt-doc-select-btn', { hasText: 'M29 長文文書A' }).click();
      await expect(page.locator('.tt-title-input')).toHaveValue('M29 長文文書A', { timeout: 15_000 });
      await page.locator('.tt-doc-select-btn', { hasText: 'M29 長文文書B' }).click();
      await expect(page.locator('.tt-title-input')).toHaveValue('M29 長文文書B', { timeout: 15_000 });
      await expect
        .poll(async () => (await getEditorCursorAndFocusState(page))?.offset, { timeout: 10_000 })
        .toBe(targetBOffline.offset);
      await desktopCtx.setOffline(false);
      await expect(page.locator('.tt-badge-offline')).toHaveCount(0, { timeout: 15_000 });

      // 8. Shortened document body on server -> safe clamping on deep-link reload without error
      await api.login(alice.username, alice.password);
      const docDetail = await api.request('GET', `/api/documents/${idA}`);
      expect(docDetail.status).toBe(200);
      const shortBody = '短文😀終了';
      await api.updateDocument(idA, {
        title: 'M29 長文文書A',
        body: shortBody,
        format: 'markdown',
        folder: null,
        tags: [],
        base_revision: docDetail.json.revision,
      });
      await page.goto(`${baseUrl}/documents/${idA}`, { waitUntil: 'domcontentloaded' });
      await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
      await expect(page.locator('.tt-title-input')).toHaveValue('M29 長文文書A', { timeout: 15_000 });
      await expect
        .poll(async () => (await getEditorCursorAndFocusState(page))?.docLength, { timeout: 15_000 })
        .toBe(shortBody.length);
      const clampedState = await getEditorCursorAndFocusState(page);
      expect(clampedState.offset).toBe(shortBody.length);
      expect(clampedState.isFocused).toBe(true);

      // 9. Cross-account isolation & M33 post-logout erasure within the SAME browser context (shared IndexedDB):
      //    Capture Alice's ownerId, log out Alice (verify Alice's cursor records are erased), log in/register Bob,
      //    and verify Bob's own cursor is isolated from any foreign ownerId entry.
      const health = await api.health();
      if (!usingExisting && health.registration_enabled) {
        const aliceCursorsBeforeLogout = await readStoredCursorPositions(page);
        const aliceRecBeforeLogout = aliceCursorsBeforeLogout.find((r) => r.docId === idB);
        expect(aliceRecBeforeLogout).toBeTruthy();
        const aliceOwnerId = aliceRecBeforeLogout.ownerId;
        expect(aliceOwnerId).not.toBe('');

        const sharedBob = loadSharedSecondaryUser();
        const bob = sharedBob || makeTestUser('m29b');
        await page.locator('.tt-header').getByRole('button', { name: 'ログアウト' }).click();
        await page.locator('.tt-auth-card:not(.tt-auth-checking)').waitFor({ state: 'visible', timeout: 15_000 });
        await expect
          .poll(async () => {
            const remaining = await readStoredCursorPositions(page);
            return remaining.filter((r) => r.ownerId === aliceOwnerId).length;
          }, { timeout: 10_000 })
          .toBe(0);

        if (sharedBob) {
          await loginViaUi(page, bob.username, bob.password);
        } else {
          await registerViaUi(page, bob.username, bob.password, 'ボブM29');
          saveSharedSecondaryUser(bob);
        }
        // Bob creates his own multi-line doc and moves cursor to verify ownerId isolation in shared IndexedDB
        await createNewDocumentViaUi(page);
        await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toMatch(docPathRe);
        const bobDocId = new URL(page.url()).pathname.match(docPathRe)[1];
        expect(bobDocId).not.toBe(idB);
        await page.locator('.tt-title-input').fill('M29 ボブ文書');
        await setEditorBody(page, buildLongDocumentBody('BobDoc', 20));
        await saveDocumentViaUi(page);
        const targetBob = await moveCursorToLineCol(page, 8, 5);
        await expect
          .poll(
            async () => {
              const items = await readStoredCursorPositions(page);
              return items.find((r) => r.docId === bobDocId)?.cursorOffset ?? -1;
            },
            { timeout: 10_000 }
          )
          .toBe(targetBob.offset);

        const storedOwners = await readStoredCursorPositions(page);
        const aliceRecForB = storedOwners.find((r) => r.ownerId === aliceOwnerId && r.docId === idB);
        const bobRec = storedOwners.find((r) => r.docId === bobDocId);
        expect(aliceRecForB).toBeUndefined();
        expect(bobRec).toBeTruthy();
        expect(bobRec.ownerId).not.toBe('');
        expect(bobRec.ownerId).not.toBe(aliceOwnerId);

        // Behavioral isolation: even if Alice's ownerId has a newer conflicting entry for bobDocId
        // in the same IndexedDB store, reloading as Bob must still restore Bob's own offset.
        await page.evaluate(
          ({ foreignOwnerId, targetDocId }) =>
            new Promise((resolve, reject) => {
              const req = indexedDB.open('tamatsuzura');
              req.onerror = () => reject(req.error);
              req.onsuccess = () => {
                const db = req.result;
                const tx = db.transaction('doc_cursor_positions', 'readwrite');
                tx.objectStore('doc_cursor_positions').put({
                  ownerId: foreignOwnerId,
                  docId: targetDocId,
                  cursorOffset: 2,
                  scrollTop: 0,
                  updatedAt: new Date(Date.now() + 60_000).toISOString(),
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
            }),
          { foreignOwnerId: aliceOwnerId, targetDocId: bobDocId }
        );
        await page.reload({ waitUntil: 'domcontentloaded' });
        await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
        await expect(page.locator('.tt-title-input')).toHaveValue('M29 ボブ文書', { timeout: 15_000 });
        await expect
          .poll(async () => (await getEditorCursorAndFocusState(page))?.offset, { timeout: 15_000 })
          .toBe(targetBob.offset);
      }

      // 10. Mobile narrow + touch viewport (360x640, hasTouch: true, pointer: coarse):
      //     Cursor & scroll restore cleanly on list reopen & deep-link reload WITHOUT auto-focusing the editor.
      const mobileCtx = await browser.newContext({
        viewport: { width: 360, height: 640 },
        hasTouch: true,
        isMobile: true,
        ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
        locale: 'ja-JP',
        extraHTTPHeaders: getExtraHeaders(),
      });
      const mobilePage = await mobileCtx.newPage();
      const mobileErrors = attachErrorCollectors(mobilePage);
      try {
        await openApp(mobilePage);
        await loginViaUi(mobilePage, alice.username, alice.password);
        await mobilePage.locator('.tt-doc-select-btn', { hasText: 'M29 長文文書B' }).click();
        await expect(mobilePage.locator('.tt-title-input')).toHaveValue('M29 長文文書B', { timeout: 15_000 });
        await mobilePage.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });

        // Move cursor to line 50 on mobile and wait for debounced IndexedDB persistence
        const targetMobile = await moveCursorToLineCol(mobilePage, 50, 5);
        await expect
          .poll(async () => (await getEditorCursorAndFocusState(mobilePage))?.scrollTop ?? 0, { timeout: 10_000 })
          .toBeGreaterThan(100);
        await expect
          .poll(
            async () => {
              const items = await readStoredCursorPositions(mobilePage);
              return items.find((r) => r.docId === idB)?.cursorOffset ?? -1;
            },
            { timeout: 10_000 }
          )
          .toBe(targetMobile.offset);

        // Return to list (←) -> switch to Doc A -> return to list -> reopen Doc B via list tap:
        // verifies RequestOpenDocument reopen restores cursor & scroll WITHOUT auto-focusing on touch.
        await mobilePage.locator('.tt-editor-toolbar').getByRole('button', { name: '一覧へ' }).click();
        await mobilePage.locator('.tt-doc-select-btn', { hasText: 'M29 長文文書A' }).click();
        await expect(mobilePage.locator('.tt-title-input')).toHaveValue('M29 長文文書A', { timeout: 15_000 });
        await mobilePage.locator('.tt-editor-toolbar').getByRole('button', { name: '一覧へ' }).click();
        await mobilePage.locator('.tt-doc-select-btn', { hasText: 'M29 長文文書B' }).click();
        await expect(mobilePage.locator('.tt-title-input')).toHaveValue('M29 長文文書B', { timeout: 15_000 });
        await expect
          .poll(async () => (await getEditorCursorAndFocusState(mobilePage))?.offset, { timeout: 15_000 })
          .toBe(targetMobile.offset);
        await expect
          .poll(async () => (await getEditorCursorAndFocusState(mobilePage))?.scrollTop ?? 0, { timeout: 10_000 })
          .toBeGreaterThan(100);
        await mobilePage.waitForTimeout(150);
        const mobileListReopened = await getEditorCursorAndFocusState(mobilePage);
        expect(mobileListReopened.line).toBe(50);
        expect(mobileListReopened.isFocused).toBe(false);

        // Reload deep-link URL on mobile: cursor & scroll restored, and editor still NOT auto-focused
        await mobilePage.goto(`${baseUrl}/documents/${idB}`, { waitUntil: 'domcontentloaded' });
        await mobilePage.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
        await expect(mobilePage.locator('.tt-title-input')).toHaveValue('M29 長文文書B', { timeout: 15_000 });
        await expect
          .poll(async () => (await getEditorCursorAndFocusState(mobilePage))?.offset, { timeout: 15_000 })
          .toBe(targetMobile.offset);
        await expect
          .poll(async () => (await getEditorCursorAndFocusState(mobilePage))?.scrollTop ?? 0, { timeout: 10_000 })
          .toBeGreaterThan(100);
        await mobilePage.waitForTimeout(150);
        const mobileRestored = await getEditorCursorAndFocusState(mobilePage);
        expect(mobileRestored.line).toBe(50);
        expect(mobileRestored.isFocused).toBe(false);

        expect(mobileErrors.pageErrors).toEqual([]);
        expect(mobileErrors.consoleErrors).toEqual([]);
      } finally {
        await mobileCtx.close();
      }

      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
    } finally {
      if (usingExisting && alice && createdIds.length > 0) {
        await api.login(alice.username, alice.password).catch(() => {});
        for (const id of createdIds) {
          await api.softDeleteDocument(id).catch(() => {});
          await api.permanentDeleteDocument(id).catch(() => {});
        }
      }
      await desktopCtx.close();
    }
  });
});
