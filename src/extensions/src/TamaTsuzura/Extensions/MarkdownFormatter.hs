{-# LANGUAGE BangPatterns          #-}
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

import           Data.List.NonEmpty               (NonEmpty(..))
import qualified Data.Map.Strict                  as Map
import           Data.Set                         (Set)
import qualified Data.Set                         as Set
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import           TamaTsuzura.Common.Document      (DocumentBody(..))
import           TamaTsuzura.Common.Markdown.Slug
    ( assignUniqueSlug
    , stripInlineMarkdownForSlug
    , toHeadingAnchorId
    )
import           TamaTsuzura.Common.ToText        (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandExecutionProfile(..)
    , CommandFormatScope(..)
    , CommandId(..)
    , Extension(..)
    , ExtensionCategory(..)
    , ExtensionContext(..)
    , ExtensionError(..)
    , ExtensionErrorCode(..)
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
    ( FenceState(..)
    , hasLeadingHorizontalSpace
    , isClosingFence
    , isHorizontalSpace
    , isThematicBreak
    , mapLinesPreservingEnd
    , parseOpeningFence
    , splitLeadingFrontmatter
    , splitLinesPreservingEnd
    , stripUpTo3Spaces
    )

-- | Markdown の見出し・箇条書き整形および目次 (TOC) 生成を提供する同梱拡張。
markdownFormatterExtension :: Extension
markdownFormatterExtension = Extension
    { metadata = ExtensionMetadata
        { extensionId    = ExtensionId "markdown-formatter"
        , name           = jaEnText "Markdown 整形" "Markdown Formatter"
        , description    = jaEnText
            "見出し・箇条書きの書式統一と目次 (TOC) の自動生成を行います。"
            "Standardizes heading/list formatting and generates or updates a Table of Contents (TOC)."
        , version        = defaultExtensionVersion
        , category       = CategoryMarkdown
        , defaultEnabled = True
        }
    , commands =
        withExecutionProfile (TransformCommand True)
            (defaultExtensionCommand
                (CommandId "format-markdown")
                (jaEnText "Markdown 書式整形" "Format Markdown")
                (jaEnText
                    "見出しのスペース統一・箇条書き記号の統一・行末空白除去を行います（コードブロックは保護）。"
                    "Normalizes heading spacing, bullet markers, and trailing spaces (code blocks protected).")
                MarkdownOnly
                [ mkSelectParam
                    "list_marker"
                    (jaEnText "箇条書き記号" "Bullet marker")
                    "-"
                    ( ExtensionParamOption "-" (jaEnText "- (ハイフン)" "- (Hyphen)")
                    :| [ ExtensionParamOption "*" (jaEnText "* (アスタリスク)" "* (Asterisk)") ]
                    )
                ]
                (\ ctx ->
                    let marker :: Text
                        marker = case Map.lookup "list_marker" ctx.params of
                            Just "*" -> "*"
                            _        -> "-"
                    in  Right (defaultExtensionResult (formatMarkdownBodyWithMarker marker ctx.body))
                            { summary = Just (jaEnText "Markdown の書式を整形しました。" "Formatted Markdown.") }))
        :| [ defaultExtensionCommand
                (CommandId "insert-toc")
                (jaEnText "目次 (TOC) を生成・更新" "Generate / update TOC")
                (jaEnText
                    "文書内の見出しからリンク付き目次ブロックを生成または元の位置で更新します。"
                    "Generates or updates a linked Table of Contents block from document headings.")
                MarkdownOnly
                [ mkSelectParam
                    "max_depth"
                    (jaEnText "対象見出しレベル" "Max heading depth")
                    "3"
                    ( ExtensionParamOption "2" (jaEnText "#〜## (H2 まで)" "#-## (up to H2)")
                    :| [ ExtensionParamOption "3" (jaEnText "#〜### (H3 まで)" "#-### (up to H3)")
                       , ExtensionParamOption "4" (jaEnText "#〜#### (H4 まで)" "#-#### (up to H4)")
                       ]
                    )
                ]
                (\ ctx ->
                    let maxDepth :: Int
                        maxDepth = case Map.lookup "max_depth" ctx.params of
                            Just "2" -> 2
                            Just "4" -> 4
                            _        -> 3
                    in  case insertOrUpdateTocWithDepth maxDepth ctx.body of
                            Left err   -> Left err
                            Right next -> Right (defaultExtensionResult next)
                                { summary = Just (jaEnText "目次 (TOC) を生成・更新しました。" "Generated/updated Table of Contents (TOC).") })
           ]
    }

-- | Markdown 本文の書式を純粋に整形する (既定マーカー @-@、CRLF は LF へ正規化する)。
formatMarkdownBody :: DocumentBody -> DocumentBody
formatMarkdownBody = formatMarkdownBodyWithMarker "-"

-- | 指定した箇条書き記号 (@"-"@ または @"*"@) で Markdown 本文の書式を純粋に整形する。
-- 先頭の YAML Frontmatter (@--- ... ---@) およびフェンスドコードブロックは破壊せずそのまま保持する。
formatMarkdownBodyWithMarker :: Text -> DocumentBody -> DocumentBody
formatMarkdownBodyWithMarker listMarker = mapLinesPreservingEnd formatPreservingFrontmatter
  where
    targetMarker :: Text
    targetMarker = if listMarker == "*" then "*" else "-"

    formatPreservingFrontmatter :: [Text] -> [Text]
    formatPreservingFrontmatter ls = case splitLeadingFrontmatter ls of
        Just (fmLines, restLines) -> fmLines <> collapseOutsideFence Nothing False [] restLines
        Nothing                   -> collapseOutsideFence Nothing False [] ls

    collapseOutsideFence :: Maybe FenceState -> Bool -> [Text] -> [Text] -> [Text]
    collapseOutsideFence _      _         acc []            = reverse acc
    collapseOutsideFence mFence prevBlank acc (line : rest) = case mFence of
        Just fence
            | isClosingFence fence line ->
                collapseOutsideFence Nothing False (trimTrailing line : acc) rest
            | otherwise ->
                collapseOutsideFence (Just fence) False (line : acc) rest
        Nothing -> case parseOpeningFence line of
            Just fence ->
                collapseOutsideFence (Just fence) False (trimTrailing line : acc) rest
            Nothing ->
                let normalized :: Text
                    normalized = formatMarkdownLine line
                in  if Txt.null normalized
                        then
                            if prevBlank
                                then collapseOutsideFence Nothing True acc rest
                                else collapseOutsideFence Nothing True ("" : acc) rest
                        else
                            collapseOutsideFence Nothing False (normalized : acc) rest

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

    trimTrailing :: Text -> Text
    trimTrailing = Txt.dropWhileEnd isHorizontalSpace

-- | TOC ブロックの開始・終了マーカー。
tocStartMarker :: Text
tocStartMarker = "<!-- TOC -->"

tocEndMarker :: Text
tocEndMarker = "<!-- /TOC -->"

-- | 文書内の見出し (@#@ 〜 @###@、コードブロック内を除く) からリンク付き TOC ブロックを生成・更新する。
insertOrUpdateToc :: DocumentBody -> Either ExtensionError DocumentBody
insertOrUpdateToc = insertOrUpdateTocWithDepth 3

-- | 指定した最大見出しレベル (1〜6) までの見出しからアンカーリンク付き TOC ブロックを生成・更新する。
-- 既存の閉じた TOC ブロックが存在する場合は元の挿入位置を保ったままインプレース更新し、
-- 新規挿入時は先頭に YAML Frontmatter (@--- ... ---@) があればその直後へ、無ければ文書先頭へ挿入する。
insertOrUpdateTocWithDepth :: Int -> DocumentBody -> Either ExtensionError DocumentBody
insertOrUpdateTocWithDepth maxDepth body =
    let clampedMax :: Int
        clampedMax = max 1 (min 6 maxDepth)

        (rawLines, _) = splitLinesPreservingEnd (toText body)

        (fmPrefix, bodyRawLines) = case splitLeadingFrontmatter rawLines of
            Just (fmLines, restLines) -> (fmLines, restLines)
            Nothing                   -> ([], rawLines)

        cleanedBodyLines :: [Text]
        cleanedBodyLines = stripExistingToc Nothing [] bodyRawLines

        allHeadings :: [(Int, Text, Text)]
        allHeadings = assignAllSlugs Set.empty (extractAllHeadings Nothing cleanedBodyLines)

        -- 空タイトル見出し (@#@ 等) もプレビューパーサ ('Markdown.parseAtxHeading') と同じく
        -- スラグ集合を消費させて後続見出しの連番ズレを防ぎ、TOC 出力行からは除外する。
        headings :: [(Int, Text, Text)]
        headings = filter (\ (lvl, ttl, _) -> lvl <= clampedMax && not (Txt.null ttl)) allHeadings
    in  if null headings
            then Left
                (ExtensionExecutionError
                    ExtErrNoTargetFound
                    (jaEnText
                        "見出しが見つからないため目次を生成できません。"
                        "No headings found to generate Table of Contents."))
            else
                let tocLines :: [Text]
                    tocLines =
                        [tocStartMarker]
                            <> map formatTocEntry headings
                            <> [tocEndMarker]

                    mergedLines :: [Text]
                    mergedLines = case replaceFirstTocInPlace Nothing tocLines [] bodyRawLines of
                        Just updatedBody -> fmPrefix <> updatedBody
                        Nothing          -> insertTocAtDefaultPos fmPrefix tocLines cleanedBodyLines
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

    replaceFirstTocInPlace :: Maybe FenceState -> [Text] -> [Text] -> [Text] -> Maybe [Text]
    replaceFirstTocInPlace _      _        _   []            = Nothing
    replaceFirstTocInPlace mFence tocLines acc (line : rest) = case mFence of
        Just fence ->
            let nextFence :: Maybe FenceState
                nextFence = if isClosingFence fence line then Nothing else Just fence
            in  replaceFirstTocInPlace nextFence tocLines (line : acc) rest
        Nothing -> case parseOpeningFence line of
            Just fence ->
                replaceFirstTocInPlace (Just fence) tocLines (line : acc) rest
            Nothing
                | Txt.strip line == tocStartMarker ->
                    case findAfterTocEnd Nothing rest of
                        Just afterEnd ->
                            let tailClean :: [Text]
                                tailClean = stripExistingToc Nothing [] afterEnd
                            in  Just (reverse acc <> tocLines <> tailClean)
                        Nothing ->
                            replaceFirstTocInPlace Nothing tocLines (line : acc) rest
                | otherwise ->
                    replaceFirstTocInPlace Nothing tocLines (line : acc) rest

    insertTocAtDefaultPos :: [Text] -> [Text] -> [Text] -> [Text]
    insertTocAtDefaultPos fmLines tocLines bodyLs = case fmLines of
        [] ->
            case dropWhile (Txt.null . Txt.strip) bodyLs of
                []    -> tocLines
                body' -> tocLines <> [""] <> body'
        _ ->
            case dropWhile (Txt.null . Txt.strip) bodyLs of
                []    -> fmLines <> [""] <> tocLines
                body' -> fmLines <> [""] <> tocLines <> [""] <> body'

    stripExistingToc :: Maybe FenceState -> [Text] -> [Text] -> [Text]
    stripExistingToc _      acc []            = reverse acc
    stripExistingToc mFence acc (line : rest) = case mFence of
        Just fence ->
            let nextFence :: Maybe FenceState
                nextFence = if isClosingFence fence line then Nothing else Just fence
            in  stripExistingToc nextFence (line : acc) rest
        Nothing -> case parseOpeningFence line of
            Just fence ->
                stripExistingToc (Just fence) (line : acc) rest
            Nothing
                | Txt.strip line == tocStartMarker ->
                    case findAfterTocEnd Nothing rest of
                        Just afterEnd ->
                            stripExistingToc Nothing acc (dropWhile (Txt.null . Txt.strip) afterEnd)
                        Nothing ->
                            -- 閉じマーカーが無い未閉鎖 TOC マーカーでは後続本文を消さずそのまま残す
                            stripExistingToc Nothing (line : acc) rest
                | otherwise ->
                    stripExistingToc Nothing (line : acc) rest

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
        goQuote !depth s =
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
