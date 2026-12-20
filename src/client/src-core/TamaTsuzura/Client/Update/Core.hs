{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.Update.Core
    ( syncBrowserUrl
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
    , closeBackupZipIfIdle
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
    , initialReqSeq
    , nextReqSeq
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
    , AuthState(..)
    , currentAuthSession
    , currentUserProfile
    , currentUserId
    , MobilePane(..)
    , PendingNavigation(..)
    , extractPendingNavImportHandle
    , FilterState(..)
    , PendingSearchJump(..)
    , EditorDraft(..)
    , SearchPanelState(..)
    , RevisionHistoryState(..)
    , resetRevisionHistory
    , closeDiffBeforeSaveState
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
    , resetDocumentShareModalState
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
    , WorkspaceLoadState(..)
    , SavedSearchState(..)
    , QuickPaletteState(..)
    , OutlineState(..)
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
    , clearSelectedDocumentState
    , computeOfflineBacklinksForState
    )

-- | 現在のルート状態（認証画面・一覧・文書詳細・ゴミ箱）に応じてブラウザの履歴 URL を同期する。
syncBrowserUrl :: ClientEnv -> HistoryMode -> AppRoute -> Effect () () ClientState ClientAction
syncBrowserUrl env mode route =
    io_ (env.router.updateBrowserPath mode (formatAppRoute env.router.appBasePath route))

-- | ブラウザの現在 URL が個別文書詳細パスを指しているかを判定する。
isShowingDocumentUrl :: ClientState -> Bool
isShowingDocumentUrl st =
    isJust st.selectedDocument && (st.mobilePane == PaneEditor || not st.isNarrowViewport)

-- | 現在のクライアント状態から対応する 'AppRoute' を導出する。
currentAppRoute :: ClientState -> AppRoute
currentAppRoute st = case st.publicShareView >>= (.pubShareToken) of
    Just tok -> RouteShared tok
    Nothing -> case st.selectedDocument of
        Just doc | st.mobilePane == PaneEditor || not st.isNarrowViewport -> RouteDocument doc.id
        _                                                                 -> RouteHome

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
    case st.authState of
        AuthOfflineCached{} | not st.isRevalidatingAuth && not (isSwrPending st) -> do
            let seqNo :: SessionSeq
                seqNo = st.authSessionSeq
            modify (\ s -> s { isRevalidatingAuth = True })
            io (AuthAct . AuthSessionRevalidated seqNo isManual <$> getCurrentUser env.apiClient)
        _ -> pure ()

-- | オフライン時にローカル一時 ID (@local-*@) を採番して新規文書を未同期キューとキャッシュへ作成する。
createLocalOfflineDocument :: ClientEnv -> Effect () () ClientState ClientAction
createLocalOfflineDocument env = createLocalOfflineDocumentWithFolder env Nothing

-- | 指定フォルダ（または現在フィルタの選択フォルダ）を初期値として、オフライン時にローカル一時 ID の新規文書を作成する。
createLocalOfflineDocumentWithFolder :: ClientEnv -> Maybe FolderPath -> Effect () () ClientState ClientAction
createLocalOfflineDocumentWithFolder env mTargetFolder = do
    st <- get
    let baseReq :: CreateDocumentRequest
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
    createLocalOfflineDocumentFromRequest env initialReq

-- | 構築済みの 'CreateDocumentRequest' を用いて、オフライン時にローカル一時 ID (@local-*@) の新規文書を作成する。
createLocalOfflineDocumentFromRequest :: ClientEnv -> CreateDocumentRequest -> Effect () () ClientState ClientAction
createLocalOfflineDocumentFromRequest env initialReq = do
    st <- get
    case currentUserId st of
        Nothing -> pure ()
        Just uid -> do
            let authSeq :: SessionSeq
                authSeq = st.authSessionSeq

                nextLocalSeq :: Int
                nextLocalSeq = st.localDocSeq + 1
            modify $ \ s -> s
                { isCreatingDocument = True
                , localDocSeq        = nextLocalSeq
                , lastError          = Nothing
                , statusNotice       = Nothing
                }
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
    when (isJust (currentAuthSession st) && st.networkStatus == NetworkOnline && not st.isLoggingOut) $ do
        let authSeq :: SessionSeq
            authSeq = st.authSessionSeq

            nextTplSeq :: ReqSeq TemplatesFetchTag
            nextTplSeq = nextReqSeq st.templateModal.tplRequestSeq
        modify $ \ s -> s
            { templateModal = s.templateModal
                { tplLoading    = True
                , tplRequestSeq = nextTplSeq
                }
            , workspaceLoad = s.workspaceLoad { templatesRequested = True }
            }
        withAuthedApi env (fmap (TemplateAct . TemplatesLoaded authSeq nextTplSeq) . listTemplates)

-- | 指定テンプレートへ現在時刻で変数展開を行い、新規文書作成リクエストを確定する (M66 Phase 3)。
executeCreateFromTemplate :: ClientEnv -> DocumentTemplate -> Text -> Effect () () ClientState ClientAction
executeCreateFromTemplate env tpl customTitle = do
    st <- get
    when (isJust (currentUserProfile st) && not (isSwrPending st) && not st.isCreatingDocument && not st.isImportingDocument) $ do
        let authSeq :: SessionSeq
            authSeq = st.authSessionSeq

            baseReq :: CreateDocumentRequest
            baseReq = buildCreateRequestFromFilter st.filterState

            tzOffset :: Int
            tzOffset = st.tzOffsetMinutes
        io $ do
            now <- env.getCurrentUtcTime
            pure $ case applyTemplateToCreateRequest tzOffset now customTitle baseReq.folder baseReq.tags tpl of
                Left vErr       -> DocumentsAct (DocumentCreated authSeq (Left (ClientValidationError vErr)))
                Right createReq -> TemplateAct (TemplateDocReadyToCreate authSeq createReq)

-- | 選択中の過去リビジョン詳細から新しい文書をフォーク作成する (M68 Phase 1)。
-- 未保存変更確認モーダル（保存して進む／破棄して進む）経由でも安全に実行される。
executeForkFromRevision :: ClientEnv -> DocumentId -> RevisionDetail -> Effect () () ClientState ClientAction
executeForkFromRevision env targetDocId detail = do
    st <- get
    let isBusy :: Bool
        isBusy =
            st.revisionHistory.isForkingRev
                || st.isCreatingDocument
                || st.isImportingDocument
                || isJust st.duplicatingDocId
                || st.bulkOrganize.isMutating
                || st.bulkTrash.isBulkTrashMutating
                || isJust st.savingDocument
                || isJust st.mutatingDocumentId
                || isJust st.restoringRevisionDoc
                || st.isLoggingOut

        mSourceDoc :: Maybe Document
        mSourceDoc = case st.selectedDocument of
            Just selDoc | selDoc.id == targetDocId -> Just selDoc
            _                                      -> fmap (.document) (Map.lookup targetDocId st.cachedDocuments)
    case (currentAuthSession st, mSourceDoc) of
        (Just session, Just srcDoc)
            | not isBusy && st.networkStatus == NetworkOnline ->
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
                            modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                        Right createReq -> do
                            modify $ \ s -> s
                                { revisionHistory = s.revisionHistory { isForkingRev = True }
                                , lastError       = Nothing
                                , statusNotice    = Nothing
                                }
                            withAuthedApi env (\ api -> RevisionDiffAct . RevisionForked st.authSessionSeq <$> createDocument api session.csrfToken createReq)
        _ -> pure ()

-- | 解決済み 3-way マージ結果を別名の新規文書として保存する (@POST /api/documents@; M68 Phase 2)。
executeSaveMergedAsNew :: ClientEnv -> Effect () () ClientState ClientAction
executeSaveMergedAsNew env = do
    st <- get
    case (currentAuthSession st, st.conflictMerge) of
        (Just session, Just (MergeReady ms))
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
                    Right createReq -> do
                        let fromTrash :: Bool
                            fromTrash = st.filterState.status == StatusTrashed
                        modify $ \ s -> s
                            { conflictMerge                = Just (MergeReady ms { isSavingAsNew = True })
                            , isCreatingDocument           = True
                            , pendingListReloadAfterCreate = fromTrash
                            , lastError                    = Nothing
                            }
                        withAuthedApi env (\ api -> DraftCenterMergeAct . MergedSavedAsNew st.authSessionSeq ms.docId <$> createDocument api session.csrfToken createReq)
        _ -> pure ()

-- | 指定文書をオンライン API またはオフラインフォールバックで複製する。
executeDuplicateDocument :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
executeDuplicateDocument env targetId = do
    st <- get
    case currentUserId st of
        Nothing -> pure ()
        Just uid ->
            case currentAuthSession st of
                Just session
                    | st.networkStatus == NetworkOnline ->
                        let overlayIfPending :: Document -> Document
                            overlayIfPending d = case Map.lookup targetId st.pendingSaves of
                                Just ps | ps.ownerId == uid -> overlayPendingSaveOnDocument ps d
                                _                           -> d

                            mInMemoryDoc :: Maybe Document
                            mInMemoryDoc = case st.selectedDocument of
                                Just selDoc | selDoc.id == targetId -> Just selDoc
                                _
                                    | isLocalDocumentId targetId ->
                                        case Map.lookup targetId st.cachedDocuments of
                                            Just cd | cd.ownerId == uid -> Just (overlayIfPending cd.document)
                                            _ -> case Map.lookup targetId st.pendingSaves of
                                                Just ps | ps.ownerId == uid -> Just (documentFromPendingSave ps)
                                                _                           -> Nothing
                                    | otherwise -> Nothing
                        in  case mInMemoryDoc of
                                Just srcDoc
                                    | isTrashed srcDoc -> pure ()
                                    | otherwise ->
                                        case buildDuplicateDocumentRequest env.messages.organizeUi.duplicateUntitledLabel env.messages.organizeUi.duplicateTitleSuffix srcDoc of
                                            Left vErr ->
                                                modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                                            Right createReq -> do
                                                modify $ \ s -> s
                                                    { duplicatingDocId = Just targetId
                                                    , lastError        = Nothing
                                                    , statusNotice     = Nothing
                                                    }
                                                withAuthedApi env (\ api -> DocumentsAct . DocumentDuplicated st.authSessionSeq <$> createDocument api session.csrfToken createReq)
                                Nothing
                                    | isLocalDocumentId targetId ->
                                        duplicateDocumentOffline env uid targetId
                                    | otherwise -> do
                                        modify $ \ s -> s
                                            { duplicatingDocId = Just targetId
                                            , lastError        = Nothing
                                            , statusNotice     = Nothing
                                            }
                                        withAuthedApi env (\ api -> DocumentsAct . DuplicateSourceLoaded st.authSessionSeq targetId <$> getDocument api targetId)
                _ -> duplicateDocumentOffline env uid targetId

-- | オフライン時にキャッシュ／未同期保存から元文書を取得してローカル複製フローを開始する。
duplicateDocumentOffline :: ClientEnv -> UserId -> DocumentId -> Effect () () ClientState ClientAction
duplicateDocumentOffline env uid targetId = do
    st <- get
    let overlayIfPending :: Document -> Document
        overlayIfPending d = case Map.lookup targetId st.pendingSaves of
            Just ps | ps.ownerId == uid -> overlayPendingSaveOnDocument ps d
            _                           -> d

        mDoc :: Maybe Document
        mDoc = case st.selectedDocument of
            Just selDoc | selDoc.id == targetId -> Just selDoc
            _ -> case Map.lookup targetId st.cachedDocuments of
                Just cd | cd.ownerId == uid -> Just (overlayIfPending cd.document)
                _ -> case Map.lookup targetId st.pendingSaves of
                    Just ps | ps.ownerId == uid -> Just (documentFromPendingSave ps)
                    _                           -> Nothing
    case mDoc of
        Just doc
            | isTrashed doc ->
                modify (\ s -> s { duplicatingDocId = Nothing })
            | otherwise ->
                createLocalDuplicateFromDoc env uid doc
        Nothing -> do
            modify $ \ s -> s
                { duplicatingDocId = Just targetId
                , lastError        = Nothing
                , statusNotice     = Nothing
                }
            io (DocumentsAct . OfflineDuplicateSourceLoaded st.authSessionSeq targetId <$> env.offlineStore.getCachedDocument uid targetId)

-- | 元文書から複製用ペイロードを生成し、オフライン新規文書としてローカル作成する。
createLocalDuplicateFromDoc :: ClientEnv -> UserId -> Document -> Effect () () ClientState ClientAction
createLocalDuplicateFromDoc env uid sourceDoc = do
    st <- get
    case buildDuplicateDocumentRequest env.messages.organizeUi.duplicateUntitledLabel env.messages.organizeUi.duplicateTitleSuffix sourceDoc of
        Left vErr ->
            modify $ \ s -> s
                { duplicatingDocId = Nothing
                , lastError        = Just (formatValidationError env.messages vErr)
                }
        Right createReq -> do
            let authSeq :: SessionSeq
                authSeq = st.authSessionSeq

                nextLocalSeq :: Int
                nextLocalSeq = st.localDocSeq + 1
            modify $ \ s -> s
                { duplicatingDocId = Just sourceDoc.id
                , localDocSeq      = nextLocalSeq
                , lastError        = Nothing
                , statusNotice     = Nothing
                }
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
        ds = stNow.displaySettings
    io_ $ do
        env.offlineStore.saveDisplaySettings ds
        env.sendEditorCmd (CmdSetShowInvisibles ds.synced.showInvisibles)
        env.sendEditorCmd (CmdSetEditorOptions ds.synced.showLineNumbers ds.synced.lineWrapping ds.synced.typewriterScroll)

-- | 文書を閉じる／一覧へ戻る際に CodeMirror エディタ表示と検索・アウトライン状態をリセットする。
resetEditorForDocumentLeave :: ClientEnv -> Effect () () ClientState ClientAction
resetEditorForDocumentLeave env = do
    stNow <- get
    when stNow.macroUiState.macroRecording $ do
        modify (\ s -> s { macroUiState = s.macroUiState { macroRecording = False, macroStepCount = 0 } })
        io_ (env.sendEditorCmd CmdMacroStopRecording)
    when (isJust stNow.macroUiState.macroActiveReplayId) $ do
        modify (\ s -> s { macroUiState = s.macroUiState { macroActiveReplayId = Nothing } })
        io_ (env.sendEditorCmd CmdMacroCancelReplay)
    io_ (env.sendEditorCmd CmdResetEditor)

-- | 登録済み拡張カタログから有効な拡張コマンドキー集合を生成する。
knownExtensionCommandKeys :: ClientState -> Set (ExtensionId, CommandId)
knownExtensionCommandKeys stNow = Set.fromList
    [ (entry.metadata.extensionId, cmd.commandId)
    | entry <- stNow.extRuntime.extensionCatalog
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
    case currentAuthSession st of
        Nothing -> pure ()
        Just _ -> case buildListQueryFromFilter st.filterState of
            Left vErr ->
                modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
            Right listQuery -> do
                let authSeq :: SessionSeq
                    authSeq = st.authSessionSeq

                    nextSeq :: ReqSeq DocsListTag
                    nextSeq = nextReqSeq st.listRequestSeq
                modify $ \ s -> s
                    { connectionStatus       = ConnChecking
                    , listRequestSeq         = nextSeq
                    , syncRetryAttempt       = 0
                    , syncRetrySeq           = nextReqSeq s.syncRetrySeq
                    , isLoadingDocuments     = True
                    , isLoadingMoreDocuments = False
                    , workspaceLoad          = s.workspaceLoad
                        { listDataRequested    = True
                        , tagsFoldersRequested = True
                        , templatesRequested   = True
                        }
                    , lastError              = Nothing
                    }
                io (AuthAct . HealthChecked <$> fetchHealth env.apiClient)
                withAuthedApi env (\ api -> DocumentsAct . DocumentsLoaded authSeq nextSeq <$> listDocuments api listQuery)
                withAuthedApi env (\ api -> DocumentsAct . TagsLoaded authSeq st.filterState.status <$> listTagsWithStatus api st.filterState.status)
                withAuthedApi env (\ api -> DocumentsAct . FoldersLoaded authSeq st.filterState.status <$> listFoldersWithStatus api st.filterState.status)
                loadUserTemplatesFromServer env
                refreshSelectedDocumentIfClean env

-- | オンラインかつ認証済みで、現在選択中の文書が未編集・未同期キューなしの場合に限り、
-- サーバから最新版を非破壊で再取得する。オフライン時やローカル未同期変更あり時は通信を行わず
-- ローカル保持中の内容をそのまま利用可能に保つ。
refreshSelectedDocumentIfClean :: ClientEnv -> Effect () () ClientState ClientAction
refreshSelectedDocumentIfClean env = do
    st <- get
    case (currentAuthSession st, st.selectedDocument) of
        (Just _, Just doc)
            | st.networkStatus == NetworkOnline
                && not (isLocalDocumentId doc.id)
                && not (Map.member doc.id st.pendingSaves)
                && not (isCurrentDocumentDirty st)
                && not (isDraftDirty doc st.draft)
                && not st.hasPendingEditorBody
                && isNothing st.openingDocumentId
                && isNothing st.savingDocument
                && isNothing st.mutatingDocumentId
                && isNothing st.restoringRevisionDoc
                && isNothing st.conflictMerge
                && st.syncingDocId /= Just doc.id -> do
                let nextRefreshSeq :: ReqSeq DocRefreshTag
                    nextRefreshSeq = nextReqSeq st.selectedRefreshSeq
                modify (\ s -> s { selectedRefreshSeq = nextRefreshSeq })
                withAuthedApi env (\ api -> DocumentsAct . SelectedDocumentRefreshed st.authSessionSeq nextRefreshSeq doc.id <$> getDocument api doc.id)
        _ -> pure ()

-- | 現在のステータスフィルタに合わせてタグ一覧とフォルダ一覧をサーバから再取得する。
reloadTagsAndFolders :: ClientEnv -> Effect () () ClientState ClientAction
reloadTagsAndFolders env = do
    st <- get
    let targetStatus :: DocumentStatusFilter
        targetStatus = st.filterState.status
    modify (\ s -> s { workspaceLoad = s.workspaceLoad { tagsFoldersRequested = True } })
    withAuthedApi env (\ api -> DocumentsAct . TagsLoaded st.authSessionSeq targetStatus <$> listTagsWithStatus api targetStatus)
    withAuthedApi env (\ api -> DocumentsAct . FoldersLoaded st.authSessionSeq targetStatus <$> listFoldersWithStatus api targetStatus)

-- | 現在のフィルタ・ソート条件で文書一覧を先頭ページから再取得する（オフライン時はキャッシュ検索へ切替）。
-- 再取得開始時に進行中の検索入力デバウンス世代を進めることで、他フィルタ操作直後の二重リロードを防ぐ。
reloadDocumentsForCurrentFilter :: ClientEnv -> Effect () () ClientState ClientAction
reloadDocumentsForCurrentFilter env = do
    modify (\ s -> s { listSearchDebounceSeq = nextReqSeq s.listSearchDebounceSeq })
    st <- get
    case (currentAuthSession st, currentUserId st) of
        (_, Nothing) -> pure ()
        (Nothing, Just uid) ->
            applyLocalCachedList uid st
        (Just _, Just uid)
            | st.networkStatus == NetworkOffline ->
                applyLocalCachedList uid st
            | otherwise -> case buildListQueryFromFilter st.filterState of
                Left vErr ->
                    modify (\ s -> s { pendingNavAfterSave = Nothing, savedSearch = s.savedSearch { pendingSearchJump = Nothing }, lastError = Just (formatValidationError env.messages vErr) })
                Right listQuery -> do
                    let authSeq :: SessionSeq
                        authSeq = st.authSessionSeq

                        nextSeq :: ReqSeq DocsListTag
                        nextSeq = nextReqSeq st.listRequestSeq
                    modify $ \ s -> s
                        { listRequestSeq         = nextSeq
                        , isLoadingDocuments     = True
                        , isLoadingMoreDocuments = False
                        , workspaceLoad          = s.workspaceLoad { listDataRequested = True }
                        , lastError              = if isStickyRouteError env.messages s.lastError then s.lastError else Nothing
                        }
                    withAuthedApi env (\ api -> DocumentsAct . DocumentsLoaded authSeq nextSeq <$> listDocuments api listQuery)
  where
    applyLocalCachedList :: UserId -> ClientState -> Effect () () ClientState ClientAction
    applyLocalCachedList uid st = do
        let nextSeq :: ReqSeq DocsListTag
            nextSeq = nextReqSeq st.listRequestSeq

            cachedSummaries :: [DocumentSummary]
            cachedSummaries = filterOfflineSummariesForState uid st

            cachedMatches :: Map DocumentId SearchMatchInfo
            cachedMatches = computeOfflineSearchMatchesForState uid st

            cachedTagCounts :: Map Tag Int
            cachedTagCounts = collectCachedTagCountsByStatus uid st.filterState.status st.cachedDocSummaries

            cachedTags :: [Tag]
            cachedTags = collectCachedTagsByStatus uid st.filterState.status st.cachedDocSummaries

            cachedFolderRes :: FolderListResponse
            cachedFolderRes = collectFolderListFromSummaries uid st.filterState.status st.cachedDocSummaries

            searchQuery :: Text
            searchQuery = Txt.strip st.filterState.searchInput
        modify $ \ s -> s
            { listRequestSeq         = nextSeq
            , documentSummaries      = cachedSummaries
            , savedSearch = s.savedSearch { listSearchMatches      = cachedMatches }
            , totalDocuments         = length cachedSummaries
            , availableTags          = cachedTags
            , availableTagCounts     = cachedTagCounts
            , availableFolders       = cachedFolderRes.folders
            , folderCountsResponse   = cachedFolderRes
            , isLoadingDocuments     = False
            , isLoadingMoreDocuments = False
            , isServingOfflineCache  = True
            , lastError              = if isStickyRouteError env.messages s.lastError then s.lastError else Nothing
            }
        unless (Txt.null searchQuery) $
            io (OfflineSyncAct . OfflineBodySearchFinished st.authSessionSeq nextSeq <$> env.offlineStore.searchCachedDocumentsWithMatches uid searchQuery)

-- | 保留中の 'PendingNavigation' に含まれる JS マルチファイルインポートセッションハンドルがあれば解放する。
abortPendingNavHandle :: ClientEnv -> Maybe PendingNavigation -> Effect () () ClientState ClientAction
abortPendingNavHandle env mNav =
    maybe (pure ()) (io_ . env.fileTransfer.abortImportSession) (mNav >>= extractPendingNavImportHandle)

-- | JS 側に保持中のすべてのストリーミング／インポートセッションハンドルを安全に解放する。
abortAllTransferHandles :: ClientEnv -> ClientState -> Effect () () ClientState ClientAction
abortAllTransferHandles env st = do
    maybe (pure ()) (io_ . env.fileTransfer.abortBulkExport) st.bulkExport.bulkExportHandle
    maybe (pure ()) (io_ . env.fileTransfer.abortZipExport) st.backupZip.zipExportHandle
    maybe (pure ()) (io_ . env.fileTransfer.abortZipImport . (.zipHandle)) st.backupZip.parsedZipArchive
    maybe (pure ()) (io_ . env.fileTransfer.abortImportSession) st.multiImport.multiImportHandle
    case st.activeBatchJob of
        Just (JobBulkExportOnline job) -> case job.beoStage of
            BulkOnlineStreaming h _ _               | Just h /= st.bulkExport.bulkExportHandle -> io_ (env.fileTransfer.abortBulkExport h)
            BulkOnlineBatchFetching h _ _ _         | Just h /= st.bulkExport.bulkExportHandle -> io_ (env.fileTransfer.abortBulkExport h)
            BulkOnlineLoadingRevs h _ _ _ _         | Just h /= st.bulkExport.bulkExportHandle -> io_ (env.fileTransfer.abortBulkExport h)
            BulkOnlineLoadingRevDetails h _ _ _ _ _ | Just h /= st.bulkExport.bulkExportHandle -> io_ (env.fileTransfer.abortBulkExport h)
            _ -> pure ()
        Just (JobBulkExportOffline job) -> case job.befStage of
            BulkOfflineStreaming h _ _ _ | Just h /= st.bulkExport.bulkExportHandle -> io_ (env.fileTransfer.abortBulkExport h)
            _ -> pure ()
        Just (JobZipExportOnline job) -> case job.zeoStage of
            ZipOnlineStreaming h _ _ _       | Just h /= st.backupZip.zipExportHandle -> io_ (env.fileTransfer.abortZipExport h)
            ZipOnlineBatchFetching h _ _ _ _ | Just h /= st.backupZip.zipExportHandle -> io_ (env.fileTransfer.abortZipExport h)
            _ -> pure ()
        Just (JobZipExportOffline job) -> case job.zefStage of
            ZipOfflineStreaming h _ _ _ _ | Just h /= st.backupZip.zipExportHandle -> io_ (env.fileTransfer.abortZipExport h)
            _ -> pure ()
        Just (JobRestore job) -> case job.rjSource of
            RestoreSourceZip h _ _ | Just h /= fmap (.zipHandle) st.backupZip.parsedZipArchive -> io_ (env.fileTransfer.abortZipImport h)
            _ -> pure ()
        Just (JobMultiImport job)
            | Just job.handle /= st.multiImport.multiImportHandle ->
                io_ (env.fileTransfer.abortImportSession job.handle)
        _ -> pure ()
    maybe (pure ()) (io_ . env.fileTransfer.abortImportSession) (st.pendingNavigation >>= extractPendingNavImportHandle)
    maybe (pure ()) (io_ . env.fileTransfer.abortImportSession) (st.pendingNavAfterSave >>= extractPendingNavImportHandle . snd)

-- | 401 セッション失効を検知した際に同期ロックを解放し、未認証状態へ安全にリセットする。
handleSessionExpired :: ClientEnv -> Effect () () ClientState ClientAction
handleSessionExpired env = do
    st <- get
    abortAllTransferHandles env st
    releaseSyncLockIfHeld env
    modify (\ s -> (applySessionExpired env.messages s) { routing = (applySessionExpired env.messages s).routing { pendingDeepLinkDocId = Nothing } })
    when (isNothing st.publicShareView) $
        syncBrowserUrl env HistoryReplace RouteHome
    case (currentUserId st, st.selectedDocument) of
        (Just uid, Just doc) -> do
            io_ $ do
                mPending <- if not (isTrashed doc) then env.consumePendingBody else pure Nothing
                let finalDraft :: EditorDraft
                    finalDraft = case mPending of
                        Just p
                            | p.docId == Just (toText doc.id)
                                && p.syncVersion == Just st.editorSyncVersion ->
                                EditorDraft
                                    { titleInput  = st.draft.titleInput
                                    , body        = DocumentBody p.body
                                    , format      = st.draft.format
                                    , folderInput = st.draft.folderInput
                                    , tagsInput   = st.draft.tagsInput
                                    }
                        _ -> st.draft
                now <- env.getCurrentUtcTime
                let (fallbackOffset, fallbackScroll) = case Map.lookup doc.id st.cursorPositions of
                        Just pos | pos.ownerId == uid -> (pos.cursorOffset, pos.scrollTop)
                        _                             -> (st.editorStats.selectionEnd, 0)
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
                env.offlineStore.clearPwaLastOpenedDoc (toText st.routing.appBasePath) Nothing Nothing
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
                env.offlineStore.clearPwaLastOpenedDoc (toText st.routing.appBasePath) Nothing Nothing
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
        (resetWorkspaceForUnauthenticated
            emptyAuthFormState
            (Just env.messages.errSessionSwitchedOtherTab)
            Nothing
            s)
            { routing = (resetWorkspaceForUnauthenticated
            emptyAuthFormState
            (Just env.messages.errSessionSwitchedOtherTab)
            Nothing
            s).routing { pendingDeepLinkDocId = Nothing }
            }
    io_ $ do
        for_ mPrevUid env.offlineStore.cancelPendingLocalWrites
        env.draftStorage.setActiveDraftContext Nothing
        env.offlineStore.setActiveCursorContext Nothing
        env.offlineStore.clearPwaLastOpenedDoc (toText st.routing.appBasePath) Nothing Nothing
        env.discardBootPrefetch
        clearApiClientEtagCache env.apiClient
        env.sendEditorCmd CmdResetEditor
        env.sendEditorCmd (CmdSetShortcutRecording False)
    syncDisplaySettingsToDomAndEditor env
    syncEditorShortcuts env
    stAfter <- get
    when (isNothing stAfter.publicShareView) $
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
    case st.authState of
        AuthAuthenticated{}
            | seqNo == st.authSessionSeq -> case eRes of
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
    when (st.authSessionSeq == seqNo && isJust (currentUserProfile st)) $
        case eRes of
            Left err | isAuthMismatchError err                               -> handleAuthUserMismatch env
            Left err | isUnauthorizedError err && isJust (currentAuthSession st) -> handleSessionExpired env
            _                                                                -> onAuthorized

-- | 現在のログアウト要求がオフライン状態またはオフラインキャッシュ認証下で行われたかを判定する。
isOfflineLogoutContext :: ClientState -> Bool
isOfflineLogoutContext st =
    st.networkStatus == NetworkOffline
        || case st.authState of
            AuthOfflineCached{} -> True
            _                   -> False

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
    | st.networkStatus == NetworkOffline = ServerVersionOffline
    | otherwise = case st.authState of
        AuthAuthenticated{} -> ServerVersionLoading
        AuthOfflineCached{} -> ServerVersionOffline
        _                   -> ServerVersionUnauthenticated

-- | 統合設定モーダルを指定タブで開く、または開いているモーダル内でタブを切り替える (M78 RF-UI-01)。
-- タブ切替時に旧タブの一時状態（パスワード表示・二段階確認等）を安全にリセットし、
-- アカウント・同期タブやアプリ情報タブへの遷移時は必要なオンデマンド取得を自動発火する。
openOrSwitchSettingsTab :: ClientEnv -> SettingsTab -> Effect () () ClientState ClientAction
openOrSwitchSettingsTab env targetTab = do
    st <- get
    let allowed :: Bool
        allowed = targetTab `elem` availableSettingsTabs st

        blockedByOtherModal :: Bool
        blockedByOtherModal = isNothing st.settingsModalTab && hasBlockingModalOpen st

        blockedByAccountGuard :: Bool
        blockedByAccountGuard =
            targetTab == SettingsTabAccount
                && (st.isLoggingOut || isSwrPending st || isNothing (currentUserProfile st))
    when (allowed && st.settingsModalTab /= Just targetTab && not blockedByOtherModal && not blockedByAccountGuard && not (isSettingsModalBusy st)) $ do
        let leavingAccount :: Bool
            leavingAccount = st.settingsModalTab == Just SettingsTabAccount && targetTab /= SettingsTabAccount

            leavingAbout :: Bool
            leavingAbout = st.settingsModalTab == Just SettingsTabAbout && targetTab /= SettingsTabAbout
        when leavingAccount $
            modify $ \ s -> s
                { accountSettings = emptyAccountSettingsState
                    { sessionsFetchSeq = nextReqSeq s.accountSettings.sessionsFetchSeq
                    }
                }
        when leavingAbout $
            modify (\ s -> s { versionInfo = closeVersionInfoIfIdle s.versionInfo })
        modify $ \ s -> s
            { settingsModalTab   = Just targetTab
            , zenModeActive      = targetTab /= SettingsTabExtensions && s.zenModeActive
            , revisionHistory    =
                if targetTab == SettingsTabExtensions
                    then resetRevisionHistory s.revisionHistory
                    else s.revisionHistory
            , headerMenuOpen     = False
            , listBottomMenuOpen = False
            , toolbarMenuOpen    = False
            , openDocRowMenuId   = Nothing
            , quickPalette       = s.quickPalette { commandPaletteOpen = False }
            , exportModalOpen    = False
            }
        case targetTab of
            SettingsTabAccount -> do
                stNow <- get
                for_ (currentUserProfile stNow) $ \ userProf -> do
                    let seqNo :: SessionSeq
                        seqNo = stNow.authSessionSeq

                        nextFetchSeq :: ReqSeq SessionsFetchTag
                        nextFetchSeq = nextReqSeq stNow.accountSettings.sessionsFetchSeq

                        uid :: UserId
                        uid = userProf.id

                        canFetchOnline :: Bool
                        canFetchOnline = isJust (currentAuthSession stNow) && stNow.networkStatus == NetworkOnline
                    modify $ \ s -> s
                        { accountSettings = emptyAccountSettingsState
                            { accountDisplayNameInput = maybe "" toText userProf.displayName
                            , isLoadingStorageUsage   = canFetchOnline
                            , isLoadingSessions       = canFetchOnline
                            , sessionsFetchSeq        = nextFetchSeq
                            , isLoadingLocalCache     = True
                            , trashRetentionDraft     = s.trashRetentionDays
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
                    nextFetchSeq = nextReqSeq stNow.versionInfo.fetchSeq

                    initialServerState :: ServerVersionLoadState
                    initialServerState = determineServerVersionState stNow

                    shouldFetchServer :: Bool
                    shouldFetchServer = initialServerState == ServerVersionLoading
                modify $ \ s -> s
                    { versionInfo = s.versionInfo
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
                    withAuthedApi env (fmap (VersionInfoAct . ServerVersionLoadedResult stNow.authSessionSeq nextFetchSeq) . fetchSystemVersion)
            _ -> pure ()

-- | 統合設定モーダルを指定タブでトグル開閉する（同一タブが開いていれば閉じ、別タブ／閉鎖中ならそのタブを開く）。
toggleSettingsTab :: ClientEnv -> SettingsTab -> Effect () () ClientState ClientAction
toggleSettingsTab env targetTab = do
    st <- get
    if st.settingsModalTab == Just targetTab
        then closeSettingsModalIfIdle
        else openOrSwitchSettingsTab env targetTab

-- | 進行中のアカウント変更・キャッシュ再構築がない場合のみ統合設定モーダルを閉じて一時状態を初期化する。
closeSettingsModalIfIdle :: Effect () () ClientState ClientAction
closeSettingsModalIfIdle = modify closeSettingsModalStateIfIdle

-- | 共通文書インスペクタドロワーを閉じた状態へ純粋遷移する（アウトラインキャッシュも解放）。
closeInspectorState :: ClientState -> ClientState
closeInspectorState s = s
    { inspectorTab = Nothing
    , outline      = s.outline
        { hasCachedOutline        = False
        , cachedOutlineSource     = ""
        , cachedOutlineHeadings   = []
        , cachedOutlineCharCounts = []
        }
    }

-- | 共通文書インスペクタドロワーを指定タブで開く／切り替える（@toggleIfSame == True@ で同一タブ再押下時に閉じる）。
openOrToggleInspectorTab :: ClientEnv -> InspectorTab -> Bool -> Effect () () ClientState ClientAction
openOrToggleInspectorTab env targetTab toggleIfSame = do
    st <- get
    let settingsAllowsInspector :: Bool
        settingsAllowsInspector =
            isNothing st.settingsModalTab
                || (targetTab == InspectorDiagnostics && isSettingsTabOpen SettingsTabExtensions st)

        blockedByOtherModal :: Bool
        blockedByOtherModal =
            isSettingsModalBusy st
                || hasBlockingModalOpen (st { settingsModalTab = Nothing })

        canOpen :: Bool
        canOpen =
            isJust st.selectedDocument
                && isEditorPaneVisible st
                && not st.revisionHistory.isHistoryOpen
                && not blockedByOtherModal
                && settingsAllowsInspector
                && (not toggleIfSame || targetTab /= InspectorOutline || st.draft.format == FormatMarkdown)
    when canOpen $
        if toggleIfSame && st.inspectorTab == Just targetTab
            then modify $ \ s -> (closeInspectorState s)
                { headerMenuOpen     = False
                , listBottomMenuOpen = False
                , toolbarMenuOpen    = False
                , openDocRowMenuId   = Nothing
                }
            else unless (not toggleIfSame && st.inspectorTab == Just targetTab) $ do
                when (isSettingsTabOpen SettingsTabExtensions st) closeSettingsModalIfIdle
                modify $ \ s -> s
                    { inspectorTab       = Just targetTab
                    , lastInspectorTab   = targetTab
                    , headerMenuOpen     = False
                    , listBottomMenuOpen = False
                    , toolbarMenuOpen    = False
                    , openDocRowMenuId   = Nothing
                    }
                when (targetTab == InspectorOrganize) $ do
                    ensureTagsAndFoldersLoaded env
                    for_ st.selectedDocument $ \ doc -> do
                        stNow <- get
                        let needsFetch :: Bool
                            needsFetch =
                                stNow.backlinksState.backlinksDocId /= Just doc.id
                                    || (stNow.backlinksState.backlinksFromCache
                                            && stNow.networkStatus == NetworkOnline
                                            && isJust (currentAuthSession stNow)
                                            && not (isLocalDocumentId doc.id))
                        when needsFetch (requestDocumentBacklinks env doc)

-- | バックアップ復元・ZIP 出力がいずれも進行中でない場合のみバックアップ／ZIP モーダルを閉じる。
closeBackupZipIfIdle :: BackupZipModalState -> BackupZipModalState
closeBackupZipIfIdle bz
    | bz.isZipExporting || bz.isRestoring = bz
    | otherwise                           = bz { backupModalOpen = False }

-- | ローカルのオフライン認証キャッシュと同期ロックを解放し、未認証画面へ遷移する。
finalizeLocalLogout :: ClientEnv -> Maybe UserId -> NoticePersistence -> Text -> Effect () () ClientState ClientAction
finalizeLocalLogout env mPrevUid persist noticeMsg = do
    stCur <- get
    abortAllTransferHandles env stCur
    releaseSyncLockIfHeld env
    modify $ \ s ->
        (resetWorkspaceForUnauthenticated
            emptyAuthFormState
            Nothing
            (Just (persist, noticeMsg))
            s)
            { routing = (resetWorkspaceForUnauthenticated
            emptyAuthFormState
            Nothing
            (Just (persist, noticeMsg))
            s).routing { pendingDeepLinkDocId = Nothing }
            }
    io_ $ do
        env.draftStorage.setActiveDraftContext Nothing
        env.offlineStore.setActiveCursorContext Nothing
        maybe
            env.offlineStore.deleteCachedAuthProfile
            env.offlineStore.clearUserOfflineData
            mPrevUid
        env.offlineStore.clearPwaLastOpenedDoc (toText stCur.routing.appBasePath) Nothing Nothing
        env.discardBootPrefetch
        clearApiClientEtagCache env.apiClient
        env.offlineStore.broadcastTabEvent (TabAuthStateChanged Nothing)
        env.sendEditorCmd CmdResetEditor
        env.sendEditorCmd (CmdSetShortcutRecording False)
    syncDisplaySettingsToDomAndEditor env
    syncEditorShortcuts env
    stAfter <- get
    when (isNothing stAfter.publicShareView) $
        syncBrowserUrl env HistoryReplace RouteHome
    ensureHealthFetchedForUnauth env

-- | サーバへログアウト API を送信し（オフライン時は即時ローカル終了）、セッションを破棄する。
executeLogout :: ClientEnv -> Effect () () ClientState ClientAction
executeLogout env = do
    st <- get
    case st.authState of
        AuthAuthenticated session
            | not st.isLoggingOut ->
                if st.networkStatus == NetworkOffline
                    then modify (\ s -> s { pendingNavigation = Just NavLogout })
                    else do
                        modify $ \ s -> s
                            { isLoggingOut = True
                            , lastError    = Nothing
                            , statusNotice = Nothing
                            }
                        withAuthedApi env (\ api -> AuthAct . LoggedOut st.authSessionSeq <$> logoutUser api session.csrfToken)
        AuthOfflineCached{}
            | not st.isLoggingOut ->
                modify (\ s -> s { pendingNavigation = Just NavLogout })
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
    case (currentUserId st, st.selectedDocument) of
        (Just uid, Just doc) | not (isTrashed doc) ->
            if st.draftBodyDirty || st.draftMetaDirty
                then do
                    let provisional :: StoredDraft
                        provisional = toStoredDraft uid doc st.draft doc.updatedAt
                    modify $ \ s -> s
                        { storedDrafts     = Map.insert doc.id provisional s.storedDrafts
                        , draftSyncState   = DraftSyncPending
                        , staleDraftPrompt = Nothing
                        }
                    io_ $ do
                        now <- env.getCurrentUtcTime
                        let sd = toStoredDraft uid doc st.draft now
                        if isMetaOnly
                            then env.draftStorage.scheduleSaveDraftMeta sd
                            else env.draftStorage.scheduleSaveDraft sd
                else do
                    modify $ \ s -> s
                        { storedDrafts       = Map.delete doc.id s.storedDrafts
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
    let mergeAllowsSave :: Bool
        mergeAllowsSave = case st.conflictMerge of
            Nothing -> True
            Just (MergeReady ms) ->
                fmap snd st.pendingNavAfterSave == Just NavSaveMergedAsNew
                    && not ms.isSavingMerge
                    && not ms.isSavingAsNew
            Just MergeLoading{} -> False
    case (currentUserProfile st, st.selectedDocument) of
        (Just _, Just doc)
            | isSwrPending st ->
                when (not (isTrashed doc) && (isCurrentDocumentDirty st || isDraftDirty doc st.draft)) $
                    modify (\ s -> s { workspaceLoad = s.workspaceLoad { swrPendingSave = True } })
        (Just _, Just doc)
            | not (isTrashed doc)
                && ( isCurrentDocumentDirty st
                        || isDraftDirty doc st.draft
                        || ( st.networkStatus == NetworkOnline
                                && isJust (currentAuthSession st)
                                && (isLocalDocumentId doc.id || Map.member doc.id st.pendingSaves)
                           )
                   )
                && isNothing st.savingDocument
                && isNothing st.restoringRevisionDoc
                && mergeAllowsSave
                && st.syncingDocId /= Just doc.id -> do
                let (stHooked0, changedHooks) =
                        if null st.extRuntime.saveHookCommands
                            then (st, 0)
                            else runSaveHooksBeforeSave env.extensions st
                    hadStaleDiags :: Bool
                    hadStaleDiags = changedHooks > 0 && not (null stHooked0.extRuntime.lintDiagnostics)
                    stAfterHooks :: ClientState
                    stAfterHooks =
                        if hadStaleDiags
                            then stHooked0 { extRuntime = stHooked0.extRuntime { lintDiagnostics = [] } }
                            else stHooked0
                when (changedHooks > 0) $ do
                    modify (const stAfterHooks)
                    syncLocalDraftForCurrentState env
                    syncEditorFromCurrentState env False
                    when hadStaleDiags (io_ (env.sendEditorCmd (CmdSetDiagnostics env.messages.uiLocale [])))
                case validateEditorDraft stAfterHooks.draft of
                    Left vErr -> do
                        abortPendingNavHandle env (fmap snd stAfterHooks.pendingNavAfterSave)
                        modify (\ s -> s { pendingNavAfterSave = Nothing, lastError = Just (formatValidationError env.messages vErr) })
                    Right updateReq ->
                        case currentAuthSession stAfterHooks of
                            Just session | stAfterHooks.networkStatus == NetworkOnline -> do
                                let isLocalNew :: Bool
                                    isLocalNew =
                                        isLocalDocumentId doc.id
                                            || maybe False (.isLocalCreate) (Map.lookup doc.id stAfterHooks.pendingSaves)
                                modify $ \ s -> s
                                    { savingDocument      = Just (doc.id, stAfterHooks.draft)
                                    , savingBaseDocument  = Just doc
                                    , savingRevisionNote  = mNote
                                    , savingSnapshotLabel = mLabel
                                    , lastError           = Nothing
                                    , statusNotice        = Nothing
                                    }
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
                                                , revisionNote  = mNote <|> (Map.lookup doc.id stAfterHooks.pendingSaves >>= (.revisionNote))
                                                , snapshotLabel = mLabel <|> (Map.lookup doc.id stAfterHooks.pendingSaves >>= (.snapshotLabel))
                                                }
                                        in  withAuthedApi env (\ api -> DocumentsAct . DocumentSaved stAfterHooks.authSessionSeq doc.id <$> createDocumentWithIdempotencyKey api session.csrfToken (Just (toText doc.id)) createReq)
                                    else
                                        let expectedRev :: RevisionNumber
                                            expectedRev = case Map.lookup doc.id stAfterHooks.pendingSaves of
                                                Just prev -> prev.baseRevision
                                                Nothing   -> doc.revision

                                            expectedUpdatedAt :: Maybe UTCTime
                                            expectedUpdatedAt = case Map.lookup doc.id stAfterHooks.pendingSaves of
                                                Just prev -> prev.baseUpdatedAt <|> Just doc.updatedAt
                                                Nothing   -> Just doc.updatedAt

                                            reqWithRev :: UpdateDocumentRequest
                                            reqWithRev = UpdateDocumentRequest
                                                { title         = updateReq.title
                                                , body          = updateReq.body
                                                , format        = updateReq.format
                                                , folder        = updateReq.folder
                                                , tags          = updateReq.tags
                                                , isPinned      = Map.lookup doc.id stAfterHooks.pendingSaves >>= (.isPinned)
                                                , baseRevision  = Just expectedRev
                                                , baseUpdatedAt = expectedUpdatedAt
                                                , revisionNote  = mNote <|> (Map.lookup doc.id stAfterHooks.pendingSaves >>= (.revisionNote))
                                                , snapshotLabel = mLabel <|> (Map.lookup doc.id stAfterHooks.pendingSaves >>= (.snapshotLabel))
                                                }
                                        in  withAuthedApi env (\ api -> DocumentsAct . DocumentSaved stAfterHooks.authSessionSeq doc.id <$> updateDocument api session.csrfToken doc.id reqWithRev)
                            _ -> queueOfflineDraftSaveWithRevisionMeta env doc.id (Just doc) stAfterHooks.draft mNote mLabel
        _ -> do
            abortPendingNavHandle env (fmap snd st.pendingNavAfterSave)
            modify (\ s -> s { pendingNavAfterSave = Nothing, savedSearch = s.savedSearch { pendingSearchJump = Nothing } })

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
            OfflineSyncAct . CachedDocWriteChecked st.authSessionSeq <$> env.offlineStore.putCachedDocument CachedDocument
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
    modify $ \ s -> s
        { conflictMerge = case s.conflictMerge of
            Just (MergeLoading _ mid) | mid == docId      -> Nothing
            Just (MergeReady ms)      | ms.docId == docId -> Nothing
            other                                         -> other
        , syncConflicts        = Map.insert docId updatedConflict s.syncConflicts
        , pendingOfflineWrites = s.pendingOfflineWrites + 1
        , lastError            = Just env.messages.errSyncInTrashReason
        }
    io $ do
        for_ (currentUserId st) $ \ uid ->
            env.offlineStore.clearPwaLastOpenedDoc (toText st.routing.appBasePath) (Just uid) (Just docId)
        eWrite <- env.offlineStore.putSyncConflict updatedConflict
        when (isRight eWrite) $
            for_ (currentUserId st) (env.offlineStore.broadcastTabEvent . TabPendingUpdated)
        pure (OfflineSyncAct (OfflineWriteChecked st.authSessionSeq (Just docId) eWrite))

-- | 競合中のローカル編集内容をエディタへ再適用し、ブラウザ URL・CodeMirror・ローカルドラフトを同期する。
-- 別文書から遷移した場合に前文書の 'ModePreview' や 'splitFallbackSuppressed' が漏洩しないよう、
-- 同一 Markdown 文書の広幅 'ModeSplit' 以外は編集可能な 'ModeEdit' へ揃える。
applyConflictToEditor :: ClientEnv -> Document -> SyncConflict -> Effect () () ClientState ClientAction
applyConflictToEditor env baseDoc conflict = do
    let localDraft :: EditorDraft
        localDraft = draftFromPendingSave conflict.localSave
    modify $ \ s ->
        let isSameDoc :: Bool
            isSameDoc = fmap (.id) s.selectedDocument == Just baseDoc.id

            isNarrow :: Bool
            isNarrow = s.isNarrowViewport || s.isCompactViewport

            nextMode :: EditorViewMode
            nextMode =
                if isSameDoc
                    && s.editorViewMode == ModeSplit
                    && not isNarrow
                    then ModeSplit
                    else ModeEdit
        in  syncAllDirtyFlags s
                { openingDocumentId       = Nothing
                , autoOpeningDraftId      = Nothing
                , routing = s.routing
                    { openingHistoryMode      = Nothing
                    , openingFromDeepLink     = False
                    , pendingDeepLinkDocId    = Nothing
                    }
                , selectedDocument        = Just baseDoc
                , draft                   = localDraft
                , restoredDraftDocId      = Nothing
                , staleDraftPrompt        = Nothing
                , editorSyncVersion       = s.editorSyncVersion + 1
                , editorStats             = computeTextStats (toText localDraft.body)
                , editorViewMode          = nextMode
                , splitFallbackSuppressed = False
                , canUndo                 = False
                , canRedo                 = False
                , revisionHistory         = resetRevisionHistory s.revisionHistory
                , inspectorTab            = Nothing
                , extRuntime = s.extRuntime
                    { lintDiagnostics         = []
                    , lastLintCommand         = Nothing
                    , extParamPrompt          = Nothing
                    }
                , quickPalette = s.quickPalette
                    { commandPaletteOpen      = False
                    , commandPaletteQuery     = ""
                    }
                , exportModalOpen         = False
                , diffBeforeSave          = closeDiffBeforeSaveState s.diffBeforeSave
                , mobilePane              = PaneEditor
                , lastError               = Nothing
                }
    syncBrowserUrl env HistoryPush (RouteDocument baseDoc.id)
    syncEditorFromCurrentState env True
    syncLocalDraftForCurrentState env

resolveDocumentForOfflineOp :: DocumentId -> Maybe Document -> ClientState -> Maybe Document
resolveDocumentForOfflineOp docId mFallbackDoc st =
    case st.selectedDocument of
        Just selDoc | selDoc.id == docId -> Just selDoc
        _ -> case fmap (.document) (Map.lookup docId st.cachedDocuments) of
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
    case (currentUserId st, resolveDocumentForOfflineOp docId mFallbackDoc st) of
        (Just uid, Just doc) ->
            case validateEditorDraft targetDraft of
                Left vErr -> do
                    abortPendingNavHandle env (fmap snd st.pendingNavAfterSave)
                    modify (\ s -> s { pendingNavAfterSave = Nothing, savedSearch = s.savedSearch { pendingSearchJump = Nothing }, lastError = Just (formatValidationError env.messages vErr) })
                Right validReq -> do
                    let baseRev :: RevisionNumber
                        baseRev = case Map.lookup doc.id st.pendingSaves of
                            Just prev -> prev.baseRevision
                            Nothing   -> doc.revision

                        baseUpdAt :: Maybe UTCTime
                        baseUpdAt = case Map.lookup doc.id st.pendingSaves of
                            Just prev -> prev.baseUpdatedAt <|> Just doc.updatedAt
                            Nothing   -> Just doc.updatedAt

                        baseMeta :: Maybe BaseMetadataSnapshot
                        baseMeta = mergeBaseMetadata
                            (Map.lookup doc.id st.pendingSaves >>= (.baseMetadata))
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
                            , isPinned      = Map.lookup doc.id st.pendingSaves >>= (.isPinned)
                            , baseRevision  = baseRev
                            , baseUpdatedAt = baseUpdAt
                            , baseMetadata  = baseMeta
                            , isLocalCreate =
                                isLocalDocumentId doc.id
                                    || maybe False (.isLocalCreate) (Map.lookup doc.id st.pendingSaves)
                            , queuedAt      = doc.updatedAt
                            , revisionNote  = mNote <|> (Map.lookup doc.id st.pendingSaves >>= (.revisionNote))
                            , snapshotLabel = mLabel <|> (Map.lookup doc.id st.pendingSaves >>= (.snapshotLabel))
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
                        isSameSelected = fmap (.id) st.selectedDocument == Just doc.id

                        mergedDraft :: EditorDraft
                        mergedDraft =
                            if isSameSelected
                                then mergeDraftAfterSave targetDraft (draftFromDocument localDoc) st.draft
                                else st.draft

                        stillDirty :: Bool
                        stillDirty = isSameSelected && isDraftDirty localDoc mergedDraft

                        summary :: DocumentSummary
                        summary = toDocumentSummary localDoc

                        nextSummaries :: [DocumentSummary]
                        nextSummaries = case st.filterState.status of
                            StatusTrashed -> st.documentSummaries
                            _             ->
                                if any (\ item -> item.id == doc.id) st.documentSummaries
                                    then sortDocumentSummaries st.filterState.sortOrder
                                        (summary : filter (\ item -> item.id /= doc.id) st.documentSummaries)
                                    else st.documentSummaries

                        nextCached :: CachedDocument
                        nextCached = CachedDocument
                            { ownerId  = uid
                            , document = localDoc
                            , cachedAt = doc.updatedAt
                            }

                        nextQueue :: Map DocumentId PendingSyncSave
                        nextQueue = enqueuePendingSave pendingItem st.pendingSaves
                    let prevPending :: Maybe PendingSyncSave
                        prevPending = Map.lookup doc.id st.pendingSaves
                    modify $ \ s ->
                        let withCache :: ClientState
                            withCache = insertCachedDocWithLru nextCached $ (if isSameSelected then syncDirtyFlagsKeepPending else id) s
                                { selectedDocument     = if isSameSelected then Just localDoc else s.selectedDocument
                                , draft                = mergedDraft
                                , documentSummaries    = nextSummaries
                                , pendingSaves         = nextQueue
                                , pendingOfflineWrites = s.pendingOfflineWrites + 1
                                , pendingSaveRollbacks = Map.insertWith (\ _ old -> old) doc.id (doc, prevPending) s.pendingSaveRollbacks
                                , syncSkippedDocIds    = Set.delete doc.id s.syncSkippedDocIds
                                , storedDrafts         = if stillDirty then s.storedDrafts else Map.delete doc.id s.storedDrafts
                                , draftSyncState       = if not isSameSelected then s.draftSyncState else if stillDirty then DraftSyncPending else DraftSyncIdle
                                , restoredDraftDocId   = if not isSameSelected || stillDirty then s.restoredDraftDocId else Nothing
                                , staleDraftPrompt     = if isSameSelected then Nothing else s.staleDraftPrompt
                                , diffBeforeSave       = if isSameSelected then closeDiffBeforeSaveState s.diffBeforeSave else s.diffBeforeSave
                                , lastError            = Nothing
                                }
                                & setAutoDismissNotice env.messages.noticeSavedOffline
                            cachedFolderRes :: FolderListResponse
                            cachedFolderRes = collectFolderListFromSummaries uid withCache.filterState.status withCache.cachedDocSummaries
                        in  if withCache.isServingOfflineCache || withCache.networkStatus == NetworkOffline || isNothing (currentAuthSession withCache)
                                then withCache
                                    { availableFolders     = cachedFolderRes.folders
                                    , folderCountsResponse = cachedFolderRes
                                    }
                                else withCache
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
                        pure (OfflineSyncAct (PendingSavePersisted st.authSessionSeq doc.id now eWrite eCache))
                    when stillDirty (syncLocalDraftForCurrentState env)
        _ -> do
            abortPendingNavHandle env (fmap snd st.pendingNavAfterSave)
            modify (\ s -> s { pendingNavAfterSave = Nothing, savedSearch = s.savedSearch { pendingSearchJump = Nothing } })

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
    case (currentUserId st, resolveDocumentForOfflineOp docId mFallbackDoc st) of
        (Just uid, Just doc) ->
            case validateEditorDraft targetDraft of
                Left _ -> pure ()
                Right validReq -> do
                    let baseRev :: RevisionNumber
                        baseRev = case Map.lookup doc.id st.pendingSaves of
                            Just prev -> prev.baseRevision
                            Nothing   -> doc.revision

                        baseUpdAt :: Maybe UTCTime
                        baseUpdAt = case Map.lookup doc.id st.pendingSaves of
                            Just prev -> prev.baseUpdatedAt <|> Just doc.updatedAt
                            Nothing   -> Just doc.updatedAt

                        baseMeta :: Maybe BaseMetadataSnapshot
                        baseMeta = mergeBaseMetadata
                            (Map.lookup doc.id st.pendingSaves >>= (.baseMetadata))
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
                            , isPinned      = Map.lookup doc.id st.pendingSaves >>= (.isPinned)
                            , baseRevision  = baseRev
                            , baseUpdatedAt = baseUpdAt
                            , baseMetadata  = baseMeta
                            , isLocalCreate = False
                            , queuedAt      = doc.updatedAt
                            , revisionNote  = mNote <|> (Map.lookup doc.id st.pendingSaves >>= (.revisionNote))
                            , snapshotLabel = mLabel <|> (Map.lookup doc.id st.pendingSaves >>= (.snapshotLabel))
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
                    modify $ \ s -> s
                        { pendingSaves           = Map.delete doc.id s.pendingSaves
                        , syncConflicts          = Map.insert doc.id conflict s.syncConflicts
                        , conflictWriteRollbacks = Map.insertWith (\ _ old -> old) doc.id (Map.lookup doc.id s.pendingSaves, Map.lookup doc.id s.syncConflicts) s.conflictWriteRollbacks
                        , pendingOfflineWrites   = s.pendingOfflineWrites + 1
                        , lastError              = Nothing
                        }
                    io $ do
                        now <- env.getCurrentUtcTime
                        eWrite <- env.offlineStore.putSyncConflict conflict { detectedAt = now }
                        when (isRight eWrite) $ do
                            env.offlineStore.deletePendingSave uid doc.id
                            env.offlineStore.broadcastTabEvent (TabPendingUpdated uid)
                        pure (OfflineSyncAct (SyncConflictPersisted st.authSessionSeq doc.id eWrite))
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
    when (st.syncLockHeld || st.syncLockRequesting) $ do
        modify (\ s -> s { syncLockHeld = False, syncLockRequesting = False })
        io_ $ do
            env.offlineStore.releaseSyncLock
            for_ (currentUserId st) (env.offlineStore.broadcastTabEvent . TabSyncLockReleased)

-- | 一時通信エラー時に 'NetworkOffline' へ遷移した後、ブラウザがオンライン (@navigator.onLine === true@) のまま
-- オフライン表示へ固着しないよう指数バックオフ付きの再接続ヘルスプローブを予約する。
-- ブラウザ自体がオフライン (@isBrowserOnline == False@) の場合は OS/ブラウザの @online@ イベント復帰を待つ。
scheduleReconnectProbeIfOnline :: ClientEnv -> Effect () () ClientState ClientAction
scheduleReconnectProbeIfOnline env = do
    st <- get
    when (st.syncRetryAttempt < maxSyncRetryAttempts) $ do
        let nextAttempt :: Int
            nextAttempt = st.syncRetryAttempt + 1

            nextSeq :: ReqSeq SyncRetryTag
            nextSeq = nextReqSeq st.syncRetrySeq

            authSeq :: SessionSeq
            authSeq = st.authSessionSeq

            delayMillis :: Int
            delayMillis = syncRetryDelayMs nextAttempt
        modify $ \ s -> s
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
    when (st.syncRetryAttempt < maxSyncRetryAttempts) $ do
        let nextAttempt :: Int
            nextAttempt = st.syncRetryAttempt + 1

            nextSeq :: ReqSeq SyncRetryTag
            nextSeq = nextReqSeq st.syncRetrySeq

            authSeq :: SessionSeq
            authSeq = st.authSessionSeq

            delayMillis :: Int
            delayMillis = syncRetryDelayMs nextAttempt
        modify $ \ s -> s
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
    case st.authState of
        AuthAuthenticated session
            | st.networkStatus == NetworkOnline
                && not st.offlineStoreLoading
                && not st.draftsLoading
                && not st.cursorPositionsLoading
                && not st.docViewModesLoading
                && isNothing st.syncingDocId
                && isNothing st.savingDocument ->
                case nextPendingSyncSaveExcluding st.syncSkippedDocIds st.pendingSaves of
                    Nothing -> do
                        releaseSyncLockIfHeld env
                        unless (Map.null st.pendingSaves) (scheduleSyncBackoffRetry env)
                    Just _
                        | st.syncLockHeld -> executeSyncNextItem env
                        | not st.syncLockRequesting -> do
                            modify (\ s -> s { syncLockRequesting = True })
                            io (OfflineSyncAct . SyncLockAcquired st.authSessionSeq <$> env.offlineStore.acquireSyncLock session.user.id)
                        | otherwise -> pure ()
        AuthOfflineCached{}
            | st.networkStatus == NetworkOnline ->
                triggerRevalidateOfflineAuth env False
        _ -> releaseSyncLockIfHeld env

-- | 未同期保存キューから次の 1 件を取り出し、新規作成または更新 API リクエストを送信する。
executeSyncNextItem :: ClientEnv -> Effect () () ClientState ClientAction
executeSyncNextItem env = do
    st <- get
    case st.authState of
        AuthAuthenticated session
            | st.networkStatus == NetworkOnline
                && not st.offlineStoreLoading
                && not st.draftsLoading
                && not st.cursorPositionsLoading
                && not st.docViewModesLoading
                && isNothing st.syncingDocId
                && isNothing st.savingDocument ->
                case nextPendingSyncSaveExcluding st.syncSkippedDocIds st.pendingSaves of
                    Nothing -> releaseSyncLockIfHeld env
                    Just item -> do
                        modify $ \ s -> s
                            { syncingDocId = Just item.docId
                            , syncingItem  = Just item
                            }
                        if item.isLocalCreate || isLocalDocumentId item.docId
                            then withAuthedApi env (\ api -> OfflineSyncAct . SyncItemCompleted st.authSessionSeq item.docId <$> createDocumentWithIdempotencyKey api session.csrfToken (Just (toText item.docId)) (buildSyncCreateRequest item))
                            else withAuthedApi env (\ api -> OfflineSyncAct . SyncItemCompleted st.authSessionSeq item.docId <$> updateDocument api session.csrfToken item.docId (buildSyncUpdateRequest item))
        _ -> releaseSyncLockIfHeld env

-- | オフラインキャッシュ表示中の場合、キャッシュ済みサマリ一覧を現在フィルタで再構築して状態へ反映する。
refreshOfflineSummariesInState :: ClientState -> ClientState
refreshOfflineSummariesInState base = case currentUserId base of
    Nothing  -> base
    Just uid ->
        let useOfflineView :: Bool
            useOfflineView = base.isServingOfflineCache || base.networkStatus == NetworkOffline || isNothing (currentAuthSession base)

            cachedTags :: [Tag]
            cachedTags = collectCachedTagsByStatus uid base.filterState.status base.cachedDocSummaries
            cachedFolderRes :: FolderListResponse
            cachedFolderRes = collectFolderListFromSummaries uid base.filterState.status base.cachedDocSummaries
            activeSummaries :: [DocumentSummary]
            activeSummaries = filterOfflineSummariesForState uid base
        in  if useOfflineView
                then base
                    { availableTags         = cachedTags
                    , availableFolders      = cachedFolderRes.folders
                    , folderCountsResponse  = cachedFolderRes
                    , documentSummaries     = activeSummaries
                    , totalDocuments        = length activeSummaries
                    , isServingOfflineCache = True
                    }
                else base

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
    when (st.editorViewMode == ModePreview) $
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
    case (st.savedSearch.pendingSearchJump, st.selectedDocument) of
        (Just psj, Just doc) | psj.psjDocId == doc.id -> do
            let resolvedLine :: Maybe Int
                resolvedLine = case psj.psjTargetLine of
                    Just ln | ln >= 1 -> Just ln
                    _ -> do
                        term <- mkSearchTerm psj.psjSearchTerm
                        let pq :: ParsedSearchQuery
                            pq = ParsedSearchQuery
                                { includeTerms = [term]
                                , excludeTerms = []
                                }
                        hitLine <- computeSearchMatchInfo pq (toText doc.title) (toText st.draft.body) doc.folder doc.tags >>= (.firstHitLine)
                        pure (positiveIntValue hitLine)
            modify $ \ s ->
                let withSearch :: ClientState
                    withSearch = s
                        { savedSearch = s.savedSearch { pendingSearchJump = Nothing }
                        , searchPanel       = s.searchPanel
                            { isOpen        = True
                            , showReplace   = False
                            , query         = psj.psjSearchTerm
                            , caseSensitive = False
                            , wholeWord     = False
                            , useRegex      = False
                            , regexError    = Nothing
                            }
                        }
                in  if withSearch.editorViewMode == ModePreview
                        then syncPreviewSearchStatus resolvedLine withSearch
                        else withSearch
            stAfter <- get
            if stAfter.editorViewMode == ModePreview
                then io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)
                else do
                    io_ $ env.sendEditorCmd $ CmdApplySearch EditorSearchParams
                        { query         = psj.psjSearchTerm
                        , replacement   = stAfter.searchPanel.replacement
                        , caseSensitive = False
                        , wholeWord     = False
                        , useRegex      = False
                        }
                    for_ resolvedLine (\ ln -> io_ (env.sendEditorCmd (CmdScrollToLine ln False)))
        (Just _, Just _) -> do
            modify (\ s -> s { savedSearch = s.savedSearch { pendingSearchJump = Nothing } })
            syncSearchAfterPlainOpen
        _ ->
            syncSearchAfterPlainOpen
  where
    syncSearchAfterPlainOpen :: Effect () () ClientState ClientAction
    syncSearchAfterPlainOpen = do
        stNow <- get
        if stNow.editorViewMode == ModePreview
            then when (stNow.searchPanel.isOpen && not (Txt.null stNow.searchPanel.query)) $
                io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)
            else when stNow.searchPanel.isOpen $
                let sp :: SearchPanelState
                    sp = stNow.searchPanel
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
    when st.displaySettings.device.rememberDocViewMode $ do
        modify $ \ s -> s
            { docViewModes          = Map.insert docId mode s.docViewModes
            , viewModeTouchedDocIds = Set.insert docId s.viewModeTouchedDocIds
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
    case currentAuthSession st of
        Nothing -> pure ()
        Just _ -> do
            let authSeq :: SessionSeq
                authSeq = st.authSessionSeq

                nextListSeq :: ReqSeq RevisionListTag
                nextListSeq = nextReqSeq st.revisionHistory.listRequestSeq

                mOffset :: Maybe ListOffset
                mOffset =
                    if isAppend
                        then either (const Nothing) Just (mkListOffset (length st.revisionHistory.revisions))
                        else Nothing

                namedOnlyFlag :: Bool
                namedOnlyFlag = st.revisionHistory.namedOnly

                mQuery :: Maybe Text
                mQuery =
                    let trimmed :: Text
                        trimmed = Txt.strip st.revisionHistory.appliedSearchQuery
                    in  if Txt.null trimmed then Nothing else Just trimmed
            modify $ \ s -> s
                { revisionHistory = s.revisionHistory
                    { documentId     = Just docId
                    , listRequestSeq = nextListSeq
                    , isLoadingList  = not isAppend
                    , isLoadingMore  = isAppend
                    }
                }
            withAuthedApi env (\ api -> RevisionDiffAct . RevisionListLoaded authSeq nextListSeq docId isAppend <$> listDocumentRevisionsFiltered api docId namedOnlyFlag mQuery Nothing mOffset)

-- | 指定文書へのバックリンク一覧をサーバ API (@GET /api/documents/{id}/backlinks@) または
-- オフラインキャッシュから取得／算出する (M67 Phase 3)。
requestDocumentBacklinks :: ClientEnv -> Document -> Effect () () ClientState ClientAction
requestDocumentBacklinks env doc = do
    st <- get
    let authSeq :: SessionSeq
        authSeq = st.authSessionSeq

        nextBlSeq :: ReqSeq BacklinksTag
        nextBlSeq = nextReqSeq st.backlinksState.backlinksSeq
    case currentAuthSession st of
        Just _ | st.networkStatus == NetworkOnline && not (isLocalDocumentId doc.id) -> do
            modify $ \ s -> s
                { backlinksState = s.backlinksState
                    { backlinksDocId     = Just doc.id
                    , backlinksLoading   = True
                    , backlinksFromCache = False
                    , backlinksSeq       = nextBlSeq
                    }
                }
            withAuthedApi env (\ api -> DocumentsAct . BacklinksLoaded authSeq nextBlSeq doc.id <$> getDocumentBacklinks api doc.id)
        _ ->
            let resp :: BacklinksResponse
                resp = computeOfflineBacklinksForState doc st
            in  modify $ \ s -> s
                    { backlinksState = BacklinksState
                        { backlinksDocId     = Just doc.id
                        , backlinksLoading   = False
                        , backlinksItems     = resp.backlinks
                        , backlinksTotal     = nonNegativeIntValue resp.total
                        , backlinksFromCache = True
                        , backlinksSeq       = nextBlSeq
                        }
                    }

-- | 有効な @/shared/<token>@ ルートへ遷移し、未認証公開閲覧 API を取得開始する (M71 Phase 3)。
enterPublicShareRoute :: ClientEnv -> ShareToken -> Effect () () ClientState ClientAction
enterPublicShareRoute env token = do
    st <- get
    let nextSeq :: ReqSeq PublicShareFetchTag
        nextSeq = maybe (nextReqSeq initialReqSeq) (nextReqSeq . (.pubShareFetchSeq)) st.publicShareView

        initDir :: PreviewWritingDirection
        initDir = maybe st.displaySettings.synced.previewWritingDirection (.pubShareWritingDirection) st.publicShareView
    modify $ \ s ->
        let base :: ClientState
            base = closeSettingsModalStateIfIdle (clearSelectedDocumentState s)
        in  base
                { publicShareView              = Just (initialPublicShareViewState nextSeq initDir token)
                , openingDocumentId            = Nothing
                , autoOpeningDraftId           = Nothing
                , routing = base.routing
                    { openingHistoryMode           = Nothing
                    , openingFromDeepLink          = False
                    , pendingDeepLinkDocId         = Nothing
                    , pendingRouteError            = Nothing
                    , suppressInitialDraftAutoOpen = True
                    }
                , savedSearch = base.savedSearch { pendingSearchJump = Nothing }
                , lastError                    = Nothing
                , headerMenuOpen               = False
                , listBottomMenuOpen           = False
                , toolbarMenuOpen              = False
                , openDocRowMenuId             = Nothing
                , quickPalette = base.quickPalette { commandPaletteOpen = False }
                , exportModalOpen              = False
                , backupZip                    = closeBackupZipIfIdle base.backupZip
                , shareModal                   = resetDocumentShareModalState base.shareModal
                }
    io (ShareAct . ShareActPublicLoaded nextSeq token <$> fetchPublicSharedDocument env.apiClient token)

-- | 不正な @/shared/...@ ルートへ遷移し、未存在／無効リンク画面を表示する (M71 Phase 3)。
enterInvalidPublicShareRoute :: Effect () () ClientState ClientAction
enterInvalidPublicShareRoute = do
    st <- get
    let nextSeq :: ReqSeq PublicShareFetchTag
        nextSeq = maybe (nextReqSeq initialReqSeq) (nextReqSeq . (.pubShareFetchSeq)) st.publicShareView

        initDir :: PreviewWritingDirection
        initDir = maybe st.displaySettings.synced.previewWritingDirection (.pubShareWritingDirection) st.publicShareView
    modify $ \ s ->
        let base :: ClientState
            base = closeSettingsModalStateIfIdle (clearSelectedDocumentState s)
        in  base
                { publicShareView              = Just (notFoundPublicShareViewState nextSeq initDir)
                , openingDocumentId            = Nothing
                , autoOpeningDraftId           = Nothing
                , routing = base.routing
                    { openingHistoryMode           = Nothing
                    , openingFromDeepLink          = False
                    , pendingDeepLinkDocId         = Nothing
                    , pendingRouteError            = Nothing
                    , suppressInitialDraftAutoOpen = True
                    }
                , savedSearch = base.savedSearch { pendingSearchJump = Nothing }
                , lastError                    = Nothing
                , headerMenuOpen               = False
                , listBottomMenuOpen           = False
                , toolbarMenuOpen              = False
                , openDocRowMenuId             = Nothing
                , quickPalette = base.quickPalette { commandPaletteOpen = False }
                , exportModalOpen              = False
                , backupZip                    = closeBackupZipIfIdle base.backupZip
                , shareModal                   = resetDocumentShareModalState base.shareModal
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
    when (not st.workspaceLoad.healthFetched && st.networkStatus == NetworkOnline) $
        io (AuthAct . HealthChecked <$> fetchHealth env.apiClient)

-- | 全件オフラインストア (サマリ・ドラフト・未同期キュー・競合・カーソル・表示モード・ユーザー設定) が
-- 未読込であればオンデマンドで読み込みを開始する。
ensureFullOfflineStoreLoaded :: ClientEnv -> Effect () () ClientState ClientAction
ensureFullOfflineStoreLoaded env = do
    st <- get
    when (st.workspaceLoad.isDocumentFirstBoot
            && not st.workspaceLoad.fullOfflineStoreLoaded
            && not st.workspaceLoad.fullOfflineStoreLoading) $
        for_ (currentUserId st) $ \ uid -> do
            let authSeq :: SessionSeq
                authSeq = st.authSessionSeq

                needPrefs :: Bool
                needPrefs = not st.prefsSync.prefsLocalLoaded && not st.prefsSync.prefsLocalLoading
            modify $ \ s -> s
                { offlineStoreLoading    = True
                , draftsLoading          = True
                , cursorPositionsLoading = True
                , docViewModesLoading    = True
                , prefsSync              =
                    if needPrefs
                        then s.prefsSync { prefsLocalLoading = True }
                        else s.prefsSync
                , workspaceLoad          = s.workspaceLoad { fullOfflineStoreLoading = True }
                }
            io $ do
                eSummaries <- env.offlineStore.listCachedDocumentSummaries uid
                ePending   <- env.offlineStore.listPendingSaves uid
                OfflineSyncAct . OfflineSummariesLoaded authSeq eSummaries ePending <$> env.offlineStore.listSyncConflicts uid
            io (OfflineSyncAct . DraftsLoaded authSeq <$> env.draftStorage.listStoredDrafts uid)
            io (OfflineSyncAct . CursorPositionsLoaded authSeq uid <$> env.offlineStore.listCursorPositions uid)
            io (OfflineSyncAct . DocViewModesLoaded authSeq uid <$> env.offlineStore.listDocViewModes uid)
            when needPrefs $
                io (PrefsSyncAct . UserExtensionPrefsLoaded authSeq st.prefsSync.userPrefsMutationSeq uid <$> env.offlineStore.loadUserExtensionPrefs uid)
            when (needPrefs && not st.templateModal.tplServerLoaded && null st.templates) $
                io (PrefsSyncAct . CachedTemplatesLoaded authSeq uid <$> env.offlineStore.loadCachedTemplates uid)
            unless st.quickPalette.localRecentLoaded $
                io (PrefsSyncAct . RecentDocIdsLoaded authSeq uid <$> env.offlineStore.loadRecentDocIds uid)

-- | 文書一覧 ('documentSummaries') が未要求であればオンデマンドで取得を開始する。
ensureDocumentsListLoaded :: ClientEnv -> Effect () () ClientState ClientAction
ensureDocumentsListLoaded env = do
    st <- get
    when (st.workspaceLoad.isDocumentFirstBoot
            && isJust (currentUserProfile st)
            && not st.workspaceLoad.listDataRequested
            && not st.isLoadingDocuments) $
        case currentAuthSession st of
            Just _ | st.networkStatus == NetworkOnline ->
                reloadDocumentsForCurrentFilter env
            _ -> do
                modify (\ s -> s { workspaceLoad = s.workspaceLoad { listDataRequested = True } })
                if st.workspaceLoad.fullOfflineStoreLoaded
                    then reloadDocumentsForCurrentFilter env
                    else ensureFullOfflineStoreLoaded env

-- | タグ・フォルダ一覧が未要求であればオンデマンドで取得を開始する。
ensureTagsAndFoldersLoaded :: ClientEnv -> Effect () () ClientState ClientAction
ensureTagsAndFoldersLoaded env = do
    st <- get
    when (st.workspaceLoad.isDocumentFirstBoot
            && isJust (currentUserProfile st)
            && not st.workspaceLoad.tagsFoldersRequested) $
        case currentAuthSession st of
            Just _ | st.networkStatus == NetworkOnline ->
                reloadTagsAndFolders env
            _ -> do
                modify (\ s -> s { workspaceLoad = s.workspaceLoad { tagsFoldersRequested = True } })
                unless st.workspaceLoad.fullOfflineStoreLoaded $
                    ensureFullOfflineStoreLoaded env

-- | 文書テンプレート一覧が未要求であればオンデマンドで取得を開始する。
ensureTemplatesLoaded :: ClientEnv -> Effect () () ClientState ClientAction
ensureTemplatesLoaded env = do
    st <- get
    when (st.workspaceLoad.isDocumentFirstBoot
            && isJust (currentAuthSession st)
            && st.networkStatus == NetworkOnline
            && not st.workspaceLoad.templatesRequested
            && not st.templateModal.tplLoading) $
        loadUserTemplatesFromServer env

-- | サイドバー可視化時 (一覧画面遷移・PC サイドバー展開・Zen 解除・広幅リサイズ等) に
-- 未読込の文書一覧・タグ・フォルダをオンデマンドで取得開始する。
-- 文書一覧とタグ・フォルダの双方が未要求かつオンライン・既定絞込時は @GET /api/workspace/bootstrap@
-- で 1 リクエストへ集約し、CGI プロセス起動コストを削減する (M77 RF-API-04)。
ensureSidebarWorkspaceLoaded :: ClientEnv -> Effect () () ClientState ClientAction
ensureSidebarWorkspaceLoaded env = do
    st <- get
    let canBatchBootstrap :: Bool
        canBatchBootstrap =
            st.workspaceLoad.isDocumentFirstBoot
                && isJust (currentAuthSession st)
                && st.networkStatus == NetworkOnline
                && not st.workspaceLoad.listDataRequested
                && not st.isLoadingDocuments
                && not st.workspaceLoad.tagsFoldersRequested
                && not (hasActiveFilters st.filterState)
                && st.filterState.sortOrder == defaultDocumentSortOrder
    case (canBatchBootstrap, currentUserId st) of
        (True, Just uid) -> do
            let authSeq :: SessionSeq
                authSeq = st.authSessionSeq

                nextListSeq :: ReqSeq DocsListTag
                nextListSeq = nextReqSeq st.listRequestSeq

                tplSeq :: ReqSeq TemplatesFetchTag
                tplSeq = st.templateModal.tplRequestSeq

                sections :: Set BootstrapSection
                sections = Set.fromList [BootstrapDocuments, BootstrapTags, BootstrapFolders]
            modify $ \ s -> s
                { listRequestSeq     = nextListSeq
                , isLoadingDocuments = True
                , workspaceLoad      = s.workspaceLoad
                    { listDataRequested    = True
                    , tagsFoldersRequested = True
                    }
                }
            withAuthedApi env $ \ api -> do
                now <- env.getCurrentUtcTime
                LifecycleAct . WorkspaceBootstrapLoaded authSeq nextListSeq tplSeq uid st.filterState.status sections now
                    <$> fetchWorkspaceBootstrap api sections (Just st.filterState.status) Nothing
        _ -> do
            ensureDocumentsListLoaded env
            ensureTagsAndFoldersLoaded env

-- | 対象文書が画面に表示・編集開始可能になった直後に、PC 2 ペイン展開時の一覧遅延取得と
-- バックグラウンドアイドル補完 (設定同期・軽量他文書未同期キュー確認) を予約する。
schedulePostOpenIdleHydration :: ClientEnv -> Effect () () ClientState ClientAction
schedulePostOpenIdleHydration env = do
    st <- get
    when st.workspaceLoad.isDocumentFirstBoot $ do
        when (shouldRenderListPane st) $
            ensureSidebarWorkspaceLoaded env
        stAfter <- get
        when (isJust (currentUserProfile stAfter) && not stAfter.workspaceLoad.bgHydrationScheduled) $ do
            let seqNo :: SessionSeq
                seqNo = stAfter.authSessionSeq
            modify (\ s -> s { workspaceLoad = s.workspaceLoad { bgHydrationScheduled = True } })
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
