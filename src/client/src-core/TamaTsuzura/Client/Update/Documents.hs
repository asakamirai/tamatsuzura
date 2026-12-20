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
import           Data.Maybe                      (isJust, isNothing, listToMaybe, maybeToList)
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
    ( EditorToolsMessages(..)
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
    , RenameFolderRequest(..)
    , RenameTagRequest(..)
    , TagFilter(..)
    , TagFilterMode(..)
    , TagListResponse(..)
    , TagMutationResponse(..)
    , UpdateDocumentRequest(..)
    , defaultDocumentListQuery
    , defaultListLimitValue
    , matchesDocumentStatus
    , mkListLimit
    , mkListOffset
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
    ( NoticePersistence(..)
    , StatusNotice(..)
    , ClientEnv(..)
    , ConnectionStatus(..)
    , currentAuthSession
    , currentUserProfile
    , currentUserId
    , MobilePane(..)
    , EditorViewMode(..)
    , InspectorTab(..)
    , ConflictMergeState(..)
    , MergeSession(..)
    , PendingNavigation(..)
    , FilterState(..)
    , defaultFilterState
    , applySavedSearchToFilterState
    , filterStateToSavedSearch
    , PendingSearchJump(..)
    , EditorDraft(..)
    , emptyEditorDraft
    , DraftReconcileResult(..)
    , SearchPanelState(..)
    , RevisionHistoryState(..)
    , resetRevisionHistory
    , BulkPanelMode(..)
    , BulkOrganizeState(..)
    , TemplateModalState(..)
    , BacklinksState(..)
    , MacroUiState(..)
    , ClientState(..)
    , ActiveBatchJob(..)
    , BulkTrashJobState(..)
    , BulkTrashState(..)
    , WritingStatsState(..)
    , PrefsSyncState(..)
    , RoutingState(..)
    , WorkspaceLoadState(..)
    , SavedSearchState(..)
    , QuickPaletteState(..)
    )
import           TamaTsuzura.Client.State.Helpers
    ( draftFromDocument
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
    , clearDirtyFlags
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
    , normalizeViewMode
    , syncPreviewSearchStatus
    , clearSelectedDocumentState
    , resolveWikiLinkTitleInState
    , computeOfflineBacklinksForState
    )
import           TamaTsuzura.Client.Update.Core
    ( syncBrowserUrl
    , isShowingDocumentUrl
    , createLocalOfflineDocumentWithFolder
    , createLocalOfflineDocumentFromRequest
    , duplicateDocumentOffline
    , createLocalDuplicateFromDoc
    , resetEditorForDocumentLeave
    , refreshSelectedDocumentIfClean
    , reloadTagsAndFolders
    , reloadDocumentsForCurrentFilter
    , withAuthedApi
    , guardAuthResponse
    , abortPendingNavHandle
    , isOfflineLogoutContext
    , finalizeLocalLogout
    , syncLocalDraftForCurrentState
    , syncLocalDraftMetaForCurrentState
    , triggerSaveCurrentDocument
    , cacheDocumentLocally
    , queueOfflineDraftSaveWithRevisionMeta
    , scheduleReconnectProbeIfOnline
    , stashSaveConflictFromDraftWithMeta
    , syncEditorFromCurrentState
    , syncEditorForOpen
    , applyPendingSearchJumpIfMatched
    , persistExplicitDocViewMode
    , loadRevisionListForDocument
    , requestDocumentBacklinks
    , ensureSidebarWorkspaceLoaded
    , ensureFullOfflineStoreLoaded
    , schedulePostOpenIdleHydration
    , openOrToggleInspectorTab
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
        when (isRight eDocs && reqSeq == stAfter.listRequestSeq) $
            modify (\ s -> s { workspaceLoad = s.workspaceLoad { listDataLoaded = True } })
        when (stAfter.isServingOfflineCache && reqSeq == stAfter.listRequestSeq) $
            for_ (currentUserId stAfter) $ \ uid ->
                let q :: Text
                    q = Txt.strip stAfter.filterState.searchInput
                in  unless (Txt.null q) $
                        io (OfflineSyncAct . OfflineBodySearchFinished seqNo reqSeq <$> env.offlineStore.searchCachedDocumentsWithMatches uid q)

-- | 'LoadMoreDocuments' アクションを処理する: 文書一覧・ゴミ箱の次ページを追加読み込みする (@offset = length documentSummaries@)
handleLoadMoreDocuments :: ClientEnv -> Effect () () ClientState ClientAction
handleLoadMoreDocuments env = do
    st <- get
    case currentAuthSession st of
        Just _
            | not st.isLoadingDocuments
                && not st.isLoadingMoreDocuments
                && not st.isServingOfflineCache
                && st.networkStatus == NetworkOnline
                && st.serverListOffset < max 0 (st.totalDocuments - length (filter (isLocalDocumentId . (.id)) st.documentSummaries)) ->
                case buildListQueryFromFilter st.filterState of
                    Left vErr ->
                        modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                    Right baseQuery ->
                        let effectiveOffset :: Int
                            effectiveOffset = st.serverListOffset
                        in  case mkListOffset effectiveOffset of
                            Left _ -> pure ()
                            Right nextOffset -> do
                                let authSeq :: SessionSeq
                                    authSeq = st.authSessionSeq

                                    nextSeq :: ReqSeq DocsListTag
                                    nextSeq = nextReqSeq st.listRequestSeq

                                    pageQuery :: DocumentListQuery
                                    pageQuery = baseQuery { offset = nextOffset }
                                modify $ \ s -> s
                                    { listRequestSeq         = nextSeq
                                    , isLoadingMoreDocuments = True
                                    , lastError              = Nothing
                                    }
                                withAuthedApi env (\ api -> DocumentsAct . MoreDocumentsLoaded authSeq nextSeq effectiveOffset <$> listDocuments api pageQuery)
        _ -> pure ()

-- | 'MoreDocumentsLoaded' アクションを処理する: 次ページ @GET /api/documents@ の結果受信 (認証セッション世代番号, リクエスト世代番号, 結果)
handleMoreDocumentsLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq DocsListTag
    -> Int
    -> Either ApiClientError DocumentListResponse
    -> Effect () () ClientState ClientAction
handleMoreDocumentsLoaded env seqNo reqSeq sentOffset eDocs =
    guardAuthResponse env seqNo eDocs $
        modify (applyMoreDocumentsResult env.messages reqSeq sentOffset eDocs)

-- | 'SelectSortOrder' アクションを処理する: 文書一覧のソート順を切り替える
handleSelectSortOrder :: ClientEnv -> DocumentSortOrder -> Effect () () ClientState ClientAction
handleSelectSortOrder env nextSort = do
    st <- get
    when (st.filterState.sortOrder /= nextSort) $ do
        modify (\ s -> s { filterState = s.filterState { sortOrder = nextSort } })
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
        when (fetchedStatus == st.filterState.status) $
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
        when (fetchedStatus == st.filterState.status) $
            modify (applyFoldersResult eFolders)

-- | 'RequestStatusFilter' アクションを処理する: 稼働中 / ゴミ箱タブの切替要求 (未保存変更があれば確認ダイアログ)
handleRequestStatusFilter :: ClientEnv -> DocumentStatusFilter -> Effect () () ClientState ClientAction
handleRequestStatusFilter env nextStatus = do
    st <- get
    if isNothing (currentUserProfile st)
        || st.filterState.status == nextStatus
        || st.bulkOrganize.isMutating
        || st.bulkTrash.isBulkTrashMutating
        then pure ()
        else if isCurrentDocumentDirty st
            then modify (\ s -> s { pendingNavigation = Just (NavSwitchStatus nextStatus) })
            else executeNavigation env (NavSwitchStatus nextStatus)

-- | 'UpdateListSearchInput' アクションを処理する: 文書一覧の検索入力欄の変更 (空クリア時は即時、入力時はデバウンス後に自動再検索)
handleUpdateListSearchInput :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleUpdateListSearchInput env txt = do
    st <- get
    let wasNonEmpty :: Bool
        wasNonEmpty = not (Txt.null (Txt.strip st.filterState.searchInput))

        isNowEmpty :: Bool
        isNowEmpty = Txt.null (Txt.strip txt)

        nextDebSeq :: ReqSeq ListSearchDebounceTag
        nextDebSeq = nextReqSeq st.listSearchDebounceSeq
    modify $ \ s -> s
        { filterState           = s.filterState { searchInput = txt }
        , savedSearch = s.savedSearch { listSearchMatches     = Map.empty }
        , listSearchDebounceSeq = nextDebSeq
        }
    if wasNonEmpty && isNowEmpty
        then reloadDocumentsForCurrentFilter env
        else when (not isNowEmpty && isJust (currentUserProfile st)) $
            io (env.delayMs listSearchDebounceMs >> pure (DocumentsAct (ListSearchDebounceFired st.authSessionSeq nextDebSeq)))

-- | 'ListSearchDebounceFired' アクションを処理する: サイドバー検索入力のデバウンスタイマ発火
handleListSearchDebounceFired :: ClientEnv -> SessionSeq -> ReqSeq ListSearchDebounceTag -> Effect () () ClientState ClientAction
handleListSearchDebounceFired env seqNo debSeq = do
    st <- get
    when (seqNo == st.authSessionSeq && debSeq == st.listSearchDebounceSeq && isJust (currentUserProfile st)) $
        reloadDocumentsForCurrentFilter env

-- | 'SubmitListSearch' アクションを処理する: 文書一覧の検索実行 (進行中デバウンスをキャンセルして即時実行)
handleSubmitListSearch :: ClientEnv -> Effect () () ClientState ClientAction
handleSubmitListSearch = reloadDocumentsForCurrentFilter

-- | 'SelectFilterTag' アクションを処理する: 単一タグセレクトの変更
handleSelectFilterTag :: ClientEnv -> Maybe Tag -> Effect () () ClientState ClientAction
handleSelectFilterTag env mTag = do
    modify $ \ st -> st
        { filterState = st.filterState
            { selectedTags = maybeToList mTag
            , untaggedOnly = False
            }
        }
    reloadDocumentsForCurrentFilter env

-- | 'AddFilterTag' アクションを処理する: 複数タグ絞り込みへタグを 1 件追加する ('maxTagsPerDocument' 上限あり)
handleAddFilterTag :: ClientEnv -> Tag -> Effect () () ClientState ClientAction
handleAddFilterTag env nextTag = do
    st <- get
    let curTags :: [Tag]
        curTags = st.filterState.selectedTags

        canAppend :: Bool
        canAppend = nextTag `notElem` curTags && length curTags < maxTagsPerDocument

        nextTags :: [Tag]
        nextTags = if canAppend then curTags <> [nextTag] else curTags
    when (nextTags /= curTags || st.filterState.untaggedOnly) $ do
        modify $ \ s -> s
            { filterState = s.filterState
                { selectedTags = nextTags
                , untaggedOnly = False
                }
            }
        reloadDocumentsForCurrentFilter env

-- | 'RemoveFilterTag' アクションを処理する: 複数タグ絞り込みから指定タグを 1 件解除する
handleRemoveFilterTag :: ClientEnv -> Tag -> Effect () () ClientState ClientAction
handleRemoveFilterTag env targetTag = do
    st <- get
    let nextTags :: [Tag]
        nextTags = filter (/= targetTag) st.filterState.selectedTags
    when (nextTags /= st.filterState.selectedTags) $ do
        modify (\ s -> s { filterState = s.filterState { selectedTags = nextTags } })
        reloadDocumentsForCurrentFilter env

-- | 'SetFilterTagMode' アクションを処理する: 複数タグ絞り込みの AND / OR 結合モードを切り替える
handleSetFilterTagMode :: ClientEnv -> TagFilterMode -> Effect () () ClientState ClientAction
handleSetFilterTagMode env nextMode = do
    st <- get
    when (st.filterState.tagFilterMode /= nextMode) $ do
        modify (\ s -> s { filterState = s.filterState { tagFilterMode = nextMode } })
        when (length st.filterState.selectedTags >= 2) (reloadDocumentsForCurrentFilter env)

-- | 'ToggleFilterUntagged' アクションを処理する: タグなし文書のみ (@untagged=true@) 絞り込みを切り替える
handleToggleFilterUntagged :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleFilterUntagged env = do
    modify $ \ st ->
        let nextUntagged :: Bool
            nextUntagged = not st.filterState.untaggedOnly
        in  st
                { filterState = st.filterState
                    { untaggedOnly = nextUntagged
                    , selectedTags = if nextUntagged then [] else st.filterState.selectedTags
                    }
                }
    reloadDocumentsForCurrentFilter env

-- | 'SelectFilterFormat' アクションを処理する: 文書フォーマット絞り込み (すべて / Markdown / テキスト) を切り替える
handleSelectFilterFormat :: ClientEnv -> Maybe DocumentFormat -> Effect () () ClientState ClientAction
handleSelectFilterFormat env mFmt = do
    st <- get
    when (st.filterState.selectedFormat /= mFmt) $ do
        modify (\ s -> s { filterState = s.filterState { selectedFormat = mFmt } })
        reloadDocumentsForCurrentFilter env

-- | 'ToggleFilterPinned' アクションを処理する: ピン留め文書のみ (@pinned=true@) 絞り込みを切り替える
handleToggleFilterPinned :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleFilterPinned env = do
    modify (\ st -> st { filterState = st.filterState { onlyPinned = not st.filterState.onlyPinned } })
    reloadDocumentsForCurrentFilter env

-- | 'SelectFilterFolder' アクションを処理する: フォルダフィルタの変更 (すべて / 未分類ルート / 指定フォルダ)
handleSelectFilterFolder :: ClientEnv -> FolderSelection -> Effect () () ClientState ClientAction
handleSelectFilterFolder env nextSel = do
    modify (\ st -> st { filterState = st.filterState { folderSelection = nextSel } })
    reloadDocumentsForCurrentFilter env

-- | 'ToggleFolderTreeExpand' アクションを処理する: フォルダ階層ツリーの指定親フォルダの折りたたみ／展開を切り替える
handleToggleFolderTreeExpand :: FolderPath -> Effect () () ClientState ClientAction
handleToggleFolderTreeExpand fp =
    modify (\ st -> st { collapsedFolders = toggleCollapsedFolder fp st.collapsedFolders })

-- | 'ToggleIncludeSubfolders' アクションを処理する: サブフォルダ含むオプションの変更
handleToggleIncludeSubfolders :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
handleToggleIncludeSubfolders env inc = do
    modify (\ st -> st { filterState = setFilterIncludeSubfolders inc st.filterState })
    reloadDocumentsForCurrentFilter env

-- | 'ClearFilters' アクションを処理する: 検索・タグ・形式・ピン留め・フォルダフィルタの一括解除
handleClearFilters :: ClientEnv -> Effect () () ClientState ClientAction
handleClearFilters env = do
    modify $ \ st -> st
        { filterState = (setFilterStatus st.filterState.status defaultFilterState)
            { sortOrder = st.filterState.sortOrder
            }
        , savedSearch = st.savedSearch { listSearchMatches = Map.empty }
        , lastError         = Nothing
        }
    reloadDocumentsForCurrentFilter env

-- | 'ToggleSavedSearchForm' アクションを処理する: 保存済み検索の作成フォームを開閉する
handleToggleSavedSearchForm :: Effect () () ClientState ClientAction
handleToggleSavedSearchForm =
    modify $ \ st ->
        let nextOpen :: Bool
            nextOpen = not st.savedSearch.savedSearchFormOpen
        in  st
                { savedSearch = st.savedSearch
                    { savedSearchFormOpen  = nextOpen
                    , savedSearchNameInput = if nextOpen then st.savedSearch.savedSearchNameInput else ""
                    }
                }

-- | 'UpdateSavedSearchName' アクションを処理する: 保存済み検索の名前入力欄を更新する
handleUpdateSavedSearchName :: Text -> Effect () () ClientState ClientAction
handleUpdateSavedSearchName txt =
    modify (\ st -> st { savedSearch = st.savedSearch { savedSearchNameInput = txt } })

-- | 'SaveCurrentSearch' アクションを処理する: 現在の検索・絞込条件を保存済み検索（スマートビュー）として保存・同期する
handleSaveCurrentSearch :: ClientEnv -> Effect () () ClientState ClientAction
handleSaveCurrentSearch env = do
    st <- get
    let oUi :: OrganizeUiMessages
        oUi = env.messages.organizeUi

        rawName :: Text
        rawName = Txt.strip st.savedSearch.savedSearchNameInput
    if isNothing (currentUserProfile st)
        then pure ()
        else if Txt.null rawName || Txt.any Char.isControl rawName
            then modify (setAutoDismissNotice oUi.noticeSavedSearchNameEmpty)
            else if length st.savedSearch.savedSearches >= maxSavedSearchesCount
                then modify (setAutoDismissNotice oUi.noticeSavedSearchLimitReached)
                else do
                    let clippedName :: Text
                        clippedName = Txt.take maxSavedSearchNameLength rawName

                        existingIds :: Set Text
                        existingIds = Set.fromList (map (.ssId) st.savedSearch.savedSearches)

                        draftEntry :: SavedSearch
                        draftEntry = filterStateToSavedSearch "" clippedName st.filterState

                        newId :: Text
                        newId = generateUniqueSavedSearchId existingIds draftEntry

                        savedEntry :: SavedSearch
                        savedEntry = draftEntry { ssId = newId }
                    modify $ \ s -> setAutoDismissNotice oUi.noticeSavedSearchSaved s
                        { savedSearch = s.savedSearch
                            { savedSearches        = s.savedSearch.savedSearches <> [savedEntry]
                            , savedSearchFormOpen  = False
                            , savedSearchNameInput = ""
                            }
                        , prefsSync = s.prefsSync { userPrefsMutationSeq = nextReqSeq s.prefsSync.userPrefsMutationSeq }
                        }
                    persistCurrentUserPrefs env
  where
    generateUniqueSavedSearchId :: Set Text -> SavedSearch -> Text
    generateUniqueSavedSearchId existing ss =
        let (tagsTxt, tagModeTxt, untaggedFlag) = case ss.ssTagFilter of
                TagFilterAll       -> ("", toText TagModeAnd, "0")
                TagFilterUntagged  -> ("", toText TagModeAnd, "1")
                TagFilterTags ts m -> (Txt.intercalate "," (map toText (tagSetToList ts)), toText m, "0")

            (folderTxt, unfolderedFlag) = case ss.ssFolderFilter of
                FolderFilterAll       -> ("", "0")
                FolderFilterRoot      -> ("", "1")
                FolderFilterPath fp _ -> (toText fp, "0")

            seed :: Text
            seed = Txt.intercalate "|"
                [ ss.ssName
                , maybe "" toText ss.ssQuery
                , tagsTxt
                , tagModeTxt
                , untaggedFlag
                , folderTxt
                , unfolderedFlag
                , maybe "" toText ss.ssFormat
                , if ss.ssPinned then "1" else "0"
                , maybe "" toText ss.ssSort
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
    case find (\ ss -> ss.ssId == targetId) st.savedSearch.savedSearches of
        Nothing -> pure ()
        Just ss -> do
            modify $ \ s -> s
                { filterState = applySavedSearchToFilterState ss s.filterState
                , lastError   = Nothing
                }
            reloadDocumentsForCurrentFilter env

-- | 'DeleteSavedSearch' アクションを処理する: 指定 ID の保存済み検索を削除して永続化・同期する
handleDeleteSavedSearch :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleDeleteSavedSearch env targetId = do
    st <- get
    let nextSaved :: [SavedSearch]
        nextSaved = filter (\ ss -> ss.ssId /= targetId) st.savedSearch.savedSearches
    when (length nextSaved /= length st.savedSearch.savedSearches) $ do
        modify $ \ s -> setAutoDismissNotice env.messages.organizeUi.noticeSavedSearchDeleted s
            { savedSearch = s.savedSearch { savedSearches        = nextSaved }
            , prefsSync = s.prefsSync { userPrefsMutationSeq = nextReqSeq s.prefsSync.userPrefsMutationSeq }
            }
        persistCurrentUserPrefs env

-- | 'TogglePinDocument' アクションを処理する: 指定稼働中文書のピン留め状態を切り替える (オンライン軽量 API / オフラインキュー両対応)
handleTogglePinDocument :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleTogglePinDocument env docId = do
    st <- get
    case currentUserId st of
        Nothing -> pure ()
        Just uid
            | isSwrPending st
                || Set.member docId st.pinningDocIds
                || fmap fst st.savingDocument == Just docId
                || st.restoringRevisionDoc == Just docId
                || isJust st.mutatingDocumentId
                || st.bulkTrash.isBulkTrashMutating
                || st.bulkOrganize.isMutating
                || st.syncingDocId == Just docId -> pure ()
            | otherwise ->
                case resolvePinTargetState docId st of
                    Nothing -> pure ()
                    Just (_, True) -> pure () -- ゴミ箱内文書はピン留め不可
                    Just (currentPinned, False) -> do
                        let nextPinned :: Bool
                            nextPinned = not currentPinned
                        case currentAuthSession st of
                            Just session
                                | st.networkStatus == NetworkOnline && not (isLocalDocumentId docId) -> do
                                    modify $ \ s -> s
                                        { pinningDocIds = Set.insert docId s.pinningDocIds
                                        , lastError     = Nothing
                                        }
                                    withAuthedApi env (\ api -> DocumentsAct . DocumentPinToggled st.authSessionSeq docId nextPinned <$> setDocumentPinned api session.csrfToken docId nextPinned)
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
                for_ (currentUserId stAfter) $ \ uid -> do
                    io_ (env.offlineStore.broadcastTabEvent (TabDocPinned uid docId updatedSummary.isPinned))
                    case Map.lookup docId stAfter.cachedDocuments of
                        Just cd ->
                            io_ $ do
                                now <- env.getCurrentUtcTime
                                _ <- env.offlineStore.putCachedDocument (CachedDocument cd.ownerId cd.document now)
                                pure ()
                        Nothing
                            | Map.member docId stAfter.cachedDocSummaries ->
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
                    for_ (Map.lookup docId stAfter.pendingSaves) $ \ ps ->
                        io_ $ do
                            eWrite <- env.offlineStore.putPendingSave ps
                            when (isRight eWrite) (env.offlineStore.broadcastTabEvent (TabPendingUpdated uid))
            Left err | isNetworkError err, Just uid <- currentUserId stBefore -> do
                modify $ \ s -> s
                    { pinningDocIds = Set.delete docId s.pinningDocIds
                    , networkStatus = NetworkOffline
                    }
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
    when (seqNo == st.authSessionSeq) $ do
        modify (\ s -> s { pinningDocIds = Set.delete docId s.pinningDocIds })
        case (currentUserId st, eCached) of
            (Just uid, Right (Just cd))
                | cd.ownerId == uid && not (isTrashed cd.document) ->
                    persistOfflinePinToggle env uid cd.document nextPinned
            _ ->
                modify (\ s -> s { lastError = Just env.messages.organizeUi.errOfflinePinNotCached })

-- | 'DuplicateDocument' アクションを処理する: 指定稼働中文書を複製して新規文書として作成する (未保存変更があれば確認ダイアログ)
handleDuplicateDocument :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleDuplicateDocument env docId = do
    st <- get
    if isNothing (currentUserProfile st)
        || isSwrPending st
        || st.isCreatingDocument
        || st.isImportingDocument
        || isJust st.duplicatingDocId
        || isJust st.savingDocument
        || isJust st.restoringRevisionDoc
        || isJust st.mutatingDocumentId
        || st.bulkTrash.isBulkTrashMutating
        || st.bulkOrganize.isMutating
        then pure ()
        else case resolvePinTargetState docId st of
            Just (_, True) -> pure () -- ゴミ箱内文書は複製不可
            _ ->
                if isCurrentDocumentDirty st
                    then modify (\ s -> s { pendingNavigation = Just (NavDuplicateDocument docId) })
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
        when (st.duplicatingDocId == Just docId) $ case (currentAuthSession st, eDoc) of
            (Just session, Right sourceDoc) | not (isTrashed sourceDoc) ->
                let effectiveSource :: Document
                    effectiveSource = case Map.lookup docId st.pendingSaves of
                        Just ps | Just ps.ownerId == currentUserId st -> overlayPendingSaveOnDocument ps sourceDoc
                        _                                             -> sourceDoc
                in  case buildDuplicateDocumentRequest env.messages.organizeUi.duplicateUntitledLabel env.messages.organizeUi.duplicateTitleSuffix effectiveSource of
                    Left vErr ->
                        modify $ \ s -> s
                            { duplicatingDocId = Nothing
                            , lastError        = Just (formatValidationError env.messages vErr)
                            }
                    Right createReq ->
                        withAuthedApi env (\ api -> DocumentsAct . DocumentDuplicated seqNo <$> createDocument api session.csrfToken createReq)
            (_, Right _) ->
                modify (\ s -> s { duplicatingDocId = Nothing })
            (_, Left err)
                | isNetworkError err, Just uid <- currentUserId st -> do
                    modify (\ s -> s { networkStatus = NetworkOffline })
                    duplicateDocumentOffline env uid docId
                    scheduleReconnectProbeIfOnline env
                | otherwise ->
                    modify $ \ s -> s
                        { duplicatingDocId = Nothing
                        , lastError        = Just (formatApiClientError env.messages err)
                        }

-- | 'DocumentDuplicated' アクションを処理する: オンライン複製 @POST /api/documents@ の結果受信
handleDocumentDuplicated ::
       ClientEnv
    -> SessionSeq
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleDocumentDuplicated env seqNo eDoc =
    guardAuthResponse env seqNo eDoc $ do
        stBefore <- get
        case eDoc of
            Right doc -> do
                let shouldReloadList :: Bool
                    shouldReloadList = stBefore.filterState.status == StatusTrashed
                modify $ \ s ->
                    let base :: ClientState
                        base = (applyDocumentCreated env.messages (Right doc) s)
                            { duplicatingDocId             = Nothing
                            , pendingListReloadAfterCreate = False
                            , routing = (applyDocumentCreated env.messages (Right doc) s).routing { pendingDeepLinkDocId         = Nothing }
                            }
                        nextState :: ClientState
                        nextState = if shouldReloadList then base { filterState = defaultFilterState } else base
                    in  setAutoDismissNotice env.messages.organizeUi.noticeDocumentDuplicated nextState
                syncEditorFromCurrentState env False
                cacheDocumentLocally env doc
                syncBrowserUrl env HistoryPush (RouteDocument doc.id)
                when shouldReloadList (reloadDocumentsForCurrentFilter env)
                reloadTagsAndFolders env
                for_ (currentUserId stBefore) $ \ uid ->
                    io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid Nothing doc.id doc.revision))
                io_ (env.sendEditorCmd CmdFocus)
            Left err
                | isNetworkError err, Just uid <- currentUserId stBefore, Just srcId <- stBefore.duplicatingDocId -> do
                    modify (\ s -> s { networkStatus = NetworkOffline })
                    duplicateDocumentOffline env uid srcId
                    scheduleReconnectProbeIfOnline env
                | otherwise ->
                    modify $ \ s -> s
                        { duplicatingDocId = Nothing
                        , lastError        = Just (formatApiClientError env.messages err)
                        }

-- | 'OfflineDuplicateSourceLoaded' アクションを処理する: オフライン複製時の IndexedDB 本文キャッシュ取得結果
handleOfflineDuplicateSourceLoaded ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Either Text (Maybe CachedDocument)
    -> Effect () () ClientState ClientAction
handleOfflineDuplicateSourceLoaded env seqNo docId eCached = do
    st <- get
    when (seqNo == st.authSessionSeq && st.duplicatingDocId == Just docId) $
        case (currentUserId st, eCached) of
            (Just uid, Right (Just cd))
                | cd.ownerId == uid && not (isTrashed cd.document) ->
                    let effectiveDoc :: Document
                        effectiveDoc = case Map.lookup docId st.pendingSaves of
                            Just ps | ps.ownerId == uid -> overlayPendingSaveOnDocument ps cd.document
                            _                           -> cd.document
                    in  createLocalDuplicateFromDoc env uid effectiveDoc
            _ ->
                modify $ \ s -> s
                    { duplicatingDocId = Nothing
                    , lastError        = Just env.messages.organizeUi.errOfflineDuplicateNotCached
                    }

-- | 'LocalDocumentDuplicated' アクションを処理する: オフライン複製ローカル文書の確定結果
handleLocalDocumentDuplicated ::
       ClientEnv
    -> SessionSeq
    -> Document
    -> PendingSyncSave
    -> Effect () () ClientState ClientAction
handleLocalDocumentDuplicated env seqNo localDoc pendingItem = do
    stBefore <- get
    when (seqNo == stBefore.authSessionSeq && isJust (currentUserProfile stBefore)) $ do
        let fromTrash :: Bool
            fromTrash = stBefore.filterState.status == StatusTrashed

            cachedRec :: CachedDocument
            cachedRec = CachedDocument
                { ownerId  = pendingItem.ownerId
                , document = localDoc
                , cachedAt = pendingItem.queuedAt
                }
        modify $ \ s ->
            let base :: ClientState
                base = setAutoDismissNotice env.messages.organizeUi.noticeDuplicatedOffline $ insertCachedDocWithLru cachedRec $
                    (applyDocumentCreated env.messages (Right localDoc) s)
                        { duplicatingDocId             = Nothing
                        , pendingListReloadAfterCreate = False
                        , routing = (applyDocumentCreated env.messages (Right localDoc) s).routing { pendingDeepLinkDocId         = Nothing }
                        , filterState                  = if fromTrash then defaultFilterState else s.filterState
                        , pendingSaves                 = enqueuePendingSave pendingItem s.pendingSaves
                        , pendingOfflineWrites         = s.pendingOfflineWrites + 1
                        }
                cachedFolderRes :: FolderListResponse
                cachedFolderRes = collectFolderListFromSummaries pendingItem.ownerId base.filterState.status base.cachedDocSummaries
                withCounts :: ClientState
                withCounts = base
                    { availableFolders     = cachedFolderRes.folders
                    , folderCountsResponse = cachedFolderRes
                    }
            in  if fromTrash
                    then
                        let activeSummaries :: [DocumentSummary]
                            activeSummaries = filterOfflineSummariesForState pendingItem.ownerId withCounts
                        in  withCounts
                                { documentSummaries     = activeSummaries
                                , totalDocuments        = length activeSummaries
                                , isServingOfflineCache = True
                                }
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
    let parsed :: ParsedSearchQuery
        parsed = parseSearchQueryText (Txt.strip st.filterState.searchInput)

        mJump :: Maybe PendingSearchJump
        mJump = case parsed.includeTerms of
            [] -> Nothing
            (firstTerm : _) ->
                let mHitLine :: Maybe Int
                    mHitLine = fmap positiveIntValue (Map.lookup docId st.savedSearch.listSearchMatches >>= (.firstHitLine))
                in  Just PendingSearchJump
                        { psjDocId      = docId
                        , psjSearchTerm = searchTermRaw firstTerm
                        , psjTargetLine = mHitLine
                        }
    requestOpenDocumentWithJump env mJump docId
    stAfter <- get
    when (fmap (.id) stAfter.selectedDocument == Just docId && isJust stAfter.savedSearch.pendingSearchJump) $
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
    case resolveWikiLinkTitleInState st rawTitle of
        Just targetId ->
            handleRequestOpenDocument env targetId
        Nothing
            | isJust (currentAuthSession st)
                && st.networkStatus == NetworkOnline
                && not st.workspaceLoad.listDataLoaded ->
                case (mkSearchQuery (Txt.strip rawTitle), mkListLimit maxListLimit) of
                    (Right mSearchQ, Right maxLim) -> do
                        let nextSeq :: ReqSeq WikiLinkLookupTag
                            nextSeq = nextReqSeq st.workspaceLoad.wikiLinkLookupSeq

                            lookupQ :: DocumentListQuery
                            lookupQ = defaultDocumentListQuery
                                { status = StatusActive
                                , search = mSearchQ
                                , limit  = maxLim
                                }
                        modify (\ s -> s { workspaceLoad = s.workspaceLoad { wikiLinkLookupSeq = nextSeq } })
                        withAuthedApi env (\ api -> DocumentsAct . WikiLinkLookupLoaded st.authSessionSeq nextSeq rawTitle <$> listDocuments api lookupQ)
                    _ ->
                        modify (setAutoDismissNotice (env.messages.editorToolsUi.backlinksUnresolvedNoticePrefix <> rawTitle))
            | not st.workspaceLoad.fullOfflineStoreLoaded
                && (st.networkStatus == NetworkOffline || isNothing (currentAuthSession st)) -> do
                modify (\ s -> s { workspaceLoad = s.workspaceLoad { pendingWikiLinkTitle = Just rawTitle } })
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
        when (st.workspaceLoad.wikiLinkLookupSeq == lookupSeq) $ case eResp of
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
                | isNetworkError err && not st.workspaceLoad.fullOfflineStoreLoaded -> do
                    modify (\ s -> s { workspaceLoad = s.workspaceLoad { pendingWikiLinkTitle = Just rawTitle } })
                    ensureFullOfflineStoreLoaded env
                | otherwise ->
                    modify (setAutoDismissNotice (env.messages.editorToolsUi.backlinksUnresolvedNoticePrefix <> rawTitle))

-- | 'RefreshDocumentBacklinks' アクションを処理する: 現在選択中文書のバックリンク一覧を再取得・再算出する (M67 Phase 3)
handleRefreshDocumentBacklinks :: ClientEnv -> Effect () () ClientState ClientAction
handleRefreshDocumentBacklinks env = do
    st <- get
    for_ st.selectedDocument (requestDocumentBacklinks env)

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
        when (st.backlinksState.backlinksSeq == blSeq && fmap (.id) st.selectedDocument == Just targetId) $
            case eRes of
                Right resp ->
                    modify $ \ s -> s
                        { backlinksState = s.backlinksState
                            { backlinksDocId     = Just targetId
                            , backlinksLoading   = False
                            , backlinksItems     = resp.backlinks
                            , backlinksTotal     = nonNegativeIntValue resp.total
                            , backlinksFromCache = False
                            }
                        }
                Left err
                    | isNetworkError err, Just curDoc <- st.selectedDocument ->
                        let fallback :: BacklinksResponse
                            fallback = computeOfflineBacklinksForState curDoc st
                        in  modify $ \ s -> s
                                { backlinksState = s.backlinksState
                                    { backlinksDocId     = Just targetId
                                    , backlinksLoading   = False
                                    , backlinksItems     = fallback.backlinks
                                    , backlinksTotal     = nonNegativeIntValue fallback.total
                                    , backlinksFromCache = True
                                    }
                                }
                    | otherwise ->
                        modify $ \ s -> s
                            { backlinksState = s.backlinksState
                                { backlinksDocId   = Just targetId
                                , backlinksLoading = False
                                }
                            }

requestOpenDocumentWithJump :: ClientEnv -> Maybe PendingSearchJump -> DocumentId -> Effect () () ClientState ClientAction
requestOpenDocumentWithJump env mJump docId = do
    modify (\ s -> s { savedSearch = s.savedSearch { pendingSearchJump = mJump } })
    st <- get
    if isNothing (currentUserProfile st)
        then pure ()
        else if fmap (.id) st.selectedDocument == Just docId
            then do
                modify $ \ s -> s
                    { openingDocumentId    = Nothing
                    , routing = s.routing { pendingDeepLinkDocId = Nothing }
                    , mobilePane           = PaneEditor
                    , lastError            = Nothing
                    }
                syncBrowserUrl env HistoryPush (RouteDocument docId)
                -- オフライン時はローカル保持中の文書を待ち時間なく即座に表示したまま完了し、
                -- オンラインかつ未編集時のみバックグラウンドでサーバ最新版へ非破壊リフレッシュする。
                refreshSelectedDocumentIfClean env
            else if isCurrentDocumentDirty st
                then modify (\ s -> s { pendingNavigation = Just (NavOpenDocument docId) })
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
        case st.selectedDocument of
            Just curDoc
                | refreshSeq == st.selectedRefreshSeq
                    && curDoc.id == docId
                    && isNothing st.openingDocumentId ->
                    let hasLocalPending :: Bool
                        hasLocalPending = Map.member docId st.pendingSaves

                        isBusyOrDirty :: Bool
                        isBusyOrDirty =
                            isCurrentDocumentDirty st
                                || isDraftDirty curDoc st.draft
                                || st.hasPendingEditorBody
                                || isJust st.savingDocument
                                || isJust st.mutatingDocumentId
                                || isJust st.restoringRevisionDoc
                                || isJust st.conflictMerge
                                || st.syncingDocId == Just docId
                                || hasLocalPending
                    in  case eDoc of
                            Right doc -> do
                                unless hasLocalPending (cacheDocumentLocally env doc)
                                unless isBusyOrDirty $ do
                                    let bodyChanged :: Bool
                                        bodyChanged =
                                            curDoc.body /= doc.body || st.draft.body /= doc.body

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
                                        reconcileRes = reconcileDocumentWithDraft doc (Map.lookup doc.id st.storedDrafts)

                                        clearCacheNotice :: Maybe StatusNotice -> Maybe StatusNotice
                                        clearCacheNotice mNotice = case mNotice of
                                            Just n | n.message == env.messages.noticeOpenedFromCache -> Nothing
                                            _                                                        -> mNotice
                                    if not docChanged && reconcileRes == NoLocalDraft
                                        then modify $ \ s -> s
                                            { connectionStatus = ConnOnline
                                            , networkStatus    = NetworkOnline
                                            , statusNotice     = clearCacheNotice s.statusNotice
                                            }
                                        else do
                                            modify $ \ s ->
                                                let summary :: DocumentSummary
                                                    summary = toDocumentSummary doc

                                                    presentInList :: Bool
                                                    presentInList = any (\ item -> item.id == doc.id) s.documentSummaries

                                                    nextSummaries :: [DocumentSummary]
                                                    nextSummaries
                                                        | not presentInList = s.documentSummaries
                                                        | matchesDocumentStatus s.filterState.status doc.deletedAt =
                                                            sortDocumentSummaries s.filterState.sortOrder
                                                                (summary : filter (\ item -> item.id /= doc.id) s.documentSummaries)
                                                        | otherwise =
                                                            filter (\ item -> item.id /= doc.id) s.documentSummaries

                                                    removedCount :: Int
                                                    removedCount = max 0 (length s.documentSummaries - length nextSummaries)

                                                    nextTotal :: Int
                                                    nextTotal = max 0 (s.totalDocuments - removedCount)

                                                    nextOffset :: Int
                                                    nextOffset = max 0 (s.serverListOffset - removedCount)

                                                    nextHistory :: RevisionHistoryState
                                                    nextHistory =
                                                        if s.revisionHistory.isHistoryOpen
                                                            then s.revisionHistory
                                                            else resetRevisionHistory s.revisionHistory
                                                in  case reconcileRes of
                                                        RestoreLocalDraft sd ->
                                                            let restoredDraft :: EditorDraft
                                                                restoredDraft = editorDraftFromStored sd
                                                            in  setAutoDismissNotice env.messages.noticeDraftRestored $ syncAllDirtyFlags s
                                                                    { selectedDocument   = Just doc
                                                                    , draft              = restoredDraft
                                                                    , documentSummaries  = nextSummaries
                                                                    , totalDocuments     = nextTotal
                                                                    , serverListOffset   = nextOffset
                                                                    , draftSyncState     = DraftSyncSaved sd.savedAt
                                                                    , restoredDraftDocId = Just doc.id
                                                                    , staleDraftPrompt   = Nothing
                                                                    , editorStats        = computeTextStats (toText restoredDraft.body)
                                                                    , editorViewMode          = normalizeViewMode restoredDraft.format s.editorViewMode
                                                                    , splitFallbackSuppressed = s.splitFallbackSuppressed
                                                                    , editorSyncVersion       = s.editorSyncVersion + 1
                                                                    , canUndo            = False
                                                                    , canRedo            = False
                                                                    , revisionHistory    = nextHistory
                                                                    , connectionStatus   = ConnOnline
                                                                    , networkStatus      = NetworkOnline
                                                                    }
                                                        _ ->
                                                            let nextStoredDrafts :: Map DocumentId StoredDraft
                                                                nextStoredDrafts = case reconcileRes of
                                                                    RedundantLocalDraft -> Map.delete doc.id s.storedDrafts
                                                                    _                   -> s.storedDrafts

                                                                nextStalePrompt :: Maybe StoredDraft
                                                                nextStalePrompt = case reconcileRes of
                                                                    PromptStaleLocalDraft sd -> Just sd
                                                                    _                        -> Nothing
                                                            in  clearDirtyFlags s
                                                                    { selectedDocument  = Just doc
                                                                    , draft             = draftFromDocument doc
                                                                    , documentSummaries = nextSummaries
                                                                    , totalDocuments    = nextTotal
                                                                    , serverListOffset  = nextOffset
                                                                    , storedDrafts      = nextStoredDrafts
                                                                    , staleDraftPrompt  = nextStalePrompt
                                                                    , editorStats       =
                                                                        if bodyChanged
                                                                            then computeTextStats (toText doc.body)
                                                                            else s.editorStats
                                                                    , editorViewMode          = normalizeViewMode doc.format s.editorViewMode
                                                                    , splitFallbackSuppressed = s.splitFallbackSuppressed
                                                                    , editorSyncVersion       =
                                                                        if bodyChanged || editorConfigChanged
                                                                            then s.editorSyncVersion + 1
                                                                            else s.editorSyncVersion
                                                                    , canUndo           = not bodyChanged && s.canUndo
                                                                    , canRedo           = not bodyChanged && s.canRedo
                                                                    , revisionHistory   = nextHistory
                                                                    , connectionStatus  = ConnOnline
                                                                    , networkStatus     = NetworkOnline
                                                                    , statusNotice      = clearCacheNotice s.statusNotice
                                                                    }
                                            case reconcileRes of
                                                RestoreLocalDraft{} ->
                                                    syncEditorFromCurrentState env True
                                                RedundantLocalDraft -> do
                                                    for_ (currentUserId st) (\ uid -> io_ (env.draftStorage.deleteStoredDraft uid doc.id))
                                                    when (bodyChanged || editorConfigChanged) $
                                                        syncEditorFromCurrentState env bodyChanged
                                                _ ->
                                                    when (bodyChanged || editorConfigChanged) $
                                                        syncEditorFromCurrentState env bodyChanged
                                            stAfter <- get
                                            when (docChanged && stAfter.revisionHistory.isHistoryOpen && stAfter.revisionHistory.documentId == Just doc.id) $
                                                loadRevisionListForDocument env doc.id False
                            Left err
                                | isNotFoundError err && not isBusyOrDirty -> do
                                    let mOrphanDraft :: Maybe StoredDraft
                                        mOrphanDraft = Map.lookup docId st.storedDrafts
                                    modify $ \ s ->
                                        let remaining :: [DocumentSummary]
                                            remaining = filter (\ item -> item.id /= docId) s.documentSummaries

                                            removedCount :: Int
                                            removedCount = max 0 (length s.documentSummaries - length remaining)
                                        in  (clearSelectedDocumentState s)
                                                { documentSummaries  = remaining
                                                , totalDocuments     = max 0 (s.totalDocuments - removedCount)
                                                , serverListOffset   = max 0 (s.serverListOffset - removedCount)
                                                , cachedDocuments    = Map.delete docId s.cachedDocuments
                                                , cachedDocSummaries = Map.delete docId s.cachedDocSummaries
                                                , quickPalette = (clearSelectedDocumentState s).quickPalette { recentDocIds       = removeMruItem docId s.quickPalette.recentDocIds }
                                                , storedDrafts       = case mOrphanDraft of
                                                    Just _  -> s.storedDrafts
                                                    Nothing -> Map.delete docId s.storedDrafts
                                                , orphanedDrafts     = case mOrphanDraft of
                                                    Just sd -> Map.insert docId sd s.orphanedDrafts
                                                    Nothing -> s.orphanedDrafts
                                                , mobilePane         = PaneList
                                                , statusNotice       = Nothing
                                                , lastError          = Just (formatApiClientError env.messages err)
                                                }
                                    io_ $
                                        for_ (currentUserId st) $ \ uid -> do
                                            env.offlineStore.deleteCachedDocument uid docId
                                            env.offlineStore.clearPwaLastOpenedDoc (toText st.routing.appBasePath) (Just uid) (Just docId)
                                            when (isNothing mOrphanDraft) (env.draftStorage.deleteStoredDraft uid docId)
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
        let isCurrentOpen :: Bool
            isCurrentOpen = stBefore.openingDocumentId == Just docId

            mHistoryMode :: Maybe HistoryMode
            mHistoryMode = stBefore.routing.openingHistoryMode

            wasDeepLink :: Bool
            wasDeepLink = stBefore.routing.openingFromDeepLink
        if isCurrentOpen && stBefore.workspaceLoad.pendingDocBootstrapId == Just docId
            then modify $ \ s -> s
                { workspaceLoad = s.workspaceLoad
                    { deferredDocLoadResp = Just (seqNo, docId, eDoc)
                    }
                }
            else case eDoc of
            Right serverDoc -> do
                let mPending :: Maybe PendingSyncSave
                    mPending = Map.lookup docId stBefore.pendingSaves

                    doc :: Document
                    doc = maybe serverDoc (`applyPendingSaveToDocument` serverDoc) mPending

                    shouldCleanRedundant :: Bool
                    shouldCleanRedundant =
                        isCurrentOpen
                            && reconcileDocumentWithDraft doc (Map.lookup doc.id stBefore.storedDrafts) == RedundantLocalDraft
                modify $ \ s ->
                    (applyDocumentLoaded env.messages docId (Right doc) s)
                        { connectionStatus = ConnOnline
                        , networkStatus    = NetworkOnline
                        }
                when (isNothing mPending) (cacheDocumentLocally env doc)
                when shouldCleanRedundant $
                    for_ (currentUserId stBefore) (\ uid -> io_ (env.draftStorage.deleteStoredDraft uid docId))
                when isCurrentOpen $
                    for_ mHistoryMode (\ mode -> syncBrowserUrl env mode (RouteDocument doc.id))
                if isCurrentOpen
                    then do
                        syncEditorForOpen env False
                        schedulePostOpenIdleHydration env
                    else syncEditorFromCurrentState env False
            Left err
                | isNetworkError err, isCurrentOpen, Just uid <- currentUserId stBefore, Just cached <- Map.lookup docId stBefore.cachedDocuments, cached.ownerId == uid -> do
                    let wasAutoOpen :: Bool
                        wasAutoOpen = stBefore.autoOpeningDraftId == Just docId

                        effectiveDoc :: Document
                        effectiveDoc = maybe cached.document (`applyPendingSaveToDocument` cached.document) (Map.lookup docId stBefore.pendingSaves)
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
                    , Just uid <- currentUserId stBefore
                    , Map.member docId stBefore.cachedDocSummaries || Map.member docId stBefore.pendingSaves ->
                    let wasAutoOpen :: Bool
                        wasAutoOpen = stBefore.autoOpeningDraftId == Just docId
                    in  io (OfflineSyncAct . CachedDocumentLoaded seqNo docId wasAutoOpen (Just err) <$> env.offlineStore.getCachedDocument uid docId)
                | otherwise -> do
                    when (isNotFoundError err) $
                        for_ (currentUserId stBefore) $ \ uid ->
                            io_ (env.offlineStore.clearPwaLastOpenedDoc (toText stBefore.routing.appBasePath) (Just uid) (Just docId))
                    modify (applyDocumentLoaded env.messages docId (Left err))
                    if isCurrentOpen && wasDeepLink
                        then reconcileFailedDeepLinkRoute env
                        else syncEditorFromCurrentState env False

-- | 'RequestCreateDocument' アクションを処理する: 新規文書作成要求 (未保存変更があれば確認ダイアログ)
handleRequestCreateDocument :: ClientEnv -> Effect () () ClientState ClientAction
handleRequestCreateDocument env = do
    st <- get
    if isNothing (currentUserProfile st) || isSwrPending st || st.isCreatingDocument || st.isImportingDocument || isJust st.duplicatingDocId || st.bulkOrganize.isMutating || st.bulkTrash.isBulkTrashMutating
        then pure ()
        else if isCurrentDocumentDirty st
            then modify (\ s -> s { pendingNavigation = Just NavCreateDocument })
            else executeNavigation env NavCreateDocument

-- | 'RequestCreateDocumentInFolder' アクションを処理する: 指定フォルダ配下への新規文書作成要求 (M66)
handleRequestCreateDocumentInFolder :: ClientEnv -> FolderPath -> Effect () () ClientState ClientAction
handleRequestCreateDocumentInFolder env targetFolder = do
    st <- get
    if isNothing (currentUserProfile st) || isSwrPending st || st.isCreatingDocument || st.isImportingDocument || isJust st.duplicatingDocId || st.bulkOrganize.isMutating || st.bulkTrash.isBulkTrashMutating
        then pure ()
        else if isCurrentDocumentDirty st
            then modify (\ s -> s { pendingNavigation = Just (NavCreateInFolder targetFolder) })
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
        let mPendingFolder :: Maybe FolderPath
            mPendingFolder = stBefore.bulkOrganize.pendingCreateFolder

            mPendingTplReq :: Maybe CreateDocumentRequest
            mPendingTplReq = stBefore.templateModal.tplPendingCreateReq
        case eDoc of
            Left err | isNetworkError err -> do
                modify $ \ s -> s
                    { isCreatingDocument           = False
                    , pendingListReloadAfterCreate = False
                    , bulkOrganize                 = s.bulkOrganize { pendingCreateFolder = Nothing }
                    , networkStatus                = NetworkOffline
                    }
                case mPendingTplReq of
                    Just tplReq -> createLocalOfflineDocumentFromRequest env tplReq
                    Nothing     -> createLocalOfflineDocumentWithFolder env mPendingFolder
                scheduleReconnectProbeIfOnline env
            _ -> do
                let shouldReloadList :: Bool
                    shouldReloadList = stBefore.pendingListReloadAfterCreate
                modify $ \ s ->
                    let base :: ClientState
                        base = (applyDocumentCreated env.messages eDoc s)
                            { pendingListReloadAfterCreate = False
                            , bulkOrganize                 = s.bulkOrganize { pendingCreateFolder = Nothing }
                            , templateModal                = s.templateModal { tplPendingCreateReq = Nothing }
                            }
                        withNotice :: ClientState
                        withNotice = case (eDoc, mPendingTplReq) of
                            (Right _, Just _) -> setAutoDismissNotice env.messages.templateUi.noticeDocCreatedFromTemplate base
                            _                 -> base
                    in  case eDoc of
                            Right _ | shouldReloadList -> withNotice { filterState = defaultFilterState }
                            _                          -> withNotice
                syncEditorFromCurrentState env False
                case eDoc of
                    Right doc -> do
                        modify (\ s -> s { routing = s.routing { pendingDeepLinkDocId = Nothing } })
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
    when (seqNo == stBefore.authSessionSeq && isJust (currentUserProfile stBefore)) $ do
        let fromTrash :: Bool
            fromTrash = stBefore.filterState.status == StatusTrashed

            createdNotice :: Text
            createdNotice =
                if isJust stBefore.templateModal.tplPendingCreateReq
                    then env.messages.templateUi.noticeDocCreatedOfflineTpl
                    else env.messages.noticeCreatedOffline

            cachedRec :: CachedDocument
            cachedRec = CachedDocument
                { ownerId  = pendingItem.ownerId
                , document = localDoc
                , cachedAt = pendingItem.queuedAt
                }
        modify $ \ s ->
            let base :: ClientState
                base = setAutoDismissNotice createdNotice $ insertCachedDocWithLru cachedRec $
                    (applyDocumentCreated env.messages (Right localDoc) s)
                        { pendingListReloadAfterCreate = False
                        , routing = (applyDocumentCreated env.messages (Right localDoc) s).routing { pendingDeepLinkDocId         = Nothing }
                        , bulkOrganize                 = s.bulkOrganize { pendingCreateFolder = Nothing }
                        , templateModal                = s.templateModal { tplPendingCreateReq = Nothing }
                        , filterState                  = if fromTrash then defaultFilterState else s.filterState
                        , pendingSaves                 = enqueuePendingSave pendingItem s.pendingSaves
                        , pendingOfflineWrites         = s.pendingOfflineWrites + 1
                        }
                cachedFolderRes :: FolderListResponse
                cachedFolderRes = collectFolderListFromSummaries pendingItem.ownerId base.filterState.status base.cachedDocSummaries
                withCounts :: ClientState
                withCounts = base
                    { availableFolders     = cachedFolderRes.folders
                    , folderCountsResponse = cachedFolderRes
                    }
            in  if fromTrash
                    then
                        let activeSummaries :: [DocumentSummary]
                            activeSummaries = filterOfflineSummariesForState pendingItem.ownerId withCounts
                        in  withCounts
                                { documentSummaries     = activeSummaries
                                , totalDocuments        = length activeSummaries
                                , isServingOfflineCache = True
                                }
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
    if isCurrentDocumentDirty st
        then modify (\ s -> s { pendingNavigation = Just NavReturnToList })
        else do
            flushSelectedCursorPosition env
            for_ (currentUserId st) $ \ uid ->
                io_ (env.offlineStore.clearPwaLastOpenedDoc (toText st.routing.appBasePath) (Just uid) Nothing)
            modify (\ s -> s { mobilePane = PaneList, exportModalOpen = False, quickPalette = s.quickPalette { commandPaletteOpen = False }, routing = s.routing { pendingDeepLinkDocId = Nothing } })
            syncBrowserUrl env HistoryPush RouteHome
            ensureSidebarWorkspaceLoaded env

-- | 'ConfirmDiscardNavigation' アクションを処理する: 未保存変更破棄を確認して保留中の遷移を実行する
handleConfirmDiscardNavigation :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmDiscardNavigation env = do
    st <- get
    case st.pendingNavigation of
        Just NavImportDocument -> do
            -- インポートはファイルピッカーでキャンセルされ得るため、この時点ではドラフトと
            -- Undo 履歴を破棄せず、実際にインポートが成功して新規文書へ切り替わるときに破棄する。
            let mDiscardDocId :: Maybe DocumentId
                mDiscardDocId = fmap (.id) st.selectedDocument
            modify $ \ s -> s
                { pendingNavigation         = Nothing
                , pendingNavAfterSave       = Nothing
                , pendingImportDiscardDocId = mDiscardDocId
                , workspaceLoad             = s.workspaceLoad { logoutProtectedWarning = False }
                }
            executeNavigation env NavImportDocument
        Just (NavDropImport pickRes unsupNames) -> do
            let mDiscardDocId :: Maybe DocumentId
                mDiscardDocId = fmap (.id) st.selectedDocument
            modify $ \ s -> s
                { pendingNavigation         = Nothing
                , pendingNavAfterSave       = Nothing
                , pendingImportDiscardDocId = mDiscardDocId
                , workspaceLoad             = s.workspaceLoad { logoutProtectedWarning = False }
                }
            executeNavigation env (NavDropImport pickRes unsupNames)
        Just NavLogout
            | isOfflineLogoutContext st ->
                finalizeLocalLogout env (currentUserId st) NoticeSticky env.messages.noticeOfflineLocalLoggedOut
        mNav -> do
            let mDiscardDocId :: Maybe DocumentId
                mDiscardDocId = fmap (.id) st.selectedDocument

                shouldRevertDraft :: Bool
                shouldRevertDraft = case mNav of
                    Just NavRecoverOrphanedDraft{} -> True
                    Just NavApplyConflictLocal{}   -> True
                    Just NavRecoverConflictAsNew{} -> True
                    Just NavSaveMergedAsNew        -> True
                    Just NavLogout                 -> True
                    Just NavPopStateRoute{}        -> True
                    Just NavPopStateInvalidShared{} -> True
                    _                              -> False
            modify $ \ s ->
                let base :: ClientState
                    base = s
                        { pendingNavigation         = Nothing
                        , pendingNavAfterSave       = Nothing
                        , pendingImportDiscardDocId = Nothing
                        , workspaceLoad             = s.workspaceLoad { logoutProtectedWarning = False }
                        , storedDrafts              = maybe s.storedDrafts (`Map.delete` s.storedDrafts) mDiscardDocId
                        , draftSyncState            = DraftSyncIdle
                        , restoredDraftDocId        = Nothing
                        , staleDraftPrompt          = Nothing
                        }
                in  if shouldRevertDraft
                        then
                            let resetDraft :: EditorDraft
                                resetDraft = maybe emptyEditorDraft draftFromDocument s.selectedDocument
                            in  clearDirtyFlags base
                                    { draft             = resetDraft
                                    , editorSyncVersion = s.editorSyncVersion + 1
                                    , editorStats       = computeTextStats (toText resetDraft.body)
                                    , canUndo           = False
                                    , canRedo           = False
                                    }
                        else base
            for_ (currentUserId st) $ \ uid ->
                for_ mDiscardDocId (io_ . env.draftStorage.deleteStoredDraft uid)
            when shouldRevertDraft (syncEditorFromCurrentState env True)
            for_ mNav (executeNavigation env)

-- | 'CancelPendingNavigation' アクションを処理する: 未保存変更破棄の確認ダイアログを閉じる
handleCancelPendingNavigation :: ClientEnv -> Effect () () ClientState ClientAction
handleCancelPendingNavigation env = do
    st <- get
    abortPendingNavHandle env st.pendingNavigation
    abortPendingNavHandle env (fmap snd st.pendingNavAfterSave)
    modify $ \ s -> s
        { pendingNavigation   = Nothing
        , pendingNavAfterSave = Nothing
        , savedSearch         = s.savedSearch { pendingSearchJump = Nothing }
        , workspaceLoad       = s.workspaceLoad { logoutProtectedWarning = False }
        }

-- | 'ConfirmSaveAndNavigate' アクションを処理する: 未保存変更を保存してから保留中の遷移を実行する
handleConfirmSaveAndNavigate :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmSaveAndNavigate env = do
    st <- get
    unless (isSwrPending st) $ case st.pendingNavigation of
        Nothing -> pure ()
        Just NavLogout
            | isOfflineLogoutContext st -> pure ()
        Just nav ->
            case st.selectedDocument of
                Just doc
                    | isCurrentDocumentDirty st || isDraftDirty doc st.draft ->
                        let mergeAllowsSave :: Bool
                            mergeAllowsSave = case st.conflictMerge of
                                Nothing -> True
                                Just (MergeReady ms) ->
                                    nav == NavSaveMergedAsNew && not ms.isSavingMerge && not ms.isSavingAsNew
                                Just MergeLoading{} -> False
                        in  if not (isTrashed doc)
                                && isNothing st.savingDocument
                                && isNothing st.restoringRevisionDoc
                                && mergeAllowsSave
                                && st.syncingDocId /= Just doc.id
                                then do
                                    modify (\ s -> s { pendingNavigation = Nothing, pendingNavAfterSave = Just (doc.id, nav), pendingImportDiscardDocId = Nothing, workspaceLoad = s.workspaceLoad { logoutProtectedWarning = False } })
                                    triggerSaveCurrentDocument env
                                else do
                                    abortPendingNavHandle env (Just nav)
                                    modify (\ s -> s { pendingNavigation = Nothing, pendingNavAfterSave = Nothing, savedSearch = s.savedSearch { pendingSearchJump = Nothing }, pendingImportDiscardDocId = Nothing, workspaceLoad = s.workspaceLoad { logoutProtectedWarning = False } })
                _ -> do
                    modify (\ s -> s { pendingNavigation = Nothing, pendingNavAfterSave = Nothing, pendingImportDiscardDocId = Nothing, workspaceLoad = s.workspaceLoad { logoutProtectedWarning = False } })
                    executeNavigation env nav

-- | 'UpdateDraftTitle' アクションを処理する: タイトル入力変更
handleUpdateDraftTitle :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleUpdateDraftTitle env txt = do
    modify $ \ st -> clearAutoDismissNotice $ syncMetaDirtyFlag st
        { draft = setDraftTitle txt st.draft
        }
    syncLocalDraftMetaForCurrentState env

-- | 'UpdateDraftFormat' アクションを処理する: 文書フォーマット切替
-- M67 Phase 1 より Markdown・プレーンテキスト双方でプレビュー／分割表示が有効なため、
-- フォーマット切替時も現在の表示モード・分割フォールバック状態・記憶済み 'docViewModes' を維持する。
handleUpdateDraftFormat :: ClientEnv -> DocumentFormat -> Effect () () ClientState ClientAction
handleUpdateDraftFormat env nextFmt = do
    stBefore <- get
    let shouldReSyncPreviewSearch :: Bool
        shouldReSyncPreviewSearch =
            stBefore.editorViewMode == ModePreview && stBefore.searchPanel.isOpen
    modify $ \ st ->
        let updated :: ClientState
            updated = clearAutoDismissNotice $ syncMetaDirtyFlag st
                { draft = setDraftFormat nextFmt st.draft
                }
        in  if shouldReSyncPreviewSearch
                then syncPreviewSearchStatus Nothing updated
                else updated
    syncLocalDraftMetaForCurrentState env
    syncEditorFromCurrentState env False
    when (shouldReSyncPreviewSearch && not (Txt.null stBefore.searchPanel.query)) $
        io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)

-- | 'UpdateDraftFolder' アクションを処理する: フォルダ入力変更
handleUpdateDraftFolder :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleUpdateDraftFolder env txt = do
    modify $ \ st -> clearAutoDismissNotice $ syncMetaDirtyFlag st
        { draft = setDraftFolder txt st.draft
        }
    syncLocalDraftMetaForCurrentState env

-- | 'SelectDraftFolderSuggestion' アクションを処理する: 整理パネルの既存フォルダ候補タップによる選択・解除 (選択中再タップでルート未設定へ解除)
handleSelectDraftFolderSuggestion :: ClientEnv -> FolderPath -> Effect () () ClientState ClientAction
handleSelectDraftFolderSuggestion env fp = do
    stBefore <- get
    case stBefore.selectedDocument of
        Just doc | not (isTrashed doc) -> do
            let nextFolder :: Text
                nextFolder = applyFolderSuggestion stBefore.draft.folderInput fp
            modify $ \ st -> clearAutoDismissNotice $ syncMetaDirtyFlag st
                { draft = setDraftFolder nextFolder st.draft
                }
            syncLocalDraftMetaForCurrentState env
        _ -> pure ()

-- | 'UpdateDraftTags' アクションを処理する: タグ入力変更
handleUpdateDraftTags :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleUpdateDraftTags env txt = do
    modify $ \ st -> clearAutoDismissNotice $ syncMetaDirtyFlag st
        { draft = setDraftTags txt st.draft
        }
    syncLocalDraftMetaForCurrentState env

-- | 'ToggleDraftTagSuggestion' アクションを処理する: 整理パネルの既存タグ候補タップによる追加・解除・末尾トークン補完
handleToggleDraftTagSuggestion :: ClientEnv -> Tag -> Effect () () ClientState ClientAction
handleToggleDraftTagSuggestion env tg = do
    stBefore <- get
    case stBefore.selectedDocument of
        Just doc | not (isTrashed doc) -> do
            let nextTags :: Text
                nextTags = applyTagSuggestion stBefore.availableTags stBefore.draft.tagsInput tg
            modify $ \ st -> clearAutoDismissNotice $ syncMetaDirtyFlag st
                { draft = setDraftTags nextTags st.draft
                }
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
    let isNarrow :: Bool
        isNarrow = stBefore.isNarrowViewport || stBefore.isCompactViewport

        isSplitBlockedOnNarrow :: Bool
        isSplitBlockedOnNarrow = isNarrow && mode == ModeSplit

        requestedMode :: EditorViewMode
        requestedMode = if isSplitBlockedOnNarrow then ModeEdit else mode

        nextMode :: EditorViewMode
        nextMode = normalizeViewMode stBefore.draft.format requestedMode

        enteredPreviewWithSearch :: Bool
        enteredPreviewWithSearch = nextMode == ModePreview && stBefore.searchPanel.isOpen

        leftPreviewWithSearch :: Bool
        leftPreviewWithSearch =
            stBefore.editorViewMode == ModePreview
                && nextMode /= ModePreview
                && stBefore.searchPanel.isOpen

        shouldPersist :: Bool
        shouldPersist = not isSplitBlockedOnNarrow
    modify $ \ st ->
        let updated :: ClientState
            updated = st
                { editorViewMode          = nextMode
                , splitFallbackSuppressed = not shouldPersist && st.splitFallbackSuppressed
                , viewModeTouchedDocIds   = case st.selectedDocument of
                    Just doc | shouldPersist -> Set.insert doc.id st.viewModeTouchedDocIds
                    _                        -> st.viewModeTouchedDocIds
                , searchPanel             = if enteredPreviewWithSearch then st.searchPanel { showReplace = False } else st.searchPanel
                , macroUiState            = if nextMode == ModePreview then st.macroUiState { macroRepeatError = Nothing } else st.macroUiState
                , headerMenuOpen          = False
                , listBottomMenuOpen      = False
                , toolbarMenuOpen         = False
                , openDocRowMenuId        = Nothing
                }
        in  if enteredPreviewWithSearch
                then syncPreviewSearchStatus Nothing updated
                else updated
    when shouldPersist $
        for_ stBefore.selectedDocument (\ doc -> persistExplicitDocViewMode env doc.id nextMode)
    when enteredPreviewWithSearch $ do
        io_ (env.sendEditorCmd CmdClearSearch)
        unless (Txt.null stBefore.searchPanel.query) $
            io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)
    when leftPreviewWithSearch $ do
        stNow <- get
        let sp :: SearchPanelState
            sp = stNow.searchPanel
        io_ $ env.sendEditorCmd $ CmdApplySearch EditorSearchParams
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
        case eDoc of
            Right doc -> do
                let idChanged :: Bool
                    idChanged = docId /= doc.id

                    -- Idempotency-Key 付き POST が他タブ／前回作成済みの異なる内容の既存文書を返した場合、
                    -- ユーザーの最新ドラフトを旧版で無言上書きしないよう昇格のみ行いドラフトを保護する。
                    idempotencyReplayMismatch :: Bool
                    idempotencyReplayMismatch =
                        idChanged && isLocalDocumentId docId && case stBefore.savingDocument of
                            Just (inFlightId, sentDraft)
                                | inFlightId == docId -> case validateEditorDraft sentDraft of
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
                                fmap (.id) stBefore.selectedDocument == Just docId
                                    || fmap (.id) stBefore.selectedDocument == Just doc.id
                        modify $ \ s ->
                            let hadLocal :: Bool
                                hadLocal = any (\ item -> item.id == docId) s.documentSummaries

                                hadServer :: Bool
                                hadServer = any (\ item -> item.id == doc.id) s.documentSummaries

                                isSameSelected :: Bool
                                isSameSelected =
                                    fmap (.id) s.selectedDocument == Just docId
                                        || fmap (.id) s.selectedDocument == Just doc.id

                                nextSummaries :: [DocumentSummary]
                                nextSummaries = case s.filterState.status of
                                    StatusTrashed -> filter (\ item -> item.id /= docId) s.documentSummaries
                                    _ ->
                                        if hadLocal || hadServer
                                            then sortDocumentSummaries s.filterState.sortOrder
                                                (toDocumentSummary doc : filter (\ item -> item.id /= docId && item.id /= doc.id) s.documentSummaries)
                                            else s.documentSummaries

                                nextTotal :: Int
                                nextTotal = case s.filterState.status of
                                    StatusTrashed
                                        | hadLocal -> max 0 (s.totalDocuments - 1)
                                        | otherwise -> s.totalDocuments
                                    _
                                        | hadLocal && hadServer -> max 0 (s.totalDocuments - 1)
                                        | otherwise -> s.totalDocuments

                                nextStoredDrafts :: Map DocumentId StoredDraft
                                nextStoredDrafts =
                                    let withoutOld :: Map DocumentId StoredDraft
                                        withoutOld = Map.delete docId s.storedDrafts
                                    in  if isSameSelected
                                            then withoutOld
                                            else case Map.lookup docId s.storedDrafts of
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

                                nextS :: ClientState
                                nextS = s
                                    { savingDocument           = Nothing
                                    , savingBaseDocument       = Nothing
                                    , savingRevisionNote       = Nothing
                                    , savingSnapshotLabel      = Nothing
                                    , documentSummaries        = nextSummaries
                                    , totalDocuments           = nextTotal
                                    , selectedDocument         = if isSameSelected then Just doc else s.selectedDocument
                                    , openingDocumentId        = if s.openingDocumentId == Just docId then Just doc.id else s.openingDocumentId
                                    , routing = s.routing { pendingDeepLinkDocId     = if s.routing.pendingDeepLinkDocId == Just docId then Just doc.id else s.routing.pendingDeepLinkDocId }
                                    , restoredDraftDocId       = if s.restoredDraftDocId == Just docId then Just doc.id else s.restoredDraftDocId
                                    , bulkTrash = s.bulkTrash { confirmSoftDelete        = if s.bulkTrash.confirmSoftDelete == Just docId then Nothing else s.bulkTrash.confirmSoftDelete }
                                    , confirmPermanentDelete   = if s.confirmPermanentDelete == Just docId then Nothing else s.confirmPermanentDelete
                                    , storedDrafts             = nextStoredDrafts
                                    , cursorPositions          = maybe s.cursorPositions (\ uid -> renameCursorPositionInMap uid docId doc.id s.cursorPositions) (currentUserId s)
                                    , dirtyCursorDocIds        =
                                        if idChanged && (Set.member docId s.dirtyCursorDocIds || Map.member docId s.cursorPositions)
                                            then Set.insert doc.id (Set.delete docId s.dirtyCursorDocIds)
                                            else s.dirtyCursorDocIds
                                    , cursorTouchedInSession   =
                                        if idChanged
                                            then renameDocIdInSet docId doc.id s.cursorTouchedInSession
                                            else s.cursorTouchedInSession
                                    , cursorNeedsStamp         =
                                        if idChanged
                                            then renameDocIdInSet docId doc.id s.cursorNeedsStamp
                                            else s.cursorNeedsStamp
                                    , docViewModes             =
                                        if idChanged
                                            then renameDocViewModeInMap docId doc.id s.docViewModes
                                            else s.docViewModes
                                    , viewModeTouchedDocIds    =
                                        if idChanged
                                            then renameDocIdInSet docId doc.id s.viewModeTouchedDocIds
                                            else s.viewModeTouchedDocIds
                                    , writingStats = s.writingStats { writingGoals             = renameWritingGoalInMap docId doc.id s.writingStats.writingGoals }
                                    , quickPalette = s.quickPalette { recentDocIds             = renameMruItem docId doc.id s.quickPalette.recentDocIds }
                                    , pendingSaves             = Map.delete docId (Map.delete doc.id s.pendingSaves)
                                    , cachedDocuments          = Map.delete docId s.cachedDocuments
                                    , cachedDocSummaries       = Map.delete docId s.cachedDocSummaries
                                    , syncConflicts            = Map.delete docId (Map.delete doc.id s.syncConflicts)
                                    , failedOfflineWriteDocIds = Set.delete docId (Set.delete doc.id s.failedOfflineWriteDocIds)
                                    , pendingSaveRollbacks     = Map.delete docId (Map.delete doc.id s.pendingSaveRollbacks)
                                    , conflictWriteRollbacks   = Map.delete docId (Map.delete doc.id s.conflictWriteRollbacks)
                                    , pendingNavAfterSave      = Nothing
                                    }
                                    & setStickyNotice env.messages.noticeOtherTabUpdated
                            in  if isSameSelected
                                    then syncDirtyFlagsKeepPending nextS
                                    else nextS
                        cacheDocumentLocally env doc
                        abortPendingNavHandle env (fmap snd stBefore.pendingNavAfterSave)
                        stAfter <- get
                        let mMigratedDraft :: Maybe StoredDraft
                            mMigratedDraft =
                                if not wasSelectedBefore
                                    then Map.lookup doc.id stAfter.storedDrafts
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
                                when idChanged $
                                    env.offlineStore.promotePwaLastOpenedDoc (toText stAfter.routing.appBasePath) uid docId doc.id
                            for_ mMigratedDraft env.draftStorage.scheduleSaveDraft
                            when (fmap (.id) stBefore.selectedDocument == Just docId) $
                                env.sendEditorCmd (CmdRenameDocumentId (toText docId) (toText doc.id))
                        when (Map.member docId stBefore.writingStats.writingGoals && docId /= doc.id) $ do
                            modify (\ s -> s { prefsSync = s.prefsSync { userPrefsMutationSeq = nextReqSeq s.prefsSync.userPrefsMutationSeq } })
                            persistCurrentUserPrefs env
                        when (fmap (.id) stAfter.selectedDocument == Just doc.id && isShowingDocumentUrl stAfter) $
                            syncBrowserUrl env HistoryReplace (RouteDocument doc.id)
                        when wasSelectedBefore (syncLocalDraftForCurrentState env)
                    else do
                        modify $ \ s ->
                            let base :: ClientState
                                base = applyDocumentSaved env.messages docId (Right doc) s
                            in  base
                                    { pendingSaves             = Map.delete docId (Map.delete doc.id base.pendingSaves)
                                    , cursorPositions          =
                                        if idChanged
                                            then maybe base.cursorPositions (\ uid -> renameCursorPositionInMap uid docId doc.id base.cursorPositions) (currentUserId base)
                                            else base.cursorPositions
                                    , dirtyCursorDocIds        =
                                        if idChanged && (Set.member docId base.dirtyCursorDocIds || Map.member docId base.cursorPositions)
                                            then Set.insert doc.id (Set.delete docId base.dirtyCursorDocIds)
                                            else base.dirtyCursorDocIds
                                    , cursorTouchedInSession   =
                                        if idChanged
                                            then renameDocIdInSet docId doc.id base.cursorTouchedInSession
                                            else base.cursorTouchedInSession
                                    , cursorNeedsStamp         =
                                        if idChanged
                                            then renameDocIdInSet docId doc.id base.cursorNeedsStamp
                                            else base.cursorNeedsStamp
                                    , docViewModes             =
                                        if idChanged
                                            then renameDocViewModeInMap docId doc.id base.docViewModes
                                            else base.docViewModes
                                    , viewModeTouchedDocIds    =
                                        if idChanged
                                            then renameDocIdInSet docId doc.id base.viewModeTouchedDocIds
                                            else base.viewModeTouchedDocIds
                                    , writingStats = base.writingStats
                                        { writingGoals             =
                                        if idChanged
                                            then renameWritingGoalInMap docId doc.id base.writingStats.writingGoals
                                            else base.writingStats.writingGoals
                                        }
                                    , quickPalette = base.quickPalette
                                        { recentDocIds             =
                                        if idChanged
                                            then renameMruItem docId doc.id base.quickPalette.recentDocIds
                                            else base.quickPalette.recentDocIds
                                        }
                                    , cachedDocuments          = if idChanged then Map.delete docId base.cachedDocuments else base.cachedDocuments
                                    , cachedDocSummaries       = if idChanged then Map.delete docId base.cachedDocSummaries else base.cachedDocSummaries
                                    , syncConflicts            = Map.delete docId (Map.delete doc.id base.syncConflicts)
                                    , failedOfflineWriteDocIds = Set.delete docId (Set.delete doc.id base.failedOfflineWriteDocIds)
                                    , pendingSaveRollbacks     = Map.delete docId (Map.delete doc.id base.pendingSaveRollbacks)
                                    , conflictWriteRollbacks   = Map.delete docId (Map.delete doc.id base.conflictWriteRollbacks)
                                    , openingDocumentId        =
                                        if idChanged && base.openingDocumentId == Just docId
                                            then Just doc.id
                                            else base.openingDocumentId
                                    , routing = base.routing
                                        { pendingDeepLinkDocId     =
                                        if idChanged && base.routing.pendingDeepLinkDocId == Just docId
                                            then Just doc.id
                                            else base.routing.pendingDeepLinkDocId
                                        }
                                    }
                        cacheDocumentLocally env doc
                        stAfter <- get
                        let mMigratedDraft :: Maybe StoredDraft
                            mMigratedDraft =
                                if idChanged && fmap (.id) stAfter.selectedDocument /= Just doc.id
                                    then Map.lookup doc.id stAfter.storedDrafts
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
                                    env.offlineStore.promotePwaLastOpenedDoc (toText stAfter.routing.appBasePath) uid docId doc.id
                            for_ mMigratedDraft env.draftStorage.scheduleSaveDraft
                        when (idChanged && Map.member docId stBefore.writingStats.writingGoals) $ do
                            modify (\ s -> s { prefsSync = s.prefsSync { userPrefsMutationSeq = nextReqSeq s.prefsSync.userPrefsMutationSeq } })
                            persistCurrentUserPrefs env
                        if fmap (.id) stAfter.selectedDocument == Just doc.id
                            then do
                                when idChanged $ do
                                    io_ (env.sendEditorCmd (CmdRenameDocumentId (toText docId) (toText doc.id)))
                                    when (isShowingDocumentUrl stAfter) $
                                        syncBrowserUrl env HistoryReplace (RouteDocument doc.id)
                                if isDraftDirty doc stAfter.draft
                                    then syncLocalDraftForCurrentState env
                                    else for_ (currentUserId stAfter) (\ uid -> io_ (env.draftStorage.deleteStoredDraft uid doc.id))
                            else when (isNothing mMigratedDraft) $
                                for_ (currentUserId stAfter) (\ uid -> io_ (env.draftStorage.deleteStoredDraft uid doc.id))
                        for_ (currentUserId stAfter) $ \ uid ->
                            io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid (if idChanged then Just docId else Nothing) doc.id doc.revision))
                        when (stAfter.revisionHistory.isHistoryOpen && stAfter.revisionHistory.documentId == Just doc.id) $
                            loadRevisionListForDocument env doc.id False
                        when (stAfter.inspectorTab == Just InspectorOrganize && fmap (.id) stAfter.selectedDocument == Just doc.id) $
                            requestDocumentBacklinks env doc
                        reloadTagsAndFolders env
                        flushDirtyCursorsToServer env
                        case (stBefore.savingDocument, stBefore.pendingNavAfterSave) of
                            (Just (inFlightId, _), Just (navDocId, nav))
                                | inFlightId == docId && navDocId == docId -> do
                                    modify (\ s -> s { pendingNavAfterSave = Nothing })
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
                                    modify (\ s -> s { pendingNavAfterSave = Nothing, savedSearch = s.savedSearch { pendingSearchJump = Nothing } })
                            _ -> pure ()
            Left err
                | isNetworkError err, Just (inFlightId, sentDraft) <- stBefore.savingDocument, inFlightId == docId -> do
                    modify $ \ s -> s
                        { savingDocument      = Nothing
                        , savingBaseDocument  = Nothing
                        , savingRevisionNote  = Nothing
                        , savingSnapshotLabel = Nothing
                        , networkStatus       = NetworkOffline
                        }
                    queueOfflineDraftSaveWithRevisionMeta env docId stBefore.savingBaseDocument sentDraft stBefore.savingRevisionNote stBefore.savingSnapshotLabel
                    scheduleReconnectProbeIfOnline env
                | isConflictError err, Just (inFlightId, sentDraft) <- stBefore.savingDocument, inFlightId == docId -> do
                    abortPendingNavHandle env (fmap snd stBefore.pendingNavAfterSave)
                    let (conflictKind, reasonText) =
                            if isDocumentInTrashError err
                                then (ConflictInTrash, env.messages.errSyncInTrashReason)
                                else (ConflictRevisionMismatch, env.messages.errSyncConflictReason)
                    when (isDocumentInTrashError err) $
                        for_ (currentUserId stBefore) $ \ uid ->
                            io_ (env.offlineStore.clearPwaLastOpenedDoc (toText stBefore.routing.appBasePath) (Just uid) (Just docId))
                    modify (\ s -> s { savingDocument = Nothing, savingBaseDocument = Nothing, savingRevisionNote = Nothing, savingSnapshotLabel = Nothing, pendingNavAfterSave = Nothing, savedSearch = s.savedSearch { pendingSearchJump = Nothing }, lastError = Nothing })
                    stashSaveConflictFromDraftWithMeta env docId stBefore.savingBaseDocument sentDraft stBefore.savingRevisionNote stBefore.savingSnapshotLabel conflictKind reasonText
                | isNotFoundError err, Just (inFlightId, sentDraft) <- stBefore.savingDocument, inFlightId == docId -> do
                    abortPendingNavHandle env (fmap snd stBefore.pendingNavAfterSave)
                    for_ (currentUserId stBefore) $ \ uid ->
                        io_ (env.offlineStore.clearPwaLastOpenedDoc (toText stBefore.routing.appBasePath) (Just uid) (Just docId))
                    modify (\ s -> s { savingDocument = Nothing, savingBaseDocument = Nothing, savingRevisionNote = Nothing, savingSnapshotLabel = Nothing, pendingNavAfterSave = Nothing, savedSearch = s.savedSearch { pendingSearchJump = Nothing }, lastError = Nothing })
                    stashSaveConflictFromDraftWithMeta env docId stBefore.savingBaseDocument sentDraft stBefore.savingRevisionNote stBefore.savingSnapshotLabel ConflictServerNotFound env.messages.errSyncNotFoundReason
                | otherwise -> do
                    abortPendingNavHandle env (fmap snd stBefore.pendingNavAfterSave)
                    modify (\ s -> (applyDocumentSaved env.messages docId (Left err) s) { pendingNavAfterSave = Nothing, savedSearch = (applyDocumentSaved env.messages docId (Left err) s).savedSearch { pendingSearchJump = Nothing } })

-- | 'SoftDeleteDocument' アクションを処理する: 文書をゴミ箱へ移動 (@DELETE /api/documents/{id}@; 未保存ドラフトがある場合は確認モーダル経由)
handleSoftDeleteDocument :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleSoftDeleteDocument env docId = do
    st <- get
    unless (isSwrPending st) $ do
        let hasUnsaved :: Bool
            hasUnsaved =
                isLocalDocumentId docId
                    || Map.member docId st.storedDrafts
                    || Map.member docId st.pendingSaves
                    || (fmap (.id) st.selectedDocument == Just docId && isCurrentDocumentDirty st)
        if hasUnsaved
            then modify (\ s -> s { bulkTrash = s.bulkTrash { confirmSoftDelete = Just docId } })
            else executeSoftDelete env docId

-- | 'ConfirmSoftDeleteDocument' アクションを処理する: 未保存ドラフト破棄を承認して指定文書をゴミ箱へ移動する
handleConfirmSoftDeleteDocument :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleConfirmSoftDeleteDocument env docId = do
    st <- get
    unless (isSwrPending st) $ do
        modify (\ s -> s { bulkTrash = s.bulkTrash { confirmSoftDelete = Nothing } })
        executeSoftDelete env docId

-- | 'CancelSoftDeleteDocument' アクションを処理する: 未保存ドラフト付き文書のゴミ箱移動確認モーダルを閉じる
handleCancelSoftDeleteDocument :: Effect () () ClientState ClientAction
handleCancelSoftDeleteDocument =
    modify (\ s -> s { bulkTrash = s.bulkTrash { confirmSoftDelete = Nothing } })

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
            wasSelected = fmap (.id) stBefore.selectedDocument == Just docId
        modify (applyDocumentSoftDeleted env.messages docId eDoc)
        case eDoc of
            Right doc -> do
                cacheDocumentLocally env doc
                modify $ \ s ->
                    let nextBulkSelected :: Set DocumentId
                        nextBulkSelected = Set.delete docId s.bulkOrganize.selectedDocIds
                    in  s
                            { pendingSaves           = Map.delete docId s.pendingSaves
                            , conflictWriteRollbacks = Map.delete docId s.conflictWriteRollbacks
                            , bulkOrganize           = s.bulkOrganize
                                { selectedDocIds             = nextBulkSelected
                                , confirmBulkPermanentDelete = s.bulkOrganize.confirmBulkPermanentDelete && not (Set.null nextBulkSelected)
                                }
                            }
                for_ (currentUserId stBefore) $ \ uid -> do
                    io_ (env.offlineStore.deletePendingSave uid docId)
                    io_ (env.draftStorage.deleteStoredDraft uid docId)
                    io_ (env.offlineStore.clearPwaLastOpenedDoc (toText stBefore.routing.appBasePath) (Just uid) (Just docId))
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
    case currentAuthSession st of
        Just session
            | st.networkStatus == NetworkOnline
                && not (isSwrPending st)
                && not st.bulkTrash.isBulkTrashMutating
                && not st.bulkOrganize.isMutating
                && isNothing st.mutatingDocumentId
                && isNothing st.restoringRevisionDoc -> do
                modify $ \ s -> s
                    { mutatingDocumentId = Just docId
                    , lastError          = Nothing
                    }
                withAuthedApi env (\ api -> DocumentsAct . DocumentRestored st.authSessionSeq docId <$> restoreDocument api session.csrfToken docId)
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
                        nextBulkSelected = Set.delete docId s.bulkOrganize.selectedDocIds
                    in  s
                            { bulkOrganize = s.bulkOrganize
                                { selectedDocIds             = nextBulkSelected
                                , confirmBulkPermanentDelete = s.bulkOrganize.confirmBulkPermanentDelete && not (Set.null nextBulkSelected)
                                }
                            }
                stAfter <- get
                for_ (currentUserId stAfter) $ \ uid ->
                    io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid Nothing doc.id doc.revision))
                reloadTagsAndFolders env
            Left _ -> pure ()

-- | 'RequestPermanentDelete' アクションを処理する: 完全削除の確認ダイアログを表示する
handleRequestPermanentDelete :: DocumentId -> Effect () () ClientState ClientAction
handleRequestPermanentDelete docId = do
    st <- get
    when (not (isSwrPending st) && ((isLocalDocumentId docId && isJust (currentUserProfile st)) || (isJust (currentAuthSession st) && st.networkStatus == NetworkOnline))) $
        modify (\ s -> s { confirmPermanentDelete = Just docId })

-- | 'CancelPermanentDelete' アクションを処理する: 完全削除の確認ダイアログを閉じる
handleCancelPermanentDelete :: Effect () () ClientState ClientAction
handleCancelPermanentDelete =
    modify (\ st -> st { confirmPermanentDelete = Nothing })

-- | 'ConfirmPermanentDelete' アクションを処理する: 完全削除を確定実行する (@DELETE /api/documents/{id}/permanent@)
handleConfirmPermanentDelete :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleConfirmPermanentDelete env docId = do
    st <- get
    unless (isSwrPending st) $ if isLocalDocumentId docId && isJust (currentUserProfile st)
        then do
            modify (\ s -> s { confirmPermanentDelete = Nothing })
            when (isNothing st.savingDocument && st.syncingDocId /= Just docId) $
                discardLocalUnsyncedDocument env docId
        else case currentAuthSession st of
            Just session
                | st.networkStatus == NetworkOnline
                    && not st.bulkTrash.isBulkTrashMutating
                    && not st.bulkOrganize.isMutating
                    && isNothing st.mutatingDocumentId
                    && isNothing st.restoringRevisionDoc -> do
                    modify $ \ s -> s
                        { confirmPermanentDelete = Nothing
                        , mutatingDocumentId     = Just docId
                        , lastError              = Nothing
                        }
                    withAuthedApi env (\ api -> DocumentsAct . DocumentPermanentlyDeleted st.authSessionSeq docId <$> permanentDeleteDocument api session.csrfToken docId)
            _ ->
                modify (\ s -> s { confirmPermanentDelete = Nothing })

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
        let wasSelected :: Bool
            wasSelected = fmap (.id) stBefore.selectedDocument == Just docId
        modify (applyDocumentPermanentlyDeleted env.messages docId eUnit)
        case eUnit of
            Right () -> do
                modify $ \ s ->
                    let nextBulkSelected :: Set DocumentId
                        nextBulkSelected = Set.delete docId s.bulkOrganize.selectedDocIds
                    in  s
                            { cachedDocuments          = Map.delete docId s.cachedDocuments
                            , cachedDocSummaries       = Map.delete docId s.cachedDocSummaries
                            , pendingSaves             = Map.delete docId s.pendingSaves
                            , syncConflicts            = Map.delete docId s.syncConflicts
                            , failedOfflineWriteDocIds = Set.delete docId s.failedOfflineWriteDocIds
                            , pendingSaveRollbacks     = Map.delete docId s.pendingSaveRollbacks
                            , conflictWriteRollbacks   = Map.delete docId s.conflictWriteRollbacks
                            , orphanedDrafts           = Map.delete docId s.orphanedDrafts
                            , cursorPositions          = Map.delete docId s.cursorPositions
                            , dirtyCursorDocIds        = Set.delete docId s.dirtyCursorDocIds
                            , cursorTouchedInSession   = Set.delete docId s.cursorTouchedInSession
                            , cursorNeedsStamp         = Set.delete docId s.cursorNeedsStamp
                            , docViewModes             = Map.delete docId s.docViewModes
                            , viewModeTouchedDocIds    = Set.delete docId s.viewModeTouchedDocIds
                            , writingStats = s.writingStats { writingGoals             = Map.delete docId s.writingStats.writingGoals }
                            , bulkOrganize             = s.bulkOrganize
                                { selectedDocIds             = nextBulkSelected
                                , confirmBulkPermanentDelete = s.bulkOrganize.confirmBulkPermanentDelete && not (Set.null nextBulkSelected)
                                }
                            }
                when (Map.member docId stBefore.writingStats.writingGoals) $ do
                    modify (\ s -> s { prefsSync = s.prefsSync { userPrefsMutationSeq = nextReqSeq s.prefsSync.userPrefsMutationSeq } })
                    persistCurrentUserPrefs env
                for_ (currentUserId stBefore) $ \ uid -> do
                    io_ (env.offlineStore.deleteCachedDocument uid docId)
                    io_ (env.offlineStore.deletePendingSave uid docId)
                    io_ (env.offlineStore.deleteSyncConflict uid docId)
                    io_ (env.draftStorage.deleteStoredDraft uid docId)
                    io_ (env.offlineStore.deleteCursorPosition uid docId)
                    io_ (env.offlineStore.deleteDocViewMode uid docId)
                    io_ (env.offlineStore.clearPwaLastOpenedDoc (toText stBefore.routing.appBasePath) (Just uid) (Just docId))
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
    when st.bulkTrash.isBulkTrashMutating $ do
        modify $ \ s -> setAutoDismissNotice env.messages.noticeBulkTrashCancelled s
            { bulkTrash = s.bulkTrash
                { isBulkTrashMutating = False
                , bulkTrashSeq        = nextReqSeq s.bulkTrash.bulkTrashSeq
                , bulkTrashProgress   = Nothing
                }
            , activeBatchJob = case s.activeBatchJob of
                Just JobBulkTrash{} -> Nothing
                other               -> other
            }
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
        when (st.bulkTrash.isBulkTrashMutating && st.bulkTrash.bulkTrashSeq == trashSeq) $
            case eIds of
                Left apiErr ->
                    modify $ \ s -> s
                        { bulkTrash = s.bulkTrash
                            { isBulkTrashMutating = False
                            , bulkTrashProgress   = Nothing
                            }
                        , activeBatchJob      = case s.activeBatchJob of
                            Just JobBulkTrash{} -> Nothing
                            other               -> other
                        , lastError           = Just (formatApiClientError env.messages apiErr)
                        }
                Right ids ->
                    let totalCnt :: Int
                        totalCnt = length ids
                    in  if totalCnt == 0
                            then do
                                modify $ \ s -> s
                                    { bulkTrash      = s.bulkTrash { isBulkTrashMutating = False, bulkTrashProgress = Nothing }
                                    , activeBatchJob = case s.activeBatchJob of
                                        Just JobBulkTrash{} -> Nothing
                                        other               -> other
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
                                modify $ \ s -> s
                                    { bulkTrash      = s.bulkTrash { bulkTrashProgress = Just (0, totalCnt) }
                                    , activeBatchJob = Just (JobBulkTrash initJob)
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
        case st.activeBatchJob of
            Just (JobBulkTrash job)
                | st.bulkTrash.isBulkTrashMutating && st.bulkTrash.bulkTrashSeq == trashSeq && job.jobSeq == trashSeq -> do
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
    guardAuthResponse env seqNo eRes $ do
        case eRes of
            Left apiErr ->
                modify $ \ s -> s
                    { bulkTrash = s.bulkTrash
                        { isBulkTrashMutating = False
                        , bulkTrashProgress   = Nothing
                        }
                    , lastError           = Just (formatApiClientError env.messages apiErr)
                    }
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
                    in  setMaybeNotice mNotice s
                            { bulkTrash = s.bulkTrash
                                { isBulkTrashMutating = False
                                , bulkTrashProgress   = Nothing
                                }
                            , lastError           =
                                if okCount == 0 && failCount > 0
                                    then Just (env.messages.errServerPrefix <> " (" <> Txt.pack (show failCount) <> ")")
                                    else Nothing
                            }
                when (okCount > 0) $ do
                    reloadDocumentsForCurrentFilter env
                    reloadTagsAndFolders env

-- | 'RequestEmptyTrash' アクションを処理する: 「ゴミ箱を空にする」確認ダイアログを表示する
handleRequestEmptyTrash :: Effect () () ClientState ClientAction
handleRequestEmptyTrash = do
    st <- get
    when (not st.bulkTrash.isBulkTrashMutating && not (isSwrPending st) && isJust (currentAuthSession st) && st.networkStatus == NetworkOnline) $
        modify (\ s -> s { bulkTrash = s.bulkTrash { confirmEmptyTrash = True } })

-- | 'CancelEmptyTrash' アクションを処理する: 「ゴミ箱を空にする」確認ダイアログを閉じる
handleCancelEmptyTrash :: Effect () () ClientState ClientAction
handleCancelEmptyTrash =
    modify (\ s -> s { bulkTrash = s.bulkTrash { confirmEmptyTrash = False } })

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
    guardAuthResponse env seqNo eRes $ do
        case eRes of
            Left apiErr ->
                modify $ \ s -> s
                    { bulkTrash = s.bulkTrash
                        { isBulkTrashMutating = False
                        , bulkTrashProgress   = Nothing
                        }
                    , lastError           = Just (formatApiClientError env.messages apiErr)
                    }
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
                    in  setMaybeNotice mNotice s
                            { bulkTrash = s.bulkTrash
                                { isBulkTrashMutating = False
                                , bulkTrashProgress   = Nothing
                                }
                            , lastError           =
                                if okCount == 0 && failCount > 0
                                    then Just (env.messages.errServerPrefix <> " (" <> Txt.pack (show failCount) <> ")")
                                    else Nothing
                            }
                when (okCount > 0) $ do
                    reloadDocumentsForCurrentFilter env
                    reloadTagsAndFolders env

resolvePinTargetState :: DocumentId -> ClientState -> Maybe (Bool, Bool)
resolvePinTargetState targetId st =
    case st.selectedDocument of
        Just selDoc | selDoc.id == targetId ->
            Just (selDoc.isPinned, isTrashed selDoc)
        _ -> case Map.lookup targetId st.cachedDocuments of
            Just cd -> Just (cd.document.isPinned, isTrashed cd.document)
            Nothing -> case Map.lookup targetId st.cachedDocSummaries of
                Just cs -> Just (cs.summary.isPinned, isJust cs.summary.deletedAt)
                Nothing ->
                    fmap (\ s -> (s.isPinned, isJust s.deletedAt))
                        (find (\ s -> s.id == targetId) st.documentSummaries)

applyOfflinePinToggle :: ClientEnv -> UserId -> DocumentId -> Bool -> Effect () () ClientState ClientAction
applyOfflinePinToggle env uid targetId nextPinned = do
    st <- get
    let mDoc :: Maybe Document
        mDoc = case st.selectedDocument of
            Just selDoc | selDoc.id == targetId -> Just selDoc
            _ -> case Map.lookup targetId st.cachedDocuments of
                Just cd | cd.ownerId == uid -> Just cd.document
                _ -> case Map.lookup targetId st.pendingSaves of
                    Just ps | ps.ownerId == uid -> Just (documentFromPendingSave ps)
                    _                           -> Nothing
    case mDoc of
        Just doc
            | isTrashed doc -> pure ()
            | otherwise     -> persistOfflinePinToggle env uid doc nextPinned
        Nothing -> do
            modify $ \ s -> s
                { pinningDocIds = Set.insert targetId s.pinningDocIds
                , lastError     = Nothing
                }
            io (DocumentsAct . OfflinePinSourceLoaded st.authSessionSeq targetId nextPinned <$> env.offlineStore.getCachedDocument uid targetId)

persistOfflinePinToggle :: ClientEnv -> UserId -> Document -> Bool -> Effect () () ClientState ClientAction
persistOfflinePinToggle env uid doc nextPinned = do
    st <- get
    let mPrevPending :: Maybe PendingSyncSave
        mPrevPending = Map.lookup doc.id st.pendingSaves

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
        in  setAutoDismissNotice env.messages.organizeUi.noticePinQueuedOffline withPin
                { pendingSaves         = enqueuePendingSave pendingItem withPin.pendingSaves
                , pendingOfflineWrites = withPin.pendingOfflineWrites + 1
                , pendingSaveRollbacks = Map.insertWith (\ _ old -> old) doc.id (baseDoc, mPrevPending) withPin.pendingSaveRollbacks
                , syncSkippedDocIds    = Set.delete doc.id withPin.syncSkippedDocIds
                , lastError            = Nothing
                }
    io $ do
        now <- env.getCurrentUtcTime
        eCache <- env.offlineStore.putCachedDocument (CachedDocument cachedRec.ownerId cachedRec.document now)
        eWrite <- env.offlineStore.putPendingSave pendingItem { queuedAt = now }
        when (isRight eWrite) $ do
            env.offlineStore.broadcastTabEvent (TabDocPinned uid doc.id nextPinned)
            env.offlineStore.broadcastTabEvent (TabPendingUpdated uid)
        pure (OfflineSyncAct (PendingSavePersisted st.authSessionSeq doc.id now eWrite eCache))

executeSoftDelete :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
executeSoftDelete env docId = do
    st <- get
    if isLocalDocumentId docId && isJust (currentUserProfile st)
        then when (isNothing st.savingDocument && st.syncingDocId /= Just docId) $
            discardLocalUnsyncedDocument env docId
        else case currentAuthSession st of
            Just session
                | st.networkStatus == NetworkOnline
                    && not st.bulkTrash.isBulkTrashMutating
                    && not st.bulkOrganize.isMutating
                    && isNothing st.mutatingDocumentId
                    && isNothing st.savingDocument
                    && isNothing st.restoringRevisionDoc
                    && st.syncingDocId /= Just docId -> do
                    modify $ \ s -> s
                        { mutatingDocumentId = Just docId
                        , lastError          = Nothing
                        }
                    withAuthedApi env (\ api -> DocumentsAct . DocumentSoftDeleted st.authSessionSeq docId <$> softDeleteDocument api session.csrfToken docId)
            _ -> pure ()

startBulkTrashOperation :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
startBulkTrashOperation env isEmptyTrash = do
    st <- get
    case currentAuthSession st of
        Just _
            | st.networkStatus == NetworkOnline
                && not (isSwrPending st)
                && not (hasActiveBatchJob st)
                && not st.bulkOrganize.isMutating
                && isNothing st.savingDocument
                && isNothing st.mutatingDocumentId
                && isNothing st.restoringRevisionDoc ->
                case buildListQueryFromFilter (setFilterStatus StatusTrashed st.filterState) of
                    Left vErr ->
                        modify (\ s -> s { bulkTrash = s.bulkTrash { confirmEmptyTrash = False }, lastError = Just (formatValidationError env.messages vErr) })
                    Right baseQuery -> do
                        let seqNo :: SessionSeq
                            seqNo = st.authSessionSeq
                            nextTrashSeq :: ReqSeq BulkTrashTag
                            nextTrashSeq = nextReqSeq st.bulkTrash.bulkTrashSeq
                        modify $ \ s -> s
                            { bulkTrash = s.bulkTrash
                                { isBulkTrashMutating = True
                                , bulkTrashSeq        = nextTrashSeq
                                , bulkTrashProgress   = Just (0, 0)
                                , confirmEmptyTrash   = False
                                }
                            , lastError           = Nothing
                            , statusNotice        = Nothing
                            }
                        withAuthedApi env (\ api -> DocumentsAct . BulkTrashTargetsLoaded seqNo nextTrashSeq isEmptyTrash <$> collectAllFilteredDocumentIds api baseQuery)
        _ -> modify (\ s -> s { bulkTrash = s.bulkTrash { confirmEmptyTrash = False } })

stepBulkTrashOperation ::
       ClientEnv
    -> SessionSeq
    -> BulkTrashJobState
    -> Effect () () ClientState ClientAction
stepBulkTrashOperation env seqNo job = do
    st <- get
    when (st.bulkTrash.isBulkTrashMutating && st.bulkTrash.bulkTrashSeq == job.jobSeq) $
        case splitAt maxBatchDocumentIds job.remainingIds of
            ([], _) -> do
                modify $ \ s -> s
                    { bulkTrash      = s.bulkTrash { bulkTrashProgress = Just (job.totalCount, job.totalCount) }
                    , activeBatchJob = Nothing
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
                modify $ \ s -> s
                    { bulkTrash      = s.bulkTrash { bulkTrashProgress = Just (doneCnt, job.totalCount) }
                    , activeBatchJob = Just (JobBulkTrash nextJob)
                    }
                case currentAuthSession st of
                    Nothing ->
                        modify (\ s -> s { bulkTrash = s.bulkTrash { isBulkTrashMutating = False, bulkTrashProgress = Nothing }, activeBatchJob = Nothing })
                    Just session ->
                        withAuthedApi env $ \ api -> do
                            eRes <- batchMutateDocuments api session.csrfToken batchReq
                            pure (DocumentsAct (BulkTrashStepCompleted seqNo job.jobSeq eRes))

-- | 'BulkOrganizeAct' アクションを処理する: 複数選択一括操作・フォルダ管理・タグ管理の UI 操作 (M66)
handleBulkOrganizeAction :: ClientEnv -> BulkOrganizeAction -> Effect () () ClientState ClientAction
handleBulkOrganizeAction env op = do
    st <- get
    let bo :: BulkOrganizeState
        bo = st.bulkOrganize

        org :: OrganizeUiMessages
        org = env.messages.organizeUi
    case op of
        BulkActToggleSelectMode ->
            when (isJust (currentUserProfile st) && not (isSwrPending st) && not bo.isMutating && not st.bulkTrash.isBulkTrashMutating) $
                if bo.bulkSelectMode
                    then modify $ \ s -> s
                        { bulkOrganize = s.bulkOrganize
                            { bulkSelectMode             = False
                            , selectedDocIds             = Set.empty
                            , activePanel                = BulkPanelNone
                            , bulkFolderInput            = ""
                            , bulkTagsInput              = ""
                            , confirmBulkPermanentDelete = False
                            }
                        }
                    else modify $ \ s -> s
                        { bulkOrganize = s.bulkOrganize
                            { bulkSelectMode             = True
                            , selectedDocIds             = Set.empty
                            , activePanel                = BulkPanelNone
                            , confirmBulkPermanentDelete = False
                            , managingFolder             = Nothing
                            , confirmingFolderTrashDel   = False
                            }
                        }
        BulkActToggleDoc docId ->
            when (bo.bulkSelectMode && not bo.isMutating) $
                if Set.member docId bo.selectedDocIds
                    then modify $ \ s -> s
                        { bulkOrganize = s.bulkOrganize { selectedDocIds = Set.delete docId s.bulkOrganize.selectedDocIds }
                        }
                    else if Set.size bo.selectedDocIds >= maxBatchDocumentIds
                        then modify (setAutoDismissNotice org.bulkSelectLimitNotice)
                        else modify $ \ s -> s
                            { bulkOrganize = s.bulkOrganize { selectedDocIds = Set.insert docId s.bulkOrganize.selectedDocIds }
                            }
        BulkActSelectAllVisible ->
            when (bo.bulkSelectMode && not bo.isMutating) $ do
                let visibleIds :: [DocumentId]
                    visibleIds = map (.id) st.documentSummaries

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
                        updated = s { bulkOrganize = s.bulkOrganize { selectedDocIds = nextSet } }
                    in  if wasCapped
                            then setAutoDismissNotice org.bulkSelectLimitNotice updated
                            else updated
        BulkActClearSelection ->
            unless bo.isMutating $
                modify $ \ s -> s
                    { bulkOrganize = s.bulkOrganize
                        { selectedDocIds             = Set.empty
                        , activePanel                = BulkPanelNone
                        , confirmBulkPermanentDelete = False
                        }
                    }
        BulkActSetPanel nextPanel ->
            when (bo.bulkSelectMode && not bo.isMutating) $
                modify $ \ s -> s
                    { bulkOrganize = s.bulkOrganize
                        { activePanel = if s.bulkOrganize.activePanel == nextPanel then BulkPanelNone else nextPanel
                        }
                    , lastError    = Nothing
                    }
        BulkActUpdateFolderInput txt ->
            modify (\ s -> s { bulkOrganize = s.bulkOrganize { bulkFolderInput = txt } })
        BulkActUpdateTagsInput txt ->
            modify (\ s -> s { bulkOrganize = s.bulkOrganize { bulkTagsInput = txt } })
        BulkActSubmitMoveFolder ->
            unless (isBulkMutationBlocked st) $
                case parseFolderInput bo.bulkFolderInput of
                    Left vErr ->
                        modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                    Right mFolder ->
                        submitBatchAction env (BatchSetFolder mFolder)
        BulkActSubmitMoveToRoot ->
            submitBatchAction env (BatchSetFolder Nothing)
        BulkActSubmitAddTags ->
            unless (isBulkMutationBlocked st) $
                case parseTagsInput bo.bulkTagsInput of
                    Left vErr ->
                        modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                    Right tagSet
                        | null (tagSetToList tagSet) ->
                            modify (\ s -> s { lastError = Just (formatValidationError env.messages (QueryValError EmptyBatchTags)) })
                        | otherwise ->
                            submitBatchAction env (BatchAddTags tagSet)
        BulkActSubmitRemoveTags ->
            unless (isBulkMutationBlocked st) $
                case parseTagsInput bo.bulkTagsInput of
                    Left vErr ->
                        modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                    Right tagSet
                        | null (tagSetToList tagSet) ->
                            modify (\ s -> s { lastError = Just (formatValidationError env.messages (QueryValError EmptyBatchTags)) })
                        | otherwise ->
                            submitBatchAction env (BatchRemoveTags tagSet)
        BulkActSubmitSetPinned pinned ->
            submitBatchAction env (BatchSetPinned pinned)
        BulkActSubmitSoftDelete ->
            submitBatchAction env BatchSoftDelete
        BulkActSubmitRestore ->
            submitBatchAction env BatchRestore
        BulkActRequestPermanentDelete ->
            when (bo.bulkSelectMode && not bo.isMutating && not (isSwrPending st) && not (Set.null bo.selectedDocIds) && st.filterState.status == StatusTrashed) $
                if st.networkStatus /= NetworkOnline || isNothing (currentAuthSession st)
                    then modify (\ s -> s { lastError = Just org.errBulkRequiresOnline })
                    else modify (\ s -> s { bulkOrganize = s.bulkOrganize { confirmBulkPermanentDelete = True }, lastError = Nothing })
        BulkActCancelPermanentDelete ->
            modify (\ s -> s { bulkOrganize = s.bulkOrganize { confirmBulkPermanentDelete = False } })
        BulkActConfirmPermanentDelete -> do
            modify (\ s -> s { bulkOrganize = s.bulkOrganize { confirmBulkPermanentDelete = False } })
            submitBatchAction env BatchPermanentDelete
        BulkActOpenFolderManage fp ->
            unless (bo.isMutating || isSwrPending st) $
                if st.networkStatus /= NetworkOnline || isNothing (currentAuthSession st)
                    then modify (\ s -> s { lastError = Just org.errBulkRequiresOnline })
                    else if bo.managingFolder == Just fp
                        then modify $ \ s -> s
                            { bulkOrganize = s.bulkOrganize
                                { managingFolder           = Nothing
                                , folderRenameInput        = ""
                                , confirmingFolderTrashDel = False
                                }
                            }
                        else modify $ \ s -> s
                            { bulkOrganize = s.bulkOrganize
                                { managingFolder           = Just fp
                                , folderRenameInput        = toText fp
                                , confirmingFolderTrashDel = False
                                }
                            , lastError    = Nothing
                            }
        BulkActCloseFolderManage ->
            modify $ \ s -> s
                { bulkOrganize = s.bulkOrganize
                    { managingFolder           = Nothing
                    , folderRenameInput        = ""
                    , confirmingFolderTrashDel = False
                    }
                }
        BulkActUpdateFolderRenameInput txt ->
            modify $ \ s -> s
                { bulkOrganize = s.bulkOrganize
                    { folderRenameInput        = txt
                    , confirmingFolderTrashDel = False
                    }
                }
        BulkActSubmitRenameFolder ->
            for_ bo.managingFolder $ \ fromFp ->
                if isBulkMutationBlocked st
                    then pure ()
                    else case currentAuthSession st of
                        Just session | st.networkStatus == NetworkOnline ->
                            case mkFolderPath bo.folderRenameInput of
                                Left vErr ->
                                    modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                                Right toFp ->
                                    case validateRenameFolderRequest (RenameFolderRequest fromFp toFp) of
                                        Left vErr ->
                                            modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                                        Right validReq -> do
                                            modify $ \ s -> s
                                                { bulkOrganize = s.bulkOrganize { isMutating = True, confirmingFolderTrashDel = False }
                                                , lastError    = Nothing
                                                }
                                            withAuthedApi env (\ api -> DocumentsAct . FolderMutationFinished st.authSessionSeq (Just (fromFp, toFp)) Nothing False <$> renameFolder api session.csrfToken validReq)
                        _ ->
                            modify (\ s -> s { lastError = Just org.errBulkRequiresOnline })
        BulkActSubmitDeleteFolderRoot ->
            for_ bo.managingFolder $ \ targetFp ->
                if isBulkMutationBlocked st
                    then pure ()
                    else case currentAuthSession st of
                        Just session | st.networkStatus == NetworkOnline -> do
                            modify $ \ s -> s
                                { bulkOrganize = s.bulkOrganize { isMutating = True, confirmingFolderTrashDel = False }
                                , lastError    = Nothing
                                }
                            let req :: DeleteFolderRequest
                                req = DeleteFolderRequest
                                    { folder = targetFp
                                    , mode   = FolderDeleteMoveToRoot
                                    }
                            withAuthedApi env (\ api -> DocumentsAct . FolderMutationFinished st.authSessionSeq Nothing (Just targetFp) False <$> deleteFolder api session.csrfToken req)
                        _ ->
                            modify (\ s -> s { lastError = Just org.errBulkRequiresOnline })
        BulkActRequestDeleteFolderTrash ->
            when (isJust bo.managingFolder && not bo.isMutating) $
                modify (\ s -> s { bulkOrganize = s.bulkOrganize { confirmingFolderTrashDel = True } })
        BulkActConfirmDeleteFolderTrash ->
            for_ bo.managingFolder $ \ targetFp ->
                if isBulkMutationBlocked st
                    then pure ()
                    else case currentAuthSession st of
                        Just session | st.networkStatus == NetworkOnline -> do
                            modify $ \ s -> s
                                { bulkOrganize = s.bulkOrganize { isMutating = True, confirmingFolderTrashDel = False }
                                , lastError    = Nothing
                                }
                            let req :: DeleteFolderRequest
                                req = DeleteFolderRequest
                                    { folder = targetFp
                                    , mode   = FolderDeleteTrashDocuments
                                    }
                            withAuthedApi env (\ api -> DocumentsAct . FolderMutationFinished st.authSessionSeq Nothing (Just targetFp) True <$> deleteFolder api session.csrfToken req)
                        _ ->
                            modify (\ s -> s { lastError = Just org.errBulkRequiresOnline })
        BulkActToggleTagManager ->
            unless (bo.isMutating || (not bo.tagManagerOpen && isSwrPending st)) $
                if bo.tagManagerOpen
                    then modify $ \ s -> s
                        { bulkOrganize = s.bulkOrganize
                            { tagManagerOpen      = False
                            , managingTag         = Nothing
                            , tagRenameInput      = ""
                            , confirmingTagDelete = False
                            }
                        }
                    else if st.networkStatus /= NetworkOnline || isNothing (currentAuthSession st)
                        then modify (\ s -> s { lastError = Just org.errBulkRequiresOnline })
                        else modify $ \ s -> s
                            { bulkOrganize = s.bulkOrganize
                                { tagManagerOpen      = True
                                , managingTag         = Nothing
                                , tagRenameInput      = ""
                                , confirmingTagDelete = False
                                }
                            , lastError    = Nothing
                            }
        BulkActSelectManageTag tg ->
            unless bo.isMutating $
                if bo.managingTag == Just tg
                    then modify $ \ s -> s
                        { bulkOrganize = s.bulkOrganize
                            { managingTag         = Nothing
                            , tagRenameInput      = ""
                            , confirmingTagDelete = False
                            }
                        }
                    else modify $ \ s -> s
                        { bulkOrganize = s.bulkOrganize
                            { managingTag         = Just tg
                            , tagRenameInput      = toText tg
                            , confirmingTagDelete = False
                            }
                        , lastError    = Nothing
                        }
        BulkActCloseManageTag ->
            modify $ \ s -> s
                { bulkOrganize = s.bulkOrganize
                    { managingTag         = Nothing
                    , tagRenameInput      = ""
                    , confirmingTagDelete = False
                    }
                }
        BulkActUpdateTagRenameInput txt ->
            modify $ \ s -> s
                { bulkOrganize = s.bulkOrganize
                    { tagRenameInput      = txt
                    , confirmingTagDelete = False
                    }
                }
        BulkActSubmitRenameTag ->
            for_ bo.managingTag $ \ fromTag ->
                if isBulkMutationBlocked st
                    then pure ()
                    else case currentAuthSession st of
                        Just session | st.networkStatus == NetworkOnline ->
                            case mkTag bo.tagRenameInput of
                                Left vErr ->
                                    modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                                Right toTag ->
                                    case validateRenameTagRequest (RenameTagRequest fromTag toTag) of
                                        Left vErr ->
                                            modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                                        Right validReq -> do
                                            modify $ \ s -> s
                                                { bulkOrganize = s.bulkOrganize { isMutating = True, confirmingTagDelete = False }
                                                , lastError    = Nothing
                                                }
                                            withAuthedApi env (\ api -> DocumentsAct . TagMutationFinished st.authSessionSeq fromTag (Just toTag) <$> renameTag api session.csrfToken validReq)
                        _ ->
                            modify (\ s -> s { lastError = Just org.errBulkRequiresOnline })
        BulkActRequestDeleteTag ->
            when (isJust bo.managingTag && not bo.isMutating) $
                modify (\ s -> s { bulkOrganize = s.bulkOrganize { confirmingTagDelete = True } })
        BulkActConfirmDeleteTag ->
            for_ bo.managingTag $ \ targetTag ->
                if isBulkMutationBlocked st
                    then pure ()
                    else case currentAuthSession st of
                        Just session | st.networkStatus == NetworkOnline -> do
                            modify $ \ s -> s
                                { bulkOrganize = s.bulkOrganize { isMutating = True, confirmingTagDelete = False }
                                , lastError    = Nothing
                                }
                            withAuthedApi env (\ api -> DocumentsAct . TagMutationFinished st.authSessionSeq targetTag Nothing <$> deleteTag api session.csrfToken targetTag)
                        _ ->
                            modify (\ s -> s { lastError = Just org.errBulkRequiresOnline })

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
                modify $ \ s -> s
                    { bulkOrganize = s.bulkOrganize { isMutating = False, confirmBulkPermanentDelete = False }
                    , lastError    = Just (formatApiClientError env.messages apiErr)
                    }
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
                modify $ \ s -> setAutoDismissNotice noticeText s
                    { bulkOrganize = s.bulkOrganize
                        { isMutating                 = False
                        , selectedDocIds             = Set.empty
                        , activePanel                = BulkPanelNone
                        , bulkFolderInput            = ""
                        , bulkTagsInput              = ""
                        , confirmBulkPermanentDelete = False
                        }
                    , lastError    = Nothing
                    }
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
                modify $ \ s -> s
                    { bulkOrganize = s.bulkOrganize { isMutating = False, confirmingFolderTrashDel = False }
                    , lastError    = Just (formatApiClientError env.messages apiErr)
                    }
            Right resp -> do
                stBefore <- get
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
                        | (did, cs) <- Map.toList stBefore.cachedDocSummaries
                        , not (Map.member did stBefore.pendingSaves)
                        , not isTrashDelete || isNothing cs.summary.deletedAt
                        , matchesTargetFolder cs.summary.folder
                        ]

                    affectedVisibleTrashIds :: [DocumentId]
                    affectedVisibleTrashIds =
                        [ sm.id
                        | isTrashDelete
                        , sm <- stBefore.documentSummaries
                        , not (isLocalDocumentId sm.id)
                        , isNothing sm.deletedAt
                        , matchesTargetFolder sm.folder
                        ]

                    selectedMatched :: Bool
                    selectedMatched = case stBefore.selectedDocument of
                        Just doc -> not (isLocalDocumentId doc.id) && (not isTrashDelete || not (isTrashed doc)) && matchesTargetFolder doc.folder
                        Nothing  -> False

                    selectedMatchedSet :: Set DocumentId
                    selectedMatchedSet = case stBefore.selectedDocument of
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
                modify $ \ s ->
                    let nextFolderSel :: FolderSelection
                        nextFolderSel = case (mRename, mDelete, s.filterState.folderSelection) of
                            (Just (fromFp, toFp), _, FolderSelectPath curFp) ->
                                FolderSelectPath (remapFolderPath fromFp toFp curFp)
                            (_, Just delFp, FolderSelectPath curFp)
                                | isFolderPrefixOf delFp curFp -> FolderSelectAll
                            (_, _, curSel) -> curSel

                        nextCollapsed :: Set FolderPath
                        nextCollapsed = case (mRename, mDelete) of
                            (Just (fromFp, toFp), _) -> Set.map (remapFolderPath fromFp toFp) s.collapsedFolders
                            (_, Just delFp)          -> Set.filter (not . isFolderPrefixOf delFp) s.collapsedFolders
                            _                        -> s.collapsedFolders
                    in  setAutoDismissNotice noticeText s
                            { filterState      = s.filterState { folderSelection = nextFolderSel }
                            , collapsedFolders = nextCollapsed
                            , bulkOrganize     = s.bulkOrganize
                                { isMutating               = False
                                , managingFolder           = Nothing
                                , folderRenameInput        = ""
                                , confirmingFolderTrashDel = False
                                }
                            , lastError        = Nothing
                            }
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
                modify $ \ s -> s
                    { bulkOrganize = s.bulkOrganize { isMutating = False, confirmingTagDelete = False }
                    , lastError    = Just (formatApiClientError env.messages apiErr)
                    }
            Right resp -> do
                stBefore <- get
                let org :: OrganizeUiMessages
                    org = env.messages.organizeUi

                    hasFromTag :: [Tag] -> Bool
                    hasFromTag = elem fromTag

                    affectedCachedIds :: [DocumentId]
                    affectedCachedIds =
                        [ did
                        | (did, cs) <- Map.toList stBefore.cachedDocSummaries
                        , not (Map.member did stBefore.pendingSaves)
                        , hasFromTag (tagSetToList cs.summary.tags)
                        ]

                    selectedMatched :: Bool
                    selectedMatched = case stBefore.selectedDocument of
                        Just doc -> not (isLocalDocumentId doc.id) && hasFromTag (tagSetToList doc.tags)
                        Nothing  -> False

                    affectedAllSet :: Set DocumentId
                    affectedAllSet = Set.union (Set.fromList affectedCachedIds) $ case stBefore.selectedDocument of
                        Just doc | selectedMatched -> Set.singleton doc.id
                        _                          -> Set.empty
                invalidateMetadataCachesForDocs env affectedAllSet
                let noticeText :: Text
                    noticeText = case mToTag of
                        Just _  -> Txt.pack (show resp.affectedCount) <> org.noticeTagRenamedSuffix
                        Nothing -> Txt.pack (show resp.affectedCount) <> org.noticeTagDeletedSuffix
                modify $ \ s ->
                    let nextSelectedTags :: [Tag]
                        nextSelectedTags = case mToTag of
                            Just toTag -> dedupPreserveOrder (map (\ t -> if t == fromTag then toTag else t) s.filterState.selectedTags)
                            Nothing    -> filter (/= fromTag) s.filterState.selectedTags
                    in  setAutoDismissNotice noticeText s
                            { filterState  = s.filterState { selectedTags = nextSelectedTags }
                            , bulkOrganize = s.bulkOrganize
                                { isMutating          = False
                                , managingTag         = Nothing
                                , tagRenameInput      = ""
                                , confirmingTagDelete = False
                                }
                            , lastError    = Nothing
                            }
                reloadDocumentsForCurrentFilter env
                reloadTagsAndFolders env

isBulkMutationBlocked :: ClientState -> Bool
isBulkMutationBlocked st =
    isSwrPending st
        || st.bulkOrganize.isMutating
        || st.bulkTrash.isBulkTrashMutating
        || isJust st.savingDocument
        || isJust st.mutatingDocumentId
        || isJust st.restoringRevisionDoc

submitBatchAction :: ClientEnv -> DocumentBatchAction -> Effect () () ClientState ClientAction
submitBatchAction env batchAct = do
    st <- get
    unless (isBulkMutationBlocked st) $
        case currentAuthSession st of
            Just session | st.networkStatus == NetworkOnline ->
                let rawReq :: DocumentBatchRequest
                    rawReq = DocumentBatchRequest
                        { documentIds = Set.toList st.bulkOrganize.selectedDocIds
                        , action      = batchAct
                        }
                in  case validateDocumentBatchRequest rawReq of
                        Left vErr ->
                            modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                        Right validReq -> do
                            modify $ \ s -> s
                                { bulkOrganize = s.bulkOrganize { isMutating = True, confirmBulkPermanentDelete = False }
                                , lastError    = Nothing
                                }
                            withAuthedApi env (\ api -> DocumentsAct . BulkActionFinished st.authSessionSeq batchAct <$> batchMutateDocuments api session.csrfToken validReq)
            _ ->
                modify (\ s -> s { lastError = Just env.messages.organizeUi.errBulkRequiresOnline })

cleanupPermanentlyDeletedDocs :: ClientEnv -> [DocumentId] -> Effect () () ClientState ClientAction
cleanupPermanentlyDeletedDocs _   []          = pure ()
cleanupPermanentlyDeletedDocs env affectedIds = do
    st <- get
    let idSet :: Set DocumentId
        idSet = Set.fromList affectedIds

        clearSelected :: Bool
        clearSelected = maybe False (\ doc -> Set.member doc.id idSet) st.selectedDocument

        touchedGoalsOrMru :: Bool
        touchedGoalsOrMru =
            any (`Map.member` st.writingStats.writingGoals) affectedIds
                || any (`Set.member` idSet) st.quickPalette.recentDocIds
    modify $ \ s ->
        let base :: ClientState
            base = if clearSelected then clearSelectedDocumentState s else s

            dropIds :: Map DocumentId a -> Map DocumentId a
            dropIds m = foldr Map.delete m affectedIds

            dropSetIds :: Set DocumentId -> Set DocumentId
            dropSetIds xs = Set.difference xs idSet

            nextConfirmDel :: Maybe DocumentId
            nextConfirmDel = case base.confirmPermanentDelete of
                Just did | Set.member did idSet -> Nothing
                other                           -> other

            nextConfirmSoft :: Maybe DocumentId
            nextConfirmSoft = case base.bulkTrash.confirmSoftDelete of
                Just did | Set.member did idSet -> Nothing
                other                           -> other

            nextBulkSelected :: Set DocumentId
            nextBulkSelected = dropSetIds base.bulkOrganize.selectedDocIds
        in  base
                { confirmPermanentDelete   = nextConfirmDel
                , bulkTrash = base.bulkTrash { confirmSoftDelete        = nextConfirmSoft }
                , bulkOrganize             = base.bulkOrganize
                    { selectedDocIds             = nextBulkSelected
                    , confirmBulkPermanentDelete = base.bulkOrganize.confirmBulkPermanentDelete && not (Set.null nextBulkSelected)
                    }
                , cachedDocuments          = dropIds base.cachedDocuments
                , cachedDocSummaries       = dropIds base.cachedDocSummaries
                , storedDrafts             = dropIds base.storedDrafts
                , orphanedDrafts           = dropIds base.orphanedDrafts
                , pendingSaves             = dropIds base.pendingSaves
                , syncSkippedDocIds        = dropSetIds base.syncSkippedDocIds
                , failedOfflineWriteDocIds = dropSetIds base.failedOfflineWriteDocIds
                , pendingSaveRollbacks     = dropIds base.pendingSaveRollbacks
                , syncConflicts            = dropIds base.syncConflicts
                , conflictWriteRollbacks   = dropIds base.conflictWriteRollbacks
                , cursorPositions          = dropIds base.cursorPositions
                , dirtyCursorDocIds        = dropSetIds base.dirtyCursorDocIds
                , cursorTouchedInSession   = dropSetIds base.cursorTouchedInSession
                , cursorNeedsStamp         = dropSetIds base.cursorNeedsStamp
                , docViewModes             = dropIds base.docViewModes
                , viewModeTouchedDocIds    = dropSetIds base.viewModeTouchedDocIds
                , writingStats = base.writingStats { writingGoals             = dropIds base.writingStats.writingGoals }
                , quickPalette = base.quickPalette
                    { recentDocIds             = foldr removeMruItem base.quickPalette.recentDocIds affectedIds
                    , quickSwitcherDocs        = filter (\ d -> not (Set.member d.id idSet)) base.quickPalette.quickSwitcherDocs
                    }
                }
    when touchedGoalsOrMru $ do
        modify (\ s -> s { prefsSync = s.prefsSync { userPrefsMutationSeq = nextReqSeq s.prefsSync.userPrefsMutationSeq } })
        persistCurrentUserPrefs env
    for_ (currentUserId st) $ \ uid ->
        for_ affectedIds $ \ did -> do
            io_ (env.offlineStore.deleteCachedDocument uid did)
            io_ (env.offlineStore.deletePendingSave uid did)
            io_ (env.offlineStore.deleteSyncConflict uid did)
            io_ (env.draftStorage.deleteStoredDraft uid did)
            io_ (env.offlineStore.deleteCursorPosition uid did)
            io_ (env.offlineStore.deleteDocViewMode uid did)
            io_ (env.offlineStore.clearPwaLastOpenedDoc (toText st.routing.appBasePath) (Just uid) (Just did))
            io_ (env.offlineStore.broadcastTabEvent (TabDocDeleted uid did TabPermanentDelete))
    when clearSelected $ do
        resetEditorForDocumentLeave env
        syncBrowserUrl env HistoryReplace RouteHome

cleanupSoftDeletedDocs :: ClientEnv -> [DocumentId] -> Effect () () ClientState ClientAction
cleanupSoftDeletedDocs _   []          = pure ()
cleanupSoftDeletedDocs env affectedIds = do
    st <- get
    let idSet :: Set DocumentId
        idSet = Set.fromList affectedIds

        clearSelected :: Bool
        clearSelected = maybe False (\ doc -> Set.member doc.id idSet) st.selectedDocument

        touchedMru :: Bool
        touchedMru = any (`Set.member` idSet) st.quickPalette.recentDocIds
    modify $ \ s ->
        let base :: ClientState
            base = if clearSelected then clearSelectedDocumentState s else s

            dropIds :: Map DocumentId a -> Map DocumentId a
            dropIds m = foldr Map.delete m affectedIds

            dropSetIds :: Set DocumentId -> Set DocumentId
            dropSetIds xs = Set.difference xs idSet

            nextConfirmSoft :: Maybe DocumentId
            nextConfirmSoft = case base.bulkTrash.confirmSoftDelete of
                Just did | Set.member did idSet -> Nothing
                other                           -> other

            nextBulkSelected :: Set DocumentId
            nextBulkSelected = dropSetIds base.bulkOrganize.selectedDocIds
        in  base
                { bulkTrash = base.bulkTrash { confirmSoftDelete        = nextConfirmSoft }
                , bulkOrganize             = base.bulkOrganize
                    { selectedDocIds             = nextBulkSelected
                    , confirmBulkPermanentDelete = base.bulkOrganize.confirmBulkPermanentDelete && not (Set.null nextBulkSelected)
                    }
                , cachedDocuments          = dropIds base.cachedDocuments
                , cachedDocSummaries       = dropIds base.cachedDocSummaries
                , storedDrafts             = dropIds base.storedDrafts
                , pendingSaves             = dropIds base.pendingSaves
                , syncSkippedDocIds        = dropSetIds base.syncSkippedDocIds
                , failedOfflineWriteDocIds = dropSetIds base.failedOfflineWriteDocIds
                , pendingSaveRollbacks     = dropIds base.pendingSaveRollbacks
                , syncConflicts            = dropIds base.syncConflicts
                , conflictWriteRollbacks   = dropIds base.conflictWriteRollbacks
                , quickPalette = base.quickPalette
                    { recentDocIds             = foldr removeMruItem base.quickPalette.recentDocIds affectedIds
                    , quickSwitcherDocs        = filter (\ d -> not (Set.member d.id idSet)) base.quickPalette.quickSwitcherDocs
                    }
                }
    when touchedMru $ do
        modify (\ s -> s { prefsSync = s.prefsSync { userPrefsMutationSeq = nextReqSeq s.prefsSync.userPrefsMutationSeq } })
        persistCurrentUserPrefs env
    for_ (currentUserId st) $ \ uid ->
        for_ affectedIds $ \ did -> do
            io_ (env.offlineStore.deleteCachedDocument uid did)
            io_ (env.offlineStore.deletePendingSave uid did)
            io_ (env.offlineStore.deleteSyncConflict uid did)
            io_ (env.draftStorage.deleteStoredDraft uid did)
            io_ (env.offlineStore.clearPwaLastOpenedDoc (toText st.routing.appBasePath) (Just uid) (Just did))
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
    let idSet :: Set DocumentId
        idSet = Set.fromList affectedIds

        clearSelected :: Bool
        clearSelected = maybe False (\ doc -> Set.member doc.id idSet) st.selectedDocument
    modify $ \ s ->
        let base :: ClientState
            base = if clearSelected then clearSelectedDocumentState s else s

            dropIds :: Map DocumentId a -> Map DocumentId a
            dropIds m = foldr Map.delete m affectedIds

            nextBulkSelected :: Set DocumentId
            nextBulkSelected = Set.difference base.bulkOrganize.selectedDocIds idSet
        in  base
                { bulkOrganize       = base.bulkOrganize
                    { selectedDocIds             = nextBulkSelected
                    , confirmBulkPermanentDelete = base.bulkOrganize.confirmBulkPermanentDelete && not (Set.null nextBulkSelected)
                    }
                , cachedDocuments    = dropIds base.cachedDocuments
                , cachedDocSummaries = dropIds base.cachedDocSummaries
                }
    for_ (currentUserId st) $ \ uid ->
        for_ affectedIds $ \ did -> do
            io_ (env.offlineStore.deleteCachedDocument uid did)
            io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid Nothing did initialRevisionNumber))
    when clearSelected $ do
        resetEditorForDocumentLeave env
        syncBrowserUrl env HistoryReplace RouteHome

invalidateMetadataCachesForDocs :: ClientEnv -> Set DocumentId -> Effect () () ClientState ClientAction
invalidateMetadataCachesForDocs env affectedSet = do
    st <- get
    let evictIds :: [DocumentId]
        evictIds = [ did | did <- Set.toList affectedSet, not (Map.member did st.pendingSaves) ]

        selectedAffected :: Bool
        selectedAffected = maybe False (\ doc -> Set.member doc.id affectedSet) st.selectedDocument
    unless (null evictIds) $ do
        modify $ \ s ->
            let dropIds :: Map DocumentId a -> Map DocumentId a
                dropIds m = foldr Map.delete m evictIds
            in  s
                    { cachedDocuments    = dropIds s.cachedDocuments
                    , cachedDocSummaries = dropIds s.cachedDocSummaries
                    }
        for_ (currentUserId st) $ \ uid ->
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

dedupPreserveOrder :: Ord a => [a] -> [a]
dedupPreserveOrder = go Set.empty
  where
    go :: Ord a => Set a -> [a] -> [a]
    go _    []       = []
    go seen (x : xs)
        | Set.member x seen = go seen xs
        | otherwise         = x : go (Set.insert x seen) xs

collectAllFilteredDocumentIds ::
       ApiClient
    -> DocumentListQuery
    -> IO (Either ApiClientError [DocumentId])
collectAllFilteredDocumentIds client baseQuery = go 0 Set.empty []
  where
    go :: Int -> Set DocumentId -> [DocumentId] -> IO (Either ApiClientError [DocumentId])
    go offset seen acc =
        case mkListOffset offset of
            Left _ -> pure (Right (reverse acc))
            Right off -> do
                let query :: DocumentListQuery
                    query = baseQuery
                        { limit  = fromRight defaultListLimitValue (mkListLimit 100)
                        , offset = off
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

                            nextOffset :: Int
                            nextOffset = offset + length page.documents
                        in  if null page.documents || nextOffset >= nonNegativeIntValue page.total
                                then pure (Right (reverse nextAcc))
                                else go nextOffset nextSeen nextAcc

-- | 文書一覧・検索フィルタ・保存検索・ピン・複製・開閉・新規作成・メタデータ編集・保存・ゴミ箱・文書間リンクのサブアクションを処理する。
handleDocumentsAction :: ClientEnv -> DocumentsAction -> Effect () () ClientState ClientAction
handleDocumentsAction env action = case action of
    DocumentsLoaded a1 a2 a3 ->
        handleDocumentsLoaded env a1 a2 a3
    LoadMoreDocuments ->
        handleLoadMoreDocuments env
    MoreDocumentsLoaded a1 a2 a3 a4 ->
        handleMoreDocumentsLoaded env a1 a2 a3 a4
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
