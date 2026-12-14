{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 日本語文章・小説原稿向けの純粋な校正・診断（Lint）を行う同梱拡張 (M69 Phase 2)。
-- 括弧の対応漏れ、ら抜き言葉、文末連続、長文警告、表記揺れ、カスタム禁止・注意語を検出し、
-- CodeMirror 6 互換の UTF-16 範囲と任意の Quick Fix を 'ExtensionDiagnostic' として返す。
-- Markdown 文書では YAML Frontmatter・フェンスドコードブロック・インラインコード・URL・HTML コメントを保護する。
module TamaTsuzura.Extensions.JapaneseProseLint
    ( japaneseProseLintExtension
    , ProseLintOptions(..)
    , defaultProseLintOptions
    , lintJapaneseProse
    , lintJapaneseProseWithLocale
    , maxProseDiagnostics
    ) where

import qualified Data.Char                       as Char
import           Data.List                       (sortOn)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe, isNothing)
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           TamaTsuzura.Common.Document     (DocumentBody(..), DocumentFormat(..))
import           TamaTsuzura.Common.Ruby         (stripRubyText)
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId(..)
    , CommandName(..)
    , DiagnosticQuickFix(..)
    , DiagnosticRange(..)
    , DiagnosticSeverity(..)
    , Extension(..)
    , ExtensionCategory(..)
    , ExtensionCommand(..)
    , ExtensionContext(..)
    , ExtensionDiagnostic(..)
    , ExtensionId(..)
    , ExtensionMetadata(..)
    , ExtensionName(..)
    , ExtensionResult(..)
    , defaultExtensionCommand
    , defaultExtensionResult
    , defaultExtensionVersion
    , mkBoolParam
    , mkIntParam
    , mkTextParam
    , parseBoolParam
    , parseIntParam
    )
import           TamaTsuzura.Extensions.Internal
    ( FenceState
    , countBacktickRuns
    , formatCountEn
    , isClosingFence
    , isEnglishLocale
    , isThematicBreak
    , matchExactBacktickSpan
    , normalizeLineEndings
    , parseOpeningFence
    , splitLeadingFrontmatter
    )

-- | 1 回の校正実行で返す診断結果の最大件数（大規模文書での描画負荷を抑制）。
maxProseDiagnostics :: Int
maxProseDiagnostics = 200

-- | 日本語文章校正の設定オプション。
data ProseLintOptions = ProseLintOptions
    { maxSentenceChars      :: !Int
      -- ^ 長文警告のしきい値文字数 (40..500、既定 120)
    , maxConsecutiveEndings :: !Int
      -- ^ 同一文末連続の警告回数 (2..10、既定 3)
    , checkRanuki           :: !Bool
      -- ^ ら抜き言葉チェックを有効にするか (既定 'True')
    , checkVariants         :: !Bool
      -- ^ 表記揺れチェックを有効にするか (既定 'True')
    , customNgWords         :: ![Text]
      -- ^ カスタム禁止・注意語一覧 (最大 32 件)
    } deriving (Eq, Show)

-- | 既定の日本語文章校正オプション。
defaultProseLintOptions :: ProseLintOptions
defaultProseLintOptions = ProseLintOptions
    { maxSentenceChars      = 120
    , maxConsecutiveEndings = 3
    , checkRanuki           = True
    , checkVariants         = True
    , customNgWords         = []
    }

-- | 日本語文章の校正チェック・診断を提供する同梱拡張 (オプトイン既定無効)。
japaneseProseLintExtension :: Extension
japaneseProseLintExtension = Extension
    { metadata = ExtensionMetadata
        { extensionId    = ExtensionId "japanese-prose-lint"
        , name           = ExtensionName "日本語文章校正（Lint）"
        , description    = "括弧対応漏れ・ら抜き言葉・文末連続・長文警告・表記揺れ・カスタム注意語を検出し、波線表示と Quick Fix を提供します。"
        , version        = defaultExtensionVersion
        , category       = CategoryLint
        , defaultEnabled = False
        }
    , commands =
        [ (defaultExtensionCommand
            (CommandId "lint-japanese-prose")
            (CommandName "日本語文章を校正チェック")
            "本文全体を校正チェックし、括弧漏れ・ら抜き言葉・文末連続・長文・表記揺れ・カスタム注意語を診断パネルと波線で表示します。"
            False
            [ mkIntParam "max_sentence_chars" "長文警告の文字数しきい値" 120 (Just 40) (Just 500)
            , mkIntParam "max_consecutive_endings" "文末連続の警告回数" 3 (Just 2) (Just 10)
            , mkBoolParam "check_ranuki" "ら抜き言葉をチェック" True
            , mkBoolParam "check_variants" "表記揺れをチェック" True
            , mkTextParam "custom_ng_words" "カスタム注意語（カンマ区切り）" "" (Just "例: とても,非常に")
            ]
            (\ ctx ->
                let isEn :: Bool
                    isEn = isEnglishLocale ctx.locale

                    opts :: ProseLintOptions
                    opts = parseLintOptions ctx.params

                    diags :: [ExtensionDiagnostic]
                    diags = lintJapaneseProseWithLocale isEn opts ctx.format ctx.body

                    summaryTxt :: Text
                    summaryTxt = formatLintSummary isEn diags
                in  Right (defaultExtensionResult ctx.body)
                        { summary     = Just summaryTxt
                        , diagnostics = diags
                        }))
            { producesDiagnostics = True }
        ]
    , transformBuffer = id
    }
  where
    parseLintOptions :: Map.Map Text Text -> ProseLintOptions
    parseLintOptions params = ProseLintOptions
        { maxSentenceChars =
            parseIntParam (Just 40) (Just 500) 120 (fromMaybe "120" (Map.lookup "max_sentence_chars" params))
        , maxConsecutiveEndings =
            parseIntParam (Just 2) (Just 10) 3 (fromMaybe "3" (Map.lookup "max_consecutive_endings" params))
        , checkRanuki =
            parseBoolParam True (fromMaybe "true" (Map.lookup "check_ranuki" params))
        , checkVariants =
            parseBoolParam True (fromMaybe "true" (Map.lookup "check_variants" params))
        , customNgWords =
            parseCustomNgWords (fromMaybe "" (Map.lookup "custom_ng_words" params))
        }

    parseCustomNgWords :: Text -> [Text]
    parseCustomNgWords raw =
        let parts :: [Text]
            parts = Txt.split (\ c -> c == ',' || c == '、' || c == '\n') raw
            cleaned :: [Text]
            cleaned = filter (not . Txt.null) (map Txt.strip parts)
        in  take 32 (dedupList cleaned)

    dedupList :: Ord a => [a] -> [a]
    dedupList = go Set.empty
      where
        go :: Ord a => Set a -> [a] -> [a]
        go _ [] = []
        go seen (x : xs)
            | Set.member x seen = go seen xs
            | otherwise         = x : go (Set.insert x seen) xs

    formatLintSummary :: Bool -> [ExtensionDiagnostic] -> Text
    formatLintSummary isEn []
        | isEn      = "Lint complete: no issues found."
        | otherwise = "校正チェック完了: 問題は見つかりませんでした。"
    formatLintSummary isEn diags =
        let errCnt :: Int
            errCnt = length (filter (\ d -> d.severity == DiagError) diags)
            warnCnt :: Int
            warnCnt = length (filter (\ d -> d.severity == DiagWarning) diags)
            infoCnt :: Int
            infoCnt = length (filter (\ d -> d.severity == DiagInfo) diags)
        in  if isEn
                then "Lint complete: "
                    <> formatCountEn (length diags) "issue" "issues"
                    <> " ("
                    <> formatCountEn errCnt "error" "errors"
                    <> " / "
                    <> formatCountEn warnCnt "warning" "warnings"
                    <> " / "
                    <> Txt.pack (show infoCnt)
                    <> " info)"
                else "校正チェック完了: "
                    <> Txt.pack (show (length diags))
                    <> " 件の指摘（エラー "
                    <> Txt.pack (show errCnt)
                    <> " / 警告 "
                    <> Txt.pack (show warnCnt)
                    <> " / 情報 "
                    <> Txt.pack (show infoCnt)
                    <> "）"

-- =============================================================================
-- 行・保護区間解析（UTF-16 オフセットおよび 1 始まり行・列を厳密追跡）
-- =============================================================================

data ProseSegment = ProseSegment
    { segLine       :: !Int
    , segStartUtf16 :: !Int
    , segStartCol   :: !Int
    , segText       :: !Text
    } deriving (Eq, Show)

data IndexedLine = IndexedLine
    { ilLineNo     :: !Int
    , ilStartUtf16 :: !Int
    , ilText       :: !Text
    , ilSkipAll    :: !Bool
    , ilSkipProse  :: !Bool
    , ilSegments   :: ![ProseSegment]
    } deriving (Eq, Show)

-- | 本文全体へ日本語校正チェックを実行し、位置順（開始 UTF-16 オフセット昇順）に整列した診断一覧を返す（日本語メッセージ）。
lintJapaneseProse ::
       ProseLintOptions
    -> DocumentFormat
    -> DocumentBody
    -> [ExtensionDiagnostic]
lintJapaneseProse = lintJapaneseProseWithLocale False

-- | ロケール（@isEn == True@ で英語メッセージ）を指定して日本語校正チェックを実行する (M70 Phase 3)。
lintJapaneseProseWithLocale ::
       Bool
    -> ProseLintOptions
    -> DocumentFormat
    -> DocumentBody
    -> [ExtensionDiagnostic]
lintJapaneseProseWithLocale isEn opts fmt body =
    let normalized :: Text
        normalized = normalizeLineEndings (toText body)

        indexed :: [IndexedLine]
        indexed = buildIndexedLines (fmt == FormatMarkdown) normalized

        allSegments :: [ProseSegment]
        allSegments = concatMap (.ilSegments) (filter (not . (.ilSkipAll)) indexed)

        bracketDiags :: [ExtensionDiagnostic]
        bracketDiags = checkUnmatchedBrackets isEn allSegments

        ranukiDiags :: [ExtensionDiagnostic]
        ranukiDiags = if opts.checkRanuki then checkRanukiKotoba isEn allSegments else []

        sentenceDiags :: [ExtensionDiagnostic]
        sentenceDiags = checkParagraphSentences isEn opts indexed

        variantDiags :: [ExtensionDiagnostic]
        variantDiags = if opts.checkVariants then checkOrthographyVariants isEn allSegments else []

        ngWordDiags :: [ExtensionDiagnostic]
        ngWordDiags = checkCustomNgWords isEn opts.customNgWords allSegments

        combined :: [ExtensionDiagnostic]
        combined = bracketDiags <> ranukiDiags <> sentenceDiags <> variantDiags <> ngWordDiags
    in  take maxProseDiagnostics (sortOn (\ d -> (d.range.startUtf16, d.range.endUtf16, d.ruleId)) combined)

utf16Width :: Char -> Int
utf16Width ch = if Char.ord ch > 0xFFFF then 2 else 1

textUtf16Len :: Text -> Int
textUtf16Len = Txt.foldl' (\ acc ch -> acc + utf16Width ch) 0

buildIndexedLines :: Bool -> Text -> [IndexedLine]
buildIndexedLines isMd normalized =
    let rawLines :: [Text]
        rawLines = Txt.splitOn "\n" normalized

        fmSkipCount :: Int
        fmSkipCount =
            if isMd
                then case splitLeadingFrontmatter rawLines of
                    Just (fmLines, _) -> length fmLines
                    Nothing           -> 0
                else 0

        lastCommentCloseLine :: Int
        lastCommentCloseLine =
            if isMd
                then foldl' (\ best (ln, l) -> if "-->" `Txt.isInfixOf` l then ln else best) 0 (zip [1 :: Int ..] rawLines)
                else 0
    in  go 1 0 Nothing False fmSkipCount lastCommentCloseLine rawLines
  where
    go :: Int -> Int -> Maybe FenceState -> Bool -> Int -> Int -> [Text] -> [IndexedLine]
    go _ _ _ _ _ _ [] = []
    go !lnNo !u16Start mFence inHtmlComment fmRemain lastCloseLn (ln : rest) =
        let nextU16 :: Int
            nextU16 = u16Start + textUtf16Len ln + 1
        in  if fmRemain > 0
                then IndexedLine lnNo u16Start ln True True []
                    : go (lnNo + 1) nextU16 mFence inHtmlComment (fmRemain - 1) lastCloseLn rest
                else if isMd
                    then case mFence of
                        Just fence ->
                            let nextFence :: Maybe FenceState
                                nextFence = if isClosingFence fence ln then Nothing else Just fence
                            in  IndexedLine lnNo u16Start ln True True []
                                    : go (lnNo + 1) nextU16 nextFence inHtmlComment 0 lastCloseLn rest
                        Nothing -> case parseOpeningFence ln of
                            Just newFence ->
                                IndexedLine lnNo u16Start ln True True []
                                    : go (lnNo + 1) nextU16 (Just newFence) inHtmlComment 0 lastCloseLn rest
                            Nothing ->
                                let hasLaterClose :: Bool
                                    hasLaterClose = lnNo < lastCloseLn
                                    (nextInComment, segs) = extractMarkdownLineSegments lnNo u16Start inHtmlComment hasLaterClose ln
                                    skipProse :: Bool
                                    skipProse = isMarkdownStructuralLine ln || null segs
                                in  IndexedLine lnNo u16Start ln False skipProse segs
                                        : go (lnNo + 1) nextU16 Nothing nextInComment 0 lastCloseLn rest
                    else
                        let segs :: [ProseSegment]
                            segs = extractPlainLineSegments lnNo u16Start ln
                            skipProse :: Bool
                            skipProse = Txt.null (Txt.strip ln)
                        in  IndexedLine lnNo u16Start ln False skipProse segs
                                : go (lnNo + 1) nextU16 Nothing False 0 lastCloseLn rest

isMarkdownStructuralLine :: Text -> Bool
isMarkdownStructuralLine ln =
    let s :: Text
        s = Txt.strip ln
    in  Txt.null s
            || isThematicBreak ln
            || isAtxHeading s
            || isTableLine s
            || isBlockquoteLine s
            || isListLine s
            || isRefDefLine s
            || s == "[TOC]"
            || s == "[[_TOC_]]"
  where
    isAtxHeading :: Text -> Bool
    isAtxHeading t =
        let (hashes, afterH) = Txt.span (== '#') t
            hLen :: Int
            hLen = Txt.length hashes
        in  hLen >= 1 && hLen <= 6 && (Txt.null afterH || Txt.isPrefixOf " " afterH || Txt.isPrefixOf "\t" afterH)

    isTableLine :: Text -> Bool
    isTableLine t = Txt.isPrefixOf "|" t || (Txt.isInfixOf "|" t && Txt.all (\ c -> c `elem` ("|-: \t" :: String)) t)

    isBlockquoteLine :: Text -> Bool
    isBlockquoteLine = Txt.isPrefixOf ">"

    isListLine :: Text -> Bool
    isListLine t = case Txt.uncons t of
        Just (c, rest) | c == '-' || c == '*' || c == '+' ->
            Txt.isPrefixOf " " rest || Txt.isPrefixOf "\t" rest
        _ ->
            let (digits, afterD) = Txt.span Char.isDigit t
            in  not (Txt.null digits) && (Txt.isPrefixOf ". " afterD || Txt.isPrefixOf ") " afterD)

    isRefDefLine :: Text -> Bool
    isRefDefLine t = case Txt.stripPrefix "[" t of
        Nothing -> False
        Just afterOpen ->
            let (lbl, rest) = Txt.break (\ c -> c == ']' || c == '[') (Txt.take 256 afterOpen)
            in  not (Txt.null (Txt.strip lbl)) && Txt.isPrefixOf "]:" rest

extractPlainLineSegments :: Int -> Int -> Text -> [ProseSegment]
extractPlainLineSegments lnNo u16Start ln =
    snd (scanUnprotected False False lnNo u16Start 1 Map.empty [] ln)

extractMarkdownLineSegments :: Int -> Int -> Bool -> Bool -> Text -> (Bool, [ProseSegment])
extractMarkdownLineSegments lnNo u16Start inComment hasLaterClose ln
    | inComment =
        let (beforeClose, closeRest) = Txt.breakOn "-->" ln
        in  if Txt.null closeRest
                then (True, [])
                else
                    let skipped :: Text
                        skipped = beforeClose <> "-->"
                        afterClose :: Text
                        afterClose = Txt.drop 3 closeRest
                        nextU16 :: Int
                        nextU16 = u16Start + textUtf16Len skipped
                        nextCol :: Int
                        nextCol = 1 + Txt.length skipped
                    in  scanUnprotected True hasLaterClose lnNo nextU16 nextCol (countBacktickRuns afterClose) [] afterClose
    | otherwise =
        scanUnprotected True hasLaterClose lnNo u16Start 1 (countBacktickRuns ln) [] ln

scanUnprotected ::
       Bool
    -> Bool
    -> Int
    -> Int
    -> Int
    -> Map.Map Int Int
    -> [ProseSegment]
    -> Text
    -> (Bool, [ProseSegment])
scanUnprotected isMd hasLaterClose lnNo = go [] 0 0
  where
    flushBuf :: [Char] -> Int -> Int -> [ProseSegment] -> [ProseSegment]
    flushBuf [] _ _ acc = acc
    flushBuf revBuf segU16 segCol acc =
        ProseSegment lnNo segU16 segCol (Txt.pack (reverse revBuf)) : acc

    go ::
           [Char]
        -> Int
        -> Int
        -> Int
        -> Int
        -> Map.Map Int Int
        -> [ProseSegment]
        -> Text
        -> (Bool, [ProseSegment])
    go buf !bufU16 !bufCp !u16 !col !runs acc remTxt
        | Txt.null remTxt =
            (False, reverse (flushBuf buf (u16 - bufU16) (col - bufCp) acc))
        | isMd && Txt.isPrefixOf "`" remTxt =
            let (ticks, afterTicks) = Txt.span (== '`') remTxt
                tLen :: Int
                tLen = Txt.length ticks
                runsAfterOpen :: Map.Map Int Int
                runsAfterOpen = Map.adjust (\ n -> max 0 (n - 1)) tLen runs
            in  case matchExactBacktickSpan tLen runsAfterOpen afterTicks of
                    Just (codeBody, restAfter, nextRuns) ->
                        let acc1 :: [ProseSegment]
                            acc1 = flushBuf buf (u16 - bufU16) (col - bufCp) acc
                            skipped :: Text
                            skipped = ticks <> codeBody <> ticks
                        in  go [] 0 0 (u16 + textUtf16Len skipped) (col + Txt.length skipped) nextRuns acc1 restAfter
                    Nothing ->
                        go (reverse (Txt.unpack ticks) <> buf) (bufU16 + tLen) (bufCp + tLen) (u16 + tLen) (col + tLen) runsAfterOpen acc afterTicks
        | isMd && Txt.isPrefixOf "<!--" remTxt =
            let afterOpen :: Text
                afterOpen = Txt.drop 4 remTxt
                (beforeClose, closeRest) = Txt.breakOn "-->" afterOpen
            in  if Txt.null closeRest
                    then if hasLaterClose
                        then (True, reverse (flushBuf buf (u16 - bufU16) (col - bufCp) acc))
                        else go (reverse ("<!--" :: String) <> buf) (bufU16 + 4) (bufCp + 4) (u16 + 4) (col + 4) runs acc afterOpen
                    else
                        let acc1 :: [ProseSegment]
                            acc1 = flushBuf buf (u16 - bufU16) (col - bufCp) acc
                            skipped :: Text
                            skipped = "<!--" <> beforeClose <> "-->"
                            afterClose :: Text
                            afterClose = Txt.drop 3 closeRest
                        in  go [] 0 0 (u16 + textUtf16Len skipped) (col + Txt.length skipped) (decrementRuns skipped runs) acc1 afterClose
        | Txt.isPrefixOf "https://" remTxt || Txt.isPrefixOf "http://" remTxt =
            let (urlTxt, restAfter) = Txt.break isUrlStopChar remTxt
                acc1 :: [ProseSegment]
                acc1 = flushBuf buf (u16 - bufU16) (col - bufCp) acc
                nextRuns :: Map.Map Int Int
                nextRuns = if isMd then decrementRuns urlTxt runs else runs
            in  go [] 0 0 (u16 + textUtf16Len urlTxt) (col + Txt.length urlTxt) nextRuns acc1 restAfter
        | otherwise = case Txt.uncons remTxt of
            Nothing ->
                (False, reverse (flushBuf buf (u16 - bufU16) (col - bufCp) acc))
            Just (ch, restAfter) ->
                let w :: Int
                    w = utf16Width ch
                in  go (ch : buf) (bufU16 + w) (bufCp + 1) (u16 + w) (col + 1) runs acc restAfter

    decrementRuns :: Text -> Map.Map Int Int -> Map.Map Int Int
    decrementRuns skipped runsMap
        | Txt.any (== '`') skipped =
            Map.foldlWithKey' (\ m k n -> Map.adjust (\ cur -> max 0 (cur - n)) k m) runsMap (countBacktickRuns skipped)
        | otherwise = runsMap

    isUrlStopChar :: Char -> Bool
    isUrlStopChar ch =
        Char.isSpace ch
            || ch `elem` (">)]\"'`」』）】〉》、。" :: String)

-- =============================================================================
-- ルール 1: 括弧対応漏れ (unmatched-bracket, DiagError)
-- =============================================================================

bracketPairs :: [(Char, Char)]
bracketPairs =
    [ ('「', '」')
    , ('『', '』')
    , ('（', '）')
    , ('【', '】')
    , ('〈', '〉')
    , ('《', '》')
    ]

checkUnmatchedBrackets :: Bool -> [ProseSegment] -> [ExtensionDiagnostic]
checkUnmatchedBrackets isEn segs =
    let (finalStack, revErrors) = foldl' scanSeg ([], []) segs
        unclosedDiags :: [ExtensionDiagnostic]
        unclosedDiags = map mkUnclosedDiag (reverse finalStack)
    in  reverse revErrors <> unclosedDiags
  where
    mkUnclosedDiag :: (Char, Char, DiagnosticRange) -> ExtensionDiagnostic
    mkUnclosedDiag (openCh, closeCh, rng) = ExtensionDiagnostic
        { ruleId   = "unmatched-bracket"
        , severity = DiagError
        , range    = rng
        , message  =
            if isEn
                then "Missing closing bracket \"" <> Txt.singleton closeCh <> "\" for opening bracket \"" <> Txt.singleton openCh <> "\"."
                else "開き括弧「" <> Txt.singleton openCh <> "」に対応する閉じ括弧「" <> Txt.singleton closeCh <> "」が見つかりません。"
        , quickFix = Nothing
        }

    mkStrayCloseDiag :: Char -> DiagnosticRange -> ExtensionDiagnostic
    mkStrayCloseDiag closeCh rng = ExtensionDiagnostic
        { ruleId   = "unmatched-bracket"
        , severity = DiagError
        , range    = rng
        , message  =
            if isEn
                then "Unmatched closing bracket \"" <> Txt.singleton closeCh <> "\" without an opening bracket."
                else "対応する開き括弧のない閉じ括弧「" <> Txt.singleton closeCh <> "」があります。"
        , quickFix = Nothing
        }

    scanSeg ::
           ([(Char, Char, DiagnosticRange)], [ExtensionDiagnostic])
        -> ProseSegment
        -> ([(Char, Char, DiagnosticRange)], [ExtensionDiagnostic])
    scanSeg state seg = goChars state seg.segStartUtf16 seg.segStartCol seg.segText
      where
        goChars ::
               ([(Char, Char, DiagnosticRange)], [ExtensionDiagnostic])
            -> Int
            -> Int
            -> Text
            -> ([(Char, Char, DiagnosticRange)], [ExtensionDiagnostic])
        goChars acc !_ !_ txt | Txt.null txt = acc
        goChars (stk, errs) !u16 !col txt = case Txt.uncons txt of
            Nothing -> (stk, errs)
            Just (ch, rest) ->
                let w :: Int
                    w = utf16Width ch
                    rng :: DiagnosticRange
                    rng = DiagnosticRange u16 (u16 + w) seg.segLine col
                in  case lookup ch bracketPairs of
                        Just expectedClose ->
                            goChars ((ch, expectedClose, rng) : stk, errs) (u16 + w) (col + 1) rest
                        Nothing
                            | any (\ (_, cl) -> cl == ch) bracketPairs ->
                                let (nextStk, addedErrs) = matchCloser ch rng stk
                                in  goChars (nextStk, addedErrs <> errs) (u16 + w) (col + 1) rest
                            | otherwise ->
                                goChars (stk, errs) (u16 + w) (col + 1) rest

    matchCloser ::
           Char
        -> DiagnosticRange
        -> [(Char, Char, DiagnosticRange)]
        -> ([(Char, Char, DiagnosticRange)], [ExtensionDiagnostic])
    matchCloser closeCh rng stk =
        let (unmatchedInner, restStk) = break (\ (_, expected, _) -> expected == closeCh) stk
        in  case restStk of
                [] -> (stk, [mkStrayCloseDiag closeCh rng])
                (_ : remaining) ->
                    (remaining, map mkUnclosedDiag unmatchedInner)

-- =============================================================================
-- ルール 2: ら抜き言葉 (ranuki-kotoba, DiagWarning + Quick Fix)
-- =============================================================================

ranukiStems :: [Text]
ranukiStems =
    [ "食べ"
    , "考え"
    , "起き"
    , "決め"
    , "調べ"
    , "覚え"
    , "開け"
    , "閉じ"
    , "逃げ"
    , "信じ"
    , "感じ"
    , "生き"
    , "止め"
    , "続け"
    , "捨て"
    , "変え"
    , "答え"
    , "見"
    , "出"
    , "寝"
    , "着"
    , "来"
    ]

-- | 仮定形（「見れば」「食べれば」）は標準日本語のため除外し、可能形のら抜き活用のみを検出する。
ranukiInflections :: [Text]
ranukiInflections =
    [ "る"
    , "た"
    , "て"
    , "ない"
    , "なく"
    , "なかっ"
    , "ず"
    , "ます"
    , "まし"
    , "ませ"
    ]

checkRanukiKotoba :: Bool -> [ProseSegment] -> [ExtensionDiagnostic]
checkRanukiKotoba isEn = concatMap scanSegment
  where
    scanSegment :: ProseSegment -> [ExtensionDiagnostic]
    scanSegment seg = go seg.segStartUtf16 seg.segStartCol seg.segText
      where
        go :: Int -> Int -> Text -> [ExtensionDiagnostic]
        go !_ !_ remTxt | Txt.null remTxt = []
        go !u16 !col remTxt =
            case matchRanukiAt remTxt of
                Just (matchedTxt, fixedTxt) ->
                    let mU16 :: Int
                        mU16 = textUtf16Len matchedTxt
                        mCp :: Int
                        mCp = Txt.length matchedTxt
                        diag :: ExtensionDiagnostic
                        diag = ExtensionDiagnostic
                            { ruleId   = "ranuki-kotoba"
                            , severity = DiagWarning
                            , range    = DiagnosticRange u16 (u16 + mU16) seg.segLine col
                            , message  =
                                if isEn
                                    then "Possible ra-nuki verb form (\"" <> matchedTxt <> "\" -> \"" <> fixedTxt <> "\")."
                                    else "ら抜き言葉の可能性があります（「" <> matchedTxt <> "」→「" <> fixedTxt <> "」）。"
                            , quickFix = Just DiagnosticQuickFix
                                { fixTitle    = if isEn then "Replace with \"" <> fixedTxt <> "\"" else "「" <> fixedTxt <> "」へ修正"
                                , replacement = fixedTxt
                                }
                            }
                    in  diag : go (u16 + mU16) (col + mCp) (Txt.drop mCp remTxt)
                Nothing -> case Txt.uncons remTxt of
                    Nothing         -> []
                    Just (ch, rest) -> go (u16 + utf16Width ch) (col + 1) rest

    matchRanukiAt :: Text -> Maybe (Text, Text)
    matchRanukiAt txt = goStems ranukiStems
      where
        goStems :: [Text] -> Maybe (Text, Text)
        goStems [] = Nothing
        goStems (stem : more) =
            case Txt.stripPrefix (stem <> "れ") txt of
                Just afterRe ->
                    case firstPrefix ranukiInflections afterRe of
                        Just infl -> Just (stem <> "れ" <> infl, stem <> "られ" <> infl)
                        Nothing   -> goStems more
                Nothing -> goStems more

    firstPrefix :: [Text] -> Text -> Maybe Text
    firstPrefix [] _ = Nothing
    firstPrefix (p : ps) t
        | Txt.isPrefixOf p t = Just p
        | otherwise          = firstPrefix ps t

-- =============================================================================
-- ルール 3 & 4: 文末連続 (repeated-sentence-ending) ・ 長文警告 (long-sentence)
-- =============================================================================

data SentenceSpan = SentenceSpan
    { ssStartLine  :: !Int
    , ssStartCol   :: !Int
    , ssStartUtf16 :: !Int
    , ssEndUtf16   :: !Int
    , ssText       :: !Text
    , ssHasKuten   :: !Bool
    , ssEndLine    :: !Int
    , ssEndCol     :: !Int
    } deriving (Eq, Show)

sentenceEndingClasses :: [Text]
sentenceEndingClasses =
    [ "だった"
    , "ている"
    , "ていた"
    , "でした"
    , "ました"
    , "です"
    , "ます"
    , "ない"
    , "た"
    , "だ"
    ]

checkParagraphSentences :: Bool -> ProseLintOptions -> [IndexedLine] -> [ExtensionDiagnostic]
checkParagraphSentences isEn opts = concatMap checkParagraph . splitProseParagraphs
  where
    splitProseParagraphs :: [IndexedLine] -> [[IndexedLine]]
    splitProseParagraphs [] = []
    splitProseParagraphs ls =
        let rest1 :: [IndexedLine]
            rest1 = dropWhile (\ il -> il.ilSkipAll || il.ilSkipProse) ls
        in  case rest1 of
                [] -> []
                _  ->
                    let (para, afterPara) = break (\ il -> il.ilSkipAll || il.ilSkipProse) rest1
                    in  para : splitProseParagraphs afterPara

    checkParagraph :: [IndexedLine] -> [ExtensionDiagnostic]
    checkParagraph paraLines =
        let sentences :: [SentenceSpan]
            sentences = extractSentencesFromParagraph paraLines
        in  checkLongSentences opts.maxSentenceChars sentences
                <> checkRepeatedEndings opts.maxConsecutiveEndings sentences

    extractSentencesFromParagraph :: [IndexedLine] -> [SentenceSpan]
    extractSentencesFromParagraph paraLines =
        let units :: [(Int, Int, Int, Char)]
            units = concatMap lineToUnits paraLines
        in  splitUnits 0 Nothing [] units
      where
        lineToUnits :: IndexedLine -> [(Int, Int, Int, Char)]
        lineToUnits il = concatMap segToUnits il.ilSegments

        segToUnits :: ProseSegment -> [(Int, Int, Int, Char)]
        segToUnits seg = go seg.segStartUtf16 seg.segStartCol (Txt.unpack seg.segText)
          where
            go :: Int -> Int -> [Char] -> [(Int, Int, Int, Char)]
            go !_ !_ [] = []
            go !u !c (ch : cs) = (seg.segLine, c, u, ch) : go (u + utf16Width ch) (c + 1) cs

        isQuoteOpen :: Char -> Bool
        isQuoteOpen c = c == '「' || c == '『' || c == '（'

        isQuoteClose :: Char -> Bool
        isQuoteClose c = c == '」' || c == '』' || c == '）'

        splitUnits ::
               Int
            -> Maybe (Int, Int, Int)
            -> [(Int, Int, Int, Char)]
            -> [(Int, Int, Int, Char)]
            -> [SentenceSpan]
        splitUnits !_ mStart revBuf [] = case (mStart, revBuf) of
            (Just (sLn, sCol, sU16), (eLn, eCol, eU16, eCh) : _) ->
                let txt :: Text
                    txt = Txt.pack (map (\ (_, _, _, c) -> c) (reverse revBuf))
                in  [ SentenceSpan sLn sCol sU16 (eU16 + utf16Width eCh) txt False eLn eCol
                    | not (Txt.null (Txt.strip txt))
                    ]
            _ -> []
        splitUnits !qDepth mStart revBuf (u@(ln, col, u16, ch) : rest)
            | isNothing mStart && Char.isSpace ch =
                splitUnits qDepth Nothing [] rest
            | otherwise =
                let nextStart :: Maybe (Int, Int, Int)
                    nextStart = case mStart of
                        Just st -> Just st
                        Nothing -> Just (ln, col, u16)
                    nextDepth :: Int
                    nextDepth
                        | isQuoteOpen ch               = qDepth + 1
                        | isQuoteClose ch && qDepth > 0 = qDepth - 1
                        | otherwise                    = qDepth
                    nextBuf :: [(Int, Int, Int, Char)]
                    nextBuf = u : revBuf
                in  if ch == '。' && nextDepth == 0
                        then case nextStart of
                            Just (sLn, sCol, sU16) ->
                                let txt :: Text
                                    txt = Txt.pack (map (\ (_, _, _, c) -> c) (reverse nextBuf))
                                    spanItem :: SentenceSpan
                                    spanItem = SentenceSpan sLn sCol sU16 (u16 + utf16Width ch) txt True ln col
                                in  spanItem : splitUnits 0 Nothing [] rest
                            Nothing -> splitUnits 0 Nothing [] rest
                        else splitUnits nextDepth nextStart nextBuf rest

    checkLongSentences :: Int -> [SentenceSpan] -> [ExtensionDiagnostic]
    checkLongSentences threshold = concatMap checkOne
      where
        checkOne :: SentenceSpan -> [ExtensionDiagnostic]
        checkOne sp =
            let netText :: Text
                netText = Txt.filter (not . Char.isSpace) (stripRubyText True sp.ssText)
                charCnt :: Int
                charCnt = Txt.length netText
            in  [ ExtensionDiagnostic
                    { ruleId   = "long-sentence"
                    , severity = DiagInfo
                    , range    = DiagnosticRange sp.ssStartUtf16 sp.ssEndUtf16 sp.ssStartLine sp.ssStartCol
                    , message  =
                        if isEn
                            then "Sentence is " <> formatCountEn charCnt "character" "characters" <> " long (threshold: " <> Txt.pack (show threshold) <> "). Consider splitting it."
                            else "1文が " <> Txt.pack (show charCnt) <> " 文字あります（しきい値: " <> Txt.pack (show threshold) <> " 文字）。文の分割を検討してください。"
                    , quickFix = Nothing
                    }
                | charCnt > threshold
                ]

    checkRepeatedEndings :: Int -> [SentenceSpan] -> [ExtensionDiagnostic]
    checkRepeatedEndings threshold = go Nothing 0
      where
        go :: Maybe Text -> Int -> [SentenceSpan] -> [ExtensionDiagnostic]
        go _ _ [] = []
        go prevEnd !runLen (sp : rest) =
            case classifyEnding sp of
                Nothing -> go Nothing 0 rest
                Just endCls ->
                    let nextRun :: Int
                        nextRun = if prevEnd == Just endCls then runLen + 1 else 1
                        emitted :: [ExtensionDiagnostic]
                        emitted
                            | nextRun >= threshold =
                                let endLabel :: Text
                                    endLabel = endCls <> "。"
                                    endU16Len :: Int
                                    endU16Len = textUtf16Len endLabel
                                    endStartU16 :: Int
                                    endStartU16 = max sp.ssStartUtf16 (sp.ssEndUtf16 - endU16Len)
                                    endStartCol :: Int
                                    endStartCol = max 1 (sp.ssEndCol - Txt.length endCls)
                                in  [ ExtensionDiagnostic
                                        { ruleId   = "repeated-sentence-ending"
                                        , severity = DiagWarning
                                        , range    = DiagnosticRange endStartU16 sp.ssEndUtf16 sp.ssEndLine endStartCol
                                        , message  =
                                            if isEn
                                                then "Sentence ending \"" <> endLabel <> "\" repeats " <> formatCountEn nextRun "time" "times" <> " in a row. Consider varying sentence endings."
                                                else "文末「" <> endLabel <> "」が " <> Txt.pack (show nextRun) <> " 回連続しています。語尾に変化をつけることを検討してください。"
                                        , quickFix = Nothing
                                        }
                                    ]
                            | otherwise = []
                    in  emitted <> go (Just endCls) nextRun rest

        classifyEnding :: SentenceSpan -> Maybe Text
        classifyEnding sp
            | not sp.ssHasKuten = Nothing
            | otherwise =
                let beforeKuten :: Text
                    beforeKuten = fromMaybe sp.ssText (Txt.stripSuffix "。" (Txt.stripEnd sp.ssText))
                in  matchEndingClass sentenceEndingClasses beforeKuten

        matchEndingClass :: [Text] -> Text -> Maybe Text
        matchEndingClass [] _ = Nothing
        matchEndingClass (cls : more) t
            | Txt.isSuffixOf cls t = Just cls
            | otherwise            = matchEndingClass more t

-- =============================================================================
-- ルール 5: 表記揺れ (orthography-variant, DiagInfo + Quick Fix)
-- =============================================================================

data VariantPair = VariantPair
    { vpFormA          :: !Text
    , vpFormB          :: !Text
    , vpCheckLongVowel :: !Bool
    } deriving (Eq, Show)

orthographyPairs :: [VariantPair]
orthographyPairs =
    [ VariantPair "できる" "出来る" False
    , VariantPair "すべて" "全て" False
    , VariantPair "さらに" "更に" False
    , VariantPair "および" "及び" False
    , VariantPair "なぜ" "何故" False
    , VariantPair "すでに" "既に" False
    , VariantPair "ほとんど" "殆ど" False
    , VariantPair "たとえば" "例えば" False
    , VariantPair "ください" "下さい" False
    , VariantPair "ありがとう" "有難う" False
    , VariantPair "ひとり" "一人" False
    , VariantPair "ふたり" "二人" False
    , VariantPair "コンピュータ" "コンピューター" True
    , VariantPair "サーバ" "サーバー" True
    , VariantPair "ユーザ" "ユーザー" True
    , VariantPair "エディタ" "エディター" True
    , VariantPair "フォルダ" "フォルダー" True
    , VariantPair "ブラウザ" "ブラウザー" True
    , VariantPair "メモリ" "メモリー" True
    , VariantPair "カテゴリ" "カテゴリー" True
    ]

checkOrthographyVariants :: Bool -> [ProseSegment] -> [ExtensionDiagnostic]
checkOrthographyVariants isEn segs = concatMap checkPair orthographyPairs
  where
    checkPair :: VariantPair -> [ExtensionDiagnostic]
    checkPair pair =
        let occA :: [DiagnosticRange]
            occA = findOccurrences pair.vpFormA pair.vpCheckLongVowel segs
            occB :: [DiagnosticRange]
            occB = findOccurrences pair.vpFormB False segs
            cntA :: Int
            cntA = length occA
            cntB :: Int
            cntB = length occB
        in  if cntA > 0 && cntB > 0
                then
                    let (domForm, domCnt, minForm, minCnt, minRanges) =
                            if cntA >= cntB
                                then (pair.vpFormA, cntA, pair.vpFormB, cntB, occB)
                                else (pair.vpFormB, cntB, pair.vpFormA, cntA, occA)
                    in  map (mkVariantDiag domForm domCnt minForm minCnt) minRanges
                else []

    mkVariantDiag :: Text -> Int -> Text -> Int -> DiagnosticRange -> ExtensionDiagnostic
    mkVariantDiag domForm domCnt minForm minCnt rng = ExtensionDiagnostic
        { ruleId   = "orthography-variant"
        , severity = DiagInfo
        , range    = rng
        , message  =
            if isEn
                then "Spelling variant: both \""
                    <> domForm
                    <> "\" ("
                    <> Txt.pack (show domCnt)
                    <> "x) and \""
                    <> minForm
                    <> "\" ("
                    <> Txt.pack (show minCnt)
                    <> "x) appear in this document."
                else "表記揺れ: 文書内に「"
                    <> domForm
                    <> "」（"
                    <> Txt.pack (show domCnt)
                    <> "回）と「"
                    <> minForm
                    <> "」（"
                    <> Txt.pack (show minCnt)
                    <> "回）が混在しています。"
        , quickFix = Just DiagnosticQuickFix
            { fixTitle    = if isEn then "Unify to \"" <> domForm <> "\"" else "「" <> domForm <> "」へ統一"
            , replacement = domForm
            }
        }

findOccurrences :: Text -> Bool -> [ProseSegment] -> [DiagnosticRange]
findOccurrences needle rejectFollowingChoon = concatMap scanSeg
  where
    needleU16 :: Int
    needleU16 = textUtf16Len needle

    needleCp :: Int
    needleCp = Txt.length needle

    scanSeg :: ProseSegment -> [DiagnosticRange]
    scanSeg seg
        | Txt.null needle = []
        | otherwise       = go seg.segStartUtf16 seg.segStartCol seg.segText
      where
        go :: Int -> Int -> Text -> [DiagnosticRange]
        go !_ !_ remTxt | Txt.null remTxt = []
        go !u16 !col remTxt =
            let (beforeHit, hitRest) = Txt.breakOn needle remTxt
            in  if Txt.null hitRest
                    then []
                    else
                        let hitU16 :: Int
                            hitU16 = u16 + textUtf16Len beforeHit
                            hitCol :: Int
                            hitCol = col + Txt.length beforeHit
                            afterHit :: Text
                            afterHit = Txt.drop needleCp hitRest
                            blockedByChoon :: Bool
                            blockedByChoon = rejectFollowingChoon && Txt.isPrefixOf "ー" afterHit
                        in  if blockedByChoon
                                then go (hitU16 + needleU16) (hitCol + needleCp) afterHit
                                else DiagnosticRange hitU16 (hitU16 + needleU16) seg.segLine hitCol
                                    : go (hitU16 + needleU16) (hitCol + needleCp) afterHit

-- =============================================================================
-- ルール 6: カスタム禁止・注意語 (custom-ng-word, DiagWarning)
-- =============================================================================

checkCustomNgWords :: Bool -> [Text] -> [ProseSegment] -> [ExtensionDiagnostic]
checkCustomNgWords isEn ngWords segs = concatMap checkWord ngWords
  where
    checkWord :: Text -> [ExtensionDiagnostic]
    checkWord word =
        [ ExtensionDiagnostic
            { ruleId   = "custom-ng-word"
            , severity = DiagWarning
            , range    = rng
            , message  =
                if isEn
                    then "Contains custom watchword \"" <> word <> "\"."
                    else "カスタム注意語「" <> word <> "」が含まれています。"
            , quickFix = Nothing
            }
        | rng <- findOccurrences word False segs
        ]
