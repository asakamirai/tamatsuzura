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
    , walCheckpointDatabase
    , vacuumDatabase
    , checkDatabaseIntegrity
    , inspectDatabaseInfo
    , inspectDatabaseInfoAt
    , getUserStorageUsage
    , getUserStorageUsageSummary
    , getUserStorageUsageSummaryAt
    , updateUserTrashRetention
    , updateUserTrashRetentionAt
    , recalculateStorageUsage
      -- * 文書 CRUD (所有者分離)
    , createDocument
    , createDocumentWith
    , createDocumentWithIdempotency
    , createDocumentWithKey
    , getDocument
    , listDocuments
    , listDocumentsAt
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
    , purgeExpiredTrashForUser
    , purgeExpiredTrashForUserAt
    , purgeTrashedDocumentsByUserRetention
    , purgeTrashedDocumentsByUserRetentionAt
      -- * 文書一括操作・フォルダ／タグ管理 (M66, 所有者分離)
    , batchMutateDocuments
    , batchMutateDocumentsAt
    , renameFolder
    , deleteFolder
    , deleteFolderAt
    , renameTag
    , deleteTag
      -- * 整理メタデータ一覧 (所有者分離)
    , listTags
    , listTagsWithStatus
    , listFolders
      -- * 文書間リンク・バックリンク照会 (M67 Phase 3, 所有者分離)
    , listDocumentBacklinks
      -- * リビジョン履歴取得・メタデータ更新・復元 (所有者分離)
    , RevisionListFilter(..)
    , defaultRevisionListFilter
    , listDocumentRevisions
    , listDocumentRevisionsFiltered
    , getDocumentRevision
    , getDocumentRevisionWithContext
    , compareDocumentRevisions
    , compareDocumentRevisionsWithContext
    , updateRevisionMetadata
    , restoreDocumentRevision
    , restoreDocumentRevisionAt
      -- * ユーザー設定・カーソル位置同期 (所有者分離)
    , getUserPreferences
    , upsertUserPreferences
    , upsertUserPreferencesAt
    , listUserCursorPositions
    , upsertUserCursorPositions
    , upsertUserCursorPositionsAt
      -- * 文書テンプレート CRUD (M66 Phase 3, 所有者分離)
    , listUserTemplates
    , createUserTemplate
    , createUserTemplateWith
    , updateUserTemplate
    , updateUserTemplateAt
    , deleteUserTemplate
      -- re-export
    , PoolSize
    , minPoolSize
    , maxPoolSize
    , defaultPoolSize
    , mkPoolSize
    , poolSizeValue
    , PoolAcquireTimeoutMs
    , minPoolAcquireTimeoutMs
    , maxPoolAcquireTimeoutMs
    , defaultPoolAcquireTimeoutMs
    , mkPoolAcquireTimeoutMs
    , poolAcquireTimeoutMsValue
    , StoragePool
    , PoolMetrics(..)
    , newStoragePool
    , newStoragePoolWithTimeout
    , closeStoragePool
    , withStoragePool
    , withStoragePoolWithTimeout
    , withPooledConnection
    , withPooledRequestStorage
    , inspectPoolMetrics
    , StorageTarget(..)
    , JournalMode(..)
    , defaultJournalMode
    , journalModeToSql
    , parseJournalMode
    , WalCheckpointMode(..)
    , defaultWalCheckpointMode
    , walCheckpointModeToSql
    , parseWalCheckpointMode
    , WalCheckpointReport(..)
    , DatabaseIntegrityReport(..)
    , UserDbInfoRow(..)
    , DatabaseInfoReport(..)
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
    , UserStorageUsage(..)
    , totalStorageBytes
    , StorageRecalculateReport(..)
    , SqlitePragmas(..)
    , StorageError(..)
    , storageErrorToApiError
    ) where

import           Control.Exception                   (bracket, finally, mask, onException)
import           Control.Monad                       (foldM, forM_, unless, void, when)
import           Data.Int                            (Int64)
import           Data.IORef                          (atomicModifyIORef', newIORef, readIORef, writeIORef)
import           Data.Map.Strict                     (Map)
import qualified Data.Map.Strict                     as Map
import           Data.Maybe                          (fromMaybe, isJust, isNothing)
import           Data.Set                            (Set)
import qualified Data.Set                            as Set
import           Data.Text                           (Text)
import qualified Data.Text                           as Txt
import qualified Data.Text.Foreign                   as TxtForeign
import           Data.Time.Clock                     (UTCTime, addUTCTime, getCurrentTime)
import qualified Data.UUID                           as UUID
import qualified Data.UUID.V4                        as UUID4
import           Database.SQLite.Simple              (NamedParam(..), Only(..))
import qualified Database.SQLite.Simple              as SQLite
import           TamaTsuzura.Common.Api
    ( CreateDocumentRequest(..)
    , DeleteFolderRequest(..)
    , DocumentBatchAction(..)
    , DocumentBatchRequest(..)
    , DocumentBatchResponse(..)
    , DocumentListQuery(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderCountEntry(..)
    , FolderDeleteMode(..)
    , FolderFilter(..)
    , FolderListResponse(..)
    , FolderMutationResponse(..)
    , RenameFolderRequest(..)
    , RenameTagRequest(..)
    , SearchQuery
    , TagCountEntry(..)
    , TagFilter(..)
    , TagFilterMode(..)
    , TagListResponse(..)
    , TagMutationResponse(..)
    , UpdateDocumentRequest(..)
    , listLimitValue
    , listOffsetValue
    , validateCreateDocumentRequest
    , validateDocumentBatchRequest
    , validateRenameFolderRequest
    , validateRenameTagRequest
    , validateUpdateDocumentRequest
    )
import           TamaTsuzura.Common.Auth
    ( StorageUsageResponse(..)
    , UserId
    , validateTrashRetentionDays
    )
import           TamaTsuzura.Common.DocLink
    ( BacklinkItem(..)
    , BacklinksResponse(..)
    , maxBacklinksPerQuery
    , normalizeDocLinkTitle
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat
    , DocumentId
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , DocumentTitle
    , RevisionNumber
    , Tag
    , TagSet
    , emptyTagSet
    , initialRevisionNumber
    , lifecycleFromFlags
    , mkDocumentId
    , mkDocumentTitle
    , mkFolderPath
    , mkRevisionNumber
    , mkTag
    , mkTagSetFromTexts
    , parseDocumentFormat
    , revisionNumberValue
    , tagSetToList
    , withDocumentSummary
    )
import           TamaTsuzura.Common.Quantity
    ( TrashRetentionDays
    , clampNonNegativeInt
    , clampNonNegativeInt64
    , mkNonNegativeInt
    , mkPositiveInt
    , mkPositiveInt64
    , nonNegativeIntValue
    , nonNegativeLength
    , trashRetentionDaysValue
    )
import           TamaTsuzura.Common.Revision         (RestoreRevisionRequest(..), RevisionSummary(..))
import           TamaTsuzura.Common.Search
    ( ParsedSearchQuery(..)
    , SearchMatchInfo
    , SearchTerm
    , canUseFts5Trigram
    , computeSearchMatchInfo
    , escapeFts5Phrase
    , parseSearchQueryText
    , searchTermNormalized
    )
import           TamaTsuzura.Common.Text             (ToText(..))
import           TamaTsuzura.Common.Validation       (DocumentValidationError(..), ValidationError(..), maxTagsPerDocument)
import           TamaTsuzura.Server.Storage.FileMode (setOwnerOnlyFileMode)
import           TamaTsuzura.Server.Storage.Pool
    ( PoolAcquireTimeoutMs
    , PoolMetrics(..)
    , PoolSize
    , StoragePool
    , closeStoragePool
    , defaultPoolAcquireTimeoutMs
    , defaultPoolSize
    , inspectPoolMetrics
    , maxPoolAcquireTimeoutMs
    , maxPoolSize
    , minPoolAcquireTimeoutMs
    , minPoolSize
    , mkPoolAcquireTimeoutMs
    , mkPoolSize
    , newStoragePool
    , newStoragePoolWithTimeout
    , poolAcquireTimeoutMsValue
    , poolSizeValue
    , withPooledConnection
    , withPooledRequestStorage
    , withStoragePool
    , withStoragePoolWithTimeout
    )
import           TamaTsuzura.Server.Storage.Preferences
    ( getUserPreferences
    , listUserCursorPositions
    , upsertUserCursorPositions
    , upsertUserCursorPositionsAt
    , upsertUserPreferences
    , upsertUserPreferencesAt
    )
import           TamaTsuzura.Server.Storage.Revision
    ( PreparedRevision(..)
    , RevisionListFilter(..)
    , compareDocumentRevisions
    , compareDocumentRevisionsWithContext
    , computeRevisionContentHash
    , defaultRevisionListFilter
    , getDocumentRevision
    , getDocumentRevisionWithContext
    , insertInitialRevisionInTx
    , insertPreparedRevisionInTx
    , listDocumentRevisions
    , listDocumentRevisionsFiltered
    , prepareNextRevision
    , reconstructRevisionBodyInTx
    , updateRevisionMetadata
    )
import           TamaTsuzura.Server.Storage.Schema
    ( StorageHandle(..)
    , StorageRunner(..)
    , adjustUserStorageUsageInTx
    , adjustUserStorageUsageRawInTx
    , backupDatabase
    , catchSqliteErrors
    , checkDatabaseIntegrity
    , checkStorageHealth
    , configureConnection
    , escapeLikePattern
    , formatSqliteUtcTime
    , getUserStorageUsageInTx
    , initializeSchema
    , inspectDatabaseInfo
    , inspectDatabaseInfoAt
    , inspectPragmas
    , mapValidationToCorrupted
    , parseSqliteUtcTime
    , prepareTargetPath
    , purgeExpiredTrashForRawOwnerWithDaysInTx
    , purgeExpiredTrashIfConfiguredInTx
    , readUserTrashRetentionInTx
    , recalculateStorageUsageInTx
    , runImmediateTx
    , runReadTx
    , runStorageWith
    , syncDocumentLinksInTx
    , trashRetentionCutoffSql
    , truncateToMicros
    , userStorageBytesInTx
    , vacuumDatabase
    , walCheckpointDatabase
    , withImmediateTransaction
    , withReadTransaction
    )
import           TamaTsuzura.Server.Storage.Templates
    ( createUserTemplate
    , createUserTemplateWith
    , deleteUserTemplate
    , listUserTemplates
    , updateUserTemplate
    , updateUserTemplateAt
    )
import           TamaTsuzura.Server.Storage.Types
    ( BusyTimeoutMs
    , DatabaseInfoReport(..)
    , DatabaseIntegrityReport(..)
    , JournalMode(..)
    , SqlitePragmas(..)
    , StorageConfig(..)
    , StorageError(..)
    , StorageRecalculateReport(..)
    , StorageTarget(..)
    , UserDbInfoRow(..)
    , UserStorageQuotas(..)
    , UserStorageUsage(..)
    , WalCheckpointMode(..)
    , WalCheckpointReport(..)
    , busyTimeoutMsValue
    , defaultBusyTimeoutMs
    , defaultJournalMode
    , defaultStorageConfig
    , defaultUserStorageQuotas
    , defaultWalCheckpointMode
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
    , parseWalCheckpointMode
    , storageErrorToApiError
    , totalStorageBytes
    , walCheckpointModeToSql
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

-- | 指定ユーザーの O(1) ストレージ使用量内訳 (稼働中文書・ゴミ箱文書・同期設定) を取得する。
getUserStorageUsage :: StorageHandle -> UserId -> IO (Either StorageError UserStorageUsage)
getUserStorageUsage handle ownerId =
    catchSqliteErrors (Right <$> getUserStorageUsageInTx handle.connection ownerId)

-- | 現在時刻基準で期限切れゴミ箱を遅延パージしたうえで、指定ユーザーのストレージ使用量・クォータ・
-- ゴミ箱保持期間設定サマリ (@GET /api/auth/storage-usage@) を取得する。
getUserStorageUsageSummary :: StorageHandle -> UserId -> IO (Either StorageError StorageUsageResponse)
getUserStorageUsageSummary handle ownerId = do
    now <- getCurrentTime
    getUserStorageUsageSummaryAt handle ownerId now

-- | 明示的な現在時刻基準で期限切れゴミ箱を遅延パージし、指定ユーザーのストレージ使用量サマリを取得する。
-- 期限切れゴミ箱文書が存在しない場合は書き込みロックを一切取得しない (CGI 互換読み取り優先)。
getUserStorageUsageSummaryAt ::
       StorageHandle
    -> UserId
    -> UTCTime
    -> IO (Either StorageError StorageUsageResponse)
getUserStorageUsageSummaryAt handle ownerId now = do
    ePurged <- purgeExpiredTrashForUserAt handle ownerId now
    case ePurged of
        Left err -> pure (Left err)
        Right _  -> runReadTx handle (readStorageUsageSummaryInTx handle.connection handle.quotas ownerId)

-- | 指定ユーザーのゴミ箱自動期限削除の保持日数 ('Nothing' で無効、'Just' で検証済み 1〜3650 日) を更新し、
-- 有効化時は現在時刻基準で既に保持期限を過ぎたゴミ箱文書を即時パージしたうえで最新の使用量サマリを返す。
updateUserTrashRetention ::
       StorageHandle
    -> UserId
    -> Maybe TrashRetentionDays
    -> IO (Either StorageError StorageUsageResponse)
updateUserTrashRetention handle ownerId mRetentionDays = do
    now <- getCurrentTime
    updateUserTrashRetentionAt handle ownerId mRetentionDays now

-- | 明示的な現在時刻基準で指定ユーザーのゴミ箱自動期限削除設定を更新し、最新の使用量サマリを返す。
updateUserTrashRetentionAt ::
       StorageHandle
    -> UserId
    -> Maybe TrashRetentionDays
    -> UTCTime
    -> IO (Either StorageError StorageUsageResponse)
updateUserTrashRetentionAt handle ownerId validRetention now =
    runImmediateTx handle $ do
        exists <- ownerExists handle.connection ownerId
        if not exists
            then pure (Left (UserNotFound ownerId))
            else do
                SQLite.execute
                    handle.connection
                    "UPDATE users SET trash_retention_days = ?, updated_at = ? WHERE id = ?"
                    ( fmap trashRetentionDaysValue validRetention
                    , formatSqliteUtcTime (truncateToMicros now)
                    , toText ownerId
                    )
                forM_ validRetention $ \ days ->
                    void (purgeExpiredTrashForUserWithDaysInTx handle.connection ownerId days now)
                readStorageUsageSummaryInTx handle.connection handle.quotas ownerId

-- | 全文書および全ユーザーのストレージ使用バイトカウンタを実データから再集計して修復する (管理 CLI 向け)。
recalculateStorageUsage :: StorageHandle -> IO (Either StorageError StorageRecalculateReport)
recalculateStorageUsage handle =
    runImmediateTx handle (Right <$> recalculateStorageUsageInTx handle.connection)

-- | 指定ユーザーのゴミ箱自動期限削除設定に基づき、現在時刻時点で期限切れのゴミ箱文書を遅延パージする。
purgeExpiredTrashForUser :: StorageHandle -> UserId -> IO (Either StorageError Int)
purgeExpiredTrashForUser handle ownerId = do
    now <- getCurrentTime
    purgeExpiredTrashForUserAt handle ownerId now

-- | 明示的な現在時刻基準で、指定ユーザーの期限切れゴミ箱文書を遅延パージする (CGI 互換・読み取り優先)。
-- 先に読み取り専用トランザクションで設定と期限切れ文書の有無のみを確認し、
-- 削除対象が存在する場合に限って @BEGIN IMMEDIATE@ で削除および使用量カウンタ更新を行う。
purgeExpiredTrashForUserAt :: StorageHandle -> UserId -> UTCTime -> IO (Either StorageError Int)
purgeExpiredTrashForUserAt handle ownerId now = do
    eProbe <- runReadTx handle $ do
        eRetention <- readUserTrashRetentionInTx handle.connection ownerId
        case eRetention of
            Left err           -> pure (Left err)
            Right Nothing      -> pure (Right False)
            Right (Just days)  -> do
                let cutoffSql :: Text
                    cutoffSql = trashRetentionCutoffSql days now
                expiredRows <- SQLite.query
                    handle.connection
                    "SELECT 1 FROM documents WHERE owner_id = ? AND deleted_at IS NOT NULL AND deleted_at <= ? LIMIT 1"
                    (toText ownerId, cutoffSql)
                    :: IO [Only Int]
                pure (Right (not (null expiredRows)))
    case eProbe of
        Left err    -> pure (Left err)
        Right False -> pure (Right 0)
        Right True  -> runImmediateTx handle $ do
            eRetention <- readUserTrashRetentionInTx handle.connection ownerId
            case eRetention of
                Left err          -> pure (Left err)
                Right Nothing     -> pure (Right 0)
                Right (Just days) -> Right <$> purgeExpiredTrashForUserWithDaysInTx handle.connection ownerId days now

-- | 各ユーザーの @trash_retention_days@ 設定に基づき、現在時刻時点で期限切れのゴミ箱文書を全ユーザー横断で完全削除する (管理 CLI 向け)。
purgeTrashedDocumentsByUserRetention :: StorageHandle -> IO (Either StorageError Int)
purgeTrashedDocumentsByUserRetention handle = do
    now <- getCurrentTime
    purgeTrashedDocumentsByUserRetentionAt handle now

-- | 明示的な現在時刻基準で、各ユーザーの @trash_retention_days@ 設定に基づき期限切れのゴミ箱文書を完全削除する。
purgeTrashedDocumentsByUserRetentionAt :: StorageHandle -> UTCTime -> IO (Either StorageError Int)
purgeTrashedDocumentsByUserRetentionAt handle now =
    runImmediateTx handle $ do
        userRows <- SQLite.query_
            handle.connection
            "SELECT id, trash_retention_days FROM users WHERE trash_retention_days IS NOT NULL ORDER BY id ASC"
            :: IO [(Text, Int)]
        foldM purgeOne (Right 0) userRows
  where
    purgeOne :: Either StorageError Int -> (Text, Int) -> IO (Either StorageError Int)
    purgeOne (Left err) _ = pure (Left err)
    purgeOne (Right acc) (rawOwnerId, days) =
        case validateTrashRetentionDays (Just days) of
            Left vErr -> pure (Left (CorruptedData ("Invalid trash_retention_days in database: " <> toText vErr)))
            Right Nothing -> pure (Right acc)
            Right (Just validDays) -> do
                deletedCount <- purgeExpiredTrashForRawOwnerWithDaysInTx handle.connection rawOwnerId validDays now
                pure (Right (acc + deletedCount))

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

        cutoffSql :: Text
        cutoffSql = formatSqliteUtcTime cutoff
    in  runImmediateTx handle $ do
            freedByOwner <-
                if clampedDays == 0
                    then SQLite.query_
                        handle.connection
                        "SELECT owner_id, COALESCE(SUM(storage_bytes), 0)\
                        \ FROM documents\
                        \ WHERE deleted_at IS NOT NULL\
                        \ GROUP BY owner_id"
                        :: IO [(Text, Int64)]
                    else SQLite.query
                        handle.connection
                        "SELECT owner_id, COALESCE(SUM(storage_bytes), 0)\
                        \ FROM documents\
                        \ WHERE deleted_at IS NOT NULL AND deleted_at <= ?\
                        \ GROUP BY owner_id"
                        (Only cutoffSql)
                        :: IO [(Text, Int64)]
            if clampedDays == 0
                then SQLite.execute_ handle.connection "DELETE FROM documents WHERE deleted_at IS NOT NULL"
                else SQLite.execute
                    handle.connection
                    "DELETE FROM documents WHERE deleted_at IS NOT NULL AND deleted_at <= ?"
                    (Only cutoffSql)
            deletedCount <- SQLite.changes handle.connection
            forM_ freedByOwner $ \ (rawOwnerId, freedBytes) ->
                adjustUserStorageUsageRawInTx handle.connection rawOwnerId 0 (negate freedBytes) 0
            pure (Right deletedCount)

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
            runImmediateTx handle $ do
                retentionRows <- SQLite.query
                    handle.connection
                    "SELECT trash_retention_days FROM users WHERE id = ? LIMIT 1"
                    (Only (toText ownerId))
                    :: IO [Only (Maybe Int)]
                case retentionRows of
                    [] -> pure (Left (UserNotFound ownerId))
                    (Only mRetentionDays : _) -> do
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
                                        case validateTrashRetentionDays mRetentionDays of
                                            Left vErr ->
                                                pure (Left (CorruptedData ("Invalid trash_retention_days in database: " <> toText vErr)))
                                            Right validRetention -> do
                                                forM_ validRetention $ \ days ->
                                                    void (purgeExpiredTrashForUserWithDaysInTx handle.connection ownerId days now)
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
                                                                { summary = DocumentSummary
                                                                    { id        = docId
                                                                    , title     = validatedReq.title
                                                                    , format    = validatedReq.format
                                                                    , folder    = validatedReq.folder
                                                                    , tags      = validatedReq.tags
                                                                    , lifecycle = DocActive validatedReq.isPinned
                                                                    , revision  = initialRevisionNumber
                                                                    , createdAt = timestamp
                                                                    , updatedAt = timestamp
                                                                    }
                                                                , body = validatedReq.body
                                                                }
                                                        SQLite.execute
                                                            handle.connection
                                                            "INSERT INTO documents\
                                                            \ (id, owner_id, title, body, format, folder, is_pinned, revision, created_at, updated_at, deleted_at, client_request_id, storage_bytes)\
                                                            \ VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, ?, ?)"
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
                                                              , initialAddedBytes
                                                              )
                                                            )
                                                        insertDocumentTags handle.connection docId newDoc.tags
                                                        eRev <- insertInitialRevisionInTx
                                                            handle.connection
                                                            docId
                                                            newDoc.title
                                                            newDoc.format
                                                            newDoc.body
                                                            validatedReq.revisionNote
                                                            validatedReq.snapshotLabel
                                                            timestamp
                                                        case eRev of
                                                            Left err -> pure (Left err)
                                                            Right _  -> do
                                                                syncDocumentLinksInTx handle.connection ownerId docId newDoc.format newDoc.body
                                                                adjustUserStorageUsageInTx handle.connection ownerId initialAddedBytes 0 0
                                                                pure (Right newDoc)

-- | 指定ユーザーが所有する文書 (本文・タグ含む) を ID で取得する。
-- 他ユーザーの文書 ID を指定した場合は存在有無を秘匿するため 'DocumentNotFound' を返す。
-- ゴミ箱内の文書も復元・完全削除前のプレビュー用途として取得可能とする。
getDocument ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> IO (Either StorageError Document)
getDocument handle ownerId docId =
    runReadTx handle (fetchDocumentInTx handle.connection ownerId docId)

-- | 指定ユーザーが所有する文書を対象に、フィルタ・検索・ページネーション条件に従って
-- 文書サマリ一覧と総一致件数を取得する。
-- 一覧取得時は本文列 (@body@) を読み込まず、タグは対象文書分を 1 クエリで一括取得して N+1 を回避する。
-- 検索条件 (@q@) はスペース区切り複数語 AND・除外 (@-term@)・引用符フレーズを解析し、
-- 3 文字以上の語句は FTS5 (@trigram case_sensitive 1@) 仮想テーブル＋タグ索引、
-- 1〜2 文字の語句は 4 フィールド (タイトル・本文・フォルダ・タグ) の @LIKE@ フォールバックで
-- オフライン検索と同一仕様の ASCII 大文字小文字無視＋部分一致を行う。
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

-- | 明示的な現在時刻基準で、ゴミ箱参照 (@StatusTrashed@ / @StatusAll@) 時の期限切れゴミ箱遅延パージを含めて
-- 文書サマリ一覧を取得する (決定論テスト向け)。
listDocumentsAt ::
       StorageHandle
    -> UserId
    -> UTCTime
    -> DocumentListQuery
    -> IO (Either StorageError DocumentListResponse)
listDocumentsAt handle ownerId now query = do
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
    runReadTx handle $ do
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
                            case eTagMap of
                                Left err -> pure (Left err)
                                Right tagMap -> do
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
                                    eMatches <- case mParsedSearch of
                                        Nothing -> pure (Right Map.empty)
                                        Just pq -> fetchSearchMatchesBySummaries handle.connection ownerId pq summaries
                                    pure $ case eMatches of
                                        Left err -> Left err
                                        Right matchMap ->
                                            Right DocumentListResponse
                                                { documents     = summaries
                                                , total         = clampNonNegativeInt totalCount
                                                , searchMatches = matchMap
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
    orderByClause SortDeletedDesc = " ORDER BY d.is_pinned DESC, d.deleted_at IS NULL ASC, d.deleted_at DESC, d.updated_at DESC, d.id ASC"
    orderByClause SortDeletedAsc  = " ORDER BY d.is_pinned DESC, d.deleted_at IS NULL ASC, d.deleted_at ASC, d.updated_at ASC, d.id ASC"

    attachTags :: Map DocumentId TagSet -> DocumentSummary -> DocumentSummary
    attachTags tagMap summary = DocumentSummary
        { id        = summary.id
        , title     = summary.title
        , format    = summary.format
        , folder    = summary.folder
        , tags      = fromMaybe emptyTagSet (Map.lookup summary.id tagMap)
        , lifecycle = summary.lifecycle
        , revision  = summary.revision
        , createdAt = summary.createdAt
        , updatedAt = summary.updatedAt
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
            let allowRetry :: Bool
                allowRetry = isNothing validatedReq.baseRevision && isNothing validatedReq.baseUpdatedAt
            in  catchSqliteErrors $
                    retryOnRevisionConflict
                        allowRetry
                        3
                        (attemptUpdateOnce validatedReq)
                        (updateDocumentLocked validatedReq)
  where
    updatedAt :: UTCTime
    updatedAt = truncateToMicros now

    attemptUpdateOnce :: UpdateDocumentRequest -> IO (Either StorageError Document)
    attemptUpdateOnce validatedReq = do
        eSnap <- withReadTransaction handle.connection readTargetRow
        case eSnap of
            Left err -> pure (Left err)
            Right (currentTitle, currentBody, currentFormat, _currentPinned, currentRev, createdAt, currentUpdatedAt) ->
                case checkOptimisticLock validatedReq currentRev currentUpdatedAt of
                    Left lockErr -> pure (Left lockErr)
                    Right () -> do
                        eMaybePrep <- prepareUpdateRevision validatedReq currentTitle currentBody currentFormat currentRev
                        case eMaybePrep of
                            Left err -> pure (Left err)
                            Right (contentChanged, mPrep) ->
                                withImmediateTransaction handle.connection $ do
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
                                                    | otherwise ->
                                                        commitDocumentUpdateInTx
                                                            validatedReq
                                                            currentTitle
                                                            currentBody
                                                            currentRev
                                                            createdAt
                                                            (fromMaybe latestPinned validatedReq.isPinned)
                                                            contentChanged
                                                            mPrep
                                        _ ->
                                            pure (Left (CorruptedData ("Duplicate primary key for document: " <> toText docId)))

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
                    eMaybePrep <- prepareUpdateRevision validatedReq currentTitle currentBody currentFormat currentRev
                    case eMaybePrep of
                        Left err -> pure (Left err)
                        Right (contentChanged, mPrep) ->
                            commitDocumentUpdateInTx
                                validatedReq
                                currentTitle
                                currentBody
                                currentRev
                                createdAt
                                (fromMaybe currentPinned validatedReq.isPinned)
                                contentChanged
                                mPrep

    prepareUpdateRevision ::
           UpdateDocumentRequest
        -> DocumentTitle
        -> DocumentBody
        -> DocumentFormat
        -> RevisionNumber
        -> IO (Either StorageError (Bool, Maybe PreparedRevision))
    prepareUpdateRevision validatedReq currentTitle currentBody currentFormat currentRev =
        let contentChanged :: Bool
            contentChanged =
                currentTitle /= validatedReq.title
                    || currentFormat /= validatedReq.format
                    || currentBody /= validatedReq.body
        in  if contentChanged
                then fmap (\ prep -> (True, Just prep)) <$> prepareNextRevision
                    currentRev
                    currentBody
                    validatedReq.title
                    validatedReq.format
                    validatedReq.body
                    validatedReq.revisionNote
                    validatedReq.snapshotLabel
                else pure (Right (False, Nothing))

    commitDocumentUpdateInTx ::
           UpdateDocumentRequest
        -> DocumentTitle
        -> DocumentBody
        -> RevisionNumber
        -> UTCTime
        -> Bool
        -> Bool
        -> Maybe PreparedRevision
        -> IO (Either StorageError Document)
    commitDocumentUpdateInTx validatedReq currentTitle currentBody currentRev createdAt nextPinned contentChanged mPrep = do
        let docDeltaBytes :: Int64
            docDeltaBytes = documentContentDeltaBytes currentTitle currentBody validatedReq.title validatedReq.body

            revAddedBytes :: Int64
            revAddedBytes = maybe 0 (preparedRevisionAddedBytes validatedReq.title) mPrep
        let totalDeltaBytes :: Int64
            totalDeltaBytes = docDeltaBytes + revAddedBytes
        eQuotaInitial <- checkRevisionAndStorageQuotaInTx
            handle.connection
            handle.quotas
            ownerId
            currentRev
            contentChanged
            totalDeltaBytes
        eQuota <- case eQuotaInitial of
            Left UserQuotaExceeded{} | totalDeltaBytes > 0 -> do
                purgedCnt <- purgeExpiredTrashIfConfiguredInTx handle.connection ownerId now
                if purgedCnt > 0
                    then checkRevisionAndStorageQuotaInTx
                        handle.connection
                        handle.quotas
                        ownerId
                        currentRev
                        contentChanged
                        totalDeltaBytes
                    else pure eQuotaInitial
            other -> pure other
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
                                { summary = DocumentSummary
                                    { id        = docId
                                    , title     = validatedReq.title
                                    , format    = validatedReq.format
                                    , folder    = validatedReq.folder
                                    , tags      = validatedReq.tags
                                    , lifecycle = DocActive nextPinned
                                    , revision  = nextRev
                                    , createdAt = createdAt
                                    , updatedAt = updatedAt
                                    }
                                , body = validatedReq.body
                                }
                        SQLite.execute
                            handle.connection
                            "UPDATE documents\
                            \ SET title = ?, body = ?, format = ?, folder = ?, is_pinned = ?, revision = ?, updated_at = ?, storage_bytes = MAX(0, storage_bytes + ?)\
                            \ WHERE id = ? AND owner_id = ?"
                            ( toText updatedDoc.title
                            , toText updatedDoc.body
                            , toText updatedDoc.format
                            , fmap toText updatedDoc.folder
                            , encodePinnedFlag updatedDoc.isPinned
                            , revisionNumberValue updatedDoc.revision
                            , formatSqliteUtcTime updatedAt
                            , totalDeltaBytes
                            , toText docId
                            , toText ownerId
                            )
                        adjustUserStorageUsageInTx handle.connection ownerId totalDeltaBytes 0 0
                        SQLite.execute
                            handle.connection
                            "DELETE FROM document_tags WHERE document_id = ?"
                            (Only (toText docId))
                        insertDocumentTags handle.connection docId updatedDoc.tags
                        when contentChanged $
                            syncDocumentLinksInTx handle.connection ownerId docId updatedDoc.format updatedDoc.body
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
        title        <- mapValidationToCorrupted "title" (mkDocumentTitle rawTitle)
        format       <- decodeFormat rawFormat
        pinned       <- decodePinnedFlag rawPinned
        rev          <- mapValidationToCorrupted "revision" (mkRevisionNumber rawRev)
        createdAt    <- parseSqliteUtcTime rawCreatedAt
        rowUpdatedAt <- parseSqliteUtcTime rawUpdatedAt
        Right (title, DocumentBody rawBody, format, pinned, rev, createdAt, rowUpdatedAt)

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
    runImmediateTx handle $ do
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
                                , lifecycle = DocActive targetPinned
                                , revision  = baseSummary.revision
                                , createdAt = baseSummary.createdAt
                                , updatedAt = baseSummary.updatedAt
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
    withOwnedDocumentInTx handle ownerId docId $ \ doc -> case doc.deletedAt of
        Just _ -> pure (Right doc)
        Nothing -> do
            let deletedAt :: UTCTime
                deletedAt = truncateToMicros now
            docBytes <- readDocumentStorageBytesInTx handle.connection ownerId docId
            SQLite.execute
                handle.connection
                "UPDATE documents SET deleted_at = ?, is_pinned = 0 WHERE id = ? AND owner_id = ?"
                (formatSqliteUtcTime deletedAt, toText docId, toText ownerId)
            SQLite.execute
                handle.connection
                "DELETE FROM document_shares WHERE document_id = ? AND owner_id = ?"
                (toText docId, toText ownerId)
            adjustUserStorageUsageInTx handle.connection ownerId (negate docBytes) docBytes 0
            pure (Right (setDocumentTrashed deletedAt doc))

-- | 指定ユーザー所有のゴミ箱内文書を稼働状態へ復元する (@deleted_at = NULL@)。
-- 冪等性を保証し、既に稼働中の文書についてはそのまま返却する。@updated_at@ は変更しない。
restoreDocument ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> IO (Either StorageError Document)
restoreDocument handle ownerId docId =
    withOwnedDocumentInTx handle ownerId docId $ \ doc -> case doc.deletedAt of
        Nothing -> pure (Right doc)
        Just _ -> do
            docBytes <- readDocumentStorageBytesInTx handle.connection ownerId docId
            SQLite.execute
                handle.connection
                "UPDATE documents SET deleted_at = NULL WHERE id = ? AND owner_id = ?"
                (toText docId, toText ownerId)
            adjustUserStorageUsageInTx handle.connection ownerId docBytes (negate docBytes) 0
            pure (Right (setDocumentRestored doc))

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
    runImmediateTx handle $ do
        rows <- SQLite.query
            handle.connection
            "SELECT deleted_at, storage_bytes FROM documents WHERE id = ? AND owner_id = ?"
            (toText docId, toText ownerId)
            :: IO [(Maybe Text, Int64)]
        case rows of
            []                   -> pure (Left (DocumentNotFound docId))
            [(Nothing, _)]       -> pure (Left (DocumentNotTrashed docId))
            [(Just{}, docBytes)] -> do
                SQLite.execute
                    handle.connection
                    "DELETE FROM documents WHERE id = ? AND owner_id = ?"
                    (toText docId, toText ownerId)
                adjustUserStorageUsageInTx handle.connection ownerId 0 (negate docBytes) 0
                pure (Right ())
            _                    -> pure (Left (CorruptedData ("Duplicate primary key for document: " <> toText docId)))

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
    catchSqliteErrors $
        retryOnRevisionConflict
            (isNothing req.baseRevision)
            3
            attemptRestoreOnce
            restoreDocumentLocked
  where
    updatedAt :: UTCTime
    updatedAt = truncateToMicros now

    attemptRestoreOnce :: IO (Either StorageError Document)
    attemptRestoreOnce = do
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
                                    eSnap <- reconstructRevisionBodyInTx
                                        handle.connection
                                        docId
                                        currentDoc.body
                                        currentDoc.revision
                                        targetRev
                                    pure (fmap (currentDoc, ) eSnap)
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
                                Right prep ->
                                    withImmediateTransaction handle.connection $ do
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
                                                        | otherwise ->
                                                            commitRevisionRestoreInTx currentDoc targetSummary targetBody prep
                                            _ ->
                                                pure (Left (CorruptedData ("Duplicate primary key for document: " <> toText docId)))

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
                            eSnap <- reconstructRevisionBodyInTx
                                handle.connection
                                docId
                                currentDoc.body
                                currentDoc.revision
                                targetRev
                            case eSnap of
                                Left err -> pure (Left err)
                                Right (targetSummary, targetBody) ->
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
                                                    Right prep ->
                                                        commitRevisionRestoreInTx currentDoc targetSummary targetBody prep

    commitRevisionRestoreInTx ::
           Document
        -> RevisionSummary
        -> DocumentBody
        -> PreparedRevision
        -> IO (Either StorageError Document)
    commitRevisionRestoreInTx currentDoc targetSummary targetBody prep = do
        let docDeltaBytes :: Int64
            docDeltaBytes = documentContentDeltaBytes currentDoc.title currentDoc.body targetSummary.title targetBody

            totalDeltaBytes :: Int64
            totalDeltaBytes = docDeltaBytes + preparedRevisionAddedBytes targetSummary.title prep
        eQuotaInitial <- checkRevisionAndStorageQuotaInTx
            handle.connection
            handle.quotas
            ownerId
            currentDoc.revision
            True
            totalDeltaBytes
        eQuota <- case eQuotaInitial of
            Left UserQuotaExceeded{} | totalDeltaBytes > 0 -> do
                purgedCnt <- purgeExpiredTrashIfConfiguredInTx handle.connection ownerId now
                if purgedCnt > 0
                    then checkRevisionAndStorageQuotaInTx
                        handle.connection
                        handle.quotas
                        ownerId
                        currentDoc.revision
                        True
                        totalDeltaBytes
                    else pure eQuotaInitial
            other -> pure other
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
                            \ SET title = ?, body = ?, format = ?, revision = ?, updated_at = ?, storage_bytes = MAX(0, storage_bytes + ?)\
                            \ WHERE id = ? AND owner_id = ?"
                            ( toText targetSummary.title
                            , toText targetBody
                            , toText targetSummary.format
                            , revisionNumberValue nextRev
                            , formatSqliteUtcTime updatedAt
                            , totalDeltaBytes
                            , toText docId
                            , toText ownerId
                            )
                        syncDocumentLinksInTx handle.connection ownerId docId targetSummary.format targetBody
                        adjustUserStorageUsageInTx handle.connection ownerId totalDeltaBytes 0 0
                        -- 並行メタデータ更新による古い folder/tags 返却を防ぐため確定行を再取得する
                        fetchDocumentInTx handle.connection ownerId docId

-- | 指定ユーザーが所有する対象文書へリンクしている稼働中他文書（バックリンク）一覧を取得する (M67 Phase 3)。
-- 対象文書が存在しないか他ユーザー所有の場合は 'DocumentNotFound' を返す。
-- ゴミ箱内の参照元文書および自己参照は除外し、更新日時降順・最大 'maxBacklinksPerQuery' 件を返す。
listDocumentBacklinks ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> IO (Either StorageError BacklinksResponse)
listDocumentBacklinks handle ownerId targetDocId =
    runReadTx handle $ do
        targetRows <- SQLite.query
            handle.connection
            "SELECT title FROM documents WHERE id = ? AND owner_id = ?"
            (toText targetDocId, toText ownerId)
            :: IO [Only Text]
        case targetRows of
            [] ->
                pure (Left (DocumentNotFound targetDocId))
            [Only rawTargetTitle] -> do
                let normTitle :: Text
                    normTitle = normalizeDocLinkTitle rawTargetTitle
                rows <-
                    if Txt.null normTitle
                        then SQLite.query
                            handle.connection
                            "SELECT d.id, d.title, d.folder, d.format, d.updated_at, MIN(l.snippet)\
                            \ FROM document_links l\
                            \ INNER JOIN documents d ON d.id = l.source_doc_id\
                            \ WHERE l.owner_id = ?\
                            \   AND d.owner_id = ?\
                            \   AND d.deleted_at IS NULL\
                            \   AND d.id != ?\
                            \   AND l.target_doc_id = ?\
                            \ GROUP BY d.id\
                            \ ORDER BY d.updated_at DESC, d.id ASC\
                            \ LIMIT ?"
                            ( toText ownerId
                            , toText ownerId
                            , toText targetDocId
                            , toText targetDocId
                            , maxBacklinksPerQuery
                            )
                            :: IO [(Text, Text, Maybe Text, Text, Text, Text)]
                        else SQLite.query
                            handle.connection
                            "SELECT d.id, d.title, d.folder, d.format, d.updated_at, MIN(l.snippet)\
                            \ FROM document_links l\
                            \ INNER JOIN documents d ON d.id = l.source_doc_id\
                            \ WHERE l.owner_id = ?\
                            \   AND d.owner_id = ?\
                            \   AND d.deleted_at IS NULL\
                            \   AND d.id != ?\
                            \   AND (l.target_doc_id = ? OR (l.target_title_norm IS NOT NULL AND l.target_title_norm = ?))\
                            \ GROUP BY d.id\
                            \ ORDER BY d.updated_at DESC, d.id ASC\
                            \ LIMIT ?"
                            ( toText ownerId
                            , toText ownerId
                            , toText targetDocId
                            , toText targetDocId
                            , normTitle
                            , maxBacklinksPerQuery
                            )
                            :: IO [(Text, Text, Maybe Text, Text, Text, Text)]
                pure $ do
                    items <- traverse decodeBacklinkRow rows
                    Right BacklinksResponse
                        { backlinks = items
                        , total     = nonNegativeLength items
                        }
            _ ->
                pure (Left (CorruptedData ("Duplicate primary key for document: " <> toText targetDocId)))
  where
    decodeBacklinkRow :: (Text, Text, Maybe Text, Text, Text, Text) -> Either StorageError BacklinkItem
    decodeBacklinkRow (rawId, rawTitle, mRawFolder, rawFormat, rawUpdatedAt, snip) = do
        srcId    <- mapValidationToCorrupted "backlink.id" (mkDocumentId rawId)
        srcTitle <- mapValidationToCorrupted "backlink.title" (mkDocumentTitle rawTitle)
        mFolder  <- traverse (mapValidationToCorrupted "backlink.folder" . mkFolderPath) mRawFolder
        srcFmt   <- mapValidationToCorrupted "backlink.format" (parseDocumentFormat rawFormat)
        updAt    <- parseSqliteUtcTime rawUpdatedAt
        Right BacklinkItem
            { id        = srcId
            , title     = srcTitle
            , folder    = mFolder
            , format    = srcFmt
            , updatedAt = updAt
            , snippet   = snip
            }

-- | 現在の UTC 時刻を用いて指定ユーザー所有の複数文書を一括更新・削除する (M66)。
batchMutateDocuments ::
       StorageHandle
    -> UserId
    -> DocumentBatchRequest
    -> IO (Either StorageError DocumentBatchResponse)
batchMutateDocuments handle ownerId req = do
    now <- getCurrentTime
    batchMutateDocumentsAt handle ownerId now req

-- | 明示的な UTC 時刻を用いて指定ユーザー所有の複数文書を単一 @BEGIN IMMEDIATE@ トランザクションで一括操作する (M66)。
-- 未存在・他ユーザー所有・対象外ステータス (稼働中限定操作に対するゴミ箱文書、ゴミ箱限定操作に対する稼働中文書) は
-- 'skippedIds' として返し、他ユーザーの文書存在有無を漏洩させない。
-- 'BatchAddTags' でいずれかの文書が 'maxTagsPerDocument' を超過する場合はトランザクション全体を原子的ロールバックする。
batchMutateDocumentsAt ::
       StorageHandle
    -> UserId
    -> UTCTime
    -> DocumentBatchRequest
    -> IO (Either StorageError DocumentBatchResponse)
batchMutateDocumentsAt handle ownerId now rawReq =
    case validateDocumentBatchRequest rawReq of
        Left err -> pure (Left (StorageValidationError err))
        Right req -> runImmediateTx handle $ do
            let requestedIds :: [DocumentId]
                requestedIds = req.documentIds
            ownedRows <- fetchOwnedRowsInChunks handle.connection ownerId requestedIds
            let eOwnedMap :: Either StorageError (Map DocumentId (Maybe Text, Int64))
                eOwnedMap = foldM insertOwnedRow Map.empty ownedRows
            case eOwnedMap of
                Left err -> pure (Left err)
                Right ownedMap -> do
                    let wantsTrashed :: Bool
                        wantsTrashed = case req.action of
                            BatchRestore         -> True
                            BatchPermanentDelete -> True
                            _                    -> False

                        partitionTarget ::
                               ([DocumentId], [DocumentId], Int64)
                            -> DocumentId
                            -> ([DocumentId], [DocumentId], Int64)
                        partitionTarget (affRev, skpRev, !bytesAcc) did =
                            case Map.lookup did ownedMap of
                                Just (mDel, docBytes)
                                    | isJust mDel == wantsTrashed ->
                                        (did : affRev, skpRev, bytesAcc + docBytes)
                                _ ->
                                    (affRev, did : skpRev, bytesAcc)

                        (affRevIds, skpRevIds, totalBytes) =
                            foldl' partitionTarget ([], [], 0) requestedIds

                        eligibleIds :: [DocumentId]
                        eligibleIds = reverse affRevIds

                        skipped :: [DocumentId]
                        skipped = reverse skpRevIds
                    if null eligibleIds
                        then pure $ Right DocumentBatchResponse
                            { affectedIds = []
                            , skippedIds  = skipped
                            }
                        else do
                            eExec <- executeBatchAction eligibleIds totalBytes req.action
                            pure $ case eExec of
                                Left err -> Left err
                                Right () -> Right DocumentBatchResponse
                                    { affectedIds = eligibleIds
                                    , skippedIds  = skipped
                                    }
  where
    maxBatchSqlChunk :: Int
    maxBatchSqlChunk = 400

    chunkBatchList :: Int -> [a] -> [[a]]
    chunkBatchList _ [] = []
    chunkBatchList size xs =
        let (hd, tl) = splitAt size xs
        in  hd : chunkBatchList size tl

    placeholdersFor :: [a] -> Text
    placeholdersFor xs = Txt.intercalate ", " (replicate (length xs) "?")

    fetchOwnedRowsInChunks ::
           SQLite.Connection
        -> UserId
        -> [DocumentId]
        -> IO [(Text, Maybe Text, Int64)]
    fetchOwnedRowsInChunks conn uid docIds =
        concat <$> mapM fetchOneChunk (chunkBatchList maxBatchSqlChunk docIds)
      where
        fetchOneChunk :: [DocumentId] -> IO [(Text, Maybe Text, Int64)]
        fetchOneChunk chunk =
            let sql :: SQLite.Query
                sql = SQLite.Query
                    ( "SELECT id, deleted_at, storage_bytes\
                      \ FROM documents\
                      \ WHERE owner_id = ? AND id IN ("
                        <> placeholdersFor chunk
                        <> ")"
                    )

                params :: [SQLite.SQLData]
                params = SQLite.SQLText (toText uid) : map (SQLite.SQLText . toText) chunk
            in  SQLite.query conn sql params

    insertOwnedRow ::
           Map DocumentId (Maybe Text, Int64)
        -> (Text, Maybe Text, Int64)
        -> Either StorageError (Map DocumentId (Maybe Text, Int64))
    insertOwnedRow acc (rawId, mDel, bytes) = do
        did <- mapValidationToCorrupted "id" (mkDocumentId rawId)
        Right (Map.insert did (mDel, bytes) acc)

    executeBatchAction :: [DocumentId] -> Int64 -> DocumentBatchAction -> IO (Either StorageError ())
    executeBatchAction eligibleIds totalBytes batchAct = case batchAct of
        BatchSetFolder mFolder -> do
            let folderParam :: SQLite.SQLData
                folderParam = maybe SQLite.SQLNull (SQLite.SQLText . toText) mFolder
            forM_ (chunkBatchList maxBatchSqlChunk eligibleIds) $ \ chunk ->
                SQLite.execute
                    handle.connection
                    ( SQLite.Query
                        ( "UPDATE documents SET folder = ?\
                          \ WHERE owner_id = ? AND deleted_at IS NULL AND id IN ("
                            <> placeholdersFor chunk
                            <> ")"
                        )
                    )
                    (folderParam : SQLite.SQLText (toText ownerId) : map (SQLite.SQLText . toText) chunk)
            pure (Right ())
        BatchAddTags addTagSet -> do
            let addTagTexts :: [Text]
                addTagTexts = map toText (tagSetToList addTagSet)

                addTagTextSet :: Set Text
                addTagTextSet = Set.fromList addTagTexts

                fetchExistingTagsByDoc :: IO (Map Text (Set Text))
                fetchExistingTagsByDoc =
                    foldM fetchTagsChunk Map.empty (chunkBatchList maxBatchSqlChunk eligibleIds)

                fetchTagsChunk :: Map Text (Set Text) -> [DocumentId] -> IO (Map Text (Set Text))
                fetchTagsChunk acc chunk = do
                    rows <- SQLite.query
                        handle.connection
                        ( SQLite.Query
                            ( "SELECT document_id, tag FROM document_tags WHERE document_id IN ("
                                <> placeholdersFor chunk
                                <> ")"
                            )
                        )
                        (map (SQLite.SQLText . toText) chunk)
                        :: IO [(Text, Text)]
                    pure $ foldl'
                        (\ m (docTxt, tgTxt) -> Map.insertWith Set.union docTxt (Set.singleton tgTxt) m)
                        acc
                        rows

                checkCapacity :: Map Text (Set Text) -> [DocumentId] -> Either StorageError ()
                checkCapacity _ [] = Right ()
                checkCapacity existingMap (did : rest) =
                    let existingSet :: Set Text
                        existingSet = Map.findWithDefault Set.empty (toText did) existingMap

                        mergedSize :: Int
                        mergedSize = Set.size (Set.union addTagTextSet existingSet)
                    in  if mergedSize > maxTagsPerDocument
                            then Left (StorageValidationError (DocumentValError (TooManyTags mergedSize maxTagsPerDocument)))
                            else checkCapacity existingMap rest

            existingMap <- fetchExistingTagsByDoc
            case checkCapacity existingMap eligibleIds of
                Left err -> pure (Left err)
                Right () -> do
                    unless (null addTagTexts) $ do
                        let tagValuesSql :: Text
                            tagValuesSql = Txt.intercalate ", " (replicate (length addTagTexts) "(?)")

                            tagParams :: [SQLite.SQLData]
                            tagParams = map SQLite.SQLText addTagTexts

                            docChunkSize :: Int
                            docChunkSize = max 1 (maxBatchSqlChunk - length addTagTexts)
                        -- 200 文書 × 50 タグを最大 10,000 クエリから単一 CROSS JOIN INSERT へ集約 (M75 RF-DB-03)
                        forM_ (chunkBatchList docChunkSize eligibleIds) $ \ docChunk -> do
                            let docValuesSql :: Text
                                docValuesSql = Txt.intercalate ", " (replicate (length docChunk) "(?)")

                                insertSql :: SQLite.Query
                                insertSql = SQLite.Query
                                    ( "WITH target_docs(id) AS (VALUES "
                                        <> docValuesSql
                                        <> "), new_tags(tag) AS (VALUES "
                                        <> tagValuesSql
                                        <> ") INSERT OR IGNORE INTO document_tags (document_id, tag)\
                                        \ SELECT target_docs.id, new_tags.tag\
                                        \ FROM target_docs CROSS JOIN new_tags"
                                    )

                                params :: [SQLite.SQLData]
                                params = map (SQLite.SQLText . toText) docChunk <> tagParams
                            SQLite.execute handle.connection insertSql params
                    pure (Right ())
        BatchRemoveTags remTagSet -> do
            let remTagTexts :: [Text]
                remTagTexts = map toText (tagSetToList remTagSet)
            unless (null remTagTexts) $ do
                let tagPlaceholders :: Text
                    tagPlaceholders = placeholdersFor remTagTexts

                    tagParams :: [SQLite.SQLData]
                    tagParams = map SQLite.SQLText remTagTexts

                    docChunkSize :: Int
                    docChunkSize = max 1 (maxBatchSqlChunk - length remTagTexts)
                forM_ (chunkBatchList docChunkSize eligibleIds) $ \ docChunk ->
                    SQLite.execute
                        handle.connection
                        ( SQLite.Query
                            ( "DELETE FROM document_tags WHERE document_id IN ("
                                <> placeholdersFor docChunk
                                <> ") AND tag IN ("
                                <> tagPlaceholders
                                <> ")"
                            )
                        )
                        (map (SQLite.SQLText . toText) docChunk <> tagParams)
            pure (Right ())
        BatchSetPinned pinned -> do
            let pinnedVal :: SQLite.SQLData
                pinnedVal = SQLite.SQLInteger (if pinned then 1 else 0)
            forM_ (chunkBatchList maxBatchSqlChunk eligibleIds) $ \ chunk ->
                SQLite.execute
                    handle.connection
                    ( SQLite.Query
                        ( "UPDATE documents SET is_pinned = ?\
                          \ WHERE owner_id = ? AND deleted_at IS NULL AND id IN ("
                            <> placeholdersFor chunk
                            <> ")"
                        )
                    )
                    (pinnedVal : SQLite.SQLText (toText ownerId) : map (SQLite.SQLText . toText) chunk)
            pure (Right ())
        BatchSoftDelete -> do
            let deletedAtTxt :: Text
                deletedAtTxt = formatSqliteUtcTime (truncateToMicros now)
            forM_ (chunkBatchList maxBatchSqlChunk eligibleIds) $ \ chunk -> do
                let idPlaceholders :: Text
                    idPlaceholders = placeholdersFor chunk

                    idParams :: [SQLite.SQLData]
                    idParams = map (SQLite.SQLText . toText) chunk
                SQLite.execute
                    handle.connection
                    ( SQLite.Query
                        ( "UPDATE documents SET deleted_at = ?, is_pinned = 0\
                          \ WHERE owner_id = ? AND deleted_at IS NULL AND id IN ("
                            <> idPlaceholders
                            <> ")"
                        )
                    )
                    (SQLite.SQLText deletedAtTxt : SQLite.SQLText (toText ownerId) : idParams)
                SQLite.execute
                    handle.connection
                    ( SQLite.Query
                        ( "DELETE FROM document_shares\
                          \ WHERE owner_id = ? AND document_id IN ("
                            <> idPlaceholders
                            <> ")"
                        )
                    )
                    (SQLite.SQLText (toText ownerId) : idParams)
            adjustUserStorageUsageInTx handle.connection ownerId (negate totalBytes) totalBytes 0
            pure (Right ())
        BatchRestore -> do
            forM_ (chunkBatchList maxBatchSqlChunk eligibleIds) $ \ chunk ->
                SQLite.execute
                    handle.connection
                    ( SQLite.Query
                        ( "UPDATE documents SET deleted_at = NULL\
                          \ WHERE owner_id = ? AND deleted_at IS NOT NULL AND id IN ("
                            <> placeholdersFor chunk
                            <> ")"
                        )
                    )
                    (SQLite.SQLText (toText ownerId) : map (SQLite.SQLText . toText) chunk)
            adjustUserStorageUsageInTx handle.connection ownerId totalBytes (negate totalBytes) 0
            pure (Right ())
        BatchPermanentDelete -> do
            forM_ (chunkBatchList maxBatchSqlChunk eligibleIds) $ \ chunk ->
                SQLite.execute
                    handle.connection
                    ( SQLite.Query
                        ( "DELETE FROM documents\
                          \ WHERE owner_id = ? AND deleted_at IS NOT NULL AND id IN ("
                            <> placeholdersFor chunk
                            <> ")"
                        )
                    )
                    (SQLite.SQLText (toText ownerId) : map (SQLite.SQLText . toText) chunk)
            adjustUserStorageUsageInTx handle.connection ownerId 0 (negate totalBytes) 0
            pure (Right ())

-- | 指定ユーザー所有のフォルダおよびその配下の子孫フォルダを単一 @BEGIN IMMEDIATE@ トランザクションで一括リネームする (M66)。
-- 変更後の子孫パスが 1 件でも 'mkFolderPath' の長さ・深さ制約を超える場合は更新前にロールバックしてエラーを返す。
renameFolder ::
       StorageHandle
    -> UserId
    -> RenameFolderRequest
    -> IO (Either StorageError FolderMutationResponse)
renameFolder handle ownerId rawReq =
    case validateRenameFolderRequest rawReq of
        Left err -> pure (Left (StorageValidationError err))
        Right req -> runImmediateTx handle $ do
            let fromTxt :: Text
                fromTxt = toText req.fromFolder

                toTxt :: Text
                toTxt = toText req.toFolder

                lowerBound :: Text
                lowerBound = fromTxt <> "/"

                upperBound :: Text
                upperBound = fromTxt <> "0"
            distinctRows <- SQLite.query
                handle.connection
                "SELECT DISTINCT folder\
                \ FROM documents\
                \ WHERE owner_id = ?\
                \   AND (folder = ? OR (folder >= ? AND folder < ?))"
                (toText ownerId, fromTxt, lowerBound, upperBound)
                :: IO [Only Text]
            let validateTargetPath :: Only Text -> Either StorageError ()
                validateTargetPath (Only oldPath) =
                    let nextPath :: Text
                        nextPath
                            | oldPath == fromTxt = toTxt
                            | otherwise          = toTxt <> Txt.drop (Txt.length fromTxt) oldPath
                    in  case mkFolderPath nextPath of
                            Left vErr -> Left (StorageValidationError vErr)
                            Right _   -> Right ()
            case traverse validateTargetPath distinctRows of
                Left err -> pure (Left err)
                Right _ -> do
                    -- SQLite の substr は 1 始まりの Unicode 文字インデックスであるため length + 1 で先頭一致後続 ("/...") を切り出す。
                    -- 単一 UPDATE で全対象行を 1 回だけ書き換えることで親パス方向への移動時における二重変換を構造的に防ぐ。
                    let suffixStart :: Int
                        suffixStart = Txt.length fromTxt + 1
                    SQLite.execute
                        handle.connection
                        "UPDATE documents\
                        \ SET folder = CASE WHEN folder = ? THEN ? ELSE ? || substr(folder, ?) END\
                        \ WHERE owner_id = ?\
                        \   AND (folder = ? OR (folder >= ? AND folder < ?))"
                        (fromTxt, toTxt, toTxt, suffixStart, toText ownerId, fromTxt, lowerBound, upperBound)
                    changed <- SQLite.changes handle.connection
                    pure (Right FolderMutationResponse { affectedCount = clampNonNegativeInt changed })

-- | 現在の UTC 時刻を用いて指定ユーザー所有のフォルダを削除 (ルート退避または配下文書ゴミ箱移動) する (M66)。
deleteFolder ::
       StorageHandle
    -> UserId
    -> DeleteFolderRequest
    -> IO (Either StorageError FolderMutationResponse)
deleteFolder handle ownerId req = do
    now <- getCurrentTime
    deleteFolderAt handle ownerId now req

-- | 明示的な UTC 時刻を用いて指定ユーザー所有のフォルダを単一 @BEGIN IMMEDIATE@ トランザクションで削除する (M66)。
deleteFolderAt ::
       StorageHandle
    -> UserId
    -> UTCTime
    -> DeleteFolderRequest
    -> IO (Either StorageError FolderMutationResponse)
deleteFolderAt handle ownerId now req = runImmediateTx handle $ do
    let folderTxt :: Text
        folderTxt = toText req.folder

        lowerBound :: Text
        lowerBound = folderTxt <> "/"

        upperBound :: Text
        upperBound = folderTxt <> "0"
    case req.mode of
        FolderDeleteMoveToRoot -> do
            SQLite.execute
                handle.connection
                "UPDATE documents\
                \ SET folder = NULL\
                \ WHERE owner_id = ?\
                \   AND (folder = ? OR (folder >= ? AND folder < ?))"
                (toText ownerId, folderTxt, lowerBound, upperBound)
            changed <- SQLite.changes handle.connection
            pure (Right FolderMutationResponse { affectedCount = clampNonNegativeInt changed })
        FolderDeleteTrashDocuments -> do
            sumRows <- SQLite.query
                handle.connection
                "SELECT COUNT(*), COALESCE(SUM(storage_bytes), 0)\
                \ FROM documents\
                \ WHERE owner_id = ?\
                \   AND deleted_at IS NULL\
                \   AND (folder = ? OR (folder >= ? AND folder < ?))"
                (toText ownerId, folderTxt, lowerBound, upperBound)
                :: IO [(Int, Int64)]
            let (targetCnt, movedBytes) = case sumRows of
                    [(c, b)] -> (c, b)
                    _        -> (0, 0)
            when (targetCnt > 0) $ do
                let deletedAtTxt :: Text
                    deletedAtTxt = formatSqliteUtcTime (truncateToMicros now)
                SQLite.execute
                    handle.connection
                    "DELETE FROM document_shares\
                    \ WHERE owner_id = ?\
                    \   AND document_id IN (\
                    \     SELECT id FROM documents\
                    \     WHERE owner_id = ?\
                    \       AND deleted_at IS NULL\
                    \       AND (folder = ? OR (folder >= ? AND folder < ?))\
                    \   )"
                    (toText ownerId, toText ownerId, folderTxt, lowerBound, upperBound)
                SQLite.execute
                    handle.connection
                    "UPDATE documents\
                    \ SET deleted_at = ?, is_pinned = 0\
                    \ WHERE owner_id = ?\
                    \   AND deleted_at IS NULL\
                    \   AND (folder = ? OR (folder >= ? AND folder < ?))"
                    (deletedAtTxt, toText ownerId, folderTxt, lowerBound, upperBound)
                adjustUserStorageUsageInTx handle.connection ownerId (negate movedBytes) movedBytes 0
            pure (Right FolderMutationResponse { affectedCount = clampNonNegativeInt targetCnt })

-- | 指定ユーザー所有の全対象文書において、指定タグを別タグへ一括リネーム・統合する (M66)。
-- 既に移行先タグを保有する文書では重複せず安全に統合され、タグ数上限を超過することはない。
renameTag ::
       StorageHandle
    -> UserId
    -> RenameTagRequest
    -> IO (Either StorageError TagMutationResponse)
renameTag handle ownerId rawReq =
    case validateRenameTagRequest rawReq of
        Left err -> pure (Left (StorageValidationError err))
        Right req -> runImmediateTx handle $ do
            let fromTxt :: Text
                fromTxt = toText req.fromTag

                toTxt :: Text
                toTxt = toText req.toTag
            SQLite.execute
                handle.connection
                "INSERT OR IGNORE INTO document_tags (document_id, tag)\
                \ SELECT dt.document_id, ?\
                \ FROM document_tags dt\
                \ INNER JOIN documents d ON d.id = dt.document_id\
                \ WHERE d.owner_id = ? AND dt.tag = ?"
                (toTxt, toText ownerId, fromTxt)
            SQLite.execute
                handle.connection
                "DELETE FROM document_tags\
                \ WHERE tag = ?\
                \   AND document_id IN (SELECT id FROM documents WHERE owner_id = ?)"
                (fromTxt, toText ownerId)
            changed <- SQLite.changes handle.connection
            pure (Right TagMutationResponse { affectedCount = clampNonNegativeInt changed })

-- | 指定ユーザー所有の全文書から指定タグを一括削除する (M66)。
deleteTag ::
       StorageHandle
    -> UserId
    -> Tag
    -> IO (Either StorageError TagMutationResponse)
deleteTag handle ownerId targetTag = runImmediateTx handle $ do
    SQLite.execute
        handle.connection
        "DELETE FROM document_tags\
        \ WHERE tag = ?\
        \   AND document_id IN (SELECT id FROM documents WHERE owner_id = ?)"
        (toText targetTag, toText ownerId)
    changed <- SQLite.changes handle.connection
    pure (Right TagMutationResponse { affectedCount = clampNonNegativeInt changed })

-- | 指定ユーザーの稼働中文書で使用されている重複なし・昇順ソート済みのタグ一覧と件数を返す。
listTags :: StorageHandle -> UserId -> IO (Either StorageError TagListResponse)
listTags handle ownerId = listTagsWithStatus handle ownerId StatusActive

-- | 指定ユーザーの指定ステータス文書で使用されている重複なし・昇順ソート済みのタグ一覧および各文書件数を単一クエリで返す。
listTagsWithStatus ::
       StorageHandle
    -> UserId
    -> DocumentStatusFilter
    -> IO (Either StorageError TagListResponse)
listTagsWithStatus handle ownerId statusFilter = catchSqliteErrors $ do
    let statusSql :: Text
        statusSql = case statusFilter of
            StatusActive  -> " AND d.deleted_at IS NULL"
            StatusTrashed -> " AND d.deleted_at IS NOT NULL"
            StatusAll     -> ""
    rows <- SQLite.query
        handle.connection
        (SQLite.Query
            ( "SELECT dt.tag, COUNT(*)"
                <> " FROM document_tags dt"
                <> " INNER JOIN documents d ON d.id = dt.document_id"
                <> " WHERE d.owner_id = ?"
                <> statusSql
                <> " GROUP BY dt.tag"
                <> " ORDER BY dt.tag ASC"
            )
        )
        (Only (toText ownerId))
        :: IO [(Text, Int)]
    pure $ do
        entries <- traverse decodeTagEntry rows
        Right TagListResponse
            { tags      = map (.tag) entries
            , tagCounts = entries
            }
  where
    decodeTagEntry :: (Text, Int) -> Either StorageError TagCountEntry
    decodeTagEntry (rawTag, cnt) = do
        tg <- mapValidationToCorrupted "tag" (mkTag rawTag)
        cntNn <- either
            (Left . CorruptedData)
            Right
            (mkNonNegativeInt cnt)
        Right TagCountEntry
            { tag   = tg
            , count = cntNn
            }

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
            totalCnt = foldl' (\ acc entry -> acc + nonNegativeIntValue entry.count) rootCnt entries
        Right FolderListResponse
            { folders      = map (.folder) entries
            , folderCounts = entries
            , rootCount    = clampNonNegativeInt rootCnt
            , totalCount   = clampNonNegativeInt totalCnt
            }

    decodeEntry :: (Text, Int) -> Either StorageError FolderCountEntry
    decodeEntry (rawFolder, cnt) = do
        fp <- mapValidationToCorrupted "folder" (mkFolderPath rawFolder)
        cntNn <- either
            (Left . CorruptedData)
            Right
            (mkNonNegativeInt cnt)
        Right FolderCountEntry
            { folder = fp
            , count  = cntNn
            }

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

fetchSearchMatchesBySummaries ::
       SQLite.Connection
    -> UserId
    -> ParsedSearchQuery
    -> [DocumentSummary]
    -> IO (Either StorageError (Map DocumentId SearchMatchInfo))
fetchSearchMatchesBySummaries _ _ _ [] = pure (Right Map.empty)
fetchSearchMatchesBySummaries conn ownerId pq summaries = do
    let placeholders :: Text
        placeholders = Txt.intercalate ", " (replicate (length summaries) "?")

        sql :: SQLite.Query
        sql = SQLite.Query
            ( "SELECT id, body FROM documents WHERE owner_id = ? AND id IN ("
                <> placeholders
                <> ")"
            )
    rows <- SQLite.query conn sql (toText ownerId : map (\ sm -> toText sm.id) summaries) :: IO [(Text, Text)]
    pure $ do
        decodedPairs <- traverse decodeBodyPair rows
        let bodyMap :: Map DocumentId Text
            bodyMap = Map.fromList decodedPairs

            matchPairs :: [(DocumentId, SearchMatchInfo)]
            matchPairs =
                [ (sm.id, info)
                | sm <- summaries
                , let bodyTxt = fromMaybe "" (Map.lookup sm.id bodyMap)
                , Just info <- [computeSearchMatchInfo pq (toText sm.title) bodyTxt sm.folder sm.tags]
                ]
        Right (Map.fromList matchPairs)
  where
    decodeBodyPair :: (Text, Text) -> Either StorageError (DocumentId, Text)
    decodeBodyPair (rawDocId, rawBody) = do
        docId <- mapValidationToCorrupted "id" (mkDocumentId rawDocId)
        Right (docId, rawBody)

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
        (["NOT EXISTS (SELECT 1 FROM document_tags dt WHERE dt.document_id = d.id)"], [])
    tagFilterClause (TagFilterTags tagSet mode) =
        case tagSetToList tagSet of
            [] -> ([], [])
            [singleTag] ->
                ( ["EXISTS (SELECT 1 FROM document_tags dt WHERE dt.document_id = d.id AND dt.tag = :tag0)"]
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
                            ( ["EXISTS (SELECT 1 FROM document_tags dt WHERE dt.document_id = d.id AND dt.tag IN (" <> placeholders <> "))"]
                            , namedTagParams
                            )
                        TagModeAnd ->
                            -- document_tags の主キーは (document_id, tag) で一意のため COUNT(*) = タグ数 が厳密 AND と同値になる
                            ( ["(SELECT COUNT(*) FROM document_tags dt WHERE dt.document_id = d.id AND dt.tag IN (" <> placeholders <> ")) = :tagCount"]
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

                        -- FTS5 転置索引 (title / body / folder) と軽量タグ索引 (document_tags) を
                        -- 非相関の LIST SUBQUERY (UNION) として 1 回評価し、本文 BLOB のフルスキャンを回避する。
                        matchExpr :: Text
                        matchExpr =
                            "d.id IN ("
                                <> "SELECT m.document_id FROM documents_fts"
                                <> " INNER JOIN document_fts_map m ON m.fts_rowid = documents_fts.rowid"
                                <> " WHERE documents_fts MATCH " <> ftsParam
                                <> " UNION "
                                <> "SELECT dt.document_id FROM document_tags dt"
                                <> " WHERE lower(dt.tag) LIKE " <> likeParam <> " ESCAPE '\\'"
                                <> ")"

                        sqlClause :: Text
                        sqlClause = if isNeg then "NOT (" <> matchExpr <> ")" else matchExpr
                    in  ([sqlClause], [ftsParam := ftsVal, likeParam := likeVal])
                else
                    -- 1〜2 文字クエリは FTS5 trigram で索引ヒットしないため、4 フィールド統一の LIKE フォールバックを行う。
                    let likeExpr :: Text
                        likeExpr =
                            "(lower(d.title) LIKE " <> likeParam <> " ESCAPE '\\'"
                                <> " OR lower(d.body) LIKE " <> likeParam <> " ESCAPE '\\'"
                                <> " OR lower(COALESCE(d.folder, '')) LIKE " <> likeParam <> " ESCAPE '\\'"
                                <> " OR EXISTS (SELECT 1 FROM document_tags dt WHERE dt.document_id = d.id AND lower(dt.tag) LIKE " <> likeParam <> " ESCAPE '\\'))"

                        sqlClause :: Text
                        sqlClause = if isNeg then "NOT " <> likeExpr else likeExpr
                    in  ([sqlClause], [likeParam := likeVal])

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
    lifecycle <- decodeDocumentLifecycle pinned mDeleted
    Right Document
        { summary = DocumentSummary
            { id        = docId
            , title     = title
            , format    = format
            , folder    = mFolder
            , tags      = tags
            , lifecycle = lifecycle
            , revision  = rev
            , createdAt = createdAt
            , updatedAt = updatedAt
            }
        , body = DocumentBody rawBody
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
    lifecycle <- decodeDocumentLifecycle pinned mDeleted
    Right DocumentSummary
        { id        = docId
        , title     = title
        , format    = format
        , folder    = mFolder
        , tags      = emptyTagSet
        , lifecycle = lifecycle
        , revision  = rev
        , createdAt = createdAt
        , updatedAt = updatedAt
        }

decodeDocumentLifecycle :: Bool -> Maybe UTCTime -> Either StorageError DocumentLifecycle
decodeDocumentLifecycle pinned mDeleted = case lifecycleFromFlags pinned mDeleted of
    Right lc -> Right lc
    Left err -> Left (CorruptedData err)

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
setDocumentTrashed deletedAt =
    withDocumentSummary (\ sm -> sm { lifecycle = DocTrashed deletedAt })

setDocumentRestored :: Document -> Document
setDocumentRestored =
    withDocumentSummary (\ sm -> sm { lifecycle = DocActive False })

utf8ByteLen :: Text -> Int64
utf8ByteLen = fromIntegral . TxtForeign.lengthWord8

documentContentDeltaBytes :: DocumentTitle -> DocumentBody -> DocumentTitle -> DocumentBody -> Int64
documentContentDeltaBytes oldTitle oldBody newTitle newBody =
    (utf8ByteLen (toText newTitle) + utf8ByteLen (toText newBody))
        - (utf8ByteLen (toText oldTitle) + utf8ByteLen (toText oldBody))

withOwnedDocumentInTx ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> (Document -> IO (Either StorageError a))
    -> IO (Either StorageError a)
withOwnedDocumentInTx handle ownerId docId action =
    runImmediateTx handle $ do
        eDoc <- fetchDocumentInTx handle.connection ownerId docId
        case eDoc of
            Left err  -> pure (Left err)
            Right doc -> action doc

retryOnRevisionConflict ::
       forall a.
       Bool
    -> Int
    -> IO (Either StorageError a)
    -> IO (Either StorageError a)
    -> IO (Either StorageError a)
retryOnRevisionConflict allowRetry retriesLeft optimisticAction lockedFallback = go retriesLeft
  where
    go :: Int -> IO (Either StorageError a)
    go !remaining = do
        eRes <- optimisticAction
        case eRes of
            Left RevisionConflict{}
                | allowRetry ->
                    if remaining > 1
                        then go (remaining - 1)
                        else lockedFallback
            other -> pure other

preparedRevisionAddedBytes :: DocumentTitle -> PreparedRevision -> Int64
preparedRevisionAddedBytes newTitle prep =
    utf8ByteLen (toText newTitle)
        + utf8ByteLen (toText prep.bodyDiff)
        + maybe 0 utf8ByteLen prep.snapshotBody

readDocumentStorageBytesInTx :: SQLite.Connection -> UserId -> DocumentId -> IO Int64
readDocumentStorageBytesInTx conn ownerId docId = do
    rows <- SQLite.query
        conn
        "SELECT storage_bytes FROM documents WHERE id = ? AND owner_id = ?"
        (toText docId, toText ownerId)
        :: IO [Only Int64]
    pure $ case rows of
        [Only bytes] -> bytes
        _            -> 0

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

-- | 追記型リビジョン番号 ('currentRev' == 既存リビジョン件数) とユーザー別総容量クォータを検証する。
-- 毎回 @SELECT COUNT(*) FROM document_revisions@ を発行せず既知の @currentRev@ で O(1) 判定する (M75 RF-DB-03)。
checkRevisionAndStorageQuotaInTx ::
       SQLite.Connection
    -> UserStorageQuotas
    -> UserId
    -> RevisionNumber
    -> Bool
    -> Int64
    -> IO (Either StorageError ())
checkRevisionAndStorageQuotaInTx conn quotas ownerId currentRev addsRevision deltaBytes
    | addsRevision && revisionNumberValue currentRev >= quotas.maxRevisionsPerDocument =
        pure $ Left $ UserQuotaExceeded
            ("Maximum revision count reached for document (" <> Txt.pack (show quotas.maxRevisionsPerDocument) <> ")")
    | deltaBytes <= 0 =
        pure (Right ())
    | otherwise = do
        currentBytes <- userStorageBytesInTx conn ownerId
        if currentBytes + deltaBytes > quotas.maxTotalStorageBytesPerUser
            then pure $ Left $ UserQuotaExceeded
                ("Maximum user storage quota exceeded (" <> Txt.pack (show quotas.maxTotalStorageBytesPerUser) <> " bytes)")
            else pure (Right ())

purgeExpiredTrashForUserWithDaysInTx :: SQLite.Connection -> UserId -> TrashRetentionDays -> UTCTime -> IO Int
purgeExpiredTrashForUserWithDaysInTx conn ownerId =
    purgeExpiredTrashForRawOwnerWithDaysInTx conn (toText ownerId)

readStorageUsageSummaryInTx ::
       SQLite.Connection
    -> UserStorageQuotas
    -> UserId
    -> IO (Either StorageError StorageUsageResponse)
readStorageUsageSummaryInTx conn quotas ownerId = do
    eRetention <- readUserTrashRetentionInTx conn ownerId
    case eRetention of
        Left err -> pure (Left err)
        Right validRetention -> do
            countRows <- SQLite.query
                conn
                "SELECT COALESCE(SUM(CASE WHEN deleted_at IS NULL THEN 1 ELSE 0 END), 0),\
                \       COALESCE(SUM(CASE WHEN deleted_at IS NOT NULL THEN 1 ELSE 0 END), 0)\
                \ FROM documents\
                \ WHERE owner_id = ?"
                (Only (toText ownerId))
                :: IO [(Int, Int)]
            let (activeDocs, trashedDocs) = case countRows of
                    [(a, t)] -> (a, t)
                    _        -> (0, 0)
            usage <- getUserStorageUsageInTx conn ownerId
            pure $ do
                maxDocsPos  <- either (Left . CorruptedData) Right (mkPositiveInt quotas.maxDocumentsPerUser)
                maxBytesPos <- either (Left . CorruptedData) Right (mkPositiveInt64 quotas.maxTotalStorageBytesPerUser)
                maxRevsPos  <- either (Left . CorruptedData) Right (mkPositiveInt quotas.maxRevisionsPerDocument)
                Right StorageUsageResponse
                    { activeDocuments             = clampNonNegativeInt activeDocs
                    , trashedDocuments            = clampNonNegativeInt trashedDocs
                    , maxDocumentsPerUser         = maxDocsPos
                    , activeBytes                 = clampNonNegativeInt64 usage.activeBytes
                    , trashedBytes                = clampNonNegativeInt64 usage.trashedBytes
                    , preferencesBytes            = clampNonNegativeInt64 usage.preferencesBytes
                    , totalBytes                  = clampNonNegativeInt64 (totalStorageBytes usage)
                    , maxTotalStorageBytesPerUser = maxBytesPos
                    , maxRevisionsPerDocument     = maxRevsPos
                    , trashRetentionDays          = validRetention
                    }
