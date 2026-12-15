{-# LANGUAGE DuplicateRecordFields      #-}
{-# LANGUAGE GeneralizedNewtypeDeriving #-}
{-# LANGUAGE NoFieldSelectors           #-}
{-# LANGUAGE OverloadedRecordDot        #-}
{-# LANGUAGE OverloadedStrings          #-}
{-# LANGUAGE ScopedTypeVariables        #-}

-- | キーボードマクロのデータモデル、複数スロット管理、JSON 互換コーデック、
-- 厳格バリデーションおよび 3-way マージを提供する純粋モジュール。
-- クライアントとサーバの双方で 'MacroStore' 型および上限値 ('maxMacroNameLength' = 64 等) を
-- 単一真実源として共有し、型なし JSON による仕様ドリフトを排除する。
module TamaTsuzura.Common.Macro
    ( -- * 上限定数・既定スロット識別子
      maxMacroSlots
    , maxMacroSteps
    , maxMacroTextChars
    , maxMacroRepeatCount
    , maxMacroNameLength
    , quickSlotId
      -- * コアドメイン型
    , MacroSlotId(..)
    , isValidMacroSlotId
    , MacroSearchSnapshot(..)
    , MacroMarkdownAction(..)
    , MacroStep(..)
    , MacroSlot(..)
    , MacroStore(..)
      -- * 既定値・サニタイズ・スロット管理純粋操作
    , defaultMacroStore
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
      -- * 寛容 JSON 互換コーデック (IndexedDB / 旧形式インポート向け)
    , encodeMacroStoreValue
    , parseMacroStoreValue
    ) where

import           Data.Aeson                      (FromJSON(..), FromJSONKey(..), ToJSON(..), ToJSONKey(..))
import qualified Data.Aeson                      as Aeson
import           Data.Aeson.Types                (Pair, Parser, parseMaybe)
import qualified Data.Aeson.Types                as AesonTypes
import qualified Data.Char                       as Char
import           Data.List                       (find)
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe, mapMaybe)
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.String                     (IsString)
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           TamaTsuzura.Common.ExtensionKey
    ( CommandId
    , ExtensionId
    , maxExtensionIdLength
    , maxExtensionParamKeyLength
    , maxExtensionParamValueLength
    , maxExtensionParamsPerCommand
    )
import           TamaTsuzura.Common.ToText       (ToText(..))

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

-- | マクロスロット表示名の最大文字数 (サーバ・クライアント共通の単一真実源)。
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
    toEncoding = toEncoding . toText

instance FromJSON MacroSlotId where
    parseJSON = Aeson.withText "MacroSlotId" $ \ raw ->
        if isValidMacroSlotIdText raw
            then pure (MacroSlotId raw)
            else fail "Invalid MacroSlotId"

instance ToJSONKey MacroSlotId where
    toJSONKey = AesonTypes.toJSONKeyText toText

instance FromJSONKey MacroSlotId where
    fromJSONKey = AesonTypes.FromJSONKeyTextParser $ \ raw ->
        if isValidMacroSlotIdText raw
            then pure (MacroSlotId raw)
            else fail "Invalid MacroSlotId"

-- | 'MacroSlotId' が有効な書式 (前後空白なし・非空・上限文字数以内・制御文字なし) であるか判定する。
isValidMacroSlotId :: MacroSlotId -> Bool
isValidMacroSlotId = isValidMacroSlotIdText . toText

isValidMacroSlotIdText :: Text -> Bool
isValidMacroSlotIdText raw =
    let stripped :: Text
        stripped = Txt.strip raw
    in  not (Txt.null stripped)
            && stripped == raw
            && Txt.length raw <= maxExtensionIdLength
            && not (Txt.any Char.isControl raw)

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
    deriving (Eq, Show)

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

    toEncoding (MacroInlineFormat fmt) = Aeson.pairs
        (  "kind"   Aeson..= ("inlineFormat" :: Text)
        <> "format" Aeson..= fmt
        )
    toEncoding (MacroHeading lvl) = Aeson.pairs
        (  "kind"  Aeson..= ("heading" :: Text)
        <> "level" Aeson..= lvl
        )
    toEncoding (MacroListFormat fmt) = Aeson.pairs
        (  "kind"   Aeson..= ("listFormat" :: Text)
        <> "format" Aeson..= fmt
        )
    toEncoding MacroToggleBlockquote = Aeson.pairs
        ("kind" Aeson..= ("toggleBlockquote" :: Text))
    toEncoding MacroToggleTaskDone = Aeson.pairs
        ("kind" Aeson..= ("toggleTaskDone" :: Text))
    toEncoding MacroInsertLink = Aeson.pairs
        ("kind" Aeson..= ("insertLink" :: Text))
    toEncoding (MacroInsertRuby opener readOpen readClose) = Aeson.pairs
        (  "kind"      Aeson..= ("insertRuby" :: Text)
        <> "opener"    Aeson..= opener
        <> "readOpen"  Aeson..= readOpen
        <> "readClose" Aeson..= readClose
        )
    toEncoding (MacroInsertSnippet prefix suffix isLinePrefix) = Aeson.pairs
        (  "kind"         Aeson..= ("insertSnippet" :: Text)
        <> "prefix"       Aeson..= prefix
        <> "suffix"       Aeson..= suffix
        <> "isLinePrefix" Aeson..= isLinePrefix
        )
    toEncoding (MacroWrapSelection openCh closeCh) = Aeson.pairs
        (  "kind"  Aeson..= ("wrapSelection" :: Text)
        <> "open"  Aeson..= openCh
        <> "close" Aeson..= closeCh
        )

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
                prefix       <- obj Aeson..:  "prefix"
                suffix       <- obj Aeson..:  "suffix"
                isLinePrefix <- obj Aeson..:! "isLinePrefix" Aeson..!= False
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

-- | マクロ内に記録される検索クエリのスナップショット (M69 Phase 3)。
-- 検索パネルの現在状態が変わっても記録当時の条件で決定論的に再現できるようにする。
data MacroSearchSnapshot = MacroSearchSnapshot
    { query         :: !Text
      -- ^ 検索語 (1 文字以上・最大 'maxMacroTextChars' 文字・NUL 不可)
    , caseSensitive :: !Bool
      -- ^ 大文字・小文字を区別するか
    , wholeWord     :: !Bool
      -- ^ 単語単位一致か
    , useRegex      :: !Bool
      -- ^ 正規表現モードか
    } deriving (Eq, Show)

instance ToJSON MacroSearchSnapshot where
    toJSON snap = Aeson.object
        [ "query"         Aeson..= cleanSnapshotQuery snap.query
        , "caseSensitive" Aeson..= snap.caseSensitive
        , "wholeWord"     Aeson..= snap.wholeWord
        , "useRegex"      Aeson..= snap.useRegex
        ]

    toEncoding snap = Aeson.pairs
        (  "query"         Aeson..= cleanSnapshotQuery snap.query
        <> "caseSensitive" Aeson..= snap.caseSensitive
        <> "wholeWord"     Aeson..= snap.wholeWord
        <> "useRegex"      Aeson..= snap.useRegex
        )

cleanSnapshotQuery :: Text -> Text
cleanSnapshotQuery = Txt.take maxMacroTextChars . Txt.filter (/= '\0')

instance FromJSON MacroSearchSnapshot where
    parseJSON = Aeson.withObject "MacroSearchSnapshot" $ \ obj -> do
        q  <- obj Aeson..:  "query"         :: Parser Text
        cs <- obj Aeson..:! "caseSensitive" Aeson..!= False
        ww <- obj Aeson..:! "wholeWord"     Aeson..!= False
        rx <- obj Aeson..:! "useRegex"      Aeson..!= False
        let cleanQ :: Text
            cleanQ = cleanSnapshotQuery q
        if Txt.null cleanQ
            then fail "Empty MacroSearchSnapshot query"
            else pure MacroSearchSnapshot
                { query         = cleanQ
                , caseSensitive = cs
                , wholeWord     = ww
                , useRegex      = rx
                }

-- | キーボードマクロを構成する 1 操作ステップ。
data MacroStep
    = MacroInsertText !Text
      -- ^ 文字入力・IME 確定テキスト・貼り付けテキストの挿入
    | MacroEditorCmd !Text
      -- ^ CodeMirror 6 標準の移動・選択・削除・改行・インデント・行移動／複製コマンド識別子
    | MacroSearchMove !Bool !(Maybe MacroSearchSnapshot)
      -- ^ 検索移動 ('True': 次の一致, 'False': 前の一致, 任意スナップショット)
    | MacroSearchReplace !MacroSearchSnapshot !Text !Bool
      -- ^ 検索置換 (検索条件スナップショット, 置換文字列, 'True' で一括置換)
    | MacroMarkdownCmd !MacroMarkdownAction
      -- ^ Markdown 装飾・構造編集・選択囲み操作
    | MacroExtensionCmd !ExtensionId !CommandId !(Maybe (Map Text Text))
      -- ^ 同梱 Haskell 拡張コマンド実行 (任意パラメータスナップショット)
    deriving (Eq, Show)

instance ToJSON MacroStep where
    toJSON (MacroInsertText txt) = Aeson.object
        [ "type" Aeson..= ("insertText" :: Text)
        , "text" Aeson..= Txt.take maxMacroTextChars txt
        ]
    toJSON (MacroEditorCmd cmd) = Aeson.object
        [ "type"    Aeson..= ("editorCmd" :: Text)
        , "command" Aeson..= cmd
        ]
    toJSON (MacroSearchMove forward mSnap) = Aeson.object $
        [ "type"    Aeson..= ("searchMove" :: Text)
        , "forward" Aeson..= forward
        ] <> maybe [] (\ snap -> ["search" Aeson..= snap]) mSnap
    toJSON (MacroSearchReplace snap rep replaceAllFlag) = Aeson.object
        [ "type"        Aeson..= ("searchReplace" :: Text)
        , "search"      Aeson..= snap
        , "replacement" Aeson..= cleanSnapshotQuery rep
        , "replaceAll"  Aeson..= replaceAllFlag
        ]
    toJSON (MacroMarkdownCmd action) = Aeson.object
        [ "type"   Aeson..= ("markdownCmd" :: Text)
        , "action" Aeson..= action
        ]
    toJSON (MacroExtensionCmd extId cmdId mParams) = Aeson.object $
        [ "type"        Aeson..= ("extensionCmd" :: Text)
        , "extensionId" Aeson..= toText extId
        , "commandId"   Aeson..= toText cmdId
        ] <> paramsPair
      where
        paramsPair :: [Pair]
        paramsPair = case fmap sanitizeMacroParamMap mParams of
            Just pm | not (Map.null pm) -> ["params" Aeson..= pm]
            _                           -> []

    toEncoding (MacroInsertText txt) = Aeson.pairs
        (  "type" Aeson..= ("insertText" :: Text)
        <> "text" Aeson..= Txt.take maxMacroTextChars txt
        )
    toEncoding (MacroEditorCmd cmd) = Aeson.pairs
        (  "type"    Aeson..= ("editorCmd" :: Text)
        <> "command" Aeson..= cmd
        )
    toEncoding (MacroSearchMove forward mSnap) = Aeson.pairs
        (  "type"    Aeson..= ("searchMove" :: Text)
        <> "forward" Aeson..= forward
        <> maybe mempty ("search" Aeson..=) mSnap
        )
    toEncoding (MacroSearchReplace snap rep replaceAllFlag) = Aeson.pairs
        (  "type"        Aeson..= ("searchReplace" :: Text)
        <> "search"      Aeson..= snap
        <> "replacement" Aeson..= cleanSnapshotQuery rep
        <> "replaceAll"  Aeson..= replaceAllFlag
        )
    toEncoding (MacroMarkdownCmd action) = Aeson.pairs
        (  "type"   Aeson..= ("markdownCmd" :: Text)
        <> "action" Aeson..= action
        )
    toEncoding (MacroExtensionCmd extId cmdId mParams) = Aeson.pairs
        (  "type"        Aeson..= ("extensionCmd" :: Text)
        <> "extensionId" Aeson..= toText extId
        <> "commandId"   Aeson..= toText cmdId
        <> case fmap sanitizeMacroParamMap mParams of
            Just pm | not (Map.null pm) -> "params" Aeson..= pm
            _                           -> mempty
        )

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
            "searchMove" -> do
                fwd   <- obj Aeson..:! "forward" Aeson..!= True
                mSnap <- obj Aeson..:? "search"
                pure (MacroSearchMove fwd mSnap)
            "searchReplace" -> do
                snap   <- obj Aeson..:  "search"
                rawRep <- obj Aeson..:! "replacement" Aeson..!= ""
                repAll <- obj Aeson..:! "replaceAll"  Aeson..!= False
                pure (MacroSearchReplace snap (cleanSnapshotQuery rawRep) repAll)
            "markdownCmd" ->
                MacroMarkdownCmd <$> obj Aeson..: "action"
            "extensionCmd" -> do
                extId      <- obj Aeson..: "extensionId"
                cmdId      <- obj Aeson..: "commandId"
                mRawParams <- obj Aeson..:? "params" :: Parser (Maybe (Map Text Text))
                let mCleanParams :: Maybe (Map Text Text)
                    mCleanParams = case fmap sanitizeMacroParamMap mRawParams of
                        Just pm | not (Map.null pm) -> Just pm
                        _                           -> Nothing
                pure (MacroExtensionCmd extId cmdId mCleanParams)
            other ->
                fail ("Unknown MacroStep type: " <> Txt.unpack other)

-- | 1 つの保存済みマクロスロット。
data MacroSlot = MacroSlot
    { slotId :: !MacroSlotId
      -- ^ スロット一意識別子
    , name   :: !Text
      -- ^ ユーザー表示名 (クイックスロットは空文字または既定ラベル、最大 'maxMacroNameLength' 文字)
    , steps  :: ![MacroStep]
      -- ^ 記録済みステップ列 (最大 'maxMacroSteps' 件)
    } deriving (Eq, Show)

instance ToJSON MacroSlot where
    toJSON slot = Aeson.object
        [ "slotId" Aeson..= slot.slotId
        , "name"   Aeson..= slot.name
        , "steps"  Aeson..= slot.steps
        ]

    toEncoding slot = Aeson.pairs
        (  "slotId" Aeson..= slot.slotId
        <> "name"   Aeson..= slot.name
        <> "steps"  Aeson..= slot.steps
        )

-- | 既存 DB レコード（旧上限 128 文字スロット名や将来クライアント追加ステップ種別を含む可能性）との
-- 後方互換性を維持するため、@name@ 長さ・@steps@ 上限の厳格検証は 'validateMacroStore' に委ね、
-- 'FromJSON' では JSON 型整合性と未知ステップ種別の個別スキップのみを行う。
instance FromJSON MacroSlot where
    parseJSON = Aeson.withObject "MacroSlot" $ \ obj -> do
        sid      <- obj Aeson..:  "slotId"
        rawName  <- obj Aeson..:! "name"  Aeson..!= ""
        rawSteps <- obj Aeson..:! "steps" Aeson..!= ([] :: [Aeson.Value])
        let validSteps :: [MacroStep]
            validSteps = mapMaybe (parseMaybe parseJSON) rawSteps
        pure MacroSlot
            { slotId = sid
            , name   = rawName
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
    } deriving (Eq, Show)

instance ToJSON MacroStore where
    toJSON store = Aeson.object
        [ "activeSlotId"       Aeson..= store.activeSlotId
        , "slots"              Aeson..= store.slots
        , "lastRepeatCount"    Aeson..= store.lastRepeatCount
        , "lastRepeatUntilEnd" Aeson..= store.lastRepeatUntilEnd
        ]

    toEncoding store = Aeson.pairs
        (  "activeSlotId"       Aeson..= store.activeSlotId
        <> "slots"              Aeson..= store.slots
        <> "lastRepeatCount"    Aeson..= store.lastRepeatCount
        <> "lastRepeatUntilEnd" Aeson..= store.lastRepeatUntilEnd
        )

-- | API リクエスト・DB 読込用の厳格構造デコーダ。
-- @activeSlotId@ の省略および @null@ は既定の 'quickSlotId' として互換受理しつつ、
-- 型不一致 (@lastRepeatUntilEnd: "yes"@, @slots: [1]@ 等) は明示的に拒否する。
-- 上限件数・重複 ID・反復回数範囲・スロット名上限 (64 文字) は 'validateMacroStore' で検証する。
instance FromJSON MacroStore where
    parseJSON = Aeson.withObject "MacroStore" $ \ obj -> do
        mActive    <- obj Aeson..:? "activeSlotId"
        parsedSlots <- obj Aeson..:! "slots"             Aeson..!= []
        repeatCnt  <- obj Aeson..:! "lastRepeatCount"    Aeson..!= 1
        untilEnd   <- obj Aeson..:! "lastRepeatUntilEnd" Aeson..!= False
        pure MacroStore
            { activeSlotId       = fromMaybe quickSlotId mActive
            , slots              = parsedSlots
            , lastRepeatCount    = repeatCnt
            , lastRepeatUntilEnd = untilEnd
            }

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
            , lastRepeatCount    = clampMacroRepeatCount store.lastRepeatCount
            , lastRepeatUntilEnd = store.lastRepeatUntilEnd
            }
  where
    dedupSlots :: Set MacroSlotId -> [MacroSlot] -> [MacroSlot]
    dedupSlots _    [] = []
    dedupSlots seen (slot : rest)
        | not (isValidMacroSlotId slot.slotId) || Set.member slot.slotId seen =
            dedupSlots seen rest
        | otherwise =
            let cleaned :: MacroSlot
                cleaned = MacroSlot
                    { slotId = slot.slotId
                    , name   = sanitizeMacroSlotName slot.name
                    , steps  = sanitizeMacroSteps slot.steps
                    }
            in  cleaned : dedupSlots (Set.insert slot.slotId seen) rest

-- | API 境界 ('validateUserPreferencesPayload') 向けに 'MacroStore' の厳格なドメイン制約を検証する。
-- スロット数上限 ('maxMacroSlots')・重複 @slotId@・制御文字・スロット名上限 ('maxMacroNameLength' = 64)・
-- ステップ数上限 ('maxMacroSteps')・反復回数範囲 (@1..'maxMacroRepeatCount'@) を一括検証する。
validateMacroStore :: MacroStore -> Either Text MacroStore
validateMacroStore store
    | not (isValidMacroSlotId store.activeSlotId) =
        Left "Invalid keyboard_macros.activeSlotId"
    | store.lastRepeatCount < 1 || store.lastRepeatCount > maxMacroRepeatCount =
        Left ("keyboard_macros.lastRepeatCount must be an integer between 1 and " <> Txt.pack (show maxMacroRepeatCount))
    | length store.slots > maxMacroSlots =
        Left ("Too many keyboard macro slots (max " <> Txt.pack (show maxMacroSlots) <> ")")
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
            Left ("Invalid macro slot name (max " <> Txt.pack (show maxMacroNameLength) <> " non-control characters)")
        | length slot.steps > maxMacroSteps =
            Left ("Too many steps in macro slot (max " <> Txt.pack (show maxMacroSteps) <> ")")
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
            candidates = [ MacroSlotId ("slot-" <> Txt.pack (show n)) | n <- [1 :: Int .. maxMacroSlots + 10] ]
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
        MacroHeading lvl           -> "md:heading-" <> Txt.pack (show lvl)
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

-- ---------------------------------------------------------------------------
-- 内部補助関数・許可エディタコマンドホワイトリスト
-- ---------------------------------------------------------------------------

sanitizeMacroParamMap :: Map Text Text -> Map Text Text
sanitizeMacroParamMap rawMap =
    Map.fromList $ take maxExtensionParamsPerCommand
        [ (cleanK, Txt.take maxExtensionParamValueLength (Txt.filter (/= '\0') v))
        | (k, v) <- Map.toAscList rawMap
        , let cleanK = Txt.strip k
        , not (Txt.null cleanK)
        , Txt.length cleanK <= maxExtensionParamKeyLength
        , not (Txt.any Char.isControl cleanK)
        ]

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
    , "moveLineUp"
    , "moveLineDown"
    , "copyLineUp"
    , "copyLineDown"
    ]
