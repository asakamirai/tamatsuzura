{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 文書の新規作成・テンプレート適用・フォーク・マージ別名保存・複製、
-- および保存実行・オフライン未同期キュー投入・競合退避の更新ヘルパ。
module TamaTsuzura.Client.Update.Core.DocumentOps
    ( createLocalOfflineDocument
    , createLocalOfflineDocumentWithFolder
    , createLocalOfflineDocumentFromRequest
    , executeCreateFromTemplate
    , executeForkFromRevision
    , executeSaveMergedAsNew
    , executeDuplicateDocument
    , duplicateDocumentOffline
    , createLocalDuplicateFromDoc
    , triggerSaveCurrentDocument
    , triggerSaveCurrentDocumentWithRevisionMeta
    , markConflictInTrash
    , applyConflictToEditor
    , queueOfflineDraftSave
    , queueOfflineDraftSaveWithRevisionMeta
    , stashSaveConflictFromDraft
    , stashSaveConflictFromDraftWithMeta
    , draftFromPendingSave
    ) where

import           Control.Applicative                      ((<|>))
import           Control.Monad                            (when)
import           Control.Monad.State.Class                (get)
import           Data.Either                              (isRight)
import           Data.Foldable                            (for_)
import           Data.Function                            ((&))
import           Data.Map.Strict                          (Map)
import qualified Data.Map.Strict                          as Map
import           Data.Maybe                               (isJust, isNothing)
import qualified Data.Set                                 as Set
import           Data.Text                                (Text)
import           Data.Time.Clock                          (UTCTime)
import           Miso                                     (Effect, io, io_, modify)
import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , DocumentsAction(..)
    , DraftCenterMergeAction(..)
    , OfflineSyncAction(..)
    , RevisionDiffAction(..)
    , TemplateAction(..)
    )
import           TamaTsuzura.Client.Api
    ( ApiClientError(..)
    , createDocument
    , createDocumentWithIdempotencyKey
    , getDocument
    , updateDocument
    )
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorage(..)
    , DraftSyncState(..)
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    , computeTextStats
    )
import           TamaTsuzura.Client.FolderTree
    ( buildDuplicateDocumentRequest
    , collectFolderListFromSummaries
    )
import           TamaTsuzura.Client.I18n
    ( DiffUiMessages(..)
    , OrganizeUiMessages(..)
    , UiMessages(..)
    , formatValidationError
    )
import           TamaTsuzura.Client.Ids                   (SessionSeq)
import           TamaTsuzura.Client.Logic                 (runSaveHooksBeforeSave)
import           TamaTsuzura.Client.OfflineSync
    ( BaseMetadataSnapshot(..)
    , CachedDocument(..)
    , ConflictKind(..)
    , EditorViewMode(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , SyncConflict(..)
    , TabSyncEvent(..)
    , enqueuePendingSave
    , isLocalDocumentId
    , mergeBaseMetadata
    , mkLocalDocumentId
    , sortDocumentSummaries
    )
import           TamaTsuzura.Client.Routing
    ( AppRoute(..)
    , HistoryMode(..)
    )
import           TamaTsuzura.Client.State
    ( ActiveEditor(..)
    , ActiveModal(..)
    , ActiveSaveOp(..)
    , BulkOrganizeState(..)
    , BulkTrashState(..)
    , ClientEnv(..)
    , ClientState(..)
    , ConflictMergeState(..)
    , DeviceState(..)
    , EditorDraft(..)
    , ExtensionRuntimeState(..)
    , FilterState(..)
    , MergeSession(..)
    , MobilePane(..)
    , PendingNavigation(..)
    , QuickPaletteState(..)
    , RevisionHistoryState(..)
    , RoutingState(..)
    , SavedSearchState(..)
    , SessionState(..)
    , WorkspaceLoadState(..)
    , WsAccountState(..)
    , WsDraftState(..)
    , WsEditorState(..)
    , WsListState(..)
    , WsOrganizeState(..)
    , WsSyncState(..)
    , WsToolsState(..)
    , WsUiState(..)
    , WsCacheState(..)
    , WsTransferState(..)
    , WorkspaceState(..)
    , activeDraftOrEmpty
    , authModeIsSwrPending
    , authModeSession
    , authModeUserId
    , closeDiffBeforeSaveModal
    , closeModalIf
    , currentAuthSession
    , currentUserId
    , isExtParamPromptModal
    , lruLookup
    , mkActiveEditor
    , modifyWorkspace
    , modifyWorkspaceWithDevice
    , resetRevisionHistory
    , selectedDocId
    , workspaceMaybe
    )
import           TamaTsuzura.Client.State.Helpers
    ( buildCreateRequestFromFilter
    , buildForkDocumentRequest
    , buildMergeSaveAsNewRequest
    , documentFromPendingSave
    , draftFromDocument
    , formatTagsInput
    , insertCachedDocWithLru
    , isCurrentDocumentDirty
    , isDraftDirty
    , mergeDraftAfterSave
    , overlayPendingSaveOnDocument
    , setAutoDismissNotice
    , syncAllDirtyFlags
    , syncDirtyFlagsKeepPending
    , validateEditorDraft
    )
import           TamaTsuzura.Client.Update.Core.AuthGuard (withAuthedApi)
import           TamaTsuzura.Client.Update.Core.Monad
    ( abortPendingNavHandle
    , modifyDeviceM
    , modifyWorkspaceM
    , modifyWorkspaceWithDeviceM
    , syncBrowserUrl
    , syncEditorFromCurrentState
    , syncLocalDraftForCurrentState
    , withWorkspaceM
    )
import           TamaTsuzura.Common.Api
    ( CreateDocumentRequest(..)
    , DocumentStatusFilter(..)
    , FolderListResponse(..)
    , UpdateDocumentRequest(..)
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , UserId
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentId
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , FolderPath
    , RevisionNumber
    , initialRevisionNumber
    , isTrashed
    , toDocumentSummary
    )
import           TamaTsuzura.Common.Revision
    ( RevisionDetail
    , RevisionNote
    , SnapshotLabel
    )
import           TamaTsuzura.Common.Template
    ( DocumentTemplate
    , applyTemplateToCreateRequest
    )
import           TamaTsuzura.Common.Text                  (ToText(..))

-- | オフライン時にローカル一時 ID (@local-*@) を採番して新規文書を未同期キューとキャッシュへ作成する。
createLocalOfflineDocument :: ClientEnv -> Effect () () ClientState ClientAction
createLocalOfflineDocument env = createLocalOfflineDocumentWithFolder env Nothing

-- | 指定フォルダ（または現在フィルタの選択フォルダ）を初期値として、オフライン時にローカル一時 ID の新規文書を作成する。
createLocalOfflineDocumentWithFolder :: ClientEnv -> Maybe FolderPath -> Effect () () ClientState ClientAction
createLocalOfflineDocumentWithFolder env mTargetFolder =
    withWorkspaceM $ \ ws -> do
        let baseReq :: CreateDocumentRequest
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
                , ws { list = ws.list { isCreatingDocument = True } }
                )
            io $ do
                now <- env.getCurrentUtcTime
                case mkLocalDocumentId now nextLocalSeq of
                    Left vErr ->
                        pure (DocumentsAct (DocumentCreated authSeq (Left (ClientValidationError vErr))))
                    Right localId ->
                        let (localDoc, pendingItem) = mkLocalDocAndPendingSave uid localId now initialReq
                        in  pure (DocumentsAct (LocalDocumentCreated authSeq localDoc pendingItem))

mkLocalDocAndPendingSave ::
       UserId
    -> DocumentId
    -> UTCTime
    -> CreateDocumentRequest
    -> (Document, PendingSyncSave)
mkLocalDocAndPendingSave uid localId now createReq =
    (localDoc, pendingItem)
  where
    localDoc :: Document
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

-- | 指定テンプレートへ現在時刻で変数展開を行い、新規文書作成リクエストを確定する (M66 Phase 3)。
executeCreateFromTemplate :: ClientEnv -> DocumentTemplate -> Text -> Effect () () ClientState ClientAction
executeCreateFromTemplate env tpl customTitle = do
    st <- get
    case st.session of
        SessionWorkspace mode ws
            | not (authModeIsSwrPending mode) && not ws.list.isCreatingDocument && not ws.list.isImportingDocument -> do
                let authSeq :: SessionSeq
                    authSeq = st.device.authSessionSeq

                    baseReq :: CreateDocumentRequest
                    baseReq = buildCreateRequestFromFilter ws.list.filterState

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
                    ws.tools.revisionHistory.isForkingRev
                        || ws.list.isCreatingDocument
                        || ws.list.isImportingDocument
                        || isJust ws.organize.duplicatingDocId
                        || ws.organize.bulkOrganize.isMutating
                        || ws.transfer.bulkTrash.isBulkTrashMutating
                        || isJust ws.editor.activeSave
                        || isJust ws.editor.mutatingDocumentId
                        || isJust ws.editor.restoringRevisionDoc
                        || ws.ui.isLoggingOut

                mSourceDoc :: Maybe Document
                mSourceDoc = case ws.editor.activeEditor of
                    Just ed | ed.selectedDoc.id == targetDocId -> Just ed.selectedDoc
                    _                                          -> fmap (.document) (lruLookup targetDocId ws.cache.cachedDocLru)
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
                                            , w { tools = w.tools { revisionHistory = w.tools.revisionHistory { isForkingRev = True } } }
                                            )
                                        withAuthedApi env (\ api -> RevisionDiffAct . RevisionForked st.device.authSessionSeq <$> createDocument api session.csrfToken createReq)
                    _ -> pure ()
        _ -> pure ()

-- | 解決済み 3-way マージ結果を別名の新規文書として保存する (@POST /api/documents@; M68 Phase 2)。
executeSaveMergedAsNew :: ClientEnv -> Effect () () ClientState ClientAction
executeSaveMergedAsNew env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws -> case (authModeSession mode, ws.ui.activeModal) of
            (Just session, Just (ModalConflictMerge (MergeReady ms)))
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
                        Right createReq -> do
                            let fromTrash :: Bool
                                fromTrash = ws.list.filterState.status == StatusTrashed
                            modifyWorkspaceWithDeviceM $ \ d w ->
                                ( d { lastError = Nothing }
                                , w
                                    { list = w.list
                                        { isCreatingDocument           = True
                                        , pendingListReloadAfterCreate = fromTrash
                                        }
                                    , ui   = w.ui { activeModal = Just (ModalConflictMerge (MergeReady ms { isSavingAsNew = True })) }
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
                                overlayIfPending d = case Map.lookup targetId ws.sync.pendingSaves of
                                    Just ps | ps.ownerId == uid -> overlayPendingSaveOnDocument ps d
                                    _                           -> d

                                mInMemoryDoc :: Maybe Document
                                mInMemoryDoc = case ws.editor.activeEditor of
                                    Just ed | ed.selectedDoc.id == targetId -> Just ed.selectedDoc
                                    _
                                        | isLocalDocumentId targetId ->
                                            case lruLookup targetId ws.cache.cachedDocLru of
                                                Just cd | cd.ownerId == uid -> Just (overlayIfPending cd.document)
                                                _ -> case Map.lookup targetId ws.sync.pendingSaves of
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
                                                        , w { organize = w.organize { duplicatingDocId = Just targetId } }
                                                        )
                                                    withAuthedApi env (\ api -> DocumentsAct . DocumentDuplicated st.device.authSessionSeq <$> createDocument api session.csrfToken createReq)
                                    Nothing
                                        | isLocalDocumentId targetId ->
                                            duplicateDocumentOffline env uid targetId
                                        | otherwise -> do
                                            modifyWorkspaceWithDeviceM $ \ d w ->
                                                ( d { lastError = Nothing, statusNotice = Nothing }
                                                , w { organize = w.organize { duplicatingDocId = Just targetId } }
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
                overlayIfPending d = case Map.lookup targetId ws.sync.pendingSaves of
                    Just ps | ps.ownerId == uid -> overlayPendingSaveOnDocument ps d
                    _                           -> d

                mDoc :: Maybe Document
                mDoc = case ws.editor.activeEditor of
                    Just ed | ed.selectedDoc.id == targetId -> Just ed.selectedDoc
                    _ -> case lruLookup targetId ws.cache.cachedDocLru of
                        Just cd | cd.ownerId == uid -> Just (overlayIfPending cd.document)
                        _ -> case Map.lookup targetId ws.sync.pendingSaves of
                            Just ps | ps.ownerId == uid -> Just (documentFromPendingSave ps)
                            _                           -> Nothing
            in  case mDoc of
                    Just doc
                        | isTrashed doc ->
                            modifyWorkspaceM (\ w -> w { organize = w.organize { duplicatingDocId = Nothing } })
                        | otherwise ->
                            createLocalDuplicateFromDoc env uid doc
                    Nothing -> do
                        modifyWorkspaceWithDeviceM $ \ d w ->
                            ( d { lastError = Nothing, statusNotice = Nothing }
                            , w { organize = w.organize { duplicatingDocId = Just targetId } }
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
                , w { organize = w.organize { duplicatingDocId = Nothing } }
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
                , w { organize = w.organize { duplicatingDocId = Just sourceDoc.id } }
                )
            io $ do
                now <- env.getCurrentUtcTime
                case mkLocalDocumentId now nextLocalSeq of
                    Left vErr ->
                        pure (DocumentsAct (DocumentDuplicated authSeq (Left (ClientValidationError vErr))))
                    Right localId ->
                        let (localDoc, pendingItem) = mkLocalDocAndPendingSave uid localId now createReq
                        in  pure (DocumentsAct (LocalDocumentDuplicated authSeq localDoc pendingItem))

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
                mergeAllowsSave = case ws.ui.activeModal of
                    Just (ModalConflictMerge (MergeReady ms)) ->
                        fmap snd ws.ui.pendingNavAfterSave == Just NavSaveMergedAsNew
                            && not ms.isSavingMerge
                            && not ms.isSavingAsNew
                    Just (ModalConflictMerge MergeLoading{}) -> False
                    _ -> True
            in  case ws.editor.activeEditor of
                    Just ed | authModeIsSwrPending mode ->
                        when (not (isTrashed ed.selectedDoc) && (isCurrentDocumentDirty st || isDraftDirty ed.selectedDoc ed.draft)) $
                            modifyWorkspaceM (\ w -> w { account = w.account { workspaceLoad = w.account.workspaceLoad { swrPendingSave = True } } })
                    Just ed
                        | not (isTrashed ed.selectedDoc)
                            && ( isCurrentDocumentDirty st
                                    || isDraftDirty ed.selectedDoc ed.draft
                                    || ( st.device.networkStatus == NetworkOnline
                                            && isJust (authModeSession mode)
                                            && (isLocalDocumentId ed.selectedDoc.id || Map.member ed.selectedDoc.id ws.sync.pendingSaves)
                                       )
                               )
                            && isNothing ws.editor.activeSave
                            && isNothing ws.editor.restoringRevisionDoc
                            && mergeAllowsSave
                            && ws.sync.syncingDocId /= Just ed.selectedDoc.id -> do
                            let doc :: Document
                                doc = ed.selectedDoc

                                (stHooked0, changedHooks) =
                                    if null ws.tools.extRuntime.saveHookCommands
                                        then (st, 0)
                                        else runSaveHooksBeforeSave env.extensions st
                                hadStaleDiags :: Bool
                                hadStaleDiags = changedHooks > 0 && not (null (maybe [] (.tools.extRuntime.lintDiagnostics) (workspaceMaybe stHooked0)))
                                stAfterHooks :: ClientState
                                stAfterHooks =
                                    if hadStaleDiags
                                        then modifyWorkspace (\ w -> w { tools = w.tools { extRuntime = w.tools.extRuntime { lintDiagnostics = [] } } }) stHooked0
                                        else stHooked0
                                hookedDraft :: EditorDraft
                                hookedDraft = activeDraftOrEmpty stAfterHooks
                                pendingSavesAfter :: Map DocumentId PendingSyncSave
                                pendingSavesAfter = maybe Map.empty (.sync.pendingSaves) (workspaceMaybe stAfterHooks)
                                pendingNavAfter :: Maybe (DocumentId, PendingNavigation)
                                pendingNavAfter = workspaceMaybe stAfterHooks >>= (.ui.pendingNavAfterSave)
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
                                        , w { ui = w.ui { pendingNavAfterSave = Nothing } }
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
                                                    { editor = w.editor
                                                        { activeSave = Just ActiveSaveOp
                                                        { docId         = doc.id
                                                        , sentDraft     = hookedDraft
                                                        , baseDocument  = doc
                                                        , revisionNote  = mNote
                                                        , snapshotLabel = mLabel
                                                        }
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
                        abortPendingNavHandle env (fmap snd ws.ui.pendingNavAfterSave)
                        modifyWorkspaceM (\ w -> w
                            { organize = w.organize { savedSearch = w.organize.savedSearch { pendingSearchJump = Nothing } }
                            , ui       = w.ui { pendingNavAfterSave = Nothing }
                            })
        _ -> pure ()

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
                        { sync = w.sync
                            { syncConflicts        = Map.insert docId updatedConflict w.sync.syncConflicts
                            , pendingOfflineWrites = w.sync.pendingOfflineWrites + 1
                            }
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
                                    && w.editor.editorViewMode == ModeSplit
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
                                { editor = w.editor
                                    { openingDocumentId       = Nothing
                                    , autoOpeningDraftId      = Nothing
                                    , activeEditor            = Just (mkActiveEditor baseDoc localDraft (computeTextStats (toText localDraft.body)))
                                    , editorViewMode          = nextMode
                                    , splitFallbackSuppressed = False
                                    , mobilePane              = PaneEditor
                                    }
                                , drafts = w.drafts
                                    { restoredDraftDocId = Nothing
                                    , staleDraftPrompt   = Nothing
                                    }
                                , ui     = w.ui { inspectorTab = Nothing }
                                , tools  = w.tools
                                    { revisionHistory = resetRevisionHistory w.tools.revisionHistory
                                    , extRuntime      = w.tools.extRuntime
                                    { lintDiagnostics = []
                                    , lastLintCommand = Nothing
                                    }
                                    , quickPalette    = w.tools.quickPalette
                                    { commandPaletteQuery = ""
                                    }
                                    }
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
    case ws.editor.activeEditor of
        Just ed | ed.selectedDoc.id == docId -> Just ed.selectedDoc
        _ -> case fmap (.document) (lruLookup docId ws.cache.cachedDocLru) of
            Just cachedDoc -> Just cachedDoc
            Nothing        -> case mFallbackDoc of
                Just fbDoc | fbDoc.id == docId -> Just fbDoc
                _                              -> Nothing

buildPendingSyncSaveFromReq ::
       UserId
    -> Document
    -> UpdateDocumentRequest
    -> Map DocumentId PendingSyncSave
    -> Bool
    -> Maybe RevisionNote
    -> Maybe SnapshotLabel
    -> PendingSyncSave
buildPendingSyncSaveFromReq uid doc validReq pendingMap isLocalCreateFlag mNote mLabel =
    PendingSyncSave
        { docId         = doc.id
        , ownerId       = uid
        , title         = validReq.title
        , body          = validReq.body
        , format        = validReq.format
        , folder        = validReq.folder
        , tags          = validReq.tags
        , isPinned      = mPrev >>= (.isPinned)
        , baseRevision  = baseRev
        , baseUpdatedAt = baseUpdAt
        , baseMetadata  = baseMeta
        , isLocalCreate = isLocalCreateFlag
        , queuedAt      = doc.updatedAt
        , revisionNote  = mNote <|> (mPrev >>= (.revisionNote))
        , snapshotLabel = mLabel <|> (mPrev >>= (.snapshotLabel))
        }
  where
    mPrev :: Maybe PendingSyncSave
    mPrev = Map.lookup doc.id pendingMap

    baseRev :: RevisionNumber
    baseRev = maybe doc.revision (.baseRevision) mPrev

    baseUpdAt :: Maybe UTCTime
    baseUpdAt = (mPrev >>= (.baseUpdatedAt)) <|> Just doc.updatedAt

    baseMeta :: Maybe BaseMetadataSnapshot
    baseMeta = mergeBaseMetadata
        (mPrev >>= (.baseMetadata))
        (Just (BaseMetadataSnapshot doc.folder doc.tags (Just doc.isPinned)))

-- | オフラインまたはネットワーク失敗時に現在の編集ドラフトを未同期保存キュー ('PendingSyncSave') へ積む。
queueOfflineDraftSave :: ClientEnv -> DocumentId -> Maybe Document -> EditorDraft -> Effect () () ClientState ClientAction
queueOfflineDraftSave env docId mFallbackDoc targetDraft =
    queueOfflineDraftSaveWithRevisionMeta env docId mFallbackDoc targetDraft Nothing Nothing

-- | 任意のリビジョンメモ・名前付きスナップショットラベルを引き継ぎつつ、
-- 現在の編集ドラフトを未同期保存キュー ('PendingSyncSave') へ積む (M68 Phase 1)。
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
                                abortPendingNavHandle env (fmap snd ws.ui.pendingNavAfterSave)
                                modifyWorkspaceWithDeviceM $ \ d w ->
                                    ( d { lastError = Just (formatValidationError env.messages vErr) }
                                    , w
                                        { organize = w.organize { savedSearch = w.organize.savedSearch { pendingSearchJump = Nothing } }
                                        , ui       = w.ui { pendingNavAfterSave = Nothing }
                                        }
                                    )
                            Right validReq -> do
                                let prevPending :: Maybe PendingSyncSave
                                    prevPending = Map.lookup doc.id ws.sync.pendingSaves

                                    isLocalCreateFlag :: Bool
                                    isLocalCreateFlag =
                                        isLocalDocumentId doc.id
                                            || maybe False (.isLocalCreate) prevPending

                                    pendingItem :: PendingSyncSave
                                    pendingItem =
                                        buildPendingSyncSaveFromReq uid doc validReq ws.sync.pendingSaves isLocalCreateFlag mNote mLabel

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
                                    nextSummaries = case ws.list.filterState.status of
                                        StatusTrashed -> ws.list.documentSummaries
                                        _             ->
                                            if any (\ item -> item.id == doc.id) ws.list.documentSummaries
                                                then sortDocumentSummaries ws.list.filterState.sortOrder
                                                    (summary : filter (\ item -> item.id /= doc.id) ws.list.documentSummaries)
                                                else ws.list.documentSummaries

                                    nextCached :: CachedDocument
                                    nextCached = CachedDocument
                                        { ownerId  = uid
                                        , document = localDoc
                                        , cachedAt = doc.updatedAt
                                        }

                                    nextQueue :: Map DocumentId PendingSyncSave
                                    nextQueue = enqueuePendingSave pendingItem ws.sync.pendingSaves
                                modify $ \ s ->
                                    let withCache :: ClientState
                                        withCache = insertCachedDocWithLru nextCached
                                            $ (if isSameSelected then syncDirtyFlagsKeepPending else id)
                                            $ modifyWorkspaceWithDevice
                                                (\ d w ->
                                                    ( d { lastError = Nothing }
                                                    , w
                                                        { list   = w.list { documentSummaries = nextSummaries }
                                                        , editor = w.editor
                                                            { activeEditor = if isSameSelected
                                                            then fmap (\ ed -> ed { selectedDoc = localDoc, draft = mergedDraft }) w.editor.activeEditor
                                                            else w.editor.activeEditor
                                                            }
                                                        , drafts = w.drafts
                                                            { storedDrafts       = if stillDirty then w.drafts.storedDrafts else Map.delete doc.id w.drafts.storedDrafts
                                                            , draftSyncState     = if not isSameSelected then w.drafts.draftSyncState else if stillDirty then DraftSyncPending else DraftSyncIdle
                                                            , restoredDraftDocId = if not isSameSelected || stillDirty then w.drafts.restoredDraftDocId else Nothing
                                                            , staleDraftPrompt   = if isSameSelected then Nothing else w.drafts.staleDraftPrompt
                                                            }
                                                        , sync   = w.sync
                                                            { pendingSaves         = nextQueue
                                                            , pendingOfflineWrites = w.sync.pendingOfflineWrites + 1
                                                            , pendingSaveRollbacks = Map.insertWith (\ _ old -> old) doc.id (doc, prevPending) w.sync.pendingSaveRollbacks
                                                            , syncSkippedDocIds    = Set.delete doc.id w.sync.syncSkippedDocIds
                                                            }
                                                        }
                                                    )
                                                )
                                                s
                                            & (if isSameSelected then closeDiffBeforeSaveModal else id)
                                            & setAutoDismissNotice env.messages.noticeSavedOffline
                                    in  case withCache.session of
                                            SessionWorkspace mC wsC
                                                | wsC.cache.isServingOfflineCache || withCache.device.networkStatus == NetworkOffline || isNothing (authModeSession mC) ->
                                                    let cachedFolderRes :: FolderListResponse
                                                        cachedFolderRes = collectFolderListFromSummaries uid wsC.list.filterState.status wsC.cache.cachedDocSummaries
                                                    in  withCache
                                                            { session = SessionWorkspace mC wsC
                                                                { organize = wsC.organize
                                                                    { availableFolders     = cachedFolderRes.folders
                                                                    , folderCountsResponse = cachedFolderRes
                                                                    }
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
                        abortPendingNavHandle env (fmap snd ws.ui.pendingNavAfterSave)
                        modifyWorkspaceM (\ w -> w
                            { organize = w.organize { savedSearch = w.organize.savedSearch { pendingSearchJump = Nothing } }
                            , ui       = w.ui { pendingNavAfterSave = Nothing }
                            })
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
                                let localItem :: PendingSyncSave
                                    localItem =
                                        buildPendingSyncSaveFromReq uid doc validReq ws.sync.pendingSaves False mNote mLabel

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
                                        { sync = w.sync
                                            { pendingSaves           = Map.delete doc.id w.sync.pendingSaves
                                            , syncConflicts          = Map.insert doc.id conflict w.sync.syncConflicts
                                            , conflictWriteRollbacks = Map.insertWith (\ _ old -> old) doc.id (Map.lookup doc.id w.sync.pendingSaves, Map.lookup doc.id w.sync.syncConflicts) w.sync.conflictWriteRollbacks
                                            , pendingOfflineWrites   = w.sync.pendingOfflineWrites + 1
                                            }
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
