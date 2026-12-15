{-# LANGUAGE BangPatterns          #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | Unified / Side-by-Side 差分表示行の構築、変更ブロックの順序保存ペアリング、
-- および 3-way マージ競合ブロック向けインライン差分生成。
module TamaTsuzura.Common.InlineDiff.Display
    ( buildUnifiedDiffView
    , buildSideBySideDiffView
    , computeConflictInline
    ) where

import           Data.Array                            (Array)
import qualified Data.Array                            as Arr
import qualified Data.Char                             as Char
import           Data.Map.Strict                       (Map)
import qualified Data.Map.Strict                       as Map
import           Data.Text                             (Text)
import qualified Data.Text                             as Txt
import           TamaTsuzura.Common.Diff
    ( DiffHunk(..)
    , DiffLine(..)
    , DiffLineKind(..)
    , ParsedDiff(..)
    , TextLine(..)
    , generateDiffFromLinesWithContext
    )
import           TamaTsuzura.Common.InlineDiff.Compute
    ( coalesceSegments
    , computeInlineDiff
    )
import           TamaTsuzura.Common.InlineDiff.Types
    ( ConflictInlineView(..)
    , DiffSideCell(..)
    , InlineDiffResult(..)
    , InlineLineContent(..)
    , InlineSegment(..)
    , InlineSegmentKind(..)
    , SideBySideChangePair(..)
    , SideBySideDisplayRow(..)
    , SideBySideHunkView(..)
    , UnifiedDisplayRow(..)
    , UnifiedHunkView(..)
    , maxConflictInlineLines
    , maxInlineLineChars
    , maxInlinePairsPerDiff
    , maxSmartPairBlockSize
    , singleIfNonEmpty
    )

-- | 構造化 'ParsedDiff' から行番号・インライン差分付きの Unified 表示行を構築する。
-- 第 1 引数 @rowBudget@ を超える行は打ち切り、第 2 戻り値で打ち切り発生有無 (@True@) を返す。
buildUnifiedDiffView :: Int -> ParsedDiff -> ([UnifiedHunkView], Bool)
buildUnifiedDiffView rowBudget parsed =
    goHunks (max 0 rowBudget) maxInlinePairsPerDiff parsed.hunks
  where
    goHunks :: Int -> Int -> [DiffHunk] -> ([UnifiedHunkView], Bool)
    goHunks _      _            []       = ([], False)
    goHunks budget inlineBudget (h : hs)
        | budget <= 0 = ([], True)
        | otherwise   =
            let (rowsOut, remBudget, remInline, hunkTruncated) =
                    buildUnifiedHunkRows budget inlineBudget h
                hunkView :: UnifiedHunkView
                hunkView = UnifiedHunkView
                    { hunk = h
                    , rows = rowsOut
                    }
            in  if hunkTruncated
                    then ([hunkView], True)
                    else
                        let (moreHunks, moreTrunc) = goHunks remBudget remInline hs
                        in  (hunkView : moreHunks, moreTrunc)

-- | 構造化 'ParsedDiff' から行番号・インライン差分付きの Side-by-Side 表示行を構築する。
-- 第 1 引数 @rowBudget@ を超える行は打ち切り、第 2 戻り値で打ち切り発生有無 (@True@) を返す。
buildSideBySideDiffView :: Int -> ParsedDiff -> ([SideBySideHunkView], Bool)
buildSideBySideDiffView rowBudget parsed =
    goHunks (max 0 rowBudget) maxInlinePairsPerDiff parsed.hunks
  where
    goHunks :: Int -> Int -> [DiffHunk] -> ([SideBySideHunkView], Bool)
    goHunks _      _            []       = ([], False)
    goHunks budget inlineBudget (h : hs)
        | budget <= 0 = ([], True)
        | otherwise   =
            let (rowsOut, remBudget, remInline, hunkTruncated) =
                    buildSideBySideHunkRows budget inlineBudget h
                hunkView :: SideBySideHunkView
                hunkView = SideBySideHunkView
                    { hunk = h
                    , rows = rowsOut
                    }
            in  if hunkTruncated
                    then ([hunkView], True)
                    else
                        let (moreHunks, moreTrunc) = goHunks remBudget remInline hs
                        in  (hunkView : moreHunks, moreTrunc)

-- | 3-way マージの競合ブロック (@oursLines@, @theirsLines@) に対してインライン差分を計算する。
-- 各行の末尾改行 (@\n@) はそのまま保持され、セグメント連結結果は元のテキストと完全一致する。
computeConflictInline :: [Text] -> [Text] -> ConflictInlineView
computeConflictInline oursRaw theirsRaw
    | null oursRaw || null theirsRaw = fallbackConflict oursRaw theirsRaw
    | hasExcessLines maxConflictInlineLines oursRaw
        || hasExcessLines maxConflictInlineLines theirsRaw =
        fallbackConflict oursRaw theirsRaw
    | otherwise =
        let oursSplit :: [TextLine]
            oursSplit = map splitSingleToken oursRaw

            theirsSplit :: [TextLine]
            theirsSplit = map splitSingleToken theirsRaw
        in  if any exceedsInlineLimit oursSplit || any exceedsInlineLimit theirsSplit
                then fallbackConflict oursRaw theirsRaw
                else
                    let ctx :: Int
                        ctx = length oursSplit + length theirsSplit

                        parsed :: ParsedDiff
                        parsed = generateDiffFromLinesWithContext ctx oursSplit theirsSplit
                    in  case parsed.hunks of
                            [] ->
                                ConflictInlineView
                                    { oursLines   = map (singleIfNonEmpty InlineEqual) oursRaw
                                    , theirsLines = map (singleIfNonEmpty InlineEqual) theirsRaw
                                    , isFallback  = False
                                    }
                            [h] ->
                                let (oSegs, tSegs, hasAnyEqual) = enrichConflictHunk h
                                in  if length oSegs == length oursRaw
                                        && length tSegs == length theirsRaw
                                        && hasAnyEqual
                                        then ConflictInlineView
                                            { oursLines   = oSegs
                                            , theirsLines = tSegs
                                            , isFallback  = False
                                            }
                                        else fallbackConflict oursRaw theirsRaw
                            _ ->
                                fallbackConflict oursRaw theirsRaw
  where
    fallbackConflict :: [Text] -> [Text] -> ConflictInlineView
    fallbackConflict os ts = ConflictInlineView
        { oursLines   = map (singleIfNonEmpty InlineChanged) os
        , theirsLines = map (singleIfNonEmpty InlineChanged) ts
        , isFallback  = True
        }

    hasExcessLines :: Int -> [a] -> Bool
    hasExcessLines lim xs = not (null (drop lim xs))

    exceedsInlineLimit :: TextLine -> Bool
    exceedsInlineLimit tl = Txt.compareLength tl.content maxInlineLineChars == GT

    splitSingleToken :: Text -> TextLine
    splitSingleToken raw = case Txt.stripSuffix "\n" raw of
        Just body -> TextLine { content = body, hasNewline = True }
        Nothing   -> TextLine { content = raw,  hasNewline = False }

    enrichConflictHunk :: DiffHunk -> ([[InlineSegment]], [[InlineSegment]], Bool)
    enrichConflictHunk h =
        let blocks :: [HunkBlock]
            blocks = groupHunkBlocks h
        in  goBlocks maxInlinePairsPerDiff False [] [] blocks
      where
        goBlocks ::
               Int
            -> Bool
            -> [[[InlineSegment]]]
            -> [[[InlineSegment]]]
            -> [HunkBlock]
            -> ([[InlineSegment]], [[InlineSegment]], Bool)
        goBlocks _ !anyEq revO revT [] =
            (concat (reverse revO), concat (reverse revT), anyEq)
        goBlocks inlineBudget !anyEq revO revT (blk : rest) = case blk of
            BlockContext numbered ->
                let segs :: [[InlineSegment]]
                    segs = map (\ (_, _, dl) -> singleIfNonEmpty InlineEqual (restoreToken dl)) numbered
                    hasNonSpace :: Bool
                    hasNonSpace = any (\ (_, _, dl) -> not (Txt.all Char.isSpace dl.content) && not (Txt.null dl.content)) numbered
                in  goBlocks inlineBudget (anyEq || hasNonSpace) (segs : revO) (segs : revT) rest
            BlockChange removed added ->
                let paired :: [PairedEntry]
                    paired = pairChangeBlock removed added

                    (oLines, tLines, nextInline, blkEq) =
                        evalConflictPairs inlineBudget False [] [] paired
                in  goBlocks nextInline (anyEq || blkEq) (oLines : revO) (tLines : revT) rest

        evalConflictPairs ::
               Int
            -> Bool
            -> [[InlineSegment]]
            -> [[InlineSegment]]
            -> [PairedEntry]
            -> ([[InlineSegment]], [[InlineSegment]], Int, Bool)
        evalConflictPairs inlineBudget !anyEq revO revT [] =
            (reverse revO, reverse revT, inlineBudget, anyEq)
        evalConflictPairs inlineBudget !anyEq revO revT (entry : rest) = case entry of
            PairRemovedOnly (_, dl) ->
                evalConflictPairs inlineBudget anyEq (plainChangedWithNewline dl : revO) revT rest
            PairAddedOnly (_, dl) ->
                evalConflictPairs inlineBudget anyEq revO (plainChangedWithNewline dl : revT) rest
            PairBoth (_, oDl) (_, tDl)
                | inlineBudget <= 0 ->
                    evalConflictPairs
                        0
                        anyEq
                        (plainChangedWithNewline oDl : revO)
                        (plainChangedWithNewline tDl : revT)
                        rest
                | otherwise ->
                    let res :: InlineDiffResult
                        res = computeInlineDiff oDl.content tDl.content
                    in  if res.isFallback
                            then evalConflictPairs
                                (inlineBudget - 1)
                                anyEq
                                (plainChangedWithNewline oDl : revO)
                                (plainChangedWithNewline tDl : revT)
                                rest
                            else evalConflictPairs
                                (inlineBudget - 1)
                                True
                                (appendNewlineSeg oDl.hasNewline res.oldSegments : revO)
                                (appendNewlineSeg tDl.hasNewline res.newSegments : revT)
                                rest

        restoreToken :: DiffLine -> Text
        restoreToken dl
            | dl.hasNewline = dl.content <> "\n"
            | otherwise     = dl.content

        plainChangedWithNewline :: DiffLine -> [InlineSegment]
        plainChangedWithNewline dl =
            appendNewlineSeg dl.hasNewline (singleIfNonEmpty InlineChanged dl.content)

        appendNewlineSeg :: Bool -> [InlineSegment] -> [InlineSegment]
        appendNewlineSeg False segs = segs
        appendNewlineSeg True  segs = coalesceSegments (segs <> [InlineSegment InlineEqual "\n"])

-- ---------------------------------------------------------------------------
-- 内部実装: Hunk ブロック分割・ペアリング・行生成
-- ---------------------------------------------------------------------------

data HunkBlock
    = BlockContext ![(Int, Int, DiffLine)]
    | BlockChange ![(Int, DiffLine)] ![(Int, DiffLine)]

data PairedEntry
    = PairBoth !(Int, DiffLine) !(Int, DiffLine)
    | PairRemovedOnly !(Int, DiffLine)
    | PairAddedOnly !(Int, DiffLine)

-- | hunk 内の各行へ 1 始まりの旧/新行番号を付与し、コンテキスト行ランと
-- 連続する (削除行群, 追加行群) 変更ブロックへ分割する。
-- 大規模ブロックでもスタック溢れを防ぐため、O(1) スタックの 'takeWhile'/'dropWhile' と遅延 'zip' を用いる。
groupHunkBlocks :: DiffHunk -> [HunkBlock]
groupHunkBlocks h =
    let startOld :: Int
        startOld = if h.oldCount == 0 then h.oldStart + 1 else h.oldStart

        startNew :: Int
        startNew = if h.newCount == 0 then h.newStart + 1 else h.newStart
    in  go startOld startNew h.lines
  where
    go :: Int -> Int -> [DiffLine] -> [HunkBlock]
    go _     _     [] = []
    go !oNo !nNo ls@(dl : _) = case dl.kind of
        ContextLine ->
            let ctxLines :: [DiffLine]
                ctxLines = takeWhile (\ x -> x.kind == ContextLine) ls

                rest :: [DiffLine]
                rest = dropWhile (\ x -> x.kind == ContextLine) ls

                numbered :: [(Int, Int, DiffLine)]
                numbered = zip3 [oNo ..] [nNo ..] ctxLines

                ctxLen :: Int
                ctxLen = strictLength ctxLines
            in  BlockContext numbered : go (oNo + ctxLen) (nNo + ctxLen) rest
        RemovedLine ->
            let remLines :: [DiffLine]
                remLines = takeWhile (\ x -> x.kind == RemovedLine) ls

                afterRem :: [DiffLine]
                afterRem = dropWhile (\ x -> x.kind == RemovedLine) ls

                addLines :: [DiffLine]
                addLines = takeWhile (\ x -> x.kind == AddedLine) afterRem

                rest :: [DiffLine]
                rest = dropWhile (\ x -> x.kind == AddedLine) afterRem

                numRem :: [(Int, DiffLine)]
                numRem = zip [oNo ..] remLines

                numAdd :: [(Int, DiffLine)]
                numAdd = zip [nNo ..] addLines
            in  BlockChange numRem numAdd : go (oNo + strictLength remLines) (nNo + strictLength addLines) rest
        AddedLine ->
            let addLines :: [DiffLine]
                addLines = takeWhile (\ x -> x.kind == AddedLine) ls

                rest :: [DiffLine]
                rest = dropWhile (\ x -> x.kind == AddedLine) ls

                numAdd :: [(Int, DiffLine)]
                numAdd = zip [nNo ..] addLines
            in  BlockChange [] numAdd : go oNo (nNo + strictLength addLines) rest

    strictLength :: [a] -> Int
    strictLength = foldl' (\ !acc _ -> acc + 1) 0

buildUnifiedHunkRows :: Int -> Int -> DiffHunk -> ([UnifiedDisplayRow], Int, Int, Bool)
buildUnifiedHunkRows initialBudget initialInline h =
    goBlocks initialBudget initialInline [] (groupHunkBlocks h)
  where
    goBlocks ::
           Int
        -> Int
        -> [[UnifiedDisplayRow]]
        -> [HunkBlock]
        -> ([UnifiedDisplayRow], Int, Int, Bool)
    goBlocks budget inlineBudget revChunks [] =
        (concat (reverse revChunks), budget, inlineBudget, False)
    goBlocks budget inlineBudget revChunks (blk : rest)
        | budget <= 0 =
            (concat (reverse revChunks), 0, inlineBudget, True)
        | otherwise = case blk of
            BlockContext ctxLines ->
                let (taken, leftover) = splitAt budget ctxLines
                    rowsOut :: [UnifiedDisplayRow]
                    rowsOut = map mkContextRow taken
                    used :: Int
                    used = length rowsOut
                in  if not (null leftover)
                        then (concat (reverse (rowsOut : revChunks)), 0, inlineBudget, True)
                        else goBlocks (budget - used) inlineBudget (rowsOut : revChunks) rest
            BlockChange removed added ->
                let (visRem, extraRem) = splitAt budget removed
                    remUsed :: Int
                    remUsed = length visRem
                in  if not (null extraRem)
                        then
                            let pairedPrefix :: [PairedEntry]
                                pairedPrefix =
                                    if isWithinLimit maxSmartPairBlockSize removed
                                        && isWithinLimit maxSmartPairBlockSize added
                                        then pairChangeBlock removed added
                                        else pairVisiblePrefix visRem added

                                (remRows, _, nextInline) =
                                    evalUnifiedPairs inlineBudget [] [] pairedPrefix

                                clippedRem :: [UnifiedDisplayRow]
                                clippedRem = take budget remRows
                            in  (concat (reverse (clippedRem : revChunks)), 0, nextInline, True)
                        else
                            let addBudget :: Int
                                addBudget = budget - remUsed

                                (visAdd, extraAdd) = splitAt addBudget added
                            in  if null extraAdd
                                    then
                                        let paired :: [PairedEntry]
                                            paired = pairChangeBlock visRem visAdd

                                            (remRows, addRows, nextInline) =
                                                evalUnifiedPairs inlineBudget [] [] paired

                                            blkRows :: [UnifiedDisplayRow]
                                            blkRows = remRows <> addRows

                                            used :: Int
                                            used = remUsed + length visAdd
                                        in  goBlocks (budget - used) nextInline (blkRows : revChunks) rest
                                    else
                                        let paired :: [PairedEntry]
                                            paired =
                                                if isWithinLimit maxSmartPairBlockSize visRem
                                                    && isWithinLimit maxSmartPairBlockSize added
                                                    then pairChangeBlock visRem added
                                                    else prefixPair visRem (take (max remUsed addBudget) added)

                                            (remRows, addRows, nextInline) =
                                                evalUnifiedPairs inlineBudget [] [] paired

                                            blkRows :: [UnifiedDisplayRow]
                                            blkRows = remRows <> take addBudget addRows
                                        in  (concat (reverse (blkRows : revChunks)), 0, nextInline, True)

    pairVisiblePrefix :: [(Int, DiffLine)] -> [(Int, DiffLine)] -> [PairedEntry]
    pairVisiblePrefix []       _        = []
    pairVisiblePrefix rs       []       = map PairRemovedOnly rs
    pairVisiblePrefix (r : rs) (a : as) = PairBoth r a : pairVisiblePrefix rs as

    mkContextRow :: (Int, Int, DiffLine) -> UnifiedDisplayRow
    mkContextRow (oNo, nNo, dl) =
        UnifiedContextRow oNo nNo dl.content dl.hasNewline

    evalUnifiedPairs ::
           Int
        -> [UnifiedDisplayRow]
        -> [UnifiedDisplayRow]
        -> [PairedEntry]
        -> ([UnifiedDisplayRow], [UnifiedDisplayRow], Int)
    evalUnifiedPairs inlineBudget revRem revAdd [] =
        (reverse revRem, reverse revAdd, inlineBudget)
    evalUnifiedPairs inlineBudget revRem revAdd (entry : rest) = case entry of
        PairRemovedOnly (oNo, dl) ->
            evalUnifiedPairs inlineBudget (mkPlainRemoved oNo dl : revRem) revAdd rest
        PairAddedOnly (nNo, dl) ->
            evalUnifiedPairs inlineBudget revRem (mkPlainAdded nNo dl : revAdd) rest
        PairBoth (oNo, oDl) (nNo, nDl)
            | inlineBudget <= 0 ->
                evalUnifiedPairs
                    0
                    (mkPlainRemoved oNo oDl : revRem)
                    (mkPlainAdded nNo nDl : revAdd)
                    rest
            | otherwise ->
                let (oldContent, newContent) = case computeInlineDiff oDl.content nDl.content of
                        InlineDiffFallback oldTxt newTxt ->
                            (PlainLineContent oldTxt, PlainLineContent newTxt)
                        InlineDiffDetailed oldSegs newSegs ->
                            (HighlightedLineContent oldSegs, HighlightedLineContent newSegs)

                    rRow :: UnifiedDisplayRow
                    rRow = UnifiedRemovedRow oNo oldContent oDl.hasNewline

                    aRow :: UnifiedDisplayRow
                    aRow = UnifiedAddedRow nNo newContent nDl.hasNewline
                in  evalUnifiedPairs (inlineBudget - 1) (rRow : revRem) (aRow : revAdd) rest

    mkPlainRemoved :: Int -> DiffLine -> UnifiedDisplayRow
    mkPlainRemoved oNo dl =
        UnifiedRemovedRow oNo (PlainLineContent dl.content) dl.hasNewline

    mkPlainAdded :: Int -> DiffLine -> UnifiedDisplayRow
    mkPlainAdded nNo dl =
        UnifiedAddedRow nNo (PlainLineContent dl.content) dl.hasNewline

buildSideBySideHunkRows :: Int -> Int -> DiffHunk -> ([SideBySideDisplayRow], Int, Int, Bool)
buildSideBySideHunkRows initialBudget initialInline h =
    goBlocks initialBudget initialInline [] (groupHunkBlocks h)
  where
    goBlocks ::
           Int
        -> Int
        -> [[SideBySideDisplayRow]]
        -> [HunkBlock]
        -> ([SideBySideDisplayRow], Int, Int, Bool)
    goBlocks budget inlineBudget revChunks [] =
        (concat (reverse revChunks), budget, inlineBudget, False)
    goBlocks budget inlineBudget revChunks (blk : rest)
        | budget <= 0 =
            (concat (reverse revChunks), 0, inlineBudget, True)
        | otherwise = case blk of
            BlockContext ctxLines ->
                let (taken, leftover) = splitAt budget ctxLines
                    rowsOut :: [SideBySideDisplayRow]
                    rowsOut = map (\ (oNo, nNo, dl) -> SbsContextRow oNo nNo dl.content dl.hasNewline) taken
                    used :: Int
                    used = length rowsOut
                in  if not (null leftover)
                        then (concat (reverse (rowsOut : revChunks)), 0, inlineBudget, True)
                        else goBlocks (budget - used) inlineBudget (rowsOut : revChunks) rest
            BlockChange removed added ->
                let planEntries :: [SbsPlanEntry]
                    planEntries =
                        if isWithinLimit maxSmartPairBlockSize removed
                            && isWithinLimit maxSmartPairBlockSize added
                            then compactSideBySideEntries (pairChangeBlock removed added)
                            else streamPrefixSbs removed added

                    (takenEntries, leftover) = splitAt budget planEntries

                    (rowsOut, nextInline) = evalSideBySideEntries inlineBudget [] takenEntries

                    used :: Int
                    used = length rowsOut
                in  if not (null leftover)
                        then (concat (reverse (rowsOut : revChunks)), 0, nextInline, True)
                        else goBlocks (budget - used) nextInline (rowsOut : revChunks) rest

    evalSideBySideEntries ::
           Int
        -> [SideBySideDisplayRow]
        -> [SbsPlanEntry]
        -> ([SideBySideDisplayRow], Int)
    evalSideBySideEntries inlineBudget revRows [] =
        (reverse revRows, inlineBudget)
    evalSideBySideEntries inlineBudget revRows (entry : rest) = case entry of
        SbsPlanPaired (oNo, oDl) (nNo, nDl)
            | inlineBudget <= 0 ->
                let row :: SideBySideDisplayRow
                    row = SbsChangeRow (SbsModifiedPair (mkPlainCell oNo oDl) (mkPlainCell nNo nDl))
                in  evalSideBySideEntries 0 (row : revRows) rest
            | otherwise ->
                let (leftContent, rightContent) = case computeInlineDiff oDl.content nDl.content of
                        InlineDiffFallback oldTxt newTxt ->
                            (PlainLineContent oldTxt, PlainLineContent newTxt)
                        InlineDiffDetailed oldSegs newSegs ->
                            (HighlightedLineContent oldSegs, HighlightedLineContent newSegs)

                    leftCell :: DiffSideCell
                    leftCell = DiffSideCell
                        { lineNumber = oNo
                        , content    = leftContent
                        , hasNewline = oDl.hasNewline
                        }

                    rightCell :: DiffSideCell
                    rightCell = DiffSideCell
                        { lineNumber = nNo
                        , content    = rightContent
                        , hasNewline = nDl.hasNewline
                        }
                in  evalSideBySideEntries
                        (inlineBudget - 1)
                        (SbsChangeRow (SbsModifiedPair leftCell rightCell) : revRows)
                        rest
        SbsPlanRemovedOnly (oNo, dl) ->
            evalSideBySideEntries inlineBudget (SbsChangeRow (SbsRemovedOnly (mkPlainCell oNo dl)) : revRows) rest
        SbsPlanAddedOnly (nNo, dl) ->
            evalSideBySideEntries inlineBudget (SbsChangeRow (SbsAddedOnly (mkPlainCell nNo dl)) : revRows) rest
        SbsPlanUnpairedBoth (oNo, oDl) (nNo, nDl) ->
            let row :: SideBySideDisplayRow
                row = SbsChangeRow (SbsModifiedPair (mkPlainCell oNo oDl) (mkPlainCell nNo nDl))
            in  evalSideBySideEntries inlineBudget (row : revRows) rest

    mkPlainCell :: Int -> DiffLine -> DiffSideCell
    mkPlainCell lineNo dl = DiffSideCell
        { lineNumber = lineNo
        , content    = PlainLineContent dl.content
        , hasNewline = dl.hasNewline
        }

data SbsPlanEntry
    = SbsPlanPaired !(Int, DiffLine) !(Int, DiffLine)
    | SbsPlanRemovedOnly !(Int, DiffLine)
    | SbsPlanAddedOnly !(Int, DiffLine)
    | SbsPlanUnpairedBoth !(Int, DiffLine) !(Int, DiffLine)

-- | ペア済みアンカー ('PairBoth') 間に挟まれた未ペア削除行・追加行を、
-- 両側の順序を保ったまま横に詰めて不要な空行ギャップを抑える。
compactSideBySideEntries :: [PairedEntry] -> [SbsPlanEntry]
compactSideBySideEntries = go [] []
  where
    go :: [(Int, DiffLine)] -> [(Int, DiffLine)] -> [PairedEntry] -> [SbsPlanEntry]
    go revR revA [] = flushUnpaired (reverse revR) (reverse revA)
    go revR revA (entry : rest) = case entry of
        PairRemovedOnly r -> go (r : revR) revA rest
        PairAddedOnly a   -> go revR (a : revA) rest
        PairBoth r a      ->
            flushUnpaired (reverse revR) (reverse revA)
                <> (SbsPlanPaired r a : go [] [] rest)

    flushUnpaired :: [(Int, DiffLine)] -> [(Int, DiffLine)] -> [SbsPlanEntry]
    flushUnpaired []       []       = []
    flushUnpaired (r : rs) []       = SbsPlanRemovedOnly r : flushUnpaired rs []
    flushUnpaired []       (a : as) = SbsPlanAddedOnly a : flushUnpaired [] as
    flushUnpaired (r : rs) (a : as) = SbsPlanUnpairedBoth r a : flushUnpaired rs as

-- | 大規模変更ブロック (片側 > 'maxSmartPairBlockSize') 向けに先頭から逐次ペアリングし、
-- O(budget) 時間・O(1) 追加空間で 'SbsPlanEntry' 列を生成する。
streamPrefixSbs :: [(Int, DiffLine)] -> [(Int, DiffLine)] -> [SbsPlanEntry]
streamPrefixSbs []       []       = []
streamPrefixSbs (r : rs) []       = SbsPlanRemovedOnly r : streamPrefixSbs rs []
streamPrefixSbs []       (a : as) = SbsPlanAddedOnly a : streamPrefixSbs [] as
streamPrefixSbs (r : rs) (a : as) = SbsPlanPaired r a : streamPrefixSbs rs as

isWithinLimit :: Int -> [a] -> Bool
isWithinLimit lim xs = null (drop lim xs)

prefixPair :: [(Int, DiffLine)] -> [(Int, DiffLine)] -> [PairedEntry]
prefixPair []       as       = map PairAddedOnly as
prefixPair rs       []       = map PairRemovedOnly rs
prefixPair (r : rs) (a : as) = PairBoth r a : prefixPair rs as

-- | 変更ブロック内の削除行群と追加行群を、両側の順序を厳密に保持しつつペアリングする。
-- 片側でも 'maxSmartPairBlockSize' を超える場合は 'length' による全走査を行わず遅延先頭ペアリングへ切り替える。
pairChangeBlock :: [(Int, DiffLine)] -> [(Int, DiffLine)] -> [PairedEntry]
pairChangeBlock []      added   = map PairAddedOnly added
pairChangeBlock removed []      = map PairRemovedOnly removed
pairChangeBlock removed added
    | isWithinLimit maxSmartPairBlockSize removed
        && isWithinLimit maxSmartPairBlockSize added =
        let rLen :: Int
            rLen = length removed

            aLen :: Int
            aLen = length added
        in  if rLen == aLen
                then zipWith PairBoth removed added
                else smartPairBlock rLen aLen removed added
    | otherwise =
        prefixPair removed added

-- | 小規模ブロック (最大 16x16) 向けに文字多重集合類似度の総和を最大化する順序保存 DP を行う。
smartPairBlock :: Int -> Int -> [(Int, DiffLine)] -> [(Int, DiffLine)] -> [PairedEntry]
smartPairBlock rLen aLen removed added =
    let rArr :: Array Int (Int, DiffLine)
        rArr = Arr.listArray (0, rLen - 1) removed

        aArr :: Array Int (Int, DiffLine)
        aArr = Arr.listArray (0, aLen - 1) added

        rHists :: Array Int (Maybe (Int, Map Char Int))
        rHists = Arr.listArray (0, rLen - 1) (map (buildCharHist . (.content) . snd) removed)

        aHists :: Array Int (Maybe (Int, Map Char Int))
        aHists = Arr.listArray (0, aLen - 1) (map (buildCharHist . (.content) . snd) added)

        scores :: Array (Int, Int) Int
        scores = Arr.array ((0, 0), (rLen - 1, aLen - 1))
            [ ((i, j), similarityScore (rHists Arr.! i) (aHists Arr.! j))
            | i <- [0 .. rLen - 1]
            , j <- [0 .. aLen - 1]
            ]

        dp :: Array (Int, Int) Int
        dp = Arr.array ((0, 0), (rLen, aLen))
            [ ((i, j), cellVal i j)
            | i <- [0 .. rLen]
            , j <- [0 .. aLen]
            ]

        cellVal :: Int -> Int -> Int
        cellVal i j
            | i == rLen || j == aLen = 0
            | otherwise =
                let skipR :: Int
                    skipR = dp Arr.! (i + 1, j)

                    skipA :: Int
                    skipA = dp Arr.! (i, j + 1)

                    sc :: Int
                    sc = scores Arr.! (i, j)

                    bestSkip :: Int
                    bestSkip = max skipR skipA
                in  if sc > 0
                        then max bestSkip (sc + dp Arr.! (i + 1, j + 1))
                        else bestSkip

        reconstruct :: Int -> Int -> [PairedEntry]
        reconstruct i j
            | i == rLen && j == aLen = []
            | i == rLen              = PairAddedOnly (aArr Arr.! j) : reconstruct i (j + 1)
            | j == aLen              = PairRemovedOnly (rArr Arr.! i) : reconstruct (i + 1) j
            | otherwise =
                let sc :: Int
                    sc = scores Arr.! (i, j)

                    curVal :: Int
                    curVal = dp Arr.! (i, j)
                in  if sc > 0 && curVal == sc + dp Arr.! (i + 1, j + 1)
                        then PairBoth (rArr Arr.! i) (aArr Arr.! j) : reconstruct (i + 1) (j + 1)
                        else if curVal == dp Arr.! (i + 1, j)
                            then PairRemovedOnly (rArr Arr.! i) : reconstruct (i + 1) j
                            else PairAddedOnly (aArr Arr.! j) : reconstruct i (j + 1)
    in  reconstruct 0 0
  where
    histSampleChars :: Int
    histSampleChars = 512

    buildCharHist :: Text -> Maybe (Int, Map Char Int)
    buildCharHist txt
        | Txt.null txt || Txt.compareLength txt maxInlineLineChars == GT = Nothing
        | otherwise =
            let sample :: Text
                sample = Txt.take histSampleChars txt

                (cnt, mp) = Txt.foldl' step (0, Map.empty) sample
            in  if cnt == 0 then Nothing else Just (cnt, mp)
      where
        step :: (Int, Map Char Int) -> Char -> (Int, Map Char Int)
        step (!n, !acc) ch
            | Char.isSpace ch = (n, acc)
            | otherwise       = (n + 1, Map.insertWith (+) ch 1 acc)

    similarityScore :: Maybe (Int, Map Char Int) -> Maybe (Int, Map Char Int) -> Int
    similarityScore Nothing _ = 0
    similarityScore _ Nothing = 0
    similarityScore (Just (cntA, mapA)) (Just (cntB, mapB)) =
        let shared :: Int
            shared = Map.foldl' (+) 0 (Map.intersectionWith min mapA mapB)
        in  if shared > 0 && shared * 4 >= min cntA cntB
                then max 1 ((shared * 1000) `div` (cntA + cntB))
                else 0
