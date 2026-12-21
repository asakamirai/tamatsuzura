{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 文書一覧およびリビジョン履歴一覧のキーセットページネーション用不透明カーソル
-- (Base64URL 無パディング JSON) の純粋エンコード・デコードおよび SQLite 述語構築モジュール (M80 RF-API-06)。
module TamaTsuzura.Server.Storage.Cursor
    ( -- * 文書一覧キーセットカーソル
      DocumentCursorKey(..)
    , encodeDocumentCursor
    , decodeDocumentCursor
    , buildDocumentCursorPredicate
      -- * リビジョン履歴キーセットカーソル
    , encodeRevisionCursor
    , decodeRevisionCursor
    ) where

import           Control.Monad                    (unless)
import qualified Data.Aeson                       as Aeson
import qualified Data.Aeson.Types                 as AesonTypes
import           Data.Bifunctor                   (first)
import           Data.ByteArray.Encoding          (Base(..))
import qualified Data.ByteArray.Encoding          as BAEnc
import           Data.ByteString                  (ByteString)
import qualified Data.ByteString.Lazy             as LazyBS
import           Data.Int                         (Int64)
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import qualified Data.Text.Encoding               as TxtEnc
import           Database.SQLite.Simple           (NamedParam(..))
import           TamaTsuzura.Common.Api
    ( DocumentSortOrder(..)
    , ListCursor
    , listCursorValue
    , mkListCursor
    )
import           TamaTsuzura.Common.Document
    ( DocumentId
    , RevisionNumber
    , mkDocumentId
    , mkRevisionNumber
    , revisionNumberValue
    )
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Common.Validation
    ( QueryValidationError(..)
    , ValidationError(..)
    )
import           TamaTsuzura.Server.Storage.Error (StorageError(..))

-- | 文書一覧のページ末尾行から抽出したキーセットカーソル位置キー。
-- ソート順に応じて必要な列のみ JSON へシリアライズし、デコード時は対象ソート順に必要な列を復元する。
data DocumentCursorKey = DocumentCursorKey
    { isPinned   :: !Int
      -- ^ SQLite @documents.is_pinned@ フラグ (@0@ または @1@)
    , updatedAt  :: !Int64
      -- ^ SQLite @documents.updated_at@ (Unix マイクロ秒)
    , createdAt  :: !Int64
      -- ^ SQLite @documents.created_at@ (Unix マイクロ秒)
    , titleLower :: !Text
      -- ^ SQLite @documents.title_lower@ (SQLite 照合順序と厳密一致させるため DB 生成列値をそのまま保持)
    , deletedAt  :: !(Maybe Int64)
      -- ^ SQLite @documents.deleted_at@ (ゴミ箱内は Unix マイクロ秒、稼働中は 'Nothing')
    , docId      :: !DocumentId
      -- ^ 最終タイブレーク用の文書 ID (@d.id ASC@)
    } deriving (Eq, Show)

cursorVersion :: Int
cursorVersion = 1

-- | 指定ソート順と末尾行キーから文書一覧用の不透明 'ListCursor' を生成する。
encodeDocumentCursor ::
       DocumentSortOrder
    -> DocumentCursorKey
    -> Either StorageError ListCursor
encodeDocumentCursor sortOrder key
    | key.isPinned /= 0 && key.isPinned /= 1 =
        Left (CorruptedData ("Invalid is_pinned flag when encoding document cursor: " <> Txt.pack (show key.isPinned)))
    | otherwise =
        let basePairs :: [AesonTypes.Pair]
            basePairs =
                [ "v"  Aeson..= cursorVersion
                , "k"  Aeson..= ("doc" :: Text)
                , "s"  Aeson..= toText sortOrder
                , "p"  Aeson..= key.isPinned
                , "id" Aeson..= toText key.docId
                ]

            sortPairs :: [AesonTypes.Pair]
            sortPairs = case sortOrder of
                SortUpdatedDesc -> ["u" Aeson..= key.updatedAt]
                SortUpdatedAsc  -> ["u" Aeson..= key.updatedAt]
                SortCreatedDesc -> ["c" Aeson..= key.createdAt]
                SortCreatedAsc  -> ["c" Aeson..= key.createdAt]
                SortTitleAsc    -> ["t" Aeson..= key.titleLower, "u" Aeson..= key.updatedAt]
                SortTitleDesc   -> ["t" Aeson..= key.titleLower, "u" Aeson..= key.updatedAt]
                SortDeletedDesc -> ["d" Aeson..= key.deletedAt,  "u" Aeson..= key.updatedAt]
                SortDeletedAsc  -> ["d" Aeson..= key.deletedAt,  "u" Aeson..= key.updatedAt]
        in  encodeJsonCursor "document" (Aeson.object (basePairs <> sortPairs))

-- | 文書一覧用の不透明 'ListCursor' を検証・復号する。
-- バージョン・種別 (@"doc"@)・期待ソート順・@is_pinned@・文書 ID・ソート別必須キーのいずれかが不正な場合は
-- @QueryValError (InvalidListCursor ...)@ を返す。
decodeDocumentCursor ::
       DocumentSortOrder
    -> ListCursor
    -> Either ValidationError DocumentCursorKey
decodeDocumentCursor expectedSort cur = do
    rawJson <- decodeBase64UrlCursor cur
    val <- first (const (invalidCursor "malformed cursor JSON payload")) (Aeson.eitherDecodeStrict' rawJson)
    first (invalidCursor . Txt.pack) (AesonTypes.parseEither (parseDocumentCursorObject expectedSort) val)

-- | 全 8 種の 'DocumentSortOrder' に対応する厳密な辞書式 SQLite キーセット述語と名前付きパラメータを生成する。
-- 返却される SQL 文字列は常に外側の括弧 @(...)@ で包まれ、@WHERE ... AND <pred>@ へ安全に連結できる。
buildDocumentCursorPredicate ::
       DocumentSortOrder
    -> DocumentCursorKey
    -> (Text, [NamedParam])
buildDocumentCursorPredicate sortOrder key = case sortOrder of
    SortUpdatedDesc -> buildTimeKeyPredicate "d.updated_at" ":cur_updated_at" "<" key.isPinned key.updatedAt key.docId
    SortUpdatedAsc  -> buildTimeKeyPredicate "d.updated_at" ":cur_updated_at" ">" key.isPinned key.updatedAt key.docId
    SortCreatedDesc -> buildTimeKeyPredicate "d.created_at" ":cur_created_at" "<" key.isPinned key.createdAt key.docId
    SortCreatedAsc  -> buildTimeKeyPredicate "d.created_at" ":cur_created_at" ">" key.isPinned key.createdAt key.docId
    SortTitleAsc    -> buildTitleKeyPredicate ">" key
    SortTitleDesc   -> buildTitleKeyPredicate "<" key
    SortDeletedDesc -> buildDeletedKeyPredicate "<" "<" key
    SortDeletedAsc  -> buildDeletedKeyPredicate ">" ">" key

-- | 対象文書 ID と末尾リビジョン番号からリビジョン一覧用の不透明 'ListCursor' を生成する。
encodeRevisionCursor ::
       DocumentId
    -> RevisionNumber
    -> Either StorageError ListCursor
encodeRevisionCursor docId rev =
    encodeJsonCursor "revision" $ Aeson.object
        [ "v"   Aeson..= cursorVersion
        , "k"   Aeson..= ("rev" :: Text)
        , "doc" Aeson..= toText docId
        , "r"   Aeson..= revisionNumberValue rev
        ]

-- | リビジョン一覧用の不透明 'ListCursor' を検証・復号する。
-- バージョン・種別 (@"rev"@)・対象文書 ID・リビジョン番号 (1 以上) のいずれかが不正な場合は
-- @QueryValError (InvalidListCursor ...)@ を返す。
decodeRevisionCursor ::
       DocumentId
    -> ListCursor
    -> Either ValidationError RevisionNumber
decodeRevisionCursor expectedDocId cur = do
    rawJson <- decodeBase64UrlCursor cur
    val <- first (const (invalidCursor "malformed cursor JSON payload")) (Aeson.eitherDecodeStrict' rawJson)
    first (invalidCursor . Txt.pack) (AesonTypes.parseEither (parseRevisionCursorObject expectedDocId) val)

-- ---------------------------------------------------------------------------
-- 内部ヘルパ
-- ---------------------------------------------------------------------------

invalidCursor :: Text -> ValidationError
invalidCursor = QueryValError . InvalidListCursor

encodeBase64UrlUnpadded :: ByteString -> Text
encodeBase64UrlUnpadded rawBytes =
    TxtEnc.decodeLatin1 (BAEnc.convertToBase Base64URLUnpadded rawBytes)

encodeJsonCursor :: Text -> Aeson.Value -> Either StorageError ListCursor
encodeJsonCursor label val =
    let encodedText :: Text
        encodedText = encodeBase64UrlUnpadded (LazyBS.toStrict (Aeson.encode val))
    in  first
            (\ err -> CorruptedData ("Encoded " <> label <> " cursor violates cursor constraints: " <> toText err))
            (mkListCursor encodedText)

decodeBase64UrlCursor :: ListCursor -> Either ValidationError ByteString
decodeBase64UrlCursor cur =
    let rawText :: Text
        rawText = listCursorValue cur

        rawAscii :: ByteString
        rawAscii = TxtEnc.encodeUtf8 rawText
    in  case BAEnc.convertFromBase Base64URLUnpadded rawAscii of
            Left _ ->
                Left (invalidCursor "malformed base64url cursor")
            Right decoded ->
                if encodeBase64UrlUnpadded decoded == rawText
                    then Right decoded
                    else Left (invalidCursor "non-canonical base64url cursor")

parseDocumentCursorObject :: DocumentSortOrder -> Aeson.Value -> AesonTypes.Parser DocumentCursorKey
parseDocumentCursorObject expectedSort = Aeson.withObject "DocumentCursor" $ \ obj -> do
    ver     <- obj Aeson..: "v"
    unless (ver == cursorVersion) $
        fail "unsupported cursor version"
    kind    <- obj Aeson..: "k"
    unless (kind == ("doc" :: Text)) $
        fail "cursor kind mismatch"
    sortTxt <- obj Aeson..: "s"
    unless (sortTxt == toText expectedSort) $
        fail "cursor sort order mismatch"
    pinned  <- obj Aeson..: "p"
    unless (pinned == (0 :: Int) || pinned == 1) $
        fail "invalid pinned flag in cursor"
    rawId   <- obj Aeson..: "id"
    docId   <- either (fail . Txt.unpack . toText) pure (mkDocumentId rawId)
    case expectedSort of
        SortUpdatedDesc -> parseUpdatedKey pinned docId obj
        SortUpdatedAsc  -> parseUpdatedKey pinned docId obj
        SortCreatedDesc -> parseCreatedKey pinned docId obj
        SortCreatedAsc  -> parseCreatedKey pinned docId obj
        SortTitleAsc    -> parseTitleKey pinned docId obj
        SortTitleDesc   -> parseTitleKey pinned docId obj
        SortDeletedDesc -> parseDeletedKey pinned docId obj
        SortDeletedAsc  -> parseDeletedKey pinned docId obj
  where
    parseUpdatedKey :: Int -> DocumentId -> Aeson.Object -> AesonTypes.Parser DocumentCursorKey
    parseUpdatedKey pinned docId obj = do
        upd <- obj Aeson..: "u"
        pure DocumentCursorKey
            { isPinned   = pinned
            , updatedAt  = upd
            , createdAt  = 0
            , titleLower = ""
            , deletedAt  = Nothing
            , docId      = docId
            }

    parseCreatedKey :: Int -> DocumentId -> Aeson.Object -> AesonTypes.Parser DocumentCursorKey
    parseCreatedKey pinned docId obj = do
        crt <- obj Aeson..: "c"
        pure DocumentCursorKey
            { isPinned   = pinned
            , updatedAt  = 0
            , createdAt  = crt
            , titleLower = ""
            , deletedAt  = Nothing
            , docId      = docId
            }

    parseTitleKey :: Int -> DocumentId -> Aeson.Object -> AesonTypes.Parser DocumentCursorKey
    parseTitleKey pinned docId obj = do
        ttl <- obj Aeson..: "t"
        upd <- obj Aeson..: "u"
        pure DocumentCursorKey
            { isPinned   = pinned
            , updatedAt  = upd
            , createdAt  = 0
            , titleLower = ttl
            , deletedAt  = Nothing
            , docId      = docId
            }

    parseDeletedKey :: Int -> DocumentId -> Aeson.Object -> AesonTypes.Parser DocumentCursorKey
    parseDeletedKey pinned docId obj = do
        mDel <- obj Aeson..: "d"
        upd  <- obj Aeson..: "u"
        pure DocumentCursorKey
            { isPinned   = pinned
            , updatedAt  = upd
            , createdAt  = 0
            , titleLower = ""
            , deletedAt  = mDel
            , docId      = docId
            }

parseRevisionCursorObject :: DocumentId -> Aeson.Value -> AesonTypes.Parser RevisionNumber
parseRevisionCursorObject expectedDocId = Aeson.withObject "RevisionCursor" $ \ obj -> do
    ver    <- obj Aeson..: "v"
    unless (ver == cursorVersion) $
        fail "unsupported cursor version"
    kind   <- obj Aeson..: "k"
    unless (kind == ("rev" :: Text)) $
        fail "cursor kind mismatch"
    rawDoc <- obj Aeson..: "doc"
    unless (rawDoc == toText expectedDocId) $
        fail "cursor document mismatch"
    rawRev <- obj Aeson..: "r"
    either (fail . Txt.unpack . toText) pure (mkRevisionNumber rawRev)

buildTimeKeyPredicate ::
       Text
    -> Text
    -> Text
    -> Int
    -> Int64
    -> DocumentId
    -> (Text, [NamedParam])
buildTimeKeyPredicate colName paramName cmpOp pinned tsVal docId =
    ( "(d.is_pinned < :cur_pinned"
        <> " OR (d.is_pinned = :cur_pinned AND " <> colName <> " " <> cmpOp <> " " <> paramName <> ")"
        <> " OR (d.is_pinned = :cur_pinned AND " <> colName <> " = " <> paramName <> " AND d.id > :cur_id))"
    , [ ":cur_pinned" := pinned
      , paramName     := tsVal
      , ":cur_id"     := toText docId
      ]
    )

buildTitleKeyPredicate :: Text -> DocumentCursorKey -> (Text, [NamedParam])
buildTitleKeyPredicate titleOp key =
    ( "(d.is_pinned < :cur_pinned"
        <> " OR (d.is_pinned = :cur_pinned AND d.title_lower " <> titleOp <> " :cur_title_lower)"
        <> " OR (d.is_pinned = :cur_pinned AND d.title_lower = :cur_title_lower AND d.updated_at < :cur_updated_at)"
        <> " OR (d.is_pinned = :cur_pinned AND d.title_lower = :cur_title_lower AND d.updated_at = :cur_updated_at AND d.id > :cur_id))"
    , [ ":cur_pinned"      := key.isPinned
      , ":cur_title_lower" := key.titleLower
      , ":cur_updated_at"  := key.updatedAt
      , ":cur_id"          := toText key.docId
      ]
    )

buildDeletedKeyPredicate :: Text -> Text -> DocumentCursorKey -> (Text, [NamedParam])
buildDeletedKeyPredicate delOp updOp key = case key.deletedAt of
    Just curDel ->
        ( "(d.is_pinned < :cur_pinned"
            <> " OR (d.is_pinned = :cur_pinned AND d.deleted_at IS NULL)"
            <> " OR (d.is_pinned = :cur_pinned AND d.deleted_at IS NOT NULL AND d.deleted_at " <> delOp <> " :cur_deleted_at)"
            <> " OR (d.is_pinned = :cur_pinned AND d.deleted_at = :cur_deleted_at AND d.updated_at " <> updOp <> " :cur_updated_at)"
            <> " OR (d.is_pinned = :cur_pinned AND d.deleted_at = :cur_deleted_at AND d.updated_at = :cur_updated_at AND d.id > :cur_id))"
        , [ ":cur_pinned"     := key.isPinned
          , ":cur_deleted_at" := curDel
          , ":cur_updated_at" := key.updatedAt
          , ":cur_id"         := toText key.docId
          ]
        )
    Nothing ->
        ( "(d.is_pinned < :cur_pinned"
            <> " OR (d.is_pinned = :cur_pinned AND d.deleted_at IS NULL AND d.updated_at " <> updOp <> " :cur_updated_at)"
            <> " OR (d.is_pinned = :cur_pinned AND d.deleted_at IS NULL AND d.updated_at = :cur_updated_at AND d.id > :cur_id))"
        , [ ":cur_pinned"     := key.isPinned
          , ":cur_updated_at" := key.updatedAt
          , ":cur_id"         := toText key.docId
          ]
        )
