{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Revision
    ( -- * コンテンツハッシュ・チェックポイント定数
      computeRevisionContentHash
    , revisionCheckpointInterval
    , maxDiffBytesWithoutCheckpoint
    , maxRewindTotalDiffBytes
      -- * トランザクション外事前計算とトランザクション内リビジョン操作 (内部共有)
    , PreparedRevision(..)
    , prepareNextRevision
    , insertInitialRevisionInTx
    , insertPreparedRevisionInTx
    , appendRevisionInTx
    , reconstructRevisionSnapshotInTx
    , reconstructRevisionBodyInTx
    , reconstructRevisionDetailInTx
      -- * リビジョン履歴取得・メタデータ更新 (所有者分離)
    , RevisionListFilter(..)
    , defaultRevisionListFilter
    , listDocumentRevisions
    , listDocumentRevisionsFiltered
    , getDocumentRevision
    , getDocumentRevisionWithContext
    , compareDocumentRevisions
    , compareDocumentRevisionsWithContext
    , updateRevisionMetadata
    ) where

import           Control.Exception                 (Exception, catch, evaluate, throwIO)
import           Crypto.Hash                       (Digest, SHA256(..))
import qualified Crypto.Hash                       as Hash
import           Data.Bifunctor                    (first)
import           Data.ByteArray.Encoding           (Base(..))
import qualified Data.ByteArray.Encoding           as BAEnc
import           Data.ByteString                   (ByteString)
import           Data.Int                          (Int64)
import           Data.Text                         (Text)
import qualified Data.Text                         as Txt
import qualified Data.Text.Encoding                as TxtEnc
import qualified Data.Text.Foreign                 as TxtForeign
import           Data.Time.Clock                   (UTCTime)
import qualified Data.UUID                         as UUID
import qualified Data.UUID.V4                      as UUID4
import           Database.SQLite.Simple            (NamedParam(..), Only(..))
import qualified Database.SQLite.Simple            as SQLite
import           TamaTsuzura.Common.Api
    ( ListLimit
    , ListOffset
    , SearchQuery
    , listLimitValue
    , listOffsetValue
    )
import           TamaTsuzura.Common.Auth           (UserId)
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
    ( DocumentBody(..)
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
import           TamaTsuzura.Common.Revision
    ( ContentHash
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
import           TamaTsuzura.Common.Search         (ParsedSearchQuery(..), SearchTerm(..), parseSearchQueryText)
import           TamaTsuzura.Common.Text           (ToText(..))
import           TamaTsuzura.Common.Validation     (maxDiffContextLines, minDiffContextLines)
import           TamaTsuzura.Server.Storage.Schema
    ( StorageHandle(..)
    , catchSqliteErrors
    , escapeLikePattern
    , formatSqliteUtcTime
    , mapValidationToCorrupted
    , parseSqliteUtcTime
    , runImmediateTx
    , withReadTransaction
    )
import           TamaTsuzura.Server.Storage.Types  (StorageError(..))

type RevisionSummaryRow =
    (Text, Text, Int, Maybe Text, Text, Text, Text, Text)
        SQLite.:. (Maybe Text, Maybe Text, Int, Int)

type RevisionDetailRow =
    (Text, Text, Int, Maybe Text, Text, Text, Text, Text)
        SQLite.:. (Text, Maybe Text, Maybe Text, Maybe Text, Int, Int)

type CurrentDocMetaRow = (Text, Int)

-- | リビジョン一覧取得 API (@GET /api/documents/{id}/revisions@) の絞り込み・検索条件 (M68 Phase 1)。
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

-- | 追記型リビジョン履歴において定期スナップショット (@snapshot_body@) を保存する間隔。
-- 過去版再構成時の差分逆適用回数を最大 @revisionCheckpointInterval - 1@ 回へ抑える。
revisionCheckpointInterval :: Int
revisionCheckpointInterval = 20

-- | チェックポイント無しで許容する単一差分サイズ閾値 (64 KiB)。
-- 差分バイト長が本文サイズおよび本閾値の双方を上回る大規模書き換え時は、
-- 連続した巨大差分チェーンによる巻き戻し OOM を防ぐため自動的にチェックポイントを保存する。
maxDiffBytesWithoutCheckpoint :: Int
maxDiffBytesWithoutCheckpoint = 64 * 1024

-- | 単一リクエストの過去リビジョン巻き戻しで読み込みを許容する累積差分バイト数上限 (32 MiB)。
-- レガシー DB 等に巨大な差分チェーンが存在しても、読み込み途中で安全に打ち切って OOM を防ぐ。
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

-- | タイトル・フォーマット・本文の正規化表現から SHA-256 の 'ContentHash' を算出する。
-- SHA-256 の Base16 出力は常に 64 文字の小文字 16 進数であるが、部分関数を避けるため
-- 'mkContentHash' 経由で検証し 'Either' として返す。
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
-- 初版本文の重複保存と大規模 diff 計算を避けるため、DB 上の @diff@ 列は空文字列とし、
-- 詳細取得時に必要に応じてオンデマンド生成する。
insertInitialRevisionInTx ::
       SQLite.Connection
    -> DocumentId
    -> DocumentTitle
    -> DocumentFormat
    -> DocumentBody
    -> Maybe RevisionNote
    -> Maybe SnapshotLabel
    -> UTCTime
    -> IO (Either StorageError RevisionId)
insertInitialRevisionInTx conn docId title format body mNote mLabel createdAt =
    case computeRevisionContentHash title format body of
        Left err -> pure (Left err)
        Right contentHash -> do
            eRevId <- generateRevisionId
            case eRevId of
                Left err -> pure (Left err)
                Right revId -> do
                    let addedCnt :: Int
                        addedCnt = length (splitTextLines (toText body))
                    SQLite.execute
                        conn
                        "INSERT INTO document_revisions\
                        \ (id, document_id, revision, parent_revision_id, title, format, diff, content_hash, created_at, snapshot_body, note, snapshot_label, added_lines, removed_lines)\
                        \ VALUES (?, ?, ?, NULL, ?, ?, '', ?, ?, NULL, ?, ?, ?, 0)"
                        ( ( toText revId
                          , toText docId
                          , revisionNumberValue initialRevisionNumber
                          , toText title
                          , toText format
                          , toText contentHash
                          , formatSqliteUtcTime createdAt
                          )
                        SQLite.:.
                          ( fmap toText mNote
                          , fmap toText mLabel
                          , addedCnt
                          )
                        )
                    pure (Right revId)

-- | 書き込みトランザクション外で次リビジョンの unified diff・SHA-256 ハッシュ・変更行数・チェックポイント有無を
-- 正格評価して事前計算する。これにより SQLite 書き込みロックの保持時間を最小化する。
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
       SQLite.Connection
    -> DocumentId
    -> RevisionNumber
    -> DocumentTitle
    -> DocumentFormat
    -> UTCTime
    -> PreparedRevision
    -> IO (Either StorageError (RevisionId, RevisionNumber))
insertPreparedRevisionInTx conn docId parentRev newTitle newFormat createdAt prep = do
    eParentId <- fetchRevisionIdInTx conn docId parentRev
    case eParentId of
        Left err -> pure (Left err)
        Right parentRevId -> do
            SQLite.execute
                conn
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
                  ( formatSqliteUtcTime createdAt
                  , prep.snapshotBody
                  , fmap toText prep.note
                  , fmap toText prep.snapshotLabel
                  , prep.addedLines
                  , prep.removedLines
                  )
                )
            pure (Right (prep.revId, prep.nextRev))

-- | 文書更新・復元トランザクション内で次リビジョン (@currentRev + 1@) を追記する。
appendRevisionInTx ::
       SQLite.Connection
    -> DocumentId
    -> RevisionNumber
    -> DocumentBody
    -> DocumentTitle
    -> DocumentFormat
    -> DocumentBody
    -> Maybe RevisionNote
    -> Maybe SnapshotLabel
    -> UTCTime
    -> IO (Either StorageError (RevisionId, RevisionNumber))
appendRevisionInTx conn docId currentRev oldBody newTitle newFormat newBody mNote mLabel createdAt = do
    ePrep <- prepareNextRevision currentRev oldBody newTitle newFormat newBody mNote mLabel
    case ePrep of
        Left err   -> pure (Left err)
        Right prep -> insertPreparedRevisionInTx conn docId currentRev newTitle newFormat createdAt prep

-- | 指定ユーザーが所有する文書のリビジョン履歴サマリ一覧を降順 (新しい順) で取得する。
-- 他ユーザーの文書または存在しない文書は 'DocumentNotFound' を返す。
-- 本文・差分テキストを読み込まないため、モバイル環境でも高速に応答できる。
listDocumentRevisions ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> ListLimit
    -> ListOffset
    -> IO (Either StorageError RevisionListResponse)
listDocumentRevisions handle ownerId docId =
    listDocumentRevisionsFiltered handle ownerId docId defaultRevisionListFilter

-- | 名前付きスナップショット絞り込み (@named_only@) およびキーワード検索 (@q@) 付きで
-- 指定ユーザー所有文書のリビジョン履歴サマリ一覧を降順取得する (M68 Phase 1)。
listDocumentRevisionsFiltered ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> RevisionListFilter
    -> ListLimit
    -> ListOffset
    -> IO (Either StorageError RevisionListResponse)
listDocumentRevisionsFiltered handle ownerId docId flt limit offset =
    catchSqliteErrors $
        withReadTransaction handle.connection $ do
            owned <- documentOwnedByInTx handle.connection ownerId docId
            if not owned
                then pure (Left (DocumentNotFound docId))
                else do
                    let (whereSql, filterParams) = buildRevisionListWhere docId flt
                        countSql :: SQLite.Query
                        countSql = SQLite.Query ("SELECT COUNT(*) FROM document_revisions" <> whereSql)

                        selectSql :: SQLite.Query
                        selectSql = SQLite.Query
                            ( "SELECT id, document_id, revision, parent_revision_id, title, format, content_hash, created_at,\
                              \ note, snapshot_label, added_lines, removed_lines\
                              \ FROM document_revisions"
                                <> whereSql
                                <> " ORDER BY revision DESC\
                                   \ LIMIT :limit OFFSET :offset"
                            )

                        selectParams :: [NamedParam]
                        selectParams =
                            filterParams
                                <> [ ":limit"  := listLimitValue limit
                                   , ":offset" := listOffsetValue offset
                                   ]
                    countRows <- SQLite.queryNamed handle.connection countSql filterParams :: IO [Only Int]
                    case countRows of
                        [Only totalCount] -> do
                            rows <- SQLite.queryNamed handle.connection selectSql selectParams :: IO [RevisionSummaryRow]
                            pure $ do
                                summaries <- traverse decodeRevisionSummaryRow rows
                                Right RevisionListResponse
                                    { revisions = summaries
                                    , total     = totalCount
                                    }
                        _ ->
                            pure (Left (CorruptedData "Unexpected row count from SELECT COUNT(*) on document_revisions"))
  where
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
        in  (clause, paramName := escapeLikePattern term.normalizedText)

-- | 指定ユーザーが所有する文書の特定リビジョン詳細 (再構成済み本文と既定コンテキストの unified diff) を取得する。
-- 最新本文から対象リビジョンまで保存済み unified diff を逆適用して本文を再構成し、
-- 保存済み 'ContentHash' と照合することで再構成の完全性を検証する。
getDocumentRevision ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> RevisionNumber
    -> IO (Either StorageError RevisionDetail)
getDocumentRevision handle ownerId docId targetRev =
    getDocumentRevisionWithContext handle ownerId docId targetRev defaultContextLines

-- | 指定コンテキスト行数 (@minDiffContextLines .. maxDiffContextLines@ にクランプ) で
-- 特定リビジョン詳細を取得する (M68 Phase 1)。
-- @context@ が既定値 ('defaultContextLines' = 3) または親リビジョンを持たない初版 ('initialRevisionNumber') のときは
-- 親リビジョンを再構成せず保存済み @diff@ 列をそのまま返す高速パスを維持し、
-- 2 版以降で別コンテキスト行数が明示された場合のみ対象版から 1 版だけ親へ巻き戻した上で
-- トランザクション外で unified diff を再生成する。
getDocumentRevisionWithContext ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> RevisionNumber
    -> Int
    -> IO (Either StorageError RevisionDetail)
getDocumentRevisionWithContext handle ownerId docId targetRev rawContextLines
    | clampedContext == defaultContextLines || targetRev == initialRevisionNumber =
        catchSqliteErrors $
            withReadTransaction handle.connection $ do
                eMeta <- fetchCurrentDocMetaInTx handle.connection ownerId docId
                case eMeta of
                    Left err -> pure (Left err)
                    Right (currentBody, currentRev) ->
                        reconstructRevisionDetailInTx handle.connection docId currentBody currentRev targetRev
    | otherwise =
        catchSqliteErrors $ do
            ePair <- withReadTransaction handle.connection $ do
                eMeta <- fetchCurrentDocMetaInTx handle.connection ownerId docId
                case eMeta of
                    Left err -> pure (Left err)
                    Right (currentBody, currentRev) -> do
                        eTarget <- reconstructRevisionBodyInTx handle.connection docId currentBody currentRev targetRev
                        case eTarget of
                            Left err -> pure (Left err)
                            Right (summary, targetBody) ->
                                case mkRevisionNumber (revisionNumberValue targetRev - 1) of
                                    Left _ ->
                                        pure (Right (summary, DocumentBody "", targetBody))
                                    Right prevRev -> do
                                        ePrev <- reconstructRevisionBodyInTx
                                            handle.connection
                                            docId
                                            targetBody
                                            targetRev
                                            prevRev
                                        pure (fmap (\ (_, prevBody) -> (summary, prevBody, targetBody)) ePrev)
            case ePair of
                Left err -> pure (Left err)
                Right (summary, prevBody, targetBody) -> do
                    customDiff <- evaluate (generateUnifiedDiffWithContext clampedContext (toText prevBody) (toText targetBody))
                    _ <- evaluate (Txt.length (toText customDiff))
                    pure $ Right RevisionDetail
                        { id               = summary.id
                        , documentId       = summary.documentId
                        , revision         = summary.revision
                        , parentRevisionId = summary.parentRevisionId
                        , title            = summary.title
                        , body             = targetBody
                        , format           = summary.format
                        , diff             = customDiff
                        , contentHash      = summary.contentHash
                        , createdAt        = summary.createdAt
                        , note             = summary.note
                        , snapshotLabel    = summary.snapshotLabel
                        , addedLines       = summary.addedLines
                        , removedLines     = summary.removedLines
                        }
  where
    clampedContext :: Int
    clampedContext = max minDiffContextLines (min maxDiffContextLines rawContextLines)

-- | 既存リビジョンの任意メモ (@note@) および名前付きスナップショットラベル (@snapshot_label@) を更新する (M68 Phase 1)。
-- 他ユーザーの文書は 'DocumentNotFound' (HTTP 404)、ゴミ箱内文書は 'DocumentInTrash' (HTTP 409)、
-- 存在しないリビジョン番号は 'RevisionNotFound' (HTTP 404) を返す。
updateRevisionMetadata ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> RevisionNumber
    -> UpdateRevisionMetadataRequest
    -> IO (Either StorageError RevisionSummary)
updateRevisionMetadata handle ownerId docId targetRev req =
    runImmediateTx handle $ do
        docRows <- SQLite.query
            handle.connection
            "SELECT deleted_at FROM documents WHERE id = ? AND owner_id = ?"
            (toText docId, toText ownerId)
            :: IO [Only (Maybe Text)]
        case docRows of
            [] -> pure (Left (DocumentNotFound docId))
            [Only (Just _)] -> pure (Left (DocumentInTrash docId))
            [Only Nothing] -> do
                SQLite.execute
                    handle.connection
                    "UPDATE document_revisions\
                    \ SET note = ?, snapshot_label = ?\
                    \ WHERE document_id = ? AND revision = ?"
                    ( fmap toText req.note
                    , fmap toText req.snapshotLabel
                    , toText docId
                    , revisionNumberValue targetRev
                    )
                rows <- SQLite.query
                    handle.connection
                    "SELECT id, document_id, revision, parent_revision_id, title, format, content_hash, created_at,\
                    \ note, snapshot_label, added_lines, removed_lines\
                    \ FROM document_revisions\
                    \ WHERE document_id = ? AND revision = ?"
                    (toText docId, revisionNumberValue targetRev)
                    :: IO [RevisionSummaryRow]
                pure $ case rows of
                    []    -> Left (RevisionNotFound docId targetRev)
                    [row] -> decodeRevisionSummaryRow row
                    _     -> Left (CorruptedData ("Duplicate revision " <> toText targetRev <> " for document: " <> toText docId))
            _ -> pure (Left (CorruptedData ("Duplicate primary key for document: " <> toText docId)))

-- | 所有者本人の文書について、既定コンテキスト行数 ('defaultContextLines') で
-- 任意の 2 リビジョン (@fromRev@ から @toRev@) を比較する。
compareDocumentRevisions ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> RevisionNumber
    -> RevisionNumber
    -> IO (Either StorageError RevisionCompareResponse)
compareDocumentRevisions handle ownerId docId fromRev toRev =
    compareDocumentRevisionsWithContext handle ownerId docId fromRev toRev defaultContextLines

-- | 所有者本人の文書について、指定コンテキスト行数 (@minDiffContextLines .. maxDiffContextLines@ にクランプ) で
-- 任意の 2 リビジョン (@fromRev@ から @toRev@) を同一読み取りトランザクション内で再構成し、
-- トランザクション終了後に差分比較レスポンスを生成する。
-- 高いリビジョン番号を先に再構成してそこから低いリビジョンへ続けて巻き戻すことで同一区間の二重巻き戻しを解消し、
-- さらに重い unified diff 計算を SQLite 読み取りトランザクション外で正格評価することでロック保持時間を最小化する。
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
        eSnapshots <- withReadTransaction handle.connection $ do
            eMeta <- fetchCurrentDocMetaInTx handle.connection ownerId docId
            case eMeta of
                Left err -> pure (Left err)
                Right (currentBody, currentRev) ->
                    if fromRev == toRev
                        then do
                            eSingle <- reconstructRevisionBodyInTx handle.connection docId currentBody currentRev fromRev
                            pure $ fmap (\ (summary, _) -> Left summary) eSingle
                        else do
                            let higherRev :: RevisionNumber
                                higherRev = max fromRev toRev

                                lowerRev :: RevisionNumber
                                lowerRev = min fromRev toRev
                            eHigher <- reconstructRevisionBodyInTx handle.connection docId currentBody currentRev higherRev
                            case eHigher of
                                Left err -> pure (Left err)
                                Right (higherSummary, higherBody) -> do
                                    eLower <- reconstructRevisionBodyInTx
                                        handle.connection
                                        docId
                                        higherBody
                                        higherSummary.revision
                                        lowerRev
                                    pure $ fmap
                                        ( \ (lowerSummary, lowerBody) ->
                                            if fromRev <= toRev
                                                then Right (lowerSummary, lowerBody, higherSummary, higherBody)
                                                else Right (higherSummary, higherBody, lowerSummary, lowerBody)
                                        )
                                        eLower
        case eSnapshots of
            Left err -> pure (Left err)
            Right (Left summary) ->
                pure $ Right RevisionCompareResponse
                    { documentId    = docId
                    , fromRevision  = summary
                    , toRevision    = summary
                    , titleChanged  = False
                    , formatChanged = False
                    , bodyDiff      = emptyUnifiedDiff
                    }
            Right (Right (fromSummary, fromBody, toSummary, toBody)) -> do
                -- SQLite 読み取りトランザクション解放後に unified diff を正格評価する
                bodyDiff <- evaluate (generateUnifiedDiffWithContext clampedContext (toText fromBody) (toText toBody))
                _ <- evaluate (Txt.length (toText bodyDiff))
                pure $ Right RevisionCompareResponse
                    { documentId    = docId
                    , fromRevision  = fromSummary
                    , toRevision    = toSummary
                    , titleChanged  = fromSummary.title /= toSummary.title
                    , formatChanged = fromSummary.format /= toSummary.format
                    , bodyDiff      = bodyDiff
                    }

-- | トランザクション内で指定リビジョン番号のサマリ・再構成済み本文・保存済み diff を取得・整合性検証する。
-- 初版 @r1@ の空 diff のオンデマンド展開を行わず、@targetRev == currentRev@ のときは
-- 未使用となる巨大な @snapshot_body@ の読み出し自体を省略する (M75 RF-DB-03)。
reconstructRevisionSnapshotInTx ::
       SQLite.Connection
    -> DocumentId
    -> DocumentBody
    -> RevisionNumber
    -> RevisionNumber
    -> IO (Either StorageError (RevisionSummary, DocumentBody, UnifiedDiff))
reconstructRevisionSnapshotInTx = reconstructRevisionSnapshotInTxWith True

-- | トランザクション内で指定リビジョン番号のサマリと再構成済み本文のみを取得・整合性検証する。
-- 比較・復元・カスタムコンテキスト再生成など保存済み @diff@ 列を使わない経路で、
-- 不要な @diff@ および (最新リビジョン時の) @snapshot_body@ 読み出しを省略する (M75 RF-DB-03)。
reconstructRevisionBodyInTx ::
       SQLite.Connection
    -> DocumentId
    -> DocumentBody
    -> RevisionNumber
    -> RevisionNumber
    -> IO (Either StorageError (RevisionSummary, DocumentBody))
reconstructRevisionBodyInTx conn docId currentBody currentRev targetRev = do
    eSnap <- reconstructRevisionSnapshotInTxWith False conn docId currentBody currentRev targetRev
    pure (fmap (\ (summary, body, _) -> (summary, body)) eSnap)

reconstructRevisionSnapshotInTxWith ::
       Bool
    -> SQLite.Connection
    -> DocumentId
    -> DocumentBody
    -> RevisionNumber
    -> RevisionNumber
    -> IO (Either StorageError (RevisionSummary, DocumentBody, UnifiedDiff))
reconstructRevisionSnapshotInTxWith includeStoredDiff conn docId currentBody currentRev targetRev = do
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
    rows <- SQLite.query
        conn
        selectSql
        (toText docId, revisionNumberValue targetRev)
        :: IO [RevisionDetailRow]
    case rows of
        [] ->
            pure (Left (RevisionNotFound docId targetRev))
        [row] ->
            case decodeRevisionRowBase row of
                Left err -> pure (Left err)
                Right (summary, storedDiff, mTargetSnapshot) ->
                    if targetRev > currentRev
                        then pure $ Left $ CorruptedData
                            ( "Stored revision "
                                <> toText targetRev
                                <> " exceeds document current revision "
                                <> toText currentRev
                                <> " for document: "
                                <> toText docId
                            )
                        else do
                            eReconstructedBody <-
                                if targetRev == currentRev
                                    then pure (Right currentBody)
                                    else case mTargetSnapshot of
                                        Just snapBody -> pure (Right (DocumentBody snapBody))
                                        Nothing       -> rewindWithCheckpointInTx conn docId currentBody currentRev targetRev
                            pure $ do
                                body <- eReconstructedBody
                                computedHash <- computeRevisionContentHash summary.title summary.format body
                                if computedHash /= summary.contentHash
                                    then Left $ CorruptedData
                                        ( "Reconstructed revision content hash mismatch for "
                                            <> toText docId
                                            <> "@r"
                                            <> toText targetRev
                                        )
                                    else Right (summary, body, storedDiff)
        _ ->
            pure (Left (CorruptedData ("Duplicate revision " <> toText targetRev <> " for document: " <> toText docId)))

-- | トランザクション内で指定リビジョン番号の 'RevisionDetail' を再構成・整合性検証する。
-- 初版 @r1@ で DB 上の @diff@ 列が空文字列の場合は本文から unified diff をオンデマンド生成する。
reconstructRevisionDetailInTx ::
       SQLite.Connection
    -> DocumentId
    -> DocumentBody
    -> RevisionNumber
    -> RevisionNumber
    -> IO (Either StorageError RevisionDetail)
reconstructRevisionDetailInTx conn docId currentBody currentRev targetRev = do
    eSnap <- reconstructRevisionSnapshotInTx conn docId currentBody currentRev targetRev
    pure $ fmap toDetail eSnap
  where
    toDetail :: (RevisionSummary, DocumentBody, UnifiedDiff) -> RevisionDetail
    toDetail (summary, body, storedDiff) =
        let effectiveDiff :: UnifiedDiff
            effectiveDiff
                | summary.revision == initialRevisionNumber
                    && Txt.null (toText storedDiff)
                    && not (Txt.null (toText body)) =
                    generateUnifiedDiff "" (toText body)
                | otherwise =
                    storedDiff
        in  RevisionDetail
                { id               = summary.id
                , documentId       = summary.documentId
                , revision         = summary.revision
                , parentRevisionId = summary.parentRevisionId
                , title            = summary.title
                , body             = body
                , format           = summary.format
                , diff             = effectiveDiff
                , contentHash      = summary.contentHash
                , createdAt        = summary.createdAt
                , note             = summary.note
                , snapshotLabel    = summary.snapshotLabel
                , addedLines       = summary.addedLines
                , removedLines     = summary.removedLines
                }

-- | 対象リビジョン以上の最近傍チェックポイント (@snapshot_body IS NOT NULL@) が存在すれば
-- そこから巻き戻し、なければ現行版から巻き戻すことで再構成コストを O(checkpointInterval) に抑える。
rewindWithCheckpointInTx ::
       SQLite.Connection
    -> DocumentId
    -> DocumentBody
    -> RevisionNumber
    -> RevisionNumber
    -> IO (Either StorageError DocumentBody)
rewindWithCheckpointInTx conn docId currentBody currentRev targetRev = do
    cpRows <- SQLite.query
        conn
        "SELECT revision, snapshot_body\
        \ FROM document_revisions\
        \ WHERE document_id = ? AND revision >= ? AND revision < ? AND snapshot_body IS NOT NULL\
        \ ORDER BY revision ASC\
        \ LIMIT 1"
        (toText docId, revisionNumberValue targetRev, revisionNumberValue currentRev)
        :: IO [(Int, Text)]
    case cpRows of
        [(rawCpRev, cpBody)] ->
            case mapValidationToCorrupted "checkpoint revision" (mkRevisionNumber rawCpRev) of
                Left err -> pure (Left err)
                Right cpRev
                    | cpRev == targetRev -> pure (Right (DocumentBody cpBody))
                    | otherwise          -> rewindBodyToRevisionInTx conn docId (DocumentBody cpBody) cpRev targetRev
        _ ->
            rewindBodyToRevisionInTx conn docId currentBody currentRev targetRev

generateRevisionId :: IO (Either StorageError RevisionId)
generateRevisionId =
    first
        (\ err -> CorruptedData ("Generated invalid revision UUID: " <> toText err))
        . mkRevisionId
        . UUID.toText
        <$> UUID4.nextRandom

documentOwnedByInTx :: SQLite.Connection -> UserId -> DocumentId -> IO Bool
documentOwnedByInTx conn ownerId docId = do
    rows <- SQLite.query
        conn
        "SELECT 1 FROM documents WHERE id = ? AND owner_id = ? LIMIT 1"
        (toText docId, toText ownerId)
        :: IO [Only Int]
    pure (not (null rows))

fetchCurrentDocMetaInTx ::
       SQLite.Connection
    -> UserId
    -> DocumentId
    -> IO (Either StorageError (DocumentBody, RevisionNumber))
fetchCurrentDocMetaInTx conn ownerId docId = do
    rows <- SQLite.query
        conn
        "SELECT body, revision FROM documents WHERE id = ? AND owner_id = ?"
        (toText docId, toText ownerId)
        :: IO [CurrentDocMetaRow]
    pure $ case rows of
        [] ->
            Left (DocumentNotFound docId)
        [(rawBody, rawRev)] -> do
            rev <- mapValidationToCorrupted "revision" (mkRevisionNumber rawRev)
            Right (DocumentBody rawBody, rev)
        _ ->
            Left (CorruptedData ("Duplicate primary key for document: " <> toText docId))

fetchRevisionIdInTx ::
       SQLite.Connection
    -> DocumentId
    -> RevisionNumber
    -> IO (Either StorageError RevisionId)
fetchRevisionIdInTx conn docId rev = do
    rows <- SQLite.query
        conn
        "SELECT id FROM document_revisions WHERE document_id = ? AND revision = ?"
        (toText docId, revisionNumberValue rev)
        :: IO [Only Text]
    pure $ case rows of
        [Only rawRevId] ->
            mapValidationToCorrupted "revision_id" (mkRevisionId rawRevId)
        [] ->
            Left (CorruptedData ("Missing parent revision " <> toText rev <> " for document: " <> toText docId))
        _ ->
            Left (CorruptedData ("Duplicate revision " <> toText rev <> " for document: " <> toText docId))

newtype RewindAbort = RewindAbort StorageError
    deriving (Show)

instance Exception RewindAbort

data RewindFoldState = RewindFoldState
    { expectedRev :: !Int
    , accBody     :: !Text
    , accBytes    :: !Int64
    }

rewindBodyToRevisionInTx ::
       SQLite.Connection
    -> DocumentId
    -> DocumentBody
    -> RevisionNumber
    -> RevisionNumber
    -> IO (Either StorageError DocumentBody)
rewindBodyToRevisionInTx conn docId currentBody currentRev targetRev
    | targetRev >= currentRev =
        pure $ Left $ CorruptedData
            ( "Invalid rewind range for "
                <> toText docId
                <> ": target r"
                <> toText targetRev
                <> " is not older than current r"
                <> toText currentRev
            )
    | otherwise = do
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

            -- 単一の範囲クエリ (BETWEEN ... ORDER BY revision DESC) を SQLite.fold で 1 行ずつ
            -- ストリーミング逆適用する。累積差分上限超過・破損検知時は RewindAbort で即座に
            -- カーソルをクローズ中断し、余分な行読み込みと OOM を防ぐ (M75 RF-DB-03)。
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
    stepRow :: RewindFoldState -> (Int, Int64, Maybe Text) -> IO RewindFoldState
    stepRow !st (rowRev, diffBytes, mRawDiff)
        | rowRev > st.expectedRev =
            throwIO $ RewindAbort $ CorruptedData
                ("Duplicate revision r" <> Txt.pack (show rowRev) <> " for document: " <> toText docId)
        | rowRev < st.expectedRev =
            throwIO $ RewindAbort $ CorruptedData
                ( "Missing revision in diff chain for "
                    <> toText docId
                    <> ": expected r"
                    <> Txt.pack (show st.expectedRev)
                )
        | otherwise =
            let !nextAccBytes = st.accBytes + diffBytes
            in  case mRawDiff of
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
                                            <> Txt.pack (show rowRev)
                                            <> ": "
                                            <> toText diffErr
                                        )
                                Right !prevBody ->
                                    pure RewindFoldState
                                        { expectedRev = st.expectedRev - 1
                                        , accBody     = prevBody
                                        , accBytes    = nextAccBytes
                                        }

decodeRevisionSummaryRow :: RevisionSummaryRow -> Either StorageError RevisionSummary
decodeRevisionSummaryRow ((rawId, rawDocId, rawRev, mRawParentId, rawTitle, rawFormat, rawHash, rawCreatedAt) SQLite.:. (mRawNote, mRawLabel, rawAdded, rawRemoved)) = do
    revId     <- mapValidationToCorrupted "revision_id" (mkRevisionId rawId)
    docId     <- mapValidationToCorrupted "document_id" (mkDocumentId rawDocId)
    rev       <- mapValidationToCorrupted "revision" (mkRevisionNumber rawRev)
    mParentId <- traverse (mapValidationToCorrupted "parent_revision_id" . mkRevisionId) mRawParentId
    title     <- mapValidationToCorrupted "title" (mkDocumentTitle rawTitle)
    format    <- mapValidationToCorrupted "format" (parseDocumentFormat rawFormat)
    hashVal   <- mapValidationToCorrupted "content_hash" (mkContentHash rawHash)
    createdAt <- parseSqliteUtcTime rawCreatedAt
    mNote     <- traverse (mapValidationToCorrupted "note" . mkRevisionNote) mRawNote
    mLabel    <- traverse (mapValidationToCorrupted "snapshot_label" . mkSnapshotLabel) mRawLabel
    if rawAdded < 0 || rawRemoved < 0
        then Left (CorruptedData "Negative added_lines or removed_lines in document_revisions")
        else Right RevisionSummary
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
            , addedLines       = rawAdded
            , removedLines     = rawRemoved
            }

decodeRevisionRowBase :: RevisionDetailRow -> Either StorageError (RevisionSummary, UnifiedDiff, Maybe Text)
decodeRevisionRowBase ((rawId, rawDocId, rawRev, mRawParentId, rawTitle, rawFormat, rawHash, rawCreatedAt) SQLite.:. (rawDiff, mSnapshotBody, mRawNote, mRawLabel, rawAdded, rawRemoved)) = do
    summary <- decodeRevisionSummaryRow
        ((rawId, rawDocId, rawRev, mRawParentId, rawTitle, rawFormat, rawHash, rawCreatedAt) SQLite.:. (mRawNote, mRawLabel, rawAdded, rawRemoved))
    Right (summary, UnifiedDiff rawDiff, mSnapshotBody)
