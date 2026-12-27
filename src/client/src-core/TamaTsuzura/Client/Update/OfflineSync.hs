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
    , WorkspaceAuthMode(..)
    , DeviceState(..)
    , WsAccountState(..)
    , WsCacheState(..)
    , WsCursorState(..)
    , WsDraftState(..)
    , WsEditorState(..)
    , WsListState(..)
    , WsOrganizeState(..)
    , WsSyncState(..)
    , WsToolsState(..)
    , WsUiState(..)
    , WorkspaceState(..)
    , SessionState(..)
    , authModeSession
    , authModeUserId
    , authModeIsSwrPending
    , workspaceMaybe
    , workspaceWithMode
    , withWorkspaceOr
    , modifyDevice
    , modifyWorkspace
    , modifyWorkspaceWithDevice
    , currentUserProfile
    , currentUserId
    , MobilePane(..)
    , PendingNavigation(..)
    , FilterState(..)
    , ConfirmDialog(..)
    , LruCache(..)
    , clearBulkConfirmIfEmpty
    , clearConfirmForDocIds
    , defaultFilterState
    , filterStateToOfflineFilter
    , lruAdjust
    , lruDelete
    , lruElems
    , lruLookup
    , lruMember
    , lruWithoutKeys
    , ActiveEditor(..)
    , mkActiveEditor
    , selectedDocId
    , activeDraftOrEmpty
    , hasPendingBody
    , EditorDraft(..)
    , DraftReconcileResult(..)
    , SearchPanelState(..)
    , BulkOrganizeState(..)
    , ActiveModal(..)
    , closeDiffBeforeSaveModal
    , closeModalIf
    , conflictMergeMaybe
    , isConflictMergeModal
    , isDraftCenterOpen
    , isExtParamPromptModal
    , mapConflictMergeModal
    , SearchPanelState(..)
    , emptySearchPanelState
    , RevisionHistoryState(..)
    , resetRevisionHistory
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
    , SyncLockState(..)
    , isSyncLockHeld
    , isSyncLockAcquiring
    , shouldRetrySyncAfterLockFail
    , DraftCenterState(..)
    , WritingStatsState(..)
    , PrefsSyncState(..)
    , RoutingState(..)
    , WorkspaceLoadState(..)
    , SavedSearchState(..)
    , QuickPaletteState(..)
    , ExtensionRuntimeState(..)
    )
import           TamaTsuzura.Client.State.Helpers
    ( draftFromDocument
    , mkCleanActiveEditor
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
    , setAutoDismissNotice
    , setStickyNotice
    , setAutoDismissNoticeIfEmpty
    , resolveDocumentViewMode
    , mergeLoadedDocViewModes
    , hasBlockingModalOpen
    , shouldAutoFocusModalInput
    , collectDraftCenterStoredDrafts
    , buildMergeSaveAsNewRequest
    )
import           TamaTsuzura.Client.Update.Core
    ( withWorkspaceM
    , withWorkspaceWithModeM
    , modifyDeviceM
    , modifyWorkspaceM
    , modifyWorkspaceWithDeviceM
    , syncBrowserUrl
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
    case stBefore.session of
        SessionWorkspace mode wsBefore | seqNo == stBefore.device.authSessionSeq -> do
            let uid :: UserId
                uid = authModeUserId mode
            modify (modifyWorkspace (\ w -> w { drafts = w.drafts { draftsLoading = False } }) . applyDraftsLoaded env.messages eDrafts)
            case eDrafts of
                Left _ -> pure ()
                Right drafts -> do
                    let ownedDrafts :: [StoredDraft]
                        ownedDrafts = filterDraftsForOwner uid drafts

                        loadedMap :: Map DocumentId StoredDraft
                        loadedMap = Map.fromList [ (sd.docId, sd) | sd <- ownedDrafts ]
                    case wsBefore.editor.activeEditor of
                        Just ed | not (isCurrentDocumentDirty stBefore || isDraftDirty ed.selectedDoc ed.draft) ->
                            case reconcileDocumentWithDraft ed.selectedDoc (Map.lookup ed.selectedDoc.id (Map.union wsBefore.drafts.storedDrafts loadedMap)) of
                                RedundantLocalDraft ->
                                    io_ (env.draftStorage.deleteStoredDraft uid ed.selectedDoc.id)
                                RestoreLocalDraft{} ->
                                    syncEditorFromCurrentState env False
                                _ -> pure ()
                        _ -> pure ()
            stAfterDrafts <- get
            -- ドラフト読込が成功・失敗のいずれであっても、OfflineSummariesLoaded・
            -- CursorPositionsLoaded・DocViewModesLoaded 完了後かつ未選択であれば初期文書オープンを決定的に実行する。
            for_ (workspaceMaybe stAfterDrafts) $ \ wsAfter ->
                when (not wsAfter.cache.offlineStoreLoading
                        && not wsAfter.cursorState.cursorPositionsLoading
                        && not wsAfter.cache.docViewModesLoading) $
                    finalizeFullOfflineStoreConvergence env seqNo
        _ -> pure ()

-- | 'DraftStorageEventReceived' アクションを処理する: IndexedDB ドラフト自動退避の完了/失敗通知
handleDraftStorageEventReceived :: DraftStorageEvent -> Effect () () ClientState ClientAction
handleDraftStorageEventReceived evt =
    modify (applyDraftStorageEvent evt)

-- | 'ApplyStaleDraft' アクションを処理する: サーバ側更新済み文書に対して残存ローカルドラフトを手動適用する
handleApplyStaleDraft :: ClientEnv -> Effect () () ClientState ClientAction
handleApplyStaleDraft env =
    withWorkspaceM $ \ ws -> case (ws.editor.activeEditor, ws.drafts.staleDraftPrompt) of
        (Just ed, Just sd)
            | not (isTrashed ed.selectedDoc)
                && sd.docId == ed.selectedDoc.id
                && isNothing ws.editor.activeSave -> do
                let doc :: Document
                    doc = ed.selectedDoc

                    restoredDraft :: EditorDraft
                    restoredDraft = editorDraftFromStored sd
                modify $ \ s -> setAutoDismissNotice env.messages.noticeDraftRestored
                    $ syncAllDirtyFlags
                    $ modifyWorkspaceWithDevice
                        (\ d w ->
                            ( d { editorSyncVersion = d.editorSyncVersion + 1 }
                            , w
                                { editor = w.editor
                                    { activeEditor = Just (mkActiveEditor doc restoredDraft (computeTextStats (toText restoredDraft.body)))
                                    }
                                , drafts = w.drafts
                                    { restoredDraftDocId = Just doc.id
                                    , staleDraftPrompt   = Nothing
                                    }
                                , tools  = w.tools
                                    { quickPalette = w.tools.quickPalette
                                    { commandPaletteQuery = ""
                                    }
                                    , extRuntime   = w.tools.extRuntime
                                    { lintDiagnostics = []
                                    }
                                    }
                                }
                            )
                        )
                        s
                    & closeDiffBeforeSaveModal
                    & closeModalIf (\ m -> m == ModalCommandPalette || m == ModalExport || isExtParamPromptModal m)
                unless (null ws.tools.extRuntime.lintDiagnostics) (io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale [])))
                syncLocalDraftForCurrentState env
                syncEditorFromCurrentState env True
        _ -> pure ()

-- | 'DiscardCurrentDraft' アクションを処理する: 現在文書に紐づくローカル未保存ドラフトを破棄してサーバ版へ戻す
handleDiscardCurrentDraft :: ClientEnv -> Effect () () ClientState ClientAction
handleDiscardCurrentDraft env =
    withWorkspaceWithModeM $ \ mode ws -> case ws.editor.activeEditor of
        Nothing -> pure ()
        Just ed
            | isJust ws.editor.activeSave -> pure ()
            | otherwise -> do
                let doc :: Document
                    doc = ed.selectedDoc

                    uid :: UserId
                    uid = authModeUserId mode

                    isOnlyStalePrompt :: Bool
                    isOnlyStalePrompt = isJust ws.drafts.staleDraftPrompt
                if isOnlyStalePrompt
                    then modify $ \ s -> setAutoDismissNotice env.messages.noticeDraftDiscarded
                        $ modifyWorkspace
                            (\ w -> w
                                { drafts = w.drafts
                                    { storedDrafts     = Map.delete doc.id w.drafts.storedDrafts
                                    , staleDraftPrompt = Nothing
                                    }
                                }
                            )
                            s
                    else do
                        modify $ \ s -> setAutoDismissNotice env.messages.noticeDraftDiscarded
                            $ modifyWorkspaceWithDevice
                                (\ d w ->
                                    ( d { editorSyncVersion = d.editorSyncVersion + 1 }
                                    , w
                                        { editor = w.editor { activeEditor = Just (mkCleanActiveEditor doc) }
                                        , drafts = w.drafts
                                            { storedDrafts       = Map.delete doc.id w.drafts.storedDrafts
                                            , draftSyncState     = DraftSyncIdle
                                            , restoredDraftDocId = Nothing
                                            , staleDraftPrompt   = Nothing
                                            }
                                        , tools  = w.tools
                                            { extRuntime = w.tools.extRuntime
                                            { lintDiagnostics = []
                                            }
                                            }
                                        }
                                    )
                                )
                                s
                            & closeDiffBeforeSaveModal
                            & closeModalIf isExtParamPromptModal
                        unless (null ws.tools.extRuntime.lintDiagnostics) (io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale [])))
                        syncEditorFromCurrentState env True
                io_ (env.draftStorage.deleteStoredDraft uid doc.id)

-- | 'RecoverOrphanedDraft' アクションを処理する: サーバ削除済み文書の孤立ドラフトを新規文書として復元する
handleRecoverOrphanedDraft :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleRecoverOrphanedDraft env docId = do
    st <- get
    case st.session of
        SessionWorkspace mode ws -> case (authModeSession mode, Map.lookup docId ws.drafts.orphanedDrafts) of
            (Just _, Just _)
                | st.device.networkStatus /= NetworkOnline || ws.list.isCreatingDocument || ws.list.isImportingDocument -> pure ()
                | isCurrentDocumentDirty st ->
                    modifyWorkspaceM (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav (NavRecoverOrphanedDraft docId)) } })
                | otherwise ->
                    executeNavigation env (NavRecoverOrphanedDraft docId)
            _ -> pure ()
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
            shouldReloadList = withWorkspaceOr False (.list.pendingListReloadAfterCreate) stBefore
        modify $ \ s ->
            let base :: ClientState
                base = modifyWorkspace (\ w -> w { list = w.list { pendingListReloadAfterCreate = False } }) (applyDocumentCreated env.messages eDoc s)
            in  case eDoc of
                    Right _ -> setAutoDismissNotice env.messages.noticeDraftRestored
                        $ modifyWorkspace
                            (\ w -> w
                                { list   = w.list { filterState = if shouldReloadList then defaultFilterState else w.list.filterState }
                                , drafts = w.drafts
                                    { orphanedDrafts = Map.delete oldDocId w.drafts.orphanedDrafts
                                    , storedDrafts   = Map.delete oldDocId w.drafts.storedDrafts
                                    }
                                }
                            )
                            base
                    Left _ -> base
        syncEditorFromCurrentState env False
        case eDoc of
            Right doc -> do
                modifyDeviceM (\ d -> d { routing = d.routing { pendingDeepLinkDocId = Nothing } })
                syncBrowserUrl env HistoryPush (RouteDocument doc.id)
                for_ (currentUserId stBefore) (\ uid -> io_ (env.draftStorage.deleteStoredDraft uid oldDocId))
                when shouldReloadList (reloadDocumentsForCurrentFilter env)
                reloadTagsAndFolders env
                when (shouldAutoFocusModalInput stBefore) $
                    io_ (env.sendEditorCmd CmdFocus)
            Left _ -> pure ()

-- | 'DiscardOrphanedDraft' アクションを処理する: 孤立ドラフトをローカルから破棄する
handleDiscardOrphanedDraft :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleDiscardOrphanedDraft env docId =
    withWorkspaceWithModeM $ \ mode ws ->
        unless (authModeIsSwrPending mode) $
            for_ (Map.lookup docId ws.drafts.orphanedDrafts) $ \ sd -> do
                modify $ \ s -> setAutoDismissNotice env.messages.noticeDraftDiscarded
                    $ modifyWorkspace
                        (\ w -> w
                            { drafts = w.drafts
                                { orphanedDrafts = Map.delete sd.docId w.drafts.orphanedDrafts
                                , storedDrafts   = Map.delete sd.docId w.drafts.storedDrafts
                                }
                            }
                        )
                        s
                io_ (env.draftStorage.deleteStoredDraft (authModeUserId mode) sd.docId)

-- | 'NetworkStatusChanged' アクションを処理する: ブラウザのオンライン / オフライン状態変化通知
handleNetworkStatusChanged :: ClientEnv -> NetworkStatus -> Effect () () ClientState ClientAction
handleNetworkStatusChanged env nextStatus = do
    stBefore <- get
    modify $ \ s -> modifyWorkspace
        (\ w -> w
            { sync = w.sync
                { syncRetryAttempt = 0
                , syncRetrySeq     = nextReqSeq w.sync.syncRetrySeq
                }
            }
        )
        (applyNetworkStatusChanged nextStatus s)
    case nextStatus of
        NetworkOffline -> releaseSyncLockIfHeld env
        NetworkOnline -> do
            modifyWorkspaceM (\ w -> w { sync = w.sync { syncSkippedDocIds = Set.empty } })
            let isOfflineAuthBefore :: Bool
                isOfflineAuthBefore = case stBefore.session of
                    SessionWorkspace ModeOffline{} _ -> True
                    _                                -> False

                isRedundantOnlineEvent :: Bool
                isRedundantOnlineEvent =
                    isSwrPending stBefore
                        || ( stBefore.device.networkStatus == NetworkOnline
                                && (case stBefore.device.connectionStatus of
                                        ConnError{} -> False
                                        _           -> True)
                                && not isOfflineAuthBefore
                           )
            unless isRedundantOnlineEvent $ do
                io (AuthAct . HealthChecked <$> fetchHealth env.apiClient)
                st <- get
                case st.session of
                    SessionWorkspace mode ws
                        | isJust (authModeSession mode) -> do
                            unless (Map.null ws.sync.pendingSaves) (triggerSyncNext env)
                            triggerPreferencesAndCursorsSync env
                            loadUserTemplatesFromServer env
                        | ModeOffline{} <- mode ->
                            triggerRevalidateOfflineAuth env False
                        | otherwise -> pure ()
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
    when (seqNo == st.device.authSessionSeq && isJust (currentUserProfile st)) $ do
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
    when (seqNo == st.device.authSessionSeq && isJust (currentUserProfile st)) $ do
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
    when (seqNo == st.device.authSessionSeq && currentUserId st == Just uid) $ do
        modifyWorkspaceM $ \ w ->
            let loadedMap :: Map DocumentId DocumentCursorPosition
                loadedMap = case ePositions of
                    Right items -> filterCursorPositionsForUser uid items
                    Left _      -> Map.empty
            in  w
                { cursorState = w.cursorState
                    { cursorPositions        = mergeLoadedCursorPositions w.cursorState.dirtyCursorDocIds w.cursorState.cursorPositions loadedMap
                    , cursorPositionsLoading = False
                    }
                }
        stAfterLoad <- get
        for_ (workspaceMaybe stAfterLoad >>= (.cursorState.cursorPendingServerResp)) $ \ pendingSrv -> do
            modifyWorkspaceM (\ w -> w { cursorState = w.cursorState { cursorPendingServerResp = Nothing } })
            reconcileServerCursorPositions env uid pendingSrv
        stAfter <- get
        for_ (workspaceMaybe stAfter) $ \ wsAfter ->
            when (not wsAfter.cache.offlineStoreLoading && not wsAfter.drafts.draftsLoading && not wsAfter.cache.docViewModesLoading) $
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
    case st.session of
        SessionWorkspace mode ws | seqNo == st.device.authSessionSeq && authModeUserId mode == uid -> do
            let loadedMap :: Map DocumentId EditorViewMode
                loadedMap = case eModes of
                    Right items -> filterDocViewModesForUser uid items
                    Left _      -> Map.empty

                mergedMap :: Map DocumentId EditorViewMode
                mergedMap = mergeLoadedDocViewModes ws.cache.docViewModes loadedMap

                isNarrow :: Bool
                isNarrow = st.device.isNarrowViewport || st.device.isCompactViewport

                mDelayedMode :: Maybe (EditorViewMode, Bool)
                mDelayedMode = case ws.editor.activeEditor of
                    Just ed
                        | st.device.displaySettings.device.rememberDocViewMode
                            && not (Set.member ed.selectedDoc.id ws.cache.viewModeTouchedDocIds)
                            && Map.member ed.selectedDoc.id mergedMap ->
                            Just (resolveDocumentViewMode st.device.displaySettings isNarrow mergedMap ed.selectedDoc.id ed.draft.format)
                    _ -> Nothing

                enteredPreviewWithSearch :: Bool
                enteredPreviewWithSearch = case mDelayedMode of
                    Just (ModePreview, _) -> ws.editor.searchPanel.isOpen
                    _                     -> False

                leftPreviewWithSearch :: Bool
                leftPreviewWithSearch = case mDelayedMode of
                    Just (nextMode, _) ->
                        ws.editor.editorViewMode == ModePreview && nextMode /= ModePreview && ws.editor.searchPanel.isOpen
                    Nothing -> False
            modify $ \ s ->
                let base :: ClientState
                    base = modifyWorkspace
                        (\ w -> w
                            { cache = w.cache
                                { docViewModes        = mergedMap
                                , docViewModesLoading = False
                                }
                            }
                        )
                        s
                in  case mDelayedMode of
                        Just (nextMode, nextSplitSuppressed) ->
                            let updated :: ClientState
                                updated = modifyWorkspace
                                    (\ w -> w
                                        { editor = w.editor
                                            { editorViewMode          = nextMode
                                            , splitFallbackSuppressed = nextSplitSuppressed
                                            , searchPanel             = if nextMode == ModePreview then w.editor.searchPanel { showReplace = False } else w.editor.searchPanel
                                            }
                                        }
                                    )
                                    base
                            in  if nextMode == ModePreview
                                    then syncPreviewSearchStatus Nothing updated
                                    else updated
                        Nothing -> base
            when enteredPreviewWithSearch $ do
                io_ (env.sendEditorCmd CmdClearSearch)
                unless (Txt.null ws.editor.searchPanel.query) $
                    io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)
            when leftPreviewWithSearch $ do
                stNow <- get
                for_ (workspaceMaybe stNow) $ \ wsNow ->
                    let sp :: SearchPanelState
                        sp = wsNow.editor.searchPanel
                    in  io_ $ env.sendEditorCmd $ CmdApplySearch EditorSearchParams
                            { query         = sp.query
                            , replacement   = sp.replacement
                            , caseSensitive = sp.caseSensitive
                            , wholeWord     = sp.wholeWord
                            , useRegex      = sp.useRegex
                            }
            stAfter <- get
            for_ (workspaceMaybe stAfter) $ \ wsAfter ->
                when (not wsAfter.cache.offlineStoreLoading && not wsAfter.drafts.draftsLoading && not wsAfter.cursorState.cursorPositionsLoading) $
                    finalizeFullOfflineStoreConvergence env seqNo
        _ -> pure ()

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
    case st.session of
        SessionWorkspace mode ws | seqNo == st.device.authSessionSeq && ws.editor.openingDocumentId == Just docId ->
            let uid :: UserId
                uid = authModeUserId mode

                mPending :: Maybe PendingSyncSave
                mPending = Map.lookup docId ws.sync.pendingSaves

                mHistoryMode :: Maybe HistoryMode
                mHistoryMode = st.device.routing.openingHistoryMode

                wasDeepLink :: Bool
                wasDeepLink = st.device.routing.openingFromDeepLink
            in  case eCached of
                    Right (Just cached) | cached.ownerId == uid -> do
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
                        for_ mHistoryMode (\ histMode -> syncBrowserUrl env histMode (RouteDocument effectiveDoc.id))
                        syncEditorForOpen env False
                        schedulePostOpenIdleHydration env
                    _ | Just ps <- mPending, ps.ownerId == uid -> do
                        let fallbackDoc :: Document
                            fallbackDoc = documentFromPendingSave ps
                        modify $ \ s ->
                            let opened :: ClientState
                                opened = applyDocumentLoaded env.messages docId (Right fallbackDoc) s
                            in  if isAutoOpen
                                    then opened
                                    else setAutoDismissNoticeIfEmpty env.messages.noticeOpenedFromCache opened
                        for_ mHistoryMode (\ histMode -> syncBrowserUrl env histMode (RouteDocument fallbackDoc.id))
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
                            modifyWorkspaceWithDeviceM $ \ d w ->
                                ( d
                                    { routing = d.routing
                                        { openingHistoryMode  = Nothing
                                        , openingFromDeepLink = False
                                        }
                                    , lastError =
                                        if isAutoOpen
                                            then d.lastError
                                            else Just errDetail
                                    }
                                , w
                                    { organize = w.organize { savedSearch = w.organize.savedSearch { pendingSearchJump = Nothing } }
                                    , editor   = w.editor
                                        { openingDocumentId  = Nothing
                                        , autoOpeningDraftId = Nothing
                                        , mobilePane         = if isAutoOpen || wasDeepLink then PaneList else w.editor.mobilePane
                                        }
                                    }
                                )
                            when wasDeepLink $ do
                                io_ (env.offlineStore.clearPwaLastOpenedDoc (toText st.device.routing.appBasePath) (Just uid) (Just docId))
                                reconcileFailedDeepLinkRoute env
        _ -> pure ()

-- | 'OfflineWriteChecked' アクションを処理する: IndexedDB への重要データ (pending_saves / sync_conflicts) 書き込み完了・失敗通知 (認証世代, 対象文書 ID, 結果)
handleOfflineWriteChecked ::
       ClientEnv
    -> SessionSeq
    -> Maybe DocumentId
    -> Either Text ()
    -> Effect () () ClientState ClientAction
handleOfflineWriteChecked env seqNo mDocId eRes = do
    st <- get
    when (seqNo == st.device.authSessionSeq) $ case eRes of
        Right () ->
            modifyWorkspaceM $ \ w -> w
                { sync = w.sync
                    { pendingOfflineWrites     = max 0 (w.sync.pendingOfflineWrites - 1)
                    , failedOfflineWriteDocIds = maybe w.sync.failedOfflineWriteDocIds (`Set.delete` w.sync.failedOfflineWriteDocIds) mDocId
                    }
                }
        Left errMsg ->
            modifyWorkspaceWithDeviceM $ \ d w ->
                ( d
                    { lastError    = Just (env.messages.errOfflinePersistPrefix <> " (" <> errMsg <> ")")
                    , statusNotice = Nothing
                    }
                , w
                    { sync = w.sync
                        { pendingOfflineWrites     = max 0 (w.sync.pendingOfflineWrites - 1)
                        , failedOfflineWriteDocIds = maybe w.sync.failedOfflineWriteDocIds (`Set.insert` w.sync.failedOfflineWriteDocIds) mDocId
                        }
                    }
                )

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
    when (seqNo == st.device.authSessionSeq) $ case eWrite of
        Right () -> do
            modifyWorkspaceWithDeviceM $ \ d w ->
                ( d
                    { lastError = case eCache of
                        Left cacheErr -> Just (env.messages.errOfflinePersistPrefix <> " (" <> cacheErr <> ")")
                        Right ()      -> d.lastError
                    }
                , w
                    { sync = w.sync
                        { pendingSaves             = Map.adjust (\ ps -> ps { queuedAt = persistedAt }) docId w.sync.pendingSaves
                        , pendingOfflineWrites     = max 0 (w.sync.pendingOfflineWrites - 1)
                        , failedOfflineWriteDocIds = Set.delete docId w.sync.failedOfflineWriteDocIds
                        , pendingSaveRollbacks     = Map.delete docId w.sync.pendingSaveRollbacks
                        }
                    }
                )
            stAfter <- get
            case workspaceMaybe stAfter >>= (.ui.pendingNavAfterSave) of
                Just (navDocId, nav) | navDocId == docId -> do
                    modifyWorkspaceM (\ w -> w { ui = w.ui { pendingNavAfterSave = Nothing } })
                    if isCurrentDocumentDirty stAfter
                        then abortPendingNavHandle env (Just nav)
                        else case nav of
                            NavImportDocument ->
                                modify (setStickyNotice env.messages.noticeSavedRetryImport)
                            _ -> executeNavigation env nav
                _ -> pure ()
        Left errMsg -> do
            stFail <- get
            abortPendingNavHandle env (fmap snd (workspaceMaybe stFail >>= (.ui.pendingNavAfterSave)))
            modify $ \ s ->
                let isSelected :: Bool
                    isSelected = selectedDocId s == Just docId

                    baseRolled :: ClientState
                    baseRolled = modifyWorkspaceWithDevice
                        (\ d w ->
                            let mRollback :: Maybe (Document, Maybe PendingSyncSave)
                                mRollback = Map.lookup docId w.sync.pendingSaveRollbacks

                                restoredPending :: Map DocumentId PendingSyncSave
                                restoredPending = case mRollback of
                                    Just (_, Just prevPs) -> Map.insert docId prevPs w.sync.pendingSaves
                                    _                     -> Map.delete docId w.sync.pendingSaves

                                restoredEditor :: Maybe ActiveEditor
                                restoredEditor = case (isSelected, mRollback) of
                                    (True, Just (prevDoc, _)) -> fmap (\ ed -> ed { selectedDoc = prevDoc }) w.editor.activeEditor
                                    _                         -> w.editor.activeEditor

                                restoredCached :: LruCache DocumentId CachedDocument
                                restoredCached = case mRollback of
                                    Just (prevDoc, _) -> lruAdjust (\ cd -> cd { document = prevDoc }) docId w.cache.cachedDocLru
                                    Nothing           -> w.cache.cachedDocLru

                                restoredCachedSummaries :: Map DocumentId CachedDocumentSummary
                                restoredCachedSummaries = case mRollback of
                                    Just (prevDoc, _) -> Map.adjust (\ cs -> CachedDocumentSummary cs.ownerId (toDocumentSummary prevDoc) cs.cachedAt) docId w.cache.cachedDocSummaries
                                    Nothing           -> w.cache.cachedDocSummaries

                                restoredDocSummaries :: [DocumentSummary]
                                restoredDocSummaries = case mRollback of
                                    Just (prevDoc, _) ->
                                        let prevSum :: DocumentSummary
                                            prevSum = toDocumentSummary prevDoc
                                        in  sortDocumentSummaries w.list.filterState.sortOrder
                                                (map (\ item -> if item.id == docId then prevSum else item) w.list.documentSummaries)
                                    Nothing -> w.list.documentSummaries
                            in  ( d
                                    { lastError    = Just (env.messages.errOfflinePersistPrefix <> " (" <> errMsg <> ")")
                                    , statusNotice = Nothing
                                    }
                                , w
                                    { list     = w.list { documentSummaries = restoredDocSummaries }
                                    , organize = w.organize { savedSearch = w.organize.savedSearch { pendingSearchJump = Nothing } }
                                    , editor   = w.editor { activeEditor = restoredEditor }
                                    , cache    = w.cache
                                        { cachedDocLru       = restoredCached
                                        , cachedDocSummaries = restoredCachedSummaries
                                        }
                                    , sync     = w.sync
                                        { pendingSaves             = restoredPending
                                        , pendingSaveRollbacks     = Map.delete docId w.sync.pendingSaveRollbacks
                                        , pendingOfflineWrites     = max 0 (w.sync.pendingOfflineWrites - 1)
                                        , failedOfflineWriteDocIds = Set.insert docId w.sync.failedOfflineWriteDocIds
                                        }
                                    , ui       = w.ui { pendingNavAfterSave = Nothing }
                                    }
                                )
                        )
                        s
                        & (if isSelected then closeDiffBeforeSaveModal else id)
                in  if isSelected
                        then syncAllDirtyFlags baseRolled
                        else baseRolled

-- | 'CachedDocWriteChecked' アクションを処理する: @cached_docs@ へのキャッシュ書き込み成否通知 (認証世代, 結果)
handleCachedDocWriteChecked :: ClientEnv -> SessionSeq -> Either Text () -> Effect () () ClientState ClientAction
handleCachedDocWriteChecked env seqNo eRes = do
    st <- get
    when (seqNo == st.device.authSessionSeq) $ case eRes of
        Right () -> pure ()
        Left errMsg ->
            modifyDeviceM $ \ d -> d
                { lastError = Just (env.messages.errOfflinePersistPrefix <> " (" <> errMsg <> ")")
                }

-- | 'TriggerSyncQueue' アクションを処理する: 未同期保存キューの同期を手動または自動で開始する
handleTriggerSyncQueue :: ClientEnv -> Effect () () ClientState ClientAction
handleTriggerSyncQueue env = do
    st0 <- get
    unless (isSwrPending st0) $ do
        modifyWorkspaceM $ \ w -> w
            { sync = w.sync
                { syncSkippedDocIds = Set.empty
                , syncRetryAttempt  = 0
                , syncRetrySeq      = nextReqSeq w.sync.syncRetrySeq
                }
            }
        st <- get
        case st.session of
            SessionWorkspace ModeOffline{} _ ->
                triggerRevalidateOfflineAuth env True
            SessionWorkspace _ ws ->
                if st.device.networkStatus == NetworkOffline
                    then io (AuthAct . HealthChecked <$> fetchHealth env.apiClient)
                    else do
                        case st.device.connectionStatus of
                            ConnError{} -> io (AuthAct . HealthChecked <$> fetchHealth env.apiClient)
                            _           -> pure ()
                        triggerSyncNext env
                        when (ws.account.prefsSync.prefsLocalLoaded || ws.account.prefsSync.prefsDirty || not (Set.null ws.cursorState.dirtyCursorDocIds)) $
                            triggerPreferencesAndCursorsSync env
            _ -> pure ()

-- | 'SyncLockAcquired' アクションを処理する: タブ間排他同期ロックの取得結果 (認証世代, 取得成功か)
handleSyncLockAcquired :: ClientEnv -> SessionSeq -> Bool -> Effect () () ClientState ClientAction
handleSyncLockAcquired env seqNo acquired = do
    st <- get
    case st.session of
        SessionWorkspace _ ws | seqNo == st.device.authSessionSeq -> do
            let shouldRetry :: Bool
                shouldRetry = not acquired && shouldRetrySyncAfterLockFail ws.sync.syncLockState
            modifyWorkspaceM $ \ w -> w
                { sync = w.sync { syncLockState = if acquired then SyncLockHeld else SyncLockFree }
                }
            if acquired
                then executeSyncNextItem env
                else when shouldRetry (triggerSyncNext env)
        _ -> when acquired (io_ env.offlineStore.releaseSyncLock)

-- | 'TabEventReceived' アクションを処理する: 他タブからの @BroadcastChannel@ 同期イベント受信
handleTabEventReceived :: ClientEnv -> TabSyncEvent -> Effect () () ClientState ClientAction
handleTabEventReceived env ev = do
    st <- get
    let authSeq :: SessionSeq
        authSeq = st.device.authSessionSeq
    case st.session of
        SessionWorkspace mode ws ->
            let curUid :: UserId
                curUid = authModeUserId mode
            in  case ev of
                    TabAuthStateChanged mNextUid
                        | mNextUid /= Just curUid ->
                            handleAuthUserMismatch env
                    TabDocSaved evUid mOldId newDocId _rev | curUid == evUid -> do
                        let matchSelected :: Bool
                            matchSelected = case selectedDocId st of
                                Just selId -> selId == newDocId || mOldId == Just selId
                                Nothing    -> False

                            promotedSelected :: Bool
                            promotedSelected = case (mOldId, selectedDocId st) of
                                (Just oldId, Just selId) -> selId == oldId && oldId /= newDocId
                                _                        -> False

                            isDirtySelected :: Bool
                            isDirtySelected = matchSelected && isCurrentDocumentDirty st
                        modify $ \ s -> modifyWorkspace
                            (\ w ->
                                let promotedEditor :: Maybe ActiveEditor
                                    promotedEditor =
                                        if promotedSelected
                                            then fmap (\ ed -> ed { selectedDoc = withDocumentSummary (\ sm -> sm { id = newDocId }) ed.selectedDoc }) w.editor.activeEditor
                                            else w.editor.activeEditor

                                    nextStoredDrafts :: Map DocumentId StoredDraft
                                    nextStoredDrafts = case mOldId of
                                        Just oldId | oldId /= newDocId ->
                                            case Map.lookup oldId w.drafts.storedDrafts of
                                                Just oldSd | promotedSelected && isDirtySelected ->
                                                    let migrated :: StoredDraft
                                                        migrated = StoredDraft newDocId oldSd.ownerId oldSd.titleInput oldSd.body oldSd.format oldSd.folderInput oldSd.tagsInput oldSd.baseUpdatedAt oldSd.savedAt
                                                    in  Map.insert newDocId migrated (Map.delete oldId w.drafts.storedDrafts)
                                                _ -> Map.delete oldId w.drafts.storedDrafts
                                        _ -> w.drafts.storedDrafts
                                in  w
                                    { editor  = w.editor
                                        { activeEditor = promotedEditor
                                        , writingStats = w.editor.writingStats { writingGoals = maybe w.editor.writingStats.writingGoals (\ oldId -> renameWritingGoalInMap oldId newDocId w.editor.writingStats.writingGoals) mOldId }
                                        }
                                    , drafts  = w.drafts { storedDrafts = nextStoredDrafts }
                                    , cache   = w.cache
                                        { docViewModes          = maybe w.cache.docViewModes (\ oldId -> renameDocViewModeInMap oldId newDocId w.cache.docViewModes) mOldId
                                        , viewModeTouchedDocIds = maybe w.cache.viewModeTouchedDocIds (\ oldId -> renameDocIdInSet oldId newDocId w.cache.viewModeTouchedDocIds) mOldId
                                        , cachedDocLru          = maybe id lruDelete mOldId w.cache.cachedDocLru
                                        , cachedDocSummaries    = maybe id Map.delete mOldId w.cache.cachedDocSummaries
                                        }
                                    , sync    = w.sync
                                        { pendingSaves             = maybe id Map.delete mOldId (Map.delete newDocId w.sync.pendingSaves)
                                        , syncSkippedDocIds        = maybe id Set.delete mOldId (Set.delete newDocId w.sync.syncSkippedDocIds)
                                        , syncConflicts            = maybe id Map.delete mOldId (Map.delete newDocId w.sync.syncConflicts)
                                        , failedOfflineWriteDocIds = maybe id Set.delete mOldId (Set.delete newDocId w.sync.failedOfflineWriteDocIds)
                                        , pendingSaveRollbacks     = maybe id Map.delete mOldId (Map.delete newDocId w.sync.pendingSaveRollbacks)
                                        , conflictWriteRollbacks   = maybe id Map.delete mOldId (Map.delete newDocId w.sync.conflictWriteRollbacks)
                                        }
                                    , cursorState = w.cursorState
                                        { cursorPositions        = maybe w.cursorState.cursorPositions (\ oldId -> renameCursorPositionInMap curUid oldId newDocId w.cursorState.cursorPositions) mOldId
                                        , dirtyCursorDocIds      = maybe w.cursorState.dirtyCursorDocIds (\ oldId -> renameDocIdInSet oldId newDocId w.cursorState.dirtyCursorDocIds) mOldId
                                        , cursorTouchedInSession = maybe w.cursorState.cursorTouchedInSession (\ oldId -> renameDocIdInSet oldId newDocId w.cursorState.cursorTouchedInSession) mOldId
                                        , cursorNeedsStamp       = maybe w.cursorState.cursorNeedsStamp (\ oldId -> renameDocIdInSet oldId newDocId w.cursorState.cursorNeedsStamp) mOldId
                                        }
                                    , tools   = w.tools
                                        { quickPalette = w.tools.quickPalette { recentDocIds = maybe w.tools.quickPalette.recentDocIds (\ oldId -> renameMruItem oldId newDocId w.tools.quickPalette.recentDocIds) mOldId }
                                        }
                                    }
                            )
                            s
                            & (if isDirtySelected then setStickyNotice env.messages.noticeOtherTabUpdated else id)
                        for_ mOldId $ \ oldId ->
                            io_ $ do
                                env.offlineStore.renameCursorPosition curUid oldId newDocId
                                env.offlineStore.renameDocViewMode curUid oldId newDocId
                                when (oldId /= newDocId) $ do
                                    env.offlineStore.promoteSessionDocUiState (toText st.device.routing.appBasePath) curUid oldId newDocId
                                    env.offlineStore.promotePwaLastOpenedDoc (toText st.device.routing.appBasePath) curUid oldId newDocId
                        when promotedSelected $
                            for_ mOldId $ \ oldId -> do
                                io_ (env.sendEditorCmd (CmdRenameDocumentId (toText oldId) (toText newDocId)))
                                io_ (env.draftStorage.deleteStoredDraft curUid oldId)
                                stAfterPromote <- get
                                when (isShowingDocumentUrl stAfterPromote) $
                                    syncBrowserUrl env HistoryReplace (RouteDocument newDocId)
                                when isDirtySelected (syncLocalDraftForCurrentState env)
                        when (st.device.networkStatus == NetworkOnline && isJust (authModeSession mode)) $ do
                            when (matchSelected && not isDirtySelected && isNothing ws.editor.activeSave) $
                                withAuthedApi env (\ api -> OfflineSyncAct . TabDocReloaded authSeq newDocId False <$> getDocument api newDocId)
                            when (isNothing ws.editor.activeSave && isNothing ws.sync.syncingDocId) (reloadDocumentsForCurrentFilter env)
                    TabDocPinned evUid docId nextPinned | curUid == evUid ->
                        modify (applyPinFlagToState docId nextPinned)
                    TabDocDeleted evUid docId deleteKind | curUid == evUid -> do
                        io_ (env.offlineStore.clearPwaLastOpenedDoc (toText st.device.routing.appBasePath) (Just curUid) (Just docId))
                        let matchSelected :: Bool
                            matchSelected = selectedDocId st == Just docId

                            isDirtySelected :: Bool
                            isDirtySelected = matchSelected && isCurrentDocumentDirty st

                            isPermanent :: Bool
                            isPermanent = case deleteKind of
                                TabPermanentDelete -> True
                                TabSoftDelete{}    -> False

                            isOfflineAuth :: Bool
                            isOfflineAuth = st.device.networkStatus == NetworkOffline || isNothing (authModeSession mode)

                            shouldClearLocalSelected :: Bool
                            shouldClearLocalSelected =
                                isPermanent
                                    && matchSelected
                                    && not isDirtySelected
                                    && (isLocalDocumentId docId || isOfflineAuth)

                            becameTrashedOffline :: Bool
                            becameTrashedOffline =
                                not shouldClearLocalSelected
                                    && matchSelected
                                    && not isDirtySelected
                                    && isOfflineAuth
                                    && case (deleteKind, ws.editor.activeEditor) of
                                        (TabSoftDelete (Just _), Just ed) -> isNothing ed.selectedDoc.deletedAt
                                        _                                 -> False

                            markSummaryTrashed :: Maybe UTCTime -> DocumentSummary -> DocumentSummary
                            markSummaryTrashed mTs ds = case (mTs, ds.lifecycle) of
                                (Just ts, _)            -> ds { lifecycle = DocTrashed ts }
                                (Nothing, DocTrashed _) -> ds
                                (Nothing, DocActive _)  -> ds { lifecycle = DocActive False }

                            markDocTrashed :: Maybe UTCTime -> Document -> Document
                            markDocTrashed mTs = withDocumentSummary (markSummaryTrashed mTs)
                        modify $ \ s ->
                            let nextBulkSelectedIds :: Set DocumentId
                                nextBulkSelectedIds = Set.delete docId (withWorkspaceOr Set.empty (.organize.bulkOrganize.selectedDocIds) s)

                                base :: ClientState
                                base = clearBulkConfirmIfEmpty nextBulkSelectedIds
                                    $ clearConfirmForDocIds isPermanent (Set.singleton docId)
                                    $ modifyWorkspaceWithDevice
                                        (\ d w ->
                                            let nextCachedDocs :: LruCache DocumentId CachedDocument
                                                nextCachedDocs = case deleteKind of
                                                    TabPermanentDelete -> lruDelete docId w.cache.cachedDocLru
                                                    TabSoftDelete mTs  -> lruAdjust (\ cd -> cd { document = markDocTrashed mTs cd.document }) docId w.cache.cachedDocLru

                                                nextCachedSummaries :: Map DocumentId CachedDocumentSummary
                                                nextCachedSummaries = case deleteKind of
                                                    TabPermanentDelete -> Map.delete docId w.cache.cachedDocSummaries
                                                    TabSoftDelete mTs  -> Map.adjust (\ cs -> CachedDocumentSummary cs.ownerId (markSummaryTrashed mTs cs.summary) cs.cachedAt) docId w.cache.cachedDocSummaries

                                                nextEditor :: Maybe ActiveEditor
                                                nextEditor
                                                    | shouldClearLocalSelected = Nothing
                                                    | matchSelected && not isDirtySelected = case deleteKind of
                                                        TabSoftDelete mTs | isOfflineAuth ->
                                                            fmap (\ ed -> ed { selectedDoc = markDocTrashed mTs ed.selectedDoc }) w.editor.activeEditor
                                                        _ -> w.editor.activeEditor
                                                    | otherwise = w.editor.activeEditor

                                                nextBulkOrganize :: BulkOrganizeState
                                                nextBulkOrganize = w.organize.bulkOrganize
                                                    { selectedDocIds = nextBulkSelectedIds
                                                    }
                                            in  ( d { editorSyncVersion = if becameTrashedOffline then d.editorSyncVersion + 1 else d.editorSyncVersion }
                                                , w
                                                    { organize = w.organize { bulkOrganize = nextBulkOrganize }
                                                    , editor   = w.editor
                                                        { writingStats            = w.editor.writingStats { writingGoals = if isPermanent then Map.delete docId w.editor.writingStats.writingGoals else w.editor.writingStats.writingGoals }
                                                        , activeEditor            = nextEditor
                                                        , openingDocumentId       = if shouldClearLocalSelected && w.editor.openingDocumentId == Just docId then Nothing else w.editor.openingDocumentId
                                                        , editorViewMode          = if shouldClearLocalSelected then ModeEdit else w.editor.editorViewMode
                                                        , splitFallbackSuppressed = not shouldClearLocalSelected && w.editor.splitFallbackSuppressed
                                                        , searchPanel             = if shouldClearLocalSelected then emptySearchPanelState else w.editor.searchPanel
                                                        , mobilePane              = if shouldClearLocalSelected then PaneList else w.editor.mobilePane
                                                        }
                                                    , drafts   = w.drafts
                                                        { storedDrafts       = if isDirtySelected then w.drafts.storedDrafts else Map.delete docId w.drafts.storedDrafts
                                                        , orphanedDrafts     = if isPermanent then Map.delete docId w.drafts.orphanedDrafts else w.drafts.orphanedDrafts
                                                        , restoredDraftDocId = if shouldClearLocalSelected && w.drafts.restoredDraftDocId == Just docId then Nothing else w.drafts.restoredDraftDocId
                                                        , staleDraftPrompt   = if shouldClearLocalSelected then case w.drafts.staleDraftPrompt of
                                                        Just sd | sd.docId == docId -> Nothing
                                                        other                       -> other
                                                        else w.drafts.staleDraftPrompt
                                                        }
                                                    , cache    = w.cache
                                                        { docViewModes          = if isPermanent then Map.delete docId w.cache.docViewModes else w.cache.docViewModes
                                                        , viewModeTouchedDocIds = if isPermanent then Set.delete docId w.cache.viewModeTouchedDocIds else w.cache.viewModeTouchedDocIds
                                                        , cachedDocLru          = nextCachedDocs
                                                        , cachedDocSummaries    = nextCachedSummaries
                                                        }
                                                    , sync     = w.sync
                                                        { pendingSaves             = Map.delete docId w.sync.pendingSaves
                                                        , syncSkippedDocIds        = Set.delete docId w.sync.syncSkippedDocIds
                                                        , syncConflicts            = if isPermanent then Map.delete docId w.sync.syncConflicts else w.sync.syncConflicts
                                                        , failedOfflineWriteDocIds = Set.delete docId w.sync.failedOfflineWriteDocIds
                                                        , pendingSaveRollbacks     = Map.delete docId w.sync.pendingSaveRollbacks
                                                        , conflictWriteRollbacks   = if isPermanent then Map.delete docId w.sync.conflictWriteRollbacks else w.sync.conflictWriteRollbacks
                                                        }
                                                    , cursorState  = w.cursorState
                                                        { cursorPositions        = if isPermanent then Map.delete docId w.cursorState.cursorPositions else w.cursorState.cursorPositions
                                                        , dirtyCursorDocIds      = if isPermanent then Set.delete docId w.cursorState.dirtyCursorDocIds else w.cursorState.dirtyCursorDocIds
                                                        , cursorTouchedInSession = if isPermanent then Set.delete docId w.cursorState.cursorTouchedInSession else w.cursorState.cursorTouchedInSession
                                                        , cursorNeedsStamp       = if isPermanent then Set.delete docId w.cursorState.cursorNeedsStamp else w.cursorState.cursorNeedsStamp
                                                        }
                                                    , ui       = w.ui { inspectorTab = if shouldClearLocalSelected then Nothing else w.ui.inspectorTab }
                                                    , tools    = w.tools
                                                        { quickPalette    = w.tools.quickPalette
                                                        { recentDocIds      = removeMruItem docId w.tools.quickPalette.recentDocIds
                                                        , quickSwitcherDocs = filter (\ dSum -> dSum.id /= docId) w.tools.quickPalette.quickSwitcherDocs
                                                        }
                                                        , revisionHistory = if shouldClearLocalSelected then resetRevisionHistory w.tools.revisionHistory else w.tools.revisionHistory
                                                        }
                                                    }
                                                )
                                        )
                                        s
                                    & (if shouldClearLocalSelected then closeDiffBeforeSaveModal . closeModalIf (\ m -> m == ModalExport || isExtParamPromptModal m) else id)
                                    & (if matchSelected then setStickyNotice env.messages.noticeOtherTabDeleted else id)
                            in  case base.session of
                                    SessionWorkspace mB wsB
                                        | wsB.cache.isServingOfflineCache || base.device.networkStatus == NetworkOffline || isNothing (authModeSession mB) ->
                                            let activeSummaries :: [DocumentSummary]
                                                activeSummaries = filterOfflineSummariesForState curUid base

                                                cachedTagCounts :: Map Tag Int
                                                cachedTagCounts = collectCachedTagCountsByStatus curUid wsB.list.filterState.status wsB.cache.cachedDocSummaries

                                                cachedTags :: [Tag]
                                                cachedTags = collectCachedTagsByStatus curUid wsB.list.filterState.status wsB.cache.cachedDocSummaries

                                                cachedFolderRes :: FolderListResponse
                                                cachedFolderRes = collectFolderListFromSummaries curUid wsB.list.filterState.status wsB.cache.cachedDocSummaries
                                            in  base
                                                    { session = SessionWorkspace mB wsB
                                                        { list     = wsB.list
                                                            { documentSummaries   = activeSummaries
                                                            , totalDocuments      = length activeSummaries
                                                            , documentsNextCursor = Nothing
                                                            }
                                                        , organize = wsB.organize
                                                            { availableTags        = cachedTags
                                                            , availableTagCounts   = cachedTagCounts
                                                            , availableFolders     = cachedFolderRes.folders
                                                            , folderCountsResponse = cachedFolderRes
                                                            }
                                                        , cache    = wsB.cache { isServingOfflineCache = True }
                                                        }
                                                    }
                                    _ -> base
                        when isPermanent $
                            io_ $ do
                                env.offlineStore.deleteCursorPosition curUid docId
                                env.offlineStore.deleteDocViewMode curUid docId
                                env.offlineStore.deleteSessionDocUiState (toText st.device.routing.appBasePath) curUid docId
                        when shouldClearLocalSelected $ do
                            resetEditorForDocumentLeave env
                            syncBrowserUrl env HistoryReplace RouteHome
                        when becameTrashedOffline (syncEditorFromCurrentState env False)
                        when (st.device.networkStatus == NetworkOnline && isJust (authModeSession mode)) $ do
                            when (matchSelected && not isDirtySelected && isNothing ws.editor.activeSave && not (isLocalDocumentId docId)) $
                                withAuthedApi env (\ api -> OfflineSyncAct . TabDocReloaded authSeq docId True <$> getDocument api docId)
                            when (isNothing ws.editor.activeSave) (reloadDocumentsForCurrentFilter env)
                    TabPendingUpdated evUid | curUid == evUid ->
                        io $ do
                            eSummaries <- env.offlineStore.listCachedDocumentSummaries curUid
                            ePending   <- env.offlineStore.listPendingSaves curUid
                            OfflineSyncAct . TabPendingReloaded authSeq eSummaries ePending <$> env.offlineStore.listSyncConflicts curUid
                    TabSyncLockReleased evUid | curUid == evUid ->
                        if isSyncLockAcquiring ws.sync.syncLockState
                            then modifyWorkspaceM (\ w -> w { sync = w.sync { syncLockState = SyncLockAcquiring True } })
                            else when (not (Map.null ws.sync.pendingSaves) && isNothing ws.sync.syncingDocId && not (isSyncLockHeld ws.sync.syncLockState)) $
                                triggerSyncNext env
                    TabUserPrefsUpdated evUid | curUid == evUid ->
                        unless ws.account.prefsSync.prefsPushInFlight $
                            io (PrefsSyncAct . UserExtensionPrefsLoaded authSeq ws.account.prefsSync.userPrefsMutationSeq curUid <$> env.offlineStore.loadUserExtensionPrefs curUid)
                    TabDocViewModeUpdated evUid docId viewMode | curUid == evUid ->
                        modifyWorkspaceM (\ w -> w { cache = w.cache { docViewModes = Map.insert docId viewMode w.cache.docViewModes } })
                    _ -> pure ()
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
        case st.session of
            SessionWorkspace _ ws | Just ed <- ws.editor.activeEditor, ed.selectedDoc.id == docId ->
                case eDoc of
                    Right doc -> do
                        cacheDocumentLocally env doc
                        if isCurrentDocumentDirty st || ed.hasPendingEditorBody || isJust ws.editor.activeSave
                            then modify (setStickyNotice env.messages.noticeOtherTabUpdated)
                            else do
                                let bodyUnchanged :: Bool
                                    bodyUnchanged =
                                        ed.selectedDoc.body == doc.body
                                            && ed.draft.body == doc.body

                                    editorConfigChanged :: Bool
                                    editorConfigChanged =
                                        ed.selectedDoc.deletedAt /= doc.deletedAt
                                            || ed.selectedDoc.format /= doc.format
                                modifyWorkspaceWithDeviceM $ \ d w ->
                                    let nextEditor :: Maybe ActiveEditor
                                        nextEditor = Just $ case w.editor.activeEditor of
                                            Just curEd | bodyUnchanged ->
                                                curEd
                                                    { selectedDoc          = doc
                                                    , draft                = draftFromDocument doc
                                                    , bodyDirty            = False
                                                    , metaDirty            = False
                                                    , hasPendingEditorBody = False
                                                    , editorStats          = computeTextStats (toText doc.body)
                                                    }
                                            _ -> mkCleanActiveEditor doc
                                    in  ( d { editorSyncVersion = if bodyUnchanged && not editorConfigChanged then d.editorSyncVersion else d.editorSyncVersion + 1 }
                                        , w
                                            { editor = w.editor { activeEditor = nextEditor }
                                            , tools  = w.tools
                                                { extRuntime = w.tools.extRuntime { lintDiagnostics = if bodyUnchanged then w.tools.extRuntime.lintDiagnostics else [] }
                                                }
                                            }
                                        )
                                when (not bodyUnchanged && not (null ws.tools.extRuntime.lintDiagnostics)) $
                                    io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale []))
                                when (not bodyUnchanged || editorConfigChanged) (syncEditorFromCurrentState env False)
                    Left err | fromDelete && isNotFoundError err -> do
                        for_ (currentUserId st) $ \ uid ->
                            io_ (env.offlineStore.clearPwaLastOpenedDoc (toText st.device.routing.appBasePath) (Just uid) (Just docId))
                        modify $ \ s -> modifyWorkspace
                            (\ w -> w
                                { editor  = w.editor
                                    { activeEditor            = Nothing
                                    , editorViewMode          = ModeEdit
                                    , splitFallbackSuppressed = False
                                    , writingStats            = w.editor.writingStats { writingGoals = Map.delete docId w.editor.writingStats.writingGoals }
                                    , mobilePane              = PaneList
                                    }
                                , cache   = w.cache
                                    { docViewModes          = Map.delete docId w.cache.docViewModes
                                    , viewModeTouchedDocIds = Set.delete docId w.cache.viewModeTouchedDocIds
                                    }
                                , cursorState = w.cursorState
                                    { cursorPositions        = Map.delete docId w.cursorState.cursorPositions
                                    , dirtyCursorDocIds      = Set.delete docId w.cursorState.dirtyCursorDocIds
                                    , cursorTouchedInSession = Set.delete docId w.cursorState.cursorTouchedInSession
                                    , cursorNeedsStamp       = Set.delete docId w.cursorState.cursorNeedsStamp
                                    }
                                , ui      = w.ui { inspectorTab = Nothing }
                                , tools   = w.tools { extRuntime = w.tools.extRuntime { lintDiagnostics = [] } }
                                }
                            )
                            s
                            & closeModalIf isExtParamPromptModal
                            & setStickyNotice env.messages.noticeOtherTabDeleted
                        for_ (currentUserId st) $ \ uid ->
                            io_ $ do
                                env.offlineStore.deleteCursorPosition uid docId
                                env.offlineStore.deleteDocViewMode uid docId
                                env.offlineStore.deleteSessionDocUiState (toText st.device.routing.appBasePath) uid docId
                        resetEditorForDocumentLeave env
                        syncBrowserUrl env HistoryReplace RouteHome
                    Left _ -> pure ()
            _ -> pure ()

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
    case st.session of
        SessionWorkspace mode _ | seqNo == st.device.authSessionSeq -> do
            let uid :: UserId
                uid = authModeUserId mode
            modify $ \ s -> case s.session of
                SessionWorkspace m w ->
                    let loadedSummaries :: Map DocumentId CachedDocumentSummary
                        loadedSummaries = case eSummaries of
                            Right items -> Map.fromList [ (cs.summary.id, cs) | cs <- items, cs.ownerId == uid ]
                            Left _      -> Map.empty

                        nextSummariesMap :: Map DocumentId CachedDocumentSummary
                        nextSummariesMap =
                            if isRight eSummaries
                                then Map.union loadedSummaries w.cache.cachedDocSummaries
                                else w.cache.cachedDocSummaries

                        loadedPending :: Map DocumentId PendingSyncSave
                        loadedPending = case ePending of
                            Right items -> Map.fromList [ (ps.docId, ps) | ps <- items, ps.ownerId == uid ]
                            Left _      -> w.sync.pendingSaves

                        nextPending :: Map DocumentId PendingSyncSave
                        nextPending =
                            if isJust w.sync.syncingDocId || w.sync.pendingOfflineWrites > 0
                                then mergeLoadedPendingSaves w.sync.pendingSaves loadedPending
                                else loadedPending

                        nextConflicts :: Map DocumentId SyncConflict
                        nextConflicts = case eConflicts of
                            Right items -> Map.fromList [ (sc.docId, sc) | sc <- items, sc.ownerId == uid ]
                            Left _      -> w.sync.syncConflicts

                        -- 他タブで更新された文書の旧メモリ LRU キャッシュが最新サマリ・本文検索をシャドウしないよう追い出す
                        updatedIds :: Set DocumentId
                        updatedIds = Set.union (Map.keysSet loadedSummaries) (Map.keysSet loadedPending)

                        baseWs :: WorkspaceState
                        baseWs = w
                            { cache = w.cache
                                { cachedDocLru       = lruWithoutKeys w.cache.cachedDocLru updatedIds
                                , cachedDocSummaries = nextSummariesMap
                                }
                            , sync  = w.sync
                                { pendingSaves  = nextPending
                                , syncConflicts = nextConflicts
                                }
                            }

                        base :: ClientState
                        base = s { session = SessionWorkspace m baseWs }

                        cachedTags :: [Tag]
                        cachedTags = collectCachedTagsByStatus uid baseWs.list.filterState.status nextSummariesMap

                        cachedFolderRes :: FolderListResponse
                        cachedFolderRes = collectFolderListFromSummaries uid baseWs.list.filterState.status nextSummariesMap
                    in  if baseWs.cache.isServingOfflineCache
                            then
                                let activeSummaries :: [DocumentSummary]
                                    activeSummaries = filterOfflineSummariesForState uid base
                                in  base
                                        { session = SessionWorkspace m baseWs
                                            { list     = baseWs.list
                                                { documentSummaries = activeSummaries
                                                , totalDocuments    = length activeSummaries
                                                }
                                            , organize = baseWs.organize
                                                { availableTags        = cachedTags
                                                , availableFolders     = cachedFolderRes.folders
                                                , folderCountsResponse = cachedFolderRes
                                                }
                                            }
                                        }
                            else base
                _ -> s
            stAfter <- get
            for_ (workspaceMaybe stAfter) $ \ wsAfter -> do
                when wsAfter.cache.isServingOfflineCache $
                    let q :: Text
                        q = Txt.strip wsAfter.list.filterState.searchInput
                    in  unless (Txt.null q) $
                            io (OfflineSyncAct . OfflineBodySearchFinished seqNo wsAfter.list.listRequestSeq <$> env.offlineStore.searchCachedDocumentsWithMatches uid q)
                when (stAfter.device.networkStatus == NetworkOnline
                        && not (Map.null wsAfter.sync.pendingSaves)
                        && isNothing wsAfter.sync.syncingDocId
                        && wsAfter.sync.syncLockState == SyncLockFree) $
                    triggerSyncNext env
        _ -> pure ()

-- | 'OfflineBodySearchFinished' アクションを処理する: オフライン検索時に IndexedDB カーソル走査で見つかった本文一致文書 ID 一覧とスニペットマップ (認証世代, 一覧世代, 結果)
handleOfflineBodySearchFinished ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq DocsListTag
    -> Either Text OfflineBodySearchResult
    -> Effect () () ClientState ClientAction
handleOfflineBodySearchFinished env seqNo reqSeq eSearchRes = do
    st <- get
    case (st.session, eSearchRes) of
        (SessionWorkspace mode ws, Right searchRes)
            | seqNo == st.device.authSessionSeq
                && reqSeq == ws.list.listRequestSeq
                && ws.cache.isServingOfflineCache -> do
                let uid :: UserId
                    uid = authModeUserId mode

                    mRestoreScroll :: Maybe (Int, Int)
                    mRestoreScroll = ws.account.workspaceLoad.pendingListScrollRestore
                modifyWorkspaceM $ \ w ->
                    let matchedIds :: [DocumentId]
                        matchedIds = searchRes.docIds

                        matchedSet :: Set DocumentId
                        matchedSet = Set.fromList matchedIds

                        -- ステータス・タグ・フォルダ・形式・ピン留め条件を維持しつつ、IndexedDB 本文検索結果を合成する。
                        -- 除外語 (-term) がある場合はメモリ上に本文がない文書のうち本文に除外語を含む偽陽性を排除するため、
                        -- メモリ上本文キャッシュの厳密結果と IndexedDB 全文検索の一致集合で再構築する。
                        offlineFlt :: OfflineDocumentFilter
                        offlineFlt = filterStateToOfflineFilter w.list.filterState

                        offlineFltNoSearch :: OfflineDocumentFilter
                        offlineFltNoSearch = offlineFlt { rawSearch = "" }

                        parsedSearch :: ParsedSearchQuery
                        parsedSearch = parseSearchQueryText (Txt.strip w.list.filterState.searchInput)

                        candidateSummaries :: [CachedDocumentSummary]
                        candidateSummaries =
                            [ cs
                            | (docId, cs) <- Map.toList w.cache.cachedDocSummaries
                            , Set.member docId matchedSet
                            , not (lruMember docId w.cache.cachedDocLru)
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
                                    memMatched = filterCachedDocumentsByFilter uid offlineFlt (lruElems w.cache.cachedDocLru)
                                in  Map.fromList [ (item.id, item) | item <- bodyMatchedSummaries <> memMatched ]
                            | otherwise =
                                Map.fromList [ (item.id, item) | item <- w.list.documentSummaries <> bodyMatchedSummaries ]

                        merged :: [DocumentSummary]
                        merged = sortDocumentSummaries w.list.filterState.sortOrder (Map.elems combinedMap)

                        mergedIds :: Set DocumentId
                        mergedIds = Map.keysSet combinedMap

                        memMatches :: Map DocumentId SearchMatchInfo
                        memMatches = computeOfflineSearchMatches uid offlineFlt (lruElems w.cache.cachedDocLru)

                        idbMatches :: Map DocumentId SearchMatchInfo
                        idbMatches = Map.filterWithKey
                            (\ did _ -> Set.member did mergedIds && not (lruMember did w.cache.cachedDocLru))
                            searchRes.matches

                        mergedMatches :: Map DocumentId SearchMatchInfo
                        mergedMatches = Map.union memMatches idbMatches
                    in  w
                        { list     = w.list
                            { documentSummaries = merged
                            , totalDocuments    = length merged
                            }
                        , organize = w.organize { savedSearch = w.organize.savedSearch { listSearchMatches = mergedMatches } }
                        , account  = w.account
                            { workspaceLoad = w.account.workspaceLoad
                                { pendingListScrollRestore = Nothing
                                }
                            }
                        }
                for_ mRestoreScroll $ \ (listTop, sideTop) ->
                    io_ (env.offlineStore.restoreSessionListScroll listTop sideTop)
        (SessionWorkspace _ ws, Left _)
            | seqNo == st.device.authSessionSeq
                && reqSeq == ws.list.listRequestSeq
                && ws.cache.isServingOfflineCache -> do
                let mRestoreScroll :: Maybe (Int, Int)
                    mRestoreScroll = ws.account.workspaceLoad.pendingListScrollRestore
                modifyWorkspaceM $ \ w -> w
                    { account = w.account
                        { workspaceLoad = w.account.workspaceLoad
                            { pendingListScrollRestore = Nothing
                            }
                        }
                    }
                for_ mRestoreScroll $ \ (listTop, sideTop) ->
                    io_ (env.offlineStore.restoreSessionListScroll listTop sideTop)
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
                modifyWorkspaceM $ \ w -> case Map.lookup docId w.drafts.storedDrafts of
                    Just sd -> w { drafts = w.drafts { orphanedDrafts = Map.insert docId sd w.drafts.orphanedDrafts } }
                    Nothing -> w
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
    when (seqNo == st.device.authSessionSeq) $ case eWrite of
        Right () ->
            modifyWorkspaceM $ \ w -> w
                { sync = w.sync
                    { pendingOfflineWrites     = max 0 (w.sync.pendingOfflineWrites - 1)
                    , failedOfflineWriteDocIds = Set.delete docId w.sync.failedOfflineWriteDocIds
                    , conflictWriteRollbacks   = Map.delete docId w.sync.conflictWriteRollbacks
                    }
                }
        Left errMsg ->
            modifyWorkspaceWithDeviceM $ \ d w ->
                let mRollback :: Maybe (Maybe PendingSyncSave, Maybe SyncConflict)
                    mRollback = Map.lookup docId w.sync.conflictWriteRollbacks

                    restoredPending :: Map DocumentId PendingSyncSave
                    restoredPending = case mRollback of
                        Just (Just prevPs, _) -> Map.insert docId prevPs w.sync.pendingSaves
                        Just (Nothing, _)     -> Map.delete docId w.sync.pendingSaves
                        Nothing               -> w.sync.pendingSaves

                    restoredConflicts :: Map DocumentId SyncConflict
                    restoredConflicts = case mRollback of
                        Just (_, Just prevSc) -> Map.insert docId prevSc w.sync.syncConflicts
                        Just (_, Nothing)     -> Map.delete docId w.sync.syncConflicts
                        Nothing               -> w.sync.syncConflicts
                in  ( d
                        { lastError    = Just (env.messages.errOfflinePersistPrefix <> " (" <> errMsg <> ")")
                        , statusNotice = Nothing
                        }
                    , w
                        { sync = w.sync
                            { pendingSaves             = restoredPending
                            , syncConflicts            = restoredConflicts
                            , conflictWriteRollbacks   = Map.delete docId w.sync.conflictWriteRollbacks
                            , pendingOfflineWrites     = max 0 (w.sync.pendingOfflineWrites - 1)
                            , failedOfflineWriteDocIds = Set.insert docId w.sync.failedOfflineWriteDocIds
                            }
                        }
                    )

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
        for_ (workspaceMaybe stBefore) $ \ wsBefore ->
            when (wsBefore.sync.syncingDocId == Just docId) $ case eDoc of
                Right doc -> do
                    let idChanged :: Bool
                        idChanged = docId /= doc.id

                        isSameSelected :: Bool
                        isSameSelected =
                            selectedDocId stBefore == Just docId
                                || selectedDocId stBefore == Just doc.id

                        mSentItem :: Maybe PendingSyncSave
                        mSentItem = wsBefore.sync.syncingItem <|> Map.lookup docId wsBefore.sync.pendingSaves

                        sentDraft :: EditorDraft
                        sentDraft = case mSentItem of
                            Just ps -> draftFromPendingSave ps
                            Nothing -> draftFromDocument doc

                        mergedDraft :: EditorDraft
                        mergedDraft =
                            if isSameSelected
                                then mergeDraftAfterSave sentDraft (draftFromDocument doc) (activeDraftOrEmpty stBefore)
                                else activeDraftOrEmpty stBefore

                        stillDirty :: Bool
                        stillDirty = isSameSelected && (hasPendingBody stBefore || isDraftDirty doc mergedDraft)

                        -- 同期通信中に実質ペイロードが異なる新しい未同期保存が積まれていた場合は削除せず最新 baseRevision へ引き継ぐ
                        mSupersededPending :: Maybe PendingSyncSave
                        mSupersededPending = case (mSentItem, Map.lookup docId wsBefore.sync.pendingSaves) of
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
                    modify $ \ s -> case s.session of
                        SessionWorkspace m w ->
                            let curUid :: UserId
                                curUid = authModeUserId m

                                basePending :: Map DocumentId PendingSyncSave
                                basePending = Map.delete docId (Map.delete doc.id w.sync.pendingSaves)

                                nextPending :: Map DocumentId PendingSyncSave
                                nextPending = case mSupersededPending of
                                    Just newer -> Map.insert doc.id newer basePending
                                    Nothing    -> basePending

                                nextCached :: LruCache DocumentId CachedDocument
                                nextCached = if idChanged then lruDelete docId w.cache.cachedDocLru else w.cache.cachedDocLru

                                nextCachedSummaries :: Map DocumentId CachedDocumentSummary
                                nextCachedSummaries = if idChanged then Map.delete docId w.cache.cachedDocSummaries else w.cache.cachedDocSummaries

                                nextStoredDrafts :: Map DocumentId StoredDraft
                                nextStoredDrafts =
                                    let cleanedOld :: Map DocumentId StoredDraft
                                        cleanedOld = Map.delete docId w.drafts.storedDrafts
                                    in  if isSameSelected
                                            then
                                                if stillDirty
                                                    then cleanedOld
                                                    else Map.delete doc.id cleanedOld
                                            else case (idChanged, Map.lookup docId w.drafts.storedDrafts) of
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
                                nextConflicts = Map.delete docId (Map.delete doc.id w.sync.syncConflicts)

                                summary :: DocumentSummary
                                summary = toDocumentSummary doc

                                nextSummaries :: [DocumentSummary]
                                nextSummaries = case w.list.filterState.status of
                                    StatusTrashed -> w.list.documentSummaries
                                    _             ->
                                        if any (\ item -> item.id == docId || item.id == doc.id) w.list.documentSummaries
                                            then sortDocumentSummaries w.list.filterState.sortOrder (summary : filter (\ item -> item.id /= docId && item.id /= doc.id) w.list.documentSummaries)
                                            else w.list.documentSummaries

                                nextSkipped :: Set DocumentId
                                nextSkipped = Set.delete docId (Set.delete doc.id w.sync.syncSkippedDocIds)

                                updated :: ClientState
                                updated = ClientState
                                    { device = s.device
                                        { routing = s.device.routing
                                            { pendingDeepLinkDocId =
                                                if idChanged && s.device.routing.pendingDeepLinkDocId == Just docId
                                                    then Just doc.id
                                                    else s.device.routing.pendingDeepLinkDocId
                                            }
                                        , editorSyncVersion = if isSameSelected && not stillDirty then s.device.editorSyncVersion + 1 else s.device.editorSyncVersion
                                        , connectionStatus  = ConnOnline
                                        , networkStatus     = NetworkOnline
                                        , lastError         = if Set.null nextSkipped then Nothing else s.device.lastError
                                        }
                                    , session = SessionWorkspace m w
                                        { list    = w.list { documentSummaries = nextSummaries }
                                        , editor  = w.editor
                                            { writingStats      = w.editor.writingStats
                                            { writingGoals =
                                                if idChanged
                                                    then renameWritingGoalInMap docId doc.id w.editor.writingStats.writingGoals
                                                    else w.editor.writingStats.writingGoals
                                            }
                                            , activeEditor      = if isSameSelected
                                            then fmap (\ ed -> ed
                                                { selectedDoc = doc
                                                , draft       = mergedDraft
                                                , editorStats = if not stillDirty then computeTextStats (toText doc.body) else ed.editorStats
                                                }) w.editor.activeEditor
                                            else w.editor.activeEditor
                                            , openingDocumentId = if idChanged && w.editor.openingDocumentId == Just docId
                                                then Just doc.id
                                                else w.editor.openingDocumentId
                                            }
                                        , drafts  = w.drafts
                                            { storedDrafts       = nextStoredDrafts
                                            , restoredDraftDocId = if idChanged && w.drafts.restoredDraftDocId == Just docId
                                                then if stillDirty then Just doc.id else Nothing
                                                else w.drafts.restoredDraftDocId
                                            }
                                        , cache   = w.cache
                                            { cachedDocLru          = nextCached
                                            , cachedDocSummaries    = nextCachedSummaries
                                            , docViewModes          = if idChanged
                                                then renameDocViewModeInMap docId doc.id w.cache.docViewModes
                                                else w.cache.docViewModes
                                            , viewModeTouchedDocIds = if idChanged
                                                then renameDocIdInSet docId doc.id w.cache.viewModeTouchedDocIds
                                                else w.cache.viewModeTouchedDocIds
                                            }
                                        , sync    = w.sync
                                            { syncingDocId             = Nothing
                                            , syncingItem              = Nothing
                                            , syncSkippedDocIds        = nextSkipped
                                            , pendingSaves             = nextPending
                                            , pendingOfflineWrites     = w.sync.pendingOfflineWrites + 1
                                            , failedOfflineWriteDocIds = Set.delete docId (Set.delete doc.id w.sync.failedOfflineWriteDocIds)
                                            , pendingSaveRollbacks     = Map.delete docId (Map.delete doc.id w.sync.pendingSaveRollbacks)
                                            , conflictWriteRollbacks   = Map.delete docId (Map.delete doc.id w.sync.conflictWriteRollbacks)
                                            , syncConflicts            = nextConflicts
                                            , syncRetryAttempt         = 0
                                            , syncRetrySeq             = nextReqSeq w.sync.syncRetrySeq
                                            }
                                        , cursorState = w.cursorState
                                            { cursorPositions        = if idChanged
                                                then renameCursorPositionInMap curUid docId doc.id w.cursorState.cursorPositions
                                                else w.cursorState.cursorPositions
                                            , dirtyCursorDocIds      = if idChanged && (Set.member docId w.cursorState.dirtyCursorDocIds || Map.member docId w.cursorState.cursorPositions)
                                                then Set.insert doc.id (Set.delete docId w.cursorState.dirtyCursorDocIds)
                                                else w.cursorState.dirtyCursorDocIds
                                            , cursorTouchedInSession = if idChanged
                                                then renameDocIdInSet docId doc.id w.cursorState.cursorTouchedInSession
                                                else w.cursorState.cursorTouchedInSession
                                            , cursorNeedsStamp       = if idChanged
                                                then renameDocIdInSet docId doc.id w.cursorState.cursorNeedsStamp
                                                else w.cursorState.cursorNeedsStamp
                                            }
                                        , tools   = w.tools
                                            { quickPalette = w.tools.quickPalette
                                            { recentDocIds =
                                                if idChanged
                                                    then renameMruItem docId doc.id w.tools.quickPalette.recentDocIds
                                                    else w.tools.quickPalette.recentDocIds
                                            }
                                            }
                                        }
                                    }
                            in  (if isSameSelected then syncDirtyFlagsKeepPending else id) updated
                                    & (if Map.null nextPending then setAutoDismissNotice env.messages.noticeSyncCompleted else id)
                        _ -> s
                    cacheDocumentLocally env doc
                    when (idChanged && Map.member docId wsBefore.editor.writingStats.writingGoals) $ do
                        modifyWorkspaceM (\ w -> w { account = w.account { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq } } })
                        persistCurrentUserPrefs env
                    stPostSync <- get
                    let mMigratedDraft :: Maybe StoredDraft
                        mMigratedDraft =
                            if idChanged && not isSameSelected
                                then workspaceMaybe stPostSync >>= (Map.lookup doc.id . (.drafts.storedDrafts))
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
                    when (not isSameSelected && wsBefore.editor.openingDocumentId == Just docId) $ do
                        let effectiveDoc :: Document
                            effectiveDoc = maybe doc (`applyPendingSaveToDocument` doc) mSupersededPending

                            mHistoryMode :: Maybe HistoryMode
                            mHistoryMode = if idChanged then Just HistoryReplace else stBefore.device.routing.openingHistoryMode
                        modify $ \ s ->
                            applyDocumentLoaded env.messages doc.id (Right effectiveDoc) (modifyWorkspace (\ w -> w { editor = w.editor { openingDocumentId = Just doc.id } }) s)
                        for_ mHistoryMode (\ histMode -> syncBrowserUrl env histMode (RouteDocument doc.id))
                        syncEditorForOpen env False
                    stAfter <- get
                    for_ (workspaceWithMode stAfter) $ \ (modeAfter, wsAfter) -> do
                        let uid :: UserId
                            uid = authModeUserId modeAfter
                        when idChanged $
                            io_ $ do
                                env.offlineStore.promoteSessionDocUiState (toText stAfter.device.routing.appBasePath) uid docId doc.id
                                env.offlineStore.promotePwaLastOpenedDoc (toText stAfter.device.routing.appBasePath) uid docId doc.id
                        io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid (if idChanged then Just docId else Nothing) doc.id doc.revision))
                        flushDirtyCursorsToServer env
                        if Map.null wsAfter.sync.pendingSaves
                            then do
                                releaseSyncLockIfHeld env
                                reloadDocumentsForCurrentFilter env
                                reloadTagsAndFolders env
                            else triggerSyncNext env
                Left err
                    | isNetworkError err -> do
                        modifyWorkspaceWithDeviceM $ \ d w ->
                            ( d { networkStatus = NetworkOffline }
                            , w { sync = w.sync { syncingDocId = Nothing, syncingItem = Nothing } }
                            )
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
                        case wsBefore.sync.syncingItem <|> Map.lookup docId wsBefore.sync.pendingSaves of
                            Nothing ->
                                modifyWorkspaceM (\ w -> w { sync = w.sync { syncingDocId = Nothing, syncingItem = Nothing } })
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
                                modifyWorkspaceWithDeviceM $ \ d w ->
                                    ( d { lastError = Nothing }
                                    , w
                                        { sync = w.sync
                                            { syncingDocId           = Nothing
                                            , syncingItem            = Nothing
                                            , syncSkippedDocIds      = Set.delete docId w.sync.syncSkippedDocIds
                                            , pendingSaves           = Map.delete docId w.sync.pendingSaves
                                            , syncConflicts          = Map.insert docId provisionalConflict w.sync.syncConflicts
                                            , conflictWriteRollbacks = Map.insertWith (\ _ old -> old) docId (Map.lookup docId w.sync.pendingSaves, Map.lookup docId w.sync.syncConflicts) w.sync.conflictWriteRollbacks
                                            , pendingOfflineWrites   = w.sync.pendingOfflineWrites + 1
                                            }
                                        }
                                    )
                                io $ do
                                    when (isNotFoundError err || isDocumentInTrashError err) $
                                        env.offlineStore.clearPwaLastOpenedDoc (toText stBefore.device.routing.appBasePath) (Just pendingItem.ownerId) (Just docId)
                                    now <- env.getCurrentUtcTime
                                    eWrite <- env.offlineStore.putSyncConflict provisionalConflict { detectedAt = now }
                                    when (isRight eWrite) $ do
                                        env.offlineStore.deletePendingSave pendingItem.ownerId docId
                                        env.offlineStore.broadcastTabEvent (TabPendingUpdated pendingItem.ownerId)
                                    pure (OfflineSyncAct (SyncConflictPersisted seqNo docId eWrite))
                        stAfter <- get
                        for_ (workspaceMaybe stAfter) $ \ wsAfter ->
                            if Map.null wsAfter.sync.pendingSaves
                                then do
                                    modifyWorkspaceM (\ w -> w { sync = w.sync { syncRetryAttempt = 0, syncRetrySeq = nextReqSeq w.sync.syncRetrySeq } })
                                    releaseSyncLockIfHeld env
                                    reloadDocumentsForCurrentFilter env
                                else triggerSyncNext env
                    | otherwise -> do
                        -- 5xx 等の一時エラーは当パス内のみスキップして後続文書の同期を継続する (Head-of-line blocking 回避)
                        modifyWorkspaceWithDeviceM $ \ d w ->
                            ( d { lastError = Just (formatApiClientError env.messages err) }
                            , w
                                { sync = w.sync
                                    { syncingDocId      = Nothing
                                    , syncingItem       = Nothing
                                    , syncSkippedDocIds = Set.insert docId w.sync.syncSkippedDocIds
                                    }
                                }
                            )
                        triggerSyncNext env

-- | 'SyncRetryTimerFired' アクションを処理する: 指数バックオフ自動再試行タイマーの発火。
-- オフライン状態かつブラウザがオンライン (@navigator.onLine === true@) の場合は @GET /api/health@ で再接続を確認し、
-- オンライン状態で 5xx/429 スキップ済みキューが残存する場合はスキップ集合を解除して再同期する。
handleSyncRetryTimerFired :: ClientEnv -> SessionSeq -> ReqSeq SyncRetryTag -> Int -> Effect () () ClientState ClientAction
handleSyncRetryTimerFired env authSeq retrySeq attempt = do
    st <- get
    case st.session of
        SessionWorkspace _ ws | authSeq == st.device.authSessionSeq && retrySeq == ws.sync.syncRetrySeq ->
            if st.device.networkStatus == NetworkOffline
                then withSink $ \ sink -> do
                    browserOnline <- env.offlineStore.isBrowserOnline
                    when browserOnline $ do
                        eHealth <- fetchHealth env.apiClient
                        sink (OfflineSyncAct (SyncReconnectProbed authSeq retrySeq attempt eHealth))
                else when (not (Map.null ws.sync.pendingSaves) && not (Set.null ws.sync.syncSkippedDocIds)) $ do
                    modifyWorkspaceM (\ w -> w { sync = w.sync { syncSkippedDocIds = Set.empty } })
                    triggerSyncNext env
        _ -> pure ()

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
    case st.session of
        SessionWorkspace _ ws | authSeq == st.device.authSessionSeq && retrySeq == ws.sync.syncRetrySeq ->
            case eHealth of
                Right health -> do
                    modify $ \ s -> modifyWorkspace
                        (\ w ->
                            if Map.null w.sync.pendingSaves
                                then w
                                    { sync = w.sync
                                        { syncSkippedDocIds = Set.empty
                                        , syncRetryAttempt  = 0
                                        , syncRetrySeq      = nextReqSeq w.sync.syncRetrySeq
                                        }
                                    }
                                else w { sync = w.sync { syncSkippedDocIds = Set.empty } }
                        )
                        (applyHealthResult env.messages (Right health) s)
                    stOnline <- get
                    case stOnline.session of
                        SessionWorkspace modeOnline wsOnline
                            | isJust (authModeSession modeOnline) -> do
                                unless (Map.null wsOnline.sync.pendingSaves) (triggerSyncNext env)
                                when (wsOnline.account.prefsSync.prefsLocalLoaded || wsOnline.account.prefsSync.prefsDirty || not (Set.null wsOnline.cursorState.dirtyCursorDocIds)) $
                                    triggerPreferencesAndCursorsSync env
                            | ModeOffline{} <- modeOnline ->
                                triggerRevalidateOfflineAuth env False
                            | otherwise -> pure ()
                        _ -> pure ()
                Left err -> do
                    modify (applyHealthResult env.messages (Left err))
                    stAfter <- get
                    when (stAfter.device.networkStatus == NetworkOffline) $
                        scheduleReconnectProbeIfOnline env
        _ -> pure ()

-- | 'ApplyConflictLocalCopy' アクションを処理する: 競合退避されたローカル変更をエディタへ反映して確認・編集する
handleApplyConflictLocalCopy :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleApplyConflictLocalCopy env docId = do
    st <- get
    case st.session of
        SessionWorkspace mode ws -> case (authModeSession mode, Map.lookup docId ws.sync.syncConflicts) of
            (Just _, Just conflict)
                | conflict.kind /= ConflictServerNotFound && conflict.kind /= ConflictInTrash ->
                    if isCurrentDocumentDirty st
                        then modifyWorkspaceM (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav (NavApplyConflictLocal docId)) } })
                        else executeNavigation env (NavApplyConflictLocal docId)
            _ -> pure ()
        _ -> pure ()

-- | 'ConflictLocalApplyLoaded' アクションを処理する: 競合退避反映前の最新サーバ文書取得応答 (認証世代, 文書 ID, 結果)
handleConflictLocalApplyLoaded ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleConflictLocalApplyLoaded env seqNo docId eDoc =
    guardAuthResponse env seqNo eDoc $
        withWorkspaceM $ \ ws ->
            case Map.lookup docId ws.sync.syncConflicts of
                Nothing -> pure ()
                Just conflict -> case eDoc of
                    Right serverDoc
                        | isTrashed serverDoc ->
                            markConflictInTrash env docId conflict
                        | otherwise -> do
                            cacheDocumentLocally env serverDoc
                            applyConflictToEditor env serverDoc conflict
                    Left _ ->
                        case fmap (.document) (lruLookup docId ws.cache.cachedDocLru) of
                            Just cachedDoc
                                | isTrashed cachedDoc -> markConflictInTrash env docId conflict
                                | otherwise           -> applyConflictToEditor env cachedDoc conflict
                            Nothing -> pure ()

-- | 'RecoverConflictAsNewDocument' アクションを処理する: 競合退避されたローカル変更を別名の新規文書としてサーバへ保存する
handleRecoverConflictAsNewDocument :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleRecoverConflictAsNewDocument env docId = do
    st <- get
    case st.session of
        SessionWorkspace mode ws -> case (authModeSession mode, Map.lookup docId ws.sync.syncConflicts) of
            (Just _, Just conflict)
                | st.device.networkStatus == NetworkOnline
                    && not ws.list.isCreatingDocument
                    && not ws.list.isImportingDocument ->
                    -- 同一文書を開いており、かつ現在のドラフトが退避済みの conflict.localSave と完全一致している場合のみ
                    -- 不要な未保存確認モーダルをスキップする (退避後に追記編集がある場合は確認モーダルで保護する)。
                    let isUnmodifiedSameConflictDraft :: Bool
                        isUnmodifiedSameConflictDraft = case ws.editor.activeEditor of
                            Just ed
                                | ed.selectedDoc.id == docId
                                    && not ed.hasPendingEditorBody ->
                                    case validateEditorDraft ed.draft of
                                        Right req ->
                                            req.title == conflict.localSave.title
                                                && req.body == conflict.localSave.body
                                                && req.format == conflict.localSave.format
                                                && req.folder == conflict.localSave.folder
                                                && req.tags == conflict.localSave.tags
                                        Left _ -> False
                            _ -> False
                    in  if isCurrentDocumentDirty st && not isUnmodifiedSameConflictDraft
                            then modifyWorkspaceM (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav (NavRecoverConflictAsNew docId)) } })
                            else executeNavigation env (NavRecoverConflictAsNew docId)
            _ -> pure ()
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
            shouldReloadList = withWorkspaceOr False (.list.pendingListReloadAfterCreate) stBefore
        modify $ \ s ->
            let base :: ClientState
                base = modifyWorkspace (\ w -> w { list = w.list { pendingListReloadAfterCreate = False } }) (applyDocumentCreated env.messages eDoc s)
            in  case eDoc of
                    Right _ -> setAutoDismissNotice env.messages.noticeConflictRecovered
                        $ modifyWorkspace
                            (\ w -> w
                                { list   = w.list { filterState = if shouldReloadList then defaultFilterState else w.list.filterState }
                                , drafts = w.drafts { storedDrafts = Map.delete oldDocId w.drafts.storedDrafts }
                                , sync   = w.sync
                                    { syncConflicts          = Map.delete oldDocId w.sync.syncConflicts
                                    , conflictWriteRollbacks = Map.delete oldDocId w.sync.conflictWriteRollbacks
                                    }
                                }
                            )
                            base
                    Left _ -> base
        syncEditorFromCurrentState env False
        case eDoc of
            Right doc -> do
                modifyDeviceM (\ d -> d { routing = d.routing { pendingDeepLinkDocId = Nothing } })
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
                selectedDocId st /= Just docId || not (isCurrentDocumentDirty st)
        modify $ \ s -> modifyWorkspace
            (\ w -> w
                { drafts = w.drafts
                    { storedDrafts       = if shouldDeleteDraft then Map.delete docId w.drafts.storedDrafts else w.drafts.storedDrafts
                    , restoredDraftDocId = if shouldDeleteDraft && w.drafts.restoredDraftDocId == Just docId then Nothing else w.drafts.restoredDraftDocId
                    , staleDraftPrompt   = case w.drafts.staleDraftPrompt of
                    Just sd | shouldDeleteDraft && sd.docId == docId -> Nothing
                    other                                            -> other
                    }
                , sync   = w.sync
                    { syncConflicts            = Map.delete docId w.sync.syncConflicts
                    , failedOfflineWriteDocIds = Set.delete docId w.sync.failedOfflineWriteDocIds
                    , conflictWriteRollbacks   = Map.delete docId w.sync.conflictWriteRollbacks
                    }
                }
            )
            s
            & closeModalIf (isConflictModalForDoc docId)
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
    case st.session of
        SessionWorkspace mode ws -> case (authModeSession mode, Map.lookup docId ws.sync.syncConflicts) of
            (Just _, Just conflict)
                | st.device.networkStatus == NetworkOnline
                    && isNothing (conflictMergeMaybe st)
                    && isMergeableConflict conflict -> do
                let nextSeq :: ReqSeq MergeTag
                    nextSeq = nextReqSeq ws.sync.mergeRequestSeq

                    authSeq :: SessionSeq
                    authSeq = st.device.authSessionSeq
                modifyWorkspaceWithDeviceM $ \ d w ->
                    ( d { lastError = Nothing }
                    , w
                        { sync = w.sync { mergeRequestSeq = nextSeq }
                        , ui   = w.ui { activeModal = Just (ModalConflictMerge (MergeLoading nextSeq docId)) }
                        }
                    )
                withAuthedApi env $ \ api -> do
                    eServerDoc <- getDocument api docId
                    eBaseRev   <- getDocumentRevision api docId conflict.localSave.baseRevision
                    pure (DraftCenterMergeAct (ConflictMergeLoaded authSeq nextSeq docId eServerDoc eBaseRev))
            _ -> pure ()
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
    guardAuthResponse env seqNo firstAuthErr $
        withWorkspaceM $ \ ws ->
            case (ws.ui.activeModal, Map.lookup docId ws.sync.syncConflicts) of
                (Just (ModalConflictMerge (MergeLoading activeSeq activeDocId)), Just conflict)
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
                                modifyWorkspaceWithDeviceM $ \ d w ->
                                    ( d { lastError = Nothing }
                                    , w { ui = w.ui { activeModal = Just (ModalConflictMerge (MergeReady session)) } }
                                    )
                            (Left err, _) ->
                                modify $ \ s -> closeModalIf isConflictMergeModal
                                    $ modifyDevice (\ d -> d { lastError = Just (formatApiClientError env.messages err) }) s
                            (_, Left err) ->
                                modify $ \ s -> closeModalIf isConflictMergeModal
                                    $ modifyDevice (\ d -> d { lastError = Just (formatApiClientError env.messages err) }) s
                _ -> pure ()

-- | 'SelectMergeChoice' アクションを処理する: 3-way マージ内の特定競合ブロックの解決方針を選択する
handleSelectMergeChoice :: ConflictIndex -> ConflictChoice -> Effect () () ClientState ClientAction
handleSelectMergeChoice idx choice =
    modifyWorkspaceWithDeviceM $ \ d w -> case w.ui.activeModal of
        Just (ModalConflictMerge (MergeReady ms)) | not ms.isSavingMerge && not ms.isSavingAsNew ->
            ( d { lastError = Nothing }
            , w
                { ui = w.ui
                    { activeModal = Just (ModalConflictMerge (MergeReady ms
                    { choices           = Map.insert idx choice ms.choices
                    , activeConflictIdx = Just idx
                    }))
                    }
                }
            )
        _ -> (d, w)

-- | 'SelectMergeMetadataChoice' アクションを処理する: 3-way マージ内の特定メタデータ項目 (タイトル・形式・フォルダ・タグ) の採用方針を選択する
handleSelectMergeMetadataChoice :: MetadataField -> MetadataChoice -> Effect () () ClientState ClientAction
handleSelectMergeMetadataChoice field metaChoice =
    modifyWorkspaceWithDeviceM $ \ d w -> case w.ui.activeModal of
        Just (ModalConflictMerge (MergeReady ms)) | not ms.isSavingMerge && not ms.isSavingAsNew ->
            ( d { lastError = Nothing }
            , w
                { ui = w.ui
                    { activeModal = Just (ModalConflictMerge (MergeReady ms { metadataChoices = Map.insert field metaChoice ms.metadataChoices }))
                    }
                }
            )
        _ -> (d, w)

-- | 'SelectAllMergeChoices' アクションを処理する: 3-way マージ内の全競合ブロックへ一括で解決方針を設定する
handleSelectAllMergeChoices :: ConflictChoice -> Effect () () ClientState ClientAction
handleSelectAllMergeChoices choice =
    modifyWorkspaceWithDeviceM $ \ d w -> case w.ui.activeModal of
        Just (ModalConflictMerge (MergeReady ms)) | not ms.isSavingMerge && not ms.isSavingAsNew ->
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
            in  ( d { lastError = Nothing }
                , w { ui = w.ui { activeModal = Just (ModalConflictMerge (MergeReady ms { choices = allChoices, metadataChoices = nextMeta })) } }
                )
        _ -> (d, w)

-- | 'SaveResolvedMerge' アクションを処理する: 3-way マージ結果をサーバへ保存 (@PUT /api/documents/{id}@ with @base_revision@) する
handleSaveResolvedMerge :: ClientEnv -> Effect () () ClientState ClientAction
handleSaveResolvedMerge env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws -> case (authModeSession mode, ws.ui.activeModal) of
            (Just session, Just (ModalConflictMerge (MergeReady ms))) | not ms.isSavingMerge && not ms.isSavingAsNew ->
                case resolveMergeOutcome ms.choices ms.mergeOutcome of
                    Left _ ->
                        modifyDeviceM (\ d -> d { lastError = Just env.messages.errMergeUnresolved })
                    Right mergedText ->
                        case validateDocumentBody (DocumentBody mergedText) of
                            Left vErr ->
                                modifyDeviceM (\ d -> d { lastError = Just (formatValidationError env.messages vErr) })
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
                                modifyWorkspaceWithDeviceM $ \ d w ->
                                    ( d { lastError = Nothing }
                                    , w { ui = w.ui { activeModal = Just (ModalConflictMerge (MergeReady ms { isSavingMerge = True })) } }
                                    )
                                withAuthedApi env (\ api -> DraftCenterMergeAct . ConflictMergeSaved st.device.authSessionSeq ms.docId <$> updateDocument api session.csrfToken ms.docId updateReq)
            _ -> pure ()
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
        for_ (workspaceMaybe stBefore) $ \ wsBefore -> case eDoc of
            Right doc -> do
                let openingFresh :: Bool
                    openingFresh = isNothing wsBefore.editor.activeEditor

                    shouldOpenOrSync :: Bool
                    shouldOpenOrSync =
                        openingFresh
                            || selectedDocId stBefore == Just doc.id

                    isNarrow :: Bool
                    isNarrow = stBefore.device.isNarrowViewport || stBefore.device.isCompactViewport

                    (nextMode, nextSplitSuppressed)
                        | openingFresh =
                            resolveDocumentViewMode stBefore.device.displaySettings isNarrow wsBefore.cache.docViewModes doc.id doc.format
                        | otherwise =
                            (wsBefore.editor.editorViewMode, wsBefore.editor.splitFallbackSuppressed)

                    enteredPreviewWithSearch :: Bool
                    enteredPreviewWithSearch = openingFresh && nextMode == ModePreview && wsBefore.editor.searchPanel.isOpen
                modify $ \ s ->
                    let updated :: ClientState
                        updated = closeModalIf isConflictMergeModal
                            $ modifyWorkspaceWithDevice
                                (\ d w ->
                                    let summary :: DocumentSummary
                                        summary = toDocumentSummary doc

                                        nextSummaries :: [DocumentSummary]
                                        nextSummaries = case w.list.filterState.status of
                                            StatusTrashed -> w.list.documentSummaries
                                            _             ->
                                                if any (\ item -> item.id == doc.id) w.list.documentSummaries
                                                    then sortDocumentSummaries w.list.filterState.sortOrder (summary : filter (\ item -> item.id /= doc.id) w.list.documentSummaries)
                                                    else w.list.documentSummaries
                                    in  ( d
                                            { routing = d.routing
                                                { pendingDeepLinkDocId = if shouldOpenOrSync then Nothing else d.routing.pendingDeepLinkDocId
                                                }
                                            , editorSyncVersion = if shouldOpenOrSync then d.editorSyncVersion + 1 else d.editorSyncVersion
                                            , lastError         = Nothing
                                            }
                                        , w
                                            { list   = w.list { documentSummaries = nextSummaries }
                                            , editor = w.editor
                                                { activeEditor            = if shouldOpenOrSync then Just (mkCleanActiveEditor doc) else w.editor.activeEditor
                                                , editorViewMode          = nextMode
                                                , splitFallbackSuppressed = nextSplitSuppressed
                                                , searchPanel             = if enteredPreviewWithSearch then w.editor.searchPanel { showReplace = False } else w.editor.searchPanel
                                                }
                                            , drafts = w.drafts
                                                { storedDrafts       = Map.delete doc.id w.drafts.storedDrafts
                                                , draftSyncState     = if shouldOpenOrSync then DraftSyncIdle else w.drafts.draftSyncState
                                                , restoredDraftDocId = if shouldOpenOrSync then Nothing else w.drafts.restoredDraftDocId
                                                , staleDraftPrompt   = if shouldOpenOrSync then Nothing else w.drafts.staleDraftPrompt
                                                }
                                            , sync   = w.sync
                                                { syncConflicts            = Map.delete doc.id w.sync.syncConflicts
                                                , pendingSaves             = Map.delete doc.id w.sync.pendingSaves
                                                , failedOfflineWriteDocIds = Set.delete doc.id w.sync.failedOfflineWriteDocIds
                                                , pendingSaveRollbacks     = Map.delete doc.id w.sync.pendingSaveRollbacks
                                                , conflictWriteRollbacks   = Map.delete doc.id w.sync.conflictWriteRollbacks
                                                }
                                            }
                                        )
                                )
                                s
                            & setAutoDismissNotice env.messages.noticeMergeSaved
                    in  if enteredPreviewWithSearch
                            then syncPreviewSearchStatus Nothing updated
                            else updated
                when enteredPreviewWithSearch $ do
                    io_ (env.sendEditorCmd CmdClearSearch)
                    unless (Txt.null wsBefore.editor.searchPanel.query) $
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
                when (withWorkspaceOr False (\ w -> w.tools.revisionHistory.isOpen && w.tools.revisionHistory.documentId == Just doc.id) stAfter) $
                    loadRevisionListForDocument env doc.id False
                reloadDocumentsForCurrentFilter env
                reloadTagsAndFolders env
            Left err ->
                case conflictMergeMaybe stBefore of
                    Just (MergeReady ms) | ms.docId == docId && isDocumentInTrashError err ->
                        case Map.lookup docId wsBefore.sync.syncConflicts of
                            Just conflict -> markConflictInTrash env docId conflict
                            Nothing ->
                                modify $ \ s -> closeModalIf isConflictMergeModal
                                    $ modifyDevice (\ d -> d { lastError = Just env.messages.errSyncInTrashReason }) s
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
                            nextMergeSeq = nextReqSeq wsBefore.sync.mergeRequestSeq
                        modifyWorkspaceWithDeviceM $ \ d w ->
                            ( d { lastError = Nothing }
                            , w
                                { sync = w.sync { mergeRequestSeq = nextMergeSeq }
                                , ui   = w.ui { activeModal = Just (ModalConflictMerge (MergeReady ms { isSavingMerge = True })) }
                                }
                            )
                        withAuthedApi env (\ api -> DraftCenterMergeAct . ConflictMergeReloaded seqNo nextMergeSeq docId preservedLocal <$> getDocument api docId)
                    _ ->
                        modify $ \ s ->
                            mapConflictMergeModal
                                (mapMergeReady (\ ms -> if ms.docId == docId then ms { isSavingMerge = False } else ms))
                                (modifyDevice (\ d -> d { lastError = Just (formatApiClientError env.messages err) }) s)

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
    guardAuthResponse env seqNo eNewServerDoc $
        withWorkspaceM $ \ ws ->
            when (ws.sync.mergeRequestSeq == reqSeq) $ case (ws.ui.activeModal, eNewServerDoc) of
                (Just (ModalConflictMerge (MergeReady prevMs)), Right newServerDoc) | prevMs.docId == docId ->
                    if isTrashed newServerDoc
                        then case Map.lookup docId ws.sync.syncConflicts of
                            Just conflict -> markConflictInTrash env docId conflict
                            Nothing ->
                                modify $ \ s -> closeModalIf isConflictMergeModal
                                    $ modifyDevice (\ d -> d { lastError = Just env.messages.errSyncInTrashReason }) s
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
                            modify $ \ s -> setStickyNotice env.messages.noticeMergeReloaded
                                $ modifyWorkspaceWithDevice
                                    (\ d w ->
                                        ( d { lastError = Nothing }
                                        , w { ui = w.ui { activeModal = Just (ModalConflictMerge (MergeReady nextSession)) } }
                                        )
                                    )
                                    s
                (Just (ModalConflictMerge (MergeReady prevMs)), Left err) | prevMs.docId == docId ->
                    modifyWorkspaceWithDeviceM $ \ d w ->
                        ( d { lastError = Just (formatApiClientError env.messages err) }
                        , w { ui = w.ui { activeModal = Just (ModalConflictMerge (MergeReady prevMs { isSavingMerge = False })) } }
                        )
                _ -> pure ()

-- | 'CloseConflictMerge' アクションを処理する: 3-way マージ解決モーダルを閉じる
handleCloseConflictMerge :: Effect () () ClientState ClientAction
handleCloseConflictMerge =
    modify $ \ s -> case conflictMergeMaybe s of
        Just (MergeReady ms) | ms.isSavingMerge || ms.isSavingAsNew -> s
        _ -> closeModalIf isConflictMergeModal
            $ modifyWorkspace (\ w -> w { sync = w.sync { mergeRequestSeq = nextReqSeq w.sync.mergeRequestSeq } }) s

-- | 'ToggleMergeCleanRegion' アクションを処理する: 3-way マージ内の折りたたまれた無競合 ('MergeClean') ブロックを開閉する
handleToggleMergeCleanRegion :: Int -> Effect () () ClientState ClientAction
handleToggleMergeCleanRegion regionIdx =
    modify $ mapConflictMergeModal $ mapMergeReady $ \ ms ->
        let nextExpanded :: Set Int
            nextExpanded =
                if Set.member regionIdx ms.expandedCleanRegions
                    then Set.delete regionIdx ms.expandedCleanRegions
                    else Set.insert regionIdx ms.expandedCleanRegions
        in  ms { expandedCleanRegions = nextExpanded }

-- | 'JumpToNextUnresolvedConflict' アクションを処理する: 3-way マージ内の次の未解決競合カードへスクロール移動する
handleJumpToNextUnresolvedConflict :: ClientEnv -> Effect () () ClientState ClientAction
handleJumpToNextUnresolvedConflict env = do
    st <- get
    case conflictMergeMaybe st of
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
                            modifyWorkspaceM $ \ w -> w
                                { ui = w.ui
                                    { activeModal = Just (ModalConflictMerge (MergeReady ms
                                    { lastJumpedConflictIdx = Just nextIdx
                                    , activeConflictIdx     = Just nextIdx
                                    , mergeViewTab          = MergeTabResolve
                                    }))
                                    }
                                }
                            io_ (env.scrollElementIntoViewById ("tt-merge-conflict-" <> toText nextIdx))
        _ -> pure ()

-- | 'OpenDraftCenter' アクションを処理する: 全フォルダ横断ドラフトセンターモーダルを開く (M68 Phase 2)。
-- M73 Phase 1 の文書ダイレクト起動後で全オフラインストアが未読込の場合は、ここでオンデマンド読込を開始する。
handleOpenDraftCenter :: ClientEnv -> Effect () () ClientState ClientAction
handleOpenDraftCenter env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when (not ws.ui.isLoggingOut
                && not (authModeIsSwrPending mode)
                && (not (hasBlockingModalOpen st) || isDraftCenterOpen st)) $ do
            modifyWorkspaceM $ \ w -> w
                { drafts = w.drafts
                    { draftCenter = w.drafts.draftCenter
                    { confirmDiscardAllDrafts = False
                    }
                    }
                , ui     = w.ui
                    { activeModal = Just ModalDraftCenter
                    , activeMenu  = Nothing
                    }
                , tools  = w.tools
                    { quickPalette = w.tools.quickPalette
                    { commandPaletteQuery = ""
                    }
                    }
                }
            ensureFullOfflineStoreLoaded env

-- | 'CloseDraftCenter' アクションを処理する: ドラフトセンターモーダルを閉じる (M68 Phase 2)
handleCloseDraftCenter :: Effect () () ClientState ClientAction
handleCloseDraftCenter =
    modify $ \ s -> closeModalIf (== ModalDraftCenter)
        $ modifyWorkspace
            (\ w -> w
                { drafts = w.drafts
                    { draftCenter = w.drafts.draftCenter
                    { confirmDiscardAllDrafts = False
                    }
                    }
                }
            )
            s

-- | 'DraftCenterDiscardDraft' アクションを処理する: ドラフトセンターから指定文書の未保存ローカルドラフトを破棄する (M68 Phase 2)
handleDraftCenterDiscardDraft :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleDraftCenterDiscardDraft env docId =
    withWorkspaceWithModeM $ \ mode ws ->
        when (isNothing ws.editor.activeSave && not ws.ui.isLoggingOut && not (authModeIsSwrPending mode)) $ do
            case ws.editor.activeEditor of
                Just ed | ed.selectedDoc.id == docId -> do
                    let doc :: Document
                        doc = ed.selectedDoc
                    modify $ \ s -> setAutoDismissNotice env.messages.diffUi.noticeDraftDiscardedOne
                        $ modifyWorkspaceWithDevice
                            (\ d w ->
                                ( d { editorSyncVersion = d.editorSyncVersion + 1 }
                                , w
                                    { editor = w.editor { activeEditor = Just (mkCleanActiveEditor doc) }
                                    , drafts = w.drafts
                                        { storedDrafts       = Map.delete docId w.drafts.storedDrafts
                                        , draftSyncState     = DraftSyncIdle
                                        , restoredDraftDocId = Nothing
                                        , staleDraftPrompt   = Nothing
                                        , draftCenter        = w.drafts.draftCenter { confirmDiscardAllDrafts = False }
                                        }
                                    }
                                )
                            )
                            s
                        & closeDiffBeforeSaveModal
                    syncEditorFromCurrentState env True
                _ ->
                    modify $ \ s -> setAutoDismissNotice env.messages.diffUi.noticeDraftDiscardedOne
                        $ modifyWorkspace
                            (\ w -> w
                                { drafts = w.drafts
                                    { storedDrafts       = Map.delete docId w.drafts.storedDrafts
                                    , restoredDraftDocId = if w.drafts.restoredDraftDocId == Just docId then Nothing else w.drafts.restoredDraftDocId
                                    , staleDraftPrompt   = case w.drafts.staleDraftPrompt of
                                    Just sd | sd.docId == docId -> Nothing
                                    other                       -> other
                                    , draftCenter        = w.drafts.draftCenter { confirmDiscardAllDrafts = False }
                                    }
                                }
                            )
                            s
            io_ (env.draftStorage.deleteStoredDraft (authModeUserId mode) docId)

-- | 'DraftCenterRequestDiscardAllDrafts' アクションを処理する: 未保存ドラフト全件破棄の 2 段階確認を開始する (M68 Phase 2)
handleDraftCenterRequestDiscardAllDrafts :: Effect () () ClientState ClientAction
handleDraftCenterRequestDiscardAllDrafts = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (isNothing ws.editor.activeSave && not (null (collectDraftCenterStoredDrafts st))) $
            modifyWorkspaceM (\ w -> w { drafts = w.drafts { draftCenter = w.drafts.draftCenter { confirmDiscardAllDrafts = True } } })

-- | 'DraftCenterCancelDiscardAllDrafts' アクションを処理する: 未保存ドラフト全件破棄の 2 段階確認をキャンセルする (M68 Phase 2)
handleDraftCenterCancelDiscardAllDrafts :: Effect () () ClientState ClientAction
handleDraftCenterCancelDiscardAllDrafts =
    modifyWorkspaceM (\ w -> w { drafts = w.drafts { draftCenter = w.drafts.draftCenter { confirmDiscardAllDrafts = False } } })

-- | 'DraftCenterConfirmDiscardAllDrafts' アクションを処理する: 孤立ドラフトを除く全未保存ローカルドラフトを一括破棄する (M68 Phase 2)
handleDraftCenterConfirmDiscardAllDrafts :: ClientEnv -> Effect () () ClientState ClientAction
handleDraftCenterConfirmDiscardAllDrafts env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when (isNothing ws.editor.activeSave && not ws.ui.isLoggingOut && not (authModeIsSwrPending mode)) $ do
            let targetIds :: [DocumentId]
                targetIds = map (\ (did, _, _) -> did) (collectDraftCenterStoredDrafts st)

                targetIdSet :: Set DocumentId
                targetIdSet = Set.fromList targetIds

                shouldRevertSelected :: Bool
                shouldRevertSelected = case ws.editor.activeEditor of
                    Just ed -> not (isTrashed ed.selectedDoc) && (isCurrentDocumentDirty st || Set.member ed.selectedDoc.id targetIdSet)
                    Nothing -> False
            if shouldRevertSelected
                then for_ ws.editor.activeEditor $ \ ed -> do
                    let doc :: Document
                        doc = ed.selectedDoc
                    modify $ \ s -> setAutoDismissNotice env.messages.diffUi.noticeDraftsAllDiscarded
                        $ modifyWorkspaceWithDevice
                            (\ d w ->
                                ( d { editorSyncVersion = d.editorSyncVersion + 1 }
                                , w
                                    { editor = w.editor { activeEditor = Just (mkCleanActiveEditor doc) }
                                    , drafts = w.drafts
                                        { storedDrafts       = Map.withoutKeys w.drafts.storedDrafts targetIdSet
                                        , draftSyncState     = DraftSyncIdle
                                        , restoredDraftDocId = Nothing
                                        , staleDraftPrompt   = Nothing
                                        , draftCenter        = w.drafts.draftCenter { confirmDiscardAllDrafts = False }
                                        }
                                    }
                                )
                            )
                            s
                        & closeDiffBeforeSaveModal
                    syncEditorFromCurrentState env True
                else
                    modify $ \ s -> setAutoDismissNotice env.messages.diffUi.noticeDraftsAllDiscarded
                        $ modifyWorkspace
                            (\ w -> w
                                { drafts = w.drafts
                                    { storedDrafts       = Map.withoutKeys w.drafts.storedDrafts targetIdSet
                                    , restoredDraftDocId = case w.drafts.restoredDraftDocId of
                                    Just rid | Set.member rid targetIdSet -> Nothing
                                    other                                 -> other
                                    , staleDraftPrompt   = case w.drafts.staleDraftPrompt of
                                    Just sd | Set.member sd.docId targetIdSet -> Nothing
                                    other                                     -> other
                                    , draftCenter        = w.drafts.draftCenter { confirmDiscardAllDrafts = False }
                                    }
                                }
                            )
                            s
            let uid :: UserId
                uid = authModeUserId mode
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
    modify $ mapConflictMergeModal $ mapMergeReady (\ ms -> ms { mergeViewTab = tab })

-- | 'SetMergeCompareBaseline' アクションを処理する: 3-way マージ競合カードの比較基準を切り替える (M68 Phase 2)
handleSetMergeCompareBaseline :: MergeCompareBaseline -> Effect () () ClientState ClientAction
handleSetMergeCompareBaseline baseline =
    modify $ mapConflictMergeModal $ mapMergeReady (\ ms -> ms { compareBaseline = baseline })

-- | 'SetMergePreviewBaseline' アクションを処理する: 3-way マージ結果プレビューの差分比較基準を切り替える (M68 Phase 2)
handleSetMergePreviewBaseline :: MergePreviewBaseline -> Effect () () ClientState ClientAction
handleSetMergePreviewBaseline baseline =
    modify $ mapConflictMergeModal $ mapMergeReady $ \ ms -> ms
        { previewBaseline      = baseline
        , previewDiffLineLimit = defaultDiffLineLimit
        }

-- | 'ExpandMergePreviewDiff' アクションを処理する: 3-way マージ結果プレビュー差分の表示行数上限を拡張する (M68 Phase 2)
handleExpandMergePreviewDiff :: Bool -> Effect () () ClientState ClientAction
handleExpandMergePreviewDiff showAll =
    modify $ mapConflictMergeModal $ mapMergeReady $ \ ms ->
        let nextLimit :: Int
            nextLimit
                | showAll = maxBound
                | ms.previewDiffLineLimit > maxBound - defaultDiffLineLimit = maxBound
                | otherwise = ms.previewDiffLineLimit + defaultDiffLineLimit
        in  ms { previewDiffLineLimit = nextLimit }

-- | 'FocusMergeConflict' アクションを処理する: 3-way マージ内の指定競合ブロックをアクティブ化する (M68 Phase 2)
handleFocusMergeConflict :: ConflictIndex -> Effect () () ClientState ClientAction
handleFocusMergeConflict idx =
    modify $ mapConflictMergeModal $ mapMergeReady $ \ ms ->
        if conflictIndexValue idx < ms.mergeOutcome.conflictCount
            then ms
                { activeConflictIdx = Just idx
                , mergeViewTab      = MergeTabResolve
                }
            else ms

-- | 'JumpToMergeConflictStep' アクションを処理する: 3-way マージ内で次 (+1) / 前 (-1) の競合カードへ循環移動しスクロールする (M68 Phase 2)
handleJumpToMergeConflictStep :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleJumpToMergeConflictStep env delta = do
    st <- get
    case conflictMergeMaybe st of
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
                        modifyWorkspaceM $ \ w -> w
                            { ui = w.ui
                                { activeModal = Just (ModalConflictMerge (MergeReady ms
                                { activeConflictIdx = Just nextIdx
                                , mergeViewTab      = MergeTabResolve
                                }))
                                }
                            }
                        io_ (env.scrollElementIntoViewById ("tt-merge-conflict-" <> toText nextIdx))
        _ -> pure ()

-- | 'InsertConflictCustomTemplate' アクションを処理する: カスタム手動編集欄へ指定候補（ローカル / サーバ / 両方 / Base）を貼り付ける (M68 Phase 2)
handleInsertConflictCustomTemplate :: ConflictIndex -> ConflictChoice -> Effect () () ClientState ClientAction
handleInsertConflictCustomTemplate idx templateChoice =
    modifyWorkspaceWithDeviceM $ \ d w -> case w.ui.activeModal of
        Just (ModalConflictMerge (MergeReady ms)) | not ms.isSavingMerge && not ms.isSavingAsNew ->
            case [ cb | MergeConflict cb <- ms.mergeOutcome.regions, cb.conflictIndex == idx ] of
                (cb : _) ->
                    let tplText :: Text
                        tplText = resolveConflictBlock templateChoice cb
                    in  ( d { lastError = Nothing }
                        , w
                            { ui = w.ui
                                { activeModal = Just (ModalConflictMerge (MergeReady ms
                                { choices           = Map.insert idx (ChooseCustom tplText) ms.choices
                                , activeConflictIdx = Just idx
                                }))
                                }
                            }
                        )
                [] -> (d, w)
        _ -> (d, w)

-- | 'SaveMergedAsNewDocument' アクションを処理する: 解決済み 3-way マージ結果を別名の新規文書として保存する (M68 Phase 2)。
-- 他文書または同一文書の追加編集が未保存のまま開かれている場合は確認モーダル ('NavSaveMergedAsNew') を挟んで消失を防ぐ。
handleSaveMergedAsNewDocument :: ClientEnv -> Effect () () ClientState ClientAction
handleSaveMergedAsNewDocument env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws -> case (authModeSession mode, ws.ui.activeModal) of
            (Just _, Just (ModalConflictMerge (MergeReady ms)))
                | st.device.networkStatus == NetworkOnline
                    && not ms.isSavingMerge
                    && not ms.isSavingAsNew
                    && not ws.list.isCreatingDocument
                    && not ws.list.isImportingDocument ->
                    case buildMergeSaveAsNewRequest
                            env.messages.untitledDocument
                            env.messages.diffUi.mergeSaveAsNewTitleSuffix
                            env.messages.diffUi.mergeSaveAsNewNoteSuffix
                            ms of
                        Left (Left _) ->
                            modifyDeviceM (\ d -> d { lastError = Just env.messages.errMergeUnresolved })
                        Left (Right vErr) ->
                            modifyDeviceM (\ d -> d { lastError = Just (formatValidationError env.messages vErr) })
                        Right _ ->
                            let isUnmodifiedSameConflictDraft :: Bool
                                isUnmodifiedSameConflictDraft = case ws.editor.activeEditor of
                                    Just ed
                                        | ed.selectedDoc.id == ms.docId
                                            && not ed.hasPendingEditorBody ->
                                            case validateEditorDraft ed.draft of
                                                Right req ->
                                                    req.title == ms.localSave.title
                                                        && req.body == ms.localSave.body
                                                        && req.format == ms.localSave.format
                                                        && req.folder == ms.localSave.folder
                                                        && req.tags == ms.localSave.tags
                                                Left _ -> False
                                    _ -> False
                            in  if isCurrentDocumentDirty st && not isUnmodifiedSameConflictDraft
                                    then modifyWorkspaceM (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav NavSaveMergedAsNew) } })
                                    else executeSaveMergedAsNew env
            _ -> pure ()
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
            shouldReloadList = withWorkspaceOr False (.list.pendingListReloadAfterCreate) stBefore
        case eDoc of
            Right newDoc -> do
                modify $ \ s ->
                    let base :: ClientState
                        base = applyDocumentCreated env.messages (Right newDoc) s
                    in  closeModalIf isConflictMergeModal
                            $ setAutoDismissNotice env.messages.diffUi.noticeMergeSavedAsNew
                            $ modifyWorkspaceWithDevice
                                (\ d w ->
                                    ( d { lastError = Nothing }
                                    , w
                                        { list   = w.list
                                            { pendingListReloadAfterCreate = False
                                            , filterState                  = if shouldReloadList then defaultFilterState else w.list.filterState
                                            }
                                        , drafts = w.drafts { storedDrafts = Map.delete origDocId w.drafts.storedDrafts }
                                        , sync   = w.sync
                                            { syncConflicts            = Map.delete origDocId w.sync.syncConflicts
                                            , pendingSaves             = Map.delete origDocId w.sync.pendingSaves
                                            , failedOfflineWriteDocIds = Set.delete origDocId w.sync.failedOfflineWriteDocIds
                                            , pendingSaveRollbacks     = Map.delete origDocId w.sync.pendingSaveRollbacks
                                            , conflictWriteRollbacks   = Map.delete origDocId w.sync.conflictWriteRollbacks
                                            }
                                        }
                                    )
                                )
                                base
                syncEditorFromCurrentState env False
                modifyDeviceM (\ d -> d { routing = d.routing { pendingDeepLinkDocId = Nothing } })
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
                modify $ \ s ->
                    mapConflictMergeModal
                        (mapMergeReady (\ ms -> if ms.docId == origDocId then ms { isSavingAsNew = False } else ms))
                        (modifyWorkspaceWithDevice
                            (\ d w ->
                                ( d { lastError = Just (formatApiClientError env.messages apiErr) }
                                , w
                                    { list = w.list
                                        { isCreatingDocument           = False
                                        , pendingListReloadAfterCreate = False
                                        }
                                    }
                                )
                            )
                            s
                        )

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
        handleOfflineBodySearchFinished env a1 a2 a3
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

isConflictModalForDoc :: DocumentId -> ActiveModal -> Bool
isConflictModalForDoc docId (ModalConflictMerge (MergeLoading _ mid)) = mid == docId
isConflictModalForDoc docId (ModalConflictMerge (MergeReady ms))      = ms.docId == docId
isConflictModalForDoc _     _                                         = False

mapMergeReady :: (MergeSession -> MergeSession) -> ConflictMergeState -> ConflictMergeState
mapMergeReady f (MergeReady ms) = MergeReady (f ms)
mapMergeReady _ other           = other
