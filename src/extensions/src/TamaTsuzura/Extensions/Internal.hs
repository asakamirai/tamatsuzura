{-# LANGUAGE BangPatterns          #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 同梱拡張モジュール間で共有する非公開の改行正規化・行分割・選択範囲適用・コードフェンス判定ヘルパ。
-- 共通の Markdown 構文・Frontmatter・インラインコード走査は 'TamaTsuzura.Common.Markdown.*' へ委譲し、
-- 拡張パッケージ固有の 'DocumentBody' / 'TextSelection' 適用およびロケール補助のみを定義する。
module TamaTsuzura.Extensions.Internal
    ( normalizeLineEndings
    , splitLinesPreservingEnd
    , joinLinesPreservingEnd
    , mapLinesPreservingEnd
    , charUtf16Units
    , utf16Length
    , splitAtUtf16
    , transformSelectedRange
    , transformSelectedRangeWith
    , transformSelectionWithContext
    , transformSelectionEitherWithContext
    , FenceState(..)
    , isHorizontalSpace
    , hasLeadingHorizontalSpace
    , measureIndent
    , stripUpTo3Spaces
    , parseOpeningFence
    , isClosingFence
    , fenceStateBeforePrefix
    , isThematicBreak
    , splitLeadingFrontmatter
    , mapOutsideFences
    , mapOutsideFencesFrom
    , BacktickRuns
    , countBacktickRuns
    , consumeBacktickRun
    , consumeEscapedBacktick
    , decrementBacktickRuns
    , matchExactBacktickSpan
    , transformProtectingCodeAndUrls
    , isEnglishLocale
    , formatCountEn
    ) where

import qualified Data.Char                              as Char
import qualified Data.IntMap.Strict                     as IntMap
import           Data.Text                              (Text)
import qualified Data.Text                              as Txt
import           TamaTsuzura.Common.Document            (DocumentBody(..))
import           TamaTsuzura.Common.Markdown.Frontmatter (splitLeadingFrontmatter)
import           TamaTsuzura.Common.Markdown.Inline
    ( BacktickRuns
    , consumeBacktickRun
    , consumeEscapedBacktick
    , countBacktickRuns
    , decrementBacktickRuns
    , matchExactBacktickSpan
    )
import           TamaTsuzura.Common.Markdown.Syntax
    ( FenceState(..)
    , charUtf16Units
    , hasLeadingHorizontalSpace
    , isClosingFence
    , isHorizontalSpace
    , isThematicBreak
    , joinLinesPreservingEnd
    , measureIndent
    , normalizeLineEndings
    , parseOpeningFence
    , splitAtUtf16
    , splitLinesPreservingEnd
    , stripUpTo3Spaces
    , utf16Length
    )
import           TamaTsuzura.Common.ToText              (ToText(..))
import           TamaTsuzura.ExtensionApi               (TextSelection(..), selectionRange)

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
    go _      _     !cnt acc []            = (reverse acc, cnt)
    go mFence isBol !cnt acc (line : rest)
        | not protectFences =
            let (nextLine, !delta) = fn isBol line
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
                    let (nextLine, !delta) = fn isBol line
                    in  go Nothing True (cnt + delta) (nextLine : acc) rest

-- | 1 行のテキストに対し、インラインコードスパン (@`@..@`@、厳密バッククォート長一致、Markdown 有効時)
-- および HTTP(S) URL (@http://...@ / @https://...@) を保護したまま通常テキスト区間のみへ変換関数を適用する。
-- 変換関数へは直後に保護トークン (コードスパンまたは URL) が続くかを示すフラグも渡す。
transformProtectingCodeAndUrls :: Bool -> (Bool -> Text -> (Text, Int)) -> Text -> (Text, Int)
transformProtectingCodeAndUrls protectInlineCode transformChunk fullLine =
    go (if protectInlineCode then countBacktickRuns fullLine else IntMap.empty) 0 [] fullLine
  where
    go :: BacktickRuns -> Int -> [Text] -> Text -> (Text, Int)
    go !_ !cnt acc remTxt | Txt.null remTxt = (Txt.concat (reverse acc), cnt)
    go !runs !cnt acc remTxt
        | protectInlineCode && "`" `Txt.isPrefixOf` remTxt =
            let (ticks, afterTicks) = Txt.span (== '`') remTxt
                tLen :: Int
                tLen = Txt.length ticks
                runsAfterOpen :: BacktickRuns
                runsAfterOpen = consumeBacktickRun tLen runs
            in  case matchExactBacktickSpan tLen runsAfterOpen afterTicks of
                    Just (codeBody, restAfter, nextRuns) ->
                        let spanTxt :: Text
                            spanTxt = ticks <> codeBody <> ticks
                        in  go nextRuns cnt (spanTxt : acc) restAfter
                    Nothing ->
                        let (tOut, !delta) = transformChunk False ticks
                        in  go runsAfterOpen (cnt + delta) (tOut : acc) afterTicks
        | isUrlPrefix remTxt =
            let (urlTxt, restAfter) = Txt.break isUrlStopChar remTxt
                nextRuns :: BacktickRuns
                nextRuns =
                    if protectInlineCode
                        then decrementBacktickRuns urlTxt runs
                        else runs
            in  go nextRuns cnt (urlTxt : acc) restAfter
        | otherwise =
            let (plainSeg, restAfter) = takePlainSegment remTxt
                followedByProtected :: Bool
                followedByProtected =
                    not (Txt.null restAfter)
                        && (isUrlPrefix restAfter || (protectInlineCode && "`" `Txt.isPrefixOf` restAfter))
                (outSeg, !delta) = transformChunk followedByProtected plainSeg
            in  go runs (cnt + delta) (outSeg : acc) restAfter

    isUrlPrefix :: Text -> Bool
    isUrlPrefix s = "https://" `Txt.isPrefixOf` s || "http://" `Txt.isPrefixOf` s

    isUrlStopChar :: Char -> Bool
    isUrlStopChar ch =
        Char.isSpace ch
            || ch `elem` (")>]\"'「」『』（）【】、。，．" :: [Char])

    isTriggerChar :: Char -> Bool
    isTriggerChar ch
        | protectInlineCode = ch == '`' || ch == 'h'
        | otherwise         = ch == 'h'

    takePlainSegment :: Text -> (Text, Text)
    takePlainSegment s = case Txt.uncons s of
        Nothing       -> ("", "")
        Just (c, rs)  -> goBreak [Txt.singleton c] rs
      where
        goBreak :: [Text] -> Text -> (Text, Text)
        goBreak acc cur =
            let (chunk, rest) = Txt.break isTriggerChar cur
                acc1 :: [Text]
                acc1 = if Txt.null chunk then acc else chunk : acc
            in  if Txt.null rest
                    then (Txt.concat (reverse acc1), "")
                    else if (protectInlineCode && "`" `Txt.isPrefixOf` rest) || isUrlPrefix rest
                        then (Txt.concat (reverse acc1), rest)
                        else case Txt.uncons rest of
                            Nothing        -> (Txt.concat (reverse acc1), "")
                            Just (c2, rs2) -> goBreak (Txt.singleton c2 : acc1) rs2
