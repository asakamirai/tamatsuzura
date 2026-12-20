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
    , setSummaryPinned
    , applyPinFlagToState
    , applyDocumentPinned
    , applyDocumentSoftDeleted
    , applyDocumentRestored
    , applyDocumentPermanentlyDeleted
    , matchesEditorOrigin
    , applyEditorEvent
    ) where

import           Data.Function                    ((&))
import           Data.Map.Strict                  (Map)
import qualified Data.Map.Strict                  as Map
import           Data.Maybe                       (isJust, isNothing)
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
    , computeTextStats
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
    , NetworkStatus(..)
    , OfflineDocumentFilter
    , PendingSyncSave(..)
    , SyncConflict(..)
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
    , normalizeViewMode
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
    , DocumentSortOrder(..)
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
        | reqSeq /= ws.listRequestSeq -> state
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
                    (localPendingSummaries, localPendingMatches) = case ws.filterState.status of
                        StatusTrashed -> ([], Map.empty)
                        _ ->
                            let localPendingIds :: Set DocumentId
                                localPendingIds = Set.filter isLocalDocumentId (Map.keysSet ws.pendingSaves)

                                localCachedDocs :: [CachedDocument]
                                localCachedDocs =
                                    [ cd
                                    | (docId, cd) <- lruToList ws.cachedDocLru
                                    , Set.member docId localPendingIds
                                    ]

                                offlineFlt :: OfflineDocumentFilter
                                offlineFlt = filterStateToOfflineFilter ws.filterState

                                localBodyMatched :: [DocumentSummary]
                                localBodyMatched = filterCachedDocumentsByFilter
                                    uid
                                    offlineFlt
                                    localCachedDocs

                                localSummaryOnly :: [CachedDocumentSummary]
                                localSummaryOnly =
                                    [ cs
                                    | (docId, cs) <- Map.toList (Map.difference ws.cachedDocSummaries ws.cachedDocLru.entries)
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
                            else sortDocumentSummaries ws.filterState.sortOrder (localPendingSummaries <> res.documents)

                    mergedMatches :: Map DocumentId SearchMatchInfo
                    mergedMatches = Map.union res.searchMatches localPendingMatches
                in  ClientState
                        { device = dev
                            { networkStatus = NetworkOnline
                            , lastError     = nextError
                            }
                        , session = SessionWorkspace mode ws
                            { documentSummaries      = mergedSummaries
                            , savedSearch            = ws.savedSearch { listSearchMatches = mergedMatches }
                            , totalDocuments         = nonNegativeIntValue res.total + length localPendingSummaries
                            , serverListOffset       = length res.documents
                            , isLoadingDocuments     = False
                            , isLoadingMoreDocuments = False
                            , isServingOfflineCache  = False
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
                        cachedTagCounts = collectCachedTagCountsByStatus uid ws.filterState.status ws.cachedDocSummaries

                        cachedTags :: [Tag]
                        cachedTags = collectCachedTagsByStatus uid ws.filterState.status ws.cachedDocSummaries

                        cachedFolderRes :: FolderListResponse
                        cachedFolderRes = collectFolderListFromSummaries uid ws.filterState.status ws.cachedDocSummaries

                        nextError :: Maybe Text
                        nextError = case dev.connectionStatus of
                            ConnError{} -> dev.lastError
                            _
                                | dev.networkStatus == NetworkOffline -> Nothing
                                | otherwise                           -> Just (formatApiClientError msgs err)
                    in  ClientState
                            { device = dev { lastError = nextError }
                            , session = SessionWorkspace mode ws
                                { documentSummaries      = cachedSummaries
                                , savedSearch            = ws.savedSearch { listSearchMatches = cachedMatches }
                                , totalDocuments         = length cachedSummaries
                                , serverListOffset       = 0
                                , availableTags          = cachedTags
                                , availableTagCounts     = cachedTagCounts
                                , availableFolders       = if null ws.availableFolders then cachedFolderRes.folders else ws.availableFolders
                                , folderCountsResponse   = if nonNegativeIntValue ws.folderCountsResponse.totalCount == 0 && nonNegativeIntValue cachedFolderRes.totalCount > 0 then cachedFolderRes else ws.folderCountsResponse
                                , isLoadingDocuments     = False
                                , isLoadingMoreDocuments = False
                                , isServingOfflineCache  = True
                                }
                            }
                | otherwise ->
                    ClientState
                        { device = state.device { lastError = Just (formatApiClientError msgs err) }
                        , session = SessionWorkspace mode ws
                            { isLoadingDocuments     = False
                            , isLoadingMoreDocuments = False
                            }
                        }
    _ -> state

-- | 文書一覧の次ページ追加取得応答 (@MoreDocumentsLoaded@) を純粋に反映する。
-- 重複 ID を除外しつつ既存一覧の末尾へ追記し、総件数を最新値へ更新する。
applyMoreDocumentsResult ::
       UiMessages
    -> ReqSeq DocsListTag
    -> Int
    -> Either ApiClientError DocumentListResponse
    -> ClientState
    -> ClientState
applyMoreDocumentsResult msgs reqSeq sentOffset result state = case state.session of
    SessionWorkspace mode ws
        | reqSeq /= ws.listRequestSeq -> state
        | otherwise -> case result of
            Right res ->
                let dev :: DeviceState
                    dev = state.device

                    existingIds :: Set DocumentId
                    existingIds = Set.fromList (map (.id) ws.documentSummaries)

                    appended :: [DocumentSummary]
                    appended = filter (\ item -> not (Set.member item.id existingIds)) res.documents

                    nextError :: Maybe Text
                    nextError = case dev.connectionStatus of
                        ConnError{} -> dev.lastError
                        _           -> Nothing

                    localCount :: Int
                    localCount = length (filter (isLocalDocumentId . (.id)) ws.documentSummaries)

                    nextServerOffset :: Int
                    nextServerOffset =
                        if null res.documents
                            then nonNegativeIntValue res.total
                            else sentOffset + length res.documents
                in  ClientState
                        { device = dev
                            { networkStatus = NetworkOnline
                            , lastError     = nextError
                            }
                        , session = SessionWorkspace mode ws
                            { documentSummaries      = sortDocumentSummaries ws.filterState.sortOrder (ws.documentSummaries <> appended)
                            , savedSearch            = ws.savedSearch { listSearchMatches = Map.union res.searchMatches ws.savedSearch.listSearchMatches }
                            , totalDocuments         = nonNegativeIntValue res.total + localCount
                            , serverListOffset       = nextServerOffset
                            , isLoadingMoreDocuments = False
                            , isServingOfflineCache  = False
                            }
                        }
            Left err ->
                ClientState
                    { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                    , session = SessionWorkspace mode ws { isLoadingMoreDocuments = False }
                    }
    _ -> state

-- | タグ一覧応答を反映する。失敗時は一覧表示を阻害しないよう既存タグ・件数を維持する。
applyTagsResult :: Either ApiClientError TagListResponse -> ClientState -> ClientState
applyTagsResult (Right res) = modifyWorkspace $ \ ws -> ws
    { availableTags      = res.tags
    , availableTagCounts = Map.fromList [ (entry.tag, nonNegativeIntValue entry.count) | entry <- res.tagCounts ]
    }
applyTagsResult (Left _) = id

-- | フォルダ一覧応答を反映する。失敗時は一覧表示を阻害しないよう既存フォルダおよび件数を維持する。
applyFoldersResult :: Either ApiClientError FolderListResponse -> ClientState -> ClientState
applyFoldersResult (Right res) = modifyWorkspace $ \ ws -> ws
    { availableFolders     = res.folders
    , folderCountsResponse = res
    }
applyFoldersResult (Left _) = id

-- | IndexedDB ドラフト一覧読み込み結果をクライアント状態へ純粋に反映する。
-- マルチユーザー分離を保証するため、現在認証済みユーザーと 'ownerId' が
-- 一致するドラフトのみを採用し、他ユーザーおよび所有者未記録のレガシードラフトは無視する。
applyDraftsLoaded :: UiMessages -> Either Text [StoredDraft] -> ClientState -> ClientState
applyDraftsLoaded _ (Left errMsg) state =
    modifyWorkspace (\ ws -> ws { draftSyncState = DraftSyncFailed errMsg }) state
applyDraftsLoaded msgs (Right drafts) state = case state.session of
    SessionWorkspace mode ws ->
        let uid :: UserId
            uid = authModeUserId mode

            ownedDrafts :: [StoredDraft]
            ownedDrafts = filterDraftsForOwner uid drafts

            loadedMap :: Map DocumentId StoredDraft
            loadedMap = Map.fromList [ (sd.docId, sd) | sd <- ownedDrafts ]

            mergedMap :: Map DocumentId StoredDraft
            mergedMap = Map.union ws.storedDrafts loadedMap

            baseState :: ClientState
            baseState = state { session = SessionWorkspace mode ws { storedDrafts = mergedMap } }
        in  case ws.activeEditor of
                Just ed | not (isCurrentDocumentDirty state || isDraftDirty ed.selectedDoc ed.draft) ->
                    let doc :: Document
                        doc = ed.selectedDoc
                    in  case reconcileDocumentWithDraft doc (Map.lookup doc.id mergedMap) of
                            NoLocalDraft -> baseState
                            RedundantLocalDraft ->
                                modifyWorkspace (\ w -> w { storedDrafts = Map.delete doc.id mergedMap }) baseState
                            RestoreLocalDraft sd ->
                                setAutoDismissNotice msgs.noticeDraftRestored
                                    $ syncAllDirtyFlags
                                    $ modifyWorkspaceWithDevice
                                        (\ d w ->
                                            ( d { editorSyncVersion = d.editorSyncVersion + 1 }
                                            , w
                                                { activeEditor = fmap
                                                    (\ curEd -> curEd
                                                        { draft       = editorDraftFromStored sd
                                                        , editorStats = computeTextStats (toText sd.body)
                                                        }
                                                    )
                                                    w.activeEditor
                                                , editorViewMode          = normalizeViewMode sd.format w.editorViewMode
                                                , splitFallbackSuppressed = w.splitFallbackSuppressed
                                                , draftSyncState          = DraftSyncSaved sd.savedAt
                                                , restoredDraftDocId      = Just doc.id
                                                , staleDraftPrompt        = Nothing
                                                }
                                            )
                                        )
                                        baseState
                            PromptStaleLocalDraft sd ->
                                modifyWorkspace (\ w -> w { staleDraftPrompt = Just sd }) baseState
                _ -> baseState
    _ -> state

-- | IndexedDB ブリッジからの非同期退避イベントをクライアント状態へ反映する。
applyDraftStorageEvent :: DraftStorageEvent -> ClientState -> ClientState
applyDraftStorageEvent evt state = case state.session of
    SessionWorkspace mode ws -> case evt of
        DraftEvtSaved docId ts ->
            let nextStored :: Map DocumentId StoredDraft
                nextStored = Map.adjust (\ sd -> sd { savedAt = ts }) docId ws.storedDrafts

                isSelectedDirty :: Bool
                isSelectedDirty =
                    selectedDocId state == Just docId
                        && isCurrentDocumentDirty state
                        && ws.draftSyncState /= DraftSyncIdle
            in  state
                    { session = SessionWorkspace mode ws
                        { storedDrafts   = nextStored
                        , draftSyncState = if isSelectedDirty then DraftSyncSaved ts else ws.draftSyncState
                        }
                    }
        DraftEvtSaveFailed mDocId errMsg ->
            let matchesSelected :: Bool
                matchesSelected = case mDocId of
                    Nothing    -> isJust ws.activeEditor
                    Just docId -> selectedDocId state == Just docId
            in  if matchesSelected
                    then state { session = SessionWorkspace mode ws { draftSyncState = DraftSyncFailed errMsg } }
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
            nextSummaries = Map.union ws.cachedDocSummaries (Map.map toCachedDocumentSummary loadedCached)

            useCachedFacets :: Bool
            useCachedFacets =
                ws.isServingOfflineCache
                    || state.device.networkStatus == NetworkOffline
                    || isNothing (authModeSession mode)

            cachedTagCounts :: Map Tag Int
            cachedTagCounts = collectCachedTagCountsByStatus uid ws.filterState.status nextSummaries

            cachedTags :: [Tag]
            cachedTags = collectCachedTagsByStatus uid ws.filterState.status nextSummaries

            cachedFolderRes :: FolderListResponse
            cachedFolderRes = collectFolderListFromSummaries uid ws.filterState.status nextSummaries
        in  state
                { session = SessionWorkspace mode ws
                    { cachedDocLru         = lruUnionMissing ws.cachedDocLru loadedCached
                    , cachedDocSummaries   = nextSummaries
                    , availableTags        = if useCachedFacets || null ws.availableTags then cachedTags else ws.availableTags
                    , availableTagCounts   = if useCachedFacets || Map.null ws.availableTagCounts then cachedTagCounts else ws.availableTagCounts
                    , availableFolders     = if useCachedFacets || null ws.availableFolders then cachedFolderRes.folders else ws.availableFolders
                    , folderCountsResponse = if useCachedFacets || nonNegativeIntValue ws.folderCountsResponse.totalCount == 0 then cachedFolderRes else ws.folderCountsResponse
                    , pendingSaves         = mergeLoadedPendingSaves ws.pendingSaves loadedPending
                    , syncConflicts        = Map.union ws.syncConflicts loadedConflicts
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
            nextSummaries = Map.union ws.cachedDocSummaries loadedSummaries

            useCachedFacets :: Bool
            useCachedFacets =
                ws.isServingOfflineCache
                    || state.device.networkStatus == NetworkOffline
                    || isNothing (authModeSession mode)

            cachedTagCounts :: Map Tag Int
            cachedTagCounts = collectCachedTagCountsByStatus uid ws.filterState.status nextSummaries

            cachedTags :: [Tag]
            cachedTags = collectCachedTagsByStatus uid ws.filterState.status nextSummaries

            cachedFolderRes :: FolderListResponse
            cachedFolderRes = collectFolderListFromSummaries uid ws.filterState.status nextSummaries
        in  state
                { session = SessionWorkspace mode ws
                    { cachedDocSummaries   = nextSummaries
                    , availableTags        = if useCachedFacets || null ws.availableTags then cachedTags else ws.availableTags
                    , availableTagCounts   = if useCachedFacets || Map.null ws.availableTagCounts then cachedTagCounts else ws.availableTagCounts
                    , availableFolders     = if useCachedFacets || null ws.availableFolders then cachedFolderRes.folders else ws.availableFolders
                    , folderCountsResponse = if useCachedFacets || nonNegativeIntValue ws.folderCountsResponse.totalCount == 0 then cachedFolderRes else ws.folderCountsResponse
                    , pendingSaves         = mergeLoadedPendingSaves ws.pendingSaves loadedPending
                    , syncConflicts        = Map.union ws.syncConflicts loadedConflicts
                    }
                }
    _ -> state

-- | ブラウザのオンライン / オフライン状態変化を状態へ純粋に反映する。
applyNetworkStatusChanged :: NetworkStatus -> ClientState -> ClientState
applyNetworkStatusChanged nextStatus = modifyDevice (\ d -> d { networkStatus = nextStatus })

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
        | ws.openingDocumentId /= Just reqId -> state
        | otherwise ->
            let dev :: DeviceState
                dev = state.device
            in  case result of
                    Right doc ->
                        let nextRecent :: [DocumentId]
                            nextRecent =
                                if isTrashed doc
                                    then removeMruItem doc.id ws.quickPalette.recentDocIds
                                    else recordMruItem maxRecentDocuments doc.id ws.quickPalette.recentDocIds

                            isNarrow :: Bool
                            isNarrow = dev.isNarrowViewport || dev.isCompactViewport

                            resolveForFormat :: DocumentFormat -> (EditorViewMode, Bool, SearchPanelState)
                            resolveForFormat fmt =
                                let (vMode, splitSuppressed) =
                                        resolveDocumentViewMode dev.displaySettings isNarrow ws.docViewModes doc.id fmt
                                    nextSearch :: SearchPanelState
                                    nextSearch =
                                        if vMode == ModePreview
                                            then ws.searchPanel { showReplace = False }
                                            else ws.searchPanel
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
                                            { openingDocumentId       = Nothing
                                            , autoOpeningDraftId      = Nothing
                                            , activeEditor            = Just nextEd
                                            , quickPalette            = ws.quickPalette
                                                { recentDocIds        = nextRecent
                                                , commandPaletteQuery = ""
                                                , paletteActiveIndex  = 0
                                                }
                                            , storedDrafts            = nextDrafts
                                            , draftSyncState          = nextSync
                                            , restoredDraftDocId      = nextRestored
                                            , staleDraftPrompt        = nextStale
                                            , editorViewMode          = nextMode
                                            , splitFallbackSuppressed = nextSplitSuppressed
                                            , searchPanel             = nextSearch
                                            , revisionHistory         = resetRevisionHistory ws.revisionHistory
                                            , inspectorTab            = if ws.inspectorTab == Just InspectorDiagnostics then Nothing else ws.inspectorTab
                                            , extRuntime              = ws.extRuntime
                                                { lintDiagnostics = []
                                                , lastLintCommand = Nothing
                                                }
                                            , mobilePane              = PaneEditor
                                            }
                                        }
                                        & closeDiffBeforeSaveModal
                                        & closeModalIf (\ m -> m == ModalCommandPalette || m == ModalExport || m == ModalSettings SettingsTabExtensions || isExtParamPromptModal m)
                        in  syncPreviewSearchStatus Nothing $ invalidateOutlineCache $ case reconcileDocumentWithDraft doc (Map.lookup doc.id ws.storedDrafts) of
                                RestoreLocalDraft sd ->
                                    setAutoDismissNotice msgs.noticeDraftRestored
                                        $ syncAllDirtyFlags
                                        $ baseOpened
                                            sd.format
                                            (mkActiveEditor doc (editorDraftFromStored sd) (computeTextStats (toText sd.body)))
                                            ws.storedDrafts
                                            (DraftSyncSaved sd.savedAt)
                                            (Just doc.id)
                                            Nothing
                                PromptStaleLocalDraft sd ->
                                    clearAutoDismissNotice $ baseOpened
                                        doc.format
                                        (mkCleanActiveEditor doc)
                                        ws.storedDrafts
                                        DraftSyncIdle
                                        Nothing
                                        (Just sd)
                                RedundantLocalDraft ->
                                    clearAutoDismissNotice $ baseOpened
                                        doc.format
                                        (mkCleanActiveEditor doc)
                                        (Map.delete doc.id ws.storedDrafts)
                                        DraftSyncIdle
                                        Nothing
                                        Nothing
                                NoLocalDraft ->
                                    clearAutoDismissNotice $ baseOpened
                                        doc.format
                                        (mkCleanActiveEditor doc)
                                        ws.storedDrafts
                                        DraftSyncIdle
                                        Nothing
                                        Nothing
                    Left err ->
                        let wasAutoOpen :: Bool
                            wasAutoOpen = ws.autoOpeningDraftId == Just reqId

                            wasDeepLink :: Bool
                            wasDeepLink = dev.routing.openingFromDeepLink

                            mOrphan :: Maybe StoredDraft
                            mOrphan =
                                if isNotFoundError err
                                    then Map.lookup reqId ws.storedDrafts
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
                                        { openingDocumentId  = Nothing
                                        , autoOpeningDraftId = Nothing
                                        , savedSearch        = ws.savedSearch { pendingSearchJump = Nothing }
                                        , mobilePane         = PaneList
                                        , orphanedDrafts     = Map.insert reqId sd ws.orphanedDrafts
                                        }
                                    }
                                Nothing -> ClientState
                                    { device = dev
                                        { routing   = nextRouting
                                        , lastError = Just errMessage
                                        }
                                    , session = SessionWorkspace mode ws
                                        { openingDocumentId  = Nothing
                                        , autoOpeningDraftId = Nothing
                                        , savedSearch        = ws.savedSearch { pendingSearchJump = Nothing }
                                        , mobilePane         = if wasAutoOpen || wasDeepLink then PaneList else ws.mobilePane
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
            remaining = filter (\ item -> item.id /= doc.id) ws.documentSummaries

            isNewDoc :: Bool
            isNewDoc = length remaining == length ws.documentSummaries

            nextTotal :: Int
            nextTotal =
                if isNewDoc
                    then ws.totalDocuments + 1
                    else ws.totalDocuments

            localCount :: Int
            localCount = length (filter (isLocalDocumentId . (.id)) ws.documentSummaries)

            prevServerTotal :: Int
            prevServerTotal = max 0 (ws.totalDocuments - localCount)

            -- 未読ページが残っている状態で非 UpdatedDesc/CreatedDesc ソート時に新規作成すると、
            -- 新規文書はサーバ側の未読ページ末尾側に位置し得るため serverListOffset を進めない
            -- (進めると 1 件スキップして取りこぼす)。全件読込済みか先頭挿入ソート時のみ +1 する。
            nextServerOffset :: Int
            nextServerOffset =
                if isNewDoc
                    && not (isLocalDocumentId doc.id)
                    && (ws.serverListOffset >= prevServerTotal
                        || ws.filterState.sortOrder == SortUpdatedDesc
                        || ws.filterState.sortOrder == SortCreatedDesc)
                    then ws.serverListOffset + 1
                    else ws.serverListOffset
        in  invalidateOutlineCache ClientState
                { device = state.device
                    { editorSyncVersion = state.device.editorSyncVersion + 1
                    , lastError         = Nothing
                    , statusNotice      = Nothing
                    }
                , session = SessionWorkspace mode ws
                    { documentSummaries       = sortDocumentSummaries ws.filterState.sortOrder (summary : remaining)
                    , totalDocuments          = nextTotal
                    , serverListOffset        = nextServerOffset
                    , isCreatingDocument      = False
                    , openingDocumentId       = Nothing
                    , autoOpeningDraftId      = Nothing
                    , activeEditor            = Just (mkCleanActiveEditor doc)
                    , quickPalette            = ws.quickPalette
                        { recentDocIds        = recordMruItem maxRecentDocuments doc.id ws.quickPalette.recentDocIds
                        , commandPaletteQuery = ""
                        }
                    , draftSyncState          = DraftSyncIdle
                    , restoredDraftDocId      = Nothing
                    , staleDraftPrompt        = Nothing
                    , editorViewMode          = ModeEdit
                    , splitFallbackSuppressed = False
                    , revisionHistory         = resetRevisionHistory ws.revisionHistory
                    , inspectorTab            = if ws.inspectorTab == Just InspectorDiagnostics then Nothing else ws.inspectorTab
                    , extRuntime              = ws.extRuntime
                        { lintDiagnostics = []
                        , lastLintCommand = Nothing
                        }
                    , mobilePane              = PaneEditor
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
                { isCreatingDocument           = False
                , pendingListReloadAfterCreate = False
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
    SessionWorkspace mode ws -> case ws.activeSave of
        Just saveOp
            | saveOp.docId == savedId -> case result of
                Right doc ->
                    let sentDraft :: EditorDraft
                        sentDraft = saveOp.sentDraft

                        summary :: DocumentSummary
                        summary = toDocumentSummary doc

                        nextSummaries :: [DocumentSummary]
                        nextSummaries = case ws.filterState.status of
                            StatusTrashed -> ws.documentSummaries
                            _             ->
                                if any (\ item -> item.id == savedId || item.id == doc.id) ws.documentSummaries
                                    then sortDocumentSummaries ws.filterState.sortOrder (summary : filter (\ item -> item.id /= savedId && item.id /= doc.id) ws.documentSummaries)
                                    else ws.documentSummaries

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
                                baseWithoutOld = Map.delete savedId ws.storedDrafts
                            in  if isSameSelected
                                    then
                                        if stillDirty
                                            then baseWithoutOld
                                            else Map.delete doc.id baseWithoutOld
                                    else case (idChanged, Map.lookup savedId ws.storedDrafts) of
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
                            | not isSameSelected = ws.draftSyncState
                            | stillDirty         = DraftSyncPending
                            | otherwise          = DraftSyncIdle

                        nextRestoredDocId :: Maybe DocumentId
                        nextRestoredDocId
                            | not isSameSelected = ws.restoredDraftDocId
                            | stillDirty         =
                                if idChanged && ws.restoredDraftDocId == Just savedId
                                    then Just doc.id
                                    else ws.restoredDraftDocId
                            | otherwise          = Nothing

                        nextStalePrompt :: Maybe StoredDraft
                        nextStalePrompt =
                            if isSameSelected then Nothing else ws.staleDraftPrompt
                    in  (if isSameSelected then syncDirtyFlagsKeepPending else id) ClientState
                            { device = state.device
                                { connectionStatus = ConnOnline
                                , networkStatus    = NetworkOnline
                                , lastError        = Nothing
                                }
                            , session = SessionWorkspace mode ws
                                { activeSave         = Nothing
                                , documentSummaries  = nextSummaries
                                , activeEditor       = if isSameSelected
                                    then fmap (\ ed -> ed { selectedDoc = doc, draft = nextDraft }) ws.activeEditor
                                    else ws.activeEditor
                                , storedDrafts       = nextStoredDrafts
                                , draftSyncState     = nextDraftSyncState
                                , restoredDraftDocId = nextRestoredDocId
                                , staleDraftPrompt   = nextStalePrompt
                                }
                            }
                            & (if isSameSelected then closeDiffBeforeSaveModal else id)
                            & setAutoDismissNotice msgs.noticeSaved
                Left err ->
                    ClientState
                        { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                        , session = SessionWorkspace mode ws { activeSave = Nothing }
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
            if any (\ item -> item.id == targetId) ws.documentSummaries
                then sortDocumentSummaries ws.filterState.sortOrder
                    (map (\ item -> if item.id == targetId then setSummaryPinned nextPinned item else item) ws.documentSummaries)
                else ws.documentSummaries

        nextEditor :: Maybe ActiveEditor
        nextEditor = case ws.activeEditor of
            Just ed | ed.selectedDoc.id == targetId ->
                Just ed { selectedDoc = setDocPinned nextPinned ed.selectedDoc }
            other -> other

        nextCachedDocs :: LruCache DocumentId CachedDocument
        nextCachedDocs = lruAdjust (\ cd -> cd { document = setDocPinned nextPinned cd.document }) targetId ws.cachedDocLru

        nextCachedSummaries :: Map DocumentId CachedDocumentSummary
        nextCachedSummaries = Map.adjust (\ cs -> CachedDocumentSummary cs.ownerId (setSummaryPinned nextPinned cs.summary) cs.cachedAt) targetId ws.cachedDocSummaries
    in  ws
            { documentSummaries  = nextSummaries
            , activeEditor       = nextEditor
            , cachedDocLru       = nextCachedDocs
            , cachedDocSummaries = nextCachedSummaries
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
                        { pinningDocIds = Set.delete targetId ws.pinningDocIds
                        , pendingSaves  = updatePending ws.pendingSaves
                        }
                    )
                )
                (applyPinFlagToState targetId nextPin state)
        in  setAutoDismissNotice noticeMsg updated
    Left err ->
        modifyWorkspaceWithDevice
            (\ d ws ->
                ( d { lastError = Just (formatApiClientError msgs err) }
                , ws { pinningDocIds = Set.delete targetId ws.pinningDocIds }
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
                remaining = filter (\ item -> item.id /= targetId) ws.documentSummaries

                nextSummaries :: [DocumentSummary]
                nextSummaries = case ws.filterState.status of
                    StatusActive  -> remaining
                    StatusTrashed -> sortDocumentSummaries ws.filterState.sortOrder (toDocumentSummary doc : remaining)
                    StatusAll     -> sortDocumentSummaries ws.filterState.sortOrder (toDocumentSummary doc : remaining)

                removedCount :: Int
                removedCount = length ws.documentSummaries - length remaining

                nextTotal :: Int
                nextTotal = case ws.filterState.status of
                    StatusActive -> max 0 (ws.totalDocuments - removedCount)
                    _            -> ws.totalDocuments

                nextServerOffset :: Int
                nextServerOffset = case ws.filterState.status of
                    StatusActive | not (isLocalDocumentId targetId) ->
                        max 0 (ws.serverListOffset - removedCount)
                    _ -> ws.serverListOffset

                wasSelected :: Bool
                wasSelected = selectedDocId state == Just targetId
            in  ClientState
                    { device  = state.device { lastError = Nothing }
                    , session = SessionWorkspace mode ws
                        { mutatingDocumentId = Nothing
                        , documentSummaries  = nextSummaries
                        , totalDocuments     = nextTotal
                        , serverListOffset   = nextServerOffset
                        , activeEditor       = if wasSelected then Nothing else ws.activeEditor
                        , storedDrafts       = Map.delete targetId ws.storedDrafts
                        , quickPalette       = ws.quickPalette { recentDocIds = removeMruItem targetId ws.quickPalette.recentDocIds }
                        , draftSyncState     = if wasSelected then DraftSyncIdle else ws.draftSyncState
                        , restoredDraftDocId = if wasSelected then Nothing else ws.restoredDraftDocId
                        , staleDraftPrompt   = if wasSelected then Nothing else ws.staleDraftPrompt
                        , revisionHistory    = if wasSelected then resetRevisionHistory ws.revisionHistory else ws.revisionHistory
                        , searchPanel        = if wasSelected then emptySearchPanelState else ws.searchPanel
                        , inspectorTab       = if wasSelected then Nothing else ws.inspectorTab
                        , extRuntime         = ws.extRuntime
                            { lintDiagnostics = if wasSelected then [] else ws.extRuntime.lintDiagnostics
                            }
                        , mobilePane         = if wasSelected then PaneList else ws.mobilePane
                        }
                    }
                    & (if wasSelected then closeDiffBeforeSaveModal . closeModalIf (\ m -> m == ModalSettings SettingsTabExtensions || m == ModalExport || isExtParamPromptModal m) else id)
                    & setAutoDismissNotice msgs.noticeMovedToTrash
        Left err ->
            ClientState
                { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                , session = SessionWorkspace mode ws { mutatingDocumentId = Nothing }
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
                remaining = filter (\ item -> item.id /= targetId) ws.documentSummaries

                nextSummaries :: [DocumentSummary]
                nextSummaries = case ws.filterState.status of
                    StatusTrashed -> remaining
                    StatusActive  -> sortDocumentSummaries ws.filterState.sortOrder (toDocumentSummary doc : remaining)
                    StatusAll     -> sortDocumentSummaries ws.filterState.sortOrder (toDocumentSummary doc : remaining)

                removedCount :: Int
                removedCount = length ws.documentSummaries - length remaining

                nextTotal :: Int
                nextTotal = case ws.filterState.status of
                    StatusTrashed -> max 0 (ws.totalDocuments - removedCount)
                    _             -> ws.totalDocuments

                nextServerOffset :: Int
                nextServerOffset = case ws.filterState.status of
                    StatusTrashed | not (isLocalDocumentId targetId) ->
                        max 0 (ws.serverListOffset - removedCount)
                    _ -> ws.serverListOffset

                wasSelected :: Bool
                wasSelected = selectedDocId state == Just targetId
            in  (if wasSelected then clearDirtyFlags else id) ClientState
                    { device = state.device
                        { editorSyncVersion = if wasSelected then state.device.editorSyncVersion + 1 else state.device.editorSyncVersion
                        , lastError         = Nothing
                        }
                    , session = SessionWorkspace mode ws
                        { mutatingDocumentId = Nothing
                        , documentSummaries  = nextSummaries
                        , totalDocuments     = nextTotal
                        , serverListOffset   = nextServerOffset
                        , activeEditor       = if wasSelected
                            then fmap (\ ed -> ed { selectedDoc = doc, draft = draftFromDocument doc }) ws.activeEditor
                            else ws.activeEditor
                        }
                    }
                    & setAutoDismissNotice msgs.noticeRestored
        Left err ->
            ClientState
                { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                , session = SessionWorkspace mode ws { mutatingDocumentId = Nothing }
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
                remaining = filter (\ item -> item.id /= targetId) ws.documentSummaries

                removedCount :: Int
                removedCount = length ws.documentSummaries - length remaining

                nextServerOffset :: Int
                nextServerOffset =
                    if isLocalDocumentId targetId
                        then ws.serverListOffset
                        else max 0 (ws.serverListOffset - removedCount)

                wasSelected :: Bool
                wasSelected = selectedDocId state == Just targetId
            in  clearConfirmIf (\ d -> d == DlgPermanentDelete targetId) ClientState
                    { device  = state.device { lastError = Nothing }
                    , session = SessionWorkspace mode ws
                        { mutatingDocumentId = Nothing
                        , documentSummaries  = remaining
                        , totalDocuments     = max 0 (ws.totalDocuments - removedCount)
                        , serverListOffset   = nextServerOffset
                        , activeEditor       = if wasSelected then Nothing else ws.activeEditor
                        , storedDrafts       = Map.delete targetId ws.storedDrafts
                        , quickPalette       = ws.quickPalette { recentDocIds = removeMruItem targetId ws.quickPalette.recentDocIds }
                        , draftSyncState     = if wasSelected then DraftSyncIdle else ws.draftSyncState
                        , restoredDraftDocId = if wasSelected then Nothing else ws.restoredDraftDocId
                        , staleDraftPrompt   = if wasSelected then Nothing else ws.staleDraftPrompt
                        , revisionHistory    = if wasSelected then resetRevisionHistory ws.revisionHistory else ws.revisionHistory
                        , searchPanel        = if wasSelected then emptySearchPanelState else ws.searchPanel
                        , inspectorTab       = if wasSelected then Nothing else ws.inspectorTab
                        , mobilePane         = if wasSelected then PaneList else ws.mobilePane
                        }
                    }
                    & (if wasSelected then closeDiffBeforeSaveModal . closeModalIf (\ m -> m == ModalSettings SettingsTabExtensions || m == ModalExport || isExtParamPromptModal m) else id)
                    & setAutoDismissNotice msgs.noticePermanentlyDeleted
        Left err ->
            clearConfirmIf (\ d -> d == DlgPermanentDelete targetId) ClientState
                { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                , session = SessionWorkspace mode ws { mutatingDocumentId = Nothing }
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
        case workspaceMaybe state >>= (.activeEditor) of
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
        case workspaceMaybe state >>= (.activeEditor) of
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
                                    { activeEditor = fmap
                                        (\ curEd -> curEd
                                            { draft       = setDraftBody nextBody curEd.draft
                                            , editorStats = stats
                                            }
                                        )
                                        ws.activeEditor
                                    , extRuntime = ws.extRuntime
                                        { lintDiagnostics = if bodyChanged then [] else ws.extRuntime.lintDiagnostics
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
                    isEditable = maybe False (\ ed -> not (isTrashed ed.selectedDoc)) ws.activeEditor && ws.editorViewMode /= ModePreview
                    nextQuery :: Text
                    nextQuery = case mInitQuery of
                        Just q | not (Txt.null q) -> q
                        _                         -> ws.searchPanel.query
                in  ws
                        { searchPanel = ws.searchPanel
                            { isOpen      = True
                            , showReplace = isEditable && (showRep || ws.searchPanel.showReplace)
                            , query       = nextQuery
                            }
                        }
            )
            state
    EvtCloseSearch ->
        modifyWorkspace (\ ws -> ws { searchPanel = ws.searchPanel { isOpen = False } }) state
    EvtPreviewFindStep{} ->
        state
    EvtSearchStatus status ->
        modifyWorkspace (\ ws -> ws { searchPanel = setSearchStatus status ws.searchPanel }) state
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
    EvtMergeShortcut{} ->
        state
