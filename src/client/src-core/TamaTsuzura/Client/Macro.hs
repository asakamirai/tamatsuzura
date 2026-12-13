{-# LANGUAGE CPP                        #-}
{-# LANGUAGE DuplicateRecordFields      #-}
{-# LANGUAGE GeneralizedNewtypeDeriving #-}
{-# LANGUAGE NoFieldSelectors           #-}
{-# LANGUAGE OverloadedRecordDot        #-}
{-# LANGUAGE OverloadedStrings          #-}
{-# LANGUAGE StandaloneDeriving         #-}

-- | キーボードマクロのデータモデル、複数スロット管理、JSON 後方互換コーデック、
-- および安全上限バリデーションを提供する純粋モジュール。
-- @client-core@ のパッケージ境界に従い、@tamatsuzura-extensions@ へは一切依存せず
-- 'ExtensionId' / 'CommandId' の抽象識別子のみを扱う。
module TamaTsuzura.Client.Macro
    ( -- * 上限定数・既定スロット識別子
      maxMacroSlots
    , maxMacroSteps
    , maxMacroTextChars
    , maxMacroRepeatCount
    , maxMacroNameLength
    , quickSlotId
      -- * コアドメイン型
    , MacroSlotId(..)
    , MacroMarkdownAction(..)
    , MacroStep(..)
    , MacroSlot(..)
    , MacroStore(..)
    , MacroPlayMode(..)
    , MacroStopReason(..)
    , MacroReplayRequest(..)
    , MacroReplayExtResult(..)
    , MacroReplayFinishedPayload(..)
      -- * 既定値・スロット管理純粋操作
    , defaultMacroStore
    , sanitizeMacroSlotName
    , sanitizeMacroSteps
    , sanitizeMacroStore
    , findMacroSlot
    , getActiveMacroSlot
    , setActiveMacroSlot
    , upsertRecordedMacro
    , saveMacroAsNewSlot
    , renameMacroSlot
    , deleteMacroSlot
    , updateLastRepeatPrefs
    , summarizeMacroStep
      -- * JSON 互換コーデック
    , encodeMacroStoreValue
    , parseMacroStoreValue
    ) where

import           Data.Aeson               (FromJSON(..), ToJSON(..))
import qualified Data.Aeson               as Aeson
import           Data.Aeson.Types         (Parser, parseMaybe)
import qualified Data.Char                as Char
import           Data.List                (find)
import           Data.Maybe               (fromMaybe, mapMaybe)
import           Data.Set                 (Set)
import qualified Data.Set                 as Set
import           Data.String              (IsString)
import           Data.Text                (Text)
import qualified Data.Text                as Txt
import           TamaTsuzura.Common.Text  (ToText(..))
import           TamaTsuzura.ExtensionApi (CommandId(..), ExtensionId(..))

-- | 1 ユーザーあたり保持できる最大マクロスロット数 (クイックスロット含む)。
maxMacroSlots :: Int
maxMacroSlots = 32

-- | 1 マクロあたり記録・保持できる最大ステップ数。
maxMacroSteps :: Int
maxMacroSteps = 2000

-- | 1 つのテキスト挿入ステップに許可する最大文字数。
maxMacroTextChars :: Int
maxMacroTextChars = 4096

-- | 1 回の再生コマンドで実行できる最大反復回数 (無限ループ・フリーズ防止上限)。
maxMacroRepeatCount :: Int
maxMacroRepeatCount = 10000

-- | マクロスロット表示名の最大文字数。
maxMacroNameLength :: Int
maxMacroNameLength = 64

-- | マクロスロットを一意に識別する ID。
newtype MacroSlotId = MacroSlotId
    { unWrap :: Text
      -- ^ スロット識別子文字列 (例: @"quick"@, @"slot-1"@)
    } deriving (Eq, Ord, IsString, ToText)

instance Show MacroSlotId where
    show = Txt.unpack . toText

instance ToJSON MacroSlotId where
    toJSON = Aeson.String . toText

instance FromJSON MacroSlotId where
    parseJSON = Aeson.withText "MacroSlotId" $ \ raw ->
        let trimmed :: Text
            trimmed = Txt.strip raw
        in  if Txt.null trimmed || Txt.length trimmed > 64 || Txt.any Char.isControl trimmed
                then fail "Invalid MacroSlotId"
                else pure (MacroSlotId trimmed)

-- | ショートカットだけで即座に録画・再生できる既定クイックスロット ID。
quickSlotId :: MacroSlotId
quickSlotId = MacroSlotId "quick"

-- | マクロ内に記録される Markdown 構造・装飾・選択囲みアクション。
data MacroMarkdownAction
    = MacroInlineFormat !Text
      -- ^ インライン装飾種別 (@"bold"@ / @"italic"@ / @"strikethrough"@ / @"code"@ / @"bouten"@)
    | MacroHeading !Int
      -- ^ 見出しレベル (@0..6@)
    | MacroListFormat !Text
      -- ^ リスト種別 (@"bullet"@ / @"ordered"@ / @"checklist"@)
    | MacroToggleBlockquote
      -- ^ 引用トグル
    | MacroToggleTaskDone
      -- ^ タスクリスト完了状態 (@[ ]@ ↔ @[x]@) トグル
    | MacroInsertLink
      -- ^ スマートリンク挿入
    | MacroInsertRuby !Text !Text !Text
      -- ^ ルビ挿入 (親文字開始, 読み開始, 読み終了)
    | MacroInsertSnippet !Text !Text !Bool
      -- ^ 任意スニペット挿入 (前置, 後置, 行頭前置か)
    | MacroWrapSelection !Text !Text
      -- ^ 選択範囲の括弧囲み (開き記号, 閉じ記号。autoCloseBrackets 再現用)
    deriving (Eq)

instance ToJSON MacroMarkdownAction where
    toJSON (MacroInlineFormat fmt) = Aeson.object
        [ "kind"   Aeson..= ("inlineFormat" :: Text)
        , "format" Aeson..= fmt
        ]
    toJSON (MacroHeading lvl) = Aeson.object
        [ "kind"  Aeson..= ("heading" :: Text)
        , "level" Aeson..= lvl
        ]
    toJSON (MacroListFormat fmt) = Aeson.object
        [ "kind"   Aeson..= ("listFormat" :: Text)
        , "format" Aeson..= fmt
        ]
    toJSON MacroToggleBlockquote = Aeson.object
        [ "kind" Aeson..= ("toggleBlockquote" :: Text)
        ]
    toJSON MacroToggleTaskDone = Aeson.object
        [ "kind" Aeson..= ("toggleTaskDone" :: Text)
        ]
    toJSON MacroInsertLink = Aeson.object
        [ "kind" Aeson..= ("insertLink" :: Text)
        ]
    toJSON (MacroInsertRuby opener readOpen readClose) = Aeson.object
        [ "kind"      Aeson..= ("insertRuby" :: Text)
        , "opener"    Aeson..= opener
        , "readOpen"  Aeson..= readOpen
        , "readClose" Aeson..= readClose
        ]
    toJSON (MacroInsertSnippet prefix suffix isLinePrefix) = Aeson.object
        [ "kind"         Aeson..= ("insertSnippet" :: Text)
        , "prefix"       Aeson..= prefix
        , "suffix"       Aeson..= suffix
        , "isLinePrefix" Aeson..= isLinePrefix
        ]
    toJSON (MacroWrapSelection openCh closeCh) = Aeson.object
        [ "kind"  Aeson..= ("wrapSelection" :: Text)
        , "open"  Aeson..= openCh
        , "close" Aeson..= closeCh
        ]

instance FromJSON MacroMarkdownAction where
    parseJSON = Aeson.withObject "MacroMarkdownAction" $ \ obj -> do
        kind <- obj Aeson..: "kind" :: Parser Text
        case kind of
            "inlineFormat" -> do
                fmt <- obj Aeson..: "format" :: Parser Text
                if fmt `elem` ["bold", "italic", "strikethrough", "code", "bouten"]
                    then pure (MacroInlineFormat fmt)
                    else fail "Unsupported inline format"
            "heading" -> do
                lvl <- obj Aeson..: "level" :: Parser Int
                if lvl >= 0 && lvl <= 6
                    then pure (MacroHeading lvl)
                    else fail "Heading level out of range"
            "listFormat" -> do
                fmt <- obj Aeson..: "format" :: Parser Text
                if fmt `elem` ["bullet", "ordered", "checklist"]
                    then pure (MacroListFormat fmt)
                    else fail "Unsupported list format"
            "toggleBlockquote" ->
                pure MacroToggleBlockquote
            "toggleTaskDone" ->
                pure MacroToggleTaskDone
            "insertLink" ->
                pure MacroInsertLink
            "insertRuby" -> do
                opener    <- obj Aeson..: "opener"
                readOpen  <- obj Aeson..: "readOpen"
                readClose <- obj Aeson..: "readClose"
                if Txt.length opener <= 16 && Txt.length readOpen <= 16 && Txt.length readClose <= 16
                    then pure (MacroInsertRuby opener readOpen readClose)
                    else fail "Ruby delimiter too long"
            "insertSnippet" -> do
                prefix       <- obj Aeson..: "prefix"
                suffix       <- obj Aeson..: "suffix"
                isLinePrefix <- obj Aeson..:? "isLinePrefix" Aeson..!= False
                if Txt.length prefix <= maxMacroTextChars && Txt.length suffix <= maxMacroTextChars
                    then pure (MacroInsertSnippet prefix suffix isLinePrefix)
                    else fail "Snippet too long"
            "wrapSelection" -> do
                openCh  <- obj Aeson..: "open"
                closeCh <- obj Aeson..: "close"
                if not (Txt.null openCh) && not (Txt.null closeCh)
                    && Txt.length openCh <= 16 && Txt.length closeCh <= 16
                    then pure (MacroWrapSelection openCh closeCh)
                    else fail "Invalid wrap delimiters"
            other ->
                fail ("Unknown MacroMarkdownAction kind: " <> Txt.unpack other)

-- | キーボードマクロを構成する 1 操作ステップ。
data MacroStep
    = MacroInsertText !Text
      -- ^ 文字入力・IME 確定テキスト・貼り付けテキストの挿入
    | MacroEditorCmd !Text
      -- ^ CodeMirror 6 標準の移動・選択・削除・改行・インデントコマンド識別子
    | MacroSearchMove !Bool
      -- ^ 検索移動 ('True': 次の一致, 'False': 前の一致)
    | MacroMarkdownCmd !MacroMarkdownAction
      -- ^ Markdown 装飾・構造編集・選択囲み操作
    | MacroExtensionCmd !ExtensionId !CommandId
      -- ^ 同梱 Haskell 拡張コマンド実行
    deriving (Eq)

instance ToJSON MacroStep where
    toJSON (MacroInsertText txt) = Aeson.object
        [ "type" Aeson..= ("insertText" :: Text)
        , "text" Aeson..= Txt.take maxMacroTextChars txt
        ]
    toJSON (MacroEditorCmd cmd) = Aeson.object
        [ "type"    Aeson..= ("editorCmd" :: Text)
        , "command" Aeson..= cmd
        ]
    toJSON (MacroSearchMove forward) = Aeson.object
        [ "type"    Aeson..= ("searchMove" :: Text)
        , "forward" Aeson..= forward
        ]
    toJSON (MacroMarkdownCmd action) = Aeson.object
        [ "type"   Aeson..= ("markdownCmd" :: Text)
        , "action" Aeson..= action
        ]
    toJSON (MacroExtensionCmd extId cmdId) = Aeson.object
        [ "type"        Aeson..= ("extensionCmd" :: Text)
        , "extensionId" Aeson..= toText extId
        , "commandId"   Aeson..= toText cmdId
        ]

instance FromJSON MacroStep where
    parseJSON = Aeson.withObject "MacroStep" $ \ obj -> do
        stepType <- obj Aeson..: "type" :: Parser Text
        case stepType of
            "insertText" -> do
                txt <- obj Aeson..: "text" :: Parser Text
                if Txt.null txt
                    then fail "Empty insertText step"
                    else pure (MacroInsertText (Txt.take maxMacroTextChars txt))
            "editorCmd" -> do
                cmd <- obj Aeson..: "command" :: Parser Text
                if Set.member cmd allowedEditorCommands
                    then pure (MacroEditorCmd cmd)
                    else fail ("Unsupported editor command: " <> Txt.unpack cmd)
            "searchMove" ->
                MacroSearchMove <$> obj Aeson..:? "forward" Aeson..!= True
            "markdownCmd" ->
                MacroMarkdownCmd <$> obj Aeson..: "action"
            "extensionCmd" -> do
                extRaw <- Txt.strip <$> obj Aeson..: "extensionId"
                cmdRaw <- Txt.strip <$> obj Aeson..: "commandId"
                if Txt.null extRaw || Txt.null cmdRaw
                    || Txt.isInfixOf "/" extRaw || Txt.isInfixOf "/" cmdRaw
                    then fail "Invalid extension command target"
                    else pure (MacroExtensionCmd (ExtensionId extRaw) (CommandId cmdRaw))
            other ->
                fail ("Unknown MacroStep type: " <> Txt.unpack other)

-- | 1 つの保存済みマクロスロット。
data MacroSlot = MacroSlot
    { slotId :: !MacroSlotId
      -- ^ スロット一意識別子
    , name   :: !Text
      -- ^ ユーザー表示名 (クイックスロットは空文字または既定ラベル)
    , steps  :: ![MacroStep]
      -- ^ 記録済みステップ列 (最大 'maxMacroSteps' 件)
    } deriving (Eq)

instance ToJSON MacroSlot where
    toJSON slot = Aeson.object
        [ "slotId" Aeson..= slot.slotId
        , "name"   Aeson..= slot.name
        , "steps"  Aeson..= slot.steps
        ]

instance FromJSON MacroSlot where
    parseJSON = Aeson.withObject "MacroSlot" $ \ obj -> do
        sid      <- obj Aeson..:  "slotId"
        rawName  <- obj Aeson..:? "name"  Aeson..!= ""
        rawSteps <- obj Aeson..:? "steps" Aeson..!= ([] :: [Aeson.Value])
        let validSteps :: [MacroStep]
            validSteps = sanitizeMacroSteps (mapMaybe (parseMaybe parseJSON) rawSteps)
        pure MacroSlot
            { slotId = sid
            , name   = sanitizeMacroSlotName rawName
            , steps  = validSteps
            }

-- | ユーザー別の複数マクロスロット集合および再生設定。
data MacroStore = MacroStore
    { activeSlotId       :: !MacroSlotId
      -- ^ 現在選択中 (ショートカット録画・1 回再生対象) のスロット ID
    , slots              :: ![MacroSlot]
      -- ^ 保存済みスロット一覧 (最大 'maxMacroSlots' 件)
    , lastRepeatCount    :: !Int
      -- ^ 直前に指定した繰り返し回数 (1..'maxMacroRepeatCount')
    , lastRepeatUntilEnd :: !Bool
      -- ^ 直前に「末尾 (最終行) まで繰り返し」を選択していたか
    } deriving (Eq)

-- | マクロ再生の反復モード。
data MacroPlayMode
    = MacroPlayCount !Int
      -- ^ 指定回数だけ繰り返す (1..'maxMacroRepeatCount')
    | MacroPlayUntilEnd
      -- ^ 文書末尾 (最終行処理後) まで安全ガード付きで繰り返す
    deriving (Eq)

-- | マクロ再生の終了・安全停止理由。
data MacroStopReason
    = MacroStopCompleted
      -- ^ 指定回数をすべて完了
    | MacroStopReachedEnd
      -- ^ 文書末尾 (最終行) まで到達して正常終了
    | MacroStopStalled
      -- ^ 反復で進捗がない (または後退・循環) ため無限ループ防止で停止
    | MacroStopSearchWrapped
      -- ^ 検索移動が一致なしまたは文書先頭へ折り返したため安全停止
    | MacroStopMaxIterations
      -- ^ 安全上限回数 ('maxMacroRepeatCount') に到達して停止
    | MacroStopSizeLimit
      -- ^ 文書サイズ上限 (5 MiB) を超過するため停止
    | MacroStopExtensionError !Text
      -- ^ 拡張コマンドの実行不可・フォーマット不一致・失敗により中断
    | MacroStopEmpty
      -- ^ 対象スロットに操作ステップが記録されていない
    | MacroStopReadOnly
      -- ^ 読み取り専用またはプレビューモードのため実行不可
    | MacroStopCancelled
      -- ^ 文書切替・リセット・明示中断によりキャンセルされた
    deriving (Eq)

-- | JS 側マクロ再生エンジンへ送る開始要求ペイロード。
data MacroReplayRequest = MacroReplayRequest
    { replayId :: !Int
      -- ^ 再生セッション識別子 (陳腐化イベント無視用)
    , slotId   :: !MacroSlotId
      -- ^ 再生対象スロット ID
    , steps    :: ![MacroStep]
      -- ^ 再生するステップ列
    , playMode :: !MacroPlayMode
      -- ^ 回数指定または末尾まで再生
    } deriving (Eq)

instance ToJSON MacroReplayRequest where
    toJSON req = case req.playMode of
        MacroPlayCount cnt -> Aeson.object
            [ "replayId" Aeson..= req.replayId
            , "slotId"   Aeson..= req.slotId
            , "steps"    Aeson..= req.steps
            , "mode"     Aeson..= ("count" :: Text)
            , "count"    Aeson..= clampRepeatCount cnt
            ]
        MacroPlayUntilEnd -> Aeson.object
            [ "replayId" Aeson..= req.replayId
            , "slotId"   Aeson..= req.slotId
            , "steps"    Aeson..= req.steps
            , "mode"     Aeson..= ("until_end" :: Text)
            , "count"    Aeson..= (0 :: Int)
            ]

-- | 協調リプレイ中に Wasm 側で実行した拡張コマンドの結果を JS へ返すペイロード。
data MacroReplayExtResult = MacroReplayExtResult
    { replayId  :: !Int
      -- ^ 対象の再生セッション識別子
    , ok        :: !Bool
      -- ^ 拡張コマンド実行が成功したか
    , nextBody  :: !(Maybe Text)
      -- ^ 成功時の更新後本文
    , selection :: !(Maybe (Int, Int))
      -- ^ 成功時の任意選択範囲 @(anchor, head)@
    , errDetail :: !(Maybe Text)
      -- ^ 失敗時のエラーメッセージ
    } deriving (Eq)

instance ToJSON MacroReplayExtResult where
    toJSON res = Aeson.object
        [ "replayId"  Aeson..= res.replayId
        , "ok"        Aeson..= res.ok
        , "nextBody"  Aeson..= res.nextBody
        , "selection" Aeson..= res.selection
        , "error"     Aeson..= res.errDetail
        ]

-- | JS 側マクロ再生の完了・安全停止時に Wasm へ通知される結果ペイロード。
data MacroReplayFinishedPayload = MacroReplayFinishedPayload
    { replayId            :: !Int
      -- ^ 完了した再生セッション識別子
    , slotId              :: !MacroSlotId
      -- ^ 実行対象だったスロット ID
    , completedIterations :: !Int
      -- ^ 実際に完了した反復回数
    , stopReason          :: !MacroStopReason
      -- ^ 終了または安全停止の理由
    , changed             :: !Bool
      -- ^ 文書本文に変更が発生したか
    } deriving (Eq)

instance FromJSON MacroReplayFinishedPayload where
    parseJSON = Aeson.withObject "MacroReplayFinishedPayload" $ \ obj -> do
        rid      <- obj Aeson..:  "replayId"
        sid      <- obj Aeson..:? "slotId" Aeson..!= quickSlotId
        iters    <- obj Aeson..:? "completedIterations" Aeson..!= 0
        reasonTx <- obj Aeson..:  "stopReason" :: Parser Text
        errTx    <- obj Aeson..:? "error" Aeson..!= ""
        didChg   <- obj Aeson..:? "changed" Aeson..!= False
        parsedReason <- case reasonTx of
            "completed"       -> pure MacroStopCompleted
            "reached_end"     -> pure MacroStopReachedEnd
            "stalled"         -> pure MacroStopStalled
            "search_wrapped"  -> pure MacroStopSearchWrapped
            "max_iterations"  -> pure MacroStopMaxIterations
            "size_limit"      -> pure MacroStopSizeLimit
            "extension_error" -> pure (MacroStopExtensionError errTx)
            "empty"           -> pure MacroStopEmpty
            "read_only"       -> pure MacroStopReadOnly
            "cancelled"       -> pure MacroStopCancelled
            other             -> fail ("Unknown MacroStopReason: " <> Txt.unpack other)
        pure MacroReplayFinishedPayload
            { replayId            = rid
            , slotId              = sid
            , completedIterations = max 0 iters
            , stopReason          = parsedReason
            , changed             = didChg
            }

-- | 空の初期 'MacroStore' (クイックスロット選択、直前回数 1)。
defaultMacroStore :: MacroStore
defaultMacroStore = MacroStore
    { activeSlotId       = quickSlotId
    , slots              = []
    , lastRepeatCount    = 1
    , lastRepeatUntilEnd = False
    }

-- | マクロスロット名から制御文字（NUL 含む）および前後空白を除去し上限文字数へ正規化する。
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
    normalizeStep step = step

-- | 'MacroStore' の不変条件 (重複 ID 排除、スロット数上限、存在アクティブ ID 補正、回数クランプ) を保証する。
sanitizeMacroStore :: MacroStore -> MacroStore
sanitizeMacroStore store =
    let deduped :: [MacroSlot]
        deduped = take maxMacroSlots (dedupSlots Set.empty store.slots)

        resolvedActive :: MacroSlotId
        resolvedActive
            | store.activeSlotId == quickSlotId                   = quickSlotId
            | any (\ s -> s.slotId == store.activeSlotId) deduped = store.activeSlotId
            | otherwise                                           = quickSlotId
    in  MacroStore
            { activeSlotId       = resolvedActive
            , slots              = deduped
            , lastRepeatCount    = clampRepeatCount store.lastRepeatCount
            , lastRepeatUntilEnd = store.lastRepeatUntilEnd
            }
  where
    dedupSlots :: Set MacroSlotId -> [MacroSlot] -> [MacroSlot]
    dedupSlots _    [] = []
    dedupSlots seen (slot : rest)
        | Set.member slot.slotId seen = dedupSlots seen rest
        | otherwise =
            let cleaned :: MacroSlot
                cleaned = MacroSlot
                    { slotId = slot.slotId
                    , name   = sanitizeMacroSlotName slot.name
                    , steps  = sanitizeMacroSteps slot.steps
                    }
            in  cleaned : dedupSlots (Set.insert slot.slotId seen) rest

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
            candidates = [ MacroSlotId ("slot-" <> Txt.pack (show n)) | n <- [1 :: Int .. maxMacroSlots + 10] ]
        in  fromMaybe (MacroSlotId "slot-extra") (find (\ cid -> not (Set.member cid used)) candidates)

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
        { lastRepeatCount    = clampRepeatCount cnt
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
    MacroSearchMove True ->
        "findNext"
    MacroSearchMove False ->
        "findPrevious"
    MacroMarkdownCmd act -> case act of
        MacroInlineFormat fmt      -> "md:" <> fmt
        MacroHeading lvl           -> "md:heading-" <> Txt.pack (show lvl)
        MacroListFormat fmt        -> "md:list-" <> fmt
        MacroToggleBlockquote      -> "md:blockquote"
        MacroToggleTaskDone        -> "md:toggle-task-done"
        MacroInsertLink            -> "md:link"
        MacroInsertRuby{}          -> "md:ruby"
        MacroInsertSnippet{}       -> "md:snippet"
        MacroWrapSelection o c     -> "wrap:" <> o <> c
    MacroExtensionCmd extId cmdId ->
        "ext:" <> toText extId <> "/" <> toText cmdId

-- | 'MacroStore' を IndexedDB (@user_ext_prefs@) 保存用 JSON 値へエンコードする。
encodeMacroStoreValue :: MacroStore -> Aeson.Value
encodeMacroStoreValue store =
    let clean :: MacroStore
        clean = sanitizeMacroStore store
    in  Aeson.object
            [ "activeSlotId"       Aeson..= clean.activeSlotId
            , "slots"              Aeson..= clean.slots
            , "lastRepeatCount"    Aeson..= clean.lastRepeatCount
            , "lastRepeatUntilEnd" Aeson..= clean.lastRepeatUntilEnd
            ]

-- | IndexedDB (@user_ext_prefs@) 内の任意 JSON 値から 'MacroStore' を防御的に復元する。
-- 不正スロット・不正ステップは個別に除外し、全体が壊れていても 'defaultMacroStore' へ安全フォールバックする。
parseMacroStoreValue :: Maybe Aeson.Value -> MacroStore
parseMacroStoreValue Nothing = defaultMacroStore
parseMacroStoreValue (Just val) =
    fromMaybe defaultMacroStore (parseMaybe parseStore val)
  where
    parseStore :: Aeson.Value -> Parser MacroStore
    parseStore = Aeson.withObject "MacroStore" $ \ obj -> do
        mActiveVal   <- obj Aeson..:? "activeSlotId"       :: Parser (Maybe Aeson.Value)
        mSlotsVal    <- obj Aeson..:? "slots"              :: Parser (Maybe Aeson.Value)
        mCntVal      <- obj Aeson..:? "lastRepeatCount"    :: Parser (Maybe Aeson.Value)
        mUntilEndVal <- obj Aeson..:? "lastRepeatUntilEnd" :: Parser (Maybe Aeson.Value)
        let mActive :: Maybe MacroSlotId
            mActive = mActiveVal >>= parseMaybe parseJSON

            rawSlots :: [Aeson.Value]
            rawSlots = fromMaybe [] (mSlotsVal >>= parseMaybe parseJSON)

            parsedSlots :: [MacroSlot]
            parsedSlots = mapMaybe (parseMaybe parseJSON) rawSlots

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

-- 内部補助関数群

clampRepeatCount :: Int -> Int
clampRepeatCount n
    | n < 1                   = 1
    | n > maxMacroRepeatCount = maxMacroRepeatCount
    | otherwise               = n

allowedEditorCommands :: Set Text
allowedEditorCommands = Set.fromList
    [ "cursorCharLeft"
    , "cursorCharRight"
    , "cursorLineUp"
    , "cursorLineDown"
    , "cursorGroupLeft"
    , "cursorGroupRight"
    , "cursorLineStart"
    , "cursorLineEnd"
    , "cursorLineBoundaryLeft"
    , "cursorLineBoundaryRight"
    , "cursorDocStart"
    , "cursorDocEnd"
    , "cursorPageUp"
    , "cursorPageDown"
    , "selectCharLeft"
    , "selectCharRight"
    , "selectLineUp"
    , "selectLineDown"
    , "selectGroupLeft"
    , "selectGroupRight"
    , "selectLineStart"
    , "selectLineEnd"
    , "selectLineBoundaryLeft"
    , "selectLineBoundaryRight"
    , "selectDocStart"
    , "selectDocEnd"
    , "selectPageUp"
    , "selectPageDown"
    , "selectAll"
    , "deleteCharBackward"
    , "deleteCharForward"
    , "deleteGroupBackward"
    , "deleteGroupForward"
    , "deleteToLineEnd"
    , "deleteToLineStart"
    , "deleteLine"
    , "insertNewlineAndIndent"
    , "insertNewline"
    , "indentMore"
    , "indentLess"
    , "insertTab"
    , "transposeChars"
    ]

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show MacroMarkdownAction
deriving instance Show MacroStep
deriving instance Show MacroSlot
deriving instance Show MacroStore
deriving instance Show MacroPlayMode
deriving instance Show MacroStopReason
deriving instance Show MacroReplayRequest
deriving instance Show MacroReplayExtResult
deriving instance Show MacroReplayFinishedPayload
#endif
