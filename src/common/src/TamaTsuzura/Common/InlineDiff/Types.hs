{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | インライン差分・Unified / Side-by-Side 表示行・3-way マージ競合強調の型定義と安全上限。
module TamaTsuzura.Common.InlineDiff.Types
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
      -- * セグメント構築ヘルパ
    , singleIfNonEmpty
    ) where

import           Data.Text                 (Text)
import qualified Data.Text                 as Txt
import           GHC.Records               (HasField(..))
import           TamaTsuzura.Common.Diff
    ( DiffHunk
    , DiffLineKind(..)
    )
import           TamaTsuzura.Common.ToText (ToText(..))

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
    deriving (Eq, Ord, Enum, Bounded)

instance ToText InlineSegmentKind where
    toText InlineEqual   = "equal"
    toText InlineChanged = "changed"

instance Show InlineSegmentKind where
    show = Txt.unpack . toText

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
    deriving (Eq, Ord, Enum, Bounded)

instance ToText DiffDisplayMode where
    toText DiffModeUnified    = "unified"
    toText DiffModeSideBySide = "side_by_side"

instance Show DiffDisplayMode where
    show = Txt.unpack . toText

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

-- | 非空テキストのみを単一の 'InlineSegment' リストへ包む。
singleIfNonEmpty :: InlineSegmentKind -> Text -> [InlineSegment]
singleIfNonEmpty kindVal txt
    | Txt.null txt = []
    | otherwise    = [InlineSegment kindVal txt]
