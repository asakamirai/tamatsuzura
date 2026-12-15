{-# LANGUAGE BangPatterns          #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 日本語文章・小説原稿向けの純粋な校正・診断（Lint）を行う同梱拡張 (M69 Phase 2)。
-- 括弧の対応漏れ、ら抜き言葉、文末連続、長文警告、表記揺れ、カスタム禁止・注意語を検出し、
-- CodeMirror 6 互換の UTF-16 範囲と任意の Quick Fix を 'ExtensionDiagnostic' として返す。
-- Markdown 文書では YAML Frontmatter・フェンスドコードブロック・インラインコード・URL・HTML コメントを保護し、
-- 先頭文字ディスパッチテーブルによる単一パス走査とゼロ 4-タプル文分割で大規模文書でも高速に完結する。
module TamaTsuzura.Extensions.JapaneseProseLint
    ( japaneseProseLintExtension
    , ProseLintOptions(..)
    , defaultProseLintOptions
    , lintJapaneseProse
    , maxProseDiagnostics
    ) where

import qualified Data.Char                       as Char
import           Data.IntMap.Strict              (IntMap)
import qualified Data.IntMap.Strict              as IntMap
import           Data.IntSet                     (IntSet)
import qualified Data.IntSet                     as IntSet
import           Data.List                       (sortOn)
import           Data.List.NonEmpty              (NonEmpty(..))
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe)
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           TamaTsuzura.Common.Document     (DocumentBody(..), DocumentFormat(..))
import           TamaTsuzura.Common.Ruby         (stripRubyText)
import           TamaTsuzura.Common.ToText       (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandExecutionProfile(..)
    , CommandFormatScope(..)
    , CommandId(..)
    , DiagnosticQuickFix(..)
    , DiagnosticRange(..)
    , DiagnosticSeverity(..)
    , Extension(..)
    , ExtensionCategory(..)
    , ExtensionContext(..)
    , ExtensionDiagnostic(..)
    , ExtensionId(..)
    , ExtensionMetadata(..)
    , ExtensionResult(..)
    , LocalizedText
    , defaultExtensionCommand
    , defaultExtensionResult
    , defaultExtensionVersion
    , defaultParamTextMaxLength
    , jaEnText
    , mkBoolParam
    , mkIntParam
    , mkTextParam
    , parseBoolParam
    , parseIntParam
    , withExecutionProfile
    )
import           TamaTsuzura.Extensions.Internal
    ( BacktickRuns
    , FenceState
    , charUtf16Units
    , consumeBacktickRun
    , countBacktickRuns
    , decrementBacktickRuns
    , formatCountEn
    , isClosingFence
    , isThematicBreak
    , matchExactBacktickSpan
    , normalizeLineEndings
    , parseOpeningFence
    , splitLeadingFrontmatter
    , utf16Length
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
        , name           = jaEnText "日本語文章校正（Lint）" "Japanese Prose Lint"
        , description    = jaEnText
            "括弧対応漏れ・ら抜き言葉・文末連続・長文警告・表記揺れ・カスタム注意語を検出し、波線表示と Quick Fix を提供します。"
            "Detects unmatched brackets, ra-nuki verb forms, repeated sentence endings, long sentences, spelling variants, and custom watchwords with inline underlines and Quick Fixes."
        , version        = defaultExtensionVersion
        , category       = CategoryLint
        , defaultEnabled = False
        }
    , commands =
        withExecutionProfile DiagnosticCommand
            (defaultExtensionCommand
                (CommandId "lint-japanese-prose")
                (jaEnText "日本語文章を校正チェック" "Run Japanese prose lint")
                (jaEnText
                    "本文全体を校正チェックし、括弧漏れ・ら抜き言葉・文末連続・長文・表記揺れ・カスタム注意語を診断パネルと波線で表示します。"
                    "Checks Japanese prose for unmatched brackets, ra-nuki verbs, repeated endings, long sentences, variants, and watchwords.")
                AnyFormat
                [ mkIntParam "max_sentence_chars" (jaEnText "長文警告の文字数しきい値" "Long sentence threshold (chars)") 120 (Just 40) (Just 500)
                , mkIntParam "max_consecutive_endings" (jaEnText "文末連続の警告回数" "Repeated sentence endings threshold") 3 (Just 2) (Just 10)
                , mkBoolParam "check_ranuki" (jaEnText "ら抜き言葉をチェック" "Check ra-nuki verb forms") True
                , mkBoolParam "check_variants" (jaEnText "表記揺れをチェック" "Check spelling variants") True
                , mkTextParam "custom_ng_words" (jaEnText "カスタム注意語（カンマ区切り）" "Custom watchwords (comma-separated)") "" defaultParamTextMaxLength (Just (jaEnText "例: とても,非常に" "e.g. very,extremely"))
                ]
                (\ ctx ->
                    let opts :: ProseLintOptions
                        opts = parseLintOptions ctx.params

                        diags :: [ExtensionDiagnostic]
                        diags = lintJapaneseProse opts ctx.format ctx.body

                        summaryTxt :: LocalizedText
                        summaryTxt = formatLintSummary diags
                    in  Right (defaultExtensionResult ctx.body)
                            { summary     = Just summaryTxt
                            , diagnostics = diags
                            }))
            :| []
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

    formatLintSummary :: [ExtensionDiagnostic] -> LocalizedText
    formatLintSummary [] = jaEnText
        "校正チェック完了: 問題は見つかりませんでした。"
        "Lint complete: no issues found."
    formatLintSummary diags =
        let errCnt :: Int
            errCnt = length (filter (\ d -> d.severity == DiagError) diags)
            warnCnt :: Int
            warnCnt = length (filter (\ d -> d.severity == DiagWarning) diags)
            infoCnt :: Int
            infoCnt = length (filter (\ d -> d.severity == DiagInfo) diags)
        in  jaEnText
                ( "校正チェック完了: "
                    <> Txt.pack (show (length diags))
                    <> " 件の指摘（エラー "
                    <> Txt.pack (show errCnt)
                    <> " / 警告 "
                    <> Txt.pack (show warnCnt)
                    <> " / 情報 "
                    <> Txt.pack (show infoCnt)
                    <> "）"
                )
                ( "Lint complete: "
                    <> formatCountEn (length diags) "issue" "issues"
                    <> " ("
                    <> formatCountEn errCnt "error" "errors"
                    <> " / "
                    <> formatCountEn warnCnt "warning" "warnings"
                    <> " / "
                    <> Txt.pack (show infoCnt)
                    <> " info)"
                )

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

-- | 本文全体へ日本語校正チェックを実行し、位置順（開始 UTF-16 オフセット昇順）に整列した
-- 多言語 ('LocalizedText') 診断一覧を返す。
lintJapaneseProse ::
       ProseLintOptions
    -> DocumentFormat
    -> DocumentBody
    -> [ExtensionDiagnostic]
lintJapaneseProse opts fmt body =
    let normalized :: Text
        normalized = normalizeLineEndings (toText body)

        indexed :: [IndexedLine]
        indexed = buildIndexedLines (fmt == FormatMarkdown) normalized

        allSegments :: [ProseSegment]
        allSegments = concatMap (.ilSegments) (filter (not . (.ilSkipAll)) indexed)

        segmentDiags :: [ExtensionDiagnostic]
        segmentDiags = runSegmentRules opts allSegments

        sentenceDiags :: [ExtensionDiagnostic]
        sentenceDiags = checkParagraphSentences opts indexed

        combined :: [ExtensionDiagnostic]
        combined = segmentDiags <> sentenceDiags
    in  take maxProseDiagnostics (sortOn (\ d -> (d.range.startUtf16, d.range.endUtf16, d.ruleId)) combined)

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
                then foldl' (\ !best (ln, l) -> if "-->" `Txt.isInfixOf` l then ln else best) 0 (zip [1 :: Int ..] rawLines)
                else 0
    in  go 1 0 Nothing False fmSkipCount lastCommentCloseLine rawLines
  where
    go :: Int -> Int -> Maybe FenceState -> Bool -> Int -> Int -> [Text] -> [IndexedLine]
    go _ _ _ _ _ _ [] = []
    go !lnNo !u16Start mFence inHtmlComment !fmRemain !lastCloseLn (ln : rest) =
        let nextU16 :: Int
            nextU16 = u16Start + utf16Length ln + 1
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
    snd (scanUnprotected False False lnNo u16Start 1 IntMap.empty [] ln)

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
                        nextU16 = u16Start + utf16Length skipped
                        nextCol :: Int
                        nextCol = 1 + Txt.length skipped
                    in  scanUnprotected True hasLaterClose lnNo nextU16 nextCol (countBacktickRuns afterClose) [] afterClose
    | otherwise =
        scanUnprotected True hasLaterClose lnNo u16Start 1 (countBacktickRuns ln) [] ln

-- | チャンク分割 (@Txt.break@) ベースで保護対象（インラインコード・HTML コメント・URL）を除外し、
-- '[Char]' を経由せずに直接 'ProseSegment' 列を構築する。
scanUnprotected ::
       Bool
    -> Bool
    -> Int
    -> Int
    -> Int
    -> BacktickRuns
    -> [ProseSegment]
    -> Text
    -> (Bool, [ProseSegment])
scanUnprotected isMd hasLaterClose lnNo = go [] 0 0
  where
    isStopChar :: Char -> Bool
    isStopChar ch
        | isMd      = ch == '`' || ch == '<' || ch == 'h'
        | otherwise = ch == 'h'

    flushBuf :: [Text] -> Int -> Int -> [ProseSegment] -> [ProseSegment]
    flushBuf []       _      _      acc = acc
    flushBuf [single] segU16 segCol acc =
        ProseSegment lnNo segU16 segCol single : acc
    flushBuf revBuf   segU16 segCol acc =
        ProseSegment lnNo segU16 segCol (Txt.concat (reverse revBuf)) : acc

    go ::
           [Text]
        -> Int
        -> Int
        -> Int
        -> Int
        -> BacktickRuns
        -> [ProseSegment]
        -> Text
        -> (Bool, [ProseSegment])
    go buf !bufU16 !bufCp !u16 !col !runs acc remTxt
        | Txt.null remTxt =
            (False, reverse (flushBuf buf (u16 - bufU16) (col - bufCp) acc))
        | otherwise =
            let (plain, rest) = Txt.break isStopChar remTxt
            in  if not (Txt.null plain)
                    then
                        let pU16 :: Int
                            pU16 = utf16Length plain
                            pCp :: Int
                            pCp = Txt.length plain
                        in  handleStop (plain : buf) (bufU16 + pU16) (bufCp + pCp) (u16 + pU16) (col + pCp) runs acc rest
                    else
                        handleStop buf bufU16 bufCp u16 col runs acc rest

    handleStop ::
           [Text]
        -> Int
        -> Int
        -> Int
        -> Int
        -> BacktickRuns
        -> [ProseSegment]
        -> Text
        -> (Bool, [ProseSegment])
    handleStop buf !bufU16 !bufCp !u16 !col !runs acc remTxt
        | Txt.null remTxt =
            (False, reverse (flushBuf buf (u16 - bufU16) (col - bufCp) acc))
        | isMd && Txt.isPrefixOf "`" remTxt =
            let (ticks, afterTicks) = Txt.span (== '`') remTxt
                tLen :: Int
                tLen = Txt.length ticks
                runsAfterOpen :: BacktickRuns
                runsAfterOpen = consumeBacktickRun tLen runs
            in  case matchExactBacktickSpan tLen runsAfterOpen afterTicks of
                    Just (codeBody, restAfter, nextRuns) ->
                        let acc1 :: [ProseSegment]
                            acc1 = flushBuf buf (u16 - bufU16) (col - bufCp) acc
                            bodyU16 :: Int
                            bodyU16 = utf16Length codeBody
                            bodyCp :: Int
                            bodyCp = Txt.length codeBody
                            skipU16 :: Int
                            skipU16 = tLen + bodyU16 + tLen
                            skipCp :: Int
                            skipCp = tLen + bodyCp + tLen
                        in  go [] 0 0 (u16 + skipU16) (col + skipCp) nextRuns acc1 restAfter
                    Nothing ->
                        go (ticks : buf) (bufU16 + tLen) (bufCp + tLen) (u16 + tLen) (col + tLen) runsAfterOpen acc afterTicks
        | isMd && Txt.isPrefixOf "<!--" remTxt =
            let afterOpen :: Text
                afterOpen = Txt.drop 4 remTxt
                (beforeClose, closeRest) = Txt.breakOn "-->" afterOpen
            in  if Txt.null closeRest
                    then if hasLaterClose
                        then (True, reverse (flushBuf buf (u16 - bufU16) (col - bufCp) acc))
                        else go ("<!--" : buf) (bufU16 + 4) (bufCp + 4) (u16 + 4) (col + 4) runs acc afterOpen
                    else
                        let acc1 :: [ProseSegment]
                            acc1 = flushBuf buf (u16 - bufU16) (col - bufCp) acc
                            skipped :: Text
                            skipped = "<!--" <> beforeClose <> "-->"
                            afterClose :: Text
                            afterClose = Txt.drop 3 closeRest
                            skipU16 :: Int
                            skipU16 = utf16Length skipped
                            skipCp :: Int
                            skipCp = Txt.length skipped
                        in  go [] 0 0 (u16 + skipU16) (col + skipCp) (decrementBacktickRuns skipped runs) acc1 afterClose
        | Txt.isPrefixOf "https://" remTxt || Txt.isPrefixOf "http://" remTxt =
            let (urlTxt, restAfter) = Txt.break isUrlStopChar remTxt
                acc1 :: [ProseSegment]
                acc1 = flushBuf buf (u16 - bufU16) (col - bufCp) acc
                nextRuns :: BacktickRuns
                nextRuns = if isMd then decrementBacktickRuns urlTxt runs else runs
                urlU16 :: Int
                urlU16 = utf16Length urlTxt
                urlCp :: Int
                urlCp = Txt.length urlTxt
            in  go [] 0 0 (u16 + urlU16) (col + urlCp) nextRuns acc1 restAfter
        | otherwise = case Txt.uncons remTxt of
            Nothing ->
                (False, reverse (flushBuf buf (u16 - bufU16) (col - bufCp) acc))
            Just (ch, restAfter) ->
                let w :: Int
                    w = charUtf16Units ch
                in  go (Txt.singleton ch : buf) (bufU16 + w) (bufCp + 1) (u16 + w) (col + 1) runs acc restAfter

    isUrlStopChar :: Char -> Bool
    isUrlStopChar ch =
        Char.isSpace ch
            || ch `elem` (">)]\"'`」』）】〉》、。" :: String)

-- =============================================================================
-- 事前コンパイル済みルール辞書（ルール 1・2・5・6 単一パス統合走査）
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

bracketOpenMap :: IntMap Char
bracketOpenMap = IntMap.fromList [ (Char.ord op, cl) | (op, cl) <- bracketPairs ]

bracketCloseSet :: IntSet
bracketCloseSet = IntSet.fromList [ Char.ord cl | (_, cl) <- bracketPairs ]

data RanukiStemEntry = RanukiStemEntry
    { rsMatchPrefix :: !Text
    , rsFixedPrefix :: !Text
    , rsMatchU16    :: !Int
    }

data RanukiInflEntry = RanukiInflEntry
    { riText :: !Text
    , riU16  :: !Int
    }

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
ranukiInflections :: [RanukiInflEntry]
ranukiInflections =
    map
        (\ t -> RanukiInflEntry t (utf16Length t))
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

-- | 語幹ごとの @"語幹れ"@ / @"語幹られ"@ をモジュール初期化時に一度だけ事前生成し、
-- 先頭文字のコードポイントで索引化することで走査中の文字列結合アロケーションをゼロにする。
ranukiFirstCharMap :: IntMap [RanukiStemEntry]
ranukiFirstCharMap = foldr insertStem IntMap.empty ranukiStems
  where
    insertStem :: Text -> IntMap [RanukiStemEntry] -> IntMap [RanukiStemEntry]
    insertStem stem acc = case Txt.uncons stem of
        Nothing -> acc
        Just (firstCh, _) ->
            let matchPref :: Text
                matchPref = stem <> "れ"
                fixedPref :: Text
                fixedPref = stem <> "られ"
                entry :: RanukiStemEntry
                entry = RanukiStemEntry
                    { rsMatchPrefix = matchPref
                    , rsFixedPrefix = fixedPref
                    , rsMatchU16    = utf16Length matchPref
                    }
            in  IntMap.insertWith (<>) (Char.ord firstCh) [entry] acc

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

indexedVariantPairs :: [(Int, VariantPair)]
indexedVariantPairs = zip [0 :: Int ..] orthographyPairs

data VariantNeedle = VariantNeedle
    { vnId                   :: !Int
    , vnNeedle               :: !Text
    , vnU16                  :: !Int
    , vnRejectFollowingChoon :: !Bool
    }

variantFirstCharMap :: IntMap [VariantNeedle]
variantFirstCharMap = foldr insertPair IntMap.empty indexedVariantPairs
  where
    insertPair :: (Int, VariantPair) -> IntMap [VariantNeedle] -> IntMap [VariantNeedle]
    insertPair (idx, pair) acc =
        let needleA :: VariantNeedle
            needleA = VariantNeedle (idx * 2) pair.vpFormA (utf16Length pair.vpFormA) pair.vpCheckLongVowel
            needleB :: VariantNeedle
            needleB = VariantNeedle (idx * 2 + 1) pair.vpFormB (utf16Length pair.vpFormB) False
        in  insertNeedle needleA (insertNeedle needleB acc)

    insertNeedle :: VariantNeedle -> IntMap [VariantNeedle] -> IntMap [VariantNeedle]
    insertNeedle vn acc = case Txt.uncons vn.vnNeedle of
        Nothing           -> acc
        Just (firstCh, _) -> IntMap.insertWith (<>) (Char.ord firstCh) [vn] acc

data CustomNgNeedle = CustomNgNeedle
    { ngId   :: !Int
    , ngWord :: !Text
    , ngU16  :: !Int
    }

buildCustomNgMap :: [Text] -> IntMap [CustomNgNeedle]
buildCustomNgMap wordsList = foldr insertWord IntMap.empty (zip [0 :: Int ..] wordsList)
  where
    insertWord :: (Int, Text) -> IntMap [CustomNgNeedle] -> IntMap [CustomNgNeedle]
    insertWord (idx, word) acc = case Txt.uncons word of
        Nothing -> acc
        Just (firstCh, _) ->
            let entry :: CustomNgNeedle
                entry = CustomNgNeedle idx word (utf16Length word)
            in  IntMap.insertWith (<>) (Char.ord firstCh) [entry] acc

data VariantAcc = VariantAcc
    { vaTotalCount  :: !Int
    , vaStoredCount :: !Int
    , vaRevRanges   :: ![DiagnosticRange]
    }

data SegScanState = SegScanState
    { stBracketStack      :: ![(Char, Char, DiagnosticRange)]
    , stBracketOpenCounts :: !(IntMap Int)
    , stBracketErrs       :: ![ExtensionDiagnostic]
    , stStrayCloseCnt     :: !Int
    , stRanukiNextU16     :: !Int
    , stRanukiCount       :: !Int
    , stRanukiDiags       :: ![ExtensionDiagnostic]
    , stVarNextU16        :: !(IntMap Int)
    , stVarAccs           :: !(IntMap VariantAcc)
    , stNgNextU16         :: !(IntMap Int)
    , stNgCounts          :: !(IntMap Int)
    , stNgDiags           :: ![ExtensionDiagnostic]
    }

emptySegScanState :: SegScanState
emptySegScanState = SegScanState
    { stBracketStack      = []
    , stBracketOpenCounts = IntMap.empty
    , stBracketErrs       = []
    , stStrayCloseCnt     = 0
    , stRanukiNextU16     = 0
    , stRanukiCount       = 0
    , stRanukiDiags       = []
    , stVarNextU16        = IntMap.empty
    , stVarAccs           = IntMap.empty
    , stNgNextU16         = IntMap.empty
    , stNgCounts          = IntMap.empty
    , stNgDiags           = []
    }

-- | ルール 1（括弧漏れ）・2（ら抜き言葉）・5（表記揺れ）・6（カスタム注意語）を
-- 単一の 'ProseSegment' 列走査で同時に評価する。
-- トリガー先頭文字以外の文字は 'Txt.break' で塊スキップし、各ストリームの保持件数は
-- 'maxProseDiagnostics' で有界化しつつ表記揺れの文書全体出現回数は厳密に計上する。
runSegmentRules :: ProseLintOptions -> [ProseSegment] -> [ExtensionDiagnostic]
runSegmentRules opts segs =
    let finalSt :: SegScanState
        finalSt = foldl' scanSegment emptySegScanState segs

        unclosedDiags :: [ExtensionDiagnostic]
        unclosedDiags = map mkUnclosedDiag (reverse finalSt.stBracketStack)

        bracketDiags :: [ExtensionDiagnostic]
        bracketDiags = reverse finalSt.stBracketErrs <> unclosedDiags

        ranukiDiags :: [ExtensionDiagnostic]
        ranukiDiags = reverse finalSt.stRanukiDiags

        variantDiags :: [ExtensionDiagnostic]
        variantDiags =
            if opts.checkVariants
                then buildVariantDiags finalSt.stVarAccs
                else []

        ngWordDiags :: [ExtensionDiagnostic]
        ngWordDiags = reverse finalSt.stNgDiags
    in  bracketDiags <> ranukiDiags <> variantDiags <> ngWordDiags
  where
    ngMap :: IntMap [CustomNgNeedle]
    ngMap = buildCustomNgMap opts.customNgWords

    hasNgWords :: Bool
    hasNgWords = not (IntMap.null ngMap)

    triggerCharSet :: IntSet
    triggerCharSet =
        IntSet.unions
            [ IntMap.keysSet bracketOpenMap
            , bracketCloseSet
            , if opts.checkRanuki then IntMap.keysSet ranukiFirstCharMap else IntSet.empty
            , if opts.checkVariants then IntMap.keysSet variantFirstCharMap else IntSet.empty
            , IntMap.keysSet ngMap
            ]

    isTriggerChar :: Char -> Bool
    isTriggerChar ch = IntSet.member (Char.ord ch) triggerCharSet

    scanSegment :: SegScanState -> ProseSegment -> SegScanState
    scanSegment st0 seg = go st0 seg.segStartUtf16 seg.segStartCol seg.segText
      where
        go :: SegScanState -> Int -> Int -> Text -> SegScanState
        go !st !_ !_ remTxt | Txt.null remTxt = st
        go !st !u16 !col remTxt =
            let (skipped, atTrigger) = Txt.break isTriggerChar remTxt
            in  if Txt.null atTrigger
                    then st
                    else
                        let !curU16 = if Txt.null skipped then u16 else u16 + utf16Length skipped
                            !curCol = if Txt.null skipped then col else col + Txt.length skipped
                        in  case Txt.uncons atTrigger of
                                Nothing -> st
                                Just (ch, afterCh) ->
                                    let !ordCh = Char.ord ch
                                        !chW = charUtf16Units ch
                                        !st1 = stepBracket st seg.segLine curU16 curCol ch ordCh chW
                                        !st2 =
                                            if opts.checkRanuki
                                                then stepRanuki st1 seg.segLine curU16 curCol ordCh atTrigger
                                                else st1
                                        !st3 =
                                            if opts.checkVariants
                                                then stepVariants st2 seg.segLine curU16 curCol ordCh atTrigger
                                                else st2
                                        !st4 =
                                            if hasNgWords
                                                then stepCustomNg st3 seg.segLine curU16 curCol ordCh atTrigger
                                                else st3
                                    in  go st4 (curU16 + chW) (curCol + 1) afterCh

    stepBracket :: SegScanState -> Int -> Int -> Int -> Char -> Int -> Int -> SegScanState
    stepBracket st lnNo u16 col ch ordCh chW =
        case IntMap.lookup ordCh bracketOpenMap of
            Just expectedClose ->
                let rng :: DiagnosticRange
                    rng = DiagnosticRange u16 (u16 + chW) lnNo col
                    expectedOrd :: Int
                    expectedOrd = Char.ord expectedClose
                in  st
                        { stBracketStack      = (ch, expectedClose, rng) : st.stBracketStack
                        , stBracketOpenCounts = IntMap.insertWith (+) expectedOrd 1 st.stBracketOpenCounts
                        }
            Nothing
                | IntSet.member ordCh bracketCloseSet ->
                    let rng :: DiagnosticRange
                        rng = DiagnosticRange u16 (u16 + chW) lnNo col
                    in  if IntMap.findWithDefault 0 ordCh st.stBracketOpenCounts <= 0
                            then
                                if st.stStrayCloseCnt < maxProseDiagnostics
                                    then st
                                        { stBracketErrs   = mkStrayCloseDiag ch rng : st.stBracketErrs
                                        , stStrayCloseCnt = st.stStrayCloseCnt + 1
                                        }
                                    else st
                            else
                                let (unmatchedInner, restStk) = break (\ (_, expected, _) -> expected == ch) st.stBracketStack
                                in  case restStk of
                                        [] ->
                                            if st.stStrayCloseCnt < maxProseDiagnostics
                                                then st
                                                    { stBracketErrs   = mkStrayCloseDiag ch rng : st.stBracketErrs
                                                    , stStrayCloseCnt = st.stStrayCloseCnt + 1
                                                    }
                                                else st
                                        (_ : remaining) ->
                                            let innerErrs :: [ExtensionDiagnostic]
                                                innerErrs = map mkUnclosedDiag unmatchedInner
                                                decCount :: IntMap Int -> Int -> IntMap Int
                                                decCount m k = IntMap.adjust (\ n -> max 0 (n - 1)) k m
                                                countsAfterMatch :: IntMap Int
                                                countsAfterMatch =
                                                    foldl'
                                                        (\ m (_, expCh, _) -> decCount m (Char.ord expCh))
                                                        (decCount st.stBracketOpenCounts ordCh)
                                                        unmatchedInner
                                            in  st
                                                    { stBracketStack      = remaining
                                                    , stBracketOpenCounts = countsAfterMatch
                                                    , stBracketErrs       = innerErrs <> st.stBracketErrs
                                                    }
                | otherwise -> st

    mkUnclosedDiag :: (Char, Char, DiagnosticRange) -> ExtensionDiagnostic
    mkUnclosedDiag (openCh, closeCh, rng) = ExtensionDiagnostic
        { ruleId   = "unmatched-bracket"
        , severity = DiagError
        , range    = rng
        , message  = jaEnText
            ("開き括弧「" <> Txt.singleton openCh <> "」に対応する閉じ括弧「" <> Txt.singleton closeCh <> "」が見つかりません。")
            ("Missing closing bracket \"" <> Txt.singleton closeCh <> "\" for opening bracket \"" <> Txt.singleton openCh <> "\".")
        , quickFix = Nothing
        }

    mkStrayCloseDiag :: Char -> DiagnosticRange -> ExtensionDiagnostic
    mkStrayCloseDiag closeCh rng = ExtensionDiagnostic
        { ruleId   = "unmatched-bracket"
        , severity = DiagError
        , range    = rng
        , message  = jaEnText
            ("対応する開き括弧のない閉じ括弧「" <> Txt.singleton closeCh <> "」があります。")
            ("Unmatched closing bracket \"" <> Txt.singleton closeCh <> "\" without an opening bracket.")
        , quickFix = Nothing
        }

    stepRanuki :: SegScanState -> Int -> Int -> Int -> Int -> Text -> SegScanState
    stepRanuki st lnNo u16 col ordCh atTrigger
        | st.stRanukiCount >= maxProseDiagnostics || u16 < st.stRanukiNextU16 = st
        | otherwise = case IntMap.lookup ordCh ranukiFirstCharMap of
            Nothing -> st
            Just stems -> case matchRanukiFromStems stems atTrigger of
                Nothing -> st
                Just (matchedTxt, fixedTxt, mU16) ->
                    let diag :: ExtensionDiagnostic
                        diag = ExtensionDiagnostic
                            { ruleId   = "ranuki-kotoba"
                            , severity = DiagWarning
                            , range    = DiagnosticRange u16 (u16 + mU16) lnNo col
                            , message  = jaEnText
                                ("ら抜き言葉の可能性があります（「" <> matchedTxt <> "」→「" <> fixedTxt <> "」）。")
                                ("Possible ra-nuki verb form (\"" <> matchedTxt <> "\" -> \"" <> fixedTxt <> "\").")
                            , quickFix = Just DiagnosticQuickFix
                                { fixTitle    = jaEnText ("「" <> fixedTxt <> "」へ修正") ("Replace with \"" <> fixedTxt <> "\"")
                                , replacement = fixedTxt
                                }
                            }
                    in  st
                            { stRanukiNextU16 = u16 + mU16
                            , stRanukiCount   = st.stRanukiCount + 1
                            , stRanukiDiags   = diag : st.stRanukiDiags
                            }

    matchRanukiFromStems :: [RanukiStemEntry] -> Text -> Maybe (Text, Text, Int)
    matchRanukiFromStems [] _ = Nothing
    matchRanukiFromStems (entry : more) txt =
        case Txt.stripPrefix entry.rsMatchPrefix txt of
            Just afterRe ->
                case matchInflection ranukiInflections afterRe of
                    Just infl ->
                        Just
                            ( entry.rsMatchPrefix <> infl.riText
                            , entry.rsFixedPrefix <> infl.riText
                            , entry.rsMatchU16 + infl.riU16
                            )
                    Nothing -> matchRanukiFromStems more txt
            Nothing -> matchRanukiFromStems more txt

    matchInflection :: [RanukiInflEntry] -> Text -> Maybe RanukiInflEntry
    matchInflection [] _ = Nothing
    matchInflection (e : es) t
        | Txt.isPrefixOf e.riText t = Just e
        | otherwise                 = matchInflection es t

    stepVariants :: SegScanState -> Int -> Int -> Int -> Int -> Text -> SegScanState
    stepVariants st lnNo u16 col ordCh atTrigger =
        case IntMap.lookup ordCh variantFirstCharMap of
            Nothing      -> st
            Just needles -> foldl' checkOneNeedle st needles
      where
        checkOneNeedle :: SegScanState -> VariantNeedle -> SegScanState
        checkOneNeedle !curSt vn
            | u16 < IntMap.findWithDefault 0 vn.vnId curSt.stVarNextU16 = curSt
            | otherwise = case Txt.stripPrefix vn.vnNeedle atTrigger of
                Nothing -> curSt
                Just afterHit ->
                    let nextAllowed :: IntMap Int
                        nextAllowed = IntMap.insert vn.vnId (u16 + vn.vnU16) curSt.stVarNextU16
                        blockedByChoon :: Bool
                        blockedByChoon = vn.vnRejectFollowingChoon && Txt.isPrefixOf "ー" afterHit
                    in  if blockedByChoon
                            then curSt { stVarNextU16 = nextAllowed }
                            else
                                let rng :: DiagnosticRange
                                    rng = DiagnosticRange u16 (u16 + vn.vnU16) lnNo col
                                    updateAcc :: Maybe VariantAcc -> Maybe VariantAcc
                                    updateAcc Nothing =
                                        Just (VariantAcc 1 1 [rng])
                                    updateAcc (Just va)
                                        | va.vaStoredCount < maxProseDiagnostics =
                                            Just (VariantAcc (va.vaTotalCount + 1) (va.vaStoredCount + 1) (rng : va.vaRevRanges))
                                        | otherwise =
                                            Just (va { vaTotalCount = va.vaTotalCount + 1 })
                                in  curSt
                                        { stVarNextU16 = nextAllowed
                                        , stVarAccs    = IntMap.alter updateAcc vn.vnId curSt.stVarAccs
                                        }

    buildVariantDiags :: IntMap VariantAcc -> [ExtensionDiagnostic]
    buildVariantDiags varAccs = concatMap buildPair indexedVariantPairs
      where
        buildPair :: (Int, VariantPair) -> [ExtensionDiagnostic]
        buildPair (idx, pair) =
            let mAccA :: Maybe VariantAcc
                mAccA = IntMap.lookup (idx * 2) varAccs
                mAccB :: Maybe VariantAcc
                mAccB = IntMap.lookup (idx * 2 + 1) varAccs
            in  case (mAccA, mAccB) of
                    (Just accA, Just accB)
                        | accA.vaTotalCount > 0 && accB.vaTotalCount > 0 ->
                            let (domForm, domCnt, minForm, minCnt, minRanges) =
                                    if accA.vaTotalCount >= accB.vaTotalCount
                                        then (pair.vpFormA, accA.vaTotalCount, pair.vpFormB, accB.vaTotalCount, reverse accB.vaRevRanges)
                                        else (pair.vpFormB, accB.vaTotalCount, pair.vpFormA, accA.vaTotalCount, reverse accA.vaRevRanges)
                            in  map (mkVariantDiag domForm domCnt minForm minCnt) minRanges
                    _ -> []

        mkVariantDiag :: Text -> Int -> Text -> Int -> DiagnosticRange -> ExtensionDiagnostic
        mkVariantDiag domForm domCnt minForm minCnt rng = ExtensionDiagnostic
            { ruleId   = "orthography-variant"
            , severity = DiagInfo
            , range    = rng
            , message  = jaEnText
                ( "表記揺れ: 文書内に「"
                    <> domForm
                    <> "」（"
                    <> Txt.pack (show domCnt)
                    <> "回）と「"
                    <> minForm
                    <> "」（"
                    <> Txt.pack (show minCnt)
                    <> "回）が混在しています。"
                )
                ( "Spelling variant: both \""
                    <> domForm
                    <> "\" ("
                    <> Txt.pack (show domCnt)
                    <> "x) and \""
                    <> minForm
                    <> "\" ("
                    <> Txt.pack (show minCnt)
                    <> "x) appear in this document."
                )
            , quickFix = Just DiagnosticQuickFix
                { fixTitle    = jaEnText ("「" <> domForm <> "」へ統一") ("Unify to \"" <> domForm <> "\"")
                , replacement = domForm
                }
            }

    stepCustomNg :: SegScanState -> Int -> Int -> Int -> Int -> Text -> SegScanState
    stepCustomNg st lnNo u16 col ordCh atTrigger =
        case IntMap.lookup ordCh ngMap of
            Nothing      -> st
            Just needles -> foldl' checkOneNg st needles
      where
        checkOneNg :: SegScanState -> CustomNgNeedle -> SegScanState
        checkOneNg !curSt ng =
            let curCnt :: Int
                curCnt = IntMap.findWithDefault 0 ng.ngId curSt.stNgCounts
            in  if curCnt >= maxProseDiagnostics || u16 < IntMap.findWithDefault 0 ng.ngId curSt.stNgNextU16
                    then curSt
                    else if Txt.isPrefixOf ng.ngWord atTrigger
                        then
                            let diag :: ExtensionDiagnostic
                                diag = ExtensionDiagnostic
                                    { ruleId   = "custom-ng-word"
                                    , severity = DiagWarning
                                    , range    = DiagnosticRange u16 (u16 + ng.ngU16) lnNo col
                                    , message  = jaEnText
                                        ("カスタム注意語「" <> ng.ngWord <> "」が含まれています。")
                                        ("Contains custom watchword \"" <> ng.ngWord <> "\".")
                                    , quickFix = Nothing
                                    }
                            in  curSt
                                    { stNgNextU16 = IntMap.insert ng.ngId (u16 + ng.ngU16) curSt.stNgNextU16
                                    , stNgCounts  = IntMap.insert ng.ngId (curCnt + 1) curSt.stNgCounts
                                    , stNgDiags   = diag : curSt.stNgDiags
                                    }
                        else curSt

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

checkParagraphSentences :: ProseLintOptions -> [IndexedLine] -> [ExtensionDiagnostic]
checkParagraphSentences opts indexed =
    let (revLong, revRep) = goParagraphs 0 [] 0 [] (splitProseParagraphs indexed)
    in  reverse revLong <> reverse revRep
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

    goParagraphs ::
           Int
        -> [ExtensionDiagnostic]
        -> Int
        -> [ExtensionDiagnostic]
        -> [[IndexedLine]]
        -> ([ExtensionDiagnostic], [ExtensionDiagnostic])
    goParagraphs !_ revLong !_ revRep [] = (revLong, revRep)
    goParagraphs !longCnt revLong !repCnt revRep (para : moreParas)
        | longCnt >= maxProseDiagnostics && repCnt >= maxProseDiagnostics =
            (revLong, revRep)
        | otherwise =
            let sentences :: [SentenceSpan]
                sentences = extractSentencesFromParagraph para

                (nextLongCnt, nextRevLong) =
                    if longCnt < maxProseDiagnostics
                        then collectLongSentences opts.maxSentenceChars longCnt revLong sentences
                        else (longCnt, revLong)

                (nextRepCnt, nextRevRep) =
                    if repCnt < maxProseDiagnostics
                        then collectRepeatedEndings opts.maxConsecutiveEndings repCnt revRep sentences
                        else (repCnt, revRep)
            in  goParagraphs nextLongCnt nextRevLong nextRepCnt nextRevRep moreParas

    -- | 4-タプル文字展開を行わず、'[ProseSegment]' から直接 'Txt.break' ベースで文境界を抽出する。
    extractSentencesFromParagraph :: [IndexedLine] -> [SentenceSpan]
    extractSentencesFromParagraph paraLines =
        let segs :: [ProseSegment]
            segs = concatMap (.ilSegments) paraLines
        in  reverse (walkSegs 0 Nothing (0, 0, 0) [] [] segs)
      where
        isQuoteOpen :: Char -> Bool
        isQuoteOpen c = c == '「' || c == '『' || c == '（'

        isQuoteClose :: Char -> Bool
        isQuoteClose c = c == '」' || c == '』' || c == '）'

        isSentenceStop :: Char -> Bool
        isSentenceStop c =
            c == '。' || isQuoteOpen c || isQuoteClose c

        buildChunkText :: [Text] -> Text
        buildChunkText [single] = single
        buildChunkText revCs    = Txt.concat (reverse revCs)

        walkSegs ::
               Int
            -> Maybe (Int, Int, Int)
            -> (Int, Int, Int)
            -> [Text]
            -> [SentenceSpan]
            -> [ProseSegment]
            -> [SentenceSpan]
        walkSegs !_ mStart (eLn, eCol, eEndU16) revChunks accSpans [] =
            case mStart of
                Just (sLn, sCol, sU16)
                    | not (null revChunks) ->
                        let txt :: Text
                            txt = buildChunkText revChunks
                        in  if Txt.null (Txt.strip txt)
                                then accSpans
                                else SentenceSpan sLn sCol sU16 eEndU16 txt False eLn eCol : accSpans
                _ -> accSpans
        walkSegs !qDepth mStart lastEnd revChunks accSpans (seg : moreSegs) =
            walkText seg.segLine seg.segStartUtf16 seg.segStartCol seg.segText qDepth mStart lastEnd revChunks accSpans moreSegs

        walkText ::
               Int
            -> Int
            -> Int
            -> Text
            -> Int
            -> Maybe (Int, Int, Int)
            -> (Int, Int, Int)
            -> [Text]
            -> [SentenceSpan]
            -> [ProseSegment]
            -> [SentenceSpan]
        walkText lnNo !u16 !col remTxt !qDepth mStart lastEnd revChunks accSpans moreSegs
            | Txt.null remTxt =
                walkSegs qDepth mStart lastEnd revChunks accSpans moreSegs
            | Nothing <- mStart =
                let (leadSpaces, afterSpaces) = Txt.span Char.isSpace remTxt
                in  if Txt.null afterSpaces
                        then walkSegs qDepth Nothing lastEnd [] accSpans moreSegs
                        else
                            let !nextU16 = if Txt.null leadSpaces then u16 else u16 + utf16Length leadSpaces
                                !nextCol = if Txt.null leadSpaces then col else col + Txt.length leadSpaces
                            in  walkText lnNo nextU16 nextCol afterSpaces qDepth (Just (lnNo, nextCol, nextU16)) lastEnd [] accSpans moreSegs
            | Just startPos@(sLn, sCol, sU16) <- mStart =
                let (plain, rest) = Txt.break isSentenceStop remTxt
                in  if not (Txt.null plain)
                        then
                            let !pU16 = utf16Length plain
                                !pCp = Txt.length plain
                                !endU16 = u16 + pU16
                                !endCol = col + pCp - 1
                                !nextLast = (lnNo, endCol, endU16)
                                nextChunks :: [Text]
                                nextChunks = plain : revChunks
                            in  walkText lnNo endU16 (col + pCp) rest qDepth (Just startPos) nextLast nextChunks accSpans moreSegs
                        else case Txt.uncons rest of
                            Nothing ->
                                walkSegs qDepth (Just startPos) lastEnd revChunks accSpans moreSegs
                            Just (ch, afterCh) ->
                                let !w = charUtf16Units ch
                                    !endU16 = u16 + w
                                    !nextDepth
                                        | isQuoteOpen ch                = qDepth + 1
                                        | isQuoteClose ch && qDepth > 0 = qDepth - 1
                                        | otherwise                     = qDepth
                                    nextChunks :: [Text]
                                    nextChunks = Txt.singleton ch : revChunks
                                in  if ch == '。' && nextDepth == 0
                                        then
                                            let txt :: Text
                                                txt = buildChunkText nextChunks
                                                spanItem :: SentenceSpan
                                                spanItem = SentenceSpan sLn sCol sU16 endU16 txt True lnNo col
                                            in  walkText lnNo endU16 (col + 1) afterCh 0 Nothing (0, 0, 0) [] (spanItem : accSpans) moreSegs
                                        else
                                            walkText lnNo endU16 (col + 1) afterCh nextDepth (Just startPos) (lnNo, col, endU16) nextChunks accSpans moreSegs

    collectLongSentences ::
           Int
        -> Int
        -> [ExtensionDiagnostic]
        -> [SentenceSpan]
        -> (Int, [ExtensionDiagnostic])
    collectLongSentences threshold = goLong
      where
        goLong :: Int -> [ExtensionDiagnostic] -> [SentenceSpan] -> (Int, [ExtensionDiagnostic])
        goLong !cnt acc [] = (cnt, acc)
        goLong !cnt acc (sp : rest)
            | cnt >= maxProseDiagnostics = (cnt, acc)
            | Txt.compareLength sp.ssText threshold /= GT =
                goLong cnt acc rest
            | otherwise =
                let cleaned :: Text
                    cleaned
                        | Txt.any (\ c -> c == '《' || c == '{') sp.ssText =
                            stripRubyText True sp.ssText
                        | otherwise = sp.ssText

                    charCnt :: Int
                    charCnt = Txt.foldl' (\ !n ch -> if Char.isSpace ch then n else n + 1) 0 cleaned
                in  if charCnt > threshold
                        then
                            let diag :: ExtensionDiagnostic
                                diag = ExtensionDiagnostic
                                    { ruleId   = "long-sentence"
                                    , severity = DiagInfo
                                    , range    = DiagnosticRange sp.ssStartUtf16 sp.ssEndUtf16 sp.ssStartLine sp.ssStartCol
                                    , message  = jaEnText
                                        ("1文が " <> Txt.pack (show charCnt) <> " 文字あります（しきい値: " <> Txt.pack (show threshold) <> " 文字）。文の分割を検討してください。")
                                        ("Sentence is " <> formatCountEn charCnt "character" "characters" <> " long (threshold: " <> Txt.pack (show threshold) <> "). Consider splitting it.")
                                    , quickFix = Nothing
                                    }
                            in  goLong (cnt + 1) (diag : acc) rest
                        else goLong cnt acc rest

    collectRepeatedEndings ::
           Int
        -> Int
        -> [ExtensionDiagnostic]
        -> [SentenceSpan]
        -> (Int, [ExtensionDiagnostic])
    collectRepeatedEndings threshold = goRep Nothing 0
      where
        goRep ::
               Maybe Text
            -> Int
            -> Int
            -> [ExtensionDiagnostic]
            -> [SentenceSpan]
            -> (Int, [ExtensionDiagnostic])
        goRep _ _ !cnt acc [] = (cnt, acc)
        goRep prevEnd !runLen !cnt acc (sp : rest)
            | cnt >= maxProseDiagnostics = (cnt, acc)
            | otherwise = case classifyEnding sp of
                Nothing -> goRep Nothing 0 cnt acc rest
                Just endCls ->
                    let !nextRun = if prevEnd == Just endCls then runLen + 1 else 1
                    in  if nextRun >= threshold
                            then
                                let endLabel :: Text
                                    endLabel = endCls <> "。"
                                    endU16Len :: Int
                                    endU16Len = utf16Length endLabel
                                    endStartU16 :: Int
                                    endStartU16 = max sp.ssStartUtf16 (sp.ssEndUtf16 - endU16Len)
                                    endStartCol :: Int
                                    endStartCol = max 1 (sp.ssEndCol - Txt.length endCls)
                                    diag :: ExtensionDiagnostic
                                    diag = ExtensionDiagnostic
                                        { ruleId   = "repeated-sentence-ending"
                                        , severity = DiagWarning
                                        , range    = DiagnosticRange endStartU16 sp.ssEndUtf16 sp.ssEndLine endStartCol
                                        , message  = jaEnText
                                            ("文末「" <> endLabel <> "」が " <> Txt.pack (show nextRun) <> " 回連続しています。語尾に変化をつけることを検討してください。")
                                            ("Sentence ending \"" <> endLabel <> "\" repeats " <> formatCountEn nextRun "time" "times" <> " in a row. Consider varying sentence endings.")
                                        , quickFix = Nothing
                                        }
                                in  goRep (Just endCls) nextRun (cnt + 1) (diag : acc) rest
                            else
                                goRep (Just endCls) nextRun cnt acc rest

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
