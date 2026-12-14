{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 同梱拡張モジュール間で共有する非公開の改行正規化・行分割・コードフェンス判定ヘルパ。
module TamaTsuzura.Extensions.Internal
    ( normalizeLineEndings
    , splitLinesPreservingEnd
    , joinLinesPreservingEnd
    , mapLinesPreservingEnd
    , transformSelectedRange
    , transformSelectedRangeWith
    , transformSelectionWithContext
    , transformSelectionEitherWithContext
    , FenceState(..)
    , isHorizontalSpace
    , hasLeadingHorizontalSpace
    , measureIndent
    , parseOpeningFence
    , isClosingFence
    , fenceStateBeforePrefix
    , isThematicBreak
    , splitLeadingFrontmatter
    , mapOutsideFences
    , mapOutsideFencesFrom
    , countBacktickRuns
    , matchExactBacktickSpan
    , transformProtectingCodeAndUrls
    , isEnglishLocale
    , formatCountEn
    ) where

import qualified Data.Char                   as Char
import           Data.Map.Strict             (Map)
import qualified Data.Map.Strict             as Map
import           Data.Maybe                  (isNothing)
import           Data.Text                   (Text)
import qualified Data.Text                   as Txt
import           TamaTsuzura.Common.Document (DocumentBody(..))
import           TamaTsuzura.Common.Text     (ToText(..))
import           TamaTsuzura.ExtensionApi    (TextSelection(..), selectionRange)

-- | CRLF (@\r\n@) および単独 CR (@\r@) を LF (@\n@) へ統一する。
-- インポート文書等で混入した CRLF による行末処理の不整合や改行混在を防ぐ。
normalizeLineEndings :: Text -> Text
normalizeLineEndings =
    Txt.replace "\r" "\n" . Txt.replace "\r\n" "\n"

-- | 'ExtensionContext.locale' が英語ロケール (@"en"@ / @"en-*"@) かを判定する (M70 Phase 3)。
isEnglishLocale :: Text -> Bool
isEnglishLocale raw =
    let norm :: Text
        norm = Txt.toLower (Txt.strip raw)
    in  norm == "en" || Txt.isPrefixOf "en-" norm || Txt.isPrefixOf "en_" norm

-- | 英語向けの単数形／複数形カウント文字列を生成する (例: @1 line@, @3 lines@)。
formatCountEn :: Int -> Text -> Text -> Text
formatCountEn n singular plural =
    Txt.pack (show n) <> " " <> if n == 1 then singular else plural

-- | 改行を LF へ正規化した上で、行リストと末尾改行の有無へ分解する。
-- 空文字列は @([], False)@ を返す。
splitLinesPreservingEnd :: Text -> ([Text], Bool)
splitLinesPreservingEnd raw =
    let normalized :: Text
        normalized = normalizeLineEndings raw
    in  if Txt.null normalized
            then ([], False)
            else case Txt.stripSuffix "\n" normalized of
                Just withoutTrailing -> (Txt.splitOn "\n" withoutTrailing, True)
                Nothing              -> (Txt.splitOn "\n" normalized, False)

-- | 行リストと末尾改行フラグから元の末尾改行有無を保って 'Text' へ再結合する。
joinLinesPreservingEnd :: [Text] -> Bool -> Text
joinLinesPreservingEnd []    _                  = ""
joinLinesPreservingEnd lines' hadTrailingNewline =
    let joined :: Text
        joined = Txt.intercalate "\n" lines'
    in  if hadTrailingNewline then joined <> "\n" else joined

-- | 'DocumentBody' の改行を LF 正規化し、行リスト変換関数を適用して末尾改行有無を保ちつつ復元する。
mapLinesPreservingEnd :: ([Text] -> [Text]) -> DocumentBody -> DocumentBody
mapLinesPreservingEnd fn body =
    let (ls, hadTrailingNewline) = splitLinesPreservingEnd (toText body)
    in  DocumentBody (joinLinesPreservingEnd (fn ls) hadTrailingNewline)

-- | 非空の選択範囲 (CodeMirror 6 と同じ UTF-16 コード単位オフセット) が指定されている場合は
-- 選択区間のみを変換し、変換後の UTF-16 選択範囲 ('Just TextSelection') と結合済み本文を返す。
-- 選択範囲が空または 'Nothing' の場合は本文全体へ変換を適用する。
transformSelectedRange ::
       Maybe TextSelection
    -> (DocumentBody -> DocumentBody)
    -> DocumentBody
    -> (DocumentBody, Maybe TextSelection)
transformSelectedRange mSel fn = transformSelectedRangeWith mSel fn fn

-- | 本文全体適用時の変換関数 (@wholeFn@) と非空選択範囲適用時の変換関数 (@selectedFn@) を
-- 選択範囲クランプ結果に応じて安全に切り替えるヘルパ。
transformSelectedRangeWith ::
       Maybe TextSelection
    -> (DocumentBody -> DocumentBody)
    -> (DocumentBody -> DocumentBody)
    -> DocumentBody
    -> (DocumentBody, Maybe TextSelection)
transformSelectedRangeWith mSel wholeFn selectedFn body = case mSel of
    Just sel ->
        let raw :: Text
            raw = normalizeLineEndings (toText body)

            totalUtf16 :: Int
            totalUtf16 = utf16Length raw

            (rawStart, rawEnd) = selectionRange sel

            startU16 :: Int
            startU16 = min totalUtf16 rawStart

            endU16 :: Int
            endU16 = min totalUtf16 rawEnd
        in  if startU16 < endU16
                then
                    let (before, rest) = splitAtUtf16 startU16 raw
                        (selected, after) = splitAtUtf16 (endU16 - startU16) rest
                        replaced :: Text
                        replaced = toText (selectedFn (DocumentBody selected))
                        nextStart :: Int
                        nextStart = utf16Length before
                        nextEnd :: Int
                        nextEnd = nextStart + utf16Length replaced
                    in  (DocumentBody (before <> replaced <> after), Just (TextSelection nextStart nextEnd))
                else
                    (wholeFn body, Nothing)
    Nothing ->
        (wholeFn body, Nothing)

-- | 選択範囲の有無に応じて本文または選択区間へ変換を適用し、先行テキストから計算した
-- 開始コードフェンス状態 ('Maybe FenceState') および行頭フラグ ('Bool') とともに追加結果を返す。
transformSelectionWithContext ::
       Maybe TextSelection
    -> Bool
    -> (Maybe FenceState -> Bool -> Bool -> DocumentBody -> (DocumentBody, a))
    -> DocumentBody
    -> (DocumentBody, Maybe TextSelection, a)
transformSelectionWithContext mSel protectFences fn body = case mSel of
    Just sel ->
        let raw :: Text
            raw = normalizeLineEndings (toText body)
            totalUtf16 :: Int
            totalUtf16 = utf16Length raw
            (rawStart, rawEnd) = selectionRange sel
            startU16 :: Int
            startU16 = min totalUtf16 rawStart
            endU16 :: Int
            endU16 = min totalUtf16 rawEnd
        in  if startU16 < endU16
                then
                    let (before, rest) = splitAtUtf16 startU16 raw
                        (selected, after) = splitAtUtf16 (endU16 - startU16) rest
                        startsAtBol :: Bool
                        startsAtBol = Txt.null before || "\n" `Txt.isSuffixOf` before
                        initFence :: Maybe FenceState
                        initFence = if protectFences then fenceStateBeforePrefix before else Nothing
                        (DocumentBody replaced, extra) = fn initFence startsAtBol False (DocumentBody selected)
                        nextStart :: Int
                        nextStart = utf16Length before
                        nextEnd :: Int
                        nextEnd = nextStart + utf16Length replaced
                    in  (DocumentBody (before <> replaced <> after), Just (TextSelection nextStart nextEnd), extra)
                else
                    let (nextB, extra) = fn Nothing True True body
                    in  (nextB, Nothing, extra)
    Nothing ->
        let (nextB, extra) = fn Nothing True True body
        in  (nextB, Nothing, extra)

-- | 'transformSelectionWithContext' の失敗可能 ('Either Text') 版。
transformSelectionEitherWithContext ::
       Maybe TextSelection
    -> Bool
    -> (Maybe FenceState -> Bool -> Bool -> DocumentBody -> Either Text DocumentBody)
    -> DocumentBody
    -> Either Text (DocumentBody, Maybe TextSelection)
transformSelectionEitherWithContext mSel protectFences fn body = case mSel of
    Just sel ->
        let raw :: Text
            raw = normalizeLineEndings (toText body)
            totalUtf16 :: Int
            totalUtf16 = utf16Length raw
            (rawStart, rawEnd) = selectionRange sel
            startU16 :: Int
            startU16 = min totalUtf16 rawStart
            endU16 :: Int
            endU16 = min totalUtf16 rawEnd
        in  if startU16 < endU16
                then do
                    let (before, rest) = splitAtUtf16 startU16 raw
                        (selected, after) = splitAtUtf16 (endU16 - startU16) rest
                        startsAtBol :: Bool
                        startsAtBol = Txt.null before || "\n" `Txt.isSuffixOf` before
                        initFence :: Maybe FenceState
                        initFence = if protectFences then fenceStateBeforePrefix before else Nothing
                    DocumentBody replaced <- fn initFence startsAtBol False (DocumentBody selected)
                    let nextStart :: Int
                        nextStart = utf16Length before
                        nextEnd :: Int
                        nextEnd = nextStart + utf16Length replaced
                    Right (DocumentBody (before <> replaced <> after), Just (TextSelection nextStart nextEnd))
                else do
                    nextB <- fn Nothing True True body
                    Right (nextB, Nothing)
    Nothing -> do
        nextB <- fn Nothing True True body
        Right (nextB, Nothing)

charUtf16Units :: Char -> Int
charUtf16Units ch = if Char.ord ch > 0xFFFF then 2 else 1

utf16Length :: Text -> Int
utf16Length = Txt.foldl' (\ acc ch -> acc + charUtf16Units ch) 0

splitAtUtf16 :: Int -> Text -> (Text, Text)
splitAtUtf16 targetUnits txt =
    let cpCount :: Int
        cpCount = go 0 0 txt
    in  Txt.splitAt cpCount txt
  where
    go :: Int -> Int -> Text -> Int
    go u16Acc cpAcc remTxt
        | u16Acc >= targetUnits = cpAcc
        | otherwise = case Txt.uncons remTxt of
            Nothing -> cpAcc
            Just (ch, restTxt) ->
                let nextU16 :: Int
                    nextU16 = u16Acc + charUtf16Units ch
                in  if nextU16 > targetUnits
                        then cpAcc
                        else go nextU16 (cpAcc + 1) restTxt

-- | 先行テキスト (@before@) の完了済み行を走査し、選択範囲開始直前のフェンスドコードブロック状態を返す。
fenceStateBeforePrefix :: Text -> Maybe FenceState
fenceStateBeforePrefix prefix =
    let completedLines :: [Text]
        completedLines = case Txt.breakOnEnd "\n" prefix of
            ("", _)     -> []
            (withNl, _) -> fst (splitLinesPreservingEnd withNl)
        contentLines :: [Text]
        contentLines = case splitLeadingFrontmatter completedLines of
            Just (_, rest) -> rest
            Nothing        -> completedLines
    in  foldl' stepFence Nothing contentLines
  where
    stepFence :: Maybe FenceState -> Text -> Maybe FenceState
    stepFence Nothing      line = parseOpeningFence line
    stepFence (Just fence) line = if isClosingFence fence line then Nothing else Just fence

-- | フェンスドコードブロックの開始記号・長さ・開始インデント幅。
-- リスト項目内の 4 スペース／タブ字下げフェンスも保護しつつ、
-- 0 インデントの外部フェンス内で 4 スペース字下げの閉鎖記号を誤検出しないよう 'fenceIndent' を保持する。
data FenceState = FenceState
    { fenceChar   :: !Char
    , fenceLen    :: !Int
    , fenceIndent :: !Int
    } deriving (Eq, Show)

-- | 半角スペースまたはタブか判定する。
isHorizontalSpace :: Char -> Bool
isHorizontalSpace ch = ch == ' ' || ch == '\t'

-- | 先頭が水平空白 (半角スペースまたはタブ) か判定する。
hasLeadingHorizontalSpace :: Text -> Bool
hasLeadingHorizontalSpace txt = case Txt.uncons txt of
    Just (ch, _) -> isHorizontalSpace ch
    Nothing      -> False

-- | 行頭のインデント幅 (スペース=1, タブ=4 列タブストップ) と、インデントを除いた残余文字列を返す。
measureIndent :: Text -> (Int, Text)
measureIndent = go 0
  where
    go :: Int -> Text -> (Int, Text)
    go acc s = case Txt.uncons s of
        Just (' ', rest)  -> go (acc + 1) rest
        Just ('\t', rest) -> go (acc + (4 - (acc `mod` 4))) rest
        _                 -> (acc, s)

-- | フェンスドコードブロック開始行を判定する (トップレベルおよびリスト内インデント済みフェンスの両対応)。
parseOpeningFence :: Text -> Maybe FenceState
parseOpeningFence line =
    let (ind, stripped) = measureIndent line
    in  case Txt.uncons stripped of
            Just (ch, _) | ch == '`' || ch == '~' ->
                let (ticks, info) = Txt.span (== ch) stripped
                    len :: Int
                    len = Txt.length ticks
                in  if len >= 3 && not (ch == '`' && Txt.any (== '`') info)
                        then Just FenceState { fenceChar = ch, fenceLen = len, fenceIndent = ind }
                        else Nothing
            _ -> Nothing

-- | フェンスドコードブロック終了行を判定する。
-- 開始フェンスのインデント + 3 以下で同種記号が開始長以上かつ後続が水平空白のみの場合に閉じる。
isClosingFence :: FenceState -> Text -> Bool
isClosingFence fence line =
    let (ind, stripped) = measureIndent line
        (ticks, rest) = Txt.span (== fence.fenceChar) stripped
    in  ind <= fence.fenceIndent + 3
            && Txt.length ticks >= fence.fenceLen
            && Txt.all isHorizontalSpace rest

-- | CommonMark 水平区切り線 (先頭空白 0〜3 個に続き、同一の @*@ / @-@ / @_@ が 3 個以上と空白のみ) か判定する。
isThematicBreak :: Text -> Bool
isThematicBreak line =
    let (leading, rest) = Txt.span (== ' ') line
        stripped :: Text
        stripped = Txt.filter (not . isHorizontalSpace) rest
    in  Txt.length leading <= 3
            && Txt.length stripped >= 3
            && case Txt.uncons stripped of
                Just (ch, _) ->
                    (ch == '*' || ch == '-' || ch == '_')
                        && Txt.all (== ch) stripped
                Nothing -> False

-- | 先頭の YAML Frontmatter (@---@ で始まり、YAML 行のみを含み @---@ または @...@ で閉じるブロック) を分離する。
-- 水平区切り線や未閉鎖ブロックは誤認識せず 'Nothing' を返す。
splitLeadingFrontmatter :: [Text] -> Maybe ([Text], [Text])
splitLeadingFrontmatter (firstLine : rest)
    | firstLine == "---" =
        case break isFrontmatterClose rest of
            (fmBody, closeLine : afterFm)
                | not (null fmBody)
                    && any hasYamlKeyValue fmBody
                    && all isYamlFrontmatterLine fmBody ->
                        Just (firstLine : fmBody <> [closeLine], afterFm)
            _ -> Nothing
  where
    isFrontmatterClose :: Text -> Bool
    isFrontmatterClose l = l == "---" || l == "..."

    hasYamlKeyValue :: Text -> Bool
    hasYamlKeyValue l =
        let trimmed :: Text
            trimmed = Txt.stripStart l
        in  not (Txt.null trimmed)
                && not (Txt.isPrefixOf "#" trimmed)
                && not (Txt.isPrefixOf "-" trimmed)
                && Txt.isInfixOf ":" trimmed

    isYamlFrontmatterLine :: Text -> Bool
    isYamlFrontmatterLine l =
        isNothing (parseOpeningFence l)
            && ( Txt.null (Txt.strip l)
                    || hasLeadingHorizontalSpace l
                    || Txt.isPrefixOf "- " l
                    || hasYamlKeyValue l
               )
splitLeadingFrontmatter _ = Nothing

-- | フェンスドコードブロック外の行のみへ変換関数を適用し、変更件数を集計する。
-- 第 1 引数が 'True' の場合はフェンスドコードブロックを保護し、'False' の場合は全行へ適用する。
mapOutsideFences :: Bool -> (Text -> (Text, Int)) -> [Text] -> ([Text], Int)
mapOutsideFences protectFences fn =
    mapOutsideFencesFrom Nothing True protectFences (\ _ line -> fn line)

-- | 開始フェンス状態と先頭行の行頭フラグ ('startsAtBol') を引き継いでフェンス外の行へ変換を適用する。
-- 2 行目以降は常に @isBol = True@ として呼び出される。
mapOutsideFencesFrom ::
       Maybe FenceState
    -> Bool
    -> Bool
    -> (Bool -> Text -> (Text, Int))
    -> [Text]
    -> ([Text], Int)
mapOutsideFencesFrom initFence initBol protectFences fn = go initFence initBol 0 []
  where
    go :: Maybe FenceState -> Bool -> Int -> [Text] -> [Text] -> ([Text], Int)
    go _      _     cnt acc []            = (reverse acc, cnt)
    go mFence isBol cnt acc (line : rest)
        | not protectFences =
            let (nextLine, delta) = fn isBol line
            in  go Nothing True (cnt + delta) (nextLine : acc) rest
        | otherwise = case mFence of
            Just fence ->
                let nextFence :: Maybe FenceState
                    nextFence = if isBol && isClosingFence fence line then Nothing else Just fence
                in  go nextFence True cnt (line : acc) rest
            Nothing
                | isBol, Just fence <- parseOpeningFence line ->
                    go (Just fence) True cnt (line : acc) rest
                | otherwise ->
                    let (nextLine, delta) = fn isBol line
                    in  go Nothing True (cnt + delta) (nextLine : acc) rest

-- | 行内に出現する連続バッククォート長ごとの個数を事前集計する (O(N) 走査)。
-- 閉じバッククォートが存在しない未閉鎖入力での O(N^2) 走査を防ぐために用いる。
countBacktickRuns :: Text -> Map Int Int
countBacktickRuns = go Map.empty
  where
    go :: Map Int Int -> Text -> Map Int Int
    go acc remTxt
        | Txt.null remTxt = acc
        | otherwise =
            let (_, atTick) = Txt.break (== '`') remTxt
            in  if Txt.null atTick
                    then acc
                    else
                        let (ticks, afterTicks) = Txt.span (== '`') atTick
                            len :: Int
                            len = Txt.length ticks
                        in  go (Map.insertWith (+) len 1 acc) afterTicks

-- | 開始バッククォート列 (@tickLen@ 個) に対し、厳密に同じ長さの閉じバッククォート列を探索する。
-- 事前集計マップ ('Map Int Int') の残余出現数を利用して O(N^2) を防ぎ、
-- 見つかった場合は @(内側テキスト, 閉じバッククォート以降の残余, 更新済み残余マップ)@ を返す。
matchExactBacktickSpan :: Int -> Map Int Int -> Text -> Maybe (Text, Text, Map Int Int)
matchExactBacktickSpan tickLen remRuns afterOpen
    | Map.findWithDefault 0 tickLen remRuns <= 0 = Nothing
    | otherwise = scan [] remRuns afterOpen
  where
    scan :: [Text] -> Map Int Int -> Text -> Maybe (Text, Text, Map Int Int)
    scan acc runs remTxt
        | Txt.null remTxt = Nothing
        | otherwise =
            let (beforeTick, atTick) = Txt.break (== '`') remTxt
            in  if Txt.null atTick
                    then Nothing
                    else
                        let (ticks, restAfter) = Txt.span (== '`') atTick
                            len :: Int
                            len = Txt.length ticks
                            nextRuns :: Map Int Int
                            nextRuns = Map.adjust (\ n -> max 0 (n - 1)) len runs
                        in  if len == tickLen
                                then Just (Txt.concat (reverse (beforeTick : acc)), restAfter, nextRuns)
                                else scan (ticks : beforeTick : acc) nextRuns restAfter

-- | 1 行のテキストに対し、インラインコードスパン (@`@..@`@、厳密バッククォート長一致、Markdown 有効時)
-- および HTTP(S) URL (@http://...@ / @https://...@) を保護したまま通常テキスト区間のみへ変換関数を適用する。
-- 変換関数へは直後に保護トークン (コードスパンまたは URL) が続くかを示すフラグも渡す。
transformProtectingCodeAndUrls :: Bool -> (Bool -> Text -> (Text, Int)) -> Text -> (Text, Int)
transformProtectingCodeAndUrls protectInlineCode transformChunk fullLine =
    go (if protectInlineCode then countBacktickRuns fullLine else Map.empty) 0 [] fullLine
  where
    go :: Map Int Int -> Int -> [Text] -> Text -> (Text, Int)
    go _ cnt acc remTxt | Txt.null remTxt = (Txt.concat (reverse acc), cnt)
    go runs cnt acc remTxt
        | protectInlineCode && "`" `Txt.isPrefixOf` remTxt =
            let (ticks, afterTicks) = Txt.span (== '`') remTxt
                tLen :: Int
                tLen = Txt.length ticks
                runsAfterOpen :: Map Int Int
                runsAfterOpen = Map.adjust (\ n -> max 0 (n - 1)) tLen runs
            in  case matchExactBacktickSpan tLen runsAfterOpen afterTicks of
                    Just (codeBody, restAfter, nextRuns) ->
                        let spanTxt :: Text
                            spanTxt = ticks <> codeBody <> ticks
                        in  go nextRuns cnt (spanTxt : acc) restAfter
                    Nothing ->
                        let (tOut, delta) = transformChunk False ticks
                        in  go runsAfterOpen (cnt + delta) (tOut : acc) afterTicks
        | isUrlPrefix remTxt =
            let (urlTxt, restAfter) = Txt.break isUrlStopChar remTxt
                nextRuns :: Map Int Int
                nextRuns =
                    if protectInlineCode && Txt.any (== '`') urlTxt
                        then decrementRuns urlTxt runs
                        else runs
            in  go nextRuns cnt (urlTxt : acc) restAfter
        | otherwise =
            let (plainSeg, restAfter) = takePlainSegment remTxt
                followedByProtected :: Bool
                followedByProtected =
                    not (Txt.null restAfter)
                        && (isUrlPrefix restAfter || (protectInlineCode && "`" `Txt.isPrefixOf` restAfter))
                (outSeg, delta) = transformChunk followedByProtected plainSeg
            in  go runs (cnt + delta) (outSeg : acc) restAfter

    decrementRuns :: Text -> Map Int Int -> Map Int Int
    decrementRuns skipped runsMap =
        Map.foldlWithKey' (\ m k n -> Map.adjust (\ cur -> max 0 (cur - n)) k m) runsMap (countBacktickRuns skipped)

    isUrlPrefix :: Text -> Bool
    isUrlPrefix s = "https://" `Txt.isPrefixOf` s || "http://" `Txt.isPrefixOf` s

    isUrlStopChar :: Char -> Bool
    isUrlStopChar ch =
        Char.isSpace ch
            || ch `elem` (")>]\"'「」『』（）【】、。，．" :: [Char])

    takePlainSegment :: Text -> (Text, Text)
    takePlainSegment s =
        let n :: Int
            n = findStop 0 s
        in  if n <= 0
                then case Txt.uncons s of
                    Nothing      -> ("", "")
                    Just (c, rs) -> (Txt.singleton c, rs)
                else Txt.splitAt n s
      where
        findStop :: Int -> Text -> Int
        findStop idx cur
            | Txt.null cur = idx
            | idx > 0 && protectInlineCode && "`" `Txt.isPrefixOf` cur = idx
            | idx > 0 && isUrlPrefix cur = idx
            | otherwise = case Txt.uncons cur of
                Nothing      -> idx
                Just (_, rs) -> findStop (idx + 1) rs
