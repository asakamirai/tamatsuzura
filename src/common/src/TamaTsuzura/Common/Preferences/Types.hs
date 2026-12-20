{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | ユーザー設定同期・文書別カーソル位置同期の DTO および JSON シリアライズ定義。
module TamaTsuzura.Common.Preferences.Types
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
    ) where

import           Data.Aeson                    (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                    as Aeson
import           Data.Aeson.Types              (Pair)
import qualified Data.Aeson.Types              as AesonTypes
import           Data.Map.Strict               (Map)
import qualified Data.Map.Strict               as Map
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import           Data.Time.Clock               (UTCTime)
import           TamaTsuzura.Common.Api.Query
    ( DocumentSortOrder
    , FolderFilter(..)
    , SearchQuery
    , TagFilter(..)
    , TagFilterMode(..)
    , defaultTagFilterMode
    , mkSearchQuery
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
import           TamaTsuzura.Common.Macro      (MacroStore)
import           TamaTsuzura.Common.Quantity   (NonNegativeInt)
import           TamaTsuzura.Common.ToText     (ToText(..))
import           TamaTsuzura.Common.Util       (dedupPreserveOrder)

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
savedSearchTagWire TagFilterAll            = (emptyTagSet, defaultTagFilterMode, False)
savedSearchTagWire TagFilterUntagged       = (emptyTagSet, defaultTagFilterMode, True)
savedSearchTagWire (TagFilterTags ts mode) = (ts, mode, False)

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
