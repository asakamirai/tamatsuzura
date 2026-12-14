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
    , ClientState(..)
    , ClientAction(..)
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
    , shouldAutoFocusModalInput
    , resolveStateLocale
    , resolveStateMessages
    , isEditorEditableForMacro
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
import           Data.Maybe                             (isJust, isNothing)
import           Data.Text                              (Text)
import qualified Data.Text                              as Txt
import           Data.Time.Clock                        (UTCTime)
import           Miso                                   (App, Component(..), Effect, View, component, io, io_, modify)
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
    ( DisplaySettings(..)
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
    ( DocumentStatusFilter(..)
    )
import           TamaTsuzura.Common.Auth
    ( UserId
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentSummary(..)
    , isSummaryTrashed
    , isTrashed
    )

import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , buildPaletteCommands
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
    , hasBlockingModalOpen
    )
import qualified TamaTsuzura.Client.Update.Auth         as UpdateAuth
import qualified TamaTsuzura.Client.Update.BackupExport as UpdateBackup
import qualified TamaTsuzura.Client.Update.Core         as UpdateCore
import qualified TamaTsuzura.Client.Update.Display      as UpdateDisplay
import qualified TamaTsuzura.Client.Update.Documents    as UpdateDocs
import qualified TamaTsuzura.Client.Update.Editor       as UpdateEditor
import qualified TamaTsuzura.Client.Update.OfflineSync  as UpdateOffline
import qualified TamaTsuzura.Client.Update.PrefsSync    as UpdatePrefs
import qualified TamaTsuzura.Client.Update.Revisions    as UpdateRevisions
import qualified TamaTsuzura.Client.Update.Share        as UpdateShare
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
        prevGuard = st0.lastBeforeUnloadGuard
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
                modify $ \ s ->
                    let nextGoalTxt :: Text
                        nextGoalTxt = maybe "" (Txt.pack . show) (currentDocWritingGoal s)
                    in  syncPreviewSearchStatus Nothing s
                            { previewRenderLimit      = defaultPreviewRenderLimit
                            , previewDebounceSeq      = s.previewDebounceSeq + 1
                            , writingStatsDebounceSeq = s.writingStatsDebounceSeq + 1
                            , statsPopoverOpen        = False
                            , goalInput               = nextGoalTxt
                            , goalInputError          = Nothing
                            , backlinksState          = resetBacklinksState s.backlinksState
                            }
                when stAfterDocCheck.metadataPanelOpen $
                    for_ stAfterDocCheck.selectedDocument (UpdateCore.requestDocumentBacklinks env)
            when ( ( not (isEditorPaneVisible stAfterDocCheck)
                        || hasBlockingModalOpen stAfterDocCheck
                        || stAfterDocCheck.commandPaletteOpen
                        || stAfterDocCheck.shortcutsModalOpen
                        || stAfterDocCheck.exportModalOpen
                        || stAfterDocCheck.headerMenuOpen
                        || stAfterDocCheck.listBottomMenuOpen
                        || stAfterDocCheck.toolbarMenuOpen
                        || isJust stAfterDocCheck.openDocRowMenuId
                   )
                   && stAfterDocCheck.statsPopoverOpen
                 ) $
                modify (\ s -> s { statsPopoverOpen = False, goalInputError = Nothing })
            when (sameAuthSession && (docChangedOrLeft || enteredPreview)) $ do
                when stAfterDocCheck.macroUiState.macroRecording $ do
                    modify (\ s -> s { macroUiState = s.macroUiState { macroRecording = False, macroStepCount = 0 } })
                    io_ (env.sendEditorCmd CmdMacroStopRecording)
                when (isJust stAfterDocCheck.macroUiState.macroActiveReplayId) $ do
                    modify (\ s -> s { macroUiState = s.macroUiState { macroActiveReplayId = Nothing } })
                    io_ (env.sendEditorCmd CmdMacroCancelReplay)
                when stAfterDocCheck.macroUiState.macroRepeatModalOpen $
                    modify $ \ s -> s
                        { macroUiState = s.macroUiState
                            { macroRepeatModalOpen = False
                            , macroRepeatError     = Nothing
                            }
                        }
            when (mayChangeSelectedDocument action && stAfterDocCheck.selectedDocument /= st0.selectedDocument) $
                modify (\ s -> s { selectedRefreshSeq = s.selectedRefreshSeq + 1 })
            let isUserPrefsLoadAction :: Bool
                isUserPrefsLoadAction = case action of
                    UserExtensionPrefsLoaded{} -> True
                    _                          -> False
            when (sameAuthSession
                    && not isUserPrefsLoadAction
                    && stAfterDocCheck.recentDocIds /= st0.recentDocIds
                    && stAfterDocCheck.prefsLocalLoaded
                    && not stAfterDocCheck.prefsLocalLoading) $
                UpdatePrefs.persistLocalRecentDocIds env
            stAfter <- get
            case action of
                EditorEventReceived EvtBodyChanged{}
                    | (stAfter.editorViewMode == ModeSplit || (stAfter.outlinePanelOpen && stAfter.draft.format == FormatMarkdown))
                        && isJust stAfter.selectedDocument -> do
                        let nextSeq :: Int
                            nextSeq = stAfter.previewDebounceSeq + 1
                        modify (\ s -> s { previewDebounceSeq = nextSeq })
                        io $ do
                            env.delayMs splitPreviewDebounceMs
                            pure (FlushSplitPreview nextSeq)
                _ ->
                    when (mayAffectPreview action) (modify (syncPreviewSearchStatus Nothing . syncPreviewCache))
            case action of
                EditorEventReceived EvtBodyChanged{}
                    | not stAfter.statsPopoverOpen
                        && isJust (currentDocWritingGoal stAfter)
                        && isJust stAfter.selectedDocument -> do
                        let nextStatsSeq :: Int
                            nextStatsSeq = stAfter.writingStatsDebounceSeq + 1
                        modify (\ s -> s { writingStatsDebounceSeq = nextStatsSeq })
                        io $ do
                            env.delayMs writingStatsDebounceMs
                            pure (FlushWritingStats nextStatsSeq)
                _ ->
                    when (mayAffectWritingStats action) (modify syncWritingStatsCache)
            stAfterIdle <- get
            if isIdleAutoSaveResetAction action
                then do
                    let nextIdleSeq :: Int
                        nextIdleSeq = stAfterIdle.idleAutoSaveSeq + 1
                    modify (\ s -> s { idleAutoSaveSeq = nextIdleSeq })
                    case (idleAutoSaveIntervalMs stAfterIdle.displaySettings.idleAutoSaveInterval, stAfterIdle.selectedDocument) of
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
                    modify (\ s -> s { idleAutoSaveSeq = s.idleAutoSaveSeq + 1 })
    stFinal0 <- get
    when (stFinal0.zenModeActive && not (canToggleZenMode stFinal0)) $
        modify (\ s -> s { zenModeActive = False })
    when (isJust stFinal0.openDocRowMenuId) $ do
        let keepDocRowMenu :: Bool
            keepDocRowMenu = case stFinal0.openDocRowMenuId of
                Nothing     -> False
                Just openId ->
                    stFinal0.filterState.status /= StatusTrashed
                        && not (hasBlockingModalOpen stFinal0)
                        && not stFinal0.commandPaletteOpen
                        && not stFinal0.shortcutsModalOpen
                        && not stFinal0.exportModalOpen
                        && not stFinal0.headerMenuOpen
                        && not stFinal0.listBottomMenuOpen
                        && not stFinal0.toolbarMenuOpen
                        && not stFinal0.zenModeActive
                        && not (stFinal0.isNarrowViewport && stFinal0.mobilePane == PaneEditor)
                        && not (not stFinal0.isNarrowViewport && stFinal0.displaySettings.sidebarCollapsed)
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
        closedShortcutsModal = st0.shortcutsModalOpen && not stFinal.shortcutsModalOpen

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
    when (not stFinal.shortcutsModalOpen && isJust stFinal.shortcutsTransferError) $
        modify (\ s -> s { shortcutsTransferError = Nothing })
    let nextGuard :: Bool
        nextGuard = shouldGuardUnload stFinal
    when (prevGuard /= nextGuard) $ do
        modify (\ s -> s { lastBeforeUnloadGuard = nextGuard })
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
    when (stFinal.lastSyncedDraftContextKey /= nextDraftCtxKey) $ do
        modify (\ s -> s { lastSyncedDraftContextKey = nextDraftCtxKey })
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
    when (stFinal.lastSyncedCursorContextKey /= nextCursorCtxKey) $ do
        modify (\ s -> s { lastSyncedCursorContextKey = nextCursorCtxKey })
        io_ (env.offlineStore.setActiveCursorContext nextCursorCtxKey)
    let nextLocale :: ResolvedLocale
        nextLocale = resolveStateLocale stFinal

        nextMsgs :: UiMessages
        nextMsgs = resolveStateMessages stFinal

        nextBrowserTitle :: Text
        nextBrowserTitle = computeBrowserTitle nextMsgs stFinal
    when (stFinal.lastSyncedDocumentTitle /= Just nextBrowserTitle) $ do
        modify (\ s -> s { lastSyncedDocumentTitle = Just nextBrowserTitle })
        io_ (env.setDocumentTitle nextBrowserTitle)
    when (prevLocale /= nextLocale) $ do
        let nextEnv :: ClientEnv
            nextEnv = rawEnv { messages = nextMsgs }
        UpdateCore.syncEditorShortcuts nextEnv
    when (mayAffectDocLinkCandidates action) $ do
        let nextDocLinkCandidates :: [DocLinkCandidate]
            nextDocLinkCandidates = buildDocLinkCandidatesForState stFinal
        when (stFinal.lastSyncedDocLinkCandidates /= nextDocLinkCandidates) $ do
            modify (\ s -> s { lastSyncedDocLinkCandidates = nextDocLinkCandidates })
            io_ (env.sendEditorCmd (CmdSyncDocLinkCandidates nextDocLinkCandidates))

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
        UpdateDisplay.handleToggleDisplaySettings
    ToggleDisplayAdvancedSettings ->
        UpdateDisplay.handleToggleDisplayAdvancedSettings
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
        UpdateDisplay.handleViewportNarrowChanged a1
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
        UpdateDisplay.handleToggleZenMode
    ExitZenMode ->
        UpdateDisplay.handleExitZenMode
    FoldAllEditor ->
        UpdateDisplay.handleFoldAllEditor env
    UnfoldAllEditor ->
        UpdateDisplay.handleUnfoldAllEditor env
    ToggleOutlinePanel ->
        UpdateDisplay.handleToggleOutlinePanel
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
        UpdateDisplay.handleToggleShortcutsModal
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
        UpdateEditor.handleToggleExtensionsPanel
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
        UpdateEditor.handleToggleLintPanel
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
    RequestBulkExport ->
        UpdateBackup.handleRequestBulkExport env
    CancelBulkExport ->
        UpdateBackup.handleCancelBulkExport env
    BulkExportPageLoaded a1 a2 a3 a4 ->
        UpdateBackup.handleBulkExportPageLoaded env a1 a2 a3 a4
    BulkExportDocLoaded a1 a2 a3 a4 a5 a6 a7 a8 ->
        UpdateBackup.handleBulkExportDocLoaded env a1 a2 a3 a4 a5 a6 a7 a8
    BulkExportDocAppended a1 a2 a3 a4 a5 a6 a7 a8 ->
        UpdateBackup.handleBulkExportDocAppended env a1 a2 a3 a4 a5 a6 a7 a8
    BulkExportStreamStarted a1 a2 a3 a4 a5 ->
        UpdateBackup.handleBulkExportStreamStarted env a1 a2 a3 a4 a5
    OfflineBulkExportLoaded a1 a2 a3 ->
        UpdateBackup.handleOfflineBulkExportLoaded env a1 a2 a3
    OfflineBulkExportStreamStarted a1 a2 a3 a4 a5 ->
        UpdateBackup.handleOfflineBulkExportStreamStarted env a1 a2 a3 a4 a5
    OfflineBulkExportDocLoaded a1 a2 a3 a4 a5 a6 a7 a8 a9 ->
        UpdateBackup.handleOfflineBulkExportDocLoaded env a1 a2 a3 a4 a5 a6 a7 a8 a9
    OfflineBulkExportDocAppended a1 a2 a3 a4 a5 a6 a7 a8 ->
        UpdateBackup.handleOfflineBulkExportDocAppended env a1 a2 a3 a4 a5 a6 a7 a8
    BulkExportFinished a1 a2 ->
        UpdateBackup.handleBulkExportFinished env a1 a2
    OpenBackupZipModal ->
        UpdateBackup.handleOpenBackupZipModal env
    CloseBackupZipModal ->
        UpdateBackup.handleCloseBackupZipModal
    SetZipExportScope a1 ->
        UpdateBackup.handleSetZipExportScope a1
    RequestZipExport ->
        UpdateBackup.handleRequestZipExport env
    CancelZipExport ->
        UpdateBackup.handleCancelZipExport env
    ZipExportPageLoaded a1 a2 a3 a4 a5 ->
        UpdateBackup.handleZipExportPageLoaded env a1 a2 a3 a4 a5
    ZipExportStreamStarted a1 a2 a3 a4 a5 a6 ->
        UpdateBackup.handleZipExportStreamStarted env a1 a2 a3 a4 a5 a6
    ZipExportDocLoaded a1 a2 a3 a4 a5 a6 a7 a8 a9 ->
        UpdateBackup.handleZipExportDocLoaded env a1 a2 a3 a4 a5 a6 a7 a8 a9
    ZipExportDocAppended a1 a2 a3 a4 a5 a6 a7 a8 a9 ->
        UpdateBackup.handleZipExportDocAppended env a1 a2 a3 a4 a5 a6 a7 a8 a9
    OfflineZipExportLoaded a1 a2 a3 a4 a5 ->
        UpdateBackup.handleOfflineZipExportLoaded env a1 a2 a3 a4 a5
    OfflineZipExportStreamStarted a1 a2 a3 a4 a5 a6 ->
        UpdateBackup.handleOfflineZipExportStreamStarted env a1 a2 a3 a4 a5 a6
    OfflineZipExportDocLoaded a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 ->
        UpdateBackup.handleOfflineZipExportDocLoaded env a1 a2 a3 a4 a5 a6 a7 a8 a9 a10
    OfflineZipExportDocAppended a1 a2 a3 a4 a5 a6 a7 a8 a9 ->
        UpdateBackup.handleOfflineZipExportDocAppended env a1 a2 a3 a4 a5 a6 a7 a8 a9
    ZipExportFinished a1 a2 a3 ->
        UpdateBackup.handleZipExportFinished env a1 a2 a3
    RequestPickBackupJsonFile ->
        UpdateBackup.handleRequestPickBackupJsonFile env
    BackupJsonFilePicked a1 a2 ->
        UpdateBackup.handleBackupJsonFilePicked env a1 a2
    BackupOrZipFilePicked a1 a2 ->
        UpdateBackup.handleBackupOrZipFilePicked env a1 a2
    ClearBackupRestoreFile ->
        UpdateBackup.handleClearBackupRestoreFile env
    SetBackupRestoreConflictPolicy a1 ->
        UpdateBackup.handleSetBackupRestoreConflictPolicy a1
    BackupRestoreExistingPageLoaded a1 a2 a3 a4 ->
        UpdateBackup.handleBackupRestoreExistingPageLoaded env a1 a2 a3 a4
    BackupRestoreExistingOfflineLoaded a1 a2 a3 ->
        UpdateBackup.handleBackupRestoreExistingOfflineLoaded a1 a2 a3
    StartBackupRestore ->
        UpdateBackup.handleStartBackupRestore env
    CancelBackupRestore ->
        UpdateBackup.handleCancelBackupRestore env
    BackupRestoreItemCompleted a1 a2 a3 a4 a5 a6 a7 a8 a9 ->
        UpdateBackup.handleBackupRestoreItemCompleted env a1 a2 a3 a4 a5 a6 a7 a8 a9
    BackupRestoreOfflineItemSaved a1 a2 a3 a4 a5 a6 a7 a8 a9 ->
        UpdateBackup.handleBackupRestoreOfflineItemSaved env a1 a2 a3 a4 a5 a6 a7 a8 a9
    ZipRestoreEntryRead a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 ->
        UpdateBackup.handleZipRestoreEntryRead env a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11
    ZipRestoreItemCompleted a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 ->
        UpdateBackup.handleZipRestoreItemCompleted env a1 a2 a3 a4 a5 a6 a7 a8 a9 a10
    ZipRestoreOfflineItemSaved a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 ->
        UpdateBackup.handleZipRestoreOfflineItemSaved env a1 a2 a3 a4 a5 a6 a7 a8 a9 a10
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
    ToggleImportParseFrontmatter ->
        UpdateBackup.handleToggleImportParseFrontmatter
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
    ExportCurrentDocument ->
        UpdateBackup.handleExportCurrentDocument env
    PrintCurrentDocument ->
        UpdateEditor.handlePrintCurrentDocument env
    CopyPreviewCode a1 ->
        UpdateEditor.handleCopyPreviewCode env a1
    PreviewCodeCopied a1 ->
        UpdateEditor.handlePreviewCodeCopied env a1
    TogglePreviewTaskCheckbox a1 ->
        UpdateEditor.handleTogglePreviewTaskCheckbox env a1
    OpenExportModal ->
        UpdateBackup.handleOpenExportModal
    CloseExportModal ->
        UpdateBackup.handleCloseExportModal
    SetExportTarget a1 ->
        UpdateBackup.handleSetExportTarget env a1
    SetExportBoutenOption a1 ->
        UpdateBackup.handleSetExportBoutenOption env a1
    SetExportHtmlBoutenStyle a1 ->
        UpdateBackup.handleSetExportHtmlBoutenStyle env a1
    SetExportHtmlWritingDirection a1 ->
        UpdateBackup.handleSetExportHtmlWritingDirection env a1
    ToggleExportStripMarkdown ->
        UpdateBackup.handleToggleExportStripMarkdown env
    ExecuteConvertedExport ->
        UpdateBackup.handleExecuteConvertedExport env
    CopyConvertedExport ->
        UpdateBackup.handleCopyConvertedExport env
    ConvertedExportCopied a1 a2 ->
        UpdateBackup.handleConvertedExportCopied env a1 a2
    CopyConvertedRichHtml ->
        UpdateBackup.handleCopyConvertedRichHtml env
    ConvertedRichHtmlCopied a1 a2 ->
        UpdateBackup.handleConvertedRichHtmlCopied env a1 a2
    OpenInternalDocumentLink a1 ->
        UpdateDocs.handleOpenInternalDocumentLink env a1
    OpenWikiLinkTitle a1 ->
        UpdateDocs.handleOpenWikiLinkTitle env a1
    RefreshDocumentBacklinks ->
        UpdateDocs.handleRefreshDocumentBacklinks env
    BacklinksLoaded a1 a2 a3 a4 ->
        UpdateDocs.handleBacklinksLoaded env a1 a2 a3 a4
    ExportFinished a1 a2 ->
        UpdateBackup.handleExportFinished env a1 a2
    RequestImportDocument ->
        UpdateBackup.handleRequestImportDocument env
    ImportFilePicked a1 ->
        UpdateBackup.handleImportFilePicked env a1
    DocumentImported a1 a2 a3 ->
        UpdateBackup.handleDocumentImported env a1 a2 a3
    ToggleRevisionHistory ->
        UpdateRevisions.handleToggleRevisionHistory env
    RefreshRevisionHistory ->
        UpdateRevisions.handleRefreshRevisionHistory env
    LoadMoreRevisions ->
        UpdateRevisions.handleLoadMoreRevisions env
    RevisionListLoaded a1 a2 a3 a4 a5 ->
        UpdateRevisions.handleRevisionListLoaded env a1 a2 a3 a4 a5
    SelectRevision a1 ->
        UpdateRevisions.handleSelectRevision env a1
    RevisionDetailLoaded a1 a2 a3 a4 a5 ->
        UpdateRevisions.handleRevisionDetailLoaded env a1 a2 a3 a4 a5
    SetRevisionDetailTab a1 ->
        UpdateRevisions.handleSetRevisionDetailTab env a1
    SetCompareFromRevision a1 ->
        UpdateRevisions.handleSetCompareFromRevision a1
    SetCompareToRevision a1 ->
        UpdateRevisions.handleSetCompareToRevision a1
    SetCompareContextLines a1 ->
        UpdateRevisions.handleSetCompareContextLines env a1
    SetDiffDisplayMode a1 ->
        UpdateRevisions.handleSetDiffDisplayMode a1
    OpenDiffBeforeSaveModal ->
        UpdateRevisions.handleOpenDiffBeforeSaveModal
    CloseDiffBeforeSaveModal ->
        UpdateRevisions.handleCloseDiffBeforeSaveModal
    SetDiffBeforeSaveContext a1 ->
        UpdateRevisions.handleSetDiffBeforeSaveContext a1
    SetDiffBeforeSaveNote a1 ->
        UpdateRevisions.handleSetDiffBeforeSaveNote a1
    SetDiffBeforeSaveLabel a1 ->
        UpdateRevisions.handleSetDiffBeforeSaveLabel a1
    ExpandDiffBeforeSave a1 ->
        UpdateRevisions.handleExpandDiffBeforeSave a1
    SaveFromDiffBeforeSave ->
        UpdateRevisions.handleSaveFromDiffBeforeSave env
    ToggleRevisionNamedOnly ->
        UpdateRevisions.handleToggleRevisionNamedOnly env
    SetRevisionSearchInput a1 ->
        UpdateRevisions.handleSetRevisionSearchInput a1
    SubmitRevisionSearch ->
        UpdateRevisions.handleSubmitRevisionSearch env
    ClearRevisionSearch ->
        UpdateRevisions.handleClearRevisionSearch env
    SetRevisionDetailContextLines a1 ->
        UpdateRevisions.handleSetRevisionDetailContextLines env a1
    SetRevisionDraftDiffContext a1 ->
        UpdateRevisions.handleSetRevisionDraftDiffContext a1
    RefreshRevisionDraftDiff ->
        UpdateRevisions.handleRefreshRevisionDraftDiff
    StartEditRevisionMeta a1 ->
        UpdateRevisions.handleStartEditRevisionMeta a1
    CancelEditRevisionMeta ->
        UpdateRevisions.handleCancelEditRevisionMeta
    SetEditRevisionNoteInput a1 ->
        UpdateRevisions.handleSetEditRevisionNoteInput a1
    SetEditRevisionLabelInput a1 ->
        UpdateRevisions.handleSetEditRevisionLabelInput a1
    SaveRevisionMeta ->
        UpdateRevisions.handleSaveRevisionMeta env
    RevisionMetaSaved a1 a2 a3 a4 ->
        UpdateRevisions.handleRevisionMetaSaved env a1 a2 a3 a4
    ForkFromRevision a1 ->
        UpdateRevisions.handleForkFromRevision env a1
    RevisionForked a1 a2 ->
        UpdateRevisions.handleRevisionForked env a1 a2
    CopyRevisionBody ->
        UpdateRevisions.handleCopyRevisionBody env
    RevisionBodyCopied a1 a2 ->
        UpdateRevisions.handleRevisionBodyCopied env a1 a2
    ExportRevisionBody ->
        UpdateRevisions.handleExportRevisionBody env
    CompareRevisions ->
        UpdateRevisions.handleCompareRevisions env
    RevisionsCompared a1 a2 a3 a4 ->
        UpdateRevisions.handleRevisionsCompared env a1 a2 a3 a4
    RequestRestoreRevision a1 ->
        UpdateRevisions.handleRequestRestoreRevision a1
    CancelRestoreRevision ->
        UpdateRevisions.handleCancelRestoreRevision
    ConfirmRestoreRevision a1 ->
        UpdateRevisions.handleConfirmRestoreRevision env a1
    RevisionRestored a1 a2 a3 ->
        UpdateRevisions.handleRevisionRestored env a1 a2 a3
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
    OpenConflictMerge a1 ->
        UpdateOffline.handleOpenConflictMerge env a1
    ConflictMergeLoaded a1 a2 a3 a4 a5 ->
        UpdateOffline.handleConflictMergeLoaded env a1 a2 a3 a4 a5
    SelectMergeChoice a1 a2 ->
        UpdateOffline.handleSelectMergeChoice a1 a2
    SelectMergeMetadataChoice a1 a2 ->
        UpdateOffline.handleSelectMergeMetadataChoice a1 a2
    SelectAllMergeChoices a1 ->
        UpdateOffline.handleSelectAllMergeChoices a1
    ToggleMergeCleanRegion a1 ->
        UpdateOffline.handleToggleMergeCleanRegion a1
    JumpToNextUnresolvedConflict ->
        UpdateOffline.handleJumpToNextUnresolvedConflict
    ExpandPreviewBlocks a1 ->
        UpdateEditor.handleExpandPreviewBlocks a1
    ExpandRevisionBody a1 ->
        UpdateRevisions.handleExpandRevisionBody a1
    ExpandRevisionDiff a1 ->
        UpdateRevisions.handleExpandRevisionDiff a1
    SaveResolvedMerge ->
        UpdateOffline.handleSaveResolvedMerge env
    ConflictMergeSaved a1 a2 a3 ->
        UpdateOffline.handleConflictMergeSaved env a1 a2 a3
    ConflictMergeReloaded a1 a2 a3 a4 a5 ->
        UpdateOffline.handleConflictMergeReloaded env a1 a2 a3 a4 a5
    CloseConflictMerge ->
        UpdateOffline.handleCloseConflictMerge
    ToggleAccountSettings ->
        UpdateAuth.handleToggleAccountSettings env
    InputAccountDisplayName a1 ->
        UpdateAuth.handleInputAccountDisplayName a1
    SubmitAccountProfile ->
        UpdateAuth.handleSubmitAccountProfile env
    AccountProfileUpdated a1 a2 ->
        UpdateAuth.handleAccountProfileUpdated env a1 a2
    InputCurrentPassword a1 ->
        UpdateAuth.handleInputCurrentPassword a1
    InputNewPassword a1 ->
        UpdateAuth.handleInputNewPassword a1
    InputNewPasswordConfirm a1 ->
        UpdateAuth.handleInputNewPasswordConfirm a1
    ToggleCurrentPasswordVisibility ->
        UpdateAuth.handleToggleCurrentPasswordVisibility
    ToggleNewPasswordVisibility ->
        UpdateAuth.handleToggleNewPasswordVisibility
    ToggleNewPasswordConfirmVisibility ->
        UpdateAuth.handleToggleNewPasswordConfirmVisibility
    SubmitChangePassword ->
        UpdateAuth.handleSubmitChangePassword env
    PasswordChanged a1 a2 ->
        UpdateAuth.handlePasswordChanged env a1 a2
    RequestRevokeAllSessions ->
        UpdateAuth.handleRequestRevokeAllSessions
    CancelRevokeAllSessions ->
        UpdateAuth.handleCancelRevokeAllSessions
    ConfirmRevokeAllSessions ->
        UpdateAuth.handleConfirmRevokeAllSessions env
    AllSessionsRevoked a1 a2 ->
        UpdateAuth.handleAllSessionsRevoked env a1 a2
    RefreshStorageUsage ->
        UpdateAuth.handleRefreshStorageUsage env
    StorageUsageLoaded a1 a2 a3 ->
        UpdateAuth.handleStorageUsageLoaded env a1 a2 a3
    LocalCacheUsageLoaded a1 a2 ->
        UpdateAuth.handleLocalCacheUsageLoaded a1 a2
    RequestClearLocalCache ->
        UpdateAuth.handleRequestClearLocalCache
    CancelClearLocalCache ->
        UpdateAuth.handleCancelClearLocalCache
    ConfirmClearLocalCache ->
        UpdateAuth.handleConfirmClearLocalCache env
    LocalCacheCleared a1 a2 ->
        UpdateAuth.handleLocalCacheCleared env a1 a2
    SelectTrashRetentionDays a1 ->
        UpdateAuth.handleSelectTrashRetentionDays a1
    SubmitTrashRetention ->
        UpdateAuth.handleSubmitTrashRetention env
    TrashRetentionSaved a1 a2 a3 ->
        UpdateAuth.handleTrashRetentionSaved env a1 a2 a3
    RefreshActiveSessions ->
        UpdateAuth.handleRefreshActiveSessions env
    ActiveSessionsLoaded a1 a2 a3 ->
        UpdateAuth.handleActiveSessionsLoaded env a1 a2 a3
    RevokeActiveSession a1 ->
        UpdateAuth.handleRevokeActiveSession env a1
    ActiveSessionRevoked a1 a2 a3 ->
        UpdateAuth.handleActiveSessionRevoked env a1 a2 a3
    RequestRevokeOtherSessions ->
        UpdateAuth.handleRequestRevokeOtherSessions
    CancelRevokeOtherSessions ->
        UpdateAuth.handleCancelRevokeOtherSessions
    ConfirmRevokeOtherSessions ->
        UpdateAuth.handleConfirmRevokeOtherSessions env
    OtherSessionsRevoked a1 a2 ->
        UpdateAuth.handleOtherSessionsRevoked env a1 a2
    InputDeleteAccountPassword a1 ->
        UpdateAuth.handleInputDeleteAccountPassword a1
    ToggleDeleteAccountPasswordVisibility ->
        UpdateAuth.handleToggleDeleteAccountPasswordVisibility
    RequestDeleteAccount ->
        UpdateAuth.handleRequestDeleteAccount env
    CancelDeleteAccount ->
        UpdateAuth.handleCancelDeleteAccount
    ConfirmDeleteAccount ->
        UpdateAuth.handleConfirmDeleteAccount env
    AccountDeleted a1 a2 ->
        UpdateAuth.handleAccountDeleted env a1 a2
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
    TriggerSyncPreferencesNow ->
        UpdatePrefs.handleTriggerSyncPreferencesNow env
    BootCachedAuthScrubChecked a1 a2 ->
        UpdateAuth.handleBootCachedAuthScrubChecked env a1 a2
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
    OpenVersionInfoModal ->
        UpdateDisplay.handleOpenVersionInfoModal env
    CloseVersionInfoModal ->
        UpdateDisplay.handleCloseVersionInfoModal
    RefreshVersionInfo ->
        UpdateDisplay.handleRefreshVersionInfo env
    VersionDiagnosticsLoaded a1 a2 a3 ->
        UpdateDisplay.handleVersionDiagnosticsLoaded a1 a2 a3
    ServerVersionLoadedResult a1 a2 a3 ->
        UpdateDisplay.handleServerVersionLoadedResult env a1 a2 a3
    TriggerSwUpdateCheck ->
        UpdateDisplay.handleTriggerSwUpdateCheck env
    SwUpdateCheckCompleted a1 a2 ->
        UpdateDisplay.handleSwUpdateCheckCompleted a1 a2
    RequestRebuildAppCache ->
        UpdateDisplay.handleRequestRebuildAppCache
    CancelRebuildAppCache ->
        UpdateDisplay.handleCancelRebuildAppCache
    ConfirmRebuildAppCache ->
        UpdateDisplay.handleConfirmRebuildAppCache env
    AppCacheRebuildCompleted a1 a2 ->
        UpdateDisplay.handleAppCacheRebuildCompleted a1 a2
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
    ToggleMacroRecording ->
        UpdateEditor.handleToggleMacroRecording env
    StopMacroRecording ->
        UpdateEditor.handleStopMacroRecording env
    PlayActiveMacroOnce ->
        UpdateEditor.handlePlayActiveMacroOnce env
    PlayMacroSlotOnce a1 ->
        UpdateEditor.handlePlayMacroSlotOnce env a1
    OpenMacroRepeatModal a1 ->
        UpdateEditor.handleOpenMacroRepeatModal env a1
    CloseMacroRepeatModal ->
        UpdateEditor.handleCloseMacroRepeatModal env
    UpdateMacroRepeatSlot a1 ->
        UpdateEditor.handleUpdateMacroRepeatSlot a1
    UpdateMacroRepeatCountInput a1 ->
        UpdateEditor.handleUpdateMacroRepeatCountInput a1
    ToggleMacroRepeatUntilEnd ->
        UpdateEditor.handleToggleMacroRepeatUntilEnd
    ExecuteMacroRepeat ->
        UpdateEditor.handleExecuteMacroRepeat env
    OpenMacroManagerModal ->
        UpdateEditor.handleOpenMacroManagerModal
    CloseMacroManagerModal ->
        UpdateEditor.handleCloseMacroManagerModal
    SelectMacroSlot a1 ->
        UpdateEditor.handleSelectMacroSlot env a1
    UpdateMacroNewSlotName a1 ->
        UpdateEditor.handleUpdateMacroNewSlotName a1
    SaveActiveMacroAsNewSlot ->
        UpdateEditor.handleSaveActiveMacroAsNewSlot env
    StartRenameMacroSlot a1 ->
        UpdateEditor.handleStartRenameMacroSlot a1
    UpdateMacroRenameInput a1 ->
        UpdateEditor.handleUpdateMacroRenameInput a1
    ConfirmRenameMacroSlot ->
        UpdateEditor.handleConfirmRenameMacroSlot env
    CancelRenameMacroSlot ->
        UpdateEditor.handleCancelRenameMacroSlot
    DeleteMacroSlotAct a1 ->
        UpdateEditor.handleDeleteMacroSlotAct env a1
    RequestDeleteMacroSlot a1 ->
        UpdateEditor.handleRequestDeleteMacroSlot a1
    CancelDeleteMacroSlot ->
        UpdateEditor.handleCancelDeleteMacroSlot
    DuplicateMacroSlotAct a1 ->
        UpdateEditor.handleDuplicateMacroSlotAct env a1
    DeleteMacroStepAct a1 a2 ->
        UpdateEditor.handleDeleteMacroStepAct env a1 a2
    MoveMacroStepAct a1 a2 a3 ->
        UpdateEditor.handleMoveMacroStepAct env a1 a2 a3
    CancelMacroReplay ->
        UpdateEditor.handleCancelMacroReplay env
    ExportMacrosJson ->
        UpdateEditor.handleExportMacrosJson env
    MacrosJsonExported a1 a2 ->
        UpdateEditor.handleMacrosJsonExported env a1 a2
    RequestImportMacrosJson ->
        UpdateEditor.handleRequestImportMacrosJson env
    MacrosJsonFilePicked a1 a2 ->
        UpdateEditor.handleMacrosJsonFilePicked env a1 a2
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
    OpenDraftCenter ->
        UpdateOffline.handleOpenDraftCenter
    CloseDraftCenter ->
        UpdateOffline.handleCloseDraftCenter
    DraftCenterOpenDocument a1 -> do
        UpdateOffline.handleCloseDraftCenter
        UpdateDocs.handleRequestOpenDocument env a1
    DraftCenterDiscardDraft a1 ->
        UpdateOffline.handleDraftCenterDiscardDraft env a1
    DraftCenterRequestDiscardAllDrafts ->
        UpdateOffline.handleDraftCenterRequestDiscardAllDrafts
    DraftCenterCancelDiscardAllDrafts ->
        UpdateOffline.handleDraftCenterCancelDiscardAllDrafts
    DraftCenterConfirmDiscardAllDrafts ->
        UpdateOffline.handleDraftCenterConfirmDiscardAllDrafts env
    DraftCenterSyncNow ->
        UpdateOffline.handleDraftCenterSyncNow env
    DraftCenterOpenMerge a1 ->
        UpdateOffline.handleDraftCenterOpenMerge env a1
    DraftCenterRecoverOrphan a1 ->
        UpdateOffline.handleDraftCenterRecoverOrphan env a1
    DraftCenterDiscardOrphan a1 ->
        UpdateOffline.handleDraftCenterDiscardOrphan env a1
    DraftCenterRecoverConflictAsNew a1 ->
        UpdateOffline.handleDraftCenterRecoverConflictAsNew env a1
    DraftCenterDiscardConflict a1 ->
        UpdateOffline.handleDraftCenterDiscardConflict env a1
    SetMergeViewTab a1 ->
        UpdateOffline.handleSetMergeViewTab a1
    SetMergeCompareBaseline a1 ->
        UpdateOffline.handleSetMergeCompareBaseline a1
    SetMergePreviewBaseline a1 ->
        UpdateOffline.handleSetMergePreviewBaseline a1
    ExpandMergePreviewDiff a1 ->
        UpdateOffline.handleExpandMergePreviewDiff a1
    FocusMergeConflict a1 ->
        UpdateOffline.handleFocusMergeConflict a1
    JumpToMergeConflictStep a1 ->
        UpdateOffline.handleJumpToMergeConflictStep a1
    InsertConflictCustomTemplate a1 a2 ->
        UpdateOffline.handleInsertConflictCustomTemplate a1 a2
    SaveMergedAsNewDocument ->
        UpdateOffline.handleSaveMergedAsNewDocument env
    MergedSavedAsNew a1 a2 a3 ->
        UpdateOffline.handleMergedSavedAsNew env a1 a2 a3
    SetIdleAutoSaveInterval a1 ->
        UpdateDisplay.handleSetIdleAutoSaveInterval env a1
    IdleAutoSaveTimerFired a1 a2 a3 ->
        UpdateDisplay.handleIdleAutoSaveTimerFired env a1 a2 a3
    ToggleBackupIncludeTrashed ->
        UpdateBackup.handleToggleBackupIncludeTrashed
    ToggleBackupIncludeRevisions ->
        UpdateBackup.handleToggleBackupIncludeRevisions
    BulkExportDocRevisionsLoaded a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 ->
        UpdateBackup.handleBulkExportDocRevisionsLoaded env a1 a2 a3 a4 a5 a6 a7 a8 a9 a10
    BulkExportDocRevisionDetailLoaded a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 ->
        UpdateBackup.handleBulkExportDocRevisionDetailLoaded env a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11
    ShareAct a1 ->
        UpdateShare.handleShareAction env a1
  where
    dispatch :: UpdateEditor.UpdateDispatch
    dispatch = UpdateEditor.UpdateDispatch
        { runAction     = updateClient env
        , runActionCore = updateClientCore env
        }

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
