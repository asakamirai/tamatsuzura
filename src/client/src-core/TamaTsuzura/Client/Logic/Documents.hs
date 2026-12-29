{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 文書一覧・CRUD・ピン留め・IndexedDB ドラフト・オフラインキャッシュ・エディタイベントの純粋状態遷移。
module TamaTsuzura.Client.Logic.Documents
    ( applyDocumentsResult
    , applyMoreDocumentsResult
    , applyTagsResult
    , applyFoldersResult
    , applyDraftsLoaded
    , applyDraftStorageEvent
    , applyOfflineStoreLoaded
    , applyOfflineSummariesLoaded
    , applyNetworkStatusChanged
    , applyDocumentLoaded
    , applyDocumentCreated
    , applyDocumentSaved
    , setDocPinned
    , applyPinFlagToState
    , applyDocumentPinned
    , applyDocumentSoftDeleted
    , applyDocumentRestored
    , applyDocumentPermanentlyDeleted
    , applyEditorEvent
    ) where

import           Data.Function                    ((&))
import           Data.Map.Strict                  (Map)
import qualified Data.Map.Strict                  as Map
import           Data.Maybe                       (fromMaybe, isJust, isNothing)
import           Data.Set                         (Set)
import qualified Data.Set                         as Set
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import           TamaTsuzura.Client.Api           (ApiClientError)
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorageEvent(..)
    , DraftSyncState(..)
    , StoredDraft(..)
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorEvent(..)
    , EditorStats
    , LocalCursorContinuity(..)
    , computeTextStats
    , computeTextStatsWithSelection
    )
import           TamaTsuzura.Client.FolderTree    (collectFolderListFromSummaries)
import           TamaTsuzura.Client.I18n
    ( OrganizeUiMessages(..)
    , UiMessages(..)
    , formatApiClientError
    )
import           TamaTsuzura.Client.Ids           (DocsListTag, ReqSeq)
import           TamaTsuzura.Client.OfflineSync
    ( BaseMetadataSnapshot(..)
    , CachedDocument(..)
    , CachedDocumentSummary(..)
    , DocumentCursorPosition(..)
    , NetworkStatus(..)
    , OfflineDocumentFilter
    , PendingSyncSave(..)
    , SyncConflict(..)
    , clampCursorPositionToBody
    , collectCachedTagCountsByStatus
    , collectCachedTagsByStatus
    , computeOfflineSearchMatches
    , filterCachedDocumentsByFilter
    , filterCachedSummariesByFilter
    , isLocalDocumentId
    , isNetworkError
    , isNotFoundError
    , mergeLoadedPendingSaves
    , sortDocumentSummaries
    , toCachedDocumentSummary
    )
import           TamaTsuzura.Client.QuickPalette
    ( maxRecentDocuments
    , recordMruItem
    , removeMruItem
    )
import           TamaTsuzura.Client.State
    ( ActiveEditor(..)
    , ActiveModal(..)
    , ActiveSaveOp(..)
    , ClientState(..)
    , ConfirmDialog(..)
    , ConnectionStatus(..)
    , DeviceState(..)
    , DraftReconcileResult(..)
    , EditorDraft(..)
    , EditorViewMode(..)
    , ExtensionRuntimeState(..)
    , FilterState(..)
    , InspectorTab(..)
    , LruCache(..)
    , MobilePane(..)
    , QuickPaletteState(..)
    , RoutingState(..)
    , SavedSearchState(..)
    , SearchPanelState(..)
    , SessionState(..)
    , SettingsTab(..)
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
    , authModeSession
    , authModeUserId
    , clearConfirmIf
    , closeDiffBeforeSaveModal
    , closeModalIf
    , emptySearchPanelState
    , filterStateToOfflineFilter
    , isExtParamPromptModal
    , lruAdjust
    , lruToList
    , lruUnionMissing
    , mapActiveEditor
    , mkActiveEditor
    , modifyDevice
    , modifyWorkspace
    , modifyWorkspaceWithDevice
    , resetRevisionHistory
    , selectedDocId
    , workspaceMaybe
    )
import           TamaTsuzura.Client.State.Helpers
    ( clearAutoDismissNotice
    , clearDirtyFlags
    , computeOfflineSearchMatchesForState
    , draftFromDocument
    , editorDraftFromStored
    , filterDraftsForOwner
    , filterOfflineSummariesForState
    , invalidateOutlineCache
    , isCurrentDocumentDirty
    , isDraftDirty
    , isStickyRouteError
    , mergeDraftAfterSave
    , mkCleanActiveEditor
    , reconcileDocumentWithDraft
    , resolveDocumentViewMode
    , setAutoDismissNotice
    , setDraftBody
    , setSearchStatus
    , syncAllDirtyFlags
    , syncBodyDirtyFlag
    , syncDirtyFlagsKeepPending
    , syncPreviewSearchStatus
    )
import           TamaTsuzura.Common.Api
    ( DocumentListResponse(..)
    , DocumentStatusFilter(..)
    , FolderListResponse(..)
    , TagCountEntry(..)
    , TagListResponse(..)
    )
import           TamaTsuzura.Common.Auth          (UserId)
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat
    , DocumentId
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , Tag
    , isTrashed
    , toDocumentSummary
    , withDocumentSummary
    )
import           TamaTsuzura.Common.Quantity      (nonNegativeIntValue)
import           TamaTsuzura.Common.Search        (SearchMatchInfo)
import           TamaTsuzura.Common.ToText        (ToText(..))

-- | 文書一覧応答をクライアント状態へ純粋に反映する。
-- リクエスト世代番号が最新と一致しない古い応答は無視し、素早いタブ/フィルタ切替での上書きを防ぐ。
applyDocumentsResult ::
       UiMessages
    -> ReqSeq DocsListTag
    -> Either ApiClientError DocumentListResponse
    -> ClientState
    -> ClientState
applyDocumentsResult msgs reqSeq result state = case state.session of
    SessionWorkspace mode ws
        | reqSeq /= ws.list.listRequestSeq -> state
        | otherwise -> case result of
            Right res ->
                let dev :: DeviceState
                    dev = state.device

                    uid :: UserId
                    uid = authModeUserId mode

                    nextError :: Maybe Text
                    nextError = case dev.connectionStatus of
                        ConnError{}                               -> dev.lastError
                        _ | isStickyRouteError msgs dev.lastError -> dev.lastError
                        _                                         -> Nothing

                    -- オンライン復帰直後や同期スキップ/待機中に未同期の local-* 文書が一覧から消えないよう、
                    -- 稼働中タブ表示時は現在のフィルタ条件に一致する未同期 local-* サマリを合成維持する。
                    (localPendingSummaries, localPendingMatches) = case ws.list.filterState.status of
                        StatusTrashed -> ([], Map.empty)
                        _ ->
                            let localPendingIds :: Set DocumentId
                                localPendingIds = Set.filter isLocalDocumentId (Map.keysSet ws.sync.pendingSaves)

                                localCachedDocs :: [CachedDocument]
                                localCachedDocs =
                                    [ cd
                                    | (docId, cd) <- lruToList ws.cache.cachedDocLru
                                    , Set.member docId localPendingIds
                                    ]

                                offlineFlt :: OfflineDocumentFilter
                                offlineFlt = filterStateToOfflineFilter ws.list.filterState

                                localBodyMatched :: [DocumentSummary]
                                localBodyMatched = filterCachedDocumentsByFilter
                                    uid
                                    offlineFlt
                                    localCachedDocs

                                localSummaryOnly :: [CachedDocumentSummary]
                                localSummaryOnly =
                                    [ cs
                                    | (docId, cs) <- Map.toList (Map.difference ws.cache.cachedDocSummaries ws.cache.cachedDocLru.entries)
                                    , Set.member docId localPendingIds
                                    ]

                                localMetaMatched :: [DocumentSummary]
                                localMetaMatched = filterCachedSummariesByFilter
                                    uid
                                    offlineFlt
                                    localSummaryOnly

                                serverIds :: Set DocumentId
                                serverIds = Set.fromList (map (.id) res.documents)

                                mergedLocal :: Map DocumentId DocumentSummary
                                mergedLocal = Map.fromList
                                    [ (s.id, s)
                                    | s <- localMetaMatched <> localBodyMatched
                                    , not (Set.member s.id serverIds)
                                    ]

                                localMatches :: Map DocumentId SearchMatchInfo
                                localMatches = Map.filterWithKey
                                    (\ did _ -> not (Set.member did serverIds))
                                    (computeOfflineSearchMatches uid offlineFlt localCachedDocs)
                            in  (Map.elems mergedLocal, localMatches)

                    mergedSummaries :: [DocumentSummary]
                    mergedSummaries =
                        if null localPendingSummaries
                            then res.documents
                            else sortDocumentSummaries ws.list.filterState.sortOrder (localPendingSummaries <> res.documents)

                    mergedMatches :: Map DocumentId SearchMatchInfo
                    mergedMatches = Map.union res.searchMatches localPendingMatches
                in  ClientState
                        { device = dev
                            { networkStatus = NetworkOnline
                            , lastError     = nextError
                            }
                        , session = SessionWorkspace mode ws
                            { list     = ws.list
                                { documentSummaries      = mergedSummaries
                                , totalDocuments         = nonNegativeIntValue res.total + length localPendingSummaries
                                , documentsNextCursor    = res.nextCursor
                                , isLoadingDocuments     = False
                                , isLoadingMoreDocuments = False
                                }
                            , organize = ws.organize { savedSearch = ws.organize.savedSearch { listSearchMatches = mergedMatches } }
                            , cache    = ws.cache { isServingOfflineCache = False }
                            }
                        }
            Left err
                | isNetworkError err ->
                    let dev :: DeviceState
                        dev = state.device

                        uid :: UserId
                        uid = authModeUserId mode

                        cachedSummaries :: [DocumentSummary]
                        cachedSummaries = filterOfflineSummariesForState uid state

                        cachedMatches :: Map DocumentId SearchMatchInfo
                        cachedMatches = computeOfflineSearchMatchesForState uid state

                        cachedTagCounts :: Map Tag Int
                        cachedTagCounts = collectCachedTagCountsByStatus uid ws.list.filterState.status ws.cache.cachedDocSummaries

                        cachedTags :: [Tag]
                        cachedTags = collectCachedTagsByStatus uid ws.list.filterState.status ws.cache.cachedDocSummaries

                        cachedFolderRes :: FolderListResponse
                        cachedFolderRes = collectFolderListFromSummaries uid ws.list.filterState.status ws.cache.cachedDocSummaries

                        nextError :: Maybe Text
                        nextError = case dev.connectionStatus of
                            ConnError{} -> dev.lastError
                            _
                                | dev.networkStatus == NetworkOffline -> Nothing
                                | otherwise                           -> Just (formatApiClientError msgs err)
                    in  ClientState
                            { device = dev { lastError = nextError }
                            , session = SessionWorkspace mode ws
                                { list     = ws.list
                                    { documentSummaries      = cachedSummaries
                                    , totalDocuments         = length cachedSummaries
                                    , documentsNextCursor    = Nothing
                                    , isLoadingDocuments     = False
                                    , isLoadingMoreDocuments = False
                                    }
                                , organize = ws.organize
                                    { savedSearch          = ws.organize.savedSearch { listSearchMatches = cachedMatches }
                                    , availableTags        = cachedTags
                                    , availableTagCounts   = cachedTagCounts
                                    , availableFolders     = if null ws.organize.availableFolders then cachedFolderRes.folders else ws.organize.availableFolders
                                    , folderCountsResponse = if nonNegativeIntValue ws.organize.folderCountsResponse.totalCount == 0 && nonNegativeIntValue cachedFolderRes.totalCount > 0 then cachedFolderRes else ws.organize.folderCountsResponse
                                    }
                                , cache    = ws.cache { isServingOfflineCache = True }
                                }
                            }
                | otherwise ->
                    ClientState
                        { device = state.device { lastError = Just (formatApiClientError msgs err) }
                        , session = SessionWorkspace mode ws
                            { list = ws.list
                                { isLoadingDocuments     = False
                                , isLoadingMoreDocuments = False
                                }
                            }
                        }
    _ -> state

-- | 文書一覧の次ページ追加取得応答 (@MoreDocumentsLoaded@) を純粋に反映する。
-- 重複 ID を除外して追記したうえで現在のソート順（およびピン留め先頭優先）で再整列し、
-- ページ送り途中のオンライン新規作成・更新・ピン切替による並び順崩れを防止する。
applyMoreDocumentsResult ::
       UiMessages
    -> ReqSeq DocsListTag
    -> Either ApiClientError DocumentListResponse
    -> ClientState
    -> ClientState
applyMoreDocumentsResult msgs reqSeq result state = case state.session of
    SessionWorkspace mode ws
        | reqSeq /= ws.list.listRequestSeq -> state
        | otherwise -> case result of
            Right res ->
                let dev :: DeviceState
                    dev = state.device

                    existingIds :: Set DocumentId
                    existingIds = Set.fromList (map (.id) ws.list.documentSummaries)

                    appended :: [DocumentSummary]
                    appended = filter (\ item -> not (Set.member item.id existingIds)) res.documents

                    nextError :: Maybe Text
                    nextError = case dev.connectionStatus of
                        ConnError{} -> dev.lastError
                        _           -> Nothing

                    localCount :: Int
                    localCount = length (filter (isLocalDocumentId . (.id)) ws.list.documentSummaries)

                    mergedSummaries :: [DocumentSummary]
                    mergedSummaries =
                        sortDocumentSummaries ws.list.filterState.sortOrder (ws.list.documentSummaries <> appended)
                in  ClientState
                        { device = dev
                            { networkStatus = NetworkOnline
                            , lastError     = nextError
                            }
                        , session = SessionWorkspace mode ws
                            { list     = ws.list
                                { documentSummaries      = mergedSummaries
                                , totalDocuments         = nonNegativeIntValue res.total + localCount
                                , documentsNextCursor    = res.nextCursor
                                , isLoadingMoreDocuments = False
                                }
                            , organize = ws.organize
                                { savedSearch = ws.organize.savedSearch { listSearchMatches = Map.union res.searchMatches ws.organize.savedSearch.listSearchMatches }
                                }
                            , cache    = ws.cache { isServingOfflineCache = False }
                            }
                        }
            Left err ->
                ClientState
                    { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                    , session = SessionWorkspace mode ws { list = ws.list { isLoadingMoreDocuments = False } }
                    }
    _ -> state

-- | タグ一覧応答を反映する。失敗時は一覧表示を阻害しないよう既存タグ・件数を維持する。
applyTagsResult :: Either ApiClientError TagListResponse -> ClientState -> ClientState
applyTagsResult (Right res) = modifyWorkspace $ \ ws -> ws
    { organize = ws.organize
        { availableTags      = res.tags
        , availableTagCounts = Map.fromList [ (entry.tag, nonNegativeIntValue entry.count) | entry <- res.tagCounts ]
        }
    }
applyTagsResult (Left _) = id

-- | フォルダ一覧応答を反映する。失敗時は一覧表示を阻害しないよう既存フォルダおよび件数を維持する。
applyFoldersResult :: Either ApiClientError FolderListResponse -> ClientState -> ClientState
applyFoldersResult (Right res) = modifyWorkspace $ \ ws -> ws
    { organize = ws.organize
        { availableFolders     = res.folders
        , folderCountsResponse = res
        }
    }
applyFoldersResult (Left _) = id

-- | IndexedDB ドラフト一覧読み込み結果をクライアント状態へ純粋に反映する。
-- マルチユーザー分離を保証するため、現在認証済みユーザーと 'ownerId' が
-- 一致するドラフトのみを採用し、他ユーザーおよび所有者未記録のレガシードラフトは無視する。
applyDraftsLoaded :: UiMessages -> Either Text [StoredDraft] -> ClientState -> ClientState
applyDraftsLoaded _ (Left errMsg) state =
    modifyWorkspace (\ ws -> ws { drafts = ws.drafts { draftSyncState = DraftSyncFailed errMsg } }) state
applyDraftsLoaded msgs (Right drafts) state = case state.session of
    SessionWorkspace mode ws ->
        let uid :: UserId
            uid = authModeUserId mode

            ownedDrafts :: [StoredDraft]
            ownedDrafts = filterDraftsForOwner uid drafts

            loadedMap :: Map DocumentId StoredDraft
            loadedMap = Map.fromList [ (sd.docId, sd) | sd <- ownedDrafts ]

            mergedMap :: Map DocumentId StoredDraft
            mergedMap = Map.union ws.drafts.storedDrafts loadedMap

            baseState :: ClientState
            baseState = state { session = SessionWorkspace mode ws { drafts = ws.drafts { storedDrafts = mergedMap } } }
        in  case ws.editor.activeEditor of
                Just ed | not (isCurrentDocumentDirty state || isDraftDirty ed.selectedDoc ed.draft) ->
                    let doc :: Document
                        doc = ed.selectedDoc
                    in  case reconcileDocumentWithDraft doc (Map.lookup doc.id mergedMap) of
                            NoLocalDraft -> baseState
                            RedundantLocalDraft ->
                                modifyWorkspace (\ w -> w { drafts = w.drafts { storedDrafts = Map.delete doc.id mergedMap } }) baseState
                            RestoreLocalDraft sd ->
                                setAutoDismissNotice msgs.noticeDraftRestored
                                    $ syncAllDirtyFlags
                                    $ modifyWorkspaceWithDevice
                                        (\ d w ->
                                            ( d { editorSyncVersion = d.editorSyncVersion + 1 }
                                            , w
                                                { editor = w.editor
                                                    { activeEditor = fmap
                                                    (\ curEd -> curEd
                                                        { draft       = editorDraftFromStored sd
                                                        , editorStats = computeEditorStatsWithSavedCursor
                                                            uid
                                                            w.cursorState.cursorPositions
                                                            doc.id
                                                            (toText sd.body)
                                                        }
                                                    )
                                                    w.editor.activeEditor
                                                    }
                                                , drafts = w.drafts
                                                    { draftSyncState     = DraftSyncSaved sd.savedAt
                                                    , restoredDraftDocId = Just doc.id
                                                    , staleDraftPrompt   = Nothing
                                                    }
                                                }
                                            )
                                        )
                                        baseState
                            PromptStaleLocalDraft sd ->
                                modifyWorkspace (\ w -> w { drafts = w.drafts { staleDraftPrompt = Just sd } }) baseState
                _ -> baseState
    _ -> state

-- | IndexedDB ブリッジからの非同期退避イベントをクライアント状態へ反映する。
applyDraftStorageEvent :: DraftStorageEvent -> ClientState -> ClientState
applyDraftStorageEvent evt state = case state.session of
    SessionWorkspace mode ws -> case evt of
        DraftEvtSaved docId ts ->
            let nextStored :: Map DocumentId StoredDraft
                nextStored = Map.adjust (\ sd -> sd { savedAt = ts }) docId ws.drafts.storedDrafts

                isSelectedDirty :: Bool
                isSelectedDirty =
                    selectedDocId state == Just docId
                        && isCurrentDocumentDirty state
                        && ws.drafts.draftSyncState /= DraftSyncIdle
            in  state
                    { session = SessionWorkspace mode ws
                        { drafts = ws.drafts
                            { storedDrafts   = nextStored
                            , draftSyncState = if isSelectedDirty then DraftSyncSaved ts else ws.drafts.draftSyncState
                            }
                        }
                    }
        DraftEvtSaveFailed mDocId errMsg ->
            let matchesSelected :: Bool
                matchesSelected = case mDocId of
                    Nothing    -> isJust ws.editor.activeEditor
                    Just docId -> selectedDocId state == Just docId
            in  if matchesSelected
                    then state { session = SessionWorkspace mode ws { drafts = ws.drafts { draftSyncState = DraftSyncFailed errMsg } } }
                    else state
    _ -> state

-- | IndexedDB のオフラインキャッシュ・未同期保存キュー・競合退避レコードの読み込み結果を状態へ純粋に反映する。
-- マルチユーザー分離を保証するため、現在認証済みユーザーと 'ownerId' が一致するレコードのみを採用する。
applyOfflineStoreLoaded ::
       Either Text [CachedDocument]
    -> Either Text [PendingSyncSave]
    -> Either Text [SyncConflict]
    -> ClientState
    -> ClientState
applyOfflineStoreLoaded eCached ePending eConflicts state = case state.session of
    SessionWorkspace mode ws ->
        let uid :: UserId
            uid = authModeUserId mode

            loadedCached :: Map DocumentId CachedDocument
            loadedCached = case eCached of
                Left _   -> Map.empty
                Right xs -> Map.fromList [ (cd.document.id, cd) | cd <- xs, cd.ownerId == uid ]

            loadedPending :: Map DocumentId PendingSyncSave
            loadedPending = case ePending of
                Left _   -> Map.empty
                Right xs -> Map.fromList [ (ps.docId, ps) | ps <- xs, ps.ownerId == uid ]

            loadedConflicts :: Map DocumentId SyncConflict
            loadedConflicts = case eConflicts of
                Left _   -> Map.empty
                Right xs -> Map.fromList [ (sc.docId, sc) | sc <- xs, sc.ownerId == uid ]

            nextSummaries :: Map DocumentId CachedDocumentSummary
            nextSummaries = Map.union ws.cache.cachedDocSummaries (Map.map toCachedDocumentSummary loadedCached)

            useCachedFacets :: Bool
            useCachedFacets =
                ws.cache.isServingOfflineCache
                    || state.device.networkStatus == NetworkOffline
                    || isNothing (authModeSession mode)

            cachedTagCounts :: Map Tag Int
            cachedTagCounts = collectCachedTagCountsByStatus uid ws.list.filterState.status nextSummaries

            cachedTags :: [Tag]
            cachedTags = collectCachedTagsByStatus uid ws.list.filterState.status nextSummaries

            cachedFolderRes :: FolderListResponse
            cachedFolderRes = collectFolderListFromSummaries uid ws.list.filterState.status nextSummaries
        in  state
                { session = SessionWorkspace mode ws
                    { organize = ws.organize
                        { availableTags        = if useCachedFacets || null ws.organize.availableTags then cachedTags else ws.organize.availableTags
                        , availableTagCounts   = if useCachedFacets || Map.null ws.organize.availableTagCounts then cachedTagCounts else ws.organize.availableTagCounts
                        , availableFolders     = if useCachedFacets || null ws.organize.availableFolders then cachedFolderRes.folders else ws.organize.availableFolders
                        , folderCountsResponse = if useCachedFacets || nonNegativeIntValue ws.organize.folderCountsResponse.totalCount == 0 then cachedFolderRes else ws.organize.folderCountsResponse
                        }
                    , cache    = ws.cache
                        { cachedDocLru       = lruUnionMissing ws.cache.cachedDocLru loadedCached
                        , cachedDocSummaries = nextSummaries
                        }
                    , sync     = ws.sync
                        { pendingSaves  = mergeLoadedPendingSaves ws.sync.pendingSaves loadedPending
                        , syncConflicts = Map.union ws.sync.syncConflicts loadedConflicts
                        }
                    }
                }
    _ -> state

-- | 起動時の軽量キャッシュメタデータ・未同期保存キュー・競合退避レコードの読み込み結果を状態へ反映する。
-- 本文をメモリに展開しないため、32-bit Wasm 環境でも多数の大規模文書を安全に起動できる。
applyOfflineSummariesLoaded ::
       Either Text [CachedDocumentSummary]
    -> Either Text [PendingSyncSave]
    -> Either Text [SyncConflict]
    -> ClientState
    -> ClientState
applyOfflineSummariesLoaded eSummaries ePending eConflicts state = case state.session of
    SessionWorkspace mode ws ->
        let uid :: UserId
            uid = authModeUserId mode

            loadedSummaries :: Map DocumentId CachedDocumentSummary
            loadedSummaries = case eSummaries of
                Left _   -> Map.empty
                Right xs -> Map.fromList [ (cs.summary.id, cs) | cs <- xs, cs.ownerId == uid ]

            loadedPending :: Map DocumentId PendingSyncSave
            loadedPending = case ePending of
                Left _   -> Map.empty
                Right xs -> Map.fromList [ (ps.docId, ps) | ps <- xs, ps.ownerId == uid ]

            loadedConflicts :: Map DocumentId SyncConflict
            loadedConflicts = case eConflicts of
                Left _   -> Map.empty
                Right xs -> Map.fromList [ (sc.docId, sc) | sc <- xs, sc.ownerId == uid ]

            nextSummaries :: Map DocumentId CachedDocumentSummary
            nextSummaries = Map.union ws.cache.cachedDocSummaries loadedSummaries

            useCachedFacets :: Bool
            useCachedFacets =
                ws.cache.isServingOfflineCache
                    || state.device.networkStatus == NetworkOffline
                    || isNothing (authModeSession mode)

            cachedTagCounts :: Map Tag Int
            cachedTagCounts = collectCachedTagCountsByStatus uid ws.list.filterState.status nextSummaries

            cachedTags :: [Tag]
            cachedTags = collectCachedTagsByStatus uid ws.list.filterState.status nextSummaries

            cachedFolderRes :: FolderListResponse
            cachedFolderRes = collectFolderListFromSummaries uid ws.list.filterState.status nextSummaries
        in  state
                { session = SessionWorkspace mode ws
                    { organize = ws.organize
                        { availableTags        = if useCachedFacets || null ws.organize.availableTags then cachedTags else ws.organize.availableTags
                        , availableTagCounts   = if useCachedFacets || Map.null ws.organize.availableTagCounts then cachedTagCounts else ws.organize.availableTagCounts
                        , availableFolders     = if useCachedFacets || null ws.organize.availableFolders then cachedFolderRes.folders else ws.organize.availableFolders
                        , folderCountsResponse = if useCachedFacets || nonNegativeIntValue ws.organize.folderCountsResponse.totalCount == 0 then cachedFolderRes else ws.organize.folderCountsResponse
                        }
                    , cache    = ws.cache { cachedDocSummaries = nextSummaries }
                    , sync     = ws.sync
                        { pendingSaves  = mergeLoadedPendingSaves ws.sync.pendingSaves loadedPending
                        , syncConflicts = Map.union ws.sync.syncConflicts loadedConflicts
                        }
                    }
                }
    _ -> state

-- | ブラウザのオンライン / オフライン状態変化を状態へ純粋に反映する。
applyNetworkStatusChanged :: NetworkStatus -> ClientState -> ClientState
applyNetworkStatusChanged nextStatus = modifyDevice (\ d -> d { networkStatus = nextStatus })

-- | 保存済みカーソル位置・選択アンカーが存在する場合はそれを初期カーソル／選択範囲として反映した 'EditorStats' を算出する (M88 Phase 2)。
computeEditorStatsWithSavedCursor ::
       UserId
    -> Map DocumentId DocumentCursorPosition
    -> DocumentId
    -> Text
    -> EditorStats
computeEditorStatsWithSavedCursor uid cursorMap targetId bodyText =
    case Map.lookup targetId cursorMap of
        Just rawCp | rawCp.ownerId == uid ->
            let cp :: DocumentCursorPosition
                cp = clampCursorPositionToBody bodyText rawCp

                headOff :: Int
                headOff = cp.cursorOffset

                anchorOff :: Int
                anchorOff = fromMaybe headOff cp.continuity.selectionAnchor
            in  computeTextStatsWithSelection bodyText anchorOff headOff
        _ ->
            computeTextStats bodyText

-- | 単一文書取得応答を反映する。より新しい選択要求が発生済みの古い応答は無視する。
-- ローカル IndexedDB に未保存ドラフトが存在する場合は 'reconcileDocumentWithDraft' に従って復元または警告提示する。
applyDocumentLoaded ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyDocumentLoaded msgs reqId result state = case state.session of
    SessionWorkspace mode ws
        | ws.editor.openingDocumentId /= Just reqId -> state
        | otherwise ->
            let dev :: DeviceState
                dev = state.device
            in  case result of
                    Right doc ->
                        let nextRecent :: [DocumentId]
                            nextRecent =
                                if isTrashed doc
                                    then removeMruItem doc.id ws.tools.quickPalette.recentDocIds
                                    else recordMruItem maxRecentDocuments doc.id ws.tools.quickPalette.recentDocIds

                            isNarrow :: Bool
                            isNarrow = dev.isNarrowViewport || dev.isCompactViewport

                            resolveForFormat :: DocumentFormat -> (EditorViewMode, Bool, SearchPanelState)
                            resolveForFormat fmt =
                                let (vMode, splitSuppressed) =
                                        resolveDocumentViewMode dev.displaySettings isNarrow ws.cache.docViewModes doc.id fmt
                                    nextSearch :: SearchPanelState
                                    nextSearch =
                                        if vMode == ModePreview
                                            then ws.editor.searchPanel { showReplace = False }
                                            else ws.editor.searchPanel
                                in  (vMode, splitSuppressed, nextSearch)

                            baseOpened ::
                                   DocumentFormat
                                -> ActiveEditor
                                -> Map DocumentId StoredDraft
                                -> DraftSyncState
                                -> Maybe DocumentId
                                -> Maybe StoredDraft
                                -> ClientState
                            baseOpened fmt nextEd nextDrafts nextSync nextRestored nextStale =
                                let (nextMode, nextSplitSuppressed, nextSearch) = resolveForFormat fmt
                                in  ClientState
                                        { device = dev
                                            { routing = dev.routing
                                                { openingHistoryMode  = Nothing
                                                , openingFromDeepLink = False
                                                }
                                            , editorSyncVersion = dev.editorSyncVersion + 1
                                            , lastError         = Nothing
                                            }
                                        , session = SessionWorkspace mode ws
                                            { editor = ws.editor
                                                { openingDocumentId       = Nothing
                                                , autoOpeningDraftId      = Nothing
                                                , activeEditor            = Just nextEd
                                                , editorViewMode          = nextMode
                                                , splitFallbackSuppressed = nextSplitSuppressed
                                                , searchPanel             = nextSearch
                                                , mobilePane              = PaneEditor
                                                }
                                            , drafts = ws.drafts
                                                { storedDrafts       = nextDrafts
                                                , draftSyncState     = nextSync
                                                , restoredDraftDocId = nextRestored
                                                , staleDraftPrompt   = nextStale
                                                }
                                            , ui     = ws.ui
                                                { inspectorTab = if ws.ui.inspectorTab == Just InspectorDiagnostics then Nothing else ws.ui.inspectorTab
                                                }
                                            , tools  = ws.tools
                                                { quickPalette    = ws.tools.quickPalette
                                                { recentDocIds        = nextRecent
                                                , commandPaletteQuery = ""
                                                , paletteActiveIndex  = 0
                                                }
                                                , revisionHistory = resetRevisionHistory ws.tools.revisionHistory
                                                , extRuntime      = ws.tools.extRuntime
                                                { lintDiagnostics = []
                                                , lastLintCommand = Nothing
                                                }
                                                }
                                            }
                                        }
                                        & closeDiffBeforeSaveModal
                                        & closeModalIf (\ m -> m == ModalCommandPalette || m == ModalExport || m == ModalSettings SettingsTabExtensions || isExtParamPromptModal m)
                        in  let uid :: UserId
                                uid = authModeUserId mode

                                cleanDocEditor :: ActiveEditor
                                cleanDocEditor = mkActiveEditor
                                    doc
                                    (draftFromDocument doc)
                                    (computeEditorStatsWithSavedCursor uid ws.cursorState.cursorPositions doc.id (toText doc.body))
                            in  syncPreviewSearchStatus Nothing $ invalidateOutlineCache $ case reconcileDocumentWithDraft doc (Map.lookup doc.id ws.drafts.storedDrafts) of
                                    RestoreLocalDraft sd ->
                                        setAutoDismissNotice msgs.noticeDraftRestored
                                            $ syncAllDirtyFlags
                                            $ baseOpened
                                                sd.format
                                                (mkActiveEditor
                                                    doc
                                                    (editorDraftFromStored sd)
                                                    (computeEditorStatsWithSavedCursor uid ws.cursorState.cursorPositions doc.id (toText sd.body)))
                                                ws.drafts.storedDrafts
                                                (DraftSyncSaved sd.savedAt)
                                                (Just doc.id)
                                                Nothing
                                    PromptStaleLocalDraft sd ->
                                        clearAutoDismissNotice $ baseOpened
                                            doc.format
                                            cleanDocEditor
                                            ws.drafts.storedDrafts
                                            DraftSyncIdle
                                            Nothing
                                            (Just sd)
                                    RedundantLocalDraft ->
                                        clearAutoDismissNotice $ baseOpened
                                            doc.format
                                            cleanDocEditor
                                            (Map.delete doc.id ws.drafts.storedDrafts)
                                            DraftSyncIdle
                                            Nothing
                                            Nothing
                                    NoLocalDraft ->
                                        clearAutoDismissNotice $ baseOpened
                                            doc.format
                                            cleanDocEditor
                                            ws.drafts.storedDrafts
                                            DraftSyncIdle
                                            Nothing
                                            Nothing
                    Left err ->
                        let wasAutoOpen :: Bool
                            wasAutoOpen = ws.editor.autoOpeningDraftId == Just reqId

                            wasDeepLink :: Bool
                            wasDeepLink = dev.routing.openingFromDeepLink

                            mOrphan :: Maybe StoredDraft
                            mOrphan =
                                if isNotFoundError err
                                    then Map.lookup reqId ws.drafts.storedDrafts
                                    else Nothing

                            errMessage :: Text
                            errMessage
                                | wasDeepLink && isNotFoundError err = msgs.errDeepLinkUnavailable
                                | otherwise                          = formatApiClientError msgs err

                            nextRouting :: RoutingState
                            nextRouting = dev.routing
                                { openingHistoryMode  = Nothing
                                , openingFromDeepLink = False
                                }
                        in  case mOrphan of
                                Just sd -> ClientState
                                    { device = dev
                                        { routing   = nextRouting
                                        , lastError = if wasAutoOpen then Nothing else Just errMessage
                                        }
                                    , session = SessionWorkspace mode ws
                                        { organize = ws.organize { savedSearch = ws.organize.savedSearch { pendingSearchJump = Nothing } }
                                        , editor   = ws.editor
                                            { openingDocumentId  = Nothing
                                            , autoOpeningDraftId = Nothing
                                            , mobilePane         = PaneList
                                            }
                                        , drafts   = ws.drafts { orphanedDrafts = Map.insert reqId sd ws.drafts.orphanedDrafts }
                                        }
                                    }
                                Nothing -> ClientState
                                    { device = dev
                                        { routing   = nextRouting
                                        , lastError = Just errMessage
                                        }
                                    , session = SessionWorkspace mode ws
                                        { organize = ws.organize { savedSearch = ws.organize.savedSearch { pendingSearchJump = Nothing } }
                                        , editor   = ws.editor
                                            { openingDocumentId  = Nothing
                                            , autoOpeningDraftId = Nothing
                                            , mobilePane         = if wasAutoOpen || wasDeepLink then PaneList else ws.editor.mobilePane
                                            }
                                        }
                                    }
    _ -> state

-- | 文書新規作成応答をクライアント状態へ純粋に反映する。
applyDocumentCreated ::
       UiMessages
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyDocumentCreated _ (Right doc) state = case state.session of
    SessionWorkspace mode ws ->
        let summary :: DocumentSummary
            summary = toDocumentSummary doc

            remaining :: [DocumentSummary]
            remaining = filter (\ item -> item.id /= doc.id) ws.list.documentSummaries

            isNewDoc :: Bool
            isNewDoc = length remaining == length ws.list.documentSummaries

            nextTotal :: Int
            nextTotal =
                if isNewDoc
                    then ws.list.totalDocuments + 1
                    else ws.list.totalDocuments
        in  invalidateOutlineCache ClientState
                { device = state.device
                    { editorSyncVersion = state.device.editorSyncVersion + 1
                    , lastError         = Nothing
                    , statusNotice      = Nothing
                    }
                , session = SessionWorkspace mode ws
                    { list   = ws.list
                        { documentSummaries  = sortDocumentSummaries ws.list.filterState.sortOrder (summary : remaining)
                        , totalDocuments     = nextTotal
                        , isCreatingDocument = False
                        }
                    , editor = ws.editor
                        { openingDocumentId       = Nothing
                        , autoOpeningDraftId      = Nothing
                        , activeEditor            = Just (mkCleanActiveEditor doc)
                        , editorViewMode          = ModeEdit
                        , splitFallbackSuppressed = False
                        , mobilePane              = PaneEditor
                        }
                    , drafts = ws.drafts
                        { draftSyncState     = DraftSyncIdle
                        , restoredDraftDocId = Nothing
                        , staleDraftPrompt   = Nothing
                        }
                    , ui     = ws.ui
                        { inspectorTab = if ws.ui.inspectorTab == Just InspectorDiagnostics then Nothing else ws.ui.inspectorTab
                        }
                    , tools  = ws.tools
                        { quickPalette    = ws.tools.quickPalette
                        { recentDocIds        = recordMruItem maxRecentDocuments doc.id ws.tools.quickPalette.recentDocIds
                        , commandPaletteQuery = ""
                        }
                        , revisionHistory = resetRevisionHistory ws.tools.revisionHistory
                        , extRuntime      = ws.tools.extRuntime
                        { lintDiagnostics = []
                        , lastLintCommand = Nothing
                        }
                        }
                    }
                }
                & closeDiffBeforeSaveModal
                & closeModalIf (\ m -> m == ModalCommandPalette || m == ModalExport || m == ModalSettings SettingsTabExtensions || isExtParamPromptModal m)
    _ -> state
applyDocumentCreated msgs (Left err) state =
    modifyWorkspaceWithDevice
        (\ d ws ->
            ( d { lastError = Just (formatApiClientError msgs err) }
            , ws
                { list = ws.list
                    { isCreatingDocument           = False
                    , pendingListReloadAfterCreate = False
                    }
                }
            )
        )
        state

-- | 文書保存 (@PUT /api/documents/{id}@) の応答をクライアント状態へ反映する。
-- 保存通信中にユーザーが追記したフィールドは 'mergeDraftAfterSave' で保持し、
-- ゴミ箱タブ表示中の一覧へ稼働中文書が誤混入することも防ぐ。
applyDocumentSaved ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyDocumentSaved msgs savedId result state = case state.session of
    SessionWorkspace mode ws -> case ws.editor.activeSave of
        Just saveOp
            | saveOp.docId == savedId -> case result of
                Right doc ->
                    let sentDraft :: EditorDraft
                        sentDraft = saveOp.sentDraft

                        summary :: DocumentSummary
                        summary = toDocumentSummary doc

                        nextSummaries :: [DocumentSummary]
                        nextSummaries = case ws.list.filterState.status of
                            StatusTrashed -> ws.list.documentSummaries
                            _             ->
                                if any (\ item -> item.id == savedId || item.id == doc.id) ws.list.documentSummaries
                                    then sortDocumentSummaries ws.list.filterState.sortOrder (summary : filter (\ item -> item.id /= savedId && item.id /= doc.id) ws.list.documentSummaries)
                                    else ws.list.documentSummaries

                        isSameSelected :: Bool
                        isSameSelected =
                            selectedDocId state == Just savedId
                                || selectedDocId state == Just doc.id

                        nextDraft :: EditorDraft
                        nextDraft =
                            if isSameSelected
                                then mergeDraftAfterSave sentDraft (draftFromDocument doc) (activeDraftOrEmpty state)
                                else activeDraftOrEmpty state

                        stillDirty :: Bool
                        stillDirty = isSameSelected && isDraftDirty doc nextDraft

                        idChanged :: Bool
                        idChanged = savedId /= doc.id

                        nextStoredDrafts :: Map DocumentId StoredDraft
                        nextStoredDrafts =
                            let baseWithoutOld :: Map DocumentId StoredDraft
                                baseWithoutOld = Map.delete savedId ws.drafts.storedDrafts
                            in  if isSameSelected
                                    then
                                        if stillDirty
                                            then baseWithoutOld
                                            else Map.delete doc.id baseWithoutOld
                                    else case (idChanged, Map.lookup savedId ws.drafts.storedDrafts) of
                                        (True, Just oldDraft) ->
                                            let migrated :: StoredDraft
                                                migrated = StoredDraft
                                                    { docId         = doc.id
                                                    , ownerId       = oldDraft.ownerId
                                                    , titleInput    = oldDraft.titleInput
                                                    , body          = oldDraft.body
                                                    , format        = oldDraft.format
                                                    , folderInput   = oldDraft.folderInput
                                                    , tagsInput     = oldDraft.tagsInput
                                                    , baseUpdatedAt = doc.updatedAt
                                                    , savedAt       = oldDraft.savedAt
                                                    }
                                            in  Map.insert doc.id migrated baseWithoutOld
                                        _ -> Map.delete doc.id baseWithoutOld

                        nextDraftSyncState :: DraftSyncState
                        nextDraftSyncState
                            | not isSameSelected = ws.drafts.draftSyncState
                            | stillDirty         = DraftSyncPending
                            | otherwise          = DraftSyncIdle

                        nextRestoredDocId :: Maybe DocumentId
                        nextRestoredDocId
                            | not isSameSelected = ws.drafts.restoredDraftDocId
                            | stillDirty         =
                                if idChanged && ws.drafts.restoredDraftDocId == Just savedId
                                    then Just doc.id
                                    else ws.drafts.restoredDraftDocId
                            | otherwise          = Nothing

                        nextStalePrompt :: Maybe StoredDraft
                        nextStalePrompt =
                            if isSameSelected then Nothing else ws.drafts.staleDraftPrompt
                    in  (if isSameSelected then syncDirtyFlagsKeepPending else id) ClientState
                            { device = state.device
                                { connectionStatus = ConnOnline
                                , networkStatus    = NetworkOnline
                                , lastError        = Nothing
                                }
                            , session = SessionWorkspace mode ws
                                { list   = ws.list { documentSummaries = nextSummaries }
                                , editor = ws.editor
                                    { activeSave   = Nothing
                                    , activeEditor = if isSameSelected
                                    then fmap (\ ed -> ed { selectedDoc = doc, draft = nextDraft }) ws.editor.activeEditor
                                    else ws.editor.activeEditor
                                    }
                                , drafts = ws.drafts
                                    { storedDrafts       = nextStoredDrafts
                                    , draftSyncState     = nextDraftSyncState
                                    , restoredDraftDocId = nextRestoredDocId
                                    , staleDraftPrompt   = nextStalePrompt
                                    }
                                }
                            }
                            & (if isSameSelected then closeDiffBeforeSaveModal else id)
                            & setAutoDismissNotice msgs.noticeSaved
                Left err ->
                    ClientState
                        { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                        , session = SessionWorkspace mode ws { editor = ws.editor { activeSave = Nothing } }
                        }
        _ -> state
    _ -> state

-- | ピン留め状態のみを置き換えた新しい 'Document' を返す (ゴミ箱内文書は変更しない)。
setDocPinned :: Bool -> Document -> Document
setDocPinned nextPinned = withDocumentSummary (setSummaryPinned nextPinned)

-- | ピン留め状態のみを置き換えた新しい 'DocumentSummary' を返す (ゴミ箱内文書は変更しない)。
setSummaryPinned :: Bool -> DocumentSummary -> DocumentSummary
setSummaryPinned nextPinned summary = case summary.lifecycle of
    DocActive _  -> summary { lifecycle = DocActive nextPinned }
    DocTrashed _ -> summary

-- | 指定文書のピン留め状態を一覧・選択文書・キャッシュへ一貫反映し、現在のソート順（ピン優先）で再整列する。
-- 編集中ドラフトやダーティ状態は一切変更しない。
applyPinFlagToState :: DocumentId -> Bool -> ClientState -> ClientState
applyPinFlagToState targetId nextPinned = modifyWorkspace $ \ ws ->
    let nextSummaries :: [DocumentSummary]
        nextSummaries =
            if any (\ item -> item.id == targetId) ws.list.documentSummaries
                then sortDocumentSummaries ws.list.filterState.sortOrder
                    (map (\ item -> if item.id == targetId then setSummaryPinned nextPinned item else item) ws.list.documentSummaries)
                else ws.list.documentSummaries

        nextEditor :: Maybe ActiveEditor
        nextEditor = case ws.editor.activeEditor of
            Just ed | ed.selectedDoc.id == targetId ->
                Just ed { selectedDoc = setDocPinned nextPinned ed.selectedDoc }
            other -> other

        nextCachedDocs :: LruCache DocumentId CachedDocument
        nextCachedDocs = lruAdjust (\ cd -> cd { document = setDocPinned nextPinned cd.document }) targetId ws.cache.cachedDocLru

        nextCachedSummaries :: Map DocumentId CachedDocumentSummary
        nextCachedSummaries = Map.adjust (\ cs -> CachedDocumentSummary cs.ownerId (setSummaryPinned nextPinned cs.summary) cs.cachedAt) targetId ws.cache.cachedDocSummaries
    in  ws
        { list   = ws.list { documentSummaries = nextSummaries }
        , editor = ws.editor { activeEditor = nextEditor }
        , cache  = ws.cache
            { cachedDocLru       = nextCachedDocs
            , cachedDocSummaries = nextCachedSummaries
            }
        }

-- | 軽量ピン留め切替 (@PUT /api/documents/{id}/pin@) の応答をクライアント状態へ反映する。
-- 編集中のドラフトやリビジョン番号・@updated_at@ を壊さず一覧をピン留め優先で即座に再整列する。
applyDocumentPinned ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError DocumentSummary
    -> ClientState
    -> ClientState
applyDocumentPinned msgs targetId result state = case result of
    Right updatedSummary ->
        let nextPin :: Bool
            nextPin = updatedSummary.isPinned

            noticeMsg :: Text
            noticeMsg =
                if nextPin
                    then msgs.organizeUi.noticeDocumentPinned
                    else msgs.organizeUi.noticeDocumentUnpinned

            -- サーバ側ピン留めが確定したため、同文書の未同期編集キューに残っていた旧ピン指定をクリアして巻き戻りを防ぐ
            updatePending :: Map DocumentId PendingSyncSave -> Map DocumentId PendingSyncSave
            updatePending = Map.adjust
                (\ ps -> PendingSyncSave
                    { docId         = ps.docId
                    , ownerId       = ps.ownerId
                    , title         = ps.title
                    , body          = ps.body
                    , format        = ps.format
                    , folder        = ps.folder
                    , tags          = ps.tags
                    , isPinned      = Nothing
                    , baseRevision  = ps.baseRevision
                    , baseUpdatedAt = ps.baseUpdatedAt
                    , baseMetadata  = fmap (\ bm -> BaseMetadataSnapshot bm.folder bm.tags (Just nextPin)) ps.baseMetadata
                    , isLocalCreate = ps.isLocalCreate
                    , queuedAt      = ps.queuedAt
                    , revisionNote  = ps.revisionNote
                    , snapshotLabel = ps.snapshotLabel
                    }
                )
                targetId

            updated :: ClientState
            updated = modifyWorkspaceWithDevice
                (\ d ws ->
                    ( d
                        { connectionStatus = ConnOnline
                        , networkStatus    = NetworkOnline
                        , lastError        = Nothing
                        }
                    , ws
                        { organize = ws.organize { pinningDocIds = Set.delete targetId ws.organize.pinningDocIds }
                        , sync     = ws.sync { pendingSaves = updatePending ws.sync.pendingSaves }
                        }
                    )
                )
                (applyPinFlagToState targetId nextPin state)
        in  setAutoDismissNotice noticeMsg updated
    Left err ->
        modifyWorkspaceWithDevice
            (\ d ws ->
                ( d { lastError = Just (formatApiClientError msgs err) }
                , ws { organize = ws.organize { pinningDocIds = Set.delete targetId ws.organize.pinningDocIds } }
                )
            )
            state

-- | 論理削除 (ゴミ箱移動) の応答をクライアント状態へ反映する。
applyDocumentSoftDeleted ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyDocumentSoftDeleted msgs targetId result state = case state.session of
    SessionWorkspace mode ws -> case result of
        Right doc ->
            let remaining :: [DocumentSummary]
                remaining = filter (\ item -> item.id /= targetId) ws.list.documentSummaries

                nextSummaries :: [DocumentSummary]
                nextSummaries = case ws.list.filterState.status of
                    StatusActive  -> remaining
                    StatusTrashed -> sortDocumentSummaries ws.list.filterState.sortOrder (toDocumentSummary doc : remaining)
                    StatusAll     -> sortDocumentSummaries ws.list.filterState.sortOrder (toDocumentSummary doc : remaining)

                removedCount :: Int
                removedCount = length ws.list.documentSummaries - length remaining

                nextTotal :: Int
                nextTotal = case ws.list.filterState.status of
                    StatusActive -> max 0 (ws.list.totalDocuments - removedCount)
                    _            -> ws.list.totalDocuments

                wasSelected :: Bool
                wasSelected = selectedDocId state == Just targetId
            in  ClientState
                    { device  = state.device { lastError = Nothing }
                    , session = SessionWorkspace mode ws
                        { list   = ws.list
                            { documentSummaries = nextSummaries
                            , totalDocuments    = nextTotal
                            }
                        , editor = ws.editor
                            { mutatingDocumentId = Nothing
                            , activeEditor       = if wasSelected then Nothing else ws.editor.activeEditor
                            , searchPanel        = if wasSelected then emptySearchPanelState else ws.editor.searchPanel
                            , mobilePane         = if wasSelected then PaneList else ws.editor.mobilePane
                            }
                        , drafts = ws.drafts
                            { storedDrafts       = Map.delete targetId ws.drafts.storedDrafts
                            , draftSyncState     = if wasSelected then DraftSyncIdle else ws.drafts.draftSyncState
                            , restoredDraftDocId = if wasSelected then Nothing else ws.drafts.restoredDraftDocId
                            , staleDraftPrompt   = if wasSelected then Nothing else ws.drafts.staleDraftPrompt
                            }
                        , ui     = ws.ui { inspectorTab = if wasSelected then Nothing else ws.ui.inspectorTab }
                        , tools  = ws.tools
                            { quickPalette    = ws.tools.quickPalette { recentDocIds = removeMruItem targetId ws.tools.quickPalette.recentDocIds }
                            , revisionHistory = if wasSelected then resetRevisionHistory ws.tools.revisionHistory else ws.tools.revisionHistory
                            , extRuntime      = ws.tools.extRuntime
                            { lintDiagnostics = if wasSelected then [] else ws.tools.extRuntime.lintDiagnostics
                            }
                            }
                        }
                    }
                    & (if wasSelected then closeDiffBeforeSaveModal . closeModalIf (\ m -> m == ModalSettings SettingsTabExtensions || m == ModalExport || isExtParamPromptModal m) else id)
                    & setAutoDismissNotice msgs.noticeMovedToTrash
        Left err ->
            ClientState
                { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                , session = SessionWorkspace mode ws { editor = ws.editor { mutatingDocumentId = Nothing } }
                }
    _ -> state

-- | ゴミ箱からの復元応答をクライアント状態へ反映する。
applyDocumentRestored ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyDocumentRestored msgs targetId result state = case state.session of
    SessionWorkspace mode ws -> case result of
        Right doc ->
            let remaining :: [DocumentSummary]
                remaining = filter (\ item -> item.id /= targetId) ws.list.documentSummaries

                nextSummaries :: [DocumentSummary]
                nextSummaries = case ws.list.filterState.status of
                    StatusTrashed -> remaining
                    StatusActive  -> sortDocumentSummaries ws.list.filterState.sortOrder (toDocumentSummary doc : remaining)
                    StatusAll     -> sortDocumentSummaries ws.list.filterState.sortOrder (toDocumentSummary doc : remaining)

                removedCount :: Int
                removedCount = length ws.list.documentSummaries - length remaining

                nextTotal :: Int
                nextTotal = case ws.list.filterState.status of
                    StatusTrashed -> max 0 (ws.list.totalDocuments - removedCount)
                    _             -> ws.list.totalDocuments

                wasSelected :: Bool
                wasSelected = selectedDocId state == Just targetId
            in  (if wasSelected then clearDirtyFlags else id) ClientState
                    { device = state.device
                        { editorSyncVersion = if wasSelected then state.device.editorSyncVersion + 1 else state.device.editorSyncVersion
                        , lastError         = Nothing
                        }
                    , session = SessionWorkspace mode ws
                        { list   = ws.list
                            { documentSummaries = nextSummaries
                            , totalDocuments    = nextTotal
                            }
                        , editor = ws.editor
                            { mutatingDocumentId = Nothing
                            , activeEditor       = if wasSelected
                            then fmap (\ ed -> ed { selectedDoc = doc, draft = draftFromDocument doc }) ws.editor.activeEditor
                            else ws.editor.activeEditor
                            }
                        }
                    }
                    & setAutoDismissNotice msgs.noticeRestored
        Left err ->
            ClientState
                { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                , session = SessionWorkspace mode ws { editor = ws.editor { mutatingDocumentId = Nothing } }
                }
    _ -> state

-- | 完全削除応答をクライアント状態へ反映する。
applyDocumentPermanentlyDeleted ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError ()
    -> ClientState
    -> ClientState
applyDocumentPermanentlyDeleted msgs targetId result state = case state.session of
    SessionWorkspace mode ws -> case result of
        Right () ->
            let remaining :: [DocumentSummary]
                remaining = filter (\ item -> item.id /= targetId) ws.list.documentSummaries

                removedCount :: Int
                removedCount = length ws.list.documentSummaries - length remaining

                wasSelected :: Bool
                wasSelected = selectedDocId state == Just targetId
            in  clearConfirmIf (\ d -> d == DlgPermanentDelete targetId) ClientState
                    { device  = state.device { lastError = Nothing }
                    , session = SessionWorkspace mode ws
                        { list   = ws.list
                            { documentSummaries = remaining
                            , totalDocuments    = max 0 (ws.list.totalDocuments - removedCount)
                            }
                        , editor = ws.editor
                            { mutatingDocumentId = Nothing
                            , activeEditor       = if wasSelected then Nothing else ws.editor.activeEditor
                            , searchPanel        = if wasSelected then emptySearchPanelState else ws.editor.searchPanel
                            , mobilePane         = if wasSelected then PaneList else ws.editor.mobilePane
                            }
                        , drafts = ws.drafts
                            { storedDrafts       = Map.delete targetId ws.drafts.storedDrafts
                            , draftSyncState     = if wasSelected then DraftSyncIdle else ws.drafts.draftSyncState
                            , restoredDraftDocId = if wasSelected then Nothing else ws.drafts.restoredDraftDocId
                            , staleDraftPrompt   = if wasSelected then Nothing else ws.drafts.staleDraftPrompt
                            }
                        , ui     = ws.ui { inspectorTab = if wasSelected then Nothing else ws.ui.inspectorTab }
                        , tools  = ws.tools
                            { quickPalette    = ws.tools.quickPalette { recentDocIds = removeMruItem targetId ws.tools.quickPalette.recentDocIds }
                            , revisionHistory = if wasSelected then resetRevisionHistory ws.tools.revisionHistory else ws.tools.revisionHistory
                            }
                        }
                    }
                    & (if wasSelected then closeDiffBeforeSaveModal . closeModalIf (\ m -> m == ModalSettings SettingsTabExtensions || m == ModalExport || isExtParamPromptModal m) else id)
                    & setAutoDismissNotice msgs.noticePermanentlyDeleted
        Left err ->
            clearConfirmIf (\ d -> d == DlgPermanentDelete targetId) ClientState
                { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                , session = SessionWorkspace mode ws { editor = ws.editor { mutatingDocumentId = Nothing } }
                }
    _ -> state

-- | エディタから届いた本文イベントの送信元 (@docId@, @syncVersion@) が現在の選択文書と整合するか検証する。
-- @Nothing@ のフィールドは検証を省略し、指定がある場合のみ厳密一致を要求する。
matchesEditorOrigin :: Document -> ClientState -> Maybe Text -> Maybe Int -> Bool
matchesEditorOrigin doc state mDocId mSyncVer =
    let docMatches :: Bool
        docMatches = case mDocId of
            Nothing  -> True
            Just did -> did == toText doc.id

        verMatches :: Bool
        verMatches = case mSyncVer of
            Nothing  -> True
            Just ver -> ver == state.device.editorSyncVersion
    in  docMatches && verMatches

-- | CodeMirror 6 から受信したイベントを状態へ純粋に反映する (保存ショートカット実行は MVU 側で処理)。
applyEditorEvent :: EditorEvent -> ClientState -> ClientState
applyEditorEvent evt state = case evt of
    EvtBodyDirty stats mDocId mSyncVer ->
        case workspaceMaybe state >>= (.editor.activeEditor) of
            Just ed
                | not (isTrashed ed.selectedDoc) && matchesEditorOrigin ed.selectedDoc state mDocId mSyncVer ->
                    clearAutoDismissNotice $ mapActiveEditor
                        (\ curEd -> curEd
                            { hasPendingEditorBody = True
                            , editorStats          = stats
                            }
                        )
                        state
            _ ->
                state
    EvtBodyChanged nextBodyText stats mDocId mSyncVer ->
        case workspaceMaybe state >>= (.editor.activeEditor) of
            Just ed
                | not (isTrashed ed.selectedDoc) && matchesEditorOrigin ed.selectedDoc state mDocId mSyncVer ->
                    let nextBody :: DocumentBody
                        nextBody = DocumentBody nextBodyText
                        bodyChanged :: Bool
                        bodyChanged = nextBody /= ed.draft.body
                    in  clearAutoDismissNotice
                            $ syncBodyDirtyFlag
                            $ modifyWorkspace
                                (\ ws -> ws
                                    { editor = ws.editor
                                        { activeEditor = fmap
                                        (\ curEd -> curEd
                                            { draft       = setDraftBody nextBody curEd.draft
                                            , editorStats = stats
                                            }
                                        )
                                        ws.editor.activeEditor
                                        }
                                    , tools  = ws.tools
                                        { extRuntime = ws.tools.extRuntime
                                        { lintDiagnostics = if bodyChanged then [] else ws.tools.extRuntime.lintDiagnostics
                                        }
                                        }
                                    }
                                )
                                state
            _ ->
                state
    EvtCursorMoved stats ->
        mapActiveEditor (\ ed -> ed { editorStats = stats }) state
    EvtCursorPositionChanged{} ->
        state
    EvtOpenSearch showRep mInitQuery ->
        syncPreviewSearchStatus Nothing $ modifyWorkspace
            (\ ws ->
                let isEditable :: Bool
                    isEditable = maybe False (\ ed -> not (isTrashed ed.selectedDoc)) ws.editor.activeEditor && ws.editor.editorViewMode /= ModePreview
                    nextQuery :: Text
                    nextQuery = case mInitQuery of
                        Just q | not (Txt.null q) -> q
                        _                         -> ws.editor.searchPanel.query
                in  ws
                    { editor = ws.editor
                        { searchPanel = ws.editor.searchPanel
                            { isOpen      = True
                            , showReplace = isEditable && (showRep || ws.editor.searchPanel.showReplace)
                            , query       = nextQuery
                            }
                        }
                    }
            )
            state
    EvtCloseSearch ->
        modifyWorkspace (\ ws -> ws { editor = ws.editor { searchPanel = ws.editor.searchPanel { isOpen = False } } }) state
    EvtPreviewFindStep{} ->
        state
    EvtSearchStatus status ->
        modifyWorkspace (\ ws -> ws { editor = ws.editor { searchPanel = setSearchStatus status ws.editor.searchPanel } }) state
    EvtHistoryState undoable redoable ->
        mapActiveEditor (\ ed -> ed { canUndo = undoable, canRedo = redoable }) state
    EvtPaletteKeyNav{} ->
        state
    EvtSplitRatioChanged{} ->
        state
    EvtRunExtensionShortcut{} ->
        state
    EvtShortcutKeyRecorded{} ->
        state
    EvtShortcutRecordCancelled ->
        state
    EvtShortcutRecordUnsupported{} ->
        state
    EvtMacroPlaySlotShortcut{} ->
        state
    EvtBuiltinShortcut{} ->
        state
    EvtHardwareKeyboardDetected ->
        modifyDevice (\ d -> d { hasExternalKeyboard = True }) state
    EvtMacroRecordingStateChanged{} ->
        state
    EvtMacroRecorded{} ->
        state
    EvtMacroReplayNeedExtension{} ->
        state
    EvtMacroReplayFinished{} ->
        state
    EvtEscapePressed{} ->
        state
    EvtCloseWatcherTriggered ->
        state
    EvtMergeShortcut{} ->
        state
