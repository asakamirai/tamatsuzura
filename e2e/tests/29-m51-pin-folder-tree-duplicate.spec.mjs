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

test.describe('MT-65: Pinning, Collapsible Folder Hierarchy Tree & Document Duplication (M51)', () => {
  test('verifies pinned-first sorting across reload/edits, collapsible folder tree with counts and unfoldered filter, online/offline duplication, and 360px/320px compact vs standard 44px layouts', async ({
    browser,
  }) => {
    test.setTimeout(150_000);
    const api = new LiveApiClient();
    const runTag = `m51e2e-${Date.now().toString(36)}`;
    const folderRoot = `m51novel-${runTag}`;
    const folderPart1 = `${folderRoot}/part1`;
    const folderPart2 = `${folderRoot}/part2`;
    let auth = null;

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
      auth = await loginOrRegisterShared(page, api, 'm51');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);

      const docRoot = await api.createDocument({
        title: `ZZZ M51 ルート文書 ${runTag}`,
        body: '# ルート本文\n未分類の文書内容',
        format: 'markdown',
        folder: null,
        tags: [runTag],
      });
      const docPart1 = await api.createDocument({
        title: `AAA M51 小説一章 ${runTag}`,
        body: '# 一章\nフォルダ配下その1',
        format: 'markdown',
        folder: folderPart1,
        tags: [runTag],
      });
      const docPart2 = await api.createDocument({
        title: `BBB M51 小説二章 ${runTag}`,
        body: '二章プレーンテキスト本文',
        format: 'plain_text',
        folder: folderPart2,
        tags: [runTag],
      });

      await openApp(page);
      await expect(page.locator('.tt-doc-list')).toContainText(docRoot.title);
      await expect(page.locator('.tt-doc-list')).toContainText(docPart1.title);
      await expect(page.locator('.tt-doc-list')).toContainText(docPart2.title);

      // 1. Collapsible folder hierarchy tree: expand filter drawer (M61 default collapsed), synthetic parent rollup, collapse/expand, includeSubfolders, root/unfoldered
      const desktopFilterToggle = page.locator('.tt-filter-toggle-btn');
      await expect(desktopFilterToggle).toHaveAttribute('aria-expanded', 'false');
      await desktopFilterToggle.click();
      await expect(desktopFilterToggle).toHaveAttribute('aria-expanded', 'true');
      const tree = page.locator('ul.tt-folder-tree[role="tree"]');
      await expect(tree).toBeVisible();

      const parentBtn = tree.locator(`button[data-folder-path="${folderRoot}"]`);
      const part1Btn = tree.locator(`button[data-folder-path="${folderPart1}"]`);
      const part2Btn = tree.locator(`button[data-folder-path="${folderPart2}"]`);
      await expect(parentBtn).toBeVisible();
      await expect(parentBtn.locator('.tt-folder-tree-count')).toHaveText('2');
      await expect(part1Btn).toBeVisible();
      await expect(part2Btn).toBeVisible();

      // Collapse synthetic parent -> hides children; expand -> restores children
      const parentToggle = tree
        .locator('.tt-folder-tree-row', { has: page.locator(`button[data-folder-path="${folderRoot}"]`) })
        .locator('.tt-folder-tree-toggle');
      await expect(parentToggle).toHaveAttribute('aria-expanded', 'true');
      await parentToggle.click();
      await expect(parentToggle).toHaveAttribute('aria-expanded', 'false');
      await expect(part1Btn).toHaveCount(0);
      await expect(part2Btn).toHaveCount(0);

      await parentToggle.click();
      await expect(parentToggle).toHaveAttribute('aria-expanded', 'true');
      await expect(part1Btn).toBeVisible();
      await expect(part2Btn).toBeVisible();

      // Selecting synthetic parent with includeSubfolders=true shows both children; unchecking shows directCount=0
      await parentBtn.click();
      await expect(page.locator('.tt-doc-list')).toContainText(docPart1.title);
      await expect(page.locator('.tt-doc-list')).toContainText(docPart2.title);
      await expect(page.locator('.tt-doc-list')).not.toContainText(docRoot.title);

      const includeSubCheckbox = page.locator('.tt-filter-subrow input[type="checkbox"]');
      await includeSubCheckbox.uncheck();
      await expect(parentBtn.locator('.tt-folder-tree-count')).toHaveText('0');
      await expect(page.locator('.tt-doc-list')).toHaveCount(0);
      await includeSubCheckbox.check();
      await expect(parentBtn.locator('.tt-folder-tree-count')).toHaveText('2');
      await expect(page.locator('.tt-doc-list')).toContainText(docPart1.title);

      // Selecting "未分類 (ルート)" filters to unfoldered docs only (folder filtering unified on role=tree without duplicate <select>)
      const rootFolderBtn = tree.getByRole('button', { name: /未分類 \(ルート\)/ });
      await rootFolderBtn.click();
      await expect(rootFolderBtn).toHaveAttribute('aria-current', 'true');
      await expect(page.locator('.tt-filter-selects select[aria-label="フォルダ"]')).toHaveCount(0);
      await expect(page.locator('.tt-doc-list')).toContainText(docRoot.title);
      await expect(page.locator('.tt-doc-list')).not.toContainText(docPart1.title);

      // Return to "すべて" and narrow by runTag + sort title_asc to verify pinned-first sorting deterministically
      await tree.getByRole('button', { name: /すべて/ }).click();
      await page.locator('.tt-filter-selects select[aria-label="タグ"]').selectOption(runTag);
      await page.locator('.tt-filter-selects select[aria-label="並び順"]').selectOption('title_asc');
      await expect
        .poll(async () => page.locator('.tt-doc-item .tt-doc-title').allTextContents())
        .toEqual([docPart1.title, docPart2.title, docRoot.title]);

      // 2. Pinning from sidebar row menu ("..."): jumps strictly above AAA under title_asc and persists across reload
      const rootRow = page.locator('.tt-doc-item', { hasText: docRoot.title });
      await expect(rootRow.locator('.tt-doc-pin-btn')).toHaveCount(0);
      await rootRow.locator('.tt-doc-row-menu-btn').click();
      await rootRow.locator('.tt-doc-row-menu-pin-btn').click();
      await expect(page.locator('.tt-toast')).toContainText('ピン留めしました');
      await expect(rootRow).toHaveClass(/tt-doc-item-pinned/);
      await expect(rootRow.locator('.tt-doc-pin-badge')).toHaveCount(0);
      await expect(rootRow.locator('.tt-doc-pin-btn-active')).toBeVisible();
      await expect
        .poll(async () => page.locator('.tt-doc-item .tt-doc-title').allTextContents())
        .toEqual([docRoot.title, docPart1.title, docPart2.title]);

      // Reload & verify pin persists in server DB and pinned-first ordering holds
      await openApp(page);
      await page.locator('.tt-filter-toggle-btn').click();
      await page.locator('.tt-filter-selects select[aria-label="タグ"]').selectOption(runTag);
      await page.locator('.tt-filter-selects select[aria-label="並び順"]').selectOption('title_asc');
      await expect
        .poll(async () => page.locator('.tt-doc-item .tt-doc-title').allTextContents())
        .toEqual([docRoot.title, docPart1.title, docPart2.title]);

      // 3. Open pinned doc, make dirty edit, toggle unpin from editor toolbar -> dirty body stays untouched!
      await page.locator('.tt-doc-select-btn', { hasText: docRoot.title }).click();
      await page.locator('.cm-content').waitFor({ state: 'visible' });
      const dirtyBody = '# ルート本文\n未分類の文書内容\n未保存の追記行';
      await setEditorBody(page, dirtyBody);
      await expect(page.locator('.tt-state-unsaved')).toBeVisible();

      const toolbarPinBtn = page.locator('.tt-toolbar-pin-btn');
      await expect(toolbarPinBtn).toHaveAttribute('aria-pressed', 'true');
      await toolbarPinBtn.click();
      await expect(toolbarPinBtn).toHaveAttribute('aria-pressed', 'false');
      expect(await getEditorBody(page)).toBe(dirtyBody);
      await expect(page.locator('.tt-state-unsaved')).toBeVisible();

      // Re-pin via Command Palette ("現在の文書をピン留め／解除") while dirty edit remains preserved
      await page.keyboard.press('Control+Shift+KeyP');
      const palInput = page.locator('#tt-command-palette-input');
      await palInput.fill('ピン留め');
      await expect(page.locator('#tt-palette-opt-0')).toContainText('現在の文書をピン留め／解除');
      await page.keyboard.press('Enter');
      await expect(toolbarPinBtn).toHaveAttribute('aria-pressed', 'true');
      expect(await getEditorBody(page)).toBe(dirtyBody);

      // 4. Document Duplication with unsaved-edit confirmation guard (discard -> duplicate)
      await page.locator('.tt-toolbar-dup-btn').click();
      await expect(page.locator('.tt-modal-card')).toContainText('未保存の変更があります');
      await page.locator('.tt-modal-card').getByRole('button', { name: '変更を破棄して移動' }).click();
      await expect(page.locator('.tt-toast')).toContainText('文書を複製しました');
      await expect(page.locator('.tt-title-input')).toHaveValue(`${docRoot.title} のコピー`);
      // Duplicate resets is_pinned to false while preserving body
      await expect(page.locator('.tt-toolbar-pin-btn')).toHaveAttribute('aria-pressed', 'false');
      expect(await getEditorBody(page)).toContain('未分類の文書内容');

      // 5. Sidebar row quick duplicate on docPart1 via "..." row menu (clean -> immediate duplicate preserving folder & format)
      const part1Row = page.locator('.tt-doc-item', { hasText: docPart1.title }).first();
      await part1Row.locator('.tt-doc-row-menu-btn').click();
      await part1Row.locator('.tt-doc-dup-btn').click();
      await expect(page.locator('.tt-toast')).toContainText('文書を複製しました');
      await expect(page.locator('.tt-title-input')).toHaveValue(`${docPart1.title} のコピー`);
      expect(await getEditorBody(page)).toContain('フォルダ配下その1');

      // 6. Trash tab folder counts & absence of active pin/dup actions on trashed rows
      await api.softDeleteDocument(docPart2.id);
      await page.getByRole('tab', { name: 'ゴミ箱' }).click();
      await expect(page.locator('.tt-doc-list')).toContainText(docPart2.title);
      const trashPart2TreeBtn = tree.locator(`button[data-folder-path="${folderPart2}"]`);
      await expect(trashPart2TreeBtn).toBeVisible();
      await expect(trashPart2TreeBtn.locator('.tt-folder-tree-count')).toHaveText('1');
      await expect(page.locator('.tt-doc-row-actions-active')).toHaveCount(0);

      // Return to active tab and verify offline duplication (docPart1 already opened/cached)
      await page.getByRole('tab', { name: '文書' }).click();
      await page.locator('.tt-doc-select-btn', { hasText: docPart1.title }).first().click();
      await page.locator('.cm-content').waitFor({ state: 'visible' });

      await desktopCtx.setOffline(true);
      await page.evaluate(() => window.dispatchEvent(new Event('offline')));
      await expect(page.locator('.tt-badge-offline')).toBeVisible({ timeout: 10_000 });
      await page.locator('.tt-toolbar-dup-btn').click();
      await expect(page.locator('.tt-toast')).toContainText('オフラインのためローカルへ文書を複製しました');
      await expect(page.locator('.tt-title-input')).toHaveValue(`${docPart1.title} のコピー`);

      await desktopCtx.setOffline(false);
      await page.evaluate(() => window.dispatchEvent(new Event('online')));
      // Wait for offline duplicate sync to complete so server DB has all docs ready for cleanup
      await expect(page.locator('.tt-badge-pending, .tt-badge-syncing')).toHaveCount(0, { timeout: 20_000 });
      await expect.poll(async () => page.url(), { timeout: 20_000 }).not.toContain('/documents/local-');

      expect(errors.pageErrors).toEqual([]);
      expect(errors.consoleErrors).toEqual([]);

      // 7. Mobile 360x640 / 320x568 compact vs Standard 44px touch targets
      const mPage = await mobileCtx.newPage();
      const mErrors = attachErrorCollectors(mPage);
      await openApp(mPage);
      await loginOrRegisterShared(mPage, api, 'm51');
      await openApp(mPage);
      await expect(mPage.locator('.tt-doc-list')).toContainText(docRoot.title);

      // Compact auto density: detail filters & folder tree collapsed, chromeHeight <= 165, row action buttons < 40px
      const toggleBtn = mPage.locator('.tt-filter-toggle-btn');
      await expect(toggleBtn).toHaveAttribute('aria-expanded', 'false');
      await expect(mPage.locator('.tt-folder-tree')).toHaveCount(0);

      const compactMetrics = await mPage.evaluate(() => {
        const sidebar = document.querySelector('.tt-sidebar');
        const listWrap = document.querySelector('.tt-doc-list-wrap');
        const pinBtn = document.querySelector('.tt-doc-row-actions-active .tt-doc-pin-btn');
        const menuBtn = document.querySelector('.tt-doc-row-actions-active .tt-doc-row-menu-btn');
        return {
          chromeHeight:
            sidebar && listWrap ? listWrap.getBoundingClientRect().top - sidebar.getBoundingClientRect().top : 999,
          sidebarOverflowX: sidebar ? sidebar.scrollWidth - sidebar.clientWidth : 999,
          pinBtnHeight: pinBtn ? pinBtn.getBoundingClientRect().height : 0,
          menuBtnHeight: menuBtn ? menuBtn.getBoundingClientRect().height : 0,
        };
      });
      expect(compactMetrics.chromeHeight).toBeLessThanOrEqual(165);
      expect(compactMetrics.sidebarOverflowX).toBeLessThanOrEqual(2);
      expect(compactMetrics.pinBtnHeight).toBeGreaterThan(0);
      expect(compactMetrics.pinBtnHeight).toBeLessThan(40);
      expect(compactMetrics.menuBtnHeight).toBeGreaterThan(0);
      expect(compactMetrics.menuBtnHeight).toBeLessThan(40);

      // Expand filters and check zero horizontal overflow at 360px and 320px
      await toggleBtn.click();
      await expect(mPage.locator('.tt-folder-tree')).toBeVisible();
      for (const vp of [
        { width: 360, height: 640 },
        { width: 320, height: 568 },
      ]) {
        await mPage.setViewportSize(vp);
        await mPage.waitForTimeout(150);
        const ov = await mPage.evaluate(() => {
          const sidebar = document.querySelector('.tt-sidebar');
          const treeEl = document.querySelector('.tt-folder-tree');
          return {
            sidebarOverflowX: sidebar ? sidebar.scrollWidth - sidebar.clientWidth : 999,
            treeOverflowX: treeEl ? treeEl.scrollWidth - treeEl.clientWidth : 999,
          };
        });
        expect(ov.sidebarOverflowX).toBeLessThanOrEqual(2);
        expect(ov.treeOverflowX).toBeLessThanOrEqual(2);
      }

      // Switch to Standard density on 360x640 -> filters default collapsed on density change (M61); expand to verify 44px touch targets on folder tree and active row quick actions
      await mPage.setViewportSize({ width: 360, height: 640 });
      await setDensity(mPage, '標準');
      await expect(toggleBtn).toHaveAttribute('aria-expanded', 'false');
      await toggleBtn.click();
      await expect(mPage.locator('.tt-folder-tree')).toBeVisible();
      const stdMetrics = await mPage.evaluate(() => {
        const treeBtn = document.querySelector('.tt-folder-tree-btn');
        const treeToggle = document.querySelector('.tt-folder-tree-toggle');
        const pinBtn = document.querySelector('.tt-doc-row-actions-active .tt-doc-pin-btn');
        const menuBtn = document.querySelector('.tt-doc-row-actions-active .tt-doc-row-menu-btn');
        return {
          treeBtnHeight: treeBtn ? treeBtn.getBoundingClientRect().height : 0,
          treeToggleHeight: treeToggle ? treeToggle.getBoundingClientRect().height : 0,
          rowBtnHeight: pinBtn ? pinBtn.getBoundingClientRect().height : 0,
          menuBtnHeight: menuBtn ? menuBtn.getBoundingClientRect().height : 0,
        };
      });
      expect(stdMetrics.treeBtnHeight).toBeGreaterThanOrEqual(44);
      expect(stdMetrics.treeToggleHeight).toBeGreaterThanOrEqual(44);
      expect(stdMetrics.rowBtnHeight).toBeGreaterThanOrEqual(44);
      expect(stdMetrics.menuBtnHeight).toBeGreaterThanOrEqual(44);

      // Restore Auto density so shared user's preferences stay clean
      await setDensity(mPage, '自動');

      expect(mErrors.pageErrors).toEqual([]);
      expect(mErrors.consoleErrors).toEqual([]);
    } finally {
      if (auth && auth.creds) {
        await api.login(auth.creds.username, auth.creds.password).catch(() => {});
        // Permanently delete all active & trashed documents tagged with runTag (including all duplicates)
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
