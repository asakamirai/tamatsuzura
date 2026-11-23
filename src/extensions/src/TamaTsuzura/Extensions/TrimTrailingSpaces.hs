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

import qualified Data.Map.Strict                 as Map
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           TamaTsuzura.Common.Document     (DocumentBody(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId(..)
    , CommandName(..)
    , Extension(..)
    , ExtensionCategory(..)
    , ExtensionCommand(..)
    , ExtensionContext(..)
    , ExtensionId(..)
    , ExtensionMetadata(..)
    , ExtensionName(..)
    , ExtensionParamOption(..)
    , ExtensionParamSpec(..)
    , ExtensionResult(..)
    , defaultExtensionVersion
    )
import           TamaTsuzura.Extensions.Internal
    ( FenceState
    , isClosingFence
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
        , name           = ExtensionName "空白・改行の整形"
        , description    = "各行末の不要な空白や過剰な連続空行を整理します。"
        , version        = defaultExtensionVersion
        , category       = CategoryFormatting
        , defaultEnabled = True
        }
    , commands =
        [ ExtensionCommand
            { commandId    = CommandId "trim"
            , label        = CommandName "行末空白の除去"
            , description  = "各行の末尾にある半角スペースとタブを除去します（選択範囲がある場合は選択範囲のみ）。"
            , markdownOnly = False
            , paramSpecs   = []
            , runCommand   = \ ctx ->
                let (next, nextSel) = transformSelectedRange ctx.selection trimTrailingSpaces ctx.body
                in  Right ExtensionResult
                        { nextBody      = next
                        , summary       = Just "行末の不要な空白を除去しました。"
                        , nextSelection = nextSel
                        }
            }
        , ExtensionCommand
            { commandId    = CommandId "normalize-blank-lines"
            , label        = CommandName "連続空行の整理"
            , description  = "連続する空行を指定行数以下に圧縮し、末尾の余分な空行を整理します。"
            , markdownOnly = False
            , paramSpecs   =
                [ ExtensionParamSpec
                    { paramKey     = "max_blank_lines"
                    , label        = "許容する連続空行数"
                    , defaultValue = "1"
                    , options      =
                        [ ExtensionParamOption "1" "1 行まで"
                        , ExtensionParamOption "2" "2 行まで"
                        ]
                    }
                ]
            , runCommand   = \ ctx ->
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
                in  Right ExtensionResult
                        { nextBody      = next
                        , summary       = Just "連続する空行を整理しました。"
                        , nextSelection = nextSel
                        }
            }
        ]
    , transformBuffer = trimTrailingSpaces
    }

-- | 本文各行の末尾から水平空白を除去する純粋関数 (CRLF は LF へ正規化する)。
-- 末尾改行の有無を保持するため、行リストと末尾改行フラグを分離して処理する。
trimTrailingSpaces :: DocumentBody -> DocumentBody
trimTrailingSpaces = mapLinesPreservingEnd (map trimLine)
  where
    trimLine :: Text -> Text
    trimLine = Txt.dropWhileEnd isHorizontalSpace

    isHorizontalSpace :: Char -> Bool
    isHorizontalSpace ch = ch == ' ' || ch == '\t'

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
    mapLinesPreservingEnd ((if shouldDropTrailing then dropTrailingBlanks else id) . collapseBlanks Nothing 0)
  where
    limit :: Int
    limit = max 1 maxBlanks

    isBlankLine :: Text -> Bool
    isBlankLine = Txt.null . Txt.strip

    collapseBlanks :: Maybe FenceState -> Int -> [Text] -> [Text]
    collapseBlanks _      _          []            = []
    collapseBlanks mFence blankCount (line : rest) = case mFence of
        Just fence
            | isClosingFence fence line ->
                line : collapseBlanks Nothing 0 rest
            | otherwise ->
                line : collapseBlanks (Just fence) 0 rest
        Nothing -> case parseOpeningFence line of
            Just fence ->
                line : collapseBlanks (Just fence) 0 rest
            Nothing
                | isBlankLine line ->
                    if blankCount >= limit
                        then collapseBlanks Nothing blankCount rest
                        else "" : collapseBlanks Nothing (blankCount + 1) rest
                | otherwise ->
                    line : collapseBlanks Nothing 0 rest

    dropTrailingBlanks :: [Text] -> [Text]
    dropTrailingBlanks = reverse . dropWhile isBlankLine . reverse
