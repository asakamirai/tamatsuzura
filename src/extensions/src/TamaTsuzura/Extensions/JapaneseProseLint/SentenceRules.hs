{-# LANGUAGE BangPatterns          #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 日本語文章校正の段落・文単位ルール群（長文警告・文末連続警告）。
module TamaTsuzura.Extensions.JapaneseProseLint.SentenceRules
    ( checkParagraphSentences
    ) where

import qualified Data.Char                                    as Char
import           Data.Maybe                                   (fromMaybe)
import           Data.Text                                    (Text)
import qualified Data.Text                                    as Txt
import           TamaTsuzura.Common.Ruby                      (stripRubyText)
import           TamaTsuzura.Common.Util                      (showInt)
import           TamaTsuzura.ExtensionApi
    ( DiagnosticRange(..)
    , DiagnosticSeverity(..)
    , ExtensionDiagnostic(..)
    , jaEnText
    )
import           TamaTsuzura.Extensions.Internal
    ( charUtf16Units
    , formatCountEn
    , utf16Length
    )
import           TamaTsuzura.Extensions.JapaneseProseLint.Types
    ( IndexedLine(..)
    , ProseLintOptions(..)
    , ProseSegment(..)
    , maxProseDiagnostics
    )

data SentenceSpan = SentenceSpan
    { ssStartLine  :: !Int
    , ssStartCol   :: !Int
    , ssStartUtf16 :: !Int
    , ssEndUtf16   :: !Int
    , ssText       :: !Text
    , ssHasKuten   :: !Bool
    , ssEndLine    :: !Int
    , ssEndCol     :: !Int
    } deriving (Eq, Show)

sentenceEndingClasses :: [Text]
sentenceEndingClasses =
    [ "だった"
    , "ている"
    , "ていた"
    , "でした"
    , "ました"
    , "です"
    , "ます"
    , "ない"
    , "た"
    , "だ"
    ]

-- | 各段落の文を抽出し、長文警告 (@long-sentence@) および文末連続警告 (@repeated-sentence-ending@) を収集する。
checkParagraphSentences :: ProseLintOptions -> [IndexedLine] -> [ExtensionDiagnostic]
checkParagraphSentences opts indexed =
    let (revLong, revRep) = goParagraphs 0 [] 0 [] (splitProseParagraphs indexed)
    in  reverse revLong <> reverse revRep
  where
    splitProseParagraphs :: [IndexedLine] -> [[IndexedLine]]
    splitProseParagraphs [] = []
    splitProseParagraphs ls =
        let rest1 :: [IndexedLine]
            rest1 = dropWhile (\ il -> il.ilSkipAll || il.ilSkipProse) ls
        in  case rest1 of
                [] -> []
                _  ->
                    let (para, afterPara) = break (\ il -> il.ilSkipAll || il.ilSkipProse) rest1
                    in  para : splitProseParagraphs afterPara

    goParagraphs ::
           Int
        -> [ExtensionDiagnostic]
        -> Int
        -> [ExtensionDiagnostic]
        -> [[IndexedLine]]
        -> ([ExtensionDiagnostic], [ExtensionDiagnostic])
    goParagraphs !_ revLong !_ revRep [] = (revLong, revRep)
    goParagraphs !longCnt revLong !repCnt revRep (para : moreParas)
        | longCnt >= maxProseDiagnostics && repCnt >= maxProseDiagnostics =
            (revLong, revRep)
        | otherwise =
            let sentences :: [SentenceSpan]
                sentences = extractSentencesFromParagraph para

                (nextLongCnt, nextRevLong) =
                    if longCnt < maxProseDiagnostics
                        then collectLongSentences opts.maxSentenceChars longCnt revLong sentences
                        else (longCnt, revLong)

                (nextRepCnt, nextRevRep) =
                    if repCnt < maxProseDiagnostics
                        then collectRepeatedEndings opts.maxConsecutiveEndings repCnt revRep sentences
                        else (repCnt, revRep)
            in  goParagraphs nextLongCnt nextRevLong nextRepCnt nextRevRep moreParas

    -- | 4-タプル文字展開を行わず、'[ProseSegment]' から直接 'Txt.break' ベースで文境界を抽出する。
    extractSentencesFromParagraph :: [IndexedLine] -> [SentenceSpan]
    extractSentencesFromParagraph paraLines =
        let segs :: [ProseSegment]
            segs = concatMap (.ilSegments) paraLines
        in  reverse (walkSegs 0 Nothing (0, 0, 0) [] [] segs)
      where
        isQuoteOpen :: Char -> Bool
        isQuoteOpen c = c == '「' || c == '『' || c == '（'

        isQuoteClose :: Char -> Bool
        isQuoteClose c = c == '」' || c == '』' || c == '）'

        isSentenceStop :: Char -> Bool
        isSentenceStop c =
            c == '。' || isQuoteOpen c || isQuoteClose c

        buildChunkText :: [Text] -> Text
        buildChunkText [single] = single
        buildChunkText revCs    = Txt.concat (reverse revCs)

        walkSegs ::
               Int
            -> Maybe (Int, Int, Int)
            -> (Int, Int, Int)
            -> [Text]
            -> [SentenceSpan]
            -> [ProseSegment]
            -> [SentenceSpan]
        walkSegs !_ mStart (eLn, eCol, eEndU16) revChunks accSpans [] =
            case mStart of
                Just (sLn, sCol, sU16)
                    | not (null revChunks) ->
                        let txt :: Text
                            txt = buildChunkText revChunks
                        in  if Txt.null (Txt.strip txt)
                                then accSpans
                                else SentenceSpan sLn sCol sU16 eEndU16 txt False eLn eCol : accSpans
                _ -> accSpans
        walkSegs !qDepth mStart lastEnd revChunks accSpans (seg : moreSegs) =
            walkText seg.segLine seg.segStartUtf16 seg.segStartCol seg.segText qDepth mStart lastEnd revChunks accSpans moreSegs

        walkText ::
               Int
            -> Int
            -> Int
            -> Text
            -> Int
            -> Maybe (Int, Int, Int)
            -> (Int, Int, Int)
            -> [Text]
            -> [SentenceSpan]
            -> [ProseSegment]
            -> [SentenceSpan]
        walkText lnNo !u16 !col remTxt !qDepth mStart lastEnd revChunks accSpans moreSegs
            | Txt.null remTxt =
                walkSegs qDepth mStart lastEnd revChunks accSpans moreSegs
            | Nothing <- mStart =
                let (leadSpaces, afterSpaces) = Txt.span Char.isSpace remTxt
                in  if Txt.null afterSpaces
                        then walkSegs qDepth Nothing lastEnd [] accSpans moreSegs
                        else
                            let !nextU16 = if Txt.null leadSpaces then u16 else u16 + utf16Length leadSpaces
                                !nextCol = if Txt.null leadSpaces then col else col + Txt.length leadSpaces
                            in  walkText lnNo nextU16 nextCol afterSpaces qDepth (Just (lnNo, nextCol, nextU16)) lastEnd [] accSpans moreSegs
            | Just startPos@(sLn, sCol, sU16) <- mStart =
                let (plain, rest) = Txt.break isSentenceStop remTxt
                in  if not (Txt.null plain)
                        then
                            let !pU16 = utf16Length plain
                                !pCp = Txt.length plain
                                !endU16 = u16 + pU16
                                !endCol = col + pCp - 1
                                !nextLast = (lnNo, endCol, endU16)
                                nextChunks :: [Text]
                                nextChunks = plain : revChunks
                            in  walkText lnNo endU16 (col + pCp) rest qDepth (Just startPos) nextLast nextChunks accSpans moreSegs
                        else case Txt.uncons rest of
                            Nothing ->
                                walkSegs qDepth (Just startPos) lastEnd revChunks accSpans moreSegs
                            Just (ch, afterCh) ->
                                let !w = charUtf16Units ch
                                    !endU16 = u16 + w
                                    !nextDepth
                                        | isQuoteOpen ch                = qDepth + 1
                                        | isQuoteClose ch && qDepth > 0 = qDepth - 1
                                        | otherwise                     = qDepth
                                    nextChunks :: [Text]
                                    nextChunks = Txt.singleton ch : revChunks
                                in  if ch == '。' && nextDepth == 0
                                        then
                                            let txt :: Text
                                                txt = buildChunkText nextChunks
                                                spanItem :: SentenceSpan
                                                spanItem = SentenceSpan sLn sCol sU16 endU16 txt True lnNo col
                                            in  walkText lnNo endU16 (col + 1) afterCh 0 Nothing (0, 0, 0) [] (spanItem : accSpans) moreSegs
                                        else
                                            walkText lnNo endU16 (col + 1) afterCh nextDepth (Just startPos) (lnNo, col, endU16) nextChunks accSpans moreSegs

    collectLongSentences ::
           Int
        -> Int
        -> [ExtensionDiagnostic]
        -> [SentenceSpan]
        -> (Int, [ExtensionDiagnostic])
    collectLongSentences threshold = goLong
      where
        goLong :: Int -> [ExtensionDiagnostic] -> [SentenceSpan] -> (Int, [ExtensionDiagnostic])
        goLong !cnt acc [] = (cnt, acc)
        goLong !cnt acc (sp : rest)
            | cnt >= maxProseDiagnostics = (cnt, acc)
            | Txt.compareLength sp.ssText threshold /= GT =
                goLong cnt acc rest
            | otherwise =
                let cleaned :: Text
                    cleaned
                        | Txt.any (\ c -> c == '《' || c == '{') sp.ssText =
                            stripRubyText True sp.ssText
                        | otherwise = sp.ssText

                    charCnt :: Int
                    charCnt = Txt.foldl' (\ !n ch -> if Char.isSpace ch then n else n + 1) 0 cleaned
                in  if charCnt > threshold
                        then
                            let diag :: ExtensionDiagnostic
                                diag = ExtensionDiagnostic
                                    { ruleId   = "long-sentence"
                                    , severity = DiagInfo
                                    , range    = DiagnosticRange sp.ssStartUtf16 sp.ssEndUtf16 sp.ssStartLine sp.ssStartCol
                                    , message  = jaEnText
                                        ("1文が " <> showInt charCnt <> " 文字あります（しきい値: " <> showInt threshold <> " 文字）。文の分割を検討してください。")
                                        ("Sentence is " <> formatCountEn charCnt "character" "characters" <> " long (threshold: " <> showInt threshold <> "). Consider splitting it.")
                                    , quickFix = Nothing
                                    }
                            in  goLong (cnt + 1) (diag : acc) rest
                        else goLong cnt acc rest

    collectRepeatedEndings ::
           Int
        -> Int
        -> [ExtensionDiagnostic]
        -> [SentenceSpan]
        -> (Int, [ExtensionDiagnostic])
    collectRepeatedEndings threshold = goRep Nothing 0
      where
        goRep ::
               Maybe Text
            -> Int
            -> Int
            -> [ExtensionDiagnostic]
            -> [SentenceSpan]
            -> (Int, [ExtensionDiagnostic])
        goRep _ _ !cnt acc [] = (cnt, acc)
        goRep prevEnd !runLen !cnt acc (sp : rest)
            | cnt >= maxProseDiagnostics = (cnt, acc)
            | otherwise = case classifyEnding sp of
                Nothing -> goRep Nothing 0 cnt acc rest
                Just endCls ->
                    let !nextRun = if prevEnd == Just endCls then runLen + 1 else 1
                    in  if nextRun >= threshold
                            then
                                let endLabel :: Text
                                    endLabel = endCls <> "。"
                                    endU16Len :: Int
                                    endU16Len = utf16Length endLabel
                                    endStartU16 :: Int
                                    endStartU16 = max sp.ssStartUtf16 (sp.ssEndUtf16 - endU16Len)
                                    endStartCol :: Int
                                    endStartCol = max 1 (sp.ssEndCol - Txt.length endCls)
                                    diag :: ExtensionDiagnostic
                                    diag = ExtensionDiagnostic
                                        { ruleId   = "repeated-sentence-ending"
                                        , severity = DiagWarning
                                        , range    = DiagnosticRange endStartU16 sp.ssEndUtf16 sp.ssEndLine endStartCol
                                        , message  = jaEnText
                                            ("文末「" <> endLabel <> "」が " <> showInt nextRun <> " 回連続しています。語尾に変化をつけることを検討してください。")
                                            ("Sentence ending \"" <> endLabel <> "\" repeats " <> formatCountEn nextRun "time" "times" <> " in a row. Consider varying sentence endings.")
                                        , quickFix = Nothing
                                        }
                                in  goRep (Just endCls) nextRun (cnt + 1) (diag : acc) rest
                            else
                                goRep (Just endCls) nextRun cnt acc rest

        classifyEnding :: SentenceSpan -> Maybe Text
        classifyEnding sp
            | not sp.ssHasKuten = Nothing
            | otherwise =
                let beforeKuten :: Text
                    beforeKuten = fromMaybe sp.ssText (Txt.stripSuffix "。" (Txt.stripEnd sp.ssText))
                in  matchEndingClass sentenceEndingClasses beforeKuten

        matchEndingClass :: [Text] -> Text -> Maybe Text
        matchEndingClass [] _ = Nothing
        matchEndingClass (cls : more) t
            | Txt.isSuffixOf cls t = Just cls
            | otherwise            = matchEndingClass more t
