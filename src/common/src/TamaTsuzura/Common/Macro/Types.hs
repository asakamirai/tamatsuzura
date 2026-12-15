{-# LANGUAGE DuplicateRecordFields      #-}
{-# LANGUAGE GeneralizedNewtypeDeriving #-}
{-# LANGUAGE NoFieldSelectors           #-}
{-# LANGUAGE OverloadedRecordDot        #-}
{-# LANGUAGE OverloadedStrings          #-}

-- | キーボードマクロのドメイン型・上限定数・JSON コーデック定義。
module TamaTsuzura.Common.Macro.Types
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
      -- * ストア操作向け内部サニタイズ補助
    , cleanSnapshotQuery
    , sanitizeMacroParamMap
    ) where

import           Data.Aeson                      (FromJSON(..), FromJSONKey(..), ToJSON(..), ToJSONKey(..))
import qualified Data.Aeson                      as Aeson
import           Data.Aeson.Types                (Pair, Parser, parseMaybe)
import qualified Data.Aeson.Types                as AesonTypes
import qualified Data.Char                       as Char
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

-- | 検索スナップショット文字列から NUL 文字を除去し 'maxMacroTextChars' へ切り詰める。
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
        mActive     <- obj Aeson..:? "activeSlotId"
        parsedSlots <- obj Aeson..:! "slots"              Aeson..!= []
        repeatCnt   <- obj Aeson..:! "lastRepeatCount"    Aeson..!= 1
        untilEnd    <- obj Aeson..:! "lastRepeatUntilEnd" Aeson..!= False
        pure MacroStore
            { activeSlotId       = fromMaybe quickSlotId mActive
            , slots              = parsedSlots
            , lastRepeatCount    = repeatCnt
            , lastRepeatUntilEnd = untilEnd
            }

-- | 拡張コマンドステップのパラメータマップから不正キー・NUL 文字・上限超過を除外する。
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
