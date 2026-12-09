import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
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

async function setTheme(page, label) {
  await openDisplaySettingsOnViewport(page);
  await page
    .locator('.tt-display-settings-bar')
    .getByLabel('テーマ', { exact: true })
    .getByRole('button', { name: label, exact: true })
    .click();
  await page.waitForTimeout(150);
  await closeDisplaySettingsOnViewport(page);
}

test.describe('MT-72: Sidebar Pin Icon, Deduplicated Pin Indicator & Row Action Menu (M60)', () => {
  test('verifies inline SVG pin/menu icons, right-aligned row menu, pinned-only left-of-menu toggle, Quick Switcher badge, Escape/outside close, upward fallback, and 360px/320px compact vs 44px standard', async ({
    browser,
  }) => {
    test.setTimeout(150_000);
    const api = new LiveApiClient();
    const runTag = `m60e2e-${Date.now().toString(36)}`;
    let auth = null;
    let origPrefs = null;

    const desktopCtx = await browser.newContext({
      viewport: { width: 1280, height: 800 },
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
      auth = await loginOrRegisterShared(page, api, 'm60');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);
      origPrefs = await api.captureUserPreferencesForRestore();

      const doc1 = await api.createDocument({
        title: `AAA M60 文書1 ${runTag}`,
        body: '# 文書1\n本文1',
        format: 'markdown',
        tags: [runTag],
      });
      const doc2 = await api.createDocument({
        title: `BBB M60 文書2 ${runTag}`,
        body: '# 文書2\n本文2',
        format: 'markdown',
        tags: [runTag],
      });
      const doc3 = await api.createDocument({
        title: `CCC M60 文書3 ${runTag}`,
        body: '# 文書3\n本文3',
        format: 'markdown',
        tags: [runTag],
      });

      await openApp(page);
      const desktopFilterToggle = page.locator('.tt-filter-toggle-btn');
      if ((await desktopFilterToggle.getAttribute('aria-expanded')) === 'false') {
        await desktopFilterToggle.click();
      }
      await page.locator('.tt-filter-selects select[aria-label="タグ"]').selectOption(runTag);
      await page.locator('.tt-filter-selects select[aria-label="並び順"]').selectOption('title_asc');
      await desktopFilterToggle.click();
      await expect
        .poll(async () => page.locator('.tt-doc-item .tt-doc-title').allTextContents())
        .toEqual([doc1.title, doc2.title, doc3.title]);

      // 1. Unpinned active row: right-aligned "..." icon only (no pin icon, no redundant badge, slimmer horizontal card)
      const row3 = page.locator('.tt-doc-item', { hasText: doc3.title });
      await expect(row3.locator('.tt-doc-pin-badge')).toHaveCount(0);
      await expect(row3.locator('.tt-doc-pin-btn')).toHaveCount(0);
      await expect(row3.locator('.tt-doc-row-menu-btn')).toBeVisible();

      const unpinnedLayout = await row3.evaluate((li) => {
        const selectBtn = li.querySelector('.tt-doc-select-btn');
        const menuBtn = li.querySelector('.tt-doc-row-menu-btn');
        const svg = menuBtn ? menuBtn.querySelector('svg') : null;
        const liRect = li.getBoundingClientRect();
        const selRect = selectBtn ? selectBtn.getBoundingClientRect() : null;
        const btnRect = menuBtn ? menuBtn.getBoundingClientRect() : null;
        const svgRect = svg ? svg.getBoundingClientRect() : null;
        return {
          liHeight: liRect.height,
          btnRightOfContent: selRect && btnRect ? btnRect.left >= selRect.right - 2 : false,
          svgNs: svg ? svg.namespaceURI : '',
          svgWidth: svgRect ? svgRect.width : 0,
          svgHeight: svgRect ? svgRect.height : 0,
        };
      });
      expect(unpinnedLayout.btnRightOfContent).toBe(true);
      expect(unpinnedLayout.liHeight).toBeLessThan(95);
      expect(unpinnedLayout.svgNs).toBe('http://www.w3.org/2000/svg');
      expect(unpinnedLayout.svgWidth).toBeGreaterThan(8);
      expect(unpinnedLayout.svgHeight).toBeGreaterThan(8);

      // 2. Trailing row (#3 of 3) opens menu upward (.tt-doc-row-menu-up) without clipping, Escape closes & restores focus
      const row3MenuBtn = row3.locator('.tt-doc-row-menu-btn');
      await row3MenuBtn.click();
      const row3MenuPanel = row3.locator('.tt-doc-row-menu-panel.tt-doc-row-menu-open');
      await expect(row3MenuPanel).toBeVisible();
      await expect(row3MenuPanel).toHaveClass(/tt-doc-row-menu-up/);
      await expect(row3.locator('.tt-doc-row-menu-pin-btn')).toHaveAttribute('role', 'menuitem');
      await expect(row3.locator('.tt-doc-row-menu-pin-btn')).not.toHaveAttribute('aria-pressed');

      const panelBounds = await page.evaluate(() => {
        const wrap = document.querySelector('.tt-doc-list-wrap');
        const panel = document.querySelector('.tt-doc-row-menu-panel.tt-doc-row-menu-open');
        const wRect = wrap.getBoundingClientRect();
        const pRect = panel.getBoundingClientRect();
        return {
          topWithinWrap: pRect.top >= wRect.top - 2,
          bottomWithinWrap: pRect.bottom <= wRect.bottom + 2,
        };
      });
      expect(panelBounds.topWithinWrap).toBe(true);
      expect(panelBounds.bottomWithinWrap).toBe(true);

      await page.keyboard.press('Escape');
      await expect(row3MenuPanel).toHaveCount(0);
      await expect(row3MenuBtn).toBeFocused();

      // Middle row (#2 of 3) opens downward (NOT upward) so top is never clipped
      const row2 = page.locator('.tt-doc-item', { hasText: doc2.title });
      await row2.locator('.tt-doc-row-menu-btn').click();
      await expect(row2.locator('.tt-doc-row-menu-panel')).toBeVisible();
      await expect(row2.locator('.tt-doc-row-menu-panel')).not.toHaveClass(/tt-doc-row-menu-up/);
      // Clicking backdrop (without force:true to validate real hit-testing) closes menu
      await page.locator('.tt-doc-row-menu-backdrop').click({ position: { x: 10, y: 10 } });
      await expect(page.locator('.tt-doc-row-menu-panel')).toHaveCount(0);

      // 3. Pin doc3 via "..." menu -> left border + filled pin icon LEFT of "...", zero redundant .tt-doc-pin-badge
      await row3MenuBtn.click();
      await row3.locator('.tt-doc-row-menu-pin-btn').click();
      await expect(page.locator('.tt-doc-row-menu-panel')).toHaveCount(0);
      await expect(page.locator('.tt-toast')).toContainText('ピン留めしました');
      await expect
        .poll(async () => page.locator('.tt-doc-item .tt-doc-title').allTextContents())
        .toEqual([doc3.title, doc1.title, doc2.title]);

      const pinnedRow3 = page.locator('.tt-doc-item', { hasText: doc3.title });
      await expect(pinnedRow3).toHaveClass(/tt-doc-item-pinned/);
      await expect(pinnedRow3.locator('.tt-doc-pin-badge')).toHaveCount(0);
      await expect(pinnedRow3.locator('.tt-doc-pin-btn-active')).toBeVisible();
      await expect(pinnedRow3.locator('.tt-doc-pin-btn-active')).toHaveAttribute('aria-pressed', 'true');

      const pinGeom = await pinnedRow3.evaluate((li) => {
        const pinBtn = li.querySelector('.tt-doc-pin-btn-active');
        const menuBtn = li.querySelector('.tt-doc-row-menu-btn');
        const pinSvg = pinBtn ? pinBtn.querySelector('svg') : null;
        const pinRect = pinBtn ? pinBtn.getBoundingClientRect() : null;
        const menuRect = menuBtn ? menuBtn.getBoundingClientRect() : null;
        return {
          pinLeftOfMenu: pinRect && menuRect ? pinRect.right <= menuRect.left + 1 : false,
          pinSvgNs: pinSvg ? pinSvg.namespaceURI : '',
          pinSvgWidth: pinSvg ? pinSvg.getBoundingClientRect().width : 0,
        };
      });
      expect(pinGeom.pinLeftOfMenu).toBe(true);
      expect(pinGeom.pinSvgNs).toBe('http://www.w3.org/2000/svg');
      expect(pinGeom.pinSvgWidth).toBeGreaterThan(8);

      // 4. Quick Switcher still shows the pinned badge (with inline SVG pin icon) since it has no toggle button
      await page.locator('.tt-list-quick-switcher-btn').click();
      const quickPinnedBadge = page.locator('.tt-command-palette-item', { hasText: doc3.title }).locator('.tt-palette-badge-pinned');
      await expect(quickPinnedBadge).toBeVisible();
      await expect(quickPinnedBadge).toContainText('ピン留め');
      await expect(quickPinnedBadge.locator('svg')).toHaveCount(1);
      await page.keyboard.press('Escape');
      await expect(page.locator('.tt-command-palette')).toHaveCount(0);

      // 5. Open doc3 -> editor toolbar pin button has SVG pin icon + label; direct 1-click unpin via sidebar pin icon works
      await pinnedRow3.locator('.tt-doc-select-btn').click();
      await page.locator('.cm-content').waitFor({ state: 'visible' });
      const toolbarPinBtn = page.locator('.tt-toolbar-pin-btn');
      await expect(toolbarPinBtn).toHaveAttribute('aria-pressed', 'true');
      await expect(toolbarPinBtn.locator('svg')).toHaveCount(1);

      await pinnedRow3.locator('.tt-doc-pin-btn-active').click();
      await expect(page.locator('.tt-toast')).toContainText('ピン留めを解除しました');
      await expect(pinnedRow3).not.toHaveClass(/tt-doc-item-pinned/);
      await expect(pinnedRow3.locator('.tt-doc-pin-btn')).toHaveCount(0);
      await expect
        .poll(async () => page.locator('.tt-doc-item .tt-doc-title').allTextContents())
        .toEqual([doc1.title, doc2.title, doc3.title]);

      // Pin doc1 via "..." menu, verify menu-based unpin ("ピン解除" + active style), then re-pin for mobile verification
      const row1 = page.locator('.tt-doc-item', { hasText: doc1.title });
      await row1.locator('.tt-doc-row-menu-btn').click();
      await row1.locator('.tt-doc-row-menu-pin-btn').click();
      await expect(row1.locator('.tt-doc-pin-btn-active')).toBeVisible();

      await row1.locator('.tt-doc-row-menu-btn').click();
      const row1MenuPin = row1.locator('.tt-doc-row-menu-pin-btn');
      await expect(row1MenuPin).toHaveClass(/tt-doc-row-menu-pin-active/);
      await expect(row1MenuPin).toContainText('ピン解除');
      await row1MenuPin.click();
      await expect(page.locator('.tt-doc-row-menu-panel')).toHaveCount(0);
      await expect(row1.locator('.tt-doc-pin-btn')).toHaveCount(0);

      await row1.locator('.tt-doc-row-menu-btn').click();
      await row1.locator('.tt-doc-row-menu-pin-btn').click();
      await expect(row1.locator('.tt-doc-pin-btn-active')).toBeVisible();

      await row2.locator('.tt-doc-row-menu-btn').click();
      await row2.locator('.tt-doc-dup-btn').click();
      await expect(page.locator('.tt-toast')).toContainText('文書を複製しました');
      await expect(page.locator('.tt-title-input')).toHaveValue(`${doc2.title} のコピー`);

      // Dark mode verification on desktop (check data-theme="dark", menu background/shadow, and clean Escape close)
      await setTheme(page, 'ダーク');
      await expect(page.locator('html')).toHaveAttribute('data-theme', 'dark');
      await row1.locator('.tt-doc-row-menu-btn').click();
      const darkPanel = row1.locator('.tt-doc-row-menu-panel');
      await expect(darkPanel).toBeVisible();
      const darkStyles = await darkPanel.evaluate((el) => {
        const cs = window.getComputedStyle(el);
        return { bg: cs.backgroundColor, shadow: cs.boxShadow };
      });
      expect(darkStyles.bg).not.toBe('rgb(255, 255, 255)');
      expect(darkStyles.shadow).toContain('0.48');
      await page.keyboard.press('Escape');
      await expect(page.locator('.tt-doc-row-menu-panel')).toHaveCount(0);
      await setTheme(page, '自動');

      expect(errors.pageErrors).toEqual([]);
      expect(errors.consoleErrors).toEqual([]);

      // 6. Mobile 360x640 & 320x568: compact (<40px, zero overflow) vs Standard (>=44px touch targets)
      const mPage = await mobileCtx.newPage();
      const mErrors = attachErrorCollectors(mPage);
      await openApp(mPage);
      await loginOrRegisterShared(mPage, api, 'm60');
      await openApp(mPage);
      await expect(mPage.locator('.tt-doc-list')).toContainText(doc1.title);

      for (const vp of [
        { width: 360, height: 640 },
        { width: 320, height: 568 },
      ]) {
        await mPage.setViewportSize(vp);
        await mPage.waitForTimeout(150);
        const mRow1 = mPage.locator('.tt-doc-item', { hasText: doc1.title }).first();
        await mRow1.locator('.tt-doc-row-menu-btn').click();
        await expect(mRow1.locator('.tt-doc-row-menu-panel')).toBeVisible();
        const mCompact = await mRow1.evaluate((li) => {
          const sidebar = document.querySelector('.tt-sidebar');
          const pinBtn = li.querySelector('.tt-doc-pin-btn-active');
          const menuBtn = li.querySelector('.tt-doc-row-menu-btn-open');
          const menuItem = li.querySelector('.tt-doc-row-menu-item');
          return {
            sidebarOverflowX: sidebar ? sidebar.scrollWidth - sidebar.clientWidth : 999,
            pinH: pinBtn ? pinBtn.getBoundingClientRect().height : 0,
            menuH: menuBtn ? menuBtn.getBoundingClientRect().height : 0,
            itemH: menuItem ? menuItem.getBoundingClientRect().height : 0,
          };
        });
        expect(mCompact.sidebarOverflowX).toBeLessThanOrEqual(2);
        expect(mCompact.pinH).toBeGreaterThan(0);
        expect(mCompact.pinH).toBeLessThan(40);
        expect(mCompact.menuH).toBeGreaterThan(0);
        expect(mCompact.menuH).toBeLessThan(40);
        expect(mCompact.itemH).toBeGreaterThan(0);
        expect(mCompact.itemH).toBeLessThan(40);
        await mPage.keyboard.press('Escape');
        await expect(mPage.locator('.tt-doc-row-menu-panel')).toHaveCount(0);
      }

      // Switch to Standard density on 360x640 -> >= 44px touch targets on pin icon, menu icon, and menu items
      await mPage.setViewportSize({ width: 360, height: 640 });
      await setDensity(mPage, '標準');
      const mRow1Std = mPage.locator('.tt-doc-item', { hasText: doc1.title }).first();
      await mRow1Std.locator('.tt-doc-row-menu-btn').click();
      await expect(mRow1Std.locator('.tt-doc-row-menu-panel')).toBeVisible();
      const mStd = await mRow1Std.evaluate((li) => {
        const sidebar = document.querySelector('.tt-sidebar');
        const pinBtn = li.querySelector('.tt-doc-pin-btn-active');
        const menuBtn = li.querySelector('.tt-doc-row-menu-btn-open');
        const menuItem = li.querySelector('.tt-doc-row-menu-item');
        return {
          sidebarOverflowX: sidebar ? sidebar.scrollWidth - sidebar.clientWidth : 999,
          pinH: pinBtn ? pinBtn.getBoundingClientRect().height : 0,
          menuH: menuBtn ? menuBtn.getBoundingClientRect().height : 0,
          itemH: menuItem ? menuItem.getBoundingClientRect().height : 0,
        };
      });
      expect(mStd.sidebarOverflowX).toBeLessThanOrEqual(2);
      expect(mStd.pinH).toBeGreaterThanOrEqual(44);
      expect(mStd.menuH).toBeGreaterThanOrEqual(44);
      expect(mStd.itemH).toBeGreaterThanOrEqual(44);
      await mPage.keyboard.press('Escape');
      await expect(mPage.locator('.tt-doc-row-menu-panel')).toHaveCount(0);

      await setDensity(mPage, '自動');

      expect(mErrors.pageErrors).toEqual([]);
      expect(mErrors.consoleErrors).toEqual([]);
    } finally {
      if (auth && auth.creds) {
        await api.login(auth.creds.username, auth.creds.password).catch(() => {});
        if (origPrefs) {
          await api.restoreUserPreferences(origPrefs).catch(() => {});
        }
        const data = await api
          .listDocuments(`status=all&tag=${encodeURIComponent(runTag)}&limit=100`)
          .catch(() => null);
        if (data && Array.isArray(data.documents)) {
          for (const d of data.documents) {
            if (!d.deleted_at) {
              await api.softDeleteDocument(d.id).catch(() => {});
            }
            await api.permanentDeleteDocument(d.id).catch(() => {});
          }
        }
      }
      await desktopCtx.close();
      await mobileCtx.close();
    }
  });
});
