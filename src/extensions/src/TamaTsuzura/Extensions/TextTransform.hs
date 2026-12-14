{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 行ソート・重複行除去・全角英数半角化などの汎用テキスト変換を提供する同梱拡張。
-- 既定では無効 (@defaultEnabled = False@) とし、拡張管理 UI からの有効化・実行フローを検証可能にする。
module TamaTsuzura.Extensions.TextTransform
    ( textTransformExtension
    , sortDocumentLines
    , dedupeDocumentLines
    , normalizeFullwidthAlnum
    , normalizeFullwidthAlnumWithProtection
    , addLinePrefixSuffix
    ) where

import qualified Data.Char                       as Char
import           Data.List                       (sort, sortBy)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe)
import           Data.Ord                        (Down(..), comparing)
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           TamaTsuzura.Common.Document     (DocumentBody(..))
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId(..)
    , CommandName(..)
    , Extension(..)
    , ExtensionCategory(..)
    , ExtensionCommand(..)
    , ExtensionContext(..)
    , ExtensionId(..)
    , ExtensionMetadata(..)
    , ExtensionName(..)
    , ExtensionParamOption(..)
    , ExtensionResult(..)
    , TextSelection(..)
    , defaultExtensionCommand
    , defaultExtensionResult
    , defaultExtensionVersion
    , mkBoolParam
    , mkSelectParam
    , mkTextParam
    , parseBoolParam
    , selectionRange
    )
import           TamaTsuzura.Extensions.Internal
    ( FenceState
    , formatCountEn
    , isClosingFence
    , isEnglishLocale
    , joinLinesPreservingEnd
    , mapLinesPreservingEnd
    , normalizeLineEndings
    , parseOpeningFence
    , splitLinesPreservingEnd
    , transformSelectedRange
    )

-- | 汎用テキスト変換コマンド群を提供する同梱拡張 (オプトイン既定無効)。
textTransformExtension :: Extension
textTransformExtension = Extension
    { metadata = ExtensionMetadata
        { extensionId    = ExtensionId "text-transform"
        , name           = ExtensionName "テキスト変換"
        , description    = "行のソート・重複行の除去・全角英数の半角統一・接頭辞/接尾辞付与を行います（選択範囲対応）。"
        , version        = defaultExtensionVersion
        , category       = CategoryTextTransform
        , defaultEnabled = False
        }
    , commands =
        [ defaultExtensionCommand
            (CommandId "sort-lines")
            (CommandName "行をソート")
            "本文または選択範囲の行を辞書順（昇順／降順）に並び替えます。"
            False
            [ mkSelectParam
                "order"
                "並び順"
                "asc"
                [ ExtensionParamOption "asc" "昇順 (A → Z)"
                , ExtensionParamOption "desc" "降順 (Z → A)"
                ]
            ]
            (\ ctx ->
                let isDesc :: Bool
                    isDesc = Map.lookup "order" ctx.params == Just "desc"
                    sortFn :: DocumentBody -> DocumentBody
                    sortFn = if isDesc then mapLinesPreservingEnd (sortBy (comparing Down)) else sortDocumentLines
                    (next, nextSel) = transformSelectedRange ctx.selection sortFn ctx.body
                    summaryTxt :: Text
                    summaryTxt
                        | isEnglishLocale ctx.locale =
                            if isDesc then "Sorted lines in descending order." else "Sorted lines in ascending order."
                        | otherwise =
                            if isDesc then "行を降順ソートしました。" else "行を昇順ソートしました。"
                in  Right (defaultExtensionResult next)
                        { summary       = Just summaryTxt
                        , nextSelection = nextSel
                        })
        , defaultExtensionCommand
            (CommandId "dedupe-lines")
            (CommandName "重複行を除去")
            "初出順を保ったまま重複する行を除去します（選択範囲がある場合は選択範囲のみ）。"
            False
            []
            (\ ctx ->
                let (next, nextSel) = transformSelectedRange ctx.selection dedupeDocumentLines ctx.body
                in  Right (defaultExtensionResult next)
                        { summary       = Just (if isEnglishLocale ctx.locale then "Removed duplicate lines." else "重複する行を除去しました。")
                        , nextSelection = nextSel
                        })
        , defaultExtensionCommand
            (CommandId "normalize-fullwidth-alnum")
            (CommandName "全角英数を半角へ統一")
            "全角の英数字 (０-９, Ａ-Ｚ, ａ-ｚ) と全角スペースを半角へ変換します（選択範囲対応・既定でコード／URL／行頭字下げを保護）。"
            False
            [ mkSelectParam
                "protect_context"
                "保護対象"
                "code_url_indent"
                [ ExtensionParamOption "code_url_indent" "コード・URL・行頭字下げを保護"
                , ExtensionParamOption "none" "すべて変換（保護なし）"
                ]
            ]
            (\ ctx ->
                let protectContext :: Bool
                    protectContext = Map.lookup "protect_context" ctx.params /= Just "none"

                    (next, nextSel, convertedCount) =
                        runNormalizeFullwidthAlnum protectContext ctx.selection ctx.body

                    summaryText :: Text
                    summaryText
                        | isEnglishLocale ctx.locale && convertedCount > 0 =
                            "Converted fullwidth alphanumerics to halfwidth (" <> formatCountEn convertedCount "character" "characters" <> ")."
                        | isEnglishLocale ctx.locale =
                            "No fullwidth alphanumerics to convert."
                        | convertedCount > 0 =
                            "全角英数字を半角へ統一しました（" <> Txt.pack (show convertedCount) <> " 文字変換）。"
                        | otherwise =
                            "全角英数字を半角へ統一しました（変換対象なし）。"
                in  Right (defaultExtensionResult next)
                        { summary       = Just summaryText
                        , nextSelection = nextSel
                        })
        , (defaultExtensionCommand
            (CommandId "prefix-suffix-lines")
            (CommandName "各行へ接頭辞・接尾辞を付与")
            "本文または選択範囲の各行の行頭・行末へ指定文字列を一括付与します（実行時に対話入力）。"
            False
            [ mkTextParam "prefix" "行頭の接頭辞" "" (Just "例: > ")
            , mkTextParam "suffix" "行末の接尾辞" "" (Just "例: 、")
            , mkBoolParam "skip_blank" "空行をスキップ" True
            ]
            (\ ctx ->
                let prefixTxt :: Text
                    prefixTxt = fromMaybe "" (Map.lookup "prefix" ctx.params)

                    suffixTxt :: Text
                    suffixTxt = fromMaybe "" (Map.lookup "suffix" ctx.params)

                    skipBlank :: Bool
                    skipBlank = parseBoolParam True (fromMaybe "true" (Map.lookup "skip_blank" ctx.params))
                in  if Txt.null prefixTxt && Txt.null suffixTxt
                        then Right (defaultExtensionResult ctx.body)
                            { summary = Just (if isEnglishLocale ctx.locale then "No changes made because both prefix and suffix are empty." else "接頭辞・接尾辞が未指定のため変更はありませんでした。") }
                        else
                            let (next, nextSel) =
                                    transformSelectedRange
                                        ctx.selection
                                        (addLinePrefixSuffix prefixTxt suffixTxt skipBlank)
                                        ctx.body
                            in  Right (defaultExtensionResult next)
                                    { summary       = Just (if isEnglishLocale ctx.locale then "Applied prefix/suffix to lines." else "各行へ接頭辞・接尾辞を付与しました。")
                                    , nextSelection = nextSel
                                    }))
            { promptOnRun = True }
        ]
    , transformBuffer = normalizeFullwidthAlnum
    }

-- | 本文の各行を昇順に並び替える (CRLF は LF へ正規化し、末尾改行の有無を保持)。
sortDocumentLines :: DocumentBody -> DocumentBody
sortDocumentLines = mapLinesPreservingEnd sort

-- | 本文から重複行を初出順を保って除去する (CRLF は LF へ正規化し、末尾改行の有無を保持)。
dedupeDocumentLines :: DocumentBody -> DocumentBody
dedupeDocumentLines = mapLinesPreservingEnd (go Set.empty)
  where
    go :: Set Text -> [Text] -> [Text]
    go _    []            = []
    go seen (line : rest)
        | Set.member line seen = go seen rest
        | otherwise            = line : go (Set.insert line seen) rest

-- | 全角英数字 (@０-９@, @Ａ-Ｚ@, @ａ-ｚ@) および全角スペース (@　@) を半角へ変換する (保護なし・全文対象)。
normalizeFullwidthAlnum :: DocumentBody -> DocumentBody
normalizeFullwidthAlnum = normalizeFullwidthAlnumWithProtection False

-- | 全角英数字および全角スペースを半角へ変換する。
-- 第 1 引数が 'True' の場合、フェンスドコードブロック・インラインコードスパン・HTTP(S) URL・
-- 各行先頭の字下げ全角スペースを保護して変換対象から除外する。
normalizeFullwidthAlnumWithProtection :: Bool -> DocumentBody -> DocumentBody
normalizeFullwidthAlnumWithProtection protectContext body =
    fst (normalizeFullwidthAlnumCounted protectContext Nothing True body)

runNormalizeFullwidthAlnum ::
       Bool
    -> Maybe TextSelection
    -> DocumentBody
    -> (DocumentBody, Maybe TextSelection, Int)
runNormalizeFullwidthAlnum protectContext mSel body = case mSel of
    Just sel ->
        let raw :: Text
            raw = normalizeLineEndings (toText body)

            totalUtf16 :: Int
            totalUtf16 = utf16Length raw

            (rawStart, rawEnd) = selectionRange sel

            startU16 :: Int
            startU16 = min totalUtf16 rawStart

            endU16 :: Int
            endU16 = min totalUtf16 rawEnd
        in  if startU16 < endU16
                then
                    let (before, rest) = splitAtUtf16 startU16 raw
                        (selected, after) = splitAtUtf16 (endU16 - startU16) rest
                        startsAtBol :: Bool
                        startsAtBol = Txt.null before || "\n" `Txt.isSuffixOf` before
                        initFence :: Maybe FenceState
                        initFence =
                            if protectContext
                                then fenceStateBeforePrefix before
                                else Nothing
                        (DocumentBody replaced, converted) =
                            normalizeFullwidthAlnumCounted protectContext initFence startsAtBol (DocumentBody selected)
                        nextStart :: Int
                        nextStart = utf16Length before
                        nextEnd :: Int
                        nextEnd = nextStart + utf16Length replaced
                    in  (DocumentBody (before <> replaced <> after), Just (TextSelection nextStart nextEnd), converted)
                else
                    let (nextBody, converted) = normalizeFullwidthAlnumCounted protectContext Nothing True body
                    in  (nextBody, Nothing, converted)
    Nothing ->
        let (nextBody, converted) = normalizeFullwidthAlnumCounted protectContext Nothing True body
        in  (nextBody, Nothing, converted)
  where
    charUtf16Units :: Char -> Int
    charUtf16Units ch = if Char.ord ch > 0xFFFF then 2 else 1

    utf16Length :: Text -> Int
    utf16Length = Txt.foldl' (\ acc ch -> acc + charUtf16Units ch) 0

    splitAtUtf16 :: Int -> Text -> (Text, Text)
    splitAtUtf16 targetUnits txt =
        Txt.splitAt (go 0 0 txt) txt
      where
        go :: Int -> Int -> Text -> Int
        go u16Acc cpAcc remTxt
            | u16Acc >= targetUnits = cpAcc
            | otherwise = case Txt.uncons remTxt of
                Nothing -> cpAcc
                Just (ch, restTxt) ->
                    let nextU16 :: Int
                        nextU16 = u16Acc + charUtf16Units ch
                    in  if nextU16 > targetUnits
                            then cpAcc
                            else go nextU16 (cpAcc + 1) restTxt

    fenceStateBeforePrefix :: Text -> Maybe FenceState
    fenceStateBeforePrefix prefix =
        let completedLines :: [Text]
            completedLines = case Txt.breakOnEnd "\n" prefix of
                ("", _)      -> []
                (withNl, _)  ->
                    let (ls, _) = splitLinesPreservingEnd withNl
                    in  ls
        in  foldl' stepFence Nothing completedLines

    stepFence :: Maybe FenceState -> Text -> Maybe FenceState
    stepFence Nothing line = parseOpeningFence line
    stepFence (Just fence) line
        | isClosingFence fence line = Nothing
        | otherwise                 = Just fence

normalizeFullwidthAlnumCounted ::
       Bool
    -> Maybe FenceState
    -> Bool
    -> DocumentBody
    -> (DocumentBody, Int)
normalizeFullwidthAlnumCounted False _ _ body =
    let (convertedTxt, cnt) = convertUnprotectedText (toText body)
    in  (DocumentBody convertedTxt, cnt)
normalizeFullwidthAlnumCounted True initFence firstLineAtBol body =
    let (ls, hadTrailingNewline) = splitLinesPreservingEnd (toText body)
        (outLines, totalCount) = goLines initFence firstLineAtBol ls
    in  (DocumentBody (joinLinesPreservingEnd outLines hadTrailingNewline), totalCount)
  where
    goLines :: Maybe FenceState -> Bool -> [Text] -> ([Text], Int)
    goLines _ _ [] = ([], 0)
    goLines mFence atBol (line : rest) = case mFence of
        Just fence ->
            let nextFence :: Maybe FenceState
                nextFence = if atBol && isClosingFence fence line then Nothing else Just fence
                (restOut, restCnt) = goLines nextFence True rest
            in  (line : restOut, restCnt)
        Nothing
            | atBol, Just opened <- parseOpeningFence line ->
                let (restOut, restCnt) = goLines (Just opened) True rest
                in  (line : restOut, restCnt)
            | otherwise ->
                let (convertedLine, lineCnt) = convertProtectedLine atBol line
                    (restOut, restCnt) = goLines Nothing True rest
                in  (convertedLine : restOut, lineCnt + restCnt)

    convertProtectedLine :: Bool -> Text -> (Text, Int)
    convertProtectedLine atBol line =
        let (leadingIndent, bodyPart) =
                if atBol
                    then Txt.span isIndentSpace line
                    else ("", line)
            (convertedPart, cnt) = scanProtectedSegments True bodyPart
        in  (leadingIndent <> convertedPart, cnt)

    isIndentSpace :: Char -> Bool
    isIndentSpace ch = ch == '\x3000' || ch == ' ' || ch == '\t'

    scanProtectedSegments :: Bool -> Text -> (Text, Int)
    scanProtectedSegments = go [] 0
      where
        go :: [Text] -> Int -> Bool -> Text -> (Text, Int)
        go acc !cnt _ remTxt | Txt.null remTxt =
            (Txt.concat (reverse acc), cnt)
        go acc !cnt prevBoundary remTxt = case Txt.uncons remTxt of
            Nothing -> (Txt.concat (reverse acc), cnt)
            Just ('`', _) ->
                let (ticks, afterOpen) = Txt.span (== '`') remTxt
                    tickLen :: Int
                    tickLen = Txt.length ticks
                in  case findClosingTicks tickLen afterOpen of
                        Just (insideAndClose, afterClose) ->
                            go ((ticks <> insideAndClose) : acc) cnt True afterClose
                        Nothing ->
                            go (ticks : acc) cnt True afterOpen
            Just (ch, rest)
                | prevBoundary && isHttpUrlStart remTxt ->
                    let (urlToken, afterUrl) = takeUrlToken remTxt
                    in  go (urlToken : acc) cnt True afterUrl
                | otherwise ->
                    let converted :: Char
                        converted = convertFullwidthChar ch
                        nextCnt :: Int
                        nextCnt = if converted /= ch then cnt + 1 else cnt
                        nextBoundary :: Bool
                        nextBoundary = not (Char.isAscii ch && (Char.isAlphaNum ch || ch == '_'))
                    in  go (Txt.singleton converted : acc) nextCnt nextBoundary rest

    findClosingTicks :: Int -> Text -> Maybe (Text, Text)
    findClosingTicks targetLen = search ""
      where
        search :: Text -> Text -> Maybe (Text, Text)
        search prefix remTxt =
            let (nonTicks, atTicks) = Txt.break (== '`') remTxt
            in  if Txt.null atTicks
                    then Nothing
                    else
                        let (ticks, afterTicks) = Txt.span (== '`') atTicks
                            consumed :: Text
                            consumed = prefix <> nonTicks <> ticks
                        in  if Txt.length ticks == targetLen
                                then Just (consumed, afterTicks)
                                else search consumed afterTicks

    isHttpUrlStart :: Text -> Bool
    isHttpUrlStart txt =
        let lowered :: Text
            lowered = Txt.toLower (Txt.take 8 txt)
        in  ("http://" `Txt.isPrefixOf` lowered && Txt.length txt > 7)
                || ("https://" `Txt.isPrefixOf` lowered && Txt.length txt > 8)

    takeUrlToken :: Text -> (Text, Text)
    takeUrlToken txt =
        let len :: Int
            len = scanUrl 0 0 txt
        in  Txt.splitAt len txt
      where
        scanUrl :: Int -> Int -> Text -> Int
        scanUrl !consumed !parenDepth remTxt = case Txt.uncons remTxt of
            Nothing -> consumed
            Just (ch, rest)
                | ch == '(' ->
                    scanUrl (consumed + 1) (parenDepth + 1) rest
                | ch == ')' ->
                    if parenDepth > 0
                        then scanUrl (consumed + 1) (parenDepth - 1) rest
                        else consumed
                | isUrlStopChar ch -> consumed
                | otherwise ->
                    scanUrl (consumed + 1) parenDepth rest

    isUrlStopChar :: Char -> Bool
    isUrlStopChar ch =
        Char.isSpace ch
            || ch == '>'
            || ch == ']'
            || ch == '"'
            || ch == '\''
            || ch == '`'
            || ch == '」'
            || ch == '』'
            || ch == '）'
            || ch == '】'
            || ch == '〉'
            || ch == '》'
            || ch == '、'
            || ch == '。'

convertUnprotectedText :: Text -> (Text, Int)
convertUnprotectedText txt =
    let converted :: Text
        converted = Txt.map convertFullwidthChar txt
        cnt :: Int
        cnt = Txt.foldl' (\ acc ch -> if convertFullwidthChar ch /= ch then acc + 1 else acc) 0 txt
    in  (converted, cnt)

convertFullwidthChar :: Char -> Char
convertFullwidthChar ch
    | ch == '\x3000'      = ' '
    | isFullwidthAlnum ch = Char.chr (Char.ord ch - 0xFEE0)
    | otherwise           = ch
  where
    isFullwidthAlnum :: Char -> Bool
    isFullwidthAlnum c =
        (c >= '\xFF10' && c <= '\xFF19')       -- ０-９
            || (c >= '\xFF21' && c <= '\xFF3A') -- Ａ-Ｚ
            || (c >= '\xFF41' && c <= '\xFF5A') -- ａ-ｚ

-- | 各行の行頭・行末へ指定文字列を付与する (CRLF は LF へ正規化し、末尾改行の有無を保持)。
-- @skipBlank == True@ のときは空白のみの行を変更せず維持する。
addLinePrefixSuffix :: Text -> Text -> Bool -> DocumentBody -> DocumentBody
addLinePrefixSuffix prefixTxt suffixTxt skipBlank = mapLinesPreservingEnd (map applyLine)
  where
    applyLine :: Text -> Text
    applyLine ln
        | skipBlank && Txt.null (Txt.strip ln) = ln
        | otherwise                            = prefixTxt <> ln <> suffixTxt
