{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | キーボードマクロおよびカスタムショートカット定義の JSON ファイルエクスポート・インポート用
-- 純粋コーデック・検証・マージロジック (M54 Phase 3)。
-- 既存の 'FileTransferClient' (@exportFile@ / @pickPrefsJsonFile@) と組み合わせ、
-- 新規 JSFFI を増やさずに端末間やユーザー間での定義ファイル共有を実現する。
module TamaTsuzura.Client.PrefsTransfer
    ( -- * 上限・スキーマ定数
      maxPrefsTransferFileBytes
    , prefsTransferSchemaVersion
    , macrosTransferKind
    , shortcutsTransferKind
      -- * エラー・結果型
    , PrefsTransferError(..)
    , MacroImportResult(..)
    , ShortcutImportResult(..)
      -- * マクロ定義 JSON エクスポート／インポート／マージ
    , buildMacrosExportFileName
    , buildMacrosExportSpec
    , parseMacrosImportJson
    , mergeImportedMacroStore
    , mergeImportedMacroStoreWithCount
      -- * ショートカット定義 JSON エクスポート／インポート
    , buildShortcutsExportFileName
    , buildShortcutsExportSpec
    , parseShortcutsImportJson
      -- * エラー表示整形
    , formatPrefsTransferError
    ) where

import           Data.Aeson                      (FromJSON(..))
import qualified Data.Aeson                      as Aeson
import qualified Data.Aeson.Key                  as AesonKey
import qualified Data.Aeson.KeyMap               as KeyMap
import qualified Data.Aeson.Types                as AesonTypes
import qualified Data.ByteString.Lazy            as LazyBS
import qualified Data.Foldable                   as Foldable
import           Data.List                       (partition)
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe, mapMaybe)
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import qualified Data.Text.Encoding              as TxtEnc
import qualified Data.Text.Foreign               as TxtForeign
import           Data.Time.Clock                 (UTCTime)
import           Data.Time.Format                (defaultTimeLocale, formatTime)
import           TamaTsuzura.Client.FileTransfer (ExportSpec(..), stripUtf8Bom)
import           TamaTsuzura.Client.I18n         (PrefsSyncUiMessages(..), UiMessages(..))
import           TamaTsuzura.Client.Macro
    ( MacroSlot(..)
    , MacroSlotId
    , MacroStep
    , MacroStore(..)
    , encodeMacroStoreValue
    , maxMacroSlots
    , quickSlotId
    , sanitizeMacroSlotName
    , sanitizeMacroSteps
    , sanitizeMacroStore
    )
import           TamaTsuzura.Client.Shortcuts
    ( CustomShortcutMap
    , ShortcutOverride(..)
    , ShortcutPlatform
    , ShortcutTarget(..)
    , encodeKeyChord
    , encodeShortcutTarget
    , parseKeyChord
    , parseShortcutTarget
    , sanitizeCustomShortcuts
    )
import           TamaTsuzura.Common.Preferences  (maxCustomShortcutsCount, maxUserPreferencesBytes)
import           TamaTsuzura.ExtensionApi        (CommandId, ExtensionId)

-- | マクロ／ショートカット定義 JSON ファイルの最大 UTF-8 バイト数 (256 KiB)。
-- サーバ側設定同期ペイロード上限 ('maxUserPreferencesBytes') と一致させる。
maxPrefsTransferFileBytes :: Int
maxPrefsTransferFileBytes = maxUserPreferencesBytes

-- | サポートする設定定義エクスポート JSON のスキーマバージョン。
prefsTransferSchemaVersion :: Int
prefsTransferSchemaVersion = 1

-- | マクロ定義 JSON ファイルの @kind@ 識別子。
macrosTransferKind :: Text
macrosTransferKind = "tamatsuzura-macros"

-- | カスタムショートカット定義 JSON ファイルの @kind@ 識別子。
shortcutsTransferKind :: Text
shortcutsTransferKind = "tamatsuzura-shortcuts"

-- | マクロ／ショートカット定義 JSON の読み込み・検証エラー。
data PrefsTransferError
    = PrefsTransferFileTooLarge !Int !Int
      -- ^ ファイルの UTF-8 バイト長が上限 (256 KiB) を超過 (実サイズ, 上限)
    | PrefsTransferInvalidJson !Text
      -- ^ JSON 構文不正またはルートがオブジェクトではない
    | PrefsTransferUnsupportedKind !Text !Text
      -- ^ @kind@ フィールドが期待値と一致しない (期待値, 実際値)
    | PrefsTransferUnsupportedVersion !Int
      -- ^ 未対応スキーマバージョン (指定バージョン)
    | PrefsTransferEmptyContent !Text
      -- ^ 取り込み可能な有効エントリが 0 件 (対象種別 @kind@)
    | PrefsTransferInvalidPayload !Text
      -- ^ 必須フィールド欠落・型不正・上限超過などのペイロード構造エラー
    deriving (Eq)

-- | マクロ定義 JSON の厳格検証・サニタイズ済み解析結果。
data MacroImportResult = MacroImportResult
    { importedStore     :: !MacroStore
      -- ^ 有効な非空スロットのみを含むサニタイズ済み 'MacroStore'
    , importedSlotCount :: !Int
      -- ^ 有効に解析できたマクロスロット件数
    , skippedSlotCount  :: !Int
      -- ^ 書式不正・空ステップ・ファイル内重複 ID・最大スロット上限超過で除外されたスロット件数
    , skippedStepCount  :: !Int
      -- ^ 有効スロット内で非対応コマンドやステップ上限超過により除外されたステップ件数
    } deriving (Eq)

-- | カスタムショートカット定義 JSON の厳格検証・サニタイズ済み解析結果。
data ShortcutImportResult = ShortcutImportResult
    { importedShortcuts :: !CustomShortcutMap
      -- ^ プラットフォーム検証・重複排除・サニタイズ済みのカスタムショートカットマップ
    , rawEntryCount     :: !Int
      -- ^ 入力 JSON の @shortcuts@ オブジェクトに含まれていた総エントリ数
    , appliedCount      :: !Int
      -- ^ 指定通りに有効適用されたカスタムエントリ数
    , skippedCount      :: !Int
      -- ^ 未知ターゲット・不正キー・予約キー・競合フォールバック等で除外されたエントリ数
    } deriving (Eq)

-- | マクロ定義 JSON のエクスポートファイル名 (@tamatsuzura-macros-YYYYMMDD-HHMMSS.json@) を生成する。
buildMacrosExportFileName :: UTCTime -> Text
buildMacrosExportFileName now =
    "tamatsuzura-macros-" <> Txt.pack (formatTime defaultTimeLocale "%Y%m%d-%H%M%S" now) <> ".json"

-- | 現在の 'MacroStore' からダウンロード用 JSON 'ExportSpec' を構築する。
buildMacrosExportSpec :: UTCTime -> MacroStore -> ExportSpec
buildMacrosExportSpec now store =
    let payload :: Aeson.Value
        payload = Aeson.object
            [ "kind"        Aeson..= macrosTransferKind
            , "version"     Aeson..= prefsTransferSchemaVersion
            , "exported_at" Aeson..= now
            , "macros"      Aeson..= encodeMacroStoreValue store
            ]
    in  ExportSpec
            { fileName = buildMacrosExportFileName now
            , mimeType = "application/json;charset=utf-8"
            , content  = encodeJsonText payload
            }

-- | マクロ定義 JSON テキストを厳格検証し、有効スロット集合と除外件数サマリを返す。
-- 不正 JSON・種別不一致・未知バージョン・256 KiB 超過・有効スロット 0 件は 'Left' を返す。
parseMacrosImportJson :: Text -> Either PrefsTransferError MacroImportResult
parseMacrosImportJson rawInput = do
    rootObj <- decodeAndValidateEnvelope macrosTransferKind rawInput
    macroObj <- requireObjectField "macros" rootObj
    rawSlotsArr <- requireArrayField "slots" macroObj
    mActiveSlot <- parseOptionalField "activeSlotId" macroObj
    mRepeatCount <- parseOptionalField "lastRepeatCount" macroObj
    mRepeatUntilEnd <- parseOptionalField "lastRepeatUntilEnd" macroObj
    let rawSlots :: [Aeson.Value]
        rawSlots = Foldable.toList rawSlotsArr
    if null rawSlots
        then Left (PrefsTransferEmptyContent macrosTransferKind)
        else do
            let initAcc :: MacroSlotParseAcc
                initAcc = MacroSlotParseAcc
                    { revSlots     = []
                    , skippedSlots = 0
                    , skippedSteps = 0
                    , seenIds      = Set.empty
                    }

                finalAcc :: MacroSlotParseAcc
                finalAcc = Foldable.foldl' stepSlot initAcc rawSlots

                validSlots :: [MacroSlot]
                validSlots = reverse finalAcc.revSlots
            if null validSlots
                then Left (PrefsTransferEmptyContent macrosTransferKind)
                else
                    let store :: MacroStore
                        store = sanitizeMacroStore MacroStore
                            { activeSlotId       = fromMaybe quickSlotId mActiveSlot
                            , slots              = validSlots
                            , lastRepeatCount    = fromMaybe 1 mRepeatCount
                            , lastRepeatUntilEnd = fromMaybe False mRepeatUntilEnd
                            }
                    in  Right MacroImportResult
                            { importedStore     = store
                            , importedSlotCount = length store.slots
                            , skippedSlotCount  = finalAcc.skippedSlots
                            , skippedStepCount  = finalAcc.skippedSteps
                            }
  where
    stepSlot :: MacroSlotParseAcc -> Aeson.Value -> MacroSlotParseAcc
    stepSlot acc slotVal =
        case parseStrictSlot slotVal of
            Nothing ->
                MacroSlotParseAcc
                    { revSlots     = acc.revSlots
                    , skippedSlots = acc.skippedSlots + 1
                    , skippedSteps = acc.skippedSteps
                    , seenIds      = acc.seenIds
                    }
            Just (slot, slotSkippedSteps)
                | Set.member slot.slotId acc.seenIds || Set.size acc.seenIds >= maxMacroSlots ->
                    MacroSlotParseAcc
                        { revSlots     = acc.revSlots
                        , skippedSlots = acc.skippedSlots + 1
                        , skippedSteps = acc.skippedSteps
                        , seenIds      = acc.seenIds
                        }
                | otherwise ->
                    MacroSlotParseAcc
                        { revSlots     = slot : acc.revSlots
                        , skippedSlots = acc.skippedSlots
                        , skippedSteps = acc.skippedSteps + slotSkippedSteps
                        , seenIds      = Set.insert slot.slotId acc.seenIds
                        }

    parseStrictSlot :: Aeson.Value -> Maybe (MacroSlot, Int)
    parseStrictSlot (Aeson.Object sObj) = do
        sidVal <- KeyMap.lookup "slotId" sObj
        sid <- AesonTypes.parseMaybe parseJSON sidVal
        rawName <- case KeyMap.lookup "name" sObj of
            Nothing         -> Just ""
            Just Aeson.Null -> Just ""
            Just nameVal    -> AesonTypes.parseMaybe parseJSON nameVal
        stepsArr <- case KeyMap.lookup "steps" sObj of
            Just (Aeson.Array arr) -> Just (Foldable.toList arr)
            _                      -> Nothing
        let validRaw :: [MacroStep]
            validRaw = mapMaybe (AesonTypes.parseMaybe parseJSON) stepsArr

            invalidCount :: Int
            invalidCount = length stepsArr - length validRaw

            sanitized :: [MacroStep]
            sanitized = sanitizeMacroSteps validRaw

            overflowCount :: Int
            overflowCount = max 0 (length validRaw - length sanitized)
        if null sanitized
            then Nothing
            else Just
                ( MacroSlot
                    { slotId = sid
                    , name   = sanitizeMacroSlotName rawName
                    , steps  = sanitized
                    }
                , invalidCount + overflowCount
                )
    parseStrictSlot _ = Nothing

-- | インポートした 'MacroStore' を既存の 'MacroStore' へ冪等にマージする。
-- 同一 'MacroSlotId' は上書き更新し、既存スロットは消去せず最大 'maxMacroSlots' 件まで追加する。
-- 第 2 戻り値には最大スロット上限 ('maxMacroSlots') 超過により追加できなかった新規スロット件数を返す。
mergeImportedMacroStoreWithCount :: MacroStore -> MacroStore -> (MacroStore, Int)
mergeImportedMacroStoreWithCount existing imported =
    let cleanExisting :: MacroStore
        cleanExisting = sanitizeMacroStore existing

        cleanImported :: MacroStore
        cleanImported = sanitizeMacroStore imported

        importedById :: Map MacroSlotId MacroSlot
        importedById = Map.fromList [(s.slotId, s) | s <- cleanImported.slots]

        existingUpdated :: [MacroSlot]
        existingUpdated =
            [ fromMaybe oldSlot (Map.lookup oldSlot.slotId importedById)
            | oldSlot <- cleanExisting.slots
            ]

        existingIds :: Set MacroSlotId
        existingIds = Set.fromList (map (.slotId) cleanExisting.slots)

        newSlots :: [MacroSlot]
        newSlots = filter (\ s -> Set.notMember s.slotId existingIds) cleanImported.slots

        remainingCapacity :: Int
        remainingCapacity = max 0 (maxMacroSlots - length existingUpdated)

        acceptedNewSlots :: [MacroSlot]
        acceptedNewSlots = take remainingCapacity newSlots

        droppedByLimit :: Int
        droppedByLimit = max 0 (length newSlots - length acceptedNewSlots)

        (newQuickSlots, newNamedSlots) = partition (\ s -> s.slotId == quickSlotId) acceptedNewSlots

        finalSlots :: [MacroSlot]
        finalSlots = newQuickSlots <> existingUpdated <> newNamedSlots

        nextActive :: MacroSlotId
        nextActive
            | any (\ s -> s.slotId == cleanImported.activeSlotId) finalSlots = cleanImported.activeSlotId
            | any (\ s -> s.slotId == cleanExisting.activeSlotId) finalSlots = cleanExisting.activeSlotId
            | otherwise = case finalSlots of
                (firstSlot : _) -> firstSlot.slotId
                []              -> quickSlotId

        mergedStore :: MacroStore
        mergedStore = sanitizeMacroStore MacroStore
            { activeSlotId       = nextActive
            , slots              = finalSlots
            , lastRepeatCount    = cleanImported.lastRepeatCount
            , lastRepeatUntilEnd = cleanImported.lastRepeatUntilEnd
            }
    in  (mergedStore, droppedByLimit)

-- | インポートした 'MacroStore' を既存の 'MacroStore' へ冪等にマージする純粋関数。
mergeImportedMacroStore :: MacroStore -> MacroStore -> MacroStore
mergeImportedMacroStore existing imported =
    fst (mergeImportedMacroStoreWithCount existing imported)

-- | ショートカット定義 JSON のエクスポートファイル名 (@tamatsuzura-shortcuts-YYYYMMDD-HHMMSS.json@) を生成する。
buildShortcutsExportFileName :: UTCTime -> Text
buildShortcutsExportFileName now =
    "tamatsuzura-shortcuts-" <> Txt.pack (formatTime defaultTimeLocale "%Y%m%d-%H%M%S" now) <> ".json"

-- | 現在の 'CustomShortcutMap' からダウンロード用 JSON 'ExportSpec' を構築する。
-- サーバ同期・IndexedDB と同一のターゲット／キー文字列表現 (@builtin:...@, @ext:...@, 無効化は @null@) を出力する。
buildShortcutsExportSpec :: UTCTime -> CustomShortcutMap -> ExportSpec
buildShortcutsExportSpec now customMap =
    let encodedShortcuts :: Aeson.Value
        encodedShortcuts = Aeson.Object $ KeyMap.fromList
            [ (AesonKey.fromText (encodeShortcutTarget target), val)
            | (target, ov) <- Map.toList customMap
            , Just val <- [encodeOverride target ov]
            ]

        payload :: Aeson.Value
        payload = Aeson.object
            [ "kind"        Aeson..= shortcutsTransferKind
            , "version"     Aeson..= prefsTransferSchemaVersion
            , "exported_at" Aeson..= now
            , "shortcuts"   Aeson..= encodedShortcuts
            ]
    in  ExportSpec
            { fileName = buildShortcutsExportFileName now
            , mimeType = "application/json;charset=utf-8"
            , content  = encodeJsonText payload
            }
  where
    encodeOverride :: ShortcutTarget -> ShortcutOverride -> Maybe Aeson.Value
    encodeOverride _                 (OverrideChord chord) = Just (Aeson.String (encodeKeyChord chord))
    encodeOverride TargetBuiltin{}   OverrideDisabled      = Just Aeson.Null
    encodeOverride TargetExtension{} OverrideDisabled      = Nothing
    encodeOverride TargetMacroSlot{} OverrideDisabled      = Nothing

-- | カスタムショートカット定義 JSON テキストを厳格検証し、
-- 現在のプラットフォームおよび拡張カタログ基準でサニタイズした 'CustomShortcutMap' を返す。
-- 明示的な空オブジェクト @{}@ は既定設定リセットとして受け入れ、1 件以上存在するにもかかわらず
-- 有効適用件数が 0 件となった場合は既存設定の誤消去を防ぐため 'Left' ('PrefsTransferEmptyContent') を返す。
parseShortcutsImportJson ::
       ShortcutPlatform
    -> Set (ExtensionId, CommandId)
    -> Text
    -> Either PrefsTransferError ShortcutImportResult
parseShortcutsImportJson platform knownExtCmds rawInput = do
    rootObj <- decodeAndValidateEnvelope shortcutsTransferKind rawInput
    scObj <- requireObjectField "shortcuts" rootObj
    let rawEntries :: [(AesonKey.Key, Aeson.Value)]
        rawEntries = KeyMap.toList scObj

        rawCount :: Int
        rawCount = length rawEntries
    if rawCount > maxCustomShortcutsCount
        then Left (PrefsTransferInvalidPayload "Too many shortcut entries")
        else
            let candidateMap :: CustomShortcutMap
                candidateMap = Map.fromList
                    [ (target, ov)
                    | (k, v) <- rawEntries
                    , Just target <- [parseShortcutTarget (AesonKey.toText k)]
                    , Just ov <- [decodeOverrideValue target v]
                    ]

                sanitized :: CustomShortcutMap
                sanitized = sanitizeCustomShortcuts platform knownExtCmds candidateMap

                applied :: Int
                applied = length
                    [ ()
                    | (target, origOv) <- Map.toList candidateMap
                    , Map.lookup target sanitized == Just origOv
                    ]

                skipped :: Int
                skipped = max 0 (rawCount - applied)
            in  if rawCount > 0 && applied == 0
                    then Left (PrefsTransferEmptyContent shortcutsTransferKind)
                    else Right ShortcutImportResult
                        { importedShortcuts = sanitized
                        , rawEntryCount     = rawCount
                        , appliedCount      = applied
                        , skippedCount      = skipped
                        }
  where
    decodeOverrideValue :: ShortcutTarget -> Aeson.Value -> Maybe ShortcutOverride
    decodeOverrideValue TargetBuiltin{}   Aeson.Null        = Just OverrideDisabled
    decodeOverrideValue TargetExtension{} Aeson.Null        = Nothing
    decodeOverrideValue TargetMacroSlot{} Aeson.Null        = Nothing
    decodeOverrideValue _                 (Aeson.String s)  = OverrideChord <$> parseKeyChord s
    decodeOverrideValue _                 _                 = Nothing

-- | 'PrefsTransferError' をユーザー向けの日本語エラーメッセージへ変換する。
formatPrefsTransferError :: UiMessages -> PrefsTransferError -> Text
formatPrefsTransferError msgs err =
    let pUi :: PrefsSyncUiMessages
        pUi = msgs.prefsSyncUi
    in  case err of
            PrefsTransferFileTooLarge{} ->
                pUi.errTransferFileTooLarge
            PrefsTransferInvalidJson{} ->
                pUi.errTransferInvalidJson
            PrefsTransferUnsupportedKind expected _actual
                | expected == macrosTransferKind -> pUi.errTransferWrongKindMacros
                | otherwise                      -> pUi.errTransferWrongKindShortcuts
            PrefsTransferUnsupportedVersion ver ->
                pUi.errTransferUnsupportedVersionPrefix
                    <> Txt.pack (show ver)
                    <> pUi.errTransferUnsupportedVersionSuffix
            PrefsTransferEmptyContent kind
                | kind == macrosTransferKind -> pUi.errTransferEmptyMacros
                | otherwise                  -> pUi.errTransferEmptyShortcuts
            PrefsTransferInvalidPayload{} ->
                pUi.errTransferInvalidPayload

-- 内部補助型・関数群

data MacroSlotParseAcc = MacroSlotParseAcc
    { revSlots     :: ![MacroSlot]
    , skippedSlots :: !Int
    , skippedSteps :: !Int
    , seenIds      :: !(Set MacroSlotId)
    }

encodeJsonText :: Aeson.Value -> Text
encodeJsonText =
    TxtEnc.decodeUtf8Lenient . LazyBS.toStrict . Aeson.encode

decodeAndValidateEnvelope :: Text -> Text -> Either PrefsTransferError Aeson.Object
decodeAndValidateEnvelope expectedKind rawInput = do
    let rawBytes :: Int
        rawBytes = TxtForeign.lengthWord8 rawInput
    if rawBytes > maxPrefsTransferFileBytes
        then Left (PrefsTransferFileTooLarge rawBytes maxPrefsTransferFileBytes)
        else do
            let cleanText :: Text
                cleanText = stripUtf8Bom rawInput
            rootVal <- case Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 cleanText) of
                Left err  -> Left (PrefsTransferInvalidJson (Txt.pack err))
                Right val -> Right val
            obj <- case rootVal of
                Aeson.Object o -> Right o
                _              -> Left (PrefsTransferInvalidJson "Root value must be a JSON object")
            validateKind expectedKind obj
            validateVersion obj
            Right obj

validateKind :: Text -> Aeson.Object -> Either PrefsTransferError ()
validateKind expectedKind obj = case KeyMap.lookup "kind" obj of
    Nothing -> Left (PrefsTransferInvalidPayload "Missing kind field")
    Just (Aeson.String actualKind)
        | actualKind == expectedKind -> Right ()
        | otherwise                  -> Left (PrefsTransferUnsupportedKind expectedKind actualKind)
    Just _  -> Left (PrefsTransferInvalidPayload "Invalid kind field")

validateVersion :: Aeson.Object -> Either PrefsTransferError ()
validateVersion obj = case KeyMap.lookup "version" obj of
    Nothing  -> Left (PrefsTransferInvalidPayload "Missing version field")
    Just val -> case AesonTypes.parseEither parseJSON val of
        Left _ -> Left (PrefsTransferInvalidPayload "Invalid version field")
        Right (ver :: Int)
            | ver == prefsTransferSchemaVersion -> Right ()
            | otherwise                         -> Left (PrefsTransferUnsupportedVersion ver)

requireObjectField :: AesonKey.Key -> Aeson.Object -> Either PrefsTransferError Aeson.Object
requireObjectField key obj = case KeyMap.lookup key obj of
    Just (Aeson.Object inner) -> Right inner
    _                         -> Left (PrefsTransferInvalidPayload ("Missing or invalid object field: " <> AesonKey.toText key))

requireArrayField :: AesonKey.Key -> Aeson.Object -> Either PrefsTransferError Aeson.Array
requireArrayField key obj = case KeyMap.lookup key obj of
    Just (Aeson.Array arr) -> Right arr
    _                      -> Left (PrefsTransferInvalidPayload ("Missing or invalid array field: " <> AesonKey.toText key))

parseOptionalField :: FromJSON a => AesonKey.Key -> Aeson.Object -> Either PrefsTransferError (Maybe a)
parseOptionalField key obj = case KeyMap.lookup key obj of
    Nothing         -> Right Nothing
    Just Aeson.Null -> Right Nothing
    Just val        -> case AesonTypes.parseEither parseJSON val of
        Left _  -> Left (PrefsTransferInvalidPayload ("Invalid optional field: " <> AesonKey.toText key))
        Right x -> Right (Just x)

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show PrefsTransferError
deriving instance Show MacroImportResult
deriving instance Show ShortcutImportResult
#endif
