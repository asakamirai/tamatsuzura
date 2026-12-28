{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.Update.Nav
    ( triggerSessionBootstrap
    , triggerSessionBootstrapWithNetworkCheck
    , loadOfflineWorkspace
    , loadDocumentFirstWorkspace
    , bootstrapAuthenticatedWorkspace
    , bootstrapOfflineWorkspace
    , handleDocumentLocalBootstrapLoaded
    , handlePostOpenIdleHydrationFired
    , handleBackgroundProtectedDataChecked
    , reconcileFailedDeepLinkRoute
    , openDocumentWithMode
    , maybeOpenInitialDocument
    , postOfflineStoreLoaded
    , finalizeFullOfflineStoreConvergence
    , resolvePendingWikiLinkAfterFullOfflineLoad
    , discardLocalUnsyncedDocument
    , loadAuthenticatedWorkspace
    , executeNavigation
    , executeWorkspaceShortcutAction
    , consumePendingWorkspaceShortcut
    ) where

import           Control.Monad                   (unless, when)
import           Control.Monad.State.Class       (get)
import           Data.Foldable                   (for_)
import           Data.Function                   ((&))
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe, isJust, isNothing)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Miso                            (Effect, io, io_, modify)
import           TamaTsuzura.Client.Api
    ( ApiClientError
    , createDocument
    , fetchStorageUsage
    , fetchUserCursorPositions
    , fetchWorkspaceBootstrap
    , getDocument
    , listDocuments
    )
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorage(..)
    , DraftSyncState(..)
    , StoredDraft(..)
    , latestStoredDraft
    )
import           TamaTsuzura.Client.FileTransfer
    ( FileTransferClient(..)
    )
import           TamaTsuzura.Client.FolderTree
    ( collectFolderListFromSummaries
    )
import           TamaTsuzura.Client.I18n
    ( EditorToolsUiMessages(..)
    , UiMessages(..)
    , formatValidationError
    )
import           TamaTsuzura.Client.OfflineSync
    ( CachedDocument(..)
    , CachedDocumentSummary(..)
    , ConflictKind(..)
    , DocumentCursorPosition(..)
    , DocumentLocalBootstrap(..)
    , DocumentViewMode(..)
    , EditorViewMode
    , LocalProtectedDataSummary(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , SyncConflict(..)
    , TabDeleteKind(..)
    , TabSyncEvent(..)
    , buildConflictRecoveryRequest
    , hasAnyProtectedLocalCount
    , isLocalDocumentId
    , mergeLoadedPendingSaves
    , toCachedDocumentSummary
    )
import qualified TamaTsuzura.Client.OfflineSync  as OS
    ( SessionUiSnapshot(..)
    )
import           TamaTsuzura.Client.QuickPalette
    ( removeMruItem
    )
import           TamaTsuzura.Client.Routing
    ( AppRoute(..)
    , BrowserRouter(..)
    , HistoryMode(..)
    , PwaShortcutAction(..)
    , formatAppRoute
    )
import           TamaTsuzura.Common.Api
    ( BootstrapSection(..)
    , CreateDocumentRequest(..)
    , DocumentListQuery
    , DocumentStatusFilter(..)
    , FolderListResponse(..)
    , allBootstrapSections
    )
import           TamaTsuzura.Common.Search       (SearchMatchInfo)
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , UserId
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentId
    , DocumentSummary(..)
    , FolderPath
    , isTrashed
    )
import           TamaTsuzura.Common.Text         (ToText(..))

import           TamaTsuzura.Client.Action
    ( AccountSettingsAction(..)
    , ClientAction(..)
    , AuthAction(..)
    , BackupZipAction(..)
    , DocumentsAction(..)
    , LifecycleAction(..)
    , OfflineSyncAction(..)
    , PrefsSyncAction(..)
    )
import           TamaTsuzura.Client.Ids
    ( DocsListTag
    , ReqSeq
    , SessionSeq
    , TemplatesFetchTag
    , UserPrefsMutationTag
    , nextReqSeq
    , nextSessionSeq
    )
import           TamaTsuzura.Client.Logic
    ( applyDocumentLoaded
    )
import           TamaTsuzura.Client.State
    ( ClientEnv(..)
    , ConnectionStatus(..)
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
    , WsTransferState(..)
    , WorkspaceState(..)
    , SessionState(..)
    , authModeSession
    , authModeUserId
    , authModeIsSwrPending
    , asyncReadyMaybe
    , defaultFilterState
    , workspaceMaybe
    , workspaceWithMode
    , withWorkspaceOr
    , modifyDevice
    , modifyWorkspace
    , modifyWorkspaceWithDevice
    , advanceResetCountersFrom
    , currentAuthSession
    , currentUserId
    , MobilePane(..)
    , PendingNavigation(..)
    , ConfirmDialog(..)
    , ActiveModal(..)
    , BacklinksData(..)
    , BacklinksState(..)
    , InspectorTab(..)
    , closeDiffBeforeSaveModal
    , closeModalIf
    , conflictMergeMaybe
    , ActiveEditor(..)
    , ActiveSaveOp(..)
    , FilterState(..)
    , selectedDocId
    , selectedDocumentMaybe
    , lruDelete
    , lruLookup
    , DraftReconcileResult(..)
    , resetRevisionHistory
    , PrefsSyncStatus(..)
    , BulkOrganizeState(..)
    , emptyBulkOrganizeState
    , TemplateModalState(..)
    , ClientState(..)
    , BulkTrashState(..)
    , WritingStatsState(..)
    , PrefsSyncState(..)
    , RoutingState(..)
    , WorkspaceLoadState(..)
    , SavedSearchState(..)
    , QuickPaletteState(..)
    , setRecentDocIds
    )
import           TamaTsuzura.Client.State.Helpers
    ( mkCleanActiveEditor
    , reconcileDocumentWithDraft
    , buildRecoveryRequestFromStoredDraft
    , buildCreateRequestFromFilter
    , applyPendingSaveToDocument
    , documentFromPendingSave
    , insertCachedDocWithLru
    , touchCachedDoc
    , filterOfflineSummariesForState
    , computeOfflineSearchMatchesForState
    , buildListQueryFromFilter
    , sessionListUiToFilterContext
    , isCurrentDocumentDirty
    , isSwrPending
    , closeSettingsModalStateIfIdle
    , hasActiveBatchJob
    , hasBlockingModalOpen
    , setAutoDismissNotice
    , setAutoDismissNoticeIfEmpty
    , clearAutoDismissNotice
    , setFilterStatus
    , clearSelectedDocumentState
    , isStickyRouteError
    , mergeLoadedDocViewModes
    , resolveWikiLinkTitleInState
    )
import           TamaTsuzura.Client.Update.Core
    ( enterPublicShareRoute
    , syncBrowserUrl
    , currentAppRoute
    , getCurrentUserWithDozeRetry
    , enterInvalidPublicShareRoute
    , createLocalOfflineDocumentWithFolder
    , executeCreateFromTemplate
    , executeDuplicateDocument
    , executeForkFromRevision
    , executeSaveMergedAsNew
    , resetEditorForDocumentLeave
    , refreshSelectedDocumentIfClean
    , reloadTagsAndFolders
    , reloadDocumentsForCurrentFilter
    , withAuthedApi
    , closeBackupZipModalIfIdle
    , executeLogout
    , markConflictInTrash
    , applyConflictToEditor
    , triggerSyncNext
    , syncEditorFromCurrentState
    , syncEditorForOpen
    , ensureTagsAndFoldersLoaded
    , ensureSidebarWorkspaceLoaded
    , ensureFullOfflineStoreLoaded
    , schedulePostOpenIdleHydration
    , requestDocumentBacklinks
    , requestPersistentStorageIfEligible
    , schedulePersistentStorageCheckAfterIdle
    , loadDocLocalBootstrapWithFallback
    , checkProtectedLocalDataWithFallback
    , modifyDeviceM
    , modifyWorkspaceM
    , modifyWorkspaceWithDeviceM
    )
import           TamaTsuzura.Client.Update.PrefsSync
    ( mergeLoadedCursorPositions
    , persistCurrentUserPrefs
    , flushSelectedCursorPosition
    )

-- | アプリ起動時の現在認証セッション取得 (@GET /api/auth/me@) とオンライン状態確認を発行する。
-- M73 Phase 1 では認証済み起動の CGI 同時起動数を最小化するため @GET /api/health@ を初期クリティカルパスから外し、
-- 未認証画面遷移時のみ遅延取得して @registrationEnabled@ を反映する。
triggerSessionBootstrap :: ClientEnv -> Effect () () ClientState ClientAction
triggerSessionBootstrap env = triggerSessionBootstrapWithNetworkCheck env True

-- | 現在認証セッション取得 (@GET /api/auth/me@) を発行する。
-- 第 2 引数が 'False' のときはオンライン状態確認 (@isBrowserOnline@) を 'BootDeviceSnapshotLoaded' 側へ委譲し、
-- 起動時の重複 @io@ 発行を抑止する (M83 P-BOOT-03)。
triggerSessionBootstrapWithNetworkCheck :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
triggerSessionBootstrapWithNetworkCheck env checkNetwork = do
    st <- get
    let nextAuthSeq :: SessionSeq
        nextAuthSeq = nextSessionSeq st.device.authSessionSeq
    modify $ \ s -> ClientState
        { device = s.device
            { connectionStatus = ConnChecking
            , authSessionSeq   = nextAuthSeq
            , lastError        = Nothing
            , resetCounters    = advanceResetCountersFrom s
            }
        , session = SessionBooting
        }
    when checkNetwork $
        io $ do
            online <- env.offlineStore.isBrowserOnline
            pure (OfflineSyncAct (NetworkStatusChanged (if online then NetworkOnline else NetworkOffline)))
    io (AuthAct . AuthSessionChecked nextAuthSeq <$> getCurrentUserWithDozeRetry env env.apiClient)

-- | オンライン認証確立後、初期ルート・PWA App Shortcuts・PWA スタンドアロン最終閲覧記憶に応じて文書ファースト起動と一覧起動を分岐する (M73 / M86)。
-- 起動時オープン優先順位: 明示的 @/documents/\<id\>@ URL > PWA App Shortcuts (@?action=new@ / @?action=list@) > PWA スタンドアロン最終閲覧文書 > 通常一覧＆ドラフト自動復元。
-- 初期 URL 読み取り ('initialRoutePending') や別ユーザーキャッシュスクラブ ('bootAuthScrubPending') が
-- 未完了の場合は到着側へ委ね、同一認証セッションで二重起動しないよう冪等化する。
bootstrapAuthenticatedWorkspace :: ClientEnv -> Effect () () ClientState ClientAction
bootstrapAuthenticatedWorkspace env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        unless (st.device.routing.initialRoutePending
                || ws.account.workspaceLoad.bootAuthScrubPending
                || ws.account.workspaceLoad.workspaceBootstrapped) $ do
            let mShortcut :: Maybe PwaShortcutAction
                mShortcut = st.device.routing.pendingShortcutAction

                mTargetDoc :: Maybe (DocumentId, Bool)
                mTargetDoc = case mShortcut of
                    Just _  -> Nothing
                    Nothing -> resolveBootDocumentTarget st
            modifyWorkspaceWithDeviceM $ \ d w ->
                ( d
                    { pwaRestoreDocId = Nothing
                    , routing         = d.routing
                        { pendingShortcutAction        = Nothing
                        , suppressInitialDraftAutoOpen =
                            isJust mShortcut || d.routing.suppressInitialDraftAutoOpen
                        }
                    , bootSessionUi   = case mShortcut of
                        Just ShortcutCreateNew -> Nothing
                        _                      -> d.bootSessionUi
                    }
                , w { account = w.account { workspaceLoad = w.account.workspaceLoad { workspaceBootstrapped = True } } }
                )
            case mShortcut of
                Just ShortcutOpenList -> do
                    io_ (env.offlineStore.clearPwaLastOpenedDoc (toText st.device.routing.appBasePath) (Just (authModeUserId mode)) Nothing)
                    modifyWorkspaceM (\ w -> w { editor = w.editor { mobilePane = PaneList } })
                    loadAuthenticatedWorkspace env
                Just ShortcutCreateNew -> do
                    loadAuthenticatedWorkspace env
                    executeNavigation env NavCreateDocument
                Nothing -> case mTargetDoc of
                    Just (targetId, fromPwaHomeRestore) -> loadDocumentFirstWorkspaceWithOrigin env fromPwaHomeRestore targetId
                    Nothing                             -> loadAuthenticatedWorkspace env

-- | オフラインキャッシュ認証確立後、初期ルートと PWA スタンドアロン最終閲覧記憶に応じて文書ファースト起動と一覧起動を分岐する (M73 Phase 1 / Phase 2)。
bootstrapOfflineWorkspace :: ClientEnv -> Effect () () ClientState ClientAction
bootstrapOfflineWorkspace env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        unless (st.device.routing.initialRoutePending
                || ws.account.workspaceLoad.bootAuthScrubPending
                || ws.account.workspaceLoad.workspaceBootstrapped) $ do
            let mShortcut :: Maybe PwaShortcutAction
                mShortcut = st.device.routing.pendingShortcutAction

                mTargetDoc :: Maybe (DocumentId, Bool)
                mTargetDoc = case mShortcut of
                    Just _  -> Nothing
                    Nothing -> resolveBootDocumentTarget st
            modifyWorkspaceWithDeviceM $ \ d w ->
                ( d
                    { pwaRestoreDocId = Nothing
                    , routing         = d.routing
                        { pendingShortcutAction        = Nothing
                        , suppressInitialDraftAutoOpen =
                            isJust mShortcut || d.routing.suppressInitialDraftAutoOpen
                        }
                    , bootSessionUi   = case mShortcut of
                        Just ShortcutCreateNew -> Nothing
                        _                      -> d.bootSessionUi
                    }
                , w { account = w.account { workspaceLoad = w.account.workspaceLoad { workspaceBootstrapped = True } } }
                )
            case mShortcut of
                Just ShortcutOpenList -> do
                    io_ (env.offlineStore.clearPwaLastOpenedDoc (toText st.device.routing.appBasePath) (Just (authModeUserId mode)) Nothing)
                    modifyWorkspaceM (\ w -> w { editor = w.editor { mobilePane = PaneList } })
                    loadOfflineWorkspace env
                Just ShortcutCreateNew -> do
                    loadOfflineWorkspace env
                    executeNavigation env NavCreateDocument
                Nothing -> case mTargetDoc of
                    Just (targetId, fromPwaHomeRestore) -> loadDocumentFirstWorkspaceWithOrigin env fromPwaHomeRestore targetId
                    Nothing                             -> loadOfflineWorkspace env

resolveBootDocumentTarget :: ClientState -> Maybe (DocumentId, Bool)
resolveBootDocumentTarget st = case st.device.routing.pendingDeepLinkDocId of
    Just explicitDocId -> Just (explicitDocId, False)
    Nothing
        | st.device.pwaStandaloneMode && not st.device.routing.suppressInitialDraftAutoOpen ->
            case st.device.pwaRestoreDocId of
                Just docId -> Just (docId, True)
                Nothing    -> Nothing
        | otherwise -> Nothing

-- | 個別文書 URL (@/documents/<docId>@) 向けの文書ファースト起動パス (M73 Phase 1)。
-- 一覧系 API (@documents@ / @tags@ / @folders@ / @templates@ / @preferences@ / @cursors@ / @storage-usage@) および
-- IndexedDB 全件走査を一切発行せず、対象文書 1 件の単一キーポイント読込と (オンライン時) @GET /api/documents/<docId>@ のみを最優先並列発火する。
loadDocumentFirstWorkspace :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
loadDocumentFirstWorkspace env = loadDocumentFirstWorkspaceWithOrigin env False

loadDocumentFirstWorkspaceWithOrigin :: ClientEnv -> Bool -> DocumentId -> Effect () () ClientState ClientAction
loadDocumentFirstWorkspaceWithOrigin env fromPwaHomeRestore docId = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) -> do
        let uid :: UserId
            uid = authModeUserId mode

            authSeq :: SessionSeq
            authSeq = st.device.authSessionSeq

            mutSeq :: ReqSeq UserPrefsMutationTag
            mutSeq = ws.account.prefsSync.userPrefsMutationSeq

            shouldFetchRemote :: Bool
            shouldFetchRemote =
                isJust (authModeSession mode)
                    && st.device.networkStatus == NetworkOnline
                    && not (isLocalDocumentId docId)

            initialHistoryMode :: HistoryMode
            initialHistoryMode
                | fromPwaHomeRestore && st.device.pwaStandaloneMode =
                    HistoryReplaceWithPwaBackBase (formatAppRoute env.router.appBasePath RouteHome)
                | otherwise =
                    HistoryReplace
        modifyWorkspaceWithDeviceM $ \ d w ->
            ( d
                { routing = d.routing
                    { pendingDeepLinkDocId = Nothing
                    , openingHistoryMode   = Just initialHistoryMode
                    , openingFromDeepLink  = True
                    }
                , lastError = Nothing
                }
            , w
                { editor  = w.editor
                    { openingDocumentId  = Just docId
                    , autoOpeningDraftId = Nothing
                    , mobilePane         = PaneEditor
                    }
                , account = w.account
                    { prefsSync     = if w.account.prefsSync.prefsLocalLoaded
                        then w.account.prefsSync
                        else w.account.prefsSync { prefsLocalLoading = True }
                    , workspaceLoad = w.account.workspaceLoad
                    { workspaceBootstrapped = True
                    , isDocumentFirstBoot   = True
                    , pendingDocBootstrapId = Just docId
                    , deferredDocLoadResp   = Nothing
                    }
                    }
                }
            )
        io (LifecycleAct . DocumentLocalBootstrapLoaded authSeq mutSeq docId <$> loadDocLocalBootstrapWithFallback env uid docId)
        when shouldFetchRemote $
            withAuthedApi env (\ api -> DocumentsAct . DocumentLoaded authSeq docId <$> getDocument api docId)

-- | 'DocumentLocalBootstrapLoaded' アクションを処理する: 文書ファースト起動時の対象文書 1 件ポイント IDB 読込結果。
-- 対象文書のキャッシュ・ドラフト・未同期保存・競合・カーソル・表示モード・ユーザー設定を状態へ統合し、
-- 先着してバッファ済みだった @DocumentLoaded@ 応答があれば正規オープンパスへ合流させる。
-- バッファ応答が未着でローカル優先条件 (オフライン・ローカル仮 ID・未同期保存あり) を満たす場合は即座に開く。
handleDocumentLocalBootstrapLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq UserPrefsMutationTag
    -> DocumentId
    -> Either Text DocumentLocalBootstrap
    -> Effect () () ClientState ClientAction
handleDocumentLocalBootstrapLoaded env seqNo expectedMutSeq docId eBoot = do
    stBefore <- get
    case workspaceWithMode stBefore of
        Just (mode, wsBefore) | seqNo == stBefore.device.authSessionSeq -> do
            let uid :: UserId
                uid = authModeUserId mode

                mDeferred :: Maybe (SessionSeq, DocumentId, Either ApiClientError Document)
                mDeferred = case wsBefore.account.workspaceLoad.deferredDocLoadResp of
                    Just item@(bSeq, bDocId, _) | bSeq == seqNo && bDocId == docId -> Just item
                    _                                                              -> Nothing
            modifyWorkspaceM $ \ w -> w
                { account = w.account
                    { workspaceLoad = w.account.workspaceLoad
                    { pendingDocBootstrapId =
                        if w.account.workspaceLoad.pendingDocBootstrapId == Just docId
                            then Nothing
                            else w.account.workspaceLoad.pendingDocBootstrapId
                    , deferredDocLoadResp   = Nothing
                    }
                    }
                }
            case eBoot of
                Left dbErr -> do
                    io (pure (PrefsSyncAct (UserExtensionPrefsLoaded seqNo expectedMutSeq uid (Left dbErr))))
                    io (pure (PrefsSyncAct (RecentDocIdsLoaded seqNo uid (Left dbErr))))
                    stMid <- get
                    for_ (workspaceWithMode stMid) $ \ (modeMid, wsMid) -> do
                        let isLocalOnly :: Bool
                            isLocalOnly =
                                stMid.device.networkStatus == NetworkOffline
                                    || isLocalDocumentId docId
                                    || isNothing (authModeSession modeMid)
                        case mDeferred of
                            Just (bSeq, bDocId, bResp) | wsMid.editor.openingDocumentId == Just docId ->
                                io (pure (DocumentsAct (DocumentLoaded bSeq bDocId bResp)))
                            _ | isLocalOnly && wsMid.editor.openingDocumentId == Just docId && isNothing wsMid.editor.activeEditor -> do
                                modifyWorkspaceWithDeviceM $ \ d w ->
                                    ( d
                                        { routing = d.routing
                                            { openingHistoryMode  = Nothing
                                            , openingFromDeepLink = False
                                            }
                                        , lastError = Just (env.messages.errOfflinePersistPrefix <> " (" <> dbErr <> ")")
                                        }
                                    , w
                                        { editor = w.editor
                                            { openingDocumentId  = Nothing
                                            , autoOpeningDraftId = Nothing
                                            , mobilePane         = PaneList
                                            }
                                        }
                                    )
                                reconcileFailedDeepLinkRoute env
                            _ -> pure ()
                Right boot -> do
                    let mCached :: Maybe CachedDocument
                        mCached = case boot.cachedDocument of
                            Just c | c.ownerId == uid && c.document.id == docId -> Just c
                            _                                                   -> Nothing

                        mDraft :: Maybe StoredDraft
                        mDraft = case boot.storedDraft of
                            Just sd | sd.ownerId == Just uid && sd.docId == docId -> Just sd
                            _                                                     -> Nothing

                        mPending :: Maybe PendingSyncSave
                        mPending = case boot.pendingSave of
                            Just ps | ps.ownerId == uid && ps.docId == docId -> Just ps
                            _                                                -> Nothing

                        mConflict :: Maybe SyncConflict
                        mConflict = case boot.syncConflict of
                            Just sc | sc.ownerId == uid && sc.docId == docId -> Just sc
                            _                                                -> Nothing

                        mCursor :: Maybe DocumentCursorPosition
                        mCursor = case boot.cursorPosition of
                            Just cp | cp.ownerId == uid && cp.docId == docId -> Just cp
                            _                                                -> Nothing

                        mViewMode :: Maybe DocumentViewMode
                        mViewMode = case boot.docViewMode of
                            Just vm | vm.ownerId == uid && vm.docId == docId -> Just vm
                            _                                                -> Nothing
                    modify $ \ s ->
                        let withCached :: ClientState
                            withCached = case mCached of
                                Just c -> modifyWorkspace
                                    (\ w -> w { cache = w.cache { cachedDocSummaries = Map.insert c.document.id (toCachedDocumentSummary c) w.cache.cachedDocSummaries } })
                                    (insertCachedDocWithLru c s)
                                Nothing -> s
                        in  modifyWorkspace
                                (\ w ->
                                    let nextDrafts :: Map DocumentId StoredDraft
                                        nextDrafts = case mDraft of
                                            Just sd -> Map.insertWith (\ _ existing -> existing) sd.docId sd w.drafts.storedDrafts
                                            Nothing -> w.drafts.storedDrafts

                                        nextPending :: Map DocumentId PendingSyncSave
                                        nextPending = case mPending of
                                            Just ps -> mergeLoadedPendingSaves w.sync.pendingSaves (Map.singleton ps.docId ps)
                                            Nothing -> w.sync.pendingSaves

                                        nextConflicts :: Map DocumentId SyncConflict
                                        nextConflicts = case mConflict of
                                            Just sc -> Map.insertWith (\ _ existing -> existing) sc.docId sc w.sync.syncConflicts
                                            Nothing -> w.sync.syncConflicts

                                        nextCursors :: Map DocumentId DocumentCursorPosition
                                        nextCursors = case mCursor of
                                            Just cp -> mergeLoadedCursorPositions w.cursorState.dirtyCursorDocIds w.cursorState.cursorPositions (Map.singleton cp.docId cp)
                                            Nothing -> w.cursorState.cursorPositions

                                        nextViewModes :: Map DocumentId EditorViewMode
                                        nextViewModes = case mViewMode of
                                            Just vm -> mergeLoadedDocViewModes w.cache.docViewModes (Map.singleton vm.docId vm.viewMode)
                                            Nothing -> w.cache.docViewModes
                                    in  w
                                        { drafts  = w.drafts { storedDrafts = nextDrafts }
                                        , cache   = w.cache { docViewModes = nextViewModes }
                                        , sync    = w.sync
                                            { pendingSaves  = nextPending
                                            , syncConflicts = nextConflicts
                                            }
                                        , cursorState = w.cursorState { cursorPositions = nextCursors }
                                        }
                                )
                                withCached
                    io (pure (PrefsSyncAct (UserExtensionPrefsLoaded seqNo expectedMutSeq uid (Right boot.userExtPrefs))))
                    unless boot.deferredMeta $ do
                        io (pure (PrefsSyncAct (CachedTemplatesLoaded seqNo uid (Right boot.cachedTemplates))))
                        io (pure (PrefsSyncAct (RecentDocIdsLoaded seqNo uid (Right boot.recentDocIds))))
                    stMid <- get
                    for_ (workspaceWithMode stMid) $ \ (modeMid, wsMid) -> do
                        let mEffectivePending :: Maybe PendingSyncSave
                            mEffectivePending = Map.lookup docId wsMid.sync.pendingSaves

                            preferLocal :: Bool
                            preferLocal =
                                stMid.device.networkStatus == NetworkOffline
                                    || isLocalDocumentId docId
                                    || isNothing (authModeSession modeMid)
                                    || isJust mEffectivePending
                        when (wsMid.editor.openingDocumentId == Just docId) $
                            case mDeferred of
                                Just (bSeq, bDocId, bResp) ->
                                    io (pure (DocumentsAct (DocumentLoaded bSeq bDocId bResp)))
                                Nothing | preferLocal ->
                                    case (mCached, mEffectivePending) of
                                        (Just cached, _) -> do
                                            let effectiveDoc :: Document
                                                effectiveDoc = maybe cached.document (`applyPendingSaveToDocument` cached.document) mEffectivePending

                                                shouldCleanRedundant :: Bool
                                                shouldCleanRedundant =
                                                    reconcileDocumentWithDraft effectiveDoc (Map.lookup docId wsMid.drafts.storedDrafts) == RedundantLocalDraft

                                                mHistoryMode :: Maybe HistoryMode
                                                mHistoryMode = stMid.device.routing.openingHistoryMode
                                            modify $ \ s ->
                                                let opened :: ClientState
                                                    opened = applyDocumentLoaded env.messages docId (Right effectiveDoc) (touchCachedDoc docId s)
                                                in  setAutoDismissNoticeIfEmpty env.messages.noticeOpenedFromCache opened
                                            when shouldCleanRedundant $
                                                io_ (env.draftStorage.deleteStoredDraft uid docId)
                                            for_ mHistoryMode (\ hMode -> syncBrowserUrl env hMode (RouteDocument effectiveDoc.id))
                                            syncEditorForOpen env False
                                            schedulePostOpenIdleHydration env
                                        (Nothing, Just ps) -> do
                                            let fallbackDoc :: Document
                                                fallbackDoc = documentFromPendingSave ps

                                                shouldCleanRedundant :: Bool
                                                shouldCleanRedundant =
                                                    reconcileDocumentWithDraft fallbackDoc (Map.lookup docId wsMid.drafts.storedDrafts) == RedundantLocalDraft

                                                mHistoryMode :: Maybe HistoryMode
                                                mHistoryMode = stMid.device.routing.openingHistoryMode
                                            modify $ \ s ->
                                                let opened :: ClientState
                                                    opened = applyDocumentLoaded env.messages docId (Right fallbackDoc) s
                                                in  setAutoDismissNoticeIfEmpty env.messages.noticeOpenedFromCache opened
                                            when shouldCleanRedundant $
                                                io_ (env.draftStorage.deleteStoredDraft uid docId)
                                            for_ mHistoryMode (\ hMode -> syncBrowserUrl env hMode (RouteDocument fallbackDoc.id))
                                            syncEditorForOpen env False
                                            schedulePostOpenIdleHydration env
                                        (Nothing, Nothing) -> do
                                            io_ (env.offlineStore.clearPwaLastOpenedDoc (toText stMid.device.routing.appBasePath) (Just uid) (Just docId))
                                            modifyWorkspaceWithDeviceM $ \ d w ->
                                                ( d
                                                    { routing = d.routing
                                                        { openingHistoryMode  = Nothing
                                                        , openingFromDeepLink = False
                                                        }
                                                    , lastError = Just env.messages.errDeepLinkOfflineUnavailable
                                                    }
                                                , w
                                                    { organize = w.organize { savedSearch = w.organize.savedSearch { pendingSearchJump = Nothing } }
                                                    , editor   = w.editor
                                                        { openingDocumentId  = Nothing
                                                        , autoOpeningDraftId = Nothing
                                                        , mobilePane         = PaneList
                                                        }
                                                    }
                                                )
                                            reconcileFailedDeepLinkRoute env
                                Nothing -> pure ()
        _ -> pure ()

-- | 'PostOpenIdleHydrationFired' アクションを処理する: 文書ダイレクト起動完了後のアイドル補完。
-- 初期クリティカルパス完了後にサーバ設定・カーソル同期を開始し、他文書の保護対象ローカルデータが存在する場合のみ
-- 全件オフラインストア読込と自動同期を起動する (モバイル／折りたたみ時の不要な一覧 API 発行は行わない)。
handlePostOpenIdleHydrationFired :: ClientEnv -> SessionSeq -> Effect () () ClientState ClientAction
handlePostOpenIdleHydrationFired env seqNo = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when (seqNo == st.device.authSessionSeq && not ws.ui.isLoggingOut) $ do
            let uid :: UserId
                uid = authModeUserId mode
            when (isJust (authModeSession mode) && st.device.networkStatus == NetworkOnline && not ws.account.workspaceLoad.serverPrefsSyncRequested) $ do
                let shouldPullPrefs :: Bool
                    shouldPullPrefs = not ws.account.prefsSync.prefsPushInFlight && not ws.account.prefsSync.prefsServerLoaded
                modifyWorkspaceM $ \ w -> w
                    { account = w.account
                        { workspaceLoad = w.account.workspaceLoad { serverPrefsSyncRequested = True }
                        , prefsSync     = if shouldPullPrefs
                            then w.account.prefsSync { prefsSyncStatus = PrefsSyncSyncing }
                            else w.account.prefsSync
                        }
                    }
                when shouldPullPrefs $
                    withAuthedApi env $ \ api -> do
                        now <- env.getCurrentUtcTime
                        let sections = Set.fromList [BootstrapPreferences, BootstrapCursors]
                        LifecycleAct . WorkspaceBootstrapLoaded seqNo ws.list.listRequestSeq ws.tools.templateModal.requestSeq uid ws.list.filterState.status sections now
                            <$> fetchWorkspaceBootstrap api sections Nothing Nothing
                unless shouldPullPrefs $
                    withAuthedApi env (fmap (PrefsSyncAct . ServerCursorPositionsLoaded seqNo uid) . fetchUserCursorPositions)
            when (ws.ui.inspectorTab == Just InspectorOrganize) $ do
                ensureTagsAndFoldersLoaded env
                for_ (selectedDocumentMaybe st) $ \ doc ->
                    when (ws.drafts.backlinksState.backlinksDocId /= Just doc.id
                            || (maybe False (.fromCache) (asyncReadyMaybe ws.drafts.backlinksState.backlinksData)
                                    && st.device.networkStatus == NetworkOnline
                                    && isJust (authModeSession mode)
                                    && not (isLocalDocumentId doc.id))) $
                        requestDocumentBacklinks env doc
            when (not ws.tools.templateModal.serverLoaded && null ws.tools.templates) $
                io (PrefsSyncAct . CachedTemplatesLoaded seqNo uid <$> env.offlineStore.loadCachedTemplates uid)
            unless ws.tools.quickPalette.localRecentLoaded $
                io (PrefsSyncAct . RecentDocIdsLoaded seqNo uid <$> env.offlineStore.loadRecentDocIds uid)
            requestPersistentStorageIfEligible env
            when (not ws.account.workspaceLoad.fullOfflineStoreLoaded && not ws.account.workspaceLoad.fullOfflineStoreLoading) $
                io (LifecycleAct . BackgroundProtectedDataChecked seqNo <$> checkProtectedLocalDataWithFallback env uid)

-- | 'BackgroundProtectedDataChecked' アクションを処理する: アイドル時の軽量保護データ件数確認結果。
-- 他文書に未保存ドラフト・未同期保存キュー・競合が 1 件以上存在する場合、または IDB 確認失敗時 (フェイルセーフ) は
-- 全件オフラインストアを読み込み、自動同期とドラフトセンターバッジ整合を担保する。
handleBackgroundProtectedDataChecked ::
       ClientEnv
    -> SessionSeq
    -> Either Text LocalProtectedDataSummary
    -> Effect () () ClientState ClientAction
handleBackgroundProtectedDataChecked env seqNo eSummary = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (seqNo == st.device.authSessionSeq && not ws.ui.isLoggingOut) $
            case eSummary of
                Right summary | hasAnyProtectedLocalCount summary ->
                    ensureFullOfflineStoreLoaded env
                Left _ ->
                    ensureFullOfflineStoreLoaded env
                _ -> pure ()

-- | @sessionStorage@ スナップショットから当該ユーザーの起動時一覧フィルタ・開閉オーバーライド・スクロール復元値を解決する (M85 P-STATE-04)。
resolveBootListUiForUser ::
       UserId
    -> ClientState
    -> Maybe (FilterState, Maybe Bool, Maybe (Int, Int), Bool)
resolveBootListUiForUser uid st = do
    snap <- st.device.bootSessionUi
    if snap.ownerId == uid
        then fmap sessionListUiToFilterContext snap.listState
        else Nothing

-- | オフライン起動時にキャッシュ済みサマリ・ドラフト・未同期キュー・カーソル位置・設定を IndexedDB から読み込む。
loadOfflineWorkspace :: ClientEnv -> Effect () () ClientState ClientAction
loadOfflineWorkspace env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) -> do
        let uid :: UserId
            uid = authModeUserId mode

            authSeq :: SessionSeq
            authSeq = st.device.authSessionSeq

            (effFilter, mExpOverride, mPendingScroll, hasNonDefaultCtx) =
                fromMaybe
                    (ws.list.filterState, ws.organize.listFiltersExpandedOverride, Nothing, False)
                    (resolveBootListUiForUser uid st)
        modifyWorkspaceWithDeviceM $ \ d w ->
            ( d
                { routing = d.routing
                    { suppressInitialDraftAutoOpen =
                        d.routing.suppressInitialDraftAutoOpen
                            || (d.wasPageDiscarded && hasNonDefaultCtx)
                    }
                }
            , w
                { list     = w.list { filterState = effFilter }
                , organize = w.organize { listFiltersExpandedOverride = mExpOverride }
                , drafts   = w.drafts { draftsLoading = True }
                , cache    = w.cache
                    { offlineStoreLoading = True
                    , docViewModesLoading = True
                    }
                , cursorState = w.cursorState { cursorPositionsLoading = True }
                , account  = w.account
                    { prefsSync     = w.account.prefsSync { prefsLocalLoading = True }
                    , workspaceLoad = w.account.workspaceLoad
                        { workspaceBootstrapped    = True
                        , listDataRequested        = True
                        , tagsFoldersRequested     = True
                        , fullOfflineStoreLoading  = True
                        , pendingListScrollRestore = mPendingScroll
                        }
                    }
                }
            )
        io $ do
            eSummaries <- env.offlineStore.listCachedDocumentSummaries uid
            ePending   <- env.offlineStore.listPendingSaves uid
            OfflineSyncAct . OfflineSummariesLoaded authSeq eSummaries ePending <$> env.offlineStore.listSyncConflicts uid
        io (OfflineSyncAct . DraftsLoaded authSeq <$> env.draftStorage.listStoredDrafts uid)
        io (OfflineSyncAct . CursorPositionsLoaded authSeq uid <$> env.offlineStore.listCursorPositions uid)
        io (OfflineSyncAct . DocViewModesLoaded authSeq uid <$> env.offlineStore.listDocViewModes uid)
        io (PrefsSyncAct . UserExtensionPrefsLoaded authSeq ws.account.prefsSync.userPrefsMutationSeq uid <$> env.offlineStore.loadUserExtensionPrefs uid)
        io (PrefsSyncAct . CachedTemplatesLoaded authSeq uid <$> env.offlineStore.loadCachedTemplates uid)
        io (PrefsSyncAct . RecentDocIdsLoaded authSeq uid <$> env.offlineStore.loadRecentDocIds uid)

probeRemainingStoredDrafts :: ClientEnv -> SessionSeq -> Maybe DocumentId -> Effect () () ClientState ClientAction
probeRemainingStoredDrafts env seqNo mExcludeId = do
    stNow <- get
    for_ (workspaceWithMode stNow) $ \ (mode, ws) ->
        when (isJust (authModeSession mode) && stNow.device.networkStatus == NetworkOnline) $
            let otherDraftIds :: [DocumentId]
                otherDraftIds =
                    [ sd.docId
                    | sd <- Map.elems ws.drafts.storedDrafts
                    , Just sd.docId /= mExcludeId
                    , selectedDocId stNow /= Just sd.docId
                    , ws.editor.openingDocumentId /= Just sd.docId
                    , not (isLocalDocumentId sd.docId)
                    , not (Map.member sd.docId ws.sync.pendingSaves)
                    , not (Map.member sd.docId ws.drafts.orphanedDrafts)
                    ]
            in  for_ otherDraftIds $ \ otherId ->
                    withAuthedApi env (\ api -> OfflineSyncAct . StoredDraftProbed seqNo otherId <$> getDocument api otherId)

-- | 存在しない文書 ID 等へのディープリンク取得失敗時に、一覧ルートへフォールバックして URL とエディタを整合させる。
reconcileFailedDeepLinkRoute :: ClientEnv -> Effect () () ClientState ClientAction
reconcileFailedDeepLinkRoute env = do
    stNow <- get
    modifyWorkspaceM $ \ w -> w
        { account = w.account
            { workspaceLoad = w.account.workspaceLoad
            { pendingDocBootstrapId = Nothing
            , deferredDocLoadResp   = Nothing
            }
            }
        }
    if isCurrentDocumentDirty stNow
        then syncBrowserUrl env HistoryReplace (currentAppRoute stNow)
        else do
            when (isJust (workspaceMaybe stNow >>= (.editor.activeEditor))) $ do
                flushSelectedCursorPosition env
                modify $ \ s ->
                    modifyWorkspaceWithDevice
                        (\ d w ->
                            ( d
                                { routing = d.routing
                                    { openingHistoryMode  = Nothing
                                    , openingFromDeepLink = False
                                    }
                                }
                            , w
                                { organize = w.organize { savedSearch = w.organize.savedSearch { pendingSearchJump = Nothing } }
                                , editor   = w.editor
                                    { openingDocumentId  = Nothing
                                    , autoOpeningDraftId = Nothing
                                    , mobilePane         = PaneList
                                    }
                                , ui       = w.ui { zenModeActive = False }
                                }
                            )
                        )
                        (clearSelectedDocumentState s)
                resetEditorForDocumentLeave env
            syncBrowserUrl env HistoryReplace RouteHome
            ensureSidebarWorkspaceLoaded env
            schedulePostOpenIdleHydration env

-- | 指定文書をオンライン取得またはオフラインキャッシュ読込で開き、カーソル保存・URL 同期・CodeMirror 同期を行う。
openDocumentWithMode :: ClientEnv -> Maybe HistoryMode -> Bool -> DocumentId -> Effect () () ClientState ClientAction
openDocumentWithMode env mHistoryMode isDeepLink docId = do
    modifyWorkspaceM $ \ w -> w
        { account = w.account
            { workspaceLoad = w.account.workspaceLoad
            { pendingDocBootstrapId = Nothing
            , deferredDocLoadResp   = Nothing
            }
            }
        }
    st <- get
    when (selectedDocId st /= Just docId) (flushSelectedCursorPosition env)
    for_ (workspaceMaybe st) $ \ ws -> do
        when (ws.account.workspaceLoad.isDocumentFirstBoot
                && not ws.account.workspaceLoad.fullOfflineStoreLoaded
                && not ws.account.workspaceLoad.fullOfflineStoreLoading) $
            ensureFullOfflineStoreLoaded env
        stNow <- get
        for_ (workspaceWithMode stNow) $ \ (modeNow, wsNow) -> do
            let uid :: UserId
                uid = authModeUserId modeNow

                mPending :: Maybe PendingSyncSave
                mPending = Map.lookup docId wsNow.sync.pendingSaves

                preferLocal :: Bool
                preferLocal =
                    stNow.device.networkStatus == NetworkOffline
                        || isLocalDocumentId docId
                        || isNothing (authModeSession modeNow)
                        || isJust mPending
            case lruLookup docId wsNow.cache.cachedDocLru of
                Just cached | preferLocal && cached.ownerId == uid -> do
                    let effectiveDoc :: Document
                        effectiveDoc = maybe cached.document (`applyPendingSaveToDocument` cached.document) mPending
                    modify $ \ s ->
                        let touched :: ClientState
                            touched = touchCachedDoc docId s

                            prepared :: ClientState
                            prepared = modifyWorkspaceWithDevice
                                (\ d w ->
                                    ( d
                                        { routing = d.routing
                                            { openingHistoryMode  = mHistoryMode
                                            , openingFromDeepLink = isDeepLink
                                            }
                                        }
                                    , w
                                        { editor = w.editor
                                            { openingDocumentId  = Just docId
                                            , autoOpeningDraftId = Nothing
                                            }
                                        }
                                    )
                                )
                                touched

                            opened :: ClientState
                            opened = applyDocumentLoaded env.messages docId (Right effectiveDoc) prepared
                        in  setAutoDismissNoticeIfEmpty env.messages.noticeOpenedFromCache opened
                    for_ mHistoryMode (\ hMode -> syncBrowserUrl env hMode (RouteDocument effectiveDoc.id))
                    syncEditorForOpen env False
                _ | preferLocal -> do
                    modifyWorkspaceWithDeviceM $ \ d w ->
                        ( d
                            { routing = d.routing
                                { openingHistoryMode  = mHistoryMode
                                , openingFromDeepLink = isDeepLink
                                }
                            , lastError = Nothing
                            }
                        , w
                            { editor = w.editor
                                { openingDocumentId  = Just docId
                                , autoOpeningDraftId = Nothing
                                , mobilePane         = PaneEditor
                                }
                            }
                        )
                    io (OfflineSyncAct . CachedDocumentLoaded stNow.device.authSessionSeq docId False Nothing <$> env.offlineStore.getCachedDocument uid docId)
                _ -> when (isJust (authModeSession modeNow)) $ do
                    modifyWorkspaceWithDeviceM $ \ d w ->
                        ( d
                            { routing = d.routing
                                { openingHistoryMode  = mHistoryMode
                                , openingFromDeepLink = isDeepLink
                                }
                            , lastError = Nothing
                            }
                        , w
                            { editor = w.editor
                                { openingDocumentId  = Just docId
                                , autoOpeningDraftId = Nothing
                                , mobilePane         = PaneEditor
                                }
                            }
                        )
                    withAuthedApi env (\ api -> DocumentsAct . DocumentLoaded st.device.authSessionSeq docId <$> getDocument api docId)

-- | 起動直後の初期ディープリンク文書または直近ドラフト文書の自動オープン条件を判定して実行する。
maybeOpenInitialDocument :: ClientEnv -> SessionSeq -> Effect () () ClientState ClientAction
maybeOpenInitialDocument env seqNo = do
    stMid <- get
    for_ (workspaceMaybe stMid) $ \ wsMid ->
        unless stMid.device.routing.initialRoutePending $ do
            if stMid.device.routing.suppressInitialDraftAutoOpen
                then do
                    modifyDeviceM (\ d -> d { routing = d.routing { suppressInitialDraftAutoOpen = False } })
                    probeRemainingStoredDrafts env seqNo Nothing
                else case stMid.device.routing.pendingDeepLinkDocId of
                    Just deepId
                        | isNothing wsMid.editor.activeEditor
                            && isNothing wsMid.editor.openingDocumentId
                            && not wsMid.list.isCreatingDocument
                            && not wsMid.list.isImportingDocument -> do
                            modifyDeviceM (\ d -> d { routing = d.routing { pendingDeepLinkDocId = Nothing } })
                            openDocumentWithMode env (Just HistoryReplace) True deepId
                            probeRemainingStoredDrafts env seqNo (Just deepId)
                        | otherwise ->
                            modifyDeviceM (\ d -> d { routing = d.routing { pendingDeepLinkDocId = Nothing } })
                    Nothing ->
                        maybeAutoOpenLatestDraft env seqNo
            stEnd <- get
            when (withWorkspaceOr False (\ w -> isNothing w.editor.activeEditor && isNothing w.editor.openingDocumentId) stEnd) $
                modifyWorkspaceM $ \ w -> w
                    { account = w.account
                        { workspaceLoad = w.account.workspaceLoad
                            { initialDocUiRestorePending = False
                            }
                        }
                    }

maybeAutoOpenLatestDraft :: ClientEnv -> SessionSeq -> Effect () () ClientState ClientAction
maybeAutoOpenLatestDraft env seqNo = do
    stMid <- get
    for_ (workspaceWithMode stMid) $ \ (modeMid, wsMid) -> do
        let uid :: UserId
            uid = authModeUserId modeMid

            mLatest :: Maybe StoredDraft
            mLatest = latestStoredDraft (Map.elems wsMid.drafts.storedDrafts)

            canAutoOpen :: Bool
            canAutoOpen =
                isNothing wsMid.editor.activeEditor
                    && isNothing wsMid.editor.openingDocumentId
                    && isNothing stMid.device.routing.pendingDeepLinkDocId
                    && not wsMid.list.isCreatingDocument
                    && not wsMid.list.isImportingDocument
        when canAutoOpen $
            for_ mLatest $ \ latest -> do
                let useLocal :: Bool
                    useLocal =
                        stMid.device.networkStatus == NetworkOffline
                            || isLocalDocumentId latest.docId
                            || isNothing (authModeSession modeMid)
                            || Map.member latest.docId wsMid.sync.pendingSaves
                if useLocal
                    then case lruLookup latest.docId wsMid.cache.cachedDocLru of
                        Just cached | cached.ownerId == uid -> do
                            let effectiveDoc :: Document
                                effectiveDoc = maybe cached.document (`applyPendingSaveToDocument` cached.document) (Map.lookup latest.docId wsMid.sync.pendingSaves)
                            modify $ \ s ->
                                applyDocumentLoaded env.messages latest.docId (Right effectiveDoc)
                                    $ modifyWorkspaceWithDevice
                                        (\ d w ->
                                            ( d
                                                { routing = d.routing
                                                    { openingHistoryMode  = Just HistoryReplace
                                                    , openingFromDeepLink = False
                                                    }
                                                }
                                            , w
                                                { editor = w.editor
                                                    { openingDocumentId  = Just latest.docId
                                                    , autoOpeningDraftId = Just latest.docId
                                                    }
                                                }
                                            )
                                        )
                                        s
                            syncBrowserUrl env HistoryReplace (RouteDocument effectiveDoc.id)
                            syncEditorForOpen env False
                        _
                            | Map.member latest.docId wsMid.cache.cachedDocSummaries || Map.member latest.docId wsMid.sync.pendingSaves -> do
                                modifyWorkspaceWithDeviceM $ \ d w ->
                                    ( d
                                        { routing = d.routing
                                            { openingHistoryMode  = Just HistoryReplace
                                            , openingFromDeepLink = False
                                            }
                                        }
                                    , w
                                        { editor = w.editor
                                            { openingDocumentId  = Just latest.docId
                                            , autoOpeningDraftId = Just latest.docId
                                            }
                                        }
                                    )
                                io (OfflineSyncAct . CachedDocumentLoaded seqNo latest.docId True Nothing <$> env.offlineStore.getCachedDocument uid latest.docId)
                            | otherwise -> pure ()
                    else do
                        modifyWorkspaceWithDeviceM $ \ d w ->
                            ( d
                                { routing = d.routing
                                    { openingHistoryMode  = Just HistoryReplace
                                    , openingFromDeepLink = False
                                    }
                                }
                            , w
                                { editor = w.editor
                                    { openingDocumentId  = Just latest.docId
                                    , autoOpeningDraftId = Just latest.docId
                                    , mobilePane         = PaneEditor
                                    }
                                }
                            )
                        withAuthedApi env (\ api -> DocumentsAct . DocumentLoaded seqNo latest.docId <$> getDocument api latest.docId)
        -- 最新 1 件以外にも未保存ドラフトが残っている場合 (既に別文書を開いている場合も含む)、
        -- オンラインであればバックグラウンドで存在確認を行い、404 だった複数件の孤立ドラフトも救出バナーへ提示する。
        probeRemainingStoredDrafts env seqNo (if canAutoOpen then fmap (.docId) mLatest else Nothing)

-- | オフラインストア読込完了後に初期文書オープンとオンライン未同期キュー消化を開始する。
postOfflineStoreLoaded :: ClientEnv -> SessionSeq -> Effect () () ClientState ClientAction
postOfflineStoreLoaded env seqNo = do
    modifyWorkspaceM (\ w -> w { cache = w.cache { offlineStoreLoading = False } })
    stAfter <- get
    for_ (workspaceWithMode stAfter) $ \ (modeAfter, wsAfter) -> do
        when wsAfter.cache.isServingOfflineCache $ do
            let uid :: UserId
                uid = authModeUserId modeAfter

                cachedSummaries :: [DocumentSummary]
                cachedSummaries = filterOfflineSummariesForState uid stAfter

                cachedMatches :: Map DocumentId SearchMatchInfo
                cachedMatches = computeOfflineSearchMatchesForState uid stAfter

                searchQuery :: Text
                searchQuery = Txt.strip wsAfter.list.filterState.searchInput

                mImmediateScroll :: Maybe (Int, Int)
                mImmediateScroll
                    | Txt.null searchQuery = wsAfter.account.workspaceLoad.pendingListScrollRestore
                    | otherwise            = Nothing
            modifyWorkspaceWithDeviceM $ \ d w ->
                let keepError :: Bool
                    keepError = case d.connectionStatus of
                        ConnError{} -> True
                        _           -> isStickyRouteError env.messages d.lastError
                in  ( d { lastError = if null cachedSummaries || keepError then d.lastError else Nothing }
                    , w
                        { list     = w.list
                            { documentSummaries = cachedSummaries
                            , totalDocuments    = length cachedSummaries
                            }
                        , organize = w.organize
                            { savedSearch = w.organize.savedSearch { listSearchMatches = cachedMatches }
                            }
                        , account  = w.account
                            { workspaceLoad = w.account.workspaceLoad
                                { pendingListScrollRestore =
                                    if Txt.null searchQuery
                                        then Nothing
                                        else w.account.workspaceLoad.pendingListScrollRestore
                                }
                            }
                        }
                    )
            for_ mImmediateScroll $ \ (listTop, sideTop) ->
                io_ (env.offlineStore.restoreSessionListScroll listTop sideTop)
            unless (Txt.null searchQuery) $
                io (OfflineSyncAct . OfflineBodySearchFinished seqNo wsAfter.list.listRequestSeq <$> env.offlineStore.searchCachedDocumentsWithMatches uid searchQuery)
        stMid <- get
        for_ (workspaceMaybe stMid) $ \ wsMid ->
            -- 起動ブートストラップ中は DraftsLoaded・CursorPositionsLoaded・DocViewModesLoaded と合流してから
            -- 初期文書オープン（ディープリンク優先）および同期を開始することで、
            -- ドラフト取り残し・カーソル未読込・表示モード未復元レースを構造的に防止する。
            when (not wsMid.drafts.draftsLoading && not wsMid.cursorState.cursorPositionsLoading && not wsMid.cache.docViewModesLoading) $
                finalizeFullOfflineStoreConvergence env seqNo

-- | 全件オフラインストア 4 系統 (OfflineSummaries / Drafts / CursorPositions / DocViewModes) の合流完了処理。
-- どのストアが最後に到着しても決定的に完了フラグ更新・初期文書オープン（または残存ドラフト確認）・
-- 自動同期・保留中 Wiki リンク解決を一貫実行する (M73 Phase 1)。
finalizeFullOfflineStoreConvergence :: ClientEnv -> SessionSeq -> Effect () () ClientState ClientAction
finalizeFullOfflineStoreConvergence env seqNo = do
    modifyWorkspaceM $ \ w -> w
        { account = w.account
            { workspaceLoad = w.account.workspaceLoad
            { fullOfflineStoreLoading = False
            , fullOfflineStoreLoaded  = True
            , listDataLoaded          = w.account.workspaceLoad.listDataLoaded || w.cache.isServingOfflineCache
            }
            }
        }
    stAfter <- get
    for_ (workspaceMaybe stAfter) $ \ wsAfter -> do
        if isNothing wsAfter.editor.activeEditor
            then maybeOpenInitialDocument env seqNo
            else probeRemainingStoredDrafts env seqNo Nothing
        stFinal <- get
        for_ (workspaceMaybe stFinal) $ \ wsFinal ->
            when (stFinal.device.networkStatus == NetworkOnline && not (Map.null wsFinal.sync.pendingSaves)) $
                triggerSyncNext env
        resolvePendingWikiLinkAfterFullOfflineLoad env
        schedulePersistentStorageCheckAfterIdle env

-- | 全件オフラインストア読込完了後に、保留中の @[[文書タイトル]]@ リンク遷移があれば解決して開く (M73 Phase 1)。
-- 未保存変更がある場合は確認ダイアログ ('NavOpenDocument') を経由し、ビジー／モーダル表示中は安全に抑止する。
resolvePendingWikiLinkAfterFullOfflineLoad :: ClientEnv -> Effect () () ClientState ClientAction
resolvePendingWikiLinkAfterFullOfflineLoad env = do
    stFinal <- get
    for_ (workspaceMaybe stFinal) $ \ wsFinal ->
        for_ wsFinal.account.workspaceLoad.pendingWikiLinkTitle $ \ rawTitle -> do
            modifyWorkspaceM (\ w -> w { account = w.account { workspaceLoad = w.account.workspaceLoad { pendingWikiLinkTitle = Nothing } } })
            let isBlocked :: Bool
                isBlocked =
                    hasBlockingModalOpen stFinal
                        || isJust wsFinal.editor.activeSave
                        || isJust wsFinal.editor.mutatingDocumentId
                        || isJust wsFinal.editor.restoringRevisionDoc
                        || wsFinal.list.isCreatingDocument
                        || wsFinal.list.isImportingDocument
                        || isJust wsFinal.organize.duplicatingDocId
                        || wsFinal.organize.bulkOrganize.isMutating
                        || wsFinal.transfer.bulkTrash.isBulkTrashMutating
            unless isBlocked $
                case resolveWikiLinkTitleInState stFinal rawTitle of
                    Just targetId
                        | selectedDocId stFinal == Just targetId -> do
                            modifyWorkspaceWithDeviceM $ \ d w ->
                                ( d
                                    { routing   = d.routing { pendingDeepLinkDocId = Nothing }
                                    , lastError = Nothing
                                    }
                                , w
                                    { editor = w.editor
                                        { openingDocumentId = Nothing
                                        , mobilePane        = PaneEditor
                                        }
                                    }
                                )
                            syncBrowserUrl env HistoryPush (RouteDocument targetId)
                            refreshSelectedDocumentIfClean env
                        | isCurrentDocumentDirty stFinal ->
                            modifyWorkspaceM (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav (NavOpenDocument targetId)) } })
                        | otherwise ->
                            executeNavigation env (NavOpenDocument targetId)
                    Nothing ->
                        modify (setAutoDismissNotice (env.messages.editorToolsUi.backlinksUnresolvedNoticePrefix <> rawTitle))

-- | サーバ未同期のローカル新規文書 (@local-*@) を未同期キュー・キャッシュ・カーソル・目標文字数から完全削除する。
discardLocalUnsyncedDocument :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
discardLocalUnsyncedDocument env docId = do
    stBefore <- get
    for_ (workspaceWithMode stBefore) $ \ (modeBefore, wsBefore) -> do
        let uid :: UserId
            uid = authModeUserId modeBefore

            wasSelected :: Bool
            wasSelected = selectedDocId stBefore == Just docId
        modify $ \ s ->
            setAutoDismissNotice env.messages.noticeLocalDocDiscarded
                $ modifyWorkspaceWithDevice
                    (\ d w ->
                        let remaining :: [DocumentSummary]
                            remaining = filter (\ item -> item.id /= docId) w.list.documentSummaries

                            removedCount :: Int
                            removedCount = length w.list.documentSummaries - length remaining

                            nextCachedSummaries :: Map DocumentId CachedDocumentSummary
                            nextCachedSummaries = Map.delete docId w.cache.cachedDocSummaries

                            nextFoldersAndCounts :: ([FolderPath], FolderListResponse)
                            nextFoldersAndCounts =
                                if w.cache.isServingOfflineCache || d.networkStatus == NetworkOffline || isNothing (authModeSession modeBefore)
                                    then
                                        let res :: FolderListResponse
                                            res = collectFolderListFromSummaries uid w.list.filterState.status nextCachedSummaries
                                        in  (res.folders, res)
                                    else (w.organize.availableFolders, w.organize.folderCountsResponse)

                            nextBulkSelected :: Set.Set DocumentId
                            nextBulkSelected = Set.delete docId w.organize.bulkOrganize.selectedDocIds
                        in  ( d { lastError = Nothing }
                            , w
                                { list     = w.list
                                    { documentSummaries = remaining
                                    , totalDocuments    = max 0 (w.list.totalDocuments - removedCount)
                                    }
                                , organize = w.organize
                                    { availableFolders     = fst nextFoldersAndCounts
                                    , folderCountsResponse = snd nextFoldersAndCounts
                                    , bulkOrganize         = w.organize.bulkOrganize { selectedDocIds = nextBulkSelected }
                                    }
                                , editor   = w.editor
                                    { activeEditor = if wasSelected then Nothing else w.editor.activeEditor
                                    , mobilePane   = if wasSelected then PaneList else w.editor.mobilePane
                                    , writingStats = w.editor.writingStats { writingGoals = Map.delete docId w.editor.writingStats.writingGoals }
                                    }
                                , drafts   = w.drafts
                                    { storedDrafts       = Map.delete docId w.drafts.storedDrafts
                                    , draftSyncState     = if wasSelected then DraftSyncIdle else w.drafts.draftSyncState
                                    , restoredDraftDocId = if w.drafts.restoredDraftDocId == Just docId then Nothing else w.drafts.restoredDraftDocId
                                    , staleDraftPrompt   = case w.drafts.staleDraftPrompt of
                                    Just sd | sd.docId == docId -> Nothing
                                    other                       -> other
                                    }
                                , cache    = w.cache
                                    { cachedDocLru          = lruDelete docId w.cache.cachedDocLru
                                    , cachedDocSummaries    = nextCachedSummaries
                                    , docViewModes          = Map.delete docId w.cache.docViewModes
                                    , viewModeTouchedDocIds = Set.delete docId w.cache.viewModeTouchedDocIds
                                    }
                                , sync     = w.sync
                                    { pendingSaves             = Map.delete docId w.sync.pendingSaves
                                    , syncConflicts            = Map.delete docId w.sync.syncConflicts
                                    , failedOfflineWriteDocIds = Set.delete docId w.sync.failedOfflineWriteDocIds
                                    , pendingSaveRollbacks     = Map.delete docId w.sync.pendingSaveRollbacks
                                    , conflictWriteRollbacks   = Map.delete docId w.sync.conflictWriteRollbacks
                                    }
                                , cursorState  = w.cursorState
                                    { cursorPositions        = Map.delete docId w.cursorState.cursorPositions
                                    , dirtyCursorDocIds      = Set.delete docId w.cursorState.dirtyCursorDocIds
                                    , cursorTouchedInSession = Set.delete docId w.cursorState.cursorTouchedInSession
                                    , cursorNeedsStamp       = Set.delete docId w.cursorState.cursorNeedsStamp
                                    }
                                , ui       = w.ui
                                    { activeConfirm = if Set.null nextBulkSelected && w.ui.activeConfirm == Just DlgBulkPermanentDelete
                                        then Nothing
                                        else w.ui.activeConfirm
                                    , inspectorTab  = if wasSelected then Nothing else w.ui.inspectorTab
                                    }
                                , tools    = w.tools
                                    { revisionHistory = if wasSelected then resetRevisionHistory w.tools.revisionHistory else w.tools.revisionHistory
                                    , quickPalette    = setRecentDocIds (removeMruItem docId w.tools.quickPalette.recentDocIds) w.tools.quickPalette
                                    }
                                }
                            )
                    )
                    s
        when (Map.member docId wsBefore.editor.writingStats.writingGoals) $ do
            modifyWorkspaceM (\ w -> w { account = w.account { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq } } })
            persistCurrentUserPrefs env
        io_ $ do
            env.offlineStore.deleteCachedDocument uid docId
            env.offlineStore.deletePendingSave uid docId
            env.offlineStore.deleteSyncConflict uid docId
            env.draftStorage.deleteStoredDraft uid docId
            env.offlineStore.deleteCursorPosition uid docId
            env.offlineStore.deleteDocViewMode uid docId
            env.offlineStore.deleteSessionDocUiState (toText stBefore.device.routing.appBasePath) uid docId
            env.offlineStore.clearPwaLastOpenedDoc (toText stBefore.device.routing.appBasePath) (Just uid) (Just docId)
            env.offlineStore.broadcastTabEvent (TabDocDeleted uid docId TabPermanentDelete)
        when wasSelected $ do
            resetEditorForDocumentLeave env
            syncBrowserUrl env HistoryReplace RouteHome

-- | 認証確立後に文書一覧・タグ・フォルダ・テンプレート・オフラインストア・ドラフト・設定・カーソル位置・容量を一括読み込みする。
-- サーバ側取得は @GET /api/workspace/bootstrap@ の単一リクエストへ集約する (M77 RF-API-04)。
loadAuthenticatedWorkspace :: ClientEnv -> Effect () () ClientState ClientAction
loadAuthenticatedWorkspace env = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws) | isJust (authModeSession mode) -> do
            let uid :: UserId
                uid = authModeUserId mode

                authSeq :: SessionSeq
                authSeq = st.device.authSessionSeq

                nextListSeq :: ReqSeq DocsListTag
                nextListSeq = nextReqSeq ws.list.listRequestSeq

                nextTplSeq :: ReqSeq TemplatesFetchTag
                nextTplSeq = nextReqSeq ws.tools.templateModal.requestSeq

                isOnline :: Bool
                isOnline = st.device.networkStatus == NetworkOnline

                (effFilter, mExpOverride, mPendingScroll, hasNonDefaultCtx) =
                    fromMaybe
                        (ws.list.filterState, ws.organize.listFiltersExpandedOverride, Nothing, False)
                        (resolveBootListUiForUser uid st)

                needsCustomDocsQuery :: Bool
                needsCustomDocsQuery =
                    isOnline && effFilter /= (defaultFilterState { status = effFilter.status })

                mCustomDocsQuery :: Maybe DocumentListQuery
                mCustomDocsQuery
                    | needsCustomDocsQuery = case buildListQueryFromFilter effFilter of
                        Right q -> Just q
                        Left _  -> Nothing
                    | otherwise = Nothing

                sections :: Set.Set BootstrapSection
                sections
                    | isOnline && isJust mCustomDocsQuery = Set.delete BootstrapDocuments allBootstrapSections
                    | isOnline                            = allBootstrapSections
                    | otherwise                           = Set.fromList [BootstrapDocuments, BootstrapTags, BootstrapFolders]
            modifyWorkspaceWithDeviceM $ \ d w ->
                ( d
                    { routing = d.routing
                        { suppressInitialDraftAutoOpen =
                            d.routing.suppressInitialDraftAutoOpen
                                || (d.wasPageDiscarded && hasNonDefaultCtx)
                        }
                    }
                , w
                    { list     = w.list
                        { filterState        = effFilter
                        , listRequestSeq     = nextListSeq
                        , isLoadingDocuments = True
                        }
                    , organize = w.organize
                        { listFiltersExpandedOverride = mExpOverride
                        }
                    , drafts   = w.drafts { draftsLoading = True }
                    , cache    = w.cache
                        { offlineStoreLoading = True
                        , docViewModesLoading = True
                        }
                    , cursorState = w.cursorState { cursorPositionsLoading = True }
                    , tools    = w.tools
                        { templateModal = if isOnline
                            then w.tools.templateModal { loading = True, requestSeq = nextTplSeq }
                            else w.tools.templateModal
                        }
                    , account  = w.account
                        { prefsSync     = w.account.prefsSync
                            { prefsLocalLoading = True
                            , prefsSyncStatus   = if isOnline then PrefsSyncSyncing else w.account.prefsSync.prefsSyncStatus
                            }
                        , workspaceLoad = w.account.workspaceLoad
                            { workspaceBootstrapped    = True
                            , listDataRequested        = True
                            , tagsFoldersRequested     = True
                            , templatesRequested       = isOnline || w.account.workspaceLoad.templatesRequested
                            , fullOfflineStoreLoading  = True
                            , serverPrefsSyncRequested = isOnline || w.account.workspaceLoad.serverPrefsSyncRequested
                            , bgHydrationScheduled     = True
                            , pendingListScrollRestore = mPendingScroll
                            }
                        }
                    }
                )
            withAuthedApi env $ \ api -> do
                now <- env.getCurrentUtcTime
                LifecycleAct . WorkspaceBootstrapLoaded authSeq nextListSeq nextTplSeq uid effFilter.status sections now
                    <$> fetchWorkspaceBootstrap api sections (Just effFilter.status) Nothing
            for_ mCustomDocsQuery $ \ customQuery ->
                withAuthedApi env (\ api -> DocumentsAct . DocumentsLoaded authSeq nextListSeq <$> listDocuments api customQuery)
            io $ do
                eSummaries <- env.offlineStore.listCachedDocumentSummaries uid
                ePending   <- env.offlineStore.listPendingSaves uid
                OfflineSyncAct . OfflineSummariesLoaded authSeq eSummaries ePending <$> env.offlineStore.listSyncConflicts uid
            io (OfflineSyncAct . DraftsLoaded authSeq <$> env.draftStorage.listStoredDrafts uid)
            io (OfflineSyncAct . CursorPositionsLoaded authSeq uid <$> env.offlineStore.listCursorPositions uid)
            io (OfflineSyncAct . DocViewModesLoaded authSeq uid <$> env.offlineStore.listDocViewModes uid)
            io (PrefsSyncAct . UserExtensionPrefsLoaded authSeq ws.account.prefsSync.userPrefsMutationSeq uid <$> env.offlineStore.loadUserExtensionPrefs uid)
            io (PrefsSyncAct . CachedTemplatesLoaded authSeq uid <$> env.offlineStore.loadCachedTemplates uid)
            io (PrefsSyncAct . RecentDocIdsLoaded authSeq uid <$> env.offlineStore.loadRecentDocIds uid)
        _ -> pure ()

-- | 未保存変更の確認を経た遷移要求 ('PendingNavigation') を実際の文書切替・作成・複製・ログアウト等へ実行する。
executeNavigation :: ClientEnv -> PendingNavigation -> Effect () () ClientState ClientAction
executeNavigation env nav = case nav of
    NavOpenDocument docId -> do
        modifyDeviceM (\ d -> d { routing = d.routing { pendingDeepLinkDocId = Nothing } })
        openDocumentWithMode env (Just HistoryPush) False docId
    NavCreateDocument ->
        executeCreateDocument env Nothing
    NavCreateInFolder targetFolder ->
        executeCreateDocument env (Just targetFolder)
    NavSwitchStatus nextStatus -> do
        stNav <- get
        flushSelectedCursorPosition env
        when (nextStatus == StatusTrashed) $
            for_ (currentUserId stNav) $ \ uid ->
                io_ (env.offlineStore.clearPwaLastOpenedDoc (toText stNav.device.routing.appBasePath) (Just uid) Nothing)
        modify $ \ s ->
            modifyWorkspaceWithDevice
                (\ d w ->
                    ( d
                        { routing = d.routing
                            { openingHistoryMode   = Nothing
                            , openingFromDeepLink  = False
                            , pendingDeepLinkDocId = Nothing
                            }
                        }
                    , w
                        { list     = w.list { filterState = setFilterStatus nextStatus w.list.filterState }
                        , organize = w.organize
                            { bulkOrganize = if w.organize.bulkOrganize.isMutating
                                then emptyBulkOrganizeState { isMutating = True }
                                else emptyBulkOrganizeState
                            , savedSearch  = w.organize.savedSearch { pendingSearchJump = Nothing }
                            }
                        , editor   = w.editor
                            { openingDocumentId  = Nothing
                            , autoOpeningDraftId = Nothing
                            , activeEditor       = Nothing
                            , mobilePane         = PaneList
                            }
                        , drafts   = w.drafts
                            { draftSyncState     = DraftSyncIdle
                            , restoredDraftDocId = Nothing
                            , staleDraftPrompt   = Nothing
                            }
                        , ui       = w.ui { inspectorTab = Nothing }
                        , tools    = w.tools
                            { revisionHistory = resetRevisionHistory w.tools.revisionHistory
                            , quickPalette    = w.tools.quickPalette { commandPaletteQuery = "" }
                            }
                        }
                    )
                )
                (closeSettingsModalStateIfIdle s)
            & closeDiffBeforeSaveModal
            & closeModalIf (\ m -> m == ModalCommandPalette || m == ModalExport)
            & clearAutoDismissNotice
        resetEditorForDocumentLeave env
        syncBrowserUrl env HistoryPush RouteHome
        reloadDocumentsForCurrentFilter env
        stAfterStatus <- get
        when (stAfterStatus.device.networkStatus == NetworkOnline && isJust (currentAuthSession stAfterStatus)) $ do
            reloadTagsAndFolders env
            when (nextStatus == StatusTrashed || nextStatus == StatusAll) $ do
                let seqNo :: SessionSeq
                    seqNo = stAfterStatus.device.authSessionSeq
                withAuthedApi env $ \ api -> do
                    now <- env.getCurrentUtcTime
                    AccountSettingsAct . StorageUsageLoaded seqNo now <$> fetchStorageUsage api
    NavDuplicateDocument docId ->
        executeDuplicateDocument env docId
    NavForkFromRevision docId detail ->
        executeForkFromRevision env docId detail
    NavSaveMergedAsNew ->
        executeSaveMergedAsNew env
    NavReturnToList -> do
        stNav <- get
        flushSelectedCursorPosition env
        for_ (currentUserId stNav) $ \ uid ->
            io_ (env.offlineStore.clearPwaLastOpenedDoc (toText stNav.device.routing.appBasePath) (Just uid) Nothing)
        modify $ \ s ->
            clearAutoDismissNotice
                $ modifyWorkspaceWithDevice
                    (\ d w ->
                        ( d
                            { editorSyncVersion = d.editorSyncVersion + 1
                            , routing           = d.routing { pendingDeepLinkDocId = Nothing }
                            }
                        , w
                            { organize = w.organize { savedSearch = w.organize.savedSearch { pendingSearchJump = Nothing } }
                            , editor   = w.editor
                                { activeEditor = fmap (mkCleanActiveEditor . (.selectedDoc)) w.editor.activeEditor
                                , mobilePane   = PaneList
                                }
                            , drafts   = w.drafts
                                { draftSyncState     = DraftSyncIdle
                                , restoredDraftDocId = Nothing
                                , staleDraftPrompt   = Nothing
                                }
                            , tools    = w.tools { quickPalette = w.tools.quickPalette { commandPaletteQuery = "" } }
                            }
                        )
                    )
                    s
            & closeDiffBeforeSaveModal
            & closeModalIf (\ m -> m == ModalCommandPalette || m == ModalExport)
        syncBrowserUrl env HistoryPush RouteHome
        syncEditorFromCurrentState env True
        ensureSidebarWorkspaceLoaded env
    NavImportDocument ->
        io (BackupZipAct . ImportFilePicked <$> env.fileTransfer.pickImportFile)
    NavDropImport pickRes unsupNames ->
        io (pure (BackupZipAct (DropImportConfirmed pickRes unsupNames)))
    NavCreateFromTemplate tpl customTitle ->
        executeCreateFromTemplate env tpl customTitle
    NavRecoverOrphanedDraft docId -> do
        st <- get
        case workspaceWithMode st of
            Just (mode, ws)
                | Just session <- authModeSession mode
                , Just sd <- Map.lookup docId ws.drafts.orphanedDrafts
                , not ws.list.isCreatingDocument && not ws.list.isImportingDocument ->
                    case buildRecoveryRequestFromStoredDraft sd of
                        Left vErr ->
                            modifyDeviceM (\ d -> d { lastError = Just (formatValidationError env.messages vErr) })
                        Right createReq -> do
                            let fromTrash :: Bool
                                fromTrash = ws.list.filterState.status == StatusTrashed
                            modifyWorkspaceWithDeviceM $ \ d w ->
                                ( d { lastError = Nothing, statusNotice = Nothing }
                                , w
                                    { list = w.list
                                        { isCreatingDocument           = True
                                        , pendingListReloadAfterCreate = fromTrash
                                        }
                                    }
                                )
                            withAuthedApi env (\ api -> OfflineSyncAct . OrphanDraftRecovered st.device.authSessionSeq sd.docId <$> createDocument api session.csrfToken createReq)
            _ -> pure ()
    NavApplyConflictLocal docId -> do
        st <- get
        case workspaceWithMode st of
            Just (mode, ws)
                | isJust (authModeSession mode)
                , Just conflict <- Map.lookup docId ws.sync.syncConflicts
                , conflict.kind /= ConflictServerNotFound && conflict.kind /= ConflictInTrash ->
                    if st.device.networkStatus == NetworkOnline
                        then withAuthedApi env (\ api -> OfflineSyncAct . ConflictLocalApplyLoaded st.device.authSessionSeq docId <$> getDocument api docId)
                        else case fmap (.document) (lruLookup docId ws.cache.cachedDocLru) of
                            Just cachedDoc
                                | isTrashed cachedDoc -> markConflictInTrash env docId conflict
                                | otherwise           -> applyConflictToEditor env cachedDoc conflict
                            Nothing ->
                                case ws.editor.activeEditor of
                                    Just ed
                                        | ed.selectedDoc.id == docId ->
                                            if isTrashed ed.selectedDoc
                                                then markConflictInTrash env docId conflict
                                                else applyConflictToEditor env ed.selectedDoc conflict
                                    _ -> pure ()
            _ -> pure ()
    NavRecoverConflictAsNew docId -> do
        st <- get
        case workspaceWithMode st of
            Just (mode, ws)
                | Just session <- authModeSession mode
                , Just conflict <- Map.lookup docId ws.sync.syncConflicts
                , not ws.list.isCreatingDocument && not ws.list.isImportingDocument ->
                    case buildConflictRecoveryRequest env.messages.conflictTitleSuffix conflict of
                        Left vErr ->
                            modifyDeviceM (\ d -> d { lastError = Just (formatValidationError env.messages vErr) })
                        Right createReq -> do
                            let fromTrash :: Bool
                                fromTrash = ws.list.filterState.status == StatusTrashed
                            modifyWorkspaceWithDeviceM $ \ d w ->
                                ( d { lastError = Nothing, statusNotice = Nothing }
                                , w
                                    { list = w.list
                                        { isCreatingDocument           = True
                                        , pendingListReloadAfterCreate = fromTrash
                                        }
                                    }
                                )
                            withAuthedApi env (\ api -> OfflineSyncAct . ConflictRecoveredAsNew st.device.authSessionSeq docId <$> createDocument api session.csrfToken createReq)
            _ -> pure ()
    NavLogout ->
        executeLogout env
    NavPopStateRoute targetRoute ->
        executeRouteTransitionWithMode HistoryReplace targetRoute
    NavPopStateInvalidShared rawPath ->
        executeInvalidSharedTransitionWithMode HistoryReplace rawPath
    NavLaunchQueueRoute targetRoute ->
        executeRouteTransitionWithMode HistoryPush targetRoute
    NavLaunchQueueInvalidShared rawPath ->
        executeInvalidSharedTransitionWithMode HistoryPush rawPath
  where
    executeRouteTransitionWithMode :: HistoryMode -> AppRoute -> Effect () () ClientState ClientAction
    executeRouteTransitionWithMode histMode targetRoute = do
        modifyDeviceM (\ d -> d { routing = d.routing { pendingDeepLinkDocId = Nothing } })
        case targetRoute of
            RouteHome -> do
                stNav <- get
                flushSelectedCursorPosition env
                for_ (currentUserId stNav) $ \ uid ->
                    io_ (env.offlineStore.clearPwaLastOpenedDoc (toText stNav.device.routing.appBasePath) (Just uid) Nothing)
                modify $ \ s ->
                    modifyWorkspaceWithDevice
                        (\ d w ->
                            ( d
                                { routing = d.routing
                                    { openingHistoryMode  = Nothing
                                    , openingFromDeepLink = False
                                    }
                                }
                            , w
                                { organize = w.organize { savedSearch = w.organize.savedSearch { pendingSearchJump = Nothing } }
                                , editor   = w.editor
                                    { openingDocumentId  = Nothing
                                    , autoOpeningDraftId = Nothing
                                    , mobilePane         = PaneList
                                    }
                                , ui       = w.ui { zenModeActive = False }
                                }
                            )
                        )
                        (clearSelectedDocumentState s)
                resetEditorForDocumentLeave env
                syncBrowserUrl env histMode RouteHome
                ensureSidebarWorkspaceLoaded env
            RouteDocument docId ->
                openDocumentWithMode env (Just histMode) True docId
            RouteShared tok -> do
                flushSelectedCursorPosition env
                resetEditorForDocumentLeave env
                enterPublicShareRoute env tok
                syncBrowserUrl env histMode (RouteShared tok)

    executeInvalidSharedTransitionWithMode :: HistoryMode -> Text -> Effect () () ClientState ClientAction
    executeInvalidSharedTransitionWithMode histMode rawPath = do
        flushSelectedCursorPosition env
        resetEditorForDocumentLeave env
        enterInvalidPublicShareRoute env
        io_ (env.router.updateBrowserPath histMode rawPath)

    executeCreateDocument :: ClientEnv -> Maybe FolderPath -> Effect () () ClientState ClientAction
    executeCreateDocument clientEnv mTargetFolder = do
        st <- get
        case st.session of
            SessionWorkspace mode ws | not (authModeIsSwrPending mode) -> case authModeSession mode of
                Just session
                    | st.device.networkStatus == NetworkOnline -> do
                        let fromTrash :: Bool
                            fromTrash = ws.list.filterState.status == StatusTrashed

                            baseReq :: CreateDocumentRequest
                            baseReq = buildCreateRequestFromFilter ws.list.filterState

                            initialReq :: CreateDocumentRequest
                            initialReq = case mTargetFolder of
                                Just fp -> CreateDocumentRequest
                                    { title         = baseReq.title
                                    , body          = baseReq.body
                                    , format        = baseReq.format
                                    , folder        = Just fp
                                    , tags          = baseReq.tags
                                    , isPinned      = baseReq.isPinned
                                    , revisionNote  = baseReq.revisionNote
                                    , snapshotLabel = baseReq.snapshotLabel
                                    }
                                Nothing -> baseReq
                        modifyWorkspaceWithDeviceM $ \ d w ->
                            ( d { lastError = Nothing, statusNotice = Nothing }
                            , w
                                { list     = w.list
                                    { isCreatingDocument           = True
                                    , pendingListReloadAfterCreate = fromTrash
                                    }
                                , organize = w.organize
                                    { savedSearch  = w.organize.savedSearch { pendingSearchJump = Nothing }
                                    , bulkOrganize = w.organize.bulkOrganize { pendingCreateFolder = mTargetFolder }
                                    }
                                }
                            )
                        withAuthedApi clientEnv (\ api -> DocumentsAct . DocumentCreated st.device.authSessionSeq <$> createDocument api session.csrfToken initialReq)
                    | otherwise ->
                        createLocalOfflineDocumentWithFolder clientEnv mTargetFolder
                Nothing ->
                    createLocalOfflineDocumentWithFolder clientEnv mTargetFolder
            _ -> pure ()

-- | 生存中ワークスペースに対する PWA App Shortcut アクション ('ShortcutCreateNew' / 'ShortcutOpenList') を
-- 未保存変更保護 ('PendingNavigation')・進行中バッチ／マージ保護付きで実行する (M86 P-PWA-04)。
executeWorkspaceShortcutAction :: ClientEnv -> PwaShortcutAction -> Effect () () ClientState ClientAction
executeWorkspaceShortcutAction env scAct = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        unless (isSwrPending st
                || ws.ui.isLoggingOut
                || hasActiveBatchJob st
                || isJust (conflictMergeMaybe st)
                || isJust ws.editor.activeSave
                || isJust ws.editor.mutatingDocumentId
                || isJust ws.editor.restoringRevisionDoc
                || ws.list.isCreatingDocument
                || ws.list.isImportingDocument
                || isJust ws.organize.duplicatingDocId
                || ws.organize.bulkOrganize.isMutating
                || ws.transfer.bulkTrash.isBulkTrashMutating) $
            case scAct of
                ShortcutCreateNew ->
                    if isCurrentDocumentDirty st
                        then modify $ \ s ->
                            modifyWorkspace
                                (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav NavCreateDocument) } })
                                (closeBackupZipModalIfIdle (closeSettingsModalStateIfIdle s))
                        else do
                            modify $ \ s ->
                                modifyDevice (\ d -> d { routing = d.routing { pendingDeepLinkDocId = Nothing } })
                                    (closeBackupZipModalIfIdle (closeSettingsModalStateIfIdle s))
                                    & closeModalIf (\ m -> m == ModalCommandPalette || m == ModalExport || m == ModalDraftCenter)
                            executeNavigation env NavCreateDocument
                ShortcutOpenList
                    | isNothing ws.editor.activeEditor && isNothing ws.editor.openingDocumentId && ws.editor.mobilePane == PaneList -> do
                        io_ (env.offlineStore.clearPwaLastOpenedDoc (toText st.device.routing.appBasePath) (Just (authModeUserId mode)) Nothing)
                        modify $ \ s ->
                            modifyWorkspaceWithDevice
                                (\ d w ->
                                    ( d { routing = d.routing { pendingDeepLinkDocId = Nothing } }
                                    , w { ui = w.ui { zenModeActive = False } }
                                    )
                                )
                                (closeBackupZipModalIfIdle (closeSettingsModalStateIfIdle s))
                                & closeModalIf (\ m -> m == ModalCommandPalette || m == ModalExport || m == ModalDraftCenter)
                        syncBrowserUrl env HistoryReplace RouteHome
                        ensureSidebarWorkspaceLoaded env
                    | isCurrentDocumentDirty st ->
                        modify $ \ s ->
                            modifyWorkspace
                                (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav (NavLaunchQueueRoute RouteHome)) } })
                                (closeBackupZipModalIfIdle (closeSettingsModalStateIfIdle s))
                    | otherwise -> do
                        flushSelectedCursorPosition env
                        io_ (env.offlineStore.clearPwaLastOpenedDoc (toText st.device.routing.appBasePath) (Just (authModeUserId mode)) Nothing)
                        modify $ \ s ->
                            modifyWorkspaceWithDevice
                                (\ d w ->
                                    ( d
                                        { routing = d.routing
                                            { pendingDeepLinkDocId = Nothing
                                            , openingHistoryMode   = Nothing
                                            , openingFromDeepLink  = False
                                            }
                                        }
                                    , w
                                        { organize = w.organize { savedSearch = w.organize.savedSearch { pendingSearchJump = Nothing } }
                                        , editor   = w.editor
                                            { openingDocumentId  = Nothing
                                            , autoOpeningDraftId = Nothing
                                            , mobilePane         = PaneList
                                            }
                                        , ui       = w.ui { zenModeActive = False }
                                        }
                                    )
                                )
                                (clearSelectedDocumentState (closeBackupZipModalIfIdle (closeSettingsModalStateIfIdle s)))
                                & closeModalIf (== ModalDraftCenter)
                        resetEditorForDocumentLeave env
                        syncBrowserUrl env HistoryPush RouteHome
                        ensureSidebarWorkspaceLoaded env

-- | SWR 認証確認・対象文書再検証の完了直後に、その間に @launchQueue@ 等から到着して保留されていた
-- PWA App Shortcut アクション ('pendingShortcutAction') があれば取り出して実行する (M86 P-PWA-04)。
-- 'swrPendingSave' によるオンライン保存 ('activeSave') が直前に開始されていた場合は、
-- 保存完了後に自動実行されるよう 'pendingNavAfterSave' へ安全に引き継ぐ。
consumePendingWorkspaceShortcut :: ClientEnv -> Effect () () ClientState ClientAction
consumePendingWorkspaceShortcut env = do
    st <- get
    unless (isSwrPending st) $
        for_ st.device.routing.pendingShortcutAction $ \ scAct -> do
            modifyDeviceM (\ d -> d { routing = d.routing { pendingShortcutAction = Nothing } })
            case workspaceMaybe st >>= (.editor.activeSave) of
                Just saveOp ->
                    let nextNav :: PendingNavigation
                        nextNav = case scAct of
                            ShortcutCreateNew -> NavCreateDocument
                            ShortcutOpenList  -> NavLaunchQueueRoute RouteHome
                    in  modifyWorkspaceM $ \ w -> w
                            { ui = w.ui
                                { pendingNavAfterSave = case w.ui.pendingNavAfterSave of
                                    Just existing -> Just existing
                                    Nothing       -> Just (saveOp.docId, nextNav)
                                }
                            }
                Nothing ->
                    executeWorkspaceShortcutAction env scAct
