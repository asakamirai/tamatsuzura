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
    , PriorSessionAuth(..)
    , WorkspaceAuthMode(..)
    , DeviceState(..)
    , WsListState(..)
    , WsOrganizeState(..)
    , WsEditorState(..)
    , WsDraftState(..)
    , WsCacheState(..)
    , WsSyncState(..)
    , WsCursorState(..)
    , WsUiState(..)
    , WsToolsState(..)
    , WsTransferState(..)
    , WsAccountState(..)
    , WorkspaceState(..)
    , SessionState(..)
    , authModeSession
    , authModeUserProfile
    , authModeUserId
    , authModeIsSwrPending
    , authModeIsSwrUnconfirmed
    , authModeSwrDocId
    , currentAuthSession
    , currentUserProfile
    , currentUserId
    , workspaceMaybe
    , workspaceModeMaybe
    , workspaceWithMode
    , withWorkspaceOr
    , modifyDevice
    , modifyWorkspace
    , modifyWorkspaceWithDevice
    , modifyWorkspaceMode
    , publicShareViewMaybe
    , authFormMaybe
    , isBootingSession
    , isUnauthenticatedSession
    , isWorkspaceSession
    , isPublicShareSession
    , toPriorSessionAuth
    , advanceResetCountersFrom
    , freshWorkspaceState
    , openSettingsModalTab
    , toggleHeaderMenuState
    , MobilePane(..)
    , EditorViewMode(..)
    , PendingNavigation(..)
    , FilterState(..)
    , defaultFilterState
    , filterSelectedTags
    , filterTagFilterMode
    , filterUntaggedOnly
    , mkTagFilterFromList
    , selectedFirstTag
    , filterStateToTagFilter
    , filterStateToOfflineFilter
    , selectedFolderPath
    , filterStateToFolderFilter
    , filterStateToSavedSearch
    , applySavedSearchToFilterState
    , doesFilterMatchSavedSearch
    , ActiveSaveOp(..)
    , mkActiveSaveOp
    , isSavingDocId
    , ActiveMenu(..)
    , isMenuOpen
    , openDocRowMenuMaybe
    , isStatsPopoverOpen
    , isOverflowMenuOpen
    , closeOverflowMenusOnly
    , closeAllMenus
    , ConfirmDialog(..)
    , pendingNavigationMaybe
    , confirmSoftDeleteMaybe
    , confirmPermanentDeleteMaybe
    , confirmRestoreRevMaybe
    , isConfirmEmptyTrashOpen
    , isConfirmBulkPermanentDeleteOpen
    , isConfirmRestoreRevision
    , isConfirmPendingNav
    , clearConfirmIf
    , clearConfirmForDocIds
    , clearBulkConfirmIfEmpty
    , ActiveModal(..)
    , PruneRevisionsSource(..)
    , PruneRevisionsMode(..)
    , PruneRevisionsModalState(..)
    , settingsModalTabMaybe
    , conflictMergeMaybe
    , extParamPromptMaybe
    , pruneRevisionsModalMaybe
    , isBackupModalOpen
    , isDiffModalOpen
    , isMacroManagerModalOpen
    , isCommandPaletteOpen
    , isExportModalOpen
    , isTemplateModalOpen
    , isShareModalOpen
    , isDraftCenterOpen
    , isBlockingActiveModal
    , isSettingsModal
    , isConflictMergeModal
    , isExtParamPromptModal
    , closeModalIf
    , closeDiffBeforeSaveModal
    , closeDocumentShareModal
    , mapConflictMergeModal
    , mapExtParamPromptModal
    , mapPruneRevisionsModal
    , ActiveEditor(..)
    , mkActiveEditor
    , mkCleanActiveEditor
    , selectedDocumentMaybe
    , selectedDocId
    , activeDraftOrEmpty
    , activeEditorStatsOrEmpty
    , isActiveBodyDirty
    , isActiveMetaDirty
    , hasPendingBody
    , canEditorUndo
    , canEditorRedo
    , mapActiveEditor
    , setActiveDraft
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
    , setSearchPanelOpen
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
    , ShortcutEditorAction(..)
    , emptyShortcutEditorState
    , MacroUiState(..)
    , emptyMacroUiState
    , BackupRestoreReport(..)
    , BackupZipModalState(..)
    , initialBackupZipModalState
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
    , BacklinksData(..)
    , BacklinksState(..)
    , emptyBacklinksState
    , resetBacklinksState
    , ShareExpiryPreset(..)
    , DocumentShareModalState(..)
    , emptyDocumentShareModalState
    , resetDocumentShareModalState
    , PublicPasscodeGate(..)
    , emptyPublicPasscodeGate
    , PublicSharePhase(..)
    , PublicShareViewState(..)
    , initialPublicShareViewState
    , notFoundPublicShareViewState
    , publicShareDocumentMaybe
    , ShareAction(..)
    , PreviewCacheState(..)
    , emptyPreviewCacheState
    , OutlineEntry(..)
    , OutlineState(..)
    , emptyOutlineState
    , SecretText(..)
    , mkSecretText
    , emptySecretText
    , isSecretEmpty
    , AsyncData(..)
    , isAsyncLoading
    , asyncReadyMaybe
    , asyncFreshMaybe
    , asyncErrorMaybe
    , hasAsyncLoadedOnce
    , startAsyncLoad
    , failAsyncLoad
    , clearAsyncError
    , finishAsyncMutation
    , mapAsyncReady
    , LruCache(..)
    , emptyLruCache
    , lruLookup
    , lruMember
    , lruResize
    , lruSize
    , lruNull
    , lruKeys
    , lruElems
    , lruToList
    , lruInsert
    , lruInsertWithTieBreaker
    , lruTouch
    , lruAdjust
    , lruDelete
    , lruWithoutKeys
    , lruFilter
    , lruUnionMissing
    , lruFromMap
    , SyncLockState(..)
    , isSyncLockHeld
    , isSyncLockAcquiring
    , shouldRetrySyncAfterLockFail
    , BridgeSyncState(..)
    , emptyBridgeSyncState
    , BulkExportState(..)
    , emptyBulkExportState
    , BulkTrashState(..)
    , emptyBulkTrashState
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
    , WritingStatsState(..)
    , emptyWritingStatsState
    , setWritingGoals
    , PrefsSyncState(..)
    , emptyPrefsSyncState
    , RoutingState(..)
    , initialRoutingState
    , resetRoutingTransientState
    , SessionResetCounters(..)
    , initialSessionResetCounters
    , SyncBootPendingEffects(..)
    , WorkspaceLoadState(..)
    , initialWorkspaceLoadState
    , resetWorkspaceLoadForSession
    , SavedSearchState(..)
    , emptySavedSearchState
    , setSavedSearches
    , QuickPaletteState(..)
    , emptyQuickPaletteState
    , setRecentDocIds
    , ExtensionRuntimeState(..)
    , initialExtensionRuntimeState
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
    , DocStorageUsageTag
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
    , RevisionPruneTag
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
    , lookupClampedCursorRecord
    , lookupClampedCursorPosition
    , currentDocWritingGoal
    , syncWritingStatsCache
    , buildListQueryFromFilter
    , hasActiveFilters
    , buildEditorSyncPayload
    , buildEditorSyncPayloadForOpen
    , buildEditorSyncPayloadForOpenWithResume
    , buildShortcutSyncPayload
    , buildSessionUiSyncPayload
    , sessionListUiToFilterContext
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
    , buildSyncBootClientState
    , resolveInitialClientState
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
    , EscapeResolution(..)
    , resolveEscapeModalAction
    , resolveEscapeAction
    , resolveCloseWatcherAction
    , resolveMergeShortcutAction
    , buildUiKeyContext
      -- * Miso MVU 更新ロジック
    , updateClient
    , mkClientComponent
    , mkClientComponentWithInitialState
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
    , UiKeyContext(..)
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
    , pageFreezeSub
    , tabHiddenSub
    , tabSyncEventsSub
    , tabVisibleSub
    , viewportCompactSub
    , viewportNarrowSub
    )
import           TamaTsuzura.Client.Routing
    ( BrowserRouter(..)
    , launchQueueSub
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
    , ShortcutEditorAction(..)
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
    , EscapeResolution(..)
    , resolveEscapeModalAction
    , resolveEscapeAction
    , resolveCloseWatcherAction
    , resolveMergeShortcutAction
    , buildUiKeyContext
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
    , DocStorageUsageTag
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
    , RevisionPruneTag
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
    , PriorSessionAuth(..)
    , WorkspaceAuthMode(..)
    , DeviceState(..)
    , WsListState(..)
    , WsOrganizeState(..)
    , WsEditorState(..)
    , WsDraftState(..)
    , WsCacheState(..)
    , WsSyncState(..)
    , WsCursorState(..)
    , WsUiState(..)
    , WsToolsState(..)
    , WsTransferState(..)
    , WsAccountState(..)
    , WorkspaceState(..)
    , SessionState(..)
    , authModeSession
    , authModeUserProfile
    , authModeUserId
    , authModeIsSwrPending
    , authModeIsSwrUnconfirmed
    , authModeSwrDocId
    , currentAuthSession
    , currentUserProfile
    , currentUserId
    , workspaceMaybe
    , workspaceModeMaybe
    , workspaceWithMode
    , withWorkspaceOr
    , modifyDevice
    , modifyWorkspace
    , modifyWorkspaceWithDevice
    , modifyWorkspaceMode
    , publicShareViewMaybe
    , authFormMaybe
    , isBootingSession
    , isUnauthenticatedSession
    , isWorkspaceSession
    , isPublicShareSession
    , toPriorSessionAuth
    , advanceResetCountersFrom
    , freshWorkspaceState
    , openSettingsModalTab
    , toggleHeaderMenuState
    , MobilePane(..)
    , EditorViewMode(..)
    , PendingNavigation(..)
    , FilterState(..)
    , defaultFilterState
    , filterSelectedTags
    , filterTagFilterMode
    , filterUntaggedOnly
    , mkTagFilterFromList
    , selectedFirstTag
    , filterStateToTagFilter
    , filterStateToOfflineFilter
    , selectedFolderPath
    , filterStateToFolderFilter
    , filterStateToSavedSearch
    , applySavedSearchToFilterState
    , doesFilterMatchSavedSearch
    , ActiveSaveOp(..)
    , mkActiveSaveOp
    , isSavingDocId
    , ActiveMenu(..)
    , isMenuOpen
    , openDocRowMenuMaybe
    , isStatsPopoverOpen
    , isOverflowMenuOpen
    , closeOverflowMenusOnly
    , closeAllMenus
    , ConfirmDialog(..)
    , pendingNavigationMaybe
    , confirmSoftDeleteMaybe
    , confirmPermanentDeleteMaybe
    , confirmRestoreRevMaybe
    , isConfirmEmptyTrashOpen
    , isConfirmBulkPermanentDeleteOpen
    , isConfirmRestoreRevision
    , isConfirmPendingNav
    , clearConfirmIf
    , clearConfirmForDocIds
    , clearBulkConfirmIfEmpty
    , ActiveModal(..)
    , PruneRevisionsSource(..)
    , PruneRevisionsMode(..)
    , PruneRevisionsModalState(..)
    , settingsModalTabMaybe
    , conflictMergeMaybe
    , extParamPromptMaybe
    , pruneRevisionsModalMaybe
    , isBackupModalOpen
    , isDiffModalOpen
    , isMacroManagerModalOpen
    , isCommandPaletteOpen
    , isExportModalOpen
    , isTemplateModalOpen
    , isShareModalOpen
    , isDraftCenterOpen
    , isBlockingActiveModal
    , isSettingsModal
    , isConflictMergeModal
    , isExtParamPromptModal
    , closeModalIf
    , closeDiffBeforeSaveModal
    , closeDocumentShareModal
    , mapConflictMergeModal
    , mapExtParamPromptModal
    , mapPruneRevisionsModal
    , ActiveEditor(..)
    , mkActiveEditor
    , selectedDocumentMaybe
    , selectedDocId
    , activeDraftOrEmpty
    , activeEditorStatsOrEmpty
    , isActiveBodyDirty
    , isActiveMetaDirty
    , hasPendingBody
    , canEditorUndo
    , canEditorRedo
    , mapActiveEditor
    , setActiveDraft
    , PendingSearchJump(..)
    , EditorDraft(..)
    , emptyEditorDraft
    , DraftReconcileResult(..)
    , SearchPanelState(..)
    , emptySearchPanelState
    , setSearchPanelOpen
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
    , BacklinksData(..)
    , BacklinksState(..)
    , emptyBacklinksState
    , resetBacklinksState
    , ShareExpiryPreset(..)
    , DocumentShareModalState(..)
    , emptyDocumentShareModalState
    , resetDocumentShareModalState
    , PublicPasscodeGate(..)
    , emptyPublicPasscodeGate
    , PublicSharePhase(..)
    , PublicShareViewState(..)
    , initialPublicShareViewState
    , notFoundPublicShareViewState
    , publicShareDocumentMaybe
    , PreviewCacheState(..)
    , emptyPreviewCacheState
    , OutlineEntry(..)
    , OutlineState(..)
    , emptyOutlineState
    , SecretText(..)
    , mkSecretText
    , emptySecretText
    , isSecretEmpty
    , AsyncData(..)
    , isAsyncLoading
    , asyncReadyMaybe
    , asyncFreshMaybe
    , asyncErrorMaybe
    , hasAsyncLoadedOnce
    , startAsyncLoad
    , failAsyncLoad
    , clearAsyncError
    , finishAsyncMutation
    , mapAsyncReady
    , LruCache(..)
    , emptyLruCache
    , lruLookup
    , lruMember
    , lruResize
    , lruSize
    , lruNull
    , lruKeys
    , lruElems
    , lruToList
    , lruInsert
    , lruInsertWithTieBreaker
    , lruTouch
    , lruAdjust
    , lruDelete
    , lruWithoutKeys
    , lruFilter
    , lruUnionMissing
    , lruFromMap
    , SyncLockState(..)
    , isSyncLockHeld
    , isSyncLockAcquiring
    , shouldRetrySyncAfterLockFail
    , BridgeSyncState(..)
    , emptyBridgeSyncState
    , BulkExportState(..)
    , emptyBulkExportState
    , BulkTrashState(..)
    , emptyBulkTrashState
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
    , WritingStatsState(..)
    , emptyWritingStatsState
    , setWritingGoals
    , PrefsSyncState(..)
    , emptyPrefsSyncState
    , RoutingState(..)
    , initialRoutingState
    , resetRoutingTransientState
    , SessionResetCounters(..)
    , initialSessionResetCounters
    , SyncBootPendingEffects(..)
    , WorkspaceLoadState(..)
    , initialWorkspaceLoadState
    , resetWorkspaceLoadForSession
    , SavedSearchState(..)
    , emptySavedSearchState
    , setSavedSearches
    , QuickPaletteState(..)
    , emptyQuickPaletteState
    , setRecentDocIds
    , ExtensionRuntimeState(..)
    , initialExtensionRuntimeState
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
    , mkCleanActiveEditor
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
    , lookupClampedCursorRecord
    , lookupClampedCursorPosition
    , buildEditorSyncPayload
    , buildEditorSyncPayloadForOpen
    , buildEditorSyncPayloadForOpenWithResume
    , buildShortcutSyncPayload
    , buildSessionUiSyncPayload
    , sessionListUiToFilterContext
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
import           TamaTsuzura.Client.Update.Swr
    ( buildSyncBootClientState
    , resolveInitialClientState
    )
import qualified TamaTsuzura.Client.Update.Templates    as UpdateTemplates

-- | Miso の MVU 更新関数。純粋な状態更新・認証状態管理・API 呼び出し・CodeMirror 6 コマンド送出を調停し、
-- 遷移後の状態に応じてブラウザの @beforeunload@ 離脱確認ガード・ドラフト/カーソル回収文脈・
-- タブタイトル (@document.title@) を自動同期する。
updateClient :: ClientEnv -> ClientAction -> Effect () () ClientState ClientAction
updateClient rawEnv action = do
    st0 <- get
    case action of
        EditorAct (EditorEventReceived (EvtEscapePressed toastFocused inSearchContext plainEscape)) ->
            case resolveEscapeAction toastFocused inSearchContext plainEscape st0 of
                Just (EscapeDispatch delegated) -> updateClient rawEnv delegated
                _                               -> runUpdateClient rawEnv st0 action
        EditorAct (EditorEventReceived EvtCloseWatcherTriggered) ->
            case resolveCloseWatcherAction st0 of
                Just (EscapeDispatch delegated) -> updateClient rawEnv delegated
                _                               -> runUpdateClient rawEnv st0 action
        EditorAct (EditorEventReceived (EvtMergeShortcut key)) ->
            for_ (resolveMergeShortcutAction key st0) (updateClient rawEnv)
        _ ->
            runUpdateClient rawEnv st0 action

runUpdateClient :: ClientEnv -> ClientState -> ClientAction -> Effect () () ClientState ClientAction
runUpdateClient rawEnv st0 action = do
    let env :: ClientEnv
        env = rawEnv { messages = resolveStateMessages st0 }

        prevLocale :: ResolvedLocale
        prevLocale = resolveStateLocale st0
    if hasPendingBody st0 && requiresPendingBodyFlush action
        then io (PendingBodySynced action <$> env.consumePendingBody)
        else do
            updateClientCore env action
            when (shouldCloseOverflowMenus action) $
                modify closeOverflowMenusOnly
            postHookDocumentTransition env st0 action
            postHookPreviewAndStatsDebounce env action
            postHookIdleAutoSave env st0 action
    postHookUiInvariantsAndShortcuts env st0
    postHookBridgeAndViewCacheSync env st0 prevLocale action

postHookDocumentTransition ::
       ClientEnv
    -> ClientState
    -> ClientAction
    -> Effect () () ClientState ClientAction
postHookDocumentTransition env st0 action = do
    stAfterDocCheck <- get
    let docChangedOrLeft :: Bool
        docChangedOrLeft =
            selectedDocId stAfterDocCheck /= selectedDocId st0
                || maybe False isTrashed (selectedDocumentMaybe stAfterDocCheck)
                || (isEditorPaneVisible st0 && not (isEditorPaneVisible stAfterDocCheck))

        enteredPreview :: Bool
        enteredPreview =
            fmap (.editor.editorViewMode) (workspaceMaybe st0) /= Just ModePreview
                && fmap (.editor.editorViewMode) (workspaceMaybe stAfterDocCheck) == Just ModePreview

        sameAuthSession :: Bool
        sameAuthSession = st0.device.authSessionSeq == stAfterDocCheck.device.authSessionSeq
    when (selectedDocId stAfterDocCheck /= selectedDocId st0
            || maybe False isTrashed (selectedDocumentMaybe stAfterDocCheck)) $ do
        modify $ \ s ->
            if isShareModalOpen s
                then closeDocumentShareModal s
                else s
    when (selectedDocId stAfterDocCheck /= selectedDocId st0) $ do
        when (isNothing (publicShareViewMaybe stAfterDocCheck) && not (isSwrPending stAfterDocCheck)) $
            for_ (currentUserId stAfterDocCheck) $ \ uid ->
                for_ (selectedDocumentMaybe stAfterDocCheck) $ \ selDoc ->
                    unless (isTrashed selDoc) $
                        io_ (env.offlineStore.savePwaLastOpenedDoc (toText stAfterDocCheck.device.routing.appBasePath) uid selDoc.id)
        modify $ \ s ->
            let nextGoalTxt :: Text
                nextGoalTxt = maybe "" (Txt.pack . show) (currentDocWritingGoal s)
            in  syncPreviewSearchStatus Nothing $
                    modifyWorkspace
                        (\ ws -> ws
                            { editor = ws.editor
                                { previewCache = ws.editor.previewCache
                                    { previewRenderLimit      = defaultPreviewRenderLimit
                                    , previewDebounceSeq      = nextReqSeq ws.editor.previewCache.previewDebounceSeq
                                    }
                                , writingStats = ws.editor.writingStats
                                    { writingStatsDebounceSeq = nextReqSeq ws.editor.writingStats.writingStatsDebounceSeq
                                    , goalInput               = nextGoalTxt
                                    , goalInputError          = Nothing
                                    }
                                }
                            , drafts = ws.drafts { backlinksState = resetBacklinksState ws.drafts.backlinksState }
                            , ui     = ws.ui { activeMenu = if ws.ui.activeMenu == Just MenuWritingStats then Nothing else ws.ui.activeMenu }
                            }
                        )
                        s
        when (isInspectorTabOpen InspectorOrganize stAfterDocCheck) $
            for_ (selectedDocumentMaybe stAfterDocCheck) (UpdateCore.requestDocumentBacklinks env)
    when ( ( not (isEditorPaneVisible stAfterDocCheck)
                || withWorkspaceOr False (\ ws -> isJust ws.ui.activeModal || isJust ws.ui.activeConfirm) stAfterDocCheck
           )
           && isStatsPopoverOpen stAfterDocCheck
         ) $
        modify closeAllMenus
    when (sameAuthSession && (docChangedOrLeft || enteredPreview)) $
        for_ (workspaceMaybe stAfterDocCheck) $ \ wsAfter -> do
            when wsAfter.tools.macroUiState.recording $ do
                UpdateCore.modifyWorkspaceM (\ ws -> ws { tools = ws.tools { macroUiState = ws.tools.macroUiState { recording = False, stepCount = 0 } } })
                io_ (env.sendEditorCmd CmdMacroStopRecording)
            when (isJust wsAfter.tools.macroUiState.activeReplayId) $ do
                UpdateCore.modifyWorkspaceM (\ ws -> ws { tools = ws.tools { macroUiState = ws.tools.macroUiState { activeReplayId = Nothing } } })
                io_ (env.sendEditorCmd CmdMacroCancelReplay)
    let docMetaChanged :: Bool
        docMetaChanged =
            not (sameSelectedDocumentLightweight (selectedDocumentMaybe stAfterDocCheck) (selectedDocumentMaybe st0))

        hasActiveDoc :: Bool
        hasActiveDoc =
            isJust (selectedDocumentMaybe st0) || isJust (selectedDocumentMaybe stAfterDocCheck)

        isDraftDiffRefreshAction :: ClientAction -> Bool
        isDraftDiffRefreshAction (RevisionDiffAct RefreshRevisionDraftDiff) = True
        isDraftDiffRefreshAction _                                          = False

        isNoOpAuthOrRefreshAction :: ClientAction -> Bool
        isNoOpAuthOrRefreshAction (AuthAct SubmitAuthForm)          = True
        isNoOpAuthOrRefreshAction (AuthAct RefreshAll)              = True
        isNoOpAuthOrRefreshAction (LifecycleAct TabBecameVisible)   = True
        isNoOpAuthOrRefreshAction _                                 = False
    when (mayChangeSelectedDocument action && docMetaChanged) $
        UpdateCore.modifyWorkspaceM (\ ws -> ws { editor = ws.editor { selectedRefreshSeq = nextReqSeq ws.editor.selectedRefreshSeq } })
    when (hasActiveDoc && not (isNoOpAuthOrRefreshAction action)
            && (mayAffectPreview action || isDraftDiffRefreshAction action || docMetaChanged)) $
        UpdateCore.modifyWorkspaceM (\ ws -> ws { account = ws.account { viewCache = ws.account.viewCache { vcDraftBodySeq = ws.account.viewCache.vcDraftBodySeq + 1 } } })
    let isUserLocalOrPrefsLoadAction :: Bool
        isUserLocalOrPrefsLoadAction = case action of
            PrefsSyncAct UserExtensionPrefsLoaded{} -> True
            PrefsSyncAct RecentDocIdsLoaded{}       -> True
            PrefsSyncAct CachedTemplatesLoaded{}    -> True
            _                                       -> False
    when (sameAuthSession
            && not isUserLocalOrPrefsLoadAction
            && fmap (.tools.quickPalette.recentDocIds) (workspaceMaybe stAfterDocCheck) /= fmap (.tools.quickPalette.recentDocIds) (workspaceMaybe st0)
            && withWorkspaceOr False (.tools.quickPalette.localRecentLoaded) stAfterDocCheck) $
        UpdatePrefs.persistLocalRecentDocIds env

postHookPreviewAndStatsDebounce ::
       ClientEnv
    -> ClientAction
    -> Effect () () ClientState ClientAction
postHookPreviewAndStatsDebounce env action = do
    stAfter <- get
    case (action, workspaceMaybe stAfter) of
        (EditorAct (EditorEventReceived EvtBodyChanged{}), Just wsAfter)
            | Just edAfter <- wsAfter.editor.activeEditor
            , wsAfter.editor.editorViewMode == ModeSplit || (isJust wsAfter.ui.inspectorTab && edAfter.draft.format == FormatMarkdown) -> do
                let nextSeq :: ReqSeq PreviewDebounceTag
                    nextSeq = nextReqSeq wsAfter.editor.previewCache.previewDebounceSeq
                UpdateCore.modifyWorkspaceM (\ ws -> ws { editor = ws.editor { previewCache = ws.editor.previewCache { previewDebounceSeq = nextSeq } } })
                io $ do
                    env.delayMs splitPreviewDebounceMs
                    pure (EditorAct (FlushSplitPreview nextSeq))
        _ ->
            when (mayAffectPreview action) (modify (syncPreviewSearchStatus Nothing . syncPreviewCache))
    case (action, workspaceMaybe stAfter) of
        (EditorAct (EditorEventReceived EvtBodyChanged{}), Just wsAfter)
            | not (isStatsPopoverOpen stAfter)
                && isJust (currentDocWritingGoal stAfter)
                && isJust wsAfter.editor.activeEditor -> do
                let nextStatsSeq :: ReqSeq WritingStatsDebounceTag
                    nextStatsSeq = nextReqSeq wsAfter.editor.writingStats.writingStatsDebounceSeq
                UpdateCore.modifyWorkspaceM (\ ws -> ws { editor = ws.editor { writingStats = ws.editor.writingStats { writingStatsDebounceSeq = nextStatsSeq } } })
                io $ do
                    env.delayMs writingStatsDebounceMs
                    pure (EditorAct (FlushWritingStats nextStatsSeq))
        _ ->
            when (mayAffectWritingStats action) (modify syncWritingStatsCache)

postHookIdleAutoSave ::
       ClientEnv
    -> ClientState
    -> ClientAction
    -> Effect () () ClientState ClientAction
postHookIdleAutoSave env st0 action = do
    stAfterIdle <- get
    if isIdleAutoSaveResetAction action
        then for_ (workspaceMaybe stAfterIdle) $ \ wsIdle -> do
            let nextIdleSeq :: ReqSeq IdleAutoSaveTag
                nextIdleSeq = nextReqSeq wsIdle.drafts.draftCenter.idleAutoSaveSeq
            UpdateCore.modifyWorkspaceM (\ ws -> ws { drafts = ws.drafts { draftCenter = ws.drafts.draftCenter { idleAutoSaveSeq = nextIdleSeq } } })
            case (idleAutoSaveIntervalMs stAfterIdle.device.displaySettings.device.idleAutoSaveInterval, selectedDocumentMaybe stAfterIdle) of
                (Just delayVal, Just doc)
                    | isJust (currentUserProfile stAfterIdle)
                        && not wsIdle.ui.isLoggingOut
                        && not (isTrashed doc)
                        && isCurrentDocumentDirty stAfterIdle ->
                        io $ do
                            env.delayMs delayVal
                            pure (DisplayAct (IdleAutoSaveTimerFired stAfterIdle.device.authSessionSeq nextIdleSeq doc.id))
                _ -> pure ()
        else when (selectedDocId stAfterIdle /= selectedDocId st0
                    || (isCurrentDocumentDirty st0 && not (isCurrentDocumentDirty stAfterIdle))) $
            UpdateCore.modifyWorkspaceM (\ ws -> ws { drafts = ws.drafts { draftCenter = ws.drafts.draftCenter { idleAutoSaveSeq = nextReqSeq ws.drafts.draftCenter.idleAutoSaveSeq } } })

postHookUiInvariantsAndShortcuts ::
       ClientEnv
    -> ClientState
    -> Effect () () ClientState ClientAction
postHookUiInvariantsAndShortcuts env st0 = do
    stFinal0 <- get
    when (withWorkspaceOr False (.ui.zenModeActive) stFinal0 && not (canToggleZenMode stFinal0)) $
        UpdateCore.modifyWorkspaceM (\ ws -> ws { ui = ws.ui { zenModeActive = False } })
    stAfterAutoZen <- get
    for_ (workspaceMaybe stAfterAutoZen) $ \ wsAutoZen ->
        when (not (shouldRenderListPane st0)
                && shouldRenderListPane stAfterAutoZen
                && not stAfterAutoZen.device.routing.initialRoutePending
                && isNothing wsAutoZen.editor.openingDocumentId
                && wsAutoZen.account.workspaceLoad.isDocumentFirstBoot
                && (not wsAutoZen.account.workspaceLoad.listDataRequested || not wsAutoZen.account.workspaceLoad.tagsFoldersRequested)) $
            UpdateCore.ensureSidebarWorkspaceLoaded env
    for_ (openDocRowMenuMaybe stFinal0) $ \ openId ->
        for_ (workspaceMaybe stFinal0) $ \ wsFinal0 -> do
            let keepDocRowMenu :: Bool
                keepDocRowMenu =
                    wsFinal0.list.filterState.status /= StatusTrashed
                        && isNothing wsFinal0.ui.activeModal
                        && isNothing wsFinal0.ui.activeConfirm
                        && not wsFinal0.ui.zenModeActive
                        && not (stFinal0.device.isNarrowViewport && wsFinal0.editor.mobilePane == PaneEditor)
                        && not (not stFinal0.device.isNarrowViewport && stFinal0.device.displaySettings.device.sidebarCollapsed)
                        && any (\ sm -> sm.id == openId && not (isSummaryTrashed sm)) wsFinal0.list.documentSummaries
            unless keepDocRowMenu $
                UpdateCore.modifyWorkspaceM (\ ws -> ws { ui = ws.ui { activeMenu = Nothing } })
    when (isNothing (selectedDocumentMaybe stFinal0)) $
        modify (closeModalIf (\ m -> m == ModalExport || isExtParamPromptModal m))
    when (isDiffModalOpen stFinal0
            && (isNothing (selectedDocumentMaybe stFinal0)
                || maybe False isTrashed (selectedDocumentMaybe stFinal0)
                || selectedDocId stFinal0 /= selectedDocId st0
                || fmap (.revision) (selectedDocumentMaybe stFinal0) /= fmap (.revision) (selectedDocumentMaybe st0)
                || fmap (.updatedAt) (selectedDocumentMaybe stFinal0) /= fmap (.updatedAt) (selectedDocumentMaybe st0))) $
        modify closeDiffBeforeSaveModal
    stFinal <- get
    let closedShortcutsModal :: Bool
        closedShortcutsModal =
            isSettingsTabOpen SettingsTabShortcuts st0
                && not (isSettingsTabOpen SettingsTabShortcuts stFinal)

        lostCustomizeCapability :: Bool
        lostCustomizeCapability =
            not (canCustomizeShortcuts stFinal)
                && withWorkspaceOr False
                    (\ ws -> ws.tools.shortcutEditor.isEditMode
                        || isJust ws.tools.shortcutEditor.recordingTarget
                        || ws.tools.shortcutEditor.reverseLookupActive
                        || isJust ws.tools.shortcutEditor.pendingConflict
                        || isJust ws.tools.shortcutEditor.validationError
                        || ws.tools.shortcutEditor.confirmingResetAll
                    )
                    stFinal
    when closedShortcutsModal $ do
        UpdateCore.modifyWorkspaceM (\ ws -> ws { tools = ws.tools { shortcutEditor = emptyShortcutEditorState } })
        io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
    when (not closedShortcutsModal && lostCustomizeCapability) $ do
        UpdateCore.modifyWorkspaceM $ \ ws -> ws
            { tools = ws.tools
                { shortcutEditor = ws.tools.shortcutEditor
                { isEditMode          = False
                , recordingTarget     = Nothing
                , reverseLookupActive = False
                , pendingConflict     = Nothing
                , validationError     = Nothing
                , confirmingResetAll  = False
                }
                }
            }
        io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
    when (not (isSettingsTabOpen SettingsTabShortcuts stFinal)
            && withWorkspaceOr False (isJust . (.tools.shortcutsTransferError)) stFinal) $
        UpdateCore.modifyWorkspaceM (\ ws -> ws { tools = ws.tools { shortcutsTransferError = Nothing } })

postHookBridgeAndViewCacheSync ::
       ClientEnv
    -> ClientState
    -> ResolvedLocale
    -> ClientAction
    -> Effect () () ClientState ClientAction
postHookBridgeAndViewCacheSync env st0 prevLocale action = do
    stFinal <- get
    let nextGuard :: Bool
        nextGuard = shouldGuardUnload stFinal
    when (stFinal.device.bridgeSync.lastBeforeUnloadGuard /= nextGuard) $ do
        UpdateCore.modifyDeviceM (\ d -> d { bridgeSync = d.bridgeSync { lastBeforeUnloadGuard = nextGuard } })
        io_ (env.offlineStore.setBeforeUnloadGuard nextGuard)
    syncNoticeTimerForTransition env.noticeTimer st0.device.statusNotice stFinal.device.statusNotice
    let nextDraftCtxKey :: Maybe (DocumentId, UserId, Text, DocumentFormat, Text, Text, UTCTime)
        nextDraftCtxKey = case (currentUserId stFinal, workspaceMaybe stFinal >>= (.editor.activeEditor)) of
            (Just uid, Just ed) | not (isTrashed ed.selectedDoc) ->
                Just
                    ( ed.selectedDoc.id
                    , uid
                    , ed.draft.titleInput
                    , ed.draft.format
                    , ed.draft.folderInput
                    , ed.draft.tagsInput
                    , ed.selectedDoc.updatedAt
                    )
            _ -> Nothing
    when (stFinal.device.bridgeSync.lastSyncedDraftContextKey /= nextDraftCtxKey) $ do
        UpdateCore.modifyDeviceM (\ d -> d { bridgeSync = d.bridgeSync { lastSyncedDraftContextKey = nextDraftCtxKey } })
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
        nextCursorCtxKey = (,) <$> currentUserId stFinal <*> selectedDocId stFinal
    when (stFinal.device.bridgeSync.lastSyncedCursorContextKey /= nextCursorCtxKey) $ do
        UpdateCore.modifyDeviceM (\ d -> d { bridgeSync = d.bridgeSync { lastSyncedCursorContextKey = nextCursorCtxKey } })
        io_ (env.offlineStore.setActiveCursorContext nextCursorCtxKey)
    let nextLocale :: ResolvedLocale
        nextLocale = resolveStateLocale stFinal

        nextMsgs :: UiMessages
        nextMsgs = resolveStateMessages stFinal

        nextBrowserTitle :: Text
        nextBrowserTitle = computeBrowserTitle nextMsgs stFinal
    when (stFinal.device.bridgeSync.lastSyncedDocumentTitle /= Just nextBrowserTitle) $ do
        UpdateCore.modifyDeviceM (\ d -> d { bridgeSync = d.bridgeSync { lastSyncedDocumentTitle = Just nextBrowserTitle } })
        io_ (env.setDocumentTitle nextBrowserTitle)
    when (prevLocale /= nextLocale) $ do
        let nextEnv :: ClientEnv
            nextEnv = env { messages = nextMsgs }
        UpdateCore.syncEditorShortcuts nextEnv
        for_ (workspaceMaybe stFinal) $ \ ws ->
            unless (null ws.tools.extRuntime.lintDiagnostics) $
                io_ (nextEnv.sendEditorCmd (CmdSetDiagnostics nextLocale ws.tools.extRuntime.lintDiagnostics))
    when (mayAffectDocLinkCandidates action) $ do
        let nextDocLinkCandidates :: [DocLinkCandidate]
            nextDocLinkCandidates = buildDocLinkCandidatesForState stFinal
        when (stFinal.device.bridgeSync.lastSyncedDocLinkCandidates /= nextDocLinkCandidates) $ do
            UpdateCore.modifyDeviceM (\ d -> d { bridgeSync = d.bridgeSync { lastSyncedDocLinkCandidates = nextDocLinkCandidates } })
            io_ (env.sendEditorCmd (CmdSyncDocLinkCandidates nextDocLinkCandidates))
    let nextKeyCtx :: UiKeyContext
        nextKeyCtx = buildUiKeyContext stFinal
    when (stFinal.device.bridgeSync.lastSyncedKeyContext /= Just nextKeyCtx) $ do
        UpdateCore.modifyDeviceM (\ d -> d { bridgeSync = d.bridgeSync { lastSyncedKeyContext = Just nextKeyCtx } })
        io_ (env.syncKeyContext nextKeyCtx)
    case buildSessionUiSyncPayload stFinal of
        Just nextSessionUi ->
            when (stFinal.device.bridgeSync.lastSyncedSessionUi /= Just nextSessionUi) $ do
                UpdateCore.modifyDeviceM (\ d -> d { bridgeSync = d.bridgeSync { lastSyncedSessionUi = Just nextSessionUi } })
                io_ (env.offlineStore.saveSessionUiSnapshot nextSessionUi)
        Nothing ->
            when (isNothing (currentUserId stFinal) && isJust stFinal.device.bridgeSync.lastSyncedSessionUi) $
                UpdateCore.modifyDeviceM (\ d -> d { bridgeSync = d.bridgeSync { lastSyncedSessionUi = Nothing } })
    postHookViewCacheSync st0 prevLocale nextLocale nextMsgs action

postHookViewCacheSync ::
       ClientState
    -> ResolvedLocale
    -> ResolvedLocale
    -> UiMessages
    -> ClientAction
    -> Effect () () ClientState ClientAction
postHookViewCacheSync st0 prevLocale nextLocale nextMsgs action = case action of
    -- Background memory release (M84 P-MEM-05): never immediately rebuild cleared derived view caches.
    LifecycleAct TabBecameHidden        -> pure ()
    LifecycleAct TabHiddenTimestamped{} -> pure ()
    LifecycleAct PageBecameFrozen       -> pure ()
    _ -> do
        stBeforeViewCache <- get
        let preservePaletteCache :: Bool
            preservePaletteCache =
                isCommandPaletteOpen st0
                    && isCommandPaletteOpen stBeforeViewCache
                    && fmap (.tools.quickPalette.paletteMode) (workspaceMaybe st0) == fmap (.tools.quickPalette.paletteMode) (workspaceMaybe stBeforeViewCache)
                    && fmap (.tools.quickPalette.commandPaletteQuery) (workspaceMaybe st0) == fmap (.tools.quickPalette.commandPaletteQuery) (workspaceMaybe stBeforeViewCache)
                    && prevLocale == nextLocale
                    && isPaletteCandidateInvariantAction action

            shouldSyncTimestamps :: Bool
            shouldSyncTimestamps =
                mayAffectDocTimestamps action
                    || st0.device.tzOffsetMinutes /= stBeforeViewCache.device.tzOffsetMinutes
                    || prevLocale /= nextLocale
                    || withWorkspaceOr False
                        (\ ws -> Map.null ws.account.viewCache.vcDocTimestamps.dtcEntries && not (null ws.list.documentSummaries))
                        stBeforeViewCache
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
        UpdateDisplay.handleShortcutEditorAction env sub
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
    BootDeviceSnapshotLoaded a1 ->
        UpdateAuth.handleBootDeviceSnapshotLoaded env a1
    InitialRouteLoaded a1 ->
        UpdateAuth.handleInitialRouteLoaded env a1
    BrowserPopState a1 ->
        UpdateAuth.handleBrowserPopState env a1
    LaunchQueueRouteReceived a1 ->
        UpdateAuth.handleLaunchQueueRouteReceived env a1
    ClientPreferencesLoaded a1 a2 ->
        UpdateDisplay.handleClientPreferencesLoaded env a1 a2
    GuestDisplaySettingsLoaded a1 ->
        UpdateDisplay.handleGuestDisplaySettingsLoaded a1
    ViewportNarrowChanged a1 ->
        UpdateDisplay.handleViewportNarrowChanged env a1
    ViewportCompactChanged a1 ->
        UpdateDisplay.handleViewportCompactChanged env a1
    CoarsePointerChanged a1 ->
        UpdateDisplay.handleCoarsePointerChanged env a1
    PlatformDetected a1 ->
        UpdateDisplay.handlePlatformDetected env a1
    BrowserLocaleDetected a1 ->
        UpdateDisplay.handleBrowserLocaleDetected a1
    TabBecameVisible ->
        UpdateAuth.handleTabBecameVisible env
    TabBecameHidden ->
        UpdateAuth.handleTabBecameHidden env
    TabHiddenTimestamped a1 a2 ->
        UpdateAuth.handleTabHiddenTimestamped a1 a2
    VisibilityCheckSkippedOnCooldown a1 ->
        UpdateAuth.handleVisibilityCheckSkippedOnCooldown a1
    PageBecameFrozen ->
        UpdateAuth.handlePageBecameFrozen env
    SelectedDocumentNotModified a1 a2 a3 ->
        UpdateAuth.handleSelectedDocumentNotModified env a1 a2 a3
    PersistentStorageIdleTimerFired a1 ->
        UpdateAuth.handlePersistentStorageIdleTimerFired env a1
    PersistentStorageChecked a1 a2 ->
        UpdateAuth.handlePersistentStorageChecked a1 a2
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
    when (st.device.authSessionSeq == authSeq && isJust (currentAuthSession st)) $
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
                    DocumentListQuery _ tf ff fmt pin srch srt lim off cur ->
                        DocumentListQuery statusFilter tf ff fmt pin srch srt lim off cur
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
mkClientComponent env =
    mkClientComponentWithInitialState env (initialClientStateWithBase env.router.appBasePath env.extensions)

-- | 同期ブートストラップ等で事前解決された初期 'ClientState' を指定してトップレベル Miso 'App' コンポーネントを構築する (M88 Phase 1)。
mkClientComponentWithInitialState ::
       ClientEnv
    -> ClientState
    -> (UiMessages -> ClientState -> View () () ClientState ClientAction)
    -> App ClientState ClientAction
mkClientComponentWithInitialState env initState renderView =
    (component initState (updateClient env) (\ st -> renderView (resolveStateMessages st) st))
        { mount = Just (LifecycleAct Initialize)
        , subs  =
            [ editorEventsSub (EditorAct . EditorEventReceived)
            , draftStorageEventsSub (OfflineSyncAct . DraftStorageEventReceived)
            , networkStatusSub (OfflineSyncAct . NetworkStatusChanged)
            , tabSyncEventsSub (OfflineSyncAct . TabEventReceived)
            , tabVisibleSub (LifecycleAct TabBecameVisible)
            , tabHiddenSub (LifecycleAct TabBecameHidden)
            , pageFreezeSub (LifecycleAct PageBecameFrozen)
            , viewportNarrowSub (LifecycleAct . ViewportNarrowChanged)
            , viewportCompactSub (LifecycleAct . ViewportCompactChanged)
            , coarsePointerSub (LifecycleAct . CoarsePointerChanged)
            , popStateSub (LifecycleAct . BrowserPopState)
            , launchQueueSub (LifecycleAct . LaunchQueueRouteReceived)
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
