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

function parseRgbChannels(rgbStr) {
  const m = String(rgbStr || '').match(/rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)/);
  return m ? [Number(m[1]), Number(m[2]), Number(m[3])] : null;
}

test.describe('MT-73: All-Viewport Collapsible Sidebar Filters, Folder-Tree Unification & Expanded List Space (M61)', () => {
  test('verifies PC default-collapsed filter toggle, single-row 2-select + folder tree without duplicate folder dropdown, collapsed summary chips, desktop chrome & short-window list floor, dark mode, and mobile 360px/320px compact vs 44px standard', async ({
    browser,
  }) => {
    test.setTimeout(150_000);
    const api = new LiveApiClient();
    const shortId = Date.now().toString(36);
    const runTag = `m61e2e-${shortId}`;
    const longTag = `長大タグ名省略表示テスト確認用ラベル-${shortId}`;
    const folderRoot = `m61-${shortId}`;
    const longSubFolder = `${folderRoot}/長いサブフォルダ名の省略表示確認用ネスト階層パス`;
    const siblingFolder = `${folderRoot}/別章`;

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
      auth = await loginOrRegisterShared(page, api, 'm61');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);
      origPrefs = await api.captureUserPreferencesForRestore();

      const docRoot = await api.createDocument({
        title: `M61 ルート未分類文書 ${shortId}`,
        body: '# ルート\n未分類本文',
        format: 'markdown',
        tags: [runTag],
      });
      const docDeep = await api.createDocument({
        title: `M61 深いフォルダ文書 ${shortId}`,
        body: '# 深いフォルダ\n長いフォルダパス配下本文',
        format: 'markdown',
        folder: longSubFolder,
        tags: [runTag, longTag],
      });
      const docSibling = await api.createDocument({
        title: `M61 別章フォルダ文書 ${shortId}`,
        body: '# 別章\n兄弟フォルダ本文',
        format: 'markdown',
        folder: siblingFolder,
        tags: [runTag],
      });

      await openApp(page);
      await expect(page.locator('.tt-doc-list')).toContainText(docDeep.title);

      // 1. Desktop 1280x800 default state: filter toggle collapsed, folder tree & selects absent, slim chrome & single-row list header
      const toggleBtn = page.locator('.tt-filter-toggle-btn');
      await expect(toggleBtn).toBeVisible();
      await expect(toggleBtn).toHaveAttribute('aria-expanded', 'false');
      await expect(toggleBtn).toHaveAttribute('aria-controls', 'tt-list-filter-details');
      await expect(page.locator('.tt-filter-selects')).toHaveCount(0);
      await expect(page.locator('.tt-folder-tree')).toHaveCount(0);

      const desktop800 = await page.evaluate(() => {
        const sidebar = document.querySelector('.tt-sidebar');
        const listWrap = document.querySelector('.tt-doc-list-wrap');
        const listHeader = document.querySelector('.tt-sidebar .tt-list-header');
        const heading = document.querySelector('.tt-sidebar .tt-section-heading');
        const quickBtn = document.querySelector('.tt-sidebar .tt-list-quick-switcher-btn');
        const sRect = sidebar.getBoundingClientRect();
        const lRect = listWrap.getBoundingClientRect();
        const lhRect = listHeader.getBoundingClientRect();
        const hRect = heading.getBoundingClientRect();
        const qRect = quickBtn.getBoundingClientRect();
        return {
          chromeHeight: lRect.top - sRect.top,
          listWrapHeight: lRect.height,
          listHeaderHeight: lhRect.height,
          listHeaderSingleRow: Math.abs(hRect.top - qRect.top) <= 8,
          sidebarOverflowX: sidebar.scrollWidth - sidebar.clientWidth,
        };
      });
      expect(desktop800.chromeHeight).toBeLessThanOrEqual(155);
      expect(desktop800.listWrapHeight).toBeGreaterThanOrEqual(520);
      expect(desktop800.listHeaderSingleRow).toBe(true);
      expect(desktop800.listHeaderHeight).toBeLessThanOrEqual(38);
      expect(desktop800.sidebarOverflowX).toBeLessThanOrEqual(2);

      // 2. Expand filter toggle on desktop: ONLY 2 selects (Tag + Sort on 1 row, ZERO folder <select>) + folder hierarchy tree
      await toggleBtn.click();
      await expect(toggleBtn).toHaveAttribute('aria-expanded', 'true');
      await expect(page.locator('.tt-filter-selects')).toBeVisible();
      await expect(page.locator('.tt-filter-selects select')).toHaveCount(2);
      await expect(page.locator('.tt-filter-selects select[aria-label="フォルダ"]')).toHaveCount(0);
      await expect(page.locator('.tt-filter-selects select[aria-label="タグ"]')).toBeVisible();
      await expect(page.locator('.tt-filter-selects select[aria-label="並び順"]')).toBeVisible();
      await expect(page.locator('ul.tt-folder-tree[role="tree"]')).toBeVisible();

      const expandedDesktopGeom = await page.evaluate(() => {
        const selects = Array.from(document.querySelectorAll('.tt-filter-selects select'));
        const r0 = selects[0].getBoundingClientRect();
        const r1 = selects[1].getBoundingClientRect();
        const listWrap = document.querySelector('.tt-doc-list-wrap');
        const sidebar = document.querySelector('.tt-sidebar');
        return {
          selectsSameRow: Math.abs(r0.top - r1.top) <= 2 && r0.right <= r1.left + 2,
          listWrapHeight: listWrap.getBoundingClientRect().height,
          sidebarOverflowX: sidebar.scrollWidth - sidebar.clientWidth,
        };
      });
      expect(expandedDesktopGeom.selectsSameRow).toBe(true);
      expect(expandedDesktopGeom.listWrapHeight).toBeGreaterThanOrEqual(240);
      expect(expandedDesktopGeom.sidebarOverflowX).toBeLessThanOrEqual(2);

      // 3. Apply long nested folder + long tag + non-default sort -> collapse -> verify active badge, summary chips, includeSubfolders, and Clear button
      await page.locator(`ul.tt-folder-tree button[data-folder-path="${longSubFolder}"]`).click();
      await page.locator('.tt-filter-selects select[aria-label="タグ"]').selectOption(longTag);
      await page.locator('.tt-filter-selects select[aria-label="並び順"]').selectOption('title_asc');
      await expect(page.locator('.tt-doc-list')).toContainText(docDeep.title);
      await expect(page.locator('.tt-doc-list')).not.toContainText(docRoot.title);
      // Summary chips are NOT duplicated while expanded
      await expect(page.locator('.tt-filter-summary-chips')).toHaveCount(0);

      await toggleBtn.click();
      await expect(toggleBtn).toHaveAttribute('aria-expanded', 'false');
      await expect(toggleBtn).toHaveClass(/tt-filter-toggle-active/);
      await expect(page.locator('.tt-filter-active-badge')).toHaveText('3');
      await expect(toggleBtn).toHaveAttribute('aria-label', /3件適用中/);

      const summaryGroup = page.locator('.tt-filter-summary-chips[role="group"]');
      await expect(summaryGroup).toBeVisible();
      await expect(summaryGroup).toHaveAttribute('aria-label', '適用中の絞り込み条件');
      const folderChip = summaryGroup.locator('.tt-filter-summary-folder');
      const tagChip = summaryGroup.locator('.tt-filter-summary-tag');
      await expect(folderChip).toContainText(longSubFolder);
      await expect(folderChip).toHaveAttribute('title', `フォルダ: ${longSubFolder}`);
      await expect(tagChip).toContainText(`#${longTag}`);
      await expect(tagChip).toHaveAttribute('title', `#${longTag}`);

      const chipStyles = await page.evaluate(() => {
        const sidebar = document.querySelector('.tt-sidebar');
        const chip = document.querySelector('.tt-filter-summary-folder');
        const cs = window.getComputedStyle(chip);
        return {
          display: cs.display,
          textOverflow: cs.textOverflow,
          overflow: cs.overflow,
          whiteSpace: cs.whiteSpace,
          isTruncated: chip.scrollWidth > chip.clientWidth,
          sidebarOverflowX: sidebar.scrollWidth - sidebar.clientWidth,
        };
      });
      expect(chipStyles.display).toBe('block');
      expect(chipStyles.textOverflow).toBe('ellipsis');
      expect(chipStyles.overflow).toBe('hidden');
      expect(chipStyles.whiteSpace).toBe('nowrap');
      expect(chipStyles.isTruncated).toBe(true);
      expect(chipStyles.sidebarOverflowX).toBeLessThanOrEqual(2);

      // Include subfolders checkbox works directly while collapsed on synthetic parent folder
      await toggleBtn.click();
      await page.locator(`ul.tt-folder-tree button[data-folder-path="${folderRoot}"]`).click();
      await page.locator('.tt-filter-selects select[aria-label="タグ"]').selectOption(runTag);
      await toggleBtn.click();
      await expect(page.locator('.tt-doc-list')).toContainText(docDeep.title);
      await expect(page.locator('.tt-doc-list')).toContainText(docSibling.title);
      const includeSubCheckbox = page.locator('.tt-filter-subrow input[type="checkbox"]');
      await includeSubCheckbox.uncheck();
      await expect(page.locator('.tt-doc-list')).toHaveCount(0);
      await includeSubCheckbox.check();
      await expect(page.locator('.tt-doc-list')).toContainText(docDeep.title);

      // Dark mode check for collapsed summary chips & active toggle (compare light vs dark computed styles to prevent false positives)
      const readFilterChipThemeStyles = async () =>
        page.evaluate(() => {
          const folderChipEl = document.querySelector('.tt-filter-summary-folder');
          const tagChipEl = document.querySelector('.tt-filter-summary-tag');
          const activeToggleEl = document.querySelector('.tt-filter-toggle-active');
          const fCs = window.getComputedStyle(folderChipEl);
          const tCs = window.getComputedStyle(tagChipEl);
          const bCs = window.getComputedStyle(activeToggleEl);
          return {
            folderBg: fCs.backgroundColor,
            folderColor: fCs.color,
            tagBg: tCs.backgroundColor,
            tagColor: tCs.color,
            toggleBg: bCs.backgroundColor,
            toggleColor: bCs.color,
          };
        });
      const lightChipTheme = await readFilterChipThemeStyles();
      await setTheme(page, 'ダーク');
      await expect(page.locator('html')).toHaveAttribute('data-theme', 'dark');
      const darkChipTheme = await readFilterChipThemeStyles();
      expect(darkChipTheme.folderBg).not.toBe(lightChipTheme.folderBg);
      expect(darkChipTheme.tagBg).not.toBe(lightChipTheme.tagBg);
      expect(darkChipTheme.toggleBg).not.toBe(lightChipTheme.toggleBg);
      expect(darkChipTheme.folderColor).not.toBe(lightChipTheme.folderColor);
      expect(darkChipTheme.tagColor).not.toBe(lightChipTheme.tagColor);
      expect(darkChipTheme.toggleColor).not.toBe(lightChipTheme.toggleColor);
      for (const bg of [darkChipTheme.folderBg, darkChipTheme.tagBg, darkChipTheme.toggleBg]) {
        const channels = parseRgbChannels(bg);
        expect(channels).not.toBeNull();
        expect(Math.max(...channels)).toBeLessThanOrEqual(110);
      }
      await setTheme(page, '自動');

      // Root unfoldered selection collapsed -> shows root summary chip without includeSubfolders checkbox
      await toggleBtn.click();
      await page.locator('ul.tt-folder-tree').getByRole('button', { name: /未分類 \(ルート\)/ }).click();
      await toggleBtn.click();
      await expect(page.locator('.tt-filter-summary-folder')).toContainText('未分類 (ルート)');
      await expect(page.locator('.tt-filter-subrow input[type="checkbox"]')).toHaveCount(0);
      await expect(page.locator('.tt-doc-list')).toContainText(docRoot.title);
      await expect(page.locator('.tt-doc-list')).not.toContainText(docDeep.title);

      // Direct Clear button while collapsed clears folder & tag summary chips while keeping non-default sort (badge drops to 1)
      await page.locator('.tt-filter-subrow').getByRole('button', { name: '解除' }).click();
      await expect(page.locator('.tt-filter-summary-chips')).toHaveCount(0);
      await expect(page.locator('.tt-filter-subrow')).toHaveCount(0);
      await expect(page.locator('.tt-filter-active-badge')).toHaveText('1');

      // 4. Desktop 1280x720 (collapsed) and short 1280x560 (expanded) list height floor safeguards
      await page.setViewportSize({ width: 1280, height: 720 });
      await page.waitForTimeout(150);
      const desktop720 = await page.evaluate(() => {
        const sidebar = document.querySelector('.tt-sidebar');
        const listWrap = document.querySelector('.tt-doc-list-wrap');
        const sRect = sidebar.getBoundingClientRect();
        const lRect = listWrap.getBoundingClientRect();
        return {
          chromeHeight: lRect.top - sRect.top,
          listWrapHeight: lRect.height,
          sidebarOverflowX: sidebar.scrollWidth - sidebar.clientWidth,
        };
      });
      expect(desktop720.chromeHeight).toBeLessThanOrEqual(155);
      expect(desktop720.listWrapHeight).toBeGreaterThanOrEqual(450);
      expect(desktop720.sidebarOverflowX).toBeLessThanOrEqual(2);

      await page.setViewportSize({ width: 1280, height: 560 });
      await toggleBtn.click();
      await expect(page.locator('ul.tt-folder-tree[role="tree"]')).toBeVisible();
      await page.waitForTimeout(150);
      const desktop560Expanded = await page.evaluate(() => {
        const sidebar = document.querySelector('.tt-sidebar');
        const listWrap = document.querySelector('.tt-doc-list-wrap');
        return {
          listWrapHeight: listWrap.getBoundingClientRect().height,
          sidebarOverflowX: sidebar.scrollWidth - sidebar.clientWidth,
        };
      });
      // Minimum height floor (min(220px, 42dvh) = 220px at 560px height) prevents document list from being crushed
      expect(desktop560Expanded.listWrapHeight).toBeGreaterThanOrEqual(200);
      expect(desktop560Expanded.sidebarOverflowX).toBeLessThanOrEqual(2);

      expect(errors.pageErrors).toEqual([]);
      expect(errors.consoleErrors).toEqual([]);

      // 5. Mobile 360x640 & 320x568: compact auto vs Standard 44px touch targets with collapsed summary chips
      const mPage = await mobileCtx.newPage();
      const mErrors = attachErrorCollectors(mPage);
      await openApp(mPage);
      await loginOrRegisterShared(mPage, api, 'm61');
      await openApp(mPage);
      await expect(mPage.locator('.tt-doc-list')).toContainText(docDeep.title);

      const mToggle = mPage.locator('.tt-filter-toggle-btn');
      await expect(mToggle).toHaveAttribute('aria-expanded', 'false');
      await expect(mPage.locator('.tt-filter-selects')).toHaveCount(0);
      await expect(mPage.locator('.tt-folder-tree')).toHaveCount(0);

      const mCompactBase = await mPage.evaluate(() => {
        const sidebar = document.querySelector('.tt-sidebar');
        const listWrap = document.querySelector('.tt-doc-list-wrap');
        return {
          chromeHeight: listWrap.getBoundingClientRect().top - sidebar.getBoundingClientRect().top,
          sidebarOverflowX: sidebar.scrollWidth - sidebar.clientWidth,
        };
      });
      expect(mCompactBase.chromeHeight).toBeLessThanOrEqual(165);
      expect(mCompactBase.sidebarOverflowX).toBeLessThanOrEqual(2);

      // Select long folder + long tag on mobile, collapse, and verify zero horizontal overflow at 320x568
      await mToggle.click();
      await expect(mPage.locator('.tt-filter-selects select')).toHaveCount(2);
      await expect(mPage.locator('.tt-filter-selects select[aria-label="フォルダ"]')).toHaveCount(0);
      await mPage.locator(`ul.tt-folder-tree button[data-folder-path="${longSubFolder}"]`).click();
      await mPage.locator('.tt-filter-selects select[aria-label="タグ"]').selectOption(longTag);
      await mToggle.click();
      await expect(mPage.locator('.tt-filter-summary-folder')).toBeVisible();
      await expect(mPage.locator('.tt-filter-summary-tag')).toBeVisible();

      await mPage.setViewportSize({ width: 320, height: 568 });
      await mPage.waitForTimeout(150);
      const m320Overflow = await mPage.evaluate(() => {
        const sidebar = document.querySelector('.tt-sidebar');
        const searchForm = document.querySelector('.tt-search-form');
        return {
          sidebarOverflowX: sidebar.scrollWidth - sidebar.clientWidth,
          searchFormOverflowX: searchForm.scrollWidth - searchForm.clientWidth,
        };
      });
      expect(m320Overflow.sidebarOverflowX).toBeLessThanOrEqual(2);
      expect(m320Overflow.searchFormOverflowX).toBeLessThanOrEqual(2);

      // Standard density on 360x640: toggle stays collapsible & >= 44px; expanded selects/tree/clear retain >= 44px
      await mPage.setViewportSize({ width: 360, height: 640 });
      await setDensity(mPage, '標準');
      await expect(mToggle).toBeVisible();
      await expect(mToggle).toHaveAttribute('aria-expanded', 'false');
      await mToggle.click();
      await expect(mPage.locator('.tt-filter-selects select')).toHaveCount(2);
      await expect(mPage.locator('ul.tt-folder-tree')).toBeVisible();

      const mStdMetrics = await mPage.evaluate(() => {
        const sidebar = document.querySelector('.tt-sidebar');
        const toggleBtnEl = document.querySelector('.tt-filter-toggle-btn');
        const tagSel = document.querySelector('.tt-filter-selects select[aria-label="タグ"]');
        const sortSel = document.querySelector('.tt-filter-selects select[aria-label="並び順"]');
        const treeBtn = document.querySelector('.tt-folder-tree-btn');
        const clearBtn = document.querySelector('.tt-filter-subrow button');
        return {
          sidebarOverflowX: sidebar.scrollWidth - sidebar.clientWidth,
          toggleH: toggleBtnEl.getBoundingClientRect().height,
          tagSelH: tagSel.getBoundingClientRect().height,
          sortSelH: sortSel.getBoundingClientRect().height,
          treeBtnH: treeBtn.getBoundingClientRect().height,
          clearBtnH: clearBtn.getBoundingClientRect().height,
        };
      });
      expect(mStdMetrics.sidebarOverflowX).toBeLessThanOrEqual(2);
      expect(mStdMetrics.toggleH).toBeGreaterThanOrEqual(44);
      expect(mStdMetrics.tagSelH).toBeGreaterThanOrEqual(44);
      expect(mStdMetrics.sortSelH).toBeGreaterThanOrEqual(44);
      expect(mStdMetrics.treeBtnH).toBeGreaterThanOrEqual(44);
      expect(mStdMetrics.clearBtnH).toBeGreaterThanOrEqual(44);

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
