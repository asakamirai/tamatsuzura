{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | Markdown 文書向けの書式整形・目次 (TOC) 生成を行う同梱拡張。
-- フェンスドコードブロック (@```@ / @~~~@) 内のテキストは破壊せずそのまま保持し、
-- 改行コードは CRLF 混入時の不整合を防ぐため LF へ正規化する。
module TamaTsuzura.Extensions.MarkdownFormatter
    ( markdownFormatterExtension
    , formatMarkdownBody
    , formatMarkdownBodyWithMarker
    , insertOrUpdateToc
    , insertOrUpdateTocWithDepth
    ) where

import qualified Data.Map.Strict                 as Map
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           TamaTsuzura.Common.Document     (DocumentBody(..))
import           TamaTsuzura.Common.Text
    ( ToText(..)
    , assignUniqueSlug
    , stripInlineMarkdownForSlug
    , toHeadingAnchorId
    )
import           TamaTsuzura.ExtensionApi
    ( CommandId(..)
    , CommandName(..)
    , Extension(..)
    , ExtensionCategory(..)
    , ExtensionCommand(..)
    , ExtensionContext(..)
    , ExtensionError(..)
    , ExtensionId(..)
    , ExtensionMetadata(..)
    , ExtensionName(..)
    , ExtensionParamOption(..)
    , ExtensionParamSpec(..)
    , ExtensionResult(..)
    , defaultExtensionVersion
    )
import           TamaTsuzura.Extensions.Internal (mapLinesPreservingEnd, splitLinesPreservingEnd)

-- | Markdown の見出し・箇条書き整形および目次 (TOC) 生成を提供する同梱拡張。
markdownFormatterExtension :: Extension
markdownFormatterExtension = Extension
    { metadata = ExtensionMetadata
        { extensionId    = ExtensionId "markdown-formatter"
        , name           = ExtensionName "Markdown 整形"
        , description    = "見出し・箇条書きの書式統一と目次 (TOC) の自動生成を行います。"
        , version        = defaultExtensionVersion
        , category       = CategoryMarkdown
        , defaultEnabled = True
        }
    , commands =
        [ ExtensionCommand
            { commandId    = CommandId "format-markdown"
            , label        = CommandName "Markdown 書式整形"
            , description  = "見出しのスペース統一・箇条書き記号の統一・行末空白除去を行います（コードブロックは保護）。"
            , markdownOnly = True
            , paramSpecs   =
                [ ExtensionParamSpec
                    { paramKey     = "list_marker"
                    , label        = "箇条書き記号"
                    , defaultValue = "-"
                    , options      =
                        [ ExtensionParamOption "-" "- (ハイフン)"
                        , ExtensionParamOption "*" "* (アスタリスク)"
                        ]
                    }
                ]
            , runCommand   = \ ctx ->
                let marker :: Text
                    marker = case Map.lookup "list_marker" ctx.params of
                        Just "*" -> "*"
                        _        -> "-"
                in  Right ExtensionResult
                        { nextBody      = formatMarkdownBodyWithMarker marker ctx.body
                        , summary       = Just "Markdown の書式を整形しました。"
                        , nextSelection = Nothing
                        }
            }
        , ExtensionCommand
            { commandId    = CommandId "insert-toc"
            , label        = CommandName "目次 (TOC) を生成・更新"
            , description  = "文書内の見出しからリンク付き目次ブロックを先頭へ挿入または更新します。"
            , markdownOnly = True
            , paramSpecs   =
                [ ExtensionParamSpec
                    { paramKey     = "max_depth"
                    , label        = "対象見出しレベル"
                    , defaultValue = "3"
                    , options      =
                        [ ExtensionParamOption "2" "#〜## (H2 まで)"
                        , ExtensionParamOption "3" "#〜### (H3 まで)"
                        , ExtensionParamOption "4" "#〜#### (H4 まで)"
                        ]
                    }
                ]
            , runCommand   = \ ctx ->
                let maxDepth :: Int
                    maxDepth = case Map.lookup "max_depth" ctx.params of
                        Just "2" -> 2
                        Just "4" -> 4
                        _        -> 3
                in  case insertOrUpdateTocWithDepth maxDepth ctx.body of
                        Left errMsg -> Left (ExtensionCommandFailed errMsg)
                        Right next  -> Right ExtensionResult
                            { nextBody      = next
                            , summary       = Just "目次 (TOC) を生成・更新しました。"
                            , nextSelection = Nothing
                            }
            }
        ]
    , transformBuffer = formatMarkdownBody
    }

-- | フェンスドコードブロックの開始記号 (バッククォートまたはチルダ) と長さ。
data FenceState = FenceState
    { fenceChar :: !Char
    , fenceLen  :: !Int
    } deriving (Eq, Show)

-- | Markdown 本文の書式を純粋に整形する (既定マーカー @-@、CRLF は LF へ正規化する)。
formatMarkdownBody :: DocumentBody -> DocumentBody
formatMarkdownBody = formatMarkdownBodyWithMarker "-"

-- | 指定した箇条書き記号 (@"-"@ または @"*"@) で Markdown 本文の書式を純粋に整形する。
formatMarkdownBodyWithMarker :: Text -> DocumentBody -> DocumentBody
formatMarkdownBodyWithMarker listMarker = mapLinesPreservingEnd (collapseOutsideFence Nothing False)
  where
    targetMarker :: Text
    targetMarker = if listMarker == "*" then "*" else "-"
    collapseOutsideFence :: Maybe FenceState -> Bool -> [Text] -> [Text]
    collapseOutsideFence _      _         []            = []
    collapseOutsideFence mFence prevBlank (line : rest) = case mFence of
        Just fence
            | isClosingFence fence line ->
                trimTrailing line : collapseOutsideFence Nothing False rest
            | otherwise ->
                line : collapseOutsideFence (Just fence) False rest
        Nothing -> case parseOpeningFence line of
            Just fence ->
                trimTrailing line : collapseOutsideFence (Just fence) False rest
            Nothing ->
                let normalized :: Text
                    normalized = formatMarkdownLine line
                in  if Txt.null normalized
                        then
                            if prevBlank
                                then collapseOutsideFence Nothing True rest
                                else "" : collapseOutsideFence Nothing True rest
                        else
                            normalized : collapseOutsideFence Nothing False rest

    formatMarkdownLine :: Text -> Text
    formatMarkdownLine line =
        let trimmedEnd :: Text
            trimmedEnd = trimTrailing line
        in  normalizeListMarker (normalizeHeading trimmedEnd)

    normalizeHeading :: Text -> Text
    normalizeHeading line =
        let (hashes, rest) = Txt.span (== '#') line
            level :: Int
            level = Txt.length hashes
        in  if level >= 1 && level <= 6 && not (Txt.null (Txt.strip rest))
                then hashes <> " " <> Txt.strip rest
                else line

    normalizeListMarker :: Text -> Text
    normalizeListMarker line
        | isThematicBreak line = line
        | otherwise =
            let (indent, rest) = Txt.span (== ' ') line
            in  case Txt.uncons rest of
                    Just (marker, afterMarker)
                        | (marker == '*' || marker == '+' || marker == '-')
                            && hasLeadingHorizontalSpace afterMarker ->
                            indent <> targetMarker <> " " <> Txt.dropWhile isHorizontalSpace afterMarker
                    _ -> line

    -- CommonMark 水平区切り線 (先頭空白 0〜3 個に続き、同一の '*', '-', '_' が 3 個以上と空白のみ) を保護する。
    isThematicBreak :: Text -> Bool
    isThematicBreak line =
        let (leading, rest) = Txt.span (== ' ') line
            stripped :: Text
            stripped = Txt.filter (not . isHorizontalSpace) rest
        in  Txt.length leading <= 3
                && Txt.length stripped >= 3
                && case Txt.uncons stripped of
                    Just (ch, _) ->
                        (ch == '*' || ch == '-' || ch == '_')
                            && Txt.all (== ch) stripped
                    Nothing -> False

    trimTrailing :: Text -> Text
    trimTrailing = Txt.dropWhileEnd isHorizontalSpace

-- | TOC ブロックの開始・終了マーカー。
tocStartMarker :: Text
tocStartMarker = "<!-- TOC -->"

tocEndMarker :: Text
tocEndMarker = "<!-- /TOC -->"

-- | 文書内の見出し (@#@ 〜 @###@、コードブロック内を除く) からリンク付き TOC ブロックを生成・更新する。
insertOrUpdateToc :: DocumentBody -> Either Text DocumentBody
insertOrUpdateToc = insertOrUpdateTocWithDepth 3

-- | 指定した最大見出しレベル (1〜6) までの見出しからアンカーリンク付き TOC ブロックを生成・更新する。
insertOrUpdateTocWithDepth :: Int -> DocumentBody -> Either Text DocumentBody
insertOrUpdateTocWithDepth maxDepth body =
    let clampedMax :: Int
        clampedMax = max 1 (min 6 maxDepth)

        (rawLines, _) = splitLinesPreservingEnd (toText body)

        cleanedLines :: [Text]
        cleanedLines = stripExistingToc Nothing rawLines

        allHeadings :: [(Int, Text, Text)]
        allHeadings = assignAllSlugs Set.empty (extractAllHeadings Nothing cleanedLines)

        headings :: [(Int, Text, Text)]
        headings = filter (\ (lvl, _, _) -> lvl <= clampedMax) allHeadings
    in  if null headings
            then Left "見出しが見つからないため目次を生成できません。"
            else
                let tocLines :: [Text]
                    tocLines =
                        [tocStartMarker]
                            <> map formatTocEntry headings
                            <> [tocEndMarker]

                    mergedLines :: [Text]
                    mergedLines =
                        case dropWhile (Txt.null . Txt.strip) cleanedLines of
                            []   -> tocLines
                            rest -> tocLines <> [""] <> rest
                in  Right (DocumentBody (Txt.intercalate "\n" mergedLines <> "\n"))
  where
    stripExistingToc :: Maybe FenceState -> [Text] -> [Text]
    stripExistingToc _      []            = []
    stripExistingToc mFence (line : rest) = case mFence of
        Just fence ->
            let nextFence :: Maybe FenceState
                nextFence = if isClosingFence fence line then Nothing else Just fence
            in  line : stripExistingToc nextFence rest
        Nothing -> case parseOpeningFence line of
            Just fence ->
                line : stripExistingToc (Just fence) rest
            Nothing
                | Txt.strip line == tocStartMarker ->
                    case break (\ l -> Txt.strip l == tocEndMarker) rest of
                        (_, _ : afterEnd) ->
                            stripExistingToc Nothing (dropWhile (Txt.null . Txt.strip) afterEnd)
                        (_, []) ->
                            -- 閉じマーカーが無い未閉鎖 TOC マーカーでは後続本文を消さずそのまま残す
                            line : stripExistingToc Nothing rest
                | otherwise ->
                    line : stripExistingToc Nothing rest

    extractAllHeadings :: Maybe FenceState -> [Text] -> [(Int, Text)]
    extractAllHeadings _      []            = []
    extractAllHeadings mFence (line : rest) = case mFence of
        Just fence ->
            let nextFence :: Maybe FenceState
                nextFence = if isClosingFence fence line then Nothing else Just fence
            in  extractAllHeadings nextFence rest
        Nothing -> case parseOpeningFence line of
            Just fence -> extractAllHeadings (Just fence) rest
            Nothing ->
                let trimmedLeft :: Text
                    trimmedLeft = stripUpTo3Spaces line
                    (hashes, afterHashes) = Txt.span (== '#') trimmedLeft
                    level :: Int
                    level = Txt.length hashes
                    title :: Text
                    title = stripClosingHashes (Txt.strip afterHashes)
                in  if level >= 1 && level <= 6 && hasLeadingHorizontalSpace afterHashes && not (Txt.null title)
                        then (level, title) : extractAllHeadings Nothing rest
                        else extractAllHeadings Nothing rest

    stripUpTo3Spaces :: Text -> Text
    stripUpTo3Spaces s =
        let (sp, rest) = Txt.span (== ' ') s
        in  if Txt.length sp <= 3 then rest else s

    stripClosingHashes :: Text -> Text
    stripClosingHashes txt =
        let withoutTrailing :: Text
            withoutTrailing = Txt.dropWhileEnd (== '#') txt
        in  if Txt.null withoutTrailing
                then ""
                else if Txt.length withoutTrailing < Txt.length txt
                    && maybe False (isHorizontalSpace . snd) (Txt.unsnoc withoutTrailing)
                    then Txt.stripEnd withoutTrailing
                    else txt

    assignAllSlugs :: Set Text -> [(Int, Text)] -> [(Int, Text, Text)]
    assignAllSlugs _    []                  = []
    assignAllSlugs used ((lvl, ttl) : rest) =
        let plainTitle :: Text
            plainTitle = stripInlineMarkdownForSlug ttl
            (uniqueSlug, nextUsed) = assignUniqueSlug used plainTitle
        in  (lvl, plainTitle, uniqueSlug) : assignAllSlugs nextUsed rest

    formatTocEntry :: (Int, Text, Text) -> Text
    formatTocEntry (level, title, slug) =
        let indent :: Text
            indent = Txt.replicate ((level - 1) * 2) " "
        in  indent <> "- [" <> title <> "](#" <> toHeadingAnchorId slug <> ")"

-- | CommonMark 準拠のフェンス開始判定 (先頭空白 0〜3 個、長さ 3 以上、バックティックフェンスの info に @`@ を含まない)。
parseOpeningFence :: Text -> Maybe FenceState
parseOpeningFence line =
    let (leadingSpaces, stripped) = Txt.span (== ' ') line
    in  if Txt.length leadingSpaces > 3
            then Nothing
            else case Txt.uncons stripped of
                Just (ch, _) | ch == '`' || ch == '~' ->
                    let (ticks, info) = Txt.span (== ch) stripped
                        len :: Int
                        len = Txt.length ticks
                    in  if len >= 3 && not (ch == '`' && Txt.any (== '`') info)
                            then Just FenceState { fenceChar = ch, fenceLen = len }
                            else Nothing
                _ -> Nothing

-- | CommonMark 準拠のフェンス終了判定 (先頭空白 0〜3 個、開始長以上の同種記号、後続は水平空白のみ)。
isClosingFence :: FenceState -> Text -> Bool
isClosingFence fence line =
    let (leadingSpaces, stripped) = Txt.span (== ' ') line
        (ticks, rest) = Txt.span (== fence.fenceChar) stripped
    in  Txt.length leadingSpaces <= 3
            && Txt.length ticks >= fence.fenceLen
            && Txt.all isHorizontalSpace rest

isHorizontalSpace :: Char -> Bool
isHorizontalSpace ch = ch == ' ' || ch == '\t'

hasLeadingHorizontalSpace :: Text -> Bool
hasLeadingHorizontalSpace txt = case Txt.uncons txt of
    Just (ch, _) -> isHorizontalSpace ch
    Nothing      -> False
