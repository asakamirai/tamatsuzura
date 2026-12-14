import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
} from '../helpers/live.mjs';

async function openDisplayBar(page, { menuName = 'メニュー', displayName = '表示' } = {}) {
  const bar = page.locator('.tt-display-settings-bar');
  if (await bar.isVisible().catch(() => false)) {
    return bar;
  }
  const header = page.locator('.tt-header');
  const directDisplay = header.getByRole('button', { name: displayName, exact: true });
  if (await directDisplay.isVisible().catch(() => false)) {
    await directDisplay.click();
  } else {
    const listDockMenu = page.locator('.tt-list-bottom-dock').getByRole('button', { name: menuName });
    if (await listDockMenu.isVisible().catch(() => false)) {
      await listDockMenu.click();
      await page.locator('.tt-list-bottom-dock .tt-overflow-panel.tt-overflow-open')
        .getByRole('button', { name: displayName, exact: true })
        .click();
    } else {
      await header.getByRole('button', { name: menuName }).click();
      await header.locator('.tt-overflow-panel.tt-overflow-open')
        .getByRole('button', { name: displayName, exact: true })
        .click();
    }
  }
  await expect(bar).toBeVisible({ timeout: 10_000 });
  return bar;
}

test.describe('MT-95..MT-97: Mobile UX, Sepia / High-Contrast Themes + XL Font, and JA/EN i18n (M70)', () => {
  test('verifies M70 Phase 1-3 across desktop, touch mobile (360x640), and fresh en-US browser contexts', async ({ browser }) => {
    test.setTimeout(240_000);
    const api = new LiveApiClient();
    const runTag = Date.now().toString(36);
    const createdDocIds = [];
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
    const enFreshCtx = await browser.newContext({
      viewport: { width: 1280, height: 860 },
      locale: 'en-US',
      ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
      extraHTTPHeaders: {
        ...getExtraHeaders(),
        'Accept-Language': 'en-US,en;q=0.9',
      },
    });

    try {
      // ------------------------------------------------------------------
      // 0. Fresh unauthenticated en-US context auto-boots in English (M70 Phase 3)
      // ------------------------------------------------------------------
      const enPage = await enFreshCtx.newPage();
      const enErrors = attachErrorCollectors(enPage);
      await openApp(enPage);
      await expect(enPage.locator('html')).toHaveAttribute('lang', 'en', { timeout: 15_000 });
      await expect(enPage.locator('html')).toHaveAttribute('data-locale', 'auto');
      await expect(enPage.locator('.tt-auth-card')).toBeVisible({ timeout: 15_000 });
      await expect(enPage.locator('.tt-auth-card')).toContainText('Sign in');
      await expect(enPage.locator('.tt-auth-card')).toContainText('Sign up');
      expect(enErrors.pageErrors, `en-US page errors: ${enErrors.pageErrors.join('\n')}`).toEqual([]);
      expect(enErrors.consoleErrors, `en-US console errors: ${enErrors.consoleErrors.join('\n')}`).toEqual([]);

      // ------------------------------------------------------------------
      // 1. Desktop ja-JP: Login, create doc with TOC + Footnote + WikiLink,
      //    test M70 Phase 2 (Sepia / High-Contrast / XL font) & Phase 3 (EN toggle + reload)
      // ------------------------------------------------------------------
      const page = await desktopCtx.newPage();
      const errors = attachErrorCollectors(page);
      await openApp(page);
      const auth = await loginOrRegisterShared(page, api, 'm70');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);
      origPrefs = await api.resetDisplayPreferencesToDefault();

      const docTitle = `M70検証文書 ${runTag}`;
      const doc = await api.createDocument({
        title: docTitle,
        body: [
          '---',
          'title: M70 Test',
          '---',
          '',
          '[TOC]',
          '',
          '# Section One',
          '',
          'See [[Missing Reference]] and footnote[^1].',
          '',
          '[^1]: Footnote body text.',
        ].join('\n'),
        format: 'markdown',
        folder: `m70-${runTag}`,
      });
      createdDocIds.push(doc.id);

      await page.goto(new URL(`/documents/${doc.id}`, page.url()).toString(), { waitUntil: 'domcontentloaded' });
      await expect(page.locator('.cm-content')).toBeVisible({ timeout: 15_000 });

      // Phase 2: Switch to Sepia theme + XL font size (20px) and verify theme-color & CSS font size
      const displayBar = await openDisplayBar(page);
      await displayBar.getByRole('group', { name: 'テーマ' }).getByRole('button', { name: 'セピア', exact: true }).click();
      await expect(page.locator('html')).toHaveAttribute('data-theme', 'sepia');
      await expect(page.locator('meta[name="theme-color"]')).toHaveAttribute('content', '#7a4419');

      await displayBar.getByRole('group', { name: '文字サイズ' }).getByRole('button', { name: 'XL', exact: true }).click();
      await expect(page.locator('html')).toHaveAttribute('data-font-size', 'xlarge');
      const xlFontPx = await page.evaluate(() => {
        const cm = document.querySelector('.cm-editor');
        return cm ? Number.parseFloat(getComputedStyle(cm).fontSize) : 0;
      });
      expect(xlFontPx, 'XL editor font size should be 20px').toBeGreaterThanOrEqual(19.5);

      // Switch to High-Contrast theme
      await displayBar.getByRole('group', { name: 'テーマ' }).getByRole('button', { name: 'ハイコントラスト', exact: true }).click();
      await expect(page.locator('html')).toHaveAttribute('data-theme', 'high-contrast');
      await expect(page.locator('meta[name="theme-color"]')).toHaveAttribute('content', '#000000');

      // Phase 3: Switch UI language live to English and verify chrome + Markdown preview TOC/Footnotes/WikiLink
      await displayBar.getByRole('group', { name: '言語' }).getByRole('button', { name: 'English', exact: true }).click();
      await expect(page.locator('html')).toHaveAttribute('lang', 'en');
      await expect(page.locator('html')).toHaveAttribute('data-locale', 'en');
      await expect(displayBar).toContainText('Language');
      await expect(displayBar).toContainText('High Contrast');
      await expect(page.locator('.tt-header')).toContainText('Sign out');

      // Switch to Split view so Markdown preview renders TOC, Footnotes, and unresolved WikiLink in English
      await page.locator('.tt-editor-toolbar').getByRole('tab', { name: 'Split', exact: true }).click();
      const preview = page.locator('.tt-md-preview');
      await expect(preview).toBeVisible({ timeout: 10_000 });
      await expect(preview.locator('.tt-md-toc')).toHaveAttribute('aria-label', 'Table of Contents');
      await expect(preview.locator('.tt-md-footnotes')).toHaveAttribute('aria-label', 'Footnotes');
      await expect(preview.locator('.tt-md-fn-backref')).toHaveAttribute('aria-label', 'Back to footnote reference');
      await expect(preview.locator('.tt-md-wikilink-unresolved')).toHaveAttribute('title', /Unmatched document link:/);

      // Reload and verify High-Contrast + XL + English persist cleanly
      await page.reload({ waitUntil: 'domcontentloaded' });
      await expect(page.locator('.cm-content')).toBeVisible({ timeout: 15_000 });
      await expect(page.locator('html')).toHaveAttribute('data-theme', 'high-contrast');
      await expect(page.locator('html')).toHaveAttribute('data-font-size', 'xlarge');
      await expect(page.locator('html')).toHaveAttribute('lang', 'en');
      await expect(page.locator('html')).toHaveAttribute('data-locale', 'en');
      await expect(page.locator('.tt-header')).toContainText('Sign out');

      // Restore theme=Auto, font=M, language=Auto so mobile ja-JP checks start in Japanese
      const enBar = await openDisplayBar(page, { menuName: 'Menu', displayName: 'Display' });
      await enBar.getByRole('group', { name: 'Theme' }).getByRole('button', { name: 'Auto', exact: true }).click();
      await enBar.getByRole('group', { name: 'Font size' }).getByRole('button', { name: 'M', exact: true }).click();
      await enBar.getByRole('group', { name: 'Language' }).getByRole('button', { name: 'Auto', exact: true }).click();
      await expect(page.locator('html')).toHaveAttribute('lang', 'ja');
      await expect(page.locator('html')).toHaveAttribute('data-theme', 'system');
      // Allow debounced/synced display preference PUT to flush before mobile context opens
      await page.waitForTimeout(800);

      expect(errors.pageErrors, `Desktop page errors: ${errors.pageErrors.join('\n')}`).toEqual([]);
      expect(errors.consoleErrors, `Desktop console errors: ${errors.consoleErrors.join('\n')}`).toEqual([]);

      // ------------------------------------------------------------------
      // 2. Touch Mobile (360x640): M70 Phase 1
      //    - List bottom dock (bottom-right & bottom-left mirroring)
      //    - Structured overflow menu with group headings
      //    - Mobile advanced display bottom sheet
      //    - Keyboard accessory quick Preview & Search buttons
      //    - Touch modal no-autofocus suppression
      // ------------------------------------------------------------------
      const mPage = await mobileCtx.newPage();
      const mErrors = attachErrorCollectors(mPage);
      await openApp(mPage);
      await loginOrRegisterShared(mPage, api, 'm70', auth.creds);

      // Open Display bar and verify mobile Advanced settings bottom sheet opens & closes cleanly
      const mBar = await openDisplayBar(mPage);
      const advToggle = mBar.getByRole('button', { name: /詳細設定/ });
      await expect(advToggle).toBeVisible({ timeout: 10_000 });
      await advToggle.click();
      const sheetHeader = mPage.locator('.tt-display-advanced-sheet-header');
      await expect(sheetHeader).toBeVisible({ timeout: 10_000 });
      await mPage.locator('.tt-display-advanced-sheet-close').click();
      await expect(sheetHeader).toBeHidden();

      // Enable Bottom-Right mobile toolbar position from Display bar
      await mBar.getByRole('group', { name: '操作バー' }).getByRole('button', { name: '下部（右手）', exact: true }).click();
      await expect(mPage.locator('html')).toHaveAttribute('data-mobile-toolbar', 'bottom-right');

      // List bottom dock appears with thumb group on right of nav group and zero horizontal overflow
      const listDock = mPage.locator('.tt-list-bottom-dock');
      await expect(listDock).toBeVisible({ timeout: 10_000 });
      const rightBoxes = await mPage.evaluate(() => {
        const nav = document.querySelector('.tt-list-bottom-group-nav')?.getBoundingClientRect();
        const thumb = document.querySelector('.tt-list-bottom-group-thumb')?.getBoundingClientRect();
        const overflowX = Math.max(0, document.documentElement.scrollWidth - window.innerWidth);
        return { navX: nav ? nav.x : -1, thumbX: thumb ? thumb.x : -1, overflowX };
      });
      expect(rightBoxes.overflowX, 'Mobile list bottom-right must have zero horizontal overflow').toBe(0);
      expect(rightBoxes.thumbX, 'Bottom-right thumb group must sit right of nav group').toBeGreaterThan(rightBoxes.navX);

      // Switch to Bottom-Left and verify mirror layout (thumb group on left of nav group)
      await mBar.getByRole('group', { name: '操作バー' }).getByRole('button', { name: '下部（左手）', exact: true }).click();
      await expect(mPage.locator('html')).toHaveAttribute('data-mobile-toolbar', 'bottom-left');
      const leftBoxes = await mPage.evaluate(() => {
        const nav = document.querySelector('.tt-list-bottom-group-nav')?.getBoundingClientRect();
        const thumb = document.querySelector('.tt-list-bottom-group-thumb')?.getBoundingClientRect();
        return { navX: nav ? nav.x : -1, thumbX: thumb ? thumb.x : -1 };
      });
      expect(leftBoxes.thumbX, 'Bottom-left thumb group must sit left of nav group').toBeLessThan(leftBoxes.navX);

      // Open our test document on mobile
      await mPage.goto(new URL(`/documents/${doc.id}`, mPage.url()).toString(), { waitUntil: 'domcontentloaded' });
      await expect(mPage.locator('.cm-content')).toBeVisible({ timeout: 15_000 });

      // Structured editor overflow menu contains category headings
      await mPage.locator('.tt-editor-toolbar').getByRole('button', { name: 'その他' }).click();
      const openOverflow = mPage.locator('.tt-editor-toolbar .tt-overflow-panel.tt-overflow-open');
      await expect(openOverflow).toBeVisible({ timeout: 10_000 });
      const groupHeadingCount = await openOverflow.locator('.tt-overflow-group-heading').count();
      expect(groupHeadingCount, 'Structured editor overflow menu should render category headings').toBeGreaterThanOrEqual(3);

      // Open Command Palette from overflow menu on touch device -> input must NOT auto-focus
      await openOverflow.getByRole('button', { name: /コマンド/ }).click();
      const paletteInput = mPage.locator('#tt-command-palette-input');
      await expect(paletteInput).toBeVisible({ timeout: 10_000 });
      await mPage.waitForTimeout(250);
      const isPaletteFocusedOnTouch = await mPage.evaluate(() => document.activeElement?.id === 'tt-command-palette-input');
      expect(isPaletteFocusedOnTouch, 'Touch viewport without hardware keyboard must suppress palette input autofocus').toBe(false);
      await mPage.locator('[data-modal-close="true"]').first().click();
      await expect(paletteInput).toBeHidden();

      // Verify keyboard accessory bar contains quick Search & Preview buttons (DOM presence + clickability when visible)
      await expect(mPage.locator('.tt-kb-search-btn')).toHaveCount(1);
      await expect(mPage.locator('.tt-kb-preview-btn')).toHaveCount(1);

      expect(mErrors.pageErrors, `Mobile page errors: ${mErrors.pageErrors.join('\n')}`).toEqual([]);
      expect(mErrors.consoleErrors, `Mobile console errors: ${mErrors.consoleErrors.join('\n')}`).toEqual([]);
    } finally {
      for (const id of createdDocIds) {
        await api.softDeleteDocument(id).catch(() => {});
        await api.permanentDeleteDocument(id).catch(() => {});
      }
      if (origPrefs) {
        await api.restoreUserPreferences(origPrefs).catch(() => {});
      }
      await desktopCtx.close().catch(() => {});
      await mobileCtx.close().catch(() => {});
      await enFreshCtx.close().catch(() => {});
    }
  });
});
