{-# LANGUAGE BangPatterns          #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | GFM Markdown テーブルの走査・パース・全角幅考慮フォーマットおよびセルエスケープ処理。
-- テーブル列揃え整形と CSV / TSV 変換の双方で単一のコードフェンス・Frontmatter 保護付きテーブル走査器を共有する。
module TamaTsuzura.Extensions.MarkdownTableTools.GfmTable
    ( ColumnAlign(..)
    , GfmTableBlock(..)
    , eastAsianTextWidth
    , transformGfmTablesInBody
    , normalizeCellCount
    , formatGfmTable
    , escapeTableCell
    , unescapeTableCell
    ) where

import qualified Data.Char                       as Char
import           Data.Maybe                      (fromMaybe, isJust)
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           TamaTsuzura.Common.Document     (DocumentBody(..))
import           TamaTsuzura.Common.Ruby         (MatchOutcome(..), matchBraceRubyAt)
import           TamaTsuzura.Common.ToText       (ToText(..))
import           TamaTsuzura.Extensions.Internal
    ( BacktickRuns
    , FenceState
    , consumeBacktickRun
    , consumeEscapedBacktick
    , countBacktickRuns
    , decrementBacktickRuns
    , isClosingFence
    , joinLinesPreservingEnd
    , matchExactBacktickSpan
    , parseOpeningFence
    , splitLeadingFrontmatter
    , splitLinesPreservingEnd
    )

-- | GFM テーブル各列の配置記号種別。
data ColumnAlign
    = AlignNone
      -- ^ 配置未指定 (@---@)
    | AlignLeft
      -- ^ 左揃え (@:---@)
    | AlignCenter
      -- ^ 中央揃え (@:---:@)
    | AlignRight
      -- ^ 右揃え (@---:@)
    deriving (Eq, Show)

-- | 検出された単一の GFM テーブルブロック。
data GfmTableBlock = GfmTableBlock
    { headerCells :: ![Text]
      -- ^ ヘッダ行の各セル文字列
    , aligns      :: ![ColumnAlign]
      -- ^ 区切り行から解析した各列の配置記号 (長さは 'headerCells' と一致)
    , bodyRows    :: ![[Text]]
      -- ^ 列数正規化済みのデータ行一覧
    } deriving (Eq, Show)

-- | 東アジア文字幅を考慮したテキスト表示幅を算出する (結合文字 = 0、全角・絵文字 = 2、半角 = 1)。
eastAsianTextWidth :: Text -> Int
eastAsianTextWidth = Txt.foldl' (\ acc ch -> acc + charDisplayWidth ch) 0
  where
    charDisplayWidth :: Char -> Int
    charDisplayWidth ch
        | isZeroWidth ch = 0
        | isWideChar ch  = 2
        | otherwise      = 1

    isZeroWidth :: Char -> Bool
    isZeroWidth ch =
        let cat :: Char.GeneralCategory
            cat = Char.generalCategory ch
        in  cat == Char.NonSpacingMark
                || cat == Char.EnclosingMark
                || cat == Char.Format

    isWideChar :: Char -> Bool
    isWideChar ch =
        let cp :: Int
            cp = Char.ord ch
        in  (cp >= 0x1100 && cp <= 0x115F)
                || cp == 0x2329 || cp == 0x232A
                || (cp >= 0x2E80 && cp <= 0x303E)
                || (cp >= 0x3040 && cp <= 0xA4CF)
                || (cp >= 0xAC00 && cp <= 0xD7A3)
                || (cp >= 0xF900 && cp <= 0xFAFF)
                || (cp >= 0xFE10 && cp <= 0xFE19)
                || (cp >= 0xFE30 && cp <= 0xFE6F)
                || (cp >= 0xFF01 && cp <= 0xFF60)
                || (cp >= 0xFFE0 && cp <= 0xFFE6)
                || (cp >= 0x1F300 && cp <= 0x1FAFF)
                || (cp >= 0x20000 && cp <= 0x3FFFD)

-- | YAML Frontmatter・コードフェンス・引用ブロックを保護しながら文書内の全 GFM テーブルを検出し、
-- 各テーブルへ @onTable@ を適用して行リストを置換する共通走査器。
-- 戻り値は @(変換後本文, 処理したテーブル個数)@。
transformGfmTablesInBody ::
       Maybe FenceState
    -> Bool
    -> Bool
    -> (GfmTableBlock -> [Text])
    -> DocumentBody
    -> (DocumentBody, Int)
transformGfmTablesInBody initFence startsAtBol allowFm onTable body =
    let (rawLines, hadTrailing) = splitLinesPreservingEnd (toText body)
        (outLines, cnt) =
            if allowFm
                then case splitLeadingFrontmatter rawLines of
                    Just (fmLines, restLines) ->
                        let (nextRest, c) = scanLines initFence startsAtBol 0 [] restLines
                        in  (fmLines <> nextRest, c)
                    Nothing -> scanLines initFence startsAtBol 0 [] rawLines
                else scanLines initFence startsAtBol 0 [] rawLines
    in  (DocumentBody (joinLinesPreservingEnd outLines hadTrailing), cnt)
  where
    scanLines :: Maybe FenceState -> Bool -> Int -> [Text] -> [Text] -> ([Text], Int)
    scanLines _      _     !cnt acc [] = (reverse acc, cnt)
    scanLines mFence isBol !cnt acc (line : rest) = case mFence of
        Just fence ->
            let nextFence :: Maybe FenceState
                nextFence = if isBol && isClosingFence fence line then Nothing else Just fence
            in  scanLines nextFence True cnt (line : acc) rest
        Nothing
            | isBol, Just fence <- parseOpeningFence line ->
                scanLines (Just fence) True cnt (line : acc) rest
            | isBol -> case rest of
                (delimLine : afterDelim)
                    | not (isBlockQuoteLine line)
                    , Just hdrCells <- parseTableRowCells line
                    , Just colAligns <- parseTableDelimiterRow delimLine
                    , length hdrCells == length colAligns ->
                        let (rowsOut, remaining) = consumeTableBodyRows (length colAligns) afterDelim
                            tbl :: GfmTableBlock
                            tbl = GfmTableBlock
                                { headerCells = hdrCells
                                , aligns      = colAligns
                                , bodyRows    = rowsOut
                                }
                            rendered :: [Text]
                            rendered = onTable tbl
                        in  scanLines Nothing True (cnt + 1) (reverse rendered <> acc) remaining
                _ ->
                    scanLines Nothing True cnt (line : acc) rest
            | otherwise ->
                scanLines Nothing True cnt (line : acc) rest

    consumeTableBodyRows :: Int -> [Text] -> ([[Text]], [Text])
    consumeTableBodyRows colCount = go []
      where
        go :: [[Text]] -> [Text] -> ([[Text]], [Text])
        go accRows [] = (reverse accRows, [])
        go accRows (l : ls)
            | Txt.null (Txt.strip l) || isJust (parseOpeningFence l) || isBlockQuoteLine l =
                (reverse accRows, l : ls)
            | Just cells <- parseTableRowCells l =
                go (normalizeCellCount colCount cells : accRows) ls
            | otherwise =
                (reverse accRows, l : ls)

isBlockQuoteLine :: Text -> Bool
isBlockQuoteLine line =
    let (sp, rest) = Txt.span (== ' ') line
    in  Txt.length sp <= 3 && ">" `Txt.isPrefixOf` rest

parseTableRowCells :: Text -> Maybe [Text]
parseTableRowCells rawLine =
    let stripped :: Text
        stripped = Txt.strip rawLine
    in  if Txt.null stripped || not (hasUnescapedPipe stripped)
            then Nothing
            else
                let withoutLead :: Text
                    withoutLead = fromMaybe stripped (Txt.stripPrefix "|" stripped)
                    withoutTrail :: Text
                    withoutTrail = stripUnescapedTrailingPipe withoutLead
                    rawCells :: [Text]
                    rawCells = splitUnescapedPipes withoutTrail
                in  if null rawCells
                        then Nothing
                        else Just (map Txt.strip rawCells)

hasUnescapedPipe :: Text -> Bool
hasUnescapedPipe txt = length (splitUnescapedPipes txt) > 1

stripUnescapedTrailingPipe :: Text -> Text
stripUnescapedTrailingPipe txt =
    case Txt.unsnoc txt of
        Just (initPart, '|') ->
            let trailingSlashes :: Int
                trailingSlashes = Txt.length (Txt.takeWhileEnd (== '\\') initPart)
            in  if even trailingSlashes then initPart else txt
        _ -> txt

-- | エスケープされた @\|@、インラインコードスパン (@`...`@、厳密バッククォート長一致・O(N))、
-- および @{親文字|ルビ}@ 記法内の @|@ を保護してパイプ分割する。
splitUnescapedPipes :: Text -> [Text]
splitUnescapedPipes inputTxt = go (countBacktickRuns inputTxt) False [] [] inputTxt
  where
    go :: BacktickRuns -> Bool -> [Text] -> [Text] -> Text -> [Text]
    go !_ _ curRev acc remTxt | Txt.null remTxt =
        reverse (Txt.concat (reverse curRev) : acc)
    go !runs escaped curRev acc remTxt = case Txt.uncons remTxt of
        Nothing -> reverse (Txt.concat (reverse curRev) : acc)
        Just (c, rs)
            | escaped ->
                let nextRuns :: BacktickRuns
                    nextRuns = if c == '`' then consumeEscapedBacktick remTxt runs else runs
                in  go nextRuns False (Txt.singleton c : curRev) acc rs
            | c == '\\' ->
                go runs True ("\\" : curRev) acc rs
            | c == '`' ->
                let (ticks, afterTicks) = Txt.span (== '`') remTxt
                    tLen :: Int
                    tLen = Txt.length ticks
                    runsAfterOpen :: BacktickRuns
                    runsAfterOpen = consumeBacktickRun tLen runs
                in  case matchExactBacktickSpan tLen runsAfterOpen afterTicks of
                        Just (codeBody, restAfter, nextRuns) ->
                            go nextRuns False ((ticks <> codeBody <> ticks) : curRev) acc restAfter
                        Nothing ->
                            go runsAfterOpen False (ticks : curRev) acc afterTicks
            | c == '{'
                , MatchFound (baseTxt, rubyTxt) restAfter <- matchBraceRubyAt remTxt ->
                    let consumed :: Text
                        consumed = "{" <> baseTxt <> "|" <> rubyTxt <> "}"
                        nextRuns :: BacktickRuns
                        nextRuns = decrementBacktickRuns consumed runs
                    in  go nextRuns False (consumed : curRev) acc restAfter
            | c == '|' ->
                go runs False [] (Txt.concat (reverse curRev) : acc) rs
            | otherwise ->
                let (plain, restAfter) = Txt.break (\ ch -> ch == '\\' || ch == '`' || ch == '{' || ch == '|') remTxt
                in  if Txt.null plain
                        then go runs False (Txt.singleton c : curRev) acc rs
                        else go runs False (plain : curRev) acc restAfter

parseTableDelimiterRow :: Text -> Maybe [ColumnAlign]
parseTableDelimiterRow line = do
    cells <- parseTableRowCells line
    if null cells
        then Nothing
        else traverse parseDelimiterCell cells
  where
    parseDelimiterCell :: Text -> Maybe ColumnAlign
    parseDelimiterCell raw =
        let s :: Text
            s = Txt.strip raw
            hasLeft :: Bool
            hasLeft = ":" `Txt.isPrefixOf` s
            afterLeft :: Text
            afterLeft = if hasLeft then Txt.drop 1 s else s
            hasRight :: Bool
            hasRight = ":" `Txt.isSuffixOf` afterLeft
            dashes :: Text
            dashes = if hasRight then Txt.dropEnd 1 afterLeft else afterLeft
        in  if not (Txt.null dashes) && Txt.all (== '-') dashes
                then Just $ case (hasLeft, hasRight) of
                    (True,  True)  -> AlignCenter
                    (True,  False) -> AlignLeft
                    (False, True)  -> AlignRight
                    (False, False) -> AlignNone
                else Nothing

-- | 1 行分のセル配列を指定列数へ過不足なく正規化する (不足分は空文字で補完、超過分は切り捨て)。
normalizeCellCount :: Int -> [Text] -> [Text]
normalizeCellCount n cells
    | len == n  = cells
    | len < n   = cells <> replicate (n - len) ""
    | otherwise = take n cells
  where
    len :: Int
    len = length cells

-- | ヘッダ・配置記号・データ行から東アジア表示幅で列揃え済みの GFM テーブル行一覧を生成する。
formatGfmTable :: [Text] -> [ColumnAlign] -> [[Text]] -> [Text]
formatGfmTable hdrCells colAligns rows =
    let colCount :: Int
        colCount = length colAligns

        measureRow :: [Text] -> [(Text, Int)]
        measureRow row =
            map (\ c -> let !w = eastAsianTextWidth c in (c, w)) (normalizeCellCount colCount row)

        measuredHeader :: [(Text, Int)]
        measuredHeader = measureRow hdrCells

        measuredBody :: [[(Text, Int)]]
        measuredBody = map measureRow rows

        initWidths :: [Int]
        initWidths = map minAlignWidth colAligns

        colWidths :: [Int]
        colWidths = foldl' updateWidths initWidths (measuredHeader : measuredBody)

        headerLine :: Text
        headerLine = formatRow colWidths colAligns measuredHeader

        delimLine :: Text
        delimLine =
            "| "
                <> Txt.intercalate " | " (zipWith formatDelimCell colWidths colAligns)
                <> " |"

        bodyLines :: [Text]
        bodyLines = map (formatRow colWidths colAligns) measuredBody
    in  headerLine : delimLine : bodyLines
  where
    minAlignWidth :: ColumnAlign -> Int
    minAlignWidth AlignCenter = 5
    minAlignWidth AlignLeft   = 4
    minAlignWidth AlignRight  = 4
    minAlignWidth AlignNone   = 3

    updateWidths :: [Int] -> [(Text, Int)] -> [Int]
    updateWidths []       _              = []
    updateWidths ws       []             = ws
    updateWidths (w : ws) ((_, cw) : cs) =
        let !m = max w cw
        in  m : updateWidths ws cs

    formatRow :: [Int] -> [ColumnAlign] -> [(Text, Int)] -> Text
    formatRow widths als cells =
        "| "
            <> Txt.intercalate " | " (zipWith3 padCell widths als cells)
            <> " |"

    padCell :: Int -> ColumnAlign -> (Text, Int) -> Text
    padCell targetW al (cell, w) =
        let pad :: Int
            pad = max 0 (targetW - w)
        in  case al of
                AlignRight -> Txt.replicate pad " " <> cell
                AlignCenter ->
                    let leftPad :: Int
                        leftPad = pad `div` 2
                        rightPad :: Int
                        rightPad = pad - leftPad
                    in  Txt.replicate leftPad " " <> cell <> Txt.replicate rightPad " "
                _ -> cell <> Txt.replicate pad " "

    formatDelimCell :: Int -> ColumnAlign -> Text
    formatDelimCell w AlignNone   = Txt.replicate (max 3 w) "-"
    formatDelimCell w AlignLeft   = ":" <> Txt.replicate (max 3 (w - 1)) "-"
    formatDelimCell w AlignRight  = Txt.replicate (max 3 (w - 1)) "-" <> ":"
    formatDelimCell w AlignCenter = ":" <> Txt.replicate (max 3 (w - 2)) "-" <> ":"

-- | GFM テーブルセル用に改行を空白化し、@|@ 直前のバックスラッシュ列を含め安全にエスケープする。
-- @k@ 個の @\@ に続く @|@ を @(2*k + 1)@ 個の @\@ + @|@ へ変換することで、
-- 元の @a\|b@ が @a\\|b@ となって列分裂する不具合を防ぎ、'unescapeTableCell' との無損失往復を保証する。
escapeTableCell :: Text -> Text
escapeTableCell = go [] . Txt.replace "\n" " " . Txt.strip
  where
    go :: [Text] -> Text -> Text
    go acc remTxt
        | Txt.null remTxt = Txt.concat (reverse acc)
        | otherwise =
            let (plain, rest) = Txt.break (\ c -> c == '\\' || c == '|') remTxt
            in  case Txt.uncons rest of
                    Nothing -> Txt.concat (reverse (plain : acc))
                    Just ('|', afterPipe) ->
                        go ("\\|" : plain : acc) afterPipe
                    Just ('\\', _) ->
                        let (slashes, afterSlashes) = Txt.span (== '\\') rest
                            k :: Int
                            k = Txt.length slashes
                        in  case Txt.uncons afterSlashes of
                                Just ('|', afterPipe) ->
                                    go (Txt.replicate (2 * k + 1) "\\" <> "|" : plain : acc) afterPipe
                                _ ->
                                    go (slashes : plain : acc) afterSlashes
                    Just (other, afterOther) ->
                        go (Txt.singleton other : plain : acc) afterOther

-- | 'escapeTableCell' および手書き GFM の @\|@ エスケープを復元する。
unescapeTableCell :: Text -> Text
unescapeTableCell = go [] . Txt.strip
  where
    go :: [Text] -> Text -> Text
    go acc remTxt
        | Txt.null remTxt = Txt.concat (reverse acc)
        | otherwise =
            let (plain, rest) = Txt.break (== '\\') remTxt
            in  if Txt.null rest
                    then Txt.concat (reverse (plain : acc))
                    else
                        let (slashes, afterSlashes) = Txt.span (== '\\') rest
                            n :: Int
                            n = Txt.length slashes
                        in  case Txt.uncons afterSlashes of
                                Just ('|', afterPipe) | odd n ->
                                    go (Txt.replicate (n `div` 2) "\\" <> "|" : plain : acc) afterPipe
                                _ ->
                                    go (slashes : plain : acc) afterSlashes
