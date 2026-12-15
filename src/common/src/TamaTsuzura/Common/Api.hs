{-# LANGUAGE DataKinds                  #-}
{-# LANGUAGE DuplicateRecordFields      #-}
{-# LANGUAGE GeneralizedNewtypeDeriving #-}
{-# LANGUAGE NoFieldSelectors           #-}
{-# LANGUAGE OverloadedRecordDot        #-}
{-# LANGUAGE OverloadedStrings          #-}

module TamaTsuzura.Common.Api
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
    , DocumentListQuery(..)
    , defaultDocumentListQuery
      -- * 文書 CRUD リクエスト / レスポンス DTO
    , CreateDocumentRequest(..)
    , defaultCreateDocumentRequest
    , validateCreateDocumentRequest
    , UpdateDocumentRequest(..)
    , validateUpdateDocumentRequest
    , UpdateDocumentPinRequest(..)
    , DocumentListResponse(..)
    , mkDocumentListResponse
    , TagCountEntry(..)
    , TagListResponse(..)
    , emptyTagListResponse
    , mkSimpleTagListResponse
    , FolderCountEntry(..)
    , FolderListResponse(..)
    , emptyFolderListResponse
    , mkSimpleFolderListResponse
      -- * 文書一括操作・フォルダ／タグ管理 DTO (M66)
    , DocumentBatchAction(..)
    , DocumentBatchRequest(..)
    , validateDocumentBatchRequest
    , DocumentBatchResponse(..)
    , batchAffectedCount
    , RenameFolderRequest(..)
    , validateRenameFolderRequest
    , isDescendantFolderPath
    , FolderDeleteMode(..)
    , parseFolderDeleteMode
    , DeleteFolderRequest(..)
    , FolderMutationResponse(..)
    , RenameTagRequest(..)
    , validateRenameTagRequest
    , TagMutationResponse(..)
      -- * 共通エラーレスポンス
    , ApiErrorCode(..)
    , parseApiErrorCode
    , ApiError(..)
    , validationErrorToApiError
    ) where

import           Data.Aeson                    (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                    as Aeson
import           Data.Aeson.Types              (Pair)
import qualified Data.Aeson.Types              as AesonTypes
import qualified Data.Char                     as Char
import           Data.Map.Strict               (Map)
import qualified Data.Map.Strict               as Map
import           Data.Maybe                    (isJust, isNothing)
import           Data.Set                      (Set)
import qualified Data.Set                      as Set
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import           Data.Time.Clock               (UTCTime)
import           GHC.Records                   (HasField(..))
import           TamaTsuzura.Common.Document
    ( DocumentBody
    , DocumentFormat
    , DocumentId
    , DocumentSummary
    , DocumentTitle
    , FolderPath
    , RevisionNumber
    , Tag
    , TagSet
    , defaultDocumentFormat
    , emptyDocumentBody
    , emptyDocumentTitle
    , emptyTagSet
    , memberTag
    , tagSetSize
    , tagSetToList
    , validateDocumentBody
    )
import           TamaTsuzura.Common.Quantity
    ( NonNegativeInt
    , clampNonNegativeInt
    , zeroNonNegativeInt
    )
import           TamaTsuzura.Common.Revision
    ( RevisionNote
    , SnapshotLabel
    )
import           TamaTsuzura.Common.Search     (SearchMatchInfo)
import           TamaTsuzura.Common.ToText     (ToText(..))
import           TamaTsuzura.Common.Validation
    ( DocumentValidationError(..)
    , PreferencesValidationError(..)
    , QueryValidationError(..)
    , TemplateValidationError(..)
    , ValidationError(..)
    , defaultListLimit
    , maxBatchDocumentIds
    , maxListLimit
    , maxSearchQueryLength
    , minListLimit
    , validationErrorField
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
newtype SearchQuery = SearchQuery Text
    deriving (Eq, Ord, ToText)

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
    toText limit = Txt.pack (show limit.unWrap)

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
    toText offset = Txt.pack (show offset.unWrap)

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
      -- ^ 取得開始位置のオフセット
    } deriving (Eq, Show)

instance ToText DocumentListQuery where
    toText query =
        "status=" <> toText query.status
            <> ", sort=" <> toText query.sort
            <> ", limit=" <> toText query.limit
            <> ", offset=" <> toText query.offset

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
    }

-- | 文書新規作成 API (@POST /api/documents@) のリクエスト DTO。
-- モバイルからの即時メモ作成を容易にするため、JSON 受信時は全フィールド省略可能とし安全な既定値を補う。
data CreateDocumentRequest = CreateDocumentRequest
    { title         :: !DocumentTitle
      -- ^ 文書タイトル (省略時は空タイトル)
    , body          :: !DocumentBody
      -- ^ 文書本文 (省略時は空本文)
    , format        :: !DocumentFormat
      -- ^ 文書フォーマット (省略時は 'FormatMarkdown')
    , folder        :: !(Maybe FolderPath)
      -- ^ 所属フォルダパス (省略時または @null@ はルート)
    , tags          :: !TagSet
      -- ^ 付与タグ集合 (省略時は空集合)
    , isPinned      :: !Bool
      -- ^ 作成時のピン留め状態 (省略時は 'False')
    , revisionNote  :: !(Maybe RevisionNote)
      -- ^ 初版 (r1) へ付与する任意メモ (省略時または @null@ は未設定)
    , snapshotLabel :: !(Maybe SnapshotLabel)
      -- ^ 初版 (r1) へ付与する名前付きスナップショットラベル (省略時または @null@ は未設定)
    } deriving (Eq, Show)

instance ToText CreateDocumentRequest where
    toText req = "CreateDocument(" <> toText req.title <> ", " <> toText req.format <> ")"

-- | 空の Markdown 文書をルートに作成するための既定リクエスト。
defaultCreateDocumentRequest :: CreateDocumentRequest
defaultCreateDocumentRequest = CreateDocumentRequest
    { title         = emptyDocumentTitle
    , body          = emptyDocumentBody
    , format        = defaultDocumentFormat
    , folder        = Nothing
    , tags          = emptyTagSet
    , isPinned      = False
    , revisionNote  = Nothing
    , snapshotLabel = Nothing
    }

instance ToJSON CreateDocumentRequest where
    toJSON req = Aeson.object $
        [ "title"     Aeson..= req.title
        , "body"      Aeson..= req.body
        , "format"    Aeson..= req.format
        , "folder"    Aeson..= req.folder
        , "tags"      Aeson..= req.tags
        , "is_pinned" Aeson..= req.isPinned
        ] <> revisionNotePair <> snapshotLabelPair
      where
        revisionNotePair :: [Pair]
        revisionNotePair = case req.revisionNote of
            Nothing -> []
            Just n  -> ["revision_note" Aeson..= n]

        snapshotLabelPair :: [Pair]
        snapshotLabelPair = case req.snapshotLabel of
            Nothing -> []
            Just l  -> ["snapshot_label" Aeson..= l]

    toEncoding req = Aeson.pairs
        (  "title"     Aeson..= req.title
        <> "body"      Aeson..= req.body
        <> "format"    Aeson..= req.format
        <> "folder"    Aeson..= req.folder
        <> "tags"      Aeson..= req.tags
        <> "is_pinned" Aeson..= req.isPinned
        <> maybe mempty ("revision_note" Aeson..=) req.revisionNote
        <> maybe mempty ("snapshot_label" Aeson..=) req.snapshotLabel
        )

instance FromJSON CreateDocumentRequest where
    parseJSON = Aeson.withObject "CreateDocumentRequest" $ \ obj ->
        CreateDocumentRequest
            <$> obj Aeson..:! "title"     Aeson..!= emptyDocumentTitle
            <*> obj Aeson..:! "body"      Aeson..!= emptyDocumentBody
            <*> obj Aeson..:! "format"    Aeson..!= defaultDocumentFormat
            <*> obj Aeson..:? "folder"
            <*> obj Aeson..:! "tags"      Aeson..!= emptyTagSet
            <*> obj Aeson..:! "is_pinned" Aeson..!= False
            <*> obj Aeson..:? "revision_note"
            <*> obj Aeson..:? "snapshot_label"

-- | 新規作成リクエストの追加ドメイン制約 (本文バイト長上限) を検証する。
validateCreateDocumentRequest :: CreateDocumentRequest -> Either ValidationError CreateDocumentRequest
validateCreateDocumentRequest req = do
    _ <- validateDocumentBody req.body
    Right req

-- | 文書更新 API (@PUT /api/documents/{id}@) のリクエスト DTO。
-- PUT による全体置換の意図せぬフィールド消失を防ぐため、@title@・@body@・@format@・@tags@ を必須とする。
-- @isPinned@ は後方互換性とサイドバー独立ピン操作との競合防止のため任意 (@Nothing@ で既存値を維持) とする。
-- @baseRevision@ を指定した場合はサーバ側の最新リビジョン番号と照合し、不一致時は 409 Conflict を返却する
-- (省略または @null@ の場合は楽観的排他チェックを行わず上書きする)。
-- @baseUpdatedAt@ を指定した場合はサーバ側の最新更新日時 (@updated_at@) とも照合し、
-- リビジョン番号が変わらないフォルダ・タグのみ更新による他端末変更のサイレント巻き戻りを防止する。
data UpdateDocumentRequest = UpdateDocumentRequest
    { title         :: !DocumentTitle
      -- ^ 更新後タイトル (空文字可)
    , body          :: !DocumentBody
      -- ^ 更新後本文 (UTF-8)
    , format        :: !DocumentFormat
      -- ^ 更新後フォーマット種別
    , folder        :: !(Maybe FolderPath)
      -- ^ 更新後フォルダパス (@null@ または省略時はルートへ移動)
    , tags          :: !TagSet
      -- ^ 更新後タグ集合
    , isPinned      :: !(Maybe Bool)
      -- ^ 更新後ピン留め状態 (省略または @null@ の場合は既存のピン留め状態を維持)
    , baseRevision  :: !(Maybe RevisionNumber)
      -- ^ 楽観的排他制御用の期待リビジョン番号 (任意)
    , baseUpdatedAt :: !(Maybe UTCTime)
      -- ^ 楽観的排他制御用の期待更新日時 (任意、メタデータのみ更新の競合検出用)
    , revisionNote  :: !(Maybe RevisionNote)
      -- ^ 新規リビジョン作成時に付与する任意メモ (内容変化がない場合は無視される)
    , snapshotLabel :: !(Maybe SnapshotLabel)
      -- ^ 新規リビジョン作成時に付与する名前付きスナップショットラベル (内容変化がない場合は無視される)
    } deriving (Eq, Show)

instance ToText UpdateDocumentRequest where
    toText req = "UpdateDocument(" <> toText req.title <> ", " <> toText req.format <> ")"

instance ToJSON UpdateDocumentRequest where
    toJSON req = Aeson.object $
        [ "title"  Aeson..= req.title
        , "body"   Aeson..= req.body
        , "format" Aeson..= req.format
        , "folder" Aeson..= req.folder
        , "tags"   Aeson..= req.tags
        ] <> isPinnedPair <> baseRevisionPair <> baseUpdatedAtPair <> revisionNotePair <> snapshotLabelPair
      where
        isPinnedPair :: [Pair]
        isPinnedPair = case req.isPinned of
            Nothing -> []
            Just b  -> ["is_pinned" Aeson..= b]

        baseRevisionPair :: [Pair]
        baseRevisionPair = case req.baseRevision of
            Nothing  -> []
            Just rev -> ["base_revision" Aeson..= rev]

        baseUpdatedAtPair :: [Pair]
        baseUpdatedAtPair = case req.baseUpdatedAt of
            Nothing -> []
            Just ts -> ["base_updated_at" Aeson..= ts]

        revisionNotePair :: [Pair]
        revisionNotePair = case req.revisionNote of
            Nothing -> []
            Just n  -> ["revision_note" Aeson..= n]

        snapshotLabelPair :: [Pair]
        snapshotLabelPair = case req.snapshotLabel of
            Nothing -> []
            Just l  -> ["snapshot_label" Aeson..= l]

    toEncoding req = Aeson.pairs
        (  "title"  Aeson..= req.title
        <> "body"   Aeson..= req.body
        <> "format" Aeson..= req.format
        <> "folder" Aeson..= req.folder
        <> "tags"   Aeson..= req.tags
        <> maybe mempty ("is_pinned" Aeson..=) req.isPinned
        <> maybe mempty ("base_revision" Aeson..=) req.baseRevision
        <> maybe mempty ("base_updated_at" Aeson..=) req.baseUpdatedAt
        <> maybe mempty ("revision_note" Aeson..=) req.revisionNote
        <> maybe mempty ("snapshot_label" Aeson..=) req.snapshotLabel
        )

instance FromJSON UpdateDocumentRequest where
    parseJSON = Aeson.withObject "UpdateDocumentRequest" $ \ obj ->
        UpdateDocumentRequest
            <$> obj Aeson..:  "title"
            <*> obj Aeson..:  "body"
            <*> obj Aeson..:  "format"
            <*> obj Aeson..:? "folder"
            <*> obj Aeson..:  "tags"
            <*> obj Aeson..:? "is_pinned"
            <*> obj Aeson..:? "base_revision"
            <*> obj Aeson..:? "base_updated_at"
            <*> obj Aeson..:? "revision_note"
            <*> obj Aeson..:? "snapshot_label"

-- | 更新リクエストの追加ドメイン制約 (本文バイト長上限) を検証する。
validateUpdateDocumentRequest :: UpdateDocumentRequest -> Either ValidationError UpdateDocumentRequest
validateUpdateDocumentRequest req = do
    _ <- validateDocumentBody req.body
    Right req

-- | 軽量ピン留め切替 API (@PUT /api/documents/{id}/pin@) のリクエスト DTO。
-- 本文全再送やリビジョン・@updated_at@ 変更を行わずにピン留め状態のみを切り替える。
newtype UpdateDocumentPinRequest = UpdateDocumentPinRequest
    { isPinned :: Bool
      -- ^ 設定するピン留め状態 (@True@: ピン留め、@False@: 解除)
    } deriving (Eq, Show)

instance ToJSON UpdateDocumentPinRequest where
    toJSON req = Aeson.object
        [ "is_pinned" Aeson..= req.isPinned
        ]

    toEncoding req = Aeson.pairs
        ("is_pinned" Aeson..= req.isPinned)

instance FromJSON UpdateDocumentPinRequest where
    parseJSON = Aeson.withObject "UpdateDocumentPinRequest" $ \ obj ->
        UpdateDocumentPinRequest <$> obj Aeson..: "is_pinned"

-- | 文書一覧 API (@GET /api/documents@) のレスポンス DTO。
-- 将来のページネーション拡張に備え、裸の配列ではなくメタデータを含むオブジェクト形式で返す。
data DocumentListResponse = DocumentListResponse
    { documents     :: ![DocumentSummary]
      -- ^ 条件に一致した文書サマリ一覧 (更新日時降順)
    , total         :: !NonNegativeInt
      -- ^ @limit@ / @offset@ 適用前の総一致件数 (0 以上)
    , searchMatches :: !(Map DocumentId SearchMatchInfo)
      -- ^ 検索クエリ (@q@) 指定時の文書別本文一致スニペット・一致件数・先頭ヒット行 (非検索時は空マップ)
    } deriving (Eq, Show)

-- | スニペット情報なしの標準 'DocumentListResponse' を構築するヘルパ。
mkDocumentListResponse :: [DocumentSummary] -> Int -> DocumentListResponse
mkDocumentListResponse docs tot = DocumentListResponse
    { documents     = docs
    , total         = clampNonNegativeInt tot
    , searchMatches = Map.empty
    }

instance ToText DocumentListResponse where
    toText res =
        "DocumentListResponse(count="
            <> Txt.pack (show (length res.documents))
            <> ", total="
            <> toText res.total
            <> ")"

instance ToJSON DocumentListResponse where
    toJSON res = Aeson.object $
        [ "documents" Aeson..= res.documents
        , "total"     Aeson..= res.total
        ] <> [ "search_matches" Aeson..= res.searchMatches | not (Map.null res.searchMatches) ]

    toEncoding res = Aeson.pairs
        (  "documents" Aeson..= res.documents
        <> "total"     Aeson..= res.total
        <> if Map.null res.searchMatches
               then mempty
               else "search_matches" Aeson..= res.searchMatches
        )

instance FromJSON DocumentListResponse where
    parseJSON = Aeson.withObject "DocumentListResponse" $ \ obj ->
        DocumentListResponse
            <$> obj Aeson..:  "documents"
            <*> obj Aeson..:  "total"
            <*> obj Aeson..:! "search_matches" Aeson..!= Map.empty

-- | タグごとの所属文書件数エントリ (M66)。
data TagCountEntry = TagCountEntry
    { tag   :: !Tag
      -- ^ 正規化済みタグ名
    , count :: !NonNegativeInt
      -- ^ 対象ステータスで当該タグが付与されている文書件数 (0 以上、サーバ応答では 1 以上)
    } deriving (Eq, Show)

instance ToJSON TagCountEntry where
    toJSON entry = Aeson.object
        [ "tag"   Aeson..= entry.tag
        , "count" Aeson..= entry.count
        ]

    toEncoding entry = Aeson.pairs
        (  "tag"   Aeson..= entry.tag
        <> "count" Aeson..= entry.count
        )

instance FromJSON TagCountEntry where
    parseJSON = Aeson.withObject "TagCountEntry" $ \ obj ->
        TagCountEntry
            <$> obj Aeson..: "tag"
            <*> obj Aeson..: "count"

-- | タグ一覧 API (@GET /api/tags@) のレスポンス DTO。
-- 既存クライアント互換の @tags@ 配列を維持しつつ、タグ管理 UI 向けの文書件数配列 (@tag_counts@) を併載する。
data TagListResponse = TagListResponse
    { tags      :: ![Tag]
      -- ^ 対象ステータスで使用されている重複なし・昇順ソート済みタグ一覧
    , tagCounts :: ![TagCountEntry]
      -- ^ 各タグの所属文書件数一覧 (昇順)
    } deriving (Eq)

-- | タグおよび件数がすべて空の 'TagListResponse'。
emptyTagListResponse :: TagListResponse
emptyTagListResponse = TagListResponse
    { tags      = []
    , tagCounts = []
    }

-- | タグ一覧のみから件数未指定の 'TagListResponse' を構築する (主にテスト・互換用途)。
mkSimpleTagListResponse :: [Tag] -> TagListResponse
mkSimpleTagListResponse ts = TagListResponse
    { tags      = ts
    , tagCounts = []
    }

instance ToText TagListResponse where
    toText res = Txt.intercalate ", " (map toText res.tags)

instance Show TagListResponse where
    show = Txt.unpack . toText

instance ToJSON TagListResponse where
    toJSON res = Aeson.object
        [ "tags"       Aeson..= res.tags
        , "tag_counts" Aeson..= res.tagCounts
        ]

    toEncoding res = Aeson.pairs
        (  "tags"       Aeson..= res.tags
        <> "tag_counts" Aeson..= res.tagCounts
        )

instance FromJSON TagListResponse where
    parseJSON = Aeson.withObject "TagListResponse" $ \ obj ->
        TagListResponse
            <$> obj Aeson..:  "tags"
            <*> obj Aeson..:! "tag_counts" Aeson..!= []

-- | フォルダごとの直接所属文書件数エントリ。
-- 親フォルダ配下の合算件数はクライアント側のフォルダ階層ツリー構築時に集計する。
data FolderCountEntry = FolderCountEntry
    { folder :: !FolderPath
      -- ^ 正規化済みフォルダパス
    , count  :: !NonNegativeInt
      -- ^ 当該フォルダ直下に属する文書件数 (0 以上、サーバ応答では 1 以上)
    } deriving (Eq, Show)

instance ToJSON FolderCountEntry where
    toJSON entry = Aeson.object
        [ "folder" Aeson..= entry.folder
        , "count"  Aeson..= entry.count
        ]

    toEncoding entry = Aeson.pairs
        (  "folder" Aeson..= entry.folder
        <> "count"  Aeson..= entry.count
        )

instance FromJSON FolderCountEntry where
    parseJSON = Aeson.withObject "FolderCountEntry" $ \ obj ->
        FolderCountEntry
            <$> obj Aeson..: "folder"
            <*> obj Aeson..: "count"

-- | フォルダ一覧 API (@GET /api/folders@) のレスポンス DTO。
-- 既存クライアント互換の @folders@ 配列を維持しつつ、フォルダ階層ツリー表示および
-- ルート直下 (未分類) 絞り込み用の件数メタデータ (@folder_counts@, @root_count@, @total_count@) を併載する。
data FolderListResponse = FolderListResponse
    { folders      :: ![FolderPath]
      -- ^ 対象ステータスで使用されている重複なし・昇順ソート済みフォルダパス一覧
    , folderCounts :: ![FolderCountEntry]
      -- ^ 各フォルダ直下に属する文書件数一覧 (昇順)
    , rootCount    :: !NonNegativeInt
      -- ^ ルート直下 (未分類: @folder IS NULL@) の文書件数 (0 以上)
    , totalCount   :: !NonNegativeInt
      -- ^ 対象ステータス全体の総文書件数 (0 以上)
    } deriving (Eq)

-- | フォルダおよび文書件数がすべて空の 'FolderListResponse'。
emptyFolderListResponse :: FolderListResponse
emptyFolderListResponse = FolderListResponse
    { folders      = []
    , folderCounts = []
    , rootCount    = zeroNonNegativeInt
    , totalCount   = zeroNonNegativeInt
    }

-- | フォルダパス一覧のみから件数未指定の 'FolderListResponse' を構築する (主にテスト・互換用途)。
mkSimpleFolderListResponse :: [FolderPath] -> FolderListResponse
mkSimpleFolderListResponse fps = FolderListResponse
    { folders      = fps
    , folderCounts = []
    , rootCount    = zeroNonNegativeInt
    , totalCount   = zeroNonNegativeInt
    }

instance ToText FolderListResponse where
    toText res = Txt.intercalate ", " (map toText res.folders)

instance Show FolderListResponse where
    show = Txt.unpack . toText

instance ToJSON FolderListResponse where
    toJSON res = Aeson.object
        [ "folders"       Aeson..= res.folders
        , "folder_counts" Aeson..= res.folderCounts
        , "root_count"    Aeson..= res.rootCount
        , "total_count"   Aeson..= res.totalCount
        ]

    toEncoding res = Aeson.pairs
        (  "folders"       Aeson..= res.folders
        <> "folder_counts" Aeson..= res.folderCounts
        <> "root_count"    Aeson..= res.rootCount
        <> "total_count"   Aeson..= res.totalCount
        )

instance FromJSON FolderListResponse where
    parseJSON = Aeson.withObject "FolderListResponse" $ \ obj ->
        FolderListResponse
            <$> obj Aeson..:  "folders"
            <*> obj Aeson..:! "folder_counts" Aeson..!= []
            <*> obj Aeson..:! "root_count"    Aeson..!= zeroNonNegativeInt
            <*> obj Aeson..:! "total_count"   Aeson..!= zeroNonNegativeInt

-- | 文書一括操作 API (@POST /api/documents/batch@) で実行するアクション種別 (M66)。
data DocumentBatchAction
    = BatchSetFolder !(Maybe FolderPath)
      -- ^ 稼働中文書を指定フォルダへ移動 (@Nothing@ でルート未分類へ移動)
    | BatchAddTags !TagSet
      -- ^ 稼働中文書へ指定タグ群を追加 (既存タグと和集合、上限 'maxTagsPerDocument' 超過時は原子的拒否)
    | BatchRemoveTags !TagSet
      -- ^ 稼働中文書から指定タグ群を削除
    | BatchSetPinned !Bool
      -- ^ 稼働中文書のピン留め状態を一括設定
    | BatchSoftDelete
      -- ^ 稼働中文書を一括でゴミ箱へ移動 (ピン留めも自動解除)
    | BatchRestore
      -- ^ ゴミ箱内文書を一括で稼働状態へ復元
    | BatchPermanentDelete
      -- ^ ゴミ箱内文書を一括で完全削除 (稼働中文書は誤削除防止のためスキップ)
    deriving (Eq, Show)

-- | 文書一括操作 API (@POST /api/documents/batch@) のリクエスト DTO (M66)。
data DocumentBatchRequest = DocumentBatchRequest
    { documentIds :: ![DocumentId]
      -- ^ 操作対象の文書 ID 一覧 (1〜'maxBatchDocumentIds' 件、検証時に順序維持で重複除去)
    , action      :: !DocumentBatchAction
      -- ^ 実行する一括操作
    } deriving (Eq, Show)

instance ToJSON DocumentBatchRequest where
    toJSON req = Aeson.object $
        ("document_ids" Aeson..= req.documentIds) : actionPairs
      where
        actionPairs :: [Pair]
        actionPairs = case req.action of
            BatchSetFolder mFolder ->
                [ "action" Aeson..= ("set_folder" :: Text)
                , "folder" Aeson..= mFolder
                ]
            BatchAddTags ts ->
                [ "action" Aeson..= ("add_tags" :: Text)
                , "tags"   Aeson..= ts
                ]
            BatchRemoveTags ts ->
                [ "action" Aeson..= ("remove_tags" :: Text)
                , "tags"   Aeson..= ts
                ]
            BatchSetPinned pinned ->
                [ "action"    Aeson..= ("set_pinned" :: Text)
                , "is_pinned" Aeson..= pinned
                ]
            BatchSoftDelete ->
                [ "action" Aeson..= ("soft_delete" :: Text) ]
            BatchRestore ->
                [ "action" Aeson..= ("restore" :: Text) ]
            BatchPermanentDelete ->
                [ "action" Aeson..= ("permanent_delete" :: Text) ]

    toEncoding req = Aeson.pairs
        (  "document_ids" Aeson..= req.documentIds
        <> case req.action of
            BatchSetFolder mFolder ->
                "action" Aeson..= ("set_folder" :: Text)
                    <> "folder" Aeson..= mFolder
            BatchAddTags ts ->
                "action" Aeson..= ("add_tags" :: Text)
                    <> "tags" Aeson..= ts
            BatchRemoveTags ts ->
                "action" Aeson..= ("remove_tags" :: Text)
                    <> "tags" Aeson..= ts
            BatchSetPinned pinned ->
                "action" Aeson..= ("set_pinned" :: Text)
                    <> "is_pinned" Aeson..= pinned
            BatchSoftDelete ->
                "action" Aeson..= ("soft_delete" :: Text)
            BatchRestore ->
                "action" Aeson..= ("restore" :: Text)
            BatchPermanentDelete ->
                "action" Aeson..= ("permanent_delete" :: Text)
        )

instance FromJSON DocumentBatchRequest where
    parseJSON = Aeson.withObject "DocumentBatchRequest" $ \ obj -> do
        ids <- obj Aeson..: "document_ids"
        actName <- obj Aeson..: "action" :: AesonTypes.Parser Text
        act <- case actName of
            "set_folder" ->
                BatchSetFolder <$> obj Aeson..:? "folder"
            "add_tags" ->
                BatchAddTags <$> obj Aeson..: "tags"
            "remove_tags" ->
                BatchRemoveTags <$> obj Aeson..: "tags"
            "set_pinned" ->
                BatchSetPinned <$> obj Aeson..: "is_pinned"
            "soft_delete" ->
                pure BatchSoftDelete
            "restore" ->
                pure BatchRestore
            "permanent_delete" ->
                pure BatchPermanentDelete
            other ->
                fail ("Invalid batch action: " <> Txt.unpack other)
        pure DocumentBatchRequest
            { documentIds = ids
            , action      = act
            }

-- | 'DocumentBatchRequest' の件数上限・重複除去・タグ非空制約を検証・正規化する。
validateDocumentBatchRequest :: DocumentBatchRequest -> Either ValidationError DocumentBatchRequest
validateDocumentBatchRequest req
    | rawCount == 0 =
        Left (QueryValError EmptyBatchDocuments)
    | rawCount > maxBatchDocumentIds =
        Left (QueryValError (TooManyBatchDocuments rawCount maxBatchDocumentIds))
    | otherwise = do
        case req.action of
            BatchAddTags ts    | tagSetSize ts == 0 -> Left (QueryValError EmptyBatchTags)
            BatchRemoveTags ts | tagSetSize ts == 0 -> Left (QueryValError EmptyBatchTags)
            _                                       -> Right ()
        Right DocumentBatchRequest
            { documentIds = dedupPreservingOrder Set.empty req.documentIds
            , action      = req.action
            }
  where
    rawCount :: Int
    rawCount = length req.documentIds

    dedupPreservingOrder :: Set DocumentId -> [DocumentId] -> [DocumentId]
    dedupPreservingOrder _ [] = []
    dedupPreservingOrder seen (d : rest)
        | Set.member d seen = dedupPreservingOrder seen rest
        | otherwise         = d : dedupPreservingOrder (Set.insert d seen) rest

-- | 文書一括操作 API (@POST /api/documents/batch@) のレスポンス DTO (M66)。
-- @affected_count@ は 'affectedIds' の件数から一意に導出され、配列長との不整合を型で排除する。
data DocumentBatchResponse = DocumentBatchResponse
    { affectedIds :: ![DocumentId]
      -- ^ 実際に更新・削除された文書 ID 一覧
    , skippedIds  :: ![DocumentId]
      -- ^ 未存在・他ユーザー所有・対象外ステータスによりスキップされた文書 ID 一覧
    } deriving (Eq, Show)

-- | 一括操作で実際に更新・削除された文書件数 (@length affectedIds@) を導出する。
batchAffectedCount :: DocumentBatchResponse -> Int
batchAffectedCount res = length res.affectedIds

instance HasField "affectedCount" DocumentBatchResponse Int where
    getField = batchAffectedCount

instance ToJSON DocumentBatchResponse where
    toJSON res = Aeson.object
        [ "affected_count" Aeson..= res.affectedCount
        , "affected_ids"   Aeson..= res.affectedIds
        , "skipped_ids"    Aeson..= res.skippedIds
        ]

    toEncoding res = Aeson.pairs
        (  "affected_count" Aeson..= res.affectedCount
        <> "affected_ids"   Aeson..= res.affectedIds
        <> "skipped_ids"    Aeson..= res.skippedIds
        )

instance FromJSON DocumentBatchResponse where
    parseJSON = Aeson.withObject "DocumentBatchResponse" $ \ obj -> do
        mCnt <- obj Aeson..:! "affected_count"
        aff  <- obj Aeson..:  "affected_ids"
        skp  <- obj Aeson..:  "skipped_ids"
        case mCnt of
            Just cnt | cnt /= length aff ->
                fail "affected_count must equal length of affected_ids"
            _ -> pure DocumentBatchResponse
                { affectedIds = aff
                , skippedIds  = skp
                }

-- | フォルダ一括リネーム API (@POST /api/folders/rename@) のリクエスト DTO (M66)。
data RenameFolderRequest = RenameFolderRequest
    { fromFolder :: !FolderPath
      -- ^ リネーム元のフォルダパス (配下の子孫フォルダも一括で付け替える)
    , toFolder   :: !FolderPath
      -- ^ リネーム先のフォルダパス (既存フォルダ指定時は統合)
    } deriving (Eq, Show)

instance ToJSON RenameFolderRequest where
    toJSON req = Aeson.object
        [ "from_folder" Aeson..= req.fromFolder
        , "to_folder"   Aeson..= req.toFolder
        ]

    toEncoding req = Aeson.pairs
        (  "from_folder" Aeson..= req.fromFolder
        <> "to_folder"   Aeson..= req.toFolder
        )

instance FromJSON RenameFolderRequest where
    parseJSON = Aeson.withObject "RenameFolderRequest" $ \ obj ->
        RenameFolderRequest
            <$> obj Aeson..: "from_folder"
            <*> obj Aeson..: "to_folder"

-- | @child@ が @parent@ の真の子孫フォルダパス (@parent/...@) であるか判定する。
isDescendantFolderPath :: FolderPath -> FolderPath -> Bool
isDescendantFolderPath parent child =
    (toText parent <> "/") `Txt.isPrefixOf` toText child

-- | 'RenameFolderRequest' が同一パスや自身の配下への移動でないことを検証する。
validateRenameFolderRequest :: RenameFolderRequest -> Either ValidationError RenameFolderRequest
validateRenameFolderRequest req
    | req.fromFolder == req.toFolder =
        Left (QueryValError (FolderRenameSamePath (toText req.fromFolder)))
    | isDescendantFolderPath req.fromFolder req.toFolder =
        Left (QueryValError (FolderRenameIntoDescendant (toText req.fromFolder) (toText req.toFolder)))
    | otherwise =
        Right req

-- | フォルダ削除 API (@POST /api/folders/delete@) の配下文書処理方式 (M66)。
data FolderDeleteMode
    = FolderDeleteMoveToRoot
      -- ^ 配下文書のフォルダ設定を解除 (@folder = NULL@) してルート未分類へ退避
    | FolderDeleteTrashDocuments
      -- ^ 配下の稼働中文書をすべてゴミ箱へ移動 (ピン留めも自動解除)
    deriving (Eq, Ord, Enum, Bounded)

instance ToText FolderDeleteMode where
    toText FolderDeleteMoveToRoot     = "move_to_root"
    toText FolderDeleteTrashDocuments = "trash_documents"

instance Show FolderDeleteMode where
    show = Txt.unpack . toText

instance ToJSON FolderDeleteMode where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON FolderDeleteMode where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack) pure (parseFolderDeleteMode raw)

-- | 文字列から 'FolderDeleteMode' を解釈する。
parseFolderDeleteMode :: Text -> Either Text FolderDeleteMode
parseFolderDeleteMode "move_to_root"    = Right FolderDeleteMoveToRoot
parseFolderDeleteMode "trash_documents" = Right FolderDeleteTrashDocuments
parseFolderDeleteMode raw               =
    Left ("Invalid folder delete mode: " <> raw <> " (expected \"move_to_root\" or \"trash_documents\")")

-- | フォルダ削除 API (@POST /api/folders/delete@) のリクエスト DTO (M66)。
data DeleteFolderRequest = DeleteFolderRequest
    { folder :: !FolderPath
      -- ^ 削除対象のフォルダパス (配下の子孫フォルダを含む)
    , mode   :: !FolderDeleteMode
      -- ^ 配下文書の処理方式 (@move_to_root@ または @trash_documents@)
    } deriving (Eq, Show)

instance ToJSON DeleteFolderRequest where
    toJSON req = Aeson.object
        [ "folder" Aeson..= req.folder
        , "mode"   Aeson..= req.mode
        ]

    toEncoding req = Aeson.pairs
        (  "folder" Aeson..= req.folder
        <> "mode"   Aeson..= req.mode
        )

instance FromJSON DeleteFolderRequest where
    parseJSON = Aeson.withObject "DeleteFolderRequest" $ \ obj ->
        DeleteFolderRequest
            <$> obj Aeson..: "folder"
            <*> obj Aeson..: "mode"

-- | フォルダ管理更新 API (@POST /api/folders/rename@, @POST /api/folders/delete@) のレスポンス DTO (M66)。
newtype FolderMutationResponse = FolderMutationResponse
    { affectedCount :: NonNegativeInt
      -- ^ 変更された文書件数
    } deriving (Eq, Show)

instance ToJSON FolderMutationResponse where
    toJSON res = Aeson.object
        [ "affected_count" Aeson..= res.affectedCount
        ]

    toEncoding res = Aeson.pairs
        ("affected_count" Aeson..= res.affectedCount)

instance FromJSON FolderMutationResponse where
    parseJSON = Aeson.withObject "FolderMutationResponse" $ \ obj ->
        FolderMutationResponse <$> obj Aeson..: "affected_count"

-- | タグ一括リネーム／統合 API (@POST /api/tags/rename@) のリクエスト DTO (M66)。
data RenameTagRequest = RenameTagRequest
    { fromTag :: !Tag
      -- ^ リネーム元のタグ名
    , toTag   :: !Tag
      -- ^ リネーム先のタグ名 (既に付与済みの文書では重複せず統合される)
    } deriving (Eq, Show)

instance ToJSON RenameTagRequest where
    toJSON req = Aeson.object
        [ "from_tag" Aeson..= req.fromTag
        , "to_tag"   Aeson..= req.toTag
        ]

    toEncoding req = Aeson.pairs
        (  "from_tag" Aeson..= req.fromTag
        <> "to_tag"   Aeson..= req.toTag
        )

instance FromJSON RenameTagRequest where
    parseJSON = Aeson.withObject "RenameTagRequest" $ \ obj ->
        RenameTagRequest
            <$> obj Aeson..: "from_tag"
            <*> obj Aeson..: "to_tag"

-- | 'RenameTagRequest' が同一タグ名でないことを検証する。
validateRenameTagRequest :: RenameTagRequest -> Either ValidationError RenameTagRequest
validateRenameTagRequest req
    | req.fromTag == req.toTag = Left (QueryValError (TagRenameSameName (toText req.fromTag)))
    | otherwise                = Right req

-- | タグ管理更新 API (@POST /api/tags/rename@, @DELETE /api/tags/{tag}@) のレスポンス DTO (M66)。
newtype TagMutationResponse = TagMutationResponse
    { affectedCount :: NonNegativeInt
      -- ^ 変更された文書件数
    } deriving (Eq, Show)

instance ToJSON TagMutationResponse where
    toJSON res = Aeson.object
        [ "affected_count" Aeson..= res.affectedCount
        ]

    toEncoding res = Aeson.pairs
        ("affected_count" Aeson..= res.affectedCount)

instance FromJSON TagMutationResponse where
    parseJSON = Aeson.withObject "TagMutationResponse" $ \ obj ->
        TagMutationResponse <$> obj Aeson..: "affected_count"

-- | REST API 全体で統一使用する機械判読可能なエラーコード。
data ApiErrorCode
    = ErrValidation
      -- ^ リクエスト形式またはドメイン制約の検証エラー (HTTP 400)
    | ErrUnauthorized
      -- ^ 未認証、セッション期限切れ、または認証情報不一致 (HTTP 401)
    | ErrForbidden
      -- ^ 認可拒否、CSRF 検証失敗、または新規登録無効化などの操作禁止 (HTTP 403)
    | ErrNotFound
      -- ^ 対象リソースまたはエンドポイントが存在しない (HTTP 404)
    | ErrConflict
      -- ^ リソース状態との競合 (ゴミ箱内文書の編集、稼働中文書の完全削除、ユーザー名重複など、HTTP 409)
    | ErrPayloadTooLarge
      -- ^ 本文またはリクエストサイズが上限を超過 (HTTP 413)
    | ErrRateLimited
      -- ^ 短時間の認証試行超過によるレート制限・バックオフ (HTTP 429)
    | ErrMethodNotAllowed
      -- ^ 未許可の HTTP メソッド (HTTP 405)
    | ErrInternalServer
      -- ^ 予期しないサーバ内部エラー (HTTP 500)
    | ErrServiceUnavailable
      -- ^ 接続プール枯渇や一時的過負荷によるサービス利用不可 (HTTP 503)
    deriving (Eq, Ord, Enum, Bounded)

instance ToText ApiErrorCode where
    toText ErrValidation         = "validation_error"
    toText ErrUnauthorized       = "unauthorized"
    toText ErrForbidden          = "forbidden"
    toText ErrNotFound           = "not_found"
    toText ErrConflict           = "conflict"
    toText ErrPayloadTooLarge    = "payload_too_large"
    toText ErrRateLimited        = "rate_limited"
    toText ErrMethodNotAllowed   = "method_not_allowed"
    toText ErrInternalServer     = "internal_error"
    toText ErrServiceUnavailable = "service_unavailable"

instance Show ApiErrorCode where
    show = Txt.unpack . toText

instance ToJSON ApiErrorCode where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON ApiErrorCode where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack) pure (parseApiErrorCode raw)

-- | 文字列表現から 'ApiErrorCode' を復元する。
parseApiErrorCode :: Text -> Either Text ApiErrorCode
parseApiErrorCode "validation_error"    = Right ErrValidation
parseApiErrorCode "unauthorized"        = Right ErrUnauthorized
parseApiErrorCode "forbidden"           = Right ErrForbidden
parseApiErrorCode "not_found"           = Right ErrNotFound
parseApiErrorCode "conflict"            = Right ErrConflict
parseApiErrorCode "payload_too_large"   = Right ErrPayloadTooLarge
parseApiErrorCode "rate_limited"        = Right ErrRateLimited
parseApiErrorCode "method_not_allowed"  = Right ErrMethodNotAllowed
parseApiErrorCode "internal_error"      = Right ErrInternalServer
parseApiErrorCode "service_unavailable" = Right ErrServiceUnavailable
parseApiErrorCode raw                   = Left ("Unknown API error code: " <> raw)

-- | 全エラーレスポンスで共通利用する構造化エラー DTO。
-- JSON 表現のキー名は OpenAPI 仕様に従い @"error"@ としつつ、
-- Haskell 側では 'Prelude.error' との衝突を避けるためフィールド名を @code@ とする。
data ApiError = ApiError
    { code    :: !ApiErrorCode
      -- ^ 機械判読可能なエラー種別コード (JSON キー: @"error"@)
    , message :: !Text
      -- ^ 人間・開発者向けの診断メッセージ
    , field   :: !(Maybe Text)
      -- ^ 検証エラー時に対象となったフィールド名・クエリパラメータ名
    } deriving (Eq)

instance ToText ApiError where
    toText err = case err.field of
        Nothing -> toText err.code <> ": " <> err.message
        Just f  -> toText err.code <> " (" <> f <> "): " <> err.message

instance Show ApiError where
    show = Txt.unpack . toText

instance ToJSON ApiError where
    toJSON err = Aeson.object $
        [ "error"   Aeson..= err.code
        , "message" Aeson..= err.message
        ] <> fieldPair
      where
        fieldPair :: [Pair]
        fieldPair = case err.field of
            Nothing -> []
            Just f  -> ["field" Aeson..= f]

    toEncoding err = Aeson.pairs
        (  "error"   Aeson..= err.code
        <> "message" Aeson..= err.message
        <> maybe mempty ("field" Aeson..=) err.field
        )

instance FromJSON ApiError where
    parseJSON = Aeson.withObject "ApiError" $ \ obj ->
        ApiError
            <$> obj Aeson..:  "error"
            <*> obj Aeson..:  "message"
            <*> obj Aeson..:? "field"

-- | ドメインの 'ValidationError' をクライアント向け 'ApiError' へ変換する。
-- 本文サイズ超過のみ HTTP 413 相当の 'ErrPayloadTooLarge' へ振り分ける。
-- @field@ には 'validationErrorField' の結果を既定設定するため、単数形クエリパラメータ
-- (@tag@ 等) のエラーでは必要に応じて呼び出し側で @field@ を上書きする。
validationErrorToApiError :: ValidationError -> ApiError
validationErrorToApiError err@(DocumentValError BodyTooLarge{}) = ApiError
    { code    = ErrPayloadTooLarge
    , message = toText err
    , field   = Just (validationErrorField err)
    }
validationErrorToApiError err@(TemplateValError TemplateBodyTooLarge{}) = ApiError
    { code    = ErrPayloadTooLarge
    , message = toText err
    , field   = Just (validationErrorField err)
    }
validationErrorToApiError err@(PreferencesValError PreferencesPayloadTooLarge{}) = ApiError
    { code    = ErrPayloadTooLarge
    , message = toText err
    , field   = Just (validationErrorField err)
    }
validationErrorToApiError err = ApiError
    { code    = ErrValidation
    , message = toText err
    , field   = Just (validationErrorField err)
    }
