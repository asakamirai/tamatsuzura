{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | ワークスペース統合ブートストラップおよび文書一括取得の単一トランザクション永続化実装 (M77 RF-API-04)。
module TamaTsuzura.Server.Storage.Workspace
    ( -- * ワークスペース統合ブートストラップ
      fetchWorkspaceBootstrap
    , fetchWorkspaceBootstrapAt
      -- * 文書一括取得 (件数・累積バイト上限制御付き)
    , batchFetchDocuments
    , batchFetchDocumentsWithLimit
    ) where

import           Data.Int                                 (Int64)
import           Data.Map.Strict                          (Map)
import qualified Data.Map.Strict                          as Map
import           Data.Maybe                               (mapMaybe)
import           Data.Set                                 (Set)
import qualified Data.Set                                 as Set
import           Data.Text                                (Text)
import qualified Data.Text                                as Txt
import           Data.Time.Clock                          (UTCTime, getCurrentTime)
import           Database.SQLite.Simple                   (FromRow(..), field)
import qualified Database.SQLite.Simple                   as SQLite
import           TamaTsuzura.Common.Api
    ( BatchFetchDocumentsResponse(..)
    , BootstrapSection(..)
    , DocumentListQuery(..)
    , DocumentStatusFilter(..)
    , ListLimit
    , WorkspaceBootstrapResponse(..)
    , defaultDocumentListQuery
    )
import           TamaTsuzura.Common.Auth                  (UserId)
import           TamaTsuzura.Common.Document              (Document(..), DocumentId, TagSet, tagSetToList)
import           TamaTsuzura.Common.Text                  (ToText(..))
import           TamaTsuzura.Common.Util                  (dedupPreserveOrder)
import           TamaTsuzura.Common.Validation            (maxBatchFetchResponseBytes)
import           TamaTsuzura.Server.Storage.DocumentQuery (listDocumentsInTx)
import           TamaTsuzura.Server.Storage.DocumentRow
    ( DocumentDbRow(..)
    , decodeDocumentRow
    , fetchTagsByDocumentIdsInTx
    )
import           TamaTsuzura.Server.Storage.Error         (StorageError(..))
import           TamaTsuzura.Server.Storage.Organize      (listFoldersInTx, listTagsWithStatusInTx)
import           TamaTsuzura.Server.Storage.Preferences
    ( getUserPreferencesInTx
    , listUserCursorPositionsInTx
    )
import           TamaTsuzura.Server.Storage.Templates     (listUserTemplatesInTx)
import           TamaTsuzura.Server.Storage.Trash
    ( purgeExpiredTrashForUserAt
    , readStorageUsageSummaryInTx
    )
import           TamaTsuzura.Server.Storage.Tx
    ( StorageHandle(..)
    , StorageTx
    , TxMode(..)
    , runReadTx
    , txLiftEither
    , txQuery
    )

data DocBodySizeRow = DocBodySizeRow
    { docId     :: !Text
    , bodyBytes :: !Int64
    }

instance FromRow DocBodySizeRow where
    fromRow = DocBodySizeRow <$> field <*> field

-- | 現在時刻基準で、要求されたワークスペースセクション群を単一の SQLite 読み取りトランザクションで一括取得する。
fetchWorkspaceBootstrap ::
       StorageHandle
    -> UserId
    -> Set BootstrapSection
    -> DocumentStatusFilter
    -> ListLimit
    -> IO (Either StorageError WorkspaceBootstrapResponse)
fetchWorkspaceBootstrap handle ownerId sections statusFilter limitVal = do
    now <- getCurrentTime
    fetchWorkspaceBootstrapAt handle ownerId now sections statusFilter limitVal

-- | 明示的な現在時刻基準でワークスペースブートストラップ応答を一括取得する (決定論テスト対応)。
-- ゴミ箱参照または使用量サマリが含まれる場合は事前に 1 回だけ期限切れゴミ箱の遅延パージを実行し、
-- 以降の全セクションを単一 @runReadTx@ の一貫スナップショットで取得する。
fetchWorkspaceBootstrapAt ::
       StorageHandle
    -> UserId
    -> UTCTime
    -> Set BootstrapSection
    -> DocumentStatusFilter
    -> ListLimit
    -> IO (Either StorageError WorkspaceBootstrapResponse)
fetchWorkspaceBootstrapAt handle ownerId now sections statusFilter limitVal = do
    let needsTrashPurge :: Bool
        needsTrashPurge =
            Set.member BootstrapStorageUsage sections
                || (statusFilter /= StatusActive
                        && (Set.member BootstrapDocuments sections
                                || Set.member BootstrapTags sections
                                || Set.member BootstrapFolders sections))
    ePurged <-
        if needsTrashPurge
            then purgeExpiredTrashForUserAt handle ownerId now
            else pure (Right 0)
    case ePurged of
        Left err -> pure (Left err)
        Right _ -> runReadTx handle $ do
            mDocs <-
                if Set.member BootstrapDocuments sections
                    then Just <$> listDocumentsInTx ownerId defaultDocumentListQuery
                        { status = statusFilter
                        , limit  = limitVal
                        }
                    else pure Nothing
            mTags <-
                if Set.member BootstrapTags sections
                    then Just <$> listTagsWithStatusInTx ownerId statusFilter
                    else pure Nothing
            mFolders <-
                if Set.member BootstrapFolders sections
                    then Just <$> listFoldersInTx ownerId statusFilter
                    else pure Nothing
            mTemplates <-
                if Set.member BootstrapTemplates sections
                    then Just <$> listUserTemplatesInTx ownerId
                    else pure Nothing
            mPrefs <-
                if Set.member BootstrapPreferences sections
                    then Just <$> getUserPreferencesInTx ownerId
                    else pure Nothing
            mCursors <-
                if Set.member BootstrapCursors sections
                    then Just <$> listUserCursorPositionsInTx ownerId
                    else pure Nothing
            mUsage <-
                if Set.member BootstrapStorageUsage sections
                    then Just <$> readStorageUsageSummaryInTx handle.quotas ownerId
                    else pure Nothing
            pure WorkspaceBootstrapResponse
                { documents    = mDocs
                , tags         = mTags
                , folders      = mFolders
                , templates    = mTemplates
                , preferences  = mPrefs
                , cursors      = mCursors
                , storageUsage = mUsage
                }

-- | 既定の累積本文バイト上限 ('maxBatchFetchResponseBytes' = 8 MiB) で指定文書群を一括取得する。
batchFetchDocuments ::
       StorageHandle
    -> UserId
    -> [DocumentId]
    -> IO (Either StorageError BatchFetchDocumentsResponse)
batchFetchDocuments handle ownerId docIds =
    batchFetchDocumentsWithLimit handle ownerId docIds (fromIntegral maxBatchFetchResponseBytes)

-- | 任意の累積本文バイト上限 (テスト用制御可) を指定して複数文書を単一 @runReadTx@ で一括取得する。
-- 第 1 パスで軽量に @(id, LENGTH(CAST(body AS BLOB)))@ のみを取得して上限内の対象 ID 集合を確定し、
-- 第 2 パスで確定対象のみの本文とタグを集合指向 SQL で取得するため、50 件 × 5 MiB 要求でも OOM を起こさない。
batchFetchDocumentsWithLimit ::
       StorageHandle
    -> UserId
    -> [DocumentId]
    -> Int64
    -> IO (Either StorageError BatchFetchDocumentsResponse)
batchFetchDocumentsWithLimit _ _ [] _ =
    pure $ Right BatchFetchDocumentsResponse
        { documents    = []
        , missingIds   = []
        , truncatedIds = []
        }
batchFetchDocumentsWithLimit handle ownerId rawDocIds maxBytesLimit =
    runReadTx handle $ do
        let requestedIds :: [DocumentId]
            requestedIds = dedupPreserveOrder rawDocIds

            placeholders :: Text
            placeholders = Txt.intercalate ", " (replicate (length requestedIds) "?")

            sizeSql :: SQLite.Query
            sizeSql = SQLite.Query
                ( "SELECT id, LENGTH(CAST(body AS BLOB))\
                  \ FROM documents\
                  \ WHERE owner_id = ? AND id IN ("
                    <> placeholders
                    <> ")"
                )

            sizeParams :: [Text]
            sizeParams = toText ownerId : map toText requestedIds
        sizeRows <- txQuery sizeSql sizeParams :: StorageTx 'ReadOnly [DocBodySizeRow]
        let sizeMap :: Map Text Int64
            sizeMap = Map.fromList [(r.docId, max 0 r.bodyBytes) | r <- sizeRows]

            (selectedIds, missingIdsList, truncatedIdsList) =
                partitionRequestedIds sizeMap maxBytesLimit requestedIds
        if null selectedIds
            then pure BatchFetchDocumentsResponse
                { documents    = []
                , missingIds   = missingIdsList
                , truncatedIds = truncatedIdsList
                }
            else do
                let selPlaceholders :: Text
                    selPlaceholders = Txt.intercalate ", " (replicate (length selectedIds) "?")

                    docSql :: SQLite.Query
                    docSql = SQLite.Query
                        ( "SELECT id, title, body, format, folder, is_pinned, revision, created_at, updated_at, deleted_at\
                          \ FROM documents\
                          \ WHERE owner_id = ? AND id IN ("
                            <> selPlaceholders
                            <> ")"
                        )

                    docParams :: [Text]
                    docParams = toText ownerId : map toText selectedIds
                docRows <- txQuery docSql docParams :: StorageTx 'ReadOnly [DocumentDbRow]
                tagMap <- fetchTagsByDocumentIdsInTx selectedIds
                let rawTagMap :: Map Text TagSet
                    rawTagMap = Map.mapKeys toText tagMap
                decodedDocs <- txLiftEither (traverse (decodeWithTags rawTagMap) docRows)
                let docById :: Map DocumentId Document
                    docById = Map.fromList [(doc.id, doc) | doc <- decodedDocs]

                    orderedDocs :: [Document]
                    orderedDocs = mapMaybe (`Map.lookup` docById) selectedIds
                pure BatchFetchDocumentsResponse
                    { documents    = orderedDocs
                    , missingIds   = missingIdsList
                    , truncatedIds = truncatedIdsList
                    }
  where
    decodeWithTags :: Map Text TagSet -> DocumentDbRow -> Either StorageError Document
    decodeWithTags rawTagMap row = do
        let rawTags :: [Text]
            rawTags = case Map.lookup row.docId rawTagMap of
                Nothing -> []
                Just ts -> map toText (tagSetToList ts)
        decodeDocumentRow row rawTags

partitionRequestedIds ::
       Map Text Int64
    -> Int64
    -> [DocumentId]
    -> ([DocumentId], [DocumentId], [DocumentId])
partitionRequestedIds sizeMap maxBytes =
    go False 0 [] [] []
  where
    go ::
           Bool
        -> Int64
        -> [DocumentId]
        -> [DocumentId]
        -> [DocumentId]
        -> [DocumentId]
        -> ([DocumentId], [DocumentId], [DocumentId])
    go _ _ selRev missRev truncRev [] =
        (reverse selRev, reverse missRev, reverse truncRev)
    go !truncated !accBytes selRev missRev truncRev (did : rest) =
        case Map.lookup (toText did) sizeMap of
            Nothing ->
                go truncated accBytes selRev (did : missRev) truncRev rest
            Just bodyBytes
                | not truncated && (null selRev || accBytes + bodyBytes <= maxBytes) ->
                    go False (accBytes + bodyBytes) (did : selRev) missRev truncRev rest
                | otherwise ->
                    go True accBytes selRev missRev (did : truncRev) rest
