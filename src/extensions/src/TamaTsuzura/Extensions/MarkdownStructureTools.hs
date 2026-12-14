{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | Markdown 文書の構造操作（見出しレベル一括昇降・インラインリンクの参照リンク変換・
-- Markdown 記法除去によるプレーンテキスト化）を提供する同梱拡張。
module TamaTsuzura.Extensions.MarkdownStructureTools
    ( markdownStructureToolsExtension
    , shiftMarkdownHeadingsBody
    , shiftMarkdownHeadingsCounted
    , convertInlineLinksToRefsBody
    , stripMarkdownBody
    ) where

import qualified Data.Char                       as Char
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           TamaTsuzura.Common.Document     (DocumentBody(..))
import           TamaTsuzura.Common.Ruby         (stripRubyText)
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
    , ExtensionParamSpec(..)
    , ExtensionResult(..)
    , defaultExtensionVersion
    )
import           TamaTsuzura.Extensions.Internal
    ( FenceState
    , countBacktickRuns
    , hasLeadingHorizontalSpace
    , isClosingFence
    , isHorizontalSpace
    , isThematicBreak
    , joinLinesPreservingEnd
    , mapOutsideFencesFrom
    , matchExactBacktickSpan
    , parseOpeningFence
    , splitLeadingFrontmatter
    , splitLinesPreservingEnd
    , transformSelectionWithContext
    )

-- | Markdown の見出し昇降・参照リンク変換・記法除去を提供する同梱拡張 (オプトイン既定無効)。
markdownStructureToolsExtension :: Extension
markdownStructureToolsExtension = Extension
    { metadata = ExtensionMetadata
        { extensionId    = ExtensionId "markdown-structure-tools"
        , name           = ExtensionName "Markdown 構造ツール"
        , description    = "見出しレベルの一括昇降、インラインリンクの参照リンク一括変換、Markdown 記法の除去を行います。"
        , version        = defaultExtensionVersion
        , category       = CategoryMarkdown
        , defaultEnabled = False
        }
    , commands =
        [ ExtensionCommand
            { commandId    = CommandId "shift-headings"
            , label        = CommandName "見出しレベルを一括昇降"
            , description  = "本文または選択範囲内の見出しレベルを一括で 1 段下げる・上げる（H1〜H6 の範囲で安全クランプ）。"
            , markdownOnly = True
            , paramSpecs   =
                [ ExtensionParamSpec
                    { paramKey     = "direction"
                    , label        = "昇降方向"
                    , defaultValue = "demote"
                    , options      =
                        [ ExtensionParamOption "demote" "1 段下げる（# → ##）"
                        , ExtensionParamOption "promote" "1 段上げる（## → #）"
                        ]
                    }
                ]
            , runCommand   = \ ctx ->
                let delta :: Int
                    delta = if Map.lookup "direction" ctx.params == Just "promote" then -1 else 1

                    (nextBody, nextSel, changed) =
                        transformSelectionWithContext
                            ctx.selection
                            True
                            (shiftMarkdownHeadingsWithCtx delta)
                            ctx.body

                    summaryTxt :: Text
                    summaryTxt
                        | changed > 0 =
                            "見出しレベルを変更しました（" <> Txt.pack (show changed) <> " 件）。"
                        | otherwise =
                            "変更対象の見出しはありませんでした。"
                in  Right ExtensionResult
                        { nextBody      = nextBody
                        , summary       = Just summaryTxt
                        , nextSelection = nextSel
                        }
            }
        , ExtensionCommand
            { commandId    = CommandId "inline-to-ref-links"
            , label        = CommandName "参照リンクへ一括変換"
            , description  = "インラインリンク [text](url) を [text][1] と末尾定義へ変換します（重複 URL は同一番号を共有・コード保護）。"
            , markdownOnly = True
            , paramSpecs   =
                [ ExtensionParamSpec
                    { paramKey     = "include_images"
                    , label        = "画像リンク"
                    , defaultValue = "false"
                    , options      =
                        [ ExtensionParamOption "false" "通常リンクのみ変換"
                        , ExtensionParamOption "true" "画像 ![alt](url) も変換"
                        ]
                    }
                ]
            , runCommand   = \ ctx ->
                let includeImages :: Bool
                    includeImages = Map.lookup "include_images" ctx.params == Just "true"

                    (nextBody, linkCount, defCount) =
                        convertInlineLinksToRefsBody includeImages ctx.body

                    summaryTxt :: Text
                    summaryTxt
                        | linkCount > 0 =
                            "参照リンクへ変換しました（"
                                <> Txt.pack (show linkCount)
                                <> " 箇所・"
                                <> Txt.pack (show defCount)
                                <> " 件の定義）。"
                        | otherwise =
                            "変換対象のインラインリンクはありませんでした。"
                in  Right ExtensionResult
                        { nextBody      = nextBody
                        , summary       = Just summaryTxt
                        , nextSelection = Nothing
                        }
            }
        , ExtensionCommand
            { commandId    = CommandId "strip-markdown"
            , label        = CommandName "Markdown 記法を除去"
            , description  = "見出し・装飾・リンク・リスト記号等の Markdown 記法を除去してプレーンテキスト化します（選択範囲対応）。"
            , markdownOnly = False
            , paramSpecs   =
                [ ExtensionParamSpec
                    { paramKey     = "keep_ruby"
                    , label        = "ルビ・傍点"
                    , defaultValue = "true"
                    , options      =
                        [ ExtensionParamOption "true" "ルビ・傍点記法を保持"
                        , ExtensionParamOption "false" "ルビ・傍点も除去"
                        ]
                    }
                ]
            , runCommand   = \ ctx ->
                let keepRuby :: Bool
                    keepRuby = Map.lookup "keep_ruby" ctx.params /= Just "false"

                    (nextBody, nextSel, ()) =
                        transformSelectionWithContext
                            ctx.selection
                            True
                            (\ initFence startsAtBol allowFm b -> (stripMarkdownWithCtx initFence startsAtBol allowFm keepRuby b, ()))
                            ctx.body
                in  Right ExtensionResult
                        { nextBody      = nextBody
                        , summary       = Just "Markdown 記法を除去しました。"
                        , nextSelection = nextSel
                        }
            }
        ]
    , transformBuffer = shiftMarkdownHeadingsBody 1
    }

-- | 文書内の ATX 見出しレベルを一括で @delta@ 段変更する (1〜6 の範囲で安全クランプ、コード・Frontmatter 保護)。
shiftMarkdownHeadingsBody :: Int -> DocumentBody -> DocumentBody
shiftMarkdownHeadingsBody delta = fst . shiftMarkdownHeadingsCounted True delta

-- | 見出しレベルを一括変更し、変更した見出し件数を返す。
shiftMarkdownHeadingsCounted :: Bool -> Int -> DocumentBody -> (DocumentBody, Int)
shiftMarkdownHeadingsCounted allowFm delta = shiftMarkdownHeadingsWithCtx delta Nothing True allowFm

shiftMarkdownHeadingsWithCtx ::
       Int
    -> Maybe FenceState
    -> Bool
    -> Bool
    -> DocumentBody
    -> (DocumentBody, Int)
shiftMarkdownHeadingsWithCtx delta initFence startsAtBol allowFm body =
    let (rawLines, hadTrailing) = splitLinesPreservingEnd (toText body)
        (outLines, cnt) =
            if allowFm
                then case splitLeadingFrontmatter rawLines of
                    Just (fmLines, restLines) ->
                        let (nextRest, c) = mapOutsideFencesFrom initFence startsAtBol True (shiftHeadingLine delta) restLines
                        in  (fmLines <> nextRest, c)
                    Nothing -> mapOutsideFencesFrom initFence startsAtBol True (shiftHeadingLine delta) rawLines
                else mapOutsideFencesFrom initFence startsAtBol True (shiftHeadingLine delta) rawLines
    in  (DocumentBody (joinLinesPreservingEnd outLines hadTrailing), cnt)

shiftHeadingLine :: Int -> Bool -> Text -> (Text, Int)
shiftHeadingLine delta isBol line
    | not isBol = (line, 0)
    | otherwise =
        let (leadSpaces, rest) = Txt.span (== ' ') line
        in  if Txt.length leadSpaces > 3
                then (line, 0)
                else
                    let (hashes, afterHashes) = Txt.span (== '#') rest
                        level :: Int
                        level = Txt.length hashes
                    in  if level >= 1 && level <= 6 && (Txt.null afterHashes || hasLeadingHorizontalSpace afterHashes)
                            then
                                let nextLevel :: Int
                                    nextLevel = max 1 (min 6 (level + delta))
                                in  if nextLevel == level
                                        then (line, 0)
                                        else (leadSpaces <> Txt.replicate nextLevel "#" <> afterHashes, 1)
                            else (line, 0)

-- | 文書内のインラインリンク @[text](url)@ を参照リンク @[text][N]@ と末尾定義へ変換する。
-- 既存の数値参照定義 (@[1]: ...@) との衝突を避け、同一宛先 (URL + 任意タイトル) は番号を共有する。
-- 戻り値は @(変換後本文, 置換リンク箇所数, 新規追加定義数)@。
convertInlineLinksToRefsBody :: Bool -> DocumentBody -> (DocumentBody, Int, Int)
convertInlineLinksToRefsBody includeImages body =
    let (rawLines, hadTrailing) = splitLinesPreservingEnd (toText body)
        (fmLines, contentLines) = case splitLeadingFrontmatter rawLines of
            Just (fm, rest) -> (fm, rest)
            Nothing         -> ([], rawLines)

        existingIds :: Set Int
        existingIds = collectExistingNumericRefIds contentLines

        initState :: RefLinkState
        initState = RefLinkState
            { nextNum    = 1
            , usedIds    = existingIds
            , destToId   = Map.empty
            , newDefsRev = []
            , linkCount  = 0
            }

        (rewrittenLines, finalState) = rewriteLines Nothing initState [] contentLines
    in  if finalState.linkCount == 0
            then (body, 0, 0)
            else
                let defLines :: [Text]
                    defLines = map formatRefDef (reverse finalState.newDefsRev)

                    trimmedContent :: [Text]
                    trimmedContent = dropTrailingBlankLines rewrittenLines

                    combined :: [Text]
                    combined =
                        fmLines
                            <> trimmedContent
                            <> ["" | not (null trimmedContent)]
                            <> defLines
                in  ( DocumentBody (joinLinesPreservingEnd combined (hadTrailing || not (null defLines)))
                    , finalState.linkCount
                    , length finalState.newDefsRev
                    )
  where
    rewriteLines ::
           Maybe FenceState
        -> RefLinkState
        -> [Text]
        -> [Text]
        -> ([Text], RefLinkState)
    rewriteLines _      st acc [] = (reverse acc, st)
    rewriteLines mFence st acc (line : rest) = case mFence of
        Just fence ->
            let nextFence :: Maybe FenceState
                nextFence = if isClosingFence fence line then Nothing else Just fence
            in  rewriteLines nextFence st (line : acc) rest
        Nothing -> case parseOpeningFence line of
            Just fence ->
                rewriteLines (Just fence) st (line : acc) rest
            Nothing ->
                let (nextLine, nextSt) = rewriteLineInlineLinks includeImages st line
                in  rewriteLines Nothing nextSt (nextLine : acc) rest

    formatRefDef :: (Int, Text) -> Text
    formatRefDef (num, dest) = "[" <> Txt.pack (show num) <> "]: " <> dest

    dropTrailingBlankLines :: [Text] -> [Text]
    dropTrailingBlankLines = reverse . dropWhile (Txt.null . Txt.strip) . reverse

data RefLinkState = RefLinkState
    { nextNum    :: !Int
    , usedIds    :: !(Set Int)
    , destToId   :: !(Map Text Int)
    , newDefsRev :: ![(Int, Text)]
    , linkCount  :: !Int
    }

collectExistingNumericRefIds :: [Text] -> Set Int
collectExistingNumericRefIds = go Nothing Set.empty
  where
    go :: Maybe FenceState -> Set Int -> [Text] -> Set Int
    go _      acc [] = acc
    go mFence acc (line : rest) = case mFence of
        Just fence ->
            let nextFence :: Maybe FenceState
                nextFence = if isClosingFence fence line then Nothing else Just fence
            in  go nextFence acc rest
        Nothing -> case parseOpeningFence line of
            Just fence -> go (Just fence) acc rest
            Nothing ->
                let trimmed :: Text
                    trimmed = Txt.stripStart line
                    nextAcc :: Set Int
                    nextAcc = case Txt.stripPrefix "[" trimmed of
                        Just afterOpen ->
                            let (digits, afterDigits) = Txt.span Char.isDigit afterOpen
                            in  if not (Txt.null digits) && "]:" `Txt.isPrefixOf` afterDigits
                                    then case reads (Txt.unpack digits) of
                                        [(n, "")] -> Set.insert n acc
                                        _         -> acc
                                    else acc
                        Nothing -> acc
                in  go Nothing nextAcc rest

rewriteLineInlineLinks :: Bool -> RefLinkState -> Text -> (Text, RefLinkState)
rewriteLineInlineLinks includeImages st0 fullLine =
    let initRuns :: Map Int Int
        initRuns = countBacktickRuns fullLine
        initCloseBrackets :: Int
        initCloseBrackets = Txt.count "]" fullLine
    in  go initRuns initCloseBrackets [] st0 fullLine
  where
    go :: Map Int Int -> Int -> [Text] -> RefLinkState -> Text -> (Text, RefLinkState)
    go _ _ acc st remTxt | Txt.null remTxt = (Txt.concat (reverse acc), st)
    go runs remClose acc st remTxt
        | "`" `Txt.isPrefixOf` remTxt =
            let (ticks, afterTicks) = Txt.span (== '`') remTxt
                tLen :: Int
                tLen = Txt.length ticks
                runsAfterOpen :: Map Int Int
                runsAfterOpen = Map.adjust (\ n -> max 0 (n - 1)) tLen runs
            in  case matchExactBacktickSpan tLen runsAfterOpen afterTicks of
                    Just (codeBody, restAfter, nextRuns) ->
                        let spanTxt :: Text
                            spanTxt = ticks <> codeBody <> ticks
                            nextClose :: Int
                            nextClose = max 0 (remClose - Txt.count "]" codeBody)
                        in  go nextRuns nextClose (spanTxt : acc) st restAfter
                    Nothing ->
                        go runsAfterOpen remClose (ticks : acc) st afterTicks
        | "\\" `Txt.isPrefixOf` remTxt =
            let (escSeg, restAfter) = Txt.splitAt 2 remTxt
                nextClose :: Int
                nextClose = max 0 (remClose - Txt.count "]" escSeg)
            in  go runs nextClose (escSeg : acc) st restAfter
        | "![" `Txt.isPrefixOf` remTxt =
            if remClose > 0
                then case parseInlineLinkAt (Txt.drop 1 remTxt) of
                    Just (labelTxt, destTxt, restAfter) ->
                        let consumed :: Text
                            consumed = "![" <> labelTxt <> "](" <> destTxt <> ")"
                            nextRuns :: Map Int Int
                            nextRuns = decrementRuns consumed runs
                            nextClose :: Int
                            nextClose = max 0 (remClose - Txt.count "]" consumed)
                        in  if includeImages
                                then
                                    let (refNum, nextSt) = allocateRef destTxt st
                                        replaced :: Text
                                        replaced = "![" <> labelTxt <> "][" <> Txt.pack (show refNum) <> "]"
                                    in  go nextRuns nextClose (replaced : acc) nextSt restAfter
                                else go nextRuns nextClose (consumed : acc) st restAfter
                    Nothing ->
                        go runs remClose ("![" : acc) st (Txt.drop 2 remTxt)
                else go runs remClose ("![" : acc) st (Txt.drop 2 remTxt)
        | "[" `Txt.isPrefixOf` remTxt =
            if remClose > 0
                then case parseInlineLinkAt remTxt of
                    Just (labelTxt, destTxt, restAfter) ->
                        let consumed :: Text
                            consumed = "[" <> labelTxt <> "](" <> destTxt <> ")"
                            nextRuns :: Map Int Int
                            nextRuns = decrementRuns consumed runs
                            nextClose :: Int
                            nextClose = max 0 (remClose - Txt.count "]" consumed)
                            (refNum, nextSt) = allocateRef destTxt st
                            replaced :: Text
                            replaced = "[" <> labelTxt <> "][" <> Txt.pack (show refNum) <> "]"
                        in  go nextRuns nextClose (replaced : acc) nextSt restAfter
                    Nothing ->
                        go runs remClose ("[" : acc) st (Txt.drop 1 remTxt)
                else go runs remClose ("[" : acc) st (Txt.drop 1 remTxt)
        | otherwise =
            let (plain, restAfter) = Txt.break (\ c -> c == '`' || c == '\\' || c == '!' || c == '[') remTxt
            in  if Txt.null plain
                    then case Txt.uncons remTxt of
                        Nothing      -> (Txt.concat (reverse acc), st)
                        Just (c, rs) ->
                            let nextClose :: Int
                                nextClose = if c == ']' then max 0 (remClose - 1) else remClose
                            in  go runs nextClose (Txt.singleton c : acc) st rs
                    else
                        let nextClose :: Int
                            nextClose = max 0 (remClose - Txt.count "]" plain)
                        in  go runs nextClose (plain : acc) st restAfter

    decrementRuns :: Text -> Map Int Int -> Map Int Int
    decrementRuns skipped runsMap
        | Txt.any (== '`') skipped =
            Map.foldlWithKey' (\ m k n -> Map.adjust (\ cur -> max 0 (cur - n)) k m) runsMap (countBacktickRuns skipped)
        | otherwise = runsMap

    allocateRef :: Text -> RefLinkState -> (Int, RefLinkState)
    allocateRef dest st = case Map.lookup dest st.destToId of
        Just existingId ->
            (existingId, st { linkCount = st.linkCount + 1 })
        Nothing ->
            let assigned :: Int
                assigned = findFreeId st.nextNum st.usedIds
                nextSt :: RefLinkState
                nextSt = st
                    { nextNum    = assigned + 1
                    , usedIds    = Set.insert assigned st.usedIds
                    , destToId   = Map.insert dest assigned st.destToId
                    , newDefsRev = (assigned, dest) : st.newDefsRev
                    , linkCount  = st.linkCount + 1
                    }
            in  (assigned, nextSt)

    findFreeId :: Int -> Set Int -> Int
    findFreeId candidate used
        | Set.member candidate used = findFreeId (candidate + 1) used
        | otherwise                 = candidate

scanBracketLabel :: Int -> Bool -> [Char] -> Text -> Maybe (Text, Text)
scanBracketLabel depth escaped acc remT = case Txt.uncons remT of
    Nothing -> Nothing
    Just (c, rs)
        | escaped -> scanBracketLabel depth False (c : acc) rs
        | c == '\\' -> scanBracketLabel depth True (c : acc) rs
        | c == '[' -> scanBracketLabel (depth + 1) False (c : acc) rs
        | c == ']' ->
            if depth == 0
                then Just (Txt.pack (reverse acc), rs)
                else scanBracketLabel (depth - 1) False (c : acc) rs
        | otherwise -> scanBracketLabel depth False (c : acc) rs

parseInlineLinkAt :: Text -> Maybe (Text, Text, Text)
parseInlineLinkAt txt = do
    afterOpen <- Txt.stripPrefix "[" txt
    (labelTxt, afterBracket) <- scanBracketLabel 0 False [] afterOpen
    afterOpenParen <- Txt.stripPrefix "(" afterBracket
    (destTxt, restAfter) <- scanParenDest 0 False [] afterOpenParen
    let cleanDest :: Text
        cleanDest = Txt.strip destTxt
    if Txt.null cleanDest || Txt.any (== '\n') cleanDest
        then Nothing
        else Just (labelTxt, cleanDest, restAfter)
  where
    scanParenDest :: Int -> Bool -> [Char] -> Text -> Maybe (Text, Text)
    scanParenDest depth escaped acc remT = case Txt.uncons remT of
        Nothing -> Nothing
        Just (c, rs)
            | escaped -> scanParenDest depth False (c : acc) rs
            | c == '\\' -> scanParenDest depth True (c : acc) rs
            | c == '(' -> scanParenDest (depth + 1) False (c : acc) rs
            | c == ')' ->
                if depth == 0
                    then Just (Txt.pack (reverse acc), rs)
                    else scanParenDest (depth - 1) False (c : acc) rs
            | otherwise -> scanParenDest depth False (c : acc) rs

-- | Markdown 記法を除去してプレーンテキスト化する。
-- 第 1 引数が 'True' の場合は先頭 YAML Frontmatter も除去する。
-- 第 2 引数が 'True' の場合はルビ・傍点記法を保持し、'False' の場合は通常本文のルビ・傍点も除去する
-- （フェンスドコードブロック内の例示テキストは保護する）。
stripMarkdownBody :: Bool -> Bool -> DocumentBody -> DocumentBody
stripMarkdownBody = stripMarkdownWithCtx Nothing True

stripMarkdownWithCtx ::
       Maybe FenceState
    -> Bool
    -> Bool
    -> Bool
    -> DocumentBody
    -> DocumentBody
stripMarkdownWithCtx initFence startsAtBol stripFm keepRuby body =
    let (rawLines, hadTrailing) = splitLinesPreservingEnd (toText body)
        withoutFm :: [Text]
        withoutFm =
            if stripFm
                then case splitLeadingFrontmatter rawLines of
                    Just (_, restLines) -> dropWhile (Txt.null . Txt.strip) restLines
                    Nothing             -> rawLines
                else rawLines
        processedLines :: [Text]
        processedLines = stripLines initFence startsAtBol [] withoutFm
    in  DocumentBody (joinLinesPreservingEnd processedLines hadTrailing)
  where
    stripLines :: Maybe FenceState -> Bool -> [Text] -> [Text] -> [Text]
    stripLines _      _     acc [] = reverse acc
    stripLines mFence isBol acc (line : rest) = case mFence of
        Just fence
            | isBol && isClosingFence fence line ->
                stripLines Nothing True acc rest
            | otherwise ->
                stripLines (Just fence) True (line : acc) rest
        Nothing
            | isBol, Just fence <- parseOpeningFence line ->
                stripLines (Just fence) True acc rest
            | isBol && isThematicBreak line ->
                stripLines Nothing True acc rest
            | isBol && isRefDefinitionLine line ->
                stripLines Nothing True acc rest
            | otherwise ->
                let blockStripped :: Text
                    blockStripped = if isBol then stripBlockPrefixes line else line
                    cleaned :: Text
                    cleaned = stripInlineMarkdown blockStripped
                    finalLine :: Text
                    finalLine = if keepRuby then cleaned else stripRubyText True cleaned
                in  stripLines Nothing True (finalLine : acc) rest

    isRefDefinitionLine :: Text -> Bool
    isRefDefinitionLine l =
        let (leadSp, restLead) = Txt.span (== ' ') l
        in  Txt.length leadSp <= 3 && case Txt.stripPrefix "[" restLead of
                Just afterOpen ->
                    let (lbl, rest) = Txt.breakOn "]:" afterOpen
                    in  not (Txt.null lbl)
                            && not (Txt.isPrefixOf "^" lbl)
                            && not (Txt.any (\ c -> c == '[' || c == ']') lbl)
                            && case Txt.stripPrefix "]:" rest of
                                Just afterColon -> Txt.null afterColon || hasLeadingHorizontalSpace afterColon
                                Nothing         -> False
                Nothing -> False

    stripBlockPrefixes :: Text -> Text
    stripBlockPrefixes = stripListOrHeading . stripBlockquotes
      where
        stripBlockquotes :: Text -> Text
        stripBlockquotes s =
            let trimmed :: Text
                trimmed = stripUpTo3Spaces s
            in  case Txt.stripPrefix ">" trimmed of
                    Just afterQ ->
                        stripBlockquotes (case Txt.uncons afterQ of
                            Just (' ', r) -> r
                            _             -> afterQ)
                    Nothing -> s

        stripListOrHeading :: Text -> Text
        stripListOrHeading s =
            let trimmed :: Text
                trimmed = stripUpTo3Spaces s
                (hashes, afterH) = Txt.span (== '#') trimmed
                hLen :: Int
                hLen = Txt.length hashes
            in  if hLen >= 1 && hLen <= 6 && (Txt.null afterH || hasLeadingHorizontalSpace afterH)
                    then stripClosingHashes (Txt.strip afterH)
                    else stripListMarker trimmed

        stripListMarker :: Text -> Text
        stripListMarker s = case Txt.uncons s of
            Just (m, r)
                | (m == '-' || m == '*' || m == '+') && hasLeadingHorizontalSpace r ->
                    stripTaskCheckbox (Txt.dropWhile isHorizontalSpace r)
            _ ->
                let (digits, rest) = Txt.span Char.isDigit s
                in  if not (Txt.null digits) && Txt.length digits <= 9
                        then case Txt.uncons rest of
                            Just (d, r)
                                | (d == '.' || d == ')') && hasLeadingHorizontalSpace r ->
                                    stripTaskCheckbox (Txt.dropWhile isHorizontalSpace r)
                            _ -> s
                        else s

        stripTaskCheckbox :: Text -> Text
        stripTaskCheckbox s
            | "[ ] " `Txt.isPrefixOf` s = Txt.drop 4 s
            | "[x] " `Txt.isPrefixOf` s = Txt.drop 4 s
            | "[X] " `Txt.isPrefixOf` s = Txt.drop 4 s
            | otherwise                 = s

        stripUpTo3Spaces :: Text -> Text
        stripUpTo3Spaces s =
            let (sp, r) = Txt.span (== ' ') s
            in  if Txt.length sp <= 3 then r else s

        stripClosingHashes :: Text -> Text
        stripClosingHashes t =
            let withoutEnd :: Text
                withoutEnd = Txt.dropWhileEnd (== '#') t
            in  if Txt.null withoutEnd
                    then ""
                    else if Txt.length withoutEnd < Txt.length t
                        && maybe False (isHorizontalSpace . snd) (Txt.unsnoc withoutEnd)
                        then Txt.stripEnd withoutEnd
                        else t

stripInlineMarkdown :: Text -> Text
stripInlineMarkdown fullLine =
    go (countBacktickRuns fullLine) (Txt.count "]" fullLine) Nothing [] fullLine
  where
    go :: Map Int Int -> Int -> Maybe Char -> [Text] -> Text -> Text
    go _ _ _ acc remTxt | Txt.null remTxt = Txt.concat (reverse acc)
    go runs remClose prevCh acc remTxt
        | "<!--" `Txt.isPrefixOf` remTxt =
            case Txt.breakOn "-->" (Txt.drop 4 remTxt) of
                (commentBody, closeRest)
                    | not (Txt.null closeRest) ->
                        let nextRuns :: Map Int Int
                            nextRuns = decrementRuns commentBody runs
                            nextClose :: Int
                            nextClose = max 0 (remClose - Txt.count "]" commentBody)
                        in  go nextRuns nextClose prevCh acc (Txt.drop 3 closeRest)
                _ -> go runs remClose (Just '-') ("<!--" : acc) (Txt.drop 4 remTxt)
        | "\\" `Txt.isPrefixOf` remTxt =
            case Txt.uncons (Txt.drop 1 remTxt) of
                Just (c, rs) | isAsciiPunct c ->
                    let nextClose :: Int
                        nextClose = if c == ']' then max 0 (remClose - 1) else remClose
                        nextRuns :: Map Int Int
                        nextRuns = if c == '`' then decrementRuns "`" runs else runs
                    in  go nextRuns nextClose (Just c) (Txt.singleton c : acc) rs
                _ -> go runs remClose (Just '\\') ("\\" : acc) (Txt.drop 1 remTxt)
        | "`" `Txt.isPrefixOf` remTxt =
            let (ticks, afterTicks) = Txt.span (== '`') remTxt
                tLen :: Int
                tLen = Txt.length ticks
                runsAfterOpen :: Map Int Int
                runsAfterOpen = Map.adjust (\ n -> max 0 (n - 1)) tLen runs
            in  case matchExactBacktickSpan tLen runsAfterOpen afterTicks of
                    Just (codeBody, closeRest, nextRuns) ->
                        let nextClose :: Int
                            nextClose = max 0 (remClose - Txt.count "]" codeBody)
                        in  go nextRuns nextClose (lastCharOf codeBody prevCh) (codeBody : acc) closeRest
                    Nothing ->
                        go runsAfterOpen remClose (Just '`') (ticks : acc) afterTicks
        | "![" `Txt.isPrefixOf` remTxt =
            if remClose > 0
                then case parseInlineLinkAt (Txt.drop 1 remTxt) of
                    Just (altTxt, destTxt, restAfter) ->
                        let consumed :: Text
                            consumed = "![" <> altTxt <> "](" <> destTxt <> ")"
                            stripped :: Text
                            stripped = stripInlineMarkdown altTxt
                        in  go (decrementRuns consumed runs) (max 0 (remClose - Txt.count "]" consumed)) (lastCharOf stripped prevCh) (stripped : acc) restAfter
                    Nothing -> case parseRefLinkAt (Txt.drop 1 remTxt) of
                        Just (altTxt, refIdTxt, restAfter) ->
                            let consumed :: Text
                                consumed = "![" <> altTxt <> "][" <> refIdTxt <> "]"
                                stripped :: Text
                                stripped = stripInlineMarkdown altTxt
                            in  go (decrementRuns consumed runs) (max 0 (remClose - Txt.count "]" consumed)) (lastCharOf stripped prevCh) (stripped : acc) restAfter
                        Nothing -> go runs remClose (Just '[') ("![" : acc) (Txt.drop 2 remTxt)
                else go runs remClose (Just '[') ("![" : acc) (Txt.drop 2 remTxt)
        | "[" `Txt.isPrefixOf` remTxt =
            if remClose > 0
                then case parseInlineLinkAt remTxt of
                    Just (lblTxt, destTxt, restAfter) ->
                        let consumed :: Text
                            consumed = "[" <> lblTxt <> "](" <> destTxt <> ")"
                            stripped :: Text
                            stripped = stripInlineMarkdown lblTxt
                        in  go (decrementRuns consumed runs) (max 0 (remClose - Txt.count "]" consumed)) (lastCharOf stripped prevCh) (stripped : acc) restAfter
                    Nothing -> case parseRefLinkAt remTxt of
                        Just (lblTxt, refIdTxt, restAfter) ->
                            let consumed :: Text
                                consumed = "[" <> lblTxt <> "][" <> refIdTxt <> "]"
                                stripped :: Text
                                stripped = stripInlineMarkdown lblTxt
                            in  go (decrementRuns consumed runs) (max 0 (remClose - Txt.count "]" consumed)) (lastCharOf stripped prevCh) (stripped : acc) restAfter
                        Nothing -> go runs remClose (Just '[') ("[" : acc) (Txt.drop 1 remTxt)
                else go runs remClose (Just '[') ("[" : acc) (Txt.drop 1 remTxt)
        | "<https://" `Txt.isPrefixOf` remTxt || "<http://" `Txt.isPrefixOf` remTxt =
            case Txt.breakOn ">" (Txt.drop 1 remTxt) of
                (urlTxt, closeRest)
                    | not (Txt.null closeRest) && not (Txt.any Char.isSpace urlTxt) ->
                        go (decrementRuns urlTxt runs) (max 0 (remClose - Txt.count "]" urlTxt)) (lastCharOf urlTxt prevCh) (urlTxt : acc) (Txt.drop 1 closeRest)
                _ -> go runs remClose (Just '<') ("<" : acc) (Txt.drop 1 remTxt)
        | Just (inner, restAfter) <- stripFlankingDelimited "***" False runs remTxt =
            let stripped :: Text
                stripped = stripInlineMarkdown inner
            in  go (decrementRuns inner runs) (max 0 (remClose - Txt.count "]" inner)) (lastCharOf stripped prevCh) (stripped : acc) restAfter
        | not (maybe False isAsciiAlnum prevCh)
            , Just (inner, restAfter) <- stripFlankingDelimited "___" True runs remTxt =
            let stripped :: Text
                stripped = stripInlineMarkdown inner
            in  go (decrementRuns inner runs) (max 0 (remClose - Txt.count "]" inner)) (lastCharOf stripped prevCh) (stripped : acc) restAfter
        | Just (inner, restAfter) <- stripFlankingDelimited "**" False runs remTxt =
            let stripped :: Text
                stripped = stripInlineMarkdown inner
            in  go (decrementRuns inner runs) (max 0 (remClose - Txt.count "]" inner)) (lastCharOf stripped prevCh) (stripped : acc) restAfter
        | not (maybe False isAsciiAlnum prevCh)
            , Just (inner, restAfter) <- stripFlankingDelimited "__" True runs remTxt =
            let stripped :: Text
                stripped = stripInlineMarkdown inner
            in  go (decrementRuns inner runs) (max 0 (remClose - Txt.count "]" inner)) (lastCharOf stripped prevCh) (stripped : acc) restAfter
        | Just (inner, restAfter) <- stripFlankingDelimited "~~" False runs remTxt =
            let stripped :: Text
                stripped = stripInlineMarkdown inner
            in  go (decrementRuns inner runs) (max 0 (remClose - Txt.count "]" inner)) (lastCharOf stripped prevCh) (stripped : acc) restAfter
        | Just (inner, restAfter) <- stripFlankingDelimited "*" False runs remTxt =
            let stripped :: Text
                stripped = stripInlineMarkdown inner
            in  go (decrementRuns inner runs) (max 0 (remClose - Txt.count "]" inner)) (lastCharOf stripped prevCh) (stripped : acc) restAfter
        | not (maybe False isAsciiAlnum prevCh)
            , Just (inner, restAfter) <- stripFlankingDelimited "_" True runs remTxt =
            let stripped :: Text
                stripped = stripInlineMarkdown inner
            in  go (decrementRuns inner runs) (max 0 (remClose - Txt.count "]" inner)) (lastCharOf stripped prevCh) (stripped : acc) restAfter
        | otherwise =
            let (plain, restAfter) = Txt.break isInlineSpecial remTxt
            in  if Txt.null plain
                    then case Txt.uncons remTxt of
                        Nothing      -> Txt.concat (reverse acc)
                        Just (c, rs) ->
                            let nextClose :: Int
                                nextClose = if c == ']' then max 0 (remClose - 1) else remClose
                            in  go runs nextClose (Just c) (Txt.singleton c : acc) rs
                    else
                        let nextClose :: Int
                            nextClose = max 0 (remClose - Txt.count "]" plain)
                        in  go runs nextClose (lastCharOf plain prevCh) (plain : acc) restAfter

    decrementRuns :: Text -> Map Int Int -> Map Int Int
    decrementRuns skipped runsMap
        | Txt.any (== '`') skipped =
            Map.foldlWithKey' (\ m k n -> Map.adjust (\ cur -> max 0 (cur - n)) k m) runsMap (countBacktickRuns skipped)
        | otherwise = runsMap

    lastCharOf :: Text -> Maybe Char -> Maybe Char
    lastCharOf t fallback = maybe fallback (Just . snd) (Txt.unsnoc t)

    isAsciiAlnum :: Char -> Bool
    isAsciiAlnum c = Char.isAsciiUpper c || Char.isAsciiLower c || Char.isDigit c

    isInlineSpecial :: Char -> Bool
    isInlineSpecial c =
        c == '<' || c == '\\' || c == '`' || c == '!' || c == '['
            || c == '*' || c == '_' || c == '~'

    isAsciiPunct :: Char -> Bool
    isAsciiPunct c =
        c `elem` ("!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~" :: [Char])

    -- CommonMark の隣接空白ルールとインラインコードスパン保護を守って強調区切りを探索する。
    -- @2 * 3 と 4 * 5@ のような空白区切り演算子や @**a `b**c` d**@ のコード内記号を誤閉じしない。
    stripFlankingDelimited :: Text -> Bool -> Map Int Int -> Text -> Maybe (Text, Text)
    stripFlankingDelimited delim requireWordBoundary runsMap txt = do
        afterOpen <- Txt.stripPrefix delim txt
        case Txt.uncons afterOpen of
            Just (firstCh, _)
                | not (Char.isSpace firstCh) ->
                    scanClose runsMap Nothing [] afterOpen
            _ -> Nothing
      where
        delimChar :: Char
        delimChar = case Txt.uncons delim of
            Just (c, _) -> c
            Nothing     -> '*'

        scanClose :: Map Int Int -> Maybe Char -> [Text] -> Text -> Maybe (Text, Text)
        scanClose _ _ _ remT | Txt.null remT = Nothing
        scanClose runs prevInner accInner remT
            | "\\" `Txt.isPrefixOf` remT =
                let (escSeg, restAfter) = Txt.splitAt 2 remT
                in  scanClose (decrementRuns escSeg runs) (lastCharOf escSeg prevInner) (escSeg : accInner) restAfter
            | "`" `Txt.isPrefixOf` remT =
                let (ticks, afterTicks) = Txt.span (== '`') remT
                    tLen :: Int
                    tLen = Txt.length ticks
                    runsAfterOpen :: Map Int Int
                    runsAfterOpen = Map.adjust (\ n -> max 0 (n - 1)) tLen runs
                in  case matchExactBacktickSpan tLen runsAfterOpen afterTicks of
                        Just (codeBody, restAfter, nextRuns) ->
                            let spanTxt :: Text
                                spanTxt = ticks <> codeBody <> ticks
                            in  scanClose nextRuns (Just '`') (spanTxt : accInner) restAfter
                        Nothing ->
                            scanClose runsAfterOpen (Just '`') (ticks : accInner) afterTicks
            | Just afterClose <- Txt.stripPrefix delim remT
                , not (null accInner)
                , not (maybe True Char.isSpace prevInner)
                , not (requireWordBoundary && maybe False (isAsciiAlnum . fst) (Txt.uncons afterClose)) =
                    Just (Txt.concat (reverse accInner), afterClose)
            | otherwise =
                let (chunk, restAfter) = Txt.break (\ c -> c == '\\' || c == '`' || c == delimChar) remT
                in  if Txt.null chunk
                        then case Txt.uncons remT of
                            Nothing      -> Nothing
                            Just (c, rs) -> scanClose runs (Just c) (Txt.singleton c : accInner) rs
                        else scanClose runs (lastCharOf chunk prevInner) (chunk : accInner) restAfter

    -- | @[label][refId]@ の参照リンクを、バランスの取れたブラケット走査で安全にパースする。
    parseRefLinkAt :: Text -> Maybe (Text, Text, Text)
    parseRefLinkAt txt = do
        afterOpen <- Txt.stripPrefix "[" txt
        (lbl, afterLbl) <- scanBracketLabel 0 False [] afterOpen
        afterOpen2 <- Txt.stripPrefix "[" afterLbl
        (refId, afterRef) <- scanBracketLabel 0 False [] afterOpen2
        if not (Txt.null lbl) && not (Txt.null refId)
            then Just (lbl, refId, afterRef)
            else Nothing
