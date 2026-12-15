{-# LANGUAGE DataKinds             #-}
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
    , InlineLineContent(..)
    , inlineLinePlainText
    , inlineLineSegments
    , inlineLineHasHighlight
    , InlineDiffResult(..)
    , inlineOldSegments
    , inlineNewSegments
    , inlineIsFallback
    , DiffDisplayMode(..)
    , DiffSideCell(..)
    , UnifiedDisplayRow(..)
    , SideBySideChangePair(..)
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

import           Data.Array               (Array)
import qualified Data.Array               as Arr
import qualified Data.Char                as Char
import           Data.Map.Strict          (Map)
import qualified Data.Map.Strict          as Map
import           Data.Text                (Text)
import qualified Data.Text                as Txt
import           GHC.Records              (HasField(..))
import           TamaTsuzura.Common.Diff
    ( DiffHunk(..)
    , DiffLine(..)
    , DiffLineKind(..)
    , ParsedDiff(..)
    , TextLine(..)
    , generateDiffFromLinesWithContext
    )
import           TamaTsuzura.Common.Myers
    ( MyersConfig(..)
    , MyersEdit(..)
    , computeMyersDiffStrict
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

-- | 変更行 1 行分の本文表現 (プレーンテキスト vs インライン強調セグメント列)。
-- 「@hasInline = True@ なのにセグメント空」といった矛盾状態を直和型で排除する。
data InlineLineContent
    = PlainLineContent !Text
      -- ^ インライン強調なしの通常行本文
    | HighlightedLineContent ![InlineSegment]
      -- ^ インライン強調 (@<mark>@) 付きセグメント列
    deriving (Eq, Show)

-- | 'InlineLineContent' の生テキスト表現を取り出す。
inlineLinePlainText :: InlineLineContent -> Text
inlineLinePlainText (PlainLineContent txt)        = txt
inlineLinePlainText (HighlightedLineContent segs) = Txt.concat (map (.text) segs)

-- | 'InlineLineContent' のセグメント列を取り出す (プレーン行は単一 'InlineChanged' または空リスト)。
inlineLineSegments :: InlineLineContent -> [InlineSegment]
inlineLineSegments (PlainLineContent txt)        = singleIfNonEmpty InlineChanged txt
inlineLineSegments (HighlightedLineContent segs) = segs

-- | 'InlineLineContent' がインライン強調付きかどうかを返す。
inlineLineHasHighlight :: InlineLineContent -> Bool
inlineLineHasHighlight PlainLineContent{}       = False
inlineLineHasHighlight HighlightedLineContent{} = True

-- | 2 行間のインライン差分計算結果。
-- フォールバック時 ('InlineDiffFallback') とインライン強調時 ('InlineDiffDetailed') を直和型で分離する。
data InlineDiffResult
    = InlineDiffFallback !Text !Text
      -- ^ 長さ・編集距離・低類似度等により行単位表示へフォールバック (旧行本文, 新行本文)
    | InlineDiffDetailed ![InlineSegment] ![InlineSegment]
      -- ^ トークン単位のインライン差分結果 (旧行セグメント列, 新行セグメント列)
    deriving (Eq, Show)

-- | 'InlineDiffResult' の旧行側セグメント列を取り出す。
inlineOldSegments :: InlineDiffResult -> [InlineSegment]
inlineOldSegments (InlineDiffFallback oldTxt _)  = singleIfNonEmpty InlineChanged oldTxt
inlineOldSegments (InlineDiffDetailed oldSegs _) = oldSegs

-- | 'InlineDiffResult' の新行側セグメント列を取り出す。
inlineNewSegments :: InlineDiffResult -> [InlineSegment]
inlineNewSegments (InlineDiffFallback _ newTxt)  = singleIfNonEmpty InlineChanged newTxt
inlineNewSegments (InlineDiffDetailed _ newSegs) = newSegs

-- | 'InlineDiffResult' が行単位フォールバックかどうかを返す。
inlineIsFallback :: InlineDiffResult -> Bool
inlineIsFallback InlineDiffFallback{} = True
inlineIsFallback InlineDiffDetailed{} = False

instance HasField "oldSegments" InlineDiffResult [InlineSegment] where
    getField = inlineOldSegments

instance HasField "newSegments" InlineDiffResult [InlineSegment] where
    getField = inlineNewSegments

instance HasField "isFallback" InlineDiffResult Bool where
    getField = inlineIsFallback

-- | 差分ビューのレイアウトモード。
data DiffDisplayMode
    = DiffModeUnified
      -- ^ 従来の単一カラム Unified 表示
    | DiffModeSideBySide
      -- ^ 広幅画面向けの左右並列 Side-by-Side 表示
    deriving (Eq, Ord, Enum, Bounded, Show)

-- | Side-by-Side 表示における片側 1 セル分の行情報。
-- 左右の削除／追加種別は親の 'SideBySideChangePair' で静的に確定するため冗長な 'DiffLineKind' を持たない。
data DiffSideCell = DiffSideCell
    { lineNumber :: !Int
      -- ^ 1 始まりの行番号
    , content    :: !InlineLineContent
      -- ^ 行本文またはインライン強調セグメント列
    , hasNewline :: !Bool
      -- ^ 末尾改行 (@\n@) の有無
    } deriving (Eq, Show)

instance HasField "segments" DiffSideCell [InlineSegment] where
    getField cell = inlineLineSegments cell.content

instance HasField "hasInline" DiffSideCell Bool where
    getField cell = inlineLineHasHighlight cell.content

-- | Unified 表示における 1 行分の行番号・インライン情報付き直和表現。
-- コンテキスト行の片側行番号欠落や、削除行への新行番号付与・追加行への旧行番号付与を型で排除する。
data UnifiedDisplayRow
    = UnifiedContextRow !Int !Int !Text !Bool
      -- ^ 共通行 (旧行番号, 新行番号, 行内容, 末尾改行有無)
    | UnifiedRemovedRow !Int !InlineLineContent !Bool
      -- ^ 削除行 (旧行番号, 行本文／インラインセグメント, 末尾改行有無)
    | UnifiedAddedRow !Int !InlineLineContent !Bool
      -- ^ 追加行 (新行番号, 行本文／インラインセグメント, 末尾改行有無)
    deriving (Eq, Show)

instance HasField "oldLineNo" UnifiedDisplayRow (Maybe Int) where
    getField (UnifiedContextRow oNo _ _ _) = Just oNo
    getField (UnifiedRemovedRow oNo _ _)   = Just oNo
    getField UnifiedAddedRow{}             = Nothing

instance HasField "newLineNo" UnifiedDisplayRow (Maybe Int) where
    getField (UnifiedContextRow _ nNo _ _) = Just nNo
    getField UnifiedRemovedRow{}           = Nothing
    getField (UnifiedAddedRow nNo _ _)     = Just nNo

instance HasField "kind" UnifiedDisplayRow DiffLineKind where
    getField UnifiedContextRow{} = ContextLine
    getField UnifiedRemovedRow{} = RemovedLine
    getField UnifiedAddedRow{}   = AddedLine

instance HasField "content" UnifiedDisplayRow Text where
    getField (UnifiedContextRow _ _ txt _) = txt
    getField (UnifiedRemovedRow _ lc _)    = inlineLinePlainText lc
    getField (UnifiedAddedRow _ lc _)      = inlineLinePlainText lc

instance HasField "hasNewline" UnifiedDisplayRow Bool where
    getField (UnifiedContextRow _ _ _ nl) = nl
    getField (UnifiedRemovedRow _ _ nl)   = nl
    getField (UnifiedAddedRow _ _ nl)     = nl

instance HasField "segments" UnifiedDisplayRow [InlineSegment] where
    getField (UnifiedContextRow _ _ txt _) = singleIfNonEmpty InlineEqual txt
    getField (UnifiedRemovedRow _ lc _)    = inlineLineSegments lc
    getField (UnifiedAddedRow _ lc _)      = inlineLineSegments lc

instance HasField "hasInline" UnifiedDisplayRow Bool where
    getField UnifiedContextRow{}        = False
    getField (UnifiedRemovedRow _ lc _) = inlineLineHasHighlight lc
    getField (UnifiedAddedRow _ lc _)   = inlineLineHasHighlight lc

-- | Side-by-Side 表示の変更行ペア。左右どちらも欠けた空行 (@Nothing, Nothing@) を型で禁止する。
data SideBySideChangePair
    = SbsRemovedOnly !DiffSideCell
      -- ^ 左側 (削除) のみの行
    | SbsAddedOnly !DiffSideCell
      -- ^ 右側 (追加) のみの行
    | SbsModifiedPair !DiffSideCell !DiffSideCell
      -- ^ 左右双方に対応する変更行ペア (左: 削除セル, 右: 追加セル)
    deriving (Eq, Show)

-- | Side-by-Side 表示における 1 行分の左右ペア表現。
data SideBySideDisplayRow
    = SbsContextRow !Int !Int !Text !Bool
      -- ^ 変更なしの共通行 (旧行番号, 新行番号, 行内容, 末尾改行有無)
    | SbsChangeRow !SideBySideChangePair
      -- ^ 変更行ペア (削除のみ・追加のみ・左右変更ペア)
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
    | oldLine == newLine = InlineDiffDetailed
        (singleIfNonEmpty InlineEqual oldLine)
        (singleIfNonEmpty InlineEqual newLine)
    | Txt.null oldLine || Txt.null newLine = InlineDiffFallback oldLine newLine
    | Txt.compareLength oldLine maxInlineLineChars == GT
        || Txt.compareLength newLine maxInlineLineChars == GT =
        InlineDiffFallback oldLine newLine
    | otherwise =
        let oldTokens :: [Text]
            oldTokens = tokenizeInline oldLine

            newTokens :: [Text]
            newTokens = tokenizeInline newLine
        in  case computeTokenEditScript oldTokens newTokens of
                Nothing -> InlineDiffFallback oldLine newLine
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
                            then InlineDiffFallback oldLine newLine
                            else InlineDiffDetailed oldSegs newSegs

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

-- ---------------------------------------------------------------------------
-- 内部実装: 有界線形空間 Myers トークン差分エンジン ('Common.Myers' 委譲)
-- ---------------------------------------------------------------------------

inlineMyersConfig :: MyersConfig
inlineMyersConfig = MyersConfig
    { maxHalfDistance = maxInlineHalfDistance
    , maxWorkSteps    = maxInlineWorkSteps
    }

computeTokenEditScript :: [Text] -> [Text] -> Maybe [MyersEdit Text]
computeTokenEditScript = computeMyersDiffStrict inlineMyersConfig

editsToSegments :: [MyersEdit Text] -> ([InlineSegment], [InlineSegment])
editsToSegments edits =
    let (revOld, revNew) = foldl' step ([], []) edits
    in  (coalesceSegments (reverse revOld), coalesceSegments (reverse revNew))
  where
    step :: ([InlineSegment], [InlineSegment]) -> MyersEdit Text -> ([InlineSegment], [InlineSegment])
    step (oAcc, nAcc) edit = case edit of
        MyersEqual t  -> (InlineSegment InlineEqual t : oAcc, InlineSegment InlineEqual t : nAcc)
        MyersRemove t -> (InlineSegment InlineChanged t : oAcc, nAcc)
        MyersAdd t    -> (oAcc, InlineSegment InlineChanged t : nAcc)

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
