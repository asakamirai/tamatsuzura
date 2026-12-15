{-# LANGUAGE BangPatterns          #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 文書全体および UTF-16 選択範囲に対するルビ・傍点の正規化・除去変換エンジン。
module TamaTsuzura.Common.Ruby.Transform
    ( normalizeRubyText
    , normalizeRubyTextInUtf16Range
    , stripRubyText
    , stripRubyTextInUtf16Range
    ) where

import qualified Data.Char                          as Char
import           Data.Maybe                         (fromMaybe, isJust)
import           Data.Text                          (Text)
import qualified Data.Text                          as Txt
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
    , isClosingFence
    , joinLinesPreservingEnd
    , normalizeLineEndings
    , parseOpeningFence
    , splitLinesPreservingEnd
    , utf16Length
    )
import           TamaTsuzura.Common.Ruby.Format
    ( OpenBraceState(..)
    , OpenDelimiterState(..)
    , RubyConvertOptions(..)
    , advanceOpenBraceChar
    , advanceOpenBraceThroughChars
    , formatBoutenTokenWithState
    , formatRubyTokenWithContext
    , noOpenDelimiters
    , updateOpenDelimsForText
    )
import           TamaTsuzura.Common.Ruby.Parser
    ( MatchOutcome(..)
    , isForbiddenAozoraBaseChar
    , isForbiddenBoutenChar
    , isRubyEscapeChar
    , matchAozoraEscapeAt
    , matchBoutenAt
    , matchBraceRubyAt
    , matchExplicitAozoraRubyAt
    , matchKanjiShorthandRubyAt
    , maxRubyBaseLength
    )

-- | 文書全体に対してルビ・傍点記法を統一・変換する (コードブロックおよびインラインコードは保護)。
normalizeRubyText :: RubyConvertOptions -> Text -> Text
normalizeRubyText opts raw =
    fst (normalizeRubyTextInUtf16Range opts Nothing raw)

-- | 文書全体のフェンス状態および直前文字コンテキストを保持しつつ、
-- 指定された UTF-16 選択範囲 @(start, end)@ 内に完全包含されるルビ・傍点トークンのみ変換する。
-- 範囲指定なしまたは空範囲の場合は文書全体を対象とする。
-- 戻り値は @(変換後 LF 正規化テキスト, 更新後 UTF-16 選択範囲)@。
normalizeRubyTextInUtf16Range ::
       RubyConvertOptions
    -> Maybe (Int, Int)
    -> Text
    -> (Text, Maybe (Int, Int))
normalizeRubyTextInUtf16Range opts =
    transformRubyDocument
        True
        (\ delims mPrev orig base reading ->
            fromMaybe
                orig
                (formatRubyTokenWithContext
                    opts.rubyStyle
                    delims
                    (Txt.isPrefixOf "|" orig)
                    (Txt.isPrefixOf "{" orig)
                    mPrev
                    base
                    reading)
        )
        (\ delims mPrev _orig body -> formatBoutenTokenWithState opts.rubyStyle opts.boutenMode delims mPrev body)
        opts.convertBackslashAngle

-- | 文書全体からルビ (および @stripBouten == True@ の場合は傍点) を除去して親文字のみ残す。
-- コードブロックおよびインラインコード内は保護する。
stripRubyText :: Bool -> Text -> Text
stripRubyText stripBouten raw =
    fst (stripRubyTextInUtf16Range stripBouten Nothing raw)

-- | 文書全体のコンテキストを保持しつつ、指定 UTF-16 選択範囲内のルビ (および任意の傍点) を除去する。
stripRubyTextInUtf16Range ::
       Bool
    -> Maybe (Int, Int)
    -> Text
    -> (Text, Maybe (Int, Int))
stripRubyTextInUtf16Range stripBouten =
    transformRubyDocument
        False
        (\ _delims _mPrev _orig base _reading -> base)
        (\ delims _mPrev orig body ->
            if stripBouten
                then (body, updateOpenDelimsForText delims body)
                else
                    ( orig
                    , OpenDelimiterState
                        { openPipe  = False
                        , openBrace = advanceOpenBraceThroughChars delims.openBrace orig
                        , openAngle = False
                        }
                    )
        )
        False

-- | 本文全体のフェンス状態・インラインコード・直前文字・未閉鎖デリミタ・UTF-16 オフセットを追跡しながら
-- ルビ／傍点トークンを安全に変換する共通エンジン。
-- @convergeBouten == True@（正規化変換時）は、傍点展開によって内包ルビ記法 (@《《{a|b}》》@ 等) や
-- 境界結合記法が露出した行に限り有界再走査して厳密べき等性を保証し、さらに傍点展開により非フェンス行が
-- コードフェンス開始行 (@~~~@ 等) へ変化するケースでは当該行の傍点展開を抑止してコードブロック境界を保護する。
transformRubyDocument ::
       Bool
    -> (OpenDelimiterState -> Maybe Char -> Text -> Text -> Text -> Text)
    -> (OpenDelimiterState -> Maybe Char -> Text -> Text -> (Text, OpenDelimiterState))
    -> Bool
    -> Maybe (Int, Int)
    -> Text
    -> (Text, Maybe (Int, Int))
transformRubyDocument convergeBouten onRuby onBouten convertBackslashAngle mRawRange rawInput =
    let (linesList, hadTrailingNewline) = splitLinesPreservingEnd normalized
        (outLines, deltaU16) = processLines Nothing 0 0 [] linesList
        resultText :: Text
        resultText = joinLinesPreservingEnd (reverse outLines) hadTrailingNewline
        nextRange :: Maybe (Int, Int)
        nextRange = fmap (\ (s, e) -> (s, e + deltaU16)) mRange
    in  (resultText, nextRange)
  where
    normalized :: Text
    normalized = normalizeLineEndings rawInput

    mRange :: Maybe (Int, Int)
    mRange = case mRawRange of
        Nothing -> Nothing
        Just (rStart, rEnd) ->
            let totalU16 :: Int
                totalU16 = utf16Length normalized
                s :: Int
                s = max 0 (min totalU16 (min rStart rEnd))
                e :: Int
                e = max 0 (min totalU16 (max rStart rEnd))
            in  if s < e then Just (s, e) else Nothing

    trackUtf16 :: Bool
    trackUtf16 = isJust mRange

    measureU16 :: Text -> Int
    measureU16 t
        | trackUtf16 = utf16Length t
        | otherwise  = 0

    processLines ::
           Maybe FenceState
        -> Int
        -> Int
        -> [Text]
        -> [Text]
        -> ([Text], Int)
    processLines _ !_ !deltaAcc acc [] = (acc, deltaAcc)
    processLines mFence !lineStartU16 !deltaAcc acc (line : restLines) =
        let nextLineStartU16 :: Int
            nextLineStartU16 =
                if trackUtf16
                    then lineStartU16 + utf16Length line + 1
                    else 0
        in  case mFence of
                Just fence ->
                    let nextFence :: Maybe FenceState
                        nextFence = if isClosingFence fence line then Nothing else Just fence
                    in  processLines nextFence nextLineStartU16 deltaAcc (line : acc) restLines
                Nothing ->
                    case parseOpeningFence line of
                        Just newFence ->
                            processLines (Just newFence) nextLineStartU16 deltaAcc (line : acc) restLines
                        Nothing ->
                            let (newLine, !lineDelta) = processLine lineStartU16 line
                            in  processLines Nothing nextLineStartU16 (deltaAcc + lineDelta) (newLine : acc) restLines

    inTargetRangeWith :: Maybe (Int, Int) -> Int -> Int -> Bool
    inTargetRangeWith mCurRange tokStart tokEnd = case mCurRange of
        Nothing     -> True
        Just (s, e) -> tokStart >= s && tokEnd <= e

    processLine :: Int -> Text -> (Text, Int)
    processLine baseU16 line =
        let (line1, !delta1, hadBouten1) = processLineOnce True mRange baseU16 line
        in  if not convergeBouten || not hadBouten1
                then (line1, delta1)
                else
                    let range1 :: Maybe (Int, Int)
                        range1 = fmap (\ (s, e) -> (s, e + delta1)) mRange

                        (convergedLine, !convergedDelta) = convergePasses (3 :: Int) range1 line1 delta1
                    in  case parseOpeningFence convergedLine of
                            Just _ ->
                                let (safeLine, !safeDelta, _) = processLineOnce False mRange baseU16 line
                                in  (safeLine, safeDelta)
                            Nothing ->
                                (convergedLine, convergedDelta)
      where
        convergePasses :: Int -> Maybe (Int, Int) -> Text -> Int -> (Text, Int)
        convergePasses !remaining curRange curLine !deltaAcc
            | remaining <= 0 = (curLine, deltaAcc)
            | otherwise =
                let (nextLine, !stepDelta, _) = processLineOnce True curRange baseU16 curLine
                in  if nextLine == curLine
                        then (curLine, deltaAcc)
                        else
                            let nextRange :: Maybe (Int, Int)
                                nextRange = fmap (\ (s, e) -> (s, e + stepDelta)) curRange
                            in  convergePasses (remaining - 1) nextRange nextLine (deltaAcc + stepDelta)

    processLineOnce :: Bool -> Maybe (Int, Int) -> Int -> Text -> (Text, Int, Bool)
    processLineOnce allowBouten curRange baseU16 line =
        let initRuns :: BacktickRuns
            initRuns = countBacktickRuns line
            (revChunks, !finalDelta, !hadBouten) =
                goLine initRuns False False False noOpenDelimiters baseU16 "" Nothing 0 False [] line
        in  (Txt.concat (reverse revChunks), finalDelta, hadBouten)
      where
        inTargetRange :: Int -> Int -> Bool
        inTargetRange = inTargetRangeWith curRange

        -- pendingPlain: 直前の連続した生プレーンテキスト (Rule 5 漢字自動親文字の対象)
        -- lastOutChar: 直前に出力確定した文字 (pendingPlain とは別に管理し、flush 時に更新)
        flushPending :: Text -> Maybe Char -> [Text] -> (Maybe Char, [Text])
        flushPending pending mLast acc
            | Txt.null pending = (mLast, acc)
            | otherwise        = (fmap snd (Txt.unsnoc pending), pending : acc)

        currentPrevChar :: Text -> Maybe Char -> Maybe Char
        currentPrevChar pending mLast =
            case Txt.unsnoc pending of
                Just (_, ch) -> Just ch
                Nothing      -> mLast

        delimsAfterAtomicRuby :: OpenDelimiterState -> Text -> OpenDelimiterState
        delimsAfterAtomicRuby prevDelims outTok = OpenDelimiterState
            { openPipe  = prevDelims.openPipe && not (Txt.any isForbiddenAozoraBaseChar outTok)
            , openBrace = advanceOpenBraceThroughChars prevDelims.openBrace outTok
            , openAngle = prevDelims.openAngle && not (Txt.any isForbiddenBoutenChar outTok)
            }

        goLine ::
               BacktickRuns
            -> Bool
            -> Bool
            -> Bool
            -> OpenDelimiterState
            -> Int
            -> Text
            -> Maybe Char
            -> Int
            -> Bool
            -> [Text]
            -> Text
            -> ([Text], Int, Bool)
        goLine _ _ _ _ _ !_ pending mLast !delta !hadBouten acc remTxt
            | Txt.null remTxt =
                let (_, acc1) = flushPending pending mLast acc
                in  (acc1, delta, hadBouten)
        goLine !runs noBouten noAngle noBrace delims !u16Pos pending mLast !delta !hadBouten acc remTxt =
            case Txt.uncons remTxt of
                Nothing ->
                    let (_, acc1) = flushPending pending mLast acc
                    in  (acc1, delta, hadBouten)
                Just ('\\', afterSlash) ->
                    let (_, acc1) = flushPending pending mLast acc
                        delims1 :: OpenDelimiterState
                        delims1 = updateOpenDelimsForText delims pending
                    in  case Txt.uncons afterSlash of
                            Just (escCh, afterEsc)
                                | isEscapableInlineChar escCh ->
                                    let doubleAngleFollows :: Bool
                                        doubleAngleFollows = escCh == '《' && Txt.isPrefixOf "《" afterEsc
                                        origTok :: Text
                                        origTok =
                                            if convertBackslashAngle && doubleAngleFollows
                                                then "\\《《"
                                                else Txt.pack ['\\', escCh]
                                        remAfterTok :: Text
                                        remAfterTok =
                                            if convertBackslashAngle && doubleAngleFollows
                                                then Txt.drop 1 afterEsc
                                                else afterEsc
                                        nextRuns :: BacktickRuns
                                        nextRuns =
                                            if escCh == '`'
                                                then consumeEscapedBacktick afterSlash runs
                                                else runs
                                        tokU16 :: Int
                                        tokU16 = measureU16 origTok
                                        convertedAngle :: Bool
                                        convertedAngle =
                                            convertBackslashAngle && escCh == '《' && inTargetRange u16Pos (u16Pos + tokU16)
                                        outTok :: Text
                                        outTok
                                            | convertedAngle && doubleAngleFollows = "｜《《"
                                            | convertedAngle                       = "｜《"
                                            | otherwise                            = origTok
                                        stepDelta :: Int
                                        stepDelta = measureU16 outTok - tokU16
                                        -- 自己完結したエスケープ対 "\\" の直後は単独ライブ '\' ではないため Nothing に戻す
                                        nextLast :: Maybe Char
                                        nextLast = if escCh == '\\' then Nothing else fmap snd (Txt.unsnoc outTok)
                                        nextDelims :: OpenDelimiterState
                                        nextDelims = OpenDelimiterState
                                            { openPipe  = delims1.openPipe && not (Txt.any isForbiddenAozoraBaseChar outTok)
                                            , openBrace = advanceOpenBraceThroughChars delims1.openBrace outTok
                                            , openAngle = delims1.openAngle && not (Txt.any isForbiddenBoutenChar outTok)
                                            }
                                    in  goLine nextRuns noBouten noAngle noBrace nextDelims (u16Pos + tokU16) "" nextLast (delta + stepDelta) hadBouten (outTok : acc1) remAfterTok
                            _ ->
                                goLine runs noBouten noAngle noBrace delims1 (u16Pos + 1) "" (Just '\\') delta hadBouten ("\\" : acc1) afterSlash
                Just ('`', _) ->
                    let (_, acc1) = flushPending pending mLast acc
                        delims1 :: OpenDelimiterState
                        delims1 = updateOpenDelimsForText delims pending
                        (ticks, afterTicks) = Txt.span (== '`') remTxt
                        tickLen :: Int
                        tickLen = Txt.length ticks
                        runsAfterOpen :: BacktickRuns
                        runsAfterOpen = consumeBacktickRun tickLen runs
                    in  case matchExactBacktickSpan tickLen runsAfterOpen afterTicks of
                            Just (codeBody, afterCode, nextRuns) ->
                                let spanTxt :: Text
                                    spanTxt = ticks <> codeBody <> ticks
                                    spanU16 :: Int
                                    spanU16 = measureU16 spanTxt
                                    nextDelims :: OpenDelimiterState
                                    nextDelims = OpenDelimiterState
                                        { openPipe  = delims1.openPipe && not (Txt.any isForbiddenAozoraBaseChar spanTxt)
                                        , openBrace = advanceOpenBraceThroughChars delims1.openBrace spanTxt
                                        , openAngle = delims1.openAngle && not (Txt.any isForbiddenBoutenChar spanTxt)
                                        }
                                in  goLine nextRuns noBouten noAngle noBrace nextDelims (u16Pos + spanU16) "" (fmap snd (Txt.unsnoc spanTxt)) delta hadBouten (spanTxt : acc1) afterCode
                            Nothing ->
                                let ticksU16 :: Int
                                    ticksU16 = if trackUtf16 then tickLen else 0
                                    nextDelims :: OpenDelimiterState
                                    nextDelims = OpenDelimiterState
                                        { openPipe  = delims1.openPipe
                                        , openBrace = advanceOpenBraceThroughChars delims1.openBrace ticks
                                        , openAngle = delims1.openAngle
                                        }
                                in  goLine runsAfterOpen noBouten noAngle noBrace nextDelims (u16Pos + ticksU16) "" (Just '`') delta hadBouten (ticks : acc1) afterTicks
                Just ('《', _)
                    | Txt.isPrefixOf "《《" remTxt ->
                        let (mLast1, acc1) = flushPending pending mLast acc
                            delims1 :: OpenDelimiterState
                            delims1 = updateOpenDelimsForText delims pending
                            delimsAngleBroken :: OpenDelimiterState
                            delimsAngleBroken = delims1
                                { openPipe  = False
                                , openAngle = True
                                }
                        in  if noBouten
                                then goLine runs True noAngle noBrace delimsAngleBroken (u16Pos + 2) "" (Just '《') delta hadBouten ("《《" : acc1) (Txt.drop 2 remTxt)
                                else case matchBoutenAt remTxt of
                                    MatchFound body afterClose ->
                                        let origTok :: Text
                                            origTok = "《《" <> body <> "》》"
                                            tokU16 :: Int
                                            tokU16 = measureU16 origTok
                                            tokEndU16 :: Int
                                            tokEndU16 = u16Pos + tokU16
                                            nestedInUnclosedAngle :: Bool
                                            nestedInUnclosedAngle =
                                                convergeBouten && delims1.openAngle
                                            (outTok, nextDelims) =
                                                if allowBouten && not nestedInUnclosedAngle && inTargetRange u16Pos tokEndU16
                                                    then onBouten delims1 mLast1 origTok body
                                                    else (origTok, delimsAfterAtomicRuby delims1 origTok)
                                            stepDelta :: Int
                                            stepDelta = measureU16 outTok - tokU16
                                            nextLast :: Maybe Char
                                            nextLast = maybe mLast1 (Just . snd) (Txt.unsnoc outTok)
                                            nextHadBouten :: Bool
                                            nextHadBouten = hadBouten || (outTok /= origTok)
                                            nextRuns :: BacktickRuns
                                            nextRuns = decrementBacktickRuns body runs
                                        in  goLine nextRuns noBouten noAngle noBrace nextDelims tokEndU16 "" nextLast (delta + stepDelta) nextHadBouten (outTok : acc1) afterClose
                                    MatchRejected ->
                                        goLine runs noBouten noAngle noBrace delimsAngleBroken (u16Pos + 2) "" (Just '《') delta hadBouten ("《《" : acc1) (Txt.drop 2 remTxt)
                                    MatchUnclosedEof ->
                                        goLine runs True noAngle noBrace delimsAngleBroken (u16Pos + 2) "" (Just '《') delta hadBouten ("《《" : acc1) (Txt.drop 2 remTxt)
                    | otherwise ->
                        if noAngle
                            then
                                let (_, acc1) = flushPending pending mLast acc
                                    delims1 :: OpenDelimiterState
                                    delims1 = (updateOpenDelimsForText delims pending)
                                        { openPipe  = False
                                        , openAngle = True
                                        }
                                in  goLine runs noBouten True noBrace delims1 (u16Pos + 1) "" (Just '《') delta hadBouten ("《" : acc1) (Txt.drop 1 remTxt)
                            else case matchKanjiShorthandRubyAt pending remTxt of
                                MatchFound (prefixBeforeKanji, kanjiBase, reading) afterClose ->
                                    let (mLast1, acc1) = flushPending prefixBeforeKanji mLast acc
                                        delims1 :: OpenDelimiterState
                                        delims1 = updateOpenDelimsForText delims prefixBeforeKanji
                                        kanjiU16 :: Int
                                        kanjiU16 = measureU16 kanjiBase
                                        anglePart :: Text
                                        anglePart = "《" <> reading <> "》"
                                        anglePartU16 :: Int
                                        anglePartU16 = measureU16 anglePart
                                        tokStartU16 :: Int
                                        tokStartU16 = u16Pos - kanjiU16
                                        tokEndU16 :: Int
                                        tokEndU16 = u16Pos + anglePartU16
                                        origTok :: Text
                                        origTok = kanjiBase <> anglePart
                                        outTok :: Text
                                        outTok =
                                            if inTargetRange tokStartU16 tokEndU16
                                                then onRuby delims1 mLast1 origTok kanjiBase reading
                                                else origTok
                                        stepDelta :: Int
                                        stepDelta = measureU16 outTok - (kanjiU16 + anglePartU16)
                                        nextLast :: Maybe Char
                                        nextLast = maybe mLast1 (Just . snd) (Txt.unsnoc outTok)
                                        nextDelims :: OpenDelimiterState
                                        nextDelims = delimsAfterAtomicRuby delims1 outTok
                                        nextRuns :: BacktickRuns
                                        nextRuns = decrementBacktickRuns reading runs
                                    in  goLine nextRuns noBouten noAngle noBrace nextDelims tokEndU16 "" nextLast (delta + stepDelta) hadBouten (outTok : acc1) afterClose
                                MatchRejected ->
                                    let (_, acc1) = flushPending pending mLast acc
                                        delims1 :: OpenDelimiterState
                                        delims1 = (updateOpenDelimsForText delims pending)
                                            { openPipe  = False
                                            , openAngle = True
                                            }
                                    in  goLine runs noBouten noAngle noBrace delims1 (u16Pos + 1) "" (Just '《') delta hadBouten ("《" : acc1) (Txt.drop 1 remTxt)
                                MatchUnclosedEof ->
                                    let (_, acc1) = flushPending pending mLast acc
                                        delims1 :: OpenDelimiterState
                                        delims1 = (updateOpenDelimsForText delims pending)
                                            { openPipe  = False
                                            , openAngle = True
                                            }
                                    in  goLine runs noBouten True noBrace delims1 (u16Pos + 1) "" (Just '《') delta hadBouten ("《" : acc1) (Txt.drop 1 remTxt)
                Just (opener, restAfterOpener)
                    | opener == '｜' || opener == '|' ->
                        let (mLast1, acc1) = flushPending pending mLast acc
                            delims1 :: OpenDelimiterState
                            delims1 = updateOpenDelimsForText delims pending
                            openBraceAfterOpener :: OpenBraceState
                            openBraceAfterOpener = advanceOpenBraceChar delims1.openBrace opener
                            delimsAfterPipeOpener :: OpenDelimiterState
                            delimsAfterPipeOpener = OpenDelimiterState
                                { openPipe  = True
                                , openBrace = openBraceAfterOpener
                                , openAngle = delims1.openAngle
                                }
                        in  case matchAozoraEscapeAt remTxt of
                                Just (literalAngle, afterEsc) ->
                                    let origEsc :: Text
                                        origEsc = Txt.cons opener literalAngle
                                        escU16 :: Int
                                        escU16 = measureU16 origEsc
                                        delimsAfterEsc :: OpenDelimiterState
                                        delimsAfterEsc = OpenDelimiterState
                                            { openPipe  = False
                                            , openBrace = openBraceAfterOpener
                                            , openAngle = False
                                            }
                                    in  goLine runs noBouten noAngle noBrace delimsAfterEsc (u16Pos + escU16) "" (Just '《') delta hadBouten (origEsc : acc1) afterEsc
                                Nothing
                                    | noAngle ->
                                        goLine runs noBouten True noBrace delimsAfterPipeOpener (u16Pos + 1) "" (Just opener) delta hadBouten (Txt.singleton opener : acc1) restAfterOpener
                                    | otherwise ->
                                        case matchExplicitAozoraRubyAt remTxt of
                                            MatchFound (base, reading) afterClose ->
                                                let origTok :: Text
                                                    origTok = Txt.cons opener (base <> "《" <> reading <> "》")
                                                    tokU16 :: Int
                                                    tokU16 = measureU16 origTok
                                                    tokEndU16 :: Int
                                                    tokEndU16 = u16Pos + tokU16
                                                    outTok :: Text
                                                    outTok =
                                                        if inTargetRange u16Pos tokEndU16
                                                            then onRuby delims1 mLast1 origTok base reading
                                                            else origTok
                                                    stepDelta :: Int
                                                    stepDelta = measureU16 outTok - tokU16
                                                    nextLast :: Maybe Char
                                                    nextLast = maybe mLast1 (Just . snd) (Txt.unsnoc outTok)
                                                    nextDelims :: OpenDelimiterState
                                                    nextDelims = delimsAfterAtomicRuby delims1 outTok
                                                    nextRuns :: BacktickRuns
                                                    nextRuns = decrementBacktickRuns reading runs
                                                in  goLine nextRuns noBouten noAngle noBrace nextDelims tokEndU16 "" nextLast (delta + stepDelta) hadBouten (outTok : acc1) afterClose
                                            MatchRejected ->
                                                goLine runs noBouten noAngle noBrace delimsAfterPipeOpener (u16Pos + 1) "" (Just opener) delta hadBouten (Txt.singleton opener : acc1) restAfterOpener
                                            MatchUnclosedEof ->
                                                goLine runs noBouten True noBrace delimsAfterPipeOpener (u16Pos + 1) "" (Just opener) delta hadBouten (Txt.singleton opener : acc1) restAfterOpener
                Just ('{', restAfterBrace) ->
                    let (mLast1, acc1) = flushPending pending mLast acc
                        delims1 :: OpenDelimiterState
                        delims1 = updateOpenDelimsForText delims pending
                        delimsAfterOpenBrace :: OpenDelimiterState
                        delimsAfterOpenBrace = delims1 { openBrace = BraceInBase 0 }
                    in  if noBrace
                            then goLine runs noBouten noAngle True delimsAfterOpenBrace (u16Pos + 1) "" (Just '{') delta hadBouten ("{" : acc1) restAfterBrace
                            else case matchBraceRubyAt remTxt of
                                MatchFound (base, reading) afterClose ->
                                    let origTok :: Text
                                        origTok = "{" <> base <> "|" <> reading <> "}"
                                        tokU16 :: Int
                                        tokU16 = measureU16 origTok
                                        tokEndU16 :: Int
                                        tokEndU16 = u16Pos + tokU16
                                        outTok :: Text
                                        outTok =
                                            if inTargetRange u16Pos tokEndU16
                                                then onRuby delims1 mLast1 origTok base reading
                                                else origTok
                                        stepDelta :: Int
                                        stepDelta = measureU16 outTok - tokU16
                                        nextLast :: Maybe Char
                                        nextLast = maybe mLast1 (Just . snd) (Txt.unsnoc outTok)
                                        nextDelims :: OpenDelimiterState
                                        nextDelims = delimsAfterAtomicRuby delims1 outTok
                                        nextRuns :: BacktickRuns
                                        nextRuns = decrementBacktickRuns reading runs
                                    in  goLine nextRuns noBouten noAngle noBrace nextDelims tokEndU16 "" nextLast (delta + stepDelta) hadBouten (outTok : acc1) afterClose
                                MatchRejected ->
                                    goLine runs noBouten noAngle noBrace delimsAfterOpenBrace (u16Pos + 1) "" (Just '{') delta hadBouten ("{" : acc1) restAfterBrace
                                MatchUnclosedEof ->
                                    goLine runs noBouten noAngle True delimsAfterOpenBrace (u16Pos + 1) "" (Just '{') delta hadBouten ("{" : acc1) restAfterBrace
                Just (ch, rest) ->
                    let (plain, nextRem) = Txt.break isScanSpecial rest
                        chunk :: Text
                        chunk = Txt.cons ch plain
                        chunkU16 :: Int
                        chunkU16 = measureU16 chunk
                        nextPending :: Text
                        nextPending = pending <> chunk
                        keepLen :: Int
                        keepLen = maxRubyBaseLength + 1
                    in  -- 長大な生テキスト塊は末尾 (maxRubyBaseLength + 1) 文字のみ保持して先行部をフラッシュする。
                        -- 65 文字残すことで「64 文字上限以内か・超過か」の判定精度を完全に維持しつつメモリと走査を定数化する。
                        if Txt.compareLength nextPending 256 == GT
                            then
                                let keepTail :: Text
                                    keepTail = Txt.takeEnd keepLen nextPending
                                    flushHead :: Text
                                    flushHead = Txt.dropEnd keepLen nextPending
                                    mLastNext :: Maybe Char
                                    mLastNext = currentPrevChar flushHead mLast
                                    nextDelims :: OpenDelimiterState
                                    nextDelims = updateOpenDelimsForText delims flushHead
                                in  goLine runs noBouten noAngle noBrace nextDelims (u16Pos + chunkU16) keepTail mLastNext delta hadBouten (flushHead : acc) nextRem
                            else
                                goLine runs noBouten noAngle noBrace delims (u16Pos + chunkU16) nextPending mLast delta hadBouten acc nextRem

    isScanSpecial :: Char -> Bool
    isScanSpecial c =
        c == '\\' || c == '`' || c == '《' || c == '｜' || c == '|' || c == '{'

    isEscapableInlineChar :: Char -> Bool
    isEscapableInlineChar c =
        (Char.isAscii c && (Char.isPunctuation c || Char.isSymbol c)) || isRubyEscapeChar c
