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
    , syncEditorForOpen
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
    , requestPersistentStorageIfEligible
    , schedulePersistentStorageCheckAfterIdle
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
import           Data.Maybe                               (fromMaybe, isJust, isNothing)
import           Data.Set                                 (Set)
import qualified Data.Set                                 as Set
import           Data.Text                                (Text)
import qualified Data.Text                                as Txt
import           Miso                                     (Effect, io, io_, modify, withSink)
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
    ( ConditionalResponse(..)
    , createDocumentWithIdempotencyKey
    , fetchActiveSessions
    , fetchHealth
    , fetchStorageUsage
    , fetchSystemVersion
    , fetchWorkspaceBootstrap
    , getDocumentConditional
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
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    , EditorSyncPayload
    , LocalCursorContinuity(..)
    , computeTextStatsWithSelection
    )
import           TamaTsuzura.Client.FolderTree            (collectFolderListFromSummaries)
import           TamaTsuzura.Client.I18n                  (formatValidationError)
import           TamaTsuzura.Client.Ids
    ( BacklinksTag
    , DocRefreshTag
    , DocStorageUsageTag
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
    , EditorViewMode(..)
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
import qualified TamaTsuzura.Client.OfflineSync           as OS
    ( SessionDocUiState(..)
    , SessionSearchUiState(..)
    , SessionUiSnapshot(..)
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
    , SearchPanelState(..)
    , ServerVersionLoadState(..)
    , SessionState(..)
    , SettingsTab(..)
    , SyncLockState(..)
    , SystemDiagnosticsClient(..)
    , TemplateModalState(..)
    , VersionInfoModalState(..)
    , WorkspaceAuthMode(..)
    , WorkspaceLoadState(..)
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
    , activeDraftOrEmpty
    , asyncReadyMaybe
    , authModeIsSwrPending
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
    , mapActiveEditor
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
    , buildEditorSyncPayloadForOpen
    , buildEditorSyncPayloadForOpenWithResume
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
    , lookupClampedCursorRecord
    , shouldRenderListPane
    , syncPreviewSearchStatus
    )
import           TamaTsuzura.Client.Update.Core.AuthGuard
    ( triggerRevalidateOfflineAuth
    , withAuthedApi
    )
import           TamaTsuzura.Client.Update.Core.Monad
    ( applyPendingSearchJumpIfMatched
    , closeInspectorState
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
    ( Document(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentSummary
    , Tag
    , isTrashed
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
        SessionWorkspace mode ws | isJust (authModeSession mode) -> case buildListQueryFromFilter ws.list.filterState of
            Left vErr ->
                modifyDeviceM (\ d -> d { lastError = Just (formatValidationError env.messages vErr) })
            Right listQuery -> do
                let authSeq :: SessionSeq
                    authSeq = st.device.authSessionSeq

                    nextSeq :: ReqSeq DocsListTag
                    nextSeq = nextReqSeq ws.list.listRequestSeq
                modifyWorkspaceWithDeviceM $ \ d w ->
                    ( d
                        { connectionStatus = ConnChecking
                        , lastError        = Nothing
                        }
                    , w
                        { list    = w.list
                            { listRequestSeq         = nextSeq
                            , isLoadingDocuments     = True
                            , isLoadingMoreDocuments = False
                            }
                        , sync    = w.sync
                            { syncRetryAttempt = 0
                            , syncRetrySeq     = nextReqSeq w.sync.syncRetrySeq
                            }
                        , account = w.account
                            { workspaceLoad = w.account.workspaceLoad
                            { listDataRequested    = True
                            , tagsFoldersRequested = True
                            , templatesRequested   = True
                            }
                            }
                        }
                    )
                io (AuthAct . HealthChecked <$> fetchHealth env.apiClient)
                withAuthedApi env (\ api -> DocumentsAct . DocumentsLoaded authSeq nextSeq <$> listDocuments api listQuery)
                withAuthedApi env (\ api -> DocumentsAct . TagsLoaded authSeq ws.list.filterState.status <$> listTagsWithStatus api ws.list.filterState.status)
                withAuthedApi env (\ api -> DocumentsAct . FoldersLoaded authSeq ws.list.filterState.status <$> listFoldersWithStatus api ws.list.filterState.status)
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
            , Just ed <- ws.editor.activeEditor
            , st.device.networkStatus == NetworkOnline
                && not (isLocalDocumentId ed.selectedDoc.id)
                && not (Map.member ed.selectedDoc.id ws.sync.pendingSaves)
                && not (isCurrentDocumentDirty st)
                && not (isDraftDirty ed.selectedDoc ed.draft)
                && not ed.hasPendingEditorBody
                && isNothing ws.editor.openingDocumentId
                && isNothing ws.editor.activeSave
                && isNothing ws.editor.mutatingDocumentId
                && isNothing ws.editor.restoringRevisionDoc
                && isNothing (conflictMergeMaybe st)
                && ws.sync.syncingDocId /= Just ed.selectedDoc.id -> do
                let doc :: Document
                    doc = ed.selectedDoc

                    authSeq :: SessionSeq
                    authSeq = st.device.authSessionSeq

                    nextRefreshSeq :: ReqSeq DocRefreshTag
                    nextRefreshSeq = nextReqSeq ws.editor.selectedRefreshSeq
                modifyWorkspaceM (\ w -> w { editor = w.editor { selectedRefreshSeq = nextRefreshSeq } })
                withAuthedApi env $ \ api -> do
                    eCond <- getDocumentConditional api doc.summary
                    pure $ case eCond of
                        Right ConditionalNotModified ->
                            LifecycleAct (SelectedDocumentNotModified authSeq nextRefreshSeq doc.id)
                        Right (ConditionalModified freshDoc _) ->
                            DocumentsAct (SelectedDocumentRefreshed authSeq nextRefreshSeq doc.id (Right freshDoc))
                        Left err ->
                            DocumentsAct (SelectedDocumentRefreshed authSeq nextRefreshSeq doc.id (Left err))
        _ -> pure ()

-- | 現在のステータスフィルタに合わせてタグ一覧とフォルダ一覧をサーバから再取得する。
reloadTagsAndFolders :: ClientEnv -> Effect () () ClientState ClientAction
reloadTagsAndFolders env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let targetStatus :: DocumentStatusFilter
            targetStatus = ws.list.filterState.status
        modifyWorkspaceM (\ w -> w { account = w.account { workspaceLoad = w.account.workspaceLoad { tagsFoldersRequested = True } } })
        withAuthedApi env (\ api -> DocumentsAct . TagsLoaded st.device.authSessionSeq targetStatus <$> listTagsWithStatus api targetStatus)
        withAuthedApi env (\ api -> DocumentsAct . FoldersLoaded st.device.authSessionSeq targetStatus <$> listFoldersWithStatus api targetStatus)

-- | 現在のフィルタ・ソート条件で文書一覧を先頭ページから再取得する（オフライン時はキャッシュ検索へ切替）。
-- 再取得開始時に進行中の検索入力デバウンス世代を進めることで、他フィルタ操作直後の二重リロードを防ぐ。
reloadDocumentsForCurrentFilter :: ClientEnv -> Effect () () ClientState ClientAction
reloadDocumentsForCurrentFilter env = do
    modifyWorkspaceM $ \ w -> w
        { list    = w.list { listSearchDebounceSeq = nextReqSeq w.list.listSearchDebounceSeq }
        , account = w.account { workspaceLoad = w.account.workspaceLoad { pendingListScrollRestore = Nothing } }
        }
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
                        | otherwise -> case buildListQueryFromFilter ws.list.filterState of
                            Left vErr ->
                                modifyWorkspaceWithDeviceM $ \ d w ->
                                    ( d { lastError = Just (formatValidationError env.messages vErr) }
                                    , w
                                        { organize = w.organize { savedSearch = w.organize.savedSearch { pendingSearchJump = Nothing } }
                                        , ui       = w.ui { pendingNavAfterSave = Nothing }
                                        }
                                    )
                            Right listQuery -> do
                                let authSeq :: SessionSeq
                                    authSeq = st.device.authSessionSeq

                                    nextSeq :: ReqSeq DocsListTag
                                    nextSeq = nextReqSeq ws.list.listRequestSeq
                                modifyWorkspaceWithDeviceM $ \ d w ->
                                    ( d { lastError = if isStickyRouteError env.messages d.lastError then d.lastError else Nothing }
                                    , w
                                        { list    = w.list
                                            { listRequestSeq         = nextSeq
                                            , documentsNextCursor    = Nothing
                                            , isLoadingDocuments     = True
                                            , isLoadingMoreDocuments = False
                                            }
                                        , account = w.account { workspaceLoad = w.account.workspaceLoad { listDataRequested = True } }
                                        }
                                    )
                                withAuthedApi env (\ api -> DocumentsAct . DocumentsLoaded authSeq nextSeq <$> listDocuments api listQuery)
        _ -> pure ()
  where
    applyLocalCachedList :: UserId -> ClientState -> WorkspaceState -> Effect () () ClientState ClientAction
    applyLocalCachedList uid st ws = do
        let nextSeq :: ReqSeq DocsListTag
            nextSeq = nextReqSeq ws.list.listRequestSeq

            cachedSummaries :: [DocumentSummary]
            cachedSummaries = filterOfflineSummariesForState uid st

            cachedMatches :: Map DocumentId SearchMatchInfo
            cachedMatches = computeOfflineSearchMatchesForState uid st

            cachedTagCounts :: Map Tag Int
            cachedTagCounts = collectCachedTagCountsByStatus uid ws.list.filterState.status ws.cache.cachedDocSummaries

            cachedTags :: [Tag]
            cachedTags = collectCachedTagsByStatus uid ws.list.filterState.status ws.cache.cachedDocSummaries

            cachedFolderRes :: FolderListResponse
            cachedFolderRes = collectFolderListFromSummaries uid ws.list.filterState.status ws.cache.cachedDocSummaries

            searchQuery :: Text
            searchQuery = Txt.strip ws.list.filterState.searchInput
        modifyWorkspaceWithDeviceM $ \ d w ->
            ( d { lastError = if isStickyRouteError env.messages d.lastError then d.lastError else Nothing }
            , w
                { list     = w.list
                    { listRequestSeq         = nextSeq
                    , documentSummaries      = cachedSummaries
                    , totalDocuments         = length cachedSummaries
                    , documentsNextCursor    = Nothing
                    , isLoadingDocuments     = False
                    , isLoadingMoreDocuments = False
                    }
                , organize = w.organize
                    { savedSearch          = w.organize.savedSearch { listSearchMatches = cachedMatches }
                    , availableTags        = cachedTags
                    , availableTagCounts   = cachedTagCounts
                    , availableFolders     = cachedFolderRes.folders
                    , folderCountsResponse = cachedFolderRes
                    }
                , cache    = w.cache { isServingOfflineCache = True }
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
                && (withWorkspaceOr True (.ui.isLoggingOut) st || isSwrPending st)
    when (allowed && settingsModalTabMaybe st /= Just targetTab && not blockedByOtherModal && not blockedByAccountGuard && not (isSettingsModalBusy st)) $ do
        let leavingAccount :: Bool
            leavingAccount = settingsModalTabMaybe st == Just SettingsTabAccount && targetTab /= SettingsTabAccount

            leavingAbout :: Bool
            leavingAbout = settingsModalTabMaybe st == Just SettingsTabAbout && targetTab /= SettingsTabAbout
        when leavingAccount $
            modifyWorkspaceM $ \ ws -> ws
                { account = ws.account
                    { accountSettings = emptyAccountSettingsState
                    { sessionsFetchSeq        = nextReqSeq ws.account.accountSettings.sessionsFetchSeq
                    , docStorageUsageFetchSeq = nextReqSeq ws.account.accountSettings.docStorageUsageFetchSeq
                    }
                    }
                }
        when leavingAbout $
            modifyDeviceM (\ d -> d { versionInfo = closeVersionInfoIfIdle d.versionInfo })
        modify $ \ s ->
            let opened :: ClientState
                opened = openSettingsModalTab targetTab (closeOverflowMenusOnly s)
            in  modifyWorkspace
                    (\ ws -> ws
                        { ui    = ws.ui { zenModeActive = targetTab /= SettingsTabExtensions && ws.ui.zenModeActive }
                        , tools = ws.tools
                            { revisionHistory = if targetTab == SettingsTabExtensions
                                then resetRevisionHistory ws.tools.revisionHistory
                                else ws.tools.revisionHistory
                            }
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
                        nextFetchSeq = nextReqSeq ws.account.accountSettings.sessionsFetchSeq

                        nextDocUsageSeq :: ReqSeq DocStorageUsageTag
                        nextDocUsageSeq = nextReqSeq ws.account.accountSettings.docStorageUsageFetchSeq

                        uid :: UserId
                        uid = userProf.id

                        canFetchOnline :: Bool
                        canFetchOnline = isJust (authModeSession mode) && stNow.device.networkStatus == NetworkOnline
                    modifyWorkspaceM $ \ w -> w
                        { account = w.account
                            { accountSettings = emptyAccountSettingsState
                            { accountDisplayNameInput = maybe "" toText userProf.displayName
                            , storageUsage            = if canFetchOnline then AsyncLoading Nothing else AsyncIdle
                            , docStorageUsageFetchSeq = nextDocUsageSeq
                            , activeSessions          = if canFetchOnline then AsyncLoading Nothing else AsyncIdle
                            , sessionsFetchSeq        = nextFetchSeq
                            , localCacheUsage         = AsyncLoading Nothing
                            , trashRetentionDraft     = w.account.trashRetentionDays
                            }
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
                isJust ws.editor.activeEditor
                    && isEditorPaneVisible st
                    && not ws.tools.revisionHistory.isOpen
                    && not blockedByOtherModal
                    && settingsAllowsInspector
                    && (not toggleIfSame || targetTab /= InspectorOutline || (activeDraftOrEmpty st).format == FormatMarkdown)
        when canOpen $
            if toggleIfSame && ws.ui.inspectorTab == Just targetTab
                then modify (closeOverflowMenusOnly . closeInspectorState)
                else unless (not toggleIfSame && ws.ui.inspectorTab == Just targetTab) $ do
                    when (isSettingsTabOpen SettingsTabExtensions st) closeSettingsModalIfIdle
                    modify $ \ s -> modifyWorkspace
                        (\ w -> w
                            { ui = w.ui
                                { inspectorTab     = Just targetTab
                                , lastInspectorTab = targetTab
                                }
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
                                        wsNow.drafts.backlinksState.backlinksDocId /= Just doc.id
                                            || (maybe False (.fromCache) (asyncReadyMaybe wsNow.drafts.backlinksState.backlinksData)
                                                    && stNow.device.networkStatus == NetworkOnline
                                                    && isJust (authModeSession modeNow)
                                                    && not (isLocalDocumentId doc.id))
                                when needsFetch (requestDocumentBacklinks env doc)

-- | 文書オープン時に保存済みカーソル・選択範囲・スクロール・折りたたみ位置および
-- セッション初回オープン時の検索パネル／インスペクタ状態・破棄復帰 UX ('P-STATE-03'〜'P-STATE-05') を復元しつつ
-- CodeMirror エディタを同期する。
syncEditorForOpen :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
syncEditorForOpen env shouldResetHistory = do
    st0 <- get
    (resumeHighlight, showResumeChip, mRestoredOrgDoc) <- case st0.session of
        SessionWorkspace mode ws
            | ws.account.workspaceLoad.initialDocUiRestorePending
            , Just ed <- ws.editor.activeEditor -> do
                let uid :: UserId
                    uid = authModeUserId mode

                    doc :: Document
                    doc = ed.selectedDoc

                    mDocUi :: Maybe OS.SessionDocUiState
                    mDocUi = do
                        snap <- st0.device.bootSessionUi
                        if snap.ownerId == uid
                            then Map.lookup doc.id snap.docs
                            else Nothing

                    allowSearchRestore :: Bool
                    allowSearchRestore = isNothing ws.organize.savedSearch.pendingSearchJump

                    restoredInspector :: Maybe InspectorTab
                    restoredInspector = case mDocUi >>= (.inspectorTab) of
                        Just tab
                            | isNothing ws.ui.activeModal
                                && not ws.tools.revisionHistory.isOpen
                                && (tab /= InspectorOutline || ed.draft.format == FormatMarkdown) ->
                                Just tab
                        _ -> Nothing

                    wasDiscarded :: Bool
                    wasDiscarded = st0.device.wasPageDiscarded

                    shouldShowChip :: Bool
                    shouldShowChip =
                        wasDiscarded
                            && maybe False (.wasEditorFocused) mDocUi
                            && not (isTrashed doc)
                modify $ \ s ->
                    let updated :: ClientState
                        updated = modifyWorkspace
                            (\ w ->
                                let nextSearch :: SearchPanelState
                                    nextSearch = case mDocUi of
                                        Just docUi | allowSearchRestore ->
                                            let sp :: OS.SessionSearchUiState
                                                sp = docUi.searchPanel

                                                allowReplace :: Bool
                                                allowReplace = not (isTrashed doc) && w.editor.editorViewMode /= ModePreview
                                            in  w.editor.searchPanel
                                                { isOpen        = sp.isOpen
                                                , showReplace   = sp.showReplace && allowReplace
                                                , query         = sp.query
                                                , replacement   = sp.replacement
                                                , caseSensitive = sp.caseSensitive
                                                , wholeWord     = sp.wholeWord
                                                , useRegex      = sp.useRegex
                                                , regexError    = Nothing
                                                }
                                        _ -> w.editor.searchPanel

                                    nextUi :: WsUiState
                                    nextUi = case restoredInspector of
                                        Just tab -> w.ui
                                            { inspectorTab     = Just tab
                                            , lastInspectorTab = tab
                                            }
                                        Nothing -> w.ui
                                in  w
                                    { editor  = w.editor { searchPanel = nextSearch }
                                    , ui      = nextUi
                                    , account = w.account
                                        { workspaceLoad = w.account.workspaceLoad { initialDocUiRestorePending = False }
                                        }
                                    }
                            )
                            s
                    in  if withWorkspaceOr False (\ w -> w.editor.editorViewMode == ModePreview && w.editor.searchPanel.isOpen) updated
                            then syncPreviewSearchStatus Nothing updated
                            else updated
                let mOrgDoc :: Maybe Document
                    mOrgDoc =
                        if restoredInspector == Just InspectorOrganize && not (authModeIsSwrPending mode)
                            then Just doc
                            else Nothing
                pure (wasDiscarded, shouldShowChip, mOrgDoc)
        _ ->
            pure (False, False, Nothing)
    modify $ \ s -> case workspaceMaybe s >>= (.editor.activeEditor) of
        Nothing -> s
        Just ed ->
            let bodyText :: Text
                bodyText = toText ed.draft.body
            in  case lookupClampedCursorRecord ed.selectedDoc.id bodyText s of
                    Nothing -> s
                    Just cp ->
                        let headOff :: Int
                            headOff = cp.cursorOffset

                            anchorOff :: Int
                            anchorOff = fromMaybe headOff cp.continuity.selectionAnchor
                        in  mapActiveEditor
                                (\ curEd -> curEd
                                    { editorStats = computeTextStatsWithSelection bodyText anchorOff headOff
                                    }
                                )
                                s
    st <- get
    when (withWorkspaceOr False (\ ws -> ws.editor.editorViewMode == ModePreview) st) $
        io_ (env.sendEditorCmd CmdClearSearch)
    let mPayload :: Maybe EditorSyncPayload
        mPayload =
            if resumeHighlight || showResumeChip
                then buildEditorSyncPayloadForOpenWithResume env.messages shouldResetHistory resumeHighlight showResumeChip st
                else buildEditorSyncPayloadForOpen env.messages shouldResetHistory st
    for_ mPayload (io_ . env.sendEditorCmd . CmdSyncDocument)
    applyPendingSearchJumpIfMatched env
    for_ mRestoredOrgDoc $ \ orgDoc -> do
        ensureTagsAndFoldersLoaded env
        requestDocumentBacklinks env orgDoc

-- | 一時通信エラー時に 'NetworkOffline' へ遷移した後、ブラウザがオンライン (@navigator.onLine === true@) のまま
-- オフライン表示へ固着しないよう指数バックオフ付きの再接続ヘルスプローブを予約する。
-- ブラウザ自体がオフライン (@isBrowserOnline == False@) の場合は OS/ブラウザの @online@ イベント復帰を待つ。
scheduleReconnectProbeIfOnline :: ClientEnv -> Effect () () ClientState ClientAction
scheduleReconnectProbeIfOnline env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (ws.sync.syncRetryAttempt < maxSyncRetryAttempts) $ do
            let nextAttempt :: Int
                nextAttempt = ws.sync.syncRetryAttempt + 1

                nextSeq :: ReqSeq SyncRetryTag
                nextSeq = nextReqSeq ws.sync.syncRetrySeq

                authSeq :: SessionSeq
                authSeq = st.device.authSessionSeq

                delayMillis :: Int
                delayMillis = syncRetryDelayMs nextAttempt
            modifyWorkspaceM $ \ w -> w
                { sync = w.sync
                    { syncRetryAttempt = nextAttempt
                    , syncRetrySeq     = nextSeq
                    }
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
        when (ws.sync.syncRetryAttempt < maxSyncRetryAttempts) $ do
            let nextAttempt :: Int
                nextAttempt = ws.sync.syncRetryAttempt + 1

                nextSeq :: ReqSeq SyncRetryTag
                nextSeq = nextReqSeq ws.sync.syncRetrySeq

                authSeq :: SessionSeq
                authSeq = st.device.authSessionSeq

                delayMillis :: Int
                delayMillis = syncRetryDelayMs nextAttempt
            modifyWorkspaceM $ \ w -> w
                { sync = w.sync
                    { syncRetryAttempt = nextAttempt
                    , syncRetrySeq     = nextSeq
                    }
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
                    && not ws.cache.offlineStoreLoading
                    && not ws.drafts.draftsLoading
                    && not ws.cursorState.cursorPositionsLoading
                    && not ws.cache.docViewModesLoading
                    && isNothing ws.sync.syncingDocId
                    && isNothing ws.editor.activeSave ->
                    case nextPendingSyncSaveExcluding ws.sync.syncSkippedDocIds ws.sync.pendingSaves of
                        Nothing -> do
                            releaseSyncLockIfHeld env
                            unless (Map.null ws.sync.pendingSaves) (scheduleSyncBackoffRetry env)
                        Just _
                            | isSyncLockHeld ws.sync.syncLockState -> executeSyncNextItem env
                            | not (isSyncLockAcquiring ws.sync.syncLockState) -> do
                                modifyWorkspaceM (\ w -> w { sync = w.sync { syncLockState = SyncLockAcquiring False } })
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
                && not ws.cache.offlineStoreLoading
                && not ws.drafts.draftsLoading
                && not ws.cursorState.cursorPositionsLoading
                && not ws.cache.docViewModesLoading
                && isNothing ws.sync.syncingDocId
                && isNothing ws.editor.activeSave ->
                case nextPendingSyncSaveExcluding ws.sync.syncSkippedDocIds ws.sync.pendingSaves of
                    Nothing -> releaseSyncLockIfHeld env
                    Just item -> do
                        modifyWorkspaceM $ \ w -> w
                            { sync = w.sync
                                { syncingDocId = Just item.docId
                                , syncingItem  = Just item
                                }
                            }
                        if item.isLocalCreate || isLocalDocumentId item.docId
                            then withAuthedApi env (\ api -> OfflineSyncAct . SyncItemCompleted st.device.authSessionSeq item.docId <$> createDocumentWithIdempotencyKey api session.csrfToken (Just (toText item.docId)) (buildSyncCreateRequest item))
                            else withAuthedApi env (\ api -> OfflineSyncAct . SyncItemCompleted st.device.authSessionSeq item.docId <$> updateDocument api session.csrfToken item.docId (buildSyncUpdateRequest item))
        _ -> releaseSyncLockIfHeld env

-- | 文書ダイレクト起動完了後にアイドル補完を発火させるまでの猶予時間 (ミリ秒)。
-- 編集開始直後の初期クリティカルパスと競合させずに設定同期や軽量キュー確認を行うための遅延値。
postOpenIdleHydrationDelayMs :: Int
postOpenIdleHydrationDelayMs = 1500

-- | 認証済みワークスペースのアイドル到達時に、まだ現セッションで未実行であれば静かに
-- @navigator.storage.persist()@ を 1 回だけ確認・要求する (M85 P-SYNC-05)。
requestPersistentStorageIfEligible :: ClientEnv -> Effect () () ClientState ClientAction
requestPersistentStorageIfEligible env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when (not st.device.storagePersistRequested
                && not (authModeIsSwrPending mode)
                && not ws.ui.isLoggingOut) $ do
            let seqNo :: SessionSeq
                seqNo = st.device.authSessionSeq
            modifyDeviceM (\ d -> d { storagePersistRequested = True })
            io (LifecycleAct . PersistentStorageChecked seqNo <$> env.diagnostics.ensurePersistentStorage)

-- | 一覧ファースト起動完了後、初期描画クリティカルパスを避けてアイドル猶予後に認証世代検証付きの永続ストレージ確認を発火する (M85 P-SYNC-05)。
schedulePersistentStorageCheckAfterIdle :: ClientEnv -> Effect () () ClientState ClientAction
schedulePersistentStorageCheckAfterIdle env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when (not st.device.storagePersistRequested
                && not (authModeIsSwrPending mode)
                && not ws.ui.isLoggingOut) $ do
            let seqNo :: SessionSeq
                seqNo = st.device.authSessionSeq
            io $ do
                env.delayMs postOpenIdleHydrationDelayMs
                pure (LifecycleAct (PersistentStorageIdleTimerFired seqNo))

-- | 全件オフラインストア (サマリ・ドラフト・未同期キュー・競合・カーソル・表示モード・ユーザー設定) が
-- 未読込であればオンデマンドで読み込みを開始する。
ensureFullOfflineStoreLoaded :: ClientEnv -> Effect () () ClientState ClientAction
ensureFullOfflineStoreLoaded env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when (ws.account.workspaceLoad.isDocumentFirstBoot
                && not ws.account.workspaceLoad.fullOfflineStoreLoaded
                && not ws.account.workspaceLoad.fullOfflineStoreLoading) $ do
            let uid :: UserId
                uid = authModeUserId mode

                authSeq :: SessionSeq
                authSeq = st.device.authSessionSeq

                needPrefs :: Bool
                needPrefs = not ws.account.prefsSync.prefsLocalLoaded && not ws.account.prefsSync.prefsLocalLoading
            modifyWorkspaceM $ \ w -> w
                { drafts  = w.drafts { draftsLoading = True }
                , cache   = w.cache
                    { offlineStoreLoading = True
                    , docViewModesLoading = True
                    }
                , cursorState = w.cursorState { cursorPositionsLoading = True }
                , account = w.account
                    { prefsSync     = if needPrefs
                        then w.account.prefsSync { prefsLocalLoading = True }
                        else w.account.prefsSync
                    , workspaceLoad = w.account.workspaceLoad { fullOfflineStoreLoading = True }
                    }
                }
            io $ do
                eSummaries <- env.offlineStore.listCachedDocumentSummaries uid
                ePending   <- env.offlineStore.listPendingSaves uid
                OfflineSyncAct . OfflineSummariesLoaded authSeq eSummaries ePending <$> env.offlineStore.listSyncConflicts uid
            io (OfflineSyncAct . DraftsLoaded authSeq <$> env.draftStorage.listStoredDrafts uid)
            io (OfflineSyncAct . CursorPositionsLoaded authSeq uid <$> env.offlineStore.listCursorPositions uid)
            io (OfflineSyncAct . DocViewModesLoaded authSeq uid <$> env.offlineStore.listDocViewModes uid)
            when needPrefs $
                io (PrefsSyncAct . UserExtensionPrefsLoaded authSeq ws.account.prefsSync.userPrefsMutationSeq uid <$> env.offlineStore.loadUserExtensionPrefs uid)
            when (not ws.tools.templateModal.serverLoaded && null ws.tools.templates) $
                io (PrefsSyncAct . CachedTemplatesLoaded authSeq uid <$> env.offlineStore.loadCachedTemplates uid)
            unless ws.tools.quickPalette.localRecentLoaded $
                io (PrefsSyncAct . RecentDocIdsLoaded authSeq uid <$> env.offlineStore.loadRecentDocIds uid)

-- | 文書一覧 ('documentSummaries') が未要求であればオンデマンドで取得を開始する。
ensureDocumentsListLoaded :: ClientEnv -> Effect () () ClientState ClientAction
ensureDocumentsListLoaded env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when (ws.account.workspaceLoad.isDocumentFirstBoot
                && not ws.account.workspaceLoad.listDataRequested
                && not ws.list.isLoadingDocuments) $
            case authModeSession mode of
                Just _ | st.device.networkStatus == NetworkOnline ->
                    reloadDocumentsForCurrentFilter env
                _ -> do
                    modifyWorkspaceM (\ w -> w { account = w.account { workspaceLoad = w.account.workspaceLoad { listDataRequested = True } } })
                    if ws.account.workspaceLoad.fullOfflineStoreLoaded
                        then reloadDocumentsForCurrentFilter env
                        else ensureFullOfflineStoreLoaded env

-- | タグ・フォルダ一覧が未要求であればオンデマンドで取得を開始する。
ensureTagsAndFoldersLoaded :: ClientEnv -> Effect () () ClientState ClientAction
ensureTagsAndFoldersLoaded env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when (ws.account.workspaceLoad.isDocumentFirstBoot
                && not ws.account.workspaceLoad.tagsFoldersRequested) $
            case authModeSession mode of
                Just _ | st.device.networkStatus == NetworkOnline ->
                    reloadTagsAndFolders env
                _ -> do
                    modifyWorkspaceM (\ w -> w { account = w.account { workspaceLoad = w.account.workspaceLoad { tagsFoldersRequested = True } } })
                    unless ws.account.workspaceLoad.fullOfflineStoreLoaded $
                        ensureFullOfflineStoreLoaded env

-- | 文書テンプレート一覧が未要求であればオンデマンドで取得を開始する。
-- スリム起動 (@deferredMeta = True@) でテンプレートキャッシュ読込を後回しにした場合でも、
-- オンライン・オフライン双方で未取得なら先に @cached_templates@ を補完して即時表示と通信失敗時のフォールバックを両立する (M83 P-BOOT-03)。
ensureTemplatesLoaded :: ClientEnv -> Effect () () ClientState ClientAction
ensureTemplatesLoaded env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when ws.account.workspaceLoad.isDocumentFirstBoot $ do
            when (not ws.tools.templateModal.serverLoaded && null ws.tools.templates) $ do
                let uid :: UserId
                    uid = authModeUserId mode
                io (PrefsSyncAct . CachedTemplatesLoaded st.device.authSessionSeq uid <$> env.offlineStore.loadCachedTemplates uid)
            when (isJust (authModeSession mode)
                    && st.device.networkStatus == NetworkOnline
                    && not ws.account.workspaceLoad.templatesRequested
                    && not ws.tools.templateModal.loading) $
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
                ws.account.workspaceLoad.isDocumentFirstBoot
                    && isJust (authModeSession mode)
                    && st.device.networkStatus == NetworkOnline
                    && not ws.account.workspaceLoad.listDataRequested
                    && not ws.list.isLoadingDocuments
                    && not ws.account.workspaceLoad.tagsFoldersRequested
                    && not (hasActiveFilters ws.list.filterState)
                    && ws.list.filterState.sortOrder == defaultDocumentSortOrder
        if canBatchBootstrap
            then do
                let uid :: UserId
                    uid = authModeUserId mode

                    authSeq :: SessionSeq
                    authSeq = st.device.authSessionSeq

                    nextListSeq :: ReqSeq DocsListTag
                    nextListSeq = nextReqSeq ws.list.listRequestSeq

                    tplSeq :: ReqSeq TemplatesFetchTag
                    tplSeq = ws.tools.templateModal.requestSeq

                    sections :: Set BootstrapSection
                    sections = Set.fromList [BootstrapDocuments, BootstrapTags, BootstrapFolders]
                modifyWorkspaceM $ \ w -> w
                    { list    = w.list
                        { listRequestSeq     = nextListSeq
                        , isLoadingDocuments = True
                        }
                    , account = w.account
                        { workspaceLoad = w.account.workspaceLoad
                        { listDataRequested    = True
                        , tagsFoldersRequested = True
                        }
                        }
                    }
                withAuthedApi env $ \ api -> do
                    now <- env.getCurrentUtcTime
                    LifecycleAct . WorkspaceBootstrapLoaded authSeq nextListSeq tplSeq uid ws.list.filterState.status sections now
                        <$> fetchWorkspaceBootstrap api sections (Just ws.list.filterState.status) Nothing
            else do
                ensureDocumentsListLoaded env
                ensureTagsAndFoldersLoaded env

-- | 対象文書が画面に表示・編集開始可能になった直後に、PC 2 ペイン展開時の一覧遅延取得と
-- バックグラウンドアイドル補完 (設定同期・軽量他文書未同期キュー確認) を予約する。
schedulePostOpenIdleHydration :: ClientEnv -> Effect () () ClientState ClientAction
schedulePostOpenIdleHydration env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when ws.account.workspaceLoad.isDocumentFirstBoot $ do
            when (shouldRenderListPane st) $
                ensureSidebarWorkspaceLoaded env
            stAfter <- get
            for_ (workspaceMaybe stAfter) $ \ wsAfter ->
                unless wsAfter.account.workspaceLoad.bgHydrationScheduled $ do
                    let seqNo :: SessionSeq
                        seqNo = stAfter.device.authSessionSeq
                    modifyWorkspaceM (\ w -> w { account = w.account { workspaceLoad = w.account.workspaceLoad { bgHydrationScheduled = True } } })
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
                && not ws.ui.isLoggingOut -> do
                let authSeq :: SessionSeq
                    authSeq = st.device.authSessionSeq

                    nextTplSeq :: ReqSeq TemplatesFetchTag
                    nextTplSeq = nextReqSeq ws.tools.templateModal.requestSeq
                modifyWorkspaceM $ \ w -> w
                    { tools   = w.tools
                        { templateModal = w.tools.templateModal
                        { loading    = True
                        , requestSeq = nextTplSeq
                        }
                        }
                    , account = w.account { workspaceLoad = w.account.workspaceLoad { templatesRequested = True } }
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
                nextListSeq = nextReqSeq ws.tools.revisionHistory.listRequestSeq

                mCursor :: Maybe ListCursor
                mCursor =
                    if isAppend
                        then ws.tools.revisionHistory.nextCursor
                        else Nothing

                namedOnlyFlag :: Bool
                namedOnlyFlag = ws.tools.revisionHistory.namedOnly

                mQuery :: Maybe Text
                mQuery =
                    let trimmed :: Text
                        trimmed = Txt.strip ws.tools.revisionHistory.appliedSearchQuery
                    in  if Txt.null trimmed then Nothing else Just trimmed
            modifyWorkspaceM $ \ w -> w
                { tools = w.tools
                    { revisionHistory = w.tools.revisionHistory
                    { documentId     = Just docId
                    , listRequestSeq = nextListSeq
                    , nextCursor     = if isAppend then w.tools.revisionHistory.nextCursor else Nothing
                    , isLoadingList  = not isAppend
                    , isLoadingMore  = isAppend
                    }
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
                nextBlSeq = nextReqSeq ws.drafts.backlinksState.backlinksSeq
            case authModeSession mode of
                Just _ | st.device.networkStatus == NetworkOnline && not (isLocalDocumentId doc.id) -> do
                    modifyWorkspaceM $ \ w -> w
                        { drafts = w.drafts
                            { backlinksState = w.drafts.backlinksState
                            { backlinksDocId = Just doc.id
                            , backlinksData  =
                                if w.drafts.backlinksState.backlinksDocId == Just doc.id
                                    then startAsyncLoad w.drafts.backlinksState.backlinksData
                                    else AsyncLoading Nothing
                            , backlinksSeq   = nextBlSeq
                            }
                            }
                        }
                    withAuthedApi env (\ api -> DocumentsAct . BacklinksLoaded authSeq nextBlSeq doc.id <$> getDocumentBacklinks api doc.id)
                _ ->
                    let resp :: BacklinksResponse
                        resp = computeOfflineBacklinksForState doc st
                    in  modifyWorkspaceM $ \ w -> w
                        { drafts = w.drafts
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
                        }
        _ -> pure ()
