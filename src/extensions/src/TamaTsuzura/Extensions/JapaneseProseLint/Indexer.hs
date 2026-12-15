{-# LANGUAGE BangPatterns          #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 日本語文章校正向けの行・保護区間インデクサ（YAML Frontmatter・コードフェンス・
-- インラインコード・URL・HTML コメントを除外し、UTF-16 オフセットと 1 始まり行・列を厳密追跡する）。
module TamaTsuzura.Extensions.JapaneseProseLint.Indexer
    ( buildIndexedLines
    ) where

import qualified Data.Char                                    as Char
import qualified Data.IntMap.Strict                           as IntMap
import           Data.Text                                    (Text)
import qualified Data.Text                                    as Txt
import           TamaTsuzura.Extensions.Internal
    ( BacktickRuns
    , FenceState
    , charUtf16Units
    , consumeBacktickRun
    , countBacktickRuns
    , decrementBacktickRuns
    , isClosingFence
    , isThematicBreak
    , matchExactBacktickSpan
    , parseOpeningFence
    , splitLeadingFrontmatter
    , utf16Length
    )
import           TamaTsuzura.Extensions.JapaneseProseLint.Types
    ( IndexedLine(..)
    , ProseSegment(..)
    )

-- | LF 正規化済み本文を走査し、各行の UTF-16 オフセット・保護スキップ属性および非保護セグメント列を構築する。
buildIndexedLines :: Bool -> Text -> [IndexedLine]
buildIndexedLines isMd normalized =
    let rawLines :: [Text]
        rawLines = Txt.splitOn "\n" normalized

        fmSkipCount :: Int
        fmSkipCount =
            if isMd
                then case splitLeadingFrontmatter rawLines of
                    Just (fmLines, _) -> length fmLines
                    Nothing           -> 0
                else 0

        lastCommentCloseLine :: Int
        lastCommentCloseLine =
            if isMd
                then foldl' (\ !best (ln, l) -> if "-->" `Txt.isInfixOf` l then ln else best) 0 (zip [1 :: Int ..] rawLines)
                else 0
    in  go 1 0 Nothing False fmSkipCount lastCommentCloseLine rawLines
  where
    go :: Int -> Int -> Maybe FenceState -> Bool -> Int -> Int -> [Text] -> [IndexedLine]
    go _ _ _ _ _ _ [] = []
    go !lnNo !u16Start mFence inHtmlComment !fmRemain !lastCloseLn (ln : rest) =
        let nextU16 :: Int
            nextU16 = u16Start + utf16Length ln + 1
        in  if fmRemain > 0
                then IndexedLine lnNo u16Start ln True True []
                    : go (lnNo + 1) nextU16 mFence inHtmlComment (fmRemain - 1) lastCloseLn rest
                else if isMd
                    then case mFence of
                        Just fence ->
                            let nextFence :: Maybe FenceState
                                nextFence = if isClosingFence fence ln then Nothing else Just fence
                            in  IndexedLine lnNo u16Start ln True True []
                                    : go (lnNo + 1) nextU16 nextFence inHtmlComment 0 lastCloseLn rest
                        Nothing -> case parseOpeningFence ln of
                            Just newFence ->
                                IndexedLine lnNo u16Start ln True True []
                                    : go (lnNo + 1) nextU16 (Just newFence) inHtmlComment 0 lastCloseLn rest
                            Nothing ->
                                let hasLaterClose :: Bool
                                    hasLaterClose = lnNo < lastCloseLn
                                    (nextInComment, segs) = extractMarkdownLineSegments lnNo u16Start inHtmlComment hasLaterClose ln
                                    skipProse :: Bool
                                    skipProse = isMarkdownStructuralLine ln || null segs
                                in  IndexedLine lnNo u16Start ln False skipProse segs
                                        : go (lnNo + 1) nextU16 Nothing nextInComment 0 lastCloseLn rest
                    else
                        let segs :: [ProseSegment]
                            segs = extractPlainLineSegments lnNo u16Start ln
                            skipProse :: Bool
                            skipProse = Txt.null (Txt.strip ln)
                        in  IndexedLine lnNo u16Start ln False skipProse segs
                                : go (lnNo + 1) nextU16 Nothing False 0 lastCloseLn rest

isMarkdownStructuralLine :: Text -> Bool
isMarkdownStructuralLine ln =
    let s :: Text
        s = Txt.strip ln
    in  Txt.null s
            || isThematicBreak ln
            || isAtxHeading s
            || isTableLine s
            || isBlockquoteLine s
            || isListLine s
            || isRefDefLine s
            || s == "[TOC]"
            || s == "[[_TOC_]]"
  where
    isAtxHeading :: Text -> Bool
    isAtxHeading t =
        let (hashes, afterH) = Txt.span (== '#') t
            hLen :: Int
            hLen = Txt.length hashes
        in  hLen >= 1 && hLen <= 6 && (Txt.null afterH || Txt.isPrefixOf " " afterH || Txt.isPrefixOf "\t" afterH)

    isTableLine :: Text -> Bool
    isTableLine t = Txt.isPrefixOf "|" t || (Txt.isInfixOf "|" t && Txt.all (\ c -> c `elem` ("|-: \t" :: String)) t)

    isBlockquoteLine :: Text -> Bool
    isBlockquoteLine = Txt.isPrefixOf ">"

    isListLine :: Text -> Bool
    isListLine t = case Txt.uncons t of
        Just (c, rest) | c == '-' || c == '*' || c == '+' ->
            Txt.isPrefixOf " " rest || Txt.isPrefixOf "\t" rest
        _ ->
            let (digits, afterD) = Txt.span Char.isDigit t
            in  not (Txt.null digits) && (Txt.isPrefixOf ". " afterD || Txt.isPrefixOf ") " afterD)

    isRefDefLine :: Text -> Bool
    isRefDefLine t = case Txt.stripPrefix "[" t of
        Nothing -> False
        Just afterOpen ->
            let (lbl, rest) = Txt.break (\ c -> c == ']' || c == '[') (Txt.take 256 afterOpen)
            in  not (Txt.null (Txt.strip lbl)) && Txt.isPrefixOf "]:" rest

extractPlainLineSegments :: Int -> Int -> Text -> [ProseSegment]
extractPlainLineSegments lnNo u16Start ln =
    snd (scanUnprotected False False lnNo u16Start 1 IntMap.empty [] ln)

extractMarkdownLineSegments :: Int -> Int -> Bool -> Bool -> Text -> (Bool, [ProseSegment])
extractMarkdownLineSegments lnNo u16Start inComment hasLaterClose ln
    | inComment =
        let (beforeClose, closeRest) = Txt.breakOn "-->" ln
        in  if Txt.null closeRest
                then (True, [])
                else
                    let skipped :: Text
                        skipped = beforeClose <> "-->"
                        afterClose :: Text
                        afterClose = Txt.drop 3 closeRest
                        nextU16 :: Int
                        nextU16 = u16Start + utf16Length skipped
                        nextCol :: Int
                        nextCol = 1 + Txt.length skipped
                    in  scanUnprotected True hasLaterClose lnNo nextU16 nextCol (countBacktickRuns afterClose) [] afterClose
    | otherwise =
        scanUnprotected True hasLaterClose lnNo u16Start 1 (countBacktickRuns ln) [] ln

-- | チャンク分割 (@Txt.break@) ベースで保護対象（インラインコード・HTML コメント・URL）を除外し、
-- '[Char]' を経由せずに直接 'ProseSegment' 列を構築する。
scanUnprotected ::
       Bool
    -> Bool
    -> Int
    -> Int
    -> Int
    -> BacktickRuns
    -> [ProseSegment]
    -> Text
    -> (Bool, [ProseSegment])
scanUnprotected isMd hasLaterClose lnNo = go [] 0 0
  where
    isStopChar :: Char -> Bool
    isStopChar ch
        | isMd      = ch == '`' || ch == '<' || ch == 'h'
        | otherwise = ch == 'h'

    flushBuf :: [Text] -> Int -> Int -> [ProseSegment] -> [ProseSegment]
    flushBuf []       _      _      acc = acc
    flushBuf [single] segU16 segCol acc =
        ProseSegment lnNo segU16 segCol single : acc
    flushBuf revBuf   segU16 segCol acc =
        ProseSegment lnNo segU16 segCol (Txt.concat (reverse revBuf)) : acc

    go ::
           [Text]
        -> Int
        -> Int
        -> Int
        -> Int
        -> BacktickRuns
        -> [ProseSegment]
        -> Text
        -> (Bool, [ProseSegment])
    go buf !bufU16 !bufCp !u16 !col !runs acc remTxt
        | Txt.null remTxt =
            (False, reverse (flushBuf buf (u16 - bufU16) (col - bufCp) acc))
        | otherwise =
            let (plain, rest) = Txt.break isStopChar remTxt
            in  if not (Txt.null plain)
                    then
                        let pU16 :: Int
                            pU16 = utf16Length plain
                            pCp :: Int
                            pCp = Txt.length plain
                        in  handleStop (plain : buf) (bufU16 + pU16) (bufCp + pCp) (u16 + pU16) (col + pCp) runs acc rest
                    else
                        handleStop buf bufU16 bufCp u16 col runs acc rest

    handleStop ::
           [Text]
        -> Int
        -> Int
        -> Int
        -> Int
        -> BacktickRuns
        -> [ProseSegment]
        -> Text
        -> (Bool, [ProseSegment])
    handleStop buf !bufU16 !bufCp !u16 !col !runs acc remTxt
        | Txt.null remTxt =
            (False, reverse (flushBuf buf (u16 - bufU16) (col - bufCp) acc))
        | isMd && Txt.isPrefixOf "`" remTxt =
            let (ticks, afterTicks) = Txt.span (== '`') remTxt
                tLen :: Int
                tLen = Txt.length ticks
                runsAfterOpen :: BacktickRuns
                runsAfterOpen = consumeBacktickRun tLen runs
            in  case matchExactBacktickSpan tLen runsAfterOpen afterTicks of
                    Just (codeBody, restAfter, nextRuns) ->
                        let acc1 :: [ProseSegment]
                            acc1 = flushBuf buf (u16 - bufU16) (col - bufCp) acc
                            bodyU16 :: Int
                            bodyU16 = utf16Length codeBody
                            bodyCp :: Int
                            bodyCp = Txt.length codeBody
                            skipU16 :: Int
                            skipU16 = tLen + bodyU16 + tLen
                            skipCp :: Int
                            skipCp = tLen + bodyCp + tLen
                        in  go [] 0 0 (u16 + skipU16) (col + skipCp) nextRuns acc1 restAfter
                    Nothing ->
                        go (ticks : buf) (bufU16 + tLen) (bufCp + tLen) (u16 + tLen) (col + tLen) runsAfterOpen acc afterTicks
        | isMd && Txt.isPrefixOf "<!--" remTxt =
            let afterOpen :: Text
                afterOpen = Txt.drop 4 remTxt
                (beforeClose, closeRest) = Txt.breakOn "-->" afterOpen
            in  if Txt.null closeRest
                    then if hasLaterClose
                        then (True, reverse (flushBuf buf (u16 - bufU16) (col - bufCp) acc))
                        else go ("<!--" : buf) (bufU16 + 4) (bufCp + 4) (u16 + 4) (col + 4) runs acc afterOpen
                    else
                        let acc1 :: [ProseSegment]
                            acc1 = flushBuf buf (u16 - bufU16) (col - bufCp) acc
                            skipped :: Text
                            skipped = "<!--" <> beforeClose <> "-->"
                            afterClose :: Text
                            afterClose = Txt.drop 3 closeRest
                            skipU16 :: Int
                            skipU16 = utf16Length skipped
                            skipCp :: Int
                            skipCp = Txt.length skipped
                        in  go [] 0 0 (u16 + skipU16) (col + skipCp) (decrementBacktickRuns skipped runs) acc1 afterClose
        | Txt.isPrefixOf "https://" remTxt || Txt.isPrefixOf "http://" remTxt =
            let (urlTxt, restAfter) = Txt.break isUrlStopChar remTxt
                acc1 :: [ProseSegment]
                acc1 = flushBuf buf (u16 - bufU16) (col - bufCp) acc
                nextRuns :: BacktickRuns
                nextRuns = if isMd then decrementBacktickRuns urlTxt runs else runs
                urlU16 :: Int
                urlU16 = utf16Length urlTxt
                urlCp :: Int
                urlCp = Txt.length urlTxt
            in  go [] 0 0 (u16 + urlU16) (col + urlCp) nextRuns acc1 restAfter
        | otherwise = case Txt.uncons remTxt of
            Nothing ->
                (False, reverse (flushBuf buf (u16 - bufU16) (col - bufCp) acc))
            Just (ch, restAfter) ->
                let w :: Int
                    w = charUtf16Units ch
                in  go (Txt.singleton ch : buf) (bufU16 + w) (bufCp + 1) (u16 + w) (col + 1) runs acc restAfter

    isUrlStopChar :: Char -> Bool
    isUrlStopChar ch =
        Char.isSpace ch
            || ch `elem` (">)]\"'`」』）】〉》、。" :: String)
