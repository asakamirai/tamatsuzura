{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Common.Template
    ( -- * テンプレート識別子・値型
      TemplateId
    , mkTemplateId
    , TemplateName
    , mkTemplateName
    , TemplateTitlePattern
    , emptyTemplateTitlePattern
    , mkTemplateTitlePattern
    , TemplateBody
    , emptyTemplateBody
    , mkTemplateBody
    , validateTemplateBody
      -- * テンプレートモデル・REST DTO
    , DocumentTemplate(..)
    , UpsertTemplateRequest(..)
    , validateUpsertTemplateRequest
    , TemplateListResponse(..)
      -- * 変数展開・新規作成リクエスト構築
    , hasTitlePlaceholder
    , expandTemplateVariables
    , applyTemplateToCreateRequest
    ) where

import           Control.Applicative           ((<|>))
import           Data.Aeson                    (FromJSON(..), ToJSON(..), (.=))
import qualified Data.Aeson                    as Aeson
import qualified Data.Char                     as Char
import           Data.Either                   (fromRight)
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import qualified Data.Text.Foreign             as TxtForeign
import           Data.Time.Clock               (UTCTime)
import           Data.Time.Format              (defaultTimeLocale, formatTime)
import           Data.Time.LocalTime           (minutesToTimeZone, utcToZonedTime)
import           TamaTsuzura.Common.Api        (CreateDocumentRequest(..))
import           TamaTsuzura.Common.Document
    ( DocumentBody(..)
    , DocumentFormat(..)
    , DocumentTitle
    , FolderPath
    , TagSet
    , emptyDocumentTitle
    , emptyTagSet
    , mkDocumentTitle
    , tagSetToList
    , validateDocumentBody
    )
import           TamaTsuzura.Common.ToText     (ToText(..))
import           TamaTsuzura.Common.Validation
    ( TemplateValidationError(..)
    , ValidationError(..)
    , maxDocumentTitleLength
    , maxTemplateBodyBytes
    , maxTemplateIdLength
    , maxTemplateNameLength
    , maxTemplateTitleLength
    )

-- | 文書テンプレートを一意に識別する URL セーフな ID。
newtype TemplateId = TemplateId
    { unWrap :: Text
    } deriving (Eq, Ord)

instance ToText TemplateId where
    toText tid = tid.unWrap

instance Show TemplateId where
    show = Txt.unpack . toText

instance ToJSON TemplateId where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON TemplateId where
    parseJSON = Aeson.withText "TemplateId" $ \ raw ->
        either (fail . Txt.unpack . toText) pure (mkTemplateId raw)

-- | テンプレート ID を厳格検証して構築する (URL セーフ ASCII 英数字・ハイフン・アンダースコア、1..64 文字)。
mkTemplateId :: Text -> Either ValidationError TemplateId
mkTemplateId raw
    | Txt.null raw                        = Left (TemplateValError EmptyTemplateId)
    | Txt.length raw > maxTemplateIdLength = Left (TemplateValError (TemplateIdTooLong (Txt.length raw) maxTemplateIdLength))
    | not (Txt.all isSafeIdChar raw)      = Left (TemplateValError (InvalidTemplateIdChar raw))
    | otherwise                           = Right (TemplateId raw)
  where
    isSafeIdChar :: Char -> Bool
    isSafeIdChar ch =
        (Char.isAscii ch && Char.isAlphaNum ch) || ch == '-' || ch == '_'

-- | テンプレート管理一覧・メニューに表示するテンプレート名 (非空・前後空白除去・1..100 文字・制御文字禁止)。
newtype TemplateName = TemplateName
    { unWrap :: Text
    } deriving (Eq, Ord)

instance ToText TemplateName where
    toText tn = tn.unWrap

instance Show TemplateName where
    show = Txt.unpack . toText

instance ToJSON TemplateName where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON TemplateName where
    parseJSON = Aeson.withText "TemplateName" $ \ raw ->
        either (fail . Txt.unpack . toText) pure (mkTemplateName raw)

-- | テンプレート名を検証して構築する。
mkTemplateName :: Text -> Either ValidationError TemplateName
mkTemplateName raw
    | Txt.any Char.isControl raw = Left (TemplateValError TemplateNameContainsControlChar)
    | otherwise =
        let trimmed :: Text
            trimmed = Txt.strip raw
            len :: Int
            len = Txt.length trimmed
        in  if Txt.null trimmed
                then Left (TemplateValError EmptyTemplateName)
                else if len > maxTemplateNameLength
                    then Left (TemplateValError (TemplateNameTooLong len maxTemplateNameLength))
                    else Right (TemplateName trimmed)

-- | 新規作成時のタイトル雛形 (任意・0..255 文字・制御文字禁止・@{{date}}@ 等の変数を含み得る)。
newtype TemplateTitlePattern = TemplateTitlePattern
    { unWrap :: Text
    } deriving (Eq, Ord)

instance ToText TemplateTitlePattern where
    toText tp = tp.unWrap

instance Show TemplateTitlePattern where
    show = Txt.unpack . toText

instance ToJSON TemplateTitlePattern where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON TemplateTitlePattern where
    parseJSON = Aeson.withText "TemplateTitlePattern" $ \ raw ->
        either (fail . Txt.unpack . toText) pure (mkTemplateTitlePattern raw)

-- | 空のタイトル雛形。
emptyTemplateTitlePattern :: TemplateTitlePattern
emptyTemplateTitlePattern = TemplateTitlePattern ""

-- | タイトル雛形を検証して構築する。
mkTemplateTitlePattern :: Text -> Either ValidationError TemplateTitlePattern
mkTemplateTitlePattern raw
    | Txt.any Char.isControl raw = Left (TemplateValError TemplateTitleContainsControlChar)
    | otherwise =
        let trimmed :: Text
            trimmed = Txt.strip raw
            len :: Int
            len = Txt.length trimmed
        in  if len > maxTemplateTitleLength
                then Left (TemplateValError (TemplateTitleTooLong len maxTemplateTitleLength))
                else Right (TemplateTitlePattern trimmed)

-- | テンプレートの本文雛形 (UTF-8 最大 64 KiB)。
newtype TemplateBody = TemplateBody
    { unWrap :: Text
    } deriving (Eq)

instance ToText TemplateBody where
    toText tb = tb.unWrap

instance Show TemplateBody where
    show = Txt.unpack . toText

instance ToJSON TemplateBody where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

-- | JSON デコード段階ではサイズ上限を強制せず、API リクエスト検証層で 'validateTemplateBody' を適用する。
-- これによりサーバ側で 400 Bad Request ではなく 413 Payload Too Large を明確に返却できる。
instance FromJSON TemplateBody where
    parseJSON v = TemplateBody <$> parseJSON v

-- | 空のテンプレート本文。
emptyTemplateBody :: TemplateBody
emptyTemplateBody = TemplateBody ""

-- | テンプレート本文の UTF-8 バイト長が 'maxTemplateBodyBytes' 以内であることを検証する。
validateTemplateBody :: TemplateBody -> Either ValidationError TemplateBody
validateTemplateBody body =
    let byteLen :: Int
        byteLen = TxtForeign.lengthWord8 (toText body)
    in  if byteLen > maxTemplateBodyBytes
            then Left (TemplateValError (TemplateBodyTooLarge byteLen maxTemplateBodyBytes))
            else Right body

-- | テンプレート本文の UTF-8 バイト長を検証して構築する。
mkTemplateBody :: Text -> Either ValidationError TemplateBody
mkTemplateBody = validateTemplateBody . TemplateBody

-- | ユーザーが登録・再利用する文書テンプレート (M66 Phase 3)。
data DocumentTemplate = DocumentTemplate
    { tplId            :: !TemplateId
      -- ^ テンプレートの一意識別子 (UUIDv4)
    , tplName          :: !TemplateName
      -- ^ 一覧・パレット表示名
    , tplTitleTemplate :: !TemplateTitlePattern
      -- ^ 新規作成時のタイトル雛形 (@{{date}}@ 等対応)
    , tplBodyTemplate  :: !TemplateBody
      -- ^ 新規作成時の本文雛形 (@{{date}}@ / @{{datetime}}@ / @{{title}}@ 等対応)
    , tplFormat        :: !DocumentFormat
      -- ^ 記法フォーマット (Markdown / プレーンテキスト)
    , tplFolder        :: !(Maybe FolderPath)
      -- ^ 既定フォルダ ('Nothing' で現在の絞り込みフォルダまたはルート)
    , tplTags          :: !TagSet
      -- ^ 既定タグ集合
    , tplCreatedAt     :: !UTCTime
      -- ^ 作成日時 (UTC)
    , tplUpdatedAt     :: !UTCTime
      -- ^ 更新日時 (UTC)
    } deriving (Eq, Show)

instance ToJSON DocumentTemplate where
    toJSON tpl = Aeson.object
        [ "id"             .= tpl.tplId
        , "name"           .= tpl.tplName
        , "title_template" .= tpl.tplTitleTemplate
        , "body_template"  .= tpl.tplBodyTemplate
        , "format"         .= tpl.tplFormat
        , "folder"         .= tpl.tplFolder
        , "tags"           .= tpl.tplTags
        , "created_at"     .= tpl.tplCreatedAt
        , "updated_at"     .= tpl.tplUpdatedAt
        ]

    toEncoding tpl = Aeson.pairs
        (  "id"             .= tpl.tplId
        <> "name"           .= tpl.tplName
        <> "title_template" .= tpl.tplTitleTemplate
        <> "body_template"  .= tpl.tplBodyTemplate
        <> "format"         .= tpl.tplFormat
        <> "folder"         .= tpl.tplFolder
        <> "tags"           .= tpl.tplTags
        <> "created_at"     .= tpl.tplCreatedAt
        <> "updated_at"     .= tpl.tplUpdatedAt
        )

instance FromJSON DocumentTemplate where
    parseJSON = Aeson.withObject "DocumentTemplate" $ \ obj ->
        DocumentTemplate
            <$> obj Aeson..:  "id"
            <*> obj Aeson..:  "name"
            <*> obj Aeson..:! "title_template" Aeson..!= emptyTemplateTitlePattern
            <*> obj Aeson..:! "body_template"  Aeson..!= emptyTemplateBody
            <*> obj Aeson..:! "format"         Aeson..!= FormatMarkdown
            <*> obj Aeson..:? "folder"
            <*> obj Aeson..:! "tags"           Aeson..!= emptyTagSet
            <*> obj Aeson..:  "created_at"
            <*> obj Aeson..:  "updated_at"

-- | @POST /api/templates@ および @PUT /api/templates/{id}@ 用の登録・更新リクエスト DTO。
data UpsertTemplateRequest = UpsertTemplateRequest
    { reqTplName          :: !TemplateName
      -- ^ テンプレート名
    , reqTplTitleTemplate :: !TemplateTitlePattern
      -- ^ タイトル雛形 (省略時は空)
    , reqTplBodyTemplate  :: !TemplateBody
      -- ^ 本文雛形 (省略時は空)
    , reqTplFormat        :: !DocumentFormat
      -- ^ 記法フォーマット (省略時は Markdown)
    , reqTplFolder        :: !(Maybe FolderPath)
      -- ^ 既定フォルダ (省略時は未指定)
    , reqTplTags          :: !TagSet
      -- ^ 既定タグ集合 (省略時は空集合)
    } deriving (Eq, Show)

instance ToJSON UpsertTemplateRequest where
    toJSON req = Aeson.object
        [ "name"           .= req.reqTplName
        , "title_template" .= req.reqTplTitleTemplate
        , "body_template"  .= req.reqTplBodyTemplate
        , "format"         .= req.reqTplFormat
        , "folder"         .= req.reqTplFolder
        , "tags"           .= req.reqTplTags
        ]

    toEncoding req = Aeson.pairs
        (  "name"           .= req.reqTplName
        <> "title_template" .= req.reqTplTitleTemplate
        <> "body_template"  .= req.reqTplBodyTemplate
        <> "format"         .= req.reqTplFormat
        <> "folder"         .= req.reqTplFolder
        <> "tags"           .= req.reqTplTags
        )

instance FromJSON UpsertTemplateRequest where
    parseJSON = Aeson.withObject "UpsertTemplateRequest" $ \ obj ->
        UpsertTemplateRequest
            <$> obj Aeson..:  "name"
            <*> obj Aeson..:! "title_template" Aeson..!= emptyTemplateTitlePattern
            <*> obj Aeson..:! "body_template"  Aeson..!= emptyTemplateBody
            <*> obj Aeson..:! "format"         Aeson..!= FormatMarkdown
            <*> obj Aeson..:? "folder"
            <*> obj Aeson..:! "tags"           Aeson..!= emptyTagSet

-- | 'UpsertTemplateRequest' のドメイン制約 (本文バイト上限等) を検証する。
validateUpsertTemplateRequest :: UpsertTemplateRequest -> Either ValidationError UpsertTemplateRequest
validateUpsertTemplateRequest req = do
    validBody <- validateTemplateBody req.reqTplBodyTemplate
    Right req
        { reqTplBodyTemplate = validBody
        }

-- | @GET /api/templates@ のレスポンス DTO。
newtype TemplateListResponse = TemplateListResponse
    { tplItems :: [DocumentTemplate]
      -- ^ 所有ユーザーが登録しているテンプレート一覧 (更新日時降順)
    } deriving (Eq, Show)

instance ToJSON TemplateListResponse where
    toJSON res = Aeson.object
        [ "templates" .= res.tplItems
        ]

    toEncoding res = Aeson.pairs
        ("templates" .= res.tplItems)

instance FromJSON TemplateListResponse where
    parseJSON = Aeson.withObject "TemplateListResponse" $ \ obj ->
        TemplateListResponse
            <$> obj Aeson..:! "templates" Aeson..!= []

-- | テンプレート文字列に @{{title}}@ プレースホルダ (大文字小文字・内側空白不問) が含まれているか判定する。
hasTitlePlaceholder :: Text -> Bool
hasTitlePlaceholder = go
  where
    go :: Text -> Bool
    go remaining = case Txt.breakOn "{{" remaining of
        (_, rest)
            | Txt.null rest -> False
            | otherwise ->
                let afterOpen :: Text
                    afterOpen = Txt.drop 2 rest
                in  case Txt.breakOn "}}" afterOpen of
                        (token, afterClose)
                            | Txt.null afterClose -> False
                            | Txt.isInfixOf "{{" token -> go afterOpen
                            | Txt.toLower (Txt.strip token) == "title" -> True
                            | otherwise -> go (Txt.drop 2 afterClose)

-- | 単一パス走査でテンプレート内の既知プレースホルダを展開する。
-- 対応変数: @{{date}}@ (@YYYY-MM-DD@), @{{datetime}}@ (@YYYY-MM-DD HH:MM@), @{{time}}@ (@HH:MM@),
-- @{{year}}@ (@YYYY@), @{{month}}@ (@MM@), @{{day}}@ (@DD@), @{{title}}@ (ユーザー指定タイトル)。
-- 単一パスで置換するため、展開値に @{{date}}@ や @{{title}}@ が含まれていても再帰展開や無限ループを起こさない。
-- 未知の @{{...}}@ 記法は破壊せずそのまま残す。
expandTemplateVariables ::
       Int
       -- ^ ローカルタイムゾーンオフセット (分、JST = +540、有効範囲 -840〜+840)
    -> UTCTime
       -- ^ 基準時刻 (UTC)
    -> Text
       -- ^ @{{title}}@ へ展開するタイトル文字列
    -> Text
       -- ^ 展開対象のテンプレート文字列
    -> Text
expandTemplateVariables tzOffsetMins now rawTitleVar =
    Txt.concat . reverse . go []
  where
    clampedOffset :: Int
    clampedOffset = max (-840) (min 840 tzOffsetMins)

    zonedNow :: Text -> Text
    zonedNow fmtStr =
        Txt.pack (formatTime defaultTimeLocale (Txt.unpack fmtStr) (utcToZonedTime (minutesToTimeZone clampedOffset) now))

    dateVal :: Text
    dateVal = zonedNow "%Y-%m-%d"

    datetimeVal :: Text
    datetimeVal = zonedNow "%Y-%m-%d %H:%M"

    timeVal :: Text
    timeVal = zonedNow "%H:%M"

    yearVal :: Text
    yearVal = zonedNow "%Y"

    monthVal :: Text
    monthVal = zonedNow "%m"

    dayVal :: Text
    dayVal = zonedNow "%d"

    lookupVar :: Text -> Maybe Text
    lookupVar rawKey = case Txt.toLower (Txt.strip rawKey) of
        "date"     -> Just dateVal
        "datetime" -> Just datetimeVal
        "time"     -> Just timeVal
        "year"     -> Just yearVal
        "month"    -> Just monthVal
        "day"      -> Just dayVal
        "title"    -> Just rawTitleVar
        _          -> Nothing

    go :: [Text] -> Text -> [Text]
    go acc remaining
        | Txt.null remaining = acc
        | otherwise =
            let (before, rest) = Txt.breakOn "{{" remaining
                acc1 :: [Text]
                acc1 = if Txt.null before then acc else before : acc
            in  if Txt.null rest
                    then acc1
                    else
                        let afterOpen :: Text
                            afterOpen = Txt.drop 2 rest
                        in  case Txt.breakOn "}}" afterOpen of
                                (token, afterClose)
                                    | Txt.null afterClose ->
                                        rest : acc1
                                    | Txt.isInfixOf "{{" token ->
                                        go ("{{" : acc1) afterOpen
                                    | Just replacement <- lookupVar token ->
                                        go (replacement : acc1) (Txt.drop 2 afterClose)
                                    | otherwise ->
                                        let literal :: Text
                                            literal = "{{" <> token <> "}}"
                                        in  go (literal : acc1) (Txt.drop 2 afterClose)

-- | 'DocumentTemplate' へ変数展開と現在のフォルダ／タグフォールバックを適用し、
-- ドメイン検証済みの 'CreateDocumentRequest' を純粋に構築する。
applyTemplateToCreateRequest ::
       Int
       -- ^ タイムゾーンオフセット (分)
    -> UTCTime
       -- ^ 作成基準時刻 (UTC)
    -> Text
       -- ^ ユーザーが入力した任意タイトル (空文字列で雛形既定を使用)
    -> Maybe FolderPath
       -- ^ テンプレート側でフォルダ未指定時に引き継ぐ現在絞り込みフォルダ
    -> TagSet
       -- ^ テンプレート側でタグ未指定時に引き継ぐ現在絞り込みタグ集合
    -> DocumentTemplate
       -- ^ 適用するテンプレート
    -> Either ValidationError CreateDocumentRequest
applyTemplateToCreateRequest tzOffsetMins now userTitleInput fallbackFolder fallbackTags tpl = do
    let trimmedUserTitle :: Text
        trimmedUserTitle = Txt.strip userTitleInput

        rawTitlePattern :: Text
        rawTitlePattern = toText tpl.tplTitleTemplate

        expandedTitleText :: Text
        expandedTitleText
            | Txt.null rawTitlePattern = trimmedUserTitle
            | not (Txt.null trimmedUserTitle) && not (hasTitlePlaceholder rawTitlePattern) = trimmedUserTitle
            | otherwise = expandTemplateVariables tzOffsetMins now trimmedUserTitle rawTitlePattern

        clampedTitle :: DocumentTitle
        clampedTitle = clampDocTitle expandedTitleText

        bodyTitleVar :: Text
        bodyTitleVar =
            if Txt.null trimmedUserTitle
                then toText clampedTitle
                else trimmedUserTitle

        expandedBodyText :: Text
        expandedBodyText = expandTemplateVariables tzOffsetMins now bodyTitleVar (toText tpl.tplBodyTemplate)

        resolvedFolder :: Maybe FolderPath
        resolvedFolder = tpl.tplFolder <|> fallbackFolder

        resolvedTags :: TagSet
        resolvedTags =
            if null (tagSetToList tpl.tplTags)
                then fallbackTags
                else tpl.tplTags
    validBody <- validateDocumentBody (DocumentBody expandedBodyText)
    Right CreateDocumentRequest
        { title         = clampedTitle
        , body          = validBody
        , format        = tpl.tplFormat
        , folder        = resolvedFolder
        , tags          = resolvedTags
        , isPinned      = False
        , revisionNote  = Nothing
        , snapshotLabel = Nothing
        }
  where
    clampDocTitle :: Text -> DocumentTitle
    clampDocTitle raw =
        let cleaned :: Text
            cleaned = Txt.strip (Txt.take maxDocumentTitleLength (Txt.strip (Txt.map replaceCtrl raw)))
        in  fromRight emptyDocumentTitle (mkDocumentTitle cleaned)

    replaceCtrl :: Char -> Char
    replaceCtrl ch
        | Char.isControl ch = ' '
        | otherwise         = ch
