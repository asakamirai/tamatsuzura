{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | Markdown インライン記法・ルビ・傍点・Wiki リンク・参照リンク・脚注参照の純粋パーサ。
-- 未閉鎖記号による最悪 O(N^2) 再走査を抑えるスキャン状態を持ち、任意入力を O(N) で安全に処理する。
module TamaTsuzura.Client.Markdown.Parser.Inline
    ( -- * パース環境と公開インラインパーサ
      InlineParseEnv(..)
    , emptyInlineParseEnv
    , parseInlines
    , parseInlinesWithEnv
    , parsePlainTextInlines
      -- * ブロックパーサ共有補助関数
    , normalizeRefLabel
    , isValidFootnoteLabel
    , extractLinkDestAndTitle
    , splitBalanced
    ) where

import qualified Data.Char                           as Char
import           Data.IntSet                         (IntSet)
import qualified Data.IntSet                         as IntSet
import           Data.Map.Strict                     (Map)
import qualified Data.Map.Strict                     as Map
import           Data.Set                            (Set)
import qualified Data.Set                            as Set
import           Data.Text                           (Text)
import qualified Data.Text                           as Txt
import           TamaTsuzura.Client.Markdown.Ast
    ( MarkdownInline(..)
    , SafeUrl
    , mkSafeUrl
    )
import           TamaTsuzura.Common.DocLink
    ( ParsedWikiLink(..)
    , parseWikiLinkAt
    )
import           TamaTsuzura.Common.Markdown.Inline  (stripSingleCodePadding)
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

-- | インラインパース時に参照リンク定義および脚注定義ラベル集合を引き継ぐ環境。
data InlineParseEnv = InlineParseEnv
    { refLinks     :: !(Map Text (SafeUrl, Maybe Text))
      -- ^ 正規化済みラベルから安全なリンク先・任意タイトルへの参照マップ
    , footnoteKeys :: !(Set Text)
      -- ^ 文書内で定義済みの脚注ラベル集合
    }

-- | 参照リンク・脚注定義を持たない空の 'InlineParseEnv'。
emptyInlineParseEnv :: InlineParseEnv
emptyInlineParseEnv = InlineParseEnv
    { refLinks     = Map.empty
    , footnoteKeys = Set.empty
    }

-- | 参照リンクラベルを CommonMark 互換で正規化（前後・連続空白畳み込み＋小文字化）する。
normalizeRefLabel :: Text -> Text
normalizeRefLabel = Txt.toLower . Txt.unwords . Txt.words

-- | 脚注ラベル (@[^label]@) として妥当な文字列（1〜64 文字・空白／制御文字／角括弧を含まない）か判定する。
isValidFootnoteLabel :: Text -> Bool
isValidFootnoteLabel t =
    let len :: Int
        len = Txt.length t
    in  len >= 1
            && len <= 64
            && Txt.all (\ c -> not (Char.isSpace c) && not (Char.isControl c) && c /= ']' && c /= '[') t

-- | プレーンテキスト 1 行からルビ・傍点のみを抽出し、Markdown 構文を解釈せず安全なインライン AST 列を返す。
parsePlainTextInlines :: Text -> [MarkdownInline]
parsePlainTextInlines src = mergeAdjacentText (go False False False "" src)
  where
    flushPlain :: Text -> [MarkdownInline] -> [MarkdownInline]
    flushPlain pending restNodes
        | Txt.null pending = restNodes
        | otherwise        = InlineText pending : restNodes

    go :: Bool -> Bool -> Bool -> Text -> Text -> [MarkdownInline]
    go _ _ _ pending remTxt | Txt.null remTxt = flushPlain pending []
    go noBouten noAngle noBrace pending remTxt = case Txt.uncons remTxt of
        Nothing -> flushPlain pending []
        Just (ch, rest)
            | ch == '\\' ->
                case Txt.uncons rest of
                    Just (escCh, afterEsc) | isRubyEscapeChar escCh ->
                        flushPlain pending (InlineText (Txt.singleton escCh) : go noBouten noAngle noBrace "" afterEsc)
                    _ ->
                        flushPlain pending (InlineText "\\" : go noBouten noAngle noBrace "" rest)
            | ch == '《' && Txt.isPrefixOf "《《" remTxt ->
                if noBouten
                    then flushPlain pending (InlineText "《《" : go True noAngle noBrace "" (Txt.drop 2 remTxt))
                    else case matchBoutenAt remTxt of
                        MatchFound body afterClose ->
                            flushPlain pending (InlineBouten body : go noBouten noAngle noBrace "" afterClose)
                        MatchRejected ->
                            flushPlain pending (InlineText "《《" : go noBouten noAngle noBrace "" (Txt.drop 2 remTxt))
                        MatchUnclosedEof ->
                            flushPlain pending (InlineText "《《" : go True noAngle noBrace "" (Txt.drop 2 remTxt))
            | ch == '《' ->
                if noAngle
                    then flushPlain pending (InlineText "《" : go noBouten True noBrace "" rest)
                    else case matchKanjiShorthandRubyAt pending remTxt of
                        MatchFound (prefixBeforeKanji, kanjiBase, reading) afterClose ->
                            flushPlain prefixBeforeKanji (InlineRuby kanjiBase reading : go noBouten noAngle noBrace "" afterClose)
                        MatchRejected ->
                            flushPlain pending (InlineText "《" : go noBouten noAngle noBrace "" rest)
                        MatchUnclosedEof ->
                            flushPlain pending (InlineText "《" : go noBouten True noBrace "" rest)
            | ch == '｜' || ch == '|' ->
                case matchAozoraEscapeAt remTxt of
                    Just (literalAngle, afterEsc) ->
                        flushPlain pending (InlineText literalAngle : go noBouten noAngle noBrace "" afterEsc)
                    Nothing
                        | noAngle ->
                            flushPlain pending (InlineText (Txt.singleton ch) : go noBouten True noBrace "" rest)
                        | otherwise ->
                            case matchExplicitAozoraRubyAt remTxt of
                                MatchFound (base, reading) afterClose ->
                                    flushPlain pending (InlineRuby base reading : go noBouten noAngle noBrace "" afterClose)
                                MatchRejected ->
                                    flushPlain pending (InlineText (Txt.singleton ch) : go noBouten noAngle noBrace "" rest)
                                MatchUnclosedEof ->
                                    flushPlain pending (InlineText (Txt.singleton ch) : go noBouten True noBrace "" rest)
            | ch == '{' ->
                if noBrace
                    then flushPlain pending (InlineText "{" : go noBouten noAngle True "" rest)
                    else case matchBraceRubyAt remTxt of
                        MatchFound (base, reading) afterClose ->
                            flushPlain pending (InlineRuby base reading : go noBouten noAngle noBrace "" afterClose)
                        MatchRejected ->
                            flushPlain pending (InlineText "{" : go noBouten noAngle noBrace "" rest)
                        MatchUnclosedEof ->
                            flushPlain pending (InlineText "{" : go noBouten noAngle True "" rest)
            | otherwise ->
                let (plain, remaining) = Txt.break isPlainRubySpecial rest
                    chunk :: Text
                    chunk = Txt.cons ch plain
                    nextPending :: Text
                    nextPending = pending <> chunk
                    keepLen :: Int
                    keepLen = maxRubyBaseLength + 1
                in  if Txt.compareLength nextPending 256 == GT
                        then
                            let keepTail :: Text
                                keepTail = Txt.takeEnd keepLen nextPending
                                flushHead :: Text
                                flushHead = Txt.dropEnd keepLen nextPending
                            in  flushPlain flushHead (go noBouten noAngle noBrace keepTail remaining)
                        else go noBouten noAngle noBrace nextPending remaining

    isPlainRubySpecial :: Char -> Bool
    isPlainRubySpecial c = c == '\\' || c == '《' || c == '｜' || c == '|' || c == '{'

-- | インラインスキャン中に終端まで未閉鎖と確定した記号および未閉鎖 '[' 位置を記録し、
-- 最悪 O(N^2) の再スキャン（連続バッククォート・未閉鎖強調・大量の未閉鎖 '[' 等）を O(N) へ抑える状態。
data InlineScanState = InlineScanState
    { failedTicks          :: !IntSet
    , failedDelims         :: !(Set Text)
    , unmatchedOpens       :: !IntSet
    , noMoreCloseBouten    :: !Bool
    , noMoreCloseRubyAngle :: !Bool
    , noMoreCloseBrace     :: !Bool
    }

data DelimScanResult
    = DelimMatched !Text !Text
    | DelimRejectedEarly
    | DelimUnclosedEof

-- | 文字列中のすべての未閉鎖 @[@ の文字オフセットを単一 O(N) スタック走査で収集する。
-- これにより @[[[[...a] ... [link](url)@ でも未閉鎖 @[@ を O(1) でスキップしつつ、
-- 後続の正常なリンクをドロップせずにパースできる。
computeUnmatchedOpenBrackets :: Text -> IntSet
computeUnmatchedOpenBrackets input
    | not (Txt.any (== '[') input) = IntSet.empty
    | otherwise                    = go (0 :: Int) [] input
  where
    go :: Int -> [Int] -> Text -> IntSet
    go pos stack remaining =
        let (skipped, rest) = Txt.break isBracketOrEscape remaining
            pos1 :: Int
            pos1 = pos + Txt.length skipped
        in  case Txt.uncons rest of
                Nothing -> IntSet.fromList stack
                Just ('\\', afterSlash) ->
                    case Txt.uncons afterSlash of
                        Nothing         -> IntSet.fromList stack
                        Just (_, rest2) -> go (pos1 + 2) stack rest2
                Just ('[', afterOpen) ->
                    go (pos1 + 1) (pos1 : stack) afterOpen
                Just (']', afterClose) ->
                    case stack of
                        (_ : xs) -> go (pos1 + 1) xs afterClose
                        []       -> go (pos1 + 1) [] afterClose
                Just (_, afterCh) ->
                    go (pos1 + 1) stack afterCh

    isBracketOrEscape :: Char -> Bool
    isBracketOrEscape c = c == '[' || c == ']' || c == '\\'

-- | 単一行 (または段落セグメント) のインライン Markdown 記法をパースする。
parseInlines :: Text -> [MarkdownInline]
parseInlines = parseInlinesWithEnv emptyInlineParseEnv True

-- | 参照リンク・脚注定義環境 ('InlineParseEnv') とリンク許可フラグを指定して
-- インライン Markdown 記法をパースする。
parseInlinesWithEnv :: InlineParseEnv -> Bool -> Text -> [MarkdownInline]
parseInlinesWithEnv pEnv allowLinks src = mergeAdjacentText (go initScan False 0 "" src)
  where
    initScan :: InlineScanState
    initScan = InlineScanState
        { failedTicks          = IntSet.empty
        , failedDelims         = Set.empty
        , unmatchedOpens       = computeUnmatchedOpenBrackets src
        , noMoreCloseBouten    = False
        , noMoreCloseRubyAngle = False
        , noMoreCloseBrace     = False
        }

    flushPending :: Text -> [MarkdownInline] -> [MarkdownInline]
    flushPending pending restNodes
        | Txt.null pending = restNodes
        | otherwise        = InlineText pending : restNodes

    go :: InlineScanState -> Bool -> Int -> Text -> Text -> [MarkdownInline]
    go _    _        _   pending txt | Txt.null txt = flushPending pending []
    go scan prevWord pos pending txt = case Txt.uncons txt of
        Nothing -> flushPending pending []
        Just (ch, rest)
            | ch == '\\' ->
                case Txt.uncons rest of
                    Just (escaped, afterEsc) | isEscapableChar escaped ->
                        flushPending pending (InlineText (Txt.singleton escaped) : go scan False (pos + 2) "" afterEsc)
                    _ ->
                        flushPending pending (InlineText "\\" : go scan False (pos + 1) "" rest)
            | ch == '`' ->
                let (ticks, afterTicks) = Txt.span (== '`') txt
                    tickLen :: Int
                    tickLen = Txt.length ticks
                in  if IntSet.member tickLen scan.failedTicks
                        then flushPending pending (InlineText ticks : go scan False (pos + tickLen) "" afterTicks)
                        else case parseInlineCodeRun tickLen afterTicks of
                            Just (codeText, afterCode) ->
                                let consumed :: Int
                                    consumed = Txt.length txt - Txt.length afterCode
                                in  flushPending pending (InlineCode codeText : go scan False (pos + consumed) "" afterCode)
                            Nothing ->
                                let scan' :: InlineScanState
                                    scan' = scan { failedTicks = IntSet.insert tickLen scan.failedTicks }
                                in  flushPending pending (InlineText ticks : go scan' False (pos + tickLen) "" afterTicks)
            | ch == '<' ->
                case parseAngleAutolink txt of
                    Just (safeUrl, labelTxt, afterAuto) ->
                        let consumed :: Int
                            consumed = Txt.length txt - Txt.length afterAuto
                        in  flushPending pending (InlineLink safeUrl Nothing [InlineText labelTxt] : go scan False (pos + consumed) "" afterAuto)
                    Nothing ->
                        flushPending pending (InlineText "<" : go scan False (pos + 1) "" rest)
            | not prevWord && (Txt.isPrefixOf "https://" txt || Txt.isPrefixOf "http://" txt) ->
                case parseBareAutolink txt of
                    Just (safeUrl, urlTxt, afterAuto) ->
                        let consumed :: Int
                            consumed = Txt.length txt - Txt.length afterAuto
                        in  flushPending pending (InlineLink safeUrl Nothing [InlineText urlTxt] : go scan False (pos + consumed) "" afterAuto)
                    Nothing ->
                        flushPending pending (InlineText (Txt.singleton ch) : go scan True (pos + 1) "" rest)
            | ch == '!' && Txt.isPrefixOf "[" rest ->
                if IntSet.member (pos + 1) scan.unmatchedOpens
                    then flushPending pending (InlineText "!" : go scan False (pos + 1) "" rest)
                    else case parseBracketAndParen rest of
                        Just (altText, urlRaw, mTitle, afterImg) ->
                            let consumed :: Int
                                consumed = Txt.length txt - Txt.length afterImg
                            in  case mkSafeUrl urlRaw of
                                    Just safeUrl -> flushPending pending (InlineImage safeUrl mTitle altText : go scan False (pos + consumed) "" afterImg)
                                    Nothing      -> flushPending pending (InlineText altText : go scan False (pos + consumed) "" afterImg)
                        Nothing ->
                            case parseReferenceBracket pEnv.refLinks rest of
                                Just (altText, safeUrl, mTitle, afterImg) ->
                                    let consumed :: Int
                                        consumed = Txt.length txt - Txt.length afterImg
                                    in  flushPending pending (InlineImage safeUrl mTitle altText : go scan False (pos + consumed) "" afterImg)
                                Nothing ->
                                    flushPending pending (InlineText "!" : go scan False (pos + 1) "" rest)
            | allowLinks && ch == '[' ->
                case parseWikiLinkAt txt of
                    Just (wl, afterWl) ->
                        let consumed :: Int
                            consumed = Txt.length txt - Txt.length afterWl
                        in  flushPending pending
                                (InlineWikiLink wl.wikiTargetTitle wl.wikiAnchor wl.wikiDisplayLabel
                                    : go scan False (pos + consumed) "" afterWl)
                    Nothing ->
                        if IntSet.member pos scan.unmatchedOpens
                            then flushPending pending (InlineText "[" : go scan False (pos + 1) "" rest)
                            else case parseFootnoteRef pEnv.footnoteKeys txt of
                                Just (fnLbl, afterFn) ->
                                    let consumed :: Int
                                        consumed = Txt.length txt - Txt.length afterFn
                                    in  flushPending pending (InlineFootnoteRef fnLbl 0 0 : go scan False (pos + consumed) "" afterFn)
                                Nothing ->
                                    case parseBracketAndParen txt of
                                        Just (labelText, urlRaw, mTitle, afterLink) ->
                                            let consumed :: Int
                                                consumed = Txt.length txt - Txt.length afterLink
                                                labelNodes :: [MarkdownInline]
                                                labelNodes = parseInlinesWithEnv pEnv False labelText
                                            in  case mkSafeUrl urlRaw of
                                                    Just safeUrl -> flushPending pending (InlineLink safeUrl mTitle labelNodes : go scan False (pos + consumed) "" afterLink)
                                                    Nothing      -> flushPending pending (labelNodes <> go scan False (pos + consumed) "" afterLink)
                                        Nothing ->
                                            case parseReferenceBracket pEnv.refLinks txt of
                                                Just (labelText, safeUrl, mTitle, afterLink) ->
                                                    let consumed :: Int
                                                        consumed = Txt.length txt - Txt.length afterLink
                                                        labelNodes :: [MarkdownInline]
                                                        labelNodes = parseInlinesWithEnv pEnv False labelText
                                                    in  flushPending pending (InlineLink safeUrl mTitle labelNodes : go scan False (pos + consumed) "" afterLink)
                                                Nothing ->
                                                    flushPending pending (InlineText "[" : go scan False (pos + 1) "" rest)
            | Txt.isPrefixOf "***" txt ->
                flushPending pending (handleDelim scan pos "***" False (Txt.drop 3 txt) (\ inner -> InlineStrong [InlineEmph (parseInlinesWithEnv pEnv allowLinks inner)]))
            | Txt.isPrefixOf "___" txt && not prevWord ->
                flushPending pending (handleDelim scan pos "___" True (Txt.drop 3 txt) (\ inner -> InlineStrong [InlineEmph (parseInlinesWithEnv pEnv allowLinks inner)]))
            | Txt.isPrefixOf "**" txt ->
                flushPending pending (handleDelim scan pos "**" False (Txt.drop 2 txt) (InlineStrong . parseInlinesWithEnv pEnv allowLinks))
            | Txt.isPrefixOf "__" txt && not prevWord ->
                flushPending pending (handleDelim scan pos "__" True (Txt.drop 2 txt) (InlineStrong . parseInlinesWithEnv pEnv allowLinks))
            | Txt.isPrefixOf "~~" txt ->
                flushPending pending (handleDelim scan pos "~~" False (Txt.drop 2 txt) (InlineStrike . parseInlinesWithEnv pEnv allowLinks))
            | ch == '*' ->
                flushPending pending (handleDelim scan pos "*" False rest (InlineEmph . parseInlinesWithEnv pEnv allowLinks))
            | ch == '_' && not prevWord ->
                flushPending pending (handleDelim scan pos "_" True rest (InlineEmph . parseInlinesWithEnv pEnv allowLinks))
            | ch == '《' && Txt.isPrefixOf "《《" txt ->
                if scan.noMoreCloseBouten
                    then flushPending pending (InlineText "《《" : go scan False (pos + 2) "" (Txt.drop 2 txt))
                    else case matchBoutenAt txt of
                        MatchFound body afterClose ->
                            let consumed :: Int
                                consumed = Txt.length body + 4
                            in  flushPending pending (InlineBouten body : go scan False (pos + consumed) "" afterClose)
                        MatchRejected ->
                            flushPending pending (InlineText "《《" : go scan False (pos + 2) "" (Txt.drop 2 txt))
                        MatchUnclosedEof ->
                            let scan' :: InlineScanState
                                scan' = scan { noMoreCloseBouten = True }
                            in  flushPending pending (InlineText "《《" : go scan' False (pos + 2) "" (Txt.drop 2 txt))
            | ch == '《' ->
                if scan.noMoreCloseRubyAngle
                    then flushPending pending (InlineText "《" : go scan False (pos + 1) "" rest)
                    else case matchKanjiShorthandRubyAt pending txt of
                        MatchFound (prefixBeforeKanji, kanjiBase, reading) afterClose ->
                            let consumed :: Int
                                consumed = Txt.length reading + 2
                            in  flushPending prefixBeforeKanji (InlineRuby kanjiBase reading : go scan False (pos + consumed) "" afterClose)
                        MatchRejected ->
                            flushPending pending (InlineText "《" : go scan False (pos + 1) "" rest)
                        MatchUnclosedEof ->
                            let scan' :: InlineScanState
                                scan' = scan { noMoreCloseRubyAngle = True }
                            in  flushPending pending (InlineText "《" : go scan' False (pos + 1) "" rest)
            | ch == '｜' || ch == '|' ->
                case matchAozoraEscapeAt txt of
                    Just (literalAngle, afterEsc) ->
                        let consumed :: Int
                            consumed = Txt.length literalAngle + 1
                        in  flushPending pending (InlineText literalAngle : go scan False (pos + consumed) "" afterEsc)
                    Nothing
                        | scan.noMoreCloseRubyAngle ->
                            flushPending pending (InlineText (Txt.singleton ch) : go scan False (pos + 1) "" rest)
                        | otherwise ->
                            case matchExplicitAozoraRubyAt txt of
                                MatchFound (base, reading) afterClose ->
                                    let consumed :: Int
                                        consumed = Txt.length base + Txt.length reading + 3
                                    in  flushPending pending (InlineRuby base reading : go scan False (pos + consumed) "" afterClose)
                                MatchRejected ->
                                    flushPending pending (InlineText (Txt.singleton ch) : go scan False (pos + 1) "" rest)
                                MatchUnclosedEof ->
                                    let scan' :: InlineScanState
                                        scan' = scan { noMoreCloseRubyAngle = True }
                                    in  flushPending pending (InlineText (Txt.singleton ch) : go scan' False (pos + 1) "" rest)
            | ch == '{' ->
                if scan.noMoreCloseBrace
                    then flushPending pending (InlineText "{" : go scan False (pos + 1) "" rest)
                    else case matchBraceRubyAt txt of
                        MatchFound (base, reading) afterClose ->
                            let consumed :: Int
                                consumed = Txt.length base + Txt.length reading + 3
                            in  flushPending pending (InlineRuby base reading : go scan False (pos + consumed) "" afterClose)
                        MatchRejected ->
                            flushPending pending (InlineText "{" : go scan False (pos + 1) "" rest)
                        MatchUnclosedEof ->
                            let scan' :: InlineScanState
                                scan' = scan { noMoreCloseBrace = True }
                            in  flushPending pending (InlineText "{" : go scan' False (pos + 1) "" rest)
            | otherwise ->
                let (plain, remaining) = Txt.break isInlineSpecial rest
                    chunk :: Text
                    chunk = Txt.cons ch plain

                    endsWithWord :: Bool
                    endsWithWord = maybe False (isWordChar . snd) (Txt.unsnoc chunk)

                    nextPending :: Text
                    nextPending = pending <> chunk

                    keepLen :: Int
                    keepLen = maxRubyBaseLength + 1
                in  if Txt.compareLength nextPending 256 == GT
                        then
                            let keepTail :: Text
                                keepTail = Txt.takeEnd keepLen nextPending
                                flushHead :: Text
                                flushHead = Txt.dropEnd keepLen nextPending
                            in  InlineText flushHead : go scan endsWithWord (pos + Txt.length chunk) keepTail remaining
                        else
                            go scan endsWithWord (pos + Txt.length chunk) nextPending remaining

    handleDelim ::
           InlineScanState
        -> Int
        -> Text
        -> Bool
        -> Text
        -> (Text -> MarkdownInline)
        -> [MarkdownInline]
    handleDelim scan pos delim reqWord afterOpen buildNode =
        let dLen :: Int
            dLen = Txt.length delim
        in  if Set.member delim scan.failedDelims
                then InlineText delim : go scan False (pos + dLen) "" afterOpen
                else case parseDelimitedAfterOpen delim reqWord afterOpen of
                    DelimMatched inner after ->
                        let consumed :: Int
                            consumed = dLen + (Txt.length afterOpen - Txt.length after)
                        in  buildNode inner : go scan False (pos + consumed) "" after
                    DelimRejectedEarly ->
                        InlineText delim : go scan False (pos + dLen) "" afterOpen
                    DelimUnclosedEof ->
                        let scan' :: InlineScanState
                            scan' = scan { failedDelims = Set.insert delim scan.failedDelims }
                        in  InlineText delim : go scan' False (pos + dLen) "" afterOpen

    isInlineSpecial :: Char -> Bool
    isInlineSpecial c =
        c == '\\'
            || c == '`'
            || c == '*'
            || c == '_'
            || c == '~'
            || c == '['
            || c == '!'
            || c == '<'
            || c == 'h'
            || c == '《'
            || c == '｜'
            || c == '|'
            || c == '{'

    parseAngleAutolink :: Text -> Maybe (SafeUrl, Text, Text)
    parseAngleAutolink raw = do
        afterLt <- Txt.stripPrefix "<" raw
        let prefixLower :: Text
            prefixLower = Txt.toLower (Txt.take 8 afterLt)
        if not (Txt.isPrefixOf "https://" prefixLower || Txt.isPrefixOf "http://" prefixLower || Txt.isPrefixOf "mailto:" prefixLower)
            then Nothing
            else do
                let (inside, afterInside) = Txt.break (\ c -> c == '>' || c == '<' || Char.isSpace c) afterLt
                afterGt <- Txt.stripPrefix ">" afterInside
                if Txt.isPrefixOf "mailto:" prefixLower && Txt.length inside <= 7
                    then Nothing
                    else do
                        safe <- mkSafeUrl inside
                        let labelTxt :: Text
                            labelTxt =
                                if Txt.isPrefixOf "mailto:" prefixLower
                                    then Txt.drop 7 inside
                                    else inside
                        Just (safe, labelTxt, afterGt)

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

    -- ASCII 英数字のみを語中アンダースコア・裸 URL 境界の単語文字として扱い、
    -- 日本語文中の「日本語の_強調_です」や「詳細はhttps://example.comです」を正しく解釈する。
    isWordChar :: Char -> Bool
    isWordChar c = Char.isAscii c && Char.isAlphaNum c

    isEscapableChar :: Char -> Bool
    isEscapableChar c =
        (Char.isAscii c && (Char.isPunctuation c || Char.isSymbol c)) || isRubyEscapeChar c

parseInlineCodeRun :: Int -> Text -> Maybe (Text, Text)
parseInlineCodeRun tickLen afterOpen
    | tickLen <= 0 = Nothing
    | otherwise    = findExactClosingTicks tickLen [] afterOpen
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
                            then Just (stripSingleCodePadding (Txt.concat (reverse acc1)), afterRun)
                            else findExactClosingTicks targetLen (run : acc1) afterRun

-- | 区切り記号 (例: @**@, @_@) で囲まれたインライン区間を切り出す。
-- 各区切りヒット時に @Txt.concat (reverse acc)@ を反復しない O(n) 走査とし、
-- バックスラッシュエスケープ・インラインコードスパン内の記号・ネストされた強調を安全にスキップする。
-- @requireWordBoundary@ が 'True' の場合 (アンダースコア系)、閉じ記号の直後が英数字であれば
-- 語中アンダースコア (@snake_case_name@ 等) とみなし強調として解釈しない。
parseDelimitedAfterOpen :: Text -> Bool -> Text -> DelimScanResult
parseDelimitedAfterOpen delim requireWordBoundary afterOpen = case Txt.uncons afterOpen of
    Just (c, _) | not (Char.isSpace c) -> findClosingDelim False Nothing False False [] afterOpen
    _                                  -> DelimRejectedEarly
  where
    delimLen :: Int
    delimLen = Txt.length delim

    delimChar :: Char
    delimChar = maybe '*' fst (Txt.uncons delim)

    complementaryLen :: Int
    complementaryLen = if delimLen == 1 then 2 else 1

    finalizeFallback :: Maybe ([Text], Text) -> DelimScanResult
    finalizeFallback Nothing               = DelimUnclosedEof
    finalizeFallback (Just (fAcc, fAfter)) = DelimMatched (Txt.concat (reverse fAcc)) fAfter

    pushChunk :: Bool -> Bool -> [Text] -> Text -> (Bool, Bool, [Text])
    pushChunk hasAny prevSpace acc chunk
        | Txt.null chunk = (hasAny, prevSpace, acc)
        | otherwise =
            let endsSp :: Bool
                endsSp = maybe False (Char.isSpace . snd) (Txt.unsnoc chunk)
            in  (True, endsSp, chunk : acc)

    findClosingDelim ::
           Bool
        -> Maybe ([Text], Text)
        -> Bool
        -> Bool
        -> [Text]
        -> Text
        -> DelimScanResult
    findClosingDelim _ fallback _ _ _ remaining | Txt.null remaining = finalizeFallback fallback
    findClosingDelim innerNested fallback hasContent endsWithSpace acc remaining = case Txt.uncons remaining of
        Nothing -> finalizeFallback fallback
        Just ('\\', afterSlash) ->
            case Txt.uncons afterSlash of
                Nothing -> finalizeFallback fallback
                Just (escCh, rest2) ->
                    let (hc, es, acc1) = pushChunk hasContent endsWithSpace acc (Txt.pack ['\\', escCh])
                    in  findClosingDelim innerNested fallback hc es acc1 rest2
        Just ('`', _) ->
            let (ticks, afterOpenTicks) = Txt.span (== '`') remaining
                tLen :: Int
                tLen = Txt.length ticks
            in  case skipCodeSpan tLen [] afterOpenTicks of
                    Just (codeRaw, restAfterCode) ->
                        let (hc1, es1, acc1) = pushChunk hasContent endsWithSpace acc ticks
                            (hc2, es2, acc2) = pushChunk hc1 es1 acc1 codeRaw
                        in  findClosingDelim innerNested fallback hc2 es2 acc2 restAfterCode
                    Nothing ->
                        let (hc, es, acc1) = pushChunk hasContent endsWithSpace acc ticks
                        in  findClosingDelim innerNested fallback hc es acc1 afterOpenTicks
        Just (ch, rest)
            | ch == delimChar ->
                let (run, afterRun) = Txt.span (== delimChar) remaining
                    runLen :: Int
                    runLen = Txt.length run
                    afterCloseExact :: Text
                    afterCloseExact = Txt.drop delimLen remaining
                    followedByWord :: Text -> Bool
                    followedByWord remAfter = maybe False (\ (c, _) -> Char.isAscii c && Char.isAlphaNum c) (Txt.uncons remAfter)
                    canCloseWith :: Text -> Bool
                    canCloseWith remAfter =
                        hasContent
                            && not endsWithSpace
                            && not (requireWordBoundary && followedByWord remAfter)
                    nextFallback :: Maybe ([Text], Text)
                    nextFallback = case fallback of
                        Just _  -> fallback
                        Nothing
                            | runLen == delimLen && canCloseWith afterCloseExact -> Just (acc, afterRun)
                            | otherwise                                          -> Nothing
                in  if runLen == delimLen && not innerNested && canCloseWith afterCloseExact
                        then DelimMatched (Txt.concat (reverse acc)) afterRun
                        else if innerNested && runLen >= delimLen + complementaryLen && canCloseWith (Txt.drop (delimLen + complementaryLen) remaining)
                            then
                                let innerClose :: Text
                                    innerClose = Txt.take complementaryLen run
                                    leftover :: Text
                                    leftover = Txt.drop (delimLen + complementaryLen) run
                                in  DelimMatched (Txt.concat (reverse (innerClose : acc))) (leftover <> afterRun)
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
                                    in  findClosingDelim nextNested nextFallback hc es acc1 afterRun
                                else if not innerNested && runLen > delimLen && canCloseWith afterCloseExact
                                    then
                                        let extraRun :: Text
                                            extraRun = Txt.drop delimLen run
                                        in  DelimMatched (Txt.concat (reverse acc)) (extraRun <> afterRun)
                                    else
                                        let (hc, es, acc1) = pushChunk hasContent endsWithSpace acc run
                                        in  findClosingDelim innerNested nextFallback hc es acc1 afterRun
            | otherwise ->
                let (plain, nextRem) = Txt.break (\ c -> c == '\\' || c == '`' || c == delimChar) rest
                    (hc, es, acc1) = pushChunk hasContent endsWithSpace acc (Txt.cons ch plain)
                in  findClosingDelim innerNested fallback hc es acc1 nextRem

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
-- その直後が @(@ であれば対応する閉じ @)@ までを O(n) で抽出する。
-- リンク先 URL に加え、任意の @title@ 属性 (@"..."@ / @'...'@ / @(...)@) も返す。
parseBracketAndParen :: Text -> Maybe (Text, Text, Maybe Text, Text)
parseBracketAndParen txt = do
    afterOpenBracket <- Txt.stripPrefix "[" txt
    (label, afterCloseBracket) <- splitBalanced '[' ']' afterOpenBracket
    afterOpenParen <- Txt.stripPrefix "(" afterCloseBracket
    (rawInside, afterCloseParen) <- splitBalanced '(' ')' afterOpenParen
    (destUrl, mTitle) <- extractLinkDestAndTitle rawInside
    Just (label, destUrl, mTitle, afterCloseParen)

-- | 参照スタイルリンク／画像 (@[label][ref]@, @[label][]@, @[label]@) を定義マップから解決する。
parseReferenceBracket ::
       Map Text (SafeUrl, Maybe Text)
    -> Text
    -> Maybe (Text, SafeUrl, Maybe Text, Text)
parseReferenceBracket refMap txt
    | Map.null refMap = Nothing
    | otherwise = do
        afterOpen <- Txt.stripPrefix "[" txt
        (labelText, afterClose) <- splitBalanced '[' ']' afterOpen
        case Txt.stripPrefix "[" afterClose of
            Just afterOpen2 ->
                case splitBalanced '[' ']' afterOpen2 of
                    Just (refRaw, afterClose2) ->
                        let keyRaw :: Text
                            keyRaw = if Txt.null (Txt.strip refRaw) then labelText else refRaw
                        in  case Map.lookup (normalizeRefLabel keyRaw) refMap of
                                Just (safeUrl, mTitle) -> Just (labelText, safeUrl, mTitle, afterClose2)
                                Nothing                -> Nothing
                    Nothing ->
                        lookupShortcut labelText afterClose
            Nothing ->
                lookupShortcut labelText afterClose
  where
    lookupShortcut :: Text -> Text -> Maybe (Text, SafeUrl, Maybe Text, Text)
    lookupShortcut labelText afterClose =
        case Map.lookup (normalizeRefLabel labelText) refMap of
            Just (safeUrl, mTitle) -> Just (labelText, safeUrl, mTitle, afterClose)
            Nothing                -> Nothing

-- | 定義済みの脚注参照 (@[^label]@) を検出する。
parseFootnoteRef :: Set Text -> Text -> Maybe (Text, Text)
parseFootnoteRef fnKeys txt
    | Set.null fnKeys = Nothing
    | otherwise = do
        afterOpen <- Txt.stripPrefix "[^" txt
        let (lbl, rest) = Txt.break (\ c -> c == ']' || c == '[' || Char.isSpace c) afterOpen
        afterClose <- Txt.stripPrefix "]" rest
        if isValidFootnoteLabel lbl && Set.member lbl fnKeys
            then Just (lbl, afterClose)
            else Nothing

-- | リンク/画像の @(...)@ 内部または参照リンク定義行から URL と任意 @title@ を抽出する。
-- 山括弧形式 (@<https://...>@) および @"title"@ / @'title'@ / @(title)@ のエスケープ付きタイトルに対応する。
extractLinkDestAndTitle :: Text -> Maybe (Text, Maybe Text)
extractLinkDestAndTitle raw =
    let trimmed :: Text
        trimmed = Txt.strip raw
    in  case Txt.uncons trimmed of
            Nothing -> Nothing
            Just ('<', afterLt) ->
                let (dest, rest) = Txt.break (\ c -> c == '>' || c == '<' || c == '\n') afterLt
                in  case Txt.uncons rest of
                        Just ('>', afterGt) | not (Txt.null dest) -> do
                            mTitle <- parseOptionalLinkTitle (Txt.strip afterGt)
                            Just (dest, mTitle)
                        _ -> Nothing
            _ ->
                let (dest, rest) = Txt.break Char.isSpace trimmed
                in  if Txt.null dest
                        then Nothing
                        else do
                            mTitle <- parseOptionalLinkTitle (Txt.strip rest)
                            Just (dest, mTitle)
  where
    parseOptionalLinkTitle :: Text -> Maybe (Maybe Text)
    parseOptionalLinkTitle t
        | Txt.null t = Just Nothing
        | otherwise  = case Txt.uncons t of
            Just ('"', rest)  -> scanTitle '"' rest
            Just ('\'', rest) -> scanTitle '\'' rest
            Just ('(', rest)  -> scanTitle ')' rest
            _                 -> Nothing

    scanTitle :: Char -> Text -> Maybe (Maybe Text)
    scanTitle closeCh = goTitle []
      where
        goTitle :: [Text] -> Text -> Maybe (Maybe Text)
        goTitle acc remaining =
            let (plain, rest) = Txt.break (\ c -> c == closeCh || c == '\\') remaining
                acc1 :: [Text]
                acc1 = if Txt.null plain then acc else plain : acc
            in  case Txt.uncons rest of
                    Nothing -> Nothing
                    Just ('\\', afterSlash) ->
                        case Txt.uncons afterSlash of
                            Nothing -> Nothing
                            Just (escCh, rest2) ->
                                let chunk :: Text
                                    chunk =
                                        if Char.isAscii escCh && (Char.isPunctuation escCh || Char.isSymbol escCh)
                                            then Txt.singleton escCh
                                            else Txt.pack ['\\', escCh]
                                in  goTitle (chunk : acc1) rest2
                    Just (ch, afterClose)
                        | ch == closeCh ->
                            if Txt.null (Txt.strip afterClose)
                                then
                                    let titleTxt :: Text
                                        titleTxt = Txt.concat (reverse acc1)
                                    in  if Txt.null titleTxt
                                            then Just Nothing
                                            else Just (Just titleTxt)
                                else Nothing
                        | otherwise ->
                            goTitle (Txt.singleton ch : acc1) afterClose

-- | 開き/閉じ文字のネストを追跡しつつ O(n) で最初の対応閉じ文字までを分割する。
splitBalanced :: Char -> Char -> Text -> Maybe (Text, Text)
splitBalanced openCh closeCh = go (0 :: Int) []
  where
    go :: Int -> [Text] -> Text -> Maybe (Text, Text)
    go depth acc remaining =
        let (skipped, rest) = Txt.break isRelevant remaining
            acc1 :: [Text]
            acc1 = if Txt.null skipped then acc else skipped : acc
        in  case Txt.uncons rest of
                Nothing -> Nothing
                Just (ch, afterCh)
                    | ch == '\\' ->
                        case Txt.uncons afterCh of
                            Nothing             -> Nothing
                            Just (escCh, rest2) -> go depth (Txt.pack ['\\', escCh] : acc1) rest2
                    | ch == openCh ->
                        go (depth + 1) (Txt.singleton openCh : acc1) afterCh
                    | ch == closeCh && depth == 0 ->
                        Just (Txt.concat (reverse acc1), afterCh)
                    | ch == closeCh ->
                        go (depth - 1) (Txt.singleton closeCh : acc1) afterCh
                    | otherwise ->
                        go depth (Txt.singleton ch : acc1) afterCh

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
