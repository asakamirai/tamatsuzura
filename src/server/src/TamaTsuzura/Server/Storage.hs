{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage
    ( -- * ストレージハンドルとライフサイクル
      StorageHandle
    , StorageRunner(..)
    , runStorageWith
    , withStorage
    , withRequestStorage
    , checkStorageHealth
    , inspectStoragePragmas
    , backupDatabase
      -- * 文書 CRUD (所有者分離)
    , createDocument
    , createDocumentWith
    , createDocumentWithIdempotency
    , createDocumentWithKey
    , getDocument
    , listDocuments
    , updateDocument
    , updateDocumentAt
    , setDocumentPinned
      -- * 論理削除 (ゴミ箱)・復元・完全削除 (所有者分離)
    , softDeleteDocument
    , softDeleteDocumentAt
    , restoreDocument
    , permanentDeleteDocument
    , purgeTrashedDocuments
    , purgeTrashedDocumentsAt
      -- * 整理メタデータ一覧 (所有者分離)
    , listTags
    , listFolders
      -- * リビジョン履歴取得・復元 (所有者分離)
    , listDocumentRevisions
    , getDocumentRevision
    , compareDocumentRevisions
    , compareDocumentRevisionsWithContext
    , restoreDocumentRevision
    , restoreDocumentRevisionAt
      -- re-export
    , StorageTarget(..)
    , JournalMode(..)
    , defaultJournalMode
    , journalModeToSql
    , parseJournalMode
    , BusyTimeoutMs
    , maxBusyTimeoutMs
    , mkBusyTimeoutMs
    , defaultBusyTimeoutMs
    , busyTimeoutMsValue
    , UserStorageQuotas(..)
    , defaultUserStorageQuotas
    , minDocumentsPerUser
    , maxDocumentsPerUserLimit
    , minRevisionsPerDocument
    , maxRevisionsPerDocumentLimit
    , minUserStorageBytes
    , maxUserStorageBytesLimit
    , mkUserStorageQuotas
    , StorageConfig(..)
    , defaultStorageConfig
    , inMemoryStorageConfig
    , SqlitePragmas(..)
    , StorageError(..)
    , storageErrorToApiError
    ) where

import           Control.Exception                   (bracket, finally, mask, onException)
import           Control.Monad                       (forM_, unless)
import           Data.Int                            (Int64)
import           Data.IORef                          (atomicModifyIORef', newIORef, readIORef, writeIORef)
import           Data.Map.Strict                     (Map)
import qualified Data.Map.Strict                     as Map
import           Data.Maybe                        (fromMaybe)
import           Data.Text                         (Text)
import qualified Data.Text                         as Txt
import qualified Data.Text.Foreign                 as TxtForeign
import           Data.Time.Clock                   (UTCTime, addUTCTime, getCurrentTime)
import qualified Data.UUID                         as UUID
import qualified Data.UUID.V4                      as UUID4
import           Database.SQLite.Simple            (NamedParam(..), Only(..))
import qualified Database.SQLite.Simple            as SQLite
import qualified System.Directory.OsPath           as DirOS
import qualified System.OsPath                     as OS
import           TamaTsuzura.Common.Api
    ( CreateDocumentRequest(..)
    , DocumentListQuery(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderCountEntry(..)
    , FolderFilter(..)
    , FolderListResponse(..)
    , SearchQuery
    , TagListResponse(..)
    , UpdateDocumentRequest(..)
    , listLimitValue
    , listOffsetValue
    , validateCreateDocumentRequest
    , validateUpdateDocumentRequest
    )
import           TamaTsuzura.Common.Auth           (UserId)
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat
    , DocumentId
    , DocumentSummary(..)
    , DocumentTitle
    , RevisionNumber
    , Tag
    , TagSet
    , emptyTagSet
    , initialRevisionNumber
    , mkDocumentId
    , mkDocumentTitle
    , mkFolderPath
    , mkRevisionNumber
    , mkTag
    , mkTagSetFromTexts
    , parseDocumentFormat
    , revisionNumberValue
    , tagSetToList
    )
import           TamaTsuzura.Common.Revision         (RestoreRevisionRequest(..), RevisionSummary(..))
import           TamaTsuzura.Common.Text             (ToText(..))
import           TamaTsuzura.Server.Storage.FileMode (setOwnerOnlyDirMode, setOwnerOnlyFileMode)
import           TamaTsuzura.Server.Storage.Revision
    ( PreparedRevision(..)
    , compareDocumentRevisions
    , compareDocumentRevisionsWithContext
    , computeRevisionContentHash
    , getDocumentRevision
    , insertInitialRevisionInTx
    , insertPreparedRevisionInTx
    , listDocumentRevisions
    , prepareNextRevision
    , reconstructRevisionSnapshotInTx
    )
import           TamaTsuzura.Server.Storage.Schema
    ( StorageHandle(..)
    , asciiToLower
    , backupDatabase
    , catchSqliteErrors
    , checkStorageHealth
    , configureConnection
    , escapeLikePattern
    , formatSqliteUtcTime
    , initializeSchema
    , inspectPragmas
    , mapValidationToCorrupted
    , parseSqliteUtcTime
    , truncateToMicros
    , withImmediateTransaction
    , withReadTransaction
    )
import           TamaTsuzura.Server.Storage.Types
    ( BusyTimeoutMs
    , JournalMode(..)
    , SqlitePragmas(..)
    , StorageConfig(..)
    , StorageError(..)
    , StorageTarget(..)
    , UserStorageQuotas(..)
    , busyTimeoutMsValue
    , defaultBusyTimeoutMs
    , defaultJournalMode
    , defaultStorageConfig
    , defaultUserStorageQuotas
    , inMemoryStorageConfig
    , journalModeToSql
    , maxBusyTimeoutMs
    , maxDocumentsPerUserLimit
    , maxRevisionsPerDocumentLimit
    , maxUserStorageBytesLimit
    , minDocumentsPerUser
    , minRevisionsPerDocument
    , minUserStorageBytes
    , mkBusyTimeoutMs
    , mkUserStorageQuotas
    , parseJournalMode
    , storageErrorToApiError
    )

type DocumentRow = (Text, Text, Text, Text, Maybe Text, Int, Int, Text, Text, Maybe Text)

type SummaryRow = (Text, Text, Text, Maybe Text, Int, Int, Text, Text, Maybe Text)

type SummaryRowWithTotal = (Text, Text, Text, Maybe Text, Int, Int, Text, Text, Maybe Text, Int)

type UpdateTargetRow = (Text, Text, Text, Int, Int, Text, Text, Maybe Text)

-- | 設定に従って SQLite 接続を開き、PRAGMA 設定およびスキーマ初期化を行った上で
-- アクションを実行し、終了時に必ず接続を閉じる。
-- CGI の 1 リクエスト 1 プロセスモデルと Warp 常駐モデルの双方でリクエスト単位に呼び出す前提で設計されており、
-- 初期化済みデータベースに対する読み取り操作では書き込みロックを取得しない。
withStorage ::
       StorageConfig
    -> (StorageHandle -> IO (Either StorageError a))
    -> IO (Either StorageError a)
withStorage cfg action = catchSqliteErrors $ do
    (dbTargetStr, existedBefore) <- prepareTargetPath cfg.target
    bracket (SQLite.open dbTargetStr) SQLite.close $ \ conn -> do
        unless existedBefore (setOwnerOnlyFileMode dbTargetStr)
        eConfigured <- configureConnection cfg conn
        case eConfigured of
            Left err -> pure (Left err)
            Right () -> do
                eInitialized <- initializeSchema conn
                case eInitialized of
                    Left err -> pure (Left err)
                    Right () -> action StorageHandle
                        { connection = conn
                        , quotas     = cfg.quotas
                        }

-- | 1 HTTP リクエスト内で単一の SQLite 接続 ('StorageHandle') を遅延初期化・再利用するためのランナー。
-- 初回 DB アクセス時のみ接続・PRAGMA 適用・スキーマ確認を行い、同一リクエスト内の後続認証・ハンドラ・
-- スライディングセッション延長で接続を共有する。DB 非参照リクエストでは接続を開かない。
newtype StorageRunner = StorageRunner
    { runWithStorage :: forall a. (StorageHandle -> IO (Either StorageError a)) -> IO (Either StorageError a)
      -- ^ 1 リクエスト内で共有される遅延オープン済み 'StorageHandle' を用いて操作を実行する
    }

-- | 'StorageRunner' 経由で SQLite ストレージ操作を実行する。
-- 高ランクフィールドに対する 'OverloadedRecordDot' 制約を回避するためのヘルパ。
runStorageWith ::
       StorageRunner
    -> (StorageHandle -> IO (Either StorageError a))
    -> IO (Either StorageError a)
runStorageWith (StorageRunner fn) = fn

-- | 1 HTTP リクエストのスコープで 'StorageRunner' を提供し、リクエスト終了時 (正常・例外問わず) に
-- 遅延オープンされた SQLite 接続があれば確実に閉じる。
withRequestStorage :: StorageConfig -> (StorageRunner -> IO b) -> IO b
withRequestStorage cfg body = do
    handleRef <- newIORef (Nothing :: Maybe StorageHandle)
    let closeIfOpen :: IO ()
        closeIfOpen = do
            mHandle <- atomicModifyIORef' handleRef (Nothing,)
            case mHandle of
                Nothing     -> pure ()
                Just handle -> SQLite.close handle.connection

        initConn :: SQLite.Connection -> IO (Either StorageError StorageHandle)
        initConn conn = do
            eConfigured <- configureConnection cfg conn
            case eConfigured of
                Left err -> pure (Left err)
                Right () -> do
                    eInitialized <- initializeSchema conn
                    case eInitialized of
                        Left err -> pure (Left err)
                        Right () -> pure $ Right StorageHandle
                            { connection = conn
                            , quotas     = cfg.quotas
                            }

        openAndCache :: IO (Either StorageError StorageHandle)
        openAndCache = catchSqliteErrors $ mask $ \ restore -> do
            (dbTargetStr, existedBefore) <- restore (prepareTargetPath cfg.target)
            conn <- SQLite.open dbTargetStr
            unless existedBefore $
                restore (setOwnerOnlyFileMode dbTargetStr) `onException` SQLite.close conn
            eRes <- restore (initConn conn) `onException` SQLite.close conn
            case eRes of
                Left err -> do
                    SQLite.close conn
                    pure (Left err)
                Right handle -> do
                    writeIORef handleRef (Just handle)
                    pure (Right handle)

        runner :: StorageRunner
        runner = StorageRunner $ \ action -> do
            mExisting <- readIORef handleRef
            case mExisting of
                Just handle -> action handle
                Nothing -> do
                    eOpened <- openAndCache
                    case eOpened of
                        Left err     -> pure (Left err)
                        Right handle -> action handle
    body runner `finally` closeIfOpen

-- | 接続中の SQLite における主要 PRAGMA 設定値を取得する。
inspectStoragePragmas :: StorageHandle -> IO (Either StorageError SqlitePragmas)
inspectStoragePragmas handle = inspectPragmas handle.connection

-- | 指定日数以上ゴミ箱にある文書を全ユーザー横断で完全削除する (管理 CLI 向け)。
-- @olderThanDays <= 0@ の場合は現在ゴミ箱にある全文書を削除する。
purgeTrashedDocuments :: StorageHandle -> Int -> IO (Either StorageError Int)
purgeTrashedDocuments handle olderThanDays = do
    now <- getCurrentTime
    purgeTrashedDocumentsAt handle olderThanDays now

-- | 明示的な現在時刻基準で、指定日数以上ゴミ箱にある文書を完全削除する (決定論テスト向け)。
purgeTrashedDocumentsAt :: StorageHandle -> Int -> UTCTime -> IO (Either StorageError Int)
purgeTrashedDocumentsAt handle olderThanDays now =
    let clampedDays :: Int
        clampedDays = max 0 olderThanDays

        cutoff :: UTCTime
        cutoff = truncateToMicros (addUTCTime (negate (fromIntegral clampedDays * 86400)) now)
    in  catchSqliteErrors $
            withImmediateTransaction handle.connection $ do
                if clampedDays == 0
                    then SQLite.execute_ handle.connection "DELETE FROM documents WHERE deleted_at IS NOT NULL"
                    else SQLite.execute
                        handle.connection
                        "DELETE FROM documents WHERE deleted_at IS NOT NULL AND deleted_at <= ?"
                        (Only (formatSqliteUtcTime cutoff))
                Right <$> SQLite.changes handle.connection

-- | 新しい UUIDv4 の 'DocumentId' と現在の UTC 時刻を用いて指定ユーザー所有の文書を新規作成する。
createDocument ::
       StorageHandle
    -> UserId
    -> CreateDocumentRequest
    -> IO (Either StorageError Document)
createDocument handle ownerId = createDocumentWithIdempotency handle ownerId Nothing

-- | 任意の冪等キー (@Idempotency-Key@) を用いて指定ユーザー所有の文書を新規作成する。
-- 同一所有者かつ同一冪等キーの文書がすでに存在する場合は重複作成を行わず既存文書を返却する。
createDocumentWithIdempotency ::
       StorageHandle
    -> UserId
    -> Maybe Text
    -> CreateDocumentRequest
    -> IO (Either StorageError Document)
createDocumentWithIdempotency handle ownerId mClientReqId req = do
    rawUuid <- UUID4.nextRandom
    now <- getCurrentTime
    case mkDocumentId (UUID.toText rawUuid) of
        Left err    -> pure (Left (StorageValidationError err))
        Right docId -> createDocumentWithKey handle ownerId docId now mClientReqId req

-- | 明示的に指定した所有者 'UserId'・'DocumentId'・作成日時を用いて文書を新規作成する。
-- 所有者が存在しない場合は外部キーエラーではなく 'UserNotFound' を返し、
-- 決定的な単体テストや将来のインポート・マイグレーション用途を想定する。
createDocumentWith ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> UTCTime
    -> CreateDocumentRequest
    -> IO (Either StorageError Document)
createDocumentWith handle ownerId docId now =
    createDocumentWithKey handle ownerId docId now Nothing

-- | 明示的に指定した 'DocumentId'・作成日時・任意冪等キーを用いて文書を新規作成する。
createDocumentWithKey ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> UTCTime
    -> Maybe Text
    -> CreateDocumentRequest
    -> IO (Either StorageError Document)
createDocumentWithKey handle ownerId docId now mClientReqId req =
    case validateCreateDocumentRequest req of
        Left err -> pure (Left (StorageValidationError err))
        Right validatedReq ->
            catchSqliteErrors $
                withImmediateTransaction handle.connection $ do
                    ownerPresent <- ownerExists handle.connection ownerId
                    if not ownerPresent
                        then pure (Left (UserNotFound ownerId))
                        else do
                            mExistingByKey <- case mClientReqId of
                                Nothing -> pure (Right Nothing)
                                Just reqKey -> do
                                    keyRows <- SQLite.query
                                        handle.connection
                                        "SELECT id FROM documents WHERE owner_id = ? AND client_request_id = ?"
                                        (toText ownerId, reqKey)
                                        :: IO [Only Text]
                                    case keyRows of
                                        [] -> pure (Right Nothing)
                                        [Only existingRawId] ->
                                            case mapValidationToCorrupted "id" (mkDocumentId existingRawId) of
                                                Left err        -> pure (Left err)
                                                Right existingId ->
                                                    fmap Just <$> fetchDocumentInTx handle.connection ownerId existingId
                                        _ ->
                                            pure (Left (CorruptedData ("Duplicate client_request_id for owner: " <> toText ownerId)))
                            case mExistingByKey of
                                Left err -> pure (Left err)
                                Right (Just existingDoc) -> pure (Right existingDoc)
                                Right Nothing -> do
                                    exists <- documentExists handle.connection docId
                                    if exists
                                        then pure (Left (DocumentIdAlreadyExists docId))
                                        else do
                                            let initialAddedBytes :: Int64
                                                initialAddedBytes =
                                                    utf8ByteLen (toText validatedReq.title) * 2
                                                        + utf8ByteLen (toText validatedReq.body)
                                            eQuota <- checkCreateQuotaInTx handle.connection handle.quotas ownerId initialAddedBytes
                                            case eQuota of
                                                Left quotaErr -> pure (Left quotaErr)
                                                Right () -> do
                                                    let timestamp :: UTCTime
                                                        timestamp = truncateToMicros now

                                                        timestampText :: Text
                                                        timestampText = formatSqliteUtcTime timestamp

                                                        newDoc :: Document
                                                        newDoc = Document
                                                            { id        = docId
                                                            , title     = validatedReq.title
                                                            , body      = validatedReq.body
                                                            , format    = validatedReq.format
                                                            , folder    = validatedReq.folder
                                                            , tags      = validatedReq.tags
                                                            , isPinned  = validatedReq.isPinned
                                                            , revision  = initialRevisionNumber
                                                            , createdAt = timestamp
                                                            , updatedAt = timestamp
                                                            , deletedAt = Nothing
                                                            }
                                                    SQLite.execute
                                                        handle.connection
                                                        "INSERT INTO documents\
                                                        \ (id, owner_id, title, body, format, folder, is_pinned, revision, created_at, updated_at, deleted_at, client_request_id)\
                                                        \ VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, ?)"
                                                        ( ( toText newDoc.id
                                                          , toText ownerId
                                                          , toText newDoc.title
                                                          , toText newDoc.body
                                                          , toText newDoc.format
                                                          , fmap toText newDoc.folder
                                                          )
                                                        SQLite.:.
                                                          ( encodePinnedFlag newDoc.isPinned
                                                          , revisionNumberValue newDoc.revision
                                                          , timestampText
                                                          , timestampText
                                                          , mClientReqId
                                                          )
                                                        )
                                                    insertDocumentTags handle.connection docId newDoc.tags
                                                    eRev <- insertInitialRevisionInTx
                                                        handle.connection
                                                        docId
                                                        newDoc.title
                                                        newDoc.format
                                                        newDoc.body
                                                        timestamp
                                                    pure (newDoc <$ eRev)

-- | 指定ユーザーが所有する文書 (本文・タグ含む) を ID で取得する。
-- 他ユーザーの文書 ID を指定した場合は存在有無を秘匿するため 'DocumentNotFound' を返す。
-- ゴミ箱内の文書も復元・完全削除前のプレビュー用途として取得可能とする。
getDocument ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> IO (Either StorageError Document)
getDocument handle ownerId docId =
    catchSqliteErrors $
        withReadTransaction handle.connection $
            fetchDocumentInTx handle.connection ownerId docId

-- | 指定ユーザーが所有する文書を対象に、フィルタ・検索・ページネーション条件に従って
-- 文書サマリ一覧と総一致件数を取得する。
-- 一覧取得時は本文列 (@body@) を読み込まず、タグは対象文書分を 1 クエリで一括取得して N+1 を回避する。
-- 検索条件 (@q@) は SQLite 標準の @lower()@ / @LIKE@ に準拠した ASCII 大文字小文字無視＋部分一致を行う。
listDocuments ::
       StorageHandle
    -> UserId
    -> DocumentListQuery
    -> IO (Either StorageError DocumentListResponse)
listDocuments handle ownerId query =
    catchSqliteErrors $
        withReadTransaction handle.connection $ do
            let (whereSql, filterParams) = buildListFilter ownerId query
                selectSql :: SQLite.Query
                selectSql = SQLite.Query
                    ( "SELECT d.id, d.title, d.format, d.folder, d.is_pinned, d.revision, d.created_at, d.updated_at, d.deleted_at, COUNT(*) OVER ()\
                      \ FROM documents d"
                        <> whereSql
                        <> orderByClause query.sort
                        <> " LIMIT :limit OFFSET :offset"
                    )

                selectParams :: [NamedParam]
                selectParams =
                    filterParams
                        <> [ ":limit"  := listLimitValue query.limit
                           , ":offset" := listOffsetValue query.offset
                           ]
            summaryRowsWithTotal <- SQLite.queryNamed handle.connection selectSql selectParams :: IO [SummaryRowWithTotal]
            eTotalCount <- case summaryRowsWithTotal of
                ((_, _, _, _, _, _, _, _, _, totalCnt) : _) ->
                    pure (Right totalCnt)
                []
                    | listOffsetValue query.offset == 0 ->
                        pure (Right 0)
                    | otherwise -> do
                        let countSql :: SQLite.Query
                            countSql = SQLite.Query ("SELECT COUNT(*) FROM documents d" <> whereSql)
                        countRows <- SQLite.queryNamed handle.connection countSql filterParams :: IO [Only Int]
                        pure $ case countRows of
                            [Only totalCnt] -> Right totalCnt
                            _               -> Left (CorruptedData "Unexpected row count from SELECT COUNT(*)")
            case eTotalCount of
                Left err -> pure (Left err)
                Right totalCount ->
                    let summaryRows :: [SummaryRow]
                        summaryRows = map dropTotal summaryRowsWithTotal
                    in  case traverse decodeSummaryBase summaryRows of
                            Left err -> pure (Left err)
                            Right baseSummaries -> do
                                let docIds :: [DocumentId]
                                    docIds = map (\ s -> s.id) baseSummaries
                                eTagMap <- fetchTagsByDocumentIds handle.connection docIds
                                pure $ case eTagMap of
                                    Left err -> Left err
                                    Right tagMap ->
                                        let summaries :: [DocumentSummary]
                                            summaries = map (attachTags tagMap) baseSummaries
                                        in  Right DocumentListResponse
                                                { documents = summaries
                                                , total     = totalCount
                                                }
  where
    dropTotal :: SummaryRowWithTotal -> SummaryRow
    dropTotal (a, b, c, d, p, e, f, g, h, _) = (a, b, c, d, p, e, f, g, h)

    orderByClause :: DocumentSortOrder -> Text
    orderByClause SortUpdatedDesc = " ORDER BY d.is_pinned DESC, d.updated_at DESC, d.id ASC"
    orderByClause SortUpdatedAsc  = " ORDER BY d.is_pinned DESC, d.updated_at ASC, d.id ASC"
    orderByClause SortCreatedDesc = " ORDER BY d.is_pinned DESC, d.created_at DESC, d.id ASC"
    orderByClause SortCreatedAsc  = " ORDER BY d.is_pinned DESC, d.created_at ASC, d.id ASC"
    orderByClause SortTitleAsc    = " ORDER BY d.is_pinned DESC, lower(d.title) ASC, d.updated_at DESC, d.id ASC"
    orderByClause SortTitleDesc   = " ORDER BY d.is_pinned DESC, lower(d.title) DESC, d.updated_at DESC, d.id ASC"

    attachTags :: Map DocumentId TagSet -> DocumentSummary -> DocumentSummary
    attachTags tagMap summary = DocumentSummary
        { id        = summary.id
        , title     = summary.title
        , format    = summary.format
        , folder    = summary.folder
        , tags      = fromMaybe emptyTagSet (Map.lookup summary.id tagMap)
        , isPinned  = summary.isPinned
        , revision  = summary.revision
        , createdAt = summary.createdAt
        , updatedAt = summary.updatedAt
        , deletedAt = summary.deletedAt
        }

-- | 現在の UTC 時刻を用いて指定ユーザー所有の稼働中文書の内容・メタデータを全体置換する。
updateDocument ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> UpdateDocumentRequest
    -> IO (Either StorageError Document)
updateDocument handle ownerId docId req = do
    now <- getCurrentTime
    updateDocumentAt handle ownerId docId now req

-- | 明示的に指定した更新日時を用いて指定ユーザー所有の稼働中文書の内容・メタデータを全体置換する。
-- 他ユーザーの文書は 'DocumentNotFound' (HTTP 404)、本人所有かつゴミ箱内の文書は 'DocumentInTrash' (HTTP 409)、
-- @base_revision@ 不一致時は 'RevisionConflict' (HTTP 409) とする。
-- タイトル・フォーマット・本文のいずれかが変化した場合のみ新リビジョンを追記し、
-- 整理メタデータ (@folder@ / @tags@ / 任意の @is_pinned@) のみの変更時はリビジョン番号を据え置く。
-- @is_pinned@ が 'Nothing' の場合はトランザクション内の最新 DB 値を維持し、並行ピン留めトグルの上書きを防ぐ。
-- SQLite 書き込みロック保持時間を最小化するため、unified diff および SHA-256 ハッシュ計算は
-- 書き込みトランザクション外で事前実行し、@BEGIN IMMEDIATE@ 内でリビジョン一致を楽観検証する。
updateDocumentAt ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> UTCTime
    -> UpdateDocumentRequest
    -> IO (Either StorageError Document)
updateDocumentAt handle ownerId docId now req =
    case validateUpdateDocumentRequest req of
        Left err -> pure (Left (StorageValidationError err))
        Right validatedReq ->
            catchSqliteErrors (attemptUpdate (3 :: Int) validatedReq)
  where
    attemptUpdate :: Int -> UpdateDocumentRequest -> IO (Either StorageError Document)
    attemptUpdate !retriesLeft validatedReq = do
        eSnap <- withReadTransaction handle.connection readTargetRow
        case eSnap of
            Left err -> pure (Left err)
            Right (currentTitle, currentBody, currentFormat, _currentPinned, currentRev, createdAt, currentUpdatedAt) ->
                case checkOptimisticLock validatedReq currentRev currentUpdatedAt of
                    Left lockErr -> pure (Left lockErr)
                    Right () -> do
                        let updatedAt :: UTCTime
                            updatedAt = truncateToMicros now

                            contentChanged :: Bool
                            contentChanged =
                                currentTitle /= validatedReq.title
                                    || currentFormat /= validatedReq.format
                                    || currentBody /= validatedReq.body
                        eMaybePrep <-
                            if contentChanged
                                then fmap Just <$> prepareNextRevision
                                    currentRev
                                    currentBody
                                    validatedReq.title
                                    validatedReq.format
                                    validatedReq.body
                                else pure (Right Nothing)
                        case eMaybePrep of
                            Left err -> pure (Left err)
                            Right mPrep -> do
                                eCommit <- withImmediateTransaction handle.connection $ do
                                    recheckRows <- SQLite.query
                                        handle.connection
                                        "SELECT revision, updated_at, deleted_at, is_pinned FROM documents WHERE id = ? AND owner_id = ?"
                                        (toText docId, toText ownerId)
                                        :: IO [(Int, Text, Maybe Text, Int)]
                                    case recheckRows of
                                        [] -> pure (Left (DocumentNotFound docId))
                                        [(_, _, Just _, _)] -> pure (Left (DocumentInTrash docId))
                                        [(rawLatestRev, rawLatestUpdatedAt, Nothing, rawLatestPinned)] ->
                                            case (,,)
                                                <$> mapValidationToCorrupted "revision" (mkRevisionNumber rawLatestRev)
                                                <*> parseSqliteUtcTime rawLatestUpdatedAt
                                                <*> decodePinnedFlag rawLatestPinned of
                                                Left err -> pure (Left err)
                                                Right (latestRev, latestUpdatedAt, latestPinned)
                                                    | latestUpdatedAt /= currentUpdatedAt
                                                    , Nothing <- validatedReq.baseRevision
                                                    , Just expectedUpdatedAt <- validatedReq.baseUpdatedAt ->
                                                        pure (Left (UpdatedAtConflict docId (truncateToMicros expectedUpdatedAt) latestUpdatedAt))
                                                    | latestRev /= currentRev ->
                                                        pure (Left (RevisionConflict docId (fromMaybe currentRev validatedReq.baseRevision) latestRev))
                                                    | latestUpdatedAt /= currentUpdatedAt
                                                    , Just expectedUpdatedAt <- validatedReq.baseUpdatedAt ->
                                                        pure (Left (UpdatedAtConflict docId (truncateToMicros expectedUpdatedAt) latestUpdatedAt))
                                                    | otherwise -> do
                                                        let docDeltaBytes :: Int64
                                                            docDeltaBytes =
                                                                (utf8ByteLen (toText validatedReq.title) + utf8ByteLen (toText validatedReq.body))
                                                                    - (utf8ByteLen (toText currentTitle) + utf8ByteLen (toText currentBody))

                                                            revAddedBytes :: Int64
                                                            revAddedBytes = maybe 0 (preparedRevisionAddedBytes validatedReq.title) mPrep

                                                            totalDeltaBytes :: Int64
                                                            totalDeltaBytes = docDeltaBytes + revAddedBytes

                                                            nextPinned :: Bool
                                                            nextPinned = fromMaybe latestPinned validatedReq.isPinned
                                                        eQuota <- checkRevisionAndStorageQuotaInTx
                                                            handle.connection
                                                            handle.quotas
                                                            ownerId
                                                            docId
                                                            contentChanged
                                                            totalDeltaBytes
                                                        case eQuota of
                                                            Left quotaErr -> pure (Left quotaErr)
                                                            Right () -> do
                                                                eNextRev <- case mPrep of
                                                                    Nothing -> pure (Right currentRev)
                                                                    Just prep -> fmap snd <$> insertPreparedRevisionInTx
                                                                        handle.connection
                                                                        docId
                                                                        currentRev
                                                                        validatedReq.title
                                                                        validatedReq.format
                                                                        updatedAt
                                                                        prep
                                                                case eNextRev of
                                                                    Left err -> pure (Left err)
                                                                    Right nextRev -> do
                                                                        let updatedDoc :: Document
                                                                            updatedDoc = Document
                                                                                { id        = docId
                                                                                , title     = validatedReq.title
                                                                                , body      = validatedReq.body
                                                                                , format    = validatedReq.format
                                                                                , folder    = validatedReq.folder
                                                                                , tags      = validatedReq.tags
                                                                                , isPinned  = nextPinned
                                                                                , revision  = nextRev
                                                                                , createdAt = createdAt
                                                                                , updatedAt = updatedAt
                                                                                , deletedAt = Nothing
                                                                                }
                                                                        SQLite.execute
                                                                            handle.connection
                                                                            "UPDATE documents\
                                                                            \ SET title = ?, body = ?, format = ?, folder = ?, is_pinned = ?, revision = ?, updated_at = ?\
                                                                            \ WHERE id = ? AND owner_id = ?"
                                                                            ( toText updatedDoc.title
                                                                            , toText updatedDoc.body
                                                                            , toText updatedDoc.format
                                                                            , fmap toText updatedDoc.folder
                                                                            , encodePinnedFlag updatedDoc.isPinned
                                                                            , revisionNumberValue updatedDoc.revision
                                                                            , formatSqliteUtcTime updatedAt
                                                                            , toText docId
                                                                            , toText ownerId
                                                                            )
                                                                        SQLite.execute
                                                                            handle.connection
                                                                            "DELETE FROM document_tags WHERE document_id = ?"
                                                                            (Only (toText docId))
                                                                        insertDocumentTags handle.connection docId updatedDoc.tags
                                                                        pure (Right updatedDoc)
                                        _ ->
                                            pure (Left (CorruptedData ("Duplicate primary key for document: " <> toText docId)))
                                case eCommit of
                                    Left RevisionConflict{}
                                        | Nothing <- validatedReq.baseRevision
                                        , Nothing <- validatedReq.baseUpdatedAt ->
                                            if retriesLeft > 1
                                                then attemptUpdate (retriesLeft - 1) validatedReq
                                                else updateDocumentLocked validatedReq
                                    other -> pure other

    checkOptimisticLock :: UpdateDocumentRequest -> RevisionNumber -> UTCTime -> Either StorageError ()
    checkOptimisticLock validatedReq currentRev currentUpdatedAt = do
        case validatedReq.baseRevision of
            Just expectedRev
                | expectedRev /= currentRev ->
                    Left (RevisionConflict docId expectedRev currentRev)
            _ -> Right ()
        case validatedReq.baseUpdatedAt of
            Just expectedUpdatedAt
                | truncateToMicros expectedUpdatedAt /= currentUpdatedAt ->
                    Left (UpdatedAtConflict docId (truncateToMicros expectedUpdatedAt) currentUpdatedAt)
            _ -> Right ()

    -- baseRevision == Nothing かつ baseUpdatedAt == Nothing で楽観リトライを使い切った場合のフォールバック (偽の 409 を防ぐ)
    updateDocumentLocked :: UpdateDocumentRequest -> IO (Either StorageError Document)
    updateDocumentLocked validatedReq =
        withImmediateTransaction handle.connection $ do
            eTarget <- readTargetRow
            case eTarget of
                Left err -> pure (Left err)
                Right (currentTitle, currentBody, currentFormat, currentPinned, currentRev, createdAt, _currentUpdatedAt) -> do
                    let updatedAt :: UTCTime
                        updatedAt = truncateToMicros now

                        nextPinned :: Bool
                        nextPinned = fromMaybe currentPinned validatedReq.isPinned

                        contentChanged :: Bool
                        contentChanged =
                            currentTitle /= validatedReq.title
                                || currentFormat /= validatedReq.format
                                || currentBody /= validatedReq.body
                    eMaybePrep <-
                        if contentChanged
                            then fmap Just <$> prepareNextRevision
                                currentRev
                                currentBody
                                validatedReq.title
                                validatedReq.format
                                validatedReq.body
                            else pure (Right Nothing)
                    case eMaybePrep of
                        Left err -> pure (Left err)
                        Right mPrep -> do
                            let docDeltaBytes :: Int64
                                docDeltaBytes =
                                    (utf8ByteLen (toText validatedReq.title) + utf8ByteLen (toText validatedReq.body))
                                        - (utf8ByteLen (toText currentTitle) + utf8ByteLen (toText currentBody))

                                revAddedBytes :: Int64
                                revAddedBytes = maybe 0 (preparedRevisionAddedBytes validatedReq.title) mPrep
                            eQuota <- checkRevisionAndStorageQuotaInTx
                                handle.connection
                                handle.quotas
                                ownerId
                                docId
                                contentChanged
                                (docDeltaBytes + revAddedBytes)
                            case eQuota of
                                Left quotaErr -> pure (Left quotaErr)
                                Right () -> do
                                    eNextRev <- case mPrep of
                                        Nothing -> pure (Right currentRev)
                                        Just prep -> fmap snd <$> insertPreparedRevisionInTx
                                            handle.connection
                                            docId
                                            currentRev
                                            validatedReq.title
                                            validatedReq.format
                                            updatedAt
                                            prep
                                    case eNextRev of
                                        Left err -> pure (Left err)
                                        Right nextRev -> do
                                            let updatedDoc :: Document
                                                updatedDoc = Document
                                                    { id        = docId
                                                    , title     = validatedReq.title
                                                    , body      = validatedReq.body
                                                    , format    = validatedReq.format
                                                    , folder    = validatedReq.folder
                                                    , tags      = validatedReq.tags
                                                    , isPinned  = nextPinned
                                                    , revision  = nextRev
                                                    , createdAt = createdAt
                                                    , updatedAt = updatedAt
                                                    , deletedAt = Nothing
                                                    }
                                            SQLite.execute
                                                handle.connection
                                                "UPDATE documents\
                                                \ SET title = ?, body = ?, format = ?, folder = ?, is_pinned = ?, revision = ?, updated_at = ?\
                                                \ WHERE id = ? AND owner_id = ?"
                                                ( toText updatedDoc.title
                                                , toText updatedDoc.body
                                                , toText updatedDoc.format
                                                , fmap toText updatedDoc.folder
                                                , encodePinnedFlag updatedDoc.isPinned
                                                , revisionNumberValue updatedDoc.revision
                                                , formatSqliteUtcTime updatedAt
                                                , toText docId
                                                , toText ownerId
                                                )
                                            SQLite.execute
                                                handle.connection
                                                "DELETE FROM document_tags WHERE document_id = ?"
                                                (Only (toText docId))
                                            insertDocumentTags handle.connection docId updatedDoc.tags
                                            pure (Right updatedDoc)

    readTargetRow :: IO (Either StorageError (DocumentTitle, DocumentBody, DocumentFormat, Bool, RevisionNumber, UTCTime, UTCTime))
    readTargetRow = do
        rows <- SQLite.query
            handle.connection
            "SELECT title, body, format, is_pinned, revision, created_at, updated_at, deleted_at\
            \ FROM documents\
            \ WHERE id = ? AND owner_id = ?"
            (toText docId, toText ownerId)
            :: IO [UpdateTargetRow]
        pure $ case rows of
            [] -> Left (DocumentNotFound docId)
            [(_, _, _, _, _, _, _, Just _)] -> Left (DocumentInTrash docId)
            [(rawTitle, rawBody, rawFormat, rawPinned, rawRev, rawCreatedAt, rawUpdatedAt, Nothing)] ->
                decodeUpdateTarget rawTitle rawBody rawFormat rawPinned rawRev rawCreatedAt rawUpdatedAt
            _ ->
                Left (CorruptedData ("Duplicate primary key for document: " <> toText docId))

    decodeUpdateTarget ::
           Text
        -> Text
        -> Text
        -> Int
        -> Int
        -> Text
        -> Text
        -> Either StorageError (DocumentTitle, DocumentBody, DocumentFormat, Bool, RevisionNumber, UTCTime, UTCTime)
    decodeUpdateTarget rawTitle rawBody rawFormat rawPinned rawRev rawCreatedAt rawUpdatedAt = do
        title     <- mapValidationToCorrupted "title" (mkDocumentTitle rawTitle)
        format    <- decodeFormat rawFormat
        pinned    <- decodePinnedFlag rawPinned
        rev       <- mapValidationToCorrupted "revision" (mkRevisionNumber rawRev)
        createdAt <- parseSqliteUtcTime rawCreatedAt
        updatedAt <- parseSqliteUtcTime rawUpdatedAt
        Right (title, DocumentBody rawBody, format, pinned, rev, createdAt, updatedAt)

-- | 指定ユーザー所有の稼働中文書のピン留め状態 (@is_pinned@) のみを軽量に更新する。
-- 他ユーザーの文書は 'DocumentNotFound' (HTTP 404)、ゴミ箱内文書は 'DocumentInTrash' (HTTP 409) を返す。
-- 本文の読み書きを行わず、@revision@ および @updated_at@ も変更しないため、
-- リビジョン履歴を汚さず、オフライン保存キューの楽観的排他制御 (@base_revision@ / @base_updated_at@) とも競合しない。
setDocumentPinned ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> Bool
    -> IO (Either StorageError DocumentSummary)
setDocumentPinned handle ownerId docId targetPinned =
    catchSqliteErrors $
        withImmediateTransaction handle.connection $ do
            rows <- SQLite.query
                handle.connection
                "SELECT id, title, format, folder, is_pinned, revision, created_at, updated_at, deleted_at\
                \ FROM documents\
                \ WHERE id = ? AND owner_id = ?"
                (toText docId, toText ownerId)
                :: IO [SummaryRow]
            case rows of
                [] -> pure (Left (DocumentNotFound docId))
                [row] -> case decodeSummaryBase row of
                    Left err -> pure (Left err)
                    Right baseSummary -> case baseSummary.deletedAt of
                        Just _ -> pure (Left (DocumentInTrash docId))
                        Nothing -> do
                            unless (baseSummary.isPinned == targetPinned) $
                                SQLite.execute
                                    handle.connection
                                    "UPDATE documents SET is_pinned = ? WHERE id = ? AND owner_id = ?"
                                    (encodePinnedFlag targetPinned, toText docId, toText ownerId)
                            eTagMap <- fetchTagsByDocumentIds handle.connection [docId]
                            pure $ case eTagMap of
                                Left err -> Left err
                                Right tagMap -> Right DocumentSummary
                                    { id        = baseSummary.id
                                    , title     = baseSummary.title
                                    , format    = baseSummary.format
                                    , folder    = baseSummary.folder
                                    , tags      = fromMaybe emptyTagSet (Map.lookup docId tagMap)
                                    , isPinned  = targetPinned
                                    , revision  = baseSummary.revision
                                    , createdAt = baseSummary.createdAt
                                    , updatedAt = baseSummary.updatedAt
                                    , deletedAt = Nothing
                                    }
                _ -> pure (Left (CorruptedData ("Duplicate primary key for document: " <> toText docId)))

-- | 現在の UTC 時刻を用いて指定ユーザー所有の文書を論理削除 (ゴミ箱へ移動) する。
softDeleteDocument ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> IO (Either StorageError Document)
softDeleteDocument handle ownerId docId = do
    now <- getCurrentTime
    softDeleteDocumentAt handle ownerId docId now

-- | 明示的に指定した削除日時を用いて指定ユーザー所有の文書を論理削除 (ゴミ箱へ移動) する。
-- 冪等性を保証し、既にゴミ箱内の文書については既存の @deleted_at@ を保持して返却する。
-- 復元時の並び順・最終編集日時を維持するため、@updated_at@ は変更しない。
-- ゴミ箱移動時にピン留め状態 (@is_pinned@) は自動的に @0@ (解除) へリセットされる。
softDeleteDocumentAt ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> UTCTime
    -> IO (Either StorageError Document)
softDeleteDocumentAt handle ownerId docId now =
    catchSqliteErrors $
        withImmediateTransaction handle.connection $ do
            eDoc <- fetchDocumentInTx handle.connection ownerId docId
            case eDoc of
                Left err -> pure (Left err)
                Right doc -> case doc.deletedAt of
                    Just _ -> pure (Right doc)
                    Nothing -> do
                        let deletedAt :: UTCTime
                            deletedAt = truncateToMicros now
                        SQLite.execute
                            handle.connection
                            "UPDATE documents SET deleted_at = ?, is_pinned = 0 WHERE id = ? AND owner_id = ?"
                            (formatSqliteUtcTime deletedAt, toText docId, toText ownerId)
                        pure (Right (setDocumentTrashed deletedAt doc))

-- | 指定ユーザー所有のゴミ箱内文書を稼働状態へ復元する (@deleted_at = NULL@)。
-- 冪等性を保証し、既に稼働中の文書についてはそのまま返却する。@updated_at@ は変更しない。
restoreDocument ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> IO (Either StorageError Document)
restoreDocument handle ownerId docId =
    catchSqliteErrors $
        withImmediateTransaction handle.connection $ do
            eDoc <- fetchDocumentInTx handle.connection ownerId docId
            case eDoc of
                Left err -> pure (Left err)
                Right doc -> case doc.deletedAt of
                    Nothing -> pure (Right doc)
                    Just _ -> do
                        SQLite.execute
                            handle.connection
                            "UPDATE documents SET deleted_at = NULL WHERE id = ? AND owner_id = ?"
                            (toText docId, toText ownerId)
                        pure (Right (setDocumentDeletedAt Nothing doc))

-- | 指定ユーザー所有のゴミ箱内文書をストレージから完全削除する。
-- 他ユーザーの文書は 'DocumentNotFound' (HTTP 404)、本人所有かつ稼働中の文書は誤削除防止のため
-- 'DocumentNotTrashed' (HTTP 409) として拒否する。
-- 関連タグ行およびリビジョン履歴行は外部キーの @ON DELETE CASCADE@ により同時に削除される。
permanentDeleteDocument ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> IO (Either StorageError ())
permanentDeleteDocument handle ownerId docId =
    catchSqliteErrors $
        withImmediateTransaction handle.connection $ do
            rows <- SQLite.query
                handle.connection
                "SELECT deleted_at FROM documents WHERE id = ? AND owner_id = ?"
                (toText docId, toText ownerId)
                :: IO [Only (Maybe Text)]
            case rows of
                []             -> pure (Left (DocumentNotFound docId))
                [Only Nothing] -> pure (Left (DocumentNotTrashed docId))
                [Only Just{}]  -> do
                    SQLite.execute
                        handle.connection
                        "DELETE FROM documents WHERE id = ? AND owner_id = ?"
                        (toText docId, toText ownerId)
                    pure (Right ())
                _              -> pure (Left (CorruptedData ("Duplicate primary key for document: " <> toText docId)))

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
-- タイトル・フォーマット・本文のみを復元し、整理メタデータ (@folder@ / @tags@) は現行値を維持する。
-- 履歴は追記型であるため、内容が変化する場合は新リビジョン (@current + 1@) を追記し、
-- 対象リビジョンと現行内容の 'ContentHash' が一致する場合は重複リビジョンを作らず現行文書を返す。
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
    catchSqliteErrors (attemptRestore (3 :: Int))
  where
    attemptRestore :: Int -> IO (Either StorageError Document)
    attemptRestore !retriesLeft = do
        eRead <- withReadTransaction handle.connection $ do
            eDoc <- fetchDocumentInTx handle.connection ownerId docId
            case eDoc of
                Left err -> pure (Left err)
                Right currentDoc ->
                    case currentDoc.deletedAt of
                        Just _ -> pure (Left (DocumentInTrash docId))
                        Nothing ->
                            case req.baseRevision of
                                Just expectedRev
                                    | expectedRev /= currentDoc.revision ->
                                        pure (Left (RevisionConflict docId expectedRev currentDoc.revision))
                                _ -> do
                                    eSnap <- reconstructRevisionSnapshotInTx
                                        handle.connection
                                        docId
                                        currentDoc.body
                                        currentDoc.revision
                                        targetRev
                                    pure (fmap (currentDoc, ) eSnap)
        case eRead of
            Left err -> pure (Left err)
            Right (currentDoc, (targetSummary, targetBody, _)) ->
                case computeRevisionContentHash currentDoc.title currentDoc.format currentDoc.body of
                    Left err -> pure (Left err)
                    Right currentHash
                        | currentHash == targetSummary.contentHash ->
                            pure (Right currentDoc)
                        | otherwise -> do
                            let updatedAt :: UTCTime
                                updatedAt = truncateToMicros now
                            ePrep <- prepareNextRevision
                                currentDoc.revision
                                currentDoc.body
                                targetSummary.title
                                targetSummary.format
                                targetBody
                            case ePrep of
                                Left err -> pure (Left err)
                                Right prep -> do
                                    eCommit <- withImmediateTransaction handle.connection $ do
                                        recheckRows <- SQLite.query
                                            handle.connection
                                            "SELECT revision, deleted_at FROM documents WHERE id = ? AND owner_id = ?"
                                            (toText docId, toText ownerId)
                                            :: IO [(Int, Maybe Text)]
                                        case recheckRows of
                                            [] -> pure (Left (DocumentNotFound docId))
                                            [(_, Just _)] -> pure (Left (DocumentInTrash docId))
                                            [(rawLatestRev, Nothing)] ->
                                                case mapValidationToCorrupted "revision" (mkRevisionNumber rawLatestRev) of
                                                    Left err -> pure (Left err)
                                                    Right latestRev
                                                        | latestRev /= currentDoc.revision ->
                                                            pure (Left (RevisionConflict docId currentDoc.revision latestRev))
                                                        | otherwise -> do
                                                            let docDeltaBytes :: Int64
                                                                docDeltaBytes =
                                                                    (utf8ByteLen (toText targetSummary.title) + utf8ByteLen (toText targetBody))
                                                                        - (utf8ByteLen (toText currentDoc.title) + utf8ByteLen (toText currentDoc.body))

                                                                totalDeltaBytes :: Int64
                                                                totalDeltaBytes = docDeltaBytes + preparedRevisionAddedBytes targetSummary.title prep
                                                            eQuota <- checkRevisionAndStorageQuotaInTx
                                                                handle.connection
                                                                handle.quotas
                                                                ownerId
                                                                docId
                                                                True
                                                                totalDeltaBytes
                                                            case eQuota of
                                                                Left quotaErr -> pure (Left quotaErr)
                                                                Right () -> do
                                                                    eAppended <- insertPreparedRevisionInTx
                                                                        handle.connection
                                                                        docId
                                                                        currentDoc.revision
                                                                        targetSummary.title
                                                                        targetSummary.format
                                                                        updatedAt
                                                                        prep
                                                                    case eAppended of
                                                                        Left err -> pure (Left err)
                                                                        Right (_, nextRev) -> do
                                                                            SQLite.execute
                                                                                handle.connection
                                                                                "UPDATE documents\
                                                                                \ SET title = ?, body = ?, format = ?, revision = ?, updated_at = ?\
                                                                                \ WHERE id = ? AND owner_id = ?"
                                                                                ( toText targetSummary.title
                                                                                , toText targetBody
                                                                                , toText targetSummary.format
                                                                                , revisionNumberValue nextRev
                                                                                , formatSqliteUtcTime updatedAt
                                                                                , toText docId
                                                                                , toText ownerId
                                                                                )
                                                                            -- 並行メタデータ更新による古い folder/tags 返却を防ぐため確定行を再取得する
                                                                            fetchDocumentInTx handle.connection ownerId docId
                                            _ ->
                                                pure (Left (CorruptedData ("Duplicate primary key for document: " <> toText docId)))
                                    case eCommit of
                                        Left RevisionConflict{}
                                            | Nothing <- req.baseRevision ->
                                                if retriesLeft > 1
                                                    then attemptRestore (retriesLeft - 1)
                                                    else restoreDocumentLocked
                                        other -> pure other

    -- baseRevision == Nothing で楽観リトライを使い切った場合のフォールバック
    restoreDocumentLocked :: IO (Either StorageError Document)
    restoreDocumentLocked =
        withImmediateTransaction handle.connection $ do
            eDoc <- fetchDocumentInTx handle.connection ownerId docId
            case eDoc of
                Left err -> pure (Left err)
                Right currentDoc ->
                    case currentDoc.deletedAt of
                        Just _ -> pure (Left (DocumentInTrash docId))
                        Nothing -> do
                            eSnap <- reconstructRevisionSnapshotInTx
                                handle.connection
                                docId
                                currentDoc.body
                                currentDoc.revision
                                targetRev
                            case eSnap of
                                Left err -> pure (Left err)
                                Right (targetSummary, targetBody, _) ->
                                    case computeRevisionContentHash currentDoc.title currentDoc.format currentDoc.body of
                                        Left err -> pure (Left err)
                                        Right currentHash
                                            | currentHash == targetSummary.contentHash ->
                                                pure (Right currentDoc)
                                            | otherwise -> do
                                                let updatedAt :: UTCTime
                                                    updatedAt = truncateToMicros now
                                                ePrep <- prepareNextRevision
                                                    currentDoc.revision
                                                    currentDoc.body
                                                    targetSummary.title
                                                    targetSummary.format
                                                    targetBody
                                                case ePrep of
                                                    Left err -> pure (Left err)
                                                    Right prep -> do
                                                        let docDeltaBytes :: Int64
                                                            docDeltaBytes =
                                                                (utf8ByteLen (toText targetSummary.title) + utf8ByteLen (toText targetBody))
                                                                    - (utf8ByteLen (toText currentDoc.title) + utf8ByteLen (toText currentDoc.body))
                                                        eQuota <- checkRevisionAndStorageQuotaInTx
                                                            handle.connection
                                                            handle.quotas
                                                            ownerId
                                                            docId
                                                            True
                                                            (docDeltaBytes + preparedRevisionAddedBytes targetSummary.title prep)
                                                        case eQuota of
                                                            Left quotaErr -> pure (Left quotaErr)
                                                            Right () -> do
                                                                eAppended <- insertPreparedRevisionInTx
                                                                    handle.connection
                                                                    docId
                                                                    currentDoc.revision
                                                                    targetSummary.title
                                                                    targetSummary.format
                                                                    updatedAt
                                                                    prep
                                                                case eAppended of
                                                                    Left err -> pure (Left err)
                                                                    Right (_, nextRev) -> do
                                                                        SQLite.execute
                                                                            handle.connection
                                                                            "UPDATE documents\
                                                                            \ SET title = ?, body = ?, format = ?, revision = ?, updated_at = ?\
                                                                            \ WHERE id = ? AND owner_id = ?"
                                                                            ( toText targetSummary.title
                                                                            , toText targetBody
                                                                            , toText targetSummary.format
                                                                            , revisionNumberValue nextRev
                                                                            , formatSqliteUtcTime updatedAt
                                                                            , toText docId
                                                                            , toText ownerId
                                                                            )
                                                                        fetchDocumentInTx handle.connection ownerId docId

-- | 指定ユーザーの稼働中文書で使用されている重複なし・昇順ソート済みのタグ一覧を返す。
listTags :: StorageHandle -> UserId -> IO (Either StorageError TagListResponse)
listTags handle ownerId = catchSqliteErrors $ do
    rows <- SQLite.query
        handle.connection
        "SELECT DISTINCT dt.tag\
        \ FROM document_tags dt\
        \ INNER JOIN documents d ON d.id = dt.document_id\
        \ WHERE d.owner_id = ? AND d.deleted_at IS NULL\
        \ ORDER BY dt.tag ASC"
        (Only (toText ownerId))
        :: IO [Only Text]
    pure $ do
        tags <- traverse decodeTag rows
        Right TagListResponse
            { tags = tags
            }
  where
    decodeTag :: Only Text -> Either StorageError Tag
    decodeTag (Only rawTag) = mapValidationToCorrupted "tag" (mkTag rawTag)

-- | 指定ユーザーの指定ステータス文書で使用されている重複なし・昇順ソート済みのフォルダパス一覧と、
-- 各フォルダ直下の文書件数・ルート直下（未分類 @folder IS NULL@）件数・総件数を単一クエリで返す。
listFolders :: StorageHandle -> UserId -> DocumentStatusFilter -> IO (Either StorageError FolderListResponse)
listFolders handle ownerId statusFilter = catchSqliteErrors $ do
    let statusSql :: Text
        statusSql = case statusFilter of
            StatusActive  -> " AND deleted_at IS NULL"
            StatusTrashed -> " AND deleted_at IS NOT NULL"
            StatusAll     -> ""

        sql :: SQLite.Query
        sql = SQLite.Query
            ( "SELECT folder, COUNT(*)\
              \ FROM documents\
              \ WHERE owner_id = ?"
                <> statusSql
                <> " GROUP BY folder\
                   \ ORDER BY folder ASC"
            )
    rows <- SQLite.query handle.connection sql (Only (toText ownerId)) :: IO [(Maybe Text, Int)]
    pure (foldGroupedRows rows)
  where
    foldGroupedRows :: [(Maybe Text, Int)] -> Either StorageError FolderListResponse
    foldGroupedRows rows = do
        let rootCnt :: Int
            rootCnt = foldl' (\ acc (mFp, cnt) -> case mFp of Nothing -> acc + cnt; Just _ -> acc) 0 rows
        entries <- traverse decodeEntry [(rawFp, cnt) | (Just rawFp, cnt) <- rows]
        let totalCnt :: Int
            totalCnt = foldl' (\ acc entry -> acc + entry.count) rootCnt entries
        Right FolderListResponse
            { folders      = map (.folder) entries
            , folderCounts = entries
            , rootCount    = rootCnt
            , totalCount   = totalCnt
            }

    decodeEntry :: (Text, Int) -> Either StorageError FolderCountEntry
    decodeEntry (rawFolder, cnt) = do
        fp <- mapValidationToCorrupted "folder" (mkFolderPath rawFolder)
        Right FolderCountEntry
            { folder = fp
            , count  = cnt
            }

prepareTargetPath :: StorageTarget -> IO (String, Bool)
prepareTargetPath StorageMemory      = pure (":memory:", True)
prepareTargetPath (StorageFile path) = do
    let parentDir :: OS.OsPath
        parentDir = OS.takeDirectory path
    unless (parentDir == mempty) $ do
        missingDirs <- collectMissingDirs parentDir
        DirOS.createDirectoryIfMissing True parentDir
        forM_ missingDirs $ \ createdDir -> do
            -- FileMode.setOwnerOnlyDirMode は POSIX/Windows ポータビリティのため FilePath を受け取る境界関数
            dirStr <- OS.decodeFS createdDir
            setOwnerOnlyDirMode dirStr
    existedBefore <- DirOS.doesFileExist path
    -- sqlite-simple の open には OsPath 版が存在しないため、境界でのみ String へ変換する
    decoded <- OS.decodeFS path
    pure (decoded, existedBefore)
  where
    -- 新規作成対象となる未存在親ディレクトリのみを列挙し、既存ディレクトリ (例: /tmp や group 権限の data/)
    -- のパーミッションを上書きせずに自動作成ディレクトリへ 0700 を適用する。
    collectMissingDirs :: OS.OsPath -> IO [OS.OsPath]
    collectMissingDirs dir
        | dir == mempty = pure []
        | otherwise = do
            exists <- DirOS.doesDirectoryExist dir
            if exists
                then pure []
                else do
                    let up :: OS.OsPath
                        up = OS.takeDirectory dir
                    rest <-
                        if up == dir || up == mempty
                            then pure []
                            else collectMissingDirs up
                    pure (dir : rest)

ownerExists :: SQLite.Connection -> UserId -> IO Bool
ownerExists conn ownerId = do
    rows <- SQLite.query
        conn
        "SELECT 1 FROM users WHERE id = ? LIMIT 1"
        (Only (toText ownerId))
        :: IO [Only Int]
    pure (not (null rows))

documentExists :: SQLite.Connection -> DocumentId -> IO Bool
documentExists conn docId = do
    rows <- SQLite.query
        conn
        "SELECT 1 FROM documents WHERE id = ? LIMIT 1"
        (Only (toText docId))
        :: IO [Only Int]
    pure (not (null rows))

insertDocumentTags :: SQLite.Connection -> DocumentId -> TagSet -> IO ()
insertDocumentTags conn docId tagSet =
    forM_ (tagSetToList tagSet) $ \ tag ->
        SQLite.execute
            conn
            "INSERT INTO document_tags (document_id, tag) VALUES (?, ?)"
            (toText docId, toText tag)

fetchDocumentInTx :: SQLite.Connection -> UserId -> DocumentId -> IO (Either StorageError Document)
fetchDocumentInTx conn ownerId docId = do
    rows <- SQLite.query
        conn
        "SELECT id, title, body, format, folder, is_pinned, revision, created_at, updated_at, deleted_at\
        \ FROM documents\
        \ WHERE id = ? AND owner_id = ?"
        (toText docId, toText ownerId)
        :: IO [DocumentRow]
    case rows of
        []    -> pure (Left (DocumentNotFound docId))
        [row] -> do
            tagRows <- SQLite.query
                conn
                "SELECT tag FROM document_tags WHERE document_id = ? ORDER BY tag ASC"
                (Only (toText docId))
                :: IO [Only Text]
            let rawTags :: [Text]
                rawTags = map (\ (Only t) -> t) tagRows
            pure (decodeDocumentRow row rawTags)
        _     -> pure (Left (CorruptedData ("Duplicate primary key for document: " <> toText docId)))

fetchTagsByDocumentIds ::
       SQLite.Connection
    -> [DocumentId]
    -> IO (Either StorageError (Map DocumentId TagSet))
fetchTagsByDocumentIds _ [] = pure (Right Map.empty)
fetchTagsByDocumentIds conn docIds = do
    let placeholders :: Text
        placeholders = Txt.intercalate ", " (replicate (length docIds) "?")

        sql :: SQLite.Query
        sql = SQLite.Query
            ( "SELECT document_id, tag FROM document_tags WHERE document_id IN ("
                <> placeholders
                <> ") ORDER BY document_id ASC, tag ASC"
            )
    rows <- SQLite.query conn sql (map toText docIds) :: IO [(Text, Text)]
    pure $ do
        decodedPairs <- traverse decodePair rows
        let grouped :: Map DocumentId [Text]
            grouped = foldl' appendTag Map.empty decodedPairs
        traverse (mapValidationToCorrupted "tags" . mkTagSetFromTexts) grouped
  where
    decodePair :: (Text, Text) -> Either StorageError (DocumentId, Text)
    decodePair (rawDocId, rawTag) = do
        docId <- mapValidationToCorrupted "document_id" (mkDocumentId rawDocId)
        Right (docId, rawTag)

    appendTag :: Map DocumentId [Text] -> (DocumentId, Text) -> Map DocumentId [Text]
    appendTag acc (docId, rawTag) = Map.insertWith (<>) docId [rawTag] acc

buildListFilter :: UserId -> DocumentListQuery -> (Text, [NamedParam])
buildListFilter ownerId query =
    let (clauses, params) =
            mconcat
                [ ownerClause ownerId
                , statusClause query.status
                , tagClause query.tag
                , folderClause query.folderFilter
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

    tagClause :: Maybe Tag -> ([Text], [NamedParam])
    tagClause Nothing    = ([], [])
    tagClause (Just tag) =
        ( ["EXISTS (SELECT 1 FROM document_tags dt WHERE dt.document_id = d.id AND dt.tag = :tag)"]
        , [":tag" := toText tag]
        )

    folderClause :: FolderFilter -> ([Text], [NamedParam])
    folderClause FolderFilterAll  = ([], [])
    folderClause FolderFilterRoot = (["d.folder IS NULL"], [])
    folderClause (FolderFilterPath fp False) =
        ( ["d.folder = :folder"]
        , [":folder" := toText fp]
        )
    folderClause (FolderFilterPath fp True) =
        -- ASCII では '/' (0x2F) の直後が '0' (0x30) であるため、BINARY 照合順における
        -- [prefix <> "/", prefix <> "0") は大文字小文字を区別する前方一致 isFolderPrefixOf と同値になり、
        -- LIKE のワイルドカード問題や ASCII case-insensitive 挙動を避けつつ B-tree インデックスを利用できる。
        let prefix :: Text
            prefix = toText fp
        in  ( ["(d.folder = :folder OR (d.folder >= :folderLower AND d.folder < :folderUpper))"]
            , [ ":folder"      := prefix
              , ":folderLower" := (prefix <> "/")
              , ":folderUpper" := (prefix <> "0")
              ]
            )

    searchClause :: Maybe SearchQuery -> ([Text], [NamedParam])
    searchClause Nothing            = ([], [])
    searchClause (Just searchQuery) =
        ( ["(lower(d.title) LIKE :searchPattern ESCAPE '\\' OR lower(d.body) LIKE :searchPattern ESCAPE '\\')"]
        , [":searchPattern" := escapeLikePattern (asciiToLower (toText searchQuery))]
        )

decodeDocumentRow :: DocumentRow -> [Text] -> Either StorageError Document
decodeDocumentRow (rawId, rawTitle, rawBody, rawFormat, mRawFolder, rawPinned, rawRev, rawCreatedAt, rawUpdatedAt, mRawDeletedAt) rawTags = do
    docId     <- mapValidationToCorrupted "id" (mkDocumentId rawId)
    title     <- mapValidationToCorrupted "title" (mkDocumentTitle rawTitle)
    format    <- decodeFormat rawFormat
    mFolder   <- traverse (mapValidationToCorrupted "folder" . mkFolderPath) mRawFolder
    pinned    <- decodePinnedFlag rawPinned
    rev       <- mapValidationToCorrupted "revision" (mkRevisionNumber rawRev)
    tags      <- mapValidationToCorrupted "tags" (mkTagSetFromTexts rawTags)
    createdAt <- parseSqliteUtcTime rawCreatedAt
    updatedAt <- parseSqliteUtcTime rawUpdatedAt
    mDeleted  <- traverse parseSqliteUtcTime mRawDeletedAt
    Right Document
        { id        = docId
        , title     = title
        , body      = DocumentBody rawBody
        , format    = format
        , folder    = mFolder
        , tags      = tags
        , isPinned  = pinned
        , revision  = rev
        , createdAt = createdAt
        , updatedAt = updatedAt
        , deletedAt = mDeleted
        }

decodeSummaryBase :: SummaryRow -> Either StorageError DocumentSummary
decodeSummaryBase (rawId, rawTitle, rawFormat, mRawFolder, rawPinned, rawRev, rawCreatedAt, rawUpdatedAt, mRawDeletedAt) = do
    docId     <- mapValidationToCorrupted "id" (mkDocumentId rawId)
    title     <- mapValidationToCorrupted "title" (mkDocumentTitle rawTitle)
    format    <- decodeFormat rawFormat
    mFolder   <- traverse (mapValidationToCorrupted "folder" . mkFolderPath) mRawFolder
    pinned    <- decodePinnedFlag rawPinned
    rev       <- mapValidationToCorrupted "revision" (mkRevisionNumber rawRev)
    createdAt <- parseSqliteUtcTime rawCreatedAt
    updatedAt <- parseSqliteUtcTime rawUpdatedAt
    mDeleted  <- traverse parseSqliteUtcTime mRawDeletedAt
    Right DocumentSummary
        { id        = docId
        , title     = title
        , format    = format
        , folder    = mFolder
        , tags      = emptyTagSet
        , isPinned  = pinned
        , revision  = rev
        , createdAt = createdAt
        , updatedAt = updatedAt
        , deletedAt = mDeleted
        }

encodePinnedFlag :: Bool -> Int
encodePinnedFlag True  = 1
encodePinnedFlag False = 0

decodePinnedFlag :: Int -> Either StorageError Bool
decodePinnedFlag 0 = Right False
decodePinnedFlag 1 = Right True
decodePinnedFlag n = Left (CorruptedData ("Invalid is_pinned flag in database: " <> Txt.pack (show n)))

decodeFormat :: Text -> Either StorageError DocumentFormat
decodeFormat raw = mapValidationToCorrupted "format" (parseDocumentFormat raw)

setDocumentTrashed :: UTCTime -> Document -> Document
setDocumentTrashed deletedAt doc = Document
    { id        = doc.id
    , title     = doc.title
    , body      = doc.body
    , format    = doc.format
    , folder    = doc.folder
    , tags      = doc.tags
    , isPinned  = False
    , revision  = doc.revision
    , createdAt = doc.createdAt
    , updatedAt = doc.updatedAt
    , deletedAt = Just deletedAt
    }

setDocumentDeletedAt :: Maybe UTCTime -> Document -> Document
setDocumentDeletedAt mDeletedAt doc = Document
    { id        = doc.id
    , title     = doc.title
    , body      = doc.body
    , format    = doc.format
    , folder    = doc.folder
    , tags      = doc.tags
    , isPinned  = doc.isPinned
    , revision  = doc.revision
    , createdAt = doc.createdAt
    , updatedAt = doc.updatedAt
    , deletedAt = mDeletedAt
    }

utf8ByteLen :: Text -> Int64
utf8ByteLen = fromIntegral . TxtForeign.lengthWord8

preparedRevisionAddedBytes :: DocumentTitle -> PreparedRevision -> Int64
preparedRevisionAddedBytes newTitle prep =
    utf8ByteLen (toText newTitle)
        + utf8ByteLen (toText prep.bodyDiff)
        + maybe 0 utf8ByteLen prep.snapshotBody

userStorageBytesInTx :: SQLite.Connection -> UserId -> IO Int64
userStorageBytesInTx conn ownerId = do
    rows <- SQLite.query
        conn
        "SELECT COALESCE((SELECT SUM(LENGTH(CAST(title AS BLOB)) + LENGTH(CAST(body AS BLOB))) FROM documents WHERE owner_id = ?), 0)\
        \     + COALESCE((SELECT SUM(LENGTH(CAST(r.title AS BLOB)) + LENGTH(CAST(r.diff AS BLOB)) + COALESCE(LENGTH(CAST(r.snapshot_body AS BLOB)), 0))\
        \                 FROM document_revisions r\
        \                 INNER JOIN documents d ON d.id = r.document_id\
        \                 WHERE d.owner_id = ?), 0)"
        (toText ownerId, toText ownerId)
        :: IO [Only Int64]
    pure $ case rows of
        [Only totalBytes] -> totalBytes
        _                 -> 0

checkCreateQuotaInTx ::
       SQLite.Connection
    -> UserStorageQuotas
    -> UserId
    -> Int64
    -> IO (Either StorageError ())
checkCreateQuotaInTx conn quotas ownerId addedBytes = do
    docRows <- SQLite.query
        conn
        "SELECT COUNT(*) FROM documents WHERE owner_id = ?"
        (Only (toText ownerId))
        :: IO [Only Int]
    let currentDocs :: Int
        currentDocs = case docRows of
            [Only n] -> n
            _        -> 0
    if currentDocs >= quotas.maxDocumentsPerUser
        then pure $ Left $ UserQuotaExceeded
            ("Maximum document count reached (" <> Txt.pack (show quotas.maxDocumentsPerUser) <> ")")
        else do
            currentBytes <- userStorageBytesInTx conn ownerId
            if currentBytes + addedBytes > quotas.maxTotalStorageBytesPerUser
                then pure $ Left $ UserQuotaExceeded
                    ("Maximum user storage quota exceeded (" <> Txt.pack (show quotas.maxTotalStorageBytesPerUser) <> " bytes)")
                else pure (Right ())

checkRevisionAndStorageQuotaInTx ::
       SQLite.Connection
    -> UserStorageQuotas
    -> UserId
    -> DocumentId
    -> Bool
    -> Int64
    -> IO (Either StorageError ())
checkRevisionAndStorageQuotaInTx conn quotas ownerId docId addsRevision deltaBytes = do
    eRevOk <-
        if not addsRevision
            then pure (Right ())
            else do
                revRows <- SQLite.query
                    conn
                    "SELECT COUNT(*) FROM document_revisions WHERE document_id = ?"
                    (Only (toText docId))
                    :: IO [Only Int]
                let currentRevs :: Int
                    currentRevs = case revRows of
                        [Only n] -> n
                        _        -> 0
                pure $
                    if currentRevs >= quotas.maxRevisionsPerDocument
                        then Left $ UserQuotaExceeded
                            ("Maximum revision count reached for document (" <> Txt.pack (show quotas.maxRevisionsPerDocument) <> ")")
                        else Right ()
    case eRevOk of
        Left err -> pure (Left err)
        Right ()
            | deltaBytes <= 0 -> pure (Right ())
            | otherwise -> do
                currentBytes <- userStorageBytesInTx conn ownerId
                if currentBytes + deltaBytes > quotas.maxTotalStorageBytesPerUser
                    then pure $ Left $ UserQuotaExceeded
                        ("Maximum user storage quota exceeded (" <> Txt.pack (show quotas.maxTotalStorageBytesPerUser) <> " bytes)")
                    else pure (Right ())
