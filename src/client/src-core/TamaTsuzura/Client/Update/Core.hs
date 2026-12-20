{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.Update.Core
    ( withWorkspaceM
    , withWorkspaceWithModeM
    , modifyDeviceM
    , modifyWorkspaceM
    , modifyWorkspaceWithDeviceM
    , syncBrowserUrl
    , isShowingDocumentUrl
    , currentAppRoute
    , cacheAuthProfileLocally
    , triggerRevalidateOfflineAuth
    , createLocalOfflineDocument
    , createLocalOfflineDocumentWithFolder
    , createLocalOfflineDocumentFromRequest
    , loadUserTemplatesFromServer
    , executeCreateFromTemplate
    , executeDuplicateDocument
    , executeForkFromRevision
    , executeSaveMergedAsNew
    , duplicateDocumentOffline
    , createLocalDuplicateFromDoc
    , syncDisplaySettingsToDomAndEditor
    , resetEditorForDocumentLeave
    , knownExtensionCommandKeys
    , syncEditorShortcuts
    , triggerRefreshWorkspace
    , refreshSelectedDocumentIfClean
    , reloadTagsAndFolders
    , reloadDocumentsForCurrentFilter
    , handleSessionExpired
    , handleAuthUserMismatch
    , abortAllTransferHandles
    , abortPendingNavHandle
    , withAuthedApi
    , guardAuthResponse
    , guardProfileAuthResponse
    , isOfflineLogoutContext
    , closeVersionInfoState
    , closeVersionInfoIfIdle
    , closeBackupZipModalIfIdle
    , determineServerVersionState
    , openOrSwitchSettingsTab
    , toggleSettingsTab
    , closeSettingsModalIfIdle
    , openOrToggleInspectorTab
    , closeInspectorState
    , finalizeLocalLogout
    , executeLogout
    , syncLocalDraftForCurrentState
    , syncLocalDraftMetaForCurrentState
    , triggerSaveCurrentDocument
    , triggerSaveCurrentDocumentWithRevisionMeta
    , cacheDocumentLocally
    , markConflictInTrash
    , applyConflictToEditor
    , queueOfflineDraftSave
    , queueOfflineDraftSaveWithRevisionMeta
    , stashSaveConflictFromDraft
    , stashSaveConflictFromDraftWithMeta
    , draftFromPendingSave
    , releaseSyncLockIfHeld
    , scheduleReconnectProbeIfOnline
    , scheduleSyncBackoffRetry
    , triggerSyncNext
    , executeSyncNextItem
    , refreshOfflineSummariesInState
    , syncEditorFromCurrentState
    , syncEditorForOpen
    , applyPendingSearchJumpIfMatched
    , syncEditorWithSelection
    , persistExplicitDocViewMode
    , loadRevisionListForDocument
    , requestDocumentBacklinks
    , enterPublicShareRoute
    , enterInvalidPublicShareRoute
    , postOpenIdleHydrationDelayMs
    , ensureDocumentsListLoaded
    , ensureTagsAndFoldersLoaded
    , ensureTemplatesLoaded
    , ensureFullOfflineStoreLoaded
    , ensureSidebarWorkspaceLoaded
    , ensureHealthFetchedForUnauth
    , schedulePostOpenIdleHydration
    , loadDocLocalBootstrapWithFallback
    , checkProtectedLocalDataWithFallback
    , formatPrefsPickError
    ) where

import           Control.Applicative             ((<|>))
import           Control.Monad                   (unless, when)
import           Control.Monad.State.Class       (get)
import           Data.Either                     (fromRight, isRight)
import           Data.Foldable                   (for_)
import           Data.Function                   ((&))
import           Data.List                       (find)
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
    ( ApiClient
    , ApiClientError(..)
    , clearApiClientEtagCache
    , createDocument
    , createDocumentWithIdempotencyKey
    , fetchActiveSessions
    , fetchHealth
    , fetchPublicSharedDocument
    , fetchStorageUsage
    , fetchSystemVersion
    , fetchWorkspaceBootstrap
    , getCurrentUser
    , getDocument
    , getDocumentBacklinks
    , isAuthMismatchError
    , isUnauthorizedError
    , listDocumentRevisionsFiltered
    , listDocuments
    , listFoldersWithStatus
    , listTagsWithStatus
    , listTemplates
    , logoutUser
    , updateDocument
    , withExpectedUserId
    )
import           TamaTsuzura.Client.BackupZip
    ( ParsedZipArchive(..)
    )
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorage(..)
    , DraftSyncState(..)
    , StoredDraft(..)
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    , EditorSearchParams(..)
    , EditorStats(..)
    , PendingEditorBody(..)
    , computeTextStats
    )
import           TamaTsuzura.Client.FileTransfer
    ( FileImportError(..)
    , FileTransferClient(..)
    )
import           TamaTsuzura.Client.FolderTree
    ( buildDuplicateDocumentRequest
    , collectFolderListFromSummaries
    )
import           TamaTsuzura.Client.I18n
    ( DiffUiMessages(..)
    , OrganizeUiMessages(..)
    , PrefsSyncUiMessages(..)
    , UiMessages(..)
    , formatFileImportError
    , formatValidationError
    )
import           TamaTsuzura.Client.OfflineSync
    ( BaseMetadataSnapshot(..)
    , CachedAuthProfile(..)
    , CachedDocument(..)
    , ConflictKind(..)
    , DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , SyncedDisplaySettings(..)
    , DocumentCursorPosition(..)
    , DocumentLocalBootstrap(..)
    , DocumentViewMode(..)
    , EditorViewMode(..)
    , LocalProtectedDataSummary(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , PreviewWritingDirection(..)
    , SyncConflict(..)
    , TabSyncEvent(..)
    , UserExtensionPrefs(..)
    , buildSyncCreateRequest
    , buildSyncUpdateRequest
    , clampCursorOffsetToBody
    , collectCachedTagCountsByStatus
    , collectCachedTagsByStatus
    , emptyDocumentLocalBootstrap
    , emptyLocalProtectedDataSummary
    , enqueuePendingSave
    , isLocalDocumentId
    , maxSyncRetryAttempts
    , mergeBaseMetadata
    , mkLocalDocumentId
    , nextPendingSyncSaveExcluding
    , normalizeScrollTop
    , sortDocumentSummaries
    , syncRetryDelayMs
    )
import           TamaTsuzura.Client.Routing
    ( AppRoute(..)
    , BrowserRouter(..)
    , HistoryMode(..)
    , formatAppRoute
    )
import           TamaTsuzura.Common.Api
    ( BootstrapSection(..)
    , CreateDocumentRequest(..)
    , DocumentStatusFilter(..)
    , FolderListResponse(..)
    , ListOffset
    , UpdateDocumentRequest(..)
    , defaultDocumentSortOrder
    , mkListOffset
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , UserId
    , UserProfile(..)
    )
import           TamaTsuzura.Common.DocLink      (BacklinksResponse(..))
import           TamaTsuzura.Common.Share        (ShareToken)
import           TamaTsuzura.Common.Revision     (RevisionDetail(..), RevisionNote, SnapshotLabel)
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , FolderPath
    , RevisionNumber
    , Tag
    , initialRevisionNumber
    , isTrashed
    , toDocumentSummary
    )
import           TamaTsuzura.Common.Quantity     (nonNegativeIntValue, positiveIntValue)
import           TamaTsuzura.Common.Search
    ( ParsedSearchQuery(..)
    , SearchMatchInfo(..)
    , computeSearchMatchInfo
    , mkSearchTerm
    )
import           TamaTsuzura.Common.Template
    ( DocumentTemplate
    , applyTemplateToCreateRequest
    )
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId
    , ExtensionCommandInfo(..)
    , ExtensionId
    , ExtensionMetadata(..)
    )

import           TamaTsuzura.Client.Action
    ( AccountSettingsAction(..)
    , ClientAction(..)
    , DraftCenterMergeAction(..)
    , RevisionDiffAction(..)
    , ShareAction(..)
    , VersionInfoAction(..)
    , AuthAction(..)
    , DocumentsAction(..)
    , LifecycleAction(..)
    , OfflineSyncAction(..)
    , PrefsSyncAction(..)
    , TemplateAction(..)
    )
import           TamaTsuzura.Client.Ids
    ( BacklinksTag
    , DocRefreshTag
    , DocsListTag
    , PublicShareFetchTag
    , ReqSeq
    , RevisionListTag
    , SessionSeq
    , SessionsFetchTag
    , SyncRetryTag
    , TemplatesFetchTag
    , VersionFetchTag
    , nextReqSeq
    , nextSessionSeq
    )
import           TamaTsuzura.Client.Logic
    ( applySessionExpired
    , runSaveHooksBeforeSave
    )
import           TamaTsuzura.Client.State
    ( NoticePersistence(..)
    , ClientEnv(..)
    , ConnectionStatus(..)
    , emptyAuthFormState
    , AccountSettingsState(..)
    , emptyAccountSettingsState
    , SettingsTab(..)
    , InspectorTab(..)
    , ServerVersionLoadState(..)
    , SystemDiagnosticsClient(..)
    , VersionInfoModalState(..)
    , PriorSessionAuth(..)
    , WorkspaceAuthMode(..)
    , DeviceState(..)
    , WorkspaceState(..)
    , SessionState(..)
    , authModeSession
    , authModeUserId
    , authModeUserProfile
    , authModeIsSwrPending
    , workspaceMaybe
    , workspaceWithMode
    , withWorkspaceOr
    , modifyDevice
    , modifyWorkspace
    , modifyWorkspaceWithDevice
    , publicShareViewMaybe
    , toPriorSessionAuth
    , advanceResetCountersFrom
    , openSettingsModalTab
    , ActiveSaveOp(..)
    , AsyncData(..)
    , BacklinksData(..)
    , ConfirmDialog(..)
    , ActiveModal(..)
    , closeDiffBeforeSaveModal
    , closeModalIf
    , conflictMergeMaybe
    , isExtParamPromptModal
    , isSettingsModal
    , settingsModalTabMaybe
    , asyncReadyMaybe
    , closeOverflowMenusOnly
    , lruLookup
    , pendingNavigationMaybe
    , startAsyncLoad
    , currentAuthSession
    , currentUserId
    , MobilePane(..)
    , PendingNavigation(..)
    , extractPendingNavImportHandle
    , FilterState(..)
    , PendingSearchJump(..)
    , ActiveEditor(..)
    , mkActiveEditor
    , selectedDocumentMaybe
    , selectedDocId
    , activeDraftOrEmpty
    , EditorDraft(..)
    , SearchPanelState(..)
    , RevisionHistoryState(..)
    , resetRevisionHistory
    , MergeSession(..)
    , ConflictMergeState(..)
    , ExtensionCatalogEntry(..)
    , MacroUiState(..)
    , BackupZipModalState(..)
    , BulkOrganizeState(..)
    , MultiImportState(..)
    , TemplateModalState(..)
    , BacklinksState(..)
    , PublicShareViewState(..)
    , initialPublicShareViewState
    , notFoundPublicShareViewState
    , ClientState(..)
    , ActiveBatchJob(..)
    , BulkExportOfflineJob(..)
    , BulkExportOfflineStage(..)
    , BulkExportOnlineJob(..)
    , BulkExportOnlineStage(..)
    , BulkExportState(..)
    , BulkTrashState(..)
    , MultiImportJobState(..)
    , RestoreJobState(..)
    , RestoreSource(..)
    , ZipExportOfflineJob(..)
    , ZipExportOfflineStage(..)
    , ZipExportOnlineJob(..)
    , ZipExportOnlineStage(..)
    , PrefsSyncState(..)
    , RoutingState(..)
    , SessionResetCounters(..)
    , WorkspaceLoadState(..)
    , SavedSearchState(..)
    , QuickPaletteState(..)
    , OutlineState(..)
    , SyncLockState(..)
    , isSyncLockHeld
    , isSyncLockAcquiring
    , ExtensionRuntimeState(..)
    )
import           TamaTsuzura.Client.State.Helpers
    ( resetWorkspaceForUnauthenticated
    , draftFromDocument
    , toStoredDraft
    , buildCreateRequestFromFilter
    , buildForkDocumentRequest
    , buildMergeSaveAsNewRequest
    , formatTagsInput
    , validateEditorDraft
    , mergeDraftAfterSave
    , isDraftDirty
    , documentFromPendingSave
    , insertCachedDocWithLru
    , filterOfflineSummariesForState
    , computeOfflineSearchMatchesForState
    , isCurrentDocumentDirty
    , shouldRenderListPane
    , isSwrPending
    , isSettingsModalBusy
    , closeSettingsModalStateIfIdle
    , isSettingsTabOpen
    , availableSettingsTabs
    , hasBlockingModalOpen
    , isEditorPaneVisible
    , filterDraftsForOwner
    , syncDirtyFlagsKeepPending
    , syncAllDirtyFlags
    , overlayPendingSaveOnDocument
    , buildListQueryFromFilter
    , hasActiveFilters
    , buildEditorSyncPayloadForOpen
    , buildEditorSyncPayloadWithSelection
    , buildShortcutSyncPayload
    , setAutoDismissNotice
    , syncPreviewSearchStatus
    , isStickyRouteError
    , computeOfflineBacklinksForState
    )

-- | 認証済みワークスペース表示中の場合のみ処理を実行する（ワークスペース外では無操作）。
withWorkspaceM ::
       (WorkspaceState -> Effect () () ClientState ClientAction)
    -> Effect () () ClientState ClientAction
withWorkspaceM action = do
    st <- get
    for_ (workspaceMaybe st) action

-- | 認証モードとワークスペース状態の組を取り出して処理を実行する（ワークスペース外では無操作）。
withWorkspaceWithModeM ::
       (WorkspaceAuthMode -> WorkspaceState -> Effect () () ClientState ClientAction)
    -> Effect () () ClientState ClientAction
withWorkspaceWithModeM action = do
    st <- get
    for_ (workspaceWithMode st) (uncurry action)

-- | 端末／タブ層 ('DeviceState') を 'Effect' 内で純粋更新する。
modifyDeviceM :: (DeviceState -> DeviceState) -> Effect () () ClientState ClientAction
modifyDeviceM = modify . modifyDevice

-- | ワークスペース層 ('WorkspaceState') を 'Effect' 内で純粋更新する（ワークスペース外では無操作）。
modifyWorkspaceM :: (WorkspaceState -> WorkspaceState) -> Effect () () ClientState ClientAction
modifyWorkspaceM = modify . modifyWorkspace

-- | 端末層とワークスペース層を同時に 'Effect' 内で純粋更新する（ワークスペース外では無操作）。
modifyWorkspaceWithDeviceM ::
       (DeviceState -> WorkspaceState -> (DeviceState, WorkspaceState))
    -> Effect () () ClientState ClientAction
modifyWorkspaceWithDeviceM = modify . modifyWorkspaceWithDevice

-- | 現在のルート状態（認証画面・一覧・文書詳細・ゴミ箱）に応じてブラウザの履歴 URL を同期する。
syncBrowserUrl :: ClientEnv -> HistoryMode -> AppRoute -> Effect () () ClientState ClientAction
syncBrowserUrl env mode route =
    io_ (env.router.updateBrowserPath mode (formatAppRoute env.router.appBasePath route))

-- | ブラウザの現在 URL が個別文書詳細パスを指しているかを判定する。
isShowingDocumentUrl :: ClientState -> Bool
isShowingDocumentUrl st = withWorkspaceOr False (\ ws -> isJust ws.activeEditor && (ws.mobilePane == PaneEditor || not st.device.isNarrowViewport)) st

-- | 現在のクライアント状態から対応する 'AppRoute' を導出する。
currentAppRoute :: ClientState -> AppRoute
currentAppRoute st = case st.session of
    SessionPublicShare pv _ _ -> maybe RouteHome RouteShared pv.pubShareToken
    SessionWorkspace _ ws -> case ws.activeEditor of
        Just ed | ws.mobilePane == PaneEditor || not st.device.isNarrowViewport -> RouteDocument ed.selectedDoc.id
        _                                                                       -> RouteHome
    _ -> RouteHome

-- | 認証済みユーザープロフィールとオフライン許容期限を IndexedDB へローカルキャッシュする。
cacheAuthProfileLocally :: ClientEnv -> UserProfile -> Maybe UTCTime -> Effect () () ClientState ClientAction
cacheAuthProfileLocally env profile mSessionExpiresAt =
    io_ $ do
        now <- env.getCurrentUtcTime
        env.offlineStore.putCachedAuthProfile CachedAuthProfile
            { user             = profile
            , cachedAt         = now
            , sessionExpiresAt = mSessionExpiresAt
            }

-- | オフラインキャッシュ認証状態からオンライン復帰時に @GET /api/auth/me@ でセッション再検証を発行する。
triggerRevalidateOfflineAuth :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
triggerRevalidateOfflineAuth env isManual = do
    st <- get
    case st.session of
        SessionWorkspace ModeOffline{} ws | not ws.isRevalidatingAuth -> do
            let seqNo :: SessionSeq
                seqNo = st.device.authSessionSeq
            modifyWorkspaceM (\ w -> w { isRevalidatingAuth = True })
            io (AuthAct . AuthSessionRevalidated seqNo isManual <$> getCurrentUser env.apiClient)
        _ -> pure ()

-- | オフライン時にローカル一時 ID (@local-*@) を採番して新規文書を未同期キューとキャッシュへ作成する。
createLocalOfflineDocument :: ClientEnv -> Effect () () ClientState ClientAction
createLocalOfflineDocument env = createLocalOfflineDocumentWithFolder env Nothing

-- | 指定フォルダ（または現在フィルタの選択フォルダ）を初期値として、オフライン時にローカル一時 ID の新規文書を作成する。
createLocalOfflineDocumentWithFolder :: ClientEnv -> Maybe FolderPath -> Effect () () ClientState ClientAction
createLocalOfflineDocumentWithFolder env mTargetFolder =
    withWorkspaceM $ \ ws -> do
        let baseReq :: CreateDocumentRequest
            baseReq = buildCreateRequestFromFilter ws.filterState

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
        createLocalOfflineDocumentFromRequest env initialReq

-- | 構築済みの 'CreateDocumentRequest' を用いて、オフライン時にローカル一時 ID (@local-*@) の新規文書を作成する。
createLocalOfflineDocumentFromRequest :: ClientEnv -> CreateDocumentRequest -> Effect () () ClientState ClientAction
createLocalOfflineDocumentFromRequest env initialReq = do
    st <- get
    case currentUserId st of
        Nothing -> pure ()
        Just uid -> do
            let authSeq :: SessionSeq
                authSeq = st.device.authSessionSeq

                nextLocalSeq :: Int
                nextLocalSeq = st.device.localDocSeq + 1
            modifyWorkspaceWithDeviceM $ \ d ws ->
                ( d
                    { localDocSeq  = nextLocalSeq
                    , lastError    = Nothing
                    , statusNotice = Nothing
                    }
                , ws { isCreatingDocument = True }
                )
            io $ do
                now <- env.getCurrentUtcTime
                case mkLocalDocumentId now nextLocalSeq of
                    Left vErr ->
                        pure (DocumentsAct (DocumentCreated authSeq (Left (ClientValidationError vErr))))
                    Right localId ->
                        let localDoc :: Document
                            localDoc = Document
                                { summary = DocumentSummary
                                    { id        = localId
                                    , title     = initialReq.title
                                    , format    = initialReq.format
                                    , folder    = initialReq.folder
                                    , tags      = initialReq.tags
                                    , lifecycle = DocActive False
                                    , revision  = initialRevisionNumber
                                    , createdAt = now
                                    , updatedAt = now
                                    }
                                , body = initialReq.body
                                }

                            pendingItem :: PendingSyncSave
                            pendingItem = PendingSyncSave
                                { docId         = localId
                                , ownerId       = uid
                                , title         = initialReq.title
                                , body          = initialReq.body
                                , format        = initialReq.format
                                , folder        = initialReq.folder
                                , tags          = initialReq.tags
                                , isPinned      = Nothing
                                , baseRevision  = initialRevisionNumber
                                , baseUpdatedAt = Nothing
                                , baseMetadata  = Nothing
                                , isLocalCreate = True
                                , queuedAt      = now
                                , revisionNote  = initialReq.revisionNote
                                , snapshotLabel = initialReq.snapshotLabel
                                }
                        in  pure (DocumentsAct (LocalDocumentCreated authSeq localDoc pendingItem))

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
                    nextTplSeq = nextReqSeq ws.templateModal.tplRequestSeq
                modifyWorkspaceM $ \ w -> w
                    { templateModal = w.templateModal
                        { tplLoading    = True
                        , tplRequestSeq = nextTplSeq
                        }
                    , workspaceLoad = w.workspaceLoad { templatesRequested = True }
                    }
                withAuthedApi env (fmap (TemplateAct . TemplatesLoaded authSeq nextTplSeq) . listTemplates)
        _ -> pure ()

-- | 指定テンプレートへ現在時刻で変数展開を行い、新規文書作成リクエストを確定する (M66 Phase 3)。
executeCreateFromTemplate :: ClientEnv -> DocumentTemplate -> Text -> Effect () () ClientState ClientAction
executeCreateFromTemplate env tpl customTitle = do
    st <- get
    case st.session of
        SessionWorkspace mode ws
            | not (authModeIsSwrPending mode) && not ws.isCreatingDocument && not ws.isImportingDocument -> do
                let authSeq :: SessionSeq
                    authSeq = st.device.authSessionSeq

                    baseReq :: CreateDocumentRequest
                    baseReq = buildCreateRequestFromFilter ws.filterState

                    tzOffset :: Int
                    tzOffset = st.device.tzOffsetMinutes
                io $ do
                    now <- env.getCurrentUtcTime
                    pure $ case applyTemplateToCreateRequest tzOffset now customTitle baseReq.folder baseReq.tags tpl of
                        Left vErr       -> DocumentsAct (DocumentCreated authSeq (Left (ClientValidationError vErr)))
                        Right createReq -> TemplateAct (TemplateDocReadyToCreate authSeq createReq)
        _ -> pure ()

-- | 選択中の過去リビジョン詳細から新しい文書をフォーク作成する (M68 Phase 1)。
-- 未保存変更確認モーダル（保存して進む／破棄して進む）経由でも安全に実行される。
executeForkFromRevision :: ClientEnv -> DocumentId -> RevisionDetail -> Effect () () ClientState ClientAction
executeForkFromRevision env targetDocId detail = do
    st <- get
    case st.session of
        SessionWorkspace mode ws ->
            let isBusy :: Bool
                isBusy =
                    ws.revisionHistory.isForkingRev
                        || ws.isCreatingDocument
                        || ws.isImportingDocument
                        || isJust ws.duplicatingDocId
                        || ws.bulkOrganize.isMutating
                        || ws.bulkTrash.isBulkTrashMutating
                        || isJust ws.activeSave
                        || isJust ws.mutatingDocumentId
                        || isJust ws.restoringRevisionDoc
                        || ws.isLoggingOut

                mSourceDoc :: Maybe Document
                mSourceDoc = case ws.activeEditor of
                    Just ed | ed.selectedDoc.id == targetDocId -> Just ed.selectedDoc
                    _                                          -> fmap (.document) (lruLookup targetDocId ws.cachedDocLru)
            in  case (authModeSession mode, mSourceDoc) of
                    (Just session, Just srcDoc)
                        | not isBusy && st.device.networkStatus == NetworkOnline ->
                            let dUi :: DiffUiMessages
                                dUi = env.messages.diffUi
                            in  case buildForkDocumentRequest
                                    env.messages.untitledDocument
                                    dUi.historyForkTitleSuffixPrefix
                                    dUi.historyForkTitleSuffixSuffix
                                    dUi.historyForkDefaultNoteSuffix
                                    srcDoc
                                    detail of
                                    Left vErr ->
                                        modifyDeviceM (\ d -> d { lastError = Just (formatValidationError env.messages vErr) })
                                    Right createReq -> do
                                        modifyWorkspaceWithDeviceM $ \ d w ->
                                            ( d { lastError = Nothing, statusNotice = Nothing }
                                            , w { revisionHistory = w.revisionHistory { isForkingRev = True } }
                                            )
                                        withAuthedApi env (\ api -> RevisionDiffAct . RevisionForked st.device.authSessionSeq <$> createDocument api session.csrfToken createReq)
                    _ -> pure ()
        _ -> pure ()

-- | 解決済み 3-way マージ結果を別名の新規文書として保存する (@POST /api/documents@; M68 Phase 2)。
executeSaveMergedAsNew :: ClientEnv -> Effect () () ClientState ClientAction
executeSaveMergedAsNew env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws -> case (authModeSession mode, ws.activeModal) of
            (Just session, Just (ModalConflictMerge (MergeReady ms)))
                | st.device.networkStatus == NetworkOnline
                    && not ms.isSavingMerge
                    && not ms.isSavingAsNew
                    && not ws.isCreatingDocument
                    && not ws.isImportingDocument ->
                    case buildMergeSaveAsNewRequest
                            env.messages.untitledDocument
                            env.messages.diffUi.mergeSaveAsNewTitleSuffix
                            env.messages.diffUi.mergeSaveAsNewNoteSuffix
                            ms of
                        Left (Left _) ->
                            modifyDeviceM (\ d -> d { lastError = Just env.messages.errMergeUnresolved })
                        Left (Right vErr) ->
                            modifyDeviceM (\ d -> d { lastError = Just (formatValidationError env.messages vErr) })
                        Right createReq -> do
                            let fromTrash :: Bool
                                fromTrash = ws.filterState.status == StatusTrashed
                            modifyWorkspaceWithDeviceM $ \ d w ->
                                ( d { lastError = Nothing }
                                , w
                                    { activeModal                  = Just (ModalConflictMerge (MergeReady ms { isSavingAsNew = True }))
                                    , isCreatingDocument           = True
                                    , pendingListReloadAfterCreate = fromTrash
                                    }
                                )
                            withAuthedApi env (\ api -> DraftCenterMergeAct . MergedSavedAsNew st.device.authSessionSeq ms.docId <$> createDocument api session.csrfToken createReq)
            _ -> pure ()
        _ -> pure ()

-- | 指定文書をオンライン API またはオフラインフォールバックで複製する。
executeDuplicateDocument :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
executeDuplicateDocument env targetId = do
    st <- get
    case st.session of
        SessionWorkspace mode ws ->
            let uid :: UserId
                uid = authModeUserId mode
            in  case authModeSession mode of
                    Just session
                        | st.device.networkStatus == NetworkOnline ->
                            let overlayIfPending :: Document -> Document
                                overlayIfPending d = case Map.lookup targetId ws.pendingSaves of
                                    Just ps | ps.ownerId == uid -> overlayPendingSaveOnDocument ps d
                                    _                           -> d

                                mInMemoryDoc :: Maybe Document
                                mInMemoryDoc = case ws.activeEditor of
                                    Just ed | ed.selectedDoc.id == targetId -> Just ed.selectedDoc
                                    _
                                        | isLocalDocumentId targetId ->
                                            case lruLookup targetId ws.cachedDocLru of
                                                Just cd | cd.ownerId == uid -> Just (overlayIfPending cd.document)
                                                _ -> case Map.lookup targetId ws.pendingSaves of
                                                    Just ps | ps.ownerId == uid -> Just (documentFromPendingSave ps)
                                                    _                           -> Nothing
                                        | otherwise -> Nothing
                            in  case mInMemoryDoc of
                                    Just srcDoc
                                        | isTrashed srcDoc -> pure ()
                                        | otherwise ->
                                            case buildDuplicateDocumentRequest env.messages.organizeUi.duplicateUntitledLabel env.messages.organizeUi.duplicateTitleSuffix srcDoc of
                                                Left vErr ->
                                                    modifyDeviceM (\ d -> d { lastError = Just (formatValidationError env.messages vErr) })
                                                Right createReq -> do
                                                    modifyWorkspaceWithDeviceM $ \ d w ->
                                                        ( d { lastError = Nothing, statusNotice = Nothing }
                                                        , w { duplicatingDocId = Just targetId }
                                                        )
                                                    withAuthedApi env (\ api -> DocumentsAct . DocumentDuplicated st.device.authSessionSeq <$> createDocument api session.csrfToken createReq)
                                    Nothing
                                        | isLocalDocumentId targetId ->
                                            duplicateDocumentOffline env uid targetId
                                        | otherwise -> do
                                            modifyWorkspaceWithDeviceM $ \ d w ->
                                                ( d { lastError = Nothing, statusNotice = Nothing }
                                                , w { duplicatingDocId = Just targetId }
                                                )
                                            withAuthedApi env (\ api -> DocumentsAct . DuplicateSourceLoaded st.device.authSessionSeq targetId <$> getDocument api targetId)
                    _ -> duplicateDocumentOffline env uid targetId
        _ -> pure ()

-- | オフライン時にキャッシュ／未同期保存から元文書を取得してローカル複製フローを開始する。
duplicateDocumentOffline :: ClientEnv -> UserId -> DocumentId -> Effect () () ClientState ClientAction
duplicateDocumentOffline env uid targetId = do
    st <- get
    case workspaceMaybe st of
        Nothing -> pure ()
        Just ws ->
            let overlayIfPending :: Document -> Document
                overlayIfPending d = case Map.lookup targetId ws.pendingSaves of
                    Just ps | ps.ownerId == uid -> overlayPendingSaveOnDocument ps d
                    _                           -> d

                mDoc :: Maybe Document
                mDoc = case ws.activeEditor of
                    Just ed | ed.selectedDoc.id == targetId -> Just ed.selectedDoc
                    _ -> case lruLookup targetId ws.cachedDocLru of
                        Just cd | cd.ownerId == uid -> Just (overlayIfPending cd.document)
                        _ -> case Map.lookup targetId ws.pendingSaves of
                            Just ps | ps.ownerId == uid -> Just (documentFromPendingSave ps)
                            _                           -> Nothing
            in  case mDoc of
                    Just doc
                        | isTrashed doc ->
                            modifyWorkspaceM (\ w -> w { duplicatingDocId = Nothing })
                        | otherwise ->
                            createLocalDuplicateFromDoc env uid doc
                    Nothing -> do
                        modifyWorkspaceWithDeviceM $ \ d w ->
                            ( d { lastError = Nothing, statusNotice = Nothing }
                            , w { duplicatingDocId = Just targetId }
                            )
                        io (DocumentsAct . OfflineDuplicateSourceLoaded st.device.authSessionSeq targetId <$> env.offlineStore.getCachedDocument uid targetId)

-- | 元文書から複製用ペイロードを生成し、オフライン新規文書としてローカル作成する。
createLocalDuplicateFromDoc :: ClientEnv -> UserId -> Document -> Effect () () ClientState ClientAction
createLocalDuplicateFromDoc env uid sourceDoc = do
    st <- get
    case buildDuplicateDocumentRequest env.messages.organizeUi.duplicateUntitledLabel env.messages.organizeUi.duplicateTitleSuffix sourceDoc of
        Left vErr ->
            modifyWorkspaceWithDeviceM $ \ d w ->
                ( d { lastError = Just (formatValidationError env.messages vErr) }
                , w { duplicatingDocId = Nothing }
                )
        Right createReq -> do
            let authSeq :: SessionSeq
                authSeq = st.device.authSessionSeq

                nextLocalSeq :: Int
                nextLocalSeq = st.device.localDocSeq + 1
            modifyWorkspaceWithDeviceM $ \ d w ->
                ( d
                    { localDocSeq  = nextLocalSeq
                    , lastError    = Nothing
                    , statusNotice = Nothing
                    }
                , w { duplicatingDocId = Just sourceDoc.id }
                )
            io $ do
                now <- env.getCurrentUtcTime
                case mkLocalDocumentId now nextLocalSeq of
                    Left vErr ->
                        pure (DocumentsAct (DocumentDuplicated authSeq (Left (ClientValidationError vErr))))
                    Right localId ->
                        let localDoc :: Document
                            localDoc = Document
                                { summary = DocumentSummary
                                    { id        = localId
                                    , title     = createReq.title
                                    , format    = createReq.format
                                    , folder    = createReq.folder
                                    , tags      = createReq.tags
                                    , lifecycle = DocActive False
                                    , revision  = initialRevisionNumber
                                    , createdAt = now
                                    , updatedAt = now
                                    }
                                , body = createReq.body
                                }

                            pendingItem :: PendingSyncSave
                            pendingItem = PendingSyncSave
                                { docId         = localId
                                , ownerId       = uid
                                , title         = createReq.title
                                , body          = createReq.body
                                , format        = createReq.format
                                , folder        = createReq.folder
                                , tags          = createReq.tags
                                , isPinned      = Nothing
                                , baseRevision  = initialRevisionNumber
                                , baseUpdatedAt = Nothing
                                , baseMetadata  = Nothing
                                , isLocalCreate = True
                                , queuedAt      = now
                                , revisionNote  = createReq.revisionNote
                                , snapshotLabel = createReq.snapshotLabel
                                }
                        in  pure (DocumentsAct (LocalDocumentDuplicated authSeq localDoc pendingItem))

-- | 現在の表示設定（テーマ・文字サイズ・行間・幅・折り返し・不可視文字等）を DOM と CodeMirror へ即時反映する。
syncDisplaySettingsToDomAndEditor :: ClientEnv -> Effect () () ClientState ClientAction
syncDisplaySettingsToDomAndEditor env = do
    stNow <- get
    let ds :: DisplaySettings
        ds = stNow.device.displaySettings
    io_ $ do
        env.offlineStore.saveDisplaySettings ds
        env.sendEditorCmd (CmdSetShowInvisibles ds.synced.showInvisibles)
        env.sendEditorCmd (CmdSetEditorOptions ds.synced.showLineNumbers ds.synced.lineWrapping ds.synced.typewriterScroll)

-- | 文書を閉じる／一覧へ戻る際に CodeMirror エディタ表示と検索・アウトライン状態をリセットする。
resetEditorForDocumentLeave :: ClientEnv -> Effect () () ClientState ClientAction
resetEditorForDocumentLeave env = do
    stNow <- get
    for_ (workspaceMaybe stNow) $ \ ws -> do
        when ws.macroUiState.macroRecording $ do
            modifyWorkspaceM (\ w -> w { macroUiState = w.macroUiState { macroRecording = False, macroStepCount = 0 } })
            io_ (env.sendEditorCmd CmdMacroStopRecording)
        when (isJust ws.macroUiState.macroActiveReplayId) $ do
            modifyWorkspaceM (\ w -> w { macroUiState = w.macroUiState { macroActiveReplayId = Nothing } })
            io_ (env.sendEditorCmd CmdMacroCancelReplay)
    io_ (env.sendEditorCmd CmdResetEditor)

-- | 登録済み拡張カタログから有効な拡張コマンドキー集合を生成する。
knownExtensionCommandKeys :: ClientState -> Set (ExtensionId, CommandId)
knownExtensionCommandKeys stNow = Set.fromList
    [ (entry.metadata.extensionId, cmd.commandId)
    | entry <- stNow.device.extensionCatalog
    , cmd <- entry.commands
    ]

-- | 現在のカスタムショートカット設定を CodeMirror キーマップブリッジへ同期する。
syncEditorShortcuts :: ClientEnv -> Effect () () ClientState ClientAction
syncEditorShortcuts env = do
    stNow <- get
    io_ (env.sendEditorCmd (CmdSyncShortcuts (buildShortcutSyncPayload env.messages stNow)))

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

-- | 保留中の 'PendingNavigation' に含まれる JS マルチファイルインポートセッションハンドルがあれば解放する。
abortPendingNavHandle :: ClientEnv -> Maybe PendingNavigation -> Effect () () ClientState ClientAction
abortPendingNavHandle env mNav =
    maybe (pure ()) (io_ . env.fileTransfer.abortImportSession) (mNav >>= extractPendingNavImportHandle)

-- | JS 側に保持中のすべてのストリーミング／インポートセッションハンドルを安全に解放する。
abortAllTransferHandles :: ClientEnv -> ClientState -> Effect () () ClientState ClientAction
abortAllTransferHandles env st = for_ (workspaceMaybe st) $ \ ws -> do
    maybe (pure ()) (io_ . env.fileTransfer.abortBulkExport) ws.bulkExport.bulkExportHandle
    maybe (pure ()) (io_ . env.fileTransfer.abortZipExport) ws.backupZip.zipExportHandle
    maybe (pure ()) (io_ . env.fileTransfer.abortZipImport . (.zipHandle)) ws.backupZip.parsedZipArchive
    maybe (pure ()) (io_ . env.fileTransfer.abortImportSession) ws.multiImport.multiImportHandle
    case ws.activeBatchJob of
        Just (JobBulkExportOnline job) -> case job.beoStage of
            BulkOnlineStreaming h _ _               | Just h /= ws.bulkExport.bulkExportHandle -> io_ (env.fileTransfer.abortBulkExport h)
            BulkOnlineBatchFetching h _ _ _         | Just h /= ws.bulkExport.bulkExportHandle -> io_ (env.fileTransfer.abortBulkExport h)
            BulkOnlineLoadingRevs h _ _ _ _         | Just h /= ws.bulkExport.bulkExportHandle -> io_ (env.fileTransfer.abortBulkExport h)
            BulkOnlineLoadingRevDetails h _ _ _ _ _ | Just h /= ws.bulkExport.bulkExportHandle -> io_ (env.fileTransfer.abortBulkExport h)
            _ -> pure ()
        Just (JobBulkExportOffline job) -> case job.befStage of
            BulkOfflineStreaming h _ _ _ | Just h /= ws.bulkExport.bulkExportHandle -> io_ (env.fileTransfer.abortBulkExport h)
            _ -> pure ()
        Just (JobZipExportOnline job) -> case job.zeoStage of
            ZipOnlineStreaming h _ _ _       | Just h /= ws.backupZip.zipExportHandle -> io_ (env.fileTransfer.abortZipExport h)
            ZipOnlineBatchFetching h _ _ _ _ | Just h /= ws.backupZip.zipExportHandle -> io_ (env.fileTransfer.abortZipExport h)
            _ -> pure ()
        Just (JobZipExportOffline job) -> case job.zefStage of
            ZipOfflineStreaming h _ _ _ _ | Just h /= ws.backupZip.zipExportHandle -> io_ (env.fileTransfer.abortZipExport h)
            _ -> pure ()
        Just (JobRestore job) -> case job.rjSource of
            RestoreSourceZip h _ _ | Just h /= fmap (.zipHandle) ws.backupZip.parsedZipArchive -> io_ (env.fileTransfer.abortZipImport h)
            _ -> pure ()
        Just (JobMultiImport job)
            | Just job.handle /= ws.multiImport.multiImportHandle ->
                io_ (env.fileTransfer.abortImportSession job.handle)
        _ -> pure ()
    maybe (pure ()) (io_ . env.fileTransfer.abortImportSession) (pendingNavigationMaybe st >>= extractPendingNavImportHandle)
    maybe (pure ()) (io_ . env.fileTransfer.abortImportSession) (ws.pendingNavAfterSave >>= extractPendingNavImportHandle . snd)

-- | 401 セッション失効を検知した際に同期ロックを解放し、未認証状態へ安全にリセットする。
handleSessionExpired :: ClientEnv -> Effect () () ClientState ClientAction
handleSessionExpired env = do
    st <- get
    abortAllTransferHandles env st
    releaseSyncLockIfHeld env
    modify $ \ s ->
        let expired :: ClientState
            expired = applySessionExpired env.messages s
        in  modifyDevice (\ d -> d { routing = d.routing { pendingDeepLinkDocId = Nothing } }) expired
    when (isNothing (publicShareViewMaybe st)) $
        syncBrowserUrl env HistoryReplace RouteHome
    case st.session of
        SessionWorkspace mode ws | Just ed <- ws.activeEditor -> do
            let uid :: UserId
                uid = authModeUserId mode

                doc :: Document
                doc = ed.selectedDoc
            io_ $ do
                mPending <- if not (isTrashed doc) then env.consumePendingBody else pure Nothing
                let finalDraft :: EditorDraft
                    finalDraft = case mPending of
                        Just p
                            | p.docId == Just (toText doc.id)
                                && p.syncVersion == Just st.device.editorSyncVersion ->
                                EditorDraft
                                    { titleInput  = ed.draft.titleInput
                                    , body        = DocumentBody p.body
                                    , format      = ed.draft.format
                                    , folderInput = ed.draft.folderInput
                                    , tagsInput   = ed.draft.tagsInput
                                    }
                        _ -> ed.draft
                now <- env.getCurrentUtcTime
                let (fallbackOffset, fallbackScroll) = case Map.lookup doc.id ws.cursorPositions of
                        Just pos | pos.ownerId == uid -> (pos.cursorOffset, pos.scrollTop)
                        _                             -> (ed.editorStats.selectionEnd, 0)
                env.offlineStore.flushCursorPosition DocumentCursorPosition
                    { ownerId      = uid
                    , docId        = doc.id
                    , cursorOffset = clampCursorOffsetToBody (toText finalDraft.body) fallbackOffset
                    , scrollTop    = normalizeScrollTop fallbackScroll
                    , updatedAt    = now
                    }
                when (not (isTrashed doc) && isDraftDirty doc finalDraft) $
                    env.draftStorage.saveDraftImmediately (toStoredDraft uid doc finalDraft now)
                env.draftStorage.setActiveDraftContext Nothing
                env.offlineStore.setActiveCursorContext Nothing
                env.offlineStore.deleteCachedAuthProfile
                env.offlineStore.clearUserCachedDocs uid
                env.offlineStore.clearPwaLastOpenedDoc (toText st.device.routing.appBasePath) Nothing Nothing
                env.discardBootPrefetch
                clearApiClientEtagCache env.apiClient
                env.offlineStore.broadcastTabEvent (TabAuthStateChanged Nothing)
                env.sendEditorCmd CmdResetEditor
                env.sendEditorCmd (CmdSetShortcutRecording False)
            syncDisplaySettingsToDomAndEditor env
            syncEditorShortcuts env
            ensureHealthFetchedForUnauth env
        _ -> do
            io_ $ do
                env.draftStorage.setActiveDraftContext Nothing
                env.offlineStore.setActiveCursorContext Nothing
                env.offlineStore.deleteCachedAuthProfile
                for_ (currentUserId st) env.offlineStore.clearUserCachedDocs
                env.offlineStore.clearPwaLastOpenedDoc (toText st.device.routing.appBasePath) Nothing Nothing
                env.discardBootPrefetch
                clearApiClientEtagCache env.apiClient
                env.offlineStore.broadcastTabEvent (TabAuthStateChanged Nothing)
                env.sendEditorCmd CmdResetEditor
                env.sendEditorCmd (CmdSetShortcutRecording False)
            syncDisplaySettingsToDomAndEditor env
            syncEditorShortcuts env
            ensureHealthFetchedForUnauth env

-- | 他タブでのアカウント切替によるユーザー不一致を検知し、表示中データを即座に破棄して再認証を促す。
handleAuthUserMismatch :: ClientEnv -> Effect () () ClientState ClientAction
handleAuthUserMismatch env = do
    st <- get
    let mPrevUid :: Maybe UserId
        mPrevUid = currentUserId st
    abortAllTransferHandles env st
    releaseSyncLockIfHeld env
    modify $ \ s ->
        let resetSt :: ClientState
            resetSt = resetWorkspaceForUnauthenticated
                emptyAuthFormState
                (Just env.messages.errSessionSwitchedOtherTab)
                Nothing
                s
        in  modifyDevice (\ d -> d { routing = d.routing { pendingDeepLinkDocId = Nothing } }) resetSt
    io_ $ do
        for_ mPrevUid env.offlineStore.cancelPendingLocalWrites
        env.draftStorage.setActiveDraftContext Nothing
        env.offlineStore.setActiveCursorContext Nothing
        env.offlineStore.clearPwaLastOpenedDoc (toText st.device.routing.appBasePath) Nothing Nothing
        env.discardBootPrefetch
        clearApiClientEtagCache env.apiClient
        env.sendEditorCmd CmdResetEditor
        env.sendEditorCmd (CmdSetShortcutRecording False)
    syncDisplaySettingsToDomAndEditor env
    syncEditorShortcuts env
    stAfter <- get
    when (isNothing (publicShareViewMaybe stAfter)) $
        syncBrowserUrl env HistoryReplace RouteHome
    ensureHealthFetchedForUnauth env

authedApiClient :: ClientEnv -> ClientState -> ApiClient
authedApiClient env st = withExpectedUserId (currentUserId st) env.apiClient

-- | 現在の認証済みユーザー ID 検証を付与した 'ApiClient' で API 呼び出しを実行する。
withAuthedApi :: ClientEnv -> (ApiClient -> IO ClientAction) -> Effect () () ClientState ClientAction
withAuthedApi env runCall = do
    stCur <- get
    io (runCall (authedApiClient env stCur))

-- | API 応答のセッション世代一致・401 失効・ユーザー不一致を共通検査し、有効な応答のみ後続処理へ渡す。
guardAuthResponse ::
       ClientEnv
    -> SessionSeq
    -> Either ApiClientError a
    -> Effect () () ClientState ClientAction
    -> Effect () () ClientState ClientAction
guardAuthResponse env seqNo eRes onAuthorized = do
    st <- get
    case st.session of
        SessionWorkspace mode _
            | isJust (authModeSession mode) && seqNo == st.device.authSessionSeq -> case eRes of
                Left err | isUnauthorizedError err -> handleSessionExpired env
                Left err | isAuthMismatchError err -> handleAuthUserMismatch env
                _                                  -> onAuthorized
        _ -> pure ()

-- | オンライン認証済み・オフラインキャッシュ認証の双方で受け取る応答のセッション世代一致・401 失効・ユーザー不一致を共通検査する。
guardProfileAuthResponse ::
       ClientEnv
    -> SessionSeq
    -> Either ApiClientError a
    -> Effect () () ClientState ClientAction
    -> Effect () () ClientState ClientAction
guardProfileAuthResponse env seqNo eRes onAuthorized = do
    st <- get
    case st.session of
        SessionWorkspace mode _ | st.device.authSessionSeq == seqNo ->
            case eRes of
                Left err | isAuthMismatchError err                                  -> handleAuthUserMismatch env
                Left err | isUnauthorizedError err && isJust (authModeSession mode) -> handleSessionExpired env
                _                                                                   -> onAuthorized
        _ -> pure ()

-- | 現在のログアウト要求がオフライン状態またはオフラインキャッシュ認証下で行われたかを判定する。
isOfflineLogoutContext :: ClientState -> Bool
isOfflineLogoutContext st =
    st.device.networkStatus == NetworkOffline
        || case st.session of
            SessionWorkspace ModeOffline{} _    -> True
            SessionWorkspace ModeSwrPending{} _ -> True
            _                                   -> False

-- | バージョン情報タブの表示状態と一時メッセージを閉鎖状態へリセットする。
closeVersionInfoState :: VersionInfoModalState -> VersionInfoModalState
closeVersionInfoState vi = vi
    { isCheckingSw           = False
    , confirmingCacheRebuild = False
    , isRebuildingCache      = False
    , fetchSeq               = nextReqSeq vi.fetchSeq
    }

-- | キャッシュ再構築処理が進行中でない場合のみバージョン情報タブ状態をリセットする。
closeVersionInfoIfIdle :: VersionInfoModalState -> VersionInfoModalState
closeVersionInfoIfIdle vi
    | vi.isRebuildingCache = vi
    | otherwise            = closeVersionInfoState vi

-- | 現在の認証・ネットワーク状態からサーバ側バージョン情報の初期読込状態を判定する。
determineServerVersionState :: ClientState -> ServerVersionLoadState
determineServerVersionState st
    | st.device.networkStatus == NetworkOffline = ServerVersionOffline
    | otherwise = case st.session of
        SessionWorkspace mode _
            | isJust (authModeSession mode) -> ServerVersionLoading
            | otherwise                     -> ServerVersionOffline
        _ -> ServerVersionUnauthenticated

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
                        , isCheckingSw           = False
                        , swCheckOutcome         = Nothing
                        , confirmingCacheRebuild = False
                        , isRebuildingCache      = False
                        , cacheRebuildOutcome    = Nothing
                        , fetchSeq               = nextFetchSeq
                        }
                    }
                io ((\ r1 r2 -> VersionInfoAct (VersionDiagnosticsLoaded nextFetchSeq r1 r2)) <$> env.diagnostics.readClientBuildInfo <*> env.diagnostics.readServiceWorkerStatus)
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

-- | 進行中のアカウント変更・キャッシュ再構築がない場合のみ統合設定モーダルを閉じて一時状態を初期化する。
closeSettingsModalIfIdle :: Effect () () ClientState ClientAction
closeSettingsModalIfIdle = modify closeSettingsModalStateIfIdle

-- | 共通文書インスペクタドロワーを閉じた状態へ純粋遷移する（アウトラインキャッシュも解放）。
closeInspectorState :: ClientState -> ClientState
closeInspectorState = modifyWorkspace $ \ ws -> ws
    { inspectorTab = Nothing
    , outline      = ws.outline
        { hasCachedOutline     = False
        , cachedOutlineSource  = ""
        , cachedOutlineEntries = []
        }
    }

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
                    && not ws.revisionHistory.isHistoryOpen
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

-- | バックアップ復元・一括エクスポート・ZIP 出力がいずれも進行中でない場合のみバックアップ／ZIP モーダルを閉じる。
closeBackupZipModalIfIdle :: ClientState -> ClientState
closeBackupZipModalIfIdle s = case workspaceMaybe s of
    Just ws | ws.backupZip.isZipExporting || ws.backupZip.isRestoring || ws.bulkExport.isBulkExporting -> s
    _                                                                                                   -> closeModalIf (== ModalBackupZip) s

-- | ローカルのオフライン認証キャッシュと同期ロックを解放し、未認証画面へ遷移する。
finalizeLocalLogout :: ClientEnv -> Maybe UserId -> NoticePersistence -> Text -> Effect () () ClientState ClientAction
finalizeLocalLogout env mPrevUid persist noticeMsg = do
    stCur <- get
    abortAllTransferHandles env stCur
    releaseSyncLockIfHeld env
    modify $ \ s ->
        let resetSt :: ClientState
            resetSt = resetWorkspaceForUnauthenticated
                emptyAuthFormState
                Nothing
                (Just (persist, noticeMsg))
                s
        in  modifyDevice (\ d -> d { routing = d.routing { pendingDeepLinkDocId = Nothing } }) resetSt
    io_ $ do
        env.draftStorage.setActiveDraftContext Nothing
        env.offlineStore.setActiveCursorContext Nothing
        maybe
            env.offlineStore.deleteCachedAuthProfile
            env.offlineStore.clearUserOfflineData
            mPrevUid
        env.offlineStore.clearPwaLastOpenedDoc (toText stCur.device.routing.appBasePath) Nothing Nothing
        env.discardBootPrefetch
        clearApiClientEtagCache env.apiClient
        env.offlineStore.broadcastTabEvent (TabAuthStateChanged Nothing)
        env.sendEditorCmd CmdResetEditor
        env.sendEditorCmd (CmdSetShortcutRecording False)
    syncDisplaySettingsToDomAndEditor env
    syncEditorShortcuts env
    stAfter <- get
    when (isNothing (publicShareViewMaybe stAfter)) $
        syncBrowserUrl env HistoryReplace RouteHome
    ensureHealthFetchedForUnauth env

-- | サーバへログアウト API を送信し（オフライン時は即時ローカル終了）、セッションを破棄する。
executeLogout :: ClientEnv -> Effect () () ClientState ClientAction
executeLogout env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws | not ws.isLoggingOut -> case authModeSession mode of
            Just session ->
                if st.device.networkStatus == NetworkOffline
                    then modifyWorkspaceM (\ w -> w { activeConfirm = Just (DlgPendingNav NavLogout) })
                    else do
                        modifyWorkspaceWithDeviceM $ \ d w ->
                            ( d { lastError = Nothing, statusNotice = Nothing }
                            , w { isLoggingOut = True }
                            )
                        withAuthedApi env (\ api -> AuthAct . LoggedOut st.device.authSessionSeq <$> logoutUser api session.csrfToken)
            Nothing ->
                modifyWorkspaceM (\ w -> w { activeConfirm = Just (DlgPendingNav NavLogout) })
        _ -> pure ()

-- | 現在選択中文書の編集中ドラフト（本文＋メタデータ）を IndexedDB のローカルドラフト領域へ同期保存する。
syncLocalDraftForCurrentState :: ClientEnv -> Effect () () ClientState ClientAction
syncLocalDraftForCurrentState env = syncLocalDraftWith env False

-- | タイトル・形式・フォルダ・タグ等のメタデータ入力時は、5 MiB 本文の毎打鍵 JSON 化を避けて
-- 軽量メタデータパッチ ('scheduleSaveDraftMeta') のみを JS ドラフトブリッジへ送る。
syncLocalDraftMetaForCurrentState :: ClientEnv -> Effect () () ClientState ClientAction
syncLocalDraftMetaForCurrentState env = syncLocalDraftWith env True

syncLocalDraftWith :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
syncLocalDraftWith env isMetaOnly = do
    st <- get
    case st.session of
        SessionWorkspace mode ws | Just ed <- ws.activeEditor, not (isTrashed ed.selectedDoc) ->
            let uid :: UserId
                uid = authModeUserId mode

                doc :: Document
                doc = ed.selectedDoc
            in  if ed.bodyDirty || ed.metaDirty
                    then do
                        let provisional :: StoredDraft
                            provisional = toStoredDraft uid doc ed.draft doc.updatedAt
                        modifyWorkspaceM $ \ w -> w
                            { storedDrafts     = Map.insert doc.id provisional w.storedDrafts
                            , draftSyncState   = DraftSyncPending
                            , staleDraftPrompt = Nothing
                            }
                        io_ $ do
                            now <- env.getCurrentUtcTime
                            let sd = toStoredDraft uid doc ed.draft now
                            if isMetaOnly
                                then env.draftStorage.scheduleSaveDraftMeta sd
                                else env.draftStorage.scheduleSaveDraft sd
                    else do
                        modifyWorkspaceM $ \ w -> w
                            { storedDrafts       = Map.delete doc.id w.storedDrafts
                            , draftSyncState     = DraftSyncIdle
                            , restoredDraftDocId = Nothing
                            }
                        io_ (env.draftStorage.deleteStoredDraft uid doc.id)
        _ -> pure ()

-- | 現在選択中文書のドラフトを検証し、オンライン保存またはオフライン未同期保存キュー投入を実行する。
triggerSaveCurrentDocument :: ClientEnv -> Effect () () ClientState ClientAction
triggerSaveCurrentDocument env =
    triggerSaveCurrentDocumentWithRevisionMeta env Nothing Nothing

-- | 任意のリビジョンメモ・名前付きスナップショットラベル付きで現在選択中文書を保存する (M68 Phase 1)。
triggerSaveCurrentDocumentWithRevisionMeta ::
       ClientEnv
    -> Maybe RevisionNote
    -> Maybe SnapshotLabel
    -> Effect () () ClientState ClientAction
triggerSaveCurrentDocumentWithRevisionMeta env mNote mLabel = do
    st <- get
    case st.session of
        SessionWorkspace mode ws ->
            let mergeAllowsSave :: Bool
                mergeAllowsSave = case ws.activeModal of
                    Just (ModalConflictMerge (MergeReady ms)) ->
                        fmap snd ws.pendingNavAfterSave == Just NavSaveMergedAsNew
                            && not ms.isSavingMerge
                            && not ms.isSavingAsNew
                    Just (ModalConflictMerge MergeLoading{}) -> False
                    _ -> True
            in  case ws.activeEditor of
                    Just ed | authModeIsSwrPending mode ->
                        when (not (isTrashed ed.selectedDoc) && (isCurrentDocumentDirty st || isDraftDirty ed.selectedDoc ed.draft)) $
                            modifyWorkspaceM (\ w -> w { workspaceLoad = w.workspaceLoad { swrPendingSave = True } })
                    Just ed
                        | not (isTrashed ed.selectedDoc)
                            && ( isCurrentDocumentDirty st
                                    || isDraftDirty ed.selectedDoc ed.draft
                                    || ( st.device.networkStatus == NetworkOnline
                                            && isJust (authModeSession mode)
                                            && (isLocalDocumentId ed.selectedDoc.id || Map.member ed.selectedDoc.id ws.pendingSaves)
                                       )
                               )
                            && isNothing ws.activeSave
                            && isNothing ws.restoringRevisionDoc
                            && mergeAllowsSave
                            && ws.syncingDocId /= Just ed.selectedDoc.id -> do
                            let doc :: Document
                                doc = ed.selectedDoc

                                (stHooked0, changedHooks) =
                                    if null ws.extRuntime.saveHookCommands
                                        then (st, 0)
                                        else runSaveHooksBeforeSave env.extensions st
                                hadStaleDiags :: Bool
                                hadStaleDiags = changedHooks > 0 && not (null (maybe [] (.extRuntime.lintDiagnostics) (workspaceMaybe stHooked0)))
                                stAfterHooks :: ClientState
                                stAfterHooks =
                                    if hadStaleDiags
                                        then modifyWorkspace (\ w -> w { extRuntime = w.extRuntime { lintDiagnostics = [] } }) stHooked0
                                        else stHooked0
                                hookedDraft :: EditorDraft
                                hookedDraft = activeDraftOrEmpty stAfterHooks
                                pendingSavesAfter :: Map DocumentId PendingSyncSave
                                pendingSavesAfter = maybe Map.empty (.pendingSaves) (workspaceMaybe stAfterHooks)
                                pendingNavAfter :: Maybe (DocumentId, PendingNavigation)
                                pendingNavAfter = workspaceMaybe stAfterHooks >>= (.pendingNavAfterSave)
                            when (changedHooks > 0) $ do
                                modify (const stAfterHooks)
                                syncLocalDraftForCurrentState env
                                syncEditorFromCurrentState env False
                                when hadStaleDiags (io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale [])))
                            case validateEditorDraft hookedDraft of
                                Left vErr -> do
                                    abortPendingNavHandle env (fmap snd pendingNavAfter)
                                    modifyWorkspaceWithDeviceM $ \ d w ->
                                        ( d { lastError = Just (formatValidationError env.messages vErr) }
                                        , w { pendingNavAfterSave = Nothing }
                                        )
                                Right updateReq ->
                                    case currentAuthSession stAfterHooks of
                                        Just session | stAfterHooks.device.networkStatus == NetworkOnline -> do
                                            let isLocalNew :: Bool
                                                isLocalNew =
                                                    isLocalDocumentId doc.id
                                                        || maybe False (.isLocalCreate) (Map.lookup doc.id pendingSavesAfter)
                                            modifyWorkspaceWithDeviceM $ \ d w ->
                                                ( d { lastError = Nothing, statusNotice = Nothing }
                                                , w
                                                    { activeSave = Just ActiveSaveOp
                                                        { docId         = doc.id
                                                        , sentDraft     = hookedDraft
                                                        , baseDocument  = doc
                                                        , revisionNote  = mNote
                                                        , snapshotLabel = mLabel
                                                        }
                                                    }
                                                )
                                            if isLocalNew
                                                then
                                                    let createReq :: CreateDocumentRequest
                                                        createReq = CreateDocumentRequest
                                                            { title         = updateReq.title
                                                            , body          = updateReq.body
                                                            , format        = updateReq.format
                                                            , folder        = updateReq.folder
                                                            , tags          = updateReq.tags
                                                            , isPinned      = doc.isPinned
                                                            , revisionNote  = mNote <|> (Map.lookup doc.id pendingSavesAfter >>= (.revisionNote))
                                                            , snapshotLabel = mLabel <|> (Map.lookup doc.id pendingSavesAfter >>= (.snapshotLabel))
                                                            }
                                                    in  withAuthedApi env (\ api -> DocumentsAct . DocumentSaved stAfterHooks.device.authSessionSeq doc.id <$> createDocumentWithIdempotencyKey api session.csrfToken (Just (toText doc.id)) createReq)
                                                else
                                                    let expectedRev :: RevisionNumber
                                                        expectedRev = case Map.lookup doc.id pendingSavesAfter of
                                                            Just prev -> prev.baseRevision
                                                            Nothing   -> doc.revision

                                                        expectedUpdatedAt :: Maybe UTCTime
                                                        expectedUpdatedAt = case Map.lookup doc.id pendingSavesAfter of
                                                            Just prev -> prev.baseUpdatedAt <|> Just doc.updatedAt
                                                            Nothing   -> Just doc.updatedAt

                                                        reqWithRev :: UpdateDocumentRequest
                                                        reqWithRev = UpdateDocumentRequest
                                                            { title         = updateReq.title
                                                            , body          = updateReq.body
                                                            , format        = updateReq.format
                                                            , folder        = updateReq.folder
                                                            , tags          = updateReq.tags
                                                            , isPinned      = Map.lookup doc.id pendingSavesAfter >>= (.isPinned)
                                                            , baseRevision  = Just expectedRev
                                                            , baseUpdatedAt = expectedUpdatedAt
                                                            , revisionNote  = mNote <|> (Map.lookup doc.id pendingSavesAfter >>= (.revisionNote))
                                                            , snapshotLabel = mLabel <|> (Map.lookup doc.id pendingSavesAfter >>= (.snapshotLabel))
                                                            }
                                                    in  withAuthedApi env (\ api -> DocumentsAct . DocumentSaved stAfterHooks.device.authSessionSeq doc.id <$> updateDocument api session.csrfToken doc.id reqWithRev)
                                        _ -> queueOfflineDraftSaveWithRevisionMeta env doc.id (Just doc) hookedDraft mNote mLabel
                    _ -> do
                        abortPendingNavHandle env (fmap snd ws.pendingNavAfterSave)
                        modifyWorkspaceM (\ w -> w { pendingNavAfterSave = Nothing, savedSearch = w.savedSearch { pendingSearchJump = Nothing } })
        _ -> pure ()

-- | 取得・保存済み文書を IndexedDB のオフラインキャッシュへ格納し、メモリ内 LRU キャッシュも更新する。
cacheDocumentLocally :: ClientEnv -> Document -> Effect () () ClientState ClientAction
cacheDocumentLocally env doc = do
    st <- get
    for_ (currentUserId st) $ \ uid -> do
        let provisional :: CachedDocument
            provisional = CachedDocument
                { ownerId  = uid
                , document = doc
                , cachedAt = doc.updatedAt
                }
        modify (insertCachedDocWithLru provisional)
        io $ do
            now <- env.getCurrentUtcTime
            OfflineSyncAct . CachedDocWriteChecked st.device.authSessionSeq <$> env.offlineStore.putCachedDocument CachedDocument
                { ownerId  = provisional.ownerId
                , document = provisional.document
                , cachedAt = now
                }

-- | 同期競合対象文書がサーバ側でゴミ箱移動済みになったことを競合レコードへ記録する。
markConflictInTrash :: ClientEnv -> DocumentId -> SyncConflict -> Effect () () ClientState ClientAction
markConflictInTrash env docId conflict = do
    st <- get
    let updatedConflict :: SyncConflict
        updatedConflict = conflict
            { kind   = ConflictInTrash
            , reason = env.messages.errSyncInTrashReason
            }
        isConflictModalForDoc :: ActiveModal -> Bool
        isConflictModalForDoc (ModalConflictMerge (MergeLoading _ mid)) = mid == docId
        isConflictModalForDoc (ModalConflictMerge (MergeReady ms))      = ms.docId == docId
        isConflictModalForDoc _                                         = False
    modify $ \ s ->
        closeModalIf isConflictModalForDoc
            $ modifyWorkspaceWithDevice
                (\ d w ->
                    ( d { lastError = Just env.messages.errSyncInTrashReason }
                    , w
                        { syncConflicts        = Map.insert docId updatedConflict w.syncConflicts
                        , pendingOfflineWrites = w.pendingOfflineWrites + 1
                        }
                    )
                )
                s
    io $ do
        for_ (currentUserId st) $ \ uid ->
            env.offlineStore.clearPwaLastOpenedDoc (toText st.device.routing.appBasePath) (Just uid) (Just docId)
        eWrite <- env.offlineStore.putSyncConflict updatedConflict
        when (isRight eWrite) $
            for_ (currentUserId st) (env.offlineStore.broadcastTabEvent . TabPendingUpdated)
        pure (OfflineSyncAct (OfflineWriteChecked st.device.authSessionSeq (Just docId) eWrite))

-- | 競合中のローカル編集内容をエディタへ再適用し、ブラウザ URL・CodeMirror・ローカルドラフトを同期する。
-- 別文書から遷移した場合に前文書の 'ModePreview' や 'splitFallbackSuppressed' が漏洩しないよう、
-- 同一 Markdown 文書の広幅 'ModeSplit' 以外は編集可能な 'ModeEdit' へ揃える。
applyConflictToEditor :: ClientEnv -> Document -> SyncConflict -> Effect () () ClientState ClientAction
applyConflictToEditor env baseDoc conflict = do
    let localDraft :: EditorDraft
        localDraft = draftFromPendingSave conflict.localSave
    modify $ \ s ->
        let isSameDoc :: Bool
            isSameDoc = selectedDocId s == Just baseDoc.id

            isNarrow :: Bool
            isNarrow = s.device.isNarrowViewport || s.device.isCompactViewport
        in  syncAllDirtyFlags
                (modifyWorkspaceWithDevice
                    (\ d w ->
                        let nextMode :: EditorViewMode
                            nextMode =
                                if isSameDoc
                                    && w.editorViewMode == ModeSplit
                                    && not isNarrow
                                    then ModeSplit
                                    else ModeEdit
                        in  ( d
                                { routing = d.routing
                                    { openingHistoryMode   = Nothing
                                    , openingFromDeepLink  = False
                                    , pendingDeepLinkDocId = Nothing
                                    }
                                , editorSyncVersion = d.editorSyncVersion + 1
                                , lastError         = Nothing
                                }
                            , w
                                { openingDocumentId       = Nothing
                                , autoOpeningDraftId      = Nothing
                                , activeEditor            = Just (mkActiveEditor baseDoc localDraft (computeTextStats (toText localDraft.body)))
                                , restoredDraftDocId      = Nothing
                                , staleDraftPrompt        = Nothing
                                , editorViewMode          = nextMode
                                , splitFallbackSuppressed = False
                                , revisionHistory         = resetRevisionHistory w.revisionHistory
                                , inspectorTab            = Nothing
                                , extRuntime              = w.extRuntime
                                    { lintDiagnostics = []
                                    , lastLintCommand = Nothing
                                    }
                                , quickPalette            = w.quickPalette
                                    { commandPaletteQuery = ""
                                    }
                                , mobilePane              = PaneEditor
                                }
                            )
                    )
                    s
                )
                & closeDiffBeforeSaveModal
                & closeModalIf (\ m -> m == ModalCommandPalette || m == ModalExport || isExtParamPromptModal m)
    syncBrowserUrl env HistoryPush (RouteDocument baseDoc.id)
    syncEditorFromCurrentState env True
    syncLocalDraftForCurrentState env

resolveDocumentForOfflineOp :: DocumentId -> Maybe Document -> WorkspaceState -> Maybe Document
resolveDocumentForOfflineOp docId mFallbackDoc ws =
    case ws.activeEditor of
        Just ed | ed.selectedDoc.id == docId -> Just ed.selectedDoc
        _ -> case fmap (.document) (lruLookup docId ws.cachedDocLru) of
            Just cachedDoc -> Just cachedDoc
            Nothing        -> case mFallbackDoc of
                Just fbDoc | fbDoc.id == docId -> Just fbDoc
                _                              -> Nothing

-- | オフラインまたはネットワーク失敗時に現在の編集ドラフトを未同期保存キュー ('PendingSyncSave') へ積む。
queueOfflineDraftSave :: ClientEnv -> DocumentId -> Maybe Document -> EditorDraft -> Effect () () ClientState ClientAction
queueOfflineDraftSave env docId mFallbackDoc targetDraft =
    queueOfflineDraftSaveWithRevisionMeta env docId mFallbackDoc targetDraft Nothing Nothing

queueOfflineDraftSaveWithRevisionMeta ::
       ClientEnv
    -> DocumentId
    -> Maybe Document
    -> EditorDraft
    -> Maybe RevisionNote
    -> Maybe SnapshotLabel
    -> Effect () () ClientState ClientAction
queueOfflineDraftSaveWithRevisionMeta env docId mFallbackDoc targetDraft mNote mLabel = do
    st <- get
    case st.session of
        SessionWorkspace mode ws ->
            let uid :: UserId
                uid = authModeUserId mode
            in  case resolveDocumentForOfflineOp docId mFallbackDoc ws of
                    Just doc ->
                        case validateEditorDraft targetDraft of
                            Left vErr -> do
                                abortPendingNavHandle env (fmap snd ws.pendingNavAfterSave)
                                modifyWorkspaceWithDeviceM $ \ d w ->
                                    ( d { lastError = Just (formatValidationError env.messages vErr) }
                                    , w { pendingNavAfterSave = Nothing, savedSearch = w.savedSearch { pendingSearchJump = Nothing } }
                                    )
                            Right validReq -> do
                                let baseRev :: RevisionNumber
                                    baseRev = case Map.lookup doc.id ws.pendingSaves of
                                        Just prev -> prev.baseRevision
                                        Nothing   -> doc.revision

                                    baseUpdAt :: Maybe UTCTime
                                    baseUpdAt = case Map.lookup doc.id ws.pendingSaves of
                                        Just prev -> prev.baseUpdatedAt <|> Just doc.updatedAt
                                        Nothing   -> Just doc.updatedAt

                                    baseMeta :: Maybe BaseMetadataSnapshot
                                    baseMeta = mergeBaseMetadata
                                        (Map.lookup doc.id ws.pendingSaves >>= (.baseMetadata))
                                        (Just (BaseMetadataSnapshot doc.folder doc.tags (Just doc.isPinned)))

                                    pendingItem :: PendingSyncSave
                                    pendingItem = PendingSyncSave
                                        { docId         = doc.id
                                        , ownerId       = uid
                                        , title         = validReq.title
                                        , body          = validReq.body
                                        , format        = validReq.format
                                        , folder        = validReq.folder
                                        , tags          = validReq.tags
                                        , isPinned      = Map.lookup doc.id ws.pendingSaves >>= (.isPinned)
                                        , baseRevision  = baseRev
                                        , baseUpdatedAt = baseUpdAt
                                        , baseMetadata  = baseMeta
                                        , isLocalCreate =
                                            isLocalDocumentId doc.id
                                                || maybe False (.isLocalCreate) (Map.lookup doc.id ws.pendingSaves)
                                        , queuedAt      = doc.updatedAt
                                        , revisionNote  = mNote <|> (Map.lookup doc.id ws.pendingSaves >>= (.revisionNote))
                                        , snapshotLabel = mLabel <|> (Map.lookup doc.id ws.pendingSaves >>= (.snapshotLabel))
                                        }

                                    -- ローカル表示とオフラインキャッシュを更新しつつ、サーバ確定リビジョン番号は維持する
                                    localDoc :: Document
                                    localDoc = Document
                                        { summary = DocumentSummary
                                            { id        = doc.id
                                            , title     = validReq.title
                                            , format    = validReq.format
                                            , folder    = validReq.folder
                                            , tags      = validReq.tags
                                            , lifecycle = doc.lifecycle
                                            , revision  = doc.revision
                                            , createdAt = doc.createdAt
                                            , updatedAt = doc.updatedAt
                                            }
                                        , body = validReq.body
                                        }

                                    isSameSelected :: Bool
                                    isSameSelected = selectedDocId st == Just doc.id

                                    mergedDraft :: EditorDraft
                                    mergedDraft =
                                        if isSameSelected
                                            then mergeDraftAfterSave targetDraft (draftFromDocument localDoc) (activeDraftOrEmpty st)
                                            else activeDraftOrEmpty st

                                    stillDirty :: Bool
                                    stillDirty = isSameSelected && isDraftDirty localDoc mergedDraft

                                    summary :: DocumentSummary
                                    summary = toDocumentSummary localDoc

                                    nextSummaries :: [DocumentSummary]
                                    nextSummaries = case ws.filterState.status of
                                        StatusTrashed -> ws.documentSummaries
                                        _             ->
                                            if any (\ item -> item.id == doc.id) ws.documentSummaries
                                                then sortDocumentSummaries ws.filterState.sortOrder
                                                    (summary : filter (\ item -> item.id /= doc.id) ws.documentSummaries)
                                                else ws.documentSummaries

                                    nextCached :: CachedDocument
                                    nextCached = CachedDocument
                                        { ownerId  = uid
                                        , document = localDoc
                                        , cachedAt = doc.updatedAt
                                        }

                                    nextQueue :: Map DocumentId PendingSyncSave
                                    nextQueue = enqueuePendingSave pendingItem ws.pendingSaves

                                    prevPending :: Maybe PendingSyncSave
                                    prevPending = Map.lookup doc.id ws.pendingSaves
                                modify $ \ s ->
                                    let withCache :: ClientState
                                        withCache = insertCachedDocWithLru nextCached
                                            $ (if isSameSelected then syncDirtyFlagsKeepPending else id)
                                            $ modifyWorkspaceWithDevice
                                                (\ d w ->
                                                    ( d { lastError = Nothing }
                                                    , w
                                                        { activeEditor         = if isSameSelected
                                                            then fmap (\ ed -> ed { selectedDoc = localDoc, draft = mergedDraft }) w.activeEditor
                                                            else w.activeEditor
                                                        , documentSummaries    = nextSummaries
                                                        , pendingSaves         = nextQueue
                                                        , pendingOfflineWrites = w.pendingOfflineWrites + 1
                                                        , pendingSaveRollbacks = Map.insertWith (\ _ old -> old) doc.id (doc, prevPending) w.pendingSaveRollbacks
                                                        , syncSkippedDocIds    = Set.delete doc.id w.syncSkippedDocIds
                                                        , storedDrafts         = if stillDirty then w.storedDrafts else Map.delete doc.id w.storedDrafts
                                                        , draftSyncState       = if not isSameSelected then w.draftSyncState else if stillDirty then DraftSyncPending else DraftSyncIdle
                                                        , restoredDraftDocId   = if not isSameSelected || stillDirty then w.restoredDraftDocId else Nothing
                                                        , staleDraftPrompt     = if isSameSelected then Nothing else w.staleDraftPrompt
                                                        }
                                                    )
                                                )
                                                s
                                            & (if isSameSelected then closeDiffBeforeSaveModal else id)
                                            & setAutoDismissNotice env.messages.noticeSavedOffline
                                    in  case withCache.session of
                                            SessionWorkspace mC wsC
                                                | wsC.isServingOfflineCache || withCache.device.networkStatus == NetworkOffline || isNothing (authModeSession mC) ->
                                                    let cachedFolderRes :: FolderListResponse
                                                        cachedFolderRes = collectFolderListFromSummaries uid wsC.filterState.status wsC.cachedDocSummaries
                                                    in  withCache
                                                            { session = SessionWorkspace mC wsC
                                                                { availableFolders     = cachedFolderRes.folders
                                                                , folderCountsResponse = cachedFolderRes
                                                                }
                                                            }
                                            _ -> withCache
                                io $ do
                                    now <- env.getCurrentUtcTime
                                    let storedPending :: PendingSyncSave
                                        storedPending = pendingItem { queuedAt = now }
                                    eWrite <- env.offlineStore.putPendingSave storedPending
                                    eCache <- env.offlineStore.putCachedDocument CachedDocument
                                        { ownerId  = nextCached.ownerId
                                        , document = nextCached.document
                                        , cachedAt = now
                                        }
                                    when (isRight eWrite && not stillDirty) (env.draftStorage.deleteStoredDraft uid doc.id)
                                    when (isRight eWrite) (env.offlineStore.broadcastTabEvent (TabPendingUpdated uid))
                                    pure (OfflineSyncAct (PendingSavePersisted st.device.authSessionSeq doc.id now eWrite eCache))
                                when stillDirty (syncLocalDraftForCurrentState env)
                    Nothing -> do
                        abortPendingNavHandle env (fmap snd ws.pendingNavAfterSave)
                        modifyWorkspaceM (\ w -> w { pendingNavAfterSave = Nothing, savedSearch = w.savedSearch { pendingSearchJump = Nothing } })
        _ -> pure ()

-- | 保存時 409 競合発生時のローカルドラフト内容を 'SyncConflict' として IndexedDB へ退避する。
stashSaveConflictFromDraft :: ClientEnv -> DocumentId -> Maybe Document -> EditorDraft -> ConflictKind -> Text -> Effect () () ClientState ClientAction
stashSaveConflictFromDraft env docId mFallbackDoc targetDraft =
    stashSaveConflictFromDraftWithMeta env docId mFallbackDoc targetDraft Nothing Nothing

-- | リビジョンメモ・スナップショット名を引き継ぎつつ、保存時競合のローカルドラフト内容を 'SyncConflict' として退避する (M68 Phase 1)。
stashSaveConflictFromDraftWithMeta ::
       ClientEnv
    -> DocumentId
    -> Maybe Document
    -> EditorDraft
    -> Maybe RevisionNote
    -> Maybe SnapshotLabel
    -> ConflictKind
    -> Text
    -> Effect () () ClientState ClientAction
stashSaveConflictFromDraftWithMeta env docId mFallbackDoc targetDraft mNote mLabel conflictKind reasonText = do
    st <- get
    case st.session of
        SessionWorkspace mode ws ->
            let uid :: UserId
                uid = authModeUserId mode
            in  case resolveDocumentForOfflineOp docId mFallbackDoc ws of
                    Just doc ->
                        case validateEditorDraft targetDraft of
                            Left _ -> pure ()
                            Right validReq -> do
                                let baseRev :: RevisionNumber
                                    baseRev = case Map.lookup doc.id ws.pendingSaves of
                                        Just prev -> prev.baseRevision
                                        Nothing   -> doc.revision

                                    baseUpdAt :: Maybe UTCTime
                                    baseUpdAt = case Map.lookup doc.id ws.pendingSaves of
                                        Just prev -> prev.baseUpdatedAt <|> Just doc.updatedAt
                                        Nothing   -> Just doc.updatedAt

                                    baseMeta :: Maybe BaseMetadataSnapshot
                                    baseMeta = mergeBaseMetadata
                                        (Map.lookup doc.id ws.pendingSaves >>= (.baseMetadata))
                                        (Just (BaseMetadataSnapshot doc.folder doc.tags (Just doc.isPinned)))

                                    localItem :: PendingSyncSave
                                    localItem = PendingSyncSave
                                        { docId         = doc.id
                                        , ownerId       = uid
                                        , title         = validReq.title
                                        , body          = validReq.body
                                        , format        = validReq.format
                                        , folder        = validReq.folder
                                        , tags          = validReq.tags
                                        , isPinned      = Map.lookup doc.id ws.pendingSaves >>= (.isPinned)
                                        , baseRevision  = baseRev
                                        , baseUpdatedAt = baseUpdAt
                                        , baseMetadata  = baseMeta
                                        , isLocalCreate = False
                                        , queuedAt      = doc.updatedAt
                                        , revisionNote  = mNote <|> (Map.lookup doc.id ws.pendingSaves >>= (.revisionNote))
                                        , snapshotLabel = mLabel <|> (Map.lookup doc.id ws.pendingSaves >>= (.snapshotLabel))
                                        }

                                    conflict :: SyncConflict
                                    conflict = SyncConflict
                                        { docId      = doc.id
                                        , ownerId    = uid
                                        , localSave  = localItem
                                        , detectedAt = doc.updatedAt
                                        , reason     = reasonText
                                        , kind       = conflictKind
                                        }
                                modifyWorkspaceWithDeviceM $ \ d w ->
                                    ( d { lastError = Nothing }
                                    , w
                                        { pendingSaves           = Map.delete doc.id w.pendingSaves
                                        , syncConflicts          = Map.insert doc.id conflict w.syncConflicts
                                        , conflictWriteRollbacks = Map.insertWith (\ _ old -> old) doc.id (Map.lookup doc.id w.pendingSaves, Map.lookup doc.id w.syncConflicts) w.conflictWriteRollbacks
                                        , pendingOfflineWrites   = w.pendingOfflineWrites + 1
                                        }
                                    )
                                io $ do
                                    now <- env.getCurrentUtcTime
                                    eWrite <- env.offlineStore.putSyncConflict conflict { detectedAt = now }
                                    when (isRight eWrite) $ do
                                        env.offlineStore.deletePendingSave uid doc.id
                                        env.offlineStore.broadcastTabEvent (TabPendingUpdated uid)
                                    pure (OfflineSyncAct (SyncConflictPersisted st.device.authSessionSeq doc.id eWrite))
                    Nothing -> pure ()
        _ -> pure ()

-- | 未同期保存エントリ ('PendingSyncSave') からエディタ表示用の 'EditorDraft' を復元する。
draftFromPendingSave :: PendingSyncSave -> EditorDraft
draftFromPendingSave ps = EditorDraft
    { titleInput  = toText ps.title
    , body        = ps.body
    , format      = ps.format
    , folderInput = maybe "" toText ps.folder
    , tagsInput   = formatTagsInput ps.tags
    }

-- | タブ間排他同期ロックを保持中であれば解放し、他タブの同期を阻害しないようにする。
releaseSyncLockIfHeld :: ClientEnv -> Effect () () ClientState ClientAction
releaseSyncLockIfHeld env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when (isSyncLockHeld ws.syncLockState || isSyncLockAcquiring ws.syncLockState) $ do
            modifyWorkspaceM (\ w -> w { syncLockState = SyncLockFree })
            io_ $ do
                env.offlineStore.releaseSyncLock
                env.offlineStore.broadcastTabEvent (TabSyncLockReleased (authModeUserId mode))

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

-- | オフラインキャッシュ表示中の場合、キャッシュ済みサマリ一覧を現在フィルタで再構築して状態へ反映する。
refreshOfflineSummariesInState :: ClientState -> ClientState
refreshOfflineSummariesInState base = case base.session of
    SessionWorkspace mode ws ->
        let uid :: UserId
            uid = authModeUserId mode

            useOfflineView :: Bool
            useOfflineView = ws.isServingOfflineCache || base.device.networkStatus == NetworkOffline || isNothing (authModeSession mode)

            cachedTags :: [Tag]
            cachedTags = collectCachedTagsByStatus uid ws.filterState.status ws.cachedDocSummaries

            cachedFolderRes :: FolderListResponse
            cachedFolderRes = collectFolderListFromSummaries uid ws.filterState.status ws.cachedDocSummaries

            activeSummaries :: [DocumentSummary]
            activeSummaries = filterOfflineSummariesForState uid base
        in  if useOfflineView
                then base
                    { session = SessionWorkspace mode ws
                        { availableTags         = cachedTags
                        , availableFolders      = cachedFolderRes.folders
                        , folderCountsResponse  = cachedFolderRes
                        , documentSummaries     = activeSummaries
                        , totalDocuments        = length activeSummaries
                        , isServingOfflineCache = True
                        }
                    }
                else base
    _ -> base

-- | 現在の選択文書・編集ドラフト・設定内容で CodeMirror エディタ表示を同期する。
syncEditorFromCurrentState :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
syncEditorFromCurrentState env shouldResetHistory =
    syncEditorWithSelection env shouldResetHistory Nothing

-- | 文書オープン時に保存済みカーソル位置・スクロール位置を復元しつつ CodeMirror エディタを同期する。
-- 'ModePreview' で開かれた場合は、前文書の CodeMirror 側検索ハイライト残留を防ぐため
-- @CmdSyncDocument@ の直前に @CmdClearSearch@ を送出する。
-- サイドバー検索結果クリック経由 ('pendingSearchJump') で開いた場合は、文書同期後にエディタ内検索連携と先頭ヒット行ジャンプを行う。
syncEditorForOpen :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
syncEditorForOpen env shouldResetHistory = do
    st <- get
    when (withWorkspaceOr False (\ ws -> ws.editorViewMode == ModePreview) st) $
        io_ (env.sendEditorCmd CmdClearSearch)
    case buildEditorSyncPayloadForOpen env.messages shouldResetHistory st of
        Nothing      -> pure ()
        Just payload -> io_ (env.sendEditorCmd (CmdSyncDocument payload))
    applyPendingSearchJumpIfMatched env

-- | 保留中の検索結果ジャンプ ('pendingSearchJump') が現在選択中の文書と一致する場合、
-- エディタ内検索パネルへ検索語を自動投入してハイライトし、本文先頭一致行へジャンプする。
applyPendingSearchJumpIfMatched :: ClientEnv -> Effect () () ClientState ClientAction
applyPendingSearchJumpIfMatched env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        case (ws.savedSearch.pendingSearchJump, ws.activeEditor) of
            (Just psj, Just ed) | psj.psjDocId == ed.selectedDoc.id -> do
                let doc :: Document
                    doc = ed.selectedDoc

                    resolvedLine :: Maybe Int
                    resolvedLine = case psj.psjTargetLine of
                        Just ln | ln >= 1 -> Just ln
                        _ -> do
                            term <- mkSearchTerm psj.psjSearchTerm
                            let pq :: ParsedSearchQuery
                                pq = ParsedSearchQuery
                                    { includeTerms = [term]
                                    , excludeTerms = []
                                    }
                            hitLine <- computeSearchMatchInfo pq (toText doc.title) (toText ed.draft.body) doc.folder doc.tags >>= (.firstHitLine)
                            pure (positiveIntValue hitLine)
                modify $ \ s ->
                    let withSearch :: ClientState
                        withSearch = modifyWorkspace
                            (\ w -> w
                                { savedSearch = w.savedSearch { pendingSearchJump = Nothing }
                                , searchPanel = w.searchPanel
                                    { isOpen        = True
                                    , showReplace   = False
                                    , query         = psj.psjSearchTerm
                                    , caseSensitive = False
                                    , wholeWord     = False
                                    , useRegex      = False
                                    , regexError    = Nothing
                                    }
                                }
                            )
                            s
                    in  if withWorkspaceOr False (\ w -> w.editorViewMode == ModePreview) withSearch
                            then syncPreviewSearchStatus resolvedLine withSearch
                            else withSearch
                stAfter <- get
                for_ (workspaceMaybe stAfter) $ \ wsAfter ->
                    if wsAfter.editorViewMode == ModePreview
                        then io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)
                        else do
                            io_ $ env.sendEditorCmd $ CmdApplySearch EditorSearchParams
                                { query         = psj.psjSearchTerm
                                , replacement   = wsAfter.searchPanel.replacement
                                , caseSensitive = False
                                , wholeWord     = False
                                , useRegex      = False
                                }
                            for_ resolvedLine (\ ln -> io_ (env.sendEditorCmd (CmdScrollToLine ln False)))
            (Just _, Just _) -> do
                modifyWorkspaceM (\ w -> w { savedSearch = w.savedSearch { pendingSearchJump = Nothing } })
                syncSearchAfterPlainOpen
            _ ->
                syncSearchAfterPlainOpen
  where
    syncSearchAfterPlainOpen :: Effect () () ClientState ClientAction
    syncSearchAfterPlainOpen = do
        stNow <- get
        for_ (workspaceMaybe stNow) $ \ wsNow ->
            if wsNow.editorViewMode == ModePreview
                then when (wsNow.searchPanel.isOpen && not (Txt.null wsNow.searchPanel.query)) $
                    io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)
                else when wsNow.searchPanel.isOpen $
                    let sp :: SearchPanelState
                        sp = wsNow.searchPanel
                    in  io_ $ env.sendEditorCmd $ CmdApplySearch EditorSearchParams
                            { query         = sp.query
                            , replacement   = sp.replacement
                            , caseSensitive = sp.caseSensitive
                            , wholeWord     = sp.wholeWord
                            , useRegex      = sp.useRegex
                            }

-- | 指定した選択範囲・スクロール位置を伴って CodeMirror エディタ表示を同期する。
syncEditorWithSelection :: ClientEnv -> Bool -> Maybe (Int, Int) -> Effect () () ClientState ClientAction
syncEditorWithSelection env shouldResetHistory mSel = do
    st <- get
    case buildEditorSyncPayloadWithSelection env.messages shouldResetHistory mSel st of
        Nothing      -> pure ()
        Just payload -> io_ (env.sendEditorCmd (CmdSyncDocument payload))

-- | ユーザーが Markdown 文書に対して明示的に表示モードを切り替えた際、
-- 端末ローカル設定 (@rememberDocViewMode@) が有効であれば当該文書の記憶マップおよび
-- IndexedDB (@doc_view_modes@) へ永続化し、同一ブラウザの他タブへ通知する。
-- 設定 OFF 時は既存記憶レコードを破壊せず新規記録も行わない。
persistExplicitDocViewMode ::
       ClientEnv
    -> DocumentId
    -> EditorViewMode
    -> Effect () () ClientState ClientAction
persistExplicitDocViewMode env docId mode = do
    st <- get
    when st.device.displaySettings.device.rememberDocViewMode $ do
        modifyWorkspaceM $ \ w -> w
            { docViewModes          = Map.insert docId mode w.docViewModes
            , viewModeTouchedDocIds = Set.insert docId w.viewModeTouchedDocIds
            }
        for_ (currentUserId st) $ \ uid ->
            io_ $ do
                now <- env.getCurrentUtcTime
                env.offlineStore.putDocViewMode DocumentViewMode
                    { ownerId   = uid
                    , docId     = docId
                    , viewMode  = mode
                    , updatedAt = now
                    }
                env.offlineStore.broadcastTabEvent (TabDocViewModeUpdated uid docId mode)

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

                mOffset :: Maybe ListOffset
                mOffset =
                    if isAppend
                        then either (const Nothing) Just (mkListOffset (length ws.revisionHistory.revisions))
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
                    , isLoadingList  = not isAppend
                    , isLoadingMore  = isAppend
                    }
                }
            withAuthedApi env (\ api -> RevisionDiffAct . RevisionListLoaded authSeq nextListSeq docId isAppend <$> listDocumentRevisionsFiltered api docId namedOnlyFlag mQuery Nothing mOffset)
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
                                    { items     = resp.backlinks
                                    , total     = nonNegativeIntValue resp.total
                                    , fromCache = True
                                    }
                                , backlinksSeq   = nextBlSeq
                                }
                            }
        _ -> pure ()

-- | 有効な @/shared/<token>@ ルートへ遷移し、未認証公開閲覧 API を取得開始する (M71 Phase 3)。
-- 'SessionPublicShare' へ遷移することでワークスペース状態を型レベルで破棄し、
-- 遷移前認証スナップショット ('PriorSessionAuth') のみを保持する。
enterPublicShareRoute :: ClientEnv -> ShareToken -> Effect () () ClientState ClientAction
enterPublicShareRoute env token = do
    st <- get
    abortAllTransferHandles env st
    releaseSyncLockIfHeld env
    let nextSeq :: ReqSeq PublicShareFetchTag
        nextSeq = nextReqSeq (maybe st.device.resetCounters.rcPublicShareFetchSeq (.pubShareFetchSeq) (publicShareViewMaybe st))

        nextCounters :: SessionResetCounters
        nextCounters = (advanceResetCountersFrom st) { rcPublicShareFetchSeq = nextSeq }

        initDir :: PreviewWritingDirection
        initDir = maybe st.device.displaySettings.synced.previewWritingDirection (.pubShareWritingDirection) (publicShareViewMaybe st)

        prior :: PriorSessionAuth
        prior = toPriorSessionAuth st.session
    modify $ \ s ->
        let dev :: DeviceState
            dev = s.device
        in  ClientState
                { device = dev
                    { routing = dev.routing
                        { openingHistoryMode           = Nothing
                        , openingFromDeepLink          = False
                        , pendingDeepLinkDocId         = Nothing
                        , pendingRouteError            = Nothing
                        , suppressInitialDraftAutoOpen = True
                        }
                    , authSessionSeq    = nextSessionSeq dev.authSessionSeq
                    , editorSyncVersion = dev.editorSyncVersion + 1
                    , lastError         = Nothing
                    , statusNotice      = Nothing
                    , versionInfo       = closeVersionInfoIfIdle dev.versionInfo
                    , resetCounters     = nextCounters
                    }
                , session = SessionPublicShare (initialPublicShareViewState nextSeq initDir token) prior Nothing
                }
    io (ShareAct . ShareActPublicLoaded nextSeq token <$> fetchPublicSharedDocument env.apiClient token)

-- | 不正な @/shared/...@ ルートへ遷移し、未存在／無効リンク画面を表示する (M71 Phase 3)。
enterInvalidPublicShareRoute :: ClientEnv -> Effect () () ClientState ClientAction
enterInvalidPublicShareRoute env = do
    st <- get
    abortAllTransferHandles env st
    releaseSyncLockIfHeld env
    let nextSeq :: ReqSeq PublicShareFetchTag
        nextSeq = nextReqSeq (maybe st.device.resetCounters.rcPublicShareFetchSeq (.pubShareFetchSeq) (publicShareViewMaybe st))

        nextCounters :: SessionResetCounters
        nextCounters = (advanceResetCountersFrom st) { rcPublicShareFetchSeq = nextSeq }

        initDir :: PreviewWritingDirection
        initDir = maybe st.device.displaySettings.synced.previewWritingDirection (.pubShareWritingDirection) (publicShareViewMaybe st)

        prior :: PriorSessionAuth
        prior = toPriorSessionAuth st.session
    modify $ \ s ->
        let dev :: DeviceState
            dev = s.device
        in  ClientState
                { device = dev
                    { routing = dev.routing
                        { openingHistoryMode           = Nothing
                        , openingFromDeepLink          = False
                        , pendingDeepLinkDocId         = Nothing
                        , pendingRouteError            = Nothing
                        , suppressInitialDraftAutoOpen = True
                        }
                    , authSessionSeq    = nextSessionSeq dev.authSessionSeq
                    , editorSyncVersion = dev.editorSyncVersion + 1
                    , lastError         = Nothing
                    , statusNotice      = Nothing
                    , versionInfo       = closeVersionInfoIfIdle dev.versionInfo
                    , resetCounters     = nextCounters
                    }
                , session = SessionPublicShare (notFoundPublicShareViewState nextSeq initDir) prior Nothing
                }

-- | 文書ダイレクト起動完了後にアイドル補完を発火させるまでの猶予時間 (ミリ秒)。
-- 編集開始直後の初期クリティカルパスと競合させずに設定同期や軽量キュー確認を行うための遅延値。
postOpenIdleHydrationDelayMs :: Int
postOpenIdleHydrationDelayMs = 1500

-- | 未認証画面遷移時に @GET /api/health@ が未取得であれば 1 回だけ遅延取得し、
-- @ALLOW_REGISTRATION=false@ 環境での @registrationEnabled@ 反映漏れを防ぐ (M73 Phase 1)。
ensureHealthFetchedForUnauth :: ClientEnv -> Effect () () ClientState ClientAction
ensureHealthFetchedForUnauth env = do
    st <- get
    when (not st.device.healthFetched && st.device.networkStatus == NetworkOnline) $
        io (AuthAct . HealthChecked <$> fetchHealth env.apiClient)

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
            when (needPrefs && not ws.templateModal.tplServerLoaded && null ws.templates) $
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
ensureTemplatesLoaded :: ClientEnv -> Effect () () ClientState ClientAction
ensureTemplatesLoaded env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when (ws.workspaceLoad.isDocumentFirstBoot
                && isJust (authModeSession mode)
                && st.device.networkStatus == NetworkOnline
                && not ws.workspaceLoad.templatesRequested
                && not ws.templateModal.tplLoading) $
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
                    tplSeq = ws.templateModal.tplRequestSeq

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

-- | マクロ／ショートカット設定 JSON ファイル選択エラーを UI 表示用メッセージへ整形する。
formatPrefsPickError :: UiMessages -> FileImportError -> Text
formatPrefsPickError msgs importErr = case importErr of
    ImportFileErrorWithName fn ImportFileTooLarge{}
        | not (Txt.null (Txt.strip fn)) ->
            Txt.strip fn <> ": " <> msgs.prefsSyncUi.errTransferFileTooLarge
    ImportFileTooLarge{} -> msgs.prefsSyncUi.errTransferFileTooLarge
    other                -> formatFileImportError msgs other
