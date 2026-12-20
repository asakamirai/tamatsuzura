{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.Update.Nav
    ( triggerSessionBootstrap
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
    ) where

import           Control.Monad                   (unless, when)
import           Control.Monad.State.Class       (get)
import           Data.Foldable                   (for_)
import           Data.Function                   ((&))
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (isJust, isNothing)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import           Miso                            (Effect, io, io_, modify)
import           TamaTsuzura.Client.Api
    ( ApiClientError
    , createDocument
    , fetchStorageUsage
    , fetchUserCursorPositions
    , fetchWorkspaceBootstrap
    , getCurrentUser
    , getDocument
    )
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorage(..)
    , DraftSyncState(..)
    , StoredDraft(..)
    , latestStoredDraft
    )
import           TamaTsuzura.Client.EditorBridge
    ( computeTextStats
    , emptyEditorStats
    )
import           TamaTsuzura.Client.FileTransfer
    ( FileTransferClient(..)
    )
import           TamaTsuzura.Client.FolderTree
    ( collectFolderListFromSummaries
    )
import           TamaTsuzura.Client.I18n
    ( EditorToolsMessages(..)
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
import           TamaTsuzura.Client.QuickPalette
    ( removeMruItem
    )
import           TamaTsuzura.Client.Routing
    ( AppRoute(..)
    , BrowserRouter(..)
    , HistoryMode(..)
    )
import           TamaTsuzura.Common.Api
    ( BootstrapSection(..)
    , CreateDocumentRequest(..)
    , DocumentStatusFilter(..)
    , FolderListResponse(..)
    , allBootstrapSections
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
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
    , AuthState(..)
    , currentAuthSession
    , currentUserProfile
    , currentUserId
    , MobilePane(..)
    , PendingNavigation(..)
    , FilterState(..)
    , EditorDraft(..)
    , emptyEditorDraft
    , DraftReconcileResult(..)
    , resetRevisionHistory
    , PrefsSyncStatus(..)
    , closeDiffBeforeSaveState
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
    ( draftFromDocument
    , reconcileDocumentWithDraft
    , buildRecoveryRequestFromStoredDraft
    , buildCreateRequestFromFilter
    , applyPendingSaveToDocument
    , documentFromPendingSave
    , insertCachedDocWithLru
    , touchCachedDoc
    , filterOfflineSummariesForState
    , isCurrentDocumentDirty
    , isSwrPending
    , closeSettingsModalStateIfIdle
    , hasBlockingModalOpen
    , clearDirtyFlags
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
    , executeLogout
    , markConflictInTrash
    , applyConflictToEditor
    , triggerSyncNext
    , syncEditorFromCurrentState
    , syncEditorForOpen
    , ensureSidebarWorkspaceLoaded
    , ensureFullOfflineStoreLoaded
    , schedulePostOpenIdleHydration
    , loadDocLocalBootstrapWithFallback
    , checkProtectedLocalDataWithFallback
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
triggerSessionBootstrap env = do
    st <- get
    let nextAuthSeq :: SessionSeq
        nextAuthSeq = nextSessionSeq st.authSessionSeq
    modify $ \ s -> s
        { connectionStatus = ConnChecking
        , authState        = AuthChecking
        , authSessionSeq   = nextAuthSeq
        , lastError        = Nothing
        }
    io $ do
        online <- env.offlineStore.isBrowserOnline
        pure (OfflineSyncAct (NetworkStatusChanged (if online then NetworkOnline else NetworkOffline)))
    io (AuthAct . AuthSessionChecked nextAuthSeq <$> getCurrentUser env.apiClient)

-- | オンライン認証確立後、初期ルートと PWA スタンドアロン最終閲覧記憶に応じて文書ファースト起動と一覧起動を分岐する (M73 Phase 1 / Phase 2)。
-- 起動時オープン優先順位: 明示的 @/documents/\<id\>@ URL > PWA スタンドアロン最終閲覧文書 > 通常一覧＆ドラフト自動復元。
-- 初期 URL 読み取り ('initialRoutePending') や別ユーザーキャッシュスクラブ ('bootAuthScrubPending') が
-- 未完了の場合は到着側へ委ね、同一認証セッションで二重起動しないよう冪等化する。
bootstrapAuthenticatedWorkspace :: ClientEnv -> Effect () () ClientState ClientAction
bootstrapAuthenticatedWorkspace env = do
    st <- get
    unless (st.routing.initialRoutePending
            || st.workspaceLoad.bootAuthScrubPending
            || st.workspaceLoad.workspaceBootstrapped) $ do
        let mTargetDoc :: Maybe DocumentId
            mTargetDoc = resolveBootDocumentTarget st
        modify $ \ s -> s
            { workspaceLoad = s.workspaceLoad
                { workspaceBootstrapped = True
                , pwaRestoreDocId       = Nothing
                }
            }
        case mTargetDoc of
            Just targetId -> loadDocumentFirstWorkspace env targetId
            Nothing       -> loadAuthenticatedWorkspace env

-- | オフラインキャッシュ認証確立後、初期ルートと PWA スタンドアロン最終閲覧記憶に応じて文書ファースト起動と一覧起動を分岐する (M73 Phase 1 / Phase 2)。
bootstrapOfflineWorkspace :: ClientEnv -> Effect () () ClientState ClientAction
bootstrapOfflineWorkspace env = do
    st <- get
    unless (st.routing.initialRoutePending
            || st.workspaceLoad.bootAuthScrubPending
            || st.workspaceLoad.workspaceBootstrapped) $ do
        let mTargetDoc :: Maybe DocumentId
            mTargetDoc = resolveBootDocumentTarget st
        modify $ \ s -> s
            { workspaceLoad = s.workspaceLoad
                { workspaceBootstrapped = True
                , pwaRestoreDocId       = Nothing
                }
            }
        case mTargetDoc of
            Just targetId -> loadDocumentFirstWorkspace env targetId
            Nothing       -> loadOfflineWorkspace env

resolveBootDocumentTarget :: ClientState -> Maybe DocumentId
resolveBootDocumentTarget st = case st.routing.pendingDeepLinkDocId of
    Just explicitDocId -> Just explicitDocId
    Nothing
        | st.workspaceLoad.pwaStandaloneMode && not st.routing.suppressInitialDraftAutoOpen ->
            st.workspaceLoad.pwaRestoreDocId
        | otherwise -> Nothing

-- | 個別文書 URL (@/documents/<docId>@) 向けの文書ファースト起動パス (M73 Phase 1)。
-- 一覧系 API (@documents@ / @tags@ / @folders@ / @templates@ / @preferences@ / @cursors@ / @storage-usage@) および
-- IndexedDB 全件走査を一切発行せず、対象文書 1 件の単一キーポイント読込と (オンライン時) @GET /api/documents/<docId>@ のみを最優先並列発火する。
loadDocumentFirstWorkspace :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
loadDocumentFirstWorkspace env docId = do
    st <- get
    for_ (currentUserId st) $ \ uid -> do
        let authSeq :: SessionSeq
            authSeq = st.authSessionSeq

            mutSeq :: ReqSeq UserPrefsMutationTag
            mutSeq = st.prefsSync.userPrefsMutationSeq

            shouldFetchRemote :: Bool
            shouldFetchRemote =
                isJust (currentAuthSession st)
                    && st.networkStatus == NetworkOnline
                    && not (isLocalDocumentId docId)
        modify $ \ s -> s
            { openingDocumentId  = Just docId
            , autoOpeningDraftId = Nothing
            , mobilePane         = PaneEditor
            , routing            = s.routing
                { pendingDeepLinkDocId = Nothing
                , openingHistoryMode   = Just HistoryReplace
                , openingFromDeepLink  = True
                }
            , prefsSync          =
                if s.prefsSync.prefsLocalLoaded
                    then s.prefsSync
                    else s.prefsSync { prefsLocalLoading = True }
            , workspaceLoad      = s.workspaceLoad
                { workspaceBootstrapped = True
                , isDocumentFirstBoot   = True
                , pendingDocBootstrapId = Just docId
                , deferredDocLoadResp   = Nothing
                }
            , lastError          = Nothing
            }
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
    case currentUserId stBefore of
        Just uid | seqNo == stBefore.authSessionSeq -> do
            let mDeferred :: Maybe (SessionSeq, DocumentId, Either ApiClientError Document)
                mDeferred = case stBefore.workspaceLoad.deferredDocLoadResp of
                    Just item@(bSeq, bDocId, _) | bSeq == seqNo && bDocId == docId -> Just item
                    _                                                              -> Nothing
            modify $ \ s -> s
                { workspaceLoad = s.workspaceLoad
                    { pendingDocBootstrapId =
                        if s.workspaceLoad.pendingDocBootstrapId == Just docId
                            then Nothing
                            else s.workspaceLoad.pendingDocBootstrapId
                    , deferredDocLoadResp   = Nothing
                    }
                }
            case eBoot of
                Left dbErr -> do
                    io (pure (PrefsSyncAct (UserExtensionPrefsLoaded seqNo expectedMutSeq uid (Left dbErr))))
                    io (pure (PrefsSyncAct (RecentDocIdsLoaded seqNo uid (Left dbErr))))
                    stMid <- get
                    let isLocalOnly :: Bool
                        isLocalOnly =
                            stMid.networkStatus == NetworkOffline
                                || isLocalDocumentId docId
                                || isNothing (currentAuthSession stMid)
                    case mDeferred of
                        Just (bSeq, bDocId, bResp) | stMid.openingDocumentId == Just docId ->
                            io (pure (DocumentsAct (DocumentLoaded bSeq bDocId bResp)))
                        _ | isLocalOnly && stMid.openingDocumentId == Just docId && isNothing stMid.selectedDocument -> do
                            modify $ \ s -> s
                                { openingDocumentId  = Nothing
                                , autoOpeningDraftId = Nothing
                                , routing            = s.routing
                                    { openingHistoryMode  = Nothing
                                    , openingFromDeepLink = False
                                    }
                                , mobilePane         = PaneList
                                , lastError          = Just (env.messages.errOfflinePersistPrefix <> " (" <> dbErr <> ")")
                                }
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
                                Just c  -> (insertCachedDocWithLru c s)
                                    { cachedDocSummaries = Map.insert c.document.id (toCachedDocumentSummary c) s.cachedDocSummaries
                                    }
                                Nothing -> s

                            nextDrafts :: Map DocumentId StoredDraft
                            nextDrafts = case mDraft of
                                Just sd -> Map.insertWith (\ _ existing -> existing) sd.docId sd withCached.storedDrafts
                                Nothing -> withCached.storedDrafts

                            nextPending :: Map DocumentId PendingSyncSave
                            nextPending = case mPending of
                                Just ps -> mergeLoadedPendingSaves withCached.pendingSaves (Map.singleton ps.docId ps)
                                Nothing -> withCached.pendingSaves

                            nextConflicts :: Map DocumentId SyncConflict
                            nextConflicts = case mConflict of
                                Just sc -> Map.insertWith (\ _ existing -> existing) sc.docId sc withCached.syncConflicts
                                Nothing -> withCached.syncConflicts

                            nextCursors :: Map DocumentId DocumentCursorPosition
                            nextCursors = case mCursor of
                                Just cp -> mergeLoadedCursorPositions withCached.dirtyCursorDocIds withCached.cursorPositions (Map.singleton cp.docId cp)
                                Nothing -> withCached.cursorPositions

                            nextViewModes :: Map DocumentId EditorViewMode
                            nextViewModes = case mViewMode of
                                Just vm -> mergeLoadedDocViewModes withCached.docViewModes (Map.singleton vm.docId vm.viewMode)
                                Nothing -> withCached.docViewModes
                        in  withCached
                                { storedDrafts    = nextDrafts
                                , pendingSaves    = nextPending
                                , syncConflicts   = nextConflicts
                                , cursorPositions = nextCursors
                                , docViewModes    = nextViewModes
                                }
                    io (pure (PrefsSyncAct (UserExtensionPrefsLoaded seqNo expectedMutSeq uid (Right boot.userExtPrefs))))
                    io (pure (PrefsSyncAct (CachedTemplatesLoaded seqNo uid (Right boot.cachedTemplates))))
                    io (pure (PrefsSyncAct (RecentDocIdsLoaded seqNo uid (Right boot.recentDocIds))))
                    stMid <- get
                    let mEffectivePending :: Maybe PendingSyncSave
                        mEffectivePending = Map.lookup docId stMid.pendingSaves

                        preferLocal :: Bool
                        preferLocal =
                            stMid.networkStatus == NetworkOffline
                                || isLocalDocumentId docId
                                || isNothing (currentAuthSession stMid)
                                || isJust mEffectivePending
                    when (stMid.openingDocumentId == Just docId) $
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
                                                reconcileDocumentWithDraft effectiveDoc (Map.lookup docId stMid.storedDrafts) == RedundantLocalDraft

                                            mHistoryMode :: Maybe HistoryMode
                                            mHistoryMode = stMid.routing.openingHistoryMode
                                        modify $ \ s ->
                                            let opened :: ClientState
                                                opened = applyDocumentLoaded env.messages docId (Right effectiveDoc) (touchCachedDoc docId s)
                                            in  setAutoDismissNoticeIfEmpty env.messages.noticeOpenedFromCache opened
                                        when shouldCleanRedundant $
                                            io_ (env.draftStorage.deleteStoredDraft uid docId)
                                        for_ mHistoryMode (\ mode -> syncBrowserUrl env mode (RouteDocument effectiveDoc.id))
                                        syncEditorForOpen env False
                                        schedulePostOpenIdleHydration env
                                    (Nothing, Just ps) -> do
                                        let fallbackDoc :: Document
                                            fallbackDoc = documentFromPendingSave ps

                                            shouldCleanRedundant :: Bool
                                            shouldCleanRedundant =
                                                reconcileDocumentWithDraft fallbackDoc (Map.lookup docId stMid.storedDrafts) == RedundantLocalDraft

                                            mHistoryMode :: Maybe HistoryMode
                                            mHistoryMode = stMid.routing.openingHistoryMode
                                        modify $ \ s ->
                                            let opened :: ClientState
                                                opened = applyDocumentLoaded env.messages docId (Right fallbackDoc) s
                                            in  setAutoDismissNoticeIfEmpty env.messages.noticeOpenedFromCache opened
                                        when shouldCleanRedundant $
                                            io_ (env.draftStorage.deleteStoredDraft uid docId)
                                        for_ mHistoryMode (\ mode -> syncBrowserUrl env mode (RouteDocument fallbackDoc.id))
                                        syncEditorForOpen env False
                                        schedulePostOpenIdleHydration env
                                    (Nothing, Nothing) -> do
                                        io_ (env.offlineStore.clearPwaLastOpenedDoc (toText stMid.routing.appBasePath) (Just uid) (Just docId))
                                        modify $ \ s -> s
                                            { openingDocumentId  = Nothing
                                            , autoOpeningDraftId = Nothing
                                            , routing            = s.routing
                                                { openingHistoryMode  = Nothing
                                                , openingFromDeepLink = False
                                                }
                                            , savedSearch        = s.savedSearch { pendingSearchJump = Nothing }
                                            , mobilePane         = PaneList
                                            , lastError          = Just env.messages.errDeepLinkOfflineUnavailable
                                            }
                                        reconcileFailedDeepLinkRoute env
                            Nothing -> pure ()
        _ -> pure ()

-- | 'PostOpenIdleHydrationFired' アクションを処理する: 文書ダイレクト起動完了後のアイドル補完。
-- 初期クリティカルパス完了後にサーバ設定・カーソル同期を開始し、他文書の保護対象ローカルデータが存在する場合のみ
-- 全件オフラインストア読込と自動同期を起動する (モバイル／折りたたみ時の不要な一覧 API 発行は行わない)。
handlePostOpenIdleHydrationFired :: ClientEnv -> SessionSeq -> Effect () () ClientState ClientAction
handlePostOpenIdleHydrationFired env seqNo = do
    st <- get
    when (seqNo == st.authSessionSeq && isJust (currentUserProfile st) && not st.isLoggingOut) $ do
        for_ (currentUserId st) $ \ uid -> do
            when (isJust (currentAuthSession st) && st.networkStatus == NetworkOnline && not st.workspaceLoad.serverPrefsSyncRequested) $ do
                let shouldPullPrefs :: Bool
                    shouldPullPrefs = not st.prefsSync.prefsPushInFlight && not st.prefsSync.prefsServerLoaded
                modify $ \ s -> s
                    { workspaceLoad = s.workspaceLoad { serverPrefsSyncRequested = True }
                    , prefsSync     =
                        if shouldPullPrefs
                            then s.prefsSync { prefsSyncStatus = PrefsSyncSyncing }
                            else s.prefsSync
                    }
                when shouldPullPrefs $
                    withAuthedApi env $ \ api -> do
                        now <- env.getCurrentUtcTime
                        let sections = Set.fromList [BootstrapPreferences, BootstrapCursors]
                        LifecycleAct . WorkspaceBootstrapLoaded seqNo st.listRequestSeq st.templateModal.tplRequestSeq uid st.filterState.status sections now
                            <$> fetchWorkspaceBootstrap api sections Nothing Nothing
                unless shouldPullPrefs $
                    withAuthedApi env (fmap (PrefsSyncAct . ServerCursorPositionsLoaded seqNo uid) . fetchUserCursorPositions)
            when (not st.workspaceLoad.fullOfflineStoreLoaded && not st.workspaceLoad.fullOfflineStoreLoading) $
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
    when (seqNo == st.authSessionSeq && isJust (currentUserProfile st) && not st.isLoggingOut) $
        case eSummary of
            Right summary | hasAnyProtectedLocalCount summary ->
                ensureFullOfflineStoreLoaded env
            Left _ ->
                ensureFullOfflineStoreLoaded env
            _ -> pure ()

-- | オフライン起動時にキャッシュ済みサマリ・ドラフト・未同期キュー・カーソル位置・設定を IndexedDB から読み込む。
loadOfflineWorkspace :: ClientEnv -> Effect () () ClientState ClientAction
loadOfflineWorkspace env = do
    st <- get
    for_ (currentUserId st) $ \ uid -> do
        let authSeq :: SessionSeq
            authSeq = st.authSessionSeq
        modify $ \ s -> s
            { offlineStoreLoading    = True
            , draftsLoading          = True
            , cursorPositionsLoading = True
            , docViewModesLoading    = True
            , prefsSync              = s.prefsSync { prefsLocalLoading = True }
            , workspaceLoad          = s.workspaceLoad
                { workspaceBootstrapped   = True
                , listDataRequested       = True
                , tagsFoldersRequested    = True
                , fullOfflineStoreLoading = True
                }
            }
        io $ do
            eSummaries <- env.offlineStore.listCachedDocumentSummaries uid
            ePending   <- env.offlineStore.listPendingSaves uid
            OfflineSyncAct . OfflineSummariesLoaded authSeq eSummaries ePending <$> env.offlineStore.listSyncConflicts uid
        io (OfflineSyncAct . DraftsLoaded authSeq <$> env.draftStorage.listStoredDrafts uid)
        io (OfflineSyncAct . CursorPositionsLoaded authSeq uid <$> env.offlineStore.listCursorPositions uid)
        io (OfflineSyncAct . DocViewModesLoaded authSeq uid <$> env.offlineStore.listDocViewModes uid)
        io (PrefsSyncAct . UserExtensionPrefsLoaded authSeq st.prefsSync.userPrefsMutationSeq uid <$> env.offlineStore.loadUserExtensionPrefs uid)
        io (PrefsSyncAct . CachedTemplatesLoaded authSeq uid <$> env.offlineStore.loadCachedTemplates uid)
        io (PrefsSyncAct . RecentDocIdsLoaded authSeq uid <$> env.offlineStore.loadRecentDocIds uid)

probeRemainingStoredDrafts :: ClientEnv -> SessionSeq -> Maybe DocumentId -> Effect () () ClientState ClientAction
probeRemainingStoredDrafts env seqNo mExcludeId = do
    stNow <- get
    when (isJust (currentAuthSession stNow) && stNow.networkStatus == NetworkOnline) $
        let otherDraftIds :: [DocumentId]
            otherDraftIds =
                [ sd.docId
                | sd <- Map.elems stNow.storedDrafts
                , Just sd.docId /= mExcludeId
                , fmap (.id) stNow.selectedDocument /= Just sd.docId
                , stNow.openingDocumentId /= Just sd.docId
                , not (isLocalDocumentId sd.docId)
                , not (Map.member sd.docId stNow.pendingSaves)
                , not (Map.member sd.docId stNow.orphanedDrafts)
                ]
        in  for_ otherDraftIds $ \ otherId ->
                withAuthedApi env (\ api -> OfflineSyncAct . StoredDraftProbed seqNo otherId <$> getDocument api otherId)

-- | 存在しない文書 ID 等へのディープリンク取得失敗時に、一覧ルートへフォールバックして URL とエディタを整合させる。
reconcileFailedDeepLinkRoute :: ClientEnv -> Effect () () ClientState ClientAction
reconcileFailedDeepLinkRoute env = do
    stNow <- get
    modify $ \ s -> s
        { workspaceLoad = s.workspaceLoad
            { pendingDocBootstrapId = Nothing
            , deferredDocLoadResp   = Nothing
            }
        }
    if isCurrentDocumentDirty stNow
        then syncBrowserUrl env HistoryReplace (currentAppRoute stNow)
        else do
            when (isJust stNow.selectedDocument) $ do
                flushSelectedCursorPosition env
                modify $ \ s -> (clearSelectedDocumentState s)
                    { openingDocumentId   = Nothing
                    , autoOpeningDraftId  = Nothing
                    , routing = (clearSelectedDocumentState s).routing
                        { openingHistoryMode  = Nothing
                        , openingFromDeepLink = False
                        }
                    , savedSearch = (clearSelectedDocumentState s).savedSearch { pendingSearchJump   = Nothing }
                    , mobilePane          = PaneList
                    }
                resetEditorForDocumentLeave env
            syncBrowserUrl env HistoryReplace RouteHome
            ensureSidebarWorkspaceLoaded env
            schedulePostOpenIdleHydration env

-- | 指定文書をオンライン取得またはオフラインキャッシュ読込で開き、カーソル保存・URL 同期・CodeMirror 同期を行う。
openDocumentWithMode :: ClientEnv -> Maybe HistoryMode -> Bool -> DocumentId -> Effect () () ClientState ClientAction
openDocumentWithMode env mHistoryMode isDeepLink docId = do
    modify $ \ s -> s
        { workspaceLoad = s.workspaceLoad
            { pendingDocBootstrapId = Nothing
            , deferredDocLoadResp   = Nothing
            }
        }
    st <- get
    when (fmap (.id) st.selectedDocument /= Just docId) (flushSelectedCursorPosition env)
    when (isJust (currentUserProfile st)) $ do
        when (st.workspaceLoad.isDocumentFirstBoot
                && not st.workspaceLoad.fullOfflineStoreLoaded
                && not st.workspaceLoad.fullOfflineStoreLoading) $
            ensureFullOfflineStoreLoaded env
        stNow <- get
        let mPending :: Maybe PendingSyncSave
            mPending = Map.lookup docId stNow.pendingSaves

            preferLocal :: Bool
            preferLocal =
                stNow.networkStatus == NetworkOffline
                    || isLocalDocumentId docId
                    || isNothing (currentAuthSession stNow)
                    || isJust mPending
        case (currentUserId stNow, Map.lookup docId stNow.cachedDocuments) of
                (Just uid, Just cached) | preferLocal && cached.ownerId == uid -> do
                    let effectiveDoc :: Document
                        effectiveDoc = maybe cached.document (`applyPendingSaveToDocument` cached.document) mPending
                    modify $ \ s ->
                        let opened :: ClientState
                            opened = applyDocumentLoaded
                                env.messages
                                docId
                                (Right effectiveDoc)
                                ((touchCachedDoc docId s)
                                    { openingDocumentId   = Just docId
                                    , autoOpeningDraftId  = Nothing
                                    , routing = (touchCachedDoc docId s).routing
                                        { openingHistoryMode  = mHistoryMode
                                        , openingFromDeepLink = isDeepLink
                                        }
                                    })
                        in  setAutoDismissNoticeIfEmpty env.messages.noticeOpenedFromCache opened
                    for_ mHistoryMode (\ mode -> syncBrowserUrl env mode (RouteDocument effectiveDoc.id))
                    syncEditorForOpen env False
                _ | preferLocal, Just uid <- currentUserId stNow -> do
                    modify $ \ s -> s
                        { openingDocumentId   = Just docId
                        , autoOpeningDraftId  = Nothing
                        , routing = s.routing
                            { openingHistoryMode  = mHistoryMode
                            , openingFromDeepLink = isDeepLink
                            }
                        , mobilePane          = PaneEditor
                        , lastError           = Nothing
                        }
                    io (OfflineSyncAct . CachedDocumentLoaded stNow.authSessionSeq docId False Nothing <$> env.offlineStore.getCachedDocument uid docId)
                _ -> when (isJust (currentAuthSession stNow)) $ do
                    modify $ \ s -> s
                        { openingDocumentId   = Just docId
                        , autoOpeningDraftId  = Nothing
                        , routing = s.routing
                            { openingHistoryMode  = mHistoryMode
                            , openingFromDeepLink = isDeepLink
                            }
                        , mobilePane          = PaneEditor
                        , lastError           = Nothing
                        }
                    withAuthedApi env (\ api -> DocumentsAct . DocumentLoaded st.authSessionSeq docId <$> getDocument api docId)

-- | 起動直後の初期ディープリンク文書または直近ドラフト文書の自動オープン条件を判定して実行する。
maybeOpenInitialDocument :: ClientEnv -> SessionSeq -> Effect () () ClientState ClientAction
maybeOpenInitialDocument env seqNo = do
    stMid <- get
    unless stMid.routing.initialRoutePending $
        if stMid.routing.suppressInitialDraftAutoOpen
            then do
                modify (\ s -> s { routing = s.routing { suppressInitialDraftAutoOpen = False } })
                probeRemainingStoredDrafts env seqNo Nothing
            else case stMid.routing.pendingDeepLinkDocId of
                Just deepId
                    | isNothing stMid.selectedDocument
                        && isNothing stMid.openingDocumentId
                        && not stMid.isCreatingDocument
                        && not stMid.isImportingDocument -> do
                        modify (\ s -> s { routing = s.routing { pendingDeepLinkDocId = Nothing } })
                        openDocumentWithMode env (Just HistoryReplace) True deepId
                        probeRemainingStoredDrafts env seqNo (Just deepId)
                    | otherwise ->
                        modify (\ s -> s { routing = s.routing { pendingDeepLinkDocId = Nothing } })
                Nothing ->
                    maybeAutoOpenLatestDraft env seqNo

maybeAutoOpenLatestDraft :: ClientEnv -> SessionSeq -> Effect () () ClientState ClientAction
maybeAutoOpenLatestDraft env seqNo = do
    stMid <- get
    let mLatest :: Maybe StoredDraft
        mLatest = latestStoredDraft (Map.elems stMid.storedDrafts)

        canAutoOpen :: Bool
        canAutoOpen =
            isNothing stMid.selectedDocument
                && isNothing stMid.openingDocumentId
                && isNothing stMid.routing.pendingDeepLinkDocId
                && not stMid.isCreatingDocument
                && not stMid.isImportingDocument
    when canAutoOpen $
        for_ mLatest $ \ latest -> do
            let useLocal :: Bool
                useLocal =
                    stMid.networkStatus == NetworkOffline
                        || isLocalDocumentId latest.docId
                        || isNothing (currentAuthSession stMid)
                        || Map.member latest.docId stMid.pendingSaves
            if useLocal
                then case (currentUserId stMid, Map.lookup latest.docId stMid.cachedDocuments) of
                    (Just uid, Just cached) | cached.ownerId == uid -> do
                        let effectiveDoc :: Document
                            effectiveDoc = maybe cached.document (`applyPendingSaveToDocument` cached.document) (Map.lookup latest.docId stMid.pendingSaves)
                        modify $ \ s ->
                            applyDocumentLoaded env.messages latest.docId (Right effectiveDoc)
                                (s
                                    { openingDocumentId   = Just latest.docId
                                    , autoOpeningDraftId  = Just latest.docId
                                    , routing = s.routing
                                        { openingHistoryMode  = Just HistoryReplace
                                        , openingFromDeepLink = False
                                        }
                                    })
                        syncBrowserUrl env HistoryReplace (RouteDocument effectiveDoc.id)
                        syncEditorForOpen env False
                    (Just uid, _)
                        | Map.member latest.docId stMid.cachedDocSummaries || Map.member latest.docId stMid.pendingSaves -> do
                            modify $ \ s -> s
                                { openingDocumentId   = Just latest.docId
                                , autoOpeningDraftId  = Just latest.docId
                                , routing = s.routing
                                    { openingHistoryMode  = Just HistoryReplace
                                    , openingFromDeepLink = False
                                    }
                                }
                            io (OfflineSyncAct . CachedDocumentLoaded seqNo latest.docId True Nothing <$> env.offlineStore.getCachedDocument uid latest.docId)
                        | otherwise -> pure ()
                    (Nothing, _) -> pure ()
                else do
                    modify $ \ s -> s
                        { openingDocumentId   = Just latest.docId
                        , autoOpeningDraftId  = Just latest.docId
                        , routing = s.routing
                            { openingHistoryMode  = Just HistoryReplace
                            , openingFromDeepLink = False
                            }
                        , mobilePane          = PaneEditor
                        }
                    withAuthedApi env (\ api -> DocumentsAct . DocumentLoaded seqNo latest.docId <$> getDocument api latest.docId)
    -- 最新 1 件以外にも未保存ドラフトが残っている場合 (既に別文書を開いている場合も含む)、
    -- オンラインであればバックグラウンドで存在確認を行い、404 だった複数件の孤立ドラフトも救出バナーへ提示する。
    probeRemainingStoredDrafts env seqNo (if canAutoOpen then fmap (.docId) mLatest else Nothing)

-- | オフラインストア読込完了後に初期文書オープンとオンライン未同期キュー消化を開始する。
postOfflineStoreLoaded :: ClientEnv -> SessionSeq -> Effect () () ClientState ClientAction
postOfflineStoreLoaded env seqNo = do
    modify (\ s -> s { offlineStoreLoading = False })
    stAfter <- get
    when stAfter.isServingOfflineCache $
        for_ (currentUserId stAfter) $ \ uid ->
            let cachedSummaries :: [DocumentSummary]
                cachedSummaries = filterOfflineSummariesForState uid stAfter
            in  modify $ \ s ->
                    let keepError :: Bool
                        keepError = case s.connectionStatus of
                            ConnError{} -> True
                            _           -> isStickyRouteError env.messages s.lastError
                    in  s
                            { documentSummaries = cachedSummaries
                            , totalDocuments    = length cachedSummaries
                            , lastError         = if null cachedSummaries || keepError then s.lastError else Nothing
                            }
    stMid <- get
    -- 起動ブートストラップ中は DraftsLoaded・CursorPositionsLoaded・DocViewModesLoaded と合流してから
    -- 初期文書オープン（ディープリンク優先）および同期を開始することで、
    -- ドラフト取り残し・カーソル未読込・表示モード未復元レースを構造的に防止する。
    when (not stMid.draftsLoading && not stMid.cursorPositionsLoading && not stMid.docViewModesLoading) $
        finalizeFullOfflineStoreConvergence env seqNo

-- | 全件オフラインストア 4 系統 (OfflineSummaries / Drafts / CursorPositions / DocViewModes) の合流完了処理。
-- どのストアが最後に到着しても決定的に完了フラグ更新・初期文書オープン（または残存ドラフト確認）・
-- 自動同期・保留中 Wiki リンク解決を一貫実行する (M73 Phase 1)。
finalizeFullOfflineStoreConvergence :: ClientEnv -> SessionSeq -> Effect () () ClientState ClientAction
finalizeFullOfflineStoreConvergence env seqNo = do
    modify $ \ s -> s
        { workspaceLoad = s.workspaceLoad
            { fullOfflineStoreLoading = False
            , fullOfflineStoreLoaded  = True
            , listDataLoaded          = s.workspaceLoad.listDataLoaded || s.isServingOfflineCache
            }
        }
    stAfter <- get
    if isNothing stAfter.selectedDocument
        then maybeOpenInitialDocument env seqNo
        else probeRemainingStoredDrafts env seqNo Nothing
    stFinal <- get
    when (stFinal.networkStatus == NetworkOnline && not (Map.null stFinal.pendingSaves)) $
        triggerSyncNext env
    resolvePendingWikiLinkAfterFullOfflineLoad env

-- | 全件オフラインストア読込完了後に、保留中の @[[文書タイトル]]@ リンク遷移があれば解決して開く (M73 Phase 1)。
-- 未保存変更がある場合は確認ダイアログ ('NavOpenDocument') を経由し、ビジー／モーダル表示中は安全に抑止する。
resolvePendingWikiLinkAfterFullOfflineLoad :: ClientEnv -> Effect () () ClientState ClientAction
resolvePendingWikiLinkAfterFullOfflineLoad env = do
    stFinal <- get
    for_ stFinal.workspaceLoad.pendingWikiLinkTitle $ \ rawTitle -> do
        modify (\ s -> s { workspaceLoad = s.workspaceLoad { pendingWikiLinkTitle = Nothing } })
        let isBlocked :: Bool
            isBlocked =
                isNothing (currentUserProfile stFinal)
                    || hasBlockingModalOpen stFinal
                    || isJust stFinal.savingDocument
                    || isJust stFinal.mutatingDocumentId
                    || isJust stFinal.restoringRevisionDoc
                    || stFinal.isCreatingDocument
                    || stFinal.isImportingDocument
                    || isJust stFinal.duplicatingDocId
                    || stFinal.bulkOrganize.isMutating
                    || stFinal.bulkTrash.isBulkTrashMutating
        unless isBlocked $
            case resolveWikiLinkTitleInState stFinal rawTitle of
                Just targetId
                    | fmap (.id) stFinal.selectedDocument == Just targetId -> do
                        modify $ \ s -> s
                            { openingDocumentId = Nothing
                            , routing           = s.routing { pendingDeepLinkDocId = Nothing }
                            , mobilePane        = PaneEditor
                            , lastError         = Nothing
                            }
                        syncBrowserUrl env HistoryPush (RouteDocument targetId)
                        refreshSelectedDocumentIfClean env
                    | isCurrentDocumentDirty stFinal ->
                        modify (\ s -> s { pendingNavigation = Just (NavOpenDocument targetId) })
                    | otherwise ->
                        executeNavigation env (NavOpenDocument targetId)
                Nothing ->
                    modify (setAutoDismissNotice (env.messages.editorToolsUi.backlinksUnresolvedNoticePrefix <> rawTitle))

-- | サーバ未同期のローカル新規文書 (@local-*@) を未同期キュー・キャッシュ・カーソル・目標文字数から完全削除する。
discardLocalUnsyncedDocument :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
discardLocalUnsyncedDocument env docId = do
    stBefore <- get
    let wasSelected :: Bool
        wasSelected = fmap (.id) stBefore.selectedDocument == Just docId
    modify $ \ s ->
        let remaining :: [DocumentSummary]
            remaining = filter (\ item -> item.id /= docId) s.documentSummaries

            removedCount :: Int
            removedCount = length s.documentSummaries - length remaining

            nextCachedSummaries :: Map DocumentId CachedDocumentSummary
            nextCachedSummaries = Map.delete docId s.cachedDocSummaries

            nextFoldersAndCounts :: ([FolderPath], FolderListResponse)
            nextFoldersAndCounts = case currentUserId s of
                Just uid | s.isServingOfflineCache || s.networkStatus == NetworkOffline || isNothing (currentAuthSession s) ->
                    let res :: FolderListResponse
                        res = collectFolderListFromSummaries uid s.filterState.status nextCachedSummaries
                    in  (res.folders, res)
                _ -> (s.availableFolders, s.folderCountsResponse)
            nextBulkSelected :: Set.Set DocumentId
            nextBulkSelected = Set.delete docId s.bulkOrganize.selectedDocIds
        in  (if wasSelected then clearDirtyFlags else id) s
                { documentSummaries    = remaining
                , totalDocuments       = max 0 (s.totalDocuments - removedCount)
                , availableFolders     = fst nextFoldersAndCounts
                , folderCountsResponse = snd nextFoldersAndCounts
                , bulkOrganize         = s.bulkOrganize
                    { selectedDocIds             = nextBulkSelected
                    , confirmBulkPermanentDelete = s.bulkOrganize.confirmBulkPermanentDelete && not (Set.null nextBulkSelected)
                    }
                , cachedDocuments      = Map.delete docId s.cachedDocuments
                , cachedDocSummaries   = nextCachedSummaries
                , pendingSaves             = Map.delete docId s.pendingSaves
                , syncConflicts            = Map.delete docId s.syncConflicts
                , failedOfflineWriteDocIds = Set.delete docId s.failedOfflineWriteDocIds
                , pendingSaveRollbacks     = Map.delete docId s.pendingSaveRollbacks
                , conflictWriteRollbacks   = Map.delete docId s.conflictWriteRollbacks
                , storedDrafts             = Map.delete docId s.storedDrafts
                , cursorPositions          = Map.delete docId s.cursorPositions
                , dirtyCursorDocIds        = Set.delete docId s.dirtyCursorDocIds
                , cursorTouchedInSession   = Set.delete docId s.cursorTouchedInSession
                , cursorNeedsStamp         = Set.delete docId s.cursorNeedsStamp
                , docViewModes             = Map.delete docId s.docViewModes
                , viewModeTouchedDocIds    = Set.delete docId s.viewModeTouchedDocIds
                , selectedDocument    = if wasSelected then Nothing else s.selectedDocument
                , draft               = if wasSelected then emptyEditorDraft else s.draft
                , draftSyncState      = if wasSelected then DraftSyncIdle else s.draftSyncState
                , editorStats         = if wasSelected then emptyEditorStats else s.editorStats
                , canUndo             = not wasSelected && s.canUndo
                , canRedo             = not wasSelected && s.canRedo
                , revisionHistory     = if wasSelected then resetRevisionHistory s.revisionHistory else s.revisionHistory
                , inspectorTab        = if wasSelected then Nothing else s.inspectorTab
                , restoredDraftDocId  = if s.restoredDraftDocId == Just docId then Nothing else s.restoredDraftDocId
                , staleDraftPrompt   = case s.staleDraftPrompt of
                    Just sd | sd.docId == docId -> Nothing
                    other                       -> other
                , mobilePane         = if wasSelected then PaneList else s.mobilePane
                , writingStats = s.writingStats { writingGoals       = Map.delete docId s.writingStats.writingGoals }
                , quickPalette = setRecentDocIds (removeMruItem docId s.quickPalette.recentDocIds) s.quickPalette
                , lastError          = Nothing
                }
                & setAutoDismissNotice env.messages.noticeLocalDocDiscarded
    when (Map.member docId stBefore.writingStats.writingGoals) $ do
        modify (\ s -> s { prefsSync = s.prefsSync { userPrefsMutationSeq = nextReqSeq s.prefsSync.userPrefsMutationSeq } })
        persistCurrentUserPrefs env
    for_ (currentUserId stBefore) $ \ uid ->
        io_ $ do
            env.offlineStore.deleteCachedDocument uid docId
            env.offlineStore.deletePendingSave uid docId
            env.offlineStore.deleteSyncConflict uid docId
            env.draftStorage.deleteStoredDraft uid docId
            env.offlineStore.deleteCursorPosition uid docId
            env.offlineStore.deleteDocViewMode uid docId
            env.offlineStore.clearPwaLastOpenedDoc (toText stBefore.routing.appBasePath) (Just uid) (Just docId)
            env.offlineStore.broadcastTabEvent (TabDocDeleted uid docId TabPermanentDelete)
    when wasSelected $ do
        resetEditorForDocumentLeave env
        syncBrowserUrl env HistoryReplace RouteHome

-- | 認証確立後に文書一覧・タグ・フォルダ・テンプレート・オフラインストア・ドラフト・設定・カーソル位置・容量を一括読み込みする。
-- サーバ側取得は @GET /api/workspace/bootstrap@ の単一リクエストへ集約する (M77 RF-API-04)。
loadAuthenticatedWorkspace :: ClientEnv -> Effect () () ClientState ClientAction
loadAuthenticatedWorkspace env = do
    st <- get
    case (currentAuthSession st, currentUserId st) of
        (Just _, Just uid) -> do
            let authSeq :: SessionSeq
                authSeq = st.authSessionSeq

                nextListSeq :: ReqSeq DocsListTag
                nextListSeq = nextReqSeq st.listRequestSeq

                nextTplSeq :: ReqSeq TemplatesFetchTag
                nextTplSeq = nextReqSeq st.templateModal.tplRequestSeq

                isOnline :: Bool
                isOnline = st.networkStatus == NetworkOnline

                sections :: Set.Set BootstrapSection
                sections
                    | isOnline  = allBootstrapSections
                    | otherwise = Set.fromList [BootstrapDocuments, BootstrapTags, BootstrapFolders]
            modify $ \ s -> s
                { listRequestSeq         = nextListSeq
                , isLoadingDocuments     = True
                , offlineStoreLoading    = True
                , draftsLoading          = True
                , cursorPositionsLoading = True
                , docViewModesLoading    = True
                , templateModal          =
                    if isOnline
                        then s.templateModal { tplLoading = True, tplRequestSeq = nextTplSeq }
                        else s.templateModal
                , prefsSync              = s.prefsSync
                    { prefsLocalLoading = True
                    , prefsSyncStatus   = if isOnline then PrefsSyncSyncing else s.prefsSync.prefsSyncStatus
                    }
                , workspaceLoad          = s.workspaceLoad
                    { workspaceBootstrapped    = True
                    , listDataRequested        = True
                    , tagsFoldersRequested     = True
                    , templatesRequested       = isOnline || s.workspaceLoad.templatesRequested
                    , fullOfflineStoreLoading  = True
                    , serverPrefsSyncRequested = isOnline || s.workspaceLoad.serverPrefsSyncRequested
                    , bgHydrationScheduled     = True
                    }
                }
            withAuthedApi env $ \ api -> do
                now <- env.getCurrentUtcTime
                LifecycleAct . WorkspaceBootstrapLoaded authSeq nextListSeq nextTplSeq uid st.filterState.status sections now
                    <$> fetchWorkspaceBootstrap api sections (Just st.filterState.status) Nothing
            io $ do
                eSummaries <- env.offlineStore.listCachedDocumentSummaries uid
                ePending   <- env.offlineStore.listPendingSaves uid
                OfflineSyncAct . OfflineSummariesLoaded authSeq eSummaries ePending <$> env.offlineStore.listSyncConflicts uid
            io (OfflineSyncAct . DraftsLoaded authSeq <$> env.draftStorage.listStoredDrafts uid)
            io (OfflineSyncAct . CursorPositionsLoaded authSeq uid <$> env.offlineStore.listCursorPositions uid)
            io (OfflineSyncAct . DocViewModesLoaded authSeq uid <$> env.offlineStore.listDocViewModes uid)
            io (PrefsSyncAct . UserExtensionPrefsLoaded authSeq st.prefsSync.userPrefsMutationSeq uid <$> env.offlineStore.loadUserExtensionPrefs uid)
            io (PrefsSyncAct . CachedTemplatesLoaded authSeq uid <$> env.offlineStore.loadCachedTemplates uid)
            io (PrefsSyncAct . RecentDocIdsLoaded authSeq uid <$> env.offlineStore.loadRecentDocIds uid)
        _ -> pure ()

-- | 未保存変更の確認を経た遷移要求 ('PendingNavigation') を実際の文書切替・作成・複製・ログアウト等へ実行する。
executeNavigation :: ClientEnv -> PendingNavigation -> Effect () () ClientState ClientAction
executeNavigation env nav = case nav of
    NavOpenDocument docId -> do
        modify (\ s -> s { routing = s.routing { pendingDeepLinkDocId = Nothing } })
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
                io_ (env.offlineStore.clearPwaLastOpenedDoc (toText stNav.routing.appBasePath) (Just uid) Nothing)
        modify $ \ s ->
            let base :: ClientState
                base = closeSettingsModalStateIfIdle (clearDirtyFlags s)
            in  base
                    { filterState          = setFilterStatus nextStatus base.filterState
                    , bulkOrganize         =
                        if base.bulkOrganize.isMutating
                            then emptyBulkOrganizeState { isMutating = True }
                            else emptyBulkOrganizeState
                    , openingDocumentId    = Nothing
                    , autoOpeningDraftId   = Nothing
                    , routing = base.routing
                        { openingHistoryMode   = Nothing
                        , openingFromDeepLink  = False
                        , pendingDeepLinkDocId = Nothing
                        }
                    , savedSearch = base.savedSearch { pendingSearchJump = Nothing }
                    , selectedDocument     = Nothing
                    , draft                = emptyEditorDraft
                    , draftSyncState       = DraftSyncIdle
                    , restoredDraftDocId   = Nothing
                    , staleDraftPrompt     = Nothing
                    , editorStats          = emptyEditorStats
                    , canUndo              = False
                    , canRedo              = False
                    , revisionHistory      = resetRevisionHistory base.revisionHistory
                    , inspectorTab         = Nothing
                    , quickPalette = base.quickPalette
                        { commandPaletteOpen  = False
                        , commandPaletteQuery = ""
                        }
                    , exportModalOpen      = False
                    , diffBeforeSave       = closeDiffBeforeSaveState base.diffBeforeSave
                    , mobilePane           = PaneList
                    }
            & clearAutoDismissNotice
        resetEditorForDocumentLeave env
        syncBrowserUrl env HistoryPush RouteHome
        reloadDocumentsForCurrentFilter env
        stAfterStatus <- get
        when (stAfterStatus.networkStatus == NetworkOnline && isJust (currentAuthSession stAfterStatus)) $ do
            reloadTagsAndFolders env
            when (nextStatus == StatusTrashed || nextStatus == StatusAll) $ do
                let seqNo :: SessionSeq
                    seqNo = stAfterStatus.authSessionSeq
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
            io_ (env.offlineStore.clearPwaLastOpenedDoc (toText stNav.routing.appBasePath) (Just uid) Nothing)
        modify $ \ s ->
            let resetDraft :: EditorDraft
                resetDraft = maybe emptyEditorDraft draftFromDocument s.selectedDocument
            in  clearAutoDismissNotice $ clearDirtyFlags s
                    { draft                = resetDraft
                    , draftSyncState       = DraftSyncIdle
                    , restoredDraftDocId   = Nothing
                    , staleDraftPrompt     = Nothing
                    , editorSyncVersion    = s.editorSyncVersion + 1
                    , editorStats          = computeTextStats (toText resetDraft.body)
                    , canUndo              = False
                    , canRedo              = False
                    , quickPalette = s.quickPalette
                        { commandPaletteOpen   = False
                        , commandPaletteQuery  = ""
                        }
                    , exportModalOpen      = False
                    , diffBeforeSave       = closeDiffBeforeSaveState s.diffBeforeSave
                    , routing = s.routing { pendingDeepLinkDocId = Nothing }
                    , savedSearch = s.savedSearch { pendingSearchJump    = Nothing }
                    , mobilePane           = PaneList
                    }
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
        case (currentAuthSession st, Map.lookup docId st.orphanedDrafts) of
            (Just session, Just sd)
                | not st.isCreatingDocument && not st.isImportingDocument ->
                    case buildRecoveryRequestFromStoredDraft sd of
                        Left vErr ->
                            modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                        Right createReq -> do
                            let fromTrash :: Bool
                                fromTrash = st.filterState.status == StatusTrashed
                            modify $ \ s -> s
                                { isCreatingDocument           = True
                                , pendingListReloadAfterCreate = fromTrash
                                , lastError                    = Nothing
                                , statusNotice                 = Nothing
                                }
                            withAuthedApi env (\ api -> OfflineSyncAct . OrphanDraftRecovered st.authSessionSeq sd.docId <$> createDocument api session.csrfToken createReq)
            _ -> pure ()
    NavApplyConflictLocal docId -> do
        st <- get
        case (currentAuthSession st, Map.lookup docId st.syncConflicts) of
            (Just _, Just conflict)
                | conflict.kind /= ConflictServerNotFound && conflict.kind /= ConflictInTrash ->
                    if st.networkStatus == NetworkOnline
                        then withAuthedApi env (\ api -> OfflineSyncAct . ConflictLocalApplyLoaded st.authSessionSeq docId <$> getDocument api docId)
                        else case fmap (.document) (Map.lookup docId st.cachedDocuments) of
                            Just cachedDoc
                                | isTrashed cachedDoc -> markConflictInTrash env docId conflict
                                | otherwise           -> applyConflictToEditor env cachedDoc conflict
                            Nothing ->
                                case st.selectedDocument of
                                    Just selDoc
                                        | selDoc.id == docId ->
                                            if isTrashed selDoc
                                                then markConflictInTrash env docId conflict
                                                else applyConflictToEditor env selDoc conflict
                                    _ -> pure ()
            _ -> pure ()
    NavRecoverConflictAsNew docId -> do
        st <- get
        case (currentAuthSession st, Map.lookup docId st.syncConflicts) of
            (Just session, Just conflict)
                | not st.isCreatingDocument && not st.isImportingDocument ->
                    case buildConflictRecoveryRequest env.messages.conflictTitleSuffix conflict of
                        Left vErr ->
                            modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                        Right createReq -> do
                            let fromTrash :: Bool
                                fromTrash = st.filterState.status == StatusTrashed
                            modify $ \ s -> s
                                { isCreatingDocument           = True
                                , pendingListReloadAfterCreate = fromTrash
                                , lastError                    = Nothing
                                , statusNotice                 = Nothing
                                }
                            withAuthedApi env (\ api -> OfflineSyncAct . ConflictRecoveredAsNew st.authSessionSeq docId <$> createDocument api session.csrfToken createReq)
            _ -> pure ()
    NavLogout ->
        executeLogout env
    NavPopStateRoute targetRoute -> do
        modify (\ s -> s { routing = s.routing { pendingDeepLinkDocId = Nothing } })
        case targetRoute of
            RouteHome -> do
                stNav <- get
                flushSelectedCursorPosition env
                for_ (currentUserId stNav) $ \ uid ->
                    io_ (env.offlineStore.clearPwaLastOpenedDoc (toText stNav.routing.appBasePath) (Just uid) Nothing)
                modify $ \ s -> (clearSelectedDocumentState s)
                    { openingDocumentId   = Nothing
                    , autoOpeningDraftId  = Nothing
                    , routing = (clearSelectedDocumentState s).routing
                        { openingHistoryMode  = Nothing
                        , openingFromDeepLink = False
                        }
                    , savedSearch = (clearSelectedDocumentState s).savedSearch { pendingSearchJump   = Nothing }
                    , mobilePane          = PaneList
                    }
                resetEditorForDocumentLeave env
                syncBrowserUrl env HistoryReplace RouteHome
                ensureSidebarWorkspaceLoaded env
            RouteDocument docId ->
                openDocumentWithMode env (Just HistoryReplace) True docId
            RouteShared tok -> do
                flushSelectedCursorPosition env
                resetEditorForDocumentLeave env
                enterPublicShareRoute env tok
                syncBrowserUrl env HistoryReplace (RouteShared tok)
    NavPopStateInvalidShared rawPath -> do
        flushSelectedCursorPosition env
        resetEditorForDocumentLeave env
        enterInvalidPublicShareRoute
        io_ (env.router.updateBrowserPath HistoryReplace rawPath)
  where
    executeCreateDocument :: ClientEnv -> Maybe FolderPath -> Effect () () ClientState ClientAction
    executeCreateDocument clientEnv mTargetFolder = do
        st <- get
        unless (isSwrPending st) $ case st.authState of
            AuthAuthenticated session
                | st.networkStatus == NetworkOnline -> do
                    let fromTrash :: Bool
                        fromTrash = st.filterState.status == StatusTrashed

                        baseReq :: CreateDocumentRequest
                        baseReq = buildCreateRequestFromFilter st.filterState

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
                    modify $ \ s -> s
                        { isCreatingDocument           = True
                        , pendingListReloadAfterCreate = fromTrash
                        , savedSearch = s.savedSearch { pendingSearchJump            = Nothing }
                        , bulkOrganize                 = s.bulkOrganize { pendingCreateFolder = mTargetFolder }
                        , lastError                    = Nothing
                        , statusNotice                 = Nothing
                        }
                    withAuthedApi clientEnv (\ api -> DocumentsAct . DocumentCreated st.authSessionSeq <$> createDocument api session.csrfToken initialReq)
                | otherwise ->
                    createLocalOfflineDocumentWithFolder clientEnv mTargetFolder
            AuthOfflineCached{} ->
                createLocalOfflineDocumentWithFolder clientEnv mTargetFolder
            _ -> pure ()
