{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | ロケール別フォーマッタ ('LocaleFormatter') およびエラー・件数・単位の多言語整形関数群。
-- ロケール判定を 'ResolvedLocale' の網羅パターンマッチへ集約し、二値分岐を排除する。
module TamaTsuzura.Client.I18n.Formatter
    ( LocaleFormatter(..)
    , jaLocaleFormatter
    , enLocaleFormatter
    , resolveLocaleFormatter
    , localeFormatterFor
    , formatMacroStep
    , formatListItems
    , formatDocumentFormat
    , formatExtensionCategory
    , formatExtensionError
    , formatExtensionSummary
    , localizeText
    , formatApiErrorReason
    , formatApiClientError
    , formatLoginApiError
    , formatRegisterApiError
    , formatValidationError
    , formatFileImportError
    , formatExportSiteWarning
    , formatBackupParseError
    , formatBackupEntryIssue
    , formatCountEn
    , formatParen
    , formatQuoted
    , formatFilterActiveAria
    , formatMacroExtStepLabel
    , formatDocumentsCount
    , formatBulkSelectedCount
    , formatSearchHitCount
    , formatPaletteMatchesCount
    , formatRecStepsCount
    , formatMacroRecordStoppedNotice
    , formatMacroReplayNotice
    , formatBulkFailNotice
    , formatLintFixAllNotice
    , formatMergeCleanFolded
    , formatGoToLinePrompt
    , formatGoToLineConfirm
    , formatRestoreIssuesMore
    , formatReadingTime
    , formatManuscriptPages
    , formatStorageBytes
    , formatStorageDocsRatio
    , formatStorageBytesBreakdown
    , formatStorageRevisionLimit
    , formatDocStorageSummary
    , formatDocStorageItemBreakdown
    , formatLocalCacheSummary
    , formatBrowserStorageEstimate
    , formatTrashRetentionSavedNotice
    , formatTrashRetentionCustomLabel
    , formatTrashRemainingBadge
    , formatOtherSessionsRevokedNotice
    , formatPruneBeforeRevLabel
    , formatPrunePreviewSummary
    , formatPruneNamedSnapshotWarning
    , formatPruneCompletedNotice
    ) where

import           Data.Int                           (Int64)
import           Data.Text                          (Text)
import qualified Data.Text                          as Txt
import           TamaTsuzura.Client.Api             (ApiClientError(..))
import           TamaTsuzura.Client.BackupZip
    ( BackupEntryError(..)
    , BackupEntryIssue(..)
    , BackupParseError(..)
    )
import           TamaTsuzura.Client.FileTransfer
    ( ExportSiteWarningKind(..)
    , FileImportError(..)
    )
import           TamaTsuzura.Client.I18n.Backup     (BackupZipUiMessages(..))
import           TamaTsuzura.Client.I18n.Core       (UiMessages(..))
import           TamaTsuzura.Client.I18n.Documents
    ( OrganizeUiMessages(..)
    , PaletteUiMessages(..)
    , ShareUiMessages(..)
    , TemplateUiMessages(..)
    )
import           TamaTsuzura.Client.I18n.Editor
    ( EditorToolsUiMessages(..)
    , MacroUiMessages(..)
    , WritingStatsUiMessages(..)
    )
import           TamaTsuzura.Client.I18n.En         (enMessages)
import           TamaTsuzura.Client.I18n.Ja         (jaMessages)
import           TamaTsuzura.Client.I18n.Revisions  (DiffUiMessages(..))
import           TamaTsuzura.Client.I18n.Settings   (AccountStorageUiMessages(..))
import           TamaTsuzura.Client.Macro           (MacroStep, formatMacroStepLocalized)
import           TamaTsuzura.Common.Api             (ApiError(..), ApiErrorCode(..), ApiErrorReason(..))
import           TamaTsuzura.Common.Display         (ResolvedLocale(..))
import           TamaTsuzura.Common.Document        (DocumentFormat(..))
import           TamaTsuzura.Common.Text            (ToText(..))
import           TamaTsuzura.Common.Validation
    ( AuthValidationError(..)
    , DocumentValidationError(..)
    , PreferencesValidationError(..)
    , QueryValidationError(..)
    , RevisionValidationError(..)
    , ShareValidationError(..)
    , TemplateValidationError(..)
    , ValidationError(..)
    )
import           TamaTsuzura.ExtensionApi
    ( ExtensionCategory(..)
    , ExtensionError(..)
    , LocalizedText
    , resolveLocalizedText
    )

-- | ロケール固有の語順・複数形・区切り文字・エラー整形ルールを束ねるフォーマッタレコード。
-- 新規ロケール追加時に 'resolveLocaleFormatter' の網羅検査で実装漏れをコンパイル時に検出できる。
data LocaleFormatter = LocaleFormatter
    { fmtListSep                     :: !Text
      -- ^ 項目列挙の区切り文字（日本語: @・@ / 英語: @, @）
    , fmtBackupIssueTitlePrefix      :: !Text
      -- ^ バックアップ検証エラー行のタイトル前スペース（日本語: 空 / 英語: 半角空白）
    , fmtSharePasscodeClearConflict  :: !Text
      -- ^ 公開共有パスコード設定・解除同時指定エラーの補足説明
    , fmtMacroStep                   :: !(MacroStep -> Text)
      -- ^ キーボードマクロ 1 ステップの可読ラベル整形
    , fmtApiErrorReason              :: !(ApiErrorReason -> Text)
      -- ^ 機械判読可能な詳細エラー理由 ('ApiErrorReason') の整形
    , fmtExportSiteWarning           :: !(ExportSiteWarningKind -> Text)
      -- ^ 外部投稿サイト向け形式変換互換警告の整形
    , fmtParen                       :: !(Text -> Text)
      -- ^ ロケールに応じた補足括弧付与
    , fmtQuoted                      :: !(Text -> Text)
      -- ^ ロケールに応じた引用符付与
    , fmtFilterActiveAria            :: !(Text -> Int -> Text)
      -- ^ 文書一覧フィルタボタンの適用中件数付き @aria-label@ 整形
    , fmtMacroExtStepLabel           :: !(Text -> Text -> Maybe Int -> Text)
      -- ^ マクロ管理モーダルの拡張実行ステップ表示ラベル整形
    , fmtDocumentsCount              :: !(Int -> Text)
      -- ^ 文書一覧ヘッダの文書件数表示整形
    , fmtBulkSelectedCount           :: !(Int -> Text)
      -- ^ 複数選択バーの選択中件数整形
    , fmtSearchHitCount              :: !(Int -> Text)
      -- ^ 検索スニペットの一致件数バッジ整形
    , fmtPaletteMatchesCount         :: !(Int -> Text)
      -- ^ クイックスイッチャー／コマンドパレットの候補件数整形
    , fmtRecStepsCount               :: !(Int -> Text)
      -- ^ マクロ録画インジケータおよびスロットのステップ数整形
    , fmtMacroRecordStoppedNotice    :: !(Int -> Bool -> Text)
      -- ^ マクロ録画停止時の完了トースト文言整形
    , fmtMacroReplayNotice           :: !(Text -> Int -> Text -> Text)
      -- ^ マクロ再生完了時の停止理由・回数付き通知文言整形
    , fmtBulkFailNotice              :: !(Int -> Text)
      -- ^ 一括操作の部分失敗件数サフィックス整形
    , fmtLintFixAllNotice            :: !(Int -> Text)
      -- ^ 校正 Quick Fix 一括適用時の通知文言整形
    , fmtMergeCleanFolded            :: !(Int -> Text)
      -- ^ 3-way マージの無競合折りたたみ行数整形
    , fmtGoToLinePrompt              :: !(Int -> Int -> Text)
      -- ^ 行ジャンププロンプトの行数範囲案内整形
    , fmtGoToLineConfirm             :: !(Int -> Maybe Int -> Text)
      -- ^ 行ジャンプ確定ラベル整形
    , fmtRestoreIssuesMore           :: !(Int -> Text)
      -- ^ バックアップ復元プレビューの省略エラー件数整形
    , fmtReadingTime                 :: !(Int -> Text)
      -- ^ 推定読了時間整形
    , fmtManuscriptPages             :: !(Text -> Int -> Text)
      -- ^ 400 字詰め原稿用紙換算の表示文字列整形
    , fmtStorageDocsRatio            :: !(Int -> Int -> Int -> Text)
      -- ^ 文書数クォータの使用状況整形
    , fmtStorageBytesBreakdown       :: !(Int64 -> Int64 -> Int64 -> Text)
      -- ^ サーバ保存容量の内訳整形
    , fmtStorageRevisionLimit        :: !(Int -> Text)
      -- ^ 1 文書あたりの最大リビジョン履歴件数上限整形
    , fmtDocStorageSummary           :: !(Int -> Int -> Int64 -> Text)
      -- ^ 文書別ストレージ使用量ランキングの表示件数・総件数・合計容量の要約整形 (M92)
    , fmtDocStorageItemBreakdown     :: !(Int64 -> Int64 -> Int -> Text)
      -- ^ 文書別ストレージ使用量の 1 文書あたり現在本文・過去リビジョン等・リビジョン数内訳整形 (M92)
    , fmtLocalCacheSummary           :: !(Int -> Int64 -> Int -> Int -> Int -> Text)
      -- ^ IndexedDB ローカルキャッシュ件数・容量と保護対象件数の要約整形
    , fmtBrowserStorageEstimate      :: !(Int64 -> Int64 -> Text)
      -- ^ ブラウザ全体ストレージ割当量の整形
    , fmtTrashRetentionSavedNotice   :: !(Maybe Int -> Text)
      -- ^ ゴミ箱自動期限削除設定保存時の完了通知整形
    , fmtTrashRetentionCustomLabel   :: !(Int -> Text)
      -- ^ カスタムゴミ箱保持日数ラベル整形
    , fmtTrashRemainingBadge         :: !(Int -> Text)
      -- ^ ゴミ箱文書一覧行の残り日数バッジ整形
    , fmtOtherSessionsRevokedNotice  :: !(Int -> Text)
      -- ^ 他端末セッション一括サインアウト完了通知整形
    , fmtPruneBeforeRevLabel         :: !(Int -> Text)
      -- ^ 「rN より前を削除」モードラベル整形 (M93)
    , fmtPrunePreviewSummary         :: !(Int -> Int -> Int -> Int -> Int64 -> Int64 -> Text)
      -- ^ 削除見積もり要約整形 (deleted, remaining, oldestRev, curRev, freedBytes, afterBytes)
    , fmtPruneNamedSnapshotWarning   :: !(Int -> Text)
      -- ^ 削除対象に名前付きスナップショットが含まれる場合の警告文言整形
    , fmtPruneCompletedNotice        :: !(Int -> Int64 -> Text)
      -- ^ 過去リビジョン削除完了トースト通知文言整形
    }

-- | 解決済みロケールに対応する 'LocaleFormatter' を返す。
resolveLocaleFormatter :: ResolvedLocale -> LocaleFormatter
resolveLocaleFormatter ResolvedLocaleJa = jaLocaleFormatter
resolveLocaleFormatter ResolvedLocaleEn = enLocaleFormatter

-- | 'UiMessages' の解決済みロケールに対応する 'LocaleFormatter' を返す。
localeFormatterFor :: UiMessages -> LocaleFormatter
localeFormatterFor msgs = resolveLocaleFormatter msgs.uiLocale

-- | 日本語ロケール用の 'LocaleFormatter'。
jaLocaleFormatter :: LocaleFormatter
jaLocaleFormatter = LocaleFormatter
    { fmtListSep                    = "・"
    , fmtBackupIssueTitlePrefix     = ""
    , fmtSharePasscodeClearConflict = "パスコードの設定と解除は同時に指定できません"
    , fmtMacroStep                  = formatMacroStepLocalized False
    , fmtApiErrorReason             = formatApiErrorReasonJa
    , fmtExportSiteWarning          = formatExportSiteWarningJa
    , fmtParen                      = \ inner -> "（" <> inner <> "）"
    , fmtQuoted                     = \ inner -> "「" <> inner <> "」"
    , fmtFilterActiveAria           = formatFilterActiveAriaJa
    , fmtMacroExtStepLabel          = formatMacroExtStepLabelJa
    , fmtDocumentsCount             = \ n -> Txt.pack (show n) <> jaMessages.documentsCountUnit
    , fmtBulkSelectedCount          = \ n -> Txt.pack (show n) <> jaMessages.organizeUi.bulkSelectedCountSuffix
    , fmtSearchHitCount             = \ n -> Txt.pack (show n) <> jaMessages.organizeUi.searchHitCountSuffix
    , fmtPaletteMatchesCount        = \ n -> Txt.pack (show n) <> jaMessages.paletteUi.statusMatchesSuffix
    , fmtRecStepsCount              = \ n -> Txt.pack (show n) <> jaMessages.macroUi.recStepsSuffix
    , fmtMacroRecordStoppedNotice   = formatMacroRecordStoppedNoticeJa
    , fmtMacroReplayNotice          = formatMacroReplayNoticeJa
    , fmtBulkFailNotice             = formatBulkFailNoticeJa
    , fmtLintFixAllNotice           = \ cnt -> jaMessages.editorToolsUi.lintNoticeFixAllPrefix <> Txt.pack (show cnt) <> jaMessages.editorToolsUi.lintNoticeFixAllSuffix
    , fmtMergeCleanFolded           = \ cnt -> jaMessages.mergeCleanFoldedPrefix <> Txt.pack (show cnt) <> jaMessages.mergeCleanFoldedSuffix
    , fmtGoToLinePrompt             = formatGoToLinePromptJa
    , fmtGoToLineConfirm            = formatGoToLineConfirmJa
    , fmtRestoreIssuesMore          = \ remaining -> jaMessages.backupZipUi.restoreIssuesMorePrefix <> Txt.pack (show remaining) <> jaMessages.backupZipUi.restoreIssuesMoreSuffix
    , fmtReadingTime                = \ mins -> jaMessages.writingStatsUi.statsReadingApproxPrefix <> Txt.pack (show mins) <> jaMessages.writingStatsUi.statsReadingMinUnit
    , fmtManuscriptPages            = formatManuscriptPagesJa
    , fmtStorageDocsRatio           = formatStorageDocsRatioJa
    , fmtStorageBytesBreakdown      = formatStorageBytesBreakdownJa
    , fmtStorageRevisionLimit       = \ maxRevs -> "最大 " <> Txt.pack (show maxRevs) <> " 件 / 文書"
    , fmtDocStorageSummary          = formatDocStorageSummaryJa
    , fmtDocStorageItemBreakdown    = formatDocStorageItemBreakdownJa
    , fmtLocalCacheSummary          = formatLocalCacheSummaryJa
    , fmtBrowserStorageEstimate     = \ usageB quotaB -> "ブラウザ全体割当（参考）: " <> formatStorageBytes usageB <> " / " <> formatStorageBytes quotaB
    , fmtTrashRetentionSavedNotice  = formatTrashRetentionSavedNoticeJa
    , fmtTrashRetentionCustomLabel  = \ days -> "カスタム: " <> Txt.pack (show days) <> "日"
    , fmtTrashRemainingBadge        = formatTrashRemainingBadgeJa
    , fmtOtherSessionsRevokedNotice = formatOtherSessionsRevokedNoticeJa
    , fmtPruneBeforeRevLabel        = \ rev -> "r" <> Txt.pack (show rev) <> " より前を削除"
    , fmtPrunePreviewSummary        = formatPrunePreviewSummaryJa
    , fmtPruneNamedSnapshotWarning  = \ n -> "注意: 削除対象に名前付きスナップショットが " <> Txt.pack (show n) <> " 件含まれています。"
    , fmtPruneCompletedNotice       = formatPruneCompletedNoticeJa
    }

-- | 英語ロケール用の 'LocaleFormatter'。
enLocaleFormatter :: LocaleFormatter
enLocaleFormatter = LocaleFormatter
    { fmtListSep                    = ", "
    , fmtBackupIssueTitlePrefix     = " "
    , fmtSharePasscodeClearConflict = "passcode and clear_passcode cannot be set at the same time"
    , fmtMacroStep                  = formatMacroStepLocalized True
    , fmtApiErrorReason             = formatApiErrorReasonEn
    , fmtExportSiteWarning          = formatExportSiteWarningEn
    , fmtParen                      = \ inner -> " (" <> inner <> ")"
    , fmtQuoted                     = \ inner -> "\"" <> inner <> "\""
    , fmtFilterActiveAria           = formatFilterActiveAriaEn
    , fmtMacroExtStepLabel          = formatMacroExtStepLabelEn
    , fmtDocumentsCount             = \ n -> formatCountEn n "doc" "docs"
    , fmtBulkSelectedCount          = \ n -> Txt.pack (show n) <> " selected"
    , fmtSearchHitCount             = \ n -> formatCountEn n "match" "matches"
    , fmtPaletteMatchesCount        = \ n -> formatCountEn n "match" "matches"
    , fmtRecStepsCount              = \ n -> formatCountEn n "step" "steps"
    , fmtMacroRecordStoppedNotice   = formatMacroRecordStoppedNoticeEn
    , fmtMacroReplayNotice          = formatMacroReplayNoticeEn
    , fmtBulkFailNotice             = formatBulkFailNoticeEn
    , fmtLintFixAllNotice           = \ cnt -> "Applied " <> formatCountEn cnt "quick fix" "quick fixes" <> "."
    , fmtMergeCleanFolded           = \ cnt -> "... " <> formatCountEn cnt "unchanged line" "unchanged lines" <> " folded"
    , fmtGoToLinePrompt             = formatGoToLinePromptEn
    , fmtGoToLineConfirm            = formatGoToLineConfirmEn
    , fmtRestoreIssuesMore          = \ remaining -> "...and " <> formatCountEn remaining "more error" "more errors"
    , fmtReadingTime                = \ mins -> "~" <> formatCountEn mins "min" "mins"
    , fmtManuscriptPages            = formatManuscriptPagesEn
    , fmtStorageDocsRatio           = formatStorageDocsRatioEn
    , fmtStorageBytesBreakdown      = formatStorageBytesBreakdownEn
    , fmtStorageRevisionLimit       = \ maxRevs -> "Up to " <> formatCountEn maxRevs "revision" "revisions" <> " / doc"
    , fmtDocStorageSummary          = formatDocStorageSummaryEn
    , fmtDocStorageItemBreakdown    = formatDocStorageItemBreakdownEn
    , fmtLocalCacheSummary          = formatLocalCacheSummaryEn
    , fmtBrowserStorageEstimate     = \ usageB quotaB -> "Browser origin estimate: " <> formatStorageBytes usageB <> " / " <> formatStorageBytes quotaB
    , fmtTrashRetentionSavedNotice  = formatTrashRetentionSavedNoticeEn
    , fmtTrashRetentionCustomLabel  = \ days -> "Custom: " <> formatCountEn days "day" "days"
    , fmtTrashRemainingBadge        = formatTrashRemainingBadgeEn
    , fmtOtherSessionsRevokedNotice = formatOtherSessionsRevokedNoticeEn
    , fmtPruneBeforeRevLabel        = \ rev -> "Delete before r" <> Txt.pack (show rev)
    , fmtPrunePreviewSummary        = formatPrunePreviewSummaryEn
    , fmtPruneNamedSnapshotWarning  = \ n -> "Warning: " <> formatCountEn n "named snapshot" "named snapshots" <> " will be deleted."
    , fmtPruneCompletedNotice       = formatPruneCompletedNoticeEn
    }

formatApiErrorReasonJa :: ApiErrorReason -> Text
formatApiErrorReasonJa reason = case reason of
    ReasonRevisionConflict ->
        jaMessages.errConflictMessage
    ReasonUpdatedAtConflict ->
        jaMessages.errConflictMessage
    ReasonDocumentInTrash ->
        "ゴミ箱にある文書は変更できません。先にゴミ箱から復元してください。"
    ReasonDocumentNotTrashed ->
        "完全削除を行うには、先に文書をゴミ箱へ移動してください。"
    ReasonDocumentIdAlreadyExists ->
        "同じ文書 ID の文書がすでに存在します。"
    ReasonPreferencesVersionConflict ->
        "別端末で設定が更新されました。最新設定を再読込してから再度お試しください。"
    ReasonUsernameAlreadyExists ->
        jaMessages.errUsernameAlreadyExists
    ReasonUserIdAlreadyExists ->
        "同じユーザー ID のアカウントがすでに存在します。"
    ReasonCannotRevokeCurrentSession ->
        "現在ログイン中のセッションは個別解除できません。ログアウトを使用してください。"
    ReasonPayloadTooLarge ->
        jaMessages.errPayloadTooLarge
    ReasonQuotaDocumentsExceeded ->
        "文書数の上限に達しました。不要な文書を削除し、ゴミ箱を空にしてから再度お試しください。"
    ReasonQuotaRevisionsExceeded ->
        "この文書のリビジョン保存件数が上限に達しました。"
    ReasonQuotaStorageExceeded ->
        "保存容量の上限に達しました。不要な文書を削除するかゴミ箱を空にしてから再度お試しください。"
    ReasonQuotaPreferencesExceeded ->
        "同期設定データのサイズ上限を超えています。"
    ReasonQuotaTemplatesExceeded ->
        "テンプレート数の上限に達しました。不要なテンプレートを削除してから追加してください。"
    ReasonRewindMemoryLimitExceeded ->
        "履歴データが大きすぎるため、サーバのメモリ上限によりこのリビジョンを復元できません。"
    ReasonCsrfInvalid ->
        "セキュリティトークンが無効または期限切れです。画面を再読込して再度お試しください。"
    ReasonOriginMismatch ->
        "送信元オリジンの検証により操作が拒否されました。画面を再読込して再度お試しください。"
    ReasonRegistrationClosed ->
        jaMessages.errRegistrationDisabled
    ReasonNotAcceptable ->
        "要求されたレスポンス形式には対応していません。"
    ReasonUnsupportedMediaType ->
        "送信されたデータ形式はサーバでサポートされていません。"

formatApiErrorReasonEn :: ApiErrorReason -> Text
formatApiErrorReasonEn reason = case reason of
    ReasonRevisionConflict ->
        enMessages.errConflictMessage
    ReasonUpdatedAtConflict ->
        enMessages.errConflictMessage
    ReasonDocumentInTrash ->
        "This document is in the trash. Restore it before making changes."
    ReasonDocumentNotTrashed ->
        "Move the document to the trash before permanently deleting it."
    ReasonDocumentIdAlreadyExists ->
        "A document with the same ID already exists."
    ReasonPreferencesVersionConflict ->
        "Settings were updated on another device. Reload and try again."
    ReasonUsernameAlreadyExists ->
        enMessages.errUsernameAlreadyExists
    ReasonUserIdAlreadyExists ->
        "An account with the same user ID already exists."
    ReasonCannotRevokeCurrentSession ->
        "You cannot revoke the current session here. Use Logout instead."
    ReasonPayloadTooLarge ->
        enMessages.errPayloadTooLarge
    ReasonQuotaDocumentsExceeded ->
        "Document count quota exceeded. Delete unused documents and empty the trash to free space."
    ReasonQuotaRevisionsExceeded ->
        "Revision count limit for this document has been reached."
    ReasonQuotaStorageExceeded ->
        "Storage quota exceeded. Delete unused documents or empty the trash to free space."
    ReasonQuotaPreferencesExceeded ->
        "Synced preferences payload exceeds the allowed size limit."
    ReasonQuotaTemplatesExceeded ->
        "Template count limit reached. Delete an existing template before adding a new one."
    ReasonRewindMemoryLimitExceeded ->
        "Revision history is too large to rewind within server memory limits."
    ReasonCsrfInvalid ->
        "Security token expired or invalid. Reload the page and try again."
    ReasonOriginMismatch ->
        "Request origin was rejected by server security policy. Reload the page and try again."
    ReasonRegistrationClosed ->
        enMessages.errRegistrationDisabled
    ReasonNotAcceptable ->
        "Server could not produce a response in the requested format."
    ReasonUnsupportedMediaType ->
        "Request content type is not supported by the server."

formatExportSiteWarningJa :: ExportSiteWarningKind -> Text
formatExportSiteWarningJa warn = case warn of
    WarnNarouRubyBaseTooLong cnt ->
        "小説家になろうのルビ親文字上限（10文字）を超える箇所が " <> Txt.pack (show cnt) <> " 件あります。"
    WarnNarouRubyReadingTooLong cnt ->
        "小説家になろうのルビ読み上限（20文字）を超える箇所が " <> Txt.pack (show cnt) <> " 件あります。"
    WarnNarouKakuyomuBoutenUnsupported cnt ->
        "小説家になろう非対応のカクヨム傍点記法（《《…》》）が " <> Txt.pack (show cnt) <> " 件残っています。傍点変換を「1文字ルビ展開」または「除去」にすることを推奨します。"
    WarnKakuyomuRubyBaseTooLong cnt ->
        "カクヨムのルビ親文字目安上限（10文字）を超える箇所が " <> Txt.pack (show cnt) <> " 件あります。"
    WarnKakuyomuRubyReadingTooLong cnt ->
        "カクヨムのルビ読み目安上限（20文字）を超える箇所が " <> Txt.pack (show cnt) <> " 件あります。"
    WarnAozoraRubyLongReading cnt ->
        "ルビ読みが 20 文字を超える長い箇所が " <> Txt.pack (show cnt) <> " 件あります（組版崩れにご注意ください）。"
    WarnAozoraKakuyomuBoutenUnsupported cnt ->
        "青空文庫形式では非標準のカクヨム傍点記法（《《…》》）が " <> Txt.pack (show cnt) <> " 件残っています。"
    WarnPlainNoBoutenMarkupRemains cnt ->
        "傍点記法（《《…》》）が " <> Txt.pack (show cnt) <> " 件残っています。"
    WarnLongBodyChars actual limit ->
        "変換後の本文が " <> Txt.pack (show actual) <> " 文字あります（対象サイトの 1 話目安上限 " <> Txt.pack (show limit) <> " 文字を超過）。"

formatExportSiteWarningEn :: ExportSiteWarningKind -> Text
formatExportSiteWarningEn warn = case warn of
    WarnNarouRubyBaseTooLong cnt ->
        formatCountEn cnt "ruby base exceeds" "ruby bases exceed" <> " Shosetsuka ni Narou's 10-character limit."
    WarnNarouRubyReadingTooLong cnt ->
        formatCountEn cnt "ruby reading exceeds" "ruby readings exceed" <> " Shosetsuka ni Narou's 20-character limit."
    WarnNarouKakuyomuBoutenUnsupported cnt ->
        formatCountEn cnt "Kakuyomu emphasis-dot span" "Kakuyomu emphasis-dot spans" <> " (《《...》》) remain, which Narou does not support. Consider converting to per-character ruby dots or stripping them."
    WarnKakuyomuRubyBaseTooLong cnt ->
        formatCountEn cnt "ruby base exceeds" "ruby bases exceed" <> " Kakuyomu's 10-character guideline."
    WarnKakuyomuRubyReadingTooLong cnt ->
        formatCountEn cnt "ruby reading exceeds" "ruby readings exceed" <> " Kakuyomu's 20-character guideline."
    WarnAozoraRubyLongReading cnt ->
        formatCountEn cnt "ruby reading exceeds" "ruby readings exceed" <> " 20 characters (watch for typesetting issues)."
    WarnAozoraKakuyomuBoutenUnsupported cnt ->
        formatCountEn cnt "non-standard Kakuyomu emphasis-dot span" "non-standard Kakuyomu emphasis-dot spans" <> " (《《...》》) remain for Aozora Bunko format."
    WarnPlainNoBoutenMarkupRemains cnt ->
        formatCountEn cnt "emphasis-dot span" "emphasis-dot spans" <> " (《《...》》) remain."
    WarnLongBodyChars actual limit ->
        "Converted body has " <> formatCountEn actual "character" "characters" <> " (exceeds site episode guideline of " <> Txt.pack (show limit) <> ")."

formatFilterActiveAriaJa :: Text -> Int -> Text
formatFilterActiveAriaJa baseAria count
    | count <= 0 = baseAria
    | otherwise  = baseAria <> "（" <> Txt.pack (show count) <> jaMessages.filterActiveCountSuffix <> "）"

formatFilterActiveAriaEn :: Text -> Int -> Text
formatFilterActiveAriaEn baseAria count
    | count <= 0 = baseAria
    | otherwise  = baseAria <> " (" <> Txt.pack (show count) <> " active)"

formatMacroExtStepLabelJa :: Text -> Text -> Maybe Int -> Text
formatMacroExtStepLabelJa cmdLbl extLbl mParamCount =
    let argSuffix :: Text
        argSuffix = case mParamCount of
            Just n | n > 0 -> " [引数 " <> Txt.pack (show n) <> "件]"
            _              -> ""
    in  "拡張: " <> cmdLbl <> " (" <> extLbl <> ")" <> argSuffix

formatMacroExtStepLabelEn :: Text -> Text -> Maybe Int -> Text
formatMacroExtStepLabelEn cmdLbl extLbl mParamCount =
    let argSuffix :: Text
        argSuffix = case mParamCount of
            Just n | n > 0 -> " [" <> formatCountEn n "arg" "args" <> "]"
            _              -> ""
    in  "Extension: " <> cmdLbl <> " (" <> extLbl <> ")" <> argSuffix

formatMacroRecordStoppedNoticeJa :: Int -> Bool -> Text
formatMacroRecordStoppedNoticeJa stepCount truncated =
    let ui :: MacroUiMessages
        ui = jaMessages.macroUi
        trunc :: Text
        trunc = if truncated then ui.noticeRecordTruncatedSuffix else ""
    in  ui.noticeRecordStoppedPrefix <> Txt.pack (show stepCount) <> ui.noticeRecordStoppedSuffix <> trunc

formatMacroRecordStoppedNoticeEn :: Int -> Bool -> Text
formatMacroRecordStoppedNoticeEn stepCount truncated =
    let trunc :: Text
        trunc = if truncated then " (step limit reached; extra steps omitted)" else ""
    in  "Macro saved (" <> formatCountEn stepCount "step" "steps" <> ")." <> trunc

formatMacroReplayNoticeJa :: Text -> Int -> Text -> Text
formatMacroReplayNoticeJa stopReason completed errDetail =
    let ui :: MacroUiMessages
        ui = jaMessages.macroUi
        cntTxt :: Text
        cntTxt = Txt.pack (show completed)
    in  case stopReason of
            "reached_end" ->
                ui.noticeReplayCompletedPrefix <> cntTxt <> ui.noticeReplayReachedEndSuffix
            "stalled" ->
                ui.noticeReplayCompletedPrefix <> cntTxt <> ui.noticeReplayStalledSuffix
            "search_wrapped" ->
                ui.noticeReplayCompletedPrefix <> cntTxt <> ui.noticeReplaySearchWrapped
            "max_iterations" ->
                ui.noticeReplayCompletedPrefix <> cntTxt <> ui.noticeReplayMaxIterSuffix
            "size_limit" ->
                ui.noticeReplayCompletedPrefix <> cntTxt <> ui.noticeReplaySizeLimitSuffix
            "extension_error" ->
                let detail :: Text
                    detail = if Txt.null (Txt.strip errDetail) then jaMessages.errExtensionFailedPrefix else Txt.strip errDetail
                in  ui.noticeReplayExtErrorPrefix <> detail
            "cancelled" ->
                ui.noticeReplayCancelled
            _ ->
                ui.noticeReplayCompletedPrefix <> cntTxt <> ui.noticeReplayCompletedSuffix

formatMacroReplayNoticeEn :: Text -> Int -> Text -> Text
formatMacroReplayNoticeEn stopReason completed errDetail =
    let timesTxt :: Text
        timesTxt = formatCountEn completed "time" "times"
    in  case stopReason of
            "reached_end" ->
                "Macro replayed " <> timesTxt <> " and reached the end of the document."
            "stalled" ->
                "Macro stopped safely after " <> timesTxt <> " because no further progress was made."
            "search_wrapped" ->
                "Macro stopped after " <> timesTxt <> " because search reached the end of matches."
            "max_iterations" ->
                "Macro stopped at the safety limit (" <> timesTxt <> ")."
            "size_limit" ->
                "Macro stopped after " <> timesTxt <> " because the 5 MiB document size limit was reached."
            "extension_error" ->
                let detail :: Text
                    detail = if Txt.null (Txt.strip errDetail) then enMessages.errExtensionFailedPrefix else Txt.strip errDetail
                in  enMessages.macroUi.noticeReplayExtErrorPrefix <> detail
            "cancelled" ->
                enMessages.macroUi.noticeReplayCancelled
            _ ->
                "Macro replayed " <> timesTxt <> "."

formatBulkFailNoticeJa :: Int -> Text
formatBulkFailNoticeJa failCount
    | failCount <= 0 = ""
    | otherwise      = jaMessages.noticeBulkFailCountPrefix <> Txt.pack (show failCount) <> jaMessages.noticeBulkFailCountSuffix <> jaMessages.noticeBulkFailDetailClose

formatBulkFailNoticeEn :: Int -> Text
formatBulkFailNoticeEn failCount
    | failCount <= 0 = ""
    | otherwise      = " (" <> Txt.pack (show failCount) <> " failed)"

formatGoToLinePromptJa :: Int -> Int -> Text
formatGoToLinePromptJa totalLines currentLine =
    let pUi :: PaletteUiMessages
        pUi = jaMessages.paletteUi
    in  pUi.goToLinePromptHintPrefix <> Txt.pack (show totalLines) <> pUi.goToLinePromptHintSuffix <> Txt.pack (show currentLine) <> pUi.goToLinePromptCurrentSuffix

formatGoToLinePromptEn :: Int -> Int -> Text
formatGoToLinePromptEn totalLines currentLine =
    "Enter a line number from 1 to " <> Txt.pack (show totalLines) <> " (currently line " <> Txt.pack (show currentLine) <> ")"

formatGoToLineConfirmJa :: Int -> Maybe Int -> Text
formatGoToLineConfirmJa targetLine mClampedTo =
    let pUi :: PaletteUiMessages
        pUi = jaMessages.paletteUi
        clampNote :: Text
        clampNote = case mClampedTo of
            Just lastLn -> pUi.goToLineClampedNotePrefix <> Txt.pack (show lastLn) <> pUi.goToLineClampedNoteSuffix
            Nothing     -> ""
    in  pUi.goToLineConfirmPrefix <> Txt.pack (show targetLine) <> pUi.goToLineConfirmSuffix <> clampNote

formatGoToLineConfirmEn :: Int -> Maybe Int -> Text
formatGoToLineConfirmEn targetLine mClampedTo =
    let clampNote :: Text
        clampNote = case mClampedTo of
            Just lastLn -> " (moves to last line " <> Txt.pack (show lastLn) <> ")"
            Nothing     -> ""
    in  "Jump to line " <> Txt.pack (show targetLine) <> clampNote

formatManuscriptPagesJa :: Text -> Int -> Text
formatManuscriptPagesJa pagesTxt lineCount =
    let sUi :: WritingStatsUiMessages
        sUi = jaMessages.writingStatsUi
    in  pagesTxt <> sUi.statsManuscriptPageUnit <> sUi.statsManuscriptLinesPrefix <> Txt.pack (show lineCount) <> sUi.statsManuscriptLinesSuffix

formatManuscriptPagesEn :: Text -> Int -> Text
formatManuscriptPagesEn pagesTxt lineCount =
    let pageUnit :: Text
        pageUnit = if pagesTxt == "1" || pagesTxt == "1.0" then "page" else "pages"
    in  pagesTxt <> " " <> pageUnit <> " (" <> formatCountEn lineCount "line" "lines" <> ")"

formatStorageDocsRatioJa :: Int -> Int -> Int -> Text
formatStorageDocsRatioJa activeDocs trashedDocs maxDocs =
    Txt.pack (show (activeDocs + trashedDocs))
        <> " / "
        <> Txt.pack (show maxDocs)
        <> " 件（稼働中 "
        <> Txt.pack (show activeDocs)
        <> "・ゴミ箱 "
        <> Txt.pack (show trashedDocs)
        <> "）"

formatStorageDocsRatioEn :: Int -> Int -> Int -> Text
formatStorageDocsRatioEn activeDocs trashedDocs maxDocs =
    Txt.pack (show (activeDocs + trashedDocs))
        <> " / "
        <> Txt.pack (show maxDocs)
        <> " docs ("
        <> Txt.pack (show activeDocs)
        <> " active, "
        <> Txt.pack (show trashedDocs)
        <> " in Trash)"

formatStorageBytesBreakdownJa :: Int64 -> Int64 -> Int64 -> Text
formatStorageBytesBreakdownJa activeB trashedB prefsB =
    "内訳: 稼働中 "
        <> formatStorageBytes activeB
        <> " / ゴミ箱 "
        <> formatStorageBytes trashedB
        <> " / 設定 "
        <> formatStorageBytes prefsB

formatStorageBytesBreakdownEn :: Int64 -> Int64 -> Int64 -> Text
formatStorageBytesBreakdownEn activeB trashedB prefsB =
    "Breakdown: Active "
        <> formatStorageBytes activeB
        <> " / Trash "
        <> formatStorageBytes trashedB
        <> " / Preferences "
        <> formatStorageBytes prefsB

formatDocStorageSummaryJa :: Int -> Int -> Int64 -> Text
formatDocStorageSummaryJa shownCnt totalCnt totalB
    | shownCnt < totalCnt =
        "上位 "
            <> Txt.pack (show shownCnt)
            <> " / "
            <> Txt.pack (show totalCnt)
            <> " 件を表示中（合計 "
            <> formatStorageBytes totalB
            <> "）"
    | otherwise =
        "全 "
            <> Txt.pack (show totalCnt)
            <> " 件（合計 "
            <> formatStorageBytes totalB
            <> "）"

formatDocStorageSummaryEn :: Int -> Int -> Int64 -> Text
formatDocStorageSummaryEn shownCnt totalCnt totalB
    | shownCnt < totalCnt =
        "Showing top "
            <> Txt.pack (show shownCnt)
            <> " of "
            <> formatCountEn totalCnt "document" "documents"
            <> " (Total "
            <> formatStorageBytes totalB
            <> ")"
    | otherwise =
        formatCountEn totalCnt "document" "documents"
            <> " (Total "
            <> formatStorageBytes totalB
            <> ")"

formatDocStorageItemBreakdownJa :: Int64 -> Int64 -> Int -> Text
formatDocStorageItemBreakdownJa currentB historyB revCnt =
    "現在: "
        <> formatStorageBytes currentB
        <> " / 過去リビジョン等: "
        <> formatStorageBytes historyB
        <> "・"
        <> Txt.pack (show revCnt)
        <> " リビジョン"

formatDocStorageItemBreakdownEn :: Int64 -> Int64 -> Int -> Text
formatDocStorageItemBreakdownEn currentB historyB revCnt =
    "Current: "
        <> formatStorageBytes currentB
        <> " / History etc.: "
        <> formatStorageBytes historyB
        <> " · "
        <> formatCountEn revCnt "revision" "revisions"

formatLocalCacheSummaryJa :: Int -> Int64 -> Int -> Int -> Int -> Text
formatLocalCacheSummaryJa cachedCnt cachedB draftCnt pendingCnt conflictCnt =
    "キャッシュ済み: "
        <> Txt.pack (show cachedCnt)
        <> " 件（"
        <> formatStorageBytes cachedB
        <> "） / 保護中: ドラフト "
        <> Txt.pack (show draftCnt)
        <> "・未同期 "
        <> Txt.pack (show pendingCnt)
        <> "・競合 "
        <> Txt.pack (show conflictCnt)

formatLocalCacheSummaryEn :: Int -> Int64 -> Int -> Int -> Int -> Text
formatLocalCacheSummaryEn cachedCnt cachedB draftCnt pendingCnt conflictCnt =
    "Cached: "
        <> formatCountEn cachedCnt "doc" "docs"
        <> " ("
        <> formatStorageBytes cachedB
        <> ") / Protected: "
        <> formatCountEn draftCnt "draft" "drafts"
        <> ", "
        <> Txt.pack (show pendingCnt)
        <> " pending, "
        <> formatCountEn conflictCnt "conflict" "conflicts"

formatTrashRetentionSavedNoticeJa :: Maybe Int -> Text
formatTrashRetentionSavedNoticeJa Nothing     = jaMessages.accountStorageUi.noticeTrashRetentionSavedOff
formatTrashRetentionSavedNoticeJa (Just days) = "ゴミ箱の自動期限削除を " <> Txt.pack (show days) <> " 日後に設定しました。"

formatTrashRetentionSavedNoticeEn :: Maybe Int -> Text
formatTrashRetentionSavedNoticeEn Nothing     = enMessages.accountStorageUi.noticeTrashRetentionSavedOff
formatTrashRetentionSavedNoticeEn (Just days) = "Automatic Trash deletion set to " <> formatCountEn days "day" "days" <> "."

formatTrashRemainingBadgeJa :: Int -> Text
formatTrashRemainingBadgeJa daysLeft
    | daysLeft <= 0 = jaMessages.accountStorageUi.trashExpiryBadgeToday
    | otherwise     = "あと" <> Txt.pack (show daysLeft) <> "日で削除"

formatTrashRemainingBadgeEn :: Int -> Text
formatTrashRemainingBadgeEn daysLeft
    | daysLeft <= 0 = enMessages.accountStorageUi.trashExpiryBadgeToday
    | otherwise     = formatCountEn daysLeft "day" "days" <> " left"

formatOtherSessionsRevokedNoticeJa :: Int -> Text
formatOtherSessionsRevokedNoticeJa count
    | count <= 0 = jaMessages.accountStorageUi.noticeOtherSessionsRevokedNone
    | otherwise  = Txt.pack (show count) <> " 件の他端末セッションをサインアウトしました（現在の端末はログインを維持しています）。"

formatOtherSessionsRevokedNoticeEn :: Int -> Text
formatOtherSessionsRevokedNoticeEn count
    | count <= 0 = enMessages.accountStorageUi.noticeOtherSessionsRevokedNone
    | otherwise  = "Signed out " <> formatCountEn count "other device" "other devices" <> " (this device remains signed in)."

formatPrunePreviewSummaryJa :: Int -> Int -> Int -> Int -> Int64 -> Int64 -> Text
formatPrunePreviewSummaryJa deletedCnt remainingCnt oldestRev curRev freedB afterB =
    "削除対象: "
        <> Txt.pack (show deletedCnt)
        <> " 版 / 残存: "
        <> Txt.pack (show remainingCnt)
        <> " 版（r"
        <> Txt.pack (show oldestRev)
        <> (if oldestRev == curRev then "" else "〜r" <> Txt.pack (show curRev))
        <> "） / 削減見込み: "
        <> formatStorageBytes freedB
        <> "（削除後: "
        <> formatStorageBytes afterB
        <> "）"

formatPrunePreviewSummaryEn :: Int -> Int -> Int -> Int -> Int64 -> Int64 -> Text
formatPrunePreviewSummaryEn deletedCnt remainingCnt oldestRev curRev freedB afterB =
    "To delete: "
        <> formatCountEn deletedCnt "revision" "revisions"
        <> " / Keeping: "
        <> formatCountEn remainingCnt "revision" "revisions"
        <> " (r"
        <> Txt.pack (show oldestRev)
        <> (if oldestRev == curRev then "" else "..r" <> Txt.pack (show curRev))
        <> ") / Est. freed: "
        <> formatStorageBytes freedB
        <> " (after: "
        <> formatStorageBytes afterB
        <> ")"

formatPruneCompletedNoticeJa :: Int -> Int64 -> Text
formatPruneCompletedNoticeJa deletedCnt freedB
    | deletedCnt <= 0 = "削除対象の過去リビジョンはありませんでした。"
    | otherwise       =
        "過去リビジョン "
            <> Txt.pack (show deletedCnt)
            <> " 版を削除し、"
            <> formatStorageBytes freedB
            <> " を削減しました。"

formatPruneCompletedNoticeEn :: Int -> Int64 -> Text
formatPruneCompletedNoticeEn deletedCnt freedB
    | deletedCnt <= 0 = "No past revisions were deleted."
    | otherwise       =
        "Deleted "
            <> formatCountEn deletedCnt "past revision" "past revisions"
            <> " and freed "
            <> formatStorageBytes freedB
            <> "."

-- | マクロ 1 ステップを現在の UI ロケールに応じた読みやすいラベルへ整形する。
formatMacroStep :: UiMessages -> MacroStep -> Text
formatMacroStep msgs = (localeFormatterFor msgs).fmtMacroStep

-- | 項目リストを現在の UI ロケールに応じた区切り文字（日本語: @・@ / 英語: @, @）で連結する。
formatListItems :: UiMessages -> [Text] -> Text
formatListItems msgs = Txt.intercalate (localeFormatterFor msgs).fmtListSep

-- | 文書フォーマットをユーザー向け表示文字列へ変換する。
formatDocumentFormat :: UiMessages -> DocumentFormat -> Text
formatDocumentFormat msgs FormatMarkdown  = msgs.formatMarkdownLabel
formatDocumentFormat msgs FormatPlainText = msgs.formatPlainTextLabel

-- | 拡張カテゴリをユーザー向け表示文字列へ変換する。
formatExtensionCategory :: UiMessages -> ExtensionCategory -> Text
formatExtensionCategory msgs CategoryFormatting    = msgs.extensionsCatFormatting
formatExtensionCategory msgs CategoryMarkdown      = msgs.extensionsCatMarkdown
formatExtensionCategory msgs CategoryTextTransform = msgs.extensionsCatTextTransform
formatExtensionCategory msgs CategoryLint          = msgs.editorToolsUi.extCatLint

-- | 拡張機能が提供する多言語テキスト ('LocalizedText') を現在の UI ロケールへ解決する。
localizeText :: UiMessages -> LocalizedText -> Text
localizeText msgs = resolveLocalizedText msgs.uiLocale

-- | 拡張コマンド実行エラーをユーザー向けの表示文言へ整形する。
formatExtensionError :: UiMessages -> ExtensionError -> Text
formatExtensionError msgs err = case err of
    ExtensionUnsupportedFormat{} ->
        msgs.errExtensionUnsupportedFmt
    ExtensionCommandNotFound{} ->
        msgs.errExtensionNotFound
    ExtensionExecutionError _ detail ->
        msgs.errExtensionFailedPrefix <> " (" <> localizeText msgs detail <> ")"

-- | 拡張コマンドの実行完了サマリ ('Maybe LocalizedText') を現在の UI ロケールへ解決する。
-- 拡張が非空のサマリを返した場合はそれを優先し、'Nothing' または空白のみの場合は
-- 'noticeExtensionApplied' へフォールバックする。
formatExtensionSummary :: UiMessages -> Maybe LocalizedText -> Text
formatExtensionSummary msgs mSummary = case mSummary of
    Just lt ->
        let resolved :: Text
            resolved = Txt.strip (localizeText msgs lt)
        in  if Txt.null resolved
                then msgs.noticeExtensionApplied
                else resolved
    Nothing ->
        msgs.noticeExtensionApplied

-- | ドメイン検証エラーをユーザー向けの表示文言へ整形する。
formatValidationError :: UiMessages -> ValidationError -> Text
formatValidationError msgs err = case err of
    DocumentValError sub    -> formatDocError sub
    QueryValError sub       -> formatQueryError sub
    AuthValError sub        -> formatAuthError sub
    RevisionValError sub    -> formatRevisionError sub
    TemplateValError sub    -> formatTemplateError sub
    ShareValError sub       -> formatShareError sub
    PreferencesValError sub -> formatPrefsError sub
  where
    formatDocError :: DocumentValidationError -> Text
    formatDocError sub = case sub of
        TitleTooLong actual limit      -> withLimit msgs.valTitleTooLong actual limit
        TitleContainsControlChar       -> withDetail msgs.valTitleControlChar
        BodyTooLarge{}                 -> msgs.errPayloadTooLarge
        EmptyTag                       -> withDetail msgs.valEmptyTag
        TagTooLong actual limit        -> withLimit msgs.valTagTooLong actual limit
        TagContainsControlChar{}       -> withDetail msgs.valTagControlChar
        TooManyTags actual limit       -> withLimit msgs.valTooManyTags actual limit
        EmptyFolderPath                -> withDetail msgs.valEmptyFolder
        FolderPathTooLong actual limit -> withLimit msgs.valFolderTooLong actual limit
        FolderPathTooDeep actual limit -> withLimit msgs.valFolderTooDeep actual limit
        InvalidFolderPathSegment{}     -> withDetail msgs.valFolderInvalidSegment
        _                              -> withDetail (toText err)

    formatQueryError :: QueryValidationError -> Text
    formatQueryError sub = case sub of
        SearchQueryTooLong actual limit    -> withLimit msgs.valSearchTooLong actual limit
        SearchQueryContainsControlChar     -> withDetail msgs.valSearchControlChar
        EmptyBatchDocuments                -> withDetail msgs.organizeUi.valBatchDocumentsEmpty
        TooManyBatchDocuments actual limit -> withLimit msgs.organizeUi.valBatchDocumentsTooMany actual limit
        EmptyBatchTags                     -> withDetail msgs.organizeUi.valBatchTagsEmpty
        FolderRenameSamePath{}             -> withDetail msgs.organizeUi.valFolderRenameSame
        FolderRenameIntoDescendant{}       -> withDetail msgs.organizeUi.valFolderRenameDescendant
        TagRenameSameName{}                -> withDetail msgs.organizeUi.valTagRenameSame
        _                                  -> withDetail (toText err)

    formatAuthError :: AuthValidationError -> Text
    formatAuthError sub = case sub of
        UsernameTooShort actual minLen   -> withMinLimit msgs.valUsernameTooShort actual minLen
        UsernameTooLong actual maxLen    -> withLimit msgs.valUsernameTooLong actual maxLen
        InvalidUsernameFormat{}          -> withDetail msgs.valUsernameInvalidFormat
        DisplayNameTooLong actual maxLen -> withLimit msgs.valDisplayNameTooLong actual maxLen
        DisplayNameContainsControlChar   -> withDetail msgs.valDisplayNameControlChar
        EmptyPassword                    -> withDetail msgs.valEmptyPassword
        PasswordTooShort actual minLen   -> withMinLimit msgs.valPasswordTooShort actual minLen
        PasswordTooLong actual maxBytes  -> withLimit msgs.valPasswordTooLong actual maxBytes
        PasswordContainsNullChar         -> withDetail msgs.valPasswordNullChar
        TrashRetentionDaysOutOfRange{}   -> msgs.accountStorageUi.valTrashRetentionOutOfRange
        EmptySessionId                   -> msgs.accountStorageUi.valSessionIdInvalid
        SessionIdTooLong{}               -> msgs.accountStorageUi.valSessionIdInvalid
        InvalidSessionIdChar{}           -> msgs.accountStorageUi.valSessionIdInvalid
        _                                -> withDetail (toText err)

    formatRevisionError :: RevisionValidationError -> Text
    formatRevisionError sub = case sub of
        EmptyRevisionNote                 -> withDetail msgs.diffUi.valRevisionNoteEmpty
        RevisionNoteTooLong actual limit  -> withLimit msgs.diffUi.valRevisionNoteTooLong actual limit
        RevisionNoteContainsControlChar   -> withDetail msgs.diffUi.valRevisionNoteControlChar
        EmptySnapshotLabel                -> withDetail msgs.diffUi.valSnapshotLabelEmpty
        SnapshotLabelTooLong actual limit -> withLimit msgs.diffUi.valSnapshotLabelTooLong actual limit
        SnapshotLabelContainsControlChar  -> withDetail msgs.diffUi.valSnapshotLabelControlChar
        _                                 -> withDetail (toText err)

    formatTemplateError :: TemplateValidationError -> Text
    formatTemplateError sub = case sub of
        EmptyTemplateId                   -> withDetail msgs.templateUi.valTemplateIdInvalid
        TemplateIdTooLong{}               -> withDetail msgs.templateUi.valTemplateIdInvalid
        InvalidTemplateIdChar{}           -> withDetail msgs.templateUi.valTemplateIdInvalid
        EmptyTemplateName                 -> withDetail msgs.templateUi.valEmptyTemplateName
        TemplateNameTooLong actual limit  -> withLimit msgs.templateUi.valTemplateNameTooLong actual limit
        TemplateNameContainsControlChar   -> withDetail msgs.templateUi.valTemplateNameControlChar
        TemplateTitleTooLong actual limit -> withLimit msgs.templateUi.valTemplateTitleTooLong actual limit
        TemplateTitleContainsControlChar  -> withDetail msgs.templateUi.valTemplateTitleControlChar
        TemplateBodyTooLarge{}            -> msgs.templateUi.valTemplateBodyTooLarge

    formatShareError :: ShareValidationError -> Text
    formatShareError sub = case sub of
        EmptyShareToken                      -> msgs.shareUi.valShareTokenInvalid
        ShareTokenTooShort{}                 -> msgs.shareUi.valShareTokenInvalid
        ShareTokenTooLong{}                  -> msgs.shareUi.valShareTokenInvalid
        InvalidShareTokenChar{}              -> msgs.shareUi.valShareTokenInvalid
        EmptySharePasscode                   -> withDetail msgs.shareUi.valSharePasscodeEmpty
        SharePasscodeTooShort actual minLen  -> withMinLimit msgs.shareUi.valSharePasscodeTooShort actual minLen
        SharePasscodeTooLong actual maxBytes -> withLimit msgs.shareUi.valSharePasscodeTooLong actual maxBytes
        SharePasscodeContainsNullChar        -> withDetail msgs.shareUi.valSharePasscodeNullChar
        SharePasscodeClearConflict           -> withDetail (localeFormatterFor msgs).fmtSharePasscodeClearConflict
        ShareExpiryInPast                    -> withDetail msgs.shareUi.valShareExpiryInPast

    formatPrefsError :: PreferencesValidationError -> Text
    formatPrefsError sub = case sub of
        PreferencesPayloadTooLarge{} -> msgs.errPayloadTooLarge
        PreferencesFieldInvalid{}    -> withDetail (toText err)

    withDetail :: Text -> Text
    withDetail detail = msgs.errValidationPrefix <> " (" <> detail <> ")"

    withLimit :: Text -> Int -> Int -> Text
    withLimit label actual limit =
        withDetail (label <> ": " <> Txt.pack (show actual) <> "/" <> Txt.pack (show limit))

    withMinLimit :: Text -> Int -> Int -> Text
    withMinLimit label actual minLen =
        withDetail (label <> ": " <> Txt.pack (show actual) <> "/" <> Txt.pack (show minLen))

-- | 機械判読可能な詳細エラー理由 ('ApiErrorReason') をロケールに応じたユーザー向けメッセージへ整形する (M77 RF-API-02)。
formatApiErrorReason :: UiMessages -> ApiErrorReason -> Text
formatApiErrorReason msgs = (localeFormatterFor msgs).fmtApiErrorReason

-- | 'ApiClientError' をユーザー向けの分かりやすい表示文言へ整形する。
formatApiClientError :: UiMessages -> ApiClientError -> Text
formatApiClientError msgs (ClientValidationError vErr) =
    formatValidationError msgs vErr
formatApiClientError msgs (ClientNetworkError detail) =
    msgs.errNetworkPrefix <> " (" <> detail <> ")"
formatApiClientError msgs (ClientApiError _status apiErr) =
    case apiErr.reason of
        Just r -> formatApiErrorReason msgs r
        Nothing -> case apiErr.code of
            ErrUnauthorized       -> msgs.errUnauthorizedMessage
            ErrForbidden          -> msgs.errForbiddenMessage
            ErrNotFound           -> msgs.errNotFoundMessage
            ErrConflict           -> msgs.errConflictMessage
            ErrPayloadTooLarge    -> msgs.errPayloadTooLarge
            ErrRateLimited        -> msgs.errRateLimitedMessage
            ErrValidation         -> msgs.errValidationPrefix <> " (" <> apiErr.message <> ")"
            ErrMethodNotAllowed   -> msgs.errServerPrefix <> " (" <> apiErr.message <> ")"
            ErrInternalServer     -> msgs.errServerPrefix <> " (" <> apiErr.message <> ")"
            ErrServiceUnavailable -> msgs.errServerPrefix <> " (" <> apiErr.message <> ")"
formatApiClientError msgs (ClientHttpError status detail)
    | Txt.null detail = msgs.errServerPrefix <> " (HTTP " <> Txt.pack (show status) <> ")"
    | otherwise       = msgs.errServerPrefix <> " (HTTP " <> Txt.pack (show status) <> ": " <> detail <> ")"
formatApiClientError msgs ClientDecodeError{} =
    msgs.errDecodeMessage
formatApiClientError msgs ClientAuthMismatch{} =
    msgs.errSessionSwitchedOtherTab

-- | ログイン API (@POST /api/auth/login@) のエラーをログイン画面向けの文言へ整形する。
-- HTTP 401 を「セッション切れ」ではなく「ユーザー名またはパスワード不一致」として案内する。
formatLoginApiError :: UiMessages -> ApiClientError -> Text
formatLoginApiError msgs (ClientApiError status apiErr)
    | status == 401 || apiErr.code == ErrUnauthorized = msgs.errInvalidCredentials
    | status == 429 || apiErr.code == ErrRateLimited  = msgs.errRateLimitedMessage
formatLoginApiError msgs (ClientHttpError 401 _) =
    msgs.errInvalidCredentials
formatLoginApiError msgs (ClientHttpError 429 _) =
    msgs.errRateLimitedMessage
formatLoginApiError msgs err =
    formatApiClientError msgs err

-- | 新規ユーザー登録 API (@POST /api/auth/register@) のエラーを登録画面向けの文言へ整形する。
-- HTTP 409 をユーザー名重複、HTTP 403 を登録不可・拒否として分かりやすく案内する。
formatRegisterApiError :: UiMessages -> ApiClientError -> Text
formatRegisterApiError msgs (ClientApiError status apiErr) =
    case apiErr.reason of
        Just ReasonUsernameAlreadyExists -> msgs.errUsernameAlreadyExists
        Just ReasonRegistrationClosed    -> msgs.errRegistrationDisabled
        Just r                           -> formatApiErrorReason msgs r
        Nothing
            | status == 409 || apiErr.code == ErrConflict  -> msgs.errUsernameAlreadyExists
            | status == 403 || apiErr.code == ErrForbidden -> msgs.errRegistrationDisabled
            | otherwise                                    -> formatApiClientError msgs (ClientApiError status apiErr)
formatRegisterApiError msgs (ClientHttpError 409 _) =
    msgs.errUsernameAlreadyExists
formatRegisterApiError msgs (ClientHttpError 403 _) =
    msgs.errRegistrationDisabled
formatRegisterApiError msgs err =
    formatApiClientError msgs err

-- | 'FileImportError' をユーザー向けの表示文言へ整形する。
formatFileImportError :: UiMessages -> FileImportError -> Text
formatFileImportError msgs err = case err of
    ImportFileErrorWithName fn inner
        | Txt.null (Txt.strip fn) -> formatFileImportError msgs inner
        | otherwise               -> Txt.strip fn <> ": " <> formatFileImportError msgs inner
    ImportFileTooLarge{} ->
        msgs.errPayloadTooLarge
    ImportInvalidUtf8{} ->
        msgs.errImportInvalidUtf8
    ImportValidationFailed vErr ->
        formatValidationError msgs vErr
    ImportReadFailed detail ->
        msgs.errImportFailedPrefix <> " (" <> detail <> ")"

-- | 外部投稿サイト向け形式変換の互換警告種別をロケールに応じたユーザー向けメッセージへ整形する (M67 Phase 3 / M70 Phase 3)。
formatExportSiteWarning :: UiMessages -> ExportSiteWarningKind -> Text
formatExportSiteWarning msgs = (localeFormatterFor msgs).fmtExportSiteWarning

-- | 'BackupParseError' をユーザー向けの表示文言へ整形する。
formatBackupParseError :: BackupZipUiMessages -> BackupParseError -> Text
formatBackupParseError bUi err = case err of
    BackupFileTooLarge{} ->
        bUi.errBackupFileTooLarge
    BackupMalformedJson{} ->
        bUi.errBackupMalformedJson
    BackupMissingVersion ->
        bUi.errBackupMissingVersion
    BackupUnsupportedVersion ver ->
        bUi.errBackupUnsupportedVersionPrefix <> Txt.pack (show ver) <> bUi.errBackupUnsupportedVersionSuffix
    BackupMissingDocuments ->
        bUi.errBackupMissingDocuments
    BackupEmptyDocuments ->
        bUi.errBackupEmptyDocuments
    BackupTooManyDocuments _actual limit ->
        bUi.errBackupTooManyDocumentsPrefix <> Txt.pack (show limit) <> bUi.errBackupTooManyDocumentsSuffix
    BackupZipEncrypted ->
        bUi.errZipEncrypted
    BackupZipUnsupportedMethod{} ->
        bUi.errZipUnsupportedMethod
    BackupZipBomb{} ->
        bUi.errZipBomb
    BackupZipPathTraversal{} ->
        bUi.errZipPathTraversal
    BackupZipMalformed{} ->
        bUi.errZipMalformed
    BackupZipEmpty ->
        bUi.errZipEmpty
    BackupZipTooManyEntries _actual limit ->
        bUi.errZipTooManyEntriesPrefix <> Txt.pack (show limit) <> bUi.errZipTooManyEntriesSuffix

-- | 個別バックアップエントリの検証失敗診断を 1 行の表示文言へ整形する。
formatBackupEntryIssue :: UiMessages -> BackupEntryIssue -> Text
formatBackupEntryIssue msgs issue =
    let bUi :: BackupZipUiMessages
        bUi = msgs.backupZipUi

        fmt :: LocaleFormatter
        fmt = localeFormatterFor msgs

        titleHint :: Text
        titleHint = case issue.rawTitle of
            Just raw | not (Txt.null (Txt.strip raw)) ->
                fmt.fmtBackupIssueTitlePrefix <> fmt.fmtQuoted (Txt.take 32 (Txt.strip raw))
            _ -> ""

        detail :: Text
        detail = case issue.reason of
            BackupEntryNotObject ->
                bUi.errEntryNotObject
            BackupEntryMissingField fieldName ->
                bUi.errEntryMissingFieldPrefix <> fieldName
            BackupEntryInvalidField fieldName _ ->
                bUi.errEntryInvalidFieldPrefix <> fieldName
            BackupEntryValidationFailed vErr ->
                formatValidationError msgs vErr
            BackupEntryZipIssue code _ -> case code of
                "unsupported_file_type" -> bUi.errZipEntryUnsupportedType
                "entry_too_large"       -> bUi.errZipEntryTooLarge
                "invalid_utf8"          -> bUi.errZipEntryInvalidUtf8
                "unsupported_method"    -> bUi.errZipEntryUnsupportedMethod
                _                       -> bUi.errZipEntryCorrupt
    in  "#" <> Txt.pack (show issue.entryIndex) <> titleHint <> ": " <> detail

-- =============================================================================
-- M70 Phase 3: 多言語向け複数形・語順対応フォーマッタ
-- =============================================================================

-- | 英語向けの単数形／複数形カウント文字列を生成する (例: @1 document@, @3 documents@)。
formatCountEn :: Int -> Text -> Text -> Text
formatCountEn n singular plural =
    Txt.pack (show n) <> " " <> if n == 1 then singular else plural

-- | ロケールに応じた補足括弧を付与する（日本語: @（…）@ / 英語: @ (...)@）。
formatParen :: UiMessages -> Text -> Text
formatParen msgs = (localeFormatterFor msgs).fmtParen

-- | ロケールに応じた引用符で囲む（日本語: @「…」@ / 英語: @"..."@）。
formatQuoted :: UiMessages -> Text -> Text
formatQuoted msgs = (localeFormatterFor msgs).fmtQuoted

-- | 文書一覧フィルタボタンの適用中件数付き aria-label を整形する。
formatFilterActiveAria :: UiMessages -> Text -> Int -> Text
formatFilterActiveAria msgs = (localeFormatterFor msgs).fmtFilterActiveAria

-- | マクロ管理モーダルの拡張実行ステップ表示ラベルを整形する。
formatMacroExtStepLabel :: UiMessages -> Text -> Text -> Maybe Int -> Text
formatMacroExtStepLabel msgs = (localeFormatterFor msgs).fmtMacroExtStepLabel

-- | 文書一覧ヘッダの文書件数表示を整形する。
formatDocumentsCount :: UiMessages -> Int -> Text
formatDocumentsCount msgs = (localeFormatterFor msgs).fmtDocumentsCount

-- | 複数選択バーの選択中件数を整形する。
formatBulkSelectedCount :: UiMessages -> Int -> Text
formatBulkSelectedCount msgs = (localeFormatterFor msgs).fmtBulkSelectedCount

-- | 検索スニペットの一致件数バッジを整形する。
formatSearchHitCount :: UiMessages -> Int -> Text
formatSearchHitCount msgs = (localeFormatterFor msgs).fmtSearchHitCount

-- | クイックスイッチャー／コマンドパレットの候補件数を整形する。
formatPaletteMatchesCount :: UiMessages -> Int -> Text
formatPaletteMatchesCount msgs = (localeFormatterFor msgs).fmtPaletteMatchesCount

-- | マクロ録画インジケータおよびスロットのステップ数表示を整形する。
formatRecStepsCount :: UiMessages -> Int -> Text
formatRecStepsCount msgs = (localeFormatterFor msgs).fmtRecStepsCount

-- | マクロ録画停止時の完了トースト文言を整形する。
formatMacroRecordStoppedNotice :: UiMessages -> Int -> Bool -> Text
formatMacroRecordStoppedNotice msgs = (localeFormatterFor msgs).fmtMacroRecordStoppedNotice

-- | マクロ再生完了時の通知文言を停止理由と回数に応じて整形する。
formatMacroReplayNotice :: UiMessages -> Text -> Int -> Text -> Text
formatMacroReplayNotice msgs = (localeFormatterFor msgs).fmtMacroReplayNotice

-- | 一括操作の部分失敗件数サフィックスを整形する。
formatBulkFailNotice :: UiMessages -> Int -> Text
formatBulkFailNotice msgs = (localeFormatterFor msgs).fmtBulkFailNotice

-- | 校正 Quick Fix 一括適用時の通知を整形する。
formatLintFixAllNotice :: UiMessages -> Int -> Text
formatLintFixAllNotice msgs = (localeFormatterFor msgs).fmtLintFixAllNotice

-- | 3-way マージの無競合折りたたみ行数を整形する。
formatMergeCleanFolded :: UiMessages -> Int -> Text
formatMergeCleanFolded msgs = (localeFormatterFor msgs).fmtMergeCleanFolded

-- | 行ジャンププロンプトの行数範囲案内を整形する。
formatGoToLinePrompt :: UiMessages -> Int -> Int -> Text
formatGoToLinePrompt msgs = (localeFormatterFor msgs).fmtGoToLinePrompt

-- | 行ジャンプ確定ラベルを整形する（上限超過クランプ時は末尾行注記付き）。
formatGoToLineConfirm :: UiMessages -> Int -> Maybe Int -> Text
formatGoToLineConfirm msgs = (localeFormatterFor msgs).fmtGoToLineConfirm

-- | バックアップ復元プレビューの省略エラー件数を整形する。
formatRestoreIssuesMore :: UiMessages -> Int -> Text
formatRestoreIssuesMore msgs = (localeFormatterFor msgs).fmtRestoreIssuesMore

-- | 推定読了時間を整形する。
formatReadingTime :: UiMessages -> Int -> Text
formatReadingTime msgs = (localeFormatterFor msgs).fmtReadingTime

-- | 400 字詰め原稿用紙換算の表示文字列を整形する。
formatManuscriptPages :: UiMessages -> Text -> Int -> Text
formatManuscriptPages msgs = (localeFormatterFor msgs).fmtManuscriptPages

-- | バイト数を人間が読みやすい単位 (B / KiB / MiB / GiB) へ整形する。
formatStorageBytes :: Int64 -> Text
formatStorageBytes rawBytes
    | clamped < 1024               = Txt.pack (show clamped) <> " B"
    | clamped < 1024 * 1024        = formatScaledTenths clamped 1024 <> " KiB"
    | clamped < 1024 * 1024 * 1024 = formatScaledTenths clamped (1024 * 1024) <> " MiB"
    | otherwise                    = formatScaledHundredths clamped (1024 * 1024 * 1024) <> " GiB"
  where
    clamped :: Int64
    clamped = max 0 rawBytes

    formatScaledTenths :: Int64 -> Int64 -> Text
    formatScaledTenths n unit =
        let tenths :: Integer
            tenths = (toInteger n * 10 + toInteger unit `div` 2) `div` toInteger unit
            whole :: Integer
            frac :: Integer
            (whole, frac) = tenths `divMod` 10
        in  Txt.pack (show whole) <> "." <> Txt.pack (show frac)

    formatScaledHundredths :: Int64 -> Int64 -> Text
    formatScaledHundredths n unit =
        let hundredths :: Integer
            hundredths = (toInteger n * 100 + toInteger unit `div` 2) `div` toInteger unit
            whole :: Integer
            frac :: Integer
            (whole, frac) = hundredths `divMod` 100
            fracTxt :: Text
            fracTxt = if frac < 10 then "0" <> Txt.pack (show frac) else Txt.pack (show frac)
        in  Txt.pack (show whole) <> "." <> fracTxt

-- | 文書数クォータの使用状況 (稼働中＋ゴミ箱 / 上限) を整形する。
formatStorageDocsRatio :: UiMessages -> Int -> Int -> Int -> Text
formatStorageDocsRatio msgs = (localeFormatterFor msgs).fmtStorageDocsRatio

-- | サーバ保存容量の内訳 (稼働中 / ゴミ箱 / 同期設定) を整形する。
formatStorageBytesBreakdown :: UiMessages -> Int64 -> Int64 -> Int64 -> Text
formatStorageBytesBreakdown msgs = (localeFormatterFor msgs).fmtStorageBytesBreakdown

-- | 1 文書あたりの最大リビジョン履歴件数上限を整形する。
formatStorageRevisionLimit :: UiMessages -> Int -> Text
formatStorageRevisionLimit msgs = (localeFormatterFor msgs).fmtStorageRevisionLimit

-- | 文書別ストレージ使用量ランキングの表示件数・総件数・合計容量の要約を整形する (M92)。
formatDocStorageSummary :: UiMessages -> Int -> Int -> Int64 -> Text
formatDocStorageSummary msgs = (localeFormatterFor msgs).fmtDocStorageSummary

-- | 文書別ストレージ使用量の 1 文書あたり現在本文・過去リビジョン等・リビジョン数内訳を整形する (M92)。
formatDocStorageItemBreakdown :: UiMessages -> Int64 -> Int64 -> Int -> Text
formatDocStorageItemBreakdown msgs = (localeFormatterFor msgs).fmtDocStorageItemBreakdown

-- | IndexedDB ローカルキャッシュ件数・容量と保護対象件数の要約を整形する。
formatLocalCacheSummary :: UiMessages -> Int -> Int64 -> Int -> Int -> Int -> Text
formatLocalCacheSummary msgs = (localeFormatterFor msgs).fmtLocalCacheSummary

-- | ブラウザ @StorageManager.estimate()@ によるオリジン全体使用量・上限を整形する。
formatBrowserStorageEstimate :: UiMessages -> Int64 -> Int64 -> Text
formatBrowserStorageEstimate msgs = (localeFormatterFor msgs).fmtBrowserStorageEstimate

-- | ゴミ箱自動期限削除設定保存時の完了通知を整形する。
formatTrashRetentionSavedNotice :: UiMessages -> Maybe Int -> Text
formatTrashRetentionSavedNotice msgs = (localeFormatterFor msgs).fmtTrashRetentionSavedNotice

-- | プリセット以外のカスタム保持日数が設定されている場合のラベルを整形する。
formatTrashRetentionCustomLabel :: UiMessages -> Int -> Text
formatTrashRetentionCustomLabel msgs = (localeFormatterFor msgs).fmtTrashRetentionCustomLabel

-- | ゴミ箱文書一覧行に表示する自動削除までの残り日数バッジ文言を整形する。
formatTrashRemainingBadge :: UiMessages -> Int -> Text
formatTrashRemainingBadge msgs = (localeFormatterFor msgs).fmtTrashRemainingBadge

-- | 「現在の端末以外をすべてサインアウト」完了時の通知文言を整形する。
formatOtherSessionsRevokedNotice :: UiMessages -> Int -> Text
formatOtherSessionsRevokedNotice msgs = (localeFormatterFor msgs).fmtOtherSessionsRevokedNotice

-- | 過去リビジョン削除の「rN より前を削除」ラベルを整形する (M93)。
formatPruneBeforeRevLabel :: UiMessages -> Int -> Text
formatPruneBeforeRevLabel msgs = (localeFormatterFor msgs).fmtPruneBeforeRevLabel

-- | 過去リビジョン削除の dry-run 見積もり要約を整形する (M93)。
formatPrunePreviewSummary :: UiMessages -> Int -> Int -> Int -> Int -> Int64 -> Int64 -> Text
formatPrunePreviewSummary msgs = (localeFormatterFor msgs).fmtPrunePreviewSummary

-- | 削除対象に名前付きスナップショットが含まれる場合の警告文言を整形する (M93)。
formatPruneNamedSnapshotWarning :: UiMessages -> Int -> Text
formatPruneNamedSnapshotWarning msgs = (localeFormatterFor msgs).fmtPruneNamedSnapshotWarning

-- | 過去リビジョン削除完了時のトースト通知文言を整形する (M93)。
formatPruneCompletedNotice :: UiMessages -> Int -> Int64 -> Text
formatPruneCompletedNotice msgs = (localeFormatterFor msgs).fmtPruneCompletedNotice
