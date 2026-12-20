import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  createNewDocumentViaUi,
  getBaseUrl,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
  openInspectorTab,
  openToolbarMoreMenu,
  saveDocumentViaUi,
  setEditorBody,
} from '../helpers/live.mjs';

function escapeRegExp(str) {
  return str.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function getBasePathPrefix() {
  const u = new URL(getBaseUrl() + '/');
  return u.pathname.replace(/\/+$/, '');
}

async function openMetadataPanel(page, { narrow = false } = {}) {
  const panel = page.locator('.tt-metadata-panel');
  if (await panel.isVisible().catch(() => false)) {
    return panel;
  }
  if (narrow) {
    const moreBtn = page.locator('.tt-editor-toolbar .tt-toolbar-more-btn');
    await moreBtn.tap();
    const overflow = page.locator('.tt-editor-toolbar .tt-overflow-panel.tt-overflow-open');
    await overflow.waitFor({ state: 'visible', timeout: 10_000 });
    await overflow.locator('.tt-metadata-toggle-btn').tap();
  } else {
    await openInspectorTab(page, 'organize');
  }
  await expect(panel).toBeVisible({ timeout: 10_000 });
  return panel;
}

test.describe('MT-50: Custom Metadata Folder/Tag Suggestion UI (PC & Mobile) (M35)', () => {
  test('supports inline folder/tag suggestion chips, toggle, filtering, 2nd+ tag completion, free-form input, read-only hiding, and narrow mobile touch', async ({
    page,
    browser,
  }) => {
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();
    const basePath = getBasePathPrefix();
    const docPathRe = new RegExp(`^${escapeRegExp(basePath)}/documents/([A-Za-z0-9_-]{1,64})$`);

    await openApp(page);
    const { creds: alice, usingExisting } = await loginOrRegisterShared(page, api, 'm35a');
    if (!alice) {
      test.skip(true, 'registration_enabled=false and no TT_TEST_USERNAME/TT_TEST_PASSWORD provided');
      return;
    }

    const createdIds = [];
    try {
      // 1. Seed two documents with folders & tags via free-form input
      await createNewDocumentViaUi(page);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toMatch(docPathRe);
      const id1 = new URL(page.url()).pathname.match(docPathRe)[1];
      createdIds.push(id1);
      await page.locator('.tt-title-input').fill('M35 シード文書1');
      await setEditorBody(page, 'シード1本文');
      await openMetadataPanel(page);
      await page.locator('#tt-meta-folder-input').fill('work/notes');
      await page.locator('#tt-meta-tag-input').fill('メモ, Haskell');
      await saveDocumentViaUi(page);

      await createNewDocumentViaUi(page);
      await expect
        .poll(() => new URL(page.url()).pathname, { timeout: 15_000 })
        .not.toBe(`${basePath}/documents/${id1}`);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toMatch(docPathRe);
      const id2 = new URL(page.url()).pathname.match(docPathRe)[1];
      createdIds.push(id2);
      await page.locator('.tt-title-input').fill('M35 シード文書2');
      await setEditorBody(page, 'シード2本文');
      await openMetadataPanel(page);
      await page.locator('#tt-meta-folder-input').fill('diary/2026');
      await page.locator('#tt-meta-tag-input').fill('アイデア');
      await saveDocumentViaUi(page);

      // 2. Create target document on PC desktop viewport and test inline suggestions thoroughly
      await createNewDocumentViaUi(page);
      await expect
        .poll(() => new URL(page.url()).pathname, { timeout: 15_000 })
        .not.toBe(`${basePath}/documents/${id2}`);
      await expect.poll(() => new URL(page.url()).pathname, { timeout: 15_000 }).toMatch(docPathRe);
      const id3 = new URL(page.url()).pathname.match(docPathRe)[1];
      createdIds.push(id3);
      await page.locator('.tt-title-input').fill('M35 候補テスト文書');
      await setEditorBody(page, '候補テスト本文');

      const panel = await openMetadataPanel(page);

      // Verify <datalist> is removed, autocomplete="off" is set, and <label for=...> matches real DOM htmlFor
      await expect(panel.locator('datalist')).toHaveCount(0);
      const inputAttrs = await panel.evaluate((root) => {
        const labels = Array.from(root.querySelectorAll('label.tt-field-label')).map((el) => el.htmlFor);
        const folderEl = root.querySelector('#tt-meta-folder-input');
        const tagEl = root.querySelector('#tt-meta-tag-input');
        return {
          labels,
          folderListAttr: folderEl ? folderEl.getAttribute('list') : null,
          tagListAttr: tagEl ? tagEl.getAttribute('list') : null,
          folderAutocomplete: folderEl ? folderEl.getAttribute('autocomplete') : null,
          tagAutocomplete: tagEl ? tagEl.getAttribute('autocomplete') : null,
        };
      });
      expect(inputAttrs.labels).toEqual(['tt-meta-format-select', 'tt-meta-folder-input', 'tt-meta-tag-input']);
      expect(inputAttrs.folderListAttr).toBeNull();
      expect(inputAttrs.tagListAttr).toBeNull();
      expect(inputAttrs.folderAutocomplete).toBe('off');
      expect(inputAttrs.tagAutocomplete).toBe('off');

      const folderGroup = panel.locator('.tt-folder-suggestions');
      const tagGroup = panel.locator('.tt-tag-suggestions');
      await expect(folderGroup).toBeVisible({ timeout: 10_000 });
      await expect(tagGroup).toBeVisible({ timeout: 10_000 });

      const folderWorkBtn = folderGroup.getByRole('button', { name: 'work/notes', exact: true });
      const folderDiaryBtn = folderGroup.getByRole('button', { name: 'diary/2026', exact: true });
      await expect(folderWorkBtn).toBeVisible();
      await expect(folderDiaryBtn).toBeVisible();

      // Folder select -> active highlight while keeping other folders selectable -> switch -> toggle off
      await folderWorkBtn.click();
      await expect(page.locator('#tt-meta-folder-input')).toHaveValue('work/notes');
      await expect(folderWorkBtn).toHaveAttribute('aria-pressed', 'true');
      await expect(folderDiaryBtn).toBeVisible();
      await expect(folderDiaryBtn).toHaveAttribute('aria-pressed', 'false');

      await folderDiaryBtn.click();
      await expect(page.locator('#tt-meta-folder-input')).toHaveValue('diary/2026');
      await expect(folderDiaryBtn).toHaveAttribute('aria-pressed', 'true');

      await folderDiaryBtn.click();
      await expect(page.locator('#tt-meta-folder-input')).toHaveValue('');
      await expect(folderDiaryBtn).toHaveAttribute('aria-pressed', 'false');

      // Case-insensitive partial folder filtering & selection
      await page.locator('#tt-meta-folder-input').fill('WORK');
      await expect(folderWorkBtn).toBeVisible();
      await expect(folderDiaryBtn).toHaveCount(0);
      await folderWorkBtn.click();
      await expect(page.locator('#tt-meta-folder-input')).toHaveValue('work/notes');
      await expect(folderWorkBtn).toHaveAttribute('aria-pressed', 'true');

      // Tag one-tap multi-select, toggle-off, and 2nd+ partial completion
      const tagMemoBtn = tagGroup.getByRole('button', { name: '#メモ', exact: true });
      const tagIdeaBtn = tagGroup.getByRole('button', { name: '#アイデア', exact: true });
      const tagHaskellBtn = tagGroup.getByRole('button', { name: '#Haskell', exact: true });
      await expect(tagMemoBtn).toBeVisible();
      await expect(tagIdeaBtn).toBeVisible();
      await expect(tagHaskellBtn).toBeVisible();

      await tagMemoBtn.click();
      await expect(page.locator('#tt-meta-tag-input')).toHaveValue('メモ');
      await expect(tagMemoBtn).toHaveAttribute('aria-pressed', 'true');

      await tagIdeaBtn.click();
      await expect(page.locator('#tt-meta-tag-input')).toHaveValue('メモ, アイデア');
      await expect(tagMemoBtn).toHaveAttribute('aria-pressed', 'true');
      await expect(tagIdeaBtn).toHaveAttribute('aria-pressed', 'true');

      await tagMemoBtn.click();
      await expect(page.locator('#tt-meta-tag-input')).toHaveValue('アイデア');
      await expect(tagMemoBtn).toHaveAttribute('aria-pressed', 'false');

      // Partial 2nd+ tag input filters unselected matching tags and replaces trailing token on click
      await page.locator('#tt-meta-tag-input').fill('アイデア, has');
      await expect(tagHaskellBtn).toBeVisible();
      await expect(tagIdeaBtn).toHaveCount(0);
      await expect(tagMemoBtn).toHaveCount(0);
      await tagHaskellBtn.click();
      await expect(page.locator('#tt-meta-tag-input')).toHaveValue('アイデア, Haskell');

      // Append a brand-new free-form tag and save -> persists across reload
      await page.locator('#tt-meta-tag-input').fill('アイデア, Haskell, 新規M35タグ');
      await saveDocumentViaUi(page);

      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
      await expect(page.locator('.tt-title-input')).toHaveValue('M35 候補テスト文書', { timeout: 20_000 });
      await openMetadataPanel(page);
      await expect(page.locator('#tt-meta-folder-input')).toHaveValue('work/notes');
      const persistedTags = await page.locator('#tt-meta-tag-input').inputValue();
      expect(persistedTags).toContain('Haskell');
      expect(persistedTags).toContain('アイデア');
      expect(persistedTags).toContain('新規M35タグ');

      // 3. Read-only trashed document hides suggestion groups
      const trashMore = await openToolbarMoreMenu(page);
      await trashMore.getByRole('button', { name: 'ゴミ箱へ' }).click();
      await expect(page.locator('.tt-toast')).toContainText('ゴミ箱へ移動しました', { timeout: 10_000 });

      await page.getByRole('tab', { name: 'ゴミ箱' }).click();
      const trashedRow = page.locator('.tt-doc-select-btn', { hasText: 'M35 候補テスト文書' }).first();
      await expect(trashedRow).toBeVisible({ timeout: 10_000 });
      await trashedRow.click();
      await expect(page.locator('.tt-banner-warn')).toContainText('ゴミ箱', { timeout: 10_000 });
      const trashPanel = await openMetadataPanel(page);
      await expect(trashPanel.locator('.tt-folder-suggestions')).toHaveCount(0);
      await expect(trashPanel.locator('.tt-tag-suggestions')).toHaveCount(0);

      // 4. Narrow mobile viewport (360x640, touch): tap suggestions without <datalist> or horizontal overflow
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
        await loginOrRegisterShared(mobilePage, api, 'm35a');
        await mobilePage.locator('.tt-header').getByRole('button', { name: '新規作成' }).tap();
        await expect.poll(() => new URL(mobilePage.url()).pathname, { timeout: 15_000 }).toMatch(docPathRe);
        const mobileId = new URL(mobilePage.url()).pathname.match(docPathRe)[1];
        createdIds.push(mobileId);

        await mobilePage.locator('.tt-title-input').fill('M35 モバイル候補文書');
        await setEditorBody(mobilePage, 'モバイル確認本文');

        const mobilePanel = await openMetadataPanel(mobilePage, { narrow: true });
        await expect(mobilePanel.locator('datalist')).toHaveCount(0);

        const mobileFolderGroup = mobilePanel.locator('.tt-folder-suggestions');
        const mobileTagGroup = mobilePanel.locator('.tt-tag-suggestions');
        await expect(mobileFolderGroup).toBeVisible({ timeout: 10_000 });
        await expect(mobileTagGroup).toBeVisible({ timeout: 10_000 });

        const hasHorizontalOverflow = await mobilePage.evaluate(
          () => document.documentElement.scrollWidth > window.innerWidth + 1
        );
        expect(hasHorizontalOverflow).toBe(false);

        // Tap folder chip -> selected -> tap again -> cleared -> tap work/notes
        const mDiaryBtn = mobileFolderGroup.getByRole('button', { name: 'diary/2026', exact: true });
        const mWorkBtn = mobileFolderGroup.getByRole('button', { name: 'work/notes', exact: true });
        await mDiaryBtn.tap();
        await expect(mobilePage.locator('#tt-meta-folder-input')).toHaveValue('diary/2026');
        await expect(mDiaryBtn).toHaveAttribute('aria-pressed', 'true');
        await mDiaryBtn.tap();
        await expect(mobilePage.locator('#tt-meta-folder-input')).toHaveValue('');
        await mWorkBtn.tap();
        await expect(mobilePage.locator('#tt-meta-folder-input')).toHaveValue('work/notes');

        // Tap tag chips on mobile -> multi-select & toggle off
        const mMemoBtn = mobileTagGroup.getByRole('button', { name: '#メモ', exact: true });
        const mIdeaBtn = mobileTagGroup.getByRole('button', { name: '#アイデア', exact: true });
        await mMemoBtn.tap();
        await mIdeaBtn.tap();
        await expect(mobilePage.locator('#tt-meta-tag-input')).toHaveValue('メモ, アイデア');
        await mMemoBtn.tap();
        await expect(mobilePage.locator('#tt-meta-tag-input')).toHaveValue('アイデア');

        await saveDocumentViaUi(mobilePage);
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
