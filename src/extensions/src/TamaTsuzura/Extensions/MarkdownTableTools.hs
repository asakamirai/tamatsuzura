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

import           Data.List.NonEmpty                               (NonEmpty(..))
import qualified Data.Map.Strict                                  as Map
import           Data.Text                                        (Text)
import qualified Data.Text                                        as Txt
import           TamaTsuzura.Common.Document                      (DocumentBody(..))
import           TamaTsuzura.Common.ToText                        (ToText(..))
import           TamaTsuzura.Common.Util                          (showInt)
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
    ( FenceState
    , formatCountEn
    , joinLinesPreservingEnd
    , normalizeLineEndings
    , splitLinesPreservingEnd
    , transformSelectionEitherWithContext
    , transformSelectionWithContext
    )
import           TamaTsuzura.Extensions.MarkdownTableTools.GfmTable
    ( ColumnAlign(..)
    , GfmTableBlock(..)
    , eastAsianTextWidth
    , escapeTableCell
    , formatGfmTable
    , normalizeCellCount
    , transformGfmTablesInBody
    , unescapeTableCell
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
                                ("GFM テーブルを列揃え整形しました（" <> showInt tableCount <> " 個のテーブル）。")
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
alignMarkdownTablesWithCtx initFence startsAtBol allowFm =
    transformGfmTablesInBody initFence startsAtBol allowFm
        (\ tbl -> formatGfmTable tbl.headerCells tbl.aligns tbl.bodyRows)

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
                            colAligns :: [ColumnAlign]
                            colAligns = replicate colCount AlignNone
                            formatted :: [Text]
                            formatted = formatGfmTable normHdr colAligns normBody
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
    let (nextBody, convertedCount) =
            transformGfmTablesInBody initFence startsAtBol allowFm renderTableAsDelim body
    in  if convertedCount == 0
            then Left
                (ExtensionExecutionError ExtErrNoTargetFound
                    (jaEnText "変換対象の Markdown テーブルが見つかりませんでした。" "No Markdown tables found to convert."))
            else Right nextBody
  where
    renderTableAsDelim :: GfmTableBlock -> [Text]
    renderTableAsDelim tbl =
        let allRows :: [[Text]]
            allRows = map (map unescapeTableCell) (tbl.headerCells : tbl.bodyRows)
        in  map renderDelimRow allRows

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
