import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getBaseUrl,
  getEditorBody,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
} from '../helpers/live.mjs';

function normalizeApiPath(rawUrl, baseUrl) {
  try {
    const u = new URL(rawUrl);
    const base = new URL(baseUrl + '/');
    const basePath = base.pathname.replace(/\/+$/, '');
    let p = u.pathname;
    if (basePath && p.startsWith(basePath)) {
      p = p.slice(basePath.length) || '/';
    }
    return p;
  } catch {
    return rawUrl;
  }
}

function attachApiRecorder(page, baseUrl) {
  const calls = [];
  page.on('request', (req) => {
    const apiPath = normalizeApiPath(req.url(), baseUrl);
    if (apiPath.startsWith('/api/')) {
      calls.push({
        method: req.method(),
        path: apiPath,
        url: req.url(),
        ts: Date.now(),
      });
    }
  });
  return calls;
}

function countApiCalls(calls, method, exactPath) {
  return calls.filter((c) => c.method === method && c.path === exactPath).length;
}

function bootstrapIncludesSection(rawUrl, section) {
  try {
    const u = new URL(rawUrl);
    const inc = u.searchParams.get('include');
    if (!inc) return true;
    return inc
      .split(',')
      .map((s) => s.trim())
      .includes(section);
  } catch {
    return false;
  }
}

function isSidebarListFetchCall(call) {
  if (call.method !== 'GET') return false;
  if (call.path === '/api/documents') return true;
  return call.path === '/api/workspace/bootstrap' && bootstrapIncludesSection(call.url, 'documents');
}

function isPrefsFetchCall(call) {
  if (call.method !== 'GET') return false;
  if (call.path === '/api/auth/preferences') return true;
  return call.path === '/api/workspace/bootstrap' && bootstrapIncludesSection(call.url, 'preferences');
}

function countBootstrapSectionCalls(calls, section) {
  return calls.filter(
    (c) => c.method === 'GET' && c.path === '/api/workspace/bootstrap' && bootstrapIncludesSection(c.url, section)
  ).length;
}

async function dismissSwBannerIfVisible(page) {
  const laterBtn = page.locator('.tt-sw-update-banner').getByRole('button', { name: 'あとで' });
  if (await laterBtn.isVisible().catch(() => false)) {
    await laterBtn.click();
  }
}

async function waitForCachedDocAndAuthProfile(page, docId) {
  await expect
    .poll(
      () =>
        page.evaluate((targetDocId) => {
          return new Promise((resolve) => {
            const openReq = indexedDB.open('tamatsuzura');
            openReq.onerror = () => resolve(false);
            openReq.onsuccess = () => {
              const db = openReq.result;
              try {
                if (
                  !db.objectStoreNames.contains('auth_profile') ||
                  !db.objectStoreNames.contains('cached_docs') ||
                  !db.objectStoreNames.contains('cached_doc_bodies')
                ) {
                  db.close();
                  resolve(false);
                  return;
                }
                const tx = db.transaction(['auth_profile', 'cached_docs', 'cached_doc_bodies'], 'readonly');
                const authReq = tx.objectStore('auth_profile').get('current');
                authReq.onerror = () => {
                  db.close();
                  resolve(false);
                };
                authReq.onsuccess = () => {
                  const authRec = authReq.result;
                  const ownerId = authRec && authRec.user && authRec.user.id;
                  if (!ownerId) {
                    db.close();
                    resolve(false);
                    return;
                  }
                  const key = [ownerId, targetDocId];
                  const metaReq = tx.objectStore('cached_docs').get(key);
                  const bodyReq = tx.objectStore('cached_doc_bodies').get(key);
                  let metaOk = false;
                  let bodyOk = false;
                  metaReq.onsuccess = () => {
                    metaOk = Boolean(metaReq.result);
                  };
                  bodyReq.onsuccess = () => {
                    bodyOk = Boolean(bodyReq.result);
                  };
                  tx.oncomplete = () => {
                    db.close();
                    resolve(metaOk && bodyOk);
                  };
                  tx.onerror = () => {
                    db.close();
                    resolve(false);
                  };
                  tx.onabort = () => {
                    db.close();
                    resolve(false);
                  };
                };
              } catch {
                db.close();
                resolve(false);
              }
            };
          });
        }, docId),
      { timeout: 10_000 },
    )
    .toBe(true);
}

test.describe('MT-103 / MT-104: M73 Fast Direct Document Launch, Lazy List, SWR, and PWA Standalone Restore', () => {
  test('verifies mobile direct launch, desktop 2-pane/collapsed Undo preservation, SWR cache-first + dirty/401 guards, and PWA standalone restore vs multi-tab isolation', async ({
    browser,
  }) => {
    test.setTimeout(240_000);
    const baseUrl = getBaseUrl();
    const api = new LiveApiClient(baseUrl);
    const runTag = `m73-${Date.now().toString(36)}`;
    const createdDocIds = [];
    let origPrefs = null;

    const desktopCtx = await browser.newContext({
      viewport: { width: 1280, height: 840 },
      locale: 'ja-JP',
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      extraHTTPHeaders: getExtraHeaders(),
    });
    let mobileCtx = null;
    let swrCtx = null;
    let swr401Ctx = null;
    let pwaCtx = null;
    let normalMultiTabCtx = null;

    try {
      // 0. Authenticate shared test user and seed 2 server documents via API
      const setupPage = await desktopCtx.newPage();
      const setupErrors = attachErrorCollectors(setupPage);
      await openApp(setupPage);
      const auth = await loginOrRegisterShared(setupPage, api, 'm73');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);
      origPrefs = await api.resetDisplayPreferencesToDefault();

      const docATitle = `M73 文書A ${runTag}`;
      const docABody = `# M73 ダイレクト起動検証\n\n文書Aの初期本文 (${runTag})`;
      const docBTitle = `M73 文書B ${runTag}`;
      const docBBody = `文書Bの初期本文 (${runTag})`;

      const resA = await api.request('POST', '/api/documents', {
        includeCsrf: true,
        body: { title: docATitle, body: docABody, format: 'markdown', tags: ['m73tag'], folder: 'M73Folder' },
      });
      expect(resA.status, `create docA failed: ${resA.text}`).toBe(201);
      const docAId = resA.json.id;
      createdDocIds.push(docAId);

      const resB = await api.request('POST', '/api/documents', {
        includeCsrf: true,
        body: { title: docBTitle, body: docBBody, format: 'markdown', tags: [], folder: null },
      });
      expect(resB.status, `create docB failed: ${resB.text}`).toBe(201);
      const docBId = resB.json.id;
      createdDocIds.push(docBId);

      const authCookies = await desktopCtx.cookies([baseUrl + '/']);
      await setupPage.close();
      expect(setupErrors.pageErrors).toEqual([]);
      expect(setupErrors.consoleErrors).toEqual([]);

      // -----------------------------------------------------------------------
      // 1. Mobile (390x844) direct /documents/<id> launch:
      //    - Zero list/tags/folders/templates/health API calls before editable
      //    - .tt-sidebar unmounted (#tt-doc-sidebar.tt-slot-empty mounted)
      //    - One-shot JS prefetch (<= 1 /api/auth/me and <= 1 /api/documents/<id>)
      //    - Lazy list load on clicking ReturnToList ("一覧へ")
      // -----------------------------------------------------------------------
      mobileCtx = await browser.newContext({
        viewport: { width: 390, height: 844 },
        locale: 'ja-JP',
        ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
        extraHTTPHeaders: getExtraHeaders(),
      });
      await mobileCtx.addCookies(authCookies);

      const mobilePage = await mobileCtx.newPage();
      const mobileErrors = attachErrorCollectors(mobilePage);
      const mobileApiCalls = attachApiRecorder(mobilePage, baseUrl);

      await mobilePage.goto(`${baseUrl}/documents/${docAId}`, { waitUntil: 'domcontentloaded' });
      await expect(mobilePage.locator('.tt-title-input')).toHaveValue(docATitle, { timeout: 25_000 });
      await mobilePage.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });
      await expect(mobilePage.locator('.tt-badge-online')).toBeVisible({ timeout: 15_000 });

      // Snapshot API calls taken up to full document-editable state
      const callsBeforeList = mobileApiCalls.slice();
      expect(callsBeforeList.filter(isSidebarListFetchCall)).toHaveLength(0);
      expect(countBootstrapSectionCalls(callsBeforeList, 'tags')).toBe(0);
      expect(countBootstrapSectionCalls(callsBeforeList, 'folders')).toBe(0);
      expect(countBootstrapSectionCalls(callsBeforeList, 'templates')).toBe(0);
      expect(countBootstrapSectionCalls(callsBeforeList, 'storage_usage')).toBe(0);
      expect(countApiCalls(callsBeforeList, 'GET', '/api/documents')).toBe(0);
      expect(countApiCalls(callsBeforeList, 'GET', '/api/tags')).toBe(0);
      expect(countApiCalls(callsBeforeList, 'GET', '/api/folders')).toBe(0);
      expect(countApiCalls(callsBeforeList, 'GET', '/api/templates')).toBe(0);
      expect(countApiCalls(callsBeforeList, 'GET', '/api/health')).toBe(0);
      expect(countApiCalls(callsBeforeList, 'GET', '/api/auth/storage-usage')).toBe(0);
      // Preferences/cursors are deferred to post-open 1500ms idle hydration (must never precede document fetch)
      const mobileDocIdx = callsBeforeList.findIndex(
        (c) => c.method === 'GET' && c.path === `/api/documents/${docAId}`
      );
      const mobilePrefsIdx = callsBeforeList.findIndex(isPrefsFetchCall);
      expect(mobileDocIdx).toBeGreaterThanOrEqual(0);
      expect(mobilePrefsIdx === -1 || mobilePrefsIdx > mobileDocIdx).toBe(true);
      // JS prefetch one-shot handoff: no duplicate auth or doc fetches
      expect(countApiCalls(callsBeforeList, 'GET', '/api/auth/me')).toBe(1);
      expect(countApiCalls(callsBeforeList, 'GET', `/api/documents/${docAId}`)).toBe(1);

      // Sidebar VDOM omitted, placeholder preserves .tt-shell slot index
      await expect(mobilePage.locator('aside.tt-sidebar')).toHaveCount(0);
      await expect(mobilePage.locator('#tt-doc-sidebar.tt-slot-empty')).toHaveCount(1);

      // Click ReturnToList ("一覧へ") -> lazy list/tags/folders fetch fires now (consolidated via M77 bootstrap)
      await dismissSwBannerIfVisible(mobilePage);
      await Promise.all([
        mobilePage.waitForResponse(
          (res) => {
            if (res.request().method() !== 'GET' || res.status() !== 200) return false;
            const p = normalizeApiPath(res.url(), baseUrl);
            return p === '/api/documents' || (p === '/api/workspace/bootstrap' && bootstrapIncludesSection(res.url(), 'documents'));
          },
          { timeout: 15_000 }
        ),
        mobilePage.locator('button[aria-label="一覧へ"]').click(),
      ]);
      await expect(mobilePage.locator('aside.tt-sidebar')).toBeVisible({ timeout: 15_000 });
      await expect(mobilePage.locator('aside.tt-sidebar')).toContainText(docATitle);
      await expect(mobilePage.locator('aside.tt-sidebar')).toContainText(docBTitle);
      const usedBootstrapForSidebar = countBootstrapSectionCalls(mobileApiCalls, 'documents') >= 1;
      if (usedBootstrapForSidebar) {
        expect(countBootstrapSectionCalls(mobileApiCalls, 'tags')).toBeGreaterThanOrEqual(1);
        expect(countBootstrapSectionCalls(mobileApiCalls, 'folders')).toBeGreaterThanOrEqual(1);
      } else {
        expect(countApiCalls(mobileApiCalls, 'GET', '/api/documents')).toBeGreaterThanOrEqual(1);
        expect(countApiCalls(mobileApiCalls, 'GET', '/api/tags')).toBeGreaterThanOrEqual(1);
        expect(countApiCalls(mobileApiCalls, 'GET', '/api/folders')).toBeGreaterThanOrEqual(1);
      }

      await mobilePage.close();
      expect(mobileErrors.pageErrors).toEqual([]);
      expect(mobileErrors.consoleErrors).toEqual([]);

      // -----------------------------------------------------------------------
      // 2. Desktop (1280x840):
      //    2a. 2-pane expanded: target document loads BEFORE lazy list APIs
      //    2b. Collapsed sidebar: zero list APIs on direct open; expanding sidebar
      //        and narrow<->wide viewport resize preserve CodeMirror Undo history
      // -----------------------------------------------------------------------
      const desktopExpandedPage = await desktopCtx.newPage();
      const desktopExpandedErrors = attachErrorCollectors(desktopExpandedPage);
      const desktopExpandedCalls = attachApiRecorder(desktopExpandedPage, baseUrl);

      await desktopExpandedPage.goto(`${baseUrl}/documents/${docAId}`, { waitUntil: 'domcontentloaded' });
      await expect(desktopExpandedPage.locator('.tt-title-input')).toHaveValue(docATitle, { timeout: 25_000 });
      await desktopExpandedPage.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });
      // Wait for background lazy sidebar load on expanded desktop
      await expect(desktopExpandedPage.locator('aside.tt-sidebar')).toContainText(docBTitle, { timeout: 20_000 });

      const firstDocIdx = desktopExpandedCalls.findIndex(
        (c) => c.method === 'GET' && c.path === `/api/documents/${docAId}`
      );
      const firstListIdx = desktopExpandedCalls.findIndex(isSidebarListFetchCall);
      expect(firstDocIdx).toBeGreaterThanOrEqual(0);
      expect(firstListIdx).toBeGreaterThan(firstDocIdx);
      expect(countApiCalls(desktopExpandedCalls, 'GET', '/api/health')).toBe(0);

      // Collapse desktop sidebar so displaySettings persists sidebarCollapsed=true in desktopCtx
      const sidebarToggle = desktopExpandedPage.locator('.tt-sidebar-toggle-btn');
      await expect(sidebarToggle).toHaveAttribute('aria-expanded', 'true');
      await sidebarToggle.click();
      await expect(sidebarToggle).toHaveAttribute('aria-expanded', 'false');
      await expect(desktopExpandedPage.locator('aside.tt-sidebar')).toHaveCount(0);
      await expect(desktopExpandedPage.locator('#tt-doc-sidebar.tt-slot-empty')).toHaveCount(1);
      await desktopExpandedPage.waitForTimeout(350);
      await desktopExpandedPage.close();
      expect(desktopExpandedErrors.pageErrors).toEqual([]);
      expect(desktopExpandedErrors.consoleErrors).toEqual([]);

      // 2b. Fresh desktop page with sidebarCollapsed=true -> direct /documents/<id> omits list APIs & VDOM
      const desktopCollapsedPage = await desktopCtx.newPage();
      const desktopCollapsedErrors = attachErrorCollectors(desktopCollapsedPage);
      const desktopCollapsedCalls = attachApiRecorder(desktopCollapsedPage, baseUrl);

      await desktopCollapsedPage.goto(`${baseUrl}/documents/${docAId}`, { waitUntil: 'domcontentloaded' });
      await expect(desktopCollapsedPage.locator('.tt-title-input')).toHaveValue(docATitle, { timeout: 25_000 });
      await desktopCollapsedPage.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });
      await expect(desktopCollapsedPage.locator('.tt-badge-online')).toBeVisible({ timeout: 15_000 });
      await desktopCollapsedPage.waitForTimeout(300);

      expect(desktopCollapsedCalls.filter(isSidebarListFetchCall)).toHaveLength(0);
      expect(countBootstrapSectionCalls(desktopCollapsedCalls, 'tags')).toBe(0);
      expect(countBootstrapSectionCalls(desktopCollapsedCalls, 'folders')).toBe(0);
      expect(countApiCalls(desktopCollapsedCalls, 'GET', '/api/documents')).toBe(0);
      expect(countApiCalls(desktopCollapsedCalls, 'GET', '/api/tags')).toBe(0);
      expect(countApiCalls(desktopCollapsedCalls, 'GET', '/api/folders')).toBe(0);
      await expect(desktopCollapsedPage.locator('aside.tt-sidebar')).toHaveCount(0);
      await expect(desktopCollapsedPage.locator('#tt-doc-sidebar.tt-slot-empty')).toHaveCount(1);

      // Type into CodeMirror, expand sidebar lazily, then Undo to verify CodeMirror was NOT remounted
      const cm = desktopCollapsedPage.locator('.cm-content');
      await cm.click();
      await desktopCollapsedPage.keyboard.press('End');
      const undoToken = ' [UNDO_SIDEBAR_M73]';
      await desktopCollapsedPage.keyboard.type(undoToken);
      await expect
        .poll(() => getEditorBody(desktopCollapsedPage), { timeout: 5_000 })
        .toContain(undoToken);

      await Promise.all([
        desktopCollapsedPage.waitForResponse(
          (res) => {
            if (res.request().method() !== 'GET' || res.status() !== 200) return false;
            const p = normalizeApiPath(res.url(), baseUrl);
            return p === '/api/documents' || (p === '/api/workspace/bootstrap' && bootstrapIncludesSection(res.url(), 'documents'));
          },
          { timeout: 15_000 }
        ),
        desktopCollapsedPage.locator('.tt-sidebar-toggle-btn').click(),
      ]);
      await expect(desktopCollapsedPage.locator('aside.tt-sidebar')).toBeVisible({ timeout: 15_000 });
      await expect(desktopCollapsedPage.locator('aside.tt-sidebar')).toContainText(docBTitle, { timeout: 15_000 });

      // Press Ctrl+Z -> undoToken must be undone cleanly (CodeMirror instance survived slot swap)
      await cm.click();
      await desktopCollapsedPage.keyboard.press('ControlOrMeta+z');
      await expect
        .poll(() => getEditorBody(desktopCollapsedPage), { timeout: 5_000 })
        .not.toContain(undoToken);

      // Narrow (< 900px) -> type -> Wide (>= 900px) resize also preserves Undo history
      await desktopCollapsedPage.setViewportSize({ width: 390, height: 844 });
      await expect(desktopCollapsedPage.locator('aside.tt-sidebar')).toHaveCount(0);
      await cm.click();
      await desktopCollapsedPage.keyboard.press('End');
      const resizeUndoToken = ' [UNDO_RESIZE_M73]';
      await desktopCollapsedPage.keyboard.type(resizeUndoToken);
      await expect
        .poll(() => getEditorBody(desktopCollapsedPage), { timeout: 5_000 })
        .toContain(resizeUndoToken);

      await desktopCollapsedPage.setViewportSize({ width: 1280, height: 840 });
      await expect(desktopCollapsedPage.locator('aside.tt-sidebar')).toBeVisible({ timeout: 10_000 });
      await cm.click();
      await desktopCollapsedPage.keyboard.press('ControlOrMeta+z');
      await expect
        .poll(() => getEditorBody(desktopCollapsedPage), { timeout: 5_000 })
        .not.toContain(resizeUndoToken);

      await desktopCollapsedPage.waitForTimeout(250);
      await desktopCollapsedPage.close();
      expect(desktopCollapsedErrors.pageErrors).toEqual([]);
      expect(desktopCollapsedErrors.consoleErrors).toEqual([]);

      // -----------------------------------------------------------------------
      // 3a. Decoupled SWR cache-first immediate display + dirty edit protection:
      //     Prime an isolated context (serviceWorkers: 'block' so page.route()
      //     deterministically gates network across Chromium, Firefox, and WebKit)
      //     with auth_profile & docA cached in IndexedDB, then update docA concurrently
      //     on the server, delay /api/auth/me & /api/documents/<docAId>,
      //     verify cached doc renders & accepts edits BEFORE network completes,
      //     verify mutating buttons disabled while SWR pending,
      //     and verify local edit is preserved with server-update sticky notice on revalidation.
      // -----------------------------------------------------------------------
      swrCtx = await browser.newContext({
        viewport: { width: 1280, height: 840 },
        locale: 'ja-JP',
        serviceWorkers: 'block',
        ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
        extraHTTPHeaders: getExtraHeaders(),
      });
      await swrCtx.addCookies(authCookies);

      const primeSwrPage = await swrCtx.newPage();
      await primeSwrPage.goto(`${baseUrl}/documents/${docAId}`, { waitUntil: 'domcontentloaded' });
      await expect(primeSwrPage.locator('.tt-title-input')).toHaveValue(docATitle, { timeout: 25_000 });
      await expect(primeSwrPage.locator('.tt-badge-online')).toBeVisible({ timeout: 15_000 });
      await waitForCachedDocAndAuthProfile(primeSwrPage, docAId);
      await primeSwrPage.close();

      const docABodyServerNewer = `# M73 サーバ側更新版\n\n別端末で更新された本文 (${runTag})`;
      const putServerRes = await api.request('PUT', `/api/documents/${docAId}`, {
        includeCsrf: true,
        body: {
          title: docATitle,
          body: docABodyServerNewer,
          format: 'markdown',
          tags: ['m73tag'],
          folder: 'M73Folder',
          base_revision: resA.json.revision,
        },
      });
      expect(putServerRes.status, `concurrent server update failed: ${putServerRes.text}`).toBe(200);

      let releaseSwrGate;
      const swrGate = new Promise((resolve) => {
        releaseSwrGate = resolve;
      });
      let authIntercepted = false;

      const swrPage = await swrCtx.newPage();
      const swrErrors = attachErrorCollectors(swrPage);
      await swrPage.route('**/api/auth/me', async (route) => {
        if (!authIntercepted) {
          authIntercepted = true;
          await swrGate;
        }
        await route.continue();
      });
      await swrPage.route(`**/api/documents/${docAId}`, async (route) => {
        if (route.request().method() === 'GET') {
          await swrGate;
        }
        await route.continue();
      });

      await swrPage.goto(`${baseUrl}/documents/${docAId}`, { waitUntil: 'domcontentloaded' });
      // BEFORE releasing swrGate, cached docA must render via SWR immediately
      await expect(swrPage.locator('.tt-title-input')).toHaveValue(docATitle, { timeout: 20_000 });
      await expect
        .poll(() => getEditorBody(swrPage), { timeout: 10_000 })
        .toContain(`文書Aの初期本文 (${runTag})`);
      // Status badge shows checking (not offline error) and mutating header button is disabled
      await expect(swrPage.locator('.tt-badge-checking')).toBeVisible({ timeout: 5_000 });
      await expect(swrPage.locator('.tt-header').getByRole('button', { name: '新規作成', exact: true })).toBeDisabled();

      // User starts typing immediately during SWR before auth/doc network finishes
      const swrLocalToken = ' [SWR_LOCAL_EDIT]';
      const swrCm = swrPage.locator('.cm-content');
      await swrCm.click();
      await swrPage.keyboard.press('End');
      await swrPage.keyboard.type(swrLocalToken);
      await expect(swrPage.locator('.tt-state-unsaved')).toBeVisible({ timeout: 10_000 });

      // Release delayed network responses -> same-user promotion + background doc revalidation
      releaseSwrGate();
      await expect(swrPage.locator('.tt-badge-online')).toBeVisible({ timeout: 15_000 });
      await expect(swrPage.locator('.tt-toast-region')).toContainText('サーバ側に新しい版があります。', {
        timeout: 15_000,
      });
      // User's local edit MUST NOT be overwritten by newer server revision
      const bodyAfterSwrReval = await getEditorBody(swrPage);
      expect(bodyAfterSwrReval).toContain(swrLocalToken);
      expect(bodyAfterSwrReval).not.toContain('別端末で更新された本文');
      // Mutating button re-enables after revalidation completes
      await expect(swrPage.locator('.tt-header').getByRole('button', { name: '新規作成', exact: true })).toBeEnabled({
        timeout: 10_000,
      });
      await swrPage.close();
      expect(swrErrors.pageErrors).toEqual([]);
      expect(swrErrors.consoleErrors).toEqual([]);

      // -----------------------------------------------------------------------
      // 3b. SWR 401 defense-in-depth teardown:
      //     Prime an isolated context with cached auth_profile + docA, then return 401
      //     for /api/auth/me after SWR paints cached content -> verify immediate auth form,
      //     editor reset, URL return to '/', and lazy /api/health fetch.
      // -----------------------------------------------------------------------
      swr401Ctx = await browser.newContext({
        viewport: { width: 390, height: 844 },
        locale: 'ja-JP',
        serviceWorkers: 'block',
        ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
        extraHTTPHeaders: getExtraHeaders(),
      });
      await swr401Ctx.addCookies(authCookies);

      const prime401Page = await swr401Ctx.newPage();
      await prime401Page.goto(`${baseUrl}/documents/${docAId}`, { waitUntil: 'domcontentloaded' });
      await expect(prime401Page.locator('.tt-title-input')).toHaveValue(docATitle, { timeout: 25_000 });
      await expect(prime401Page.locator('.tt-badge-online')).toBeVisible({ timeout: 15_000 });
      await waitForCachedDocAndAuthProfile(prime401Page, docAId);
      await prime401Page.close();

      let release401Gate;
      const gate401 = new Promise((resolve) => {
        release401Gate = resolve;
      });

      const page401 = await swr401Ctx.newPage();
      const errors401 = attachErrorCollectors(page401);
      const calls401 = attachApiRecorder(page401, baseUrl);
      await page401.route('**/api/auth/me', async (route) => {
        await gate401;
        await route.fulfill({
          status: 401,
          contentType: 'application/json',
          body: JSON.stringify({ error: { code: 'unauthorized', message: 'Session expired' } }),
        });
      });

      await page401.goto(`${baseUrl}/documents/${docAId}`, { waitUntil: 'domcontentloaded' });
      // SWR paints cached docA before 401 arrives
      await expect(page401.locator('.tt-title-input')).toHaveValue(docATitle, { timeout: 20_000 });

      // Release 401 -> M33 defense-in-depth reset clears editor, returns to auth screen, fetches /api/health
      release401Gate();
      await expect(page401.locator('.tt-auth-form')).toBeVisible({ timeout: 15_000 });
      await expect(page401.locator('.cm-editor')).toHaveCount(0);
      await expect
        .poll(() => new URL(page401.url()).pathname.endsWith(`/documents/${docAId}`), { timeout: 10_000 })
        .toBe(false);
      await expect
        .poll(() => countApiCalls(calls401, 'GET', '/api/health'), { timeout: 10_000 })
        .toBeGreaterThanOrEqual(1);

      await page401.close();
      expect(errors401.pageErrors).toEqual([]);
      expect(errors401.consoleErrors).toEqual([]);

      // -----------------------------------------------------------------------
      // 4a. PWA standalone mode (matchMedia('(display-mode: standalone)') stub):
      //     - Opening docA records last-opened doc in localStorage
      //     - Relaunching '/' restores docA directly WITHOUT list/tags/folders APIs
      //     - Clicking ReturnToList clears stored record so next '/' opens list
      // -----------------------------------------------------------------------
      pwaCtx = await browser.newContext({
        viewport: { width: 390, height: 844 },
        locale: 'ja-JP',
        ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
        extraHTTPHeaders: getExtraHeaders(),
      });
      await pwaCtx.addInitScript(() => {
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
      });
      await pwaCtx.addCookies(authCookies);

      const pwaPrimePage = await pwaCtx.newPage();
      const pwaPrimeErrors = attachErrorCollectors(pwaPrimePage);
      await pwaPrimePage.goto(`${baseUrl}/documents/${docAId}`, { waitUntil: 'domcontentloaded' });
      await expect(pwaPrimePage.locator('.tt-title-input')).toHaveValue(docATitle, { timeout: 25_000 });
      await expect(pwaPrimePage.locator('.tt-badge-online')).toBeVisible({ timeout: 15_000 });

      const storedPwaBeforeRelaunch = await pwaPrimePage.evaluate(() => {
        const out = {};
        for (let i = 0; i < window.localStorage.length; i += 1) {
          const k = window.localStorage.key(i);
          if (k && k.startsWith('tamatsuzura_pwa_last_doc:')) {
            out[k] = window.localStorage.getItem(k);
          }
        }
        return out;
      });
      expect(Object.values(storedPwaBeforeRelaunch).some((v) => v && v.includes(docAId))).toBe(true);
      await pwaPrimePage.close();
      expect(pwaPrimeErrors.pageErrors).toEqual([]);
      expect(pwaPrimeErrors.consoleErrors).toEqual([]);

      // Simulate PWA memory-eviction relaunch at '/'
      const pwaRelaunchPage = await pwaCtx.newPage();
      const pwaRelaunchErrors = attachErrorCollectors(pwaRelaunchPage);
      const pwaRelaunchCalls = attachApiRecorder(pwaRelaunchPage, baseUrl);

      await pwaRelaunchPage.goto(`${baseUrl}/`, { waitUntil: 'domcontentloaded' });
      await expect(pwaRelaunchPage.locator('.tt-title-input')).toHaveValue(docATitle, { timeout: 25_000 });
      await expect(pwaRelaunchPage.locator('.tt-badge-online')).toBeVisible({ timeout: 15_000 });
      await expect
        .poll(() => pwaRelaunchPage.url(), { timeout: 10_000 })
        .toContain(`/documents/${docAId}`);

      const pwaBootCalls = pwaRelaunchCalls.slice();
      expect(pwaBootCalls.filter(isSidebarListFetchCall)).toHaveLength(0);
      expect(countBootstrapSectionCalls(pwaBootCalls, 'tags')).toBe(0);
      expect(countBootstrapSectionCalls(pwaBootCalls, 'folders')).toBe(0);
      expect(countBootstrapSectionCalls(pwaBootCalls, 'templates')).toBe(0);
      expect(countBootstrapSectionCalls(pwaBootCalls, 'storage_usage')).toBe(0);
      expect(countApiCalls(pwaBootCalls, 'GET', '/api/documents')).toBe(0);
      expect(countApiCalls(pwaBootCalls, 'GET', '/api/tags')).toBe(0);
      expect(countApiCalls(pwaBootCalls, 'GET', '/api/folders')).toBe(0);
      expect(countApiCalls(pwaBootCalls, 'GET', '/api/templates')).toBe(0);
      expect(countApiCalls(pwaBootCalls, 'GET', '/api/health')).toBe(0);
      expect(countApiCalls(pwaBootCalls, 'GET', '/api/auth/storage-usage')).toBe(0);
      const pwaDocIdx = pwaBootCalls.findIndex(
        (c) => c.method === 'GET' && c.path === `/api/documents/${docAId}`
      );
      const pwaPrefsIdx = pwaBootCalls.findIndex(isPrefsFetchCall);
      expect(pwaDocIdx).toBeGreaterThanOrEqual(0);
      expect(pwaPrefsIdx === -1 || pwaPrefsIdx > pwaDocIdx).toBe(true);
      await expect(pwaRelaunchPage.locator('aside.tt-sidebar')).toHaveCount(0);

      // Explicitly return to list -> clears PWA stored doc
      await dismissSwBannerIfVisible(pwaRelaunchPage);
      await pwaRelaunchPage.locator('button[aria-label="一覧へ"]').click();
      await expect(pwaRelaunchPage.locator('aside.tt-sidebar')).toBeVisible({ timeout: 15_000 });

      const storedPwaAfterReturn = await pwaRelaunchPage.evaluate(() => {
        const out = [];
        for (let i = 0; i < window.localStorage.length; i += 1) {
          const k = window.localStorage.key(i);
          if (k && k.startsWith('tamatsuzura_pwa_last_doc:')) {
            out.push(window.localStorage.getItem(k));
          }
        }
        return out;
      });
      expect(storedPwaAfterReturn).toEqual([]);
      await pwaRelaunchPage.close();

      // Next PWA '/' launch opens the document list (does NOT resurrect cleared docA)
      const pwaAfterClearPage = await pwaCtx.newPage();
      const pwaAfterClearErrors = attachErrorCollectors(pwaAfterClearPage);
      await pwaAfterClearPage.goto(`${baseUrl}/`, { waitUntil: 'domcontentloaded' });
      await expect(pwaAfterClearPage.locator('aside.tt-sidebar')).toBeVisible({ timeout: 25_000 });
      await expect(pwaAfterClearPage.locator('.tt-title-input')).toHaveCount(0);
      await pwaAfterClearPage.close();
      expect(pwaRelaunchErrors.pageErrors).toEqual([]);
      expect(pwaRelaunchErrors.consoleErrors).toEqual([]);
      expect(pwaAfterClearErrors.pageErrors).toEqual([]);
      expect(pwaAfterClearErrors.consoleErrors).toEqual([]);

      // -----------------------------------------------------------------------
      // 4b. Normal browser (non-standalone) multi-tab non-interference:
      //     Opening docB / docA in Tab 1 NEVER records PWA last-doc and NEVER
      //     hijacks Tab 2 loaded/reloaded on '/'.
      // -----------------------------------------------------------------------
      normalMultiTabCtx = await browser.newContext({
        viewport: { width: 1280, height: 840 },
        locale: 'ja-JP',
        ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
        extraHTTPHeaders: getExtraHeaders(),
      });
      await normalMultiTabCtx.addCookies(authCookies);

      const tab1 = await normalMultiTabCtx.newPage();
      const tab1Errors = attachErrorCollectors(tab1);
      await tab1.goto(`${baseUrl}/documents/${docBId}`, { waitUntil: 'domcontentloaded' });
      await expect(tab1.locator('.tt-title-input')).toHaveValue(docBTitle, { timeout: 25_000 });
      await expect(tab1.locator('.tt-badge-online')).toBeVisible({ timeout: 15_000 });

      const normalPwaKeys = await tab1.evaluate(() => {
        const keys = [];
        for (let i = 0; i < window.localStorage.length; i += 1) {
          const k = window.localStorage.key(i);
          if (k && k.startsWith('tamatsuzura_pwa_last_doc:')) {
            keys.push(k);
          }
        }
        return keys;
      });
      expect(normalPwaKeys).toEqual([]);

      // Tab 2 opens '/' -> stays on '/' list without being hijacked to docB
      const tab2 = await normalMultiTabCtx.newPage();
      const tab2Errors = attachErrorCollectors(tab2);
      await tab2.goto(`${baseUrl}/`, { waitUntil: 'domcontentloaded' });
      await expect(tab2.locator('aside.tt-sidebar')).toBeVisible({ timeout: 25_000 });
      await expect(tab2.locator('.tt-title-input')).toHaveCount(0);
      expect(new URL(tab2.url()).pathname.endsWith(`/documents/${docBId}`)).toBe(false);

      // Navigate Tab 1 to docA, reload Tab 2 -> Tab 2 still stays on '/'
      await tab1.goto(`${baseUrl}/documents/${docAId}`, { waitUntil: 'domcontentloaded' });
      await expect(tab1.locator('.tt-title-input')).toHaveValue(docATitle, { timeout: 25_000 });

      await tab2.reload({ waitUntil: 'domcontentloaded' });
      await expect(tab2.locator('aside.tt-sidebar')).toBeVisible({ timeout: 25_000 });
      await expect(tab2.locator('.tt-title-input')).toHaveCount(0);
      expect(new URL(tab2.url()).pathname.includes('/documents/')).toBe(false);

      await tab1.close();
      await tab2.close();
      expect(tab1Errors.pageErrors).toEqual([]);
      expect(tab1Errors.consoleErrors).toEqual([]);
      expect(tab2Errors.pageErrors).toEqual([]);
      expect(tab2Errors.consoleErrors).toEqual([]);
    } finally {
      if (origPrefs) {
        await api.restoreUserPreferences(origPrefs).catch(() => {});
      }
      for (const id of createdDocIds) {
        await api.request('DELETE', `/api/documents/${id}`, { includeCsrf: true }).catch(() => {});
        await api.request('DELETE', `/api/documents/${id}/permanent`, { includeCsrf: true }).catch(() => {});
      }
      await desktopCtx.close().catch(() => {});
      if (mobileCtx) await mobileCtx.close().catch(() => {});
      if (swrCtx) await swrCtx.close().catch(() => {});
      if (swr401Ctx) await swr401Ctx.close().catch(() => {});
      if (pwaCtx) await pwaCtx.close().catch(() => {});
      if (normalMultiTabCtx) await normalMultiTabCtx.close().catch(() => {});
    }
  });
});
