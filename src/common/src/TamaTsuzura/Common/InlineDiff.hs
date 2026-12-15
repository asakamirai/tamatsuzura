{-# LANGUAGE DuplicateRecordFields #-}

-- | インライン差分・Unified / Side-by-Side 表示行生成・競合インライン差分を再エクスポートするファサードモジュール。
-- 実体は 'TamaTsuzura.Common.InlineDiff.Types'、'TamaTsuzura.Common.InlineDiff.Compute'、
-- および 'TamaTsuzura.Common.InlineDiff.Display' へ分割配置されている。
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

import           TamaTsuzura.Common.InlineDiff.Compute
    ( computeInlineDiff
    , tokenizeInline
    )
import           TamaTsuzura.Common.InlineDiff.Display
    ( buildSideBySideDiffView
    , buildUnifiedDiffView
    , computeConflictInline
    )
import           TamaTsuzura.Common.InlineDiff.Types
    ( ConflictInlineView(..)
    , DiffDisplayMode(..)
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
    , inlineIsFallback
    , inlineLineHasHighlight
    , inlineLinePlainText
    , inlineLineSegments
    , inlineNewSegments
    , inlineOldSegments
    , maxConflictInlineLines
    , maxInlineHalfDistance
    , maxInlineLineChars
    , maxInlinePairsPerDiff
    , maxInlineWorkSteps
    , maxSmartPairBlockSize
    )
