{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE ScopedTypeVariables   #-}

module TamaTsuzura.Common.InlineDiff
    ( -- * 計算量・メモリ安全上限
      maxInlineLineChars
    , maxInlineHalfDistance
    , maxInlineWorkSteps
    , maxSmartPairBlockSize
    , maxInlinePairsPerDiff
    , maxConflictInlineLines
      -- * インライン差分・表示行データ型
    , InlineSegmentKind(..)
    , InlineSegment(..)
    , InlineDiffResult(..)
    , DiffDisplayMode(..)
    , DiffSideCell(..)
    , UnifiedDisplayRow(..)
    , SideBySideDisplayRow(..)
    , UnifiedHunkView(..)
    , SideBySideHunkView(..)
    , ConflictInlineView(..)
      -- * トークン化・行ペアインライン差分
    , tokenizeInline
    , computeInlineDiff
      -- * Unified / Side-by-Side 表示行生成
    , buildUnifiedDiffView
    , buildSideBySideDiffView
      -- * 3-way マージ競合ブロック向けインライン差分
    , computeConflictInline
    ) where

import           Control.Monad.ST        (ST, runST)
import           Data.Array              (Array)
import qualified Data.Array              as Arr
import           Data.Array.ST           (STUArray)
import qualified Data.Array.ST           as STArr
import           Data.Array.Unboxed      (UArray)
import qualified Data.Array.Unboxed      as UArr
import qualified Data.Char               as Char
import           Data.Map.Strict         (Map)
import qualified Data.Map.Strict         as Map
import           Data.STRef              (STRef, newSTRef, readSTRef, writeSTRef)
import           Data.Text               (Text)
import qualified Data.Text               as Txt
import           TamaTsuzura.Common.Diff
    ( DiffHunk(..)
    , DiffLine(..)
    , DiffLineKind(..)
    , ParsedDiff(..)
    , TextLine(..)
    , generateDiffFromLinesWithContext
    )

-- | 単一行のインライン差分計算を許容する最大文字数。
-- @Txt.compareLength@ で O(maxInlineLineChars) に境界判定することで、
-- 数 MiB の単一行（minify 済みテキスト等）でも Wasm メモリ枯渇や UI フリーズを防ぐ。
maxInlineLineChars :: Int
maxInlineLineChars = 4096

-- | トークン単位 Myers 双方向探索の片側最大編集距離 (合計最大編集距離は約 2 倍)。
-- 作業用 @STUArray@ を約 2 KiB に固定し、32-bit Wasm 環境でも安全に実行する。
maxInlineHalfDistance :: Int
maxInlineHalfDistance = 256

-- | 1 行ペアあたりの Myers 探索対角線ステップ総量上限。
-- 単一分割で @maxInlineHalfDistance = 256@ まで到達可能 (必要ステップ数 66,304) としつつ、
-- 再帰分割全体の累積コストを 80,000 ステップ以下に抑えて病的入力での UI フリーズを防ぐ。
maxInlineWorkSteps :: Int
maxInlineWorkSteps = 80000

-- | 削除行・追加行の行数が異なる変更ブロックで順序保存の類似度ペアリング (O(R*A)) を行う最大行数。
-- これを超える大規模書き換えブロックは O(min R A) の先頭 1 対 1 ペアリングへ切り替える。
maxSmartPairBlockSize :: Int
maxSmartPairBlockSize = 16

-- | 1 回の差分ビュー描画でインライン差分を計算する行ペア数の上限。
-- 大規模差分で「すべて表示」を選んだ際でも Wasm の応答性を維持するため、超過分は行単位表示へフォールバックする。
maxInlinePairsPerDiff :: Int
maxInlinePairsPerDiff = 300

-- | 3-way マージ競合ブロック 1 件あたりにインライン差分を適用する片側最大行数。
maxConflictInlineLines :: Int
maxConflictInlineLines = 64

-- | インライン差分における 1 セグメントの変更種別。
data InlineSegmentKind
    = InlineEqual
      -- ^ 旧・新テキスト間で共通の断片
    | InlineChanged
      -- ^ 削除または追加として強調表示する差分断片
    deriving (Eq, Ord, Enum, Bounded, Show)

-- | 行内の連続した同一種別テキスト断片。
-- 不変条件: 空文字列は含まず、同一リスト内で隣接する要素は必ず異なる 'InlineSegmentKind' を持つ。
data InlineSegment = InlineSegment
    { kind :: !InlineSegmentKind
      -- ^ 共通断片か変更断片か
    , text :: !Text
      -- ^ 断片テキスト (非空)
    } deriving (Eq, Show)

-- | 2 行間のインライン差分計算結果。
-- 不変条件:
--   * @Txt.concat (map (.text) oldSegments) == oldLine@
--   * @Txt.concat (map (.text) newSegments) == newLine@
--   * 共通断片 ('InlineEqual') の連結テキストは旧側・新側で必ず一致する。
data InlineDiffResult = InlineDiffResult
    { oldSegments :: ![InlineSegment]
      -- ^ 旧行側のセグメント列
    , newSegments :: ![InlineSegment]
      -- ^ 新行側のセグメント列
    , isFallback  :: !Bool
      -- ^ 長さ・編集距離・低類似度等により行単位表示へフォールバックした場合 'True'
    } deriving (Eq, Show)

-- | 差分ビューのレイアウトモード。
data DiffDisplayMode
    = DiffModeUnified
      -- ^ 従来の単一カラム Unified 表示
    | DiffModeSideBySide
      -- ^ 広幅画面向けの左右並列 Side-by-Side 表示
    deriving (Eq, Ord, Enum, Bounded, Show)

-- | Side-by-Side 表示における片側 1 セル分の行情報。
data DiffSideCell = DiffSideCell
    { lineNumber :: !Int
      -- ^ 1 始まりの行番号
    , kind       :: !DiffLineKind
      -- ^ 行種別 ('RemovedLine' または 'AddedLine')
    , content    :: !Text
      -- ^ 末尾改行を除いた行内容
    , hasNewline :: !Bool
      -- ^ 末尾改行 (@\n@) の有無
    , segments   :: ![InlineSegment]
      -- ^ インライン差分セグメント列 (フォールバック時は全体単一セグメントまたは空)
    , hasInline  :: !Bool
      -- ^ インライン強調 (<mark>) を適用すべきか
    } deriving (Eq, Show)

-- | Unified 表示における 1 行分の行番号・インライン情報付き表現。
data UnifiedDisplayRow = UnifiedDisplayRow
    { oldLineNo  :: !(Maybe Int)
      -- ^ 旧テキスト側の 1 始まり行番号 (追加行は 'Nothing')
    , newLineNo  :: !(Maybe Int)
      -- ^ 新テキスト側の 1 始まり行番号 (削除行は 'Nothing')
    , kind       :: !DiffLineKind
      -- ^ 行種別 (コンテキスト / 削除 / 追加)
    , content    :: !Text
      -- ^ 末尾改行を除いた行内容
    , hasNewline :: !Bool
      -- ^ 末尾改行 (@\n@) の有無
    , segments   :: ![InlineSegment]
      -- ^ インライン差分セグメント列
    , hasInline  :: !Bool
      -- ^ インライン強調 (<mark>) を適用すべきか
    } deriving (Eq, Show)

-- | Side-by-Side 表示における 1 行分の左右ペア表現。
data SideBySideDisplayRow
    = SbsContextRow !Int !Int !Text !Bool
      -- ^ 変更なしの共通行 (旧行番号, 新行番号, 行内容, 末尾改行有無)
    | SbsChangeRow !(Maybe DiffSideCell) !(Maybe DiffSideCell)
      -- ^ 変更行ペア (左: 旧/削除セル, 右: 新/追加セル。片側のみの場合は他方が 'Nothing')
    deriving (Eq, Show)

-- | 行番号・インライン差分を付与済みの Unified 表示用 hunk。
data UnifiedHunkView = UnifiedHunkView
    { hunk :: !DiffHunk
      -- ^ 元の 'DiffHunk' (ヘッダ範囲表示用)
    , rows :: ![UnifiedDisplayRow]
      -- ^ 表示行予算内に収まる Unified 表示行リスト
    } deriving (Eq, Show)

-- | 行番号・インライン差分を付与済みの Side-by-Side 表示用 hunk。
data SideBySideHunkView = SideBySideHunkView
    { hunk :: !DiffHunk
      -- ^ 元の 'DiffHunk' (ヘッダ範囲表示用)
    , rows :: ![SideBySideDisplayRow]
      -- ^ 表示行予算内に収まる Side-by-Side 表示行リスト
    } deriving (Eq, Show)

-- | 3-way マージの競合ブロック 1 件に対するインライン強調結果。
-- 不変条件:
--   * @Txt.concat (concatMap (map (.text)) oursLines) == Txt.concat origOurs@
--   * @Txt.concat (concatMap (map (.text)) theirsLines) == Txt.concat origTheirs@
data ConflictInlineView = ConflictInlineView
    { oursLines   :: ![[InlineSegment]]
      -- ^ ローカル (@ours@) 側の各行セグメント列 (元の末尾改行を保持)
    , theirsLines :: ![[InlineSegment]]
      -- ^ サーバ (@theirs@) 側の各行セグメント列 (元の末尾改行を保持)
    , isFallback  :: !Bool
      -- ^ 計算上限超過または一致部分ゼロにより強調を行わない場合 'True'
    } deriving (Eq, Show)

-- ---------------------------------------------------------------------------
-- トークン化と単一行ペアのインライン差分
-- ---------------------------------------------------------------------------

-- | 日本語と英数字が混在する文章をインライン差分向けトークン列へ分解する。
-- ASCII 英数字の連続 (@[A-Za-z0-9]+@) は単語単位でまとめ、日本語文字・記号・空白・アンダースコア等は
-- 1 文字単位に分解することで、日本語長文段落の変更と英語単語の変更の双方を視認性良く強調する。
-- 任意のテキスト @t@ に対して @Txt.concat (tokenizeInline t) == t@ を満たす。
tokenizeInline :: Text -> [Text]
tokenizeInline txt
    | Txt.null txt = []
    | otherwise    = go txt
  where
    go :: Text -> [Text]
    go remaining = case Txt.uncons remaining of
        Nothing -> []
        Just (ch, rest)
            | isAsciiAlphaNum ch ->
                let (wordTok, afterWord) = Txt.span isAsciiAlphaNum remaining
                in  wordTok : go afterWord
            | otherwise ->
                Txt.singleton ch : go rest

    isAsciiAlphaNum :: Char -> Bool
    isAsciiAlphaNum c =
        Char.isAsciiLower c
            || Char.isAsciiUpper c
            || Char.isDigit c

-- | 旧行と新行の間のインライン差分（文字／単語ハイブリッド単位）を計算する。
-- 単一行長上限 ('maxInlineLineChars')、編集距離上限 ('maxInlineHalfDistance')、
-- ステップ予算 ('maxInlineWorkSteps')、または低類似度／空白のみ一致条件に該当した場合は
-- 行単位フォールバック ('isFallback' = @True@) を返す。
computeInlineDiff :: Text -> Text -> InlineDiffResult
computeInlineDiff oldLine newLine
    | oldLine == newLine = InlineDiffResult
        { oldSegments = singleIfNonEmpty InlineEqual oldLine
        , newSegments = singleIfNonEmpty InlineEqual newLine
        , isFallback  = False
        }
    | Txt.null oldLine || Txt.null newLine = fallbackInlineDiff oldLine newLine
    | Txt.compareLength oldLine maxInlineLineChars == GT
        || Txt.compareLength newLine maxInlineLineChars == GT =
        fallbackInlineDiff oldLine newLine
    | otherwise =
        let oldTokens :: [Text]
            oldTokens = tokenizeInline oldLine

            newTokens :: [Text]
            newTokens = tokenizeInline newLine
        in  case computeTokenEditScript oldTokens newTokens of
                Nothing -> fallbackInlineDiff oldLine newLine
                Just edits ->
                    let (oldSegs, newSegs) = editsToSegments edits
                        eqChars :: Int
                        eqChars = foldl'
                            (\ acc seg -> if seg.kind == InlineEqual then acc + Txt.length seg.text else acc)
                            0
                            oldSegs

                        oldChars :: Int
                        oldChars = Txt.length oldLine

                        newChars :: Int
                        newChars = Txt.length newLine

                        onlyWhitespaceEqual :: Bool
                        onlyWhitespaceEqual =
                            all (\ seg -> seg.kind /= InlineEqual || Txt.all Char.isSpace seg.text) oldSegs

                        isTooDissimilar :: Bool
                        isTooDissimilar =
                            eqChars == 0
                                || onlyWhitespaceEqual
                                || (eqChars * 4 < min oldChars newChars && eqChars * 5 < max oldChars newChars)
                    in  if isTooDissimilar
                            then fallbackInlineDiff oldLine newLine
                            else InlineDiffResult
                                { oldSegments = oldSegs
                                , newSegments = newSegs
                                , isFallback  = False
                                }

fallbackInlineDiff :: Text -> Text -> InlineDiffResult
fallbackInlineDiff oldLine newLine = InlineDiffResult
    { oldSegments = singleIfNonEmpty InlineChanged oldLine
    , newSegments = singleIfNonEmpty InlineChanged newLine
    , isFallback  = True
    }

singleIfNonEmpty :: InlineSegmentKind -> Text -> [InlineSegment]
singleIfNonEmpty kindVal txt
    | Txt.null txt = []
    | otherwise    = [InlineSegment kindVal txt]

-- ---------------------------------------------------------------------------
-- Unified / Side-by-Side 表示行構築
-- ---------------------------------------------------------------------------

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
    mkContextRow (oNo, nNo, dl) = UnifiedDisplayRow
        { oldLineNo  = Just oNo
        , newLineNo  = Just nNo
        , kind       = ContextLine
        , content    = dl.content
        , hasNewline = dl.hasNewline
        , segments   = singleIfNonEmpty InlineEqual dl.content
        , hasInline  = False
        }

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
                let res :: InlineDiffResult
                    res = computeInlineDiff oDl.content nDl.content

                    rRow :: UnifiedDisplayRow
                    rRow = UnifiedDisplayRow
                        { oldLineNo  = Just oNo
                        , newLineNo  = Nothing
                        , kind       = RemovedLine
                        , content    = oDl.content
                        , hasNewline = oDl.hasNewline
                        , segments   = res.oldSegments
                        , hasInline  = not res.isFallback
                        }

                    aRow :: UnifiedDisplayRow
                    aRow = UnifiedDisplayRow
                        { oldLineNo  = Nothing
                        , newLineNo  = Just nNo
                        , kind       = AddedLine
                        , content    = nDl.content
                        , hasNewline = nDl.hasNewline
                        , segments   = res.newSegments
                        , hasInline  = not res.isFallback
                        }
                in  evalUnifiedPairs (inlineBudget - 1) (rRow : revRem) (aRow : revAdd) rest

    mkPlainRemoved :: Int -> DiffLine -> UnifiedDisplayRow
    mkPlainRemoved oNo dl = UnifiedDisplayRow
        { oldLineNo  = Just oNo
        , newLineNo  = Nothing
        , kind       = RemovedLine
        , content    = dl.content
        , hasNewline = dl.hasNewline
        , segments   = singleIfNonEmpty InlineChanged dl.content
        , hasInline  = False
        }

    mkPlainAdded :: Int -> DiffLine -> UnifiedDisplayRow
    mkPlainAdded nNo dl = UnifiedDisplayRow
        { oldLineNo  = Nothing
        , newLineNo  = Just nNo
        , kind       = AddedLine
        , content    = dl.content
        , hasNewline = dl.hasNewline
        , segments   = singleIfNonEmpty InlineChanged dl.content
        , hasInline  = False
        }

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
                    row = SbsChangeRow
                        (Just (mkPlainCell oNo RemovedLine oDl))
                        (Just (mkPlainCell nNo AddedLine nDl))
                in  evalSideBySideEntries 0 (row : revRows) rest
            | otherwise ->
                let res :: InlineDiffResult
                    res = computeInlineDiff oDl.content nDl.content

                    leftCell :: DiffSideCell
                    leftCell = DiffSideCell
                        { lineNumber = oNo
                        , kind       = RemovedLine
                        , content    = oDl.content
                        , hasNewline = oDl.hasNewline
                        , segments   = res.oldSegments
                        , hasInline  = not res.isFallback
                        }

                    rightCell :: DiffSideCell
                    rightCell = DiffSideCell
                        { lineNumber = nNo
                        , kind       = AddedLine
                        , content    = nDl.content
                        , hasNewline = nDl.hasNewline
                        , segments   = res.newSegments
                        , hasInline  = not res.isFallback
                        }
                in  evalSideBySideEntries
                        (inlineBudget - 1)
                        (SbsChangeRow (Just leftCell) (Just rightCell) : revRows)
                        rest
        SbsPlanUnpaired mRem mAdd ->
            let row :: SideBySideDisplayRow
                row = SbsChangeRow
                    (fmap (\ (oNo, dl) -> mkPlainCell oNo RemovedLine dl) mRem)
                    (fmap (\ (nNo, dl) -> mkPlainCell nNo AddedLine dl) mAdd)
            in  evalSideBySideEntries inlineBudget (row : revRows) rest

    mkPlainCell :: Int -> DiffLineKind -> DiffLine -> DiffSideCell
    mkPlainCell lineNo lineKind dl = DiffSideCell
        { lineNumber = lineNo
        , kind       = lineKind
        , content    = dl.content
        , hasNewline = dl.hasNewline
        , segments   = singleIfNonEmpty InlineChanged dl.content
        , hasInline  = False
        }

data SbsPlanEntry
    = SbsPlanPaired !(Int, DiffLine) !(Int, DiffLine)
    | SbsPlanUnpaired !(Maybe (Int, DiffLine)) !(Maybe (Int, DiffLine))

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
    flushUnpaired (r : rs) []       = SbsPlanUnpaired (Just r) Nothing : flushUnpaired rs []
    flushUnpaired []       (a : as) = SbsPlanUnpaired Nothing (Just a) : flushUnpaired [] as
    flushUnpaired (r : rs) (a : as) = SbsPlanUnpaired (Just r) (Just a) : flushUnpaired rs as

-- | 大規模変更ブロック (片側 > 'maxSmartPairBlockSize') 向けに先頭から逐次ペアリングし、
-- O(budget) 時間・O(1) 追加空間で 'SbsPlanEntry' 列を生成する。
streamPrefixSbs :: [(Int, DiffLine)] -> [(Int, DiffLine)] -> [SbsPlanEntry]
streamPrefixSbs []       []       = []
streamPrefixSbs (r : rs) []       = SbsPlanUnpaired (Just r) Nothing : streamPrefixSbs rs []
streamPrefixSbs []       (a : as) = SbsPlanUnpaired Nothing (Just a) : streamPrefixSbs [] as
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

-- ---------------------------------------------------------------------------
-- 内部実装: 有界線形空間 Myers トークン差分エンジン
-- ---------------------------------------------------------------------------

data TokenEdit
    = TokEqual !Text
    | TokRemove !Text
    | TokAdd !Text

data TokenMiddleSplit = TokenMiddleSplit
    { leftOldEnd    :: !Int
    , leftNewEnd    :: !Int
    , snakeStartOld :: !Int
    , snakeStartNew :: !Int
    , snakeEndOld   :: !Int
    , snakeEndNew   :: !Int
    , rightOldStart :: !Int
    , rightNewStart :: !Int
    , editBefore    :: !(Maybe TokenEdit)
    , editAfter     :: !(Maybe TokenEdit)
    }

computeTokenEditScript :: [Text] -> [Text] -> Maybe [TokenEdit]
computeTokenEditScript oldTokens newTokens =
    let (revPrefix, oldAfterPrefix, newAfterPrefix) = stripCommonPrefix [] oldTokens newTokens
        (oldMid, newMid, suffixTokens) = stripCommonSuffix oldAfterPrefix newAfterPrefix
        suffixOps :: [TokenEdit]
        suffixOps = map TokEqual suffixTokens

        mMidAndSuffix :: Maybe [TokenEdit]
        mMidAndSuffix
            | null oldMid && null newMid = Just suffixOps
            | null oldMid                = Just (foldr ((:) . TokAdd) suffixOps newMid)
            | null newMid                = Just (foldr ((:) . TokRemove) suffixOps oldMid)
            | otherwise                  =
                let (n, m, oldArr, newArr, oldIds, newIds) = internTokens oldMid newMid
                    maxHalf :: Int
                    maxHalf = min maxInlineHalfDistance ((n + m + 1) `div` 2)

                    offset :: Int
                    offset = maxHalf + 1

                    bufLen :: Int
                    bufLen = 2 * maxHalf + 3
                in  runST $ do
                        vFwd <- STArr.newArray (0, bufLen - 1) 0 :: ST s (STUArray s Int Int)
                        vBwd <- STArr.newArray (0, bufLen - 1) 0 :: ST s (STUArray s Int Int)
                        budgetRef <- newSTRef maxInlineWorkSteps
                        diffTokenRange oldArr newArr oldIds newIds vFwd vBwd offset maxHalf budgetRef 0 n 0 m suffixOps
    in  fmap (prependRevEqual revPrefix) mMidAndSuffix
  where
    stripCommonPrefix :: [Text] -> [Text] -> [Text] -> ([Text], [Text], [Text])
    stripCommonPrefix acc (o : os) (n : ns)
        | o == n    = stripCommonPrefix (o : acc) os ns
    stripCommonPrefix acc os ns = (acc, os, ns)

    stripCommonSuffix :: [Text] -> [Text] -> ([Text], [Text], [Text])
    stripCommonSuffix [] ns = ([], ns, [])
    stripCommonSuffix os [] = (os, [], [])
    stripCommonSuffix os ns = goSuffix [] (reverse os) (reverse ns)

    goSuffix :: [Text] -> [Text] -> [Text] -> ([Text], [Text], [Text])
    goSuffix acc (o : os) (n : ns)
        | o == n    = goSuffix (o : acc) os ns
    goSuffix acc os ns = (reverse os, reverse ns, acc)

    prependRevEqual :: [Text] -> [TokenEdit] -> [TokenEdit]
    prependRevEqual revPrefix tailOps =
        foldl' (\ acc tok -> TokEqual tok : acc) tailOps revPrefix

internTokens ::
       [Text]
    -> [Text]
    -> (Int, Int, Array Int Text, Array Int Text, UArray Int Int, UArray Int Int)
internTokens oldTokens newTokens =
    let n :: Int
        n = length oldTokens

        m :: Int
        m = length newTokens

        (oldRevIds, dict1, nextId1) = assignIds Map.empty 0 [] oldTokens
        (newRevIds, _,     _)       = assignIds dict1 nextId1 [] newTokens

        oldArr :: Array Int Text
        oldArr = Arr.listArray (0, n - 1) oldTokens

        newArr :: Array Int Text
        newArr = Arr.listArray (0, m - 1) newTokens

        oldIds :: UArray Int Int
        oldIds = UArr.listArray (0, n - 1) (reverse oldRevIds)

        newIds :: UArray Int Int
        newIds = UArr.listArray (0, m - 1) (reverse newRevIds)
    in  (n, m, oldArr, newArr, oldIds, newIds)
  where
    assignIds :: Map Text Int -> Int -> [Int] -> [Text] -> ([Int], Map Text Int, Int)
    assignIds dict !nextId acc [] = (acc, dict, nextId)
    assignIds dict !nextId acc (tok : rest) = case Map.lookup tok dict of
        Just existingId -> assignIds dict nextId (existingId : acc) rest
        Nothing         -> assignIds (Map.insert tok nextId dict) (nextId + 1) (nextId : acc) rest

diffTokenRange ::
       Array Int Text
    -> Array Int Text
    -> UArray Int Int
    -> UArray Int Int
    -> STUArray s Int Int
    -> STUArray s Int Int
    -> Int
    -> Int
    -> STRef s Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> [TokenEdit]
    -> ST s (Maybe [TokenEdit])
diffTokenRange oldArr newArr oldIds newIds vFwd vBwd offset maxHalf budgetRef !a0 !n !b0 !m tailOps = do
    let prefixLen :: Int
        prefixLen = countPrefix a0 b0 0 (min n m)

        a1 :: Int
        a1 = a0 + prefixLen

        b1 :: Int
        b1 = b0 + prefixLen

        n1 :: Int
        n1 = n - prefixLen

        m1 :: Int
        m1 = m - prefixLen

        suffixLen :: Int
        suffixLen = countSuffix (a1 + n1) (b1 + m1) 0 (min n1 m1)

        n2 :: Int
        n2 = n1 - suffixLen

        m2 :: Int
        m2 = m1 - suffixLen

        afterSuffix :: [TokenEdit]
        afterSuffix = prependEqualSlice (a1 + n2) (a1 + n1) tailOps
    mMidOps <-
        if n2 == 0 && m2 == 0
            then pure (Just afterSuffix)
            else if n2 == 0
                then pure (Just (prependAddSlice b1 (b1 + m2) afterSuffix))
                else if m2 == 0
                    then pure (Just (prependRemoveSlice a1 (a1 + n2) afterSuffix))
                    else do
                        mSplit <- findTokenMiddleSnake oldArr newArr oldIds newIds vFwd vBwd offset maxHalf budgetRef a1 n2 b1 m2
                        case mSplit of
                            Nothing -> pure Nothing
                            Just sp -> do
                                mRightOps <- diffTokenRange oldArr newArr oldIds newIds vFwd vBwd offset maxHalf budgetRef
                                    (a1 + sp.rightOldStart) (n2 - sp.rightOldStart)
                                    (b1 + sp.rightNewStart) (m2 - sp.rightNewStart)
                                    afterSuffix
                                case mRightOps of
                                    Nothing -> pure Nothing
                                    Just rightOps -> do
                                        let afterEditOps :: [TokenEdit]
                                            afterEditOps = maybe rightOps (: rightOps) sp.editAfter

                                            snakeOps :: [TokenEdit]
                                            snakeOps = prependEqualSlice (a1 + sp.snakeStartOld) (a1 + sp.snakeEndOld) afterEditOps

                                            beforeEditOps :: [TokenEdit]
                                            beforeEditOps = maybe snakeOps (: snakeOps) sp.editBefore
                                        diffTokenRange oldArr newArr oldIds newIds vFwd vBwd offset maxHalf budgetRef
                                            a1 sp.leftOldEnd
                                            b1 sp.leftNewEnd
                                            beforeEditOps
    pure (fmap (prependEqualSlice a0 a1) mMidOps)
  where
    countPrefix :: Int -> Int -> Int -> Int -> Int
    countPrefix !ai !bi !matched !lim
        | matched >= lim = matched
        | oldIds UArr.! (ai + matched) == newIds UArr.! (bi + matched) =
            countPrefix ai bi (matched + 1) lim
        | otherwise = matched

    countSuffix :: Int -> Int -> Int -> Int -> Int
    countSuffix !aEnd !bEnd !matched !lim
        | matched >= lim = matched
        | oldIds UArr.! (aEnd - 1 - matched) == newIds UArr.! (bEnd - 1 - matched) =
            countSuffix aEnd bEnd (matched + 1) lim
        | otherwise = matched

    prependEqualSlice :: Int -> Int -> [TokenEdit] -> [TokenEdit]
    prependEqualSlice !fromIdx !toIdx = go (toIdx - 1)
      where
        go :: Int -> [TokenEdit] -> [TokenEdit]
        go !i !rest
            | i < fromIdx = rest
            | otherwise   = go (i - 1) (TokEqual (oldArr Arr.! i) : rest)

    prependRemoveSlice :: Int -> Int -> [TokenEdit] -> [TokenEdit]
    prependRemoveSlice !fromIdx !toIdx = go (toIdx - 1)
      where
        go :: Int -> [TokenEdit] -> [TokenEdit]
        go !i !rest
            | i < fromIdx = rest
            | otherwise   = go (i - 1) (TokRemove (oldArr Arr.! i) : rest)

    prependAddSlice :: Int -> Int -> [TokenEdit] -> [TokenEdit]
    prependAddSlice !fromIdx !toIdx = go (toIdx - 1)
      where
        go :: Int -> [TokenEdit] -> [TokenEdit]
        go !i !rest
            | i < fromIdx = rest
            | otherwise   = go (i - 1) (TokAdd (newArr Arr.! i) : rest)

findTokenMiddleSnake ::
       forall s.
       Array Int Text
    -> Array Int Text
    -> UArray Int Int
    -> UArray Int Int
    -> STUArray s Int Int
    -> STUArray s Int Int
    -> Int
    -> Int
    -> STRef s Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> ST s (Maybe TokenMiddleSplit)
findTokenMiddleSnake oldArr newArr oldIds newIds vFwd vBwd offset maxHalf budgetRef !a0 !n !b0 !m = do
    let delta :: Int
        delta = n - m

        oddDelta :: Bool
        oddDelta = odd delta

        limitD :: Int
        limitD = min maxHalf ((n + m + 1) `div` 2)

        (!fwd0X, _) = extendFwd 0 0
        (!bwd0X, _) = extendBwd n m
    STArr.writeArray vFwd offset fwd0X
    STArr.writeArray vBwd offset bwd0X
    searchD delta oddDelta limitD 1
  where
    extendFwd :: Int -> Int -> (Int, Int)
    extendFwd !x !y
        | x < n && y < m && oldIds UArr.! (a0 + x) == newIds UArr.! (b0 + y) =
            extendFwd (x + 1) (y + 1)
        | otherwise = (x, y)

    extendBwd :: Int -> Int -> (Int, Int)
    extendBwd !x !y
        | x > 0 && y > 0 && oldIds UArr.! (a0 + x - 1) == newIds UArr.! (b0 + y - 1) =
            extendBwd (x - 1) (y - 1)
        | otherwise = (x, y)

    searchD :: Int -> Bool -> Int -> Int -> ST s (Maybe TokenMiddleSplit)
    searchD !delta !oddDelta !limitD !d
        | d > limitD = pure Nothing
        | otherwise  = do
            remBudget <- readSTRef budgetRef
            let stepCost :: Int
                stepCost = 2 * d + 2
            if remBudget < stepCost
                then pure Nothing
                else do
                    writeSTRef budgetRef (remBudget - stepCost)
                    mFwd <- scanFwd delta oddDelta d (-d)
                    case mFwd of
                        Just sp -> pure (Just sp)
                        Nothing -> do
                            mBwd <- scanBwd delta oddDelta d (-d)
                            case mBwd of
                                Just sp -> pure (Just sp)
                                Nothing -> searchD delta oddDelta limitD (d + 1)

    scanFwd :: Int -> Bool -> Int -> Int -> ST s (Maybe TokenMiddleSplit)
    scanFwd !delta !oddDelta !d !k
        | k > d     = pure Nothing
        | otherwise = do
            vLeft  <- if k == -d then pure (-1) else STArr.readArray vFwd (offset + k - 1)
            vRight <- if k == d  then pure (-1) else STArr.readArray vFwd (offset + k + 1)
            let goDown :: Bool
                goDown = k == -d || (k /= d && vLeft < vRight)

                prevX :: Int
                prevX = if goDown then vRight else vLeft

                x0 :: Int
                x0 = if goDown then prevX else prevX + 1

                y0 :: Int
                y0 = x0 - k

                inBounds :: Bool
                inBounds = x0 >= 0 && y0 >= 0 && x0 <= n && y0 <= m

                (!x1, !y1) = if inBounds then extendFwd x0 y0 else (x0, y0)
            STArr.writeArray vFwd (offset + k) x1
            let c :: Int
                c = k - delta

                prevY :: Int
                prevY = if goDown then y0 - 1 else y0
            if oddDelta && c >= -(d - 1) && c <= (d - 1) && inBounds && prevX >= 0 && prevY >= 0
                then do
                    bwdX <- STArr.readArray vBwd (offset + c)
                    if x1 >= bwdX
                        then
                            let midEdit :: TokenEdit
                                midEdit =
                                    if goDown
                                        then TokAdd (newArr Arr.! (b0 + prevY))
                                        else TokRemove (oldArr Arr.! (a0 + prevX))
                            in  pure $ Just TokenMiddleSplit
                                    { leftOldEnd    = prevX
                                    , leftNewEnd    = prevY
                                    , snakeStartOld = x0
                                    , snakeStartNew = y0
                                    , snakeEndOld   = x1
                                    , snakeEndNew   = y1
                                    , rightOldStart = x1
                                    , rightNewStart = y1
                                    , editBefore    = Just midEdit
                                    , editAfter     = Nothing
                                    }
                        else scanFwd delta oddDelta d (k + 2)
                else scanFwd delta oddDelta d (k + 2)

    scanBwd :: Int -> Bool -> Int -> Int -> ST s (Maybe TokenMiddleSplit)
    scanBwd !delta !oddDelta !d !c
        | c > d     = pure Nothing
        | otherwise = do
            vLeft  <- if c == -d then pure (n + 1) else STArr.readArray vBwd (offset + c - 1)
            vRight <- if c == d  then pure (n + 1) else STArr.readArray vBwd (offset + c + 1)
            let goUp :: Bool
                goUp = c == d || (c /= -d && vLeft < vRight)

                nextX :: Int
                nextX = if goUp then vLeft else vRight

                x1 :: Int
                x1 = if goUp then nextX else nextX - 1

                k :: Int
                k = c + delta

                y1 :: Int
                y1 = x1 - k

                inBounds :: Bool
                inBounds = x1 >= 0 && y1 >= 0 && x1 <= n && y1 <= m

                (!x0, !y0) = if inBounds then extendBwd x1 y1 else (x1, y1)
            STArr.writeArray vBwd (offset + c) x0
            let nextY :: Int
                nextY = if goUp then y1 + 1 else y1
            if not oddDelta && k >= -d && k <= d && inBounds && nextX <= n && nextY <= m
                then do
                    fwdX <- STArr.readArray vFwd (offset + k)
                    if fwdX >= x0
                        then
                            let midEdit :: TokenEdit
                                midEdit =
                                    if goUp
                                        then TokAdd (newArr Arr.! (b0 + y1))
                                        else TokRemove (oldArr Arr.! (a0 + x1))
                            in  pure $ Just TokenMiddleSplit
                                    { leftOldEnd    = x0
                                    , leftNewEnd    = y0
                                    , snakeStartOld = x0
                                    , snakeStartNew = y0
                                    , snakeEndOld   = x1
                                    , snakeEndNew   = y1
                                    , rightOldStart = nextX
                                    , rightNewStart = nextY
                                    , editBefore    = Nothing
                                    , editAfter     = Just midEdit
                                    }
                        else scanBwd delta oddDelta d (c + 2)
                else scanBwd delta oddDelta d (c + 2)

editsToSegments :: [TokenEdit] -> ([InlineSegment], [InlineSegment])
editsToSegments edits =
    let (revOld, revNew) = foldl' step ([], []) edits
    in  (coalesceSegments (reverse revOld), coalesceSegments (reverse revNew))
  where
    step :: ([InlineSegment], [InlineSegment]) -> TokenEdit -> ([InlineSegment], [InlineSegment])
    step (oAcc, nAcc) edit = case edit of
        TokEqual t  -> (InlineSegment InlineEqual t : oAcc, InlineSegment InlineEqual t : nAcc)
        TokRemove t -> (InlineSegment InlineChanged t : oAcc, nAcc)
        TokAdd t    -> (oAcc, InlineSegment InlineChanged t : nAcc)

coalesceSegments :: [InlineSegment] -> [InlineSegment]
coalesceSegments = go
  where
    go :: [InlineSegment] -> [InlineSegment]
    go [] = []
    go (seg : rest)
        | Txt.null seg.text = go rest
        | otherwise =
            let (sameKind, after) = span (\ s -> s.kind == seg.kind || Txt.null s.text) rest
                mergedText :: Text
                mergedText = Txt.concat (seg.text : map (.text) sameKind)
            in  InlineSegment seg.kind mergedText : go after
