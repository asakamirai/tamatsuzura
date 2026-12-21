{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Organize
    ( -- * 文書一括操作
      batchMutateDocuments
    , batchMutateDocumentsAt
      -- * フォルダ・タグ管理
    , renameFolder
    , deleteFolder
    , deleteFolderAt
    , renameTag
    , deleteTag
      -- * 整理メタデータ一覧
    , listTags
    , listTagsWithStatus
    , listTagsWithStatusInTx
    , listFolders
    , listFoldersInTx
    ) where

import           Control.Monad                        (foldM, forM_, unless, when)
import           Data.Int                             (Int64)
import           Data.Map.Strict                      (Map)
import qualified Data.Map.Strict                      as Map
import           Data.Maybe                           (isJust)
import           Data.Set                             (Set)
import qualified Data.Set                             as Set
import           Data.Text                            (Text)
import qualified Data.Text                            as Txt
import           Data.Time.Clock                      (UTCTime, getCurrentTime)
import           Database.SQLite.Simple               (FromRow(..), Only(..), field)
import qualified Database.SQLite.Simple               as SQLite
import           TamaTsuzura.Common.Api
    ( DeleteFolderRequest(..)
    , DocumentBatchAction(..)
    , DocumentBatchRequest(..)
    , DocumentBatchResponse(..)
    , DocumentStatusFilter(..)
    , FolderCountEntry(..)
    , FolderDeleteMode(..)
    , FolderListResponse(..)
    , FolderMutationResponse(..)
    , RenameFolderRequest(..)
    , RenameTagRequest(..)
    , TagCountEntry(..)
    , TagListResponse(..)
    , TagMutationResponse(..)
    , validateDocumentBatchRequest
    , validateRenameFolderRequest
    , validateRenameTagRequest
    )
import           TamaTsuzura.Common.Auth              (UserId)
import           TamaTsuzura.Common.Document
    ( DocumentId
    , FolderPath
    , Tag
    , TagSet
    , mkDocumentId
    , mkFolderPath
    , mkTag
    , tagSetToList
    )
import           TamaTsuzura.Common.Quantity
    ( clampNonNegativeInt
    , mkNonNegativeInt
    , nonNegativeIntValue
    )
import           TamaTsuzura.Common.Text              (ToText(..))
import           TamaTsuzura.Common.Validation        (DocumentValidationError(..), ValidationError(..), maxTagsPerDocument)
import           TamaTsuzura.Server.Storage.Error     (StorageError(..), mapValidationToCorrupted)
import           TamaTsuzura.Server.Storage.Templates
    ( cascadeClearFolderInTemplatesInTx
    , cascadeDeleteTagInTemplatesInTx
    , cascadeRenameFolderInTemplatesInTx
    , cascadeRenameTagInTemplatesInTx
    )
import           TamaTsuzura.Server.Storage.Time      (truncateToMicros, utcTimeToUnixMicros)
import           TamaTsuzura.Server.Storage.Tx
    ( StorageHandle
    , StorageTx
    , TxMode(..)
    , runImmediateTx
    , runReadTx
    , txChanges
    , txExecute
    , txLiftEither
    , txQuery
    )
import           TamaTsuzura.Server.Storage.Usage     (adjustUserStorageUsageInTx)

data OwnedDocStatusRow = OwnedDocStatusRow
    { docId        :: !Text
    , deletedAt    :: !(Maybe Int64)
    , storageBytes :: !Int64
    }

instance FromRow OwnedDocStatusRow where
    fromRow = OwnedDocStatusRow <$> field <*> field <*> field

data DocTagRow = DocTagRow
    { docId :: !Text
    , tag   :: !Text
    }

instance FromRow DocTagRow where
    fromRow = DocTagRow <$> field <*> field

data FolderTrashSumRow = FolderTrashSumRow
    { docCount   :: !Int
    , totalBytes :: !Int64
    }

instance FromRow FolderTrashSumRow where
    fromRow = FolderTrashSumRow <$> field <*> field

data TagCountDbRow = TagCountDbRow
    { rawTag :: !Text
    , cnt    :: !Int
    }

instance FromRow TagCountDbRow where
    fromRow = TagCountDbRow <$> field <*> field

data FolderCountDbRow = FolderCountDbRow
    { mRawFolder :: !(Maybe Text)
    , cnt        :: !Int
    }

instance FromRow FolderCountDbRow where
    fromRow = FolderCountDbRow <$> field <*> field

-- | 現在の UTC 時刻を用いて指定ユーザー所有の複数文書を一括更新・削除する。
batchMutateDocuments ::
       StorageHandle
    -> UserId
    -> DocumentBatchRequest
    -> IO (Either StorageError DocumentBatchResponse)
batchMutateDocuments handle ownerId req = do
    now <- getCurrentTime
    batchMutateDocumentsAt handle ownerId now req

-- | 明示的な UTC 時刻を用いて指定ユーザー所有の複数文書を単一 @BEGIN IMMEDIATE@ トランザクションで一括操作する。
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
            ownedRows <- fetchOwnedRowsInChunks ownerId requestedIds
            ownedMap <- txLiftEither (foldM insertOwnedRow Map.empty ownedRows)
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
                then pure DocumentBatchResponse
                    { affectedIds = []
                    , skippedIds  = skipped
                    }
                else do
                    executeBatchActionInTx ownerId now eligibleIds totalBytes req.action
                    pure DocumentBatchResponse
                        { affectedIds = eligibleIds
                        , skippedIds  = skipped
                        }

maxBatchSqlChunk :: Int
maxBatchSqlChunk = 400

chunkBatchList :: Int -> [a] -> [[a]]
chunkBatchList _ [] = []
chunkBatchList size xs =
    let (hd, tl) = splitAt size xs
    in  hd : chunkBatchList size tl

placeholdersFor :: [a] -> Text
placeholdersFor xs = Txt.intercalate ", " (replicate (length xs) "?")

fetchOwnedRowsInChunks :: UserId -> [DocumentId] -> StorageTx 'ReadWrite [OwnedDocStatusRow]
fetchOwnedRowsInChunks uid docIds =
    concat <$> mapM fetchOneChunk (chunkBatchList maxBatchSqlChunk docIds)
  where
    fetchOneChunk :: [DocumentId] -> StorageTx 'ReadWrite [OwnedDocStatusRow]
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
        in  txQuery sql params

insertOwnedRow ::
       Map DocumentId (Maybe Int64, Int64)
    -> OwnedDocStatusRow
    -> Either StorageError (Map DocumentId (Maybe Int64, Int64))
insertOwnedRow acc row = do
    did <- mapValidationToCorrupted "id" (mkDocumentId row.docId)
    Right (Map.insert did (row.deletedAt, row.storageBytes) acc)

executeBatchActionInTx ::
       UserId
    -> UTCTime
    -> [DocumentId]
    -> Int64
    -> DocumentBatchAction
    -> StorageTx 'ReadWrite ()
executeBatchActionInTx ownerId now eligibleIds totalBytes batchAct = case batchAct of
    BatchSetFolder mFolder    -> executeBatchSetFolderInTx ownerId eligibleIds mFolder
    BatchAddTags addTagSet    -> executeBatchAddTagsInTx ownerId eligibleIds addTagSet
    BatchRemoveTags remTagSet -> executeBatchRemoveTagsInTx ownerId eligibleIds remTagSet
    BatchSetPinned pinned     -> executeBatchSetPinnedInTx ownerId eligibleIds pinned
    BatchSoftDelete           -> executeBatchSoftDeleteInTx ownerId now eligibleIds totalBytes
    BatchRestore              -> executeBatchRestoreInTx ownerId eligibleIds totalBytes
    BatchPermanentDelete      -> executeBatchPermanentDeleteInTx ownerId eligibleIds totalBytes

executeBatchSetFolderInTx ::
       UserId
    -> [DocumentId]
    -> Maybe FolderPath
    -> StorageTx 'ReadWrite ()
executeBatchSetFolderInTx ownerId eligibleIds mFolder = do
    let folderParam :: SQLite.SQLData
        folderParam = maybe SQLite.SQLNull (SQLite.SQLText . toText) mFolder
    forM_ (chunkBatchList maxBatchSqlChunk eligibleIds) $ \ chunk ->
        txExecute
            ( SQLite.Query
                ( "UPDATE documents SET folder = ?\
                  \ WHERE owner_id = ? AND deleted_at IS NULL AND id IN ("
                    <> placeholdersFor chunk
                    <> ")"
                )
            )
            (folderParam : SQLite.SQLText (toText ownerId) : map (SQLite.SQLText . toText) chunk)

fetchExistingDocTagsInTx ::
       UserId
    -> [DocumentId]
    -> StorageTx 'ReadWrite (Map Text (Set Text))
fetchExistingDocTagsInTx ownerId eligibleIds =
    foldM fetchTagsChunk Map.empty (chunkBatchList maxBatchSqlChunk eligibleIds)
  where
    fetchTagsChunk :: Map Text (Set Text) -> [DocumentId] -> StorageTx 'ReadWrite (Map Text (Set Text))
    fetchTagsChunk acc chunk = do
        rows <- txQuery
            ( SQLite.Query
                ( "SELECT document_id, tag FROM document_tags WHERE owner_id = ? AND document_id IN ("
                    <> placeholdersFor chunk
                    <> ")"
                )
            )
            (SQLite.SQLText (toText ownerId) : map (SQLite.SQLText . toText) chunk)
            :: StorageTx 'ReadWrite [DocTagRow]
        pure $ foldl'
            (\ m row -> Map.insertWith Set.union row.docId (Set.singleton row.tag) m)
            acc
            rows

executeBatchAddTagsInTx ::
       UserId
    -> [DocumentId]
    -> TagSet
    -> StorageTx 'ReadWrite ()
executeBatchAddTagsInTx ownerId eligibleIds addTagSet = do
    let addTagTexts :: [Text]
        addTagTexts = map toText (tagSetToList addTagSet)

        addTagTextSet :: Set Text
        addTagTextSet = Set.fromList addTagTexts
    existingMap <- fetchExistingDocTagsInTx ownerId eligibleIds
    txLiftEither (checkTagCapacity addTagTextSet existingMap eligibleIds)
    unless (null addTagTexts) $ do
        let tagValuesSql :: Text
            tagValuesSql = Txt.intercalate ", " (replicate (length addTagTexts) "(?)")

            tagParams :: [SQLite.SQLData]
            tagParams = map SQLite.SQLText addTagTexts

            docChunkSize :: Int
            docChunkSize = max 1 (maxBatchSqlChunk - length addTagTexts - 1)
        forM_ (chunkBatchList docChunkSize eligibleIds) $ \ docChunk -> do
            let docValuesSql :: Text
                docValuesSql = Txt.intercalate ", " (replicate (length docChunk) "(?)")

                insertSql :: SQLite.Query
                insertSql = SQLite.Query
                    ( "WITH target_docs(id) AS (VALUES "
                        <> docValuesSql
                        <> "), new_tags(tag) AS (VALUES "
                        <> tagValuesSql
                        <> ") INSERT OR IGNORE INTO document_tags (document_id, owner_id, tag)\
                        \ SELECT target_docs.id, ?, new_tags.tag\
                        \ FROM target_docs CROSS JOIN new_tags"
                    )

                params :: [SQLite.SQLData]
                params =
                    map (SQLite.SQLText . toText) docChunk
                        <> tagParams
                        <> [SQLite.SQLText (toText ownerId)]
            txExecute insertSql params
  where
    checkTagCapacity :: Set Text -> Map Text (Set Text) -> [DocumentId] -> Either StorageError ()
    checkTagCapacity _ _ [] = Right ()
    checkTagCapacity addSet existing (did : rest) =
        let existingSet :: Set Text
            existingSet = Map.findWithDefault Set.empty (toText did) existing

            mergedSize :: Int
            mergedSize = Set.size (Set.union addSet existingSet)
        in  if mergedSize > maxTagsPerDocument
                then Left (StorageValidationError (DocumentValError (TooManyTags mergedSize maxTagsPerDocument)))
                else checkTagCapacity addSet existing rest

executeBatchRemoveTagsInTx ::
       UserId
    -> [DocumentId]
    -> TagSet
    -> StorageTx 'ReadWrite ()
executeBatchRemoveTagsInTx ownerId eligibleIds remTagSet = do
    let remTagTexts :: [Text]
        remTagTexts = map toText (tagSetToList remTagSet)
    unless (null remTagTexts) $ do
        let tagPlaceholders :: Text
            tagPlaceholders = placeholdersFor remTagTexts

            tagParams :: [SQLite.SQLData]
            tagParams = map SQLite.SQLText remTagTexts

            docChunkSize :: Int
            docChunkSize = max 1 (maxBatchSqlChunk - length remTagTexts - 1)
        forM_ (chunkBatchList docChunkSize eligibleIds) $ \ docChunk ->
            txExecute
                ( SQLite.Query
                    ( "DELETE FROM document_tags WHERE owner_id = ? AND document_id IN ("
                        <> placeholdersFor docChunk
                        <> ") AND tag IN ("
                        <> tagPlaceholders
                        <> ")"
                    )
                )
                (SQLite.SQLText (toText ownerId) : map (SQLite.SQLText . toText) docChunk <> tagParams)

executeBatchSetPinnedInTx ::
       UserId
    -> [DocumentId]
    -> Bool
    -> StorageTx 'ReadWrite ()
executeBatchSetPinnedInTx ownerId eligibleIds pinned = do
    let pinnedVal :: SQLite.SQLData
        pinnedVal = SQLite.SQLInteger (if pinned then 1 else 0)
    forM_ (chunkBatchList maxBatchSqlChunk eligibleIds) $ \ chunk ->
        txExecute
            ( SQLite.Query
                ( "UPDATE documents SET is_pinned = ?\
                  \ WHERE owner_id = ? AND deleted_at IS NULL AND id IN ("
                    <> placeholdersFor chunk
                    <> ")"
                )
            )
            (pinnedVal : SQLite.SQLText (toText ownerId) : map (SQLite.SQLText . toText) chunk)

executeBatchSoftDeleteInTx ::
       UserId
    -> UTCTime
    -> [DocumentId]
    -> Int64
    -> StorageTx 'ReadWrite ()
executeBatchSoftDeleteInTx ownerId now eligibleIds totalBytes = do
    let deletedAtUs :: Int64
        deletedAtUs = utcTimeToUnixMicros (truncateToMicros now)
    forM_ (chunkBatchList maxBatchSqlChunk eligibleIds) $ \ chunk -> do
        let idPlaceholders :: Text
            idPlaceholders = placeholdersFor chunk

            idParams :: [SQLite.SQLData]
            idParams = map (SQLite.SQLText . toText) chunk
        txExecute
            ( SQLite.Query
                ( "UPDATE documents SET deleted_at = ?, is_pinned = 0\
                  \ WHERE owner_id = ? AND deleted_at IS NULL AND id IN ("
                    <> idPlaceholders
                    <> ")"
                )
            )
            (SQLite.SQLInteger deletedAtUs : SQLite.SQLText (toText ownerId) : idParams)
        txExecute
            ( SQLite.Query
                ( "DELETE FROM document_shares\
                  \ WHERE owner_id = ? AND document_id IN ("
                    <> idPlaceholders
                    <> ")"
                )
            )
            (SQLite.SQLText (toText ownerId) : idParams)
    adjustUserStorageUsageInTx ownerId (negate totalBytes) totalBytes 0

executeBatchRestoreInTx ::
       UserId
    -> [DocumentId]
    -> Int64
    -> StorageTx 'ReadWrite ()
executeBatchRestoreInTx ownerId eligibleIds totalBytes = do
    forM_ (chunkBatchList maxBatchSqlChunk eligibleIds) $ \ chunk ->
        txExecute
            ( SQLite.Query
                ( "UPDATE documents SET deleted_at = NULL\
                  \ WHERE owner_id = ? AND deleted_at IS NOT NULL AND id IN ("
                    <> placeholdersFor chunk
                    <> ")"
                )
            )
            (SQLite.SQLText (toText ownerId) : map (SQLite.SQLText . toText) chunk)
    adjustUserStorageUsageInTx ownerId totalBytes (negate totalBytes) 0

executeBatchPermanentDeleteInTx ::
       UserId
    -> [DocumentId]
    -> Int64
    -> StorageTx 'ReadWrite ()
executeBatchPermanentDeleteInTx ownerId eligibleIds totalBytes = do
    forM_ (chunkBatchList maxBatchSqlChunk eligibleIds) $ \ chunk ->
        txExecute
            ( SQLite.Query
                ( "DELETE FROM documents\
                  \ WHERE owner_id = ? AND deleted_at IS NOT NULL AND id IN ("
                    <> placeholdersFor chunk
                    <> ")"
                )
            )
            (SQLite.SQLText (toText ownerId) : map (SQLite.SQLText . toText) chunk)
    adjustUserStorageUsageInTx ownerId 0 (negate totalBytes) 0

-- | 指定ユーザー所有のフォルダおよびその配下の子孫フォルダを単一トランザクションで一括リネームする。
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
            distinctRows <- txQuery
                "SELECT DISTINCT folder\
                \ FROM documents\
                \ WHERE owner_id = ?\
                \   AND (folder = ? OR (folder >= ? AND folder < ?))"
                (toText ownerId, fromTxt, lowerBound, upperBound)
                :: StorageTx 'ReadWrite [Only Text]
            let validateTargetPath :: Only Text -> Either StorageError ()
                validateTargetPath (Only oldPath) =
                    let nextPath :: Text
                        nextPath
                            | oldPath == fromTxt = toTxt
                            | otherwise          = toTxt <> Txt.drop (Txt.length fromTxt) oldPath
                    in  case mkFolderPath nextPath of
                            Left vErr -> Left (StorageValidationError vErr)
                            Right _   -> Right ()
            _ <- txLiftEither (traverse validateTargetPath distinctRows)
            cascadeRenameFolderInTemplatesInTx ownerId fromTxt toTxt
            let suffixStart :: Int
                suffixStart = Txt.length fromTxt + 1
            txExecute
                "UPDATE documents\
                \ SET folder = CASE WHEN folder = ? THEN ? ELSE ? || substr(folder, ?) END\
                \ WHERE owner_id = ?\
                \   AND (folder = ? OR (folder >= ? AND folder < ?))"
                (fromTxt, toTxt, toTxt, suffixStart, toText ownerId, fromTxt, lowerBound, upperBound)
            changed <- txChanges
            pure FolderMutationResponse { affectedCount = clampNonNegativeInt changed }

-- | 現在の UTC 時刻を用いて指定ユーザー所有のフォルダを削除する。
deleteFolder ::
       StorageHandle
    -> UserId
    -> DeleteFolderRequest
    -> IO (Either StorageError FolderMutationResponse)
deleteFolder handle ownerId req = do
    now <- getCurrentTime
    deleteFolderAt handle ownerId now req

-- | 明示的な UTC 時刻を用いて指定ユーザー所有のフォルダを単一トランザクションで削除する。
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
            txExecute
                "UPDATE documents\
                \ SET folder = NULL\
                \ WHERE owner_id = ?\
                \   AND (folder = ? OR (folder >= ? AND folder < ?))"
                (toText ownerId, folderTxt, lowerBound, upperBound)
            changed <- txChanges
            cascadeClearFolderInTemplatesInTx ownerId folderTxt
            pure FolderMutationResponse { affectedCount = clampNonNegativeInt changed }
        FolderDeleteTrashDocuments -> do
            sumRows <- txQuery
                "SELECT COUNT(*), COALESCE(SUM(storage_bytes), 0)\
                \ FROM documents\
                \ WHERE owner_id = ?\
                \   AND deleted_at IS NULL\
                \   AND (folder = ? OR (folder >= ? AND folder < ?))"
                (toText ownerId, folderTxt, lowerBound, upperBound)
                :: StorageTx 'ReadWrite [FolderTrashSumRow]
            let (targetCnt, movedBytes) = case sumRows of
                    [row] -> (row.docCount, row.totalBytes)
                    _     -> (0, 0)
            when (targetCnt > 0) $ do
                let deletedAtUs :: Int64
                    deletedAtUs = utcTimeToUnixMicros (truncateToMicros now)
                txExecute
                    "DELETE FROM document_shares\
                    \ WHERE owner_id = ?\
                    \   AND document_id IN (\
                    \     SELECT id FROM documents\
                    \     WHERE owner_id = ?\
                    \       AND deleted_at IS NULL\
                    \       AND (folder = ? OR (folder >= ? AND folder < ?))\
                    \   )"
                    (toText ownerId, toText ownerId, folderTxt, lowerBound, upperBound)
                txExecute
                    "UPDATE documents\
                    \ SET deleted_at = ?, is_pinned = 0\
                    \ WHERE owner_id = ?\
                    \   AND deleted_at IS NULL\
                    \   AND (folder = ? OR (folder >= ? AND folder < ?))"
                    (deletedAtUs, toText ownerId, folderTxt, lowerBound, upperBound)
                adjustUserStorageUsageInTx ownerId (negate movedBytes) movedBytes 0
            cascadeClearFolderInTemplatesInTx ownerId folderTxt
            pure FolderMutationResponse { affectedCount = clampNonNegativeInt targetCnt }

-- | 指定ユーザー所有の全対象文書およびテンプレートにおいて、指定タグを別タグへ一括リネーム・統合する。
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
            txExecute
                "INSERT OR IGNORE INTO document_tags (document_id, owner_id, tag)\
                \ SELECT document_id, owner_id, ?\
                \ FROM document_tags\
                \ WHERE owner_id = ? AND tag = ?"
                (toTxt, toText ownerId, fromTxt)
            txExecute
                "DELETE FROM document_tags\
                \ WHERE owner_id = ? AND tag = ?"
                (toText ownerId, fromTxt)
            changed <- txChanges
            cascadeRenameTagInTemplatesInTx ownerId req.fromTag req.toTag
            pure TagMutationResponse { affectedCount = clampNonNegativeInt changed }

-- | 指定ユーザー所有の全文書およびテンプレートから指定タグを一括削除する。
deleteTag ::
       StorageHandle
    -> UserId
    -> Tag
    -> IO (Either StorageError TagMutationResponse)
deleteTag handle ownerId targetTag = runImmediateTx handle $ do
    txExecute
        "DELETE FROM document_tags\
        \ WHERE owner_id = ? AND tag = ?"
        (toText ownerId, toText targetTag)
    changed <- txChanges
    cascadeDeleteTagInTemplatesInTx ownerId targetTag
    pure TagMutationResponse { affectedCount = clampNonNegativeInt changed }

-- | 指定ユーザーの稼働中文書で使用されている重複なし・昇順ソート済みのタグ一覧と件数を返す。
listTags :: StorageHandle -> UserId -> IO (Either StorageError TagListResponse)
listTags handle ownerId = listTagsWithStatus handle ownerId StatusActive

-- | 指定ユーザーの指定ステータス文書で使用されている重複なし・昇順ソート済みのタグ一覧および各文書件数を返す。
listTagsWithStatus ::
       StorageHandle
    -> UserId
    -> DocumentStatusFilter
    -> IO (Either StorageError TagListResponse)
listTagsWithStatus handle ownerId statusFilter =
    runReadTx handle (listTagsWithStatusInTx ownerId statusFilter)

-- | 読み取り専用トランザクション内で指定ユーザーのタグ一覧と文書件数を返す。
listTagsWithStatusInTx ::
       UserId
    -> DocumentStatusFilter
    -> StorageTx 'ReadOnly TagListResponse
listTagsWithStatusInTx ownerId statusFilter = do
    let statusSql :: Text
        statusSql = case statusFilter of
            StatusActive  -> " AND d.deleted_at IS NULL"
            StatusTrashed -> " AND d.deleted_at IS NOT NULL"
            StatusAll     -> ""
    rows <- txQuery
        (SQLite.Query
            ( "SELECT dt.tag, COUNT(*)"
                <> " FROM document_tags dt"
                <> " INNER JOIN documents d ON d.id = dt.document_id AND d.owner_id = dt.owner_id"
                <> " WHERE dt.owner_id = ?"
                <> statusSql
                <> " GROUP BY dt.tag"
                <> " ORDER BY dt.tag ASC"
            )
        )
        (Only (toText ownerId))
        :: StorageTx 'ReadOnly [TagCountDbRow]
    entries <- txLiftEither (traverse decodeTagEntry rows)
    pure TagListResponse
        { tagCounts = entries
        }
  where
    decodeTagEntry :: TagCountDbRow -> Either StorageError TagCountEntry
    decodeTagEntry row = do
        tg <- mapValidationToCorrupted "tag" (mkTag row.rawTag)
        cntNn <- either (Left . CorruptedData) Right (mkNonNegativeInt row.cnt)
        Right TagCountEntry
            { tag   = tg
            , count = cntNn
            }

-- | 指定ユーザーの指定ステータス文書で使用されているフォルダパス一覧と件数を返す。
listFolders :: StorageHandle -> UserId -> DocumentStatusFilter -> IO (Either StorageError FolderListResponse)
listFolders handle ownerId statusFilter =
    runReadTx handle (listFoldersInTx ownerId statusFilter)

-- | 読み取り専用トランザクション内で指定ユーザーのフォルダパス一覧と件数を返す。
listFoldersInTx :: UserId -> DocumentStatusFilter -> StorageTx 'ReadOnly FolderListResponse
listFoldersInTx ownerId statusFilter = do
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
    rows <- txQuery sql (Only (toText ownerId)) :: StorageTx 'ReadOnly [FolderCountDbRow]
    txLiftEither (foldGroupedRows rows)
  where
    foldGroupedRows :: [FolderCountDbRow] -> Either StorageError FolderListResponse
    foldGroupedRows rows = do
        let rootCnt :: Int
            rootCnt = foldl' (\ acc row -> case row.mRawFolder of Nothing -> acc + row.cnt; Just _ -> acc) 0 rows
        entries <- traverse decodeEntry [(rawFp, row.cnt) | row <- rows, Just rawFp <- [row.mRawFolder]]
        let totalCnt :: Int
            totalCnt = foldl' (\ acc entry -> acc + nonNegativeIntValue entry.count) rootCnt entries
        Right FolderListResponse
            { folderCounts = entries
            , rootCount    = clampNonNegativeInt rootCnt
            , totalCount   = clampNonNegativeInt totalCnt
            }

    decodeEntry :: (Text, Int) -> Either StorageError FolderCountEntry
    decodeEntry (rawFolder, cnt) = do
        fp <- mapValidationToCorrupted "folder" (mkFolderPath rawFolder)
        cntNn <- either (Left . CorruptedData) Right (mkNonNegativeInt cnt)
        Right FolderCountEntry
            { folder = fp
            , count  = cntNn
            }
