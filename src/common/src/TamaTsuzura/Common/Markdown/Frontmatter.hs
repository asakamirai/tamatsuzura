{-# LANGUAGE OverloadedStrings #-}

-- | YAML Frontmatter の境界分離および YAML 1.2 準拠スカラー／シーケンス解析・書き出しの共通基盤モジュール。
-- @common@ / @extensions@ / @client@ 間で重複していた Frontmatter 判定・YAML エスケープ・
-- クォート対応コメント除去・スカラー解析を単一仕様へ統合する。
module TamaTsuzura.Common.Markdown.Frontmatter
    ( -- * Frontmatter ブロック境界分離
      splitLeadingFrontmatter
    , splitYamlFrontmatterText
      -- * YAML 行・構造ヘルパ
    , isYamlBlankOrComment
    , isYamlIndentedLine
    , splitYamlKeyValueLine
    , spanYamlBlockContinuation
    , collectYamlBlockSequence
      -- * YAML スカラー・シーケンス解析および書き出し
    , stripYamlTrailingComment
    , splitYamlFlowCommas
    , parseYamlScalar
    , parseYamlDoubleQuoted
    , parseYamlSingleQuoted
    , parseYamlInlineSequence
    , renderYamlDoubleQuoted
    ) where

import qualified Data.Char                         as Char
import           Data.Maybe                        (fromMaybe, isNothing)
import           Data.Text                         (Text)
import qualified Data.Text                         as Txt
import           Numeric                           (readHex, showHex)
import           TamaTsuzura.Common.Markdown.Syntax
    ( hasLeadingHorizontalSpace
    , parseOpeningFence
    )

-- | 先頭の YAML Frontmatter（@---@ で始まり、有効な YAML 行のみを含み @---@ または @...@ で閉じるブロック）を分離する。
-- 水平区切り線や未閉鎖ブロック、フェンスドコードブロックを含む非 Frontmatter 領域は誤認識せず 'Nothing' を返す。
splitLeadingFrontmatter :: [Text] -> Maybe ([Text], [Text])
splitLeadingFrontmatter (firstLine : rest)
    | Txt.stripEnd firstLine == "---" =
        case break isFrontmatterClose rest of
            (fmBody, closeLine : afterFm)
                | not (null fmBody)
                    && any hasYamlKeyValue fmBody
                    && all isYamlFrontmatterLine fmBody ->
                        Just (firstLine : fmBody <> [closeLine], afterFm)
            _ -> Nothing
  where
    isFrontmatterClose :: Text -> Bool
    isFrontmatterClose l =
        let s :: Text
            s = Txt.stripEnd l
        in  s == "---" || s == "..."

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
splitLeadingFrontmatter _ = Nothing

-- | テキスト先頭の YAML Frontmatter ブロック (@---\\n...\\n---@ / CRLF 対応・BOM 透過) と残りの本文へ分離する。
-- ヘッダ直後の空行 1 行を対称に 1 行だけ除去するため、空行始まり本文や空本文を含めてバイト完全一致で往復できる。
-- 閉じ区切り @---@ が見つからない場合は 'Nothing' を返す。
splitYamlFrontmatterText :: Text -> Maybe (Text, Text)
splitYamlFrontmatterText rawInput =
    let withoutBom :: Text
        withoutBom = fromMaybe rawInput (Txt.stripPrefix "\xFEFF" rawInput)
    in  case stripOpeningDelimiter withoutBom of
            Nothing        -> Nothing
            Just afterOpen -> findClosingDelimiter [] afterOpen
  where
    stripOpeningDelimiter :: Text -> Maybe Text
    stripOpeningDelimiter txt =
        case Txt.stripPrefix "---\r\n" txt of
            Just rest -> Just rest
            Nothing   -> Txt.stripPrefix "---\n" txt

    stripSingleLeadingBlankLine :: Text -> Text
    stripSingleLeadingBlankLine txt =
        case Txt.stripPrefix "\r\n" txt of
            Just rest -> rest
            Nothing   -> fromMaybe txt (Txt.stripPrefix "\n" txt)

    findClosingDelimiter :: [Text] -> Text -> Maybe (Text, Text)
    findClosingDelimiter accRev remaining
        | Txt.null remaining = Nothing
        | otherwise =
            let (rawLine, afterLine) = Txt.breakOn "\n" remaining
                cleanLine :: Text
                cleanLine = fromMaybe rawLine (Txt.stripSuffix "\r" rawLine)

                restAfterNl :: Text
                restAfterNl = fromMaybe "" (Txt.stripPrefix "\n" afterLine)
            in  if cleanLine == "---"
                    then Just (Txt.intercalate "\n" (reverse accRev), stripSingleLeadingBlankLine restAfterNl)
                    else if Txt.null afterLine
                        then Nothing
                        else findClosingDelimiter (cleanLine : accRev) restAfterNl

-- | 行が空行または YAML コメント行 (@#@ 開始) かを判定する。
isYamlBlankOrComment :: Text -> Bool
isYamlBlankOrComment ln =
    let s :: Text
        s = Txt.strip ln
    in  Txt.null s || Txt.isPrefixOf "#" s

-- | 行先頭が半角スペースまたはタブでインデントされているかを判定する。
isYamlIndentedLine :: Text -> Bool
isYamlIndentedLine ln = case Txt.uncons ln of
    Just (' ', _)  -> True
    Just ('\t', _) -> True
    _              -> False

-- | トップレベル YAML マッピング行 (@key: value@) をキー名とコロン以降へ厳密に分割する。
-- キー文字は ASCII 英数字および @_@ / @-@ / @.@ に限定し、コロン直後は終端または空白のみ許可する。
splitYamlKeyValueLine :: Text -> Maybe (Text, Text)
splitYamlKeyValueLine ln =
    let (kPart, restPart) = Txt.breakOn ":" ln
        trimmedKey :: Text
        trimmedKey = Txt.strip kPart
    in  case Txt.stripPrefix ":" restPart of
            Nothing -> Nothing
            Just afterColon
                | Txt.null trimmedKey -> Nothing
                | not (Txt.all isValidKeyChar trimmedKey) -> Nothing
                | not (Txt.null afterColon) && not (isAfterColonSpace afterColon) -> Nothing
                | otherwise -> Just (trimmedKey, afterColon)
  where
    isValidKeyChar :: Char -> Bool
    isValidKeyChar ch =
        (Char.isAscii ch && Char.isAlphaNum ch) || ch == '_' || ch == '-' || ch == '.'

    isAfterColonSpace :: Text -> Bool
    isAfterColonSpace txt = case Txt.uncons txt of
        Just (' ', _)  -> True
        Just ('\t', _) -> True
        _              -> False

-- | マッピング行に後続するインデント継続行・空行・コメント行をまとめて @(継続行群, 残余行群)@ へ分離する。
spanYamlBlockContinuation :: [Text] -> ([Text], [Text])
spanYamlBlockContinuation = span (\ l -> isYamlIndentedLine l || isYamlBlankOrComment l)

-- | YAML ブロックシーケンス (@- item@ 形式) の要素一覧と後続行を収集する。
collectYamlBlockSequence :: [Text] -> ([Text], [Text])
collectYamlBlockSequence = go []
  where
    go :: [Text] -> [Text] -> ([Text], [Text])
    go acc [] = (reverse acc, [])
    go acc (l : lsRest)
        | isYamlBlankOrComment l = go acc lsRest
        | otherwise =
            let stripped :: Text
                stripped = Txt.dropWhile (\ c -> c == ' ' || c == '\t') l
            in  case Txt.stripPrefix "- " stripped of
                    Just itemRaw ->
                        case parseYamlScalar (Txt.strip itemRaw) of
                            Just (Just itemTxt) -> go (itemTxt : acc) lsRest
                            _                   -> go acc lsRest
                    Nothing
                        | stripped == "-"      -> go acc lsRest
                        | isYamlIndentedLine l -> go acc lsRest
                        | otherwise            -> (reverse acc, l : lsRest)

-- | 単一引用符・二重引用符の外側にある末尾 YAML コメント (@ #@ / @\t#@) を除去し前後空白を整える。
stripYamlTrailingComment :: Text -> Text
stripYamlTrailingComment input =
    Txt.strip (go False False False True [] (Txt.unpack input))
  where
    go :: Bool -> Bool -> Bool -> Bool -> [Char] -> [Char] -> Text
    go _ _ _ _ acc [] = Txt.pack (reverse acc)
    go inDbl inSgl escaped prevSpace acc (c : cs)
        | inDbl && escaped = go True False False False (c : acc) cs
        | inDbl && c == '\\' = go True False True False (c : acc) cs
        | inDbl && c == '"' = go False False False False (c : acc) cs
        | inSgl && c == '\'' = case cs of
            ('\'' : cs') -> go False True False False ('\'' : '\'' : acc) cs'
            _            -> go False False False False (c : acc) cs
        | not inDbl && not inSgl && c == '#' && prevSpace =
            Txt.pack (reverse acc)
        | not inDbl && not inSgl && c == '"' = go True False False False (c : acc) cs
        | not inDbl && not inSgl && c == '\'' = go False True False False (c : acc) cs
        | otherwise = go inDbl inSgl False (c == ' ' || c == '\t') (c : acc) cs

-- | YAML フローシーケンス (@[a, "b, c", 'd']@ の内側) を引用符を考慮してカンマ分割する。
splitYamlFlowCommas :: Text -> [Text]
splitYamlFlowCommas input = go False False False [] [] (Txt.unpack input)
  where
    go :: Bool -> Bool -> Bool -> [Char] -> [Text] -> [Char] -> [Text]
    go _ _ _ cur acc [] =
        reverse (Txt.pack (reverse cur) : acc)
    go inDbl inSgl escaped cur acc (c : cs)
        | inDbl && escaped = go True False False (c : cur) acc cs
        | inDbl && c == '\\' = go True False True (c : cur) acc cs
        | inDbl && c == '"' = go False False False (c : cur) acc cs
        | inSgl && c == '\'' = case cs of
            ('\'' : cs') -> go False True False ('\'' : '\'' : cur) acc cs'
            _            -> go False False False (c : cur) acc cs
        | not inDbl && not inSgl && c == '"' = go True False False (c : cur) acc cs
        | not inDbl && not inSgl && c == '\'' = go False True False (c : cur) acc cs
        | not inDbl && not inSgl && c == ',' =
            go False False False [] (Txt.pack (reverse cur) : acc) cs
        | otherwise = go inDbl inSgl False (c : cur) acc cs

-- | YAML 1.2 スカラー値を解析する。
-- 空・@null@・@~@ は @Just Nothing@、有効文字列は @Just (Just txt)@、不正な引用符は @Nothing@ を返す。
parseYamlScalar :: Text -> Maybe (Maybe Text)
parseYamlScalar raw =
    let trimmed :: Text
        trimmed = Txt.strip raw
    in  if Txt.null trimmed
            then Just Nothing
            else case Txt.uncons trimmed of
                Just ('"', rest)  -> Just <$> parseYamlDoubleQuoted rest
                Just ('\'', rest) -> Just <$> parseYamlSingleQuoted rest
                _ ->
                    let plain :: Text
                        plain = stripUnquotedComment trimmed
                    in  if Txt.null plain || Txt.toLower plain == "null" || plain == "~"
                            then Just Nothing
                            else Just (Just plain)
  where
    stripUnquotedComment :: Text -> Text
    stripUnquotedComment txt =
        let (beforeHash, _) = Txt.breakOn " #" txt
            (beforeTabHash, _) = Txt.breakOn "\t#" beforeHash
        in  Txt.strip beforeTabHash

-- | 先頭の @'@ を消費した残余文字列から YAML 単一引用符スカラーを解析する。
parseYamlSingleQuoted :: Text -> Maybe Text
parseYamlSingleQuoted input = go [] (Txt.unpack input)
  where
    go :: [Char] -> [Char] -> Maybe Text
    go _ [] = Nothing
    go acc ('\'' : '\'' : cs) = go ('\'' : acc) cs
    go acc ('\'' : cs) =
        let tailTrim :: Text
            tailTrim = Txt.strip (Txt.pack cs)
        in  if Txt.null tailTrim || Txt.isPrefixOf "#" tailTrim
                then Just (Txt.pack (reverse acc))
                else Nothing
    go acc (c : cs) = go (c : acc) cs

-- | 先頭の @"@ を消費した残余文字列から YAML 1.2 二重引用符スカラーを解析する。
-- @\\xHH@ / @\\uHHHH@ / @\\UHHHHHHHH@ を含む標準エスケープシーケンスとサロゲートコードポイント拒否に対応する。
parseYamlDoubleQuoted :: Text -> Maybe Text
parseYamlDoubleQuoted input = go [] (Txt.unpack input)
  where
    go :: [Char] -> [Char] -> Maybe Text
    go _ [] = Nothing
    go acc ('"' : cs) =
        let tailTrim :: Text
            tailTrim = Txt.strip (Txt.pack cs)
        in  if Txt.null tailTrim || Txt.isPrefixOf "#" tailTrim
                then Just (Txt.pack (reverse acc))
                else Nothing
    go acc ('\\' : c : cs) = case c of
        '\\' -> go ('\\' : acc) cs
        '"'  -> go ('"' : acc) cs
        '/'  -> go ('/' : acc) cs
        'n'  -> go ('\n' : acc) cs
        'r'  -> go ('\r' : acc) cs
        't'  -> go ('\t' : acc) cs
        '0'  -> go ('\0' : acc) cs
        'a'  -> go ('\a' : acc) cs
        'b'  -> go ('\b' : acc) cs
        'f'  -> go ('\f' : acc) cs
        'v'  -> go ('\v' : acc) cs
        'e'  -> go ('\x1b' : acc) cs
        ' '  -> go (' ' : acc) cs
        'x'  -> decodeHexEscape 2 acc cs
        'u'  -> decodeHexEscape 4 acc cs
        'U'  -> decodeHexEscape 8 acc cs
        _    -> go (c : acc) cs
    go _ ['\\'] = Nothing
    go acc (c : cs) = go (c : acc) cs

    decodeHexEscape :: Int -> [Char] -> [Char] -> Maybe Text
    decodeHexEscape n acc cs =
        let (hexDigits, rest) = splitAt n cs
        in  if length hexDigits == n && all Char.isHexDigit hexDigits
                then case readHex hexDigits of
                    [(cp, "")]
                        | cp >= 0 && cp <= 0x10FFFF && not (cp >= 0xD800 && cp <= 0xDFFF) ->
                            go (Char.chr cp : acc) rest
                    _ -> Nothing
                else Nothing

-- | YAML インライン配列 (@[a, b]@)・空値・単一スカラーを文字列リストへ解析する。
parseYamlInlineSequence :: Text -> Maybe [Text]
parseYamlInlineSequence raw =
    let clean :: Text
        clean = stripYamlTrailingComment raw
    in  if Txt.null clean || clean == "[]" || Txt.toLower clean `elem` ["null", "~"]
            then Just []
            else if Txt.isPrefixOf "[" clean && Txt.isSuffixOf "]" clean
                then
                    let inner :: Text
                        inner = Txt.strip (Txt.drop 1 (Txt.dropEnd 1 clean))
                    in  if Txt.null inner
                            then Just []
                            else Just
                                [ val
                                | piece <- splitYamlFlowCommas inner
                                , Just (Just val) <- [parseYamlScalar (Txt.strip piece)]
                                ]
                else case parseYamlScalar clean of
                    Just (Just singleVal)
                        | Txt.null (Txt.strip singleVal) -> Just []
                        | otherwise                      -> Just [singleVal]
                    Just Nothing -> Just []
                    Nothing      -> Nothing

-- | 任意の Unicode テキストを YAML 1.2 準拠の安全な二重引用符スカラー (@"..."@) へエスケープする。
-- コロン・ハッシュ・YAML 予約語 (@true@ / @null@ 等)・改行・制御文字・行区切り文字を含む値でも
-- 常に 1 行の有効な YAML となる。
renderYamlDoubleQuoted :: Text -> Text
renderYamlDoubleQuoted raw = "\"" <> Txt.concatMap escapeYamlChar raw <> "\""
  where
    escapeYamlChar :: Char -> Text
    escapeYamlChar '\\'     = "\\\\"
    escapeYamlChar '"'      = "\\\""
    escapeYamlChar '\n'     = "\\n"
    escapeYamlChar '\r'     = "\\r"
    escapeYamlChar '\t'     = "\\t"
    escapeYamlChar '\x2028' = "\\u2028"
    escapeYamlChar '\x2029' = "\\u2029"
    escapeYamlChar '\xFFFE' = "\\uFFFE"
    escapeYamlChar '\xFFFF' = "\\uFFFF"
    escapeYamlChar ch
        | Char.isControl ch = escapeCodePoint (Char.ord ch)
        | otherwise         = Txt.singleton ch

    escapeCodePoint :: Int -> Text
    escapeCodePoint cp
        | cp <= 0xFF = "\\x" <> padHex 2 cp
        | otherwise  = "\\u" <> padHex 4 cp

    padHex :: Int -> Int -> Text
    padHex width n =
        let hexStr :: Text
            hexStr = Txt.toUpper (Txt.pack (showHex n ""))

            padLen :: Int
            padLen = max 0 (width - Txt.length hexStr)
        in  Txt.replicate padLen "0" <> hexStr
