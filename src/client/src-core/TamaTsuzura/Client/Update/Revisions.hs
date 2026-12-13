{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.Update.Revisions
    ( handleToggleRevisionHistory
    , handleRefreshRevisionHistory
    , handleLoadMoreRevisions
    , handleRevisionListLoaded
    , handleSelectRevision
    , handleRevisionDetailLoaded
    , handleSetRevisionDetailTab
    , handleSetCompareFromRevision
    , handleSetCompareToRevision
    , handleSetCompareContextLines
    , handleSetDiffDisplayMode
    , handleOpenDiffBeforeSaveModal
    , handleCloseDiffBeforeSaveModal
    , handleSetDiffBeforeSaveContext
    , handleExpandDiffBeforeSave
    , handleSaveFromDiffBeforeSave
    , handleCompareRevisions
    , handleRevisionsCompared
    , handleRequestRestoreRevision
    , handleCancelRestoreRevision
    , handleConfirmRestoreRevision
    , handleRevisionRestored
    , handleExpandRevisionBody
    , handleExpandRevisionDiff
    ) where

import           Control.Applicative             ((<|>))
import           Control.Monad                   (when)
import           Control.Monad.State.Class       (get)
import           Data.Foldable                   (for_)
import           Data.Maybe                      (isJust, isNothing)
import           Miso                            (Effect, io_, modify)
import           TamaTsuzura.Client.Api
    ( ApiClientError(..)
    , compareDocumentRevisionsWithContext
    , getDocumentRevision
    , restoreDocumentRevision
    )
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorage(..)
    )
import           TamaTsuzura.Client.I18n
    ( formatValidationError
    )
import           TamaTsuzura.Client.OfflineSync
    ( NetworkStatus(..)
    , OfflineStore(..)
    , TabSyncEvent(..)
    , isLocalDocumentId
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    )
import           TamaTsuzura.Common.Diff
    ( defaultContextLines
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentId
    , RevisionNumber
    , isTrashed
    )
import           TamaTsuzura.Common.InlineDiff   (DiffDisplayMode(..))
import           TamaTsuzura.Common.Revision
    ( RestoreRevisionRequest(..)
    , RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionListResponse(..)
    , RevisionSummary(..)
    )
import           TamaTsuzura.Common.Validation
    ( maxDiffContextLines
    , minDiffContextLines
    )
import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    )
import           TamaTsuzura.Client.Logic
    ( applyRevisionListLoaded
    , applyRevisionDetailLoaded
    , applyRevisionCompareLoaded
    , applyRevisionRestored
    )
import           TamaTsuzura.Client.State
    ( ClientEnv(..)
    , currentAuthSession
    , currentUserProfile
    , currentUserId
    , RevisionDetailTab(..)
    , RevisionHistoryState(..)
    , resetRevisionHistory
    , DiffBeforeSaveContext(..)
    , DiffBeforeSaveState(..)
    , closeDiffBeforeSaveState
    , defaultRevBodyDisplayLimit
    , defaultDiffLineLimit
    , ClientState(..)
    )
import           TamaTsuzura.Client.State.Helpers
    ( buildDiffBeforeSaveState
    , validateEditorDraft
    , hasBlockingModalOpen
    )
import           TamaTsuzura.Client.Update.Core
    ( withAuthedApi
    , guardAuthResponse
    , triggerSaveCurrentDocument
    , cacheDocumentLocally
    , syncEditorFromCurrentState
    , loadRevisionListForDocument
    , requestDocumentBacklinks
    )

-- | 'ToggleRevisionHistory' アクションを処理する: リビジョン履歴パネルの開閉
handleToggleRevisionHistory :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleRevisionHistory env = do
    st <- get
    case st.selectedDocument of
        Nothing -> pure ()
        Just doc
            | isLocalDocumentId doc.id -> pure ()
            | otherwise ->
                if st.revisionHistory.isHistoryOpen
                    then modify $ \ s -> s
                        { revisionHistory = resetRevisionHistory s.revisionHistory
                        }
                    else when (isJust (currentAuthSession st) && st.networkStatus == NetworkOnline) $ do
                        modify $ \ s -> s
                            { extensionsPanelOpen = False
                            , revisionHistory     = (resetRevisionHistory s.revisionHistory)
                                { isHistoryOpen = True
                                , documentId    = Just doc.id
                                }
                            , lastError = Nothing
                            }
                        loadRevisionListForDocument env doc.id False

-- | 'RefreshRevisionHistory' アクションを処理する: 現在開いている文書のリビジョン履歴一覧を再取得する
handleRefreshRevisionHistory :: ClientEnv -> Effect () () ClientState ClientAction
handleRefreshRevisionHistory env = do
    st <- get
    case st.selectedDocument of
        Just doc | st.revisionHistory.isHistoryOpen ->
            loadRevisionListForDocument env doc.id False
        _ -> pure ()

-- | 'LoadMoreRevisions' アクションを処理する: 現在開いている文書のリビジョン履歴の次ページを追加取得する
handleLoadMoreRevisions :: ClientEnv -> Effect () () ClientState ClientAction
handleLoadMoreRevisions env = do
    st <- get
    case st.selectedDocument of
        Just doc
            | st.revisionHistory.isHistoryOpen
                && not st.revisionHistory.isLoadingList
                && not st.revisionHistory.isLoadingMore
                && length st.revisionHistory.revisions < st.revisionHistory.totalRevisions ->
                loadRevisionListForDocument env doc.id True
        _ -> pure ()

-- | 'RevisionListLoaded' アクションを処理する: @GET /api/documents/{id}/revisions@ の結果受信 (認証世代, 一覧世代, 文書 ID, 追加読み込みフラグ, 結果)
handleRevisionListLoaded ::
       ClientEnv
    -> Int
    -> Int
    -> DocumentId
    -> Bool
    -> Either ApiClientError RevisionListResponse
    -> Effect () () ClientState ClientAction
handleRevisionListLoaded env seqNo reqSeq docId isAppend eList =
    guardAuthResponse env seqNo eList $ do
        stBefore <- get
        let prevDetail :: Maybe RevisionDetail
            prevDetail = stBefore.revisionHistory.revisionDetail
        modify (applyRevisionListLoaded env.messages reqSeq docId isAppend eList)
        stAfter <- get
        case eList of
            Right _
                | stAfter.revisionHistory.isHistoryOpen
                    && stAfter.revisionHistory.documentId == Just docId ->
                    case stAfter.revisionHistory.selectedRevision of
                        Just revNo
                            | fmap (\ d -> (d.documentId, d.revision)) prevDetail /= Just (docId, revNo)
                                || isNothing stAfter.revisionHistory.revisionDetail ->
                                loadRevisionDetailForDocument env docId revNo
                        _ -> pure ()
            _ -> pure ()

-- | 'SelectRevision' アクションを処理する: 履歴一覧から特定リビジョンを選択し詳細を取得する
handleSelectRevision :: ClientEnv -> RevisionNumber -> Effect () () ClientState ClientAction
handleSelectRevision env revNo = do
    st <- get
    case st.selectedDocument of
        Just doc | st.revisionHistory.isHistoryOpen -> do
            modify $ \ s -> s
                { revisionHistory = s.revisionHistory
                    { selectedRevision  = Just revNo
                    , confirmRestoreRev = Nothing
                    }
                }
            loadRevisionDetailForDocument env doc.id revNo
        _ -> pure ()

-- | 'RevisionDetailLoaded' アクションを処理する: @GET /api/documents/{id}/revisions/{revision}@ の結果受信 (認証世代, 詳細世代, 文書 ID, リビジョン番号, 結果)
handleRevisionDetailLoaded ::
       ClientEnv
    -> Int
    -> Int
    -> DocumentId
    -> RevisionNumber
    -> Either ApiClientError RevisionDetail
    -> Effect () () ClientState ClientAction
handleRevisionDetailLoaded env seqNo reqSeq docId revNo eDetail =
    guardAuthResponse env seqNo eDetail $
        modify (applyRevisionDetailLoaded env.messages reqSeq docId revNo eDetail)

-- | 'SetRevisionDetailTab' アクションを処理する: リビジョン詳細ビューの本文 / 差分 / 2 版比較タブ切替
handleSetRevisionDetailTab :: ClientEnv -> RevisionDetailTab -> Effect () () ClientState ClientAction
handleSetRevisionDetailTab env nextTab = do
    st <- get
    case nextTab of
        RevTabCompare -> do
            let rh :: RevisionHistoryState
                rh = st.revisionHistory

                (defFrom, defTo) = defaultComparePair rh.selectedRevision rh.revisions

                nextFrom :: Maybe RevisionNumber
                nextFrom = rh.compareFromRev <|> defFrom

                nextTo :: Maybe RevisionNumber
                nextTo = rh.compareToRev <|> defTo
            modify $ \ s -> s
                { revisionHistory = s.revisionHistory
                    { activeTab      = RevTabCompare
                    , compareFromRev = nextFrom
                    , compareToRev   = nextTo
                    }
                }
            case (st.selectedDocument, nextFrom, nextTo) of
                (Just doc, Just fromRev, Just toRev)
                    | isNothing rh.compareResult -> loadRevisionCompare env doc.id fromRev toRev
                _ -> pure ()
        _ ->
            modify $ \ s -> s
                { revisionHistory = s.revisionHistory
                    { activeTab     = nextTab
                    , diffLineLimit = defaultDiffLineLimit
                    }
                }

-- | 'SetCompareFromRevision' アクションを処理する: 任意 2 版比較の比較元リビジョン番号を選択する
handleSetCompareFromRevision :: RevisionNumber -> Effect () () ClientState ClientAction
handleSetCompareFromRevision revNo =
    modify $ \ s -> s
        { revisionHistory = s.revisionHistory { compareFromRev = Just revNo }
        }

-- | 'SetCompareToRevision' アクションを処理する: 任意 2 版比較の比較先リビジョン番号を選択する
handleSetCompareToRevision :: RevisionNumber -> Effect () () ClientState ClientAction
handleSetCompareToRevision revNo =
    modify $ \ s -> s
        { revisionHistory = s.revisionHistory { compareToRev = Just revNo }
        }

-- | 'SetCompareContextLines' アクションを処理する: 任意 2 版比較 API (@context@) のコンテキスト行数を変更する
handleSetCompareContextLines :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleSetCompareContextLines env rawCtx = do
    stBefore <- get
    let clampedCtx :: Int
        clampedCtx = max minDiffContextLines (min maxDiffContextLines rawCtx)
    when (clampedCtx /= stBefore.revisionHistory.compareContextLines) $ do
        modify $ \ s -> s
            { revisionHistory = s.revisionHistory
                { compareContextLines = clampedCtx
                , diffLineLimit       = defaultDiffLineLimit
                }
            }
        st <- get
        case (st.selectedDocument, st.revisionHistory.compareFromRev, st.revisionHistory.compareToRev) of
            (Just doc, Just fromRev, Just toRev)
                | st.revisionHistory.isHistoryOpen
                    && (isJust st.revisionHistory.compareResult || st.revisionHistory.isLoadingCompare)
                    && st.networkStatus == NetworkOnline
                    && isJust (currentAuthSession st) ->
                    loadRevisionCompare env doc.id fromRev toRev
            _ -> pure ()

-- | 'SetDiffDisplayMode' アクションを処理する: 差分表示レイアウトモード (Unified / Side-by-Side) を切り替える
handleSetDiffDisplayMode :: DiffDisplayMode -> Effect () () ClientState ClientAction
handleSetDiffDisplayMode mode =
    modify (\ s -> s { diffViewMode = mode })

-- | 'OpenDiffBeforeSaveModal' アクションを処理する: 保存前差分確認モーダルを開き、直近保存版と未保存ドラフトの差分を表示する
handleOpenDiffBeforeSaveModal :: Effect () () ClientState ClientAction
handleOpenDiffBeforeSaveModal = do
    st <- get
    case (currentUserProfile st, st.selectedDocument) of
        (Just _, Just doc)
            | not (isTrashed doc)
                && isNothing st.savingDocument
                && isNothing st.mutatingDocumentId
                && isNothing st.restoringRevisionDoc
                && st.syncingDocId /= Just doc.id
                && (not (hasBlockingModalOpen st) || st.diffBeforeSave.diffModalOpen) ->
                let nextDiffState :: DiffBeforeSaveState
                    nextDiffState = buildDiffBeforeSaveState st.diffBeforeSave.saveDiffContext doc st.draft
                in  modify $ \ s -> s
                        { diffBeforeSave      = nextDiffState
                        , commandPaletteOpen  = False
                        , commandPaletteQuery = ""
                        , shortcutsModalOpen  = False
                        , exportModalOpen     = False
                        , headerMenuOpen      = False
                        , toolbarMenuOpen     = False
                        , statsPopoverOpen    = False
                        }
        _ -> pure ()

-- | 'CloseDiffBeforeSaveModal' アクションを処理する: 保存前差分確認モーダルを閉じる
handleCloseDiffBeforeSaveModal :: Effect () () ClientState ClientAction
handleCloseDiffBeforeSaveModal =
    modify (\ s -> s { diffBeforeSave = closeDiffBeforeSaveState s.diffBeforeSave })

-- | 'SetDiffBeforeSaveContext' アクションを処理する: 保存前差分確認モーダルのコンテキスト行数オプションを変更して差分を再計算する
handleSetDiffBeforeSaveContext :: DiffBeforeSaveContext -> Effect () () ClientState ClientAction
handleSetDiffBeforeSaveContext rawCtx = do
    let normalizedCtx :: DiffBeforeSaveContext
        normalizedCtx = case rawCtx of
            SaveDiffContextLines n -> SaveDiffContextLines (max minDiffContextLines n)
            SaveDiffContextFull    -> SaveDiffContextFull
    st <- get
    case st.selectedDocument of
        Just doc | st.diffBeforeSave.diffModalOpen && not (isTrashed doc) ->
            modify $ \ s -> s
                { diffBeforeSave = buildDiffBeforeSaveState normalizedCtx doc s.draft
                }
        _ ->
            modify $ \ s -> s
                { diffBeforeSave = s.diffBeforeSave { saveDiffContext = normalizedCtx }
                }

-- | 'ExpandDiffBeforeSave' アクションを処理する: 保存前差分確認モーダルの表示行数上限を拡張する ('True' で全表示)
handleExpandDiffBeforeSave :: Bool -> Effect () () ClientState ClientAction
handleExpandDiffBeforeSave showAll =
    modify $ \ s ->
        let cur :: Int
            cur = s.diffBeforeSave.saveDiffLineLimit
            nextLim :: Int
            nextLim
                | showAll                                = maxBound
                | cur > maxBound - defaultDiffLineLimit  = maxBound
                | otherwise                              = cur + defaultDiffLineLimit
        in  s { diffBeforeSave = s.diffBeforeSave { saveDiffLineLimit = nextLim } }

-- | 'SaveFromDiffBeforeSave' アクションを処理する: 保存前差分確認モーダルを閉じてそのまま現在のドラフトを保存する
handleSaveFromDiffBeforeSave :: ClientEnv -> Effect () () ClientState ClientAction
handleSaveFromDiffBeforeSave env = do
    st <- get
    case (currentUserProfile st, st.selectedDocument) of
        (Just _, Just doc)
            | st.diffBeforeSave.diffModalOpen
                && not (isTrashed doc)
                && isNothing st.savingDocument
                && isNothing st.mutatingDocumentId
                && isNothing st.restoringRevisionDoc
                && isNothing st.conflictMerge
                && st.syncingDocId /= Just doc.id ->
                case validateEditorDraft st.draft of
                    Left vErr ->
                        modify $ \ s -> s
                            { diffBeforeSave = s.diffBeforeSave { saveDiffValidation = Just vErr }
                            , lastError      = Just (formatValidationError env.messages vErr)
                            }
                    Right _ -> do
                        modify (\ s -> s { diffBeforeSave = closeDiffBeforeSaveState s.diffBeforeSave })
                        triggerSaveCurrentDocument env
        _ -> pure ()

-- | 'CompareRevisions' アクションを処理する: 現在選択中の比較元・比較先リビジョンで比較 API を実行する
handleCompareRevisions :: ClientEnv -> Effect () () ClientState ClientAction
handleCompareRevisions env = do
    st <- get
    case (st.selectedDocument, st.revisionHistory.compareFromRev, st.revisionHistory.compareToRev) of
        (Just doc, Just fromRev, Just toRev) | st.revisionHistory.isHistoryOpen ->
            loadRevisionCompare env doc.id fromRev toRev
        _ -> pure ()

-- | 'RevisionsCompared' アクションを処理する: @GET /api/documents/{id}/revisions/compare@ の結果受信 (認証世代, 比較世代, 文書 ID, 結果)
handleRevisionsCompared ::
       ClientEnv
    -> Int
    -> Int
    -> DocumentId
    -> Either ApiClientError RevisionCompareResponse
    -> Effect () () ClientState ClientAction
handleRevisionsCompared env seqNo reqSeq docId eCmp =
    guardAuthResponse env seqNo eCmp $
        modify (applyRevisionCompareLoaded env.messages reqSeq docId eCmp)

-- | 'RequestRestoreRevision' アクションを処理する: 選択リビジョンへの復元確認ダイアログを表示する
handleRequestRestoreRevision :: RevisionNumber -> Effect () () ClientState ClientAction
handleRequestRestoreRevision revNo = do
    st <- get
    case (currentAuthSession st, st.selectedDocument) of
        (Just _, Just doc)
            | not (isTrashed doc)
                && isNothing st.restoringRevisionDoc
                && isNothing st.mutatingDocumentId
                && isNothing st.savingDocument
                && st.syncingDocId /= Just doc.id
                && revNo /= doc.revision ->
                modify $ \ s -> s
                    { revisionHistory = s.revisionHistory { confirmRestoreRev = Just revNo }
                    }
        _ -> pure ()

-- | 'CancelRestoreRevision' アクションを処理する: 過去リビジョン復元の確認ダイアログを閉じる
handleCancelRestoreRevision :: Effect () () ClientState ClientAction
handleCancelRestoreRevision =
    modify $ \ s -> s
        { revisionHistory = s.revisionHistory { confirmRestoreRev = Nothing }
        }

-- | 'ConfirmRestoreRevision' アクションを処理する: 過去リビジョンへの復元を確定実行する (@POST /api/documents/{id}/revisions/{revision}/restore@)
handleConfirmRestoreRevision :: ClientEnv -> RevisionNumber -> Effect () () ClientState ClientAction
handleConfirmRestoreRevision env revNo = do
    st <- get
    case (currentAuthSession st, st.selectedDocument) of
        (Just session, Just doc)
            | not (isTrashed doc)
                && isNothing st.restoringRevisionDoc
                && isNothing st.mutatingDocumentId
                && isNothing st.savingDocument
                && st.syncingDocId /= Just doc.id -> do
                let req :: RestoreRevisionRequest
                    req = RestoreRevisionRequest
                        { baseRevision = Just doc.revision
                        }
                modify $ \ s -> s
                    { restoringRevisionDoc = Just doc.id
                    , revisionHistory      = s.revisionHistory { confirmRestoreRev = Nothing }
                    , lastError            = Nothing
                    , statusNotice         = Nothing
                    }
                withAuthedApi env (\ api -> RevisionRestored st.authSessionSeq doc.id <$> restoreDocumentRevision api session.csrfToken doc.id revNo req)
        _ ->
            modify $ \ s -> s
                { revisionHistory = s.revisionHistory { confirmRestoreRev = Nothing }
                }

-- | 'RevisionRestored' アクションを処理する: 過去リビジョン復元の結果受信 (認証世代, 文書 ID, 結果)
handleRevisionRestored ::
       ClientEnv
    -> Int
    -> DocumentId
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleRevisionRestored env seqNo docId eDoc =
    guardAuthResponse env seqNo eDoc $ do
        stBefore <- get
        when (stBefore.restoringRevisionDoc == Just docId) $ do
            modify (applyRevisionRestored env.messages docId eDoc)
            case eDoc of
                Right doc -> do
                    cacheDocumentLocally env doc
                    stAfter <- get
                    for_ (currentUserId stAfter) $ \ uid -> do
                        io_ $ do
                            env.draftStorage.deleteStoredDraft uid doc.id
                            env.offlineStore.deletePendingSave uid doc.id
                            env.offlineStore.deleteSyncConflict uid doc.id
                        io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid Nothing doc.id doc.revision))
                    when (fmap (.id) stAfter.selectedDocument == Just doc.id) $ do
                        syncEditorFromCurrentState env True
                        when (stAfter.revisionHistory.isHistoryOpen && stAfter.revisionHistory.documentId == Just doc.id) $
                            loadRevisionListForDocument env doc.id False
                        when stAfter.metadataPanelOpen $
                            requestDocumentBacklinks env doc
                Left _ -> pure ()

-- | 'ExpandRevisionBody' アクションを処理する: 大容量リビジョン本文の表示文字数上限を拡張する ('True' で全表示)
handleExpandRevisionBody :: Bool -> Effect () () ClientState ClientAction
handleExpandRevisionBody showAll =
    modify $ \ s ->
        let cur :: Int
            cur = s.revisionHistory.bodyDisplayLimit
            nextLim :: Int
            nextLim
                | showAll = maxBound
                | cur > maxBound - defaultRevBodyDisplayLimit = maxBound
                | otherwise = cur + defaultRevBodyDisplayLimit
        in  s { revisionHistory = s.revisionHistory { bodyDisplayLimit = nextLim } }

-- | 'ExpandRevisionDiff' アクションを処理する: 大容量リビジョン差分の表示行数上限を拡張する ('True' で全表示)
handleExpandRevisionDiff :: Bool -> Effect () () ClientState ClientAction
handleExpandRevisionDiff showAll =
    modify $ \ s ->
        let cur :: Int
            cur = s.revisionHistory.diffLineLimit
            nextLim :: Int
            nextLim
                | showAll = maxBound
                | cur > maxBound - defaultDiffLineLimit = maxBound
                | otherwise = cur + defaultDiffLineLimit
        in  s { revisionHistory = s.revisionHistory { diffLineLimit = nextLim } }

loadRevisionDetailForDocument :: ClientEnv -> DocumentId -> RevisionNumber -> Effect () () ClientState ClientAction
loadRevisionDetailForDocument env docId revNo = do
    st <- get
    case currentAuthSession st of
        Nothing -> pure ()
        Just _ -> do
            let authSeq :: Int
                authSeq = st.authSessionSeq

                nextDetailSeq :: Int
                nextDetailSeq = st.revisionHistory.detailRequestSeq + 1
            modify $ \ s -> s
                { revisionHistory = s.revisionHistory
                    { documentId       = Just docId
                    , selectedRevision = Just revNo
                    , detailRequestSeq = nextDetailSeq
                    , isLoadingDetail  = True
                    }
                }
            withAuthedApi env (\ api -> RevisionDetailLoaded authSeq nextDetailSeq docId revNo <$> getDocumentRevision api docId revNo)

loadRevisionCompare :: ClientEnv -> DocumentId -> RevisionNumber -> RevisionNumber -> Effect () () ClientState ClientAction
loadRevisionCompare env docId fromRev toRev = do
    st <- get
    case currentAuthSession st of
        Nothing -> pure ()
        Just _ -> do
            let authSeq :: Int
                authSeq = st.authSessionSeq

                nextCmpSeq :: Int
                nextCmpSeq = st.revisionHistory.compareRequestSeq + 1

                ctxLines :: Int
                ctxLines = st.revisionHistory.compareContextLines

                mContextParam :: Maybe Int
                mContextParam
                    | ctxLines == defaultContextLines = Nothing
                    | otherwise                       = Just ctxLines
            modify $ \ s -> s
                { revisionHistory = s.revisionHistory
                    { documentId        = Just docId
                    , compareFromRev    = Just fromRev
                    , compareToRev      = Just toRev
                    , compareRequestSeq = nextCmpSeq
                    , isLoadingCompare  = True
                    }
                , lastError = Nothing
                }
            withAuthedApi env (\ api -> RevisionsCompared authSeq nextCmpSeq docId <$> compareDocumentRevisionsWithContext api docId fromRev toRev mContextParam)

defaultComparePair ::
       Maybe RevisionNumber
    -> [RevisionSummary]
    -> (Maybe RevisionNumber, Maybe RevisionNumber)
defaultComparePair mSelected revs = case revs of
    []      -> (Nothing, Nothing)
    [only]  -> (Just only.revision, Just only.revision)
    newest : second : _ ->
        let fromCandidate :: RevisionNumber
            fromCandidate = case mSelected of
                Just sel | sel /= newest.revision -> sel
                _                                 -> second.revision
        in  (Just fromCandidate, Just newest.revision)
