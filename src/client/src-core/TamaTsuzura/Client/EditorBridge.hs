{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

module TamaTsuzura.Client.EditorBridge
    ( -- * エディタ統計・執筆統計・検索状態・コマンド/イベント型
      EditorStats(..)
    , emptyEditorStats
    , computeTextStats
    , utf16TextLength
    , countCodePointsInUtf16Range
    , WritingStats(..)
    , emptyWritingStats
    , computeWritingStats
    , maxWritingGoalChars
    , maxStoredWritingGoals
    , sanitizeWritingGoal
    , parseWritingGoalInput
    , computeGoalProgressPercent
    , EditorSyncPayload(..)
    , EditorSearchParams(..)
    , EditorSearchStatus(..)
    , emptyEditorSearchStatus
    , InlineFormatKind(..)
    , inlineFormatKindToText
    , ListFormatKind(..)
    , listFormatKindToText
    , HeadingLevel(..)
    , headingLevelToInt
    , TableEditOp(..)
    , tableEditOpToText
    , ShortcutSyncPayload(..)
    , EditorCommand(..)
    , EditorEvent(..)
    , PendingEditorBody(..)
      -- * 純粋な JSON シリアライズ / デシリアライズ
    , encodeEditorCommandJson
    , decodeEditorEventJson
    , decodePendingBodyJson
      -- * 薄い JSFFI エンドポイント・Miso Subscription
    , dispatchEditorCommand
    , consumePendingEditorBody
    , editorEventsSub
    ) where

import           Data.Aeson                  (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                  as Aeson
import           Data.Aeson.Types            (Parser, parseMaybe)
import qualified Data.ByteString.Lazy        as LazyBS
import qualified Data.Char                   as Char
import qualified Data.List                   as List
import           Data.Maybe                  (fromMaybe, mapMaybe)
import           Data.Text                   (Text)
import qualified Data.Text                   as Txt
import qualified Data.Text.Encoding          as TxtEnc
import           Data.Time.Clock             (UTCTime)
import           Miso.Effect                 (Sub)
import           TamaTsuzura.Client.Macro
    ( MacroReplayExtResult(..)
    , MacroReplayFinishedPayload(..)
    , MacroReplayRequest(..)
    , MacroSlotId(..)
    , MacroStep(..)
    , quickSlotId
    , sanitizeMacroSteps
    )
import           TamaTsuzura.Client.Shortcuts (ShortcutSyncBinding(..))
import           TamaTsuzura.Common.Document  (DocumentFormat)
import           TamaTsuzura.Common.Ruby      (stripRubyText)
import           TamaTsuzura.Common.Text      (ToText(..))
import           TamaTsuzura.ExtensionApi     (CommandId(..), ExtensionId(..))
#ifdef WASM
import           GHC.Wasm.Prim               (JSVal)
import           Miso.DSL                    (asyncCallback1, fromJSVal, toJSVal)
#endif

-- | CodeMirror 6 エディタの文書統計およびカーソル位置・選択範囲。
data EditorStats = EditorStats
    { lineCount          :: !Int
      -- ^ 総行数 (1 以上)
    , charCount          :: !Int
      -- ^ 総 UTF-16 コード単位長 (0 以上、CodeMirror オフセット・拡張選択範囲クランプ用)
    , cursorLine         :: !Int
      -- ^ 現在のカーソル行 (1 始まり)
    , cursorCol          :: !Int
      -- ^ 現在のカーソル列 (1 始まり)
    , selectionStart     :: !Int
      -- ^ 現在の選択開始オフセット (0 始まり、UTF-16 単位)
    , selectionEnd       :: !Int
      -- ^ 現在の選択終了オフセット (0 始まり、UTF-16 単位)
    , codePointCount     :: !Int
      -- ^ Unicode コードポイント基準の総文字数 (サロゲートペアを 1 文字として計上)
    , selectedCodePoints :: !Int
      -- ^ 現在の選択範囲の Unicode コードポイント文字数 (未選択時は 0、複数選択時は合計)
    , selectionCount     :: !Int
      -- ^ 現在の選択範囲 (カーソル) の個数 (通常 1、マルチカーソル時は 2 以上)
    } deriving (Eq)

instance FromJSON EditorStats where
    parseJSON = Aeson.withObject "EditorStats" $ \ obj -> do
        linesCnt  <- obj Aeson..:  "lineCount"
        u16Chars  <- obj Aeson..:  "charCount"
        cLine     <- obj Aeson..:  "cursorLine"
        cCol      <- obj Aeson..:  "cursorCol"
        selStart  <- obj Aeson..:? "selectionStart"     Aeson..!= 0
        selEnd    <- obj Aeson..:? "selectionEnd"       Aeson..!= 0
        cpCount   <- obj Aeson..:? "codePointCount"     Aeson..!= u16Chars
        selCp     <- obj Aeson..:? "selectedCodePoints" Aeson..!= abs (selEnd - selStart)
        selCount  <- obj Aeson..:? "selectionCount"     Aeson..!= 1
        pure EditorStats
            { lineCount          = linesCnt
            , charCount          = u16Chars
            , cursorLine         = cLine
            , cursorCol          = cCol
            , selectionStart     = selStart
            , selectionEnd       = selEnd
            , codePointCount     = max 0 cpCount
            , selectedCodePoints = max 0 selCp
            , selectionCount     = max 1 selCount
            }

-- | 空文書時の初期エディタ統計。
emptyEditorStats :: EditorStats
emptyEditorStats = EditorStats
    { lineCount          = 1
    , charCount          = 0
    , cursorLine         = 1
    , cursorCol          = 1
    , selectionStart     = 0
    , selectionEnd       = 0
    , codePointCount     = 0
    , selectedCodePoints = 0
    , selectionCount     = 1
    }

-- | テキストの UTF-16 コード単位長を算出する (CodeMirror 6 の @doc.length@・選択オフセットと一致)。
-- BMP 外の文字 (絵文字等のサロゲートペア) は 2 単位として数える。
utf16TextLength :: Text -> Int
utf16TextLength = Txt.foldl' (\ acc ch -> acc + if Char.ord ch > 0xFFFF then 2 else 1) 0

-- | LF 正規化後のテキストにおける UTF-16 オフセット範囲 @[anchorU16, headU16)@ 内の
-- Unicode コードポイント文字数を算出する (逆向き選択・範囲外オフセットも安全にクランプする)。
-- サロゲートペアの途中を指す境界でも JS 側 @doc.iterRange@ のコードポイント走査と一致する。
countCodePointsInUtf16Range :: Text -> Int -> Int -> Int
countCodePointsInUtf16Range body anchorU16 headU16 =
    let fromU16 :: Int
        fromU16 = max 0 (min anchorU16 headU16)

        toU16 :: Int
        toU16 = max 0 (max anchorU16 headU16)
    in  if toU16 <= fromU16
            then 0
            else
                let normalized :: Text
                    normalized = Txt.replace "\r" "\n" (Txt.replace "\r\n" "\n" body)
                in  go fromU16 toU16 0 0 normalized
  where
    go :: Int -> Int -> Int -> Int -> Text -> Int
    go fromU16 toU16 pos acc rest
        | pos >= toU16 = acc
        | otherwise = case Txt.uncons rest of
            Nothing -> acc
            Just (ch, more) ->
                let w :: Int
                    w = if Char.ord ch > 0xFFFF then 2 else 1

                    nextPos :: Int
                    nextPos = pos + w

                    nextAcc :: Int
                    nextAcc = if nextPos > fromU16 then acc + 1 else acc
                in  nextPos `seq` nextAcc `seq` go fromU16 toU16 nextPos nextAcc more

-- | 生テキストから行数・文字数を純粋に算出する (エディタ未マウント時の初期表示・テスト用)。
-- CodeMirror 6 の @doc.length@ と一致するよう改行コードを LF へ正規化した UTF-16 長と
-- Unicode コードポイント基準の実文字数の双方を算出する。
computeTextStats :: Text -> EditorStats
computeTextStats body =
    let normalized :: Text
        normalized = Txt.replace "\r" "\n" (Txt.replace "\r\n" "\n" body)

        linesCnt :: Int
        linesCnt = 1 + Txt.count "\n" normalized
    in  EditorStats
            { lineCount          = linesCnt
            , charCount          = utf16TextLength normalized
            , cursorLine         = 1
            , cursorCol          = 1
            , selectionStart     = 0
            , selectionEnd       = 0
            , codePointCount     = Txt.length normalized
            , selectedCodePoints = 0
            , selectionCount     = 1
            }

-- | 執筆統計の詳細メトリクス（Unicode コードポイント基準）。
data WritingStats = WritingStats
    { totalCodePoints    :: !Int
      -- ^ 改行を含む全文字数（LF 正規化後の Unicode コードポイント数、サロゲートペアを 1 文字として計上）
    , nonWhitespaceChars :: !Int
      -- ^ 半角／全角スペース・タブ・改行等の空白文字を除いた文字数
    , netBodyChars       :: !Int
      -- ^ 'TamaTsuzura.Common.Ruby.stripRubyText' でルビ記法・読みおよび傍点記号 (@《《...》》@) を除外し、
      -- 空白・改行を除いた純本文文字数（傍点対象語自体は本文文字として計上）
    , manuscriptLines20  :: !Int
      -- ^ 400 字詰め原稿用紙 (20 字 × 20 行) 基準の換算行数（純本文 0 文字時は 0）
    , manuscriptPages400 :: !Int
      -- ^ 400 字詰め原稿用紙換算枚数（@ceiling (manuscriptLines20 / 20)@、純本文 0 文字時は 0）
    , readingTimeMinutes :: !Int
      -- ^ 推定読了時間（分、純本文文字数を 500 文字/分で切り上げ換算、0 文字時は 0）
    } deriving (Eq)

-- | 空文書時の初期執筆統計。
emptyWritingStats :: WritingStats
emptyWritingStats = WritingStats
    { totalCodePoints    = 0
    , nonWhitespaceChars = 0
    , netBodyChars       = 0
    , manuscriptLines20  = 0
    , manuscriptPages400 = 0
    , readingTimeMinutes = 0
    }

-- | 生テキストから詳細な執筆統計（実文字数・空白除外・ルビ/傍点記号除外・400 字原稿用紙換算・読了時間）を算出する。
computeWritingStats :: Text -> WritingStats
computeWritingStats body =
    let normalized :: Text
        normalized = Txt.replace "\r" "\n" (Txt.replace "\r\n" "\n" body)

        totalCp :: Int
        totalCp = Txt.length normalized

        noWs :: Int
        noWs = countNonWhitespace normalized

        stripped :: Text
        stripped = stripRubyText True normalized

        netBody :: Int
        netBody = countNonWhitespace stripped

        msLines :: Int
        msLines
            | netBody == 0 = 0
            | otherwise    = List.foldl' (\ acc ln -> acc + lineToRows20 ln) 0 (splitLinesForManuscript stripped)

        msPages :: Int
        msPages
            | msLines == 0 = 0
            | otherwise    = (msLines + 19) `div` 20

        readMin :: Int
        readMin
            | netBody == 0 = 0
            | otherwise    = (netBody + 499) `div` 500
    in  WritingStats
            { totalCodePoints    = totalCp
            , nonWhitespaceChars = noWs
            , netBodyChars       = netBody
            , manuscriptLines20  = msLines
            , manuscriptPages400 = msPages
            , readingTimeMinutes = readMin
            }
  where
    countNonWhitespace :: Text -> Int
    countNonWhitespace = Txt.foldl' (\ acc ch -> if Char.isSpace ch then acc else acc + 1) 0

    splitLinesForManuscript :: Text -> [Text]
    splitLinesForManuscript txt =
        let trimmedTrailingNl :: Text
            trimmedTrailingNl = fromMaybe txt (Txt.stripSuffix "\n" txt)
        in  if Txt.null trimmedTrailingNl
                then []
                else Txt.splitOn "\n" trimmedTrailingNl

    lineToRows20 :: Text -> Int
    lineToRows20 ln =
        let len :: Int
            len = Txt.length ln
        in  if len == 0 then 1 else (len + 19) `div` 20

-- | 文書ごとの目標文字数の上限値。
maxWritingGoalChars :: Int
maxWritingGoalChars = 10000000

-- | ユーザー設定内に保持する文書別目標文字数マップの最大件数。
maxStoredWritingGoals :: Int
maxStoredWritingGoals = 500

-- | 目標文字数を許可範囲 (@1 .. maxWritingGoalChars@) へサニタイズする。
sanitizeWritingGoal :: Int -> Maybe Int
sanitizeWritingGoal n
    | n >= 1 && n <= maxWritingGoalChars = Just n
    | otherwise                          = Nothing

-- | UI 入力テキストを任意の目標文字数へパースする。
-- 空文字（空白のみ含む）は @Just Nothing@ (目標解除)、正整数（全角数字・カンマ区切り許容）は @Just (Just n)@、
-- カンマのみ・範囲外・非数値は @Nothing@ を返す。
parseWritingGoalInput :: Text -> Maybe (Maybe Int)
parseWritingGoalInput raw
    | Txt.null (Txt.strip raw) = Just Nothing
    | otherwise =
        let cleaned :: Text
            cleaned = Txt.filter (\ ch -> ch /= ',' && ch /= '，' && not (Char.isSpace ch)) (Txt.map normalizeDigit raw)
        in  if not (Txt.null cleaned) && Txt.all Char.isDigit cleaned
                then
                    let noZeros :: Text
                        noZeros = Txt.dropWhile (== '0') cleaned
                    in  if not (Txt.null noZeros) && Txt.length noZeros <= 9
                            then fmap Just (sanitizeWritingGoal (Txt.foldl' (\ acc ch -> acc * 10 + (Char.ord ch - Char.ord '0')) 0 noZeros))
                            else Nothing
                else Nothing
  where
    normalizeDigit :: Char -> Char
    normalizeDigit ch
        | ch >= '０' && ch <= '９' = Char.chr (Char.ord '0' + (Char.ord ch - Char.ord '０'))
        | otherwise                = ch

-- | 現在文字数と目標文字数から達成率 (%) を算出する（100% 超もそのまま返す、32-bit Wasm での乗算オーバーフローを防止）。
computeGoalProgressPercent :: Int -> Int -> Int
computeGoalProgressPercent currentChars goalChars
    | goalChars <= 0 = 0
    | otherwise      =
        let pct :: Integer
            pct = (toInteger (max 0 currentChars) * 100) `div` toInteger goalChars
        in  fromInteger (min (toInteger (maxBound :: Int)) pct)

-- | CodeMirror 6 へ文書状態を一括同期するためのペイロード。
data EditorSyncPayload = EditorSyncPayload
    { docId               :: !Text
      -- ^ 開いている文書 ID (切替時に CodeMirror の Undo 履歴をリセットするためのキー)
    , version             :: !Int
      -- ^ 外部からの本文置換 (拡張適用・再読込等) を識別するための単調増加バージョン番号
    , body                :: !Text
      -- ^ 同期する文書本文
    , format              :: !DocumentFormat
      -- ^ シンタックスハイライト切替用のフォーマット種別
    , readOnly            :: !Bool
      -- ^ 読み取り専用フラグ (ゴミ箱内文書閲覧時は 'True')
    , placeholder         :: !Text
      -- ^ 本文が空のときに表示するプレースホルダー文言
    , resetHistory        :: !Bool
      -- ^ 同一文書であっても EditorState ごと再構築して Undo/Redo 履歴を破棄するか
    , selection           :: !(Maybe (Int, Int))
      -- ^ 同期後に適用する任意の選択範囲 @(anchor, head)@ ('Nothing' の場合は元のカーソル位置を維持)
    , initialCursorOffset :: !(Maybe Int)
      -- ^ 文書オープン時に復元する保存済みカーソル位置 (UTF-16 オフセット、'selection' 指定時は 'selection' 優先)
    , initialScrollTop    :: !(Maybe Int)
      -- ^ 文書オープン時に復元する保存済みエディタ内スクロール位置 (px)
    , autoFocus           :: !Bool
      -- ^ 文書オープン時にエディタへ自動フォーカスするか (PC 広幅・非タッチ・編集可能時のみ 'True')
    } deriving (Eq)

-- | CodeMirror 6 検索・置換パネルへ渡す検索条件。
data EditorSearchParams = EditorSearchParams
    { query         :: !Text
      -- ^ 検索文字列または正規表現パターン
    , replacement   :: !Text
      -- ^ 置換後文字列
    , caseSensitive :: !Bool
      -- ^ 大文字・小文字を区別するか
    , useRegex      :: !Bool
      -- ^ 正規表現モードを有効にするか
    , wholeWord     :: !Bool
      -- ^ 単語単位で一致させるか
    } deriving (Eq)

-- | CodeMirror 6 から通知される検索一致状況。
data EditorSearchStatus = EditorSearchStatus
    { matchCount  :: !Int
      -- ^ 文書全体での一致件数 (上限超過時は走査上限件数)
    , activeMatch :: !Int
      -- ^ 現在選択中の一致番号 (1 始まり、未選択時は 0)
    , matchCapped :: !Bool
      -- ^ 一致件数が走査上限を超過したか ('True' の場合 @10000+@ のように表示)
    , regexError  :: !(Maybe Text)
      -- ^ 正規表現が不正な場合のエラー詳細
    } deriving (Eq)

-- | 検索未実行時の初期一致状況。
emptyEditorSearchStatus :: EditorSearchStatus
emptyEditorSearchStatus = EditorSearchStatus
    { matchCount  = 0
    , activeMatch = 0
    , matchCapped = False
    , regexError  = Nothing
    }

-- | インライン Markdown 装飾トグルコマンドの対象種別。
-- 'TamaTsuzura.Client.Markdown.MarkdownInline' のコンストラクタと名前衝突しないよう @InlineFmt*@ 接頭辞を用いる。
data InlineFormatKind
    = InlineFmtBold
      -- ^ 太字 (@**...**@)
    | InlineFmtItalic
      -- ^ 斜体 (@*...*@)
    | InlineFmtStrikethrough
      -- ^ 取り消し線 (@~~...~~@)
    | InlineFmtCode
      -- ^ インラインコード (@`...`@)
    | InlineFmtBouten
      -- ^ カクヨム形式傍点 (@《《...》》@)
    deriving (Eq, Ord, Enum, Bounded)

-- | 'InlineFormatKind' を JS ブリッジ JSON プロトコルの種別文字列へ変換する。
inlineFormatKindToText :: InlineFormatKind -> Text
inlineFormatKindToText kind = case kind of
    InlineFmtBold          -> "bold"
    InlineFmtItalic        -> "italic"
    InlineFmtStrikethrough -> "strikethrough"
    InlineFmtCode          -> "code"
    InlineFmtBouten        -> "bouten"

-- | 段落リスト書式トグル・切替コマンドの対象種別。
data ListFormatKind
    = ListBullet
      -- ^ 箇条書きリスト (@- @)
    | ListOrdered
      -- ^ 番号付きリスト (@1. @)
    | ListChecklist
      -- ^ チェックリスト (@- [ ] @)
    deriving (Eq, Ord, Enum, Bounded)

-- | 'ListFormatKind' を JS ブリッジ JSON プロトコルの種別文字列へ変換する。
listFormatKindToText :: ListFormatKind -> Text
listFormatKindToText kind = case kind of
    ListBullet    -> "bullet"
    ListOrdered   -> "ordered"
    ListChecklist -> "checklist"

-- | 見出しレベル切替コマンドの指定値 (@0@ は見出し解除・標準テキスト、@1..6@ は H1〜H6)。
-- 生の 'Int' を引き回さず不正レベルを型で排除する。
data HeadingLevel
    = HeadingNone
      -- ^ 標準テキスト (見出し記号を解除)
    | Heading1
      -- ^ 見出し 1 (@# @)
    | Heading2
      -- ^ 見出し 2 (@## @)
    | Heading3
      -- ^ 見出し 3 (@### @)
    | Heading4
      -- ^ 見出し 4 (@#### @)
    | Heading5
      -- ^ 見出し 5 (@##### @)
    | Heading6
      -- ^ 見出し 6 (@###### @)
    deriving (Eq, Ord, Enum, Bounded)

-- | 'HeadingLevel' を JS ブリッジ JSON プロトコルの整数レベル (@0..6@) へ変換する。
headingLevelToInt :: HeadingLevel -> Int
headingLevelToInt level = case level of
    HeadingNone -> 0
    Heading1    -> 1
    Heading2    -> 2
    Heading3    -> 3
    Heading4    -> 4
    Heading5    -> 5
    Heading6    -> 6

-- | JS 側ショートカットディスパッチテーブル・CodeMirror 動的ガード・プレースホルダーの同期ペイロード。
data ShortcutSyncPayload = ShortcutSyncPayload
    { bindings    :: ![ShortcutSyncBinding]
      -- ^ 現在アクティブなキーバインド一覧 (標準 + 有効な拡張コマンド)
    , guardKeys   :: ![Text]
      -- ^ CodeMirror の動的 @guardKeymap@ へ登録するキー文字列一覧
    , placeholder :: !Text
      -- ^ カスタムショートカットを反映した最新の本文プレースホルダー文言
    } deriving (Eq)

-- | Markdown テーブルの行・列編集操作種別 (M67 Phase 2)。
data TableEditOp
    = TableAddRowBelow
      -- ^ 現在行の下へ空行を追加
    | TableDeleteRow
      -- ^ 現在のボディ行を削除
    | TableAddColumnRight
      -- ^ 現在列の右へ新しい列を追加
    | TableDeleteColumn
      -- ^ 現在列を削除
    deriving (Eq, Ord, Enum, Bounded)

-- | 'TableEditOp' を JS ブリッジ JSON コマンド用の文字列へ変換する。
tableEditOpToText :: TableEditOp -> Text
tableEditOpToText TableAddRowBelow    = "addRowBelow"
tableEditOpToText TableDeleteRow      = "deleteRow"
tableEditOpToText TableAddColumnRight = "addColumnRight"
tableEditOpToText TableDeleteColumn   = "deleteColumn"

-- | Haskell (Miso) から CodeMirror 6 ブリッジへ送信するコマンド。
data EditorCommand
    = CmdSyncDocument !EditorSyncPayload
      -- ^ 文書内容・フォーマット・読み取り専用設定を同期する
    | CmdRenameDocumentId !Text !Text
      -- ^ オフライン作成文書の ID 昇格時に Undo 履歴やカーソル位置を壊さずエディタ内部の文書 ID のみを付け替える (旧 ID, 新 ID)
    | CmdResetEditor
      -- ^ 文書選択解除時にエディタ内部の保留状態・検索・Undo 履歴を初期化する
    | CmdApplySearch !EditorSearchParams
      -- ^ 検索条件を適用し一致ハイライトを更新する
    | CmdClearSearch
      -- ^ 検索ハイライトと検索クエリを解除する
    | CmdFindNext
      -- ^ 次の一致箇所へ移動する
    | CmdFindPrevious
      -- ^ 前の一致箇所へ移動する
    | CmdReplaceNext
      -- ^ 現在の一致箇所を置換する
    | CmdReplaceAll
      -- ^ 文書内の一致箇所をすべて置換する
    | CmdUndo
      -- ^ 編集操作を 1 ステップ元に戻す
    | CmdRedo
      -- ^ 元に戻した編集操作をやり直す
    | CmdFocus
      -- ^ エディタへ入力フォーカスを移す
    | CmdFocusSearchInput
      -- ^ 検索パネルの検索語入力欄へフォーカスを移し選択状態にする
    | CmdFocusCommandPaletteInput
      -- ^ コマンドパレット / クイックスイッチャーの検索入力欄へフォーカスを移す
    | CmdScrollActivePaletteOption
      -- ^ パレットで選択中の候補項目を可視領域へスクロールする
    | CmdPrintWindow
      -- ^ ブラウザの印刷ダイアログ (@window.print()@) を起動する
    | CmdFocusMacroRepeatInput
      -- ^ マクロ回数指定モーダルの回数入力欄 (または実行ボタン) へフォーカスを移す
    | CmdInsertMarkdownSnippet !Text !Text !Bool
      -- ^ 任意の Markdown 補助スニペットを単純挿入する (前置テキスト, 後置テキスト, 行頭前置モードか。標準装飾はスマート変換コマンド群を優先)
    | CmdToggleInlineFormat !InlineFormatKind
      -- ^ 選択範囲またはカーソル位置へインライン Markdown 装飾 (太字・斜体・取り消し線・コード・傍点) をトグル適用する
    | CmdSetHeadingLevel !HeadingLevel
      -- ^ 選択行の見出しレベルを設定・切替・解除する (@HeadingNone@ で標準テキスト化、同一レベル再適用で解除)
    | CmdToggleListFormat !ListFormatKind
      -- ^ 選択行のリスト書式 (箇条書き・番号付き連番・チェックリスト) をインデント保持で切替・トグル解除する
    | CmdToggleBlockquote
      -- ^ 選択行の引用 (@> @) をトグル適用・解除する
    | CmdToggleTaskDone
      -- ^ 選択行のタスクリスト完了状態 (@[ ]@ ↔ @[x]@) をトグルする
    | CmdInsertMarkdownTable
      -- ^ カーソル位置へ GFM Markdown テーブル雛形 (3 列 × 2 行) を挿入する
    | CmdTableEdit !TableEditOp
      -- ^ カーソル位置の GFM Markdown テーブルに対して行・列編集を実行する
    | CmdRenumberOrderedList
      -- ^ カーソル位置の番号付きリストを 1 から順に自動リナンバリングする
    | CmdInsertLink
      -- ^ 選択テキスト (URL 判定付き) へ Markdown リンクをスマート挿入する
    | CmdInsertRubySnippet !Text !Text !Text
      -- ^ ルビ入力補助スニペットを挿入する (親文字開始記号, 読み開始記号, 読み終了記号)
    | CmdIndentMore
      -- ^ 選択行のインデントを 1 段深くする
    | CmdIndentLess
      -- ^ 選択行のインデントを 1 段浅くする
    | CmdSyncShortcuts !ShortcutSyncPayload
      -- ^ カスタムショートカットのディスパッチテーブル・動的ガード・プレースホルダーを JS 側へ同期する
    | CmdSetShortcutRecording !Bool
      -- ^ ショートカットキー録音モードの ON/OFF フラグを JS 側へ同期する
    | CmdMacroStartRecording !Int !MacroSlotId
      -- ^ 指定録画世代 ID およびスロットに対するキーボードマクロ録画を開始する
    | CmdMacroStopRecording
      -- ^ 進行中のキーボードマクロ録画を停止し記録済みステップを通知させる
    | CmdMacroCancelRecording
      -- ^ 進行中のキーボードマクロ録画を破棄して停止する (ログアウト・認証失効時等)
    | CmdMacroAppendStep !MacroStep
      -- ^ 進行中のキーボードマクロ録画バッファへ Wasm 側操作 (同梱拡張コマンド等) を追記する
    | CmdMacroPlay !MacroReplayRequest
      -- ^ キーボードマクロの 1 回・回数指定・末尾まで再生を開始する
    | CmdMacroReplayExtResult !MacroReplayExtResult
      -- ^ 協調リプレイ中の同梱 Haskell 拡張コマンド実行結果を JS 側へ返す
    | CmdMacroCancelReplay
      -- ^ 実行中の協調マクロリプレイを中断する
    | CmdSetShowInvisibles !Bool
      -- ^ エディタ内の不可視文字（全角・半角スペース・タブ・行末空白・改行）可視化を切り替える
    | CmdSetEditorOptions !Bool !Bool !Bool
      -- ^ エディタ動作表示設定を同期する (行番号表示, 行折り返し, タイプライタースクロール)
    | CmdFoldAll
      -- ^ Markdown 見出しセクションおよびフェンスドコードブロックをすべて折りたたむ
    | CmdUnfoldAll
      -- ^ エディタ内の折りたたみをすべて展開する
    | CmdScrollToLine !Int !Bool
      -- ^ 指定 1 始まり行番号へカーソル移動・スクロールする (行番号, 移動後にエディタへフォーカスするか)
    | CmdScrollPreviewToAnchor !Text
      -- ^ プレビューペイン内の指定見出しアンカー ID (@tt-md-h-...@) へスクロールする
    | CmdScrollActivePreviewMatch
      -- ^ プレビュー内検索で強調表示中のアクティブ一致要素 (@[data-preview-match-active="true"]@) へスクロールする
    deriving (Eq)

instance ToJSON EditorCommand where
    toJSON (CmdSyncDocument payload) = Aeson.object
        [ "type"                Aeson..= ("syncDocument" :: Text)
        , "docId"               Aeson..= payload.docId
        , "version"             Aeson..= payload.version
        , "body"                Aeson..= payload.body
        , "format"              Aeson..= toText payload.format
        , "readOnly"            Aeson..= payload.readOnly
        , "placeholder"         Aeson..= payload.placeholder
        , "resetHistory"        Aeson..= payload.resetHistory
        , "selection"           Aeson..= payload.selection
        , "initialCursorOffset" Aeson..= payload.initialCursorOffset
        , "initialScrollTop"    Aeson..= payload.initialScrollTop
        , "autoFocus"           Aeson..= payload.autoFocus
        ]
    toJSON (CmdRenameDocumentId oldId newId) = Aeson.object
        [ "type"     Aeson..= ("renameDocumentId" :: Text)
        , "oldDocId" Aeson..= oldId
        , "newDocId" Aeson..= newId
        ]
    toJSON CmdResetEditor = Aeson.object
        [ "type" Aeson..= ("resetEditor" :: Text)
        ]
    toJSON (CmdApplySearch params) = Aeson.object
        [ "type"          Aeson..= ("applySearch" :: Text)
        , "query"         Aeson..= params.query
        , "replacement"   Aeson..= params.replacement
        , "caseSensitive" Aeson..= params.caseSensitive
        , "useRegex"      Aeson..= params.useRegex
        , "wholeWord"     Aeson..= params.wholeWord
        ]
    toJSON CmdClearSearch = Aeson.object
        [ "type" Aeson..= ("clearSearch" :: Text)
        ]
    toJSON CmdFindNext = Aeson.object
        [ "type" Aeson..= ("findNext" :: Text)
        ]
    toJSON CmdFindPrevious = Aeson.object
        [ "type" Aeson..= ("findPrevious" :: Text)
        ]
    toJSON CmdReplaceNext = Aeson.object
        [ "type" Aeson..= ("replaceNext" :: Text)
        ]
    toJSON CmdReplaceAll = Aeson.object
        [ "type" Aeson..= ("replaceAll" :: Text)
        ]
    toJSON CmdUndo = Aeson.object
        [ "type" Aeson..= ("undo" :: Text)
        ]
    toJSON CmdRedo = Aeson.object
        [ "type" Aeson..= ("redo" :: Text)
        ]
    toJSON CmdFocus = Aeson.object
        [ "type" Aeson..= ("focus" :: Text)
        ]
    toJSON CmdFocusSearchInput = Aeson.object
        [ "type" Aeson..= ("focusSearchInput" :: Text)
        ]
    toJSON CmdFocusCommandPaletteInput = Aeson.object
        [ "type" Aeson..= ("focusCommandPaletteInput" :: Text)
        ]
    toJSON CmdScrollActivePaletteOption = Aeson.object
        [ "type" Aeson..= ("scrollActivePaletteOption" :: Text)
        ]
    toJSON CmdPrintWindow = Aeson.object
        [ "type" Aeson..= ("printWindow" :: Text)
        ]
    toJSON CmdFocusMacroRepeatInput = Aeson.object
        [ "type" Aeson..= ("focusMacroRepeatInput" :: Text)
        ]
    toJSON (CmdInsertMarkdownSnippet prefix suffix isLinePrefix) = Aeson.object
        [ "type"         Aeson..= ("insertMarkdownSnippet" :: Text)
        , "prefix"       Aeson..= prefix
        , "suffix"       Aeson..= suffix
        , "isLinePrefix" Aeson..= isLinePrefix
        ]
    toJSON (CmdToggleInlineFormat kind) = Aeson.object
        [ "type" Aeson..= ("toggleInlineFormat" :: Text)
        , "kind" Aeson..= inlineFormatKindToText kind
        ]
    toJSON (CmdSetHeadingLevel level) = Aeson.object
        [ "type"  Aeson..= ("setHeadingLevel" :: Text)
        , "level" Aeson..= headingLevelToInt level
        ]
    toJSON (CmdToggleListFormat kind) = Aeson.object
        [ "type" Aeson..= ("toggleListFormat" :: Text)
        , "kind" Aeson..= listFormatKindToText kind
        ]
    toJSON CmdToggleBlockquote = Aeson.object
        [ "type" Aeson..= ("toggleBlockquote" :: Text)
        ]
    toJSON CmdToggleTaskDone = Aeson.object
        [ "type" Aeson..= ("toggleTaskDone" :: Text)
        ]
    toJSON CmdInsertMarkdownTable = Aeson.object
        [ "type" Aeson..= ("insertMarkdownTable" :: Text)
        ]
    toJSON (CmdTableEdit op) = Aeson.object
        [ "type" Aeson..= ("tableEdit" :: Text)
        , "op"   Aeson..= tableEditOpToText op
        ]
    toJSON CmdRenumberOrderedList = Aeson.object
        [ "type" Aeson..= ("renumberOrderedList" :: Text)
        ]
    toJSON CmdInsertLink = Aeson.object
        [ "type" Aeson..= ("insertLink" :: Text)
        ]
    toJSON (CmdInsertRubySnippet opener readOpen readClose) = Aeson.object
        [ "type"      Aeson..= ("insertRubySnippet" :: Text)
        , "opener"    Aeson..= opener
        , "readOpen"  Aeson..= readOpen
        , "readClose" Aeson..= readClose
        ]
    toJSON CmdIndentMore = Aeson.object
        [ "type" Aeson..= ("indentMore" :: Text)
        ]
    toJSON CmdIndentLess = Aeson.object
        [ "type" Aeson..= ("indentLess" :: Text)
        ]
    toJSON (CmdSyncShortcuts payload) = Aeson.object
        [ "type"        Aeson..= ("syncShortcuts" :: Text)
        , "bindings"    Aeson..= map encodeSyncBinding payload.bindings
        , "guardKeys"   Aeson..= payload.guardKeys
        , "placeholder" Aeson..= payload.placeholder
        ]
      where
        encodeSyncBinding :: ShortcutSyncBinding -> Aeson.Value
        encodeSyncBinding b = Aeson.object
            [ "chord"        Aeson..= b.chord
            , "target"       Aeson..= b.actionTarget
            , "markdownOnly" Aeson..= b.markdownOnly
            ]
    toJSON (CmdSetShortcutRecording recording) = Aeson.object
        [ "type"      Aeson..= ("setShortcutRecording" :: Text)
        , "recording" Aeson..= recording
        ]
    toJSON (CmdMacroStartRecording recId sid) = Aeson.object
        [ "type"     Aeson..= ("macroStartRecording" :: Text)
        , "recordId" Aeson..= recId
        , "slotId"   Aeson..= sid
        ]
    toJSON CmdMacroStopRecording = Aeson.object
        [ "type" Aeson..= ("macroStopRecording" :: Text)
        ]
    toJSON CmdMacroCancelRecording = Aeson.object
        [ "type" Aeson..= ("macroCancelRecording" :: Text)
        ]
    toJSON (CmdMacroAppendStep step) = Aeson.object
        [ "type" Aeson..= ("macroAppendStep" :: Text)
        , "step" Aeson..= step
        ]
    toJSON (CmdMacroPlay req) = Aeson.object
        [ "type"    Aeson..= ("macroPlay" :: Text)
        , "request" Aeson..= req
        ]
    toJSON (CmdMacroReplayExtResult res) = Aeson.object
        [ "type"   Aeson..= ("macroReplayExtResult" :: Text)
        , "result" Aeson..= res
        ]
    toJSON CmdMacroCancelReplay = Aeson.object
        [ "type" Aeson..= ("macroCancelReplay" :: Text)
        ]
    toJSON (CmdSetShowInvisibles enabled) = Aeson.object
        [ "type"    Aeson..= ("setShowInvisibles" :: Text)
        , "enabled" Aeson..= enabled
        ]
    toJSON (CmdSetEditorOptions showLn wrap typewriter) = Aeson.object
        [ "type"             Aeson..= ("setEditorOptions" :: Text)
        , "showLineNumbers"  Aeson..= showLn
        , "lineWrapping"     Aeson..= wrap
        , "typewriterScroll" Aeson..= typewriter
        ]
    toJSON CmdFoldAll = Aeson.object
        [ "type" Aeson..= ("foldAll" :: Text)
        ]
    toJSON CmdUnfoldAll = Aeson.object
        [ "type" Aeson..= ("unfoldAll" :: Text)
        ]
    toJSON (CmdScrollToLine lineNo shouldFocus) = Aeson.object
        [ "type"  Aeson..= ("scrollToLine" :: Text)
        , "line"  Aeson..= lineNo
        , "focus" Aeson..= shouldFocus
        ]
    toJSON (CmdScrollPreviewToAnchor anchorId) = Aeson.object
        [ "type"     Aeson..= ("scrollPreviewToAnchor" :: Text)
        , "anchorId" Aeson..= anchorId
        ]
    toJSON CmdScrollActivePreviewMatch = Aeson.object
        [ "type" Aeson..= ("scrollActivePreviewMatch" :: Text)
        ]

-- | CodeMirror 6 から同期回収した未反映本文ペイロード。
-- 遅延・切替直後の文書間汚染を防ぐため、エディタ側の @docId@ および @syncVersion@ を併送する。
data PendingEditorBody = PendingEditorBody
    { body        :: !Text
      -- ^ エディタの現在本文
    , stats       :: !EditorStats
      -- ^ エディタの最新統計
    , docId       :: !(Maybe Text)
      -- ^ エディタが現在保持している文書 ID
    , syncVersion :: !(Maybe Int)
      -- ^ エディタが現在同期済みのバージョン番号
    } deriving (Eq)

-- | CodeMirror 6 ブリッジから Haskell (Miso) へ通知されるイベント。
data EditorEvent
    = EvtBodyDirty !EditorStats !(Maybe Text) !(Maybe Int)
      -- ^ デバウンス中の未同期本文変更が発生した軽量通知 (最新統計, 文書 ID, 同期バージョン)
    | EvtBodyChanged !Text !EditorStats !(Maybe Text) !(Maybe Int)
      -- ^ エディタ本文が変更された (更新後本文, 最新統計, 文書 ID, 同期バージョン)
    | EvtCursorMoved !EditorStats
      -- ^ カーソル・選択範囲が移動した
    | EvtCursorPositionChanged !Text !Int !Int !Bool !(Maybe UTCTime)
      -- ^ 文書ごとのカーソル・スクロール位置が更新された (文書 ID, UTF-16 カーソルオフセット, スクロール位置 px, 即時フラッシュか, 移動発生 UTC 日時)
    | EvtSaveShortcut
      -- ^ 明示的保存ショートカット (@Ctrl+S@ / @Cmd+S@) が押された
    | EvtOpenSearch !Bool !(Maybe Text)
      -- ^ 検索 (@Ctrl+F@) または置換 (@Ctrl+H@) ショートカットが押された (置換欄展開フラグ, 選択語からの初期検索語)
    | EvtCloseSearch
      -- ^ 検索パネル内で @Escape@ が押され閉じる要求が発生した
    | EvtPreviewFindStep !Bool
      -- ^ プレビュー専用モード (@ModePreview@) での検索一致ステップ移動要求 (@True@: 次へ、@False@: 前へ)
    | EvtSearchStatus !EditorSearchStatus
      -- ^ 検索一致件数や正規表現エラー状態が更新された
    | EvtHistoryState !Bool !Bool
      -- ^ Undo / Redo 可否が更新された (canUndo, canRedo)
    | EvtOpenCommandPalette
      -- ^ コマンドパレット起動ショートカット (@Ctrl+Shift+P@ / @Cmd+Shift+P@) が押された
    | EvtOpenQuickSwitcher
      -- ^ 文書クイックスイッチャー起動ショートカット (@Ctrl+Alt+K@ / @Cmd+Option+K@) が押された
    | EvtPaletteKeyNav !Text
      -- ^ パレット検索入力欄でのキーボード選択操作 (@"next"@ / @"prev"@ / @"confirm"@)
    | EvtTogglePreview
      -- ^ 編集 / プレビュー切替ショートカット (@Ctrl+Alt+P@ / @Cmd+Option+P@) が押された
    | EvtToggleOutline
      -- ^ ライブアウトライン開閉ショートカット (@Ctrl+Alt+O@ / @Cmd+Option+O@) が押された
    | EvtToggleZenMode
      -- ^ 集中（Zen）モード切替ショートカット (@Ctrl+Alt+Z@ / @Cmd+Option+Z@) が押された
    | EvtSplitRatioChanged !Int
      -- ^ 分割ペイン幅リサイズハンドルで比率 (%) が確定変更された (20〜80 へクランプ)
    | EvtOpenShortcutsHelp
      -- ^ ショートカット一覧ヘルプ起動ショートカット (@Ctrl+/@ / @Cmd+/@) が押された
    | EvtRunExtensionShortcut !ExtensionId !CommandId
      -- ^ カスタムショートカットから同梱拡張コマンドの実行が要求された (拡張 ID, コマンド ID)
    | EvtShortcutKeyRecorded !Text
      -- ^ キー録音モードで正規化済みキー文字列が記録された
    | EvtShortcutRecordCancelled
      -- ^ キー録音モードが @Escape@ でキャンセルされた
    | EvtShortcutRecordUnsupported !Text
      -- ^ キー録音モードで非サポートキーが押下された (生キー表示文字列)
    | EvtMacroToggleRecordShortcut
      -- ^ マクロ録画開始 / 停止ショートカットが押された
    | EvtMacroPlayOnceShortcut
      -- ^ マクロ 1 回再生ショートカットが押された
    | EvtMacroPlayRepeatShortcut
      -- ^ マクロ回数指定 / 末尾まで再生ショートカットが押された
    | EvtMacroOpenManagerShortcut
      -- ^ マクロ管理モーダルを開くショートカットが押された
    | EvtMacroRecordingStateChanged !Int !Bool !Int
      -- ^ マクロ録画状態の更新通知 (録画世代 ID, 録画中か, 現在の記録ステップ数)
    | EvtMacroRecorded !Int !MacroSlotId ![MacroStep] !Bool
      -- ^ マクロ録画停止時の記録ステップ確定通知 (録画世代 ID, 対象スロット ID, 記録済みステップ列, 上限切り詰めが発生したか)
    | EvtMacroReplayNeedExtension !Int !ExtensionId !CommandId !Text !Int !Int
      -- ^ 協調リプレイ中に同梱 Haskell 拡張コマンド実行が必要になった通知 (replayId, extId, cmdId, 現在本文, anchor, head)
    | EvtMacroReplayFinished !MacroReplayFinishedPayload
      -- ^ マクロ再生の完了または安全停止通知
    deriving (Eq)

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show EditorStats
deriving instance Show WritingStats
deriving instance Show EditorSyncPayload
deriving instance Show EditorSearchParams
deriving instance Show EditorSearchStatus
deriving instance Show InlineFormatKind
deriving instance Show ListFormatKind
deriving instance Show HeadingLevel
deriving instance Show TableEditOp
deriving instance Show ShortcutSyncPayload
deriving instance Show EditorCommand
deriving instance Show PendingEditorBody
deriving instance Show EditorEvent
#endif

instance FromJSON EditorEvent where
    parseJSON = Aeson.withObject "EditorEvent" $ \ obj -> do
        evtType <- obj Aeson..: "type" :: Parser Text
        case evtType of
            "bodyDirty" ->
                EvtBodyDirty
                    <$> obj Aeson..:  "stats"
                    <*> obj Aeson..:? "docId"
                    <*> obj Aeson..:? "syncVersion"
            "bodyChanged" ->
                EvtBodyChanged
                    <$> obj Aeson..:  "body"
                    <*> obj Aeson..:  "stats"
                    <*> obj Aeson..:? "docId"
                    <*> obj Aeson..:? "syncVersion"
            "cursorMoved" ->
                EvtCursorMoved
                    <$> obj Aeson..: "stats"
            "cursorPositionChanged" ->
                EvtCursorPositionChanged
                    <$> obj Aeson..:  "docId"
                    <*> obj Aeson..:  "cursorOffset"
                    <*> obj Aeson..:  "scrollTop"
                    <*> obj Aeson..:? "immediate" Aeson..!= False
                    <*> ((>>= parseMaybe parseJSON) <$> obj Aeson..:? "updatedAt")
            "saveShortcut" ->
                pure EvtSaveShortcut
            "openSearch" ->
                EvtOpenSearch
                    <$> obj Aeson..:? "showReplace" Aeson..!= False
                    <*> obj Aeson..:? "initialQuery"
            "closeSearch" ->
                pure EvtCloseSearch
            "previewFindStep" ->
                EvtPreviewFindStep
                    <$> obj Aeson..:? "forward" Aeson..!= True
            "searchStatus" -> do
                cnt    <- obj Aeson..:  "matchCount"
                act    <- obj Aeson..:  "activeMatch"
                capped <- obj Aeson..:? "matchCapped" Aeson..!= False
                err    <- obj Aeson..:? "regexError"
                pure $ EvtSearchStatus EditorSearchStatus
                    { matchCount  = cnt
                    , activeMatch = act
                    , matchCapped = capped
                    , regexError  = err
                    }
            "historyState" ->
                EvtHistoryState
                    <$> obj Aeson..: "canUndo"
                    <*> obj Aeson..: "canRedo"
            "openCommandPalette" ->
                pure EvtOpenCommandPalette
            "openQuickSwitcher" ->
                pure EvtOpenQuickSwitcher
            "paletteKeyNav" ->
                EvtPaletteKeyNav <$> obj Aeson..: "nav"
            "togglePreview" ->
                pure EvtTogglePreview
            "toggleOutline" ->
                pure EvtToggleOutline
            "toggleZenMode" ->
                pure EvtToggleZenMode
            "splitRatioChanged" ->
                EvtSplitRatioChanged
                    <$> obj Aeson..: "ratio"
            "openShortcutsHelp" ->
                pure EvtOpenShortcutsHelp
            "runExtensionShortcut" -> do
                extRaw <- obj Aeson..: "extensionId"
                cmdRaw <- obj Aeson..: "commandId"
                pure (EvtRunExtensionShortcut (ExtensionId extRaw) (CommandId cmdRaw))
            "shortcutKeyRecorded" ->
                EvtShortcutKeyRecorded
                    <$> obj Aeson..: "chord"
            "shortcutRecordCancelled" ->
                pure EvtShortcutRecordCancelled
            "shortcutRecordUnsupported" ->
                EvtShortcutRecordUnsupported
                    <$> obj Aeson..:? "rawKey" Aeson..!= ""
            "macroToggleRecordShortcut" ->
                pure EvtMacroToggleRecordShortcut
            "macroPlayOnceShortcut" ->
                pure EvtMacroPlayOnceShortcut
            "macroPlayRepeatShortcut" ->
                pure EvtMacroPlayRepeatShortcut
            "macroOpenManagerShortcut" ->
                pure EvtMacroOpenManagerShortcut
            "macroRecordingState" ->
                EvtMacroRecordingStateChanged
                    <$> obj Aeson..:? "recordId"  Aeson..!= 0
                    <*> obj Aeson..:  "recording"
                    <*> obj Aeson..:? "stepCount" Aeson..!= 0
            "macroRecorded" -> do
                recId     <- obj Aeson..:? "recordId" Aeson..!= 0
                sid       <- obj Aeson..:? "slotId" Aeson..!= quickSlotId
                rawSteps  <- obj Aeson..:? "steps"  Aeson..!= ([] :: [Aeson.Value])
                truncated <- obj Aeson..:? "truncated" Aeson..!= False
                let parsedSteps :: [MacroStep]
                    parsedSteps = sanitizeMacroSteps (mapMaybe (parseMaybe parseJSON) rawSteps)
                pure (EvtMacroRecorded recId sid parsedSteps truncated)
            "macroReplayNeedExtension" -> do
                rid    <- obj Aeson..: "replayId"
                extRaw <- obj Aeson..: "extensionId"
                cmdRaw <- obj Aeson..: "commandId"
                bodyTx <- obj Aeson..: "body"
                anc    <- obj Aeson..:? "anchor" Aeson..!= 0
                hd     <- obj Aeson..:? "head"   Aeson..!= 0
                pure (EvtMacroReplayNeedExtension rid (ExtensionId extRaw) (CommandId cmdRaw) bodyTx anc hd)
            "macroReplayFinished" ->
                EvtMacroReplayFinished <$> obj Aeson..: "payload"
            other ->
                fail ("Unknown editor event type: " <> Txt.unpack other)

-- | 'EditorCommand' を JSFFI 送信用の UTF-8 JSON テキストへ純粋にエンコードする。
encodeEditorCommandJson :: EditorCommand -> Text
encodeEditorCommandJson =
    TxtEnc.decodeUtf8Lenient . LazyBS.toStrict . Aeson.encode

-- | JSFFI 経由で受信した JSON テキストを 'EditorEvent' へ純粋にデコードする。
decodeEditorEventJson :: Text -> Either Text EditorEvent
decodeEditorEventJson rawJson =
    case Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson) of
        Left errMsg -> Left (Txt.pack errMsg)
        Right evt   -> Right evt

-- | デバウンス中の未同期本文回収 JSON (@{"body": ..., "stats": ..., "docId": ..., "syncVersion": ...}@) を純粋にデコードする。
-- 空文字列または不正 JSON の場合は 'Nothing' を返す。
decodePendingBodyJson :: Text -> Maybe PendingEditorBody
decodePendingBodyJson rawJson
    | Txt.null rawJson = Nothing
    | otherwise = case Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson) of
        Left _    -> Nothing
        Right val -> parseMaybe parsePending val
  where
    parsePending :: Aeson.Value -> Parser PendingEditorBody
    parsePending = Aeson.withObject "PendingEditorBody" $ \ obj ->
        PendingEditorBody
            <$> obj Aeson..:  "body"
            <*> obj Aeson..:  "stats"
            <*> obj Aeson..:? "docId"
            <*> obj Aeson..:? "syncVersion"

#ifdef WASM
foreign import javascript unsafe
    "if (globalThis.__tamatsuzuraEditor && typeof globalThis.__tamatsuzuraEditor.dispatchCommand === 'function') { globalThis.__tamatsuzuraEditor.dispatchCommand($1); }"
    jsDispatchEditorCommand :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { if (globalThis.__tamatsuzuraEditor && typeof globalThis.__tamatsuzuraEditor.consumePendingBody === 'function') { return globalThis.__tamatsuzuraEditor.consumePendingBody(); } return ''; })()"
    jsConsumePendingEditorBody :: IO JSVal

foreign import javascript unsafe
    "if (globalThis.__tamatsuzuraEditor && typeof globalThis.__tamatsuzuraEditor.subscribe === 'function') { globalThis.__tamatsuzuraEditor.subscribe($1); }"
    jsSubscribeEditor :: JSVal -> IO ()
#endif

-- | CodeMirror 6 ブリッジへコマンドを送信する。
-- ネイティブ (非 Wasm) 環境ではテスト安全のため no-op とする。
dispatchEditorCommand :: EditorCommand -> IO ()
#ifdef WASM
dispatchEditorCommand cmd = do
    cmdVal <- toJSVal (encodeEditorCommandJson cmd)
    jsDispatchEditorCommand cmdVal
#else
dispatchEditorCommand _cmd = pure ()
#endif

-- | CodeMirror 6 側でデバウンス待ちになっている未同期本文を同期的に回収する。
-- 未同期変更がない場合、およびネイティブ (非 Wasm) 環境では 'Nothing' を返す。
consumePendingEditorBody :: IO (Maybe PendingEditorBody)
#ifdef WASM
consumePendingEditorBody = do
    rawVal <- jsConsumePendingEditorBody
    mTxt   <- fromJSVal rawVal :: IO (Maybe Text)
    pure (mTxt >>= decodePendingBodyJson)
#else
consumePendingEditorBody = pure Nothing
#endif

-- | CodeMirror 6 ブリッジからのイベントを受信して Miso アクションへ変換する Subscription。
editorEventsSub :: (EditorEvent -> action) -> Sub model action
#ifdef WASM
editorEventsSub toAction sink _getModel = do
    cb <- asyncCallback1 $ \ rawVal -> do
        mTxt <- fromJSVal rawVal :: IO (Maybe Text)
        case mTxt of
            Nothing  -> pure ()
            Just txt -> case decodeEditorEventJson txt of
                Left _    -> pure ()
                Right evt -> sink (toAction evt)
    jsSubscribeEditor cb
#else
editorEventsSub _toAction _sink _getModel = pure ()
#endif
