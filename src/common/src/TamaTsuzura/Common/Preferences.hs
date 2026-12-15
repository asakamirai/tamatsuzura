{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE ScopedTypeVariables   #-}

module TamaTsuzura.Common.Preferences
    ( -- * 同期対象表示設定型 (端末共通 12 項目)
      SyncedDisplaySettings(..)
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
    , validateUserPreferencesPayloadV
    , validateUserPreferencesPayload
    , validateUpdateUserPreferencesRequestV
    , validateUpdateUserPreferencesRequest
    , validateBatchUpsertCursorsRequestV
    , validateBatchUpsertCursorsRequest
    , mergeSyncedDisplaySettings
    , mergeUserPreferencesPayload
      -- re-export
    , ThemeMode(..)
    , EditorFontSize(..)
    , EditorFontFamily(..)
    , EditorLineHeight(..)
    , EditorContentWidth(..)
    , PreviewWritingDirection(..)
    , UiLocale(..)
    , MacroStore(..)
    ) where

import           Control.Applicative             ((<|>))
import           Control.Monad                   (when)
import           Data.Aeson                      (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                      as Aeson
import qualified Data.Aeson.Text                 as AesonText
import           Data.Aeson.Types                (Pair)
import qualified Data.Aeson.Types                as AesonTypes
import qualified Data.Char                       as Char
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe, isJust, mapMaybe)
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import qualified Data.Text.Foreign               as TxtForeign
import qualified Data.Text.Lazy                  as TxtLazy
import           Data.Time.Clock                 (UTCTime)
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , DocumentSortOrder
    , FolderFilter(..)
    , SearchQuery
    , TagFilter(..)
    , TagFilterMode(..)
    , defaultTagFilterMode
    , mkSearchQuery
    , validationErrorToApiError
    )
import           TamaTsuzura.Common.Display
    ( EditorContentWidth(..)
    , EditorFontFamily(..)
    , EditorFontSize(..)
    , EditorLineHeight(..)
    , PreviewWritingDirection(..)
    , ThemeMode(..)
    , UiLocale(..)
    )
import           TamaTsuzura.Common.Document
    ( DocumentFormat
    , DocumentId
    , FolderPath
    , TagSet
    , emptyTagSet
    , mkFolderPath
    , mkTag
    , mkTagSet
    , tagSetSize
    )
import           TamaTsuzura.Common.ExtensionKey
    ( maxExtensionIdLength
    , maxExtensionParamKeyLength
    , maxExtensionParamValueLength
    , maxExtensionParamsPerCommand
    , mkExtensionId
    , parseExtensionCommandKey
    )
import           TamaTsuzura.Common.Macro
    ( MacroStore(..)
    , maxMacroSlots
    , mergeMacroStore
    , validateMacroStore
    )
import           TamaTsuzura.Common.Quantity
    ( NonNegativeInt
    , maxWritingGoalChars
    , minWritingGoalChars
    )
import           TamaTsuzura.Common.ToText       (ToText(..))
import           TamaTsuzura.Common.Validation
    ( PreferencesValidationError(..)
    , ValidationError(..)
    )

-- | マルチ端末間で共有する端末共通の表示設定 (12 項目)。
-- スマートフォン／PC 間で誤波及してはならない端末固有レイアウト項目
-- (@layoutDensity@, @mdHelperCollapsed@, @extQuickBarMode@, @mobileToolbarPosition@,
-- @sidebarCollapsed@, @splitRatioPercent@) は意識的に本型から除外する。
data SyncedDisplaySettings = SyncedDisplaySettings
    { theme                   :: !ThemeMode
      -- ^ 配色テーマ
    , fontSize                :: !EditorFontSize
      -- ^ エディタ・プレビュー連動文字サイズ
    , fontFamily              :: !EditorFontFamily
      -- ^ 書体
    , lineHeight              :: !EditorLineHeight
      -- ^ 行間
    , contentWidth            :: !EditorContentWidth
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
    , previewWritingDirection :: !PreviewWritingDirection
      -- ^ プレビュー書字方向 (横書き / 縦書き)
    , locale                  :: !UiLocale
      -- ^ UI 表示言語 (自動 / 日本語 / 英語) (M70 Phase 3)
    } deriving (Eq, Show)

-- | 既定の端末共通表示設定。
defaultSyncedDisplaySettings :: SyncedDisplaySettings
defaultSyncedDisplaySettings = SyncedDisplaySettings
    { theme                   = ThemeSystem
    , fontSize                = FontMedium
    , fontFamily              = FontFamilyMono
    , lineHeight              = LineHeightNormal
    , contentWidth            = ContentWidthFull
    , showLineNumbers         = True
    , lineWrapping            = True
    , typewriterScroll        = False
    , showInvisibles          = False
    , scrollSyncEnabled       = True
    , previewWritingDirection = WritingHorizontal
    , locale                  = LocaleAuto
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

    toEncoding ds = Aeson.pairs
        (  "theme"                     Aeson..= ds.theme
        <> "font_size"                 Aeson..= ds.fontSize
        <> "font_family"               Aeson..= ds.fontFamily
        <> "line_height"               Aeson..= ds.lineHeight
        <> "content_width"             Aeson..= ds.contentWidth
        <> "show_line_numbers"         Aeson..= ds.showLineNumbers
        <> "line_wrapping"             Aeson..= ds.lineWrapping
        <> "typewriter_scroll"         Aeson..= ds.typewriterScroll
        <> "show_invisibles"           Aeson..= ds.showInvisibles
        <> "scroll_sync_enabled"       Aeson..= ds.scrollSyncEnabled
        <> "preview_writing_direction" Aeson..= ds.previewWritingDirection
        <> "locale"                    Aeson..= ds.locale
        )

instance FromJSON SyncedDisplaySettings where
    parseJSON = Aeson.withObject "SyncedDisplaySettings" $ \ obj ->
        SyncedDisplaySettings
            <$> obj Aeson..:! "theme"                     Aeson..!= ThemeSystem
            <*> obj Aeson..:! "font_size"                 Aeson..!= FontMedium
            <*> obj Aeson..:! "font_family"               Aeson..!= FontFamilyMono
            <*> obj Aeson..:! "line_height"               Aeson..!= LineHeightNormal
            <*> obj Aeson..:! "content_width"             Aeson..!= ContentWidthFull
            <*> obj Aeson..:! "show_line_numbers"         Aeson..!= True
            <*> obj Aeson..:! "line_wrapping"             Aeson..!= True
            <*> obj Aeson..:! "typewriter_scroll"         Aeson..!= False
            <*> obj Aeson..:! "show_invisibles"           Aeson..!= False
            <*> obj Aeson..:! "scroll_sync_enabled"       Aeson..!= True
            <*> obj Aeson..:! "preview_writing_direction" Aeson..!= WritingHorizontal
            <*> obj Aeson..:! "locale"                    Aeson..!= LocaleAuto

-- | 頻用する複合フィルタ・検索条件を保存して 1 クリックで再適用できる保存済み検索（スマートビュー）。
-- 'TagFilter'・'FolderFilter'・'SearchQuery' を再利用することで、
-- @untagged=true@ とタグ指定の矛盾や @unfoldered=true@ とフォルダ指定の矛盾を型レベルで排除する。
-- M54 の 'UserPreferencesPayload' 経由でマルチ端末同期および IndexedDB 永続化の対象となる。
data SavedSearch = SavedSearch
    { ssId           :: !Text
      -- ^ 一意な識別子 (1..64 文字、制御文字不可。3-way マージキー)
    , ssName         :: !Text
      -- ^ ユーザー表示名 (1..64 文字、制御文字不可)
    , ssQuery        :: !(Maybe SearchQuery)
      -- ^ 検証済み検索クエリ ('Nothing' はクエリ指定なし、JSON では空文字 @""@ として表現)
    , ssTagFilter    :: !TagFilter
      -- ^ タグ絞り込み条件 (なし / タグなし / 指定タグ AND・OR)
    , ssFolderFilter :: !FolderFilter
      -- ^ フォルダ絞り込み条件 (なし / ルート直下 / 指定フォルダ＋サブフォルダ有無)
    , ssFormat       :: !(Maybe DocumentFormat)
      -- ^ 文書フォーマット絞り込み ('Nothing' で全形式)
    , ssPinned       :: !Bool
      -- ^ ピン留め文書のみへ絞り込むか
    , ssSort         :: !(Maybe DocumentSortOrder)
      -- ^ 並び順 ('Nothing' は現在の並び順または既定を維持)
    } deriving (Eq, Show)

savedSearchTagWire :: TagFilter -> (TagSet, TagFilterMode, Bool)
savedSearchTagWire TagFilterAll             = (emptyTagSet, defaultTagFilterMode, False)
savedSearchTagWire TagFilterUntagged        = (emptyTagSet, defaultTagFilterMode, True)
savedSearchTagWire (TagFilterTags ts mode)  = (ts, mode, False)

savedSearchFolderWire :: FolderFilter -> (Maybe FolderPath, Bool, Bool)
savedSearchFolderWire FolderFilterAll              = (Nothing, False, True)
savedSearchFolderWire FolderFilterRoot             = (Nothing, True, True)
savedSearchFolderWire (FolderFilterPath fp incSub) = (Just fp, False, incSub)

instance ToJSON SavedSearch where
    toJSON ss =
        let (ts, tagMode, untaggedFlag)     = savedSearchTagWire ss.ssTagFilter
            (mFolder, unfolderedFlag, incS) = savedSearchFolderWire ss.ssFolderFilter
        in  Aeson.object
                [ "id"                 Aeson..= ss.ssId
                , "name"               Aeson..= ss.ssName
                , "query"              Aeson..= maybe "" toText ss.ssQuery
                , "tags"               Aeson..= ts
                , "tag_mode"           Aeson..= tagMode
                , "untagged"           Aeson..= untaggedFlag
                , "folder"             Aeson..= mFolder
                , "unfoldered"         Aeson..= unfolderedFlag
                , "include_subfolders" Aeson..= incS
                , "format"             Aeson..= ss.ssFormat
                , "pinned"             Aeson..= ss.ssPinned
                , "sort"               Aeson..= ss.ssSort
                ]

    toEncoding ss =
        let (ts, tagMode, untaggedFlag)     = savedSearchTagWire ss.ssTagFilter
            (mFolder, unfolderedFlag, incS) = savedSearchFolderWire ss.ssFolderFilter
        in  Aeson.pairs
                (  "id"                 Aeson..= ss.ssId
                <> "name"               Aeson..= ss.ssName
                <> "query"              Aeson..= maybe "" toText ss.ssQuery
                <> "tags"               Aeson..= ts
                <> "tag_mode"           Aeson..= tagMode
                <> "untagged"           Aeson..= untaggedFlag
                <> "folder"             Aeson..= mFolder
                <> "unfoldered"         Aeson..= unfolderedFlag
                <> "include_subfolders" Aeson..= incS
                <> "format"             Aeson..= ss.ssFormat
                <> "pinned"             Aeson..= ss.ssPinned
                <> "sort"               Aeson..= ss.ssSort
                )

instance FromJSON SavedSearch where
    parseJSON = Aeson.withObject "SavedSearch" $ \ obj -> do
        sid            <- obj Aeson..:  "id"
        sname          <- obj Aeson..:  "name"
        rawQuery       <- obj Aeson..:! "query"              Aeson..!= ""
        parsedQuery    <- either (fail . Txt.unpack . toText) pure (mkSearchQuery rawQuery)
        rawTags        <- obj Aeson..:! "tags"               Aeson..!= ([] :: [Text])
        tagMode        <- obj Aeson..:! "tag_mode"           Aeson..!= defaultTagFilterMode
        untaggedFlag   <- obj Aeson..:! "untagged"           Aeson..!= False
        tagFlt         <- parseSavedTagFilter untaggedFlag tagMode rawTags
        mRawFolder     <- obj Aeson..:? "folder"             :: AesonTypes.Parser (Maybe Text)
        unfolderedFlag <- obj Aeson..:! "unfoldered"         Aeson..!= False
        incSub         <- obj Aeson..:! "include_subfolders" Aeson..!= True
        folderFlt      <- parseSavedFolderFilter unfolderedFlag incSub mRawFolder
        mFmt           <- obj Aeson..:? "format"
        pinnedFlag     <- obj Aeson..:! "pinned"             Aeson..!= False
        mSort          <- obj Aeson..:? "sort"
        pure SavedSearch
            { ssId           = sid
            , ssName         = sname
            , ssQuery        = parsedQuery
            , ssTagFilter    = tagFlt
            , ssFolderFilter = folderFlt
            , ssFormat       = mFmt
            , ssPinned       = pinnedFlag
            , ssSort         = mSort
            }
      where
        parseSavedTagFilter :: Bool -> TagFilterMode -> [Text] -> AesonTypes.Parser TagFilter
        parseSavedTagFilter True _ _ = pure TagFilterUntagged
        parseSavedTagFilter False mode rawTags = do
            parsedTags <- traverse (either (fail . Txt.unpack . toText) pure . mkTag) rawTags
            ts <- either (fail . Txt.unpack . toText) pure (mkTagSet (dedupPreserveOrder parsedTags))
            if tagSetSize ts == 0
                then pure TagFilterAll
                else pure (TagFilterTags ts mode)

        parseSavedFolderFilter :: Bool -> Bool -> Maybe Text -> AesonTypes.Parser FolderFilter
        parseSavedFolderFilter True _ _ = pure FolderFilterRoot
        parseSavedFolderFilter False _ Nothing = pure FolderFilterAll
        parseSavedFolderFilter False incSub (Just rawFp) =
            either (fail . Txt.unpack . toText) (pure . (`FolderFilterPath` incSub)) (mkFolderPath rawFp)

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
    , keyboardMacros    :: !(Maybe MacroStore)
      -- ^ 複数スロットのキーボードマクロ設定 (未設定時は 'Nothing')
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
        , "writing_goals"      Aeson..= p.writingGoals
        ] <> savedSearchesPair <> quickBarPair <> saveHooksPair
      where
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

    toEncoding p = Aeson.pairs
        (  "display"            Aeson..= p.display
        <> "enabled_extensions" Aeson..= p.enabledExtensions
        <> "extension_params"   Aeson..= p.extensionParams
        <> "custom_shortcuts"   Aeson..= p.customShortcuts
        <> "keyboard_macros"    Aeson..= p.keyboardMacros
        <> "writing_goals"      Aeson..= p.writingGoals
        <> (if null p.savedSearches then mempty else "saved_searches" Aeson..= p.savedSearches)
        <> maybe mempty ("quick_bar_commands" Aeson..=) p.quickBarCommands
        <> (if null p.saveHookCommands then mempty else "save_hook_commands" Aeson..= p.saveHookCommands)
        )

instance FromJSON UserPreferencesPayload where
    parseJSON = Aeson.withObject "UserPreferencesPayload" $ \ obj ->
        UserPreferencesPayload
            <$> obj Aeson..:? "display"
            <*> obj Aeson..:! "enabled_extensions" Aeson..!= []
            <*> obj Aeson..:! "extension_params"   Aeson..!= Map.empty
            <*> obj Aeson..:! "custom_shortcuts"   Aeson..!= Map.empty
            <*> obj Aeson..:? "keyboard_macros"
            <*> obj Aeson..:! "writing_goals"      Aeson..!= Map.empty
            <*> obj Aeson..:! "saved_searches"     Aeson..!= []
            <*> obj Aeson..:? "quick_bar_commands"
            <*> obj Aeson..:! "save_hook_commands" Aeson..!= []

-- | @GET /api/auth/preferences@ および @PUT /api/auth/preferences@ のレスポンス DTO。
-- 未保存ユーザーでは @version = 0@ かつ @updatedAt = Nothing@ を返す。
data UserPreferencesResponse = UserPreferencesResponse
    { version     :: !NonNegativeInt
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

    toEncoding res = Aeson.pairs
        (  "version"     Aeson..= res.version
        <> "updated_at"  Aeson..= res.updatedAt
        <> "preferences" Aeson..= res.preferences
        )

instance FromJSON UserPreferencesResponse where
    parseJSON = Aeson.withObject "UserPreferencesResponse" $ \ obj ->
        UserPreferencesResponse
            <$> obj Aeson..:  "version"
            <*> obj Aeson..:? "updated_at"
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

    toEncoding req = Aeson.pairs
        (  "preferences" Aeson..= req.preferences
        <> maybe mempty ("base_version" Aeson..=) req.baseVersion
        )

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

    toEncoding pos = Aeson.pairs
        (  "document_id"   Aeson..= pos.documentId
        <> "cursor_offset" Aeson..= pos.cursorOffset
        <> "scroll_top"    Aeson..= pos.scrollTop
        <> "updated_at"    Aeson..= pos.updatedAt
        )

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

    toEncoding res = Aeson.pairs
        ("cursors" Aeson..= res.cursors)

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

    toEncoding req = Aeson.pairs
        ("cursors" Aeson..= req.cursors)

instance FromJSON BatchUpsertCursorsRequest where
    parseJSON = Aeson.withObject "BatchUpsertCursorsRequest" $ \ obj ->
        BatchUpsertCursorsRequest <$> obj Aeson..: "cursors"

-- | @PUT /api/auth/preferences/cursors@ のレスポンス DTO。
data BatchUpsertCursorsResponse = BatchUpsertCursorsResponse
    { appliedCount :: !NonNegativeInt
      -- ^ 実際に新規登録または LWW 更新された件数
    , skippedCount :: !NonNegativeInt
      -- ^ 既存より古いタイムスタンプ・削除済み／非所有文書等でスキップされた件数
    } deriving (Eq, Show)

instance ToJSON BatchUpsertCursorsResponse where
    toJSON res = Aeson.object
        [ "applied_count" Aeson..= res.appliedCount
        , "skipped_count" Aeson..= res.skippedCount
        ]

    toEncoding res = Aeson.pairs
        (  "applied_count" Aeson..= res.appliedCount
        <> "skipped_count" Aeson..= res.skippedCount
        )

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

-- | 拡張コマンド別パラメータマップの最大コマンドキー数。
maxExtensionParamCommands :: Int
maxExtensionParamCommands = 64

-- | カスタムショートカットエントリの最大件数。
maxCustomShortcutsCount :: Int
maxCustomShortcutsCount = 128

-- | ショートカット対象識別子の最大文字数。
maxShortcutTargetLength :: Int
maxShortcutTargetLength = 128

-- | ショートカットキーコード文字列の最大文字数。
maxShortcutChordLength :: Int
maxShortcutChordLength = 64

-- | キーボードマクロスロットの最大件数 ('maxMacroSlots' と単一真実源で一致)。
maxMacroSlotsCount :: Int
maxMacroSlotsCount = maxMacroSlots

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
minWritingGoalValue = minWritingGoalChars

-- | 文書別目標文字数の最大値。
maxWritingGoalValue :: Int
maxWritingGoalValue = maxWritingGoalChars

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

-- | 'UserPreferencesPayload' の構造・件数・文字数・UTF-8 バイト長上限を 'ValidationError' で検証し、
-- 正規化済みペイロード・正規 JSON テキスト・UTF-8 バイト長を返す。
validateUserPreferencesPayloadV ::
       UserPreferencesPayload
    -> Either ValidationError (UserPreferencesPayload, Text, Int)
validateUserPreferencesPayloadV raw = do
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
        then Left (PreferencesValError (PreferencesPayloadTooLarge byteLen maxUserPreferencesBytes))
        else Right (normalized, canonicalText, byteLen)
  where
    validateEnabledExtensions :: [Text] -> Either ValidationError [Text]
    validateEnabledExtensions exts
        | length exts > maxEnabledExtensionsCount =
            Left (prefValidationErr "enabled_extensions" ("Too many enabled extensions (max " <> showInt maxEnabledExtensionsCount <> ")"))
        | otherwise = do
            validated <- traverse validateExtId exts
            Right (Set.toAscList (Set.fromList validated))

    validateExtId :: Text -> Either ValidationError Text
    validateExtId eid =
        either (Left . prefValidationErr "enabled_extensions") (Right . toText) (mkExtensionId eid)

    validateCommandKeyText :: Text -> Text -> Either ValidationError Text
    validateCommandKeyText fieldName rawKey =
        either (Left . prefValidationErr fieldName) (Right . toText) (parseExtensionCommandKey rawKey)

    validateQuickBarCommands :: Maybe [Text] -> Either ValidationError (Maybe [Text])
    validateQuickBarCommands Nothing = Right Nothing
    validateQuickBarCommands (Just cmds)
        | length cmds > maxQuickBarCommandsCount =
            Left (prefValidationErr "quick_bar_commands" ("Too many quick bar commands (max " <> showInt maxQuickBarCommandsCount <> ")"))
        | otherwise = do
            validated <- traverse (validateCommandKeyText "quick_bar_commands") cmds
            Right (Just (dedupPreserveOrder validated))

    validateSaveHookCommands :: [Text] -> Either ValidationError [Text]
    validateSaveHookCommands cmds
        | length cmds > maxSaveHookCommandsCount =
            Left (prefValidationErr "save_hook_commands" ("Too many save hook commands (max " <> showInt maxSaveHookCommandsCount <> ")"))
        | otherwise =
            dedupPreserveOrder <$> traverse (validateCommandKeyText "save_hook_commands") cmds

    validateExtensionParams :: Map Text (Map Text Text) -> Either ValidationError (Map Text (Map Text Text))
    validateExtensionParams paramsMap
        | Map.size paramsMap > maxExtensionParamCommands =
            Left (prefValidationErr "extension_params" ("Too many extension command parameter entries (max " <> showInt maxExtensionParamCommands <> ")"))
        | otherwise = do
            entries <- traverse validateCommandEntry (Map.toList paramsMap)
            Right (Map.fromList (filter (\ (_, m) -> not (Map.null m)) entries))

    validateCommandEntry :: (Text, Map Text Text) -> Either ValidationError (Text, Map Text Text)
    validateCommandEntry (cmdKey, innerMap) = do
        validKey <- validateCommandKeyText "extension_params" cmdKey
        when (Map.size innerMap > maxExtensionParamsPerCommand) $
            Left (prefValidationErr "extension_params" ("Too many parameters for one extension command (max " <> showInt maxExtensionParamsPerCommand <> ")"))
        innerEntries <- traverse validateParamPair (Map.toList innerMap)
        Right (validKey, Map.fromList innerEntries)

    validateParamPair :: (Text, Text) -> Either ValidationError (Text, Text)
    validateParamPair (k, v)
        | Txt.null (Txt.strip k) || Txt.length k > maxExtensionParamKeyLength || Txt.any Char.isControl k =
            Left (prefValidationErr "extension_params" "Invalid extension parameter key")
        | Txt.length v > maxExtensionParamValueLength || Txt.any (== '\0') v =
            Left (prefValidationErr "extension_params" "Invalid extension parameter value")
        | otherwise = Right (k, v)

    validateCustomShortcuts :: Map Text (Maybe Text) -> Either ValidationError (Map Text (Maybe Text))
    validateCustomShortcuts shortMap
        | Map.size shortMap > maxCustomShortcutsCount =
            Left (prefValidationErr "custom_shortcuts" ("Too many custom shortcuts (max " <> showInt maxCustomShortcutsCount <> ")"))
        | otherwise = do
            entries <- traverse validateShortcutEntry (Map.toList shortMap)
            Right (Map.fromList entries)

    validateShortcutEntry :: (Text, Maybe Text) -> Either ValidationError (Text, Maybe Text)
    validateShortcutEntry (target, mChord)
        | Txt.null (Txt.strip target) || Txt.length target > maxShortcutTargetLength || Txt.any Char.isControl target =
            Left (prefValidationErr "custom_shortcuts" "Invalid shortcut target identifier")
        | otherwise = case mChord of
            Nothing -> Right (target, Nothing)
            Just chord
                | Txt.null (Txt.strip chord) || Txt.length chord > maxShortcutChordLength || Txt.any Char.isControl chord ->
                    Left (prefValidationErr "custom_shortcuts" "Invalid shortcut chord string")
                | otherwise -> Right (target, Just (Txt.strip chord))

    validateKeyboardMacros :: Maybe MacroStore -> Either ValidationError (Maybe MacroStore)
    validateKeyboardMacros Nothing = Right Nothing
    validateKeyboardMacros (Just store) =
        either (Left . prefValidationErr "keyboard_macros") (Right . Just) (validateMacroStore store)

    validateWritingGoals :: Map DocumentId Int -> Either ValidationError (Map DocumentId Int)
    validateWritingGoals goalsMap
        | Map.size goalsMap > maxWritingGoalsCount =
            Left (prefValidationErr "writing_goals" ("Too many writing goals (max " <> showInt maxWritingGoalsCount <> ")"))
        | otherwise = do
            entries <- traverse validateGoalEntry (Map.toList goalsMap)
            Right (Map.fromList entries)

    validateGoalEntry :: (DocumentId, Int) -> Either ValidationError (DocumentId, Int)
    validateGoalEntry (did, g)
        | g < minWritingGoalValue || g > maxWritingGoalValue =
            Left (prefValidationErr "writing_goals" ("Writing goal must be between " <> showInt minWritingGoalValue <> " and " <> showInt maxWritingGoalValue))
        | otherwise = Right (did, g)

    validateSavedSearches :: [SavedSearch] -> Either ValidationError [SavedSearch]
    validateSavedSearches items
        | length items > maxSavedSearchesCount =
            Left (prefValidationErr "saved_searches" ("Too many saved searches (max " <> showInt maxSavedSearchesCount <> ")"))
        | otherwise = do
            validated <- traverse validateSavedSearchEntry items
            let ids :: [Text]
                ids = map (.ssId) validated
            if Set.size (Set.fromList ids) /= length ids
                then Left (prefValidationErr "saved_searches" "saved_searches contains duplicate id values")
                else Right validated

    validateSavedSearchEntry :: SavedSearch -> Either ValidationError SavedSearch
    validateSavedSearchEntry ss = do
        let cleanId :: Text
            cleanId = Txt.strip ss.ssId
            cleanName :: Text
            cleanName = Txt.strip ss.ssName
            normTagFilter :: TagFilter
            normTagFilter = case ss.ssTagFilter of
                TagFilterTags ts _ | tagSetSize ts == 0 -> TagFilterAll
                other                                   -> other
        when (Txt.null cleanId || cleanId /= ss.ssId || Txt.length cleanId > maxSavedSearchIdLength || Txt.any Char.isControl cleanId) $
            Left (prefValidationErr "saved_searches" "Saved search id must be 1..64 non-control characters")
        when (Txt.null cleanName || Txt.length cleanName > maxSavedSearchNameLength || Txt.any Char.isControl ss.ssName) $
            Left (prefValidationErr "saved_searches" "Saved search name must be 1..64 non-control characters")
        Right SavedSearch
            { ssId           = cleanId
            , ssName         = cleanName
            , ssQuery        = ss.ssQuery
            , ssTagFilter    = normTagFilter
            , ssFolderFilter = ss.ssFolderFilter
            , ssFormat       = ss.ssFormat
            , ssPinned       = ss.ssPinned
            , ssSort         = ss.ssSort
            }

-- | 'UserPreferencesPayload' を検証し、失敗時は統一経路 ('validationErrorToApiError') で 'ApiError' を返す。
validateUserPreferencesPayload ::
       UserPreferencesPayload
    -> Either ApiError (UserPreferencesPayload, Text, Int)
validateUserPreferencesPayload =
    either (Left . validationErrorToApiError) Right . validateUserPreferencesPayloadV

dedupPreserveOrder :: Ord a => [a] -> [a]
dedupPreserveOrder = go Set.empty
  where
    go :: Ord a => Set a -> [a] -> [a]
    go _ [] = []
    go seen (x : xs)
        | Set.member x seen = go seen xs
        | otherwise         = x : go (Set.insert x seen) xs

-- | @PUT /api/auth/preferences@ リクエスト全体を 'ValidationError' で検証し、
-- 正規化済みリクエスト・正規 JSON テキスト・UTF-8 バイト長を返す。
validateUpdateUserPreferencesRequestV ::
       UpdateUserPreferencesRequest
    -> Either ValidationError (UpdateUserPreferencesRequest, Text, Int)
validateUpdateUserPreferencesRequestV req = do
    case req.baseVersion of
        Just bv | bv < 0 ->
            Left (prefValidationErr "base_version" "base_version must be non-negative")
        _ -> Right ()
    (validPayload, canonicalText, byteLen) <- validateUserPreferencesPayloadV req.preferences
    Right
        ( UpdateUserPreferencesRequest
            { baseVersion = req.baseVersion
            , preferences = validPayload
            }
        , canonicalText
        , byteLen
        )

-- | @PUT /api/auth/preferences@ リクエスト全体を検証し、失敗時は統一経路で 'ApiError' を返す。
validateUpdateUserPreferencesRequest ::
       UpdateUserPreferencesRequest
    -> Either ApiError (UpdateUserPreferencesRequest, Text, Int)
validateUpdateUserPreferencesRequest =
    either (Left . validationErrorToApiError) Right . validateUpdateUserPreferencesRequestV

-- | @PUT /api/auth/preferences/cursors@ バッチリクエストを 'ValidationError' で検証・重複集約する。
-- 同一 @document_id@ がバッチ内に複数含まれる場合は最も新しい @updated_at@ のエントリを採用する。
validateBatchUpsertCursorsRequestV ::
       BatchUpsertCursorsRequest
    -> Either ValidationError BatchUpsertCursorsRequest
validateBatchUpsertCursorsRequestV req
    | length req.cursors > maxCursorSyncBatchSize =
        Left (prefValidationErr "cursors" ("Too many cursor entries in batch (max " <> showInt maxCursorSyncBatchSize <> ")"))
    | otherwise = do
        validated <- traverse validateCursorEntry req.cursors
        let deduped :: Map DocumentId SyncedCursorPosition
            deduped = foldl' insertLatest Map.empty validated
        Right BatchUpsertCursorsRequest
            { cursors = Map.elems deduped
            }
  where
    validateCursorEntry :: SyncedCursorPosition -> Either ValidationError SyncedCursorPosition
    validateCursorEntry pos
        | pos.cursorOffset < 0 || pos.cursorOffset > maxCursorOffsetValue =
            Left (prefValidationErr "cursor_offset" ("cursor_offset must be between 0 and " <> showInt maxCursorOffsetValue))
        | pos.scrollTop < 0 || pos.scrollTop > maxScrollTopValue =
            Left (prefValidationErr "scroll_top" ("scroll_top must be between 0 and " <> showInt maxScrollTopValue))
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

-- | @PUT /api/auth/preferences/cursors@ バッチリクエストを検証し、失敗時は統一経路で 'ApiError' を返す。
validateBatchUpsertCursorsRequest ::
       BatchUpsertCursorsRequest
    -> Either ApiError BatchUpsertCursorsRequest
validateBatchUpsertCursorsRequest =
    either (Left . validationErrorToApiError) Right . validateBatchUpsertCursorsRequestV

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
    , keyboardMacros    = mergeMacros (mBase >>= (.keyboardMacros)) serverP.keyboardMacros localP.keyboardMacros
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

    mergeMacros :: Maybe MacroStore -> Maybe MacroStore -> Maybe MacroStore -> Maybe MacroStore
    mergeMacros mB mS mL = case (mS, mL) of
        (Nothing, Nothing) -> Nothing
        (Just s,  Nothing) -> Just s
        (Nothing, Just l)  -> Just l
        (Just s,  Just l)  -> Just (mergeMacroStore mB s l)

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
                orderedIds = dedupPreserveOrder (map (.ssId) loc <> map (.ssId) srv)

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
            orderedIds = dedupPreserveOrder (map (.ssId) loc <> map (.ssId) srv)
        in  take maxSavedSearchesCount (mapMaybe (\ sid -> Map.lookup sid locMap <|> Map.lookup sid srvMap) orderedIds)

prefValidationErr :: Text -> Text -> ValidationError
prefValidationErr fieldName msg =
    PreferencesValError (PreferencesFieldInvalid fieldName msg)

showInt :: Int -> Text
showInt = Txt.pack . show
