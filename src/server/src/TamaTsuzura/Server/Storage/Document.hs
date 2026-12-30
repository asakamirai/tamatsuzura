{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Document
    ( -- * 文書 CRUD (所有者分離)
      createDocument
    , createDocumentAt
    , createDocumentWithIdempotency
    , createDocumentWithIdempotencyStatus
    , getDocument
    , updateDocument
    , updateDocumentAt
    , setDocumentPinned
    ) where

import           Control.Monad                          (forM_, unless, void, when)
import           Control.Monad.Error.Class              (catchError)
import           Control.Monad.IO.Class                 (liftIO)
import           Data.Int                               (Int64)
import qualified Data.Map.Strict                        as Map
import           Data.Maybe                             (fromMaybe, isNothing)
import           Data.Text                              (Text)
import           Data.Time.Clock                        (UTCTime, getCurrentTime)
import qualified Data.UUID                              as UUID
import qualified Data.UUID.V4                           as UUID4
import           Database.SQLite.Simple                 (FromRow(..), Only(..), field)
import qualified Database.SQLite.Simple                 as SQLite
import           TamaTsuzura.Common.Api
    ( CreateDocumentRequest(..)
    , UpdateDocumentRequest(..)
    , validateCreateDocumentRequest
    , validateUpdateDocumentRequest
    )
import           TamaTsuzura.Common.Auth                (UserId, validateTrashRetentionDays)
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat
    , DocumentId
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , DocumentTitle
    , RevisionNumber
    , emptyTagSet
    , initialRevisionNumber
    , mkDocumentId
    , mkDocumentTitle
    , mkRevisionNumber
    , revisionNumberValue
    )
import           TamaTsuzura.Common.Text                (ToText(..))
import           TamaTsuzura.Server.Storage.DocumentRow
    ( SummaryDbRow
    , decodeFormat
    , decodePinnedFlag
    , decodeSummaryBase
    , documentExistsInTx
    , encodePinnedFlag
    , fetchDocumentInTx
    , fetchTagsByDocumentIdsInTx
    , insertDocumentTagsInTx
    )
import           TamaTsuzura.Server.Storage.Error       (QuotaKind(..), StorageError(..), mapValidationToCorrupted)
import           TamaTsuzura.Server.Storage.IndexSync
    ( PreparedDocumentLinks
    , prepareDocumentLinks
    , preparedDocumentLinksBytes
    , readDocumentLinksBytesInTx
    , replaceDocumentLinksInTx
    )
import           TamaTsuzura.Server.Storage.Revision
    ( PreparedRevision
    , insertInitialRevisionInTx
    , insertPreparedRevisionInTx
    , prepareNextRevision
    , preparedRevisionAddedBytes
    )
import           TamaTsuzura.Server.Storage.Time
    ( truncateToMicros
    , unixMicrosToUtcTime
    , utcTimeToUnixMicros
    )
import           TamaTsuzura.Server.Storage.Trash
    ( purgeExpiredTrashForUserWithDaysInTx
    , purgeExpiredTrashIfConfiguredInTx
    )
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
    , txQueryOptional
    , txThrowError
    , withOptimisticRetry
    )
import           TamaTsuzura.Server.Storage.Usage
    ( adjustUserStorageUsageInTx
    , checkCreateQuotaInTx
    , checkRevisionAndStorageQuotaInTx
    , documentContentDeltaBytes
    , revisionMetadataBytes
    , utf8ByteLen
    )

data UpdateTargetDbRow = UpdateTargetDbRow
    { title     :: !Text
    , body      :: !Text
    , format    :: !Text
    , isPinned  :: !Int
    , revision  :: !Int
    , createdAt :: !Int64
    , updatedAt :: !Int64
    , deletedAt :: !(Maybe Int64)
    }

instance FromRow UpdateTargetDbRow where
    fromRow =
        UpdateTargetDbRow
            <$> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field

data UpdateRecheckDbRow = UpdateRecheckDbRow
    { revision  :: !Int
    , updatedAt :: !Int64
    , deletedAt :: !(Maybe Int64)
    , isPinned  :: !Int
    }

instance FromRow UpdateRecheckDbRow where
    fromRow = UpdateRecheckDbRow <$> field <*> field <*> field <*> field

data UpdateTargetSnapshot = UpdateTargetSnapshot
    { title     :: !DocumentTitle
    , body      :: !DocumentBody
    , format    :: !DocumentFormat
    , isPinned  :: !Bool
    , revision  :: !RevisionNumber
    , createdAt :: !UTCTime
    , updatedAt :: !UTCTime
    }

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
createDocumentWithIdempotency handle ownerId mClientReqId req =
    (fmap . fmap) fst (createDocumentWithIdempotencyStatus handle ownerId mClientReqId req)

-- | 任意の冪等キー (@Idempotency-Key@) を用いて指定ユーザー所有の文書を新規作成し、
-- 新規作成されたか ('True')・既存文書の冪等再送か ('False') を併せて返す (M80 RF-API-05)。
createDocumentWithIdempotencyStatus ::
       StorageHandle
    -> UserId
    -> Maybe Text
    -> CreateDocumentRequest
    -> IO (Either StorageError (Document, Bool))
createDocumentWithIdempotencyStatus handle ownerId mClientReqId req = do
    rawUuid <- UUID4.nextRandom
    now <- getCurrentTime
    case mkDocumentId (UUID.toText rawUuid) of
        Left err    -> pure (Left (StorageValidationError err))
        Right docId -> createDocumentWithIdempotencyAt handle ownerId docId now mClientReqId req

-- | 明示的に指定した所有者 'UserId'・'DocumentId'・作成日時を用いて文書を新規作成する。
createDocumentAt ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> UTCTime
    -> CreateDocumentRequest
    -> IO (Either StorageError Document)
createDocumentAt handle ownerId docId now req =
    (fmap . fmap) fst (createDocumentWithIdempotencyAt handle ownerId docId now Nothing req)

createDocumentWithIdempotencyAt ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> UTCTime
    -> Maybe Text
    -> CreateDocumentRequest
    -> IO (Either StorageError (Document, Bool))
createDocumentWithIdempotencyAt handle ownerId docId now mClientReqId req =
    case validateCreateDocumentRequest req of
        Left err -> pure (Left (StorageValidationError err))
        Right validatedReq ->
            runImmediateTx handle $ do
                retentionRows <- txQuery
                    "SELECT trash_retention_days FROM users WHERE id = ? LIMIT 1"
                    (Only (toText ownerId))
                    :: StorageTx 'ReadWrite [Only (Maybe Int)]
                mRetentionDays <- case retentionRows of
                    []             -> txThrowError (UserNotFound ownerId)
                    (Only mR : _)  -> pure mR
                mExistingByKey <- case mClientReqId of
                    Nothing -> pure Nothing
                    Just reqKey -> do
                        mKeyRow <- txQueryOptional
                            ("client_request_id for owner: " <> toText ownerId)
                            "SELECT id FROM documents WHERE owner_id = ? AND client_request_id = ?"
                            (toText ownerId, reqKey)
                            :: StorageTx 'ReadWrite (Maybe (Only Text))
                        case mKeyRow of
                            Nothing -> pure Nothing
                            Just (Only existingRawId) -> do
                                existingId <- txLiftEither (mapValidationToCorrupted "id" (mkDocumentId existingRawId))
                                Just <$> fetchDocumentInTx ownerId existingId
                case mExistingByKey of
                    Just existingDoc -> pure (existingDoc, False)
                    Nothing -> do
                        exists <- documentExistsInTx docId
                        when exists $
                            txThrowError (DocumentIdAlreadyExists docId)
                        validRetention <- txLiftEither $
                            mapValidationToCorrupted "trash_retention_days" (validateTrashRetentionDays mRetentionDays)
                        forM_ validRetention $ \ days ->
                            void (purgeExpiredTrashForUserWithDaysInTx ownerId days now)
                        let preparedLinks :: PreparedDocumentLinks
                            preparedLinks = prepareDocumentLinks validatedReq.format validatedReq.body

                            initialAddedBytes :: Int64
                            initialAddedBytes =
                                utf8ByteLen (toText validatedReq.title) * 2
                                    + utf8ByteLen (toText validatedReq.body)
                                    + revisionMetadataBytes
                                        (fmap toText validatedReq.revisionNote)
                                        (fmap toText validatedReq.snapshotLabel)
                                    + preparedDocumentLinksBytes preparedLinks
                        checkCreateQuotaInTx handle.quotas ownerId initialAddedBytes
                        let timestamp :: UTCTime
                            timestamp = truncateToMicros now

                            timestampUs :: Int64
                            timestampUs = utcTimeToUnixMicros timestamp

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
                        txExecute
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
                              , timestampUs
                              , timestampUs
                              , mClientReqId
                              , initialAddedBytes
                              )
                            )
                        insertDocumentTagsInTx ownerId docId newDoc.tags
                        _ <- insertInitialRevisionInTx
                            docId
                            newDoc.title
                            newDoc.format
                            newDoc.body
                            validatedReq.revisionNote
                            validatedReq.snapshotLabel
                            timestamp
                        replaceDocumentLinksInTx ownerId docId preparedLinks
                        adjustUserStorageUsageInTx ownerId initialAddedBytes 0 0
                        pure (newDoc, True)

-- | 指定ユーザーが所有する文書 (本文・タグ含む) を ID で取得する。
getDocument ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> IO (Either StorageError Document)
getDocument handle ownerId docId =
    runReadTx handle (fetchDocumentInTx ownerId docId)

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
                    withOptimisticRetry
                        allowRetry
                        3
                        (attemptUpdateOnce validatedReq)
                        (updateDocumentLocked validatedReq)
  where
    updatedAt :: UTCTime
    updatedAt = truncateToMicros now

    attemptUpdateOnce :: UpdateDocumentRequest -> IO (Either StorageError Document)
    attemptUpdateOnce validatedReq = do
        eSnap <- runReadTx handle readTargetSnapshotInTx
        case eSnap of
            Left err -> pure (Left err)
            Right snap ->
                case checkOptimisticLock validatedReq snap.revision snap.updatedAt of
                    Left lockErr -> pure (Left lockErr)
                    Right () -> do
                        eMaybePrep <- prepareUpdateRevision validatedReq snap
                        case eMaybePrep of
                            Left err -> pure (Left err)
                            Right (contentChanged, mPrep) ->
                                runImmediateTx handle $ do
                                    mRecheck <- txQueryOptional
                                        ("document primary key: " <> toText docId)
                                        "SELECT revision, updated_at, deleted_at, is_pinned FROM documents WHERE id = ? AND owner_id = ?"
                                        (toText docId, toText ownerId)
                                        :: StorageTx 'ReadWrite (Maybe UpdateRecheckDbRow)
                                    case mRecheck of
                                        Nothing -> txThrowError (DocumentNotFound docId)
                                        Just recheck -> case recheck.deletedAt of
                                            Just _ -> txThrowError (DocumentInTrash docId)
                                            Nothing -> do
                                                latestRev <- txLiftEither (mapValidationToCorrupted "revision" (mkRevisionNumber recheck.revision))
                                                latestUpdatedAt <- txLiftEither (unixMicrosToUtcTime recheck.updatedAt)
                                                latestPinned <- txLiftEither (decodePinnedFlag recheck.isPinned)
                                                recheckOptimisticLock validatedReq snap latestRev latestUpdatedAt
                                                commitDocumentUpdateInTx
                                                    validatedReq
                                                    snap
                                                    (fromMaybe latestPinned validatedReq.isPinned)
                                                    contentChanged
                                                    mPrep

    recheckOptimisticLock ::
           UpdateDocumentRequest
        -> UpdateTargetSnapshot
        -> RevisionNumber
        -> UTCTime
        -> StorageTx 'ReadWrite ()
    recheckOptimisticLock validatedReq snap latestRev latestUpdatedAt
        | latestUpdatedAt /= snap.updatedAt
        , Nothing <- validatedReq.baseRevision
        , Just expectedUpdatedAt <- validatedReq.baseUpdatedAt =
            txThrowError (UpdatedAtConflict docId (truncateToMicros expectedUpdatedAt) latestUpdatedAt)
        | latestRev /= snap.revision =
            txThrowError (RevisionConflict docId (fromMaybe snap.revision validatedReq.baseRevision) latestRev)
        | latestUpdatedAt /= snap.updatedAt
        , Just expectedUpdatedAt <- validatedReq.baseUpdatedAt =
            txThrowError (UpdatedAtConflict docId (truncateToMicros expectedUpdatedAt) latestUpdatedAt)
        | otherwise = pure ()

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

    updateDocumentLocked :: UpdateDocumentRequest -> IO (Either StorageError Document)
    updateDocumentLocked validatedReq = runImmediateTx handle $ do
        snap <- readTargetSnapshotInTx
        (contentChanged, mPrep) <- liftIO (prepareUpdateRevision validatedReq snap) >>= txLiftEither
        commitDocumentUpdateInTx
            validatedReq
            snap
            (fromMaybe snap.isPinned validatedReq.isPinned)
            contentChanged
            mPrep

    prepareUpdateRevision ::
           UpdateDocumentRequest
        -> UpdateTargetSnapshot
        -> IO (Either StorageError (Bool, Maybe PreparedRevision))
    prepareUpdateRevision validatedReq snap =
        let contentChanged :: Bool
            contentChanged =
                snap.title /= validatedReq.title
                    || snap.format /= validatedReq.format
                    || snap.body /= validatedReq.body
        in  if contentChanged
                then fmap (\ prep -> (True, Just prep)) <$> prepareNextRevision
                    snap.revision
                    snap.body
                    validatedReq.title
                    validatedReq.format
                    validatedReq.body
                    validatedReq.revisionNote
                    validatedReq.snapshotLabel
                else pure (Right (False, Nothing))

    commitDocumentUpdateInTx ::
           UpdateDocumentRequest
        -> UpdateTargetSnapshot
        -> Bool
        -> Bool
        -> Maybe PreparedRevision
        -> StorageTx 'ReadWrite Document
    commitDocumentUpdateInTx validatedReq snap nextPinned contentChanged mPrep = do
        (mPreparedLinks, linkDeltaBytes) <-
            if contentChanged
                then do
                    oldLinkBytes <- readDocumentLinksBytesInTx docId
                    let preparedLinks :: PreparedDocumentLinks
                        preparedLinks = prepareDocumentLinks validatedReq.format validatedReq.body
                    pure (Just preparedLinks, preparedDocumentLinksBytes preparedLinks - oldLinkBytes)
                else pure (Nothing, 0)
        let docDeltaBytes :: Int64
            docDeltaBytes = documentContentDeltaBytes snap.title snap.body validatedReq.title validatedReq.body

            revAddedBytes :: Int64
            revAddedBytes = maybe 0 (preparedRevisionAddedBytes validatedReq.title) mPrep

            totalDeltaBytes :: Int64
            totalDeltaBytes = docDeltaBytes + revAddedBytes + linkDeltaBytes
        checkQuotaWithTrashPurge snap.revision contentChanged totalDeltaBytes
        nextRev <- case mPrep of
            Nothing -> pure snap.revision
            Just prep -> snd <$> insertPreparedRevisionInTx
                docId
                snap.revision
                validatedReq.title
                validatedReq.format
                updatedAt
                prep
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
                    , createdAt = snap.createdAt
                    , updatedAt = updatedAt
                    }
                , body = validatedReq.body
                }
        txExecute
            "UPDATE documents\
            \ SET title = ?, body = ?, format = ?, folder = ?, is_pinned = ?, revision = ?, updated_at = ?, storage_bytes = MAX(0, storage_bytes + ?)\
            \ WHERE id = ? AND owner_id = ?"
            ( toText updatedDoc.title
            , toText updatedDoc.body
            , toText updatedDoc.format
            , fmap toText updatedDoc.folder
            , encodePinnedFlag updatedDoc.isPinned
            , revisionNumberValue updatedDoc.revision
            , utcTimeToUnixMicros updatedAt
            , totalDeltaBytes
            , toText docId
            , toText ownerId
            )
        adjustUserStorageUsageInTx ownerId totalDeltaBytes 0 0
        txExecute
            "DELETE FROM document_tags WHERE document_id = ? AND owner_id = ?"
            (toText docId, toText ownerId)
        insertDocumentTagsInTx ownerId docId updatedDoc.tags
        forM_ mPreparedLinks (replaceDocumentLinksInTx ownerId docId)
        pure updatedDoc

    checkQuotaWithTrashPurge :: RevisionNumber -> Bool -> Int64 -> StorageTx 'ReadWrite ()
    checkQuotaWithTrashPurge currentRev contentChanged totalDeltaBytes =
        checkRevisionAndStorageQuotaInTx handle.quotas ownerId docId currentRev contentChanged totalDeltaBytes
            `catchError` \ err -> case err of
                UserQuotaExceeded QuotaTotalStorageBytes{} | totalDeltaBytes > 0 -> do
                    purgedCnt <- purgeExpiredTrashIfConfiguredInTx ownerId now
                    if purgedCnt > 0
                        then checkRevisionAndStorageQuotaInTx handle.quotas ownerId docId currentRev contentChanged totalDeltaBytes
                        else txThrowError err
                _ -> txThrowError err

    readTargetSnapshotInTx :: StorageTx m UpdateTargetSnapshot
    readTargetSnapshotInTx = do
        mRow <- txQueryOptional
            ("document primary key: " <> toText docId)
            "SELECT title, body, format, is_pinned, revision, created_at, updated_at, deleted_at\
            \ FROM documents\
            \ WHERE id = ? AND owner_id = ?"
            (toText docId, toText ownerId)
            :: StorageTx m (Maybe UpdateTargetDbRow)
        case mRow of
            Nothing -> txThrowError (DocumentNotFound docId)
            Just row -> case row.deletedAt of
                Just _  -> txThrowError (DocumentInTrash docId)
                Nothing -> txLiftEither (decodeUpdateTarget row)

    decodeUpdateTarget :: UpdateTargetDbRow -> Either StorageError UpdateTargetSnapshot
    decodeUpdateTarget row = do
        title        <- mapValidationToCorrupted "title" (mkDocumentTitle row.title)
        format       <- decodeFormat row.format
        pinned       <- decodePinnedFlag row.isPinned
        rev          <- mapValidationToCorrupted "revision" (mkRevisionNumber row.revision)
        createdAt    <- unixMicrosToUtcTime row.createdAt
        rowUpdatedAt <- unixMicrosToUtcTime row.updatedAt
        Right UpdateTargetSnapshot
            { title     = title
            , body      = DocumentBody row.body
            , format    = format
            , isPinned  = pinned
            , revision  = rev
            , createdAt = createdAt
            , updatedAt = rowUpdatedAt
            }

-- | 指定ユーザー所有の稼働中文書のピン留め状態 (@is_pinned@) のみを軽量に更新する。
setDocumentPinned ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> Bool
    -> IO (Either StorageError DocumentSummary)
setDocumentPinned handle ownerId docId targetPinned =
    runImmediateTx handle $ do
        mRow <- txQueryOptional
            ("document primary key: " <> toText docId)
            "SELECT id, title, format, folder, is_pinned, revision, created_at, updated_at, deleted_at\
            \ FROM documents\
            \ WHERE id = ? AND owner_id = ?"
            (toText docId, toText ownerId)
            :: StorageTx 'ReadWrite (Maybe SummaryDbRow)
        case mRow of
            Nothing -> txThrowError (DocumentNotFound docId)
            Just row -> do
                baseSummary <- txLiftEither (decodeSummaryBase row)
                case baseSummary.deletedAt of
                    Just _ -> txThrowError (DocumentInTrash docId)
                    Nothing -> do
                        unless (baseSummary.isPinned == targetPinned) $
                            txExecute
                                "UPDATE documents SET is_pinned = ? WHERE id = ? AND owner_id = ?"
                                (encodePinnedFlag targetPinned, toText docId, toText ownerId)
                        tagMap <- fetchTagsByDocumentIdsInTx [docId]
                        pure baseSummary
                            { tags      = fromMaybe emptyTagSet (Map.lookup docId tagMap)
                            , lifecycle = DocActive targetPinned
                            }
