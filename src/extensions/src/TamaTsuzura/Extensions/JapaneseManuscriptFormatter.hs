{-# LANGUAGE BangPatterns          #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 日本語小説・原稿執筆向けの書式整形を行う同梱拡張。
-- 行頭一字下げ付与／解除、三点リーダー・ダッシュ偶数化、感嘆符・疑問符後の全角アキ挿入、
-- および句読点スタイル統一を提供する。Markdown 文書では YAML Frontmatter・フェンスドコードブロック・
-- インラインコード・見出し／箇条書き／引用／テーブル構造・URL を保護する。
module TamaTsuzura.Extensions.JapaneseManuscriptFormatter
    ( japaneseManuscriptFormatterExtension
    , PunctuationStyle(..)
    , addParagraphIndentBody
    , removeParagraphIndentBody
    , normalizeNovelSymbolsBody
    , unifyPunctuationBody
    ) where

import qualified Data.Char                       as Char
import           Data.List.NonEmpty              (NonEmpty(..))
import qualified Data.Map.Strict                 as Map
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           TamaTsuzura.Common.Document     (DocumentBody(..), DocumentFormat(..))
import           TamaTsuzura.Common.ToText       (ToText(..))
import           TamaTsuzura.Common.Util         (showInt)
import           TamaTsuzura.ExtensionApi
    ( CommandExecutionProfile(..)
    , CommandFormatScope(..)
    , CommandId(..)
    , Extension(..)
    , ExtensionCategory(..)
    , ExtensionContext(..)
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
    , hasLeadingHorizontalSpace
    , isThematicBreak
    , joinLinesPreservingEnd
    , mapOutsideFencesFrom
    , splitLeadingFrontmatter
    , splitLinesPreservingEnd
    , transformProtectingCodeAndUrls
    , transformSelectionWithContext
    )

-- | 句読点統一コマンドの出力スタイル。
data PunctuationStyle
    = PunctToutenKuten
      -- ^ 「、」「。」へ統一
    | PunctCommaPeriod
      -- ^ 「，」「．」へ統一
    | PunctCommaKuten
      -- ^ 「，」「。」へ統一
    deriving (Eq, Show)

-- | 日本語小説・原稿向けの整形コマンド群を提供する同梱拡張 (オプトイン既定無効)。
japaneseManuscriptFormatterExtension :: Extension
japaneseManuscriptFormatterExtension = Extension
    { metadata = ExtensionMetadata
        { extensionId    = ExtensionId "japanese-manuscript-formatter"
        , name           = jaEnText "日本語原稿整形" "Japanese Manuscript Formatter"
        , description    = jaEnText
            "行頭一字下げ付与／解除、三点リーダー・ダッシュ偶数化、！？後全角アキ、句読点統一を行います（選択範囲対応・コード保護）。"
            "Adds/removes paragraph fullwidth indentation, normalizes ellipsis/dashes and !/? spacing, and unifies Japanese punctuation (selection-aware, code-safe)."
        , version        = defaultExtensionVersion
        , category       = CategoryFormatting
        , defaultEnabled = False
        }
    , commands =
        defaultExtensionCommand
            (CommandId "add-paragraph-indent")
            (jaEnText "行頭一字下げを付与" "Add paragraph indent")
            (jaEnText
                "地の文の段落先頭に全角スペース（　）を付与します（会話文や見出し・コードブロックは保護）。"
                "Prepends a fullwidth space to prose paragraphs while protecting dialogue, headings, and code blocks.")
            AnyFormat
            [ mkSelectParam
                "skip_dialogue"
                (jaEnText "会話文・括弧行" "Dialogue / bracket lines")
                "true"
                ( ExtensionParamOption "true" (jaEnText "一字下げしない（標準原稿）" "Skip dialogue (standard manuscript)")
                :| [ ExtensionParamOption "false" (jaEnText "会話文も一字下げする" "Indent dialogue too") ]
                )
            ]
            (\ ctx ->
                let isMd :: Bool
                    isMd = ctx.format == FormatMarkdown

                    skipDialogue :: Bool
                    skipDialogue = Map.lookup "skip_dialogue" ctx.params /= Just "false"

                    (nextBody, nextSel, changed) =
                        transformSelectionWithContext
                            ctx.selection
                            isMd
                            (addParagraphIndentWithCtx isMd skipDialogue)
                            ctx.body
                in  Right (defaultExtensionResult nextBody)
                        { summary       = Just (formatLineChangeSummary "行頭一字下げを付与しました" "Added paragraph indentation" changed)
                        , nextSelection = nextSel
                        })
        :| [ defaultExtensionCommand
                (CommandId "remove-paragraph-indent")
                (jaEnText "行頭一字下げを解除" "Remove paragraph indent")
                (jaEnText
                    "各段落先頭の全角スペース（　）を解除します（コードブロック・Frontmatter は保護）。"
                    "Removes leading fullwidth spaces from paragraphs while protecting code blocks and Frontmatter.")
                AnyFormat
                [ mkSelectParam
                    "mode"
                    (jaEnText "解除範囲" "Removal scope")
                    "single"
                    ( ExtensionParamOption "single" (jaEnText "先頭 1 文字のみ解除" "Remove 1 leading space")
                    :| [ ExtensionParamOption "all" (jaEnText "先頭の連続全角空白をすべて解除" "Remove all leading fullwidth spaces") ]
                    )
                ]
                (\ ctx ->
                    let isMd :: Bool
                        isMd = ctx.format == FormatMarkdown

                        removeAll :: Bool
                        removeAll = Map.lookup "mode" ctx.params == Just "all"

                        (nextBody, nextSel, changed) =
                            transformSelectionWithContext
                                ctx.selection
                                isMd
                                (removeParagraphIndentWithCtx isMd removeAll)
                                ctx.body
                    in  Right (defaultExtensionResult nextBody)
                            { summary       = Just (formatLineChangeSummary "行頭一字下げを解除しました" "Removed paragraph indentation" changed)
                            , nextSelection = nextSel
                            })
           , withExecutionProfile (TransformCommand True)
                (defaultExtensionCommand
                    (CommandId "normalize-novel-symbols")
                    (jaEnText "三点リーダー・ダッシュ・！？後アキ整形" "Normalize ellipsis, dashes & !/? spacing")
                    (jaEnText
                        "三点リーダー（……）とダッシュ（――）の偶数化、および「！」「？」直後の全角アキ挿入を行います。"
                        "Pairs ellipses and dashes evenly and inserts fullwidth space after ! and ?.")
                    AnyFormat
                    [ mkSelectParam
                        "convert_ascii_ellipsis"
                        (jaEnText "... / ・・・ 変換" "... / ・・・ conversion")
                        "true"
                        ( ExtensionParamOption "true" (jaEnText "…… へ変換して偶数化" "Convert to …… and pair evenly")
                        :| [ ExtensionParamOption "false" (jaEnText "… のみ偶数化" "Pair … only") ]
                        )
                    , mkSelectParam
                        "dash_char"
                        (jaEnText "ダッシュ文字" "Dash character")
                        "horizontal_bar"
                        ( ExtensionParamOption "horizontal_bar" (jaEnText "―（ホリゾンタルバー）" "― (Horizontal bar)")
                        :| [ ExtensionParamOption "em_dash" (jaEnText "—（エムダッシュ）" "— (Em dash)") ]
                        )
                    ]
                    (\ ctx ->
                        let isMd :: Bool
                            isMd = ctx.format == FormatMarkdown

                            convAscii :: Bool
                            convAscii = Map.lookup "convert_ascii_ellipsis" ctx.params /= Just "false"

                            dashUnit :: Text
                            dashUnit = if Map.lookup "dash_char" ctx.params == Just "em_dash" then "—" else "―"

                            (nextBody, nextSel, changed) =
                                transformSelectionWithContext
                                    ctx.selection
                                    isMd
                                    (normalizeNovelSymbolsWithCtx isMd convAscii dashUnit)
                                    ctx.body
                        in  Right (defaultExtensionResult nextBody)
                                { summary       = Just (formatPlaceChangeSummary "三点リーダー・ダッシュ・！？後アキを整形しました" "Formatted ellipsis, dashes, and !/? spacing" changed)
                                , nextSelection = nextSel
                                }))
           , withExecutionProfile (TransformCommand True)
                (defaultExtensionCommand
                    (CommandId "unify-punctuation")
                    (jaEnText "句読点を統一" "Unify Japanese punctuation")
                    (jaEnText
                        "本文内の全角句読点（、。 / ，． / ，。）を指定スタイルへ統一します（コード・URL は保護）。"
                        "Unifies Japanese punctuation styles across prose while protecting code and URLs.")
                    AnyFormat
                    [ mkSelectParam
                        "style"
                        (jaEnText "句読点スタイル" "Punctuation style")
                        "touten_kuten"
                        ( ExtensionParamOption "touten_kuten" (jaEnText "「、」「。」（標準和文）" "「、」「。」 (Standard Japanese)")
                        :| [ ExtensionParamOption "comma_period" (jaEnText "「，」「．」（論文・技術文書）" "「，」「．」 (Academic / Technical)")
                           , ExtensionParamOption "comma_kuten" (jaEnText "「，」「。」（横書き折衷）" "「，」「。」 (Horizontal hybrid)")
                           ]
                        )
                    ]
                    (\ ctx ->
                        let isMd :: Bool
                            isMd = ctx.format == FormatMarkdown

                            style :: PunctuationStyle
                            style = case Map.lookup "style" ctx.params of
                                Just "comma_period" -> PunctCommaPeriod
                                Just "comma_kuten"  -> PunctCommaKuten
                                _                   -> PunctToutenKuten

                            (nextBody, nextSel, changed) =
                                transformSelectionWithContext
                                    ctx.selection
                                    isMd
                                    (unifyPunctuationWithCtx isMd style)
                                    ctx.body
                        in  Right (defaultExtensionResult nextBody)
                                { summary       = Just (formatCharChangeSummary "句読点を統一しました" "Unified punctuation" changed)
                                , nextSelection = nextSel
                                }))
           ]
    }

-- | 地の文の段落先頭に全角スペース（　）を付与し、変更行数を返す。
addParagraphIndentBody :: Bool -> Bool -> DocumentBody -> (DocumentBody, Int)
addParagraphIndentBody isMd skipDialogue =
    addParagraphIndentWithCtx isMd skipDialogue Nothing True True

addParagraphIndentWithCtx ::
       Bool
    -> Bool
    -> Maybe FenceState
    -> Bool
    -> Bool
    -> DocumentBody
    -> (DocumentBody, Int)
addParagraphIndentWithCtx isMd skipDialogue initFence startsAtBol allowFm =
    applyWithFrontmatterProtection isMd allowFm
        (mapOutsideFencesFrom initFence startsAtBol isMd (indentLine isMd skipDialogue))

indentLine :: Bool -> Bool -> Bool -> Text -> (Text, Int)
indentLine isMd skipDialogue isBol line
    | not isBol                           = (line, 0)
    | Txt.null (Txt.strip line)           = (line, 0)
    | "\x3000" `Txt.isPrefixOf` line      = (line, 0)
    | hasLeadingHorizontalSpace line      = (line, 0)
    | isMd && isMarkdownBlockPrefix line  = (line, 0)
    | skipDialogue && isDialogueLead line = (line, 0)
    | otherwise                           = ("\x3000" <> line, 1)

-- | 各段落先頭の全角スペース（　）を解除し、変更行数を返す。
removeParagraphIndentBody :: Bool -> Bool -> DocumentBody -> (DocumentBody, Int)
removeParagraphIndentBody isMd removeAll =
    removeParagraphIndentWithCtx isMd removeAll Nothing True True

removeParagraphIndentWithCtx ::
       Bool
    -> Bool
    -> Maybe FenceState
    -> Bool
    -> Bool
    -> DocumentBody
    -> (DocumentBody, Int)
removeParagraphIndentWithCtx isMd removeAll initFence startsAtBol allowFm =
    applyWithFrontmatterProtection isMd allowFm
        (mapOutsideFencesFrom initFence startsAtBol isMd (outdentLine removeAll))

outdentLine :: Bool -> Bool -> Text -> (Text, Int)
outdentLine removeAll isBol line
    | not isBol = (line, 0)
    | removeAll =
        let stripped :: Text
            stripped = Txt.dropWhile (== '\x3000') line
        in  if Txt.length stripped < Txt.length line
                then (stripped, 1)
                else (line, 0)
    | otherwise = case Txt.stripPrefix "\x3000" line of
        Just rest -> (rest, 1)
        Nothing   -> (line, 0)

-- | 三点リーダー・ダッシュの偶数化および「！」「？」後の全角アキ挿入を行い、変更箇所数を返す。
normalizeNovelSymbolsBody :: Bool -> Bool -> Text -> DocumentBody -> (DocumentBody, Int)
normalizeNovelSymbolsBody isMd convAscii dashUnit =
    normalizeNovelSymbolsWithCtx isMd convAscii dashUnit Nothing True True

normalizeNovelSymbolsWithCtx ::
       Bool
    -> Bool
    -> Text
    -> Maybe FenceState
    -> Bool
    -> Bool
    -> DocumentBody
    -> (DocumentBody, Int)
normalizeNovelSymbolsWithCtx isMd convAscii dashUnit initFence startsAtBol allowFm =
    applyWithFrontmatterProtection isMd allowFm
        (mapOutsideFencesFrom initFence startsAtBol isMd (normalizeNovelLine isMd convAscii dashUnit))

normalizeNovelLine :: Bool -> Bool -> Text -> Bool -> Text -> (Text, Int)
normalizeNovelLine isMd convAscii dashUnit isBol line
    | isMd && isBol && isThematicBreak line = (line, 0)
    | otherwise =
        transformProtectingCodeAndUrls isMd (normalizeNovelSegment convAscii dashUnit) line

normalizeNovelSegment :: Bool -> Text -> Bool -> Text -> (Text, Int)
normalizeNovelSegment convAscii dashUnit followedByProtected raw =
    let (s1, c1) = normalizeEllipsesAndDashes convAscii dashUnit raw
        (s2, c2) = insertSpaceAfterExclamQuestion followedByProtected s1
    in  (s2, c1 + c2)

normalizeEllipsesAndDashes :: Bool -> Text -> Text -> (Text, Int)
normalizeEllipsesAndDashes convAscii dashUnit = go 0 []
  where
    go :: Int -> [Text] -> Text -> (Text, Int)
    go !cnt acc remTxt = case Txt.uncons remTxt of
        Nothing -> (Txt.concat (reverse acc), cnt)
        Just (ch, afterCh)
            | ch == '…' || ch == '‥' ->
                let (run, rest) = Txt.span (\ c -> c == '…' || c == '‥') remTxt
                    units :: Int
                    units = Txt.foldl' (\ n c -> n + if c == '‥' then 2 else 1) 0 run
                    evenCount :: Int
                    evenCount = if even units then units else units + 1
                    replacement :: Text
                    replacement = Txt.replicate evenCount "…"
                    delta :: Int
                    delta = if replacement == run then 0 else 1
                in  go (cnt + delta) (replacement : acc) rest
            | convAscii && ch == '.' ->
                let (dots, rest) = Txt.span (== '.') remTxt
                    dotLen :: Int
                    dotLen = Txt.length dots
                in  if dotLen >= 3
                        then
                            let groups :: Int
                                groups = (dotLen + 2) `div` 3
                                evenCount :: Int
                                evenCount = if even groups then groups else groups + 1
                                replacement :: Text
                                replacement = Txt.replicate evenCount "…"
                            in  go (cnt + 1) (replacement : acc) rest
                        else go cnt (dots : acc) rest
            | convAscii && (ch == '・' || ch == '･') ->
                let (midDots, rest) = Txt.span (\ c -> c == '・' || c == '･') remTxt
                    dotLen :: Int
                    dotLen = Txt.length midDots
                in  if dotLen >= 3
                        then
                            let groups :: Int
                                groups = (dotLen + 2) `div` 3
                                evenCount :: Int
                                evenCount = if even groups then groups else groups + 1
                                replacement :: Text
                                replacement = Txt.replicate evenCount "…"
                            in  go (cnt + 1) (replacement : acc) rest
                        else go cnt (midDots : acc) rest
            | ch == '―' || ch == '—' ->
                let (dashes, rest) = Txt.span isDashChar remTxt
                    dashLen :: Int
                    dashLen = Txt.length dashes
                    evenCount :: Int
                    evenCount = if even dashLen then dashLen else dashLen + 1
                    replacement :: Text
                    replacement = Txt.replicate evenCount dashUnit
                    delta :: Int
                    delta = if replacement == dashes then 0 else 1
                in  go (cnt + delta) (replacement : acc) rest
            | ch == '─' ->
                let (bars, rest) = Txt.span (== '─') remTxt
                    barLen :: Int
                    barLen = Txt.length bars
                in  if barLen >= 2
                        then
                            let evenCount :: Int
                                evenCount = if even barLen then barLen else barLen + 1
                                replacement :: Text
                                replacement = Txt.replicate evenCount dashUnit
                            in  go (cnt + 1) (replacement : acc) rest
                        else go cnt (bars : acc) rest
            | otherwise ->
                let (plain, rest) = Txt.break isSymbolStart remTxt
                in  if Txt.null plain
                        then go cnt (Txt.singleton ch : acc) afterCh
                        else go cnt (plain : acc) rest

    isDashChar :: Char -> Bool
    isDashChar c = c == '―' || c == '—' || c == '─'

    isSymbolStart :: Char -> Bool
    isSymbolStart c =
        c == '…' || c == '‥' || c == '―' || c == '—' || c == '─'
            || (convAscii && (c == '.' || c == '・' || c == '･'))

insertSpaceAfterExclamQuestion :: Bool -> Text -> (Text, Int)
insertSpaceAfterExclamQuestion followedByProtected = go 0 []
  where
    go :: Int -> [Text] -> Text -> (Text, Int)
    go !cnt acc remTxt
        | Txt.null remTxt = (Txt.concat (reverse acc), cnt)
        | otherwise =
            let (before, atBang) = Txt.break isFullwidthBangQ remTxt
            in  if Txt.null atBang
                    then (Txt.concat (reverse (before : acc)), cnt)
                    else
                        let (bangRun, afterBang) = Txt.span isFullwidthBangQ atBang
                            needsSpace :: Bool
                            needsSpace = case Txt.uncons afterBang of
                                Nothing          -> followedByProtected
                                Just (nextCh, _) -> not (isNoSpaceAfterBangQ nextCh)
                        in  if needsSpace
                                then go (cnt + 1) ("\x3000" : bangRun : before : acc) afterBang
                                else go cnt (bangRun : before : acc) afterBang

    isFullwidthBangQ :: Char -> Bool
    isFullwidthBangQ c = c == '！' || c == '？'

    isNoSpaceAfterBangQ :: Char -> Bool
    isNoSpaceAfterBangQ c =
        Char.isSpace c
            || c `elem` ("」』）)】〉》］]”’\"'、。，．…‥―—─・！？!?*_~}`|" :: [Char])

-- | 本文内の全角句読点を指定スタイルへ統一し、置換文字数を返す。
unifyPunctuationBody :: Bool -> PunctuationStyle -> DocumentBody -> (DocumentBody, Int)
unifyPunctuationBody isMd style =
    unifyPunctuationWithCtx isMd style Nothing True True

unifyPunctuationWithCtx ::
       Bool
    -> PunctuationStyle
    -> Maybe FenceState
    -> Bool
    -> Bool
    -> DocumentBody
    -> (DocumentBody, Int)
unifyPunctuationWithCtx isMd style initFence startsAtBol allowFm =
    applyWithFrontmatterProtection isMd allowFm
        (mapOutsideFencesFrom initFence startsAtBol isMd (\ _ -> unifyPunctLine isMd style))

unifyPunctLine :: Bool -> PunctuationStyle -> Text -> (Text, Int)
unifyPunctLine isMd style = transformProtectingCodeAndUrls isMd (const replaceSegment)
  where
    replaceSegment :: Text -> (Text, Int)
    replaceSegment seg =
        let changed :: Int
            changed = Txt.foldl' (\ !cnt ch -> if mapPunct ch /= ch then cnt + 1 else cnt) 0 seg
        in  if changed == 0
                then (seg, 0)
                else (Txt.map mapPunct seg, changed)

    mapPunct :: Char -> Char
    mapPunct ch = case style of
        PunctToutenKuten -> case ch of
            '，' -> '、'
            '．' -> '。'
            _    -> ch
        PunctCommaPeriod -> case ch of
            '、' -> '，'
            '。' -> '．'
            _    -> ch
        PunctCommaKuten -> case ch of
            '、' -> '，'
            '．' -> '。'
            _    -> ch

applyWithFrontmatterProtection ::
       Bool
    -> Bool
    -> ([Text] -> ([Text], Int))
    -> DocumentBody
    -> (DocumentBody, Int)
applyWithFrontmatterProtection isMd allowFm fn body =
    let (rawLines, hadTrailing) = splitLinesPreservingEnd (toText body)
        (outLines, count) =
            if isMd && allowFm
                then case splitLeadingFrontmatter rawLines of
                    Just (fmLines, restLines) ->
                        let (nextRest, c) = fn restLines
                        in  (fmLines <> nextRest, c)
                    Nothing -> fn rawLines
                else fn rawLines
    in  (DocumentBody (joinLinesPreservingEnd outLines hadTrailing), count)

isDialogueLead :: Text -> Bool
isDialogueLead line = case Txt.uncons line of
    Nothing -> False
    Just (c, _) ->
        c `elem` ("「『（(【〈《［[―—─…" :: [Char])

isMarkdownBlockPrefix :: Text -> Bool
isMarkdownBlockPrefix line =
    isThematicBreak line
        || isAtxHeading line
        || ">" `Txt.isPrefixOf` line
        || "|" `Txt.isPrefixOf` line
        || "<!--" `Txt.isPrefixOf` line
        || isUnorderedList line
        || isOrderedList line
        || isRefOrFootnoteDef line
  where
    isAtxHeading :: Text -> Bool
    isAtxHeading s =
        let (hashes, rest) = Txt.span (== '#') s
            lvl :: Int
            lvl = Txt.length hashes
        in  lvl >= 1 && lvl <= 6 && (Txt.null rest || hasLeadingHorizontalSpace rest)

    isUnorderedList :: Text -> Bool
    isUnorderedList s = case Txt.uncons s of
        Just (m, r) | (m == '-' || m == '*' || m == '+') && hasLeadingHorizontalSpace r -> True
        _                                                                              -> False

    isOrderedList :: Text -> Bool
    isOrderedList s =
        let (digits, rest) = Txt.span Char.isDigit s
        in  not (Txt.null digits)
                && Txt.length digits <= 9
                && case Txt.uncons rest of
                    Just (d, r) | (d == '.' || d == ')') && hasLeadingHorizontalSpace r -> True
                    _                                                                   -> False

    isRefOrFootnoteDef :: Text -> Bool
    isRefOrFootnoteDef s = case Txt.stripPrefix "[" s of
        Just afterOpen ->
            let (lbl, rest) = Txt.breakOn "]:" afterOpen
            in  not (Txt.null lbl)
                    && not (Txt.any (\ c -> c == '[' || c == ']') lbl)
                    && case Txt.stripPrefix "]:" rest of
                        Just afterColon -> Txt.null afterColon || hasLeadingHorizontalSpace afterColon
                        Nothing         -> False
        Nothing -> False

formatLineChangeSummary :: Text -> Text -> Int -> LocalizedText
formatLineChangeSummary jaPrefix enPrefix changed
    | changed > 0 = jaEnText
        (jaPrefix <> "（" <> showInt changed <> " 行変更）。")
        (enPrefix <> " (" <> formatCountEn changed "line" "lines" <> " updated).")
    | otherwise = jaEnText
        (jaPrefix <> "（変更対象なし）。")
        (enPrefix <> " (no changes).")

formatPlaceChangeSummary :: Text -> Text -> Int -> LocalizedText
formatPlaceChangeSummary jaPrefix enPrefix changed
    | changed > 0 = jaEnText
        (jaPrefix <> "（" <> showInt changed <> " 箇所変更）。")
        (enPrefix <> " (" <> formatCountEn changed "place" "places" <> " updated).")
    | otherwise = jaEnText
        (jaPrefix <> "（変更対象なし）。")
        (enPrefix <> " (no changes).")

formatCharChangeSummary :: Text -> Text -> Int -> LocalizedText
formatCharChangeSummary jaPrefix enPrefix changed
    | changed > 0 = jaEnText
        (jaPrefix <> "（" <> showInt changed <> " 文字変換）。")
        (enPrefix <> " (" <> formatCountEn changed "character" "characters" <> " converted).")
    | otherwise = jaEnText
        (jaPrefix <> "（変換対象なし）。")
        (enPrefix <> " (no changes).")
