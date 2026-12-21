{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | リビジョン履歴一覧・詳細・メタデータ編集・2 リビジョン比較・過去リビジョン復元の純粋状態遷移。
module TamaTsuzura.Client.Logic.Revisions
    ( applyRevisionListLoaded
    , applyRevisionDetailLoaded
    , applyRevisionMetaSaved
    , applyRevisionCompareLoaded
    , applyRevisionRestored
    ) where

import           Data.Function                    ((&))
import qualified Data.Map.Strict                  as Map
import           Data.Maybe                       (isNothing)
import qualified Data.Set                         as Set
import           Data.Text                        (Text)
import           TamaTsuzura.Client.Api           (ApiClientError)
import           TamaTsuzura.Client.DraftStorage  (DraftSyncState(..))
import           TamaTsuzura.Client.I18n
    ( DiffUiMessages(..)
    , UiMessages(..)
    , formatApiClientError
    )
import           TamaTsuzura.Client.Ids
    ( ReqSeq
    , RevisionCompareTag
    , RevisionDetailTag
    , RevisionListTag
    )
import           TamaTsuzura.Client.OfflineSync   (sortDocumentSummaries)
import           TamaTsuzura.Client.State
    ( ClientState(..)
    , DeviceState(..)
    , ExtensionRuntimeState(..)
    , FilterState(..)
    , RevisionDetailTab(..)
    , RevisionHistoryState(..)
    , SessionState(..)
    , WsDraftState(..)
    , WsEditorState(..)
    , WsListState(..)
    , WsSyncState(..)
    , WsToolsState(..)
    , WorkspaceState(..)
    , activeDraftOrEmpty
    , clearConfirmIf
    , closeModalIf
    , defaultDiffLineLimit
    , defaultRevBodyDisplayLimit
    , isConfirmRestoreRevision
    , isExtParamPromptModal
    , selectedDocId
    )
import           TamaTsuzura.Client.State.Helpers
    ( computeRevisionDraftDiff
    , mkCleanActiveEditor
    , setAutoDismissNotice
    )
import           TamaTsuzura.Common.Api           (DocumentStatusFilter(..))
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentId
    , DocumentSummary(..)
    , RevisionNumber
    , toDocumentSummary
    )
import           TamaTsuzura.Common.Quantity      (nonNegativeIntValue)
import           TamaTsuzura.Common.Revision
    ( RevisionCompareResponse
    , RevisionDetail(..)
    , RevisionListResponse(..)
    , RevisionSummary(..)
    )

-- | リビジョン履歴一覧 (@GET /api/documents/{id}/revisions@) の応答をクライアント状態へ反映する。
-- パネルが閉じられている場合・対象文書が変わっていた場合・一覧世代番号が一致しない陳腐応答は無視する。
applyRevisionListLoaded ::
       UiMessages
    -> ReqSeq RevisionListTag
    -> DocumentId
    -> Bool
    -> Either ApiClientError RevisionListResponse
    -> ClientState
    -> ClientState
applyRevisionListLoaded msgs reqSeq docId isAppend result state = case state.session of
    SessionWorkspace mode ws
        | not ws.tools.revisionHistory.isOpen        -> state
        | reqSeq /= ws.tools.revisionHistory.listRequestSeq -> state
        | ws.tools.revisionHistory.documentId /= Just docId -> state
        | selectedDocId state /= Just docId           -> state
        | otherwise -> case result of
            Right res ->
                let rh :: RevisionHistoryState
                    rh = ws.tools.revisionHistory

                    mergedRevisions :: [RevisionSummary]
                    mergedRevisions
                        | isAppend =
                            let existingNums :: [RevisionNumber]
                                existingNums = map (.revision) rh.revisions
                            in  rh.revisions <> filter (\ item -> item.revision `notElem` existingNums) res.revisions
                        | otherwise = res.revisions

                    stillHasSelected :: Bool
                    stillHasSelected = case rh.selectedRevision of
                        Nothing  -> False
                        Just rev -> any (\ item -> item.revision == rev) mergedRevisions

                    nextSelected :: Maybe RevisionNumber
                    nextSelected
                        | stillHasSelected = rh.selectedRevision
                        | otherwise        = case mergedRevisions of
                            firstRev : _ -> Just firstRev.revision
                            []           -> Nothing

                    nextDetail :: Maybe RevisionDetail
                    nextDetail = case (nextSelected, rh.revisionDetail) of
                        (Just sel, Just detail)
                            | detail.documentId == docId && detail.revision == sel -> Just detail
                        _ -> Nothing
                in  ClientState
                        { device  = state.device { lastError = Nothing }
                        , session = SessionWorkspace mode ws
                            { tools = ws.tools
                                { revisionHistory = rh
                                { isLoadingList    = False
                                , isLoadingMore    = False
                                , revisions        = mergedRevisions
                                , totalRevisions   = nonNegativeIntValue res.total
                                , nextCursor       = res.nextCursor
                                , selectedRevision = nextSelected
                                , revisionDetail   = nextDetail
                                }
                                }
                            }
                        }
            Left err ->
                ClientState
                    { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                    , session = SessionWorkspace mode ws
                        { tools = ws.tools
                            { revisionHistory = ws.tools.revisionHistory
                            { isLoadingList = False
                            , isLoadingMore = False
                            }
                            }
                        }
                    }
    _ -> state

-- | 特定リビジョン詳細 (@GET /api/documents/{id}/revisions/{revision}@) の応答を状態へ反映する。
-- パネルが閉じられている場合・詳細世代番号・対象文書 ID・選択中リビジョン番号が一致しない陳腐応答は無視する。
applyRevisionDetailLoaded ::
       UiMessages
    -> ReqSeq RevisionDetailTag
    -> DocumentId
    -> RevisionNumber
    -> Either ApiClientError RevisionDetail
    -> ClientState
    -> ClientState
applyRevisionDetailLoaded msgs reqSeq docId revNo result state = case state.session of
    SessionWorkspace mode ws
        | not ws.tools.revisionHistory.isOpen              -> state
        | reqSeq /= ws.tools.revisionHistory.detailRequestSeq     -> state
        | ws.tools.revisionHistory.documentId /= Just docId       -> state
        | ws.tools.revisionHistory.selectedRevision /= Just revNo -> state
        | otherwise -> case result of
            Right detail ->
                let rh :: RevisionHistoryState
                    rh = ws.tools.revisionHistory

                    (draftParsed, draftAdd, draftRem) =
                        if rh.activeTab == RevTabDraftDiff
                            then computeRevisionDraftDiff rh.draftDiffContext detail.body (activeDraftOrEmpty state)
                            else (rh.draftDiffParsed, rh.draftDiffAdded, rh.draftDiffRemoved)
                in  ClientState
                        { device  = state.device { lastError = Nothing }
                        , session = SessionWorkspace mode ws
                            { tools = ws.tools
                                { revisionHistory = rh
                                { isLoadingDetail  = False
                                , revisionDetail   = Just detail
                                , draftDiffParsed  = draftParsed
                                , draftDiffAdded   = draftAdd
                                , draftDiffRemoved = draftRem
                                , bodyDisplayLimit = defaultRevBodyDisplayLimit
                                , diffLineLimit    = defaultDiffLineLimit
                                }
                                }
                            }
                        }
            Left err ->
                ClientState
                    { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                    , session = SessionWorkspace mode ws
                        { tools = ws.tools
                            { revisionHistory = ws.tools.revisionHistory
                            { isLoadingDetail = False
                            , revisionDetail  = Nothing
                            }
                            }
                        }
                    }
    _ -> state

-- | 既存リビジョンメタデータ更新 (@PUT /api/documents/{id}/revisions/{revision}/metadata@) の応答を状態へ反映する (M68 Phase 1)。
applyRevisionMetaSaved ::
       UiMessages
    -> DocumentId
    -> RevisionNumber
    -> Either ApiClientError RevisionSummary
    -> ClientState
    -> ClientState
applyRevisionMetaSaved msgs docId revNo result state = case state.session of
    SessionWorkspace mode ws
        | not ws.tools.revisionHistory.isOpen        -> state
        | ws.tools.revisionHistory.documentId /= Just docId -> state
        | otherwise -> case result of
            Right updatedSummary ->
                let rh :: RevisionHistoryState
                    rh = ws.tools.revisionHistory

                    replaceOrFilter :: RevisionSummary -> [RevisionSummary]
                    replaceOrFilter item
                        | item.revision /= revNo = [item]
                        | rh.namedOnly && isNothing updatedSummary.snapshotLabel = []
                        | otherwise = [updatedSummary]

                    nextRevisions :: [RevisionSummary]
                    nextRevisions = concatMap replaceOrFilter rh.revisions

                    removedFromNamed :: Bool
                    removedFromNamed =
                        rh.namedOnly
                            && isNothing updatedSummary.snapshotLabel
                            && any (\ item -> item.revision == revNo) rh.revisions

                    nextTotal :: Int
                    nextTotal
                        | removedFromNamed = max 0 (rh.totalRevisions - 1)
                        | otherwise        = rh.totalRevisions

                    nextDetail :: Maybe RevisionDetail
                    nextDetail = case rh.revisionDetail of
                        Just detail
                            | detail.documentId == docId && detail.revision == revNo ->
                                Just RevisionDetail
                                    { summary = detail.summary
                                        { note          = updatedSummary.note
                                        , snapshotLabel = updatedSummary.snapshotLabel
                                        }
                                    , body    = detail.body
                                    , diff    = detail.diff
                                    }
                        other -> other
                in  setAutoDismissNotice msgs.diffUi.noticeRevisionMetaSaved ClientState
                        { device  = state.device { lastError = Nothing }
                        , session = SessionWorkspace mode ws
                            { tools = ws.tools
                                { revisionHistory = rh
                                { revisions      = nextRevisions
                                , totalRevisions = nextTotal
                                , revisionDetail = nextDetail
                                , editingMetaRev = Nothing
                                , editMetaError  = Nothing
                                , isSavingMeta   = False
                                }
                                }
                            }
                        }
            Left err ->
                let errMsg :: Text
                    errMsg = formatApiClientError msgs err
                in  ClientState
                        { device  = state.device { lastError = Just errMsg }
                        , session = SessionWorkspace mode ws
                            { tools = ws.tools
                                { revisionHistory = ws.tools.revisionHistory
                                { isSavingMeta  = False
                                , editMetaError = Just errMsg
                                }
                                }
                            }
                        }
    _ -> state

-- | 任意 2 リビジョン比較 (@GET /api/documents/{id}/revisions/compare@) の応答を状態へ純粋に反映する。
-- パネルが閉じられている場合・比較世代番号・対象文書 ID が一致しない陳腐応答は無視する。
applyRevisionCompareLoaded ::
       UiMessages
    -> ReqSeq RevisionCompareTag
    -> DocumentId
    -> Either ApiClientError RevisionCompareResponse
    -> ClientState
    -> ClientState
applyRevisionCompareLoaded msgs reqSeq docId result state = case state.session of
    SessionWorkspace mode ws
        | not ws.tools.revisionHistory.isOpen           -> state
        | reqSeq /= ws.tools.revisionHistory.compareRequestSeq -> state
        | ws.tools.revisionHistory.documentId /= Just docId    -> state
        | otherwise -> case result of
            Right cmpRes ->
                ClientState
                    { device  = state.device { lastError = Nothing }
                    , session = SessionWorkspace mode ws
                        { tools = ws.tools
                            { revisionHistory = ws.tools.revisionHistory
                            { isLoadingCompare = False
                            , compareResult    = Just cmpRes
                            , diffLineLimit    = defaultDiffLineLimit
                            }
                            }
                        }
                    }
            Left err ->
                ClientState
                    { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                    , session = SessionWorkspace mode ws
                        { tools = ws.tools
                            { revisionHistory = ws.tools.revisionHistory
                            { isLoadingCompare = False
                            , compareResult    = Nothing
                            }
                            }
                        }
                    }
    _ -> state

-- | 過去リビジョン復元 (@POST /api/documents/{id}/revisions/{revision}/restore@) の応答を状態へ反映する。
-- 進行中の復元対象文書 ID ('restoringRevisionDoc') と一致しない陳腐応答は無視する。
-- 成功時は本文・タイトル・形式を復元済み最新文書へ同期し、未保存ローカルドラフトを破棄する。
applyRevisionRestored ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyRevisionRestored msgs targetId result state = case state.session of
    SessionWorkspace mode ws
        | ws.editor.restoringRevisionDoc /= Just targetId -> state
        | otherwise -> case result of
            Right doc ->
                let summary :: DocumentSummary
                    summary = toDocumentSummary doc

                    nextSummaries :: [DocumentSummary]
                    nextSummaries = case ws.list.filterState.status of
                        StatusTrashed -> ws.list.documentSummaries
                        _             ->
                            if any (\ item -> item.id == doc.id) ws.list.documentSummaries
                                then sortDocumentSummaries ws.list.filterState.sortOrder (summary : filter (\ item -> item.id /= doc.id) ws.list.documentSummaries)
                                else ws.list.documentSummaries

                    isSameSelected :: Bool
                    isSameSelected = selectedDocId state == Just targetId

                    nextRevisionHistory :: RevisionHistoryState
                    nextRevisionHistory = ws.tools.revisionHistory
                        { selectedRevision = if isSameSelected then Just doc.revision else ws.tools.revisionHistory.selectedRevision
                        , revisionDetail   = if isSameSelected then Nothing else ws.tools.revisionHistory.revisionDetail
                        , editingMetaRev   = Nothing
                        , editNoteInput    = ""
                        , editLabelInput   = ""
                        , editMetaError    = Nothing
                        , isSavingMeta     = False
                        }
                in  clearConfirmIf isConfirmRestoreRevision ClientState
                        { device = state.device
                            { editorSyncVersion = if isSameSelected then state.device.editorSyncVersion + 1 else state.device.editorSyncVersion
                            , lastError         = Nothing
                            }
                        , session = SessionWorkspace mode ws
                            { list   = ws.list { documentSummaries = nextSummaries }
                            , editor = ws.editor
                                { restoringRevisionDoc = Nothing
                                , activeEditor         = if isSameSelected then Just (mkCleanActiveEditor doc) else ws.editor.activeEditor
                                }
                            , drafts = ws.drafts
                                { storedDrafts       = Map.delete targetId ws.drafts.storedDrafts
                                , draftSyncState     = if isSameSelected then DraftSyncIdle else ws.drafts.draftSyncState
                                , restoredDraftDocId = if isSameSelected then Nothing else ws.drafts.restoredDraftDocId
                                , staleDraftPrompt   = if isSameSelected then Nothing else ws.drafts.staleDraftPrompt
                                }
                            , sync   = ws.sync
                                { pendingSaves             = Map.delete targetId ws.sync.pendingSaves
                                , syncConflicts            = Map.delete targetId ws.sync.syncConflicts
                                , syncSkippedDocIds        = Set.delete targetId ws.sync.syncSkippedDocIds
                                , failedOfflineWriteDocIds = Set.delete targetId ws.sync.failedOfflineWriteDocIds
                                , pendingSaveRollbacks     = Map.delete targetId ws.sync.pendingSaveRollbacks
                                , conflictWriteRollbacks   = Map.delete targetId ws.sync.conflictWriteRollbacks
                                }
                            , tools  = ws.tools
                                { revisionHistory = nextRevisionHistory
                                , extRuntime      = ws.tools.extRuntime
                                { lintDiagnostics = if isSameSelected then [] else ws.tools.extRuntime.lintDiagnostics
                                }
                                }
                            }
                        }
                        & (if isSameSelected then closeModalIf isExtParamPromptModal else id)
                        & setAutoDismissNotice msgs.noticeRevisionRestored
            Left err ->
                clearConfirmIf isConfirmRestoreRevision ClientState
                    { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                    , session = SessionWorkspace mode ws { editor = ws.editor { restoringRevisionDoc = Nothing } }
                    }
    _ -> state
