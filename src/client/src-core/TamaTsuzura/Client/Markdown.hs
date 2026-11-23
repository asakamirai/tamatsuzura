{-# LANGUAGE DuplicateRecordFields      #-}
{-# LANGUAGE GeneralizedNewtypeDeriving #-}
{-# LANGUAGE NoFieldSelectors           #-}
{-# LANGUAGE OverloadedRecordDot        #-}
{-# LANGUAGE OverloadedStrings          #-}

module TamaTsuzura.Client.Markdown
    ( -- * 安全な URL 型
      SafeUrl
    , mkSafeUrl
      -- * Markdown AST 型
    , TableAlign(..)
    , ListItem(..)
    , MarkdownInline(..)
    , MarkdownBlock(..)
      -- * 純粋パーサ・Miso レンダラ
    , parseMarkdown
    , parseInlines
    , renderMarkdownBlocks
    , renderMarkdownView
    ) where

import qualified Data.Char               as Char
import           Data.Maybe              (fromMaybe, isJust, isNothing)
import           Data.Set                (Set)
import qualified Data.Set                as Set
import           Data.Text               (Text)
import qualified Data.Text               as Txt
import           Miso                    (Attribute, View, text)
import qualified Miso.Html.Element       as H
import qualified Miso.Html.Property      as HP
import qualified Miso.Property           as MP
import           Miso.String             (ms)
import           TamaTsuzura.Common.Text (ToText(..), assignUniqueSlug)

-- | XSS 対策として許可済みスキームまたは安全な相対パスのみを保持する検証済み URL 型。
-- コンストラクタを非公開とすることで、'javascript:' や 'data:' 等の危険な URI が
-- プレビュー DOM の @href@ / @src@ 属性へ到達することをコンパイル時に防止する。
newtype SafeUrl = SafeUrl Text
    deriving (Eq, Ord, ToText)

instance Show SafeUrl where
    show = Txt.unpack . toText

-- | 生 URL 文字列を検証し、安全なスキーム (@http:@ / @https:@ / @mailto:@) または
-- 相対パス・フラグメントのみを 'SafeUrl' として受け入れる。
-- WHATWG URL 仕様でプロトコル相対 URL へ正規化されうる @//@ やバックスラッシュを含む URI も拒否する。
mkSafeUrl :: Text -> Maybe SafeUrl
mkSafeUrl raw
    | Txt.null trimmed                 = Nothing
    | Txt.any isUnsafeUrlChar trimmed  = Nothing
    | Txt.isPrefixOf "//" trimmed      = Nothing
    | otherwise                        = case extractScheme trimmed of
        Nothing     -> Just (SafeUrl trimmed)
        Just scheme
            | isAllowedScheme scheme -> Just (SafeUrl trimmed)
            | otherwise              -> Nothing
  where
    trimmed :: Text
    trimmed = Txt.strip raw

    -- 制御文字・内部空白に加え、WHATWG URL でスラッシュ扱いとなりプロトコル相対遷移を起こす
    -- バックスラッシュ ('\\') も一律拒否する
    isUnsafeUrlChar :: Char -> Bool
    isUnsafeUrlChar ch = Char.isControl ch || Char.isSpace ch || ch == '\\'

    extractScheme :: Text -> Maybe Text
    extractScheme txt =
        let (prefix, rest) = Txt.breakOn ":" txt
        in  if Txt.null rest || Txt.any isPathDelimiter prefix
                then Nothing
                else Just (Txt.toLower prefix)

    isPathDelimiter :: Char -> Bool
    isPathDelimiter ch = ch == '/' || ch == '?' || ch == '#'

    isAllowedScheme :: Text -> Bool
    isAllowedScheme "http"   = True
    isAllowedScheme "https"  = True
    isAllowedScheme "mailto" = True
    isAllowedScheme _        = False

-- | GFM テーブルの列揃え指定。
data TableAlign
    = AlignDefault
      -- ^ 指定なし
    | AlignLeft
      -- ^ 左揃え (@:---@)
    | AlignCenter
      -- ^ 中央揃え (@:---:@)
    | AlignRight
      -- ^ 右揃え (@---:@)
    deriving (Eq, Show)

-- | リストの 1 項目 (タスクリストのチェック状態とネストされた子ブロックを含む)。
data ListItem = ListItem
    { taskChecked :: !(Maybe Bool)
      -- ^ タスクリスト項目なら 'Just' (チェック済みなら 'True')、通常項目は 'Nothing'
    , content     :: ![MarkdownInline]
      -- ^ 項目のインライン内容
    , children    :: ![MarkdownBlock]
      -- ^ インデントされた子リスト等のネストブロック一覧
    } deriving (Eq, Show)

-- | Markdown インライン要素の AST。
data MarkdownInline
    = InlineText !Text
      -- ^ プレーンテキスト
    | InlineCode !Text
      -- ^ インラインコード
    | InlineEmph ![MarkdownInline]
      -- ^ 斜体強調
    | InlineStrong ![MarkdownInline]
      -- ^ 太字強調
    | InlineStrike ![MarkdownInline]
      -- ^ 打ち消し線
    | InlineLink !SafeUrl ![MarkdownInline]
      -- ^ 安全なハイパーリンク
    | InlineImage !SafeUrl !Text
      -- ^ 安全な画像 (URL, 代替テキスト)
    | InlineSoftBreak
      -- ^ 段落内の通常改行
    | InlineHardBreak
      -- ^ 末尾 2 スペースによる強制改行
    deriving (Eq, Show)

-- | Markdown ブロック要素の AST。
data MarkdownBlock
    = MdHeading !Int ![MarkdownInline]
      -- ^ 見出し (レベル 1〜6, インライン内容)
    | MdParagraph ![MarkdownInline]
      -- ^ 段落
    | MdCodeBlock !(Maybe Text) !Text
      -- ^ フェンスコードブロック (言語名ヒント, コード本体)
    | MdBlockQuote ![MarkdownBlock]
      -- ^ 引用ブロック (ネスト対応)
    | MdUnorderedList ![ListItem]
      -- ^ 箇条書きリスト
    | MdOrderedList !Int ![ListItem]
      -- ^ 番号付きリスト (開始番号, 項目一覧)
    | MdTable ![TableAlign] ![[MarkdownInline]] ![[[MarkdownInline]]]
      -- ^ GFM テーブル (列揃え, ヘッダセル一覧, ボディ行一覧)
    | MdThematicBreak
      -- ^ 水平区切り線
    deriving (Eq, Show)

-- | Markdown テキストをブロック AST リストへ純粋にパースする。
-- 日常執筆で利用頻度の高い CommonMark / GFM 実用サブセットを網羅し、
-- 任意の入力に対して部分関数や例外を用いず全域で安全に結果を返す。
parseMarkdown :: Text -> [MarkdownBlock]
parseMarkdown input = parseBlocks (splitNormalizedLines input)

-- | 改行コード (CRLF / CR) を LF に正規化して行リストへ分割する。
splitNormalizedLines :: Text -> [Text]
splitNormalizedLines raw =
    let normalized :: Text
        normalized = Txt.replace "\r" "\n" (Txt.replace "\r\n" "\n" raw)
    in  if Txt.null normalized
            then []
            else Txt.splitOn "\n" normalized

parseBlocks :: [Text] -> [MarkdownBlock]
parseBlocks [] = []
parseBlocks (line : rest)
    | Txt.null (Txt.strip line) =
        parseBlocks rest
    | isHtmlCommentLine line =
        parseBlocks rest
    | Just (fenceChar, fenceLen, mLang) <- parseFenceOpen line =
        let (codeLines, afterFence) = collectFencedCode fenceChar fenceLen rest
        in  MdCodeBlock mLang (Txt.intercalate "\n" codeLines) : parseBlocks afterFence
    | isThematicBreak line =
        MdThematicBreak : parseBlocks rest
    | Just (level, headingBody) <- parseAtxHeading line =
        MdHeading level (parseInlines headingBody) : parseBlocks rest
    | isBlockQuoteLine line =
        let (quoteLines, afterQuote) = span isBlockQuoteLine (line : rest)
            stripped :: [Text]
            stripped = map stripQuotePrefix quoteLines
        in  MdBlockQuote (parseBlocks stripped) : parseBlocks afterQuote
    | Just (headers, aligns, afterHeader) <- parseTableStart line rest =
        let (rowLines, afterTable) = span isTableRowLine afterHeader
            colCount :: Int
            colCount = length headers

            parsedRows :: [[[MarkdownInline]]]
            parsedRows = map (parseTableCells colCount) rowLines
        in  MdTable aligns headers parsedRows : parseBlocks afterTable
    | Just firstListLine <- parseTopLevelListLine line =
        let (listBlock, afterList) = parseListBlock 0 firstListLine rest
        in  listBlock : parseBlocks afterList
    | otherwise =
        let (paraLines, afterPara) = collectParagraphLines (line : rest)
        in  MdParagraph (parseParagraphInlines paraLines) : parseBlocks afterPara

parseFenceOpen :: Text -> Maybe (Char, Int, Maybe Text)
parseFenceOpen line =
    let trimmedLeft :: Text
        trimmedLeft = stripUpTo3Spaces line
    in  case Txt.uncons trimmedLeft of
            Just (ch, _)
                | ch == '`' || ch == '~' ->
                    let (fence, afterFence) = Txt.span (== ch) trimmedLeft
                        fenceLen :: Int
                        fenceLen = Txt.length fence

                        info :: Text
                        info = Txt.strip afterFence

                        invalidBacktickInfo :: Bool
                        invalidBacktickInfo = ch == '`' && Txt.any (== '`') info
                    in  if fenceLen >= 3 && not invalidBacktickInfo
                            then Just (ch, fenceLen, if Txt.null info then Nothing else Just (firstWord info))
                            else Nothing
            _ -> Nothing
  where
    firstWord :: Text -> Text
    firstWord = Txt.takeWhile (not . Char.isSpace)

collectFencedCode :: Char -> Int -> [Text] -> ([Text], [Text])
collectFencedCode fenceChar fenceLen = go []
  where
    go :: [Text] -> [Text] -> ([Text], [Text])
    go acc [] = (reverse acc, [])
    go acc (l : ls)
        | isFenceClose fenceChar fenceLen l = (reverse acc, ls)
        | otherwise                         = go (l : acc) ls

isFenceClose :: Char -> Int -> Text -> Bool
isFenceClose fenceChar minLen line =
    let trimmedLeft :: Text
        trimmedLeft = stripUpTo3Spaces line

        (fence, rest) = Txt.span (== fenceChar) trimmedLeft
    in  Txt.length fence >= minLen && Txt.null (Txt.strip rest)

isThematicBreak :: Text -> Bool
isThematicBreak line =
    let compact :: Text
        compact = Txt.filter (\ ch -> ch /= ' ' && ch /= '\t') (stripUpTo3Spaces line)
    in  case Txt.uncons compact of
            Just (ch, _)
                | ch == '-' || ch == '*' || ch == '_' ->
                    Txt.length compact >= 3 && Txt.all (== ch) compact
            _ -> False

parseAtxHeading :: Text -> Maybe (Int, Text)
parseAtxHeading line =
    let trimmedLeft :: Text
        trimmedLeft = stripUpTo3Spaces line

        (hashes, afterHashes) = Txt.span (== '#') trimmedLeft

        level :: Int
        level = Txt.length hashes
    in  if level >= 1 && level <= 6
            then case Txt.uncons afterHashes of
                Nothing -> Just (level, "")
                Just (ch, _)
                    | ch == ' ' || ch == '\t' ->
                        Just (level, stripClosingHashes (Txt.strip afterHashes))
                    | otherwise ->
                        Nothing
            else Nothing
  where
    stripClosingHashes :: Text -> Text
    stripClosingHashes txt =
        let withoutTrailingHashes :: Text
            withoutTrailingHashes = Txt.dropWhileEnd (== '#') txt
        in  if Txt.null withoutTrailingHashes
                then ""
                else if Txt.length withoutTrailingHashes < Txt.length txt
                    && maybe False (Char.isSpace . snd) (Txt.unsnoc withoutTrailingHashes)
                    then Txt.stripEnd withoutTrailingHashes
                    else txt

isBlockQuoteLine :: Text -> Bool
isBlockQuoteLine line =
    Txt.isPrefixOf ">" (stripUpTo3Spaces line)

stripQuotePrefix :: Text -> Text
stripQuotePrefix line =
    let afterAngle :: Text
        afterAngle = Txt.drop 1 (stripUpTo3Spaces line)
    in  case Txt.uncons afterAngle of
            Just (' ', rest) -> rest
            _                -> afterAngle

parseTableStart :: Text -> [Text] -> Maybe ([[MarkdownInline]], [TableAlign], [Text])
parseTableStart _ [] = Nothing
parseTableStart headerLine (sepLine : rest)
    | not (Txt.any (== '|') headerLine) = Nothing
    | otherwise = do
        aligns <- parseTableSeparator sepLine
        let headerCellsRaw :: [Text]
            headerCellsRaw = splitTableRow headerLine
        if length headerCellsRaw == length aligns && not (null aligns)
            then Just (map parseInlines headerCellsRaw, aligns, rest)
            else Nothing

parseTableSeparator :: Text -> Maybe [TableAlign]
parseTableSeparator line
    | not (Txt.any (== '|') line) = Nothing
    | otherwise =
        let cells :: [Text]
            cells = splitTableRow line
        in  if null cells
                then Nothing
                else traverse parseAlignCell cells
  where
    parseAlignCell :: Text -> Maybe TableAlign
    parseAlignCell rawCell =
        let cell :: Text
            cell = Txt.strip rawCell

            leftColon :: Bool
            leftColon = Txt.isPrefixOf ":" cell

            rightColon :: Bool
            rightColon = Txt.isSuffixOf ":" cell

            inner :: Text
            inner =
                let afterLeft :: Text
                    afterLeft = if leftColon then Txt.drop 1 cell else cell
                in  if rightColon then Txt.dropEnd 1 afterLeft else afterLeft
        in  if not (Txt.null inner) && Txt.all (== '-') inner
                then Just $ case (leftColon, rightColon) of
                    (True,  True)  -> AlignCenter
                    (True,  False) -> AlignLeft
                    (False, True)  -> AlignRight
                    (False, False) -> AlignDefault
                else Nothing

isTableRowLine :: Text -> Bool
isTableRowLine line =
    let trimmed :: Text
        trimmed = Txt.strip line
    in  not (Txt.null trimmed)
            && Txt.any (== '|') trimmed
            && not (isThematicBreak line)
            && not (isBlockQuoteLine line)

splitTableRow :: Text -> [Text]
splitTableRow line =
    let trimmed :: Text
        trimmed = Txt.strip line

        withoutLeading :: Text
        withoutLeading = fromMaybe trimmed (Txt.stripPrefix "|" trimmed)

        withoutTrailing :: Text
        withoutTrailing = fromMaybe withoutLeading (Txt.stripSuffix "|" withoutLeading)
    in  map Txt.strip (splitUnescapedPipe withoutTrailing)

-- | O(n) で未エスケープかつコードスパン外の @|@ によりテーブル行を分割する。
-- バッククォートで囲まれたインラインコード内の @|@ はセル区切りとして扱わない。
splitUnescapedPipe :: Text -> [Text]
splitUnescapedPipe = go 0 []
  where
    go :: Int -> [Text] -> Text -> [Text]
    go codeTicks chunks remaining =
        let (plain, rest) = Txt.break isSpecial remaining
            chunks1 :: [Text]
            chunks1 = if Txt.null plain then chunks else plain : chunks
        in  case Txt.uncons rest of
                Nothing ->
                    [Txt.concat (reverse chunks1)]
                Just ('`', _) ->
                    let (ticks, afterTicks) = Txt.span (== '`') rest
                        tLen :: Int
                        tLen = Txt.length ticks

                        nextTicks :: Int
                        nextTicks
                            | codeTicks == 0    = tLen
                            | tLen == codeTicks = 0
                            | otherwise         = codeTicks
                    in  go nextTicks (ticks : chunks1) afterTicks
                Just ('|', afterPipe)
                    | codeTicks == 0 ->
                        Txt.concat (reverse chunks1) : go 0 [] afterPipe
                    | otherwise ->
                        go codeTicks ("|" : chunks1) afterPipe
                Just ('\\', afterSlash)
                    | codeTicks > 0 ->
                        go codeTicks ("\\" : chunks1) afterSlash
                    | otherwise ->
                        case Txt.uncons afterSlash of
                            Nothing ->
                                [Txt.concat (reverse ("\\" : chunks1))]
                            Just ('|', afterEsc) ->
                                go codeTicks ("|" : chunks1) afterEsc
                            Just (other, afterEsc) ->
                                go codeTicks (Txt.pack ['\\', other] : chunks1) afterEsc
                Just (ch, afterCh) ->
                    go codeTicks (Txt.singleton ch : chunks1) afterCh

    isSpecial :: Char -> Bool
    isSpecial c = c == '|' || c == '\\' || c == '`'

parseTableCells :: Int -> Text -> [[MarkdownInline]]
parseTableCells colCount line =
    let rawCells :: [Text]
        rawCells = splitTableRow line

        padded :: [Text]
        padded = take colCount (rawCells <> repeat "")
    in  map parseInlines padded

data ListKind
    = ListUnordered
    | ListOrdered !Int
    deriving (Eq, Show)

data ParsedListLine = ParsedListLine
    { indentWidth :: !Int
    , kind        :: !ListKind
    , item        :: !ListItem
    }

-- | 極端な深さのネスト入力による DOM 肥大化を防ぐため、リストのネスト上限を設ける。
maxListNestDepth :: Int
maxListNestDepth = 32

-- | 行頭の空白およびタブを 4 列単位のタブストップとしてインデント幅へ換算する。
measureIndent :: Text -> (Int, Text)
measureIndent = go (0 :: Int)
  where
    go :: Int -> Text -> (Int, Text)
    go col remaining = case Txt.uncons remaining of
        Just (' ', rest)  ->
            let nextCol :: Int
                nextCol = col + 1
            in  nextCol `seq` go nextCol rest
        Just ('\t', rest) ->
            let nextCol :: Int
                nextCol = col + (4 - (col `mod` 4))
            in  nextCol `seq` go nextCol rest
        _                 -> (col, remaining)

parseTopLevelListLine :: Text -> Maybe ParsedListLine
parseTopLevelListLine line = case parseListLine line of
    Just parsed | parsed.indentWidth <= 3 -> Just parsed
    _                                     -> Nothing

parseListLine :: Text -> Maybe ParsedListLine
parseListLine line
    | isThematicBreak line = Nothing
    | otherwise =
        let (indent, rest) = measureIndent line
        in  case parseUnorderedMarker rest of
                Just itemBody ->
                    Just ParsedListLine
                        { indentWidth = indent
                        , kind        = ListUnordered
                        , item        = buildListItem itemBody
                        }
                Nothing ->
                    case parseOrderedMarker rest of
                        Just (num, itemBody) ->
                            Just ParsedListLine
                                { indentWidth = indent
                                , kind        = ListOrdered num
                                , item        = buildListItem itemBody
                                }
                        Nothing ->
                            Nothing

parseUnorderedMarker :: Text -> Maybe Text
parseUnorderedMarker trimmedLeft = case Txt.uncons trimmedLeft of
    Just (marker, afterMarker)
        | marker == '-' || marker == '*' || marker == '+' ->
            case Txt.uncons afterMarker of
                Just (sp, body)
                    | sp == ' ' || sp == '\t' -> Just (Txt.stripStart body)
                _ -> Nothing
    _ -> Nothing

parseOrderedMarker :: Text -> Maybe (Int, Text)
parseOrderedMarker trimmedLeft =
    let (digits, afterDigits) = Txt.span Char.isDigit trimmedLeft
    in  if Txt.null digits || Txt.length digits > 9
            then Nothing
            else case Txt.uncons afterDigits of
                Just (punct, afterPunct)
                    | punct == '.' || punct == ')' ->
                        case Txt.uncons afterPunct of
                            Just (sp, body)
                                | sp == ' ' || sp == '\t' ->
                                    let num :: Int
                                        num = foldl' (\ acc ch -> acc * 10 + Char.digitToInt ch) 0 (Txt.unpack digits)
                                    in  Just (num, Txt.stripStart body)
                            _ -> Nothing
                _ -> Nothing

parseListBlock :: Int -> ParsedListLine -> [Text] -> (MarkdownBlock, [Text])
parseListBlock depth firstLine rest =
    let (contLines, afterCont) = collectListContinuationLines firstLine.indentWidth rest
        firstContent :: [MarkdownInline]
        firstContent = appendListContinuations firstLine.item.content contLines
        (firstChildren, afterFirstChildren) = collectChildLists depth firstLine.indentWidth afterCont
        firstItem :: ListItem
        firstItem = ListItem
            { taskChecked = firstLine.item.taskChecked
            , content     = firstContent
            , children    = firstChildren
            }
        (moreItems, afterList) =
            collectListItems depth firstLine.indentWidth firstLine.kind afterFirstChildren
        block :: MarkdownBlock
        block = case firstLine.kind of
            ListUnordered       -> MdUnorderedList (firstItem : moreItems)
            ListOrdered startNo -> MdOrderedList startNo (firstItem : moreItems)
    in  (block, afterList)

collectListItems :: Int -> Int -> ListKind -> [Text] -> ([ListItem], [Text])
collectListItems depth baseIndent targetKind = go []
  where
    go :: [ListItem] -> [Text] -> ([ListItem], [Text])
    go acc [] = (reverse acc, [])
    go acc (l : ls) = case parseListLine l of
        Just parsed
            | isSameListLevel depth baseIndent parsed.indentWidth
                && isSameListKind targetKind parsed.kind ->
                    let (contLines, afterCont) = collectListContinuationLines parsed.indentWidth ls
                        itemContent :: [MarkdownInline]
                        itemContent = appendListContinuations parsed.item.content contLines
                        (itemChildren, afterChildren) = collectChildLists depth baseIndent afterCont
                        completedItem :: ListItem
                        completedItem = ListItem
                            { taskChecked = parsed.item.taskChecked
                            , content     = itemContent
                            , children    = itemChildren
                            }
                    in  go (completedItem : acc) afterChildren
        _ ->
            (reverse acc, l : ls)

-- | リスト項目の直後に続くインデントされた継続行（新ブロック開始でない行）を収集する。
collectListContinuationLines :: Int -> [Text] -> ([Text], [Text])
collectListContinuationLines itemIndent = go []
  where
    go :: [Text] -> [Text] -> ([Text], [Text])
    go acc [] = (reverse acc, [])
    go acc (l : ls)
        | isListContinuationLine itemIndent l ls = go (l : acc) ls
        | otherwise                              = (reverse acc, l : ls)

    isListContinuationLine :: Int -> Text -> [Text] -> Bool
    isListContinuationLine baseInd l ls =
        let (ind, _) = measureIndent l
        in  ind > baseInd
                && not (Txt.null (Txt.strip l))
                && not (isHtmlCommentLine l)
                && isNothing (parseListLine l)
                && isNothing (parseFenceOpen l)
                && not (isThematicBreak l)
                && isNothing (parseAtxHeading l)
                && not (isBlockQuoteLine l)
                && isNothing (parseTableStart l ls)

appendListContinuations :: [MarkdownInline] -> [Text] -> [MarkdownInline]
appendListContinuations baseInlines [] = baseInlines
appendListContinuations baseInlines contLines =
    baseInlines <> [InlineSoftBreak] <> parseParagraphInlines contLines

-- | 親項目より 2 スペース以上深くインデントされた後続リストを子ブロックとして再帰収集する。
-- 2 スペース・3 スペース・4 スペースおよびタブインデントのいずれのネスト記法にも対応し、
-- 1 スペースのみの微差は同階層として扱う。
collectChildLists :: Int -> Int -> [Text] -> ([MarkdownBlock], [Text])
collectChildLists depth parentIndent remainingLines
    | depth >= maxListNestDepth = ([], remainingLines)
    | otherwise                 = go [] remainingLines
  where
    go :: [MarkdownBlock] -> [Text] -> ([MarkdownBlock], [Text])
    go acc [] = (reverse acc, [])
    go acc (l : ls) = case parseListLine l of
        Just parsed
            | parsed.indentWidth >= parentIndent + 2 ->
                let (childBlock, afterChild) = parseListBlock (depth + 1) parsed ls
                in  go (childBlock : acc) afterChild
        _ ->
            (reverse acc, l : ls)

isSameListLevel :: Int -> Int -> Int -> Bool
isSameListLevel depth baseIndent candidateIndent
    | depth >= maxListNestDepth = candidateIndent >= baseIndent
    | otherwise                 = candidateIndent >= baseIndent && candidateIndent < baseIndent + 2

isSameListKind :: ListKind -> ListKind -> Bool
isSameListKind ListUnordered ListUnordered = True
isSameListKind ListOrdered{} ListOrdered{} = True
isSameListKind _             _             = False

buildListItem :: Text -> ListItem
buildListItem body
    | Just rest <- Txt.stripPrefix "[ ] " body = ListItem (Just False) (parseInlines rest) []
    | Just rest <- Txt.stripPrefix "[x] " body = ListItem (Just True)  (parseInlines rest) []
    | Just rest <- Txt.stripPrefix "[X] " body = ListItem (Just True)  (parseInlines rest) []
    | body == "[ ]"                            = ListItem (Just False) [] []
    | body == "[x]" || body == "[X]"           = ListItem (Just True)  [] []
    | otherwise                                = ListItem Nothing      (parseInlines body) []

collectParagraphLines :: [Text] -> ([Text], [Text])
collectParagraphLines [] = ([], [])
collectParagraphLines (first : rest) = go [first] rest
  where
    go :: [Text] -> [Text] -> ([Text], [Text])
    go acc [] = (reverse acc, [])
    go acc (l : ls)
        | startsNewBlock l ls = (reverse acc, l : ls)
        | otherwise           = go (l : acc) ls

    startsNewBlock :: Text -> [Text] -> Bool
    startsNewBlock l ls =
        Txt.null (Txt.strip l)
            || isHtmlCommentLine l
            || isJust (parseFenceOpen l)
            || isThematicBreak l
            || isJust (parseAtxHeading l)
            || isBlockQuoteLine l
            || isJust (parseTableStart l ls)
            || isJust (parseTopLevelListLine l)

-- | @<!-- TOC -->@ / @<!-- /TOC -->@ 等の単独 HTML コメント行を判定し、プレビュー出力から除外する。
isHtmlCommentLine :: Text -> Bool
isHtmlCommentLine line =
    let trimmed :: Text
        trimmed = Txt.strip line
    in  Txt.length trimmed >= 7
            && Txt.isPrefixOf "<!--" trimmed
            && Txt.isSuffixOf "-->" trimmed

parseParagraphInlines :: [Text] -> [MarkdownInline]
parseParagraphInlines [] = []
parseParagraphInlines [single] = parseInlines (Txt.stripStart single)
parseParagraphInlines (l : ls) =
    let hasHardBreak :: Bool
        hasHardBreak = Txt.isSuffixOf "  " l || Txt.isSuffixOf "\\" l

        cleanedLine :: Text
        cleanedLine
            | Txt.isSuffixOf "  " l = Txt.stripEnd l
            | Txt.isSuffixOf "\\" l = Txt.dropEnd 1 l
            | otherwise             = Txt.stripEnd l

        breakNode :: MarkdownInline
        breakNode = if hasHardBreak then InlineHardBreak else InlineSoftBreak
    in  parseInlines (Txt.stripStart cleanedLine) <> [breakNode] <> parseParagraphInlines ls

-- | 単一行 (または段落セグメント) のインライン Markdown 記法をパースする。
parseInlines :: Text -> [MarkdownInline]
parseInlines = mergeAdjacentText . go False
  where
    go :: Bool -> Text -> [MarkdownInline]
    go _ txt | Txt.null txt = []
    go prevWord txt = case Txt.uncons txt of
        Nothing -> []
        Just (ch, rest)
            | ch == '\\' ->
                case Txt.uncons rest of
                    Just (escaped, afterEsc) | isAsciiPunctuation escaped ->
                        InlineText (Txt.singleton escaped) : go False afterEsc
                    _ ->
                        InlineText "\\" : go False rest
            | ch == '`' ->
                case parseInlineCode txt of
                    Just (codeText, afterCode) -> InlineCode codeText : go False afterCode
                    Nothing ->
                        let (ticks, afterTicks) = Txt.span (== '`') txt
                        in  InlineText ticks : go False afterTicks
            | ch == '<' ->
                case parseAngleAutolink txt of
                    Just (safeUrl, labelTxt, afterAuto) ->
                        InlineLink safeUrl [InlineText labelTxt] : go False afterAuto
                    Nothing ->
                        InlineText "<" : go False rest
            | not prevWord && (Txt.isPrefixOf "https://" txt || Txt.isPrefixOf "http://" txt) ->
                case parseBareAutolink txt of
                    Just (safeUrl, urlTxt, afterAuto) ->
                        InlineLink safeUrl [InlineText urlTxt] : go False afterAuto
                    Nothing ->
                        InlineText (Txt.singleton ch) : go True rest
            | ch == '!' && Txt.isPrefixOf "[" rest ->
                case parseBracketAndParen rest of
                    Just (altText, urlRaw, afterImg) ->
                        case mkSafeUrl urlRaw of
                            Just safeUrl -> InlineImage safeUrl altText : go False afterImg
                            Nothing      -> InlineText altText : go False afterImg
                    Nothing ->
                        InlineText "!" : go False rest
            | ch == '[' ->
                case parseBracketAndParen txt of
                    Just (labelText, urlRaw, afterLink) ->
                        case mkSafeUrl urlRaw of
                            Just safeUrl -> InlineLink safeUrl (parseInlines labelText) : go False afterLink
                            Nothing      -> parseInlines labelText <> go False afterLink
                    Nothing ->
                        InlineText "[" : go False rest
            | Txt.isPrefixOf "***" txt ->
                case parseDelimited "***" False txt of
                    Just (inner, after) -> InlineStrong [InlineEmph (parseInlines inner)] : go False after
                    Nothing             -> InlineText "***" : go False (Txt.drop 3 txt)
            | Txt.isPrefixOf "___" txt && not prevWord ->
                case parseDelimited "___" True txt of
                    Just (inner, after) -> InlineStrong [InlineEmph (parseInlines inner)] : go False after
                    Nothing             -> InlineText "___" : go False (Txt.drop 3 txt)
            | Txt.isPrefixOf "**" txt ->
                case parseDelimited "**" False txt of
                    Just (inner, after) -> InlineStrong (parseInlines inner) : go False after
                    Nothing             -> InlineText "**" : go False (Txt.drop 2 txt)
            | Txt.isPrefixOf "__" txt && not prevWord ->
                case parseDelimited "__" True txt of
                    Just (inner, after) -> InlineStrong (parseInlines inner) : go False after
                    Nothing             -> InlineText "__" : go False (Txt.drop 2 txt)
            | Txt.isPrefixOf "~~" txt ->
                case parseDelimited "~~" False txt of
                    Just (inner, after) -> InlineStrike (parseInlines inner) : go False after
                    Nothing             -> InlineText "~~" : go False (Txt.drop 2 txt)
            | ch == '*' ->
                case parseDelimited "*" False txt of
                    Just (inner, after) -> InlineEmph (parseInlines inner) : go False after
                    Nothing             -> InlineText "*" : go False rest
            | ch == '_' && not prevWord ->
                case parseDelimited "_" True txt of
                    Just (inner, after) -> InlineEmph (parseInlines inner) : go False after
                    Nothing             -> InlineText "_" : go False rest
            | otherwise ->
                let (plain, remaining) = Txt.break isInlineSpecial rest
                    chunk :: Text
                    chunk = Txt.cons ch plain

                    endsWithWord :: Bool
                    endsWithWord = maybe False (isWordChar . snd) (Txt.unsnoc chunk)
                in  InlineText chunk : go endsWithWord remaining

    isInlineSpecial :: Char -> Bool
    isInlineSpecial c =
        c == '\\' || c == '`' || c == '*' || c == '_' || c == '~' || c == '[' || c == '!' || c == '<' || c == 'h'

    parseAngleAutolink :: Text -> Maybe (SafeUrl, Text, Text)
    parseAngleAutolink raw = do
        afterLt <- Txt.stripPrefix "<" raw
        let (inside, afterInside) = Txt.break (\ c -> c == '>' || Char.isSpace c) afterLt
        afterGt <- Txt.stripPrefix ">" afterInside
        if Txt.isPrefixOf "https://" (Txt.toLower inside)
            || Txt.isPrefixOf "http://" (Txt.toLower inside)
            || Txt.isPrefixOf "mailto:" (Txt.toLower inside)
            then do
                safe <- mkSafeUrl inside
                let labelTxt :: Text
                    labelTxt =
                        if Txt.isPrefixOf "mailto:" (Txt.toLower inside)
                            then Txt.drop 7 inside
                            else inside
                Just (safe, labelTxt, afterGt)
            else Nothing

    parseBareAutolink :: Text -> Maybe (SafeUrl, Text, Text)
    parseBareAutolink raw =
        let (rawToken, restAfterToken) = Txt.break isBareUrlStop raw
            (trimmedUrl, trailingPunct) = trimTrailingUrlPunct rawToken
        in  if Txt.length trimmedUrl <= 8
                then Nothing
                else do
                    safe <- mkSafeUrl trimmedUrl
                    Just (safe, trimmedUrl, trailingPunct <> restAfterToken)
      where
        isBareUrlStop :: Char -> Bool
        isBareUrlStop c =
            Char.isSpace c || c == '<' || c == '>' || c == '"' || c == '\'' || c == '`'

        trimTrailingUrlPunct :: Text -> (Text, Text)
        trimTrailingUrlPunct tok =
            let initOpenParen :: Int
                initOpenParen = Txt.count "(" tok
                initCloseParen :: Int
                initCloseParen = Txt.count ")" tok
                initOpenBracket :: Int
                initOpenBracket = Txt.count "[" tok
                initCloseBracket :: Int
                initCloseBracket = Txt.count "]" tok
            in  goTrim tok initOpenParen initCloseParen initOpenBracket initCloseBracket []
          where
            goTrim :: Text -> Int -> Int -> Int -> Int -> [Char] -> (Text, Text)
            goTrim cur oP cP oB cB acc = case Txt.unsnoc cur of
                Just (initTxt, lastCh)
                    | lastCh `elem` (['.', ',', ';', ':', '!', '?'] :: [Char]) ->
                        goTrim initTxt oP cP oB cB (lastCh : acc)
                    | lastCh == ')' && cP > oP ->
                        goTrim initTxt oP (cP - 1) oB cB (lastCh : acc)
                    | lastCh == ']' && cB > oB ->
                        goTrim initTxt oP cP oB (cB - 1) (lastCh : acc)
                _ -> (cur, Txt.pack acc)

    isWordChar :: Char -> Bool
    isWordChar = Char.isAlphaNum

    isAsciiPunctuation :: Char -> Bool
    isAsciiPunctuation c =
        Char.isAscii c && (Char.isPunctuation c || Char.isSymbol c)

parseInlineCode :: Text -> Maybe (Text, Text)
parseInlineCode txt =
    let (ticks, afterOpen) = Txt.span (== '`') txt
        tickLen :: Int
        tickLen = Txt.length ticks
    in  if tickLen == 0
            then Nothing
            else findExactClosingTicks tickLen [] afterOpen
  where
    -- CommonMark 準拠: 開始と厳密に同じ長さの連続バッククォートのみを閉じ記号として認識する
    findExactClosingTicks :: Int -> [Text] -> Text -> Maybe (Text, Text)
    findExactClosingTicks targetLen acc remaining =
        let (plain, rest) = Txt.break (== '`') remaining
            acc1 :: [Text]
            acc1 = if Txt.null plain then acc else plain : acc
        in  if Txt.null rest
                then Nothing
                else
                    let (run, afterRun) = Txt.span (== '`') rest
                    in  if Txt.length run == targetLen
                            then Just (stripCodePadding (Txt.concat (reverse acc1)), afterRun)
                            else findExactClosingTicks targetLen (run : acc1) afterRun

    stripCodePadding :: Text -> Text
    stripCodePadding raw
        | Txt.length raw >= 2
            && Txt.isPrefixOf " " raw
            && Txt.isSuffixOf " " raw
            && not (Txt.all (== ' ') raw) =
            Txt.drop 1 (Txt.dropEnd 1 raw)
        | otherwise = raw

-- | 区切り記号 (例: @**@, @_@) で囲まれたインライン区間を切り出す。
-- バックスラッシュエスケープ・インラインコードスパン内の記号・ネストされた強調を安全にスキップする。
-- @requireWordBoundary@ が 'True' の場合 (アンダースコア系)、閉じ記号の直後が英数字であれば
-- 語中アンダースコア (@snake_case_name@ 等) とみなし強調として解釈しない。
parseDelimited :: Text -> Bool -> Text -> Maybe (Text, Text)
parseDelimited delim requireWordBoundary txt = do
    afterOpen <- Txt.stripPrefix delim txt
    if Txt.null afterOpen || Txt.isPrefixOf " " afterOpen
        then Nothing
        else findClosingDelim False Nothing [] afterOpen
  where
    delimLen :: Int
    delimLen = Txt.length delim

    delimChar :: Char
    delimChar = maybe '*' fst (Txt.uncons delim)

    -- innerNested tracks whether a complementary-length run of the same char
    -- (e.g. * inside **, or ** inside *) is currently open so we don't close early.
    -- fallbackClose records the first valid outer closing candidate seen while
    -- innerNested is True so inputs like **2 * 3** still close properly if the
    -- inner single marker never closes.
    findClosingDelim :: Bool -> Maybe (Text, Text) -> [Text] -> Text -> Maybe (Text, Text)
    findClosingDelim _           fallback _   remaining | Txt.null remaining = fallback
    findClosingDelim innerNested fallback acc remaining = case Txt.uncons remaining of
        Nothing -> fallback
        Just ('\\', afterSlash) ->
            case Txt.uncons afterSlash of
                Nothing -> fallback
                Just (escCh, rest2) ->
                    findClosingDelim innerNested fallback (Txt.pack ['\\', escCh] : acc) rest2
        Just ('`', _) ->
            let (ticks, afterOpenTicks) = Txt.span (== '`') remaining
                tLen :: Int
                tLen = Txt.length ticks
            in  case skipCodeSpan tLen [] afterOpenTicks of
                    Just (codeRaw, restAfterCode) ->
                        findClosingDelim innerNested fallback (codeRaw : ticks : acc) restAfterCode
                    Nothing ->
                        findClosingDelim innerNested fallback (ticks : acc) afterOpenTicks
        Just (ch, rest)
            | ch == delimChar ->
                let (run, afterRun) = Txt.span (== delimChar) remaining
                    runLen :: Int
                    runLen = Txt.length run
                    innerSoFar :: Text
                    innerSoFar = Txt.concat (reverse acc)
                    endsWithSpace :: Bool
                    endsWithSpace = Txt.isSuffixOf " " innerSoFar
                    afterCloseExact :: Text
                    afterCloseExact = Txt.drop delimLen remaining
                    followedByWord :: Text -> Bool
                    followedByWord remAfter = maybe False (Char.isAlphaNum . fst) (Txt.uncons remAfter)
                    canCloseWith :: Text -> Bool
                    canCloseWith remAfter =
                        not (Txt.null innerSoFar)
                            && not endsWithSpace
                            && not (requireWordBoundary && followedByWord remAfter)
                    complementaryLen :: Int
                    complementaryLen = if delimLen == 1 then 2 else 1
                    nextFallback :: Maybe (Text, Text)
                    nextFallback = case fallback of
                        Just _  -> fallback
                        Nothing
                            | runLen == delimLen && canCloseWith afterCloseExact -> Just (innerSoFar, afterRun)
                            | otherwise                                          -> Nothing
                in  if runLen == delimLen && not innerNested && canCloseWith afterCloseExact
                        then Just (innerSoFar, afterRun)
                        else if innerNested && runLen >= delimLen + complementaryLen && canCloseWith (Txt.drop (delimLen + complementaryLen) remaining)
                            then
                                -- 内側のネスト強調 (complementaryLen) と外側 (delimLen) を同時に閉じる
                                let innerClose :: Text
                                    innerClose = Txt.take complementaryLen run
                                    leftover :: Text
                                    leftover = Txt.drop (delimLen + complementaryLen) run
                                in  Just (innerSoFar <> innerClose, leftover <> afterRun)
                            else if delimLen <= 2 && runLen == complementaryLen
                                then
                                    let canFlip :: Bool
                                        canFlip =
                                            if innerNested
                                                then not endsWithSpace
                                                else not (Txt.null afterRun) && not (Txt.isPrefixOf " " afterRun)
                                        nextNested :: Bool
                                        nextNested = if canFlip then not innerNested else innerNested
                                    in  findClosingDelim nextNested nextFallback (run : acc) afterRun
                                else if not innerNested && runLen > delimLen && canCloseWith afterCloseExact
                                    then
                                        let extraRun :: Text
                                            extraRun = Txt.drop delimLen run
                                        in  Just (innerSoFar, extraRun <> afterRun)
                                    else findClosingDelim innerNested nextFallback (run : acc) afterRun
            | otherwise ->
                let (plain, nextRem) = Txt.break (\ c -> c == '\\' || c == '`' || c == delimChar) rest
                in  findClosingDelim innerNested fallback (Txt.cons ch plain : acc) nextRem

    skipCodeSpan :: Int -> [Text] -> Text -> Maybe (Text, Text)
    skipCodeSpan targetLen acc remTxt =
        let (plain, rest) = Txt.break (== '`') remTxt
            acc1 :: [Text]
            acc1 = if Txt.null plain then acc else plain : acc
        in  if Txt.null rest
                then Nothing
                else
                    let (run, afterRun) = Txt.span (== '`') rest
                    in  if Txt.length run == targetLen
                            then Just (Txt.concat (reverse (run : acc1)), afterRun)
                            else skipCodeSpan targetLen (run : acc1) afterRun

-- | 先頭 @[@ に対応する最初の @]@ をブラケットのネストを考慮して特定し、
-- その直後が @(@ であれば対応する閉じ @)@ までを O(n) のスライスで抽出する。
-- これにより @[note] and [link](url)@ のような複数ブラケットを含む文でも誤結合しない。
parseBracketAndParen :: Text -> Maybe (Text, Text, Text)
parseBracketAndParen txt = do
    afterOpenBracket <- Txt.stripPrefix "[" txt
    (label, afterCloseBracket) <- splitBalanced '[' ']' afterOpenBracket
    afterOpenParen <- Txt.stripPrefix "(" afterCloseBracket
    (rawInside, afterCloseParen) <- splitBalanced '(' ')' afterOpenParen
    destUrl <- extractLinkDestination rawInside
    Just (label, destUrl, afterCloseParen)

-- | リンク/画像の @(...)@ 内部からオプションのタイトル部 (@"title"@ / @'title'@ / @(title)@) を
-- 取り除いて URL 部分のみを抽出する。山括弧形式 (@<https://...>@) にも対応する。
extractLinkDestination :: Text -> Maybe Text
extractLinkDestination raw =
    let trimmed :: Text
        trimmed = Txt.strip raw
    in  case Txt.uncons trimmed of
            Nothing -> Nothing
            Just ('<', afterLt) ->
                let (dest, rest) = Txt.break (== '>') afterLt
                in  case Txt.uncons rest of
                        Just ('>', afterGt)
                            | isValidOptionalTitle (Txt.strip afterGt) -> Just dest
                        _ -> Nothing
            _ ->
                let (dest, rest) = Txt.break Char.isSpace trimmed
                    afterSpace :: Text
                    afterSpace = Txt.strip rest
                in  if Txt.null dest || not (isValidOptionalTitle afterSpace)
                        then Nothing
                        else Just dest
  where
    isValidOptionalTitle :: Text -> Bool
    isValidOptionalTitle t
        | Txt.null t                                                            = True
        | Txt.length t >= 2 && Txt.isPrefixOf "\"" t && Txt.isSuffixOf "\"" t   = True
        | Txt.length t >= 2 && Txt.isPrefixOf "'"  t && Txt.isSuffixOf "'"  t   = True
        | Txt.length t >= 2 && Txt.isPrefixOf "("  t && Txt.isSuffixOf ")"  t   = True
        | otherwise                                                             = False

-- | 開き/閉じ文字のネストを追跡しつつ O(n) スライスで最初の対応閉じ文字までを分割する。
splitBalanced :: Char -> Char -> Text -> Maybe (Text, Text)
splitBalanced openCh closeCh input = do
    closeIdx <- findCloseIndex (0 :: Int) (0 :: Int) input
    let (inside, closeAndRest) = Txt.splitAt closeIdx input
    Just (inside, Txt.drop 1 closeAndRest)
  where
    findCloseIndex :: Int -> Int -> Text -> Maybe Int
    findCloseIndex depth idx remaining =
        let (skipped, rest) = Txt.break isRelevant remaining
            idx1 :: Int
            idx1 = idx + Txt.length skipped
        in  case Txt.uncons rest of
                Nothing -> Nothing
                Just (ch, afterCh)
                    | ch == '\\' ->
                        case Txt.uncons afterCh of
                            Nothing         -> Nothing
                            Just (_, rest2) -> findCloseIndex depth (idx1 + 2) rest2
                    | ch == openCh ->
                        findCloseIndex (depth + 1) (idx1 + 1) afterCh
                    | ch == closeCh && depth == 0 ->
                        Just idx1
                    | ch == closeCh ->
                        findCloseIndex (depth - 1) (idx1 + 1) afterCh
                    | otherwise ->
                        findCloseIndex depth (idx1 + 1) afterCh

    isRelevant :: Char -> Bool
    isRelevant c = c == openCh || c == closeCh || c == '\\'

-- | 連続する 'InlineText' ノードを O(n) の単一 'Txt.concat' で結合する。
mergeAdjacentText :: [MarkdownInline] -> [MarkdownInline]
mergeAdjacentText [] = []
mergeAdjacentText (InlineText first : rest) =
    let (moreTexts, afterTexts) = collectTexts [first] rest
    in  InlineText (Txt.concat (reverse moreTexts)) : mergeAdjacentText afterTexts
  where
    collectTexts :: [Text] -> [MarkdownInline] -> ([Text], [MarkdownInline])
    collectTexts acc (InlineText t : xs) = collectTexts (t : acc) xs
    collectTexts acc xs                  = (acc, xs)
mergeAdjacentText (item : rest) =
    item : mergeAdjacentText rest

stripUpTo3Spaces :: Text -> Text
stripUpTo3Spaces = go (0 :: Int)
  where
    go :: Int -> Text -> Text
    go n s
        | n >= 3    = s
        | otherwise = case Txt.uncons s of
            Just (' ', rest) -> go (n + 1) rest
            _                -> s

-- | パース済み Markdown ブロック AST を安全な Miso 'View' ツリーへレンダリングする。
-- 各見出しへ決定的な @id@ アンカー属性を付与し、TOC リンクと一致させる。
renderMarkdownBlocks :: [MarkdownBlock] -> View context props model action
renderMarkdownBlocks blocks =
    H.div_ [ HP.class_ "tt-md-preview" ] (fst (renderBlocksWithSlugs Set.empty blocks))

-- | Markdown テキストを直接安全な Miso 'View' へレンダリングする。
renderMarkdownView :: Text -> View context props model action
renderMarkdownView = renderMarkdownBlocks . parseMarkdown

renderBlocksWithSlugs ::
       Set Text
    -> [MarkdownBlock]
    -> ([View context props model action], Set Text)
renderBlocksWithSlugs used [] = ([], used)
renderBlocksWithSlugs used (b : bs) =
    let (v, used1) = renderBlockWithSlugs used b
        (vs, used2) = renderBlocksWithSlugs used1 bs
    in  (v : vs, used2)

renderBlockWithSlugs ::
       Set Text
    -> MarkdownBlock
    -> (View context props model action, Set Text)
renderBlockWithSlugs used (MdHeading level inlines) =
    let (uniqueSlug, nextUsed) = assignUniqueSlug used (inlinesPlainText inlines)

        idAttr :: [Attribute model action]
        idAttr = [ HP.id_ (ms uniqueSlug) ]

        children :: [View context props model action]
        children = map renderInline inlines

        viewNode :: View context props model action
        viewNode = case level of
            1 -> H.h1_ idAttr children
            2 -> H.h2_ idAttr children
            3 -> H.h3_ idAttr children
            4 -> H.h4_ idAttr children
            5 -> H.h5_ idAttr children
            _ -> H.h6_ idAttr children
    in  (viewNode, nextUsed)
renderBlockWithSlugs used (MdBlockQuote innerBlocks) =
    let (innerViews, nextUsed) = renderBlocksWithSlugs used innerBlocks
    in  (H.blockquote_ [ HP.class_ "tt-md-quote" ] innerViews, nextUsed)
renderBlockWithSlugs used other =
    (renderBlock other, used)

inlinesPlainText :: [MarkdownInline] -> Text
inlinesPlainText = Txt.concat . map go
  where
    go :: MarkdownInline -> Text
    go (InlineText t)        = t
    go (InlineCode t)        = t
    go (InlineEmph xs)       = inlinesPlainText xs
    go (InlineStrong xs)     = inlinesPlainText xs
    go (InlineStrike xs)     = inlinesPlainText xs
    go (InlineLink _ xs)     = inlinesPlainText xs
    go (InlineImage _ alt)   = alt
    go InlineSoftBreak       = " "
    go InlineHardBreak       = " "

renderBlock :: MarkdownBlock -> View context props model action
renderBlock (MdHeading level inlines) =
    fst (renderBlockWithSlugs Set.empty (MdHeading level inlines))
renderBlock (MdParagraph inlines) =
    H.p_ [] (map renderInline inlines)
renderBlock (MdCodeBlock mLang codeBody) =
    let codeAttrs :: [Attribute model action]
        codeAttrs = case mLang of
            Nothing   -> []
            Just lang -> [ HP.class_ (ms ("language-" <> lang)) ]
    in  H.pre_ [ HP.class_ "tt-md-pre" ]
            [ H.code_ codeAttrs [ text (ms codeBody) ] ]
renderBlock (MdBlockQuote innerBlocks) =
    H.blockquote_ [ HP.class_ "tt-md-quote" ] (map renderBlock innerBlocks)
renderBlock (MdUnorderedList items) =
    H.ul_ [ HP.class_ "tt-md-list" ] (map renderListItem items)
renderBlock (MdOrderedList startNum items) =
    let listAttrs :: [Attribute model action]
        listAttrs =
            [ HP.class_ "tt-md-list" ]
                <> [ MP.textProp "start" (ms (Txt.pack (show startNum))) | startNum /= 1 ]
    in  H.ol_ listAttrs (map renderListItem items)
renderBlock (MdTable aligns headers rows) =
    H.div_ [ HP.class_ "tt-md-table-wrap" ]
        [ H.table_ [ HP.class_ "tt-md-table" ]
            [ H.thead_ []
                [ H.tr_ [] (zipWith renderHeaderCell paddedAligns headers) ]
            , H.tbody_ []
                (map (renderBodyRow paddedAligns) rows)
            ]
        ]
  where
    paddedAligns :: [TableAlign]
    paddedAligns = aligns <> repeat AlignDefault

    renderHeaderCell :: TableAlign -> [MarkdownInline] -> View context props model action
    renderHeaderCell align cellInlines =
        H.th_ (alignClassAttr align) (map renderInline cellInlines)

    renderBodyRow :: [TableAlign] -> [[MarkdownInline]] -> View context props model action
    renderBodyRow colAligns cells =
        H.tr_ [] (zipWith renderBodyCell colAligns cells)

    renderBodyCell :: TableAlign -> [MarkdownInline] -> View context props model action
    renderBodyCell align cellInlines =
        H.td_ (alignClassAttr align) (map renderInline cellInlines)

    alignClassAttr :: TableAlign -> [Attribute model action]
    alignClassAttr AlignDefault = []
    alignClassAttr AlignLeft    = [ HP.class_ "tt-md-align-left" ]
    alignClassAttr AlignCenter  = [ HP.class_ "tt-md-align-center" ]
    alignClassAttr AlignRight   = [ HP.class_ "tt-md-align-right" ]
renderBlock MdThematicBreak =
    H.hr_ [ HP.class_ "tt-md-hr" ]

renderListItem :: ListItem -> View context props model action
renderListItem item =
    let inlineViews :: [View context props model action]
        inlineViews = map renderInline item.content

        childViews :: [View context props model action]
        childViews = map renderBlock item.children
    in  case item.taskChecked of
            Nothing ->
                H.li_ [] (inlineViews <> childViews)
            Just isDone ->
                H.li_ [ HP.class_ "tt-md-task-item" ]
                    ( H.input_
                        [ HP.type_ "checkbox"
                        , HP.class_ "tt-md-task-box"
                        , HP.checked_ isDone
                        , HP.disabled_
                        ]
                    : (inlineViews <> childViews)
                    )

renderInline :: MarkdownInline -> View context props model action
renderInline (InlineText txt) =
    text (ms txt)
renderInline (InlineCode codeText) =
    H.code_ [ HP.class_ "tt-md-inline-code" ] [ text (ms codeText) ]
renderInline (InlineEmph inlines) =
    H.em_ [] (map renderInline inlines)
renderInline (InlineStrong inlines) =
    H.strong_ [] (map renderInline inlines)
renderInline (InlineStrike inlines) =
    H.del_ [] (map renderInline inlines)
renderInline (InlineLink safeUrl labelInlines) =
    let hrefTxt :: Text
        hrefTxt = toText safeUrl

        externalAttrs :: [Attribute model action]
        externalAttrs =
            if isExternalUrl hrefTxt
                then [ HP.target_ "_blank", HP.rel_ "noopener noreferrer" ]
                else []
    in  H.a_ ([ HP.href_ (ms hrefTxt) ] <> externalAttrs) (map renderInline labelInlines)
renderInline (InlineImage safeUrl altText) =
    H.img_
        [ HP.src_ (ms (toText safeUrl))
        , HP.alt_ (ms altText)
        , HP.class_ "tt-md-img"
        , HP.loading_ "lazy"
        ]
renderInline InlineSoftBreak =
    text " "
renderInline InlineHardBreak =
    H.br_ []

isExternalUrl :: Text -> Bool
isExternalUrl url =
    Txt.isPrefixOf "http://" (Txt.toLower url)
        || Txt.isPrefixOf "https://" (Txt.toLower url)
