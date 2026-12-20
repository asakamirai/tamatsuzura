import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  closeSettingsModal,
  createNewDocumentViaUi,
  getEditorBody,
  loginOrRegisterShared,
  openApp,
  openSettingsModal,
  openToolbarMoreMenu,
  saveDocumentViaUi,
  setEditorBody,
  waitForDraftSaved,
} from '../helpers/live.mjs';

test.describe('MT-5 / MT-6 / MT-7 / MT-10 / MT-14 / MT-23 / MT-31: Drafts, Transfer, Revisions & Extensions', () => {
  test('IndexedDB draft recovery/404 rescue, Export/Import, Revision history/compare/restore & Extensions', async ({ page }) => {
    const { pageErrors, consoleErrors } = attachErrorCollectors(page);
    const api = new LiveApiClient();

    await openApp(page);
    const { creds, usingExisting } = await loginOrRegisterShared(page, api, 'ui3');
    test.skip(!creds, 'registration_enabled=false and no existing credentials supplied');

    await api.login(creds.username, creds.password);
    const origPrefs = await api.captureUserPreferencesForRestore();
    const existingIdsBefore = new Set(
      usingExisting ? (await api.listDocuments('status=all&limit=200')).documents.map((d) => d.id) : []
    );

    try {
      // MT-31: Access extension settings with no document selected & verify param persistence across reload
      await openSettingsModal(page, 'extensions');
      await expect(page.locator('.tt-ext-panel')).toContainText('文書を開くと拡張コマンドを実行できます');
      // Enable "テキスト変換" extension
      const transformCard = page.locator('.tt-ext-card', {
        has: page.locator('.tt-ext-card-name', { hasText: 'テキスト変換' }),
      });
      await transformCard.locator('.tt-ext-card-head input[type="checkbox"]').check();
      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
      await openSettingsModal(page, 'extensions');
      await expect(
        page.locator('.tt-ext-card', { has: page.locator('.tt-ext-card-name', { hasText: 'テキスト変換' }) }).locator('.tt-ext-card-head input[type="checkbox"]')
      ).toBeChecked();
      await closeSettingsModal(page);

      // MT-5: IndexedDB draft auto-save, reload restore, discard
      await createNewDocumentViaUi(page);
      await page.locator('.tt-title-input').fill('ドラフト検証');
      await setEditorBody(page, '保存済みの初期本文');
      await saveDocumentViaUi(page);

      await setEditorBody(page, '未保存の追記内容（リロード耐性確認）');
      await waitForDraftSaved(page);

      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
      await expect(page.locator('.tt-banner-info')).toContainText('未保存ドラフトを復元しました');
      expect(await getEditorBody(page)).toContain('未保存の追記内容（リロード耐性確認）');
      await page.locator('.tt-banner-info').getByRole('button', { name: 'ドラフトを破棄' }).click();
      await expect(page.locator('.tt-toast')).toContainText('ローカルの未保存ドラフトを破棄しました');
      await expect.poll(() => getEditorBody(page)).toBe('保存済みの初期本文');

      // MT-5 Step 6: Stale draft protection when server updated externally
      const listBefore = await api.listDocuments('q=' + encodeURIComponent('ドラフト検証'));
      const draftDocId = listBefore.documents[0].id;
      await setEditorBody(page, '別更新前のローカルドラフト');
      await waitForDraftSaved(page);
      await api.updateDocument(draftDocId, {
        title: 'ドラフト検証',
        body: 'サーバ側の新しい本文',
        format: 'markdown',
        folder: null,
        tags: [],
      });
      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
      await expect(page.locator('.tt-banner-warn')).toContainText('更新前のローカル未保存ドラフトが残っています');
      await page.locator('.tt-banner-warn').getByRole('button', { name: 'ドラフトを破棄' }).click();
      await expect(page.locator('.tt-toast')).toContainText('ローカルの未保存ドラフトを破棄しました');
      await expect.poll(() => getEditorBody(page)).toBe('サーバ側の新しい本文');

      // MT-5 Step 7: 404 orphaned draft rescue
      await setEditorBody(page, '削除前に編集していた内容');
      await waitForDraftSaved(page);
      await api.softDeleteDocument(draftDocId);
      await api.permanentDeleteDocument(draftDocId);
      await page.reload({ waitUntil: 'domcontentloaded' });
      await page.locator('.tt-shell').waitFor({ state: 'visible', timeout: 30_000 });
      await expect(page.locator('.tt-banner-warn')).toContainText('元の文書がサーバ上に見つかりませんでした');
      await page.locator('.tt-banner-warn').getByRole('button', { name: '新規文書として復元' }).click();
      await page.locator('.cm-content').waitFor({ state: 'visible', timeout: 15_000 });
      await expect.poll(() => getEditorBody(page)).toContain('削除前に編集していた内容');

      // MT-5 Step 8: Export single Markdown file via Track 1 unified export modal
      const exportMore = await openToolbarMoreMenu(page);
      await exportMore.getByRole('button', { name: 'エクスポート・変換' }).click();
      const exportModal = page.locator('.tt-export-modal');
      await expect(exportModal).toBeVisible({ timeout: 10_000 });
      await exportModal.locator('select.tt-select').first().selectOption('original');
      const downloadPromise = page.waitForEvent('download');
      await exportModal.getByRole('button', { name: '変換してダウンロード' }).click();
      const download = await downloadPromise;
      expect(download.suggestedFilename()).toMatch(/\.md$/);
      await expect(exportModal).toHaveCount(0);

      // MT-5 Step 9-10 & MT-14: Multi-file import & invalid UTF-8 rejection via Track 2 Backup/Import modal
      const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'tt-e2e-imp-'));
      const mdFile = path.join(tmpDir, 'インポート確認.md');
      const txtFile = path.join(tmpDir, 'メモ.txt');
      const binFile = path.join(tmpDir, 'broken.bin');
      fs.writeFileSync(mdFile, '# 取り込み見出し\n\nテスト本文', 'utf8');
      fs.writeFileSync(txtFile, 'プレーンテキスト内容', 'utf8');
      fs.writeFileSync(binFile, Buffer.from([0x89, 0x50, 0x4e, 0x47, 0xff, 0xfe, 0x00, 0x01]));

      try {
        await page.locator('.tt-sidebar .tt-list-backup-zip-btn').click();
        const backupModal = page.locator('.tt-backup-zip-modal');
        await expect(backupModal).toBeVisible({ timeout: 10_000 });
        const [fcMulti] = await Promise.all([
          page.waitForEvent('filechooser'),
          backupModal.locator('.tt-md-import-trigger-btn').click(),
        ]);
        await fcMulti.setFiles([mdFile, txtFile]);
        await expect(page.locator('.tt-toast')).toContainText('2 件のファイルをインポートしました');

        await page.locator('.tt-sidebar .tt-list-backup-zip-btn').click();
        await expect(backupModal).toBeVisible({ timeout: 10_000 });
        const [fcBin] = await Promise.all([
          page.waitForEvent('filechooser'),
          backupModal.locator('.tt-md-import-trigger-btn').click(),
        ]);
        await fcBin.setFiles([binFile]);
        await expect(page.locator('.tt-banner-error')).toContainText('UTF-8 テキストとして読み込めないファイル');
      } finally {
        fs.rmSync(tmpDir, { recursive: true, force: true });
      }

      // MT-14: Bulk export JSON backup via Track 2 Backup/Import modal
      await page.locator('.tt-sidebar .tt-list-backup-zip-btn').click();
      const bulkBackupModal = page.locator('.tt-backup-zip-modal');
      await expect(bulkBackupModal).toBeVisible({ timeout: 10_000 });
      const bulkDownloadPromise = page.waitForEvent('download');
      await bulkBackupModal.locator('.tt-json-backup-run-btn').click();
      const bulkDownload = await bulkDownloadPromise;
      expect(bulkDownload.suggestedFilename()).toMatch(/^tamatsuzura-backup-\d{4}-\d{2}-\d{2}\.json$/);
      const bulkPath = await bulkDownload.path();
      const backupJson = JSON.parse(fs.readFileSync(bulkPath, 'utf8'));
      expect(Array.isArray(backupJson.documents)).toBe(true);
      expect(backupJson.documents.length).toBeGreaterThanOrEqual(2);
      if (await bulkBackupModal.isVisible().catch(() => false)) {
        await bulkBackupModal.locator('[data-modal-close="true"]').click();
        await expect(bulkBackupModal).toHaveCount(0);
      }

      // MT-6 & MT-10: Revision history, 2-way compare, rollback
      await createNewDocumentViaUi(page);
      await page.locator('.tt-title-input').fill('履歴テスト v1');
      await setEditorBody(page, '1行目\n初版の内容');
      await saveDocumentViaUi(page);
      await expect(page.locator('.tt-statusbar')).toContainText('r2');

      await page.locator('.tt-title-input').fill('履歴テスト v2');
      await setEditorBody(page, '1行目\n第2版へ更新');
      await saveDocumentViaUi(page);
      await expect(page.locator('.tt-statusbar')).toContainText('r3');

      const histMore = await openToolbarMoreMenu(page);
      await histMore.getByRole('button', { name: '履歴', exact: true }).click();
      await expect(page.locator('.tt-history-panel')).toContainText('編集履歴');
      await page.locator('.tt-history-panel').getByRole('tab', { name: '2版比較' }).click();
      await expect(page.locator('.tt-history-panel')).toContainText('タイトル変更あり');

      // Select r2 and restore
      await page.locator('.tt-history-list-col button', { hasText: 'r2' }).first().click();
      await page.locator('.tt-history-panel').getByRole('button', { name: 'この版へ復元' }).click();
      await page.locator('.tt-modal-card').getByRole('button', { name: 'この版へ復元する' }).click();
      await expect(page.locator('.tt-toast')).toContainText('選択したリビジョンへ復元しました');
      await page.locator('.tt-history-panel').getByRole('button', { name: '閉じる' }).click();
      await expect(page.locator('.tt-statusbar')).toContainText('r4');
      await expect.poll(() => getEditorBody(page)).toContain('初版の内容');

      // MT-7 & MT-23 & MT-31 & MT-36: Extensions (MarkdownFormatter, TOC with quote heading, text-transform, Command Palette)
      await createNewDocumentViaUi(page);
      await page.locator('.tt-title-input').fill('拡張検証');
      await setEditorBody(
        page,
        [
          '##   見出しテスト   ',
          '#タグ保護',
          '',
          '> # Title',
          '# Title',
          '* 項目B',
          '* 項目A',
          'Ｔａｍａ　１２３',
        ].join('\n')
      );

      await openSettingsModal(page, 'extensions');
      await page.locator('.tt-ext-card', { hasText: 'Markdown 整形' }).getByRole('button', { name: 'Markdown 書式整形' }).click();
      await expect(page.locator('.tt-toast')).toContainText('Markdown の書式を整形しました');
      await page.locator('.tt-ext-card', { hasText: 'Markdown 整形' }).getByRole('button', { name: '目次 (TOC) を生成・更新' }).click();
      await expect(page.locator('.tt-toast')).toContainText('目次 (TOC) を生成・更新しました');
      await closeSettingsModal(page);

      // Command palette execution via unified header launcher for fullwidth->halfwidth
      await page.locator('.tt-header .tt-launcher-trigger-btn').click();
      await page.locator('.tt-command-palette').getByRole('tab', { name: 'コマンド' }).click();
      await page.locator('#tt-command-palette-input').fill('全角');
      await page.locator('.tt-modal-card').getByRole('button', { name: /全角英数を半角へ統一/ }).click();
      await expect(page.locator('.tt-toast')).toContainText('全角英数字を半角へ統一しました');

      const extBody = await getEditorBody(page);
      expect(extBody).toContain('<!-- TOC -->');
      expect(extBody).toContain('## 見出しテスト');
      expect(extBody).toContain('#タグ保護');
      expect(extBody).toContain('- 項目B');
      expect(extBody).toContain('Tama 123');
      expect(extBody).toContain('#tt-md-h-title');
      expect(extBody).toContain('#tt-md-h-title-1');

      // Preview must hide <!-- TOC --> and contain matching heading anchor IDs
      await page.getByRole('tab', { name: 'プレビュー' }).click();
      const preview = page.locator('.tt-preview-pane');
      await expect(preview).not.toContainText('<!-- TOC -->');
      await expect(preview.locator('#tt-md-h-title')).toBeVisible();
      await expect(preview.locator('#tt-md-h-title-1')).toBeVisible();

      expect(pageErrors).toEqual([]);
      expect(consoleErrors).toEqual([]);
    } finally {
      await api.restoreUserPreferences(origPrefs).catch(() => {});
      if (usingExisting) {
        const after = await api.listDocuments('status=all&limit=200').catch(() => ({ documents: [] }));
        for (const doc of after.documents) {
          if (!existingIdsBefore.has(doc.id)) {
            await api.softDeleteDocument(doc.id).catch(() => {});
            await api.permanentDeleteDocument(doc.id).catch(() => {});
          }
        }
      }
    }
  });
});
