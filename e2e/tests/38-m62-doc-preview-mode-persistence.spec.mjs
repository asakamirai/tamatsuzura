import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  createNewDocumentViaUi,
  getBaseUrl,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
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

async function readDocViewModesFromIdb(page) {
  return page.evaluate(
    () =>
      new Promise((resolve, reject) => {
        const req = indexedDB.open('tamatsuzura');
        req.onerror = () => reject(req.error);
        req.onsuccess = () => {
          const db = req.result;
          const version = db.version;
          if (!db.objectStoreNames.contains('doc_view_modes')) {
            db.close();
            resolve({ version, items: [] });
            return;
          }
          const tx = db.transaction('doc_view_modes', 'readonly');
          const getAll = tx.objectStore('doc_view_modes').getAll();
          getAll.onerror = () => {
            db.close();
            reject(getAll.error);
          };
          getAll.onsuccess = () => {
            const items = Array.isArray(getAll.result) ? getAll.result : [];
            db.close();
            resolve({ version, items });
          };
        };
      })
  );
}

async function openAdvancedDisplaySettings(page) {
  const bar = page.locator('.tt-display-settings-bar');
  if (!(await bar.isVisible().catch(() => false))) {
    const menuBtn = page.locator('.tt-header').getByRole('button', { name: 'メニュー' });
    if (await menuBtn.isVisible().catch(() => false)) {
      await menuBtn.click();
    }
    await page.locator('.tt-header').getByRole('button', { name: '表示' }).click();
    await bar.waitFor({ state: 'visible', timeout: 10_000 });
  }
  const advancedSection = bar.locator('.tt-display-advanced-section');
  if (!(await advancedSection.isVisible().catch(() => false))) {
    await bar.locator('.tt-display-advanced-toggle-btn').click();
    await advancedSection.waitFor({ state: 'visible', timeout: 10_000 });
  }
  return bar;
}

async function closeDisplaySettingsBar(page) {
  const bar = page.locator('.tt-display-settings-bar');
  if (!(await bar.isVisible().catch(() => false))) {
    return;
  }
  const menuBtn = page.locator('.tt-header').getByRole('button', { name: 'メニュー' });
  if (await menuBtn.isVisible().catch(() => false)) {
    await menuBtn.click();
  }
  await page.locator('.tt-header').getByRole('button', { name: '表示' }).click();
  await bar.waitFor({ state: 'hidden', timeout: 10_000 });
}

test.describe('MT-74: Per-Document Local Markdown Preview Mode Persistence (M62)', () => {
  test('remembers edit/split/preview per document locally (IndexedDB v8), preserves memory across plain-text & narrow fallbacks, supports device-local ON/OFF toggle, works offline & on mobile 360px, and clears on logout', async ({
    page,
    browser,
  }) => {
    test.setTimeout(180_000);
    await page.setViewportSize({ width: 1280, height: 860 });
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();
    const baseUrl = getBaseUrl();
    const basePath = getBasePathPrefix();
    const docPathRe = new RegExp(`^${escapeRegExp(basePath)}/documents/([A-Za-z0-9_-]{1,64})$`);

    await openApp(page);
    const { creds: user } = await loginOrRegisterShared(page, api, 'm62');
    if (!user) {
      test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
      return;
    }

    const runTag = Date.now().toString(36);
    const titleA = `M62 分割文書A ${runTag}`;
    const titleB = `M62 閲覧文書B ${runTag}`;
    const titleC = `M62 未記憶文書C ${runTag}`;
    const titleP = `M62 プレーン文書P ${runTag}`;
    const createdIds = [];

    try {
      // 1. Create Markdown Doc A, B, C and PlainText Doc P
      await createNewDocumentViaUi(page);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toMatch(docPathRe);
      const idA = new URL(page.url()).pathname.match(docPathRe)[1];
      createdIds.push(idA);
      await page.locator('.tt-title-input').fill(titleA);
      await setEditorBody(page, '# 文書A 見出し\n\n分割プレビュー記憶の本文A');
      await saveDocumentViaUi(page);

      await createNewDocumentViaUi(page);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).not.toBe(`${basePath}/documents/${idA}`);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toMatch(docPathRe);
      const idB = new URL(page.url()).pathname.match(docPathRe)[1];
      createdIds.push(idB);
      await page.locator('.tt-title-input').fill(titleB);
      await setEditorBody(page, '# 文書B 見出し\n\n閲覧プレビュー記憶の本文B');
      await saveDocumentViaUi(page);

      await createNewDocumentViaUi(page);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).not.toBe(`${basePath}/documents/${idB}`);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toMatch(docPathRe);
      const idC = new URL(page.url()).pathname.match(docPathRe)[1];
      createdIds.push(idC);
      await page.locator('.tt-title-input').fill(titleC);
      await setEditorBody(page, '# 文書C 見出し\n\n未記憶の既定編集文書C');
      await saveDocumentViaUi(page);

      await createNewDocumentViaUi(page);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).not.toBe(`${basePath}/documents/${idC}`);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toMatch(docPathRe);
      const idP = new URL(page.url()).pathname.match(docPathRe)[1];
      createdIds.push(idP);
      await page.locator('.tt-title-input').fill(titleP);
      await page.locator('.tt-editor-toolbar').getByRole('button', { name: '整理' }).click();
      await page.locator('.tt-metadata-panel select').selectOption('plain_text');
      await setEditorBody(page, 'プレーンテキスト本文P');
      await saveDocumentViaUi(page);
      await page.locator('.tt-editor-toolbar').getByRole('button', { name: '整理' }).click();

      // 2. Switch Doc A -> Split, Doc B -> Preview; verify Doc C remains Edit and IDB stores only explicit switches
      await page.locator('.tt-doc-select-btn', { hasText: titleA }).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(titleA, { timeout: 15_000 });
      await expect(page.getByRole('tab', { name: '編集' })).toHaveAttribute('aria-selected', 'true');
      await page.getByRole('tab', { name: '分割' }).click();
      await expect(page.locator('.tt-workspace-split')).toBeVisible({ timeout: 10_000 });
      await expect(page.locator('.tt-preview-pane')).toContainText('分割プレビュー記憶の本文A');

      await page.locator('.tt-doc-select-btn', { hasText: titleB }).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(titleB, { timeout: 15_000 });
      await expect(page.getByRole('tab', { name: '編集' })).toHaveAttribute('aria-selected', 'true');
      await page.getByRole('tab', { name: 'プレビュー' }).click();
      await expect(page.locator('.tt-workspace-preview')).toBeVisible({ timeout: 10_000 });
      await expect(page.locator('.tt-preview-pane')).toContainText('閲覧プレビュー記憶の本文B');

      // Opening unremembered Doc C defaults to Edit
      await page.locator('.tt-doc-select-btn', { hasText: titleC }).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(titleC, { timeout: 15_000 });
      await expect(page.getByRole('tab', { name: '編集' })).toHaveAttribute('aria-selected', 'true');
      await expect(page.locator('.tt-workspace-edit')).toBeVisible();

      // Verify IndexedDB v9 doc_view_modes contents (only docA=split, docB=preview; docC not written)
      await expect
        .poll(
          async () => {
            const snap = await readDocViewModesFromIdb(page);
            const map = Object.fromEntries(snap.items.map((r) => [r.docId, r.viewMode]));
            return { version: snap.version, a: map[idA], b: map[idB], hasC: idC in map };
          },
          { timeout: 10_000 }
        )
        .toEqual({ version: 9, a: 'split', b: 'preview', hasC: false });

      // Explicitly switch Doc C Preview -> Edit to verify explicit 'edit' persistence in IndexedDB
      await page.getByRole('tab', { name: 'プレビュー' }).click();
      await expect(page.locator('.tt-workspace-preview')).toBeVisible({ timeout: 10_000 });
      await page.getByRole('tab', { name: '編集' }).click();
      await expect(page.locator('.tt-workspace-edit')).toBeVisible({ timeout: 10_000 });
      await expect
        .poll(
          async () => {
            const snap = await readDocViewModesFromIdb(page);
            return snap.items.find((r) => r.docId === idC)?.viewMode;
          },
          { timeout: 10_000 }
        )
        .toBe('edit');

      // Switching between Doc A (Split), Doc C (explicitly remembered Edit), and Doc A restores per-document modes
      await page.locator('.tt-doc-select-btn', { hasText: titleA }).click();
      await expect(page.locator('.tt-workspace-split')).toBeVisible({ timeout: 15_000 });
      await expect(page.locator('.tt-preview-pane')).toContainText('分割プレビュー記憶の本文A');

      await page.locator('.tt-doc-select-btn', { hasText: titleC }).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(titleC, { timeout: 15_000 });
      await expect(page.locator('.tt-workspace-edit')).toBeVisible({ timeout: 15_000 });

      await page.locator('.tt-doc-select-btn', { hasText: titleA }).click();
      await expect(page.locator('.tt-workspace-split')).toBeVisible({ timeout: 15_000 });
      await expect(page.locator('.tt-preview-pane')).toContainText('分割プレビュー記憶の本文A');

      // 3. Reload on Doc A -> restores Split; Direct URL navigation to Doc B -> restores Preview; Back/Forward works
      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
      await expect(page.locator('.tt-title-input')).toHaveValue(titleA, { timeout: 15_000 });
      await expect(page.locator('.tt-workspace-split')).toBeVisible({ timeout: 15_000 });
      await expect(page.locator('.tt-preview-pane')).toContainText('分割プレビュー記憶の本文A');

      await page.goto(`${baseUrl}/documents/${idB}`, { waitUntil: 'domcontentloaded' });
      await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
      await expect(page.locator('.tt-title-input')).toHaveValue(titleB, { timeout: 15_000 });
      await expect(page.locator('.tt-workspace-preview')).toBeVisible({ timeout: 15_000 });
      await expect(page.locator('.tt-preview-pane')).toContainText('閲覧プレビュー記憶の本文B');

      await page.goBack();
      await expect(page.locator('.tt-title-input')).toHaveValue(titleA, { timeout: 15_000 });
      await expect(page.locator('.tt-workspace-split')).toBeVisible({ timeout: 15_000 });

      await page.goForward();
      await expect(page.locator('.tt-title-input')).toHaveValue(titleB, { timeout: 15_000 });
      await expect(page.locator('.tt-workspace-preview')).toBeVisible({ timeout: 15_000 });

      // 4. Server DB non-persistence check: /api/auth/preferences does not store view modes or rememberDocViewMode,
      //    and a clean second browser context (simulating another device) opens Doc A in default Edit mode
      await api.login(user.username, user.password);
      const prefsRes = await api.request('GET', '/api/auth/preferences');
      expect(prefsRes.status).toBe(200);
      const prefsBodyStr = JSON.stringify(prefsRes.json || {});
      expect(prefsBodyStr).not.toContain('rememberDocViewMode');
      expect(prefsBodyStr).not.toContain('remember_doc_view_mode');
      expect(prefsBodyStr).not.toContain('docViewModes');
      expect(prefsBodyStr).not.toContain('doc_view_modes');
      expect(prefsBodyStr).not.toContain(idA);
      expect(prefsBodyStr).not.toContain(idB);
      expect(prefsBodyStr).not.toContain(idC);

      const otherDeviceCtx = await browser.newContext({
        viewport: { width: 1280, height: 860 },
        locale: 'ja-JP',
        ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
        extraHTTPHeaders: getExtraHeaders(),
      });
      const otherPage = await otherDeviceCtx.newPage();
      const otherErrors = attachErrorCollectors(otherPage);
      try {
        const sessionCookies = await page.context().cookies([`${baseUrl}/`]);
        if (sessionCookies.length > 0) {
          await otherDeviceCtx.addCookies(sessionCookies);
        }
        await otherPage.goto(`${baseUrl}/documents/${idA}`, { waitUntil: 'domcontentloaded' });
        await otherPage.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
        await expect(otherPage.locator('.tt-title-input')).toHaveValue(titleA, { timeout: 15_000 });
        await expect(otherPage.locator('.tt-workspace-edit')).toBeVisible({ timeout: 15_000 });
        expect(otherErrors.pageErrors).toEqual([]);
        expect(otherErrors.consoleErrors).toEqual([]);
      } finally {
        await otherDeviceCtx.close();
      }

      // 5. Temporary fallbacks must NOT overwrite remembered ModeSplit:
      //    (a) visiting PlainText Doc P and returning to Doc A
      await page.locator('.tt-doc-select-btn', { hasText: titleA }).click();
      await expect(page.locator('.tt-workspace-split')).toBeVisible({ timeout: 15_000 });

      await page.locator('.tt-doc-select-btn', { hasText: titleP }).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(titleP, { timeout: 15_000 });
      await expect(page.locator('.tt-workspace-edit')).toBeVisible({ timeout: 10_000 });

      await page.locator('.tt-doc-select-btn', { hasText: titleA }).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(titleA, { timeout: 15_000 });
      await expect(page.locator('.tt-workspace-split')).toBeVisible({ timeout: 15_000 });

      //    (b) temporarily switching Doc A's draft format to PlainText and back to Markdown keeps Split active (M67 Phase 1)
      await page.locator('.tt-editor-toolbar').getByRole('button', { name: '整理' }).click();
      await page.locator('.tt-metadata-panel select').selectOption('plain_text');
      await expect(page.locator('.tt-workspace-split')).toBeVisible({ timeout: 10_000 });
      await expect(page.locator('.tt-preview-pane')).toContainText('分割プレビュー記憶の本文A');
      await page.locator('.tt-metadata-panel select').selectOption('markdown');
      await expect(page.locator('.tt-workspace-split')).toBeVisible({ timeout: 10_000 });
      await page.locator('.tt-editor-toolbar').getByRole('button', { name: '整理' }).click();

      //    (c) narrowing viewport (< 900px) falls back Split -> Edit without overwriting IDB, widening restores Split
      await page.setViewportSize({ width: 700, height: 800 });
      await expect(page.locator('.tt-workspace-edit')).toBeVisible({ timeout: 10_000 });
      const snapWhileNarrow = await readDocViewModesFromIdb(page);
      expect(snapWhileNarrow.items.find((r) => r.docId === idA)?.viewMode).toBe('split');

      await page.setViewportSize({ width: 1280, height: 860 });
      await expect(page.locator('.tt-workspace-split')).toBeVisible({ timeout: 10_000 });
      await expect(page.locator('.tt-preview-pane')).toContainText('分割プレビュー記憶の本文A');

      // 6. Device-local ON/OFF setting in advanced display settings:
      //    OFF ("常に編集") opens remembered docs in Edit without destroying stored records; ON restores them
      const bar = await openAdvancedDisplaySettings(page);
      const rememberGroup = bar.locator('.tt-display-remember-view-mode-group');
      await expect(rememberGroup).toBeVisible();
      await expect(rememberGroup.getByRole('button', { name: '記憶する' })).toHaveAttribute('aria-pressed', 'true');
      await rememberGroup.getByRole('button', { name: '常に編集' }).click();
      await expect(rememberGroup.getByRole('button', { name: '常に編集' })).toHaveAttribute('aria-pressed', 'true');
      const lsOff = await page.evaluate(() => JSON.parse(localStorage.getItem('tamatsuzura_device_layout_prefs') || '{}'));
      expect(lsOff.rememberDocViewMode).toBe(false);
      await closeDisplaySettingsBar(page);

      // Confirm toggling rememberDocViewMode OFF does not push it to server preferences
      const prefsAfterToggleRes = await api.request('GET', '/api/auth/preferences');
      expect(prefsAfterToggleRes.status).toBe(200);
      const prefsAfterToggleStr = JSON.stringify(prefsAfterToggleRes.json || {});
      expect(prefsAfterToggleStr).not.toContain('rememberDocViewMode');
      expect(prefsAfterToggleStr).not.toContain('remember_doc_view_mode');

      await page.locator('.tt-doc-select-btn', { hasText: titleB }).click();
      await expect(page.locator('.tt-title-input')).toHaveValue(titleB, { timeout: 15_000 });
      await expect(page.locator('.tt-workspace-edit')).toBeVisible({ timeout: 10_000 });

      // Manual switch while OFF does not overwrite IDB's stored 'preview' for Doc B
      await page.getByRole('tab', { name: '分割' }).click();
      await expect(page.locator('.tt-workspace-split')).toBeVisible({ timeout: 10_000 });
      const snapWhileOff = await readDocViewModesFromIdb(page);
      expect(snapWhileOff.items.find((r) => r.docId === idB)?.viewMode).toBe('preview');

      // Reload confirms rememberDocViewMode=false persists across reload and opens Doc B in Edit
      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
      await expect(page.locator('.tt-title-input')).toHaveValue(titleB, { timeout: 15_000 });
      await expect(page.locator('.tt-workspace-edit')).toBeVisible({ timeout: 15_000 });

      // Turn ON ("記憶する") again -> reopening Doc A and Doc B restores preserved Split & Preview
      const barReopen = await openAdvancedDisplaySettings(page);
      await barReopen.locator('.tt-display-remember-view-mode-group').getByRole('button', { name: '記憶する' }).click();
      await expect(
        barReopen.locator('.tt-display-remember-view-mode-group').getByRole('button', { name: '記憶する' })
      ).toHaveAttribute('aria-pressed', 'true');
      await closeDisplaySettingsBar(page);

      await page.locator('.tt-doc-select-btn', { hasText: titleA }).click();
      await expect(page.locator('.tt-workspace-split')).toBeVisible({ timeout: 15_000 });
      await page.locator('.tt-doc-select-btn', { hasText: titleB }).click();
      await expect(page.locator('.tt-workspace-preview')).toBeVisible({ timeout: 15_000 });

      // 7. Offline switching restores remembered view mode from local IndexedDB
      await page.context().setOffline(true);
      await expect(page.locator('.tt-badge-offline')).toBeVisible({ timeout: 10_000 });
      try {
        await page.locator('.tt-doc-select-btn', { hasText: titleA }).click();
        await expect(page.locator('.tt-title-input')).toHaveValue(titleA, { timeout: 15_000 });
        await expect(page.locator('.tt-workspace-split')).toBeVisible({ timeout: 15_000 });
        await page.locator('.tt-doc-select-btn', { hasText: titleB }).click();
        await expect(page.locator('.tt-title-input')).toHaveValue(titleB, { timeout: 15_000 });
        await expect(page.locator('.tt-workspace-preview')).toBeVisible({ timeout: 15_000 });
      } finally {
        await page.context().setOffline(false);
        await expect(page.locator('.tt-badge-offline')).toBeHidden({ timeout: 10_000 });
      }

      // 8. Mobile 360x640 touch viewport: remembers Edit/Preview across reload, safely falls back Split without clobbering,
      //    and advanced display setting has zero horizontal overflow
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
        await mPage.goto(`${baseUrl}/documents/${idB}`, { waitUntil: 'domcontentloaded' });
        await mPage.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
        await expect(mPage.locator('.tt-title-input')).toHaveValue(titleB, { timeout: 15_000 });
        await mPage.getByRole('tab', { name: 'プレビュー' }).click();
        await expect(mPage.locator('.tt-workspace-preview')).toBeVisible({ timeout: 10_000 });
        await expect
          .poll(async () => (await readDocViewModesFromIdb(mPage)).items.find((r) => r.docId === idB)?.viewMode, {
            timeout: 10_000,
          })
          .toBe('preview');

        await mPage.reload({ waitUntil: 'domcontentloaded' });
        await mPage.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
        await expect(mPage.locator('.tt-title-input')).toHaveValue(titleB, { timeout: 15_000 });
        await expect(mPage.locator('.tt-workspace-preview')).toBeVisible({ timeout: 15_000 });

        // Explicitly switch back to Edit on mobile, await IDB commit, and verify Edit persists across reload
        await mPage.getByRole('tab', { name: '編集' }).click();
        await expect(mPage.locator('.tt-workspace-edit')).toBeVisible({ timeout: 10_000 });
        await expect
          .poll(async () => (await readDocViewModesFromIdb(mPage)).items.find((r) => r.docId === idB)?.viewMode, {
            timeout: 10_000,
          })
          .toBe('edit');

        await mPage.reload({ waitUntil: 'domcontentloaded' });
        await mPage.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
        await expect(mPage.locator('.tt-title-input')).toHaveValue(titleB, { timeout: 15_000 });
        await expect(mPage.locator('.tt-workspace-edit')).toBeVisible({ timeout: 15_000 });

        // Seed Doc A as 'split' in mobile IDB and verify narrow mobile falls back safely to Edit without overwriting IDB
        const seededSplit = await mPage.evaluate(
          ({ docId }) =>
            new Promise((resolve, reject) => {
              const req = indexedDB.open('tamatsuzura');
              req.onerror = () => reject(req.error);
              req.onsuccess = () => {
                const db = req.result;
                let wrote = false;
                const tx = db.transaction(['doc_view_modes', 'auth_profile'], 'readwrite');
                const authReq = tx.objectStore('auth_profile').get('current');
                authReq.onsuccess = () => {
                  const ownerId = authReq.result && authReq.result.user && authReq.result.user.id;
                  if (ownerId) {
                    wrote = true;
                    tx.objectStore('doc_view_modes').put({
                      ownerId,
                      docId,
                      viewMode: 'split',
                      updatedAt: new Date().toISOString(),
                    });
                  }
                };
                tx.oncomplete = () => {
                  db.close();
                  resolve(wrote);
                };
                tx.onerror = () => {
                  db.close();
                  reject(tx.error);
                };
              };
            }),
          { docId: idA }
        );
        expect(seededSplit).toBe(true);
        await mPage.goto(`${baseUrl}/documents/${idA}`, { waitUntil: 'domcontentloaded' });
        await mPage.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
        await expect(mPage.locator('.tt-title-input')).toHaveValue(titleA, { timeout: 15_000 });
        await expect(mPage.locator('.tt-workspace-edit')).toBeVisible({ timeout: 15_000 });
        const mSnapAfterSplitFallback = await readDocViewModesFromIdb(mPage);
        expect(mSnapAfterSplitFallback.items.find((r) => r.docId === idA)?.viewMode).toBe('split');

        // Verify zero horizontal overflow when advanced display settings bar is open on 360px
        const mBar = await openAdvancedDisplaySettings(mPage);
        await expect(mBar.locator('.tt-display-remember-view-mode-group')).toBeVisible();
        const overflow = await mPage.evaluate(() => ({
          scrollWidth: document.documentElement.scrollWidth,
          clientWidth: document.documentElement.clientWidth,
        }));
        expect(overflow.scrollWidth).toBeLessThanOrEqual(overflow.clientWidth);

        expect(mobileErrors.pageErrors).toEqual([]);
        expect(mobileErrors.consoleErrors).toEqual([]);
      } finally {
        await mobileCtx.close();
      }

      // 9. Logout clears doc_view_modes in IndexedDB while preserving device-local rememberDocViewMode in localStorage
      const barBeforeLogout = await openAdvancedDisplaySettings(page);
      await barBeforeLogout.locator('.tt-display-remember-view-mode-group').getByRole('button', { name: '常に編集' }).click();
      await closeDisplaySettingsBar(page);

      await page.locator('.tt-header').getByRole('button', { name: 'ログアウト' }).click();
      await page.locator('.tt-auth-card:not(.tt-auth-checking)').waitFor({ state: 'visible', timeout: 20_000 });

      await expect
        .poll(async () => (await readDocViewModesFromIdb(page)).items.length, { timeout: 10_000 })
        .toBe(0);
      const lsAfterLogout = await page.evaluate(() => JSON.parse(localStorage.getItem('tamatsuzura_device_layout_prefs') || '{}'));
      expect(lsAfterLogout.rememberDocViewMode).toBe(false);
    } finally {
      if (createdIds.length > 0) {
        try {
          await api.login(user.username, user.password);
          for (const docId of createdIds) {
            await api.softDeleteDocument(docId).catch(() => {});
            await api.permanentDeleteDocument(docId).catch(() => {});
          }
        } catch {
          // ignore cleanup errors if server is unavailable
        }
      }
    }

    expect(pageErrors).toEqual([]);
    expect(consoleErrors).toEqual([]);
  });
});
