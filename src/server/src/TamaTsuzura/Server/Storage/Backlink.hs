{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Backlink
    ( -- * 文書間リンク・バックリンク照会
      listDocumentBacklinks
    ) where

import           Data.Int                         (Int64)
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import           Database.SQLite.Simple           (FromRow(..), Only(..), field)
import           TamaTsuzura.Common.Auth          (UserId)
import           TamaTsuzura.Common.DocLink
    ( BacklinkItem(..)
    , BacklinksResponse
    , maxBacklinksPerQuery
    , mkBacklinksResponse
    , normalizeDocLinkTitle
    )
import           TamaTsuzura.Common.Document
    ( DocumentId
    , mkDocumentId
    , mkDocumentTitle
    , mkFolderPath
    , parseDocumentFormat
    )
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Server.Storage.Error (StorageError(..), mapValidationToCorrupted)
import           TamaTsuzura.Server.Storage.Time  (unixMicrosToUtcTime)
import           TamaTsuzura.Server.Storage.Tx
    ( StorageHandle
    , StorageTx
    , TxMode(..)
    , runReadTx
    , txLiftEither
    , txQuery
    , txQueryOptional
    , txThrowError
    )

data BacklinkDbRow = BacklinkDbRow
    { sourceId  :: !Text
    , title     :: !Text
    , folder    :: !(Maybe Text)
    , format    :: !Text
    , updatedAt :: !Int64
    , snippet   :: !Text
    }

instance FromRow BacklinkDbRow where
    fromRow = BacklinkDbRow <$> field <*> field <*> field <*> field <*> field <*> field

-- | 指定ユーザーが所有する対象文書へリンクしている稼働中他文書（バックリンク）一覧を取得する。
-- 対象文書が存在しないか他ユーザー所有の場合は 'DocumentNotFound' を返す。
-- ゴミ箱内の参照元文書および自己参照は除外し、更新日時降順・最大 'maxBacklinksPerQuery' 件を返す。
-- @maxBacklinksPerQuery + 1@ 件を先読みして上限超過時の切り詰め有無 (@truncated@) を正確に判定する。
listDocumentBacklinks ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> IO (Either StorageError BacklinksResponse)
listDocumentBacklinks handle ownerId targetDocId =
    runReadTx handle $ do
        mTarget <- txQueryOptional
            ("document primary key: " <> toText targetDocId)
            "SELECT title FROM documents WHERE id = ? AND owner_id = ?"
            (toText targetDocId, toText ownerId)
            :: StorageTx 'ReadOnly (Maybe (Only Text))
        case mTarget of
            Nothing -> txThrowError (DocumentNotFound targetDocId)
            Just (Only rawTargetTitle) -> do
                let normTitle :: Text
                    normTitle = normalizeDocLinkTitle rawTargetTitle

                    fetchLimit :: Int
                    fetchLimit = maxBacklinksPerQuery + 1
                rows <-
                    if Txt.null normTitle
                        then txQuery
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
                            , fetchLimit
                            )
                            :: StorageTx 'ReadOnly [BacklinkDbRow]
                        else txQuery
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
                            , fetchLimit
                            )
                            :: StorageTx 'ReadOnly [BacklinkDbRow]
                let isTruncated :: Bool
                    isTruncated = length rows > maxBacklinksPerQuery

                    takenRows :: [BacklinkDbRow]
                    takenRows = take maxBacklinksPerQuery rows
                items <- txLiftEither (traverse decodeBacklinkRow takenRows)
                pure (mkBacklinksResponse items isTruncated)
  where
    decodeBacklinkRow :: BacklinkDbRow -> Either StorageError BacklinkItem
    decodeBacklinkRow row = do
        srcId    <- mapValidationToCorrupted "backlink.id" (mkDocumentId row.sourceId)
        srcTitle <- mapValidationToCorrupted "backlink.title" (mkDocumentTitle row.title)
        mFolder  <- traverse (mapValidationToCorrupted "backlink.folder" . mkFolderPath) row.folder
        srcFmt   <- mapValidationToCorrupted "backlink.format" (parseDocumentFormat row.format)
        updAt    <- unixMicrosToUtcTime row.updatedAt
        Right BacklinkItem
            { id        = srcId
            , title     = srcTitle
            , folder    = mFolder
            , format    = srcFmt
            , updatedAt = updAt
            , snippet   = row.snippet
            }
