{-# LANGUAGE BangPatterns          #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 行末の不要な水平空白および過剰な連続空行を整理する同梱拡張。
module TamaTsuzura.Extensions.TrimTrailingSpaces
    ( trimTrailingSpacesExtension
    , trimTrailingSpaces
    , normalizeBlankLines
    , normalizeBlankLinesWithMax
    , normalizeBlankLinesPreservingTrailing
    ) where

import           Data.List.NonEmpty              (NonEmpty(..))
import qualified Data.Map.Strict                 as Map
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           TamaTsuzura.Common.Document     (DocumentBody(..))
import           TamaTsuzura.ExtensionApi
    ( CommandExecutionProfile(..)
    , CommandFormatScope(..)
    , CommandId(..)
    , Extension(..)
    , ExtensionCategory(..)
    , ExtensionContext(..)
    , ExtensionId(..)
    , ExtensionMetadata(..)
    , ExtensionParamOption(..)
    , ExtensionResult(..)
    , defaultExtensionCommand
    , defaultExtensionResult
    , defaultExtensionVersion
    , jaEnText
    , mkSelectParam
    , withExecutionProfile
    )
import           TamaTsuzura.Extensions.Internal
    ( FenceState
    , isClosingFence
    , isHorizontalSpace
    , mapLinesPreservingEnd
    , parseOpeningFence
    , transformSelectedRange
    , transformSelectedRangeWith
    )

-- | 各行の末尾空白除去および連続空行整理を提供する同梱拡張。
trimTrailingSpacesExtension :: Extension
trimTrailingSpacesExtension = Extension
    { metadata = ExtensionMetadata
        { extensionId    = ExtensionId "trim-trailing-spaces"
        , name           = jaEnText "空白・改行の整形" "Whitespace & Blank Lines"
        , description    = jaEnText
            "各行末の不要な空白や過剰な連続空行を整理します。"
            "Removes trailing whitespace and normalizes excessive consecutive blank lines."
        , version        = defaultExtensionVersion
        , category       = CategoryFormatting
        , defaultEnabled = True
        }
    , commands =
        withExecutionProfile (TransformCommand True)
            (defaultExtensionCommand
                (CommandId "trim")
                (jaEnText "行末空白の除去" "Trim trailing spaces")
                (jaEnText
                    "各行の末尾にある半角スペースとタブを除去します（選択範囲がある場合は選択範囲のみ）。"
                    "Removes trailing spaces and tabs from each line (selection-aware).")
                AnyFormat
                []
                (\ ctx ->
                    let (next, nextSel) = transformSelectedRange ctx.selection trimTrailingSpaces ctx.body
                    in  Right (defaultExtensionResult next)
                            { summary       = Just (jaEnText "行末の不要な空白を除去しました。" "Removed trailing whitespace.")
                            , nextSelection = nextSel
                            }))
        :| [ withExecutionProfile (TransformCommand True)
                (defaultExtensionCommand
                    (CommandId "normalize-blank-lines")
                    (jaEnText "連続空行の整理" "Normalize blank lines")
                    (jaEnText
                        "連続する空行を指定行数以下に圧縮し、末尾の余分な空行を整理します（コードブロック内は保護）。"
                        "Compresses consecutive blank lines to the allowed maximum and trims trailing blank lines (code blocks protected).")
                    AnyFormat
                    [ mkSelectParam
                        "max_blank_lines"
                        (jaEnText "許容する連続空行数" "Max consecutive blank lines")
                        "1"
                        ( ExtensionParamOption "1" (jaEnText "1 行まで" "Up to 1 line")
                        :| [ ExtensionParamOption "2" (jaEnText "2 行まで" "Up to 2 lines") ]
                        )
                    ]
                    (\ ctx ->
                        let maxBlanks :: Int
                            maxBlanks = case Map.lookup "max_blank_lines" ctx.params of
                                Just "2" -> 2
                                _        -> 1
                            (next, nextSel) =
                                transformSelectedRangeWith
                                    ctx.selection
                                    (normalizeBlankLinesWithMax maxBlanks)
                                    (normalizeBlankLinesPreservingTrailing maxBlanks)
                                    ctx.body
                        in  Right (defaultExtensionResult next)
                                { summary       = Just (jaEnText "連続する空行を整理しました。" "Normalized consecutive blank lines.")
                                , nextSelection = nextSel
                                }))
           ]
    }

-- | 本文各行の末尾から水平空白を除去する純粋関数 (CRLF は LF へ正規化する)。
-- 末尾改行の有無を保持するため、行リストと末尾改行フラグを分離して処理する。
trimTrailingSpaces :: DocumentBody -> DocumentBody
trimTrailingSpaces = mapLinesPreservingEnd (map (Txt.dropWhileEnd isHorizontalSpace))

-- | 2 行以上連続する空行を最大 1 行へ圧縮し、末尾の連続空行を取り除く純粋関数 (CRLF は LF へ正規化する)。
normalizeBlankLines :: DocumentBody -> DocumentBody
normalizeBlankLines = normalizeBlankLinesWithMax 1

-- | 連続する空行を指定行数以下に圧縮し、末尾の連続空行を取り除く純粋関数 (コードブロック内の空行は保護)。
normalizeBlankLinesWithMax :: Int -> DocumentBody -> DocumentBody
normalizeBlankLinesWithMax = normalizeBlankLinesInternal True

-- | 連続する空行を指定行数以下に圧縮する純粋関数 (選択範囲実行向けに末尾空行を保持し、コードブロック内の空行も保護)。
normalizeBlankLinesPreservingTrailing :: Int -> DocumentBody -> DocumentBody
normalizeBlankLinesPreservingTrailing = normalizeBlankLinesInternal False

normalizeBlankLinesInternal :: Bool -> Int -> DocumentBody -> DocumentBody
normalizeBlankLinesInternal shouldDropTrailing maxBlanks =
    mapLinesPreservingEnd ((if shouldDropTrailing then dropTrailingBlanks else id) . collapseBlanks Nothing 0 [])
  where
    limit :: Int
    limit = max 1 maxBlanks

    isBlankLine :: Text -> Bool
    isBlankLine = Txt.null . Txt.strip

    collapseBlanks :: Maybe FenceState -> Int -> [Text] -> [Text] -> [Text]
    collapseBlanks _      !_          acc []            = reverse acc
    collapseBlanks mFence !blankCount acc (line : rest) = case mFence of
        Just fence
            | isClosingFence fence line ->
                collapseBlanks Nothing 0 (line : acc) rest
            | otherwise ->
                collapseBlanks (Just fence) 0 (line : acc) rest
        Nothing -> case parseOpeningFence line of
            Just fence ->
                collapseBlanks (Just fence) 0 (line : acc) rest
            Nothing
                | isBlankLine line ->
                    if blankCount >= limit
                        then collapseBlanks Nothing blankCount acc rest
                        else collapseBlanks Nothing (blankCount + 1) ("" : acc) rest
                | otherwise ->
                    collapseBlanks Nothing 0 (line : acc) rest

    dropTrailingBlanks :: [Text] -> [Text]
    dropTrailingBlanks = reverse . dropWhile isBlankLine . reverse
