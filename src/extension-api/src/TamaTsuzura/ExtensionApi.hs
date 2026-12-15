{-# LANGUAGE DeriveFunctor              #-}
{-# LANGUAGE DuplicateRecordFields      #-}
{-# LANGUAGE GeneralizedNewtypeDeriving #-}
{-# LANGUAGE LambdaCase                 #-}
{-# LANGUAGE NoFieldSelectors           #-}
{-# LANGUAGE OverloadedRecordDot        #-}
{-# LANGUAGE OverloadedStrings          #-}

-- | TamaTsuzura の拡張機能向け公開インターフェース (v3)。
-- 外部 @.wasm@ 拡張公開前の最終仕様刷新として以下を型レベルで確立する:
--
-- * 'LocalizedText' による拡張自己完結の多言語メタデータ・サマリ・診断・エラー
-- * 'ExtensionParamType' / 'PatchField' / 'CommandFormatScope' / 'CommandExecutionProfile' /
--   'NonEmpty' による矛盾状態のコンパイル時排除
-- * 'ResolvedLocale' による型安全なロケール伝播
-- * 全公開境界型の明示 'ToJSON' ('Aeson.pairs' による 'toEncoding') / 'FromJSON' 契約
module TamaTsuzura.ExtensionApi
    ( -- * 識別子・ロケール・バージョン・カテゴリ型
      ExtensionId(..)
    , CommandId(..)
    , ExtensionCommandKey(..)
    , maxExtensionIdLength
    , maxExtensionParamsPerCommand
    , maxExtensionParamKeyLength
    , maxExtensionParamValueLength
    , mkExtensionId
    , mkCommandId
    , mkExtensionCommandKey
    , parseExtensionCommandKey
    , ResolvedLocale(..)
    , parseResolvedLocale
    , localeCode
    , ExtensionVersion(..)
    , defaultExtensionVersion
    , ExtensionCategory(..)
    , parseExtensionCategory
      -- * 多言語テキスト ('LocalizedText')
    , LocalizedText(..)
    , plainLocalizedText
    , jaEnText
    , resolveLocalizedText
      -- * パラメータ定義と選択範囲
    , TextSelection(..)
    , selectionRange
    , ExtensionParamOption(..)
    , ExtensionParamType(..)
    , ExtensionParamSpec(..)
    , defaultParamTextMaxLength
    , paramDefaultValueText
    , mkSelectParam
    , mkIntParam
    , mkBoolParam
    , mkTextParam
    , parseBoolParam
    , parseIntParam
      -- * メタデータ参照・部分更新パッチ ('PatchField')
    , PatchField(..)
    , isSetField
    , ExtensionDocumentMeta(..)
    , ExtensionMetadataPatch(..)
    , emptyExtensionMetadataPatch
    , hasMetadataPatchChanges
      -- * 診断・Quick Fix
    , DiagnosticSeverity(..)
    , parseDiagnosticSeverity
    , DiagnosticRange(..)
    , DiagnosticQuickFix(..)
    , ExtensionDiagnostic(..)
      -- * 実行コンテキスト・結果・構造化エラー
    , ExtensionContext(..)
    , defaultExtensionContext
    , ExtensionResult(..)
    , defaultExtensionResult
    , ExtensionErrorCode(..)
    , parseExtensionErrorCode
    , ExtensionError(..)
    , extensionErrorCode
    , resolveExtensionError
      -- * 拡張メタデータ・コマンドプロファイル・本体定義
    , CommandFormatScope(..)
    , parseCommandFormatScope
    , isMarkdownOnlyScope
    , CommandExecutionProfile(..)
    , profileSupportsSaveHook
    , profilePromptsOnRun
    , profileProducesDiagnostics
    , ExtensionMetadata(..)
    , ExtensionCommandInfo(..)
    , toExtensionCommandInfo
    , ExtensionCommand(..)
    , defaultExtensionCommand
    , withExecutionProfile
    , Extension(..)
      -- * ヘルパ・レジストリ検証
    , mkSimpleExtension
    , findExtensionCommand
    , runExtensionCommand
    , ExtensionRegistryError(..)
    , validateExtensionRegistry
    ) where

import           Data.Aeson                      (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                      as Aeson
import qualified Data.Aeson.Encoding             as AesonEnc
import qualified Data.Char                       as Char
import           Data.Foldable                   (find)
import           Data.List.NonEmpty              (NonEmpty(..))
import qualified Data.List.NonEmpty              as NE
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe)
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.String                     (IsString(..))
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Text.Read                       (readMaybe)
import           TamaTsuzura.Common.Display
    ( ResolvedLocale(..)
    , localeCode
    , parseResolvedLocale
    )
import           TamaTsuzura.Common.Document     (DocumentBody, DocumentFormat(..))
import           TamaTsuzura.Common.ExtensionKey
    ( CommandId(..)
    , ExtensionCommandKey(..)
    , ExtensionId(..)
    , maxExtensionIdLength
    , maxExtensionParamKeyLength
    , maxExtensionParamValueLength
    , maxExtensionParamsPerCommand
    , mkCommandId
    , mkExtensionCommandKey
    , mkExtensionId
    , parseExtensionCommandKey
    )
import           TamaTsuzura.Common.ToText       (ToText(..))

-- ---------------------------------------------------------------------------
-- 1. バージョン・カテゴリ・多言語テキスト
-- ---------------------------------------------------------------------------

-- | 拡張機能のセマンティックバージョン表現 (例: @"0.1.0"@)。
newtype ExtensionVersion = ExtensionVersion
    { unWrap :: Text
      -- ^ バージョン文字列
    } deriving (Eq, Ord, IsString, ToText)

instance Show ExtensionVersion where
    show = Txt.unpack . toText

instance ToJSON ExtensionVersion where
    toJSON = Aeson.String . toText
    toEncoding = toEncoding . toText

instance FromJSON ExtensionVersion where
    parseJSON = Aeson.withText "ExtensionVersion" $ \ raw ->
        if Txt.null (Txt.strip raw) || Txt.any Char.isControl raw
            then fail "Invalid ExtensionVersion: must be non-empty without control characters"
            else pure (ExtensionVersion (Txt.strip raw))

-- | 同梱拡張の既定バージョン (@"0.1.0"@)。
defaultExtensionVersion :: ExtensionVersion
defaultExtensionVersion = ExtensionVersion "0.1.0"

-- | 拡張機能の分類カテゴリ。UI でのグルーピングやフィルタ表示に用いる。
data ExtensionCategory
    = CategoryFormatting
      -- ^ 空白・改行・インデント等の書式整形
    | CategoryMarkdown
      -- ^ Markdown 構造 (見出し・箇条書き・目次等) の整形・補助
    | CategoryTextTransform
      -- ^ 行ソート・重複除去・文字種変換等の汎用テキスト変換
    | CategoryLint
      -- ^ 文章校正・診断・Quick Fix 支援
    deriving (Eq, Ord, Enum, Bounded)

instance ToText ExtensionCategory where
    toText CategoryFormatting    = "formatting"
    toText CategoryMarkdown      = "markdown"
    toText CategoryTextTransform = "text_transform"
    toText CategoryLint          = "lint"

instance Show ExtensionCategory where
    show = Txt.unpack . toText

-- | 文字列表現から 'ExtensionCategory' を厳格に解釈する。
parseExtensionCategory :: Text -> Maybe ExtensionCategory
parseExtensionCategory = \case
    "formatting"     -> Just CategoryFormatting
    "markdown"       -> Just CategoryMarkdown
    "text_transform" -> Just CategoryTextTransform
    "lint"           -> Just CategoryLint
    _                -> Nothing

instance ToJSON ExtensionCategory where
    toJSON = Aeson.String . toText
    toEncoding = toEncoding . toText

instance FromJSON ExtensionCategory where
    parseJSON = Aeson.withText "ExtensionCategory" $ \ raw ->
        maybe (fail ("Invalid ExtensionCategory: " <> Txt.unpack raw)) pure (parseExtensionCategory raw)

-- | 拡張機能自身が提供する多言語テキスト。
-- 要求ロケールの訳語があればそれを返し、未定義の場合は 'defaultText' へフォールバックする。
data LocalizedText = LocalizedText
    { defaultText  :: !Text
      -- ^ 既定（フォールバック）文言
    , translations :: !(Map ResolvedLocale Text)
      -- ^ 解決済みロケール別の翻訳マップ
    } deriving (Eq, Ord, Show)

instance IsString LocalizedText where
    fromString = plainLocalizedText . Txt.pack

instance ToText LocalizedText where
    toText lt = lt.defaultText

instance ToJSON LocalizedText where
    toJSON lt = Aeson.object
        [ "default"      Aeson..= lt.defaultText
        , "translations" Aeson..= lt.translations
        ]

    toEncoding lt = Aeson.pairs
        (  "default"      Aeson..= lt.defaultText
        <> "translations" Aeson..= lt.translations
        )

instance FromJSON LocalizedText where
    parseJSON (Aeson.String txt) = pure (plainLocalizedText txt)
    parseJSON v = Aeson.withObject "LocalizedText" (\ obj -> do
        defTxt <- obj Aeson..: "default"
        trans  <- obj Aeson..:! "translations" Aeson..!= Map.empty
        pure LocalizedText
            { defaultText  = defTxt
            , translations = trans
            }
        ) v

-- | 単一言語の既定文言のみを持つ 'LocalizedText' を構築する。
plainLocalizedText :: Text -> LocalizedText
plainLocalizedText txt = LocalizedText
    { defaultText  = txt
    , translations = Map.empty
    }

-- | 日本語を既定文言とし、日本語・英語双方の翻訳を格納した 'LocalizedText' を構築する。
jaEnText :: Text -> Text -> LocalizedText
jaEnText jaTxt enTxt = LocalizedText
    { defaultText  = jaTxt
    , translations = Map.fromList
        [ (ResolvedLocaleJa, jaTxt)
        , (ResolvedLocaleEn, enTxt)
        ]
    }

-- | 解決済みロケールに応じた表示文言を取得する（該当ロケール未登録時は 'defaultText' を返す）。
resolveLocalizedText :: ResolvedLocale -> LocalizedText -> Text
resolveLocalizedText loc lt = Map.findWithDefault lt.defaultText loc lt.translations

-- ---------------------------------------------------------------------------
-- 2. 選択範囲・型付きパラメータ仕様
-- ---------------------------------------------------------------------------

-- | エディタ上のカーソル位置および選択範囲 (0 始まりの UTF-16 オフセット)。
data TextSelection = TextSelection
    { anchor  :: !Int
      -- ^ 選択開始オフセット (非選択時はカーソル位置と同一)
    , headPos :: !Int
      -- ^ 選択終了 / キャレットオフセット
    } deriving (Eq, Show)

instance ToJSON TextSelection where
    toJSON sel = Aeson.object
        [ "anchor"   Aeson..= sel.anchor
        , "head_pos" Aeson..= sel.headPos
        ]

    toEncoding sel = Aeson.pairs
        (  "anchor"   Aeson..= sel.anchor
        <> "head_pos" Aeson..= sel.headPos
        )

instance FromJSON TextSelection where
    parseJSON = Aeson.withObject "TextSelection" $ \ obj ->
        TextSelection
            <$> obj Aeson..: "anchor"
            <*> obj Aeson..: "head_pos"

-- | 'TextSelection' を昇順の @(start, end)@ 範囲へ正規化する。
selectionRange :: TextSelection -> (Int, Int)
selectionRange sel =
    let a :: Int
        a = max 0 sel.anchor
        h :: Int
        h = max 0 sel.headPos
    in  (min a h, max a h)

-- | 拡張コマンドパラメータの選択肢定義。
data ExtensionParamOption = ExtensionParamOption
    { value :: !Text
      -- ^ パラメータ値 (プログラム向けキー)
    , label :: !LocalizedText
      -- ^ UI 表示用多言語ラベル
    } deriving (Eq, Show)

instance ToJSON ExtensionParamOption where
    toJSON opt = Aeson.object
        [ "value" Aeson..= opt.value
        , "label" Aeson..= opt.label
        ]

    toEncoding opt = Aeson.pairs
        (  "value" Aeson..= opt.value
        <> "label" Aeson..= opt.label
        )

instance FromJSON ExtensionParamOption where
    parseJSON = Aeson.withObject "ExtensionParamOption" $ \ obj ->
        ExtensionParamOption
            <$> obj Aeson..: "value"
            <*> obj Aeson..: "label"

-- | テキスト型パラメータの既定最大文字数 ('maxExtensionParamValueLength' と一致)。
defaultParamTextMaxLength :: Int
defaultParamTextMaxLength = maxExtensionParamValueLength

-- | 拡張コマンドパラメータの型・制約・既定値を統合表現する直和型。
-- 選択肢リストの空や型と既定値の不一致など、矛盾した定義を型レベルで排除する。
data ExtensionParamType
    = ParamSelect !(NonEmpty ExtensionParamOption) !Text
      -- ^ 選択肢ドロップダウン (非空選択肢一覧, 既定値キー)
    | ParamInt !(Maybe Int) !(Maybe Int) !Int
      -- ^ 整数値入力 (任意の最小値, 任意の最大値, 既定整数値)
    | ParamBool !Bool
      -- ^ 真偽値トグル (既定真偽値)
    | ParamText !Text !Int !(Maybe LocalizedText)
      -- ^ 自由文字列入力 (既定文字列, 最大文字数, 任意の多言語プレースホルダ)
    deriving (Eq, Show)

instance ToJSON ExtensionParamType where
    toJSON (ParamSelect opts defVal) = Aeson.object
        [ "kind"          Aeson..= ("select" :: Text)
        , "options"       Aeson..= NE.toList opts
        , "default_value" Aeson..= defVal
        ]
    toJSON (ParamInt mMin mMax defVal) = Aeson.object
        [ "kind"          Aeson..= ("int" :: Text)
        , "min"           Aeson..= mMin
        , "max"           Aeson..= mMax
        , "default_value" Aeson..= defVal
        ]
    toJSON (ParamBool defVal) = Aeson.object
        [ "kind"          Aeson..= ("bool" :: Text)
        , "default_value" Aeson..= defVal
        ]
    toJSON (ParamText defVal maxLen mPlaceholder) = Aeson.object
        [ "kind"          Aeson..= ("text" :: Text)
        , "default_value" Aeson..= defVal
        , "max_length"    Aeson..= maxLen
        , "placeholder"   Aeson..= mPlaceholder
        ]

    toEncoding (ParamSelect opts defVal) = Aeson.pairs
        (  "kind"          Aeson..= ("select" :: Text)
        <> "options"       Aeson..= NE.toList opts
        <> "default_value" Aeson..= defVal
        )
    toEncoding (ParamInt mMin mMax defVal) = Aeson.pairs
        (  "kind"          Aeson..= ("int" :: Text)
        <> "min"           Aeson..= mMin
        <> "max"           Aeson..= mMax
        <> "default_value" Aeson..= defVal
        )
    toEncoding (ParamBool defVal) = Aeson.pairs
        (  "kind"          Aeson..= ("bool" :: Text)
        <> "default_value" Aeson..= defVal
        )
    toEncoding (ParamText defVal maxLen mPlaceholder) = Aeson.pairs
        (  "kind"          Aeson..= ("text" :: Text)
        <> "default_value" Aeson..= defVal
        <> "max_length"    Aeson..= maxLen
        <> "placeholder"   Aeson..= mPlaceholder
        )

instance FromJSON ExtensionParamType where
    parseJSON = Aeson.withObject "ExtensionParamType" $ \ obj -> do
        kind <- obj Aeson..: "kind"
        case (kind :: Text) of
            "select" -> do
                rawOpts <- obj Aeson..: "options"
                defVal  <- obj Aeson..: "default_value"
                case NE.nonEmpty rawOpts of
                    Nothing   -> fail "ParamSelect requires at least one option"
                    Just opts -> do
                        let paramTy :: ExtensionParamType
                            paramTy = ParamSelect opts defVal
                        either (fail . Txt.unpack) (const (pure paramTy)) (validateParamType paramTy)
            "int" -> do
                mMin   <- obj Aeson..:? "min"
                mMax   <- obj Aeson..:? "max"
                defVal <- obj Aeson..:  "default_value"
                let paramTy :: ExtensionParamType
                    paramTy = ParamInt mMin mMax defVal
                either (fail . Txt.unpack) (const (pure paramTy)) (validateParamType paramTy)
            "bool" ->
                ParamBool <$> obj Aeson..: "default_value"
            "text" -> do
                defVal       <- obj Aeson..:  "default_value"
                maxLen       <- obj Aeson..:! "max_length" Aeson..!= defaultParamTextMaxLength
                mPlaceholder <- obj Aeson..:? "placeholder"
                let paramTy :: ExtensionParamType
                    paramTy = ParamText defVal maxLen mPlaceholder
                either (fail . Txt.unpack) (const (pure paramTy)) (validateParamType paramTy)
            other ->
                fail ("Invalid ExtensionParamType kind: " <> Txt.unpack other)

-- | 拡張コマンドが受け付ける設定パラメータのスキーマ定義。
data ExtensionParamSpec = ExtensionParamSpec
    { paramKey  :: !Text
      -- ^ パラメータキー (例: @"max_depth"@, @"order"@)
    , label     :: !LocalizedText
      -- ^ UI 表示用多言語ラベル
    , paramType :: !ExtensionParamType
      -- ^ パラメータの型・制約・既定値
    } deriving (Eq, Show)

instance ToJSON ExtensionParamSpec where
    toJSON spec = Aeson.object
        [ "param_key"  Aeson..= spec.paramKey
        , "label"      Aeson..= spec.label
        , "param_type" Aeson..= spec.paramType
        ]

    toEncoding spec = Aeson.pairs
        (  "param_key"  Aeson..= spec.paramKey
        <> "label"      Aeson..= spec.label
        <> "param_type" Aeson..= spec.paramType
        )

instance FromJSON ExtensionParamSpec where
    parseJSON = Aeson.withObject "ExtensionParamSpec" $ \ obj -> do
        pKey <- obj Aeson..: "param_key"
        either (fail . Txt.unpack) pure (validateParamKeyText pKey)
        ExtensionParamSpec pKey
            <$> obj Aeson..: "label"
            <*> obj Aeson..: "param_type"

-- | 'ExtensionParamType' の既定値を設定永続化・UI 入力用の文字列表現へ変換する。
paramDefaultValueText :: ExtensionParamType -> Text
paramDefaultValueText (ParamSelect _ defVal)   = defVal
paramDefaultValueText (ParamInt _ _ defVal)    = Txt.pack (show defVal)
paramDefaultValueText (ParamBool True)         = "true"
paramDefaultValueText (ParamBool False)        = "false"
paramDefaultValueText (ParamText defVal _ _)   = defVal

-- | 選択肢パラメータ ('ParamSelect') を簡潔に構築する。
mkSelectParam :: Text -> LocalizedText -> Text -> NonEmpty ExtensionParamOption -> ExtensionParamSpec
mkSelectParam key lbl defVal opts = ExtensionParamSpec
    { paramKey  = key
    , label     = lbl
    , paramType = ParamSelect opts defVal
    }

-- | 文字列入力パラメータ ('ParamText') を簡潔に構築する。
mkTextParam :: Text -> LocalizedText -> Text -> Int -> Maybe LocalizedText -> ExtensionParamSpec
mkTextParam key lbl defVal maxLen mPlaceholder = ExtensionParamSpec
    { paramKey  = key
    , label     = lbl
    , paramType = ParamText defVal maxLen mPlaceholder
    }

-- | 整数入力パラメータ ('ParamInt') を簡潔に構築する。
mkIntParam :: Text -> LocalizedText -> Int -> Maybe Int -> Maybe Int -> ExtensionParamSpec
mkIntParam key lbl defVal mMin mMax = ExtensionParamSpec
    { paramKey  = key
    , label     = lbl
    , paramType = ParamInt mMin mMax defVal
    }

-- | 真偽値パラメータ ('ParamBool') を簡潔に構築する。
mkBoolParam :: Text -> LocalizedText -> Bool -> ExtensionParamSpec
mkBoolParam key lbl defVal = ExtensionParamSpec
    { paramKey  = key
    , label     = lbl
    , paramType = ParamBool defVal
    }

-- | パラメータ文字列を真偽値へ安全に解釈する。
-- @"true"@ / @"1"@ / @"yes"@ / @"on"@ を 'True'、@"false"@ / @"0"@ / @"no"@ / @"off"@ を 'False' とし、
-- 解釈できない場合は既定値へフォールバックする。
parseBoolParam :: Bool -> Text -> Bool
parseBoolParam defVal raw = case Txt.toLower (Txt.strip raw) of
    "true"  -> True
    "1"     -> True
    "yes"   -> True
    "on"    -> True
    "false" -> False
    "0"     -> False
    "no"    -> False
    "off"   -> False
    _       -> defVal

-- | パラメータ文字列を整数値へ安全に解釈し、任意の最小・最大値へクランプする。
parseIntParam :: Maybe Int -> Maybe Int -> Int -> Text -> Int
parseIntParam mMin mMax defVal raw =
    let parsed :: Int
        parsed = fromMaybe defVal (readMaybe (Txt.unpack (Txt.strip raw)))
        withMin :: Int
        withMin = maybe parsed (`max` parsed) mMin
    in  maybe withMin (`min` withMin) mMax

-- ---------------------------------------------------------------------------
-- 3. 文書メタデータ参照と 3 状態部分更新パッチ ('PatchField')
-- ---------------------------------------------------------------------------

-- | パッチ適用時の「現状維持 ('KeepField')」と「明示更新 ('SetField')」を明確に区別する型。
-- @Maybe (Maybe Text)@ のような二重 'Maybe' を排除し、JSON Merge Patch の
-- キー省略 ('KeepField') と @null@ 指定 ('SetField Nothing') を型安全に区別する。
data PatchField a
    = KeepField
      -- ^ 対象フィールドを変更せず現状維持する
    | SetField !a
      -- ^ 対象フィールドを指定値へ更新する
    deriving (Eq, Show, Functor)

-- | 'PatchField' が更新指示 ('SetField') かどうかを判定する。
isSetField :: PatchField a -> Bool
isSetField KeepField    = False
isSetField (SetField _) = True

-- | 拡張コマンドへ渡される文書メタデータ（タイトル・フォルダ・タグ）の読み取りスナップショット。
data ExtensionDocumentMeta = ExtensionDocumentMeta
    { title  :: !Text
      -- ^ 現在の文書タイトル
    , folder :: !(Maybe Text)
      -- ^ 現在のフォルダパス ('Nothing' は未分類)
    , tags   :: ![Text]
      -- ^ 現在のタグ一覧
    } deriving (Eq, Show)

instance ToJSON ExtensionDocumentMeta where
    toJSON meta = Aeson.object
        [ "title"  Aeson..= meta.title
        , "folder" Aeson..= meta.folder
        , "tags"   Aeson..= meta.tags
        ]

    toEncoding meta = Aeson.pairs
        (  "title"  Aeson..= meta.title
        <> "folder" Aeson..= meta.folder
        <> "tags"   Aeson..= meta.tags
        )

instance FromJSON ExtensionDocumentMeta where
    parseJSON = Aeson.withObject "ExtensionDocumentMeta" $ \ obj ->
        ExtensionDocumentMeta
            <$> obj Aeson..:  "title"
            <*> obj Aeson..:? "folder"
            <*> obj Aeson..:  "tags"

-- | 拡張コマンドからエディタドラフトのメタデータへ適用する部分更新パッチ。
data ExtensionMetadataPatch = ExtensionMetadataPatch
    { patchTitle  :: !(PatchField Text)
      -- ^ 'SetField t' でタイトルを更新 ('KeepField' は現状維持)
    , patchFolder :: !(PatchField (Maybe Text))
      -- ^ 'SetField Nothing' で未分類へクリア、'SetField (Just f)' でフォルダを更新、'KeepField' は現状維持
    , patchTags   :: !(PatchField [Text])
      -- ^ 'SetField ts' でタグ一覧を更新 ('KeepField' は現状維持)
    } deriving (Eq, Show)

instance ToJSON ExtensionMetadataPatch where
    toJSON p = Aeson.object
        (  patchToPair "title"  p.patchTitle
        <> patchToPair "folder" p.patchFolder
        <> patchToPair "tags"   p.patchTags
        )
      where
        patchToPair :: ToJSON a => Aeson.Key -> PatchField a -> [(Aeson.Key, Aeson.Value)]
        patchToPair _   KeepField    = []
        patchToPair key (SetField v) = [(key, toJSON v)]

    toEncoding p = Aeson.pairs
        (  patchToSeries "title"  p.patchTitle
        <> patchToSeries "folder" p.patchFolder
        <> patchToSeries "tags"   p.patchTags
        )
      where
        patchToSeries :: ToJSON a => Aeson.Key -> PatchField a -> AesonEnc.Series
        patchToSeries _   KeepField    = mempty
        patchToSeries key (SetField v) = key Aeson..= v

instance FromJSON ExtensionMetadataPatch where
    parseJSON = Aeson.withObject "ExtensionMetadataPatch" $ \ obj -> do
        mTitle  <- obj Aeson..:! "title"
        mFolder <- obj Aeson..:! "folder"
        mTags   <- obj Aeson..:! "tags"
        pure ExtensionMetadataPatch
            { patchTitle  = maybe KeepField SetField mTitle
            , patchFolder = maybe KeepField SetField mFolder
            , patchTags   = maybe KeepField SetField mTags
            }

-- | 変更を含まない空の 'ExtensionMetadataPatch'。
emptyExtensionMetadataPatch :: ExtensionMetadataPatch
emptyExtensionMetadataPatch = ExtensionMetadataPatch
    { patchTitle  = KeepField
    , patchFolder = KeepField
    , patchTags   = KeepField
    }

-- | 'ExtensionMetadataPatch' が 1 つ以上の更新指定を含むかを判定する。
hasMetadataPatchChanges :: ExtensionMetadataPatch -> Bool
hasMetadataPatchChanges p =
    isSetField p.patchTitle || isSetField p.patchFolder || isSetField p.patchTags

-- ---------------------------------------------------------------------------
-- 4. 診断・Quick Fix
-- ---------------------------------------------------------------------------

-- | 拡張診断結果の深刻度。
data DiagnosticSeverity
    = DiagInfo
      -- ^ 情報・スタイル提案
    | DiagWarning
      -- ^ 警告（ら抜き言葉・文末連続等）
    | DiagError
      -- ^ エラー（括弧対応漏れ等）
    deriving (Eq, Ord, Enum, Bounded)

instance ToText DiagnosticSeverity where
    toText DiagInfo    = "info"
    toText DiagWarning = "warning"
    toText DiagError   = "error"

instance Show DiagnosticSeverity where
    show = Txt.unpack . toText

-- | 文字列表現から 'DiagnosticSeverity' を厳格に解釈する。
parseDiagnosticSeverity :: Text -> Maybe DiagnosticSeverity
parseDiagnosticSeverity = \case
    "info"    -> Just DiagInfo
    "warning" -> Just DiagWarning
    "error"   -> Just DiagError
    _         -> Nothing

instance ToJSON DiagnosticSeverity where
    toJSON = Aeson.String . toText
    toEncoding = toEncoding . toText

instance FromJSON DiagnosticSeverity where
    parseJSON = Aeson.withText "DiagnosticSeverity" $ \ raw ->
        maybe (fail ("Invalid DiagnosticSeverity: " <> Txt.unpack raw)) pure (parseDiagnosticSeverity raw)

-- | 診断対象箇所の本文内位置情報。
-- オフセットは CodeMirror 6 および 'TextSelection' と一致する 0 始まり UTF-16 コード単位で表現する。
data DiagnosticRange = DiagnosticRange
    { startUtf16 :: !Int
      -- ^ 開始 UTF-16 オフセット (0 始まり)
    , endUtf16   :: !Int
      -- ^ 終了 UTF-16 オフセット (@startUtf16@ 以上)
    , line       :: !Int
      -- ^ 開始行番号 (1 始まり)
    , column     :: !Int
      -- ^ 開始列番号 (1 始まり、Unicode コードポイント基準)
    } deriving (Eq, Show)

instance ToJSON DiagnosticRange where
    toJSON r = Aeson.object
        [ "start_utf16" Aeson..= r.startUtf16
        , "end_utf16"   Aeson..= r.endUtf16
        , "line"        Aeson..= r.line
        , "column"      Aeson..= r.column
        ]

    toEncoding r = Aeson.pairs
        (  "start_utf16" Aeson..= r.startUtf16
        <> "end_utf16"   Aeson..= r.endUtf16
        <> "line"        Aeson..= r.line
        <> "column"      Aeson..= r.column
        )

instance FromJSON DiagnosticRange where
    parseJSON = Aeson.withObject "DiagnosticRange" $ \ obj ->
        DiagnosticRange
            <$> obj Aeson..: "start_utf16"
            <*> obj Aeson..: "end_utf16"
            <*> obj Aeson..: "line"
            <*> obj Aeson..: "column"

-- | 診断箇所へワンクリック適用できる自動修正 (Quick Fix) 候補。
data DiagnosticQuickFix = DiagnosticQuickFix
    { fixTitle    :: !LocalizedText
      -- ^ UI 上に表示する多言語修正説明 (例: @"「食べられる」へ修正"@)
    , replacement :: !Text
      -- ^ 対象範囲 @[startUtf16, endUtf16)@ を置換する文字列
    } deriving (Eq, Show)

instance ToJSON DiagnosticQuickFix where
    toJSON qf = Aeson.object
        [ "fix_title"   Aeson..= qf.fixTitle
        , "replacement" Aeson..= qf.replacement
        ]

    toEncoding qf = Aeson.pairs
        (  "fix_title"   Aeson..= qf.fixTitle
        <> "replacement" Aeson..= qf.replacement
        )

instance FromJSON DiagnosticQuickFix where
    parseJSON = Aeson.withObject "DiagnosticQuickFix" $ \ obj ->
        DiagnosticQuickFix
            <$> obj Aeson..: "fix_title"
            <*> obj Aeson..: "replacement"

-- | 拡張コマンドが返す単一の校正・診断結果。
data ExtensionDiagnostic = ExtensionDiagnostic
    { ruleId   :: !Text
      -- ^ ルール識別子 (例: @"unmatched-bracket"@, @"ranuki-kotoba"@)
    , severity :: !DiagnosticSeverity
      -- ^ 深刻度
    , range    :: !DiagnosticRange
      -- ^ 本文内の対象範囲
    , message  :: !LocalizedText
      -- ^ ユーザー向け多言語診断メッセージ
    , quickFix :: !(Maybe DiagnosticQuickFix)
      -- ^ 任意の自動修正候補
    } deriving (Eq, Show)

instance ToJSON ExtensionDiagnostic where
    toJSON d = Aeson.object
        [ "rule_id"   Aeson..= d.ruleId
        , "severity"  Aeson..= d.severity
        , "range"     Aeson..= d.range
        , "message"   Aeson..= d.message
        , "quick_fix" Aeson..= d.quickFix
        ]

    toEncoding d = Aeson.pairs
        (  "rule_id"   Aeson..= d.ruleId
        <> "severity"  Aeson..= d.severity
        <> "range"     Aeson..= d.range
        <> "message"   Aeson..= d.message
        <> "quick_fix" Aeson..= d.quickFix
        )

instance FromJSON ExtensionDiagnostic where
    parseJSON = Aeson.withObject "ExtensionDiagnostic" $ \ obj ->
        ExtensionDiagnostic
            <$> obj Aeson..:  "rule_id"
            <*> obj Aeson..:  "severity"
            <*> obj Aeson..:  "range"
            <*> obj Aeson..:  "message"
            <*> obj Aeson..:? "quick_fix"

-- ---------------------------------------------------------------------------
-- 5. 実行コンテキスト・結果・構造化エラー
-- ---------------------------------------------------------------------------

-- | 拡張コマンド実行時にエディタから渡される純粋なコンテキスト。
-- 将来の外部 Wasm / Web Worker 境界でのシリアライズを想定し、IO 参照を含めない。
data ExtensionContext = ExtensionContext
    { body      :: !DocumentBody
      -- ^ 現在のエディタ本文
    , format    :: !DocumentFormat
      -- ^ 現在の文書フォーマット (Markdown / プレーンテキスト)
    , selection :: !(Maybe TextSelection)
      -- ^ 現在のカーソル位置・選択範囲 (未取得時は 'Nothing')
    , params    :: !(Map Text Text)
      -- ^ ユーザーが設定したコマンド別パラメータ値マップ
    , docMeta   :: !(Maybe ExtensionDocumentMeta)
      -- ^ 現在の文書メタデータ (タイトル・フォルダ・タグ、未指定時は 'Nothing')
    , locale    :: !ResolvedLocale
      -- ^ 実行時の解決済み UI ロケール ('ResolvedLocaleJa' / 'ResolvedLocaleEn')
    } deriving (Eq, Show)

instance ToJSON ExtensionContext where
    toJSON ctx = Aeson.object
        [ "body"      Aeson..= ctx.body
        , "format"    Aeson..= ctx.format
        , "selection" Aeson..= ctx.selection
        , "params"    Aeson..= ctx.params
        , "doc_meta"  Aeson..= ctx.docMeta
        , "locale"    Aeson..= ctx.locale
        ]

    toEncoding ctx = Aeson.pairs
        (  "body"      Aeson..= ctx.body
        <> "format"    Aeson..= ctx.format
        <> "selection" Aeson..= ctx.selection
        <> "params"    Aeson..= ctx.params
        <> "doc_meta"  Aeson..= ctx.docMeta
        <> "locale"    Aeson..= ctx.locale
        )

instance FromJSON ExtensionContext where
    parseJSON = Aeson.withObject "ExtensionContext" $ \ obj ->
        ExtensionContext
            <$> obj Aeson..:  "body"
            <*> obj Aeson..:  "format"
            <*> obj Aeson..:? "selection"
            <*> obj Aeson..:! "params"   Aeson..!= Map.empty
            <*> obj Aeson..:? "doc_meta"
            <*> obj Aeson..:! "locale"   Aeson..!= ResolvedLocaleJa

-- | 選択範囲なし・パラメータ空・メタデータ未指定・既定ロケール 'ResolvedLocaleJa' の 'ExtensionContext' を構築する。
defaultExtensionContext :: DocumentBody -> DocumentFormat -> ExtensionContext
defaultExtensionContext docBody docFmt = ExtensionContext
    { body      = docBody
    , format    = docFmt
    , selection = Nothing
    , params    = Map.empty
    , docMeta   = Nothing
    , locale    = ResolvedLocaleJa
    }

-- | 拡張コマンドの正常実行結果。
data ExtensionResult = ExtensionResult
    { nextBody      :: !DocumentBody
      -- ^ 変換後のエディタ本文
    , summary       :: !(Maybe LocalizedText)
      -- ^ ユーザー向け通知に表示する任意の多言語実行サマリ
    , nextSelection :: !(Maybe TextSelection)
      -- ^ 適用後に設定する任意のカーソル・選択範囲 ('Nothing' の場合は元の位置を可能な範囲で維持)
    , metaPatch     :: !(Maybe ExtensionMetadataPatch)
      -- ^ 任意の文書メタデータ更新要求 (Frontmatter 同期等、'Nothing' の場合は変更なし)
    , diagnostics   :: ![ExtensionDiagnostic]
      -- ^ 任意の校正・診断結果一覧 (通常変換コマンドでは空リスト)
    } deriving (Eq, Show)

instance ToJSON ExtensionResult where
    toJSON res = Aeson.object
        [ "next_body"      Aeson..= res.nextBody
        , "summary"        Aeson..= res.summary
        , "next_selection" Aeson..= res.nextSelection
        , "meta_patch"     Aeson..= res.metaPatch
        , "diagnostics"    Aeson..= res.diagnostics
        ]

    toEncoding res = Aeson.pairs
        (  "next_body"      Aeson..= res.nextBody
        <> "summary"        Aeson..= res.summary
        <> "next_selection" Aeson..= res.nextSelection
        <> "meta_patch"     Aeson..= res.metaPatch
        <> "diagnostics"    Aeson..= res.diagnostics
        )

instance FromJSON ExtensionResult where
    parseJSON = Aeson.withObject "ExtensionResult" $ \ obj ->
        ExtensionResult
            <$> obj Aeson..:  "next_body"
            <*> obj Aeson..:? "summary"
            <*> obj Aeson..:? "next_selection"
            <*> obj Aeson..:? "meta_patch"
            <*> obj Aeson..:! "diagnostics" Aeson..!= []

-- | 本文のみを指定した既定 'ExtensionResult' を構築する。
defaultExtensionResult :: DocumentBody -> ExtensionResult
defaultExtensionResult docBody = ExtensionResult
    { nextBody      = docBody
    , summary       = Nothing
    , nextSelection = Nothing
    , metaPatch     = Nothing
    , diagnostics   = []
    }

-- | 拡張エラーの機械判読可能な分類コード。
data ExtensionErrorCode
    = ExtErrCommandNotFound
      -- ^ コマンド未検出
    | ExtErrUnsupportedFormat
      -- ^ 文書フォーマット非対応
    | ExtErrInvalidInput
      -- ^ 入力テキスト・Frontmatter・CSV/TSV 等の形式不正
    | ExtErrNoTargetFound
      -- ^ 変換対象（見出し・テーブル・Frontmatter 等）が見つからない
    | ExtErrCommandFailed
      -- ^ その他のコマンド実行失敗
    deriving (Eq, Ord, Enum, Bounded)

instance ToText ExtensionErrorCode where
    toText ExtErrCommandNotFound   = "command_not_found"
    toText ExtErrUnsupportedFormat = "unsupported_format"
    toText ExtErrInvalidInput      = "invalid_input"
    toText ExtErrNoTargetFound     = "no_target_found"
    toText ExtErrCommandFailed     = "command_failed"

instance Show ExtensionErrorCode where
    show = Txt.unpack . toText

-- | 文字列表現から 'ExtensionErrorCode' を厳格に解釈する。
parseExtensionErrorCode :: Text -> Maybe ExtensionErrorCode
parseExtensionErrorCode = \case
    "command_not_found"  -> Just ExtErrCommandNotFound
    "unsupported_format" -> Just ExtErrUnsupportedFormat
    "invalid_input"      -> Just ExtErrInvalidInput
    "no_target_found"    -> Just ExtErrNoTargetFound
    "command_failed"     -> Just ExtErrCommandFailed
    _                    -> Nothing

instance ToJSON ExtensionErrorCode where
    toJSON = Aeson.String . toText
    toEncoding = toEncoding . toText

instance FromJSON ExtensionErrorCode where
    parseJSON = Aeson.withText "ExtensionErrorCode" $ \ raw ->
        maybe (fail ("Invalid ExtensionErrorCode: " <> Txt.unpack raw)) pure (parseExtensionErrorCode raw)

-- | 拡張コマンド実行時の構造化エラー。
-- 機械判読用コードと多言語文言 ('LocalizedText') を分離し、文字列比較による逆翻訳を不要化する。
data ExtensionError
    = ExtensionCommandNotFound !ExtensionId !CommandId
      -- ^ 指定されたコマンド ID が対象拡張に存在しない
    | ExtensionUnsupportedFormat !DocumentFormat !DocumentFormat
      -- ^ 対象フォーマット不一致 (期待フォーマット, 実際のフォーマット)
    | ExtensionExecutionError !ExtensionErrorCode !LocalizedText
      -- ^ 拡張固有の実行失敗 (分類コード, ユーザー向け多言語詳細メッセージ)
    deriving (Eq)

-- | 'ExtensionError' に対応する機械判読エラーコードを返す。
extensionErrorCode :: ExtensionError -> ExtensionErrorCode
extensionErrorCode ExtensionCommandNotFound{}       = ExtErrCommandNotFound
extensionErrorCode ExtensionUnsupportedFormat{}     = ExtErrUnsupportedFormat
extensionErrorCode (ExtensionExecutionError code _) = code

-- | 指定ロケールでの 'ExtensionError' の表示メッセージを取り出す。
resolveExtensionError :: ResolvedLocale -> ExtensionError -> Text
resolveExtensionError _   (ExtensionCommandNotFound extId cmdId) =
    "Command not found: " <> toText extId <> "/" <> toText cmdId
resolveExtensionError _   (ExtensionUnsupportedFormat expected actual) =
    "Unsupported document format: expected " <> toText expected <> ", got " <> toText actual
resolveExtensionError loc (ExtensionExecutionError _ detail) =
    resolveLocalizedText loc detail

instance ToText ExtensionError where
    toText = resolveExtensionError ResolvedLocaleJa

instance Show ExtensionError where
    show = Txt.unpack . toText

instance ToJSON ExtensionError where
    toJSON (ExtensionCommandNotFound extId cmdId) = Aeson.object
        [ "code"         Aeson..= ExtErrCommandNotFound
        , "extension_id" Aeson..= extId
        , "command_id"   Aeson..= cmdId
        ]
    toJSON (ExtensionUnsupportedFormat expected actual) = Aeson.object
        [ "code"     Aeson..= ExtErrUnsupportedFormat
        , "expected" Aeson..= expected
        , "actual"   Aeson..= actual
        ]
    toJSON (ExtensionExecutionError code detail) = Aeson.object
        [ "code"    Aeson..= code
        , "message" Aeson..= detail
        ]

    toEncoding (ExtensionCommandNotFound extId cmdId) = Aeson.pairs
        (  "code"         Aeson..= ExtErrCommandNotFound
        <> "extension_id" Aeson..= extId
        <> "command_id"   Aeson..= cmdId
        )
    toEncoding (ExtensionUnsupportedFormat expected actual) = Aeson.pairs
        (  "code"     Aeson..= ExtErrUnsupportedFormat
        <> "expected" Aeson..= expected
        <> "actual"   Aeson..= actual
        )
    toEncoding (ExtensionExecutionError code detail) = Aeson.pairs
        (  "code"    Aeson..= code
        <> "message" Aeson..= detail
        )

instance FromJSON ExtensionError where
    parseJSON = Aeson.withObject "ExtensionError" $ \ obj -> do
        code <- obj Aeson..: "code"
        case code of
            ExtErrCommandNotFound -> do
                mMsg <- obj Aeson..:! "message"
                case mMsg of
                    Just detail -> pure (ExtensionExecutionError ExtErrCommandNotFound detail)
                    Nothing ->
                        ExtensionCommandNotFound
                            <$> obj Aeson..: "extension_id"
                            <*> obj Aeson..: "command_id"
            ExtErrUnsupportedFormat -> do
                mMsg <- obj Aeson..:! "message"
                case mMsg of
                    Just detail -> pure (ExtensionExecutionError ExtErrUnsupportedFormat detail)
                    Nothing ->
                        ExtensionUnsupportedFormat
                            <$> obj Aeson..: "expected"
                            <*> obj Aeson..: "actual"
            _ ->
                ExtensionExecutionError code <$> obj Aeson..: "message"

-- ---------------------------------------------------------------------------
-- 6. コマンドフォーマット制約・実行プロファイル・メタデータ・拡張本体
-- ---------------------------------------------------------------------------

-- | コマンドが実行対象とする文書フォーマット範囲。
data CommandFormatScope
    = AnyFormat
      -- ^ Markdown・プレーンテキスト双方で実行可能
    | MarkdownOnly
      -- ^ Markdown 文書でのみ実行可能
    deriving (Eq, Ord, Enum, Bounded)

instance ToText CommandFormatScope where
    toText AnyFormat    = "any"
    toText MarkdownOnly = "markdown_only"

instance Show CommandFormatScope where
    show = Txt.unpack . toText

-- | 文字列表現から 'CommandFormatScope' を厳格に解釈する。
parseCommandFormatScope :: Text -> Maybe CommandFormatScope
parseCommandFormatScope = \case
    "any"           -> Just AnyFormat
    "markdown_only" -> Just MarkdownOnly
    _               -> Nothing

instance ToJSON CommandFormatScope where
    toJSON = Aeson.String . toText
    toEncoding = toEncoding . toText

instance FromJSON CommandFormatScope where
    parseJSON = Aeson.withText "CommandFormatScope" $ \ raw ->
        maybe (fail ("Invalid CommandFormatScope: " <> Txt.unpack raw)) pure (parseCommandFormatScope raw)

-- | 'CommandFormatScope' が Markdown 専用かどうかを返す。
isMarkdownOnlyScope :: CommandFormatScope -> Bool
isMarkdownOnlyScope AnyFormat    = False
isMarkdownOnlyScope MarkdownOnly = True

-- | 拡張コマンドの実行プロファイル。
-- 従来の 3 つの 'Bool' フラグ（保存前フック / 実行時入力モーダル / 診断生成）間の
-- 矛盾組み合わせ（例: 対話入力モーダル必須かつ保存前自動フック許可）を型レベルで禁止する。
data CommandExecutionProfile
    = TransformCommand !Bool
      -- ^ 通常変換コマンド (引数はオプトイン「保存前自動整形 (Format on Save)」フック許可フラグ)
    | InteractiveTransformCommand
      -- ^ 実行時にパラメータ入力モーダルを表示する対話型変換コマンド (保存前フック不可)
    | DiagnosticCommand
      -- ^ 校正・診断結果を返す診断コマンド (0 件時も診断パネルを更新、保存前フック不可)
    deriving (Eq, Show)

instance ToJSON CommandExecutionProfile where
    toJSON (TransformCommand allowSaveHook) = Aeson.object
        [ "kind"               Aeson..= ("transform" :: Text)
        , "supports_save_hook" Aeson..= allowSaveHook
        ]
    toJSON InteractiveTransformCommand = Aeson.object
        [ "kind" Aeson..= ("interactive_transform" :: Text)
        ]
    toJSON DiagnosticCommand = Aeson.object
        [ "kind" Aeson..= ("diagnostic" :: Text)
        ]

    toEncoding (TransformCommand allowSaveHook) = Aeson.pairs
        (  "kind"               Aeson..= ("transform" :: Text)
        <> "supports_save_hook" Aeson..= allowSaveHook
        )
    toEncoding InteractiveTransformCommand = Aeson.pairs
        ("kind" Aeson..= ("interactive_transform" :: Text))
    toEncoding DiagnosticCommand = Aeson.pairs
        ("kind" Aeson..= ("diagnostic" :: Text))

instance FromJSON CommandExecutionProfile where
    parseJSON = Aeson.withObject "CommandExecutionProfile" $ \ obj -> do
        kind <- obj Aeson..: "kind"
        case (kind :: Text) of
            "transform" ->
                TransformCommand <$> obj Aeson..:! "supports_save_hook" Aeson..!= False
            "interactive_transform" ->
                pure InteractiveTransformCommand
            "diagnostic" ->
                pure DiagnosticCommand
            other ->
                fail ("Invalid CommandExecutionProfile kind: " <> Txt.unpack other)

-- | 実行プロファイルが保存前自動整形フックに対応しているかを返す。
profileSupportsSaveHook :: CommandExecutionProfile -> Bool
profileSupportsSaveHook (TransformCommand allowSaveHook) = allowSaveHook
profileSupportsSaveHook InteractiveTransformCommand      = False
profileSupportsSaveHook DiagnosticCommand                = False

-- | 実行プロファイルが実行時パラメータ入力モーダルを要求するかを返す。
profilePromptsOnRun :: CommandExecutionProfile -> Bool
profilePromptsOnRun InteractiveTransformCommand = True
profilePromptsOnRun TransformCommand{}          = False
profilePromptsOnRun DiagnosticCommand           = False

-- | 実行プロファイルが診断・校正コマンドかどうかを返す。
profileProducesDiagnostics :: CommandExecutionProfile -> Bool
profileProducesDiagnostics DiagnosticCommand           = True
profileProducesDiagnostics TransformCommand{}          = False
profileProducesDiagnostics InteractiveTransformCommand = False

-- | 拡張機能の基本メタデータ。
data ExtensionMetadata = ExtensionMetadata
    { extensionId    :: !ExtensionId
      -- ^ 拡張機能の一意な識別子
    , name           :: !LocalizedText
      -- ^ ユーザー向け多言語表示名
    , description    :: !LocalizedText
      -- ^ 拡張機能の多言語概要説明
    , version        :: !ExtensionVersion
      -- ^ 拡張機能のバージョン
    , category       :: !ExtensionCategory
      -- ^ UI 表示用カテゴリ
    , defaultEnabled :: !Bool
      -- ^ 初回起動時に既定で有効化するか ('False' の場合は設定 UI からオプトイン)
    } deriving (Eq)

instance ToText ExtensionMetadata where
    toText meta = toText meta.extensionId <> ": " <> toText meta.name

instance Show ExtensionMetadata where
    show = Txt.unpack . toText

instance ToJSON ExtensionMetadata where
    toJSON meta = Aeson.object
        [ "extension_id"    Aeson..= meta.extensionId
        , "name"            Aeson..= meta.name
        , "description"     Aeson..= meta.description
        , "version"         Aeson..= meta.version
        , "category"        Aeson..= meta.category
        , "default_enabled" Aeson..= meta.defaultEnabled
        ]

    toEncoding meta = Aeson.pairs
        (  "extension_id"    Aeson..= meta.extensionId
        <> "name"            Aeson..= meta.name
        <> "description"     Aeson..= meta.description
        <> "version"         Aeson..= meta.version
        <> "category"        Aeson..= meta.category
        <> "default_enabled" Aeson..= meta.defaultEnabled
        )

instance FromJSON ExtensionMetadata where
    parseJSON = Aeson.withObject "ExtensionMetadata" $ \ obj ->
        ExtensionMetadata
            <$> obj Aeson..: "extension_id"
            <*> obj Aeson..: "name"
            <*> obj Aeson..: "description"
            <*> obj Aeson..: "version"
            <*> obj Aeson..: "category"
            <*> obj Aeson..: "default_enabled"

-- | UI 表示や 'Eq' / 'Show' / JSON シリアライズを必要とするモデル層向けのコマンド純粋メタデータ。
-- 実行関数 ('runCommand') を含めないことで、Miso Model ('ClientState') や外部 Wasm マニフェスト境界で安全に扱える。
data ExtensionCommandInfo = ExtensionCommandInfo
    { commandId        :: !CommandId
      -- ^ 拡張内で一意なコマンド識別子
    , label            :: !LocalizedText
      -- ^ UI ボタン・メニューに表示する多言語コマンド名
    , description      :: !LocalizedText
      -- ^ コマンドの多言語挙動説明
    , formatScope      :: !CommandFormatScope
      -- ^ 実行許可する文書フォーマット範囲
    , paramSpecs       :: ![ExtensionParamSpec]
      -- ^ コマンドが受け付ける設定パラメータ定義一覧
    , executionProfile :: !CommandExecutionProfile
      -- ^ 保存前フック・対話入力・診断の実行プロファイル
    } deriving (Eq, Show)

instance ToJSON ExtensionCommandInfo where
    toJSON info = Aeson.object
        [ "command_id"        Aeson..= info.commandId
        , "label"             Aeson..= info.label
        , "description"       Aeson..= info.description
        , "format_scope"      Aeson..= info.formatScope
        , "param_specs"       Aeson..= info.paramSpecs
        , "execution_profile" Aeson..= info.executionProfile
        ]

    toEncoding info = Aeson.pairs
        (  "command_id"        Aeson..= info.commandId
        <> "label"             Aeson..= info.label
        <> "description"       Aeson..= info.description
        <> "format_scope"      Aeson..= info.formatScope
        <> "param_specs"       Aeson..= info.paramSpecs
        <> "execution_profile" Aeson..= info.executionProfile
        )

instance FromJSON ExtensionCommandInfo where
    parseJSON = Aeson.withObject "ExtensionCommandInfo" $ \ obj -> do
        cmdId <- obj Aeson..:  "command_id"
        lbl   <- obj Aeson..:  "label"
        desc  <- obj Aeson..:  "description"
        scope <- obj Aeson..:! "format_scope"      Aeson..!= AnyFormat
        specs <- obj Aeson..:! "param_specs"       Aeson..!= []
        prof  <- obj Aeson..:! "execution_profile" Aeson..!= TransformCommand False
        case prof of
            InteractiveTransformCommand
                | null specs -> fail "InteractiveTransformCommand must define at least one parameter"
            _ -> pure ()
        if length specs > maxExtensionParamsPerCommand
            then fail "Too many parameters in ExtensionCommandInfo"
            else either (fail . Txt.unpack) pure (checkUniqueParamKeys Set.empty specs)
        pure ExtensionCommandInfo
            { commandId        = cmdId
            , label            = lbl
            , description      = desc
            , formatScope      = scope
            , paramSpecs       = specs
            , executionProfile = prof
            }
      where
        checkUniqueParamKeys :: Set Text -> [ExtensionParamSpec] -> Either Text ()
        checkUniqueParamKeys _    []       = Right ()
        checkUniqueParamKeys seen (sp : xs)
            | Set.member sp.paramKey seen = Left ("Duplicate parameter key: " <> sp.paramKey)
            | otherwise                   = checkUniqueParamKeys (Set.insert sp.paramKey seen) xs

-- | 'ExtensionCommand' から実行関数を除いた 'ExtensionCommandInfo' を抽出する。
toExtensionCommandInfo :: ExtensionCommand -> ExtensionCommandInfo
toExtensionCommandInfo cmd = ExtensionCommandInfo
    { commandId        = cmd.commandId
    , label            = cmd.label
    , description      = cmd.description
    , formatScope      = cmd.formatScope
    , paramSpecs       = cmd.paramSpecs
    , executionProfile = cmd.executionProfile
    }

-- | 拡張機能が提供する単一の実行可能コマンド。
data ExtensionCommand = ExtensionCommand
    { commandId        :: !CommandId
      -- ^ 拡張内で一意なコマンド識別子
    , label            :: !LocalizedText
      -- ^ UI ボタン・メニューに表示する多言語コマンド名
    , description      :: !LocalizedText
      -- ^ コマンドの多言語挙動説明
    , formatScope      :: !CommandFormatScope
      -- ^ 実行許可する文書フォーマット範囲
    , paramSpecs       :: ![ExtensionParamSpec]
      -- ^ コマンドが受け付ける設定パラメータ定義一覧
    , executionProfile :: !CommandExecutionProfile
      -- ^ 保存前フック・対話入力・診断の実行プロファイル
    , runCommand       :: !(ExtensionContext -> Either ExtensionError ExtensionResult)
      -- ^ 純粋な本文変換・診断処理本体
    }

-- | 既定の実行プロファイル ('TransformCommand False') で 'ExtensionCommand' を構築するヘルパ。
defaultExtensionCommand ::
       CommandId
    -> LocalizedText
    -> LocalizedText
    -> CommandFormatScope
    -> [ExtensionParamSpec]
    -> (ExtensionContext -> Either ExtensionError ExtensionResult)
    -> ExtensionCommand
defaultExtensionCommand cmdId lbl desc scope specs runFn = ExtensionCommand
    { commandId        = cmdId
    , label            = lbl
    , description      = desc
    , formatScope      = scope
    , paramSpecs       = specs
    , executionProfile = TransformCommand False
    , runCommand       = runFn
    }

-- | 'ExtensionCommand' の実行プロファイル ('executionProfile') を差し替えたコピーを返す。
withExecutionProfile :: CommandExecutionProfile -> ExtensionCommand -> ExtensionCommand
withExecutionProfile prof cmd = ExtensionCommand
    { commandId        = cmd.commandId
    , label            = cmd.label
    , description      = cmd.description
    , formatScope      = cmd.formatScope
    , paramSpecs       = cmd.paramSpecs
    , executionProfile = prof
    , runCommand       = cmd.runCommand
    }

-- | 拡張機能の基本契約 (v3)。
-- 1 件以上のコマンド ('NonEmpty ExtensionCommand') を型レベルで保証する。
data Extension = Extension
    { metadata :: !ExtensionMetadata
      -- ^ 拡張機能の識別情報と多言語説明
    , commands :: !(NonEmpty ExtensionCommand)
      -- ^ この拡張が提供する非空コマンド一覧
    }

-- | 単一の純粋本文変換関数から 'Extension' を簡潔に構築するヘルパ。
mkSimpleExtension ::
       ExtensionMetadata
    -> CommandId
    -> CommandFormatScope
    -> (DocumentBody -> DocumentBody)
    -> Extension
mkSimpleExtension meta cmdId scope fn = Extension
    { metadata = meta
    , commands =
        defaultExtensionCommand
            cmdId
            meta.name
            meta.description
            scope
            []
            (\ ctx -> Right (defaultExtensionResult (fn ctx.body)))
            :| []
    }

-- | 拡張内から指定 'CommandId' のコマンドを検索する。
findExtensionCommand :: Extension -> CommandId -> Maybe ExtensionCommand
findExtensionCommand ext targetCmdId =
    find (\ cmd -> cmd.commandId == targetCmdId) ext.commands

-- | 拡張の指定コマンドをフォーマット制約チェック付きで実行する。
-- 'MarkdownOnly' のコマンドをプレーンテキスト文書へ適用しようとした場合は
-- コマンド本体を呼ばずに 'ExtensionUnsupportedFormat' を返す。
runExtensionCommand ::
       Extension
    -> CommandId
    -> ExtensionContext
    -> Either ExtensionError ExtensionResult
runExtensionCommand ext cmdId ctx = case findExtensionCommand ext cmdId of
    Nothing ->
        Left (ExtensionCommandNotFound ext.metadata.extensionId cmdId)
    Just cmd
        | isMarkdownOnlyScope cmd.formatScope && ctx.format /= FormatMarkdown ->
            Left (ExtensionUnsupportedFormat FormatMarkdown ctx.format)
        | otherwise ->
            cmd.runCommand ctx

-- ---------------------------------------------------------------------------
-- 7. レジストリ整合性検証
-- ---------------------------------------------------------------------------

-- | 拡張レジストリ整合性検証エラー。
data ExtensionRegistryError
    = InvalidExtensionId !ExtensionId !Text
      -- ^ 不正な 'ExtensionId' (空・上限超過・禁止文字・前後空白)
    | DuplicateExtensionId !ExtensionId
      -- ^ 同一の 'ExtensionId' を持つ拡張が重複登録されている
    | InvalidCommandId !ExtensionId !CommandId !Text
      -- ^ 不正な 'CommandId' (空・上限超過・禁止文字・前後空白)
    | DuplicateCommandId !ExtensionId !CommandId
      -- ^ 同一拡張内で 'CommandId' が重複している
    | InvalidCommandProfile !ExtensionId !CommandId !Text
      -- ^ コマンド実行プロファイルとパラメータ仕様の不整合 (例: 対話コマンドにパラメータ定義がない)
    | TooManyCommandParams !ExtensionId !CommandId !Int !Int
      -- ^ 単一コマンドのパラメータ定義数が上限超過 (実件数, 上限)
    | InvalidParamKey !ExtensionId !CommandId !Text !Text
      -- ^ パラメータキー不正 (空・上限超過・制御文字・空白含む)
    | DuplicateParamKey !ExtensionId !CommandId !Text
      -- ^ 同一コマンド内でパラメータキーが重複している
    | InvalidParamSpec !ExtensionId !CommandId !Text !Text
      -- ^ パラメータ型制約・既定値・選択肢の不整合
    deriving (Eq)

instance ToText ExtensionRegistryError where
    toText (InvalidExtensionId extId reason) =
        "Invalid extension ID (" <> toText extId <> "): " <> reason
    toText (DuplicateExtensionId extId) =
        "Duplicate extension ID: " <> toText extId
    toText (InvalidCommandId extId cmdId reason) =
        "Invalid command ID in extension " <> toText extId <> " (" <> toText cmdId <> "): " <> reason
    toText (DuplicateCommandId extId cmdId) =
        "Duplicate command ID in extension " <> toText extId <> ": " <> toText cmdId
    toText (InvalidCommandProfile extId cmdId reason) =
        "Invalid command profile for " <> toText extId <> "/" <> toText cmdId <> ": " <> reason
    toText (TooManyCommandParams extId cmdId actual limit) =
        "Too many parameters in " <> toText extId <> "/" <> toText cmdId
            <> ": " <> Txt.pack (show actual) <> " > " <> Txt.pack (show limit)
    toText (InvalidParamKey extId cmdId key reason) =
        "Invalid parameter key in " <> toText extId <> "/" <> toText cmdId
            <> " (" <> key <> "): " <> reason
    toText (DuplicateParamKey extId cmdId key) =
        "Duplicate parameter key in " <> toText extId <> "/" <> toText cmdId <> ": " <> key
    toText (InvalidParamSpec extId cmdId key reason) =
        "Invalid parameter spec in " <> toText extId <> "/" <> toText cmdId
            <> "." <> key <> ": " <> reason

instance Show ExtensionRegistryError where
    show = Txt.unpack . toText

-- | 拡張レジストリ全体の不変条件を完全検証する:
-- 拡張 ID / コマンド ID の形式と一意性、コマンドプロファイル整合、
-- パラメータ数上限・キー形式・キー重複・選択肢/範囲/最大長と既定値の整合。
validateExtensionRegistry :: [Extension] -> Either ExtensionRegistryError [Extension]
validateExtensionRegistry exts = go Set.empty exts >> Right exts
  where
    go :: Set ExtensionId -> [Extension] -> Either ExtensionRegistryError ()
    go _ [] = Right ()
    go seenExtIds (ext : rest) = do
        let extId :: ExtensionId
            extId = ext.metadata.extensionId
        validateStrictExtId extId
        if Set.member extId seenExtIds
            then Left (DuplicateExtensionId extId)
            else do
                checkCommands extId Set.empty (NE.toList ext.commands)
                go (Set.insert extId seenExtIds) rest

    validateStrictExtId :: ExtensionId -> Either ExtensionRegistryError ()
    validateStrictExtId extId =
        let raw :: Text
            raw = toText extId
        in  case mkExtensionId raw of
                Left reason -> Left (InvalidExtensionId extId reason)
                Right validated
                    | toText validated /= raw ->
                        Left (InvalidExtensionId extId "Extension ID must not have leading or trailing whitespace")
                    | otherwise ->
                        Right ()

    validateStrictCmdId :: ExtensionId -> CommandId -> Either ExtensionRegistryError ()
    validateStrictCmdId extId cmdId =
        let raw :: Text
            raw = toText cmdId
        in  case mkCommandId raw of
                Left reason -> Left (InvalidCommandId extId cmdId reason)
                Right validated
                    | toText validated /= raw ->
                        Left (InvalidCommandId extId cmdId "Command ID must not have leading or trailing whitespace")
                    | otherwise ->
                        Right ()

    checkCommands ::
           ExtensionId
        -> Set CommandId
        -> [ExtensionCommand]
        -> Either ExtensionRegistryError ()
    checkCommands _     _          []           = Right ()
    checkCommands extId seenCmdIds (cmd : rest) = do
        validateStrictCmdId extId cmd.commandId
        if Set.member cmd.commandId seenCmdIds
            then Left (DuplicateCommandId extId cmd.commandId)
            else do
                case cmd.executionProfile of
                    InteractiveTransformCommand
                        | null cmd.paramSpecs ->
                            Left (InvalidCommandProfile extId cmd.commandId "InteractiveTransformCommand must define at least one parameter")
                    _ -> Right ()
                let paramCount :: Int
                    paramCount = length cmd.paramSpecs
                if paramCount > maxExtensionParamsPerCommand
                    then Left (TooManyCommandParams extId cmd.commandId paramCount maxExtensionParamsPerCommand)
                    else do
                        checkParams extId cmd.commandId Set.empty cmd.paramSpecs
                        checkCommands extId (Set.insert cmd.commandId seenCmdIds) rest

    checkParams ::
           ExtensionId
        -> CommandId
        -> Set Text
        -> [ExtensionParamSpec]
        -> Either ExtensionRegistryError ()
    checkParams _     _     _        []            = Right ()
    checkParams extId cmdId seenKeys (spec : rest) = do
        validateParamKey extId cmdId spec.paramKey
        if Set.member spec.paramKey seenKeys
            then Left (DuplicateParamKey extId cmdId spec.paramKey)
            else do
                either (Left . InvalidParamSpec extId cmdId spec.paramKey) Right (validateParamType spec.paramType)
                checkParams extId cmdId (Set.insert spec.paramKey seenKeys) rest

    validateParamKey :: ExtensionId -> CommandId -> Text -> Either ExtensionRegistryError ()
    validateParamKey extId cmdId key =
        either (Left . InvalidParamKey extId cmdId key) Right (validateParamKeyText key)

-- | パラメータキーの形式（非空・長さ上限・制御文字/空白なし）を検証する。
validateParamKeyText :: Text -> Either Text ()
validateParamKeyText key
    | Txt.null key =
        Left "Parameter key must not be empty"
    | Txt.length key > maxExtensionParamKeyLength =
        Left "Parameter key exceeds maximum length"
    | Txt.any Char.isControl key =
        Left "Parameter key must not contain control characters"
    | Txt.any Char.isSpace key =
        Left "Parameter key must not contain whitespace"
    | otherwise =
        Right ()

-- | 単一 'ExtensionParamType' の内部不変条件（選択肢重複なし・既定値適合・範囲整合・最大長整合）を検証する。
validateParamType :: ExtensionParamType -> Either Text ()
validateParamType (ParamSelect opts defVal) = do
    seen <- checkOptions Set.empty (NE.toList opts)
    if Set.member defVal seen
        then Right ()
        else Left ("Default value '" <> defVal <> "' is not among select options")
  where
    checkOptions :: Set Text -> [ExtensionParamOption] -> Either Text (Set Text)
    checkOptions seen [] = Right seen
    checkOptions seen (opt : rest)
        | Txt.null opt.value =
            Left "Select option value must not be empty"
        | Txt.length opt.value > maxExtensionParamValueLength =
            Left "Select option value exceeds maxExtensionParamValueLength"
        | Txt.any Char.isControl opt.value =
            Left "Select option value must not contain control characters"
        | Set.member opt.value seen =
            Left ("Duplicate select option value: " <> opt.value)
        | otherwise =
            checkOptions (Set.insert opt.value seen) rest
validateParamType (ParamInt mMin mMax defVal) = do
    case (mMin, mMax) of
        (Just lo, Just hi) | lo > hi ->
            Left "Integer parameter min exceeds max"
        _ -> Right ()
    case mMin of
        Just lo | defVal < lo -> Left "Integer default value is below minimum"
        _                     -> Right ()
    case mMax of
        Just hi | defVal > hi -> Left "Integer default value exceeds maximum"
        _                     -> Right ()
validateParamType (ParamBool _) = Right ()
validateParamType (ParamText defVal maxLen _)
    | maxLen <= 0 =
        Left "Text parameter maxLength must be positive"
    | maxLen > maxExtensionParamValueLength =
        Left "Text parameter maxLength exceeds maxExtensionParamValueLength"
    | Txt.any (== '\0') defVal =
        Left "Text parameter default value must not contain NUL characters"
    | Txt.length defVal > maxLen =
        Left "Text parameter default value exceeds maxLength"
    | otherwise =
        Right ()
