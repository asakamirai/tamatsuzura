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

async function measureSidebarMetrics(page, targetDocId = null) {
  return await page.evaluate((docId) => {
    const sidebar = document.querySelector('.tt-sidebar');
    const listWrap = document.querySelector('.tt-doc-list-wrap');
    const searchForm = document.querySelector('.tt-search-form');
    const filterSelects = document.querySelector('.tt-filter-selects');
    const segBtn = document.querySelector('.tt-sidebar .tt-segmented .tt-seg-btn');
    const searchBtn = document.querySelector('.tt-sidebar .tt-search-submit-btn');
    const bulkBtn = document.querySelector('.tt-sidebar .tt-list-header .tt-btn-xs');
    const firstCard =
      (docId && document.querySelector(`.tt-sidebar .tt-doc-select-btn[href$="/documents/${docId}"]`)) ||
      document.querySelector('.tt-sidebar .tt-doc-select-btn');

    const sidebarRect = sidebar ? sidebar.getBoundingClientRect() : null;
    const listWrapRect = listWrap ? listWrap.getBoundingClientRect() : null;
    const searchFormRect = searchForm ? searchForm.getBoundingClientRect() : null;

    return {
      viewportWidth: window.innerWidth,
      densityAttr: document.documentElement.dataset.layoutDensity || '',
      sidebarOverflowX: sidebar ? sidebar.scrollWidth - sidebar.clientWidth : 0,
      searchFormOverflowX: searchForm ? searchForm.scrollWidth - searchForm.clientWidth : 0,
      searchFormHeight: searchFormRect ? searchFormRect.height : 0,
      filterSelectsOverflowX: filterSelects ? filterSelects.scrollWidth - filterSelects.clientWidth : 0,
      chromeHeight: sidebarRect && listWrapRect ? listWrapRect.top - sidebarRect.top : 0,
      segBtnHeight: segBtn ? segBtn.getBoundingClientRect().height : 0,
      searchBtnHeight: searchBtn ? searchBtn.getBoundingClientRect().height : 0,
      bulkBtnHeight: bulkBtn ? bulkBtn.getBoundingClientRect().height : 0,
      firstCardHeight: firstCard ? firstCard.getBoundingClientRect().height : 0,
    };
  }, targetDocId);
}

test.describe('MT-53: Document List Sidebar Compact Display & Collapsible Filters (M39)', () => {
  test('compact sidebar on 360px/320px touch viewport, filter collapse with active count badge, trash compression, standard 44px retention, and desktop consistency', async ({
    browser,
  }) => {
    const api = new LiveApiClient();

    let authUser = null;
    let origPrefs = null;
    let activeDocId = null;
    let trashDocId = null;

    try {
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
        const { creds: user } = await loginOrRegisterShared(page, api, 'm39');
        if (!user) {
          test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
          return;
        }
        authUser = user;

        // Seed an active document with folder/tag and a trashed document via API.
        await api.login(user.username, user.password);
        origPrefs = await api.captureUserPreferencesForRestore();
        const activeDoc = await api.createDocument({
          title: '00-M39 通常一覧テスト文書',
          body: '# 見出し\n一覧コンパクト表示の検証本文',
          format: 'markdown',
          folder: 'work/notes',
          tags: ['重要', 'メモ'],
        });
        activeDocId = activeDoc.id;

        const trashDoc = await api.createDocument({
          title: 'M39 ゴミ箱テスト文書',
          body: 'ゴミ箱一覧コンパクト表示の検証本文',
          format: 'plain_text',
        });
        trashDocId = trashDoc.id;
        await api.softDeleteDocument(trashDocId);

        // Reload UI so seeded active/trash docs and folders/tags are loaded
        await openApp(page);
        await expect(page.locator('.tt-doc-list')).toContainText('00-M39 通常一覧テスト文書');

        // 1. Default auto density on 360x640: detail filters collapsed & compact sizing active
        const toggleBtn = page.locator('.tt-filter-toggle-btn');
        await expect(toggleBtn).toBeVisible();
        await expect(toggleBtn).toHaveAttribute('aria-expanded', 'false');
        await expect(page.locator('.tt-filter-selects')).toHaveCount(0);

        // M34 deep-link anchor is preserved
        const docLink = page.locator(`.tt-doc-select-btn[href$="/documents/${activeDocId}"]`);
        await expect(docLink).toBeVisible();

        const compact360 = await measureSidebarMetrics(page, activeDocId);
        expect(compact360.sidebarOverflowX).toBeLessThanOrEqual(2);
        expect(compact360.searchFormOverflowX).toBeLessThanOrEqual(2);
        expect(compact360.chromeHeight).toBeLessThanOrEqual(165);
        expect(compact360.segBtnHeight).toBeLessThan(40);
        expect(compact360.searchBtnHeight).toBeLessThan(40);
        expect(compact360.bulkBtnHeight).toBeLessThan(40);

        // 2. Expand detail filters, apply folder + non-default sort, then collapse and verify badge
        await toggleBtn.click();
        await expect(toggleBtn).toHaveAttribute('aria-expanded', 'true');
        await expect(page.locator('.tt-filter-selects')).toBeVisible();

        const expandedMetrics = await measureSidebarMetrics(page);
        expect(expandedMetrics.filterSelectsOverflowX).toBeLessThanOrEqual(2);

        await page.locator('ul.tt-folder-tree button[data-folder-path="work/notes"]').click();
        await page.locator('.tt-filter-selects select[aria-label="並び順"]').selectOption('title_asc');
        await expect(page.locator('.tt-doc-list')).toContainText('00-M39 通常一覧テスト文書');

        await toggleBtn.click();
        await expect(toggleBtn).toHaveAttribute('aria-expanded', 'false');
        await expect(toggleBtn).toHaveClass(/tt-filter-toggle-active/);
        await expect(page.locator('.tt-filter-active-badge')).toHaveText('2');
        await expect(toggleBtn).toHaveAttribute('aria-label', /2件適用中/);
        // Active filter subrow ("解除") remains directly reachable while collapsed
        await expect(page.locator('.tt-filter-subrow')).toBeVisible();

        // 3. Extra-narrow 320x568 safeguard: search row + active badge fit with zero horizontal overflow
        await page.setViewportSize({ width: 320, height: 568 });
        await page.waitForTimeout(200);
        const compact320 = await measureSidebarMetrics(page);
        expect(compact320.sidebarOverflowX).toBeLessThanOrEqual(2);
        expect(compact320.searchFormOverflowX).toBeLessThanOrEqual(2);
        expect(compact320.searchFormHeight).toBeLessThanOrEqual(38);

        // Clear folder filter directly from collapsed subrow; sort remains -> badge drops to 1
        await page.locator('.tt-filter-subrow').getByRole('button', { name: '解除' }).click();
        await expect(page.locator('.tt-filter-active-badge')).toHaveText('1');

        // 4. Trash tab compact bar & row action buttons (< 40px, no horizontal overflow)
        await page.setViewportSize({ width: 360, height: 640 });
        await page.waitForTimeout(200);
        await page.getByRole('tab', { name: 'ゴミ箱' }).click();
        await expect(page.locator('.tt-doc-list')).toContainText('M39 ゴミ箱テスト文書');
        const trashMetrics = await page.evaluate(() => {
          const bulkBtn = document.querySelector('.tt-trash-bulk-bar .tt-btn-xs');
          const rowBtn = document.querySelector('.tt-doc-row-actions .tt-btn-xs');
          const sidebar = document.querySelector('.tt-sidebar');
          return {
            bulkBtnHeight: bulkBtn ? bulkBtn.getBoundingClientRect().height : 0,
            rowBtnHeight: rowBtn ? rowBtn.getBoundingClientRect().height : 0,
            sidebarOverflowX: sidebar ? sidebar.scrollWidth - sidebar.clientWidth : 0,
          };
        });
        expect(trashMetrics.bulkBtnHeight).toBeGreaterThan(0);
        expect(trashMetrics.bulkBtnHeight).toBeLessThan(40);
        expect(trashMetrics.rowBtnHeight).toBeGreaterThan(0);
        expect(trashMetrics.rowBtnHeight).toBeLessThan(40);
        expect(trashMetrics.sidebarOverflowX).toBeLessThanOrEqual(2);

        // Return to active tab
        await page.getByRole('tab', { name: '文書' }).click();
        await expect(page.locator('.tt-doc-list')).toContainText('00-M39 通常一覧テスト文書');

        // 4b. Soft-keyboard-open list view collapses header/tabs/list-header while keeping search & list visible
        const kbListState = await page.evaluate(() => {
          document.documentElement.dataset.keyboardOpen = 'true';
          const isHidden = (sel) => {
            const el = document.querySelector(sel);
            return !el || window.getComputedStyle(el).display === 'none';
          };
          const res = {
            headerHidden: isHidden('.tt-header'),
            tabsHidden: isHidden('.tt-sidebar > .tt-segmented'),
            listHeaderHidden: isHidden('.tt-sidebar .tt-list-header'),
            searchVisible: !isHidden('.tt-search-form'),
            listVisible: !isHidden('.tt-doc-list-wrap'),
          };
          delete document.documentElement.dataset.keyboardOpen;
          return res;
        });
        expect(kbListState.headerHidden).toBe(true);
        expect(kbListState.tabsHidden).toBe(true);
        expect(kbListState.listHeaderHidden).toBe(true);
        expect(kbListState.searchVisible).toBe(true);
        expect(kbListState.listVisible).toBe(true);

        // 5. Switch to Standard density -> 44px touch targets restored, taller chrome & cards, filters stay collapsible (M61)
        await openDisplaySettingsOnViewport(page);
        await page.getByRole('group', { name: 'レイアウト' }).getByRole('button', { name: '標準' }).click();
        await closeDisplaySettingsOnViewport(page);

        await expect(toggleBtn).toBeVisible();
        await expect(toggleBtn).toHaveAttribute('aria-expanded', 'false');
        const standard360 = await measureSidebarMetrics(page, activeDocId);
        expect(standard360.densityAttr).toBe('standard');
        expect(standard360.segBtnHeight).toBeGreaterThanOrEqual(44);
        expect(standard360.searchBtnHeight).toBeGreaterThanOrEqual(44);
        expect(standard360.bulkBtnHeight).toBeGreaterThanOrEqual(44);
        expect(standard360.chromeHeight).toBeGreaterThan(compact360.chromeHeight + 40);
        expect(compact360.firstCardHeight).toBeLessThan(standard360.firstCardHeight);

        await toggleBtn.click();
        await expect(page.locator('.tt-filter-selects')).toBeVisible();
        const standardExpanded360 = await measureSidebarMetrics(page, activeDocId);
        expect(standardExpanded360.chromeHeight).toBeGreaterThan(standard360.chromeHeight + 80);
        await toggleBtn.click();
        await expect(toggleBtn).toHaveAttribute('aria-expanded', 'false');

        // 6. Switch to manual Compact density -> toggle stays collapsed, compact chrome restored
        await openDisplaySettingsOnViewport(page);
        await page.getByRole('group', { name: 'レイアウト' }).getByRole('button', { name: 'コンパクト' }).click();
        await closeDisplaySettingsOnViewport(page);

        await expect(toggleBtn).toBeVisible();
        await expect(toggleBtn).toHaveAttribute('aria-expanded', 'false');
        const manualCompact360 = await measureSidebarMetrics(page);
        expect(manualCompact360.densityAttr).toBe('compact');
        expect(manualCompact360.chromeHeight).toBeLessThanOrEqual(165);

        expect(errors.pageErrors).toEqual([]);
        expect(errors.consoleErrors).toEqual([]);
      } finally {
        await mobileCtx.close();
      }

      // 7. Desktop 1280x800 consistency: filter toggle collapsed by default (M61), compact shrinks cards further
      if (!authUser) {
        return;
      }
      const desktopCtx = await browser.newContext({
        viewport: { width: 1280, height: 800 },
        locale: 'ja-JP',
        ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
        extraHTTPHeaders: getExtraHeaders(),
      });
      const desktopPage = await desktopCtx.newPage();
      const desktopErrors = attachErrorCollectors(desktopPage);

      try {
        await openApp(desktopPage);
        await loginOrRegisterShared(desktopPage, api, 'm39');
        await expect(desktopPage.locator('.tt-sidebar')).toBeVisible();
        await expect(desktopPage.locator('.tt-doc-list')).toContainText('00-M39 通常一覧テスト文書');
        await expect(desktopPage.locator('.tt-filter-toggle-btn')).toBeVisible();
        await expect(desktopPage.locator('.tt-filter-toggle-btn')).toHaveAttribute('aria-expanded', 'false');
        await expect(desktopPage.locator('.tt-filter-selects')).toHaveCount(0);

        const desktopAuto = await measureSidebarMetrics(desktopPage, activeDocId);

        // Manual compact on desktop shrinks cards while keeping filter toggle collapsed
        await openDisplaySettingsOnViewport(desktopPage);
        await desktopPage.getByRole('group', { name: 'レイアウト' }).getByRole('button', { name: 'コンパクト' }).click();
        await closeDisplaySettingsOnViewport(desktopPage);

        await expect(desktopPage.locator('.tt-filter-toggle-btn')).toBeVisible();
        await expect(desktopPage.locator('.tt-filter-toggle-btn')).toHaveAttribute('aria-expanded', 'false');
        await expect(desktopPage.locator('.tt-filter-selects')).toHaveCount(0);
        const desktopCompact = await measureSidebarMetrics(desktopPage, activeDocId);
        expect(desktopCompact.densityAttr).toBe('compact');
        expect(desktopCompact.sidebarOverflowX).toBeLessThanOrEqual(2);
        expect(desktopCompact.firstCardHeight).toBeLessThan(desktopAuto.firstCardHeight);

        expect(desktopErrors.pageErrors).toEqual([]);
        expect(desktopErrors.consoleErrors).toEqual([]);
      } finally {
        await desktopCtx.close();
      }
    } finally {
      if (authUser && origPrefs) {
        await api.login(authUser.username, authUser.password).catch(() => {});
        await api.restoreUserPreferences(origPrefs).catch(() => {});
      }
      if (activeDocId) {
        await api.softDeleteDocument(activeDocId).catch(() => {});
        await api.permanentDeleteDocument(activeDocId).catch(() => {});
      }
      if (trashDocId) {
        await api.permanentDeleteDocument(trashDocId).catch(() => {});
      }
    }
  });
});
