{-# LANGUAGE DuplicateRecordFields #-}

-- | クライアント UI の多言語メッセージカタログ・ロケール別フォーマッタ・事前エンコードラベルの公開ファサード。
-- 実装はドメイン別カタログ (`I18n.Editor` / `I18n.Documents` / `I18n.Revisions` / `I18n.Backup` / `I18n.Settings`)、
-- コア型 (`I18n.Core`)、ロケール別定義 (`I18n.Ja` / `I18n.En`)、フォーマッタ (`I18n.Formatter`)、
-- 事前エンコードラベル (`I18n.StaticLabels`) の非循環 DAG に分割している。
module TamaTsuzura.Client.I18n
    ( -- re-export
      ResolvedLocale(..)
    , localeCode
    , parseBrowserLocale
    , UiMessages(..)
    , ShortcutUiMessages(..)
    , VersionUiMessages(..)
    , MacroUiMessages(..)
    , WritingStatsUiMessages(..)
    , EditorToolsUiMessages(..)
    , PaletteUiMessages(..)
    , OrganizeUiMessages(..)
    , BackupZipUiMessages(..)
    , DiffUiMessages(..)
    , PrefsSyncUiMessages(..)
    , TemplateUiMessages(..)
    , AccountStorageUiMessages(..)
    , ShareUiMessages(..)
    , jaMessages
    , LocaleFormatter(..)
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
    , StaticUiLabels(..)
    , jaStaticLabels
    , enStaticLabels
    , resolveStaticLabels
    , staticLabelsFor
    ) where

import           TamaTsuzura.Client.I18n.Backup       (BackupZipUiMessages(..))
import           TamaTsuzura.Client.I18n.Core         (UiMessages(..))
import           TamaTsuzura.Client.I18n.Documents
    ( OrganizeUiMessages(..)
    , PaletteUiMessages(..)
    , ShareUiMessages(..)
    , TemplateUiMessages(..)
    )
import           TamaTsuzura.Client.I18n.Editor
    ( EditorToolsUiMessages(..)
    , MacroUiMessages(..)
    , ShortcutUiMessages(..)
    , WritingStatsUiMessages(..)
    )
import           TamaTsuzura.Client.I18n.Formatter
    ( LocaleFormatter(..)
    , enLocaleFormatter
    , formatApiClientError
    , formatApiErrorReason
    , formatBackupEntryIssue
    , formatBackupParseError
    , formatBrowserStorageEstimate
    , formatBulkFailNotice
    , formatBulkSelectedCount
    , formatCountEn
    , formatDocStorageItemBreakdown
    , formatDocStorageSummary
    , formatDocumentFormat
    , formatDocumentsCount
    , formatExportSiteWarning
    , formatExtensionCategory
    , formatExtensionError
    , formatExtensionSummary
    , formatFileImportError
    , formatFilterActiveAria
    , formatGoToLineConfirm
    , formatGoToLinePrompt
    , formatLintFixAllNotice
    , formatListItems
    , formatLocalCacheSummary
    , formatLoginApiError
    , formatMacroExtStepLabel
    , formatMacroRecordStoppedNotice
    , formatMacroReplayNotice
    , formatMacroStep
    , formatManuscriptPages
    , formatMergeCleanFolded
    , formatOtherSessionsRevokedNotice
    , formatPaletteMatchesCount
    , formatParen
    , formatPruneBeforeRevLabel
    , formatPruneCompletedNotice
    , formatPruneNamedSnapshotWarning
    , formatPrunePreviewSummary
    , formatQuoted
    , formatReadingTime
    , formatRecStepsCount
    , formatRegisterApiError
    , formatRestoreIssuesMore
    , formatSearchHitCount
    , formatStorageBytes
    , formatStorageBytesBreakdown
    , formatStorageDocsRatio
    , formatStorageRevisionLimit
    , formatTrashRemainingBadge
    , formatTrashRetentionCustomLabel
    , formatTrashRetentionSavedNotice
    , formatValidationError
    , jaLocaleFormatter
    , localeFormatterFor
    , localizeText
    , resolveLocaleFormatter
    )
import           TamaTsuzura.Client.I18n.Ja           (jaMessages)
import           TamaTsuzura.Client.I18n.Revisions    (DiffUiMessages(..))
import           TamaTsuzura.Client.I18n.Settings
    ( AccountStorageUiMessages(..)
    , PrefsSyncUiMessages(..)
    , VersionUiMessages(..)
    )
import           TamaTsuzura.Client.I18n.StaticLabels
    ( StaticUiLabels(..)
    , enStaticLabels
    , jaStaticLabels
    , resolveStaticLabels
    , staticLabelsFor
    )
import           TamaTsuzura.Common.Display
    ( ResolvedLocale(..)
    , localeCode
    , parseBrowserLocale
    )
