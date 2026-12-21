{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings   #-}

-- | Markdown 文書からのライブアウトライン見出し抽出、軽量見出しスキャン、
-- 見出しアンカー存在判定およびカーソル追従アクティブ見出し算出。
module TamaTsuzura.Client.Markdown.Outline
    ( extractOutlineHeadings
    , extractOutlineHeadingsFast
    , hasHeadingAnchorInBlocks
    , activeOutlineHeadingIndex
    ) where

import qualified Data.Map.Strict                           as Map
import           Data.Maybe                                (isJust, isNothing)
import           Data.Set                                  (Set)
import qualified Data.Set                                  as Set
import           Data.Text                                 (Text)
import qualified Data.Text                                 as Txt
import           TamaTsuzura.Client.Markdown.Ast
    ( FootnoteItem(..)
    , LocatedMarkdownBlock(..)
    , MarkdownBlock(..)
    , OutlineHeading(..)
    , inlinesPlainText
    , splitNormalizedLines
    )
import           TamaTsuzura.Client.Markdown.Parser
    ( ListKind
    , consumeHtmlCommentBlock
    , consumeHtmlCommentBlockCount
    , extractDocumentDefs
    , extractYamlFrontmatter
    , isBlockQuoteLine
    , isFenceClose
    , isSameListKind
    , isSameListLevel
    , isTableRowLine
    , isTocMarkerLine
    , maxListNestDepth
    , parseAtxHeading
    , parseCalloutHeader
    , parseFenceOpen
    , parseListLineHeader
    , parseTopLevelListHeader
    , skipTableStart
    , startsHtmlComment
    , stripQuotePrefix
    )
import           TamaTsuzura.Client.Markdown.Parser.Inline
    ( InlineParseEnv(..)
    , parseInlinesWithEnv
    )
import           TamaTsuzura.Common.Markdown.Slug
    ( assignUniqueSlug
    , toHeadingAnchorId
    )
import           TamaTsuzura.Common.Markdown.Syntax
    ( isThematicBreak
    , measureIndent
    )

-- | ソース行範囲付きブロック AST からトップレベル見出し一覧を抽出し、
-- プレビュー DOM (@renderLocatedMarkdownBlocksWithFullOptions@) と完全に同一の重複連番付きアンカー ID を付与する。
-- 引用ブロック ('MdBlockQuote') 内の見出しはアウトライン項目には含めないが、
-- プレビュー DOM との ID 一致を保つため使用済みスラグ集合へ反映する。
extractOutlineHeadings :: [LocatedMarkdownBlock] -> [OutlineHeading]
extractOutlineHeadings = go Set.empty
  where
    go :: Set Text -> [LocatedMarkdownBlock] -> [OutlineHeading]
    go _    []          = []
    go used (lb : rest) = case lb.block of
        MdHeading lvl inlines ->
            let plainTitle :: Text
                plainTitle = inlinesPlainText inlines

                (uniqueSlug, nextUsed) = assignUniqueSlug used plainTitle

                entry :: OutlineHeading
                entry = OutlineHeading
                    { level      = max 1 (min 6 lvl)
                    , title      = plainTitle
                    , anchorId   = toHeadingAnchorId uniqueSlug
                    , sourceLine = lb.startLine
                    }
            in  entry : go nextUsed rest
        MdBlockQuote innerBlocks ->
            go (consumeBlockSlugs used innerBlocks) rest
        MdCallout _ _ innerBlocks ->
            go (consumeBlockSlugs used innerBlocks) rest
        _ ->
            go used rest

    consumeBlockSlugs :: Set Text -> [MarkdownBlock] -> Set Text
    consumeBlockSlugs = foldl' stepSlug
      where
        stepSlug :: Set Text -> MarkdownBlock -> Set Text
        stepSlug acc (MdHeading _ inlines) =
            snd (assignUniqueSlug acc (inlinesPlainText inlines))
        stepSlug acc (MdBlockQuote inner) =
            consumeBlockSlugs acc inner
        stepSlug acc (MdCallout _ _ inner) =
            consumeBlockSlugs acc inner
        stepSlug acc _ =
            acc

-- | Markdown 本文からトップレベル見出し一覧を軽量スキャンで抽出する。
-- 段落・リスト・テーブル・コードブロック本体の AST 構築およびインラインパースを省略しつつ、
-- ブロック境界および引用ブロック内見出しのスラグ消費を @parseMarkdownLocated@ + 'extractOutlineHeadings' と
-- 完全に一致させる（編集モードでアウトラインパネルのみ開いている際の再計算負荷を低減する）。
extractOutlineHeadingsFast :: Text -> [OutlineHeading]
extractOutlineHeadingsFast input =
    let rawLines :: [Text]
        rawLines = splitNormalizedLines input

        (startLn, afterFmLines) = case extractYamlFrontmatter rawLines of
            Just (_, fmEnd, restLines) -> (fmEnd + 1, restLines)
            Nothing                    -> (1, rawLines)

        (refMap, fnDefMap, bodyLines) =
            if any (Txt.isInfixOf "]:") afterFmLines
                then extractDocumentDefs afterFmLines
                else (Map.empty, Map.empty, afterFmLines)

        parseEnv :: InlineParseEnv
        parseEnv = InlineParseEnv
            { refLinks     = refMap
            , footnoteKeys = Map.keysSet fnDefMap
            }
    in  fst (scanOutlineHeadings parseEnv True (any (Txt.isInfixOf "-->") bodyLines) startLn Set.empty bodyLines)
  where
    scanOutlineHeadings :: InlineParseEnv -> Bool -> Bool -> Int -> Set Text -> [Text] -> ([OutlineHeading], Set Text)
    scanOutlineHeadings _ _ _ _ used [] = ([], used)
    scanOutlineHeadings pEnv emitHeadings hasClose lineNo used (line : rest)
        | Txt.null (Txt.strip line) =
            let nextLn :: Int
                nextLn = lineNo + 1
            in  nextLn `seq` scanOutlineHeadings pEnv emitHeadings hasClose nextLn used rest
        | hasClose && startsHtmlComment line =
            case consumeHtmlCommentBlockCount True line rest of
                Just (consumed, afterComment) ->
                    let nextLn :: Int
                        nextLn = lineNo + consumed
                    in  nextLn `seq` scanOutlineHeadings pEnv emitHeadings True nextLn used afterComment
                Nothing ->
                    let (consumed, afterPara, _) = skipParagraphLinesCount False (line : rest)
                        nextLn :: Int
                        nextLn = lineNo + consumed
                    in  nextLn `seq` scanOutlineHeadings pEnv emitHeadings False nextLn used afterPara
        | Just (fenceChar, fenceLen, _) <- parseFenceOpen line =
            let (bodyPlusClose, afterFence) = skipFencedCodeCount fenceChar fenceLen rest
                nextLn :: Int
                nextLn = lineNo + bodyPlusClose + 1
            in  nextLn `seq` scanOutlineHeadings pEnv emitHeadings hasClose nextLn used afterFence
        | isThematicBreak line || isTocMarkerLine line =
            let nextLn :: Int
                nextLn = lineNo + 1
            in  nextLn `seq` scanOutlineHeadings pEnv emitHeadings hasClose nextLn used rest
        | Just (lvl, headingBody) <- parseAtxHeading line =
            let nextLn :: Int
                nextLn = lineNo + 1
                plainTitle :: Text
                plainTitle = inlinesPlainText (parseInlinesWithEnv pEnv True headingBody)
                (uniqueSlug, nextUsed) = assignUniqueSlug used plainTitle
            in  nextLn `seq`
                    if emitHeadings
                        then
                            let entry :: OutlineHeading
                                entry = OutlineHeading
                                    { level      = max 1 (min 6 lvl)
                                    , title      = plainTitle
                                    , anchorId   = toHeadingAnchorId uniqueSlug
                                    , sourceLine = lineNo
                                    }
                                (more, finalUsed) = scanOutlineHeadings pEnv True hasClose nextLn nextUsed rest
                            in  (entry : more, finalUsed)
                        else scanOutlineHeadings pEnv False hasClose nextLn nextUsed rest
        | isBlockQuoteLine line =
            let (quoteLines, afterQuote) = span isBlockQuoteLine (line : rest)
                nextLn :: Int
                nextLn = lineNo + length quoteLines
                stripped :: [Text]
                stripped = map stripQuotePrefix quoteLines
                innerStripped :: [Text]
                innerStripped = case stripped of
                    (firstQ : restQ) | isJust (parseCalloutHeader firstQ) -> restQ
                    other                                                 -> other
                (_, nextUsed) = scanOutlineHeadings pEnv False (any (Txt.isInfixOf "-->") innerStripped) 1 used innerStripped
            in  nextLn `seq` scanOutlineHeadings pEnv emitHeadings hasClose nextLn nextUsed afterQuote
        | Just afterHeader <- skipTableStart line rest =
            let (rowLines, afterTable) = span isTableRowLine afterHeader
                nextLn :: Int
                nextLn = lineNo + 2 + length rowLines
            in  nextLn `seq` scanOutlineHeadings pEnv emitHeadings hasClose nextLn used afterTable
        | Just (ind, kind) <- parseTopLevelListHeader line =
            let (consumed, afterList, nextHc) = skipListBlockCount hasClose 0 ind kind rest
                nextLn :: Int
                nextLn = lineNo + consumed
            in  nextLn `seq` scanOutlineHeadings pEnv emitHeadings nextHc nextLn used afterList
        | otherwise =
            let (consumed, afterPara, nextHc) = skipParagraphLinesCount hasClose (line : rest)
                nextLn :: Int
                nextLn = lineNo + consumed
            in  nextLn `seq` scanOutlineHeadings pEnv emitHeadings nextHc nextLn used afterPara

    skipFencedCodeCount :: Char -> Int -> [Text] -> (Int, [Text])
    skipFencedCodeCount fenceChar fenceLen = goSkip (0 :: Int)
      where
        goSkip :: Int -> [Text] -> (Int, [Text])
        goSkip n [] = (n, [])
        goSkip n (l : ls)
            | isFenceClose fenceChar fenceLen l = (n + 1, ls)
            | otherwise =
                let nextN :: Int
                    nextN = n + 1
                in  nextN `seq` goSkip nextN ls

    skipParagraphLinesCount :: Bool -> [Text] -> (Int, [Text], Bool)
    skipParagraphLinesCount hc [] = (0, [], hc)
    skipParagraphLinesCount initHasClose (_ : rest) = goPara initHasClose (1 :: Int) rest
      where
        goPara :: Bool -> Int -> [Text] -> (Int, [Text], Bool)
        goPara hc n [] = (n, [], hc)
        goPara hc n (l : ls)
            | hc && startsHtmlComment l =
                case consumeHtmlCommentBlock True l ls of
                    Just _  -> (n, l : ls, True)
                    Nothing ->
                        if startsNewBlockFast False l ls
                            then (n, l : ls, False)
                            else
                                let nextN :: Int
                                    nextN = n + 1
                                in  nextN `seq` goPara False nextN ls
            | startsNewBlockFast hc l ls = (n, l : ls, hc)
            | otherwise =
                let nextN :: Int
                    nextN = n + 1
                in  nextN `seq` goPara hc nextN ls

    startsNewBlockFast :: Bool -> Text -> [Text] -> Bool
    startsNewBlockFast hc l ls =
        Txt.null (Txt.strip l)
            || isJust (consumeHtmlCommentBlock hc l ls)
            || isJust (parseFenceOpen l)
            || isThematicBreak l
            || isTocMarkerLine l
            || isJust (parseAtxHeading l)
            || isBlockQuoteLine l
            || isJust (skipTableStart l ls)
            || isJust (parseTopLevelListHeader l)

    skipListBlockCount :: Bool -> Int -> Int -> ListKind -> [Text] -> (Int, [Text], Bool)
    skipListBlockCount hasClose depth firstIndent firstKind rest =
        let (contCount, afterCont, hc1) = skipListContLines hasClose firstIndent rest
            (childConsumed, afterChildren, hc2) = skipChildLists hc1 depth firstIndent afterCont
            (moreConsumed, afterList, hc3) = skipListItems hc2 depth firstIndent firstKind afterChildren
            totalConsumed :: Int
            totalConsumed = 1 + contCount + childConsumed + moreConsumed
        in  totalConsumed `seq` (totalConsumed, afterList, hc3)

    skipListContLines :: Bool -> Int -> [Text] -> (Int, [Text], Bool)
    skipListContLines initHc itemIndent = goCont initHc (0 :: Int)
      where
        goCont :: Bool -> Int -> [Text] -> (Int, [Text], Bool)
        goCont hc n [] = (n, [], hc)
        goCont hc n (l : ls)
            | hc && startsHtmlComment l =
                case consumeHtmlCommentBlock True l ls of
                    Just _  -> (n, l : ls, True)
                    Nothing ->
                        if isListContFast False itemIndent l ls
                            then
                                let nextN :: Int
                                    nextN = n + 1
                                in  nextN `seq` goCont False nextN ls
                            else (n, l : ls, False)
            | isListContFast hc itemIndent l ls =
                let nextN :: Int
                    nextN = n + 1
                in  nextN `seq` goCont hc nextN ls
            | otherwise = (n, l : ls, hc)

        isListContFast :: Bool -> Int -> Text -> [Text] -> Bool
        isListContFast hc baseInd l ls =
            let (ind, stripped) = measureIndent l
            in  ind > baseInd
                    && not (Txt.null (Txt.strip l))
                    && isNothing (consumeHtmlCommentBlock hc l ls)
                    && isNothing (parseListLineHeader l)
                    && isNothing (parseFenceOpen l)
                    && not (ind >= baseInd + 2 && isJust (parseFenceOpen stripped))
                    && not (isThematicBreak l)
                    && isNothing (parseAtxHeading l)
                    && not (isBlockQuoteLine l)
                    && isNothing (skipTableStart l ls)

    skipListItems :: Bool -> Int -> Int -> ListKind -> [Text] -> (Int, [Text], Bool)
    skipListItems initHc depth baseIndent targetKind = goItems initHc (0 :: Int)
      where
        goItems :: Bool -> Int -> [Text] -> (Int, [Text], Bool)
        goItems hc consumed [] = (consumed, [], hc)
        goItems hc consumed (l : ls)
            | Txt.null (Txt.strip l) =
                let (blanks, afterBlanks) = span (Txt.null . Txt.strip) ls
                in  case afterBlanks of
                        (nextL : _) -> case parseListLineHeader nextL of
                            Just (ind, kind)
                                | isSameListLevel depth baseIndent ind && isSameListKind targetKind kind ->
                                    let nextConsumed :: Int
                                        nextConsumed = consumed + 1 + length blanks
                                    in  nextConsumed `seq` goItems hc nextConsumed afterBlanks
                            _ -> (consumed, l : ls, hc)
                        [] -> (consumed, l : ls, hc)
            | otherwise = case parseListLineHeader l of
                Just (ind, kind)
                    | isSameListLevel depth baseIndent ind && isSameListKind targetKind kind ->
                        let (contCount, afterCont, hc1) = skipListContLines hc ind ls
                            (childConsumed, afterChildren, hc2) = skipChildLists hc1 depth baseIndent afterCont
                            nextConsumed :: Int
                            nextConsumed = consumed + 1 + contCount + childConsumed
                        in  nextConsumed `seq` goItems hc2 nextConsumed afterChildren
                _ -> (consumed, l : ls, hc)

    skipChildLists :: Bool -> Int -> Int -> [Text] -> (Int, [Text], Bool)
    skipChildLists hasClose depth parentIndent remainingLines
        | depth >= maxListNestDepth = (0, remainingLines, hasClose)
        | otherwise                 = goChild hasClose (0 :: Int) remainingLines
      where
        goChild :: Bool -> Int -> [Text] -> (Int, [Text], Bool)
        goChild hc consumed [] = (consumed, [], hc)
        goChild hc consumed (l : ls)
            | Txt.null (Txt.strip l) =
                let (blanks, afterBlanks) = span (Txt.null . Txt.strip) ls
                    blankCount :: Int
                    blankCount = 1 + length blanks
                in  case afterBlanks of
                        (nextL : nextRest)
                            | isIndentedChildStartFast parentIndent nextL ->
                                let nextConsumed :: Int
                                    nextConsumed = consumed + blankCount
                                in  nextConsumed `seq` goChild hc nextConsumed afterBlanks
                            | otherwise ->
                                let (paraCount, afterPara, nextHc) = skipIndentedParaLines hc parentIndent (nextL : nextRest)
                                in  if paraCount == 0
                                        then (consumed, l : ls, nextHc)
                                        else
                                            let nextConsumed :: Int
                                                nextConsumed = consumed + blankCount + paraCount
                                            in  nextConsumed `seq` goChild nextHc nextConsumed afterPara
                        _ -> (consumed, l : ls, hc)
            | Just (fenceChar, fenceLen, strippedIndent) <- parseIndentedFenceOpenFast parentIndent l =
                let (bodyPlusClose, afterFence) = skipIndentedFenceCount strippedIndent fenceChar fenceLen ls
                    nextConsumed :: Int
                    nextConsumed = consumed + 1 + bodyPlusClose
                in  nextConsumed `seq` goChild hc nextConsumed afterFence
            | otherwise = case parseListLineHeader l of
                Just (ind, kind)
                    | ind >= parentIndent + 2 ->
                        let (childConsumed, afterChild, nextHc) = skipListBlockCount hc (depth + 1) ind kind ls
                            nextConsumed :: Int
                            nextConsumed = consumed + childConsumed
                        in  nextConsumed `seq` goChild nextHc nextConsumed afterChild
                _ -> (consumed, l : ls, hc)

        isIndentedChildStartFast :: Int -> Text -> Bool
        isIndentedChildStartFast pIndent cand =
            isJust (parseIndentedFenceOpenFast pIndent cand)
                || case parseListLineHeader cand of
                    Just (ind, _) -> ind >= pIndent + 2
                    Nothing       -> False

        parseIndentedFenceOpenFast :: Int -> Text -> Maybe (Char, Int, Int)
        parseIndentedFenceOpenFast pIndent l =
            let (ind, stripped) = measureIndent l
            in  if ind >= pIndent + 2
                    then case parseFenceOpen stripped of
                        Just (fc, fl, _) -> Just (fc, fl, ind)
                        Nothing          -> Nothing
                    else Nothing

        skipIndentedFenceCount :: Int -> Char -> Int -> [Text] -> (Int, [Text])
        skipIndentedFenceCount baseInd fenceChar fenceLen = goCode (0 :: Int)
          where
            goCode :: Int -> [Text] -> (Int, [Text])
            goCode n [] = (n, [])
            goCode n (cl : cls) =
                let dedented :: Text
                    dedented = stripIndentColumnsFast baseInd cl
                in  if isFenceClose fenceChar fenceLen dedented
                        then (n + 1, cls)
                        else
                            let nextN :: Int
                                nextN = n + 1
                            in  nextN `seq` goCode nextN cls

        stripIndentColumnsFast :: Int -> Text -> Text
        stripIndentColumnsFast target = goStrip (0 :: Int)
          where
            goStrip :: Int -> Text -> Text
            goStrip col t
                | col >= target = t
                | otherwise = case Txt.uncons t of
                    Just (' ', r)  -> goStrip (col + 1) r
                    Just ('\t', r) -> goStrip (col + (4 - (col `mod` 4))) r
                    _              -> t

        isIndentedParaFast :: Bool -> Int -> Text -> [Text] -> Bool
        isIndentedParaFast hc pIndent cand candRest =
            let (ind, stripped) = measureIndent cand
            in  ind >= pIndent + 2
                    && not (Txt.null (Txt.strip cand))
                    && isNothing (parseIndentedFenceOpenFast pIndent cand)
                    && isNothing (parseListLineHeader cand)
                    && isNothing (consumeHtmlCommentBlock hc cand candRest)
                    && not (isThematicBreak stripped)
                    && isNothing (parseAtxHeading stripped)
                    && not (isBlockQuoteLine stripped)
                    && isNothing (skipTableStart stripped candRest)

        skipIndentedParaLines :: Bool -> Int -> [Text] -> (Int, [Text], Bool)
        skipIndentedParaLines initHc pIndent = goPara initHc (0 :: Int)
          where
            goPara :: Bool -> Int -> [Text] -> (Int, [Text], Bool)
            goPara hc n [] = (n, [], hc)
            goPara hc n (pl : pls)
                | hc && startsHtmlComment pl =
                    case consumeHtmlCommentBlock True pl pls of
                        Just _  -> (n, pl : pls, True)
                        Nothing ->
                            if isIndentedParaFast False pIndent pl pls
                                then
                                    let nextN :: Int
                                        nextN = n + 1
                                    in  nextN `seq` goPara False nextN pls
                                else (n, pl : pls, False)
                | isIndentedParaFast hc pIndent pl pls =
                    let nextN :: Int
                        nextN = n + 1
                    in  nextN `seq` goPara hc nextN pls
                | otherwise = (n, pl : pls, hc)

-- | 指定されたプレビュー描画対象ブロック列（例: 先頭 @previewRenderLimit@ ブロック）の中に、
-- 目標の見出しアンカー ID (@tt-md-h-...@) が含まれているかを O(blocks) で判定する。
-- プレビュー描画と同一の順序でトップレベル見出しおよび引用ブロック内見出しのスラグを消費するため、
-- 大規模文書で先頭側の既描画見出しへジャンプする際の不要な全ブロック展開を防止できる。
hasHeadingAnchorInBlocks :: Text -> [MarkdownBlock] -> Bool
hasHeadingAnchorInBlocks targetAnchorId
    | Txt.null targetAnchorId = const False
    | otherwise               = fst . goBlocks Set.empty
  where
    goBlocks :: Set Text -> [MarkdownBlock] -> (Bool, Set Text)
    goBlocks used [] = (False, used)
    goBlocks used (b : bs) = case b of
        MdHeading _ inlines ->
            let (uniqueSlug, nextUsed) = assignUniqueSlug used (inlinesPlainText inlines)
            in  if toHeadingAnchorId uniqueSlug == targetAnchorId
                    then (True, nextUsed)
                    else goBlocks nextUsed bs
        MdBlockQuote innerBlocks ->
            let (foundInner, nextUsed) = goBlocks used innerBlocks
            in  if foundInner
                    then (True, nextUsed)
                    else goBlocks nextUsed bs
        MdCallout _ _ innerBlocks ->
            let (foundInner, nextUsed) = goBlocks used innerBlocks
            in  if foundInner
                    then (True, nextUsed)
                    else goBlocks nextUsed bs
        MdFootnotes fnItems ->
            if any (\ fn -> ("tt-md-fn-" <> Txt.pack (show fn.fnIndex)) == targetAnchorId) fnItems
                then (True, used)
                else goBlocks used bs
        _ ->
            goBlocks used bs

-- | 現在カーソル行 (1 始まり) が属する見出しの 0 始まりインデックスを返す。
-- 前提: @headings@ は 'extractOutlineHeadings' の出力のように 'sourceLine' 昇順であること。
-- カーソルが最初の見出しより前にある場合または見出しが空の場合は 'Nothing' を返す。
activeOutlineHeadingIndex :: Int -> [OutlineHeading] -> Maybe Int
activeOutlineHeadingIndex cursorLine headings
    | cursorLine <= 0 = Nothing
    | otherwise       = go 0 Nothing headings
  where
    go :: Int -> Maybe Int -> [OutlineHeading] -> Maybe Int
    go _   best [] = best
    go idx best (h : hs)
        | h.sourceLine <= cursorLine =
            let nextIdx :: Int
                nextIdx = idx + 1
            in  nextIdx `seq` go nextIdx (Just idx) hs
        | otherwise =
            best
