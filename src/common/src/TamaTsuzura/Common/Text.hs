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

import qualified Data.Char               as Char
import           Data.Coerce             (Coercible, coerce)
import           Data.Set                (Set)
import qualified Data.Set                as Set
import           Data.Text               (Text)
import qualified Data.Text               as Txt
import           TamaTsuzura.Common.Ruby
    ( MatchOutcome(..)
    , isRubyEscapeChar
    , matchAozoraEscapeAt
    , matchBoutenAt
    , matchBraceRubyAt
    , matchExplicitAozoraRubyAt
    , matchKanjiShorthandRubyAt
    , maxRubyBaseLength
    )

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
-- (@<https://...>@ / @<mailto:...>@)・インラインコード・強調・取り消し線・ルビ・傍点・バックスラッシュエスケープを
-- 取り除き、プレーンな表示テキストを抽出する。
-- クライアントの 'inlinesPlainText' と同一のテキスト・スラッグを生成するために用いる。
stripInlineMarkdownForSlug :: Text -> Text
stripInlineMarkdownForSlug = go True False False False False ""
  where
    go :: Bool -> Bool -> Bool -> Bool -> Bool -> Text -> Text -> Text
    go _ _ _ _ _ pending txt | Txt.null txt = pending
    go allowLinks prevAsciiAlnum noBouten noAngle noBrace pending txt = case Txt.uncons txt of
        Nothing -> pending
        Just ('\\', rest) ->
            case Txt.uncons rest of
                Just (ch, rest2) | isEscapableChar ch ->
                    pending <> Txt.singleton ch <> go allowLinks False noBouten noAngle noBrace "" rest2
                _ ->
                    pending <> "\\" <> go allowLinks False noBouten noAngle noBrace "" rest
        Just ('<', rest) ->
            case parseAngleAutolink rest of
                Just (displayTxt, after) ->
                    pending <> displayTxt <> go allowLinks False noBouten noAngle noBrace "" after
                Nothing ->
                    pending <> "<" <> go allowLinks False noBouten noAngle noBrace "" rest
        Just (ch, rest)
            | not prevAsciiAlnum && (Txt.isPrefixOf "https://" txt || Txt.isPrefixOf "http://" txt) ->
                case parseBareAutolink txt of
                    Just (urlTxt, afterAuto) ->
                        pending <> urlTxt <> go allowLinks False noBouten noAngle noBrace "" afterAuto
                    Nothing ->
                        pending <> Txt.singleton ch <> go allowLinks True noBouten noAngle noBrace "" rest
        Just ('!', rest)
            | Txt.isPrefixOf "[" rest ->
                case parseBracketAndParen rest of
                    Just (altTxt, after) -> pending <> altTxt <> go allowLinks False noBouten noAngle noBrace "" after
                    Nothing              -> pending <> "!" <> go allowLinks False noBouten noAngle noBrace "" rest
        Just ('[', _)
            | allowLinks ->
                case parseBracketAndParen txt of
                    Just (labelTxt, after) ->
                        let rendered :: Text
                            rendered = go False False False False False "" labelTxt
                        in  pending <> rendered <> go allowLinks False noBouten noAngle noBrace "" after
                    Nothing -> pending <> "[" <> go allowLinks False noBouten noAngle noBrace "" (Txt.drop 1 txt)
        Just ('`', _) ->
            let (ticks, afterTicks) = Txt.span (== '`') txt
            in  case findClosingTicks ticks afterTicks of
                    Just (inside, afterClose) ->
                        let cleaned :: Text
                            cleaned = stripSingleCodePadding inside
                        in  pending <> cleaned <> go allowLinks False noBouten noAngle noBrace "" afterClose
                    Nothing ->
                        pending <> ticks <> go allowLinks False noBouten noAngle noBrace "" afterTicks
        Just (ch, _)
            | ch == '*' || ch == '_' || ch == '~' ->
                case nextDelimCandidate prevAsciiAlnum txt of
                    Just (delim, isUnderscore, afterOpen) ->
                        case matchDelim delim isUnderscore afterOpen of
                            Just (inner, afterClose) ->
                                let renderedInner :: Text
                                    renderedInner = go allowLinks False False False False "" inner
                                in  pending <> renderedInner <> go allowLinks False noBouten noAngle noBrace "" afterClose
                            Nothing ->
                                pending <> delim <> go allowLinks False noBouten noAngle noBrace "" afterOpen
                    Nothing ->
                        pending <> Txt.singleton ch <> go allowLinks False noBouten noAngle noBrace "" (Txt.drop 1 txt)
        Just ('《', _)
            | Txt.isPrefixOf "《《" txt ->
                if noBouten
                    then pending <> "《《" <> go allowLinks False True noAngle noBrace "" (Txt.drop 2 txt)
                    else case matchBoutenAt txt of
                        MatchFound body afterClose ->
                            pending <> body <> go allowLinks False noBouten noAngle noBrace "" afterClose
                        MatchRejected ->
                            pending <> "《《" <> go allowLinks False noBouten noAngle noBrace "" (Txt.drop 2 txt)
                        MatchUnclosedEof ->
                            pending <> "《《" <> go allowLinks False True noAngle noBrace "" (Txt.drop 2 txt)
            | otherwise ->
                if noAngle
                    then pending <> "《" <> go allowLinks False noBouten True noBrace "" (Txt.drop 1 txt)
                    else case matchKanjiShorthandRubyAt pending txt of
                        MatchFound (prefixBeforeKanji, kanjiBase, _reading) afterClose ->
                            prefixBeforeKanji <> kanjiBase <> go allowLinks False noBouten noAngle noBrace "" afterClose
                        MatchRejected ->
                            pending <> "《" <> go allowLinks False noBouten noAngle noBrace "" (Txt.drop 1 txt)
                        MatchUnclosedEof ->
                            pending <> "《" <> go allowLinks False noBouten True noBrace "" (Txt.drop 1 txt)
        Just (opener, restAfterOpener)
            | opener == '｜' || opener == '|' ->
                case matchAozoraEscapeAt txt of
                    Just (literalAngle, afterEsc) ->
                        pending <> literalAngle <> go allowLinks False noBouten noAngle noBrace "" afterEsc
                    Nothing
                        | noAngle ->
                            pending <> Txt.singleton opener <> go allowLinks False noBouten True noBrace "" restAfterOpener
                        | otherwise ->
                            case matchExplicitAozoraRubyAt txt of
                                MatchFound (base, _reading) afterClose ->
                                    pending <> base <> go allowLinks False noBouten noAngle noBrace "" afterClose
                                MatchRejected ->
                                    pending <> Txt.singleton opener <> go allowLinks False noBouten noAngle noBrace "" restAfterOpener
                                MatchUnclosedEof ->
                                    pending <> Txt.singleton opener <> go allowLinks False noBouten True noBrace "" restAfterOpener
        Just ('{', restAfterBrace) ->
            if noBrace
                then pending <> "{" <> go allowLinks False noBouten noAngle True "" restAfterBrace
                else case matchBraceRubyAt txt of
                    MatchFound (base, _reading) afterClose ->
                        pending <> base <> go allowLinks False noBouten noAngle noBrace "" afterClose
                    MatchRejected ->
                        pending <> "{" <> go allowLinks False noBouten noAngle noBrace "" restAfterBrace
                    MatchUnclosedEof ->
                        pending <> "{" <> go allowLinks False noBouten noAngle True "" restAfterBrace
        Just (ch, rest) ->
            let (plain, remTxt) = Txt.break isSpecial rest
                seg :: Text
                seg = Txt.cons ch plain
                nextPending :: Text
                nextPending = pending <> seg
                keepLen :: Int
                keepLen = maxRubyBaseLength + 1
            in  if Txt.compareLength nextPending 256 == GT
                    then
                        let keepTail :: Text
                            keepTail = Txt.takeEnd keepLen nextPending
                            flushHead :: Text
                            flushHead = Txt.dropEnd keepLen nextPending
                        in  flushHead <> go allowLinks (endsWithAsciiAlnum seg) noBouten noAngle noBrace keepTail remTxt
                    else
                        go allowLinks (endsWithAsciiAlnum seg) noBouten noAngle noBrace nextPending remTxt

    isSpecial :: Char -> Bool
    isSpecial c =
        c == '\\'
            || c == '<'
            || c == 'h'
            || c == '!'
            || c == '['
            || c == '`'
            || c == '*'
            || c == '_'
            || c == '~'
            || c == '《'
            || c == '｜'
            || c == '|'
            || c == '{'

    isEscapableChar :: Char -> Bool
    isEscapableChar c =
        (Char.isAscii c && (Char.isPunctuation c || Char.isSymbol c)) || isRubyEscapeChar c

    isAsciiAlnum :: Char -> Bool
    isAsciiAlnum c = Char.isAscii c && Char.isAlphaNum c

    endsWithAsciiAlnum :: Text -> Bool
    endsWithAsciiAlnum t = maybe False (isAsciiAlnum . snd) (Txt.unsnoc t)

    isSafeAngleUrlChar :: Char -> Bool
    isSafeAngleUrlChar c = not (Char.isControl c || Char.isSpace c || c == '\\' || c == '<' || c == '>')

    parseBareAutolink :: Text -> Maybe (Text, Text)
    parseBareAutolink raw =
        let (rawToken, restAfterToken) = Txt.break isBareUrlStop raw
            (trimmedUrl, trailingPunct) = trimTrailingUrlPunct rawToken
        in  if Txt.length trimmedUrl <= 8
                || not (Txt.all isSafeAngleUrlChar trimmedUrl)
                || Txt.isPrefixOf "//" trimmedUrl
                then Nothing
                else Just (trimmedUrl, trailingPunct <> restAfterToken)
      where
        isBareUrlStop :: Char -> Bool
        isBareUrlStop c =
            not (Char.isAscii c) || Char.isSpace c || c == '<' || c == '>' || c == '"' || c == '\'' || c == '`'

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

    parseAngleAutolink :: Text -> Maybe (Text, Text)
    parseAngleAutolink rest =
        let (inside, after) = Txt.break (\ c -> c == '>' || c == '<' || Char.isSpace c) rest
        in  case Txt.stripPrefix ">" after of
                Nothing -> Nothing
                Just afterClose ->
                    let lower :: Text
                        lower = Txt.toLower inside
                    in  if not (Txt.all isSafeAngleUrlChar inside) || Txt.isPrefixOf "//" inside
                            then Nothing
                            else if Txt.isPrefixOf "http://" lower || Txt.isPrefixOf "https://" lower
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

    nextDelimCandidate :: Bool -> Text -> Maybe (Text, Bool, Text)
    nextDelimCandidate prevAsciiAlnum s
        | Txt.isPrefixOf "***" s                       = Just ("***", False, Txt.drop 3 s)
        | Txt.isPrefixOf "___" s && not prevAsciiAlnum = Just ("___", True,  Txt.drop 3 s)
        | Txt.isPrefixOf "**"  s                       = Just ("**",  False, Txt.drop 2 s)
        | Txt.isPrefixOf "__"  s && not prevAsciiAlnum = Just ("__",  True,  Txt.drop 2 s)
        | Txt.isPrefixOf "~~"  s                       = Just ("~~",  False, Txt.drop 2 s)
        | Txt.isPrefixOf "*"   s                       = Just ("*",   False, Txt.drop 1 s)
        | Txt.isPrefixOf "_"   s && not prevAsciiAlnum = Just ("_",   True,  Txt.drop 1 s)
        | otherwise                                    = Nothing

    matchDelim :: Text -> Bool -> Text -> Maybe (Text, Text)
    matchDelim delim isUnderscore body =
        case Txt.uncons body of
            Just (c, _) | not (Char.isSpace c) -> findClose False Nothing False False [] body
            _                                  -> Nothing
      where
        delimLen :: Int
        delimLen = Txt.length delim

        delimChar :: Char
        delimChar = maybe '*' fst (Txt.uncons delim)

        complementaryLen :: Int
        complementaryLen = if delimLen == 1 then 2 else 1

        finalizeFallback :: Maybe ([Text], Text) -> Maybe (Text, Text)
        finalizeFallback Nothing               = Nothing
        finalizeFallback (Just (fAcc, fAfter)) = Just (Txt.concat (reverse fAcc), fAfter)

        pushChunk :: Bool -> Bool -> [Text] -> Text -> (Bool, Bool, [Text])
        pushChunk hasAny prevSpace acc chunk
            | Txt.null chunk = (hasAny, prevSpace, acc)
            | otherwise      =
                let endsSp :: Bool
                    endsSp = maybe False (Char.isSpace . snd) (Txt.unsnoc chunk)
                in  (True, endsSp, chunk : acc)

        findClose :: Bool -> Maybe ([Text], Text) -> Bool -> Bool -> [Text] -> Text -> Maybe (Text, Text)
        findClose _ fallback _ _ _ remTxt | Txt.null remTxt = finalizeFallback fallback
        findClose innerNested fallback hasContent endsWithSpace acc remTxt = case Txt.uncons remTxt of
            Nothing -> finalizeFallback fallback
            Just ('\\', afterSlash) -> case Txt.uncons afterSlash of
                Just (c, rest2) ->
                    let (hc, es, acc1) = pushChunk hasContent endsWithSpace acc (Txt.pack ['\\', c])
                    in  findClose innerNested fallback hc es acc1 rest2
                Nothing -> finalizeFallback fallback
            Just ('`', _) ->
                let (ticks, afterTicks) = Txt.span (== '`') remTxt
                in  case findClosingTicks ticks afterTicks of
                        Just (inside, afterClose) ->
                            let (hc1, es1, acc1) = pushChunk hasContent endsWithSpace acc ticks
                                (hc2, es2, acc2) = pushChunk hc1 es1 acc1 (inside <> ticks)
                            in  findClose innerNested fallback hc2 es2 acc2 afterClose
                        Nothing ->
                            let (hc, es, acc1) = pushChunk hasContent endsWithSpace acc ticks
                            in  findClose innerNested fallback hc es acc1 afterTicks
            Just (c, rest)
                | c == delimChar ->
                    let (run, afterRun) = Txt.span (== delimChar) remTxt
                        runLen :: Int
                        runLen = Txt.length run
                        afterCloseExact :: Text
                        afterCloseExact = Txt.drop delimLen remTxt
                        followedByWord :: Text -> Bool
                        followedByWord remAfter = maybe False (isAsciiAlnum . fst) (Txt.uncons remAfter)
                        canCloseWith :: Text -> Bool
                        canCloseWith remAfter =
                            hasContent
                                && not endsWithSpace
                                && not (isUnderscore && followedByWord remAfter)
                        nextFallback :: Maybe ([Text], Text)
                        nextFallback = case fallback of
                            Just _  -> fallback
                            Nothing
                                | runLen == delimLen && canCloseWith afterCloseExact -> Just (acc, afterRun)
                                | otherwise                                          -> Nothing
                    in  if runLen == delimLen && not innerNested && canCloseWith afterCloseExact
                            then Just (Txt.concat (reverse acc), afterRun)
                            else if innerNested && runLen >= delimLen + complementaryLen && canCloseWith (Txt.drop (delimLen + complementaryLen) remTxt)
                                then
                                    let innerClose :: Text
                                        innerClose = Txt.take complementaryLen run
                                        leftover :: Text
                                        leftover = Txt.drop (delimLen + complementaryLen) run
                                    in  Just (Txt.concat (reverse (innerClose : acc)), leftover <> afterRun)
                                else if delimLen <= 2 && runLen == complementaryLen
                                    then
                                        let canFlip :: Bool
                                            canFlip =
                                                if innerNested
                                                    then not endsWithSpace
                                                    else maybe False (not . Char.isSpace . fst) (Txt.uncons afterRun)
                                            nextNested :: Bool
                                            nextNested = if canFlip then not innerNested else innerNested
                                            (hc, es, acc1) = pushChunk hasContent endsWithSpace acc run
                                        in  findClose nextNested nextFallback hc es acc1 afterRun
                                    else if not innerNested && runLen > delimLen && canCloseWith afterCloseExact
                                        then
                                            let extraRun :: Text
                                                extraRun = Txt.drop delimLen run
                                            in  Just (Txt.concat (reverse acc), extraRun <> afterRun)
                                        else
                                            let (hc, es, acc1) = pushChunk hasContent endsWithSpace acc run
                                            in  findClose innerNested nextFallback hc es acc1 afterRun
                | otherwise ->
                    let (plain, rest2) = Txt.break (\ ch -> ch == '\\' || ch == '`' || ch == delimChar) rest
                        (hc, es, acc1) = pushChunk hasContent endsWithSpace acc (Txt.cons c plain)
                    in  findClose innerNested fallback hc es acc1 rest2

    -- ネストした [] (例: [![Logo](logo.png)](url))・バランスの取れた ()・オプションタイトル付き URL に対応する。
    -- Client.Markdown.parseBracketAndParen と同じく無効なリンク先 (@[foo](bar baz)@ 等) はリンクとして消費しない。
    parseBracketAndParen :: Text -> Maybe (Text, Text)
    parseBracketAndParen raw = do
        afterOpen <- Txt.stripPrefix "[" raw
        (label, afterCloseBracket) <- splitBalanced '[' ']' afterOpen
        afterOpenParen <- Txt.stripPrefix "(" afterCloseBracket
        (rawInside, afterCloseParen) <- splitBalanced '(' ')' afterOpenParen
        _ <- extractLinkDestination rawInside
        Just (label, afterCloseParen)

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
            | Txt.null t                                                          = True
            | Txt.length t >= 2 && Txt.isPrefixOf "\"" t && Txt.isSuffixOf "\"" t = True
            | Txt.length t >= 2 && Txt.isPrefixOf "'"  t && Txt.isSuffixOf "'"  t = True
            | Txt.length t >= 2 && Txt.isPrefixOf "("  t && Txt.isSuffixOf ")"  t = True
            | otherwise                                                           = False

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
