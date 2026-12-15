{-# LANGUAGE BangPatterns          #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | Markdown の見出しレベル一括昇降・インラインリンクの参照リンク一括変換および
-- 括弧バランス索引ベースのインラインリンク探索ヘルパ。
module TamaTsuzura.Extensions.MarkdownStructureTools.HeadingsAndLinks
    ( shiftMarkdownHeadingsBody
    , shiftMarkdownHeadingsCounted
    , shiftMarkdownHeadingsWithCtx
    , convertInlineLinksToRefsBody
      -- * 構文除去モジュール共有ヘルパ
    , decrementSpanRuns
    , lookupInlineLinkAt
    , lookupRefLinkAt
    ) where

import qualified Data.Char                          as Char
import           Data.IntMap.Strict                 (IntMap)
import qualified Data.IntMap.Strict                 as IntMap
import           Data.Map.Strict                    (Map)
import qualified Data.Map.Strict                    as Map
import           Data.Set                           (Set)
import qualified Data.Set                           as Set
import           Data.Text                          (Text)
import qualified Data.Text                          as Txt
import qualified Data.Text.Foreign                  as TxtForeign
import           TamaTsuzura.Common.Document        (DocumentBody(..))
import           TamaTsuzura.Common.Markdown.Inline (computeBalancedMatches)
import           TamaTsuzura.Common.ToText          (ToText(..))
import           TamaTsuzura.Common.Util            (showInt)
import           TamaTsuzura.Extensions.Internal
    ( BacktickRuns
    , FenceState
    , consumeBacktickRun
    , consumeEscapedBacktick
    , countBacktickRuns
    , decrementBacktickRuns
    , hasLeadingHorizontalSpace
    , isClosingFence
    , joinLinesPreservingEnd
    , mapOutsideFencesFrom
    , matchExactBacktickSpan
    , parseOpeningFence
    , splitLeadingFrontmatter
    , splitLinesPreservingEnd
    )

-- | 文書内の ATX 見出しレベルを一括で @delta@ 段変更する (1〜6 の範囲で安全クランプ、コード・Frontmatter 保護)。
shiftMarkdownHeadingsBody :: Int -> DocumentBody -> DocumentBody
shiftMarkdownHeadingsBody delta = fst . shiftMarkdownHeadingsCounted True delta

-- | 見出しレベルを一括変更し、変更した見出し件数を返す。
shiftMarkdownHeadingsCounted :: Bool -> Int -> DocumentBody -> (DocumentBody, Int)
shiftMarkdownHeadingsCounted allowFm delta = shiftMarkdownHeadingsWithCtx delta Nothing True allowFm

-- | 開始フェンス状態と行頭フラグを引き継いで見出しレベルを一括昇降する (選択範囲実行向け)。
shiftMarkdownHeadingsWithCtx ::
       Int
    -> Maybe FenceState
    -> Bool
    -> Bool
    -> DocumentBody
    -> (DocumentBody, Int)
shiftMarkdownHeadingsWithCtx delta initFence startsAtBol allowFm body =
    let (rawLines, hadTrailing) = splitLinesPreservingEnd (toText body)
        (outLines, cnt) =
            if allowFm
                then case splitLeadingFrontmatter rawLines of
                    Just (fmLines, restLines) ->
                        let (nextRest, c) = mapOutsideFencesFrom initFence startsAtBol True (shiftHeadingLine delta) restLines
                        in  (fmLines <> nextRest, c)
                    Nothing -> mapOutsideFencesFrom initFence startsAtBol True (shiftHeadingLine delta) rawLines
                else mapOutsideFencesFrom initFence startsAtBol True (shiftHeadingLine delta) rawLines
    in  (DocumentBody (joinLinesPreservingEnd outLines hadTrailing), cnt)

shiftHeadingLine :: Int -> Bool -> Text -> (Text, Int)
shiftHeadingLine delta isBol line
    | not isBol = (line, 0)
    | otherwise =
        let (leadSpaces, rest) = Txt.span (== ' ') line
        in  if Txt.length leadSpaces > 3
                then (line, 0)
                else
                    let (hashes, afterHashes) = Txt.span (== '#') rest
                        level :: Int
                        level = Txt.length hashes
                    in  if level >= 1 && level <= 6 && (Txt.null afterHashes || hasLeadingHorizontalSpace afterHashes)
                            then
                                let nextLevel :: Int
                                    nextLevel = max 1 (min 6 (level + delta))
                                in  if nextLevel == level
                                        then (line, 0)
                                        else (leadSpaces <> Txt.replicate nextLevel "#" <> afterHashes, 1)
                            else (line, 0)

-- | 文書内のインラインリンク @[text](url)@ を参照リンク @[text][N]@ と末尾定義へ変換する。
-- 既存の数値参照定義 (@[1]: ...@) との衝突を避け、同一宛先 (URL + 任意タイトル) は番号を共有する。
-- 戻り値は @(変換後本文, 置換リンク箇所数, 新規追加定義数)@。
convertInlineLinksToRefsBody :: Bool -> DocumentBody -> (DocumentBody, Int, Int)
convertInlineLinksToRefsBody includeImages body =
    let (rawLines, hadTrailing) = splitLinesPreservingEnd (toText body)
        (fmLines, contentLines) = case splitLeadingFrontmatter rawLines of
            Just (fm, rest) -> (fm, rest)
            Nothing         -> ([], rawLines)

        existingIds :: Set Int
        existingIds = collectExistingNumericRefIds contentLines

        initState :: RefLinkState
        initState = RefLinkState
            { nextNum    = 1
            , usedIds    = existingIds
            , destToId   = Map.empty
            , newDefsRev = []
            , linkCount  = 0
            }

        (rewrittenLines, finalState) = rewriteLines Nothing initState [] contentLines
    in  if finalState.linkCount == 0
            then (body, 0, 0)
            else
                let defLines :: [Text]
                    defLines = map formatRefDef (reverse finalState.newDefsRev)

                    trimmedContent :: [Text]
                    trimmedContent = dropTrailingBlankLines rewrittenLines

                    combined :: [Text]
                    combined =
                        fmLines
                            <> trimmedContent
                            <> ["" | not (null trimmedContent)]
                            <> defLines
                in  ( DocumentBody (joinLinesPreservingEnd combined (hadTrailing || not (null defLines)))
                    , finalState.linkCount
                    , length finalState.newDefsRev
                    )
  where
    rewriteLines ::
           Maybe FenceState
        -> RefLinkState
        -> [Text]
        -> [Text]
        -> ([Text], RefLinkState)
    rewriteLines _      st acc [] = (reverse acc, st)
    rewriteLines mFence st acc (line : rest) = case mFence of
        Just fence ->
            let nextFence :: Maybe FenceState
                nextFence = if isClosingFence fence line then Nothing else Just fence
            in  rewriteLines nextFence st (line : acc) rest
        Nothing -> case parseOpeningFence line of
            Just fence ->
                rewriteLines (Just fence) st (line : acc) rest
            Nothing ->
                let (nextLine, nextSt) = rewriteLineInlineLinks includeImages st line
                in  rewriteLines Nothing nextSt (nextLine : acc) rest

    formatRefDef :: (Int, Text) -> Text
    formatRefDef (num, dest) = "[" <> showInt num <> "]: " <> dest

    dropTrailingBlankLines :: [Text] -> [Text]
    dropTrailingBlankLines = reverse . dropWhile (Txt.null . Txt.strip) . reverse

data RefLinkState = RefLinkState
    { nextNum    :: !Int
    , usedIds    :: !(Set Int)
    , destToId   :: !(Map Text Int)
    , newDefsRev :: ![(Int, Text)]
    , linkCount  :: !Int
    }

collectExistingNumericRefIds :: [Text] -> Set Int
collectExistingNumericRefIds = go Nothing Set.empty
  where
    go :: Maybe FenceState -> Set Int -> [Text] -> Set Int
    go _      acc [] = acc
    go mFence acc (line : rest) = case mFence of
        Just fence ->
            let nextFence :: Maybe FenceState
                nextFence = if isClosingFence fence line then Nothing else Just fence
            in  go nextFence acc rest
        Nothing -> case parseOpeningFence line of
            Just fence -> go (Just fence) acc rest
            Nothing ->
                let trimmed :: Text
                    trimmed = Txt.stripStart line
                    nextAcc :: Set Int
                    nextAcc = case Txt.stripPrefix "[" trimmed of
                        Just afterOpen ->
                            let (digits, afterDigits) = Txt.span Char.isDigit afterOpen
                            in  if not (Txt.null digits) && "]:" `Txt.isPrefixOf` afterDigits
                                    then case reads (Txt.unpack digits) of
                                        [(n, "")] -> Set.insert n acc
                                        _         -> acc
                                    else acc
                        Nothing -> acc
                in  go Nothing nextAcc rest

-- | 消費された部分文字列 (@before@ と @after@ の差分) に含まれるバッククォートランを 'BacktickRuns' から減算する。
decrementSpanRuns :: Text -> Text -> BacktickRuns -> BacktickRuns
decrementSpanRuns before after runs
    | IntMap.null runs = runs
    | otherwise =
        let consumedBytes :: Int
            consumedBytes = max 0 (TxtForeign.lengthWord8 before - TxtForeign.lengthWord8 after)
            consumed :: Text
            consumed = TxtForeign.takeWord8 (fromIntegral consumedBytes) before
        in  decrementBacktickRuns consumed runs

-- | 事前計算済み括弧対応表から現在位置のインラインリンク (@[label](dest)@) を O(log N) で参照する。
lookupInlineLinkAt ::
       IntMap (Text, Text)
    -> IntMap (Text, Text)
    -> Text
    -> Maybe (Text, Text, Text)
lookupInlineLinkAt bracketMatches parenMatches txt = do
    (labelTxt, afterBracket) <- IntMap.lookup (TxtForeign.lengthWord8 txt) bracketMatches
    (destTxt, restAfter) <- IntMap.lookup (TxtForeign.lengthWord8 afterBracket) parenMatches
    let cleanDest :: Text
        cleanDest = Txt.strip destTxt
    if Txt.null cleanDest || Txt.any (== '\n') cleanDest
        then Nothing
        else Just (labelTxt, cleanDest, restAfter)

-- | 事前計算済み括弧対応表から現在位置の参照リンク (@[label][refId]@) を O(log N) で参照する。
lookupRefLinkAt :: IntMap (Text, Text) -> Text -> Maybe (Text, Text, Text)
lookupRefLinkAt bracketMatches txt = do
    (lbl, afterLbl) <- IntMap.lookup (TxtForeign.lengthWord8 txt) bracketMatches
    (refId, afterRef) <- IntMap.lookup (TxtForeign.lengthWord8 afterLbl) bracketMatches
    if not (Txt.null lbl) && not (Txt.null refId)
        then Just (lbl, refId, afterRef)
        else Nothing

rewriteLineInlineLinks :: Bool -> RefLinkState -> Text -> (Text, RefLinkState)
rewriteLineInlineLinks includeImages st0 fullLine =
    let initRuns :: BacktickRuns
        initRuns = countBacktickRuns fullLine
        bracketMatches :: IntMap (Text, Text)
        bracketMatches = computeBalancedMatches '[' ']' fullLine
        parenMatches :: IntMap (Text, Text)
        parenMatches = computeBalancedMatches '(' ')' fullLine
    in  go initRuns bracketMatches parenMatches [] st0 fullLine
  where
    go ::
           BacktickRuns
        -> IntMap (Text, Text)
        -> IntMap (Text, Text)
        -> [Text]
        -> RefLinkState
        -> Text
        -> (Text, RefLinkState)
    go !_ _ _ acc st remTxt | Txt.null remTxt = (Txt.concat (reverse acc), st)
    go !runs bMatches pMatches acc st remTxt
        | "`" `Txt.isPrefixOf` remTxt =
            let (ticks, afterTicks) = Txt.span (== '`') remTxt
                tLen :: Int
                tLen = Txt.length ticks
                runsAfterOpen :: BacktickRuns
                runsAfterOpen = consumeBacktickRun tLen runs
            in  case matchExactBacktickSpan tLen runsAfterOpen afterTicks of
                    Just (codeBody, restAfter, nextRuns) ->
                        let spanTxt :: Text
                            spanTxt = ticks <> codeBody <> ticks
                        in  go nextRuns bMatches pMatches (spanTxt : acc) st restAfter
                    Nothing ->
                        go runsAfterOpen bMatches pMatches (ticks : acc) st afterTicks
        | "\\" `Txt.isPrefixOf` remTxt =
            let afterSlash :: Text
                afterSlash = Txt.drop 1 remTxt
                (escSeg, restAfter) = Txt.splitAt 2 remTxt
                nextRuns :: BacktickRuns
                nextRuns = case Txt.uncons afterSlash of
                    Just ('`', _) -> consumeEscapedBacktick afterSlash runs
                    _             -> runs
            in  go nextRuns bMatches pMatches (escSeg : acc) st restAfter
        | "![" `Txt.isPrefixOf` remTxt =
            case lookupInlineLinkAt bMatches pMatches (Txt.drop 1 remTxt) of
                Just (labelTxt, destTxt, restAfter) ->
                    let consumed :: Text
                        consumed = "![" <> labelTxt <> "](" <> destTxt <> ")"
                        nextRuns :: BacktickRuns
                        nextRuns = decrementSpanRuns remTxt restAfter runs
                    in  if includeImages
                            then
                                let (refNum, nextSt) = allocateRef destTxt st
                                    replaced :: Text
                                    replaced = "![" <> labelTxt <> "][" <> showInt refNum <> "]"
                                in  go nextRuns bMatches pMatches (replaced : acc) nextSt restAfter
                            else go nextRuns bMatches pMatches (consumed : acc) st restAfter
                Nothing ->
                    go runs bMatches pMatches ("![" : acc) st (Txt.drop 2 remTxt)
        | "[" `Txt.isPrefixOf` remTxt =
            case lookupInlineLinkAt bMatches pMatches remTxt of
                Just (labelTxt, destTxt, restAfter) ->
                    let nextRuns :: BacktickRuns
                        nextRuns = decrementSpanRuns remTxt restAfter runs
                        (refNum, nextSt) = allocateRef destTxt st
                        replaced :: Text
                        replaced = "[" <> labelTxt <> "][" <> showInt refNum <> "]"
                    in  go nextRuns bMatches pMatches (replaced : acc) nextSt restAfter
                Nothing ->
                    go runs bMatches pMatches ("[" : acc) st (Txt.drop 1 remTxt)
        | otherwise =
            let (plain, restAfter) = Txt.break (\ c -> c == '`' || c == '\\' || c == '!' || c == '[') remTxt
            in  if Txt.null plain
                    then case Txt.uncons remTxt of
                        Nothing      -> (Txt.concat (reverse acc), st)
                        Just (c, rs) -> go runs bMatches pMatches (Txt.singleton c : acc) st rs
                    else go runs bMatches pMatches (plain : acc) st restAfter

    allocateRef :: Text -> RefLinkState -> (Int, RefLinkState)
    allocateRef dest st = case Map.lookup dest st.destToId of
        Just existingId ->
            (existingId, st { linkCount = st.linkCount + 1 })
        Nothing ->
            let assigned :: Int
                assigned = findFreeId st.nextNum st.usedIds
                nextSt :: RefLinkState
                nextSt = st
                    { nextNum    = assigned + 1
                    , usedIds    = Set.insert assigned st.usedIds
                    , destToId   = Map.insert dest assigned st.destToId
                    , newDefsRev = (assigned, dest) : st.newDefsRev
                    , linkCount  = st.linkCount + 1
                    }
            in  (assigned, nextSt)

    findFreeId :: Int -> Set Int -> Int
    findFreeId !candidate used
        | Set.member candidate used = findFreeId (candidate + 1) used
        | otherwise                 = candidate
