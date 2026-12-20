{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings   #-}
{-# LANGUAGE ScopedTypeVariables #-}

-- | Markdown AST のプレビュー検索集計・事前構文ハイライト・統一 Miso 'View' レンダラ。
-- 通常描画と検索ハイライト描画は @Maybe PreviewSearchSpec@ で単一実装へ統一し、
-- 属性・キー・スラグ・タスクリスト・ルビ・傍点・Wiki リンクの挙動差を構造的に排除する。
module TamaTsuzura.Client.Markdown.Render.Miso
    ( -- * プレビュー内検索・コード事前トークン化
      maxPreviewSearchMatches
    , evaluatePreviewSearch
    , firstPreviewMatchForLine
    , pretokenizeCodeBlocks
      -- * Miso プレビューレンダラ
    , renderMarkdownBlocks
    , renderMarkdownBlocksWithCodeCopy
    , renderLocatedMarkdownBlocks
    , renderLocatedMarkdownBlocksWithCodeCopy
    , renderLocatedMarkdownBlocksWithOptions
    , renderLocatedMarkdownBlocksWithSearch
    , renderLocatedMarkdownBlocksWithFullOptions
    , renderMarkdownView
    ) where

import qualified Data.Char                         as Char
import           Data.Map.Strict                   (Map)
import qualified Data.Map.Strict                   as Map
import           Data.Maybe                        (fromMaybe, isNothing)
import           Data.Set                          (Set)
import qualified Data.Set                          as Set
import           Data.Text                         (Text)
import qualified Data.Text                         as Txt
import           Miso                              (Attribute, View, text)
import qualified Miso.Event                        as ME
import qualified Miso.Html.Element                 as H
import qualified Miso.Html.Event                   as HE
import qualified Miso.Html.Property                as HP
import qualified Miso.Property                     as MP
import           Miso.String                       (ms)
import           TamaTsuzura.Client.CodeHighlight
    ( CodeTokenKind(..)
    , codeTokenClassName
    , tokenizeCodeBlock
    )
import           TamaTsuzura.Client.Markdown.Ast
    ( CodeBlockCopyConfig(..)
    , FootnoteItem(..)
    , InternalLinkConfig(..)
    , ListItem(..)
    , LocatedMarkdownBlock(..)
    , MarkdownBlock(..)
    , MarkdownInline(..)
    , MarkdownPreviewOptions(..)
    , OutlineHeading(..)
    , PreviewSearchResult(..)
    , PreviewSearchSpec(..)
    , SafeUrl
    , TableAlign(..)
    , TaskToggleConfig(..)
    , calloutKindSlug
    , defaultMarkdownPreviewOptions
    , firstVisibleCharInList
    , footnoteRefAnchorId
    , inlinesPlainText
    , isExternalUrl
    , lastVisibleInlineChar
    , normalizeAnchorHref
    , shouldSuppressSoftBreak
    , splitTateChuYoko
    , startsWithNoIndentMark
    , taskBoxClassName
    , taskItemClassName
    )
import           TamaTsuzura.Client.Markdown.Outline (extractOutlineHeadings)
import           TamaTsuzura.Client.Markdown.Parser  (parseMarkdown)
import           TamaTsuzura.Common.DocLink          (extractInternalDocumentIdFromUrl)
import           TamaTsuzura.Common.Markdown.Slug
    ( assignUniqueSlug
    , toHeadingAnchorId
    )
import           TamaTsuzura.Common.ToText           (ToText(..))

-- | プレビュー内検索でハイライト・計上する一致件数の上限。
maxPreviewSearchMatches :: Int
maxPreviewSearchMatches = 1000

-- | パース済み Markdown ブロック AST を安全な Miso 'View' ツリーへレンダリングする。
-- 各見出しへ決定的な @id@ アンカー属性を付与し、TOC リンクと一致させる。
renderMarkdownBlocks :: [MarkdownBlock] -> View context props model action
renderMarkdownBlocks = renderMarkdownBlocksWithCodeCopy Nothing

-- | コードブロックの言語ラベルおよびワンクリックコピー設定を指定して Markdown ブロック AST を描画する。
renderMarkdownBlocksWithCodeCopy ::
       forall context props model action.
       Maybe (CodeBlockCopyConfig action)
    -> [MarkdownBlock]
    -> View context props model action
renderMarkdownBlocksWithCodeCopy mCopyCfg blocks =
    let opts :: MarkdownPreviewOptions action
        opts = defaultMarkdownPreviewOptions { mpoCodeCopy = mCopyCfg }

        tocHeadings :: [OutlineHeading]
        tocHeadings = extractOutlineHeadings (map (LocatedMarkdownBlock 1 1) blocks)
    in  H.div_ [ HP.class_ "tt-md-preview" ] (fst3 (renderBlocks opts tocHeadings Nothing Set.empty 0 blocks))

-- | ソース行範囲付きブロック AST を安全な Miso 'View' ツリーへレンダリングする。
-- 各トップレベルブロックのルート要素へ @data-source-line@ / @data-source-line-end@ を付与する。
renderLocatedMarkdownBlocks :: [LocatedMarkdownBlock] -> View context props model action
renderLocatedMarkdownBlocks = renderLocatedMarkdownBlocksWithCodeCopy Nothing

-- | コードブロックコピー設定を指定し、ソース行範囲 (@data-source-line@ / @data-source-line-end@) 付きで
-- Markdown ブロック AST を描画する。M48 の分割ペイン双方向スクロール同期・クリックジャンプで利用する。
renderLocatedMarkdownBlocksWithCodeCopy ::
       Maybe (CodeBlockCopyConfig action)
    -> [LocatedMarkdownBlock]
    -> View context props model action
renderLocatedMarkdownBlocksWithCodeCopy mCopyCfg =
    renderLocatedMarkdownBlocksWithOptions mCopyCfg False

-- | コードブロックコピー設定および縦書き向け縦中横 (@\<span class="tt-md-tcy"\>@) 有効フラグを指定して、
-- ソース行範囲付き Markdown ブロック AST を描画する。
renderLocatedMarkdownBlocksWithOptions ::
       Maybe (CodeBlockCopyConfig action)
    -> Bool
    -> [LocatedMarkdownBlock]
    -> View context props model action
renderLocatedMarkdownBlocksWithOptions mCopyCfg useTcy =
    renderLocatedMarkdownBlocksWithSearch mCopyCfg useTcy Nothing

-- | プレビュー内検索ハイライト ('PreviewSearchSpec') を伴ってソース行範囲付き Markdown ブロック AST を描画する。
-- @mSearch@ が 'Nothing' または空クエリ時は検索走査を行わず通常描画と同一経路で描画する。
renderLocatedMarkdownBlocksWithSearch ::
       Maybe (CodeBlockCopyConfig action)
    -> Bool
    -> Maybe PreviewSearchSpec
    -> [LocatedMarkdownBlock]
    -> View context props model action
renderLocatedMarkdownBlocksWithSearch mCopyCfg useTcy mSearch =
    renderLocatedMarkdownBlocksWithFullOptions defaultMarkdownPreviewOptions
        { mpoCodeCopy   = mCopyCfg
        , mpoUseTcy     = useTcy
        , mpoSearchSpec = mSearch
        }

-- | すべてのプレビュー描画オプション ('MarkdownPreviewOptions') を指定して
-- ソース行範囲付きブロック AST を描画する (M67 Phase 1)。
renderLocatedMarkdownBlocksWithFullOptions ::
       MarkdownPreviewOptions action
    -> [LocatedMarkdownBlock]
    -> View context props model action
renderLocatedMarkdownBlocksWithFullOptions opts locatedBlocks =
    let activeSearch :: Maybe PreviewSearchSpec
        activeSearch = case opts.mpoSearchSpec of
            Just spec | not (Txt.null spec.psQuery) -> Just spec
            _                                       -> Nothing

        tocHeadings :: [OutlineHeading]
        tocHeadings = fromMaybe (extractOutlineHeadings locatedBlocks) opts.mpoAllHeadings
    in  H.div_
            [ HP.class_ (if opts.mpoUseTcy then "tt-md-preview tt-md-preview-vertical" else "tt-md-preview") ]
            (fst3 (renderLocatedBlocks opts tocHeadings activeSearch Set.empty 0 0 locatedBlocks))

-- | Markdown テキストを直接安全な Miso 'View' へレンダリングする。
renderMarkdownView :: Text -> View context props model action
renderMarkdownView = renderMarkdownBlocks . parseMarkdown

fst3 :: (a, b, c) -> a
fst3 (x, _, _) = x

-- | プレビュー内検索の一致総数・上限超過フラグ・アクティブ一致の所属ブロック番号を純粋に算出する。
-- 'renderLocatedMarkdownBlocksWithSearch' と完全に同一の AST 走査順を用いるため、
-- カウンタ値と描画される @\<mark\>@ の 1 始まり連番が常に厳密一致する。
evaluatePreviewSearch :: PreviewSearchSpec -> [LocatedMarkdownBlock] -> PreviewSearchResult
evaluatePreviewSearch spec locatedBlocks
    | Txt.null spec.psQuery = PreviewSearchResult 0 False Nothing
    | otherwise = goBlocks 0 0 False Nothing locatedBlocks
  where
    goBlocks :: Int -> Int -> Bool -> Maybe Int -> [LocatedMarkdownBlock] -> PreviewSearchResult
    goBlocks !_ !cnt !capped mBlk [] = PreviewSearchResult cnt capped mBlk
    goBlocks !blkIdx !cnt !capped mBlk (lb : rest)
        | capped = PreviewSearchResult cnt True mBlk
        | otherwise =
            let (nextCnt, nextCapped) = countBlockMatches spec cnt False lb.block
                nextBlk :: Maybe Int
                nextBlk = case mBlk of
                    Just _ -> mBlk
                    Nothing
                        | spec.psActiveMatch > cnt && spec.psActiveMatch <= nextCnt -> Just blkIdx
                        | otherwise -> Nothing
            in  goBlocks (blkIdx + 1) nextCnt nextCapped nextBlk rest

-- | 指定したソース行番号 (1 始まり) 以降に現れる最初のプレビュー一致番号 (1 始まり) を返す。
-- 該当行以降に一致がない場合は、文書内に一致があれば @1@、一致ゼロなら @0@ を返す。
firstPreviewMatchForLine :: PreviewSearchSpec -> Int -> [LocatedMarkdownBlock] -> Int
firstPreviewMatchForLine spec targetLine locatedBlocks
    | Txt.null spec.psQuery = 0
    | otherwise = go 0 locatedBlocks
  where
    go :: Int -> [LocatedMarkdownBlock] -> Int
    go !cnt [] = if cnt > 0 then 1 else 0
    go !cnt (lb : rest) =
        let (nextCnt, _) = countBlockMatches spec cnt False lb.block
        in  if lb.endLine >= targetLine && nextCnt > cnt
                then cnt + 1
                else go nextCnt rest

isPreviewWordChar :: Char -> Bool
isPreviewWordChar ch = Char.isAlphaNum ch || ch == '_'

-- | テキスト中のプレビュー検索一致区間を走査し、@(セグメント一覧, 更新後カウンタ, 上限超過フラグ)@ を返す。
-- @Txt.map Char.toLower@ は 1 コードポイント対 1 コードポイント変換であるため、元テキストのスライス位置と厳密一致する。
splitPreviewTextMatches ::
       PreviewSearchSpec
    -> Int
    -> Text
    -> ([(Maybe Int, Text)], Int, Bool)
splitPreviewTextMatches spec startCnt rawTxt
    | Txt.null spec.psQuery || Txt.null rawTxt = ([(Nothing, rawTxt) | not (Txt.null rawTxt)], startCnt, False)
    | startCnt >= maxPreviewSearchMatches      = ([(Nothing, rawTxt)], startCnt, hasAnyMatchAfter rawTxt)
    | otherwise =
        let (segs, endCnt, hitCap) = go startCnt Nothing rawTxt normTxt
        in  (segs, endCnt, hitCap)
  where
    needle :: Text
    needle =
        if spec.psCaseSensitive
            then spec.psQuery
            else Txt.map Char.toLower spec.psQuery

    needleLen :: Int
    needleLen = Txt.length needle

    normTxt :: Text
    normTxt =
        if spec.psCaseSensitive
            then rawTxt
            else Txt.map Char.toLower rawTxt

    hasAnyMatchAfter :: Text -> Bool
    hasAnyMatchAfter txt =
        let (_, _, exceeded) = go maxPreviewSearchMatches Nothing txt (if spec.psCaseSensitive then txt else Txt.map Char.toLower txt)
        in  exceeded

    go :: Int -> Maybe Char -> Text -> Text -> ([(Maybe Int, Text)], Int, Bool)
    go !cnt mPrevChar remRaw remNorm
        | Txt.null remRaw = ([], cnt, False)
        | otherwise =
            let (beforeNorm, afterNorm) = Txt.breakOn needle remNorm
            in  if Txt.null afterNorm
                    then ([(Nothing, remRaw)], cnt, False)
                    else
                        let beforeLen :: Int
                            beforeLen = Txt.length beforeNorm

                            (beforeRaw, afterBeforeRaw) = Txt.splitAt beforeLen remRaw
                            (hitRaw, tailRaw)           = Txt.splitAt needleLen afterBeforeRaw
                            tailNorm :: Text
                            tailNorm = Txt.drop needleLen afterNorm

                            charBefore :: Maybe Char
                            charBefore = case Txt.unsnoc beforeRaw of
                                Just (_, c) -> Just c
                                Nothing     -> mPrevChar

                            charAfter :: Maybe Char
                            charAfter = fmap fst (Txt.uncons tailRaw)

                            boundaryOk :: Bool
                            boundaryOk =
                                not spec.psWholeWord
                                    || (maybe True (not . isPreviewWordChar) charBefore
                                            && maybe True (not . isPreviewWordChar) charAfter)

                            lastCharOfHit :: Maybe Char
                            lastCharOfHit = fmap snd (Txt.unsnoc hitRaw)
                        in  if boundaryOk
                                then
                                    if cnt >= maxPreviewSearchMatches
                                        then ([(Nothing, remRaw)], cnt, True)
                                        else
                                            let nextIdx :: Int
                                                nextIdx = cnt + 1
                                                (restSegs, finalCnt, finalCap) = go nextIdx lastCharOfHit tailRaw tailNorm
                                                prefixSeg :: [(Maybe Int, Text)]
                                                prefixSeg = [(Nothing, beforeRaw) | not (Txt.null beforeRaw)]
                                            in  (prefixSeg <> ((Just nextIdx, hitRaw) : restSegs), finalCnt, finalCap)
                                else
                                    -- 単語境界不一致時は 1 文字だけ進めて以降の候補を走査する
                                    case Txt.uncons afterBeforeRaw of
                                        Nothing -> ([(Nothing, remRaw)], cnt, False)
                                        Just (skipCh, nextRemRaw) ->
                                            let nextRemNorm :: Text
                                                nextRemNorm = Txt.drop 1 afterNorm
                                                skippedRaw :: Text
                                                skippedRaw = beforeRaw <> Txt.singleton skipCh
                                                (restSegs, finalCnt, finalCap) = go cnt (Just skipCh) nextRemRaw nextRemNorm
                                            in  ((Nothing, skippedRaw) : restSegs, finalCnt, finalCap)

countTextMatches :: PreviewSearchSpec -> Int -> Bool -> Text -> (Int, Bool)
countTextMatches spec !cnt !capped txt
    | capped    = (cnt, True)
    | otherwise =
        let (_, nextCnt, hitCap) = splitPreviewTextMatches spec cnt txt
        in  (nextCnt, hitCap)

countBlockMatches :: PreviewSearchSpec -> Int -> Bool -> MarkdownBlock -> (Int, Bool)
countBlockMatches spec !cnt !capped block
    | capped = (cnt, True)
    | otherwise = case block of
        MdFrontmatter fields     -> countFrontmatterMatches spec cnt capped fields
        MdHeading _ inlines      -> countInlinesMatches spec cnt capped inlines
        MdParagraph inlines      -> countInlinesMatches spec cnt capped inlines
        MdCodeBlock _ codeBody   -> countTextMatches spec cnt capped codeBody
        MdBlockQuote innerBlocks -> countBlocksMatches spec cnt capped innerBlocks
        MdCallout _ titleTxt innerBlocks ->
            let (c1, cap1) = countTextMatches spec cnt capped titleTxt
            in  countBlocksMatches spec c1 cap1 innerBlocks
        MdUnorderedList items    -> countListItemsMatches spec cnt capped items
        MdOrderedList _ items    -> countListItemsMatches spec cnt capped items
        MdTable _ headers rows   ->
            let (c1, cap1) = countCellsMatches spec cnt capped headers
            in  countRowsMatches spec c1 cap1 rows
        MdToc                    -> (cnt, capped)
        MdFootnotes fnItems      -> countFootnotesMatches spec cnt capped fnItems
        MdThematicBreak          -> (cnt, capped)
  where
    countFrontmatterMatches :: PreviewSearchSpec -> Int -> Bool -> [(Text, Text)] -> (Int, Bool)
    countFrontmatterMatches _ c cap [] = (c, cap)
    countFrontmatterMatches sp c cap ((k, v) : rest)
        | cap = (c, True)
        | otherwise =
            let (c1, cap1) = countTextMatches sp c cap k
                (c2, cap2) = countTextMatches sp c1 cap1 v
            in  countFrontmatterMatches sp c2 cap2 rest

    countFootnotesMatches :: PreviewSearchSpec -> Int -> Bool -> [FootnoteItem] -> (Int, Bool)
    countFootnotesMatches _ c cap [] = (c, cap)
    countFootnotesMatches sp c cap (fn : rest)
        | cap = (c, True)
        | otherwise =
            let (c1, cap1) = countBlocksMatches sp c cap fn.fnContent
            in  countFootnotesMatches sp c1 cap1 rest

    countBlocksMatches :: PreviewSearchSpec -> Int -> Bool -> [MarkdownBlock] -> (Int, Bool)
    countBlocksMatches _ c cap [] = (c, cap)
    countBlocksMatches sp c cap (b : bs)
        | cap = (c, True)
        | otherwise =
            let (c1, cap1) = countBlockMatches sp c cap b
            in  countBlocksMatches sp c1 cap1 bs

    countListItemsMatches :: PreviewSearchSpec -> Int -> Bool -> [ListItem] -> (Int, Bool)
    countListItemsMatches _ c cap [] = (c, cap)
    countListItemsMatches sp c cap (item : rest)
        | cap = (c, True)
        | otherwise =
            let (c1, cap1) = countInlinesMatches sp c cap item.content
                (c2, cap2) = countBlocksMatches sp c1 cap1 item.children
            in  countListItemsMatches sp c2 cap2 rest

    countCellsMatches :: PreviewSearchSpec -> Int -> Bool -> [[MarkdownInline]] -> (Int, Bool)
    countCellsMatches _ c cap [] = (c, cap)
    countCellsMatches sp c cap (cell : rest)
        | cap = (c, True)
        | otherwise =
            let (c1, cap1) = countInlinesMatches sp c cap cell
            in  countCellsMatches sp c1 cap1 rest

    countRowsMatches :: PreviewSearchSpec -> Int -> Bool -> [[[MarkdownInline]]] -> (Int, Bool)
    countRowsMatches _ c cap [] = (c, cap)
    countRowsMatches sp c cap (row : rest)
        | cap = (c, True)
        | otherwise =
            let (c1, cap1) = countCellsMatches sp c cap row
            in  countRowsMatches sp c1 cap1 rest

countInlinesMatches :: PreviewSearchSpec -> Int -> Bool -> [MarkdownInline] -> (Int, Bool)
countInlinesMatches _ !cnt !capped [] = (cnt, capped)
countInlinesMatches spec !cnt !capped (inl : rest)
    | capped = (cnt, True)
    | otherwise =
        let (c1, cap1) = case inl of
                InlineText t            -> countTextMatches spec cnt capped t
                InlineCode c            -> countTextMatches spec cnt capped c
                InlineEmph xs           -> countInlinesMatches spec cnt capped xs
                InlineStrong xs         -> countInlinesMatches spec cnt capped xs
                InlineStrike xs         -> countInlinesMatches spec cnt capped xs
                InlineLink _ _ xs       -> countInlinesMatches spec cnt capped xs
                InlineImage{}           -> (cnt, capped)
                InlineRuby base readT   ->
                    let (cb, capb) = countTextMatches spec cnt capped base
                    in  countTextMatches spec cb capb readT
                InlineBouten body       -> countTextMatches spec cnt capped body
                InlineFootnoteRef{}     -> (cnt, capped)
                InlineWikiLink t _ mLbl -> countTextMatches spec cnt capped (fromMaybe t mLbl)
                InlineSoftBreak         -> (cnt, capped)
                InlineHardBreak         -> (cnt, capped)
        in  countInlinesMatches spec c1 cap1 rest

-- | ソース行範囲付きブロック AST 内の全フェンスコードブロック（引用・コールアウト・リスト・脚注内の
-- ネスト含む）を事前に構文ハイライト用トークン列へ分解し、@(言語ヒント, 本文)@ キーのマップとして返す。
-- プレビュー再描画ごとの 'tokenizeCodeBlock' 再実行を回避するためにキャッシュ層から呼び出す (RF-CLH-07)。
pretokenizeCodeBlocks :: [LocatedMarkdownBlock] -> Map (Maybe Text, Text) [(CodeTokenKind, Text)]
pretokenizeCodeBlocks = foldl' (\ !acc lb -> collectBlock acc lb.block) Map.empty
  where
    collectBlock ::
           Map (Maybe Text, Text) [(CodeTokenKind, Text)]
        -> MarkdownBlock
        -> Map (Maybe Text, Text) [(CodeTokenKind, Text)]
    collectBlock !acc blk = case blk of
        MdCodeBlock mLang codeBody ->
            let key :: (Maybe Text, Text)
                key = (mLang, codeBody)
            in  if Map.member key acc
                    then acc
                    else Map.insert key (tokenizeCodeBlock mLang codeBody) acc
        MdBlockQuote inner    -> foldl' collectBlock acc inner
        MdCallout _ _ inner   -> foldl' collectBlock acc inner
        MdUnorderedList items -> foldl' (\ !a it -> foldl' collectBlock a it.children) acc items
        MdOrderedList _ items -> foldl' (\ !a it -> foldl' collectBlock a it.children) acc items
        MdFootnotes items     -> foldl' (\ !a fn -> foldl' collectBlock a fn.fnContent) acc items
        _                     -> acc

lookupOrTokenizeCode ::
       Map (Maybe Text, Text) [(CodeTokenKind, Text)]
    -> Maybe Text
    -> Text
    -> [(CodeTokenKind, Text)]
lookupOrTokenizeCode tokenCache mLang codeBody =
    fromMaybe (tokenizeCodeBlock mLang codeBody) (Map.lookup (mLang, codeBody) tokenCache)

renderCodeToken :: (CodeTokenKind, Text) -> View context props model action
renderCodeToken (kind, chunk) = case codeTokenClassName kind of
    Nothing  -> text (ms chunk)
    Just cls -> H.span_ [ HP.class_ (ms cls) ] [ text (ms chunk) ]

renderSearchMark ::
       forall context props model action.
       PreviewSearchSpec
    -> Int
    -> [View context props model action]
    -> View context props model action
renderSearchMark spec idx inner =
    let isActive :: Bool
        isActive = idx == spec.psActiveMatch

        markClass :: Text
        markClass =
            if isActive
                then "tt-preview-search-match tt-preview-search-match-active"
                else "tt-preview-search-match"

        markAttrs :: [Attribute model action]
        markAttrs =
            HP.class_ (ms markClass)
                : [ MP.textProp "data-preview-match-active" "true" | isActive ]
    in  H.mark_ markAttrs inner

-- | コードブロック本文を構文ハイライト（および任意で検索一致ハイライト合成）付き Miso ノード列へ変換する。
-- キャッシュ済みトークンマップ ('mpoCodeTokens') に一致するエントリがあれば再字句解析を省く。
renderHighlightedCode ::
       Map (Maybe Text, Text) [(CodeTokenKind, Text)]
    -> Maybe Text
    -> Maybe PreviewSearchSpec
    -> Int
    -> Text
    -> ([View context props model action], Int)
renderHighlightedCode tokenCache mLang Nothing !cnt codeBody =
    ( case lookupOrTokenizeCode tokenCache mLang codeBody of
        []                -> []
        [(TokPlain, raw)] -> [ text (ms raw) ]
        tokens            -> map renderCodeToken tokens
    , cnt
    )
renderHighlightedCode tokenCache mLang (Just spec) !cnt codeBody =
    renderHighlightedCodeWithSearch tokenCache mLang spec cnt codeBody

-- | 構文ハイライトトークン列とプレビュー検索セグメント列を O(N) で合成し、
-- トークン境界を跨ぐ検索一致でも厳密に 1 つの @\<mark\>@ を生成する。
renderHighlightedCodeWithSearch ::
       forall context props model action.
       Map (Maybe Text, Text) [(CodeTokenKind, Text)]
    -> Maybe Text
    -> PreviewSearchSpec
    -> Int
    -> Text
    -> ([View context props model action], Int)
renderHighlightedCodeWithSearch tokenCache mLang spec !cnt codeBody =
    let (searchSegs, nextCnt, _) = splitPreviewTextMatches spec cnt codeBody
        tokens :: [(CodeTokenKind, Text)]
        tokens = lookupOrTokenizeCode tokenCache mLang codeBody
    in  (overlaySegs tokens searchSegs, nextCnt)
  where
    sliceTokens :: Int -> [(CodeTokenKind, Text)] -> ([(CodeTokenKind, Text)], [(CodeTokenKind, Text)])
    sliceTokens !n toks
        | n <= 0    = ([], toks)
        | otherwise = case toks of
            [] -> ([], [])
            ((k, t) : rest) ->
                let tLen :: Int
                    tLen = Txt.length t
                in  if tLen <= n
                        then
                            let (more, remToks) = sliceTokens (n - tLen) rest
                            in  ((k, t) : more, remToks)
                        else
                            let (hd, tl) = Txt.splitAt n t
                            in  ([(k, hd)], (k, tl) : rest)

    overlaySegs :: [(CodeTokenKind, Text)] -> [(Maybe Int, Text)] -> [View context props model action]
    overlaySegs _ [] = []
    overlaySegs toks ((mIdx, segTxt) : restSegs) =
        let (segToks, remToks) = sliceTokens (Txt.length segTxt) toks
            renderedInner :: [View context props model action]
            renderedInner = map renderCodeToken segToks
            renderedSeg :: [View context props model action]
            renderedSeg = case mIdx of
                Nothing  -> renderedInner
                Just idx -> [ renderSearchMark spec idx renderedInner ]
        in  renderedSeg <> overlaySegs remToks restSegs

sourceLineAttrs :: Int -> Int -> [Attribute model action]
sourceLineAttrs startLn endLn =
    let safeStart :: Int
        safeStart = max 1 startLn

        safeEnd :: Int
        safeEnd = max safeStart endLn
    in  [ MP.textProp "data-source-line" (ms (Txt.pack (show safeStart)))
        , MP.textProp "data-source-line-end" (ms (Txt.pack (show safeEnd)))
        ]

markdownBlockKeyTag :: MarkdownBlock -> String
markdownBlockKeyTag blk = case blk of
    MdFrontmatter{}   -> "fm"
    MdHeading lvl _   -> "h" <> show lvl
    MdParagraph{}     -> "p"
    MdCodeBlock{}     -> "code"
    MdBlockQuote{}    -> "quote"
    MdCallout{}       -> "callout"
    MdUnorderedList{} -> "ul"
    MdOrderedList{}   -> "ol"
    MdTable{}         -> "table"
    MdToc             -> "toc"
    MdFootnotes{}     -> "fn"
    MdThematicBreak   -> "hr"

locatedBlockAttrs :: Int -> LocatedMarkdownBlock -> [Attribute model action]
locatedBlockAttrs !blkIdx lb =
    sourceLineAttrs lb.startLine lb.endLine
        <> [ MP.key_ ("md:" <> show blkIdx <> ":" <> show (max 1 lb.startLine) <> ":" <> markdownBlockKeyTag lb.block) ]

renderTocNav ::
       forall context props model action.
       Text
    -> [Attribute model action]
    -> [OutlineHeading]
    -> View context props model action
renderTocNav tocAriaLabel extraAttrs headings
    | null headings =
        H.nav_ (HP.class_ "tt-md-toc tt-md-toc-empty" : HP.aria_ "label" (ms tocAriaLabel) : extraAttrs) []
    | otherwise =
        H.nav_
            (HP.class_ "tt-md-toc" : HP.aria_ "label" (ms tocAriaLabel) : extraAttrs)
            [ H.ul_ [ HP.class_ "tt-md-toc-list" ] (map renderEntry headings) ]
  where
    renderEntry :: OutlineHeading -> View context props model action
    renderEntry h =
        let lvlClass :: Text
            lvlClass = "tt-md-toc-item tt-md-toc-level-" <> Txt.pack (show (max 1 (min 6 h.level)))
        in  H.li_ [ HP.class_ (ms lvlClass) ]
                [ H.a_
                    [ HP.class_ "tt-md-toc-link"
                    , HP.href_ (ms ("#" <> h.anchorId))
                    ]
                    [ text (ms h.title) ]
                ]

renderTaskCheckboxView ::
       Maybe (TaskToggleConfig action)
    -> Bool
    -> Maybe Int
    -> View context props model action
renderTaskCheckboxView mToggleCfg isDone mSrcLine = case (mToggleCfg, mSrcLine) of
    (Just cfg, Just srcLine) ->
        H.input_
            [ HP.type_ "checkbox"
            , HP.class_ (ms (taskBoxClassName isDone <> " tt-md-task-box-interactive"))
            , HP.checked_ isDone
            , HP.aria_ "label" (ms (cfg.toggleTaskAriaLabel isDone))
            , HE.onClick (cfg.onToggleTask srcLine)
            ]
    _ ->
        H.input_
            [ HP.type_ "checkbox"
            , HP.class_ (ms (taskBoxClassName isDone))
            , HP.checked_ isDone
            , HP.disabled_
            ]

renderLocatedBlocks ::
       MarkdownPreviewOptions action
    -> [OutlineHeading]
    -> Maybe PreviewSearchSpec
    -> Set Text
    -> Int
    -> Int
    -> [LocatedMarkdownBlock]
    -> ([View context props model action], Set Text, Int)
renderLocatedBlocks _ _ _ used !cnt !_ [] = ([], used, cnt)
renderLocatedBlocks opts tocHeadings mSearch used !cnt !blkIdx (lb : lbs) =
    let (v, used1, cnt1)  = renderBlock opts tocHeadings mSearch (locatedBlockAttrs blkIdx lb) used cnt lb.block
        (vs, used2, cnt2) = renderLocatedBlocks opts tocHeadings mSearch used1 cnt1 (blkIdx + 1) lbs
    in  (v : vs, used2, cnt2)

renderBlocks ::
       MarkdownPreviewOptions action
    -> [OutlineHeading]
    -> Maybe PreviewSearchSpec
    -> Set Text
    -> Int
    -> [MarkdownBlock]
    -> ([View context props model action], Set Text, Int)
renderBlocks _ _ _ used !cnt [] = ([], used, cnt)
renderBlocks opts tocHeadings mSearch used !cnt (b : bs) =
    let (v, used1, cnt1)  = renderBlock opts tocHeadings mSearch [] used cnt b
        (vs, used2, cnt2) = renderBlocks opts tocHeadings mSearch used1 cnt1 bs
    in  (v : vs, used2, cnt2)

renderBlock ::
       forall context props model action.
       MarkdownPreviewOptions action
    -> [OutlineHeading]
    -> Maybe PreviewSearchSpec
    -> [Attribute model action]
    -> Set Text
    -> Int
    -> MarkdownBlock
    -> (View context props model action, Set Text, Int)
renderBlock opts _ mSearch extraAttrs used !cnt (MdFrontmatter fields) =
    let (rows, nextCnt) = renderRows cnt fields
    in  ( H.aside_ (HP.class_ "tt-md-frontmatter" : HP.aria_ "label" (ms opts.mpoFrontmatterAria) : extraAttrs)
            [ H.dl_ [ HP.class_ "tt-md-frontmatter-list" ] rows ]
        , used
        , nextCnt
        )
  where
    renderRows :: Int -> [(Text, Text)] -> ([View context props model action], Int)
    renderRows !c [] = ([], c)
    renderRows !c ((k, v) : rest) =
        let (kNodes, c1) = renderTextMaybeSearch False mSearch c k
            (vNodes, c2) = renderTextMaybeSearch False mSearch c1 v
            (more, c3)   = renderRows c2 rest
            rowNode :: View context props model action
            rowNode = H.div_ [ HP.class_ "tt-md-frontmatter-row" ]
                [ H.dt_ [ HP.class_ "tt-md-frontmatter-key" ] kNodes
                , H.dd_ [ HP.class_ "tt-md-frontmatter-val" ] vNodes
                ]
        in  (rowNode : more, c3)
renderBlock opts _ mSearch extraAttrs used !cnt (MdHeading level inlines) =
    let (uniqueSlug, nextUsed) = assignUniqueSlug used (inlinesPlainText inlines)
        headingAttrs :: [Attribute model action]
        headingAttrs = HP.id_ (ms (toHeadingAnchorId uniqueSlug)) : extraAttrs
        (children, nextCnt) = renderInlines opts.mpoInternalLink opts.mpoUseTcy opts.mpoGfmBreaks False mSearch cnt inlines
        viewNode :: View context props model action
        viewNode = case level of
            1 -> H.h1_ headingAttrs children
            2 -> H.h2_ headingAttrs children
            3 -> H.h3_ headingAttrs children
            4 -> H.h4_ headingAttrs children
            5 -> H.h5_ headingAttrs children
            _ -> H.h6_ headingAttrs children
    in  (viewNode, nextUsed, nextCnt)
renderBlock opts _ mSearch extraAttrs used !cnt (MdParagraph inlines) =
    let (children, nextCnt) = renderInlines opts.mpoInternalLink opts.mpoUseTcy opts.mpoGfmBreaks False mSearch cnt inlines
        pAttrs :: [Attribute model action]
        pAttrs =
            if startsWithNoIndentMark inlines
                then HP.class_ "tt-md-p-noindent" : extraAttrs
                else extraAttrs
    in  (H.p_ pAttrs children, used, nextCnt)
renderBlock opts _ mSearch extraAttrs used !cnt (MdCodeBlock mLang codeBody) =
    let codeAttrs :: [Attribute model action]
        codeAttrs = case mLang of
            Nothing   -> []
            Just lang -> [ HP.class_ (ms ("language-" <> lang)) ]
        (codeNodes, nextCnt) = renderHighlightedCode opts.mpoCodeTokens mLang mSearch cnt codeBody
        preNode :: [Attribute model action] -> View context props model action
        preNode preAttrs =
            H.pre_ (HP.class_ "tt-md-pre" : preAttrs)
                [ H.code_ codeAttrs codeNodes ]
        node :: View context props model action
        node = case opts.mpoCodeCopy of
            Nothing -> preNode extraAttrs
            Just cfg ->
                let langLabel :: Text
                    langLabel = fromMaybe "" mLang
                    headerClass :: Text
                    headerClass =
                        if isNothing mLang
                            then "tt-md-code-header tt-md-code-header-nolang"
                            else "tt-md-code-header"
                in  H.div_ (HP.class_ "tt-md-code-block" : extraAttrs)
                        [ H.div_ [ HP.class_ (ms headerClass) ]
                            [ H.span_ [ HP.class_ "tt-md-code-lang" ]
                                [ text (ms langLabel) ]
                            , H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-md-code-copy-btn"
                                , HP.aria_ "label" (ms cfg.copyAriaLabel)
                                , HP.title_ (ms cfg.copyAriaLabel)
                                , HE.onClick (cfg.onCopy codeBody)
                                ]
                                [ text (ms cfg.copyLabel) ]
                            ]
                        , preNode []
                        ]
    in  (node, used, nextCnt)
renderBlock opts tocHeadings mSearch extraAttrs used !cnt (MdBlockQuote innerBlocks) =
    let (innerViews, nextUsed, nextCnt) = renderBlocks opts tocHeadings mSearch used cnt innerBlocks
    in  (H.blockquote_ (HP.class_ "tt-md-quote" : extraAttrs) innerViews, nextUsed, nextCnt)
renderBlock opts tocHeadings mSearch extraAttrs used !cnt (MdCallout kind titleTxt innerBlocks) =
    let (titleNodes, c1) = renderTextMaybeSearch opts.mpoUseTcy mSearch cnt titleTxt
        (innerViews, nextUsed, c2) = renderBlocks opts tocHeadings mSearch used c1 innerBlocks
        calloutCls :: Text
        calloutCls = "tt-md-callout tt-md-callout-" <> calloutKindSlug kind
    in  ( H.div_ (HP.class_ (ms calloutCls) : MP.textProp "role" "note" : extraAttrs)
            [ H.div_ [ HP.class_ "tt-md-callout-title" ] titleNodes
            , H.div_ [ HP.class_ "tt-md-callout-body" ] innerViews
            ]
        , nextUsed
        , c2
        )
renderBlock opts tocHeadings mSearch extraAttrs used !cnt (MdUnorderedList items) =
    let (itemViews, nextCnt) = renderListItems opts tocHeadings mSearch cnt items
    in  (H.ul_ (HP.class_ "tt-md-list" : extraAttrs) itemViews, used, nextCnt)
renderBlock opts tocHeadings mSearch extraAttrs used !cnt (MdOrderedList startNum items) =
    let listAttrs :: [Attribute model action]
        listAttrs =
            (HP.class_ "tt-md-list" : extraAttrs)
                <> [ MP.textProp "start" (ms (Txt.pack (show startNum))) | startNum /= 1 ]
        (itemViews, nextCnt) = renderListItems opts tocHeadings mSearch cnt items
    in  (H.ol_ listAttrs itemViews, used, nextCnt)
renderBlock opts _ mSearch extraAttrs used !cnt (MdTable aligns headers rows) =
    let paddedAligns :: [TableAlign]
        paddedAligns = aligns <> repeat AlignDefault
        (headerViews, cnt1) = renderHeaderCells paddedAligns cnt headers
        (rowViews, cnt2)    = renderBodyRows paddedAligns cnt1 rows
    in  ( H.div_ (HP.class_ "tt-md-table-wrap" : extraAttrs)
            [ H.table_ [ HP.class_ "tt-md-table" ]
                [ H.thead_ [] [ H.tr_ [] headerViews ]
                , H.tbody_ [] rowViews
                ]
            ]
        , used
        , cnt2
        )
  where
    renderHeaderCells :: [TableAlign] -> Int -> [[MarkdownInline]] -> ([View context props model action], Int)
    renderHeaderCells _ !c [] = ([], c)
    renderHeaderCells [] !c _ = ([], c)
    renderHeaderCells (al : als) !c (cell : rest) =
        let (cellViews, c1) = renderInlines opts.mpoInternalLink False opts.mpoGfmBreaks False mSearch c cell
            (moreViews, c2) = renderHeaderCells als c1 rest
        in  (H.th_ (tableAlignClassAttr al) cellViews : moreViews, c2)

    renderBodyRows :: [TableAlign] -> Int -> [[[MarkdownInline]]] -> ([View context props model action], Int)
    renderBodyRows _ !c [] = ([], c)
    renderBodyRows colAligns !c (row : rest) =
        let (cellViews, c1) = renderBodyCells colAligns c row
            (moreRows, c2)  = renderBodyRows colAligns c1 rest
        in  (H.tr_ [] cellViews : moreRows, c2)

    renderBodyCells :: [TableAlign] -> Int -> [[MarkdownInline]] -> ([View context props model action], Int)
    renderBodyCells _ !c [] = ([], c)
    renderBodyCells [] !c _ = ([], c)
    renderBodyCells (al : als) !c (cell : rest) =
        let (cellViews, c1) = renderInlines opts.mpoInternalLink False opts.mpoGfmBreaks False mSearch c cell
            (moreViews, c2) = renderBodyCells als c1 rest
        in  (H.td_ (tableAlignClassAttr al) cellViews : moreViews, c2)

    tableAlignClassAttr :: TableAlign -> [Attribute model action]
    tableAlignClassAttr AlignDefault = []
    tableAlignClassAttr AlignLeft    = [ HP.class_ "tt-md-align-left" ]
    tableAlignClassAttr AlignCenter  = [ HP.class_ "tt-md-align-center" ]
    tableAlignClassAttr AlignRight   = [ HP.class_ "tt-md-align-right" ]
renderBlock opts tocHeadings _ extraAttrs used !cnt MdToc =
    (renderTocNav opts.mpoTocHeading extraAttrs tocHeadings, used, cnt)
renderBlock opts tocHeadings mSearch extraAttrs used !cnt (MdFootnotes fnItems) =
    let (itemViews, nextCnt) = renderFnItems cnt fnItems
    in  ( H.section_ (HP.class_ "tt-md-footnotes" : HP.aria_ "label" (ms opts.mpoFootnotesAria) : extraAttrs)
            [ H.hr_ [ HP.class_ "tt-md-footnotes-sep" ]
            , H.ol_ [ HP.class_ "tt-md-footnotes-list" ] itemViews
            ]
        , used
        , nextCnt
        )
  where
    renderFnItems :: Int -> [FootnoteItem] -> ([View context props model action], Int)
    renderFnItems !c [] = ([], c)
    renderFnItems !c (fn : rest) =
        let idxTxt :: Text
            idxTxt = Txt.pack (show fn.fnIndex)
            (bodyViews, _, c1) = renderBlocks opts tocHeadings mSearch Set.empty c fn.fnContent
            backref :: View context props model action
            backref = H.a_
                [ HP.class_ "tt-md-fn-backref"
                , HP.href_ (ms ("#tt-md-fnref-" <> idxTxt))
                , HP.aria_ "label" (ms opts.mpoFootnoteBackAria)
                ]
                [ text "↩" ]
            liNode :: View context props model action
            liNode = H.li_
                [ HP.id_ (ms ("tt-md-fn-" <> idxTxt))
                , HP.class_ "tt-md-footnote-item"
                ]
                (bodyViews <> [ backref ])
            (more, c2) = renderFnItems c1 rest
        in  (liNode : more, c2)
renderBlock _ _ _ extraAttrs used !cnt MdThematicBreak =
    (H.hr_ (HP.class_ "tt-md-hr" : extraAttrs), used, cnt)

renderListItems ::
       forall context props model action.
       MarkdownPreviewOptions action
    -> [OutlineHeading]
    -> Maybe PreviewSearchSpec
    -> Int
    -> [ListItem]
    -> ([View context props model action], Int)
renderListItems _ _ _ !cnt [] = ([], cnt)
renderListItems opts tocHeadings mSearch !cnt (item : rest) =
    let (inlineViews, c1)  = renderInlines opts.mpoInternalLink opts.mpoUseTcy opts.mpoGfmBreaks False mSearch cnt item.content
        (childViews, _, c2) = renderBlocks opts tocHeadings mSearch Set.empty c1 item.children
        itemNode :: View context props model action
        itemNode = case item.taskChecked of
            Nothing -> H.li_ [] (inlineViews <> childViews)
            Just isDone ->
                let contentViews :: [View context props model action]
                    contentViews =
                        [ H.span_ [ HP.class_ "tt-md-task-text" ] inlineViews
                        | not (null inlineViews)
                        ]
                in  H.li_ [ HP.class_ (ms (taskItemClassName isDone)) ]
                        ( renderTaskCheckboxView opts.mpoTaskToggle isDone item.taskSourceLine
                        : (contentViews <> childViews)
                        )
        (moreNodes, c3) = renderListItems opts tocHeadings mSearch c2 rest
    in  (itemNode : moreNodes, c3)

renderInlines ::
       forall context props model action.
       Maybe (InternalLinkConfig action)
    -> Bool
    -> Bool
    -> Bool
    -> Maybe PreviewSearchSpec
    -> Int
    -> [MarkdownInline]
    -> ([View context props model action], Int)
renderInlines mIntLink useTcy gfmBreaks insideLink mSearch = go Nothing
  where
    go :: Maybe Char -> Int -> [MarkdownInline] -> ([View context props model action], Int)
    go _ !c [] = ([], c)
    go mPrev !c (InlineSoftBreak : rest) =
        let breakViews :: [View context props model action]
            breakViews
                | gfmBreaks = [ H.br_ [] ]
                | shouldSuppressSoftBreak mPrev (firstVisibleCharInList rest) = []
                | otherwise = [ text " " ]
            (moreViews, c2) = go Nothing c rest
        in  (breakViews <> moreViews, c2)
    go _ !c (inl : rest) =
        let (views, c1) = renderInlineOne mIntLink useTcy gfmBreaks insideLink mSearch c inl
            nextPrev :: Maybe Char
            nextPrev = lastVisibleInlineChar inl
            (moreViews, c2) = go nextPrev c1 rest
        in  (views <> moreViews, c2)

renderInlineOne ::
       Maybe (InternalLinkConfig action)
    -> Bool
    -> Bool
    -> Bool
    -> Maybe PreviewSearchSpec
    -> Int
    -> MarkdownInline
    -> ([View context props model action], Int)
renderInlineOne _ useTcy _ _ mSearch !cnt (InlineText txt) =
    renderTextMaybeSearch useTcy mSearch cnt txt
renderInlineOne _ _ _ _ mSearch !cnt (InlineCode codeText) =
    let (nodes, c1) = renderTextMaybeSearch False mSearch cnt codeText
    in  ([ H.code_ [ HP.class_ "tt-md-inline-code" ] nodes ], c1)
renderInlineOne mIntLink useTcy gfmBreaks insideLink mSearch !cnt (InlineEmph inlines) =
    let (nodes, c1) = renderInlines mIntLink useTcy gfmBreaks insideLink mSearch cnt inlines
    in  ([ H.em_ [] nodes ], c1)
renderInlineOne mIntLink useTcy gfmBreaks insideLink mSearch !cnt (InlineStrong inlines) =
    let (nodes, c1) = renderInlines mIntLink useTcy gfmBreaks insideLink mSearch cnt inlines
    in  ([ H.strong_ [] nodes ], c1)
renderInlineOne mIntLink useTcy gfmBreaks insideLink mSearch !cnt (InlineStrike inlines) =
    let (nodes, c1) = renderInlines mIntLink useTcy gfmBreaks insideLink mSearch cnt inlines
    in  ([ H.del_ [] nodes ], c1)
renderInlineOne mIntLink useTcy gfmBreaks _ mSearch !cnt (InlineLink safeUrl mTitle labelInlines) =
    let rawHref :: Text
        rawHref = toText safeUrl
        (nodes, c1) = renderInlines mIntLink useTcy gfmBreaks True mSearch cnt labelInlines
    in  ([ renderPreviewLinkNode mIntLink rawHref mTitle nodes ], c1)
renderInlineOne _ _ _ insideLink _ !cnt (InlineImage safeUrl mTitle altText) =
    ([ renderPreviewImageNode insideLink safeUrl mTitle altText ], cnt)
renderInlineOne _ useTcy _ _ mSearch !cnt (InlineRuby base reading) =
    let (baseNodes, c1)    = renderTextMaybeSearch useTcy mSearch cnt base
        (readingNodes, c2) = renderTextMaybeSearch False mSearch c1 reading
    in  ( [ H.nodeHtml "ruby" [ HP.class_ "tt-md-ruby" ]
                ( baseNodes
                    <> [ H.nodeHtml "rp" [] [ text "（" ]
                       , H.nodeHtml "rt" [] readingNodes
                       , H.nodeHtml "rp" [] [ text "）" ]
                       ]
                )
          ]
        , c2
        )
renderInlineOne _ useTcy _ _ mSearch !cnt (InlineBouten body) =
    let (nodes, c1) = renderTextMaybeSearch useTcy mSearch cnt body
    in  ([ H.span_ [ HP.class_ "tt-md-bouten" ] nodes ], c1)
renderInlineOne _ _ _ _ _ !cnt (InlineFootnoteRef _ fnIdx fnOcc) =
    ([ renderFootnoteRefView fnIdx fnOcc ], cnt)
renderInlineOne mIntLink useTcy _ _ mSearch !cnt (InlineWikiLink targetTitle _ mLabel) =
    let displayTxt :: Text
        displayTxt = fromMaybe targetTitle mLabel
        (nodes, c1) = renderTextMaybeSearch useTcy mSearch cnt displayTxt
    in  ([ renderPreviewWikiLinkNode mIntLink targetTitle nodes ], c1)
renderInlineOne _ _ gfmBreaks _ _ !cnt InlineSoftBreak =
    (if gfmBreaks then [ H.br_ [] ] else [ text " " ], cnt)
renderInlineOne _ _ _ _ _ !cnt InlineHardBreak =
    ([ H.br_ [] ], cnt)

renderFootnoteRefView :: Int -> Int -> View context props model action
renderFootnoteRefView fnIdx fnOcc =
    let idxTxt :: Text
        idxTxt = Txt.pack (show fnIdx)
    in  H.nodeHtml "sup"
            [ HP.id_ (ms (footnoteRefAnchorId fnIdx fnOcc))
            , HP.class_ "tt-md-fn-ref"
            ]
            [ H.a_
                [ HP.class_ "tt-md-fn-link"
                , HP.href_ (ms ("#tt-md-fn-" <> idxTxt))
                ]
                [ text (ms ("[" <> idxTxt <> "]")) ]
            ]

renderPlainText ::
       forall context props model action.
       Bool
    -> Text
    -> [View context props model action]
renderPlainText False chunk = [ text (ms chunk) ]
renderPlainText True  chunk = map renderTcyPart (splitTateChuYoko chunk)
  where
    renderTcyPart :: (Bool, Text) -> View context props model action
    renderTcyPart (True, part)  = H.span_ [ HP.class_ "tt-md-tcy" ] [ text (ms part) ]
    renderTcyPart (False, part) = text (ms part)

renderTextMaybeSearch ::
       forall context props model action.
       Bool
    -> Maybe PreviewSearchSpec
    -> Int
    -> Text
    -> ([View context props model action], Int)
renderTextMaybeSearch useTcy Nothing !cnt rawTxt =
    (renderPlainText useTcy rawTxt, cnt)
renderTextMaybeSearch useTcy (Just spec) !cnt rawTxt =
    let (segs, nextCnt, _) = splitPreviewTextMatches spec cnt rawTxt
    in  (concatMap renderSeg segs, nextCnt)
  where
    renderSeg :: (Maybe Int, Text) -> [View context props model action]
    renderSeg (Nothing, chunk) = renderPlainText useTcy chunk
    renderSeg (Just idx, hit)  = [ renderSearchMark spec idx (renderPlainText useTcy hit) ]

renderPreviewLinkNode ::
       forall context props model action.
       Maybe (InternalLinkConfig action)
    -> Text
    -> Maybe Text
    -> [View context props model action]
    -> View context props model action
renderPreviewLinkNode mIntLink rawHref mTitle childNodes =
    let titleAttrs :: [Attribute model action]
        titleAttrs = [ HP.title_ (ms t) | Just t <- [mTitle], not (Txt.null t) ]
    in  case mIntLink of
            Just cfg
                | Just targetDocId <- extractInternalDocumentIdFromUrl cfg.appBasePath rawHref ->
                    let spaHref :: Text
                        spaHref = cfg.appBasePath <> "/documents/" <> toText targetDocId
                    in  H.a_
                            ( [ HP.href_ (ms spaHref)
                              , HP.class_ "tt-md-internal-link"
                              , MP.textProp "data-doc-link-id" (ms (toText targetDocId))
                              , ME.onWithOptions ME.BUBBLE ME.preventDefault "click" ME.emptyDecoder (\ () _ _ -> cfg.onOpenDocId targetDocId)
                              ]
                                <> titleAttrs
                            )
                            childNodes
            _ ->
                let hrefTxt :: Text
                    hrefTxt = normalizeAnchorHref rawHref
                    openInNewTab :: Bool
                    openInNewTab =
                        not (Txt.isPrefixOf "#" hrefTxt)
                            && not (Txt.isPrefixOf "mailto:" (Txt.toLower hrefTxt))
                    linkTargetAttrs :: [Attribute model action]
                    linkTargetAttrs =
                        if openInNewTab
                            then [ HP.target_ "_blank", HP.rel_ "noopener noreferrer" ]
                            else []
                in  H.a_ ([ HP.href_ (ms hrefTxt) ] <> titleAttrs <> linkTargetAttrs) childNodes

renderPreviewImageNode ::
       forall context props model action.
       Bool
    -> SafeUrl
    -> Maybe Text
    -> Text
    -> View context props model action
renderPreviewImageNode insideLink safeUrl mTitle altText =
    let srcTxt :: Text
        srcTxt = toText safeUrl

        titleAttrs :: [Attribute model action]
        titleAttrs = [ HP.title_ (ms t) | Just t <- [mTitle], not (Txt.null t) ]

        imgNode :: View context props model action
        imgNode = H.img_
            ( [ HP.src_ (ms srcTxt)
              , HP.alt_ (ms altText)
              , HP.class_ "tt-md-img"
              , HP.loading_ "lazy"
              , MP.textProp "referrerpolicy" "no-referrer"
              ]
                <> titleAttrs
            )
    in  if isExternalUrl srcTxt && not insideLink
            then
                -- 既定 CSP (img-src 'self' data: blob:) で外部画像が遮断される環境でも
                -- 壊れたアイコンのみにならないよう、別タブで開く安全なフォールバックリンクを併設する。
                -- リンクラベル内部では HTML5 のネスト <a> 禁止に従いフォールバックリンクを省く。
                H.span_ [ HP.class_ "tt-md-ext-img-wrap" ]
                    [ imgNode
                    , H.a_
                        [ HP.href_ (ms srcTxt)
                        , HP.target_ "_blank"
                        , HP.rel_ "noopener noreferrer"
                        , HP.class_ "tt-md-ext-img-link"
                        ]
                        [ text (ms (if Txt.null altText then srcTxt else altText)) ]
                    ]
            else imgNode

renderPreviewWikiLinkNode ::
       Maybe (InternalLinkConfig action)
    -> Text
    -> [View context props model action]
    -> View context props model action
renderPreviewWikiLinkNode mIntLink targetTitle childNodes = case mIntLink of
    Just cfg -> case cfg.resolveTitle targetTitle of
        Just targetDocId ->
            let spaHref :: Text
                spaHref = cfg.appBasePath <> "/documents/" <> toText targetDocId
            in  H.a_
                    [ HP.href_ (ms spaHref)
                    , HP.class_ "tt-md-wikilink tt-md-wikilink-resolved"
                    , MP.textProp "data-wikilink-title" (ms targetTitle)
                    , MP.textProp "data-doc-link-id" (ms (toText targetDocId))
                    , HP.title_ (ms targetTitle)
                    , ME.onWithOptions ME.BUBBLE ME.preventDefault "click" ME.emptyDecoder (\ () _ _ -> cfg.onOpenDocId targetDocId)
                    ]
                    childNodes
        Nothing ->
            H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-md-wikilink tt-md-wikilink-unresolved"
                , MP.textProp "data-wikilink-title" (ms targetTitle)
                , HP.title_ (ms (cfg.missingLinkTitlePrefix <> targetTitle))
                , HE.onClick (cfg.onMissingLink targetTitle)
                ]
                childNodes
    Nothing ->
        H.span_
            [ HP.class_ "tt-md-wikilink"
            , MP.textProp "data-wikilink-title" (ms targetTitle)
            ]
            childNodes
