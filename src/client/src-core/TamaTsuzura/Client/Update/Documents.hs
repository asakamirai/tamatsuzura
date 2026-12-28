{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.Update.Documents
    ( handleDocumentsAction
    , handleDocumentsLoaded
    , handleLoadMoreDocuments
    , handleMoreDocumentsLoaded
    , handleSelectSortOrder
    , handleTagsLoaded
    , handleFoldersLoaded
    , handleRequestStatusFilter
    , handleUpdateListSearchInput
    , handleListSearchDebounceFired
    , handleSubmitListSearch
    , handleSelectFilterTag
    , handleAddFilterTag
    , handleRemoveFilterTag
    , handleSetFilterTagMode
    , handleToggleFilterUntagged
    , handleSelectFilterFormat
    , handleToggleFilterPinned
    , handleSelectFilterFolder
    , handleToggleFolderTreeExpand
    , handleToggleIncludeSubfolders
    , handleClearFilters
    , handleToggleSavedSearchForm
    , handleUpdateSavedSearchName
    , handleSaveCurrentSearch
    , handleApplySavedSearch
    , handleDeleteSavedSearch
    , handleTogglePinDocument
    , handleDocumentPinToggled
    , handleOfflinePinSourceLoaded
    , handleDuplicateDocument
    , handleDuplicateSourceLoaded
    , handleDocumentDuplicated
    , handleOfflineDuplicateSourceLoaded
    , handleLocalDocumentDuplicated
    , handleRequestOpenDocument
    , handleRequestOpenSearchResult
    , handleOpenInternalDocumentLink
    , handleOpenWikiLinkTitle
    , handleWikiLinkLookupLoaded
    , handleRefreshDocumentBacklinks
    , handleBacklinksLoaded
    , handleSelectedDocumentRefreshed
    , handleDocumentLoaded
    , handleRequestCreateDocument
    , handleRequestCreateDocumentInFolder
    , handleBulkOrganizeAction
    , handleBulkActionFinished
    , handleFolderMutationFinished
    , handleTagMutationFinished
    , handleDocumentCreated
    , handleLocalDocumentCreated
    , handleReturnToList
    , handleConfirmDiscardNavigation
    , handleCancelPendingNavigation
    , handleConfirmSaveAndNavigate
    , handleUpdateDraftTitle
    , handleUpdateDraftFormat
    , handleUpdateDraftFolder
    , handleSelectDraftFolderSuggestion
    , handleUpdateDraftTags
    , handleToggleDraftTagSuggestion
    , handleToggleMetadataPanel
    , handleSetEditorViewMode
    , handleSaveCurrentDocument
    , handleDocumentSaved
    , handleSoftDeleteDocument
    , handleConfirmSoftDeleteDocument
    , handleCancelSoftDeleteDocument
    , handleDocumentSoftDeleted
    , handleRestoreDocument
    , handleDocumentRestored
    , handleRequestPermanentDelete
    , handleCancelPermanentDelete
    , handleConfirmPermanentDelete
    , handleDocumentPermanentlyDeleted
    , handleRequestRestoreAllTrash
    , handleCancelBulkTrash
    , handleBulkTrashTargetsLoaded
    , handleBulkTrashStepCompleted
    , handleBulkRestoreAllTrashFinished
    , handleRequestEmptyTrash
    , handleCancelEmptyTrash
    , handleConfirmEmptyTrash
    , handleBulkEmptyTrashFinished
    ) where

import           Control.Monad                   (unless, when)
import           Control.Monad.State.Class       (get)
import qualified Data.Char                       as Char
import           Data.Either                     (fromRight, isRight)
import           Data.Foldable                   (for_)
import           Data.Function                   ((&))
import           Data.List                       (find, sortOn)
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (isJust, isNothing, listToMaybe)
import           Data.Ord                        (Down(..))
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Data.Word                       (Word64)
import           Numeric                         (showHex)
import           Miso                            (Effect, io, io_, modify)
import           TamaTsuzura.Client.Api
    ( ApiClient
    , ApiClientError(..)
    , batchMutateDocuments
    , createDocument
    , deleteFolder
    , deleteTag
    , listDocuments
    , permanentDeleteDocument
    , renameFolder
    , renameTag
    , restoreDocument
    , setDocumentPinned
    , softDeleteDocument
    )
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorage(..)
    , DraftSyncState(..)
    , StoredDraft(..)
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    , EditorSearchParams(..)
    , computeTextStats
    )
import           TamaTsuzura.Client.FolderTree
    ( FolderSelection(..)
    , buildDuplicateDocumentRequest
    , collectFolderListFromSummaries
    , toggleCollapsedFolder
    )
import           TamaTsuzura.Client.I18n
    ( EditorToolsUiMessages(..)
    , OrganizeUiMessages(..)
    , TemplateUiMessages(..)
    , UiMessages(..)
    , formatApiClientError
    , formatValidationError
    )
import           TamaTsuzura.Client.OfflineSync
    ( BaseMetadataSnapshot(..)
    , CachedDocument(..)
    , CachedDocumentSummary(..)
    , ConflictKind(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , TabDeleteKind(..)
    , TabSyncEvent(..)
    , enqueuePendingSave
    , isConflictError
    , isDocumentInTrashError
    , isLocalDocumentId
    , isNetworkError
    , isNotFoundError
    , mergeBaseMetadata
    , renameCursorPositionInMap
    , renameDocViewModeInMap
    , renameWritingGoalInMap
    , sortDocumentSummaries
    )
import           TamaTsuzura.Client.QuickPalette
    ( removeMruItem
    , renameMruItem
    )
import           TamaTsuzura.Client.Routing
    ( AppRoute(..)
    , HistoryMode(..)
    )
import           TamaTsuzura.Common.Api
    ( CreateDocumentRequest
    , DeleteFolderRequest(..)
    , DocumentBatchAction(..)
    , DocumentBatchRequest(..)
    , DocumentBatchResponse(..)
    , DocumentListQuery(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderDeleteMode(..)
    , FolderFilter(..)
    , FolderListResponse(..)
    , FolderMutationResponse(..)
    , ListCursor
    , RenameFolderRequest(..)
    , RenameTagRequest(..)
    , TagFilter(..)
    , TagFilterMode(..)
    , TagListResponse(..)
    , TagMutationResponse(..)
    , UpdateDocumentRequest(..)
    , defaultDocumentListQuery
    , defaultListLimitValue
    , defaultListOffsetValue
    , matchesDocumentStatus
    , mkListLimit
    , mkSearchQuery
    , validateDocumentBatchRequest
    , validateRenameFolderRequest
    , validateRenameTagRequest
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , UserId
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentFormat
    , DocumentId
    , DocumentSummary(..)
    , FolderPath
    , Tag
    , initialRevisionNumber
    , isFolderPrefixOf
    , isSummaryTrashed
    , isTrashed
    , mkFolderPath
    , mkTag
    , tagSetSize
    , tagSetToList
    , toDocumentSummary
    )
import           TamaTsuzura.Common.Preferences
    ( SavedSearch(..)
    , maxSavedSearchesCount
    , maxSavedSearchNameLength
    )
import           TamaTsuzura.Common.Quantity     (nonNegativeIntValue, positiveIntValue)
import           TamaTsuzura.Common.Search
    ( ParsedSearchQuery(..)
    , SearchMatchInfo(..)
    , parseSearchQueryText
    , searchTermRaw
    )
import           TamaTsuzura.Common.DocLink      (BacklinksResponse(..), normalizeDocLinkTitle)
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.Common.Validation
    ( QueryValidationError(..)
    , ValidationError(..)
    , maxBatchDocumentIds
    , maxListLimit
    , maxTagsPerDocument
    )

import           TamaTsuzura.Client.Action
    ( BulkOrganizeAction(..)
    , ClientAction(..)
    , DocumentsAction(..)
    , OfflineSyncAction(..)
    )
import           TamaTsuzura.Client.Ids
    ( BacklinksTag
    , BulkTrashTag
    , DocRefreshTag
    , DocsListTag
    , ListSearchDebounceTag
    , ReqSeq
    , SessionSeq
    , WikiLinkLookupTag
    , nextReqSeq
    )
import           TamaTsuzura.Client.Logic
    ( applyDocumentsResult
    , applyMoreDocumentsResult
    , applyTagsResult
    , applyFoldersResult
    , applyDocumentLoaded
    , applyDocumentCreated
    , applyDocumentSaved
    , setDocPinned
    , applyPinFlagToState
    , applyDocumentPinned
    , applyDocumentSoftDeleted
    , applyDocumentRestored
    , applyDocumentPermanentlyDeleted
    )
import           TamaTsuzura.Client.State
    ( ActiveBatchJob(..)
    , ActiveEditor(..)
    , ActiveModal(..)
    , ActiveSaveOp(..)
    , AsyncData(..)
    , BacklinksData(..)
    , BacklinksState(..)
    , BulkOrganizeState(..)
    , BulkPanelMode(..)
    , BulkTrashJobState(..)
    , BulkTrashState(..)
    , ClientEnv(..)
    , ClientState(..)
    , ConfirmDialog(..)
    , ConflictMergeState(..)
    , ConnectionStatus(..)
    , DeviceState(..)
    , DraftReconcileResult(..)
    , EditorDraft(..)
    , EditorViewMode(..)
    , FilterState(..)
    , InspectorTab(..)
    , MacroUiState(..)
    , MergeSession(..)
    , MobilePane(..)
    , NoticePersistence(..)
    , PendingNavigation(..)
    , PendingSearchJump(..)
    , PrefsSyncState(..)
    , QuickPaletteState(..)
    , RevisionHistoryState(..)
    , RoutingState(..)
    , SavedSearchState(..)
    , SearchPanelState(..)
    , StatusNotice(..)
    , TemplateModalState(..)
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
    , WsTransferState(..)
    , WsUiState(..)
    , WorkspaceState(..)
    , WritingStatsState(..)
    , activeDraftOrEmpty
    , applySavedSearchToFilterState
    , authModeSession
    , authModeUserId
    , clearBulkConfirmIfEmpty
    , clearConfirmForDocIds
    , clearConfirmIf
    , closeModalIf
    , closeOverflowMenusOnly
    , conflictMergeMaybe
    , currentUserId
    , defaultFilterState
    , failAsyncLoad
    , filterSelectedTags
    , filterStateToSavedSearch
    , filterTagFilterMode
    , filterUntaggedOnly
    , isConfirmPendingNav
    , isSavingDocId
    , lruDelete
    , lruLookup
    , lruWithoutKeys
    , mapActiveEditor
    , mkActiveEditor
    , mkTagFilterFromList
    , modifyDevice
    , modifyWorkspace
    , modifyWorkspaceWithDevice
    , pendingNavigationMaybe
    , resetRevisionHistory
    , selectedDocId
    , selectedDocumentMaybe
    , withWorkspaceOr
    , workspaceMaybe
    , workspaceWithMode
    )
import           TamaTsuzura.Client.State.Helpers
    ( draftFromDocument
    , mkCleanActiveEditor
    , editorDraftFromStored
    , reconcileDocumentWithDraft
    , applyFolderSuggestion
    , applyTagSuggestion
    , parseFolderInput
    , parseTagsInput
    , validateEditorDraft
    , isDraftDirty
    , applyPendingSaveToDocument
    , documentFromPendingSave
    , insertCachedDocWithLru
    , touchCachedDoc
    , filterOfflineSummariesForState
    , isCurrentDocumentDirty
    , isSwrPending
    , hasActiveBatchJob
    , syncDirtyFlagsKeepPending
    , syncAllDirtyFlags
    , syncMetaDirtyFlag
    , overlayPendingSaveOnDocument
    , buildListQueryFromFilter
    , listSearchDebounceMs
    , setAutoDismissNotice
    , setStickyNotice
    , setAutoDismissNoticeIfEmpty
    , setMaybeNotice
    , clearAutoDismissNotice
    , setDraftTitle
    , setDraftFormat
    , setDraftFolder
    , setDraftTags
    , setFilterStatus
    , setFilterIncludeSubfolders
    , syncPreviewSearchStatus
    , clearSelectedDocumentState
    , resolveWikiLinkTitleInState
    , computeOfflineBacklinksForState
    )
import           TamaTsuzura.Client.Update.Core
    ( abortPendingNavHandle
    , applyPendingSearchJumpIfMatched
    , cacheDocumentLocally
    , createLocalDuplicateFromDoc
    , createLocalOfflineDocumentFromRequest
    , createLocalOfflineDocumentWithFolder
    , duplicateDocumentOffline
    , ensureFullOfflineStoreLoaded
    , ensureSidebarWorkspaceLoaded
    , finalizeLocalLogout
    , guardAuthResponse
    , isOfflineLogoutContext
    , isShowingDocumentUrl
    , loadRevisionListForDocument
    , modifyDeviceM
    , modifyWorkspaceM
    , modifyWorkspaceWithDeviceM
    , openOrToggleInspectorTab
    , persistExplicitDocViewMode
    , queueOfflineDraftSaveWithRevisionMeta
    , refreshSelectedDocumentIfClean
    , reloadDocumentsForCurrentFilter
    , reloadTagsAndFolders
    , requestDocumentBacklinks
    , resetEditorForDocumentLeave
    , schedulePostOpenIdleHydration
    , scheduleReconnectProbeIfOnline
    , stashSaveConflictFromDraftWithMeta
    , syncBrowserUrl
    , syncEditorForOpen
    , syncEditorFromCurrentState
    , syncLocalDraftForCurrentState
    , syncLocalDraftMetaForCurrentState
    , triggerSaveCurrentDocument
    , withAuthedApi
    )
import           TamaTsuzura.Client.Update.PrefsSync
    ( persistCurrentUserPrefs
    , flushDirtyCursorsToServer
    , renameDocIdInSet
    , flushSelectedCursorPosition
    )
import           TamaTsuzura.Client.Update.Nav
    ( reconcileFailedDeepLinkRoute
    , discardLocalUnsyncedDocument
    , executeNavigation
    )

-- | 'DocumentsLoaded' アクションを処理する: @GET /api/documents@ の結果受信 (認証セッション世代番号, リクエスト世代番号, 結果)
handleDocumentsLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq DocsListTag
    -> Either ApiClientError DocumentListResponse
    -> Effect () () ClientState ClientAction
handleDocumentsLoaded env seqNo reqSeq eDocs =
    guardAuthResponse env seqNo eDocs $ do
        modify (applyDocumentsResult env.messages reqSeq eDocs)
        stAfter <- get
        for_ (workspaceWithMode stAfter) $ \ (modeAfter, wsAfter) -> do
            when (isRight eDocs && reqSeq == wsAfter.list.listRequestSeq) $ do
                let mRestoreScroll :: Maybe (Int, Int)
                    mRestoreScroll = wsAfter.account.workspaceLoad.pendingListScrollRestore
                modifyWorkspaceM $ \ w -> w
                    { account = w.account
                        { workspaceLoad = w.account.workspaceLoad
                            { listDataLoaded           = True
                            , pendingListScrollRestore = Nothing
                            }
                        }
                    }
                for_ mRestoreScroll $ \ (listTop, sideTop) ->
                    io_ (env.offlineStore.restoreSessionListScroll listTop sideTop)
            when (wsAfter.cache.isServingOfflineCache && reqSeq == wsAfter.list.listRequestSeq) $
                let uid :: UserId
                    uid = authModeUserId modeAfter

                    q :: Text
                    q = Txt.strip wsAfter.list.filterState.searchInput
                in  unless (Txt.null q) $
                        io (OfflineSyncAct . OfflineBodySearchFinished seqNo reqSeq <$> env.offlineStore.searchCachedDocumentsWithMatches uid q)

-- | 'LoadMoreDocuments' アクションを処理する: 文書一覧・ゴミ箱の次ページを不透明カーソルで追加読み込みする
handleLoadMoreDocuments :: ClientEnv -> Effect () () ClientState ClientAction
handleLoadMoreDocuments env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) -> case authModeSession mode of
        Just _
            | not ws.list.isLoadingDocuments
                && not ws.list.isLoadingMoreDocuments
                && not ws.cache.isServingOfflineCache
                && st.device.networkStatus == NetworkOnline
            , Just nextCur <- ws.list.documentsNextCursor ->
                case buildListQueryFromFilter ws.list.filterState of
                    Left vErr ->
                        modifyDeviceM (\ d -> d { lastError = Just (formatValidationError env.messages vErr) })
                    Right baseQuery -> do
                        let authSeq :: SessionSeq
                            authSeq = st.device.authSessionSeq

                            nextSeq :: ReqSeq DocsListTag
                            nextSeq = nextReqSeq ws.list.listRequestSeq

                            pageQuery :: DocumentListQuery
                            pageQuery = baseQuery
                                { offset = defaultListOffsetValue
                                , cursor = Just nextCur
                                }
                        modifyWorkspaceWithDeviceM $ \ d w ->
                            ( d { lastError = Nothing }
                            , w
                                { list = w.list
                                    { listRequestSeq         = nextSeq
                                    , isLoadingMoreDocuments = True
                                    }
                                }
                            )
                        withAuthedApi env (\ api -> DocumentsAct . MoreDocumentsLoaded authSeq nextSeq <$> listDocuments api pageQuery)
        _ -> pure ()

-- | 'MoreDocumentsLoaded' アクションを処理する: 次ページ @GET /api/documents@ の結果受信 (認証セッション世代番号, リクエスト世代番号, 結果)
handleMoreDocumentsLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq DocsListTag
    -> Either ApiClientError DocumentListResponse
    -> Effect () () ClientState ClientAction
handleMoreDocumentsLoaded env seqNo reqSeq eDocs =
    guardAuthResponse env seqNo eDocs $
        modify (applyMoreDocumentsResult env.messages reqSeq eDocs)

-- | 'SelectSortOrder' アクションを処理する: 文書一覧のソート順を切り替える
handleSelectSortOrder :: ClientEnv -> DocumentSortOrder -> Effect () () ClientState ClientAction
handleSelectSortOrder env nextSort = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (ws.list.filterState.sortOrder /= nextSort) $ do
            modifyWorkspaceM (\ w -> w { list = w.list { filterState = w.list.filterState { sortOrder = nextSort } } })
            reloadDocumentsForCurrentFilter env

-- | 'TagsLoaded' アクションを処理する: @GET /api/tags?status=...@ の結果受信 (認証セッション世代番号, 対象ステータス, 結果)
handleTagsLoaded ::
       ClientEnv
    -> SessionSeq
    -> DocumentStatusFilter
    -> Either ApiClientError TagListResponse
    -> Effect () () ClientState ClientAction
handleTagsLoaded env seqNo fetchedStatus eTags =
    guardAuthResponse env seqNo eTags $ do
        st <- get
        for_ (workspaceMaybe st) $ \ ws ->
            when (fetchedStatus == ws.list.filterState.status) $
                modify (applyTagsResult eTags)

-- | 'FoldersLoaded' アクションを処理する: @GET /api/folders?status=...@ の結果受信 (認証セッション世代番号, 対象ステータス, 結果)
handleFoldersLoaded ::
       ClientEnv
    -> SessionSeq
    -> DocumentStatusFilter
    -> Either ApiClientError FolderListResponse
    -> Effect () () ClientState ClientAction
handleFoldersLoaded env seqNo fetchedStatus eFolders =
    guardAuthResponse env seqNo eFolders $ do
        st <- get
        for_ (workspaceMaybe st) $ \ ws ->
            when (fetchedStatus == ws.list.filterState.status) $
                modify (applyFoldersResult eFolders)

-- | 'RequestStatusFilter' アクションを処理する: 稼働中 / ゴミ箱タブの切替要求 (未保存変更があれば確認ダイアログ)
handleRequestStatusFilter :: ClientEnv -> DocumentStatusFilter -> Effect () () ClientState ClientAction
handleRequestStatusFilter env nextStatus = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        if ws.list.filterState.status == nextStatus
            || ws.organize.bulkOrganize.isMutating
            || ws.transfer.bulkTrash.isBulkTrashMutating
            then pure ()
            else if isCurrentDocumentDirty st
                then modifyWorkspaceM (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav (NavSwitchStatus nextStatus)) } })
                else executeNavigation env (NavSwitchStatus nextStatus)

-- | 'UpdateListSearchInput' アクションを処理する: 文書一覧の検索入力欄の変更 (空クリア時は即時、入力時はデバウンス後に自動再検索)
handleUpdateListSearchInput :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleUpdateListSearchInput env txt = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let wasNonEmpty :: Bool
            wasNonEmpty = not (Txt.null (Txt.strip ws.list.filterState.searchInput))

            isNowEmpty :: Bool
            isNowEmpty = Txt.null (Txt.strip txt)

            nextDebSeq :: ReqSeq ListSearchDebounceTag
            nextDebSeq = nextReqSeq ws.list.listSearchDebounceSeq
        modifyWorkspaceM $ \ w -> w
            { list     = w.list
                { filterState           = w.list.filterState { searchInput = txt }
                , listSearchDebounceSeq = nextDebSeq
                }
            , organize = w.organize { savedSearch = w.organize.savedSearch { listSearchMatches = Map.empty } }
            }
        if wasNonEmpty && isNowEmpty
            then reloadDocumentsForCurrentFilter env
            else unless isNowEmpty $
                io (env.delayMs listSearchDebounceMs >> pure (DocumentsAct (ListSearchDebounceFired st.device.authSessionSeq nextDebSeq)))

-- | 'ListSearchDebounceFired' アクションを処理する: サイドバー検索入力のデバウンスタイマ発火
handleListSearchDebounceFired :: ClientEnv -> SessionSeq -> ReqSeq ListSearchDebounceTag -> Effect () () ClientState ClientAction
handleListSearchDebounceFired env seqNo debSeq = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (seqNo == st.device.authSessionSeq && debSeq == ws.list.listSearchDebounceSeq) $
            reloadDocumentsForCurrentFilter env

-- | 'SubmitListSearch' アクションを処理する: 文書一覧の検索実行 (進行中デバウンスをキャンセルして即時実行)
handleSubmitListSearch :: ClientEnv -> Effect () () ClientState ClientAction
handleSubmitListSearch = reloadDocumentsForCurrentFilter

-- | 'SelectFilterTag' アクションを処理する: 単一タグセレクトの変更
handleSelectFilterTag :: ClientEnv -> Maybe Tag -> Effect () () ClientState ClientAction
handleSelectFilterTag env mTag = do
    modifyWorkspaceM $ \ w -> w
        { list = w.list
            { filterState = w.list.filterState
            { tagSelection = case mTag of
                Nothing -> TagFilterAll
                Just tg -> mkTagFilterFromList [tg] (filterTagFilterMode w.list.filterState)
            }
            }
        }
    reloadDocumentsForCurrentFilter env

-- | 'AddFilterTag' アクションを処理する: 複数タグ絞り込みへタグを 1 件追加する ('maxTagsPerDocument' 上限あり)
handleAddFilterTag :: ClientEnv -> Tag -> Effect () () ClientState ClientAction
handleAddFilterTag env nextTag = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let curTags :: [Tag]
            curTags = filterSelectedTags ws.list.filterState

            canAppend :: Bool
            canAppend = nextTag `notElem` curTags && length curTags < maxTagsPerDocument

            nextTags :: [Tag]
            nextTags = if canAppend then curTags <> [nextTag] else curTags
        when (nextTags /= curTags || filterUntaggedOnly ws.list.filterState) $ do
            modifyWorkspaceM $ \ w -> w
                { list = w.list
                    { filterState = w.list.filterState
                    { tagSelection = mkTagFilterFromList nextTags (filterTagFilterMode w.list.filterState)
                    }
                    }
                }
            reloadDocumentsForCurrentFilter env

-- | 'RemoveFilterTag' アクションを処理する: 複数タグ絞り込みから指定タグを 1 件解除する
handleRemoveFilterTag :: ClientEnv -> Tag -> Effect () () ClientState ClientAction
handleRemoveFilterTag env targetTag = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let curTags :: [Tag]
            curTags = filterSelectedTags ws.list.filterState

            nextTags :: [Tag]
            nextTags = filter (/= targetTag) curTags
        when (nextTags /= curTags) $ do
            modifyWorkspaceM (\ w -> w { list = w.list { filterState = w.list.filterState { tagSelection = mkTagFilterFromList nextTags (filterTagFilterMode w.list.filterState) } } })
            reloadDocumentsForCurrentFilter env

-- | 'SetFilterTagMode' アクションを処理する: 複数タグ絞り込みの AND / OR 結合モードを切り替える
handleSetFilterTagMode :: ClientEnv -> TagFilterMode -> Effect () () ClientState ClientAction
handleSetFilterTagMode env nextMode = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> case ws.list.filterState.tagSelection of
        TagFilterTags ts curMode | curMode /= nextMode -> do
            modifyWorkspaceM (\ w -> w { list = w.list { filterState = w.list.filterState { tagSelection = TagFilterTags ts nextMode } } })
            when (tagSetSize ts >= 2) (reloadDocumentsForCurrentFilter env)
        _ -> pure ()

-- | 'ToggleFilterUntagged' アクションを処理する: タグなし文書のみ (@untagged=true@) 絞り込みを切り替える
handleToggleFilterUntagged :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleFilterUntagged env = do
    modifyWorkspaceM $ \ w ->
        let nextTagFilter :: TagFilter
            nextTagFilter = case w.list.filterState.tagSelection of
                TagFilterUntagged -> TagFilterAll
                _                 -> TagFilterUntagged
        in  w
            { list = w.list
                { filterState = w.list.filterState
                    { tagSelection = nextTagFilter
                    }
                }
            }
    reloadDocumentsForCurrentFilter env

-- | 'SelectFilterFormat' アクションを処理する: 文書フォーマット絞り込み (すべて / Markdown / テキスト) を切り替える
handleSelectFilterFormat :: ClientEnv -> Maybe DocumentFormat -> Effect () () ClientState ClientAction
handleSelectFilterFormat env mFmt = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (ws.list.filterState.selectedFormat /= mFmt) $ do
            modifyWorkspaceM (\ w -> w { list = w.list { filterState = w.list.filterState { selectedFormat = mFmt } } })
            reloadDocumentsForCurrentFilter env

-- | 'ToggleFilterPinned' アクションを処理する: ピン留め文書のみ (@pinned=true@) 絞り込みを切り替える
handleToggleFilterPinned :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleFilterPinned env = do
    modifyWorkspaceM (\ w -> w { list = w.list { filterState = w.list.filterState { onlyPinned = not w.list.filterState.onlyPinned } } })
    reloadDocumentsForCurrentFilter env

-- | 'SelectFilterFolder' アクションを処理する: フォルダフィルタの変更 (すべて / 未分類ルート / 指定フォルダ)
handleSelectFilterFolder :: ClientEnv -> FolderSelection -> Effect () () ClientState ClientAction
handleSelectFilterFolder env nextSel = do
    modifyWorkspaceM (\ w -> w { list = w.list { filterState = w.list.filterState { folderSelection = nextSel } } })
    reloadDocumentsForCurrentFilter env

-- | 'ToggleFolderTreeExpand' アクションを処理する: フォルダ階層ツリーの指定親フォルダの折りたたみ／展開を切り替える
handleToggleFolderTreeExpand :: FolderPath -> Effect () () ClientState ClientAction
handleToggleFolderTreeExpand fp =
    modifyWorkspaceM (\ w -> w { organize = w.organize { collapsedFolders = toggleCollapsedFolder fp w.organize.collapsedFolders } })

-- | 'ToggleIncludeSubfolders' アクションを処理する: サブフォルダ含むオプションの変更
handleToggleIncludeSubfolders :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
handleToggleIncludeSubfolders env inc = do
    modifyWorkspaceM (\ w -> w { list = w.list { filterState = setFilterIncludeSubfolders inc w.list.filterState } })
    reloadDocumentsForCurrentFilter env

-- | 'ClearFilters' アクションを処理する: 検索・タグ・形式・ピン留め・フォルダフィルタの一括解除
handleClearFilters :: ClientEnv -> Effect () () ClientState ClientAction
handleClearFilters env = do
    modifyWorkspaceWithDeviceM $ \ d w ->
        ( d { lastError = Nothing }
        , w
            { list     = w.list
                { filterState = (setFilterStatus w.list.filterState.status defaultFilterState)
                { sortOrder = w.list.filterState.sortOrder
                }
                }
            , organize = w.organize { savedSearch = w.organize.savedSearch { listSearchMatches = Map.empty } }
            }
        )
    reloadDocumentsForCurrentFilter env

-- | 'ToggleSavedSearchForm' アクションを処理する: 保存済み検索の作成フォームを開閉する
handleToggleSavedSearchForm :: Effect () () ClientState ClientAction
handleToggleSavedSearchForm =
    modifyWorkspaceM $ \ w ->
        let nextOpen :: Bool
            nextOpen = not w.organize.savedSearch.isFormOpen
        in  w
            { organize = w.organize
                { savedSearch = w.organize.savedSearch
                    { isFormOpen           = nextOpen
                    , savedSearchNameInput = if nextOpen then w.organize.savedSearch.savedSearchNameInput else ""
                    }
                }
            }

-- | 'UpdateSavedSearchName' アクションを処理する: 保存済み検索の名前入力欄を更新する
handleUpdateSavedSearchName :: Text -> Effect () () ClientState ClientAction
handleUpdateSavedSearchName txt =
    modifyWorkspaceM (\ w -> w { organize = w.organize { savedSearch = w.organize.savedSearch { savedSearchNameInput = txt } } })

-- | 'SaveCurrentSearch' アクションを処理する: 現在の検索・絞込条件を保存済み検索（スマートビュー）として保存・同期する
handleSaveCurrentSearch :: ClientEnv -> Effect () () ClientState ClientAction
handleSaveCurrentSearch env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let oUi :: OrganizeUiMessages
            oUi = env.messages.organizeUi

            rawName :: Text
            rawName = Txt.strip ws.organize.savedSearch.savedSearchNameInput
        if Txt.null rawName || Txt.any Char.isControl rawName
            then modify (setAutoDismissNotice oUi.noticeSavedSearchNameEmpty)
            else if length ws.organize.savedSearch.savedSearches >= maxSavedSearchesCount
                then modify (setAutoDismissNotice oUi.noticeSavedSearchLimitReached)
                else do
                    let clippedName :: Text
                        clippedName = Txt.take maxSavedSearchNameLength rawName

                        existingIds :: Set Text
                        existingIds = Set.fromList (map (.id) ws.organize.savedSearch.savedSearches)

                        draftEntry :: SavedSearch
                        draftEntry = filterStateToSavedSearch "" clippedName ws.list.filterState

                        newId :: Text
                        newId = generateUniqueSavedSearchId existingIds draftEntry

                        savedEntry :: SavedSearch
                        savedEntry = SavedSearch
                            { id           = newId
                            , name         = draftEntry.name
                            , query        = draftEntry.query
                            , tagFilter    = draftEntry.tagFilter
                            , folderFilter = draftEntry.folderFilter
                            , format       = draftEntry.format
                            , pinned       = draftEntry.pinned
                            , sort         = draftEntry.sort
                            }
                    modify $ setAutoDismissNotice oUi.noticeSavedSearchSaved . modifyWorkspace
                        (\ w -> w
                            { organize = w.organize
                                { savedSearch = w.organize.savedSearch
                                { savedSearches        = w.organize.savedSearch.savedSearches <> [savedEntry]
                                , isFormOpen           = False
                                , savedSearchNameInput = ""
                                }
                                }
                            , account  = w.account
                                { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                                }
                            }
                        )
                    persistCurrentUserPrefs env
  where
    generateUniqueSavedSearchId :: Set Text -> SavedSearch -> Text
    generateUniqueSavedSearchId existing ss =
        let (tagsTxt, tagModeTxt, untaggedFlag) = case ss.tagFilter of
                TagFilterAll       -> ("", toText TagModeAnd, "0")
                TagFilterUntagged  -> ("", toText TagModeAnd, "1")
                TagFilterTags ts m -> (Txt.intercalate "," (map toText (tagSetToList ts)), toText m, "0")

            (folderTxt, unfolderedFlag) = case ss.folderFilter of
                FolderFilterAll       -> ("", "0")
                FolderFilterRoot      -> ("", "1")
                FolderFilterPath fp _ -> (toText fp, "0")

            seed :: Text
            seed = Txt.intercalate "|"
                [ ss.name
                , maybe "" toText ss.query
                , tagsTxt
                , tagModeTxt
                , untaggedFlag
                , folderTxt
                , unfolderedFlag
                , maybe "" toText ss.format
                , if ss.pinned then "1" else "0"
                , maybe "" toText ss.sort
                ]

            fnvHash :: Word64
            fnvHash = Txt.foldl'
                (\ acc ch -> (acc * 1099511628211) + fromIntegral (Char.ord ch))
                14695981039346656037
                seed

            baseId :: Text
            baseId = "ss-" <> Txt.pack (showHex fnvHash "")

            pick :: Int -> Text
            pick !n =
                let candidate :: Text
                    candidate = if n == 0 then baseId else baseId <> "-" <> Txt.pack (show n)
                in  if Set.member candidate existing then pick (n + 1) else candidate
        in  pick 0

-- | 'ApplySavedSearch' アクションを処理する: 指定 ID の保存済み検索を 1 クリックでフィルタへ適用して再検索する
handleApplySavedSearch :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleApplySavedSearch env targetId = do
    st <- get
    for_ (workspaceMaybe st >>= \ ws -> find (\ ss -> ss.id == targetId) ws.organize.savedSearch.savedSearches) $ \ ss -> do
        modifyWorkspaceWithDeviceM $ \ d w ->
            ( d { lastError = Nothing }
            , w { list = w.list { filterState = applySavedSearchToFilterState ss w.list.filterState } }
            )
        reloadDocumentsForCurrentFilter env

-- | 'DeleteSavedSearch' アクションを処理する: 指定 ID の保存済み検索を削除して永続化・同期する
handleDeleteSavedSearch :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleDeleteSavedSearch env targetId = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let nextSaved :: [SavedSearch]
            nextSaved = filter (\ ss -> ss.id /= targetId) ws.organize.savedSearch.savedSearches
        when (length nextSaved /= length ws.organize.savedSearch.savedSearches) $ do
            modify $ setAutoDismissNotice env.messages.organizeUi.noticeSavedSearchDeleted . modifyWorkspace
                (\ w -> w
                    { organize = w.organize { savedSearch = w.organize.savedSearch { savedSearches = nextSaved } }
                    , account  = w.account
                        { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq }
                        }
                    }
                )
            persistCurrentUserPrefs env

-- | 'TogglePinDocument' アクションを処理する: 指定稼働中文書のピン留め状態を切り替える (オンライン軽量 API / オフラインキュー両対応)
handleTogglePinDocument :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleTogglePinDocument env docId = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        let uid :: UserId
            uid = authModeUserId mode
        in  unless
                ( isSwrPending st
                    || Set.member docId ws.organize.pinningDocIds
                    || isSavingDocId docId st
                    || ws.editor.restoringRevisionDoc == Just docId
                    || isJust ws.editor.mutatingDocumentId
                    || ws.transfer.bulkTrash.isBulkTrashMutating
                    || ws.organize.bulkOrganize.isMutating
                    || ws.sync.syncingDocId == Just docId
                )
                $ case resolvePinTargetState docId ws of
                    Nothing -> pure ()
                    Just (_, True) -> pure () -- ゴミ箱内文書はピン留め不可
                    Just (currentPinned, False) -> do
                        let nextPinned :: Bool
                            nextPinned = not currentPinned
                        case authModeSession mode of
                            Just session
                                | st.device.networkStatus == NetworkOnline && not (isLocalDocumentId docId) -> do
                                    modifyWorkspaceWithDeviceM $ \ d w ->
                                        ( d { lastError = Nothing }
                                        , w { organize = w.organize { pinningDocIds = Set.insert docId w.organize.pinningDocIds } }
                                        )
                                    withAuthedApi env (\ api -> DocumentsAct . DocumentPinToggled st.device.authSessionSeq docId nextPinned <$> setDocumentPinned api session.csrfToken docId nextPinned)
                            _ ->
                                applyOfflinePinToggle env uid docId nextPinned

-- | 'DocumentPinToggled' アクションを処理する: @PUT /api/documents/{id}/pin@ の結果受信 (認証セッション世代番号, 文書 ID, 目標状態, 結果)
handleDocumentPinToggled ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Bool
    -> Either ApiClientError DocumentSummary
    -> Effect () () ClientState ClientAction
handleDocumentPinToggled env seqNo docId nextPinned eSummary =
    guardAuthResponse env seqNo eSummary $ do
        stBefore <- get
        case eSummary of
            Right updatedSummary -> do
                modify (applyDocumentPinned env.messages docId (Right updatedSummary))
                stAfter <- get
                for_ (workspaceWithMode stAfter) $ \ (modeAfter, wsAfter) -> do
                    let uid :: UserId
                        uid = authModeUserId modeAfter
                    io_ (env.offlineStore.broadcastTabEvent (TabDocPinned uid docId updatedSummary.isPinned))
                    case lruLookup docId wsAfter.cache.cachedDocLru of
                        Just cd ->
                            io_ $ do
                                now <- env.getCurrentUtcTime
                                _ <- env.offlineStore.putCachedDocument (CachedDocument cd.ownerId cd.document now)
                                pure ()
                        Nothing
                            | Map.member docId wsAfter.cache.cachedDocSummaries ->
                                io_ $ do
                                    eDisk <- env.offlineStore.getCachedDocument uid docId
                                    case eDisk of
                                        Right (Just diskCd) | diskCd.ownerId == uid -> do
                                            now <- env.getCurrentUtcTime
                                            _ <- env.offlineStore.putCachedDocument
                                                (CachedDocument uid (setDocPinned updatedSummary.isPinned diskCd.document) now)
                                            pure ()
                                        _ -> pure ()
                            | otherwise -> pure ()
                    for_ (Map.lookup docId wsAfter.sync.pendingSaves) $ \ ps ->
                        io_ $ do
                            eWrite <- env.offlineStore.putPendingSave ps
                            when (isRight eWrite) (env.offlineStore.broadcastTabEvent (TabPendingUpdated uid))
            Left err | isNetworkError err, Just uid <- currentUserId stBefore -> do
                modifyWorkspaceWithDeviceM $ \ d w ->
                    ( d { networkStatus = NetworkOffline }
                    , w { organize = w.organize { pinningDocIds = Set.delete docId w.organize.pinningDocIds } }
                    )
                applyOfflinePinToggle env uid docId nextPinned
                scheduleReconnectProbeIfOnline env
            Left err ->
                modify (applyDocumentPinned env.messages docId (Left err))

-- | 'OfflinePinSourceLoaded' アクションを処理する: オフラインピン切替時の IndexedDB 本文キャッシュ取得結果
handleOfflinePinSourceLoaded ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Bool
    -> Either Text (Maybe CachedDocument)
    -> Effect () () ClientState ClientAction
handleOfflinePinSourceLoaded env seqNo docId nextPinned eCached = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, _ws) ->
        when (seqNo == st.device.authSessionSeq) $ do
            modifyWorkspaceM (\ w -> w { organize = w.organize { pinningDocIds = Set.delete docId w.organize.pinningDocIds } })
            let uid :: UserId
                uid = authModeUserId mode
            case eCached of
                Right (Just cd)
                    | cd.ownerId == uid && not (isTrashed cd.document) ->
                        persistOfflinePinToggle env uid cd.document nextPinned
                _ ->
                    modifyDeviceM (\ d -> d { lastError = Just env.messages.organizeUi.errOfflinePinNotCached })

-- | 'DuplicateDocument' アクションを処理する: 指定稼働中文書を複製して新規文書として作成する (未保存変更があれば確認ダイアログ)
handleDuplicateDocument :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleDuplicateDocument env docId = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        if isSwrPending st
            || ws.list.isCreatingDocument
            || ws.list.isImportingDocument
            || isJust ws.organize.duplicatingDocId
            || isJust ws.editor.activeSave
            || isJust ws.editor.restoringRevisionDoc
            || isJust ws.editor.mutatingDocumentId
            || ws.transfer.bulkTrash.isBulkTrashMutating
            || ws.organize.bulkOrganize.isMutating
            then pure ()
            else case resolvePinTargetState docId ws of
                Just (_, True) -> pure () -- ゴミ箱内文書は複製不可
                _ ->
                    if isCurrentDocumentDirty st
                        then modifyWorkspaceM (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav (NavDuplicateDocument docId)) } })
                        else executeNavigation env (NavDuplicateDocument docId)

-- | 'DuplicateSourceLoaded' アクションを処理する: オンライン複製時の元文書 @GET /api/documents/{id}@ 取得結果
handleDuplicateSourceLoaded ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleDuplicateSourceLoaded env seqNo docId eDoc =
    guardAuthResponse env seqNo eDoc $ do
        st <- get
        for_ (workspaceWithMode st) $ \ (mode, ws) ->
            when (ws.organize.duplicatingDocId == Just docId) $
                let uid :: UserId
                    uid = authModeUserId mode
                in  case (authModeSession mode, eDoc) of
                        (Just session, Right sourceDoc) | not (isTrashed sourceDoc) ->
                            let effectiveSource :: Document
                                effectiveSource = case Map.lookup docId ws.sync.pendingSaves of
                                    Just ps | ps.ownerId == uid -> overlayPendingSaveOnDocument ps sourceDoc
                                    _                           -> sourceDoc
                            in  case buildDuplicateDocumentRequest env.messages.organizeUi.duplicateUntitledLabel env.messages.organizeUi.duplicateTitleSuffix effectiveSource of
                                Left vErr ->
                                    modifyWorkspaceWithDeviceM $ \ d w ->
                                        ( d { lastError = Just (formatValidationError env.messages vErr) }
                                        , w { organize = w.organize { duplicatingDocId = Nothing } }
                                        )
                                Right createReq ->
                                    withAuthedApi env (\ api -> DocumentsAct . DocumentDuplicated seqNo <$> createDocument api session.csrfToken createReq)
                        (_, Right _) ->
                            modifyWorkspaceM (\ w -> w { organize = w.organize { duplicatingDocId = Nothing } })
                        (_, Left err)
                            | isNetworkError err -> do
                                modifyDeviceM (\ d -> d { networkStatus = NetworkOffline })
                                duplicateDocumentOffline env uid docId
                                scheduleReconnectProbeIfOnline env
                            | otherwise ->
                                modifyWorkspaceWithDeviceM $ \ d w ->
                                    ( d { lastError = Just (formatApiClientError env.messages err) }
                                    , w { organize = w.organize { duplicatingDocId = Nothing } }
                                    )

-- | 'DocumentDuplicated' アクションを処理する: オンライン複製 @POST /api/documents@ の結果受信
handleDocumentDuplicated ::
       ClientEnv
    -> SessionSeq
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleDocumentDuplicated env seqNo eDoc =
    guardAuthResponse env seqNo eDoc $ do
        stBefore <- get
        for_ (workspaceWithMode stBefore) $ \ (modeBefore, wsBefore) -> case eDoc of
            Right doc -> do
                let shouldReloadList :: Bool
                    shouldReloadList = wsBefore.list.filterState.status == StatusTrashed
                modify $ \ s ->
                    let created :: ClientState
                        created = applyDocumentCreated env.messages (Right doc) s
                    in  setAutoDismissNotice env.messages.organizeUi.noticeDocumentDuplicated $ modifyWorkspaceWithDevice
                            (\ d w ->
                                ( d { routing = d.routing { pendingDeepLinkDocId = Nothing } }
                                , w
                                    { list     = w.list
                                        { pendingListReloadAfterCreate = False
                                        , filterState                  = if shouldReloadList then defaultFilterState else w.list.filterState
                                        }
                                    , organize = w.organize { duplicatingDocId = Nothing }
                                    }
                                )
                            )
                            created
                syncEditorFromCurrentState env False
                cacheDocumentLocally env doc
                syncBrowserUrl env HistoryPush (RouteDocument doc.id)
                when shouldReloadList (reloadDocumentsForCurrentFilter env)
                reloadTagsAndFolders env
                io_ (env.offlineStore.broadcastTabEvent (TabDocSaved (authModeUserId modeBefore) Nothing doc.id doc.revision))
                io_ (env.sendEditorCmd CmdFocus)
            Left err
                | isNetworkError err, Just srcId <- wsBefore.organize.duplicatingDocId -> do
                    modifyDeviceM (\ d -> d { networkStatus = NetworkOffline })
                    duplicateDocumentOffline env (authModeUserId modeBefore) srcId
                    scheduleReconnectProbeIfOnline env
                | otherwise ->
                    modifyWorkspaceWithDeviceM $ \ d w ->
                        ( d { lastError = Just (formatApiClientError env.messages err) }
                        , w { organize = w.organize { duplicatingDocId = Nothing } }
                        )

-- | 'OfflineDuplicateSourceLoaded' アクションを処理する: オフライン複製時の IndexedDB 本文キャッシュ取得結果
handleOfflineDuplicateSourceLoaded ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Either Text (Maybe CachedDocument)
    -> Effect () () ClientState ClientAction
handleOfflineDuplicateSourceLoaded env seqNo docId eCached = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when (seqNo == st.device.authSessionSeq && ws.organize.duplicatingDocId == Just docId) $
            let uid :: UserId
                uid = authModeUserId mode
            in  case eCached of
                    Right (Just cd)
                        | cd.ownerId == uid && not (isTrashed cd.document) ->
                            let effectiveDoc :: Document
                                effectiveDoc = case Map.lookup docId ws.sync.pendingSaves of
                                    Just ps | ps.ownerId == uid -> overlayPendingSaveOnDocument ps cd.document
                                    _                           -> cd.document
                            in  createLocalDuplicateFromDoc env uid effectiveDoc
                    _ ->
                        modifyWorkspaceWithDeviceM $ \ d w ->
                            ( d { lastError = Just env.messages.organizeUi.errOfflineDuplicateNotCached }
                            , w { organize = w.organize { duplicatingDocId = Nothing } }
                            )

-- | 'LocalDocumentDuplicated' アクションを処理する: オフライン複製ローカル文書の確定結果
handleLocalDocumentDuplicated ::
       ClientEnv
    -> SessionSeq
    -> Document
    -> PendingSyncSave
    -> Effect () () ClientState ClientAction
handleLocalDocumentDuplicated env seqNo localDoc pendingItem = do
    stBefore <- get
    for_ (workspaceMaybe stBefore) $ \ wsBefore ->
        when (seqNo == stBefore.device.authSessionSeq) $ do
            let fromTrash :: Bool
                fromTrash = wsBefore.list.filterState.status == StatusTrashed

                cachedRec :: CachedDocument
                cachedRec = CachedDocument
                    { ownerId  = pendingItem.ownerId
                    , document = localDoc
                    , cachedAt = pendingItem.queuedAt
                    }
            modify $ \ s ->
                let created :: ClientState
                    created = applyDocumentCreated env.messages (Right localDoc) s

                    base :: ClientState
                    base = setAutoDismissNotice env.messages.organizeUi.noticeDuplicatedOffline
                        $ insertCachedDocWithLru cachedRec
                        $ modifyWorkspaceWithDevice
                            (\ d w ->
                                ( d { routing = d.routing { pendingDeepLinkDocId = Nothing } }
                                , w
                                    { list     = w.list
                                        { pendingListReloadAfterCreate = False
                                        , filterState                  = if fromTrash then defaultFilterState else w.list.filterState
                                        }
                                    , organize = w.organize { duplicatingDocId = Nothing }
                                    , sync     = w.sync
                                        { pendingSaves         = enqueuePendingSave pendingItem w.sync.pendingSaves
                                        , pendingOfflineWrites = w.sync.pendingOfflineWrites + 1
                                        }
                                    }
                                )
                            )
                            created

                    withCounts :: ClientState
                    withCounts = modifyWorkspace
                        (\ w ->
                            let cachedFolderRes :: FolderListResponse
                                cachedFolderRes = collectFolderListFromSummaries pendingItem.ownerId w.list.filterState.status w.cache.cachedDocSummaries
                            in  w
                                { organize = w.organize
                                    { availableFolders     = cachedFolderRes.folders
                                    , folderCountsResponse = cachedFolderRes
                                    }
                                }
                        )
                        base
                in  if fromTrash
                        then
                            let activeSummaries :: [DocumentSummary]
                                activeSummaries = filterOfflineSummariesForState pendingItem.ownerId withCounts
                            in  modifyWorkspace
                                    (\ w -> w
                                        { list  = w.list
                                            { documentSummaries   = activeSummaries
                                            , totalDocuments      = length activeSummaries
                                            , documentsNextCursor = Nothing
                                            }
                                        , cache = w.cache { isServingOfflineCache = True }
                                        }
                                    )
                                    withCounts
                        else withCounts
            io $ do
                eCache <- env.offlineStore.putCachedDocument cachedRec
                eWrite <- env.offlineStore.putPendingSave pendingItem
                when (isRight eWrite) (env.offlineStore.broadcastTabEvent (TabPendingUpdated pendingItem.ownerId))
                let combined :: Either Text ()
                    combined = eWrite >> eCache
                pure (OfflineSyncAct (OfflineWriteChecked seqNo (Just localDoc.id) combined))
            syncBrowserUrl env HistoryPush (RouteDocument localDoc.id)
            syncEditorFromCurrentState env False
            io_ (env.sendEditorCmd CmdFocus)

-- | 'RequestOpenSearchResult' アクションを処理する: サイドバー検索結果クリック経由で文書を開き、
-- エディタ内検索への自動連携と本文先頭一致行ジャンプを設定する。
handleRequestOpenSearchResult :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleRequestOpenSearchResult env docId = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let parsed :: ParsedSearchQuery
            parsed = parseSearchQueryText (Txt.strip ws.list.filterState.searchInput)

            mJump :: Maybe PendingSearchJump
            mJump = case parsed.includeTerms of
                [] -> Nothing
                (firstTerm : _) ->
                    let mHitLine :: Maybe Int
                        mHitLine = fmap positiveIntValue (Map.lookup docId ws.organize.savedSearch.listSearchMatches >>= (.firstHitLine))
                    in  Just PendingSearchJump
                            { docId      = docId
                            , searchTerm = searchTermRaw firstTerm
                            , targetLine = mHitLine
                            }
        requestOpenDocumentWithJump env mJump docId
        stAfter <- get
        when (selectedDocId stAfter == Just docId && withWorkspaceOr False (isJust . (.organize.savedSearch.pendingSearchJump)) stAfter) $
            applyPendingSearchJumpIfMatched env

-- | 'RequestOpenDocument' アクションを処理する: 文書を開く要求 (未保存変更があれば確認ダイアログ)
handleRequestOpenDocument :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleRequestOpenDocument env = requestOpenDocumentWithJump env Nothing

-- | 'OpenInternalDocumentLink' アクションを処理する: プレビュー内リンクまたはバックリンク項目から対象文書へ SPA 遷移する (M67 Phase 3)
handleOpenInternalDocumentLink :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleOpenInternalDocumentLink = handleRequestOpenDocument

-- | 'OpenWikiLinkTitle' アクションを処理する: @[[文書タイトル]]@ リンクを現在保持中の文書一覧から解決して開く (M67 Phase 3)。
-- M73 Phase 1 で文書一覧が未読込状態だった場合は、オンライン時はタイトル語句のオンデマンド検索、
-- オフライン時は全件オフラインストアの遅延読込を経てから解決する。
handleOpenWikiLinkTitle :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleOpenWikiLinkTitle env rawTitle = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) -> case resolveWikiLinkTitleInState st rawTitle of
        Just targetId ->
            handleRequestOpenDocument env targetId
        Nothing
            | isJust (authModeSession mode)
                && st.device.networkStatus == NetworkOnline
                && not ws.account.workspaceLoad.listDataLoaded ->
                case (mkSearchQuery (Txt.strip rawTitle), mkListLimit maxListLimit) of
                    (Right mSearchQ, Right maxLim) -> do
                        let nextSeq :: ReqSeq WikiLinkLookupTag
                            nextSeq = nextReqSeq ws.account.workspaceLoad.wikiLinkLookupSeq

                            lookupQ :: DocumentListQuery
                            lookupQ = defaultDocumentListQuery
                                { status = StatusActive
                                , search = mSearchQ
                                , limit  = maxLim
                                }
                        modifyWorkspaceM (\ w -> w { account = w.account { workspaceLoad = w.account.workspaceLoad { wikiLinkLookupSeq = nextSeq } } })
                        withAuthedApi env (\ api -> DocumentsAct . WikiLinkLookupLoaded st.device.authSessionSeq nextSeq rawTitle <$> listDocuments api lookupQ)
                    _ ->
                        modify (setAutoDismissNotice (env.messages.editorToolsUi.backlinksUnresolvedNoticePrefix <> rawTitle))
            | not ws.account.workspaceLoad.fullOfflineStoreLoaded
                && (st.device.networkStatus == NetworkOffline || isNothing (authModeSession mode)) -> do
                modifyWorkspaceM (\ w -> w { account = w.account { workspaceLoad = w.account.workspaceLoad { pendingWikiLinkTitle = Just rawTitle } } })
                ensureFullOfflineStoreLoaded env
            | otherwise ->
                modify (setAutoDismissNotice (env.messages.editorToolsUi.backlinksUnresolvedNoticePrefix <> rawTitle))

-- | 'WikiLinkLookupLoaded' アクションを処理する: 一覧未読込時の @[[文書タイトル]]@ オンデマンド検索結果 (M73 Phase 1)。
handleWikiLinkLookupLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq WikiLinkLookupTag
    -> Text
    -> Either ApiClientError DocumentListResponse
    -> Effect () () ClientState ClientAction
handleWikiLinkLookupLoaded env seqNo lookupSeq rawTitle eResp =
    guardAuthResponse env seqNo eResp $ do
        st <- get
        for_ (workspaceMaybe st) $ \ ws ->
            when (ws.account.workspaceLoad.wikiLinkLookupSeq == lookupSeq) $ case eResp of
                Right resp ->
                    let targetNorm :: Text
                        targetNorm = normalizeDocLinkTitle rawTitle

                        matchedDocs :: [DocumentSummary]
                        matchedDocs =
                            sortOn (\ sm -> (Down sm.updatedAt, sm.id))
                                [ sm
                                | sm <- resp.documents
                                , not (isSummaryTrashed sm)
                                , normalizeDocLinkTitle (toText sm.title) == targetNorm
                                ]
                    in  case listToMaybe matchedDocs of
                            Just sm -> handleRequestOpenDocument env sm.id
                            Nothing -> modify (setAutoDismissNotice (env.messages.editorToolsUi.backlinksUnresolvedNoticePrefix <> rawTitle))
                Left err
                    | isNetworkError err && not ws.account.workspaceLoad.fullOfflineStoreLoaded -> do
                        modifyWorkspaceM (\ w -> w { account = w.account { workspaceLoad = w.account.workspaceLoad { pendingWikiLinkTitle = Just rawTitle } } })
                        ensureFullOfflineStoreLoaded env
                    | otherwise ->
                        modify (setAutoDismissNotice (env.messages.editorToolsUi.backlinksUnresolvedNoticePrefix <> rawTitle))

-- | 'RefreshDocumentBacklinks' アクションを処理する: 現在選択中文書のバックリンク一覧を再取得・再算出する (M67 Phase 3)
handleRefreshDocumentBacklinks :: ClientEnv -> Effect () () ClientState ClientAction
handleRefreshDocumentBacklinks env = do
    st <- get
    for_ (selectedDocumentMaybe st) (requestDocumentBacklinks env)

-- | 'BacklinksLoaded' アクションを処理する: @GET /api/documents/{id}/backlinks@ の結果受信 (M67 Phase 3)
handleBacklinksLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq BacklinksTag
    -> DocumentId
    -> Either ApiClientError BacklinksResponse
    -> Effect () () ClientState ClientAction
handleBacklinksLoaded env seqNo blSeq targetId eRes =
    guardAuthResponse env seqNo eRes $ do
        st <- get
        for_ (workspaceMaybe st) $ \ ws ->
            when (ws.drafts.backlinksState.backlinksSeq == blSeq && selectedDocId st == Just targetId) $
                case eRes of
                    Right resp ->
                        modifyWorkspaceM $ \ w -> w
                            { drafts = w.drafts
                                { backlinksState = w.drafts.backlinksState
                                { backlinksDocId = Just targetId
                                , backlinksData  = AsyncReady BacklinksData
                                    { items         = resp.backlinks
                                    , returnedCount = nonNegativeIntValue resp.returnedCount
                                    , truncated     = resp.truncated
                                    , fromCache     = False
                                    }
                                }
                                }
                            }
                    Left err
                        | isNetworkError err, Just curDoc <- selectedDocumentMaybe st ->
                            let fallback :: BacklinksResponse
                                fallback = computeOfflineBacklinksForState curDoc st
                            in  modifyWorkspaceM $ \ w -> w
                                { drafts = w.drafts
                                    { backlinksState = w.drafts.backlinksState
                                        { backlinksDocId = Just targetId
                                        , backlinksData  = AsyncReady BacklinksData
                                            { items         = fallback.backlinks
                                            , returnedCount = nonNegativeIntValue fallback.returnedCount
                                            , truncated     = fallback.truncated
                                            , fromCache     = True
                                            }
                                        }
                                    }
                                }
                        | otherwise ->
                            modifyWorkspaceM $ \ w -> w
                                { drafts = w.drafts
                                    { backlinksState = w.drafts.backlinksState
                                    { backlinksDocId = Just targetId
                                    , backlinksData  = failAsyncLoad () w.drafts.backlinksState.backlinksData
                                    }
                                    }
                                }

requestOpenDocumentWithJump :: ClientEnv -> Maybe PendingSearchJump -> DocumentId -> Effect () () ClientState ClientAction
requestOpenDocumentWithJump env mJump docId = do
    modifyWorkspaceM (\ w -> w { organize = w.organize { savedSearch = w.organize.savedSearch { pendingSearchJump = mJump } } })
    st <- get
    for_ (workspaceMaybe st) $ \ _ws ->
        if selectedDocId st == Just docId
            then do
                modifyWorkspaceWithDeviceM $ \ d w ->
                    ( d
                        { routing   = d.routing { pendingDeepLinkDocId = Nothing }
                        , lastError = Nothing
                        }
                    , w
                        { editor = w.editor
                            { openingDocumentId = Nothing
                            , mobilePane        = PaneEditor
                            }
                        }
                    )
                syncBrowserUrl env HistoryPush (RouteDocument docId)
                -- オフライン時はローカル保持中の文書を待ち時間なく即座に表示したまま完了し、
                -- オンラインかつ未編集時のみバックグラウンドでサーバ最新版へ非破壊リフレッシュする。
                refreshSelectedDocumentIfClean env
            else if isCurrentDocumentDirty st
                then modifyWorkspaceM (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav (NavOpenDocument docId)) } })
                else executeNavigation env (NavOpenDocument docId)

-- | 'SelectedDocumentRefreshed' アクションを処理する: 同一文書再オープン・手動更新時の選択中文書再取得結果受信 (認証セッション世代番号, リフレッシュ世代番号, 文書 ID, 結果)
handleSelectedDocumentRefreshed ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq DocRefreshTag
    -> DocumentId
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleSelectedDocumentRefreshed env seqNo refreshSeq docId eDoc =
    guardAuthResponse env seqNo eDoc $ do
        st <- get
        for_ (workspaceWithMode st) $ \ (mode, ws) -> case ws.editor.activeEditor of
            Just ed
                | refreshSeq == ws.editor.selectedRefreshSeq
                    && ed.selectedDoc.id == docId
                    && isNothing ws.editor.openingDocumentId ->
                    let uid :: UserId
                        uid = authModeUserId mode

                        curDoc :: Document
                        curDoc = ed.selectedDoc

                        hasLocalPending :: Bool
                        hasLocalPending = Map.member docId ws.sync.pendingSaves

                        isBusyOrDirty :: Bool
                        isBusyOrDirty =
                            isCurrentDocumentDirty st
                                || isDraftDirty curDoc ed.draft
                                || ed.hasPendingEditorBody
                                || isJust ws.editor.activeSave
                                || isJust ws.editor.mutatingDocumentId
                                || isJust ws.editor.restoringRevisionDoc
                                || isJust (conflictMergeMaybe st)
                                || ws.sync.syncingDocId == Just docId
                                || hasLocalPending
                    in  case eDoc of
                            Right doc -> do
                                unless hasLocalPending (cacheDocumentLocally env doc)
                                unless isBusyOrDirty $ do
                                    let bodyChanged :: Bool
                                        bodyChanged =
                                            curDoc.body /= doc.body || ed.draft.body /= doc.body

                                        editorConfigChanged :: Bool
                                        editorConfigChanged =
                                            curDoc.deletedAt /= doc.deletedAt
                                                || curDoc.format /= doc.format

                                        metaChanged :: Bool
                                        metaChanged =
                                            curDoc.title /= doc.title
                                                || curDoc.folder /= doc.folder
                                                || curDoc.tags /= doc.tags
                                                || curDoc.isPinned /= doc.isPinned
                                                || curDoc.revision /= doc.revision
                                                || curDoc.updatedAt /= doc.updatedAt

                                        docChanged :: Bool
                                        docChanged = bodyChanged || editorConfigChanged || metaChanged

                                        reconcileRes :: DraftReconcileResult
                                        reconcileRes = reconcileDocumentWithDraft doc (Map.lookup doc.id ws.drafts.storedDrafts)

                                        clearCacheNotice :: Maybe StatusNotice -> Maybe StatusNotice
                                        clearCacheNotice mNotice = case mNotice of
                                            Just n | n.message == env.messages.noticeOpenedFromCache -> Nothing
                                            _                                                        -> mNotice
                                    if not docChanged && reconcileRes == NoLocalDraft
                                        then modifyDeviceM $ \ d -> d
                                            { connectionStatus = ConnOnline
                                            , networkStatus    = NetworkOnline
                                            , statusNotice     = clearCacheNotice d.statusNotice
                                            }
                                        else do
                                            modify $ \ s ->
                                                let summary :: DocumentSummary
                                                    summary = toDocumentSummary doc
                                                in  case reconcileRes of
                                                        RestoreLocalDraft sd ->
                                                            let restoredDraft :: EditorDraft
                                                                restoredDraft = editorDraftFromStored sd
                                                            in  setAutoDismissNotice env.messages.noticeDraftRestored $ syncAllDirtyFlags $ modifyWorkspaceWithDevice
                                                                    (\ d w ->
                                                                        let presentInList :: Bool
                                                                            presentInList = any (\ item -> item.id == doc.id) w.list.documentSummaries

                                                                            nextSummaries :: [DocumentSummary]
                                                                            nextSummaries
                                                                                | not presentInList = w.list.documentSummaries
                                                                                | matchesDocumentStatus w.list.filterState.status doc.deletedAt =
                                                                                    sortDocumentSummaries w.list.filterState.sortOrder
                                                                                        (summary : filter (\ item -> item.id /= doc.id) w.list.documentSummaries)
                                                                                | otherwise =
                                                                                    filter (\ item -> item.id /= doc.id) w.list.documentSummaries

                                                                            removedCount :: Int
                                                                            removedCount = max 0 (length w.list.documentSummaries - length nextSummaries)

                                                                            nextTotal :: Int
                                                                            nextTotal = max 0 (w.list.totalDocuments - removedCount)

                                                                            nextHistory :: RevisionHistoryState
                                                                            nextHistory =
                                                                                if w.tools.revisionHistory.isOpen
                                                                                    then w.tools.revisionHistory
                                                                                    else resetRevisionHistory w.tools.revisionHistory
                                                                        in  ( d
                                                                                { editorSyncVersion = d.editorSyncVersion + 1
                                                                                , connectionStatus  = ConnOnline
                                                                                , networkStatus     = NetworkOnline
                                                                                }
                                                                            , w
                                                                                { list   = w.list
                                                                                    { documentSummaries = nextSummaries
                                                                                    , totalDocuments    = nextTotal
                                                                                    }
                                                                                , editor = w.editor
                                                                                    { activeEditor = Just (mkActiveEditor doc restoredDraft (computeTextStats (toText restoredDraft.body)))
                                                                                    }
                                                                                , drafts = w.drafts
                                                                                    { draftSyncState     = DraftSyncSaved sd.savedAt
                                                                                    , restoredDraftDocId = Just doc.id
                                                                                    , staleDraftPrompt   = Nothing
                                                                                    }
                                                                                , tools  = w.tools { revisionHistory = nextHistory }
                                                                                }
                                                                            )
                                                                    )
                                                                    s
                                                        _ ->
                                                            modifyWorkspaceWithDevice
                                                                (\ d w ->
                                                                    let presentInList :: Bool
                                                                        presentInList = any (\ item -> item.id == doc.id) w.list.documentSummaries

                                                                        nextSummaries :: [DocumentSummary]
                                                                        nextSummaries
                                                                            | not presentInList = w.list.documentSummaries
                                                                            | matchesDocumentStatus w.list.filterState.status doc.deletedAt =
                                                                                sortDocumentSummaries w.list.filterState.sortOrder
                                                                                    (summary : filter (\ item -> item.id /= doc.id) w.list.documentSummaries)
                                                                            | otherwise =
                                                                                filter (\ item -> item.id /= doc.id) w.list.documentSummaries

                                                                        removedCount :: Int
                                                                        removedCount = max 0 (length w.list.documentSummaries - length nextSummaries)

                                                                        nextTotal :: Int
                                                                        nextTotal = max 0 (w.list.totalDocuments - removedCount)

                                                                        nextHistory :: RevisionHistoryState
                                                                        nextHistory =
                                                                            if w.tools.revisionHistory.isOpen
                                                                                then w.tools.revisionHistory
                                                                                else resetRevisionHistory w.tools.revisionHistory

                                                                        nextStoredDrafts :: Map DocumentId StoredDraft
                                                                        nextStoredDrafts = case reconcileRes of
                                                                            RedundantLocalDraft -> Map.delete doc.id w.drafts.storedDrafts
                                                                            _                   -> w.drafts.storedDrafts

                                                                        nextStalePrompt :: Maybe StoredDraft
                                                                        nextStalePrompt = case reconcileRes of
                                                                            PromptStaleLocalDraft sd -> Just sd
                                                                            _                        -> Nothing

                                                                        nextEditor :: Maybe ActiveEditor
                                                                        nextEditor = Just $ case w.editor.activeEditor of
                                                                            Just curEd | not bodyChanged ->
                                                                                curEd
                                                                                    { selectedDoc          = doc
                                                                                    , draft                = draftFromDocument doc
                                                                                    , bodyDirty            = False
                                                                                    , metaDirty            = False
                                                                                    , hasPendingEditorBody = False
                                                                                    }
                                                                            _ -> mkCleanActiveEditor doc
                                                                    in  ( d
                                                                            { editorSyncVersion =
                                                                                if bodyChanged || editorConfigChanged
                                                                                    then d.editorSyncVersion + 1
                                                                                    else d.editorSyncVersion
                                                                            , connectionStatus  = ConnOnline
                                                                            , networkStatus     = NetworkOnline
                                                                            , statusNotice      = clearCacheNotice d.statusNotice
                                                                            }
                                                                        , w
                                                                            { list   = w.list
                                                                                { documentSummaries = nextSummaries
                                                                                , totalDocuments    = nextTotal
                                                                                }
                                                                            , editor = w.editor { activeEditor = nextEditor }
                                                                            , drafts = w.drafts
                                                                                { storedDrafts     = nextStoredDrafts
                                                                                , staleDraftPrompt = nextStalePrompt
                                                                                }
                                                                            , tools  = w.tools { revisionHistory = nextHistory }
                                                                            }
                                                                        )
                                                                )
                                                                s
                                            case reconcileRes of
                                                RestoreLocalDraft{} ->
                                                    syncEditorFromCurrentState env True
                                                RedundantLocalDraft -> do
                                                    io_ (env.draftStorage.deleteStoredDraft uid doc.id)
                                                    when (bodyChanged || editorConfigChanged) $
                                                        syncEditorFromCurrentState env bodyChanged
                                                _ ->
                                                    when (bodyChanged || editorConfigChanged) $
                                                        syncEditorFromCurrentState env bodyChanged
                                            stAfter <- get
                                            when (docChanged && withWorkspaceOr False (\ w -> w.tools.revisionHistory.isOpen && w.tools.revisionHistory.documentId == Just doc.id) stAfter) $
                                                loadRevisionListForDocument env doc.id False
                            Left err
                                | isNotFoundError err && not isBusyOrDirty -> do
                                    let mOrphanDraft :: Maybe StoredDraft
                                        mOrphanDraft = Map.lookup docId ws.drafts.storedDrafts
                                    modify $ \ s ->
                                        modifyWorkspaceWithDevice
                                            (\ d w ->
                                                let remaining :: [DocumentSummary]
                                                    remaining = filter (\ item -> item.id /= docId) w.list.documentSummaries

                                                    removedCount :: Int
                                                    removedCount = max 0 (length w.list.documentSummaries - length remaining)
                                                in  ( d
                                                        { statusNotice = Nothing
                                                        , lastError    = Just (formatApiClientError env.messages err)
                                                        }
                                                    , w
                                                        { list   = w.list
                                                            { documentSummaries = remaining
                                                            , totalDocuments    = max 0 (w.list.totalDocuments - removedCount)
                                                            }
                                                        , editor = w.editor { mobilePane = PaneList }
                                                        , drafts = w.drafts
                                                            { storedDrafts   = case mOrphanDraft of
                                                            Just _  -> w.drafts.storedDrafts
                                                            Nothing -> Map.delete docId w.drafts.storedDrafts
                                                            , orphanedDrafts = case mOrphanDraft of
                                                            Just sd -> Map.insert docId sd w.drafts.orphanedDrafts
                                                            Nothing -> w.drafts.orphanedDrafts
                                                            }
                                                        , cache  = w.cache
                                                            { cachedDocLru       = lruDelete docId w.cache.cachedDocLru
                                                            , cachedDocSummaries = Map.delete docId w.cache.cachedDocSummaries
                                                            }
                                                        , tools  = w.tools
                                                            { quickPalette = w.tools.quickPalette { recentDocIds = removeMruItem docId w.tools.quickPalette.recentDocIds }
                                                            }
                                                        }
                                                    )
                                            )
                                            (clearSelectedDocumentState s)
                                    io_ $ do
                                        env.offlineStore.deleteCachedDocument uid docId
                                        env.offlineStore.clearPwaLastOpenedDoc (toText st.device.routing.appBasePath) (Just uid) (Just docId)
                                        when (isNothing mOrphanDraft) $ do
                                            env.draftStorage.deleteStoredDraft uid docId
                                            env.offlineStore.deleteSessionDocUiState (toText st.device.routing.appBasePath) uid docId
                                    resetEditorForDocumentLeave env
                                    syncBrowserUrl env HistoryReplace RouteHome
                                | otherwise ->
                                    -- ネットワーク一時断等の場合は、すでに開いているローカル保持版を維持する。
                                    pure ()
            _ -> pure ()

-- | 'DocumentLoaded' アクションを処理する: @GET /api/documents/{id}@ の結果受信 (認証セッション世代番号, 文書 ID, 結果)
handleDocumentLoaded ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleDocumentLoaded env seqNo docId eDoc =
    guardAuthResponse env seqNo eDoc $ do
        stBefore <- get
        for_ (workspaceWithMode stBefore) $ \ (modeBefore, wsBefore) -> do
            let uid :: UserId
                uid = authModeUserId modeBefore

                isCurrentOpen :: Bool
                isCurrentOpen = wsBefore.editor.openingDocumentId == Just docId

                mHistoryMode :: Maybe HistoryMode
                mHistoryMode = stBefore.device.routing.openingHistoryMode

                wasDeepLink :: Bool
                wasDeepLink = stBefore.device.routing.openingFromDeepLink
            if isCurrentOpen && wsBefore.account.workspaceLoad.pendingDocBootstrapId == Just docId
                then modifyWorkspaceM $ \ w -> w
                    { account = w.account
                        { workspaceLoad = w.account.workspaceLoad
                        { deferredDocLoadResp = Just (seqNo, docId, eDoc)
                        }
                        }
                    }
                else case eDoc of
                    Right serverDoc -> do
                        let mPending :: Maybe PendingSyncSave
                            mPending = Map.lookup docId wsBefore.sync.pendingSaves

                            doc :: Document
                            doc = maybe serverDoc (`applyPendingSaveToDocument` serverDoc) mPending

                            shouldCleanRedundant :: Bool
                            shouldCleanRedundant =
                                isCurrentOpen
                                    && reconcileDocumentWithDraft doc (Map.lookup doc.id wsBefore.drafts.storedDrafts) == RedundantLocalDraft
                        modify $ modifyDevice (\ d -> d { connectionStatus = ConnOnline, networkStatus = NetworkOnline })
                            . applyDocumentLoaded env.messages docId (Right doc)
                        when (isNothing mPending) (cacheDocumentLocally env doc)
                        when shouldCleanRedundant $
                            io_ (env.draftStorage.deleteStoredDraft uid docId)
                        when isCurrentOpen $
                            for_ mHistoryMode (\ mode -> syncBrowserUrl env mode (RouteDocument doc.id))
                        if isCurrentOpen
                            then do
                                syncEditorForOpen env False
                                schedulePostOpenIdleHydration env
                            else syncEditorFromCurrentState env False
                    Left err
                        | isNetworkError err, isCurrentOpen, Just cached <- lruLookup docId wsBefore.cache.cachedDocLru, cached.ownerId == uid -> do
                            let wasAutoOpen :: Bool
                                wasAutoOpen = wsBefore.editor.autoOpeningDraftId == Just docId

                                effectiveDoc :: Document
                                effectiveDoc = maybe cached.document (`applyPendingSaveToDocument` cached.document) (Map.lookup docId wsBefore.sync.pendingSaves)
                            modify $ \ s ->
                                let opened :: ClientState
                                    opened = applyDocumentLoaded env.messages docId (Right effectiveDoc) (touchCachedDoc docId s)
                                in  if wasAutoOpen
                                        then opened
                                        else setAutoDismissNoticeIfEmpty env.messages.noticeOpenedFromCache opened
                            for_ mHistoryMode (\ mode -> syncBrowserUrl env mode (RouteDocument effectiveDoc.id))
                            syncEditorForOpen env False
                            schedulePostOpenIdleHydration env
                        | isNetworkError err
                            , isCurrentOpen
                            , Map.member docId wsBefore.cache.cachedDocSummaries || Map.member docId wsBefore.sync.pendingSaves ->
                            let wasAutoOpen :: Bool
                                wasAutoOpen = wsBefore.editor.autoOpeningDraftId == Just docId
                            in  io (OfflineSyncAct . CachedDocumentLoaded seqNo docId wasAutoOpen (Just err) <$> env.offlineStore.getCachedDocument uid docId)
                        | otherwise -> do
                            when (isNotFoundError err) $ do
                                let appBase :: Text
                                    appBase = toText stBefore.device.routing.appBasePath

                                    hasLocalPendingOrDraft :: Bool
                                    hasLocalPendingOrDraft =
                                        Map.member docId wsBefore.sync.pendingSaves
                                            || Map.member docId wsBefore.drafts.storedDrafts
                                io_ $ do
                                    env.offlineStore.clearPwaLastOpenedDoc appBase (Just uid) (Just docId)
                                    unless hasLocalPendingOrDraft $
                                        env.offlineStore.deleteSessionDocUiState appBase uid docId
                            modify (applyDocumentLoaded env.messages docId (Left err))
                            if isCurrentOpen && wasDeepLink
                                then reconcileFailedDeepLinkRoute env
                                else syncEditorFromCurrentState env False

-- | 'RequestCreateDocument' アクションを処理する: 新規文書作成要求 (未保存変更があれば確認ダイアログ)
handleRequestCreateDocument :: ClientEnv -> Effect () () ClientState ClientAction
handleRequestCreateDocument env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        if isSwrPending st || ws.list.isCreatingDocument || ws.list.isImportingDocument || isJust ws.organize.duplicatingDocId || ws.organize.bulkOrganize.isMutating || ws.transfer.bulkTrash.isBulkTrashMutating
            then pure ()
            else if isCurrentDocumentDirty st
                then modifyWorkspaceM (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav NavCreateDocument) } })
                else executeNavigation env NavCreateDocument

-- | 'RequestCreateDocumentInFolder' アクションを処理する: 指定フォルダ配下への新規文書作成要求 (M66)
handleRequestCreateDocumentInFolder :: ClientEnv -> FolderPath -> Effect () () ClientState ClientAction
handleRequestCreateDocumentInFolder env targetFolder = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        if isSwrPending st || ws.list.isCreatingDocument || ws.list.isImportingDocument || isJust ws.organize.duplicatingDocId || ws.organize.bulkOrganize.isMutating || ws.transfer.bulkTrash.isBulkTrashMutating
            then pure ()
            else if isCurrentDocumentDirty st
                then modifyWorkspaceM (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav (NavCreateInFolder targetFolder)) } })
                else executeNavigation env (NavCreateInFolder targetFolder)

-- | 'DocumentCreated' アクションを処理する: @POST /api/documents@ の結果受信 (認証セッション世代番号, 結果)
handleDocumentCreated ::
       ClientEnv
    -> SessionSeq
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleDocumentCreated env seqNo eDoc =
    guardAuthResponse env seqNo eDoc $ do
        stBefore <- get
        for_ (workspaceMaybe stBefore) $ \ wsBefore -> do
            let mPendingFolder :: Maybe FolderPath
                mPendingFolder = wsBefore.organize.bulkOrganize.pendingCreateFolder

                mPendingTplReq :: Maybe CreateDocumentRequest
                mPendingTplReq = wsBefore.tools.templateModal.pendingCreateReq
            case eDoc of
                Left err | isNetworkError err -> do
                    modifyWorkspaceWithDeviceM $ \ d w ->
                        ( d { networkStatus = NetworkOffline }
                        , w
                            { list     = w.list
                                { isCreatingDocument           = False
                                , pendingListReloadAfterCreate = False
                                }
                            , organize = w.organize { bulkOrganize = w.organize.bulkOrganize { pendingCreateFolder = Nothing } }
                            }
                        )
                    case mPendingTplReq of
                        Just tplReq -> createLocalOfflineDocumentFromRequest env tplReq
                        Nothing     -> createLocalOfflineDocumentWithFolder env mPendingFolder
                    scheduleReconnectProbeIfOnline env
                _ -> do
                    let fromTrashReload :: Bool
                        fromTrashReload = wsBefore.list.pendingListReloadAfterCreate

                        shouldReloadList :: Bool
                        shouldReloadList = fromTrashReload || wsBefore.list.isLoadingDocuments
                    modify $ \ s ->
                        let base :: ClientState
                            base = modifyWorkspace
                                (\ w -> w
                                    { list     = w.list { pendingListReloadAfterCreate = False }
                                    , organize = w.organize { bulkOrganize = w.organize.bulkOrganize { pendingCreateFolder = Nothing } }
                                    , tools    = w.tools { templateModal = w.tools.templateModal { pendingCreateReq = Nothing } }
                                    }
                                )
                                (applyDocumentCreated env.messages eDoc s)
                            withNotice :: ClientState
                            withNotice = case (eDoc, mPendingTplReq) of
                                (Right _, Just _) -> setAutoDismissNotice env.messages.templateUi.noticeDocCreatedFromTemplate base
                                _                 -> base
                        in  case eDoc of
                                Right _ | fromTrashReload -> modifyWorkspace (\ w -> w { list = w.list { filterState = defaultFilterState } }) withNotice
                                _                         -> withNotice
                    syncEditorFromCurrentState env False
                    case eDoc of
                        Right doc -> do
                            modifyDeviceM (\ d -> d { routing = d.routing { pendingDeepLinkDocId = Nothing } })
                            cacheDocumentLocally env doc
                            syncBrowserUrl env HistoryPush (RouteDocument doc.id)
                            when shouldReloadList (reloadDocumentsForCurrentFilter env)
                            reloadTagsAndFolders env
                            io_ (env.sendEditorCmd CmdFocus)
                        Left _ -> pure ()

-- | 'LocalDocumentCreated' アクションを処理する: オフライン新規文書作成の確定結果 (認証セッション世代番号, 仮文書, 未同期作成キュー項目)
handleLocalDocumentCreated ::
       ClientEnv
    -> SessionSeq
    -> Document
    -> PendingSyncSave
    -> Effect () () ClientState ClientAction
handleLocalDocumentCreated env seqNo localDoc pendingItem = do
    stBefore <- get
    for_ (workspaceMaybe stBefore) $ \ wsBefore ->
        when (seqNo == stBefore.device.authSessionSeq) $ do
            let fromTrash :: Bool
                fromTrash = wsBefore.list.filterState.status == StatusTrashed

                createdNotice :: Text
                createdNotice =
                    if isJust wsBefore.tools.templateModal.pendingCreateReq
                        then env.messages.templateUi.noticeDocCreatedOfflineTpl
                        else env.messages.noticeCreatedOffline

                cachedRec :: CachedDocument
                cachedRec = CachedDocument
                    { ownerId  = pendingItem.ownerId
                    , document = localDoc
                    , cachedAt = pendingItem.queuedAt
                    }
            modify $ \ s ->
                let created :: ClientState
                    created = applyDocumentCreated env.messages (Right localDoc) s

                    base :: ClientState
                    base = setAutoDismissNotice createdNotice
                        $ insertCachedDocWithLru cachedRec
                        $ modifyWorkspaceWithDevice
                            (\ d w ->
                                ( d { routing = d.routing { pendingDeepLinkDocId = Nothing } }
                                , w
                                    { list     = w.list
                                        { pendingListReloadAfterCreate = False
                                        , filterState                  = if fromTrash then defaultFilterState else w.list.filterState
                                        }
                                    , organize = w.organize { bulkOrganize = w.organize.bulkOrganize { pendingCreateFolder = Nothing } }
                                    , sync     = w.sync
                                        { pendingSaves         = enqueuePendingSave pendingItem w.sync.pendingSaves
                                        , pendingOfflineWrites = w.sync.pendingOfflineWrites + 1
                                        }
                                    , tools    = w.tools { templateModal = w.tools.templateModal { pendingCreateReq = Nothing } }
                                    }
                                )
                            )
                            created

                    withCounts :: ClientState
                    withCounts = modifyWorkspace
                        (\ w ->
                            let cachedFolderRes :: FolderListResponse
                                cachedFolderRes = collectFolderListFromSummaries pendingItem.ownerId w.list.filterState.status w.cache.cachedDocSummaries
                            in  w
                                { organize = w.organize
                                    { availableFolders     = cachedFolderRes.folders
                                    , folderCountsResponse = cachedFolderRes
                                    }
                                }
                        )
                        base
                in  if fromTrash
                        then
                            let activeSummaries :: [DocumentSummary]
                                activeSummaries = filterOfflineSummariesForState pendingItem.ownerId withCounts
                            in  modifyWorkspace
                                    (\ w -> w
                                        { list  = w.list
                                            { documentSummaries   = activeSummaries
                                            , totalDocuments      = length activeSummaries
                                            , documentsNextCursor = Nothing
                                            }
                                        , cache = w.cache { isServingOfflineCache = True }
                                        }
                                    )
                                    withCounts
                        else withCounts
            io $ do
                eCache <- env.offlineStore.putCachedDocument cachedRec
                eWrite <- env.offlineStore.putPendingSave pendingItem
                when (isRight eWrite) (env.offlineStore.broadcastTabEvent (TabPendingUpdated pendingItem.ownerId))
                let combined :: Either Text ()
                    combined = eWrite >> eCache
                pure (OfflineSyncAct (OfflineWriteChecked seqNo (Just localDoc.id) combined))
            syncBrowserUrl env HistoryPush (RouteDocument localDoc.id)
            syncEditorFromCurrentState env False
            io_ (env.sendEditorCmd CmdFocus)

-- | 'ReturnToList' アクションを処理する: モバイルで一覧画面へ戻る要求 (未保存変更があれば確認ダイアログ)
handleReturnToList :: ClientEnv -> Effect () () ClientState ClientAction
handleReturnToList env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, _ws) ->
        if isCurrentDocumentDirty st
            then modifyWorkspaceM (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav NavReturnToList) } })
            else do
                flushSelectedCursorPosition env
                io_ (env.offlineStore.clearPwaLastOpenedDoc (toText st.device.routing.appBasePath) (Just (authModeUserId mode)) Nothing)
                modify $ closeModalIf (\ m -> m == ModalExport || m == ModalCommandPalette)
                    . modifyWorkspaceWithDevice
                        (\ d w ->
                            ( d { routing = d.routing { pendingDeepLinkDocId = Nothing } }
                            , w { editor = w.editor { mobilePane = PaneList } }
                            )
                        )
                syncBrowserUrl env HistoryPush RouteHome
                ensureSidebarWorkspaceLoaded env

-- | 'ConfirmDiscardNavigation' アクションを処理する: 未保存変更破棄を確認して保留中の遷移を実行する
handleConfirmDiscardNavigation :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmDiscardNavigation env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, _ws) ->
        let uid :: UserId
            uid = authModeUserId mode
        in  case pendingNavigationMaybe st of
                Just NavImportDocument -> do
                    -- インポートはファイルピッカーでキャンセルされ得るため、この時点ではドラフトと
                    -- Undo 履歴を破棄せず、実際にインポートが成功して新規文書へ切り替わるときに破棄する。
                    let mDiscardDocId :: Maybe DocumentId
                        mDiscardDocId = selectedDocId st
                    modify $ clearConfirmIf isConfirmPendingNav . modifyWorkspace
                        (\ w -> w
                            { ui      = w.ui
                                { pendingNavAfterSave       = Nothing
                                , pendingImportDiscardDocId = mDiscardDocId
                                }
                            , account = w.account { workspaceLoad = w.account.workspaceLoad { logoutProtectedWarning = False } }
                            }
                        )
                    executeNavigation env NavImportDocument
                Just (NavDropImport pickRes unsupNames) -> do
                    let mDiscardDocId :: Maybe DocumentId
                        mDiscardDocId = selectedDocId st
                    modify $ clearConfirmIf isConfirmPendingNav . modifyWorkspace
                        (\ w -> w
                            { ui      = w.ui
                                { pendingNavAfterSave       = Nothing
                                , pendingImportDiscardDocId = mDiscardDocId
                                }
                            , account = w.account { workspaceLoad = w.account.workspaceLoad { logoutProtectedWarning = False } }
                            }
                        )
                    executeNavigation env (NavDropImport pickRes unsupNames)
                Just NavLogout
                    | isOfflineLogoutContext st ->
                        finalizeLocalLogout env (Just uid) NoticeSticky env.messages.noticeOfflineLocalLoggedOut
                mNav -> do
                    let mDiscardDocId :: Maybe DocumentId
                        mDiscardDocId = selectedDocId st

                        shouldRevertDraft :: Bool
                        shouldRevertDraft = case mNav of
                            Just NavRecoverOrphanedDraft{}  -> True
                            Just NavApplyConflictLocal{}    -> True
                            Just NavRecoverConflictAsNew{}  -> True
                            Just NavSaveMergedAsNew         -> True
                            Just NavLogout                  -> True
                            Just NavPopStateRoute{}            -> True
                            Just NavPopStateInvalidShared{}    -> True
                            Just NavLaunchQueueRoute{}         -> True
                            Just NavLaunchQueueInvalidShared{} -> True
                            _                                  -> False
                    modify $ \ s ->
                        let base :: ClientState
                            base = clearConfirmIf isConfirmPendingNav $ modifyWorkspace
                                (\ w -> w
                                    { drafts  = w.drafts
                                        { storedDrafts       = maybe w.drafts.storedDrafts (`Map.delete` w.drafts.storedDrafts) mDiscardDocId
                                        , draftSyncState     = DraftSyncIdle
                                        , restoredDraftDocId = Nothing
                                        , staleDraftPrompt   = Nothing
                                        }
                                    , ui      = w.ui
                                        { pendingNavAfterSave       = Nothing
                                        , pendingImportDiscardDocId = Nothing
                                        }
                                    , account = w.account { workspaceLoad = w.account.workspaceLoad { logoutProtectedWarning = False } }
                                    }
                                )
                                s
                        in  if shouldRevertDraft
                                then modifyWorkspaceWithDevice
                                    (\ d w ->
                                        ( d { editorSyncVersion = d.editorSyncVersion + 1 }
                                        , w { editor = w.editor { activeEditor = fmap (mkCleanActiveEditor . (.selectedDoc)) w.editor.activeEditor } }
                                        )
                                    )
                                    base
                                else base
                    for_ mDiscardDocId (io_ . env.draftStorage.deleteStoredDraft uid)
                    when shouldRevertDraft (syncEditorFromCurrentState env True)
                    for_ mNav (executeNavigation env)

-- | 'CancelPendingNavigation' アクションを処理する: 未保存変更破棄の確認ダイアログを閉じる
handleCancelPendingNavigation :: ClientEnv -> Effect () () ClientState ClientAction
handleCancelPendingNavigation env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        abortPendingNavHandle env (pendingNavigationMaybe st)
        abortPendingNavHandle env (fmap snd ws.ui.pendingNavAfterSave)
        modify $ clearConfirmIf isConfirmPendingNav . modifyWorkspace
            (\ w -> w
                { organize = w.organize { savedSearch = w.organize.savedSearch { pendingSearchJump = Nothing } }
                , ui       = w.ui { pendingNavAfterSave = Nothing }
                , account  = w.account { workspaceLoad = w.account.workspaceLoad { logoutProtectedWarning = False } }
                }
            )

-- | 'ConfirmSaveAndNavigate' アクションを処理する: 未保存変更を保存してから保留中の遷移を実行する
handleConfirmSaveAndNavigate :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmSaveAndNavigate env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        unless (isSwrPending st) $ case pendingNavigationMaybe st of
            Nothing -> pure ()
            Just NavLogout
                | isOfflineLogoutContext st -> pure ()
            Just nav ->
                case ws.editor.activeEditor of
                    Just ed
                        | isCurrentDocumentDirty st || isDraftDirty ed.selectedDoc ed.draft ->
                            let doc :: Document
                                doc = ed.selectedDoc

                                mergeAllowsSave :: Bool
                                mergeAllowsSave = case conflictMergeMaybe st of
                                    Nothing -> True
                                    Just (MergeReady ms) ->
                                        nav == NavSaveMergedAsNew && not ms.isSavingMerge && not ms.isSavingAsNew
                                    Just MergeLoading{} -> False
                            in  if not (isTrashed doc)
                                    && isNothing ws.editor.activeSave
                                    && isNothing ws.editor.restoringRevisionDoc
                                    && mergeAllowsSave
                                    && ws.sync.syncingDocId /= Just doc.id
                                    then do
                                        modify $ clearConfirmIf isConfirmPendingNav . modifyWorkspace
                                            (\ w -> w
                                                { ui      = w.ui
                                                    { pendingNavAfterSave       = Just (doc.id, nav)
                                                    , pendingImportDiscardDocId = Nothing
                                                    }
                                                , account = w.account { workspaceLoad = w.account.workspaceLoad { logoutProtectedWarning = False } }
                                                }
                                            )
                                        triggerSaveCurrentDocument env
                                    else do
                                        abortPendingNavHandle env (Just nav)
                                        modify $ clearConfirmIf isConfirmPendingNav . modifyWorkspace
                                            (\ w -> w
                                                { organize = w.organize { savedSearch = w.organize.savedSearch { pendingSearchJump = Nothing } }
                                                , ui       = w.ui
                                                    { pendingNavAfterSave       = Nothing
                                                    , pendingImportDiscardDocId = Nothing
                                                    }
                                                , account  = w.account { workspaceLoad = w.account.workspaceLoad { logoutProtectedWarning = False } }
                                                }
                                            )
                    _ -> do
                        modify $ clearConfirmIf isConfirmPendingNav . modifyWorkspace
                            (\ w -> w
                                { ui      = w.ui
                                    { pendingNavAfterSave       = Nothing
                                    , pendingImportDiscardDocId = Nothing
                                    }
                                , account = w.account { workspaceLoad = w.account.workspaceLoad { logoutProtectedWarning = False } }
                                }
                            )
                        executeNavigation env nav

-- | 'UpdateDraftTitle' アクションを処理する: タイトル入力変更
handleUpdateDraftTitle :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleUpdateDraftTitle env txt = do
    modify $ \ st -> clearAutoDismissNotice $ syncMetaDirtyFlag $ mapActiveEditor
        (\ ed -> ed { draft = setDraftTitle txt ed.draft })
        st
    syncLocalDraftMetaForCurrentState env

-- | 'UpdateDraftFormat' アクションを処理する: 文書フォーマット切替
-- M67 Phase 1 より Markdown・プレーンテキスト双方でプレビュー／分割表示が有効なため、
-- フォーマット切替時も現在の表示モード・分割フォールバック状態・記憶済み 'docViewModes' を維持する。
handleUpdateDraftFormat :: ClientEnv -> DocumentFormat -> Effect () () ClientState ClientAction
handleUpdateDraftFormat env nextFmt = do
    stBefore <- get
    for_ (workspaceMaybe stBefore) $ \ wsBefore -> do
        let shouldReSyncPreviewSearch :: Bool
            shouldReSyncPreviewSearch =
                wsBefore.editor.editorViewMode == ModePreview && wsBefore.editor.searchPanel.isOpen
        modify $ \ st ->
            let updated :: ClientState
                updated = clearAutoDismissNotice $ syncMetaDirtyFlag $ mapActiveEditor
                    (\ ed -> ed { draft = setDraftFormat nextFmt ed.draft })
                    st
            in  if shouldReSyncPreviewSearch
                    then syncPreviewSearchStatus Nothing updated
                    else updated
        syncLocalDraftMetaForCurrentState env
        syncEditorFromCurrentState env False
        when (shouldReSyncPreviewSearch && not (Txt.null wsBefore.editor.searchPanel.query)) $
            io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)

-- | 'UpdateDraftFolder' アクションを処理する: フォルダ入力変更
handleUpdateDraftFolder :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleUpdateDraftFolder env txt = do
    modify $ \ st -> clearAutoDismissNotice $ syncMetaDirtyFlag $ mapActiveEditor
        (\ ed -> ed { draft = setDraftFolder txt ed.draft })
        st
    syncLocalDraftMetaForCurrentState env

-- | 'SelectDraftFolderSuggestion' アクションを処理する: 整理パネルの既存フォルダ候補タップによる選択・解除 (選択中再タップでルート未設定へ解除)
handleSelectDraftFolderSuggestion :: ClientEnv -> FolderPath -> Effect () () ClientState ClientAction
handleSelectDraftFolderSuggestion env fp = do
    stBefore <- get
    for_ (workspaceMaybe stBefore) $ \ wsBefore -> case wsBefore.editor.activeEditor of
        Just ed | not (isTrashed ed.selectedDoc) -> do
            let nextFolder :: Text
                nextFolder = applyFolderSuggestion ed.draft.folderInput fp
            modify $ \ st -> clearAutoDismissNotice $ syncMetaDirtyFlag $ mapActiveEditor
                (\ curEd -> curEd { draft = setDraftFolder nextFolder curEd.draft })
                st
            syncLocalDraftMetaForCurrentState env
        _ -> pure ()

-- | 'UpdateDraftTags' アクションを処理する: タグ入力変更
handleUpdateDraftTags :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleUpdateDraftTags env txt = do
    modify $ \ st -> clearAutoDismissNotice $ syncMetaDirtyFlag $ mapActiveEditor
        (\ ed -> ed { draft = setDraftTags txt ed.draft })
        st
    syncLocalDraftMetaForCurrentState env

-- | 'ToggleDraftTagSuggestion' アクションを処理する: 整理パネルの既存タグ候補タップによる追加・解除・末尾トークン補完
handleToggleDraftTagSuggestion :: ClientEnv -> Tag -> Effect () () ClientState ClientAction
handleToggleDraftTagSuggestion env tg = do
    stBefore <- get
    for_ (workspaceMaybe stBefore) $ \ wsBefore -> case wsBefore.editor.activeEditor of
        Just ed | not (isTrashed ed.selectedDoc) -> do
            let nextTags :: Text
                nextTags = applyTagSuggestion wsBefore.organize.availableTags ed.draft.tagsInput tg
            modify $ \ st -> clearAutoDismissNotice $ syncMetaDirtyFlag $ mapActiveEditor
                (\ curEd -> curEd { draft = setDraftTags nextTags curEd.draft })
                st
            syncLocalDraftMetaForCurrentState env
        _ -> pure ()

-- | 'ToggleMetadataPanel' アクションを処理する: 共通文書インスペクタの整理・リンクタブを開閉する
handleToggleMetadataPanel :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleMetadataPanel env = openOrToggleInspectorTab env InspectorOrganize True

-- | 'SetEditorViewMode' アクションを処理する: 編集 / 分割 / プレビューモードの切替
-- プレーンテキスト文書や狭幅ビューポートでの 'ModeSplit' 抑止による一時フォールバックでは記憶値を上書きせず、
-- Markdown 文書に対する有効な明示切替のみを端末ローカルへ記憶する。
handleSetEditorViewMode :: ClientEnv -> EditorViewMode -> Effect () () ClientState ClientAction
handleSetEditorViewMode env mode = do
    stBefore <- get
    for_ (workspaceMaybe stBefore) $ \ wsBefore -> do
        let isNarrow :: Bool
            isNarrow = stBefore.device.isNarrowViewport || stBefore.device.isCompactViewport

            isSplitBlockedOnNarrow :: Bool
            isSplitBlockedOnNarrow = isNarrow && mode == ModeSplit

            nextMode :: EditorViewMode
            nextMode = if isSplitBlockedOnNarrow then ModeEdit else mode

            enteredPreviewWithSearch :: Bool
            enteredPreviewWithSearch = nextMode == ModePreview && wsBefore.editor.searchPanel.isOpen

            leftPreviewWithSearch :: Bool
            leftPreviewWithSearch =
                wsBefore.editor.editorViewMode == ModePreview
                    && nextMode /= ModePreview
                    && wsBefore.editor.searchPanel.isOpen

            shouldPersist :: Bool
            shouldPersist = not isSplitBlockedOnNarrow
        modify $ \ st ->
            let updated :: ClientState
                updated = modifyWorkspace
                    (\ w -> w
                        { editor = w.editor
                            { editorViewMode          = nextMode
                            , splitFallbackSuppressed = not shouldPersist && w.editor.splitFallbackSuppressed
                            , searchPanel             = if enteredPreviewWithSearch then w.editor.searchPanel { showReplace = False } else w.editor.searchPanel
                            }
                        , cache  = w.cache
                            { viewModeTouchedDocIds = case selectedDocId st of
                            Just docId | shouldPersist -> Set.insert docId w.cache.viewModeTouchedDocIds
                            _                          -> w.cache.viewModeTouchedDocIds
                            }
                        , tools  = w.tools
                            { macroUiState = if nextMode == ModePreview then w.tools.macroUiState { repeatError = Nothing } else w.tools.macroUiState
                            }
                        }
                    )
                    st
            in  closeOverflowMenusOnly $ if enteredPreviewWithSearch
                    then syncPreviewSearchStatus Nothing updated
                    else updated
        when shouldPersist $
            for_ (selectedDocId stBefore) (\ docId -> persistExplicitDocViewMode env docId nextMode)
        when enteredPreviewWithSearch $ do
            io_ (env.sendEditorCmd CmdClearSearch)
            unless (Txt.null wsBefore.editor.searchPanel.query) $
                io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)
        when leftPreviewWithSearch $ do
            stNow <- get
            for_ (workspaceMaybe stNow) $ \ wsNow ->
                let sp :: SearchPanelState
                    sp = wsNow.editor.searchPanel
                in  io_ $ env.sendEditorCmd $ CmdApplySearch EditorSearchParams
                        { query         = sp.query
                        , replacement   = sp.replacement
                        , caseSensitive = sp.caseSensitive
                        , wholeWord     = sp.wholeWord
                        , useRegex      = sp.useRegex
                        }

-- | 'SaveCurrentDocument' アクションを処理する: 現在文書の明示的保存 (@PUT /api/documents/{id}@)
handleSaveCurrentDocument :: ClientEnv -> Effect () () ClientState ClientAction
handleSaveCurrentDocument = triggerSaveCurrentDocument

-- | 'DocumentSaved' アクションを処理する: @PUT /api/documents/{id}@ の結果受信 (認証セッション世代番号, 文書 ID, 結果)
handleDocumentSaved ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleDocumentSaved env seqNo docId eDoc =
    guardAuthResponse env seqNo eDoc $ do
        stBefore <- get
        for_ (workspaceWithMode stBefore) $ \ (modeBefore, wsBefore) ->
            let uidBefore :: UserId
                uidBefore = authModeUserId modeBefore
            in  case eDoc of
                    Right doc -> do
                        let idChanged :: Bool
                            idChanged = docId /= doc.id

                            -- Idempotency-Key 付き POST が他タブ／前回作成済みの異なる内容の既存文書を返した場合、
                            -- ユーザーの最新ドラフトを旧版で無言上書きしないよう昇格のみ行いドラフトを保護する。
                            idempotencyReplayMismatch :: Bool
                            idempotencyReplayMismatch =
                                idChanged && isLocalDocumentId docId && case wsBefore.editor.activeSave of
                                    Just saveOp
                                        | saveOp.docId == docId -> case validateEditorDraft saveOp.sentDraft of
                                            Right req ->
                                                req.title /= doc.title
                                                    || req.body /= doc.body
                                                    || req.format /= doc.format
                                                    || req.folder /= doc.folder
                                                    || req.tags /= doc.tags
                                            Left _ -> False
                                    _ -> False
                        if idempotencyReplayMismatch
                            then do
                                let wasSelectedBefore :: Bool
                                    wasSelectedBefore =
                                        selectedDocId stBefore == Just docId
                                            || selectedDocId stBefore == Just doc.id
                                modify $ \ s ->
                                    let isSameSelected :: Bool
                                        isSameSelected =
                                            selectedDocId s == Just docId
                                                || selectedDocId s == Just doc.id

                                        nextS :: ClientState
                                        nextS = modifyWorkspaceWithDevice
                                            (\ d w ->
                                                let hadLocal :: Bool
                                                    hadLocal = any (\ item -> item.id == docId) w.list.documentSummaries

                                                    hadServer :: Bool
                                                    hadServer = any (\ item -> item.id == doc.id) w.list.documentSummaries

                                                    nextSummaries :: [DocumentSummary]
                                                    nextSummaries = case w.list.filterState.status of
                                                        StatusTrashed -> filter (\ item -> item.id /= docId) w.list.documentSummaries
                                                        _ ->
                                                            if hadLocal || hadServer
                                                                then sortDocumentSummaries w.list.filterState.sortOrder
                                                                    (toDocumentSummary doc : filter (\ item -> item.id /= docId && item.id /= doc.id) w.list.documentSummaries)
                                                                else w.list.documentSummaries

                                                    nextTotal :: Int
                                                    nextTotal = case w.list.filterState.status of
                                                        StatusTrashed
                                                            | hadLocal  -> max 0 (w.list.totalDocuments - 1)
                                                            | otherwise -> w.list.totalDocuments
                                                        _
                                                            | hadLocal && hadServer -> max 0 (w.list.totalDocuments - 1)
                                                            | otherwise             -> w.list.totalDocuments

                                                    nextStoredDrafts :: Map DocumentId StoredDraft
                                                    nextStoredDrafts =
                                                        let withoutOld :: Map DocumentId StoredDraft
                                                            withoutOld = Map.delete docId w.drafts.storedDrafts
                                                        in  if isSameSelected
                                                                then withoutOld
                                                                else case Map.lookup docId w.drafts.storedDrafts of
                                                                    Just oldSd ->
                                                                        let migrated :: StoredDraft
                                                                            migrated = StoredDraft
                                                                                { docId         = doc.id
                                                                                , ownerId       = oldSd.ownerId
                                                                                , titleInput    = oldSd.titleInput
                                                                                , body          = oldSd.body
                                                                                , format        = oldSd.format
                                                                                , folderInput   = oldSd.folderInput
                                                                                , tagsInput     = oldSd.tagsInput
                                                                                , baseUpdatedAt = doc.updatedAt
                                                                                , savedAt       = oldSd.savedAt
                                                                                }
                                                                        in  Map.insert doc.id migrated withoutOld
                                                                    Nothing -> withoutOld
                                                in  ( d
                                                        { routing = d.routing
                                                            { pendingDeepLinkDocId = if d.routing.pendingDeepLinkDocId == Just docId then Just doc.id else d.routing.pendingDeepLinkDocId
                                                            }
                                                        }
                                                    , w
                                                        { list    = w.list
                                                            { documentSummaries = nextSummaries
                                                            , totalDocuments    = nextTotal
                                                            }
                                                        , editor  = w.editor
                                                            { activeSave        = Nothing
                                                            , activeEditor      = if isSameSelected
                                                            then fmap (\ ed -> ed { selectedDoc = doc }) w.editor.activeEditor
                                                            else w.editor.activeEditor
                                                            , openingDocumentId = if w.editor.openingDocumentId == Just docId then Just doc.id else w.editor.openingDocumentId
                                                            , writingStats      = w.editor.writingStats { writingGoals = renameWritingGoalInMap docId doc.id w.editor.writingStats.writingGoals }
                                                            }
                                                        , drafts  = w.drafts
                                                            { restoredDraftDocId = if w.drafts.restoredDraftDocId == Just docId then Just doc.id else w.drafts.restoredDraftDocId
                                                            , storedDrafts       = nextStoredDrafts
                                                            }
                                                        , cache   = w.cache
                                                            { docViewModes          = if idChanged
                                                                then renameDocViewModeInMap docId doc.id w.cache.docViewModes
                                                                else w.cache.docViewModes
                                                            , viewModeTouchedDocIds = if idChanged
                                                                then renameDocIdInSet docId doc.id w.cache.viewModeTouchedDocIds
                                                                else w.cache.viewModeTouchedDocIds
                                                            , cachedDocLru          = lruDelete docId w.cache.cachedDocLru
                                                            , cachedDocSummaries    = Map.delete docId w.cache.cachedDocSummaries
                                                            }
                                                        , sync    = w.sync
                                                            { pendingSaves             = Map.delete docId (Map.delete doc.id w.sync.pendingSaves)
                                                            , syncConflicts            = Map.delete docId (Map.delete doc.id w.sync.syncConflicts)
                                                            , failedOfflineWriteDocIds = Set.delete docId (Set.delete doc.id w.sync.failedOfflineWriteDocIds)
                                                            , pendingSaveRollbacks     = Map.delete docId (Map.delete doc.id w.sync.pendingSaveRollbacks)
                                                            , conflictWriteRollbacks   = Map.delete docId (Map.delete doc.id w.sync.conflictWriteRollbacks)
                                                            }
                                                        , cursorState = w.cursorState
                                                            { cursorPositions        = renameCursorPositionInMap uidBefore docId doc.id w.cursorState.cursorPositions
                                                            , dirtyCursorDocIds      = if idChanged && (Set.member docId w.cursorState.dirtyCursorDocIds || Map.member docId w.cursorState.cursorPositions)
                                                                then Set.insert doc.id (Set.delete docId w.cursorState.dirtyCursorDocIds)
                                                                else w.cursorState.dirtyCursorDocIds
                                                            , cursorTouchedInSession = if idChanged
                                                                then renameDocIdInSet docId doc.id w.cursorState.cursorTouchedInSession
                                                                else w.cursorState.cursorTouchedInSession
                                                            , cursorNeedsStamp       = if idChanged
                                                                then renameDocIdInSet docId doc.id w.cursorState.cursorNeedsStamp
                                                                else w.cursorState.cursorNeedsStamp
                                                            }
                                                        , ui      = w.ui
                                                            { activeConfirm       = case w.ui.activeConfirm of
                                                            Just (DlgSoftDelete did)      | did == docId -> Nothing
                                                            Just (DlgPermanentDelete did) | did == docId -> Nothing
                                                            other                                        -> other
                                                            , pendingNavAfterSave = Nothing
                                                            }
                                                        , tools   = w.tools
                                                            { quickPalette = w.tools.quickPalette { recentDocIds = renameMruItem docId doc.id w.tools.quickPalette.recentDocIds }
                                                            }
                                                        }
                                                    )
                                            )
                                            s
                                            & setStickyNotice env.messages.noticeOtherTabUpdated
                                    in  if isSameSelected
                                            then syncDirtyFlagsKeepPending nextS
                                            else nextS
                                cacheDocumentLocally env doc
                                abortPendingNavHandle env (fmap snd wsBefore.ui.pendingNavAfterSave)
                                stAfter <- get
                                let mMigratedDraft :: Maybe StoredDraft
                                    mMigratedDraft =
                                        if not wasSelectedBefore
                                            then workspaceMaybe stAfter >>= (Map.lookup doc.id . (.drafts.storedDrafts))
                                            else Nothing
                                io_ $ do
                                    for_ (currentUserId stAfter) $ \ uid -> do
                                        env.offlineStore.deletePendingSave uid docId
                                        env.offlineStore.deletePendingSave uid doc.id
                                        env.offlineStore.deleteCachedDocument uid docId
                                        env.offlineStore.deleteSyncConflict uid docId
                                        env.offlineStore.deleteSyncConflict uid doc.id
                                        env.draftStorage.deleteStoredDraft uid docId
                                        env.offlineStore.renameCursorPosition uid docId doc.id
                                        env.offlineStore.renameDocViewMode uid docId doc.id
                                        when idChanged $ do
                                            env.offlineStore.promoteSessionDocUiState (toText stAfter.device.routing.appBasePath) uid docId doc.id
                                            env.offlineStore.promotePwaLastOpenedDoc (toText stAfter.device.routing.appBasePath) uid docId doc.id
                                    for_ mMigratedDraft env.draftStorage.scheduleSaveDraft
                                    when (selectedDocId stBefore == Just docId) $
                                        env.sendEditorCmd (CmdRenameDocumentId (toText docId) (toText doc.id))
                                when (Map.member docId wsBefore.editor.writingStats.writingGoals && docId /= doc.id) $ do
                                    modifyWorkspaceM (\ w -> w { account = w.account { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq } } })
                                    persistCurrentUserPrefs env
                                when (selectedDocId stAfter == Just doc.id && isShowingDocumentUrl stAfter) $
                                    syncBrowserUrl env HistoryReplace (RouteDocument doc.id)
                                when wasSelectedBefore (syncLocalDraftForCurrentState env)
                            else do
                                modify $ \ s ->
                                    let base :: ClientState
                                        base = applyDocumentSaved env.messages docId (Right doc) s
                                    in  modifyWorkspaceWithDevice
                                            (\ d w ->
                                                ( d
                                                    { routing = d.routing
                                                        { pendingDeepLinkDocId =
                                                            if idChanged && d.routing.pendingDeepLinkDocId == Just docId
                                                                then Just doc.id
                                                                else d.routing.pendingDeepLinkDocId
                                                        }
                                                    }
                                                , w
                                                    { editor  = w.editor
                                                        { writingStats      = w.editor.writingStats
                                                        { writingGoals =
                                                            if idChanged
                                                                then renameWritingGoalInMap docId doc.id w.editor.writingStats.writingGoals
                                                                else w.editor.writingStats.writingGoals
                                                        }
                                                        , openingDocumentId = if idChanged && w.editor.openingDocumentId == Just docId
                                                            then Just doc.id
                                                            else w.editor.openingDocumentId
                                                        }
                                                    , cache   = w.cache
                                                        { docViewModes          = if idChanged
                                                            then renameDocViewModeInMap docId doc.id w.cache.docViewModes
                                                            else w.cache.docViewModes
                                                        , viewModeTouchedDocIds = if idChanged
                                                            then renameDocIdInSet docId doc.id w.cache.viewModeTouchedDocIds
                                                            else w.cache.viewModeTouchedDocIds
                                                        , cachedDocLru          = if idChanged then lruDelete docId w.cache.cachedDocLru else w.cache.cachedDocLru
                                                        , cachedDocSummaries    = if idChanged then Map.delete docId w.cache.cachedDocSummaries else w.cache.cachedDocSummaries
                                                        }
                                                    , sync    = w.sync
                                                        { pendingSaves             = Map.delete docId (Map.delete doc.id w.sync.pendingSaves)
                                                        , syncConflicts            = Map.delete docId (Map.delete doc.id w.sync.syncConflicts)
                                                        , failedOfflineWriteDocIds = Set.delete docId (Set.delete doc.id w.sync.failedOfflineWriteDocIds)
                                                        , pendingSaveRollbacks     = Map.delete docId (Map.delete doc.id w.sync.pendingSaveRollbacks)
                                                        , conflictWriteRollbacks   = Map.delete docId (Map.delete doc.id w.sync.conflictWriteRollbacks)
                                                        }
                                                    , cursorState = w.cursorState
                                                        { cursorPositions        = if idChanged
                                                            then renameCursorPositionInMap uidBefore docId doc.id w.cursorState.cursorPositions
                                                            else w.cursorState.cursorPositions
                                                        , dirtyCursorDocIds      = if idChanged && (Set.member docId w.cursorState.dirtyCursorDocIds || Map.member docId w.cursorState.cursorPositions)
                                                            then Set.insert doc.id (Set.delete docId w.cursorState.dirtyCursorDocIds)
                                                            else w.cursorState.dirtyCursorDocIds
                                                        , cursorTouchedInSession = if idChanged
                                                            then renameDocIdInSet docId doc.id w.cursorState.cursorTouchedInSession
                                                            else w.cursorState.cursorTouchedInSession
                                                        , cursorNeedsStamp       = if idChanged
                                                            then renameDocIdInSet docId doc.id w.cursorState.cursorNeedsStamp
                                                            else w.cursorState.cursorNeedsStamp
                                                        }
                                                    , tools   = w.tools
                                                        { quickPalette = w.tools.quickPalette
                                                        { recentDocIds =
                                                            if idChanged
                                                                then renameMruItem docId doc.id w.tools.quickPalette.recentDocIds
                                                                else w.tools.quickPalette.recentDocIds
                                                        }
                                                        }
                                                    }
                                                )
                                            )
                                            base
                                cacheDocumentLocally env doc
                                stAfter <- get
                                let mMigratedDraft :: Maybe StoredDraft
                                    mMigratedDraft =
                                        if idChanged && selectedDocId stAfter /= Just doc.id
                                            then workspaceMaybe stAfter >>= (Map.lookup doc.id . (.drafts.storedDrafts))
                                            else Nothing
                                io_ $ do
                                    for_ (currentUserId stAfter) $ \ uid -> do
                                        env.offlineStore.deletePendingSave uid docId
                                        env.offlineStore.deleteSyncConflict uid docId
                                        when idChanged $ do
                                            env.offlineStore.deleteCachedDocument uid docId
                                            env.offlineStore.deletePendingSave uid doc.id
                                            env.offlineStore.deleteSyncConflict uid doc.id
                                            env.draftStorage.deleteStoredDraft uid docId
                                            env.offlineStore.renameCursorPosition uid docId doc.id
                                            env.offlineStore.renameDocViewMode uid docId doc.id
                                            env.offlineStore.promoteSessionDocUiState (toText stAfter.device.routing.appBasePath) uid docId doc.id
                                            env.offlineStore.promotePwaLastOpenedDoc (toText stAfter.device.routing.appBasePath) uid docId doc.id
                                    for_ mMigratedDraft env.draftStorage.scheduleSaveDraft
                                when (idChanged && Map.member docId wsBefore.editor.writingStats.writingGoals) $ do
                                    modifyWorkspaceM (\ w -> w { account = w.account { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq } } })
                                    persistCurrentUserPrefs env
                                if selectedDocId stAfter == Just doc.id
                                    then do
                                        when idChanged $ do
                                            io_ (env.sendEditorCmd (CmdRenameDocumentId (toText docId) (toText doc.id)))
                                            when (isShowingDocumentUrl stAfter) $
                                                syncBrowserUrl env HistoryReplace (RouteDocument doc.id)
                                        if isDraftDirty doc (activeDraftOrEmpty stAfter)
                                            then syncLocalDraftForCurrentState env
                                            else for_ (currentUserId stAfter) (\ uid -> io_ (env.draftStorage.deleteStoredDraft uid doc.id))
                                    else when (isNothing mMigratedDraft) $
                                        for_ (currentUserId stAfter) (\ uid -> io_ (env.draftStorage.deleteStoredDraft uid doc.id))
                                for_ (currentUserId stAfter) $ \ uid ->
                                    io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid (if idChanged then Just docId else Nothing) doc.id doc.revision))
                                when (withWorkspaceOr False (\ w -> w.tools.revisionHistory.isOpen && w.tools.revisionHistory.documentId == Just doc.id) stAfter) $
                                    loadRevisionListForDocument env doc.id False
                                when (withWorkspaceOr False (\ w -> w.ui.inspectorTab == Just InspectorOrganize) stAfter && selectedDocId stAfter == Just doc.id) $
                                    requestDocumentBacklinks env doc
                                reloadTagsAndFolders env
                                flushDirtyCursorsToServer env
                                case (wsBefore.editor.activeSave, wsBefore.ui.pendingNavAfterSave) of
                                    (Just saveOp, Just (navDocId, nav))
                                        | saveOp.docId == docId && navDocId == docId -> do
                                            modifyWorkspaceM (\ w -> w { ui = w.ui { pendingNavAfterSave = Nothing } })
                                            if isCurrentDocumentDirty stAfter
                                                then abortPendingNavHandle env (Just nav)
                                                else case nav of
                                                    NavImportDocument ->
                                                        -- 非同期保存後はブラウザのユーザージェスチャ期限切れで input.click() が
                                                        -- ブロックされ得るため、保存完了を通知して再押下を案内する。
                                                        modify (setStickyNotice env.messages.noticeSavedRetryImport)
                                                    NavDuplicateDocument targetId
                                                        | idChanged && targetId == docId ->
                                                            executeNavigation env (NavDuplicateDocument doc.id)
                                                    _ -> executeNavigation env nav
                                    (_, Just (navDocId, nav))
                                        | navDocId == docId -> do
                                            abortPendingNavHandle env (Just nav)
                                            modifyWorkspaceM (\ w -> w
                                                { organize = w.organize { savedSearch = w.organize.savedSearch { pendingSearchJump = Nothing } }
                                                , ui       = w.ui { pendingNavAfterSave = Nothing }
                                                })
                                    _ -> pure ()
                    Left err
                        | isNetworkError err, Just saveOp <- wsBefore.editor.activeSave, saveOp.docId == docId -> do
                            modifyWorkspaceWithDeviceM $ \ d w ->
                                ( d { networkStatus = NetworkOffline }
                                , w { editor = w.editor { activeSave = Nothing } }
                                )
                            queueOfflineDraftSaveWithRevisionMeta env docId (Just saveOp.baseDocument) saveOp.sentDraft saveOp.revisionNote saveOp.snapshotLabel
                            scheduleReconnectProbeIfOnline env
                        | isConflictError err, Just saveOp <- wsBefore.editor.activeSave, saveOp.docId == docId -> do
                            abortPendingNavHandle env (fmap snd wsBefore.ui.pendingNavAfterSave)
                            let (conflictKind, reasonText) =
                                    if isDocumentInTrashError err
                                        then (ConflictInTrash, env.messages.errSyncInTrashReason)
                                        else (ConflictRevisionMismatch, env.messages.errSyncConflictReason)
                            when (isDocumentInTrashError err) $
                                io_ (env.offlineStore.clearPwaLastOpenedDoc (toText stBefore.device.routing.appBasePath) (Just uidBefore) (Just docId))
                            modifyWorkspaceWithDeviceM $ \ d w ->
                                ( d { lastError = Nothing }
                                , w
                                    { organize = w.organize { savedSearch = w.organize.savedSearch { pendingSearchJump = Nothing } }
                                    , editor   = w.editor { activeSave = Nothing }
                                    , ui       = w.ui { pendingNavAfterSave = Nothing }
                                    }
                                )
                            stashSaveConflictFromDraftWithMeta env docId (Just saveOp.baseDocument) saveOp.sentDraft saveOp.revisionNote saveOp.snapshotLabel conflictKind reasonText
                        | isNotFoundError err, Just saveOp <- wsBefore.editor.activeSave, saveOp.docId == docId -> do
                            abortPendingNavHandle env (fmap snd wsBefore.ui.pendingNavAfterSave)
                            io_ (env.offlineStore.clearPwaLastOpenedDoc (toText stBefore.device.routing.appBasePath) (Just uidBefore) (Just docId))
                            modifyWorkspaceWithDeviceM $ \ d w ->
                                ( d { lastError = Nothing }
                                , w
                                    { organize = w.organize { savedSearch = w.organize.savedSearch { pendingSearchJump = Nothing } }
                                    , editor   = w.editor { activeSave = Nothing }
                                    , ui       = w.ui { pendingNavAfterSave = Nothing }
                                    }
                                )
                            stashSaveConflictFromDraftWithMeta env docId (Just saveOp.baseDocument) saveOp.sentDraft saveOp.revisionNote saveOp.snapshotLabel ConflictServerNotFound env.messages.errSyncNotFoundReason
                        | otherwise -> do
                            abortPendingNavHandle env (fmap snd wsBefore.ui.pendingNavAfterSave)
                            modify $ modifyWorkspace (\ w -> w
                                { organize = w.organize { savedSearch = w.organize.savedSearch { pendingSearchJump = Nothing } }
                                , ui       = w.ui { pendingNavAfterSave = Nothing }
                                })
                                . applyDocumentSaved env.messages docId (Left err)

-- | 'SoftDeleteDocument' アクションを処理する: 文書をゴミ箱へ移動 (@DELETE /api/documents/{id}@; 未保存ドラフトがある場合は確認モーダル経由)
handleSoftDeleteDocument :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleSoftDeleteDocument env docId = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        unless (isSwrPending st) $ do
            let hasUnsaved :: Bool
                hasUnsaved =
                    isLocalDocumentId docId
                        || Map.member docId ws.drafts.storedDrafts
                        || Map.member docId ws.sync.pendingSaves
                        || (selectedDocId st == Just docId && isCurrentDocumentDirty st)
            if hasUnsaved
                then modifyWorkspaceM (\ w -> w { ui = w.ui { activeConfirm = Just (DlgSoftDelete docId) } })
                else executeSoftDelete env docId

isSoftDeleteConfirm :: ConfirmDialog -> Bool
isSoftDeleteConfirm DlgSoftDelete{} = True
isSoftDeleteConfirm _               = False

isPermanentDeleteConfirm :: ConfirmDialog -> Bool
isPermanentDeleteConfirm DlgPermanentDelete{} = True
isPermanentDeleteConfirm _                    = False

-- | 'ConfirmSoftDeleteDocument' アクションを処理する: 未保存ドラフト破棄を承認して指定文書をゴミ箱へ移動する
handleConfirmSoftDeleteDocument :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleConfirmSoftDeleteDocument env docId = do
    st <- get
    unless (isSwrPending st) $ do
        modify (clearConfirmIf isSoftDeleteConfirm)
        executeSoftDelete env docId

-- | 'CancelSoftDeleteDocument' アクションを処理する: 未保存ドラフト付き文書のゴミ箱移動確認モーダルを閉じる
handleCancelSoftDeleteDocument :: Effect () () ClientState ClientAction
handleCancelSoftDeleteDocument =
    modify (clearConfirmIf isSoftDeleteConfirm)

-- | 'DocumentSoftDeleted' アクションを処理する: 論理削除の結果受信 (認証セッション世代番号, 文書 ID, 結果)
handleDocumentSoftDeleted ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleDocumentSoftDeleted env seqNo docId eDoc =
    guardAuthResponse env seqNo eDoc $ do
        stBefore <- get
        let wasSelected :: Bool
            wasSelected = selectedDocId stBefore == Just docId
        modify (applyDocumentSoftDeleted env.messages docId eDoc)
        case eDoc of
            Right doc -> do
                cacheDocumentLocally env doc
                modify $ \ s ->
                    let nextBulkSelected :: Set DocumentId
                        nextBulkSelected = withWorkspaceOr Set.empty (Set.delete docId . (.organize.bulkOrganize.selectedDocIds)) s
                    in  clearBulkConfirmIfEmpty nextBulkSelected $ modifyWorkspace
                            (\ w -> w
                                { organize = w.organize
                                    { bulkOrganize = w.organize.bulkOrganize
                                    { selectedDocIds = nextBulkSelected
                                    }
                                    }
                                , sync     = w.sync
                                    { pendingSaves           = Map.delete docId w.sync.pendingSaves
                                    , conflictWriteRollbacks = Map.delete docId w.sync.conflictWriteRollbacks
                                    }
                                }
                            )
                            s
                for_ (currentUserId stBefore) $ \ uid -> do
                    io_ (env.offlineStore.deletePendingSave uid docId)
                    io_ (env.draftStorage.deleteStoredDraft uid docId)
                    io_ (env.offlineStore.clearPwaLastOpenedDoc (toText stBefore.device.routing.appBasePath) (Just uid) (Just docId))
                    io_ (env.offlineStore.broadcastTabEvent (TabDocDeleted uid docId (TabSoftDelete doc.deletedAt)))
                when wasSelected $ do
                    resetEditorForDocumentLeave env
                    syncBrowserUrl env HistoryReplace RouteHome
                reloadTagsAndFolders env
            Left _ -> pure ()

-- | 'RestoreDocument' アクションを処理する: ゴミ箱内の文書を復元 (@POST /api/documents/{id}/restore@)
handleRestoreDocument :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleRestoreDocument env docId = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) -> case authModeSession mode of
        Just session
            | st.device.networkStatus == NetworkOnline
                && not (isSwrPending st)
                && not ws.transfer.bulkTrash.isBulkTrashMutating
                && not ws.organize.bulkOrganize.isMutating
                && isNothing ws.editor.mutatingDocumentId
                && isNothing ws.editor.restoringRevisionDoc -> do
                modifyWorkspaceWithDeviceM $ \ d w ->
                    ( d { lastError = Nothing }
                    , w { editor = w.editor { mutatingDocumentId = Just docId } }
                    )
                withAuthedApi env (\ api -> DocumentsAct . DocumentRestored st.device.authSessionSeq docId <$> restoreDocument api session.csrfToken docId)
        _ -> pure ()

-- | 'DocumentRestored' アクションを処理する: 復元の結果受信 (認証セッション世代番号, 文書 ID, 結果)
handleDocumentRestored ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleDocumentRestored env seqNo docId eDoc =
    guardAuthResponse env seqNo eDoc $ do
        modify (applyDocumentRestored env.messages docId eDoc)
        syncEditorFromCurrentState env False
        case eDoc of
            Right doc -> do
                cacheDocumentLocally env doc
                modify $ \ s ->
                    let nextBulkSelected :: Set DocumentId
                        nextBulkSelected = withWorkspaceOr Set.empty (Set.delete docId . (.organize.bulkOrganize.selectedDocIds)) s
                    in  clearBulkConfirmIfEmpty nextBulkSelected $ modifyWorkspace
                            (\ w -> w
                                { organize = w.organize
                                    { bulkOrganize = w.organize.bulkOrganize
                                    { selectedDocIds = nextBulkSelected
                                    }
                                    }
                                }
                            )
                            s
                stAfter <- get
                for_ (currentUserId stAfter) $ \ uid ->
                    io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid Nothing doc.id doc.revision))
                reloadTagsAndFolders env
            Left _ -> pure ()

-- | 'RequestPermanentDelete' アクションを処理する: 完全削除の確認ダイアログを表示する
handleRequestPermanentDelete :: DocumentId -> Effect () () ClientState ClientAction
handleRequestPermanentDelete docId = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, _ws) ->
        when (not (isSwrPending st) && (isLocalDocumentId docId || (isJust (authModeSession mode) && st.device.networkStatus == NetworkOnline))) $
            modifyWorkspaceM (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPermanentDelete docId) } })

-- | 'CancelPermanentDelete' アクションを処理する: 完全削除の確認ダイアログを閉じる
handleCancelPermanentDelete :: Effect () () ClientState ClientAction
handleCancelPermanentDelete =
    modify (clearConfirmIf isPermanentDeleteConfirm)

-- | 'ConfirmPermanentDelete' アクションを処理する: 完全削除を確定実行する (@DELETE /api/documents/{id}/permanent@)
handleConfirmPermanentDelete :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleConfirmPermanentDelete env docId = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        unless (isSwrPending st) $ if isLocalDocumentId docId
            then do
                modify (clearConfirmIf isPermanentDeleteConfirm)
                when (isNothing ws.editor.activeSave && ws.sync.syncingDocId /= Just docId) $
                    discardLocalUnsyncedDocument env docId
            else case authModeSession mode of
                Just session
                    | st.device.networkStatus == NetworkOnline
                        && not ws.transfer.bulkTrash.isBulkTrashMutating
                        && not ws.organize.bulkOrganize.isMutating
                        && isNothing ws.editor.mutatingDocumentId
                        && isNothing ws.editor.restoringRevisionDoc -> do
                        modify $ clearConfirmIf isPermanentDeleteConfirm
                            . modifyWorkspaceWithDevice
                                (\ d w ->
                                    ( d { lastError = Nothing }
                                    , w { editor = w.editor { mutatingDocumentId = Just docId } }
                                    )
                                )
                        withAuthedApi env (\ api -> DocumentsAct . DocumentPermanentlyDeleted st.device.authSessionSeq docId <$> permanentDeleteDocument api session.csrfToken docId)
                _ ->
                    modify (clearConfirmIf isPermanentDeleteConfirm)

-- | 'DocumentPermanentlyDeleted' アクションを処理する: 完全削除の結果受信 (認証セッション世代番号, 文書 ID, 結果)
handleDocumentPermanentlyDeleted ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Either ApiClientError ()
    -> Effect () () ClientState ClientAction
handleDocumentPermanentlyDeleted env seqNo docId eUnit =
    guardAuthResponse env seqNo eUnit $ do
        stBefore <- get
        for_ (workspaceWithMode stBefore) $ \ (modeBefore, wsBefore) -> do
            let wasSelected :: Bool
                wasSelected = selectedDocId stBefore == Just docId

                uid :: UserId
                uid = authModeUserId modeBefore
            modify (applyDocumentPermanentlyDeleted env.messages docId eUnit)
            case eUnit of
                Right () -> do
                    modifyWorkspaceM $ \ w ->
                        let nextBulkSelected :: Set DocumentId
                            nextBulkSelected = Set.delete docId w.organize.bulkOrganize.selectedDocIds
                        in  w
                            { organize = w.organize
                                { bulkOrganize = w.organize.bulkOrganize
                                    { selectedDocIds = nextBulkSelected
                                    }
                                }
                            , editor   = w.editor
                                { writingStats = w.editor.writingStats { writingGoals = Map.delete docId w.editor.writingStats.writingGoals }
                                }
                            , drafts   = w.drafts { orphanedDrafts = Map.delete docId w.drafts.orphanedDrafts }
                            , cache    = w.cache
                                { cachedDocLru          = lruDelete docId w.cache.cachedDocLru
                                , cachedDocSummaries    = Map.delete docId w.cache.cachedDocSummaries
                                , docViewModes          = Map.delete docId w.cache.docViewModes
                                , viewModeTouchedDocIds = Set.delete docId w.cache.viewModeTouchedDocIds
                                }
                            , sync     = w.sync
                                { pendingSaves             = Map.delete docId w.sync.pendingSaves
                                , syncConflicts            = Map.delete docId w.sync.syncConflicts
                                , failedOfflineWriteDocIds = Set.delete docId w.sync.failedOfflineWriteDocIds
                                , pendingSaveRollbacks     = Map.delete docId w.sync.pendingSaveRollbacks
                                , conflictWriteRollbacks   = Map.delete docId w.sync.conflictWriteRollbacks
                                }
                            , cursorState  = w.cursorState
                                { cursorPositions        = Map.delete docId w.cursorState.cursorPositions
                                , dirtyCursorDocIds      = Set.delete docId w.cursorState.dirtyCursorDocIds
                                , cursorTouchedInSession = Set.delete docId w.cursorState.cursorTouchedInSession
                                , cursorNeedsStamp       = Set.delete docId w.cursorState.cursorNeedsStamp
                                }
                            , ui       = w.ui
                                { activeConfirm = if Set.null nextBulkSelected && w.ui.activeConfirm == Just DlgBulkPermanentDelete
                                        then Nothing
                                        else w.ui.activeConfirm
                                }
                            }
                    when (Map.member docId wsBefore.editor.writingStats.writingGoals) $ do
                        modifyWorkspaceM (\ w -> w { account = w.account { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq } } })
                        persistCurrentUserPrefs env
                    io_ (env.offlineStore.deleteCachedDocument uid docId)
                    io_ (env.offlineStore.deletePendingSave uid docId)
                    io_ (env.offlineStore.deleteSyncConflict uid docId)
                    io_ (env.draftStorage.deleteStoredDraft uid docId)
                    io_ (env.offlineStore.deleteCursorPosition uid docId)
                    io_ (env.offlineStore.deleteDocViewMode uid docId)
                    io_ (env.offlineStore.deleteSessionDocUiState (toText stBefore.device.routing.appBasePath) uid docId)
                    io_ (env.offlineStore.clearPwaLastOpenedDoc (toText stBefore.device.routing.appBasePath) (Just uid) (Just docId))
                    io_ (env.offlineStore.broadcastTabEvent (TabDocDeleted uid docId TabPermanentDelete))
                    when wasSelected $ do
                        resetEditorForDocumentLeave env
                        syncBrowserUrl env HistoryReplace RouteHome
                    reloadTagsAndFolders env
                Left _ -> pure ()

-- | 'RequestRestoreAllTrash' アクションを処理する: ゴミ箱内の文書をすべて復元する
handleRequestRestoreAllTrash :: ClientEnv -> Effect () () ClientState ClientAction
handleRequestRestoreAllTrash env =
    startBulkTrashOperation env False

-- | 'CancelBulkTrash' アクションを処理する: 実行中のゴミ箱一括操作を中断する
handleCancelBulkTrash :: ClientEnv -> Effect () () ClientState ClientAction
handleCancelBulkTrash env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when ws.transfer.bulkTrash.isBulkTrashMutating $ do
            modify $ setAutoDismissNotice env.messages.noticeBulkTrashCancelled . modifyWorkspace
                (\ w -> w
                    { transfer = w.transfer
                        { bulkTrash      = w.transfer.bulkTrash
                        { isBulkTrashMutating = False
                        , bulkTrashSeq        = nextReqSeq w.transfer.bulkTrash.bulkTrashSeq
                        , bulkTrashProgress   = Nothing
                        }
                        , activeBatchJob = case w.transfer.activeBatchJob of
                        Just JobBulkTrash{} -> Nothing
                        other               -> other
                        }
                    }
                )
            reloadDocumentsForCurrentFilter env
            reloadTagsAndFolders env

-- | 'BulkTrashTargetsLoaded' アクションを処理する: ゴミ箱一括操作の対象 ID 一覧取得結果 (認証世代, 操作世代, isEmptyTrash, 結果)
handleBulkTrashTargetsLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq BulkTrashTag
    -> Bool
    -> Either ApiClientError [DocumentId]
    -> Effect () () ClientState ClientAction
handleBulkTrashTargetsLoaded env seqNo trashSeq isEmptyTrash eIds =
    guardAuthResponse env seqNo eIds $ do
        st <- get
        for_ (workspaceMaybe st) $ \ ws ->
            when (ws.transfer.bulkTrash.isBulkTrashMutating && ws.transfer.bulkTrash.bulkTrashSeq == trashSeq) $
                case eIds of
                    Left apiErr ->
                        modifyWorkspaceWithDeviceM $ \ d w ->
                            ( d { lastError = Just (formatApiClientError env.messages apiErr) }
                            , w
                                { transfer = w.transfer
                                    { bulkTrash      = w.transfer.bulkTrash
                                    { isBulkTrashMutating = False
                                    , bulkTrashProgress   = Nothing
                                    }
                                    , activeBatchJob = case w.transfer.activeBatchJob of
                                    Just JobBulkTrash{} -> Nothing
                                    other               -> other
                                    }
                                }
                            )
                    Right ids ->
                        let totalCnt :: Int
                            totalCnt = length ids
                        in  if totalCnt == 0
                                then do
                                    modifyWorkspaceM $ \ w -> w
                                        { transfer = w.transfer
                                            { bulkTrash      = w.transfer.bulkTrash { isBulkTrashMutating = False, bulkTrashProgress = Nothing }
                                            , activeBatchJob = case w.transfer.activeBatchJob of
                                            Just JobBulkTrash{} -> Nothing
                                            other               -> other
                                            }
                                        }
                                    if isEmptyTrash
                                        then io (pure (DocumentsAct (BulkEmptyTrashFinished seqNo (Right ([], 0)))))
                                        else io (pure (DocumentsAct (BulkRestoreAllTrashFinished seqNo (Right ([], 0)))))
                                else do
                                    let initJob :: BulkTrashJobState
                                        initJob = BulkTrashJobState
                                            { jobSeq       = trashSeq
                                            , isEmptyTrash = isEmptyTrash
                                            , totalCount   = totalCnt
                                            , inFlightLen  = 0
                                            , remainingIds = ids
                                            , okAcc        = []
                                            , failCount    = 0
                                            }
                                    modifyWorkspaceM $ \ w -> w
                                        { transfer = w.transfer
                                            { bulkTrash      = w.transfer.bulkTrash { bulkTrashProgress = Just (0, totalCnt) }
                                            , activeBatchJob = Just (JobBulkTrash initJob)
                                            }
                                        }
                                    stepBulkTrashOperation env seqNo initJob

-- | 'BulkTrashStepCompleted' アクションを処理する: ゴミ箱一括操作の 1 チャンク完了応答 (最大 200 件バッチ単位)
handleBulkTrashStepCompleted ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq BulkTrashTag
    -> Either ApiClientError DocumentBatchResponse
    -> Effect () () ClientState ClientAction
handleBulkTrashStepCompleted env seqNo trashSeq eBatch =
    guardAuthResponse env seqNo eBatch $ do
        st <- get
        for_ (workspaceMaybe st) $ \ ws -> case ws.transfer.activeBatchJob of
            Just (JobBulkTrash job)
                | ws.transfer.bulkTrash.isBulkTrashMutating && ws.transfer.bulkTrash.bulkTrashSeq == trashSeq && job.jobSeq == trashSeq -> do
                    (nextOkAcc, nextFailCnt) <- case eBatch of
                        Right batchResp -> do
                            if job.isEmptyTrash
                                then cleanupPermanentlyDeletedDocs env batchResp.affectedIds
                                else cleanupRestoredDocs env batchResp.affectedIds
                            pure (reverse batchResp.affectedIds <> job.okAcc, job.failCount + length batchResp.skippedIds)
                        Left _ ->
                            pure (job.okAcc, job.failCount + job.inFlightLen)
                    stepBulkTrashOperation env seqNo job { okAcc = nextOkAcc, failCount = nextFailCnt }
            _ -> pure ()

-- | 'BulkRestoreAllTrashFinished' アクションを処理する: ゴミ箱一括復元の完了結果 (セッション世代番号, 認証エラー / (復元済み ID 一覧, 失敗件数))
handleBulkRestoreAllTrashFinished ::
       ClientEnv
    -> SessionSeq
    -> Either ApiClientError ([DocumentId], Int)
    -> Effect () () ClientState ClientAction
handleBulkRestoreAllTrashFinished env seqNo eRes =
    guardAuthResponse env seqNo eRes $
        case eRes of
            Left apiErr ->
                modifyWorkspaceWithDeviceM $ \ d w ->
                    ( d { lastError = Just (formatApiClientError env.messages apiErr) }
                    , w
                        { transfer = w.transfer
                            { bulkTrash = w.transfer.bulkTrash
                            { isBulkTrashMutating = False
                            , bulkTrashProgress   = Nothing
                            }
                            }
                        }
                    )
            Right (restoredIds, failCount) -> do
                let okCount :: Int
                    okCount = length restoredIds

                    failNote :: Text
                    failNote =
                        if failCount > 0
                            then env.messages.noticeBulkFailCountPrefix
                                <> Txt.pack (show failCount)
                                <> env.messages.noticeBulkFailCountSuffix
                                <> env.messages.noticeBulkFailDetailClose
                            else ""
                modify $ \ s ->
                    let mNotice :: Maybe (NoticePersistence, Text)
                        mNotice
                            | okCount > 0 =
                                let persist :: NoticePersistence
                                    persist = if failCount > 0 then NoticeSticky else NoticeAutoDismiss
                                in  Just (persist, Txt.pack (show okCount) <> env.messages.noticeRestoreAllTrash <> failNote)
                            | otherwise = Nothing
                    in  setMaybeNotice mNotice $ modifyWorkspaceWithDevice
                            (\ d w ->
                                ( d
                                    { lastError =
                                        if okCount == 0 && failCount > 0
                                            then Just (env.messages.errServerPrefix <> " (" <> Txt.pack (show failCount) <> ")")
                                            else Nothing
                                    }
                                , w
                                    { transfer = w.transfer
                                        { bulkTrash = w.transfer.bulkTrash
                                        { isBulkTrashMutating = False
                                        , bulkTrashProgress   = Nothing
                                        }
                                        }
                                    }
                                )
                            )
                            s
                when (okCount > 0) $ do
                    reloadDocumentsForCurrentFilter env
                    reloadTagsAndFolders env

-- | 'RequestEmptyTrash' アクションを処理する: 「ゴミ箱を空にする」確認ダイアログを表示する
handleRequestEmptyTrash :: Effect () () ClientState ClientAction
handleRequestEmptyTrash = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when (not ws.transfer.bulkTrash.isBulkTrashMutating && not (isSwrPending st) && isJust (authModeSession mode) && st.device.networkStatus == NetworkOnline) $
            modifyWorkspaceM (\ w -> w { ui = w.ui { activeConfirm = Just DlgEmptyTrash } })

-- | 'CancelEmptyTrash' アクションを処理する: 「ゴミ箱を空にする」確認ダイアログを閉じる
handleCancelEmptyTrash :: Effect () () ClientState ClientAction
handleCancelEmptyTrash =
    modify (clearConfirmIf (== DlgEmptyTrash))

-- | 'ConfirmEmptyTrash' アクションを処理する: ゴミ箱内のすべての文書を完全削除する
handleConfirmEmptyTrash :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmEmptyTrash env =
    startBulkTrashOperation env True

-- | 'BulkEmptyTrashFinished' アクションを処理する: ゴミ箱一括完全削除の完了結果 (セッション世代番号, 認証エラー / (削除済み ID 一覧, 失敗件数))
handleBulkEmptyTrashFinished ::
       ClientEnv
    -> SessionSeq
    -> Either ApiClientError ([DocumentId], Int)
    -> Effect () () ClientState ClientAction
handleBulkEmptyTrashFinished env seqNo eRes =
    guardAuthResponse env seqNo eRes $
        case eRes of
            Left apiErr ->
                modifyWorkspaceWithDeviceM $ \ d w ->
                    ( d { lastError = Just (formatApiClientError env.messages apiErr) }
                    , w
                        { transfer = w.transfer
                            { bulkTrash = w.transfer.bulkTrash
                            { isBulkTrashMutating = False
                            , bulkTrashProgress   = Nothing
                            }
                            }
                        }
                    )
            Right (deletedIds, failCount) -> do
                let okCount :: Int
                    okCount = length deletedIds

                    failNote :: Text
                    failNote =
                        if failCount > 0
                            then env.messages.noticeBulkFailCountPrefix
                                <> Txt.pack (show failCount)
                                <> env.messages.noticeBulkFailCountSuffix
                                <> env.messages.noticeBulkFailDetailClose
                            else ""
                modify $ \ s ->
                    let mNotice :: Maybe (NoticePersistence, Text)
                        mNotice
                            | okCount > 0 =
                                let persist :: NoticePersistence
                                    persist = if failCount > 0 then NoticeSticky else NoticeAutoDismiss
                                in  Just (persist, Txt.pack (show okCount) <> env.messages.noticeEmptyTrash <> failNote)
                            | otherwise = Nothing
                    in  setMaybeNotice mNotice $ modifyWorkspaceWithDevice
                            (\ d w ->
                                ( d
                                    { lastError =
                                        if okCount == 0 && failCount > 0
                                            then Just (env.messages.errServerPrefix <> " (" <> Txt.pack (show failCount) <> ")")
                                            else Nothing
                                    }
                                , w
                                    { transfer = w.transfer
                                        { bulkTrash = w.transfer.bulkTrash
                                        { isBulkTrashMutating = False
                                        , bulkTrashProgress   = Nothing
                                        }
                                        }
                                    }
                                )
                            )
                            s
                when (okCount > 0) $ do
                    reloadDocumentsForCurrentFilter env
                    reloadTagsAndFolders env

resolvePinTargetState :: DocumentId -> WorkspaceState -> Maybe (Bool, Bool)
resolvePinTargetState targetId ws =
    case ws.editor.activeEditor of
        Just ed | ed.selectedDoc.id == targetId ->
            Just (ed.selectedDoc.isPinned, isTrashed ed.selectedDoc)
        _ -> case lruLookup targetId ws.cache.cachedDocLru of
            Just cd -> Just (cd.document.isPinned, isTrashed cd.document)
            Nothing -> case Map.lookup targetId ws.cache.cachedDocSummaries of
                Just cs -> Just (cs.summary.isPinned, isJust cs.summary.deletedAt)
                Nothing ->
                    fmap (\ s -> (s.isPinned, isJust s.deletedAt))
                        (find (\ s -> s.id == targetId) ws.list.documentSummaries)

applyOfflinePinToggle :: ClientEnv -> UserId -> DocumentId -> Bool -> Effect () () ClientState ClientAction
applyOfflinePinToggle env uid targetId nextPinned = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let mDoc :: Maybe Document
            mDoc = case ws.editor.activeEditor of
                Just ed | ed.selectedDoc.id == targetId -> Just ed.selectedDoc
                _ -> case lruLookup targetId ws.cache.cachedDocLru of
                    Just cd | cd.ownerId == uid -> Just cd.document
                    _ -> case Map.lookup targetId ws.sync.pendingSaves of
                        Just ps | ps.ownerId == uid -> Just (documentFromPendingSave ps)
                        _                           -> Nothing
        case mDoc of
            Just doc
                | isTrashed doc -> pure ()
                | otherwise     -> persistOfflinePinToggle env uid doc nextPinned
            Nothing -> do
                modifyWorkspaceWithDeviceM $ \ d w ->
                    ( d { lastError = Nothing }
                    , w { organize = w.organize { pinningDocIds = Set.insert targetId w.organize.pinningDocIds } }
                    )
                io (DocumentsAct . OfflinePinSourceLoaded st.device.authSessionSeq targetId nextPinned <$> env.offlineStore.getCachedDocument uid targetId)

persistOfflinePinToggle :: ClientEnv -> UserId -> Document -> Bool -> Effect () () ClientState ClientAction
persistOfflinePinToggle env uid doc nextPinned = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let mPrevPending :: Maybe PendingSyncSave
            mPrevPending = Map.lookup doc.id ws.sync.pendingSaves

            baseDoc :: Document
            baseDoc = case mPrevPending of
                Just prev | prev.ownerId == uid -> overlayPendingSaveOnDocument prev doc
                _                               -> doc

            nextDoc :: Document
            nextDoc = setDocPinned nextPinned baseDoc

            baseMeta :: Maybe BaseMetadataSnapshot
            baseMeta = mergeBaseMetadata
                (mPrevPending >>= (.baseMetadata))
                (Just (BaseMetadataSnapshot doc.folder doc.tags (Just doc.isPinned)))

            pendingItem :: PendingSyncSave
            pendingItem = case mPrevPending of
                Just prev -> PendingSyncSave
                    { docId         = prev.docId
                    , ownerId       = uid
                    , title         = prev.title
                    , body          = prev.body
                    , format        = prev.format
                    , folder        = prev.folder
                    , tags          = prev.tags
                    , isPinned      = Just nextPinned
                    , baseRevision  = prev.baseRevision
                    , baseUpdatedAt = prev.baseUpdatedAt
                    , baseMetadata  = baseMeta
                    , isLocalCreate = prev.isLocalCreate
                    , queuedAt      = prev.queuedAt
                    , revisionNote  = prev.revisionNote
                    , snapshotLabel = prev.snapshotLabel
                    }
                Nothing -> PendingSyncSave
                    { docId         = doc.id
                    , ownerId       = uid
                    , title         = doc.title
                    , body          = doc.body
                    , format        = doc.format
                    , folder        = doc.folder
                    , tags          = doc.tags
                    , isPinned      = Just nextPinned
                    , baseRevision  = doc.revision
                    , baseUpdatedAt = Just doc.updatedAt
                    , baseMetadata  = baseMeta
                    , isLocalCreate = isLocalDocumentId doc.id
                    , queuedAt      = doc.updatedAt
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }

            cachedRec :: CachedDocument
            cachedRec = CachedDocument
                { ownerId  = uid
                , document = nextDoc
                , cachedAt = baseDoc.updatedAt
                }
        modify $ \ s ->
            let withLru :: ClientState
                withLru = insertCachedDocWithLru cachedRec s

                withPin :: ClientState
                withPin = applyPinFlagToState doc.id nextPinned withLru
            in  setAutoDismissNotice env.messages.organizeUi.noticePinQueuedOffline $ modifyWorkspaceWithDevice
                    (\ d w ->
                        ( d { lastError = Nothing }
                        , w
                            { sync = w.sync
                                { pendingSaves         = enqueuePendingSave pendingItem w.sync.pendingSaves
                                , pendingOfflineWrites = w.sync.pendingOfflineWrites + 1
                                , pendingSaveRollbacks = Map.insertWith (\ _ old -> old) doc.id (baseDoc, mPrevPending) w.sync.pendingSaveRollbacks
                                , syncSkippedDocIds    = Set.delete doc.id w.sync.syncSkippedDocIds
                                }
                            }
                        )
                    )
                    withPin
        io $ do
            now <- env.getCurrentUtcTime
            eCache <- env.offlineStore.putCachedDocument (CachedDocument cachedRec.ownerId cachedRec.document now)
            eWrite <- env.offlineStore.putPendingSave pendingItem { queuedAt = now }
            when (isRight eWrite) $ do
                env.offlineStore.broadcastTabEvent (TabDocPinned uid doc.id nextPinned)
                env.offlineStore.broadcastTabEvent (TabPendingUpdated uid)
            pure (OfflineSyncAct (PendingSavePersisted st.device.authSessionSeq doc.id now eWrite eCache))

executeSoftDelete :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
executeSoftDelete env docId = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        if isLocalDocumentId docId
            then when (isNothing ws.editor.activeSave && ws.sync.syncingDocId /= Just docId) $
                discardLocalUnsyncedDocument env docId
            else case authModeSession mode of
                Just session
                    | st.device.networkStatus == NetworkOnline
                        && not ws.transfer.bulkTrash.isBulkTrashMutating
                        && not ws.organize.bulkOrganize.isMutating
                        && isNothing ws.editor.mutatingDocumentId
                        && isNothing ws.editor.activeSave
                        && isNothing ws.editor.restoringRevisionDoc
                        && ws.sync.syncingDocId /= Just docId -> do
                        modifyWorkspaceWithDeviceM $ \ d w ->
                            ( d { lastError = Nothing }
                            , w { editor = w.editor { mutatingDocumentId = Just docId } }
                            )
                        withAuthedApi env (\ api -> DocumentsAct . DocumentSoftDeleted st.device.authSessionSeq docId <$> softDeleteDocument api session.csrfToken docId)
                _ -> pure ()

startBulkTrashOperation :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
startBulkTrashOperation env isEmptyTrash = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws) | isJust (authModeSession mode)
            && st.device.networkStatus == NetworkOnline
            && not (isSwrPending st)
            && not (hasActiveBatchJob st)
            && not ws.organize.bulkOrganize.isMutating
            && isNothing ws.editor.activeSave
            && isNothing ws.editor.mutatingDocumentId
            && isNothing ws.editor.restoringRevisionDoc ->
            case buildListQueryFromFilter (setFilterStatus StatusTrashed ws.list.filterState) of
                Left vErr ->
                    modify $ clearConfirmIf (== DlgEmptyTrash) . modifyDevice (\ d -> d { lastError = Just (formatValidationError env.messages vErr) })
                Right baseQuery -> do
                    let seqNo :: SessionSeq
                        seqNo = st.device.authSessionSeq
                        nextTrashSeq :: ReqSeq BulkTrashTag
                        nextTrashSeq = nextReqSeq ws.transfer.bulkTrash.bulkTrashSeq
                    modify $ clearConfirmIf (== DlgEmptyTrash) . modifyWorkspaceWithDevice
                        (\ d w ->
                            ( d
                                { lastError    = Nothing
                                , statusNotice = Nothing
                                }
                            , w
                                { transfer = w.transfer
                                    { bulkTrash = w.transfer.bulkTrash
                                    { isBulkTrashMutating = True
                                    , bulkTrashSeq        = nextTrashSeq
                                    , bulkTrashProgress   = Just (0, 0)
                                    }
                                    }
                                }
                            )
                        )
                    withAuthedApi env (\ api -> DocumentsAct . BulkTrashTargetsLoaded seqNo nextTrashSeq isEmptyTrash <$> collectAllFilteredDocumentIds api baseQuery)
        _ -> modify (clearConfirmIf (== DlgEmptyTrash))

stepBulkTrashOperation ::
       ClientEnv
    -> SessionSeq
    -> BulkTrashJobState
    -> Effect () () ClientState ClientAction
stepBulkTrashOperation env seqNo job = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when (ws.transfer.bulkTrash.isBulkTrashMutating && ws.transfer.bulkTrash.bulkTrashSeq == job.jobSeq) $
            case splitAt maxBatchDocumentIds job.remainingIds of
                ([], _) -> do
                    modifyWorkspaceM $ \ w -> w
                        { transfer = w.transfer
                            { bulkTrash      = w.transfer.bulkTrash { bulkTrashProgress = Just (job.totalCount, job.totalCount) }
                            , activeBatchJob = Nothing
                            }
                        }
                    let finalRes = Right (reverse job.okAcc, job.failCount)
                    if job.isEmptyTrash
                        then io (pure (DocumentsAct (BulkEmptyTrashFinished seqNo finalRes)))
                        else io (pure (DocumentsAct (BulkRestoreAllTrashFinished seqNo finalRes)))
                (chunk, rest) -> do
                    let doneCnt :: Int
                        doneCnt = length job.okAcc + job.failCount

                        batchAct :: DocumentBatchAction
                        batchAct = if job.isEmptyTrash then BatchPermanentDelete else BatchRestore

                        batchReq :: DocumentBatchRequest
                        batchReq = DocumentBatchRequest
                            { documentIds = chunk
                            , action      = batchAct
                            }

                        nextJob :: BulkTrashJobState
                        nextJob = job
                            { inFlightLen  = length chunk
                            , remainingIds = rest
                            }
                    modifyWorkspaceM $ \ w -> w
                        { transfer = w.transfer
                            { bulkTrash      = w.transfer.bulkTrash { bulkTrashProgress = Just (doneCnt, job.totalCount) }
                            , activeBatchJob = Just (JobBulkTrash nextJob)
                            }
                        }
                    case authModeSession mode of
                        Nothing ->
                            modifyWorkspaceM (\ w -> w { transfer = w.transfer { bulkTrash = w.transfer.bulkTrash { isBulkTrashMutating = False, bulkTrashProgress = Nothing }, activeBatchJob = Nothing } })
                        Just session ->
                            withAuthedApi env $ \ api -> do
                                eRes <- batchMutateDocuments api session.csrfToken batchReq
                                pure (DocumentsAct (BulkTrashStepCompleted seqNo job.jobSeq eRes))

-- | 'BulkOrganizeAct' アクションを処理する: 複数選択一括操作・フォルダ管理・タグ管理の UI 操作 (M66)
handleBulkOrganizeAction :: ClientEnv -> BulkOrganizeAction -> Effect () () ClientState ClientAction
handleBulkOrganizeAction env op = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) -> do
        let bo :: BulkOrganizeState
            bo = ws.organize.bulkOrganize

            org :: OrganizeUiMessages
            org = env.messages.organizeUi
        case op of
            BulkToggleSelectMode ->
                when (not (isSwrPending st) && not bo.isMutating && not ws.transfer.bulkTrash.isBulkTrashMutating) $
                    if bo.bulkSelectMode
                        then modify $ clearConfirmIf (== DlgBulkPermanentDelete) . modifyWorkspace
                            (\ w -> w
                                { organize = w.organize
                                    { bulkOrganize = w.organize.bulkOrganize
                                    { bulkSelectMode  = False
                                    , selectedDocIds  = Set.empty
                                    , activePanel     = BulkPanelNone
                                    , bulkFolderInput = ""
                                    , bulkTagsInput   = ""
                                    }
                                    }
                                }
                            )
                        else modify $ clearConfirmIf (== DlgBulkPermanentDelete) . modifyWorkspace
                            (\ w -> w
                                { organize = w.organize
                                    { bulkOrganize = w.organize.bulkOrganize
                                    { bulkSelectMode           = True
                                    , selectedDocIds           = Set.empty
                                    , activePanel              = BulkPanelNone
                                    , managingFolder           = Nothing
                                    , confirmingFolderTrashDel = False
                                    }
                                    }
                                }
                            )
            BulkToggleDoc docId ->
                when (bo.bulkSelectMode && not bo.isMutating) $
                    if Set.member docId bo.selectedDocIds
                        then modifyWorkspaceM $ \ w -> w
                            { organize = w.organize
                                { bulkOrganize = w.organize.bulkOrganize { selectedDocIds = Set.delete docId w.organize.bulkOrganize.selectedDocIds }
                                }
                            }
                        else if Set.size bo.selectedDocIds >= maxBatchDocumentIds
                            then modify (setAutoDismissNotice org.bulkSelectLimitNotice)
                            else modifyWorkspaceM $ \ w -> w
                                { organize = w.organize
                                    { bulkOrganize = w.organize.bulkOrganize { selectedDocIds = Set.insert docId w.organize.bulkOrganize.selectedDocIds }
                                    }
                                }
            BulkSelectAllVisible ->
                when (bo.bulkSelectMode && not bo.isMutating) $ do
                    let visibleIds :: [DocumentId]
                        visibleIds = map (.id) ws.list.documentSummaries

                        additional :: [DocumentId]
                        additional = [ did | did <- visibleIds, not (Set.member did bo.selectedDocIds) ]

                        room :: Int
                        room = max 0 (maxBatchDocumentIds - Set.size bo.selectedDocIds)

                        toAdd :: [DocumentId]
                        toAdd = take room additional

                        wasCapped :: Bool
                        wasCapped = length additional > room

                        nextSet :: Set DocumentId
                        nextSet = foldr Set.insert bo.selectedDocIds toAdd
                    modify $ \ s ->
                        let updated :: ClientState
                            updated = modifyWorkspace (\ w -> w { organize = w.organize { bulkOrganize = w.organize.bulkOrganize { selectedDocIds = nextSet } } }) s
                        in  if wasCapped
                                then setAutoDismissNotice org.bulkSelectLimitNotice updated
                                else updated
            BulkClearSelection ->
                unless bo.isMutating $
                    modify $ clearConfirmIf (== DlgBulkPermanentDelete) . modifyWorkspace
                        (\ w -> w
                            { organize = w.organize
                                { bulkOrganize = w.organize.bulkOrganize
                                { selectedDocIds = Set.empty
                                , activePanel    = BulkPanelNone
                                }
                                }
                            }
                        )
            BulkSetPanel nextPanel ->
                when (bo.bulkSelectMode && not bo.isMutating) $
                    modifyWorkspaceWithDeviceM $ \ d w ->
                        ( d { lastError = Nothing }
                        , w
                            { organize = w.organize
                                { bulkOrganize = w.organize.bulkOrganize
                                { activePanel = if w.organize.bulkOrganize.activePanel == nextPanel then BulkPanelNone else nextPanel
                                }
                                }
                            }
                        )
            BulkUpdateFolderInput txt ->
                modifyWorkspaceM (\ w -> w { organize = w.organize { bulkOrganize = w.organize.bulkOrganize { bulkFolderInput = txt } } })
            BulkUpdateTagsInput txt ->
                modifyWorkspaceM (\ w -> w { organize = w.organize { bulkOrganize = w.organize.bulkOrganize { bulkTagsInput = txt } } })
            BulkSubmitMoveFolder ->
                unless (isBulkMutationBlocked st) $
                    case parseFolderInput bo.bulkFolderInput of
                        Left vErr ->
                            modifyDeviceM (\ d -> d { lastError = Just (formatValidationError env.messages vErr) })
                        Right mFolder ->
                            submitBatchAction env (BatchSetFolder mFolder)
            BulkSubmitMoveToRoot ->
                submitBatchAction env (BatchSetFolder Nothing)
            BulkSubmitAddTags ->
                unless (isBulkMutationBlocked st) $
                    case parseTagsInput bo.bulkTagsInput of
                        Left vErr ->
                            modifyDeviceM (\ d -> d { lastError = Just (formatValidationError env.messages vErr) })
                        Right tagSet
                            | null (tagSetToList tagSet) ->
                                modifyDeviceM (\ d -> d { lastError = Just (formatValidationError env.messages (QueryValError EmptyBatchTags)) })
                            | otherwise ->
                                submitBatchAction env (BatchAddTags tagSet)
            BulkSubmitRemoveTags ->
                unless (isBulkMutationBlocked st) $
                    case parseTagsInput bo.bulkTagsInput of
                        Left vErr ->
                            modifyDeviceM (\ d -> d { lastError = Just (formatValidationError env.messages vErr) })
                        Right tagSet
                            | null (tagSetToList tagSet) ->
                                modifyDeviceM (\ d -> d { lastError = Just (formatValidationError env.messages (QueryValError EmptyBatchTags)) })
                            | otherwise ->
                                submitBatchAction env (BatchRemoveTags tagSet)
            BulkSubmitSetPinned pinned ->
                submitBatchAction env (BatchSetPinned pinned)
            BulkSubmitSoftDelete ->
                submitBatchAction env BatchSoftDelete
            BulkSubmitRestore ->
                submitBatchAction env BatchRestore
            BulkRequestPermanentDelete ->
                when (bo.bulkSelectMode && not bo.isMutating && not (isSwrPending st) && not (Set.null bo.selectedDocIds) && ws.list.filterState.status == StatusTrashed) $
                    if st.device.networkStatus /= NetworkOnline || isNothing (authModeSession mode)
                        then modifyDeviceM (\ d -> d { lastError = Just org.errBulkRequiresOnline })
                        else modifyWorkspaceWithDeviceM (\ d w -> (d { lastError = Nothing }, w { ui = w.ui { activeConfirm = Just DlgBulkPermanentDelete } }))
            BulkCancelPermanentDelete ->
                modify (clearConfirmIf (== DlgBulkPermanentDelete))
            BulkConfirmPermanentDelete -> do
                modify (clearConfirmIf (== DlgBulkPermanentDelete))
                submitBatchAction env BatchPermanentDelete
            BulkOpenFolderManage fp ->
                unless (bo.isMutating || isSwrPending st) $
                    if st.device.networkStatus /= NetworkOnline || isNothing (authModeSession mode)
                        then modifyDeviceM (\ d -> d { lastError = Just org.errBulkRequiresOnline })
                        else if bo.managingFolder == Just fp
                            then modifyWorkspaceM $ \ w -> w
                                { organize = w.organize
                                    { bulkOrganize = w.organize.bulkOrganize
                                    { managingFolder           = Nothing
                                    , folderRenameInput        = ""
                                    , confirmingFolderTrashDel = False
                                    }
                                    }
                                }
                            else modifyWorkspaceWithDeviceM $ \ d w ->
                                ( d { lastError = Nothing }
                                , w
                                    { organize = w.organize
                                        { bulkOrganize = w.organize.bulkOrganize
                                        { managingFolder           = Just fp
                                        , folderRenameInput        = toText fp
                                        , confirmingFolderTrashDel = False
                                        }
                                        }
                                    }
                                )
            BulkCloseFolderManage ->
                modifyWorkspaceM $ \ w -> w
                    { organize = w.organize
                        { bulkOrganize = w.organize.bulkOrganize
                        { managingFolder           = Nothing
                        , folderRenameInput        = ""
                        , confirmingFolderTrashDel = False
                        }
                        }
                    }
            BulkUpdateFolderRenameInput txt ->
                modifyWorkspaceM $ \ w -> w
                    { organize = w.organize
                        { bulkOrganize = w.organize.bulkOrganize
                        { folderRenameInput        = txt
                        , confirmingFolderTrashDel = False
                        }
                        }
                    }
            BulkSubmitRenameFolder ->
                for_ bo.managingFolder $ \ fromFp ->
                    if isBulkMutationBlocked st
                        then pure ()
                        else case authModeSession mode of
                            Just session | st.device.networkStatus == NetworkOnline ->
                                case mkFolderPath bo.folderRenameInput of
                                    Left vErr ->
                                        modifyDeviceM (\ d -> d { lastError = Just (formatValidationError env.messages vErr) })
                                    Right toFp ->
                                        case validateRenameFolderRequest (RenameFolderRequest fromFp toFp) of
                                            Left vErr ->
                                                modifyDeviceM (\ d -> d { lastError = Just (formatValidationError env.messages vErr) })
                                            Right validReq -> do
                                                modifyWorkspaceWithDeviceM $ \ d w ->
                                                    ( d { lastError = Nothing }
                                                    , w { organize = w.organize { bulkOrganize = w.organize.bulkOrganize { isMutating = True, confirmingFolderTrashDel = False } } }
                                                    )
                                                withAuthedApi env (\ api -> DocumentsAct . FolderMutationFinished st.device.authSessionSeq (Just (fromFp, toFp)) Nothing False <$> renameFolder api session.csrfToken validReq)
                            _ ->
                                modifyDeviceM (\ d -> d { lastError = Just org.errBulkRequiresOnline })
            BulkSubmitDeleteFolderRoot ->
                for_ bo.managingFolder $ \ targetFp ->
                    if isBulkMutationBlocked st
                        then pure ()
                        else case authModeSession mode of
                            Just session | st.device.networkStatus == NetworkOnline -> do
                                modifyWorkspaceWithDeviceM $ \ d w ->
                                    ( d { lastError = Nothing }
                                    , w { organize = w.organize { bulkOrganize = w.organize.bulkOrganize { isMutating = True, confirmingFolderTrashDel = False } } }
                                    )
                                let req :: DeleteFolderRequest
                                    req = DeleteFolderRequest
                                        { folder = targetFp
                                        , mode   = FolderDeleteMoveToRoot
                                        }
                                withAuthedApi env (\ api -> DocumentsAct . FolderMutationFinished st.device.authSessionSeq Nothing (Just targetFp) False <$> deleteFolder api session.csrfToken req)
                            _ ->
                                modifyDeviceM (\ d -> d { lastError = Just org.errBulkRequiresOnline })
            BulkRequestDeleteFolderTrash ->
                when (isJust bo.managingFolder && not bo.isMutating) $
                    modifyWorkspaceM (\ w -> w { organize = w.organize { bulkOrganize = w.organize.bulkOrganize { confirmingFolderTrashDel = True } } })
            BulkConfirmDeleteFolderTrash ->
                for_ bo.managingFolder $ \ targetFp ->
                    if isBulkMutationBlocked st
                        then pure ()
                        else case authModeSession mode of
                            Just session | st.device.networkStatus == NetworkOnline -> do
                                modifyWorkspaceWithDeviceM $ \ d w ->
                                    ( d { lastError = Nothing }
                                    , w { organize = w.organize { bulkOrganize = w.organize.bulkOrganize { isMutating = True, confirmingFolderTrashDel = False } } }
                                    )
                                let req :: DeleteFolderRequest
                                    req = DeleteFolderRequest
                                        { folder = targetFp
                                        , mode   = FolderDeleteTrashDocuments
                                        }
                                withAuthedApi env (\ api -> DocumentsAct . FolderMutationFinished st.device.authSessionSeq Nothing (Just targetFp) True <$> deleteFolder api session.csrfToken req)
                            _ ->
                                modifyDeviceM (\ d -> d { lastError = Just org.errBulkRequiresOnline })
            BulkToggleTagManager ->
                unless (bo.isMutating || (not bo.isTagManagerOpen && isSwrPending st)) $
                    if bo.isTagManagerOpen
                        then modifyWorkspaceM $ \ w -> w
                            { organize = w.organize
                                { bulkOrganize = w.organize.bulkOrganize
                                { isTagManagerOpen    = False
                                , managingTag         = Nothing
                                , tagRenameInput      = ""
                                , confirmingTagDelete = False
                                }
                                }
                            }
                        else if st.device.networkStatus /= NetworkOnline || isNothing (authModeSession mode)
                            then modifyDeviceM (\ d -> d { lastError = Just org.errBulkRequiresOnline })
                            else modifyWorkspaceWithDeviceM $ \ d w ->
                                ( d { lastError = Nothing }
                                , w
                                    { organize = w.organize
                                        { bulkOrganize = w.organize.bulkOrganize
                                        { isTagManagerOpen    = True
                                        , managingTag         = Nothing
                                        , tagRenameInput      = ""
                                        , confirmingTagDelete = False
                                        }
                                        }
                                    }
                                )
            BulkSelectManageTag tg ->
                unless bo.isMutating $
                    if bo.managingTag == Just tg
                        then modifyWorkspaceM $ \ w -> w
                            { organize = w.organize
                                { bulkOrganize = w.organize.bulkOrganize
                                { managingTag         = Nothing
                                , tagRenameInput      = ""
                                , confirmingTagDelete = False
                                }
                                }
                            }
                        else modifyWorkspaceWithDeviceM $ \ d w ->
                            ( d { lastError = Nothing }
                            , w
                                { organize = w.organize
                                    { bulkOrganize = w.organize.bulkOrganize
                                    { managingTag         = Just tg
                                    , tagRenameInput      = toText tg
                                    , confirmingTagDelete = False
                                    }
                                    }
                                }
                            )
            BulkCloseManageTag ->
                modifyWorkspaceM $ \ w -> w
                    { organize = w.organize
                        { bulkOrganize = w.organize.bulkOrganize
                        { managingTag         = Nothing
                        , tagRenameInput      = ""
                        , confirmingTagDelete = False
                        }
                        }
                    }
            BulkUpdateTagRenameInput txt ->
                modifyWorkspaceM $ \ w -> w
                    { organize = w.organize
                        { bulkOrganize = w.organize.bulkOrganize
                        { tagRenameInput      = txt
                        , confirmingTagDelete = False
                        }
                        }
                    }
            BulkSubmitRenameTag ->
                for_ bo.managingTag $ \ fromTag ->
                    if isBulkMutationBlocked st
                        then pure ()
                        else case authModeSession mode of
                            Just session | st.device.networkStatus == NetworkOnline ->
                                case mkTag bo.tagRenameInput of
                                    Left vErr ->
                                        modifyDeviceM (\ d -> d { lastError = Just (formatValidationError env.messages vErr) })
                                    Right toTag ->
                                        case validateRenameTagRequest (RenameTagRequest fromTag toTag) of
                                            Left vErr ->
                                                modifyDeviceM (\ d -> d { lastError = Just (formatValidationError env.messages vErr) })
                                            Right validReq -> do
                                                modifyWorkspaceWithDeviceM $ \ d w ->
                                                    ( d { lastError = Nothing }
                                                    , w { organize = w.organize { bulkOrganize = w.organize.bulkOrganize { isMutating = True, confirmingTagDelete = False } } }
                                                    )
                                                withAuthedApi env (\ api -> DocumentsAct . TagMutationFinished st.device.authSessionSeq fromTag (Just toTag) <$> renameTag api session.csrfToken validReq)
                            _ ->
                                modifyDeviceM (\ d -> d { lastError = Just org.errBulkRequiresOnline })
            BulkRequestDeleteTag ->
                when (isJust bo.managingTag && not bo.isMutating) $
                    modifyWorkspaceM (\ w -> w { organize = w.organize { bulkOrganize = w.organize.bulkOrganize { confirmingTagDelete = True } } })
            BulkConfirmDeleteTag ->
                for_ bo.managingTag $ \ targetTag ->
                    if isBulkMutationBlocked st
                        then pure ()
                        else case authModeSession mode of
                            Just session | st.device.networkStatus == NetworkOnline -> do
                                modifyWorkspaceWithDeviceM $ \ d w ->
                                    ( d { lastError = Nothing }
                                    , w { organize = w.organize { bulkOrganize = w.organize.bulkOrganize { isMutating = True, confirmingTagDelete = False } } }
                                    )
                                withAuthedApi env (\ api -> DocumentsAct . TagMutationFinished st.device.authSessionSeq targetTag Nothing <$> deleteTag api session.csrfToken targetTag)
                            _ ->
                                modifyDeviceM (\ d -> d { lastError = Just org.errBulkRequiresOnline })

-- | 'BulkActionFinished' アクションを処理する: @POST /api/documents/batch@ の完了結果 (M66)
handleBulkActionFinished ::
       ClientEnv
    -> SessionSeq
    -> DocumentBatchAction
    -> Either ApiClientError DocumentBatchResponse
    -> Effect () () ClientState ClientAction
handleBulkActionFinished env seqNo batchAct eResp =
    guardAuthResponse env seqNo eResp $
        case eResp of
            Left apiErr ->
                modify $ clearConfirmIf (== DlgBulkPermanentDelete) . modifyWorkspaceWithDevice
                    (\ d w ->
                        ( d { lastError = Just (formatApiClientError env.messages apiErr) }
                        , w { organize = w.organize { bulkOrganize = w.organize.bulkOrganize { isMutating = False } } }
                        )
                    )
            Right resp -> do
                case batchAct of
                    BatchSoftDelete ->
                        cleanupSoftDeletedDocs env resp.affectedIds
                    BatchRestore ->
                        cleanupRestoredDocs env resp.affectedIds
                    BatchPermanentDelete ->
                        cleanupPermanentlyDeletedDocs env resp.affectedIds
                    _ ->
                        invalidateMetadataCachesForDocs env (Set.fromList resp.affectedIds)
                let org :: OrganizeUiMessages
                    org = env.messages.organizeUi

                    actionSuffix :: Text
                    actionSuffix = case batchAct of
                        BatchSetFolder{}     -> org.noticeBulkMovedSuffix
                        BatchAddTags{}       -> org.noticeBulkTagsAddedSuffix
                        BatchRemoveTags{}    -> org.noticeBulkTagsRemovedSuffix
                        BatchSetPinned True  -> org.noticeBulkPinnedSuffix
                        BatchSetPinned False -> org.noticeBulkUnpinnedSuffix
                        BatchSoftDelete      -> org.noticeBulkSoftDeletedSuffix
                        BatchRestore         -> org.noticeBulkRestoredSuffix
                        BatchPermanentDelete -> org.noticeBulkPermanentDelSuffix

                    noticeText :: Text
                    noticeText
                        | resp.affectedCount == 0 = org.noticeBulkNoEligible
                        | otherwise               = Txt.pack (show resp.affectedCount) <> actionSuffix
                modify $ clearConfirmIf (== DlgBulkPermanentDelete) . setAutoDismissNotice noticeText . modifyWorkspaceWithDevice
                    (\ d w ->
                        ( d { lastError = Nothing }
                        , w
                            { organize = w.organize
                                { bulkOrganize = w.organize.bulkOrganize
                                { isMutating      = False
                                , selectedDocIds  = Set.empty
                                , activePanel     = BulkPanelNone
                                , bulkFolderInput = ""
                                , bulkTagsInput   = ""
                                }
                                }
                            }
                        )
                    )
                reloadDocumentsForCurrentFilter env
                reloadTagsAndFolders env

-- | 'FolderMutationFinished' アクションを処理する: フォルダリネーム／削除 API の完了結果 (M66)
handleFolderMutationFinished ::
       ClientEnv
    -> SessionSeq
    -> Maybe (FolderPath, FolderPath)
    -> Maybe FolderPath
    -> Bool
    -> Either ApiClientError FolderMutationResponse
    -> Effect () () ClientState ClientAction
handleFolderMutationFinished env seqNo mRename mDelete isTrashDelete eResp =
    guardAuthResponse env seqNo eResp $
        case eResp of
            Left apiErr ->
                modifyWorkspaceWithDeviceM $ \ d w ->
                    ( d { lastError = Just (formatApiClientError env.messages apiErr) }
                    , w { organize = w.organize { bulkOrganize = w.organize.bulkOrganize { isMutating = False, confirmingFolderTrashDel = False } } }
                    )
            Right resp -> do
                stBefore <- get
                for_ (workspaceMaybe stBefore) $ \ wsBefore -> do
                    let org :: OrganizeUiMessages
                        org = env.messages.organizeUi

                        matchesTargetFolder :: Maybe FolderPath -> Bool
                        matchesTargetFolder mFp = case (mRename, mDelete, mFp) of
                            (Just (fromFp, _), _, Just fp) -> isFolderPrefixOf fromFp fp
                            (_, Just delFp, Just fp)       -> isFolderPrefixOf delFp fp
                            _                              -> False

                        affectedCachedIds :: [DocumentId]
                        affectedCachedIds =
                            [ did
                            | (did, cs) <- Map.toList wsBefore.cache.cachedDocSummaries
                            , not (Map.member did wsBefore.sync.pendingSaves)
                            , not isTrashDelete || isNothing cs.summary.deletedAt
                            , matchesTargetFolder cs.summary.folder
                            ]

                        affectedVisibleTrashIds :: [DocumentId]
                        affectedVisibleTrashIds =
                            [ sm.id
                            | isTrashDelete
                            , sm <- wsBefore.list.documentSummaries
                            , not (isLocalDocumentId sm.id)
                            , isNothing sm.deletedAt
                            , matchesTargetFolder sm.folder
                            ]

                        selectedMatched :: Bool
                        selectedMatched = case selectedDocumentMaybe stBefore of
                            Just doc -> not (isLocalDocumentId doc.id) && (not isTrashDelete || not (isTrashed doc)) && matchesTargetFolder doc.folder
                            Nothing  -> False

                        selectedMatchedSet :: Set DocumentId
                        selectedMatchedSet = case selectedDocumentMaybe stBefore of
                            Just doc | selectedMatched -> Set.singleton doc.id
                            _                          -> Set.empty

                        affectedAllSet :: Set DocumentId
                        affectedAllSet = Set.unions
                            [ Set.fromList affectedCachedIds
                            , Set.fromList affectedVisibleTrashIds
                            , selectedMatchedSet
                            ]
                    if isTrashDelete
                        then cleanupSoftDeletedDocs env (Set.toList affectedAllSet)
                        else invalidateMetadataCachesForDocs env affectedAllSet
                    let noticeText :: Text
                        noticeText = case (mRename, isTrashDelete) of
                            (Just _, _) -> Txt.pack (show resp.affectedCount) <> org.noticeFolderRenamedSuffix
                            (_, True)   -> Txt.pack (show resp.affectedCount) <> org.noticeFolderDeletedTrashSuffix
                            (_, False)  -> Txt.pack (show resp.affectedCount) <> org.noticeFolderDeletedRootSuffix
                    modify $ setAutoDismissNotice noticeText . modifyWorkspaceWithDevice
                        (\ d w ->
                            let nextFolderSel :: FolderSelection
                                nextFolderSel = case (mRename, mDelete, w.list.filterState.folderSelection) of
                                    (Just (fromFp, toFp), _, FolderSelectPath curFp) ->
                                        FolderSelectPath (remapFolderPath fromFp toFp curFp)
                                    (_, Just delFp, FolderSelectPath curFp)
                                        | isFolderPrefixOf delFp curFp -> FolderSelectAll
                                    (_, _, curSel) -> curSel

                                nextCollapsed :: Set FolderPath
                                nextCollapsed = case (mRename, mDelete) of
                                    (Just (fromFp, toFp), _) -> Set.map (remapFolderPath fromFp toFp) w.organize.collapsedFolders
                                    (_, Just delFp)          -> Set.filter (not . isFolderPrefixOf delFp) w.organize.collapsedFolders
                                    _                        -> w.organize.collapsedFolders
                            in  ( d { lastError = Nothing }
                                , w
                                    { list     = w.list { filterState = w.list.filterState { folderSelection = nextFolderSel } }
                                    , organize = w.organize
                                        { collapsedFolders = nextCollapsed
                                        , bulkOrganize     = w.organize.bulkOrganize
                                        { isMutating               = False
                                        , managingFolder           = Nothing
                                        , folderRenameInput        = ""
                                        , confirmingFolderTrashDel = False
                                        }
                                        }
                                    }
                                )
                        )
                    reloadDocumentsForCurrentFilter env
                    reloadTagsAndFolders env

-- | 'TagMutationFinished' アクションを処理する: タグリネーム／削除 API の完了結果 (M66)
handleTagMutationFinished ::
       ClientEnv
    -> SessionSeq
    -> Tag
    -> Maybe Tag
    -> Either ApiClientError TagMutationResponse
    -> Effect () () ClientState ClientAction
handleTagMutationFinished env seqNo fromTag mToTag eResp =
    guardAuthResponse env seqNo eResp $
        case eResp of
            Left apiErr ->
                modifyWorkspaceWithDeviceM $ \ d w ->
                    ( d { lastError = Just (formatApiClientError env.messages apiErr) }
                    , w { organize = w.organize { bulkOrganize = w.organize.bulkOrganize { isMutating = False, confirmingTagDelete = False } } }
                    )
            Right resp -> do
                stBefore <- get
                for_ (workspaceMaybe stBefore) $ \ wsBefore -> do
                    let org :: OrganizeUiMessages
                        org = env.messages.organizeUi

                        hasFromTag :: [Tag] -> Bool
                        hasFromTag = elem fromTag

                        affectedCachedIds :: [DocumentId]
                        affectedCachedIds =
                            [ did
                            | (did, cs) <- Map.toList wsBefore.cache.cachedDocSummaries
                            , not (Map.member did wsBefore.sync.pendingSaves)
                            , hasFromTag (tagSetToList cs.summary.tags)
                            ]

                        selectedMatched :: Bool
                        selectedMatched = case selectedDocumentMaybe stBefore of
                            Just doc -> not (isLocalDocumentId doc.id) && hasFromTag (tagSetToList doc.tags)
                            Nothing  -> False

                        affectedAllSet :: Set DocumentId
                        affectedAllSet = Set.union (Set.fromList affectedCachedIds) $ case selectedDocumentMaybe stBefore of
                            Just doc | selectedMatched -> Set.singleton doc.id
                            _                          -> Set.empty
                    invalidateMetadataCachesForDocs env affectedAllSet
                    let noticeText :: Text
                        noticeText = case mToTag of
                            Just _  -> Txt.pack (show resp.affectedCount) <> org.noticeTagRenamedSuffix
                            Nothing -> Txt.pack (show resp.affectedCount) <> org.noticeTagDeletedSuffix
                    modify $ setAutoDismissNotice noticeText . modifyWorkspaceWithDevice
                        (\ d w ->
                            let nextTagFilter :: TagFilter
                                nextTagFilter = case w.list.filterState.tagSelection of
                                    TagFilterTags ts mode ->
                                        let mapped :: [Tag]
                                            mapped = case mToTag of
                                                Just toTag -> map (\ t -> if t == fromTag then toTag else t) (tagSetToList ts)
                                                Nothing    -> filter (/= fromTag) (tagSetToList ts)
                                        in  mkTagFilterFromList mapped mode
                                    other -> other
                            in  ( d { lastError = Nothing }
                                , w
                                    { list     = w.list { filterState = w.list.filterState { tagSelection = nextTagFilter } }
                                    , organize = w.organize
                                        { bulkOrganize = w.organize.bulkOrganize
                                        { isMutating          = False
                                        , managingTag         = Nothing
                                        , tagRenameInput      = ""
                                        , confirmingTagDelete = False
                                        }
                                        }
                                    }
                                )
                        )
                    reloadDocumentsForCurrentFilter env
                    reloadTagsAndFolders env

isBulkMutationBlocked :: ClientState -> Bool
isBulkMutationBlocked st = withWorkspaceOr True
    (\ ws ->
        isSwrPending st
            || ws.organize.bulkOrganize.isMutating
            || ws.transfer.bulkTrash.isBulkTrashMutating
            || isJust ws.editor.activeSave
            || isJust ws.editor.mutatingDocumentId
            || isJust ws.editor.restoringRevisionDoc
    )
    st

submitBatchAction :: ClientEnv -> DocumentBatchAction -> Effect () () ClientState ClientAction
submitBatchAction env batchAct = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        unless (isBulkMutationBlocked st) $
            case authModeSession mode of
                Just session | st.device.networkStatus == NetworkOnline ->
                    let rawReq :: DocumentBatchRequest
                        rawReq = DocumentBatchRequest
                            { documentIds = Set.toList ws.organize.bulkOrganize.selectedDocIds
                            , action      = batchAct
                            }
                    in  case validateDocumentBatchRequest rawReq of
                            Left vErr ->
                                modifyDeviceM (\ d -> d { lastError = Just (formatValidationError env.messages vErr) })
                            Right validReq -> do
                                modify $ clearConfirmIf (== DlgBulkPermanentDelete) . modifyWorkspaceWithDevice
                                    (\ d w ->
                                        ( d { lastError = Nothing }
                                        , w { organize = w.organize { bulkOrganize = w.organize.bulkOrganize { isMutating = True } } }
                                        )
                                    )
                                withAuthedApi env (\ api -> DocumentsAct . BulkActionFinished st.device.authSessionSeq batchAct <$> batchMutateDocuments api session.csrfToken validReq)
                _ ->
                    modifyDeviceM (\ d -> d { lastError = Just env.messages.organizeUi.errBulkRequiresOnline })

cleanupPermanentlyDeletedDocs :: ClientEnv -> [DocumentId] -> Effect () () ClientState ClientAction
cleanupPermanentlyDeletedDocs _   []          = pure ()
cleanupPermanentlyDeletedDocs env affectedIds = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) -> do
        let uid :: UserId
            uid = authModeUserId mode

            idSet :: Set DocumentId
            idSet = Set.fromList affectedIds

            clearSelected :: Bool
            clearSelected = maybe False (`Set.member` idSet) (selectedDocId st)

            touchedGoalsOrMru :: Bool
            touchedGoalsOrMru =
                any (`Map.member` ws.editor.writingStats.writingGoals) affectedIds
                    || any (`Set.member` idSet) ws.tools.quickPalette.recentDocIds
        modify $ \ s ->
            let base :: ClientState
                base = if clearSelected then clearSelectedDocumentState s else s

                dropIds :: Map DocumentId a -> Map DocumentId a
                dropIds m = foldr Map.delete m affectedIds

                dropSetIds :: Set DocumentId -> Set DocumentId
                dropSetIds xs = Set.difference xs idSet

                nextBulkSelected :: Set DocumentId
                nextBulkSelected = withWorkspaceOr Set.empty (dropSetIds . (.organize.bulkOrganize.selectedDocIds)) base
            in  clearBulkConfirmIfEmpty nextBulkSelected $ clearConfirmForDocIds True idSet $ modifyWorkspace
                    (\ w -> w
                        { organize = w.organize { bulkOrganize = w.organize.bulkOrganize { selectedDocIds = nextBulkSelected } }
                        , editor   = w.editor
                            { writingStats = w.editor.writingStats { writingGoals = dropIds w.editor.writingStats.writingGoals }
                            }
                        , drafts   = w.drafts
                            { storedDrafts   = dropIds w.drafts.storedDrafts
                            , orphanedDrafts = dropIds w.drafts.orphanedDrafts
                            }
                        , cache    = w.cache
                            { cachedDocLru          = lruWithoutKeys w.cache.cachedDocLru idSet
                            , cachedDocSummaries    = dropIds w.cache.cachedDocSummaries
                            , docViewModes          = dropIds w.cache.docViewModes
                            , viewModeTouchedDocIds = dropSetIds w.cache.viewModeTouchedDocIds
                            }
                        , sync     = w.sync
                            { pendingSaves             = dropIds w.sync.pendingSaves
                            , syncSkippedDocIds        = dropSetIds w.sync.syncSkippedDocIds
                            , failedOfflineWriteDocIds = dropSetIds w.sync.failedOfflineWriteDocIds
                            , pendingSaveRollbacks     = dropIds w.sync.pendingSaveRollbacks
                            , syncConflicts            = dropIds w.sync.syncConflicts
                            , conflictWriteRollbacks   = dropIds w.sync.conflictWriteRollbacks
                            }
                        , cursorState  = w.cursorState
                            { cursorPositions        = dropIds w.cursorState.cursorPositions
                            , dirtyCursorDocIds      = dropSetIds w.cursorState.dirtyCursorDocIds
                            , cursorTouchedInSession = dropSetIds w.cursorState.cursorTouchedInSession
                            , cursorNeedsStamp       = dropSetIds w.cursorState.cursorNeedsStamp
                            }
                        , tools    = w.tools
                            { quickPalette = w.tools.quickPalette
                            { recentDocIds      = foldr removeMruItem w.tools.quickPalette.recentDocIds affectedIds
                            , quickSwitcherDocs = filter (\ d -> not (Set.member d.id idSet)) w.tools.quickPalette.quickSwitcherDocs
                            }
                            }
                        }
                    )
                    base
        when touchedGoalsOrMru $ do
            modifyWorkspaceM (\ w -> w { account = w.account { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq } } })
            persistCurrentUserPrefs env
        for_ affectedIds $ \ did -> do
            io_ (env.offlineStore.deleteCachedDocument uid did)
            io_ (env.offlineStore.deletePendingSave uid did)
            io_ (env.offlineStore.deleteSyncConflict uid did)
            io_ (env.draftStorage.deleteStoredDraft uid did)
            io_ (env.offlineStore.deleteCursorPosition uid did)
            io_ (env.offlineStore.deleteDocViewMode uid did)
            io_ (env.offlineStore.deleteSessionDocUiState (toText st.device.routing.appBasePath) uid did)
            io_ (env.offlineStore.clearPwaLastOpenedDoc (toText st.device.routing.appBasePath) (Just uid) (Just did))
            io_ (env.offlineStore.broadcastTabEvent (TabDocDeleted uid did TabPermanentDelete))
        when clearSelected $ do
            resetEditorForDocumentLeave env
            syncBrowserUrl env HistoryReplace RouteHome

cleanupSoftDeletedDocs :: ClientEnv -> [DocumentId] -> Effect () () ClientState ClientAction
cleanupSoftDeletedDocs _   []          = pure ()
cleanupSoftDeletedDocs env affectedIds = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) -> do
        let uid :: UserId
            uid = authModeUserId mode

            idSet :: Set DocumentId
            idSet = Set.fromList affectedIds

            clearSelected :: Bool
            clearSelected = maybe False (`Set.member` idSet) (selectedDocId st)

            touchedMru :: Bool
            touchedMru = any (`Set.member` idSet) ws.tools.quickPalette.recentDocIds
        modify $ \ s ->
            let base :: ClientState
                base = if clearSelected then clearSelectedDocumentState s else s

                dropIds :: Map DocumentId a -> Map DocumentId a
                dropIds m = foldr Map.delete m affectedIds

                dropSetIds :: Set DocumentId -> Set DocumentId
                dropSetIds xs = Set.difference xs idSet

                nextBulkSelected :: Set DocumentId
                nextBulkSelected = withWorkspaceOr Set.empty (dropSetIds . (.organize.bulkOrganize.selectedDocIds)) base
            in  clearBulkConfirmIfEmpty nextBulkSelected $ clearConfirmForDocIds False idSet $ modifyWorkspace
                    (\ w -> w
                        { organize = w.organize { bulkOrganize = w.organize.bulkOrganize { selectedDocIds = nextBulkSelected } }
                        , drafts   = w.drafts { storedDrafts = dropIds w.drafts.storedDrafts }
                        , cache    = w.cache
                            { cachedDocLru       = lruWithoutKeys w.cache.cachedDocLru idSet
                            , cachedDocSummaries = dropIds w.cache.cachedDocSummaries
                            }
                        , sync     = w.sync
                            { pendingSaves             = dropIds w.sync.pendingSaves
                            , syncSkippedDocIds        = dropSetIds w.sync.syncSkippedDocIds
                            , failedOfflineWriteDocIds = dropSetIds w.sync.failedOfflineWriteDocIds
                            , pendingSaveRollbacks     = dropIds w.sync.pendingSaveRollbacks
                            , syncConflicts            = dropIds w.sync.syncConflicts
                            , conflictWriteRollbacks   = dropIds w.sync.conflictWriteRollbacks
                            }
                        , tools    = w.tools
                            { quickPalette = w.tools.quickPalette
                            { recentDocIds      = foldr removeMruItem w.tools.quickPalette.recentDocIds affectedIds
                            , quickSwitcherDocs = filter (\ d -> not (Set.member d.id idSet)) w.tools.quickPalette.quickSwitcherDocs
                            }
                            }
                        }
                    )
                    base
        when touchedMru $ do
            modifyWorkspaceM (\ w -> w { account = w.account { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq } } })
            persistCurrentUserPrefs env
        for_ affectedIds $ \ did -> do
            io_ (env.offlineStore.deleteCachedDocument uid did)
            io_ (env.offlineStore.deletePendingSave uid did)
            io_ (env.offlineStore.deleteSyncConflict uid did)
            io_ (env.draftStorage.deleteStoredDraft uid did)
            io_ (env.offlineStore.clearPwaLastOpenedDoc (toText st.device.routing.appBasePath) (Just uid) (Just did))
            io_ $ do
                now <- env.getCurrentUtcTime
                env.offlineStore.broadcastTabEvent (TabDocDeleted uid did (TabSoftDelete (Just now)))
        when clearSelected $ do
            resetEditorForDocumentLeave env
            syncBrowserUrl env HistoryReplace RouteHome

cleanupRestoredDocs :: ClientEnv -> [DocumentId] -> Effect () () ClientState ClientAction
cleanupRestoredDocs _   []          = pure ()
cleanupRestoredDocs env affectedIds = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, _ws) -> do
        let uid :: UserId
            uid = authModeUserId mode

            idSet :: Set DocumentId
            idSet = Set.fromList affectedIds

            clearSelected :: Bool
            clearSelected = maybe False (`Set.member` idSet) (selectedDocId st)
        modify $ \ s ->
            let base :: ClientState
                base = if clearSelected then clearSelectedDocumentState s else s

                dropIds :: Map DocumentId a -> Map DocumentId a
                dropIds m = foldr Map.delete m affectedIds

                nextBulkSelected :: Set DocumentId
                nextBulkSelected = withWorkspaceOr Set.empty (\ w -> Set.difference w.organize.bulkOrganize.selectedDocIds idSet) base
            in  clearBulkConfirmIfEmpty nextBulkSelected $ modifyWorkspace
                    (\ w -> w
                        { organize = w.organize { bulkOrganize = w.organize.bulkOrganize { selectedDocIds = nextBulkSelected } }
                        , cache    = w.cache
                            { cachedDocLru       = lruWithoutKeys w.cache.cachedDocLru idSet
                            , cachedDocSummaries = dropIds w.cache.cachedDocSummaries
                            }
                        }
                    )
                    base
        for_ affectedIds $ \ did -> do
            io_ (env.offlineStore.deleteCachedDocument uid did)
            io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid Nothing did initialRevisionNumber))
        when clearSelected $ do
            resetEditorForDocumentLeave env
            syncBrowserUrl env HistoryReplace RouteHome

invalidateMetadataCachesForDocs :: ClientEnv -> Set DocumentId -> Effect () () ClientState ClientAction
invalidateMetadataCachesForDocs env affectedSet = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) -> do
        let uid :: UserId
            uid = authModeUserId mode

            evictIds :: [DocumentId]
            evictIds = [ did | did <- Set.toList affectedSet, not (Map.member did ws.sync.pendingSaves) ]

            selectedAffected :: Bool
            selectedAffected = maybe False (`Set.member` affectedSet) (selectedDocId st)
        unless (null evictIds) $ do
            modifyWorkspaceM $ \ w ->
                let evictSet :: Set DocumentId
                    evictSet = Set.fromList evictIds
                in  w
                    { cache = w.cache
                        { cachedDocLru       = lruWithoutKeys w.cache.cachedDocLru evictSet
                        , cachedDocSummaries = Map.withoutKeys w.cache.cachedDocSummaries evictSet
                        }
                    }
            for_ evictIds $ \ did -> do
                io_ (env.offlineStore.deleteCachedDocument uid did)
                io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid Nothing did initialRevisionNumber))
        when selectedAffected (refreshSelectedDocumentIfClean env)

remapFolderPath :: FolderPath -> FolderPath -> FolderPath -> FolderPath
remapFolderPath fromFp toFp fp
    | fp == fromFp = toFp
    | Txt.isPrefixOf prefix (toText fp) =
        let suffix :: Text
            suffix = Txt.drop (Txt.length (toText fromFp)) (toText fp)
        in  fromRight fp (mkFolderPath (toText toFp <> suffix))
    | otherwise = fp
  where
    prefix :: Text
    prefix = toText fromFp <> "/"

collectAllFilteredDocumentIds ::
       ApiClient
    -> DocumentListQuery
    -> IO (Either ApiClientError [DocumentId])
collectAllFilteredDocumentIds client baseQuery = go Nothing Set.empty []
  where
    go :: Maybe ListCursor -> Set DocumentId -> [DocumentId] -> IO (Either ApiClientError [DocumentId])
    go mCur seen acc = do
        let query :: DocumentListQuery
            query = baseQuery
                { limit  = fromRight defaultListLimitValue (mkListLimit 100)
                , offset = defaultListOffsetValue
                , cursor = mCur
                }
        ePage <- listDocuments client query
        case ePage of
            Left err -> pure (Left err)
            Right page ->
                let freshIds :: [DocumentId]
                    freshIds = [s.id | s <- page.documents, not (Set.member s.id seen)]

                    nextSeen :: Set DocumentId
                    nextSeen = foldr Set.insert seen freshIds

                    nextAcc :: [DocumentId]
                    nextAcc = reverse freshIds <> acc
                in  case page.nextCursor of
                        Just nextCur
                            | not (null freshIds) && Just nextCur /= mCur ->
                                go (Just nextCur) nextSeen nextAcc
                        _ ->
                            pure (Right (reverse nextAcc))

-- | 文書一覧・検索フィルタ・保存検索・ピン・複製・開閉・新規作成・メタデータ編集・保存・ゴミ箱・文書間リンクのサブアクションを処理する。
handleDocumentsAction :: ClientEnv -> DocumentsAction -> Effect () () ClientState ClientAction
handleDocumentsAction env action = case action of
    DocumentsLoaded a1 a2 a3 ->
        handleDocumentsLoaded env a1 a2 a3
    LoadMoreDocuments ->
        handleLoadMoreDocuments env
    MoreDocumentsLoaded a1 a2 a3 ->
        handleMoreDocumentsLoaded env a1 a2 a3
    SelectSortOrder a1 ->
        handleSelectSortOrder env a1
    TagsLoaded a1 a2 a3 ->
        handleTagsLoaded env a1 a2 a3
    FoldersLoaded a1 a2 a3 ->
        handleFoldersLoaded env a1 a2 a3
    RequestStatusFilter a1 ->
        handleRequestStatusFilter env a1
    UpdateListSearchInput a1 ->
        handleUpdateListSearchInput env a1
    ListSearchDebounceFired a1 a2 ->
        handleListSearchDebounceFired env a1 a2
    SubmitListSearch ->
        handleSubmitListSearch env
    SelectFilterTag a1 ->
        handleSelectFilterTag env a1
    AddFilterTag a1 ->
        handleAddFilterTag env a1
    RemoveFilterTag a1 ->
        handleRemoveFilterTag env a1
    SetFilterTagMode a1 ->
        handleSetFilterTagMode env a1
    ToggleFilterUntagged ->
        handleToggleFilterUntagged env
    SelectFilterFormat a1 ->
        handleSelectFilterFormat env a1
    ToggleFilterPinned ->
        handleToggleFilterPinned env
    SelectFilterFolder a1 ->
        handleSelectFilterFolder env a1
    ToggleFolderTreeExpand a1 ->
        handleToggleFolderTreeExpand a1
    ToggleIncludeSubfolders a1 ->
        handleToggleIncludeSubfolders env a1
    ClearFilters ->
        handleClearFilters env
    ToggleSavedSearchForm ->
        handleToggleSavedSearchForm
    UpdateSavedSearchName a1 ->
        handleUpdateSavedSearchName a1
    SaveCurrentSearch ->
        handleSaveCurrentSearch env
    ApplySavedSearch a1 ->
        handleApplySavedSearch env a1
    DeleteSavedSearch a1 ->
        handleDeleteSavedSearch env a1
    TogglePinDocument a1 ->
        handleTogglePinDocument env a1
    DocumentPinToggled a1 a2 a3 a4 ->
        handleDocumentPinToggled env a1 a2 a3 a4
    OfflinePinSourceLoaded a1 a2 a3 a4 ->
        handleOfflinePinSourceLoaded env a1 a2 a3 a4
    DuplicateDocument a1 ->
        handleDuplicateDocument env a1
    DuplicateSourceLoaded a1 a2 a3 ->
        handleDuplicateSourceLoaded env a1 a2 a3
    DocumentDuplicated a1 a2 ->
        handleDocumentDuplicated env a1 a2
    OfflineDuplicateSourceLoaded a1 a2 a3 ->
        handleOfflineDuplicateSourceLoaded env a1 a2 a3
    LocalDocumentDuplicated a1 a2 a3 ->
        handleLocalDocumentDuplicated env a1 a2 a3
    RequestOpenDocument a1 ->
        handleRequestOpenDocument env a1
    RequestOpenSearchResult a1 ->
        handleRequestOpenSearchResult env a1
    DocumentLoaded a1 a2 a3 ->
        handleDocumentLoaded env a1 a2 a3
    SelectedDocumentRefreshed a1 a2 a3 a4 ->
        handleSelectedDocumentRefreshed env a1 a2 a3 a4
    RequestCreateDocument ->
        handleRequestCreateDocument env
    RequestCreateDocumentInFolder a1 ->
        handleRequestCreateDocumentInFolder env a1
    BulkActionFinished a1 a2 a3 ->
        handleBulkActionFinished env a1 a2 a3
    FolderMutationFinished a1 a2 a3 a4 a5 ->
        handleFolderMutationFinished env a1 a2 a3 a4 a5
    TagMutationFinished a1 a2 a3 a4 ->
        handleTagMutationFinished env a1 a2 a3 a4
    DocumentCreated a1 a2 ->
        handleDocumentCreated env a1 a2
    LocalDocumentCreated a1 a2 a3 ->
        handleLocalDocumentCreated env a1 a2 a3
    ReturnToList ->
        handleReturnToList env
    ConfirmDiscardNavigation ->
        handleConfirmDiscardNavigation env
    ConfirmSaveAndNavigate ->
        handleConfirmSaveAndNavigate env
    CancelPendingNavigation ->
        handleCancelPendingNavigation env
    UpdateDraftTitle a1 ->
        handleUpdateDraftTitle env a1
    UpdateDraftFormat a1 ->
        handleUpdateDraftFormat env a1
    UpdateDraftFolder a1 ->
        handleUpdateDraftFolder env a1
    SelectDraftFolderSuggestion a1 ->
        handleSelectDraftFolderSuggestion env a1
    UpdateDraftTags a1 ->
        handleUpdateDraftTags env a1
    ToggleDraftTagSuggestion a1 ->
        handleToggleDraftTagSuggestion env a1
    ToggleMetadataPanel ->
        handleToggleMetadataPanel env
    SetEditorViewMode a1 ->
        handleSetEditorViewMode env a1
    SaveCurrentDocument ->
        handleSaveCurrentDocument env
    DocumentSaved a1 a2 a3 ->
        handleDocumentSaved env a1 a2 a3
    SoftDeleteDocument a1 ->
        handleSoftDeleteDocument env a1
    ConfirmSoftDeleteDocument a1 ->
        handleConfirmSoftDeleteDocument env a1
    CancelSoftDeleteDocument ->
        handleCancelSoftDeleteDocument
    DocumentSoftDeleted a1 a2 a3 ->
        handleDocumentSoftDeleted env a1 a2 a3
    RestoreDocument a1 ->
        handleRestoreDocument env a1
    DocumentRestored a1 a2 a3 ->
        handleDocumentRestored env a1 a2 a3
    RequestPermanentDelete a1 ->
        handleRequestPermanentDelete a1
    CancelPermanentDelete ->
        handleCancelPermanentDelete
    ConfirmPermanentDelete a1 ->
        handleConfirmPermanentDelete env a1
    DocumentPermanentlyDeleted a1 a2 a3 ->
        handleDocumentPermanentlyDeleted env a1 a2 a3
    RequestRestoreAllTrash ->
        handleRequestRestoreAllTrash env
    CancelBulkTrash ->
        handleCancelBulkTrash env
    BulkTrashTargetsLoaded a1 a2 a3 a4 ->
        handleBulkTrashTargetsLoaded env a1 a2 a3 a4
    BulkTrashStepCompleted a1 a2 a3 ->
        handleBulkTrashStepCompleted env a1 a2 a3
    BulkRestoreAllTrashFinished a1 a2 ->
        handleBulkRestoreAllTrashFinished env a1 a2
    RequestEmptyTrash ->
        handleRequestEmptyTrash
    CancelEmptyTrash ->
        handleCancelEmptyTrash
    ConfirmEmptyTrash ->
        handleConfirmEmptyTrash env
    BulkEmptyTrashFinished a1 a2 ->
        handleBulkEmptyTrashFinished env a1 a2
    OpenInternalDocumentLink a1 ->
        handleOpenInternalDocumentLink env a1
    OpenWikiLinkTitle a1 ->
        handleOpenWikiLinkTitle env a1
    WikiLinkLookupLoaded a1 a2 a3 a4 ->
        handleWikiLinkLookupLoaded env a1 a2 a3 a4
    RefreshDocumentBacklinks ->
        handleRefreshDocumentBacklinks env
    BacklinksLoaded a1 a2 a3 a4 ->
        handleBacklinksLoaded env a1 a2 a3 a4
