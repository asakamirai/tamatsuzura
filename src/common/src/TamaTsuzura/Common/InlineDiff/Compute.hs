{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}

-- | 単一行ペア向けのトークン化、有界 Myers インライン差分計算およびセグメント結合。
module TamaTsuzura.Common.InlineDiff.Compute
    ( tokenizeInline
    , computeInlineDiff
    , coalesceSegments
    ) where

import qualified Data.Char                            as Char
import           Data.Text                            (Text)
import qualified Data.Text                            as Txt
import           TamaTsuzura.Common.InlineDiff.Types
    ( InlineDiffResult(..)
    , InlineSegment(..)
    , InlineSegmentKind(..)
    , maxInlineHalfDistance
    , maxInlineLineChars
    , maxInlineWorkSteps
    , singleIfNonEmpty
    )
import           TamaTsuzura.Common.Myers
    ( MyersConfig(..)
    , MyersEdit(..)
    , computeMyersDiffStrict
    )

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
-- 行単位フォールバック ('InlineDiffFallback') を返す。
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

-- | 隣接する同一種別の 'InlineSegment' を結合し、空セグメントを除去する。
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
