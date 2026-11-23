{-# LANGUAGE DefaultSignatures #-}
{-# LANGUAGE OverloadedStrings #-}

module TamaTsuzura.Common.Text
    ( ToText(..)
    , slugifyHeading
    , assignUniqueSlug
    , headingAnchorPrefix
    , toHeadingAnchorId
    , stripInlineMarkdownForSlug
    ) where

import qualified Data.Char   as Char
import           Data.Coerce (Coercible, coerce)
import           Data.Set    (Set)
import qualified Data.Set    as Set
import           Data.Text   (Text)
import qualified Data.Text   as Txt

-- | 値を表示・シリアライズ用の 'Text' へ変換するための型クラス。
-- newtype に対する変換定義の重複を避けるため、'Coercible' による既定実装を提供する。
class ToText a where
    -- | 値を 'Text' 表現へ変換する。
    toText :: a -> Text
    default toText :: Coercible a Text => a -> Text
    toText = coerce

instance ToText Text where
    toText = id

-- | Markdown 見出しテキストから決定的な URL アンカー用スラッグを生成する。
-- TOC 生成拡張と Markdown プレビューレンダラ双方で同一の ID を生成するために共通化する。
slugifyHeading :: Text -> Text
slugifyHeading raw =
    let lowered :: Text
        lowered = Txt.toLower (Txt.strip raw)

        normalized :: Text
        normalized = Txt.concatMap mapChar lowered

        collapsed :: Text
        collapsed = collapseHyphens normalized

        trimmed :: Text
        trimmed = Txt.dropWhile (== '-') (Txt.dropWhileEnd (== '-') collapsed)
    in  if Txt.null trimmed then "section" else trimmed
  where
    mapChar :: Char -> Text
    mapChar ch
        | Char.isAlphaNum ch        = Txt.singleton ch
        | ch == '-' || ch == '_'    = "-"
        | Char.isSpace ch           = "-"
        | otherwise                 = ""

    collapseHyphens :: Text -> Text
    collapseHyphens txt =
        Txt.intercalate "-" (filter (not . Txt.null) (Txt.split (== '-') txt))

-- | Markdown 見出し DOM @id@ 属性および TOC アンカーリンクに付与する共通プレフィックス。
-- アプリ本体の固定 DOM ID (@tt-cm-editor@, @tt-boot-status@ 等) との衝突を防止する。
headingAnchorPrefix :: Text
headingAnchorPrefix = "tt-md-h-"

-- | 一意化済み見出しスラッグへ 'headingAnchorPrefix' を付与して安全な DOM @id@ を返す。
-- すでにプレフィックスが付いている場合は二重付与しない。
toHeadingAnchorId :: Text -> Text
toHeadingAnchorId slug
    | Txt.isPrefixOf headingAnchorPrefix slug = slug
    | otherwise                               = headingAnchorPrefix <> slug

-- | 発行済みスラッグ集合 (@Set Text@) を参照し、重複しない一意スラッグを割り当てる。
-- @# Foo@, @# Foo@, @# Foo 1@ のようにサフィックス同士が衝突するケースも確実に回避する。
assignUniqueSlug :: Set Text -> Text -> (Text, Set Text)
assignUniqueSlug used baseRaw =
    let baseSlug :: Text
        baseSlug = slugifyHeading baseRaw
    in  if not (Set.member baseSlug used)
            then (baseSlug, Set.insert baseSlug used)
            else findNext 1 baseSlug
  where
    findNext :: Int -> Text -> (Text, Set Text)
    findNext n baseSlug =
        let candidate :: Text
            candidate = baseSlug <> "-" <> Txt.pack (show n)
        in  if Set.member candidate used
                then findNext (n + 1) baseSlug
                else (candidate, Set.insert candidate used)

-- | Markdown 見出し文字列からリンク (@[label](url)@)・画像 (@![alt](url)@)・自動リンク
-- (@<https://...>@ / @<mailto:...>@)・インラインコード・強調・取り消し線・バックスラッシュエスケープを
-- 取り除き、プレーンな表示テキストを抽出する。
-- クライアントの 'inlinesPlainText' と同一のテキスト・スラッグを生成するために用いる。
stripInlineMarkdownForSlug :: Text -> Text
stripInlineMarkdownForSlug = go False
  where
    go :: Bool -> Text -> Text
    go _ txt | Txt.null txt = ""
    go prevAsciiAlnum txt = case Txt.uncons txt of
        Nothing -> ""
        Just ('\\', rest) ->
            case Txt.uncons rest of
                Just (ch, rest2) | Char.isAscii ch && (Char.isPunctuation ch || Char.isSymbol ch) ->
                    Txt.singleton ch <> go (isAsciiAlnum ch) rest2
                _ ->
                    "\\" <> go False rest
        Just ('<', rest) ->
            case parseAngleAutolink rest of
                Just (displayTxt, after) ->
                    displayTxt <> go (endsWithAsciiAlnum displayTxt) after
                Nothing ->
                    "<" <> go False rest
        Just ('!', rest)
            | Txt.isPrefixOf "[" rest ->
                case parseLinkLabel rest of
                    Just (altTxt, after) -> altTxt <> go (endsWithAsciiAlnum altTxt) after
                    Nothing              -> "!" <> go False rest
        Just ('[', _) ->
            case parseLinkLabel txt of
                Just (labelTxt, after) ->
                    let rendered :: Text
                        rendered = go False labelTxt
                    in  rendered <> go (endsWithAsciiAlnum rendered) after
                Nothing -> "[" <> go False (Txt.drop 1 txt)
        Just ('`', _) ->
            let (ticks, afterTicks) = Txt.span (== '`') txt
            in  case findClosingTicks ticks afterTicks of
                    Just (inside, afterClose) ->
                        let cleaned :: Text
                            cleaned = stripSingleCodePadding inside
                        in  cleaned <> go (endsWithAsciiAlnum cleaned) afterClose
                    Nothing ->
                        ticks <> go False afterTicks
        Just (ch, _)
            | ch == '*' || ch == '_' || ch == '~' ->
                case tryStripDelim prevAsciiAlnum txt of
                    Just (inner, afterClose) ->
                        let renderedInner :: Text
                            renderedInner = go False inner
                        in  renderedInner <> go (endsWithAsciiAlnum renderedInner) afterClose
                    Nothing ->
                        Txt.singleton ch <> go False (Txt.drop 1 txt)
        Just (ch, rest) ->
            let (plain, remTxt) = Txt.break isSpecial rest
                seg :: Text
                seg = Txt.cons ch plain
            in  seg <> go (endsWithAsciiAlnum seg) remTxt

    isSpecial :: Char -> Bool
    isSpecial c =
        c == '\\' || c == '<' || c == '!' || c == '[' || c == '`' || c == '*' || c == '_' || c == '~'

    isAsciiAlnum :: Char -> Bool
    isAsciiAlnum c = Char.isAscii c && Char.isAlphaNum c

    endsWithAsciiAlnum :: Text -> Bool
    endsWithAsciiAlnum t = maybe False (isAsciiAlnum . snd) (Txt.unsnoc t)

    parseAngleAutolink :: Text -> Maybe (Text, Text)
    parseAngleAutolink rest =
        let (inside, after) = Txt.break (\ c -> c == '>' || c == '<' || Char.isSpace c) rest
        in  case Txt.stripPrefix ">" after of
                Nothing -> Nothing
                Just afterClose ->
                    let lower :: Text
                        lower = Txt.toLower inside
                    in  if Txt.isPrefixOf "http://" lower || Txt.isPrefixOf "https://" lower
                            then Just (inside, afterClose)
                            else if Txt.isPrefixOf "mailto:" lower && Txt.length inside > 7
                                then Just (Txt.drop 7 inside, afterClose)
                                else Nothing

    stripSingleCodePadding :: Text -> Text
    stripSingleCodePadding s
        | Txt.length s >= 2
            && Txt.isPrefixOf " " s
            && Txt.isSuffixOf " " s
            && not (Txt.all (== ' ') s) =
            Txt.drop 1 (Txt.dropEnd 1 s)
        | otherwise = s

    findClosingTicks :: Text -> Text -> Maybe (Text, Text)
    findClosingTicks ticks = scan []
      where
        tickLen :: Int
        tickLen = Txt.length ticks

        scan :: [Text] -> Text -> Maybe (Text, Text)
        scan acc remTxt
            | Txt.null remTxt = Nothing
            | otherwise =
                let (plain, rest) = Txt.break (== '`') remTxt
                in  if Txt.null rest
                        then Nothing
                        else
                            let (run, afterRun) = Txt.span (== '`') rest
                            in  if Txt.length run == tickLen
                                    then Just (Txt.concat (reverse (plain : acc)), afterRun)
                                    else scan (run : plain : acc) afterRun

    tryStripDelim :: Bool -> Text -> Maybe (Text, Text)
    tryStripDelim prevAsciiAlnum s
        | Txt.isPrefixOf "***" s = matchDelim "***" False (Txt.drop 3 s)
        | Txt.isPrefixOf "___" s && not prevAsciiAlnum = matchDelim "___" True (Txt.drop 3 s)
        | Txt.isPrefixOf "**" s = matchDelim "**" False (Txt.drop 2 s)
        | Txt.isPrefixOf "__" s && not prevAsciiAlnum = matchDelim "__" True (Txt.drop 2 s)
        | Txt.isPrefixOf "~~" s = matchDelim "~~" False (Txt.drop 2 s)
        | Txt.isPrefixOf "*" s = matchDelim "*" False (Txt.drop 1 s)
        | Txt.isPrefixOf "_" s && not prevAsciiAlnum = matchDelim "_" True (Txt.drop 1 s)
        | otherwise = Nothing

    matchDelim :: Text -> Bool -> Text -> Maybe (Text, Text)
    matchDelim delim isUnderscore body =
        case Txt.uncons body of
            Just (c, _) | not (Char.isSpace c) -> findClose [] body
            _                                  -> Nothing
      where
        delimLen :: Int
        delimLen = Txt.length delim

        delimChar :: Char
        delimChar = maybe '*' fst (Txt.uncons delim)

        findClose :: [Text] -> Text -> Maybe (Text, Text)
        findClose _   remTxt | Txt.null remTxt = Nothing
        findClose acc remTxt = case Txt.uncons remTxt of
            Nothing -> Nothing
            Just ('\\', afterSlash) -> case Txt.uncons afterSlash of
                Just (c, rest2) -> findClose (Txt.pack ['\\', c] : acc) rest2
                Nothing         -> Nothing
            Just ('`', _) ->
                let (ticks, afterTicks) = Txt.span (== '`') remTxt
                in  case findClosingTicks ticks afterTicks of
                        Just (inside, afterClose) ->
                            findClose (ticks : inside : ticks : acc) afterClose
                        Nothing ->
                            findClose (ticks : acc) afterTicks
            Just (c, _)
                | c == delimChar ->
                    let (run, afterRun) = Txt.span (== delimChar) remTxt
                        runLen :: Int
                        runLen = Txt.length run
                    in  if runLen == delimLen
                            then
                                let built :: Text
                                    built = Txt.concat (reverse acc)
                                    nextIsAsciiAlnum :: Bool
                                    nextIsAsciiAlnum = maybe False (isAsciiAlnum . fst) (Txt.uncons afterRun)
                                    endsWithSpace :: Bool
                                    endsWithSpace = maybe True (Char.isSpace . snd) (Txt.unsnoc built)
                                in  if not (Txt.null built) && not endsWithSpace && not (isUnderscore && nextIsAsciiAlnum)
                                        then Just (built, afterRun)
                                        else findClose (run : acc) afterRun
                            else if delimLen == 1 && runLen == 2
                                then findClose (run : acc) afterRun
                                else if runLen > delimLen
                                    then
                                        let built :: Text
                                            built = Txt.concat (reverse (Txt.drop delimLen run : acc))
                                            nextIsAsciiAlnum :: Bool
                                            nextIsAsciiAlnum = maybe False (isAsciiAlnum . fst) (Txt.uncons afterRun)
                                            endsWithSpace :: Bool
                                            endsWithSpace = maybe True (Char.isSpace . snd) (Txt.unsnoc built)
                                        in  if not (Txt.null built) && not endsWithSpace && not (isUnderscore && nextIsAsciiAlnum)
                                                then Just (built, afterRun)
                                                else findClose (run : acc) afterRun
                                    else findClose (run : acc) afterRun
                | otherwise ->
                    let (plain, rest2) = Txt.break (\ ch -> ch == '\\' || ch == '`' || ch == delimChar) remTxt
                    in  findClose (plain : acc) rest2

    -- ネストした [] (例: [![Logo](logo.png)](url)) およびバランスの取れた () (例: Foo_(bar)) に対応する。
    parseLinkLabel :: Text -> Maybe (Text, Text)
    parseLinkLabel raw = do
        afterOpen <- Txt.stripPrefix "[" raw
        (label, afterCloseBracket) <- splitBalanced '[' ']' afterOpen
        afterOpenParen <- Txt.stripPrefix "(" afterCloseBracket
        (_, afterCloseParen) <- splitBalanced '(' ')' afterOpenParen
        Just (label, afterCloseParen)

    splitBalanced :: Char -> Char -> Text -> Maybe (Text, Text)
    splitBalanced openCh closeCh = goBal (0 :: Int) []
      where
        goBal :: Int -> [Text] -> Text -> Maybe (Text, Text)
        goBal _     _   remTxt | Txt.null remTxt = Nothing
        goBal depth acc remTxt = case Txt.uncons remTxt of
            Nothing -> Nothing
            Just ('\\', afterSlash) -> case Txt.uncons afterSlash of
                Just (c, rest2) -> goBal depth (Txt.pack ['\\', c] : acc) rest2
                Nothing         -> Nothing
            Just (c, rest2)
                | c == closeCh && depth == 0 ->
                    Just (Txt.concat (reverse acc), rest2)
                | c == closeCh ->
                    goBal (depth - 1) (Txt.singleton c : acc) rest2
                | c == openCh ->
                    goBal (depth + 1) (Txt.singleton c : acc) rest2
                | otherwise ->
                    let (plain, rem2) = Txt.break (\ ch -> ch == '\\' || ch == openCh || ch == closeCh) remTxt
                    in  goBal depth (plain : acc) rem2
