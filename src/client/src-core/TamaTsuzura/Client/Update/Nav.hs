{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.Update.Nav
    ( triggerSessionBootstrap
    , loadOfflineWorkspace
    , reconcileFailedDeepLinkRoute
    , openDocumentWithMode
    , maybeOpenInitialDocument
    , postOfflineStoreLoaded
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
import           Miso                            (Effect, io, io_, modify)
import           TamaTsuzura.Client.Api
    ( createDocument
    , fetchHealth
    , fetchStorageUsage
    , fetchUserCursorPositions
    , fetchUserPreferences
    , getCurrentUser
    , getDocument
    , listDocuments
    , listFoldersWithStatus
    , listTagsWithStatus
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
    ( UiMessages(..)
    , formatValidationError
    )
import           TamaTsuzura.Client.OfflineSync
    ( CachedDocument(..)
    , CachedDocumentSummary(..)
    , ConflictKind(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , SyncConflict(..)
    , TabDeleteKind(..)
    , TabSyncEvent(..)
    , buildConflictRecoveryRequest
    , isLocalDocumentId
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
    ( CreateDocumentRequest(..)
    , DocumentStatusFilter(..)
    , FolderListResponse(..)
    , defaultDocumentListQuery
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
    ( ClientAction(..)
    , AccountSettingsAction(..)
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
    , resetRevisionHistory
    , PrefsSyncStatus(..)
    , closeDiffBeforeSaveState
    , BulkOrganizeState(..)
    , emptyBulkOrganizeState
    , ClientState(..)
    , WritingStatsState(..)
    , PrefsSyncState(..)
    , RoutingState(..)
    , SavedSearchState(..)
    , QuickPaletteState(..)
    , ExtensionRuntimeState(..)
    )
import           TamaTsuzura.Client.State.Helpers
    ( draftFromDocument
    , buildRecoveryRequestFromStoredDraft
    , buildCreateRequestFromFilter
    , applyPendingSaveToDocument
    , touchCachedDoc
    , filterOfflineSummariesForState
    , isCurrentDocumentDirty
    , clearDirtyFlags
    , setAutoDismissNotice
    , setAutoDismissNoticeIfEmpty
    , clearAutoDismissNotice
    , setFilterStatus
    , clearSelectedDocumentState
    , isStickyRouteError
    )
import           TamaTsuzura.Client.Update.Core
    ( enterPublicShareRoute
    , syncBrowserUrl
    , currentAppRoute
    , enterInvalidPublicShareRoute
    , createLocalOfflineDocumentWithFolder
    , loadUserTemplatesFromServer
    , executeCreateFromTemplate
    , executeDuplicateDocument
    , executeForkFromRevision
    , executeSaveMergedAsNew
    , resetEditorForDocumentLeave
    , reloadTagsAndFolders
    , reloadDocumentsForCurrentFilter
    , withAuthedApi
    , executeLogout
    , markConflictInTrash
    , applyConflictToEditor
    , triggerSyncNext
    , syncEditorFromCurrentState
    , syncEditorForOpen
    )
import           TamaTsuzura.Client.Update.PrefsSync
    ( persistCurrentUserPrefs
    , flushSelectedCursorPosition
    )

-- | アプリ起動時のヘルスチェックおよび現在認証セッション取得 (@GET /api/auth/me@) を並列発行する。
triggerSessionBootstrap :: ClientEnv -> Effect () () ClientState ClientAction
triggerSessionBootstrap env = do
    st <- get
    let nextAuthSeq :: Int
        nextAuthSeq = st.authSessionSeq + 1
    modify $ \ s -> s
        { connectionStatus = ConnChecking
        , authState        = AuthChecking
        , authSessionSeq   = nextAuthSeq
        , lastError        = Nothing
        }
    io $ do
        online <- env.offlineStore.isBrowserOnline
        pure (NetworkStatusChanged (if online then NetworkOnline else NetworkOffline))
    io (HealthChecked <$> fetchHealth env.apiClient)
    io (AuthSessionChecked nextAuthSeq <$> getCurrentUser env.apiClient)

-- | オフライン起動時にキャッシュ済みサマリ・ドラフト・未同期キュー・カーソル位置・設定を IndexedDB から読み込む。
loadOfflineWorkspace :: ClientEnv -> Effect () () ClientState ClientAction
loadOfflineWorkspace env = do
    st <- get
    for_ (currentUserId st) $ \ uid -> do
        let authSeq :: Int
            authSeq = st.authSessionSeq
        modify (\ s -> s { offlineStoreLoading = True, draftsLoading = True, cursorPositionsLoading = True, docViewModesLoading = True, prefsSync = s.prefsSync { prefsLocalLoading = True } })
        io $ do
            eSummaries <- env.offlineStore.listCachedDocumentSummaries uid
            ePending   <- env.offlineStore.listPendingSaves uid
            OfflineSummariesLoaded authSeq eSummaries ePending <$> env.offlineStore.listSyncConflicts uid
        io (DraftsLoaded authSeq <$> env.draftStorage.listStoredDrafts uid)
        io (CursorPositionsLoaded authSeq uid <$> env.offlineStore.listCursorPositions uid)
        io (DocViewModesLoaded authSeq uid <$> env.offlineStore.listDocViewModes uid)
        io (UserExtensionPrefsLoaded authSeq st.prefsSync.userPrefsMutationSeq uid <$> env.offlineStore.loadUserExtensionPrefs uid)

probeRemainingStoredDrafts :: ClientEnv -> Int -> Maybe DocumentId -> Effect () () ClientState ClientAction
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
                withAuthedApi env (\ api -> StoredDraftProbed seqNo otherId <$> getDocument api otherId)

-- | 存在しない文書 ID 等へのディープリンク取得失敗時に、一覧ルートへフォールバックして URL とエディタを整合させる。
reconcileFailedDeepLinkRoute :: ClientEnv -> Effect () () ClientState ClientAction
reconcileFailedDeepLinkRoute env = do
    stNow <- get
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

-- | 指定文書をオンライン取得またはオフラインキャッシュ読込で開き、カーソル保存・URL 同期・CodeMirror 同期を行う。
openDocumentWithMode :: ClientEnv -> Maybe HistoryMode -> Bool -> DocumentId -> Effect () () ClientState ClientAction
openDocumentWithMode env mHistoryMode isDeepLink docId = do
    st <- get
    when (fmap (.id) st.selectedDocument /= Just docId) (flushSelectedCursorPosition env)
    when (isJust (currentUserProfile st)) $
        let mPending :: Maybe PendingSyncSave
            mPending = Map.lookup docId st.pendingSaves

            preferLocal :: Bool
            preferLocal =
                st.networkStatus == NetworkOffline
                    || isLocalDocumentId docId
                    || isNothing (currentAuthSession st)
                    || isJust mPending
        in  case (currentUserId st, Map.lookup docId st.cachedDocuments) of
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
                _ | preferLocal, Just uid <- currentUserId st -> do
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
                    io (CachedDocumentLoaded st.authSessionSeq docId False Nothing <$> env.offlineStore.getCachedDocument uid docId)
                _ -> when (isJust (currentAuthSession st)) $ do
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
                    withAuthedApi env (\ api -> DocumentLoaded st.authSessionSeq docId <$> getDocument api docId)

-- | 起動直後の初期ディープリンク文書または直近ドラフト文書の自動オープン条件を判定して実行する。
maybeOpenInitialDocument :: ClientEnv -> Int -> Effect () () ClientState ClientAction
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

maybeAutoOpenLatestDraft :: ClientEnv -> Int -> Effect () () ClientState ClientAction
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
                            io (CachedDocumentLoaded seqNo latest.docId True Nothing <$> env.offlineStore.getCachedDocument uid latest.docId)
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
                    withAuthedApi env (\ api -> DocumentLoaded seqNo latest.docId <$> getDocument api latest.docId)
    -- 最新 1 件以外にも未保存ドラフトが残っている場合 (既に別文書を開いている場合も含む)、
    -- オンラインであればバックグラウンドで存在確認を行い、404 だった複数件の孤立ドラフトも救出バナーへ提示する。
    probeRemainingStoredDrafts env seqNo (if canAutoOpen then fmap (.docId) mLatest else Nothing)

-- | オフラインストア読込完了後に初期文書オープンとオンライン未同期キュー消化を開始する。
postOfflineStoreLoaded :: ClientEnv -> Int -> Effect () () ClientState ClientAction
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
    when (not stMid.draftsLoading && not stMid.cursorPositionsLoading && not stMid.docViewModesLoading) $ do
        maybeOpenInitialDocument env seqNo
        stFinal <- get
        when (stFinal.networkStatus == NetworkOnline && not (Map.null stFinal.pendingSaves)) $
            triggerSyncNext env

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
                , extRuntime = s.extRuntime { extensionsPanelOpen = not wasSelected && s.extRuntime.extensionsPanelOpen }
                , restoredDraftDocId  = if s.restoredDraftDocId == Just docId then Nothing else s.restoredDraftDocId
                , staleDraftPrompt   = case s.staleDraftPrompt of
                    Just sd | sd.docId == docId -> Nothing
                    other                       -> other
                , mobilePane         = if wasSelected then PaneList else s.mobilePane
                , writingStats = s.writingStats { writingGoals       = Map.delete docId s.writingStats.writingGoals }
                , quickPalette = s.quickPalette { recentDocIds       = removeMruItem docId s.quickPalette.recentDocIds }
                , lastError          = Nothing
                }
                & setAutoDismissNotice env.messages.noticeLocalDocDiscarded
    when (Map.member docId stBefore.writingStats.writingGoals) $ do
        modify (\ s -> s { prefsSync = s.prefsSync { userPrefsMutationSeq = s.prefsSync.userPrefsMutationSeq + 1 } })
        persistCurrentUserPrefs env
    for_ (currentUserId stBefore) $ \ uid ->
        io_ $ do
            env.offlineStore.deleteCachedDocument uid docId
            env.offlineStore.deletePendingSave uid docId
            env.offlineStore.deleteSyncConflict uid docId
            env.draftStorage.deleteStoredDraft uid docId
            env.offlineStore.deleteCursorPosition uid docId
            env.offlineStore.deleteDocViewMode uid docId
            env.offlineStore.broadcastTabEvent (TabDocDeleted uid docId TabPermanentDelete)
    when wasSelected $ do
        resetEditorForDocumentLeave env
        syncBrowserUrl env HistoryReplace RouteHome

-- | 認証確立後に文書一覧・タグ・フォルダ・オフラインストア・ドラフト・設定・カーソル位置を一括読み込みする。
loadAuthenticatedWorkspace :: ClientEnv -> Effect () () ClientState ClientAction
loadAuthenticatedWorkspace env = do
    st <- get
    case currentAuthSession st of
        Nothing -> pure ()
        Just _ -> do
            let authSeq :: Int
                authSeq = st.authSessionSeq

                nextListSeq :: Int
                nextListSeq = st.listRequestSeq + 1
            modify $ \ s -> s
                { listRequestSeq         = nextListSeq
                , isLoadingDocuments     = True
                , offlineStoreLoading    = True
                , draftsLoading          = True
                , cursorPositionsLoading = True
                , docViewModesLoading    = True
                , prefsSync = s.prefsSync { prefsLocalLoading      = True }
                }
            withAuthedApi env (\ api -> DocumentsLoaded authSeq nextListSeq <$> listDocuments api defaultDocumentListQuery)
            withAuthedApi env (\ api -> TagsLoaded authSeq st.filterState.status <$> listTagsWithStatus api st.filterState.status)
            withAuthedApi env (\ api -> FoldersLoaded authSeq st.filterState.status <$> listFoldersWithStatus api st.filterState.status)
            loadUserTemplatesFromServer env
            for_ (currentUserId st) $ \ uid -> do
                io $ do
                    eSummaries <- env.offlineStore.listCachedDocumentSummaries uid
                    ePending   <- env.offlineStore.listPendingSaves uid
                    OfflineSummariesLoaded authSeq eSummaries ePending <$> env.offlineStore.listSyncConflicts uid
                io (DraftsLoaded authSeq <$> env.draftStorage.listStoredDrafts uid)
                io (CursorPositionsLoaded authSeq uid <$> env.offlineStore.listCursorPositions uid)
                io (DocViewModesLoaded authSeq uid <$> env.offlineStore.listDocViewModes uid)
                io (UserExtensionPrefsLoaded authSeq st.prefsSync.userPrefsMutationSeq uid <$> env.offlineStore.loadUserExtensionPrefs uid)
                when (st.networkStatus == NetworkOnline) $ do
                    modify (\ s -> s { prefsSync = s.prefsSync { prefsSyncStatus = PrefsSyncSyncing } })
                    withAuthedApi env (fmap (ServerUserPreferencesLoaded authSeq uid) . fetchUserPreferences)
                    withAuthedApi env (fmap (ServerCursorPositionsLoaded authSeq uid) . fetchUserCursorPositions)
                    withAuthedApi env $ \ api -> do
                        now <- env.getCurrentUtcTime
                        AccountSettingsAct . StorageUsageLoaded authSeq now <$> fetchStorageUsage api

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
        flushSelectedCursorPosition env
        modify $ \ s -> clearDirtyFlags s
            { filterState          = setFilterStatus nextStatus s.filterState
            , bulkOrganize         =
                if s.bulkOrganize.isMutating
                    then emptyBulkOrganizeState { isMutating = True }
                    else emptyBulkOrganizeState
            , openingDocumentId    = Nothing
            , autoOpeningDraftId   = Nothing
            , routing = s.routing
                { openingHistoryMode   = Nothing
                , openingFromDeepLink  = False
                , pendingDeepLinkDocId = Nothing
                }
            , savedSearch = s.savedSearch { pendingSearchJump    = Nothing }
            , selectedDocument     = Nothing
            , draft              = emptyEditorDraft
            , draftSyncState     = DraftSyncIdle
            , restoredDraftDocId = Nothing
            , staleDraftPrompt   = Nothing
            , editorStats        = emptyEditorStats
            , canUndo             = False
            , canRedo             = False
            , revisionHistory     = resetRevisionHistory s.revisionHistory
            , extRuntime = s.extRuntime { extensionsPanelOpen = False }
            , quickPalette = s.quickPalette
                { commandPaletteOpen  = False
                , commandPaletteQuery = ""
                }
            , exportModalOpen     = False
            , diffBeforeSave      = closeDiffBeforeSaveState s.diffBeforeSave
            , mobilePane          = PaneList
            }
            & clearAutoDismissNotice
        resetEditorForDocumentLeave env
        syncBrowserUrl env HistoryPush RouteHome
        reloadDocumentsForCurrentFilter env
        stAfterStatus <- get
        when (stAfterStatus.networkStatus == NetworkOnline && isJust (currentAuthSession stAfterStatus)) $ do
            reloadTagsAndFolders env
            when (nextStatus == StatusTrashed || nextStatus == StatusAll) $ do
                let seqNo :: Int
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
        flushSelectedCursorPosition env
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
    NavImportDocument ->
        io (ImportFilePicked <$> env.fileTransfer.pickImportFile)
    NavDropImport pickRes unsupNames ->
        io (pure (DropImportConfirmed pickRes unsupNames))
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
                            withAuthedApi env (\ api -> OrphanDraftRecovered st.authSessionSeq sd.docId <$> createDocument api session.csrfToken createReq)
            _ -> pure ()
    NavApplyConflictLocal docId -> do
        st <- get
        case (currentAuthSession st, Map.lookup docId st.syncConflicts) of
            (Just _, Just conflict)
                | conflict.kind /= ConflictServerNotFound && conflict.kind /= ConflictInTrash ->
                    if st.networkStatus == NetworkOnline
                        then withAuthedApi env (\ api -> ConflictLocalApplyLoaded st.authSessionSeq docId <$> getDocument api docId)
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
                            withAuthedApi env (\ api -> ConflictRecoveredAsNew st.authSessionSeq docId <$> createDocument api session.csrfToken createReq)
            _ -> pure ()
    NavLogout ->
        executeLogout env
    NavPopStateRoute targetRoute -> do
        modify (\ s -> s { routing = s.routing { pendingDeepLinkDocId = Nothing } })
        case targetRoute of
            RouteHome -> do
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
        case st.authState of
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
                    withAuthedApi clientEnv (\ api -> DocumentCreated st.authSessionSeq <$> createDocument api session.csrfToken initialReq)
                | otherwise ->
                    createLocalOfflineDocumentWithFolder clientEnv mTargetFolder
            AuthOfflineCached{} ->
                createLocalOfflineDocumentWithFolder clientEnv mTargetFolder
            _ -> pure ()
