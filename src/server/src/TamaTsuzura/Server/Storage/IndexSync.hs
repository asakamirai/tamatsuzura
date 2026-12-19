{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.IndexSync
    ( -- * 外部コンテンツ FTS5 全文検索インデックス再構築 (M77 RF-DB-04)
      rebuildFtsIndexInTx
      -- * 文書間リンク索引の事前抽出・同期 (重複抽出・冗長クエリ排除)
    , PreparedDocumentLinks
    , prepareDocumentLinks
    , preparedDocumentLinksBytes
    , readDocumentLinksBytesInTx
    , replaceDocumentLinksInTx
    ) where

import           Control.Monad                    (forM_)
import           Data.Int                         (Int64)
import           Data.Set                         (Set)
import qualified Data.Set                         as Set
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import           Database.SQLite.Simple           (Only(..))
import           TamaTsuzura.Common.Auth          (UserId)
import           TamaTsuzura.Common.DocLink
    ( ExtractedDocLink(..)
    , extractDocumentLinksWithSnippets
    , normalizeDocLinkTitle
    )
import           TamaTsuzura.Common.Document
    ( DocumentBody
    , DocumentFormat
    , DocumentId
    )
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Server.Storage.Tx
    ( StorageTx
    , TxMode(..)
    , txExecute
    , txExecute_
    , txQuery
    , txQuery_
    )
import           TamaTsuzura.Server.Storage.Usage (utf8ByteLen)

-- | 文書本文から 1 パスで抽出・重複除去済みの @document_links@ 挿入用データおよび計上バイト合計。
-- クォータ検査用のバイト計算と @document_links@ 書き換えで抽出結果を共有し、
-- 大容量本文に対する二重走査とトランザクション内の冗長な再集計クエリを防止する。
data PreparedDocumentLinks = PreparedDocumentLinks
    { entries    :: ![(Either Text Text, Text)]
    , totalBytes :: !Int64
    }

-- | 案 B 外部コンテンツ FTS5 (@documents_fts@) を SQLite 標準 @'rebuild'@ コマンドで
-- @documents@ テーブルから一括再構築し、索引化した文書件数を返す (M77 RF-DB-04)。
rebuildFtsIndexInTx :: StorageTx 'ReadWrite Int
rebuildFtsIndexInTx = do
    txExecute_ "INSERT INTO documents_fts (documents_fts) VALUES ('rebuild')"
    rows <- txQuery_ "SELECT COUNT(*) FROM documents" :: StorageTx 'ReadWrite [Only Int]
    pure $ case rows of
        [Only n] -> n
        _        -> 0

-- | 文書の形式・本文から重複除去済みの 'PreparedDocumentLinks' を純粋構築する (M77 RF-DB-07)。
prepareDocumentLinks :: DocumentFormat -> DocumentBody -> PreparedDocumentLinks
prepareDocumentLinks fmt body =
    let deduped :: [(Either Text Text, Text)]
        deduped = extractDedupedLinks fmt (toText body)

        !bytes = dedupedLinksBytes deduped
    in  PreparedDocumentLinks
            { entries    = deduped
            , totalBytes = bytes
            }

-- | 事前抽出済み 'PreparedDocumentLinks' の計上対象 UTF-8 バイト合計を O(1) で返す。
preparedDocumentLinksBytes :: PreparedDocumentLinks -> Int64
preparedDocumentLinksBytes prepared = prepared.totalBytes

-- | 既存文書の @document_links@ 計上対象 UTF-8 バイト数をトランザクション内で読み取る。
readDocumentLinksBytesInTx :: DocumentId -> StorageTx m Int64
readDocumentLinksBytesInTx docId = do
    oldRows <- txQuery
        "SELECT COALESCE(SUM(\
        \   COALESCE(LENGTH(CAST(target_doc_id AS BLOB)), 0)\
        \ + COALESCE(LENGTH(CAST(target_title_norm AS BLOB)), 0)\
        \ + LENGTH(CAST(snippet AS BLOB))\
        \ ), 0)\
        \ FROM document_links\
        \ WHERE source_doc_id = ?"
        (Only (toText docId))
        :: StorageTx m [Only Int64]
    pure $ case oldRows of
        [Only b] -> b
        _        -> 0

-- | 単一文書の @document_links@ 索引行を事前抽出済み 'PreparedDocumentLinks' で原子的に差し替える。
replaceDocumentLinksInTx ::
       UserId
    -> DocumentId
    -> PreparedDocumentLinks
    -> StorageTx 'ReadWrite ()
replaceDocumentLinksInTx ownerId docId prepared = do
    let ownerTxt :: Text
        ownerTxt = toText ownerId

        docTxt :: Text
        docTxt = toText docId
    txExecute
        "DELETE FROM document_links WHERE source_doc_id = ?"
        (Only docTxt)
    forM_ prepared.entries $ \ (targetKey, snip) -> case targetKey of
        Left targetTxt ->
            txExecute
                "INSERT OR IGNORE INTO document_links (source_doc_id, owner_id, target_doc_id, target_title_norm, snippet)\
                \ VALUES (?, ?, ?, NULL, ?)"
                (docTxt, ownerTxt, targetTxt, snip)
        Right normTitle ->
            txExecute
                "INSERT OR IGNORE INTO document_links (source_doc_id, owner_id, target_doc_id, target_title_norm, snippet)\
                \ VALUES (?, ?, NULL, ?, ?)"
                (docTxt, ownerTxt, normTitle, snip)

extractDedupedLinks :: DocumentFormat -> Text -> [(Either Text Text, Text)]
extractDedupedLinks fmt bodyTxt =
    reverse (snd (foldl' step (Set.empty, []) (extractDocumentLinksWithSnippets fmt bodyTxt)))
  where
    step ::
           (Set (Either Text Text), [(Either Text Text, Text)])
        -> (ExtractedDocLink, Text)
        -> (Set (Either Text Text), [(Either Text Text, Text)])
    step (seen, acc) (linkTarget, snip) = case linkTarget of
        LinkByDocId targetDocId ->
            let targetTxt :: Text
                targetTxt = toText targetDocId

                dedupKey :: Either Text Text
                dedupKey = Left targetTxt
            in  if Txt.null targetTxt || Set.member dedupKey seen
                    then (seen, acc)
                    else (Set.insert dedupKey seen, (dedupKey, snip) : acc)
        LinkByTitle targetTitle ->
            let normTitle :: Text
                normTitle = normalizeDocLinkTitle targetTitle

                dedupKey :: Either Text Text
                dedupKey = Right normTitle
            in  if Txt.null normTitle || Set.member dedupKey seen
                    then (seen, acc)
                    else (Set.insert dedupKey seen, (dedupKey, snip) : acc)

dedupedLinksBytes :: [(Either Text Text, Text)] -> Int64
dedupedLinksBytes = foldl' addLinkBytes 0
  where
    addLinkBytes :: Int64 -> (Either Text Text, Text) -> Int64
    addLinkBytes !acc (Left targetTxt, snip) = acc + utf8ByteLen targetTxt + utf8ByteLen snip
    addLinkBytes !acc (Right normTitle, snip) = acc + utf8ByteLen normTitle + utf8ByteLen snip
