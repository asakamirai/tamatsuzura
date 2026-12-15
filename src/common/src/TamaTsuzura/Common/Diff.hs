{-# LANGUAGE DuplicateRecordFields #-}

-- | unified diff のデータ型および生成・シリアライズ・パース・適用・反転を再エクスポートするファサードモジュール。
-- 実体は 'TamaTsuzura.Common.Diff.Types' および 'TamaTsuzura.Common.Diff.Unified' へ分割配置されている。
module TamaTsuzura.Common.Diff
    ( -- * 差分データ型
      UnifiedDiff(..)
    , emptyUnifiedDiff
    , TextLine(..)
    , DiffLineKind(..)
    , DiffLine(..)
    , DiffHunk(..)
    , ParsedDiff(..)
    , DiffError(..)
      -- * 差分生成・シリアライズ・パース
    , defaultContextLines
    , splitTextLines
    , generateDiff
    , generateDiffWithContext
    , generateDiffFromLinesWithContext
    , generateUnifiedDiff
    , generateUnifiedDiffWithContext
    , renderUnifiedDiff
    , parseUnifiedDiff
    , countParsedDiffLines
    , countUnifiedDiffLines
      -- * 差分適用・反転
    , applyParsedDiff
    , applyUnifiedDiff
    , reverseParsedDiff
    , reverseUnifiedDiff
    , applyUnifiedDiffReverse
    ) where

import           TamaTsuzura.Common.Diff.Types
    ( DiffError(..)
    , DiffHunk(..)
    , DiffLine(..)
    , DiffLineKind(..)
    , ParsedDiff(..)
    , TextLine(..)
    , UnifiedDiff(..)
    , defaultContextLines
    , emptyUnifiedDiff
    , splitTextLines
    )
import           TamaTsuzura.Common.Diff.Unified
    ( applyParsedDiff
    , applyUnifiedDiff
    , applyUnifiedDiffReverse
    , countParsedDiffLines
    , countUnifiedDiffLines
    , generateDiff
    , generateDiffFromLinesWithContext
    , generateDiffWithContext
    , generateUnifiedDiff
    , generateUnifiedDiffWithContext
    , parseUnifiedDiff
    , renderUnifiedDiff
    , reverseParsedDiff
    , reverseUnifiedDiff
    )
