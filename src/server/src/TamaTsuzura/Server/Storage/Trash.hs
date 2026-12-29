{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Trash
    ( -- * トランザクション内ゴミ箱保持設定・期限削除補助
      readUserTrashRetentionInTx
    , purgeExpiredTrashForRawOwnerWithDaysInTx
    , purgeExpiredTrashForUserWithDaysInTx
    , purgeExpiredTrashIfConfiguredInTx
      -- * 論理削除・復元・完全削除
    , softDeleteDocument
    , softDeleteDocumentAt
    , restoreDocument
    , permanentDeleteDocument
      -- * ゴミ箱期限削除・一括パージ
    , purgeTrashedDocuments
    , purgeTrashedDocumentsAt
    , purgeExpiredTrashForUserAt
    , purgeTrashedDocumentsByUserRetention
    , purgeTrashedDocumentsByUserRetentionAt
      -- * 使用量サマリ・ゴミ箱保持期間設定
    , getUserStorageUsageSummary
    , getUserStorageUsageSummaryAt
    , readStorageUsageSummaryInTx
    , listDocumentStorageUsage
    , listDocumentStorageUsageAt
    , updateUserTrashRetention
    , updateUserTrashRetentionAt
    , updateUserTrashRetentionResult
    , updateUserTrashRetentionResultAt
    ) where

import           Control.Monad                          (foldM, forM_, unless, when)
import           Control.Monad.Error.Class              (catchError)
import           Data.Int                               (Int64)
import           Data.Text                              (Text)
import           Data.Time.Clock                        (UTCTime, addUTCTime, getCurrentTime)
import           Database.SQLite.Simple                 (FromRow(..), Only(..), field)
import           TamaTsuzura.Common.Api
    ( DocumentStatusFilter(..)
    , ListLimit
    , ListOffset
    )
import           TamaTsuzura.Common.Auth
    ( DocumentStorageUsageListResponse
    , StorageUsageResponse(..)
    , TrashRetentionResponse(..)
    , UserId
    , validateTrashRetentionDays
    )
import           TamaTsuzura.Common.Document            (Document(..), DocumentId)
import           TamaTsuzura.Common.Quantity
    ( TrashRetentionDays
    , clampNonNegativeInt
    , clampNonNegativeInt64
    , mkPositiveInt
    , mkPositiveInt64
    , trashRetentionDaysValue
    )
import           TamaTsuzura.Common.Text                (ToText(..))
import           TamaTsuzura.Server.Storage.DocumentRow
    ( fetchDocumentInTx
    , ownerExistsInTx
    , setDocumentRestored
    , setDocumentTrashed
    )
import           TamaTsuzura.Server.Storage.Error       (StorageError(..), mapValidationToCorrupted)
import           TamaTsuzura.Server.Storage.Time
    ( trashRetentionCutoffMicros
    , truncateToMicros
    , utcTimeToUnixMicros
    )
import           TamaTsuzura.Server.Storage.Tx
    ( StorageHandle(..)
    , StorageTx
    , TxMode(..)
    , runImmediateTx
    , runReadTx
    , txChanges
    , txExecute
    , txExecute_
    , txLiftEither
    , txQuery
    , txQueryOptional
    , txQuery_
    , txThrowError
    )
import           TamaTsuzura.Server.Storage.Types       (UserStorageQuotas(..), UserStorageUsage(..), totalStorageBytes)
import           TamaTsuzura.Server.Storage.Usage
    ( adjustUserStorageUsageInTx
    , adjustUserStorageUsageRawInTx
    , getUserStorageUsageInTx
    , listDocumentStorageUsageInTx
    , readDocumentStorageBytesInTx
    )

data DeletedAndBytesRow = DeletedAndBytesRow
    { deletedAt    :: !(Maybe Int64)
    , storageBytes :: !Int64
    }

instance FromRow DeletedAndBytesRow where
    fromRow = DeletedAndBytesRow <$> field <*> field

data UserRetentionRow = UserRetentionRow
    { rawOwnerId :: !Text
    , days       :: !Int
    }

instance FromRow UserRetentionRow where
    fromRow = UserRetentionRow <$> field <*> field

data OwnerFreedBytesRow = OwnerFreedBytesRow
    { rawOwnerId :: !Text
    , freedBytes :: !Int64
    }

instance FromRow OwnerFreedBytesRow where
    fromRow = OwnerFreedBytesRow <$> field <*> field

data DocCountsRow = DocCountsRow
    { activeDocs  :: !Int
    , trashedDocs :: !Int
    }

instance FromRow DocCountsRow where
    fromRow = DocCountsRow <$> field <*> field

-- | トランザクション内で指定ユーザーの @users.trash_retention_days@ を読み取り検証する。
readUserTrashRetentionInTx :: UserId -> StorageTx m (Maybe TrashRetentionDays)
readUserTrashRetentionInTx ownerId = do
    rows <- txQuery
        "SELECT trash_retention_days FROM users WHERE id = ? LIMIT 1"
        (Only (toText ownerId))
        :: StorageTx m [Only (Maybe Int)]
    case rows of
        [] -> txThrowError (UserNotFound ownerId)
        (Only mDays : _) ->
            txLiftEither (mapValidationToCorrupted "trash_retention_days" (validateTrashRetentionDays mDays))

-- | 生の @owner_id@ テキスト・検証済み保持日数・基準時刻で期限切れゴミ箱文書を完全削除し、
-- @user_storage_usage.trashed_bytes@ を差分減算したうえで削除件数を返す。
purgeExpiredTrashForRawOwnerWithDaysInTx :: Text -> TrashRetentionDays -> UTCTime -> StorageTx 'ReadWrite Int
purgeExpiredTrashForRawOwnerWithDaysInTx rawOwnerId days now = do
    let cutoffUs :: Int64
        cutoffUs = trashRetentionCutoffMicros days now
    freedRows <- txQuery
        "SELECT COALESCE(SUM(storage_bytes), 0)\
        \ FROM documents\
        \ WHERE owner_id = ? AND deleted_at IS NOT NULL AND deleted_at <= ?"
        (rawOwnerId, cutoffUs)
        :: StorageTx 'ReadWrite [Only Int64]
    let freedBytes :: Int64
        freedBytes = case freedRows of
            [Only b] -> b
            _        -> 0
    txExecute
        "DELETE FROM documents\
        \ WHERE owner_id = ? AND deleted_at IS NOT NULL AND deleted_at <= ?"
        (rawOwnerId, cutoffUs)
    deletedCount <- txChanges
    when (freedBytes > 0) $
        adjustUserStorageUsageRawInTx rawOwnerId 0 (negate freedBytes) 0
    pure deletedCount

-- | 型付き 'UserId' 指定で期限切れゴミ箱文書を削除する。
purgeExpiredTrashForUserWithDaysInTx :: UserId -> TrashRetentionDays -> UTCTime -> StorageTx 'ReadWrite Int
purgeExpiredTrashForUserWithDaysInTx ownerId =
    purgeExpiredTrashForRawOwnerWithDaysInTx (toText ownerId)

-- | 対象ユーザーに @trash_retention_days@ が有効化されていれば期限切れゴミ箱を遅延パージし、削除件数を返す。
-- 書き込みトランザクション内で容量クォータ超過時の再試行パスとして共有する。
purgeExpiredTrashIfConfiguredInTx :: UserId -> UTCTime -> StorageTx 'ReadWrite Int
purgeExpiredTrashIfConfiguredInTx ownerId now =
    ( do
        mDays <- readUserTrashRetentionInTx ownerId
        case mDays of
            Just days -> purgeExpiredTrashForUserWithDaysInTx ownerId days now
            Nothing   -> pure 0
    ) `catchError` (\ _ -> pure 0)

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
softDeleteDocumentAt ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> UTCTime
    -> IO (Either StorageError Document)
softDeleteDocumentAt handle ownerId docId now =
    runImmediateTx handle $ do
        doc <- fetchDocumentInTx ownerId docId
        case doc.deletedAt of
            Just _ -> pure doc
            Nothing -> do
                let deletedAt :: UTCTime
                    deletedAt = truncateToMicros now
                docBytes <- readDocumentStorageBytesInTx ownerId docId
                txExecute
                    "UPDATE documents SET deleted_at = ?, is_pinned = 0 WHERE id = ? AND owner_id = ?"
                    (utcTimeToUnixMicros deletedAt, toText docId, toText ownerId)
                txExecute
                    "DELETE FROM document_shares WHERE document_id = ? AND owner_id = ?"
                    (toText docId, toText ownerId)
                adjustUserStorageUsageInTx ownerId (negate docBytes) docBytes 0
                pure (setDocumentTrashed deletedAt doc)

-- | 指定ユーザー所有のゴミ箱内文書を稼働状態へ復元する (@deleted_at = NULL@)。
restoreDocument ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> IO (Either StorageError Document)
restoreDocument handle ownerId docId =
    runImmediateTx handle $ do
        doc <- fetchDocumentInTx ownerId docId
        case doc.deletedAt of
            Nothing -> pure doc
            Just _ -> do
                docBytes <- readDocumentStorageBytesInTx ownerId docId
                txExecute
                    "UPDATE documents SET deleted_at = NULL WHERE id = ? AND owner_id = ?"
                    (toText docId, toText ownerId)
                adjustUserStorageUsageInTx ownerId docBytes (negate docBytes) 0
                pure (setDocumentRestored doc)

-- | 指定ユーザー所有のゴミ箱内文書をストレージから完全削除する。
permanentDeleteDocument ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> IO (Either StorageError ())
permanentDeleteDocument handle ownerId docId =
    runImmediateTx handle $ do
        mRow <- txQueryOptional
            ("document primary key: " <> toText docId)
            "SELECT deleted_at, storage_bytes FROM documents WHERE id = ? AND owner_id = ?"
            (toText docId, toText ownerId)
            :: StorageTx 'ReadWrite (Maybe DeletedAndBytesRow)
        case mRow of
            Nothing -> txThrowError (DocumentNotFound docId)
            Just row -> case row.deletedAt of
                Nothing -> txThrowError (DocumentNotTrashed docId)
                Just _ -> do
                    txExecute
                        "DELETE FROM documents WHERE id = ? AND owner_id = ?"
                        (toText docId, toText ownerId)
                    adjustUserStorageUsageInTx ownerId 0 (negate row.storageBytes) 0

-- | 指定日数以上ゴミ箱にある文書を全ユーザー横断で完全削除する (管理 CLI 向け)。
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

        cutoffUs :: Int64
        cutoffUs = utcTimeToUnixMicros cutoff
    in  runImmediateTx handle $ do
            freedByOwner <-
                if clampedDays == 0
                    then txQuery_
                        "SELECT owner_id, COALESCE(SUM(storage_bytes), 0)\
                        \ FROM documents\
                        \ WHERE deleted_at IS NOT NULL\
                        \ GROUP BY owner_id"
                        :: StorageTx 'ReadWrite [OwnerFreedBytesRow]
                    else txQuery
                        "SELECT owner_id, COALESCE(SUM(storage_bytes), 0)\
                        \ FROM documents\
                        \ WHERE deleted_at IS NOT NULL AND deleted_at <= ?\
                        \ GROUP BY owner_id"
                        (Only cutoffUs)
                        :: StorageTx 'ReadWrite [OwnerFreedBytesRow]
            if clampedDays == 0
                then txExecute_ "DELETE FROM documents WHERE deleted_at IS NOT NULL"
                else txExecute
                    "DELETE FROM documents WHERE deleted_at IS NOT NULL AND deleted_at <= ?"
                    (Only cutoffUs)
            deletedCount <- txChanges
            forM_ freedByOwner $ \ row ->
                adjustUserStorageUsageRawInTx row.rawOwnerId 0 (negate row.freedBytes) 0
            pure deletedCount

-- | 明示的な現在時刻基準で、指定ユーザーの期限切れゴミ箱文書を遅延パージする (CGI 互換・読み取り優先)。
purgeExpiredTrashForUserAt :: StorageHandle -> UserId -> UTCTime -> IO (Either StorageError Int)
purgeExpiredTrashForUserAt handle ownerId now = do
    eProbe <- runReadTx handle $ do
        mRetention <- readUserTrashRetentionInTx ownerId
        case mRetention of
            Nothing -> pure False
            Just days -> do
                let cutoffUs :: Int64
                    cutoffUs = trashRetentionCutoffMicros days now
                expiredRows <- txQuery
                    "SELECT 1 FROM documents WHERE owner_id = ? AND deleted_at IS NOT NULL AND deleted_at <= ? LIMIT 1"
                    (toText ownerId, cutoffUs)
                    :: StorageTx 'ReadOnly [Only Int]
                pure (not (null expiredRows))
    case eProbe of
        Left err    -> pure (Left err)
        Right False -> pure (Right 0)
        Right True  -> runImmediateTx handle $ do
            mRetention <- readUserTrashRetentionInTx ownerId
            case mRetention of
                Nothing   -> pure 0
                Just days -> purgeExpiredTrashForUserWithDaysInTx ownerId days now

-- | 各ユーザーの @trash_retention_days@ 設定に基づき期限切れゴミ箱文書を全ユーザー横断で完全削除する。
purgeTrashedDocumentsByUserRetention :: StorageHandle -> IO (Either StorageError Int)
purgeTrashedDocumentsByUserRetention handle = do
    now <- getCurrentTime
    purgeTrashedDocumentsByUserRetentionAt handle now

-- | 明示的な現在時刻基準で、各ユーザーの @trash_retention_days@ 設定に基づき期限切れゴミ箱文書を完全削除する。
purgeTrashedDocumentsByUserRetentionAt :: StorageHandle -> UTCTime -> IO (Either StorageError Int)
purgeTrashedDocumentsByUserRetentionAt handle now =
    runImmediateTx handle $ do
        userRows <- txQuery_
            "SELECT id, trash_retention_days FROM users WHERE trash_retention_days IS NOT NULL ORDER BY id ASC"
            :: StorageTx 'ReadWrite [UserRetentionRow]
        foldM purgeOne 0 userRows
  where
    purgeOne :: Int -> UserRetentionRow -> StorageTx 'ReadWrite Int
    purgeOne !acc row = do
        mValidDays <- txLiftEither $
            mapValidationToCorrupted "trash_retention_days" (validateTrashRetentionDays (Just row.days))
        case mValidDays of
            Nothing -> pure acc
            Just validDays -> do
                deletedCount <- purgeExpiredTrashForRawOwnerWithDaysInTx row.rawOwnerId validDays now
                pure (acc + deletedCount)

-- | 現在時刻基準で期限切れゴミ箱を遅延パージしたうえで、指定ユーザーのストレージ使用量サマリを取得する。
getUserStorageUsageSummary :: StorageHandle -> UserId -> IO (Either StorageError StorageUsageResponse)
getUserStorageUsageSummary handle ownerId = do
    now <- getCurrentTime
    getUserStorageUsageSummaryAt handle ownerId now

-- | 明示的な現在時刻基準で期限切れゴミ箱を遅延パージし、指定ユーザーのストレージ使用量サマリを取得する。
getUserStorageUsageSummaryAt ::
       StorageHandle
    -> UserId
    -> UTCTime
    -> IO (Either StorageError StorageUsageResponse)
getUserStorageUsageSummaryAt handle ownerId now = do
    ePurged <- purgeExpiredTrashForUserAt handle ownerId now
    case ePurged of
        Left err -> pure (Left err)
        Right _  -> runReadTx handle (readStorageUsageSummaryInTx handle.quotas ownerId)

-- | 現在時刻基準で期限切れゴミ箱を遅延パージ (ゴミ箱対象時) したうえで、
-- 指定ユーザーの文書別ストレージ使用量ランキング (過去リビジョン含む) を取得する。
listDocumentStorageUsage ::
       StorageHandle
    -> UserId
    -> DocumentStatusFilter
    -> ListLimit
    -> ListOffset
    -> IO (Either StorageError DocumentStorageUsageListResponse)
listDocumentStorageUsage handle ownerId statusFilter limit offset = do
    now <- getCurrentTime
    listDocumentStorageUsageAt handle ownerId statusFilter limit offset now

-- | 明示的な現在時刻基準で、指定ユーザーの文書別ストレージ使用量ランキングを取得する。
-- @statusFilter == StatusActive@ の場合はゴミ箱パージ照会すらスキップし純粋な単一読み取りトランザクションのみ実行する。
listDocumentStorageUsageAt ::
       StorageHandle
    -> UserId
    -> DocumentStatusFilter
    -> ListLimit
    -> ListOffset
    -> UTCTime
    -> IO (Either StorageError DocumentStorageUsageListResponse)
listDocumentStorageUsageAt handle ownerId statusFilter limit offset now = do
    ePre <- case statusFilter of
        StatusActive -> pure (Right 0)
        _            -> purgeExpiredTrashForUserAt handle ownerId now
    case ePre of
        Left err -> pure (Left err)
        Right _  -> runReadTx handle (listDocumentStorageUsageInTx ownerId statusFilter limit offset)

-- | 指定ユーザーのゴミ箱自動期限削除の保持日数を更新し、最新の使用量サマリを返す (旧互換・管理用)。
updateUserTrashRetention ::
       StorageHandle
    -> UserId
    -> Maybe TrashRetentionDays
    -> IO (Either StorageError StorageUsageResponse)
updateUserTrashRetention handle ownerId mRetentionDays = do
    now <- getCurrentTime
    updateUserTrashRetentionAt handle ownerId mRetentionDays now

-- | 明示的な現在時刻基準で指定ユーザーのゴミ箱自動期限削除設定を更新し、最新の使用量サマリを返す (旧互換・決定論テスト用)。
updateUserTrashRetentionAt ::
       StorageHandle
    -> UserId
    -> Maybe TrashRetentionDays
    -> UTCTime
    -> IO (Either StorageError StorageUsageResponse)
updateUserTrashRetentionAt handle ownerId validRetention now =
    runImmediateTx handle $ do
        _ <- updateUserTrashRetentionInTx ownerId validRetention now
        readStorageUsageSummaryInTx handle.quotas ownerId

-- | 指定ユーザーのゴミ箱自動期限削除の保持日数を更新し、更新後の設定値と即時削除件数を返す (M80 RF-API-05)。
updateUserTrashRetentionResult ::
       StorageHandle
    -> UserId
    -> Maybe TrashRetentionDays
    -> IO (Either StorageError TrashRetentionResponse)
updateUserTrashRetentionResult handle ownerId mRetentionDays = do
    now <- getCurrentTime
    updateUserTrashRetentionResultAt handle ownerId mRetentionDays now

-- | 明示的な現在時刻基準で指定ユーザーのゴミ箱自動期限削除設定を更新し、
-- 更新後の設定値と即時削除件数 ('TrashRetentionResponse') を返す (決定論テスト対応)。
updateUserTrashRetentionResultAt ::
       StorageHandle
    -> UserId
    -> Maybe TrashRetentionDays
    -> UTCTime
    -> IO (Either StorageError TrashRetentionResponse)
updateUserTrashRetentionResultAt handle ownerId validRetention now =
    runImmediateTx handle $ do
        purged <- updateUserTrashRetentionInTx ownerId validRetention now
        pure TrashRetentionResponse
            { trashRetentionDays = validRetention
            , purgedCount        = clampNonNegativeInt purged
            }

updateUserTrashRetentionInTx ::
       UserId
    -> Maybe TrashRetentionDays
    -> UTCTime
    -> StorageTx 'ReadWrite Int
updateUserTrashRetentionInTx ownerId validRetention now = do
    exists <- ownerExistsInTx ownerId
    unless exists $
        txThrowError (UserNotFound ownerId)
    txExecute
        "UPDATE users SET trash_retention_days = ?, updated_at = ? WHERE id = ?"
        ( fmap trashRetentionDaysValue validRetention
        , utcTimeToUnixMicros (truncateToMicros now)
        , toText ownerId
        )
    case validRetention of
        Nothing   -> pure 0
        Just days -> purgeExpiredTrashForUserWithDaysInTx ownerId days now

readStorageUsageSummaryInTx :: UserStorageQuotas -> UserId -> StorageTx m StorageUsageResponse
readStorageUsageSummaryInTx quotas ownerId = do
    validRetention <- readUserTrashRetentionInTx ownerId
    countRows <- txQuery
        "SELECT COALESCE(SUM(CASE WHEN deleted_at IS NULL THEN 1 ELSE 0 END), 0),\
        \       COALESCE(SUM(CASE WHEN deleted_at IS NOT NULL THEN 1 ELSE 0 END), 0)\
        \ FROM documents\
        \ WHERE owner_id = ?"
        (Only (toText ownerId))
        :: StorageTx m [DocCountsRow]
    let (activeDocs, trashedDocs) = case countRows of
            [row] -> (row.activeDocs, row.trashedDocs)
            _     -> (0, 0)
    usage <- getUserStorageUsageInTx ownerId
    txLiftEither $ do
        maxDocsPos  <- either (Left . CorruptedData) Right (mkPositiveInt quotas.maxDocumentsPerUser)
        maxBytesPos <- either (Left . CorruptedData) Right (mkPositiveInt64 quotas.maxTotalStorageBytesPerUser)
        maxRevsPos  <- either (Left . CorruptedData) Right (mkPositiveInt quotas.maxRevisionsPerDocument)
        Right StorageUsageResponse
            { activeDocuments             = clampNonNegativeInt activeDocs
            , trashedDocuments            = clampNonNegativeInt trashedDocs
            , maxDocumentsPerUser         = maxDocsPos
            , activeBytes                 = clampNonNegativeInt64 usage.activeBytes
            , trashedBytes                = clampNonNegativeInt64 usage.trashedBytes
            , preferencesBytes            = clampNonNegativeInt64 (usage.preferencesBytes + usage.templatesBytes)
            , totalBytes                  = clampNonNegativeInt64 (totalStorageBytes usage)
            , maxTotalStorageBytesPerUser = maxBytesPos
            , maxRevisionsPerDocument     = maxRevsPos
            , trashRetentionDays          = validRetention
            }
