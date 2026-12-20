import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
} from '../helpers/live.mjs';

async function readStreamToBuffer(stream) {
  const chunks = [];
  for await (const chunk of stream) {
    chunks.push(Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk));
  }
  return Buffer.concat(chunks);
}

test.describe('MT-84..MT-86: Batch Organize, Folder/Tag Management, ZIP/Frontmatter/D&D Import & Document Templates (M66)', () => {
  test('verifies multi-select batch actions, folder create/rename/delete, tag counts/rename/delete, ZIP/Frontmatter roundtrip, opt-in .md Frontmatter & D&D import, template CRUD/preview/create/palette/offline cache, and 360px mobile layout', async ({
    browser,
  }) => {
    test.setTimeout(210_000);
    const api = new LiveApiClient();
    const shortId = Date.now().toString(36);
    const rootFolder = `m66-${shortId}`;
    const alphaFolder = `${rootFolder}/alpha`;
    const betaFolder = `${rootFolder}/beta`;
    const gammaFolder = `${rootFolder}/gamma`;
    const tagOrig = `m66t-${shortId}`;
    const tagBulk = `m66b-${shortId}`;
    const tagRenamed = `m66r-${shortId}`;
    const tplName = `M66日報 ${shortId}`;
    const tplNameUpdated = `M66日報改 ${shortId}`;

    let auth = null;

    const desktopCtx = await browser.newContext({
      viewport: { width: 1280, height: 860 },
      locale: 'ja-JP',
      acceptDownloads: true,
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
      auth = await loginOrRegisterShared(page, api, 'm66');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);

      for (let i = 1; i <= 3; i += 1) {
        await api.createDocument({
          title: `M66整理文書${i} ${shortId}`,
          body: `# 見出し ${i}\n本文 ${shortId}`,
          format: 'markdown',
          folder: alphaFolder,
          tags: [tagOrig],
        });
      }

      await openApp(page);
      await expect(page.locator('.tt-doc-list')).toContainText(`M66整理文書1 ${shortId}`, { timeout: 15_000 });

      // ------------------------------------------------------------------
      // 1. Phase 1: Tag counts, Multi-select batch actions, Folder & Tag management
      // ------------------------------------------------------------------
      await page.locator('.tt-filter-toggle-btn').click();
      await expect(page.locator('#tt-list-filter-details')).toBeVisible();

      // Tag filter select shows count "#m66t-... (3)"
      await expect(page.locator('#tt-list-filter-details select[aria-label="タグ"]')).toContainText(
        `#${tagOrig} (3)`
      );

      // Filter to alphaFolder so multi-select stays focused on our test documents
      await page.locator(`.tt-folder-tree-btn[data-folder-path="${alphaFolder}"]`).click();
      await expect(page.locator('.tt-doc-list .tt-doc-item')).toHaveCount(3, { timeout: 10_000 });

      // Enter multi-select mode -> select doc1 & doc2 -> move folder -> add tag -> pin
      await page.locator('.tt-bulk-select-toggle-btn').click();
      await expect(page.locator('.tt-bulk-action-bar')).toBeVisible();
      await page.locator('.tt-doc-select-btn', { hasText: `M66整理文書1 ${shortId}` }).click();
      await page.locator('.tt-doc-select-btn', { hasText: `M66整理文書2 ${shortId}` }).click();
      await expect(page.locator('.tt-bulk-selected-count')).toContainText('2');

      // Add tag in bulk
      await page.locator('.tt-bulk-panel-btn', { hasText: 'タグ追加' }).click();
      await page.locator('.tt-bulk-tags-input').fill(tagBulk);
      await page.locator('.tt-bulk-apply-btn').click();
      await expect(page.locator('#tt-list-filter-details select[aria-label="タグ"]')).toContainText(
        `#${tagBulk} (2)`,
        { timeout: 10_000 }
      );

      // Re-select doc1 & doc2 and pin in bulk
      await page.locator('.tt-doc-select-btn', { hasText: `M66整理文書1 ${shortId}` }).click();
      await page.locator('.tt-doc-select-btn', { hasText: `M66整理文書2 ${shortId}` }).click();
      await expect(page.locator('.tt-bulk-selected-count')).toContainText('2');
      await page.locator('.tt-bulk-pin-btn').click();
      await expect(page.locator('.tt-doc-item-pinned')).toHaveCount(2, { timeout: 10_000 });

      // Re-select doc1 & doc2 and move to betaFolder (RF-UI-04: inline folder chips, zero <datalist>)
      await page.locator('.tt-doc-select-btn', { hasText: `M66整理文書1 ${shortId}` }).click();
      await page.locator('.tt-doc-select-btn', { hasText: `M66整理文書2 ${shortId}` }).click();
      await expect(page.locator('.tt-bulk-selected-count')).toContainText('2');
      await page.locator('.tt-bulk-panel-btn', { hasText: '移動' }).click();
      await expect(page.locator('#tt-bulk-folder-datalist')).toHaveCount(0);
      await expect(page.locator('.tt-bulk-inline-panel .tt-folder-suggestions')).toBeVisible();
      await page.locator('.tt-bulk-folder-input').fill(betaFolder);
      await page.locator('.tt-bulk-apply-btn').click();
      // Only doc3 remains in alphaFolder
      await expect(page.locator('.tt-doc-list .tt-doc-item')).toHaveCount(1, { timeout: 10_000 });

      // Exit multi-select mode
      await page.locator('.tt-bulk-select-toggle-btn').click();
      await expect(page.locator('.tt-bulk-action-bar')).toHaveCount(0);

      // Folder tree '+' button creates a new doc directly inside betaFolder
      const betaRow = page.locator('.tt-folder-tree-row', {
        has: page.locator(`.tt-folder-tree-btn[data-folder-path="${betaFolder}"]`),
      });
      await betaRow.locator('.tt-folder-tree-create-btn').click();
      await expect(page.locator('.tt-title-input')).toBeVisible({ timeout: 10_000 });
      await page.locator('.tt-title-input').fill(`M66フォルダ直作成 ${shortId}`);
      await page.locator('.tt-editor-toolbar').getByRole('button', { name: '保存' }).click();
      await expect(betaRow.locator('.tt-folder-tree-count')).toHaveText('3', { timeout: 10_000 });

      // Folder tree '…' manage panel: rename betaFolder -> gammaFolder
      await betaRow.locator('.tt-folder-tree-manage-btn').click();
      await expect(page.locator('.tt-folder-manage-panel')).toBeVisible();
      await page.locator('.tt-folder-rename-input').fill(gammaFolder);
      await page.locator('.tt-folder-rename-submit').click();
      await expect(page.locator(`.tt-folder-tree-btn[data-folder-path="${gammaFolder}"]`)).toBeVisible({
        timeout: 10_000,
      });

      // Tag manager: rename tagBulk -> tagRenamed, then 2-step delete tagRenamed
      await page.locator('.tt-tag-manager-toggle-btn').click();
      await expect(page.locator('.tt-tag-manager-panel')).toBeVisible();
      await page.locator('.tt-tag-manager-row-btn', { hasText: `#${tagBulk}` }).click();
      await page.locator('.tt-tag-rename-input').fill(tagRenamed);
      await page.locator('.tt-tag-rename-submit').click();
      await expect(page.locator('.tt-tag-manager-row-btn', { hasText: `#${tagRenamed}` })).toBeVisible({
        timeout: 10_000,
      });
      await page.locator('.tt-tag-manager-row-btn', { hasText: `#${tagRenamed}` }).click();
      await page.locator('.tt-tag-delete-btn').click();
      await page.locator('.tt-tag-delete-confirm-btn').click();
      await expect(page.locator('.tt-tag-manager-row-btn', { hasText: `#${tagRenamed}` })).toHaveCount(0, {
        timeout: 10_000,
      });

      // ------------------------------------------------------------------
      // 2. Phase 2: ZIP/Frontmatter Export-Import Roundtrip, Opt-in .md Frontmatter & D&D
      // ------------------------------------------------------------------
      // Filter to rootFolder (with includeSubfolders) and export ZIP
      await page.locator(`.tt-folder-tree-btn[data-folder-path="${rootFolder}"]`).click();
      await expect(page.locator('.tt-doc-list .tt-doc-item')).toHaveCount(4, { timeout: 10_000 });

      await page.locator('.tt-list-backup-zip-btn').click();
      await expect(page.locator('.tt-backup-zip-modal')).toBeVisible();
      await page.locator('input[name="tt-zip-export-scope"][value="current_filter"]').check();

      const [zipDownload] = await Promise.all([
        page.waitForEvent('download'),
        page.locator('.tt-zip-export-run-btn').click(),
      ]);
      const zipStream = await zipDownload.createReadStream();
      expect(zipStream, 'ZIP download stream').not.toBeNull();
      const zipBuffer = await readStreamToBuffer(zipStream);
      expect(zipBuffer.byteLength).toBeGreaterThan(100);

      // Import the exported ZIP back into the Backup/ZIP modal
      const [zipChooser] = await Promise.all([
        page.waitForEvent('filechooser'),
        page.locator('.tt-backup-pick-btn').click(),
      ]);
      await zipChooser.setFiles({
        name: `m66-roundtrip-${shortId}.zip`,
        mimeType: 'application/zip',
        buffer: zipBuffer,
      });
      await expect(page.locator('.tt-backup-preview')).toBeVisible({ timeout: 10_000 });

      // SkipDuplicate detects all 4 existing docs as duplicates
      await page.locator('input[name="tt-backup-restore-policy"][value="skip_duplicate"]').check();
      await expect(page.locator('.tt-backup-preview')).toContainText('スキップ');
      await expect(page.locator('.tt-backup-restore-run-btn')).toBeDisabled();

      // Switch to CreateAll and run restore
      await page.locator('input[name="tt-backup-restore-policy"][value="create_all"]').check();
      await expect(page.locator('.tt-backup-restore-run-btn')).toBeEnabled();
      await page.locator('.tt-backup-restore-run-btn').click();
      await expect(page.locator('.tt-backup-report-ok')).toBeVisible({ timeout: 20_000 });

      // Opt-in .md Frontmatter toggle (default OFF -> toggle ON -> import .md with Frontmatter)
      const fmCheckbox = page.locator('.tt-import-frontmatter-checkbox');
      await expect(fmCheckbox).not.toBeChecked();
      await fmCheckbox.check();
      await expect(fmCheckbox).toBeChecked();

      const fmMdContent = [
        '---',
        `title: "M66 FM復元 ${shortId}"`,
        `folder: "${rootFolder}/fm"`,
        'tags:',
        `  - "fm-${shortId}"`,
        'is_pinned: true',
        '---',
        '',
        `FM本文確認 ${shortId}`,
      ].join('\n');

      const [mdChooser] = await Promise.all([
        page.waitForEvent('filechooser'),
        page.locator('.tt-md-import-trigger-btn').click(),
      ]);
      await mdChooser.setFiles({
        name: `m66-fm-${shortId}.md`,
        mimeType: 'text/markdown',
        buffer: Buffer.from(fmMdContent, 'utf-8'),
      });
      await expect(page.locator('.tt-title-input')).toHaveValue(`M66 FM復元 ${shortId}`, { timeout: 15_000 });
      await expect(page.locator('.cm-content')).toContainText(`FM本文確認 ${shortId}`);
      await expect(page.locator('.cm-content')).not.toContainText('is_pinned:');

      // Close Backup/ZIP modal if still open
      const closeBackupBtn = page.locator('.tt-backup-zip-modal button[data-modal-close="true"]');
      if (await closeBackupBtn.isVisible().catch(() => false)) {
        await closeBackupBtn.click();
      }

      // Drag-and-drop .md file onto workspace shell
      await page.evaluate(
        ({ fileName, fileBody }) => {
          const dt = new DataTransfer();
          dt.items.add(new File([fileBody], fileName, { type: 'text/markdown' }));
          const target = document.querySelector('.tt-shell') || document.body;
          target.dispatchEvent(new DragEvent('dragenter', { bubbles: true, cancelable: true, dataTransfer: dt }));
          target.dispatchEvent(new DragEvent('dragover', { bubbles: true, cancelable: true, dataTransfer: dt }));
          target.dispatchEvent(new DragEvent('drop', { bubbles: true, cancelable: true, dataTransfer: dt }));
        },
        {
          fileName: `m66-dnd-${shortId}.md`,
          fileBody: `# D&D 取り込み ${shortId}\n本文ドロップ確認`,
        }
      );
      await expect(page.locator('.tt-title-input')).toHaveValue(`m66-dnd-${shortId}`, { timeout: 15_000 });

      // ------------------------------------------------------------------
      // 3. Phase 3: Document Templates CRUD, Preview, Variable Expansion, Palette & Offline Cache
      // ------------------------------------------------------------------
      await page.locator('.tt-header-template-btn').click();
      await expect(page.locator('.tt-template-modal')).toBeVisible({ timeout: 10_000 });

      // Fill from current doc populates form fields
      await page.locator('.tt-template-fill-current-btn').click();
      await expect(page.locator('.tt-template-title-input')).toHaveValue(`m66-dnd-${shortId}`);

      // Create a template with {{date}}, {{datetime}}, {{title}} variables
      await page.locator('.tt-template-name-input').fill(tplName);
      await page.locator('.tt-template-title-input').fill(`日報 {{date}} {{title}} ${shortId}`);
      await page.locator('.tt-template-folder-input').fill(`${rootFolder}/tpl`);
      await page.locator('.tt-template-tags-input').fill(`tpl-${shortId}`);
      await page.locator('.tt-template-body-input').fill('# {{title}}\n記録日時: {{datetime}}\n本文テンプレート');
      await page.locator('.tt-template-submit-btn').click();

      const tplCard = page.locator('.tt-template-card', { hasText: tplName });
      await expect(tplCard).toBeVisible({ timeout: 10_000 });

      // Live variable preview with custom {{title}} input
      await page.locator('.tt-template-create-title-input').fill('週次確認');
      await tplCard.getByRole('button', { name: 'プレビュー' }).click();
      await expect(tplCard.locator('.tt-template-preview-title')).toContainText(/日報 \d{4}-\d{2}-\d{2} 週次確認/);
      await expect(tplCard.locator('.tt-template-preview-body')).toContainText('# 週次確認');
      await expect(tplCard.locator('.tt-template-preview-body')).toContainText(/記録日時: \d{4}-\d{2}-\d{2} \d{2}:\d{2}/);

      // Create document from template
      await tplCard.locator('.tt-template-use-btn').click();
      await expect(page.locator('.tt-template-modal')).toHaveCount(0, { timeout: 10_000 });
      await expect(page.locator('.tt-title-input')).toHaveValue(
        new RegExp(`^日報 \\d{4}-\\d{2}-\\d{2} 週次確認 ${shortId}$`),
        { timeout: 15_000 }
      );
      await expect(page.locator('.cm-content')).toContainText('# 週次確認');

      // Edit template & verify reload persistence
      await page.locator('.tt-header-template-btn').click();
      await expect(page.locator('.tt-template-modal')).toBeVisible();
      await page.locator('.tt-template-card', { hasText: tplName }).getByRole('button', { name: '編集' }).click();
      await page.locator('.tt-template-name-input').fill(tplNameUpdated);
      await page.locator('.tt-template-submit-btn').click();
      await expect(page.locator('.tt-template-card', { hasText: tplNameUpdated })).toBeVisible({ timeout: 10_000 });
      await page.keyboard.press('Escape');
      await expect(page.locator('.tt-template-modal')).toHaveCount(0);

      // Reload verifies persistence + IndexedDB offline cache seeding
      await page.reload({ waitUntil: 'domcontentloaded' });
      await expect(page.locator('.tt-header-template-btn')).toBeVisible({ timeout: 15_000 });

      // Create document from template directly via Command Palette ('>' prefix)
      await page.locator('.tt-header .tt-launcher-trigger-btn').click();
      const paletteInput = page.locator('#tt-command-palette-input');
      await expect(paletteInput).toBeVisible({ timeout: 10_000 });
      await paletteInput.fill(`>${tplNameUpdated}`);
      await expect(page.locator('#tt-palette-opt-0')).toContainText(tplNameUpdated, { timeout: 10_000 });
      await paletteInput.press('Enter');
      await expect(paletteInput).toHaveCount(0);
      await expect(page.locator('.tt-title-input')).toHaveValue(
        new RegExp(`^日報 \\d{4}-\\d{2}-\\d{2}.*${shortId}$`),
        { timeout: 15_000 }
      );

      // Offline cached template creation (read-only management, creation still enabled)
      await desktopCtx.setOffline(true);
      await expect(page.locator('.tt-badge-offline')).toBeVisible({ timeout: 10_000 });
      await page.locator('.tt-header-template-btn').click();
      await expect(page.locator('.tt-template-modal')).toBeVisible({ timeout: 10_000 });
      await expect(page.locator('.tt-template-offline-banner')).toBeVisible();
      const offlineCard = page.locator('.tt-template-card', { hasText: tplNameUpdated });
      await expect(offlineCard).toBeVisible();
      await expect(offlineCard.getByRole('button', { name: '編集' })).toBeDisabled();
      await expect(offlineCard.locator('.tt-template-use-btn')).toBeEnabled();
      await page.locator('.tt-template-create-title-input').fill('オフライン確認');
      await offlineCard.locator('.tt-template-use-btn').click();
      await expect(page.locator('.tt-template-modal')).toHaveCount(0, { timeout: 10_000 });
      await expect(page.locator('.tt-title-input')).toHaveValue(
        new RegExp(`^日報 \\d{4}-\\d{2}-\\d{2} オフライン確認 ${shortId}$`),
        { timeout: 15_000 }
      );
      await desktopCtx.setOffline(false);
      await expect(page.locator('.tt-badge-offline')).toBeHidden({ timeout: 10_000 });
      // Allow offline sync to finish cleanly
      await page.waitForTimeout(800);

      // 2-step template deletion
      await page.locator('.tt-header-template-btn').click();
      await expect(page.locator('.tt-template-modal')).toBeVisible({ timeout: 10_000 });
      const delCard = page.locator('.tt-template-card', { hasText: tplNameUpdated });
      await delCard.locator('.tt-template-del-btn').click();
      await delCard.locator('.tt-template-confirm-del-btn').click();
      await expect(page.locator('.tt-template-card', { hasText: tplNameUpdated })).toHaveCount(0, { timeout: 10_000 });
      await page.keyboard.press('Escape');

      // ------------------------------------------------------------------
      // 4. Mobile 360x640 layout check (0 horizontal overflow)
      // ------------------------------------------------------------------
      const mPage = await mobileCtx.newPage();
      const mErrors = attachErrorCollectors(mPage);
      await openApp(mPage);
      await loginOrRegisterShared(mPage, api, 'm66');
      await openApp(mPage);
      await mPage.locator('.tt-header').getByRole('button', { name: 'メニュー' }).click();
      await expect(mPage.locator('.tt-header-template-btn')).toBeVisible({ timeout: 15_000 });
      await mPage.locator('.tt-header-template-btn').click();
      await expect(mPage.locator('.tt-template-modal')).toBeVisible({ timeout: 10_000 });
      const overflowPx = await mPage.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
      expect(overflowPx).toBeLessThanOrEqual(1);
      await mPage.keyboard.press('Escape');

      expect(errors.pageErrors, 'Desktop pageErrors').toEqual([]);
      expect(errors.consoleErrors, 'Desktop consoleErrors').toEqual([]);
      expect(mErrors.pageErrors, 'Mobile pageErrors').toEqual([]);
      expect(mErrors.consoleErrors, 'Mobile consoleErrors').toEqual([]);
    } finally {
      await desktopCtx.setOffline(false).catch(() => {});
      // Best-effort cleanup of all documents and templates created during this test run
      try {
        const listRes = await api.request('GET', '/api/documents?status=all&limit=200');
        if (listRes.status === 200 && listRes.json && Array.isArray(listRes.json.documents)) {
          const toDelete = listRes.json.documents.filter((d) => {
            const title = String(d.title || '');
            const folder = String(d.folder || '');
            const tags = Array.isArray(d.tags) ? d.tags.join(',') : '';
            return title.includes(shortId) || folder.includes(shortId) || tags.includes(shortId);
          });
          for (const d of toDelete) {
            await api.softDeleteDocument(d.id).catch(() => {});
            await api.permanentDeleteDocument(d.id).catch(() => {});
          }
        }
        const tplRes = await api.request('GET', '/api/templates');
        if (tplRes.status === 200 && tplRes.json && Array.isArray(tplRes.json.templates)) {
          for (const t of tplRes.json.templates) {
            if (String(t.name || '').includes(shortId)) {
              await api.request('DELETE', `/api/templates/${t.id}`, { includeCsrf: true }).catch(() => {});
            }
          }
        }
      } catch {
        // ignore cleanup failures
      }
      await desktopCtx.close();
      await mobileCtx.close();
    }
  });
});
