{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.DocumentRow
    ( -- * SQLite 行デコードレコード (FromRow)
      DocumentDbRow(..)
    , SummaryDbRow(..)
    , SummaryWithTotalDbRow(..)
      -- * デコード・フラグ変換ヘルパ
    , decodeDocumentRow
    , decodeSummaryBase
    , encodePinnedFlag
    , decodePinnedFlag
    , decodeFormat
    , setDocumentTrashed
    , setDocumentRestored
      -- * トランザクション内共通文書参照・更新補助
    , ownerExistsInTx
    , documentExistsInTx
    , insertDocumentTagsInTx
    , fetchDocumentInTx
    , fetchTagsByDocumentIdsInTx
    ) where

import           Control.Monad                    (forM_)
import           Data.Int                         (Int64)
import           Data.Map.Strict                  (Map)
import qualified Data.Map.Strict                  as Map
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import           Data.Time.Clock                  (UTCTime)
import           Database.SQLite.Simple           (FromRow(..), Only(..), field)
import qualified Database.SQLite.Simple           as SQLite
import           TamaTsuzura.Common.Auth          (UserId)
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat
    , DocumentId
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , TagSet
    , emptyTagSet
    , lifecycleFromFlags
    , mkDocumentId
    , mkDocumentTitle
    , mkFolderPath
    , mkRevisionNumber
    , mkTagSetFromTexts
    , parseDocumentFormat
    , tagSetToList
    , withDocumentSummary
    )
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Server.Storage.Error (StorageError(..), mapValidationToCorrupted)
import           TamaTsuzura.Server.Storage.Time  (unixMicrosToUtcTime)
import           TamaTsuzura.Server.Storage.Tx
    ( StorageTx
    , TxMode(..)
    , txExecute
    , txLiftEither
    , txQuery
    , txQueryOptional
    , txThrowError
    )

data DocumentDbRow = DocumentDbRow
    { docId     :: !Text
    , title     :: !Text
    , body      :: !Text
    , format    :: !Text
    , folder    :: !(Maybe Text)
    , isPinned  :: !Int
    , revision  :: !Int
    , createdAt :: !Int64
    , updatedAt :: !Int64
    , deletedAt :: !(Maybe Int64)
    }

instance FromRow DocumentDbRow where
    fromRow =
        DocumentDbRow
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

-- | @documents@ 一覧サマリ行 (@body@ 非含有) の型安全 'FromRow' レコード。
data SummaryDbRow = SummaryDbRow
    { docId     :: !Text
    , title     :: !Text
    , format    :: !Text
    , folder    :: !(Maybe Text)
    , isPinned  :: !Int
    , revision  :: !Int
    , createdAt :: !Int64
    , updatedAt :: !Int64
    , deletedAt :: !(Maybe Int64)
    }

instance FromRow SummaryDbRow where
    fromRow =
        SummaryDbRow
            <$> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field

-- | @COUNT(*) OVER ()@ ウィンドウ集計付きサマリ行の型安全 'FromRow' レコード。
data SummaryWithTotalDbRow = SummaryWithTotalDbRow
    { summary    :: !SummaryDbRow
    , totalCount :: !Int
    }

instance FromRow SummaryWithTotalDbRow where
    fromRow = SummaryWithTotalDbRow <$> fromRow <*> field

data DocumentTagPairRow = DocumentTagPairRow
    { docId :: !Text
    , tag   :: !Text
    }

instance FromRow DocumentTagPairRow where
    fromRow = DocumentTagPairRow <$> field <*> field

decodeDocumentRow :: DocumentDbRow -> [Text] -> Either StorageError Document
decodeDocumentRow row rawTags = do
    docId     <- mapValidationToCorrupted "id" (mkDocumentId row.docId)
    title     <- mapValidationToCorrupted "title" (mkDocumentTitle row.title)
    format    <- decodeFormat row.format
    mFolder   <- traverse (mapValidationToCorrupted "folder" . mkFolderPath) row.folder
    pinned    <- decodePinnedFlag row.isPinned
    rev       <- mapValidationToCorrupted "revision" (mkRevisionNumber row.revision)
    tags      <- mapValidationToCorrupted "tags" (mkTagSetFromTexts rawTags)
    createdAt <- unixMicrosToUtcTime row.createdAt
    updatedAt <- unixMicrosToUtcTime row.updatedAt
    mDeleted  <- traverse unixMicrosToUtcTime row.deletedAt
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
        , body = DocumentBody row.body
        }

-- | 'SummaryDbRow' からタグ空の基底 'DocumentSummary' を復元する。
decodeSummaryBase :: SummaryDbRow -> Either StorageError DocumentSummary
decodeSummaryBase row = do
    docId     <- mapValidationToCorrupted "id" (mkDocumentId row.docId)
    title     <- mapValidationToCorrupted "title" (mkDocumentTitle row.title)
    format    <- decodeFormat row.format
    mFolder   <- traverse (mapValidationToCorrupted "folder" . mkFolderPath) row.folder
    pinned    <- decodePinnedFlag row.isPinned
    rev       <- mapValidationToCorrupted "revision" (mkRevisionNumber row.revision)
    createdAt <- unixMicrosToUtcTime row.createdAt
    updatedAt <- unixMicrosToUtcTime row.updatedAt
    mDeleted  <- traverse unixMicrosToUtcTime row.deletedAt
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

-- | 'Bool' を SQLite 整数フラグ (@0@ / @1@) へ変換する。
encodePinnedFlag :: Bool -> Int
encodePinnedFlag True  = 1
encodePinnedFlag False = 0

-- | SQLite 整数フラグ (@0@ / @1@) を 'Bool' へ厳格変換する。
decodePinnedFlag :: Int -> Either StorageError Bool
decodePinnedFlag 0 = Right False
decodePinnedFlag 1 = Right True
decodePinnedFlag n = Left (CorruptedData ("Invalid is_pinned flag in database: " <> Txt.pack (show n)))

-- | DB の @format@ 列を 'DocumentFormat' へ変換する。
decodeFormat :: Text -> Either StorageError DocumentFormat
decodeFormat raw = mapValidationToCorrupted "format" (parseDocumentFormat raw)

-- | 文書のライフサイクルをゴミ箱状態へ遷移させる。
setDocumentTrashed :: UTCTime -> Document -> Document
setDocumentTrashed deletedAt =
    withDocumentSummary (\ sm -> sm { lifecycle = DocTrashed deletedAt })

-- | 文書のライフサイクルを稼働状態 (ピン解除済み) へ遷移させる。
setDocumentRestored :: Document -> Document
setDocumentRestored =
    withDocumentSummary (\ sm -> sm { lifecycle = DocActive False })

-- | 指定ユーザー ID が @users@ テーブルに存在するかを確認する。
ownerExistsInTx :: UserId -> StorageTx m Bool
ownerExistsInTx ownerId = do
    rows <- txQuery
        "SELECT 1 FROM users WHERE id = ? LIMIT 1"
        (Only (toText ownerId))
        :: StorageTx m [Only Int]
    pure (not (null rows))

-- | 指定文書 ID が @documents@ テーブルに存在するかを確認する。
documentExistsInTx :: DocumentId -> StorageTx m Bool
documentExistsInTx docId = do
    rows <- txQuery
        "SELECT 1 FROM documents WHERE id = ? LIMIT 1"
        (Only (toText docId))
        :: StorageTx m [Only Int]
    pure (not (null rows))

-- | 文書に紐づくタグ集合を複合 FK (@document_id, owner_id@) 付きで @document_tags@ へ挿入する。
insertDocumentTagsInTx :: UserId -> DocumentId -> TagSet -> StorageTx 'ReadWrite ()
insertDocumentTagsInTx ownerId docId tagSet =
    forM_ (tagSetToList tagSet) $ \ tag ->
        txExecute
            "INSERT INTO document_tags (document_id, owner_id, tag) VALUES (?, ?, ?)"
            (toText docId, toText ownerId, toText tag)

-- | 指定ユーザー所有の文書 1 件 (本文・タグ含む) をトランザクション内で取得する。
fetchDocumentInTx :: UserId -> DocumentId -> StorageTx m Document
fetchDocumentInTx ownerId docId = do
    mRow <- txQueryOptional
        ("document primary key: " <> toText docId)
        "SELECT id, title, body, format, folder, is_pinned, revision, created_at, updated_at, deleted_at\
        \ FROM documents\
        \ WHERE id = ? AND owner_id = ?"
        (toText docId, toText ownerId)
        :: StorageTx m (Maybe DocumentDbRow)
    case mRow of
        Nothing -> txThrowError (DocumentNotFound docId)
        Just row -> do
            tagRows <- txQuery
                "SELECT tag FROM document_tags WHERE document_id = ? AND owner_id = ? ORDER BY tag ASC"
                (toText docId, toText ownerId)
                :: StorageTx m [Only Text]
            let rawTags :: [Text]
                rawTags = map (\ (Only t) -> t) tagRows
            txLiftEither (decodeDocumentRow row rawTags)

-- | 複数文書 ID のタグ集合を 1 クエリで一括取得し、文書 ID 別のマップへ集約する (N+1 回避)。
fetchTagsByDocumentIdsInTx :: [DocumentId] -> StorageTx m (Map DocumentId TagSet)
fetchTagsByDocumentIdsInTx [] = pure Map.empty
fetchTagsByDocumentIdsInTx docIds = do
    let placeholders :: Text
        placeholders = Txt.intercalate ", " (replicate (length docIds) "?")

        sql :: SQLite.Query
        sql = SQLite.Query
            ( "SELECT document_id, tag FROM document_tags WHERE document_id IN ("
                <> placeholders
                <> ") ORDER BY document_id ASC, tag ASC"
            )
    rows <- txQuery sql (map toText docIds) :: StorageTx m [DocumentTagPairRow]
    txLiftEither $ do
        decodedPairs <- traverse decodePair rows
        let grouped :: Map DocumentId [Text]
            grouped = foldl' appendTag Map.empty decodedPairs
        traverse (mapValidationToCorrupted "tags" . mkTagSetFromTexts) grouped
  where
    decodePair :: DocumentTagPairRow -> Either StorageError (DocumentId, Text)
    decodePair row = do
        docId <- mapValidationToCorrupted "document_id" (mkDocumentId row.docId)
        Right (docId, row.tag)

    appendTag :: Map DocumentId [Text] -> (DocumentId, Text) -> Map DocumentId [Text]
    appendTag acc (docId, rawTag) = Map.insertWith (<>) docId [rawTag] acc
