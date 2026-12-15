{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE LambdaCase            #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE ScopedTypeVariables   #-}

module TamaTsuzura.Common.Preferences
    ( -- * 同期対象表示設定型 (端末共通 12 項目)
      SyncedThemeMode(..)
    , SyncedFontSize(..)
    , SyncedFontFamily(..)
    , SyncedLineHeight(..)
    , SyncedContentWidth(..)
    , SyncedWritingDirection(..)
    , SyncedUiLocale(..)
    , SyncedDisplaySettings(..)
    , defaultSyncedDisplaySettings
      -- * ユーザー設定同期 DTO
    , SavedSearch(..)
    , UserPreferencesPayload(..)
    , emptyUserPreferencesPayload
    , UserPreferencesResponse(..)
    , UpdateUserPreferencesRequest(..)
      -- * 文書別カーソル位置同期 DTO
    , SyncedCursorPosition(..)
    , CursorPositionsResponse(..)
    , BatchUpsertCursorsRequest(..)
    , BatchUpsertCursorsResponse(..)
      -- * 上限・境界定数
    , maxUserPreferencesBytes
    , maxEnabledExtensionsCount
    , maxExtensionIdLength
    , maxExtensionParamCommands
    , maxExtensionParamsPerCommand
    , maxExtensionParamKeyLength
    , maxExtensionParamValueLength
    , maxCustomShortcutsCount
    , maxShortcutTargetLength
    , maxShortcutChordLength
    , maxMacroSlotsCount
    , maxWritingGoalsCount
    , maxSavedSearchesCount
    , maxSavedSearchIdLength
    , maxSavedSearchNameLength
    , maxQuickBarCommandsCount
    , maxSaveHookCommandsCount
    , minWritingGoalValue
    , maxWritingGoalValue
    , maxCursorSyncBatchSize
    , maxStoredUserCursors
    , maxCursorOffsetValue
    , maxScrollTopValue
      -- * 純粋バリデーション・正規化・3-way マージ
    , encodeUserPreferencesCanonicalText
    , validateUserPreferencesPayload
    , validateUpdateUserPreferencesRequest
    , validateBatchUpsertCursorsRequest
    , mergeSyncedDisplaySettings
    , mergeUserPreferencesPayload
    ) where

import           Control.Applicative         ((<|>))
import           Control.Monad               (when)
import           Data.Aeson                  (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                  as Aeson
import qualified Data.Aeson.Key              as AesonKey
import qualified Data.Aeson.KeyMap           as AesonKeyMap
import qualified Data.Aeson.Text             as AesonText
import           Data.Aeson.Types            (Pair)
import qualified Data.Aeson.Types            as AesonTypes
import qualified Data.Char                   as Char
import           Data.Map.Strict             (Map)
import qualified Data.Map.Strict             as Map
import           Data.Maybe                  (fromMaybe, isJust, mapMaybe)
import           Data.Set                    (Set)
import qualified Data.Set                    as Set
import           Data.Text                   (Text)
import qualified Data.Text                   as Txt
import qualified Data.Text.Foreign           as TxtForeign
import qualified Data.Text.Lazy              as TxtLazy
import           Data.Time.Clock             (UTCTime)
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , DocumentSortOrder
    , TagFilterMode(..)
    , defaultTagFilterMode
    )
import           TamaTsuzura.Common.Document
    ( DocumentFormat
    , DocumentId
    , mkDocumentId
    , mkFolderPath
    , mkTag
    )
import           TamaTsuzura.Common.ToText   (ToText(..))
import           TamaTsuzura.Common.Validation
    ( maxSearchQueryLength
    , maxTagsPerDocument
    )

-- | 端末間で同期する配色テーマ設定。
data SyncedThemeMode
    = SyncedThemeSystem
      -- ^ OS・ブラウザ配色へ追従
    | SyncedThemeLight
      -- ^ ライトテーマ固定
    | SyncedThemeDark
      -- ^ ダークテーマ固定
    | SyncedThemeSepia
      -- ^ セピア（和紙調）テーマ固定 (M70 Phase 2)
    | SyncedThemeHighContrast
      -- ^ ハイコントラストテーマ固定 (M70 Phase 2)
    deriving (Eq, Ord, Enum, Bounded, Show)

instance ToJSON SyncedThemeMode where
    toJSON SyncedThemeSystem       = Aeson.String "system"
    toJSON SyncedThemeLight        = Aeson.String "light"
    toJSON SyncedThemeDark         = Aeson.String "dark"
    toJSON SyncedThemeSepia        = Aeson.String "sepia"
    toJSON SyncedThemeHighContrast = Aeson.String "high-contrast"

instance FromJSON SyncedThemeMode where
    parseJSON = Aeson.withText "SyncedThemeMode" $ \case
        "system"        -> pure SyncedThemeSystem
        "light"         -> pure SyncedThemeLight
        "dark"          -> pure SyncedThemeDark
        "sepia"         -> pure SyncedThemeSepia
        "high-contrast" -> pure SyncedThemeHighContrast
        other           -> fail ("Invalid theme value: " <> Txt.unpack other)

-- | 端末間で同期するエディタ・プレビュー連動文字サイズ設定。
data SyncedFontSize
    = SyncedFontSmall
      -- ^ 小サイズ (14px)
    | SyncedFontMedium
      -- ^ 標準サイズ (16px)
    | SyncedFontLarge
      -- ^ 大サイズ (18px)
    | SyncedFontXLarge
      -- ^ 特大サイズ XL (20px) (M70 Phase 2)
    deriving (Eq, Ord, Enum, Bounded, Show)

instance ToJSON SyncedFontSize where
    toJSON SyncedFontSmall  = Aeson.String "small"
    toJSON SyncedFontMedium = Aeson.String "medium"
    toJSON SyncedFontLarge  = Aeson.String "large"
    toJSON SyncedFontXLarge = Aeson.String "xlarge"

instance FromJSON SyncedFontSize where
    parseJSON = Aeson.withText "SyncedFontSize" $ \case
        "small"  -> pure SyncedFontSmall
        "medium" -> pure SyncedFontMedium
        "large"  -> pure SyncedFontLarge
        "xlarge" -> pure SyncedFontXLarge
        other    -> fail ("Invalid font_size value: " <> Txt.unpack other)

-- | 端末間で同期する書体設定。
data SyncedFontFamily
    = SyncedFontMono
      -- ^ 等幅フォント
    | SyncedFontSans
      -- ^ ゴシック体
    | SyncedFontSerif
      -- ^ 明朝体
    deriving (Eq, Ord, Enum, Bounded, Show)

instance ToJSON SyncedFontFamily where
    toJSON SyncedFontMono  = Aeson.String "mono"
    toJSON SyncedFontSans  = Aeson.String "sans"
    toJSON SyncedFontSerif = Aeson.String "serif"

instance FromJSON SyncedFontFamily where
    parseJSON = Aeson.withText "SyncedFontFamily" $ \case
        "mono"  -> pure SyncedFontMono
        "sans"  -> pure SyncedFontSans
        "serif" -> pure SyncedFontSerif
        other   -> fail ("Invalid font_family value: " <> Txt.unpack other)

-- | 端末間で同期する行間設定。
data SyncedLineHeight
    = SyncedLineTight
      -- ^ 狭め (1.45)
    | SyncedLineNormal
      -- ^ 標準 (1.7)
    | SyncedLineRelaxed
      -- ^ 広め (2.0)
    deriving (Eq, Ord, Enum, Bounded, Show)

instance ToJSON SyncedLineHeight where
    toJSON SyncedLineTight   = Aeson.String "tight"
    toJSON SyncedLineNormal  = Aeson.String "normal"
    toJSON SyncedLineRelaxed = Aeson.String "relaxed"

instance FromJSON SyncedLineHeight where
    parseJSON = Aeson.withText "SyncedLineHeight" $ \case
        "tight"   -> pure SyncedLineTight
        "normal"  -> pure SyncedLineNormal
        "relaxed" -> pure SyncedLineRelaxed
        other     -> fail ("Invalid line_height value: " <> Txt.unpack other)

-- | 端末間で同期する本文最大幅設定。
data SyncedContentWidth
    = SyncedWidthFull
      -- ^ ペイン全幅表示
    | SyncedWidthReadable
      -- ^ 中央寄せ読書幅 (最大 46rem)
    deriving (Eq, Ord, Enum, Bounded, Show)

instance ToJSON SyncedContentWidth where
    toJSON SyncedWidthFull     = Aeson.String "full"
    toJSON SyncedWidthReadable = Aeson.String "readable"

instance FromJSON SyncedContentWidth where
    parseJSON = Aeson.withText "SyncedContentWidth" $ \case
        "full"     -> pure SyncedWidthFull
        "readable" -> pure SyncedWidthReadable
        other      -> fail ("Invalid content_width value: " <> Txt.unpack other)

-- | 端末間で同期する Markdown プレビューの書字方向設定。
data SyncedWritingDirection
    = SyncedWritingHorizontal
      -- ^ 横書き
    | SyncedWritingVertical
      -- ^ 縦書き (@vertical-rl@)
    deriving (Eq, Ord, Enum, Bounded, Show)

instance ToJSON SyncedWritingDirection where
    toJSON SyncedWritingHorizontal = Aeson.String "horizontal"
    toJSON SyncedWritingVertical   = Aeson.String "vertical"

instance FromJSON SyncedWritingDirection where
    parseJSON = Aeson.withText "SyncedWritingDirection" $ \case
        "horizontal" -> pure SyncedWritingHorizontal
        "vertical"   -> pure SyncedWritingVertical
        other        -> fail ("Invalid preview_writing_direction value: " <> Txt.unpack other)

-- | 端末間で同期する UI 表示言語設定 (M70 Phase 3)。
data SyncedUiLocale
    = SyncedLocaleAuto
      -- ^ ブラウザ言語設定に従う（未一致時は日本語）
    | SyncedLocaleJa
      -- ^ 日本語固定
    | SyncedLocaleEn
      -- ^ 英語固定
    deriving (Eq, Ord, Enum, Bounded, Show)

instance ToJSON SyncedUiLocale where
    toJSON SyncedLocaleAuto = Aeson.String "auto"
    toJSON SyncedLocaleJa   = Aeson.String "ja"
    toJSON SyncedLocaleEn   = Aeson.String "en"

instance FromJSON SyncedUiLocale where
    parseJSON = Aeson.withText "SyncedUiLocale" $ \case
        "auto" -> pure SyncedLocaleAuto
        "ja"   -> pure SyncedLocaleJa
        "en"   -> pure SyncedLocaleEn
        other  -> fail ("Invalid locale value: " <> Txt.unpack other)

-- | マルチ端末間で共有する端末共通の表示設定 (12 項目)。
-- スマートフォン／PC 間で誤波及してはならない端末固有レイアウト項目
-- (@layoutDensity@, @mdHelperCollapsed@, @extQuickBarMode@, @mobileToolbarPosition@,
-- @sidebarCollapsed@, @splitRatioPercent@) は意識的に本型から除外する。
data SyncedDisplaySettings = SyncedDisplaySettings
    { theme                   :: !SyncedThemeMode
      -- ^ 配色テーマ
    , fontSize                :: !SyncedFontSize
      -- ^ エディタ・プレビュー連動文字サイズ
    , fontFamily              :: !SyncedFontFamily
      -- ^ 書体
    , lineHeight              :: !SyncedLineHeight
      -- ^ 行間
    , contentWidth            :: !SyncedContentWidth
      -- ^ 本文最大幅
    , showLineNumbers         :: !Bool
      -- ^ エディタ行番号ガター表示
    , lineWrapping            :: !Bool
      -- ^ エディタ長行折り返し
    , typewriterScroll        :: !Bool
      -- ^ タイプライタースクロール
    , showInvisibles          :: !Bool
      -- ^ 不可視文字可視化
    , scrollSyncEnabled       :: !Bool
      -- ^ 分割表示時の双方向スクロール同期
    , previewWritingDirection :: !SyncedWritingDirection
      -- ^ プレビュー書字方向 (横書き / 縦書き)
    , locale                  :: !SyncedUiLocale
      -- ^ UI 表示言語 (自動 / 日本語 / 英語) (M70 Phase 3)
    } deriving (Eq, Show)

-- | 既定の端末共通表示設定。
defaultSyncedDisplaySettings :: SyncedDisplaySettings
defaultSyncedDisplaySettings = SyncedDisplaySettings
    { theme                   = SyncedThemeSystem
    , fontSize                = SyncedFontMedium
    , fontFamily              = SyncedFontMono
    , lineHeight              = SyncedLineNormal
    , contentWidth            = SyncedWidthFull
    , showLineNumbers         = True
    , lineWrapping            = True
    , typewriterScroll        = False
    , showInvisibles          = False
    , scrollSyncEnabled       = True
    , previewWritingDirection = SyncedWritingHorizontal
    , locale                  = SyncedLocaleAuto
    }

instance ToJSON SyncedDisplaySettings where
    toJSON ds = Aeson.object
        [ "theme"                     Aeson..= ds.theme
        , "font_size"                 Aeson..= ds.fontSize
        , "font_family"               Aeson..= ds.fontFamily
        , "line_height"               Aeson..= ds.lineHeight
        , "content_width"             Aeson..= ds.contentWidth
        , "show_line_numbers"         Aeson..= ds.showLineNumbers
        , "line_wrapping"             Aeson..= ds.lineWrapping
        , "typewriter_scroll"         Aeson..= ds.typewriterScroll
        , "show_invisibles"           Aeson..= ds.showInvisibles
        , "scroll_sync_enabled"       Aeson..= ds.scrollSyncEnabled
        , "preview_writing_direction" Aeson..= ds.previewWritingDirection
        , "locale"                    Aeson..= ds.locale
        ]

instance FromJSON SyncedDisplaySettings where
    parseJSON = Aeson.withObject "SyncedDisplaySettings" $ \ obj ->
        SyncedDisplaySettings
            <$> obj Aeson..:! "theme"                     Aeson..!= SyncedThemeSystem
            <*> obj Aeson..:! "font_size"                 Aeson..!= SyncedFontMedium
            <*> obj Aeson..:! "font_family"               Aeson..!= SyncedFontMono
            <*> obj Aeson..:! "line_height"               Aeson..!= SyncedLineNormal
            <*> obj Aeson..:! "content_width"             Aeson..!= SyncedWidthFull
            <*> obj Aeson..:! "show_line_numbers"         Aeson..!= True
            <*> obj Aeson..:! "line_wrapping"             Aeson..!= True
            <*> obj Aeson..:! "typewriter_scroll"         Aeson..!= False
            <*> obj Aeson..:! "show_invisibles"           Aeson..!= False
            <*> obj Aeson..:! "scroll_sync_enabled"       Aeson..!= True
            <*> obj Aeson..:! "preview_writing_direction" Aeson..!= SyncedWritingHorizontal
            <*> obj Aeson..:! "locale"                    Aeson..!= SyncedLocaleAuto

-- | 頻用する複合フィルタ・検索条件を保存して 1 クリックで再適用できる保存済み検索（スマートビュー）。
-- M54 の 'UserPreferencesPayload' 経由でマルチ端末同期および IndexedDB 永続化の対象となる。
data SavedSearch = SavedSearch
    { ssId                :: !Text
      -- ^ 一意な識別子 (1..64 文字、制御文字不可。3-way マージキー)
    , ssName              :: !Text
      -- ^ ユーザー表示名 (1..64 文字、制御文字不可)
    , ssQuery             :: !Text
      -- ^ 検索クエリ文字列 (0..200 文字、制御文字不可)
    , ssTags              :: ![Text]
      -- ^ 絞り込み対象タグ名一覧 ('ssUntagged' が 'True' のときは空へ正規化)
    , ssTagMode           :: !TagFilterMode
      -- ^ 複数タグ結合モード ('TagModeAnd' / 'TagModeOr')
    , ssUntagged          :: !Bool
      -- ^ タグなし文書のみへ絞り込むか
    , ssFolder            :: !(Maybe Text)
      -- ^ 絞り込み対象フォルダパス ('ssUnfoldered' が 'True' のときは 'Nothing' へ正規化)
    , ssUnfoldered        :: !Bool
      -- ^ ルート直下（未分類フォルダなし）文書のみへ絞り込むか
    , ssIncludeSubfolders :: !Bool
      -- ^ フォルダ指定時にサブフォルダを含めるか
    , ssFormat            :: !(Maybe DocumentFormat)
      -- ^ 文書フォーマット絞り込み ('Nothing' で全形式)
    , ssPinned            :: !Bool
      -- ^ ピン留め文書のみへ絞り込むか
    , ssSort              :: !(Maybe DocumentSortOrder)
      -- ^ 並び順 ('Nothing' は現在の並び順または既定を維持)
    } deriving (Eq, Show)

instance ToJSON SavedSearch where
    toJSON ss = Aeson.object
        [ "id"                 Aeson..= ss.ssId
        , "name"               Aeson..= ss.ssName
        , "query"              Aeson..= ss.ssQuery
        , "tags"               Aeson..= ss.ssTags
        , "tag_mode"           Aeson..= ss.ssTagMode
        , "untagged"           Aeson..= ss.ssUntagged
        , "folder"             Aeson..= ss.ssFolder
        , "unfoldered"         Aeson..= ss.ssUnfoldered
        , "include_subfolders" Aeson..= ss.ssIncludeSubfolders
        , "format"             Aeson..= ss.ssFormat
        , "pinned"             Aeson..= ss.ssPinned
        , "sort"               Aeson..= ss.ssSort
        ]

instance FromJSON SavedSearch where
    parseJSON = Aeson.withObject "SavedSearch" $ \ obj ->
        SavedSearch
            <$> obj Aeson..:  "id"
            <*> obj Aeson..:  "name"
            <*> obj Aeson..:! "query"              Aeson..!= ""
            <*> obj Aeson..:! "tags"               Aeson..!= []
            <*> obj Aeson..:! "tag_mode"           Aeson..!= defaultTagFilterMode
            <*> obj Aeson..:! "untagged"           Aeson..!= False
            <*> obj Aeson..:? "folder"
            <*> obj Aeson..:! "unfoldered"         Aeson..!= False
            <*> obj Aeson..:! "include_subfolders" Aeson..!= True
            <*> obj Aeson..:? "format"
            <*> obj Aeson..:! "pinned"             Aeson..!= False
            <*> obj Aeson..:? "sort"

-- | サーバ同期するユーザー別設定ペイロード全体。
-- 端末共通表示設定・拡張設定・カスタムショートカット・キーボードマクロ・文書別目標文字数・保存済み検索を保持する。
data UserPreferencesPayload = UserPreferencesPayload
    { display           :: !(Maybe SyncedDisplaySettings)
      -- ^ 端末共通表示設定 ('Nothing' は未同期・既存端末側設定の尊重を意味する)
    , enabledExtensions :: ![Text]
      -- ^ 有効化された拡張機能 ID 一覧
    , extensionParams   :: !(Map Text (Map Text Text))
      -- ^ コマンド別パラメータ設定 (@"<extId>/<cmdId>" -> paramName -> value@)
    , customShortcuts   :: !(Map Text (Maybe Text))
      -- ^ カスタムショートカットマップ (@target -> Just chord@ / 既定キー無効化は @Nothing@)
    , keyboardMacros    :: !(Maybe Aeson.Value)
      -- ^ 複数スロットのキーボードマクロ JSON オブジェクト (未設定時は 'Nothing')
    , writingGoals      :: !(Map DocumentId Int)
      -- ^ 文書別目標文字数マップ (@1..maxWritingGoalValue@、最大 'maxWritingGoalsCount' 件)
    , savedSearches     :: ![SavedSearch]
      -- ^ 保存済み検索（スマートビュー）一覧 (最大 'maxSavedSearchesCount' 件)
    , quickBarCommands  :: !(Maybe [Text])
      -- ^ 拡張クイックバーのピン留めコマンド順 (@"<extId>/<cmdId>"@、'Nothing' は既定表示、最大 'maxQuickBarCommandsCount' 件)
    , saveHookCommands  :: ![Text]
      -- ^ オプトインの保存前自動整形 (Format on Save) コマンド順 (@"<extId>/<cmdId>"@、既定空、最大 'maxSaveHookCommandsCount' 件)
    } deriving (Eq, Show)

-- | 初期状態 (未設定) のユーザー設定ペイロード。
emptyUserPreferencesPayload :: UserPreferencesPayload
emptyUserPreferencesPayload = UserPreferencesPayload
    { display           = Nothing
    , enabledExtensions = []
    , extensionParams   = Map.empty
    , customShortcuts   = Map.empty
    , keyboardMacros    = Nothing
    , writingGoals      = Map.empty
    , savedSearches     = []
    , quickBarCommands  = Nothing
    , saveHookCommands  = []
    }

instance ToJSON UserPreferencesPayload where
    toJSON p = Aeson.object $
        [ "display"            Aeson..= p.display
        , "enabled_extensions" Aeson..= p.enabledExtensions
        , "extension_params"   Aeson..= p.extensionParams
        , "custom_shortcuts"   Aeson..= p.customShortcuts
        , "keyboard_macros"    Aeson..= p.keyboardMacros
        , "writing_goals"      Aeson..= encodedGoals
        ] <> savedSearchesPair <> quickBarPair <> saveHooksPair
      where
        encodedGoals :: Aeson.Value
        encodedGoals = Aeson.Object $ AesonKeyMap.fromList
            [ (AesonKey.fromText (toText did), Aeson.toJSON goal)
            | (did, goal) <- Map.toList p.writingGoals
            ]

        savedSearchesPair :: [Pair]
        savedSearchesPair
            | null p.savedSearches = []
            | otherwise            = ["saved_searches" Aeson..= p.savedSearches]

        quickBarPair :: [Pair]
        quickBarPair = case p.quickBarCommands of
            Nothing   -> []
            Just cmds -> ["quick_bar_commands" Aeson..= cmds]

        saveHooksPair :: [Pair]
        saveHooksPair
            | null p.saveHookCommands = []
            | otherwise               = ["save_hook_commands" Aeson..= p.saveHookCommands]

instance FromJSON UserPreferencesPayload where
    parseJSON = Aeson.withObject "UserPreferencesPayload" $ \ obj -> do
        mDisp    <- obj Aeson..:? "display"
        exts     <- obj Aeson..:! "enabled_extensions" Aeson..!= []
        params   <- obj Aeson..:! "extension_params"   Aeson..!= Map.empty
        shorts   <- obj Aeson..:! "custom_shortcuts"   Aeson..!= Map.empty
        mMacros  <- obj Aeson..:? "keyboard_macros"
        rawGoals <- obj Aeson..:! "writing_goals"      Aeson..!= (Map.empty :: Map Text Int)
        goals    <- parseGoalsMap rawGoals
        saved    <- obj Aeson..:! "saved_searches"     Aeson..!= []
        mQb      <- obj Aeson..:? "quick_bar_commands"
        hooks    <- obj Aeson..:! "save_hook_commands" Aeson..!= []
        pure UserPreferencesPayload
            { display           = mDisp
            , enabledExtensions = exts
            , extensionParams   = params
            , customShortcuts   = shorts
            , keyboardMacros    = mMacros
            , writingGoals      = goals
            , savedSearches     = saved
            , quickBarCommands  = mQb
            , saveHookCommands  = hooks
            }
      where
        parseGoalsMap :: Map Text Int -> AesonTypes.Parser (Map DocumentId Int)
        parseGoalsMap rawMap =
            Map.fromList <$> traverse parseEntry (Map.toList rawMap)

        parseEntry :: (Text, Int) -> AesonTypes.Parser (DocumentId, Int)
        parseEntry (rawId, goalVal) = case mkDocumentId rawId of
            Left err  -> fail ("Invalid document_id in writing_goals: " <> Txt.unpack (toText err))
            Right did -> pure (did, goalVal)

-- | @GET /api/auth/preferences@ および @PUT /api/auth/preferences@ のレスポンス DTO。
-- 未保存ユーザーでは @version = 0@ かつ @updatedAt = Nothing@ を返す。
data UserPreferencesResponse = UserPreferencesResponse
    { version     :: !Int
      -- ^ 楽観ロック用の単調増加バージョン番号 (0 はサーバ未保存)
    , updatedAt   :: !(Maybe UTCTime)
      -- ^ 最終更新日時 (UTC、未保存時は 'Nothing')
    , preferences :: !UserPreferencesPayload
      -- ^ 同期対象のユーザー設定本体
    } deriving (Eq, Show)

instance ToJSON UserPreferencesResponse where
    toJSON res = Aeson.object
        [ "version"     Aeson..= res.version
        , "updated_at"  Aeson..= res.updatedAt
        , "preferences" Aeson..= res.preferences
        ]

instance FromJSON UserPreferencesResponse where
    parseJSON = Aeson.withObject "UserPreferencesResponse" $ \ obj -> do
        ver <- obj Aeson..: "version"
        if ver < 0
            then fail "version must be non-negative"
            else UserPreferencesResponse ver
                <$> obj Aeson..:? "updated_at"
                <*> obj Aeson..:  "preferences"

-- | @PUT /api/auth/preferences@ のリクエスト DTO。
data UpdateUserPreferencesRequest = UpdateUserPreferencesRequest
    { baseVersion :: !(Maybe Int)
      -- ^ 楽観ロック期待バージョン ('Just v' ならサーバ現在値と一致必須、'Nothing' なら強制上書き)
    , preferences :: !UserPreferencesPayload
      -- ^ 保存するユーザー設定ペイロード
    } deriving (Eq, Show)

instance ToJSON UpdateUserPreferencesRequest where
    toJSON req = Aeson.object $
        [ "preferences" Aeson..= req.preferences
        ] <> maybe [] (\ v -> ["base_version" Aeson..= v]) req.baseVersion

instance FromJSON UpdateUserPreferencesRequest where
    parseJSON = Aeson.withObject "UpdateUserPreferencesRequest" $ \ obj ->
        UpdateUserPreferencesRequest
            <$> obj Aeson..:? "base_version"
            <*> obj Aeson..:  "preferences"

-- | サーバ同期する文書別カーソル・スクロール位置レコード。
data SyncedCursorPosition = SyncedCursorPosition
    { documentId   :: !DocumentId
      -- ^ 対象文書 ID
    , cursorOffset :: !Int
      -- ^ CodeMirror 6 準拠 UTF-16 文字オフセット (0 以上)
    , scrollTop    :: !Int
      -- ^ エディタ内スクロール位置 (px、0 以上)
    , updatedAt    :: !UTCTime
      -- ^ 最終更新日時 (UTC、LWW 比較および LRU 上限整理に使用)
    } deriving (Eq, Show)

instance ToJSON SyncedCursorPosition where
    toJSON pos = Aeson.object
        [ "document_id"   Aeson..= pos.documentId
        , "cursor_offset" Aeson..= pos.cursorOffset
        , "scroll_top"    Aeson..= pos.scrollTop
        , "updated_at"    Aeson..= pos.updatedAt
        ]

instance FromJSON SyncedCursorPosition where
    parseJSON = Aeson.withObject "SyncedCursorPosition" $ \ obj ->
        SyncedCursorPosition
            <$> obj Aeson..: "document_id"
            <*> obj Aeson..: "cursor_offset"
            <*> obj Aeson..: "scroll_top"
            <*> obj Aeson..: "updated_at"

-- | @GET /api/auth/preferences/cursors@ のレスポンス DTO。
newtype CursorPositionsResponse = CursorPositionsResponse
    { cursors :: [SyncedCursorPosition]
      -- ^ 最終更新降順のカーソル位置一覧 (最大 'maxStoredUserCursors' 件)
    } deriving (Eq, Show)

instance ToJSON CursorPositionsResponse where
    toJSON res = Aeson.object
        [ "cursors" Aeson..= res.cursors
        ]

instance FromJSON CursorPositionsResponse where
    parseJSON = Aeson.withObject "CursorPositionsResponse" $ \ obj ->
        CursorPositionsResponse <$> obj Aeson..: "cursors"

-- | @PUT /api/auth/preferences/cursors@ のバッチ更新リクエスト DTO。
newtype BatchUpsertCursorsRequest = BatchUpsertCursorsRequest
    { cursors :: [SyncedCursorPosition]
      -- ^ バッチ送信するカーソル位置エントリ一覧 (最大 'maxCursorSyncBatchSize' 件)
    } deriving (Eq, Show)

instance ToJSON BatchUpsertCursorsRequest where
    toJSON req = Aeson.object
        [ "cursors" Aeson..= req.cursors
        ]

instance FromJSON BatchUpsertCursorsRequest where
    parseJSON = Aeson.withObject "BatchUpsertCursorsRequest" $ \ obj ->
        BatchUpsertCursorsRequest <$> obj Aeson..: "cursors"

-- | @PUT /api/auth/preferences/cursors@ のレスポンス DTO。
data BatchUpsertCursorsResponse = BatchUpsertCursorsResponse
    { appliedCount :: !Int
      -- ^ 実際に新規登録または LWW 更新された件数
    , skippedCount :: !Int
      -- ^ 既存より古いタイムスタンプ・削除済み／非所有文書等でスキップされた件数
    } deriving (Eq, Show)

instance ToJSON BatchUpsertCursorsResponse where
    toJSON res = Aeson.object
        [ "applied_count" Aeson..= res.appliedCount
        , "skipped_count" Aeson..= res.skippedCount
        ]

instance FromJSON BatchUpsertCursorsResponse where
    parseJSON = Aeson.withObject "BatchUpsertCursorsResponse" $ \ obj ->
        BatchUpsertCursorsResponse
            <$> obj Aeson..: "applied_count"
            <*> obj Aeson..: "skipped_count"

-- | ユーザー設定 JSON の最大 UTF-8 バイト長 (256 KiB)。
-- 最大 32 スロットのマクロ・500 件の目標文字数・カスタムショートカット・拡張設定を余裕をもって収容しつつ、
-- 過剰な設定ペイロードによる SQLite・CGI 圧迫を防ぐ。
maxUserPreferencesBytes :: Int
maxUserPreferencesBytes = 256 * 1024

-- | 有効化拡張 ID 一覧の最大要素数。
maxEnabledExtensionsCount :: Int
maxEnabledExtensionsCount = 64

-- | 単一拡張 ID の最大文字数。
maxExtensionIdLength :: Int
maxExtensionIdLength = 64

-- | 拡張コマンド別パラメータマップの最大コマンドキー数。
maxExtensionParamCommands :: Int
maxExtensionParamCommands = 64

-- | 単一拡張コマンドあたりの最大パラメータキー数。
maxExtensionParamsPerCommand :: Int
maxExtensionParamsPerCommand = 32

-- | 拡張パラメータキー名の最大文字数。
maxExtensionParamKeyLength :: Int
maxExtensionParamKeyLength = 64

-- | 拡張パラメータ値の最大文字数。
maxExtensionParamValueLength :: Int
maxExtensionParamValueLength = 1024

-- | カスタムショートカットエントリの最大件数。
maxCustomShortcutsCount :: Int
maxCustomShortcutsCount = 128

-- | ショートカット対象識別子の最大文字数。
maxShortcutTargetLength :: Int
maxShortcutTargetLength = 128

-- | ショートカットキーコード文字列の最大文字数。
maxShortcutChordLength :: Int
maxShortcutChordLength = 64

-- | キーボードマクロスロットの最大件数 (クライアント側 @Macro.hs@ と一致)。
maxMacroSlotsCount :: Int
maxMacroSlotsCount = 32

-- | 文書別目標文字数の最大保存件数 (クライアント側 @EditorBridge.hs@ と一致)。
maxWritingGoalsCount :: Int
maxWritingGoalsCount = 500

-- | 保存済み検索（スマートビュー）の最大保存件数。
maxSavedSearchesCount :: Int
maxSavedSearchesCount = 32

-- | 保存済み検索 ID の最大文字数。
maxSavedSearchIdLength :: Int
maxSavedSearchIdLength = 64

-- | 保存済み検索表示名の最大文字数。
maxSavedSearchNameLength :: Int
maxSavedSearchNameLength = 64

-- | 拡張クイックバーにピン留めできるコマンドの最大件数。
maxQuickBarCommandsCount :: Int
maxQuickBarCommandsCount = 32

-- | 保存前自動整形 (Format on Save) フックへ登録できるコマンドの最大件数。
maxSaveHookCommandsCount :: Int
maxSaveHookCommandsCount = 16

-- | 文書別目標文字数の最小値。
minWritingGoalValue :: Int
minWritingGoalValue = 1

-- | 文書別目標文字数の最大値。
maxWritingGoalValue :: Int
maxWritingGoalValue = 10000000

-- | 1 回のカーソル位置バッチ同期リクエストで受け付ける最大件数。
maxCursorSyncBatchSize :: Int
maxCursorSyncBatchSize = 50

-- | 1 ユーザーあたりサーバへ保持するカーソル位置の最大件数 (LRU 上限)。
maxStoredUserCursors :: Int
maxStoredUserCursors = 500

-- | カーソルオフセットの上限値 (5 MiB 本文に対して十分な上限)。
maxCursorOffsetValue :: Int
maxCursorOffsetValue = 100000000

-- | スクロール位置の上限値 (px)。
maxScrollTopValue :: Int
maxScrollTopValue = 100000000

-- | 'UserPreferencesPayload' を正規 JSON 文字列へエンコードする。
encodeUserPreferencesCanonicalText :: UserPreferencesPayload -> Text
encodeUserPreferencesCanonicalText =
    TxtLazy.toStrict . AesonText.encodeToLazyText

-- | 'UserPreferencesPayload' の構造・件数・文字数・UTF-8 バイト長上限を検証し、
-- 正規化済みペイロード・正規 JSON テキスト・UTF-8 バイト長を返す。
-- 上限サイズ超過時は HTTP 413 相当の 'ErrPayloadTooLarge' を返す。
validateUserPreferencesPayload ::
       UserPreferencesPayload
    -> Either ApiError (UserPreferencesPayload, Text, Int)
validateUserPreferencesPayload raw = do
    validExts   <- validateEnabledExtensions raw.enabledExtensions
    validParams <- validateExtensionParams raw.extensionParams
    validShorts <- validateCustomShortcuts raw.customShortcuts
    validMacros <- validateKeyboardMacros raw.keyboardMacros
    validGoals  <- validateWritingGoals raw.writingGoals
    validSaved  <- validateSavedSearches raw.savedSearches
    validQb     <- validateQuickBarCommands raw.quickBarCommands
    validHooks  <- validateSaveHookCommands raw.saveHookCommands
    let normalized :: UserPreferencesPayload
        normalized = UserPreferencesPayload
            { display           = raw.display
            , enabledExtensions = validExts
            , extensionParams   = validParams
            , customShortcuts   = validShorts
            , keyboardMacros    = validMacros
            , writingGoals      = validGoals
            , savedSearches     = validSaved
            , quickBarCommands  = validQb
            , saveHookCommands  = validHooks
            }

        canonicalText :: Text
        canonicalText = encodeUserPreferencesCanonicalText normalized

        byteLen :: Int
        byteLen = TxtForeign.lengthWord8 canonicalText
    if byteLen > maxUserPreferencesBytes
        then Left ApiError
            { code    = ErrPayloadTooLarge
            , message = "User preferences payload size "
                <> showInt byteLen
                <> " bytes exceeds maximum "
                <> showInt maxUserPreferencesBytes
                <> " bytes"
            , field   = Just "preferences"
            }
        else Right (normalized, canonicalText, byteLen)
  where
    validateEnabledExtensions :: [Text] -> Either ApiError [Text]
    validateEnabledExtensions exts
        | length exts > maxEnabledExtensionsCount =
            Left (validationErr "enabled_extensions" ("Too many enabled extensions (max " <> showInt maxEnabledExtensionsCount <> ")"))
        | otherwise = do
            validated <- traverse validateExtId exts
            Right (Set.toAscList (Set.fromList validated))

    validateExtId :: Text -> Either ApiError Text
    validateExtId eid
        | Txt.null stripped || Txt.length stripped > maxExtensionIdLength =
            Left (validationErr "enabled_extensions" "Extension ID must be 1..64 characters")
        | Txt.any Char.isControl eid =
            Left (validationErr "enabled_extensions" "Extension ID must not contain control characters")
        | otherwise = Right stripped
      where
        stripped :: Text
        stripped = Txt.strip eid

    validateCommandKeyText :: Text -> Text -> Either ApiError Text
    validateCommandKeyText fieldName rawKey
        | Txt.any Char.isControl rawKey =
            Left (validationErr fieldName "Extension command key must not contain control characters")
        | otherwise =
            let strippedKey :: Text
                strippedKey = Txt.strip rawKey
                (extPart, rest) = Txt.breakOn "/" strippedKey
            in  if Txt.any Char.isSpace strippedKey
                    then Left (validationErr fieldName "Extension command key must not contain whitespace")
                    else case Txt.stripPrefix "/" rest of
                        Just cmdPart
                            | not (Txt.null extPart)
                                && Txt.length extPart <= maxExtensionIdLength
                                && not (Txt.null cmdPart)
                                && Txt.length cmdPart <= maxExtensionIdLength
                                && not (Txt.isInfixOf "/" cmdPart) ->
                                    Right (extPart <> "/" <> cmdPart)
                        _ ->
                            Left (validationErr fieldName "Extension command key must have '<extId>/<cmdId>' format")

    validateQuickBarCommands :: Maybe [Text] -> Either ApiError (Maybe [Text])
    validateQuickBarCommands Nothing = Right Nothing
    validateQuickBarCommands (Just cmds)
        | length cmds > maxQuickBarCommandsCount =
            Left (validationErr "quick_bar_commands" ("Too many quick bar commands (max " <> showInt maxQuickBarCommandsCount <> ")"))
        | otherwise = do
            validated <- traverse (validateCommandKeyText "quick_bar_commands") cmds
            Right (Just (dedupPreserveOrder validated))

    validateSaveHookCommands :: [Text] -> Either ApiError [Text]
    validateSaveHookCommands cmds
        | length cmds > maxSaveHookCommandsCount =
            Left (validationErr "save_hook_commands" ("Too many save hook commands (max " <> showInt maxSaveHookCommandsCount <> ")"))
        | otherwise =
            dedupPreserveOrder <$> traverse (validateCommandKeyText "save_hook_commands") cmds

    validateExtensionParams :: Map Text (Map Text Text) -> Either ApiError (Map Text (Map Text Text))
    validateExtensionParams paramsMap
        | Map.size paramsMap > maxExtensionParamCommands =
            Left (validationErr "extension_params" ("Too many extension command parameter entries (max " <> showInt maxExtensionParamCommands <> ")"))
        | otherwise = do
            entries <- traverse validateCommandEntry (Map.toList paramsMap)
            Right (Map.fromList (filter (\ (_, m) -> not (Map.null m)) entries))

    validateCommandEntry :: (Text, Map Text Text) -> Either ApiError (Text, Map Text Text)
    validateCommandEntry (cmdKey, innerMap)
        | Txt.null (Txt.strip cmdKey) || Txt.length cmdKey > (maxExtensionIdLength * 2 + 1) =
            Left (validationErr "extension_params" "Invalid extension command key length")
        | Txt.any Char.isControl cmdKey =
            Left (validationErr "extension_params" "Extension command key must not contain control characters")
        | Map.size innerMap > maxExtensionParamsPerCommand =
            Left (validationErr "extension_params" ("Too many parameters for one extension command (max " <> showInt maxExtensionParamsPerCommand <> ")"))
        | otherwise = do
            innerEntries <- traverse validateParamPair (Map.toList innerMap)
            Right (cmdKey, Map.fromList innerEntries)

    validateParamPair :: (Text, Text) -> Either ApiError (Text, Text)
    validateParamPair (k, v)
        | Txt.null (Txt.strip k) || Txt.length k > maxExtensionParamKeyLength || Txt.any Char.isControl k =
            Left (validationErr "extension_params" "Invalid extension parameter key")
        | Txt.length v > maxExtensionParamValueLength || Txt.any (== '\0') v =
            Left (validationErr "extension_params" "Invalid extension parameter value")
        | otherwise = Right (k, v)

    validateCustomShortcuts :: Map Text (Maybe Text) -> Either ApiError (Map Text (Maybe Text))
    validateCustomShortcuts shortMap
        | Map.size shortMap > maxCustomShortcutsCount =
            Left (validationErr "custom_shortcuts" ("Too many custom shortcuts (max " <> showInt maxCustomShortcutsCount <> ")"))
        | otherwise = do
            entries <- traverse validateShortcutEntry (Map.toList shortMap)
            Right (Map.fromList entries)

    validateShortcutEntry :: (Text, Maybe Text) -> Either ApiError (Text, Maybe Text)
    validateShortcutEntry (target, mChord)
        | Txt.null (Txt.strip target) || Txt.length target > maxShortcutTargetLength || Txt.any Char.isControl target =
            Left (validationErr "custom_shortcuts" "Invalid shortcut target identifier")
        | otherwise = case mChord of
            Nothing -> Right (target, Nothing)
            Just chord
                | Txt.null (Txt.strip chord) || Txt.length chord > maxShortcutChordLength || Txt.any Char.isControl chord ->
                    Left (validationErr "custom_shortcuts" "Invalid shortcut chord string")
                | otherwise -> Right (target, Just (Txt.strip chord))

    validateKeyboardMacros :: Maybe Aeson.Value -> Either ApiError (Maybe Aeson.Value)
    validateKeyboardMacros Nothing = Right Nothing
    validateKeyboardMacros (Just val) = case val of
        Aeson.Object km -> do
            validateActiveSlotId (AesonKeyMap.lookup "activeSlotId" km)
            validateRepeatCount (AesonKeyMap.lookup "lastRepeatCount" km)
            validateRepeatUntilEnd (AesonKeyMap.lookup "lastRepeatUntilEnd" km)
            validateMacroSlots (AesonKeyMap.lookup "slots" km)
            Right (Just val)
        _ -> Left (validationErr "keyboard_macros" "keyboard_macros must be a JSON object or null")

    validateActiveSlotId :: Maybe Aeson.Value -> Either ApiError ()
    validateActiveSlotId Nothing           = Right ()
    validateActiveSlotId (Just Aeson.Null) = Right ()
    validateActiveSlotId (Just (Aeson.String sid))
        | isValidSlotIdText sid = Right ()
        | otherwise             = Left (validationErr "keyboard_macros" "Invalid keyboard_macros.activeSlotId")
    validateActiveSlotId (Just _) =
        Left (validationErr "keyboard_macros" "keyboard_macros.activeSlotId must be a string or null")

    validateRepeatCount :: Maybe Aeson.Value -> Either ApiError ()
    validateRepeatCount Nothing = Right ()
    validateRepeatCount (Just v) = case AesonTypes.parseMaybe parseJSON v :: Maybe Int of
        Just n | n >= 1 && n <= 10000 -> Right ()
        _                             -> Left (validationErr "keyboard_macros" "keyboard_macros.lastRepeatCount must be an integer between 1 and 10000")

    validateRepeatUntilEnd :: Maybe Aeson.Value -> Either ApiError ()
    validateRepeatUntilEnd Nothing              = Right ()
    validateRepeatUntilEnd (Just (Aeson.Bool _)) = Right ()
    validateRepeatUntilEnd (Just _) =
        Left (validationErr "keyboard_macros" "keyboard_macros.lastRepeatUntilEnd must be a boolean")

    validateMacroSlots :: Maybe Aeson.Value -> Either ApiError ()
    validateMacroSlots Nothing = Right ()
    validateMacroSlots (Just slotsVal) = case AesonTypes.parseMaybe parseJSON slotsVal :: Maybe [Aeson.Value] of
        Nothing ->
            Left (validationErr "keyboard_macros" "keyboard_macros.slots must be an array")
        Just slotsList
            | length slotsList > maxMacroSlotsCount ->
                Left (validationErr "keyboard_macros" ("Too many keyboard macro slots (max " <> showInt maxMacroSlotsCount <> ")"))
            | otherwise -> do
                slotIds <- traverse validateMacroSlotObj slotsList
                if Set.size (Set.fromList slotIds) /= length slotIds
                    then Left (validationErr "keyboard_macros" "keyboard_macros.slots contains duplicate slotId values")
                    else Right ()

    validateMacroSlotObj :: Aeson.Value -> Either ApiError Text
    validateMacroSlotObj (Aeson.Object skm) = do
        sid <- case AesonKeyMap.lookup "slotId" skm of
            Just (Aeson.String s) | isValidSlotIdText s -> Right s
            _ -> Left (validationErr "keyboard_macros" "Each macro slot must contain a valid string slotId")
        case AesonKeyMap.lookup "name" skm of
            Nothing -> Right ()
            Just (Aeson.String n)
                | Txt.length n <= 128 && not (Txt.any (== '\0') n) -> Right ()
                | otherwise -> Left (validationErr "keyboard_macros" "Invalid macro slot name")
            Just _ -> Left (validationErr "keyboard_macros" "Macro slot name must be a string")
        case AesonKeyMap.lookup "steps" skm of
            Nothing -> Right ()
            Just stepsVal -> case AesonTypes.parseMaybe parseJSON stepsVal :: Maybe [Aeson.Value] of
                Just _  -> Right ()
                Nothing -> Left (validationErr "keyboard_macros" "Macro slot steps must be an array")
        Right sid
    validateMacroSlotObj _ =
        Left (validationErr "keyboard_macros" "Each entry in keyboard_macros.slots must be a JSON object")

    isValidSlotIdText :: Text -> Bool
    isValidSlotIdText sid =
        let stripped :: Text
            stripped = Txt.strip sid
        in  not (Txt.null stripped)
                && stripped == sid
                && Txt.length sid <= maxExtensionIdLength
                && not (Txt.any Char.isControl sid)

    validateWritingGoals :: Map DocumentId Int -> Either ApiError (Map DocumentId Int)
    validateWritingGoals goalsMap
        | Map.size goalsMap > maxWritingGoalsCount =
            Left (validationErr "writing_goals" ("Too many writing goals (max " <> showInt maxWritingGoalsCount <> ")"))
        | otherwise = do
            entries <- traverse validateGoalEntry (Map.toList goalsMap)
            Right (Map.fromList entries)

    validateGoalEntry :: (DocumentId, Int) -> Either ApiError (DocumentId, Int)
    validateGoalEntry (did, g)
        | g < minWritingGoalValue || g > maxWritingGoalValue =
            Left (validationErr "writing_goals" ("Writing goal must be between " <> showInt minWritingGoalValue <> " and " <> showInt maxWritingGoalValue))
        | otherwise = Right (did, g)

    validateSavedSearches :: [SavedSearch] -> Either ApiError [SavedSearch]
    validateSavedSearches items
        | length items > maxSavedSearchesCount =
            Left (validationErr "saved_searches" ("Too many saved searches (max " <> showInt maxSavedSearchesCount <> ")"))
        | otherwise = do
            validated <- traverse validateSavedSearchEntry items
            let ids :: [Text]
                ids = map (.ssId) validated
            if Set.size (Set.fromList ids) /= length ids
                then Left (validationErr "saved_searches" "saved_searches contains duplicate id values")
                else Right validated

    validateSavedSearchEntry :: SavedSearch -> Either ApiError SavedSearch
    validateSavedSearchEntry ss = do
        let cleanId :: Text
            cleanId = Txt.strip ss.ssId
            cleanName :: Text
            cleanName = Txt.strip ss.ssName
            cleanQuery :: Text
            cleanQuery = Txt.strip ss.ssQuery
        when (Txt.null cleanId || cleanId /= ss.ssId || Txt.length cleanId > maxSavedSearchIdLength || Txt.any Char.isControl cleanId) $
            Left (validationErr "saved_searches" "Saved search id must be 1..64 non-control characters")
        when (Txt.null cleanName || Txt.length cleanName > maxSavedSearchNameLength || Txt.any Char.isControl ss.ssName) $
            Left (validationErr "saved_searches" "Saved search name must be 1..64 non-control characters")
        when (Txt.length cleanQuery > maxSearchQueryLength || Txt.any Char.isControl ss.ssQuery) $
            Left (validationErr "saved_searches" "Saved search query is too long or contains control characters")
        normTags <- if ss.ssUntagged
            then Right []
            else validateSavedTags ss.ssTags
        normFolder <- if ss.ssUnfoldered
            then Right Nothing
            else case ss.ssFolder of
                Nothing -> Right Nothing
                Just rawFp -> case mkFolderPath rawFp of
                    Left _   -> Left (validationErr "saved_searches" "Saved search contains an invalid folder path")
                    Right fp -> Right (Just (toText fp))
        Right SavedSearch
            { ssId                = cleanId
            , ssName              = cleanName
            , ssQuery             = cleanQuery
            , ssTags              = normTags
            , ssTagMode           = ss.ssTagMode
            , ssUntagged          = ss.ssUntagged
            , ssFolder            = normFolder
            , ssUnfoldered        = ss.ssUnfoldered
            , ssIncludeSubfolders = ss.ssIncludeSubfolders
            , ssFormat            = ss.ssFormat
            , ssPinned            = ss.ssPinned
            , ssSort              = ss.ssSort
            }

    validateSavedTags :: [Text] -> Either ApiError [Text]
    validateSavedTags rawTags = do
        parsed <- traverse (either (const (Left (validationErr "saved_searches" "Saved search contains an invalid tag"))) (Right . toText) . mkTag) rawTags
        let deduped :: [Text]
            deduped = dedupPreserveOrder parsed
        if length deduped > maxTagsPerDocument
            then Left (validationErr "saved_searches" ("Too many tags in saved search (max " <> showInt maxTagsPerDocument <> ")"))
            else Right deduped

dedupPreserveOrder :: Ord a => [a] -> [a]
dedupPreserveOrder = go Set.empty
  where
    go :: Ord a => Set a -> [a] -> [a]
    go _ [] = []
    go seen (x : xs)
        | Set.member x seen = go seen xs
        | otherwise         = x : go (Set.insert x seen) xs

-- | @PUT /api/auth/preferences@ リクエスト全体を検証し、
-- 正規化済みリクエスト・正規 JSON テキスト・UTF-8 バイト長を返す。
validateUpdateUserPreferencesRequest ::
       UpdateUserPreferencesRequest
    -> Either ApiError (UpdateUserPreferencesRequest, Text, Int)
validateUpdateUserPreferencesRequest req = do
    case req.baseVersion of
        Just bv | bv < 0 ->
            Left (validationErr "base_version" "base_version must be non-negative")
        _ -> Right ()
    (validPayload, canonicalText, byteLen) <- validateUserPreferencesPayload req.preferences
    Right
        ( UpdateUserPreferencesRequest
            { baseVersion = req.baseVersion
            , preferences = validPayload
            }
        , canonicalText
        , byteLen
        )

-- | @PUT /api/auth/preferences/cursors@ バッチリクエストを検証・重複集約する。
-- 同一 @document_id@ がバッチ内に複数含まれる場合は最も新しい @updated_at@ のエントリを採用する。
validateBatchUpsertCursorsRequest ::
       BatchUpsertCursorsRequest
    -> Either ApiError BatchUpsertCursorsRequest
validateBatchUpsertCursorsRequest req
    | length req.cursors > maxCursorSyncBatchSize =
        Left (validationErr "cursors" ("Too many cursor entries in batch (max " <> showInt maxCursorSyncBatchSize <> ")"))
    | otherwise = do
        validated <- traverse validateCursorEntry req.cursors
        let deduped :: Map DocumentId SyncedCursorPosition
            deduped = foldl' insertLatest Map.empty validated
        Right BatchUpsertCursorsRequest
            { cursors = Map.elems deduped
            }
  where
    validateCursorEntry :: SyncedCursorPosition -> Either ApiError SyncedCursorPosition
    validateCursorEntry pos
        | pos.cursorOffset < 0 || pos.cursorOffset > maxCursorOffsetValue =
            Left (validationErr "cursor_offset" ("cursor_offset must be between 0 and " <> showInt maxCursorOffsetValue))
        | pos.scrollTop < 0 || pos.scrollTop > maxScrollTopValue =
            Left (validationErr "scroll_top" ("scroll_top must be between 0 and " <> showInt maxScrollTopValue))
        | otherwise = Right pos

    insertLatest ::
           Map DocumentId SyncedCursorPosition
        -> SyncedCursorPosition
        -> Map DocumentId SyncedCursorPosition
    insertLatest acc pos =
        Map.insertWith pickNewer pos.documentId pos acc

    pickNewer :: SyncedCursorPosition -> SyncedCursorPosition -> SyncedCursorPosition
    pickNewer incoming existing
        | incoming.updatedAt >= existing.updatedAt = incoming
        | otherwise                                = existing

-- | 共通祖先 ('mBase') を参照して端末共通表示設定の 12 項目をフィールド単位で 3-way マージする。
-- ローカルのみ変更した項目はローカル値を、サーバのみ変更した項目はサーバ値を採用し、
-- 両者同時変更時または共通祖先不在時はローカル変更を優先して編集損失を防ぐ。
mergeSyncedDisplaySettings ::
       Maybe SyncedDisplaySettings
    -> SyncedDisplaySettings
    -> SyncedDisplaySettings
    -> SyncedDisplaySettings
mergeSyncedDisplaySettings Nothing _srv loc = loc
mergeSyncedDisplaySettings (Just base) srv loc = SyncedDisplaySettings
    { theme                   = pickField base.theme srv.theme loc.theme
    , fontSize                = pickField base.fontSize srv.fontSize loc.fontSize
    , fontFamily              = pickField base.fontFamily srv.fontFamily loc.fontFamily
    , lineHeight              = pickField base.lineHeight srv.lineHeight loc.lineHeight
    , contentWidth            = pickField base.contentWidth srv.contentWidth loc.contentWidth
    , showLineNumbers         = pickField base.showLineNumbers srv.showLineNumbers loc.showLineNumbers
    , lineWrapping            = pickField base.lineWrapping srv.lineWrapping loc.lineWrapping
    , typewriterScroll        = pickField base.typewriterScroll srv.typewriterScroll loc.typewriterScroll
    , showInvisibles          = pickField base.showInvisibles srv.showInvisibles loc.showInvisibles
    , scrollSyncEnabled       = pickField base.scrollSyncEnabled srv.scrollSyncEnabled loc.scrollSyncEnabled
    , previewWritingDirection = pickField base.previewWritingDirection srv.previewWritingDirection loc.previewWritingDirection
    , locale                  = pickField base.locale srv.locale loc.locale
    }
  where
    pickField :: Eq a => a -> a -> a -> a
    pickField b s l
        | l /= b    = l
        | s /= b    = s
        | otherwise = l

-- | 409 競合時やオフライン復帰時に、共通祖先 ('mBase')・サーバ最新 ('serverP')・ローカル変更 ('localP') から
-- 項目単位で設定をマージし、他端末で追加・変更されたマクロ・ショートカット・目標文字数・表示設定の消失を防ぐ。
mergeUserPreferencesPayload ::
       Maybe UserPreferencesPayload
    -> UserPreferencesPayload
    -> UserPreferencesPayload
    -> UserPreferencesPayload
mergeUserPreferencesPayload mBase serverP localP = UserPreferencesPayload
    { display           = mergeDisplay (mBase >>= (.display)) serverP.display localP.display
    , enabledExtensions = mergeStringSet (fmap (.enabledExtensions) mBase) serverP.enabledExtensions localP.enabledExtensions
    , extensionParams   = mergeNestedParams (fmap (.extensionParams) mBase) serverP.extensionParams localP.extensionParams
    , customShortcuts   = clampMap maxCustomShortcutsCount (mergeMap3Way (fmap (.customShortcuts) mBase) serverP.customShortcuts localP.customShortcuts)
    , keyboardMacros    = mergeMacrosValue (mBase >>= (.keyboardMacros)) serverP.keyboardMacros localP.keyboardMacros
    , writingGoals      = clampMap maxWritingGoalsCount (mergeMap3Way (fmap (.writingGoals) mBase) serverP.writingGoals localP.writingGoals)
    , savedSearches     = mergeSavedSearches (fmap (.savedSearches) mBase) serverP.savedSearches localP.savedSearches
    , quickBarCommands  = mergeQuickBarCommands (fmap (.quickBarCommands) mBase) serverP.quickBarCommands localP.quickBarCommands
    , saveHookCommands  = mergeSaveHookCommands (fmap (.saveHookCommands) mBase) serverP.saveHookCommands localP.saveHookCommands
    }
  where
    mergeSaveHookCommands :: Maybe [Text] -> [Text] -> [Text] -> [Text]
    mergeSaveHookCommands mB srv loc = case mB of
        Just base
            | loc == base -> take maxSaveHookCommandsCount (dedupPreserveOrder srv)
            | srv == base -> take maxSaveHookCommandsCount (dedupPreserveOrder loc)
            | otherwise ->
                let baseSet :: Set Text
                    baseSet = Set.fromList base
                    srvAdded :: [Text]
                    srvAdded = filter (\ x -> not (Set.member x baseSet)) srv
                in  take maxSaveHookCommandsCount (dedupPreserveOrder (loc <> srvAdded))
        Nothing ->
            take maxSaveHookCommandsCount (dedupPreserveOrder (loc <> srv))
    mergeQuickBarCommands :: Maybe (Maybe [Text]) -> Maybe [Text] -> Maybe [Text] -> Maybe [Text]
    mergeQuickBarCommands mB srv loc = case mB of
        Just base
            | loc == base -> srv
            | srv == base -> loc
            | otherwise   -> mergeBoth base srv loc
        Nothing -> mergeBoth Nothing srv loc
      where
        mergeBoth :: Maybe [Text] -> Maybe [Text] -> Maybe [Text] -> Maybe [Text]
        mergeBoth mBaseList mSrv mLoc = case (mSrv, mLoc) of
            (Just s, Just l) ->
                let baseSet :: Set Text
                    baseSet = Set.fromList (fromMaybe [] mBaseList)
                    srvAdded :: [Text]
                    srvAdded = filter (\ x -> not (Set.member x baseSet)) s
                in  Just (take maxQuickBarCommandsCount (dedupPreserveOrder (l <> srvAdded)))
            (Just s, Nothing)
                | isJust mBaseList -> Nothing
                | otherwise        -> Just s
            (Nothing, Just l)  -> Just l
            (Nothing, Nothing) -> Nothing
    clampMap :: Int -> Map k v -> Map k v
    clampMap maxCount m
        | Map.size m <= maxCount = m
        | otherwise              = Map.take maxCount m

    mergeDisplay ::
           Maybe SyncedDisplaySettings
        -> Maybe SyncedDisplaySettings
        -> Maybe SyncedDisplaySettings
        -> Maybe SyncedDisplaySettings
    mergeDisplay mB mS mL = case (mS, mL) of
        (Nothing, Nothing) -> Nothing
        (Just s,  Nothing) -> Just s
        (Nothing, Just l)  -> Just l
        (Just s,  Just l)  -> Just (mergeSyncedDisplaySettings mB s l)

    mergeNestedParams ::
           Maybe (Map Text (Map Text Text))
        -> Map Text (Map Text Text)
        -> Map Text (Map Text Text)
        -> Map Text (Map Text Text)
    mergeNestedParams mB srv loc =
        let allCmdKeys :: [Text]
            allCmdKeys = Set.toList $ Set.unions
                [ maybe Set.empty Map.keysSet mB
                , Map.keysSet srv
                , Map.keysSet loc
                ]
            mergedAll :: Map Text (Map Text Text)
            mergedAll = foldl' stepCmd Map.empty allCmdKeys
        in  clampMap maxExtensionParamCommands mergedAll
      where
        stepCmd :: Map Text (Map Text Text) -> Text -> Map Text (Map Text Text)
        stepCmd acc cmdKey =
            let mBaseInner :: Maybe (Map Text Text)
                mBaseInner = fmap (Map.findWithDefault Map.empty cmdKey) mB
                srvInner :: Map Text Text
                srvInner = Map.findWithDefault Map.empty cmdKey srv
                locInner :: Map Text Text
                locInner = Map.findWithDefault Map.empty cmdKey loc
                mergedInner :: Map Text Text
                mergedInner = clampMap maxExtensionParamsPerCommand (mergeMap3Way mBaseInner srvInner locInner)
            in  if Map.null mergedInner
                    then acc
                    else Map.insert cmdKey mergedInner acc

    mergeStringSet :: Maybe [Text] -> [Text] -> [Text] -> [Text]
    mergeStringSet Nothing srv loc =
        take maxEnabledExtensionsCount (Set.toAscList (Set.union (Set.fromList srv) (Set.fromList loc)))
    mergeStringSet (Just base) srv loc =
        let baseSet :: Set Text
            baseSet = Set.fromList base
            srvSet :: Set Text
            srvSet = Set.fromList srv
            locSet :: Set Text
            locSet = Set.fromList loc
            locAdded :: Set Text
            locAdded = Set.difference locSet baseSet
            locRemoved :: Set Text
            locRemoved = Set.difference baseSet locSet
            srvAdded :: Set Text
            srvAdded = Set.difference srvSet baseSet
            srvRemoved :: Set Text
            srvRemoved = Set.difference baseSet srvSet
            -- Keep elements from base unless removed by either side (local add beats server remove),
            -- plus additions from both sides.
            merged :: Set Text
            merged =
                Set.union locAdded $
                    Set.union srvAdded $
                        Set.difference (Set.difference baseSet locRemoved) srvRemoved
        in  take maxEnabledExtensionsCount (Set.toAscList merged)

    mergeMap3Way :: forall k v. (Ord k, Eq v) => Maybe (Map k v) -> Map k v -> Map k v -> Map k v
    mergeMap3Way Nothing srv loc = Map.union loc srv
    mergeMap3Way (Just base) srv loc =
        let allKeys :: [k]
            allKeys = Set.toList (Set.unions [Map.keysSet base, Map.keysSet srv, Map.keysSet loc])
        in  foldl' (stepKey base srv loc) Map.empty allKeys

    stepKey :: forall k v. (Ord k, Eq v) => Map k v -> Map k v -> Map k v -> Map k v -> k -> Map k v
    stepKey base srv loc acc k =
        let bVal :: Maybe v
            bVal = Map.lookup k base
            sVal :: Maybe v
            sVal = Map.lookup k srv
            lVal :: Maybe v
            lVal = Map.lookup k loc
            chosen :: Maybe v
            chosen
                | lVal /= bVal = lVal
                | sVal /= bVal = sVal
                | otherwise    = lVal
        in  case chosen of
                Nothing -> acc
                Just v  -> Map.insert k v acc

    mergeMacrosValue ::
           Maybe Aeson.Value
        -> Maybe Aeson.Value
        -> Maybe Aeson.Value
        -> Maybe Aeson.Value
    mergeMacrosValue mB mS mL = case (mS, mL) of
        (Nothing, Nothing) -> Nothing
        (Just s,  Nothing) -> Just s
        (Nothing, Just l)  -> Just l
        (Just s@(Aeson.Object sKm), Just l@(Aeson.Object lKm)) ->
            let mBaseKm :: Maybe (AesonKeyMap.KeyMap Aeson.Value)
                mBaseKm = case mB of
                    Just (Aeson.Object bKm) -> Just bKm
                    _                       -> Nothing

                baseSlotMap :: Maybe (Map Text Aeson.Value)
                baseSlotMap = fmap extractSlotMap mBaseKm

                srvSlotMap :: Map Text Aeson.Value
                srvSlotMap = extractSlotMap sKm

                locSlotMap :: Map Text Aeson.Value
                locSlotMap = extractSlotMap lKm

                mergedSlotMap :: Map Text Aeson.Value
                mergedSlotMap = clampMap maxMacroSlotsCount (mergeMap3Way baseSlotMap srvSlotMap locSlotMap)

                mergedSlots :: [Aeson.Value]
                mergedSlots = Map.elems mergedSlotMap

                pickOptVal :: AesonKey.Key -> Maybe Aeson.Value
                pickOptVal key =
                    let sVal :: Maybe Aeson.Value
                        sVal = AesonKeyMap.lookup key sKm
                        lVal :: Maybe Aeson.Value
                        lVal = AesonKeyMap.lookup key lKm
                    in  case mBaseKm of
                            Nothing -> lVal <|> sVal
                            Just bKm ->
                                let bVal :: Maybe Aeson.Value
                                    bVal = AesonKeyMap.lookup key bKm
                                in  if lVal /= bVal
                                        then lVal
                                        else if sVal /= bVal
                                            then sVal
                                            else lVal

                rawChosenActive :: Aeson.Value
                rawChosenActive = fromMaybe (Aeson.String "quick") (pickOptVal "activeSlotId")

                chosenActive :: Aeson.Value
                chosenActive = case rawChosenActive of
                    Aeson.String "quick"                            -> Aeson.String "quick"
                    Aeson.String sid | Map.member sid mergedSlotMap -> Aeson.String sid
                    Aeson.Null                                      -> Aeson.Null
                    _                                               -> Aeson.String "quick"

                chosenRepeatCount :: Maybe Aeson.Value
                chosenRepeatCount = pickOptVal "lastRepeatCount"

                chosenUntilEnd :: Maybe Aeson.Value
                chosenUntilEnd = pickOptVal "lastRepeatUntilEnd"

                baseFields :: [(AesonKey.Key, Aeson.Value)]
                baseFields =
                    [ ("activeSlotId", chosenActive)
                    , ("slots", Aeson.toJSON mergedSlots)
                    ]
                        <> maybe [] (\ v -> [("lastRepeatCount", v)]) chosenRepeatCount
                        <> maybe [] (\ v -> [("lastRepeatUntilEnd", v)]) chosenUntilEnd
            in  if Map.null srvSlotMap && Map.null locSlotMap && s == l
                    then Just l
                    else Just (Aeson.Object (AesonKeyMap.fromList baseFields))
        (Just _, Just l) -> Just l

    extractSlotMap :: AesonKeyMap.KeyMap Aeson.Value -> Map Text Aeson.Value
    extractSlotMap km = case AesonKeyMap.lookup "slots" km of
        Just slotsVal -> case AesonTypes.parseMaybe parseJSON slotsVal :: Maybe [Aeson.Value] of
            Just xs -> Map.fromList
                [ (slotId, slotVal)
                | slotVal@(Aeson.Object skm) <- xs
                , Just (Aeson.String slotId) <- [AesonKeyMap.lookup "slotId" skm]
                , not (Txt.null slotId)
                ]
            Nothing -> Map.empty
        Nothing -> Map.empty

    mergeSavedSearches :: Maybe [SavedSearch] -> [SavedSearch] -> [SavedSearch] -> [SavedSearch]
    mergeSavedSearches (Just base) srv loc
        | loc == base = take maxSavedSearchesCount srv
        | srv == base = take maxSavedSearchesCount loc
        | otherwise =
            let baseMap :: Map Text SavedSearch
                baseMap = Map.fromList [ (ss.ssId, ss) | ss <- base ]

                srvMap :: Map Text SavedSearch
                srvMap = Map.fromList [ (ss.ssId, ss) | ss <- srv ]

                locMap :: Map Text SavedSearch
                locMap = Map.fromList [ (ss.ssId, ss) | ss <- loc ]

                orderedIds :: [Text]
                orderedIds = dedupIds (map (.ssId) loc <> map (.ssId) srv)

                pickId :: Text -> Maybe SavedSearch
                pickId sid =
                    let bVal :: Maybe SavedSearch
                        bVal = Map.lookup sid baseMap
                        sVal :: Maybe SavedSearch
                        sVal = Map.lookup sid srvMap
                        lVal :: Maybe SavedSearch
                        lVal = Map.lookup sid locMap
                    in  if lVal /= bVal
                            then lVal
                            else if sVal /= bVal
                                then sVal
                                else lVal
            in  take maxSavedSearchesCount (mapMaybe pickId orderedIds)
    mergeSavedSearches Nothing srv loc =
        let srvMap :: Map Text SavedSearch
            srvMap = Map.fromList [ (ss.ssId, ss) | ss <- srv ]

            locMap :: Map Text SavedSearch
            locMap = Map.fromList [ (ss.ssId, ss) | ss <- loc ]

            orderedIds :: [Text]
            orderedIds = dedupIds (map (.ssId) loc <> map (.ssId) srv)
        in  take maxSavedSearchesCount (mapMaybe (\ sid -> Map.lookup sid locMap <|> Map.lookup sid srvMap) orderedIds)

    dedupIds :: [Text] -> [Text]
    dedupIds = go Set.empty
      where
        go :: Set Text -> [Text] -> [Text]
        go _ [] = []
        go seen (x : xs)
            | Set.member x seen = go seen xs
            | otherwise         = x : go (Set.insert x seen) xs

validationErr :: Text -> Text -> ApiError
validationErr fieldName msg = ApiError
    { code    = ErrValidation
    , message = msg
    , field   = Just fieldName
    }

showInt :: Int -> Text
showInt = Txt.pack . show
