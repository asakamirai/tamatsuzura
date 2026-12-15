{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE ScopedTypeVariables   #-}

-- | キーボードマクロストアのサニタイズ・厳格検証・3-way マージ・スロット操作・寛容互換デコーダ。
module TamaTsuzura.Common.Macro.Store
    ( defaultMacroStore
    , clampMacroRepeatCount
    , sanitizeMacroSlotName
    , sanitizeMacroSteps
    , sanitizeMacroStore
    , validateMacroStore
    , mergeMacroStore
    , findMacroSlot
    , getActiveMacroSlot
    , setActiveMacroSlot
    , upsertRecordedMacro
    , saveMacroAsNewSlot
    , duplicateMacroSlot
    , renameMacroSlot
    , deleteMacroSlot
    , deleteMacroStepAt
    , moveMacroStep
    , updateLastRepeatPrefs
    , summarizeMacroStep
    , encodeMacroStoreValue
    , parseMacroStoreValue
    ) where

import           Data.Aeson                      (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                      as Aeson
import           Data.Aeson.Types                (Parser, parseMaybe)
import qualified Data.Char                       as Char
import           Data.List                       (find)
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe, mapMaybe)
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           TamaTsuzura.Common.ExtensionKey (maxExtensionIdLength)
import           TamaTsuzura.Common.Macro.Types
    ( MacroMarkdownAction(..)
    , MacroSearchSnapshot(..)
    , MacroSlot(..)
    , MacroSlotId(..)
    , MacroStep(..)
    , MacroStore(..)
    , cleanSnapshotQuery
    , isValidMacroSlotId
    , maxMacroNameLength
    , maxMacroRepeatCount
    , maxMacroSlots
    , maxMacroSteps
    , maxMacroTextChars
    , quickSlotId
    , sanitizeMacroParamMap
    )
import           TamaTsuzura.Common.ToText       (ToText(..))
import           TamaTsuzura.Common.Util         (dedupByPreserveOrder, showInt)

-- | 空の初期 'MacroStore' (クイックスロット選択、直前回数 1)。
defaultMacroStore :: MacroStore
defaultMacroStore = MacroStore
    { activeSlotId       = quickSlotId
    , slots              = []
    , lastRepeatCount    = 1
    , lastRepeatUntilEnd = False
    }

-- | 反復回数を安全範囲 (@1..'maxMacroRepeatCount'@) へクランプする。
clampMacroRepeatCount :: Int -> Int
clampMacroRepeatCount n
    | n < 1                   = 1
    | n > maxMacroRepeatCount = maxMacroRepeatCount
    | otherwise               = n

-- | マクロスロット名から制御文字（NUL 含む）および前後空白を除去し上限文字数 ('maxMacroNameLength') へ正規化する。
sanitizeMacroSlotName :: Text -> Text
sanitizeMacroSlotName =
    Txt.take maxMacroNameLength . Txt.strip . Txt.filter (not . Char.isControl)

-- | マクロステップ列を上限件数とテキスト長上限で正規化する。
sanitizeMacroSteps :: [MacroStep] -> [MacroStep]
sanitizeMacroSteps =
    take maxMacroSteps . map normalizeStep
  where
    normalizeStep :: MacroStep -> MacroStep
    normalizeStep (MacroInsertText txt) =
        MacroInsertText (Txt.take maxMacroTextChars txt)
    normalizeStep (MacroSearchMove fwd mSnap) =
        MacroSearchMove fwd (fmap sanitizeSearchSnap mSnap)
    normalizeStep (MacroSearchReplace snap rep repAll) =
        MacroSearchReplace (sanitizeSearchSnap snap) (cleanSnapshotQuery rep) repAll
    normalizeStep (MacroExtensionCmd extId cmdId mParams) =
        let mClean :: Maybe (Map Text Text)
            mClean = case fmap sanitizeMacroParamMap mParams of
                Just pm | not (Map.null pm) -> Just pm
                _                           -> Nothing
        in  MacroExtensionCmd extId cmdId mClean
    normalizeStep step = step

    sanitizeSearchSnap :: MacroSearchSnapshot -> MacroSearchSnapshot
    sanitizeSearchSnap snap = MacroSearchSnapshot
        { query         = cleanSnapshotQuery snap.query
        , caseSensitive = snap.caseSensitive
        , wholeWord     = snap.wholeWord
        , useRegex      = snap.useRegex
        }

-- | 'MacroStore' の不変条件 (重複 ID 排除、スロット数上限、存在アクティブ ID 補正、回数クランプ) を保証する。
sanitizeMacroStore :: MacroStore -> MacroStore
sanitizeMacroStore store =
    let validSlots :: [MacroSlot]
        validSlots = filter (\ s -> isValidMacroSlotId s.slotId) store.slots

        deduped :: [MacroSlot]
        deduped = take maxMacroSlots (map cleanSlot (dedupByPreserveOrder (.slotId) validSlots))

        resolvedActive :: MacroSlotId
        resolvedActive
            | store.activeSlotId == quickSlotId                   = quickSlotId
            | any (\ s -> s.slotId == store.activeSlotId) deduped = store.activeSlotId
            | otherwise                                           = quickSlotId
    in  MacroStore
            { activeSlotId       = resolvedActive
            , slots              = deduped
            , lastRepeatCount    = clampMacroRepeatCount store.lastRepeatCount
            , lastRepeatUntilEnd = store.lastRepeatUntilEnd
            }
  where
    cleanSlot :: MacroSlot -> MacroSlot
    cleanSlot slot = MacroSlot
        { slotId = slot.slotId
        , name   = sanitizeMacroSlotName slot.name
        , steps  = sanitizeMacroSteps slot.steps
        }

-- | API 境界 ('validateUserPreferencesPayload') 向けに 'MacroStore' の厳格なドメイン制約を検証する。
-- スロット数上限 ('maxMacroSlots')・重複 @slotId@・制御文字・スロット名上限 ('maxMacroNameLength' = 64)・
-- ステップ数上限 ('maxMacroSteps')・反復回数範囲 (@1..'maxMacroRepeatCount'@) を一括検証する。
validateMacroStore :: MacroStore -> Either Text MacroStore
validateMacroStore store
    | not (isValidMacroSlotId store.activeSlotId) =
        Left "Invalid keyboard_macros.activeSlotId"
    | store.lastRepeatCount < 1 || store.lastRepeatCount > maxMacroRepeatCount =
        Left ("keyboard_macros.lastRepeatCount must be an integer between 1 and " <> showInt maxMacroRepeatCount)
    | length store.slots > maxMacroSlots =
        Left ("Too many keyboard macro slots (max " <> showInt maxMacroSlots <> ")")
    | otherwise = do
        validatedSlots <- traverse validateSlot store.slots
        let ids :: [MacroSlotId]
            ids = map (.slotId) validatedSlots
        if Set.size (Set.fromList ids) /= length ids
            then Left "keyboard_macros.slots contains duplicate slotId values"
            else Right MacroStore
                { activeSlotId       = store.activeSlotId
                , slots              = validatedSlots
                , lastRepeatCount    = store.lastRepeatCount
                , lastRepeatUntilEnd = store.lastRepeatUntilEnd
                }
  where
    validateSlot :: MacroSlot -> Either Text MacroSlot
    validateSlot slot
        | not (isValidMacroSlotId slot.slotId) =
            Left "Each macro slot must contain a valid string slotId"
        | Txt.length slot.name > maxMacroNameLength || Txt.any Char.isControl slot.name =
            Left ("Invalid macro slot name (max " <> showInt maxMacroNameLength <> " non-control characters)")
        | length slot.steps > maxMacroSteps =
            Left ("Too many steps in macro slot (max " <> showInt maxMacroSteps <> ")")
        | otherwise =
            Right MacroSlot
                { slotId = slot.slotId
                , name   = slot.name
                , steps  = sanitizeMacroSteps slot.steps
                }

-- | 共通祖先 ('mBase')・サーバ最新 ('srv')・ローカル変更 ('loc') から 'MacroStore' を型安全に 3-way マージする。
-- スロット単位で追加・更新・削除を統合し、存在しなくなった @activeSlotId@ は 'quickSlotId' へ安全補正する。
mergeMacroStore :: Maybe MacroStore -> MacroStore -> MacroStore -> MacroStore
mergeMacroStore mBase srv loc =
    let baseSlotMap :: Maybe (Map MacroSlotId MacroSlot)
        baseSlotMap = fmap toSlotMap mBase

        srvSlotMap :: Map MacroSlotId MacroSlot
        srvSlotMap = toSlotMap srv

        locSlotMap :: Map MacroSlotId MacroSlot
        locSlotMap = toSlotMap loc

        mergedSlotMap :: Map MacroSlotId MacroSlot
        mergedSlotMap = clampSlotMap (mergeMap3Way baseSlotMap srvSlotMap locSlotMap)

        rawActive :: MacroSlotId
        rawActive = pickField (fmap (.activeSlotId) mBase) srv.activeSlotId loc.activeSlotId

        chosenActive :: MacroSlotId
        chosenActive
            | rawActive == quickSlotId || Map.member rawActive mergedSlotMap = rawActive
            | otherwise                                                    = quickSlotId

        chosenRepeatCount :: Int
        chosenRepeatCount = clampMacroRepeatCount
            (pickField (fmap (.lastRepeatCount) mBase) srv.lastRepeatCount loc.lastRepeatCount)

        chosenUntilEnd :: Bool
        chosenUntilEnd = pickField (fmap (.lastRepeatUntilEnd) mBase) srv.lastRepeatUntilEnd loc.lastRepeatUntilEnd
    in  MacroStore
            { activeSlotId       = chosenActive
            , slots              = Map.elems mergedSlotMap
            , lastRepeatCount    = chosenRepeatCount
            , lastRepeatUntilEnd = chosenUntilEnd
            }
  where
    toSlotMap :: MacroStore -> Map MacroSlotId MacroSlot
    toSlotMap st = Map.fromList [ (s.slotId, s) | s <- st.slots, isValidMacroSlotId s.slotId ]

    clampSlotMap :: Map MacroSlotId MacroSlot -> Map MacroSlotId MacroSlot
    clampSlotMap mp
        | Map.size mp <= maxMacroSlots = mp
        | otherwise                    = Map.take maxMacroSlots mp

    pickField :: Eq a => Maybe a -> a -> a -> a
    pickField Nothing _ l = l
    pickField (Just b) s l
        | l /= b    = l
        | s /= b    = s
        | otherwise = l

    mergeMap3Way :: forall k v. (Ord k, Eq v) => Maybe (Map k v) -> Map k v -> Map k v -> Map k v
    mergeMap3Way Nothing sMap lMap = Map.union lMap sMap
    mergeMap3Way (Just bMap) sMap lMap =
        let allKeys :: [k]
            allKeys = Set.toList (Set.unions [Map.keysSet bMap, Map.keysSet sMap, Map.keysSet lMap])
        in  foldl' (stepKey bMap sMap lMap) Map.empty allKeys

    stepKey :: forall k v. (Ord k, Eq v) => Map k v -> Map k v -> Map k v -> Map k v -> k -> Map k v
    stepKey bMap sMap lMap acc k =
        let bVal :: Maybe v
            bVal = Map.lookup k bMap
            sVal :: Maybe v
            sVal = Map.lookup k sMap
            lVal :: Maybe v
            lVal = Map.lookup k lMap
            chosen :: Maybe v
            chosen
                | lVal /= bVal = lVal
                | sVal /= bVal = sVal
                | otherwise    = lVal
        in  case chosen of
                Nothing -> acc
                Just v  -> Map.insert k v acc

-- | 指定 ID のマクロスロットを検索する。
findMacroSlot :: MacroSlotId -> MacroStore -> Maybe MacroSlot
findMacroSlot targetId store =
    find (\ s -> s.slotId == targetId) store.slots

-- | 現在アクティブなマクロスロットを取得する。
getActiveMacroSlot :: MacroStore -> Maybe MacroSlot
getActiveMacroSlot store =
    findMacroSlot store.activeSlotId store

-- | アクティブスロットを切り替える (存在しない非クイック ID の場合は変更しない)。
setActiveMacroSlot :: MacroSlotId -> MacroStore -> MacroStore
setActiveMacroSlot targetId store
    | targetId == quickSlotId || any (\ s -> s.slotId == targetId) store.slots =
        store { activeSlotId = targetId }
    | otherwise =
        store

-- | 録画完了したステップ列を対象スロットへ保存 (既存更新または新規追加) し、アクティブ化する。
-- ステップが空の場合は既存スロットを上書きしない。
upsertRecordedMacro :: MacroSlotId -> Text -> [MacroStep] -> MacroStore -> MacroStore
upsertRecordedMacro _ _ [] store = store
upsertRecordedMacro targetId defaultName recordedSteps store =
    let cleanSteps :: [MacroStep]
        cleanSteps = sanitizeMacroSteps recordedSteps

        updatedSlots :: [MacroSlot]
        updatedSlots = case findMacroSlot targetId store of
            Just _ ->
                map
                    (\ s ->
                        if s.slotId == targetId
                            then MacroSlot
                                { slotId = s.slotId
                                , name   = s.name
                                , steps  = cleanSteps
                                }
                            else s
                    )
                    store.slots
            Nothing ->
                let newSlot :: MacroSlot
                    newSlot = MacroSlot
                        { slotId = targetId
                        , name   = sanitizeMacroSlotName defaultName
                        , steps  = cleanSteps
                        }
                in  if targetId == quickSlotId
                        then newSlot : store.slots
                        else store.slots <> [newSlot]
    in  sanitizeMacroStore store
            { activeSlotId = targetId
            , slots        = updatedSlots
            }

-- | 記録済みステップ列を新しい名前付きスロットとして保存し、アクティブ化する。
-- クイックスロット枠を常に 1 枠確保するため、クイックスロット未作成時の名前付きスロット上限は
-- @maxMacroSlots - 1@ とする。スロット上限超過または空入力の場合は 'Left' を返す。
saveMacroAsNewSlot :: Text -> [MacroStep] -> MacroStore -> Either Text (MacroSlot, MacroStore)
saveMacroAsNewSlot rawName recordedSteps store
    | null cleanSteps =
        Left "empty_steps"
    | length store.slots >= effectiveMaxNamedSlots =
        Left "slot_limit_reached"
    | Txt.null cleanName =
        Left "empty_name"
    | otherwise =
        let newId :: MacroSlotId
            newId = nextAvailableSlotId store.slots

            newSlot :: MacroSlot
            newSlot = MacroSlot
                { slotId = newId
                , name   = cleanName
                , steps  = cleanSteps
                }

            nextStore :: MacroStore
            nextStore = sanitizeMacroStore store
                { activeSlotId = newId
                , slots        = store.slots <> [newSlot]
                }
        in  Right (newSlot, nextStore)
  where
    hasQuickSlot :: Bool
    hasQuickSlot = any (\ s -> s.slotId == quickSlotId) store.slots

    effectiveMaxNamedSlots :: Int
    effectiveMaxNamedSlots = if hasQuickSlot then maxMacroSlots else maxMacroSlots - 1

    cleanSteps :: [MacroStep]
    cleanSteps = sanitizeMacroSteps recordedSteps

    cleanName :: Text
    cleanName = sanitizeMacroSlotName rawName

    nextAvailableSlotId :: [MacroSlot] -> MacroSlotId
    nextAvailableSlotId existing =
        let used :: Set MacroSlotId
            used = Set.fromList (map (\ s -> s.slotId) existing)

            candidates :: [MacroSlotId]
            candidates = [ MacroSlotId ("slot-" <> showInt n) | n <- [1 :: Int .. maxMacroSlots + 10] ]
        in  fromMaybe (MacroSlotId "slot-extra") (find (\ cid -> not (Set.member cid used)) candidates)

-- | 指定スロットを複製して新しい名前付きスロットを作成する (M69 Phase 3)。
-- 対象未存在・空ステップ・スロット上限到達時は 'Left' を返す。
duplicateMacroSlot :: MacroSlotId -> Text -> Text -> MacroStore -> Either Text (MacroSlot, MacroStore)
duplicateMacroSlot targetId defaultQuickName copySuffix store =
    case findMacroSlot targetId store of
        Nothing -> Left "slot_not_found"
        Just srcSlot ->
            let baseName :: Text
                baseName
                    | not (Txt.null (Txt.strip srcSlot.name)) = Txt.strip srcSlot.name
                    | srcSlot.slotId == quickSlotId           = defaultQuickName
                    | otherwise                               = toText srcSlot.slotId
                maxBaseLen :: Int
                maxBaseLen = max 1 (maxMacroNameLength - Txt.length copySuffix)
                dupName :: Text
                dupName = Txt.take maxBaseLen baseName <> copySuffix
            in  saveMacroAsNewSlot dupName srcSlot.steps store

-- | 指定スロットの指定 0 始まりインデックスのステップを削除する (M69 Phase 3)。
-- 範囲外や未存在スロットの場合は変更せずそのまま返す。
deleteMacroStepAt :: MacroSlotId -> Int -> MacroStore -> MacroStore
deleteMacroStepAt targetId idx store
    | idx < 0 = store
    | otherwise =
        sanitizeMacroStore store
            { slots = map updateSlot store.slots
            }
  where
    updateSlot :: MacroSlot -> MacroSlot
    updateSlot slot
        | slot.slotId /= targetId = slot
        | otherwise =
            let (before, after) = splitAt idx slot.steps
            in  case after of
                    []       -> slot
                    (_ : xs) -> MacroSlot
                        { slotId = slot.slotId
                        , name   = slot.name
                        , steps  = before <> xs
                        }

-- | 指定スロットの指定インデックスにあるステップを @delta@ (@-1@: 上へ / @+1@: 下へ) だけ移動する (M69 Phase 3)。
-- 移動先が範囲外または未存在スロットの場合は変更せずそのまま返す。
moveMacroStep :: MacroSlotId -> Int -> Int -> MacroStore -> MacroStore
moveMacroStep targetId idx delta store
    | idx < 0 || delta == 0 = store
    | otherwise =
        sanitizeMacroStore store
            { slots = map updateSlot store.slots
            }
  where
    updateSlot :: MacroSlot -> MacroSlot
    updateSlot slot
        | slot.slotId /= targetId = slot
        | otherwise =
            let total :: Int
                total = length slot.steps
                targetIdx :: Int
                targetIdx = idx + delta
            in  if idx >= total || targetIdx < 0 || targetIdx >= total
                    then slot
                    else MacroSlot
                        { slotId = slot.slotId
                        , name   = slot.name
                        , steps  = moveIndex idx targetIdx slot.steps
                        }

    moveIndex :: Int -> Int -> [MacroStep] -> [MacroStep]
    moveIndex fromIdx toIdx xs =
        case splitAt fromIdx xs of
            (before, item : after) ->
                let withoutItem :: [MacroStep]
                    withoutItem = before <> after
                    (insBefore, insAfter) = splitAt toIdx withoutItem
                in  insBefore <> (item : insAfter)
            _ -> xs

-- | 指定スロットの名前を変更する (空名や未存在 ID は変更せずそのまま返す)。
renameMacroSlot :: MacroSlotId -> Text -> MacroStore -> MacroStore
renameMacroSlot targetId rawName store
    | Txt.null cleanName = store
    | otherwise =
        store
            { slots = map (\ s -> if s.slotId == targetId then s { name = cleanName } else s) store.slots
            }
  where
    cleanName :: Text
    cleanName = sanitizeMacroSlotName rawName

-- | 指定スロットを削除する。削除したスロットがアクティブだった場合はクイックスロットへ戻す。
deleteMacroSlot :: MacroSlotId -> MacroStore -> MacroStore
deleteMacroSlot targetId store =
    let remaining :: [MacroSlot]
        remaining = filter (\ s -> s.slotId /= targetId) store.slots

        nextActive :: MacroSlotId
        nextActive
            | store.activeSlotId == targetId = quickSlotId
            | otherwise                      = store.activeSlotId
    in  sanitizeMacroStore store
            { activeSlotId = nextActive
            , slots        = remaining
            }

-- | 直前の繰り返し再生設定 (回数および末尾までフラグ) を更新する。
updateLastRepeatPrefs :: Int -> Bool -> MacroStore -> MacroStore
updateLastRepeatPrefs cnt untilEnd store =
    store
        { lastRepeatCount    = clampMacroRepeatCount cnt
        , lastRepeatUntilEnd = untilEnd
        }

-- | マクロ 1 ステップを UI プレビュー用の簡潔な可読文字列へ変換する。
summarizeMacroStep :: MacroStep -> Text
summarizeMacroStep step = case step of
    MacroInsertText txt ->
        let escaped :: Text
            escaped = Txt.replace "\n" "\\n" (Txt.take 24 txt)
            ellipsis :: Text
            ellipsis = if Txt.length txt > 24 then "…" else ""
        in  "\"" <> escaped <> ellipsis <> "\""
    MacroEditorCmd cmd ->
        cmd
    MacroSearchMove True Nothing ->
        "findNext"
    MacroSearchMove False Nothing ->
        "findPrevious"
    MacroSearchMove True (Just snap) ->
        "findNext:\"" <> Txt.take 16 snap.query <> "\""
    MacroSearchMove False (Just snap) ->
        "findPrevious:\"" <> Txt.take 16 snap.query <> "\""
    MacroSearchReplace snap rep repAll ->
        let prefix :: Text
            prefix = if repAll then "replaceAll:" else "replace:"
        in  prefix <> "\"" <> Txt.take 12 snap.query <> "\"->\"" <> Txt.take 12 rep <> "\""
    MacroMarkdownCmd act -> case act of
        MacroInlineFormat fmt      -> "md:" <> fmt
        MacroHeading lvl           -> "md:heading-" <> showInt lvl
        MacroListFormat fmt        -> "md:list-" <> fmt
        MacroToggleBlockquote      -> "md:blockquote"
        MacroToggleTaskDone        -> "md:toggle-task-done"
        MacroInsertLink            -> "md:link"
        MacroInsertRuby{}          -> "md:ruby"
        MacroInsertSnippet{}       -> "md:snippet"
        MacroWrapSelection o c     -> "wrap:" <> o <> c
    MacroExtensionCmd extId cmdId _ ->
        "ext:" <> toText extId <> "/" <> toText cmdId

-- | 'MacroStore' を正規化済み JSON 値へエンコードする (IndexedDB 保存・エクスポート互換用)。
encodeMacroStoreValue :: MacroStore -> Aeson.Value
encodeMacroStoreValue = toJSON . sanitizeMacroStore

-- | IndexedDB (@user_ext_prefs@) や旧形式 JSON インポート内の任意 JSON 値から 'MacroStore' を防御的に復元する。
-- 不正スロット・不正ステップ・旧 65..128 文字スロット名等は個別に安全正規化し、
-- 全体が壊れていても 'defaultMacroStore' へ安全フォールバックする。
parseMacroStoreValue :: Maybe Aeson.Value -> MacroStore
parseMacroStoreValue Nothing = defaultMacroStore
parseMacroStoreValue (Just val) =
    fromMaybe defaultMacroStore (parseMaybe parseStoreLenient val)
  where
    parseStoreLenient :: Aeson.Value -> Parser MacroStore
    parseStoreLenient = Aeson.withObject "MacroStore" $ \ obj -> do
        mActiveVal   <- obj Aeson..:? "activeSlotId"       :: Parser (Maybe Aeson.Value)
        mSlotsVal    <- obj Aeson..:? "slots"              :: Parser (Maybe Aeson.Value)
        mCntVal      <- obj Aeson..:? "lastRepeatCount"    :: Parser (Maybe Aeson.Value)
        mUntilEndVal <- obj Aeson..:? "lastRepeatUntilEnd" :: Parser (Maybe Aeson.Value)
        let mActive :: Maybe MacroSlotId
            mActive = mActiveVal >>= parseMaybe parseSlotIdLenient

            rawSlots :: [Aeson.Value]
            rawSlots = fromMaybe [] (mSlotsVal >>= parseMaybe parseJSON)

            parsedSlots :: [MacroSlot]
            parsedSlots = mapMaybe (parseMaybe parseSlotLenient) rawSlots

            mCnt :: Maybe Int
            mCnt = mCntVal >>= parseMaybe parseJSON

            mUntilEnd :: Maybe Bool
            mUntilEnd = mUntilEndVal >>= parseMaybe parseJSON
        pure $ sanitizeMacroStore MacroStore
            { activeSlotId       = fromMaybe quickSlotId mActive
            , slots              = parsedSlots
            , lastRepeatCount    = fromMaybe 1 mCnt
            , lastRepeatUntilEnd = fromMaybe False mUntilEnd
            }

    parseSlotIdLenient :: Aeson.Value -> Parser MacroSlotId
    parseSlotIdLenient = Aeson.withText "MacroSlotId" $ \ raw ->
        let trimmed :: Text
            trimmed = Txt.strip raw
        in  if Txt.null trimmed || Txt.length trimmed > maxExtensionIdLength || Txt.any Char.isControl raw
                then fail "Invalid MacroSlotId"
                else pure (MacroSlotId trimmed)

    parseSlotLenient :: Aeson.Value -> Parser MacroSlot
    parseSlotLenient = Aeson.withObject "MacroSlot" $ \ obj -> do
        sidVal   <- obj Aeson..:  "slotId"
        sid      <- parseSlotIdLenient sidVal
        rawName  <- obj Aeson..:? "name"  Aeson..!= ""
        rawSteps <- obj Aeson..:? "steps" Aeson..!= ([] :: [Aeson.Value])
        pure MacroSlot
            { slotId = sid
            , name   = sanitizeMacroSlotName rawName
            , steps  = sanitizeMacroSteps (mapMaybe (parseMaybe parseJSON) rawSteps)
            }
