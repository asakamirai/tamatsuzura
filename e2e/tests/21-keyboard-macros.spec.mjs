import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  createNewDocumentViaUi,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
} from '../helpers/live.mjs';

async function getEditorTextAndSelection(page) {
  return await page.evaluate(() => {
    const editor = globalThis.__tamatsuzura?.editor;
    if (!editor || !editor.view) {
      return null;
    }
    const st = editor.view.state;
    const sel = st.selection.main;
    return {
      text: st.doc.toString(),
      anchor: sel.anchor,
      head: sel.head,
    };
  });
}

async function setEditorTextAndSelection(page, text, anchor, head = anchor) {
  await page.evaluate(
    ({ bodyText, selAnchor, selHead }) => {
      const editor = globalThis.__tamatsuzura?.editor;
      if (!editor || !editor.view) {
        throw new Error('CodeMirror view is not mounted');
      }
      const view = editor.view;
      view.focus();
      view.dispatch({
        changes: { from: 0, to: view.state.doc.length, insert: bodyText },
        selection: { anchor: selAnchor, head: selHead },
      });
    },
    { bodyText: text, selAnchor: anchor, selHead: head }
  );
  // Allow 180ms editor debounce to sync into Wasm state
  await page.waitForTimeout(250);
}

async function dumpUserExtPrefs(page) {
  return await page.evaluate(
    () =>
      new Promise((resolve, reject) => {
        const req = indexedDB.open('tamatsuzura');
        req.onerror = () => reject(req.error);
        req.onsuccess = () => {
          const db = req.result;
          const stores = ['user_ext_prefs', 'auth_profile'].filter((s) => db.objectStoreNames.contains(s));
          if (stores.length === 0) {
            db.close();
            resolve({ user_ext_prefs: [], auth_profile: [] });
            return;
          }
          const out = { user_ext_prefs: [], auth_profile: [] };
          const tx = db.transaction(stores, 'readonly');
          for (const name of stores) {
            const getAllReq = tx.objectStore(name).getAll();
            getAllReq.onsuccess = () => {
              out[name] = Array.isArray(getAllReq.result) ? getAllReq.result : [];
            };
          }
          tx.oncomplete = () => {
            db.close();
            resolve(out);
          };
          tx.onerror = () => {
            db.close();
            reject(tx.error);
          };
        };
      })
  );
}

async function openDisplaySettingsOnViewport(page) {
  const bar = page.locator('.tt-display-settings-bar');
  if (await bar.isVisible().catch(() => false)) {
    return;
  }
  const menuBtn = page.locator('.tt-header').getByRole('button', { name: 'メニュー' });
  if (await menuBtn.isVisible().catch(() => false)) {
    await menuBtn.click();
  }
  await page.locator('.tt-header').getByRole('button', { name: '表示' }).click();
  await bar.waitFor({ state: 'visible', timeout: 10_000 });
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

async function clickToolbarMenuAction(page, label) {
  await page.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' }).click();
  const panel = page.locator('.tt-editor-toolbar .tt-overflow-panel.tt-overflow-open');
  await expect(panel).toBeVisible();
  await panel.getByRole('button', { name: label }).click();
}

async function measureModal(page, cardSelector) {
  return await page.evaluate((sel) => {
    const backdrop = document.querySelector('.tt-modal-backdrop');
    const card = document.querySelector(sel);
    const btn = card ? card.querySelector('.tt-modal-actions .tt-btn') || card.querySelector('.tt-btn') : null;
    const input = card ? card.querySelector('.tt-input, .tt-select') : null;
    const cardStyle = card ? window.getComputedStyle(card) : null;
    const backdropStyle = backdrop ? window.getComputedStyle(backdrop) : null;
    const cardRect = card ? card.getBoundingClientRect() : null;
    return {
      cardWidth: cardRect ? cardRect.width : 0,
      cardOverflowX: card ? card.scrollWidth - card.clientWidth : 0,
      cardPadLeft: cardStyle ? parseFloat(cardStyle.paddingLeft) : 0,
      backdropPadLeft: backdropStyle ? parseFloat(backdropStyle.paddingLeft) : 0,
      btnHeight: btn ? btn.getBoundingClientRect().height : 0,
      inputHeight: input ? input.getBoundingClientRect().height : 0,
    };
  }, cardSelector);
}

test.describe('MT-57: Keyboard Macros — Recording, Multi-Slot, Repeat/Until-End Replay & Mobile Compact UI (M43)', () => {
  test('supports shortcut-only recording, 1-time/repeat/until-end replay, single Undo, search wraparound, extension replay, stall guard, plain text, multi-slot persistence, custom shortcuts, and logout erasure on desktop', async ({
    browser,
  }) => {
    const api = new LiveApiClient();
    const ctx = await browser.newContext({
      viewport: { width: 1280, height: 800 },
      locale: 'ja-JP',
      extraHTTPHeaders: getExtraHeaders(),
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
    });
    const page = await ctx.newPage();
    const errors = attachErrorCollectors(page);
    const createdDocIds = [];
    let auth = null;

    try {
      await openApp(page);
      auth = await loginOrRegisterShared(page, api, 'm43d');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);

      // 1. Markdown document: shortcut-only recording -> 1-time replay -> single Undo
      await createNewDocumentViaUi(page);
      const mdDocId = await page.evaluate(() => globalThis.__tamatsuzura?.editor?.currentDocId || null);
      if (mdDocId) createdDocIds.push(mdDocId);
      await page.locator('.tt-title-input').fill('M43 マクロ検証 MD');

      await setEditorTextAndSelection(page, 'alpha\nbeta\ngamma\ndelta', 0, 0);

      // Start recording via shortcut only (Ctrl+Alt+Shift+R)
      await page.keyboard.press('Control+Alt+Shift+KeyR');
      const recIndicator = page.locator('.tt-macro-rec-indicator');
      await expect(recIndicator).toBeVisible();
      await expect(recIndicator).toContainText('REC');

      // Record: select line end -> Ctrl+B (Markdown bold) -> Home -> type "- " -> ArrowDown -> Home
      await page.keyboard.press('Shift+End');
      await page.keyboard.press('Control+KeyB');
      await page.keyboard.press('Home');
      await page.keyboard.type('- ');
      await page.keyboard.press('ArrowDown');
      await page.keyboard.press('Home');

      await expect(recIndicator.locator('.tt-macro-rec-count')).not.toHaveText('0 操作');

      // Stop recording via shortcut only
      await page.keyboard.press('Control+Alt+Shift+KeyR');
      await expect(recIndicator).toHaveCount(0);
      await expect(page.locator('.tt-toast')).toContainText('マクロを保存しました');

      expect((await getEditorTextAndSelection(page)).text).toBe('- **alpha**\nbeta\ngamma\ndelta');

      // 1-time replay via shortcut (Ctrl+Alt+X)
      await page.keyboard.press('Control+Alt+KeyX');
      await expect
        .poll(async () => (await getEditorTextAndSelection(page))?.text)
        .toBe('- **alpha**\n- **beta**\ngamma\ndelta');

      // Single Undo reverts entire 1-time replay
      await page.keyboard.press('Control+KeyZ');
      await expect
        .poll(async () => (await getEditorTextAndSelection(page))?.text)
        .toBe('- **alpha**\nbeta\ngamma\ndelta');

      // 2. Keyboard-only repeat count modal (Ctrl+Alt+Shift+X -> type 2 -> Enter) + Single Undo
      await page.keyboard.press('Control+Alt+Shift+KeyX');
      const repeatModal = page.locator('.tt-macro-repeat-modal');
      await expect(repeatModal).toBeVisible();
      const countInput = page.locator('#tt-macro-repeat-count-input');
      await expect(countInput).toBeFocused();
      await countInput.fill('2');
      await page.keyboard.press('Enter');
      await expect(repeatModal).toHaveCount(0);

      await expect
        .poll(async () => (await getEditorTextAndSelection(page))?.text)
        .toBe('- **alpha**\n- **beta**\n- **gamma**\ndelta');

      // Single Undo reverts both iterations at once
      await page.keyboard.press('Control+KeyZ');
      await expect
        .poll(async () => (await getEditorTextAndSelection(page))?.text)
        .toBe('- **alpha**\nbeta\ngamma\ndelta');

      // 3. Repeat until end of document (including last line "delta") + Single Undo
      await page.keyboard.press('Control+Alt+Shift+KeyX');
      await expect(repeatModal).toBeVisible();
      await page.locator('#tt-macro-repeat-until-end').check();
      await expect(countInput).toBeDisabled();
      await page.locator('#tt-macro-repeat-run-btn').click();
      await expect(repeatModal).toHaveCount(0);

      await expect
        .poll(async () => (await getEditorTextAndSelection(page))?.text)
        .toBe('- **alpha**\n- **beta**\n- **gamma**\n- **delta**');
      await expect(page.locator('.tt-toast')).toContainText('文書末尾まで完了しました');

      await page.keyboard.press('Control+KeyZ');
      await expect
        .poll(async () => (await getEditorTextAndSelection(page))?.text)
        .toBe('- **alpha**\nbeta\ngamma\ndelta');

      // 4. Search-move macro + wraparound stop (must NOT wrap back to line 1)
      await setEditorTextAndSelection(page, 'TODO one\nplain\nTODO two\nplain\nTODO three', 0, 0);
      await page.keyboard.press('Control+KeyF');
      const searchInput = page.locator('#tt-search-query-input');
      await expect(searchInput).toBeVisible();
      await searchInput.fill('TODO');
      await page.waitForTimeout(250);

      // Focus editor at offset 0 and record: F3 -> ArrowRight -> type ":"
      await setEditorTextAndSelection(page, 'TODO one\nplain\nTODO two\nplain\nTODO three', 0, 0);
      await page.keyboard.press('Control+Alt+Shift+KeyR');
      await expect(recIndicator).toBeVisible();
      await page.keyboard.press('F3');
      await page.keyboard.press('ArrowRight');
      await page.keyboard.type(':');
      await page.keyboard.press('Control+Alt+Shift+KeyR');
      await expect(recIndicator).toHaveCount(0);
      expect((await getEditorTextAndSelection(page)).text).toBe('TODO: one\nplain\nTODO two\nplain\nTODO three');

      // Repeat until end: should transform line 3 and line 5, then stop on wraparound to line 1
      await page.keyboard.press('Control+Alt+Shift+KeyX');
      await expect(repeatModal).toBeVisible();
      // Notice repeat-until-end remembers previous choice; ensure it is checked
      const untilEndBox = page.locator('#tt-macro-repeat-until-end');
      if (!(await untilEndBox.isChecked())) {
        await untilEndBox.check();
      }
      await page.locator('#tt-macro-repeat-run-btn').click();
      await expect(repeatModal).toHaveCount(0);

      await expect
        .poll(async () => (await getEditorTextAndSelection(page))?.text)
        .toBe('TODO: one\nplain\nTODO: two\nplain\nTODO: three');
      await expect(page.locator('.tt-toast')).toContainText('検索一致終了（折り返し）');

      // Close search panel so subsequent keys are unaffected
      await page.locator('.tt-search-panel').getByRole('button', { name: '閉じる' }).click();

      // 5. Bundled Haskell extension command recorded & replayed cooperatively across multiple iterations + Single Undo
      await setEditorTextAndSelection(page, '｜漢字《かんじ》\n｜東京《とうきょう》\n｜京都《きょうと》', 0, 0);
      await page.keyboard.press('Control+Alt+Shift+KeyR');
      await expect(recIndicator).toBeVisible();
      await page.keyboard.press('Shift+End');
      await page.keyboard.press('Control+Shift+KeyP');
      const palette = page.locator('.tt-command-palette');
      await expect(palette).toBeVisible();
      await palette.locator('input').fill('ルビを一括除去');
      const stripRubyItem = palette.locator('.tt-command-palette-item').filter({ hasText: 'ルビを一括除去' });
      await expect(stripRubyItem).toBeVisible();
      await stripRubyItem.click();
      await expect(palette).toHaveCount(0);
      await expect
        .poll(async () => (await getEditorTextAndSelection(page))?.text)
        .toBe('漢字\n｜東京《とうきょう》\n｜京都《きょうと》');
      // strip-ruby keeps the transformed range selected; collapse selection before moving down to line 2
      await page.keyboard.press('ArrowRight');
      await page.keyboard.press('ArrowDown');
      await page.keyboard.press('Home');
      await page.keyboard.press('Control+Alt+Shift+KeyR');
      await expect(recIndicator).toHaveCount(0);

      // Replay 2 times cooperatively across JS<->Wasm
      await page.keyboard.press('Control+Alt+Shift+KeyX');
      await expect(repeatModal).toBeVisible();
      await untilEndBox.uncheck();
      await countInput.fill('2');
      await page.keyboard.press('Enter');
      await expect(repeatModal).toHaveCount(0);

      await expect
        .poll(async () => (await getEditorTextAndSelection(page))?.text)
        .toBe('漢字\n東京\n京都');

      // Single Undo reverts BOTH extension-containing iterations cleanly
      await page.keyboard.press('Control+KeyZ');
      await expect
        .poll(async () => (await getEditorTextAndSelection(page))?.text)
        .toBe('漢字\n｜東京《とうきょう》\n｜京都《きょうと》');

      // 6. Stall / no-op safety guard (repeat until end stops safely without hanging)
      await setEditorTextAndSelection(page, 'stay1\nstay2', 0, 0);
      await page.keyboard.press('Control+Alt+Shift+KeyR');
      await expect(recIndicator).toBeVisible();
      await page.keyboard.press('ArrowRight');
      await page.keyboard.press('ArrowLeft');
      await page.keyboard.press('Control+Alt+Shift+KeyR');
      await expect(recIndicator).toHaveCount(0);

      await page.keyboard.press('Control+Alt+Shift+KeyX');
      await expect(repeatModal).toBeVisible();
      await untilEndBox.check();
      await page.locator('#tt-macro-repeat-run-btn').click();
      await expect(repeatModal).toHaveCount(0);
      await expect(page.locator('.tt-toast')).toContainText('進捗がないため安全停止しました');

      // 7. Plain text document (FormatPlainText): recording, repeat-until-end, and Markdown-only guard
      const txtDoc = await api.createDocument({
        title: 'M43 テキスト文書',
        body: 'item1\nitem2\nitem3',
        format: 'plain_text',
      });
      createdDocIds.push(txtDoc.id);

      // Save MD doc first so switching has no unsaved modal
      await page.keyboard.press('Control+KeyS');
      await expect(page.locator('.tt-state-saved')).toBeVisible({ timeout: 15_000 });

      await openApp(page);
      await page.locator(`.tt-doc-select-btn[href$="/documents/${txtDoc.id}"]`).click();
      await page.locator('.cm-content').waitFor({ state: 'visible' });

      await setEditorTextAndSelection(page, 'item1\nitem2\nitem3', 0, 0);
      await page.keyboard.press('Control+Alt+Shift+KeyR');
      await expect(recIndicator).toBeVisible();
      // Markdown-only Ctrl+B must be safely ignored in plain text
      await page.keyboard.press('Control+KeyB');
      await page.keyboard.type('[x] ');
      await page.keyboard.press('ArrowDown');
      await page.keyboard.press('Home');
      await page.keyboard.press('Control+Alt+Shift+KeyR');
      await expect(recIndicator).toHaveCount(0);
      expect((await getEditorTextAndSelection(page)).text).toBe('[x] item1\nitem2\nitem3');

      await page.keyboard.press('Control+Alt+Shift+KeyX');
      await expect(repeatModal).toBeVisible();
      if (!(await untilEndBox.isChecked())) {
        await untilEndBox.check();
      }
      await page.locator('#tt-macro-repeat-run-btn').click();
      await expect(repeatModal).toHaveCount(0);
      await expect
        .poll(async () => (await getEditorTextAndSelection(page))?.text)
        .toBe('[x] item1\n[x] item2\n[x] item3');

      await page.keyboard.press('Control+KeyZ');
      await expect
        .poll(async () => (await getEditorTextAndSelection(page))?.text)
        .toBe('[x] item1\nitem2\nitem3');

      // 8. Multi-slot manager modal: save as new slot, rename, switch, reload IndexedDB persistence, delete
      await page.keyboard.press('Control+Alt+Shift+KeyM');
      const managerModal = page.locator('.tt-macro-manager-modal');
      await expect(managerModal).toBeVisible();
      await expect(managerModal.locator('.tt-macro-slot-card-active')).toHaveCount(1);
      await expect(managerModal.locator('.tt-macro-step-chip').first()).toBeVisible();

      await page.locator('#tt-macro-new-slot-input').fill('チェック付与');
      await managerModal.getByRole('button', { name: '別名保存' }).click();
      await expect(managerModal.locator('.tt-macro-slot-card')).toHaveCount(2);
      await expect(managerModal.locator('.tt-macro-slot-card-active')).toContainText('チェック付与');

      // Rename named slot -> "タスク化"
      const namedCard = managerModal.locator('.tt-macro-slot-card').filter({ hasText: 'チェック付与' });
      await namedCard.getByRole('button', { name: '名前変更' }).click();
      const renameForm = managerModal.locator('.tt-macro-rename-form');
      await expect(renameForm).toBeVisible();
      await renameForm.locator('input').fill('タスク化');
      await renameForm.getByRole('button', { name: '決定' }).click();
      await expect(managerModal.locator('.tt-macro-slot-card-active')).toContainText('タスク化');

      // Switch active slot to quick slot and back
      const quickCard = managerModal.locator('.tt-macro-slot-card').filter({ hasText: 'クイックスロット' });
      await quickCard.getByRole('button', { name: '使用' }).click();
      await expect(managerModal.locator('.tt-macro-slot-card-active')).toContainText('クイックスロット');

      const renamedCard = managerModal.locator('.tt-macro-slot-card').filter({ hasText: 'タスク化' });
      await renamedCard.getByRole('button', { name: '使用' }).click();
      await expect(managerModal.locator('.tt-macro-slot-card-active')).toContainText('タスク化');

      await managerModal.getByRole('button', { name: '閉じる' }).click();
      await expect(managerModal).toHaveCount(0);

      // Save doc cleanly and reload to verify IndexedDB persistence of macro slots
      await page.keyboard.press('Control+KeyS');
      await expect(page.locator('.tt-state-saved')).toBeVisible({ timeout: 15_000 });
      await page.reload({ waitUntil: 'domcontentloaded' });
      await expect(page.locator('.cm-content')).toBeVisible({ timeout: 20_000 });

      await page.keyboard.press('Control+Alt+Shift+KeyM');
      await expect(managerModal).toBeVisible();
      await expect(managerModal.locator('.tt-macro-slot-card')).toHaveCount(2);
      await expect(managerModal.locator('.tt-macro-slot-card-active')).toContainText('タスク化');

      // Delete "タスク化" slot via M69 2-step delete confirmation and verify quick slot remains
      const taskCard = managerModal.locator('.tt-macro-slot-card').filter({ hasText: 'タスク化' });
      await taskCard.locator('.tt-macro-delete-btn').click();
      await expect(taskCard.locator('.tt-macro-delete-confirm')).toBeVisible();
      await taskCard.locator('.tt-macro-delete-confirm-btn').click();
      await expect(managerModal.locator('.tt-macro-slot-card')).toHaveCount(1);
      await managerModal.getByRole('button', { name: '閉じる' }).click();
      await expect(managerModal).toHaveCount(0);

      // 9. Custom shortcut integration (M31): remap builtin:macro_play_once -> Ctrl+Alt+Y, verify, then reset
      await page.keyboard.press('Control+Slash');
      const shortcutsModal = page.locator('.tt-shortcuts-modal');
      await expect(shortcutsModal).toBeVisible();
      await expect(shortcutsModal).toContainText('キーボードマクロ');
      await expect(shortcutsModal.locator('[data-shortcut-target="builtin:macro_toggle_record"]')).toBeVisible();
      await expect(shortcutsModal.locator('[data-shortcut-target="builtin:macro_play_once"]')).toBeVisible();
      await expect(shortcutsModal.locator('[data-shortcut-target="builtin:macro_play_repeat"]')).toBeVisible();
      await expect(shortcutsModal.locator('[data-shortcut-target="builtin:macro_manager"]')).toBeVisible();

      await shortcutsModal.locator('.tt-shortcuts-edit-toggle').click();
      const playOnceRow = shortcutsModal.locator('[data-shortcut-target="builtin:macro_play_once"]');
      await playOnceRow.locator('.tt-shortcuts-btn-change').click();
      await page.keyboard.press('Control+Alt+KeyY');
      await expect(playOnceRow).toContainText('Ctrl+Alt+Y');
      await shortcutsModal.locator('[data-modal-close="true"]').click();
      await expect(shortcutsModal).toHaveCount(0);

      await setEditorTextAndSelection(page, 'custom1\ncustom2', 0, 0);
      await page.keyboard.press('Control+Alt+KeyY');
      await expect
        .poll(async () => (await getEditorTextAndSelection(page))?.text)
        .toBe('[x] custom1\ncustom2');

      // Reset all custom shortcuts back to defaults (confirming inline prompt)
      await page.keyboard.press('Control+Slash');
      await expect(shortcutsModal).toBeVisible();
      await shortcutsModal.locator('.tt-shortcuts-reset-all').click();
      await expect(shortcutsModal.locator('.tt-shortcuts-reset-all-confirm')).toBeVisible();
      await shortcutsModal.locator('.tt-shortcuts-reset-all-confirm-btn').click();
      await expect(shortcutsModal.locator('.tt-shortcuts-reset-all')).toHaveCount(0);
      await shortcutsModal.locator('[data-modal-close="true"]').click();
      await expect(shortcutsModal).toHaveCount(0);

      // 10. M33 Logout erasure: verify keyboardMacros exist in user_ext_prefs before logout and are erased after logout
      // First clean up server documents while API session is active
      while (createdDocIds.length > 0) {
        const id = createdDocIds.pop();
        await api.softDeleteDocument(id).catch(() => {});
        await api.permanentDeleteDocument(id).catch(() => {});
      }

      const prefsBefore = await dumpUserExtPrefs(page);
      const ownerId = prefsBefore.auth_profile[0]?.user?.id;
      expect(ownerId).toBeTruthy();
      const ownerPrefsBefore = prefsBefore.user_ext_prefs.find((r) => r.ownerId === ownerId);
      expect(ownerPrefsBefore?.keyboardMacros?.slots?.length).toBeGreaterThan(0);

      await page.locator('.tt-header').getByRole('button', { name: 'ログアウト' }).click();
      const confirmCard = page.locator('.tt-modal-card');
      await expect(confirmCard).toBeVisible();
      await confirmCard.getByRole('button', { name: '変更を破棄してログアウト' }).click();
      await page.locator('.tt-auth-card:not(.tt-auth-checking)').waitFor({ state: 'visible', timeout: 15_000 });
      await page.waitForTimeout(600);

      const prefsAfter = await dumpUserExtPrefs(page);
      expect(prefsAfter.user_ext_prefs.filter((r) => r.ownerId === ownerId)).toHaveLength(0);

      expect(errors.pageErrors).toEqual([]);
      expect(errors.consoleErrors).toEqual([]);
    } finally {
      if (auth?.creds && createdDocIds.length > 0) {
        await api.login(auth.creds.username, auth.creds.password).catch(() => {});
        for (const id of createdDocIds) {
          await api.softDeleteDocument(id).catch(() => {});
          await api.permanentDeleteDocument(id).catch(() => {});
        }
      }
      await ctx.close();
    }
  });

  test('renders compact recording indicator and macro modals cleanly at 360px/320px touch viewports without interfering with M28 bottom toolbar and restores standard 44px touch targets', async ({
    browser,
  }) => {
    const api = new LiveApiClient();
    let docId = null;
    let auth = null;

    const mobileCtx = await browser.newContext({
      viewport: { width: 360, height: 640 },
      hasTouch: true,
      isMobile: true,
      locale: 'ja-JP',
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      extraHTTPHeaders: getExtraHeaders(),
    });
    const page = await mobileCtx.newPage();
    const errors = attachErrorCollectors(page);

    try {
      await openApp(page);
      auth = await loginOrRegisterShared(page, api, 'm43m');
      if (!auth.creds) {
        test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
        return;
      }
      await api.login(auth.creds.username, auth.creds.password);

      const created = await api.createDocument({
        title: '00-M43 モバイルマクロ検証',
        body: 'row1\nrow2\nrow3',
        format: 'markdown',
      });
      docId = created.id;

      await openApp(page);
      await page.locator(`.tt-doc-select-btn[href$="/documents/${docId}"]`).click();
      await page.locator('.cm-content').waitFor({ state: 'visible' });

      // Enable M28 bottom toolbar (right-handed)
      await openDisplaySettingsOnViewport(page);
      await page.getByRole('group', { name: '操作バー' }).getByRole('button', { name: '下部（右手）' }).click();
      await closeDisplaySettingsOnViewport(page);
      await expect(page.locator('html')).toHaveAttribute('data-mobile-toolbar', 'bottom-right');

      // Start macro recording from toolbar overflow menu
      await clickToolbarMenuAction(page, 'マクロ録画開始');
      const recIndicator = page.locator('.tt-macro-rec-indicator');
      await expect(recIndicator).toBeVisible();

      // Verify recording indicator does not overflow statusbar and does not overlap M28 bottom dock
      const recMetrics = await page.evaluate(() => {
        const rec = document.querySelector('.tt-macro-rec-indicator');
        const statusbar = document.querySelector('.tt-statusbar');
        const dock = document.querySelector('.tt-editor-bottom-dock');
        const stopBtn = document.querySelector('.tt-macro-rec-stop-btn');
        const recRect = rec ? rec.getBoundingClientRect() : null;
        const dockRect = dock ? dock.getBoundingClientRect() : null;
        return {
          statusOverflowX: statusbar ? statusbar.scrollWidth - statusbar.clientWidth : 0,
          recBottom: recRect ? recRect.bottom : 0,
          dockTop: dockRect ? dockRect.top : 0,
          stopBtnHeight: stopBtn ? stopBtn.getBoundingClientRect().height : 0,
        };
      });
      expect(recMetrics.statusOverflowX).toBeLessThanOrEqual(2);
      expect(recMetrics.dockTop).toBeGreaterThan(0);
      expect(recMetrics.recBottom).toBeLessThanOrEqual(recMetrics.dockTop + 1);
      expect(recMetrics.stopBtnHeight).toBeGreaterThan(0);
      expect(recMetrics.stopBtnHeight).toBeLessThan(36);

      // Type one character during recording, then stop via the indicator's stop button
      await page.locator('.cm-content').click();
      await page.keyboard.type('*');
      await expect(recIndicator.locator('.tt-macro-rec-count')).not.toHaveText('0 操作');
      await page.locator('.tt-macro-rec-stop-btn').click();
      await expect(recIndicator).toHaveCount(0);

      // Measure Repeat modal at 360px and 320px in compact auto mode
      await clickToolbarMenuAction(page, '回数指定再生');
      await expect(page.locator('.tt-macro-repeat-modal')).toBeVisible();
      const repeat360 = await measureModal(page, '.tt-macro-repeat-modal');
      expect(repeat360.cardOverflowX).toBeLessThanOrEqual(2);
      expect(repeat360.inputHeight).toBeGreaterThan(0);
      expect(repeat360.inputHeight).toBeLessThan(38);
      expect(repeat360.btnHeight).toBeGreaterThan(0);
      expect(repeat360.btnHeight).toBeLessThan(36);

      await page.setViewportSize({ width: 320, height: 568 });
      await page.waitForTimeout(200);
      const repeat320 = await measureModal(page, '.tt-macro-repeat-modal');
      expect(repeat320.cardOverflowX).toBeLessThanOrEqual(2);

      await page.setViewportSize({ width: 360, height: 640 });
      await page.waitForTimeout(200);
      await page.locator('.tt-macro-repeat-modal').getByRole('button', { name: 'キャンセル' }).click();
      await expect(page.locator('.tt-macro-repeat-modal')).toHaveCount(0);

      // Measure Manager modal at 360px and 320px in compact auto mode
      await clickToolbarMenuAction(page, 'マクロ管理');
      await expect(page.locator('.tt-macro-manager-modal')).toBeVisible();
      const manager360 = await measureModal(page, '.tt-macro-manager-modal');
      expect(manager360.cardOverflowX).toBeLessThanOrEqual(2);
      expect(manager360.inputHeight).toBeGreaterThan(0);
      expect(manager360.inputHeight).toBeLessThan(38);
      expect(manager360.btnHeight).toBeGreaterThan(0);
      expect(manager360.btnHeight).toBeLessThan(36);

      await page.setViewportSize({ width: 320, height: 568 });
      await page.waitForTimeout(200);
      const manager320 = await measureModal(page, '.tt-macro-manager-modal');
      expect(manager320.cardOverflowX).toBeLessThanOrEqual(2);

      await page.setViewportSize({ width: 360, height: 640 });
      await page.waitForTimeout(200);
      await page.locator('.tt-macro-manager-modal').getByRole('button', { name: '閉じる' }).click();
      await expect(page.locator('.tt-macro-manager-modal')).toHaveCount(0);

      // Switch to standard layout density -> verify 44px touch targets restore
      await openDisplaySettingsOnViewport(page);
      await page.getByRole('group', { name: 'レイアウト' }).getByRole('button', { name: '標準' }).click();
      await closeDisplaySettingsOnViewport(page);
      await expect(page.locator('html')).toHaveAttribute('data-layout-density', 'standard');

      await clickToolbarMenuAction(page, '回数指定再生');
      await expect(page.locator('.tt-macro-repeat-modal')).toBeVisible();
      const repeatStd = await measureModal(page, '.tt-macro-repeat-modal');
      expect(repeatStd.btnHeight).toBeGreaterThanOrEqual(44);
      await page.locator('.tt-macro-repeat-modal').getByRole('button', { name: 'キャンセル' }).click();
      await expect(page.locator('.tt-macro-repeat-modal')).toHaveCount(0);

      // Restore display settings to defaults (auto density + top toolbar)
      await openDisplaySettingsOnViewport(page);
      await page.getByRole('group', { name: 'レイアウト' }).getByRole('button', { name: '自動' }).click();
      await page.getByRole('group', { name: '操作バー' }).getByRole('button', { name: '上部' }).click();
      await closeDisplaySettingsOnViewport(page);

      expect(errors.pageErrors).toEqual([]);
      expect(errors.consoleErrors).toEqual([]);
    } finally {
      if (docId && auth?.creds) {
        await api.login(auth.creds.username, auth.creds.password).catch(() => {});
        await api.softDeleteDocument(docId).catch(() => {});
        await api.permanentDeleteDocument(docId).catch(() => {});
      }
      await mobileCtx.close();
    }
  });
});
