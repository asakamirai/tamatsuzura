{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.DocumentQuery
    ( -- * 文書一覧・検索クエリ
      listDocuments
    , listDocumentsAt
    , listDocumentsInTx
    ) where

import           Data.Map.Strict                        (Map)
import qualified Data.Map.Strict                        as Map
import           Data.Maybe                             (fromMaybe)
import           Data.Text                              (Text)
import qualified Data.Text                              as Txt
import           Data.Time.Clock                        (UTCTime, getCurrentTime)
import           Database.SQLite.Simple                 (FromRow(..), NamedParam(..), Only(..), field)
import qualified Database.SQLite.Simple                 as SQLite
import           TamaTsuzura.Common.Api
    ( DocumentListQuery(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderFilter(..)
    , SearchQuery
    , TagFilter(..)
    , TagFilterMode(..)
    , listLimitValue
    , listOffsetValue
    )
import           TamaTsuzura.Common.Auth                (UserId)
import           TamaTsuzura.Common.Document
    ( DocumentFormat
    , DocumentId
    , DocumentSummary(..)
    , TagSet
    , emptyTagSet
    , mkDocumentId
    , tagSetToList
    )
import           TamaTsuzura.Common.Quantity            (clampNonNegativeInt)
import           TamaTsuzura.Common.Search
    ( ParsedSearchQuery(..)
    , SearchMatchInfo(..)
    , SearchTerm
    , canUseFts5Trigram
    , computeSearchMatchInfo
    , escapeFts5Phrase
    , parseSearchQueryText
    , searchTermNormalized
    )
import           TamaTsuzura.Common.Text                (ToText(..))
import           TamaTsuzura.Server.Storage.Cursor
    ( DocumentCursorKey(..)
    , buildDocumentCursorPredicate
    , decodeDocumentCursor
    , encodeDocumentCursor
    )
import           TamaTsuzura.Server.Storage.DocumentRow
    ( SummaryDbRow(..)
    , decodeSummaryBase
    , fetchTagsByDocumentIdsInTx
    )
import           TamaTsuzura.Server.Storage.Error       (StorageError(..), mapValidationToCorrupted)
import           TamaTsuzura.Server.Storage.Trash       (purgeExpiredTrashForUserAt)
import           TamaTsuzura.Server.Storage.Tx
    ( StorageHandle
    , StorageTx
    , TxMode(..)
    , runReadTx
    , txFold
    , txLiftEither
    , txQueryNamed
    , txThrowError
    )
import           TamaTsuzura.Server.TextUtil            (escapeLikePattern)

data SummaryPageDbRow = SummaryPageDbRow
    { summary    :: !SummaryDbRow
    , titleLower :: !Text
    }

instance FromRow SummaryPageDbRow where
    fromRow = SummaryPageDbRow <$> fromRow <*> field

data SummaryPageWithTotalDbRow = SummaryPageWithTotalDbRow
    { pageRow    :: !SummaryPageDbRow
    , totalCount :: !Int
    }

instance FromRow SummaryPageWithTotalDbRow where
    fromRow = SummaryPageWithTotalDbRow <$> fromRow <*> field

data DocBodyPairRow = DocBodyPairRow
    { docId :: !Text
    , body  :: !Text
    }

instance FromRow DocBodyPairRow where
    fromRow = DocBodyPairRow <$> field <*> field

-- | 指定ユーザーが所有する文書を対象に、フィルタ・検索・ページネーション条件に従って
-- 文書サマリ一覧と総一致件数を取得する。
listDocuments ::
       StorageHandle
    -> UserId
    -> DocumentListQuery
    -> IO (Either StorageError DocumentListResponse)
listDocuments handle ownerId query = case query.status of
    StatusActive -> listDocumentsReadOnly handle ownerId query
    _            -> do
        now <- getCurrentTime
        listDocumentsAt handle ownerId now query

-- | 明示的な現在時刻基準で、ゴミ箱参照時の期限切れゴミ箱遅延パージを含めて文書サマリ一覧を取得する。
listDocumentsAt ::
       StorageHandle
    -> UserId
    -> UTCTime
    -> DocumentListQuery
    -> IO (Either StorageError DocumentListResponse)
listDocumentsAt handle ownerId now query =
    case traverse (decodeDocumentCursor query.sort) query.cursor of
        Left valErr -> pure (Left (StorageValidationError valErr))
        Right _     -> do
            ePre <- case query.status of
                StatusActive -> pure (Right 0)
                _            -> purgeExpiredTrashForUserAt handle ownerId now
            case ePre of
                Left err -> pure (Left err)
                Right _  -> listDocumentsReadOnly handle ownerId query

listDocumentsReadOnly ::
       StorageHandle
    -> UserId
    -> DocumentListQuery
    -> IO (Either StorageError DocumentListResponse)
listDocumentsReadOnly handle ownerId query =
    runReadTx handle (listDocumentsInTx ownerId query)

-- | 既に開かれている読み取り専用トランザクション内で文書サマリ一覧・総一致件数・次ページカーソルを取得する。
listDocumentsInTx ::
       UserId
    -> DocumentListQuery
    -> StorageTx 'ReadOnly DocumentListResponse
listDocumentsInTx ownerId query = do
    let (whereSql, filterParams) = buildListFilter ownerId query

        lim :: Int
        lim = listLimitValue query.limit

        fetchLimit :: Int
        fetchLimit = lim + 1

    (pageRows, totalCount) <- case query.cursor of
        Just rawCur -> do
            cursorKey <- case decodeDocumentCursor query.sort rawCur of
                Left valErr -> txThrowError (StorageValidationError valErr)
                Right key   -> pure key
            let (cursorPredSql, cursorParams) = buildDocumentCursorPredicate query.sort cursorKey

                countSql :: SQLite.Query
                countSql = SQLite.Query ("SELECT COUNT(*) FROM documents d" <> whereSql)

                selectSql :: SQLite.Query
                selectSql = SQLite.Query
                    ( "SELECT d.id, d.title, d.format, d.folder, d.is_pinned, d.revision, d.created_at, d.updated_at, d.deleted_at, d.title_lower\
                      \ FROM documents d"
                        <> whereSql
                        <> " AND "
                        <> cursorPredSql
                        <> orderByClause query.sort
                        <> " LIMIT :limit"
                    )

                selectParams :: [NamedParam]
                selectParams =
                    filterParams
                        <> cursorParams
                        <> [":limit" := fetchLimit]
            countRows <- txQueryNamed countSql filterParams :: StorageTx 'ReadOnly [Only Int]
            tot <- case countRows of
                [Only totalCnt] -> pure totalCnt
                _               -> txThrowError (CorruptedData "Unexpected row count from SELECT COUNT(*)")
            rows <- txQueryNamed selectSql selectParams :: StorageTx 'ReadOnly [SummaryPageDbRow]
            pure (rows, tot)
        Nothing -> do
            let selectSql :: SQLite.Query
                selectSql = SQLite.Query
                    ( "SELECT d.id, d.title, d.format, d.folder, d.is_pinned, d.revision, d.created_at, d.updated_at, d.deleted_at, d.title_lower, COUNT(*) OVER ()\
                      \ FROM documents d"
                        <> whereSql
                        <> orderByClause query.sort
                        <> " LIMIT :limit OFFSET :offset"
                    )

                selectParams :: [NamedParam]
                selectParams =
                    filterParams
                        <> [ ":limit"  := fetchLimit
                           , ":offset" := listOffsetValue query.offset
                           ]
            rowsWithTotal <- txQueryNamed selectSql selectParams :: StorageTx 'ReadOnly [SummaryPageWithTotalDbRow]
            tot <- case rowsWithTotal of
                (firstRow : _) -> pure firstRow.totalCount
                []
                    | listOffsetValue query.offset == 0 -> pure 0
                    | otherwise -> do
                        let countSql :: SQLite.Query
                            countSql = SQLite.Query ("SELECT COUNT(*) FROM documents d" <> whereSql)
                        countRows <- txQueryNamed countSql filterParams :: StorageTx 'ReadOnly [Only Int]
                        case countRows of
                            [Only totalCnt] -> pure totalCnt
                            _               -> txThrowError (CorruptedData "Unexpected row count from SELECT COUNT(*)")
            pure (map (.pageRow) rowsWithTotal, tot)

    let hasMore :: Bool
        hasMore = length pageRows > lim

        takenRows :: [SummaryPageDbRow]
        takenRows = take lim pageRows

    baseSummaries <- txLiftEither (traverse (decodeSummaryBase . (.summary)) takenRows)
    mNextCursor <-
        if hasMore
            then case lastMaybe (zip takenRows baseSummaries) of
                Nothing -> pure Nothing
                Just (lastRow, lastSummary) ->
                    Just <$> txLiftEither
                        ( encodeDocumentCursor query.sort DocumentCursorKey
                            { isPinned   = lastRow.summary.isPinned
                            , updatedAt  = lastRow.summary.updatedAt
                            , createdAt  = lastRow.summary.createdAt
                            , titleLower = lastRow.titleLower
                            , deletedAt  = lastRow.summary.deletedAt
                            , docId      = lastSummary.id
                            }
                        )
            else pure Nothing

    let docIds :: [DocumentId]
        docIds = map (.id) baseSummaries
    tagMap <- fetchTagsByDocumentIdsInTx docIds
    let summaries :: [DocumentSummary]
        summaries = map (attachTags tagMap) baseSummaries

        mParsedSearch :: Maybe ParsedSearchQuery
        mParsedSearch = do
            q <- query.search
            let pq :: ParsedSearchQuery
                pq = parseSearchQueryText (toText q)
            if null pq.includeTerms
                then Nothing
                else Just pq
    matchMap <- case mParsedSearch of
        Nothing -> pure Map.empty
        Just pq -> fetchSearchMatchesBySummariesInTx ownerId pq summaries
    pure DocumentListResponse
        { documents     = summaries
        , total         = clampNonNegativeInt totalCount
        , searchMatches = matchMap
        , nextCursor    = mNextCursor
        }
  where
    orderByClause :: DocumentSortOrder -> Text
    orderByClause SortUpdatedDesc = " ORDER BY d.is_pinned DESC, d.updated_at DESC, d.id ASC"
    orderByClause SortUpdatedAsc  = " ORDER BY d.is_pinned DESC, d.updated_at ASC, d.id ASC"
    orderByClause SortCreatedDesc = " ORDER BY d.is_pinned DESC, d.created_at DESC, d.id ASC"
    orderByClause SortCreatedAsc  = " ORDER BY d.is_pinned DESC, d.created_at ASC, d.id ASC"
    orderByClause SortTitleAsc    = " ORDER BY d.is_pinned DESC, d.title_lower ASC, d.updated_at DESC, d.id ASC"
    orderByClause SortTitleDesc   = " ORDER BY d.is_pinned DESC, d.title_lower DESC, d.updated_at DESC, d.id ASC"
    orderByClause SortDeletedDesc = " ORDER BY d.is_pinned DESC, d.deleted_at IS NULL ASC, d.deleted_at DESC, d.updated_at DESC, d.id ASC"
    orderByClause SortDeletedAsc  = " ORDER BY d.is_pinned DESC, d.deleted_at IS NULL ASC, d.deleted_at ASC, d.updated_at ASC, d.id ASC"

    attachTags :: Map DocumentId TagSet -> DocumentSummary -> DocumentSummary
    attachTags tagMap sm = sm { tags = fromMaybe emptyTagSet (Map.lookup sm.id tagMap) }

    lastMaybe :: [a] -> Maybe a
    lastMaybe []       = Nothing
    lastMaybe [x]      = Just x
    lastMaybe (_ : xs) = lastMaybe xs

-- | ヒットした文書一覧の本文を 'txFold' で 1 件ずつストリーミング読み出しし、
-- スニペット・一致件数・先頭一致行のみを正格抽出して本文を即座に GC 解放する (M77 RF-DB-04)。
-- 最大 200 件の本文同時ヒープ展開 (100 MiB+) を回避し、CGI 1 プロセスのピークメモリを 1 文書分に抑える。
fetchSearchMatchesBySummariesInTx ::
       UserId
    -> ParsedSearchQuery
    -> [DocumentSummary]
    -> StorageTx m (Map DocumentId SearchMatchInfo)
fetchSearchMatchesBySummariesInTx _ _ [] = pure Map.empty
fetchSearchMatchesBySummariesInTx ownerId pq summaries = do
    let summaryById :: Map DocumentId DocumentSummary
        summaryById = Map.fromList (map (\ sm -> (sm.id, sm)) summaries)

        placeholders :: Text
        placeholders = Txt.intercalate ", " (replicate (length summaries) "?")

        sql :: SQLite.Query
        sql = SQLite.Query
            ( "SELECT id, body FROM documents WHERE owner_id = ? AND id IN ("
                <> placeholders
                <> ")"
            )

        params :: [Text]
        params = toText ownerId : map (\ sm -> toText sm.id) summaries

        stepRow ::
               Either StorageError (Map DocumentId SearchMatchInfo)
            -> DocBodyPairRow
            -> IO (Either StorageError (Map DocumentId SearchMatchInfo))
        stepRow (Left err) _ = pure (Left err)
        stepRow (Right !acc) row =
            let !nextState = case mapValidationToCorrupted "id" (mkDocumentId row.docId) of
                    Left err -> Left err
                    Right docId -> case Map.lookup docId summaryById of
                        Nothing -> Right acc
                        Just sm ->
                            case computeSearchMatchInfo pq (toText sm.title) row.body sm.folder sm.tags of
                                Nothing -> Right acc
                                Just !info ->
                                    let !nextAcc = case info.firstHitLine of
                                            Nothing  -> Map.insert docId info acc
                                            Just !ln -> ln `seq` Map.insert docId info acc
                                    in  Right nextAcc
            in  pure nextState
    eMatchMap <- txFold sql params (Right Map.empty) stepRow
    txLiftEither eMatchMap

buildListFilter :: UserId -> DocumentListQuery -> (Text, [NamedParam])
buildListFilter ownerId query =
    let (clauses, params) =
            mconcat
                [ ownerClause ownerId
                , statusClause query.status
                , tagFilterClause query.tagFilter
                , folderClause query.folderFilter
                , formatClause query.formatFilter
                , pinnedClause query.pinnedOnly
                , searchClause query.search
                ]
        whereSql :: Text
        whereSql = " WHERE " <> Txt.intercalate " AND " clauses
    in  (whereSql, params)
  where
    ownerClause :: UserId -> ([Text], [NamedParam])
    ownerClause uid = (["d.owner_id = :ownerId"], [":ownerId" := toText uid])

    statusClause :: DocumentStatusFilter -> ([Text], [NamedParam])
    statusClause StatusActive  = (["d.deleted_at IS NULL"], [])
    statusClause StatusTrashed = (["d.deleted_at IS NOT NULL"], [])
    statusClause StatusAll     = ([], [])

    tagFilterClause :: TagFilter -> ([Text], [NamedParam])
    tagFilterClause TagFilterAll      = ([], [])
    tagFilterClause TagFilterUntagged =
        (["NOT EXISTS (SELECT 1 FROM document_tags dt WHERE dt.owner_id = :ownerId AND dt.document_id = d.id)"], [])
    tagFilterClause (TagFilterTags tagSet mode) =
        case tagSetToList tagSet of
            [] -> ([], [])
            [singleTag] ->
                ( ["EXISTS (SELECT 1 FROM document_tags dt WHERE dt.owner_id = :ownerId AND dt.document_id = d.id AND dt.tag = :tag0)"]
                , [":tag0" := toText singleTag]
                )
            tags ->
                let indexedParams :: [(Text, Text)]
                    indexedParams =
                        zipWith
                            (\ idx tg -> (":tag" <> Txt.pack (show (idx :: Int)), toText tg))
                            [0 ..]
                            tags

                    placeholders :: Text
                    placeholders = Txt.intercalate ", " (map fst indexedParams)

                    namedTagParams :: [NamedParam]
                    namedTagParams = map (uncurry (:=)) indexedParams
                in  case mode of
                        TagModeOr ->
                            ( ["EXISTS (SELECT 1 FROM document_tags dt WHERE dt.owner_id = :ownerId AND dt.document_id = d.id AND dt.tag IN (" <> placeholders <> "))"]
                            , namedTagParams
                            )
                        TagModeAnd ->
                            ( ["(SELECT COUNT(*) FROM document_tags dt WHERE dt.owner_id = :ownerId AND dt.document_id = d.id AND dt.tag IN (" <> placeholders <> ")) = :tagCount"]
                            , (":tagCount" := length tags) : namedTagParams
                            )

    folderClause :: FolderFilter -> ([Text], [NamedParam])
    folderClause FolderFilterAll  = ([], [])
    folderClause FolderFilterRoot = (["d.folder IS NULL"], [])
    folderClause (FolderFilterPath fp False) =
        ( ["d.folder = :folder"]
        , [":folder" := toText fp]
        )
    folderClause (FolderFilterPath fp True) =
        let prefix :: Text
            prefix = toText fp
        in  ( ["(d.folder = :folder OR (d.folder >= :folderLower AND d.folder < :folderUpper))"]
            , [ ":folder"      := prefix
              , ":folderLower" := (prefix <> "/")
              , ":folderUpper" := (prefix <> "0")
              ]
            )

    formatClause :: Maybe DocumentFormat -> ([Text], [NamedParam])
    formatClause Nothing    = ([], [])
    formatClause (Just fmt) = (["d.format = :format"], [":format" := toText fmt])

    pinnedClause :: Bool -> ([Text], [NamedParam])
    pinnedClause False = ([], [])
    pinnedClause True  = (["d.is_pinned = 1"], [])

    searchClause :: Maybe SearchQuery -> ([Text], [NamedParam])
    searchClause Nothing            = ([], [])
    searchClause (Just searchQuery) =
        let parsed :: ParsedSearchQuery
            parsed = parseSearchQueryText (toText searchQuery)

            incParts :: [([Text], [NamedParam])]
            incParts = zipWith (buildSearchTermClause False) [0 ..] parsed.includeTerms

            excParts :: [([Text], [NamedParam])]
            excParts = zipWith (buildSearchTermClause True) [0 ..] parsed.excludeTerms
        in  mconcat (incParts <> excParts)

    -- 案 B 外部コンテンツ FTS5 (title_lower / body_lower、seq_id 直接結合) +
    -- フォルダカバリング索引スキャン + 所有者スコープ document_tags.tag_lower 索引結合 (M77 RF-DB-04)
    buildSearchTermClause :: Bool -> Int -> SearchTerm -> ([Text], [NamedParam])
    buildSearchTermClause isNeg idx term =
        let prefix :: Text
            prefix = if isNeg then "exc" else "inc"

            likeParam :: Text
            likeParam = ":" <> prefix <> "Like" <> Txt.pack (show idx)

            likeVal :: Text
            likeVal = escapeLikePattern (searchTermNormalized term)
        in  if canUseFts5Trigram term
                then
                    let ftsParam :: Text
                        ftsParam = ":" <> prefix <> "Fts" <> Txt.pack (show idx)

                        ftsVal :: Text
                        ftsVal = escapeFts5Phrase (searchTermNormalized term)

                        matchExpr :: Text
                        matchExpr =
                            "d.seq_id IN ("
                                <> "SELECT f.rowid FROM documents_fts f"
                                <> " INNER JOIN documents df ON df.seq_id = f.rowid"
                                <> " WHERE df.owner_id = :ownerId AND documents_fts MATCH " <> ftsParam
                                <> " UNION "
                                <> "SELECT df.seq_id FROM documents df"
                                <> " WHERE df.owner_id = :ownerId AND df.folder IS NOT NULL"
                                <> "   AND lower(df.folder) LIKE " <> likeParam <> " ESCAPE '\\'"
                                <> " UNION "
                                <> "SELECT df.seq_id FROM document_tags dt"
                                <> " INNER JOIN documents df ON df.id = dt.document_id AND df.owner_id = dt.owner_id"
                                <> " WHERE dt.owner_id = :ownerId AND dt.tag_lower LIKE " <> likeParam <> " ESCAPE '\\'"
                                <> ")"

                        sqlClause :: Text
                        sqlClause = if isNeg then "NOT (" <> matchExpr <> ")" else matchExpr
                    in  ([sqlClause], [ftsParam := ftsVal, likeParam := likeVal])
                else
                    let likeExpr :: Text
                        likeExpr =
                            "(d.title_lower LIKE " <> likeParam <> " ESCAPE '\\'"
                                <> " OR d.body_lower LIKE " <> likeParam <> " ESCAPE '\\'"
                                <> " OR (d.folder IS NOT NULL AND lower(d.folder) LIKE " <> likeParam <> " ESCAPE '\\')"
                                <> " OR EXISTS (SELECT 1 FROM document_tags dt WHERE dt.owner_id = :ownerId AND dt.document_id = d.id AND dt.tag_lower LIKE " <> likeParam <> " ESCAPE '\\'))"

                        sqlClause :: Text
                        sqlClause = if isNeg then "NOT " <> likeExpr else likeExpr
                    in  ([sqlClause], [likeParam := likeVal])
