{-# LANGUAGE BangPatterns          #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | GFM Markdown テーブルの列揃え整形（全角・半角の表示幅考慮）および
-- CSV / TSV ⇔ Markdown テーブル相互変換を提供する同梱拡張。
module TamaTsuzura.Extensions.MarkdownTableTools
    ( markdownTableToolsExtension
    , TableDelimiter(..)
    , eastAsianTextWidth
    , alignMarkdownTablesBody
    , alignMarkdownTablesCounted
    , csvTsvToMarkdownTable
    , markdownTableToCsvTsv
    ) where

import qualified Data.Char                       as Char
import           Data.List.NonEmpty              (NonEmpty(..))
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe, isJust)
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           TamaTsuzura.Common.Document     (DocumentBody(..))
import           TamaTsuzura.Common.Ruby         (MatchOutcome(..), matchBraceRubyAt)
import           TamaTsuzura.Common.ToText       (ToText(..))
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
    , LocalizedText
    , defaultExtensionCommand
    , defaultExtensionResult
    , defaultExtensionVersion
    , jaEnText
    , mkSelectParam
    , withExecutionProfile
    )
import           TamaTsuzura.Extensions.Internal
    ( BacktickRuns
    , FenceState
    , consumeBacktickRun
    , consumeEscapedBacktick
    , countBacktickRuns
    , decrementBacktickRuns
    , formatCountEn
    , isClosingFence
    , joinLinesPreservingEnd
    , matchExactBacktickSpan
    , normalizeLineEndings
    , parseOpeningFence
    , splitLeadingFrontmatter
    , splitLinesPreservingEnd
    , transformSelectionEitherWithContext
    , transformSelectionWithContext
    )

-- | CSV / TSV 変換時の区切り方式。
data TableDelimiter
    = DelimAuto
      -- ^ タブ出現有無で TSV / CSV を自動判別
    | DelimCsv
      -- ^ カンマ区切り (RFC 4180 準拠引用符対応)
    | DelimTsv
      -- ^ タブ区切り
    deriving (Eq, Show)

data ColumnAlign
    = AlignNone
    | AlignLeft
    | AlignCenter
    | AlignRight
    deriving (Eq, Show)

-- | GFM テーブル列揃え整形と CSV / TSV 相互変換を提供する同梱拡張 (オプトイン既定無効)。
markdownTableToolsExtension :: Extension
markdownTableToolsExtension = Extension
    { metadata = ExtensionMetadata
        { extensionId    = ExtensionId "markdown-table-tools"
        , name           = jaEnText "Markdown テーブルツール" "Markdown Table Tools"
        , description    = jaEnText
            "全角幅を考慮した GFM テーブル列揃え整形と、CSV / TSV ⇔ Markdown テーブル相互変換を行います。"
            "Aligns GFM tables with East Asian character width support and converts between CSV/TSV and Markdown tables."
        , version        = defaultExtensionVersion
        , category       = CategoryMarkdown
        , defaultEnabled = False
        }
    , commands =
        withExecutionProfile (TransformCommand True)
            (defaultExtensionCommand
                (CommandId "align-tables")
                (jaEnText "GFM テーブルを列揃え整形" "Align GFM tables")
                (jaEnText
                    "全角文字を幅 2・半角文字を幅 1 として各列の幅を揃え、配置記号（:--- 等）を保ったまま整形します。"
                    "Aligns GFM Markdown table columns accounting for fullwidth/CJK character widths.")
                MarkdownOnly
                []
                (\ ctx ->
                    let (nextBody, nextSel, tableCount) =
                            transformSelectionWithContext
                                ctx.selection
                                True
                                alignMarkdownTablesWithCtx
                                ctx.body
                        summaryTxt :: LocalizedText
                        summaryTxt
                            | tableCount > 0 = jaEnText
                                ("GFM テーブルを列揃え整形しました（" <> Txt.pack (show tableCount) <> " 個のテーブル）。")
                                ("Aligned GFM tables (" <> formatCountEn tableCount "table" "tables" <> ").")
                            | otherwise = jaEnText
                                "整形対象の GFM テーブルは見つかりませんでした。"
                                "No GFM tables found to align."
                    in  Right (defaultExtensionResult nextBody)
                            { summary       = Just summaryTxt
                            , nextSelection = nextSel
                            }))
        :| [ defaultExtensionCommand
                (CommandId "csv-tsv-to-table")
                (jaEnText "CSV / TSV → Markdown テーブル" "CSV / TSV -> Markdown table")
                (jaEnText
                    "選択範囲または本文全体の CSV / TSV を列揃え済み GFM テーブルへ変換します。"
                    "Converts CSV or TSV in the selection or document into an aligned GFM table.")
                MarkdownOnly
                [ mkSelectParam
                    "delimiter"
                    (jaEnText "区切り形式" "Input delimiter")
                    "auto"
                    ( ExtensionParamOption "auto" (jaEnText "自動判別（タブがあれば TSV）" "Auto-detect (TSV if tabs present)")
                    :| [ ExtensionParamOption "csv" (jaEnText "CSV（カンマ区切り）" "CSV (comma-separated)")
                       , ExtensionParamOption "tsv" (jaEnText "TSV（タブ区切り）" "TSV (tab-separated)")
                       ]
                    )
                ]
                (\ ctx ->
                    let delim :: TableDelimiter
                        delim = case Map.lookup "delimiter" ctx.params of
                            Just "csv" -> DelimCsv
                            Just "tsv" -> DelimTsv
                            _          -> DelimAuto
                    in  case transformSelectionEitherWithContext ctx.selection False (\ _ _ _ -> csvTsvToMarkdownTable delim) ctx.body of
                            Left err -> Left err
                            Right (nextBody, nextSel) ->
                                Right (defaultExtensionResult nextBody)
                                    { summary       = Just (jaEnText "CSV / TSV を Markdown テーブルへ変換しました。" "Converted CSV / TSV to Markdown table.")
                                    , nextSelection = nextSel
                                    })
           , defaultExtensionCommand
                (CommandId "table-to-csv-tsv")
                (jaEnText "Markdown テーブル → CSV / TSV" "Markdown table -> CSV / TSV")
                (jaEnText
                    "選択範囲または本文内の GFM テーブルを CSV または TSV 形式へ変換します。"
                    "Converts GFM tables in the selection or document into CSV or TSV.")
                MarkdownOnly
                [ mkSelectParam
                    "delimiter"
                    (jaEnText "出力形式" "Output format")
                    "csv"
                    ( ExtensionParamOption "csv" (jaEnText "CSV（カンマ区切り）" "CSV (comma-separated)")
                    :| [ ExtensionParamOption "tsv" (jaEnText "TSV（タブ区切り）" "TSV (tab-separated)") ]
                    )
                ]
                (\ ctx ->
                    let delim :: TableDelimiter
                        delim = if Map.lookup "delimiter" ctx.params == Just "tsv" then DelimTsv else DelimCsv
                    in  case transformSelectionEitherWithContext ctx.selection True (markdownTableToCsvTsvWithCtx delim) ctx.body of
                            Left err -> Left err
                            Right (nextBody, nextSel) ->
                                let summaryTxt :: LocalizedText
                                    summaryTxt
                                        | delim == DelimTsv = jaEnText
                                            "Markdown テーブルを TSV へ変換しました。"
                                            "Converted Markdown table to TSV."
                                        | otherwise = jaEnText
                                            "Markdown テーブルを CSV へ変換しました。"
                                            "Converted Markdown table to CSV."
                                in  Right (defaultExtensionResult nextBody)
                                        { summary       = Just summaryTxt
                                        , nextSelection = nextSel
                                        })
           ]
    }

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

-- | 文書内のすべての GFM テーブルを全角幅考慮で列揃え整形する (コードブロック・Frontmatter は保護)。
alignMarkdownTablesBody :: DocumentBody -> DocumentBody
alignMarkdownTablesBody = fst . alignMarkdownTablesCounted True

-- | 文書内の GFM テーブルを列揃え整形し、整形したテーブル個数を返す。
alignMarkdownTablesCounted :: Bool -> DocumentBody -> (DocumentBody, Int)
alignMarkdownTablesCounted = alignMarkdownTablesWithCtx Nothing True

alignMarkdownTablesWithCtx ::
       Maybe FenceState
    -> Bool
    -> Bool
    -> DocumentBody
    -> (DocumentBody, Int)
alignMarkdownTablesWithCtx initFence startsAtBol allowFm body =
    let (rawLines, hadTrailing) = splitLinesPreservingEnd (toText body)
        (outLines, cnt) =
            if allowFm
                then case splitLeadingFrontmatter rawLines of
                    Just (fmLines, restLines) ->
                        let (nextRest, c) = alignLines initFence startsAtBol 0 [] restLines
                        in  (fmLines <> nextRest, c)
                    Nothing -> alignLines initFence startsAtBol 0 [] rawLines
                else alignLines initFence startsAtBol 0 [] rawLines
    in  (DocumentBody (joinLinesPreservingEnd outLines hadTrailing), cnt)
  where
    alignLines :: Maybe FenceState -> Bool -> Int -> [Text] -> [Text] -> ([Text], Int)
    alignLines _      _     !cnt acc [] = (reverse acc, cnt)
    alignLines mFence isBol !cnt acc (line : rest) = case mFence of
        Just fence ->
            let nextFence :: Maybe FenceState
                nextFence = if isBol && isClosingFence fence line then Nothing else Just fence
            in  alignLines nextFence True cnt (line : acc) rest
        Nothing
            | isBol, Just fence <- parseOpeningFence line ->
                alignLines (Just fence) True cnt (line : acc) rest
            | isBol -> case rest of
                (delimLine : afterDelim)
                    | not (isBlockQuoteLine line)
                    , Just headerCells <- parseTableRowCells line
                    , Just aligns <- parseTableDelimiterRow delimLine
                    , length headerCells == length aligns ->
                        let (bodyRows, remaining) = consumeTableBodyRows (length aligns) afterDelim
                            formatted :: [Text]
                            formatted = formatGfmTable headerCells aligns bodyRows
                        in  alignLines Nothing True (cnt + 1) (reverse formatted <> acc) remaining
                _ ->
                    alignLines Nothing True cnt (line : acc) rest
            | otherwise ->
                alignLines Nothing True cnt (line : acc) rest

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

-- | CSV または TSV テキストを列揃え済みの GFM テーブルへ変換する。
csvTsvToMarkdownTable :: TableDelimiter -> DocumentBody -> Either ExtensionError DocumentBody
csvTsvToMarkdownTable delim body =
    let normalized :: Text
        normalized = normalizeLineEndings (toText body)
        hadTrailing :: Bool
        hadTrailing = "\n" `Txt.isSuffixOf` normalized
        (rawLines, _) = splitLinesPreservingEnd normalized
        nonEmptyLines :: [Text]
        nonEmptyLines = filter (not . Txt.null . Txt.strip) rawLines
        noRowsErr :: ExtensionError
        noRowsErr = ExtensionExecutionError ExtErrNoTargetFound
            (jaEnText "変換対象の CSV / TSV 行がありません。" "No CSV / TSV rows found to convert.")
    in  if null nonEmptyLines
            then Left noRowsErr
            else do
                let useTsv :: Bool
                    useTsv = case delim of
                        DelimTsv  -> True
                        DelimCsv  -> False
                        DelimAuto -> any (Txt.any (== '\t')) nonEmptyLines

                parsedRows <-
                    if useTsv
                        then Right (map parseTsvRow nonEmptyLines)
                        else parseCsvRecords normalized

                let escapedRows :: [[Text]]
                    escapedRows = map (map escapeTableCell) parsedRows

                    colCount :: Int
                    colCount = foldl' (\ acc r -> max acc (length r)) 1 escapedRows
                case escapedRows of
                    [] -> Left noRowsErr
                    (hdr : bodyRs) ->
                        let normHdr :: [Text]
                            normHdr = normalizeCellCount colCount hdr
                            normBody :: [[Text]]
                            normBody = map (normalizeCellCount colCount) bodyRs
                            aligns :: [ColumnAlign]
                            aligns = replicate colCount AlignNone
                            formatted :: [Text]
                            formatted = formatGfmTable normHdr aligns normBody
                        in  Right (DocumentBody (joinLinesPreservingEnd formatted hadTrailing))

-- | 本文内の GFM テーブルを CSV または TSV 形式へ変換する。
-- テーブル以外の行（YAML Frontmatter・コードブロック含む）はそのまま保持しつつ、検出された GFM テーブル群を置換する。
markdownTableToCsvTsv :: TableDelimiter -> DocumentBody -> Either ExtensionError DocumentBody
markdownTableToCsvTsv delim = markdownTableToCsvTsvWithCtx delim Nothing True True

markdownTableToCsvTsvWithCtx ::
       TableDelimiter
    -> Maybe FenceState
    -> Bool
    -> Bool
    -> DocumentBody
    -> Either ExtensionError DocumentBody
markdownTableToCsvTsvWithCtx delim initFence startsAtBol allowFm body =
    let (rawLines, hadTrailing) = splitLinesPreservingEnd (toText body)
        (outLines, convertedCount) =
            if allowFm
                then case splitLeadingFrontmatter rawLines of
                    Just (fmLines, restLines) ->
                        let (nextRest, c) = convertLines initFence startsAtBol 0 [] restLines
                        in  (fmLines <> nextRest, c)
                    Nothing -> convertLines initFence startsAtBol 0 [] rawLines
                else convertLines initFence startsAtBol 0 [] rawLines
    in  if convertedCount == 0
            then Left
                (ExtensionExecutionError ExtErrNoTargetFound
                    (jaEnText "変換対象の Markdown テーブルが見つかりませんでした。" "No Markdown tables found to convert."))
            else Right (DocumentBody (joinLinesPreservingEnd outLines hadTrailing))
  where
    convertLines :: Maybe FenceState -> Bool -> Int -> [Text] -> [Text] -> ([Text], Int)
    convertLines _      _     !cnt acc [] = (reverse acc, cnt)
    convertLines mFence isBol !cnt acc (line : rest) = case mFence of
        Just fence ->
            let nextFence :: Maybe FenceState
                nextFence = if isBol && isClosingFence fence line then Nothing else Just fence
            in  convertLines nextFence True cnt (line : acc) rest
        Nothing
            | isBol, Just fence <- parseOpeningFence line ->
                convertLines (Just fence) True cnt (line : acc) rest
            | isBol -> case rest of
                (delimLine : afterDelim)
                    | not (isBlockQuoteLine line)
                    , Just headerCells <- parseTableRowCells line
                    , Just aligns <- parseTableDelimiterRow delimLine
                    , length headerCells == length aligns ->
                        let (bodyRows, remaining) = consumeBody (length aligns) afterDelim
                            allRows :: [[Text]]
                            allRows = map (map unescapeTableCell) (headerCells : bodyRows)
                            rendered :: [Text]
                            rendered = map renderDelimRow allRows
                        in  convertLines Nothing True (cnt + 1) (reverse rendered <> acc) remaining
                _ ->
                    convertLines Nothing True cnt (line : acc) rest
            | otherwise ->
                convertLines Nothing True cnt (line : acc) rest

    consumeBody :: Int -> [Text] -> ([[Text]], [Text])
    consumeBody colCount = go []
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

    renderDelimRow :: [Text] -> Text
    renderDelimRow cells = case delim of
        DelimTsv -> Txt.intercalate "\t" (map sanitizeTsvCell cells)
        _        -> Txt.intercalate "," (map formatCsvCell cells)

    sanitizeTsvCell :: Text -> Text
    sanitizeTsvCell = Txt.replace "\t" " " . Txt.replace "\n" " " . Txt.replace "\r" ""

    formatCsvCell :: Text -> Text
    formatCsvCell cell
        | Txt.any (\ c -> c == ',' || c == '"' || c == '\n' || c == '\r') cell =
            "\"" <> Txt.replace "\"" "\"\"" cell <> "\""
        | otherwise = cell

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

normalizeCellCount :: Int -> [Text] -> [Text]
normalizeCellCount n cells
    | len == n  = cells
    | len < n   = cells <> replicate (n - len) ""
    | otherwise = take n cells
  where
    len :: Int
    len = length cells

formatGfmTable :: [Text] -> [ColumnAlign] -> [[Text]] -> [Text]
formatGfmTable headerCells aligns bodyRows =
    let colCount :: Int
        colCount = length aligns

        measureRow :: [Text] -> [(Text, Int)]
        measureRow row =
            map (\ c -> let !w = eastAsianTextWidth c in (c, w)) (normalizeCellCount colCount row)

        measuredHeader :: [(Text, Int)]
        measuredHeader = measureRow headerCells

        measuredBody :: [[(Text, Int)]]
        measuredBody = map measureRow bodyRows

        initWidths :: [Int]
        initWidths = map minAlignWidth aligns

        colWidths :: [Int]
        colWidths = foldl' updateWidths initWidths (measuredHeader : measuredBody)

        headerLine :: Text
        headerLine = formatRow colWidths aligns measuredHeader

        delimLine :: Text
        delimLine =
            "| "
                <> Txt.intercalate " | " (zipWith formatDelimCell colWidths aligns)
                <> " |"

        bodyLines :: [Text]
        bodyLines = map (formatRow colWidths aligns) measuredBody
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

parseTsvRow :: Text -> [Text]
parseTsvRow = map Txt.strip . Txt.splitOn "\t"

-- | RFC 4180 準拠の CSV レコードパーサ (引用符内カンマ・引用符内改行・エスケープ済み @""@ に対応)。
-- 閉じ引用符直後の不正な余剰文字や未閉鎖引用符を検出し、後続行の黙殺を防ぐ。
parseCsvRecords :: Text -> Either ExtensionError [[Text]]
parseCsvRecords raw = do
    rows <- goRows [] (normalizeLineEndings raw)
    Right (filter (not . all (Txt.null . Txt.strip)) rows)
  where
    goRows :: [[Text]] -> Text -> Either ExtensionError [[Text]]
    goRows acc remTxt
        | Txt.null remTxt = Right (reverse acc)
        | otherwise = do
            (row, afterRow) <- parseRow [] remTxt
            goRows (row : acc) afterRow

    parseRow :: [Text] -> Text -> Either ExtensionError ([Text], Text)
    parseRow fields remTxt = do
        (field, afterField) <- parseField remTxt
        case Txt.uncons afterField of
            Nothing           -> Right (reverse (field : fields), "")
            Just (',', rest)  -> parseRow (field : fields) rest
            Just ('\n', rest) -> Right (reverse (field : fields), rest)
            Just _            ->
                Left (ExtensionExecutionError ExtErrInvalidInput
                    (jaEnText "CSV の引用符の閉じ位置が不正です。" "Invalid closing quote position in CSV."))

    parseField :: Text -> Either ExtensionError (Text, Text)
    parseField remTxt = case Txt.uncons remTxt of
        Just ('"', afterOpen) -> parseQuoted [] afterOpen
        _ ->
            let (val, rest) = Txt.break (\ c -> c == ',' || c == '\n') remTxt
            in  Right (Txt.strip val, rest)

    parseQuoted :: [Char] -> Text -> Either ExtensionError (Text, Text)
    parseQuoted acc remTxt = case Txt.uncons remTxt of
        Nothing ->
            Left (ExtensionExecutionError ExtErrInvalidInput
                (jaEnText "CSV の引用符が閉じられていません。" "Unclosed quote in CSV."))
        Just ('"', rest) -> case Txt.uncons rest of
            Just ('"', afterEsc) -> parseQuoted ('"' : acc) afterEsc
            _ ->
                let (_, afterSpaces) = Txt.span (\ c -> c == ' ' || c == '\t') rest
                in  Right (Txt.pack (reverse acc), afterSpaces)
        Just (c, rest) -> parseQuoted (c : acc) rest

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
