{-# LANGUAGE BangPatterns      #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Markdown 記法（見出し・装飾・リンク・リスト記号・引用・コメント等）を除去してプレーンテキスト化するモジュール。
module TamaTsuzura.Extensions.MarkdownStructureTools.StripMarkdown
    ( stripMarkdownBody
    , stripMarkdownWithCtx
    ) where

import qualified Data.Char                                                   as Char
import           Data.IntMap.Strict                                          (IntMap)
import qualified Data.IntMap.Strict                                          as IntMap
import           Data.Set                                                    (Set)
import qualified Data.Set                                                    as Set
import           Data.Text                                                   (Text)
import qualified Data.Text                                                   as Txt
import           TamaTsuzura.Common.Document                                 (DocumentBody(..))
import           TamaTsuzura.Common.Markdown.Inline                          (computeBalancedMatches)
import           TamaTsuzura.Common.Ruby                                     (stripRubyText)
import           TamaTsuzura.Common.ToText                                   (ToText(..))
import           TamaTsuzura.Extensions.Internal
    ( BacktickRuns
    , FenceState
    , consumeBacktickRun
    , consumeEscapedBacktick
    , countBacktickRuns
    , decrementBacktickRuns
    , hasLeadingHorizontalSpace
    , isClosingFence
    , isHorizontalSpace
    , isThematicBreak
    , joinLinesPreservingEnd
    , matchExactBacktickSpan
    , parseOpeningFence
    , splitLeadingFrontmatter
    , splitLinesPreservingEnd
    , stripUpTo3Spaces
    )
import           TamaTsuzura.Extensions.MarkdownStructureTools.HeadingsAndLinks
    ( decrementSpanRuns
    , lookupInlineLinkAt
    , lookupRefLinkAt
    )

-- | Markdown 記法を除去してプレーンテキスト化する。
-- 第 1 引数が 'True' の場合は先頭 YAML Frontmatter も除去する。
-- 第 2 引数が 'True' の場合はルビ・傍点記法を保持し、'False' の場合は通常本文のルビ・傍点も除去する
-- （フェンスドコードブロック内の例示テキストは保護する）。
stripMarkdownBody :: Bool -> Bool -> DocumentBody -> DocumentBody
stripMarkdownBody = stripMarkdownWithCtx Nothing True

-- | 開始フェンス状態・行頭フラグを引き継いで Markdown 記法を除去する (選択範囲実行向け)。
stripMarkdownWithCtx ::
       Maybe FenceState
    -> Bool
    -> Bool
    -> Bool
    -> DocumentBody
    -> DocumentBody
stripMarkdownWithCtx initFence startsAtBol stripFm keepRuby body =
    let (rawLines, hadTrailing) = splitLinesPreservingEnd (toText body)
        withoutFm :: [Text]
        withoutFm =
            if stripFm
                then case splitLeadingFrontmatter rawLines of
                    Just (_, restLines) -> dropWhile (Txt.null . Txt.strip) restLines
                    Nothing             -> rawLines
                else rawLines
        processedLines :: [Text]
        processedLines = stripLines initFence startsAtBol [] withoutFm
    in  DocumentBody (joinLinesPreservingEnd processedLines hadTrailing)
  where
    stripLines :: Maybe FenceState -> Bool -> [Text] -> [Text] -> [Text]
    stripLines _      _     acc [] = reverse acc
    stripLines mFence isBol acc (line : rest) = case mFence of
        Just fence
            | isBol && isClosingFence fence line ->
                stripLines Nothing True acc rest
            | otherwise ->
                stripLines (Just fence) True (line : acc) rest
        Nothing
            | isBol, Just fence <- parseOpeningFence line ->
                stripLines (Just fence) True acc rest
            | isBol && isThematicBreak line ->
                stripLines Nothing True acc rest
            | isBol && isRefDefinitionLine line ->
                stripLines Nothing True acc rest
            | otherwise ->
                let blockStripped :: Text
                    blockStripped = if isBol then stripBlockPrefixes line else line
                    cleaned :: Text
                    cleaned = stripInlineMarkdown blockStripped
                    finalLine :: Text
                    finalLine = if keepRuby then cleaned else stripRubyText True cleaned
                in  stripLines Nothing True (finalLine : acc) rest

    isRefDefinitionLine :: Text -> Bool
    isRefDefinitionLine l =
        let (leadSp, restLead) = Txt.span (== ' ') l
        in  Txt.length leadSp <= 3 && case Txt.stripPrefix "[" restLead of
                Just afterOpen ->
                    let (lbl, rest) = Txt.breakOn "]:" afterOpen
                    in  not (Txt.null lbl)
                            && not (Txt.isPrefixOf "^" lbl)
                            && not (Txt.any (\ c -> c == '[' || c == ']') lbl)
                            && case Txt.stripPrefix "]:" rest of
                                Just afterColon -> Txt.null afterColon || hasLeadingHorizontalSpace afterColon
                                Nothing         -> False
                Nothing -> False

    stripBlockPrefixes :: Text -> Text
    stripBlockPrefixes = stripListOrHeading . stripBlockquotes
      where
        stripBlockquotes :: Text -> Text
        stripBlockquotes s =
            let trimmed :: Text
                trimmed = stripUpTo3Spaces s
            in  case Txt.stripPrefix ">" trimmed of
                    Just afterQ ->
                        stripBlockquotes (case Txt.uncons afterQ of
                            Just (' ', r) -> r
                            _             -> afterQ)
                    Nothing -> s

        stripListOrHeading :: Text -> Text
        stripListOrHeading s =
            let trimmed :: Text
                trimmed = stripUpTo3Spaces s
                (hashes, afterH) = Txt.span (== '#') trimmed
                hLen :: Int
                hLen = Txt.length hashes
            in  if hLen >= 1 && hLen <= 6 && (Txt.null afterH || hasLeadingHorizontalSpace afterH)
                    then stripClosingHashes (Txt.strip afterH)
                    else stripListMarker trimmed

        stripListMarker :: Text -> Text
        stripListMarker s = case Txt.uncons s of
            Just (m, r)
                | (m == '-' || m == '*' || m == '+') && hasLeadingHorizontalSpace r ->
                    stripTaskCheckbox (Txt.dropWhile isHorizontalSpace r)
            _ ->
                let (digits, rest) = Txt.span Char.isDigit s
                in  if not (Txt.null digits) && Txt.length digits <= 9
                        then case Txt.uncons rest of
                            Just (d, r)
                                | (d == '.' || d == ')') && hasLeadingHorizontalSpace r ->
                                    stripTaskCheckbox (Txt.dropWhile isHorizontalSpace r)
                            _ -> s
                        else s

        stripTaskCheckbox :: Text -> Text
        stripTaskCheckbox s
            | "[ ] " `Txt.isPrefixOf` s = Txt.drop 4 s
            | "[x] " `Txt.isPrefixOf` s = Txt.drop 4 s
            | "[X] " `Txt.isPrefixOf` s = Txt.drop 4 s
            | otherwise                 = s

        stripClosingHashes :: Text -> Text
        stripClosingHashes t =
            let withoutEnd :: Text
                withoutEnd = Txt.dropWhileEnd (== '#') t
            in  if Txt.null withoutEnd
                    then ""
                    else if Txt.length withoutEnd < Txt.length t
                        && maybe False (isHorizontalSpace . snd) (Txt.unsnoc withoutEnd)
                        then Txt.stripEnd withoutEnd
                        else t

data DelimStripResult
    = DelimStripMatched !Text !Text
    | DelimStripRejectedEarly
    | DelimStripUnclosedEof

stripInlineMarkdown :: Text -> Text
stripInlineMarkdown = stripInlineMarkdownWith True True

stripInlineMarkdownWith :: Bool -> Bool -> Text -> Text
stripInlineMarkdownWith allowLinks allowImages fullLine =
    let initRuns :: BacktickRuns
        initRuns = countBacktickRuns fullLine
        needBracketMap :: Bool
        needBracketMap = allowLinks || allowImages
        bMatches :: IntMap (Text, Text)
        bMatches = if needBracketMap then computeBalancedMatches '[' ']' fullLine else IntMap.empty
        pMatches :: IntMap (Text, Text)
        pMatches = if needBracketMap then computeBalancedMatches '(' ')' fullLine else IntMap.empty
    in  go initRuns Set.empty bMatches pMatches Nothing [] fullLine
  where
    nextFailedOnRunChange :: BacktickRuns -> BacktickRuns -> Set Text -> Set Text
    nextFailedOnRunChange prevRuns nextRuns curFailed
        | nextRuns /= prevRuns = Set.empty
        | otherwise            = curFailed

    go ::
           BacktickRuns
        -> Set Text
        -> IntMap (Text, Text)
        -> IntMap (Text, Text)
        -> Maybe Char
        -> [Text]
        -> Text
        -> Text
    go !_ _ _ _ _ acc remTxt | Txt.null remTxt = Txt.concat (reverse acc)
    go !runs !failedDelims bMatches pMatches prevCh acc remTxt
        | "<!--" `Txt.isPrefixOf` remTxt =
            case Txt.breakOn "-->" (Txt.drop 4 remTxt) of
                (commentBody, closeRest)
                    | not (Txt.null closeRest) ->
                        let nextRuns :: BacktickRuns
                            nextRuns = decrementBacktickRuns commentBody runs
                            nextFailed :: Set Text
                            nextFailed = nextFailedOnRunChange runs nextRuns failedDelims
                        in  go nextRuns nextFailed bMatches pMatches prevCh acc (Txt.drop 3 closeRest)
                _ -> go runs failedDelims bMatches pMatches (Just '-') ("<!--" : acc) (Txt.drop 4 remTxt)
        | "\\" `Txt.isPrefixOf` remTxt =
            let afterSlash :: Text
                afterSlash = Txt.drop 1 remTxt
            in  case Txt.uncons afterSlash of
                    Just (c, rs) | isAsciiPunct c ->
                        let nextRuns :: BacktickRuns
                            nextRuns = if c == '`' then consumeEscapedBacktick afterSlash runs else runs
                        in  go nextRuns failedDelims bMatches pMatches (Just c) (Txt.singleton c : acc) rs
                    _ -> go runs failedDelims bMatches pMatches (Just '\\') ("\\" : acc) afterSlash
        | "`" `Txt.isPrefixOf` remTxt =
            let (ticks, afterTicks) = Txt.span (== '`') remTxt
                tLen :: Int
                tLen = Txt.length ticks
                runsAfterOpen :: BacktickRuns
                runsAfterOpen = consumeBacktickRun tLen runs
            in  case matchExactBacktickSpan tLen runsAfterOpen afterTicks of
                    Just (codeBody, closeRest, nextRuns) ->
                        go nextRuns failedDelims bMatches pMatches (lastCharOf codeBody prevCh) (codeBody : acc) closeRest
                    Nothing ->
                        go runsAfterOpen failedDelims bMatches pMatches (Just '`') (ticks : acc) afterTicks
        | allowImages && "![" `Txt.isPrefixOf` remTxt =
            case lookupInlineLinkAt bMatches pMatches (Txt.drop 1 remTxt) of
                Just (altTxt, _, restAfter) ->
                    let stripped :: Text
                        stripped = stripInlineMarkdownWith False False altTxt
                        nextRuns :: BacktickRuns
                        nextRuns = decrementSpanRuns remTxt restAfter runs
                        nextFailed :: Set Text
                        nextFailed = nextFailedOnRunChange runs nextRuns failedDelims
                    in  go nextRuns nextFailed bMatches pMatches (lastCharOf stripped prevCh) (stripped : acc) restAfter
                Nothing -> case lookupRefLinkAt bMatches (Txt.drop 1 remTxt) of
                    Just (altTxt, _, restAfter) ->
                        let stripped :: Text
                            stripped = stripInlineMarkdownWith False False altTxt
                            nextRuns :: BacktickRuns
                            nextRuns = decrementSpanRuns remTxt restAfter runs
                            nextFailed :: Set Text
                            nextFailed = nextFailedOnRunChange runs nextRuns failedDelims
                        in  go nextRuns nextFailed bMatches pMatches (lastCharOf stripped prevCh) (stripped : acc) restAfter
                    Nothing -> go runs failedDelims bMatches pMatches (Just '[') ("![" : acc) (Txt.drop 2 remTxt)
        | allowLinks && "[" `Txt.isPrefixOf` remTxt =
            case lookupInlineLinkAt bMatches pMatches remTxt of
                Just (lblTxt, _, restAfter) ->
                    let stripped :: Text
                        stripped = stripInlineMarkdownWith False allowImages lblTxt
                        nextRuns :: BacktickRuns
                        nextRuns = decrementSpanRuns remTxt restAfter runs
                        nextFailed :: Set Text
                        nextFailed = nextFailedOnRunChange runs nextRuns failedDelims
                    in  go nextRuns nextFailed bMatches pMatches (lastCharOf stripped prevCh) (stripped : acc) restAfter
                Nothing -> case lookupRefLinkAt bMatches remTxt of
                    Just (lblTxt, _, restAfter) ->
                        let stripped :: Text
                            stripped = stripInlineMarkdownWith False allowImages lblTxt
                            nextRuns :: BacktickRuns
                            nextRuns = decrementSpanRuns remTxt restAfter runs
                            nextFailed :: Set Text
                            nextFailed = nextFailedOnRunChange runs nextRuns failedDelims
                        in  go nextRuns nextFailed bMatches pMatches (lastCharOf stripped prevCh) (stripped : acc) restAfter
                    Nothing -> go runs failedDelims bMatches pMatches (Just '[') ("[" : acc) (Txt.drop 1 remTxt)
        | "<https://" `Txt.isPrefixOf` remTxt || "<http://" `Txt.isPrefixOf` remTxt =
            case Txt.breakOn ">" (Txt.drop 1 remTxt) of
                (urlTxt, closeRest)
                    | not (Txt.null closeRest) && not (Txt.any Char.isSpace urlTxt) ->
                        let nextRuns :: BacktickRuns
                            nextRuns = decrementBacktickRuns urlTxt runs
                            nextFailed :: Set Text
                            nextFailed = nextFailedOnRunChange runs nextRuns failedDelims
                        in  go nextRuns nextFailed bMatches pMatches (lastCharOf urlTxt prevCh) (urlTxt : acc) (Txt.drop 1 closeRest)
                _ -> go runs failedDelims bMatches pMatches (Just '<') ("<" : acc) (Txt.drop 1 remTxt)
        | Just (c, rs) <- Txt.uncons remTxt
        , c == '*' || c == '_' || c == '~' =
            tryDelimCandidates (delimCandidatesFor c (maybe False isAsciiAlnum prevCh)) failedDelims c rs
        | otherwise =
            let (plain, restAfter) = Txt.break isInlineSpecial remTxt
            in  if Txt.null plain
                    then case Txt.uncons remTxt of
                        Nothing      -> Txt.concat (reverse acc)
                        Just (c, rs) -> go runs failedDelims bMatches pMatches (Just c) (Txt.singleton c : acc) rs
                    else go runs failedDelims bMatches pMatches (lastCharOf plain prevCh) (plain : acc) restAfter
      where
        delimCandidatesFor :: Char -> Bool -> [(Text, Bool)]
        delimCandidatesFor '*' _        = [("***", False), ("**", False), ("*", False)]
        delimCandidatesFor '_' prevWord = if prevWord then [] else [("___", True), ("__", True), ("_", True)]
        delimCandidatesFor '~' _        = [("~~", False)]
        delimCandidatesFor _   _        = []

        tryDelimCandidates :: [(Text, Bool)] -> Set Text -> Char -> Text -> Text
        tryDelimCandidates [] nextFailed leadCh afterLead =
            go runs nextFailed bMatches pMatches (Just leadCh) (Txt.singleton leadCh : acc) afterLead
        tryDelimCandidates ((delim, reqWord) : more) curFailed leadCh afterLead
            | not (delim `Txt.isPrefixOf` remTxt) || Set.member delim curFailed =
                tryDelimCandidates more curFailed leadCh afterLead
            | otherwise = case stripFlankingDelimited delim reqWord runs remTxt of
                DelimStripMatched inner restAfter ->
                    let stripped :: Text
                        stripped = stripInlineMarkdownWith allowLinks allowImages inner
                    in  go (decrementBacktickRuns inner runs) curFailed bMatches pMatches (lastCharOf stripped prevCh) (stripped : acc) restAfter
                DelimStripRejectedEarly ->
                    tryDelimCandidates more curFailed leadCh afterLead
                DelimStripUnclosedEof ->
                    tryDelimCandidates more (Set.insert delim curFailed) leadCh afterLead

    lastCharOf :: Text -> Maybe Char -> Maybe Char
    lastCharOf t fallback = maybe fallback (Just . snd) (Txt.unsnoc t)

    isAsciiAlnum :: Char -> Bool
    isAsciiAlnum c = Char.isAsciiUpper c || Char.isAsciiLower c || Char.isDigit c

    isInlineSpecial :: Char -> Bool
    isInlineSpecial c =
        c == '<' || c == '\\' || c == '`' || c == '!' || c == '['
            || c == '*' || c == '_' || c == '~'

    isAsciiPunct :: Char -> Bool
    isAsciiPunct c =
        c `elem` ("!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~" :: [Char])

    -- CommonMark の隣接空白ルールとインラインコードスパン保護を守って強調区切りを探索する。
    -- 末尾到達時は 'DelimStripUnclosedEof' を返して呼び出し側の未閉鎖メモ化を有効にし、O(N^2) を防ぐ。
    stripFlankingDelimited :: Text -> Bool -> BacktickRuns -> Text -> DelimStripResult
    stripFlankingDelimited delim requireWordBoundary runsMap txt =
        case Txt.stripPrefix delim txt of
            Nothing -> DelimStripRejectedEarly
            Just afterOpen -> case Txt.uncons afterOpen of
                Just (firstCh, _)
                    | not (Char.isSpace firstCh) ->
                        scanClose runsMap Nothing [] afterOpen
                _ -> DelimStripRejectedEarly
      where
        delimChar :: Char
        delimChar = case Txt.uncons delim of
            Just (c, _) -> c
            Nothing     -> '*'

        scanClose :: BacktickRuns -> Maybe Char -> [Text] -> Text -> DelimStripResult
        scanClose !_ _ _ remT | Txt.null remT = DelimStripUnclosedEof
        scanClose !runs prevInner accInner remT
            | "\\" `Txt.isPrefixOf` remT =
                let afterSlash :: Text
                    afterSlash = Txt.drop 1 remT
                    (escSeg, restAfter) = Txt.splitAt 2 remT
                    nextRuns :: BacktickRuns
                    nextRuns = case Txt.uncons afterSlash of
                        Just ('`', _) -> consumeEscapedBacktick afterSlash runs
                        _             -> runs
                in  scanClose nextRuns (lastCharOf escSeg prevInner) (escSeg : accInner) restAfter
            | "`" `Txt.isPrefixOf` remT =
                let (ticks, afterTicks) = Txt.span (== '`') remT
                    tLen :: Int
                    tLen = Txt.length ticks
                    runsAfterOpen :: BacktickRuns
                    runsAfterOpen = consumeBacktickRun tLen runs
                in  case matchExactBacktickSpan tLen runsAfterOpen afterTicks of
                        Just (codeBody, restAfter, nextRuns) ->
                            let spanTxt :: Text
                                spanTxt = ticks <> codeBody <> ticks
                            in  scanClose nextRuns (Just '`') (spanTxt : accInner) restAfter
                        Nothing ->
                            scanClose runsAfterOpen (Just '`') (ticks : accInner) afterTicks
            | Just afterClose <- Txt.stripPrefix delim remT
                , not (null accInner)
                , not (maybe True Char.isSpace prevInner)
                , not (requireWordBoundary && maybe False (isAsciiAlnum . fst) (Txt.uncons afterClose)) =
                    DelimStripMatched (Txt.concat (reverse accInner)) afterClose
            | otherwise =
                let (chunk, restAfter) = Txt.break (\ c -> c == '\\' || c == '`' || c == delimChar) remT
                in  if Txt.null chunk
                        then case Txt.uncons remT of
                            Nothing      -> DelimStripUnclosedEof
                            Just (c, rs) -> scanClose runs (Just c) (Txt.singleton c : accInner) rs
                        else scanClose runs (lastCharOf chunk prevInner) (chunk : accInner) restAfter
