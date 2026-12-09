import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import zlib from 'node:zlib';
import { test, expect } from '@playwright/test';
import {
  LiveApiClient,
  attachErrorCollectors,
  getExtraHeaders,
  loginOrRegisterShared,
  openApp,
} from '../helpers/live.mjs';

const utf8Decoder = new TextDecoder('utf-8', { fatal: true });

// Minimal independent PKZIP parser for real browser-downloaded ZIP verification.
function extractZipEntries(buf) {
  const view = new DataView(buf.buffer, buf.byteOffset, buf.byteLength);
  if (buf.byteLength < 22) {
    throw new Error(`ZIP too short: ${buf.byteLength} bytes`);
  }
  const eocdOffset = buf.byteLength - 22;
  if (view.getUint32(eocdOffset, true) !== 0x06054b50) {
    throw new Error('Missing PKZIP EOCD signature');
  }
  const entryCount = view.getUint16(eocdOffset + 10, true);
  const cdSize = view.getUint32(eocdOffset + 12, true);
  const cdOffset = view.getUint32(eocdOffset + 16, true);
  if (cdOffset + cdSize !== eocdOffset) {
    throw new Error('Invalid Central Directory bounds');
  }

  const entries = [];
  let pos = cdOffset;
  for (let i = 0; i < entryCount; i += 1) {
    if (view.getUint32(pos, true) !== 0x02014b50) {
      throw new Error(`Invalid Central Directory header at ${pos}`);
    }
    const flags = view.getUint16(pos + 8, true);
    const method = view.getUint16(pos + 10, true);
    const compSize = view.getUint32(pos + 20, true);
    const uncompSize = view.getUint32(pos + 24, true);
    const nameLen = view.getUint16(pos + 28, true);
    const extraLen = view.getUint16(pos + 30, true);
    const commentLen = view.getUint16(pos + 32, true);
    const localOffset = view.getUint32(pos + 42, true);

    const name = utf8Decoder.decode(buf.subarray(pos + 46, pos + 46 + nameLen));
    pos += 46 + nameLen + extraLen + commentLen;

    if (view.getUint32(localOffset, true) !== 0x04034b50) {
      throw new Error(`Invalid Local File Header at ${localOffset}`);
    }
    const localNameLen = view.getUint16(localOffset + 26, true);
    const localExtraLen = view.getUint16(localOffset + 28, true);
    const dataStart = localOffset + 30 + localNameLen + localExtraLen;
    const rawPayload = buf.subarray(dataStart, dataStart + compSize);
    const plainBytes =
      method === 0
        ? rawPayload
        : method === 8
          ? zlib.inflateRawSync(rawPayload)
          : (() => {
              throw new Error(`Unsupported ZIP method: ${method}`);
            })();
    if (plainBytes.byteLength !== uncompSize) {
      throw new Error(`Uncompressed length mismatch for ${name}`);
    }
    entries.push({
      name,
      flags,
      method,
      text: utf8Decoder.decode(plainBytes),
    });
  }
  return entries;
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

test.describe('MT-66: JSON Backup Restore Import & Folder-Hierarchy ZIP Bulk Export (M52)', () => {
  test('verifies folder-hierarchy ZIP export with YAML Frontmatter & scope filtering, JSON backup restore roundtrip (invalid rejection, SkipDuplicate, CreateAll preserving pin/folder/tags/format), and 360px/320px responsive modal layouts', async ({
    browser,
  }) => {
    test.setTimeout(150_000);
    const api = new LiveApiClient();
    const runTag = `m52e2e-${Date.now().toString(36)}`;
    const novelFolder = `小説_${runTag}/第一章`;
    const memoFolder = `メモ_${runTag}`;
    const sharedTitle = `M52章タイトル_${runTag}`;
    const memoTitle = `M52設定メモ_${runTag}`;
    let auth = null;
    const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'tamatsuzura-m52-'));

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
      auth = await loginOrRegisterShared(page, api, 'm52');
      test.skip(!auth.creds, 'Registration disabled and no existing credentials provided');
      await api.login(auth.creds.username, auth.creds.password);

      const doc1 = await api.createDocument({
        title: sharedTitle,
        body: '# 第一章\n|漢字《かんじ》と《《傍点》》。',
        format: 'markdown',
        folder: novelFolder,
        tags: ['長編', runTag],
        is_pinned: true,
      });
      const doc2 = await api.createDocument({
        title: memoTitle,
        body: '設定メモ本文\n2行目',
        format: 'plain_text',
        folder: memoFolder,
        tags: [runTag],
        is_pinned: false,
      });
      // Second doc with same title/folder/format to verify ZIP -2.md deduplication
      const doc3 = await api.createDocument({
        title: sharedTitle,
        body: '別稿の本文',
        format: 'markdown',
        folder: novelFolder,
        tags: [runTag],
        is_pinned: false,
      });

      await openApp(page);
      await expect(page.locator('.tt-doc-list')).toContainText(sharedTitle);
      await expect(page.locator('.tt-doc-list')).toContainText(memoTitle);

      // Verify existing 一括保存 button remains intact alongside new 復元・ZIP button
      const sidebar = page.locator('.tt-sidebar');
      await expect(sidebar.getByRole('button', { name: '一括保存', exact: true })).toBeVisible();
      const openModalBtn = sidebar.locator('.tt-list-backup-zip-btn');
      await expect(openModalBtn).toBeVisible();

      // 1. Export full active ZIP archive and verify extracted folder hierarchy, deduplication, UTF-8 flag & YAML Frontmatter
      await openModalBtn.click();
      const modal = page.locator('.tt-backup-zip-modal');
      await expect(modal).toBeVisible();

      const [allZipDownload] = await Promise.all([
        page.waitForEvent('download'),
        modal.locator('.tt-zip-export-run-btn').click(),
      ]);
      expect(allZipDownload.suggestedFilename()).toMatch(/^tamatsuzura-archive-\d{4}-\d{2}-\d{2}\.zip$/);
      const allZipPath = await allZipDownload.path();
      const allEntries = extractZipEntries(fs.readFileSync(allZipPath));

      const novelEntries = allEntries.filter((e) => e.name.startsWith(`${novelFolder}/`));
      expect(novelEntries.length).toBe(2);
      const novelNames = novelEntries.map((e) => e.name).sort();
      expect(novelNames).toEqual([
        `${novelFolder}/${sharedTitle}-2.md`,
        `${novelFolder}/${sharedTitle}.md`,
      ]);
      for (const ne of novelEntries) {
        expect(ne.flags & 0x0800).toBe(0x0800);
      }
      const pinnedNovelEntry = novelEntries.find((e) => e.text.includes('is_pinned: true'));
      expect(pinnedNovelEntry).toBeTruthy();
      expect(pinnedNovelEntry.text).toContain(`title: "${sharedTitle}"`);
      expect(pinnedNovelEntry.text).toContain('format: "markdown"');
      expect(pinnedNovelEntry.text).toContain(`folder: "${novelFolder}"`);
      expect(pinnedNovelEntry.text).toContain('- "長編"');
      expect(pinnedNovelEntry.text).toContain('|漢字《かんじ》と《《傍点》》。');

      const memoEntry = allEntries.find((e) => e.name === `${memoFolder}/${memoTitle}.txt`);
      expect(memoEntry).toBeTruthy();
      expect(memoEntry.text).toContain('format: "plain_text"');
      expect(memoEntry.text).toContain('is_pinned: false');
      expect(memoEntry.text).toContain('設定メモ本文\n2行目');

      await modal.getByRole('button', { name: '閉じる' }).click();
      await expect(modal).toBeHidden();

      // 2. Scope-filtered ZIP export (CurrentFilter) opened via Command Palette
      const filterToggleBtn = sidebar.locator('.tt-filter-toggle-btn');
      if ((await filterToggleBtn.getAttribute('aria-expanded')) === 'false') {
        await filterToggleBtn.click();
      }
      await sidebar.locator(`ul.tt-folder-tree button[data-folder-path="${memoFolder}"]`).click();
      await expect(page.locator('.tt-doc-list')).toContainText(memoTitle);
      await expect(page.locator('.tt-doc-list')).not.toContainText(sharedTitle);

      await page.keyboard.press('Control+Shift+KeyP');
      const palInput = page.locator('#tt-command-palette-input');
      await expect(palInput).toBeVisible();
      await palInput.fill('バックアップ復元');
      await expect(page.locator('#tt-palette-opt-0')).toContainText('バックアップ復元・ZIP 一括出力を開く');
      await page.locator('#tt-palette-opt-0').click();
      await expect(modal).toBeVisible();

      await modal.locator('input[name="tt-zip-export-scope"][value="current_filter"]').check();
      const [filteredZipDownload] = await Promise.all([
        page.waitForEvent('download'),
        modal.locator('.tt-zip-export-run-btn').click(),
      ]);
      const filteredZipPath = await filteredZipDownload.path();
      const filteredEntries = extractZipEntries(fs.readFileSync(filteredZipPath));
      expect(filteredEntries.map((e) => e.name)).toEqual([`${memoFolder}/${memoTitle}.txt`]);

      await modal.getByRole('button', { name: '閉じる' }).click();
      await sidebar.locator('ul.tt-folder-tree').getByRole('button', { name: /^すべて/ }).click();
      await expect(page.locator('.tt-doc-list')).toContainText(sharedTitle);

      // 3. Export real JSON backup via existing 一括保存 button, isolate our 3 runTag docs, and verify restore roundtrip
      const [jsonDownload] = await Promise.all([
        page.waitForEvent('download'),
        sidebar.getByRole('button', { name: '一括保存', exact: true }).click(),
      ]);
      const jsonPath = await jsonDownload.path();
      const fullBackup = JSON.parse(fs.readFileSync(jsonPath, 'utf8'));
      const runTagDocs = fullBackup.documents.filter((d) => Array.isArray(d.tags) && d.tags.includes(runTag));
      expect(runTagDocs.length).toBe(3);

      const scopedBackupFile = path.join(tmpDir, 'm52-roundtrip-backup.json');
      fs.writeFileSync(
        scopedBackupFile,
        JSON.stringify({
          version: 1,
          exported_at: fullBackup.exported_at,
          document_count: runTagDocs.length,
          documents: runTagDocs,
        }),
        'utf8'
      );
      const invalidBackupFile = path.join(tmpDir, 'm52-invalid.json');
      fs.writeFileSync(invalidBackupFile, '{ "version": 999, "documents": [] }', 'utf8');

      await openModalBtn.click();
      await expect(modal).toBeVisible();

      // 3a. Unsupported backup version is rejected cleanly with visible alert
      const [fcInvalid] = await Promise.all([
        page.waitForEvent('filechooser'),
        modal.locator('.tt-backup-pick-btn').click(),
      ]);
      await fcInvalid.setFiles([invalidBackupFile]);
      await expect(modal.locator('.tt-backup-zip-error')).toContainText('未対応のバックアップバージョン');

      // 3b. Valid backup JSON loaded -> SkipDuplicate sees all 3 as existing duplicates (0 to import)
      const [fcValid] = await Promise.all([
        page.waitForEvent('filechooser'),
        modal.locator('.tt-backup-pick-btn').click(),
      ]);
      await fcValid.setFiles([scopedBackupFile]);
      await expect(modal.locator('.tt-backup-preview')).toBeVisible();
      await expect(modal.locator('.tt-backup-restore-run-btn')).toBeEnabled();
      await expect(modal.locator('.tt-backup-restore-run-btn')).toContainText('復元を実行 (3件)');

      await modal.locator('input[name="tt-backup-restore-policy"][value="skip_duplicate"]').check();
      await expect(modal.locator('.tt-backup-restore-run-btn')).toBeDisabled();
      await expect(modal.locator('.tt-backup-preview')).toContainText('作成対象の文書がありません');

      // 3c. Delete doc2 via API, close & re-open modal -> existingSummaries refreshes and SkipDuplicate restores ONLY doc2
      await api.softDeleteDocument(doc2.id);
      await api.permanentDeleteDocument(doc2.id);
      await modal.getByRole('button', { name: '閉じる' }).click();
      await openModalBtn.click();
      await expect(modal).toBeVisible();
      await expect(modal.locator('.tt-backup-restore-run-btn')).toBeEnabled({ timeout: 15_000 });
      await expect(modal.locator('.tt-backup-restore-run-btn')).toContainText('復元を実行 (1件)');
      await modal.locator('.tt-backup-restore-run-btn').click();

      const report = modal.locator('.tt-backup-report');
      await expect(report).toBeVisible({ timeout: 15_000 });
      await expect(report).toContainText('復元結果');
      await expect(report.locator('.tt-backup-stat-card').nth(0)).toContainText('1'); // created
      await expect(report.locator('.tt-backup-stat-card').nth(1)).toContainText('2'); // skipped

      // 3d. Switch to CreateAll and restore all 3 docs -> verify pinned/folder/tags/format/body match via API
      await modal.locator('input[name="tt-backup-restore-policy"][value="create_all"]').check();
      await expect(modal.locator('.tt-backup-restore-run-btn')).toContainText('復元を実行 (3件)');
      await modal.locator('.tt-backup-restore-run-btn').click();
      await expect(report.locator('.tt-backup-stat-card').nth(0)).toContainText('3', { timeout: 20_000 });
      await expect(report.locator('.tt-backup-stat-card').nth(2)).toContainText('0'); // failed

      const afterList = await api.listDocuments(`status=active&tag=${encodeURIComponent(runTag)}&limit=50`);
      // Original doc1 + doc3 + 1 restored via SkipDuplicate + 3 restored via CreateAll = 6 active docs
      expect(afterList.documents.length).toBe(6);
      const pinnedRestored = afterList.documents.filter(
        (d) => d.id !== doc1.id && d.is_pinned === true && d.folder === novelFolder && d.format === 'markdown'
      );
      expect(pinnedRestored.length).toBe(1);
      const restoredPinnedRes = await api.request('GET', `/api/documents/${pinnedRestored[0].id}`);
      expect(restoredPinnedRes.status).toBe(200);
      const restoredPinnedFull = restoredPinnedRes.json;
      expect(restoredPinnedFull.title).toBe(sharedTitle);
      expect(restoredPinnedFull.body).toBe('# 第一章\n|漢字《かんじ》と《《傍点》》。');
      expect(restoredPinnedFull.tags.sort()).toEqual([runTag, '長編'].sort());
      expect(restoredPinnedFull.is_pinned).toBe(true);

      const restoredMemos = afterList.documents.filter(
        (d) => d.title === memoTitle && d.folder === memoFolder && d.format === 'plain_text' && d.is_pinned === false
      );
      expect(restoredMemos.length).toBe(2);

      expect(errors.pageErrors).toEqual([]);
      expect(errors.consoleErrors).toEqual([]);

      // 4. Mobile 360x640 & 320x568 responsive layout + Standard 44px touch targets
      const mPage = await mobileCtx.newPage();
      const mErrors = attachErrorCollectors(mPage);
      await openApp(mPage);
      await loginOrRegisterShared(mPage, api, 'm52');
      await expect(mPage.locator('.tt-list-backup-zip-btn')).toBeVisible();

      const sidebarOverflow360 = await mPage.evaluate(() => ({
        scrollWidth: document.documentElement.scrollWidth,
        clientWidth: document.documentElement.clientWidth,
      }));
      expect(sidebarOverflow360.scrollWidth).toBeLessThanOrEqual(sidebarOverflow360.clientWidth);

      await mPage.locator('.tt-list-backup-zip-btn').click();
      const mModal = mPage.locator('.tt-backup-zip-modal');
      await expect(mModal).toBeVisible();
      const modalMetrics360 = await mPage.evaluate(() => {
        const card = document.querySelector('.tt-backup-zip-modal');
        return {
          docScroll: document.documentElement.scrollWidth,
          docClient: document.documentElement.clientWidth,
          cardScroll: card ? card.scrollWidth : 0,
          cardClient: card ? card.clientWidth : 0,
        };
      });
      expect(modalMetrics360.docScroll).toBeLessThanOrEqual(modalMetrics360.docClient);
      expect(modalMetrics360.cardScroll).toBeLessThanOrEqual(modalMetrics360.cardClient + 1);

      // Switch to Standard density and verify >= 44px touch targets
      await mModal.getByRole('button', { name: '閉じる' }).click();
      await setDensity(mPage, '標準');
      await mPage.locator('.tt-list-backup-zip-btn').click();
      await expect(mModal).toBeVisible();
      const radioHeight = await mModal
        .locator('.tt-backup-radio-option')
        .first()
        .evaluate((el) => el.getBoundingClientRect().height);
      expect(radioHeight).toBeGreaterThanOrEqual(44);
      const zipBtnHeight = await mModal
        .locator('.tt-zip-export-run-btn')
        .evaluate((el) => el.getBoundingClientRect().height);
      expect(zipBtnHeight).toBeGreaterThanOrEqual(44);

      // Resize to 320x568 ultra-narrow and verify zero horizontal overflow
      await mPage.setViewportSize({ width: 320, height: 568 });
      await mPage.waitForTimeout(150);
      const modalMetrics320 = await mPage.evaluate(() => {
        const card = document.querySelector('.tt-backup-zip-modal');
        return {
          docScroll: document.documentElement.scrollWidth,
          docClient: document.documentElement.clientWidth,
          cardScroll: card ? card.scrollWidth : 0,
          cardClient: card ? card.clientWidth : 0,
        };
      });
      expect(modalMetrics320.docScroll).toBeLessThanOrEqual(modalMetrics320.docClient);
      expect(modalMetrics320.cardScroll).toBeLessThanOrEqual(modalMetrics320.cardClient + 1);

      expect(mErrors.pageErrors).toEqual([]);
      expect(mErrors.consoleErrors).toEqual([]);
    } finally {
      fs.rmSync(tmpDir, { recursive: true, force: true });
      if (auth && auth.creds) {
        try {
          await api.login(auth.creds.username, auth.creds.password);
          const allRunDocs = await api.listDocuments(`status=all&tag=${encodeURIComponent(runTag)}&limit=100`);
          for (const d of allRunDocs.documents) {
            if (!d.deleted_at) {
              await api.softDeleteDocument(d.id).catch(() => {});
            }
            await api.permanentDeleteDocument(d.id).catch(() => {});
          }
        } catch (_cleanupErr) {
          // Best-effort cleanup
        }
      }
      await desktopCtx.close();
      await mobileCtx.close();
    }
  });
});
