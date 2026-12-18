{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.IndexSync
    ( -- * FTS5 全文検索インデックス再構築
      rebuildFtsIndexInTx
      -- * 文書間リンク索引同期・再構築
    , syncDocumentLinksInTx
    , rebuildDocumentLinksIndexInTx
    ) where

import           Control.Monad                 (forM_, unless)
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import           Database.SQLite.Simple        (FromRow(..), Only(..), field)
import           TamaTsuzura.Common.Auth       (UserId)
import           TamaTsuzura.Common.DocLink
    ( ExtractedDocLink(..)
    , extractDocumentLinksWithSnippets
    , normalizeDocLinkTitle
    )
import           TamaTsuzura.Common.Document
    ( DocumentBody
    , DocumentFormat
    , DocumentId
    , parseDocumentFormat
    )
import           TamaTsuzura.Common.Text       (ToText(..))
import           TamaTsuzura.Server.Storage.Tx
    ( StorageTx
    , TxMode(..)
    , txExecute
    , txExecute_
    , txQuery_
    )

data DocLinkSourceRow = DocLinkSourceRow
    { docId   :: !Text
    , ownerId :: !Text
    , format  :: !Text
    , body    :: !Text
    }

instance FromRow DocLinkSourceRow where
    fromRow = DocLinkSourceRow <$> field <*> field <*> field <*> field

-- | 全文書の FTS5 検索インデックス (@document_fts_map@ および @documents_fts@) を
-- @documents@ テーブルから一貫した状態で再構築し、索引化した文書件数を返す。
rebuildFtsIndexInTx :: StorageTx 'ReadWrite Int
rebuildFtsIndexInTx = do
    txExecute_ "DELETE FROM documents_fts"
    txExecute_ "DELETE FROM document_fts_map"
    txExecute_
        "INSERT INTO document_fts_map (document_id)\
        \ SELECT id FROM documents ORDER BY id ASC"
    txExecute_
        "INSERT INTO documents_fts (rowid, title, body, folder)\
        \ SELECT m.fts_rowid, lower(d.title), lower(d.body), lower(COALESCE(d.folder, ''))\
        \ FROM documents d\
        \ INNER JOIN document_fts_map m ON m.document_id = d.id"
    rows <- txQuery_ "SELECT COUNT(*) FROM document_fts_map" :: StorageTx 'ReadWrite [Only Int]
    pure $ case rows of
        [Only n] -> n
        _        -> 0

-- | 単一文書の @document_links@ 索引行を現在の形式・本文から原子的に差し替える。
syncDocumentLinksInTx ::
       UserId
    -> DocumentId
    -> DocumentFormat
    -> DocumentBody
    -> StorageTx 'ReadWrite ()
syncDocumentLinksInTx ownerId docId fmt body =
    syncDocumentLinksRawInTx (toText ownerId) (toText docId) fmt (toText body)

-- | 全文書の @document_links@ 索引を @documents@ テーブルから無損失再構築する。
rebuildDocumentLinksIndexInTx :: StorageTx 'ReadWrite Int
rebuildDocumentLinksIndexInTx = do
    txExecute_ "DELETE FROM document_links"
    rows <- txQuery_
        "SELECT id, owner_id, format, body FROM documents ORDER BY id ASC"
        :: StorageTx 'ReadWrite [DocLinkSourceRow]
    forM_ rows $ \ row ->
        case parseDocumentFormat row.format of
            Right fmt -> syncDocumentLinksRawInTx row.ownerId row.docId fmt row.body
            Left _    -> pure ()
    pure (length rows)

syncDocumentLinksRawInTx ::
       Text
    -> Text
    -> DocumentFormat
    -> Text
    -> StorageTx 'ReadWrite ()
syncDocumentLinksRawInTx ownerTxt docTxt fmt bodyTxt = do
    txExecute
        "DELETE FROM document_links WHERE source_doc_id = ?"
        (Only docTxt)
    let links :: [(ExtractedDocLink, Text)]
        links = extractDocumentLinksWithSnippets fmt bodyTxt
    forM_ links $ \ (linkTarget, snip) -> case linkTarget of
        LinkByDocId targetDocId ->
            txExecute
                "INSERT INTO document_links (source_doc_id, owner_id, target_doc_id, target_title_norm, snippet)\
                \ VALUES (?, ?, ?, NULL, ?)"
                (docTxt, ownerTxt, toText targetDocId, snip)
        LinkByTitle targetTitle ->
            let normTitle :: Text
                normTitle = normalizeDocLinkTitle targetTitle
            in  unless (Txt.null normTitle) $
                    txExecute
                        "INSERT INTO document_links (source_doc_id, owner_id, target_doc_id, target_title_norm, snippet)\
                        \ VALUES (?, ?, NULL, ?, ?)"
                        (docTxt, ownerTxt, normTitle, snip)
