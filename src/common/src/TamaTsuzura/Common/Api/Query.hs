{-# LANGUAGE DuplicateRecordFields      #-}
{-# LANGUAGE GeneralizedNewtypeDeriving #-}
{-# LANGUAGE NoFieldSelectors           #-}
{-# LANGUAGE OverloadedRecordDot        #-}
{-# LANGUAGE OverloadedStrings          #-}

-- | ヘルスチェック・バージョン情報および文書一覧クエリ・フィルタ型。
module TamaTsuzura.Common.Api.Query
    ( -- * ヘルスチェック・バージョン情報
      HealthStatus(..)
    , healthOk
    , SystemVersionInfo(..)
    , emptySystemVersionInfo
      -- * 一覧クエリ・フィルタ型
    , DocumentStatusFilter(..)
    , defaultDocumentStatusFilter
    , parseDocumentStatusFilter
    , matchesDocumentStatus
    , DocumentSortOrder(..)
    , defaultDocumentSortOrder
    , parseDocumentSortOrder
    , FolderFilter(..)
    , TagFilterMode(..)
    , defaultTagFilterMode
    , parseTagFilterMode
    , TagFilter(..)
    , matchesTagFilter
    , SearchQuery
    , mkSearchQuery
    , ListLimit
    , mkListLimit
    , defaultListLimitValue
    , listLimitValue
    , ListOffset
    , mkListOffset
    , defaultListOffsetValue
    , listOffsetValue
    , ListCursor
    , mkListCursor
    , listCursorValue
    , DocumentListQuery(..)
    , defaultDocumentListQuery
    ) where

import           Data.Aeson                    (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                    as Aeson
import qualified Data.Char                     as Char
import           Data.Maybe                    (isJust, isNothing)
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import           Data.Time.Clock               (UTCTime)
import           TamaTsuzura.Common.Document
    ( DocumentFormat
    , FolderPath
    , TagSet
    , memberTag
    , tagSetSize
    , tagSetToList
    )
import           TamaTsuzura.Common.ToText     (ToText(..))
import           TamaTsuzura.Common.Util       (isUrlSafeAsciiChar, showInt)
import           TamaTsuzura.Common.Validation
    ( QueryValidationError(..)
    , ValidationError(..)
    , defaultListLimit
    , maxListCursorLength
    , maxListLimit
    , maxSearchQueryLength
    , minListLimit
    )

-- | ヘルスチェック API (@GET /api/health@) のレスポンス表現。
-- OpenAPI 仕様 (@docs/api/openapi.yaml@) と一致する JSON 形式を保証する。
data HealthStatus = HealthStatus
    { status              :: !Text
      -- ^ サーバ稼働状態を示すステータス文字列 (正常時は @"ok"@)
    , registrationEnabled :: !Bool
      -- ^ 新規ユーザー登録 (@POST /api/auth/register@) が許可されているか
    } deriving (Eq, Show)

instance ToText HealthStatus where
    toText health = health.status

instance ToJSON HealthStatus where
    toJSON health = Aeson.object
        [ "status"               Aeson..= health.status
        , "registration_enabled" Aeson..= health.registrationEnabled
        ]

    toEncoding health = Aeson.pairs
        (  "status"               Aeson..= health.status
        <> "registration_enabled" Aeson..= health.registrationEnabled
        )

instance FromJSON HealthStatus where
    parseJSON = Aeson.withObject "HealthStatus" $ \ obj ->
        HealthStatus
            <$> obj Aeson..:  "status"
            <*> obj Aeson..:! "registration_enabled" Aeson..!= True

-- | 正常稼働時の標準ヘルスチェック値 (新規登録許可)。
healthOk :: HealthStatus
healthOk = HealthStatus
    { status              = "ok"
    , registrationEnabled = True
    }

-- | サーバのビルド・デプロイバージョン情報 (@GET /api/system/version@) のレスポンス表現。
-- 未認証エンドポイント (@/api/health@) とは分離し、認証済みセッション経由でのみ配信する。
-- ローカル開発時など環境変数が未設定の項目は @Nothing@ (JSON @null@) となる。
data SystemVersionInfo = SystemVersionInfo
    { commit     :: !(Maybe Text)
      -- ^ ビルド時の Git 短縮コミットハッシュ (例: @"a1b2c3d"@ / @"a1b2c3d-dirty"@)
    , commitDate :: !(Maybe Text)
      -- ^ 最終コミット日時 (ISO 8601 形式)
    , builtAt    :: !(Maybe Text)
      -- ^ サーバ／デプロイバンドルのビルド日時 (UTC ISO 8601 形式)
    , deployedAt :: !(Maybe Text)
      -- ^ 対象ホストへのデプロイ日時 (UTC ISO 8601 形式、ローカル起動時は @Nothing@)
    } deriving (Eq, Show)

instance ToJSON SystemVersionInfo where
    toJSON info = Aeson.object
        [ "commit"      Aeson..= info.commit
        , "commit_date" Aeson..= info.commitDate
        , "built_at"    Aeson..= info.builtAt
        , "deployed_at" Aeson..= info.deployedAt
        ]

    toEncoding info = Aeson.pairs
        (  "commit"      Aeson..= info.commit
        <> "commit_date" Aeson..= info.commitDate
        <> "built_at"    Aeson..= info.builtAt
        <> "deployed_at" Aeson..= info.deployedAt
        )

instance FromJSON SystemVersionInfo where
    parseJSON = Aeson.withObject "SystemVersionInfo" $ \ obj ->
        SystemVersionInfo
            <$> obj Aeson..:? "commit"
            <*> obj Aeson..:? "commit_date"
            <*> obj Aeson..:? "built_at"
            <*> obj Aeson..:? "deployed_at"

-- | 全項目未設定の 'SystemVersionInfo'。
emptySystemVersionInfo :: SystemVersionInfo
emptySystemVersionInfo = SystemVersionInfo
    { commit     = Nothing
    , commitDate = Nothing
    , builtAt    = Nothing
    , deployedAt = Nothing
    }

-- | 文書一覧 API (@GET /api/documents@) の論理削除ステータスフィルタ。
data DocumentStatusFilter
    = StatusActive
      -- ^ 稼働中の文書のみ (@deleted_at IS NULL@、既定値)
    | StatusTrashed
      -- ^ ゴミ箱内の文書のみ (@deleted_at IS NOT NULL@)
    | StatusAll
      -- ^ 稼働中・ゴミ箱内を問わずすべての文書
    deriving (Eq, Ord, Enum, Bounded)

-- | 一覧取得時の既定ステータスフィルタ ('StatusActive')。
defaultDocumentStatusFilter :: DocumentStatusFilter
defaultDocumentStatusFilter = StatusActive

instance ToText DocumentStatusFilter where
    toText StatusActive  = "active"
    toText StatusTrashed = "trashed"
    toText StatusAll     = "all"

instance Show DocumentStatusFilter where
    show = Txt.unpack . toText

instance ToJSON DocumentStatusFilter where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON DocumentStatusFilter where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack . toText) pure (parseDocumentStatusFilter raw)

-- | クエリ文字列から 'DocumentStatusFilter' を解釈する。
parseDocumentStatusFilter :: Text -> Either ValidationError DocumentStatusFilter
parseDocumentStatusFilter "active"  = Right StatusActive
parseDocumentStatusFilter "trashed" = Right StatusTrashed
parseDocumentStatusFilter "all"     = Right StatusAll
parseDocumentStatusFilter raw       = Left (QueryValError (InvalidDocumentStatusFilter raw))

-- | 文書の @deletedAt@ が指定されたステータスフィルタに一致するか判定する。
matchesDocumentStatus :: DocumentStatusFilter -> Maybe UTCTime -> Bool
matchesDocumentStatus StatusActive  mDeletedAt = isNothing mDeletedAt
matchesDocumentStatus StatusTrashed mDeletedAt = isJust mDeletedAt
matchesDocumentStatus StatusAll     _          = True

-- | 文書一覧 API (@GET /api/documents@) のソート順指定。
data DocumentSortOrder
    = SortUpdatedDesc
      -- ^ 更新日時降順 (既定値: @updated_desc@)
    | SortUpdatedAsc
      -- ^ 更新日時昇順 (@updated_asc@)
    | SortCreatedDesc
      -- ^ 作成日時降順 (@created_desc@)
    | SortCreatedAsc
      -- ^ 作成日時昇順 (@created_asc@)
    | SortTitleAsc
      -- ^ タイトル昇順 (@title_asc@)
    | SortTitleDesc
      -- ^ タイトル降順 (@title_desc@)
    | SortDeletedDesc
      -- ^ 削除日時降順 (ゴミ箱向け: @deleted_desc@)
    | SortDeletedAsc
      -- ^ 削除日時昇順 (ゴミ箱向け: @deleted_asc@)
    deriving (Eq, Ord, Enum, Bounded)

-- | 一覧取得時の既定ソート順 ('SortUpdatedDesc')。
defaultDocumentSortOrder :: DocumentSortOrder
defaultDocumentSortOrder = SortUpdatedDesc

instance ToText DocumentSortOrder where
    toText SortUpdatedDesc = "updated_desc"
    toText SortUpdatedAsc  = "updated_asc"
    toText SortCreatedDesc = "created_desc"
    toText SortCreatedAsc  = "created_asc"
    toText SortTitleAsc    = "title_asc"
    toText SortTitleDesc   = "title_desc"
    toText SortDeletedDesc = "deleted_desc"
    toText SortDeletedAsc  = "deleted_asc"

instance Show DocumentSortOrder where
    show = Txt.unpack . toText

instance ToJSON DocumentSortOrder where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON DocumentSortOrder where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack . toText) pure (parseDocumentSortOrder raw)

-- | クエリ文字列から 'DocumentSortOrder' を解釈する。
parseDocumentSortOrder :: Text -> Either ValidationError DocumentSortOrder
parseDocumentSortOrder "updated_desc" = Right SortUpdatedDesc
parseDocumentSortOrder "updated_asc"  = Right SortUpdatedAsc
parseDocumentSortOrder "created_desc" = Right SortCreatedDesc
parseDocumentSortOrder "created_asc"  = Right SortCreatedAsc
parseDocumentSortOrder "title_asc"    = Right SortTitleAsc
parseDocumentSortOrder "title_desc"   = Right SortTitleDesc
parseDocumentSortOrder "deleted_desc" = Right SortDeletedDesc
parseDocumentSortOrder "deleted_asc"  = Right SortDeletedAsc
parseDocumentSortOrder raw            = Left (QueryValError (InvalidDocumentSortOrder raw))

-- | 文書一覧検索クエリ (@q@ パラメータ)。
-- 空白除去後に空でなく、制御文字を含まない 1〜'maxSearchQueryLength' 文字であることを保証する。
newtype SearchQuery = SearchQuery
    { unWrap :: Text
    } deriving (Eq, Ord)

instance ToText SearchQuery where
    toText sq = sq.unWrap

instance Show SearchQuery where
    show = Txt.unpack . toText

instance ToJSON SearchQuery where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON SearchQuery where
    parseJSON = Aeson.withText "SearchQuery" $ \ raw ->
        case mkSearchQuery raw of
            Left err       -> fail (Txt.unpack (toText err))
            Right Nothing  -> fail "SearchQuery must not be empty"
            Right (Just q) -> pure q

-- | 検索クエリ文字列を検証・正規化する。
-- 空白のみの入力は「検索フィルタなし」として @Right Nothing@ を返す。
mkSearchQuery :: Text -> Either ValidationError (Maybe SearchQuery)
mkSearchQuery raw
    | Txt.any Char.isControl raw = Left (QueryValError SearchQueryContainsControlChar)
    | Txt.null trimmed           = Right Nothing
    | len > maxSearchQueryLength = Left (QueryValError (SearchQueryTooLong len maxSearchQueryLength))
    | otherwise                  = Right (Just (SearchQuery trimmed))
  where
    trimmed :: Text
    trimmed = Txt.strip raw

    len :: Int
    len = Txt.length trimmed

-- | 一覧取得 API の件数上限 (@limit@: 'minListLimit' 〜 'maxListLimit')。
-- 許容範囲外の値を型レベルで排除するためコンストラクタを非公開とする。
newtype ListLimit = ListLimit
    { unWrap :: Int
    } deriving (Eq, Ord)

instance ToText ListLimit where
    toText limit = showInt limit.unWrap

instance Show ListLimit where
    show = Txt.unpack . toText

instance ToJSON ListLimit where
    toJSON limit = toJSON limit.unWrap
    toEncoding limit = toEncoding limit.unWrap

instance FromJSON ListLimit where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack . toText) pure (mkListLimit raw)

-- | 許容範囲内であることを検証して 'ListLimit' を構築する。
mkListLimit :: Int -> Either ValidationError ListLimit
mkListLimit n
    | n < minListLimit || n > maxListLimit = Left (QueryValError (ListLimitOutOfRange n minListLimit maxListLimit))
    | otherwise                            = Right (ListLimit n)

-- | 一覧取得件数上限の既定値 ('defaultListLimit')。
defaultListLimitValue :: ListLimit
defaultListLimitValue = ListLimit defaultListLimit

-- | 検証済み 'ListLimit' から生の 'Int' 値を取り出す。
listLimitValue :: ListLimit -> Int
listLimitValue limit = limit.unWrap

-- | 一覧取得 API の開始位置オフセット (@offset@: 0 以上)。
-- 負数の混入を型レベルで排除するためコンストラクタを非公開とする。
newtype ListOffset = ListOffset
    { unWrap :: Int
    } deriving (Eq, Ord)

instance ToText ListOffset where
    toText offset = showInt offset.unWrap

instance Show ListOffset where
    show = Txt.unpack . toText

instance ToJSON ListOffset where
    toJSON offset = toJSON offset.unWrap
    toEncoding offset = toEncoding offset.unWrap

instance FromJSON ListOffset where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack . toText) pure (mkListOffset raw)

-- | 0 以上であることを検証して 'ListOffset' を構築する。
mkListOffset :: Int -> Either ValidationError ListOffset
mkListOffset n
    | n < 0     = Left (QueryValError (NegativeListOffset n))
    | otherwise = Right (ListOffset n)

-- | 一覧取得オフセットの既定値 (0)。
defaultListOffsetValue :: ListOffset
defaultListOffsetValue = ListOffset 0

-- | 検証済み 'ListOffset' から生の 'Int' 値を取り出す。
listOffsetValue :: ListOffset -> Int
listOffsetValue offset = offset.unWrap

-- | キーセットページネーション用の不透明カーソル (@cursor@ / @next_cursor@、M80 RF-API-06)。
-- URL セーフな ASCII 英数字・ハイフン・アンダースコア (Base64URL 無パディング形式、1〜'maxListCursorLength' 文字) のみを許可し、
-- 不正なカーソル文字列の混入を型レベルで排除する。
newtype ListCursor = ListCursor
    { unWrap :: Text
    } deriving (Eq, Ord, ToText)

instance Show ListCursor where
    show = Txt.unpack . toText

instance ToJSON ListCursor where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON ListCursor where
    parseJSON = Aeson.withText "ListCursor" $ \ raw ->
        either (fail . Txt.unpack . toText) pure (mkListCursor raw)

-- | 文字列が URL セーフかつ許容長以内であることを検証して 'ListCursor' を構築する。
mkListCursor :: Text -> Either ValidationError ListCursor
mkListCursor raw
    | Txt.null raw                         = Left (QueryValError (InvalidListCursor "cursor must not be empty"))
    | len > maxListCursorLength            = Left (QueryValError (InvalidListCursor ("cursor length " <> showInt len <> " exceeds maximum " <> showInt maxListCursorLength)))
    | not (Txt.all isUrlSafeAsciiChar raw) = Left (QueryValError (InvalidListCursor "cursor contains invalid characters"))
    | otherwise                            = Right (ListCursor raw)
  where
    len :: Int
    len = Txt.length raw

-- | 検証済み 'ListCursor' から生のトークン文字列を取り出す。
listCursorValue :: ListCursor -> Text
listCursorValue cur = cur.unWrap

-- | 文書一覧 API (@GET /api/documents@) のフォルダ絞り込み条件。
-- 特定フォルダ指定とルート直下（未分類 @folder IS NULL@）指定の矛盾状態を型で排除する。
data FolderFilter
    = FolderFilterAll
      -- ^ フォルダ絞り込みなし (既定)
    | FolderFilterRoot
      -- ^ ルート直下 (未分類: @folder IS NULL@) の文書のみ
    | FolderFilterPath !FolderPath !Bool
      -- ^ 指定フォルダに属する文書のみ (第 2 引数 'True' で配下サブフォルダを含む)
    deriving (Eq, Ord, Show)

-- | 複数タグ絞り込み (@GET /api/documents?tags=...&tag_mode=...@) の論理結合モード。
data TagFilterMode
    = TagModeAnd
      -- ^ 指定したすべてのタグを持つ文書に一致 (既定: @"and"@)
    | TagModeOr
      -- ^ 指定したいずれかのタグを持つ文書に一致 (@"or"@)
    deriving (Eq, Ord, Enum, Bounded)

-- | 複数タグ絞り込み時の既定結合モード ('TagModeAnd')。
defaultTagFilterMode :: TagFilterMode
defaultTagFilterMode = TagModeAnd

instance ToText TagFilterMode where
    toText TagModeAnd = "and"
    toText TagModeOr  = "or"

instance Show TagFilterMode where
    show = Txt.unpack . toText

instance ToJSON TagFilterMode where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON TagFilterMode where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack . toText) pure (parseTagFilterMode raw)

-- | クエリ文字列・JSON 文字列から 'TagFilterMode' を解釈する。
parseTagFilterMode :: Text -> Either ValidationError TagFilterMode
parseTagFilterMode "and" = Right TagModeAnd
parseTagFilterMode "or"  = Right TagModeOr
parseTagFilterMode raw   = Left (QueryValError (InvalidTagFilterMode raw))

-- | 文書一覧 API (@GET /api/documents@) およびオフライン検索共通のタグ絞り込み条件。
-- 特定タグ指定とタグなし (@untagged=true@) の矛盾状態を型で排除する。
data TagFilter
    = TagFilterAll
      -- ^ タグ絞り込みなし (既定)
    | TagFilterUntagged
      -- ^ タグが付与されていない文書のみ (@untagged=true@)
    | TagFilterTags !TagSet !TagFilterMode
      -- ^ 指定タグ集合に対する AND / OR 絞り込み
    deriving (Eq, Ord, Show)

-- | 文書のタグ集合 ('TagSet') が指定された 'TagFilter' に一致するかを判定する。
matchesTagFilter :: TagFilter -> TagSet -> Bool
matchesTagFilter TagFilterAll _                          = True
matchesTagFilter TagFilterUntagged docTags               = tagSetSize docTags == 0
matchesTagFilter (TagFilterTags targetTags mode) docTags =
    case tagSetToList targetTags of
        [] -> True
        ts -> case mode of
            TagModeAnd -> all (`memberTag` docTags) ts
            TagModeOr  -> any (`memberTag` docTags) ts

-- | 文書一覧取得 (@GET /api/documents@) の検証済みクエリ条件。
data DocumentListQuery = DocumentListQuery
    { status       :: !DocumentStatusFilter
      -- ^ 論理削除ステータスフィルタ (既定: 'StatusActive')
    , tagFilter    :: !TagFilter
      -- ^ タグ絞り込み条件 (既定: 'TagFilterAll'。単一タグ・複数タグ AND/OR・タグなし)
    , folderFilter :: !FolderFilter
      -- ^ フォルダ絞り込み条件 (既定: 'FolderFilterAll')
    , formatFilter :: !(Maybe DocumentFormat)
      -- ^ 文書フォーマット絞り込み条件 (既定: 'Nothing' = すべて)
    , pinnedOnly   :: !Bool
      -- ^ ピン留め文書のみへ絞り込むか (既定: 'False')
    , search       :: !(Maybe SearchQuery)
      -- ^ タイトル・本文・フォルダ・タグ横断の複数語 AND / 除外 (@-term@) 検索クエリ
    , sort         :: !DocumentSortOrder
      -- ^ 一覧の並び順 (既定: 'SortUpdatedDesc'、ピン留め文書を先頭優先)
    , limit        :: !ListLimit
      -- ^ 1 回の取得件数上限
    , offset       :: !ListOffset
      -- ^ 取得開始位置のオフセット (互換維持。@cursor@ と排他)
    , cursor       :: !(Maybe ListCursor)
      -- ^ キーセットページネーション用の不透明カーソル (@next_cursor@ の引き継ぎ値。@offset@ と排他)
    } deriving (Eq, Show)

instance ToText DocumentListQuery where
    toText query =
        "status=" <> toText query.status
            <> ", sort=" <> toText query.sort
            <> ", limit=" <> toText query.limit
            <> maybe (", offset=" <> toText query.offset) (\ cur -> ", cursor=" <> toText cur) query.cursor

-- | パラメータ未指定時の既定一覧クエリ条件。
defaultDocumentListQuery :: DocumentListQuery
defaultDocumentListQuery = DocumentListQuery
    { status       = defaultDocumentStatusFilter
    , tagFilter    = TagFilterAll
    , folderFilter = FolderFilterAll
    , formatFilter = Nothing
    , pinnedOnly   = False
    , search       = Nothing
    , sort         = defaultDocumentSortOrder
    , limit        = defaultListLimitValue
    , offset       = defaultListOffsetValue
    , cursor       = Nothing
    }
