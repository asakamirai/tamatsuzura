{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Common.Revision
    ( -- * リビジョン識別子・値型
      RevisionId
    , mkRevisionId
    , RevisionNote
    , mkRevisionNote
    , mkOptionalRevisionNote
    , SnapshotLabel
    , mkSnapshotLabel
    , mkOptionalSnapshotLabel
    , ContentHash
    , mkContentHash
    , revisionContentCanonicalText
      -- * リビジョンエンティティ・API DTO
    , RevisionSummary(..)
    , RevisionDetail(..)
    , toRevisionSummary
    , RevisionListResponse(..)
    , RevisionCompareResponse(..)
    , compareTitleChanged
    , compareFormatChanged
    , RestoreRevisionRequest(..)
    , defaultRestoreRevisionRequest
    , UpdateRevisionMetadataRequest(..)
    , PruneRevisionsTarget(..)
    , PruneRevisionsRequest(..)
    , PruneRevisionsResponse(..)
    , mkPruneKeepLatest
      -- re-export
    , RevisionNumber
    , mkRevisionNumber
    , initialRevisionNumber
    , nextRevisionNumber
    , revisionNumberValue
    ) where

import           Data.Aeson                    (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                    as Aeson
import           Data.Aeson.Types              (Pair)
import qualified Data.Char                     as Char
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import           Data.Time.Clock               (UTCTime)
import           GHC.Records                   (HasField(..))
import           TamaTsuzura.Common.Api.Query  (ListCursor)
import           TamaTsuzura.Common.Diff       (UnifiedDiff)
import           TamaTsuzura.Common.Document
    ( DocumentBody
    , DocumentFormat
    , DocumentId
    , DocumentTitle
    , RevisionNumber
    , initialRevisionNumber
    , mkRevisionNumber
    , nextRevisionNumber
    , revisionNumberValue
    )
import           TamaTsuzura.Common.Quantity
    ( NonNegativeInt
    , NonNegativeInt64
    , PositiveInt
    , mkPositiveInt
    , positiveIntValue
    , zeroNonNegativeInt
    )
import           TamaTsuzura.Common.ToText     (ToText(..))
import           TamaTsuzura.Common.Util       (isUrlSafeAsciiChar)
import           TamaTsuzura.Common.Validation
    ( RevisionValidationError(..)
    , ValidationError(..)
    , contentHashHexLength
    , maxPruneKeepLatest
    , maxRevisionIdLength
    , maxRevisionNoteLength
    , maxSnapshotLabelLength
    , minPruneKeepLatest
    )

-- | リビジョンを一意に識別する ID。
-- URL パスや外部キーとして安全に扱える ASCII 英数字・ハイフン・アンダースコア (1〜64 文字) のみを許可し、
-- 不正な識別子文字列の混入を防ぐためコンストラクタを非公開とする。
newtype RevisionId = RevisionId
    { unWrap :: Text
    } deriving (Eq, Ord)

instance ToText RevisionId where
    toText rid = rid.unWrap

instance Show RevisionId where
    show = Txt.unpack . toText

instance ToJSON RevisionId where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON RevisionId where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack . toText) pure (mkRevisionId raw)

-- | 文字列を検証して 'RevisionId' を構築するスマートコンストラクタ。
mkRevisionId :: Text -> Either ValidationError RevisionId
mkRevisionId raw
    | Txt.null raw                         = Left (RevisionValError EmptyRevisionId)
    | len > maxRevisionIdLength            = Left (RevisionValError (RevisionIdTooLong len maxRevisionIdLength))
    | not (Txt.all isUrlSafeAsciiChar raw) = Left (RevisionValError (InvalidRevisionIdChar raw))
    | otherwise                            = Right (RevisionId raw)
  where
    len :: Int
    len = Txt.length raw

-- | リビジョンへ付与する任意の短いメモ文字列 (前後空白除去後 1〜'maxRevisionNoteLength' 文字、制御文字禁止)。
-- 未設定は @Maybe RevisionNote@ の 'Nothing' で表現する。
newtype RevisionNote = RevisionNote
    { unWrap :: Text
    } deriving (Eq, Ord)

instance ToText RevisionNote where
    toText revNote = revNote.unWrap

instance Show RevisionNote where
    show = Txt.unpack . toText

instance ToJSON RevisionNote where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON RevisionNote where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack . toText) pure (mkRevisionNote raw)

-- | 文字列を検証して 'RevisionNote' を構築するスマートコンストラクタ。
mkRevisionNote :: Text -> Either ValidationError RevisionNote
mkRevisionNote raw
    | Txt.any Char.isControl raw       = Left (RevisionValError RevisionNoteContainsControlChar)
    | Txt.null trimmed                 = Left (RevisionValError EmptyRevisionNote)
    | len > maxRevisionNoteLength      = Left (RevisionValError (RevisionNoteTooLong len maxRevisionNoteLength))
    | otherwise                        = Right (RevisionNote trimmed)
  where
    trimmed :: Text
    trimmed = Txt.strip raw

    len :: Int
    len = Txt.length trimmed

-- | フォーム入力から任意の 'RevisionNote' を構築する。空白のみの場合は 'Nothing' を返す。
mkOptionalRevisionNote :: Text -> Either ValidationError (Maybe RevisionNote)
mkOptionalRevisionNote raw
    | Txt.any Char.isControl raw = Left (RevisionValError RevisionNoteContainsControlChar)
    | Txt.null (Txt.strip raw)   = Right Nothing
    | otherwise                  = Just <$> mkRevisionNote raw

-- | 名前付きスナップショット用の任意ラベル (前後空白除去後 1〜'maxSnapshotLabelLength' 文字、制御文字禁止)。
-- 未設定は @Maybe SnapshotLabel@ の 'Nothing' で表現する。
newtype SnapshotLabel = SnapshotLabel
    { unWrap :: Text
    } deriving (Eq, Ord)

instance ToText SnapshotLabel where
    toText lbl = lbl.unWrap

instance Show SnapshotLabel where
    show = Txt.unpack . toText

instance ToJSON SnapshotLabel where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON SnapshotLabel where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack . toText) pure (mkSnapshotLabel raw)

-- | 文字列を検証して 'SnapshotLabel' を構築するスマートコンストラクタ。
mkSnapshotLabel :: Text -> Either ValidationError SnapshotLabel
mkSnapshotLabel raw
    | Txt.any Char.isControl raw        = Left (RevisionValError SnapshotLabelContainsControlChar)
    | Txt.null trimmed                  = Left (RevisionValError EmptySnapshotLabel)
    | len > maxSnapshotLabelLength      = Left (RevisionValError (SnapshotLabelTooLong len maxSnapshotLabelLength))
    | otherwise                         = Right (SnapshotLabel trimmed)
  where
    trimmed :: Text
    trimmed = Txt.strip raw

    len :: Int
    len = Txt.length trimmed

-- | フォーム入力から任意の 'SnapshotLabel' を構築する。空白のみの場合は 'Nothing' を返す。
mkOptionalSnapshotLabel :: Text -> Either ValidationError (Maybe SnapshotLabel)
mkOptionalSnapshotLabel raw
    | Txt.any Char.isControl raw = Left (RevisionValError SnapshotLabelContainsControlChar)
    | Txt.null (Txt.strip raw)   = Right Nothing
    | otherwise                  = Just <$> mkSnapshotLabel raw

-- | リビジョン内容 (タイトル・フォーマット・本文) の SHA-256 ダイジェスト (64 文字の小文字 16 進表現)。
-- 同一内容での不要なリビジョン重複生成の抑止および改ざん・再構成検証に用いる。
newtype ContentHash = ContentHash
    { unWrap :: Text
    } deriving (Eq, Ord)

instance ToText ContentHash where
    toText cHash = cHash.unWrap

instance Show ContentHash where
    show = Txt.unpack . toText

instance ToJSON ContentHash where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON ContentHash where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack . toText) pure (mkContentHash raw)

-- | 64 文字の小文字 16 進文字列であることを検証して 'ContentHash' を構築する。
mkContentHash :: Text -> Either ValidationError ContentHash
mkContentHash raw
    | Txt.length raw == contentHashHexLength && Txt.all isLowerHex raw = Right (ContentHash raw)
    | otherwise                                                        = Left (RevisionValError (InvalidContentHash raw))
  where
    isLowerHex :: Char -> Bool
    isLowerHex ch =
        Char.isDigit ch || (ch >= 'a' && ch <= 'f')

-- | リビジョン履歴の対象フィールド (タイトル・フォーマット・本文) から、
-- ハッシュ計算用の単射的な正規化文字列を生成する。
-- 各可変長フィールドに文字数プレフィックスを付与することで境界の曖昧さによるハッシュ入力衝突を排除する。
revisionContentCanonicalText :: DocumentTitle -> DocumentFormat -> DocumentBody -> Text
revisionContentCanonicalText title format body =
    let titleTxt :: Text
        titleTxt = toText title

        formatTxt :: Text
        formatTxt = toText format

        bodyTxt :: Text
        bodyTxt = toText body
    in  "v1:"
            <> Txt.pack (show (Txt.length titleTxt))
            <> ":"
            <> titleTxt
            <> "\n"
            <> formatTxt
            <> "\n"
            <> bodyTxt

-- | リビジョン履歴一覧 API (@GET /api/documents/{id}/revisions@) で返却する軽量サマリ。
-- 本文や差分テキストを含めないことで、モバイル環境でも履歴一覧を高速に表示できる。
data RevisionSummary = RevisionSummary
    { id               :: !RevisionId
      -- ^ リビジョンの一意な識別子
    , documentId       :: !DocumentId
      -- ^ 対象文書の ID
    , revision         :: !RevisionNumber
      -- ^ 文書内での 1 始まりリビジョン番号
    , parentRevisionId :: !(Maybe RevisionId)
      -- ^ 親リビジョンの ID (初期リビジョン 1 は 'Nothing')
    , title            :: !DocumentTitle
      -- ^ このリビジョン時点の文書タイトル
    , format           :: !DocumentFormat
      -- ^ このリビジョン時点の文書フォーマット
    , contentHash      :: !ContentHash
      -- ^ タイトル・フォーマット・本文の正規化 SHA-256 ダイジェスト
    , createdAt        :: !UTCTime
      -- ^ リビジョン確定日時 (UTC)
    , note             :: !(Maybe RevisionNote)
      -- ^ このリビジョンに付与された任意メモ (未設定時は 'Nothing')
    , snapshotLabel    :: !(Maybe SnapshotLabel)
      -- ^ 名前付きスナップショットラベル (未設定時は 'Nothing')
    , addedLines       :: !NonNegativeInt
      -- ^ 親リビジョンからの追加行数 (0 以上)
    , removedLines     :: !NonNegativeInt
      -- ^ 親リビジョンからの削除行数 (0 以上)
    } deriving (Eq, Show)

instance ToText RevisionSummary where
    toText summary =
        toText summary.documentId
            <> "@r"
            <> toText summary.revision
            <> " ("
            <> toText summary.id
            <> ")"

instance ToJSON RevisionSummary where
    toJSON summary = Aeson.object
        [ "id"                 Aeson..= summary.id
        , "document_id"        Aeson..= summary.documentId
        , "revision"           Aeson..= summary.revision
        , "parent_revision_id" Aeson..= summary.parentRevisionId
        , "title"              Aeson..= summary.title
        , "format"             Aeson..= summary.format
        , "content_hash"       Aeson..= summary.contentHash
        , "created_at"         Aeson..= summary.createdAt
        , "note"               Aeson..= summary.note
        , "snapshot_label"     Aeson..= summary.snapshotLabel
        , "added_lines"        Aeson..= summary.addedLines
        , "removed_lines"      Aeson..= summary.removedLines
        ]

    toEncoding summary = Aeson.pairs
        (  "id"                 Aeson..= summary.id
        <> "document_id"        Aeson..= summary.documentId
        <> "revision"           Aeson..= summary.revision
        <> "parent_revision_id" Aeson..= summary.parentRevisionId
        <> "title"              Aeson..= summary.title
        <> "format"             Aeson..= summary.format
        <> "content_hash"       Aeson..= summary.contentHash
        <> "created_at"         Aeson..= summary.createdAt
        <> "note"               Aeson..= summary.note
        <> "snapshot_label"     Aeson..= summary.snapshotLabel
        <> "added_lines"        Aeson..= summary.addedLines
        <> "removed_lines"      Aeson..= summary.removedLines
        )

instance FromJSON RevisionSummary where
    parseJSON = Aeson.withObject "RevisionSummary" $ \ obj ->
        RevisionSummary
            <$> obj Aeson..:  "id"
            <*> obj Aeson..:  "document_id"
            <*> obj Aeson..:  "revision"
            <*> obj Aeson..:  "parent_revision_id"
            <*> obj Aeson..:  "title"
            <*> obj Aeson..:  "format"
            <*> obj Aeson..:  "content_hash"
            <*> obj Aeson..:  "created_at"
            <*> obj Aeson..:? "note"
            <*> obj Aeson..:? "snapshot_label"
            <*> obj Aeson..:! "added_lines"   Aeson..!= zeroNonNegativeInt
            <*> obj Aeson..:! "removed_lines" Aeson..!= zeroNonNegativeInt

-- | 特定リビジョン取得 API (@GET /api/documents/{id}/revisions/{revision}@) で返却する詳細エンティティ。
-- メタデータは 'RevisionSummary' を合成して重複定義を排除し、JSON ワイヤ表現はフラット構造を維持する。
data RevisionDetail = RevisionDetail
    { summary :: !RevisionSummary
      -- ^ リビジョンメタデータサマリ
    , body    :: !DocumentBody
      -- ^ このリビジョン時点の再構成済み本文
    , diff    :: !UnifiedDiff
      -- ^ 親リビジョンからの本文 unified diff (初期リビジョンは空文書からの差分)
    } deriving (Eq, Show)

instance HasField "id" RevisionDetail RevisionId where
    getField d = d.summary.id

instance HasField "documentId" RevisionDetail DocumentId where
    getField d = d.summary.documentId

instance HasField "revision" RevisionDetail RevisionNumber where
    getField d = d.summary.revision

instance HasField "parentRevisionId" RevisionDetail (Maybe RevisionId) where
    getField d = d.summary.parentRevisionId

instance HasField "title" RevisionDetail DocumentTitle where
    getField d = d.summary.title

instance HasField "format" RevisionDetail DocumentFormat where
    getField d = d.summary.format

instance HasField "contentHash" RevisionDetail ContentHash where
    getField d = d.summary.contentHash

instance HasField "createdAt" RevisionDetail UTCTime where
    getField d = d.summary.createdAt

instance HasField "note" RevisionDetail (Maybe RevisionNote) where
    getField d = d.summary.note

instance HasField "snapshotLabel" RevisionDetail (Maybe SnapshotLabel) where
    getField d = d.summary.snapshotLabel

instance HasField "addedLines" RevisionDetail NonNegativeInt where
    getField d = d.summary.addedLines

instance HasField "removedLines" RevisionDetail NonNegativeInt where
    getField d = d.summary.removedLines

instance ToText RevisionDetail where
    toText detail = toText detail.summary

instance ToJSON RevisionDetail where
    toJSON detail = Aeson.object
        [ "id"                 Aeson..= detail.summary.id
        , "document_id"        Aeson..= detail.summary.documentId
        , "revision"           Aeson..= detail.summary.revision
        , "parent_revision_id" Aeson..= detail.summary.parentRevisionId
        , "title"              Aeson..= detail.summary.title
        , "body"               Aeson..= detail.body
        , "format"             Aeson..= detail.summary.format
        , "diff"               Aeson..= detail.diff
        , "content_hash"       Aeson..= detail.summary.contentHash
        , "created_at"         Aeson..= detail.summary.createdAt
        , "note"               Aeson..= detail.summary.note
        , "snapshot_label"     Aeson..= detail.summary.snapshotLabel
        , "added_lines"        Aeson..= detail.summary.addedLines
        , "removed_lines"      Aeson..= detail.summary.removedLines
        ]

    toEncoding detail = Aeson.pairs
        (  "id"                 Aeson..= detail.summary.id
        <> "document_id"        Aeson..= detail.summary.documentId
        <> "revision"           Aeson..= detail.summary.revision
        <> "parent_revision_id" Aeson..= detail.summary.parentRevisionId
        <> "title"              Aeson..= detail.summary.title
        <> "body"               Aeson..= detail.body
        <> "format"             Aeson..= detail.summary.format
        <> "diff"               Aeson..= detail.diff
        <> "content_hash"       Aeson..= detail.summary.contentHash
        <> "created_at"         Aeson..= detail.summary.createdAt
        <> "note"               Aeson..= detail.summary.note
        <> "snapshot_label"     Aeson..= detail.summary.snapshotLabel
        <> "added_lines"        Aeson..= detail.summary.addedLines
        <> "removed_lines"      Aeson..= detail.summary.removedLines
        )

instance FromJSON RevisionDetail where
    parseJSON = Aeson.withObject "RevisionDetail" $ \ obj -> do
        summaryVal <- parseJSON (Aeson.Object obj)
        bodyVal    <- obj Aeson..: "body"
        diffVal    <- obj Aeson..: "diff"
        pure RevisionDetail
            { summary = summaryVal
            , body    = bodyVal
            , diff    = diffVal
            }

-- | 'RevisionDetail' から本文・差分を除いた 'RevisionSummary' を O(1) で取り出す。
toRevisionSummary :: RevisionDetail -> RevisionSummary
toRevisionSummary detail = detail.summary

-- | リビジョン履歴一覧 API (@GET /api/documents/{id}/revisions@) のレスポンス DTO。
data RevisionListResponse = RevisionListResponse
    { revisions  :: ![RevisionSummary]
      -- ^ リビジョン番号降順 (新しい順) のサマリ一覧
    , total      :: !NonNegativeInt
      -- ^ @limit@ / @offset@ / @cursor@ 適用前の総リビジョン件数 (0 以上)
    , nextCursor :: !(Maybe ListCursor)
      -- ^ 次ページが存在する場合の不透明キーセットカーソル (最終ページでは 'Nothing')
    } deriving (Eq, Show)

instance ToText RevisionListResponse where
    toText res =
        "RevisionListResponse(count="
            <> Txt.pack (show (length res.revisions))
            <> ", total="
            <> toText res.total
            <> ")"

instance ToJSON RevisionListResponse where
    toJSON res = Aeson.object $
        [ "revisions" Aeson..= res.revisions
        , "total"     Aeson..= res.total
        ] <> [ "next_cursor" Aeson..= cur | Just cur <- [res.nextCursor] ]

    toEncoding res = Aeson.pairs
        (  "revisions" Aeson..= res.revisions
        <> "total"     Aeson..= res.total
        <> maybe mempty ("next_cursor" Aeson..=) res.nextCursor
        )

instance FromJSON RevisionListResponse where
    parseJSON = Aeson.withObject "RevisionListResponse" $ \ obj ->
        RevisionListResponse
            <$> obj Aeson..:  "revisions"
            <*> obj Aeson..:  "total"
            <*> obj Aeson..:? "next_cursor"

-- | 任意 2 リビジョン比較 API (@GET /api/documents/{id}/revisions/compare?from={r1}&to={r2}@) のレスポンス DTO。
-- 比較元・比較先の各メタデータサマリと、比較元本文から比較先本文への unified diff を返す。
-- @title_changed@ / @format_changed@ は比較元・比較先サマリから一意に導出され、矛盾状態を許容しない。
data RevisionCompareResponse = RevisionCompareResponse
    { documentId   :: !DocumentId
      -- ^ 対象文書 ID
    , fromRevision :: !RevisionSummary
      -- ^ 比較元リビジョンのサマリ情報
    , toRevision   :: !RevisionSummary
      -- ^ 比較先リビジョンのサマリ情報
    , bodyDiff     :: !UnifiedDiff
      -- ^ 比較元本文から比較先本文への unified diff (変更なし時は空文字)
    } deriving (Eq, Show)

-- | 比較元と比較先でタイトルが異なるかどうかを導出する。
compareTitleChanged :: RevisionCompareResponse -> Bool
compareTitleChanged res = res.fromRevision.title /= res.toRevision.title

-- | 比較元と比較先でフォーマットが異なるかどうかを導出する。
compareFormatChanged :: RevisionCompareResponse -> Bool
compareFormatChanged res = res.fromRevision.format /= res.toRevision.format

instance HasField "titleChanged" RevisionCompareResponse Bool where
    getField = compareTitleChanged

instance HasField "formatChanged" RevisionCompareResponse Bool where
    getField = compareFormatChanged

instance ToText RevisionCompareResponse where
    toText res =
        toText res.documentId
            <> "@r"
            <> toText res.fromRevision.revision
            <> "..r"
            <> toText res.toRevision.revision

instance ToJSON RevisionCompareResponse where
    toJSON res = Aeson.object
        [ "document_id"    Aeson..= res.documentId
        , "from_revision"  Aeson..= res.fromRevision
        , "to_revision"    Aeson..= res.toRevision
        , "title_changed"  Aeson..= res.titleChanged
        , "format_changed" Aeson..= res.formatChanged
        , "body_diff"      Aeson..= res.bodyDiff
        ]

    toEncoding res = Aeson.pairs
        (  "document_id"    Aeson..= res.documentId
        <> "from_revision"  Aeson..= res.fromRevision
        <> "to_revision"    Aeson..= res.toRevision
        <> "title_changed"  Aeson..= res.titleChanged
        <> "format_changed" Aeson..= res.formatChanged
        <> "body_diff"      Aeson..= res.bodyDiff
        )

instance FromJSON RevisionCompareResponse where
    parseJSON = Aeson.withObject "RevisionCompareResponse" $ \ obj -> do
        docId    <- obj Aeson..: "document_id"
        fromRev  <- obj Aeson..: "from_revision"
        toRev    <- obj Aeson..: "to_revision"
        mTitleCh <- obj Aeson..:! "title_changed"
        mFmtCh   <- obj Aeson..:! "format_changed"
        diffVal  <- obj Aeson..: "body_diff"
        let res :: RevisionCompareResponse
            res = RevisionCompareResponse
                { documentId   = docId
                , fromRevision = fromRev
                , toRevision   = toRev
                , bodyDiff     = diffVal
                }
        case mTitleCh of
            Just tc | tc /= res.titleChanged ->
                fail "title_changed does not match from_revision/to_revision titles"
            _ -> pure ()
        case mFmtCh of
            Just fc | fc /= res.formatChanged ->
                fail "format_changed does not match from_revision/to_revision formats"
            _ -> pure ()
        pure res

-- | 過去リビジョン復元 API (@POST /api/documents/{id}/revisions/{revision}/restore@) のリクエスト DTO。
-- @baseRevision@ を指定した場合は現在の最新リビジョン番号と照合し、不一致時は 409 Conflict を返却する。
-- 空オブジェクト @{}@ でのリクエストも許容する。
newtype RestoreRevisionRequest = RestoreRevisionRequest
    { baseRevision :: Maybe RevisionNumber
      -- ^ 楽観的排他制御用の期待リビジョン番号 (任意)
    } deriving (Eq, Show)

-- | 楽観的排他指定なしの既定復元リクエスト。
defaultRestoreRevisionRequest :: RestoreRevisionRequest
defaultRestoreRevisionRequest = RestoreRevisionRequest
    { baseRevision = Nothing
    }

instance ToText RestoreRevisionRequest where
    toText req = case req.baseRevision of
        Nothing  -> "RestoreRevisionRequest(baseRevision=none)"
        Just rev -> "RestoreRevisionRequest(baseRevision=" <> toText rev <> ")"

instance ToJSON RestoreRevisionRequest where
    toJSON req = Aeson.object baseRevisionPair
      where
        baseRevisionPair :: [Pair]
        baseRevisionPair = case req.baseRevision of
            Nothing  -> []
            Just rev -> ["base_revision" Aeson..= rev]

    toEncoding req = Aeson.pairs
        (maybe mempty ("base_revision" Aeson..=) req.baseRevision)

instance FromJSON RestoreRevisionRequest where
    parseJSON = Aeson.withObject "RestoreRevisionRequest" $ \ obj ->
        RestoreRevisionRequest <$> obj Aeson..:? "base_revision"

-- | 既存リビジョンのメモおよび名前付きスナップショットラベル更新 API
-- (@PUT /api/documents/{id}/revisions/{revision}/metadata@) のリクエスト DTO。
-- @null@ またはフィールド省略時は当該項目をクリアする。
data UpdateRevisionMetadataRequest = UpdateRevisionMetadataRequest
    { note          :: !(Maybe RevisionNote)
      -- ^ 更新後のリビジョンメモ (@Nothing@ / @null@ で解除)
    , snapshotLabel :: !(Maybe SnapshotLabel)
      -- ^ 更新後の名前付きスナップショットラベル (@Nothing@ / @null@ で解除)
    } deriving (Eq, Show)

instance ToText UpdateRevisionMetadataRequest where
    toText req =
        "UpdateRevisionMetadataRequest(note="
            <> maybe "none" toText req.note
            <> ", label="
            <> maybe "none" toText req.snapshotLabel
            <> ")"

instance ToJSON UpdateRevisionMetadataRequest where
    toJSON req = Aeson.object
        [ "note"           Aeson..= req.note
        , "snapshot_label" Aeson..= req.snapshotLabel
        ]

    toEncoding req = Aeson.pairs
        (  "note"           Aeson..= req.note
        <> "snapshot_label" Aeson..= req.snapshotLabel
        )

instance FromJSON UpdateRevisionMetadataRequest where
    parseJSON = Aeson.withObject "UpdateRevisionMetadataRequest" $ \ obj ->
        UpdateRevisionMetadataRequest
            <$> obj Aeson..:? "note"
            <*> obj Aeson..:? "snapshot_label"

-- | @keep_latest@ が許容範囲 ('minPruneKeepLatest'..'maxPruneKeepLatest') 内であることを検証して 'PositiveInt' を返す。
mkPruneKeepLatest :: Int -> Either ValidationError PositiveInt
mkPruneKeepLatest raw
    | raw < minPruneKeepLatest || raw > maxPruneKeepLatest =
        Left (RevisionValError (InvalidPruneKeepLatest raw minPruneKeepLatest maxPruneKeepLatest))
    | otherwise = case mkPositiveInt raw of
        Left _    -> Left (RevisionValError (InvalidPruneKeepLatest raw minPruneKeepLatest maxPruneKeepLatest))
        Right pos -> Right pos

-- | 過去リビジョン削除 API (@POST /api/documents/{id}/revisions/prune@) の削除対象指定。
-- 常に古い側から連続削除し、最新リビジョンは保護される。
data PruneRevisionsTarget
    = PruneKeepLatest !PositiveInt
      -- ^ 直近 N 版 (@1..maxPruneKeepLatest@) を残してそれ以前を削除する
    | PruneBeforeRevision !RevisionNumber
      -- ^ 指定リビジョン番号より古い版 (@revision < target@) を削除する
    deriving (Eq, Show)

instance ToText PruneRevisionsTarget where
    toText (PruneKeepLatest n)        = "keep_latest=" <> Txt.pack (show (positiveIntValue n))
    toText (PruneBeforeRevision rev)  = "before_revision=r" <> toText rev

-- | 過去リビジョン削除 API (@POST /api/documents/{id}/revisions/prune@) のリクエスト DTO。
-- @keep_latest@ と @before_revision@ は必ずどちらか一方のみを指定する。
data PruneRevisionsRequest = PruneRevisionsRequest
    { target       :: !PruneRevisionsTarget
      -- ^ 削除基準 ('PruneKeepLatest' または 'PruneBeforeRevision')
    , baseRevision :: !(Maybe RevisionNumber)
      -- ^ 楽観ロック用の期待リビジョン番号 (不一致時は 409 Conflict)
    , dryRun       :: !Bool
      -- ^ 'True' の場合は DB を変更せず削除件数・削減見込みバイト数のみ返す
    } deriving (Eq, Show)

instance ToText PruneRevisionsRequest where
    toText req =
        "PruneRevisionsRequest("
            <> toText req.target
            <> ", baseRevision="
            <> maybe "none" toText req.baseRevision
            <> ", dryRun="
            <> (if req.dryRun then "true" else "false")
            <> ")"

instance ToJSON PruneRevisionsRequest where
    toJSON req = Aeson.object $
        targetPair
            <> [ "base_revision" Aeson..= rev | Just rev <- [req.baseRevision] ]
            <> [ "dry_run" Aeson..= req.dryRun ]
      where
        targetPair :: [Pair]
        targetPair = case req.target of
            PruneKeepLatest n       -> ["keep_latest"     Aeson..= n]
            PruneBeforeRevision rev -> ["before_revision" Aeson..= rev]

    toEncoding req = Aeson.pairs
        (  targetEnc
        <> maybe mempty ("base_revision" Aeson..=) req.baseRevision
        <> "dry_run" Aeson..= req.dryRun
        )
      where
        targetEnc :: Aeson.Series
        targetEnc = case req.target of
            PruneKeepLatest n       -> "keep_latest"     Aeson..= n
            PruneBeforeRevision rev -> "before_revision" Aeson..= rev

instance FromJSON PruneRevisionsRequest where
    parseJSON = Aeson.withObject "PruneRevisionsRequest" $ \ obj -> do
        mKeepRaw   <- obj Aeson..:? "keep_latest"
        mBeforeRaw <- obj Aeson..:? "before_revision"
        mBaseRev   <- obj Aeson..:? "base_revision"
        isDryRun   <- obj Aeson..:! "dry_run" Aeson..!= False
        targetVal  <- case (mKeepRaw, mBeforeRaw) of
            (Just _, Just _) ->
                fail (Txt.unpack (toText (RevisionValError PruneRevisionsConflictingTarget)))
            (Nothing, Nothing) ->
                fail (Txt.unpack (toText (RevisionValError PruneRevisionsMissingTarget)))
            (Just rawKeep, Nothing) ->
                either (fail . Txt.unpack . toText) (pure . PruneKeepLatest) (mkPruneKeepLatest rawKeep)
            (Nothing, Just beforeRev) ->
                pure (PruneBeforeRevision beforeRev)
        pure PruneRevisionsRequest
            { target       = targetVal
            , baseRevision = mBaseRev
            , dryRun       = isDryRun
            }

-- | 過去リビジョン削除 API (@POST /api/documents/{id}/revisions/prune@) のレスポンス DTO。
data PruneRevisionsResponse = PruneRevisionsResponse
    { documentId                :: !DocumentId
      -- ^ 対象文書 ID
    , deletedCount              :: !NonNegativeInt
      -- ^ 削除された (または @dry_run@ 時に削除予定の) リビジョン件数
    , remainingCount            :: !PositiveInt
      -- ^ 削除後に残存するリビジョン件数 (最新リビジョンが必ず残るため 1 以上)
    , freedBytes                :: !NonNegativeInt64
      -- ^ 削減された (または @dry_run@ 時に削減見込みの) UTF-8 バイト数
    , deletedNamedSnapshotCount :: !NonNegativeInt
      -- ^ 削除対象に含まれる名前付きスナップショット (@snapshot_label IS NOT NULL@) の件数
    , oldestRemainingRevision   :: !RevisionNumber
      -- ^ 削除後に残存する最古のリビジョン番号
    , currentRevision           :: !RevisionNumber
      -- ^ 文書の現在の最新リビジョン番号 (単調増加のため不変)
    , storageBytes              :: !NonNegativeInt64
      -- ^ 削除後 (または @dry_run@ 時は削除見込み後) の文書総使用バイト数
    , dryRun                    :: !Bool
      -- ^ プレビュー実行 (@dry_run = true@) であったかどうか
    } deriving (Eq, Show)

instance ToText PruneRevisionsResponse where
    toText res =
        "PruneRevisionsResponse("
            <> toText res.documentId
            <> ", deleted="
            <> toText res.deletedCount
            <> ", remaining="
            <> toText res.remainingCount
            <> ", freedBytes="
            <> toText res.freedBytes
            <> ", dryRun="
            <> (if res.dryRun then "true" else "false")
            <> ")"

instance ToJSON PruneRevisionsResponse where
    toJSON res = Aeson.object
        [ "document_id"                  Aeson..= res.documentId
        , "deleted_count"                Aeson..= res.deletedCount
        , "remaining_count"              Aeson..= res.remainingCount
        , "freed_bytes"                  Aeson..= res.freedBytes
        , "deleted_named_snapshot_count" Aeson..= res.deletedNamedSnapshotCount
        , "oldest_remaining_revision"    Aeson..= res.oldestRemainingRevision
        , "current_revision"             Aeson..= res.currentRevision
        , "storage_bytes"                Aeson..= res.storageBytes
        , "dry_run"                      Aeson..= res.dryRun
        ]

    toEncoding res = Aeson.pairs
        (  "document_id"                  Aeson..= res.documentId
        <> "deleted_count"                Aeson..= res.deletedCount
        <> "remaining_count"              Aeson..= res.remainingCount
        <> "freed_bytes"                  Aeson..= res.freedBytes
        <> "deleted_named_snapshot_count" Aeson..= res.deletedNamedSnapshotCount
        <> "oldest_remaining_revision"    Aeson..= res.oldestRemainingRevision
        <> "current_revision"             Aeson..= res.currentRevision
        <> "storage_bytes"                Aeson..= res.storageBytes
        <> "dry_run"                      Aeson..= res.dryRun
        )

instance FromJSON PruneRevisionsResponse where
    parseJSON = Aeson.withObject "PruneRevisionsResponse" $ \ obj ->
        PruneRevisionsResponse
            <$> obj Aeson..: "document_id"
            <*> obj Aeson..: "deleted_count"
            <*> obj Aeson..: "remaining_count"
            <*> obj Aeson..: "freed_bytes"
            <*> obj Aeson..: "deleted_named_snapshot_count"
            <*> obj Aeson..: "oldest_remaining_revision"
            <*> obj Aeson..: "current_revision"
            <*> obj Aeson..: "storage_bytes"
            <*> obj Aeson..: "dry_run"
