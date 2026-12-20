{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.App
    ( -- * ランタイム環境・認証・状態・アクション型
      ClientEnv(..)
    , NoticeTimerClient(..)
    , noopNoticeTimerClient
    , browserNoticeTimerClient
    , SystemDiagnosticsClient(..)
    , noopSystemDiagnosticsClient
    , browserSystemDiagnosticsClient
    , defaultNoticeAutoDismissMs
    , defaultClientEnv
    , defaultClientEnvWithBase
    , NoticePersistence(..)
    , StatusNotice(..)
    , ServerVersionLoadState(..)
    , VersionComparison(..)
    , VersionInfoModalState(..)
    , emptyVersionInfoModalState
    , compareClientAndServerVersion
    , ConnectionStatus(..)
    , AuthFormMode(..)
    , AuthFormState(..)
    , emptyAuthFormState
    , AccountSettingsState(..)
    , emptyAccountSettingsState
    , isAccountSettingsBusy
    , SettingsTab(..)
    , InspectorTab(..)
    , computeQuotaPercent
    , computeTrashRemainingDays
    , AuthState(..)
    , currentAuthSession
    , currentUserProfile
    , currentUserId
    , MobilePane(..)
    , EditorViewMode(..)
    , PendingNavigation(..)
    , FilterState(..)
    , defaultFilterState
    , selectedFirstTag
    , filterStateToTagFilter
    , filterStateToOfflineFilter
    , selectedFolderPath
    , filterStateToFolderFilter
    , filterStateToSavedSearch
    , applySavedSearchToFilterState
    , doesFilterMatchSavedSearch
    , PendingSearchJump(..)
    , EditorDraft(..)
    , emptyEditorDraft
    , draftFromDocument
    , editorDraftFromStored
    , toStoredDraft
    , DraftReconcileResult(..)
    , reconcileDocumentWithDraft
    , buildRecoveryRequestFromStoredDraft
    , SearchPanelState(..)
    , emptySearchPanelState
    , RevisionDetailTab(..)
    , RevisionHistoryState(..)
    , emptyRevisionHistoryState
    , resetRevisionHistory
    , MetadataField(..)
    , MetadataChoice(..)
    , MergeViewTab(..)
    , MergeCompareBaseline(..)
    , MergePreviewBaseline(..)
    , MergeSession(..)
    , defaultPreviewRenderLimit
    , defaultRevBodyDisplayLimit
    , defaultDiffLineLimit
    , applyPendingSavesToBulkDocs
    , initialMergeMetadataChoices
    , resolveMergeMetadata
    , ConflictMergeState(..)
    , ExtensionCatalogEntry(..)
    , ExtensionParamPromptState(..)
    , defaultEnabledExtensions
    , PendingShortcutConflict(..)
    , ShortcutEditorState(..)
    , ShortcutEditorOp(..)
    , emptyShortcutEditorState
    , MacroUiState(..)
    , emptyMacroUiState
    , BackupRestoreReport(..)
    , BackupZipModalState(..)
    , initialBackupZipModalState
    , resetBackupZipModalState
    , isBackupRestoreQuotaError
    , MultiImportState(..)
    , emptyMultiImportState
    , resetMultiImportState
    , DiffBeforeSaveContext(..)
    , DiffBeforeSaveState(..)
    , PrefsSyncStatus(..)
    , maxPrefsConflictRetries
    , initialDiffBeforeSaveState
    , closeDiffBeforeSaveState
    , buildDiffBeforeSaveState
    , validateRevisionMetaInputs
    , computeRevisionDraftDiff
    , buildForkDocumentRequest
    , diffBeforeSaveHasChanges
    , canUseSideBySideDiff
    , effectiveDiffDisplayMode
    , FolderSuggestionItem(..)
    , TagSuggestionItem(..)
    , BulkPanelMode(..)
    , BulkOrganizeAction(..)
    , BulkOrganizeState(..)
    , emptyBulkOrganizeState
    , TemplateAction(..)
    , TemplateModalState(..)
    , emptyTemplateModalState
    , resetTemplateModalState
    , BacklinksState(..)
    , emptyBacklinksState
    , resetBacklinksState
    , ShareExpiryPreset(..)
    , DocumentShareModalState(..)
    , emptyDocumentShareModalState
    , resetDocumentShareModalState
    , PublicShareViewState(..)
    , initialPublicShareViewState
    , notFoundPublicShareViewState
    , ShareAction(..)
    , PreviewCacheState(..)
    , emptyPreviewCacheState
    , resetPreviewCacheState
    , OutlineState(..)
    , emptyOutlineState
    , BridgeSyncState(..)
    , emptyBridgeSyncState
    , BulkExportState(..)
    , emptyBulkExportState
    , resetBulkExportState
    , BulkTrashState(..)
    , emptyBulkTrashState
    , resetBulkTrashState
    , DraftCenterState(..)
    , emptyDraftCenterState
    , resetDraftCenterState
    , WritingStatsState(..)
    , emptyWritingStatsState
    , resetWritingStatsState
    , setWritingGoals
    , PrefsSyncState(..)
    , emptyPrefsSyncState
    , resetPrefsSyncState
    , RoutingState(..)
    , initialRoutingState
    , resetRoutingTransientState
    , SwrStatus(..)
    , WorkspaceLoadState(..)
    , initialWorkspaceLoadState
    , resetWorkspaceLoadForSession
    , SavedSearchState(..)
    , emptySavedSearchState
    , setSavedSearches
    , QuickPaletteState(..)
    , emptyQuickPaletteState
    , resetQuickPaletteState
    , setRecentDocIds
    , ExtensionRuntimeState(..)
    , initialExtensionRuntimeState
    , resetExtensionRuntimeState
    , setEnabledExtensions
    , setExtensionParams
    , setPinnedQuickCommands
    , setSaveHookCommands
    , formatLocalTimestamp
    , ExportModalCache(..)
    , BackupPlanSourceKey(..)
    , BackupPlanCache(..)
    , MergePreviewCache(..)
    , PaletteCandidatesCache(..)
    , PublicShareRenderCache(..)
    , DiffRenderSlot(..)
    , DiffRenderKey(..)
    , DiffRenderedContent(..)
    , DiffRenderCache(..)
    , DocTimestampsCache(..)
    , emptyDocTimestampsCache
    , ViewCacheState(..)
    , emptyViewCacheState
    , resetViewCacheState
    , ClientState(..)
    , ClientAction(..)
    , SwrBootPayload(..)
    , VersionInfoAction(..)
    , ExportModalAction(..)
    , AccountSettingsAction(..)
    , MacroAction(..)
    , BackupZipAction(..)
    , RevisionDiffAction(..)
    , DraftCenterMergeAction(..)
      -- * 純粋な変換・検証・判定関数
    , parseDisplayNameInput
    , validateLoginForm
    , validateRegisterForm
    , parseFolderInput
    , parseTagsInput
    , formatTagsInput
    , buildFolderSuggestionItems
    , applyFolderSuggestion
    , buildTagSuggestionItems
    , applyTagSuggestion
    , validateEditorDraft
    , mergeDraftAfterSave
    , isDraftDirty
    , isCurrentDocumentDirty
    , shouldGuardUnload
    , computeBrowserTitle
    , isNarrowCompactActive
    , isExtQuickBarExpanded
    , effectiveQuickBarCommands
    , isListFiltersExpanded
    , activeDetailFilterCount
    , isMobileBottomToolbarActive
    , shouldRenderListPane
    , isSwrAuthUnconfirmed
    , isSwrPending
    , shouldAutoFocusModalInput
    , resolveStateLocale
    , resolveStateMessages
    , isEditorEditableForMacro
    , isSettingsTabOpen
    , isInspectorTabOpen
    , isSettingsModalBusy
    , availableSettingsTabs
    , shouldAutoFocusEditorOnOpen
    , lookupClampedCursorPosition
    , currentDocWritingGoal
    , syncWritingStatsCache
    , buildListQueryFromFilter
    , hasActiveFilters
    , buildEditorSyncPayload
    , buildEditorSyncPayloadForOpen
    , buildShortcutSyncPayload
    , canCustomizeShortcuts
    , buildQuickDocCandidates
    , buildQuickHeadingCandidates
    , buildDocLinkCandidatesForState
    , resolveWikiLinkTitleInState
    , computeOfflineBacklinksForState
    , collectDraftCenterStoredDrafts
    , countDraftCenterItems
    , buildMergedPreviewText
    , buildMergePreviewDiff
    , buildMergeSaveAsNewRequest
    , buildPaletteCommands
    , paletteCommandKeyToAction
    , isPaletteCandidateInvariantAction
    , mayAffectDocTimestamps
    , syncPaletteCandidatesCache
    , resolvePaletteDocCandidates
    , resolvePaletteCommandCandidates
    , resolvePaletteHeadingCandidates
    , sameSelectedDocumentLightweight
    , diffContextCode
    , mkRevDetailDiffKey
    , mkRevCompareDiffKey
    , mkRevDraftDiffKey
    , mkSaveDiffKey
    , mkMergePreviewDiffKey
    , computeUnifiedDiffRendered
    , computeParsedDiffRendered
    , syncExportModalCache
    , resolveExportModalResult
    , syncBackupPlanCache
    , resolveBackupPlanStats
    , syncMergePreviewCache
    , resolveMergePreviewDiff
    , syncPublicShareCache
    , resolvePublicShareRender
    , syncDiffRenderCache
    , resolveDiffRenderedContent
    , syncDocTimestampsCache
    , resolveDocRowTimestamp
    , requiresPendingBodyFlush
    , mayAffectPreview
    , mayAffectWritingStats
    , shouldCloseOverflowMenus
    , mayChangeSelectedDocument
    , mayAffectDocLinkCandidates
      -- * 純粋な状態初期化・遷移関数
    , initialClientState
    , resetWorkspaceForUnauthenticated
    , resetWorkspaceForOfflineCached
    , applyAuthSessionChecked
    , applyAuthSubmitted
    , applySessionExpired
    , ExtensionApplyResult(..)
    , applyExtensionCommand
    , applyExtensionCommandFull
    , runSaveHooksBeforeSave
    , applyDiagnosticQuickFixToBody
    , applyAllDiagnosticQuickFixesToBody
    , runExtensionCommandForMacroReplay
    , formatMacroReplayFinishNotice
    , applyHealthResult
    , applyDocumentsResult
    , applyMoreDocumentsResult
    , applyTagsResult
    , applyFoldersResult
    , applyDraftsLoaded
    , applyDraftStorageEvent
    , applyOfflineStoreLoaded
    , applyNetworkStatusChanged
    , applyDocumentLoaded
    , applyDocumentCreated
    , applyDocumentSaved
    , applyDocumentPinned
    , applyDocumentSoftDeleted
    , applyDocumentRestored
    , applyDocumentPermanentlyDeleted
    , applyRevisionListLoaded
    , applyRevisionDetailLoaded
    , applyRevisionMetaSaved
    , applyRevisionCompareLoaded
    , applyRevisionRestored
    , applyEditorEvent
    , dismissError
    , dismissNotice
    , setStatusNotice
    , setAutoDismissNotice
    , setStickyNotice
    , setAutoDismissNoticeIfEmpty
    , expireNoticeIfMatches
    , setNoticePaused
    , statusNoticeMessage
    , nextEditorViewModeForToggle
    , resolveDocumentViewMode
    , mergeLoadedDocViewModes
      -- * Miso MVU 更新ロジック
    , updateClient
    , mkClientComponent
    ) where

import           Control.Monad                          (unless, when)
import           Control.Monad.State.Class              (get)
import           Data.Foldable                          (for_)
import qualified Data.Map.Strict                        as Map
import           Data.Maybe                             (isJust, isNothing)
import           Data.Set                               (Set)
import qualified Data.Set                               as Set
import           Data.Text                              (Text)
import qualified Data.Text                              as Txt
import           Data.Time.Clock                        (UTCTime)
import           Miso                                   (App, Component(..), Effect, View, component, io, io_, modify)
import           TamaTsuzura.Client.Api
    ( ApiClientError(..)
    , fetchStorageUsage
    , fetchUserCursorPositions
    , fetchUserPreferences
    , isAuthMismatchError
    , isUnauthorizedError
    , listDocuments
    , listFoldersWithStatus
    , listTagsWithStatus
    , listTemplates
    )
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorage(..)
    , StoredDraft(..)
    , draftStorageEventsSub
    )
import           TamaTsuzura.Client.EditorBridge
    ( DocLinkCandidate
    , EditorCommand(..)
    , EditorEvent(..)
    , editorEventsSub
    )
import qualified TamaTsuzura.Client.Ffi                 as Ffi
import           TamaTsuzura.Client.FileTransfer
    ( fileDropSub
    )
import           TamaTsuzura.Client.I18n
    ( ResolvedLocale
    , UiMessages(..)
    )
import           TamaTsuzura.Client.OfflineSync
    ( DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , OfflineStore(..)
    , coarsePointerSub
    , idleAutoSaveIntervalMs
    , networkStatusSub
    , tabHiddenSub
    , tabSyncEventsSub
    , tabVisibleSub
    , viewportCompactSub
    , viewportNarrowSub
    )
import           TamaTsuzura.Client.Routing
    ( BrowserRouter(..)
    , popStateSub
    )
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , BootstrapSection(..)
    , DocumentListQuery(..)
    , DocumentStatusFilter(..)
    , WorkspaceBootstrapResponse(..)
    , defaultDocumentListQuery
    )
import           TamaTsuzura.Common.Auth
    ( UserId
    )
import           TamaTsuzura.Common.Document
    ( DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentSummary(..)
    , isSummaryTrashed
    , isTrashed
    )
import           TamaTsuzura.Common.Text                (ToText(..))

import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , SwrBootPayload(..)
    , VersionInfoAction(..)
    , ExportModalAction(..)
    , AccountSettingsAction(..)
    , MacroAction(..)
    , BackupZipAction(..)
    , RevisionDiffAction(..)
    , DraftCenterMergeAction(..)
    , buildPaletteCommands
    , paletteCommandKeyToAction
    , isPaletteCandidateInvariantAction
    , mayAffectDocTimestamps
    , syncPaletteCandidatesCache
    , resolvePaletteDocCandidates
    , resolvePaletteCommandCandidates
    , resolvePaletteHeadingCandidates
    , requiresPendingBodyFlush
    , mayAffectPreview
    , mayAffectWritingStats
    , shouldCloseOverflowMenus
    , mayChangeSelectedDocument
    , mayAffectDocLinkCandidates
    )
import           TamaTsuzura.Client.Logic
    ( applyAuthSessionChecked
    , applyAuthSubmitted
    , applySessionExpired
    , ExtensionApplyResult(..)
    , applyExtensionCommand
    , applyExtensionCommandFull
    , runSaveHooksBeforeSave
    , applyDiagnosticQuickFixToBody
    , applyAllDiagnosticQuickFixesToBody
    , runExtensionCommandForMacroReplay
    , formatMacroReplayFinishNotice
    , applyHealthResult
    , applyDocumentsResult
    , applyMoreDocumentsResult
    , applyTagsResult
    , applyFoldersResult
    , applyDraftsLoaded
    , applyDraftStorageEvent
    , applyOfflineStoreLoaded
    , applyNetworkStatusChanged
    , applyDocumentLoaded
    , applyDocumentCreated
    , applyDocumentSaved
    , applyDocumentPinned
    , applyDocumentSoftDeleted
    , applyDocumentRestored
    , applyDocumentPermanentlyDeleted
    , applyRevisionListLoaded
    , applyRevisionDetailLoaded
    , applyRevisionMetaSaved
    , applyRevisionCompareLoaded
    , applyRevisionRestored
    , applyEditorEvent
    )
import           TamaTsuzura.Client.State
    ( defaultNoticeAutoDismissMs
    , NoticePersistence(..)
    , StatusNotice(..)
    , NoticeTimerClient(..)
    , noopNoticeTimerClient
    , browserNoticeTimerClient
    , SystemDiagnosticsClient(..)
    , noopSystemDiagnosticsClient
    , browserSystemDiagnosticsClient
    , ClientEnv(..)
    , defaultClientEnv
    , defaultClientEnvWithBase
    , ConnectionStatus(..)
    , AuthFormMode(..)
    , AuthFormState(..)
    , emptyAuthFormState
    , AccountSettingsState(..)
    , emptyAccountSettingsState
    , isAccountSettingsBusy
    , SettingsTab(..)
    , InspectorTab(..)
    , computeQuotaPercent
    , computeTrashRemainingDays
    , ServerVersionLoadState(..)
    , VersionComparison(..)
    , VersionInfoModalState(..)
    , emptyVersionInfoModalState
    , compareClientAndServerVersion
    , AuthState(..)
    , currentAuthSession
    , currentUserProfile
    , currentUserId
    , MobilePane(..)
    , EditorViewMode(..)
    , PendingNavigation(..)
    , FilterState(..)
    , defaultFilterState
    , selectedFirstTag
    , filterStateToTagFilter
    , filterStateToOfflineFilter
    , selectedFolderPath
    , filterStateToFolderFilter
    , filterStateToSavedSearch
    , applySavedSearchToFilterState
    , doesFilterMatchSavedSearch
    , PendingSearchJump(..)
    , EditorDraft(..)
    , emptyEditorDraft
    , DraftReconcileResult(..)
    , SearchPanelState(..)
    , emptySearchPanelState
    , RevisionDetailTab(..)
    , RevisionHistoryState(..)
    , emptyRevisionHistoryState
    , resetRevisionHistory
    , PrefsSyncStatus(..)
    , maxPrefsConflictRetries
    , DiffBeforeSaveContext(..)
    , DiffBeforeSaveState(..)
    , initialDiffBeforeSaveState
    , closeDiffBeforeSaveState
    , MetadataField(..)
    , MetadataChoice(..)
    , MergeViewTab(..)
    , MergeCompareBaseline(..)
    , MergePreviewBaseline(..)
    , MergeSession(..)
    , defaultPreviewRenderLimit
    , defaultRevBodyDisplayLimit
    , defaultDiffLineLimit
    , initialMergeMetadataChoices
    , resolveMergeMetadata
    , ConflictMergeState(..)
    , ExtensionCatalogEntry(..)
    , ExtensionParamPromptState(..)
    , defaultEnabledExtensions
    , PendingShortcutConflict(..)
    , ShortcutEditorOp(..)
    , ShortcutEditorState(..)
    , emptyShortcutEditorState
    , MacroUiState(..)
    , emptyMacroUiState
    , BackupRestoreReport(..)
    , BackupZipModalState(..)
    , initialBackupZipModalState
    , resetBackupZipModalState
    , isBackupRestoreQuotaError
    , MultiImportState(..)
    , emptyMultiImportState
    , resetMultiImportState
    , FolderSuggestionItem(..)
    , TagSuggestionItem(..)
    , BulkPanelMode(..)
    , BulkOrganizeAction(..)
    , BulkOrganizeState(..)
    , emptyBulkOrganizeState
    , TemplateAction(..)
    , TemplateModalState(..)
    , emptyTemplateModalState
    , resetTemplateModalState
    , BacklinksState(..)
    , emptyBacklinksState
    , resetBacklinksState
    , ShareExpiryPreset(..)
    , DocumentShareModalState(..)
    , emptyDocumentShareModalState
    , resetDocumentShareModalState
    , PublicShareViewState(..)
    , initialPublicShareViewState
    , notFoundPublicShareViewState
    , ShareAction(..)
    , PreviewCacheState(..)
    , emptyPreviewCacheState
    , resetPreviewCacheState
    , OutlineState(..)
    , emptyOutlineState
    , BridgeSyncState(..)
    , emptyBridgeSyncState
    , BulkExportState(..)
    , emptyBulkExportState
    , resetBulkExportState
    , BulkTrashState(..)
    , emptyBulkTrashState
    , resetBulkTrashState
    , DraftCenterState(..)
    , emptyDraftCenterState
    , resetDraftCenterState
    , WritingStatsState(..)
    , emptyWritingStatsState
    , resetWritingStatsState
    , setWritingGoals
    , PrefsSyncState(..)
    , emptyPrefsSyncState
    , resetPrefsSyncState
    , RoutingState(..)
    , initialRoutingState
    , resetRoutingTransientState
    , SwrStatus(..)
    , WorkspaceLoadState(..)
    , initialWorkspaceLoadState
    , resetWorkspaceLoadForSession
    , SavedSearchState(..)
    , emptySavedSearchState
    , setSavedSearches
    , QuickPaletteState(..)
    , emptyQuickPaletteState
    , resetQuickPaletteState
    , setRecentDocIds
    , ExtensionRuntimeState(..)
    , initialExtensionRuntimeState
    , resetExtensionRuntimeState
    , setEnabledExtensions
    , setExtensionParams
    , setPinnedQuickCommands
    , setSaveHookCommands
    , formatLocalTimestamp
    , ExportModalCache(..)
    , BackupPlanSourceKey(..)
    , BackupPlanCache(..)
    , MergePreviewCache(..)
    , PaletteCandidatesCache(..)
    , PublicShareRenderCache(..)
    , DiffRenderSlot(..)
    , DiffRenderKey(..)
    , DiffRenderedContent(..)
    , DiffRenderCache(..)
    , DocTimestampsCache(..)
    , emptyDocTimestampsCache
    , ViewCacheState(..)
    , emptyViewCacheState
    , resetViewCacheState
    , ClientState(..)
    , initialClientState
    , initialClientStateWithBase
    )
import           TamaTsuzura.Client.State.Helpers
    ( resetWorkspaceForUnauthenticated
    , draftFromDocument
    , editorDraftFromStored
    , toStoredDraft
    , reconcileDocumentWithDraft
    , buildRecoveryRequestFromStoredDraft
    , diffBeforeSaveHasChanges
    , buildDiffBeforeSaveState
    , validateRevisionMetaInputs
    , computeRevisionDraftDiff
    , buildForkDocumentRequest
    , resetWorkspaceForOfflineCached
    , parseDisplayNameInput
    , validateLoginForm
    , validateRegisterForm
    , parseFolderInput
    , parseTagsInput
    , formatTagsInput
    , buildFolderSuggestionItems
    , applyFolderSuggestion
    , buildTagSuggestionItems
    , applyTagSuggestion
    , validateEditorDraft
    , mergeDraftAfterSave
    , isDraftDirty
    , isCurrentDocumentDirty
    , shouldGuardUnload
    , computeBrowserTitle
    , applyPendingSavesToBulkDocs
    , isNarrowCompactActive
    , canUseSideBySideDiff
    , effectiveDiffDisplayMode
    , isExtQuickBarExpanded
    , effectiveQuickBarCommands
    , isListFiltersExpanded
    , activeDetailFilterCount
    , isMobileBottomToolbarActive
    , shouldRenderListPane
    , isSwrAuthUnconfirmed
    , isSwrPending
    , shouldAutoFocusModalInput
    , resolveStateLocale
    , resolveStateMessages
    , buildListQueryFromFilter
    , hasActiveFilters
    , shouldAutoFocusEditorOnOpen
    , lookupClampedCursorPosition
    , buildEditorSyncPayload
    , buildEditorSyncPayloadForOpen
    , buildShortcutSyncPayload
    , canCustomizeShortcuts
    , buildQuickDocCandidates
    , buildQuickHeadingCandidates
    , buildDocLinkCandidatesForState
    , resolveWikiLinkTitleInState
    , computeOfflineBacklinksForState
    , collectDraftCenterStoredDrafts
    , countDraftCenterItems
    , buildMergedPreviewText
    , buildMergePreviewDiff
    , buildMergeSaveAsNewRequest
    , dismissError
    , dismissNotice
    , setStatusNotice
    , setAutoDismissNotice
    , setStickyNotice
    , setAutoDismissNoticeIfEmpty
    , expireNoticeIfMatches
    , setNoticePaused
    , statusNoticeMessage
    , nextEditorViewModeForToggle
    , resolveDocumentViewMode
    , mergeLoadedDocViewModes
    , splitPreviewDebounceMs
    , writingStatsDebounceMs
    , currentDocWritingGoal
    , syncWritingStatsCache
    , syncPreviewCache
    , syncPreviewSearchStatus
    , canToggleZenMode
    , isEditorPaneVisible
    , isEditorEditableForMacro
    , isSettingsTabOpen
    , isInspectorTabOpen
    , isSettingsModalBusy
    , availableSettingsTabs
    , hasBlockingModalOpen
    , sameSelectedDocumentLightweight
    , diffContextCode
    , mkRevDetailDiffKey
    , mkRevCompareDiffKey
    , mkRevDraftDiffKey
    , mkSaveDiffKey
    , mkMergePreviewDiffKey
    , computeUnifiedDiffRendered
    , computeParsedDiffRendered
    , syncExportModalCache
    , resolveExportModalResult
    , syncBackupPlanCache
    , resolveBackupPlanStats
    , syncMergePreviewCache
    , resolveMergePreviewDiff
    , syncPublicShareCache
    , resolvePublicShareRender
    , syncDiffRenderCache
    , resolveDiffRenderedContent
    , syncDocTimestampsCache
    , resolveDocRowTimestamp
    )
import qualified TamaTsuzura.Client.Update.Auth         as UpdateAuth
import qualified TamaTsuzura.Client.Update.BackupExport as UpdateBackup
import qualified TamaTsuzura.Client.Update.Core         as UpdateCore
import qualified TamaTsuzura.Client.Update.Display      as UpdateDisplay
import qualified TamaTsuzura.Client.Update.Documents    as UpdateDocs
import qualified TamaTsuzura.Client.Update.Editor       as UpdateEditor
import qualified TamaTsuzura.Client.Update.Nav          as UpdateNav
import qualified TamaTsuzura.Client.Update.OfflineSync  as UpdateOffline
import qualified TamaTsuzura.Client.Update.PrefsSync    as UpdatePrefs
import qualified TamaTsuzura.Client.Update.Revisions    as UpdateRevisions
import qualified TamaTsuzura.Client.Update.Share        as UpdateShare
import qualified TamaTsuzura.Client.Update.Swr          as UpdateSwr
import qualified TamaTsuzura.Client.Update.Templates    as UpdateTemplates

-- | Miso の MVU 更新関数。純粋な状態更新・認証状態管理・API 呼び出し・CodeMirror 6 コマンド送出を調停し、
-- 遷移後の状態に応じてブラウザの @beforeunload@ 離脱確認ガード・ドラフト/カーソル回収文脈・
-- タブタイトル (@document.title@) を自動同期する。
updateClient :: ClientEnv -> ClientAction -> Effect () () ClientState ClientAction
updateClient rawEnv action = do
    st0 <- get
    let env :: ClientEnv
        env = rawEnv { messages = resolveStateMessages st0 }

        prevLocale :: ResolvedLocale
        prevLocale = resolveStateLocale st0

        prevGuard :: Bool
        prevGuard = st0.bridgeSync.lastBeforeUnloadGuard
    if st0.hasPendingEditorBody && requiresPendingBodyFlush action
        then io (PendingBodySynced action <$> env.consumePendingBody)
        else do
            updateClientCore env action
            when (shouldCloseOverflowMenus action) $
                modify (\ s -> s { headerMenuOpen = False, listBottomMenuOpen = False, toolbarMenuOpen = False, openDocRowMenuId = Nothing })
            stAfterDocCheck <- get
            let docChangedOrLeft :: Bool
                docChangedOrLeft =
                    fmap (.id) stAfterDocCheck.selectedDocument /= fmap (.id) st0.selectedDocument
                        || maybe False isTrashed stAfterDocCheck.selectedDocument
                        || (isEditorPaneVisible st0 && not (isEditorPaneVisible stAfterDocCheck))
                enteredPreview :: Bool
                enteredPreview =
                    st0.editorViewMode /= ModePreview && stAfterDocCheck.editorViewMode == ModePreview
                sameAuthSession :: Bool
                sameAuthSession = st0.authSessionSeq == stAfterDocCheck.authSessionSeq
            when (fmap (.id) stAfterDocCheck.selectedDocument /= fmap (.id) st0.selectedDocument
                    || maybe False isTrashed stAfterDocCheck.selectedDocument) $ do
                modify $ \ s ->
                    if s.shareModal.shareModalOpen
                        then s { shareModal = resetDocumentShareModalState s.shareModal }
                        else s
            when (fmap (.id) stAfterDocCheck.selectedDocument /= fmap (.id) st0.selectedDocument) $ do
                when (isNothing stAfterDocCheck.publicShareView && not (isSwrPending stAfterDocCheck)) $
                    for_ (currentUserId stAfterDocCheck) $ \ uid ->
                        for_ stAfterDocCheck.selectedDocument $ \ selDoc ->
                            unless (isTrashed selDoc) $
                                io_ (env.offlineStore.savePwaLastOpenedDoc (toText stAfterDocCheck.routing.appBasePath) uid selDoc.id)
                modify $ \ s ->
                    let nextGoalTxt :: Text
                        nextGoalTxt = maybe "" (Txt.pack . show) (currentDocWritingGoal s)
                    in  syncPreviewSearchStatus Nothing s
                            { previewCache = s.previewCache
                                { previewRenderLimit      = defaultPreviewRenderLimit
                                , previewDebounceSeq      = s.previewCache.previewDebounceSeq + 1
                                }
                            , writingStats = s.writingStats
                                { writingStatsDebounceSeq = s.writingStats.writingStatsDebounceSeq + 1
                                , statsPopoverOpen        = False
                                , goalInput               = nextGoalTxt
                                , goalInputError          = Nothing
                                }
                            , backlinksState          = resetBacklinksState s.backlinksState
                            }
                when (stAfterDocCheck.inspectorTab == Just InspectorOrganize) $
                    for_ stAfterDocCheck.selectedDocument (UpdateCore.requestDocumentBacklinks env)
            when ( ( not (isEditorPaneVisible stAfterDocCheck)
                        || hasBlockingModalOpen stAfterDocCheck
                        || stAfterDocCheck.quickPalette.commandPaletteOpen
                        || stAfterDocCheck.exportModalOpen
                        || stAfterDocCheck.headerMenuOpen
                        || stAfterDocCheck.listBottomMenuOpen
                        || stAfterDocCheck.toolbarMenuOpen
                        || isJust stAfterDocCheck.openDocRowMenuId
                   )
                   && stAfterDocCheck.writingStats.statsPopoverOpen
                 ) $
                modify (\ s -> s { writingStats = s.writingStats { statsPopoverOpen = False, goalInputError = Nothing } })
            when (sameAuthSession && (docChangedOrLeft || enteredPreview)) $ do
                when stAfterDocCheck.macroUiState.macroRecording $ do
                    modify (\ s -> s { macroUiState = s.macroUiState { macroRecording = False, macroStepCount = 0 } })
                    io_ (env.sendEditorCmd CmdMacroStopRecording)
                when (isJust stAfterDocCheck.macroUiState.macroActiveReplayId) $ do
                    modify (\ s -> s { macroUiState = s.macroUiState { macroActiveReplayId = Nothing } })
                    io_ (env.sendEditorCmd CmdMacroCancelReplay)
            let docMetaChanged :: Bool
                docMetaChanged =
                    not (sameSelectedDocumentLightweight stAfterDocCheck.selectedDocument st0.selectedDocument)

                hasActiveDoc :: Bool
                hasActiveDoc =
                    isJust st0.selectedDocument || isJust stAfterDocCheck.selectedDocument

                isDraftDiffRefreshAction :: ClientAction -> Bool
                isDraftDiffRefreshAction (RevisionDiffAct RefreshRevisionDraftDiff) = True
                isDraftDiffRefreshAction _                                          = False

                isNoOpAuthOrRefreshAction :: ClientAction -> Bool
                isNoOpAuthOrRefreshAction SubmitAuthForm = True
                isNoOpAuthOrRefreshAction RefreshAll     = True
                isNoOpAuthOrRefreshAction _              = False
            when (mayChangeSelectedDocument action && docMetaChanged) $
                modify (\ s -> s { selectedRefreshSeq = s.selectedRefreshSeq + 1 })
            when (hasActiveDoc && not (isNoOpAuthOrRefreshAction action)
                    && (mayAffectPreview action || isDraftDiffRefreshAction action || docMetaChanged)) $
                modify (\ s -> s { viewCache = s.viewCache { vcDraftBodySeq = s.viewCache.vcDraftBodySeq + 1 } })
            let isUserLocalOrPrefsLoadAction :: Bool
                isUserLocalOrPrefsLoadAction = case action of
                    UserExtensionPrefsLoaded{} -> True
                    RecentDocIdsLoaded{}       -> True
                    CachedTemplatesLoaded{}    -> True
                    _                          -> False
            when (sameAuthSession
                    && not isUserLocalOrPrefsLoadAction
                    && stAfterDocCheck.quickPalette.recentDocIds /= st0.quickPalette.recentDocIds
                    && stAfterDocCheck.quickPalette.localRecentLoaded) $
                UpdatePrefs.persistLocalRecentDocIds env
            stAfter <- get
            case action of
                EditorEventReceived EvtBodyChanged{}
                    | (stAfter.editorViewMode == ModeSplit || (isJust stAfter.inspectorTab && stAfter.draft.format == FormatMarkdown))
                        && isJust stAfter.selectedDocument -> do
                        let nextSeq :: Int
                            nextSeq = stAfter.previewCache.previewDebounceSeq + 1
                        modify (\ s -> s { previewCache = s.previewCache { previewDebounceSeq = nextSeq } })
                        io $ do
                            env.delayMs splitPreviewDebounceMs
                            pure (FlushSplitPreview nextSeq)
                _ ->
                    when (mayAffectPreview action) (modify (syncPreviewSearchStatus Nothing . syncPreviewCache))
            case action of
                EditorEventReceived EvtBodyChanged{}
                    | not stAfter.writingStats.statsPopoverOpen
                        && isJust (currentDocWritingGoal stAfter)
                        && isJust stAfter.selectedDocument -> do
                        let nextStatsSeq :: Int
                            nextStatsSeq = stAfter.writingStats.writingStatsDebounceSeq + 1
                        modify (\ s -> s { writingStats = s.writingStats { writingStatsDebounceSeq = nextStatsSeq } })
                        io $ do
                            env.delayMs writingStatsDebounceMs
                            pure (FlushWritingStats nextStatsSeq)
                _ ->
                    when (mayAffectWritingStats action) (modify syncWritingStatsCache)
            stAfterIdle <- get
            if isIdleAutoSaveResetAction action
                then do
                    let nextIdleSeq :: Int
                        nextIdleSeq = stAfterIdle.draftCenter.idleAutoSaveSeq + 1
                    modify (\ s -> s { draftCenter = s.draftCenter { idleAutoSaveSeq = nextIdleSeq } })
                    case (idleAutoSaveIntervalMs stAfterIdle.displaySettings.device.idleAutoSaveInterval, stAfterIdle.selectedDocument) of
                        (Just delayVal, Just doc)
                            | isJust (currentUserProfile stAfterIdle)
                                && not stAfterIdle.isLoggingOut
                                && not (isTrashed doc)
                                && isCurrentDocumentDirty stAfterIdle ->
                                io $ do
                                    env.delayMs delayVal
                                    pure (IdleAutoSaveTimerFired stAfterIdle.authSessionSeq nextIdleSeq doc.id)
                        _ -> pure ()
                else when (fmap (.id) stAfterIdle.selectedDocument /= fmap (.id) st0.selectedDocument
                            || (isCurrentDocumentDirty st0 && not (isCurrentDocumentDirty stAfterIdle))) $
                    modify (\ s -> s { draftCenter = s.draftCenter { idleAutoSaveSeq = s.draftCenter.idleAutoSaveSeq + 1 } })
    stFinal0 <- get
    when (stFinal0.zenModeActive && not (canToggleZenMode stFinal0)) $
        modify (\ s -> s { zenModeActive = False })
    stAfterAutoZen <- get
    when (not (shouldRenderListPane st0)
            && shouldRenderListPane stAfterAutoZen
            && not stAfterAutoZen.routing.initialRoutePending
            && isNothing stAfterAutoZen.openingDocumentId
            && stAfterAutoZen.workspaceLoad.isDocumentFirstBoot
            && (not stAfterAutoZen.workspaceLoad.listDataRequested || not stAfterAutoZen.workspaceLoad.tagsFoldersRequested)) $
        UpdateCore.ensureSidebarWorkspaceLoaded env
    when (isJust stFinal0.openDocRowMenuId) $ do
        let keepDocRowMenu :: Bool
            keepDocRowMenu = case stFinal0.openDocRowMenuId of
                Nothing     -> False
                Just openId ->
                    stFinal0.filterState.status /= StatusTrashed
                        && not (hasBlockingModalOpen stFinal0)
                        && not stFinal0.quickPalette.commandPaletteOpen
                        && not stFinal0.exportModalOpen
                        && not stFinal0.headerMenuOpen
                        && not stFinal0.listBottomMenuOpen
                        && not stFinal0.toolbarMenuOpen
                        && not stFinal0.zenModeActive
                        && not (stFinal0.isNarrowViewport && stFinal0.mobilePane == PaneEditor)
                        && not (not stFinal0.isNarrowViewport && stFinal0.displaySettings.device.sidebarCollapsed)
                        && any (\ sm -> sm.id == openId && not (isSummaryTrashed sm)) stFinal0.documentSummaries
        unless keepDocRowMenu $
            modify (\ s -> s { openDocRowMenuId = Nothing })
    when (stFinal0.diffBeforeSave.diffModalOpen
            && (isNothing stFinal0.selectedDocument
                || maybe False isTrashed stFinal0.selectedDocument
                || fmap (.id) stFinal0.selectedDocument /= fmap (.id) st0.selectedDocument
                || fmap (.revision) stFinal0.selectedDocument /= fmap (.revision) st0.selectedDocument
                || fmap (.updatedAt) stFinal0.selectedDocument /= fmap (.updatedAt) st0.selectedDocument)) $
        modify (\ s -> s { diffBeforeSave = closeDiffBeforeSaveState s.diffBeforeSave })
    stFinal <- get
    let closedShortcutsModal :: Bool
        closedShortcutsModal =
            isSettingsTabOpen SettingsTabShortcuts st0
                && not (isSettingsTabOpen SettingsTabShortcuts stFinal)

        lostCustomizeCapability :: Bool
        lostCustomizeCapability =
            not (canCustomizeShortcuts stFinal)
                && (stFinal.shortcutEditor.isEditMode
                        || isJust stFinal.shortcutEditor.recordingTarget
                        || stFinal.shortcutEditor.reverseLookupActive
                        || isJust stFinal.shortcutEditor.pendingConflict
                        || isJust stFinal.shortcutEditor.validationError
                        || stFinal.shortcutEditor.confirmingResetAll)
    when closedShortcutsModal $ do
        modify (\ s -> s { shortcutEditor = emptyShortcutEditorState })
        io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
    when (not closedShortcutsModal && lostCustomizeCapability) $ do
        modify $ \ s -> s
            { shortcutEditor = s.shortcutEditor
                { isEditMode          = False
                , recordingTarget     = Nothing
                , reverseLookupActive = False
                , pendingConflict     = Nothing
                , validationError     = Nothing
                , confirmingResetAll  = False
                }
            }
        io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
    when (not (isSettingsTabOpen SettingsTabShortcuts stFinal) && isJust stFinal.shortcutsTransferError) $
        modify (\ s -> s { shortcutsTransferError = Nothing })
    let nextGuard :: Bool
        nextGuard = shouldGuardUnload stFinal
    when (prevGuard /= nextGuard) $ do
        modify (\ s -> s { bridgeSync = s.bridgeSync { lastBeforeUnloadGuard = nextGuard } })
        io_ (env.offlineStore.setBeforeUnloadGuard nextGuard)
    syncNoticeTimerForTransition env.noticeTimer st0.statusNotice stFinal.statusNotice
    let nextDraftCtxKey :: Maybe (DocumentId, UserId, Text, DocumentFormat, Text, Text, UTCTime)
        nextDraftCtxKey = case (currentUserId stFinal, stFinal.selectedDocument) of
            (Just uid, Just doc) | not (isTrashed doc) ->
                Just
                    ( doc.id
                    , uid
                    , stFinal.draft.titleInput
                    , stFinal.draft.format
                    , stFinal.draft.folderInput
                    , stFinal.draft.tagsInput
                    , doc.updatedAt
                    )
            _ -> Nothing
    when (stFinal.bridgeSync.lastSyncedDraftContextKey /= nextDraftCtxKey) $ do
        modify (\ s -> s { bridgeSync = s.bridgeSync { lastSyncedDraftContextKey = nextDraftCtxKey } })
        let mLightDraft :: Maybe StoredDraft
            mLightDraft = fmap
                (\ (docId, uid, titleIn, fmt, folderIn, tagsIn, baseUpd) -> StoredDraft
                    { docId         = docId
                    , ownerId       = Just uid
                    , titleInput    = titleIn
                    , body          = DocumentBody ""
                    , format        = fmt
                    , folderInput   = folderIn
                    , tagsInput     = tagsIn
                    , baseUpdatedAt = baseUpd
                    , savedAt       = baseUpd
                    }
                )
                nextDraftCtxKey
        io_ (env.draftStorage.setActiveDraftContext mLightDraft)
    let nextCursorCtxKey :: Maybe (UserId, DocumentId)
        nextCursorCtxKey = (,) <$> currentUserId stFinal <*> fmap (.id) stFinal.selectedDocument
    when (stFinal.bridgeSync.lastSyncedCursorContextKey /= nextCursorCtxKey) $ do
        modify (\ s -> s { bridgeSync = s.bridgeSync { lastSyncedCursorContextKey = nextCursorCtxKey } })
        io_ (env.offlineStore.setActiveCursorContext nextCursorCtxKey)
    let nextLocale :: ResolvedLocale
        nextLocale = resolveStateLocale stFinal

        nextMsgs :: UiMessages
        nextMsgs = resolveStateMessages stFinal

        nextBrowserTitle :: Text
        nextBrowserTitle = computeBrowserTitle nextMsgs stFinal
    when (stFinal.bridgeSync.lastSyncedDocumentTitle /= Just nextBrowserTitle) $ do
        modify (\ s -> s { bridgeSync = s.bridgeSync { lastSyncedDocumentTitle = Just nextBrowserTitle } })
        io_ (env.setDocumentTitle nextBrowserTitle)
    when (prevLocale /= nextLocale) $ do
        let nextEnv :: ClientEnv
            nextEnv = rawEnv { messages = nextMsgs }
        UpdateCore.syncEditorShortcuts nextEnv
        unless (null stFinal.extRuntime.lintDiagnostics) $
            io_ (nextEnv.sendEditorCmd (CmdSetDiagnostics nextLocale stFinal.extRuntime.lintDiagnostics))
    when (mayAffectDocLinkCandidates action) $ do
        let nextDocLinkCandidates :: [DocLinkCandidate]
            nextDocLinkCandidates = buildDocLinkCandidatesForState stFinal
        when (stFinal.bridgeSync.lastSyncedDocLinkCandidates /= nextDocLinkCandidates) $ do
            modify (\ s -> s { bridgeSync = s.bridgeSync { lastSyncedDocLinkCandidates = nextDocLinkCandidates } })
            io_ (env.sendEditorCmd (CmdSyncDocLinkCandidates nextDocLinkCandidates))
    stBeforeViewCache <- get
    let preservePaletteCache :: Bool
        preservePaletteCache =
            st0.quickPalette.commandPaletteOpen
                && stBeforeViewCache.quickPalette.commandPaletteOpen
                && st0.quickPalette.paletteMode == stBeforeViewCache.quickPalette.paletteMode
                && st0.quickPalette.commandPaletteQuery == stBeforeViewCache.quickPalette.commandPaletteQuery
                && prevLocale == nextLocale
                && isPaletteCandidateInvariantAction action

        shouldSyncTimestamps :: Bool
        shouldSyncTimestamps =
            mayAffectDocTimestamps action
                || st0.tzOffsetMinutes /= stBeforeViewCache.tzOffsetMinutes
                || prevLocale /= nextLocale
                || (Map.null stBeforeViewCache.viewCache.vcDocTimestamps.dtcEntries
                        && not (null stBeforeViewCache.documentSummaries))
    modify $ \ s ->
        let s1 :: ClientState
            s1 = syncExportModalCache s

            s2 :: ClientState
            s2 = syncBackupPlanCache s1

            s3 :: ClientState
            s3 = syncMergePreviewCache nextMsgs s2

            s4 :: ClientState
            s4 = syncPublicShareCache s3

            s5 :: ClientState
            s5 = syncDiffRenderCache nextMsgs s4

            s6 :: ClientState
            s6 = if shouldSyncTimestamps then syncDocTimestampsCache nextMsgs s5 else s5
        in  if preservePaletteCache
                then s6
                else syncPaletteCandidatesCache nextMsgs s6

-- | すべての 'ClientAction' を各ドメイン更新モジュールへ網羅的に振り分ける内部ディスパッチャ。
updateClientCore :: ClientEnv -> ClientAction -> Effect () () ClientState ClientAction
updateClientCore env action = case action of
    Initialize ->
        UpdateAuth.handleInitialize env
    InitialRouteLoaded a1 ->
        UpdateAuth.handleInitialRouteLoaded env a1
    BrowserPopState a1 ->
        UpdateAuth.handleBrowserPopState env a1
    ClientPreferencesLoaded a1 a2 ->
        UpdateDisplay.handleClientPreferencesLoaded env a1 a2
    GuestDisplaySettingsLoaded a1 ->
        UpdateDisplay.handleGuestDisplaySettingsLoaded a1
    SetSyncDisplaySettings a1 ->
        UpdateDisplay.handleSetSyncDisplaySettings env a1
    ToggleDisplaySettings ->
        UpdateDisplay.handleToggleDisplaySettings env
    OpenSettingsModal a1 ->
        UpdateDisplay.handleOpenSettingsModal env a1
    SwitchSettingsTab a1 ->
        UpdateDisplay.handleSwitchSettingsTab env a1
    CloseSettingsModal ->
        UpdateDisplay.handleCloseSettingsModal
    CycleThemeMode ->
        UpdateDisplay.handleCycleThemeMode env
    ToggleInspector ->
        UpdateDisplay.handleToggleInspector env
    OpenInspectorTab a1 ->
        UpdateDisplay.handleOpenInspectorTab env a1
    CloseInspector ->
        UpdateDisplay.handleCloseInspector
    ToggleHeaderMenu ->
        UpdateDisplay.handleToggleHeaderMenu
    ToggleListBottomMenu ->
        UpdateDisplay.handleToggleListBottomMenu
    ToggleToolbarMenu ->
        UpdateDisplay.handleToggleToolbarMenu
    CloseOverflowMenus ->
        UpdateDisplay.handleCloseOverflowMenus
    ToggleDocRowMenu a1 ->
        UpdateDisplay.handleToggleDocRowMenu a1
    CloseDocRowMenu ->
        UpdateDisplay.handleCloseDocRowMenu
    ViewportNarrowChanged a1 ->
        UpdateDisplay.handleViewportNarrowChanged env a1
    ViewportCompactChanged a1 ->
        UpdateDisplay.handleViewportCompactChanged a1
    CoarsePointerChanged a1 ->
        UpdateDisplay.handleCoarsePointerChanged a1
    PlatformDetected a1 ->
        UpdateDisplay.handlePlatformDetected env a1
    BrowserLocaleDetected a1 ->
        UpdateDisplay.handleBrowserLocaleDetected a1
    SetThemeMode a1 ->
        UpdateDisplay.handleSetThemeMode env a1
    SetUiLocale a1 ->
        UpdateDisplay.handleSetUiLocale env a1
    SetEditorFontSize a1 ->
        UpdateDisplay.handleSetEditorFontSize env a1
    SetLayoutDensity a1 ->
        UpdateDisplay.handleSetLayoutDensity env a1
    SetMobileToolbarPosition a1 ->
        UpdateDisplay.handleSetMobileToolbarPosition env a1
    SetShowInvisibles a1 ->
        UpdateDisplay.handleSetShowInvisibles env a1
    SetEditorFontFamily a1 ->
        UpdateDisplay.handleSetEditorFontFamily env a1
    SetEditorLineHeight a1 ->
        UpdateDisplay.handleSetEditorLineHeight env a1
    SetEditorContentWidth a1 ->
        UpdateDisplay.handleSetEditorContentWidth env a1
    SetShowLineNumbers a1 ->
        UpdateDisplay.handleSetShowLineNumbers env a1
    SetLineWrapping a1 ->
        UpdateDisplay.handleSetLineWrapping env a1
    SetTypewriterScroll a1 ->
        UpdateDisplay.handleSetTypewriterScroll env a1
    ToggleDesktopSidebar ->
        UpdateDisplay.handleToggleDesktopSidebar env
    SetSplitRatioPercent a1 ->
        UpdateDisplay.handleSetSplitRatioPercent env a1
    ResetSplitRatio ->
        UpdateDisplay.handleResetSplitRatio env
    SetScrollSyncEnabled a1 ->
        UpdateDisplay.handleSetScrollSyncEnabled env a1
    SetPreviewWritingDirection a1 ->
        UpdateDisplay.handleSetPreviewWritingDirection env a1
    SetRememberDocViewMode a1 ->
        UpdateDisplay.handleSetRememberDocViewMode env a1
    SetMarkdownGfmBreaks a1 ->
        UpdateDisplay.handleSetMarkdownGfmBreaks env a1
    SetVerticalParagraphIndent a1 ->
        UpdateDisplay.handleSetVerticalParagraphIndent env a1
    SetReadingSpeedCpm a1 ->
        UpdateDisplay.handleSetReadingSpeedCpm env a1
    ToggleZenMode ->
        UpdateDisplay.handleToggleZenMode env
    ExitZenMode ->
        UpdateDisplay.handleExitZenMode env
    FoldAllEditor ->
        UpdateDisplay.handleFoldAllEditor env
    UnfoldAllEditor ->
        UpdateDisplay.handleUnfoldAllEditor env
    ToggleOutlinePanel ->
        UpdateDisplay.handleToggleOutlinePanel env
    CloseOutlinePanel ->
        UpdateDisplay.handleCloseOutlinePanel
    JumpToOutlineHeading a1 a2 ->
        UpdateDisplay.handleJumpToOutlineHeading env a1 a2
    ToggleMdHelperBar ->
        UpdateDisplay.handleToggleMdHelperBar env
    ToggleExtQuickBar ->
        UpdateDisplay.handleToggleExtQuickBar env
    ToggleListFilters ->
        UpdateDisplay.handleToggleListFilters
    ApplyMarkdownSnippet a1 a2 a3 ->
        UpdateDisplay.handleApplyMarkdownSnippet env a1 a2 a3
    ToggleInlineFormat a1 ->
        UpdateDisplay.handleToggleInlineFormat env a1
    SetHeadingLevel a1 ->
        UpdateDisplay.handleSetHeadingLevel env a1
    ToggleListFormat a1 ->
        UpdateDisplay.handleToggleListFormat env a1
    ToggleBlockquote ->
        UpdateDisplay.handleToggleBlockquote env
    ToggleTaskDone ->
        UpdateDisplay.handleToggleTaskDone env
    InsertMarkdownTable ->
        UpdateDisplay.handleInsertMarkdownTable env
    ApplyTableEdit a1 ->
        UpdateDisplay.handleApplyTableEdit env a1
    RenumberOrderedList ->
        UpdateDisplay.handleRenumberOrderedList env
    InsertLinkSnippet ->
        UpdateDisplay.handleInsertLinkSnippet env
    ToggleShortcutsModal ->
        UpdateDisplay.handleToggleShortcutsModal env
    CloseShortcutsModal ->
        UpdateDisplay.handleCloseShortcutsModal
    ShortcutEditorAct a1 ->
        UpdateDisplay.handleShortcutEditorAct env a1
    ApplyRubySnippet a1 a2 a3 ->
        UpdateDisplay.handleApplyRubySnippet env a1 a2 a3
    EditorIndentMore ->
        UpdateDisplay.handleEditorIndentMore env
    EditorIndentLess ->
        UpdateDisplay.handleEditorIndentLess env
    RefreshAll ->
        UpdateAuth.handleRefreshAll env
    HealthChecked a1 ->
        UpdateAuth.handleHealthChecked env a1
    AuthSessionChecked a1 a2 ->
        UpdateAuth.handleAuthSessionChecked env a1 a2
    OfflineAuthProfileLoaded a1 a2 a3 ->
        UpdateAuth.handleOfflineAuthProfileLoaded env a1 a2 a3
    AuthSessionRevalidated a1 a2 a3 ->
        UpdateAuth.handleAuthSessionRevalidated env a1 a2 a3
    SwitchAuthMode a1 ->
        UpdateAuth.handleSwitchAuthMode a1
    UpdateAuthUsername a1 ->
        UpdateAuth.handleUpdateAuthUsername a1
    UpdateAuthDisplayName a1 ->
        UpdateAuth.handleUpdateAuthDisplayName a1
    UpdateAuthPassword a1 ->
        UpdateAuth.handleUpdateAuthPassword a1
    UpdateAuthPasswordConfirm a1 ->
        UpdateAuth.handleUpdateAuthPasswordConfirm a1
    ToggleAuthPasswordVisibility ->
        UpdateAuth.handleToggleAuthPasswordVisibility
    ToggleAuthPasswordConfirmVisibility ->
        UpdateAuth.handleToggleAuthPasswordConfirmVisibility
    SubmitAuthForm ->
        UpdateAuth.handleSubmitAuthForm env
    AuthSubmitted a1 a2 a3 ->
        UpdateAuth.handleAuthSubmitted env a1 a2 a3
    RequestLogout ->
        UpdateAuth.handleRequestLogout env
    LoggedOut a1 a2 ->
        UpdateAuth.handleLoggedOut env a1 a2
    DocumentsLoaded a1 a2 a3 ->
        UpdateDocs.handleDocumentsLoaded env a1 a2 a3
    LoadMoreDocuments ->
        UpdateDocs.handleLoadMoreDocuments env
    MoreDocumentsLoaded a1 a2 a3 a4 ->
        UpdateDocs.handleMoreDocumentsLoaded env a1 a2 a3 a4
    SelectSortOrder a1 ->
        UpdateDocs.handleSelectSortOrder env a1
    TagsLoaded a1 a2 a3 ->
        UpdateDocs.handleTagsLoaded env a1 a2 a3
    FoldersLoaded a1 a2 a3 ->
        UpdateDocs.handleFoldersLoaded env a1 a2 a3
    RequestStatusFilter a1 ->
        UpdateDocs.handleRequestStatusFilter env a1
    UpdateListSearchInput a1 ->
        UpdateDocs.handleUpdateListSearchInput env a1
    ListSearchDebounceFired a1 a2 ->
        UpdateDocs.handleListSearchDebounceFired env a1 a2
    SubmitListSearch ->
        UpdateDocs.handleSubmitListSearch env
    SelectFilterTag a1 ->
        UpdateDocs.handleSelectFilterTag env a1
    AddFilterTag a1 ->
        UpdateDocs.handleAddFilterTag env a1
    RemoveFilterTag a1 ->
        UpdateDocs.handleRemoveFilterTag env a1
    SetFilterTagMode a1 ->
        UpdateDocs.handleSetFilterTagMode env a1
    ToggleFilterUntagged ->
        UpdateDocs.handleToggleFilterUntagged env
    SelectFilterFormat a1 ->
        UpdateDocs.handleSelectFilterFormat env a1
    ToggleFilterPinned ->
        UpdateDocs.handleToggleFilterPinned env
    SelectFilterFolder a1 ->
        UpdateDocs.handleSelectFilterFolder env a1
    ToggleFolderTreeExpand a1 ->
        UpdateDocs.handleToggleFolderTreeExpand a1
    ToggleIncludeSubfolders a1 ->
        UpdateDocs.handleToggleIncludeSubfolders env a1
    ClearFilters ->
        UpdateDocs.handleClearFilters env
    ToggleSavedSearchForm ->
        UpdateDocs.handleToggleSavedSearchForm
    UpdateSavedSearchName a1 ->
        UpdateDocs.handleUpdateSavedSearchName a1
    SaveCurrentSearch ->
        UpdateDocs.handleSaveCurrentSearch env
    ApplySavedSearch a1 ->
        UpdateDocs.handleApplySavedSearch env a1
    DeleteSavedSearch a1 ->
        UpdateDocs.handleDeleteSavedSearch env a1
    TogglePinDocument a1 ->
        UpdateDocs.handleTogglePinDocument env a1
    DocumentPinToggled a1 a2 a3 a4 ->
        UpdateDocs.handleDocumentPinToggled env a1 a2 a3 a4
    OfflinePinSourceLoaded a1 a2 a3 a4 ->
        UpdateDocs.handleOfflinePinSourceLoaded env a1 a2 a3 a4
    DuplicateDocument a1 ->
        UpdateDocs.handleDuplicateDocument env a1
    DuplicateSourceLoaded a1 a2 a3 ->
        UpdateDocs.handleDuplicateSourceLoaded env a1 a2 a3
    DocumentDuplicated a1 a2 ->
        UpdateDocs.handleDocumentDuplicated env a1 a2
    OfflineDuplicateSourceLoaded a1 a2 a3 ->
        UpdateDocs.handleOfflineDuplicateSourceLoaded env a1 a2 a3
    LocalDocumentDuplicated a1 a2 a3 ->
        UpdateDocs.handleLocalDocumentDuplicated env a1 a2 a3
    RequestOpenDocument a1 ->
        UpdateDocs.handleRequestOpenDocument env a1
    RequestOpenSearchResult a1 ->
        UpdateDocs.handleRequestOpenSearchResult env a1
    DocumentLoaded a1 a2 a3 ->
        UpdateDocs.handleDocumentLoaded env a1 a2 a3
    SelectedDocumentRefreshed a1 a2 a3 a4 ->
        UpdateDocs.handleSelectedDocumentRefreshed env a1 a2 a3 a4
    RequestCreateDocument ->
        UpdateDocs.handleRequestCreateDocument env
    RequestCreateDocumentInFolder a1 ->
        UpdateDocs.handleRequestCreateDocumentInFolder env a1
    BulkOrganizeAct a1 ->
        UpdateDocs.handleBulkOrganizeAction env a1
    BulkActionFinished a1 a2 a3 ->
        UpdateDocs.handleBulkActionFinished env a1 a2 a3
    FolderMutationFinished a1 a2 a3 a4 a5 ->
        UpdateDocs.handleFolderMutationFinished env a1 a2 a3 a4 a5
    TagMutationFinished a1 a2 a3 a4 ->
        UpdateDocs.handleTagMutationFinished env a1 a2 a3 a4
    DocumentCreated a1 a2 ->
        UpdateDocs.handleDocumentCreated env a1 a2
    LocalDocumentCreated a1 a2 a3 ->
        UpdateDocs.handleLocalDocumentCreated env a1 a2 a3
    ReturnToList ->
        UpdateDocs.handleReturnToList env
    ConfirmDiscardNavigation ->
        UpdateDocs.handleConfirmDiscardNavigation env
    ConfirmSaveAndNavigate ->
        UpdateDocs.handleConfirmSaveAndNavigate env
    CancelPendingNavigation ->
        UpdateDocs.handleCancelPendingNavigation env
    UpdateDraftTitle a1 ->
        UpdateDocs.handleUpdateDraftTitle env a1
    UpdateDraftFormat a1 ->
        UpdateDocs.handleUpdateDraftFormat env a1
    UpdateDraftFolder a1 ->
        UpdateDocs.handleUpdateDraftFolder env a1
    SelectDraftFolderSuggestion a1 ->
        UpdateDocs.handleSelectDraftFolderSuggestion env a1
    UpdateDraftTags a1 ->
        UpdateDocs.handleUpdateDraftTags env a1
    ToggleDraftTagSuggestion a1 ->
        UpdateDocs.handleToggleDraftTagSuggestion env a1
    ToggleMetadataPanel ->
        UpdateDocs.handleToggleMetadataPanel env
    SetEditorViewMode a1 ->
        UpdateDocs.handleSetEditorViewMode env a1
    SaveCurrentDocument ->
        UpdateDocs.handleSaveCurrentDocument env
    DocumentSaved a1 a2 a3 ->
        UpdateDocs.handleDocumentSaved env a1 a2 a3
    EditorUndoClicked ->
        UpdateEditor.handleEditorUndoClicked env
    EditorRedoClicked ->
        UpdateEditor.handleEditorRedoClicked env
    EditorEventReceived a1 ->
        UpdateEditor.handleEditorEventReceived dispatch env a1
    PendingBodySynced a1 a2 ->
        UpdateEditor.handlePendingBodySynced dispatch env a1 a2
    FlushSplitPreview a1 ->
        UpdateEditor.handleFlushSplitPreview a1
    FlushWritingStats a1 ->
        UpdateEditor.handleFlushWritingStats a1
    ToggleSearchPanel a1 ->
        UpdateEditor.handleToggleSearchPanel env a1
    ToggleReplaceRow ->
        UpdateEditor.handleToggleReplaceRow
    CloseSearchPanel ->
        UpdateEditor.handleCloseSearchPanel env
    UpdateSearchQuery a1 ->
        UpdateEditor.handleUpdateSearchQuery env a1
    UpdateReplaceText a1 ->
        UpdateEditor.handleUpdateReplaceText env a1
    ToggleSearchCaseSensitive ->
        UpdateEditor.handleToggleSearchCaseSensitive env
    ToggleSearchWholeWord ->
        UpdateEditor.handleToggleSearchWholeWord env
    ToggleSearchRegex ->
        UpdateEditor.handleToggleSearchRegex env
    FindNextMatch ->
        UpdateEditor.handleFindNextMatch env
    FindPrevMatch ->
        UpdateEditor.handleFindPrevMatch env
    ReplaceCurrentMatch ->
        UpdateEditor.handleReplaceCurrentMatch env
    ReplaceAllMatches ->
        UpdateEditor.handleReplaceAllMatches env
    SoftDeleteDocument a1 ->
        UpdateDocs.handleSoftDeleteDocument env a1
    ConfirmSoftDeleteDocument a1 ->
        UpdateDocs.handleConfirmSoftDeleteDocument env a1
    CancelSoftDeleteDocument ->
        UpdateDocs.handleCancelSoftDeleteDocument
    DocumentSoftDeleted a1 a2 a3 ->
        UpdateDocs.handleDocumentSoftDeleted env a1 a2 a3
    RestoreDocument a1 ->
        UpdateDocs.handleRestoreDocument env a1
    DocumentRestored a1 a2 a3 ->
        UpdateDocs.handleDocumentRestored env a1 a2 a3
    RequestPermanentDelete a1 ->
        UpdateDocs.handleRequestPermanentDelete a1
    CancelPermanentDelete ->
        UpdateDocs.handleCancelPermanentDelete
    ConfirmPermanentDelete a1 ->
        UpdateDocs.handleConfirmPermanentDelete env a1
    DocumentPermanentlyDeleted a1 a2 a3 ->
        UpdateDocs.handleDocumentPermanentlyDeleted env a1 a2 a3
    ToggleExtensionsPanel ->
        UpdateEditor.handleToggleExtensionsPanel env
    ToggleExtensionEnabled a1 ->
        UpdateEditor.handleToggleExtensionEnabled env a1
    UpdateExtensionParam a1 a2 a3 a4 ->
        UpdateEditor.handleUpdateExtensionParam env a1 a2 a3 a4
    TogglePinQuickBarCommand a1 a2 ->
        UpdateEditor.handleTogglePinQuickBarCommand env a1 a2
    MovePinQuickBarCommand a1 a2 a3 ->
        UpdateEditor.handleMovePinQuickBarCommand env a1 a2 a3
    ResetQuickBarCommands ->
        UpdateEditor.handleResetQuickBarCommands env
    ToggleSaveHookCommand a1 a2 ->
        UpdateEditor.handleToggleSaveHookCommand env a1 a2
    OpenExtensionParamPrompt a1 a2 ->
        UpdateEditor.handleOpenExtensionParamPrompt env a1 a2
    UpdateExtensionParamPromptValue a1 a2 ->
        UpdateEditor.handleUpdateExtensionParamPromptValue a1 a2
    ConfirmExtensionParamPrompt ->
        UpdateEditor.handleConfirmExtensionParamPrompt env
    CancelExtensionParamPrompt ->
        UpdateEditor.handleCancelExtensionParamPrompt
    ToggleLintPanel ->
        UpdateEditor.handleToggleLintPanel env
    ClearLintDiagnostics ->
        UpdateEditor.handleClearLintDiagnostics env
    JumpToDiagnostic a1 ->
        UpdateEditor.handleJumpToDiagnostic env a1
    ApplyDiagnosticQuickFix a1 ->
        UpdateEditor.handleApplyDiagnosticQuickFix env a1
    ApplyAllDiagnosticQuickFixes ->
        UpdateEditor.handleApplyAllDiagnosticQuickFixes env
    RerunLastLintCommand ->
        UpdateEditor.handleRerunLastLintCommand env
    ToggleCommandPalette ->
        UpdateEditor.handleToggleCommandPalette env
    OpenQuickSwitcher ->
        UpdateEditor.handleOpenQuickSwitcher env
    OpenGoToLinePalette ->
        UpdateEditor.handleOpenGoToLinePalette env
    SetPaletteMode a1 ->
        UpdateEditor.handleSetPaletteMode env a1
    CloseCommandPalette ->
        UpdateEditor.handleCloseCommandPalette
    UpdateCommandPaletteQuery a1 ->
        UpdateEditor.handleUpdateCommandPaletteQuery env a1
    QuickSwitcherSearchDebounceFired a1 a2 ->
        UpdateEditor.handleQuickSwitcherSearchDebounceFired env a1 a2
    QuickSwitcherDocsLoaded a1 a2 a3 a4 ->
        UpdateEditor.handleQuickSwitcherDocsLoaded env a1 a2 a3 a4
    JumpToLineNumber a1 ->
        UpdateEditor.handleJumpToLineNumber env a1
    PaletteMoveSelection a1 ->
        UpdateEditor.handlePaletteMoveSelection env a1
    PaletteConfirmSelection ->
        UpdateEditor.handlePaletteConfirmSelection dispatch env
    SelectQuickSwitcherDocument a1 ->
        UpdateEditor.handleSelectQuickSwitcherDocument dispatch a1
    ExecutePaletteAppCommand a1 ->
        UpdateEditor.handleExecutePaletteAppCommand dispatch env a1
    ExecutePaletteExtensionCommand a1 a2 ->
        UpdateEditor.handleExecutePaletteExtensionCommand dispatch a1 a2
    ExecutePaletteMacroBasic a1 ->
        UpdateEditor.handleExecutePaletteMacroBasic dispatch a1
    ExecutePaletteMacroSlot a1 ->
        UpdateEditor.handleExecutePaletteMacroSlot dispatch a1
    UserExtensionPrefsLoaded a1 a2 a3 a4 ->
        UpdateEditor.handleUserExtensionPrefsLoaded env a1 a2 a3 a4
    CachedTemplatesLoaded a1 a2 a3 ->
        UpdateEditor.handleCachedTemplatesLoaded env a1 a2 a3
    RecentDocIdsLoaded a1 a2 a3 ->
        UpdateEditor.handleRecentDocIdsLoaded env a1 a2 a3
    BackupZipAct sub ->
        UpdateBackup.handleBackupZipAction env sub
    MultiImportFinished a1 a2 ->
        UpdateBackup.handleMultiImportFinished env a1 a2
    MultiImportFileRead a1 a2 a3 a4 a5 a6 a7 a8 a9 ->
        UpdateBackup.handleMultiImportFileRead env a1 a2 a3 a4 a5 a6 a7 a8 a9
    MultiImportItemCompleted a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 ->
        UpdateBackup.handleMultiImportItemCompleted env a1 a2 a3 a4 a5 a6 a7 a8 a9 a10
    MultiImportOfflineItemSaved a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 ->
        UpdateBackup.handleMultiImportOfflineItemSaved env a1 a2 a3 a4 a5 a6 a7 a8 a9 a10
    CancelMultiImport ->
        UpdateBackup.handleCancelMultiImport env
    FileDropped a1 ->
        UpdateBackup.handleFileDropped env a1
    DropImportConfirmed a1 a2 ->
        UpdateBackup.handleDropImportConfirmed env a1 a2
    RequestRestoreAllTrash ->
        UpdateDocs.handleRequestRestoreAllTrash env
    CancelBulkTrash ->
        UpdateDocs.handleCancelBulkTrash env
    BulkTrashTargetsLoaded a1 a2 a3 a4 ->
        UpdateDocs.handleBulkTrashTargetsLoaded env a1 a2 a3 a4
    BulkTrashStepCompleted a1 a2 a3 a4 a5 a6 a7 a8 a9 ->
        UpdateDocs.handleBulkTrashStepCompleted env a1 a2 a3 a4 a5 a6 a7 a8 a9
    BulkRestoreAllTrashFinished a1 a2 ->
        UpdateDocs.handleBulkRestoreAllTrashFinished env a1 a2
    RequestEmptyTrash ->
        UpdateDocs.handleRequestEmptyTrash
    CancelEmptyTrash ->
        UpdateDocs.handleCancelEmptyTrash
    ConfirmEmptyTrash ->
        UpdateDocs.handleConfirmEmptyTrash env
    BulkEmptyTrashFinished a1 a2 ->
        UpdateDocs.handleBulkEmptyTrashFinished env a1 a2
    RunExtensionCommand a1 a2 ->
        UpdateEditor.handleRunExtensionCommand env a1 a2
    DraftsLoaded a1 a2 ->
        UpdateOffline.handleDraftsLoaded env a1 a2
    DraftStorageEventReceived a1 ->
        UpdateOffline.handleDraftStorageEventReceived a1
    ApplyStaleDraft ->
        UpdateOffline.handleApplyStaleDraft env
    DiscardCurrentDraft ->
        UpdateOffline.handleDiscardCurrentDraft env
    RecoverOrphanedDraft a1 ->
        UpdateOffline.handleRecoverOrphanedDraft env a1
    OrphanDraftRecovered a1 a2 a3 ->
        UpdateOffline.handleOrphanDraftRecovered env a1 a2 a3
    DiscardOrphanedDraft a1 ->
        UpdateOffline.handleDiscardOrphanedDraft env a1
    ExportModalAct sub ->
        UpdateBackup.handleExportModalAction env sub
    PrintCurrentDocument ->
        UpdateEditor.handlePrintCurrentDocument env
    CopyPreviewCode a1 ->
        UpdateEditor.handleCopyPreviewCode env a1
    PreviewCodeCopied a1 ->
        UpdateEditor.handlePreviewCodeCopied env a1
    TogglePreviewTaskCheckbox a1 ->
        UpdateEditor.handleTogglePreviewTaskCheckbox env a1
    OpenInternalDocumentLink a1 ->
        UpdateDocs.handleOpenInternalDocumentLink env a1
    OpenWikiLinkTitle a1 ->
        UpdateDocs.handleOpenWikiLinkTitle env a1
    RefreshDocumentBacklinks ->
        UpdateDocs.handleRefreshDocumentBacklinks env
    BacklinksLoaded a1 a2 a3 a4 ->
        UpdateDocs.handleBacklinksLoaded env a1 a2 a3 a4
    RequestImportDocument ->
        UpdateBackup.handleRequestImportDocument env
    ImportFilePicked a1 ->
        UpdateBackup.handleImportFilePicked env a1
    DocumentImported a1 a2 a3 ->
        UpdateBackup.handleDocumentImported env a1 a2 a3
    RevisionDiffAct sub ->
        UpdateRevisions.handleRevisionDiffAction env sub
    NetworkStatusChanged a1 ->
        UpdateOffline.handleNetworkStatusChanged env a1
    OfflineStoreLoaded a1 a2 a3 a4 ->
        UpdateOffline.handleOfflineStoreLoaded env a1 a2 a3 a4
    OfflineSummariesLoaded a1 a2 a3 a4 ->
        UpdateOffline.handleOfflineSummariesLoaded env a1 a2 a3 a4
    CursorPositionsLoaded a1 a2 a3 ->
        UpdateOffline.handleCursorPositionsLoaded env a1 a2 a3
    DocViewModesLoaded a1 a2 a3 ->
        UpdateOffline.handleDocViewModesLoaded env a1 a2 a3
    CachedDocumentLoaded a1 a2 a3 a4 a5 ->
        UpdateOffline.handleCachedDocumentLoaded env a1 a2 a3 a4 a5
    OfflineWriteChecked a1 a2 a3 ->
        UpdateOffline.handleOfflineWriteChecked env a1 a2 a3
    PendingSavePersisted a1 a2 a3 a4 a5 ->
        UpdateOffline.handlePendingSavePersisted env a1 a2 a3 a4 a5
    CachedDocWriteChecked a1 a2 ->
        UpdateOffline.handleCachedDocWriteChecked env a1 a2
    TriggerSyncQueue ->
        UpdateOffline.handleTriggerSyncQueue env
    SyncLockAcquired a1 a2 ->
        UpdateOffline.handleSyncLockAcquired env a1 a2
    TabEventReceived a1 ->
        UpdateOffline.handleTabEventReceived env a1
    TabDocReloaded a1 a2 a3 a4 ->
        UpdateOffline.handleTabDocReloaded env a1 a2 a3 a4
    TabPendingReloaded a1 a2 a3 a4 ->
        UpdateOffline.handleTabPendingReloaded env a1 a2 a3 a4
    OfflineBodySearchFinished a1 a2 a3 ->
        UpdateOffline.handleOfflineBodySearchFinished a1 a2 a3
    StoredDraftProbed a1 a2 a3 ->
        UpdateOffline.handleStoredDraftProbed env a1 a2 a3
    SyncConflictPersisted a1 a2 a3 ->
        UpdateOffline.handleSyncConflictPersisted env a1 a2 a3
    OfflineImportCreated a1 a2 a3 a4 ->
        UpdateBackup.handleOfflineImportCreated env a1 a2 a3 a4
    SyncItemCompleted a1 a2 a3 ->
        UpdateOffline.handleSyncItemCompleted env a1 a2 a3
    SyncRetryTimerFired a1 a2 a3 ->
        UpdateOffline.handleSyncRetryTimerFired env a1 a2 a3
    SyncReconnectProbed a1 a2 a3 a4 ->
        UpdateOffline.handleSyncReconnectProbed env a1 a2 a3 a4
    ApplyConflictLocalCopy a1 ->
        UpdateOffline.handleApplyConflictLocalCopy env a1
    ConflictLocalApplyLoaded a1 a2 a3 ->
        UpdateOffline.handleConflictLocalApplyLoaded env a1 a2 a3
    RecoverConflictAsNewDocument a1 ->
        UpdateOffline.handleRecoverConflictAsNewDocument env a1
    ConflictRecoveredAsNew a1 a2 a3 ->
        UpdateOffline.handleConflictRecoveredAsNew env a1 a2 a3
    DismissSyncConflict a1 ->
        UpdateOffline.handleDismissSyncConflict env a1
    DraftCenterMergeAct (DraftCenterOpenDocument a1) -> do
        UpdateOffline.handleCloseDraftCenter
        UpdateDocs.handleRequestOpenDocument env a1
    DraftCenterMergeAct sub ->
        UpdateOffline.handleDraftCenterMergeAction env sub
    ExpandPreviewBlocks a1 ->
        UpdateEditor.handleExpandPreviewBlocks a1
    AccountSettingsAct sub ->
        UpdateAuth.handleAccountSettingsAction env sub
    TabBecameVisible ->
        UpdateAuth.handleTabBecameVisible env
    TabBecameHidden ->
        UpdateAuth.handleTabBecameHidden env
    ServerUserPreferencesLoaded a1 a2 a3 ->
        UpdatePrefs.handleServerUserPreferencesLoaded env a1 a2 a3
    ServerUserPreferencesSaved a1 a2 a3 a4 ->
        UpdatePrefs.handleServerUserPreferencesSaved env a1 a2 a3 a4
    ServerCursorPositionsLoaded a1 a2 a3 ->
        UpdatePrefs.handleServerCursorPositionsLoaded env a1 a2 a3
    ServerCursorPositionsSaved a1 a2 a3 a4 ->
        UpdatePrefs.handleServerCursorPositionsSaved env a1 a2 a3 a4
    WorkspaceBootstrapLoaded a1 a2 a3 a4 a5 a6 a7 a8 ->
        handleWorkspaceBootstrapLoaded env a1 a2 a3 a4 a5 a6 a7 a8
    TriggerSyncPreferencesNow ->
        UpdatePrefs.handleTriggerSyncPreferencesNow env
    BootCachedAuthScrubChecked a1 a2 a3 ->
        UpdateAuth.handleBootCachedAuthScrubChecked env a1 a2 a3
    PwaStandaloneDetected a1 ->
        UpdateAuth.handlePwaStandaloneDetected a1
    PwaRestoreTargetLoaded a1 a2 ->
        UpdateAuth.handlePwaRestoreTargetLoaded env a1 a2
    SwrBootProbeLoaded a1 a2 a3 a4 ->
        UpdateSwr.handleSwrBootProbeLoaded env a1 a2 a3 a4
    SwrDocumentRevalidated a1 a2 a3 ->
        UpdateSwr.handleSwrDocumentRevalidated env a1 a2 a3
    DocumentLocalBootstrapLoaded a1 a2 a3 a4 ->
        UpdateNav.handleDocumentLocalBootstrapLoaded env a1 a2 a3 a4
    PostOpenIdleHydrationFired a1 ->
        UpdateNav.handlePostOpenIdleHydrationFired env a1
    LogoutProtectedDataChecked a1 a2 ->
        UpdateAuth.handleLogoutProtectedDataChecked env a1 a2
    BackgroundProtectedDataChecked a1 a2 ->
        UpdateNav.handleBackgroundProtectedDataChecked env a1 a2
    WikiLinkLookupLoaded a1 a2 a3 a4 ->
        UpdateDocs.handleWikiLinkLookupLoaded env a1 a2 a3 a4
    CursorPositionTimestamped a1 a2 a3 a4 a5 a6 ->
        UpdatePrefs.handleCursorPositionTimestamped a1 a2 a3 a4 a5 a6
    VisibilityAuthChecked a1 a2 ->
        UpdateAuth.handleVisibilityAuthChecked env a1 a2
    DismissError ->
        UpdateDisplay.handleDismissError
    DismissNotice ->
        UpdateDisplay.handleDismissNotice
    NoticeAutoDismissExpired a1 ->
        UpdateDisplay.handleNoticeAutoDismissExpired a1
    PauseNoticeAutoDismiss ->
        UpdateDisplay.handlePauseNoticeAutoDismiss
    ResumeNoticeAutoDismiss ->
        UpdateDisplay.handleResumeNoticeAutoDismiss
    VersionInfoAct sub ->
        UpdateDisplay.handleVersionInfoAction env sub
    ToggleStatsPopover ->
        UpdateEditor.handleToggleStatsPopover
    CloseStatsPopover ->
        UpdateEditor.handleCloseStatsPopover
    UpdateWritingGoalInput a1 ->
        UpdateEditor.handleUpdateWritingGoalInput a1
    ApplyWritingGoal ->
        UpdateEditor.handleApplyWritingGoal env
    SetWritingGoalPreset a1 ->
        UpdateEditor.handleSetWritingGoalPreset env a1
    ClearWritingGoal ->
        UpdateEditor.handleClearWritingGoal env
    MacroAct sub ->
        UpdateEditor.handleMacroAction env sub
    ShortcutsJsonExported a1 a2 ->
        UpdateEditor.handleShortcutsJsonExported env a1 a2
    ShortcutsJsonFilePicked a1 a2 ->
        UpdateEditor.handleShortcutsJsonFilePicked env a1 a2
    TemplateAct a1 ->
        UpdateTemplates.handleTemplateAction env a1
    TemplatePreviewTimeLoaded a1 a2 ->
        UpdateTemplates.handleTemplatePreviewTimeLoaded a1 a2
    TemplatesLoaded a1 a2 a3 ->
        UpdateTemplates.handleTemplatesLoaded env a1 a2 a3
    TemplateSaved a1 a2 a3 ->
        UpdateTemplates.handleTemplateSaved env a1 a2 a3
    TemplateDeleted a1 a2 a3 ->
        UpdateTemplates.handleTemplateDeleted env a1 a2 a3
    TemplateDocReadyToCreate a1 a2 ->
        UpdateTemplates.handleTemplateDocReadyToCreate env a1 a2
    SetIdleAutoSaveInterval a1 ->
        UpdateDisplay.handleSetIdleAutoSaveInterval env a1
    IdleAutoSaveTimerFired a1 a2 a3 ->
        UpdateDisplay.handleIdleAutoSaveTimerFired env a1 a2 a3
    ShareAct a1 ->
        UpdateShare.handleShareAction env a1
  where
    dispatch :: UpdateEditor.UpdateDispatch
    dispatch = UpdateEditor.UpdateDispatch
        { runAction     = updateClient env
        , runActionCore = updateClientCore env
        }

-- | @GET /api/workspace/bootstrap@ の統合応答を受信し、要求した各セクションを既存の個別ハンドラへ
-- 同期反映する (M77 RF-API-04)。旧サーバ (404) のみ個別 API 呼び出しへフォールバックする。
handleWorkspaceBootstrapLoaded ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> UserId
    -> DocumentStatusFilter
    -> Set BootstrapSection
    -> UTCTime
    -> Either ApiClientError WorkspaceBootstrapResponse
    -> Effect () () ClientState ClientAction
handleWorkspaceBootstrapLoaded env authSeq listSeq tplSeq uid statusFilter requestedSections now eRes = do
    st <- get
    when (st.authSessionSeq == authSeq && isJust (currentAuthSession st)) $
        case eRes of
            Left err
                | isAuthMismatchError err ->
                    UpdateCore.handleAuthUserMismatch env
                | isUnauthorizedError err ->
                    UpdateCore.handleSessionExpired env
                | isNotFoundBootstrapError err ->
                    fallbackLegacyBootstrapRequests env authSeq listSeq tplSeq uid statusFilter requestedSections
                | otherwise ->
                    dispatchBootstrapError env authSeq listSeq tplSeq uid statusFilter requestedSections now err
            Right bootRes -> do
                when (Set.member BootstrapDocuments requestedSections) $
                    for_ bootRes.documents $ \ docsRes ->
                        UpdateDocs.handleDocumentsLoaded env authSeq listSeq (Right docsRes)
                when (Set.member BootstrapTags requestedSections) $
                    for_ bootRes.tags $ \ tagsRes ->
                        UpdateDocs.handleTagsLoaded env authSeq statusFilter (Right tagsRes)
                when (Set.member BootstrapFolders requestedSections) $
                    for_ bootRes.folders $ \ foldersRes ->
                        UpdateDocs.handleFoldersLoaded env authSeq statusFilter (Right foldersRes)
                when (Set.member BootstrapTemplates requestedSections) $
                    for_ bootRes.templates $ \ tplRes ->
                        UpdateTemplates.handleTemplatesLoaded env authSeq tplSeq (Right tplRes)
                when (Set.member BootstrapPreferences requestedSections) $
                    for_ bootRes.preferences $ \ prefsRes ->
                        UpdatePrefs.handleServerUserPreferencesLoaded env authSeq uid (Right prefsRes)
                when (Set.member BootstrapCursors requestedSections) $
                    for_ bootRes.cursors $ \ cursorsRes ->
                        UpdatePrefs.handleServerCursorPositionsLoaded env authSeq uid (Right cursorsRes)
                when (Set.member BootstrapStorageUsage requestedSections) $
                    for_ bootRes.storageUsage $ \ usageRes ->
                        UpdateAuth.handleAccountSettingsAction env (StorageUsageLoaded authSeq now (Right usageRes))
                let missingSections :: Set BootstrapSection
                    missingSections = Set.filter (isNothingSection bootRes) requestedSections
                unless (Set.null missingSections) $
                    fallbackLegacyBootstrapRequests env authSeq listSeq tplSeq uid statusFilter missingSections
  where
    isNotFoundBootstrapError :: ApiClientError -> Bool
    isNotFoundBootstrapError (ClientApiError 404 _)                             = True
    isNotFoundBootstrapError (ClientApiError _ ApiError { code = ErrNotFound }) = True
    isNotFoundBootstrapError (ClientHttpError 404 _)                            = True
    isNotFoundBootstrapError _                                                  = False

    isNothingSection :: WorkspaceBootstrapResponse -> BootstrapSection -> Bool
    isNothingSection res BootstrapDocuments    = isNothing res.documents
    isNothingSection res BootstrapTags         = isNothing res.tags
    isNothingSection res BootstrapFolders      = isNothing res.folders
    isNothingSection res BootstrapTemplates    = isNothing res.templates
    isNothingSection res BootstrapPreferences  = isNothing res.preferences
    isNothingSection res BootstrapCursors      = isNothing res.cursors
    isNothingSection res BootstrapStorageUsage = isNothing res.storageUsage

fallbackLegacyBootstrapRequests ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> UserId
    -> DocumentStatusFilter
    -> Set BootstrapSection
    -> Effect () () ClientState ClientAction
fallbackLegacyBootstrapRequests env authSeq listSeq tplSeq uid statusFilter sections = do
    when (Set.member BootstrapDocuments sections) $
        UpdateCore.withAuthedApi env $ \ api ->
            let query :: DocumentListQuery
                query = case defaultDocumentListQuery of
                    DocumentListQuery _ tf ff fmt pin srch srt lim off ->
                        DocumentListQuery statusFilter tf ff fmt pin srch srt lim off
            in  DocumentsLoaded authSeq listSeq <$> listDocuments api query
    when (Set.member BootstrapTags sections) $
        UpdateCore.withAuthedApi env $ \ api ->
            TagsLoaded authSeq statusFilter <$> listTagsWithStatus api statusFilter
    when (Set.member BootstrapFolders sections) $
        UpdateCore.withAuthedApi env $ \ api ->
            FoldersLoaded authSeq statusFilter <$> listFoldersWithStatus api statusFilter
    when (Set.member BootstrapTemplates sections) $
        UpdateCore.withAuthedApi env (fmap (TemplatesLoaded authSeq tplSeq) . listTemplates)
    when (Set.member BootstrapPreferences sections) $
        UpdateCore.withAuthedApi env (fmap (ServerUserPreferencesLoaded authSeq uid) . fetchUserPreferences)
    when (Set.member BootstrapCursors sections) $
        UpdateCore.withAuthedApi env (fmap (ServerCursorPositionsLoaded authSeq uid) . fetchUserCursorPositions)
    when (Set.member BootstrapStorageUsage sections) $
        UpdateCore.withAuthedApi env $ \ api -> do
            ts <- env.getCurrentUtcTime
            AccountSettingsAct . StorageUsageLoaded authSeq ts <$> fetchStorageUsage api

dispatchBootstrapError ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> UserId
    -> DocumentStatusFilter
    -> Set BootstrapSection
    -> UTCTime
    -> ApiClientError
    -> Effect () () ClientState ClientAction
dispatchBootstrapError env authSeq listSeq tplSeq uid statusFilter sections now err = do
    when (Set.member BootstrapDocuments sections) $
        UpdateDocs.handleDocumentsLoaded env authSeq listSeq (Left err)
    when (Set.member BootstrapTags sections) $
        UpdateDocs.handleTagsLoaded env authSeq statusFilter (Left err)
    when (Set.member BootstrapFolders sections) $
        UpdateDocs.handleFoldersLoaded env authSeq statusFilter (Left err)
    when (Set.member BootstrapTemplates sections) $
        UpdateTemplates.handleTemplatesLoaded env authSeq tplSeq (Left err)
    when (Set.member BootstrapPreferences sections) $
        UpdatePrefs.handleServerUserPreferencesLoaded env authSeq uid (Left err)
    when (Set.member BootstrapCursors sections) $
        UpdatePrefs.handleServerCursorPositionsLoaded env authSeq uid (Left err)
    when (Set.member BootstrapStorageUsage sections) $
        UpdateAuth.handleAccountSettingsAction env (StorageUsageLoaded authSeq now (Left err))

-- | ビュー関数と依存環境を束ねてトップレベル Miso 'App' コンポーネントを構築する。
-- マウント直後に 'Initialize' を発火し、CodeMirror 6 ブリッジおよび IndexedDB ストレージブリッジのイベント購読を登録する。
mkClientComponent ::
       ClientEnv
    -> (UiMessages -> ClientState -> View () () ClientState ClientAction)
    -> App ClientState ClientAction
mkClientComponent env renderView =
    (component (initialClientStateWithBase env.router.appBasePath env.extensions) (updateClient env) (\ st -> renderView (resolveStateMessages st) st))
        { mount = Just Initialize
        , subs  =
            [ editorEventsSub EditorEventReceived
            , draftStorageEventsSub DraftStorageEventReceived
            , networkStatusSub NetworkStatusChanged
            , tabSyncEventsSub TabEventReceived
            , tabVisibleSub TabBecameVisible
            , tabHiddenSub TabBecameHidden
            , viewportNarrowSub ViewportNarrowChanged
            , viewportCompactSub ViewportCompactChanged
            , coarsePointerSub CoarsePointerChanged
            , popStateSub BrowserPopState
            , Ffi.noticeEventsSub NoticeAutoDismissExpired
            , fileDropSub FileDropped
            ]
        }

-- | オプトインのアイドル自動保存タイマーをリセット・再予約すべき編集系アクションか判定する (M68 Phase 2)。
isIdleAutoSaveResetAction :: ClientAction -> Bool
isIdleAutoSaveResetAction (EditorEventReceived EvtBodyChanged{}) = True
isIdleAutoSaveResetAction (EditorEventReceived EvtBodyDirty{})   = True
isIdleAutoSaveResetAction UpdateDraftTitle{}                     = True
isIdleAutoSaveResetAction UpdateDraftFormat{}                    = True
isIdleAutoSaveResetAction UpdateDraftFolder{}                    = True
isIdleAutoSaveResetAction SelectDraftFolderSuggestion{}          = True
isIdleAutoSaveResetAction UpdateDraftTags{}                      = True
isIdleAutoSaveResetAction ToggleDraftTagSuggestion{}             = True
isIdleAutoSaveResetAction TogglePreviewTaskCheckbox{}            = True
isIdleAutoSaveResetAction RunExtensionCommand{}                  = True
isIdleAutoSaveResetAction ConfirmExtensionParamPrompt            = True
isIdleAutoSaveResetAction ApplyDiagnosticQuickFix{}              = True
isIdleAutoSaveResetAction ApplyAllDiagnosticQuickFixes           = True
isIdleAutoSaveResetAction ApplyStaleDraft                        = True
isIdleAutoSaveResetAction _                                      = False

-- | 'ClientState.statusNotice' の遷移に応じて自動消去トーストタイマーを同期する。
syncNoticeTimerForTransition ::
       NoticeTimerClient
    -> Maybe StatusNotice
    -> Maybe StatusNotice
    -> Effect () () ClientState ClientAction
syncNoticeTimerForTransition timerClient mPrev mNext = case (mPrev, mNext) of
    (_, Just nextN)
        | nextN.persistence == NoticeAutoDismiss ->
            case mPrev of
                Just prevN
                    | prevN.persistence == NoticeAutoDismiss
                    , prevN.noticeSeq == nextN.noticeSeq ->
                    if not prevN.isPaused && nextN.isPaused
                        then io_ (timerClient.pauseTimer nextN.noticeSeq)
                        else when (prevN.isPaused && not nextN.isPaused) $
                            io_ (timerClient.resumeTimer nextN.noticeSeq)
                _ ->
                    if nextN.isPaused
                        then io_ timerClient.cancelTimer
                        else io_ (timerClient.startTimer nextN.noticeSeq defaultNoticeAutoDismissMs)
    (Just prevN, _)
        | prevN.persistence == NoticeAutoDismiss ->
            io_ timerClient.cancelTimer
    _ ->
        pure ()
