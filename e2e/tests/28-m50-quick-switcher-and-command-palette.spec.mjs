import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getEditorBody,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
  setEditorBody,
} from '../helpers/live.mjs';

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

async function setDensity(page, label) {
  await openDisplaySettingsOnViewport(page);
  await page
    .locator('.tt-display-settings-bar')
    .getByLabel('レイアウト', { exact: true })
    .getByRole('button', { name: label, exact: true })
    .click();
  await page.waitForTimeout(180);
  await closeDisplaySettingsOnViewport(page);
}

test.describe('MT-64: Document Quick Switcher & Expanded Command Palette (M50)', () => {
  test('verifies unselected launch, ARIA 1.2 combobox/listbox, multi-word fuzzy search & MRU, IME guard, dirty confirmation, app/extension/macro-slot execution, offline switching, and mobile 360px/320px compact vs standard 44px layouts', async ({
    browser,
  }) => {
    test.setTimeout(150_000);
    const api = new LiveApiClient();
    const createdIds = [];
    let auth = null;
    let origPrefs = null;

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
      auth = await loginOrRegisterShared(page, api, 'm50');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);
      origPrefs = await api.resetDisplayPreferencesToDefault();
      await openApp(page);

      const doc1 = await api.createDocument({
        title: 'M50 銀河鉄道の夜',
        body: '# 第一章\nジョバンニは銀河を見た。',
        format: 'markdown',
        folder: 'novel/classic',
        tags: ['名作', '星'],
      });
      createdIds.push(doc1.id);

      const doc2 = await api.createDocument({
        title: 'M50 注文の多い料理店',
        body: '# 序章\n二人の若い紳士。',
        format: 'markdown',
        folder: 'novel/short',
        tags: ['童話', '山猫'],
      });
      createdIds.push(doc2.id);

      const doc3 = await api.createDocument({
        title: 'M50 執筆メモ設計書',
        body: '# 設計メモ\n縦書きと検索の確認。',
        format: 'markdown',
        folder: 'work/notes',
        tags: ['設計', 'メモ'],
      });
      createdIds.push(doc3.id);

      // Reload home route so no document is selected while seeded docs are listed
      await openApp(page);
      await expect(page.locator('.tt-doc-list')).toContainText('M50 銀河鉄道の夜');

      // 1. Launch triggers visible even with no document selected
      await expect(page.locator('.tt-quick-switcher-trigger-btn')).toBeVisible();
      await expect(page.locator('.tt-header-palette-btn')).toBeVisible();
      await expect(page.locator('.tt-list-quick-switcher-btn')).toBeVisible();
      await expect(page.locator('.tt-empty-quick-switcher-btn')).toBeVisible();
      await expect(page.locator('.tt-empty-command-palette-btn')).toBeVisible();

      // 2. Launch Command Palette via Ctrl+Shift+P with NO document selected & inspect ARIA 1.2 combobox/listbox
      await page.keyboard.press('Control+Shift+KeyP');
      const palette = page.locator('.tt-command-palette');
      const input = page.locator('#tt-command-palette-input');
      const listbox = page.locator('#tt-command-palette-listbox');
      await expect(palette).toBeVisible();
      await expect(input).toBeFocused();
      await expect(input).toHaveAttribute('role', 'combobox');
      await expect(input).toHaveAttribute('aria-expanded', 'true');
      await expect(input).toHaveAttribute('aria-haspopup', 'listbox');
      await expect(input).toHaveAttribute('aria-autocomplete', 'list');
      await expect(input).toHaveAttribute('aria-controls', 'tt-command-palette-listbox');
      await expect(input).toHaveAttribute('aria-activedescendant', 'tt-palette-opt-0');
      await expect(listbox).toHaveAttribute('role', 'listbox');
      await expect(palette.locator('#tt-palette-opt-0')).toHaveAttribute('role', 'option');
      await expect(palette.locator('#tt-palette-opt-0')).toHaveAttribute('aria-selected', 'true');
      await expect(palette.locator('.tt-palette-status-count')).toHaveAttribute('role', 'status');
      await expect(palette.locator('.tt-palette-status-count')).toHaveAttribute('aria-live', 'polite');

      // Disabled doc-scoped command ("現在の文書を印刷") has aria-disabled="true" and Enter is a safe no-op
      await input.fill('現在の文書を印刷');
      await expect(palette.locator('#tt-palette-opt-0')).toHaveAttribute('aria-disabled', 'true');
      // Active visual highlight must stay present after typing (regression guard vs legacy DOM handler)
      await expect(palette.locator('#tt-palette-opt-0 .tt-command-palette-item-active')).toBeVisible();
      await page.keyboard.press('Enter');
      await expect(palette).toBeVisible();

      // Global command ("配色テーマを切替") executes cleanly even with no document selected
      await input.fill('配色テーマ');
      await expect(palette.locator('#tt-palette-opt-0')).toContainText('配色テーマ');
      await page.keyboard.press('Enter');
      await expect(palette).toHaveCount(0);
      await expect.poll(async () => page.evaluate(() => document.documentElement.dataset.theme)).toBe('light');

      // Cycle twice more (light -> dark -> system) via Ctrl+Shift+P so default state is restored
      for (const expectedTheme of ['dark', 'system']) {
        await page.keyboard.press('Control+Shift+KeyP');
        await expect(palette).toBeVisible();
        // Command MRU puts recently executed "配色テーマを切替" at index 0 immediately
        await expect(palette.locator('#tt-palette-opt-0')).toContainText('配色テーマ');
        await expect(palette.locator('#tt-palette-opt-0 .tt-palette-badge-recent')).toBeVisible();
        await page.keyboard.press('Enter');
        await expect(palette).toHaveCount(0);
        await expect.poll(async () => page.evaluate(() => document.documentElement.dataset.theme)).toBe(expectedTheme);
      }

      // 3. Quick Switcher via Ctrl+Alt+K: multi-word (title + folder + tag), non-contiguous fuzzy, empty-state ARIA, IME guard, keyboard nav
      await page.keyboard.press('Control+Alt+KeyK');
      await expect(palette).toBeVisible();
      await expect(palette.getByRole('tab', { name: '文書切替' })).toHaveAttribute('aria-selected', 'true');
      await input.fill('M50 novel 星');
      await expect(palette.locator('.tt-palette-status-count')).toHaveText('1 件の候補');
      await expect(palette.locator('#tt-palette-opt-0')).toContainText('M50 銀河鉄道の夜');
      await expect(palette.locator('#tt-palette-opt-0 .tt-command-palette-item-active')).toBeVisible();

      // Non-contiguous fuzzy subsequence search ("M50 銀鉄" -> "M50 銀河鉄道の夜")
      await input.fill('M50 銀鉄');
      await expect(palette.locator('#tt-palette-opt-0')).toContainText('M50 銀河鉄道の夜');

      // 0-match state: aria-expanded="false", aria-activedescendant omitted, listbox stays in DOM
      await input.fill('存在しない検索語xyz');
      await expect(palette.locator('.tt-palette-status-count')).toHaveText('0 件の候補');
      await expect(input).toHaveAttribute('aria-expanded', 'false');
      await expect(input).not.toHaveAttribute('aria-activedescendant', /.+/);
      await expect(listbox).toHaveCount(1);
      await expect(palette.locator('.tt-palette-empty-msg')).toBeVisible();

      // Synthetic IME composing Enter must NOT confirm or close palette
      await input.fill('M50 料理店');
      await expect(palette.locator('#tt-palette-opt-0')).toContainText('M50 注文の多い料理店');
      await page.evaluate(() => {
        const el = document.getElementById('tt-command-palette-input');
        const evt = new KeyboardEvent('keydown', { key: 'Enter', bubbles: true, cancelable: true });
        Object.defineProperty(evt, 'isComposing', { value: true });
        Object.defineProperty(evt, 'keyCode', { value: 229 });
        el.dispatchEvent(evt);
      });
      await expect(palette).toBeVisible();

      // Normal Enter opens "M50 注文の多い料理店" and syncs M25 deep-link URL
      await page.keyboard.press('Enter');
      await expect(palette).toHaveCount(0);
      await expect.poll(async () => getEditorBody(page)).toContain('二人の若い紳士。');
      await expect.poll(() => new URL(page.url()).pathname).toMatch(new RegExp(`/documents/${doc2.id}$`));

      // 4. Open doc1 via Quick Switcher ArrowDown/Enter & verify MRU priority order
      await page.keyboard.press('Control+Alt+KeyK');
      await expect(palette).toBeVisible();
      await input.fill('M50 銀河鉄道');
      await expect(palette.locator('#tt-palette-opt-0')).toContainText('M50 銀河鉄道の夜');
      await page.keyboard.press('Enter');
      await expect(palette).toHaveCount(0);
      await expect.poll(async () => getEditorBody(page)).toContain('ジョバンニは銀河を見た。');
      await expect.poll(() => new URL(page.url()).pathname).toMatch(new RegExp(`/documents/${doc1.id}$`));

      await page.keyboard.press('Control+Alt+KeyK');
      await expect(palette).toBeVisible();
      // MRU order: doc1 (#0, current + recent) -> doc2 (#1, recent)
      await expect(palette.locator('#tt-palette-opt-0')).toContainText('M50 銀河鉄道の夜');
      await expect(palette.locator('#tt-palette-opt-0 .tt-palette-badge-current')).toBeVisible();
      await expect(palette.locator('#tt-palette-opt-0 .tt-palette-badge-recent')).toBeVisible();
      await expect(palette.locator('#tt-palette-opt-1')).toContainText('M50 注文の多い料理店');
      await expect(palette.locator('#tt-palette-opt-1 .tt-palette-badge-recent')).toBeVisible();

      // ArrowDown moves aria-activedescendant to option 1, ArrowUp returns to option 0
      await page.keyboard.press('ArrowDown');
      await expect(input).toHaveAttribute('aria-activedescendant', 'tt-palette-opt-1');
      await expect(palette.locator('#tt-palette-opt-1')).toHaveAttribute('aria-selected', 'true');
      await page.keyboard.press('ArrowUp');
      await expect(input).toHaveAttribute('aria-activedescendant', 'tt-palette-opt-0');
      await page.keyboard.press('Escape');
      await expect(palette).toHaveCount(0);

      // 5. Dirty document switch via Quick Switcher triggers unsaved confirmation modal
      await setEditorBody(page, '# 第一章\nジョバンニは銀河を見た。\n未保存の追記行');
      await page.waitForTimeout(300);
      await page.keyboard.press('Control+Alt+KeyK');
      await expect(palette).toBeVisible();
      await input.fill('M50 設計書');
      await expect(palette.locator('#tt-palette-opt-0')).toContainText('M50 執筆メモ設計書');
      await page.keyboard.press('Enter');
      await expect(palette).toHaveCount(0);
      const confirmCard = page.locator('.tt-modal-card');
      await expect(confirmCard).toBeVisible();
      await expect(confirmCard).toContainText('未保存');
      // Cancel keeps us safely on doc1 with unsaved edits intact
      await confirmCard.getByRole('button', { name: 'キャンセル' }).click();
      await expect(confirmCard).toHaveCount(0);
      expect(await getEditorBody(page)).toContain('未保存の追記行');
      // Revert body to saved content so subsequent checks stay clean
      await setEditorBody(page, '# 第一章\nジョバンニは銀河を見た。');
      await page.waitForTimeout(300);

      // 6. Expanded Command Palette: vertical preview, outline, stubbed print, bundled extension via Enter
      await page.keyboard.press('Control+Shift+KeyP');
      await expect(palette).toBeVisible();
      await input.fill('縦書き');
      await expect(palette.locator('#tt-palette-opt-0')).toContainText('縦書き');
      await page.keyboard.press('Enter');
      await expect(palette).toHaveCount(0);
      await expect.poll(async () => page.evaluate(() => document.documentElement.dataset.previewWriting)).toBe('vertical');
      await expect(page.locator('.tt-md-preview-vertical')).toBeVisible();

      // Toggle back to horizontal + Edit mode via Command Palette
      await page.keyboard.press('Control+Shift+KeyP');
      await expect(palette).toBeVisible();
      await input.fill('縦書き');
      await expect(palette.locator('#tt-palette-opt-0')).toContainText('縦書き');
      await page.keyboard.press('Enter');
      await expect(palette).toHaveCount(0);
      await expect.poll(async () => page.evaluate(() => document.documentElement.dataset.previewWriting)).toBe('horizontal');

      await page.keyboard.press('Control+Shift+KeyP');
      await expect(palette).toBeVisible();
      await input.fill('表示モード: 編集');
      await expect(palette.locator('#tt-palette-opt-0')).toContainText('表示モード: 編集');
      await page.keyboard.press('Enter');
      await expect(palette).toHaveCount(0);
      await expect(page.locator('.cm-content')).toBeVisible();

      // Print command invokes window.print() after closing palette
      await page.evaluate(() => {
        globalThis.__ttPrintCount = 0;
        globalThis.__ttOrigPrint = window.print;
        window.print = () => {
          globalThis.__ttPrintCount += 1;
        };
      });
      await page.keyboard.press('Control+Shift+KeyP');
      await expect(palette).toBeVisible();
      await input.fill('現在の文書を印刷');
      await expect(palette.locator('#tt-palette-opt-0')).toContainText('現在の文書を印刷');
      await page.keyboard.press('Enter');
      await expect(palette).toHaveCount(0);
      await expect.poll(async () => page.evaluate(() => globalThis.__ttPrintCount)).toBe(1);
      await page.evaluate(() => {
        if (globalThis.__ttOrigPrint) {
          window.print = globalThis.__ttOrigPrint;
          delete globalThis.__ttOrigPrint;
        }
      });

      // Outline toggle via Command Palette
      await page.keyboard.press('Control+Shift+KeyP');
      await expect(palette).toBeVisible();
      await input.fill('アウトライン');
      await expect(palette.locator('#tt-palette-opt-0')).toContainText('アウトライン');
      await page.keyboard.press('Enter');
      await expect(palette).toHaveCount(0);
      await expect(page.locator('.tt-outline-panel')).toBeVisible();
      await page.keyboard.press('Control+Shift+KeyP');
      await expect(palette).toBeVisible();
      await input.fill('アウトライン');
      await expect(palette.locator('#tt-palette-opt-0')).toContainText('アウトライン');
      await page.keyboard.press('Enter');
      await expect(palette).toHaveCount(0);
      await expect(page.locator('.tt-outline-panel')).toHaveCount(0);

      // Bundled Haskell extension execution via keyboard Enter ("行末空白の除去") + MRU promotion
      await setEditorBody(page, '# 第一章   \nジョバンニは銀河を見た。  ');
      await page.keyboard.press('Control+Shift+KeyP');
      await expect(palette).toBeVisible();
      await input.fill('行末空白の除去');
      await expect(palette.locator('#tt-palette-opt-0')).toContainText('行末空白の除去');
      await page.keyboard.press('Enter');
      await expect(palette).toHaveCount(0);
      await expect.poll(async () => getEditorBody(page)).toBe('# 第一章\nジョバンニは銀河を見た。');
      await page.keyboard.press('Control+Shift+KeyP');
      await expect(palette).toBeVisible();
      await expect(palette.locator('#tt-palette-opt-0')).toContainText('行末空白の除去');
      await expect(palette.locator('#tt-palette-opt-0 .tt-palette-badge-recent')).toBeVisible();
      await page.keyboard.press('Escape');
      await expect(palette).toHaveCount(0);

      // 7. Record named macro slot & execute that individual slot directly from Command Palette + verify Command MRU
      await page.locator('.cm-content').click();
      await page.keyboard.press('Control+Alt+Shift+KeyR');
      await expect(page.locator('.tt-macro-rec-indicator')).toBeVisible();
      await page.keyboard.insertText('【定型句】');
      await page.keyboard.press('Control+Alt+Shift+KeyR');
      await expect(page.locator('.tt-macro-rec-indicator')).toHaveCount(0);

      // Save recorded quick macro to a named slot via Macro Manager
      await page.keyboard.press('Control+Alt+Shift+KeyM');
      const macroMgr = page.locator('.tt-macro-manager-modal');
      await expect(macroMgr).toBeVisible();
      await page.locator('#tt-macro-new-slot-input').fill('挨拶定型文');
      await macroMgr.getByRole('button', { name: '別名保存' }).click();
      await expect(macroMgr).toContainText('挨拶定型文');
      await macroMgr.getByRole('button', { name: '閉じる' }).click();
      await expect(macroMgr).toHaveCount(0);

      // Reset body cleanly, then run the named macro slot directly from Command Palette
      await setEditorBody(page, '# 第一章\nジョバンニは銀河を見た。');
      await page.locator('.cm-content').click();
      await page.keyboard.press('Control+Shift+KeyP');
      await expect(palette).toBeVisible();
      await input.fill('挨拶定型文');
      await expect(palette.locator('#tt-palette-opt-0')).toContainText('マクロ実行: 挨拶定型文');
      await page.keyboard.press('Enter');
      await expect(palette).toHaveCount(0);
      await expect.poll(async () => getEditorBody(page)).toContain('【定型句】');

      // Re-open Command Palette with empty query: named macro slot rises to top via Command MRU
      await page.keyboard.press('Control+Shift+KeyP');
      await expect(palette.locator('#tt-palette-opt-0')).toContainText('マクロ実行: 挨拶定型文');
      await expect(palette.locator('#tt-palette-opt-0 .tt-palette-badge-recent')).toBeVisible();
      await page.keyboard.press('Escape');
      await expect(palette).toHaveCount(0);

      // Delete temporary macro slot so user prefs stay clean
      await page.keyboard.press('Control+Alt+Shift+KeyM');
      await expect(macroMgr).toBeVisible();
      const slotCard = macroMgr.locator('.tt-macro-slot-card, li').filter({ hasText: '挨拶定型文' }).first();
      await slotCard.getByRole('button', { name: '削除' }).click();
      await macroMgr.getByRole('button', { name: '閉じる' }).click();

      // Revert dirty macro insertion cleanly so offline switch doesn't trigger dirty prompt
      await setEditorBody(page, '# 第一章\nジョバンニは銀河を見た。');
      await page.waitForTimeout(300);

      // 8. Offline cached document switching via Quick Switcher
      await desktopCtx.setOffline(true);
      await expect(page.locator('.tt-badge-offline')).toContainText('オフライン', { timeout: 10_000 });
      await page.keyboard.press('Control+Alt+KeyK');
      await expect(palette).toBeVisible();
      await input.fill('M50 注文の多い料理店');
      await expect(palette.locator('#tt-palette-opt-0')).toContainText('M50 注文の多い料理店');
      await expect(palette.locator('#tt-palette-opt-0 .tt-palette-badge-offline')).toBeVisible();
      await page.keyboard.press('Enter');
      await expect(palette).toHaveCount(0);
      await expect.poll(async () => getEditorBody(page)).toContain('二人の若い紳士。');
      await desktopCtx.setOffline(false);
      await expect(page.locator('.tt-badge-online')).toContainText('サーバ接続済み', { timeout: 20_000 });

      expect(errors.pageErrors).toEqual([]);
      expect(errors.consoleErrors).toEqual([]);

      // 9. Mobile narrow touch viewports (360x640 & 320x568): 1-tap list launch, compact vs Standard >= 44px, already-open URL sync
      const mPage = await mobileCtx.newPage();
      const mErrors = attachErrorCollectors(mPage);
      await openApp(mPage);
      await loginOrRegisterShared(mPage, api, 'm50');
      await expect(mPage.locator('.tt-doc-list')).toContainText('M50 銀河鉄道の夜');

      // 1-tap Quick Switcher button directly on mobile list view
      await mPage.locator('.tt-list-quick-switcher-btn').click();
      const mPalette = mPage.locator('.tt-command-palette');
      await expect(mPalette).toBeVisible();

      const mCompact360 = await mPage.evaluate(() => {
        const card = document.querySelector('.tt-command-palette');
        const kbdHint = document.querySelector('.tt-palette-kbd-hint');
        const tab = document.querySelector('.tt-palette-tab');
        const item = document.querySelector('.tt-command-palette-item');
        return {
          overflowX: card ? card.scrollWidth - card.clientWidth : 999,
          cardBottom: card ? card.getBoundingClientRect().bottom : 999,
          kbdHintDisplay: kbdHint ? getComputedStyle(kbdHint).display : '',
          tabHeight: tab ? tab.getBoundingClientRect().height : 0,
          itemHeight: item ? item.getBoundingClientRect().height : 0,
        };
      });
      expect(mCompact360.overflowX).toBeLessThanOrEqual(2);
      expect(mCompact360.cardBottom).toBeLessThanOrEqual(640);
      expect(mCompact360.kbdHintDisplay).toBe('none');
      expect(mCompact360.tabHeight).toBeLessThan(38);

      // Select doc1 from mobile Quick Switcher -> returns to list -> re-select ALREADY-OPEN doc1 -> M25 URL syncs
      await mPage.locator('#tt-command-palette-input').fill('M50 銀河鉄道');
      await expect(mPalette.locator('#tt-palette-opt-0')).toContainText('M50 銀河鉄道の夜');
      await mPalette.locator('#tt-palette-opt-0 .tt-command-palette-item').click();
      await expect(mPalette).toHaveCount(0);
      await expect(mPage.locator('.cm-content')).toBeVisible();
      await expect.poll(() => new URL(mPage.url()).pathname).toMatch(new RegExp(`/documents/${doc1.id}$`));

      await mPage.locator('.tt-editor-toolbar').getByRole('button', { name: '一覧へ' }).click();
      await expect(mPage.locator('.tt-pane-list')).toBeVisible();
      await expect.poll(() => new URL(mPage.url()).pathname).not.toContain(doc1.id);
      await mPage.locator('.tt-list-quick-switcher-btn').click();
      await expect(mPalette).toBeVisible();
      await expect(mPalette.locator('#tt-palette-opt-0')).toContainText('M50 銀河鉄道の夜');
      await expect(mPalette.locator('#tt-palette-opt-0 .tt-palette-badge-current')).toBeVisible();
      await mPalette.locator('#tt-palette-opt-0 .tt-command-palette-item').click();
      await expect(mPalette).toHaveCount(0);
      await expect(mPage.locator('.tt-pane-editor')).toBeVisible();
      await expect.poll(() => new URL(mPage.url()).pathname).toMatch(new RegExp(`/documents/${doc1.id}$`));

      // Standard density on 360x640 touch retains >= 44px touch targets on tabs & options
      await setDensity(mPage, '標準');
      await mPage.locator('.tt-header').getByRole('button', { name: 'メニュー' }).click();
      await mPage.locator('.tt-header .tt-overflow-panel.tt-overflow-open .tt-quick-switcher-trigger-btn').click();
      await expect(mPalette).toBeVisible();
      const mStandard360 = await mPage.evaluate(() => {
        const tab = document.querySelector('.tt-palette-tab');
        const item = document.querySelector('.tt-command-palette-item');
        return {
          tabHeight: tab ? tab.getBoundingClientRect().height : 0,
          itemHeight: item ? item.getBoundingClientRect().height : 0,
        };
      });
      expect(mStandard360.tabHeight).toBeGreaterThanOrEqual(44);
      expect(mStandard360.itemHeight).toBeGreaterThanOrEqual(44);
      await mPalette.getByRole('button', { name: '閉じる' }).click();
      await expect(mPalette).toHaveCount(0);

      // Restore auto density & verify ultra-narrow 320x568 zero horizontal overflow in both modes
      await setDensity(mPage, '自動');
      await mPage.setViewportSize({ width: 320, height: 568 });
      await mPage.waitForTimeout(200);
      await mPage.locator('.tt-header').getByRole('button', { name: 'メニュー' }).click();
      await mPage.locator('.tt-header .tt-overflow-panel.tt-overflow-open .tt-header-palette-btn').click();
      await expect(mPalette).toBeVisible();
      const mCmd320 = await mPage.evaluate(() => {
        const card = document.querySelector('.tt-command-palette');
        return {
          overflowX: card ? card.scrollWidth - card.clientWidth : 999,
          cardRight: card ? card.getBoundingClientRect().right : 999,
        };
      });
      expect(mCmd320.overflowX).toBeLessThanOrEqual(2);
      expect(mCmd320.cardRight).toBeLessThanOrEqual(320);

      await mPalette.getByRole('tab', { name: '文書切替' }).click();
      const mQuick320 = await mPage.evaluate(() => {
        const card = document.querySelector('.tt-command-palette');
        return {
          overflowX: card ? card.scrollWidth - card.clientWidth : 999,
          cardRight: card ? card.getBoundingClientRect().right : 999,
        };
      });
      expect(mQuick320.overflowX).toBeLessThanOrEqual(2);
      expect(mQuick320.cardRight).toBeLessThanOrEqual(320);
      await mPalette.getByRole('button', { name: '閉じる' }).click();

      expect(mErrors.pageErrors).toEqual([]);
      expect(mErrors.consoleErrors).toEqual([]);
    } finally {
      await desktopCtx.setOffline(false).catch(() => {});
      await desktopCtx.close().catch(() => {});
      await mobileCtx.close().catch(() => {});
      if (auth?.creds) {
        try {
          const cleanupApi = new LiveApiClient();
          await cleanupApi.login(auth.creds.username, auth.creds.password);
          await cleanupApi.restoreUserPreferences(origPrefs).catch(() => {});
          for (const docId of createdIds) {
            await cleanupApi.softDeleteDocument(docId).catch(() => {});
            await cleanupApi.permanentDeleteDocument(docId).catch(() => {});
          }
        } catch {
          // best-effort cleanup
        }
      }
    }
  });
});
