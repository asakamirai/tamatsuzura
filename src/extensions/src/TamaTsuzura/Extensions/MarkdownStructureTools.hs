{-# LANGUAGE BangPatterns          #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | Markdown 文書の構造操作（見出しレベル一括昇降・インラインリンクの参照リンク変換・
-- Markdown 記法除去・YAML Frontmatter 双方向同期）を提供する同梱拡張。
module TamaTsuzura.Extensions.MarkdownStructureTools
    ( markdownStructureToolsExtension
    , shiftMarkdownHeadingsBody
    , shiftMarkdownHeadingsCounted
    , convertInlineLinksToRefsBody
    , stripMarkdownBody
    , syncFrontmatterToMetadataBody
    , syncMetadataToFrontmatterBody
    ) where

import qualified Data.Char                              as Char
import           Data.IntMap.Strict                     (IntMap)
import qualified Data.IntMap.Strict                     as IntMap
import           Data.List.NonEmpty                     (NonEmpty(..))
import           Data.Map.Strict                        (Map)
import qualified Data.Map.Strict                        as Map
import           Data.Maybe                             (fromMaybe)
import           Data.Set                               (Set)
import qualified Data.Set                               as Set
import           Data.Text                              (Text)
import qualified Data.Text                              as Txt
import qualified Data.Text.Foreign                      as TxtForeign
import           TamaTsuzura.Common.Document            (DocumentBody(..))
import           TamaTsuzura.Common.Markdown.Frontmatter
    ( collectYamlBlockSequence
    , isYamlBlankOrComment
    , isYamlIndentedLine
    , parseYamlInlineSequence
    , parseYamlScalar
    , renderYamlDoubleQuoted
    , spanYamlBlockContinuation
    , splitYamlKeyValueLine
    )
import           TamaTsuzura.Common.Markdown.Inline     (computeBalancedMatches)
import           TamaTsuzura.Common.Ruby                (stripRubyText)
import           TamaTsuzura.Common.ToText              (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandFormatScope(..)
    , CommandId(..)
    , Extension(..)
    , ExtensionCategory(..)
    , ExtensionContext(..)
    , ExtensionDocumentMeta(..)
    , ExtensionError(..)
    , ExtensionErrorCode(..)
    , ExtensionId(..)
    , ExtensionMetadata(..)
    , ExtensionMetadataPatch(..)
    , ExtensionParamOption(..)
    , ExtensionResult(..)
    , LocalizedText
    , PatchField(..)
    , ResolvedLocale(..)
    , defaultExtensionCommand
    , defaultExtensionResult
    , defaultExtensionVersion
    , emptyExtensionMetadataPatch
    , hasMetadataPatchChanges
    , isSetField
    , jaEnText
    , mkBoolParam
    , mkSelectParam
    , parseBoolParam
    , resolveLocalizedText
    )
import           TamaTsuzura.Extensions.Internal
    ( BacktickRuns
    , FenceState
    , consumeBacktickRun
    , consumeEscapedBacktick
    , countBacktickRuns
    , decrementBacktickRuns
    , formatCountEn
    , hasLeadingHorizontalSpace
    , isClosingFence
    , isHorizontalSpace
    , isThematicBreak
    , joinLinesPreservingEnd
    , mapOutsideFencesFrom
    , matchExactBacktickSpan
    , normalizeLineEndings
    , parseOpeningFence
    , splitLeadingFrontmatter
    , splitLinesPreservingEnd
    , stripUpTo3Spaces
    , transformSelectionWithContext
    )

-- | Markdown の見出し昇降・参照リンク変換・記法除去・Frontmatter 双方向同期を提供する同梱拡張 (オプトイン既定無効)。
markdownStructureToolsExtension :: Extension
markdownStructureToolsExtension = Extension
    { metadata = ExtensionMetadata
        { extensionId    = ExtensionId "markdown-structure-tools"
        , name           = jaEnText "Markdown 構造ツール" "Markdown Structure Tools"
        , description    = jaEnText
            "見出しレベルの一括昇降、参照リンク一括変換、Markdown 記法除去、YAML Frontmatter ⇔ 文書メタデータ双方向同期を行います。"
            "Shifts heading levels, converts inline links to reference links, strips Markdown syntax, and syncs YAML Frontmatter with document metadata."
        , version        = defaultExtensionVersion
        , category       = CategoryMarkdown
        , defaultEnabled = False
        }
    , commands =
        defaultExtensionCommand
            (CommandId "shift-headings")
            (jaEnText "見出しレベルを一括昇降" "Shift heading levels")
            (jaEnText
                "本文または選択範囲内の見出しレベルを一括で 1 段下げる・上げる（H1〜H6 の範囲で安全クランプ）。"
                "Demotes or promotes all ATX headings by one level (clamped to H1-H6).")
            MarkdownOnly
            [ mkSelectParam
                "direction"
                (jaEnText "昇降方向" "Shift direction")
                "demote"
                ( ExtensionParamOption "demote" (jaEnText "1 段下げる（# → ##）" "Demote 1 level (# -> ##)")
                :| [ ExtensionParamOption "promote" (jaEnText "1 段上げる（## → #）" "Promote 1 level (## -> #)") ]
                )
            ]
            (\ ctx ->
                let delta :: Int
                    delta = if Map.lookup "direction" ctx.params == Just "promote" then -1 else 1

                    (nextBody, nextSel, changed) =
                        transformSelectionWithContext
                            ctx.selection
                            True
                            (shiftMarkdownHeadingsWithCtx delta)
                            ctx.body

                    summaryTxt :: LocalizedText
                    summaryTxt
                        | changed > 0 = jaEnText
                            ("見出しレベルを変更しました（" <> Txt.pack (show changed) <> " 件）。")
                            ("Shifted heading levels (" <> formatCountEn changed "heading" "headings" <> ").")
                        | otherwise = jaEnText
                            "変更対象の見出しはありませんでした。"
                            "No headings to shift."
                in  Right (defaultExtensionResult nextBody)
                        { summary       = Just summaryTxt
                        , nextSelection = nextSel
                        })
        :| [ defaultExtensionCommand
                (CommandId "inline-to-ref-links")
                (jaEnText "参照リンクへ一括変換" "Convert to reference links")
                (jaEnText
                    "インラインリンク [text](url) を [text][1] と末尾定義へ変換します（重複 URL は同一番号を共有・コード保護）。"
                    "Converts inline [text](url) links into numbered reference links and bottom definitions.")
                MarkdownOnly
                [ mkSelectParam
                    "include_images"
                    (jaEnText "画像リンク" "Image links")
                    "false"
                    ( ExtensionParamOption "false" (jaEnText "通常リンクのみ変換" "Regular links only")
                    :| [ ExtensionParamOption "true" (jaEnText "画像 ![alt](url) も変換" "Include ![alt](url) images") ]
                    )
                ]
                (\ ctx ->
                    let includeImages :: Bool
                        includeImages = Map.lookup "include_images" ctx.params == Just "true"

                        (nextBody, linkCount, defCount) =
                            convertInlineLinksToRefsBody includeImages ctx.body

                        summaryTxt :: LocalizedText
                        summaryTxt
                            | linkCount > 0 = jaEnText
                                ( "参照リンクへ変換しました（"
                                    <> Txt.pack (show linkCount)
                                    <> " 箇所・"
                                    <> Txt.pack (show defCount)
                                    <> " 件の定義）。"
                                )
                                ( "Converted inline links to reference links ("
                                    <> formatCountEn linkCount "link" "links"
                                    <> ", "
                                    <> formatCountEn defCount "definition" "definitions"
                                    <> ")."
                                )
                            | otherwise = jaEnText
                                "変換対象のインラインリンクはありませんでした。"
                                "No inline links found to convert."
                    in  Right (defaultExtensionResult nextBody)
                            { summary = Just summaryTxt })
           , defaultExtensionCommand
                (CommandId "strip-markdown")
                (jaEnText "Markdown 記法を除去" "Strip Markdown syntax")
                (jaEnText
                    "見出し・装飾・リンク・リスト記号等の Markdown 記法を除去してプレーンテキスト化します（選択範囲対応）。"
                    "Removes Markdown formatting (headings, emphasis, links, list markers) into plain text.")
                AnyFormat
                [ mkSelectParam
                    "keep_ruby"
                    (jaEnText "ルビ・傍点" "Ruby & emphasis dots")
                    "true"
                    ( ExtensionParamOption "true" (jaEnText "ルビ・傍点記法を保持" "Keep ruby & emphasis dots")
                    :| [ ExtensionParamOption "false" (jaEnText "ルビ・傍点も除去" "Strip ruby & emphasis dots too") ]
                    )
                ]
                (\ ctx ->
                    let keepRuby :: Bool
                        keepRuby = Map.lookup "keep_ruby" ctx.params /= Just "false"

                        (nextBody, nextSel, ()) =
                            transformSelectionWithContext
                                ctx.selection
                                True
                                (\ initFence startsAtBol allowFm b -> (stripMarkdownWithCtx initFence startsAtBol allowFm keepRuby b, ()))
                                ctx.body
                    in  Right (defaultExtensionResult nextBody)
                            { summary       = Just (jaEnText "Markdown 記法を除去しました。" "Stripped Markdown syntax.")
                            , nextSelection = nextSel
                            })
           , defaultExtensionCommand
                (CommandId "sync-frontmatter-to-meta")
                (jaEnText "Frontmatter → メタデータへ反映" "Frontmatter -> Document metadata")
                (jaEnText
                    "先頭 YAML Frontmatter の title / folder / tags を文書メタデータ（タイトル・フォルダ・タグ）へ反映します。"
                    "Applies leading YAML Frontmatter title / folder / tags to document metadata.")
                MarkdownOnly
                [ mkBoolParam "remove_frontmatter" (jaEnText "反映後に Frontmatter を本文から除去" "Remove Frontmatter after applying") False
                ]
                (\ ctx ->
                    let removeFm :: Bool
                        removeFm = parseBoolParam False (fromMaybe "false" (Map.lookup "remove_frontmatter" ctx.params))
                    in  case syncFrontmatterToMetadataBody removeFm ctx.body of
                            Left err -> Left err
                            Right (nextBody, mPatch, syncedFields) ->
                                let summaryTxt :: LocalizedText
                                    summaryTxt
                                        | null syncedFields = jaEnText
                                            "Frontmatter に同期対象キー (title / folder / tags) が見つかりませんでした。"
                                            "No syncable keys (title / folder / tags) found in Frontmatter."
                                        | otherwise = jaEnText
                                            ("Frontmatter からメタデータへ反映しました（" <> Txt.intercalate "・" (map (resolveLocalizedText ResolvedLocaleJa) syncedFields) <> "）。")
                                            ("Applied Frontmatter to document metadata (" <> Txt.intercalate ", " (map (resolveLocalizedText ResolvedLocaleEn) syncedFields) <> ").")
                                in  Right (defaultExtensionResult nextBody)
                                        { summary   = Just summaryTxt
                                        , metaPatch = mPatch
                                        })
           , defaultExtensionCommand
                (CommandId "sync-meta-to-frontmatter")
                (jaEnText "メタデータ → Frontmatter へ書き出し" "Document metadata -> Frontmatter")
                (jaEnText
                    "現在の文書メタデータ（タイトル・フォルダ・タグ）を先頭 YAML Frontmatter へ挿入または更新します（独自キーは保持）。"
                    "Inserts or updates leading YAML Frontmatter from document metadata while preserving custom keys.")
                MarkdownOnly
                [ mkBoolParam "include_empty_fields" (jaEnText "未設定の folder / tags も出力する" "Include empty folder / tags") False
                ]
                (\ ctx -> case ctx.docMeta of
                    Nothing ->
                        Left
                            (ExtensionExecutionError ExtErrNoTargetFound
                                (jaEnText
                                    "文書メタデータが取得できないため Frontmatter を書き出せません。"
                                    "Cannot write Frontmatter because document metadata is unavailable."))
                    Just meta ->
                        let includeEmpty :: Bool
                            includeEmpty = parseBoolParam False (fromMaybe "false" (Map.lookup "include_empty_fields" ctx.params))
                            nextBody :: DocumentBody
                            nextBody = syncMetadataToFrontmatterBody includeEmpty meta ctx.body
                        in  Right (defaultExtensionResult nextBody)
                                { summary = Just (jaEnText
                                    "文書メタデータを先頭 YAML Frontmatter へ反映しました。"
                                    "Updated leading YAML Frontmatter from document metadata.")
                                })
           ]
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

decrementSpanRuns :: Text -> Text -> BacktickRuns -> BacktickRuns
decrementSpanRuns before after runs
    | IntMap.null runs = runs
    | otherwise =
        let consumedBytes :: Int
            consumedBytes = max 0 (TxtForeign.lengthWord8 before - TxtForeign.lengthWord8 after)
            consumed :: Text
            consumed = TxtForeign.takeWord8 (fromIntegral consumedBytes) before
        in  decrementBacktickRuns consumed runs

lookupInlineLinkAt ::
       IntMap (Text, Text)
    -> IntMap (Text, Text)
    -> Text
    -> Maybe (Text, Text, Text)
lookupInlineLinkAt bracketMatches parenMatches txt = do
    (labelTxt, afterBracket) <- IntMap.lookup (TxtForeign.lengthWord8 txt) bracketMatches
    (destTxt, restAfter) <- IntMap.lookup (TxtForeign.lengthWord8 afterBracket) parenMatches
    let cleanDest :: Text
        cleanDest = Txt.strip destTxt
    if Txt.null cleanDest || Txt.any (== '\n') cleanDest
        then Nothing
        else Just (labelTxt, cleanDest, restAfter)

lookupRefLinkAt :: IntMap (Text, Text) -> Text -> Maybe (Text, Text, Text)
lookupRefLinkAt bracketMatches txt = do
    (lbl, afterLbl) <- IntMap.lookup (TxtForeign.lengthWord8 txt) bracketMatches
    (refId, afterRef) <- IntMap.lookup (TxtForeign.lengthWord8 afterLbl) bracketMatches
    if not (Txt.null lbl) && not (Txt.null refId)
        then Just (lbl, refId, afterRef)
        else Nothing

rewriteLineInlineLinks :: Bool -> RefLinkState -> Text -> (Text, RefLinkState)
rewriteLineInlineLinks includeImages st0 fullLine =
    let initRuns :: BacktickRuns
        initRuns = countBacktickRuns fullLine
        bracketMatches :: IntMap (Text, Text)
        bracketMatches = computeBalancedMatches '[' ']' fullLine
        parenMatches :: IntMap (Text, Text)
        parenMatches = computeBalancedMatches '(' ')' fullLine
    in  go initRuns bracketMatches parenMatches [] st0 fullLine
  where
    go ::
           BacktickRuns
        -> IntMap (Text, Text)
        -> IntMap (Text, Text)
        -> [Text]
        -> RefLinkState
        -> Text
        -> (Text, RefLinkState)
    go !_ _ _ acc st remTxt | Txt.null remTxt = (Txt.concat (reverse acc), st)
    go !runs bMatches pMatches acc st remTxt
        | "`" `Txt.isPrefixOf` remTxt =
            let (ticks, afterTicks) = Txt.span (== '`') remTxt
                tLen :: Int
                tLen = Txt.length ticks
                runsAfterOpen :: BacktickRuns
                runsAfterOpen = consumeBacktickRun tLen runs
            in  case matchExactBacktickSpan tLen runsAfterOpen afterTicks of
                    Just (codeBody, restAfter, nextRuns) ->
                        let spanTxt :: Text
                            spanTxt = ticks <> codeBody <> ticks
                        in  go nextRuns bMatches pMatches (spanTxt : acc) st restAfter
                    Nothing ->
                        go runsAfterOpen bMatches pMatches (ticks : acc) st afterTicks
        | "\\" `Txt.isPrefixOf` remTxt =
            let afterSlash :: Text
                afterSlash = Txt.drop 1 remTxt
                (escSeg, restAfter) = Txt.splitAt 2 remTxt
                nextRuns :: BacktickRuns
                nextRuns = case Txt.uncons afterSlash of
                    Just ('`', _) -> consumeEscapedBacktick afterSlash runs
                    _             -> runs
            in  go nextRuns bMatches pMatches (escSeg : acc) st restAfter
        | "![" `Txt.isPrefixOf` remTxt =
            case lookupInlineLinkAt bMatches pMatches (Txt.drop 1 remTxt) of
                Just (labelTxt, destTxt, restAfter) ->
                    let consumed :: Text
                        consumed = "![" <> labelTxt <> "](" <> destTxt <> ")"
                        nextRuns :: BacktickRuns
                        nextRuns = decrementSpanRuns remTxt restAfter runs
                    in  if includeImages
                            then
                                let (refNum, nextSt) = allocateRef destTxt st
                                    replaced :: Text
                                    replaced = "![" <> labelTxt <> "][" <> Txt.pack (show refNum) <> "]"
                                in  go nextRuns bMatches pMatches (replaced : acc) nextSt restAfter
                            else go nextRuns bMatches pMatches (consumed : acc) st restAfter
                Nothing ->
                    go runs bMatches pMatches ("![" : acc) st (Txt.drop 2 remTxt)
        | "[" `Txt.isPrefixOf` remTxt =
            case lookupInlineLinkAt bMatches pMatches remTxt of
                Just (labelTxt, destTxt, restAfter) ->
                    let nextRuns :: BacktickRuns
                        nextRuns = decrementSpanRuns remTxt restAfter runs
                        (refNum, nextSt) = allocateRef destTxt st
                        replaced :: Text
                        replaced = "[" <> labelTxt <> "][" <> Txt.pack (show refNum) <> "]"
                    in  go nextRuns bMatches pMatches (replaced : acc) nextSt restAfter
                Nothing ->
                    go runs bMatches pMatches ("[" : acc) st (Txt.drop 1 remTxt)
        | otherwise =
            let (plain, restAfter) = Txt.break (\ c -> c == '`' || c == '\\' || c == '!' || c == '[') remTxt
            in  if Txt.null plain
                    then case Txt.uncons remTxt of
                        Nothing      -> (Txt.concat (reverse acc), st)
                        Just (c, rs) -> go runs bMatches pMatches (Txt.singleton c : acc) st rs
                    else go runs bMatches pMatches (plain : acc) st restAfter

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
    findFreeId !candidate used
        | Set.member candidate used = findFreeId (candidate + 1) used
        | otherwise                 = candidate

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

data DelimStripResult
    = DelimStripMatched !Text !Text
    | DelimStripRejectedEarly
    | DelimStripUnclosedEof

stripInlineMarkdown :: Text -> Text
stripInlineMarkdown = stripInlineMarkdownWith True True

stripInlineMarkdownWith :: Bool -> Bool -> Text -> Text
stripInlineMarkdownWith allowLinks allowImages fullLine =
    let initRuns :: BacktickRuns
        initRuns = countBacktickRuns fullLine
        needBracketMap :: Bool
        needBracketMap = allowLinks || allowImages
        bMatches :: IntMap (Text, Text)
        bMatches = if needBracketMap then computeBalancedMatches '[' ']' fullLine else IntMap.empty
        pMatches :: IntMap (Text, Text)
        pMatches = if needBracketMap then computeBalancedMatches '(' ')' fullLine else IntMap.empty
    in  go initRuns Set.empty bMatches pMatches Nothing [] fullLine
  where
    nextFailedOnRunChange :: BacktickRuns -> BacktickRuns -> Set Text -> Set Text
    nextFailedOnRunChange prevRuns nextRuns curFailed
        | nextRuns /= prevRuns = Set.empty
        | otherwise            = curFailed

    go ::
           BacktickRuns
        -> Set Text
        -> IntMap (Text, Text)
        -> IntMap (Text, Text)
        -> Maybe Char
        -> [Text]
        -> Text
        -> Text
    go !_ _ _ _ _ acc remTxt | Txt.null remTxt = Txt.concat (reverse acc)
    go !runs !failedDelims bMatches pMatches prevCh acc remTxt
        | "<!--" `Txt.isPrefixOf` remTxt =
            case Txt.breakOn "-->" (Txt.drop 4 remTxt) of
                (commentBody, closeRest)
                    | not (Txt.null closeRest) ->
                        let nextRuns :: BacktickRuns
                            nextRuns = decrementBacktickRuns commentBody runs
                            nextFailed :: Set Text
                            nextFailed = nextFailedOnRunChange runs nextRuns failedDelims
                        in  go nextRuns nextFailed bMatches pMatches prevCh acc (Txt.drop 3 closeRest)
                _ -> go runs failedDelims bMatches pMatches (Just '-') ("<!--" : acc) (Txt.drop 4 remTxt)
        | "\\" `Txt.isPrefixOf` remTxt =
            let afterSlash :: Text
                afterSlash = Txt.drop 1 remTxt
            in  case Txt.uncons afterSlash of
                    Just (c, rs) | isAsciiPunct c ->
                        let nextRuns :: BacktickRuns
                            nextRuns = if c == '`' then consumeEscapedBacktick afterSlash runs else runs
                        in  go nextRuns failedDelims bMatches pMatches (Just c) (Txt.singleton c : acc) rs
                    _ -> go runs failedDelims bMatches pMatches (Just '\\') ("\\" : acc) afterSlash
        | "`" `Txt.isPrefixOf` remTxt =
            let (ticks, afterTicks) = Txt.span (== '`') remTxt
                tLen :: Int
                tLen = Txt.length ticks
                runsAfterOpen :: BacktickRuns
                runsAfterOpen = consumeBacktickRun tLen runs
            in  case matchExactBacktickSpan tLen runsAfterOpen afterTicks of
                    Just (codeBody, closeRest, nextRuns) ->
                        go nextRuns failedDelims bMatches pMatches (lastCharOf codeBody prevCh) (codeBody : acc) closeRest
                    Nothing ->
                        go runsAfterOpen failedDelims bMatches pMatches (Just '`') (ticks : acc) afterTicks
        | allowImages && "![" `Txt.isPrefixOf` remTxt =
            case lookupInlineLinkAt bMatches pMatches (Txt.drop 1 remTxt) of
                Just (altTxt, _, restAfter) ->
                    let stripped :: Text
                        stripped = stripInlineMarkdownWith False False altTxt
                        nextRuns :: BacktickRuns
                        nextRuns = decrementSpanRuns remTxt restAfter runs
                        nextFailed :: Set Text
                        nextFailed = nextFailedOnRunChange runs nextRuns failedDelims
                    in  go nextRuns nextFailed bMatches pMatches (lastCharOf stripped prevCh) (stripped : acc) restAfter
                Nothing -> case lookupRefLinkAt bMatches (Txt.drop 1 remTxt) of
                    Just (altTxt, _, restAfter) ->
                        let stripped :: Text
                            stripped = stripInlineMarkdownWith False False altTxt
                            nextRuns :: BacktickRuns
                            nextRuns = decrementSpanRuns remTxt restAfter runs
                            nextFailed :: Set Text
                            nextFailed = nextFailedOnRunChange runs nextRuns failedDelims
                        in  go nextRuns nextFailed bMatches pMatches (lastCharOf stripped prevCh) (stripped : acc) restAfter
                    Nothing -> go runs failedDelims bMatches pMatches (Just '[') ("![" : acc) (Txt.drop 2 remTxt)
        | allowLinks && "[" `Txt.isPrefixOf` remTxt =
            case lookupInlineLinkAt bMatches pMatches remTxt of
                Just (lblTxt, _, restAfter) ->
                    let stripped :: Text
                        stripped = stripInlineMarkdownWith False allowImages lblTxt
                        nextRuns :: BacktickRuns
                        nextRuns = decrementSpanRuns remTxt restAfter runs
                        nextFailed :: Set Text
                        nextFailed = nextFailedOnRunChange runs nextRuns failedDelims
                    in  go nextRuns nextFailed bMatches pMatches (lastCharOf stripped prevCh) (stripped : acc) restAfter
                Nothing -> case lookupRefLinkAt bMatches remTxt of
                    Just (lblTxt, _, restAfter) ->
                        let stripped :: Text
                            stripped = stripInlineMarkdownWith False allowImages lblTxt
                            nextRuns :: BacktickRuns
                            nextRuns = decrementSpanRuns remTxt restAfter runs
                            nextFailed :: Set Text
                            nextFailed = nextFailedOnRunChange runs nextRuns failedDelims
                        in  go nextRuns nextFailed bMatches pMatches (lastCharOf stripped prevCh) (stripped : acc) restAfter
                    Nothing -> go runs failedDelims bMatches pMatches (Just '[') ("[" : acc) (Txt.drop 1 remTxt)
        | "<https://" `Txt.isPrefixOf` remTxt || "<http://" `Txt.isPrefixOf` remTxt =
            case Txt.breakOn ">" (Txt.drop 1 remTxt) of
                (urlTxt, closeRest)
                    | not (Txt.null closeRest) && not (Txt.any Char.isSpace urlTxt) ->
                        let nextRuns :: BacktickRuns
                            nextRuns = decrementBacktickRuns urlTxt runs
                            nextFailed :: Set Text
                            nextFailed = nextFailedOnRunChange runs nextRuns failedDelims
                        in  go nextRuns nextFailed bMatches pMatches (lastCharOf urlTxt prevCh) (urlTxt : acc) (Txt.drop 1 closeRest)
                _ -> go runs failedDelims bMatches pMatches (Just '<') ("<" : acc) (Txt.drop 1 remTxt)
        | Just (c, rs) <- Txt.uncons remTxt
        , c == '*' || c == '_' || c == '~' =
            tryDelimCandidates (delimCandidatesFor c (maybe False isAsciiAlnum prevCh)) failedDelims c rs
        | otherwise =
            let (plain, restAfter) = Txt.break isInlineSpecial remTxt
            in  if Txt.null plain
                    then case Txt.uncons remTxt of
                        Nothing      -> Txt.concat (reverse acc)
                        Just (c, rs) -> go runs failedDelims bMatches pMatches (Just c) (Txt.singleton c : acc) rs
                    else go runs failedDelims bMatches pMatches (lastCharOf plain prevCh) (plain : acc) restAfter
      where
        delimCandidatesFor :: Char -> Bool -> [(Text, Bool)]
        delimCandidatesFor '*' _             = [("***", False), ("**", False), ("*", False)]
        delimCandidatesFor '_' prevWord      = if prevWord then [] else [("___", True), ("__", True), ("_", True)]
        delimCandidatesFor '~' _             = [("~~", False)]
        delimCandidatesFor _   _             = []

        tryDelimCandidates :: [(Text, Bool)] -> Set Text -> Char -> Text -> Text
        tryDelimCandidates [] nextFailed leadCh afterLead =
            go runs nextFailed bMatches pMatches (Just leadCh) (Txt.singleton leadCh : acc) afterLead
        tryDelimCandidates ((delim, reqWord) : more) curFailed leadCh afterLead
            | not (delim `Txt.isPrefixOf` remTxt) || Set.member delim curFailed =
                tryDelimCandidates more curFailed leadCh afterLead
            | otherwise = case stripFlankingDelimited delim reqWord runs remTxt of
                DelimStripMatched inner restAfter ->
                    let stripped :: Text
                        stripped = stripInlineMarkdownWith allowLinks allowImages inner
                    in  go (decrementBacktickRuns inner runs) curFailed bMatches pMatches (lastCharOf stripped prevCh) (stripped : acc) restAfter
                DelimStripRejectedEarly ->
                    tryDelimCandidates more curFailed leadCh afterLead
                DelimStripUnclosedEof ->
                    tryDelimCandidates more (Set.insert delim curFailed) leadCh afterLead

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
    -- 末尾到達時は 'DelimStripUnclosedEof' を返して呼び出し側の未閉鎖メモ化を有効にし、O(N^2) を防ぐ。
    stripFlankingDelimited :: Text -> Bool -> BacktickRuns -> Text -> DelimStripResult
    stripFlankingDelimited delim requireWordBoundary runsMap txt =
        case Txt.stripPrefix delim txt of
            Nothing -> DelimStripRejectedEarly
            Just afterOpen -> case Txt.uncons afterOpen of
                Just (firstCh, _)
                    | not (Char.isSpace firstCh) ->
                        scanClose runsMap Nothing [] afterOpen
                _ -> DelimStripRejectedEarly
      where
        delimChar :: Char
        delimChar = case Txt.uncons delim of
            Just (c, _) -> c
            Nothing     -> '*'

        scanClose :: BacktickRuns -> Maybe Char -> [Text] -> Text -> DelimStripResult
        scanClose !_ _ _ remT | Txt.null remT = DelimStripUnclosedEof
        scanClose !runs prevInner accInner remT
            | "\\" `Txt.isPrefixOf` remT =
                let afterSlash :: Text
                    afterSlash = Txt.drop 1 remT
                    (escSeg, restAfter) = Txt.splitAt 2 remT
                    nextRuns :: BacktickRuns
                    nextRuns = case Txt.uncons afterSlash of
                        Just ('`', _) -> consumeEscapedBacktick afterSlash runs
                        _             -> runs
                in  scanClose nextRuns (lastCharOf escSeg prevInner) (escSeg : accInner) restAfter
            | "`" `Txt.isPrefixOf` remT =
                let (ticks, afterTicks) = Txt.span (== '`') remT
                    tLen :: Int
                    tLen = Txt.length ticks
                    runsAfterOpen :: BacktickRuns
                    runsAfterOpen = consumeBacktickRun tLen runs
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
                    DelimStripMatched (Txt.concat (reverse accInner)) afterClose
            | otherwise =
                let (chunk, restAfter) = Txt.break (\ c -> c == '\\' || c == '`' || c == delimChar) remT
                in  if Txt.null chunk
                        then case Txt.uncons remT of
                            Nothing      -> DelimStripUnclosedEof
                            Just (c, rs) -> scanClose runs (Just c) (Txt.singleton c : accInner) rs
                        else scanClose runs (lastCharOf chunk prevInner) (chunk : accInner) restAfter

-- =============================================================================
-- YAML Frontmatter ⇔ 文書メタデータ双方向同期 (M69 Phase 2)
-- =============================================================================

-- | 先頭の YAML Frontmatter (@--- ... ---@) から @title@ / @folder@ / @tags@ を抽出し、
-- 'ExtensionMetadataPatch' と更新後本文（@removeFrontmatter == True@ 時は Frontmatter を除去）を返す。
syncFrontmatterToMetadataBody ::
       Bool
    -> DocumentBody
    -> Either ExtensionError (DocumentBody, Maybe ExtensionMetadataPatch, [LocalizedText])
syncFrontmatterToMetadataBody removeFrontmatter body =
    let normalized :: Text
        normalized = normalizeLineEndings (toText body)

        withoutBom :: Text
        withoutBom = fromMaybe normalized (Txt.stripPrefix "\xFEFF" normalized)
    in  case splitFrontmatterRaw withoutBom of
            Nothing ->
                Left
                    (ExtensionExecutionError ExtErrNoTargetFound
                        (jaEnText
                            "先頭に有効な YAML Frontmatter（--- で囲まれたヘッダ）が見つかりません。"
                            "No valid leading YAML Frontmatter (--- header) found."))
            Just (fmLines, restBody) ->
                case parseFrontmatterPatch fmLines of
                    Nothing ->
                        Left
                            (ExtensionExecutionError ExtErrInvalidInput
                                (jaEnText
                                    "先頭のブロックは有効な YAML Frontmatter ではありません。"
                                    "The leading block is not valid YAML Frontmatter."))
                    Just patch ->
                        let fields :: [LocalizedText]
                            fields =
                                [ jaEnText "タイトル" "title" | isSetField patch.patchTitle ]
                                    <> [ jaEnText "フォルダ" "folder" | isSetField patch.patchFolder ]
                                    <> [ jaEnText "タグ" "tags" | isSetField patch.patchTags ]
                            hasAny :: Bool
                            hasAny = hasMetadataPatchChanges patch
                            nextBody :: DocumentBody
                            nextBody
                                | removeFrontmatter && hasAny = DocumentBody restBody
                                | otherwise                   = body
                            mPatch :: Maybe ExtensionMetadataPatch
                            mPatch = if hasAny then Just patch else Nothing
                        in  Right (nextBody, mPatch, fields)

-- | 現在の文書メタデータ（タイトル・フォルダ・タグ）を先頭 YAML Frontmatter へ書き出す。
-- 既存 Frontmatter がある場合は @title@ / @folder@ / @tags@ のみを更新し、その他の独自 YAML キーやコメントを保持する。
syncMetadataToFrontmatterBody ::
       Bool
    -> ExtensionDocumentMeta
    -> DocumentBody
    -> DocumentBody
syncMetadataToFrontmatterBody includeEmpty meta body =
    let normalized :: Text
        normalized = normalizeLineEndings (toText body)

        (bomPrefix, contentNoBom) = case Txt.stripPrefix "\xFEFF" normalized of
            Just rest -> ("\xFEFF", rest)
            Nothing   -> ("", normalized)

        cleanFolder :: Maybe Text
        cleanFolder = case meta.folder of
            Just f
                | not (Txt.null (Txt.strip f)) -> Just (Txt.strip f)
            _ -> Nothing

        cleanTags :: [Text]
        cleanTags = filter (not . Txt.null) (map Txt.strip meta.tags)

        titleEntry :: [Text]
        titleEntry = ["title: " <> renderYamlDoubleQuoted meta.title]

        folderEntry :: Bool -> [Text]
        folderEntry forceEmit = case cleanFolder of
            Just fp -> ["folder: " <> renderYamlDoubleQuoted fp]
            Nothing
                | forceEmit -> ["folder: null"]
                | otherwise -> []

        tagsEntry :: Bool -> [Text]
        tagsEntry forceEmit = case cleanTags of
            []
                | forceEmit -> ["tags: []"]
                | otherwise -> []
            ts -> "tags:" : map (\ t -> "  - " <> renderYamlDoubleQuoted t) ts
    in  case splitFrontmatterRaw contentNoBom >>= (\ (fmLines, restBody) -> fmap (const (fmLines, restBody)) (parseFrontmatterPatch fmLines)) of
            Just (existingFmLines, restBody) ->
                let updatedFm :: [Text]
                    updatedFm = updateExistingFrontmatter
                        existingFmLines
                        titleEntry
                        (folderEntry True)
                        (tagsEntry True)
                        (folderEntry includeEmpty)
                        (tagsEntry includeEmpty)
                    header :: Text
                    header = Txt.intercalate "\n" ("---" : updatedFm <> ["---"]) <> "\n"
                in  DocumentBody $ bomPrefix <>
                        if Txt.null restBody
                            then header
                            else header <> "\n" <> restBody
            Nothing ->
                let newFmLines :: [Text]
                    newFmLines = titleEntry <> folderEntry includeEmpty <> tagsEntry includeEmpty
                    header :: Text
                    header = Txt.intercalate "\n" ("---" : newFmLines <> ["---"]) <> "\n"
                in  DocumentBody $ bomPrefix <>
                        if Txt.null contentNoBom
                            then header
                            else header <> "\n" <> contentNoBom
  where
    updateExistingFrontmatter ::
           [Text]
        -> [Text]
        -> [Text]
        -> [Text]
        -> [Text]
        -> [Text]
        -> [Text]
    updateExistingFrontmatter fmLines tLines fLinesExisting tagsLinesExisting fLinesNew tagsLinesNew =
        let (rewritten, seenT, seenF, seenTags) = go False False False [] fmLines
            appended :: [Text]
            appended =
                (if seenT then [] else tLines)
                    <> (if seenF then [] else fLinesNew)
                    <> (if seenTags then [] else tagsLinesNew)
        in  rewritten <> appended
      where
        go :: Bool -> Bool -> Bool -> [[Text]] -> [Text] -> ([Text], Bool, Bool, Bool)
        go sT sF sTags acc [] = (concat (reverse acc), sT, sF, sTags)
        go sT sF sTags acc (ln : rest)
            | isYamlBlankOrComment ln = go sT sF sTags ([ln] : acc) rest
            | otherwise = case splitYamlKeyValueLine ln of
                Just (kName, _) ->
                    let (contLines, afterCont) = spanYamlBlockContinuation rest
                    in  case Txt.toLower kName of
                            "title" ->
                                if sT
                                    then go True sF sTags acc afterCont
                                    else go True sF sTags (tLines : acc) afterCont
                            "folder" ->
                                if sF
                                    then go sT True sTags acc afterCont
                                    else go sT True sTags (fLinesExisting : acc) afterCont
                            "tags" ->
                                if sTags
                                    then go sT sF True acc afterCont
                                    else go sT sF True (tagsLinesExisting : acc) afterCont
                            _ ->
                                go sT sF sTags ((ln : contLines) : acc) afterCont
                Nothing ->
                    go sT sF sTags ([ln] : acc) rest

splitFrontmatterRaw :: Text -> Maybe ([Text], Text)
splitFrontmatterRaw txt = case Txt.stripPrefix "---\n" txt of
    Nothing        -> Nothing
    Just afterOpen -> findClose [] afterOpen
  where
    findClose :: [Text] -> Text -> Maybe ([Text], Text)
    findClose accRev remaining
        | Txt.null remaining = Nothing
        | otherwise =
            let (rawLine, afterLine) = Txt.breakOn "\n" remaining
                restAfterNl :: Text
                restAfterNl = fromMaybe "" (Txt.stripPrefix "\n" afterLine)
            in  if rawLine == "---"
                    then Just (reverse accRev, stripSingleLeadingNewline restAfterNl)
                    else if Txt.null afterLine
                        then Nothing
                        else findClose (rawLine : accRev) restAfterNl

    stripSingleLeadingNewline :: Text -> Text
    stripSingleLeadingNewline s = fromMaybe s (Txt.stripPrefix "\n" s)

parseFrontmatterPatch :: [Text] -> Maybe ExtensionMetadataPatch
parseFrontmatterPatch = go emptyExtensionMetadataPatch 0
  where
    go :: ExtensionMetadataPatch -> Int -> [Text] -> Maybe ExtensionMetadataPatch
    go acc !keyCount []
        | keyCount > 0 = Just acc
        | otherwise    = Nothing
    go acc !keyCount (ln : rest)
        | isYamlBlankOrComment ln = go acc keyCount rest
        | isYamlIndentedLine ln   = Nothing
        | otherwise = do
            (keyName, rawVal) <- splitYamlKeyValueLine ln
            let normKey :: Text
                normKey = Txt.toLower keyName
                trimmedVal :: Text
                trimmedVal = Txt.strip rawVal
            case normKey of
                "title" ->
                    let (_, afterCont) = spanYamlBlockContinuation rest
                        nextTitle :: PatchField Text
                        nextTitle = case parseYamlScalar trimmedVal of
                            Just (Just s) -> SetField s
                            _             -> acc.patchTitle
                    in  go (acc { patchTitle = nextTitle }) (keyCount + 1) afterCont
                "folder" ->
                    let (_, afterCont) = spanYamlBlockContinuation rest
                        nextFolder :: PatchField (Maybe Text)
                        nextFolder = case parseYamlScalar trimmedVal of
                            Just Nothing -> SetField Nothing
                            Just (Just s)
                                | Txt.null (Txt.strip s) -> SetField Nothing
                                | otherwise              -> SetField (Just (Txt.strip s))
                            Nothing -> acc.patchFolder
                    in  go (acc { patchFolder = nextFolder }) (keyCount + 1) afterCont
                "tags"
                    | Txt.null trimmedVal ->
                        let (blockItems, afterBlock) = collectYamlBlockSequence rest
                        in  go (acc { patchTags = SetField blockItems }) (keyCount + 1) afterBlock
                    | otherwise ->
                        let (_, afterCont) = spanYamlBlockContinuation rest
                        in  case parseYamlInlineTags trimmedVal of
                                Nothing -> go acc (keyCount + 1) afterCont
                                Just ts -> go (acc { patchTags = SetField ts }) (keyCount + 1) afterCont
                _ ->
                    let (_, afterCont) = spanYamlBlockContinuation rest
                    in  go acc (keyCount + 1) afterCont

parseYamlInlineTags :: Text -> Maybe [Text]
parseYamlInlineTags raw =
    fmap (filter (not . Txt.null) . map Txt.strip) (parseYamlInlineSequence raw)
