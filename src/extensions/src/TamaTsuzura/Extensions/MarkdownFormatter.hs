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
import           Data.Maybe                      (isNothing)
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
import           TamaTsuzura.Extensions.Internal
    ( FenceState(..)
    , hasLeadingHorizontalSpace
    , isClosingFence
    , isHorizontalSpace
    , mapLinesPreservingEnd
    , parseOpeningFence
    , splitLinesPreservingEnd
    )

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

    -- CommonMark ATX 見出し (@#@ 1〜6 個の直後に水平空白がある場合のみ) のスペースを単一スペースへ統一する。
    -- @#define@ や @#タグ@ のような非見出し行を誤変換しないよう、空白なし行はそのまま保持する。
    normalizeHeading :: Text -> Text
    normalizeHeading line =
        let (hashes, rest) = Txt.span (== '#') line
            level :: Int
            level = Txt.length hashes
        in  if level >= 1 && level <= 6 && hasLeadingHorizontalSpace rest && not (Txt.null (Txt.strip rest))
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
-- 既存の閉じた TOC ブロックが存在する場合は元の挿入位置を保ったままインプレース更新し、
-- 新規挿入時は先頭に YAML Frontmatter (@--- ... ---@) があればその直後へ、無ければ文書先頭へ挿入する。
insertOrUpdateTocWithDepth :: Int -> DocumentBody -> Either Text DocumentBody
insertOrUpdateTocWithDepth maxDepth body =
    let clampedMax :: Int
        clampedMax = max 1 (min 6 maxDepth)

        (rawLines, _) = splitLinesPreservingEnd (toText body)

        cleanedLines :: [Text]
        cleanedLines = stripExistingToc Nothing rawLines

        allHeadings :: [(Int, Text, Text)]
        allHeadings = assignAllSlugs Set.empty (extractAllHeadings Nothing cleanedLines)

        -- 空タイトル見出し (@#@ 等) もプレビューパーサ ('Markdown.parseAtxHeading') と同じく
        -- スラグ集合を消費させて後続見出しの連番ズレを防ぎ、TOC 出力行からは除外する。
        headings :: [(Int, Text, Text)]
        headings = filter (\ (lvl, ttl, _) -> lvl <= clampedMax && not (Txt.null ttl)) allHeadings
    in  if null headings
            then Left "no_headings"
            else
                let tocLines :: [Text]
                    tocLines =
                        [tocStartMarker]
                            <> map formatTocEntry headings
                            <> [tocEndMarker]

                    mergedLines :: [Text]
                    mergedLines = case replaceFirstTocInPlace Nothing tocLines rawLines of
                        Just updated -> updated
                        Nothing      -> insertTocAtDefaultPos tocLines cleanedLines
                in  Right (DocumentBody (Txt.intercalate "\n" mergedLines <> "\n"))
  where
    -- コードフェンス外の閉鎖マーカー (<!-- /TOC -->) のみを探索し、
    -- 閉鎖マーカーの直後以降の残余行を返す（コードブロック内の例示 <!-- /TOC --> は無視する）。
    findAfterTocEnd :: Maybe FenceState -> [Text] -> Maybe [Text]
    findAfterTocEnd _      []       = Nothing
    findAfterTocEnd mFence (l : ls) = case mFence of
        Just fence ->
            let nextFence :: Maybe FenceState
                nextFence = if isClosingFence fence l then Nothing else Just fence
            in  findAfterTocEnd nextFence ls
        Nothing -> case parseOpeningFence l of
            Just fence ->
                findAfterTocEnd (Just fence) ls
            Nothing
                | Txt.strip l == tocEndMarker -> Just ls
                | otherwise                   -> findAfterTocEnd Nothing ls

    replaceFirstTocInPlace :: Maybe FenceState -> [Text] -> [Text] -> Maybe [Text]
    replaceFirstTocInPlace _      _        []            = Nothing
    replaceFirstTocInPlace mFence tocLines (line : rest) = case mFence of
        Just fence ->
            let nextFence :: Maybe FenceState
                nextFence = if isClosingFence fence line then Nothing else Just fence
            in  fmap (line :) (replaceFirstTocInPlace nextFence tocLines rest)
        Nothing -> case parseOpeningFence line of
            Just fence ->
                fmap (line :) (replaceFirstTocInPlace (Just fence) tocLines rest)
            Nothing
                | Txt.strip line == tocStartMarker ->
                    case findAfterTocEnd Nothing rest of
                        Just afterEnd ->
                            let tailClean :: [Text]
                                tailClean = stripExistingToc Nothing afterEnd
                            in  Just (tocLines <> tailClean)
                        Nothing ->
                            fmap (line :) (replaceFirstTocInPlace Nothing tocLines rest)
                | otherwise ->
                    fmap (line :) (replaceFirstTocInPlace Nothing tocLines rest)

    insertTocAtDefaultPos :: [Text] -> [Text] -> [Text]
    insertTocAtDefaultPos tocLines ls =
        case splitLeadingFrontmatter ls of
            Just (fmLines, restLines) ->
                case dropWhile (Txt.null . Txt.strip) restLines of
                    []    -> fmLines <> [""] <> tocLines
                    body' -> fmLines <> [""] <> tocLines <> [""] <> body'
            Nothing ->
                case dropWhile (Txt.null . Txt.strip) ls of
                    []    -> tocLines
                    body' -> tocLines <> [""] <> body'

    -- 先頭 YAML Frontmatter (行頭の "---" から始まり、コードフェンスや Markdown 見出しを跨がず
    -- YAML キー値 / リスト / インデント行のみで構成され、行頭の "---" または "..." で閉じるブロック)
    -- のみを厳密に認識する。水平区切り線や未閉鎖フェンスを誤認識してべき等性を壊さない。
    splitLeadingFrontmatter :: [Text] -> Maybe ([Text], [Text])
    splitLeadingFrontmatter (firstLine : rest)
        | firstLine == "---" =
            case break isFrontmatterClose rest of
                (fmBody, closeLine : afterFm)
                    | not (null fmBody)
                        && any hasYamlKeyValue fmBody
                        && all isYamlFrontmatterLine fmBody ->
                            Just (firstLine : fmBody <> [closeLine], afterFm)
                _ -> Nothing
    splitLeadingFrontmatter _ = Nothing

    isFrontmatterClose :: Text -> Bool
    isFrontmatterClose l = l == "---" || l == "..."

    hasYamlKeyValue :: Text -> Bool
    hasYamlKeyValue l =
        let trimmed :: Text
            trimmed = Txt.stripStart l
        in  not (Txt.null trimmed)
                && not (Txt.isPrefixOf "#" trimmed)
                && not (Txt.isPrefixOf "-" trimmed)
                && Txt.isInfixOf ":" trimmed

    isYamlFrontmatterLine :: Text -> Bool
    isYamlFrontmatterLine l =
        isNothing (parseOpeningFence l)
            && ( Txt.null (Txt.strip l)
                    || hasLeadingHorizontalSpace l
                    || Txt.isPrefixOf "- " l
                    || hasYamlKeyValue l
               )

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
                    case findAfterTocEnd Nothing rest of
                        Just afterEnd ->
                            stripExistingToc Nothing (dropWhile (Txt.null . Txt.strip) afterEnd)
                        Nothing ->
                            -- 閉じマーカーが無い未閉鎖 TOC マーカーでは後続本文を消さずそのまま残す
                            line : stripExistingToc Nothing rest
                | otherwise ->
                    line : stripExistingToc Nothing rest

    -- トップレベルおよび引用ブロック内 (@> # Title@, @> > ## Sub@ 等) の ATX 見出しを
    -- クライアント Markdown プレビューと同じ出現順で抽出し、アンカー ID の一致を保証する。
    -- 引用内コードフェンスは引用深さが浅くなった時点で自動的に閉じる。
    extractAllHeadings :: Maybe (Int, FenceState) -> [Text] -> [(Int, Text)]
    extractAllHeadings _      []            = []
    extractAllHeadings mFence (line : rest) =
        let (quoteDepth, bodyLine) = stripQuotePrefixes line
            activeFence :: Maybe (Int, FenceState)
            activeFence = case mFence of
                Just (fDepth, fence)
                    | quoteDepth >= fDepth -> Just (fDepth, fence)
                _                          -> Nothing
        in  case activeFence of
                Just (fDepth, fence) ->
                    let nextFence :: Maybe (Int, FenceState)
                        nextFence =
                            if quoteDepth == fDepth && isClosingFence fence bodyLine
                                then Nothing
                                else Just (fDepth, fence)
                    in  extractAllHeadings nextFence rest
                Nothing -> case parseOpeningFence bodyLine of
                    Just fence -> extractAllHeadings (Just (quoteDepth, fence)) rest
                    Nothing ->
                        let trimmedLeft :: Text
                            trimmedLeft = stripUpTo3Spaces bodyLine
                            (hashes, afterHashes) = Txt.span (== '#') trimmedLeft
                            level :: Int
                            level = Txt.length hashes
                            title :: Text
                            title = stripClosingHashes (Txt.strip afterHashes)
                            isAtxHeading :: Bool
                            isAtxHeading =
                                level >= 1
                                    && level <= 6
                                    && (Txt.null afterHashes || hasLeadingHorizontalSpace afterHashes)
                        in  if isAtxHeading
                                then (level, title) : extractAllHeadings Nothing rest
                                else extractAllHeadings Nothing rest

    stripQuotePrefixes :: Text -> (Int, Text)
    stripQuotePrefixes = goQuote (0 :: Int)
      where
        goQuote :: Int -> Text -> (Int, Text)
        goQuote depth s =
            let trimmed :: Text
                trimmed = stripUpTo3Spaces s
            in  case Txt.stripPrefix ">" trimmed of
                    Just afterAngle ->
                        let nextBody :: Text
                            nextBody = case Txt.uncons afterAngle of
                                Just (' ', r) -> r
                                _             -> afterAngle
                        in  goQuote (depth + 1) nextBody
                    Nothing -> (depth, s)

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

            escapedTitle :: Text
            escapedTitle = escapeTocLabel title
        in  indent <> "- [" <> escapedTitle <> "](#" <> toHeadingAnchorId slug <> ")"

    escapeTocLabel :: Text -> Text
    escapeTocLabel = Txt.concatMap escapeChar
      where
        escapeChar :: Char -> Text
        escapeChar '['  = "\\["
        escapeChar ']'  = "\\]"
        escapeChar '\\' = "\\\\"
        escapeChar ch   = Txt.singleton ch
