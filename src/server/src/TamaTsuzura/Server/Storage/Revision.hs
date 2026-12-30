{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Revision
    ( -- * コンテンツハッシュ・チェックポイント定数
      computeRevisionContentHash
      -- * トランザクション外事前計算とトランザクション内リビジョン操作 (内部共有)
    , PreparedRevision(..)
    , preparedRevisionAddedBytes
    , prepareNextRevision
    , insertInitialRevisionInTx
    , insertPreparedRevisionInTx
    , reconstructRevisionBodyInTx
      -- * リビジョン履歴取得・メタデータ更新・復元 (所有者分離)
    , RevisionListFilter(..)
    , defaultRevisionListFilter
    , listDocumentRevisions
    , listDocumentRevisionsFiltered
    , listDocumentRevisionsFilteredWithCursor
    , getDocumentRevision
    , getDocumentRevisionWithContext
    , compareDocumentRevisions
    , compareDocumentRevisionsWithContext
    , updateRevisionMetadata
    , restoreDocumentRevision
    , restoreDocumentRevisionAt
    , pruneDocumentRevisions
    , pruneAdminDocumentRevisions
    , pruneAdminDocumentRevisionsAt
    ) where

import           Control.Exception                      (Exception, catch, evaluate, throwIO)
import           Control.Monad                          (foldM, unless)
import           Control.Monad.Error.Class              (catchError)
import           Control.Monad.IO.Class                 (liftIO)
import           Crypto.Hash                            (Digest, SHA256(..))
import qualified Crypto.Hash                            as Hash
import           Data.Bifunctor                         (first)
import           Data.ByteArray.Encoding                (Base(..))
import qualified Data.ByteArray.Encoding                as BAEnc
import           Data.ByteString                        (ByteString)
import           Data.Int                               (Int64)
import           Data.Maybe                             (isJust, isNothing)
import           Data.Text                              (Text)
import qualified Data.Text                              as Txt
import qualified Data.Text.Encoding                     as TxtEnc
import qualified Data.Text.Foreign                      as TxtForeign
import           Data.Time.Clock                        (UTCTime, addUTCTime, getCurrentTime)
import qualified Data.UUID                              as UUID
import qualified Data.UUID.V4                           as UUID4
import           Database.SQLite.Simple                 (FromRow(..), NamedParam(..), Only(..), field)
import qualified Database.SQLite.Simple                 as SQLite
import           TamaTsuzura.Common.Api
    ( DocumentStatusFilter(..)
    , ListCursor
    , ListLimit
    , ListOffset
    , SearchQuery
    , listLimitValue
    , listOffsetValue
    )
import           TamaTsuzura.Common.Auth                (UserId, mkUserId)
import           TamaTsuzura.Common.Diff
    ( UnifiedDiff(..)
    , applyUnifiedDiffReverse
    , countParsedDiffLines
    , defaultContextLines
    , emptyUnifiedDiff
    , generateDiff
    , generateUnifiedDiff
    , generateUnifiedDiffWithContext
    , renderUnifiedDiff
    , splitTextLines
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat
    , DocumentId
    , DocumentTitle
    , RevisionNumber
    , initialRevisionNumber
    , mkDocumentId
    , mkDocumentTitle
    , mkRevisionNumber
    , nextRevisionNumber
    , parseDocumentFormat
    , revisionNumberValue
    )
import           TamaTsuzura.Common.Quantity
    ( clampNonNegativeInt
    , clampNonNegativeInt64
    , mkNonNegativeInt
    , mkPositiveInt
    , positiveIntValue
    )
import           TamaTsuzura.Common.Revision
    ( ContentHash
    , PruneRevisionsRequest(..)
    , PruneRevisionsResponse(..)
    , PruneRevisionsTarget(..)
    , RestoreRevisionRequest(..)
    , RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionId
    , RevisionListResponse(..)
    , RevisionNote
    , RevisionSummary(..)
    , SnapshotLabel
    , UpdateRevisionMetadataRequest(..)
    , mkContentHash
    , mkRevisionId
    , mkRevisionNote
    , mkSnapshotLabel
    , revisionContentCanonicalText
    )
import           TamaTsuzura.Common.Search              (ParsedSearchQuery(..), SearchTerm, parseSearchQueryText, searchTermNormalized)
import           TamaTsuzura.Common.Text                (ToText(..))
import           TamaTsuzura.Common.Validation          (maxDiffContextLines, minDiffContextLines)
import           TamaTsuzura.Server.Storage.Cursor      (decodeRevisionCursor, encodeRevisionCursor)
import           TamaTsuzura.Server.Storage.DocumentRow (fetchDocumentInTx)
import           TamaTsuzura.Server.Storage.Error       (QuotaKind(..), StorageError(..), mapValidationToCorrupted)
import           TamaTsuzura.Server.Storage.IndexSync
    ( PreparedDocumentLinks
    , prepareDocumentLinks
    , preparedDocumentLinksBytes
    , readDocumentLinksBytesInTx
    , replaceDocumentLinksInTx
    )
import           TamaTsuzura.Server.Storage.Time
    ( truncateToMicros
    , unixMicrosToUtcTime
    , utcTimeToUnixMicros
    )
import           TamaTsuzura.Server.Storage.Trash       (purgeExpiredTrashIfConfiguredInTx)
import           TamaTsuzura.Server.Storage.Tx
    ( StorageHandle(..)
    , StorageTx
    , TxMode(..)
    , catchSqliteErrors
    , runImmediateTx
    , runReadTx
    , txExecute
    , txLiftEither
    , txQuery
    , txQueryNamed
    , txQueryOptional
    , txThrowError
    , txWithReadConn
    , withOptimisticRetry
    )
import           TamaTsuzura.Server.Storage.Types
    ( AdminPruneRevisionsPolicy(..)
    , AdminPruneRevisionsReport(..)
    )
import           TamaTsuzura.Server.Storage.Usage
    ( adjustUserStorageUsageInTx
    , applyDocumentBytesDeltaInTx
    , checkRevisionAndStorageQuotaInTx
    , checkStorageDeltaQuotaInTx
    , documentContentDeltaBytes
    , revisionMetadataBytes
    , utf8ByteLen
    )
import           TamaTsuzura.Server.TextUtil            (escapeLikePattern)

data RevisionSummaryDbRow = RevisionSummaryDbRow
    { revId         :: !Text
    , docId         :: !Text
    , revision      :: !Int
    , parentRevId   :: !(Maybe Text)
    , title         :: !Text
    , format        :: !Text
    , contentHash   :: !Text
    , createdAt     :: !Int64
    , note          :: !(Maybe Text)
    , snapshotLabel :: !(Maybe Text)
    , addedLines    :: !Int
    , removedLines  :: !Int
    }

instance FromRow RevisionSummaryDbRow where
    fromRow =
        RevisionSummaryDbRow
            <$> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field

data RevisionDetailDbRow = RevisionDetailDbRow
    { revId         :: !Text
    , docId         :: !Text
    , revision      :: !Int
    , parentRevId   :: !(Maybe Text)
    , title         :: !Text
    , format        :: !Text
    , contentHash   :: !Text
    , createdAt     :: !Int64
    , diffText      :: !Text
    , snapshotBody  :: !(Maybe Text)
    , note          :: !(Maybe Text)
    , snapshotLabel :: !(Maybe Text)
    , addedLines    :: !Int
    , removedLines  :: !Int
    }

instance FromRow RevisionDetailDbRow where
    fromRow =
        RevisionDetailDbRow
            <$> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field

data CurrentDocMetaDbRow = CurrentDocMetaDbRow
    { body     :: !Text
    , revision :: !Int
    }

instance FromRow CurrentDocMetaDbRow where
    fromRow = CurrentDocMetaDbRow <$> field <*> field

data CheckpointDbRow = CheckpointDbRow
    { revision     :: !Int
    , snapshotBody :: !Text
    }

instance FromRow CheckpointDbRow where
    fromRow = CheckpointDbRow <$> field <*> field

data RewindDiffDbRow = RewindDiffDbRow
    { revision  :: !Int
    , diffBytes :: !Int64
    , mRawDiff  :: !(Maybe Text)
    }

instance FromRow RewindDiffDbRow where
    fromRow = RewindDiffDbRow <$> field <*> field <*> field

data RestoreRecheckDbRow = RestoreRecheckDbRow
    { revision  :: !Int
    , deletedAt :: !(Maybe Int64)
    }

instance FromRow RestoreRecheckDbRow where
    fromRow = RestoreRecheckDbRow <$> field <*> field

data PruneDocMetaDbRow = PruneDocMetaDbRow
    { docId        :: !Text
    , ownerId      :: !Text
    , revision     :: !Int
    , deletedAt    :: !(Maybe Int64)
    , storageBytes :: !Int64
    }

instance FromRow PruneDocMetaDbRow where
    fromRow = PruneDocMetaDbRow <$> field <*> field <*> field <*> field <*> field

data PruneRevRangeDbRow = PruneRevRangeDbRow
    { revCount  :: !Int
    , oldestRev :: !(Maybe Int)
    }

instance FromRow PruneRevRangeDbRow where
    fromRow = PruneRevRangeDbRow <$> field <*> field

data PruneDeleteStatsDbRow = PruneDeleteStatsDbRow
    { deletedCount      :: !Int
    , deletedNamedCount :: !Int
    , deletedBytes      :: !Int64
    }

instance FromRow PruneDeleteStatsDbRow where
    fromRow = PruneDeleteStatsDbRow <$> field <*> field <*> field

data PruneBaseBytesDbRow = PruneBaseBytesDbRow
    { diffBytes :: !Int64
    , snapBytes :: !Int64
    }

instance FromRow PruneBaseBytesDbRow where
    fromRow = PruneBaseBytesDbRow <$> field <*> field

data PrunePlan = PrunePlan
    { docId                :: !DocumentId
    , ownerId              :: !UserId
    , isTrashed            :: !Bool
    , currentRev           :: !RevisionNumber
    , keepFromRev          :: !RevisionNumber
    , clearBaseSnapshot    :: !Bool
    , deletedCount         :: !Int
    , remainingCount       :: !Int
    , deletedNamedCount    :: !Int
    , freedBytes           :: !Int64
    , storageBytesAfter    :: !Int64
    }

data AdminPruneAcc = AdminPruneAcc
    { affectedDocuments     :: !Int
    , deletedRevisions      :: !Int
    , deletedNamedSnapshots :: !Int
    , freedBytes            :: !Int64
    }

-- | リビジョン一覧取得 API (@GET /api/documents/{id}/revisions@) の絞り込み・検索条件。
data RevisionListFilter = RevisionListFilter
    { namedOnly :: !Bool
      -- ^ 名前付きスナップショット (@snapshot_label IS NOT NULL@) のみへ絞り込むか
    , search    :: !(Maybe SearchQuery)
      -- ^ タイトル・メモ・スナップショットラベル・リビジョン番号横断の検索クエリ
    } deriving (Eq, Show)

-- | 絞り込みなしの既定リビジョン一覧フィルタ。
defaultRevisionListFilter :: RevisionListFilter
defaultRevisionListFilter = RevisionListFilter
    { namedOnly = False
    , search    = Nothing
    }

revisionCheckpointInterval :: Int
revisionCheckpointInterval = 20

maxDiffBytesWithoutCheckpoint :: Int
maxDiffBytesWithoutCheckpoint = 64 * 1024

maxRewindTotalDiffBytes :: Int64
maxRewindTotalDiffBytes = 32 * 1024 * 1024

-- | SQLite 書き込みロック外で事前計算した次リビジョン挿入用データ。
data PreparedRevision = PreparedRevision
    { revId         :: !RevisionId
      -- ^ 新規採番されたリビジョン ID
    , nextRev       :: !RevisionNumber
      -- ^ 次リビジョン番号
    , bodyDiff      :: !UnifiedDiff
      -- ^ 事前計算済み unified diff
    , contentHash   :: !ContentHash
      -- ^ 事前計算済み SHA-256 コンテンツハッシュ
    , snapshotBody  :: !(Maybe Text)
      -- ^ チェックポイント対象リビジョンの場合は全文スナップショット
    , note          :: !(Maybe RevisionNote)
      -- ^ リビジョンへ付与する任意メモ
    , snapshotLabel :: !(Maybe SnapshotLabel)
      -- ^ 名前付きスナップショットラベル
    , addedLines    :: !Int
      -- ^ 親リビジョンからの追加行数
    , removedLines  :: !Int
      -- ^ 親リビジョンからの削除行数
    } deriving (Eq, Show)

-- | 事前計算済み 'PreparedRevision' が消費するストレージ増分バイト数を算出する。
preparedRevisionAddedBytes :: DocumentTitle -> PreparedRevision -> Int64
preparedRevisionAddedBytes newTitle prep =
    utf8ByteLen (toText newTitle)
        + utf8ByteLen (toText prep.bodyDiff)
        + maybe 0 utf8ByteLen prep.snapshotBody
        + revisionMetadataBytes (fmap toText prep.note) (fmap toText prep.snapshotLabel)

-- | タイトル・フォーマット・本文の正規化表現から SHA-256 の 'ContentHash' を算出する。
computeRevisionContentHash ::
       DocumentTitle
    -> DocumentFormat
    -> DocumentBody
    -> Either StorageError ContentHash
computeRevisionContentHash title format body =
    let canonical :: Text
        canonical = revisionContentCanonicalText title format body

        digest :: Digest SHA256
        digest = Hash.hashWith SHA256 (TxtEnc.encodeUtf8 canonical)

        hexBytes :: ByteString
        hexBytes = BAEnc.convertToBase Base16 digest

        hexText :: Text
        hexText = TxtEnc.decodeLatin1 hexBytes
    in  first
            (\ err -> CorruptedData ("Generated invalid SHA-256 content hash: " <> toText err))
            (mkContentHash hexText)

-- | 文書新規作成トランザクション内で初期リビジョン (revision = 1) を @document_revisions@ へ挿入する。
insertInitialRevisionInTx ::
       DocumentId
    -> DocumentTitle
    -> DocumentFormat
    -> DocumentBody
    -> Maybe RevisionNote
    -> Maybe SnapshotLabel
    -> UTCTime
    -> StorageTx 'ReadWrite RevisionId
insertInitialRevisionInTx docId title format body mNote mLabel createdAt = do
    contentHash <- txLiftEither (computeRevisionContentHash title format body)
    revId <- liftIO generateRevisionId >>= txLiftEither
    let addedCnt :: Int
        addedCnt = length (splitTextLines (toText body))
    txExecute
        "INSERT INTO document_revisions\
        \ (id, document_id, revision, parent_revision_id, title, format, diff, content_hash, created_at, snapshot_body, note, snapshot_label, added_lines, removed_lines)\
        \ VALUES (?, ?, ?, NULL, ?, ?, '', ?, ?, NULL, ?, ?, ?, 0)"
        ( ( toText revId
          , toText docId
          , revisionNumberValue initialRevisionNumber
          , toText title
          , toText format
          , toText contentHash
          , utcTimeToUnixMicros createdAt
          )
        SQLite.:.
          ( fmap toText mNote
          , fmap toText mLabel
          , addedCnt
          )
        )
    pure revId

-- | 書き込みトランザクション外で次リビジョンの unified diff・SHA-256 ハッシュ・変更行数・チェックポイント有無を
-- 正格評価して事前計算する。
prepareNextRevision ::
       RevisionNumber
    -> DocumentBody
    -> DocumentTitle
    -> DocumentFormat
    -> DocumentBody
    -> Maybe RevisionNote
    -> Maybe SnapshotLabel
    -> IO (Either StorageError PreparedRevision)
prepareNextRevision currentRev oldBody newTitle newFormat newBody mNote mLabel =
    case computeRevisionContentHash newTitle newFormat newBody of
        Left err -> pure (Left err)
        Right contentHash -> do
            eRevId <- generateRevisionId
            case eRevId of
                Left err -> pure (Left err)
                Right revId -> do
                    let nextRev :: RevisionNumber
                        nextRev = nextRevisionNumber currentRev

                        rawNewBody :: Text
                        rawNewBody = toText newBody
                    parsedDiff <- evaluate (generateDiff (toText oldBody) rawNewBody)
                    let (addedCnt, removedCnt) = countParsedDiffLines parsedDiff
                    bodyDiff <- evaluate (renderUnifiedDiff parsedDiff)
                    let diffBytes :: Int
                        diffBytes = TxtForeign.lengthWord8 (toText bodyDiff)

                        bodyBytes :: Int
                        bodyBytes = TxtForeign.lengthWord8 rawNewBody

                        needsCheckpoint :: Bool
                        needsCheckpoint =
                            revisionNumberValue nextRev `mod` revisionCheckpointInterval == 0
                                || (diffBytes > bodyBytes && diffBytes > maxDiffBytesWithoutCheckpoint)

                        snapBody :: Maybe Text
                        snapBody
                            | needsCheckpoint = Just rawNewBody
                            | otherwise       = Nothing
                    _ <- evaluate diffBytes
                    _ <- evaluate addedCnt
                    _ <- evaluate removedCnt
                    pure $ Right PreparedRevision
                        { revId         = revId
                        , nextRev       = nextRev
                        , bodyDiff      = bodyDiff
                        , contentHash   = contentHash
                        , snapshotBody  = snapBody
                        , note          = mNote
                        , snapshotLabel = mLabel
                        , addedLines    = addedCnt
                        , removedLines  = removedCnt
                        }

-- | 事前計算済み 'PreparedRevision' を書き込みトランザクション内で @document_revisions@ へ挿入する。
insertPreparedRevisionInTx ::
       DocumentId
    -> RevisionNumber
    -> DocumentTitle
    -> DocumentFormat
    -> UTCTime
    -> PreparedRevision
    -> StorageTx 'ReadWrite (RevisionId, RevisionNumber)
insertPreparedRevisionInTx docId parentRev newTitle newFormat createdAt prep = do
    parentRevId <- fetchRevisionIdInTx docId parentRev
    txExecute
        "INSERT INTO document_revisions\
        \ (id, document_id, revision, parent_revision_id, title, format, diff, content_hash, created_at, snapshot_body, note, snapshot_label, added_lines, removed_lines)\
        \ VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"
        ( ( toText prep.revId
          , toText docId
          , revisionNumberValue prep.nextRev
          , toText parentRevId
          , toText newTitle
          , toText newFormat
          , toText prep.bodyDiff
          , toText prep.contentHash
          )
        SQLite.:.
          ( utcTimeToUnixMicros createdAt
          , prep.snapshotBody
          , fmap toText prep.note
          , fmap toText prep.snapshotLabel
          , prep.addedLines
          , prep.removedLines
          )
        )
    pure (prep.revId, prep.nextRev)

-- | 指定ユーザーが所有する文書のリビジョン履歴サマリ一覧を降順で取得する。
listDocumentRevisions ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> ListLimit
    -> ListOffset
    -> IO (Either StorageError RevisionListResponse)
listDocumentRevisions handle ownerId docId =
    listDocumentRevisionsFiltered handle ownerId docId defaultRevisionListFilter

-- | 名前付きスナップショット絞り込みおよびキーワード検索付きでリビジョン履歴サマリ一覧を降順取得する。
listDocumentRevisionsFiltered ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> RevisionListFilter
    -> ListLimit
    -> ListOffset
    -> IO (Either StorageError RevisionListResponse)
listDocumentRevisionsFiltered handle ownerId docId flt limit offset =
    listDocumentRevisionsFilteredWithCursor handle ownerId docId flt limit offset Nothing

-- | 名前付きスナップショット絞り込み・キーワード検索・キーセットカーソル付きで
-- リビジョン履歴サマリ一覧を降順取得する (M80 RF-API-06)。
-- @mCursor@ 指定時は @revision < curRev@ によるキーセット走査を行い @offset@ を無視する。
-- 常に @limit + 1@ 件を先読みし、次ページが存在する場合のみ不透明な @next_cursor@ を返す。
listDocumentRevisionsFilteredWithCursor ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> RevisionListFilter
    -> ListLimit
    -> ListOffset
    -> Maybe ListCursor
    -> IO (Either StorageError RevisionListResponse)
listDocumentRevisionsFilteredWithCursor handle ownerId docId flt limit offset mCursor =
    runReadTx handle $ do
        owned <- documentOwnedByInTx ownerId docId
        unless owned $
            txThrowError (DocumentNotFound docId)
        mCursorRev <- case mCursor of
            Nothing -> pure Nothing
            Just rawCur -> case decodeRevisionCursor docId rawCur of
                Left valErr -> txThrowError (StorageValidationError valErr)
                Right rev   -> pure (Just rev)
        let (whereSql, filterParams) = buildRevisionListWhere docId flt

            lim :: Int
            lim = listLimitValue limit

            fetchLimit :: Int
            fetchLimit = lim + 1

            countSql :: SQLite.Query
            countSql = SQLite.Query ("SELECT COUNT(*) FROM document_revisions" <> whereSql)

            (selectSql, selectParams) = case mCursorRev of
                Just curRev ->
                    ( SQLite.Query
                        ( "SELECT id, document_id, revision, parent_revision_id, title, format, content_hash, created_at,\
                          \ note, snapshot_label, added_lines, removed_lines\
                          \ FROM document_revisions"
                            <> whereSql
                            <> " AND revision < :cur_revision\
                               \ ORDER BY revision DESC\
                               \ LIMIT :limit"
                        )
                    , filterParams
                        <> [ ":cur_revision" := revisionNumberValue curRev
                           , ":limit"        := fetchLimit
                           ]
                    )
                Nothing ->
                    ( SQLite.Query
                        ( "SELECT id, document_id, revision, parent_revision_id, title, format, content_hash, created_at,\
                          \ note, snapshot_label, added_lines, removed_lines\
                          \ FROM document_revisions"
                            <> whereSql
                            <> " ORDER BY revision DESC\
                               \ LIMIT :limit OFFSET :offset"
                        )
                    , filterParams
                        <> [ ":limit"  := fetchLimit
                           , ":offset" := listOffsetValue offset
                           ]
                    )
        countRows <- txQueryNamed countSql filterParams :: StorageTx 'ReadOnly [Only Int]
        totalCount <- case countRows of
            [Only n] -> pure n
            _        -> txThrowError (CorruptedData "Unexpected row count from SELECT COUNT(*) on document_revisions")
        rows <- txQueryNamed selectSql selectParams :: StorageTx 'ReadOnly [RevisionSummaryDbRow]
        let hasMore :: Bool
            hasMore = length rows > lim

            takenRows :: [RevisionSummaryDbRow]
            takenRows = take lim rows
        txLiftEither $ do
            totalNn <- either (Left . CorruptedData) Right (mkNonNegativeInt totalCount)
            summaries <- traverse decodeRevisionSummaryRow takenRows
            mNextCursor <-
                if hasMore
                    then case lastMaybe summaries of
                        Nothing      -> Right Nothing
                        Just lastSum -> Just <$> encodeRevisionCursor docId lastSum.revision
                    else Right Nothing
            Right RevisionListResponse
                { revisions  = summaries
                , total      = totalNn
                , nextCursor = mNextCursor
                }
  where
    lastMaybe :: [a] -> Maybe a
    lastMaybe []       = Nothing
    lastMaybe [x]      = Just x
    lastMaybe (_ : xs) = lastMaybe xs

    buildRevisionListWhere :: DocumentId -> RevisionListFilter -> (Text, [NamedParam])
    buildRevisionListWhere targetDocId revFlt =
        let baseCond :: [Text]
            baseCond = ["document_id = :doc_id"]

            baseParams :: [NamedParam]
            baseParams = [":doc_id" := toText targetDocId]

            namedCond :: [Text]
            namedCond = ["snapshot_label IS NOT NULL" | revFlt.namedOnly]

            (searchConds, searchParams) = case revFlt.search of
                Nothing -> ([], [])
                Just q  ->
                    let parsed :: ParsedSearchQuery
                        parsed = parseSearchQueryText (toText q)

                        incClauses :: [(Text, NamedParam)]
                        incClauses = zipWith (mkTermClause True "inc") [0 :: Int ..] parsed.includeTerms

                        excClauses :: [(Text, NamedParam)]
                        excClauses = zipWith (mkTermClause False "exc") [0 :: Int ..] parsed.excludeTerms

                        allClauses :: [(Text, NamedParam)]
                        allClauses = incClauses <> excClauses
                    in  (map fst allClauses, map snd allClauses)

            allConds :: [Text]
            allConds = baseCond <> namedCond <> searchConds
        in  (" WHERE " <> Txt.intercalate " AND " allConds, baseParams <> searchParams)

    mkTermClause :: Bool -> Text -> Int -> SearchTerm -> (Text, NamedParam)
    mkTermClause isInclude prefix idx term =
        let paramName :: Text
            paramName = ":" <> prefix <> "_" <> Txt.pack (show idx)

            matchExpr :: Text
            matchExpr =
                "(lower(title) LIKE " <> paramName <> " ESCAPE '\\'\
                \ OR lower(COALESCE(note, '')) LIKE " <> paramName <> " ESCAPE '\\'\
                \ OR lower(COALESCE(snapshot_label, '')) LIKE " <> paramName <> " ESCAPE '\\'\
                \ OR ('r' || CAST(revision AS TEXT)) LIKE " <> paramName <> " ESCAPE '\\')"

            clause :: Text
            clause = if isInclude then matchExpr else "NOT " <> matchExpr
        in  (clause, paramName := escapeLikePattern (searchTermNormalized term))

-- | 指定ユーザーが所有する文書の特定リビジョン詳細 (既定コンテキスト) を取得する。
getDocumentRevision ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> RevisionNumber
    -> IO (Either StorageError RevisionDetail)
getDocumentRevision handle ownerId docId targetRev =
    getDocumentRevisionWithContext handle ownerId docId targetRev defaultContextLines

-- | 指定コンテキスト行数で特定リビジョン詳細を取得する。
getDocumentRevisionWithContext ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> RevisionNumber
    -> Int
    -> IO (Either StorageError RevisionDetail)
getDocumentRevisionWithContext handle ownerId docId targetRev rawContextLines
    | clampedContext == defaultContextLines || targetRev == initialRevisionNumber =
        runReadTx handle $ do
            (currentBody, currentRev) <- fetchCurrentDocMetaInTx ownerId docId
            reconstructRevisionDetailInTx docId currentBody currentRev targetRev
    | otherwise = catchSqliteErrors $ do
        ePair <- runReadTx handle $ do
            (currentBody, currentRev) <- fetchCurrentDocMetaInTx ownerId docId
            (summary, targetBody) <- reconstructRevisionBodyInTx docId currentBody currentRev targetRev
            if isNothing summary.parentRevisionId
                then pure (summary, DocumentBody "", targetBody)
                else case mkRevisionNumber (revisionNumberValue targetRev - 1) of
                    Left _ ->
                        pure (summary, DocumentBody "", targetBody)
                    Right prevRev -> do
                        (_, prevBody) <- reconstructRevisionBodyInTx docId targetBody targetRev prevRev
                        pure (summary, prevBody, targetBody)
        case ePair of
            Left err -> pure (Left err)
            Right (summary, prevBody, targetBody) -> do
                customDiff <- evaluate (generateUnifiedDiffWithContext clampedContext (toText prevBody) (toText targetBody))
                _ <- evaluate (Txt.length (toText customDiff))
                pure $ Right RevisionDetail
                    { summary = summary
                    , body    = targetBody
                    , diff    = customDiff
                    }
  where
    clampedContext :: Int
    clampedContext = max minDiffContextLines (min maxDiffContextLines rawContextLines)

-- | 既存リビジョンの任意メモ (@note@) および名前付きスナップショットラベル (@snapshot_label@) を更新する。
-- メタデータのバイト増分を @documents.storage_bytes@ と @user_storage_usage.active_bytes@ へ計上し、
-- 総容量クォータを検証する (M77 RF-DB-07)。
updateRevisionMetadata ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> RevisionNumber
    -> UpdateRevisionMetadataRequest
    -> IO (Either StorageError RevisionSummary)
updateRevisionMetadata handle ownerId docId targetRev req = do
    now <- getCurrentTime
    runImmediateTx handle $ do
        mDoc <- txQueryOptional
            ("document primary key: " <> toText docId)
            "SELECT deleted_at FROM documents WHERE id = ? AND owner_id = ?"
            (toText docId, toText ownerId)
            :: StorageTx 'ReadWrite (Maybe (Only (Maybe Int64)))
        case mDoc of
            Nothing -> txThrowError (DocumentNotFound docId)
            Just (Only (Just _)) -> txThrowError (DocumentInTrash docId)
            Just (Only Nothing) -> do
                mRow <- txQueryOptional
                    ("revision " <> toText targetRev <> " for document: " <> toText docId)
                    "SELECT id, document_id, revision, parent_revision_id, title, format, content_hash, created_at,\
                    \ note, snapshot_label, added_lines, removed_lines\
                    \ FROM document_revisions\
                    \ WHERE document_id = ? AND revision = ?"
                    (toText docId, revisionNumberValue targetRev)
                    :: StorageTx 'ReadWrite (Maybe RevisionSummaryDbRow)
                case mRow of
                    Nothing -> txThrowError (RevisionNotFound docId targetRev)
                    Just existingRow -> do
                        let newNoteTxt :: Maybe Text
                            newNoteTxt = fmap toText req.note

                            newLabelTxt :: Maybe Text
                            newLabelTxt = fmap toText req.snapshotLabel

                            oldBytes :: Int64
                            oldBytes = revisionMetadataBytes existingRow.note existingRow.snapshotLabel

                            newBytes :: Int64
                            newBytes = revisionMetadataBytes newNoteTxt newLabelTxt

                            metaDelta :: Int64
                            metaDelta = newBytes - oldBytes
                        checkStorageDeltaQuotaInTx handle.quotas ownerId metaDelta
                            `catchError` \ err -> case err of
                                UserQuotaExceeded QuotaTotalStorageBytes{} | metaDelta > 0 -> do
                                    purgedCnt <- purgeExpiredTrashIfConfiguredInTx ownerId now
                                    if purgedCnt > 0
                                        then checkStorageDeltaQuotaInTx handle.quotas ownerId metaDelta
                                        else txThrowError err
                                _ -> txThrowError err
                        txExecute
                            "UPDATE document_revisions\
                            \ SET note = ?, snapshot_label = ?\
                            \ WHERE document_id = ? AND revision = ?"
                            ( newNoteTxt
                            , newLabelTxt
                            , toText docId
                            , revisionNumberValue targetRev
                            )
                        applyDocumentBytesDeltaInTx ownerId docId False metaDelta
                        txLiftEither $ decodeRevisionSummaryRow RevisionSummaryDbRow
                            { revId         = existingRow.revId
                            , docId         = existingRow.docId
                            , revision      = existingRow.revision
                            , parentRevId   = existingRow.parentRevId
                            , title         = existingRow.title
                            , format        = existingRow.format
                            , contentHash   = existingRow.contentHash
                            , createdAt     = existingRow.createdAt
                            , note          = newNoteTxt
                            , snapshotLabel = newLabelTxt
                            , addedLines    = existingRow.addedLines
                            , removedLines  = existingRow.removedLines
                            }

-- | 所有者本人の文書について、既定コンテキスト行数で任意の 2 リビジョンを比較する。
compareDocumentRevisions ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> RevisionNumber
    -> RevisionNumber
    -> IO (Either StorageError RevisionCompareResponse)
compareDocumentRevisions handle ownerId docId fromRev toRev =
    compareDocumentRevisionsWithContext handle ownerId docId fromRev toRev defaultContextLines

-- | 所有者本人の文書について、指定コンテキスト行数で任意の 2 リビジョンを比較する。
compareDocumentRevisionsWithContext ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> RevisionNumber
    -> RevisionNumber
    -> Int
    -> IO (Either StorageError RevisionCompareResponse)
compareDocumentRevisionsWithContext handle ownerId docId fromRev toRev rawContextLines =
    catchSqliteErrors $ do
        let clampedContext :: Int
            clampedContext = max minDiffContextLines (min maxDiffContextLines rawContextLines)
        eSnapshots <- runReadTx handle $ do
            (currentBody, currentRev) <- fetchCurrentDocMetaInTx ownerId docId
            if fromRev == toRev
                then do
                    (summary, _) <- reconstructRevisionBodyInTx docId currentBody currentRev fromRev
                    pure (Left summary)
                else do
                    let higherRev :: RevisionNumber
                        higherRev = max fromRev toRev

                        lowerRev :: RevisionNumber
                        lowerRev = min fromRev toRev
                    (higherSummary, higherBody) <- reconstructRevisionBodyInTx docId currentBody currentRev higherRev
                    (lowerSummary, lowerBody) <- reconstructRevisionBodyInTx docId higherBody higherSummary.revision lowerRev
                    if fromRev <= toRev
                        then pure (Right (lowerSummary, lowerBody, higherSummary, higherBody))
                        else pure (Right (higherSummary, higherBody, lowerSummary, lowerBody))
        case eSnapshots of
            Left err -> pure (Left err)
            Right (Left summary) ->
                pure $ Right RevisionCompareResponse
                    { documentId   = docId
                    , fromRevision = summary
                    , toRevision   = summary
                    , bodyDiff     = emptyUnifiedDiff
                    }
            Right (Right (fromSummary, fromBody, toSummary, toBody)) -> do
                bodyDiff <- evaluate (generateUnifiedDiffWithContext clampedContext (toText fromBody) (toText toBody))
                _ <- evaluate (Txt.length (toText bodyDiff))
                pure $ Right RevisionCompareResponse
                    { documentId   = docId
                    , fromRevision = fromSummary
                    , toRevision   = toSummary
                    , bodyDiff     = bodyDiff
                    }

-- | 現在の UTC 時刻を用いて稼働中文書を指定リビジョンの内容へロールバックする。
restoreDocumentRevision ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> RevisionNumber
    -> RestoreRevisionRequest
    -> IO (Either StorageError Document)
restoreDocumentRevision handle ownerId docId targetRev req = do
    now <- getCurrentTime
    restoreDocumentRevisionAt handle ownerId docId targetRev now req

-- | 明示的に指定した更新日時を用いて稼働中文書を指定リビジョンの内容へロールバックする。
-- 対象版再構成・diff 計算・ハッシュ計算を書き込みトランザクション外で実施し、ロック保持時間を最小化する。
restoreDocumentRevisionAt ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> RevisionNumber
    -> UTCTime
    -> RestoreRevisionRequest
    -> IO (Either StorageError Document)
restoreDocumentRevisionAt handle ownerId docId targetRev now req =
    catchSqliteErrors $
        withOptimisticRetry
            (isNothing req.baseRevision)
            3
            attemptRestoreOnce
            restoreDocumentLocked
  where
    updatedAt :: UTCTime
    updatedAt = truncateToMicros now

    attemptRestoreOnce :: IO (Either StorageError Document)
    attemptRestoreOnce = do
        eRead <- runReadTx handle $ do
            currentDoc <- fetchDocumentInTx ownerId docId
            case currentDoc.deletedAt of
                Just _ -> txThrowError (DocumentInTrash docId)
                Nothing -> do
                    case req.baseRevision of
                        Just expectedRev
                            | expectedRev /= currentDoc.revision ->
                                txThrowError (RevisionConflict docId expectedRev currentDoc.revision)
                        _ -> pure ()
                    snap <- reconstructRevisionBodyInTx docId currentDoc.body currentDoc.revision targetRev
                    pure (currentDoc, snap)
        case eRead of
            Left err -> pure (Left err)
            Right (currentDoc, (targetSummary, targetBody)) ->
                case computeRevisionContentHash currentDoc.title currentDoc.format currentDoc.body of
                    Left err -> pure (Left err)
                    Right currentHash
                        | currentHash == targetSummary.contentHash ->
                            pure (Right currentDoc)
                        | otherwise -> do
                            ePrep <- prepareNextRevision
                                currentDoc.revision
                                currentDoc.body
                                targetSummary.title
                                targetSummary.format
                                targetBody
                                Nothing
                                Nothing
                            case ePrep of
                                Left err -> pure (Left err)
                                Right prep -> runImmediateTx handle $ do
                                    mRecheck <- txQueryOptional
                                        ("document primary key: " <> toText docId)
                                        "SELECT revision, deleted_at FROM documents WHERE id = ? AND owner_id = ?"
                                        (toText docId, toText ownerId)
                                        :: StorageTx 'ReadWrite (Maybe RestoreRecheckDbRow)
                                    case mRecheck of
                                        Nothing -> txThrowError (DocumentNotFound docId)
                                        Just recheck -> case recheck.deletedAt of
                                            Just _ -> txThrowError (DocumentInTrash docId)
                                            Nothing -> do
                                                latestRev <- txLiftEither (mapValidationToCorrupted "revision" (mkRevisionNumber recheck.revision))
                                                if latestRev /= currentDoc.revision
                                                    then txThrowError (RevisionConflict docId currentDoc.revision latestRev)
                                                    else commitRevisionRestoreInTx currentDoc targetSummary targetBody prep

    restoreDocumentLocked :: IO (Either StorageError Document)
    restoreDocumentLocked = runImmediateTx handle $ do
        currentDoc <- fetchDocumentInTx ownerId docId
        case currentDoc.deletedAt of
            Just _ -> txThrowError (DocumentInTrash docId)
            Nothing -> do
                (targetSummary, targetBody) <- reconstructRevisionBodyInTx docId currentDoc.body currentDoc.revision targetRev
                currentHash <- txLiftEither (computeRevisionContentHash currentDoc.title currentDoc.format currentDoc.body)
                if currentHash == targetSummary.contentHash
                    then pure currentDoc
                    else do
                        prep <- liftIO
                            ( prepareNextRevision
                                currentDoc.revision
                                currentDoc.body
                                targetSummary.title
                                targetSummary.format
                                targetBody
                                Nothing
                                Nothing
                            )
                            >>= txLiftEither
                        commitRevisionRestoreInTx currentDoc targetSummary targetBody prep

    commitRevisionRestoreInTx ::
           Document
        -> RevisionSummary
        -> DocumentBody
        -> PreparedRevision
        -> StorageTx 'ReadWrite Document
    commitRevisionRestoreInTx currentDoc targetSummary targetBody prep = do
        oldLinkBytes <- readDocumentLinksBytesInTx docId
        let preparedLinks :: PreparedDocumentLinks
            preparedLinks = prepareDocumentLinks targetSummary.format targetBody

            linkDeltaBytes :: Int64
            linkDeltaBytes = preparedDocumentLinksBytes preparedLinks - oldLinkBytes

            docDeltaBytes :: Int64
            docDeltaBytes = documentContentDeltaBytes currentDoc.title currentDoc.body targetSummary.title targetBody

            totalDeltaBytes :: Int64
            totalDeltaBytes = docDeltaBytes + preparedRevisionAddedBytes targetSummary.title prep + linkDeltaBytes
        checkQuotaWithTrashPurge currentDoc.revision totalDeltaBytes
        (_, nextRev) <- insertPreparedRevisionInTx
            docId
            currentDoc.revision
            targetSummary.title
            targetSummary.format
            updatedAt
            prep
        txExecute
            "UPDATE documents\
            \ SET title = ?, body = ?, format = ?, revision = ?, updated_at = ?, storage_bytes = MAX(0, storage_bytes + ?)\
            \ WHERE id = ? AND owner_id = ?"
            ( toText targetSummary.title
            , toText targetBody
            , toText targetSummary.format
            , revisionNumberValue nextRev
            , utcTimeToUnixMicros updatedAt
            , totalDeltaBytes
            , toText docId
            , toText ownerId
            )
        replaceDocumentLinksInTx ownerId docId preparedLinks
        adjustUserStorageUsageInTx ownerId totalDeltaBytes 0 0
        fetchDocumentInTx ownerId docId

    checkQuotaWithTrashPurge :: RevisionNumber -> Int64 -> StorageTx 'ReadWrite ()
    checkQuotaWithTrashPurge currentRev totalDeltaBytes =
        checkRevisionAndStorageQuotaInTx handle.quotas ownerId docId currentRev True totalDeltaBytes
            `catchError` \ err -> case err of
                UserQuotaExceeded QuotaTotalStorageBytes{} | totalDeltaBytes > 0 -> do
                    purgedCnt <- purgeExpiredTrashIfConfiguredInTx ownerId now
                    if purgedCnt > 0
                        then checkRevisionAndStorageQuotaInTx handle.quotas ownerId docId currentRev True totalDeltaBytes
                        else txThrowError err
                _ -> txThrowError err

-- | 所有者本人の稼働中文書について、古い過去リビジョンを連続削除し、
-- @documents.storage_bytes@ および @user_storage_usage@ を原子的に減算する (M93)。
-- @req.dryRun = True@ の場合は読み取り専用トランザクション ('runReadTx') のみで
-- 削除件数・名前付きスナップショット件数・削減見込みバイト数を算出し、DB を一切書き換えない。
pruneDocumentRevisions ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> PruneRevisionsRequest
    -> IO (Either StorageError PruneRevisionsResponse)
pruneDocumentRevisions handle ownerId docId req
    | req.dryRun = runReadTx handle $ do
        plan <- loadAndPlanUserPruneInTx ownerId docId req
        txLiftEither (planToPruneResponse True plan)
    | otherwise = runImmediateTx handle $ do
        plan <- loadAndPlanUserPruneInTx ownerId docId req
        executePrunePlanInTx plan
        txLiftEither (planToPruneResponse False plan)

-- | 管理 CLI (@prune-revisions@) 向けに現在 UTC 時刻基準で過去リビジョンを一括削除 (またはドライラン集計) する。
pruneAdminDocumentRevisions ::
       StorageHandle
    -> AdminPruneRevisionsPolicy
    -> Maybe UserId
    -> Maybe DocumentId
    -> DocumentStatusFilter
    -> Bool
    -> IO (Either StorageError AdminPruneRevisionsReport)
pruneAdminDocumentRevisions handle policy mOwnerId mDocId statusFilter isDryRun = do
    now <- getCurrentTime
    pruneAdminDocumentRevisionsAt handle now policy mOwnerId mDocId statusFilter isDryRun

-- | 明示的な基準時刻を用いて管理 CLI (@prune-revisions@) の過去リビジョン削除を実行する (決定論テスト向け)。
-- @isDryRun = True@ の場合は読み取り専用トランザクションのみで集計し書き込みロックを取得しない。
pruneAdminDocumentRevisionsAt ::
       StorageHandle
    -> UTCTime
    -> AdminPruneRevisionsPolicy
    -> Maybe UserId
    -> Maybe DocumentId
    -> DocumentStatusFilter
    -> Bool
    -> IO (Either StorageError AdminPruneRevisionsReport)
pruneAdminDocumentRevisionsAt handle now policy mOwnerId mDocId statusFilter isDryRun
    | isDryRun  = runReadTx handle (runAdminPruneWith (\ _ -> pure ()) True)
    | otherwise = runImmediateTx handle (runAdminPruneWith executePrunePlanInTx False)
  where
    cutoffUs :: Int -> Int64
    cutoffUs days =
        utcTimeToUnixMicros (addUTCTime (negate (fromIntegral days * 86400)) (truncateToMicros now))

    runAdminPruneWith ::
           forall m.
           (PrunePlan -> StorageTx m ())
        -> Bool
        -> StorageTx m AdminPruneRevisionsReport
    runAdminPruneWith applyPlan dry = do
        docRows <- fetchAdminPruneTargetsInTx mOwnerId mDocId statusFilter
        let scanned :: Int
            scanned = length docRows
        acc <- foldM (stepDoc applyPlan) initAcc docRows
        pure AdminPruneRevisionsReport
            { scannedDocuments      = scanned
            , affectedDocuments     = acc.affectedDocuments
            , deletedRevisions      = acc.deletedRevisions
            , deletedNamedSnapshots = acc.deletedNamedSnapshots
            , freedBytes            = acc.freedBytes
            , dryRun                = dry
            }

    initAcc :: AdminPruneAcc
    initAcc = AdminPruneAcc
        { affectedDocuments     = 0
        , deletedRevisions      = 0
        , deletedNamedSnapshots = 0
        , freedBytes            = 0
        }

    stepDoc ::
           forall m.
           (PrunePlan -> StorageTx m ())
        -> AdminPruneAcc
        -> PruneDocMetaDbRow
        -> StorageTx m AdminPruneAcc
    stepDoc applyPlan !acc row
        | row.revision <= 1 = pure acc
        | otherwise = do
            targetDocId <- txLiftEither (mapValidationToCorrupted "document_id" (mkDocumentId row.docId))
            targetOwnerId <- txLiftEither (mapValidationToCorrupted "owner_id" (mkUserId row.ownerId))
            currentRev <- txLiftEither (mapValidationToCorrupted "revision" (mkRevisionNumber row.revision))
            plan <- case policy of
                AdminPruneKeepLatest keepN ->
                    planPruneByKeepLatestInTx
                        targetOwnerId
                        targetDocId
                        (isJust row.deletedAt)
                        currentRev
                        (max 0 row.storageBytes)
                        (positiveIntValue keepN)
                AdminPruneOlderThanDays days ->
                    planPruneByCutoffInTx
                        targetOwnerId
                        targetDocId
                        (isJust row.deletedAt)
                        currentRev
                        (max 0 row.storageBytes)
                        (cutoffUs (positiveIntValue days))
            if plan.deletedCount > 0
                then do
                    applyPlan plan
                    pure AdminPruneAcc
                        { affectedDocuments     = acc.affectedDocuments + 1
                        , deletedRevisions      = acc.deletedRevisions + plan.deletedCount
                        , deletedNamedSnapshots = acc.deletedNamedSnapshots + plan.deletedNamedCount
                        , freedBytes            = acc.freedBytes + plan.freedBytes
                        }
                else pure acc

loadAndPlanUserPruneInTx ::
       UserId
    -> DocumentId
    -> PruneRevisionsRequest
    -> StorageTx m PrunePlan
loadAndPlanUserPruneInTx ownerId docId req = do
    mDoc <- txQueryOptional
        ("document primary key: " <> toText docId)
        "SELECT id, owner_id, revision, deleted_at, storage_bytes\
        \ FROM documents WHERE id = ? AND owner_id = ?"
        (toText docId, toText ownerId)
        :: StorageTx m (Maybe PruneDocMetaDbRow)
    case mDoc of
        Nothing -> txThrowError (DocumentNotFound docId)
        Just row -> case row.deletedAt of
            Just _ -> txThrowError (DocumentInTrash docId)
            Nothing -> do
                currentRev <- txLiftEither (mapValidationToCorrupted "revision" (mkRevisionNumber row.revision))
                case req.baseRevision of
                    Just expectedRev
                        | expectedRev /= currentRev ->
                            txThrowError (RevisionConflict docId expectedRev currentRev)
                    _ -> pure ()
                let storageB :: Int64
                    storageB = max 0 row.storageBytes
                case req.target of
                    PruneKeepLatest keepN ->
                        planPruneByKeepLatestInTx ownerId docId False currentRev storageB (positiveIntValue keepN)
                    PruneBeforeRevision beforeRev ->
                        planPruneByBeforeRevisionInTx ownerId docId False currentRev storageB beforeRev

fetchAdminPruneTargetsInTx ::
       Maybe UserId
    -> Maybe DocumentId
    -> DocumentStatusFilter
    -> StorageTx m [PruneDocMetaDbRow]
fetchAdminPruneTargetsInTx mOwnerId mDocId statusFilter = do
    let ownerClause :: [Text]
        ownerClause = ["owner_id = :owner_id" | isJust mOwnerId]

        docClause :: [Text]
        docClause = ["id = :doc_id" | isJust mDocId]

        statusClause :: [Text]
        statusClause = case statusFilter of
            StatusAll     -> []
            StatusActive  -> ["deleted_at IS NULL"]
            StatusTrashed -> ["deleted_at IS NOT NULL"]

        allClauses :: [Text]
        allClauses = ownerClause <> docClause <> statusClause

        whereSql :: Text
        whereSql = case allClauses of
            [] -> ""
            cs -> " WHERE " <> Txt.intercalate " AND " cs

        params :: [NamedParam]
        params =
            [ ":owner_id" := toText uid | Just uid <- [mOwnerId] ]
                <> [ ":doc_id" := toText did | Just did <- [mDocId] ]

        selectSql :: SQLite.Query
        selectSql = SQLite.Query
            ( "SELECT id, owner_id, revision, deleted_at, storage_bytes\
              \ FROM documents"
                <> whereSql
                <> " ORDER BY seq_id ASC"
            )
    rows <- txQueryNamed selectSql params :: StorageTx m [PruneDocMetaDbRow]
    case (mDocId, rows) of
        (Just targetDocId, []) -> txThrowError (DocumentNotFound targetDocId)
        _                      -> pure rows

fetchRevisionRangeInTx :: DocumentId -> StorageTx m (Int, RevisionNumber)
fetchRevisionRangeInTx docId = do
    rows <- txQuery
        "SELECT COUNT(*), MIN(revision) FROM document_revisions WHERE document_id = ?"
        (Only (toText docId))
        :: StorageTx m [PruneRevRangeDbRow]
    case rows of
        [row] | row.revCount > 0, Just oldest <- row.oldestRev -> do
            oldestRev <- txLiftEither (mapValidationToCorrupted "oldest_revision" (mkRevisionNumber oldest))
            pure (row.revCount, oldestRev)
        _ ->
            txThrowError (CorruptedData ("Missing revision rows for document: " <> toText docId))

planPruneByKeepLatestInTx ::
       UserId
    -> DocumentId
    -> Bool
    -> RevisionNumber
    -> Int64
    -> Int
    -> StorageTx m PrunePlan
planPruneByKeepLatestInTx ownerId docId isTrashedFlag currentRev storageB keepCount = do
    (totalCount, oldestRev) <- fetchRevisionRangeInTx docId
    if totalCount <= keepCount
        then pure (noOpPrunePlan ownerId docId isTrashedFlag currentRev oldestRev totalCount storageB)
        else do
            nthRows <- txQuery
                "SELECT revision FROM document_revisions\
                \ WHERE document_id = ?\
                \ ORDER BY revision DESC\
                \ LIMIT 1 OFFSET ?"
                (toText docId, keepCount - 1)
                :: StorageTx m [Only Int]
            case nthRows of
                [Only nthRevInt] -> do
                    keepFrom <- txLiftEither (mapValidationToCorrupted "revision" (mkRevisionNumber nthRevInt))
                    buildPrunePlanInTx ownerId docId isTrashedFlag currentRev oldestRev totalCount storageB keepFrom
                _ ->
                    pure (noOpPrunePlan ownerId docId isTrashedFlag currentRev oldestRev totalCount storageB)

planPruneByBeforeRevisionInTx ::
       UserId
    -> DocumentId
    -> Bool
    -> RevisionNumber
    -> Int64
    -> RevisionNumber
    -> StorageTx m PrunePlan
planPruneByBeforeRevisionInTx ownerId docId isTrashedFlag currentRev storageB beforeRev
    | beforeRev > currentRev =
        txThrowError (RevisionNotFound docId beforeRev)
    | otherwise = do
        (totalCount, oldestRev) <- fetchRevisionRangeInTx docId
        if beforeRev <= oldestRev
            then pure (noOpPrunePlan ownerId docId isTrashedFlag currentRev oldestRev totalCount storageB)
            else buildPrunePlanInTx ownerId docId isTrashedFlag currentRev oldestRev totalCount storageB beforeRev

planPruneByCutoffInTx ::
       UserId
    -> DocumentId
    -> Bool
    -> RevisionNumber
    -> Int64
    -> Int64
    -> StorageTx m PrunePlan
planPruneByCutoffInTx ownerId docId isTrashedFlag currentRev storageB cutoffMicros = do
    (totalCount, oldestRev) <- fetchRevisionRangeInTx docId
    if totalCount <= 1
        then pure (noOpPrunePlan ownerId docId isTrashedFlag currentRev oldestRev totalCount storageB)
        else do
            minRows <- txQuery
                "SELECT MIN(revision) FROM document_revisions\
                \ WHERE document_id = ? AND created_at >= ?"
                (toText docId, cutoffMicros)
                :: StorageTx m [Only (Maybe Int)]
            keepFrom <- case minRows of
                [Only (Just minInt)] -> do
                    minRev <- txLiftEither (mapValidationToCorrupted "revision" (mkRevisionNumber minInt))
                    pure (min currentRev (max oldestRev minRev))
                _ ->
                    pure currentRev
            if keepFrom <= oldestRev
                then pure (noOpPrunePlan ownerId docId isTrashedFlag currentRev oldestRev totalCount storageB)
                else buildPrunePlanInTx ownerId docId isTrashedFlag currentRev oldestRev totalCount storageB keepFrom

noOpPrunePlan ::
       UserId
    -> DocumentId
    -> Bool
    -> RevisionNumber
    -> RevisionNumber
    -> Int
    -> Int64
    -> PrunePlan
noOpPrunePlan ownerId docId isTrashedFlag currentRev oldestRev totalCount storageB = PrunePlan
    { docId             = docId
    , ownerId           = ownerId
    , isTrashed         = isTrashedFlag
    , currentRev        = currentRev
    , keepFromRev       = oldestRev
    , clearBaseSnapshot = False
    , deletedCount      = 0
    , remainingCount    = totalCount
    , deletedNamedCount = 0
    , freedBytes        = 0
    , storageBytesAfter = storageB
    }

buildPrunePlanInTx ::
       UserId
    -> DocumentId
    -> Bool
    -> RevisionNumber
    -> RevisionNumber
    -> Int
    -> Int64
    -> RevisionNumber
    -> StorageTx m PrunePlan
buildPrunePlanInTx ownerId docId isTrashedFlag currentRev oldestRev totalCount storageB keepFrom = do
    mBaseRow <- txQueryOptional
        ("revision " <> toText keepFrom <> " for document: " <> toText docId)
        "SELECT LENGTH(CAST(diff AS BLOB)), COALESCE(LENGTH(CAST(snapshot_body AS BLOB)), 0)\
        \ FROM document_revisions\
        \ WHERE document_id = ? AND revision = ?"
        (toText docId, revisionNumberValue keepFrom)
        :: StorageTx m (Maybe PruneBaseBytesDbRow)
    case mBaseRow of
        Nothing -> txThrowError (RevisionNotFound docId keepFrom)
        Just baseBytes -> do
            delRows <- txQuery
                "SELECT COUNT(*),\
                \       COALESCE(SUM(CASE WHEN snapshot_label IS NOT NULL THEN 1 ELSE 0 END), 0),\
                \       COALESCE(SUM(\
                \           LENGTH(CAST(title AS BLOB))\
                \         + LENGTH(CAST(diff AS BLOB))\
                \         + COALESCE(LENGTH(CAST(snapshot_body AS BLOB)), 0)\
                \         + COALESCE(LENGTH(CAST(note AS BLOB)), 0)\
                \         + COALESCE(LENGTH(CAST(snapshot_label AS BLOB)), 0)\
                \       ), 0)\
                \ FROM document_revisions\
                \ WHERE document_id = ? AND revision < ?"
                (toText docId, revisionNumberValue keepFrom)
                :: StorageTx m [PruneDeleteStatsDbRow]
            let delStats :: PruneDeleteStatsDbRow
                delStats = case delRows of
                    [s] -> s
                    _   -> PruneDeleteStatsDbRow 0 0 0
            if delStats.deletedCount <= 0
                then pure (noOpPrunePlan ownerId docId isTrashedFlag currentRev oldestRev totalCount storageB)
                else do
                    let clearSnap :: Bool
                        clearSnap = keepFrom == currentRev

                        baseFreed :: Int64
                        baseFreed = baseBytes.diffBytes + (if clearSnap then baseBytes.snapBytes else 0)

                        totalFreed :: Int64
                        totalFreed = max 0 (delStats.deletedBytes + baseFreed)

                        remCount :: Int
                        remCount = max 1 (totalCount - delStats.deletedCount)
                    pure PrunePlan
                        { docId             = docId
                        , ownerId           = ownerId
                        , isTrashed         = isTrashedFlag
                        , currentRev        = currentRev
                        , keepFromRev       = keepFrom
                        , clearBaseSnapshot = clearSnap
                        , deletedCount      = delStats.deletedCount
                        , remainingCount    = remCount
                        , deletedNamedCount = delStats.deletedNamedCount
                        , freedBytes        = totalFreed
                        , storageBytesAfter = max 0 (storageB - totalFreed)
                        }

-- | 計画済み 'PrunePlan' を書き込みトランザクション内で原子適用する。
-- 新最古残存版 (@keepFromRev@) は @parent_revision_id = NULL@・@diff = ''@ とする一方、
-- 保存時の @added_lines@ / @removed_lines@ は意図的に維持する (削除時に本文を巻き戻して再計算する
-- コストを避け、当時の変更規模を履歴一覧で参照可能に保つトレードオフ)。
executePrunePlanInTx :: PrunePlan -> StorageTx 'ReadWrite ()
executePrunePlanInTx plan
    | plan.deletedCount <= 0 = pure ()
    | otherwise = do
        if plan.clearBaseSnapshot
            then txExecute
                "UPDATE document_revisions\
                \ SET parent_revision_id = NULL, diff = '', snapshot_body = NULL\
                \ WHERE document_id = ? AND revision = ?"
                (toText plan.docId, revisionNumberValue plan.keepFromRev)
            else txExecute
                "UPDATE document_revisions\
                \ SET parent_revision_id = NULL, diff = ''\
                \ WHERE document_id = ? AND revision = ?"
                (toText plan.docId, revisionNumberValue plan.keepFromRev)
        txExecute
            "DELETE FROM document_revisions\
            \ WHERE document_id = ? AND revision < ?"
            (toText plan.docId, revisionNumberValue plan.keepFromRev)
        applyDocumentBytesDeltaInTx plan.ownerId plan.docId plan.isTrashed (negate plan.freedBytes)

planToPruneResponse :: Bool -> PrunePlan -> Either StorageError PruneRevisionsResponse
planToPruneResponse isDry plan = do
    remPos <- either (Left . CorruptedData) Right (mkPositiveInt plan.remainingCount)
    Right PruneRevisionsResponse
        { documentId                = plan.docId
        , deletedCount              = clampNonNegativeInt plan.deletedCount
        , remainingCount            = remPos
        , freedBytes                = clampNonNegativeInt64 plan.freedBytes
        , deletedNamedSnapshotCount = clampNonNegativeInt plan.deletedNamedCount
        , oldestRemainingRevision   = plan.keepFromRev
        , currentRevision           = plan.currentRev
        , storageBytes              = clampNonNegativeInt64 plan.storageBytesAfter
        , dryRun                    = isDry
        }

-- | トランザクション内で指定リビジョン番号のサマリと再構成済み本文のみを取得・整合性検証する。
reconstructRevisionBodyInTx ::
       DocumentId
    -> DocumentBody
    -> RevisionNumber
    -> RevisionNumber
    -> StorageTx m (RevisionSummary, DocumentBody)
reconstructRevisionBodyInTx docId currentBody currentRev targetRev = do
    (summary, body, _) <- reconstructRevisionSnapshotInTxWith False docId currentBody currentRev targetRev
    pure (summary, body)

reconstructRevisionDetailInTx ::
       DocumentId
    -> DocumentBody
    -> RevisionNumber
    -> RevisionNumber
    -> StorageTx m RevisionDetail
reconstructRevisionDetailInTx docId currentBody currentRev targetRev = do
    (summary, body, storedDiff) <- reconstructRevisionSnapshotInTxWith True docId currentBody currentRev targetRev
    -- 初期版 (r1) および過去リビジョン削除後の新最古残存版 (parent_revision_id IS NULL) では
    -- 保存済み diff が空のため、詳細表示時に空文書からの unified diff をオンデマンド合成する。
    let effectiveDiff :: UnifiedDiff
        effectiveDiff
            | isNothing summary.parentRevisionId
                && Txt.null (toText storedDiff)
                && not (Txt.null (toText body)) =
                generateUnifiedDiff "" (toText body)
            | otherwise =
                storedDiff
    pure RevisionDetail
        { summary = summary
        , body    = body
        , diff    = effectiveDiff
        }

reconstructRevisionSnapshotInTxWith ::
       Bool
    -> DocumentId
    -> DocumentBody
    -> RevisionNumber
    -> RevisionNumber
    -> StorageTx m (RevisionSummary, DocumentBody, UnifiedDiff)
reconstructRevisionSnapshotInTxWith includeStoredDiff docId currentBody currentRev targetRev = do
    let diffColSql :: Text
        diffColSql = if includeStoredDiff then "diff" else "''"

        snapshotColSql :: Text
        snapshotColSql = if targetRev == currentRev then "NULL" else "snapshot_body"

        selectSql :: SQLite.Query
        selectSql = SQLite.Query
            ( "SELECT id, document_id, revision, parent_revision_id, title, format, content_hash, created_at, "
                <> diffColSql
                <> ", "
                <> snapshotColSql
                <> ", note, snapshot_label, added_lines, removed_lines\
                \ FROM document_revisions\
                \ WHERE document_id = ? AND revision = ?"
            )
    mRow <- txQueryOptional
        ("revision " <> toText targetRev <> " for document: " <> toText docId)
        selectSql
        (toText docId, revisionNumberValue targetRev)
        :: StorageTx m (Maybe RevisionDetailDbRow)
    case mRow of
        Nothing -> txThrowError (RevisionNotFound docId targetRev)
        Just row -> do
            (summary, storedDiff, mTargetSnapshot) <- txLiftEither (decodeRevisionRowBase row)
            if targetRev > currentRev
                then txThrowError $ CorruptedData
                    ( "Stored revision "
                        <> toText targetRev
                        <> " exceeds document current revision "
                        <> toText currentRev
                        <> " for document: "
                        <> toText docId
                    )
                else do
                    body <-
                        if targetRev == currentRev
                            then pure currentBody
                            else case mTargetSnapshot of
                                Just snapBody -> pure (DocumentBody snapBody)
                                Nothing       -> rewindWithCheckpointInTx docId currentBody currentRev targetRev
                    computedHash <- txLiftEither (computeRevisionContentHash summary.title summary.format body)
                    if computedHash /= summary.contentHash
                        then txThrowError $ CorruptedData
                            ( "Reconstructed revision content hash mismatch for "
                                <> toText docId
                                <> "@r"
                                <> toText targetRev
                            )
                        else pure (summary, body, storedDiff)

rewindWithCheckpointInTx ::
       DocumentId
    -> DocumentBody
    -> RevisionNumber
    -> RevisionNumber
    -> StorageTx m DocumentBody
rewindWithCheckpointInTx docId currentBody currentRev targetRev = do
    cpRows <- txQuery
        "SELECT revision, snapshot_body\
        \ FROM document_revisions\
        \ WHERE document_id = ? AND revision >= ? AND revision < ? AND snapshot_body IS NOT NULL\
        \ ORDER BY revision ASC\
        \ LIMIT 1"
        (toText docId, revisionNumberValue targetRev, revisionNumberValue currentRev)
        :: StorageTx m [CheckpointDbRow]
    case cpRows of
        [cpRow] -> do
            cpRev <- txLiftEither (mapValidationToCorrupted "checkpoint revision" (mkRevisionNumber cpRow.revision))
            if cpRev == targetRev
                then pure (DocumentBody cpRow.snapshotBody)
                else rewindBodyToRevisionInTx docId (DocumentBody cpRow.snapshotBody) cpRev targetRev
        _ ->
            rewindBodyToRevisionInTx docId currentBody currentRev targetRev

generateRevisionId :: IO (Either StorageError RevisionId)
generateRevisionId =
    first
        (\ err -> CorruptedData ("Generated invalid revision UUID: " <> toText err))
        . mkRevisionId
        . UUID.toText
        <$> UUID4.nextRandom

documentOwnedByInTx :: UserId -> DocumentId -> StorageTx m Bool
documentOwnedByInTx ownerId docId = do
    rows <- txQuery
        "SELECT 1 FROM documents WHERE id = ? AND owner_id = ? LIMIT 1"
        (toText docId, toText ownerId)
        :: StorageTx m [Only Int]
    pure (not (null rows))

fetchCurrentDocMetaInTx ::
       UserId
    -> DocumentId
    -> StorageTx m (DocumentBody, RevisionNumber)
fetchCurrentDocMetaInTx ownerId docId = do
    mRow <- txQueryOptional
        ("document primary key: " <> toText docId)
        "SELECT body, revision FROM documents WHERE id = ? AND owner_id = ?"
        (toText docId, toText ownerId)
        :: StorageTx m (Maybe CurrentDocMetaDbRow)
    case mRow of
        Nothing -> txThrowError (DocumentNotFound docId)
        Just row -> do
            rev <- txLiftEither (mapValidationToCorrupted "revision" (mkRevisionNumber row.revision))
            pure (DocumentBody row.body, rev)

fetchRevisionIdInTx ::
       DocumentId
    -> RevisionNumber
    -> StorageTx m RevisionId
fetchRevisionIdInTx docId rev = do
    mRow <- txQueryOptional
        ("revision " <> toText rev <> " for document: " <> toText docId)
        "SELECT id FROM document_revisions WHERE document_id = ? AND revision = ?"
        (toText docId, revisionNumberValue rev)
        :: StorageTx m (Maybe (Only Text))
    case mRow of
        Nothing             -> txThrowError (CorruptedData ("Missing parent revision " <> toText rev <> " for document: " <> toText docId))
        Just (Only rawRevId) -> txLiftEither (mapValidationToCorrupted "revision_id" (mkRevisionId rawRevId))

newtype RewindAbort = RewindAbort StorageError
    deriving (Show)

instance Exception RewindAbort

data RewindFoldState = RewindFoldState
    { expectedRev :: !Int
    , accBody     :: !Text
    , accBytes    :: !Int64
    }

rewindBodyToRevisionInTx ::
       DocumentId
    -> DocumentBody
    -> RevisionNumber
    -> RevisionNumber
    -> StorageTx m DocumentBody
rewindBodyToRevisionInTx docId currentBody currentRev targetRev
    | targetRev >= currentRev =
        txThrowError $ CorruptedData
            ( "Invalid rewind range for "
                <> toText docId
                <> ": target r"
                <> toText targetRev
                <> " is not older than current r"
                <> toText currentRev
            )
    | otherwise = txWithReadConn $ \ conn -> do
        let startRev :: Int
            startRev = revisionNumberValue targetRev + 1

            endRev :: Int
            endRev = revisionNumberValue currentRev

            initState :: RewindFoldState
            initState = RewindFoldState
                { expectedRev = endRev
                , accBody     = toText currentBody
                , accBytes    = 0
                }

            runFold :: IO (Either StorageError DocumentBody)
            runFold = do
                finalState <- SQLite.fold
                    conn
                    "SELECT revision, LENGTH(CAST(diff AS BLOB)),\
                    \       CASE WHEN LENGTH(CAST(diff AS BLOB)) <= ? THEN diff ELSE NULL END\
                    \ FROM document_revisions\
                    \ WHERE document_id = ? AND revision BETWEEN ? AND ?\
                    \ ORDER BY revision DESC"
                    (maxRewindTotalDiffBytes, toText docId, startRev, endRev)
                    initState
                    stepRow
                if finalState.expectedRev == revisionNumberValue targetRev
                    then pure (Right (DocumentBody finalState.accBody))
                    else pure $ Left $ CorruptedData
                        ( "Missing revision in diff chain for "
                            <> toText docId
                            <> ": expected r"
                            <> Txt.pack (show finalState.expectedRev)
                        )
        runFold `catch` (\ (RewindAbort err) -> pure (Left err))
  where
    stepRow :: RewindFoldState -> RewindDiffDbRow -> IO RewindFoldState
    stepRow !st row
        | row.revision > st.expectedRev =
            throwIO $ RewindAbort $ CorruptedData
                ("Duplicate revision r" <> Txt.pack (show row.revision) <> " for document: " <> toText docId)
        | row.revision < st.expectedRev =
            throwIO $ RewindAbort $ CorruptedData
                ( "Missing revision in diff chain for "
                    <> toText docId
                    <> ": expected r"
                    <> Txt.pack (show st.expectedRev)
                )
        | otherwise =
            let !nextAccBytes = st.accBytes + row.diffBytes
            in  case row.mRawDiff of
                    Nothing ->
                        throwIO (RewindAbort (RewindMemoryLimitExceeded docId maxRewindTotalDiffBytes))
                    Just rawDiff
                        | nextAccBytes > maxRewindTotalDiffBytes ->
                            throwIO (RewindAbort (RewindMemoryLimitExceeded docId maxRewindTotalDiffBytes))
                        | otherwise ->
                            case applyUnifiedDiffReverse st.accBody (UnifiedDiff rawDiff) of
                                Left diffErr ->
                                    throwIO $ RewindAbort $ CorruptedData
                                        ( "Failed to reverse-apply diff for "
                                            <> toText docId
                                            <> "@r"
                                            <> Txt.pack (show row.revision)
                                            <> ": "
                                            <> toText diffErr
                                        )
                                Right !prevBody ->
                                    pure RewindFoldState
                                        { expectedRev = st.expectedRev - 1
                                        , accBody     = prevBody
                                        , accBytes    = nextAccBytes
                                        }

decodeRevisionSummaryRow :: RevisionSummaryDbRow -> Either StorageError RevisionSummary
decodeRevisionSummaryRow row = do
    revId     <- mapValidationToCorrupted "revision_id" (mkRevisionId row.revId)
    docId     <- mapValidationToCorrupted "document_id" (mkDocumentId row.docId)
    rev       <- mapValidationToCorrupted "revision" (mkRevisionNumber row.revision)
    mParentId <- traverse (mapValidationToCorrupted "parent_revision_id" . mkRevisionId) row.parentRevId
    title     <- mapValidationToCorrupted "title" (mkDocumentTitle row.title)
    format    <- mapValidationToCorrupted "format" (parseDocumentFormat row.format)
    hashVal   <- mapValidationToCorrupted "content_hash" (mkContentHash row.contentHash)
    createdAt <- unixMicrosToUtcTime row.createdAt
    mNote     <- traverse (mapValidationToCorrupted "note" . mkRevisionNote) row.note
    mLabel    <- traverse (mapValidationToCorrupted "snapshot_label" . mkSnapshotLabel) row.snapshotLabel
    case (mkNonNegativeInt row.addedLines, mkNonNegativeInt row.removedLines) of
        (Right addedNn, Right removedNn) -> Right RevisionSummary
            { id               = revId
            , documentId       = docId
            , revision         = rev
            , parentRevisionId = mParentId
            , title            = title
            , format           = format
            , contentHash      = hashVal
            , createdAt        = createdAt
            , note             = mNote
            , snapshotLabel    = mLabel
            , addedLines       = addedNn
            , removedLines     = removedNn
            }
        _ -> Left (CorruptedData "Negative added_lines or removed_lines in document_revisions")

decodeRevisionRowBase :: RevisionDetailDbRow -> Either StorageError (RevisionSummary, UnifiedDiff, Maybe Text)
decodeRevisionRowBase row = do
    summary <- decodeRevisionSummaryRow RevisionSummaryDbRow
        { revId         = row.revId
        , docId         = row.docId
        , revision      = row.revision
        , parentRevId   = row.parentRevId
        , title         = row.title
        , format        = row.format
        , contentHash   = row.contentHash
        , createdAt     = row.createdAt
        , note          = row.note
        , snapshotLabel = row.snapshotLabel
        , addedLines    = row.addedLines
        , removedLines  = row.removedLines
        }
    Right (summary, UnifiedDiff row.diffText, row.snapshotBody)
