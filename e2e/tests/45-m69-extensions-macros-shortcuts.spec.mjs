import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
  saveDocumentViaUi,
  setEditorBody,
} from '../helpers/live.mjs';

async function openExtensionsPanel(page) {
  const panel = page.locator('.tt-ext-panel');
  if (await panel.isVisible().catch(() => false)) {
    return panel;
  }
  const directBtn = page.locator('.tt-editor-toolbar').getByRole('button', { name: '拡張機能' });
  if (await directBtn.isVisible().catch(() => false)) {
    await directBtn.click();
  } else {
    await page.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' }).click();
    await page.locator('.tt-overflow-panel.tt-overflow-open').getByRole('button', { name: '拡張機能' }).click();
  }
  await expect(panel).toBeVisible({ timeout: 10_000 });
  return panel;
}

async function closeExtensionsPanel(page) {
  const panel = page.locator('.tt-ext-panel');
  if (!(await panel.isVisible().catch(() => false))) {
    return;
  }
  await panel.getByRole('button', { name: '閉じる' }).click();
  await expect(panel).toBeHidden({ timeout: 10_000 });
}

async function openHeaderShortcutsModal(page) {
  const header = page.locator('.tt-header');
  const menuBtn = header.getByRole('button', { name: 'メニュー' });
  if (await menuBtn.isVisible().catch(() => false)) {
    await menuBtn.click();
  }
  await header.getByRole('button', { name: 'ショートカット' }).click();
  const modal = page.locator('.tt-shortcuts-modal');
  await expect(modal).toBeVisible({ timeout: 10_000 });
  return modal;
}

async function measureOverflowX(page, selector) {
  return page.evaluate((sel) => {
    const el = document.querySelector(sel);
    const cardOverflowX = el ? Math.max(0, el.scrollWidth - el.clientWidth) : 9999;
    const docOverflowX = Math.max(0, document.documentElement.scrollWidth - window.innerWidth);
    return { cardOverflowX, docOverflowX };
  }, selector);
}

test.describe('MT-92..MT-94: ExtensionApi v2, Bundled Extensions, Quick Bar Pinning, Macro Manager & Shortcut Search/Reverse Lookup (M69)', () => {
  test('verifies M69 Phase 1-3 end-to-end across desktop and narrow touch mobile viewports', async ({ browser }) => {
    test.setTimeout(240_000);
    const api = new LiveApiClient();
    const runTag = Date.now().toString(36);
    const createdDocIds = [];

    const desktopCtx = await browser.newContext({
      viewport: { width: 1280, height: 860 },
      locale: 'ja-JP',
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
      const page = await desktopCtx.newPage();
      const errors = attachErrorCollectors(page);

      await openApp(page);
      const auth = await loginOrRegisterShared(page, api, 'm69');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);

      const docTitle = `M69検証文書 ${runTag}`;
      const doc = await api.createDocument({
        title: docTitle,
        body: '見れるし食べれる。できるし、できるし、出来る。\n行末スペース付き   \n',
        format: 'markdown',
        folder: `m69-${runTag}`,
      });
      createdDocIds.push(doc.id);

      // Open created document via direct URL reload
      await page.goto(new URL(`/documents/${doc.id}`, page.url()).toString(), { waitUntil: 'domcontentloaded' });
      await expect(page.locator('.cm-content')).toBeVisible({ timeout: 15_000 });
      await expect(page.locator('.cm-content')).toContainText('見れるし食べれる');

      // ------------------------------------------------------------------
      // 1. M69 Phase 1 & Phase 2: Enable new bundled extensions, pin >1
      //    command from same extension to quick bar, enable Format on Save,
      //    run interactive param prompt, and run japanese-prose-lint + Quick Fix
      // ------------------------------------------------------------------
      const extPanel = await openExtensionsPanel(page);

      // Enable japanese-manuscript-formatter & japanese-prose-lint & text-transform
      for (const extName of ['日本語原稿整形', '日本語文章校正', 'テキスト変換']) {
        const card = extPanel.locator('.tt-ext-card', {
          has: page.locator('.tt-ext-card-name', { hasText: extName }),
        });
        await expect(card).toBeVisible({ timeout: 10_000 });
        const cb = card.locator('.tt-ext-card-head input[type="checkbox"]');
        if (!(await cb.isChecked())) {
          await cb.check();
          await expect(cb).toBeChecked();
        }
      }

      // Pin a 2nd command from the SAME extension (japanese-manuscript-formatter) to verify `take 1` removal
      // (Its 1st command is already included by default in the quick bar!)
      const msCard = extPanel.locator('.tt-ext-card', {
        has: page.locator('.tt-ext-card-name', { hasText: '日本語原稿整形' }),
      });
      const msPinBtns = msCard.locator('.tt-ext-cmd-pin-btn');
      await expect(msPinBtns.nth(0)).toHaveAttribute('aria-pressed', 'true');
      await msPinBtns.nth(1).click();
      await expect(msPinBtns.nth(1)).toHaveAttribute('aria-pressed', 'true');

      // Enable Format on Save hook on trim-trailing-spaces ("空白・改行の整形")
      const trimCard = extPanel.locator('.tt-ext-card', {
        has: page.locator('.tt-ext-card-name', { hasText: '空白・改行の整形' }),
      });
      const trimHookCb = trimCard.locator('.tt-ext-save-hook-checkbox').first();
      await expect(trimHookCb).toBeVisible();
      if (!(await trimHookCb.isChecked())) {
        await trimHookCb.check();
        await expect(trimHookCb).toBeChecked();
      }

      // Run japanese-prose-lint directly from Extensions panel
      const lintCard = extPanel.locator('.tt-ext-card', {
        has: page.locator('.tt-ext-card-name', { hasText: '日本語文章校正' }),
      });
      await lintCard.locator('.tt-ext-cmd-row').first().locator('.tt-btn-primary').click();
      await closeExtensionsPanel(page);

      // Verify quick bar displays BOTH pinned commands from japanese-manuscript-formatter
      const quickBar = page.locator('.tt-ext-bar');
      await expect(quickBar).toBeVisible({ timeout: 10_000 });
      await expect(quickBar).toContainText('行頭一字下げ');
      await expect(quickBar).toContainText('一字下げを解除');

      // Verify Diagnostics Panel & CodeMirror squiggle highlights & Apply All Quick Fixes
      const lintPanel = page.locator('.tt-lint-panel');
      await expect(lintPanel).toBeVisible({ timeout: 10_000 });
      await expect(lintPanel.locator('.tt-lint-item')).toHaveCount(3);
      await expect(page.locator('.tt-cm-lint-warning, .tt-cm-lint-info, .tt-cm-lint-error').first()).toBeVisible();
      await lintPanel.locator('.tt-lint-fix-all-btn').click();
      await expect(page.locator('.cm-content')).toContainText('見られるし食べられる。できるし、できるし、できる。');
      await expect(lintPanel.locator('.tt-lint-item')).toHaveCount(0);
      await lintPanel.locator('.tt-lint-close-btn').click();

      // Verify Format on Save trims trailing spaces on save
      await saveDocumentViaUi(page);
      const savedAfterHookRes = await api.request('GET', `/api/documents/${doc.id}`);
      expect(savedAfterHookRes.status).toBe(200);
      const savedAfterHook = savedAfterHookRes.json;
      expect(savedAfterHook.body).toContain('行末スペース付き\n');
      expect(savedAfterHook.body).not.toContain('行末スペース付き   ');

      // Verify interactive parameter prompt modal via text-transform/prefix-suffix-lines
      await setEditorBody(page, '一行目\n二行目');
      const extPanel2 = await openExtensionsPanel(page);
      const ttCard = extPanel2.locator('.tt-ext-card', {
        has: page.locator('.tt-ext-card-name', { hasText: 'テキスト変換' }),
      });
      const psRow = ttCard.locator('.tt-ext-cmd-row', { hasText: '接頭辞・接尾辞' });
      await psRow.locator('.tt-btn-primary').click();
      const paramModal = page.locator('.tt-ext-param-modal');
      await expect(paramModal).toBeVisible({ timeout: 10_000 });
      const textInputs = paramModal.locator('input[type="text"]');
      await textInputs.nth(0).fill('【');
      await textInputs.nth(1).fill('】');
      await paramModal.locator('.tt-ext-param-submit-btn').click();
      await expect(paramModal).toHaveCount(0);
      await closeExtensionsPanel(page);
      await expect(page.locator('.cm-content')).toContainText('【一行目】');
      await expect(page.locator('.cm-content')).toContainText('【二行目】');

      // ------------------------------------------------------------------
      // 2. M69 Phase 3: Macro recording (Alt+ArrowDown line move,
      //    Shift+Alt+ArrowDown line copy, text insert), Macro Manager
      //    Japanese step list, reorder/delete/duplicate, 2-step delete confirm
      // ------------------------------------------------------------------
      await setEditorBody(page, '行A\n行B\n行C');
      await page.locator('.cm-content').click();
      await page.keyboard.press('Control+Home');

      // Start macro recording via shortcut
      await page.keyboard.press('Control+Alt+Shift+KeyR');
      await expect(page.locator('.tt-macro-rec-indicator')).toBeVisible({ timeout: 5_000 });
      // Line 1 ("行A") -> Alt+ArrowDown moves it below "行B", Shift+Alt+ArrowDown duplicates it, then type "!"
      await page.keyboard.press('Alt+ArrowDown');
      await page.keyboard.press('Shift+Alt+ArrowDown');
      await page.keyboard.type('!');
      // Stop recording
      await page.keyboard.press('Control+Alt+Shift+KeyR');
      await expect(page.locator('.tt-macro-rec-indicator')).toHaveCount(0);

      // Open Macro Manager -> verify Japanese step labels, save named slot, reorder/delete/duplicate
      await page.keyboard.press('Control+Alt+Shift+KeyM');
      const mgrModal = page.locator('.tt-macro-manager-modal');
      await expect(mgrModal).toBeVisible({ timeout: 10_000 });
      const quickCard = mgrModal.locator('.tt-macro-slot-card').first();
      await expect(quickCard.locator('.tt-macro-step-list')).toContainText('行を下へ移動');
      await expect(quickCard.locator('.tt-macro-step-list')).toContainText('行を下へ複製');
      await expect(quickCard.locator('.tt-macro-step-list')).toContainText('文字入力「!」');

      // Save as named slot "行操作マクロ"
      await mgrModal.locator('#tt-macro-new-slot-input').fill('行操作マクロ');
      await mgrModal.locator('.tt-macro-save-form button[type="submit"]').click();
      const namedCard = mgrModal.locator('.tt-macro-slot-card').filter({ hasText: '行操作マクロ' });
      await expect(namedCard).toBeVisible();

      // Reorder first step down and then back up, duplicate slot, verify 2-step delete cancel & confirm
      await namedCard.locator('.tt-macro-step-move-down').first().click();
      await expect(namedCard.locator('.tt-macro-step-item').first()).toContainText('行を下へ複製');
      await namedCard.locator('.tt-macro-step-move-up').nth(1).click();
      await expect(namedCard.locator('.tt-macro-step-item').first()).toContainText('行を下へ移動');

      await namedCard.locator('.tt-macro-dup-btn').click();
      const dupCard = mgrModal.locator('.tt-macro-slot-card').filter({ hasText: '行操作マクロ のコピー' });
      await expect(dupCard).toBeVisible();
      // Delete last step on duplicate card
      await expect(dupCard.locator('.tt-macro-step-item')).toHaveCount(3);
      await dupCard.locator('.tt-macro-step-delete').last().click();
      await expect(dupCard.locator('.tt-macro-step-item')).toHaveCount(2);

      // 2-step delete confirm: Cancel preserves card, Confirm removes card
      await dupCard.locator('.tt-macro-delete-btn').click();
      await expect(dupCard.locator('.tt-macro-delete-confirm')).toBeVisible();
      await dupCard.locator('.tt-macro-delete-cancel-btn').click();
      await expect(dupCard.locator('.tt-macro-delete-confirm')).toHaveCount(0);
      await expect(dupCard).toBeVisible();

      await dupCard.locator('.tt-macro-delete-btn').click();
      await dupCard.locator('.tt-macro-delete-confirm-btn').click();
      await expect(mgrModal.locator('.tt-macro-slot-card').filter({ hasText: '行操作マクロ のコピー' })).toHaveCount(0);

      await mgrModal.locator('[data-modal-close="true"]').click();
      await expect(mgrModal).toHaveCount(0);

      // ------------------------------------------------------------------
      // 3. M69 Phase 3: Shortcuts Modal Search, Modified-only, Reverse
      //    Lookup, TargetMacroSlot direct binding (F8), and new builtin
      //    target (builtin:toggle_sidebar -> Ctrl+Alt+B)
      // ------------------------------------------------------------------
      const scModal = await openHeaderShortcutsModal(page);
      await scModal.locator('.tt-shortcuts-edit-toggle').click();

      // Bind F8 to named macro slot "行操作マクロ"
      const macroRow = scModal.locator('.tt-shortcuts-macro-section .tt-shortcuts-row', { hasText: '行操作マクロ' });
      await expect(macroRow).toBeVisible();
      await macroRow.locator('.tt-shortcuts-btn-change').click();
      await expect(macroRow).toHaveAttribute('data-shortcut-recording', 'true');
      await page.keyboard.press('F8');
      await expect(macroRow).toContainText('F8');

      // Search for "サイドバー" -> bind Ctrl+Alt+B to builtin:toggle_sidebar
      await scModal.locator('#tt-shortcuts-search-input').fill('サイドバー');
      const sidebarRow = scModal.locator('[data-shortcut-target="builtin:toggle_sidebar"]');
      await expect(sidebarRow).toBeVisible();
      await expect(scModal.locator('[data-shortcut-target="builtin:bold"]')).toHaveCount(0);
      await sidebarRow.locator('.tt-shortcuts-btn-change').click();
      await page.keyboard.press('Control+Alt+KeyB');
      await expect(sidebarRow).toContainText('Ctrl+Alt+B');
      await scModal.locator('#tt-shortcuts-search-input').fill('');

      // Modified-only toggle shows both customized targets and hides unmodified defaults
      await scModal.locator('.tt-shortcuts-modified-checkbox').check();
      await expect(sidebarRow).toBeVisible();
      await expect(macroRow).toBeVisible();
      await expect(scModal.locator('[data-shortcut-target="builtin:bold"]')).toHaveCount(0);
      await scModal.locator('.tt-shortcuts-modified-checkbox').uncheck();

      // Reverse lookup: click button -> press F8 -> strictly filters to macro slot -> clear
      await scModal.locator('.tt-shortcuts-reverse-btn').click();
      await page.keyboard.press('F8');
      await expect(scModal.locator('.tt-shortcuts-reverse-banner')).toBeVisible();
      await expect(scModal.locator('.tt-shortcuts-reverse-banner')).toContainText('F8');
      await expect(macroRow).toBeVisible();
      await expect(scModal.locator('[data-shortcut-target="builtin:save"]')).toHaveCount(0);
      await scModal.locator('.tt-shortcuts-reverse-clear').click();
      await expect(scModal.locator('.tt-shortcuts-reverse-banner')).toHaveCount(0);

      await scModal.locator('[data-modal-close="true"]').click();
      await expect(scModal).toHaveCount(0);

      // Verify direct macro slot shortcut (F8) replays macro in editor
      await setEditorBody(page, '1行目\n2行目\n3行目');
      await page.locator('.cm-content').click();
      await page.keyboard.press('Control+Home');
      await page.keyboard.press('F8');
      await expect(page.locator('.cm-content')).toContainText('2行目');
      await expect(page.locator('.cm-content')).toContainText('!1行目');

      // Verify newly bound builtin shortcut (Ctrl+Alt+B) toggles desktop sidebar
      const sidebarBtn = page.locator('.tt-sidebar-toggle-btn');
      await expect(sidebarBtn).toHaveAttribute('aria-expanded', 'true');
      await page.keyboard.press('Control+Alt+KeyB');
      await expect(sidebarBtn).toHaveAttribute('aria-expanded', 'false');
      await page.keyboard.press('Control+Alt+KeyB');
      await expect(sidebarBtn).toHaveAttribute('aria-expanded', 'true');

      expect(errors.pageErrors).toEqual([]);
      expect(errors.consoleErrors).toEqual([]);

      // ------------------------------------------------------------------
      // 4. Narrow touch mobile (360x640 & 320x568): zero horizontal overflow
      //    and narrow-touch external keyboard opt-in unlocks edit toggle
      // ------------------------------------------------------------------
      const mobilePage = await mobileCtx.newPage();
      const mobileErrors = attachErrorCollectors(mobilePage);
      await openApp(mobilePage);
      await loginOrRegisterShared(mobilePage, api, 'm69m', auth.creds);

      const scMobile = await openHeaderShortcutsModal(mobilePage);
      await expect(scMobile.locator('.tt-shortcuts-edit-toggle')).toHaveCount(0);
      await expect(scMobile.locator('.tt-shortcuts-ext-kbd-enable')).toBeVisible();
      expect((await measureOverflowX(mobilePage, '.tt-shortcuts-modal')).cardOverflowX).toBeLessThanOrEqual(2);

      await mobilePage.setViewportSize({ width: 320, height: 568 });
      await mobilePage.waitForTimeout(150);
      expect((await measureOverflowX(mobilePage, '.tt-shortcuts-modal')).cardOverflowX).toBeLessThanOrEqual(2);

      // Opt-in external keyboard unlocks shortcut editing on narrow touch viewport
      await scMobile.locator('.tt-shortcuts-ext-kbd-enable').click();
      await expect(scMobile.locator('.tt-shortcuts-edit-toggle')).toBeVisible();
      await scMobile.locator('[data-modal-close="true"]').click();

      expect(mobileErrors.pageErrors).toEqual([]);
      expect(mobileErrors.consoleErrors).toEqual([]);
    } finally {
      for (const docId of createdDocIds) {
        await api.request('DELETE', `/api/documents/${docId}`, { includeCsrf: true }).catch(() => {});
        await api.request('DELETE', `/api/documents/${docId}/permanent`, { includeCsrf: true }).catch(() => {});
      }
      await desktopCtx.close();
      await mobileCtx.close();
    }
  });
});
