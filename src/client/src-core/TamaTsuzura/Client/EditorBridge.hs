{-# LANGUAGE BangPatterns          #-}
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
    , computeTextStatsWithSelection
    , utf16TextLength
    , countCodePointsInUtf16Range
    , extractUtf16RangeText
    , WritingStats(..)
    , emptyWritingStats
    , defaultReadingSpeedCpm
    , minReadingSpeedCpm
    , maxReadingSpeedCpm
    , sanitizeReadingSpeedCpm
    , extractNetProseText
    , computeWritingStats
    , computeWritingStatsWithOptions
    , computeOutlineSectionCharCounts
    , maxWritingGoalChars
    , maxStoredWritingGoals
    , sanitizeWritingGoal
    , parseWritingGoalInput
    , computeGoalProgressPercent
    , maxFoldedRangesCount
    , LocalCursorContinuity(..)
    , emptyLocalCursorContinuity
    , sanitizeLocalCursorContinuity
    , localCursorContinuityJsonPairs
    , parseLocalCursorContinuityObject
    , DocLinkCandidate(..)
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
    , UiKeyContext(..)
    , defaultUiKeyContext
    , MergeShortcutKey(..)
    , mergeShortcutKeyToText
    , mergeShortcutKeyFromText
    , MenuFocusTarget(..)
    , menuFocusTargetToText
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

import           Data.Aeson                              (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                              as Aeson
import           Data.Aeson.Types                        (KeyValue, Parser, parseMaybe)
import qualified Data.ByteString.Lazy                    as LazyBS
import qualified Data.Char                               as Char
import qualified Data.IntMap.Strict                      as IntMap
import qualified Data.IntSet                             as IntSet
import qualified Data.List                               as List
import           Data.Map.Strict                         (Map)
import           Data.Maybe                              (catMaybes, fromMaybe, mapMaybe)
import           Data.Text                               (Text)
import qualified Data.Text                               as Txt
import qualified Data.Text.Encoding                      as TxtEnc
import qualified Data.Text.Foreign                       as TxtForeign
import           Data.Time.Clock                         (UTCTime)
import           Miso.Effect                             (Sub)
import           TamaTsuzura.Client.Macro
    ( MacroReplayExtResult(..)
    , MacroReplayFinishedPayload(..)
    , MacroReplayRequest(..)
    , MacroSlotId(..)
    , MacroStep(..)
    , quickSlotId
    , sanitizeMacroSteps
    )
import           TamaTsuzura.Client.Shortcuts            (ShortcutId, ShortcutSyncBinding(..), shortcutIdFromKey)
import           TamaTsuzura.Common.DocLink              (ParsedWikiLink(..), parseWikiLinkAt)
import           TamaTsuzura.Common.Document             (DocumentFormat(..))
import           TamaTsuzura.Common.Markdown.Frontmatter (splitLeadingFrontmatter)
import           TamaTsuzura.Common.Markdown.Inline
    ( BacktickRuns
    , consumeBacktickRun
    , consumeEscapedBacktick
    , countBacktickRuns
    , decrementBacktickRuns
    , hasUnclosedBacktick
    , matchExactBacktickSpan
    )
import           TamaTsuzura.Common.Markdown.Syntax
    ( FenceState
    , charUtf16Units
    , isClosingFence
    , isThematicBreak
    , normalizeLineEndings
    , parseOpeningFence
    , stripUpTo3Spaces
    , utf16Length
    )
import           TamaTsuzura.Common.Ruby                 (isRubyKanjiChar, stripRubyText)
import           TamaTsuzura.Common.ToText               (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId(..)
    , DiagnosticRange(..)
    , ExtensionDiagnostic(..)
    , ExtensionId(..)
    , ResolvedLocale
    , resolveLocalizedText
    )
#ifdef WASM
import           GHC.Wasm.Prim                           (JSVal)
import           Miso.DSL                                (asyncCallback1, fromJSVal, toJSVal)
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
utf16TextLength = utf16Length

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
            else go fromU16 toU16 0 0 (normalizeLineEndings body)
  where
    go :: Int -> Int -> Int -> Int -> Text -> Int
    go fromU16 toU16 !pos !acc rest
        | pos >= toU16 = acc
        | otherwise = case Txt.uncons rest of
            Nothing -> acc
            Just (ch, more) ->
                let w :: Int
                    w = charUtf16Units ch

                    nextPos :: Int
                    nextPos = pos + w

                    nextAcc :: Int
                    nextAcc = if nextPos > fromU16 then acc + 1 else acc
                in  go fromU16 toU16 nextPos nextAcc more

-- | LF 正規化後のテキストから指定 UTF-16 オフセット範囲 @[anchorU16, headU16)@ の部分文字列を安全に抽出する。
-- 逆向き選択や範囲外オフセットは安全にクランプし、サロゲートペア境界に跨る文字も欠損せず含む。
extractUtf16RangeText :: Text -> Int -> Int -> Text
extractUtf16RangeText body anchorU16 headU16 =
    let fromU16 :: Int
        fromU16 = max 0 (min anchorU16 headU16)

        toU16 :: Int
        toU16 = max 0 (max anchorU16 headU16)
    in  if toU16 <= fromU16
            then ""
            else Txt.pack (reverse (goExtract fromU16 toU16 0 [] (normalizeLineEndings body)))
  where
    goExtract :: Int -> Int -> Int -> [Char] -> Text -> [Char]
    goExtract fromU16 toU16 !pos acc rest
        | pos >= toU16 = acc
        | otherwise = case Txt.uncons rest of
            Nothing -> acc
            Just (ch, more) ->
                let w :: Int
                    w = charUtf16Units ch

                    nextPos :: Int
                    nextPos = pos + w

                    nextAcc :: [Char]
                    nextAcc = if nextPos > fromU16 then ch : acc else acc
                in  goExtract fromU16 toU16 nextPos nextAcc more

-- | 生テキストから行数・文字数を純粋に算出する (エディタ未マウント時の初期表示・テスト用)。
-- CodeMirror 6 の @doc.length@ と一致するよう改行コードを LF へ正規化した UTF-16 長と
-- Unicode コードポイント基準の実文字数の双方を算出する。
computeTextStats :: Text -> EditorStats
computeTextStats body =
    let normalized :: Text
        normalized = normalizeLineEndings body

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

data SelectionStatsScan = SelectionStatsScan
    { scanUtf16Len     :: !Int
    , scanCodePoints   :: !Int
    , scanTotalLines   :: !Int
    , scanLineStartU16 :: !Int
    , scanClampedHead  :: !(Maybe (Int, Int, Int))
    }

-- | 生テキストと UTF-16 選択範囲 @(rawAnchorU16, rawHeadU16)@ から、CodeMirror 6 の @computeEditorStats@ と
-- 完全に一致する行数・文字数・1 始まりカーソル行／列・クランプ済み選択範囲・選択コードポイント数を単一走査で算出する (M88 Phase 2)。
-- @ModePreview@ 起動で CodeMirror 6 マウントを遅延中も、保存済みカーソル位置や拡張機能実行後の選択範囲を
-- JS からの @EvtCursorMoved@ 往復なしで即座に 'EditorStats' へ反映するために用いる。
computeTextStatsWithSelection :: Text -> Int -> Int -> EditorStats
computeTextStatsWithSelection body rawAnchorU16 rawHeadU16
    | rawAnchorU16 <= 0 && rawHeadU16 <= 0 = computeTextStats body
    | otherwise =
        let normalized :: Text
            normalized = normalizeLineEndings body

            targetAnchor :: Int
            targetAnchor = max 0 rawAnchorU16

            targetHead :: Int
            targetHead = max 0 rawHeadU16

            initScan :: SelectionStatsScan
            initScan = SelectionStatsScan
                { scanUtf16Len     = 0
                , scanCodePoints   = 0
                , scanTotalLines   = 1
                , scanLineStartU16 = 0
                , scanClampedHead  = if targetHead == 0 then Just (0, 1, 1) else Nothing
                }

            done :: SelectionStatsScan
            done = Txt.foldl' (step targetHead) initScan normalized

            clampedAnchor :: Int
            clampedAnchor = min done.scanUtf16Len targetAnchor

            (clampedHead, cLine, cCol) = fromMaybe
                ( done.scanUtf16Len
                , done.scanTotalLines
                , done.scanUtf16Len - done.scanLineStartU16 + 1
                )
                done.scanClampedHead

            selStart :: Int
            selStart = min clampedAnchor clampedHead

            selEnd :: Int
            selEnd = max clampedAnchor clampedHead

            selCp :: Int
            selCp =
                if selEnd <= selStart
                    then 0
                    else countCodePointsInUtf16Range normalized selStart selEnd
        in  EditorStats
                { lineCount          = done.scanTotalLines
                , charCount          = done.scanUtf16Len
                , cursorLine         = cLine
                , cursorCol          = cCol
                , selectionStart     = selStart
                , selectionEnd       = selEnd
                , codePointCount     = done.scanCodePoints
                , selectedCodePoints = selCp
                , selectionCount     = 1
                }
  where
    step :: Int -> SelectionStatsScan -> Char -> SelectionStatsScan
    step targetHead !acc ch =
        let w :: Int
            w = charUtf16Units ch

            pos :: Int
            pos = acc.scanUtf16Len

            nextPos :: Int
            nextPos = pos + w

            nextHead :: Maybe (Int, Int, Int)
            nextHead = case acc.scanClampedHead of
                Just h  -> Just h
                Nothing ->
                    if nextPos > targetHead
                        then Just (targetHead, acc.scanTotalLines, targetHead - acc.scanLineStartU16 + 1)
                        else Nothing

            nextLines :: Int
            !nextLines = if ch == '\n' then acc.scanTotalLines + 1 else acc.scanTotalLines

            nextLineStart :: Int
            !nextLineStart = if ch == '\n' then nextPos else acc.scanLineStartU16
        in  SelectionStatsScan
                { scanUtf16Len     = nextPos
                , scanCodePoints   = acc.scanCodePoints + 1
                , scanTotalLines   = nextLines
                , scanLineStartU16 = nextLineStart
                , scanClampedHead  = nextHead
                }

-- | 執筆統計の詳細メトリクス（Unicode コードポイント基準）。
data WritingStats = WritingStats
    { totalCodePoints      :: !Int
      -- ^ 改行を含む全文字数（LF 正規化後の Unicode コードポイント数、サロゲートペアを 1 文字として計上）
    , nonWhitespaceChars   :: !Int
      -- ^ 半角／全角スペース・タブ・改行等の空白文字を除いた文字数
    , netBodyChars         :: !Int
      -- ^ Markdown 記法・URL・HTML コメント・ルビ読み／記号・傍点記号および空白・改行を除外した実本文文字数
    , manuscriptLines20    :: !Int
      -- ^ 400 字詰め原稿用紙 (20 字 × 20 行) 基準の換算行数（純本文 0 文字時は 0）
    , manuscriptPages400   :: !Int
      -- ^ 400 字詰め原稿用紙換算枚数（@ceiling (manuscriptLines20 / 20)@、純本文 0 文字時は 0）
    , readingTimeMinutes   :: !Int
      -- ^ 推定読了時間（分、純本文文字数を設定読了速度で切り上げ換算、0 文字時は 0）
    , kanjiChars           :: !Int
      -- ^ 実本文中の漢字文字数 ('isRubyKanjiChar' 基準)
    , kanjiRatioPercent    :: !Int
      -- ^ 漢字率 (0..100%、四捨五入、純本文 0 文字時は 0)
    , dialogueChars        :: !Int
      -- ^ 実本文中の会話文文字数（閉じられた @「…」@ / @『…』@ 内の空白除外文字数、鉤括弧含む）
    , dialogueRatioPercent :: !Int
      -- ^ 会話文比率 (0..100%、四捨五入、純本文 0 文字時は 0)
    } deriving (Eq)

-- | 空文書時の初期執筆統計。
emptyWritingStats :: WritingStats
emptyWritingStats = WritingStats
    { totalCodePoints      = 0
    , nonWhitespaceChars   = 0
    , netBodyChars         = 0
    , manuscriptLines20    = 0
    , manuscriptPages400   = 0
    , readingTimeMinutes   = 0
    , kanjiChars           = 0
    , kanjiRatioPercent    = 0
    , dialogueChars        = 0
    , dialogueRatioPercent = 0
    }

-- | 既定の読了速度（日本語標準: 500 文字/分）。
defaultReadingSpeedCpm :: Int
defaultReadingSpeedCpm = 500

-- | 読了速度の最小許可値（200 文字/分）。
minReadingSpeedCpm :: Int
minReadingSpeedCpm = 200

-- | 読了速度の最大許可値（1,200 文字/分）。
maxReadingSpeedCpm :: Int
maxReadingSpeedCpm = 1200

-- | 読了速度設定値を安全な許可範囲 (@minReadingSpeedCpm .. maxReadingSpeedCpm@) へクランプする。
sanitizeReadingSpeedCpm :: Int -> Int
sanitizeReadingSpeedCpm n = max minReadingSpeedCpm (min maxReadingSpeedCpm n)

-- | 文書形式に応じて Markdown 記法・YAML Frontmatter・HTML コメント・URL・ルビ読み／傍点記号を
-- 除外した実本文テキストを抽出する（'FormatPlainText' はルビ・傍点記号のみ除外）。
-- 常に元テキストの部分文字列のみを残すため、空白除外文字数は決して増加しない。
extractNetProseText :: DocumentFormat -> Text -> Text
extractNetProseText fmt rawBody =
    let normalized :: Text
        normalized = normalizeLineEndings rawBody
        proseLines :: [Maybe Text]
        proseLines = extractNetProseLines fmt normalized
    in  Txt.intercalate "\n" (catMaybes proseLines)

-- | 生テキストから詳細な執筆統計（既定 Markdown・500 文字/分）を算出する。
computeWritingStats :: Text -> WritingStats
computeWritingStats = computeWritingStatsWithOptions FormatMarkdown defaultReadingSpeedCpm

-- | 文書形式および読了速度 (文字/分) を考慮して詳細な執筆統計を算出する (M67 Phase 3)。
-- Markdown 文書では Frontmatter・HTML コメント・URL・見出し/引用/リスト/強調/リンク URL 等の記法を除外した
-- 実本文文字数に基づき、原稿用紙換算・読了時間・漢字率・会話文比率を算出する。
computeWritingStatsWithOptions :: DocumentFormat -> Int -> Text -> WritingStats
computeWritingStatsWithOptions fmt rawSpeedCpm body =
    let normalized :: Text
        normalized = normalizeLineEndings body

        totalCp :: Int
        totalCp = Txt.length normalized

        noWs :: Int
        noWs = countNonWhitespace normalized

        trimmedForLines :: Text
        trimmedForLines = fromMaybe normalized (Txt.stripSuffix "\n" normalized)

        proseLinesMaybe :: [Maybe Text]
        proseLinesMaybe =
            if Txt.null trimmedForLines
                then []
                else extractNetProseLines fmt trimmedForLines

        keptLines :: [Text]
        keptLines = catMaybes proseLinesMaybe

        netBody :: Int
        netBody = List.foldl' (\ acc ln -> acc + countNonWhitespace ln) 0 keptLines

        msLines :: Int
        msLines
            | netBody == 0 = 0
            | otherwise    = List.foldl' (\ acc ln -> acc + lineToRows20 ln) 0 keptLines

        msPages :: Int
        msPages
            | msLines == 0 = 0
            | otherwise    = (msLines + 19) `div` 20

        speedCpm :: Int
        speedCpm = sanitizeReadingSpeedCpm rawSpeedCpm

        readMin :: Int
        readMin
            | netBody == 0 = 0
            | otherwise    = (netBody + speedCpm - 1) `div` speedCpm

        kanjiCnt :: Int
        kanjiCnt = List.foldl' (\ acc ln -> acc + countKanjiChars ln) 0 keptLines

        kanjiPct :: Int
        kanjiPct = computeRoundedPercent kanjiCnt netBody

        dialogueCnt :: Int
        dialogueCnt = countDialogueCharsInLines keptLines

        dialoguePct :: Int
        dialoguePct = computeRoundedPercent dialogueCnt netBody
    in  WritingStats
            { totalCodePoints      = totalCp
            , nonWhitespaceChars   = noWs
            , netBodyChars         = netBody
            , manuscriptLines20    = msLines
            , manuscriptPages400   = msPages
            , readingTimeMinutes   = readMin
            , kanjiChars           = kanjiCnt
            , kanjiRatioPercent    = kanjiPct
            , dialogueChars        = dialogueCnt
            , dialogueRatioPercent = dialoguePct
            }
  where
    lineToRows20 :: Text -> Int
    lineToRows20 ln =
        let len :: Int
            len = Txt.length ln
        in  if len == 0 then 1 else (len + 19) `div` 20

    countKanjiChars :: Text -> Int
    countKanjiChars = Txt.foldl' (\ acc ch -> if isRubyKanjiChar ch then acc + 1 else acc) 0

    computeRoundedPercent :: Int -> Int -> Int
    computeRoundedPercent part total
        | total <= 0 = 0
        | otherwise  =
            let clampedPart :: Integer
                clampedPart = toInteger (max 0 (min total part))
                totalI :: Integer
                totalI = toInteger total
            in  fromInteger ((clampedPart * 100 + (totalI `div` 2)) `div` totalI)

-- | アウトラインの各見出し @(level, 1始まり行番号)@ ごとに、その見出し直後から次の同格以上見出し直前までに
-- 含まれる実本文文字数（見出し行自体を除く）を累積和で O(L + H) で算出する (M67 Phase 3)。
computeOutlineSectionCharCounts :: DocumentFormat -> Text -> [(Int, Int)] -> [Int]
computeOutlineSectionCharCounts _ _ [] = []
computeOutlineSectionCharCounts fmt body headings =
    let normalized :: Text
        normalized = normalizeLineEndings body

        proseLines :: [Maybe Text]
        proseLines = extractNetProseLines fmt normalized

        headingLineSet :: IntSet.IntSet
        headingLineSet = IntSet.fromList (map snd headings)

        totalLines :: Int
        totalLines = length proseLines

        prefixMap :: IntMap.IntMap Int
        prefixMap = buildPrefix headingLineSet 1 0 (IntMap.singleton 0 0) proseLines

        lookupPref :: Int -> Int
        lookupPref idx =
            let clamped :: Int
                clamped = max 0 (min totalLines idx)
            in  fromMaybe 0 (IntMap.lookup clamped prefixMap)

        computeFor :: [(Int, Int)] -> [Int]
        computeFor [] = []
        computeFor ((lvl, startLn) : rest) =
            let endLn :: Int
                endLn = case List.find (\ (nextLvl, _) -> nextLvl <= lvl) rest of
                    Just (_, nextStartLn) -> max startLn (nextStartLn - 1)
                    Nothing               -> totalLines
                cnt :: Int
                cnt = max 0 (lookupPref endLn - lookupPref startLn)
            in  cnt : computeFor rest
    in  computeFor headings
  where
    buildPrefix :: IntSet.IntSet -> Int -> Int -> IntMap.IntMap Int -> [Maybe Text] -> IntMap.IntMap Int
    buildPrefix _ !_ !_ acc [] = acc
    buildPrefix hSet !lnNo !running acc (mLine : rest) =
        let lineChars :: Int
            lineChars
                | IntSet.member lnNo hSet = 0
                | otherwise               = maybe 0 countNonWhitespace mLine
            nextRunning :: Int
            nextRunning = running + lineChars
            nextAcc :: IntMap.IntMap Int
            nextAcc = IntMap.insert lnNo nextRunning acc
        in  nextRunning `seq` buildPrefix hSet (lnNo + 1) nextRunning nextAcc rest

countNonWhitespace :: Text -> Int
countNonWhitespace = Txt.foldl' (\ !acc ch -> if Char.isSpace ch then acc else acc + 1) 0

-- | 実本文行リストから、段落内で正しく閉じられた @「…」@ / @『…』@ 会話文（空白除外、鉤括弧含む）の
-- 総文字数を算出する。閉じ忘れの開き鉤括弧で文書末尾まで誤って会話文扱いされるのを防ぐため、
-- 空行で区切られた段落ごとに閉じ鉤括弧までを確定計上する。
countDialogueCharsInLines :: [Text] -> Int
countDialogueCharsInLines = goPara 0
  where
    goPara :: Int -> [Text] -> Int
    goPara !acc [] = acc
    goPara !acc ls =
        let (paraLines, afterPara) = break (Txt.null . Txt.strip) ls
            restLines :: [Text]
            restLines = dropWhile (Txt.null . Txt.strip) afterPara
            paraTxt :: Text
            paraTxt = Txt.intercalate "\n" paraLines
            paraCnt :: Int
            paraCnt = countDialogueInParagraph paraTxt
            nextAcc :: Int
            nextAcc = acc + paraCnt
        in  nextAcc `seq` goPara nextAcc restLines

    countDialogueInParagraph :: Text -> Int
    countDialogueInParagraph = goScan 0 0 0
      where
        -- depth: 「 / 『 の入れ子深さ, pending: 現在の未確定会話文内非空白文字数, confirmed: 確定済み文字数
        goScan :: Int -> Int -> Int -> Text -> Int
        goScan !_ !_ !confirmed remTxt | Txt.null remTxt = confirmed
        goScan !depth !pending !confirmed remTxt = case Txt.uncons remTxt of
            Nothing -> confirmed
            Just (ch, rest)
                | ch == '「' || ch == '『' ->
                    let nextDepth :: Int
                        nextDepth = depth + 1
                        nextPending :: Int
                        nextPending = pending + 1
                    in  nextDepth `seq` nextPending `seq` goScan nextDepth nextPending confirmed rest
                | (ch == '」' || ch == '』') && depth > 0 ->
                    let nextDepth :: Int
                        nextDepth = depth - 1
                        nextPending :: Int
                        nextPending = pending + 1
                    in  if nextDepth == 0
                            then
                                -- 「」単体の空括弧は会話文として数えない
                                let added :: Int
                                    added = if nextPending > 2 then nextPending else 0
                                    nextConf :: Int
                                    nextConf = confirmed + added
                                in  nextConf `seq` goScan 0 0 nextConf rest
                            else
                                nextDepth `seq` nextPending `seq` goScan nextDepth nextPending confirmed rest
                | depth > 0 ->
                    let nextPending :: Int
                        nextPending = if Char.isSpace ch then pending else pending + 1
                    in  nextPending `seq` goScan depth nextPending confirmed rest
                | otherwise ->
                    goScan 0 0 confirmed rest

-- | LF 正規化済みテキストを行単位で実本文へ変換する。
-- 元テキストと 1 対 1 の行数を保ち、Frontmatter・HTML コメントのみ行・フェンス記号行・参照リンク定義行・
-- 水平線・@[TOC]@・テーブル区切り行などは @Nothing@ として原稿用紙行数・文字数から除外する。
extractNetProseLines :: DocumentFormat -> Text -> [Maybe Text]
extractNetProseLines FormatPlainText normalized =
    map Just (Txt.splitOn "\n" (stripRubyText True normalized))
extractNetProseLines FormatMarkdown normalized =
    let rawLines :: [Text]
        rawLines = Txt.splitOn "\n" normalized

        (fmNothingPrefix, bodyLines) = case splitLeadingFrontmatter rawLines of
            Just (fmLines, rest) -> (replicate (length fmLines) Nothing, rest)
            Nothing              -> ([], rawLines)

        indexedBodyLines :: [(Int, Text)]
        indexedBodyLines = zip [1 :: Int ..] bodyLines

        lastCloseCommentLine :: Int
        lastCloseCommentLine =
            List.foldl' (\ best (ln, l) -> if "-->" `Txt.isInfixOf` l then ln else best) 0 indexedBodyLines
    in  fmNothingPrefix <> scanNetProseLines lastCloseCommentLine Nothing False False indexedBodyLines

scanNetProseLines :: Int -> Maybe FenceState -> Bool -> Bool -> [(Int, Text)] -> [Maybe Text]
scanNetProseLines _ _ _ _ [] = []
scanNetProseLines lastCloseLn mFence inComment inTable ((ln, line) : rest)
    | Just fence <- mFence =
        if isClosingFence fence line
            then Nothing : scanNetProseLines lastCloseLn Nothing False False rest
            else Just line : scanNetProseLines lastCloseLn (Just fence) False False rest
    | inComment =
        let (_, closePart) = Txt.breakOn "-->" line
        in  if Txt.null closePart
                then Nothing : scanNetProseLines lastCloseLn Nothing True False rest
                else
                    let afterClose :: Text
                        afterClose = Txt.drop 3 closePart
                    in  if Txt.null (Txt.strip afterClose)
                            then Nothing : scanNetProseLines lastCloseLn Nothing False False rest
                            else
                                let (stillCmt, cleaned) = stripInlineHtmlComments (ln < lastCloseLn) afterClose
                                in  Just (stripMarkdownLineContent False cleaned) : scanNetProseLines lastCloseLn Nothing stillCmt False rest
    | Just newFence <- parseOpeningFence line =
        Nothing : scanNetProseLines lastCloseLn (Just newFence) False False rest
    | isHtmlCommentOnlyLine line =
        let afterOpen :: Text
            afterOpen = Txt.drop 4 (Txt.stripStart line)
            (_, closePart) = Txt.breakOn "-->" afterOpen
        in  if Txt.null closePart
                then
                    -- 末尾まで --> が存在しない未閉鎖コメントは Client.Markdown と同様に通常本文として扱う
                    if ln < lastCloseLn
                        then Nothing : scanNetProseLines lastCloseLn Nothing True False rest
                        else Just (stripMarkdownLineContent False line) : scanNetProseLines lastCloseLn Nothing False False rest
                else
                    let afterClose :: Text
                        afterClose = Txt.drop 3 closePart
                    in  if Txt.null (Txt.strip afterClose)
                            then Nothing : scanNetProseLines lastCloseLn Nothing False False rest
                            else
                                let (stillCmt, cleaned) = stripInlineHtmlComments (ln < lastCloseLn) afterClose
                                in  Just (stripMarkdownLineContent False cleaned) : scanNetProseLines lastCloseLn Nothing stillCmt False rest
    | Txt.null (Txt.strip line) =
        Just "" : scanNetProseLines lastCloseLn Nothing False False rest
    | isTocLine line || isThematicBreak line || isRefLinkDefLine line =
        Nothing : scanNetProseLines lastCloseLn Nothing False False rest
    | isTableDelimiterLine line =
        Nothing : scanNetProseLines lastCloseLn Nothing False True rest
    | isTableHeaderStart line (map snd rest) =
        let (stillCmt, cleaned) = stripInlineHtmlComments (ln < lastCloseLn) line
        in  Just (stripMarkdownLineContent True cleaned) : scanNetProseLines lastCloseLn Nothing stillCmt True rest
    | inTable && Txt.any (== '|') line =
        let (stillCmt, cleaned) = stripInlineHtmlComments (ln < lastCloseLn) line
        in  Just (stripMarkdownLineContent True cleaned) : scanNetProseLines lastCloseLn Nothing stillCmt True rest
    | otherwise =
        let (stillCmt, cleaned) = stripInlineHtmlComments (ln < lastCloseLn) line
        in  case parseCalloutHeaderOnly cleaned of
                Just (Just customTitle) ->
                    Just (stripMarkdownInlineForProse customTitle) : scanNetProseLines lastCloseLn Nothing stillCmt False rest
                Just Nothing ->
                    Nothing : scanNetProseLines lastCloseLn Nothing stillCmt False rest
                Nothing ->
                    Just (stripMarkdownLineContent False cleaned) : scanNetProseLines lastCloseLn Nothing stillCmt False rest

isHtmlCommentOnlyLine :: Text -> Bool
isHtmlCommentOnlyLine l = Txt.isPrefixOf "<!--" (Txt.stripStart l)

stripInlineHtmlComments :: Bool -> Text -> (Bool, Text)
stripInlineHtmlComments hasLaterClose = goCmt []
  where
    goCmt :: [Text] -> Text -> (Bool, Text)
    goCmt acc remTxt
        | Txt.null remTxt = (False, Txt.concat (reverse acc))
        | otherwise =
            let (beforeCmt, cmtRest) = Txt.breakOn "<!--" remTxt
            in  if Txt.null cmtRest
                    then (False, Txt.concat (reverse (beforeCmt : acc)))
                    else if hasUnclosedBacktick beforeCmt
                        then (False, Txt.concat (reverse (remTxt : acc)))
                        else
                            let afterOpen :: Text
                                afterOpen = Txt.drop 4 cmtRest
                                (_, closeRest) = Txt.breakOn "-->" afterOpen
                            in  if Txt.null closeRest
                                    then
                                        if hasLaterClose
                                            then (True, Txt.concat (reverse (beforeCmt : acc)))
                                            else goCmt ("<!--" : beforeCmt : acc) afterOpen
                                    else goCmt (beforeCmt : acc) (Txt.drop 3 closeRest)

isTocLine :: Text -> Bool
isTocLine l =
    let u :: Text
        u = Txt.toUpper (Txt.strip l)
    in  u == "[TOC]" || u == "[[_TOC_]]"

isRefLinkDefLine :: Text -> Bool
isRefLinkDefLine l =
    let trimmed :: Text
        trimmed = stripUpTo3Spaces l
    in  case Txt.stripPrefix "[" trimmed of
            Nothing -> False
            Just afterOpen
                | Txt.isPrefixOf "^" afterOpen -> False
                | otherwise ->
                    let (lbl, rest) = Txt.break (\ c -> c == ']' || c == '[' || c == '\n') (Txt.take 256 afterOpen)
                    in  not (Txt.null (Txt.strip lbl)) && Txt.isPrefixOf "]:" rest

isTableDelimiterLine :: Text -> Bool
isTableDelimiterLine l =
    let s :: Text
        s = Txt.strip l
    in  Txt.any (== '-') s
            && Txt.any (== '|') s
            && Txt.all (\ c -> c == '|' || c == '-' || c == ':' || c == ' ' || c == '\t') s

isTableHeaderStart :: Text -> [Text] -> Bool
isTableHeaderStart l (nextL : _) =
    Txt.any (== '|') l && isTableDelimiterLine nextL
isTableHeaderStart _ [] = False

parseCalloutHeaderOnly :: Text -> Maybe (Maybe Text)
parseCalloutHeaderOnly l =
    let stripped :: Text
        stripped = stripBlockquotePrefixes l
    in  if stripped == l
            then Nothing
            else case Txt.stripPrefix "[!" (Txt.strip stripped) of
                Nothing -> Nothing
                Just afterBang ->
                    let (kindRaw, rest) = Txt.break (== ']') afterBang
                    in  case Txt.stripPrefix "]" rest of
                            Just afterClose
                                | Txt.toUpper kindRaw `elem` (["NOTE", "TIP", "IMPORTANT", "WARNING", "CAUTION"] :: [Text]) ->
                                    let custom :: Text
                                        custom = Txt.strip afterClose
                                    in  Just (if Txt.null custom then Nothing else Just custom)
                            _ -> Nothing

stripMarkdownLineContent :: Bool -> Text -> Text
stripMarkdownLineContent isTableRow rawLine =
    let withoutQuote :: Text
        withoutQuote = stripBlockquotePrefixes rawLine

        withoutBlockPrefix :: Text
        withoutBlockPrefix =
            stripListPrefix (stripHeadingPrefix withoutQuote)

        withoutTablePipes :: Text
        withoutTablePipes =
            if isTableRow
                then stripTableRowPipes withoutBlockPrefix
                else withoutBlockPrefix
    in  stripMarkdownInlineForProse withoutTablePipes

stripBlockquotePrefixes :: Text -> Text
stripBlockquotePrefixes t =
    let s :: Text
        s = stripUpTo3Spaces t
    in  case Txt.stripPrefix ">" s of
            Just rest ->
                let afterSp :: Text
                    afterSp = fromMaybe rest (Txt.stripPrefix " " rest)
                in  stripBlockquotePrefixes afterSp
            Nothing -> t

stripHeadingPrefix :: Text -> Text
stripHeadingPrefix t =
    let s :: Text
        s = stripUpTo3Spaces t
        (hashes, afterHashes) = Txt.span (== '#') s
        hLen :: Int
        hLen = Txt.length hashes
    in  if hLen >= 1 && hLen <= 6
            then case Txt.uncons afterHashes of
                Nothing -> ""
                Just (c, _) | c == ' ' || c == '\t' ->
                    let trimmedBody :: Text
                        trimmedBody = Txt.dropWhile (\ x -> x == ' ' || x == '\t') afterHashes
                    in  stripClosingAtxHashes trimmedBody
                _ -> t
            else t
  where
    stripClosingAtxHashes :: Text -> Text
    stripClosingAtxHashes txt =
        let noEndSp :: Text
            noEndSp = Txt.dropWhileEnd (\ x -> x == ' ' || x == '\t') txt
            noHashes :: Text
            noHashes = Txt.dropWhileEnd (== '#') noEndSp
        in  if Txt.length noHashes == Txt.length noEndSp
                then txt
                else if Txt.null noHashes
                    then ""
                    else case Txt.unsnoc noHashes of
                        Just (_, prevC) | prevC == ' ' || prevC == '\t' ->
                            Txt.dropWhileEnd (\ x -> x == ' ' || x == '\t') noHashes
                        _ -> txt

stripListPrefix :: Text -> Text
stripListPrefix t =
    let s :: Text
        s = Txt.dropWhile (\ c -> c == ' ' || c == '\t') t
    in  case stripBullet s of
            Just afterMarker -> stripTaskMarker afterMarker
            Nothing          -> maybe t stripTaskMarker (stripOrdered s)
  where
    stripBullet :: Text -> Maybe Text
    stripBullet txt = case Txt.uncons txt of
        Just (c, rest) | c == '-' || c == '*' || c == '+' ->
            case Txt.uncons rest of
                Just (sp, afterSp) | sp == ' ' || sp == '\t' ->
                    Just (Txt.dropWhile (\ x -> x == ' ' || x == '\t') afterSp)
                _ -> Nothing
        _ -> Nothing

    stripOrdered :: Text -> Maybe Text
    stripOrdered txt =
        let (digits, afterDigits) = Txt.span Char.isDigit txt
            dLen :: Int
            dLen = Txt.length digits
        in  if dLen >= 1 && dLen <= 9
                then case Txt.uncons afterDigits of
                    Just (delim, rest) | delim == '.' || delim == ')' ->
                        case Txt.uncons rest of
                            Just (sp, afterSp) | sp == ' ' || sp == '\t' ->
                                Just (Txt.dropWhile (\ x -> x == ' ' || x == '\t') afterSp)
                            _ -> Nothing
                    _ -> Nothing
                else Nothing

    stripTaskMarker :: Text -> Text
    stripTaskMarker txt
        | Just rest <- Txt.stripPrefix "[ ]" txt = dropLeadingTaskSpace rest
        | Just rest <- Txt.stripPrefix "[x]" txt = dropLeadingTaskSpace rest
        | Just rest <- Txt.stripPrefix "[X]" txt = dropLeadingTaskSpace rest
        | otherwise                              = txt

    dropLeadingTaskSpace :: Text -> Text
    dropLeadingTaskSpace rest = case Txt.uncons rest of
        Nothing -> ""
        Just (sp, afterSp) | sp == ' ' || sp == '\t' ->
            Txt.dropWhile (\ x -> x == ' ' || x == '\t') afterSp
        _ -> rest

stripTableRowPipes :: Text -> Text
stripTableRowPipes row =
    let trimmed :: Text
        trimmed = Txt.dropWhile (\ c -> c == ' ' || c == '\t') row
        noLead :: Text
        noLead = fromMaybe trimmed (Txt.stripPrefix "|" trimmed)
        noTrail :: Text
        noTrail =
            let endTrim :: Text
                endTrim = Txt.dropWhileEnd (\ c -> c == ' ' || c == '\t') noLead
            in  fromMaybe endTrim (Txt.stripSuffix "|" endTrim)
    in  goRow (countBacktickRuns noTrail) [] noTrail
  where
    goRow :: BacktickRuns -> [Text] -> Text -> Text
    goRow !runs acc remTxt
        | Txt.null remTxt = Txt.concat (reverse acc)
        | otherwise = case Txt.uncons remTxt of
            Nothing -> Txt.concat (reverse acc)
            Just ('\\', rest) -> case Txt.uncons rest of
                Just ('|', afterPipe) -> goRow runs ("|" : acc) afterPipe
                Just ('`', afterBt)   -> goRow (consumeEscapedBacktick rest runs) ("\\`" : acc) afterBt
                Just (c, afterC)      -> goRow runs (Txt.pack ['\\', c] : acc) afterC
                Nothing               -> Txt.concat (reverse ("\\" : acc))
            Just ('`', _) ->
                let (ticks, afterTicks) = Txt.span (== '`') remTxt
                    tLen :: Int
                    tLen = Txt.length ticks
                    runsAfterOpen :: BacktickRuns
                    runsAfterOpen = consumeBacktickRun tLen runs
                in  case matchExactBacktickSpan tLen runsAfterOpen afterTicks of
                        Just (inner, afterCode, nextRuns) ->
                            goRow nextRuns ((ticks <> inner <> ticks) : acc) afterCode
                        Nothing ->
                            goRow runsAfterOpen (ticks : acc) afterTicks
            Just ('|', rest) ->
                goRow runs (" " : acc) rest
            Just (c, rest) ->
                let (plain, more) = Txt.break (\ x -> x == '\\' || x == '`' || x == '|') rest
                in  goRow runs (Txt.cons c plain : acc) more

flushProsePending :: [Text] -> [Text] -> [Text]
flushProsePending [] acc         = acc
flushProsePending pendingRev acc = stripRubyText True (Txt.concat (reverse pendingRev)) : acc

decrementBacktickSpan :: Text -> Text -> BacktickRuns -> BacktickRuns
decrementBacktickSpan before after runs
    | IntMap.null runs = runs
    | otherwise =
        let bytes :: Int
            bytes = max 0 (TxtForeign.lengthWord8 before - TxtForeign.lengthWord8 after)
        in  decrementBacktickRuns (TxtForeign.takeWord8 (fromIntegral bytes) before) runs

-- インライン Markdown 記法（強調・取消線・リンク URL・画像 URL・Wiki リンク・脚注参照・裸 URL・
-- オートリンク・インラインコードのバッククォート）およびルビ／傍点記法を除去し、実本文のみ残す。
-- インラインコード内部の文字はそのまま保護し、ルビ除去の対象外とする。
stripMarkdownInlineForProse :: Text -> Text
stripMarkdownInlineForProse fullSeg = go (countBacktickRuns fullSeg) False [] [] fullSeg
  where
    isAsciiAlphaNumChar :: Char -> Bool
    isAsciiAlphaNumChar c = Char.isAscii c && Char.isAlphaNum c

    lastChunkAsciiAlnum :: Char -> Text -> Bool
    lastChunkAsciiAlnum ch plain = case Txt.unsnoc plain of
        Just (_, lastCh) -> isAsciiAlphaNumChar lastCh
        Nothing          -> isAsciiAlphaNumChar ch

    handlePairedDelim :: Text -> BacktickRuns -> [Text] -> [Text] -> Text -> Text
    handlePairedDelim delim runs pendingRev acc afterOpen =
        case findPairedDelim delim afterOpen of
            Just (inner, afterClose) ->
                let acc1 :: [Text]
                    acc1 = flushProsePending pendingRev acc
                in  go (decrementBacktickRuns inner runs) False [] (stripMarkdownInlineForProse inner : acc1) afterClose
            Nothing ->
                go runs False (delim : pendingRev) acc afterOpen

    go :: BacktickRuns -> Bool -> [Text] -> [Text] -> Text -> Text
    go !_ _ pendingRev acc remTxt
        | Txt.null remTxt = Txt.concat (reverse (flushProsePending pendingRev acc))
    go !runs prevAsciiAlnum pendingRev acc remTxt = case Txt.uncons remTxt of
        Nothing -> Txt.concat (reverse (flushProsePending pendingRev acc))
        Just ('\\', afterSlash) ->
            case Txt.uncons afterSlash of
                Just (escCh, afterEsc)
                    | Char.isAscii escCh && (Char.isPunctuation escCh || Char.isSymbol escCh) ->
                        let nextRuns :: BacktickRuns
                            nextRuns = if escCh == '`' then consumeEscapedBacktick afterSlash runs else runs
                        in  go nextRuns False (Txt.singleton escCh : pendingRev) acc afterEsc
                    | escCh == '｜' || escCh == '《' || escCh == '》' ->
                        go runs False (Txt.singleton escCh : pendingRev) acc afterEsc
                _ ->
                    go runs False ("\\" : pendingRev) acc afterSlash
        Just ('`', _) ->
            let (ticks, afterTicks) = Txt.span (== '`') remTxt
                tLen :: Int
                tLen = Txt.length ticks
                runsAfterOpen :: BacktickRuns
                runsAfterOpen = consumeBacktickRun tLen runs
            in  case matchExactBacktickSpan tLen runsAfterOpen afterTicks of
                    Just (codeInner, afterCode, nextRuns) ->
                        let acc1 :: [Text]
                            acc1 = flushProsePending pendingRev acc
                        in  go nextRuns False [] (codeInner : acc1) afterCode
                    Nothing ->
                        go runsAfterOpen False (ticks : pendingRev) acc afterTicks
        Just ('!', afterBang)
            | Txt.isPrefixOf "[" afterBang ->
                case parseMarkdownLinkOrRef (Txt.drop 1 afterBang) of
                    Just (altTxt, afterImg) ->
                        let acc1 :: [Text]
                            acc1 = flushProsePending pendingRev acc
                        in  go (decrementBacktickSpan remTxt afterImg runs) False [] (stripMarkdownInlineForProse altTxt : acc1) afterImg
                    Nothing ->
                        go runs False ("!" : pendingRev) acc afterBang
            | otherwise ->
                go runs False ("!" : pendingRev) acc afterBang
        Just ('[', _)
            | Txt.isPrefixOf "[[" remTxt ->
                case parseWikiLinkAt remTxt of
                    Just (wl, afterWl) ->
                        let label :: Text
                            label = fromMaybe wl.wikiTargetTitle wl.wikiDisplayLabel
                            acc1 :: [Text]
                            acc1 = flushProsePending pendingRev acc
                        in  go (decrementBacktickSpan remTxt afterWl runs) False [] (stripRubyText True label : acc1) afterWl
                    Nothing ->
                        go runs False ("[[" : pendingRev) acc (Txt.drop 2 remTxt)
            | Txt.isPrefixOf "[^" remTxt ->
                case parseFootnoteRefSpan remTxt of
                    Just afterFn -> go (decrementBacktickSpan remTxt afterFn runs) False pendingRev acc afterFn
                    Nothing      -> go runs False ("[^" : pendingRev) acc (Txt.drop 2 remTxt)
            | otherwise ->
                case parseMarkdownLinkOrRef (Txt.drop 1 remTxt) of
                    Just (lblTxt, afterLink) ->
                        let acc1 :: [Text]
                            acc1 = flushProsePending pendingRev acc
                        in  go (decrementBacktickSpan remTxt afterLink runs) False [] (stripMarkdownInlineForProse lblTxt : acc1) afterLink
                    Nothing ->
                        go runs False ("[" : pendingRev) acc (Txt.drop 1 remTxt)
        Just ('<', afterLt) ->
            case parseAutolinkSpan afterLt of
                Just afterGt -> go (decrementBacktickSpan remTxt afterGt runs) False pendingRev acc afterGt
                Nothing      -> go runs False ("<" : pendingRev) acc afterLt
        Just ('h', _)
            | not prevAsciiAlnum && (Txt.isPrefixOf "https://" remTxt || Txt.isPrefixOf "http://" remTxt) ->
                let (urlPart, afterUrl) = Txt.break isBareUrlStop remTxt
                in  go (decrementBacktickRuns urlPart runs) False pendingRev acc afterUrl
        Just ('*', _)
            | Txt.isPrefixOf "**" remTxt -> handlePairedDelim "**" runs pendingRev acc (Txt.drop 2 remTxt)
            | otherwise                  -> handlePairedDelim "*"  runs pendingRev acc (Txt.drop 1 remTxt)
        Just ('~', _)
            | Txt.isPrefixOf "~~" remTxt -> handlePairedDelim "~~" runs pendingRev acc (Txt.drop 2 remTxt)
            | otherwise                  -> go runs False ("~" : pendingRev) acc (Txt.drop 1 remTxt)
        Just ('_', _)
            | Txt.isPrefixOf "__" remTxt -> handlePairedDelim "__" runs pendingRev acc (Txt.drop 2 remTxt)
            | otherwise                  -> go runs False ("_" : pendingRev) acc (Txt.drop 1 remTxt)
        Just (ch, rest) ->
            let (plain, more) = Txt.break isProseInlineSpecial rest
            in  go runs (lastChunkAsciiAlnum ch plain) (Txt.cons ch plain : pendingRev) acc more

isProseInlineSpecial :: Char -> Bool
isProseInlineSpecial c =
    c == '\\' || c == '`' || c == '!' || c == '[' || c == '<' || c == 'h' || c == '*' || c == '~' || c == '_'

isBareUrlStop :: Char -> Bool
isBareUrlStop c =
    Char.isSpace c
        || c == '<' || c == '>' || c == '"' || c == '\'' || c == ')' || c == ']'
        || c == '」' || c == '』' || c == '）' || c == '】' || c == '、' || c == '。'

parseFootnoteRefSpan :: Text -> Maybe Text
parseFootnoteRefSpan raw = case Txt.stripPrefix "[^" raw of
    Nothing -> Nothing
    Just afterOpen ->
        let (lbl, rest) = Txt.break (\ c -> c == ']' || c == '[' || Char.isSpace c || Char.isControl c) (Txt.take 65 afterOpen)
        in  if Txt.length lbl >= 1 && Txt.length lbl <= 64 && Txt.isPrefixOf "]" rest
                then Just (Txt.drop (Txt.length lbl + 1) afterOpen)
                else Nothing

parseAutolinkSpan :: Text -> Maybe Text
parseAutolinkSpan afterLt =
    let (inside, rest) = Txt.break (\ c -> c == '>' || Char.isSpace c || c == '<') (Txt.take 512 afterLt)
        lower :: Text
        lower = Txt.toLower inside
    in  if (Txt.isPrefixOf "https://" lower || Txt.isPrefixOf "http://" lower || Txt.isPrefixOf "mailto:" lower)
            && Txt.isPrefixOf ">" rest
            then Just (Txt.drop (Txt.length inside + 1) afterLt)
            else Nothing

parseMarkdownLinkOrRef :: Text -> Maybe (Text, Text)
parseMarkdownLinkOrRef afterOpenBracket = do
    (lbl, afterClose) <- splitBalancedLbl afterOpenBracket
    case Txt.uncons afterClose of
        Just ('(', afterParen) -> do
            afterDest <- skipLinkParens afterParen
            Just (lbl, afterDest)
        Just ('[', afterRefOpen) -> do
            (_, afterRefClose) <- splitBalancedLbl afterRefOpen
            Just (lbl, afterRefClose)
        _ -> Nothing
  where
    splitBalancedLbl :: Text -> Maybe (Text, Text)
    splitBalancedLbl = goLbl (0 :: Int) (0 :: Int) []
      where
        goLbl :: Int -> Int -> [Char] -> Text -> Maybe (Text, Text)
        goLbl !depth !n acc remTxt
            | n > 512 = Nothing
            | otherwise = case Txt.uncons remTxt of
                Nothing -> Nothing
                Just ('\\', r1) -> case Txt.uncons r1 of
                    Just (c, r2) -> goLbl depth (n + 2) (c : '\\' : acc) r2
                    Nothing      -> Nothing
                Just ('[', r1) -> goLbl (depth + 1) (n + 1) ('[' : acc) r1
                Just (']', r1)
                    | depth == 0 -> Just (Txt.pack (reverse acc), r1)
                    | otherwise  -> goLbl (depth - 1) (n + 1) (']' : acc) r1
                Just (c, r1) -> goLbl depth (n + 1) (c : acc) r1

    skipLinkParens :: Text -> Maybe Text
    skipLinkParens = goP (0 :: Int) (0 :: Int)
      where
        goP :: Int -> Int -> Text -> Maybe Text
        goP !depth !n remTxt
            | n > 1024 = Nothing
            | otherwise = case Txt.uncons remTxt of
                Nothing -> Nothing
                Just ('\\', r1) -> case Txt.uncons r1 of
                    Just (_, r2) -> goP depth (n + 2) r2
                    Nothing      -> Nothing
                Just ('(', r1) -> goP (depth + 1) (n + 1) r1
                Just (')', r1)
                    | depth == 0 -> Just r1
                    | otherwise  -> goP (depth - 1) (n + 1) r1
                Just (_, r1) -> goP depth (n + 1) r1

findPairedDelim :: Text -> Text -> Maybe (Text, Text)
findPairedDelim delim afterOpen =
    let (inside, rest) = Txt.breakOn delim (Txt.take 512 afterOpen)
    in  if not (Txt.null inside) && not (Txt.null rest) && not (Txt.isPrefixOf " " inside) && not (Txt.isSuffixOf " " inside)
            then Just (inside, Txt.drop (Txt.length delim) (Txt.drop (Txt.length inside) afterOpen))
            else Nothing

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

-- | CodeMirror の @[[文書タイトル]]@ 補完ポップアップへ同期する候補文書情報 (M67 Phase 3)。
data DocLinkCandidate = DocLinkCandidate
    { docId  :: !Text
      -- ^ 文書 ID
    , title  :: !Text
      -- ^ 文書タイトル
    , folder :: !(Maybe Text)
      -- ^ フォルダパス (ルート文書は 'Nothing')
    } deriving (Eq)

-- | 文書ごとに保持する折りたたみ行範囲ペアの最大件数 (M85 P-STATE-04)。
maxFoldedRangesCount :: Int
maxFoldedRangesCount = 256

-- | IndexedDB (@doc_cursor_positions@) および CodeMirror 6 ↔ Wasm イベントに保持する
-- 端末ローカル専用の拡張カーソル・プレビュースクロール・コード折りたたみ状態 (M85 P-STATE-01 / P-STATE-04)。
-- サーバ同期 DTO ('TamaTsuzura.Common.Preferences.SyncedCursorPosition') は変更せず、
-- 空・未設定フィールドは JSON 出力から省略して既存レコードとの後方互換性を保つ。
data LocalCursorContinuity = LocalCursorContinuity
    { selectionAnchor   :: !(Maybe Int)
      -- ^ 選択範囲のアンカー側 UTF-16 オフセット ('Nothing' または @cursorOffset@ と同値なら単一キャレット)
    , topVisibleLine    :: !(Maybe Double)
      -- ^ エディタ可視領域上端の 1 始まり小数行番号 (折り返し・画面幅変化を跨ぐ読書位置復元用)
    , previewScrollTop  :: !(Maybe Int)
      -- ^ 横書きプレビューペインの縦スクロール位置 (px, 0 以上)
    , previewScrollLeft :: !(Maybe Int)
      -- ^ 縦書き (@vertical-rl@) プレビューペインの横スクロール位置 (px, 負値座標対応)
    , previewSourceLine :: !(Maybe Double)
      -- ^ プレビューペイン可視領域先頭に対応する 1 始まり小数ソース行番号 (@[data-source-line]@ フォールバック用)
    , foldedRanges      :: ![(Int, Int)]
      -- ^ Markdown エディタで折りたたみ中の @(startLine, endLine)@ 1 始まり行番号ペア一覧 (最大 'maxFoldedRangesCount' 件)
    } deriving (Eq)

-- | 拡張フィールドを一切持たない空の 'LocalCursorContinuity'。
emptyLocalCursorContinuity :: LocalCursorContinuity
emptyLocalCursorContinuity = LocalCursorContinuity
    { selectionAnchor   = Nothing
    , topVisibleLine    = Nothing
    , previewScrollTop  = Nothing
    , previewScrollLeft = Nothing
    , previewSourceLine = Nothing
    , foldedRanges      = []
    }

-- | 'LocalCursorContinuity' の各数値・折りたたみ範囲を安全な境界へ正規化する。
sanitizeLocalCursorContinuity :: LocalCursorContinuity -> LocalCursorContinuity
sanitizeLocalCursorContinuity cont = LocalCursorContinuity
    { selectionAnchor   = fmap (min 100000000 . max 0) cont.selectionAnchor
    , topVisibleLine    = cont.topVisibleLine >>= sanitizeLineFloat
    , previewScrollTop  = fmap (min 100000000 . max 0) cont.previewScrollTop
    , previewScrollLeft = fmap (min 100000000 . max (-100000000)) cont.previewScrollLeft
    , previewSourceLine = cont.previewSourceLine >>= sanitizeLineFloat
    , foldedRanges      = sanitizeFoldPairs cont.foldedRanges
    }
  where
    sanitizeLineFloat :: Double -> Maybe Double
    sanitizeLineFloat d
        | isNaN d || isInfinite d || d < 1.0 = Nothing
        | otherwise                          = Just (min 1.0e7 d)

    sanitizeFoldPairs :: [(Int, Int)] -> [(Int, Int)]
    sanitizeFoldPairs = take maxFoldedRangesCount . dedupStarts IntSet.empty
      where
        dedupStarts :: IntSet.IntSet -> [(Int, Int)] -> [(Int, Int)]
        dedupStarts _    []              = []
        dedupStarts seen ((s, e) : rest)
            | s < 1 || s > 10000000 || e <= s || e > 10000000 || IntSet.member s seen =
                dedupStarts seen rest
            | otherwise =
                (s, e) : dedupStarts (IntSet.insert s seen) rest

-- | 'LocalCursorContinuity' の非空フィールドのみを JSON キー・バリュー対として出力する。
-- 単一キャレット (@selectionAnchor == Just headOffset@) や未設定項目はキー自体を省略し、
-- 旧形式の @doc_cursor_positions@ JSON と完全互換に保つ。
localCursorContinuityJsonPairs :: KeyValue e kv => Int -> LocalCursorContinuity -> [kv]
localCursorContinuityJsonPairs headOffset rawCont =
    let cont :: LocalCursorContinuity
        cont = sanitizeLocalCursorContinuity rawCont
    in  concat
            [ case cont.selectionAnchor of
                Just anc | anc /= max 0 headOffset -> ["selectionAnchor" Aeson..= anc]
                _                                  -> []
            , maybe [] (\ ln -> ["topVisibleLine"    Aeson..= ln]) cont.topVisibleLine
            , maybe [] (\ pt -> ["previewScrollTop"  Aeson..= pt]) cont.previewScrollTop
            , maybe [] (\ pl -> ["previewScrollLeft" Aeson..= pl]) cont.previewScrollLeft
            , maybe [] (\ ps -> ["previewSourceLine" Aeson..= ps]) cont.previewSourceLine
            , [ "foldedRanges" Aeson..= map (\ (s, e) -> [s, e]) cont.foldedRanges
              | not (null cont.foldedRanges)
              ]
            ]

-- | JSON オブジェクトから 'LocalCursorContinuity' の任意フィールド群を安全に読み取る (破損要素は個別無視)。
parseLocalCursorContinuityObject :: Aeson.Object -> Parser LocalCursorContinuity
parseLocalCursorContinuityObject obj = do
    mAnc   <- parseOptNonNegInt "selectionAnchor"
    mTopLn <- parseOptLineFloat "topVisibleLine"
    mPTop  <- parseOptNonNegInt "previewScrollTop"
    mPLeft <- parseOptSignedInt "previewScrollLeft"
    mPLine <- parseOptLineFloat "previewSourceLine"
    mFolds <- obj Aeson..:? "foldedRanges" :: Parser (Maybe [Aeson.Value])
    let parsedFolds :: [(Int, Int)]
        parsedFolds = maybe [] (mapMaybe decodeFoldPair) mFolds
    pure $ sanitizeLocalCursorContinuity LocalCursorContinuity
        { selectionAnchor   = mAnc
        , topVisibleLine    = mTopLn
        , previewScrollTop  = mPTop
        , previewScrollLeft = mPLeft
        , previewSourceLine = mPLine
        , foldedRanges      = parsedFolds
        }
  where
    parseOptNonNegInt :: Aeson.Key -> Parser (Maybe Int)
    parseOptNonNegInt key = do
        mVal <- obj Aeson..:? key
        pure $ case mVal of
            Just val -> case Aeson.fromJSON val of
                Aeson.Success (d :: Double)
                    | isNaN d || isInfinite d -> Nothing
                    | d <= 0                  -> Just 0
                    | d >= 1.0e8              -> Just 100000000
                    | otherwise               -> Just (round d)
                Aeson.Error _ -> Nothing
            Nothing -> Nothing

    parseOptSignedInt :: Aeson.Key -> Parser (Maybe Int)
    parseOptSignedInt key = do
        mVal <- obj Aeson..:? key
        pure $ case mVal of
            Just val -> case Aeson.fromJSON val of
                Aeson.Success (d :: Double)
                    | isNaN d || isInfinite d -> Nothing
                    | d <= -1.0e8             -> Just (-100000000)
                    | d >= 1.0e8              -> Just 100000000
                    | otherwise               -> Just (round d)
                Aeson.Error _ -> Nothing
            Nothing -> Nothing

    parseOptLineFloat :: Aeson.Key -> Parser (Maybe Double)
    parseOptLineFloat key = do
        mVal <- obj Aeson..:? key
        pure $ case mVal of
            Just val -> case Aeson.fromJSON val of
                Aeson.Success (d :: Double)
                    | isNaN d || isInfinite d || d < 1.0 -> Nothing
                    | otherwise                          -> Just (min 1.0e7 d)
                Aeson.Error _ -> Nothing
            Nothing -> Nothing

    decodeFoldPair :: Aeson.Value -> Maybe (Int, Int)
    decodeFoldPair val = case parseMaybe parseJSON val :: Maybe [Double] of
        Just (s : e : _)
            | not (isNaN s || isInfinite s || isNaN e || isInfinite e) ->
                Just (truncate s, truncate e)
        _ -> Nothing

-- | CodeMirror 6 へ文書状態を一括同期するためのペイロード。
data EditorSyncPayload = EditorSyncPayload
    { docId                    :: !Text
      -- ^ 開いている文書 ID (切替時に CodeMirror の Undo 履歴をリセットするためのキー)
    , version                  :: !Int
      -- ^ 外部からの本文置換 (拡張適用・再読込等) を識別するための単調増加バージョン番号
    , body                     :: !Text
      -- ^ 同期する文書本文
    , format                   :: !DocumentFormat
      -- ^ シンタックスハイライト切替用のフォーマット種別
    , readOnly                 :: !Bool
      -- ^ 読み取り専用フラグ (ゴミ箱内文書閲覧時は 'True')
    , placeholder              :: !Text
      -- ^ 本文が空のときに表示するプレースホルダー文言
    , resetHistory             :: !Bool
      -- ^ 同一文書であっても EditorState ごと再構築して Undo/Redo 履歴を破棄するか
    , selection                :: !(Maybe (Int, Int))
      -- ^ 同期後に適用する任意の選択範囲 @(anchor, head)@ ('Nothing' の場合は元のカーソル位置を維持)
    , initialCursorOffset      :: !(Maybe Int)
      -- ^ 文書オープン時に復元する保存済みカーソル位置 (UTF-16 オフセット、'selection' 指定時は 'selection' 優先)
    , initialSelectionAnchor   :: !(Maybe Int)
      -- ^ 文書オープン時に復元する保存済み選択アンカー位置 (UTF-16 オフセット、M85 P-STATE-01)
    , initialScrollTop         :: !(Maybe Int)
      -- ^ 文書オープン時に復元する保存済みエディタ内スクロール位置 (px)
    , initialTopVisibleLine    :: !(Maybe Double)
      -- ^ 文書オープン時に優先復元するエディタ可視上端の小数行番号 (M85 P-STATE-01)
    , initialPreviewScrollTop  :: !(Maybe Int)
      -- ^ 文書オープン時に復元する横書きプレビュースクロール位置 (px, M85 P-STATE-01)
    , initialPreviewScrollLeft :: !(Maybe Int)
      -- ^ 文書オープン時に復元する縦書き (@vertical-rl@) プレビュー横スクロール位置 (px, M85 P-STATE-01)
    , initialPreviewSourceLine :: !(Maybe Double)
      -- ^ 文書オープン時に復元するプレビュー先頭ソース行番号 (M85 P-STATE-01)
    , initialFoldedRanges      :: ![(Int, Int)]
      -- ^ 文書オープン時に復元する Markdown コード折りたたみ行ペア一覧 (M85 P-STATE-04)
    , autoFocus                :: !Bool
      -- ^ 文書オープン時にエディタへ自動フォーカスするか (PC 広幅・非タッチ・編集可能時のみ 'True')
    , isPreviewOnlyMode        :: !Bool
      -- ^ 文書同期時点の表示モードがプレビュー専用 ('ModePreview') か ('CmdSyncKeyContext' 到着前の非表示ペイン保護・復元遅延用、M85)
    , resumeHighlight          :: !Bool
      -- ^ メモリ破棄復帰時にカーソル行のフェードアウト強調を実行するか (M85 P-STATE-05)
    , showResumeFocusChip      :: !Bool
      -- ^ メモリ破棄前にエディタフォーカス中だった場合、1 タップ入力再開チップを表示するか (M85 P-STATE-05)
    , resumeChipLabel          :: !Text
      -- ^ 1 タップ入力再開チップの表示ラベル (M85 P-STATE-05)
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

-- | Haskell (Miso) の単一状態機械から JS キーハンドラへ同期する UI 文脈スナップショット (M79 RF-WEB-03)。
-- JS 側での CSS クラス／@data-*@ DOM スクレイピングを完全に廃止する。
data UiKeyContext = UiKeyContext
    { isAuthenticated       :: !Bool
      -- ^ 認証済みワークスペース画面 (@SessionWorkspace@) がアクティブか
    , hasActiveModal        :: !Bool
      -- ^ 任意のモーダルまたは確認ダイアログが表示中か
    , hasBaseModal          :: !Bool
      -- ^ 確認ダイアログを除いた基底モーダル ('ActiveModal' / 未認証・共有設定モーダル) が表示中か (M85 P-STATE-06)
    , hasConfirmDialog      :: !Bool
      -- ^ 最前面の確認ダイアログ ('ConfirmDialog') が表示中か (モーダル上の二段重ね @CloseWatcher@ 識別用、M85 P-STATE-06)
    , hasShortcutsModal     :: !Bool
      -- ^ 統合設定モーダルのショートカットタブが表示中か（確認ダイアログ未表示時）
    , hasCommandPalette     :: !Bool
      -- ^ コマンドパレット／クイックスイッチャーが表示中か（確認ダイアログ未表示時）
    , hasMergeModal         :: !Bool
      -- ^ 3-way マージモーダルの競合解決タブが表示中でショートカット操作可能か
    , hasVisibleEditorShell :: !Bool
      -- ^ 文書選択済みかつエディタシェルが画面上に可視表示されているか
    , isPreviewOnlyMode     :: !Bool
      -- ^ 文書選択済みかつプレビュー専用モード (@ModePreview@) が画面上に可視表示されているか
    , hasSidePanelOpen      :: !Bool
      -- ^ リビジョン履歴サイドパネルが開いているか
    , hasInspectorOpen      :: !Bool
      -- ^ 共通文書インスペクタドロワーが画面上に開いているか (M85 P-STATE-06)
    , hasSearchPanel        :: !Bool
      -- ^ エディタ／プレビュー内検索パネルが開いているか
    , hasActiveMenu         :: !Bool
      -- ^ 統計ポップオーバーまたはオーバーフロー／文書行メニューが開いているか
    , hasDismissibleModal   :: !Bool
      -- ^ Escape で閉じられるモーダルまたは確認ダイアログが表示中か（ビジー抑止中を除く）
    , hasDismissibleToast   :: !Bool
      -- ^ Escape で閉じられるステータス通知トーストが表示中か
    , isZenModeActive       :: !Bool
      -- ^ 集中（Zen）モードが有効かつ解除可能か
    } deriving (Eq)

-- | すべて非アクティブな初期 'UiKeyContext'。
defaultUiKeyContext :: UiKeyContext
defaultUiKeyContext = UiKeyContext
    { isAuthenticated       = False
    , hasActiveModal        = False
    , hasBaseModal          = False
    , hasConfirmDialog      = False
    , hasShortcutsModal     = False
    , hasCommandPalette     = False
    , hasMergeModal         = False
    , hasVisibleEditorShell = False
    , isPreviewOnlyMode     = False
    , hasSidePanelOpen      = False
    , hasInspectorOpen      = False
    , hasSearchPanel        = False
    , hasActiveMenu         = False
    , hasDismissibleModal   = False
    , hasDismissibleToast   = False
    , isZenModeActive       = False
    }

-- | 3-way 競合マージモーダル内で押下された正規化ショートカット種別 (M79 RF-WEB-03)。
data MergeShortcutKey
    = MergeShortcutNext
      -- ^ 次の競合ブロックへ移動 (@n@ / @Alt+ArrowDown@)
    | MergeShortcutPrev
      -- ^ 前の競合ブロックへ移動 (@p@ / @Alt+ArrowUp@)
    | MergeShortcutOurs
      -- ^ ローカル変更を採用 (@1@)
    | MergeShortcutTheirs
      -- ^ サーバ最新を採用 (@2@)
    | MergeShortcutBothOurs
      -- ^ 両方採用・ローカル先 (@3@)
    | MergeShortcutBothTheirs
      -- ^ 両方採用・サーバ先 (@4@)
    | MergeShortcutBase
      -- ^ 共通祖先を採用 (@5@)
    | MergeShortcutCustom
      -- ^ カスタム編集を選択 (@e@)
    deriving (Eq, Ord, Enum, Bounded)

-- | 'MergeShortcutKey' を JS ワイヤ形式の文字列へ変換する。
mergeShortcutKeyToText :: MergeShortcutKey -> Text
mergeShortcutKeyToText MergeShortcutNext       = "next"
mergeShortcutKeyToText MergeShortcutPrev       = "prev"
mergeShortcutKeyToText MergeShortcutOurs       = "ours"
mergeShortcutKeyToText MergeShortcutTheirs     = "theirs"
mergeShortcutKeyToText MergeShortcutBothOurs   = "both-ours"
mergeShortcutKeyToText MergeShortcutBothTheirs = "both-theirs"
mergeShortcutKeyToText MergeShortcutBase       = "base"
mergeShortcutKeyToText MergeShortcutCustom     = "custom"

-- | JS ワイヤ形式の文字列から 'MergeShortcutKey' をデコードする。
mergeShortcutKeyFromText :: Text -> Maybe MergeShortcutKey
mergeShortcutKeyFromText "next"        = Just MergeShortcutNext
mergeShortcutKeyFromText "prev"        = Just MergeShortcutPrev
mergeShortcutKeyFromText "ours"        = Just MergeShortcutOurs
mergeShortcutKeyFromText "theirs"      = Just MergeShortcutTheirs
mergeShortcutKeyFromText "both-ours"   = Just MergeShortcutBothOurs
mergeShortcutKeyFromText "both-theirs" = Just MergeShortcutBothTheirs
mergeShortcutKeyFromText "base"        = Just MergeShortcutBase
mergeShortcutKeyFromText "custom"      = Just MergeShortcutCustom
mergeShortcutKeyFromText _             = Nothing

-- | Escape キーでメニュー／ポップオーバーを閉じた際にフォーカスを復帰させるトリガ要素種別 (M79 RF-WEB-03)。
data MenuFocusTarget
    = FocusStatsTrigger
      -- ^ ステータスバーの執筆統計ポップオーバートリガ (@.tt-stats-trigger-btn@)
    | FocusHeaderOverflowTrigger
      -- ^ モバイルヘッダのオーバーフローメニュートリガ (@#tt-header-menu-trigger@)
    | FocusEditorOverflowTrigger
      -- ^ エディタツールバーのオーバーフローメニュートリガ (@.tt-toolbar-more-btn@)
    | FocusListBottomOverflowTrigger
      -- ^ モバイル一覧下部バーのオーバーフローメニュートリガ (@.tt-list-bottom-menu-btn@)
    | FocusDocRowMenuTrigger !Text
      -- ^ 文書一覧行のアクションメニュートリガ (@#tt-doc-row-menu-trigger-<docId>@)
    deriving (Eq)

-- | 'MenuFocusTarget' の種別名を JS ワイヤ形式の文字列へ変換する。
menuFocusTargetToText :: MenuFocusTarget -> Text
menuFocusTargetToText FocusStatsTrigger              = "stats"
menuFocusTargetToText FocusHeaderOverflowTrigger     = "header"
menuFocusTargetToText FocusEditorOverflowTrigger     = "toolbar"
menuFocusTargetToText FocusListBottomOverflowTrigger = "listBottom"
menuFocusTargetToText FocusDocRowMenuTrigger{}       = "docRow"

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
    | CmdFocusFromModal
      -- ^ モーダル終了後にエディタへフォーカスを復帰する (タッチ端末ではソフトキーボード誤起動防止のため JS 側でも抑止対象) (M70 Phase 1)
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
    | CmdSyncDocLinkCandidates ![DocLinkCandidate]
      -- ^ CodeMirror の @[[文書タイトル]]@ オートコンプリート候補文書一覧を同期する (M67 Phase 3)
    | CmdSetDiagnostics !ResolvedLocale ![ExtensionDiagnostic]
      -- ^ CodeMirror の校正・診断波線デコレート一覧を同期する (M69 Phase 2)
    | CmdSelectUtf16Range !Int !Int !Bool
      -- ^ 指定 UTF-16 オフセット範囲 @[startUtf16, endUtf16)@ を選択してスクロールする (開始, 終了, フォーカスするか)
    | CmdSyncKeyContext !UiKeyContext
      -- ^ Haskell 状態から算出した UI キー文脈スナップショットを JS へ同期する (M79 RF-WEB-03)
    | CmdRestoreMenuTriggerFocus !MenuFocusTarget
      -- ^ Escape で閉じたメニュー／ポップオーバーの起動トリガボタンへフォーカスを戻す (M79 RF-WEB-03)
    deriving (Eq)

instance ToJSON EditorCommand where
    toJSON (CmdSyncDocument payload) = Aeson.object
        [ "type"                     Aeson..= ("syncDocument" :: Text)
        , "docId"                    Aeson..= payload.docId
        , "version"                  Aeson..= payload.version
        , "body"                     Aeson..= payload.body
        , "format"                   Aeson..= toText payload.format
        , "readOnly"                 Aeson..= payload.readOnly
        , "placeholder"              Aeson..= payload.placeholder
        , "resetHistory"             Aeson..= payload.resetHistory
        , "selection"                Aeson..= payload.selection
        , "initialCursorOffset"      Aeson..= payload.initialCursorOffset
        , "initialSelectionAnchor"   Aeson..= payload.initialSelectionAnchor
        , "initialScrollTop"         Aeson..= payload.initialScrollTop
        , "initialTopVisibleLine"    Aeson..= payload.initialTopVisibleLine
        , "initialPreviewScrollTop"  Aeson..= payload.initialPreviewScrollTop
        , "initialPreviewScrollLeft" Aeson..= payload.initialPreviewScrollLeft
        , "initialPreviewSourceLine" Aeson..= payload.initialPreviewSourceLine
        , "initialFoldedRanges"      Aeson..= map (\ (s, e) -> [s, e]) payload.initialFoldedRanges
        , "autoFocus"                Aeson..= payload.autoFocus
        , "isPreviewOnlyMode"        Aeson..= payload.isPreviewOnlyMode
        , "resumeHighlight"          Aeson..= payload.resumeHighlight
        , "showResumeFocusChip"      Aeson..= payload.showResumeFocusChip
        , "resumeChipLabel"          Aeson..= payload.resumeChipLabel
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
    toJSON CmdFocusFromModal = Aeson.object
        [ "type"      Aeson..= ("focus" :: Text)
        , "fromModal" Aeson..= True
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
    toJSON (CmdSyncDocLinkCandidates candidates) = Aeson.object
        [ "type"       Aeson..= ("syncDocLinkCandidates" :: Text)
        , "candidates" Aeson..= map encodeCandidate candidates
        ]
      where
        encodeCandidate :: DocLinkCandidate -> Aeson.Value
        encodeCandidate c = Aeson.object
            [ "id"     Aeson..= c.docId
            , "title"  Aeson..= c.title
            , "folder" Aeson..= c.folder
            ]
    toJSON (CmdSetDiagnostics loc diags) = Aeson.object
        [ "type"        Aeson..= ("setDiagnostics" :: Text)
        , "diagnostics" Aeson..= map encodeDiagnostic diags
        ]
      where
        encodeDiagnostic :: ExtensionDiagnostic -> Aeson.Value
        encodeDiagnostic d = Aeson.object
            [ "ruleId"     Aeson..= d.ruleId
            , "severity"   Aeson..= toText d.severity
            , "startUtf16" Aeson..= d.range.startUtf16
            , "endUtf16"   Aeson..= d.range.endUtf16
            , "message"    Aeson..= resolveLocalizedText loc d.message
            ]
    toJSON (CmdSelectUtf16Range startU16 endU16 shouldFocus) = Aeson.object
        [ "type"       Aeson..= ("selectUtf16Range" :: Text)
        , "startUtf16" Aeson..= startU16
        , "endUtf16"   Aeson..= endU16
        , "focus"      Aeson..= shouldFocus
        ]
    toJSON (CmdSyncKeyContext ctx) = Aeson.object
        [ "type"                  Aeson..= ("syncKeyContext" :: Text)
        , "isAuthenticated"       Aeson..= ctx.isAuthenticated
        , "hasActiveModal"        Aeson..= ctx.hasActiveModal
        , "hasBaseModal"          Aeson..= ctx.hasBaseModal
        , "hasConfirmDialog"      Aeson..= ctx.hasConfirmDialog
        , "hasShortcutsModal"     Aeson..= ctx.hasShortcutsModal
        , "hasCommandPalette"     Aeson..= ctx.hasCommandPalette
        , "hasMergeModal"         Aeson..= ctx.hasMergeModal
        , "hasVisibleEditorShell" Aeson..= ctx.hasVisibleEditorShell
        , "isPreviewOnlyMode"     Aeson..= ctx.isPreviewOnlyMode
        , "hasSidePanelOpen"      Aeson..= ctx.hasSidePanelOpen
        , "hasInspectorOpen"      Aeson..= ctx.hasInspectorOpen
        , "hasSearchPanel"        Aeson..= ctx.hasSearchPanel
        , "hasActiveMenu"         Aeson..= ctx.hasActiveMenu
        , "hasDismissibleModal"   Aeson..= ctx.hasDismissibleModal
        , "hasDismissibleToast"   Aeson..= ctx.hasDismissibleToast
        , "isZenModeActive"       Aeson..= ctx.isZenModeActive
        ]
    toJSON (CmdRestoreMenuTriggerFocus target) = Aeson.object
        ( [ "type"   Aeson..= ("restoreMenuTriggerFocus" :: Text)
          , "target" Aeson..= menuFocusTargetToText target
          ] <> case target of
              FocusDocRowMenuTrigger docId -> [ "docId" Aeson..= docId ]
              _                            -> []
        )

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
    | EvtCursorPositionChanged !Text !Int !Int !LocalCursorContinuity !Bool !(Maybe UTCTime)
      -- ^ 文書ごとのカーソル・選択・スクロール・折りたたみ状態が更新された (文書 ID, UTF-16 カーソルオフセット, スクロール位置 px, ローカル継続情報, 即時フラッシュか, 移動発生 UTC 日時)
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
    | EvtPaletteKeyNav !Text
      -- ^ パレット検索入力欄でのキーボード選択操作 (@"next"@ / @"prev"@ / @"confirm"@)
    | EvtSplitRatioChanged !Int
      -- ^ 分割ペイン幅リサイズハンドルで比率 (%) が確定変更された (20〜80 へクランプ)
    | EvtRunExtensionShortcut !ExtensionId !CommandId
      -- ^ カスタムショートカットから同梱拡張コマンドの実行が要求された (拡張 ID, コマンド ID)
    | EvtShortcutKeyRecorded !Text
      -- ^ キー録音モードで正規化済みキー文字列が記録された
    | EvtShortcutRecordCancelled
      -- ^ キー録音モードが @Escape@ でキャンセルされた
    | EvtShortcutRecordUnsupported !Text
      -- ^ キー録音モードで非サポートキーが押下された (生キー表示文字列)
    | EvtMacroPlaySlotShortcut !MacroSlotId
      -- ^ 保存済みマクロスロットへ直接割り当てたショートカットが押された (M69 Phase 3)
    | EvtBuiltinShortcut !ShortcutId
      -- ^ 統一されたアプリ標準ショートカットイベント (保存・パレット・プレビュー・アウトライン・Zen・マクロ・ヘルプ・新規作成・縦書き等)
    | EvtHardwareKeyboardDetected
      -- ^ 狭幅タッチ端末等で外付け／物理キーボード入力が検出された (M69 Phase 3)
    | EvtMacroRecordingStateChanged !Int !Bool !Int
      -- ^ マクロ録画状態の更新通知 (録画世代 ID, 録画中か, 現在の記録ステップ数)
    | EvtMacroRecorded !Int !MacroSlotId ![MacroStep] !Bool
      -- ^ マクロ録画停止時の記録ステップ確定通知 (録画世代 ID, 対象スロット ID, 記録済みステップ列, 上限切り詰めが発生したか)
    | EvtMacroReplayNeedExtension !Int !ExtensionId !CommandId !(Maybe (Map Text Text)) !Text !Int !Int
      -- ^ 協調リプレイ中に同梱 Haskell 拡張コマンド実行が必要になった通知 (replayId, extId, cmdId, 任意パラメータスナップショット, 現在本文, anchor, head)
    | EvtMacroReplayFinished !MacroReplayFinishedPayload
      -- ^ マクロ再生の完了または安全停止通知
    | EvtEscapePressed !Bool !Bool !Bool
      -- ^ 正規化 Escape キー押下通知 (トースト内フォーカス中か, 検索パネル／エディタ／プレビュー検索文脈内か, 修飾キーなしの単独 Escape か, M79 RF-WEB-03)
    | EvtCloseWatcherTriggered
      -- ^ Android「戻る」ジェスチャ等の @CloseWatcher@ クローズ要求通知 (M85 P-STATE-06)
    | EvtMergeShortcut !MergeShortcutKey
      -- ^ 3-way 競合マージモーダル内の正規化ショートカット押下通知 (M79 RF-WEB-03)
    deriving (Eq)

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show EditorStats
deriving instance Show WritingStats
deriving instance Show LocalCursorContinuity
deriving instance Show DocLinkCandidate
deriving instance Show EditorSyncPayload
deriving instance Show EditorSearchParams
deriving instance Show EditorSearchStatus
deriving instance Show InlineFormatKind
deriving instance Show ListFormatKind
deriving instance Show HeadingLevel
deriving instance Show TableEditOp
deriving instance Show ShortcutSyncPayload
deriving instance Show UiKeyContext
deriving instance Show MergeShortcutKey
deriving instance Show MenuFocusTarget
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
            "cursorPositionChanged" -> do
                docIdTxt   <- obj Aeson..:  "docId"
                curOff     <- obj Aeson..:  "cursorOffset"
                scrTop     <- obj Aeson..:  "scrollTop"
                continuity <- parseLocalCursorContinuityObject obj
                immediate  <- obj Aeson..:? "immediate" Aeson..!= False
                mUpdated   <- (>>= parseMaybe parseJSON) <$> obj Aeson..:? "updatedAt"
                pure (EvtCursorPositionChanged docIdTxt curOff scrTop continuity immediate mUpdated)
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
            "paletteKeyNav" ->
                EvtPaletteKeyNav <$> obj Aeson..: "nav"
            "splitRatioChanged" ->
                EvtSplitRatioChanged
                    <$> obj Aeson..: "ratio"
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
            "macroPlaySlotShortcut" ->
                EvtMacroPlaySlotShortcut <$> obj Aeson..: "slotId"
            "builtinShortcut" -> do
                rawKey <- obj Aeson..: "shortcutId" :: Parser Text
                case shortcutIdFromKey rawKey of
                    Just scId -> pure (EvtBuiltinShortcut scId)
                    Nothing   -> fail ("Unknown builtin shortcutId: " <> Txt.unpack rawKey)
            "hardwareKeyboardDetected" ->
                pure EvtHardwareKeyboardDetected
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
                rid     <- obj Aeson..:  "replayId"
                extRaw  <- obj Aeson..:  "extensionId"
                cmdRaw  <- obj Aeson..:  "commandId"
                mParams <- obj Aeson..:? "params"
                bodyTx  <- obj Aeson..:  "body"
                anc     <- obj Aeson..:? "anchor" Aeson..!= 0
                hd      <- obj Aeson..:? "head"   Aeson..!= 0
                pure (EvtMacroReplayNeedExtension rid (ExtensionId extRaw) (CommandId cmdRaw) mParams bodyTx anc hd)
            "macroReplayFinished" ->
                EvtMacroReplayFinished <$> obj Aeson..: "payload"
            "escapePressed" ->
                EvtEscapePressed
                    <$> obj Aeson..:? "toastFocused"    Aeson..!= False
                    <*> obj Aeson..:? "inSearchContext" Aeson..!= False
                    <*> obj Aeson..:? "plainEscape"     Aeson..!= True
            "closeWatcher" ->
                pure EvtCloseWatcherTriggered
            "mergeShortcut" -> do
                rawKey <- obj Aeson..: "shortcut" :: Parser Text
                case mergeShortcutKeyFromText rawKey of
                    Just mk -> pure (EvtMergeShortcut mk)
                    Nothing -> fail ("Unknown mergeShortcut key: " <> Txt.unpack rawKey)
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
    "(() => { const e = globalThis.__tamatsuzura && globalThis.__tamatsuzura.editor; if (e && typeof e.dispatchCommand === 'function') { e.dispatchCommand($1); } })()"
    jsDispatchEditorCommand :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const e = globalThis.__tamatsuzura && globalThis.__tamatsuzura.editor; if (e && typeof e.consumePendingBody === 'function') { return e.consumePendingBody(); } return ''; })()"
    jsConsumePendingEditorBody :: IO JSVal

foreign import javascript unsafe
    "(() => { const e = globalThis.__tamatsuzura && globalThis.__tamatsuzura.editor; if (e && typeof e.subscribe === 'function') { e.subscribe($1); } })()"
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
