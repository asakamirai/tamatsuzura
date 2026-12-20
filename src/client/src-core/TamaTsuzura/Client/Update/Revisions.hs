{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.Update.Revisions
    ( handleRevisionDiffAction
    , handleToggleRevisionHistory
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
    , handleSetDiffBeforeSaveNote
    , handleSetDiffBeforeSaveLabel
    , handleExpandDiffBeforeSave
    , handleSaveFromDiffBeforeSave
    , handleToggleRevisionNamedOnly
    , handleSetRevisionSearchInput
    , handleSubmitRevisionSearch
    , handleClearRevisionSearch
    , handleSetRevisionDetailContextLines
    , handleSetRevisionDraftDiffContext
    , handleRefreshRevisionDraftDiff
    , handleStartEditRevisionMeta
    , handleCancelEditRevisionMeta
    , handleSetEditRevisionNoteInput
    , handleSetEditRevisionLabelInput
    , handleSaveRevisionMeta
    , handleRevisionMetaSaved
    , handleForkFromRevision
    , handleRevisionForked
    , handleCopyRevisionBody
    , handleRevisionBodyCopied
    , handleExportRevisionBody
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
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Miso                            (Effect, io, io_, modify)
import           TamaTsuzura.Client.Api
    ( ApiClientError(..)
    , compareDocumentRevisionsWithContext
    , getDocumentRevisionWithContext
    , restoreDocumentRevision
    , updateRevisionMetadata
    )
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorage(..)
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    )
import           TamaTsuzura.Client.FileTransfer
    ( ExportSpec(..)
    , FileTransferClient(..)
    , buildExportSpec
    )
import           TamaTsuzura.Client.I18n
    ( DiffUiMessages(..)
    , UiMessages(..)
    , formatApiClientError
    , formatValidationError
    )
import           TamaTsuzura.Client.OfflineSync
    ( NetworkStatus(..)
    , OfflineStore(..)
    , TabSyncEvent(..)
    , isLocalDocumentId
    )
import           TamaTsuzura.Client.Routing
    ( AppRoute(..)
    , HistoryMode(..)
    )
import           TamaTsuzura.Common.Api
    ( DocumentStatusFilter(..)
    , mkSearchQuery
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
    , UpdateRevisionMetadataRequest(..)
    )
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.Common.Validation
    ( ValidationError
    , maxDiffContextLines
    , minDiffContextLines
    )
import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , RevisionDiffAction(..)
    , ExportModalAction(..)
    )
import           TamaTsuzura.Client.Ids
    ( ReqSeq
    , RevisionCompareTag
    , RevisionDetailTag
    , RevisionListTag
    , SessionSeq
    , nextReqSeq
    )
import           TamaTsuzura.Client.Logic
    ( applyDocumentCreated
    , applyRevisionListLoaded
    , applyRevisionDetailLoaded
    , applyRevisionMetaSaved
    , applyRevisionCompareLoaded
    , applyRevisionRestored
    )
import           TamaTsuzura.Client.State
    ( ClientEnv(..)
    , currentAuthSession
    , currentUserProfile
    , currentUserId
    , InspectorTab(..)
    , BulkOrganizeState(..)
    , PendingNavigation(..)
    , FilterState(..)
    , defaultFilterState
    , EditorDraft
    , RevisionDetailTab(..)
    , RevisionHistoryState(..)
    , resetRevisionHistory
    , DiffBeforeSaveContext(..)
    , DiffBeforeSaveState(..)
    , closeDiffBeforeSaveState
    , defaultRevBodyDisplayLimit
    , defaultDiffLineLimit
    , ClientState(..)
    , BulkTrashState(..)
    , WritingStatsState(..)
    , RoutingState(..)
    , QuickPaletteState(..)
    )
import           TamaTsuzura.Client.State.Helpers
    ( buildDiffBeforeSaveState
    , computeRevisionDraftDiff
    , isCurrentDocumentDirty
    , isSwrPending
    , isSettingsModalBusy
    , validateEditorDraft
    , validateRevisionMetaInputs
    , hasBlockingModalOpen
    , setAutoDismissNotice
    )
import           TamaTsuzura.Client.Update.Core
    ( withAuthedApi
    , guardAuthResponse
    , executeForkFromRevision
    , triggerSaveCurrentDocumentWithRevisionMeta
    , cacheDocumentLocally
    , reloadDocumentsForCurrentFilter
    , reloadTagsAndFolders
    , syncBrowserUrl
    , syncEditorFromCurrentState
    , loadRevisionListForDocument
    , requestDocumentBacklinks
    , closeSettingsModalIfIdle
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
                    else when (isJust (currentAuthSession st) && st.networkStatus == NetworkOnline && not (isSwrPending st) && not (isSettingsModalBusy st)) $ do
                        closeSettingsModalIfIdle
                        modify $ \ s -> s
                            { inspectorTab    = Nothing
                            , revisionHistory = (resetRevisionHistory s.revisionHistory)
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
        Just doc
            | st.revisionHistory.isHistoryOpen
                && st.networkStatus == NetworkOnline
                && isJust (currentAuthSession st) -> do
                modify $ \ s -> s
                    { revisionHistory = s.revisionHistory
                        { editingMetaRev = Nothing
                        , editNoteInput  = ""
                        , editLabelInput = ""
                        , editMetaError  = Nothing
                        }
                    }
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
    -> SessionSeq
    -> ReqSeq RevisionListTag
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
                    , editingMetaRev    = Nothing
                    , editMetaError     = Nothing
                    }
                }
            loadRevisionDetailForDocument env doc.id revNo
        _ -> pure ()

-- | 'RevisionDetailLoaded' アクションを処理する: @GET /api/documents/{id}/revisions/{revision}@ の結果受信 (認証世代, 詳細世代, 文書 ID, リビジョン番号, 結果)
handleRevisionDetailLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq RevisionDetailTag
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
        RevTabDraftDiff ->
            modify $ \ s ->
                let rh :: RevisionHistoryState
                    rh = s.revisionHistory
                in  case rh.revisionDetail of
                        Just detail ->
                            let (parsed, addCnt, remCnt) = computeRevisionDraftDiff rh.draftDiffContext detail.body s.draft
                            in  s
                                    { revisionHistory = rh
                                        { activeTab        = RevTabDraftDiff
                                        , draftDiffParsed  = parsed
                                        , draftDiffAdded   = addCnt
                                        , draftDiffRemoved = remCnt
                                        , diffLineLimit    = defaultDiffLineLimit
                                        }
                                    }
                        Nothing ->
                            s
                                { revisionHistory = rh
                                    { activeTab     = RevTabDraftDiff
                                    , diffLineLimit = defaultDiffLineLimit
                                    }
                                }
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
                && not (isSwrPending st)
                && isNothing st.savingDocument
                && isNothing st.mutatingDocumentId
                && isNothing st.restoringRevisionDoc
                && st.syncingDocId /= Just doc.id
                && (not (hasBlockingModalOpen st) || st.diffBeforeSave.diffModalOpen) ->
                let nextDiffState :: DiffBeforeSaveState
                    nextDiffState = buildDiffBeforeSaveState st.diffBeforeSave.saveDiffContext doc st.draft
                in  modify $ \ s -> s
                        { diffBeforeSave      = nextDiffState
                        , quickPalette = s.quickPalette
                            { commandPaletteOpen  = False
                            , commandPaletteQuery = ""
                            }
                        , settingsModalTab    = Nothing
                        , exportModalOpen     = False
                        , headerMenuOpen      = False
                        , listBottomMenuOpen  = False
                        , toolbarMenuOpen     = False
                        , writingStats = s.writingStats { statsPopoverOpen    = False }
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
            modify $ \ s ->
                let rebuilt :: DiffBeforeSaveState
                    rebuilt = buildDiffBeforeSaveState normalizedCtx doc s.draft

                    noteIn :: Text
                    noteIn = s.diffBeforeSave.saveDiffNoteInput

                    labelIn :: Text
                    labelIn = s.diffBeforeSave.saveDiffLabelInput
                in  s
                        { diffBeforeSave = rebuilt
                            { saveDiffNoteInput  = noteIn
                            , saveDiffLabelInput = labelIn
                            , saveDiffValidation = combineDiffBeforeSaveValidation rebuilt s.draft noteIn labelIn
                            }
                        }
        _ ->
            modify $ \ s -> s
                { diffBeforeSave = s.diffBeforeSave { saveDiffContext = normalizedCtx }
                }

-- | 'SetDiffBeforeSaveNote' アクションを処理する: 保存前差分モーダルのリビジョンメモ入力欄を更新する (M68 Phase 1)。
handleSetDiffBeforeSaveNote :: Text -> Effect () () ClientState ClientAction
handleSetDiffBeforeSaveNote rawNote =
    modify $ \ s ->
        let ds :: DiffBeforeSaveState
            ds = s.diffBeforeSave
        in  s
                { diffBeforeSave = ds
                    { saveDiffNoteInput  = rawNote
                    , saveDiffValidation = combineDiffBeforeSaveValidation ds s.draft rawNote ds.saveDiffLabelInput
                    }
                }

-- | 'SetDiffBeforeSaveLabel' アクションを処理する: 保存前差分モーダルのスナップショットラベル入力欄を更新する (M68 Phase 1)。
handleSetDiffBeforeSaveLabel :: Text -> Effect () () ClientState ClientAction
handleSetDiffBeforeSaveLabel rawLabel =
    modify $ \ s ->
        let ds :: DiffBeforeSaveState
            ds = s.diffBeforeSave
        in  s
                { diffBeforeSave = ds
                    { saveDiffLabelInput = rawLabel
                    , saveDiffValidation = combineDiffBeforeSaveValidation ds s.draft ds.saveDiffNoteInput rawLabel
                    }
                }

combineDiffBeforeSaveValidation ::
       DiffBeforeSaveState
    -> EditorDraft
    -> Text
    -> Text
    -> Maybe ValidationError
combineDiffBeforeSaveValidation ds currentDraft rawNote rawLabel =
    case validateEditorDraft currentDraft of
        Left vErr -> Just vErr
        Right _
            | ds.saveDiffContentChanged ->
                either Just (const Nothing) (validateRevisionMetaInputs rawNote rawLabel)
            | otherwise -> Nothing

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
                && not (isSwrPending st)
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
                    Right _ ->
                        let eMeta =
                                if st.diffBeforeSave.saveDiffContentChanged
                                    then validateRevisionMetaInputs st.diffBeforeSave.saveDiffNoteInput st.diffBeforeSave.saveDiffLabelInput
                                    else Right (Nothing, Nothing)
                        in  case eMeta of
                                Left vErr ->
                                    modify $ \ s -> s
                                        { diffBeforeSave = s.diffBeforeSave { saveDiffValidation = Just vErr }
                                        , lastError      = Just (formatValidationError env.messages vErr)
                                        }
                                Right (mNote, mLabel) -> do
                                    modify (\ s -> s { diffBeforeSave = closeDiffBeforeSaveState s.diffBeforeSave })
                                    triggerSaveCurrentDocumentWithRevisionMeta env mNote mLabel
        _ -> pure ()

-- | 'ToggleRevisionNamedOnly' アクションを処理する: 履歴パネルの名前付きスナップショットのみフィルタ切替 (M68 Phase 1)。
handleToggleRevisionNamedOnly :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleRevisionNamedOnly env = do
    st <- get
    case st.selectedDocument of
        Just doc
            | st.revisionHistory.isHistoryOpen
                && st.networkStatus == NetworkOnline
                && isJust (currentAuthSession st) -> do
                modify $ \ s -> s
                    { revisionHistory = s.revisionHistory
                        { namedOnly      = not s.revisionHistory.namedOnly
                        , editingMetaRev = Nothing
                        , editMetaError  = Nothing
                        }
                    , lastError = Nothing
                    }
                loadRevisionListForDocument env doc.id False
        _ -> pure ()

-- | 'SetRevisionSearchInput' アクションを処理する: 履歴キーワード検索欄の入力文字列更新 (M68 Phase 1)。
handleSetRevisionSearchInput :: Text -> Effect () () ClientState ClientAction
handleSetRevisionSearchInput rawInput =
    modify $ \ s -> s
        { revisionHistory = s.revisionHistory { revSearchInput = rawInput }
        }

-- | 'SubmitRevisionSearch' アクションを処理する: 履歴キーワード検索を実行して一覧を再取得する (M68 Phase 1)。
handleSubmitRevisionSearch :: ClientEnv -> Effect () () ClientState ClientAction
handleSubmitRevisionSearch env = do
    st <- get
    case st.selectedDocument of
        Just doc
            | st.revisionHistory.isHistoryOpen
                && st.networkStatus == NetworkOnline
                && isJust (currentAuthSession st) ->
                let raw :: Text
                    raw = st.revisionHistory.revSearchInput
                in  case mkSearchQuery raw of
                        Left vErr ->
                            modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                        Right mQ -> do
                            let nextApplied :: Text
                                nextApplied = maybe "" toText mQ
                            modify $ \ s -> s
                                { revisionHistory = s.revisionHistory
                                    { appliedSearchQuery = nextApplied
                                    , editingMetaRev     = Nothing
                                    , editMetaError      = Nothing
                                    }
                                , lastError = Nothing
                                }
                            loadRevisionListForDocument env doc.id False
        _ -> pure ()

-- | 'ClearRevisionSearch' アクションを処理する: 履歴キーワード検索と名前付きフィルタを解除する (M68 Phase 1)。
handleClearRevisionSearch :: ClientEnv -> Effect () () ClientState ClientAction
handleClearRevisionSearch env = do
    st <- get
    case st.selectedDocument of
        Just doc
            | st.revisionHistory.isHistoryOpen
                && st.networkStatus == NetworkOnline
                && isJust (currentAuthSession st) -> do
                modify $ \ s -> s
                    { revisionHistory = s.revisionHistory
                        { namedOnly          = False
                        , revSearchInput     = ""
                        , appliedSearchQuery = ""
                        , editingMetaRev     = Nothing
                        , editMetaError      = Nothing
                        }
                    , lastError = Nothing
                    }
                loadRevisionListForDocument env doc.id False
        _ -> pure ()

-- | 'SetRevisionDetailContextLines' アクションを処理する: 単一リビジョン詳細 API (@context@) のコンテキスト行数を変更する (M68 Phase 1)。
handleSetRevisionDetailContextLines :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleSetRevisionDetailContextLines env rawCtx = do
    stBefore <- get
    let clampedCtx :: Int
        clampedCtx = max minDiffContextLines (min maxDiffContextLines rawCtx)
    when (clampedCtx /= stBefore.revisionHistory.detailContextLines) $ do
        modify $ \ s -> s
            { revisionHistory = s.revisionHistory
                { detailContextLines = clampedCtx
                , diffLineLimit      = defaultDiffLineLimit
                }
            }
        st <- get
        case (st.selectedDocument, st.revisionHistory.selectedRevision) of
            (Just doc, Just revNo)
                | st.revisionHistory.isHistoryOpen
                    && st.networkStatus == NetworkOnline
                    && isJust (currentAuthSession st) ->
                    loadRevisionDetailForDocument env doc.id revNo
            _ -> pure ()

-- | 'SetRevisionDraftDiffContext' アクションを処理する: 編集中ドラフト比較タブのコンテキスト行数を変更する (M68 Phase 1)。
handleSetRevisionDraftDiffContext :: DiffBeforeSaveContext -> Effect () () ClientState ClientAction
handleSetRevisionDraftDiffContext rawCtx = do
    let normalizedCtx :: DiffBeforeSaveContext
        normalizedCtx = case rawCtx of
            SaveDiffContextLines n -> SaveDiffContextLines (max minDiffContextLines n)
            SaveDiffContextFull    -> SaveDiffContextFull
    modify $ \ s ->
        let rh :: RevisionHistoryState
            rh = s.revisionHistory
        in  case rh.revisionDetail of
                Just detail ->
                    let (parsed, addCnt, remCnt) = computeRevisionDraftDiff normalizedCtx detail.body s.draft
                    in  s
                            { revisionHistory = rh
                                { draftDiffContext = normalizedCtx
                                , draftDiffParsed  = parsed
                                , draftDiffAdded   = addCnt
                                , draftDiffRemoved = remCnt
                                , diffLineLimit    = defaultDiffLineLimit
                                }
                            }
                Nothing ->
                    s
                        { revisionHistory = rh
                            { draftDiffContext = normalizedCtx
                            , diffLineLimit    = defaultDiffLineLimit
                            }
                        }

-- | 'RefreshRevisionDraftDiff' アクションを処理する: 編集中ドラフト比較タブを最新の編集内容から再計算する (M68 Phase 1)。
handleRefreshRevisionDraftDiff :: Effect () () ClientState ClientAction
handleRefreshRevisionDraftDiff =
    modify $ \ s ->
        let rh :: RevisionHistoryState
            rh = s.revisionHistory
        in  case rh.revisionDetail of
                Just detail ->
                    let (parsed, addCnt, remCnt) = computeRevisionDraftDiff rh.draftDiffContext detail.body s.draft
                    in  s
                            { revisionHistory = rh
                                { draftDiffParsed  = parsed
                                , draftDiffAdded   = addCnt
                                , draftDiffRemoved = remCnt
                                , diffLineLimit    = defaultDiffLineLimit
                                }
                            }
                Nothing -> s

-- | 'StartEditRevisionMeta' アクションを処理する: 選択リビジョンのメモ・スナップショットラベル編集フォームを開く (M68 Phase 1)。
handleStartEditRevisionMeta :: RevisionNumber -> Effect () () ClientState ClientAction
handleStartEditRevisionMeta revNo =
    modify $ \ s ->
        let rh :: RevisionHistoryState
            rh = s.revisionHistory

            (initNote, initLabel) = case rh.revisionDetail of
                Just detail | detail.revision == revNo ->
                    (maybe "" toText detail.note, maybe "" toText detail.snapshotLabel)
                _ ->
                    case filter (\ item -> item.revision == revNo) rh.revisions of
                        item : _ -> (maybe "" toText item.note, maybe "" toText item.snapshotLabel)
                        []       -> ("", "")
        in  s
                { revisionHistory = rh
                    { editingMetaRev = Just revNo
                    , editNoteInput  = initNote
                    , editLabelInput = initLabel
                    , editMetaError  = Nothing
                    }
                }

-- | 'CancelEditRevisionMeta' アクションを処理する: リビジョンメモ・ラベル編集フォームを閉じる (M68 Phase 1)。
handleCancelEditRevisionMeta :: Effect () () ClientState ClientAction
handleCancelEditRevisionMeta =
    modify $ \ s -> s
        { revisionHistory = s.revisionHistory
            { editingMetaRev = Nothing
            , editMetaError  = Nothing
            }
        }

-- | 'SetEditRevisionNoteInput' アクションを処理する (M68 Phase 1)。
handleSetEditRevisionNoteInput :: Text -> Effect () () ClientState ClientAction
handleSetEditRevisionNoteInput rawNote =
    modify $ \ s -> s
        { revisionHistory = s.revisionHistory
            { editNoteInput = rawNote
            , editMetaError = Nothing
            }
        }

-- | 'SetEditRevisionLabelInput' アクションを処理する (M68 Phase 1)。
handleSetEditRevisionLabelInput :: Text -> Effect () () ClientState ClientAction
handleSetEditRevisionLabelInput rawLabel =
    modify $ \ s -> s
        { revisionHistory = s.revisionHistory
            { editLabelInput = rawLabel
            , editMetaError  = Nothing
            }
        }

-- | 'SaveRevisionMeta' アクションを処理する: 編集中のリビジョンメモ・スナップショットラベルを保存する (M68 Phase 1)。
handleSaveRevisionMeta :: ClientEnv -> Effect () () ClientState ClientAction
handleSaveRevisionMeta env = do
    st <- get
    case (currentAuthSession st, st.selectedDocument, st.revisionHistory.editingMetaRev) of
        (Just session, Just doc, Just targetRev)
            | st.revisionHistory.isHistoryOpen
                && not (isTrashed doc)
                && not st.revisionHistory.isSavingMeta
                && not (isSwrPending st)
                && st.networkStatus == NetworkOnline ->
                case validateRevisionMetaInputs st.revisionHistory.editNoteInput st.revisionHistory.editLabelInput of
                    Left vErr ->
                        modify $ \ s -> s
                            { revisionHistory = s.revisionHistory
                                { editMetaError = Just (formatValidationError env.messages vErr)
                                }
                            }
                    Right (mNote, mLabel) -> do
                        let req :: UpdateRevisionMetadataRequest
                            req = UpdateRevisionMetadataRequest
                                { note          = mNote
                                , snapshotLabel = mLabel
                                }
                        modify $ \ s -> s
                            { revisionHistory = s.revisionHistory
                                { isSavingMeta  = True
                                , editMetaError = Nothing
                                }
                            , lastError = Nothing
                            }
                        withAuthedApi env
                            (\ api -> RevisionDiffAct . RevisionMetaSaved st.authSessionSeq doc.id targetRev <$> updateRevisionMetadata api session.csrfToken doc.id targetRev req)
        _ -> pure ()

-- | 'RevisionMetaSaved' アクションを処理する (M68 Phase 1)。
handleRevisionMetaSaved ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> RevisionNumber
    -> Either ApiClientError RevisionSummary
    -> Effect () () ClientState ClientAction
handleRevisionMetaSaved env seqNo docId revNo eSummary =
    guardAuthResponse env seqNo eSummary $
        modify (applyRevisionMetaSaved env.messages docId revNo eSummary)

-- | 'ForkFromRevision' アクションを処理する: 選択中の過去リビジョンから別文書を新規作成（フォーク）する (M68 Phase 1)。
-- 未保存変更がある場合は確認モーダル ('NavForkFromRevision') を経由してデータ消失を防ぐ。
handleForkFromRevision :: ClientEnv -> RevisionNumber -> Effect () () ClientState ClientAction
handleForkFromRevision env revNo = do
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
                || isSwrPending st
    case (currentAuthSession st, st.selectedDocument, st.revisionHistory.revisionDetail) of
        (Just _, Just doc, Just detail)
            | st.revisionHistory.isHistoryOpen
                && detail.revision == revNo
                && not isBusy
                && st.networkStatus == NetworkOnline ->
                if isCurrentDocumentDirty st
                    then modify (\ s -> s { pendingNavigation = Just (NavForkFromRevision doc.id detail) })
                    else executeForkFromRevision env doc.id detail
        _ -> pure ()

-- | 'RevisionForked' アクションを処理する: 過去版フォーク (@POST /api/documents@) の結果受信 (M68 Phase 1)。
handleRevisionForked ::
       ClientEnv
    -> SessionSeq
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleRevisionForked env seqNo eDoc =
    guardAuthResponse env seqNo eDoc $ do
        stBefore <- get
        case eDoc of
            Right newDoc -> do
                let shouldReloadList :: Bool
                    shouldReloadList = stBefore.filterState.status == StatusTrashed
                modify $ \ s ->
                    let base :: ClientState
                        base = (applyDocumentCreated env.messages (Right newDoc) s)
                            { revisionHistory              = resetRevisionHistory s.revisionHistory
                            , pendingListReloadAfterCreate = False
                            , routing = (applyDocumentCreated env.messages (Right newDoc) s).routing { pendingDeepLinkDocId         = Nothing }
                            }
                        nextState :: ClientState
                        nextState = if shouldReloadList then base { filterState = defaultFilterState } else base
                    in  setAutoDismissNotice env.messages.diffUi.noticeRevisionForked nextState
                syncEditorFromCurrentState env False
                cacheDocumentLocally env newDoc
                syncBrowserUrl env HistoryPush (RouteDocument newDoc.id)
                when shouldReloadList (reloadDocumentsForCurrentFilter env)
                reloadTagsAndFolders env
                for_ (currentUserId stBefore) $ \ uid ->
                    io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid Nothing newDoc.id newDoc.revision))
                io_ (env.sendEditorCmd CmdFocus)
            Left err ->
                modify $ \ s -> s
                    { revisionHistory = s.revisionHistory { isForkingRev = False }
                    , lastError       = Just (formatApiClientError env.messages err)
                    }

-- | 'CopyRevisionBody' アクションを処理する: 選択中の過去リビジョン本文をクリップボードへコピーする (M68 Phase 1)。
handleCopyRevisionBody :: ClientEnv -> Effect () () ClientState ClientAction
handleCopyRevisionBody env = do
    st <- get
    case st.revisionHistory.revisionDetail of
        Just detail | st.revisionHistory.isHistoryOpen ->
            io (RevisionDiffAct . RevisionBodyCopied st.authSessionSeq <$> env.fileTransfer.copyText (toText detail.body))
        _ -> pure ()

-- | 'RevisionBodyCopied' アクションを処理する (M68 Phase 1)。
handleRevisionBodyCopied :: ClientEnv -> SessionSeq -> Either Text () -> Effect () () ClientState ClientAction
handleRevisionBodyCopied env seqNo eCopied = do
    st <- get
    when (seqNo == st.authSessionSeq) $
        case eCopied of
            Right () ->
                modify (setAutoDismissNotice env.messages.diffUi.noticeRevisionBodyCopied)
            Left errMsg ->
                modify (\ s -> s { lastError = Just errMsg })

-- | 'ExportRevisionBody' アクションを処理する: 選択中の過去リビジョン本文をファイルとしてダウンロードする (M68 Phase 1)。
handleExportRevisionBody :: ClientEnv -> Effect () () ClientState ClientAction
handleExportRevisionBody env = do
    st <- get
    case st.revisionHistory.revisionDetail of
        Just detail | st.revisionHistory.isHistoryOpen ->
            let rawTitle :: Text
                rawTitle = Txt.strip (toText detail.title)

                baseTitle :: Text
                baseTitle = if Txt.null rawTitle then env.messages.untitledDocument else rawTitle

                revTitle :: Text
                revTitle = baseTitle <> "_r" <> toText detail.revision

                spec :: ExportSpec
                spec = buildExportSpec revTitle detail.body detail.format
            in  io (ExportModalAct . ExportFinished spec.fileName <$> env.fileTransfer.exportFile spec)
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
    -> SessionSeq
    -> ReqSeq RevisionCompareTag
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
                && not (isSwrPending st)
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
                && not (isSwrPending st)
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
                withAuthedApi env (\ api -> RevisionDiffAct . RevisionRestored st.authSessionSeq doc.id <$> restoreDocumentRevision api session.csrfToken doc.id revNo req)
        _ ->
            modify $ \ s -> s
                { revisionHistory = s.revisionHistory { confirmRestoreRev = Nothing }
                }

-- | 'RevisionRestored' アクションを処理する: 過去リビジョン復元の結果受信 (認証世代, 文書 ID, 結果)
handleRevisionRestored ::
       ClientEnv
    -> SessionSeq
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
                        when (stAfter.inspectorTab == Just InspectorOrganize) $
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
            let authSeq :: SessionSeq
                authSeq = st.authSessionSeq

                nextDetailSeq :: ReqSeq RevisionDetailTag
                nextDetailSeq = nextReqSeq st.revisionHistory.detailRequestSeq

                ctxLines :: Int
                ctxLines = st.revisionHistory.detailContextLines

                mContextParam :: Maybe Int
                mContextParam
                    | ctxLines == defaultContextLines = Nothing
                    | otherwise                       = Just ctxLines
            modify $ \ s -> s
                { revisionHistory = s.revisionHistory
                    { documentId       = Just docId
                    , selectedRevision = Just revNo
                    , detailRequestSeq = nextDetailSeq
                    , isLoadingDetail  = True
                    }
                }
            withAuthedApi env (\ api -> RevisionDiffAct . RevisionDetailLoaded authSeq nextDetailSeq docId revNo <$> getDocumentRevisionWithContext api docId revNo mContextParam)

loadRevisionCompare :: ClientEnv -> DocumentId -> RevisionNumber -> RevisionNumber -> Effect () () ClientState ClientAction
loadRevisionCompare env docId fromRev toRev = do
    st <- get
    case currentAuthSession st of
        Nothing -> pure ()
        Just _ -> do
            let authSeq :: SessionSeq
                authSeq = st.authSessionSeq

                nextCmpSeq :: ReqSeq RevisionCompareTag
                nextCmpSeq = nextReqSeq st.revisionHistory.compareRequestSeq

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
            withAuthedApi env (\ api -> RevisionDiffAct . RevisionsCompared authSeq nextCmpSeq docId <$> compareDocumentRevisionsWithContext api docId fromRev toRev mContextParam)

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

-- | リビジョン履歴・2 版比較・保存前差分確認・メタデータ編集・複製のサブアクションを処理する。
handleRevisionDiffAction :: ClientEnv -> RevisionDiffAction -> Effect () () ClientState ClientAction
handleRevisionDiffAction env action = case action of
    ToggleRevisionHistory ->
        handleToggleRevisionHistory env
    RefreshRevisionHistory ->
        handleRefreshRevisionHistory env
    LoadMoreRevisions ->
        handleLoadMoreRevisions env
    RevisionListLoaded a1 a2 a3 a4 a5 ->
        handleRevisionListLoaded env a1 a2 a3 a4 a5
    SelectRevision a1 ->
        handleSelectRevision env a1
    RevisionDetailLoaded a1 a2 a3 a4 a5 ->
        handleRevisionDetailLoaded env a1 a2 a3 a4 a5
    SetRevisionDetailTab a1 ->
        handleSetRevisionDetailTab env a1
    SetCompareFromRevision a1 ->
        handleSetCompareFromRevision a1
    SetCompareToRevision a1 ->
        handleSetCompareToRevision a1
    SetCompareContextLines a1 ->
        handleSetCompareContextLines env a1
    SetDiffDisplayMode a1 ->
        handleSetDiffDisplayMode a1
    OpenDiffBeforeSaveModal ->
        handleOpenDiffBeforeSaveModal
    CloseDiffBeforeSaveModal ->
        handleCloseDiffBeforeSaveModal
    SetDiffBeforeSaveContext a1 ->
        handleSetDiffBeforeSaveContext a1
    SetDiffBeforeSaveNote a1 ->
        handleSetDiffBeforeSaveNote a1
    SetDiffBeforeSaveLabel a1 ->
        handleSetDiffBeforeSaveLabel a1
    ExpandDiffBeforeSave a1 ->
        handleExpandDiffBeforeSave a1
    SaveFromDiffBeforeSave ->
        handleSaveFromDiffBeforeSave env
    ToggleRevisionNamedOnly ->
        handleToggleRevisionNamedOnly env
    SetRevisionSearchInput a1 ->
        handleSetRevisionSearchInput a1
    SubmitRevisionSearch ->
        handleSubmitRevisionSearch env
    ClearRevisionSearch ->
        handleClearRevisionSearch env
    SetRevisionDetailContextLines a1 ->
        handleSetRevisionDetailContextLines env a1
    SetRevisionDraftDiffContext a1 ->
        handleSetRevisionDraftDiffContext a1
    RefreshRevisionDraftDiff ->
        handleRefreshRevisionDraftDiff
    StartEditRevisionMeta a1 ->
        handleStartEditRevisionMeta a1
    CancelEditRevisionMeta ->
        handleCancelEditRevisionMeta
    SetEditRevisionNoteInput a1 ->
        handleSetEditRevisionNoteInput a1
    SetEditRevisionLabelInput a1 ->
        handleSetEditRevisionLabelInput a1
    SaveRevisionMeta ->
        handleSaveRevisionMeta env
    RevisionMetaSaved a1 a2 a3 a4 ->
        handleRevisionMetaSaved env a1 a2 a3 a4
    ForkFromRevision a1 ->
        handleForkFromRevision env a1
    RevisionForked a1 a2 ->
        handleRevisionForked env a1 a2
    CopyRevisionBody ->
        handleCopyRevisionBody env
    RevisionBodyCopied a1 a2 ->
        handleRevisionBodyCopied env a1 a2
    ExportRevisionBody ->
        handleExportRevisionBody env
    CompareRevisions ->
        handleCompareRevisions env
    RevisionsCompared a1 a2 a3 a4 ->
        handleRevisionsCompared env a1 a2 a3 a4
    RequestRestoreRevision a1 ->
        handleRequestRestoreRevision a1
    CancelRestoreRevision ->
        handleCancelRestoreRevision
    ConfirmRestoreRevision a1 ->
        handleConfirmRestoreRevision env a1
    RevisionRestored a1 a2 a3 ->
        handleRevisionRestored env a1 a2 a3
    ExpandRevisionBody a1 ->
        handleExpandRevisionBody a1
    ExpandRevisionDiff a1 ->
        handleExpandRevisionDiff a1
