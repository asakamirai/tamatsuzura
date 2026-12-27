{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE LambdaCase            #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | ブラウザ表示設定・端末固有レイアウト設定・アイドル自動保存間隔の型定義と JSON コーデック。
-- サーバ同期対象の端末共通 12 項目 ('SyncedDisplayPrefs') と端末固有 13 項目 ('DeviceLayoutPrefs') を
-- 型レベルで分離し、ログアウト時のゲスト基準復元やマルチ端末設定同期を安全に扱う。
module TamaTsuzura.Client.OfflineSync.Settings
    ( -- * エディタ表示・インスペクタ・レイアウト・自動保存設定型
      EditorViewMode(..)
    , InspectorTab(..)
    , LayoutDensity(..)
    , ExtQuickBarMode(..)
    , MobileToolbarPosition(..)
    , IdleAutoSaveInterval(..)
    , SyncedDisplayPrefs
    , DeviceLayoutPrefs(..)
    , DisplaySettings(..)
      -- * 既定値・クランプ・変換・抽出操作
    , minSplitRatioPercent
    , maxSplitRatioPercent
    , defaultSplitRatioPercent
    , clampSplitRatioPercent
    , defaultSyncedDisplayPrefs
    , defaultDeviceLayoutPrefs
    , defaultDisplaySettings
    , idleAutoSaveIntervalMs
    , encodeIdleAutoSaveInterval
    , decodeIdleAutoSaveInterval
    , extractSyncedDisplaySettings
    , applySyncedDisplaySettings
    , resetSyncedDisplayToBaseline
      -- * JSON シリアライズ / デシリアライズ
    , encodeDisplaySettingsJson
    , defaultDisplaySettingsFallbackJson
    , decodeDisplaySettingsJson
      -- * 共通表示設定型の再エクスポート
    , ThemeMode(..)
    , UiLocale(..)
    , resolveUiLocale
    , EditorFontSize(..)
    , EditorFontFamily(..)
    , EditorLineHeight(..)
    , EditorContentWidth(..)
    , PreviewWritingDirection(..)
    , SyncedDisplaySettings(..)
    ) where

import           Data.Aeson                      (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                      as Aeson
import qualified Data.Aeson.Key                  as AesonKey
import qualified Data.Aeson.Types                as AesonTypes
import qualified Data.ByteString.Lazy            as LazyBS
import           Data.Either                     (fromRight)
import           Data.Maybe                      (fromMaybe)
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import qualified Data.Text.Encoding              as TxtEnc
import           TamaTsuzura.Client.EditorBridge
    ( defaultReadingSpeedCpm
    , sanitizeReadingSpeedCpm
    )
import           TamaTsuzura.Client.FileTransfer
    ( ExportConversionOptions
    , defaultExportConversionOptions
    )
import           TamaTsuzura.Common.Display
    ( EditorContentWidth(..)
    , EditorFontFamily(..)
    , EditorFontSize(..)
    , EditorLineHeight(..)
    , PreviewWritingDirection(..)
    , ThemeMode(..)
    , UiLocale(..)
    , parseEditorContentWidth
    , parseEditorFontFamily
    , parseEditorFontSize
    , parseEditorLineHeight
    , parsePreviewWritingDirection
    , parseThemeMode
    , parseUiLocale
    , resolveUiLocale
    )
import           TamaTsuzura.Common.Preferences
    ( SyncedDisplaySettings(..)
    , defaultSyncedDisplaySettings
    )

-- | エディタ領域の表示モード。
data EditorViewMode
    = ModeEdit
      -- ^ エディタ単体表示 (既定値)
    | ModeSplit
      -- ^ エディタ + Markdown プレビューの左右分割表示 (広幅画面向け)
    | ModePreview
      -- ^ Markdown プレビュー単体表示
    deriving (Eq)

instance ToJSON EditorViewMode where
    toJSON ModeEdit    = Aeson.String "edit"
    toJSON ModeSplit   = Aeson.String "split"
    toJSON ModePreview = Aeson.String "preview"

instance FromJSON EditorViewMode where
    parseJSON = Aeson.withText "EditorViewMode" $ \case
        "edit"    -> pure ModeEdit
        "split"   -> pure ModeSplit
        "preview" -> pure ModePreview
        other     -> fail ("Unknown EditorViewMode: " <> Txt.unpack other)

-- | 共通文書インスペクタドロワー（M78 RF-UI-03）のタブ識別子。
-- 3 系統の文書コンテキスト補助 UI を単一 @Maybe InspectorTab@ へ排他統合する。
data InspectorTab
    = InspectorOutline
      -- ^ ライブアウトライン（Markdown 見出し一覧・章別文字数・現在位置強調）
    | InspectorOrganize
      -- ^ 整理・バックリンク（形式・フォルダ・タグ候補チップ・バックリンク一覧）
    | InspectorDiagnostics
      -- ^ 校正診断（診断結果一覧・ジャンプ・個別／一括 Quick Fix）
    deriving (Eq, Ord, Enum, Bounded)

instance ToJSON InspectorTab where
    toJSON InspectorOutline     = Aeson.String "outline"
    toJSON InspectorOrganize    = Aeson.String "organize"
    toJSON InspectorDiagnostics = Aeson.String "diagnostics"

instance FromJSON InspectorTab where
    parseJSON = Aeson.withText "InspectorTab" $ \case
        "outline"     -> pure InspectorOutline
        "organize"    -> pure InspectorOrganize
        "diagnostics" -> pure InspectorDiagnostics
        other         -> fail ("Unknown InspectorTab: " <> Txt.unpack other)

-- | UI レイアウト密度設定 (小型画面向け上部メニューのコンパクト化制御)。
data LayoutDensity
    = DensityAuto
      -- ^ 狭い画面幅 (600px 以下) のみコンパクト表示、広幅は標準表示
    | DensityStandard
      -- ^ 画面幅を問わず標準レイアウトを維持
    | DensityCompact
      -- ^ 画面幅を問わずコンパクトレイアウトを適用
    deriving (Eq)

instance ToJSON LayoutDensity where
    toJSON DensityAuto     = Aeson.String "auto"
    toJSON DensityStandard = Aeson.String "standard"
    toJSON DensityCompact  = Aeson.String "compact"

instance FromJSON LayoutDensity where
    parseJSON = Aeson.withText "LayoutDensity" $ \case
        "auto"     -> pure DensityAuto
        "standard" -> pure DensityStandard
        "compact"  -> pure DensityCompact
        _          -> pure DensityAuto

-- | エディタ下段の拡張クイックバー表示モード。
data ExtQuickBarMode
    = ExtQuickBarAuto
      -- ^ 狭幅コンパクト時は折りたたみ、広幅・標準時は展開
    | ExtQuickBarExpanded
      -- ^ 画面幅・レイアウト密度を問わず展開
    | ExtQuickBarCollapsed
      -- ^ 画面幅・レイアウト密度を問わず折りたたみ
    deriving (Eq)

instance ToJSON ExtQuickBarMode where
    toJSON ExtQuickBarAuto      = Aeson.String "auto"
    toJSON ExtQuickBarExpanded  = Aeson.String "expanded"
    toJSON ExtQuickBarCollapsed = Aeson.String "collapsed"

instance FromJSON ExtQuickBarMode where
    parseJSON = Aeson.withText "ExtQuickBarMode" $ \case
        "auto"      -> pure ExtQuickBarAuto
        "expanded"  -> pure ExtQuickBarExpanded
        "collapsed" -> pure ExtQuickBarCollapsed
        _           -> pure ExtQuickBarAuto

-- | スマートフォン狭幅 (@\< 900px@) 向けエディタ操作バーの配置設定。
data MobileToolbarPosition
    = ToolbarTop
      -- ^ 従来の上部配置 (既定)
    | ToolbarBottomRight
      -- ^ 画面最下段の固定ドックへ配置 (右手片手操作向け)
    | ToolbarBottomLeft
      -- ^ 画面最下段の固定ドックへ配置 (左手片手操作向け・左右ミラー)
    deriving (Eq)

instance ToJSON MobileToolbarPosition where
    toJSON ToolbarTop         = Aeson.String "top"
    toJSON ToolbarBottomRight = Aeson.String "bottom-right"
    toJSON ToolbarBottomLeft  = Aeson.String "bottom-left"

instance FromJSON MobileToolbarPosition where
    parseJSON = Aeson.withText "MobileToolbarPosition" $ \case
        "top"          -> pure ToolbarTop
        "bottom-right" -> pure ToolbarBottomRight
        "bottom-left"  -> pure ToolbarBottomLeft
        _              -> pure ToolbarTop

-- | 分割ペイン幅比率 (%) の最小値。
minSplitRatioPercent :: Int
minSplitRatioPercent = 20

-- | 分割ペイン幅比率 (%) の最大値。
maxSplitRatioPercent :: Int
maxSplitRatioPercent = 80

-- | 分割ペイン幅比率 (%) の既定値 (50:50)。
defaultSplitRatioPercent :: Int
defaultSplitRatioPercent = 50

-- | 分割ペイン幅比率 (%) を安全範囲 (@20..80@) へクランプする。
clampSplitRatioPercent :: Int -> Int
clampSplitRatioPercent = min maxSplitRatioPercent . max minSplitRatioPercent

-- | サーバ同期およびログアウト時のゲスト基準復元対象となる端末共通表示設定 (12 項目)。
type SyncedDisplayPrefs = SyncedDisplaySettings

-- | 既定の端末共通表示設定 ('SyncedDisplayPrefs')。
defaultSyncedDisplayPrefs :: SyncedDisplayPrefs
defaultSyncedDisplayPrefs = defaultSyncedDisplaySettings

-- | 端末固有のレイアウト・一時 UI 開閉・ローカル動作設定 (13 項目)。
-- サーバ同期およびログアウト時のゲスト基準スクラブの対象外とし、型構造レベルで同期設定と明確に分離する (M78 RF-UI-05)。
data DeviceLayoutPrefs = DeviceLayoutPrefs
    { layoutDensity           :: !LayoutDensity
      -- ^ UI レイアウト密度 (小型画面向けコンパクト化)
    , mdHelperCollapsed       :: !Bool
      -- ^ Markdown 入力補助バーを折りたたんでいるか
    , extQuickBarMode         :: !ExtQuickBarMode
      -- ^ エディタ下段の拡張クイックバー表示モード (自動／展開／折りたたみ)
    , mobileToolbarPosition   :: !MobileToolbarPosition
      -- ^ スマートフォン狭幅向けエディタ操作バーの配置 (上部／下部・右手／下部・左手)
    , sidebarCollapsed        :: !Bool
      -- ^ デスクトップ広幅 (@>= 900px@) で文書一覧サイドバーを折りたたんでいるか (既定 'False')
    , splitRatioPercent       :: !Int
      -- ^ 分割表示時のエディタペイン幅比率 (@20..80@、既定 @50@)
    , syncDisplaySettings     :: !Bool
      -- ^ 端末共通の表示設定 (12 項目) をマルチ端末間でサーバ同期するか (端末固有オプトアウト設定、既定 'True')
    , rememberDocViewMode     :: !Bool
      -- ^ 文書ごとのプレビュー状態 (編集・分割・閲覧) を端末ローカルに記憶するか (端末固有設定、既定 'True')
    , markdownGfmBreaks       :: !Bool
      -- ^ Markdown 段落内の単一改行を @\<br\>@ として描画するか (既定 'False' で CJK 文字間スペース抑止)
    , verticalParagraphIndent :: !Bool
      -- ^ 縦書きプレビュー時に各段落の先頭を 1 字下げ表示するか (端末ローカル設定、既定 'False')
    , readingSpeedCpm         :: !Int
      -- ^ 推定読了時間の算出速度 (文字/分、端末ローカル設定、@200..1200@、既定 @500@)
    , lastExportOptions       :: !ExportConversionOptions
      -- ^ 形式変換エクスポートモーダルで前回選択したオプション (端末ローカル設定)
    , idleAutoSaveInterval    :: !IdleAutoSaveInterval
      -- ^ オプトインのアイドル自動保存間隔 (端末ローカル設定、既定 'IdleAutoSaveOff' で明示的保存モデルを維持)
    } deriving (Eq)

-- | ブラウザ単位で永続化する表示設定全体 ('SyncedDisplayPrefs' 12 項目と 'DeviceLayoutPrefs' 13 項目の合成)。
data DisplaySettings = DisplaySettings
    { synced :: !SyncedDisplayPrefs
      -- ^ サーバ同期・ログアウト時ゲスト復元対象の端末共通表示設定 (12 項目)
    , device :: !DeviceLayoutPrefs
      -- ^ 端末固有のレイアウト・挙動設定 (13 項目、ログアウト時も保持)
    } deriving (Eq)

-- | オプトインのアイドル自動保存間隔 (M68 Phase 2)。
-- 'REQUIREMENTS.md' の明示的保存モデルを既定として厳守するため、既定値は常に 'IdleAutoSaveOff' とする。
data IdleAutoSaveInterval
    = IdleAutoSaveOff
      -- ^ 無効 (既定: 明示的保存のみ)
    | IdleAutoSave30s
      -- ^ 最後の編集から 30 秒アイドル後に自動保存
    | IdleAutoSave60s
      -- ^ 最後の編集から 60 秒アイドル後に自動保存
    | IdleAutoSave120s
      -- ^ 最後の編集から 2 分 (120 秒) アイドル後に自動保存
    deriving (Eq, Ord, Enum, Bounded)

-- | 'IdleAutoSaveInterval' をミリ秒へ変換する ('IdleAutoSaveOff' は 'Nothing')。
idleAutoSaveIntervalMs :: IdleAutoSaveInterval -> Maybe Int
idleAutoSaveIntervalMs IdleAutoSaveOff  = Nothing
idleAutoSaveIntervalMs IdleAutoSave30s  = Just 30000
idleAutoSaveIntervalMs IdleAutoSave60s  = Just 60000
idleAutoSaveIntervalMs IdleAutoSave120s = Just 120000

-- | 'IdleAutoSaveInterval' を永続化用文字列へ変換する。
encodeIdleAutoSaveInterval :: IdleAutoSaveInterval -> Text
encodeIdleAutoSaveInterval IdleAutoSaveOff  = "off"
encodeIdleAutoSaveInterval IdleAutoSave30s  = "30s"
encodeIdleAutoSaveInterval IdleAutoSave60s  = "60s"
encodeIdleAutoSaveInterval IdleAutoSave120s = "120s"

-- | 永続化用文字列から 'IdleAutoSaveInterval' を復元する (未知値は安全側 'IdleAutoSaveOff' へフォールバック)。
decodeIdleAutoSaveInterval :: Text -> IdleAutoSaveInterval
decodeIdleAutoSaveInterval "30s"  = IdleAutoSave30s
decodeIdleAutoSaveInterval "60s"  = IdleAutoSave60s
decodeIdleAutoSaveInterval "120s" = IdleAutoSave120s
decodeIdleAutoSaveInterval _      = IdleAutoSaveOff

instance ToJSON IdleAutoSaveInterval where
    toJSON = Aeson.String . encodeIdleAutoSaveInterval

instance FromJSON IdleAutoSaveInterval where
    parseJSON = Aeson.withText "IdleAutoSaveInterval" (pure . decodeIdleAutoSaveInterval)

-- | 既定の端末固有レイアウト・挙動設定 ('DeviceLayoutPrefs')。
defaultDeviceLayoutPrefs :: DeviceLayoutPrefs
defaultDeviceLayoutPrefs = DeviceLayoutPrefs
    { layoutDensity           = DensityAuto
    , mdHelperCollapsed       = False
    , extQuickBarMode         = ExtQuickBarAuto
    , mobileToolbarPosition   = ToolbarTop
    , sidebarCollapsed        = False
    , splitRatioPercent       = defaultSplitRatioPercent
    , syncDisplaySettings     = True
    , rememberDocViewMode     = True
    , markdownGfmBreaks       = False
    , verticalParagraphIndent = False
    , readingSpeedCpm         = defaultReadingSpeedCpm
    , lastExportOptions       = defaultExportConversionOptions
    , idleAutoSaveInterval    = IdleAutoSaveOff
    }

-- | 既定の表示設定 ('defaultSyncedDisplayPrefs' + 'defaultDeviceLayoutPrefs')。
defaultDisplaySettings :: DisplaySettings
defaultDisplaySettings = DisplaySettings
    { synced = defaultSyncedDisplayPrefs
    , device = defaultDeviceLayoutPrefs
    }

-- | 'DisplaySettings' からマルチ端末同期対象となる端末共通 12 項目 ('SyncedDisplayPrefs') を抽出する。
extractSyncedDisplaySettings :: DisplaySettings -> SyncedDisplaySettings
extractSyncedDisplaySettings ds = ds.synced

-- | サーバまたはユーザー別 IndexedDB の端末共通 12 項目 ('SyncedDisplaySettings') を
-- 現在の 'DisplaySettings' へ適用する。端末固有レイアウト・挙動項目 ('device') は一切変更しない。
applySyncedDisplaySettings :: SyncedDisplaySettings -> DisplaySettings -> DisplaySettings
applySyncedDisplaySettings sd ds = ds { synced = sd }

-- | ログアウト・アカウント切替・401 失効時に、端末固有項目 ('device') を保持したまま
-- ユーザー固有の同期済み 12 項目 ('synced') だけを未ログイン時ゲスト基準設定へ安全に復元する。
resetSyncedDisplayToBaseline :: DisplaySettings -> DisplaySettings -> DisplaySettings
resetSyncedDisplayToBaseline guestBaseline ds = ds { synced = guestBaseline.synced }

-- | 端末共通表示設定 ('SyncedDisplayPrefs') を JSON オブジェクト値へエンコードする。
encodeSyncedDisplayPrefsValue :: SyncedDisplayPrefs -> Aeson.Value
encodeSyncedDisplayPrefsValue sd = Aeson.object
    [ "theme"                   Aeson..= sd.theme
    , "fontSize"                Aeson..= sd.fontSize
    , "fontFamily"              Aeson..= sd.fontFamily
    , "lineHeight"              Aeson..= sd.lineHeight
    , "contentWidth"            Aeson..= sd.contentWidth
    , "showLineNumbers"         Aeson..= sd.showLineNumbers
    , "lineWrapping"            Aeson..= sd.lineWrapping
    , "typewriterScroll"        Aeson..= sd.typewriterScroll
    , "showInvisibles"          Aeson..= sd.showInvisibles
    , "scrollSyncEnabled"       Aeson..= sd.scrollSyncEnabled
    , "previewWritingDirection" Aeson..= sd.previewWritingDirection
    , "locale"                  Aeson..= sd.locale
    ]

-- | JSON オブジェクトから端末共通表示設定 ('SyncedDisplayPrefs') を復元する。
-- 各項目の欠損や未知値は安全に既定値へフォールバックする。
parseSyncedDisplayPrefsObject :: Aeson.Object -> AesonTypes.Parser SyncedDisplayPrefs
parseSyncedDisplayPrefsObject obj =
    SyncedDisplaySettings
        <$> parseEnumField obj "theme"                   parseThemeMode               ThemeSystem
        <*> parseEnumField obj "fontSize"                parseEditorFontSize          FontMedium
        <*> parseEnumField obj "fontFamily"              parseEditorFontFamily        FontFamilyMono
        <*> parseEnumField obj "lineHeight"              parseEditorLineHeight        LineHeightNormal
        <*> parseEnumField obj "contentWidth"            parseEditorContentWidth      ContentWidthFull
        <*> obj Aeson..:? "showLineNumbers"         Aeson..!= True
        <*> obj Aeson..:? "lineWrapping"            Aeson..!= True
        <*> obj Aeson..:? "typewriterScroll"        Aeson..!= False
        <*> obj Aeson..:? "showInvisibles"          Aeson..!= False
        <*> obj Aeson..:? "scrollSyncEnabled"       Aeson..!= True
        <*> parseEnumField obj "previewWritingDirection" parsePreviewWritingDirection WritingHorizontal
        <*> parseEnumField obj "locale"                  parseUiLocale                LocaleAuto
  where
    parseEnumField :: Aeson.Object -> AesonKey.Key -> (Text -> Maybe a) -> a -> AesonTypes.Parser a
    parseEnumField o key parser defVal = do
        mRaw <- o Aeson..:? key
        pure (maybe defVal (fromMaybe defVal . parser) mRaw)

instance ToJSON DeviceLayoutPrefs where
    toJSON dev = Aeson.object
        [ "layoutDensity"           Aeson..= dev.layoutDensity
        , "mdHelperCollapsed"       Aeson..= dev.mdHelperCollapsed
        , "extQuickBarMode"         Aeson..= dev.extQuickBarMode
        , "mobileToolbarPosition"   Aeson..= dev.mobileToolbarPosition
        , "sidebarCollapsed"        Aeson..= dev.sidebarCollapsed
        , "splitRatioPercent"       Aeson..= clampSplitRatioPercent dev.splitRatioPercent
        , "syncDisplaySettings"     Aeson..= dev.syncDisplaySettings
        , "rememberDocViewMode"     Aeson..= dev.rememberDocViewMode
        , "markdownGfmBreaks"       Aeson..= dev.markdownGfmBreaks
        , "verticalParagraphIndent" Aeson..= dev.verticalParagraphIndent
        , "readingSpeedCpm"         Aeson..= sanitizeReadingSpeedCpm dev.readingSpeedCpm
        , "lastExportOptions"       Aeson..= dev.lastExportOptions
        , "idleAutoSaveInterval"    Aeson..= dev.idleAutoSaveInterval
        ]

    toEncoding dev = Aeson.pairs
        (  "layoutDensity"           Aeson..= dev.layoutDensity
        <> "mdHelperCollapsed"       Aeson..= dev.mdHelperCollapsed
        <> "extQuickBarMode"         Aeson..= dev.extQuickBarMode
        <> "mobileToolbarPosition"   Aeson..= dev.mobileToolbarPosition
        <> "sidebarCollapsed"        Aeson..= dev.sidebarCollapsed
        <> "splitRatioPercent"       Aeson..= clampSplitRatioPercent dev.splitRatioPercent
        <> "syncDisplaySettings"     Aeson..= dev.syncDisplaySettings
        <> "rememberDocViewMode"     Aeson..= dev.rememberDocViewMode
        <> "markdownGfmBreaks"       Aeson..= dev.markdownGfmBreaks
        <> "verticalParagraphIndent" Aeson..= dev.verticalParagraphIndent
        <> "readingSpeedCpm"         Aeson..= sanitizeReadingSpeedCpm dev.readingSpeedCpm
        <> "lastExportOptions"       Aeson..= dev.lastExportOptions
        <> "idleAutoSaveInterval"    Aeson..= dev.idleAutoSaveInterval
        )

instance FromJSON DeviceLayoutPrefs where
    parseJSON = Aeson.withObject "DeviceLayoutPrefs" $ \ obj ->
        DeviceLayoutPrefs
            <$> obj Aeson..:? "layoutDensity"           Aeson..!= DensityAuto
            <*> obj Aeson..:? "mdHelperCollapsed"       Aeson..!= False
            <*> obj Aeson..:? "extQuickBarMode"         Aeson..!= ExtQuickBarAuto
            <*> obj Aeson..:? "mobileToolbarPosition"   Aeson..!= ToolbarTop
            <*> obj Aeson..:? "sidebarCollapsed"        Aeson..!= False
            <*> (clampSplitRatioPercent <$> (obj Aeson..:? "splitRatioPercent" Aeson..!= defaultSplitRatioPercent))
            <*> obj Aeson..:? "syncDisplaySettings"     Aeson..!= True
            <*> obj Aeson..:? "rememberDocViewMode"     Aeson..!= True
            <*> obj Aeson..:? "markdownGfmBreaks"       Aeson..!= False
            <*> obj Aeson..:? "verticalParagraphIndent" Aeson..!= False
            <*> (sanitizeReadingSpeedCpm <$> (obj Aeson..:? "readingSpeedCpm" Aeson..!= defaultReadingSpeedCpm))
            <*> obj Aeson..:? "lastExportOptions"       Aeson..!= defaultExportConversionOptions
            <*> obj Aeson..:? "idleAutoSaveInterval"    Aeson..!= IdleAutoSaveOff

instance ToJSON DisplaySettings where
    toJSON ds = Aeson.object
        [ "synced" Aeson..= encodeSyncedDisplayPrefsValue ds.synced
        , "device" Aeson..= ds.device
        ]

    toEncoding ds = Aeson.pairs
        (  "synced" Aeson..= encodeSyncedDisplayPrefsValue ds.synced
        <> "device" Aeson..= ds.device
        )

instance FromJSON DisplaySettings where
    parseJSON = Aeson.withObject "DisplaySettings" $ \ obj -> do
        mSyncedVal <- obj Aeson..:? "synced"
        mDeviceVal <- obj Aeson..:? "device"
        parsedSynced <- case mSyncedVal of
            Just (Aeson.Object sObj) -> parseSyncedDisplayPrefsObject sObj
            _                        -> parseSyncedDisplayPrefsObject obj
        parsedDevice <- case mDeviceVal of
            Just dVal@(Aeson.Object _) -> parseJSON dVal
            _                          -> parseJSON (Aeson.Object obj)
        pure DisplaySettings
            { synced = parsedSynced
            , device = parsedDevice
            }

-- | 'DisplaySettings' を JSON 文字列へエンコードする。
encodeDisplaySettingsJson :: DisplaySettings -> Text
encodeDisplaySettingsJson =
    TxtEnc.decodeUtf8Lenient . LazyBS.toStrict . Aeson.encode

-- | JSFFI ブリッジ未接続時の 'DisplaySettings' フォールバック JSON 文字列 (全 25 項目網羅・テスト検証用)。
defaultDisplaySettingsFallbackJson :: Text
defaultDisplaySettingsFallbackJson = encodeDisplaySettingsJson defaultDisplaySettings

-- | JSON 文字列を 'DisplaySettings' へデコードする (不正時は既定値へフォールバック)。
decodeDisplaySettingsJson :: Text -> DisplaySettings
decodeDisplaySettingsJson rawJson =
    fromRight defaultDisplaySettings (Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson))

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show EditorViewMode
deriving instance Show InspectorTab
deriving instance Show LayoutDensity
deriving instance Show ExtQuickBarMode
deriving instance Show MobileToolbarPosition
deriving instance Show IdleAutoSaveInterval
deriving instance Show DeviceLayoutPrefs
deriving instance Show DisplaySettings
#endif
