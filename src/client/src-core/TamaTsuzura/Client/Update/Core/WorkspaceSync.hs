{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | ワークスペース再読込・フィルタ更新、設定／インスペクタタブ遷移、オフライン同期キュー制御、
-- および文書ファースト起動時の遅延オンデマンド読込と履歴・バックリンク取得ヘルパ。
module TamaTsuzura.Client.Update.Core.WorkspaceSync
    ( triggerRefreshWorkspace
    , refreshSelectedDocumentIfClean
    , reloadTagsAndFolders
    , reloadDocumentsForCurrentFilter
    , openOrSwitchSettingsTab
    , toggleSettingsTab
    , openOrToggleInspectorTab
    , scheduleReconnectProbeIfOnline
    , scheduleSyncBackoffRetry
    , triggerSyncNext
    , executeSyncNextItem
    , postOpenIdleHydrationDelayMs
    , ensureFullOfflineStoreLoaded
    , ensureDocumentsListLoaded
    , ensureTagsAndFoldersLoaded
    , ensureTemplatesLoaded
    , ensureSidebarWorkspaceLoaded
    , schedulePostOpenIdleHydration
    , loadDocLocalBootstrapWithFallback
    , checkProtectedLocalDataWithFallback
    , loadUserTemplatesFromServer
    , loadRevisionListForDocument
    , requestDocumentBacklinks
    ) where

import           Control.Monad                            (unless, when)
import           Control.Monad.State.Class                (get)
import           Data.Either                              (fromRight)
import           Data.Foldable                            (for_)
import           Data.List                                (find)
import           Data.Map.Strict                          (Map)
import qualified Data.Map.Strict                          as Map
import           Data.Maybe                               (isJust, isNothing)
import           Data.Set                                 (Set)
import qualified Data.Set                                 as Set
import           Data.Text                                (Text)
import qualified Data.Text                                as Txt
import           Miso                                     (Effect, io, modify, withSink)
import           TamaTsuzura.Client.Action
    ( AccountSettingsAction(..)
    , AuthAction(..)
    , ClientAction(..)
    , DocumentsAction(..)
    , LifecycleAction(..)
    , OfflineSyncAction(..)
    , PrefsSyncAction(..)
    , RevisionDiffAction(..)
    , TemplateAction(..)
    , VersionInfoAction(..)
    )
import           TamaTsuzura.Client.Api
    ( createDocumentWithIdempotencyKey
    , fetchActiveSessions
    , fetchHealth
    , fetchStorageUsage
    , fetchSystemVersion
    , fetchWorkspaceBootstrap
    , getDocument
    , getDocumentBacklinks
    , listDocumentRevisionsFiltered
    , listDocuments
    , listFoldersWithStatus
    , listTagsWithStatus
    , listTemplates
    , updateDocument
    )
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorage(..)
    , StoredDraft(..)
    )
import           TamaTsuzura.Client.FolderTree            (collectFolderListFromSummaries)
import           TamaTsuzura.Client.I18n                  (formatValidationError)
import           TamaTsuzura.Client.Ids
    ( BacklinksTag
    , DocRefreshTag
    , DocsListTag
    , ReqSeq
    , RevisionListTag
    , SessionSeq
    , SessionsFetchTag
    , SyncRetryTag
    , TemplatesFetchTag
    , VersionFetchTag
    , nextReqSeq
    )
import           TamaTsuzura.Client.OfflineSync
    ( CachedDocument(..)
    , DocumentCursorPosition(..)
    , DocumentLocalBootstrap(..)
    , DocumentViewMode(..)
    , LocalProtectedDataSummary(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , SyncConflict(..)
    , UserExtensionPrefs
    , buildSyncCreateRequest
    , buildSyncUpdateRequest
    , collectCachedTagCountsByStatus
    , collectCachedTagsByStatus
    , emptyDocumentLocalBootstrap
    , emptyLocalProtectedDataSummary
    , isLocalDocumentId
    , maxSyncRetryAttempts
    , nextPendingSyncSaveExcluding
    , syncRetryDelayMs
    )
import           TamaTsuzura.Client.State
    ( AccountSettingsState(..)
    , ActiveEditor(..)
    , AsyncData(..)
    , BacklinksData(..)
    , BacklinksState(..)
    , ClientEnv(..)
    , ClientState(..)
    , ConnectionStatus(..)
    , DeviceState(..)
    , EditorDraft(..)
    , FilterState(..)
    , InspectorTab(..)
    , PrefsSyncState(..)
    , QuickPaletteState(..)
    , RevisionHistoryState(..)
    , SavedSearchState(..)
    , ServerVersionLoadState(..)
    , SessionState(..)
    , SettingsTab(..)
    , SyncLockState(..)
    , SystemDiagnosticsClient(..)
    , TemplateModalState(..)
    , VersionInfoModalState(..)
    , WorkspaceAuthMode(..)
    , WorkspaceLoadState(..)
    , WorkspaceState(..)
    , activeDraftOrEmpty
    , asyncReadyMaybe
    , authModeSession
    , authModeUserId
    , authModeUserProfile
    , closeModalIf
    , closeOverflowMenusOnly
    , conflictMergeMaybe
    , emptyAccountSettingsState
    , isSettingsModal
    , isSyncLockAcquiring
    , isSyncLockHeld
    , modifyWorkspace
    , openSettingsModalTab
    , resetRevisionHistory
    , selectedDocumentMaybe
    , settingsModalTabMaybe
    , startAsyncLoad
    , withWorkspaceOr
    , workspaceMaybe
    , workspaceWithMode
    )
import           TamaTsuzura.Client.State.Helpers
    ( availableSettingsTabs
    , buildListQueryFromFilter
    , computeOfflineBacklinksForState
    , computeOfflineSearchMatchesForState
    , filterDraftsForOwner
    , filterOfflineSummariesForState
    , hasActiveFilters
    , hasBlockingModalOpen
    , isCurrentDocumentDirty
    , isDraftDirty
    , isEditorPaneVisible
    , isSettingsModalBusy
    , isSettingsTabOpen
    , isStickyRouteError
    , isSwrPending
    , shouldRenderListPane
    )
import           TamaTsuzura.Client.Update.Core.AuthGuard
    ( triggerRevalidateOfflineAuth
    , withAuthedApi
    )
import           TamaTsuzura.Client.Update.Core.Monad
    ( closeInspectorState
    , closeSettingsModalIfIdle
    , closeVersionInfoIfIdle
    , determineServerVersionState
    , modifyDeviceM
    , modifyWorkspaceM
    , modifyWorkspaceWithDeviceM
    , releaseSyncLockIfHeld
    )
import           TamaTsuzura.Common.Api
    ( BootstrapSection(..)
    , DocumentStatusFilter
    , FolderListResponse(..)
    , ListCursor
    , defaultDocumentSortOrder
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , UserId
    , UserProfile(..)
    )
import           TamaTsuzura.Common.DocLink               (BacklinksResponse(..))
import           TamaTsuzura.Common.Document
    ( Document
    , DocumentFormat(..)
    , DocumentId
    , DocumentSummary
    , Tag
    )
import           TamaTsuzura.Common.Quantity              (nonNegativeIntValue)
import           TamaTsuzura.Common.Search                (SearchMatchInfo)
import           TamaTsuzura.Common.Template              (DocumentTemplate)
import           TamaTsuzura.Common.Text                  (ToText(..))

-- | 文書一覧・タグ・フォルダおよびクリーンな選択文書をサーバから再取得する。
triggerRefreshWorkspace :: ClientEnv -> Effect () () ClientState ClientAction
triggerRefreshWorkspace env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws | isJust (authModeSession mode) -> case buildListQueryFromFilter ws.filterState of
            Left vErr ->
                modifyDeviceM (\ d -> d { lastError = Just (formatValidationError env.messages vErr) })
            Right listQuery -> do
                let authSeq :: SessionSeq
                    authSeq = st.device.authSessionSeq

                    nextSeq :: ReqSeq DocsListTag
                    nextSeq = nextReqSeq ws.listRequestSeq
                modifyWorkspaceWithDeviceM $ \ d w ->
                    ( d
                        { connectionStatus = ConnChecking
                        , lastError        = Nothing
                        }
                    , w
                        { listRequestSeq         = nextSeq
                        , syncRetryAttempt       = 0
                        , syncRetrySeq           = nextReqSeq w.syncRetrySeq
                        , isLoadingDocuments     = True
                        , isLoadingMoreDocuments = False
                        , workspaceLoad          = w.workspaceLoad
                            { listDataRequested    = True
                            , tagsFoldersRequested = True
                            , templatesRequested   = True
                            }
                        }
                    )
                io (AuthAct . HealthChecked <$> fetchHealth env.apiClient)
                withAuthedApi env (\ api -> DocumentsAct . DocumentsLoaded authSeq nextSeq <$> listDocuments api listQuery)
                withAuthedApi env (\ api -> DocumentsAct . TagsLoaded authSeq ws.filterState.status <$> listTagsWithStatus api ws.filterState.status)
                withAuthedApi env (\ api -> DocumentsAct . FoldersLoaded authSeq ws.filterState.status <$> listFoldersWithStatus api ws.filterState.status)
                loadUserTemplatesFromServer env
                refreshSelectedDocumentIfClean env
        _ -> pure ()

-- | オンラインかつ認証済みで、現在選択中の文書が未編集・未同期キューなしの場合に限り、
-- サーバから最新版を非破壊で再取得する。オフライン時やローカル未同期変更あり時は通信を行わず
-- ローカル保持中の内容をそのまま利用可能に保つ。
refreshSelectedDocumentIfClean :: ClientEnv -> Effect () () ClientState ClientAction
refreshSelectedDocumentIfClean env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws
            | isJust (authModeSession mode)
            , Just ed <- ws.activeEditor
            , st.device.networkStatus == NetworkOnline
                && not (isLocalDocumentId ed.selectedDoc.id)
                && not (Map.member ed.selectedDoc.id ws.pendingSaves)
                && not (isCurrentDocumentDirty st)
                && not (isDraftDirty ed.selectedDoc ed.draft)
                && not ed.hasPendingEditorBody
                && isNothing ws.openingDocumentId
                && isNothing ws.activeSave
                && isNothing ws.mutatingDocumentId
                && isNothing ws.restoringRevisionDoc
                && isNothing (conflictMergeMaybe st)
                && ws.syncingDocId /= Just ed.selectedDoc.id -> do
                let doc :: Document
                    doc = ed.selectedDoc

                    nextRefreshSeq :: ReqSeq DocRefreshTag
                    nextRefreshSeq = nextReqSeq ws.selectedRefreshSeq
                modifyWorkspaceM (\ w -> w { selectedRefreshSeq = nextRefreshSeq })
                withAuthedApi env (\ api -> DocumentsAct . SelectedDocumentRefreshed st.device.authSessionSeq nextRefreshSeq doc.id <$> getDocument api doc.id)
        _ -> pure ()

-- | 現在のステータスフィルタに合わせてタグ一覧とフォルダ一覧をサーバから再取得する。
reloadTagsAndFolders :: ClientEnv -> Effect () () ClientState ClientAction
reloadTagsAndFolders env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let targetStatus :: DocumentStatusFilter
            targetStatus = ws.filterState.status
        modifyWorkspaceM (\ w -> w { workspaceLoad = w.workspaceLoad { tagsFoldersRequested = True } })
        withAuthedApi env (\ api -> DocumentsAct . TagsLoaded st.device.authSessionSeq targetStatus <$> listTagsWithStatus api targetStatus)
        withAuthedApi env (\ api -> DocumentsAct . FoldersLoaded st.device.authSessionSeq targetStatus <$> listFoldersWithStatus api targetStatus)

-- | 現在のフィルタ・ソート条件で文書一覧を先頭ページから再取得する（オフライン時はキャッシュ検索へ切替）。
-- 再取得開始時に進行中の検索入力デバウンス世代を進めることで、他フィルタ操作直後の二重リロードを防ぐ。
reloadDocumentsForCurrentFilter :: ClientEnv -> Effect () () ClientState ClientAction
reloadDocumentsForCurrentFilter env = do
    modifyWorkspaceM (\ w -> w { listSearchDebounceSeq = nextReqSeq w.listSearchDebounceSeq })
    st <- get
    case st.session of
        SessionWorkspace mode ws ->
            let uid :: UserId
                uid = authModeUserId mode
            in  case authModeSession mode of
                    Nothing ->
                        applyLocalCachedList uid st ws
                    Just _
                        | st.device.networkStatus == NetworkOffline ->
                            applyLocalCachedList uid st ws
                        | otherwise -> case buildListQueryFromFilter ws.filterState of
                            Left vErr ->
                                modifyWorkspaceWithDeviceM $ \ d w ->
                                    ( d { lastError = Just (formatValidationError env.messages vErr) }
                                    , w { pendingNavAfterSave = Nothing, savedSearch = w.savedSearch { pendingSearchJump = Nothing } }
                                    )
                            Right listQuery -> do
                                let authSeq :: SessionSeq
                                    authSeq = st.device.authSessionSeq

                                    nextSeq :: ReqSeq DocsListTag
                                    nextSeq = nextReqSeq ws.listRequestSeq
                                modifyWorkspaceWithDeviceM $ \ d w ->
                                    ( d { lastError = if isStickyRouteError env.messages d.lastError then d.lastError else Nothing }
                                    , w
                                        { listRequestSeq         = nextSeq
                                        , documentsNextCursor    = Nothing
                                        , isLoadingDocuments     = True
                                        , isLoadingMoreDocuments = False
                                        , workspaceLoad          = w.workspaceLoad { listDataRequested = True }
                                        }
                                    )
                                withAuthedApi env (\ api -> DocumentsAct . DocumentsLoaded authSeq nextSeq <$> listDocuments api listQuery)
        _ -> pure ()
  where
    applyLocalCachedList :: UserId -> ClientState -> WorkspaceState -> Effect () () ClientState ClientAction
    applyLocalCachedList uid st ws = do
        let nextSeq :: ReqSeq DocsListTag
            nextSeq = nextReqSeq ws.listRequestSeq

            cachedSummaries :: [DocumentSummary]
            cachedSummaries = filterOfflineSummariesForState uid st

            cachedMatches :: Map DocumentId SearchMatchInfo
            cachedMatches = computeOfflineSearchMatchesForState uid st

            cachedTagCounts :: Map Tag Int
            cachedTagCounts = collectCachedTagCountsByStatus uid ws.filterState.status ws.cachedDocSummaries

            cachedTags :: [Tag]
            cachedTags = collectCachedTagsByStatus uid ws.filterState.status ws.cachedDocSummaries

            cachedFolderRes :: FolderListResponse
            cachedFolderRes = collectFolderListFromSummaries uid ws.filterState.status ws.cachedDocSummaries

            searchQuery :: Text
            searchQuery = Txt.strip ws.filterState.searchInput
        modifyWorkspaceWithDeviceM $ \ d w ->
            ( d { lastError = if isStickyRouteError env.messages d.lastError then d.lastError else Nothing }
            , w
                { listRequestSeq         = nextSeq
                , documentSummaries      = cachedSummaries
                , savedSearch            = w.savedSearch { listSearchMatches = cachedMatches }
                , totalDocuments         = length cachedSummaries
                , documentsNextCursor    = Nothing
                , availableTags          = cachedTags
                , availableTagCounts     = cachedTagCounts
                , availableFolders       = cachedFolderRes.folders
                , folderCountsResponse   = cachedFolderRes
                , isLoadingDocuments     = False
                , isLoadingMoreDocuments = False
                , isServingOfflineCache  = True
                }
            )
        unless (Txt.null searchQuery) $
            io (OfflineSyncAct . OfflineBodySearchFinished st.device.authSessionSeq nextSeq <$> env.offlineStore.searchCachedDocumentsWithMatches uid searchQuery)

-- | 統合設定モーダルを指定タブで開く、または開いているモーダル内でタブを切り替える (M78 RF-UI-01)。
-- タブ切替時に旧タブの一時状態（パスワード表示・二段階確認等）を安全にリセットし、
-- アカウント・同期タブやアプリ情報タブへの遷移時は必要なオンデマンド取得を自動発火する。
openOrSwitchSettingsTab :: ClientEnv -> SettingsTab -> Effect () () ClientState ClientAction
openOrSwitchSettingsTab env targetTab = do
    st <- get
    let allowed :: Bool
        allowed = targetTab `elem` availableSettingsTabs st

        blockedByOtherModal :: Bool
        blockedByOtherModal = isNothing (settingsModalTabMaybe st) && hasBlockingModalOpen st

        blockedByAccountGuard :: Bool
        blockedByAccountGuard =
            targetTab == SettingsTabAccount
                && (withWorkspaceOr True (.isLoggingOut) st || isSwrPending st)
    when (allowed && settingsModalTabMaybe st /= Just targetTab && not blockedByOtherModal && not blockedByAccountGuard && not (isSettingsModalBusy st)) $ do
        let leavingAccount :: Bool
            leavingAccount = settingsModalTabMaybe st == Just SettingsTabAccount && targetTab /= SettingsTabAccount

            leavingAbout :: Bool
            leavingAbout = settingsModalTabMaybe st == Just SettingsTabAbout && targetTab /= SettingsTabAbout
        when leavingAccount $
            modifyWorkspaceM $ \ ws -> ws
                { accountSettings = emptyAccountSettingsState
                    { sessionsFetchSeq = nextReqSeq ws.accountSettings.sessionsFetchSeq
                    }
                }
        when leavingAbout $
            modifyDeviceM (\ d -> d { versionInfo = closeVersionInfoIfIdle d.versionInfo })
        modify $ \ s ->
            let opened :: ClientState
                opened = openSettingsModalTab targetTab (closeOverflowMenusOnly s)
            in  modifyWorkspace
                    (\ ws -> ws
                        { zenModeActive   = targetTab /= SettingsTabExtensions && ws.zenModeActive
                        , revisionHistory =
                            if targetTab == SettingsTabExtensions
                                then resetRevisionHistory ws.revisionHistory
                                else ws.revisionHistory
                        }
                    )
                    opened
        case targetTab of
            SettingsTabAccount -> do
                stNow <- get
                for_ (workspaceWithMode stNow) $ \ (mode, ws) -> do
                    let userProf :: UserProfile
                        userProf = authModeUserProfile mode

                        seqNo :: SessionSeq
                        seqNo = stNow.device.authSessionSeq

                        nextFetchSeq :: ReqSeq SessionsFetchTag
                        nextFetchSeq = nextReqSeq ws.accountSettings.sessionsFetchSeq

                        uid :: UserId
                        uid = userProf.id

                        canFetchOnline :: Bool
                        canFetchOnline = isJust (authModeSession mode) && stNow.device.networkStatus == NetworkOnline
                    modifyWorkspaceM $ \ w -> w
                        { accountSettings = emptyAccountSettingsState
                            { accountDisplayNameInput = maybe "" toText userProf.displayName
                            , storageUsage            = if canFetchOnline then AsyncLoading Nothing else AsyncIdle
                            , activeSessions          = if canFetchOnline then AsyncLoading Nothing else AsyncIdle
                            , sessionsFetchSeq        = nextFetchSeq
                            , localCacheUsage         = AsyncLoading Nothing
                            , trashRetentionDraft     = w.trashRetentionDays
                            }
                        }
                    when canFetchOnline $ do
                        withAuthedApi env $ \ api -> do
                            now <- env.getCurrentUtcTime
                            AccountSettingsAct . StorageUsageLoaded seqNo now <$> fetchStorageUsage api
                        withAuthedApi env (fmap (AccountSettingsAct . ActiveSessionsLoaded seqNo nextFetchSeq) . fetchActiveSessions)
                    io (AccountSettingsAct . LocalCacheUsageLoaded seqNo <$> env.offlineStore.readLocalCacheUsage uid)
            SettingsTabAbout -> do
                stNow <- get
                let nextFetchSeq :: ReqSeq VersionFetchTag
                    nextFetchSeq = nextReqSeq stNow.device.versionInfo.fetchSeq

                    initialServerState :: ServerVersionLoadState
                    initialServerState = determineServerVersionState stNow

                    shouldFetchServer :: Bool
                    shouldFetchServer = initialServerState == ServerVersionLoading
                modifyDeviceM $ \ d -> d
                    { versionInfo = d.versionInfo
                        { serverState            = initialServerState
                        , runtimeDiagCopyOutcome = Nothing
                        , isCheckingSw           = False
                        , swCheckOutcome         = Nothing
                        , confirmingCacheRebuild = False
                        , isRebuildingCache      = False
                        , cacheRebuildOutcome    = Nothing
                        , fetchSeq               = nextFetchSeq
                        }
                    }
                io
                    ( (\ r1 r2 r3 -> VersionInfoAct (VersionDiagnosticsLoaded nextFetchSeq r1 r2 r3))
                        <$> env.diagnostics.readClientBuildInfo
                        <*> env.diagnostics.readServiceWorkerStatus
                        <*> env.diagnostics.readRuntimeDiagnostics
                    )
                when shouldFetchServer $
                    withAuthedApi env (fmap (VersionInfoAct . ServerVersionLoadedResult stNow.device.authSessionSeq nextFetchSeq) . fetchSystemVersion)
            _ -> pure ()

-- | 統合設定モーダルを指定タブでトグル開閉する（同一タブが開いていれば閉じ、別タブ／閉鎖中ならそのタブを開く）。
toggleSettingsTab :: ClientEnv -> SettingsTab -> Effect () () ClientState ClientAction
toggleSettingsTab env targetTab = do
    st <- get
    if settingsModalTabMaybe st == Just targetTab
        then closeSettingsModalIfIdle
        else openOrSwitchSettingsTab env targetTab

-- | 共通文書インスペクタドロワーを指定タブで開く／切り替える（@toggleIfSame == True@ で同一タブ再押下時に閉じる）。
openOrToggleInspectorTab :: ClientEnv -> InspectorTab -> Bool -> Effect () () ClientState ClientAction
openOrToggleInspectorTab env targetTab toggleIfSame = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let settingsAllowsInspector :: Bool
            settingsAllowsInspector =
                isNothing (settingsModalTabMaybe st)
                    || (targetTab == InspectorDiagnostics && isSettingsTabOpen SettingsTabExtensions st)

            blockedByOtherModal :: Bool
            blockedByOtherModal =
                isSettingsModalBusy st
                    || hasBlockingModalOpen (closeModalIf isSettingsModal st)

            canOpen :: Bool
            canOpen =
                isJust ws.activeEditor
                    && isEditorPaneVisible st
                    && not ws.revisionHistory.isOpen
                    && not blockedByOtherModal
                    && settingsAllowsInspector
                    && (not toggleIfSame || targetTab /= InspectorOutline || (activeDraftOrEmpty st).format == FormatMarkdown)
        when canOpen $
            if toggleIfSame && ws.inspectorTab == Just targetTab
                then modify (closeOverflowMenusOnly . closeInspectorState)
                else unless (not toggleIfSame && ws.inspectorTab == Just targetTab) $ do
                    when (isSettingsTabOpen SettingsTabExtensions st) closeSettingsModalIfIdle
                    modify $ \ s -> modifyWorkspace
                        (\ w -> w
                            { inspectorTab     = Just targetTab
                            , lastInspectorTab = targetTab
                            }
                        )
                        (closeOverflowMenusOnly s)
                    when (targetTab == InspectorOrganize) $ do
                        ensureTagsAndFoldersLoaded env
                        for_ (selectedDocumentMaybe st) $ \ doc -> do
                            stNow <- get
                            for_ (workspaceWithMode stNow) $ \ (modeNow, wsNow) -> do
                                let needsFetch :: Bool
                                    needsFetch =
                                        wsNow.backlinksState.backlinksDocId /= Just doc.id
                                            || (maybe False (.fromCache) (asyncReadyMaybe wsNow.backlinksState.backlinksData)
                                                    && stNow.device.networkStatus == NetworkOnline
                                                    && isJust (authModeSession modeNow)
                                                    && not (isLocalDocumentId doc.id))
                                when needsFetch (requestDocumentBacklinks env doc)

-- | 一時通信エラー時に 'NetworkOffline' へ遷移した後、ブラウザがオンライン (@navigator.onLine === true@) のまま
-- オフライン表示へ固着しないよう指数バックオフ付きの再接続ヘルスプローブを予約する。
-- ブラウザ自体がオフライン (@isBrowserOnline == False@) の場合は OS/ブラウザの @online@ イベント復帰を待つ。
scheduleReconnectProbeIfOnline :: ClientEnv -> Effect () () ClientState ClientAction
scheduleReconnectProbeIfOnline env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (ws.syncRetryAttempt < maxSyncRetryAttempts) $ do
            let nextAttempt :: Int
                nextAttempt = ws.syncRetryAttempt + 1

                nextSeq :: ReqSeq SyncRetryTag
                nextSeq = nextReqSeq ws.syncRetrySeq

                authSeq :: SessionSeq
                authSeq = st.device.authSessionSeq

                delayMillis :: Int
                delayMillis = syncRetryDelayMs nextAttempt
            modifyWorkspaceM $ \ w -> w
                { syncRetryAttempt = nextAttempt
                , syncRetrySeq     = nextSeq
                }
            withSink $ \ sink -> do
                browserOnline <- env.offlineStore.isBrowserOnline
                when browserOnline $ do
                    env.delayMs delayMillis
                    sink (OfflineSyncAct (SyncRetryTimerFired authSeq nextSeq nextAttempt))

-- | 5xx / 429 / 408 等の一時エラーで残存キューがすべてスキップされた場合に、
-- 指数バックオフ付きで自動再試行タイマーを予約する。
scheduleSyncBackoffRetry :: ClientEnv -> Effect () () ClientState ClientAction
scheduleSyncBackoffRetry env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (ws.syncRetryAttempt < maxSyncRetryAttempts) $ do
            let nextAttempt :: Int
                nextAttempt = ws.syncRetryAttempt + 1

                nextSeq :: ReqSeq SyncRetryTag
                nextSeq = nextReqSeq ws.syncRetrySeq

                authSeq :: SessionSeq
                authSeq = st.device.authSessionSeq

                delayMillis :: Int
                delayMillis = syncRetryDelayMs nextAttempt
            modifyWorkspaceM $ \ w -> w
                { syncRetryAttempt = nextAttempt
                , syncRetrySeq     = nextSeq
                }
            io $ do
                env.delayMs delayMillis
                pure (OfflineSyncAct (SyncRetryTimerFired authSeq nextSeq nextAttempt))

-- | オンラインかつ未同期キューに残りがある場合、タブ間ロック取得または次アイテム送信を開始する。
triggerSyncNext :: ClientEnv -> Effect () () ClientState ClientAction
triggerSyncNext env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws -> case authModeSession mode of
            Just session
                | st.device.networkStatus == NetworkOnline
                    && not ws.offlineStoreLoading
                    && not ws.draftsLoading
                    && not ws.cursorPositionsLoading
                    && not ws.docViewModesLoading
                    && isNothing ws.syncingDocId
                    && isNothing ws.activeSave ->
                    case nextPendingSyncSaveExcluding ws.syncSkippedDocIds ws.pendingSaves of
                        Nothing -> do
                            releaseSyncLockIfHeld env
                            unless (Map.null ws.pendingSaves) (scheduleSyncBackoffRetry env)
                        Just _
                            | isSyncLockHeld ws.syncLockState -> executeSyncNextItem env
                            | not (isSyncLockAcquiring ws.syncLockState) -> do
                                modifyWorkspaceM (\ w -> w { syncLockState = SyncLockAcquiring False })
                                io (OfflineSyncAct . SyncLockAcquired st.device.authSessionSeq <$> env.offlineStore.acquireSyncLock session.user.id)
                            | otherwise -> pure ()
            Nothing
                | ModeOffline{} <- mode, st.device.networkStatus == NetworkOnline ->
                    triggerRevalidateOfflineAuth env False
            _ -> releaseSyncLockIfHeld env
        _ -> pure ()

-- | 未同期保存キューから次の 1 件を取り出し、新規作成または更新 API リクエストを送信する。
executeSyncNextItem :: ClientEnv -> Effect () () ClientState ClientAction
executeSyncNextItem env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws
            | Just session <- authModeSession mode
            , st.device.networkStatus == NetworkOnline
                && not ws.offlineStoreLoading
                && not ws.draftsLoading
                && not ws.cursorPositionsLoading
                && not ws.docViewModesLoading
                && isNothing ws.syncingDocId
                && isNothing ws.activeSave ->
                case nextPendingSyncSaveExcluding ws.syncSkippedDocIds ws.pendingSaves of
                    Nothing -> releaseSyncLockIfHeld env
                    Just item -> do
                        modifyWorkspaceM $ \ w -> w
                            { syncingDocId = Just item.docId
                            , syncingItem  = Just item
                            }
                        if item.isLocalCreate || isLocalDocumentId item.docId
                            then withAuthedApi env (\ api -> OfflineSyncAct . SyncItemCompleted st.device.authSessionSeq item.docId <$> createDocumentWithIdempotencyKey api session.csrfToken (Just (toText item.docId)) (buildSyncCreateRequest item))
                            else withAuthedApi env (\ api -> OfflineSyncAct . SyncItemCompleted st.device.authSessionSeq item.docId <$> updateDocument api session.csrfToken item.docId (buildSyncUpdateRequest item))
        _ -> releaseSyncLockIfHeld env

-- | 文書ダイレクト起動完了後にアイドル補完を発火させるまでの猶予時間 (ミリ秒)。
-- 編集開始直後の初期クリティカルパスと競合させずに設定同期や軽量キュー確認を行うための遅延値。
postOpenIdleHydrationDelayMs :: Int
postOpenIdleHydrationDelayMs = 1500

-- | 全件オフラインストア (サマリ・ドラフト・未同期キュー・競合・カーソル・表示モード・ユーザー設定) が
-- 未読込であればオンデマンドで読み込みを開始する。
ensureFullOfflineStoreLoaded :: ClientEnv -> Effect () () ClientState ClientAction
ensureFullOfflineStoreLoaded env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when (ws.workspaceLoad.isDocumentFirstBoot
                && not ws.workspaceLoad.fullOfflineStoreLoaded
                && not ws.workspaceLoad.fullOfflineStoreLoading) $ do
            let uid :: UserId
                uid = authModeUserId mode

                authSeq :: SessionSeq
                authSeq = st.device.authSessionSeq

                needPrefs :: Bool
                needPrefs = not ws.prefsSync.prefsLocalLoaded && not ws.prefsSync.prefsLocalLoading
            modifyWorkspaceM $ \ w -> w
                { offlineStoreLoading    = True
                , draftsLoading          = True
                , cursorPositionsLoading = True
                , docViewModesLoading    = True
                , prefsSync              =
                    if needPrefs
                        then w.prefsSync { prefsLocalLoading = True }
                        else w.prefsSync
                , workspaceLoad          = w.workspaceLoad { fullOfflineStoreLoading = True }
                }
            io $ do
                eSummaries <- env.offlineStore.listCachedDocumentSummaries uid
                ePending   <- env.offlineStore.listPendingSaves uid
                OfflineSyncAct . OfflineSummariesLoaded authSeq eSummaries ePending <$> env.offlineStore.listSyncConflicts uid
            io (OfflineSyncAct . DraftsLoaded authSeq <$> env.draftStorage.listStoredDrafts uid)
            io (OfflineSyncAct . CursorPositionsLoaded authSeq uid <$> env.offlineStore.listCursorPositions uid)
            io (OfflineSyncAct . DocViewModesLoaded authSeq uid <$> env.offlineStore.listDocViewModes uid)
            when needPrefs $
                io (PrefsSyncAct . UserExtensionPrefsLoaded authSeq ws.prefsSync.userPrefsMutationSeq uid <$> env.offlineStore.loadUserExtensionPrefs uid)
            when (not ws.templateModal.serverLoaded && null ws.templates) $
                io (PrefsSyncAct . CachedTemplatesLoaded authSeq uid <$> env.offlineStore.loadCachedTemplates uid)
            unless ws.quickPalette.localRecentLoaded $
                io (PrefsSyncAct . RecentDocIdsLoaded authSeq uid <$> env.offlineStore.loadRecentDocIds uid)

-- | 文書一覧 ('documentSummaries') が未要求であればオンデマンドで取得を開始する。
ensureDocumentsListLoaded :: ClientEnv -> Effect () () ClientState ClientAction
ensureDocumentsListLoaded env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when (ws.workspaceLoad.isDocumentFirstBoot
                && not ws.workspaceLoad.listDataRequested
                && not ws.isLoadingDocuments) $
            case authModeSession mode of
                Just _ | st.device.networkStatus == NetworkOnline ->
                    reloadDocumentsForCurrentFilter env
                _ -> do
                    modifyWorkspaceM (\ w -> w { workspaceLoad = w.workspaceLoad { listDataRequested = True } })
                    if ws.workspaceLoad.fullOfflineStoreLoaded
                        then reloadDocumentsForCurrentFilter env
                        else ensureFullOfflineStoreLoaded env

-- | タグ・フォルダ一覧が未要求であればオンデマンドで取得を開始する。
ensureTagsAndFoldersLoaded :: ClientEnv -> Effect () () ClientState ClientAction
ensureTagsAndFoldersLoaded env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when (ws.workspaceLoad.isDocumentFirstBoot
                && not ws.workspaceLoad.tagsFoldersRequested) $
            case authModeSession mode of
                Just _ | st.device.networkStatus == NetworkOnline ->
                    reloadTagsAndFolders env
                _ -> do
                    modifyWorkspaceM (\ w -> w { workspaceLoad = w.workspaceLoad { tagsFoldersRequested = True } })
                    unless ws.workspaceLoad.fullOfflineStoreLoaded $
                        ensureFullOfflineStoreLoaded env

-- | 文書テンプレート一覧が未要求であればオンデマンドで取得を開始する。
-- スリム起動 (@deferredMeta = True@) でテンプレートキャッシュ読込を後回しにした場合でも、
-- オンライン・オフライン双方で未取得なら先に @cached_templates@ を補完して即時表示と通信失敗時のフォールバックを両立する (M83 P-BOOT-03)。
ensureTemplatesLoaded :: ClientEnv -> Effect () () ClientState ClientAction
ensureTemplatesLoaded env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when ws.workspaceLoad.isDocumentFirstBoot $ do
            when (not ws.templateModal.serverLoaded && null ws.templates) $ do
                let uid :: UserId
                    uid = authModeUserId mode
                io (PrefsSyncAct . CachedTemplatesLoaded st.device.authSessionSeq uid <$> env.offlineStore.loadCachedTemplates uid)
            when (isJust (authModeSession mode)
                    && st.device.networkStatus == NetworkOnline
                    && not ws.workspaceLoad.templatesRequested
                    && not ws.templateModal.loading) $
                loadUserTemplatesFromServer env

-- | サイドバー可視化時 (一覧画面遷移・PC サイドバー展開・Zen 解除・広幅リサイズ等) に
-- 未読込の文書一覧・タグ・フォルダをオンデマンドで取得開始する。
-- 文書一覧とタグ・フォルダの双方が未要求かつオンライン・既定絞込時は @GET /api/workspace/bootstrap@
-- で 1 リクエストへ集約し、CGI プロセス起動コストを削減する (M77 RF-API-04)。
ensureSidebarWorkspaceLoaded :: ClientEnv -> Effect () () ClientState ClientAction
ensureSidebarWorkspaceLoaded env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) -> do
        let canBatchBootstrap :: Bool
            canBatchBootstrap =
                ws.workspaceLoad.isDocumentFirstBoot
                    && isJust (authModeSession mode)
                    && st.device.networkStatus == NetworkOnline
                    && not ws.workspaceLoad.listDataRequested
                    && not ws.isLoadingDocuments
                    && not ws.workspaceLoad.tagsFoldersRequested
                    && not (hasActiveFilters ws.filterState)
                    && ws.filterState.sortOrder == defaultDocumentSortOrder
        if canBatchBootstrap
            then do
                let uid :: UserId
                    uid = authModeUserId mode

                    authSeq :: SessionSeq
                    authSeq = st.device.authSessionSeq

                    nextListSeq :: ReqSeq DocsListTag
                    nextListSeq = nextReqSeq ws.listRequestSeq

                    tplSeq :: ReqSeq TemplatesFetchTag
                    tplSeq = ws.templateModal.requestSeq

                    sections :: Set BootstrapSection
                    sections = Set.fromList [BootstrapDocuments, BootstrapTags, BootstrapFolders]
                modifyWorkspaceM $ \ w -> w
                    { listRequestSeq     = nextListSeq
                    , isLoadingDocuments = True
                    , workspaceLoad      = w.workspaceLoad
                        { listDataRequested    = True
                        , tagsFoldersRequested = True
                        }
                    }
                withAuthedApi env $ \ api -> do
                    now <- env.getCurrentUtcTime
                    LifecycleAct . WorkspaceBootstrapLoaded authSeq nextListSeq tplSeq uid ws.filterState.status sections now
                        <$> fetchWorkspaceBootstrap api sections (Just ws.filterState.status) Nothing
            else do
                ensureDocumentsListLoaded env
                ensureTagsAndFoldersLoaded env

-- | 対象文書が画面に表示・編集開始可能になった直後に、PC 2 ペイン展開時の一覧遅延取得と
-- バックグラウンドアイドル補完 (設定同期・軽量他文書未同期キュー確認) を予約する。
schedulePostOpenIdleHydration :: ClientEnv -> Effect () () ClientState ClientAction
schedulePostOpenIdleHydration env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when ws.workspaceLoad.isDocumentFirstBoot $ do
            when (shouldRenderListPane st) $
                ensureSidebarWorkspaceLoaded env
            stAfter <- get
            for_ (workspaceMaybe stAfter) $ \ wsAfter ->
                unless wsAfter.workspaceLoad.bgHydrationScheduled $ do
                    let seqNo :: SessionSeq
                        seqNo = stAfter.device.authSessionSeq
                    modifyWorkspaceM (\ w -> w { workspaceLoad = w.workspaceLoad { bgHydrationScheduled = True } })
                    io $ do
                        env.delayMs postOpenIdleHydrationDelayMs
                        pure (LifecycleAct (PostOpenIdleHydrationFired seqNo))

-- | 対象文書 1 件のローカル起動状態を取得する。
-- 本番 ('browserOfflineStore') では単一トランザクションの O(log N) ポイント読込を実行し、
-- 単一キーモック未指定 ('Nothing') の既存テストモックでは各リスト API から対象文書分を抽出する。
loadDocLocalBootstrapWithFallback ::
       ClientEnv
    -> UserId
    -> DocumentId
    -> IO (Either Text DocumentLocalBootstrap)
loadDocLocalBootstrapWithFallback env uid docId =
    case env.offlineStore.loadDocumentLocalBootstrap of
        Just fastLoader -> fastLoader uid docId
        Nothing -> do
            eCached    <- env.offlineStore.getCachedDocument uid docId
            ePending   <- env.offlineStore.listPendingSaves uid
            eConflicts <- env.offlineStore.listSyncConflicts uid
            eDrafts    <- env.draftStorage.listStoredDrafts uid
            eCursors   <- env.offlineStore.listCursorPositions uid
            eModes     <- env.offlineStore.listDocViewModes uid
            ePrefs     <- env.offlineStore.loadUserExtensionPrefs uid
            eTemplates <- env.offlineStore.loadCachedTemplates uid
            eRecent    <- env.offlineStore.loadRecentDocIds uid
            let mCached :: Maybe CachedDocument
                mCached = case eCached of
                    Right (Just c) | c.ownerId == uid -> Just c
                    _                                 -> Nothing

                mPending :: Maybe PendingSyncSave
                mPending = find (\ p -> p.ownerId == uid && p.docId == docId) (fromRight [] ePending)

                mConflict :: Maybe SyncConflict
                mConflict = find (\ c -> c.ownerId == uid && c.docId == docId) (fromRight [] eConflicts)

                mDraft :: Maybe StoredDraft
                mDraft = find (\ sd -> sd.docId == docId) (filterDraftsForOwner uid (fromRight [] eDrafts))

                mCursor :: Maybe DocumentCursorPosition
                mCursor = find (\ p -> p.ownerId == uid && p.docId == docId) (fromRight [] eCursors)

                mMode :: Maybe DocumentViewMode
                mMode = find (\ m -> m.ownerId == uid && m.docId == docId) (fromRight [] eModes)

                mPrefs :: Maybe UserExtensionPrefs
                mPrefs = fromRight Nothing ePrefs

                loadedTemplates :: [DocumentTemplate]
                loadedTemplates = fromRight [] eTemplates

                loadedRecent :: [DocumentId]
                loadedRecent = fromRight [] eRecent
            case eCached of
                Left errMsg -> pure (Left errMsg)
                Right _ -> pure $ Right emptyDocumentLocalBootstrap
                    { cachedDocument  = mCached
                    , storedDraft     = mDraft
                    , pendingSave     = mPending
                    , syncConflict    = mConflict
                    , cursorPosition  = mCursor
                    , docViewMode     = mMode
                    , userExtPrefs    = mPrefs
                    , cachedTemplates = loadedTemplates
                    , recentDocIds    = loadedRecent
                    }

-- | ユーザー所有の保護対象ローカルデータ件数 (ドラフト・未同期保存・競合) を軽量取得する。
-- 本番 ('browserOfflineStore') では IDB @count()@ による O(log N) 集計を実行し、
-- モック未指定 ('Nothing') のテストでは各リスト API から所有者一致件数を算出する。
checkProtectedLocalDataWithFallback ::
       ClientEnv
    -> UserId
    -> IO (Either Text LocalProtectedDataSummary)
checkProtectedLocalDataWithFallback env uid =
    case env.offlineStore.checkLocalProtectedData of
        Just fastCheck -> fastCheck uid
        Nothing -> do
            eDrafts    <- env.draftStorage.listStoredDrafts uid
            ePending   <- env.offlineStore.listPendingSaves uid
            eConflicts <- env.offlineStore.listSyncConflicts uid
            case (eDrafts, ePending, eConflicts) of
                (Left err, _, _) -> pure (Left err)
                (_, Left err, _) -> pure (Left err)
                (_, _, Left err) -> pure (Left err)
                (Right ds, Right ps, Right cs) ->
                    pure $ Right emptyLocalProtectedDataSummary
                        { draftCount       = length (filterDraftsForOwner uid ds)
                        , pendingSaveCount = length (filter (\ p -> p.ownerId == uid) ps)
                        , conflictCount    = length (filter (\ c -> c.ownerId == uid) cs)
                        }

-- | サーバから文書テンプレート一覧 (@GET /api/templates@) を取得する (M66 Phase 3)。
loadUserTemplatesFromServer :: ClientEnv -> Effect () () ClientState ClientAction
loadUserTemplatesFromServer env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws
            | isJust (authModeSession mode)
                && st.device.networkStatus == NetworkOnline
                && not ws.isLoggingOut -> do
                let authSeq :: SessionSeq
                    authSeq = st.device.authSessionSeq

                    nextTplSeq :: ReqSeq TemplatesFetchTag
                    nextTplSeq = nextReqSeq ws.templateModal.requestSeq
                modifyWorkspaceM $ \ w -> w
                    { templateModal = w.templateModal
                        { loading    = True
                        , requestSeq = nextTplSeq
                        }
                    , workspaceLoad = w.workspaceLoad { templatesRequested = True }
                    }
                withAuthedApi env (fmap (TemplateAct . TemplatesLoaded authSeq nextTplSeq) . listTemplates)
        _ -> pure ()

-- | 指定文書のリビジョン履歴一覧をサーバから取得する。
loadRevisionListForDocument :: ClientEnv -> DocumentId -> Bool -> Effect () () ClientState ClientAction
loadRevisionListForDocument env docId isAppend = do
    st <- get
    case st.session of
        SessionWorkspace mode ws | isJust (authModeSession mode) -> do
            let authSeq :: SessionSeq
                authSeq = st.device.authSessionSeq

                nextListSeq :: ReqSeq RevisionListTag
                nextListSeq = nextReqSeq ws.revisionHistory.listRequestSeq

                mCursor :: Maybe ListCursor
                mCursor =
                    if isAppend
                        then ws.revisionHistory.nextCursor
                        else Nothing

                namedOnlyFlag :: Bool
                namedOnlyFlag = ws.revisionHistory.namedOnly

                mQuery :: Maybe Text
                mQuery =
                    let trimmed :: Text
                        trimmed = Txt.strip ws.revisionHistory.appliedSearchQuery
                    in  if Txt.null trimmed then Nothing else Just trimmed
            modifyWorkspaceM $ \ w -> w
                { revisionHistory = w.revisionHistory
                    { documentId     = Just docId
                    , listRequestSeq = nextListSeq
                    , nextCursor     = if isAppend then w.revisionHistory.nextCursor else Nothing
                    , isLoadingList  = not isAppend
                    , isLoadingMore  = isAppend
                    }
                }
            withAuthedApi env (\ api -> RevisionDiffAct . RevisionListLoaded authSeq nextListSeq docId isAppend <$> listDocumentRevisionsFiltered api docId namedOnlyFlag mQuery Nothing Nothing mCursor)
        _ -> pure ()

-- | 指定文書へのバックリンク一覧をサーバ API (@GET /api/documents/{id}/backlinks@) または
-- オフラインキャッシュから取得／算出する (M67 Phase 3)。
requestDocumentBacklinks :: ClientEnv -> Document -> Effect () () ClientState ClientAction
requestDocumentBacklinks env doc = do
    st <- get
    case st.session of
        SessionWorkspace mode ws -> do
            let authSeq :: SessionSeq
                authSeq = st.device.authSessionSeq

                nextBlSeq :: ReqSeq BacklinksTag
                nextBlSeq = nextReqSeq ws.backlinksState.backlinksSeq
            case authModeSession mode of
                Just _ | st.device.networkStatus == NetworkOnline && not (isLocalDocumentId doc.id) -> do
                    modifyWorkspaceM $ \ w -> w
                        { backlinksState = w.backlinksState
                            { backlinksDocId = Just doc.id
                            , backlinksData  =
                                if w.backlinksState.backlinksDocId == Just doc.id
                                    then startAsyncLoad w.backlinksState.backlinksData
                                    else AsyncLoading Nothing
                            , backlinksSeq   = nextBlSeq
                            }
                        }
                    withAuthedApi env (\ api -> DocumentsAct . BacklinksLoaded authSeq nextBlSeq doc.id <$> getDocumentBacklinks api doc.id)
                _ ->
                    let resp :: BacklinksResponse
                        resp = computeOfflineBacklinksForState doc st
                    in  modifyWorkspaceM $ \ w -> w
                            { backlinksState = BacklinksState
                                { backlinksDocId = Just doc.id
                                , backlinksData  = AsyncReady BacklinksData
                                    { items         = resp.backlinks
                                    , returnedCount = nonNegativeIntValue resp.returnedCount
                                    , truncated     = resp.truncated
                                    , fromCache     = True
                                    }
                                , backlinksSeq   = nextBlSeq
                                }
                            }
        _ -> pure ()
