{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | JSON バックアップ復元およびフォルダ階層 ZIP 一括出力 UI の日英メッセージカタログ。
module TamaTsuzura.Client.I18n.Backup
    ( BackupZipUiMessages(..)
    , jaBackupZipUiMessages
    , enBackupZipUiMessages
    ) where

import           Data.Text (Text)

-- | JSON バックアップ復元インポートおよびフォルダ階層 ZIP 一括出力モーダル用の独立文言レコード (M52)。
data BackupZipUiMessages = BackupZipUiMessages
    { actionOpenBackupZipModal          :: !Text
      -- ^ サイドバー一覧ヘッダに配置するコンパクトな起動ボタンラベル
    , actionOpenBackupZipModalAria      :: !Text
      -- ^ 起動ボタンの aria-label / title
    , modalTitle                        :: !Text
      -- ^ モーダル見出し
    , modalLead                         :: !Text
      -- ^ モーダル冒頭の補助説明
    , zipSectionTitle                   :: !Text
      -- ^ ZIP 一括出力セクション見出し
    , zipSectionDesc                    :: !Text
      -- ^ ZIP 一括出力セクションの説明文
    , zipScopeLabel                     :: !Text
      -- ^ ZIP 出力対象範囲ラジオ群のラベル
    , zipScopeAllActive                 :: !Text
      -- ^ 選択肢: 稼働中のすべての文書
    , zipScopeCurrentFilter             :: !Text
      -- ^ 選択肢: 現在の絞込条件に一致する文書
    , zipScopeTrashHint                 :: !Text
      -- ^ ゴミ箱タブ表示中に稼働中全文書へフォールバックする旨の注記
    , actionStartZipExport              :: !Text
      -- ^ ZIP 出力実行ボタン
    , actionZipExporting                :: !Text
      -- ^ ZIP 出力中の進捗ラベル接頭辞
    , noticeZipExportEmpty              :: !Text
      -- ^ ZIP 出力対象が 0 件のときの通知
    , noticeZipExportCancelled          :: !Text
      -- ^ ZIP 出力キャンセル通知
    , noticeZipExportDonePrefix         :: !Text
      -- ^ ZIP 出力完了通知の接頭辞
    , noticeZipExportDoneSuffix         :: !Text
      -- ^ ZIP 出力完了通知の接尾辞
    , restoreSectionTitle               :: !Text
      -- ^ JSON バックアップ復元セクション見出し
    , restoreSectionDesc                :: !Text
      -- ^ JSON バックアップ復元セクションの説明文
    , actionPickBackupFile              :: !Text
      -- ^ JSON ファイル選択ボタン (未選択時)
    , actionChangeBackupFile            :: !Text
      -- ^ JSON ファイル再選択ボタン (選択済み時)
    , actionClearBackupFile             :: !Text
      -- ^ 選択済みバックアップのクリアボタン
    , restoreLoadingExisting            :: !Text
      -- ^ 重複判定用の既存文書サマリ取得中メッセージ
    , restorePreviewFileLabel           :: !Text
      -- ^ 選択中ファイル名の接頭辞
    , restorePreviewTotalLabel          :: !Text
      -- ^ プレビュー統計: 総件数
    , restorePreviewValidLabel          :: !Text
      -- ^ プレビュー統計: 復元可能
    , restorePreviewImportCountLabel    :: !Text
      -- ^ プレビュー統計: 作成予定
    , restorePreviewSkipLabel           :: !Text
      -- ^ プレビュー統計: 重複スキップ
    , restorePreviewInvalidLabel        :: !Text
      -- ^ プレビュー統計: 検証エラー
    , restoreIssuesHeading              :: !Text
      -- ^ 個別検証エラー一覧の見出し
    , restoreIssuesMorePrefix           :: !Text
      -- ^ 6 件目以降の省略表示接頭辞 (例: "他 ")
    , restoreIssuesMoreSuffix           :: !Text
      -- ^ 6 件目以降の省略表示接尾辞 (例: " 件のエラー")
    , restorePolicyLabel                :: !Text
      -- ^ 衝突処理ポリシーラジオ群のラベル
    , restorePolicyCreateAll            :: !Text
      -- ^ 選択肢: すべて新規文書として取り込む
    , restorePolicySkipDuplicate        :: !Text
      -- ^ 選択肢: 既存文書と重複するエントリをスキップ
    , actionStartRestore                :: !Text
      -- ^ 復元実行ボタン
    , actionRestoring                   :: !Text
      -- ^ 復元処理中の進捗ラベル接頭辞
    , restoreOfflineHint                :: !Text
      -- ^ オフライン時のローカル復元・自動同期案内
    , restoreNoImportableHint           :: !Text
      -- ^ 作成対象が 0 件のときの案内
    , restoreReportHeading              :: !Text
      -- ^ 復元結果レポート見出し
    , restoreReportCreatedLabel         :: !Text
      -- ^ レポート項目: 作成
    , restoreReportSkippedLabel         :: !Text
      -- ^ レポート項目: 重複スキップ
    , restoreReportFailedLabel          :: !Text
      -- ^ レポート項目: 失敗
    , restoreReportRemainingLabel       :: !Text
      -- ^ レポート項目: 未処理
    , restoreReportQuotaStopped         :: !Text
      -- ^ クォータ上限到達による安全中断メッセージ
    , restoreReportCancelled            :: !Text
      -- ^ ユーザーキャンセルによる中断メッセージ
    , restoreReportOfflineStopped       :: !Text
      -- ^ 通信エラーによる中断メッセージ
    , noticeRestoreDonePrefix           :: !Text
      -- ^ 復元完了トースト接頭辞
    , noticeRestoreDoneSuffix           :: !Text
      -- ^ 復元完了トースト接尾辞
    , noticeRestorePartialSuffix        :: !Text
      -- ^ 部分成功・中断時のトースト接尾辞
    , errBackupFileTooLarge             :: !Text
      -- ^ バックアップファイル全体サイズ超過エラー
    , errBackupMalformedJson            :: !Text
      -- ^ JSON 構文不正エラー
    , errBackupMissingVersion           :: !Text
      -- ^ version フィールド欠落エラー
    , errBackupUnsupportedVersionPrefix :: !Text
      -- ^ 未対応バージョン接頭辞
    , errBackupUnsupportedVersionSuffix :: !Text
      -- ^ 未対応バージョン接尾辞
    , errBackupMissingDocuments         :: !Text
      -- ^ documents 配列欠落エラー
    , errBackupEmptyDocuments           :: !Text
      -- ^ documents 配列空エラー
    , errBackupTooManyDocumentsPrefix   :: !Text
      -- ^ 文書件数上限超過接頭辞
    , errBackupTooManyDocumentsSuffix   :: !Text
      -- ^ 文書件数上限超過接尾辞
    , errEntryNotObject                 :: !Text
      -- ^ 個別エントリが JSON オブジェクトではない
    , errEntryMissingFieldPrefix        :: !Text
      -- ^ 個別エントリの必須フィールド欠落接頭辞
    , errEntryInvalidFieldPrefix        :: !Text
      -- ^ 個別エントリのフィールド型/書式不正接頭辞
    , cmdOpenBackupZipModal             :: !Text
      -- ^ コマンドパレット項目名
    , cmdOpenBackupZipModalDesc         :: !Text
      -- ^ コマンドパレット説明文
    , errZipEncrypted                   :: !Text
      -- ^ 暗号化 ZIP エラー
    , errZipUnsupportedMethod           :: !Text
      -- ^ 未対応圧縮方式 ZIP エラー
    , errZipBomb                        :: !Text
      -- ^ ZIP bomb 検知エラー
    , errZipPathTraversal               :: !Text
      -- ^ パストラバーサル / シンボリックリンク検知エラー
    , errZipMalformed                   :: !Text
      -- ^ ZIP 形式不正エラー
    , errZipEmpty                       :: !Text
      -- ^ 取り込み対象ファイルなし ZIP エラー
    , errZipTooManyEntriesPrefix        :: !Text
      -- ^ ZIP エントリ数上限超過接頭辞
    , errZipTooManyEntriesSuffix        :: !Text
      -- ^ ZIP エントリ数上限超過接尾辞
    , errZipEntryUnsupportedType        :: !Text
      -- ^ ZIP 個別エントリ: 未対応拡張子
    , errZipEntryTooLarge               :: !Text
      -- ^ ZIP 個別エントリ: 5 MiB 超過
    , errZipEntryCorrupt                :: !Text
      -- ^ ZIP 個別エントリ: CRC 不一致・破損
    , errZipEntryInvalidUtf8            :: !Text
      -- ^ ZIP 個別エントリ: UTF-8 不正
    , errZipEntryUnsupportedMethod      :: !Text
      -- ^ ZIP 個別エントリ: 未対応圧縮方式
    , importFrontmatterLabel            :: !Text
      -- ^ 通常 .md インポート時の任意 YAML Frontmatter 復元チェックボックスラベル
    , importFrontmatterHint             :: !Text
      -- ^ 通常 .md インポート時の任意 YAML Frontmatter 復元補足説明
    , dropOverlayTitle                  :: !Text
      -- ^ ドラッグ＆ドロップ重ね表示見出し
    , dropOverlayDesc                   :: !Text
      -- ^ ドラッグ＆ドロップ重ね表示補足
    , errDropUnsupportedPrefix          :: !Text
      -- ^ 未対応ファイルドロップエラー接頭辞
    , errDropUnsupportedFile            :: !Text
      -- ^ 混在ドロップ時の個別未対応ファイル理由
    , errDropMixedBackup                :: !Text
      -- ^ .json/.zip を含む複数同時ドロップ拒否メッセージ
    , multiImportProgressPrefix         :: !Text
      -- ^ 複数ファイル逐次インポート進捗接頭辞
    , noticeMultiImportCancelled        :: !Text
      -- ^ 複数ファイル逐次インポートキャンセル通知
    , noticeMultiImportQuotaStopped     :: !Text
      -- ^ 複数ファイル逐次インポートクォータ到達中断メッセージ
    , noticeMultiImportOfflineStopped   :: !Text
      -- ^ 複数ファイル逐次インポート通信エラー中断メッセージ
    , noticeMultiImportPartialSuffix    :: !Text
      -- ^ 複数ファイル逐次インポート途中中断通知接尾辞
    , jsonBackupSectionTitle            :: !Text
      -- ^ JSON 完全バックアップ出力セクション見出し (M68 Phase 2)
    , jsonBackupSectionDesc             :: !Text
      -- ^ JSON 完全バックアップ出力セクション説明 (M68 Phase 2)
    , jsonBackupIncludeTrashedLabel     :: !Text
      -- ^ ゴミ箱文書を含めるチェックボックスラベル (M68 Phase 2)
    , jsonBackupIncludeRevisionsLabel   :: !Text
      -- ^ リビジョン履歴を含めるチェックボックスラベル (M68 Phase 2)
    , jsonBackupRevisionsOfflineHint    :: !Text
      -- ^ オフライン時はリビジョン履歴出力が無効である旨の案内 (M68 Phase 2)
    , actionStartJsonBackup             :: !Text
      -- ^ JSON バックアップ実行ボタン (M68 Phase 2)
    , previewTrashedBadgePrefix         :: !Text
      -- ^ 復元プレビュー: 元バックアップ内のゴミ箱文書件数接頭辞 (M68 Phase 2)
    , previewRevisionsBadgePrefix       :: !Text
      -- ^ 復元プレビュー: 元バックアップ内のリビジョン履歴合計件数接頭辞 (M68 Phase 2)
    , previewRevisionsBadgeUnit         :: !Text
      -- ^ 復元プレビュー: リビジョン件数単位 (M68 Phase 2)
    } deriving (Eq)

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show BackupZipUiMessages
#endif

-- | 日本語のバックアップ復元・ZIP 出力 UI 文言カタログ。
jaBackupZipUiMessages :: BackupZipUiMessages
jaBackupZipUiMessages = BackupZipUiMessages
    { actionOpenBackupZipModal          = "復元・ZIP"
    , actionOpenBackupZipModalAria      = "JSON バックアップ復元とフォルダ階層 ZIP 一括出力を開く"
    , modalTitle                        = "バックアップ復元・ZIP 一括出力"
    , modalLead                         = "フォルダ階層と YAML Frontmatter を保持した ZIP 一括出力、または JSON / ZIP バックアップからの復元インポートを実行できます。"
    , zipSectionTitle                   = "フォルダ階層 ZIP 一括出力"
    , zipSectionDesc                    = "各文書のフォルダ階層をディレクトリ構造へ展開し、タイトル・タグ・ピン留め等の YAML Frontmatter を付与した .md / .txt ファイル群を ZIP 出力します。"
    , zipScopeLabel                     = "出力対象範囲"
    , zipScopeAllActive                 = "稼働中のすべての文書"
    , zipScopeCurrentFilter             = "現在の絞込条件に一致する文書"
    , zipScopeTrashHint                 = "ゴミ箱タブ表示中のため「稼働中のすべての文書」を出力対象とします。"
    , actionStartZipExport              = "ZIP を出力"
    , actionZipExporting                = "ZIP 出力中..."
    , noticeZipExportEmpty              = "ZIP 出力対象の文書がありません。"
    , noticeZipExportCancelled          = "ZIP 一括エクスポートをキャンセルしました。"
    , noticeZipExportDonePrefix         = "全 "
    , noticeZipExportDoneSuffix         = " 件の文書をフォルダ階層 ZIP へ出力しました。"
    , restoreSectionTitle               = "JSON / ZIP バックアップ復元インポート"
    , restoreSectionDesc                = "JSON バックアップ (.json) またはフォルダ階層 ZIP (.zip) を読み込み、タイトル・本文・形式・フォルダ・タグ・ピン留め状態を維持して新規文書として復元します（モーダルや画面へのドラッグ＆ドロップにも対応）。"
    , actionPickBackupFile              = "JSON / ZIP ファイルを選択"
    , actionChangeBackupFile            = "別のファイルを選択"
    , actionClearBackupFile             = "クリア"
    , restoreLoadingExisting            = "既存文書との重複を確認しています..."
    , restorePreviewFileLabel           = "選択ファイル: "
    , restorePreviewTotalLabel          = "総件数"
    , restorePreviewValidLabel          = "復元可能"
    , restorePreviewImportCountLabel    = "作成予定"
    , restorePreviewSkipLabel           = "重複スキップ"
    , restorePreviewInvalidLabel        = "検証エラー"
    , restoreIssuesHeading              = "検証エラーとなったエントリ:"
    , restoreIssuesMorePrefix           = "他 "
    , restoreIssuesMoreSuffix           = " 件のエラー"
    , restorePolicyLabel                = "既存文書との重複時の扱い"
    , restorePolicyCreateAll            = "すべて新規文書として取り込む（安全・既定）"
    , restorePolicySkipDuplicate        = "既存の稼働中文書と重複するエントリをスキップ（タイトル・フォルダ・形式一致）"
    , actionStartRestore                = "復元を実行"
    , actionRestoring                   = "復元中..."
    , restoreOfflineHint                = "オフライン中です。復元した文書はローカルに作成され、オンライン復帰後に自動同期されます。"
    , restoreNoImportableHint           = "作成対象の文書がありません（すべて重複スキップまたは検証エラーです）。"
    , restoreReportHeading              = "復元結果"
    , restoreReportCreatedLabel         = "作成"
    , restoreReportSkippedLabel         = "重複スキップ"
    , restoreReportFailedLabel          = "失敗"
    , restoreReportRemainingLabel       = "未処理"
    , restoreReportQuotaStopped         = "サーバの保存上限（文書件数または容量クォータ）に達したため、残りの復元を安全に中断しました。"
    , restoreReportCancelled            = "復元インポートをキャンセルしました。"
    , restoreReportOfflineStopped       = "通信エラーが発生したため、残りの復元を中断しました。"
    , noticeRestoreDonePrefix           = "バックアップから "
    , noticeRestoreDoneSuffix           = " 件の文書を復元しました。"
    , noticeRestorePartialSuffix        = " 件を作成して中断しました（詳細はモーダル内を確認してください）。"
    , errBackupFileTooLarge             = "バックアップファイルが上限 (50 MiB) を超えています。"
    , errBackupMalformedJson            = "JSON バックアップファイルの形式が不正です。"
    , errBackupMissingVersion           = "バックアップ JSON に version フィールドがありません。"
    , errBackupUnsupportedVersionPrefix = "未対応のバックアップバージョン (version: "
    , errBackupUnsupportedVersionSuffix = ") です。現在は version 1 のみ対応しています。"
    , errBackupMissingDocuments         = "バックアップ JSON に documents 配列がありません。"
    , errBackupEmptyDocuments           = "バックアップ JSON に復元対象の文書が含まれていません。"
    , errBackupTooManyDocumentsPrefix   = "バックアップ内の文書件数が上限 ("
    , errBackupTooManyDocumentsSuffix   = " 件) を超えています。"
    , errEntryNotObject                 = "文書エントリが JSON オブジェクトではありません"
    , errEntryMissingFieldPrefix        = "必須フィールド不足: "
    , errEntryInvalidFieldPrefix        = "フィールド書式不正: "
    , cmdOpenBackupZipModal             = "バックアップ復元・ZIP 一括出力を開く"
    , cmdOpenBackupZipModalDesc         = "フォルダ階層 ZIP 一括出力および JSON / ZIP バックアップ復元インポートを開く"
    , errZipEncrypted                   = "暗号化（パスワード付き）ZIP アーカイブはインポートできません。"
    , errZipUnsupportedMethod           = "未対応の圧縮方式が含まれる ZIP アーカイブです（無圧縮・Deflate のみ対応）。"
    , errZipBomb                        = "安全上の理由により ZIP 読み込みを中断しました（異常な圧縮比または展開後サイズ上限超過）。"
    , errZipPathTraversal               = "不正なファイルパス（パストラバーサル・絶対パス・シンボリックリンク等）を含む ZIP は取り込めません。"
    , errZipMalformed                   = "ZIP アーカイブの構造が破損しているか未対応形式（ZIP64 等）です。"
    , errZipEmpty                       = "ZIP アーカイブ内に取り込み可能なファイルが含まれていません。"
    , errZipTooManyEntriesPrefix        = "ZIP 内のファイル数が上限 ("
    , errZipTooManyEntriesSuffix        = " 件) を超えています。"
    , errZipEntryUnsupportedType        = "未対応のファイル形式（.md / .txt のみ対応）"
    , errZipEntryTooLarge               = "1 文書の上限サイズ (5 MiB) を超えています"
    , errZipEntryCorrupt                = "ZIP エントリが破損しています（CRC 不一致または展開エラー）"
    , errZipEntryInvalidUtf8            = "UTF-8 テキストとして読み込めませんでした"
    , errZipEntryUnsupportedMethod      = "未対応の ZIP 圧縮方式です"
    , importFrontmatterLabel            = "通常 .md インポート時に YAML Frontmatter を復元"
    , importFrontmatterHint             = "オンにすると .md ファイル先頭の YAML Frontmatter（タイトル・フォルダ・タグ・ピン留め）をメタデータへ反映して本文から取り除きます。"
    , dropOverlayTitle                  = "ファイルをドロップしてインポート"
    , dropOverlayDesc                   = ".md / .txt は新規文書へ取り込み、.json / .zip はバックアップ復元プレビューを開きます"
    , errDropUnsupportedPrefix          = "未対応のファイル形式です（対応: .md / .txt / .json / .zip）: "
    , errDropUnsupportedFile            = "未対応のファイル形式です"
    , errDropMixedBackup                = "バックアップファイル (.json / .zip) は他のファイルと混ぜず 1 件ずつドロップしてください。"
    , multiImportProgressPrefix         = "ファイルをインポート中..."
    , noticeMultiImportCancelled        = "複数ファイルのインポートをキャンセルしました。"
    , noticeMultiImportQuotaStopped     = "サーバの保存上限（文書件数または容量クォータ）に達したため、残りのファイルインポートを中断しました。"
    , noticeMultiImportOfflineStopped   = "通信エラーが発生したため、残りのファイルインポートを中断しました。"
    , noticeMultiImportPartialSuffix    = " 件を取り込んで中断しました"
    , jsonBackupSectionTitle            = "JSON バックアップ出力（完全バックアップ選択肢）"
    , jsonBackupSectionDesc             = "全文書を復元可能な JSON 形式でダウンロードします。任意でゴミ箱内の文書やリビジョン履歴も同梱できます。"
    , jsonBackupIncludeTrashedLabel     = "ゴミ箱の文書も含める"
    , jsonBackupIncludeRevisionsLabel   = "リビジョン履歴も含める（オンライン専用・各文書最大 200 版）"
    , jsonBackupRevisionsOfflineHint    = "オフライン中はキャッシュ済み本文のみ出力できます（リビジョン履歴はオンライン時のみ選択可能）。"
    , actionStartJsonBackup             = "JSON バックアップをダウンロード"
    , previewTrashedBadgePrefix         = "ゴミ箱由来: "
    , previewRevisionsBadgePrefix       = "同梱履歴: "
    , previewRevisionsBadgeUnit         = " 版"
    }

-- | 英語のバックアップ復元・ZIP 出力 UI 文言カタログ。
enBackupZipUiMessages :: BackupZipUiMessages
enBackupZipUiMessages = BackupZipUiMessages
    { actionOpenBackupZipModal          = "Backup & ZIP"
    , actionOpenBackupZipModalAria      = "Open JSON backup restore and folder-hierarchy ZIP export"
    , modalTitle                        = "Backup Restore & ZIP Export"
    , modalLead                         = "Export all documents as a folder-structured ZIP with YAML Frontmatter, or restore from JSON / ZIP backups."
    , zipSectionTitle                   = "Folder-Hierarchy ZIP Export"
    , zipSectionDesc                    = "Exports .md / .txt files preserving folder paths as directories and metadata (title, tags, pinned) as YAML Frontmatter."
    , zipScopeLabel                     = "Export scope"
    , zipScopeAllActive                 = "All active documents"
    , zipScopeCurrentFilter             = "Documents matching current filter"
    , zipScopeTrashHint                 = "Trash tab is active; exporting all active documents."
    , actionStartZipExport              = "Export ZIP"
    , actionZipExporting                = "Exporting ZIP..."
    , noticeZipExportEmpty              = "No documents to export to ZIP."
    , noticeZipExportCancelled          = "ZIP export cancelled."
    , noticeZipExportDonePrefix         = "Exported "
    , noticeZipExportDoneSuffix         = " document(s) to folder-hierarchy ZIP."
    , restoreSectionTitle               = "Restore from JSON / ZIP Backup"
    , restoreSectionDesc                = "Import a JSON backup (.json) or folder ZIP (.zip) as new documents keeping titles, bodies, formats, folders, tags, and pins (also supports drag & drop)."
    , actionPickBackupFile              = "Choose JSON / ZIP file"
    , actionChangeBackupFile            = "Choose another file"
    , actionClearBackupFile             = "Clear"
    , restoreLoadingExisting            = "Checking duplicates against existing documents..."
    , restorePreviewFileLabel           = "Selected file: "
    , restorePreviewTotalLabel          = "Total"
    , restorePreviewValidLabel          = "Valid"
    , restorePreviewImportCountLabel    = "To create"
    , restorePreviewSkipLabel           = "Skipped dupes"
    , restorePreviewInvalidLabel        = "Errors"
    , restoreIssuesHeading              = "Entries with validation errors:"
    , restoreIssuesMorePrefix           = "...and "
    , restoreIssuesMoreSuffix           = " more error(s)"
    , restorePolicyLabel                = "Duplicate handling"
    , restorePolicyCreateAll            = "Create all as new documents (safe default)"
    , restorePolicySkipDuplicate        = "Skip entries matching an existing active doc (title, folder, format)"
    , actionStartRestore                = "Start restore"
    , actionRestoring                   = "Restoring..."
    , restoreOfflineHint                = "Offline: restored documents will be created locally and synced automatically when online."
    , restoreNoImportableHint           = "No documents to create (all skipped as duplicates or invalid)."
    , restoreReportHeading              = "Restore Summary"
    , restoreReportCreatedLabel         = "Created"
    , restoreReportSkippedLabel         = "Skipped"
    , restoreReportFailedLabel          = "Failed"
    , restoreReportRemainingLabel       = "Remaining"
    , restoreReportQuotaStopped         = "Stopped safely because your server document count or storage quota was reached."
    , restoreReportCancelled            = "Restore import cancelled."
    , restoreReportOfflineStopped       = "Stopped remaining restore items due to a network error."
    , noticeRestoreDonePrefix           = "Restored "
    , noticeRestoreDoneSuffix           = " document(s) from backup."
    , noticeRestorePartialSuffix        = " document(s) created before stopping (see modal for details)."
    , errBackupFileTooLarge             = "Backup file exceeds the 50 MiB limit."
    , errBackupMalformedJson            = "Malformed JSON backup file."
    , errBackupMissingVersion           = "Backup JSON is missing the version field."
    , errBackupUnsupportedVersionPrefix = "Unsupported backup version (version: "
    , errBackupUnsupportedVersionSuffix = "). Only version 1 is supported."
    , errBackupMissingDocuments         = "Backup JSON is missing the documents array."
    , errBackupEmptyDocuments           = "Backup JSON contains no documents to restore."
    , errBackupTooManyDocumentsPrefix   = "Backup exceeds the document limit ("
    , errBackupTooManyDocumentsSuffix   = ")."
    , errEntryNotObject                 = "Document entry is not a JSON object"
    , errEntryMissingFieldPrefix        = "Missing required field: "
    , errEntryInvalidFieldPrefix        = "Invalid field format: "
    , cmdOpenBackupZipModal             = "Open Backup Restore & ZIP Export"
    , cmdOpenBackupZipModalDesc         = "Export folder-hierarchy ZIP or restore from JSON / ZIP backup"
    , errZipEncrypted                   = "Encrypted (password-protected) ZIP archives are not supported."
    , errZipUnsupportedMethod           = "ZIP archive uses an unsupported compression method (Store and Deflate only)."
    , errZipBomb                        = "Stopped reading ZIP for safety (suspicious compression ratio or uncompressed size limit exceeded)."
    , errZipPathTraversal               = "ZIP contains unsafe file paths (path traversal, absolute path, or symlink)."
    , errZipMalformed                   = "ZIP archive is corrupted or uses an unsupported format (e.g. ZIP64)."
    , errZipEmpty                       = "ZIP archive contains no importable files."
    , errZipTooManyEntriesPrefix        = "ZIP exceeds maximum file entry limit ("
    , errZipTooManyEntriesSuffix        = ")."
    , errZipEntryUnsupportedType        = "Unsupported file type (.md / .txt only)"
    , errZipEntryTooLarge               = "Exceeds 5 MiB per-document size limit"
    , errZipEntryCorrupt                = "Corrupt ZIP entry (CRC mismatch or decompression error)"
    , errZipEntryInvalidUtf8            = "Could not decode as UTF-8 text"
    , errZipEntryUnsupportedMethod      = "Unsupported ZIP compression method"
    , importFrontmatterLabel            = "Restore YAML Frontmatter on .md import"
    , importFrontmatterHint             = "Applies leading YAML Frontmatter (title, folder, tags, pinned) to document metadata and strips the header from body."
    , dropOverlayTitle                  = "Drop files to import"
    , dropOverlayDesc                   = "Imports .md / .txt as new documents, or opens restore preview for .json / .zip backups"
    , errDropUnsupportedPrefix          = "Unsupported file type (supported: .md / .txt / .json / .zip): "
    , errDropUnsupportedFile            = "Unsupported file type"
    , errDropMixedBackup                = "Drop backup files (.json / .zip) one at a time without mixing other files."
    , multiImportProgressPrefix         = "Importing files..."
    , noticeMultiImportCancelled        = "Multi-file import cancelled."
    , noticeMultiImportQuotaStopped     = "Stopped remaining imports because your server document or storage quota was reached."
    , noticeMultiImportOfflineStopped   = "Stopped remaining imports due to a network error."
    , noticeMultiImportPartialSuffix    = " file(s) imported before stopping"
    , jsonBackupSectionTitle            = "JSON Backup Export (Full Backup Options)"
    , jsonBackupSectionDesc             = "Downloads all documents in restorable JSON format, optionally including Trash documents and revision history."
    , jsonBackupIncludeTrashedLabel     = "Include Trash documents"
    , jsonBackupIncludeRevisionsLabel   = "Include revision history (online only, up to 200 revs/doc)"
    , jsonBackupRevisionsOfflineHint    = "While offline, only cached bodies can be exported (revision history requires an online connection)."
    , actionStartJsonBackup             = "Download JSON backup"
    , previewTrashedBadgePrefix         = "From Trash: "
    , previewRevisionsBadgePrefix       = "Revisions: "
    , previewRevisionsBadgeUnit         = " rev(s)"
    }
