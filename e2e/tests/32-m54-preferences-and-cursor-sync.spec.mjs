import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getExtraHeaders,
  loginOrRegisterShared,
  loginViaUi,
  openApp,
} from '../helpers/live.mjs';

const ALL_USER_STORES = [
  'drafts',
  'cached_docs',
  'cached_doc_bodies',
  'pending_saves',
  'sync_conflicts',
  'doc_cursor_positions',
  'doc_view_modes',
  'user_ext_prefs',
  'cached_templates',
  'user_local_state',
  'auth_profile',
];

function buildLongBody(tag, lineCount = 60) {
  const lines = [];
  for (let i = 1; i <= lineCount; i += 1) {
    lines.push(`${tag} 行${String(i).padStart(2, '0')}: マルチ端末同期とカーソル位置復元の検証テキスト。`);
  }
  return lines.join('\n');
}

async function openDisplaySettingsOnViewport(page) {
  const bar = page.locator('.tt-display-settings-bar');
  if (await bar.isVisible().catch(() => false)) {
    return bar;
  }
  const menuBtn = page.locator('.tt-header').getByRole('button', { name: 'メニュー' });
  if (await menuBtn.isVisible().catch(() => false)) {
    await menuBtn.click();
  }
  await page.locator('.tt-header').getByRole('button', { name: '表示' }).click();
  await bar.waitFor({ state: 'visible', timeout: 10_000 });
  return bar;
}

async function closeDisplaySettingsOnViewport(page) {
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

async function ensureAdvancedDisplayOpen(page) {
  const bar = await openDisplaySettingsOnViewport(page);
  const adv = bar.locator('.tt-display-advanced-section');
  if (!(await adv.isVisible().catch(() => false))) {
    await bar.locator('.tt-display-advanced-toggle-btn').click();
    await adv.waitFor({ state: 'visible', timeout: 10_000 });
  }
  return adv;
}

async function clickHeaderAction(page, label) {
  const menuBtn = page.locator('.tt-header').getByRole('button', { name: 'メニュー' });
  if (await menuBtn.isVisible().catch(() => false)) {
    await menuBtn.click();
    const panel = page.locator('.tt-header .tt-overflow-panel.tt-overflow-open');
    await expect(panel).toBeVisible({ timeout: 10_000 });
    await panel.getByRole('button', { name: label }).click();
    return;
  }
  await page.locator('.tt-header').getByRole('button', { name: label }).click();
}

async function openAccountSettingsModal(page) {
  const pill = page.locator('.tt-user-pill-btn').first();
  if (!(await pill.isVisible().catch(() => false))) {
    const menuBtn = page.locator('.tt-header').getByRole('button', { name: 'メニュー' });
    if (await menuBtn.isVisible().catch(() => false)) {
      await menuBtn.click();
    }
  }
  await pill.waitFor({ state: 'visible', timeout: 10_000 });
  await pill.click();
  const modal = page.locator('.tt-account-modal');
  await expect(modal).toBeVisible({ timeout: 10_000 });
  return modal;
}

async function clickToolbarMenuAction(page, label) {
  await page.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' }).click();
  const panel = page.locator('.tt-editor-toolbar .tt-overflow-panel.tt-overflow-open');
  await expect(panel).toBeVisible({ timeout: 10_000 });
  await panel.getByRole('button', { name: label }).click();
}

async function moveCursorToLineCol(page, lineNumber, colOffset = 0) {
  return page.evaluate(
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
      return { offset: pos, line: ln, col: pos - line.from + 1 };
    },
    { ln: lineNumber, col: colOffset }
  );
}

async function getEditorCursorLine(page) {
  return page.evaluate(() => {
    const editor = globalThis.__tamatsuzura?.editor;
    if (!editor || !editor.view) return null;
    const head = editor.view.state.selection.main.head;
    return editor.view.state.doc.lineAt(head).number;
  });
}

async function dumpOwnerIndexedDbCounts(page, ownerId) {
  return page.evaluate(
    ({ storeNames, targetOwner }) =>
      new Promise((resolve, reject) => {
        const req = indexedDB.open('tamatsuzura');
        req.onerror = () => reject(req.error);
        req.onsuccess = () => {
          const db = req.result;
          const existing = storeNames.filter((s) => db.objectStoreNames.contains(s));
          if (existing.length === 0) {
            db.close();
            resolve({});
            return;
          }
          const counts = {};
          const tx = db.transaction(existing, 'readonly');
          for (const name of existing) {
            const getAllReq = tx.objectStore(name).getAll();
            getAllReq.onsuccess = () => {
              const rows = Array.isArray(getAllReq.result) ? getAllReq.result : [];
              counts[name] = rows.filter((r) =>
                name === 'auth_profile' ? r?.user?.id === targetOwner : r?.ownerId === targetOwner
              ).length;
            };
          }
          tx.oncomplete = () => {
            db.close();
            resolve(counts);
          };
          tx.onerror = () => {
            db.close();
            reject(tx.error);
          };
        };
      }),
    { storeNames: ALL_USER_STORES, targetOwner: ownerId }
  );
}

async function measureOverflowX(page, selector) {
  return page.evaluate((sel) => {
    const el = document.querySelector(sel);
    if (!el) return { found: false, cardOverflowX: 999, docOverflowX: 999 };
    const cardOverflowX = el.scrollWidth - el.clientWidth;
    const docOverflowX = document.documentElement.scrollWidth - document.documentElement.clientWidth;
    return { found: true, cardOverflowX, docOverflowX };
  }, selector);
}

test.describe('MT-68: Multi-Device Preferences, Shortcuts, Macros & Cursor Sync, JSON Transfer & Logout Scrub (M54)', () => {
  test('verifies guest display persistence, 2-context cross-device sync (common display/extensions/shortcuts/macros/cursor) without polluting device-local mobile layout, display-sync opt-out, macro/shortcut JSON export/import round-trip, 360px/320px/44px layout checks, and M33 logout scrubbing', async ({
    browser,
  }) => {
    test.setTimeout(210_000);
    const api = new LiveApiClient();
    const runTag = `m54e2e-${Date.now().toString(36)}`;
    const docSyncTitle = `M54同期文書_${runTag}`;
    const docOtherTitle = `M54補助文書_${runTag}`;
    const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'tamatsuzura-m54-'));
    const createdDocIds = [];
    let auth = null;
    let origPrefs = null;
    let userId = null;

    const desktopCtx = await browser.newContext({
      viewport: { width: 1280, height: 860 },
      locale: 'ja-JP',
      acceptDownloads: true,
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      extraHTTPHeaders: getExtraHeaders(),
    });
    const mobileCtx = await browser.newContext({
      viewport: { width: 360, height: 640 },
      hasTouch: true,
      isMobile: true,
      locale: 'ja-JP',
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      extraHTTPHeaders: getExtraHeaders(),
    });

    try {
      const pageA = await desktopCtx.newPage();
      const errorsA = attachErrorCollectors(pageA);
      const pageB = await mobileCtx.newPage();
      const errorsB = attachErrorCollectors(pageB);

      // ------------------------------------------------------------------
      // 1. Unauthenticated guest display settings & FOUC preservation
      // ------------------------------------------------------------------
      await openApp(pageA);
      await expect(pageA.locator('.tt-auth-card')).toBeVisible({ timeout: 20_000 });
      const unauthAdv = await ensureAdvancedDisplayOpen(pageA);
      await expect(unauthAdv.locator('.tt-display-sync-group')).toHaveCount(0);
      await expect(unauthAdv.locator('.tt-display-sync-status-group')).toHaveCount(0);

      // Set guest baseline: theme=light, layoutDensity=compact -> reload and verify FOUC preservation
      const barA = pageA.locator('.tt-display-settings-bar');
      await barA.getByLabel('テーマ', { exact: true }).getByRole('button', { name: 'ライト', exact: true }).click();
      await barA.getByLabel('レイアウト', { exact: true }).getByRole('button', { name: 'コンパクト', exact: true }).click();
      await pageA.waitForTimeout(150);
      await pageA.reload({ waitUntil: 'domcontentloaded' });
      await expect(pageA.locator('.tt-auth-card')).toBeVisible({ timeout: 20_000 });
      await expect
        .poll(async () =>
          pageA.evaluate(() => ({
            theme: document.documentElement.dataset.theme,
            density: document.documentElement.dataset.layoutDensity,
            guestRaw: localStorage.getItem('tamatsuzura_guest_synced_display_prefs'),
          }))
        )
        .toMatchObject({ theme: 'light', density: 'compact' });

      // ------------------------------------------------------------------
      // 2. Authenticate Desktop A & capture original preferences for cleanup
      // ------------------------------------------------------------------
      auth = await loginOrRegisterShared(pageA, api, 'm54');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      const apiSession = await api.login(auth.creds.username, auth.creds.password);
      userId = apiSession.user.id;

      origPrefs = await api.captureUserPreferencesForRestore();
      expect(origPrefs).toBeTruthy();

      // Seed two documents via API
      const docSync = await api.createDocument({
        title: docSyncTitle,
        body: buildLongBody(runTag, 60),
        format: 'markdown',
        folder: null,
        tags: [runTag],
      });
      createdDocIds.push(docSync.id);
      const docOther = await api.createDocument({
        title: docOtherTitle,
        body: '補助文書の本文です。',
        format: 'plain_text',
        folder: null,
        tags: [runTag],
      });
      createdDocIds.push(docOther.id);

      // Reload list and open docSync on Desktop A
      await pageA.locator('.tt-header').getByRole('button', { name: '再読込' }).click();
      const docSyncItemA = pageA.locator('.tt-doc-item').filter({ hasText: docSyncTitle }).first();
      await expect(docSyncItemA).toBeVisible({ timeout: 15_000 });
      await docSyncItemA.click();
      await pageA.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });

      // ------------------------------------------------------------------
      // 3. Configure synced preferences, device-local density, extension, shortcut, macro & cursor on Desktop A
      // ------------------------------------------------------------------
      const advA = await ensureAdvancedDisplayOpen(pageA);
      // Common display settings (synced)
      await barA.getByLabel('テーマ', { exact: true }).getByRole('button', { name: 'ダーク', exact: true }).click();
      await barA.getByLabel('文字サイズ', { exact: true }).getByRole('button', { name: '大', exact: true }).click();
      await barA.getByLabel('不可視文字', { exact: true }).getByRole('button', { name: '表示', exact: true }).click();
      await advA.getByLabel('書体', { exact: true }).getByRole('button', { name: '明朝', exact: true }).click();
      await advA.getByLabel('行間', { exact: true }).getByRole('button', { name: '広め', exact: true }).click();
      await advA.getByLabel('本文幅', { exact: true }).getByRole('button', { name: '読書幅', exact: true }).click();
      // Device-local setting on Desktop A: layoutDensity = standard
      await barA.getByLabel('レイアウト', { exact: true }).getByRole('button', { name: '標準', exact: true }).click();
      await expect(advA.locator('.tt-prefs-sync-badge.is-synced')).toBeVisible({ timeout: 15_000 });
      await closeDisplaySettingsOnViewport(pageA);

      // Enable 'テキスト変換' extension on Desktop A
      await clickHeaderAction(pageA, '拡張機能');
      const extPanelA = pageA.locator('.tt-ext-panel');
      await expect(extPanelA).toBeVisible({ timeout: 10_000 });
      const transformCheckboxA = extPanelA
        .locator('.tt-ext-card', { has: pageA.locator('.tt-ext-card-name', { hasText: 'テキスト変換' }) })
        .locator('.tt-ext-card-head input[type="checkbox"]');
      if (!(await transformCheckboxA.isChecked())) {
        await transformCheckboxA.check();
      }
      await expect(transformCheckboxA).toBeChecked();
      await extPanelA.getByRole('button', { name: '閉じる' }).click();

      // Customize builtin:bold -> Ctrl+Shift+B on Desktop A
      await clickHeaderAction(pageA, 'ショートカット');
      const scModalA = pageA.locator('.tt-shortcuts-modal');
      await expect(scModalA).toBeVisible({ timeout: 10_000 });
      await scModalA.locator('.tt-shortcuts-edit-toggle').click();
      const boldRowA = scModalA.locator('[data-shortcut-target="builtin:bold"]');
      await boldRowA.locator('.tt-shortcuts-btn-change').click();
      await pageA.keyboard.press('Control+Shift+KeyB');
      await expect(boldRowA).toContainText('Ctrl+Shift+B');
      await scModalA.locator('[data-modal-close="true"]').click();
      await expect(scModalA).toBeHidden();

      // Record a macro and save as named slot 'M54同期マクロ' on Desktop A
      await pageA.locator('.cm-content').click();
      await pageA.keyboard.press('Control+Alt+Shift+KeyR');
      await expect(pageA.locator('.tt-macro-rec-indicator')).toBeVisible({ timeout: 10_000 });
      await pageA.keyboard.type('★');
      await expect(pageA.locator('.tt-macro-rec-count')).not.toHaveText('0 操作', { timeout: 10_000 });
      await pageA.keyboard.press('Control+Alt+Shift+KeyR');
      await expect(pageA.locator('.tt-macro-rec-indicator')).toHaveCount(0);

      await pageA.keyboard.press('Control+Alt+Shift+KeyM');
      const macroModalA = pageA.locator('.tt-macro-manager-modal');
      await expect(macroModalA).toBeVisible({ timeout: 10_000 });
      await pageA.locator('#tt-macro-new-slot-input').fill('M54同期マクロ');
      await macroModalA.getByRole('button', { name: '別名保存' }).click();
      await expect(macroModalA.locator('.tt-macro-slot-card')).toContainText(['M54同期マクロ']);
      await macroModalA.locator('[data-modal-close="true"]').click();
      await expect(macroModalA).toBeHidden();

      // Undo macro's single typed character so docSync stays clean before switching
      await pageA.locator('.cm-content').click();
      await pageA.keyboard.press('Control+KeyZ');
      await pageA.waitForTimeout(250);

      // Move cursor to line 35 on docSync, then switch to docOther to flush cursor to server
      await moveCursorToLineCol(pageA, 35, 4);
      await pageA.waitForTimeout(350);
      await pageA.locator('.tt-doc-item').filter({ hasText: docOtherTitle }).first().click();
      await expect(pageA.locator('.tt-title-input')).toHaveValue(docOtherTitle, { timeout: 15_000 });

      // Ensure both preferences & cursor positions are synced on server
      const advACheck = await ensureAdvancedDisplayOpen(pageA);
      await expect(advACheck.locator('.tt-prefs-sync-badge.is-synced')).toBeVisible({ timeout: 15_000 });
      await closeDisplaySettingsOnViewport(pageA);
      await expect
        .poll(async () => {
          const curRes = await api.request('GET', '/api/auth/preferences/cursors');
          if (curRes.status !== 200) return false;
          const found = (curRes.json?.cursors || []).find((c) => c.document_id === docSync.id);
          return Boolean(found && found.cursor_offset > 100);
        }, { timeout: 15_000 })
        .toBe(true);

      // ------------------------------------------------------------------
      // 4. Mobile B (360x640 touch, isolated browser context):
      //    Set mobile device-local layout BEFORE login, log in, verify sync + non-pollution
      // ------------------------------------------------------------------
      await openApp(pageB);
      await expect(pageB.locator('.tt-auth-card')).toBeVisible({ timeout: 20_000 });
      const barB = await openDisplaySettingsOnViewport(pageB);
      await barB.getByLabel('レイアウト', { exact: true }).getByRole('button', { name: 'コンパクト', exact: true }).click();
      await barB.getByLabel('操作バー', { exact: true }).getByRole('button', { name: '下部（右手）' }).click();
      await pageB.waitForTimeout(150);
      await closeDisplaySettingsOnViewport(pageB);

      await loginViaUi(pageB, auth.creds.username, auth.creds.password);

      // Wait until synced common display settings arrive on Mobile B
      await expect
        .poll(
          async () =>
            pageB.evaluate(() => ({
              theme: document.documentElement.dataset.theme,
              fontSize: document.documentElement.dataset.fontSize,
              fontFamily: document.documentElement.dataset.fontFamily,
              lineHeight: document.documentElement.dataset.lineHeight,
              contentWidth: document.documentElement.dataset.contentWidth,
              density: document.documentElement.dataset.layoutDensity,
              toolbarPos: JSON.parse(localStorage.getItem('tamatsuzura_device_layout_prefs') || '{}').mobileToolbarPosition,
            })),
          { timeout: 20_000 }
        )
        .toEqual({
          theme: 'dark',
          fontSize: 'large',
          fontFamily: 'serif',
          lineHeight: 'relaxed',
          contentWidth: 'readable',
          density: 'compact',
          toolbarPos: 'bottom-right',
        });

      // Verify extension synced on Mobile B
      await clickHeaderAction(pageB, '拡張機能');
      const extPanelB = pageB.locator('.tt-ext-panel');
      await expect(extPanelB).toBeVisible({ timeout: 10_000 });
      await expect(
        extPanelB
          .locator('.tt-ext-card', { has: pageB.locator('.tt-ext-card-name', { hasText: 'テキスト変換' }) })
          .locator('.tt-ext-card-head input[type="checkbox"]')
      ).toBeChecked({ timeout: 10_000 });
      await extPanelB.getByRole('button', { name: '閉じる' }).click();

      // Verify custom shortcut synced on Mobile B AND JSON transfer bar visible on narrow touch + 360px/320px zero overflow
      await clickHeaderAction(pageB, 'ショートカット');
      const scModalB = pageB.locator('.tt-shortcuts-modal');
      await expect(scModalB).toBeVisible({ timeout: 10_000 });
      await expect(scModalB.locator('[data-shortcut-target="builtin:bold"]')).toContainText('Ctrl+Shift+B');
      await expect(scModalB.locator('.tt-shortcuts-export-btn')).toBeVisible();
      await expect(scModalB.locator('.tt-shortcuts-import-btn')).toBeVisible();
      await expect(scModalB.locator('.tt-shortcuts-edit-toggle')).toHaveCount(0);
      expect((await measureOverflowX(pageB, '.tt-shortcuts-modal')).cardOverflowX).toBeLessThanOrEqual(2);
      await pageB.setViewportSize({ width: 320, height: 568 });
      await pageB.waitForTimeout(150);
      expect((await measureOverflowX(pageB, '.tt-shortcuts-modal')).cardOverflowX).toBeLessThanOrEqual(2);
      await pageB.setViewportSize({ width: 360, height: 640 });
      await pageB.waitForTimeout(150);
      await scModalB.locator('[data-modal-close="true"]').click();

      // Verify Account Settings sync section at 360px & 320px
      const accModalB = await openAccountSettingsModal(pageB);
      await expect(accModalB.locator('.tt-account-sync-section')).toBeVisible();
      await expect(accModalB.locator('.tt-prefs-sync-badge.is-synced')).toBeVisible({ timeout: 10_000 });
      expect((await measureOverflowX(pageB, '.tt-account-modal')).cardOverflowX).toBeLessThanOrEqual(2);
      await pageB.setViewportSize({ width: 320, height: 568 });
      await pageB.waitForTimeout(150);
      expect((await measureOverflowX(pageB, '.tt-account-modal')).cardOverflowX).toBeLessThanOrEqual(2);
      await pageB.setViewportSize({ width: 360, height: 640 });
      await pageB.waitForTimeout(150);
      await accModalB.locator('[data-modal-close="true"]').click();

      // Open docSync on Mobile B -> verify per-document cursor restored to line 35 AND macro synced
      const docSyncItemB = pageB.locator('.tt-doc-item').filter({ hasText: docSyncTitle }).first();
      await expect(docSyncItemB).toBeVisible({ timeout: 15_000 });
      await docSyncItemB.click();
      await pageB.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });
      await expect
        .poll(async () => getEditorCursorLine(pageB), { timeout: 15_000 })
        .toBe(35);

      await clickToolbarMenuAction(pageB, 'マクロ管理');
      const macroModalB = pageB.locator('.tt-macro-manager-modal');
      await expect(macroModalB).toBeVisible({ timeout: 10_000 });
      await expect(macroModalB.locator('.tt-macro-slot-card')).toContainText(['M54同期マクロ']);
      await expect(macroModalB.locator('.tt-macro-export-btn')).toBeVisible();
      await expect(macroModalB.locator('.tt-macro-import-btn')).toBeVisible();
      expect((await measureOverflowX(pageB, '.tt-macro-manager-modal')).cardOverflowX).toBeLessThanOrEqual(2);
      await pageB.setViewportSize({ width: 320, height: 568 });
      await pageB.waitForTimeout(150);
      expect((await measureOverflowX(pageB, '.tt-macro-manager-modal')).cardOverflowX).toBeLessThanOrEqual(2);
      await pageB.setViewportSize({ width: 360, height: 640 });
      await pageB.waitForTimeout(150);
      await macroModalB.locator('[data-modal-close="true"]').click();

      // Standard density preserves >= 44px touch targets on coarse pointer
      const barBStd = await openDisplaySettingsOnViewport(pageB);
      await barBStd.getByLabel('レイアウト', { exact: true }).getByRole('button', { name: '標準', exact: true }).click();
      await pageB.waitForTimeout(150);
      await closeDisplaySettingsOnViewport(pageB);
      await openAccountSettingsModal(pageB);
      const stdSyncBtnHeight = await accModalB
        .locator('.tt-prefs-sync-now-btn')
        .evaluate((el) => el.getBoundingClientRect().height);
      expect(stdSyncBtnHeight).toBeGreaterThanOrEqual(44);
      await accModalB.locator('[data-modal-close="true"]').click();
      // Restore compact on Mobile B
      const barBRestore = await openDisplaySettingsOnViewport(pageB);
      await barBRestore.getByLabel('レイアウト', { exact: true }).getByRole('button', { name: 'コンパクト', exact: true }).click();
      await pageB.waitForTimeout(150);
      await closeDisplaySettingsOnViewport(pageB);

      // ------------------------------------------------------------------
      // 5. Display Sync Opt-Out ('この端末のみ') on Mobile B
      // ------------------------------------------------------------------
      const advB = await ensureAdvancedDisplayOpen(pageB);
      await advB.locator('.tt-sync-display-off').click();
      await pageB.waitForTimeout(150);
      const sheetCloseB = pageB.locator('.tt-display-advanced-sheet-close');
      if (await sheetCloseB.isVisible().catch(() => false)) {
        await sheetCloseB.click();
        await expect(sheetCloseB).toBeHidden({ timeout: 5_000 });
      }
      await barB.getByLabel('テーマ', { exact: true }).getByRole('button', { name: 'ライト', exact: true }).click();
      await pageB.waitForTimeout(300);
      await expect
        .poll(async () => pageB.evaluate(() => document.documentElement.dataset.theme))
        .toBe('light');
      await closeDisplaySettingsOnViewport(pageB);

      await openAccountSettingsModal(pageB);
      await expect(accModalB.locator('.tt-prefs-sync-local-note')).toBeVisible({ timeout: 10_000 });
      await accModalB.locator('[data-modal-close="true"]').click();

      // Desktop A manual sync must complete GET /api/auth/preferences and STILL remain dark
      // (Mobile B local-only theme must not have overwritten the server)
      const advASync = await ensureAdvancedDisplayOpen(pageA);
      const [manualSyncResp] = await Promise.all([
        pageA.waitForResponse(
          (res) =>
            res.request().method() === 'GET' &&
            res.url().includes('/api/auth/preferences') &&
            !res.url().includes('/cursors') &&
            res.status() === 200
        ),
        advASync.locator('.tt-prefs-sync-now-btn').click(),
      ]);
      const manualSyncJson = await manualSyncResp.json();
      expect(manualSyncJson.preferences?.display?.theme).toBe('dark');
      await expect(advASync.locator('.tt-prefs-sync-badge.is-synced')).toBeVisible({ timeout: 15_000 });
      await closeDisplaySettingsOnViewport(pageA);
      await expect
        .poll(async () => pageA.evaluate(() => document.documentElement.dataset.theme))
        .toBe('dark');

      // ------------------------------------------------------------------
      // 6. Macro & Shortcut JSON Export / Import Round-Trip on Desktop A
      // ------------------------------------------------------------------
      await pageA.keyboard.press('Control+Alt+Shift+KeyM');
      await expect(macroModalA).toBeVisible({ timeout: 10_000 });
      const [macroDownload] = await Promise.all([
        pageA.waitForEvent('download'),
        macroModalA.locator('.tt-macro-export-btn').click(),
      ]);
      expect(macroDownload.suggestedFilename()).toMatch(/^tamatsuzura-macros-\d{8}-\d{6}\.json$/);
      const macroJsonPath = path.join(tmpDir, 'exported-macros.json');
      await macroDownload.saveAs(macroJsonPath);
      const exportedMacrosObj = JSON.parse(fs.readFileSync(macroJsonPath, 'utf8'));
      expect(exportedMacrosObj.kind).toBe('tamatsuzura-macros');
      expect(exportedMacrosObj.version).toBe(1);
      expect(exportedMacrosObj.macros.slots.some((s) => s.name === 'M54同期マクロ')).toBe(true);

      // Invalid JSON rejection in Macro Manager
      const invalidJsonPath = path.join(tmpDir, 'invalid.json');
      fs.writeFileSync(invalidJsonPath, '{not valid json', 'utf8');
      const [badMacroChooser] = await Promise.all([
        pageA.waitForEvent('filechooser'),
        macroModalA.locator('.tt-macro-import-btn').click(),
      ]);
      await badMacroChooser.setFiles(invalidJsonPath);
      await expect(macroModalA.locator('.tt-macro-error')).toBeVisible({ timeout: 10_000 });

      // Delete named macro via M69 2-step delete confirmation then restore via JSON import
      const namedMacroCardA = macroModalA.locator('.tt-macro-slot-card').filter({ hasText: 'M54同期マクロ' });
      await namedMacroCardA.locator('.tt-macro-delete-btn').click();
      await expect(namedMacroCardA.locator('.tt-macro-delete-confirm')).toBeVisible();
      await namedMacroCardA.locator('.tt-macro-delete-confirm-btn').click();
      await expect(macroModalA.locator('.tt-macro-slot-card').filter({ hasText: 'M54同期マクロ' })).toHaveCount(0);

      const [goodMacroChooser] = await Promise.all([
        pageA.waitForEvent('filechooser'),
        macroModalA.locator('.tt-macro-import-btn').click(),
      ]);
      await goodMacroChooser.setFiles(macroJsonPath);
      await expect(macroModalA.locator('.tt-macro-slot-card').filter({ hasText: 'M54同期マクロ' })).toHaveCount(1, {
        timeout: 10_000,
      });
      await macroModalA.locator('[data-modal-close="true"]').click();

      // Shortcut JSON export, wrong-kind rejection (importing macro JSON), reset-all, and restore via import
      await clickHeaderAction(pageA, 'ショートカット');
      await expect(scModalA).toBeVisible({ timeout: 10_000 });
      const [scDownload] = await Promise.all([
        pageA.waitForEvent('download'),
        scModalA.locator('.tt-shortcuts-export-btn').click(),
      ]);
      expect(scDownload.suggestedFilename()).toMatch(/^tamatsuzura-shortcuts-\d{8}-\d{6}\.json$/);
      const scJsonPath = path.join(tmpDir, 'exported-shortcuts.json');
      await scDownload.saveAs(scJsonPath);
      const exportedScObj = JSON.parse(fs.readFileSync(scJsonPath, 'utf8'));
      expect(exportedScObj.kind).toBe('tamatsuzura-shortcuts');
      expect(exportedScObj.version).toBe(1);
      expect(exportedScObj.shortcuts['builtin:bold']).toBe('Mod+Shift+B');

      // Wrong-kind rejection: importing macro JSON into Shortcuts modal
      const [wrongScChooser] = await Promise.all([
        pageA.waitForEvent('filechooser'),
        scModalA.locator('.tt-shortcuts-import-btn').click(),
      ]);
      await wrongScChooser.setFiles(macroJsonPath);
      await expect(scModalA.locator('.tt-prefs-transfer-error')).toBeVisible({ timeout: 10_000 });

      // Reset all -> confirm inline prompt -> verify Ctrl+B -> import exported shortcuts JSON -> verify Ctrl+Shift+B restored
      await scModalA.locator('.tt-shortcuts-reset-all').click();
      await expect(scModalA.locator('.tt-shortcuts-reset-all-confirm')).toBeVisible();
      await scModalA.locator('.tt-shortcuts-reset-all-confirm-btn').click();
      await expect(scModalA.locator('[data-shortcut-target="builtin:bold"]')).toContainText('Ctrl+B');
      const [goodScChooser] = await Promise.all([
        pageA.waitForEvent('filechooser'),
        scModalA.locator('.tt-shortcuts-import-btn').click(),
      ]);
      await goodScChooser.setFiles(scJsonPath);
      await expect(scModalA.locator('[data-shortcut-target="builtin:bold"]')).toContainText('Ctrl+Shift+B', {
        timeout: 10_000,
      });
      await expect(scModalA.locator('.tt-prefs-transfer-error')).toHaveCount(0);
      await scModalA.locator('[data-modal-close="true"]').click();

      // ------------------------------------------------------------------
      // 7. M33 Logout Scrubbing: synced display fields restored to guest baseline ('light') & IndexedDB cleared
      // ------------------------------------------------------------------
      await clickHeaderAction(pageA, 'ログアウト');
      await expect(pageA.locator('.tt-auth-card')).toBeVisible({ timeout: 15_000 });
      await expect
        .poll(async () =>
          pageA.evaluate(() => {
            const synced = JSON.parse(localStorage.getItem('tamatsuzura_synced_display_prefs') || '{}');
            const device = JSON.parse(localStorage.getItem('tamatsuzura_device_layout_prefs') || '{}');
            return {
              domTheme: document.documentElement.dataset.theme,
              storedTheme: synced.theme,
              storedDensity: device.layoutDensity,
            };
          })
        )
        .toEqual({
          domTheme: 'light',
          storedTheme: 'light',
          storedDensity: 'standard',
        });

      const remainingIdb = await dumpOwnerIndexedDbCounts(pageA, userId);
      for (const storeName of ALL_USER_STORES) {
        expect(remainingIdb[storeName] || 0, `IndexedDB store ${storeName} must be empty for logged-out user`).toBe(0);
      }

      expect(errorsA.pageErrors, `Desktop A pageErrors: ${errorsA.pageErrors.join('\n')}`).toEqual([]);
      expect(errorsA.consoleErrors, `Desktop A consoleErrors: ${errorsA.consoleErrors.join('\n')}`).toEqual([]);
      expect(errorsB.pageErrors, `Mobile B pageErrors: ${errorsB.pageErrors.join('\n')}`).toEqual([]);
      expect(errorsB.consoleErrors, `Mobile B consoleErrors: ${errorsB.consoleErrors.join('\n')}`).toEqual([]);
    } finally {
      await desktopCtx.close().catch(() => {});
      await mobileCtx.close().catch(() => {});
      fs.rmSync(tmpDir, { recursive: true, force: true });
      if (auth?.creds) {
        try {
          await api.login(auth.creds.username, auth.creds.password);
          if (origPrefs) {
            await api.restoreUserPreferences(origPrefs).catch(() => {});
          }
          for (const id of createdDocIds) {
            await api.softDeleteDocument(id).catch(() => {});
            await api.permanentDeleteDocument(id).catch(() => {});
          }
        } catch {
          // best-effort cleanup
        }
      }
    }
  });
});
