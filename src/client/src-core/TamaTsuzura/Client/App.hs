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
    , BulkExportOnlineStage(..)
    , BulkExportOnlineJob(..)
    , BulkExportOfflineStage(..)
    , BulkExportOfflineJob(..)
    , ZipExportOnlineStage(..)
    , ZipExportOnlineJob(..)
    , ZipExportOfflineStage(..)
    , ZipExportOfflineJob(..)
    , RestoreSource(..)
    , RestoreJobState(..)
    , MultiImportJobState(..)
    , BulkTrashJobState(..)
    , ActiveBatchJob(..)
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
    , LifecycleAction(..)
    , AuthAction(..)
    , DisplayAction(..)
    , DocumentsAction(..)
    , EditorAction(..)
    , ExtensionAction(..)
    , PaletteAction(..)
    , OfflineSyncAction(..)
    , PrefsSyncAction(..)
    , VersionInfoAction(..)
    , ExportModalAction(..)
    , AccountSettingsAction(..)
    , MacroAction(..)
    , BackupZipAction(..)
    , RevisionDiffAction(..)
    , DraftCenterMergeAction(..)
    , ActionEffects(..)
    , classifyAction
    , SessionSeq(..)
    , initialSessionSeq
    , nextSessionSeq
    , mkSessionSeq
    , ReqSeq(..)
    , initialReqSeq
    , nextReqSeq
    , mkReqSeq
    , JsHandle(..)
    , mkJsHandle
    , BulkStreamTag
    , ZipStreamTag
    , ZipReaderTag
    , ImportSessionTag
    , BulkExportTag
    , ZipExportTag
    , BackupRestoreTag
    , RestoreExistingTag
    , MultiImportTag
    , BulkTrashTag
    , NoticeTag
    , VersionFetchTag
    , SessionsFetchTag
    , ShareFetchTag
    , PublicShareFetchTag
    , DocsListTag
    , ListSearchDebounceTag
    , DocRefreshTag
    , SyncRetryTag
    , MergeTag
    , TemplatesFetchTag
    , BacklinksTag
    , RevisionListTag
    , RevisionDetailTag
    , RevisionCompareTag
    , PreviewDebounceTag
    , WritingStatsDebounceTag
    , IdleAutoSaveTag
    , UserPrefsMutationTag
    , WikiLinkLookupTag
    , QuickSwitcherReqTag
    , QuickSwitcherDebTag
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
    , LifecycleAction(..)
    , AuthAction(..)
    , DisplayAction(..)
    , DocumentsAction(..)
    , EditorAction(..)
    , ExtensionAction(..)
    , PaletteAction(..)
    , OfflineSyncAction(..)
    , PrefsSyncAction(..)
    , ShortcutEditorOp(..)
    , BulkOrganizeAction(..)
    , TemplateAction(..)
    , ShareAction(..)
    , VersionInfoAction(..)
    , ExportModalAction(..)
    , AccountSettingsAction(..)
    , MacroAction(..)
    , BackupZipAction(..)
    , RevisionDiffAction(..)
    , DraftCenterMergeAction(..)
    , ActionEffects(..)
    , classifyAction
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
import           TamaTsuzura.Client.Ids
    ( SessionSeq(..)
    , initialSessionSeq
    , nextSessionSeq
    , mkSessionSeq
    , ReqSeq(..)
    , initialReqSeq
    , nextReqSeq
    , mkReqSeq
    , JsHandle(..)
    , mkJsHandle
    , BulkStreamTag
    , ZipStreamTag
    , ZipReaderTag
    , ImportSessionTag
    , BulkExportTag
    , ZipExportTag
    , BackupRestoreTag
    , RestoreExistingTag
    , MultiImportTag
    , BulkTrashTag
    , NoticeTag
    , VersionFetchTag
    , SessionsFetchTag
    , ShareFetchTag
    , PublicShareFetchTag
    , DocsListTag
    , ListSearchDebounceTag
    , DocRefreshTag
    , SyncRetryTag
    , MergeTag
    , TemplatesFetchTag
    , BacklinksTag
    , RevisionListTag
    , RevisionDetailTag
    , RevisionCompareTag
    , PreviewDebounceTag
    , WritingStatsDebounceTag
    , IdleAutoSaveTag
    , UserPrefsMutationTag
    , WikiLinkLookupTag
    , QuickSwitcherReqTag
    , QuickSwitcherDebTag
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
    , BulkOrganizeState(..)
    , emptyBulkOrganizeState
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
    , BulkExportOnlineStage(..)
    , BulkExportOnlineJob(..)
    , BulkExportOfflineStage(..)
    , BulkExportOfflineJob(..)
    , ZipExportOnlineStage(..)
    , ZipExportOnlineJob(..)
    , ZipExportOfflineStage(..)
    , ZipExportOfflineJob(..)
    , RestoreSource(..)
    , RestoreJobState(..)
    , MultiImportJobState(..)
    , BulkTrashJobState(..)
    , ActiveBatchJob(..)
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
                                , previewDebounceSeq      = nextReqSeq s.previewCache.previewDebounceSeq
                                }
                            , writingStats = s.writingStats
                                { writingStatsDebounceSeq = nextReqSeq s.writingStats.writingStatsDebounceSeq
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
                isNoOpAuthOrRefreshAction (AuthAct SubmitAuthForm) = True
                isNoOpAuthOrRefreshAction (AuthAct RefreshAll)     = True
                isNoOpAuthOrRefreshAction _                        = False
            when (mayChangeSelectedDocument action && docMetaChanged) $
                modify (\ s -> s { selectedRefreshSeq = nextReqSeq s.selectedRefreshSeq })
            when (hasActiveDoc && not (isNoOpAuthOrRefreshAction action)
                    && (mayAffectPreview action || isDraftDiffRefreshAction action || docMetaChanged)) $
                modify (\ s -> s { viewCache = s.viewCache { vcDraftBodySeq = s.viewCache.vcDraftBodySeq + 1 } })
            let isUserLocalOrPrefsLoadAction :: Bool
                isUserLocalOrPrefsLoadAction = case action of
                    PrefsSyncAct UserExtensionPrefsLoaded{} -> True
                    PrefsSyncAct RecentDocIdsLoaded{}       -> True
                    PrefsSyncAct CachedTemplatesLoaded{}    -> True
                    _                                       -> False
            when (sameAuthSession
                    && not isUserLocalOrPrefsLoadAction
                    && stAfterDocCheck.quickPalette.recentDocIds /= st0.quickPalette.recentDocIds
                    && stAfterDocCheck.quickPalette.localRecentLoaded) $
                UpdatePrefs.persistLocalRecentDocIds env
            stAfter <- get
            case action of
                EditorAct (EditorEventReceived EvtBodyChanged{})
                    | (stAfter.editorViewMode == ModeSplit || (isJust stAfter.inspectorTab && stAfter.draft.format == FormatMarkdown))
                        && isJust stAfter.selectedDocument -> do
                        let nextSeq :: ReqSeq PreviewDebounceTag
                            nextSeq = nextReqSeq stAfter.previewCache.previewDebounceSeq
                        modify (\ s -> s { previewCache = s.previewCache { previewDebounceSeq = nextSeq } })
                        io $ do
                            env.delayMs splitPreviewDebounceMs
                            pure (EditorAct (FlushSplitPreview nextSeq))
                _ ->
                    when (mayAffectPreview action) (modify (syncPreviewSearchStatus Nothing . syncPreviewCache))
            case action of
                EditorAct (EditorEventReceived EvtBodyChanged{})
                    | not stAfter.writingStats.statsPopoverOpen
                        && isJust (currentDocWritingGoal stAfter)
                        && isJust stAfter.selectedDocument -> do
                        let nextStatsSeq :: ReqSeq WritingStatsDebounceTag
                            nextStatsSeq = nextReqSeq stAfter.writingStats.writingStatsDebounceSeq
                        modify (\ s -> s { writingStats = s.writingStats { writingStatsDebounceSeq = nextStatsSeq } })
                        io $ do
                            env.delayMs writingStatsDebounceMs
                            pure (EditorAct (FlushWritingStats nextStatsSeq))
                _ ->
                    when (mayAffectWritingStats action) (modify syncWritingStatsCache)
            stAfterIdle <- get
            if isIdleAutoSaveResetAction action
                then do
                    let nextIdleSeq :: ReqSeq IdleAutoSaveTag
                        nextIdleSeq = nextReqSeq stAfterIdle.draftCenter.idleAutoSaveSeq
                    modify (\ s -> s { draftCenter = s.draftCenter { idleAutoSaveSeq = nextIdleSeq } })
                    case (idleAutoSaveIntervalMs stAfterIdle.displaySettings.device.idleAutoSaveInterval, stAfterIdle.selectedDocument) of
                        (Just delayVal, Just doc)
                            | isJust (currentUserProfile stAfterIdle)
                                && not stAfterIdle.isLoggingOut
                                && not (isTrashed doc)
                                && isCurrentDocumentDirty stAfterIdle ->
                                io $ do
                                    env.delayMs delayVal
                                    pure (DisplayAct (IdleAutoSaveTimerFired stAfterIdle.authSessionSeq nextIdleSeq doc.id))
                        _ -> pure ()
                else when (fmap (.id) stAfterIdle.selectedDocument /= fmap (.id) st0.selectedDocument
                            || (isCurrentDocumentDirty st0 && not (isCurrentDocumentDirty stAfterIdle))) $
                    modify (\ s -> s { draftCenter = s.draftCenter { idleAutoSaveSeq = nextReqSeq s.draftCenter.idleAutoSaveSeq } })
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

-- | すべての 'ClientAction' を各ドメイン更新モジュールへ網羅的に振り分ける内部ディスパッチャ (M79 RF-CLH-05)。
updateClientCore :: ClientEnv -> ClientAction -> Effect () () ClientState ClientAction
updateClientCore env action = case action of
    LifecycleAct sub ->
        handleLifecycleAction env sub
    AuthAct sub ->
        UpdateAuth.handleAuthAction env sub
    DisplayAct sub ->
        UpdateDisplay.handleDisplayAction env sub
    DocumentsAct sub ->
        UpdateDocs.handleDocumentsAction env sub
    EditorAct sub ->
        UpdateEditor.handleEditorAction dispatch env sub
    ExtensionAct sub ->
        UpdateEditor.handleExtensionAction env sub
    PaletteAct sub ->
        UpdateEditor.handlePaletteAction dispatch env sub
    OfflineSyncAct sub ->
        UpdateOffline.handleOfflineSyncAction env sub
    PrefsSyncAct sub ->
        UpdatePrefs.handlePrefsSyncAction env sub
    ShortcutEditorAct sub ->
        UpdateDisplay.handleShortcutEditorAct env sub
    BulkOrganizeAct sub ->
        UpdateDocs.handleBulkOrganizeAction env sub
    TemplateAct sub ->
        UpdateTemplates.handleTemplateAction env sub
    ShareAct sub ->
        UpdateShare.handleShareAction env sub
    VersionInfoAct sub ->
        UpdateDisplay.handleVersionInfoAction env sub
    ExportModalAct sub ->
        UpdateBackup.handleExportModalAction env sub
    AccountSettingsAct sub ->
        UpdateAuth.handleAccountSettingsAction env sub
    MacroAct sub ->
        UpdateEditor.handleMacroAction env sub
    BackupZipAct sub ->
        UpdateBackup.handleBackupZipAction env sub
    RevisionDiffAct sub ->
        UpdateRevisions.handleRevisionDiffAction env sub
    DraftCenterMergeAct (DraftCenterOpenDocument a1) -> do
        UpdateOffline.handleCloseDraftCenter
        UpdateDocs.handleRequestOpenDocument env a1
    DraftCenterMergeAct sub ->
        UpdateOffline.handleDraftCenterMergeAction env sub
    PendingBodySynced a1 a2 ->
        UpdateEditor.handlePendingBodySynced dispatch env a1 a2
  where
    dispatch :: UpdateEditor.UpdateDispatch
    dispatch = UpdateEditor.UpdateDispatch
        { runAction     = updateClient env
        , runActionCore = updateClientCore env
        }

-- | 起動・ルーティング・ビューポート・可視性・PWA・SWR・ワークスペースブートストラップのサブアクションを振り分ける。
handleLifecycleAction :: ClientEnv -> LifecycleAction -> Effect () () ClientState ClientAction
handleLifecycleAction env action = case action of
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
    TabBecameVisible ->
        UpdateAuth.handleTabBecameVisible env
    TabBecameHidden ->
        UpdateAuth.handleTabBecameHidden env
    PwaStandaloneDetected a1 ->
        UpdateAuth.handlePwaStandaloneDetected a1
    PwaRestoreTargetLoaded a1 a2 ->
        UpdateAuth.handlePwaRestoreTargetLoaded env a1 a2
    BootCachedAuthScrubChecked a1 a2 a3 ->
        UpdateAuth.handleBootCachedAuthScrubChecked env a1 a2 a3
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
    WorkspaceBootstrapLoaded a1 a2 a3 a4 a5 a6 a7 a8 ->
        handleWorkspaceBootstrapLoaded env a1 a2 a3 a4 a5 a6 a7 a8

-- | @GET /api/workspace/bootstrap@ の統合応答を受信し、要求した各セクションを既存の個別ハンドラへ
-- 同期反映する (M77 RF-API-04)。旧サーバ (404) のみ個別 API 呼び出しへフォールバックする。
handleWorkspaceBootstrapLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq DocsListTag
    -> ReqSeq TemplatesFetchTag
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
    -> SessionSeq
    -> ReqSeq DocsListTag
    -> ReqSeq TemplatesFetchTag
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
            in  DocumentsAct . DocumentsLoaded authSeq listSeq <$> listDocuments api query
    when (Set.member BootstrapTags sections) $
        UpdateCore.withAuthedApi env $ \ api ->
            DocumentsAct . TagsLoaded authSeq statusFilter <$> listTagsWithStatus api statusFilter
    when (Set.member BootstrapFolders sections) $
        UpdateCore.withAuthedApi env $ \ api ->
            DocumentsAct . FoldersLoaded authSeq statusFilter <$> listFoldersWithStatus api statusFilter
    when (Set.member BootstrapTemplates sections) $
        UpdateCore.withAuthedApi env (fmap (TemplateAct . TemplatesLoaded authSeq tplSeq) . listTemplates)
    when (Set.member BootstrapPreferences sections) $
        UpdateCore.withAuthedApi env (fmap (PrefsSyncAct . ServerUserPreferencesLoaded authSeq uid) . fetchUserPreferences)
    when (Set.member BootstrapCursors sections) $
        UpdateCore.withAuthedApi env (fmap (PrefsSyncAct . ServerCursorPositionsLoaded authSeq uid) . fetchUserCursorPositions)
    when (Set.member BootstrapStorageUsage sections) $
        UpdateCore.withAuthedApi env $ \ api -> do
            ts <- env.getCurrentUtcTime
            AccountSettingsAct . StorageUsageLoaded authSeq ts <$> fetchStorageUsage api

dispatchBootstrapError ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq DocsListTag
    -> ReqSeq TemplatesFetchTag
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
        { mount = Just (LifecycleAct Initialize)
        , subs  =
            [ editorEventsSub (EditorAct . EditorEventReceived)
            , draftStorageEventsSub (OfflineSyncAct . DraftStorageEventReceived)
            , networkStatusSub (OfflineSyncAct . NetworkStatusChanged)
            , tabSyncEventsSub (OfflineSyncAct . TabEventReceived)
            , tabVisibleSub (LifecycleAct TabBecameVisible)
            , tabHiddenSub (LifecycleAct TabBecameHidden)
            , viewportNarrowSub (LifecycleAct . ViewportNarrowChanged)
            , viewportCompactSub (LifecycleAct . ViewportCompactChanged)
            , coarsePointerSub (LifecycleAct . CoarsePointerChanged)
            , popStateSub (LifecycleAct . BrowserPopState)
            , Ffi.noticeEventsSub (DisplayAct . NoticeAutoDismissExpired . mkReqSeq)
            , fileDropSub (BackupZipAct . FileDropped)
            ]
        }

-- | オプトインのアイドル自動保存タイマーをリセット・再予約すべき編集系アクションか判定する (M68 Phase 2)。
isIdleAutoSaveResetAction :: ClientAction -> Bool
isIdleAutoSaveResetAction (EditorAct (EditorEventReceived EvtBodyChanged{})) = True
isIdleAutoSaveResetAction (EditorAct (EditorEventReceived EvtBodyDirty{}))   = True
isIdleAutoSaveResetAction (DocumentsAct UpdateDraftTitle{})                  = True
isIdleAutoSaveResetAction (DocumentsAct UpdateDraftFormat{})                 = True
isIdleAutoSaveResetAction (DocumentsAct UpdateDraftFolder{})                 = True
isIdleAutoSaveResetAction (DocumentsAct SelectDraftFolderSuggestion{})       = True
isIdleAutoSaveResetAction (DocumentsAct UpdateDraftTags{})                   = True
isIdleAutoSaveResetAction (DocumentsAct ToggleDraftTagSuggestion{})          = True
isIdleAutoSaveResetAction (EditorAct TogglePreviewTaskCheckbox{})            = True
isIdleAutoSaveResetAction (ExtensionAct RunExtensionCommand{})               = True
isIdleAutoSaveResetAction (ExtensionAct ConfirmExtensionParamPrompt)         = True
isIdleAutoSaveResetAction (ExtensionAct ApplyDiagnosticQuickFix{})           = True
isIdleAutoSaveResetAction (ExtensionAct ApplyAllDiagnosticQuickFixes)        = True
isIdleAutoSaveResetAction (OfflineSyncAct ApplyStaleDraft)                   = True
isIdleAutoSaveResetAction _                                                  = False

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
