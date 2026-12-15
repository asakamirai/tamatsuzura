{-# LANGUAGE OverloadedStrings #-}

-- | 共通層テストスイート全体で共有するサンプル時刻・QuickCheck 生成器・順序検査ヘルパ。
module TestHelpers
    ( sampleTime
    , sampleLaterTime
    , genValidTagText
    , genValidTagList
    , genValidFolderSegments
    , genValidUsernameText
    , genDiffText
    , isStrictlyAscending
    ) where

import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import           Data.Time.Calendar            (fromGregorian)
import           Data.Time.Clock               (UTCTime(..), secondsToDiffTime)
import           TamaTsuzura.Common.Validation
    ( maxFolderDepth
    , maxTagsPerDocument
    , maxUsernameLength
    , minUsernameLength
    )
import           Test.QuickCheck               (Gen, chooseInt, elements, listOf, listOf1, vectorOf)

sampleTime :: UTCTime
sampleTime = UTCTime (fromGregorian 2026 11 20) (secondsToDiffTime 18000)

sampleLaterTime :: UTCTime
sampleLaterTime = UTCTime (fromGregorian 2026 11 20) (secondsToDiffTime 21600)

genValidTagText :: Gen Text
genValidTagText = do
    len <- chooseInt (1, 16)
    chars <- vectorOf len (elements tagAlphabet)
    pure (Txt.pack chars)
  where
    tagAlphabet :: [Char]
    tagAlphabet = ['a' .. 'z'] <> ['0' .. '9'] <> ['-', '_', 'あ', '漢']

genValidTagList :: Gen [Text]
genValidTagList = do
    count <- chooseInt (0, maxTagsPerDocument)
    vectorOf count genValidTagText

genValidFolderSegments :: Gen [Text]
genValidFolderSegments = do
    depth <- chooseInt (1, maxFolderDepth)
    vectorOf depth genSegment
  where
    segAlphabet :: [Char]
    segAlphabet = ['a' .. 'z'] <> ['0' .. '9'] <> ['-', '_', '日', '記']

    genSegment :: Gen Text
    genSegment = do
        chars <- listOf1 (elements segAlphabet)
        pure (Txt.take 16 (Txt.pack chars))

genValidUsernameText :: Gen Text
genValidUsernameText = do
    hd <- elements (['a' .. 'z'] <> ['A' .. 'Z'] <> ['0' .. '9'])
    restLen <- chooseInt (minUsernameLength - 1, maxUsernameLength - 1)
    rest <- vectorOf restLen (elements (['a' .. 'z'] <> ['A' .. 'Z'] <> ['0' .. '9'] <> ['_', '-']))
    pure (Txt.pack (hd : rest))

-- | 差分アルゴリズム検証用の多様なテキスト生成器。
-- 空行・重複行・日本語マルチバイト・CRLF・@\\ No newline at end of file@ 文字列・末尾改行有無を網羅する。
genDiffText :: Gen Text
genDiffText = do
    lineList <- listOf genLine
    hasTrailingNewline <- elements [True, False]
    pure $ case lineList of
        [] -> ""
        _  ->
            let joined :: Text
                joined = Txt.intercalate "\n" lineList
            in  if hasTrailingNewline then joined <> "\n" else joined
  where
    genLine :: Gen Text
    genLine = elements
        [ ""
        , "alpha"
        , "beta"
        , "gamma"
        , "delta"
        , "日本語の行"
        , "line with \r"
        , "\\ No newline at end of file"
        , "@@ -1,2 +1,2 @@"
        , "+plus-prefixed"
        , "-minus-prefixed"
        , " space-prefixed"
        ]

isStrictlyAscending :: Ord a => [a] -> Bool
isStrictlyAscending []             = True
isStrictlyAscending [_]            = True
isStrictlyAscending (x : y : rest) = x < y && isStrictlyAscending (y : rest)

