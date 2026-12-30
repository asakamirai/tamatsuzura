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
    , handleOpenPruneRevisionsModal
    , handleClosePruneRevisionsModal
    , handleSelectPruneRevisionsMode
    , handleSetPruneCustomKeepInput
    , handleApplyPruneCustomKeep
    , handlePruneRevisionsPreviewLoaded
    , handleConfirmPruneRevisions
    , handlePruneRevisionsCompleted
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
    , pruneDocumentRevisions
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
    , formatPruneCompletedNotice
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
    , UserId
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
import           TamaTsuzura.Common.Quantity
    ( nonNegativeInt64Value
    , nonNegativeIntValue
    )
import           TamaTsuzura.Common.Revision
    ( PruneRevisionsRequest(..)
    , PruneRevisionsResponse(..)
    , PruneRevisionsTarget(..)
    , RestoreRevisionRequest(..)
    , RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionListResponse(..)
    , RevisionSummary(..)
    , UpdateRevisionMetadataRequest(..)
    , mkPruneKeepLatest
    )
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.Common.Validation
    ( ValidationError
    , maxDiffContextLines
    , maxPruneKeepLatest
    , minDiffContextLines
    , minPruneKeepLatest
    )
import           TamaTsuzura.Client.Action
    ( AccountSettingsAction(..)
    , ClientAction(..)
    , ExportModalAction(..)
    , RevisionDiffAction(..)
    )
import           TamaTsuzura.Client.Ids
    ( ReqSeq
    , RevisionCompareTag
    , RevisionDetailTag
    , RevisionListTag
    , RevisionPruneTag
    , SessionSeq
    , initialReqSeq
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
    , DeviceState(..)
    , WsEditorState(..)
    , WsListState(..)
    , WsToolsState(..)
    , WsTransferState(..)
    , WsUiState(..)
    , WsOrganizeState(..)
    , WsSyncState(..)
    , WorkspaceState(..)
    , SessionState(..)
    , authModeSession
    , authModeUserId
    , authModeIsSwrPending
    , workspaceMaybe
    , workspaceWithMode
    , withWorkspaceOr
    , modifyWorkspace
    , modifyWorkspaceWithDevice
    , currentUserId
    , InspectorTab(..)
    , BulkOrganizeState(..)
    , PendingNavigation(..)
    , ConfirmDialog(..)
    , clearConfirmIf
    , closeAllMenus
    , isConfirmRestoreRevision
    , FilterState(..)
    , defaultFilterState
    , ActiveEditor(..)
    , EditorDraft
    , activeDraftOrEmpty
    , selectedDocId
    , RevisionDetailTab(..)
    , RevisionHistoryState(..)
    , resetRevisionHistory
    , DiffBeforeSaveContext(..)
    , DiffBeforeSaveState(..)
    , ActiveModal(..)
    , AsyncData(..)
    , PruneRevisionsModalState(..)
    , PruneRevisionsMode(..)
    , PruneRevisionsSource(..)
    , SettingsTab(..)
    , asyncFreshMaybe
    , closeDiffBeforeSaveModal
    , conflictMergeMaybe
    , isDiffModalOpen
    , mapPruneRevisionsModal
    , pruneRevisionsModalMaybe
    , defaultRevBodyDisplayLimit
    , defaultDiffLineLimit
    , ClientState(..)
    , BulkTrashState(..)
    , RoutingState(..)
    , QuickPaletteState(..)
    )
import           TamaTsuzura.Client.State.Helpers
    ( buildDiffBeforeSaveState
    , computeRevisionDraftDiff
    , isCurrentDocumentDirty
    , isSettingsModalBusy
    , validateEditorDraft
    , validateRevisionMetaInputs
    , hasBlockingModalOpen
    , setAutoDismissNotice
    )
import           TamaTsuzura.Client.Update.Core
    ( withWorkspaceM
    , modifyDeviceM
    , modifyWorkspaceM
    , modifyWorkspaceWithDeviceM
    , withAuthedApi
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
import           Text.Read                       (readMaybe)

-- | 'ToggleRevisionHistory' アクションを処理する: リビジョン履歴パネルの開閉
handleToggleRevisionHistory :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleRevisionHistory env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws -> case ws.editor.activeEditor of
            Nothing -> pure ()
            Just ed
                | isLocalDocumentId ed.selectedDoc.id -> pure ()
                | otherwise ->
                    if ws.tools.revisionHistory.isOpen
                        then modifyWorkspaceM $ \ w -> w
                            { tools = w.tools { revisionHistory = resetRevisionHistory w.tools.revisionHistory }
                            }
                        else when (isJust (authModeSession mode) && st.device.networkStatus == NetworkOnline && not (authModeIsSwrPending mode) && not (isSettingsModalBusy st)) $ do
                            closeSettingsModalIfIdle
                            modifyWorkspaceWithDeviceM $ \ d w ->
                                ( d { lastError = Nothing }
                                , w
                                    { ui    = w.ui { inspectorTab = Nothing }
                                    , tools = w.tools
                                        { revisionHistory = (resetRevisionHistory w.tools.revisionHistory)
                                        { isOpen     = True
                                        , documentId = Just ed.selectedDoc.id
                                        }
                                        }
                                    }
                                )
                            loadRevisionListForDocument env ed.selectedDoc.id False
        _ -> pure ()

-- | 'RefreshRevisionHistory' アクションを処理する: 現在開いている文書のリビジョン履歴一覧を再取得する
handleRefreshRevisionHistory :: ClientEnv -> Effect () () ClientState ClientAction
handleRefreshRevisionHistory env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws -> case ws.editor.activeEditor of
            Just ed
                | ws.tools.revisionHistory.isOpen
                    && st.device.networkStatus == NetworkOnline
                    && isJust (authModeSession mode) -> do
                    modifyWorkspaceM $ \ w -> w
                        { tools = w.tools
                            { revisionHistory = w.tools.revisionHistory
                            { editingMetaRev = Nothing
                            , editNoteInput  = ""
                            , editLabelInput = ""
                            , editMetaError  = Nothing
                            }
                            }
                        }
                    loadRevisionListForDocument env ed.selectedDoc.id False
            _ -> pure ()
        _ -> pure ()

-- | 'LoadMoreRevisions' アクションを処理する: 現在開いている文書のリビジョン履歴の次ページを不透明カーソルで追加取得する
handleLoadMoreRevisions :: ClientEnv -> Effect () () ClientState ClientAction
handleLoadMoreRevisions env =
    withWorkspaceM $ \ ws -> case ws.editor.activeEditor of
        Just ed
            | ws.tools.revisionHistory.isOpen
                && not ws.tools.revisionHistory.isLoadingList
                && not ws.tools.revisionHistory.isLoadingMore
                && isJust ws.tools.revisionHistory.nextCursor ->
                loadRevisionListForDocument env ed.selectedDoc.id True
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
            prevDetail = workspaceMaybe stBefore >>= (.tools.revisionHistory.revisionDetail)
        modify (applyRevisionListLoaded env.messages reqSeq docId isAppend eList)
        stAfter <- get
        case (eList, workspaceMaybe stAfter) of
            (Right _, Just wsAfter)
                | wsAfter.tools.revisionHistory.isOpen
                    && wsAfter.tools.revisionHistory.documentId == Just docId ->
                    case wsAfter.tools.revisionHistory.selectedRevision of
                        Just revNo
                            | fmap (\ d -> (d.documentId, d.revision)) prevDetail /= Just (docId, revNo)
                                || isNothing wsAfter.tools.revisionHistory.revisionDetail ->
                                loadRevisionDetailForDocument env docId revNo
                        _ -> pure ()
            _ -> pure ()

-- | 'SelectRevision' アクションを処理する: 履歴一覧から特定リビジョンを選択し詳細を取得する
handleSelectRevision :: ClientEnv -> RevisionNumber -> Effect () () ClientState ClientAction
handleSelectRevision env revNo =
    withWorkspaceM $ \ ws -> case ws.editor.activeEditor of
        Just ed | ws.tools.revisionHistory.isOpen -> do
            modify $ \ s -> clearConfirmIf isConfirmRestoreRevision $ modifyWorkspace
                (\ w -> w
                    { tools = w.tools
                        { revisionHistory = w.tools.revisionHistory
                        { selectedRevision  = Just revNo
                        , editingMetaRev    = Nothing
                        , editMetaError     = Nothing
                        }
                        }
                    }
                )
                s
            loadRevisionDetailForDocument env ed.selectedDoc.id revNo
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
handleSetRevisionDetailTab env nextTab =
    withWorkspaceM $ \ ws -> case nextTab of
        RevTabCompare -> do
            let rh :: RevisionHistoryState
                rh = ws.tools.revisionHistory

                (defFrom, defTo) = defaultComparePair rh.selectedRevision rh.revisions

                nextFrom :: Maybe RevisionNumber
                nextFrom = rh.compareFromRev <|> defFrom

                nextTo :: Maybe RevisionNumber
                nextTo = rh.compareToRev <|> defTo
            modifyWorkspaceM $ \ w -> w
                { tools = w.tools
                    { revisionHistory = w.tools.revisionHistory
                    { activeTab      = RevTabCompare
                    , compareFromRev = nextFrom
                    , compareToRev   = nextTo
                    }
                    }
                }
            case (ws.editor.activeEditor, nextFrom, nextTo) of
                (Just ed, Just fromRev, Just toRev)
                    | isNothing rh.compareResult -> loadRevisionCompare env ed.selectedDoc.id fromRev toRev
                _ -> pure ()
        RevTabDraftDiff ->
            modify $ \ s -> modifyWorkspace
                (\ w ->
                    let rh :: RevisionHistoryState
                        rh = w.tools.revisionHistory
                    in  case rh.revisionDetail of
                            Just detail ->
                                let (parsed, addCnt, remCnt) = computeRevisionDraftDiff rh.draftDiffContext detail.body (activeDraftOrEmpty s)
                                in  w
                                    { tools = w.tools
                                        { revisionHistory = rh
                                            { activeTab        = RevTabDraftDiff
                                            , draftDiffParsed  = parsed
                                            , draftDiffAdded   = addCnt
                                            , draftDiffRemoved = remCnt
                                            , diffLineLimit    = defaultDiffLineLimit
                                            }
                                        }
                                    }
                            Nothing ->
                                w
                                    { tools = w.tools
                                        { revisionHistory = rh
                                        { activeTab     = RevTabDraftDiff
                                        , diffLineLimit = defaultDiffLineLimit
                                        }
                                        }
                                    }
                )
                s
        _ ->
            modifyWorkspaceM $ \ w -> w
                { tools = w.tools
                    { revisionHistory = w.tools.revisionHistory
                    { activeTab     = nextTab
                    , diffLineLimit = defaultDiffLineLimit
                    }
                    }
                }

-- | 'SetCompareFromRevision' アクションを処理する: 任意 2 版比較の比較元リビジョン番号を選択する
handleSetCompareFromRevision :: RevisionNumber -> Effect () () ClientState ClientAction
handleSetCompareFromRevision revNo =
    modifyWorkspaceM $ \ w -> w
        { tools = w.tools { revisionHistory = w.tools.revisionHistory { compareFromRev = Just revNo } }
        }

-- | 'SetCompareToRevision' アクションを処理する: 任意 2 版比較の比較先リビジョン番号を選択する
handleSetCompareToRevision :: RevisionNumber -> Effect () () ClientState ClientAction
handleSetCompareToRevision revNo =
    modifyWorkspaceM $ \ w -> w
        { tools = w.tools { revisionHistory = w.tools.revisionHistory { compareToRev = Just revNo } }
        }

-- | 'SetCompareContextLines' アクションを処理する: 任意 2 版比較 API (@context@) のコンテキスト行数を変更する
handleSetCompareContextLines :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleSetCompareContextLines env rawCtx =
    withWorkspaceM $ \ wsBefore -> do
        let clampedCtx :: Int
            clampedCtx = max minDiffContextLines (min maxDiffContextLines rawCtx)
        when (clampedCtx /= wsBefore.tools.revisionHistory.compareContextLines) $ do
            modifyWorkspaceM $ \ w -> w
                { tools = w.tools
                    { revisionHistory = w.tools.revisionHistory
                    { compareContextLines = clampedCtx
                    , diffLineLimit       = defaultDiffLineLimit
                    }
                    }
                }
            st <- get
            case st.session of
                SessionWorkspace mode ws ->
                    case (ws.editor.activeEditor, ws.tools.revisionHistory.compareFromRev, ws.tools.revisionHistory.compareToRev) of
                        (Just ed, Just fromRev, Just toRev)
                            | ws.tools.revisionHistory.isOpen
                                && (isJust ws.tools.revisionHistory.compareResult || ws.tools.revisionHistory.isLoadingCompare)
                                && st.device.networkStatus == NetworkOnline
                                && isJust (authModeSession mode) ->
                                loadRevisionCompare env ed.selectedDoc.id fromRev toRev
                        _ -> pure ()
                _ -> pure ()

-- | 'SetDiffDisplayMode' アクションを処理する: 差分表示レイアウトモード (Unified / Side-by-Side) を切り替える
handleSetDiffDisplayMode :: DiffDisplayMode -> Effect () () ClientState ClientAction
handleSetDiffDisplayMode mode =
    modifyWorkspaceM (\ w -> w { transfer = w.transfer { diffViewMode = mode } })

-- | 'OpenDiffBeforeSaveModal' アクションを処理する: 保存前差分確認モーダルを開き、直近保存版と未保存ドラフトの差分を表示する
handleOpenDiffBeforeSaveModal :: Effect () () ClientState ClientAction
handleOpenDiffBeforeSaveModal = do
    st <- get
    case st.session of
        SessionWorkspace mode ws -> case ws.editor.activeEditor of
            Just ed
                | not (isTrashed ed.selectedDoc)
                    && not (authModeIsSwrPending mode)
                    && isNothing ws.editor.activeSave
                    && isNothing ws.editor.mutatingDocumentId
                    && isNothing ws.editor.restoringRevisionDoc
                    && ws.sync.syncingDocId /= Just ed.selectedDoc.id
                    && (not (hasBlockingModalOpen st) || isDiffModalOpen st) ->
                    let nextDiffState :: DiffBeforeSaveState
                        nextDiffState = buildDiffBeforeSaveState ws.transfer.diffBeforeSave.saveDiffContext ed.selectedDoc ed.draft
                    in  modify $ \ s -> modifyWorkspace
                            (\ w -> w
                                { ui       = w.ui { activeModal = Just ModalDiffBeforeSave }
                                , tools    = w.tools
                                    { quickPalette = w.tools.quickPalette
                                    { commandPaletteQuery = ""
                                    }
                                    }
                                , transfer = w.transfer { diffBeforeSave = nextDiffState }
                                }
                            )
                            (closeAllMenus s)
            _ -> pure ()
        _ -> pure ()

-- | 'CloseDiffBeforeSaveModal' アクションを処理する: 保存前差分確認モーダルを閉じる
handleCloseDiffBeforeSaveModal :: Effect () () ClientState ClientAction
handleCloseDiffBeforeSaveModal =
    modify closeDiffBeforeSaveModal

-- | 'SetDiffBeforeSaveContext' アクションを処理する: 保存前差分確認モーダルのコンテキスト行数オプションを変更して差分を再計算する
handleSetDiffBeforeSaveContext :: DiffBeforeSaveContext -> Effect () () ClientState ClientAction
handleSetDiffBeforeSaveContext rawCtx = do
    let normalizedCtx :: DiffBeforeSaveContext
        normalizedCtx = case rawCtx of
            SaveDiffContextLines n -> SaveDiffContextLines (max minDiffContextLines n)
            SaveDiffContextFull    -> SaveDiffContextFull
    withWorkspaceM $ \ ws -> case ws.editor.activeEditor of
        Just ed | ws.ui.activeModal == Just ModalDiffBeforeSave && not (isTrashed ed.selectedDoc) ->
            modify $ \ s -> modifyWorkspace
                (\ w ->
                    let curDraft :: EditorDraft
                        curDraft = activeDraftOrEmpty s

                        rebuilt :: DiffBeforeSaveState
                        rebuilt = buildDiffBeforeSaveState normalizedCtx ed.selectedDoc curDraft

                        noteIn :: Text
                        noteIn = w.transfer.diffBeforeSave.saveDiffNoteInput

                        labelIn :: Text
                        labelIn = w.transfer.diffBeforeSave.saveDiffLabelInput
                    in  w
                        { transfer = w.transfer
                            { diffBeforeSave = rebuilt
                                { saveDiffNoteInput  = noteIn
                                , saveDiffLabelInput = labelIn
                                , saveDiffValidation = combineDiffBeforeSaveValidation rebuilt curDraft noteIn labelIn
                                }
                            }
                        }
                )
                s
        _ ->
            modifyWorkspaceM $ \ w -> w
                { transfer = w.transfer { diffBeforeSave = w.transfer.diffBeforeSave { saveDiffContext = normalizedCtx } }
                }

-- | 'SetDiffBeforeSaveNote' アクションを処理する: 保存前差分モーダルのリビジョンメモ入力欄を更新する (M68 Phase 1)。
handleSetDiffBeforeSaveNote :: Text -> Effect () () ClientState ClientAction
handleSetDiffBeforeSaveNote rawNote =
    modify $ \ s -> modifyWorkspace
        (\ w ->
            let ds :: DiffBeforeSaveState
                ds = w.transfer.diffBeforeSave
            in  w
                { transfer = w.transfer
                    { diffBeforeSave = ds
                        { saveDiffNoteInput  = rawNote
                        , saveDiffValidation = combineDiffBeforeSaveValidation ds (activeDraftOrEmpty s) rawNote ds.saveDiffLabelInput
                        }
                    }
                }
        )
        s

-- | 'SetDiffBeforeSaveLabel' アクションを処理する: 保存前差分モーダルのスナップショットラベル入力欄を更新する (M68 Phase 1)。
handleSetDiffBeforeSaveLabel :: Text -> Effect () () ClientState ClientAction
handleSetDiffBeforeSaveLabel rawLabel =
    modify $ \ s -> modifyWorkspace
        (\ w ->
            let ds :: DiffBeforeSaveState
                ds = w.transfer.diffBeforeSave
            in  w
                { transfer = w.transfer
                    { diffBeforeSave = ds
                        { saveDiffLabelInput = rawLabel
                        , saveDiffValidation = combineDiffBeforeSaveValidation ds (activeDraftOrEmpty s) ds.saveDiffNoteInput rawLabel
                        }
                    }
                }
        )
        s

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
    modifyWorkspaceM $ \ w ->
        let cur :: Int
            cur = w.transfer.diffBeforeSave.saveDiffLineLimit
            nextLim :: Int
            nextLim
                | showAll                                = maxBound
                | cur > maxBound - defaultDiffLineLimit  = maxBound
                | otherwise                              = cur + defaultDiffLineLimit
        in  w { transfer = w.transfer { diffBeforeSave = w.transfer.diffBeforeSave { saveDiffLineLimit = nextLim } } }

-- | 'SaveFromDiffBeforeSave' アクションを処理する: 保存前差分確認モーダルを閉じてそのまま現在のドラフトを保存する
handleSaveFromDiffBeforeSave :: ClientEnv -> Effect () () ClientState ClientAction
handleSaveFromDiffBeforeSave env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws -> case ws.editor.activeEditor of
            Just ed
                | isDiffModalOpen st
                    && not (isTrashed ed.selectedDoc)
                    && not (authModeIsSwrPending mode)
                    && isNothing ws.editor.activeSave
                    && isNothing ws.editor.mutatingDocumentId
                    && isNothing ws.editor.restoringRevisionDoc
                    && isNothing (conflictMergeMaybe st)
                    && ws.sync.syncingDocId /= Just ed.selectedDoc.id ->
                    case validateEditorDraft ed.draft of
                        Left vErr ->
                            modifyWorkspaceWithDeviceM $ \ d w ->
                                ( d { lastError = Just (formatValidationError env.messages vErr) }
                                , w { transfer = w.transfer { diffBeforeSave = w.transfer.diffBeforeSave { saveDiffValidation = Just vErr } } }
                                )
                        Right _ ->
                            let eMeta =
                                    if ws.transfer.diffBeforeSave.saveDiffContentChanged
                                        then validateRevisionMetaInputs ws.transfer.diffBeforeSave.saveDiffNoteInput ws.transfer.diffBeforeSave.saveDiffLabelInput
                                        else Right (Nothing, Nothing)
                            in  case eMeta of
                                    Left vErr ->
                                        modifyWorkspaceWithDeviceM $ \ d w ->
                                            ( d { lastError = Just (formatValidationError env.messages vErr) }
                                            , w { transfer = w.transfer { diffBeforeSave = w.transfer.diffBeforeSave { saveDiffValidation = Just vErr } } }
                                            )
                                    Right (mNote, mLabel) -> do
                                        modify closeDiffBeforeSaveModal
                                        triggerSaveCurrentDocumentWithRevisionMeta env mNote mLabel
            _ -> pure ()
        _ -> pure ()

-- | 'ToggleRevisionNamedOnly' アクションを処理する: 履歴パネルの名前付きスナップショットのみフィルタ切替 (M68 Phase 1)。
handleToggleRevisionNamedOnly :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleRevisionNamedOnly env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws -> case ws.editor.activeEditor of
            Just ed
                | ws.tools.revisionHistory.isOpen
                    && st.device.networkStatus == NetworkOnline
                    && isJust (authModeSession mode) -> do
                    modifyWorkspaceWithDeviceM $ \ d w ->
                        ( d { lastError = Nothing }
                        , w
                            { tools = w.tools
                                { revisionHistory = w.tools.revisionHistory
                                { namedOnly      = not w.tools.revisionHistory.namedOnly
                                , editingMetaRev = Nothing
                                , editMetaError  = Nothing
                                }
                                }
                            }
                        )
                    loadRevisionListForDocument env ed.selectedDoc.id False
            _ -> pure ()
        _ -> pure ()

-- | 'SetRevisionSearchInput' アクションを処理する: 履歴キーワード検索欄の入力文字列更新 (M68 Phase 1)。
handleSetRevisionSearchInput :: Text -> Effect () () ClientState ClientAction
handleSetRevisionSearchInput rawInput =
    modifyWorkspaceM $ \ w -> w
        { tools = w.tools { revisionHistory = w.tools.revisionHistory { revSearchInput = rawInput } }
        }

-- | 'SubmitRevisionSearch' アクションを処理する: 履歴キーワード検索を実行して一覧を再取得する (M68 Phase 1)。
handleSubmitRevisionSearch :: ClientEnv -> Effect () () ClientState ClientAction
handleSubmitRevisionSearch env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws -> case ws.editor.activeEditor of
            Just ed
                | ws.tools.revisionHistory.isOpen
                    && st.device.networkStatus == NetworkOnline
                    && isJust (authModeSession mode) ->
                    let raw :: Text
                        raw = ws.tools.revisionHistory.revSearchInput
                    in  case mkSearchQuery raw of
                            Left vErr ->
                                modifyDeviceM (\ d -> d { lastError = Just (formatValidationError env.messages vErr) })
                            Right mQ -> do
                                let nextApplied :: Text
                                    nextApplied = maybe "" toText mQ
                                modifyWorkspaceWithDeviceM $ \ d w ->
                                    ( d { lastError = Nothing }
                                    , w
                                        { tools = w.tools
                                            { revisionHistory = w.tools.revisionHistory
                                            { appliedSearchQuery = nextApplied
                                            , editingMetaRev     = Nothing
                                            , editMetaError      = Nothing
                                            }
                                            }
                                        }
                                    )
                                loadRevisionListForDocument env ed.selectedDoc.id False
            _ -> pure ()
        _ -> pure ()

-- | 'ClearRevisionSearch' アクションを処理する: 履歴キーワード検索と名前付きフィルタを解除する (M68 Phase 1)。
handleClearRevisionSearch :: ClientEnv -> Effect () () ClientState ClientAction
handleClearRevisionSearch env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws -> case ws.editor.activeEditor of
            Just ed
                | ws.tools.revisionHistory.isOpen
                    && st.device.networkStatus == NetworkOnline
                    && isJust (authModeSession mode) -> do
                    modifyWorkspaceWithDeviceM $ \ d w ->
                        ( d { lastError = Nothing }
                        , w
                            { tools = w.tools
                                { revisionHistory = w.tools.revisionHistory
                                { namedOnly          = False
                                , revSearchInput     = ""
                                , appliedSearchQuery = ""
                                , editingMetaRev     = Nothing
                                , editMetaError      = Nothing
                                }
                                }
                            }
                        )
                    loadRevisionListForDocument env ed.selectedDoc.id False
            _ -> pure ()
        _ -> pure ()

-- | 'SetRevisionDetailContextLines' アクションを処理する: 単一リビジョン詳細 API (@context@) のコンテキスト行数を変更する (M68 Phase 1)。
handleSetRevisionDetailContextLines :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleSetRevisionDetailContextLines env rawCtx =
    withWorkspaceM $ \ wsBefore -> do
        let clampedCtx :: Int
            clampedCtx = max minDiffContextLines (min maxDiffContextLines rawCtx)
        when (clampedCtx /= wsBefore.tools.revisionHistory.detailContextLines) $ do
            modifyWorkspaceM $ \ w -> w
                { tools = w.tools
                    { revisionHistory = w.tools.revisionHistory
                    { detailContextLines = clampedCtx
                    , diffLineLimit      = defaultDiffLineLimit
                    }
                    }
                }
            st <- get
            case st.session of
                SessionWorkspace mode ws ->
                    case (ws.editor.activeEditor, ws.tools.revisionHistory.selectedRevision) of
                        (Just ed, Just revNo)
                            | ws.tools.revisionHistory.isOpen
                                && st.device.networkStatus == NetworkOnline
                                && isJust (authModeSession mode) ->
                                loadRevisionDetailForDocument env ed.selectedDoc.id revNo
                        _ -> pure ()
                _ -> pure ()

-- | 'SetRevisionDraftDiffContext' アクションを処理する: 編集中ドラフト比較タブのコンテキスト行数を変更する (M68 Phase 1)。
handleSetRevisionDraftDiffContext :: DiffBeforeSaveContext -> Effect () () ClientState ClientAction
handleSetRevisionDraftDiffContext rawCtx = do
    let normalizedCtx :: DiffBeforeSaveContext
        normalizedCtx = case rawCtx of
            SaveDiffContextLines n -> SaveDiffContextLines (max minDiffContextLines n)
            SaveDiffContextFull    -> SaveDiffContextFull
    modify $ \ s -> modifyWorkspace
        (\ w ->
            let rh :: RevisionHistoryState
                rh = w.tools.revisionHistory
            in  case rh.revisionDetail of
                    Just detail ->
                        let (parsed, addCnt, remCnt) = computeRevisionDraftDiff normalizedCtx detail.body (activeDraftOrEmpty s)
                        in  w
                            { tools = w.tools
                                { revisionHistory = rh
                                    { draftDiffContext = normalizedCtx
                                    , draftDiffParsed  = parsed
                                    , draftDiffAdded   = addCnt
                                    , draftDiffRemoved = remCnt
                                    , diffLineLimit    = defaultDiffLineLimit
                                    }
                                }
                            }
                    Nothing ->
                        w
                            { tools = w.tools
                                { revisionHistory = rh
                                { draftDiffContext = normalizedCtx
                                , diffLineLimit    = defaultDiffLineLimit
                                }
                                }
                            }
        )
        s

-- | 'RefreshRevisionDraftDiff' アクションを処理する: 編集中ドラフト比較タブを最新の編集内容から再計算する (M68 Phase 1)。
handleRefreshRevisionDraftDiff :: Effect () () ClientState ClientAction
handleRefreshRevisionDraftDiff =
    modify $ \ s -> modifyWorkspace
        (\ w ->
            let rh :: RevisionHistoryState
                rh = w.tools.revisionHistory
            in  case rh.revisionDetail of
                    Just detail ->
                        let (parsed, addCnt, remCnt) = computeRevisionDraftDiff rh.draftDiffContext detail.body (activeDraftOrEmpty s)
                        in  w
                            { tools = w.tools
                                { revisionHistory = rh
                                    { draftDiffParsed  = parsed
                                    , draftDiffAdded   = addCnt
                                    , draftDiffRemoved = remCnt
                                    , diffLineLimit    = defaultDiffLineLimit
                                    }
                                }
                            }
                    Nothing -> w
        )
        s

-- | 'StartEditRevisionMeta' アクションを処理する: 選択リビジョンのメモ・スナップショットラベル編集フォームを開く (M68 Phase 1)。
handleStartEditRevisionMeta :: RevisionNumber -> Effect () () ClientState ClientAction
handleStartEditRevisionMeta revNo =
    modifyWorkspaceM $ \ w ->
        let rh :: RevisionHistoryState
            rh = w.tools.revisionHistory

            (initNote, initLabel) = case rh.revisionDetail of
                Just detail | detail.revision == revNo ->
                    (maybe "" toText detail.note, maybe "" toText detail.snapshotLabel)
                _ ->
                    case filter (\ item -> item.revision == revNo) rh.revisions of
                        item : _ -> (maybe "" toText item.note, maybe "" toText item.snapshotLabel)
                        []       -> ("", "")
        in  w
            { tools = w.tools
                { revisionHistory = rh
                    { editingMetaRev = Just revNo
                    , editNoteInput  = initNote
                    , editLabelInput = initLabel
                    , editMetaError  = Nothing
                    }
                }
            }

-- | 'CancelEditRevisionMeta' アクションを処理する: リビジョンメモ・ラベル編集フォームを閉じる (M68 Phase 1)。
handleCancelEditRevisionMeta :: Effect () () ClientState ClientAction
handleCancelEditRevisionMeta =
    modifyWorkspaceM $ \ w -> w
        { tools = w.tools
            { revisionHistory = w.tools.revisionHistory
            { editingMetaRev = Nothing
            , editMetaError  = Nothing
            }
            }
        }

-- | 'SetEditRevisionNoteInput' アクションを処理する (M68 Phase 1)。
handleSetEditRevisionNoteInput :: Text -> Effect () () ClientState ClientAction
handleSetEditRevisionNoteInput rawNote =
    modifyWorkspaceM $ \ w -> w
        { tools = w.tools
            { revisionHistory = w.tools.revisionHistory
            { editNoteInput = rawNote
            , editMetaError = Nothing
            }
            }
        }

-- | 'SetEditRevisionLabelInput' アクションを処理する (M68 Phase 1)。
handleSetEditRevisionLabelInput :: Text -> Effect () () ClientState ClientAction
handleSetEditRevisionLabelInput rawLabel =
    modifyWorkspaceM $ \ w -> w
        { tools = w.tools
            { revisionHistory = w.tools.revisionHistory
            { editLabelInput = rawLabel
            , editMetaError  = Nothing
            }
            }
        }

-- | 'SaveRevisionMeta' アクションを処理する: 編集中のリビジョンメモ・スナップショットラベルを保存する (M68 Phase 1)。
handleSaveRevisionMeta :: ClientEnv -> Effect () () ClientState ClientAction
handleSaveRevisionMeta env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws ->
            case (authModeSession mode, ws.editor.activeEditor, ws.tools.revisionHistory.editingMetaRev) of
                (Just session, Just ed, Just targetRev)
                    | ws.tools.revisionHistory.isOpen
                        && not (isTrashed ed.selectedDoc)
                        && not ws.tools.revisionHistory.isSavingMeta
                        && not (authModeIsSwrPending mode)
                        && st.device.networkStatus == NetworkOnline ->
                        case validateRevisionMetaInputs ws.tools.revisionHistory.editNoteInput ws.tools.revisionHistory.editLabelInput of
                            Left vErr ->
                                modifyWorkspaceM $ \ w -> w
                                    { tools = w.tools
                                        { revisionHistory = w.tools.revisionHistory
                                        { editMetaError = Just (formatValidationError env.messages vErr)
                                        }
                                        }
                                    }
                            Right (mNote, mLabel) -> do
                                let req :: UpdateRevisionMetadataRequest
                                    req = UpdateRevisionMetadataRequest
                                        { note          = mNote
                                        , snapshotLabel = mLabel
                                        }
                                modifyWorkspaceWithDeviceM $ \ d w ->
                                    ( d { lastError = Nothing }
                                    , w
                                        { tools = w.tools
                                            { revisionHistory = w.tools.revisionHistory
                                            { isSavingMeta  = True
                                            , editMetaError = Nothing
                                            }
                                            }
                                        }
                                    )
                                withAuthedApi env
                                    (\ api -> RevisionDiffAct . RevisionMetaSaved st.device.authSessionSeq ed.selectedDoc.id targetRev <$> updateRevisionMetadata api session.csrfToken ed.selectedDoc.id targetRev req)
                _ -> pure ()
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
                        || authModeIsSwrPending mode
            in  case (authModeSession mode, ws.editor.activeEditor, ws.tools.revisionHistory.revisionDetail) of
                    (Just _, Just ed, Just detail)
                        | ws.tools.revisionHistory.isOpen
                            && detail.revision == revNo
                            && not isBusy
                            && st.device.networkStatus == NetworkOnline ->
                            if isCurrentDocumentDirty st
                                then modifyWorkspaceM (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav (NavForkFromRevision ed.selectedDoc.id detail)) } })
                                else executeForkFromRevision env ed.selectedDoc.id detail
                    _ -> pure ()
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
                    shouldReloadList = withWorkspaceOr False (\ ws -> ws.list.filterState.status == StatusTrashed) stBefore
                modify $ \ s ->
                    let applied :: ClientState
                        applied = applyDocumentCreated env.messages (Right newDoc) s

                        nextState :: ClientState
                        nextState = modifyWorkspaceWithDevice
                            (\ d w ->
                                ( d { routing = d.routing { pendingDeepLinkDocId = Nothing } }
                                , w
                                    { list  = w.list
                                        { pendingListReloadAfterCreate = False
                                        , filterState                  = if shouldReloadList then defaultFilterState else w.list.filterState
                                        }
                                    , tools = w.tools { revisionHistory = resetRevisionHistory w.tools.revisionHistory }
                                    }
                                )
                            )
                            applied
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
                modifyWorkspaceWithDeviceM $ \ d w ->
                    ( d { lastError = Just (formatApiClientError env.messages err) }
                    , w { tools = w.tools { revisionHistory = w.tools.revisionHistory { isForkingRev = False } } }
                    )

-- | 'CopyRevisionBody' アクションを処理する: 選択中の過去リビジョン本文をクリップボードへコピーする (M68 Phase 1)。
handleCopyRevisionBody :: ClientEnv -> Effect () () ClientState ClientAction
handleCopyRevisionBody env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> case ws.tools.revisionHistory.revisionDetail of
        Just detail | ws.tools.revisionHistory.isOpen ->
            io (RevisionDiffAct . RevisionBodyCopied st.device.authSessionSeq <$> env.fileTransfer.copyText (toText detail.body))
        _ -> pure ()

-- | 'RevisionBodyCopied' アクションを処理する (M68 Phase 1)。
handleRevisionBodyCopied :: ClientEnv -> SessionSeq -> Either Text () -> Effect () () ClientState ClientAction
handleRevisionBodyCopied env seqNo eCopied = do
    st <- get
    when (seqNo == st.device.authSessionSeq) $
        case eCopied of
            Right () ->
                modify (setAutoDismissNotice env.messages.diffUi.noticeRevisionBodyCopied)
            Left errMsg ->
                modifyDeviceM (\ d -> d { lastError = Just errMsg })

-- | 'ExportRevisionBody' アクションを処理する: 選択中の過去リビジョン本文をファイルとしてダウンロードする (M68 Phase 1)。
handleExportRevisionBody :: ClientEnv -> Effect () () ClientState ClientAction
handleExportRevisionBody env =
    withWorkspaceM $ \ ws -> case ws.tools.revisionHistory.revisionDetail of
        Just detail | ws.tools.revisionHistory.isOpen ->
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
handleCompareRevisions env =
    withWorkspaceM $ \ ws -> case (ws.editor.activeEditor, ws.tools.revisionHistory.compareFromRev, ws.tools.revisionHistory.compareToRev) of
        (Just ed, Just fromRev, Just toRev) | ws.tools.revisionHistory.isOpen ->
            loadRevisionCompare env ed.selectedDoc.id fromRev toRev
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
    case st.session of
        SessionWorkspace mode ws -> case (authModeSession mode, ws.editor.activeEditor) of
            (Just _, Just ed)
                | not (isTrashed ed.selectedDoc)
                    && not (authModeIsSwrPending mode)
                    && isNothing ws.editor.restoringRevisionDoc
                    && isNothing ws.editor.mutatingDocumentId
                    && isNothing ws.editor.activeSave
                    && ws.sync.syncingDocId /= Just ed.selectedDoc.id
                    && revNo /= ed.selectedDoc.revision ->
                    modifyWorkspaceM (\ w -> w { ui = w.ui { activeConfirm = Just (DlgRestoreRevision revNo) } })
            _ -> pure ()
        _ -> pure ()

-- | 'CancelRestoreRevision' アクションを処理する: 過去リビジョン復元の確認ダイアログを閉じる
handleCancelRestoreRevision :: Effect () () ClientState ClientAction
handleCancelRestoreRevision =
    modify (clearConfirmIf isConfirmRestoreRevision)

-- | 'ConfirmRestoreRevision' アクションを処理する: 過去リビジョンへの復元を確定実行する (@POST /api/documents/{id}/revisions/{revision}/restore@)
handleConfirmRestoreRevision :: ClientEnv -> RevisionNumber -> Effect () () ClientState ClientAction
handleConfirmRestoreRevision env revNo = do
    st <- get
    case st.session of
        SessionWorkspace mode ws -> case (authModeSession mode, ws.editor.activeEditor) of
            (Just session, Just ed)
                | not (isTrashed ed.selectedDoc)
                    && not (authModeIsSwrPending mode)
                    && isNothing ws.editor.restoringRevisionDoc
                    && isNothing ws.editor.mutatingDocumentId
                    && isNothing ws.editor.activeSave
                    && ws.sync.syncingDocId /= Just ed.selectedDoc.id -> do
                    let req :: RestoreRevisionRequest
                        req = RestoreRevisionRequest
                            { baseRevision = Just ed.selectedDoc.revision
                            }
                    modify $ \ s -> clearConfirmIf isConfirmRestoreRevision $ modifyWorkspaceWithDevice
                        (\ d w ->
                            ( d { lastError = Nothing, statusNotice = Nothing }
                            , w { editor = w.editor { restoringRevisionDoc = Just ed.selectedDoc.id } }
                            )
                        )
                        s
                    withAuthedApi env (\ api -> RevisionDiffAct . RevisionRestored st.device.authSessionSeq ed.selectedDoc.id <$> restoreDocumentRevision api session.csrfToken ed.selectedDoc.id revNo req)
            _ ->
                modify (clearConfirmIf isConfirmRestoreRevision)
        _ ->
            modify (clearConfirmIf isConfirmRestoreRevision)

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
        when (withWorkspaceOr False (\ ws -> ws.editor.restoringRevisionDoc == Just docId) stBefore) $ do
            modify (applyRevisionRestored env.messages docId eDoc)
            case eDoc of
                Right doc -> do
                    cacheDocumentLocally env doc
                    stAfter <- get
                    for_ (workspaceWithMode stAfter) $ \ (modeAfter, wsAfter) -> do
                        let uid :: UserId
                            uid = authModeUserId modeAfter
                        io_ $ do
                            env.draftStorage.deleteStoredDraft uid doc.id
                            env.offlineStore.deletePendingSave uid doc.id
                            env.offlineStore.deleteSyncConflict uid doc.id
                        io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid Nothing doc.id doc.revision))
                        when (selectedDocId stAfter == Just doc.id) $ do
                            syncEditorFromCurrentState env True
                            when (wsAfter.tools.revisionHistory.isOpen && wsAfter.tools.revisionHistory.documentId == Just doc.id) $
                                loadRevisionListForDocument env doc.id False
                            when (wsAfter.ui.inspectorTab == Just InspectorOrganize) $
                                requestDocumentBacklinks env doc
                Left _ -> pure ()

-- | 'ExpandRevisionBody' アクションを処理する: 大容量リビジョン本文の表示文字数上限を拡張する ('True' で全表示)
handleExpandRevisionBody :: Bool -> Effect () () ClientState ClientAction
handleExpandRevisionBody showAll =
    modifyWorkspaceM $ \ w ->
        let cur :: Int
            cur = w.tools.revisionHistory.bodyDisplayLimit
            nextLim :: Int
            nextLim
                | showAll = maxBound
                | cur > maxBound - defaultRevBodyDisplayLimit = maxBound
                | otherwise = cur + defaultRevBodyDisplayLimit
        in  w { tools = w.tools { revisionHistory = w.tools.revisionHistory { bodyDisplayLimit = nextLim } } }

-- | 'ExpandRevisionDiff' アクションを処理する: 大容量リビジョン差分の表示行数上限を拡張する ('True' で全表示)
handleExpandRevisionDiff :: Bool -> Effect () () ClientState ClientAction
handleExpandRevisionDiff showAll =
    modifyWorkspaceM $ \ w ->
        let cur :: Int
            cur = w.tools.revisionHistory.diffLineLimit
            nextLim :: Int
            nextLim
                | showAll = maxBound
                | cur > maxBound - defaultDiffLineLimit = maxBound
                | otherwise = cur + defaultDiffLineLimit
        in  w { tools = w.tools { revisionHistory = w.tools.revisionHistory { diffLineLimit = nextLim } } }

loadRevisionDetailForDocument :: ClientEnv -> DocumentId -> RevisionNumber -> Effect () () ClientState ClientAction
loadRevisionDetailForDocument env docId revNo = do
    st <- get
    case st.session of
        SessionWorkspace mode ws | isJust (authModeSession mode) -> do
            let authSeq :: SessionSeq
                authSeq = st.device.authSessionSeq

                nextDetailSeq :: ReqSeq RevisionDetailTag
                nextDetailSeq = nextReqSeq ws.tools.revisionHistory.detailRequestSeq

                ctxLines :: Int
                ctxLines = ws.tools.revisionHistory.detailContextLines

                mContextParam :: Maybe Int
                mContextParam
                    | ctxLines == defaultContextLines = Nothing
                    | otherwise                       = Just ctxLines
            modifyWorkspaceM $ \ w -> w
                { tools = w.tools
                    { revisionHistory = w.tools.revisionHistory
                    { documentId       = Just docId
                    , selectedRevision = Just revNo
                    , detailRequestSeq = nextDetailSeq
                    , isLoadingDetail  = True
                    }
                    }
                }
            withAuthedApi env (\ api -> RevisionDiffAct . RevisionDetailLoaded authSeq nextDetailSeq docId revNo <$> getDocumentRevisionWithContext api docId revNo mContextParam)
        _ -> pure ()

loadRevisionCompare :: ClientEnv -> DocumentId -> RevisionNumber -> RevisionNumber -> Effect () () ClientState ClientAction
loadRevisionCompare env docId fromRev toRev = do
    st <- get
    case st.session of
        SessionWorkspace mode ws | isJust (authModeSession mode) -> do
            let authSeq :: SessionSeq
                authSeq = st.device.authSessionSeq

                nextCmpSeq :: ReqSeq RevisionCompareTag
                nextCmpSeq = nextReqSeq ws.tools.revisionHistory.compareRequestSeq

                ctxLines :: Int
                ctxLines = ws.tools.revisionHistory.compareContextLines

                mContextParam :: Maybe Int
                mContextParam
                    | ctxLines == defaultContextLines = Nothing
                    | otherwise                       = Just ctxLines
            modifyWorkspaceWithDeviceM $ \ d w ->
                ( d { lastError = Nothing }
                , w
                    { tools = w.tools
                        { revisionHistory = w.tools.revisionHistory
                        { documentId        = Just docId
                        , compareFromRev    = Just fromRev
                        , compareToRev      = Just toRev
                        , compareRequestSeq = nextCmpSeq
                        , isLoadingCompare  = True
                        }
                        }
                    }
                )
            withAuthedApi env (\ api -> RevisionDiffAct . RevisionsCompared authSeq nextCmpSeq docId <$> compareDocumentRevisionsWithContext api docId fromRev toRev mContextParam)
        _ -> pure ()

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
    OpenPruneRevisionsModal a1 a2 a3 a4 a5 ->
        handleOpenPruneRevisionsModal env a1 a2 a3 a4 a5
    ClosePruneRevisionsModal ->
        handleClosePruneRevisionsModal
    SelectPruneRevisionsMode a1 ->
        handleSelectPruneRevisionsMode env a1
    SetPruneCustomKeepInput a1 ->
        handleSetPruneCustomKeepInput a1
    ApplyPruneCustomKeep ->
        handleApplyPruneCustomKeep env
    PruneRevisionsPreviewLoaded a1 a2 a3 a4 ->
        handlePruneRevisionsPreviewLoaded env a1 a2 a3 a4
    ConfirmPruneRevisions ->
        handleConfirmPruneRevisions env
    PruneRevisionsCompleted a1 a2 a3 ->
        handlePruneRevisionsCompleted env a1 a2 a3

-- | 'PruneRevisionsMode' を API リクエスト用の 'PruneRevisionsTarget' へ変換する。
pruneModeToTarget :: PruneRevisionsMode -> Either Text PruneRevisionsTarget
pruneModeToTarget (PruneModeKeepLatest n) =
    case mkPruneKeepLatest n of
        Left err -> Left (toText err)
        Right k  -> Right (PruneKeepLatest k)
pruneModeToTarget (PruneModeBeforeRevision rev) =
    Right (PruneBeforeRevision rev)

-- | 'OpenPruneRevisionsModal' アクションを処理する: 過去リビジョン削除モーダルを開き dry-run 見積もりを開始する (M93)。
handleOpenPruneRevisionsModal ::
       ClientEnv
    -> DocumentId
    -> Text
    -> RevisionNumber
    -> PruneRevisionsSource
    -> PruneRevisionsMode
    -> Effect () () ClientState ClientAction
handleOpenPruneRevisionsModal env docId docTitle curRev src initialMode = do
    st <- get
    case st.session of
        SessionWorkspace mode _
            | Just session <- authModeSession mode
            , st.device.networkStatus == NetworkOnline
            , not (authModeIsSwrPending mode)
            , not (isLocalDocumentId docId)
            , not (isSettingsModalBusy st) ->
                case pruneModeToTarget initialMode of
                    Left _ -> pure ()
                    Right targetVal -> do
                        let authSeq :: SessionSeq
                            authSeq = st.device.authSessionSeq

                            firstSeq :: ReqSeq RevisionPruneTag
                            firstSeq = nextReqSeq initialReqSeq

                            initialKeepTxt :: Text
                            initialKeepTxt = case initialMode of
                                PruneModeKeepLatest n     -> Txt.pack (show n)
                                PruneModeBeforeRevision _ -> "1"

                            modalState :: PruneRevisionsModalState
                            modalState = PruneRevisionsModalState
                                { docId           = docId
                                , docTitle        = docTitle
                                , currentRev      = curRev
                                , source          = src
                                , mode            = initialMode
                                , customKeepInput = initialKeepTxt
                                , inputError      = Nothing
                                , previewSeq      = firstSeq
                                , preview         = AsyncLoading Nothing
                                , isExecuting     = False
                                , executeError    = Nothing
                                }

                            req :: PruneRevisionsRequest
                            req = PruneRevisionsRequest
                                { target       = targetVal
                                , baseRevision = Just curRev
                                , dryRun       = True
                                }
                        modifyWorkspaceWithDeviceM $ \ d w ->
                            ( d { lastError = Nothing }
                            , w { ui = w.ui { activeModal = Just (ModalPruneRevisions modalState), activeMenu = Nothing } }
                            )
                        withAuthedApi env
                            (\ api -> RevisionDiffAct . PruneRevisionsPreviewLoaded authSeq firstSeq docId <$> pruneDocumentRevisions api session.csrfToken docId req)
        _ -> pure ()

-- | 'ClosePruneRevisionsModal' アクションを処理する: モーダルを閉じる (設定画面起動時は設定タブへ復帰)。
handleClosePruneRevisionsModal :: Effect () () ClientState ClientAction
handleClosePruneRevisionsModal = do
    st <- get
    case pruneRevisionsModalMaybe st of
        Just ps | not ps.isExecuting ->
            let nextModal :: Maybe ActiveModal
                nextModal = case ps.source of
                    PruneFromAccountSettings -> Just (ModalSettings SettingsTabAccount)
                    PruneFromHistory         -> Nothing
            in  modifyWorkspaceM $ \ w -> w { ui = w.ui { activeModal = nextModal } }
        _ -> pure ()

-- | 'SelectPruneRevisionsMode' アクションを処理する: 保持基準を変更して dry-run 見積もりを再取得する。
handleSelectPruneRevisionsMode :: ClientEnv -> PruneRevisionsMode -> Effect () () ClientState ClientAction
handleSelectPruneRevisionsMode env newMode = do
    st <- get
    case (st.session, pruneRevisionsModalMaybe st) of
        (SessionWorkspace authMode _, Just ps)
            | not ps.isExecuting
            , Just session <- authModeSession authMode
            , st.device.networkStatus == NetworkOnline
            , not (authModeIsSwrPending authMode) ->
                case pruneModeToTarget newMode of
                    Left _ -> pure ()
                    Right targetVal -> do
                        let authSeq :: SessionSeq
                            authSeq = st.device.authSessionSeq

                            nextSeq :: ReqSeq RevisionPruneTag
                            nextSeq = nextReqSeq ps.previewSeq

                            nextCustomInput :: Text
                            nextCustomInput = case newMode of
                                PruneModeKeepLatest n     -> Txt.pack (show n)
                                PruneModeBeforeRevision _ -> ps.customKeepInput

                            req :: PruneRevisionsRequest
                            req = PruneRevisionsRequest
                                { target       = targetVal
                                , baseRevision = Just ps.currentRev
                                , dryRun       = True
                                }
                        modify $ mapPruneRevisionsModal $ \ cur -> cur
                            { mode            = newMode
                            , customKeepInput = nextCustomInput
                            , inputError      = Nothing
                            , previewSeq      = nextSeq
                            , preview         = AsyncLoading Nothing
                            , executeError    = Nothing
                            }
                        withAuthedApi env
                            (\ api -> RevisionDiffAct . PruneRevisionsPreviewLoaded authSeq nextSeq ps.docId <$> pruneDocumentRevisions api session.csrfToken ps.docId req)
        _ -> pure ()

-- | 'SetPruneCustomKeepInput' アクションを処理する: カスタム保持件数入力欄を更新する。
handleSetPruneCustomKeepInput :: Text -> Effect () () ClientState ClientAction
handleSetPruneCustomKeepInput rawTxt =
    modify $ mapPruneRevisionsModal $ \ cur ->
        if cur.isExecuting
            then cur
            else cur
                { customKeepInput = rawTxt
                , inputError      = Nothing
                }

-- | 'ApplyPruneCustomKeep' アクションを処理する: カスタム保持件数を検証し dry-run 見積もりを再取得する。
handleApplyPruneCustomKeep :: ClientEnv -> Effect () () ClientState ClientAction
handleApplyPruneCustomKeep env = do
    st <- get
    case pruneRevisionsModalMaybe st of
        Just ps | not ps.isExecuting ->
            let trimmed :: Text
                trimmed = Txt.strip ps.customKeepInput
            in  case readMaybe (Txt.unpack trimmed) :: Maybe Integer of
                    Just n
                        | n >= toInteger minPruneKeepLatest && n <= toInteger maxPruneKeepLatest ->
                            handleSelectPruneRevisionsMode env (PruneModeKeepLatest (fromInteger n))
                    _ ->
                        modify $ mapPruneRevisionsModal $ \ cur ->
                            cur { inputError = Just env.messages.diffUi.pruneCustomKeepInvalid }
        _ -> pure ()

-- | 'PruneRevisionsPreviewLoaded' アクションを処理する: @dry_run = true@ 見積もり応答を反映する。
handlePruneRevisionsPreviewLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq RevisionPruneTag
    -> DocumentId
    -> Either ApiClientError PruneRevisionsResponse
    -> Effect () () ClientState ClientAction
handlePruneRevisionsPreviewLoaded env seqNo reqSeq docId eRes =
    guardAuthResponse env seqNo eRes $ do
        st <- get
        case pruneRevisionsModalMaybe st of
            Just ps | ps.docId == docId && ps.previewSeq == reqSeq ->
                case eRes of
                    Left err ->
                        modify $ mapPruneRevisionsModal $ \ cur ->
                            cur { preview = AsyncError (formatApiClientError env.messages err) Nothing }
                    Right resp ->
                        modify $ mapPruneRevisionsModal $ \ cur ->
                            cur { preview = AsyncReady resp }
            _ -> pure ()

-- | 'ConfirmPruneRevisions' アクションを処理する: 過去リビジョン削除を確定実行する (@dry_run = false@)。
handleConfirmPruneRevisions :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmPruneRevisions env = do
    st <- get
    case (st.session, pruneRevisionsModalMaybe st) of
        (SessionWorkspace authMode _, Just ps)
            | not ps.isExecuting
            , Just session <- authModeSession authMode
            , st.device.networkStatus == NetworkOnline
            , not (authModeIsSwrPending authMode)
            , Just previewResp <- asyncFreshMaybe ps.preview
            , nonNegativeIntValue previewResp.deletedCount > 0 ->
                case pruneModeToTarget ps.mode of
                    Left _ -> pure ()
                    Right targetVal -> do
                        let authSeq :: SessionSeq
                            authSeq = st.device.authSessionSeq

                            req :: PruneRevisionsRequest
                            req = PruneRevisionsRequest
                                { target       = targetVal
                                , baseRevision = Just ps.currentRev
                                , dryRun       = False
                                }
                        modify $ mapPruneRevisionsModal $ \ cur -> cur
                            { isExecuting  = True
                            , executeError = Nothing
                            }
                        withAuthedApi env
                            (\ api -> RevisionDiffAct . PruneRevisionsCompleted authSeq ps.docId <$> pruneDocumentRevisions api session.csrfToken ps.docId req)
        _ -> pure ()

-- | 'PruneRevisionsCompleted' アクションを処理する: 削除完了後に通知を表示し履歴／ストレージ使用量を再同期する。
handlePruneRevisionsCompleted ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Either ApiClientError PruneRevisionsResponse
    -> Effect () () ClientState ClientAction
handlePruneRevisionsCompleted env seqNo docId eRes =
    guardAuthResponse env seqNo eRes $ do
        st <- get
        case pruneRevisionsModalMaybe st of
            Just ps | ps.docId == docId -> case eRes of
                Left err ->
                    modify $ mapPruneRevisionsModal $ \ cur -> cur
                        { isExecuting  = False
                        , executeError = Just (formatApiClientError env.messages err)
                        }
                Right resp -> do
                    let noticeMsg :: Text
                        noticeMsg = formatPruneCompletedNotice
                            env.messages
                            (nonNegativeIntValue resp.deletedCount)
                            (nonNegativeInt64Value resp.freedBytes)

                        returnModal :: Maybe ActiveModal
                        returnModal = case ps.source of
                            PruneFromAccountSettings -> Just (ModalSettings SettingsTabAccount)
                            PruneFromHistory         -> Nothing

                        reopenHistoryReload :: Bool
                        reopenHistoryReload = case st.session of
                            SessionWorkspace _ ws ->
                                ws.tools.revisionHistory.isOpen
                                    && ws.tools.revisionHistory.documentId == Just docId
                            _ -> False
                    modify $ \ s ->
                        setAutoDismissNotice noticeMsg $
                            modifyWorkspace
                                (\ w -> w
                                    { ui    = w.ui { activeModal = returnModal }
                                    , tools =
                                        if reopenHistoryReload
                                            then w.tools
                                                { revisionHistory = (resetRevisionHistory w.tools.revisionHistory)
                                                    { isOpen     = True
                                                    , documentId = Just docId
                                                    }
                                                }
                                            else w.tools
                                    }
                                )
                                s
                    when (ps.source == PruneFromAccountSettings) $
                        io (pure (AccountSettingsAct RefreshStorageUsage))
                    when reopenHistoryReload $
                        loadRevisionListForDocument env docId False
            _ -> pure ()
