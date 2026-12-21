{-# LANGUAGE LambdaCase        #-}
{-# LANGUAGE OverloadedStrings #-}

-- | クライアント表示設定とサーバ設定同期 ('TamaTsuzura.Common.Preferences') で共有する
-- 表示設定 Enum 群および UI ロケール型を定義する単一真実源モジュール。
-- 各型の 'FromJSON' は API 境界向けに未知値を厳格拒否し、ローカルキャッシュ向けの寛容デコード用に
-- 純粋な @parse*@ 関数を併設する。
module TamaTsuzura.Common.Display
    ( -- * 表示設定共通 Enum 型 (7 種)
      ThemeMode(..)
    , parseThemeMode
    , EditorFontSize(..)
    , parseEditorFontSize
    , EditorFontFamily(..)
    , parseEditorFontFamily
    , EditorLineHeight(..)
    , parseEditorLineHeight
    , EditorContentWidth(..)
    , parseEditorContentWidth
    , PreviewWritingDirection(..)
    , parsePreviewWritingDirection
    , UiLocale(..)
    , parseUiLocale
      -- * 解決済み UI ロケール型と解決関数
    , ResolvedLocale(..)
    , parseResolvedLocale
    , localeCode
    , parseBrowserLocale
    , resolveUiLocale
    ) where

import           Data.Aeson                (FromJSON(..), FromJSONKey(..), ToJSON(..), ToJSONKey(..))
import qualified Data.Aeson                as Aeson
import qualified Data.Aeson.Types          as AesonTypes
import           Data.Text                 (Text)
import qualified Data.Text                 as Txt
import           TamaTsuzura.Common.ToText (ToText(..))

-- | UI の配色テーマ設定。
data ThemeMode
    = ThemeSystem
      -- ^ OS・ブラウザの配色設定に追従する
    | ThemeLight
      -- ^ 常にライトテーマで表示する
    | ThemeDark
      -- ^ 常にダークテーマで表示する
    | ThemeSepia
      -- ^ 常にセピア（和紙調）テーマで表示する (M70 Phase 2)
    | ThemeHighContrast
      -- ^ 常にハイコントラストテーマで表示する (M70 Phase 2)
    deriving (Eq, Ord, Enum, Bounded)

instance ToText ThemeMode where
    toText ThemeSystem       = "system"
    toText ThemeLight        = "light"
    toText ThemeDark         = "dark"
    toText ThemeSepia        = "sepia"
    toText ThemeHighContrast = "high-contrast"

instance Show ThemeMode where
    show = Txt.unpack . toText

-- | 文字列表現から 'ThemeMode' を解釈する。
parseThemeMode :: Text -> Maybe ThemeMode
parseThemeMode = \case
    "system"        -> Just ThemeSystem
    "light"         -> Just ThemeLight
    "dark"          -> Just ThemeDark
    "sepia"         -> Just ThemeSepia
    "high-contrast" -> Just ThemeHighContrast
    _               -> Nothing

instance ToJSON ThemeMode where
    toJSON = Aeson.String . toText
    toEncoding = toEncoding . toText

instance FromJSON ThemeMode where
    parseJSON = Aeson.withText "ThemeMode" $ \ raw ->
        maybe (fail ("Invalid theme value: " <> Txt.unpack raw)) pure (parseThemeMode raw)

-- | エディタ・プレビュー連動の文字サイズ設定。
data EditorFontSize
    = FontSmall
      -- ^ 小サイズ (14px)
    | FontMedium
      -- ^ 標準サイズ (16px)
    | FontLarge
      -- ^ 大サイズ (18px)
    | FontXLarge
      -- ^ 特大サイズ XL (20px) (M70 Phase 2)
    deriving (Eq, Ord, Enum, Bounded)

instance ToText EditorFontSize where
    toText FontSmall  = "small"
    toText FontMedium = "medium"
    toText FontLarge  = "large"
    toText FontXLarge = "xlarge"

instance Show EditorFontSize where
    show = Txt.unpack . toText

-- | 文字列表現から 'EditorFontSize' を解釈する。
parseEditorFontSize :: Text -> Maybe EditorFontSize
parseEditorFontSize = \case
    "small"  -> Just FontSmall
    "medium" -> Just FontMedium
    "large"  -> Just FontLarge
    "xlarge" -> Just FontXLarge
    _        -> Nothing

instance ToJSON EditorFontSize where
    toJSON = Aeson.String . toText
    toEncoding = toEncoding . toText

instance FromJSON EditorFontSize where
    parseJSON = Aeson.withText "EditorFontSize" $ \ raw ->
        maybe (fail ("Invalid font_size value: " <> Txt.unpack raw)) pure (parseEditorFontSize raw)

-- | エディタおよびプレビューの書体設定。
data EditorFontFamily
    = FontFamilyMono
      -- ^ 等幅フォント (既定、Markdown・コード執筆向け)
    | FontFamilySans
      -- ^ ゴシック体 (メモ・一般文書向け)
    | FontFamilySerif
      -- ^ 明朝体 (小説・日本語長文執筆向け)
    deriving (Eq, Ord, Enum, Bounded)

instance ToText EditorFontFamily where
    toText FontFamilyMono  = "mono"
    toText FontFamilySans  = "sans"
    toText FontFamilySerif = "serif"

instance Show EditorFontFamily where
    show = Txt.unpack . toText

-- | 文字列表現から 'EditorFontFamily' を解釈する。
parseEditorFontFamily :: Text -> Maybe EditorFontFamily
parseEditorFontFamily = \case
    "mono"  -> Just FontFamilyMono
    "sans"  -> Just FontFamilySans
    "serif" -> Just FontFamilySerif
    _       -> Nothing

instance ToJSON EditorFontFamily where
    toJSON = Aeson.String . toText
    toEncoding = toEncoding . toText

instance FromJSON EditorFontFamily where
    parseJSON = Aeson.withText "EditorFontFamily" $ \ raw ->
        maybe (fail ("Invalid font_family value: " <> Txt.unpack raw)) pure (parseEditorFontFamily raw)

-- | エディタおよびプレビューの行間設定。
data EditorLineHeight
    = LineHeightTight
      -- ^ 狭め (1.45)
    | LineHeightNormal
      -- ^ 標準 (1.7、既定)
    | LineHeightRelaxed
      -- ^ 広め (2.0)
    deriving (Eq, Ord, Enum, Bounded)

instance ToText EditorLineHeight where
    toText LineHeightTight   = "tight"
    toText LineHeightNormal  = "normal"
    toText LineHeightRelaxed = "relaxed"

instance Show EditorLineHeight where
    show = Txt.unpack . toText

-- | 文字列表現から 'EditorLineHeight' を解釈する。
parseEditorLineHeight :: Text -> Maybe EditorLineHeight
parseEditorLineHeight = \case
    "tight"   -> Just LineHeightTight
    "normal"  -> Just LineHeightNormal
    "relaxed" -> Just LineHeightRelaxed
    _         -> Nothing

instance ToJSON EditorLineHeight where
    toJSON = Aeson.String . toText
    toEncoding = toEncoding . toText

instance FromJSON EditorLineHeight where
    parseJSON = Aeson.withText "EditorLineHeight" $ \ raw ->
        maybe (fail ("Invalid line_height value: " <> Txt.unpack raw)) pure (parseEditorLineHeight raw)

-- | エディタおよびプレビューの本文最大幅設定。
data EditorContentWidth
    = ContentWidthFull
      -- ^ ペイン全幅表示 (既定)
    | ContentWidthReadable
      -- ^ 中央寄せ読書幅 (最大 46rem)
    deriving (Eq, Ord, Enum, Bounded)

instance ToText EditorContentWidth where
    toText ContentWidthFull     = "full"
    toText ContentWidthReadable = "readable"

instance Show EditorContentWidth where
    show = Txt.unpack . toText

-- | 文字列表現から 'EditorContentWidth' を解釈する。
parseEditorContentWidth :: Text -> Maybe EditorContentWidth
parseEditorContentWidth = \case
    "full"     -> Just ContentWidthFull
    "readable" -> Just ContentWidthReadable
    _          -> Nothing

instance ToJSON EditorContentWidth where
    toJSON = Aeson.String . toText
    toEncoding = toEncoding . toText

instance FromJSON EditorContentWidth where
    parseJSON = Aeson.withText "EditorContentWidth" $ \ raw ->
        maybe (fail ("Invalid content_width value: " <> Txt.unpack raw)) pure (parseEditorContentWidth raw)

-- | Markdown / テキストプレビューの書字方向設定。
data PreviewWritingDirection
    = WritingHorizontal
      -- ^ 横書き (既定)
    | WritingVertical
      -- ^ 縦書き (@writing-mode: vertical-rl@・小説・日本語文芸向け)
    deriving (Eq, Ord, Enum, Bounded)

instance ToText PreviewWritingDirection where
    toText WritingHorizontal = "horizontal"
    toText WritingVertical   = "vertical"

instance Show PreviewWritingDirection where
    show = Txt.unpack . toText

-- | 文字列表現から 'PreviewWritingDirection' を解釈する。
parsePreviewWritingDirection :: Text -> Maybe PreviewWritingDirection
parsePreviewWritingDirection = \case
    "horizontal" -> Just WritingHorizontal
    "vertical"   -> Just WritingVertical
    _            -> Nothing

instance ToJSON PreviewWritingDirection where
    toJSON = Aeson.String . toText
    toEncoding = toEncoding . toText

instance FromJSON PreviewWritingDirection where
    parseJSON = Aeson.withText "PreviewWritingDirection" $ \ raw ->
        maybe (fail ("Invalid preview_writing_direction value: " <> Txt.unpack raw)) pure (parsePreviewWritingDirection raw)

-- | UI 表示言語設定 (自動 / 日本語 / 英語) (M70 Phase 3)。
data UiLocale
    = LocaleAuto
      -- ^ ブラウザの言語設定に従う（日本語／英語以外は日本語）
    | LocaleJa
      -- ^ 日本語 UI 固定
    | LocaleEn
      -- ^ 英語 UI 固定
    deriving (Eq, Ord, Enum, Bounded)

instance ToText UiLocale where
    toText LocaleAuto = "auto"
    toText LocaleJa   = "ja"
    toText LocaleEn   = "en"

instance Show UiLocale where
    show = Txt.unpack . toText

-- | 文字列表現から 'UiLocale' を解釈する。
parseUiLocale :: Text -> Maybe UiLocale
parseUiLocale = \case
    "auto" -> Just LocaleAuto
    "ja"   -> Just LocaleJa
    "en"   -> Just LocaleEn
    _      -> Nothing

instance ToJSON UiLocale where
    toJSON = Aeson.String . toText
    toEncoding = toEncoding . toText

instance FromJSON UiLocale where
    parseJSON = Aeson.withText "UiLocale" $ \ raw ->
        maybe (fail ("Invalid locale value: " <> Txt.unpack raw)) pure (parseUiLocale raw)

-- | 解決済みの実 UI ロケール。
-- クライアント UI および拡張機能 ('TamaTsuzura.ExtensionApi') 双方で共有する。
data ResolvedLocale
    = ResolvedLocaleJa
      -- ^ 日本語（既定・フォールバック先）
    | ResolvedLocaleEn
      -- ^ 英語
    deriving (Eq, Ord, Enum, Bounded)

instance ToText ResolvedLocale where
    toText ResolvedLocaleJa = "ja"
    toText ResolvedLocaleEn = "en"

instance Show ResolvedLocale where
    show = Txt.unpack . toText

-- | 厳密なロケールコード (@"ja"@ / @"en"@) から 'ResolvedLocale' を解釈する。
parseResolvedLocale :: Text -> Maybe ResolvedLocale
parseResolvedLocale = \case
    "ja" -> Just ResolvedLocaleJa
    "en" -> Just ResolvedLocaleEn
    _    -> Nothing

instance ToJSON ResolvedLocale where
    toJSON = Aeson.String . toText
    toEncoding = toEncoding . toText

instance FromJSON ResolvedLocale where
    parseJSON = Aeson.withText "ResolvedLocale" $ \ raw ->
        maybe (fail ("Invalid resolved locale: " <> Txt.unpack raw)) pure (parseResolvedLocale raw)

instance ToJSONKey ResolvedLocale where
    toJSONKey = AesonTypes.toJSONKeyText toText

instance FromJSONKey ResolvedLocale where
    fromJSONKey = AesonTypes.FromJSONKeyTextParser $ \ raw ->
        maybe (fail ("Invalid resolved locale key: " <> Txt.unpack raw)) pure (parseResolvedLocale raw)

-- | 'ResolvedLocale' に対応する BCP-47 言語コードを返す (@"ja"@ / @"en"@)。
localeCode :: ResolvedLocale -> Text
localeCode = toText

-- | ブラウザから取得したロケール文字列（例: @"en-US"@, @"ja-JP"@）を 'ResolvedLocale' へ正規化する。
-- 日本語優先設計のため、@"en"@ / @"en-*"@ / @"en_*"@ 以外は 'ResolvedLocaleJa' へフォールバックする。
parseBrowserLocale :: Text -> ResolvedLocale
parseBrowserLocale raw =
    let norm :: Text
        norm = Txt.toLower (Txt.strip raw)
    in  if norm == "en" || Txt.isPrefixOf "en-" norm || Txt.isPrefixOf "en_" norm
            then ResolvedLocaleEn
            else ResolvedLocaleJa

-- | ユーザー選択 ('UiLocale') とブラウザ検出ロケールから解決済みロケールを算出する。
resolveUiLocale :: UiLocale -> ResolvedLocale -> ResolvedLocale
resolveUiLocale LocaleAuto browserLoc = browserLoc
resolveUiLocale LocaleJa   _          = ResolvedLocaleJa
resolveUiLocale LocaleEn   _          = ResolvedLocaleEn
