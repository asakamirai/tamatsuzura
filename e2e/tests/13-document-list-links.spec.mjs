import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  createNewDocumentViaUi,
  getBaseUrl,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
  openToolbarMoreMenu,
  saveDocumentViaUi,
  setEditorBody,
  waitForDraftSaved,
} from '../helpers/live.mjs';

function escapeRegExp(str) {
  return str.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function getBasePathPrefix() {
  const u = new URL(getBaseUrl() + '/');
  return u.pathname.replace(/\/+$/, '');
}

test.describe('MT-49: Document List Deep-Link Anchors, New-Tab Open, Trash/local-* Boundaries & Mobile SPA (M34)', () => {
  test('renders synced active/trashed rows as anchors, preserves SPA click & unsaved guard, opens new tab on modifier click without mutating source tab, retains button for local-* until sync, and works on mobile', async ({
    page,
    context,
    browser,
  }) => {
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();
    const basePath = getBasePathPrefix();
    const docPathRe = new RegExp(`^${escapeRegExp(basePath)}/documents/([A-Za-z0-9_-]{1,64})$`);

    await openApp(page);
    const { creds: alice, usingExisting } = await loginOrRegisterShared(page, api, 'm34a');
    if (!alice) {
      test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
      return;
    }

    const createdIds = [];
    try {
      // 1. Create & save Document A and Document B
      await createNewDocumentViaUi(page);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toMatch(docPathRe);
      const idA = new URL(page.url()).pathname.match(docPathRe)[1];
      createdIds.push(idA);
      await page.locator('.tt-title-input').fill('M34 リンク文書A');
      await setEditorBody(page, 'M34 文書Aの本文');
      await saveDocumentViaUi(page);

      await createNewDocumentViaUi(page);
      await expect
        .poll(() => new URL(page.url()).pathname, { timeout: 15_000 })
        .not.toBe(`${basePath}/documents/${idA}`);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toMatch(docPathRe);
      const idB = new URL(page.url()).pathname.match(docPathRe)[1];
      createdIds.push(idB);
      await page.locator('.tt-title-input').fill('M34 リンク文書B');
      await setEditorBody(page, 'M34 文書Bの本文');
      await saveDocumentViaUi(page);

      // Verify anchor tag, href, real DOM draggable === false, and aria-current="page"
      const rowA = page.locator('.tt-doc-select-btn', { hasText: 'M34 リンク文書A' }).first();
      const rowB = page.locator('.tt-doc-select-btn', { hasText: 'M34 リンク文書B' }).first();
      await expect(rowA).toBeVisible({ timeout: 10_000 });
      await expect(rowB).toBeVisible({ timeout: 10_000 });

      const metaA = await rowA.evaluate((el) => ({
        tagName: el.tagName,
        href: el.getAttribute('href'),
        draggable: el.draggable,
        ariaCurrent: el.getAttribute('aria-current'),
      }));
      const metaB = await rowB.evaluate((el) => ({
        tagName: el.tagName,
        href: el.getAttribute('href'),
        draggable: el.draggable,
        ariaCurrent: el.getAttribute('aria-current'),
      }));

      expect(metaA.tagName).toBe('A');
      expect(metaA.href).toBe(`${basePath}/documents/${idA}`);
      expect(metaA.draggable).toBe(false);
      expect(metaA.ariaCurrent).toBeNull();

      expect(metaB.tagName).toBe('A');
      expect(metaB.href).toBe(`${basePath}/documents/${idB}`);
      expect(metaB.draggable).toBe(false);
      expect(metaB.ariaCurrent).toBe('page');

      // 2. Normal unmodified click preserves SPA navigation (no full reload) & unsaved confirmation modal
      await page.evaluate(() => {
        window.__m34SpaMarker = 'alive';
      });
      await page.locator('.tt-title-input').fill('M34 リンク文書B (未保存)');
      await waitForDraftSaved(page);

      await rowA.click();
      await expect(page.locator('.tt-modal-card')).toContainText('未保存の変更があります', { timeout: 10_000 });
      expect(await page.evaluate(() => window.__m34SpaMarker)).toBe('alive');
      await page.locator('.tt-modal-card').getByRole('button', { name: 'キャンセル' }).click();
      await expect(page.locator('.tt-modal-card')).toHaveCount(0);
      await expect(page.locator('.tt-title-input')).toHaveValue('M34 リンク文書B (未保存)');

      // 3. Modifier click (Ctrl/Cmd+Click) opens Document A in a new tab WITHOUT mutating or prompting source tab
      const [newTabA] = await Promise.all([
        context.waitForEvent('page'),
        rowA.click({ modifiers: ['ControlOrMeta'] }),
      ]);
      const tabAErrors = attachErrorCollectors(newTabA);
      try {
        await newTabA.bringToFront();
        // Under COOP: same-origin + Chromium 136, Playwright 1.52 may keep newTab.url() cached as
        // "about:blank" on Control+Click new tabs even after the tab fully navigates and renders;
        // polling newTab.evaluate() observes the real navigated window/DOM directly.
        await expect
          .poll(
            () =>
              newTabA
                .evaluate(() => ({
                  pathname: window.location.pathname,
                  hasShell: Boolean(document.querySelector('.tt-shell')),
                  title: document.querySelector('.tt-title-input')?.value || '',
                  body:
                    globalThis.__tamatsuzura?.editor?.view?.state?.doc?.toString() ||
                    document.querySelector('.cm-content')?.textContent ||
                    '',
                }))
                .catch(() => null),
            { timeout: 30_000 }
          )
          .toEqual({
            pathname: `${basePath}/documents/${idA}`,
            hasShell: true,
            title: 'M34 リンク文書A',
            body: expect.stringContaining('M34 文書Aの本文'),
          });

        // Source tab must NOT show unsaved modal, must NOT navigate, and must retain unsaved edit & SPA state
        await page.bringToFront();
        await expect(page.locator('.tt-modal-card')).toHaveCount(0);
        expect(new URL(page.url()).pathname).toBe(`${basePath}/documents/${idB}`);
        await expect(page.locator('.tt-title-input')).toHaveValue('M34 リンク文書B (未保存)');
        expect(await page.evaluate(() => window.__m34SpaMarker)).toBe('alive');

        expect(tabAErrors.pageErrors).toEqual([]);
        expect(tabAErrors.consoleErrors).toEqual([]);
      } finally {
        await newTabA.close();
      }

      // Discard unsaved change via normal click -> SPA switch to A without reload
      await rowA.click();
      await expect(page.locator('.tt-modal-card')).toContainText('未保存の変更があります', { timeout: 10_000 });
      await page.locator('.tt-modal-card').getByRole('button', { name: '変更を破棄して移動' }).click();
      await expect(page.locator('.tt-title-input')).toHaveValue('M34 リンク文書A', { timeout: 15_000 });
      expect(new URL(page.url()).pathname).toBe(`${basePath}/documents/${idA}`);
      expect(await page.evaluate(() => window.__m34SpaMarker)).toBe('alive');
      await expect(rowA).toHaveAttribute('aria-current', 'page');

      // 4. Trashed document row is also an anchor with sibling quick actions and opens read-only in a new tab
      await rowB.click();
      await expect(page.locator('.tt-title-input')).toHaveValue('M34 リンク文書B', { timeout: 15_000 });
      const overflowPanel = await openToolbarMoreMenu(page);
      await overflowPanel.getByRole('button', { name: 'ゴミ箱へ' }).click();
      await expect(page.locator('.tt-toast')).toContainText('ゴミ箱へ移動しました', { timeout: 10_000 });

      await page.getByRole('tab', { name: 'ゴミ箱' }).click();
      const trashItemB = page.locator('.tt-doc-item', { hasText: 'M34 リンク文書B' }).first();
      const trashLinkB = trashItemB.locator('.tt-doc-select-btn');
      await expect(trashLinkB).toBeVisible({ timeout: 10_000 });
      await expect(trashItemB.getByRole('button', { name: '復元' })).toBeVisible();
      await expect(trashItemB.getByRole('button', { name: '完全削除' })).toBeVisible();

      const trashMeta = await trashLinkB.evaluate((el) => ({
        tagName: el.tagName,
        href: el.getAttribute('href'),
        draggable: el.draggable,
      }));
      expect(trashMeta.tagName).toBe('A');
      expect(trashMeta.href).toBe(`${basePath}/documents/${idB}`);
      expect(trashMeta.draggable).toBe(false);

      const [newTabTrash] = await Promise.all([
        context.waitForEvent('page'),
        trashLinkB.click({ modifiers: ['ControlOrMeta'] }),
      ]);
      const tabTrashErrors = attachErrorCollectors(newTabTrash);
      try {
        await newTabTrash.bringToFront();
        await expect
          .poll(
            () =>
              newTabTrash
                .evaluate(() => ({
                  pathname: window.location.pathname,
                  hasShell: Boolean(document.querySelector('.tt-shell')),
                  title: document.querySelector('.tt-title-input')?.value || '',
                  warnBanner: document.querySelector('.tt-banner-warn')?.textContent || '',
                }))
                .catch(() => null),
            { timeout: 30_000 }
          )
          .toEqual({
            pathname: `${basePath}/documents/${idB}`,
            hasShell: true,
            title: 'M34 リンク文書B',
            warnBanner: expect.stringContaining('ゴミ箱'),
          });
        // Source tab stays on trash list with no selection mutation
        await page.bringToFront();
        await expect(page.getByRole('tab', { name: 'ゴミ箱' })).toHaveAttribute('aria-selected', 'true');
        expect(tabTrashErrors.pageErrors).toEqual([]);
        expect(tabTrashErrors.consoleErrors).toEqual([]);
      } finally {
        await newTabTrash.close();
      }

      // 5. Offline local-* document stays <button> until online sync promotes it to a server DocumentId <a>
      await page.getByRole('tab', { name: '文書' }).click();
      await expect(rowA).toBeVisible({ timeout: 10_000 });

      await context.setOffline(true);
      await page.evaluate(() => window.dispatchEvent(new Event('offline')));
      await expect(page.locator('.tt-badge-offline')).toBeVisible({ timeout: 10_000 });

      await createNewDocumentViaUi(page);
      await page.locator('.tt-title-input').fill('M34 オフライン仮文書');
      await setEditorBody(page, 'オフライン作成テスト本文');
      await page.locator('.tt-editor-toolbar').getByRole('button', { name: '保存' }).click();

      const localRow = page.locator('.tt-doc-select-btn', { hasText: 'M34 オフライン仮文書' }).first();
      await expect(localRow).toBeVisible({ timeout: 10_000 });
      const localMeta = await localRow.evaluate((el) => ({
        tagName: el.tagName,
        href: el.getAttribute('href'),
      }));
      expect(localMeta.tagName).toBe('BUTTON');
      expect(localMeta.href).toBeNull();

      // Go back online and verify automatic promotion to <a> deep link
      await context.setOffline(false);
      await page.evaluate(() => window.dispatchEvent(new Event('online')));
      await expect
        .poll(
          () =>
            page
              .locator('.tt-doc-select-btn', { hasText: 'M34 オフライン仮文書' })
              .first()
              .evaluate((el) => ({
                tagName: el.tagName,
                href: el.getAttribute('href'),
                draggable: el.draggable,
              }))
              .catch(() => null),
          { timeout: 25_000 }
        )
        .toEqual({
          tagName: 'A',
          href: expect.stringMatching(docPathRe),
          draggable: false,
        });

      const promotedHref = await page
        .locator('.tt-doc-select-btn', { hasText: 'M34 オフライン仮文書' })
        .first()
        .getAttribute('href');
      const promotedMatch = promotedHref && promotedHref.match(docPathRe);
      expect(promotedMatch).not.toBeNull();
      expect(promotedMatch[1].startsWith('local-')).toBe(false);
      createdIds.push(promotedMatch[1]);

      // 6. Narrow mobile viewport (360x640, touch) tap navigates via SPA without reload or horizontal overflow
      const mobileCtx = await browser.newContext({
        ignoreHTTPSErrors: process.env.TT_INSECURE === '1',
        locale: 'ja-JP',
        extraHTTPHeaders: getExtraHeaders(),
        viewport: { width: 360, height: 640 },
        hasTouch: true,
        isMobile: true,
      });
      const mobilePage = await mobileCtx.newPage();
      const mobileErrors = attachErrorCollectors(mobilePage);
      try {
        await openApp(mobilePage);
        await loginOrRegisterShared(mobilePage, api, 'm34a');
        const mobileRowA = mobilePage.locator('.tt-doc-select-btn', { hasText: 'M34 リンク文書A' }).first();
        await expect(mobileRowA).toBeVisible({ timeout: 15_000 });
        const mobileMeta = await mobileRowA.evaluate((el) => ({
          tagName: el.tagName,
          href: el.getAttribute('href'),
          draggable: el.draggable,
          overflowX: document.documentElement.scrollWidth > window.innerWidth + 1,
        }));
        expect(mobileMeta.tagName).toBe('A');
        expect(mobileMeta.href).toBe(`${basePath}/documents/${idA}`);
        expect(mobileMeta.draggable).toBe(false);
        expect(mobileMeta.overflowX).toBe(false);

        await mobilePage.evaluate(() => {
          window.__m34MobileMarker = 'alive';
        });
        await mobileRowA.tap();
        await expect(mobilePage.locator('.tt-title-input')).toHaveValue('M34 リンク文書A', { timeout: 15_000 });
        expect(new URL(mobilePage.url()).pathname).toBe(`${basePath}/documents/${idA}`);
        expect(await mobilePage.evaluate(() => window.__m34MobileMarker)).toBe('alive');
        expect(mobileErrors.pageErrors).toEqual([]);
        expect(mobileErrors.consoleErrors).toEqual([]);
      } finally {
        await mobileCtx.close();
      }

      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
    } finally {
      await context.setOffline(false).catch(() => {});
      if (usingExisting && createdIds.length > 0) {
        await api.login(alice.username, alice.password).catch(() => {});
        for (const id of createdIds) {
          await api.softDeleteDocument(id).catch(() => {});
          await api.permanentDeleteDocument(id).catch(() => {});
        }
      }
    }
  });
});
