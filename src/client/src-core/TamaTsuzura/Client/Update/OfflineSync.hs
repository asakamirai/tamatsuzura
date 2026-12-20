{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.Update.OfflineSync
    ( handleOfflineSyncAction
    , handleDraftCenterMergeAction
    , handleDraftsLoaded
    , handleDraftStorageEventReceived
    , handleApplyStaleDraft
    , handleDiscardCurrentDraft
    , handleRecoverOrphanedDraft
    , handleOrphanDraftRecovered
    , handleDiscardOrphanedDraft
    , handleNetworkStatusChanged
    , handleOfflineStoreLoaded
    , handleOfflineSummariesLoaded
    , handleCursorPositionsLoaded
    , handleDocViewModesLoaded
    , handleCachedDocumentLoaded
    , handleOfflineWriteChecked
    , handlePendingSavePersisted
    , handleCachedDocWriteChecked
    , handleTriggerSyncQueue
    , handleSyncLockAcquired
    , handleTabEventReceived
    , handleTabDocReloaded
    , handleTabPendingReloaded
    , handleOfflineBodySearchFinished
    , handleStoredDraftProbed
    , handleSyncConflictPersisted
    , handleSyncItemCompleted
    , handleSyncRetryTimerFired
    , handleSyncReconnectProbed
    , handleApplyConflictLocalCopy
    , handleConflictLocalApplyLoaded
    , handleRecoverConflictAsNewDocument
    , handleConflictRecoveredAsNew
    , handleDismissSyncConflict
    , handleOpenConflictMerge
    , handleConflictMergeLoaded
    , handleSelectMergeChoice
    , handleSelectMergeMetadataChoice
    , handleSelectAllMergeChoices
    , handleSaveResolvedMerge
    , handleConflictMergeSaved
    , handleConflictMergeReloaded
    , handleCloseConflictMerge
    , handleToggleMergeCleanRegion
    , handleJumpToNextUnresolvedConflict
    , handleOpenDraftCenter
    , handleCloseDraftCenter
    , handleDraftCenterDiscardDraft
    , handleDraftCenterRequestDiscardAllDrafts
    , handleDraftCenterCancelDiscardAllDrafts
    , handleDraftCenterConfirmDiscardAllDrafts
    , handleDraftCenterSyncNow
    , handleDraftCenterOpenMerge
    , handleDraftCenterRecoverOrphan
    , handleDraftCenterDiscardOrphan
    , handleDraftCenterRecoverConflictAsNew
    , handleDraftCenterDiscardConflict
    , handleSetMergeViewTab
    , handleSetMergeCompareBaseline
    , handleSetMergePreviewBaseline
    , handleExpandMergePreviewDiff
    , handleFocusMergeConflict
    , handleJumpToMergeConflictStep
    , handleInsertConflictCustomTemplate
    , handleSaveMergedAsNewDocument
    , handleMergedSavedAsNew
    ) where

import           Control.Applicative             ((<|>))
import           Control.Monad                   (unless, when)
import           Control.Monad.State.Class       (get)
import           Data.Either                     (isRight)
import           Data.Foldable                   (for_)
import           Data.Function                   ((&))
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (isJust, isNothing)
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Data.Time.Clock                 (UTCTime)
import           Miso                            (Effect, io, io_, modify, withSink)
import           TamaTsuzura.Client.Api
    ( ApiClientError(..)
    , fetchHealth
    , getDocument
    , getDocumentRevision
    , isAuthMismatchError
    , isUnauthorizedError
    , updateDocument
    )
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorage(..)
    , DraftStorageEvent(..)
    , DraftSyncState(..)
    , StoredDraft(..)
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    , EditorSearchParams(..)
    , computeTextStats
    , emptyEditorStats
    )
import           TamaTsuzura.Client.FolderTree
    ( collectFolderListFromSummaries
    )
import           TamaTsuzura.Client.I18n
    ( DiffUiMessages(..)
    , UiMessages(..)
    , formatApiClientError
    , formatValidationError
    )
import           TamaTsuzura.Client.OfflineSync
    ( BaseMetadataSnapshot(..)
    , CachedDocument(..)
    , CachedDocumentSummary(..)
    , ConflictKind(..)
    , DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , DocumentCursorPosition(..)
    , DocumentViewMode(..)
    , EditorViewMode(..)
    , NetworkStatus(..)
    , OfflineBodySearchResult(..)
    , OfflineDocumentFilter(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , SyncConflict(..)
    , TabDeleteKind(..)
    , TabSyncEvent(..)
    , collectCachedTagCountsByStatus
    , collectCachedTagsByStatus
    , computeOfflineSearchMatches
    , filterCachedDocumentsByFilter
    , filterCachedSummariesByFilter
    , filterCursorPositionsForUser
    , filterDocViewModesForUser
    , hasPendingSavePayloadDiff
    , isConflictError
    , isDocumentInTrashError
    , isLocalDocumentId
    , isMergeableConflict
    , isNetworkError
    , isNotFoundError
    , isPermanentSyncError
    , mergeLoadedPendingSaves
    , renameCursorPositionInMap
    , renameDocViewModeInMap
    , renameWritingGoalInMap
    , sortDocumentSummaries
    )
import           TamaTsuzura.Client.QuickPalette
    ( removeMruItem
    , renameMruItem
    )
import           TamaTsuzura.Client.Routing
    ( AppRoute(..)
    , HistoryMode(..)
    )
import           TamaTsuzura.Common.Api
    ( DocumentStatusFilter(..)
    , FolderListResponse(..)
    , HealthStatus
    , UpdateDocumentRequest(..)
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , UserId
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentId
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , Tag
    , isTrashed
    , toDocumentSummary
    , validateDocumentBody
    , withDocumentSummary
    )
import           TamaTsuzura.Common.Merge
    ( ConflictBlock(..)
    , ConflictChoice(..)
    , MergeOutcome(..)
    , MergeRegion(..)
    , mergeThreeWay
    , resolveConflictBlock
    , resolveMergeOutcome
    )
import           TamaTsuzura.Common.Quantity
    ( ConflictIndex
    , conflictIndexValue
    , zeroConflictIndex
    )
import           TamaTsuzura.Common.Revision
    ( RevisionDetail(..)
    )
import           TamaTsuzura.Common.Search
    ( ParsedSearchQuery(..)
    , SearchMatchInfo
    , parseSearchQueryText
    )
import           TamaTsuzura.Common.Text         (ToText(..))

import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , DraftCenterMergeAction(..)
    , AuthAction(..)
    , OfflineSyncAction(..)
    , PrefsSyncAction(..)
    )
import           TamaTsuzura.Client.Ids
    ( DocsListTag
    , MergeTag
    , ReqSeq
    , SessionSeq
    , SyncRetryTag
    , nextReqSeq
    )
import           TamaTsuzura.Client.Logic
    ( applyDraftsLoaded
    , applyDraftStorageEvent
    , applyHealthResult
    , applyOfflineStoreLoaded
    , applyOfflineSummariesLoaded
    , applyNetworkStatusChanged
    , applyDocumentLoaded
    , applyDocumentCreated
    , applyPinFlagToState
    )
import           TamaTsuzura.Client.State
    ( ClientEnv(..)
    , ConnectionStatus(..)
    , AuthState(..)
    , currentAuthSession
    , currentUserProfile
    , currentUserId
    , MobilePane(..)
    , PendingNavigation(..)
    , FilterState(..)
    , defaultFilterState
    , filterStateToOfflineFilter
    , EditorDraft(..)
    , emptyEditorDraft
    , DraftReconcileResult(..)
    , SearchPanelState(..)
    , BulkOrganizeState(..)
    , RevisionHistoryState(..)
    , closeDiffBeforeSaveState
    , MetadataField(..)
    , MetadataChoice(..)
    , MergeViewTab(..)
    , MergeCompareBaseline(..)
    , MergePreviewBaseline(..)
    , MergeSession(..)
    , defaultDiffLineLimit
    , initialMergeMetadataChoices
    , initialMergeMetadataChoicesFromBase
    , resolveMergeMetadata
    , ConflictMergeState(..)
    , ClientState(..)
    , BulkTrashState(..)
    , DraftCenterState(..)
    , WritingStatsState(..)
    , PrefsSyncState(..)
    , RoutingState(..)
    , SavedSearchState(..)
    , QuickPaletteState(..)
    , ExtensionRuntimeState(..)
    )
import           TamaTsuzura.Client.State.Helpers
    ( draftFromDocument
    , editorDraftFromStored
    , reconcileDocumentWithDraft
    , filterDraftsForOwner
    , validateEditorDraft
    , mergeDraftAfterSave
    , isDraftDirty
    , applyPendingSaveToDocument
    , documentFromPendingSave
    , insertCachedDocWithLru
    , filterOfflineSummariesForState
    , syncPreviewSearchStatus
    , isCurrentDocumentDirty
    , isSwrPending
    , syncDirtyFlagsKeepPending
    , syncAllDirtyFlags
    , clearDirtyFlags
    , setAutoDismissNotice
    , setStickyNotice
    , setAutoDismissNoticeIfEmpty
    , normalizeViewMode
    , resolveDocumentViewMode
    , mergeLoadedDocViewModes
    , hasBlockingModalOpen
    , shouldAutoFocusModalInput
    , collectDraftCenterStoredDrafts
    , buildMergeSaveAsNewRequest
    )
import           TamaTsuzura.Client.Update.Core
    ( syncBrowserUrl
    , isShowingDocumentUrl
    , triggerRevalidateOfflineAuth
    , resetEditorForDocumentLeave
    , reloadTagsAndFolders
    , reloadDocumentsForCurrentFilter
    , loadUserTemplatesFromServer
    , handleAuthUserMismatch
    , withAuthedApi
    , guardAuthResponse
    , abortPendingNavHandle
    , syncLocalDraftForCurrentState
    , cacheDocumentLocally
    , markConflictInTrash
    , applyConflictToEditor
    , draftFromPendingSave
    , releaseSyncLockIfHeld
    , scheduleReconnectProbeIfOnline
    , triggerSyncNext
    , executeSyncNextItem
    , syncEditorFromCurrentState
    , syncEditorForOpen
    , loadRevisionListForDocument
    , executeSaveMergedAsNew
    , ensureFullOfflineStoreLoaded
    , schedulePostOpenIdleHydration
    )
import           TamaTsuzura.Client.Update.PrefsSync
    ( persistCurrentUserPrefs
    , triggerPreferencesAndCursorsSync
    , flushDirtyCursorsToServer
    , renameDocIdInSet
    , mergeLoadedCursorPositions
    , reconcileServerCursorPositions
    )
import           TamaTsuzura.Client.Update.Nav
    ( reconcileFailedDeepLinkRoute
    , postOfflineStoreLoaded
    , finalizeFullOfflineStoreConvergence
    , executeNavigation
    )

-- | 'DraftsLoaded' アクションを処理する: IndexedDB 未保存ドラフト一覧の読み込み結果 (認証セッション世代番号, 結果)
handleDraftsLoaded :: ClientEnv -> SessionSeq -> Either Text [StoredDraft] -> Effect () () ClientState ClientAction
handleDraftsLoaded env seqNo eDrafts = do
    stBefore <- get
    case currentUserId stBefore of
        Just uid | seqNo == stBefore.authSessionSeq -> do
            modify (\ s -> (applyDraftsLoaded env.messages eDrafts s) { draftsLoading = False })
            case eDrafts of
                Left _ -> pure ()
                Right drafts -> do
                    let ownedDrafts :: [StoredDraft]
                        ownedDrafts = filterDraftsForOwner uid drafts

                        loadedMap :: Map DocumentId StoredDraft
                        loadedMap = Map.fromList [ (sd.docId, sd) | sd <- ownedDrafts ]
                    case stBefore.selectedDocument of
                        Just doc | not (isCurrentDocumentDirty stBefore || isDraftDirty doc stBefore.draft) ->
                            case reconcileDocumentWithDraft doc (Map.lookup doc.id (Map.union stBefore.storedDrafts loadedMap)) of
                                RedundantLocalDraft ->
                                    io_ (env.draftStorage.deleteStoredDraft uid doc.id)
                                RestoreLocalDraft{} ->
                                    syncEditorFromCurrentState env False
                                _ -> pure ()
                        _ -> pure ()
            stAfterDrafts <- get
            -- ドラフト読込が成功・失敗のいずれであっても、OfflineSummariesLoaded・
            -- CursorPositionsLoaded・DocViewModesLoaded 完了後かつ未選択であれば初期文書オープンを決定的に実行する。
            when (not stAfterDrafts.offlineStoreLoading
                    && not stAfterDrafts.cursorPositionsLoading
                    && not stAfterDrafts.docViewModesLoading) $
                finalizeFullOfflineStoreConvergence env seqNo
        _ -> pure ()

-- | 'DraftStorageEventReceived' アクションを処理する: IndexedDB ドラフト自動退避の完了/失敗通知
handleDraftStorageEventReceived :: DraftStorageEvent -> Effect () () ClientState ClientAction
handleDraftStorageEventReceived evt =
    modify (applyDraftStorageEvent evt)

-- | 'ApplyStaleDraft' アクションを処理する: サーバ側更新済み文書に対して残存ローカルドラフトを手動適用する
handleApplyStaleDraft :: ClientEnv -> Effect () () ClientState ClientAction
handleApplyStaleDraft env = do
    st <- get
    case (st.selectedDocument, st.staleDraftPrompt) of
        (Just doc, Just sd)
            | not (isTrashed doc)
                && sd.docId == doc.id
                && isNothing st.savingDocument -> do
                let restoredDraft :: EditorDraft
                    restoredDraft = editorDraftFromStored sd
                modify $ \ s -> setAutoDismissNotice env.messages.noticeDraftRestored $ syncAllDirtyFlags s
                    { draft              = restoredDraft
                    , editorSyncVersion  = s.editorSyncVersion + 1
                    , editorStats        = computeTextStats (toText restoredDraft.body)
                    , editorViewMode          = normalizeViewMode restoredDraft.format s.editorViewMode
                    , splitFallbackSuppressed = s.splitFallbackSuppressed
                    , canUndo                 = False
                    , canRedo            = False
                    , quickPalette = s.quickPalette
                        { commandPaletteOpen  = False
                        , commandPaletteQuery = ""
                        }
                    , exportModalOpen     = False
                    , diffBeforeSave      = closeDiffBeforeSaveState s.diffBeforeSave
                    , extRuntime = s.extRuntime
                        { lintDiagnostics     = []
                        , extParamPrompt      = Nothing
                        }
                    , restoredDraftDocId  = Just doc.id
                    , staleDraftPrompt    = Nothing
                    }
                unless (null st.extRuntime.lintDiagnostics) (io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale [])))
                syncLocalDraftForCurrentState env
                syncEditorFromCurrentState env True
        _ -> pure ()

-- | 'DiscardCurrentDraft' アクションを処理する: 現在文書に紐づくローカル未保存ドラフトを破棄してサーバ版へ戻す
handleDiscardCurrentDraft :: ClientEnv -> Effect () () ClientState ClientAction
handleDiscardCurrentDraft env = do
    st <- get
    case st.selectedDocument of
        Nothing -> pure ()
        Just doc
            | isJust st.savingDocument -> pure ()
            | otherwise -> do
                let isOnlyStalePrompt :: Bool
                    isOnlyStalePrompt = isJust st.staleDraftPrompt
                if isOnlyStalePrompt
                    then modify $ \ s -> setAutoDismissNotice env.messages.noticeDraftDiscarded s
                        { storedDrafts     = Map.delete doc.id s.storedDrafts
                        , staleDraftPrompt = Nothing
                        }
                    else do
                        let serverDraft :: EditorDraft
                            serverDraft = draftFromDocument doc
                        modify $ \ s -> setAutoDismissNotice env.messages.noticeDraftDiscarded $ clearDirtyFlags s
                            { draft              = serverDraft
                            , storedDrafts       = Map.delete doc.id s.storedDrafts
                            , draftSyncState     = DraftSyncIdle
                            , restoredDraftDocId = Nothing
                            , staleDraftPrompt   = Nothing
                            , editorSyncVersion  = s.editorSyncVersion + 1
                            , editorStats        = computeTextStats (toText serverDraft.body)
                            , editorViewMode          = normalizeViewMode serverDraft.format s.editorViewMode
                            , splitFallbackSuppressed = s.splitFallbackSuppressed
                            , diffBeforeSave          = closeDiffBeforeSaveState s.diffBeforeSave
                            , extRuntime = s.extRuntime
                                { lintDiagnostics         = []
                                , extParamPrompt          = Nothing
                                }
                            , canUndo            = False
                            , canRedo            = False
                            }
                        unless (null st.extRuntime.lintDiagnostics) (io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale [])))
                        syncEditorFromCurrentState env True
                for_ (currentUserId st) (\ uid -> io_ (env.draftStorage.deleteStoredDraft uid doc.id))

-- | 'RecoverOrphanedDraft' アクションを処理する: サーバ削除済み文書の孤立ドラフトを新規文書として復元する
handleRecoverOrphanedDraft :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleRecoverOrphanedDraft env docId = do
    st <- get
    case (currentAuthSession st, Map.lookup docId st.orphanedDrafts) of
        (Just _, Just _)
            | st.networkStatus /= NetworkOnline || st.isCreatingDocument || st.isImportingDocument -> pure ()
            | isCurrentDocumentDirty st ->
                modify (\ s -> s { pendingNavigation = Just (NavRecoverOrphanedDraft docId) })
            | otherwise ->
                executeNavigation env (NavRecoverOrphanedDraft docId)
        _ -> pure ()

-- | 'OrphanDraftRecovered' アクションを処理する: 孤立ドラフトからの新規文書作成応答 (認証セッション世代番号, 元文書 ID, 結果)
handleOrphanDraftRecovered ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleOrphanDraftRecovered env seqNo oldDocId eDoc =
    guardAuthResponse env seqNo eDoc $ do
        stBefore <- get
        let shouldReloadList :: Bool
            shouldReloadList = stBefore.pendingListReloadAfterCreate
        modify $ \ s ->
            let base :: ClientState
                base = (applyDocumentCreated env.messages eDoc s)
                    { pendingListReloadAfterCreate = False
                    }
            in  case eDoc of
                    Right _ -> setAutoDismissNotice env.messages.noticeDraftRestored base
                        { orphanedDrafts = Map.delete oldDocId base.orphanedDrafts
                        , storedDrafts   = Map.delete oldDocId base.storedDrafts
                        , filterState    = if shouldReloadList then defaultFilterState else base.filterState
                        }
                    Left _ -> base
        syncEditorFromCurrentState env False
        case eDoc of
            Right doc -> do
                modify (\ s -> s { routing = s.routing { pendingDeepLinkDocId = Nothing } })
                syncBrowserUrl env HistoryPush (RouteDocument doc.id)
                for_ (currentUserId stBefore) (\ uid -> io_ (env.draftStorage.deleteStoredDraft uid oldDocId))
                when shouldReloadList (reloadDocumentsForCurrentFilter env)
                reloadTagsAndFolders env
                when (shouldAutoFocusModalInput stBefore) $
                    io_ (env.sendEditorCmd CmdFocus)
            Left _ -> pure ()

-- | 'DiscardOrphanedDraft' アクションを処理する: 孤立ドラフトをローカルから破棄する
handleDiscardOrphanedDraft :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleDiscardOrphanedDraft env docId = do
    st <- get
    unless (isSwrPending st) $
        for_ (Map.lookup docId st.orphanedDrafts) $ \ sd -> do
            modify $ \ s -> setAutoDismissNotice env.messages.noticeDraftDiscarded s
                { orphanedDrafts = Map.delete sd.docId s.orphanedDrafts
                , storedDrafts   = Map.delete sd.docId s.storedDrafts
                }
            for_ (currentUserId st) (\ uid -> io_ (env.draftStorage.deleteStoredDraft uid sd.docId))

-- | 'NetworkStatusChanged' アクションを処理する: ブラウザのオンライン / オフライン状態変化通知
handleNetworkStatusChanged :: ClientEnv -> NetworkStatus -> Effect () () ClientState ClientAction
handleNetworkStatusChanged env nextStatus = do
    stBefore <- get
    modify $ \ s -> (applyNetworkStatusChanged nextStatus s)
        { syncRetryAttempt = 0
        , syncRetrySeq     = nextReqSeq s.syncRetrySeq
        }
    case nextStatus of
        NetworkOffline -> releaseSyncLockIfHeld env
        NetworkOnline -> do
            modify (\ s -> s { syncSkippedDocIds = Set.empty })
            let isRedundantOnlineEvent :: Bool
                isRedundantOnlineEvent =
                    isSwrPending stBefore
                        || ( stBefore.networkStatus == NetworkOnline
                                && (case stBefore.connectionStatus of
                                        ConnError{} -> False
                                        _           -> True)
                                && (case stBefore.authState of
                                        AuthOfflineCached{} -> False
                                        _                   -> True)
                           )
            unless isRedundantOnlineEvent $ do
                io (AuthAct . HealthChecked <$> fetchHealth env.apiClient)
                st <- get
                case st.authState of
                    AuthAuthenticated{} -> do
                        unless (Map.null st.pendingSaves) (triggerSyncNext env)
                        triggerPreferencesAndCursorsSync env
                        loadUserTemplatesFromServer env
                    AuthOfflineCached{}
                        | not (isSwrPending st) -> triggerRevalidateOfflineAuth env False
                        | otherwise             -> pure ()
                    _ -> pure ()

-- | 'OfflineStoreLoaded' アクションを処理する: IndexedDB オフラインキャッシュ・未同期保存キュー・競合退避レコードの読み込み結果 (認証世代, 各結果)
handleOfflineStoreLoaded ::
       ClientEnv
    -> SessionSeq
    -> Either Text [CachedDocument]
    -> Either Text [PendingSyncSave]
    -> Either Text [SyncConflict]
    -> Effect () () ClientState ClientAction
handleOfflineStoreLoaded env seqNo eCached ePending eConflicts = do
    st <- get
    when (seqNo == st.authSessionSeq && isJust (currentUserProfile st)) $ do
        modify (applyOfflineStoreLoaded eCached ePending eConflicts)
        postOfflineStoreLoaded env seqNo

-- | 'OfflineSummariesLoaded' アクションを処理する: 起動時の軽量キャッシュメタデータ・未同期保存キュー・競合退避レコードの読み込み結果 (認証世代, 各結果)
handleOfflineSummariesLoaded ::
       ClientEnv
    -> SessionSeq
    -> Either Text [CachedDocumentSummary]
    -> Either Text [PendingSyncSave]
    -> Either Text [SyncConflict]
    -> Effect () () ClientState ClientAction
handleOfflineSummariesLoaded env seqNo eSummaries ePending eConflicts = do
    st <- get
    when (seqNo == st.authSessionSeq && isJust (currentUserProfile st)) $ do
        modify (applyOfflineSummariesLoaded eSummaries ePending eConflicts)
        postOfflineStoreLoaded env seqNo

-- | 'CursorPositionsLoaded' アクションを処理する: 起動時のユーザー別カーソル・スクロール位置一覧の読み込み結果 (認証世代, 所有者 ID, 結果)
handleCursorPositionsLoaded ::
       ClientEnv
    -> SessionSeq
    -> UserId
    -> Either Text [DocumentCursorPosition]
    -> Effect () () ClientState ClientAction
handleCursorPositionsLoaded env seqNo uid ePositions = do
    st <- get
    when (seqNo == st.authSessionSeq && currentUserId st == Just uid) $ do
        modify $ \ s ->
            let loadedMap :: Map DocumentId DocumentCursorPosition
                loadedMap = case ePositions of
                    Right items -> filterCursorPositionsForUser uid items
                    Left _      -> Map.empty
            in  s
                    { cursorPositions        = mergeLoadedCursorPositions s.dirtyCursorDocIds s.cursorPositions loadedMap
                    , cursorPositionsLoading = False
                    }
        stAfterLoad <- get
        for_ stAfterLoad.cursorPendingServerResp $ \ pendingSrv -> do
            modify (\ s -> s { cursorPendingServerResp = Nothing })
            reconcileServerCursorPositions env uid pendingSrv
        stAfter <- get
        when (not stAfter.offlineStoreLoading && not stAfter.draftsLoading && not stAfter.docViewModesLoading) $
            finalizeFullOfflineStoreConvergence env seqNo

-- | 'DocViewModesLoaded' アクションを処理する: 起動時のユーザー別 Markdown 表示モード記憶一覧の読み込み結果 (認証世代, 所有者 ID, 結果)
-- 読込完了前に手動オープンされた未操作の Markdown 文書がある場合は記憶値を安全に遅延適用し、
-- 全起動ストアの読込が揃っていれば初期文書オープンおよび未同期キュー同期へ合流する。
handleDocViewModesLoaded ::
       ClientEnv
    -> SessionSeq
    -> UserId
    -> Either Text [DocumentViewMode]
    -> Effect () () ClientState ClientAction
handleDocViewModesLoaded env seqNo uid eModes = do
    st <- get
    when (seqNo == st.authSessionSeq && currentUserId st == Just uid) $ do
        let loadedMap :: Map DocumentId EditorViewMode
            loadedMap = case eModes of
                Right items -> filterDocViewModesForUser uid items
                Left _      -> Map.empty

            mergedMap :: Map DocumentId EditorViewMode
            mergedMap = mergeLoadedDocViewModes st.docViewModes loadedMap

            isNarrow :: Bool
            isNarrow = st.isNarrowViewport || st.isCompactViewport

            mDelayedMode :: Maybe (EditorViewMode, Bool)
            mDelayedMode = case st.selectedDocument of
                Just doc
                    | st.displaySettings.device.rememberDocViewMode
                        && not (Set.member doc.id st.viewModeTouchedDocIds)
                        && Map.member doc.id mergedMap ->
                        Just (resolveDocumentViewMode st.displaySettings isNarrow mergedMap doc.id st.draft.format)
                _ -> Nothing

            enteredPreviewWithSearch :: Bool
            enteredPreviewWithSearch = case mDelayedMode of
                Just (ModePreview, _) -> st.searchPanel.isOpen
                _                     -> False

            leftPreviewWithSearch :: Bool
            leftPreviewWithSearch = case mDelayedMode of
                Just (nextMode, _) ->
                    st.editorViewMode == ModePreview && nextMode /= ModePreview && st.searchPanel.isOpen
                Nothing -> False
        modify $ \ s ->
            let base :: ClientState
                base = s
                    { docViewModes        = mergedMap
                    , docViewModesLoading = False
                    }
            in  case mDelayedMode of
                    Just (nextMode, nextSplitSuppressed) ->
                        let updated :: ClientState
                            updated = base
                                { editorViewMode          = nextMode
                                , splitFallbackSuppressed = nextSplitSuppressed
                                , searchPanel             = if nextMode == ModePreview then base.searchPanel { showReplace = False } else base.searchPanel
                                }
                        in  if nextMode == ModePreview
                                then syncPreviewSearchStatus Nothing updated
                                else updated
                    Nothing -> base
        when enteredPreviewWithSearch $ do
            io_ (env.sendEditorCmd CmdClearSearch)
            unless (Txt.null st.searchPanel.query) $
                io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)
        when leftPreviewWithSearch $ do
            stNow <- get
            let sp :: SearchPanelState
                sp = stNow.searchPanel
            io_ $ env.sendEditorCmd $ CmdApplySearch EditorSearchParams
                { query         = sp.query
                , replacement   = sp.replacement
                , caseSensitive = sp.caseSensitive
                , wholeWord     = sp.wholeWord
                , useRegex      = sp.useRegex
                }
        stAfter <- get
        when (not stAfter.offlineStoreLoading && not stAfter.draftsLoading && not stAfter.cursorPositionsLoading) $
            finalizeFullOfflineStoreConvergence env seqNo

-- | 'CachedDocumentLoaded' アクションを処理する: IndexedDB からの単一文書オンデマンド読み込み結果 (認証世代, 文書 ID, 自動復元か, 元ネットワークエラー, 結果)
handleCachedDocumentLoaded ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Bool
    -> Maybe ApiClientError
    -> Either Text (Maybe CachedDocument)
    -> Effect () () ClientState ClientAction
handleCachedDocumentLoaded env seqNo docId isAutoOpen mFallbackErr eCached = do
    st <- get
    when (seqNo == st.authSessionSeq && st.openingDocumentId == Just docId) $
        let mPending :: Maybe PendingSyncSave
            mPending = Map.lookup docId st.pendingSaves

            mHistoryMode :: Maybe HistoryMode
            mHistoryMode = st.routing.openingHistoryMode

            wasDeepLink :: Bool
            wasDeepLink = st.routing.openingFromDeepLink
        in  case (currentUserId st, eCached) of
                (Just uid, Right (Just cached)) | cached.ownerId == uid -> do
                    let effectiveDoc :: Document
                        effectiveDoc = maybe cached.document (`applyPendingSaveToDocument` cached.document) mPending
                    modify $ \ s ->
                        let withLru :: ClientState
                            withLru = insertCachedDocWithLru (cached { document = effectiveDoc }) s

                            opened :: ClientState
                            opened = applyDocumentLoaded env.messages docId (Right effectiveDoc) withLru
                        in  if isAutoOpen
                                then opened
                                else setAutoDismissNoticeIfEmpty env.messages.noticeOpenedFromCache opened
                    for_ mHistoryMode (\ mode -> syncBrowserUrl env mode (RouteDocument effectiveDoc.id))
                    syncEditorForOpen env False
                    schedulePostOpenIdleHydration env
                (Just uid, _) | Just ps <- mPending, ps.ownerId == uid -> do
                    let fallbackDoc :: Document
                        fallbackDoc = documentFromPendingSave ps
                    modify $ \ s ->
                        let opened :: ClientState
                            opened = applyDocumentLoaded env.messages docId (Right fallbackDoc) s
                        in  if isAutoOpen
                                then opened
                                else setAutoDismissNoticeIfEmpty env.messages.noticeOpenedFromCache opened
                    for_ mHistoryMode (\ mode -> syncBrowserUrl env mode (RouteDocument fallbackDoc.id))
                    syncEditorForOpen env False
                    schedulePostOpenIdleHydration env
                _ -> case mFallbackErr of
                    Just apiErr -> do
                        modify (applyDocumentLoaded env.messages docId (Left apiErr))
                        if wasDeepLink
                            then reconcileFailedDeepLinkRoute env
                            else syncEditorFromCurrentState env False
                    Nothing -> do
                        let errDetail :: Text
                            errDetail = case eCached of
                                Left dbErr -> env.messages.errOfflinePersistPrefix <> " (" <> dbErr <> ")"
                                Right _
                                    | wasDeepLink -> env.messages.errDeepLinkOfflineUnavailable
                                    | otherwise   -> env.messages.errNotFoundMessage
                        modify $ \ s -> s
                            { openingDocumentId   = Nothing
                            , autoOpeningDraftId  = Nothing
                            , routing = s.routing
                                { openingHistoryMode  = Nothing
                                , openingFromDeepLink = False
                                }
                            , savedSearch = s.savedSearch { pendingSearchJump   = Nothing }
                            , mobilePane          = if isAutoOpen || wasDeepLink then PaneList else s.mobilePane
                            , lastError           =
                                if isAutoOpen
                                    then s.lastError
                                    else Just errDetail
                            }
                        when wasDeepLink $ do
                            for_ (currentUserId st) $ \ uid ->
                                io_ (env.offlineStore.clearPwaLastOpenedDoc (toText st.routing.appBasePath) (Just uid) (Just docId))
                            reconcileFailedDeepLinkRoute env

-- | 'OfflineWriteChecked' アクションを処理する: IndexedDB への重要データ (pending_saves / sync_conflicts) 書き込み完了・失敗通知 (認証世代, 対象文書 ID, 結果)
handleOfflineWriteChecked ::
       ClientEnv
    -> SessionSeq
    -> Maybe DocumentId
    -> Either Text ()
    -> Effect () () ClientState ClientAction
handleOfflineWriteChecked env seqNo mDocId eRes = do
    st <- get
    when (seqNo == st.authSessionSeq) $ case eRes of
        Right () ->
            modify $ \ s -> s
                { pendingOfflineWrites     = max 0 (s.pendingOfflineWrites - 1)
                , failedOfflineWriteDocIds = maybe s.failedOfflineWriteDocIds (`Set.delete` s.failedOfflineWriteDocIds) mDocId
                }
        Left errMsg ->
            modify $ \ s -> s
                { pendingOfflineWrites     = max 0 (s.pendingOfflineWrites - 1)
                , failedOfflineWriteDocIds = maybe s.failedOfflineWriteDocIds (`Set.insert` s.failedOfflineWriteDocIds) mDocId
                , lastError                = Just (env.messages.errOfflinePersistPrefix <> " (" <> errMsg <> ")")
                , statusNotice             = Nothing
                }

-- | 'PendingSavePersisted' アクションを処理する: オフライン保存キュー項目の IndexedDB 書き込み完了と @queuedAt@ 基準時刻同期 (認証世代, 文書 ID, 確定 queuedAt, pending_saves 結果, cached_docs 結果)
handlePendingSavePersisted ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> UTCTime
    -> Either Text ()
    -> Either Text ()
    -> Effect () () ClientState ClientAction
handlePendingSavePersisted env seqNo docId persistedAt eWrite eCache = do
    st <- get
    when (seqNo == st.authSessionSeq) $ case eWrite of
        Right () -> do
            modify $ \ s -> s
                { pendingSaves             = Map.adjust (\ ps -> ps { queuedAt = persistedAt }) docId s.pendingSaves
                , pendingOfflineWrites     = max 0 (s.pendingOfflineWrites - 1)
                , failedOfflineWriteDocIds = Set.delete docId s.failedOfflineWriteDocIds
                , pendingSaveRollbacks     = Map.delete docId s.pendingSaveRollbacks
                , lastError                = case eCache of
                    Left cacheErr -> Just (env.messages.errOfflinePersistPrefix <> " (" <> cacheErr <> ")")
                    Right ()      -> s.lastError
                }
            stAfter <- get
            case stAfter.pendingNavAfterSave of
                Just (navDocId, nav) | navDocId == docId -> do
                    modify (\ s -> s { pendingNavAfterSave = Nothing })
                    if isCurrentDocumentDirty stAfter
                        then abortPendingNavHandle env (Just nav)
                        else case nav of
                            NavImportDocument ->
                                modify (setStickyNotice env.messages.noticeSavedRetryImport)
                            _ -> executeNavigation env nav
                _ -> pure ()
        Left errMsg -> do
            stFail <- get
            abortPendingNavHandle env (fmap snd stFail.pendingNavAfterSave)
            modify $ \ s ->
                let mRollback :: Maybe (Document, Maybe PendingSyncSave)
                    mRollback = Map.lookup docId s.pendingSaveRollbacks

                    isSelected :: Bool
                    isSelected = fmap (.id) s.selectedDocument == Just docId

                    restoredPending :: Map DocumentId PendingSyncSave
                    restoredPending = case mRollback of
                        Just (_, Just prevPs) -> Map.insert docId prevPs s.pendingSaves
                        _                     -> Map.delete docId s.pendingSaves

                    restoredSelected :: Maybe Document
                    restoredSelected = case (isSelected, mRollback) of
                        (True, Just (prevDoc, _)) -> Just prevDoc
                        _                         -> s.selectedDocument

                    restoredCached :: Map DocumentId CachedDocument
                    restoredCached = case mRollback of
                        Just (prevDoc, _) -> Map.adjust (\ cd -> cd { document = prevDoc }) docId s.cachedDocuments
                        Nothing           -> s.cachedDocuments

                    restoredCachedSummaries :: Map DocumentId CachedDocumentSummary
                    restoredCachedSummaries = case mRollback of
                        Just (prevDoc, _) -> Map.adjust (\ cs -> CachedDocumentSummary cs.ownerId (toDocumentSummary prevDoc) cs.cachedAt) docId s.cachedDocSummaries
                        Nothing           -> s.cachedDocSummaries

                    restoredDocSummaries :: [DocumentSummary]
                    restoredDocSummaries = case mRollback of
                        Just (prevDoc, _) ->
                            let prevSum :: DocumentSummary
                                prevSum = toDocumentSummary prevDoc
                            in  sortDocumentSummaries s.filterState.sortOrder
                                    (map (\ item -> if item.id == docId then prevSum else item) s.documentSummaries)
                        Nothing -> s.documentSummaries

                    baseRolled :: ClientState
                    baseRolled = s
                        { selectedDocument         = restoredSelected
                        , documentSummaries        = restoredDocSummaries
                        , cachedDocuments          = restoredCached
                        , cachedDocSummaries       = restoredCachedSummaries
                        , pendingSaves             = restoredPending
                        , pendingSaveRollbacks     = Map.delete docId s.pendingSaveRollbacks
                        , pendingOfflineWrites     = max 0 (s.pendingOfflineWrites - 1)
                        , failedOfflineWriteDocIds = Set.insert docId s.failedOfflineWriteDocIds
                        , pendingNavAfterSave      = Nothing
                        , savedSearch = s.savedSearch { pendingSearchJump        = Nothing }
                        , diffBeforeSave           =
                            if isSelected
                                then closeDiffBeforeSaveState s.diffBeforeSave
                                else s.diffBeforeSave
                        , lastError                = Just (env.messages.errOfflinePersistPrefix <> " (" <> errMsg <> ")")
                        , statusNotice             = Nothing
                        }
                in  if isSelected
                        then syncAllDirtyFlags baseRolled
                        else baseRolled

-- | 'CachedDocWriteChecked' アクションを処理する: @cached_docs@ へのキャッシュ書き込み成否通知 (認証世代, 結果)
handleCachedDocWriteChecked :: ClientEnv -> SessionSeq -> Either Text () -> Effect () () ClientState ClientAction
handleCachedDocWriteChecked env seqNo eRes = do
    st <- get
    when (seqNo == st.authSessionSeq) $ case eRes of
        Right () -> pure ()
        Left errMsg ->
            modify $ \ s -> s
                { lastError = Just (env.messages.errOfflinePersistPrefix <> " (" <> errMsg <> ")")
                }

-- | 'TriggerSyncQueue' アクションを処理する: 未同期保存キューの同期を手動または自動で開始する
handleTriggerSyncQueue :: ClientEnv -> Effect () () ClientState ClientAction
handleTriggerSyncQueue env = do
    st0 <- get
    unless (isSwrPending st0) $ do
        modify $ \ s -> s
            { syncSkippedDocIds = Set.empty
            , syncRetryAttempt  = 0
            , syncRetrySeq      = nextReqSeq s.syncRetrySeq
            }
        st <- get
        case st.authState of
            AuthOfflineCached{} ->
                triggerRevalidateOfflineAuth env True
            _ ->
                if st.networkStatus == NetworkOffline
                    then io (AuthAct . HealthChecked <$> fetchHealth env.apiClient)
                    else do
                        case st.connectionStatus of
                            ConnError{} -> io (AuthAct . HealthChecked <$> fetchHealth env.apiClient)
                            _           -> pure ()
                        triggerSyncNext env
                        when (st.prefsSync.prefsLocalLoaded || st.prefsSync.prefsDirty || not (Set.null st.dirtyCursorDocIds)) $
                            triggerPreferencesAndCursorsSync env

-- | 'SyncLockAcquired' アクションを処理する: タブ間排他同期ロックの取得結果 (認証世代, 取得成功か)
handleSyncLockAcquired :: ClientEnv -> SessionSeq -> Bool -> Effect () () ClientState ClientAction
handleSyncLockAcquired env seqNo acquired = do
    st <- get
    if seqNo == st.authSessionSeq
        then do
            let shouldRetry :: Bool
                shouldRetry = not acquired && st.retrySyncAfterLockFail
            modify $ \ s -> s
                { syncLockRequesting     = False
                , syncLockHeld           = acquired
                , retrySyncAfterLockFail = False
                }
            if acquired
                then executeSyncNextItem env
                else when shouldRetry (triggerSyncNext env)
        else when acquired (io_ env.offlineStore.releaseSyncLock)

-- | 'TabEventReceived' アクションを処理する: 他タブからの @BroadcastChannel@ 同期イベント受信
handleTabEventReceived :: ClientEnv -> TabSyncEvent -> Effect () () ClientState ClientAction
handleTabEventReceived env ev = do
    st <- get
    let authSeq :: SessionSeq
        authSeq = st.authSessionSeq
    case (currentUserId st, ev) of
        (Just curUid, TabAuthStateChanged mNextUid)
            | mNextUid /= Just curUid ->
                handleAuthUserMismatch env
        (Just uid, TabDocSaved evUid mOldId newDocId _rev) | uid == evUid -> do
            let matchSelected :: Bool
                matchSelected = case st.selectedDocument of
                    Just selDoc -> selDoc.id == newDocId || mOldId == Just selDoc.id
                    Nothing     -> False

                promotedSelected :: Bool
                promotedSelected = case (mOldId, st.selectedDocument) of
                    (Just oldId, Just selDoc) -> selDoc.id == oldId && oldId /= newDocId
                    _                         -> False

                isDirtySelected :: Bool
                isDirtySelected = matchSelected && isCurrentDocumentDirty st
            modify $ \ s ->
                let promotedDoc :: Maybe Document
                    promotedDoc = case (promotedSelected, s.selectedDocument) of
                        (True, Just selDoc) -> Just (withDocumentSummary (\ sm -> sm { id = newDocId }) selDoc)
                        _                   -> s.selectedDocument

                    nextStoredDrafts :: Map DocumentId StoredDraft
                    nextStoredDrafts = case mOldId of
                        Just oldId | oldId /= newDocId ->
                            case Map.lookup oldId s.storedDrafts of
                                Just oldSd | promotedSelected && isDirtySelected ->
                                    let migrated :: StoredDraft
                                        migrated = StoredDraft newDocId oldSd.ownerId oldSd.titleInput oldSd.body oldSd.format oldSd.folderInput oldSd.tagsInput oldSd.baseUpdatedAt oldSd.savedAt
                                    in  Map.insert newDocId migrated (Map.delete oldId s.storedDrafts)
                                _ -> Map.delete oldId s.storedDrafts
                        _ -> s.storedDrafts
                in  s
                        { selectedDocument         = promotedDoc
                        , storedDrafts             = nextStoredDrafts
                        , cursorPositions          = maybe s.cursorPositions (\ oldId -> renameCursorPositionInMap uid oldId newDocId s.cursorPositions) mOldId
                        , dirtyCursorDocIds        = maybe s.dirtyCursorDocIds (\ oldId -> renameDocIdInSet oldId newDocId s.dirtyCursorDocIds) mOldId
                        , cursorTouchedInSession   = maybe s.cursorTouchedInSession (\ oldId -> renameDocIdInSet oldId newDocId s.cursorTouchedInSession) mOldId
                        , cursorNeedsStamp         = maybe s.cursorNeedsStamp (\ oldId -> renameDocIdInSet oldId newDocId s.cursorNeedsStamp) mOldId
                        , docViewModes             = maybe s.docViewModes (\ oldId -> renameDocViewModeInMap oldId newDocId s.docViewModes) mOldId
                        , viewModeTouchedDocIds    = maybe s.viewModeTouchedDocIds (\ oldId -> renameDocIdInSet oldId newDocId s.viewModeTouchedDocIds) mOldId
                        , writingStats = s.writingStats { writingGoals             = maybe s.writingStats.writingGoals (\ oldId -> renameWritingGoalInMap oldId newDocId s.writingStats.writingGoals) mOldId }
                        , quickPalette = s.quickPalette { recentDocIds             = maybe s.quickPalette.recentDocIds (\ oldId -> renameMruItem oldId newDocId s.quickPalette.recentDocIds) mOldId }
                        , cachedDocuments          = maybe id Map.delete mOldId s.cachedDocuments
                        , cachedDocSummaries       = maybe id Map.delete mOldId s.cachedDocSummaries
                        , pendingSaves             = maybe id Map.delete mOldId (Map.delete newDocId s.pendingSaves)
                        , syncSkippedDocIds        = maybe id Set.delete mOldId (Set.delete newDocId s.syncSkippedDocIds)
                        , syncConflicts            = maybe id Map.delete mOldId (Map.delete newDocId s.syncConflicts)
                        , failedOfflineWriteDocIds = maybe id Set.delete mOldId (Set.delete newDocId s.failedOfflineWriteDocIds)
                        , pendingSaveRollbacks     = maybe id Map.delete mOldId (Map.delete newDocId s.pendingSaveRollbacks)
                        , conflictWriteRollbacks   = maybe id Map.delete mOldId (Map.delete newDocId s.conflictWriteRollbacks)
                        }
                        & (if isDirtySelected then setStickyNotice env.messages.noticeOtherTabUpdated else id)
            for_ mOldId $ \ oldId ->
                io_ $ do
                    env.offlineStore.renameCursorPosition uid oldId newDocId
                    env.offlineStore.renameDocViewMode uid oldId newDocId
                    when (oldId /= newDocId) $
                        env.offlineStore.promotePwaLastOpenedDoc (toText st.routing.appBasePath) uid oldId newDocId
            when promotedSelected $
                for_ mOldId $ \ oldId -> do
                    io_ (env.sendEditorCmd (CmdRenameDocumentId (toText oldId) (toText newDocId)))
                    io_ (env.draftStorage.deleteStoredDraft uid oldId)
                    stAfterPromote <- get
                    when (isShowingDocumentUrl stAfterPromote) $
                        syncBrowserUrl env HistoryReplace (RouteDocument newDocId)
                    when isDirtySelected (syncLocalDraftForCurrentState env)
            when (st.networkStatus == NetworkOnline && isJust (currentAuthSession st)) $ do
                when (matchSelected && not isDirtySelected && isNothing st.savingDocument) $
                    withAuthedApi env (\ api -> OfflineSyncAct . TabDocReloaded authSeq newDocId False <$> getDocument api newDocId)
                when (isNothing st.savingDocument && isNothing st.syncingDocId) (reloadDocumentsForCurrentFilter env)
        (Just uid, TabDocPinned evUid docId nextPinned) | uid == evUid ->
            modify (applyPinFlagToState docId nextPinned)
        (Just uid, TabDocDeleted evUid docId deleteKind) | uid == evUid -> do
            io_ (env.offlineStore.clearPwaLastOpenedDoc (toText st.routing.appBasePath) (Just uid) (Just docId))
            let matchSelected :: Bool
                matchSelected = fmap (.id) st.selectedDocument == Just docId

                isDirtySelected :: Bool
                isDirtySelected = matchSelected && isCurrentDocumentDirty st

                isPermanent :: Bool
                isPermanent = case deleteKind of
                    TabPermanentDelete -> True
                    TabSoftDelete{}    -> False

                shouldClearLocalSelected :: Bool
                shouldClearLocalSelected =
                    isPermanent
                        && matchSelected
                        && not isDirtySelected
                        && (isLocalDocumentId docId || st.networkStatus == NetworkOffline || isNothing (currentAuthSession st))

                becameTrashedOffline :: Bool
                becameTrashedOffline =
                    not shouldClearLocalSelected
                        && matchSelected
                        && not isDirtySelected
                        && (st.networkStatus == NetworkOffline || isNothing (currentAuthSession st))
                        && case (deleteKind, st.selectedDocument) of
                            (TabSoftDelete (Just _), Just selDoc) -> isNothing selDoc.deletedAt
                            _                                     -> False

                markSummaryTrashed :: Maybe UTCTime -> DocumentSummary -> DocumentSummary
                markSummaryTrashed mTs ds = case (mTs, ds.lifecycle) of
                    (Just ts, _)            -> ds { lifecycle = DocTrashed ts }
                    (Nothing, DocTrashed _) -> ds
                    (Nothing, DocActive _)  -> ds { lifecycle = DocActive False }

                markDocTrashed :: Maybe UTCTime -> Document -> Document
                markDocTrashed mTs = withDocumentSummary (markSummaryTrashed mTs)
            modify $ \ s ->
                let nextCachedDocs :: Map DocumentId CachedDocument
                    nextCachedDocs = case deleteKind of
                        TabPermanentDelete -> Map.delete docId s.cachedDocuments
                        TabSoftDelete mTs  -> Map.adjust (\ cd -> cd { document = markDocTrashed mTs cd.document }) docId s.cachedDocuments

                    nextCachedSummaries :: Map DocumentId CachedDocumentSummary
                    nextCachedSummaries = case deleteKind of
                        TabPermanentDelete -> Map.delete docId s.cachedDocSummaries
                        TabSoftDelete mTs  -> Map.adjust (\ cs -> CachedDocumentSummary cs.ownerId (markSummaryTrashed mTs cs.summary) cs.cachedAt) docId s.cachedDocSummaries

                    nextSelectedDoc :: Maybe Document
                    nextSelectedDoc
                        | shouldClearLocalSelected = Nothing
                        | matchSelected && not isDirtySelected = case deleteKind of
                            TabSoftDelete mTs | st.networkStatus == NetworkOffline || isNothing (currentAuthSession st) ->
                                fmap (markDocTrashed mTs) s.selectedDocument
                            _ -> s.selectedDocument
                        | otherwise = s.selectedDocument

                    nextBulkSelectedIds :: Set DocumentId
                    nextBulkSelectedIds = Set.delete docId s.bulkOrganize.selectedDocIds

                    nextBulkOrganize :: BulkOrganizeState
                    nextBulkOrganize = s.bulkOrganize
                        { selectedDocIds             = nextBulkSelectedIds
                        , confirmBulkPermanentDelete = s.bulkOrganize.confirmBulkPermanentDelete && not (Set.null nextBulkSelectedIds)
                        }

                    base :: ClientState
                    base = (if shouldClearLocalSelected then clearDirtyFlags else id) s
                        { bulkTrash = s.bulkTrash { confirmSoftDelete        = if s.bulkTrash.confirmSoftDelete == Just docId then Nothing else s.bulkTrash.confirmSoftDelete }
                        , confirmPermanentDelete   = if isPermanent && s.confirmPermanentDelete == Just docId then Nothing else s.confirmPermanentDelete
                        , bulkOrganize             = nextBulkOrganize
                        , pendingSaves             = Map.delete docId s.pendingSaves
                        , syncSkippedDocIds        = Set.delete docId s.syncSkippedDocIds
                        , syncConflicts            = if isPermanent then Map.delete docId s.syncConflicts else s.syncConflicts
                        , failedOfflineWriteDocIds = Set.delete docId s.failedOfflineWriteDocIds
                        , pendingSaveRollbacks     = Map.delete docId s.pendingSaveRollbacks
                        , conflictWriteRollbacks   = if isPermanent then Map.delete docId s.conflictWriteRollbacks else s.conflictWriteRollbacks
                        , storedDrafts             = if isDirtySelected then s.storedDrafts else Map.delete docId s.storedDrafts
                        , orphanedDrafts           = if isPermanent then Map.delete docId s.orphanedDrafts else s.orphanedDrafts
                        , cursorPositions          = if isPermanent then Map.delete docId s.cursorPositions else s.cursorPositions
                        , dirtyCursorDocIds        = if isPermanent then Set.delete docId s.dirtyCursorDocIds else s.dirtyCursorDocIds
                        , cursorTouchedInSession   = if isPermanent then Set.delete docId s.cursorTouchedInSession else s.cursorTouchedInSession
                        , cursorNeedsStamp         = if isPermanent then Set.delete docId s.cursorNeedsStamp else s.cursorNeedsStamp
                        , docViewModes             = if isPermanent then Map.delete docId s.docViewModes else s.docViewModes
                        , viewModeTouchedDocIds    = if isPermanent then Set.delete docId s.viewModeTouchedDocIds else s.viewModeTouchedDocIds
                        , writingStats = s.writingStats { writingGoals             = if isPermanent then Map.delete docId s.writingStats.writingGoals else s.writingStats.writingGoals }
                        , quickPalette = s.quickPalette
                            { recentDocIds             = removeMruItem docId s.quickPalette.recentDocIds
                            , quickSwitcherDocs        = filter (\ d -> d.id /= docId) s.quickPalette.quickSwitcherDocs
                            }
                        , cachedDocuments          = nextCachedDocs
                        , cachedDocSummaries       = nextCachedSummaries
                        , selectedDocument         = nextSelectedDoc
                        , editorSyncVersion        = if becameTrashedOffline then s.editorSyncVersion + 1 else s.editorSyncVersion
                        , openingDocumentId        = if shouldClearLocalSelected && s.openingDocumentId == Just docId then Nothing else s.openingDocumentId
                        , restoredDraftDocId       = if shouldClearLocalSelected && s.restoredDraftDocId == Just docId then Nothing else s.restoredDraftDocId
                        , staleDraftPrompt         = if shouldClearLocalSelected then case s.staleDraftPrompt of
                            Just sd | sd.docId == docId -> Nothing
                            other                       -> other
                            else s.staleDraftPrompt
                        , draft                    = if shouldClearLocalSelected then emptyEditorDraft else s.draft
                        , editorViewMode           = if shouldClearLocalSelected then ModeEdit else s.editorViewMode
                        , splitFallbackSuppressed  = not shouldClearLocalSelected && s.splitFallbackSuppressed
                        , editorStats              = if shouldClearLocalSelected then emptyEditorStats else s.editorStats
                        , inspectorTab             = if shouldClearLocalSelected then Nothing else s.inspectorTab
                        , mobilePane               = if shouldClearLocalSelected then PaneList else s.mobilePane
                        }
                        & (if matchSelected then setStickyNotice env.messages.noticeOtherTabDeleted else id)
                in  if base.isServingOfflineCache || base.networkStatus == NetworkOffline || isNothing (currentAuthSession base)
                        then
                            let activeSummaries :: [DocumentSummary]
                                activeSummaries = filterOfflineSummariesForState uid base

                                cachedTagCounts :: Map Tag Int
                                cachedTagCounts = collectCachedTagCountsByStatus uid base.filterState.status base.cachedDocSummaries

                                cachedTags :: [Tag]
                                cachedTags = collectCachedTagsByStatus uid base.filterState.status base.cachedDocSummaries
                                cachedFolderRes :: FolderListResponse
                                cachedFolderRes = collectFolderListFromSummaries uid base.filterState.status base.cachedDocSummaries
                            in  base
                                    { documentSummaries    = activeSummaries
                                    , totalDocuments       = length activeSummaries
                                    , availableTags        = cachedTags
                                    , availableTagCounts   = cachedTagCounts
                                    , availableFolders     = cachedFolderRes.folders
                                    , folderCountsResponse = cachedFolderRes
                                    }
                        else base
            when isPermanent $
                io_ $ do
                    env.offlineStore.deleteCursorPosition uid docId
                    env.offlineStore.deleteDocViewMode uid docId
            when shouldClearLocalSelected $ do
                resetEditorForDocumentLeave env
                syncBrowserUrl env HistoryReplace RouteHome
            when becameTrashedOffline (syncEditorFromCurrentState env False)
            when (st.networkStatus == NetworkOnline && isJust (currentAuthSession st)) $ do
                when (matchSelected && not isDirtySelected && isNothing st.savingDocument && not (isLocalDocumentId docId)) $
                    withAuthedApi env (\ api -> OfflineSyncAct . TabDocReloaded authSeq docId True <$> getDocument api docId)
                when (isNothing st.savingDocument) (reloadDocumentsForCurrentFilter env)
        (Just uid, TabPendingUpdated evUid) | uid == evUid ->
            io $ do
                eSummaries <- env.offlineStore.listCachedDocumentSummaries uid
                ePending   <- env.offlineStore.listPendingSaves uid
                OfflineSyncAct . TabPendingReloaded authSeq eSummaries ePending <$> env.offlineStore.listSyncConflicts uid
        (Just uid, TabSyncLockReleased evUid) | uid == evUid ->
            if st.syncLockRequesting
                then modify (\ s -> s { retrySyncAfterLockFail = True })
                else when (not (Map.null st.pendingSaves) && isNothing st.syncingDocId && not st.syncLockHeld) $
                    triggerSyncNext env
        (Just uid, TabUserPrefsUpdated evUid) | uid == evUid ->
            unless st.prefsSync.prefsPushInFlight $
                io (PrefsSyncAct . UserExtensionPrefsLoaded authSeq st.prefsSync.userPrefsMutationSeq uid <$> env.offlineStore.loadUserExtensionPrefs uid)
        (Just uid, TabDocViewModeUpdated evUid docId mode) | uid == evUid ->
            modify (\ s -> s { docViewModes = Map.insert docId mode s.docViewModes })
        _ -> pure ()

-- | 'TabDocReloaded' アクションを処理する: 他タブ通知に伴うクリーン状態文書のバックグラウンド再読込結果 (認証世代, 文書 ID, 削除通知由来か, 結果)
handleTabDocReloaded ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Bool
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleTabDocReloaded env seqNo docId fromDelete eDoc =
    guardAuthResponse env seqNo eDoc $ do
        st <- get
        when (fmap (.id) st.selectedDocument == Just docId) $
            case eDoc of
                Right doc -> do
                    cacheDocumentLocally env doc
                    if isCurrentDocumentDirty st || st.hasPendingEditorBody || isJust st.savingDocument
                        then modify (setStickyNotice env.messages.noticeOtherTabUpdated)
                        else do
                            let bodyUnchanged :: Bool
                                bodyUnchanged =
                                    fmap (.body) st.selectedDocument == Just doc.body
                                        && st.draft.body == doc.body

                                editorConfigChanged :: Bool
                                editorConfigChanged =
                                    fmap (.deletedAt) st.selectedDocument /= Just doc.deletedAt
                                        || fmap (.format) st.selectedDocument /= Just doc.format
                            modify $ \ s -> clearDirtyFlags s
                                { selectedDocument  = Just doc
                                , draft             = draftFromDocument doc
                                , editorStats       = computeTextStats (toText doc.body)
                                , editorViewMode          = normalizeViewMode doc.format s.editorViewMode
                                , splitFallbackSuppressed = s.splitFallbackSuppressed
                                , editorSyncVersion       = if bodyUnchanged && not editorConfigChanged then s.editorSyncVersion else s.editorSyncVersion + 1
                                , extRuntime = s.extRuntime { lintDiagnostics         = if bodyUnchanged then s.extRuntime.lintDiagnostics else [] }
                                , canUndo           = bodyUnchanged && s.canUndo
                                , canRedo           = bodyUnchanged && s.canRedo
                                }
                            when (not bodyUnchanged && not (null st.extRuntime.lintDiagnostics)) $
                                io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale []))
                            when (not bodyUnchanged || editorConfigChanged) (syncEditorFromCurrentState env False)
                Left err | fromDelete && isNotFoundError err -> do
                    for_ (currentUserId st) $ \ uid ->
                        io_ (env.offlineStore.clearPwaLastOpenedDoc (toText st.routing.appBasePath) (Just uid) (Just docId))
                    modify $ \ s -> clearDirtyFlags s
                        { selectedDocument        = Nothing
                        , draft                   = emptyEditorDraft
                        , editorViewMode          = ModeEdit
                        , splitFallbackSuppressed = False
                        , editorStats             = emptyEditorStats
                        , cursorPositions        = Map.delete docId s.cursorPositions
                        , dirtyCursorDocIds      = Set.delete docId s.dirtyCursorDocIds
                        , cursorTouchedInSession = Set.delete docId s.cursorTouchedInSession
                        , cursorNeedsStamp       = Set.delete docId s.cursorNeedsStamp
                        , docViewModes           = Map.delete docId s.docViewModes
                        , viewModeTouchedDocIds  = Set.delete docId s.viewModeTouchedDocIds
                        , writingStats = s.writingStats { writingGoals           = Map.delete docId s.writingStats.writingGoals }
                        , inspectorTab = Nothing
                        , extRuntime = s.extRuntime
                            { lintDiagnostics     = []
                            , extParamPrompt      = Nothing
                            }
                        , mobilePane          = PaneList
                        }
                        & setStickyNotice env.messages.noticeOtherTabDeleted
                    for_ (currentUserId st) $ \ uid ->
                        io_ $ do
                            env.offlineStore.deleteCursorPosition uid docId
                            env.offlineStore.deleteDocViewMode uid docId
                    resetEditorForDocumentLeave env
                    syncBrowserUrl env HistoryReplace RouteHome
                Left _ -> pure ()

-- | 'TabPendingReloaded' アクションを処理する: 他タブ通知に伴うキャッシュサマリ・未同期キュー・競合退避の再読込結果 (認証世代, 各結果)
handleTabPendingReloaded ::
       ClientEnv
    -> SessionSeq
    -> Either Text [CachedDocumentSummary]
    -> Either Text [PendingSyncSave]
    -> Either Text [SyncConflict]
    -> Effect () () ClientState ClientAction
handleTabPendingReloaded env seqNo eSummaries ePending eConflicts = do
    st <- get
    case currentUserId st of
        Just uid | seqNo == st.authSessionSeq -> do
            modify $ \ s ->
                let loadedSummaries :: Map DocumentId CachedDocumentSummary
                    loadedSummaries = case eSummaries of
                        Right items -> Map.fromList [ (cs.summary.id, cs) | cs <- items, cs.ownerId == uid ]
                        Left _      -> Map.empty

                    nextSummariesMap :: Map DocumentId CachedDocumentSummary
                    nextSummariesMap =
                        if isRight eSummaries
                            then Map.union loadedSummaries s.cachedDocSummaries
                            else s.cachedDocSummaries

                    loadedPending :: Map DocumentId PendingSyncSave
                    loadedPending = case ePending of
                        Right items -> Map.fromList [ (ps.docId, ps) | ps <- items, ps.ownerId == uid ]
                        Left _      -> s.pendingSaves

                    nextPending :: Map DocumentId PendingSyncSave
                    nextPending =
                        if isJust s.syncingDocId || s.pendingOfflineWrites > 0
                            then mergeLoadedPendingSaves s.pendingSaves loadedPending
                            else loadedPending

                    nextConflicts :: Map DocumentId SyncConflict
                    nextConflicts = case eConflicts of
                        Right items -> Map.fromList [ (sc.docId, sc) | sc <- items, sc.ownerId == uid ]
                        Left _      -> s.syncConflicts

                    -- 他タブで更新された文書の旧メモリ LRU キャッシュが最新サマリ・本文検索をシャドウしないよう追い出す
                    updatedIds :: Set DocumentId
                    updatedIds = Set.union (Map.keysSet loadedSummaries) (Map.keysSet loadedPending)

                    base :: ClientState
                    base = s
                        { cachedDocuments    = Map.withoutKeys s.cachedDocuments updatedIds
                        , cachedDocSummaries = nextSummariesMap
                        , pendingSaves       = nextPending
                        , syncConflicts      = nextConflicts
                        }

                    cachedTags :: [Tag]
                    cachedTags = collectCachedTagsByStatus uid base.filterState.status nextSummariesMap
                    cachedFolderRes :: FolderListResponse
                    cachedFolderRes = collectFolderListFromSummaries uid base.filterState.status nextSummariesMap
                in  if base.isServingOfflineCache
                        then
                            let activeSummaries :: [DocumentSummary]
                                activeSummaries = filterOfflineSummariesForState uid base
                            in  base
                                    { documentSummaries    = activeSummaries
                                    , totalDocuments       = length activeSummaries
                                    , availableTags        = cachedTags
                                    , availableFolders     = cachedFolderRes.folders
                                    , folderCountsResponse = cachedFolderRes
                                    }
                        else base
            stAfter <- get
            when stAfter.isServingOfflineCache $
                let q :: Text
                    q = Txt.strip stAfter.filterState.searchInput
                in  unless (Txt.null q) $
                        io (OfflineSyncAct . OfflineBodySearchFinished seqNo stAfter.listRequestSeq <$> env.offlineStore.searchCachedDocumentsWithMatches uid q)
            when (stAfter.networkStatus == NetworkOnline
                    && not (Map.null stAfter.pendingSaves)
                    && isNothing stAfter.syncingDocId
                    && not stAfter.syncLockHeld
                    && not stAfter.syncLockRequesting) $
                triggerSyncNext env
        _ -> pure ()

-- | 'OfflineBodySearchFinished' アクションを処理する: オフライン検索時に IndexedDB カーソル走査で見つかった本文一致文書 ID 一覧とスニペットマップ (認証世代, 一覧世代, 結果)
handleOfflineBodySearchFinished ::
       SessionSeq
    -> ReqSeq DocsListTag
    -> Either Text OfflineBodySearchResult
    -> Effect () () ClientState ClientAction
handleOfflineBodySearchFinished seqNo reqSeq eSearchRes = do
    st <- get
    case (currentUserId st, eSearchRes) of
        (Just uid, Right searchRes)
            | seqNo == st.authSessionSeq
                && reqSeq == st.listRequestSeq
                && st.isServingOfflineCache ->
                modify $ \ s ->
                    let matchedIds :: [DocumentId]
                        matchedIds = searchRes.obsDocIds

                        matchedSet :: Set DocumentId
                        matchedSet = Set.fromList matchedIds

                        -- ステータス・タグ・フォルダ・形式・ピン留め条件を維持しつつ、IndexedDB 本文検索結果を合成する。
                        -- 除外語 (-term) がある場合はメモリ上に本文がない文書のうち本文に除外語を含む偽陽性を排除するため、
                        -- メモリ上本文キャッシュの厳密結果と IndexedDB 全文検索の一致集合で再構築する。
                        offlineFlt :: OfflineDocumentFilter
                        offlineFlt = filterStateToOfflineFilter s.filterState

                        offlineFltNoSearch :: OfflineDocumentFilter
                        offlineFltNoSearch = offlineFlt { offlineRawSearch = "" }

                        parsedSearch :: ParsedSearchQuery
                        parsedSearch = parseSearchQueryText (Txt.strip s.filterState.searchInput)

                        candidateSummaries :: [CachedDocumentSummary]
                        candidateSummaries =
                            [ cs
                            | (docId, cs) <- Map.toList s.cachedDocSummaries
                            , Set.member docId matchedSet
                            , not (Map.member docId s.cachedDocuments)
                            ]

                        bodyMatchedSummaries :: [DocumentSummary]
                        bodyMatchedSummaries = filterCachedSummariesByFilter
                            uid
                            offlineFltNoSearch
                            candidateSummaries

                        combinedMap :: Map DocumentId DocumentSummary
                        combinedMap
                            | not (null parsedSearch.excludeTerms) =
                                let memMatched :: [DocumentSummary]
                                    memMatched = filterCachedDocumentsByFilter uid offlineFlt (Map.elems s.cachedDocuments)
                                in  Map.fromList [ (item.id, item) | item <- bodyMatchedSummaries <> memMatched ]
                            | otherwise =
                                Map.fromList [ (item.id, item) | item <- s.documentSummaries <> bodyMatchedSummaries ]

                        merged :: [DocumentSummary]
                        merged = sortDocumentSummaries s.filterState.sortOrder (Map.elems combinedMap)

                        mergedIds :: Set DocumentId
                        mergedIds = Map.keysSet combinedMap

                        memMatches :: Map DocumentId SearchMatchInfo
                        memMatches = computeOfflineSearchMatches uid offlineFlt (Map.elems s.cachedDocuments)

                        idbMatches :: Map DocumentId SearchMatchInfo
                        idbMatches = Map.filterWithKey
                            (\ did _ -> Set.member did mergedIds && not (Map.member did s.cachedDocuments))
                            searchRes.obsMatches

                        mergedMatches :: Map DocumentId SearchMatchInfo
                        mergedMatches = Map.union memMatches idbMatches
                    in  s
                            { documentSummaries = merged
                            , savedSearch = s.savedSearch { listSearchMatches = mergedMatches }
                            , totalDocuments    = length merged
                            }
        _ -> pure ()

-- | 'StoredDraftProbed' アクションを処理する: 起動時の複数孤立ドラフト検出用バックグラウンド GET 応答 (認証世代, 文書 ID, 結果)
handleStoredDraftProbed ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleStoredDraftProbed env seqNo docId eDoc =
    guardAuthResponse env seqNo eDoc $
        case eDoc of
            Left err | isNotFoundError err ->
                modify $ \ s -> case Map.lookup docId s.storedDrafts of
                    Just sd -> s { orphanedDrafts = Map.insert docId sd s.orphanedDrafts }
                    Nothing -> s
            _ -> pure ()

-- | 'SyncConflictPersisted' アクションを処理する: 競合退避レコードの IndexedDB 書き込み完了応答 (失敗時ロールバック用)
handleSyncConflictPersisted ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Either Text ()
    -> Effect () () ClientState ClientAction
handleSyncConflictPersisted env seqNo docId eWrite = do
    st <- get
    when (seqNo == st.authSessionSeq) $ case eWrite of
        Right () ->
            modify $ \ s -> s
                { pendingOfflineWrites     = max 0 (s.pendingOfflineWrites - 1)
                , failedOfflineWriteDocIds = Set.delete docId s.failedOfflineWriteDocIds
                , conflictWriteRollbacks   = Map.delete docId s.conflictWriteRollbacks
                }
        Left errMsg ->
            modify $ \ s ->
                let mRollback :: Maybe (Maybe PendingSyncSave, Maybe SyncConflict)
                    mRollback = Map.lookup docId s.conflictWriteRollbacks

                    restoredPending :: Map DocumentId PendingSyncSave
                    restoredPending = case mRollback of
                        Just (Just prevPs, _) -> Map.insert docId prevPs s.pendingSaves
                        Just (Nothing, _)     -> Map.delete docId s.pendingSaves
                        Nothing               -> s.pendingSaves

                    restoredConflicts :: Map DocumentId SyncConflict
                    restoredConflicts = case mRollback of
                        Just (_, Just prevSc) -> Map.insert docId prevSc s.syncConflicts
                        Just (_, Nothing)     -> Map.delete docId s.syncConflicts
                        Nothing               -> s.syncConflicts
                in  s
                        { pendingSaves             = restoredPending
                        , syncConflicts            = restoredConflicts
                        , conflictWriteRollbacks   = Map.delete docId s.conflictWriteRollbacks
                        , pendingOfflineWrites     = max 0 (s.pendingOfflineWrites - 1)
                        , failedOfflineWriteDocIds = Set.insert docId s.failedOfflineWriteDocIds
                        , lastError                = Just (env.messages.errOfflinePersistPrefix <> " (" <> errMsg <> ")")
                        , statusNotice             = Nothing
                        }

-- | 'SyncItemCompleted' アクションを処理する: 未同期保存キュー 1 件分の @PUT /api/documents/{id}@ 結果受信 (認証世代, 文書 ID, 結果)
handleSyncItemCompleted ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleSyncItemCompleted env seqNo docId eDoc =
    guardAuthResponse env seqNo eDoc $ do
        stBefore <- get
        when (stBefore.syncingDocId == Just docId) $ case eDoc of
            Right doc -> do
                let idChanged :: Bool
                    idChanged = docId /= doc.id

                    isSameSelected :: Bool
                    isSameSelected =
                        fmap (.id) stBefore.selectedDocument == Just docId
                            || fmap (.id) stBefore.selectedDocument == Just doc.id

                    mSentItem :: Maybe PendingSyncSave
                    mSentItem = stBefore.syncingItem <|> Map.lookup docId stBefore.pendingSaves

                    sentDraft :: EditorDraft
                    sentDraft = case mSentItem of
                        Just ps -> draftFromPendingSave ps
                        Nothing -> draftFromDocument doc

                    mergedDraft :: EditorDraft
                    mergedDraft =
                        if isSameSelected
                            then mergeDraftAfterSave sentDraft (draftFromDocument doc) stBefore.draft
                            else stBefore.draft

                    stillDirty :: Bool
                    stillDirty = isSameSelected && (stBefore.hasPendingEditorBody || isDraftDirty doc mergedDraft)

                    -- 同期通信中に実質ペイロードが異なる新しい未同期保存が積まれていた場合は削除せず最新 baseRevision へ引き継ぐ
                    mSupersededPending :: Maybe PendingSyncSave
                    mSupersededPending = case (mSentItem, Map.lookup docId stBefore.pendingSaves) of
                        (Just sent, Just cur)
                            | hasPendingSavePayloadDiff sent cur -> Just PendingSyncSave
                                { docId         = doc.id
                                , ownerId       = cur.ownerId
                                , title         = cur.title
                                , body          = cur.body
                                , format        = cur.format
                                , folder        = cur.folder
                                , tags          = cur.tags
                                , isPinned      = cur.isPinned
                                , baseRevision  = doc.revision
                                , baseUpdatedAt = Just doc.updatedAt
                                , baseMetadata  = Just (BaseMetadataSnapshot doc.folder doc.tags (Just doc.isPinned))
                                , isLocalCreate = False
                                , queuedAt      = cur.queuedAt
                                , revisionNote  = cur.revisionNote
                                , snapshotLabel = cur.snapshotLabel
                                }
                        _ -> Nothing
                modify $ \ s ->
                    let basePending :: Map DocumentId PendingSyncSave
                        basePending = Map.delete docId (Map.delete doc.id s.pendingSaves)

                        nextPending :: Map DocumentId PendingSyncSave
                        nextPending = case mSupersededPending of
                            Just newer -> Map.insert doc.id newer basePending
                            Nothing    -> basePending

                        nextCached :: Map DocumentId CachedDocument
                        nextCached = if idChanged then Map.delete docId s.cachedDocuments else s.cachedDocuments

                        nextCachedSummaries :: Map DocumentId CachedDocumentSummary
                        nextCachedSummaries = if idChanged then Map.delete docId s.cachedDocSummaries else s.cachedDocSummaries

                        nextStoredDrafts :: Map DocumentId StoredDraft
                        nextStoredDrafts =
                            let cleanedOld :: Map DocumentId StoredDraft
                                cleanedOld = Map.delete docId s.storedDrafts
                            in  if isSameSelected
                                    then
                                        if stillDirty
                                            then cleanedOld
                                            else Map.delete doc.id cleanedOld
                                    else case (idChanged, Map.lookup docId s.storedDrafts) of
                                        (True, Just oldDraft) ->
                                            let migrated :: StoredDraft
                                                migrated = StoredDraft
                                                    { docId         = doc.id
                                                    , ownerId       = oldDraft.ownerId
                                                    , titleInput    = oldDraft.titleInput
                                                    , body          = oldDraft.body
                                                    , format        = oldDraft.format
                                                    , folderInput   = oldDraft.folderInput
                                                    , tagsInput     = oldDraft.tagsInput
                                                    , baseUpdatedAt = doc.updatedAt
                                                    , savedAt       = oldDraft.savedAt
                                                    }
                                            in  Map.insert doc.id migrated cleanedOld
                                        _ -> Map.delete doc.id cleanedOld

                        nextConflicts :: Map DocumentId SyncConflict
                        nextConflicts = Map.delete docId (Map.delete doc.id s.syncConflicts)

                        summary :: DocumentSummary
                        summary = toDocumentSummary doc

                        nextSummaries :: [DocumentSummary]
                        nextSummaries = case s.filterState.status of
                            StatusTrashed -> s.documentSummaries
                            _             ->
                                if any (\ item -> item.id == docId || item.id == doc.id) s.documentSummaries
                                    then sortDocumentSummaries s.filterState.sortOrder (summary : filter (\ item -> item.id /= docId && item.id /= doc.id) s.documentSummaries)
                                    else s.documentSummaries
                    in  (if isSameSelected then syncDirtyFlagsKeepPending else id) s
                            { syncingDocId             = Nothing
                            , syncingItem              = Nothing
                            , syncSkippedDocIds        = Set.delete docId (Set.delete doc.id s.syncSkippedDocIds)
                            , pendingSaves             = nextPending
                            , pendingOfflineWrites     = s.pendingOfflineWrites + 1
                            , failedOfflineWriteDocIds = Set.delete docId (Set.delete doc.id s.failedOfflineWriteDocIds)
                            , pendingSaveRollbacks     = Map.delete docId (Map.delete doc.id s.pendingSaveRollbacks)
                            , conflictWriteRollbacks   = Map.delete docId (Map.delete doc.id s.conflictWriteRollbacks)
                            , cachedDocuments          = nextCached
                            , cachedDocSummaries = nextCachedSummaries
                            , storedDrafts       = nextStoredDrafts
                            , cursorPositions    =
                                if idChanged
                                    then maybe s.cursorPositions (\ uid -> renameCursorPositionInMap uid docId doc.id s.cursorPositions) (currentUserId s)
                                    else s.cursorPositions
                            , dirtyCursorDocIds  =
                                if idChanged && (Set.member docId s.dirtyCursorDocIds || Map.member docId s.cursorPositions)
                                    then Set.insert doc.id (Set.delete docId s.dirtyCursorDocIds)
                                    else s.dirtyCursorDocIds
                            , cursorTouchedInSession =
                                if idChanged
                                    then renameDocIdInSet docId doc.id s.cursorTouchedInSession
                                    else s.cursorTouchedInSession
                            , cursorNeedsStamp         =
                                if idChanged
                                    then renameDocIdInSet docId doc.id s.cursorNeedsStamp
                                    else s.cursorNeedsStamp
                            , docViewModes             =
                                if idChanged
                                    then renameDocViewModeInMap docId doc.id s.docViewModes
                                    else s.docViewModes
                            , viewModeTouchedDocIds    =
                                if idChanged
                                    then renameDocIdInSet docId doc.id s.viewModeTouchedDocIds
                                    else s.viewModeTouchedDocIds
                            , writingStats = s.writingStats
                                { writingGoals             =
                                if idChanged
                                    then renameWritingGoalInMap docId doc.id s.writingStats.writingGoals
                                    else s.writingStats.writingGoals
                                }
                            , quickPalette = s.quickPalette
                                { recentDocIds       =
                                if idChanged
                                    then renameMruItem docId doc.id s.quickPalette.recentDocIds
                                    else s.quickPalette.recentDocIds
                                }
                            , syncConflicts      = nextConflicts
                            , documentSummaries  = nextSummaries
                            , selectedDocument   = if isSameSelected then Just doc else s.selectedDocument
                            , draft              = mergedDraft
                            , openingDocumentId  =
                                if idChanged && s.openingDocumentId == Just docId
                                    then Just doc.id
                                    else s.openingDocumentId
                            , routing = s.routing
                                { pendingDeepLinkDocId =
                                if idChanged && s.routing.pendingDeepLinkDocId == Just docId
                                    then Just doc.id
                                    else s.routing.pendingDeepLinkDocId
                                }
                            , restoredDraftDocId =
                                if idChanged && s.restoredDraftDocId == Just docId
                                    then if stillDirty then Just doc.id else Nothing
                                    else s.restoredDraftDocId
                            , editorSyncVersion  = if isSameSelected && not stillDirty then s.editorSyncVersion + 1 else s.editorSyncVersion
                            , editorStats        = if isSameSelected && not stillDirty then computeTextStats (toText doc.body) else s.editorStats
                            , connectionStatus   = ConnOnline
                            , networkStatus      = NetworkOnline
                            , syncRetryAttempt   = 0
                            , syncRetrySeq       = nextReqSeq s.syncRetrySeq
                            , lastError          =
                                let nextSkipped :: Set DocumentId
                                    nextSkipped = Set.delete docId (Set.delete doc.id s.syncSkippedDocIds)
                                in  if Set.null nextSkipped then Nothing else s.lastError
                            }
                            & (if Map.null nextPending then setAutoDismissNotice env.messages.noticeSyncCompleted else id)
                cacheDocumentLocally env doc
                when (idChanged && Map.member docId stBefore.writingStats.writingGoals) $ do
                    modify (\ s -> s { prefsSync = s.prefsSync { userPrefsMutationSeq = nextReqSeq s.prefsSync.userPrefsMutationSeq } })
                    persistCurrentUserPrefs env
                stPostSync <- get
                let mMigratedDraft :: Maybe StoredDraft
                    mMigratedDraft =
                        if idChanged && not isSameSelected
                            then Map.lookup doc.id stPostSync.storedDrafts
                            else Nothing
                io $ do
                    let mUid :: Maybe UserId
                        mUid = currentUserId stPostSync
                    eWrite <- case mSupersededPending of
                        Just newer -> do
                            res <- env.offlineStore.putPendingSave newer
                            when (idChanged && isRight res) $
                                for_ mUid (\ uid -> env.offlineStore.deletePendingSave uid docId)
                            pure res
                        Nothing -> do
                            for_ mUid (\ uid -> env.offlineStore.deletePendingSave uid docId)
                            pure (Right ())
                    for_ mUid $ \ uid -> do
                        env.offlineStore.deleteSyncConflict uid docId
                        when idChanged $ do
                            env.offlineStore.deleteCachedDocument uid docId
                            env.offlineStore.deleteSyncConflict uid doc.id
                            env.draftStorage.deleteStoredDraft uid docId
                            env.offlineStore.renameCursorPosition uid docId doc.id
                            env.offlineStore.renameDocViewMode uid docId doc.id
                    for_ mMigratedDraft env.draftStorage.scheduleSaveDraft
                    when (isSameSelected && not stillDirty) $
                        for_ mUid (\ uid -> env.draftStorage.deleteStoredDraft uid doc.id)
                    pure (OfflineSyncAct (OfflineWriteChecked seqNo (Just doc.id) eWrite))
                when isSameSelected $ do
                    when idChanged $ do
                        io_ (env.sendEditorCmd (CmdRenameDocumentId (toText docId) (toText doc.id)))
                        when (isShowingDocumentUrl stPostSync) $
                            syncBrowserUrl env HistoryReplace (RouteDocument doc.id)
                    if stillDirty
                        then syncLocalDraftForCurrentState env
                        else syncEditorFromCurrentState env False
                -- 同期中に別経路 (自動ドラフト復元・一覧クリック・popstate) で同文書を開き始めていた場合、
                -- 後着の古い CachedDocumentLoaded を待たず最新サーバ確定版で即座に開き切る。
                when (not isSameSelected && stBefore.openingDocumentId == Just docId) $ do
                    let effectiveDoc :: Document
                        effectiveDoc = maybe doc (`applyPendingSaveToDocument` doc) mSupersededPending

                        mHistoryMode :: Maybe HistoryMode
                        mHistoryMode = if idChanged then Just HistoryReplace else stBefore.routing.openingHistoryMode
                    modify $ \ s ->
                        applyDocumentLoaded env.messages doc.id (Right effectiveDoc) (s { openingDocumentId = Just doc.id })
                    for_ mHistoryMode (\ mode -> syncBrowserUrl env mode (RouteDocument doc.id))
                    syncEditorForOpen env False
                stAfter <- get
                for_ (currentUserId stAfter) $ \ uid -> do
                    when idChanged $
                        io_ (env.offlineStore.promotePwaLastOpenedDoc (toText stAfter.routing.appBasePath) uid docId doc.id)
                    io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid (if idChanged then Just docId else Nothing) doc.id doc.revision))
                flushDirtyCursorsToServer env
                if Map.null stAfter.pendingSaves
                    then do
                        releaseSyncLockIfHeld env
                        reloadDocumentsForCurrentFilter env
                        reloadTagsAndFolders env
                    else triggerSyncNext env
            Left err
                | isNetworkError err -> do
                    modify $ \ s -> s
                        { syncingDocId  = Nothing
                        , syncingItem   = Nothing
                        , networkStatus = NetworkOffline
                        }
                    releaseSyncLockIfHeld env
                    scheduleReconnectProbeIfOnline env
                | isConflictError err || isNotFoundError err || isPermanentSyncError err -> do
                    let reasonText :: Text
                        reasonText
                            | isNotFoundError err        = env.messages.errSyncNotFoundReason
                            | isDocumentInTrashError err = env.messages.errSyncInTrashReason
                            | isConflictError err        = env.messages.errSyncConflictReason
                            | otherwise                  = env.messages.errSyncPermanentPrefix <> formatApiClientError env.messages err

                        conflictKind :: ConflictKind
                        conflictKind
                            | isNotFoundError err        = ConflictServerNotFound
                            | isDocumentInTrashError err = ConflictInTrash
                            | isConflictError err        = ConflictRevisionMismatch
                            | otherwise                  = ConflictPermanentRejected
                    case stBefore.syncingItem <|> Map.lookup docId stBefore.pendingSaves of
                        Nothing ->
                            modify (\ s -> s { syncingDocId = Nothing, syncingItem = Nothing })
                        Just pendingItem -> do
                            let provisionalConflict :: SyncConflict
                                provisionalConflict = SyncConflict
                                    { docId      = docId
                                    , ownerId    = pendingItem.ownerId
                                    , localSave  = pendingItem
                                    , detectedAt = pendingItem.queuedAt
                                    , reason     = reasonText
                                    , kind       = conflictKind
                                    }
                            modify $ \ s -> s
                                { syncingDocId           = Nothing
                                , syncingItem            = Nothing
                                , syncSkippedDocIds      = Set.delete docId s.syncSkippedDocIds
                                , pendingSaves           = Map.delete docId s.pendingSaves
                                , syncConflicts          = Map.insert docId provisionalConflict s.syncConflicts
                                , conflictWriteRollbacks = Map.insertWith (\ _ old -> old) docId (Map.lookup docId s.pendingSaves, Map.lookup docId s.syncConflicts) s.conflictWriteRollbacks
                                , pendingOfflineWrites   = s.pendingOfflineWrites + 1
                                , lastError              = Nothing
                                }
                            io $ do
                                when (isNotFoundError err || isDocumentInTrashError err) $
                                    env.offlineStore.clearPwaLastOpenedDoc (toText stBefore.routing.appBasePath) (Just pendingItem.ownerId) (Just docId)
                                now <- env.getCurrentUtcTime
                                eWrite <- env.offlineStore.putSyncConflict provisionalConflict { detectedAt = now }
                                when (isRight eWrite) $ do
                                    env.offlineStore.deletePendingSave pendingItem.ownerId docId
                                    env.offlineStore.broadcastTabEvent (TabPendingUpdated pendingItem.ownerId)
                                pure (OfflineSyncAct (SyncConflictPersisted seqNo docId eWrite))
                    stAfter <- get
                    if Map.null stAfter.pendingSaves
                        then do
                            modify (\ s -> s { syncRetryAttempt = 0, syncRetrySeq = nextReqSeq s.syncRetrySeq })
                            releaseSyncLockIfHeld env
                            reloadDocumentsForCurrentFilter env
                        else triggerSyncNext env
                | otherwise -> do
                    -- 5xx 等の一時エラーは当パス内のみスキップして後続文書の同期を継続する (Head-of-line blocking 回避)
                    modify $ \ s -> s
                        { syncingDocId      = Nothing
                        , syncingItem       = Nothing
                        , syncSkippedDocIds = Set.insert docId s.syncSkippedDocIds
                        , lastError         = Just (formatApiClientError env.messages err)
                        }
                    triggerSyncNext env

-- | 'SyncRetryTimerFired' アクションを処理する: 指数バックオフ自動再試行タイマーの発火。
-- オフライン状態かつブラウザがオンライン (@navigator.onLine === true@) の場合は @GET /api/health@ で再接続を確認し、
-- オンライン状態で 5xx/429 スキップ済みキューが残存する場合はスキップ集合を解除して再同期する。
handleSyncRetryTimerFired :: ClientEnv -> SessionSeq -> ReqSeq SyncRetryTag -> Int -> Effect () () ClientState ClientAction
handleSyncRetryTimerFired env authSeq retrySeq attempt = do
    st <- get
    when (authSeq == st.authSessionSeq && retrySeq == st.syncRetrySeq && isJust (currentUserProfile st)) $
        if st.networkStatus == NetworkOffline
            then withSink $ \ sink -> do
                browserOnline <- env.offlineStore.isBrowserOnline
                when browserOnline $ do
                    eHealth <- fetchHealth env.apiClient
                    sink (OfflineSyncAct (SyncReconnectProbed authSeq retrySeq attempt eHealth))
            else when (not (Map.null st.pendingSaves) && not (Set.null st.syncSkippedDocIds)) $ do
                modify (\ s -> s { syncSkippedDocIds = Set.empty })
                triggerSyncNext env

-- | 'SyncReconnectProbed' アクションを処理する: 一時通信エラー後の再接続ヘルスプローブ応答。
-- 疎通回復時はオンライン復帰して未同期キュー・設定同期を再開し、失敗時は上限回数まで指数バックオフで再予約する。
handleSyncReconnectProbed ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq SyncRetryTag
    -> Int
    -> Either ApiClientError HealthStatus
    -> Effect () () ClientState ClientAction
handleSyncReconnectProbed env authSeq retrySeq _attempt eHealth = do
    st <- get
    when (authSeq == st.authSessionSeq && retrySeq == st.syncRetrySeq && isJust (currentUserProfile st)) $
        case eHealth of
            Right health -> do
                modify $ \ s ->
                    let base :: ClientState
                        base = (applyHealthResult env.messages (Right health) s)
                            { syncSkippedDocIds = Set.empty
                            }
                    in  if Map.null base.pendingSaves
                            then base
                                { syncRetryAttempt = 0
                                , syncRetrySeq     = nextReqSeq base.syncRetrySeq
                                }
                            else base
                stOnline <- get
                case stOnline.authState of
                    AuthAuthenticated{} -> do
                        unless (Map.null stOnline.pendingSaves) (triggerSyncNext env)
                        when (stOnline.prefsSync.prefsLocalLoaded || stOnline.prefsSync.prefsDirty || not (Set.null stOnline.dirtyCursorDocIds)) $
                            triggerPreferencesAndCursorsSync env
                    AuthOfflineCached{}
                        | not (isSwrPending stOnline) -> triggerRevalidateOfflineAuth env False
                        | otherwise                   -> pure ()
                    _ -> pure ()
            Left err -> do
                modify (applyHealthResult env.messages (Left err))
                stAfter <- get
                when (stAfter.networkStatus == NetworkOffline) $
                    scheduleReconnectProbeIfOnline env

-- | 'ApplyConflictLocalCopy' アクションを処理する: 競合退避されたローカル変更をエディタへ反映して確認・編集する
handleApplyConflictLocalCopy :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleApplyConflictLocalCopy env docId = do
    st <- get
    case (currentAuthSession st, Map.lookup docId st.syncConflicts) of
        (Just _, Just conflict)
            | conflict.kind /= ConflictServerNotFound && conflict.kind /= ConflictInTrash ->
                if isCurrentDocumentDirty st
                    then modify (\ s -> s { pendingNavigation = Just (NavApplyConflictLocal docId) })
                    else executeNavigation env (NavApplyConflictLocal docId)
        _ -> pure ()

-- | 'ConflictLocalApplyLoaded' アクションを処理する: 競合退避反映前の最新サーバ文書取得応答 (認証世代, 文書 ID, 結果)
handleConflictLocalApplyLoaded ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleConflictLocalApplyLoaded env seqNo docId eDoc =
    guardAuthResponse env seqNo eDoc $ do
        st <- get
        case Map.lookup docId st.syncConflicts of
            Nothing -> pure ()
            Just conflict -> case eDoc of
                Right serverDoc
                    | isTrashed serverDoc ->
                        markConflictInTrash env docId conflict
                    | otherwise -> do
                        cacheDocumentLocally env serverDoc
                        applyConflictToEditor env serverDoc conflict
                Left _ ->
                    case fmap (.document) (Map.lookup docId st.cachedDocuments) of
                        Just cachedDoc
                            | isTrashed cachedDoc -> markConflictInTrash env docId conflict
                            | otherwise           -> applyConflictToEditor env cachedDoc conflict
                        Nothing -> pure ()

-- | 'RecoverConflictAsNewDocument' アクションを処理する: 競合退避されたローカル変更を別名の新規文書としてサーバへ保存する
handleRecoverConflictAsNewDocument :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleRecoverConflictAsNewDocument env docId = do
    st <- get
    case (currentAuthSession st, Map.lookup docId st.syncConflicts) of
        (Just _, Just conflict)
            | st.networkStatus == NetworkOnline
                && not st.isCreatingDocument
                && not st.isImportingDocument ->
                -- 同一文書を開いており、かつ現在のドラフトが退避済みの conflict.localSave と完全一致している場合のみ
                -- 不要な未保存確認モーダルをスキップする (退避後に追記編集がある場合は確認モーダルで保護する)。
                let isUnmodifiedSameConflictDraft :: Bool
                    isUnmodifiedSameConflictDraft =
                        fmap (.id) st.selectedDocument == Just docId
                            && not st.hasPendingEditorBody
                            && case validateEditorDraft st.draft of
                                Right req ->
                                    req.title == conflict.localSave.title
                                        && req.body == conflict.localSave.body
                                        && req.format == conflict.localSave.format
                                        && req.folder == conflict.localSave.folder
                                        && req.tags == conflict.localSave.tags
                                Left _ -> False
                in  if isCurrentDocumentDirty st && not isUnmodifiedSameConflictDraft
                        then modify (\ s -> s { pendingNavigation = Just (NavRecoverConflictAsNew docId) })
                        else executeNavigation env (NavRecoverConflictAsNew docId)
        _ -> pure ()

-- | 'ConflictRecoveredAsNew' アクションを処理する: 競合退避からの別文書作成応答 (認証世代, 元文書 ID, 結果)
handleConflictRecoveredAsNew ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleConflictRecoveredAsNew env seqNo oldDocId eDoc =
    guardAuthResponse env seqNo eDoc $ do
        stBefore <- get
        let shouldReloadList :: Bool
            shouldReloadList = stBefore.pendingListReloadAfterCreate
        modify $ \ s ->
            let base :: ClientState
                base = (applyDocumentCreated env.messages eDoc s)
                    { pendingListReloadAfterCreate = False
                    }
            in  case eDoc of
                    Right _ -> setAutoDismissNotice env.messages.noticeConflictRecovered base
                        { syncConflicts          = Map.delete oldDocId base.syncConflicts
                        , conflictWriteRollbacks = Map.delete oldDocId base.conflictWriteRollbacks
                        , storedDrafts           = Map.delete oldDocId base.storedDrafts
                        , filterState            = if shouldReloadList then defaultFilterState else base.filterState
                        }
                    Left _ -> base
        syncEditorFromCurrentState env False
        case eDoc of
            Right doc -> do
                modify (\ s -> s { routing = s.routing { pendingDeepLinkDocId = Nothing } })
                cacheDocumentLocally env doc
                syncBrowserUrl env HistoryPush (RouteDocument doc.id)
                for_ (currentUserId stBefore) $ \ uid ->
                    io_ $ do
                        env.offlineStore.deleteSyncConflict uid oldDocId
                        env.draftStorage.deleteStoredDraft uid oldDocId
                        env.offlineStore.broadcastTabEvent (TabPendingUpdated uid)
                        env.offlineStore.broadcastTabEvent (TabDocSaved uid Nothing doc.id doc.revision)
                when shouldReloadList (reloadDocumentsForCurrentFilter env)
                reloadTagsAndFolders env
                when (shouldAutoFocusModalInput stBefore) $
                    io_ (env.sendEditorCmd CmdFocus)
            Left _ -> pure ()

-- | 'DismissSyncConflict' アクションを処理する: 競合退避レコードをローカルから破棄する
handleDismissSyncConflict :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleDismissSyncConflict env docId = do
    st <- get
    unless (isSwrPending st) $ do
        let shouldDeleteDraft :: Bool
            shouldDeleteDraft =
                fmap (.id) st.selectedDocument /= Just docId || not (isCurrentDocumentDirty st)
        modify $ \ s -> s
            { syncConflicts            = Map.delete docId s.syncConflicts
            , failedOfflineWriteDocIds = Set.delete docId s.failedOfflineWriteDocIds
            , conflictWriteRollbacks   = Map.delete docId s.conflictWriteRollbacks
            , storedDrafts             = if shouldDeleteDraft then Map.delete docId s.storedDrafts else s.storedDrafts
            , restoredDraftDocId       = if shouldDeleteDraft && s.restoredDraftDocId == Just docId then Nothing else s.restoredDraftDocId
            , staleDraftPrompt         = case s.staleDraftPrompt of
                Just sd | shouldDeleteDraft && sd.docId == docId -> Nothing
                other                                            -> other
            , conflictMerge            = case s.conflictMerge of
                Just (MergeLoading _ mid) | mid == docId      -> Nothing
                Just (MergeReady ms)      | ms.docId == docId -> Nothing
                other                                         -> other
            }
            & setAutoDismissNotice env.messages.noticeConflictDismissed
        for_ (currentUserId st) $ \ uid ->
            io_ $ do
                env.offlineStore.deleteSyncConflict uid docId
                when shouldDeleteDraft (env.draftStorage.deleteStoredDraft uid docId)
                env.offlineStore.broadcastTabEvent (TabPendingUpdated uid)

-- | 'OpenConflictMerge' アクションを処理する: 競合退避レコードに対して 3-way マージ解決モーダルを開く
handleOpenConflictMerge :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleOpenConflictMerge env docId = do
    st <- get
    case (currentAuthSession st, Map.lookup docId st.syncConflicts) of
        (Just _, Just conflict)
            | st.networkStatus == NetworkOnline
                && isNothing st.conflictMerge
                && isMergeableConflict conflict -> do
            let nextSeq :: ReqSeq MergeTag
                nextSeq = nextReqSeq st.mergeRequestSeq

                authSeq :: SessionSeq
                authSeq = st.authSessionSeq
            modify $ \ s -> s
                { mergeRequestSeq = nextSeq
                , conflictMerge   = Just (MergeLoading nextSeq docId)
                , lastError       = Nothing
                }
            withAuthedApi env $ \ api -> do
                eServerDoc <- getDocument api docId
                eBaseRev   <- getDocumentRevision api docId conflict.localSave.baseRevision
                pure (DraftCenterMergeAct (ConflictMergeLoaded authSeq nextSeq docId eServerDoc eBaseRev))
        _ -> pure ()

-- | 'ConflictMergeLoaded' アクションを処理する: 3-way マージ用のサーバ最新版・共通祖先リビジョン取得応答
handleConflictMergeLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq MergeTag
    -> DocumentId
    -> Either ApiClientError Document
    -> Either ApiClientError RevisionDetail
    -> Effect () () ClientState ClientAction
handleConflictMergeLoaded env seqNo reqSeq docId eServerDoc eBaseRev = do
    let firstAuthErr :: Either ApiClientError ()
        firstAuthErr = case (eServerDoc, eBaseRev) of
            (Left err, _) | isUnauthorizedError err || isAuthMismatchError err -> Left err
            (_, Left err) | isUnauthorizedError err || isAuthMismatchError err -> Left err
            _                                                                  -> Right ()
    guardAuthResponse env seqNo firstAuthErr $ do
        st <- get
        case (st.conflictMerge, Map.lookup docId st.syncConflicts) of
            (Just (MergeLoading activeSeq activeDocId), Just conflict)
                | activeSeq == reqSeq && activeDocId == docId ->
                    case (eServerDoc, eBaseRev) of
                        (Right serverDoc, _) | isTrashed serverDoc ->
                            markConflictInTrash env docId conflict
                        (Right serverDoc, Right baseDetail) -> do
                            let outcome :: MergeOutcome
                                outcome = mergeThreeWay
                                    (toText baseDetail.body)
                                    (toText conflict.localSave.body)
                                    (toText serverDoc.body)

                                session :: MergeSession
                                session = MergeSession
                                    { docId                 = docId
                                    , baseRevision          = conflict.localSave.baseRevision
                                    , baseTitle             = baseDetail.title
                                    , baseFormat            = baseDetail.format
                                    , serverDocument        = serverDoc
                                    , localSave             = conflict.localSave
                                    , baseBody              = baseDetail.body
                                    , mergeOutcome          = outcome
                                    , choices               = Map.empty
                                    , metadataChoices       = initialMergeMetadataChoices baseDetail conflict.localSave serverDoc
                                    , isSavingMerge         = False
                                    , isSavingAsNew         = False
                                    , expandedCleanRegions  = Set.empty
                                    , lastJumpedConflictIdx = Nothing
                                    , activeConflictIdx     = if outcome.conflictCount > 0 then Just zeroConflictIndex else Nothing
                                    , mergeViewTab          = MergeTabResolve
                                    , compareBaseline       = MergeCompareOursVsTheirs
                                    , previewBaseline       = MergePreviewVsServer
                                    , previewDiffLineLimit  = defaultDiffLineLimit
                                    }
                            modify $ \ s -> s
                                { conflictMerge = Just (MergeReady session)
                                , lastError     = Nothing
                                }
                        (Left err, _) ->
                            modify $ \ s -> s
                                { conflictMerge = Nothing
                                , lastError     = Just (formatApiClientError env.messages err)
                                }
                        (_, Left err) ->
                            modify $ \ s -> s
                                { conflictMerge = Nothing
                                , lastError     = Just (formatApiClientError env.messages err)
                                }
            _ -> pure ()

-- | 'SelectMergeChoice' アクションを処理する: 3-way マージ内の特定競合ブロックの解決方針を選択する
handleSelectMergeChoice :: ConflictIndex -> ConflictChoice -> Effect () () ClientState ClientAction
handleSelectMergeChoice idx choice =
    modify $ \ s -> case s.conflictMerge of
        Just (MergeReady ms) | not ms.isSavingMerge && not ms.isSavingAsNew ->
            s
                { conflictMerge = Just (MergeReady ms
                    { choices           = Map.insert idx choice ms.choices
                    , activeConflictIdx = Just idx
                    })
                , lastError     = Nothing
                }
        _ -> s

-- | 'SelectMergeMetadataChoice' アクションを処理する: 3-way マージ内の特定メタデータ項目 (タイトル・形式・フォルダ・タグ) の採用方針を選択する
handleSelectMergeMetadataChoice :: MetadataField -> MetadataChoice -> Effect () () ClientState ClientAction
handleSelectMergeMetadataChoice field metaChoice =
    modify $ \ s -> case s.conflictMerge of
        Just (MergeReady ms) | not ms.isSavingMerge && not ms.isSavingAsNew ->
            s
                { conflictMerge = Just (MergeReady ms { metadataChoices = Map.insert field metaChoice ms.metadataChoices })
                , lastError     = Nothing
                }
        _ -> s

-- | 'SelectAllMergeChoices' アクションを処理する: 3-way マージ内の全競合ブロックへ一括で解決方針を設定する
handleSelectAllMergeChoices :: ConflictChoice -> Effect () () ClientState ClientAction
handleSelectAllMergeChoices choice =
    modify $ \ s -> case s.conflictMerge of
        Just (MergeReady ms) | not ms.isSavingMerge && not ms.isSavingAsNew ->
            let allChoices :: Map ConflictIndex ConflictChoice
                allChoices = Map.fromList [ (cb.conflictIndex, choice) | MergeConflict cb <- ms.mergeOutcome.regions ]

                nextMeta :: Map MetadataField MetadataChoice
                nextMeta = case choice of
                    ChooseOurs ->
                        -- 一括「自分の変更を採用」でも、ローカル未変更・サーバ側のみ変更されたメタデータは保護する。
                        let pickOursProtected :: Eq a => Maybe a -> a -> a -> MetadataChoice
                            pickOursProtected (Just baseVal) oursVal theirsVal
                                | oursVal == baseVal && theirsVal /= baseVal = MetaChooseTheirs
                            pickOursProtected _ _ _ = MetaChooseOurs
                        in  Map.fromList
                                [ (MetaFieldTitle,  pickOursProtected (Just ms.baseTitle)  ms.localSave.title  ms.serverDocument.title)
                                , (MetaFieldFormat, pickOursProtected (Just ms.baseFormat) ms.localSave.format ms.serverDocument.format)
                                , (MetaFieldFolder, pickOursProtected (fmap (.folder) ms.localSave.baseMetadata) ms.localSave.folder ms.serverDocument.folder)
                                , (MetaFieldTags,   pickOursProtected (fmap (.tags)   ms.localSave.baseMetadata) ms.localSave.tags   ms.serverDocument.tags)
                                , (MetaFieldPinned, case ms.localSave.isPinned of
                                    Just localPin -> pickOursProtected (ms.localSave.baseMetadata >>= (.isPinned)) localPin ms.serverDocument.isPinned
                                    Nothing       -> MetaChooseTheirs
                                  )
                                ]
                    ChooseTheirs -> Map.fromList
                        [ (MetaFieldTitle,  MetaChooseTheirs)
                        , (MetaFieldFormat, MetaChooseTheirs)
                        , (MetaFieldFolder, MetaChooseTheirs)
                        , (MetaFieldTags,   MetaChooseTheirs)
                        , (MetaFieldPinned, MetaChooseTheirs)
                        ]
                    _ -> ms.metadataChoices
            in  s
                    { conflictMerge = Just (MergeReady ms { choices = allChoices, metadataChoices = nextMeta })
                    , lastError     = Nothing
                    }
        _ -> s

-- | 'SaveResolvedMerge' アクションを処理する: 3-way マージ結果をサーバへ保存 (@PUT /api/documents/{id}@ with @base_revision@) する
handleSaveResolvedMerge :: ClientEnv -> Effect () () ClientState ClientAction
handleSaveResolvedMerge env = do
    st <- get
    case (currentAuthSession st, st.conflictMerge) of
        (Just session, Just (MergeReady ms)) | not ms.isSavingMerge && not ms.isSavingAsNew ->
            case resolveMergeOutcome ms.choices ms.mergeOutcome of
                Left _ ->
                    modify (\ s -> s { lastError = Just env.messages.errMergeUnresolved })
                Right mergedText ->
                    case validateDocumentBody (DocumentBody mergedText) of
                        Left vErr ->
                            modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                        Right validBody -> do
                            let (resolvedTitle, resolvedFormat, resolvedFolder, resolvedTags, resolvedPinned) =
                                    resolveMergeMetadata ms

                                updateReq :: UpdateDocumentRequest
                                updateReq = UpdateDocumentRequest
                                    { title         = resolvedTitle
                                    , body          = validBody
                                    , format        = resolvedFormat
                                    , folder        = resolvedFolder
                                    , tags          = resolvedTags
                                    , isPinned      = resolvedPinned
                                    , baseRevision  = Just ms.serverDocument.revision
                                    , baseUpdatedAt = Just ms.serverDocument.updatedAt
                                    , revisionNote  = ms.localSave.revisionNote
                                    , snapshotLabel = ms.localSave.snapshotLabel
                                    }
                            modify $ \ s -> s
                                { conflictMerge = Just (MergeReady ms { isSavingMerge = True })
                                , lastError     = Nothing
                                }
                            withAuthedApi env (\ api -> DraftCenterMergeAct . ConflictMergeSaved st.authSessionSeq ms.docId <$> updateDocument api session.csrfToken ms.docId updateReq)
        _ -> pure ()

-- | 'ConflictMergeSaved' アクションを処理する: 3-way マージ保存の応答受信 (認証世代, 文書 ID, 結果)
handleConflictMergeSaved ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleConflictMergeSaved env seqNo docId eDoc =
    guardAuthResponse env seqNo eDoc $ do
        stBefore <- get
        case eDoc of
            Right doc -> do
                let openingFresh :: Bool
                    openingFresh = isNothing stBefore.selectedDocument

                    shouldOpenOrSync :: Bool
                    shouldOpenOrSync =
                        openingFresh
                            || fmap (.id) stBefore.selectedDocument == Just doc.id

                    isNarrow :: Bool
                    isNarrow = stBefore.isNarrowViewport || stBefore.isCompactViewport

                    (nextMode, nextSplitSuppressed)
                        | openingFresh =
                            resolveDocumentViewMode stBefore.displaySettings isNarrow stBefore.docViewModes doc.id doc.format
                        | shouldOpenOrSync =
                            ( normalizeViewMode doc.format stBefore.editorViewMode
                            , stBefore.splitFallbackSuppressed
                            )
                        | otherwise =
                            (stBefore.editorViewMode, stBefore.splitFallbackSuppressed)

                    enteredPreviewWithSearch :: Bool
                    enteredPreviewWithSearch = openingFresh && nextMode == ModePreview && stBefore.searchPanel.isOpen
                modify $ \ s ->
                    let summary :: DocumentSummary
                        summary = toDocumentSummary doc

                        nextSummaries :: [DocumentSummary]
                        nextSummaries = case s.filterState.status of
                            StatusTrashed -> s.documentSummaries
                            _             ->
                                if any (\ item -> item.id == doc.id) s.documentSummaries
                                    then sortDocumentSummaries s.filterState.sortOrder (summary : filter (\ item -> item.id /= doc.id) s.documentSummaries)
                                    else s.documentSummaries
                        updated :: ClientState
                        updated = (if shouldOpenOrSync then clearDirtyFlags else id) s
                            { conflictMerge            = Nothing
                            , syncConflicts            = Map.delete doc.id s.syncConflicts
                            , pendingSaves             = Map.delete doc.id s.pendingSaves
                            , storedDrafts             = Map.delete doc.id s.storedDrafts
                            , failedOfflineWriteDocIds = Set.delete doc.id s.failedOfflineWriteDocIds
                            , pendingSaveRollbacks     = Map.delete doc.id s.pendingSaveRollbacks
                            , conflictWriteRollbacks   = Map.delete doc.id s.conflictWriteRollbacks
                            , documentSummaries        = nextSummaries
                            , selectedDocument         = if shouldOpenOrSync then Just doc else s.selectedDocument
                            , routing = s.routing { pendingDeepLinkDocId     = if shouldOpenOrSync then Nothing else s.routing.pendingDeepLinkDocId }
                            , draft                    = if shouldOpenOrSync then draftFromDocument doc else s.draft
                            , draftSyncState           = if shouldOpenOrSync then DraftSyncIdle else s.draftSyncState
                            , restoredDraftDocId       = if shouldOpenOrSync then Nothing else s.restoredDraftDocId
                            , staleDraftPrompt         = if shouldOpenOrSync then Nothing else s.staleDraftPrompt
                            , editorSyncVersion        = if shouldOpenOrSync then s.editorSyncVersion + 1 else s.editorSyncVersion
                            , editorStats              = if shouldOpenOrSync then computeTextStats (toText doc.body) else s.editorStats
                            , editorViewMode           = nextMode
                            , splitFallbackSuppressed  = nextSplitSuppressed
                            , searchPanel              = if enteredPreviewWithSearch then s.searchPanel { showReplace = False } else s.searchPanel
                            , canUndo                  = not shouldOpenOrSync && s.canUndo
                            , canRedo                  = not shouldOpenOrSync && s.canRedo
                            , lastError                = Nothing
                            }
                            & setAutoDismissNotice env.messages.noticeMergeSaved
                    in  if enteredPreviewWithSearch
                            then syncPreviewSearchStatus Nothing updated
                            else updated
                when enteredPreviewWithSearch $ do
                    io_ (env.sendEditorCmd CmdClearSearch)
                    unless (Txt.null stBefore.searchPanel.query) $
                        io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)
                cacheDocumentLocally env doc
                stAfter <- get
                for_ (currentUserId stAfter) $ \ uid ->
                    io_ $ do
                        env.offlineStore.deleteSyncConflict uid doc.id
                        env.offlineStore.deletePendingSave uid doc.id
                        env.draftStorage.deleteStoredDraft uid doc.id
                when shouldOpenOrSync $ do
                    syncEditorFromCurrentState env True
                    syncBrowserUrl env HistoryPush (RouteDocument doc.id)
                for_ (currentUserId stAfter) $ \ uid ->
                    io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid Nothing doc.id doc.revision))
                when (stAfter.revisionHistory.isHistoryOpen && stAfter.revisionHistory.documentId == Just doc.id) $
                    loadRevisionListForDocument env doc.id False
                reloadDocumentsForCurrentFilter env
                reloadTagsAndFolders env
            Left err ->
                case stBefore.conflictMerge of
                    Just (MergeReady ms) | ms.docId == docId && isDocumentInTrashError err ->
                        case Map.lookup docId stBefore.syncConflicts of
                            Just conflict -> markConflictInTrash env docId conflict
                            Nothing ->
                                modify $ \ s -> s
                                    { conflictMerge = Nothing
                                    , lastError     = Just env.messages.errSyncInTrashReason
                                    }
                    Just (MergeReady ms) | ms.docId == docId && isConflictError err -> do
                        -- 連続 409 時はユーザーが手動解決・編集済みだった本文とメタデータを保持したまま
                        -- 最新サーバ版を再取得し、再マージセッションへ引き継ぐ。
                        let (resolvedTitle, resolvedFormat, resolvedFolder, resolvedTags, resolvedPinned) = resolveMergeMetadata ms

                            resolvedBody :: DocumentBody
                            resolvedBody = case resolveMergeOutcome ms.choices ms.mergeOutcome of
                                Right mergedTxt -> DocumentBody mergedTxt
                                Left _          -> ms.localSave.body

                            preservedLocal :: PendingSyncSave
                            preservedLocal = PendingSyncSave
                                { docId         = ms.localSave.docId
                                , ownerId       = ms.localSave.ownerId
                                , title         = resolvedTitle
                                , body          = resolvedBody
                                , format        = resolvedFormat
                                , folder        = resolvedFolder
                                , tags          = resolvedTags
                                , isPinned      = resolvedPinned
                                , baseRevision  = ms.serverDocument.revision
                                , baseUpdatedAt = Just ms.serverDocument.updatedAt
                                , baseMetadata  = Just (BaseMetadataSnapshot ms.serverDocument.folder ms.serverDocument.tags (Just ms.serverDocument.isPinned))
                                , isLocalCreate = False
                                , queuedAt      = ms.localSave.queuedAt
                                , revisionNote  = ms.localSave.revisionNote
                                , snapshotLabel = ms.localSave.snapshotLabel
                                }

                            nextMergeSeq :: ReqSeq MergeTag
                            nextMergeSeq = nextReqSeq stBefore.mergeRequestSeq
                        modify $ \ s -> s
                            { mergeRequestSeq = nextMergeSeq
                            , conflictMerge   = Just (MergeReady ms { isSavingMerge = True })
                            , lastError       = Nothing
                            }
                        withAuthedApi env (\ api -> DraftCenterMergeAct . ConflictMergeReloaded seqNo nextMergeSeq docId preservedLocal <$> getDocument api docId)
                    _ ->
                        modify $ \ s -> s
                            { conflictMerge = case s.conflictMerge of
                                Just (MergeReady ms) | ms.docId == docId -> Just (MergeReady ms { isSavingMerge = False })
                                other                                    -> other
                            , lastError     = Just (formatApiClientError env.messages err)
                            }

-- | 'ConflictMergeReloaded' アクションを処理する: 連続 409 時の最新サーバ版再取得応答 (認証世代, マージ世代, 文書 ID, 編集維持済みローカル案, 最新サーバ文書)
handleConflictMergeReloaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq MergeTag
    -> DocumentId
    -> PendingSyncSave
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleConflictMergeReloaded env seqNo reqSeq docId preservedLocal eNewServerDoc =
    guardAuthResponse env seqNo eNewServerDoc $ do
        st <- get
        when (st.mergeRequestSeq == reqSeq) $ case (st.conflictMerge, eNewServerDoc) of
            (Just (MergeReady prevMs), Right newServerDoc) | prevMs.docId == docId ->
                if isTrashed newServerDoc
                    then case Map.lookup docId st.syncConflicts of
                        Just conflict -> markConflictInTrash env docId conflict
                        Nothing ->
                            modify $ \ s -> s
                                { conflictMerge = Nothing
                                , lastError     = Just env.messages.errSyncInTrashReason
                                }
                    else do
                        -- 直前のマージ済み内容 (preservedLocal) は prevMs.serverDocument の変更を統合済みのため、
                        -- 新しい共通祖先 (BASE) を prevMs.serverDocument へ進めて再マージすることで、
                        -- 既解決競合の再燃や前回サーバ側メタデータ変更による最新版巻き戻りを防ぐ。
                        let prevSrv :: Document
                            prevSrv = prevMs.serverDocument

                            nextOutcome :: MergeOutcome
                            nextOutcome = mergeThreeWay
                                (toText prevSrv.body)
                                (toText preservedLocal.body)
                                (toText newServerDoc.body)

                            nextSession :: MergeSession
                            nextSession = MergeSession
                                { docId                 = docId
                                , baseRevision          = prevSrv.revision
                                , baseTitle             = prevSrv.title
                                , baseFormat            = prevSrv.format
                                , serverDocument        = newServerDoc
                                , localSave             = preservedLocal
                                , baseBody              = prevSrv.body
                                , mergeOutcome          = nextOutcome
                                , choices               = Map.empty
                                , metadataChoices       = initialMergeMetadataChoicesFromBase prevSrv.title prevSrv.format preservedLocal newServerDoc
                                , isSavingMerge         = False
                                , isSavingAsNew         = False
                                , expandedCleanRegions  = Set.empty
                                , lastJumpedConflictIdx = Nothing
                                , activeConflictIdx     = if nextOutcome.conflictCount > 0 then Just zeroConflictIndex else Nothing
                                , mergeViewTab          = MergeTabResolve
                                , compareBaseline       = prevMs.compareBaseline
                                , previewBaseline       = prevMs.previewBaseline
                                , previewDiffLineLimit  = defaultDiffLineLimit
                                }
                        modify $ \ s -> setStickyNotice env.messages.noticeMergeReloaded s
                            { conflictMerge = Just (MergeReady nextSession)
                            , lastError     = Nothing
                            }
            (Just (MergeReady prevMs), Left err) | prevMs.docId == docId ->
                modify $ \ s -> s
                    { conflictMerge = Just (MergeReady prevMs { isSavingMerge = False })
                    , lastError     = Just (formatApiClientError env.messages err)
                    }
            _ -> pure ()

-- | 'CloseConflictMerge' アクションを処理する: 3-way マージ解決モーダルを閉じる
handleCloseConflictMerge :: Effect () () ClientState ClientAction
handleCloseConflictMerge =
    modify $ \ s -> case s.conflictMerge of
        Just (MergeReady ms) | ms.isSavingMerge || ms.isSavingAsNew -> s
        _ -> s
            { conflictMerge   = Nothing
            , mergeRequestSeq = nextReqSeq s.mergeRequestSeq
            }

-- | 'ToggleMergeCleanRegion' アクションを処理する: 3-way マージ内の折りたたまれた無競合 ('MergeClean') ブロックを開閉する
handleToggleMergeCleanRegion :: Int -> Effect () () ClientState ClientAction
handleToggleMergeCleanRegion regionIdx =
    modify $ \ s -> case s.conflictMerge of
        Just (MergeReady ms) ->
            let nextExpanded :: Set Int
                nextExpanded =
                    if Set.member regionIdx ms.expandedCleanRegions
                        then Set.delete regionIdx ms.expandedCleanRegions
                        else Set.insert regionIdx ms.expandedCleanRegions
            in  s { conflictMerge = Just (MergeReady ms { expandedCleanRegions = nextExpanded }) }
        _ -> s

-- | 'JumpToNextUnresolvedConflict' アクションを処理する: 3-way マージ内の次の未解決競合カードへスクロール移動する
handleJumpToNextUnresolvedConflict :: ClientEnv -> Effect () () ClientState ClientAction
handleJumpToNextUnresolvedConflict env = do
    st <- get
    case st.conflictMerge of
        Just (MergeReady ms) ->
            let unresolvedIndices :: [ConflictIndex]
                unresolvedIndices =
                    [ cb.conflictIndex
                    | MergeConflict cb <- ms.mergeOutcome.regions
                    , not (Map.member cb.conflictIndex ms.choices)
                    ]
            in  case unresolvedIndices of
                    [] -> pure ()
                    (firstIdx : _) ->
                        let nextIdx :: ConflictIndex
                            nextIdx = case ms.lastJumpedConflictIdx of
                                Nothing -> firstIdx
                                Just prevIdx ->
                                    case filter (> prevIdx) unresolvedIndices of
                                        (x : _) -> x
                                        []      -> firstIdx
                        in  do
                            modify $ \ s -> s
                                { conflictMerge = Just (MergeReady ms
                                    { lastJumpedConflictIdx = Just nextIdx
                                    , activeConflictIdx     = Just nextIdx
                                    , mergeViewTab          = MergeTabResolve
                                    })
                                }
                            io_ (env.scrollElementIntoViewById ("tt-merge-conflict-" <> toText nextIdx))
        _ -> pure ()

-- | 'OpenDraftCenter' アクションを処理する: 全フォルダ横断ドラフトセンターモーダルを開く (M68 Phase 2)。
-- M73 Phase 1 の文書ダイレクト起動後で全オフラインストアが未読込の場合は、ここでオンデマンド読込を開始する。
handleOpenDraftCenter :: ClientEnv -> Effect () () ClientState ClientAction
handleOpenDraftCenter env = do
    st <- get
    when (isJust (currentUserProfile st)
            && not st.isLoggingOut
            && not (isSwrPending st)
            && (not (hasBlockingModalOpen st) || st.draftCenter.draftCenterOpen)) $ do
        modify $ \ s -> s
            { draftCenter = s.draftCenter
                { draftCenterOpen         = True
                , confirmDiscardAllDrafts = False
                }
            , quickPalette = s.quickPalette
                { commandPaletteOpen      = False
                , commandPaletteQuery     = ""
                }
            , settingsModalTab        = Nothing
            , exportModalOpen         = False
            , headerMenuOpen          = False
            , listBottomMenuOpen      = False
            , toolbarMenuOpen         = False
            , openDocRowMenuId        = Nothing
            }
        ensureFullOfflineStoreLoaded env

-- | 'CloseDraftCenter' アクションを処理する: ドラフトセンターモーダルを閉じる (M68 Phase 2)
handleCloseDraftCenter :: Effect () () ClientState ClientAction
handleCloseDraftCenter =
    modify $ \ s -> s
        { draftCenter = s.draftCenter
            { draftCenterOpen         = False
            , confirmDiscardAllDrafts = False
            }
        }

-- | 'DraftCenterDiscardDraft' アクションを処理する: ドラフトセンターから指定文書の未保存ローカルドラフトを破棄する (M68 Phase 2)
handleDraftCenterDiscardDraft :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleDraftCenterDiscardDraft env docId = do
    st <- get
    when (isNothing st.savingDocument && not st.isLoggingOut && not (isSwrPending st)) $ do
        case st.selectedDocument of
            Just doc | doc.id == docId -> do
                let serverDraft :: EditorDraft
                    serverDraft = draftFromDocument doc
                modify $ \ s -> setAutoDismissNotice env.messages.diffUi.noticeDraftDiscardedOne $ clearDirtyFlags s
                    { draft                   = serverDraft
                    , storedDrafts            = Map.delete docId s.storedDrafts
                    , draftSyncState          = DraftSyncIdle
                    , restoredDraftDocId      = Nothing
                    , staleDraftPrompt        = Nothing
                    , draftCenter = s.draftCenter { confirmDiscardAllDrafts = False }
                    , editorSyncVersion       = s.editorSyncVersion + 1
                    , editorStats             = computeTextStats (toText serverDraft.body)
                    , editorViewMode          = normalizeViewMode serverDraft.format s.editorViewMode
                    , splitFallbackSuppressed = s.splitFallbackSuppressed
                    , diffBeforeSave          = closeDiffBeforeSaveState s.diffBeforeSave
                    , canUndo                 = False
                    , canRedo                 = False
                    }
                syncEditorFromCurrentState env True
            _ ->
                modify $ \ s -> setAutoDismissNotice env.messages.diffUi.noticeDraftDiscardedOne s
                    { storedDrafts            = Map.delete docId s.storedDrafts
                    , restoredDraftDocId      = if s.restoredDraftDocId == Just docId then Nothing else s.restoredDraftDocId
                    , staleDraftPrompt        = case s.staleDraftPrompt of
                        Just sd | sd.docId == docId -> Nothing
                        other                       -> other
                    , draftCenter = s.draftCenter { confirmDiscardAllDrafts = False }
                    }
        for_ (currentUserId st) (\ uid -> io_ (env.draftStorage.deleteStoredDraft uid docId))

-- | 'DraftCenterRequestDiscardAllDrafts' アクションを処理する: 未保存ドラフト全件破棄の 2 段階確認を開始する (M68 Phase 2)
handleDraftCenterRequestDiscardAllDrafts :: Effect () () ClientState ClientAction
handleDraftCenterRequestDiscardAllDrafts = do
    st <- get
    when (isNothing st.savingDocument && not (null (collectDraftCenterStoredDrafts st))) $
        modify (\ s -> s { draftCenter = s.draftCenter { confirmDiscardAllDrafts = True } })

-- | 'DraftCenterCancelDiscardAllDrafts' アクションを処理する: 未保存ドラフト全件破棄の 2 段階確認をキャンセルする (M68 Phase 2)
handleDraftCenterCancelDiscardAllDrafts :: Effect () () ClientState ClientAction
handleDraftCenterCancelDiscardAllDrafts =
    modify (\ s -> s { draftCenter = s.draftCenter { confirmDiscardAllDrafts = False } })

-- | 'DraftCenterConfirmDiscardAllDrafts' アクションを処理する: 孤立ドラフトを除く全未保存ローカルドラフトを一括破棄する (M68 Phase 2)
handleDraftCenterConfirmDiscardAllDrafts :: ClientEnv -> Effect () () ClientState ClientAction
handleDraftCenterConfirmDiscardAllDrafts env = do
    st <- get
    when (isNothing st.savingDocument && not st.isLoggingOut && not (isSwrPending st)) $ do
        let targetIds :: [DocumentId]
            targetIds = map (\ (did, _, _) -> did) (collectDraftCenterStoredDrafts st)

            targetIdSet :: Set DocumentId
            targetIdSet = Set.fromList targetIds

            shouldRevertSelected :: Bool
            shouldRevertSelected = case st.selectedDocument of
                Just doc -> not (isTrashed doc) && (isCurrentDocumentDirty st || Set.member doc.id targetIdSet)
                Nothing  -> False
        if shouldRevertSelected
            then for_ st.selectedDocument $ \ doc -> do
                let serverDraft :: EditorDraft
                    serverDraft = draftFromDocument doc
                modify $ \ s -> setAutoDismissNotice env.messages.diffUi.noticeDraftsAllDiscarded $ clearDirtyFlags s
                    { draft                   = serverDraft
                    , storedDrafts            = Map.withoutKeys s.storedDrafts targetIdSet
                    , draftSyncState          = DraftSyncIdle
                    , restoredDraftDocId      = Nothing
                    , staleDraftPrompt        = Nothing
                    , draftCenter = s.draftCenter { confirmDiscardAllDrafts = False }
                    , editorSyncVersion       = s.editorSyncVersion + 1
                    , editorStats             = computeTextStats (toText serverDraft.body)
                    , editorViewMode          = normalizeViewMode serverDraft.format s.editorViewMode
                    , splitFallbackSuppressed = s.splitFallbackSuppressed
                    , diffBeforeSave          = closeDiffBeforeSaveState s.diffBeforeSave
                    , canUndo                 = False
                    , canRedo                 = False
                    }
                syncEditorFromCurrentState env True
            else
                modify $ \ s -> setAutoDismissNotice env.messages.diffUi.noticeDraftsAllDiscarded s
                    { storedDrafts            = Map.withoutKeys s.storedDrafts targetIdSet
                    , restoredDraftDocId      = case s.restoredDraftDocId of
                        Just rid | Set.member rid targetIdSet -> Nothing
                        other                                 -> other
                    , staleDraftPrompt        = case s.staleDraftPrompt of
                        Just sd | Set.member sd.docId targetIdSet -> Nothing
                        other                                     -> other
                    , draftCenter = s.draftCenter { confirmDiscardAllDrafts = False }
                    }
        for_ (currentUserId st) $ \ uid ->
            for_ targetIds (io_ . env.draftStorage.deleteStoredDraft uid)

-- | 'DraftCenterSyncNow' アクションを処理する: ドラフトセンターから未同期保存キューの一括同期を開始する (M68 Phase 2)
handleDraftCenterSyncNow :: ClientEnv -> Effect () () ClientState ClientAction
handleDraftCenterSyncNow = handleTriggerSyncQueue

-- | 'DraftCenterOpenMerge' アクションを処理する: ドラフトセンターを閉じて 3-way マージモーダルを開く (M68 Phase 2)
handleDraftCenterOpenMerge :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleDraftCenterOpenMerge env docId = do
    handleCloseDraftCenter
    handleOpenConflictMerge env docId

-- | 'DraftCenterRecoverOrphan' アクションを処理する: ドラフトセンターを閉じて孤立ドラフトを別文書復元する (M68 Phase 2)
handleDraftCenterRecoverOrphan :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleDraftCenterRecoverOrphan env docId = do
    handleCloseDraftCenter
    handleRecoverOrphanedDraft env docId

-- | 'DraftCenterDiscardOrphan' アクションを処理する: ドラフトセンターから孤立ドラフトを破棄する (M68 Phase 2)
handleDraftCenterDiscardOrphan :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleDraftCenterDiscardOrphan = handleDiscardOrphanedDraft

-- | 'DraftCenterRecoverConflictAsNew' アクションを処理する: ドラフトセンターを閉じて競合退避を別文書復元する (M68 Phase 2)
handleDraftCenterRecoverConflictAsNew :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleDraftCenterRecoverConflictAsNew env docId = do
    handleCloseDraftCenter
    handleRecoverConflictAsNewDocument env docId

-- | 'DraftCenterDiscardConflict' アクションを処理する: ドラフトセンターから競合退避を破棄する (M68 Phase 2)
handleDraftCenterDiscardConflict :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleDraftCenterDiscardConflict = handleDismissSyncConflict

-- | 'SetMergeViewTab' アクションを処理する: 3-way マージモーダルの表示タブ（解決 / 結果プレビュー）を切り替える (M68 Phase 2)
handleSetMergeViewTab :: MergeViewTab -> Effect () () ClientState ClientAction
handleSetMergeViewTab tab =
    modify $ \ s -> case s.conflictMerge of
        Just (MergeReady ms) -> s { conflictMerge = Just (MergeReady ms { mergeViewTab = tab }) }
        _                    -> s

-- | 'SetMergeCompareBaseline' アクションを処理する: 3-way マージ競合カードの比較基準を切り替える (M68 Phase 2)
handleSetMergeCompareBaseline :: MergeCompareBaseline -> Effect () () ClientState ClientAction
handleSetMergeCompareBaseline baseline =
    modify $ \ s -> case s.conflictMerge of
        Just (MergeReady ms) -> s { conflictMerge = Just (MergeReady ms { compareBaseline = baseline }) }
        _                    -> s

-- | 'SetMergePreviewBaseline' アクションを処理する: 3-way マージ結果プレビューの差分比較基準を切り替える (M68 Phase 2)
handleSetMergePreviewBaseline :: MergePreviewBaseline -> Effect () () ClientState ClientAction
handleSetMergePreviewBaseline baseline =
    modify $ \ s -> case s.conflictMerge of
        Just (MergeReady ms) ->
            s
                { conflictMerge = Just (MergeReady ms
                    { previewBaseline      = baseline
                    , previewDiffLineLimit = defaultDiffLineLimit
                    })
                }
        _ -> s

-- | 'ExpandMergePreviewDiff' アクションを処理する: 3-way マージ結果プレビュー差分の表示行数上限を拡張する (M68 Phase 2)
handleExpandMergePreviewDiff :: Bool -> Effect () () ClientState ClientAction
handleExpandMergePreviewDiff showAll =
    modify $ \ s -> case s.conflictMerge of
        Just (MergeReady ms) ->
            let nextLimit :: Int
                nextLimit
                    | showAll = maxBound
                    | ms.previewDiffLineLimit > maxBound - defaultDiffLineLimit = maxBound
                    | otherwise = ms.previewDiffLineLimit + defaultDiffLineLimit
            in  s { conflictMerge = Just (MergeReady ms { previewDiffLineLimit = nextLimit }) }
        _ -> s

-- | 'FocusMergeConflict' アクションを処理する: 3-way マージ内の指定競合ブロックをアクティブ化する (M68 Phase 2)
handleFocusMergeConflict :: ConflictIndex -> Effect () () ClientState ClientAction
handleFocusMergeConflict idx =
    modify $ \ s -> case s.conflictMerge of
        Just (MergeReady ms) | conflictIndexValue idx < ms.mergeOutcome.conflictCount ->
            s
                { conflictMerge = Just (MergeReady ms
                    { activeConflictIdx = Just idx
                    , mergeViewTab      = MergeTabResolve
                    })
                }
        _ -> s

-- | 'JumpToMergeConflictStep' アクションを処理する: 3-way マージ内で次 (+1) / 前 (-1) の競合カードへ循環移動しスクロールする (M68 Phase 2)
handleJumpToMergeConflictStep :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleJumpToMergeConflictStep env delta = do
    st <- get
    case st.conflictMerge of
        Just (MergeReady ms) ->
            let conflictIndices :: [ConflictIndex]
                conflictIndices = [ cb.conflictIndex | MergeConflict cb <- ms.mergeOutcome.regions ]

                cnt :: Int
                cnt = length conflictIndices
            in  case conflictIndices of
                    [] -> pure ()
                    (firstIdx : _) -> do
                        let curPos :: Int
                            curPos = case ms.activeConflictIdx of
                                Nothing  -> if delta >= 0 then 0 else cnt - 1
                                Just cur -> (conflictIndexValue cur + delta) `mod` cnt

                            nextIdx :: ConflictIndex
                            nextIdx = case drop curPos conflictIndices of
                                (x : _) -> x
                                []      -> firstIdx
                        modify $ \ s -> s
                            { conflictMerge = Just (MergeReady ms
                                { activeConflictIdx = Just nextIdx
                                , mergeViewTab      = MergeTabResolve
                                })
                            }
                        io_ (env.scrollElementIntoViewById ("tt-merge-conflict-" <> toText nextIdx))
        _ -> pure ()

-- | 'InsertConflictCustomTemplate' アクションを処理する: カスタム手動編集欄へ指定候補（ローカル / サーバ / 両方 / Base）を貼り付ける (M68 Phase 2)
handleInsertConflictCustomTemplate :: ConflictIndex -> ConflictChoice -> Effect () () ClientState ClientAction
handleInsertConflictCustomTemplate idx templateChoice =
    modify $ \ s -> case s.conflictMerge of
        Just (MergeReady ms) | not ms.isSavingMerge && not ms.isSavingAsNew ->
            case [ cb | MergeConflict cb <- ms.mergeOutcome.regions, cb.conflictIndex == idx ] of
                (cb : _) ->
                    let tplText :: Text
                        tplText = resolveConflictBlock templateChoice cb
                    in  s
                            { conflictMerge = Just (MergeReady ms
                                { choices           = Map.insert idx (ChooseCustom tplText) ms.choices
                                , activeConflictIdx = Just idx
                                })
                            , lastError     = Nothing
                            }
                [] -> s
        _ -> s

-- | 'SaveMergedAsNewDocument' アクションを処理する: 解決済み 3-way マージ結果を別名の新規文書として保存する (M68 Phase 2)。
-- 他文書または同一文書の追加編集が未保存のまま開かれている場合は確認モーダル ('NavSaveMergedAsNew') を挟んで消失を防ぐ。
handleSaveMergedAsNewDocument :: ClientEnv -> Effect () () ClientState ClientAction
handleSaveMergedAsNewDocument env = do
    st <- get
    case (currentAuthSession st, st.conflictMerge) of
        (Just _, Just (MergeReady ms))
            | st.networkStatus == NetworkOnline
                && not ms.isSavingMerge
                && not ms.isSavingAsNew
                && not st.isCreatingDocument
                && not st.isImportingDocument ->
                case buildMergeSaveAsNewRequest
                        env.messages.untitledDocument
                        env.messages.diffUi.mergeSaveAsNewTitleSuffix
                        env.messages.diffUi.mergeSaveAsNewNoteSuffix
                        ms of
                    Left (Left _) ->
                        modify (\ s -> s { lastError = Just env.messages.errMergeUnresolved })
                    Left (Right vErr) ->
                        modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                    Right _ ->
                        let isUnmodifiedSameConflictDraft :: Bool
                            isUnmodifiedSameConflictDraft =
                                fmap (.id) st.selectedDocument == Just ms.docId
                                    && not st.hasPendingEditorBody
                                    && case validateEditorDraft st.draft of
                                        Right req ->
                                            req.title == ms.localSave.title
                                                && req.body == ms.localSave.body
                                                && req.format == ms.localSave.format
                                                && req.folder == ms.localSave.folder
                                                && req.tags == ms.localSave.tags
                                        Left _ -> False
                        in  if isCurrentDocumentDirty st && not isUnmodifiedSameConflictDraft
                                then modify (\ s -> s { pendingNavigation = Just NavSaveMergedAsNew })
                                else executeSaveMergedAsNew env
        _ -> pure ()

-- | 'MergedSavedAsNew' アクションを処理する: 3-way マージ結果の別文書保存 (@POST /api/documents@) 応答処理 (M68 Phase 2)
handleMergedSavedAsNew ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleMergedSavedAsNew env seqNo origDocId eDoc =
    guardAuthResponse env seqNo eDoc $ do
        stBefore <- get
        let shouldReloadList :: Bool
            shouldReloadList = stBefore.pendingListReloadAfterCreate
        case eDoc of
            Right newDoc -> do
                modify $ \ s ->
                    let base :: ClientState
                        base = (applyDocumentCreated env.messages (Right newDoc) s)
                            { pendingListReloadAfterCreate = False
                            }
                    in  setAutoDismissNotice env.messages.diffUi.noticeMergeSavedAsNew base
                            { conflictMerge            = Nothing
                            , syncConflicts            = Map.delete origDocId base.syncConflicts
                            , pendingSaves             = Map.delete origDocId base.pendingSaves
                            , storedDrafts             = Map.delete origDocId base.storedDrafts
                            , failedOfflineWriteDocIds = Set.delete origDocId base.failedOfflineWriteDocIds
                            , pendingSaveRollbacks     = Map.delete origDocId base.pendingSaveRollbacks
                            , conflictWriteRollbacks   = Map.delete origDocId base.conflictWriteRollbacks
                            , filterState              = if shouldReloadList then defaultFilterState else base.filterState
                            , lastError                = Nothing
                            }
                syncEditorFromCurrentState env False
                modify (\ s -> s { routing = s.routing { pendingDeepLinkDocId = Nothing } })
                cacheDocumentLocally env newDoc
                syncBrowserUrl env HistoryPush (RouteDocument newDoc.id)
                for_ (currentUserId stBefore) $ \ uid ->
                    io_ $ do
                        env.offlineStore.deleteSyncConflict uid origDocId
                        env.offlineStore.deletePendingSave uid origDocId
                        env.draftStorage.deleteStoredDraft uid origDocId
                        env.offlineStore.broadcastTabEvent (TabPendingUpdated uid)
                        env.offlineStore.broadcastTabEvent (TabDocSaved uid Nothing newDoc.id newDoc.revision)
                when shouldReloadList (reloadDocumentsForCurrentFilter env)
                reloadTagsAndFolders env
                when (shouldAutoFocusModalInput stBefore) $
                    io_ (env.sendEditorCmd CmdFocusFromModal)
            Left apiErr ->
                modify $ \ s -> s
                    { isCreatingDocument           = False
                    , pendingListReloadAfterCreate = False
                    , conflictMerge                = case s.conflictMerge of
                        Just (MergeReady ms) | ms.docId == origDocId -> Just (MergeReady ms { isSavingAsNew = False })
                        other                                        -> other
                    , lastError                    = Just (formatApiClientError env.messages apiErr)
                    }

-- | ドラフトセンターおよび 3-way 競合マージモーダルのサブアクションを処理する。
handleDraftCenterMergeAction :: ClientEnv -> DraftCenterMergeAction -> Effect () () ClientState ClientAction
handleDraftCenterMergeAction env action = case action of
    OpenConflictMerge a1 ->
        handleOpenConflictMerge env a1
    ConflictMergeLoaded a1 a2 a3 a4 a5 ->
        handleConflictMergeLoaded env a1 a2 a3 a4 a5
    SelectMergeChoice a1 a2 ->
        handleSelectMergeChoice a1 a2
    SelectMergeMetadataChoice a1 a2 ->
        handleSelectMergeMetadataChoice a1 a2
    SelectAllMergeChoices a1 ->
        handleSelectAllMergeChoices a1
    ToggleMergeCleanRegion a1 ->
        handleToggleMergeCleanRegion a1
    JumpToNextUnresolvedConflict ->
        handleJumpToNextUnresolvedConflict env
    SaveResolvedMerge ->
        handleSaveResolvedMerge env
    ConflictMergeSaved a1 a2 a3 ->
        handleConflictMergeSaved env a1 a2 a3
    ConflictMergeReloaded a1 a2 a3 a4 a5 ->
        handleConflictMergeReloaded env a1 a2 a3 a4 a5
    CloseConflictMerge ->
        handleCloseConflictMerge
    OpenDraftCenter ->
        handleOpenDraftCenter env
    CloseDraftCenter ->
        handleCloseDraftCenter
    DraftCenterOpenDocument _ ->
        handleCloseDraftCenter
    DraftCenterDiscardDraft a1 ->
        handleDraftCenterDiscardDraft env a1
    DraftCenterRequestDiscardAllDrafts ->
        handleDraftCenterRequestDiscardAllDrafts
    DraftCenterCancelDiscardAllDrafts ->
        handleDraftCenterCancelDiscardAllDrafts
    DraftCenterConfirmDiscardAllDrafts ->
        handleDraftCenterConfirmDiscardAllDrafts env
    DraftCenterSyncNow ->
        handleDraftCenterSyncNow env
    DraftCenterOpenMerge a1 ->
        handleDraftCenterOpenMerge env a1
    DraftCenterRecoverOrphan a1 ->
        handleDraftCenterRecoverOrphan env a1
    DraftCenterDiscardOrphan a1 ->
        handleDraftCenterDiscardOrphan env a1
    DraftCenterRecoverConflictAsNew a1 ->
        handleDraftCenterRecoverConflictAsNew env a1
    DraftCenterDiscardConflict a1 ->
        handleDraftCenterDiscardConflict env a1
    SetMergeViewTab a1 ->
        handleSetMergeViewTab a1
    SetMergeCompareBaseline a1 ->
        handleSetMergeCompareBaseline a1
    SetMergePreviewBaseline a1 ->
        handleSetMergePreviewBaseline a1
    ExpandMergePreviewDiff a1 ->
        handleExpandMergePreviewDiff a1
    FocusMergeConflict a1 ->
        handleFocusMergeConflict a1
    JumpToMergeConflictStep a1 ->
        handleJumpToMergeConflictStep env a1
    InsertConflictCustomTemplate a1 a2 ->
        handleInsertConflictCustomTemplate a1 a2
    SaveMergedAsNewDocument ->
        handleSaveMergedAsNewDocument env
    MergedSavedAsNew a1 a2 a3 ->
        handleMergedSavedAsNew env a1 a2 a3

-- | ネットワーク状態・IndexedDB オフラインキャッシュ・未同期保存キュー・クロスタブ同期・競合・ドラフト復旧のサブアクションを処理する。
handleOfflineSyncAction :: ClientEnv -> OfflineSyncAction -> Effect () () ClientState ClientAction
handleOfflineSyncAction env action = case action of
    NetworkStatusChanged a1 ->
        handleNetworkStatusChanged env a1
    OfflineStoreLoaded a1 a2 a3 a4 ->
        handleOfflineStoreLoaded env a1 a2 a3 a4
    OfflineSummariesLoaded a1 a2 a3 a4 ->
        handleOfflineSummariesLoaded env a1 a2 a3 a4
    CursorPositionsLoaded a1 a2 a3 ->
        handleCursorPositionsLoaded env a1 a2 a3
    DocViewModesLoaded a1 a2 a3 ->
        handleDocViewModesLoaded env a1 a2 a3
    CachedDocumentLoaded a1 a2 a3 a4 a5 ->
        handleCachedDocumentLoaded env a1 a2 a3 a4 a5
    OfflineWriteChecked a1 a2 a3 ->
        handleOfflineWriteChecked env a1 a2 a3
    PendingSavePersisted a1 a2 a3 a4 a5 ->
        handlePendingSavePersisted env a1 a2 a3 a4 a5
    CachedDocWriteChecked a1 a2 ->
        handleCachedDocWriteChecked env a1 a2
    TriggerSyncQueue ->
        handleTriggerSyncQueue env
    SyncLockAcquired a1 a2 ->
        handleSyncLockAcquired env a1 a2
    TabEventReceived a1 ->
        handleTabEventReceived env a1
    TabDocReloaded a1 a2 a3 a4 ->
        handleTabDocReloaded env a1 a2 a3 a4
    TabPendingReloaded a1 a2 a3 a4 ->
        handleTabPendingReloaded env a1 a2 a3 a4
    OfflineBodySearchFinished a1 a2 a3 ->
        handleOfflineBodySearchFinished a1 a2 a3
    StoredDraftProbed a1 a2 a3 ->
        handleStoredDraftProbed env a1 a2 a3
    SyncConflictPersisted a1 a2 a3 ->
        handleSyncConflictPersisted env a1 a2 a3
    SyncItemCompleted a1 a2 a3 ->
        handleSyncItemCompleted env a1 a2 a3
    SyncRetryTimerFired a1 a2 a3 ->
        handleSyncRetryTimerFired env a1 a2 a3
    SyncReconnectProbed a1 a2 a3 a4 ->
        handleSyncReconnectProbed env a1 a2 a3 a4
    ApplyConflictLocalCopy a1 ->
        handleApplyConflictLocalCopy env a1
    ConflictLocalApplyLoaded a1 a2 a3 ->
        handleConflictLocalApplyLoaded env a1 a2 a3
    RecoverConflictAsNewDocument a1 ->
        handleRecoverConflictAsNewDocument env a1
    ConflictRecoveredAsNew a1 a2 a3 ->
        handleConflictRecoveredAsNew env a1 a2 a3
    DismissSyncConflict a1 ->
        handleDismissSyncConflict env a1
    DraftsLoaded a1 a2 ->
        handleDraftsLoaded env a1 a2
    DraftStorageEventReceived a1 ->
        handleDraftStorageEventReceived a1
    ApplyStaleDraft ->
        handleApplyStaleDraft env
    DiscardCurrentDraft ->
        handleDiscardCurrentDraft env
    RecoverOrphanedDraft a1 ->
        handleRecoverOrphanedDraft env a1
    OrphanDraftRecovered a1 a2 a3 ->
        handleOrphanDraftRecovered env a1 a2 a3
    DiscardOrphanedDraft a1 ->
        handleDiscardOrphanedDraft env a1
