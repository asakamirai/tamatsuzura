import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  createNewDocumentViaUi,
  getBaseUrl,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
  setEditorBody,
} from '../helpers/live.mjs';

function escapeRegExp(str) {
  return str.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function getBasePathPrefix() {
  const u = new URL(getBaseUrl() + '/');
  return u.pathname.replace(/\/+$/, '');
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

async function measureEditorRects(page) {
  return await page.evaluate(() => {
    const rectOf = (sel) => {
      const el = document.querySelector(sel);
      if (!el) return null;
      const r = el.getBoundingClientRect();
      return { top: r.top, bottom: r.bottom, left: r.left, right: r.right, height: r.height, width: r.width };
    };
    return {
      shell: rectOf('.tt-editor-shell'),
      cm: rectOf('.cm-editor'),
      notifications: rectOf('.tt-notifications'),
    };
  });
}

test.describe('MT-51: Floating Toast Notifications & Sticky Classification (M36)', () => {
  test('renders layout-neutral auto-dismiss toasts with hover pause, instant close (button/body/Escape), Escape modal priority, sticky multi-tab toast, and narrow mobile bottom-bar clearance', async ({
    page,
    context,
    browser,
  }) => {
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();
    const basePath = getBasePathPrefix();
    const docPathRe = new RegExp(`^${escapeRegExp(basePath)}/documents/([A-Za-z0-9_-]{1,64})$`);

    await openApp(page);
    const { creds: alice, usingExisting } = await loginOrRegisterShared(page, api, 'm36a');
    if (!alice) {
      test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
      return;
    }

    const createdIds = [];
    try {
      // 1. Create document and verify save shows floating auto-dismiss toast with 0px layout shift
      await createNewDocumentViaUi(page);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toMatch(docPathRe);
      const docId = new URL(page.url()).pathname.match(docPathRe)[1];
      createdIds.push(docId);

      await page.locator('.tt-title-input').fill('M36 トースト検証文書');
      await setEditorBody(page, '初回保存の本文');

      // Persistent aria-live region exists even before toast appears
      const toastRegion = page.locator('.tt-toast-region');
      await expect(toastRegion).toHaveAttribute('aria-live', 'polite');
      await expect(toastRegion).toHaveAttribute('aria-atomic', 'true');
      await expect(page.locator('.tt-banner-notice')).toHaveCount(0);

      const beforeSave = await measureEditorRects(page);
      const saveBtn = page.locator('.tt-editor-toolbar').getByRole('button', { name: '保存' });
      await saveBtn.click();

      const toast = page.locator('.tt-toast');
      await expect(toast).toBeVisible({ timeout: 10_000 });
      await expect(toast).toHaveClass(/tt-toast-auto/);
      await expect(toast).toHaveAttribute('data-toast-persistence', 'auto');
      await expect(toast).toContainText('文書を保存しました');
      await expect(page.locator('.tt-banner-notice')).toHaveCount(0);
      await expect(page.locator('.tt-state-saved.tt-state-saved-recent')).toBeVisible();

      const duringToast = await measureEditorRects(page);
      expect(Math.abs(duringToast.shell.top - beforeSave.shell.top)).toBeLessThan(1);
      expect(Math.abs(duringToast.shell.height - beforeSave.shell.height)).toBeLessThan(1);
      expect(Math.abs(duringToast.cm.top - beforeSave.cm.top)).toBeLessThan(1);
      expect(Math.abs(duringToast.cm.height - beforeSave.cm.height)).toBeLessThan(1);
      expect(duringToast.notifications.height).toBe(0);

      // 2. Auto-dismisses after ~3.5s while "保存済み" status pill remains visible
      await expect(toast).toHaveCount(0, { timeout: 7_000 });
      await expect(page.locator('.tt-state-saved')).toBeVisible();
      await expect(page.locator('.tt-state-saved-recent')).toHaveCount(0);

      // 3. Hovering pauses auto-dismiss past 3.5s; moving pointer away resumes and dismisses
      await setEditorBody(page, 'ホバー一時停止の本文');
      await saveBtn.click();
      await expect(toast).toBeVisible({ timeout: 10_000 });
      await toast.hover();
      await page.waitForTimeout(4_200);
      await expect(toast).toBeVisible();

      await page.mouse.move(10, 10);
      await expect(toast).toHaveCount(0, { timeout: 5_000 });

      // 4. Instant dismiss via close button, toast body click, and Escape key
      await setEditorBody(page, '閉じるボタン確認');
      await saveBtn.click();
      await expect(toast).toBeVisible({ timeout: 10_000 });
      await toast.locator('[data-toast-close="true"]').click();
      await expect(toast).toHaveCount(0, { timeout: 2_000 });

      await setEditorBody(page, '本体クリック確認');
      await saveBtn.click();
      await expect(toast).toBeVisible({ timeout: 10_000 });
      await toast.locator('.tt-toast-text').click();
      await expect(toast).toHaveCount(0, { timeout: 2_000 });

      await setEditorBody(page, 'Escape キー確認');
      await saveBtn.click();
      await expect(toast).toBeVisible({ timeout: 10_000 });
      await page.keyboard.press('Escape');
      await expect(toast).toHaveCount(0, { timeout: 2_000 });

      // 5. Sticky toast (other-tab update while dirty) stays past 4s and yields Escape to open modals first
      const tabB = await context.newPage();
      const tabBErrors = attachErrorCollectors(tabB);
      try {
        await openApp(tabB);
        await tabB.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
        const rowB = tabB.locator('.tt-doc-select-btn', { hasText: 'M36 トースト検証文書' }).first();
        await expect(rowB).toBeVisible({ timeout: 10_000 });
        await rowB.click();
        await expect(tabB.locator('.tt-title-input')).toHaveValue('M36 トースト検証文書', { timeout: 10_000 });

        // Make Tab B dirty without saving
        await setEditorBody(tabB, 'Tab B の未保存編集');
        await expect(tabB.locator('.tt-state-unsaved')).toBeVisible({ timeout: 5_000 });

        // Save Tab A so BroadcastChannel triggers sticky notice on Tab B
        await setEditorBody(page, 'Tab A から更新保存');
        await saveBtn.click();
        await expect(page.locator('.tt-toast')).toContainText('文書を保存しました', { timeout: 10_000 });

        const stickyToastB = tabB.locator('.tt-toast.tt-toast-sticky');
        await expect(stickyToastB).toBeVisible({ timeout: 15_000 });
        await expect(stickyToastB).toHaveAttribute('data-toast-persistence', 'sticky');
        await expect(stickyToastB).toContainText('別のタブでこの文書が更新されました');

        // Sticky toast does NOT auto-dismiss after 4.2s
        await tabB.waitForTimeout(4_200);
        await expect(stickyToastB).toBeVisible();

        // Escape closes open modal first while sticky toast remains visible, then 2nd Escape dismisses toast
        await tabB.locator('.tt-editor-toolbar').getByRole('button', { name: '出力' }).click();
        const exportModal = tabB.locator('.tt-modal-backdrop');
        await expect(exportModal).toBeVisible({ timeout: 5_000 });
        await tabB.keyboard.press('Escape');
        await expect(exportModal).toHaveCount(0, { timeout: 5_000 });
        await expect(stickyToastB).toBeVisible();

        await tabB.keyboard.press('Escape');
        await expect(stickyToastB).toHaveCount(0, { timeout: 3_000 });

        expect(tabBErrors.pageErrors).toEqual([]);
        expect(tabBErrors.consoleErrors).toEqual([]);
      } finally {
        await tabB.close();
      }

      // 6. Narrow mobile viewport (360x640, touch) + bottom-right toolbar: top-anchored toast without overlapping bottom dock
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
        await loginOrRegisterShared(mobilePage, api, 'm36a');
        const mobileRow = mobilePage.locator('.tt-doc-select-btn', { hasText: 'M36 トースト検証文書' }).first();
        await expect(mobileRow).toBeVisible({ timeout: 10_000 });
        await mobileRow.tap();
        await expect(mobilePage.locator('.tt-title-input')).toHaveValue('M36 トースト検証文書', { timeout: 10_000 });

        await openDisplaySettingsOnViewport(mobilePage);
        const toolbarGroup = mobilePage.locator('.tt-display-settings-bar').getByRole('group', { name: '操作バー' });
        await expect(toolbarGroup).toBeVisible({ timeout: 10_000 });
        await toolbarGroup.getByRole('button', { name: '下部（右手）' }).click();
        await closeDisplaySettingsOnViewport(mobilePage);
        await expect(mobilePage.locator('html')).toHaveAttribute('data-mobile-toolbar', 'bottom-right');
        await expect(mobilePage.locator('.tt-editor-bottom-dock')).toBeVisible({ timeout: 10_000 });

        await setEditorBody(mobilePage, 'モバイル下部バー保存確認');
        const mobileBefore = await measureEditorRects(mobilePage);
        const mobileSaveBtn = mobilePage.locator('.tt-editor-bottom-dock .tt-save-btn');
        await mobileSaveBtn.tap();

        const mobileToast = mobilePage.locator('.tt-toast.tt-toast-auto');
        await expect(mobileToast).toBeVisible({ timeout: 10_000 });
        await expect(mobileToast).toContainText('文書を保存しました');

        const mobileMetrics = await mobilePage.evaluate(() => {
          const toastRect = document.querySelector('.tt-toast')?.getBoundingClientRect() || null;
          const dockRect = document.querySelector('.tt-editor-bottom-dock')?.getBoundingClientRect() || null;
          const shellRect = document.querySelector('.tt-editor-shell')?.getBoundingClientRect() || null;
          return {
            toast: toastRect ? { top: toastRect.top, bottom: toastRect.bottom, left: toastRect.left, right: toastRect.right } : null,
            dock: dockRect ? { top: dockRect.top, bottom: dockRect.bottom } : null,
            shell: shellRect ? { top: shellRect.top, height: shellRect.height } : null,
            overflowX: document.documentElement.scrollWidth > window.innerWidth + 1,
          };
        });
        expect(mobileMetrics.overflowX).toBe(false);
        expect(mobileMetrics.toast).not.toBeNull();
        expect(mobileMetrics.dock).not.toBeNull();
        // Top-anchored on narrow mobile, well above bottom dock
        expect(mobileMetrics.toast.top).toBeLessThan(120);
        expect(mobileMetrics.toast.bottom).toBeLessThan(mobileMetrics.dock.top);
        expect(mobileMetrics.toast.left).toBeGreaterThanOrEqual(0);
        expect(mobileMetrics.toast.right).toBeLessThanOrEqual(360.5);
        // Layout neutral on mobile too
        expect(Math.abs(mobileMetrics.shell.top - mobileBefore.shell.top)).toBeLessThan(1);
        expect(Math.abs(mobileMetrics.shell.height - mobileBefore.shell.height)).toBeLessThan(1);

        // Tap toast on mobile to dismiss immediately
        await mobileToast.tap();
        await expect(mobileToast).toHaveCount(0, { timeout: 2_000 });

        expect(mobileErrors.pageErrors).toEqual([]);
        expect(mobileErrors.consoleErrors).toEqual([]);
      } finally {
        await mobileCtx.close();
      }

      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
    } finally {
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
