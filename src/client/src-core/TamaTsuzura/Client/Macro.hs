{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | キーボードマクロのクライアント側再生プロトコル型・UI ロケール整形モジュール。
-- コアドメイン型 ('MacroStore' / 'MacroSlot' / 'MacroStep' 等) およびスロット管理・JSON 互換コーデックは
-- 'TamaTsuzura.Common.Macro' を単一真実源として再エクスポートする。
module TamaTsuzura.Client.Macro
    ( -- * クライアント再生プロトコル型
      MacroPlayMode(..)
    , MacroStopReason(..)
    , MacroReplayRequest(..)
    , MacroReplayExtResult(..)
    , MacroReplayFinishedPayload(..)
      -- * UI ロケール別ステップ整形
    , formatMacroStepJapanese
    , formatMacroStepLocalized
    , resolveEffectiveRepeatSlotId
      -- re-export
    , maxMacroSlots
    , maxMacroSteps
    , maxMacroTextChars
    , maxMacroRepeatCount
    , maxMacroNameLength
    , quickSlotId
    , MacroSlotId(..)
    , isValidMacroSlotId
    , MacroSearchSnapshot(..)
    , MacroMarkdownAction(..)
    , MacroStep(..)
    , MacroSlot(..)
    , MacroStore(..)
    , defaultMacroStore
    , sanitizeMacroSlotName
    , sanitizeMacroSteps
    , sanitizeMacroStore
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

import           Data.Aeson                 (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                 as Aeson
import           Data.Aeson.Types           (Parser)
import qualified Data.Map.Strict            as Map
import           Data.Text                  (Text)
import qualified Data.Text                  as Txt
import           TamaTsuzura.Common.Macro
    ( MacroMarkdownAction(..)
    , MacroSearchSnapshot(..)
    , MacroSlot(..)
    , MacroSlotId(..)
    , MacroStep(..)
    , MacroStore(..)
    , clampMacroRepeatCount
    , defaultMacroStore
    , deleteMacroSlot
    , deleteMacroStepAt
    , duplicateMacroSlot
    , encodeMacroStoreValue
    , findMacroSlot
    , getActiveMacroSlot
    , isValidMacroSlotId
    , maxMacroNameLength
    , maxMacroRepeatCount
    , maxMacroSlots
    , maxMacroSteps
    , maxMacroTextChars
    , moveMacroStep
    , parseMacroStoreValue
    , quickSlotId
    , renameMacroSlot
    , sanitizeMacroSlotName
    , sanitizeMacroSteps
    , sanitizeMacroStore
    , saveMacroAsNewSlot
    , setActiveMacroSlot
    , summarizeMacroStep
    , updateLastRepeatPrefs
    , upsertRecordedMacro
    )
import           TamaTsuzura.Common.ToText  (ToText(..))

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
            , "count"    Aeson..= clampMacroRepeatCount cnt
            ]
        MacroPlayUntilEnd -> Aeson.object
            [ "replayId" Aeson..= req.replayId
            , "slotId"   Aeson..= req.slotId
            , "steps"    Aeson..= req.steps
            , "mode"     Aeson..= ("until_end" :: Text)
            , "count"    Aeson..= (0 :: Int)
            ]

    toEncoding req = case req.playMode of
        MacroPlayCount cnt -> Aeson.pairs
            (  "replayId" Aeson..= req.replayId
            <> "slotId"   Aeson..= req.slotId
            <> "steps"    Aeson..= req.steps
            <> "mode"     Aeson..= ("count" :: Text)
            <> "count"    Aeson..= clampMacroRepeatCount cnt
            )
        MacroPlayUntilEnd -> Aeson.pairs
            (  "replayId" Aeson..= req.replayId
            <> "slotId"   Aeson..= req.slotId
            <> "steps"    Aeson..= req.steps
            <> "mode"     Aeson..= ("until_end" :: Text)
            <> "count"    Aeson..= (0 :: Int)
            )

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

    toEncoding res = Aeson.pairs
        (  "replayId"  Aeson..= res.replayId
        <> "ok"        Aeson..= res.ok
        <> "nextBody"  Aeson..= res.nextBody
        <> "selection" Aeson..= res.selection
        <> "error"     Aeson..= res.errDetail
        )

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

-- | マクロ 1 ステップをマクロ管理モーダル向けの人間が読みやすい日本語ラベルへ整形する (M69 Phase 3)。
formatMacroStepJapanese :: MacroStep -> Text
formatMacroStepJapanese = formatMacroStepLocalized False

-- | マクロ 1 ステップをロケール (@isEn == True@ で英語、@False@ で日本語) に応じた読みやすいラベルへ整形する (M70 Phase 3)。
formatMacroStepLocalized :: Bool -> MacroStep -> Text
formatMacroStepLocalized isEn step
    | isEn = case step of
        MacroInsertText txt ->
            let escaped :: Text
                escaped = Txt.replace "\n" "↵" (Txt.take 28 txt)
                ellipsis :: Text
                ellipsis = if Txt.length txt > 28 then "…" else ""
            in  "Type \"" <> escaped <> ellipsis <> "\""
        MacroEditorCmd cmd -> case cmd of
            "cursorCharLeft"          -> "Move left 1 char"
            "cursorCharRight"         -> "Move right 1 char"
            "cursorLineUp"            -> "Move up 1 line"
            "cursorLineDown"          -> "Move down 1 line"
            "cursorGroupLeft"         -> "Move to previous word"
            "cursorGroupRight"        -> "Move to next word"
            "cursorLineStart"         -> "Move to line start"
            "cursorLineEnd"           -> "Move to line end"
            "cursorLineBoundaryLeft"  -> "Move to line start"
            "cursorLineBoundaryRight" -> "Move to line end"
            "cursorDocStart"          -> "Move to document start"
            "cursorDocEnd"            -> "Move to document end"
            "cursorPageUp"            -> "Page up"
            "cursorPageDown"          -> "Page down"
            "selectCharLeft"          -> "Select left 1 char"
            "selectCharRight"         -> "Select right 1 char"
            "selectLineUp"            -> "Select up 1 line"
            "selectLineDown"          -> "Select down 1 line"
            "selectGroupLeft"         -> "Select previous word"
            "selectGroupRight"        -> "Select next word"
            "selectLineStart"         -> "Select to line start"
            "selectLineEnd"           -> "Select to line end"
            "selectLineBoundaryLeft"  -> "Select to line start"
            "selectLineBoundaryRight" -> "Select to line end"
            "selectDocStart"          -> "Select to document start"
            "selectDocEnd"            -> "Select to document end"
            "selectPageUp"            -> "Select page up"
            "selectPageDown"          -> "Select page down"
            "selectAll"               -> "Select all"
            "deleteCharBackward"      -> "Delete previous char"
            "deleteCharForward"       -> "Delete next char"
            "deleteGroupBackward"     -> "Delete previous word"
            "deleteGroupForward"      -> "Delete next word"
            "deleteToLineEnd"         -> "Delete to line end"
            "deleteToLineStart"       -> "Delete to line start"
            "deleteLine"              -> "Delete current line"
            "insertNewlineAndIndent"  -> "Insert newline (keep indent)"
            "insertNewline"           -> "Insert newline"
            "indentMore"              -> "Increase indent"
            "indentLess"              -> "Decrease indent"
            "insertTab"               -> "Insert tab"
            "transposeChars"          -> "Transpose characters"
            "moveLineUp"              -> "Move line up"
            "moveLineDown"            -> "Move line down"
            "copyLineUp"              -> "Duplicate line up"
            "copyLineDown"            -> "Duplicate line down"
            other                     -> "Editor command: " <> other
        MacroSearchMove forward mSnap ->
            let dirLbl :: Text
                dirLbl = if forward then "Find next" else "Find previous"
            in  case mSnap of
                    Nothing   -> dirLbl
                    Just snap -> dirLbl <> " \"" <> clipText 20 snap.query <> "\"" <> formatSearchFlags True snap
        MacroSearchReplace snap rep repAll ->
            let kindLbl :: Text
                kindLbl = if repAll then "Replace all" else "Replace"
            in  kindLbl <> " \"" <> clipText 16 snap.query <> "\" -> \"" <> clipText 16 rep <> "\"" <> formatSearchFlags True snap
        MacroMarkdownCmd act -> case act of
            MacroInlineFormat "bold"          -> "Format: Bold"
            MacroInlineFormat "italic"        -> "Format: Italic"
            MacroInlineFormat "strikethrough" -> "Format: Strikethrough"
            MacroInlineFormat "code"          -> "Format: Inline code"
            MacroInlineFormat "bouten"        -> "Format: Emphasis dots"
            MacroInlineFormat other           -> "Format: " <> other
            MacroHeading 0                    -> "Paragraph: Normal text"
            MacroHeading lvl                  -> "Paragraph: Heading " <> Txt.pack (show lvl)
            MacroListFormat "bullet"          -> "List: Bulleted"
            MacroListFormat "ordered"         -> "List: Numbered"
            MacroListFormat "checklist"       -> "List: Checklist"
            MacroListFormat other             -> "List: " <> other
            MacroToggleBlockquote             -> "Paragraph: Toggle blockquote"
            MacroToggleTaskDone               -> "Toggle task completion"
            MacroInsertLink                   -> "Insert link"
            MacroInsertRuby{}                 -> "Insert ruby"
            MacroInsertSnippet pref suff _    -> "Insert snippet \"" <> clipText 12 pref <> "…" <> clipText 12 suff <> "\""
            MacroWrapSelection o c            -> "Wrap selection with " <> o <> c
        MacroExtensionCmd extId cmdId mParams ->
            let paramNote :: Text
                paramNote = case mParams of
                    Just pm | not (Map.null pm) ->
                        " (" <> Txt.intercalate ", " [ k <> "=" <> clipText 12 v | (k, v) <- take 3 (Map.toAscList pm) ] <> ")"
                    _ -> ""
            in  "Run extension: " <> toText extId <> "/" <> toText cmdId <> paramNote
    | otherwise = case step of
        MacroInsertText txt ->
            let escaped :: Text
                escaped = Txt.replace "\n" "↵" (Txt.take 28 txt)
                ellipsis :: Text
                ellipsis = if Txt.length txt > 28 then "…" else ""
            in  "文字入力「" <> escaped <> ellipsis <> "」"
        MacroEditorCmd cmd -> case cmd of
            "cursorCharLeft"          -> "左へ 1 文字移動"
            "cursorCharRight"         -> "右へ 1 文字移動"
            "cursorLineUp"            -> "上の行へ移動"
            "cursorLineDown"          -> "下の行へ移動"
            "cursorGroupLeft"         -> "前の単語へ移動"
            "cursorGroupRight"        -> "次の単語へ移動"
            "cursorLineStart"         -> "行頭へ移動"
            "cursorLineEnd"           -> "行末へ移動"
            "cursorLineBoundaryLeft"  -> "行頭へ移動"
            "cursorLineBoundaryRight" -> "行末へ移動"
            "cursorDocStart"          -> "文書先頭へ移動"
            "cursorDocEnd"            -> "文書末尾へ移動"
            "cursorPageUp"            -> "1 ページ上へ移動"
            "cursorPageDown"          -> "1 ページ下へ移動"
            "selectCharLeft"          -> "左へ 1 文字選択"
            "selectCharRight"         -> "右へ 1 文字選択"
            "selectLineUp"            -> "上の行まで選択"
            "selectLineDown"          -> "下の行まで選択"
            "selectGroupLeft"         -> "前の単語まで選択"
            "selectGroupRight"        -> "次の単語まで選択"
            "selectLineStart"         -> "行頭まで選択"
            "selectLineEnd"           -> "行末まで選択"
            "selectLineBoundaryLeft"  -> "行頭まで選択"
            "selectLineBoundaryRight" -> "行末まで選択"
            "selectDocStart"          -> "文書先頭まで選択"
            "selectDocEnd"            -> "文書末尾まで選択"
            "selectPageUp"            -> "1 ページ上まで選択"
            "selectPageDown"          -> "1 ページ下まで選択"
            "selectAll"               -> "すべて選択"
            "deleteCharBackward"      -> "直前の 1 文字を削除"
            "deleteCharForward"       -> "直後の 1 文字を削除"
            "deleteGroupBackward"     -> "前の単語を削除"
            "deleteGroupForward"      -> "次の単語を削除"
            "deleteToLineEnd"         -> "行末まで削除"
            "deleteToLineStart"       -> "行頭まで削除"
            "deleteLine"              -> "現在行を削除"
            "insertNewlineAndIndent"  -> "改行（字下げ維持）"
            "insertNewline"           -> "改行"
            "indentMore"              -> "字下げ（インデント増）"
            "indentLess"              -> "字上げ（インデント減）"
            "insertTab"               -> "タブ空白を挿入"
            "transposeChars"          -> "前後 2 文字を入れ替え"
            "moveLineUp"              -> "行を上へ移動"
            "moveLineDown"            -> "行を下へ移動"
            "copyLineUp"              -> "行を上へ複製"
            "copyLineDown"            -> "行を下へ複製"
            other                     -> "エディタ操作: " <> other
        MacroSearchMove forward mSnap ->
            let dirLbl :: Text
                dirLbl = if forward then "次の一致を検索" else "前の一致を検索"
            in  case mSnap of
                    Nothing   -> dirLbl
                    Just snap -> dirLbl <> "「" <> clipText 20 snap.query <> "」" <> formatSearchFlags False snap
        MacroSearchReplace snap rep repAll ->
            let kindLbl :: Text
                kindLbl = if repAll then "すべて置換" else "置換"
            in  kindLbl <> "「" <> clipText 16 snap.query <> "」→「" <> clipText 16 rep <> "」" <> formatSearchFlags False snap
        MacroMarkdownCmd act -> case act of
            MacroInlineFormat "bold"          -> "書式: 太字"
            MacroInlineFormat "italic"        -> "書式: 斜体"
            MacroInlineFormat "strikethrough" -> "書式: 取り消し線"
            MacroInlineFormat "code"          -> "書式: インラインコード"
            MacroInlineFormat "bouten"        -> "書式: 傍点"
            MacroInlineFormat other           -> "書式: " <> other
            MacroHeading 0                    -> "段落: 標準テキスト"
            MacroHeading lvl                  -> "段落: 見出し " <> Txt.pack (show lvl)
            MacroListFormat "bullet"          -> "リスト: 箇条書き"
            MacroListFormat "ordered"         -> "リスト: 番号付き"
            MacroListFormat "checklist"       -> "リスト: チェックリスト"
            MacroListFormat other             -> "リスト: " <> other
            MacroToggleBlockquote             -> "段落: 引用トグル"
            MacroToggleTaskDone               -> "タスク完了状態を切替"
            MacroInsertLink                   -> "リンクを挿入"
            MacroInsertRuby{}                 -> "ルビを挿入"
            MacroInsertSnippet pref suff _    -> "定型文挿入「" <> clipText 12 pref <> "…" <> clipText 12 suff <> "」"
            MacroWrapSelection o c            -> "選択範囲を " <> o <> c <> " で囲む"
        MacroExtensionCmd extId cmdId mParams ->
            let paramNote :: Text
                paramNote = case mParams of
                    Just pm | not (Map.null pm) ->
                        "（" <> Txt.intercalate ", " [ k <> "=" <> clipText 12 v | (k, v) <- take 3 (Map.toAscList pm) ] <> "）"
                    _ -> ""
            in  "拡張実行: " <> toText extId <> "/" <> toText cmdId <> paramNote
  where
    clipText :: Int -> Text -> Text
    clipText n t
        | Txt.length t > n = Txt.take n t <> "…"
        | otherwise        = t

    formatSearchFlags :: Bool -> MacroSearchSnapshot -> Text
    formatSearchFlags useEn snap =
        let flags :: [Text]
            flags =
                [ "Aa" | snap.caseSensitive ]
                    <> [ if useEn then "Word" else "単語" | snap.wholeWord ]
                    <> [ if useEn then "Regex" else "正規表現" | snap.useRegex ]
        in  if null flags then "" else " [" <> Txt.intercalate "/" flags <> "]"

-- | 統合マクロ管理・繰り返し再生モーダルで選択中の対象スロット ID を実在スロットへ安全に解決する。
-- Update 層と View 層で単一ソースを共有し、スロット削除や同期置換直後でも表示と実行対象を一致させる。
resolveEffectiveRepeatSlotId :: MacroSlotId -> MacroStore -> MacroSlotId
resolveEffectiveRepeatSlotId rawSlotId store =
    case findMacroSlot rawSlotId store of
        Just _  -> rawSlotId
        Nothing -> case findMacroSlot store.activeSlotId store of
            Just _  -> store.activeSlotId
            Nothing -> case store.slots of
                (firstSlot : _) -> firstSlot.slotId
                []              -> rawSlotId

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show MacroPlayMode
deriving instance Show MacroStopReason
deriving instance Show MacroReplayRequest
deriving instance Show MacroReplayExtResult
deriving instance Show MacroReplayFinishedPayload
#endif
