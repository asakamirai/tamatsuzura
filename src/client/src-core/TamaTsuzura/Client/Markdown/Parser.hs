{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | CommonMark / GFM 実用サブセットおよびプレーンテキスト向けの純粋ブロックパーサ。
-- 先頭 YAML Frontmatter・参照リンク定義・脚注定義・コールアウト・動的目次・
-- ネストリスト・GFM テーブル・HTML コメントを O(L) で安全にパースする。
module TamaTsuzura.Client.Markdown.Parser
    ( -- * 公開パーサ・ソース行操作 API
      parseMarkdown
    , parseMarkdownLocated
    , parsePlainTextLocated
    , toggleTaskListAtLine
      -- * 軽量アウトラインスキャナ共有補助関数
    , ListKind(..)
    , maxListNestDepth
    , extractYamlFrontmatter
    , extractDocumentDefs
    , isTocMarkerLine
    , parseCalloutHeader
    , parseFenceOpen
    , isFenceClose
    , parseAtxHeading
    , isBlockQuoteLine
    , stripQuotePrefix
    , skipTableStart
    , isTableRowLine
    , parseListLineHeader
    , parseTopLevelListHeader
    , isSameListLevel
    , isSameListKind
    , startsHtmlComment
    , consumeHtmlCommentBlock
    , consumeHtmlCommentBlockCount
    ) where

import qualified Data.Char                                 as Char
import           Data.Map.Strict                           (Map)
import qualified Data.Map.Strict                           as Map
import           Data.Maybe                                (fromMaybe, isJust, isNothing)
import qualified Data.Set                                  as Set
import           Data.Text                                 (Text)
import qualified Data.Text                                 as Txt
import           TamaTsuzura.Client.Markdown.Ast
    ( CalloutKind(..)
    , FootnoteItem(..)
    , ListItem(..)
    , LocatedMarkdownBlock(..)
    , MarkdownBlock(..)
    , MarkdownInline(..)
    , SafeUrl
    , TableAlign(..)
    , mkSafeUrl
    , splitNormalizedLines
    )
import           TamaTsuzura.Client.Markdown.Parser.Inline
    ( InlineParseEnv(..)
    , extractLinkDestAndTitle
    , isValidFootnoteLabel
    , normalizeRefLabel
    , parseInlinesWithEnv
    , parsePlainTextInlines
    , splitBalanced
    )
import           TamaTsuzura.Common.Markdown.Syntax
    ( isCommonMarkFenceClose
    , isThematicBreak
    , measureIndent
    , parseCommonMarkFenceOpen
    , stripUpTo3Spaces
    )
import           TamaTsuzura.Common.Ruby
    ( MatchOutcome(..)
    , matchBraceRubyAt
    )

-- | Markdown テキストをブロック AST リストへ純粋にパースする。
-- 日常執筆で利用頻度の高い CommonMark / GFM 実用サブセットを網羅し、
-- 任意の入力に対して部分関数や例外を用いず全域で安全に結果を返す。
parseMarkdown :: Text -> [MarkdownBlock]
parseMarkdown = map (.block) . parseMarkdownLocated

-- | Markdown テキストをソース行範囲 (1 始まり) 付きブロック AST リストへ O(L) で純粋にパースする。
-- 先頭 YAML Frontmatter・参照スタイルリンク定義・脚注定義・コールアウト・動的 @[TOC]@ を認識する。
parseMarkdownLocated :: Text -> [LocatedMarkdownBlock]
parseMarkdownLocated input =
    let rawLines :: [Text]
        rawLines = splitNormalizedLines input

        totalLines :: Int
        totalLines = max 1 (length rawLines)

        (mFrontmatter, startLn, bodyLines) = case extractYamlFrontmatter rawLines of
            Just (fmFields, fmEnd, restLines) ->
                (Just (LocatedMarkdownBlock 1 fmEnd (MdFrontmatter fmFields)), fmEnd + 1, restLines)
            Nothing ->
                (Nothing, 1, rawLines)

        (refMap, fnDefMap, cleanedLines) = extractDocumentDefs bodyLines

        parseEnv :: InlineParseEnv
        parseEnv = InlineParseEnv
            { refLinks     = refMap
            , footnoteKeys = Map.keysSet fnDefMap
            }

        parsedBody :: [LocatedMarkdownBlock]
        parsedBody = parseBlocksLocatedWithEnv parseEnv startLn cleanedLines

        resolvedBody :: [LocatedMarkdownBlock]
        resolvedBody =
            if Map.null fnDefMap
                then parsedBody
                else resolveFootnotes refMap fnDefMap totalLines parsedBody
    in  case mFrontmatter of
            Just fmBlk -> fmBlk : resolvedBody
            Nothing    -> resolvedBody

-- | プレーンテキスト文書をソース行範囲 (1 始まり) 付きブロック AST 列へ純粋にパースする (M67 Phase 1)。
-- 空行で段落を分割し、段落内の単一改行は 'InlineHardBreak'、インラインはルビ・傍点のみを認識する。
parsePlainTextLocated :: Text -> [LocatedMarkdownBlock]
parsePlainTextLocated input = go 1 (splitNormalizedLines input)
  where
    go :: Int -> [Text] -> [LocatedMarkdownBlock]
    go _ [] = []
    go lineNo (l : ls)
        | Txt.null (Txt.strip l) =
            let nextLn :: Int
                nextLn = lineNo + 1
            in  nextLn `seq` go nextLn ls
        | otherwise =
            let (moreNonBlank, afterPara) = break (Txt.null . Txt.strip) ls
                paraLines :: [Text]
                paraLines = l : moreNonBlank
                consumed :: Int
                consumed = length paraLines
                endLn :: Int
                endLn = lineNo + max 0 (consumed - 1)
                nextLn :: Int
                nextLn = lineNo + consumed
                inlines :: [MarkdownInline]
                inlines = joinPlainLines paraLines
            in  nextLn `seq` (LocatedMarkdownBlock lineNo endLn (MdParagraph inlines) : go nextLn afterPara)

    joinPlainLines :: [Text] -> [MarkdownInline]
    joinPlainLines []       = []
    joinPlainLines [single] = parsePlainTextInlines single
    joinPlainLines (x : xs) = parsePlainTextInlines x <> [InlineHardBreak] <> joinPlainLines xs

-- | 指定した 1 始まりソース行番号の Markdown タスクリストチェックボックス (@[ ]@ / @[x]@ / @[X]@) を
-- トグルした新しい本文を返す (M67 Phase 1)。対象行がタスクリスト項目でない場合は 'Nothing' を返す。
-- 元の改行コード (CRLF / LF) および前後行は一切改変しない。
toggleTaskListAtLine :: Int -> Text -> Maybe Text
toggleTaskListAtLine targetLine rawBody
    | targetLine <= 0 = Nothing
    | otherwise       = go 1 [] rawBody
  where
    go :: Int -> [Text] -> Text -> Maybe Text
    go !curLine acc remTxt
        | Txt.null remTxt = Nothing
        | curLine == targetLine =
            let (lineBody, lineEnding, afterLine) = splitRawLine remTxt
            in  case toggleTaskMarkerInLine lineBody of
                    Nothing          -> Nothing
                    Just toggledLine -> Just (Txt.concat (reverse (afterLine : lineEnding : toggledLine : acc)))
        | otherwise =
            let (lineBody, lineEnding, afterLine) = splitRawLine remTxt
                nextLine :: Int
                nextLine = curLine + 1
            in  if Txt.null lineEnding
                    then Nothing
                    else nextLine `seq` go nextLine (lineEnding : lineBody : acc) afterLine

    splitRawLine :: Text -> (Text, Text, Text)
    splitRawLine txt =
        let (before, rest) = Txt.break (\ c -> c == '\n' || c == '\r') txt
        in  if Txt.isPrefixOf "\r\n" rest
                then (before, "\r\n", Txt.drop 2 rest)
                else case Txt.uncons rest of
                    Just (nl, after) -> (before, Txt.singleton nl, after)
                    Nothing          -> (before, "", "")

    toggleTaskMarkerInLine :: Text -> Maybe Text
    toggleTaskMarkerInLine line =
        let (prefix1, rest1) = consumeQuoteAndIndent line
        in  case consumeListMarker prefix1 rest1 of
                Nothing -> Nothing
                Just (fullPrefix, afterMarker)
                    | Just tailTxt <- Txt.stripPrefix "[ ] " afterMarker  -> Just (fullPrefix <> "[x] " <> tailTxt)
                    | Just tailTxt <- Txt.stripPrefix "[ ]\t" afterMarker -> Just (fullPrefix <> "[x]\t" <> tailTxt)
                    | afterMarker == "[ ]"                                -> Just (fullPrefix <> "[x]")
                    | Just tailTxt <- Txt.stripPrefix "[x] " afterMarker  -> Just (fullPrefix <> "[ ] " <> tailTxt)
                    | Just tailTxt <- Txt.stripPrefix "[x]\t" afterMarker -> Just (fullPrefix <> "[ ]\t" <> tailTxt)
                    | afterMarker == "[x]"                                -> Just (fullPrefix <> "[ ]")
                    | Just tailTxt <- Txt.stripPrefix "[X] " afterMarker  -> Just (fullPrefix <> "[ ] " <> tailTxt)
                    | Just tailTxt <- Txt.stripPrefix "[X]\t" afterMarker -> Just (fullPrefix <> "[ ]\t" <> tailTxt)
                    | afterMarker == "[X]"                                -> Just (fullPrefix <> "[ ]")
                    | otherwise                                           -> Nothing

    consumeQuoteAndIndent :: Text -> (Text, Text)
    consumeQuoteAndIndent = goPrefix []
      where
        goPrefix :: [Text] -> Text -> (Text, Text)
        goPrefix acc remTxt =
            let (ws, afterWs) = Txt.span (\ c -> c == ' ' || c == '\t') remTxt
            in  case Txt.uncons afterWs of
                    Just ('>', afterGt) ->
                        let (optSp, nextRem) =
                                case Txt.uncons afterGt of
                                    Just (' ', r2) -> (" ", r2)
                                    _              -> ("", afterGt)
                        in  goPrefix (optSp : ">" : ws : acc) nextRem
                    _ ->
                        (Txt.concat (reverse (ws : acc)), afterWs)

    consumeListMarker :: Text -> Text -> Maybe (Text, Text)
    consumeListMarker prefix rest = case Txt.uncons rest of
        Just (marker, afterM)
            | marker == '-' || marker == '*' || marker == '+' ->
                case Txt.uncons afterM of
                    Just (sp, afterSp) | sp == ' ' || sp == '\t' ->
                        let (extraWs, afterWs) = Txt.span (\ c -> c == ' ' || c == '\t') afterSp
                        in  Just (prefix <> Txt.pack [marker, sp] <> extraWs, afterWs)
                    _ -> Nothing
        _ ->
            let (digits, afterDigits) = Txt.span Char.isDigit rest
            in  if Txt.null digits || Txt.length digits > 9
                    then Nothing
                    else case Txt.uncons afterDigits of
                        Just (punct, afterP) | punct == '.' || punct == ')' ->
                            case Txt.uncons afterP of
                                Just (sp, afterSp) | sp == ' ' || sp == '\t' ->
                                    let (extraWs, afterWs) = Txt.span (\ c -> c == ' ' || c == '\t') afterSp
                                    in  Just (prefix <> digits <> Txt.pack [punct, sp] <> extraWs, afterWs)
                                _ -> Nothing
                        _ -> Nothing

-- | 文書先頭 (1 行目) の YAML Frontmatter (@--- ... ---@ / @...@) を抽出する。
-- 有効なキー・値エントリが 1 件以上あり 200 行以内で閉じられている場合のみ認識し、
-- 単なる水平線 @---@ との誤認を避ける。
extractYamlFrontmatter :: [Text] -> Maybe ([(Text, Text)], Int, [Text])
extractYamlFrontmatter (firstLine : rest)
    | Txt.stripEnd firstLine == "---" = findClose 2 [] rest
  where
    maxFrontmatterLines :: Int
    maxFrontmatterLines = 200

    findClose :: Int -> [Text] -> [Text] -> Maybe ([(Text, Text)], Int, [Text])
    findClose _ _ [] = Nothing
    findClose !ln acc (l : ls)
        | ln > maxFrontmatterLines = Nothing
        | Txt.stripEnd l == "---" || Txt.stripEnd l == "..." =
            case parseSimpleYamlFields (reverse acc) of
                Just fields | not (null fields) -> Just (fields, ln, ls)
                _                               -> Nothing
        | otherwise =
            let nextLn :: Int
                nextLn = ln + 1
            in  nextLn `seq` findClose nextLn (l : acc) ls
extractYamlFrontmatter _ = Nothing

parseSimpleYamlFields :: [Text] -> Maybe [(Text, Text)]
parseSimpleYamlFields = go []
  where
    go :: [(Text, Text)] -> [Text] -> Maybe [(Text, Text)]
    go acc [] = Just (reverse acc)
    go acc (line : rest)
        | Txt.null (Txt.strip line) || Txt.isPrefixOf "#" (Txt.stripStart line) = go acc rest
        | Just (k, vPart) <- splitYamlKeyValue line =
            let trimmedV :: Text
                trimmedV = Txt.strip vPart
            in  if Txt.null trimmedV
                    then
                        let (listItems, afterList) = collectYamlListItems rest
                            joined :: Text
                            joined = Txt.intercalate ", " listItems
                        in  if Txt.null joined
                                then go acc afterList
                                else go ((k, joined) : acc) afterList
                    else
                        let cleanedV :: Text
                            cleanedV = cleanYamlScalar trimmedV
                        in  go ((k, cleanedV) : acc) rest
        | otherwise = Nothing

    splitYamlKeyValue :: Text -> Maybe (Text, Text)
    splitYamlKeyValue raw =
        let (indent, trimmedLeft) = measureIndent raw
        in  if indent > 0
                then Nothing
                else
                    let (k, r) = Txt.break (== ':') trimmedLeft
                        keyClean :: Text
                        keyClean = Txt.strip k
                    in  case Txt.uncons r of
                            Just (':', afterColon)
                                | not (Txt.null keyClean)
                                    && Txt.all isYamlKeyChar keyClean
                                    && (Txt.null afterColon || Txt.isPrefixOf " " afterColon || Txt.isPrefixOf "\t" afterColon) ->
                                    Just (keyClean, afterColon)
                            _ -> Nothing

    isYamlKeyChar :: Char -> Bool
    isYamlKeyChar ch =
        Char.isAlphaNum ch || ch == '_' || ch == '-' || ch == '.' || ch == '/'

    collectYamlListItems :: [Text] -> ([Text], [Text])
    collectYamlListItems = goList []
      where
        goList :: [Text] -> [Text] -> ([Text], [Text])
        goList acc [] = (reverse acc, [])
        goList acc (l : ls) =
            let stripped :: Text
                stripped = Txt.stripStart l
            in  case Txt.stripPrefix "- " stripped of
                    Just itemRaw ->
                        let cleaned :: Text
                            cleaned = cleanYamlScalar (Txt.strip itemRaw)
                        in  if Txt.null cleaned
                                then goList acc ls
                                else goList (cleaned : acc) ls
                    Nothing -> (reverse acc, l : ls)

    cleanYamlScalar :: Text -> Text
    cleanYamlScalar t
        | Txt.length t >= 2 && Txt.isPrefixOf "[" t && Txt.isSuffixOf "]" t =
            let inner :: Text
                inner = Txt.drop 1 (Txt.dropEnd 1 t)
                parts :: [Text]
                parts = filter (not . Txt.null) (map (unquoteSimple . Txt.strip) (Txt.splitOn "," inner))
            in  Txt.intercalate ", " parts
        | otherwise = unquoteSimple t

    unquoteSimple :: Text -> Text
    unquoteSimple t
        | Txt.length t >= 2 && Txt.isPrefixOf "\"" t && Txt.isSuffixOf "\"" t =
            Txt.replace "\\\"" "\"" (Txt.replace "\\\\" "\\" (Txt.drop 1 (Txt.dropEnd 1 t)))
        | Txt.length t >= 2 && Txt.isPrefixOf "'" t && Txt.isSuffixOf "'" t =
            Txt.replace "''" "'" (Txt.drop 1 (Txt.dropEnd 1 t))
        | otherwise = t

-- | 参照スタイルリンク定義 (@[ref]: url "title"@) および脚注定義 (@[^id]: body@) を
-- コードブロック・HTML コメント外から O(L) で抽出し、消費した行を空行へ置換することで
-- 後続ブロックの 1 始まりソース行番号を厳密に保持する。
extractDocumentDefs :: [Text] -> (Map Text (SafeUrl, Maybe Text), Map Text [Text], [Text])
extractDocumentDefs rawLines =
    let hasClose :: Bool
        hasClose = any (Txt.isInfixOf "-->") rawLines
    in  go True hasClose Map.empty Map.empty [] rawLines
  where
    maxRefDefs :: Int
    maxRefDefs = 2000

    maxFootnoteDefs :: Int
    maxFootnoteDefs = 500

    go ::
           Bool
        -> Bool
        -> Map Text (SafeUrl, Maybe Text)
        -> Map Text [Text]
        -> [Text]
        -> [Text]
        -> (Map Text (SafeUrl, Maybe Text), Map Text [Text], [Text])
    go _ _ refs fns acc [] = (refs, fns, reverse acc)
    go atBlockStart hc refs fns acc (l : ls)
        | Txt.null (Txt.strip l) =
            go True hc refs fns (l : acc) ls
        | hc && startsHtmlComment l =
            case consumeHtmlCommentRawCount l ls of
                Just (consumed, endsBlankTrailing, afterComment) ->
                    let taken :: [Text]
                        taken = take consumed (l : ls)
                    in  go endsBlankTrailing True refs fns (reverse taken <> acc) afterComment
                Nothing ->
                    go False False refs fns (l : acc) ls
        | Just (fc, fl, _) <- parseFenceOpen l =
            let (_, bodyPlusClose, afterFence) = collectFencedCodeCount fc fl ls
                rawTaken :: [Text]
                rawTaken = take (1 + bodyPlusClose) (l : ls)
            in  go True hc refs fns (reverse rawTaken <> acc) afterFence
        | atBlockStart
        , Just (fnLabel, firstBody) <- parseFootnoteDefHeader l =
            let (contBody, consumedCont, afterFn) = collectFootnoteContLines ls
                fullBody :: [Text]
                fullBody = firstBody : contBody
                blanks :: [Text]
                blanks = replicate (1 + consumedCont) ""
                nextFns :: Map Text [Text]
                nextFns
                    | Map.member fnLabel fns || Map.size fns >= maxFootnoteDefs = fns
                    | otherwise = Map.insert fnLabel fullBody fns
            in  go True hc refs nextFns (blanks <> acc) afterFn
        | atBlockStart
        , Just (refKey, mSafeUrl, mTitle) <- parseReferenceLinkDef l =
            let nextRefs :: Map Text (SafeUrl, Maybe Text)
                nextRefs = case mSafeUrl of
                    Just safeUrl
                        | not (Map.member refKey refs) && Map.size refs < maxRefDefs ->
                            Map.insert refKey (safeUrl, mTitle) refs
                    _ -> refs
            in  go True hc nextRefs fns ("" : acc) ls
        | otherwise =
            let nextBlockStart :: Bool
                nextBlockStart =
                    isThematicBreak l
                        || isJust (parseAtxHeading l)
                        || isTocMarkerLine l
            in  go nextBlockStart hc refs fns (l : acc) ls

    parseFootnoteDefHeader :: Text -> Maybe (Text, Text)
    parseFootnoteDefHeader line =
        let trimmedLeft :: Text
            trimmedLeft = stripUpTo3Spaces line
        in  case Txt.stripPrefix "[^" trimmedLeft of
                Nothing -> Nothing
                Just afterOpen ->
                    let (labelRaw, rest) = Txt.breakOn "]:" afterOpen
                    in  if isValidFootnoteLabel labelRaw && not (Txt.null rest)
                            then Just (labelRaw, Txt.stripStart (Txt.drop 2 rest))
                            else Nothing

    collectFootnoteContLines :: [Text] -> ([Text], Int, [Text])
    collectFootnoteContLines = goCont [] (0 :: Int)
      where
        goCont :: [Text] -> Int -> [Text] -> ([Text], Int, [Text])
        goCont acc !n [] = (reverse acc, n, [])
        goCont acc !n (cl : cls)
            | Txt.null (Txt.strip cl) =
                let (blanks, afterBlanks) = span (Txt.null . Txt.strip) cls
                in  case afterBlanks of
                        (nextL : _)
                            | isIndentedFootnoteLine nextL ->
                                let bCount :: Int
                                    bCount = 1 + length blanks
                                    nextN :: Int
                                    nextN = n + bCount
                                in  nextN `seq` goCont ("" : acc) nextN afterBlanks
                        _ -> (reverse acc, n, cl : cls)
            | isIndentedFootnoteLine cl =
                let dedented :: Text
                    dedented = stripFootnoteIndent cl
                    nextN :: Int
                    nextN = n + 1
                in  nextN `seq` goCont (dedented : acc) nextN cls
            | otherwise = (reverse acc, n, cl : cls)

        isIndentedFootnoteLine :: Text -> Bool
        isIndentedFootnoteLine t =
            let (ind, _) = measureIndent t
            in  ind >= 2 && not (Txt.null (Txt.strip t))

        stripFootnoteIndent :: Text -> Text
        stripFootnoteIndent t
            | Just r <- Txt.stripPrefix "\t" t   = r
            | Just r <- Txt.stripPrefix "    " t = r
            | Just r <- Txt.stripPrefix "   " t  = r
            | Just r <- Txt.stripPrefix "  " t   = r
            | otherwise                          = Txt.stripStart t

    consumeHtmlCommentRawCount :: Text -> [Text] -> Maybe (Int, Bool, [Text])
    consumeHtmlCommentRawCount line rest
        | not (startsHtmlComment line) = Nothing
        | otherwise =
            let afterOpen :: Text
                afterOpen = Txt.drop 4 (Txt.stripStart line)
                (_, closeAndAfter) = Txt.breakOn "-->" afterOpen
            in  if not (Txt.null closeAndAfter)
                    then Just (1, Txt.null (Txt.strip (Txt.drop 3 closeAndAfter)), rest)
                    else findEnd (1 :: Int) rest
      where
        findEnd :: Int -> [Text] -> Maybe (Int, Bool, [Text])
        findEnd _ [] = Nothing
        findEnd !n (cl : cls) =
            let (_, closeAndAfter) = Txt.breakOn "-->" cl
            in  if not (Txt.null closeAndAfter)
                    then Just (n + 1, Txt.null (Txt.strip (Txt.drop 3 closeAndAfter)), cls)
                    else findEnd (n + 1) cls

    parseReferenceLinkDef :: Text -> Maybe (Text, Maybe SafeUrl, Maybe Text)
    parseReferenceLinkDef line =
        let trimmedLeft :: Text
            trimmedLeft = stripUpTo3Spaces line
        in  case Txt.stripPrefix "[" trimmedLeft of
                Nothing -> Nothing
                Just afterOpen
                    | Txt.isPrefixOf "^" afterOpen -> Nothing
                    | otherwise -> do
                        (labelRaw, afterClose) <- splitBalanced '[' ']' afterOpen
                        let normKey :: Text
                            normKey = normalizeRefLabel labelRaw
                        if Txt.null normKey
                            then Nothing
                            else do
                                afterColon <- Txt.stripPrefix ":" afterClose
                                (destRaw, mTitle) <- extractLinkDestAndTitle afterColon
                                Just (normKey, mkSafeUrl destRaw, mTitle)

-- | 単独行の動的目次マーカー (@[TOC]@ または @[[_TOC_]]@) かを大文字小文字非依存で判定する。
isTocMarkerLine :: Text -> Bool
isTocMarkerLine line =
    let upper :: Text
        upper = Txt.toUpper (Txt.strip line)
    in  upper == "[TOC]" || upper == "[[_TOC_]]"

-- | コールアウト見出し行 (@[!NOTE]@ / @[!TIP]@ / @[!IMPORTANT]@ / @[!WARNING]@ / @[!CAUTION]@) を解釈する。
parseCalloutHeader :: Text -> Maybe (CalloutKind, Text)
parseCalloutHeader raw =
    let trimmed :: Text
        trimmed = Txt.strip raw
    in  case Txt.stripPrefix "[!" trimmed of
            Nothing -> Nothing
            Just afterBang ->
                let (kindRaw, rest) = Txt.break (== ']') afterBang
                in  case Txt.stripPrefix "]" rest of
                        Nothing -> Nothing
                        Just afterClose -> do
                            (kind, defaultLabel) <- case Txt.toUpper kindRaw of
                                "NOTE"      -> Just (CalloutNote, "NOTE")
                                "TIP"       -> Just (CalloutTip, "TIP")
                                "IMPORTANT" -> Just (CalloutImportant, "IMPORTANT")
                                "WARNING"   -> Just (CalloutWarning, "WARNING")
                                "CAUTION"   -> Just (CalloutCaution, "CAUTION")
                                _           -> Nothing
                            let customTitle :: Text
                                customTitle = Txt.strip afterClose
                                finalTitle :: Text
                                finalTitle = if Txt.null customTitle then defaultLabel else customTitle
                            Just (kind, finalTitle)

-- | 文書全体で参照された脚注参照 ('InlineFootnoteRef') へ出現順の 1 始まり連番を割り当て、
-- 参照された脚注定義が存在すれば文書末尾へ 'MdFootnotes' ブロックを追加する。
resolveFootnotes ::
       Map Text (SafeUrl, Maybe Text)
    -> Map Text [Text]
    -> Int
    -> [LocatedMarkdownBlock]
    -> [LocatedMarkdownBlock]
resolveFootnotes refMap fnDefMap lastLineNo blocks =
    let (rewritten, (_, revOrder)) = rewriteLocated blocks (Map.empty, [])
        orderedLabels :: [(Int, Text)]
        orderedLabels = reverse revOrder
        fnParseEnv :: InlineParseEnv
        fnParseEnv = InlineParseEnv
            { refLinks     = refMap
            , footnoteKeys = Set.empty
            }
        fnItems :: [FootnoteItem]
        fnItems =
            [ FootnoteItem
                { fnIndex   = idx
                , fnLabel   = lbl
                , fnContent = clearTaskSourceLines (map (.block) (parseBlocksLocatedWithEnv fnParseEnv 0 (fromMaybe [] (Map.lookup lbl fnDefMap))))
                }
            | (idx, lbl) <- orderedLabels
            ]
    in  if null fnItems
            then rewritten
            else rewritten <> [LocatedMarkdownBlock lastLineNo lastLineNo (MdFootnotes fnItems)]
  where
    clearTaskSourceLines :: [MarkdownBlock] -> [MarkdownBlock]
    clearTaskSourceLines = map clearBlock
      where
        clearBlock :: MarkdownBlock -> MarkdownBlock
        clearBlock (MdBlockQuote inner)       = MdBlockQuote (clearTaskSourceLines inner)
        clearBlock (MdCallout kind ttl inner) = MdCallout kind ttl (clearTaskSourceLines inner)
        clearBlock (MdUnorderedList items)    = MdUnorderedList (map clearItem items)
        clearBlock (MdOrderedList n items)    = MdOrderedList n (map clearItem items)
        clearBlock (MdFootnotes fns)          = MdFootnotes (map (\ fn -> fn { fnContent = clearTaskSourceLines fn.fnContent }) fns)
        clearBlock other                      = other

        clearItem :: ListItem -> ListItem
        clearItem it = it
            { taskSourceLine = Nothing
            , children       = clearTaskSourceLines it.children
            }

    allocIndex :: Text -> (Map Text (Int, Int), [(Int, Text)]) -> ((Int, Int), (Map Text (Int, Int), [(Int, Text)]))
    allocIndex lbl (assigned, revOrder) =
        case Map.lookup lbl assigned of
            Just (existingIdx, prevOcc) ->
                let nextOcc :: Int
                    nextOcc = prevOcc + 1
                in  ((existingIdx, nextOcc), (Map.insert lbl (existingIdx, nextOcc) assigned, revOrder))
            Nothing ->
                let nextIdx :: Int
                    nextIdx = Map.size assigned + 1
                in  ((nextIdx, 1), (Map.insert lbl (nextIdx, 1) assigned, (nextIdx, lbl) : revOrder))

    rewriteLocated :: [LocatedMarkdownBlock] -> (Map Text (Int, Int), [(Int, Text)]) -> ([LocatedMarkdownBlock], (Map Text (Int, Int), [(Int, Text)]))
    rewriteLocated [] st = ([], st)
    rewriteLocated (lb : rest) st =
        let (b1, st1)   = rewriteBlock lb.block st
            (more, st2) = rewriteLocated rest st1
        in  (lb { block = b1 } : more, st2)

    rewriteBlocks :: [MarkdownBlock] -> (Map Text (Int, Int), [(Int, Text)]) -> ([MarkdownBlock], (Map Text (Int, Int), [(Int, Text)]))
    rewriteBlocks [] st = ([], st)
    rewriteBlocks (b : bs) st =
        let (b1, st1)   = rewriteBlock b st
            (more, st2) = rewriteBlocks bs st1
        in  (b1 : more, st2)

    rewriteBlock :: MarkdownBlock -> (Map Text (Int, Int), [(Int, Text)]) -> (MarkdownBlock, (Map Text (Int, Int), [(Int, Text)]))
    rewriteBlock b st = case b of
        MdHeading lvl xs ->
            let (xs1, st1) = rewriteInlines xs st
            in  (MdHeading lvl xs1, st1)
        MdParagraph xs ->
            let (xs1, st1) = rewriteInlines xs st
            in  (MdParagraph xs1, st1)
        MdBlockQuote inner ->
            let (inner1, st1) = rewriteBlocks inner st
            in  (MdBlockQuote inner1, st1)
        MdCallout kind ttl inner ->
            let (inner1, st1) = rewriteBlocks inner st
            in  (MdCallout kind ttl inner1, st1)
        MdUnorderedList items ->
            let (items1, st1) = rewriteItems items st
            in  (MdUnorderedList items1, st1)
        MdOrderedList n items ->
            let (items1, st1) = rewriteItems items st
            in  (MdOrderedList n items1, st1)
        MdTable aligns headers rows ->
            let (headers1, st1) = rewriteCells headers st
                (rows1, st2)    = rewriteRows rows st1
            in  (MdTable aligns headers1 rows1, st2)
        other -> (other, st)

    rewriteItems :: [ListItem] -> (Map Text (Int, Int), [(Int, Text)]) -> ([ListItem], (Map Text (Int, Int), [(Int, Text)]))
    rewriteItems [] st = ([], st)
    rewriteItems (it : rest) st =
        let (c1, st1)   = rewriteInlines it.content st
            (ch1, st2)  = rewriteBlocks it.children st1
            (more, st3) = rewriteItems rest st2
        in  (it { content = c1, children = ch1 } : more, st3)

    rewriteCells :: [[MarkdownInline]] -> (Map Text (Int, Int), [(Int, Text)]) -> ([[MarkdownInline]], (Map Text (Int, Int), [(Int, Text)]))
    rewriteCells [] st = ([], st)
    rewriteCells (c : cs) st =
        let (c1, st1)   = rewriteInlines c st
            (more, st2) = rewriteCells cs st1
        in  (c1 : more, st2)

    rewriteRows :: [[[MarkdownInline]]] -> (Map Text (Int, Int), [(Int, Text)]) -> ([[[MarkdownInline]]], (Map Text (Int, Int), [(Int, Text)]))
    rewriteRows [] st = ([], st)
    rewriteRows (r : rs) st =
        let (r1, st1)   = rewriteCells r st
            (more, st2) = rewriteRows rs st1
        in  (r1 : more, st2)

    rewriteInlines :: [MarkdownInline] -> (Map Text (Int, Int), [(Int, Text)]) -> ([MarkdownInline], (Map Text (Int, Int), [(Int, Text)]))
    rewriteInlines [] st = ([], st)
    rewriteInlines (inl : rest) st =
        let (inl1, st1) = case inl of
                InlineFootnoteRef lbl _ _ ->
                    let ((idx, occ), st') = allocIndex lbl st
                    in  (InlineFootnoteRef lbl idx occ, st')
                InlineEmph xs ->
                    let (xs1, st') = rewriteInlines xs st
                    in  (InlineEmph xs1, st')
                InlineStrong xs ->
                    let (xs1, st') = rewriteInlines xs st
                    in  (InlineStrong xs1, st')
                InlineStrike xs ->
                    let (xs1, st') = rewriteInlines xs st
                    in  (InlineStrike xs1, st')
                InlineLink u t xs ->
                    let (xs1, st') = rewriteInlines xs st
                    in  (InlineLink u t xs1, st')
                other -> (other, st)
            (more, st2) = rewriteInlines rest st1
        in  (inl1 : more, st2)

parseBlocksLocatedWithEnv :: InlineParseEnv -> Int -> [Text] -> [LocatedMarkdownBlock]
parseBlocksLocatedWithEnv pEnv startLn rawLines =
    parseBlocksLocatedWithClose pEnv (any (Txt.isInfixOf "-->") rawLines) startLn rawLines

-- | 残余行に HTML コメント閉鎖マーカー (@-->@) が存在し得るか (@hasClose@) と現在ソース行番号 (@lineNo@) を
-- 引き継ぎながらソース行範囲付きブロック AST を構築する。
-- 未閉鎖 @<!--@ に遭遇して末尾まで @-->@ が無いことが確定した時点で @hasClose = False@ へ落とすことで、
-- 大量の未閉鎖 @<!--@ 行でも O(L^2) 劣化を防ぎ O(L) を保つ。
parseBlocksLocatedWithClose :: InlineParseEnv -> Bool -> Int -> [Text] -> [LocatedMarkdownBlock]
parseBlocksLocatedWithClose _ _ _ [] = []
parseBlocksLocatedWithClose pEnv hasClose lineNo (line : rest)
    | Txt.null (Txt.strip line) =
        let nextLn :: Int
            nextLn = lineNo + 1
        in  nextLn `seq` parseBlocksLocatedWithClose pEnv hasClose nextLn rest
    | hasClose && startsHtmlComment line =
        case consumeHtmlCommentBlockCount True line rest of
            Just (consumed, afterComment) ->
                let nextLn :: Int
                    nextLn = lineNo + consumed
                in  nextLn `seq` parseBlocksLocatedWithClose pEnv True nextLn afterComment
            Nothing ->
                let (paraLines, afterPara, _) = collectParagraphLines False (line : rest)
                    consumed :: Int
                    consumed = length paraLines
                    endLn :: Int
                    endLn = lineNo + max 0 (consumed - 1)
                    nextLn :: Int
                    nextLn = lineNo + consumed
                    locBlock :: LocatedMarkdownBlock
                    locBlock = LocatedMarkdownBlock lineNo endLn (MdParagraph (parseParagraphInlinesWithEnv pEnv paraLines))
                in  nextLn `seq` (locBlock : parseBlocksLocatedWithClose pEnv False nextLn afterPara)
    | Just (fenceChar, fenceLen, mLang) <- parseFenceOpen line =
        let (codeLines, bodyPlusClose, afterFence) = collectFencedCodeCount fenceChar fenceLen rest
            endLn :: Int
            endLn = lineNo + bodyPlusClose
            nextLn :: Int
            nextLn = endLn + 1
            locBlock :: LocatedMarkdownBlock
            locBlock = LocatedMarkdownBlock lineNo endLn (MdCodeBlock mLang (Txt.intercalate "\n" codeLines))
        in  nextLn `seq` (locBlock : parseBlocksLocatedWithClose pEnv hasClose nextLn afterFence)
    | isTocMarkerLine line =
        let nextLn :: Int
            nextLn = lineNo + 1
            locBlock :: LocatedMarkdownBlock
            locBlock = LocatedMarkdownBlock lineNo lineNo MdToc
        in  nextLn `seq` (locBlock : parseBlocksLocatedWithClose pEnv hasClose nextLn rest)
    | isThematicBreak line =
        let nextLn :: Int
            nextLn = lineNo + 1
            locBlock :: LocatedMarkdownBlock
            locBlock = LocatedMarkdownBlock lineNo lineNo MdThematicBreak
        in  nextLn `seq` (locBlock : parseBlocksLocatedWithClose pEnv hasClose nextLn rest)
    | Just (level, headingBody) <- parseAtxHeading line =
        let nextLn :: Int
            nextLn = lineNo + 1
            locBlock :: LocatedMarkdownBlock
            locBlock = LocatedMarkdownBlock lineNo lineNo (MdHeading level (parseInlinesWithEnv pEnv True headingBody))
        in  nextLn `seq` (locBlock : parseBlocksLocatedWithClose pEnv hasClose nextLn rest)
    | isBlockQuoteLine line =
        let (quoteLines, afterQuote) = span isBlockQuoteLine (line : rest)
            qLen :: Int
            qLen = length quoteLines
            endLn :: Int
            endLn = lineNo + max 0 (qLen - 1)
            nextLn :: Int
            nextLn = lineNo + qLen
            stripped :: [Text]
            stripped = map stripQuotePrefix quoteLines
            quoteBlock :: MarkdownBlock
            quoteBlock = case stripped of
                (firstQ : restQ)
                    | Just (cKind, cTitle) <- parseCalloutHeader firstQ ->
                        MdCallout cKind cTitle (map (.block) (parseBlocksLocatedWithEnv pEnv (lineNo + 1) restQ))
                _ ->
                    MdBlockQuote (map (.block) (parseBlocksLocatedWithEnv pEnv lineNo stripped))
            locBlock :: LocatedMarkdownBlock
            locBlock = LocatedMarkdownBlock lineNo endLn quoteBlock
        in  nextLn `seq` (locBlock : parseBlocksLocatedWithClose pEnv hasClose nextLn afterQuote)
    | Just (headers, aligns, afterHeader) <- parseTableStartWithEnv pEnv line rest =
        let (rowLines, afterTable) = span isTableRowLine afterHeader
            colCount :: Int
            colCount = length headers
            consumed :: Int
            consumed = 2 + length rowLines
            endLn :: Int
            endLn = lineNo + consumed - 1
            nextLn :: Int
            nextLn = lineNo + consumed
            parsedRows :: [[[MarkdownInline]]]
            parsedRows = map (parseTableCellsWithEnv pEnv colCount) rowLines
            locBlock :: LocatedMarkdownBlock
            locBlock = LocatedMarkdownBlock lineNo endLn (MdTable aligns headers parsedRows)
        in  nextLn `seq` (locBlock : parseBlocksLocatedWithClose pEnv hasClose nextLn afterTable)
    | Just firstListLine <- parseTopLevelListLine pEnv lineNo line =
        let (listBlock, consumed, afterList, nextHc) = parseListBlock pEnv hasClose 0 lineNo firstListLine rest
            endLn :: Int
            endLn = lineNo + max 0 (consumed - 1)
            nextLn :: Int
            nextLn = lineNo + consumed
            locBlock :: LocatedMarkdownBlock
            locBlock = LocatedMarkdownBlock lineNo endLn listBlock
        in  nextLn `seq` (locBlock : parseBlocksLocatedWithClose pEnv nextHc nextLn afterList)
    | otherwise =
        let (paraLines, afterPara, nextHc) = collectParagraphLines hasClose (line : rest)
            consumed :: Int
            consumed = length paraLines
            endLn :: Int
            endLn = lineNo + max 0 (consumed - 1)
            nextLn :: Int
            nextLn = lineNo + consumed
            locBlock :: LocatedMarkdownBlock
            locBlock = LocatedMarkdownBlock lineNo endLn (MdParagraph (parseParagraphInlinesWithEnv pEnv paraLines))
        in  nextLn `seq` (locBlock : parseBlocksLocatedWithClose pEnv nextHc nextLn afterPara)

-- | CommonMark フェンスコードブロック開始行を解釈し @(フェンス文字, 長さ, 言語名ヒント)@ を返す。
parseFenceOpen :: Text -> Maybe (Char, Int, Maybe Text)
parseFenceOpen = parseCommonMarkFenceOpen

collectFencedCodeCount :: Char -> Int -> [Text] -> ([Text], Int, [Text])
collectFencedCodeCount fenceChar fenceLen = go [] (0 :: Int)
  where
    go :: [Text] -> Int -> [Text] -> ([Text], Int, [Text])
    go acc n [] = (reverse acc, n, [])
    go acc n (l : ls)
        | isFenceClose fenceChar fenceLen l = (reverse acc, n + 1, ls)
        | otherwise =
            let nextN :: Int
                nextN = n + 1
            in  nextN `seq` go (l : acc) nextN ls

-- | 指定したフェンス文字と長さに対応する閉じフェンス行かを判定する。
isFenceClose :: Char -> Int -> Text -> Bool
isFenceClose = isCommonMarkFenceClose

-- | ATX 形式見出し行 (@# ...@ 〜 @###### ...@) を解釈し @(レベル, 本文)@ を返す。
parseAtxHeading :: Text -> Maybe (Int, Text)
parseAtxHeading line =
    let trimmedLeft :: Text
        trimmedLeft = stripUpTo3Spaces line

        (hashes, afterHashes) = Txt.span (== '#') trimmedLeft

        level :: Int
        level = Txt.length hashes
    in  if level >= 1 && level <= 6
            then case Txt.uncons afterHashes of
                Nothing -> Just (level, "")
                Just (ch, _)
                    | ch == ' ' || ch == '\t' ->
                        Just (level, stripClosingHashes (Txt.strip afterHashes))
                    | otherwise ->
                        Nothing
            else Nothing
  where
    stripClosingHashes :: Text -> Text
    stripClosingHashes txt =
        let withoutTrailingHashes :: Text
            withoutTrailingHashes = Txt.dropWhileEnd (== '#') txt
        in  if Txt.null withoutTrailingHashes
                then ""
                else if Txt.length withoutTrailingHashes < Txt.length txt
                    && maybe False (Char.isSpace . snd) (Txt.unsnoc withoutTrailingHashes)
                    then Txt.stripEnd withoutTrailingHashes
                    else txt

-- | 行頭（最大 3 スペースインデント許容）が引用記号 @>@ で始まるかを判定する。
isBlockQuoteLine :: Text -> Bool
isBlockQuoteLine line =
    Txt.isPrefixOf ">" (stripUpTo3Spaces line)

-- | 引用行の先頭 @>@ と直後の任意 1 スペースを除去する。
stripQuotePrefix :: Text -> Text
stripQuotePrefix line =
    let afterAngle :: Text
        afterAngle = Txt.drop 1 (stripUpTo3Spaces line)
    in  case Txt.uncons afterAngle of
            Just (' ', rest) -> rest
            _                -> afterAngle

-- | GFM テーブルのヘッダ行＋区切り行の組を検証し、インラインをパースせずボディ先頭行以降を返す。
skipTableStart :: Text -> [Text] -> Maybe [Text]
skipTableStart _ [] = Nothing
skipTableStart headerLine (sepLine : rest)
    | not (hasUnescapedTablePipe headerLine) = Nothing
    | otherwise = do
        aligns <- parseTableSeparator sepLine
        let headerCellsRaw :: [Text]
            headerCellsRaw = splitTableRow headerLine
        if length headerCellsRaw == length aligns && not (null aligns)
            then Just rest
            else Nothing

parseTableStartWithEnv :: InlineParseEnv -> Text -> [Text] -> Maybe ([[MarkdownInline]], [TableAlign], [Text])
parseTableStartWithEnv _ _ [] = Nothing
parseTableStartWithEnv pEnv headerLine (sepLine : rest)
    | not (hasUnescapedTablePipe headerLine) = Nothing
    | otherwise = do
        aligns <- parseTableSeparator sepLine
        let headerCellsRaw :: [Text]
            headerCellsRaw = splitTableRow headerLine
        if length headerCellsRaw == length aligns && not (null aligns)
            then Just (map (parseInlinesWithEnv pEnv True) headerCellsRaw, aligns, rest)
            else Nothing

parseTableSeparator :: Text -> Maybe [TableAlign]
parseTableSeparator line
    | not (Txt.any (== '|') line) = Nothing
    | otherwise =
        let cells :: [Text]
            cells = splitTableRow line
        in  if null cells
                then Nothing
                else traverse parseAlignCell cells
  where
    parseAlignCell :: Text -> Maybe TableAlign
    parseAlignCell rawCell =
        let cell :: Text
            cell = Txt.strip rawCell

            leftColon :: Bool
            leftColon = Txt.isPrefixOf ":" cell

            rightColon :: Bool
            rightColon = Txt.isSuffixOf ":" cell

            inner :: Text
            inner =
                let afterLeft :: Text
                    afterLeft = if leftColon then Txt.drop 1 cell else cell
                in  if rightColon then Txt.dropEnd 1 afterLeft else afterLeft
        in  if not (Txt.null inner) && Txt.all (== '-') inner
                then Just $ case (leftColon, rightColon) of
                    (True,  True)  -> AlignCenter
                    (True,  False) -> AlignLeft
                    (False, True)  -> AlignRight
                    (False, False) -> AlignDefault
                else Nothing

-- | GFM テーブルのデータ行として継続可能な行かを判定する。
isTableRowLine :: Text -> Bool
isTableRowLine line =
    let trimmed :: Text
        trimmed = Txt.strip line
    in  not (Txt.null trimmed)
            && hasUnescapedTablePipe trimmed
            && not (isThematicBreak line)
            && not (isBlockQuoteLine line)

-- | コードスパンおよび有効な @{親文字|ルビ}@ の外側に未エスケープの半角 @|@ が存在するか判定する。
-- GFM テーブル直後に空行なしで @{東京|とうきょう}です@ 等が続いた場合の誤吸収を防止する。
hasUnescapedTablePipe :: Text -> Bool
hasUnescapedTablePipe = go 0
  where
    go :: Int -> Text -> Bool
    go codeTicks remaining =
        let (_, rest) = Txt.break isTableSpecial remaining
        in  case Txt.uncons rest of
                Nothing -> False
                Just ('`', _) ->
                    let (ticks, afterTicks) = Txt.span (== '`') rest
                        tLen :: Int
                        tLen = Txt.length ticks
                        nextTicks :: Int
                        nextTicks
                            | codeTicks == 0    = tLen
                            | tLen == codeTicks = 0
                            | otherwise         = codeTicks
                    in  go nextTicks afterTicks
                Just ('|', afterPipe)
                    | codeTicks == 0 -> True
                    | otherwise      -> go codeTicks afterPipe
                Just ('{', afterBrace)
                    | codeTicks == 0 ->
                        case matchBraceRubyAt rest of
                            MatchFound _ afterClose -> go codeTicks afterClose
                            _                       -> go codeTicks afterBrace
                    | otherwise ->
                        go codeTicks afterBrace
                Just ('\\', afterSlash)
                    | codeTicks > 0 -> go codeTicks afterSlash
                    | otherwise ->
                        case Txt.uncons afterSlash of
                            Nothing         -> False
                            Just (_, rest2) -> go codeTicks rest2
                Just (_, afterCh) ->
                    go codeTicks afterCh

    isTableSpecial :: Char -> Bool
    isTableSpecial c = c == '|' || c == '\\' || c == '`' || c == '{'

splitTableRow :: Text -> [Text]
splitTableRow line =
    let trimmed :: Text
        trimmed = Txt.strip line

        withoutLeading :: Text
        withoutLeading = fromMaybe trimmed (Txt.stripPrefix "|" trimmed)

        withoutTrailing :: Text
        withoutTrailing = stripUnescapedTrailingPipe withoutLeading
    in  map Txt.strip (splitUnescapedPipe withoutTrailing)
  where
    -- 末尾の @|@ が直前の奇数個バックスラッシュでエスケープ (@\|@, @\\\|@ 等) されている場合は
    -- セル末尾文字として保持し、未エスケープの閉じパイプのみを除去する。
    stripUnescapedTrailingPipe :: Text -> Text
    stripUnescapedTrailingPipe txt = case Txt.stripSuffix "|" txt of
        Nothing -> txt
        Just beforePipe ->
            let backslashCount :: Int
                backslashCount = Txt.length (Txt.takeWhileEnd (== '\\') beforePipe)
            in  if odd backslashCount then txt else beforePipe

-- | O(n) で未エスケープかつコードスパン・@{親文字|ルビ}@ 外の @|@ によりテーブル行を分割する。
-- バッククォートで囲まれたインラインコード内および有効な @{親文字|ルビ}@ 内の @|@ はセル区切りとして扱わない。
-- また、コードスパン外の @\\|@ はバックスラッシュを保持したまま 'parseInlinesWithEnv' へ渡し、
-- テーブル内でのエスケープされた @\\|親《ルビ》@ 等の誤ルビ化を防ぐ。
splitUnescapedPipe :: Text -> [Text]
splitUnescapedPipe = go 0 []
  where
    go :: Int -> [Text] -> Text -> [Text]
    go codeTicks chunks remaining =
        let (plain, rest) = Txt.break isSpecial remaining
            chunks1 :: [Text]
            chunks1 = if Txt.null plain then chunks else plain : chunks
        in  case Txt.uncons rest of
                Nothing ->
                    [Txt.concat (reverse chunks1)]
                Just ('`', _) ->
                    let (ticks, afterTicks) = Txt.span (== '`') rest
                        tLen :: Int
                        tLen = Txt.length ticks

                        nextTicks :: Int
                        nextTicks
                            | codeTicks == 0    = tLen
                            | tLen == codeTicks = 0
                            | otherwise         = codeTicks
                    in  go nextTicks (ticks : chunks1) afterTicks
                Just ('{', afterBrace)
                    | codeTicks == 0 ->
                        case matchBraceRubyAt rest of
                            MatchFound (base, reading) afterClose ->
                                let rawRuby :: Text
                                    rawRuby = "{" <> base <> "|" <> reading <> "}"
                                in  go codeTicks (rawRuby : chunks1) afterClose
                            _ ->
                                go codeTicks ("{" : chunks1) afterBrace
                    | otherwise ->
                        go codeTicks ("{" : chunks1) afterBrace
                Just ('|', afterPipe)
                    | codeTicks == 0 ->
                        Txt.concat (reverse chunks1) : go 0 [] afterPipe
                    | otherwise ->
                        go codeTicks ("|" : chunks1) afterPipe
                Just ('\\', afterSlash)
                    | codeTicks > 0 ->
                        go codeTicks ("\\" : chunks1) afterSlash
                    | otherwise ->
                        case Txt.uncons afterSlash of
                            Nothing ->
                                [Txt.concat (reverse ("\\" : chunks1))]
                            Just (other, afterEsc) ->
                                go codeTicks (Txt.pack ['\\', other] : chunks1) afterEsc
                Just (ch, afterCh) ->
                    go codeTicks (Txt.singleton ch : chunks1) afterCh

    isSpecial :: Char -> Bool
    isSpecial c = c == '|' || c == '\\' || c == '`' || c == '{'

parseTableCellsWithEnv :: InlineParseEnv -> Int -> Text -> [[MarkdownInline]]
parseTableCellsWithEnv pEnv colCount line =
    let rawCells :: [Text]
        rawCells = splitTableRow line

        padded :: [Text]
        padded = take colCount (rawCells <> repeat "")
    in  map (parseInlinesWithEnv pEnv True) padded

-- | リスト種別（箇条書き / 開始番号付き番号リスト）。
data ListKind
    = ListUnordered
      -- ^ 箇条書きリスト (@-@ / @*@ / @+@)
    | ListOrdered !Int
      -- ^ 番号付きリスト（開始番号）
    deriving (Eq)

data ParsedListLine = ParsedListLine
    { indentWidth :: !Int
    , kind        :: !ListKind
    , item        :: !ListItem
    }

-- | 極端な深さのネスト入力による DOM 肥大化を防ぐため、リストのネスト上限を設ける。
maxListNestDepth :: Int
maxListNestDepth = 32

-- | リスト項目行のインデント幅と種別のみを軽量抽出する。
parseListLineHeader :: Text -> Maybe (Int, ListKind)
parseListLineHeader line
    | isThematicBreak line = Nothing
    | otherwise =
        let (indent, rest) = measureIndent line
        in  case parseUnorderedMarker rest of
                Just _ -> Just (indent, ListUnordered)
                Nothing ->
                    case parseOrderedMarker rest of
                        Just (num, _) -> Just (indent, ListOrdered num)
                        Nothing       -> Nothing

-- | インデント幅 3 以下のトップレベルリスト項目ヘッダかを判定する。
parseTopLevelListHeader :: Text -> Maybe (Int, ListKind)
parseTopLevelListHeader line = case parseListLineHeader line of
    Just pair@(ind, _) | ind <= 3 -> Just pair
    _                             -> Nothing

parseTopLevelListLine :: InlineParseEnv -> Int -> Text -> Maybe ParsedListLine
parseTopLevelListLine pEnv lineNo line = case parseListLine pEnv lineNo line of
    Just parsed | parsed.indentWidth <= 3 -> Just parsed
    _                                     -> Nothing

parseListLine :: InlineParseEnv -> Int -> Text -> Maybe ParsedListLine
parseListLine pEnv lineNo line
    | isThematicBreak line = Nothing
    | otherwise =
        let (indent, rest) = measureIndent line
        in  case parseUnorderedMarker rest of
                Just itemBody ->
                    Just ParsedListLine
                        { indentWidth = indent
                        , kind        = ListUnordered
                        , item        = buildListItem pEnv lineNo itemBody
                        }
                Nothing ->
                    case parseOrderedMarker rest of
                        Just (num, itemBody) ->
                            Just ParsedListLine
                                { indentWidth = indent
                                , kind        = ListOrdered num
                                , item        = buildListItem pEnv lineNo itemBody
                                }
                        Nothing ->
                            Nothing

parseUnorderedMarker :: Text -> Maybe Text
parseUnorderedMarker trimmedLeft = case Txt.uncons trimmedLeft of
    Just (marker, afterMarker)
        | marker == '-' || marker == '*' || marker == '+' ->
            case Txt.uncons afterMarker of
                Just (sp, body)
                    | sp == ' ' || sp == '\t' -> Just (Txt.stripStart body)
                _ -> Nothing
    _ -> Nothing

parseOrderedMarker :: Text -> Maybe (Int, Text)
parseOrderedMarker trimmedLeft =
    let (digits, afterDigits) = Txt.span Char.isDigit trimmedLeft
    in  if Txt.null digits || Txt.length digits > 9
            then Nothing
            else case Txt.uncons afterDigits of
                Just (punct, afterPunct)
                    | punct == '.' || punct == ')' ->
                        case Txt.uncons afterPunct of
                            Just (sp, body)
                                | sp == ' ' || sp == '\t' ->
                                    let num :: Int
                                        num = foldl' (\ acc ch -> acc * 10 + Char.digitToInt ch) 0 (Txt.unpack digits)
                                    in  Just (num, Txt.stripStart body)
                            _ -> Nothing
                _ -> Nothing

parseListBlock :: InlineParseEnv -> Bool -> Int -> Int -> ParsedListLine -> [Text] -> (MarkdownBlock, Int, [Text], Bool)
parseListBlock pEnv hasClose depth startLineNo firstLine rest =
    let (contLines, afterCont, hc1) = collectListContinuationLines hasClose firstLine.indentWidth rest
        firstContent :: [MarkdownInline]
        firstContent = appendListContinuations pEnv firstLine.item.content contLines
        childStartLn :: Int
        childStartLn = startLineNo + 1 + length contLines
        (firstChildren, firstChildConsumed, afterFirstChildren, hc2) =
            collectChildLists pEnv hc1 depth firstLine.indentWidth childStartLn afterCont
        firstItem :: ListItem
        firstItem = ListItem
            { taskChecked    = firstLine.item.taskChecked
            , taskSourceLine = firstLine.item.taskSourceLine
            , content        = firstContent
            , children       = firstChildren
            }
        moreStartLn :: Int
        moreStartLn = childStartLn + firstChildConsumed
        (moreItems, moreConsumed, afterList, hc3) =
            collectListItems pEnv hc2 depth firstLine.indentWidth firstLine.kind moreStartLn afterFirstChildren
        totalConsumed :: Int
        totalConsumed = 1 + length contLines + firstChildConsumed + moreConsumed
        listBlock :: MarkdownBlock
        listBlock = case firstLine.kind of
            ListUnordered       -> MdUnorderedList (firstItem : moreItems)
            ListOrdered startNo -> MdOrderedList startNo (firstItem : moreItems)
    in  totalConsumed `seq` (listBlock, totalConsumed, afterList, hc3)

collectListItems :: InlineParseEnv -> Bool -> Int -> Int -> ListKind -> Int -> [Text] -> ([ListItem], Int, [Text], Bool)
collectListItems pEnv initHasClose depth baseIndent targetKind initLineNo = go initHasClose (0 :: Int) initLineNo []
  where
    go :: Bool -> Int -> Int -> [ListItem] -> [Text] -> ([ListItem], Int, [Text], Bool)
    go hc consumed _ acc [] = (reverse acc, consumed, [], hc)
    go hc consumed curLn acc (l : ls)
        | Txt.null (Txt.strip l) =
            let (blanks, afterBlanks) = span (Txt.null . Txt.strip) ls
                skipped :: Int
                skipped = 1 + length blanks
                nextLn :: Int
                nextLn = curLn + skipped
            in  case afterBlanks of
                    (nextL : _) -> case parseListLine pEnv nextLn nextL of
                        Just parsed
                            | isSameListLevel depth baseIndent parsed.indentWidth
                                && isSameListKind targetKind parsed.kind ->
                                    let nextConsumed :: Int
                                        nextConsumed = consumed + skipped
                                    in  nextConsumed `seq` nextLn `seq` go hc nextConsumed nextLn acc afterBlanks
                        _ -> (reverse acc, consumed, l : ls, hc)
                    [] -> (reverse acc, consumed, l : ls, hc)
        | otherwise = case parseListLine pEnv curLn l of
            Just parsed
                | isSameListLevel depth baseIndent parsed.indentWidth
                    && isSameListKind targetKind parsed.kind ->
                        let (contLines, afterCont, hc1) = collectListContinuationLines hc parsed.indentWidth ls
                            itemContent :: [MarkdownInline]
                            itemContent = appendListContinuations pEnv parsed.item.content contLines
                            childStartLn :: Int
                            childStartLn = curLn + 1 + length contLines
                            (itemChildren, childConsumed, afterChildren, hc2) =
                                collectChildLists pEnv hc1 depth baseIndent childStartLn afterCont
                            completedItem :: ListItem
                            completedItem = ListItem
                                { taskChecked    = parsed.item.taskChecked
                                , taskSourceLine = parsed.item.taskSourceLine
                                , content        = itemContent
                                , children       = itemChildren
                                }
                            stepConsumed :: Int
                            stepConsumed = 1 + length contLines + childConsumed
                            nextConsumed :: Int
                            nextConsumed = consumed + stepConsumed
                            nextLn :: Int
                            nextLn = curLn + stepConsumed
                        in  nextConsumed `seq` nextLn `seq` go hc2 nextConsumed nextLn (completedItem : acc) afterChildren
            _ ->
                (reverse acc, consumed, l : ls, hc)

-- | リスト項目の直後に続くインデントされた継続行（新ブロック開始でない行）を収集する。
collectListContinuationLines :: Bool -> Int -> [Text] -> ([Text], [Text], Bool)
collectListContinuationLines initHasClose itemIndent = go initHasClose []
  where
    go :: Bool -> [Text] -> [Text] -> ([Text], [Text], Bool)
    go hc acc [] = (reverse acc, [], hc)
    go hc acc (l : ls)
        | hc && startsHtmlComment l =
            case consumeHtmlCommentBlock True l ls of
                Just _  -> (reverse acc, l : ls, True)
                Nothing ->
                    if isListContinuationLine False itemIndent l ls
                        then go False (l : acc) ls
                        else (reverse acc, l : ls, False)
        | isListContinuationLine hc itemIndent l ls = go hc (l : acc) ls
        | otherwise                                 = (reverse acc, l : ls, hc)

    isListContinuationLine :: Bool -> Int -> Text -> [Text] -> Bool
    isListContinuationLine hc baseInd l ls =
        let (ind, stripped) = measureIndent l
        in  ind > baseInd
                && not (Txt.null (Txt.strip l))
                && isNothing (consumeHtmlCommentBlock hc l ls)
                && isNothing (parseListLineHeader l)
                && isNothing (parseFenceOpen l)
                && not (ind >= baseInd + 2 && isJust (parseFenceOpen stripped))
                && not (isThematicBreak l)
                && isNothing (parseAtxHeading l)
                && not (isBlockQuoteLine l)
                && isNothing (skipTableStart l ls)

appendListContinuations :: InlineParseEnv -> [MarkdownInline] -> [Text] -> [MarkdownInline]
appendListContinuations _ baseInlines [] = baseInlines
appendListContinuations pEnv baseInlines contLines =
    baseInlines <> [InlineSoftBreak] <> parseParagraphInlinesWithEnv pEnv contLines

-- | 親項目より 2 スペース以上深くインデントされた後続リスト・コードブロック・複数段落を
-- 子ブロックとして再帰収集する。
collectChildLists :: InlineParseEnv -> Bool -> Int -> Int -> Int -> [Text] -> ([MarkdownBlock], Int, [Text], Bool)
collectChildLists pEnv hasClose depth parentIndent initLineNo remainingLines
    | depth >= maxListNestDepth = ([], 0, remainingLines, hasClose)
    | otherwise                 = go hasClose (0 :: Int) initLineNo [] remainingLines
  where
    go :: Bool -> Int -> Int -> [MarkdownBlock] -> [Text] -> ([MarkdownBlock], Int, [Text], Bool)
    go hc consumed _ acc [] = (reverse acc, consumed, [], hc)
    go hc consumed curLn acc (l : ls)
        | Txt.null (Txt.strip l) =
            let (blanks, afterBlanks) = span (Txt.null . Txt.strip) ls
                blankCount :: Int
                blankCount = 1 + length blanks
            in  case afterBlanks of
                    (nextL : nextRest)
                        | isIndentedChildStart parentIndent nextL ->
                            let nextConsumed :: Int
                                nextConsumed = consumed + blankCount
                                nextLn :: Int
                                nextLn = curLn + blankCount
                            in  nextConsumed `seq` nextLn `seq` go hc nextConsumed nextLn acc afterBlanks
                        | otherwise ->
                            let (paraLines, afterPara, nextHc) = collectIndentedParagraphLines hc parentIndent (nextL : nextRest)
                            in  if null paraLines
                                    then (reverse acc, consumed, l : ls, nextHc)
                                    else
                                        let paraBlock :: MarkdownBlock
                                            paraBlock = MdParagraph (parseParagraphInlinesWithEnv pEnv paraLines)
                                            stepCnt :: Int
                                            stepCnt = blankCount + length paraLines
                                            nextConsumed :: Int
                                            nextConsumed = consumed + stepCnt
                                            nextLn :: Int
                                            nextLn = curLn + stepCnt
                                        in  nextConsumed `seq` nextLn `seq` go nextHc nextConsumed nextLn (paraBlock : acc) afterPara
                    _ ->
                        (reverse acc, consumed, l : ls, hc)
        | Just (fenceChar, fenceLen, mLang, strippedIndent) <- parseIndentedFenceOpen parentIndent l =
            let (codeLines, bodyPlusClose, afterFence) = collectIndentedFencedCodeCount strippedIndent fenceChar fenceLen ls
                codeBlock :: MarkdownBlock
                codeBlock = MdCodeBlock mLang (Txt.intercalate "\n" codeLines)
                stepCnt :: Int
                stepCnt = 1 + bodyPlusClose
                nextConsumed :: Int
                nextConsumed = consumed + stepCnt
                nextLn :: Int
                nextLn = curLn + stepCnt
            in  nextConsumed `seq` nextLn `seq` go hc nextConsumed nextLn (codeBlock : acc) afterFence
        | otherwise = case parseListLine pEnv curLn l of
            Just parsed
                | parsed.indentWidth >= parentIndent + 2 ->
                    let (childBlock, childConsumed, afterChild, nextHc) = parseListBlock pEnv hc (depth + 1) curLn parsed ls
                        nextConsumed :: Int
                        nextConsumed = consumed + childConsumed
                        nextLn :: Int
                        nextLn = curLn + childConsumed
                    in  nextConsumed `seq` nextLn `seq` go nextHc nextConsumed nextLn (childBlock : acc) afterChild
            _ ->
                (reverse acc, consumed, l : ls, hc)

    isIndentedChildStart :: Int -> Text -> Bool
    isIndentedChildStart pIndent cand =
        isJust (parseIndentedFenceOpen pIndent cand)
            || case parseListLineHeader cand of
                Just (ind, _) -> ind >= pIndent + 2
                Nothing       -> False

    isIndentedParagraphLine :: Bool -> Int -> Text -> [Text] -> Bool
    isIndentedParagraphLine hc pIndent cand candRest =
        let (ind, stripped) = measureIndent cand
        in  ind >= pIndent + 2
                && not (Txt.null (Txt.strip cand))
                && isNothing (parseIndentedFenceOpen pIndent cand)
                && isNothing (parseListLineHeader cand)
                && isNothing (consumeHtmlCommentBlock hc cand candRest)
                && not (isThematicBreak stripped)
                && isNothing (parseAtxHeading stripped)
                && not (isBlockQuoteLine stripped)
                && isNothing (skipTableStart stripped candRest)

    collectIndentedParagraphLines :: Bool -> Int -> [Text] -> ([Text], [Text], Bool)
    collectIndentedParagraphLines initHc pIndent = goPara initHc []
      where
        goPara :: Bool -> [Text] -> [Text] -> ([Text], [Text], Bool)
        goPara hc pAcc [] = (reverse pAcc, [], hc)
        goPara hc pAcc (pl : pls)
            | hc && startsHtmlComment pl =
                case consumeHtmlCommentBlock True pl pls of
                    Just _  -> (reverse pAcc, pl : pls, True)
                    Nothing ->
                        if isIndentedParagraphLine False pIndent pl pls
                            then goPara False (pl : pAcc) pls
                            else (reverse pAcc, pl : pls, False)
            | isIndentedParagraphLine hc pIndent pl pls = goPara hc (pl : pAcc) pls
            | otherwise                                 = (reverse pAcc, pl : pls, hc)

    parseIndentedFenceOpen :: Int -> Text -> Maybe (Char, Int, Maybe Text, Int)
    parseIndentedFenceOpen pIndent l =
        let (ind, stripped) = measureIndent l
        in  if ind >= pIndent + 2
                then case parseFenceOpen stripped of
                    Just (fc, fl, mLang) -> Just (fc, fl, mLang, ind)
                    Nothing              -> Nothing
                else Nothing

    collectIndentedFencedCodeCount :: Int -> Char -> Int -> [Text] -> ([Text], Int, [Text])
    collectIndentedFencedCodeCount baseInd fenceChar fenceLen = goCode [] (0 :: Int)
      where
        goCode :: [Text] -> Int -> [Text] -> ([Text], Int, [Text])
        goCode cAcc n [] = (reverse cAcc, n, [])
        goCode cAcc n (cl : cls) =
            let dedented :: Text
                dedented = stripIndentColumns baseInd cl
            in  if isFenceClose fenceChar fenceLen dedented
                    then (reverse cAcc, n + 1, cls)
                    else
                        let nextN :: Int
                            nextN = n + 1
                        in  nextN `seq` goCode (dedented : cAcc) nextN cls

    stripIndentColumns :: Int -> Text -> Text
    stripIndentColumns target = goStrip (0 :: Int)
      where
        goStrip :: Int -> Text -> Text
        goStrip col t
            | col >= target = t
            | otherwise = case Txt.uncons t of
                Just (' ', r)  -> goStrip (col + 1) r
                Just ('\t', r) -> goStrip (col + (4 - (col `mod` 4))) r
                _              -> t

-- | 候補リスト項目のインデント幅が現在のリスト階層に属するかを判定する。
isSameListLevel :: Int -> Int -> Int -> Bool
isSameListLevel depth baseIndent candidateIndent
    | depth >= maxListNestDepth = candidateIndent >= baseIndent
    | otherwise                 = candidateIndent >= baseIndent && candidateIndent < baseIndent + 2

-- | 2 つのリスト種別がいずれも箇条書き同士または番号付き同士かを判定する。
isSameListKind :: ListKind -> ListKind -> Bool
isSameListKind ListUnordered ListUnordered = True
isSameListKind ListOrdered{} ListOrdered{} = True
isSameListKind _             _             = False

buildListItem :: InlineParseEnv -> Int -> Text -> ListItem
buildListItem pEnv lineNo body
    | Just rest <- Txt.stripPrefix "[ ] "  body = ListItem (Just False) mSrcLine (parseInlinesWithEnv pEnv True rest) []
    | Just rest <- Txt.stripPrefix "[ ]\t" body = ListItem (Just False) mSrcLine (parseInlinesWithEnv pEnv True rest) []
    | Just rest <- Txt.stripPrefix "[x] "  body = ListItem (Just True)  mSrcLine (parseInlinesWithEnv pEnv True rest) []
    | Just rest <- Txt.stripPrefix "[x]\t" body = ListItem (Just True)  mSrcLine (parseInlinesWithEnv pEnv True rest) []
    | Just rest <- Txt.stripPrefix "[X] "  body = ListItem (Just True)  mSrcLine (parseInlinesWithEnv pEnv True rest) []
    | Just rest <- Txt.stripPrefix "[X]\t" body = ListItem (Just True)  mSrcLine (parseInlinesWithEnv pEnv True rest) []
    | body == "[ ]"                             = ListItem (Just False) mSrcLine [] []
    | body == "[x]" || body == "[X]"            = ListItem (Just True)  mSrcLine [] []
    | otherwise                                 = ListItem Nothing      Nothing  (parseInlinesWithEnv pEnv True body) []
  where
    mSrcLine :: Maybe Int
    mSrcLine = if lineNo > 0 then Just lineNo else Nothing

collectParagraphLines :: Bool -> [Text] -> ([Text], [Text], Bool)
collectParagraphLines hc [] = ([], [], hc)
collectParagraphLines initHasClose (first : rest) = go initHasClose [first] rest
  where
    go :: Bool -> [Text] -> [Text] -> ([Text], [Text], Bool)
    go hc acc [] = (reverse acc, [], hc)
    go hc acc (l : ls)
        | hc && startsHtmlComment l =
            case consumeHtmlCommentBlock True l ls of
                Just _  -> (reverse acc, l : ls, True)
                Nothing ->
                    if startsNewBlock False l ls
                        then (reverse acc, l : ls, False)
                        else go False (l : acc) ls
        | startsNewBlock hc l ls = (reverse acc, l : ls, hc)
        | otherwise              = go hc (l : acc) ls

    startsNewBlock :: Bool -> Text -> [Text] -> Bool
    startsNewBlock hc l ls =
        Txt.null (Txt.strip l)
            || isJust (consumeHtmlCommentBlock hc l ls)
            || isJust (parseFenceOpen l)
            || isThematicBreak l
            || isTocMarkerLine l
            || isJust (parseAtxHeading l)
            || isBlockQuoteLine l
            || isJust (skipTableStart l ls)
            || isJust (parseTopLevelListHeader l)

-- | @<!-- ... -->@ の単一行および複数行 HTML コメントブロックの開始を判定する。
startsHtmlComment :: Text -> Bool
startsHtmlComment line = Txt.isPrefixOf "<!--" (Txt.stripStart line)

-- | 単独行または複数行にわたる閉じた HTML コメントブロックを消費し、コメント後の残余行を返す。
-- 末尾まで @-->@ で閉じられていない未閉鎖コメントの場合はプレビュー後半の全消失を防ぐため
-- 'Nothing' を返し、通常段落として描画させる。@hasClose@ が 'False' なら O(1) で即座に 'Nothing' を返す。
consumeHtmlCommentBlock :: Bool -> Text -> [Text] -> Maybe [Text]
consumeHtmlCommentBlock hasClose line rest =
    snd <$> consumeHtmlCommentBlockCount hasClose line rest

-- | 閉じた HTML コメントブロックを消費し、@(消費行数, コメント後の残余行)@ を返す。
consumeHtmlCommentBlockCount :: Bool -> Text -> [Text] -> Maybe (Int, [Text])
consumeHtmlCommentBlockCount False _ _ = Nothing
consumeHtmlCommentBlockCount True line rest
    | not (startsHtmlComment line) = Nothing
    | otherwise =
        let afterOpen :: Text
            afterOpen = Txt.drop 4 (Txt.stripStart line)

            (_, closeAndAfter) = Txt.breakOn "-->" afterOpen
        in  if not (Txt.null closeAndAfter)
                then
                    let trailing :: Text
                        trailing = Txt.drop 3 closeAndAfter
                    in  if Txt.null (Txt.strip trailing)
                            then Just (1, rest)
                            else Just (0, trailing : rest)
                else findAfterCommentEnd (1 :: Int) rest
  where
    findAfterCommentEnd :: Int -> [Text] -> Maybe (Int, [Text])
    findAfterCommentEnd _ [] = Nothing
    findAfterCommentEnd n (l : ls) =
        let (_, closeAndAfter) = Txt.breakOn "-->" l
        in  if not (Txt.null closeAndAfter)
                then
                    let trailing :: Text
                        trailing = Txt.drop 3 closeAndAfter
                    in  if Txt.null (Txt.strip trailing)
                            then Just (n + 1, ls)
                            else Just (n, trailing : ls)
                else
                    let nextN :: Int
                        nextN = n + 1
                    in  nextN `seq` findAfterCommentEnd nextN ls

parseParagraphInlinesWithEnv :: InlineParseEnv -> [Text] -> [MarkdownInline]
parseParagraphInlinesWithEnv pEnv rawLines = case rawLines of
    []       -> []
    [single] -> parseInlinesWithEnv pEnv True (stripAsciiHorizontalStart single)
    (l : ls) ->
        let hasHardBreak :: Bool
            hasHardBreak = Txt.isSuffixOf "  " l || Txt.isSuffixOf "\\" l

            cleanedLine :: Text
            cleanedLine
                | Txt.isSuffixOf "  " l = stripAsciiHorizontalEnd l
                | Txt.isSuffixOf "\\" l = Txt.dropEnd 1 l
                | otherwise             = stripAsciiHorizontalEnd l

            breakNode :: MarkdownInline
            breakNode = if hasHardBreak then InlineHardBreak else InlineSoftBreak
        in  parseInlinesWithEnv pEnv True (stripAsciiHorizontalStart cleanedLine) <> [breakNode] <> parseParagraphInlinesWithEnv pEnv ls
  where
    stripAsciiHorizontalStart :: Text -> Text
    stripAsciiHorizontalStart = Txt.dropWhile (\ ch -> ch == ' ' || ch == '\t')

    stripAsciiHorizontalEnd :: Text -> Text
    stripAsciiHorizontalEnd = Txt.dropWhileEnd (\ ch -> ch == ' ' || ch == '\t')
