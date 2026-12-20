{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE ScopedTypeVariables   #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | ユーザー別拡張設定・ローカル状態・テンプレートキャッシュ・カーソル位置・文書別表示モード記憶の
-- 型定義・サニタイズ・IndexedDB JSON コーデック。
module TamaTsuzura.Client.OfflineSync.PrefsStorage
    ( -- * ユーザー別拡張・同期設定
      UserExtensionPrefs(..)
    , defaultUserExtensionPrefs
    , userExtensionPrefsToServerPayload
    , serverPayloadToUserExtensionPrefs
    , sanitizePinnedQuickCommands
    , sanitizeSaveHookCommands
    , sanitizeSavedSearches
    , sanitizeRecentDocIds
    , sanitizeWritingGoalsMap
    , upsertWritingGoal
    , renameWritingGoalInMap
    , encodeUserExtensionPrefsJson
    , decodeUserExtensionPrefsJson
    , encodeCachedTemplatesJson
    , decodeCachedTemplatesJson
    , encodeUserLocalStateJson
    , decodeUserLocalStateJson
    , decodeRecentDocIdsValue
    , decodeCachedTemplatesValue
    , UserExtPrefsRecord(..)
    , userExtPrefsRecordToPrefs
      -- * 文書別カーソル・スクロール位置記憶
    , DocumentCursorPosition(..)
    , maxStoredCursorPositions
    , toSyncedCursorPosition
    , fromSyncedCursorPosition
    , mergeServerCursorPositions
    , normalizeScrollTop
    , clampCursorOffsetToBody
    , clampCursorPositionToBody
    , filterCursorPositionsForUser
    , renameCursorPositionInMap
    , encodeDocumentCursorPositionJson
    , encodeDocumentCursorPositionListJson
    , decodeDocumentCursorPositionListJson
      -- * 文書別 Markdown 表示モード記憶
    , DocumentViewMode(..)
    , maxStoredDocViewModes
    , filterDocViewModesForUser
    , renameDocViewModeInMap
    , encodeDocumentViewModeJson
    , decodeDocumentViewModeListJson
      -- * 共有ローカル仮 ID 判定・IndexedDB 配列デコード補助
    , localDocumentIdPrefix
    , isLocalDocumentId
    , decodeStoreListJson
    ) where

import           Data.Aeson                              (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                              as Aeson
import qualified Data.Aeson.Key                          as AesonKey
import qualified Data.Aeson.KeyMap                       as AesonKeyMap
import qualified Data.Aeson.Types                        as AesonTypes
import qualified Data.ByteString.Lazy                    as LazyBS
import qualified Data.Char                               as Char
import           Data.Map.Strict                         (Map)
import qualified Data.Map.Strict                         as Map
import           Data.Set                                (Set)
import qualified Data.Set                                as Set
import           Data.Text                               (Text)
import qualified Data.Text                               as Txt
import qualified Data.Text.Encoding                      as TxtEnc
import           Data.Time.Clock                         (UTCTime)
import           TamaTsuzura.Client.EditorBridge
    ( maxStoredWritingGoals
    , sanitizeWritingGoal
    )
import           TamaTsuzura.Client.Ffi                  (decodeFfiEnvelopeWithLegacy)
import           TamaTsuzura.Client.Macro
    ( MacroStore
    , defaultMacroStore
    , encodeMacroStoreValue
    , parseMacroStoreValue
    , sanitizeMacroStore
    )
import           TamaTsuzura.Client.OfflineSync.Settings (EditorViewMode)
import           TamaTsuzura.Client.QuickPalette         (maxRecentDocuments)
import           TamaTsuzura.Client.Shortcuts
    ( CustomShortcutMap
    , ShortcutOverride(..)
    , ShortcutTarget(..)
    , encodeKeyChord
    , encodeShortcutTarget
    , parseKeyChord
    , parseShortcutTarget
    )
import           TamaTsuzura.Common.Api                  (TagFilter(..))
import           TamaTsuzura.Common.Auth                 (UserId)
import           TamaTsuzura.Common.Document
    ( DocumentId
    , mkDocumentId
    , tagSetSize
    )
import           TamaTsuzura.Common.Preferences
    ( SavedSearch(..)
    , SyncedCursorPosition(..)
    , SyncedDisplaySettings
    , UserPreferencesPayload(..)
    , maxCursorOffsetValue
    , maxExtensionParamValueLength
    , maxQuickBarCommandsCount
    , maxSaveHookCommandsCount
    , maxSavedSearchIdLength
    , maxSavedSearchNameLength
    , maxSavedSearchesCount
    , maxScrollTopValue
    )
import           TamaTsuzura.Common.Template             (DocumentTemplate)
import           TamaTsuzura.Common.Text                 (ToText(..))
import           TamaTsuzura.Common.Validation           (maxTemplatesPerUser)
import           TamaTsuzura.ExtensionApi                (CommandId(..), ExtensionId(..))

-- | オフライン新規作成文書に割り当てるローカル仮 ID の接頭辞。
-- サーバ発番の UUID / 16 進 ID と衝突しない名前空間として予約する。
localDocumentIdPrefix :: Text
localDocumentIdPrefix = "local-"

-- | 指定された 'DocumentId' がオフライン新規作成のローカル仮 ID か判定する。
isLocalDocumentId :: DocumentId -> Bool
isLocalDocumentId docId = Txt.isPrefixOf localDocumentIdPrefix (toText docId)

-- | IndexedDB の配列返却系 JSFFI エンベロープ (統一形式／レガシー形式) を共通デコードする。
decodeStoreListJson :: forall a. FromJSON a => Text -> Text -> Either Text [a]
decodeStoreListJson storeLabel =
    decodeFfiEnvelopeWithLegacy storeLabel "items" ("Failed to read " <> storeLabel)

-- | ユーザー別に永続化する拡張機能・ショートカット・キーボードマクロ・文書別目標文字数・
-- 端末共通表示設定およびマルチ端末同期メタデータ ('prefsVersion', 'prefsDirty', 'lastSyncedPayload')。
-- 端末ローカル専用の最近開いた文書履歴 (@user_local_state@) およびテンプレートキャッシュ (@cached_templates@)
-- は IndexedDB v9 で別ストアへ分離した (M78 RF-WEB-05)。
data UserExtensionPrefs = UserExtensionPrefs
    { enabledIds          :: !(Set ExtensionId)
      -- ^ 有効化された拡張機能 ID 集合
    , commandParams       :: !(Map (ExtensionId, CommandId) (Map Text Text))
      -- ^ コマンド別パラメータ設定マップ
    , customShortcuts     :: !CustomShortcutMap
      -- ^ カスタムショートカット設定マップ (標準 38 操作 + 拡張コマンド)
    , keyboardMacros      :: !MacroStore
      -- ^ 複数スロットのキーボードマクロ設定・手順データ
    , writingGoals        :: !(Map DocumentId Int)
      -- ^ 文書別の目標文字数マップ (正整数・最大 'maxStoredWritingGoals' 件)
    , savedSearches       :: ![SavedSearch]
      -- ^ 保存済み検索（スマートビュー）一覧 (最大 'maxSavedSearchesCount' 件)
    , pinnedQuickCommands :: !(Maybe [(ExtensionId, CommandId)])
      -- ^ 拡張クイックバーのピン留めコマンド順 ('Nothing' は既定の有効拡張先頭 1 件表示)
    , saveHookCommands    :: ![(ExtensionId, CommandId)]
      -- ^ オプトインの保存前自動整形 (Format on Save) コマンド順 (最大 'maxSaveHookCommandsCount' 件)
    , syncedDisplay       :: !(Maybe SyncedDisplaySettings)
      -- ^ ユーザー別の端末共通表示設定 (12 項目、M54 以前の旧レコードは 'Nothing')
    , prefsVersion        :: !Int
      -- ^ サーバ側設定同期の最終確定バージョン (0 は未同期)
    , prefsDirty          :: !Bool
      -- ^ サーバ未送信のローカル設定変更があるか
    , lastSyncedPayload   :: !(Maybe UserPreferencesPayload)
      -- ^ 直近同期確定時の共通祖先ペイロード (409 競合時・オフライン復帰時の 3-way マージ用)
    } deriving (Eq)

-- | 空の既定 'UserExtensionPrefs'。
defaultUserExtensionPrefs :: UserExtensionPrefs
defaultUserExtensionPrefs = UserExtensionPrefs
    { enabledIds          = Set.empty
    , commandParams       = Map.empty
    , customShortcuts     = Map.empty
    , keyboardMacros      = defaultMacroStore
    , writingGoals        = Map.empty
    , savedSearches       = []
    , pinnedQuickCommands = Nothing
    , saveHookCommands    = []
    , syncedDisplay       = Nothing
    , prefsVersion        = 0
    , prefsDirty          = False
    , lastSyncedPayload   = Nothing
    }

-- | ローカル 'UserExtensionPrefs' をサーバ送信用の 'UserPreferencesPayload' へ変換する。
-- 未同期ローカル仮文書 (@local-*@) の目標文字数は他端末へ不要な仮キーを送らないよう除外する。
userExtensionPrefsToServerPayload :: UserExtensionPrefs -> UserPreferencesPayload
userExtensionPrefsToServerPayload prefs = UserPreferencesPayload
    { display           = prefs.syncedDisplay
    , enabledExtensions = map toText (Set.toAscList prefs.enabledIds)
    , extensionParams   = Map.fromList
        [ (toText extId <> "/" <> toText cmdId, sanitizedMap)
        | ((extId, cmdId), pMap) <- Map.toList prefs.commandParams
        , let sanitizedMap = Map.map (Txt.take maxExtensionParamValueLength . Txt.filter (/= '\0')) pMap
        , not (Map.null sanitizedMap)
        ]
    , customShortcuts   = Map.fromList
        [ (encodeShortcutTarget target, val)
        | (target, ov) <- Map.toList prefs.customShortcuts
        , Just val <- [encodeOverrideMaybe target ov]
        ]
    , keyboardMacros    = Just (sanitizeMacroStore prefs.keyboardMacros)
    , writingGoals      = sanitizeWritingGoalsMap
        (Map.filterWithKey (\ did _ -> not (isLocalDocumentId did)) prefs.writingGoals)
    , savedSearches     = sanitizeSavedSearches prefs.savedSearches
    , quickBarCommands  = fmap (take maxQuickBarCommandsCount . map (\ (extId, cmdId) -> toText extId <> "/" <> toText cmdId)) prefs.pinnedQuickCommands
    , saveHookCommands  = take maxSaveHookCommandsCount (map (\ (extId, cmdId) -> toText extId <> "/" <> toText cmdId) prefs.saveHookCommands)
    }
  where
    encodeOverrideMaybe :: ShortcutTarget -> ShortcutOverride -> Maybe (Maybe Text)
    encodeOverrideMaybe _                 (OverrideChord chord) = Just (Just (encodeKeyChord chord))
    encodeOverrideMaybe TargetBuiltin{}   OverrideDisabled      = Just Nothing
    encodeOverrideMaybe TargetExtension{} OverrideDisabled      = Nothing
    encodeOverrideMaybe TargetMacroSlot{} OverrideDisabled      = Nothing

-- | サーバから取得した 'UserPreferencesPayload' とバージョン番号から 'UserExtensionPrefs' を復元する。
-- ローカルのみに存在する未同期仮文書 (@local-*@) の目標文字数は保持する。
serverPayloadToUserExtensionPrefs ::
       Int
    -> UserPreferencesPayload
    -> Map DocumentId Int
    -> UserExtensionPrefs
serverPayloadToUserExtensionPrefs ver payload existingLocalGoals =
    let localOnlyGoals :: Map DocumentId Int
        localOnlyGoals = Map.filterWithKey (\ did _ -> isLocalDocumentId did) existingLocalGoals
    in  UserExtensionPrefs
            { enabledIds          = Set.fromList [ExtensionId rawId | rawId <- payload.enabledExtensions, not (Txt.null (Txt.strip rawId))]
            , commandParams       = Map.fromList
                [ ((ExtensionId extRaw, CommandId cmdRaw), pMap)
                | (keyTxt, pMap) <- Map.toList payload.extensionParams
                , let (extRaw, afterSlash) = Txt.breakOn "/" keyTxt
                , not (Txt.null (Txt.strip extRaw))
                , Just cmdRaw <- [Txt.stripPrefix "/" afterSlash]
                , not (Txt.null (Txt.strip cmdRaw))
                , not (Map.null pMap)
                ]
            , customShortcuts     = Map.fromList
                [ (target, ov)
                | (rawTarget, mChord) <- Map.toList payload.customShortcuts
                , Just target <- [parseShortcutTarget rawTarget]
                , Just ov <- [decodeMaybeChord target mChord]
                ]
            , keyboardMacros      = maybe defaultMacroStore sanitizeMacroStore payload.keyboardMacros
            , writingGoals        = sanitizeWritingGoalsMap (Map.union localOnlyGoals payload.writingGoals)
            , savedSearches       = sanitizeSavedSearches payload.savedSearches
            , pinnedQuickCommands = fmap decodeQuickBarKeys payload.quickBarCommands
            , saveHookCommands    = decodeSaveHookKeys payload.saveHookCommands
            , syncedDisplay       = payload.display
            , prefsVersion        = max 0 ver
            , prefsDirty          = False
            , lastSyncedPayload   = Just payload
            }
  where
    decodeMaybeChord :: ShortcutTarget -> Maybe Text -> Maybe ShortcutOverride
    decodeMaybeChord TargetBuiltin{}   Nothing     = Just OverrideDisabled
    decodeMaybeChord TargetExtension{} Nothing     = Nothing
    decodeMaybeChord TargetMacroSlot{} Nothing     = Nothing
    decodeMaybeChord _                 (Just rawC) = OverrideChord <$> parseKeyChord rawC

-- | ピン留めクイックバーコマンド一覧を既知コマンド集合と件数上限 ('maxQuickBarCommandsCount') 内へ順序保持・重複除去で正規化する。
sanitizePinnedQuickCommands ::
       Set (ExtensionId, CommandId)
    -> Maybe [(ExtensionId, CommandId)]
    -> Maybe [(ExtensionId, CommandId)]
sanitizePinnedQuickCommands _         Nothing     = Nothing
sanitizePinnedQuickCommands knownKeys (Just cmds) =
    Just (take maxQuickBarCommandsCount (go Set.empty cmds))
  where
    go :: Set (ExtensionId, CommandId) -> [(ExtensionId, CommandId)] -> [(ExtensionId, CommandId)]
    go _    []       = []
    go seen (k : ks)
        | not (Set.member k knownKeys) || Set.member k seen = go seen ks
        | otherwise                                         = k : go (Set.insert k seen) ks

-- | 保存前自動整形 (Format on Save) コマンド一覧を許可済みコマンド集合と件数上限 ('maxSaveHookCommandsCount') 内へ正規化する。
sanitizeSaveHookCommands ::
       Set (ExtensionId, CommandId)
    -> [(ExtensionId, CommandId)]
    -> [(ExtensionId, CommandId)]
sanitizeSaveHookCommands eligibleKeys = take maxSaveHookCommandsCount . go Set.empty
  where
    go :: Set (ExtensionId, CommandId) -> [(ExtensionId, CommandId)] -> [(ExtensionId, CommandId)]
    go _    []       = []
    go seen (k : ks)
        | not (Set.member k eligibleKeys) || Set.member k seen = go seen ks
        | otherwise                                            = k : go (Set.insert k seen) ks

decodeSaveHookKeys :: [Text] -> [(ExtensionId, CommandId)]
decodeSaveHookKeys = take maxSaveHookCommandsCount . decodeCmdPairKeys

decodeQuickBarKeys :: [Text] -> [(ExtensionId, CommandId)]
decodeQuickBarKeys = take maxQuickBarCommandsCount . decodeCmdPairKeys

decodeCmdPairKeys :: [Text] -> [(ExtensionId, CommandId)]
decodeCmdPairKeys = go Set.empty
  where
    go :: Set (ExtensionId, CommandId) -> [Text] -> [(ExtensionId, CommandId)]
    go _    []              = []
    go seen (rawKey : rest) =
        let (extRaw, afterSlash) = Txt.breakOn "/" (Txt.strip rawKey)
        in  case Txt.stripPrefix "/" afterSlash of
                Just cmdRaw
                    | not (Txt.null extRaw)
                        && not (Txt.null cmdRaw)
                        && not (Txt.isInfixOf "/" cmdRaw) ->
                            let pair :: (ExtensionId, CommandId)
                                pair = (ExtensionId extRaw, CommandId cmdRaw)
                            in  if Set.member pair seen
                                    then go seen rest
                                    else pair : go (Set.insert pair seen) rest
                _ -> go seen rest

-- | 保存済み検索一覧の重複 ID を排除し、サーバ検証 ('validateUserPreferencesPayload') と同一の不変条件
-- （ID/名前長・非制御文字・上限件数 'maxSavedSearchesCount'）へ安全に正規化する。
sanitizeSavedSearches :: [SavedSearch] -> [SavedSearch]
sanitizeSavedSearches = take maxSavedSearchesCount . go Set.empty
  where
    go :: Set Text -> [SavedSearch] -> [SavedSearch]
    go _    []          = []
    go seen (ss : rest) =
        let cleanId :: Text
            cleanId = Txt.strip (Txt.take maxSavedSearchIdLength (Txt.strip (Txt.filter (not . Char.isControl) ss.ssId)))

            cleanName :: Text
            cleanName = Txt.take maxSavedSearchNameLength (Txt.strip (Txt.filter (not . Char.isControl) ss.ssName))

            normTagFilter :: TagFilter
            normTagFilter = case ss.ssTagFilter of
                TagFilterTags ts _ | tagSetSize ts == 0 -> TagFilterAll
                other                                   -> other
        in  if Txt.null cleanId || Txt.null cleanName || Set.member cleanId seen
                then go seen rest
                else
                    let normalized :: SavedSearch
                        normalized = SavedSearch
                            { ssId           = cleanId
                            , ssName         = cleanName
                            , ssQuery        = ss.ssQuery
                            , ssTagFilter    = normTagFilter
                            , ssFolderFilter = ss.ssFolderFilter
                            , ssFormat       = ss.ssFormat
                            , ssPinned       = ss.ssPinned
                            , ssSort         = ss.ssSort
                            }
                    in  normalized : go (Set.insert cleanId seen) rest

-- | 最近開いた文書 ID 履歴 (MRU) の重複を順序保持で排除し、上限件数 ('maxRecentDocuments') 内へ正規化する。
sanitizeRecentDocIds :: [DocumentId] -> [DocumentId]
sanitizeRecentDocIds = take maxRecentDocuments . loop Set.empty
  where
    loop :: Set DocumentId -> [DocumentId] -> [DocumentId]
    loop _    []           = []
    loop seen (did : rest)
        | Set.member did seen = loop seen rest
        | otherwise           = did : loop (Set.insert did seen) rest

-- | 文書別目標文字数マップを許可範囲および最大件数へ安全にサニタイズする。
sanitizeWritingGoalsMap :: Map DocumentId Int -> Map DocumentId Int
sanitizeWritingGoalsMap rawMap =
    Map.fromList
        ( take maxStoredWritingGoals
            [ (did, validGoal)
            | (did, g) <- Map.toList rawMap
            , Just validGoal <- [sanitizeWritingGoal g]
            ]
        )

-- | 指定文書の目標文字数を上限件数 ('maxStoredWritingGoals') 内で登録・更新する。
-- 既存件数が上限に達している場合でも対象文書 (@local-*@ 仮 ID を含む) が辞書順で切り捨てられないよう、
-- 他エントリを最大 @maxStoredWritingGoals - 1@ 件に抑えた上で当該文書を確実に保持する。
upsertWritingGoal :: DocumentId -> Int -> Map DocumentId Int -> Map DocumentId Int
upsertWritingGoal docId rawGoal rawMap =
    case sanitizeWritingGoal rawGoal of
        Nothing        -> sanitizeWritingGoalsMap rawMap
        Just validGoal ->
            let sanitizedOthers :: Map DocumentId Int
                sanitizedOthers =
                    Map.fromList
                        ( take (max 0 (maxStoredWritingGoals - 1))
                            [ (did, validOther)
                            | (did, g) <- Map.toList (Map.delete docId rawMap)
                            , Just validOther <- [sanitizeWritingGoal g]
                            ]
                        )
            in  Map.insert docId validGoal sanitizedOthers

-- | オフライン作成文書の ID 昇格 (@local-*@ → サーバ ID) 時に目標文字数エントリのキーを付け替える。
renameWritingGoalInMap :: DocumentId -> DocumentId -> Map DocumentId Int -> Map DocumentId Int
renameWritingGoalInMap oldId newId goalsMap
    | oldId == newId = goalsMap
    | otherwise      = case Map.lookup oldId goalsMap of
        Nothing -> goalsMap
        Just g  ->
            let withoutOld :: Map DocumentId Int
                withoutOld = Map.delete oldId goalsMap
            in  Map.insertWith (\ _ existing -> existing) newId g withoutOld

-- | ユーザー別の拡張機能・ショートカット・キーボードマクロ・目標文字数・同期メタデータ設定を IndexedDB (@user_ext_prefs@) 保存用 JSON へエンコードする。
-- @recentDocIds@ (@user_local_state@) および @cachedTemplates@ (@cached_templates@) は別ストアへ分離したため含めない。
encodeUserExtensionPrefsJson :: UserId -> UserExtensionPrefs -> Text
encodeUserExtensionPrefsJson uid prefs =
    TxtEnc.decodeUtf8Lenient $ LazyBS.toStrict $ Aeson.encode $ Aeson.object $
        [ "ownerId"           Aeson..= uid
        , "enabledExtensions" Aeson..= map toText (Set.toList prefs.enabledIds)
        , "extensionParams"   Aeson..= encodedParams
        , "customShortcuts"   Aeson..= encodedShortcuts
        , "keyboardMacros"    Aeson..= encodeMacroStoreValue prefs.keyboardMacros
        , "writingGoals"      Aeson..= sanitizeWritingGoalsMap prefs.writingGoals
        , "savedSearches"     Aeson..= sanitizeSavedSearches prefs.savedSearches
        , "prefsVersion"      Aeson..= max 0 prefs.prefsVersion
        , "prefsDirty"        Aeson..= prefs.prefsDirty
        ]
            <> maybe [] (\ pins -> ["pinnedQuickCommands" Aeson..= map (\ (extId, cmdId) -> toText extId <> "/" <> toText cmdId) (take maxQuickBarCommandsCount pins)]) prefs.pinnedQuickCommands
            <> [ "saveHookCommands" Aeson..= map (\ (extId, cmdId) -> toText extId <> "/" <> toText cmdId) (take maxSaveHookCommandsCount prefs.saveHookCommands)
               | not (null prefs.saveHookCommands)
               ]
            <> maybe [] (\ sd -> ["syncedDisplay" Aeson..= sd]) prefs.syncedDisplay
            <> maybe [] (\ bp -> ["lastSyncedPayload" Aeson..= bp]) prefs.lastSyncedPayload
  where
    encodedParams :: Map Text (Map Text Text)
    encodedParams = Map.fromList
        [ (toText extId <> "/" <> toText cmdId, pMap)
        | ((extId, cmdId), pMap) <- Map.toList prefs.commandParams
        , not (Map.null pMap)
        ]

    encodedShortcuts :: Aeson.Value
    encodedShortcuts = Aeson.Object $ AesonKeyMap.fromList
        [ (AesonKey.fromText (encodeShortcutTarget target), val)
        | (target, ov) <- Map.toList prefs.customShortcuts
        , Just val <- [encodeOverride target ov]
        ]

    encodeOverride :: ShortcutTarget -> ShortcutOverride -> Maybe Aeson.Value
    encodeOverride _                 (OverrideChord chord) = Just (Aeson.String (encodeKeyChord chord))
    encodeOverride TargetBuiltin{}   OverrideDisabled      = Just Aeson.Null
    encodeOverride TargetExtension{} OverrideDisabled      = Nothing
    encodeOverride TargetMacroSlot{} OverrideDisabled      = Nothing

-- | IndexedDB (@user_ext_prefs@) から読み込んだ生 JSON レコードの中間表現。
-- 単一文書ダイレクト起動ブートストラップ ('DocumentLocalBootstrap') からも再利用するため公開する。
data UserExtPrefsRecord = UserExtPrefsRecord
    { enabledRaw       :: ![Text]
      -- ^ 有効化拡張 ID の生文字列一覧
    , paramsRaw        :: !(Map Text (Map Text Text))
      -- ^ コマンド別パラメータ設定の生マップ
    , shortcutsRaw     :: !(Maybe Aeson.Value)
      -- ^ カスタムショートカット設定の生 JSON 値
    , macrosRaw        :: !(Maybe Aeson.Value)
      -- ^ キーボードマクロ設定の生 JSON 値
    , goalsRaw         :: !(Maybe Aeson.Value)
      -- ^ 文書別目標文字数マップの生 JSON 値
    , savedSearchesRaw :: !(Maybe Aeson.Value)
      -- ^ 保存済み検索一覧の生 JSON 値
    , pinnedQuickRaw   :: !(Maybe Aeson.Value)
      -- ^ ピン留めクイックバーコマンド一覧の生 JSON 値
    , saveHooksRaw     :: !(Maybe Aeson.Value)
      -- ^ 保存前自動整形コマンド一覧の生 JSON 値
    , syncedDisplayRaw :: !(Maybe SyncedDisplaySettings)
      -- ^ 端末共通表示設定 (破損時は 'Nothing' へ安全フォールバック)
    , prefsVersionRaw  :: !Int
      -- ^ サーバ同期確定バージョン (0 以上)
    , prefsDirtyRaw    :: !Bool
      -- ^ サーバ未送信変更の有無
    , lastSyncedRaw    :: !(Maybe UserPreferencesPayload)
      -- ^ 直近同期確定時の共通祖先ペイロード (破損時は 'Nothing' へ安全フォールバック)
    } deriving (Eq)

instance FromJSON UserExtPrefsRecord where
    parseJSON = Aeson.withObject "UserExtPrefsRecord" $ \ obj ->
        UserExtPrefsRecord
            <$> obj Aeson..:? "enabledExtensions" Aeson..!= []
            <*> obj Aeson..:? "extensionParams"   Aeson..!= Map.empty
            <*> obj Aeson..:? "customShortcuts"
            <*> obj Aeson..:? "keyboardMacros"
            <*> obj Aeson..:? "writingGoals"
            <*> obj Aeson..:? "savedSearches"
            <*> obj Aeson..:? "pinnedQuickCommands"
            <*> obj Aeson..:? "saveHookCommands"
            <*> ((>>= AesonTypes.parseMaybe parseJSON) <$> obj Aeson..:? "syncedDisplay")
            <*> (max 0 <$> obj Aeson..:? "prefsVersion" Aeson..!= 0)
            <*> obj Aeson..:? "prefsDirty"        Aeson..!= False
            <*> ((>>= AesonTypes.parseMaybe parseJSON) <$> obj Aeson..:? "lastSyncedPayload")

-- | JSFFI の @loadUserExtPrefs()@ 応答 JSON をデコードする。
-- 統一エンベロープ (@{ ok: true, data }@ / @{ ok: false, code, message }@) とレガシー形式の双方を受容する。
decodeUserExtensionPrefsJson :: Text -> Either Text (Maybe UserExtensionPrefs)
decodeUserExtensionPrefsJson rawJson =
    fmap (fmap userExtPrefsRecordToPrefs)
        (decodeFfiEnvelopeWithLegacy "user_ext_prefs" "prefs" "Failed to read user_ext_prefs" rawJson)

-- | ユーザー別テンプレートキャッシュ (@cached_templates@) 保存用 JSON へエンコードする。
encodeCachedTemplatesJson :: UserId -> [DocumentTemplate] -> Text
encodeCachedTemplatesJson uid tpls =
    TxtEnc.decodeUtf8Lenient $ LazyBS.toStrict $ Aeson.encode $ Aeson.object
        [ "ownerId"   Aeson..= uid
        , "templates" Aeson..= take maxTemplatesPerUser tpls
        ]

-- | JSFFI の @loadCachedTemplates()@ 応答 JSON をデコードする。
-- 個別に破損したテンプレート要素は破棄し、正常な他テンプレートを保全する。
decodeCachedTemplatesJson :: Text -> Either Text [DocumentTemplate]
decodeCachedTemplatesJson rawJson =
    maybe [] decodeCachedTemplatesValue
        <$> decodeFfiEnvelopeWithLegacy "cached_templates" "templates" "Failed to read cached_templates" rawJson

-- | ユーザー別の端末ローカル状態 (@user_local_state@: 最近開いた文書 ID 履歴) 保存用 JSON へエンコードする。
encodeUserLocalStateJson :: UserId -> [DocumentId] -> Text
encodeUserLocalStateJson uid docIds =
    TxtEnc.decodeUtf8Lenient $ LazyBS.toStrict $ Aeson.encode $ Aeson.object
        [ "ownerId"      Aeson..= uid
        , "recentDocIds" Aeson..= map toText (sanitizeRecentDocIds docIds)
        ]

newtype UserLocalStateRecord = UserLocalStateRecord
    { recentDocIdsRaw :: Maybe Aeson.Value
    } deriving (Eq)

instance FromJSON UserLocalStateRecord where
    parseJSON = Aeson.withObject "UserLocalStateRecord" $ \ obj ->
        UserLocalStateRecord <$> obj Aeson..:? "recentDocIds"

-- | JSFFI の @loadUserLocalState()@ 応答 JSON から最近開いた文書 ID 一覧をデコードする。
decodeUserLocalStateJson :: Text -> Either Text [DocumentId]
decodeUserLocalStateJson rawJson =
    maybe [] (\ (rec :: UserLocalStateRecord) -> decodeRecentDocIdsValue rec.recentDocIdsRaw)
        <$> decodeFfiEnvelopeWithLegacy "user_local_state" "state" "Failed to read user_local_state" rawJson

-- | JSON 値から最近開いた文書 ID 一覧を安全に復元・正規化する (不正 ID は破棄)。
decodeRecentDocIdsValue :: Maybe Aeson.Value -> [DocumentId]
decodeRecentDocIdsValue (Just val) = case AesonTypes.parseMaybe parseJSON val :: Maybe [Text] of
    Just rawIds -> sanitizeRecentDocIds [ did | rawId <- rawIds, Right did <- [mkDocumentId rawId] ]
    Nothing     -> []
decodeRecentDocIdsValue Nothing = []

-- | JSON 要素配列から妥当な 'DocumentTemplate' のみを上限件数内で復元する (破損要素は個別破棄)。
decodeCachedTemplatesValue :: [Aeson.Value] -> [DocumentTemplate]
decodeCachedTemplatesValue xs =
    take maxTemplatesPerUser
        [ tpl
        | rawItem <- xs
        , Just tpl <- [AesonTypes.parseMaybe parseJSON rawItem]
        ]

-- | 中間表現 'UserExtPrefsRecord' を検証・サニタイズ済みの 'UserExtensionPrefs' へ変換する。
userExtPrefsRecordToPrefs :: UserExtPrefsRecord -> UserExtensionPrefs
userExtPrefsRecordToPrefs rec = UserExtensionPrefs
    { enabledIds          = Set.fromList [ExtensionId rawId | rawId <- rec.enabledRaw, not (Txt.null (Txt.strip rawId))]
    , commandParams       = Map.fromList
        [ ((ExtensionId extRaw, CommandId cmdRaw), pMap)
        | (keyTxt, pMap) <- Map.toList rec.paramsRaw
        , let (extRaw, afterSlash) = Txt.breakOn "/" keyTxt
        , not (Txt.null (Txt.strip extRaw))
        , Just cmdRaw <- [Txt.stripPrefix "/" afterSlash]
        , not (Txt.null (Txt.strip cmdRaw))
        , not (Map.null pMap)
        ]
    , customShortcuts     = decodeCustomShortcutsValue rec.shortcutsRaw
    , keyboardMacros      = parseMacroStoreValue rec.macrosRaw
    , writingGoals        = decodeWritingGoalsValue rec.goalsRaw
    , savedSearches       = decodeSavedSearchesValue rec.savedSearchesRaw
    , pinnedQuickCommands = decodePinnedQuickValue rec.pinnedQuickRaw
    , saveHookCommands    = decodeSaveHooksValue rec.saveHooksRaw
    , syncedDisplay       = rec.syncedDisplayRaw
    , prefsVersion        = rec.prefsVersionRaw
    , prefsDirty          = rec.prefsDirtyRaw
    , lastSyncedPayload   = rec.lastSyncedRaw
    }
  where
    decodeWritingGoalsValue :: Maybe Aeson.Value -> Map DocumentId Int
    decodeWritingGoalsValue (Just (Aeson.Object km)) =
        sanitizeWritingGoalsMap $ Map.fromList
            [ (did, validGoal)
            | (k, v) <- AesonKeyMap.toList km
            , Right did <- [mkDocumentId (AesonKey.toText k)]
            , Just rawGoal <- [AesonTypes.parseMaybe parseJSON v :: Maybe Int]
            , Just validGoal <- [sanitizeWritingGoal rawGoal]
            ]
    decodeWritingGoalsValue _ = Map.empty

    decodeSavedSearchesValue :: Maybe Aeson.Value -> [SavedSearch]
    decodeSavedSearchesValue (Just val) = case AesonTypes.parseMaybe parseJSON val :: Maybe [Aeson.Value] of
        Just xs -> sanitizeSavedSearches
            [ ss
            | rawItem <- xs
            , Just ss <- [AesonTypes.parseMaybe parseJSON rawItem]
            ]
        Nothing -> []
    decodeSavedSearchesValue Nothing = []

    decodePinnedQuickValue :: Maybe Aeson.Value -> Maybe [(ExtensionId, CommandId)]
    decodePinnedQuickValue (Just val) = case AesonTypes.parseMaybe parseJSON val :: Maybe [Aeson.Value] of
        Just xs -> Just (decodeQuickBarKeys [ s | Aeson.String s <- xs ])
        Nothing -> Nothing
    decodePinnedQuickValue Nothing = Nothing

    decodeSaveHooksValue :: Maybe Aeson.Value -> [(ExtensionId, CommandId)]
    decodeSaveHooksValue (Just val) = case AesonTypes.parseMaybe parseJSON val :: Maybe [Aeson.Value] of
        Just xs -> decodeSaveHookKeys [ s | Aeson.String s <- xs ]
        Nothing -> []
    decodeSaveHooksValue Nothing = []

    decodeCustomShortcutsValue :: Maybe Aeson.Value -> CustomShortcutMap
    decodeCustomShortcutsValue (Just (Aeson.Object km)) = Map.fromList
        [ (target, ov)
        | (k, v) <- AesonKeyMap.toList km
        , Just target <- [parseShortcutTarget (AesonKey.toText k)]
        , Just ov     <- [decodeOverride target v]
        ]
    decodeCustomShortcutsValue _ = Map.empty

    decodeOverride :: ShortcutTarget -> Aeson.Value -> Maybe ShortcutOverride
    decodeOverride TargetBuiltin{}   Aeson.Null        = Just OverrideDisabled
    decodeOverride TargetExtension{} Aeson.Null        = Nothing
    decodeOverride TargetMacroSlot{} Aeson.Null        = Nothing
    decodeOverride _                 (Aeson.String tx) = OverrideChord <$> parseKeyChord tx
    decodeOverride _                 _                 = Nothing

-- | クライアントの 'DocumentCursorPosition' をサーバ同期用 'SyncedCursorPosition' へ変換する。
-- 上限 ('maxCursorOffsetValue' / 'maxScrollTopValue') へも安全クランプし、破損レコードによるバッチ全体 400 拒否を防ぐ。
toSyncedCursorPosition :: DocumentCursorPosition -> SyncedCursorPosition
toSyncedCursorPosition pos = SyncedCursorPosition
    { documentId   = pos.docId
    , cursorOffset = min maxCursorOffsetValue (max 0 pos.cursorOffset)
    , scrollTop    = min maxScrollTopValue (max 0 pos.scrollTop)
    , updatedAt    = pos.updatedAt
    }

-- | サーバ同期用 'SyncedCursorPosition' をユーザー所有者付きの 'DocumentCursorPosition' へ変換する。
fromSyncedCursorPosition :: UserId -> SyncedCursorPosition -> DocumentCursorPosition
fromSyncedCursorPosition uid pos = DocumentCursorPosition
    { ownerId      = uid
    , docId        = pos.documentId
    , cursorOffset = min maxCursorOffsetValue (max 0 pos.cursorOffset)
    , scrollTop    = min maxScrollTopValue (max 0 pos.scrollTop)
    , updatedAt    = pos.updatedAt
    }

-- | サーバから取得したカーソル位置一覧をローカルマップへ LWW (@updatedAt@) でマージする。
-- 戻り値は @(マージ後マップ, ローカルより新しく IndexedDB へ書き戻すべき重複排除済みエントリ一覧)@。
mergeServerCursorPositions ::
       UserId
    -> [SyncedCursorPosition]
    -> Map DocumentId DocumentCursorPosition
    -> (Map DocumentId DocumentCursorPosition, [DocumentCursorPosition])
mergeServerCursorPositions uid serverList localMap =
    let (mergedMap, updatedMap) = foldl' step (localMap, Map.empty) serverList
    in  (mergedMap, Map.elems updatedMap)
  where
    step ::
           (Map DocumentId DocumentCursorPosition, Map DocumentId DocumentCursorPosition)
        -> SyncedCursorPosition
        -> (Map DocumentId DocumentCursorPosition, Map DocumentId DocumentCursorPosition)
    step (accMap, updatedAcc) srvPos =
        let incoming :: DocumentCursorPosition
            incoming = fromSyncedCursorPosition uid srvPos
        in  case Map.lookup srvPos.documentId accMap of
                Just existing | existing.updatedAt >= incoming.updatedAt ->
                    (accMap, updatedAcc)
                _ ->
                    ( Map.insert srvPos.documentId incoming accMap
                    , Map.insert srvPos.documentId incoming updatedAcc
                    )

-- | IndexedDB のカーソル位置ストアで保持する最大レコード件数 (LRU 追い出し上限)。
-- 起動時の省メモリ方針 (M14) に従い、古い文書の記録が無制限に肥大化するのを防ぐ。
maxStoredCursorPositions :: Int
maxStoredCursorPositions = 500

-- | 文書ごとの最後のカーソル位置およびエディタ内スクロール位置。
-- 同一ブラウザ上の別ユーザーへの情報漏洩および @local-*@ 仮 ID 衝突を防ぐため、
-- 所有者 ID ('ownerId') と文書 ID ('docId') の組で識別する。
data DocumentCursorPosition = DocumentCursorPosition
    { ownerId      :: !UserId
      -- ^ 所有者ユーザー ID
    , docId        :: !DocumentId
      -- ^ 対象文書 ID
    , cursorOffset :: !Int
      -- ^ CodeMirror 6 準拠の UTF-16 文字オフセット (0 以上)
    , scrollTop    :: !Int
      -- ^ エディタ内スクロール位置 (px、0 以上)
    , updatedAt    :: !UTCTime
      -- ^ 最終更新日時 (UTC、LRU 上限整理用)
    } deriving (Eq)

instance ToJSON DocumentCursorPosition where
    toJSON pos = Aeson.object
        [ "ownerId"      Aeson..= pos.ownerId
        , "docId"        Aeson..= pos.docId
        , "cursorOffset" Aeson..= max 0 pos.cursorOffset
        , "scrollTop"    Aeson..= max 0 pos.scrollTop
        , "updatedAt"    Aeson..= pos.updatedAt
        ]

parseNonNegativeIntField :: Aeson.Object -> Aeson.Key -> AesonTypes.Parser Int
parseNonNegativeIntField obj key = do
    mVal <- obj Aeson..:? key
    pure $ case mVal of
        Just val -> case Aeson.fromJSON val of
            Aeson.Success (d :: Double)
                | isNaN d || isInfinite d -> 0
                | d <= 0                  -> 0
                | d >= 1.0e8              -> 100000000
                | otherwise               -> round d
            Aeson.Error _ -> 0
        Nothing -> 0

instance FromJSON DocumentCursorPosition where
    parseJSON = Aeson.withObject "DocumentCursorPosition" $ \ obj ->
        DocumentCursorPosition
            <$> obj Aeson..: "ownerId"
            <*> obj Aeson..: "docId"
            <*> parseNonNegativeIntField obj "cursorOffset"
            <*> parseNonNegativeIntField obj "scrollTop"
            <*> obj Aeson..: "updatedAt"

-- | エディタ内スクロール位置 (px) を 0 以上へ正規化する。
normalizeScrollTop :: Int -> Int
normalizeScrollTop = max 0

-- | 指定された UTF-16 オフセットを文書本文の範囲 @[0, doc.length]@ へ安全にクランプする。
-- CodeMirror 6 と同様に改行コード (@CRLF@ / @CR@) を @LF@ 1 単位として扱い、
-- サロゲートペア (BMP 外文字・絵文字等) の中央に落ちた場合は直前の文字境界へ丸めて文字破壊を防ぐ。
clampCursorOffsetToBody :: Text -> Int -> Int
clampCursorOffsetToBody body rawOffset
    | rawOffset <= 0 = 0
    | otherwise      = go 0 body
  where
    go :: Int -> Text -> Int
    go !acc remTxt = case Txt.uncons remTxt of
        Nothing -> acc
        Just (ch, rest)
            | acc >= rawOffset -> acc
            | ch == '\r' ->
                let nextRest :: Text
                    nextRest = case Txt.uncons rest of
                        Just ('\n', afterLf) -> afterLf
                        _                    -> rest
                in  go (acc + 1) nextRest
            | otherwise ->
                let unitWidth :: Int
                    unitWidth = if Char.ord ch > 0xFFFF then 2 else 1
                in  if acc + unitWidth > rawOffset
                        then acc
                        else go (acc + unitWidth) rest

-- | 保存済みカーソル・スクロール位置を現在の本文長へ安全にクランプ・正規化する。
clampCursorPositionToBody :: Text -> DocumentCursorPosition -> DocumentCursorPosition
clampCursorPositionToBody body pos = DocumentCursorPosition
    { ownerId      = pos.ownerId
    , docId        = pos.docId
    , cursorOffset = clampCursorOffsetToBody body pos.cursorOffset
    , scrollTop    = normalizeScrollTop pos.scrollTop
    , updatedAt    = pos.updatedAt
    }

-- | 読み込んだカーソル位置レコード一覧から指定ユーザーの所有分のみを抽出し、
-- 文書 ID マップへ変換する (同一文書が重複していた場合は 'updatedAt' が新しい方を優先する)。
filterCursorPositionsForUser :: UserId -> [DocumentCursorPosition] -> Map DocumentId DocumentCursorPosition
filterCursorPositionsForUser uid =
    foldl' step Map.empty
  where
    step :: Map DocumentId DocumentCursorPosition -> DocumentCursorPosition -> Map DocumentId DocumentCursorPosition
    step acc pos
        | pos.ownerId /= uid = acc
        | otherwise          = Map.insertWith pickNewer pos.docId normalized acc
      where
        normalized :: DocumentCursorPosition
        normalized = DocumentCursorPosition
            { ownerId      = pos.ownerId
            , docId        = pos.docId
            , cursorOffset = max 0 pos.cursorOffset
            , scrollTop    = normalizeScrollTop pos.scrollTop
            , updatedAt    = pos.updatedAt
            }

        pickNewer :: DocumentCursorPosition -> DocumentCursorPosition -> DocumentCursorPosition
        pickNewer candidate existing =
            if candidate.updatedAt >= existing.updatedAt then candidate else existing

-- | オフライン作成文書 (@local-*@) の正規 ID 昇格時に、メモリ上のカーソル位置マップのキーを付け替える。
-- 指定ユーザー所有の旧 ID レコードのみを移行し、旧 ID エントリは削除する。
renameCursorPositionInMap ::
       UserId
    -> DocumentId
    -> DocumentId
    -> Map DocumentId DocumentCursorPosition
    -> Map DocumentId DocumentCursorPosition
renameCursorPositionInMap uid oldDocId newDocId cursorMap
    | oldDocId == newDocId = cursorMap
    | otherwise            = case Map.lookup oldDocId cursorMap of
        Just pos | pos.ownerId == uid ->
            let migrated :: DocumentCursorPosition
                migrated = DocumentCursorPosition
                    { ownerId      = pos.ownerId
                    , docId        = newDocId
                    , cursorOffset = pos.cursorOffset
                    , scrollTop    = pos.scrollTop
                    , updatedAt    = pos.updatedAt
                    }
            in  Map.insert newDocId migrated (Map.delete oldDocId cursorMap)
        _ ->
            cursorMap

-- | 'DocumentCursorPosition' を IndexedDB 保存用 JSON テキストへエンコードする。
encodeDocumentCursorPositionJson :: DocumentCursorPosition -> Text
encodeDocumentCursorPositionJson =
    TxtEnc.decodeUtf8Lenient . LazyBS.toStrict . Aeson.encode

-- | 複数件の 'DocumentCursorPosition' を一括 IndexedDB 保存用 JSON 配列テキストへエンコードする。
encodeDocumentCursorPositionListJson :: [DocumentCursorPosition] -> Text
encodeDocumentCursorPositionListJson =
    TxtEnc.decodeUtf8Lenient . LazyBS.toStrict . Aeson.encode

-- | JSFFI の @listCursorPositions()@ 応答 JSON をデコードする。
decodeDocumentCursorPositionListJson :: Text -> Either Text [DocumentCursorPosition]
decodeDocumentCursorPositionListJson = decodeStoreListJson "doc_cursor_positions"

-- | IndexedDB の文書別表示モード記憶ストア (@doc_view_modes@) のユーザーあたり保持上限件数 (LRU 追い出し上限)。
maxStoredDocViewModes :: Int
maxStoredDocViewModes = 500

-- | Markdown 文書ごとの端末ローカル表示モード記憶レコード。
-- サーバ DB へは送信せず、所有者 ID ('ownerId') と文書 ID ('docId') の複合キーで
-- 同一ブラウザ上の他ユーザーや @local-*@ 仮 ID と分離して IndexedDB へ保持する。
data DocumentViewMode = DocumentViewMode
    { ownerId   :: !UserId
      -- ^ 所有者ユーザー ID
    , docId     :: !DocumentId
      -- ^ 対象文書 ID
    , viewMode  :: !EditorViewMode
      -- ^ 記憶済み表示モード (編集・分割・閲覧)
    , updatedAt :: !UTCTime
      -- ^ 最終更新日時 (UTC、LRU 上限整理用)
    } deriving (Eq)

instance ToJSON DocumentViewMode where
    toJSON rec = Aeson.object
        [ "ownerId"   Aeson..= rec.ownerId
        , "docId"     Aeson..= rec.docId
        , "viewMode"  Aeson..= rec.viewMode
        , "updatedAt" Aeson..= rec.updatedAt
        ]

instance FromJSON DocumentViewMode where
    parseJSON = Aeson.withObject "DocumentViewMode" $ \ obj ->
        DocumentViewMode
            <$> obj Aeson..: "ownerId"
            <*> obj Aeson..: "docId"
            <*> obj Aeson..: "viewMode"
            <*> obj Aeson..: "updatedAt"

-- | 読み込んだ文書別表示モードレコード一覧から指定ユーザー所有分のみを抽出し、
-- 文書 ID マップへ変換する (同一文書が重複していた場合は 'updatedAt' が新しい方を優先する)。
filterDocViewModesForUser :: UserId -> [DocumentViewMode] -> Map DocumentId EditorViewMode
filterDocViewModesForUser uid =
    Map.map (.viewMode) . foldl' step Map.empty
  where
    step :: Map DocumentId DocumentViewMode -> DocumentViewMode -> Map DocumentId DocumentViewMode
    step acc rec
        | rec.ownerId /= uid = acc
        | otherwise          = Map.insertWith pickNewer rec.docId rec acc

    pickNewer :: DocumentViewMode -> DocumentViewMode -> DocumentViewMode
    pickNewer candidate existing =
        if candidate.updatedAt >= existing.updatedAt then candidate else existing

-- | オフライン作成文書 (@local-*@) の正規 ID 昇格時に、メモリ上の文書別表示モードマップのキーを付け替える。
-- 昇格先 ID に既に新しい記憶が存在する場合は既存値を優先し、旧 ID エントリのみを削除する。
renameDocViewModeInMap ::
       DocumentId
    -> DocumentId
    -> Map DocumentId EditorViewMode
    -> Map DocumentId EditorViewMode
renameDocViewModeInMap oldDocId newDocId viewModeMap
    | oldDocId == newDocId = viewModeMap
    | otherwise            = case Map.lookup oldDocId viewModeMap of
        Nothing -> viewModeMap
        Just oldMode ->
            let cleaned :: Map DocumentId EditorViewMode
                cleaned = Map.delete oldDocId viewModeMap
            in  if Map.member newDocId cleaned
                    then cleaned
                    else Map.insert newDocId oldMode cleaned

-- | 'DocumentViewMode' を IndexedDB 保存用 JSON テキストへエンコードする。
encodeDocumentViewModeJson :: DocumentViewMode -> Text
encodeDocumentViewModeJson =
    TxtEnc.decodeUtf8Lenient . LazyBS.toStrict . Aeson.encode

-- | JSFFI の @listDocViewModes()@ 応答 JSON をデコードする。
decodeDocumentViewModeListJson :: Text -> Either Text [DocumentViewMode]
decodeDocumentViewModeListJson = decodeStoreListJson "doc_view_modes"

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show UserExtensionPrefs
deriving instance Show DocumentCursorPosition
deriving instance Show DocumentViewMode
#endif
