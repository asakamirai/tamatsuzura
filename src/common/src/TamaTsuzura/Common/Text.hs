{-# LANGUAGE DefaultSignatures     #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Common.Text
    ( ToText(..)
    , ParsedWikiLink(..)
    , parseWikiLinkAtWithMax
    , slugifyHeading
    , assignUniqueSlug
    , headingAnchorPrefix
    , toHeadingAnchorId
    , stripInlineMarkdownForSlug
    ) where

import qualified Data.Char               as Char
import           Data.Coerce             (Coercible, coerce)
import           Data.IntMap.Strict      (IntMap)
import qualified Data.IntMap.Strict      as IntMap
import           Data.IntSet             (IntSet)
import qualified Data.IntSet             as IntSet
import           Data.Maybe              (fromMaybe)
import           Data.Set                (Set)
import qualified Data.Set                as Set
import           Data.Text               (Text)
import qualified Data.Text               as Txt
import qualified Data.Text.Foreign       as TxtForeign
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

-- | @[[文書タイトル#見出し|表示名]]@ 記法の解析結果。
data ParsedWikiLink = ParsedWikiLink
    { wikiTargetTitle  :: !Text
      -- ^ 参照先の文書タイトル（前後空白除去済み、非空）
    , wikiAnchor       :: !(Maybe Text)
      -- ^ 任意の見出しアンカー部（@#見出し@ 指定時）
    , wikiDisplayLabel :: !(Maybe Text)
      -- ^ 任意の表示ラベル（@|表示名@ 指定時）
    } deriving (Eq, Show)

-- | 先頭が @[[@ で始まるテキストから Wiki リンク (@[[タイトル]]@ / @[[タイトル|表示名]]@ /
-- @[[タイトル#見出し|表示名]]@) を指定最大タイトル文字数上限のもとで 1 件解析する。
-- @[[_TOC_]]@ マーカー、空タイトル、ネストした @[@/@]@、改行・制御文字、上限超のタイトルは拒否し、
-- 上限窓走査により O(1) 時間で完結する。
parseWikiLinkAtWithMax :: Int -> Text -> Maybe (ParsedWikiLink, Text)
parseWikiLinkAtWithMax maxTitleLen raw = case Txt.stripPrefix "[[" raw of
    Nothing -> Nothing
    Just afterOpen ->
        let -- タイトル + アンカー + ラベルの上限走査窓で O(1) を保証する
            maxInner :: Int
            maxInner = maxTitleLen * 2 + 64

            window :: Text
            window = Txt.take (maxInner + 2) afterOpen

            (inner, restInWindow) = Txt.breakOn "]]" window
        in  if Txt.null restInWindow
                then Nothing
                else
                    let afterClose :: Text
                        afterClose = Txt.drop (Txt.length inner + 2) afterOpen

                        hasForbiddenChar :: Bool
                        hasForbiddenChar = Txt.any isForbiddenWikiChar inner
                    in  if hasForbiddenChar || Txt.null (Txt.strip inner)
                            then Nothing
                            else
                                let upperTrim :: Text
                                    upperTrim = Txt.toUpper (Txt.strip inner)
                                in  if upperTrim == "_TOC_"
                                        then Nothing
                                        else parseInnerParts inner afterClose
  where
    isForbiddenWikiChar :: Char -> Bool
    isForbiddenWikiChar ch =
        ch == '\n' || ch == '\r' || ch == '[' || ch == ']' || Char.isControl ch

    parseInnerParts :: Text -> Text -> Maybe (ParsedWikiLink, Text)
    parseInnerParts inner afterClose =
        let (targetPart, mLabelPart) = case Txt.break (== '|') inner of
                (t, rest) -> case Txt.uncons rest of
                    Just ('|', lblRaw) ->
                        let lbl :: Text
                            lbl = Txt.strip lblRaw
                        in  (t, if Txt.null lbl then Nothing else Just lbl)
                    _ -> (t, Nothing)

            (titleRaw, mAnchorPart) = case Txt.break (== '#') targetPart of
                (t, rest) -> case Txt.uncons rest of
                    Just ('#', ancRaw) ->
                        let anc :: Text
                            anc = Txt.strip ancRaw
                        in  (t, if Txt.null anc then Nothing else Just anc)
                    _ -> (t, Nothing)

            cleanTitle :: Text
            cleanTitle = Txt.strip titleRaw
        in  if Txt.null cleanTitle || Txt.length cleanTitle > maxTitleLen
                then Nothing
                else Just
                    ( ParsedWikiLink
                        { wikiTargetTitle  = cleanTitle
                        , wikiAnchor       = mAnchorPart
                        , wikiDisplayLabel = mLabelPart
                        }
                    , afterClose
                    )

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

-- | 'stripInlineMarkdownForSlug' の単一パス走査で EOF まで未閉鎖と確定した記号・括弧ペアおよび
-- 空白・@>@ 探索の単調ウォーターマークを記録する状態。
-- 未閉鎖のバッククォート・強調・ネスト括弧・ルビ・傍点の連続入力でも最悪線形/線形対数時間を保証する。
data SlugScanState = SlugScanState
    { failedTicks          :: !IntSet
    , failedDelims         :: !(Set Text)
    , bracketMatches       :: !(IntMap (Text, Text))
    , parenMatches         :: !(IntMap (Text, Text))
    , nextSpaceWatermark   :: !(Maybe (Int, Int, Int))
    , nextGtWatermark      :: !(Maybe (Int, Int))
    , noMoreCloseBouten    :: !Bool
    , noMoreCloseRubyAngle :: !Bool
    , noMoreCloseBrace     :: !Bool
    }

data SlugDelimResult
    = SlugDelimMatched !Text !Text
    | SlugDelimRejectedEarly
    | SlugDelimUnclosedEof

-- | 文字列中の対応する開き括弧・閉じ括弧ペア（バックスラッシュエスケープ考慮）を単一 O(N) スタック走査で収集し、
-- 開き括弧位置（残余 UTF-8 バイト長による O(1) サフィックスキー）から @(内側スライス, 閉じ括弧直後の残余)@ への
-- 'IntMap' を構築する。@[[[[...]]]]@ 等のネスト括弧でも各位置 O(log N) で照合できる。
computeBalancedMatches :: Char -> Char -> Text -> IntMap (Text, Text)
computeBalancedMatches openCh closeCh input
    | not (Txt.any (== openCh) input) = IntMap.empty
    | otherwise                       = goOpen [] IntMap.empty input
  where
    goOpen :: [(Int, Text)] -> IntMap (Text, Text) -> Text -> IntMap (Text, Text)
    goOpen stack accMap remaining =
        let (_, rest) = Txt.break isBracketOrEscape remaining
        in  case Txt.uncons rest of
                Nothing -> accMap
                Just ('\\', afterSlash) ->
                    case Txt.uncons afterSlash of
                        Nothing         -> accMap
                        Just (_, rest2) -> goOpen stack accMap rest2
                Just (c, afterCh)
                    | c == openCh ->
                        let openKey :: Int
                            openKey = TxtForeign.lengthWord8 rest
                        in  goOpen ((openKey, afterCh) : stack) accMap afterCh
                    | c == closeCh -> case stack of
                        ((openKey, afterOpen) : xs) ->
                            let closeKey :: Int
                                closeKey = TxtForeign.lengthWord8 rest
                                insideBytes :: Int
                                insideBytes = openKey - 1 - closeKey
                                inside :: Text
                                inside = TxtForeign.takeWord8 (fromIntegral insideBytes) afterOpen
                                accMap' :: IntMap (Text, Text)
                                accMap' = IntMap.insert openKey (inside, afterCh) accMap
                            in  goOpen xs accMap' afterCh
                        [] -> goOpen [] accMap afterCh
                    | otherwise -> goOpen stack accMap afterCh

    isBracketOrEscape :: Char -> Bool
    isBracketOrEscape c = c == openCh || c == closeCh || c == '\\'

-- | Markdown 見出し文字列からリンク (@[label](url)@)・画像 (@![alt](url)@)・自動リンク
-- (@<https://...>@ / @<mailto:...>@)・インラインコード・強調・取り消し線・ルビ・傍点・バックスラッシュエスケープを
-- 取り除き、プレーンな表示テキストを抽出する。
-- クライアントの 'inlinesPlainText' と同一のテキスト・スラッグを準線形時間で生成するために用いる。
stripInlineMarkdownForSlug :: Text -> Text
stripInlineMarkdownForSlug = stripWithLinks True
  where
    stripWithLinks :: Bool -> Text -> Text
    stripWithLinks allowLinks src =
        let initScan :: SlugScanState
            initScan = SlugScanState
                { failedTicks          = IntSet.empty
                , failedDelims         = Set.empty
                , bracketMatches       = computeBalancedMatches '[' ']' src
                , parenMatches         = computeBalancedMatches '(' ')' src
                , nextSpaceWatermark   = Nothing
                , nextGtWatermark      = Nothing
                , noMoreCloseBouten    = False
                , noMoreCloseRubyAngle = False
                , noMoreCloseBrace     = False
                }
        in  Txt.concat (reverse (go allowLinks initScan False "" [] src))

    flushPending :: Text -> [Text] -> [Text]
    flushPending pending acc
        | Txt.null pending = acc
        | otherwise        = pending : acc

    pushChunk :: Text -> Text -> [Text] -> [Text]
    pushChunk pending chunk acc =
        let acc1 :: [Text]
            acc1 = flushPending pending acc
        in  if Txt.null chunk then acc1 else chunk : acc1

    go :: Bool -> SlugScanState -> Bool -> Text -> [Text] -> Text -> [Text]
    go _ _ _ pending acc txt | Txt.null txt = flushPending pending acc
    go allowLinks scan prevAsciiAlnum pending acc txt = case Txt.uncons txt of
        Nothing -> flushPending pending acc
        Just ('\\', rest) ->
            case Txt.uncons rest of
                Just (ch, rest2) | isEscapableChar ch ->
                    go allowLinks scan False "" (pushChunk pending (Txt.singleton ch) acc) rest2
                _ ->
                    go allowLinks scan False "" (pushChunk pending "\\" acc) rest
        Just ('<', rest) ->
            case parseAngleAutolink rest of
                Just (displayTxt, after) ->
                    go allowLinks scan False "" (pushChunk pending displayTxt acc) after
                Nothing ->
                    go allowLinks scan False "" (pushChunk pending "<" acc) rest
        Just (ch, rest)
            | not prevAsciiAlnum && (Txt.isPrefixOf "https://" txt || Txt.isPrefixOf "http://" txt) ->
                case parseBareAutolink txt of
                    Just (urlTxt, afterAuto) ->
                        go allowLinks scan False "" (pushChunk pending urlTxt acc) afterAuto
                    Nothing ->
                        go allowLinks scan True "" (pushChunk pending (Txt.singleton ch) acc) rest
        Just ('!', rest)
            | Txt.isPrefixOf "[" rest ->
                let (scan', mParsed) = parseBracketAndParen scan rest
                in  case mParsed of
                        Just (altTxt, after) ->
                            go allowLinks scan' False "" (pushChunk pending altTxt acc) after
                        Nothing ->
                            go allowLinks scan' False "" (pushChunk pending "!" acc) rest
        Just ('[', rest)
            | allowLinks ->
                case parseWikiLinkAtWithMax 255 txt of
                    Just (wl, afterWl) ->
                        let displayTxt :: Text
                            displayTxt = fromMaybe wl.wikiTargetTitle wl.wikiDisplayLabel
                        in  go allowLinks scan False "" (pushChunk pending displayTxt acc) afterWl
                    Nothing ->
                        let (scan', mParsed) = parseBracketAndParen scan txt
                        in  case mParsed of
                                Just (labelTxt, after) ->
                                    let rendered :: Text
                                        rendered = stripWithLinks False labelTxt
                                    in  go allowLinks scan' False "" (pushChunk pending rendered acc) after
                                Nothing ->
                                    go allowLinks scan' False "" (pushChunk pending "[" acc) rest
        Just ('`', _) ->
            let (ticks, afterTicks) = Txt.span (== '`') txt
                tickLen :: Int
                tickLen = Txt.length ticks
            in  if IntSet.member tickLen scan.failedTicks
                    then go allowLinks scan False "" (pushChunk pending ticks acc) afterTicks
                    else case findClosingTicks ticks afterTicks of
                        Just (inside, afterClose) ->
                            let cleaned :: Text
                                cleaned = stripSingleCodePadding inside
                            in  go allowLinks scan False "" (pushChunk pending cleaned acc) afterClose
                        Nothing ->
                            let scan' :: SlugScanState
                                scan' = scan { failedTicks = IntSet.insert tickLen scan.failedTicks }
                            in  go allowLinks scan' False "" (pushChunk pending ticks acc) afterTicks
        Just (ch, rest)
            | ch == '*' || ch == '_' || ch == '~' ->
                case nextDelimCandidate prevAsciiAlnum txt of
                    Just (delim, isUnderscore, afterOpen) ->
                        if Set.member delim scan.failedDelims
                            then go allowLinks scan False "" (pushChunk pending delim acc) afterOpen
                            else case matchDelim scan.failedTicks delim isUnderscore afterOpen of
                                SlugDelimMatched inner afterClose ->
                                    let renderedInner :: Text
                                        renderedInner = stripWithLinks allowLinks inner
                                    in  go allowLinks scan False "" (pushChunk pending renderedInner acc) afterClose
                                SlugDelimRejectedEarly ->
                                    go allowLinks scan False "" (pushChunk pending delim acc) afterOpen
                                SlugDelimUnclosedEof ->
                                    let scan' :: SlugScanState
                                        scan' = scan { failedDelims = Set.insert delim scan.failedDelims }
                                    in  go allowLinks scan' False "" (pushChunk pending delim acc) afterOpen
                    Nothing ->
                        go allowLinks scan False "" (pushChunk pending (Txt.singleton ch) acc) rest
        Just ('《', rest)
            | Txt.isPrefixOf "《《" txt ->
                if scan.noMoreCloseBouten
                    then go allowLinks scan False "" (pushChunk pending "《《" acc) (Txt.drop 2 txt)
                    else case matchBoutenAt txt of
                        MatchFound body afterClose ->
                            go allowLinks scan False "" (pushChunk pending body acc) afterClose
                        MatchRejected ->
                            go allowLinks scan False "" (pushChunk pending "《《" acc) (Txt.drop 2 txt)
                        MatchUnclosedEof ->
                            let scan' :: SlugScanState
                                scan' = scan { noMoreCloseBouten = True }
                            in  go allowLinks scan' False "" (pushChunk pending "《《" acc) (Txt.drop 2 txt)
            | otherwise ->
                if scan.noMoreCloseRubyAngle
                    then go allowLinks scan False "" (pushChunk pending "《" acc) rest
                    else case matchKanjiShorthandRubyAt pending txt of
                        MatchFound (prefixBeforeKanji, kanjiBase, _reading) afterClose ->
                            go allowLinks scan False "" (pushChunk prefixBeforeKanji kanjiBase acc) afterClose
                        MatchRejected ->
                            go allowLinks scan False "" (pushChunk pending "《" acc) rest
                        MatchUnclosedEof ->
                            let scan' :: SlugScanState
                                scan' = scan { noMoreCloseRubyAngle = True }
                            in  go allowLinks scan' False "" (pushChunk pending "《" acc) rest
        Just (opener, restAfterOpener)
            | opener == '｜' || opener == '|' ->
                case matchAozoraEscapeAt txt of
                    Just (literalAngle, afterEsc) ->
                        go allowLinks scan False "" (pushChunk pending literalAngle acc) afterEsc
                    Nothing
                        | scan.noMoreCloseRubyAngle ->
                            go allowLinks scan False "" (pushChunk pending (Txt.singleton opener) acc) restAfterOpener
                        | otherwise ->
                            case matchExplicitAozoraRubyAt txt of
                                MatchFound (base, _reading) afterClose ->
                                    go allowLinks scan False "" (pushChunk pending base acc) afterClose
                                MatchRejected ->
                                    go allowLinks scan False "" (pushChunk pending (Txt.singleton opener) acc) restAfterOpener
                                MatchUnclosedEof ->
                                    let scan' :: SlugScanState
                                        scan' = scan { noMoreCloseRubyAngle = True }
                                    in  go allowLinks scan' False "" (pushChunk pending (Txt.singleton opener) acc) restAfterOpener
        Just ('{', restAfterBrace) ->
            if scan.noMoreCloseBrace
                then go allowLinks scan False "" (pushChunk pending "{" acc) restAfterBrace
                else case matchBraceRubyAt txt of
                    MatchFound (base, _reading) afterClose ->
                        go allowLinks scan False "" (pushChunk pending base acc) afterClose
                    MatchRejected ->
                        go allowLinks scan False "" (pushChunk pending "{" acc) restAfterBrace
                    MatchUnclosedEof ->
                        let scan' :: SlugScanState
                            scan' = scan { noMoreCloseBrace = True }
                        in  go allowLinks scan' False "" (pushChunk pending "{" acc) restAfterBrace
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
                        in  go allowLinks scan (endsWithAsciiAlnum seg) keepTail (flushHead : acc) remTxt
                    else
                        go allowLinks scan (endsWithAsciiAlnum seg) nextPending acc remTxt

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

    matchDelim :: IntSet -> Text -> Bool -> Text -> SlugDelimResult
    matchDelim knownFailedTicks delim isUnderscore body =
        case Txt.uncons body of
            Just (c, _) | not (Char.isSpace c) -> findClose knownFailedTicks False Nothing False False [] body
            _                                  -> SlugDelimRejectedEarly
      where
        delimLen :: Int
        delimLen = Txt.length delim

        delimChar :: Char
        delimChar = maybe '*' fst (Txt.uncons delim)

        complementaryLen :: Int
        complementaryLen = if delimLen == 1 then 2 else 1

        finalizeFallback :: Maybe ([Text], Text) -> SlugDelimResult
        finalizeFallback Nothing               = SlugDelimUnclosedEof
        finalizeFallback (Just (fAcc, fAfter)) = SlugDelimMatched (Txt.concat (reverse fAcc)) fAfter

        pushBodyChunk :: Bool -> Bool -> [Text] -> Text -> (Bool, Bool, [Text])
        pushBodyChunk hasAny prevSpace acc chunk
            | Txt.null chunk = (hasAny, prevSpace, acc)
            | otherwise      =
                let endsSp :: Bool
                    endsSp = maybe False (Char.isSpace . snd) (Txt.unsnoc chunk)
                in  (True, endsSp, chunk : acc)

        findClose :: IntSet -> Bool -> Maybe ([Text], Text) -> Bool -> Bool -> [Text] -> Text -> SlugDelimResult
        findClose _ _ fallback _ _ _ remTxt | Txt.null remTxt = finalizeFallback fallback
        findClose localFailedTicks innerNested fallback hasContent endsWithSpace acc remTxt = case Txt.uncons remTxt of
            Nothing -> finalizeFallback fallback
            Just ('\\', afterSlash) -> case Txt.uncons afterSlash of
                Just (c, rest2) ->
                    let (hc, es, acc1) = pushBodyChunk hasContent endsWithSpace acc (Txt.pack ['\\', c])
                    in  findClose localFailedTicks innerNested fallback hc es acc1 rest2
                Nothing -> finalizeFallback fallback
            Just ('`', _) ->
                let (ticks, afterTicks) = Txt.span (== '`') remTxt
                    tLen :: Int
                    tLen = Txt.length ticks
                in  if IntSet.member tLen localFailedTicks
                        then
                            let (hc, es, acc1) = pushBodyChunk hasContent endsWithSpace acc ticks
                            in  findClose localFailedTicks innerNested fallback hc es acc1 afterTicks
                        else case findClosingTicks ticks afterTicks of
                            Just (inside, afterClose) ->
                                let (hc1, es1, acc1) = pushBodyChunk hasContent endsWithSpace acc ticks
                                    (hc2, es2, acc2) = pushBodyChunk hc1 es1 acc1 (inside <> ticks)
                                in  findClose localFailedTicks innerNested fallback hc2 es2 acc2 afterClose
                            Nothing ->
                                let (hc, es, acc1) = pushBodyChunk hasContent endsWithSpace acc ticks
                                    nextFailed :: IntSet
                                    nextFailed = IntSet.insert tLen localFailedTicks
                                in  findClose nextFailed innerNested fallback hc es acc1 afterTicks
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
                            then SlugDelimMatched (Txt.concat (reverse acc)) afterRun
                            else if innerNested && runLen >= delimLen + complementaryLen && canCloseWith (Txt.drop (delimLen + complementaryLen) remTxt)
                                then
                                    let innerClose :: Text
                                        innerClose = Txt.take complementaryLen run
                                        leftover :: Text
                                        leftover = Txt.drop (delimLen + complementaryLen) run
                                    in  SlugDelimMatched (Txt.concat (reverse (innerClose : acc))) (leftover <> afterRun)
                                else if delimLen <= 2 && runLen == complementaryLen
                                    then
                                        let canFlip :: Bool
                                            canFlip =
                                                if innerNested
                                                    then not endsWithSpace
                                                    else maybe False (not . Char.isSpace . fst) (Txt.uncons afterRun)
                                            nextNested :: Bool
                                            nextNested = if canFlip then not innerNested else innerNested
                                            (hc, es, acc1) = pushBodyChunk hasContent endsWithSpace acc run
                                        in  findClose localFailedTicks nextNested nextFallback hc es acc1 afterRun
                                    else if not innerNested && runLen > delimLen && canCloseWith afterCloseExact
                                        then
                                            let extraRun :: Text
                                                extraRun = Txt.drop delimLen run
                                            in  SlugDelimMatched (Txt.concat (reverse acc)) (extraRun <> afterRun)
                                        else
                                            let (hc, es, acc1) = pushBodyChunk hasContent endsWithSpace acc run
                                            in  findClose localFailedTicks innerNested nextFallback hc es acc1 afterRun
                | otherwise ->
                    let (plain, rest2) = Txt.break (\ ch -> ch == '\\' || ch == '`' || ch == delimChar) rest
                        (hc, es, acc1) = pushBodyChunk hasContent endsWithSpace acc (Txt.cons c plain)
                    in  findClose localFailedTicks innerNested fallback hc es acc1 rest2

    -- ネストした [] (例: [![Logo](logo.png)](url))・バランスの取れた ()・オプションタイトル付き URL に対応する。
    -- Client.Markdown.parseBracketAndParen と同じく無効なリンク先 (@[foo](bar baz)@ 等) はリンクとして消費しない。
    parseBracketAndParen :: SlugScanState -> Text -> (SlugScanState, Maybe (Text, Text))
    parseBracketAndParen scan raw =
        case IntMap.lookup (TxtForeign.lengthWord8 raw) scan.bracketMatches of
            Nothing -> (scan, Nothing)
            Just (label, afterCloseBracket) ->
                let openParenKey :: Int
                    openParenKey = TxtForeign.lengthWord8 afterCloseBracket
                in  case IntMap.lookup openParenKey scan.parenMatches of
                        Nothing -> (scan, Nothing)
                        Just (rawInside, afterCloseParen) ->
                            let (scan', mDest) = extractLinkDestination scan (openParenKey - 1) rawInside
                            in  case mDest of
                                    Nothing -> (scan', Nothing)
                                    Just _  -> (scan', Just (label, afterCloseParen))

    extractLinkDestination :: SlugScanState -> Int -> Text -> (SlugScanState, Maybe Text)
    extractLinkDestination scan rawStartKey raw =
        let strippedStart :: Text
            strippedStart = Txt.stripStart raw
            leadingBytes :: Int
            leadingBytes = TxtForeign.lengthWord8 raw - TxtForeign.lengthWord8 strippedStart
            trimmed :: Text
            trimmed = Txt.stripEnd strippedStart
            trimmedStartKey :: Int
            trimmedStartKey = rawStartKey - leadingBytes
            trimmedEndKey :: Int
            trimmedEndKey = trimmedStartKey - TxtForeign.lengthWord8 trimmed
        in  case Txt.uncons trimmed of
                Nothing -> (scan, Nothing)
                Just ('<', afterLt) ->
                    let afterLtKey :: Int
                        afterLtKey = trimmedStartKey - 1
                    in  case scan.nextGtWatermark of
                            Just (wmStart, wmGt)
                                | wmStart >= afterLtKey && afterLtKey > wmGt ->
                                    if wmGt <= trimmedEndKey
                                        then (scan, Nothing)
                                        else
                                            let destBytes :: Int
                                                destBytes = afterLtKey - wmGt
                                                dest :: Text
                                                dest = TxtForeign.takeWord8 (fromIntegral destBytes) afterLt
                                                afterGt :: Text
                                                afterGt = TxtForeign.dropWord8 (fromIntegral (destBytes + 1)) afterLt
                                            in  if isValidOptionalTitle (Txt.strip afterGt)
                                                    then (scan, Just dest)
                                                    else (scan, Nothing)
                            _ ->
                                let (dest, rest) = Txt.break (== '>') afterLt
                                    gtKey :: Int
                                    gtKey = afterLtKey - TxtForeign.lengthWord8 dest
                                    scan' :: SlugScanState
                                    scan' = scan { nextGtWatermark = Just (afterLtKey, gtKey) }
                                in  case Txt.uncons rest of
                                        Just ('>', afterGt)
                                            | isValidOptionalTitle (Txt.strip afterGt) -> (scan', Just dest)
                                        _ -> (scan', Nothing)
                _ ->
                    let (scan', dest, afterSpace) =
                            case scan.nextSpaceWatermark of
                                Just (wmStart, wmSpace, wmNonSpace)
                                    | wmStart >= trimmedStartKey && trimmedStartKey > wmSpace ->
                                        if wmSpace <= trimmedEndKey
                                            then (scan, trimmed, "")
                                            else
                                                let destBytes :: Int
                                                    destBytes = trimmedStartKey - wmSpace
                                                    d :: Text
                                                    d = TxtForeign.takeWord8 (fromIntegral destBytes) trimmed
                                                    a :: Text
                                                    a = if wmNonSpace <= trimmedEndKey
                                                            then ""
                                                            else TxtForeign.dropWord8 (fromIntegral (trimmedStartKey - wmNonSpace)) trimmed
                                                in  (scan, d, a)
                                _ ->
                                    let (d, rest) = Txt.break Char.isSpace trimmed
                                        spaceKey :: Int
                                        spaceKey = trimmedStartKey - TxtForeign.lengthWord8 d
                                        afterLead :: Text
                                        afterLead = Txt.stripStart rest
                                        nonSpaceKey :: Int
                                        nonSpaceKey = spaceKey - (TxtForeign.lengthWord8 rest - TxtForeign.lengthWord8 afterLead)
                                        scanNext :: SlugScanState
                                        scanNext = scan { nextSpaceWatermark = Just (trimmedStartKey, spaceKey, nonSpaceKey) }
                                    in  (scanNext, d, afterLead)
                    in  if Txt.null dest || not (isValidOptionalTitle afterSpace)
                            then (scan', Nothing)
                            else (scan', Just dest)
      where
        isValidOptionalTitle :: Text -> Bool
        isValidOptionalTitle t
            | Txt.null t                                                                    = True
            | Txt.compareLength t 2 /= LT && Txt.isPrefixOf "\"" t && Txt.isSuffixOf "\"" t = True
            | Txt.compareLength t 2 /= LT && Txt.isPrefixOf "'"  t && Txt.isSuffixOf "'"  t = True
            | Txt.compareLength t 2 /= LT && Txt.isPrefixOf "("  t && Txt.isSuffixOf ")"  t = True
            | otherwise                                                                     = False
