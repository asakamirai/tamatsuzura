{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.Update.Documents
    ( handleDocumentsLoaded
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
    , handleSelectedDocumentRefreshed
    , handleDocumentLoaded
    , handleRequestCreateDocument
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
import           Data.List                       (find)
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe, isJust, isNothing, maybeToList)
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
    , createDocument
    , listDocuments
    , permanentDeleteDocument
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
    ( OrganizeUiMessages(..)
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
    ( DocumentListQuery(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderListResponse(..)
    , TagFilterMode(..)
    , TagListResponse(..)
    , UpdateDocumentRequest(..)
    , defaultListLimitValue
    , matchesDocumentStatus
    , mkListLimit
    , mkListOffset
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , UserId
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentSummary(..)
    , FolderPath
    , Tag
    , initialRevisionNumber
    , isTrashed
    , toDocumentSummary
    )
import           TamaTsuzura.Common.Preferences
    ( SavedSearch(..)
    , maxSavedSearchesCount
    , maxSavedSearchNameLength
    )
import           TamaTsuzura.Common.Search
    ( ParsedSearchQuery(..)
    , SearchMatchInfo(..)
    , SearchTerm(..)
    , parseSearchQueryText
    )
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.Common.Validation   (maxTagsPerDocument)

import           TamaTsuzura.Client.Action
    ( ClientAction(..)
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
    , ClientState(..)
    )
import           TamaTsuzura.Client.State.Helpers
    ( draftFromDocument
    , editorDraftFromStored
    , reconcileDocumentWithDraft
    , applyFolderSuggestion
    , applyTagSuggestion
    , validateEditorDraft
    , isDraftDirty
    , applyPendingSaveToDocument
    , documentFromPendingSave
    , insertCachedDocWithLru
    , touchCachedDoc
    , filterOfflineSummariesForState
    , isCurrentDocumentDirty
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
    , resolveDocumentViewMode
    , syncPreviewSearchStatus
    , clearSelectedDocumentState
    )
import           TamaTsuzura.Client.Update.Core
    ( syncBrowserUrl
    , isShowingDocumentUrl
    , createLocalOfflineDocument
    , duplicateDocumentOffline
    , createLocalDuplicateFromDoc
    , resetEditorForDocumentLeave
    , refreshSelectedDocumentIfClean
    , reloadTagsAndFolders
    , reloadDocumentsForCurrentFilter
    , withAuthedApi
    , guardAuthResponse
    , isOfflineLogoutContext
    , finalizeLocalLogout
    , syncLocalDraftForCurrentState
    , syncLocalDraftMetaForCurrentState
    , triggerSaveCurrentDocument
    , cacheDocumentLocally
    , queueOfflineDraftSave
    , scheduleReconnectProbeIfOnline
    , stashSaveConflictFromDraft
    , syncEditorFromCurrentState
    , syncEditorForOpen
    , applyPendingSearchJumpIfMatched
    , persistExplicitDocViewMode
    , loadRevisionListForDocument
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
    -> Int
    -> Int
    -> Either ApiClientError DocumentListResponse
    -> Effect () () ClientState ClientAction
handleDocumentsLoaded env seqNo reqSeq eDocs =
    guardAuthResponse env seqNo eDocs $ do
        modify (applyDocumentsResult env.messages reqSeq eDocs)
        stAfter <- get
        when (stAfter.isServingOfflineCache && reqSeq == stAfter.listRequestSeq) $
            for_ (currentUserId stAfter) $ \ uid ->
                let q :: Text
                    q = Txt.strip stAfter.filterState.searchInput
                in  unless (Txt.null q) $
                        io (OfflineBodySearchFinished seqNo reqSeq <$> env.offlineStore.searchCachedDocumentsWithMatches uid q)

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
                                let authSeq :: Int
                                    authSeq = st.authSessionSeq

                                    nextSeq :: Int
                                    nextSeq = st.listRequestSeq + 1

                                    pageQuery :: DocumentListQuery
                                    pageQuery = baseQuery { offset = nextOffset }
                                modify $ \ s -> s
                                    { listRequestSeq         = nextSeq
                                    , isLoadingMoreDocuments = True
                                    , lastError              = Nothing
                                    }
                                withAuthedApi env (\ api -> MoreDocumentsLoaded authSeq nextSeq effectiveOffset <$> listDocuments api pageQuery)
        _ -> pure ()

-- | 'MoreDocumentsLoaded' アクションを処理する: 次ページ @GET /api/documents@ の結果受信 (認証セッション世代番号, リクエスト世代番号, 結果)
handleMoreDocumentsLoaded ::
       ClientEnv
    -> Int
    -> Int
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
    -> Int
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
    -> Int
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
    if isNothing (currentUserProfile st) || st.filterState.status == nextStatus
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

        nextDebSeq :: Int
        nextDebSeq = st.listSearchDebounceSeq + 1
    modify $ \ s -> s
        { filterState           = s.filterState { searchInput = txt }
        , listSearchMatches     = Map.empty
        , listSearchDebounceSeq = nextDebSeq
        }
    if wasNonEmpty && isNowEmpty
        then reloadDocumentsForCurrentFilter env
        else when (not isNowEmpty && isJust (currentUserProfile st)) $
            io (env.delayMs listSearchDebounceMs >> pure (ListSearchDebounceFired st.authSessionSeq nextDebSeq))

-- | 'ListSearchDebounceFired' アクションを処理する: サイドバー検索入力のデバウンスタイマ発火
handleListSearchDebounceFired :: ClientEnv -> Int -> Int -> Effect () () ClientState ClientAction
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
        , listSearchMatches = Map.empty
        , lastError         = Nothing
        }
    reloadDocumentsForCurrentFilter env

-- | 'ToggleSavedSearchForm' アクションを処理する: 保存済み検索の作成フォームを開閉する
handleToggleSavedSearchForm :: Effect () () ClientState ClientAction
handleToggleSavedSearchForm =
    modify $ \ st ->
        let nextOpen :: Bool
            nextOpen = not st.savedSearchFormOpen
        in  st
                { savedSearchFormOpen  = nextOpen
                , savedSearchNameInput = if nextOpen then st.savedSearchNameInput else ""
                }

-- | 'UpdateSavedSearchName' アクションを処理する: 保存済み検索の名前入力欄を更新する
handleUpdateSavedSearchName :: Text -> Effect () () ClientState ClientAction
handleUpdateSavedSearchName txt =
    modify (\ st -> st { savedSearchNameInput = txt })

-- | 'SaveCurrentSearch' アクションを処理する: 現在の検索・絞込条件を保存済み検索（スマートビュー）として保存・同期する
handleSaveCurrentSearch :: ClientEnv -> Effect () () ClientState ClientAction
handleSaveCurrentSearch env = do
    st <- get
    let oUi :: OrganizeUiMessages
        oUi = env.messages.organizeUi

        rawName :: Text
        rawName = Txt.strip st.savedSearchNameInput
    if isNothing (currentUserProfile st)
        then pure ()
        else if Txt.null rawName || Txt.any Char.isControl rawName
            then modify (setAutoDismissNotice oUi.noticeSavedSearchNameEmpty)
            else if length st.savedSearches >= maxSavedSearchesCount
                then modify (setAutoDismissNotice oUi.noticeSavedSearchLimitReached)
                else do
                    let clippedName :: Text
                        clippedName = Txt.take maxSavedSearchNameLength rawName

                        existingIds :: Set Text
                        existingIds = Set.fromList (map (.ssId) st.savedSearches)

                        draftEntry :: SavedSearch
                        draftEntry = filterStateToSavedSearch "" clippedName st.filterState

                        newId :: Text
                        newId = generateUniqueSavedSearchId existingIds draftEntry

                        savedEntry :: SavedSearch
                        savedEntry = draftEntry { ssId = newId }
                    modify $ \ s -> setAutoDismissNotice oUi.noticeSavedSearchSaved s
                        { savedSearches        = s.savedSearches <> [savedEntry]
                        , savedSearchFormOpen  = False
                        , savedSearchNameInput = ""
                        , userPrefsMutationSeq = s.userPrefsMutationSeq + 1
                        }
                    persistCurrentUserPrefs env
  where
    generateUniqueSavedSearchId :: Set Text -> SavedSearch -> Text
    generateUniqueSavedSearchId existing ss =
        let seed :: Text
            seed = Txt.intercalate "|"
                [ ss.ssName
                , ss.ssQuery
                , Txt.intercalate "," ss.ssTags
                , toText ss.ssTagMode
                , if ss.ssUntagged then "1" else "0"
                , fromMaybe "" ss.ssFolder
                , if ss.ssUnfoldered then "1" else "0"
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
    case find (\ ss -> ss.ssId == targetId) st.savedSearches of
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
        nextSaved = filter (\ ss -> ss.ssId /= targetId) st.savedSearches
    when (length nextSaved /= length st.savedSearches) $ do
        modify $ \ s -> setAutoDismissNotice env.messages.organizeUi.noticeSavedSearchDeleted s
            { savedSearches        = nextSaved
            , userPrefsMutationSeq = s.userPrefsMutationSeq + 1
            }
        persistCurrentUserPrefs env

-- | 'TogglePinDocument' アクションを処理する: 指定稼働中文書のピン留め状態を切り替える (オンライン軽量 API / オフラインキュー両対応)
handleTogglePinDocument :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleTogglePinDocument env docId = do
    st <- get
    case currentUserId st of
        Nothing -> pure ()
        Just uid
            | Set.member docId st.pinningDocIds
                || fmap fst st.savingDocument == Just docId
                || st.restoringRevisionDoc == Just docId
                || isJust st.mutatingDocumentId
                || st.isBulkTrashMutating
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
                                    withAuthedApi env (\ api -> DocumentPinToggled st.authSessionSeq docId nextPinned <$> setDocumentPinned api session.csrfToken docId nextPinned)
                            _ ->
                                applyOfflinePinToggle env uid docId nextPinned

-- | 'DocumentPinToggled' アクションを処理する: @PUT /api/documents/{id}/pin@ の結果受信 (認証セッション世代番号, 文書 ID, 目標状態, 結果)
handleDocumentPinToggled ::
       ClientEnv
    -> Int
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
    -> Int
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
        || st.isCreatingDocument
        || st.isImportingDocument
        || isJust st.duplicatingDocId
        || isJust st.savingDocument
        || isJust st.restoringRevisionDoc
        || isJust st.mutatingDocumentId
        || st.isBulkTrashMutating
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
    -> Int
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
                        withAuthedApi env (\ api -> DocumentDuplicated seqNo <$> createDocument api session.csrfToken createReq)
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
    -> Int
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
                            , pendingDeepLinkDocId         = Nothing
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
    -> Int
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
    -> Int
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
                        , pendingDeepLinkDocId         = Nothing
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
            pure (OfflineWriteChecked seqNo (Just localDoc.id) combined)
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
                    mHitLine = Map.lookup docId st.listSearchMatches >>= (.firstHitLine)
                in  Just PendingSearchJump
                        { psjDocId      = docId
                        , psjSearchTerm = firstTerm.rawText
                        , psjTargetLine = mHitLine
                        }
    requestOpenDocumentWithJump env mJump docId
    stAfter <- get
    when (fmap (.id) stAfter.selectedDocument == Just docId && isJust stAfter.pendingSearchJump) $
        applyPendingSearchJumpIfMatched env

-- | 'RequestOpenDocument' アクションを処理する: 文書を開く要求 (未保存変更があれば確認ダイアログ)
handleRequestOpenDocument :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleRequestOpenDocument env = requestOpenDocumentWithJump env Nothing

requestOpenDocumentWithJump :: ClientEnv -> Maybe PendingSearchJump -> DocumentId -> Effect () () ClientState ClientAction
requestOpenDocumentWithJump env mJump docId = do
    modify (\ s -> s { pendingSearchJump = mJump })
    st <- get
    if isNothing (currentUserProfile st)
        then pure ()
        else if fmap (.id) st.selectedDocument == Just docId
            then do
                modify $ \ s -> s
                    { openingDocumentId    = Nothing
                    , pendingDeepLinkDocId = Nothing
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
    -> Int
    -> Int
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
                                                                    , splitFallbackSuppressed = restoredDraft.format == FormatMarkdown && s.splitFallbackSuppressed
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
                                                                    , splitFallbackSuppressed = doc.format == FormatMarkdown && s.splitFallbackSuppressed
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
                                                , recentDocIds       = removeMruItem docId s.recentDocIds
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
    -> Int
    -> DocumentId
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleDocumentLoaded env seqNo docId eDoc =
    guardAuthResponse env seqNo eDoc $ do
        stBefore <- get
        let isCurrentOpen :: Bool
            isCurrentOpen = stBefore.openingDocumentId == Just docId

            mHistoryMode :: Maybe HistoryMode
            mHistoryMode = stBefore.openingHistoryMode

            wasDeepLink :: Bool
            wasDeepLink = stBefore.openingFromDeepLink
        case eDoc of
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
                    then syncEditorForOpen env False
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
                | isNetworkError err
                    , isCurrentOpen
                    , Just uid <- currentUserId stBefore
                    , Map.member docId stBefore.cachedDocSummaries || Map.member docId stBefore.pendingSaves ->
                    let wasAutoOpen :: Bool
                        wasAutoOpen = stBefore.autoOpeningDraftId == Just docId
                    in  io (CachedDocumentLoaded seqNo docId wasAutoOpen (Just err) <$> env.offlineStore.getCachedDocument uid docId)
                | otherwise -> do
                    modify (applyDocumentLoaded env.messages docId (Left err))
                    if isCurrentOpen && wasDeepLink
                        then reconcileFailedDeepLinkRoute env
                        else syncEditorFromCurrentState env False

-- | 'RequestCreateDocument' アクションを処理する: 新規文書作成要求 (未保存変更があれば確認ダイアログ)
handleRequestCreateDocument :: ClientEnv -> Effect () () ClientState ClientAction
handleRequestCreateDocument env = do
    st <- get
    if isNothing (currentUserProfile st) || st.isCreatingDocument || st.isImportingDocument || isJust st.duplicatingDocId
        then pure ()
        else if isCurrentDocumentDirty st
            then modify (\ s -> s { pendingNavigation = Just NavCreateDocument })
            else executeNavigation env NavCreateDocument

-- | 'DocumentCreated' アクションを処理する: @POST /api/documents@ の結果受信 (認証セッション世代番号, 結果)
handleDocumentCreated ::
       ClientEnv
    -> Int
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleDocumentCreated env seqNo eDoc =
    guardAuthResponse env seqNo eDoc $ do
        stBefore <- get
        case eDoc of
            Left err | isNetworkError err -> do
                modify $ \ s -> s
                    { isCreatingDocument           = False
                    , pendingListReloadAfterCreate = False
                    , networkStatus                = NetworkOffline
                    }
                createLocalOfflineDocument env
                scheduleReconnectProbeIfOnline env
            _ -> do
                let shouldReloadList :: Bool
                    shouldReloadList = stBefore.pendingListReloadAfterCreate
                modify $ \ s ->
                    let base :: ClientState
                        base = (applyDocumentCreated env.messages eDoc s)
                            { pendingListReloadAfterCreate = False
                            }
                    in  case eDoc of
                            Right _ | shouldReloadList -> base { filterState = defaultFilterState }
                            _                          -> base
                syncEditorFromCurrentState env False
                case eDoc of
                    Right doc -> do
                        modify (\ s -> s { pendingDeepLinkDocId = Nothing })
                        cacheDocumentLocally env doc
                        syncBrowserUrl env HistoryPush (RouteDocument doc.id)
                        when shouldReloadList (reloadDocumentsForCurrentFilter env)
                        reloadTagsAndFolders env
                        io_ (env.sendEditorCmd CmdFocus)
                    Left _ -> pure ()

-- | 'LocalDocumentCreated' アクションを処理する: オフライン新規文書作成の確定結果 (認証セッション世代番号, 仮文書, 未同期作成キュー項目)
handleLocalDocumentCreated ::
       ClientEnv
    -> Int
    -> Document
    -> PendingSyncSave
    -> Effect () () ClientState ClientAction
handleLocalDocumentCreated env seqNo localDoc pendingItem = do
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
                base = setAutoDismissNotice env.messages.noticeCreatedOffline $ insertCachedDocWithLru cachedRec $
                    (applyDocumentCreated env.messages (Right localDoc) s)
                        { pendingListReloadAfterCreate = False
                        , pendingDeepLinkDocId         = Nothing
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
            pure (OfflineWriteChecked seqNo (Just localDoc.id) combined)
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
            modify (\ s -> s { mobilePane = PaneList, exportModalOpen = False, commandPaletteOpen = False, pendingDeepLinkDocId = Nothing })
            syncBrowserUrl env HistoryPush RouteHome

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
                }
            executeNavigation env NavImportDocument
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
                    Just NavLogout                 -> True
                    Just NavPopStateRoute{}        -> True
                    _                              -> False
            modify $ \ s ->
                let base :: ClientState
                    base = s
                        { pendingNavigation         = Nothing
                        , pendingNavAfterSave       = Nothing
                        , pendingImportDiscardDocId = Nothing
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
handleCancelPendingNavigation :: Effect () () ClientState ClientAction
handleCancelPendingNavigation =
    modify (\ s -> s { pendingNavigation = Nothing, pendingNavAfterSave = Nothing, pendingSearchJump = Nothing })

-- | 'ConfirmSaveAndNavigate' アクションを処理する: 未保存変更を保存してから保留中の遷移を実行する
handleConfirmSaveAndNavigate :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmSaveAndNavigate env = do
    st <- get
    case st.pendingNavigation of
        Nothing -> pure ()
        Just NavLogout
            | isOfflineLogoutContext st -> pure ()
        Just nav ->
            case st.selectedDocument of
                Just doc
                    | isCurrentDocumentDirty st || isDraftDirty doc st.draft ->
                        if not (isTrashed doc)
                            && isNothing st.savingDocument
                            && isNothing st.restoringRevisionDoc
                            && isNothing st.conflictMerge
                            && st.syncingDocId /= Just doc.id
                            then do
                                modify (\ s -> s { pendingNavigation = Nothing, pendingNavAfterSave = Just (doc.id, nav), pendingImportDiscardDocId = Nothing })
                                triggerSaveCurrentDocument env
                            else
                                modify (\ s -> s { pendingNavigation = Nothing, pendingNavAfterSave = Nothing, pendingSearchJump = Nothing, pendingImportDiscardDocId = Nothing })
                _ -> do
                    modify (\ s -> s { pendingNavigation = Nothing, pendingNavAfterSave = Nothing, pendingImportDiscardDocId = Nothing })
                    executeNavigation env nav

-- | 'UpdateDraftTitle' アクションを処理する: タイトル入力変更
handleUpdateDraftTitle :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleUpdateDraftTitle env txt = do
    modify $ \ st -> clearAutoDismissNotice $ syncMetaDirtyFlag st
        { draft = setDraftTitle txt st.draft
        }
    syncLocalDraftMetaForCurrentState env

-- | 'UpdateDraftFormat' アクションを処理する: 文書フォーマット切替
-- プレーンテキストへの切替による 'ModeEdit' 正規化では記憶済み 'docViewModes' を上書きせず、
-- Markdown へ戻した際に記憶済みモード (存在する場合) を再適用する。
handleUpdateDraftFormat :: ClientEnv -> DocumentFormat -> Effect () () ClientState ClientAction
handleUpdateDraftFormat env nextFmt = do
    stBefore <- get
    let isNarrow :: Bool
        isNarrow = stBefore.isNarrowViewport || stBefore.isCompactViewport

        (nextMode, nextSplitSuppressed) = case (stBefore.draft.format, nextFmt, stBefore.selectedDocument) of
            (_, FormatPlainText, _) ->
                (ModeEdit, False)
            (FormatPlainText, FormatMarkdown, Just doc) ->
                resolveDocumentViewMode stBefore.displaySettings isNarrow stBefore.docViewModes doc.id FormatMarkdown
            _ ->
                (normalizeViewMode nextFmt stBefore.editorViewMode, stBefore.splitFallbackSuppressed)

        enteredPreviewWithSearch :: Bool
        enteredPreviewWithSearch = nextMode == ModePreview && stBefore.searchPanel.isOpen

        leftPreviewWithSearch :: Bool
        leftPreviewWithSearch =
            stBefore.editorViewMode == ModePreview
                && nextMode /= ModePreview
                && stBefore.searchPanel.isOpen
    modify $ \ st ->
        let updated :: ClientState
            updated = clearAutoDismissNotice $ syncMetaDirtyFlag st
                { draft                   = setDraftFormat nextFmt st.draft
                , editorViewMode          = nextMode
                , splitFallbackSuppressed = nextSplitSuppressed
                , searchPanel             = if enteredPreviewWithSearch then st.searchPanel { showReplace = False } else st.searchPanel
                }
        in  if enteredPreviewWithSearch
                then syncPreviewSearchStatus Nothing updated
                else updated
    when enteredPreviewWithSearch $ do
        io_ (env.sendEditorCmd CmdClearSearch)
        unless (Txt.null stBefore.searchPanel.query) $
            io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)
    syncLocalDraftMetaForCurrentState env
    syncEditorFromCurrentState env False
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

-- | 'ToggleMetadataPanel' アクションを処理する: 整理メタデータパネルの開閉
handleToggleMetadataPanel :: Effect () () ClientState ClientAction
handleToggleMetadataPanel =
    modify (\ st -> st { metadataPanelOpen = not st.metadataPanelOpen, headerMenuOpen = False, toolbarMenuOpen = False, openDocRowMenuId = Nothing })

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
        shouldPersist = stBefore.draft.format == FormatMarkdown && not isSplitBlockedOnNarrow
    modify $ \ st ->
        let updated :: ClientState
            updated = st
                { editorViewMode          = nextMode
                , splitFallbackSuppressed = not shouldPersist && st.splitFallbackSuppressed
                , viewModeTouchedDocIds   = case st.selectedDocument of
                    Just doc | shouldPersist -> Set.insert doc.id st.viewModeTouchedDocIds
                    _                        -> st.viewModeTouchedDocIds
                , searchPanel             = if enteredPreviewWithSearch then st.searchPanel { showReplace = False } else st.searchPanel
                , headerMenuOpen          = False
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
    -> Int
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
                                    , documentSummaries        = nextSummaries
                                    , totalDocuments           = nextTotal
                                    , selectedDocument         = if isSameSelected then Just doc else s.selectedDocument
                                    , openingDocumentId        = if s.openingDocumentId == Just docId then Just doc.id else s.openingDocumentId
                                    , pendingDeepLinkDocId     = if s.pendingDeepLinkDocId == Just docId then Just doc.id else s.pendingDeepLinkDocId
                                    , restoredDraftDocId       = if s.restoredDraftDocId == Just docId then Just doc.id else s.restoredDraftDocId
                                    , confirmSoftDelete        = if s.confirmSoftDelete == Just docId then Nothing else s.confirmSoftDelete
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
                                    , writingGoals             = renameWritingGoalInMap docId doc.id s.writingGoals
                                    , recentDocIds             = renameMruItem docId doc.id s.recentDocIds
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
                            for_ mMigratedDraft env.draftStorage.scheduleSaveDraft
                            when (fmap (.id) stBefore.selectedDocument == Just docId) $
                                env.sendEditorCmd (CmdRenameDocumentId (toText docId) (toText doc.id))
                        when (Map.member docId stBefore.writingGoals && docId /= doc.id) $ do
                            modify (\ s -> s { userPrefsMutationSeq = s.userPrefsMutationSeq + 1 })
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
                                    , writingGoals             =
                                        if idChanged
                                            then renameWritingGoalInMap docId doc.id base.writingGoals
                                            else base.writingGoals
                                    , recentDocIds             =
                                        if idChanged
                                            then renameMruItem docId doc.id base.recentDocIds
                                            else base.recentDocIds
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
                                    , pendingDeepLinkDocId     =
                                        if idChanged && base.pendingDeepLinkDocId == Just docId
                                            then Just doc.id
                                            else base.pendingDeepLinkDocId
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
                            for_ mMigratedDraft env.draftStorage.scheduleSaveDraft
                        when (idChanged && Map.member docId stBefore.writingGoals) $ do
                            modify (\ s -> s { userPrefsMutationSeq = s.userPrefsMutationSeq + 1 })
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
                        reloadTagsAndFolders env
                        flushDirtyCursorsToServer env
                        case (stBefore.savingDocument, stBefore.pendingNavAfterSave) of
                            (Just (inFlightId, _), Just (navDocId, nav))
                                | inFlightId == docId && navDocId == docId -> do
                                    modify (\ s -> s { pendingNavAfterSave = Nothing })
                                    unless (isCurrentDocumentDirty stAfter) $ case nav of
                                        NavImportDocument ->
                                            -- 非同期保存後はブラウザのユーザージェスチャ期限切れで input.click() が
                                            -- ブロックされ得るため、保存完了を通知して再押下を案内する。
                                            modify (setStickyNotice env.messages.noticeSavedRetryImport)
                                        NavDuplicateDocument targetId
                                            | idChanged && targetId == docId ->
                                                executeNavigation env (NavDuplicateDocument doc.id)
                                        _ -> executeNavigation env nav
                            (_, Just (navDocId, _))
                                | navDocId == docId ->
                                    modify (\ s -> s { pendingNavAfterSave = Nothing, pendingSearchJump = Nothing })
                            _ -> pure ()
            Left err
                | isNetworkError err, Just (inFlightId, sentDraft) <- stBefore.savingDocument, inFlightId == docId -> do
                    modify $ \ s -> s
                        { savingDocument     = Nothing
                        , savingBaseDocument = Nothing
                        , networkStatus      = NetworkOffline
                        }
                    queueOfflineDraftSave env docId stBefore.savingBaseDocument sentDraft
                    scheduleReconnectProbeIfOnline env
                | isConflictError err, Just (inFlightId, sentDraft) <- stBefore.savingDocument, inFlightId == docId -> do
                    let (conflictKind, reasonText) =
                            if isDocumentInTrashError err
                                then (ConflictInTrash, env.messages.errSyncInTrashReason)
                                else (ConflictRevisionMismatch, env.messages.errSyncConflictReason)
                    modify (\ s -> s { savingDocument = Nothing, savingBaseDocument = Nothing, pendingNavAfterSave = Nothing, pendingSearchJump = Nothing, lastError = Nothing })
                    stashSaveConflictFromDraft env docId stBefore.savingBaseDocument sentDraft conflictKind reasonText
                | isNotFoundError err, Just (inFlightId, sentDraft) <- stBefore.savingDocument, inFlightId == docId -> do
                    modify (\ s -> s { savingDocument = Nothing, savingBaseDocument = Nothing, pendingNavAfterSave = Nothing, pendingSearchJump = Nothing, lastError = Nothing })
                    stashSaveConflictFromDraft env docId stBefore.savingBaseDocument sentDraft ConflictServerNotFound env.messages.errSyncNotFoundReason
                | otherwise ->
                    modify (\ s -> (applyDocumentSaved env.messages docId (Left err) s) { pendingNavAfterSave = Nothing, pendingSearchJump = Nothing })

-- | 'SoftDeleteDocument' アクションを処理する: 文書をゴミ箱へ移動 (@DELETE /api/documents/{id}@; 未保存ドラフトがある場合は確認モーダル経由)
handleSoftDeleteDocument :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleSoftDeleteDocument env docId = do
    st <- get
    let hasUnsaved :: Bool
        hasUnsaved =
            isLocalDocumentId docId
                || Map.member docId st.storedDrafts
                || Map.member docId st.pendingSaves
                || (fmap (.id) st.selectedDocument == Just docId && isCurrentDocumentDirty st)
    if hasUnsaved
        then modify (\ s -> s { confirmSoftDelete = Just docId })
        else executeSoftDelete env docId

-- | 'ConfirmSoftDeleteDocument' アクションを処理する: 未保存ドラフト破棄を承認して指定文書をゴミ箱へ移動する
handleConfirmSoftDeleteDocument :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleConfirmSoftDeleteDocument env docId = do
    modify (\ s -> s { confirmSoftDelete = Nothing })
    executeSoftDelete env docId

-- | 'CancelSoftDeleteDocument' アクションを処理する: 未保存ドラフト付き文書のゴミ箱移動確認モーダルを閉じる
handleCancelSoftDeleteDocument :: Effect () () ClientState ClientAction
handleCancelSoftDeleteDocument =
    modify (\ s -> s { confirmSoftDelete = Nothing })

-- | 'DocumentSoftDeleted' アクションを処理する: 論理削除の結果受信 (認証セッション世代番号, 文書 ID, 結果)
handleDocumentSoftDeleted ::
       ClientEnv
    -> Int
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
                modify (\ s -> s { pendingSaves = Map.delete docId s.pendingSaves, conflictWriteRollbacks = Map.delete docId s.conflictWriteRollbacks })
                for_ (currentUserId stBefore) $ \ uid -> do
                    io_ (env.offlineStore.deletePendingSave uid docId)
                    io_ (env.draftStorage.deleteStoredDraft uid docId)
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
                && not st.isBulkTrashMutating
                && isNothing st.mutatingDocumentId
                && isNothing st.restoringRevisionDoc -> do
                modify $ \ s -> s
                    { mutatingDocumentId = Just docId
                    , lastError          = Nothing
                    }
                withAuthedApi env (\ api -> DocumentRestored st.authSessionSeq docId <$> restoreDocument api session.csrfToken docId)
        _ -> pure ()

-- | 'DocumentRestored' アクションを処理する: 復元の結果受信 (認証セッション世代番号, 文書 ID, 結果)
handleDocumentRestored ::
       ClientEnv
    -> Int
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
                stAfter <- get
                for_ (currentUserId stAfter) $ \ uid ->
                    io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid Nothing doc.id doc.revision))
                reloadTagsAndFolders env
            Left _ -> pure ()

-- | 'RequestPermanentDelete' アクションを処理する: 完全削除の確認ダイアログを表示する
handleRequestPermanentDelete :: DocumentId -> Effect () () ClientState ClientAction
handleRequestPermanentDelete docId = do
    st <- get
    when ((isLocalDocumentId docId && isJust (currentUserProfile st)) || (isJust (currentAuthSession st) && st.networkStatus == NetworkOnline)) $
        modify (\ s -> s { confirmPermanentDelete = Just docId })

-- | 'CancelPermanentDelete' アクションを処理する: 完全削除の確認ダイアログを閉じる
handleCancelPermanentDelete :: Effect () () ClientState ClientAction
handleCancelPermanentDelete =
    modify (\ st -> st { confirmPermanentDelete = Nothing })

-- | 'ConfirmPermanentDelete' アクションを処理する: 完全削除を確定実行する (@DELETE /api/documents/{id}/permanent@)
handleConfirmPermanentDelete :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
handleConfirmPermanentDelete env docId = do
    st <- get
    if isLocalDocumentId docId && isJust (currentUserProfile st)
        then do
            modify (\ s -> s { confirmPermanentDelete = Nothing })
            when (isNothing st.savingDocument && st.syncingDocId /= Just docId) $
                discardLocalUnsyncedDocument env docId
        else case currentAuthSession st of
            Just session
                | st.networkStatus == NetworkOnline
                    && not st.isBulkTrashMutating
                    && isNothing st.mutatingDocumentId
                    && isNothing st.restoringRevisionDoc -> do
                    modify $ \ s -> s
                        { confirmPermanentDelete = Nothing
                        , mutatingDocumentId     = Just docId
                        , lastError              = Nothing
                        }
                    withAuthedApi env (\ api -> DocumentPermanentlyDeleted st.authSessionSeq docId <$> permanentDeleteDocument api session.csrfToken docId)
            _ ->
                modify (\ s -> s { confirmPermanentDelete = Nothing })

-- | 'DocumentPermanentlyDeleted' アクションを処理する: 完全削除の結果受信 (認証セッション世代番号, 文書 ID, 結果)
handleDocumentPermanentlyDeleted ::
       ClientEnv
    -> Int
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
                modify $ \ s -> s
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
                    , writingGoals             = Map.delete docId s.writingGoals
                    }
                when (Map.member docId stBefore.writingGoals) $ do
                    modify (\ s -> s { userPrefsMutationSeq = s.userPrefsMutationSeq + 1 })
                    persistCurrentUserPrefs env
                for_ (currentUserId stBefore) $ \ uid -> do
                    io_ (env.offlineStore.deleteCachedDocument uid docId)
                    io_ (env.offlineStore.deletePendingSave uid docId)
                    io_ (env.offlineStore.deleteSyncConflict uid docId)
                    io_ (env.draftStorage.deleteStoredDraft uid docId)
                    io_ (env.offlineStore.deleteCursorPosition uid docId)
                    io_ (env.offlineStore.deleteDocViewMode uid docId)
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
    when st.isBulkTrashMutating $ do
        modify $ \ s -> setAutoDismissNotice env.messages.noticeBulkTrashCancelled s
            { isBulkTrashMutating = False
            , bulkTrashSeq        = s.bulkTrashSeq + 1
            , bulkTrashProgress   = Nothing
            }
        reloadDocumentsForCurrentFilter env
        reloadTagsAndFolders env

-- | 'BulkTrashTargetsLoaded' アクションを処理する: ゴミ箱一括操作の対象 ID 一覧取得結果 (認証世代, 操作世代, isEmptyTrash, 結果)
handleBulkTrashTargetsLoaded ::
       ClientEnv
    -> Int
    -> Int
    -> Bool
    -> Either ApiClientError [DocumentId]
    -> Effect () () ClientState ClientAction
handleBulkTrashTargetsLoaded env seqNo trashSeq isEmptyTrash eIds =
    guardAuthResponse env seqNo eIds $ do
        st <- get
        when (st.isBulkTrashMutating && st.bulkTrashSeq == trashSeq) $
            case eIds of
                Left apiErr ->
                    modify $ \ s -> s
                        { isBulkTrashMutating = False
                        , bulkTrashProgress   = Nothing
                        , lastError           = Just (formatApiClientError env.messages apiErr)
                        }
                Right ids ->
                    let totalCnt :: Int
                        totalCnt = length ids
                    in  if totalCnt == 0
                            then do
                                modify (\ s -> s { isBulkTrashMutating = False, bulkTrashProgress = Nothing })
                                if isEmptyTrash
                                    then io (pure (BulkEmptyTrashFinished seqNo (Right ([], 0))))
                                    else io (pure (BulkRestoreAllTrashFinished seqNo (Right ([], 0))))
                            else do
                                modify (\ s -> s { bulkTrashProgress = Just (0, totalCnt) })
                                stepBulkTrashOperation env seqNo trashSeq isEmptyTrash totalCnt ids [] 0

-- | 'BulkTrashStepCompleted' アクションを処理する: ゴミ箱一括操作の 1 件完了応答 (認証世代, 操作世代, isEmptyTrash, 総件数, 残 ID, 成功 ID, 失敗数, 結果)
handleBulkTrashStepCompleted ::
       ClientEnv
    -> Int
    -> Int
    -> Bool
    -> Int
    -> [DocumentId]
    -> [DocumentId]
    -> Int
    -> Either ApiClientError DocumentId
    -> Effect () () ClientState ClientAction
handleBulkTrashStepCompleted env seqNo trashSeq isEmptyTrash totalCnt rest okAcc failCnt eOne =
    guardAuthResponse env seqNo eOne $ do
        st <- get
        when (st.isBulkTrashMutating && st.bulkTrashSeq == trashSeq) $ do
            case eOne of
                Right did -> do
                    let clearSelected :: Bool
                        clearSelected = fmap (.id) st.selectedDocument == Just did
                    if isEmptyTrash
                        then do
                            modify $ \ s ->
                                let base :: ClientState
                                    base = if clearSelected then clearSelectedDocumentState s else s

                                    nextConfirmDel :: Maybe DocumentId
                                    nextConfirmDel =
                                        if base.confirmPermanentDelete == Just did
                                            then Nothing
                                            else base.confirmPermanentDelete

                                    nextConfirmSoft :: Maybe DocumentId
                                    nextConfirmSoft =
                                        if base.confirmSoftDelete == Just did
                                            then Nothing
                                            else base.confirmSoftDelete
                                in  base
                                        { confirmPermanentDelete = nextConfirmDel
                                        , confirmSoftDelete      = nextConfirmSoft
                                        , cachedDocuments        = Map.delete did base.cachedDocuments
                                        , cachedDocSummaries     = Map.delete did base.cachedDocSummaries
                                        , storedDrafts           = Map.delete did base.storedDrafts
                                        , orphanedDrafts         = Map.delete did base.orphanedDrafts
                                        , pendingSaves           = Map.delete did base.pendingSaves
                                        , syncConflicts          = Map.delete did base.syncConflicts
                                        , conflictWriteRollbacks = Map.delete did base.conflictWriteRollbacks
                                        , cursorPositions        = Map.delete did base.cursorPositions
                                        , dirtyCursorDocIds      = Set.delete did base.dirtyCursorDocIds
                                        , cursorTouchedInSession = Set.delete did base.cursorTouchedInSession
                                        , cursorNeedsStamp       = Set.delete did base.cursorNeedsStamp
                                        , docViewModes           = Map.delete did base.docViewModes
                                        , viewModeTouchedDocIds  = Set.delete did base.viewModeTouchedDocIds
                                        , writingGoals           = Map.delete did base.writingGoals
                                        , recentDocIds           = removeMruItem did base.recentDocIds
                                        }
                            when (Map.member did st.writingGoals) $ do
                                modify (\ s -> s { userPrefsMutationSeq = s.userPrefsMutationSeq + 1 })
                                persistCurrentUserPrefs env
                            for_ (currentUserId st) $ \ uid -> do
                                io_ (env.offlineStore.deleteCachedDocument uid did)
                                io_ (env.offlineStore.deletePendingSave uid did)
                                io_ (env.offlineStore.deleteSyncConflict uid did)
                                io_ (env.draftStorage.deleteStoredDraft uid did)
                                io_ (env.offlineStore.deleteCursorPosition uid did)
                                io_ (env.offlineStore.deleteDocViewMode uid did)
                                io_ (env.offlineStore.broadcastTabEvent (TabDocDeleted uid did TabPermanentDelete))
                        else do
                            modify $ \ s ->
                                let base :: ClientState
                                    base = if clearSelected then clearSelectedDocumentState s else s
                                in  base
                                        { cachedDocuments    = Map.delete did base.cachedDocuments
                                        , cachedDocSummaries = Map.delete did base.cachedDocSummaries
                                        }
                            for_ (currentUserId st) $ \ uid ->
                                io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid Nothing did initialRevisionNumber))
                    when clearSelected $ do
                        resetEditorForDocumentLeave env
                        syncBrowserUrl env HistoryReplace RouteHome
                Left _ -> pure ()
            let (nextOkAcc, nextFailCnt) = case eOne of
                    Right did -> (did : okAcc, failCnt)
                    Left _    -> (okAcc, failCnt + 1)
            stepBulkTrashOperation env seqNo trashSeq isEmptyTrash totalCnt rest nextOkAcc nextFailCnt

-- | 'BulkRestoreAllTrashFinished' アクションを処理する: ゴミ箱一括復元の完了結果 (セッション世代番号, 認証エラー / (復元済み ID 一覧, 失敗件数))
handleBulkRestoreAllTrashFinished ::
       ClientEnv
    -> Int
    -> Either ApiClientError ([DocumentId], Int)
    -> Effect () () ClientState ClientAction
handleBulkRestoreAllTrashFinished env seqNo eRes =
    guardAuthResponse env seqNo eRes $ do
        case eRes of
            Left apiErr ->
                modify $ \ s -> s
                    { isBulkTrashMutating = False
                    , bulkTrashProgress   = Nothing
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
                            { isBulkTrashMutating = False
                            , bulkTrashProgress   = Nothing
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
    when (not st.isBulkTrashMutating && isJust (currentAuthSession st) && st.networkStatus == NetworkOnline) $
        modify (\ s -> s { confirmEmptyTrash = True })

-- | 'CancelEmptyTrash' アクションを処理する: 「ゴミ箱を空にする」確認ダイアログを閉じる
handleCancelEmptyTrash :: Effect () () ClientState ClientAction
handleCancelEmptyTrash =
    modify (\ s -> s { confirmEmptyTrash = False })

-- | 'ConfirmEmptyTrash' アクションを処理する: ゴミ箱内のすべての文書を完全削除する
handleConfirmEmptyTrash :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmEmptyTrash env =
    startBulkTrashOperation env True

-- | 'BulkEmptyTrashFinished' アクションを処理する: ゴミ箱一括完全削除の完了結果 (セッション世代番号, 認証エラー / (削除済み ID 一覧, 失敗件数))
handleBulkEmptyTrashFinished ::
       ClientEnv
    -> Int
    -> Either ApiClientError ([DocumentId], Int)
    -> Effect () () ClientState ClientAction
handleBulkEmptyTrashFinished env seqNo eRes =
    guardAuthResponse env seqNo eRes $ do
        case eRes of
            Left apiErr ->
                modify $ \ s -> s
                    { isBulkTrashMutating = False
                    , bulkTrashProgress   = Nothing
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
                            { isBulkTrashMutating = False
                            , bulkTrashProgress   = Nothing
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
            io (OfflinePinSourceLoaded st.authSessionSeq targetId nextPinned <$> env.offlineStore.getCachedDocument uid targetId)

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
        pure (PendingSavePersisted st.authSessionSeq doc.id now eWrite eCache)

executeSoftDelete :: ClientEnv -> DocumentId -> Effect () () ClientState ClientAction
executeSoftDelete env docId = do
    st <- get
    if isLocalDocumentId docId && isJust (currentUserProfile st)
        then when (isNothing st.savingDocument && st.syncingDocId /= Just docId) $
            discardLocalUnsyncedDocument env docId
        else case currentAuthSession st of
            Just session
                | st.networkStatus == NetworkOnline
                    && isNothing st.mutatingDocumentId
                    && isNothing st.savingDocument
                    && isNothing st.restoringRevisionDoc
                    && st.syncingDocId /= Just docId -> do
                    modify $ \ s -> s
                        { mutatingDocumentId = Just docId
                        , lastError          = Nothing
                        }
                    withAuthedApi env (\ api -> DocumentSoftDeleted st.authSessionSeq docId <$> softDeleteDocument api session.csrfToken docId)
            _ -> pure ()

startBulkTrashOperation :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
startBulkTrashOperation env isEmptyTrash = do
    st <- get
    case currentAuthSession st of
        Just _
            | st.networkStatus == NetworkOnline
                && not st.isBulkTrashMutating
                && isNothing st.savingDocument
                && isNothing st.mutatingDocumentId
                && isNothing st.restoringRevisionDoc ->
                case buildListQueryFromFilter (setFilterStatus StatusTrashed st.filterState) of
                    Left vErr ->
                        modify (\ s -> s { confirmEmptyTrash = False, lastError = Just (formatValidationError env.messages vErr) })
                    Right baseQuery -> do
                        let seqNo :: Int
                            seqNo = st.authSessionSeq
                            nextTrashSeq :: Int
                            nextTrashSeq = st.bulkTrashSeq + 1
                        modify $ \ s -> s
                            { isBulkTrashMutating = True
                            , bulkTrashSeq        = nextTrashSeq
                            , bulkTrashProgress   = Just (0, 0)
                            , confirmEmptyTrash   = False
                            , lastError           = Nothing
                            , statusNotice        = Nothing
                            }
                        withAuthedApi env (\ api -> BulkTrashTargetsLoaded seqNo nextTrashSeq isEmptyTrash <$> collectAllFilteredDocumentIds api baseQuery)
        _ -> modify (\ s -> s { confirmEmptyTrash = False })

stepBulkTrashOperation ::
       ClientEnv
    -> Int
    -> Int
    -> Bool
    -> Int
    -> [DocumentId]
    -> [DocumentId]
    -> Int
    -> Effect () () ClientState ClientAction
stepBulkTrashOperation env seqNo trashSeq isEmptyTrash totalCnt remaining okAcc failCnt = do
    st <- get
    when (st.isBulkTrashMutating && st.bulkTrashSeq == trashSeq) $
        case remaining of
            [] -> do
                modify (\ s -> s { bulkTrashProgress = Just (totalCnt, totalCnt) })
                let finalRes = Right (reverse okAcc, failCnt)
                if isEmptyTrash
                    then io (pure (BulkEmptyTrashFinished seqNo finalRes))
                    else io (pure (BulkRestoreAllTrashFinished seqNo finalRes))
            (docId : rest) -> do
                let doneCnt :: Int
                    doneCnt = length okAcc + failCnt
                modify (\ s -> s { bulkTrashProgress = Just (doneCnt, totalCnt) })
                case currentAuthSession st of
                    Nothing ->
                        modify (\ s -> s { isBulkTrashMutating = False, bulkTrashProgress = Nothing })
                    Just session ->
                        if isEmptyTrash
                            then withAuthedApi env $ \ api -> do
                                eRes <- permanentDeleteDocument api session.csrfToken docId
                                pure (BulkTrashStepCompleted seqNo trashSeq isEmptyTrash totalCnt rest okAcc failCnt (docId <$ eRes))
                            else withAuthedApi env $ \ api -> do
                                eRes <- restoreDocument api session.csrfToken docId
                                pure (BulkTrashStepCompleted seqNo trashSeq isEmptyTrash totalCnt rest okAcc failCnt (docId <$ eRes))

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
                        in  if null page.documents || nextOffset >= page.total
                                then pure (Right (reverse nextAcc))
                                else go nextOffset nextSeen nextAcc
