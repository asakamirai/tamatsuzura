{-# LANGUAGE CPP                        #-}
{-# LANGUAGE DuplicateRecordFields      #-}
{-# LANGUAGE GeneralizedNewtypeDeriving #-}
{-# LANGUAGE NoFieldSelectors           #-}
{-# LANGUAGE OverloadedRecordDot        #-}
{-# LANGUAGE OverloadedStrings          #-}
{-# LANGUAGE ScopedTypeVariables        #-}
{-# LANGUAGE StandaloneDeriving         #-}

module TamaTsuzura.Client.Markdown
    ( -- * 安全な URL 型
      SafeUrl
    , mkSafeUrl
      -- * Markdown AST 型
    , TableAlign(..)
    , ListItem(..)
    , MarkdownInline(..)
    , MarkdownBlock(..)
    , LocatedMarkdownBlock(..)
    , OutlineHeading(..)
    , PreviewSearchSpec(..)
    , PreviewSearchResult(..)
    , maxPreviewSearchMatches
    , evaluatePreviewSearch
    , firstPreviewMatchForLine
      -- * 純粋パーサ・アウトライン抽出・Miso レンダラ
    , CodeBlockCopyConfig(..)
    , parseMarkdown
    , parseMarkdownLocated
    , extractOutlineHeadings
    , extractOutlineHeadingsFast
    , hasHeadingAnchorInBlocks
    , activeOutlineHeadingIndex
    , parseInlines
    , inlinesPlainText
    , normalizeAnchorHref
    , renderMarkdownBlocks
    , renderMarkdownBlocksWithCodeCopy
    , renderLocatedMarkdownBlocks
    , renderLocatedMarkdownBlocksWithCodeCopy
    , renderLocatedMarkdownBlocksWithOptions
    , renderLocatedMarkdownBlocksWithSearch
    , renderMarkdownView
      -- * スタンドアロン HTML / 小説サイト向け AST シリアライザ
    , HtmlBoutenStyle(..)
    , HtmlWritingDirection(..)
    , splitTateChuYoko
    , escapeHtmlText
    , renderStandaloneHtmlDocument
    , renderStandaloneHtmlDocumentWithLayout
    , renderPlainTextAsHtmlDocument
    , renderPlainTextAsHtmlDocumentWithLayout
    , renderBlocksAsNovelPlainText
    ) where

import qualified Data.ByteString         as BS
import qualified Data.Char               as Char
import           Data.IntSet             (IntSet)
import qualified Data.IntSet             as IntSet
import           Data.Maybe              (fromMaybe, isJust, isNothing)
import           Data.Set                (Set)
import qualified Data.Set                as Set
import           Data.Text               (Text)
import qualified Data.Text               as Txt
import qualified Data.Text.Encoding      as TxtEnc
import           Data.Word               (Word8)
import           Miso                    (Attribute, View, text)
import qualified Miso.Html.Element       as H
import qualified Miso.Html.Event         as HE
import qualified Miso.Html.Property      as HP
import qualified Miso.Property           as MP
import           Miso.String             (ms)
import           TamaTsuzura.Common.Ruby
    ( BoutenConvertMode(..)
    , MatchOutcome(..)
    , RubyStyle(..)
    , canFormatRubyInStyle
    , formatBoutenTokenWith
    , formatRubyTokenWith
    , isRubyEscapeChar
    , isRubyKanjiChar
    , matchAozoraEscapeAt
    , matchBoutenAt
    , matchBraceRubyAt
    , matchExplicitAozoraRubyAt
    , matchKanjiShorthandRubyAt
    , maxRubyBaseLength
    )
import           TamaTsuzura.Common.Text
    ( ToText(..)
    , assignUniqueSlug
    , headingAnchorPrefix
    , slugifyHeading
    , toHeadingAnchorId
    )

-- | XSS 対策として許可済みスキームまたは安全な相対パスのみを保持する検証済み URL 型。
-- コンストラクタを非公開とすることで、'javascript:' や 'data:' 等の危険な URI が
-- プレビュー DOM の @href@ / @src@ 属性へ到達することをコンパイル時に防止する。
newtype SafeUrl = SafeUrl Text
    deriving (Eq, Ord, ToText)

instance Show SafeUrl where
    show = Txt.unpack . toText

-- | 生 URL 文字列を検証し、安全なスキーム (@http:@ / @https:@ / @mailto:@) または
-- 相対パス・フラグメントのみを 'SafeUrl' として受け入れる。
-- WHATWG URL 仕様でプロトコル相対 URL へ正規化されうる @//@ やバックスラッシュを含む URI も拒否する。
mkSafeUrl :: Text -> Maybe SafeUrl
mkSafeUrl raw
    | Txt.null trimmed                 = Nothing
    | Txt.any isUnsafeUrlChar trimmed  = Nothing
    | Txt.isPrefixOf "//" trimmed      = Nothing
    | otherwise                        = case extractScheme trimmed of
        Nothing     -> Just (SafeUrl trimmed)
        Just scheme
            | isAllowedScheme scheme -> Just (SafeUrl trimmed)
            | otherwise              -> Nothing
  where
    trimmed :: Text
    trimmed = Txt.strip raw

    -- 制御文字・内部空白に加え、WHATWG URL でスラッシュ扱いとなりプロトコル相対遷移を起こす
    -- バックスラッシュ ('\\') も一律拒否する
    isUnsafeUrlChar :: Char -> Bool
    isUnsafeUrlChar ch = Char.isControl ch || Char.isSpace ch || ch == '\\'

    extractScheme :: Text -> Maybe Text
    extractScheme txt =
        let (prefix, rest) = Txt.breakOn ":" txt
        in  if Txt.null rest || Txt.any isPathDelimiter prefix
                then Nothing
                else Just (Txt.toLower prefix)

    isPathDelimiter :: Char -> Bool
    isPathDelimiter ch = ch == '/' || ch == '?' || ch == '#'

    isAllowedScheme :: Text -> Bool
    isAllowedScheme "http"   = True
    isAllowedScheme "https"  = True
    isAllowedScheme "mailto" = True
    isAllowedScheme _        = False

-- | GFM テーブルの列揃え指定。
data TableAlign
    = AlignDefault
      -- ^ 指定なし
    | AlignLeft
      -- ^ 左揃え (@:---@)
    | AlignCenter
      -- ^ 中央揃え (@:---:@)
    | AlignRight
      -- ^ 右揃え (@---:@)
    deriving (Eq)

-- | リストの 1 項目 (タスクリストのチェック状態とネストされた子ブロックを含む)。
data ListItem = ListItem
    { taskChecked :: !(Maybe Bool)
      -- ^ タスクリスト項目なら 'Just' (チェック済みなら 'True')、通常項目は 'Nothing'
    , content     :: ![MarkdownInline]
      -- ^ 項目のインライン内容
    , children    :: ![MarkdownBlock]
      -- ^ インデントされた子リスト等のネストブロック一覧
    } deriving (Eq)

-- | Markdown インライン要素の AST。
data MarkdownInline
    = InlineText !Text
      -- ^ プレーンテキスト
    | InlineCode !Text
      -- ^ インラインコード
    | InlineEmph ![MarkdownInline]
      -- ^ 斜体強調
    | InlineStrong ![MarkdownInline]
      -- ^ 太字強調
    | InlineStrike ![MarkdownInline]
      -- ^ 打ち消し線
    | InlineLink !SafeUrl ![MarkdownInline]
      -- ^ 安全なハイパーリンク
    | InlineImage !SafeUrl !Text
      -- ^ 安全な画像 (URL, 代替テキスト)
    | InlineRuby !Text !Text
      -- ^ ルビ (親文字, ルビ読み)
    | InlineBouten !Text
      -- ^ 傍点 (強調本文)
    | InlineSoftBreak
      -- ^ 段落内の通常改行
    | InlineHardBreak
      -- ^ 末尾 2 スペースによる強制改行
    deriving (Eq)

-- | Markdown ブロック要素の AST。
data MarkdownBlock
    = MdHeading !Int ![MarkdownInline]
      -- ^ 見出し (レベル 1〜6, インライン内容)
    | MdParagraph ![MarkdownInline]
      -- ^ 段落
    | MdCodeBlock !(Maybe Text) !Text
      -- ^ フェンスコードブロック (言語名ヒント, コード本体)
    | MdBlockQuote ![MarkdownBlock]
      -- ^ 引用ブロック (ネスト対応)
    | MdUnorderedList ![ListItem]
      -- ^ 箇条書きリスト
    | MdOrderedList !Int ![ListItem]
      -- ^ 番号付きリスト (開始番号, 項目一覧)
    | MdTable ![TableAlign] ![[MarkdownInline]] ![[[MarkdownInline]]]
      -- ^ GFM テーブル (列揃え, ヘッダセル一覧, ボディ行一覧)
    | MdThematicBreak
      -- ^ 水平区切り線
    deriving (Eq)

-- | ソース行番号範囲（1 始まり、閉区間 @[startLine, endLine]@）付きの Markdown ブロック AST。
-- M47 のライブアウトラインおよび M48 のエディタ↔プレビュー双方向スクロール同期で共通利用する。
data LocatedMarkdownBlock = LocatedMarkdownBlock
    { startLine :: !Int
      -- ^ ブロック開始行番号 (1 始まり)
    , endLine   :: !Int
      -- ^ ブロック終了行番号 (1 始まり、startLine 以上)
    , block     :: !MarkdownBlock
      -- ^ パース済みブロック AST
    } deriving (Eq)

-- | ライブアウトラインパネル向けの Markdown 見出しエントリ。
data OutlineHeading = OutlineHeading
    { level      :: !Int
      -- ^ 見出しレベル (1〜6)
    , title      :: !Text
      -- ^ インライン装飾を除去した見出し表示テキスト
    , anchorId   :: !Text
      -- ^ プレビュー DOM の見出し @id@ (@tt-md-h-...@) と完全一致するアンカー ID
    , sourceLine :: !Int
      -- ^ ソース行番号 (1 始まり)
    } deriving (Eq)

-- | Markdown テキストをブロック AST リストへ純粋にパースする。
-- 日常執筆で利用頻度の高い CommonMark / GFM 実用サブセットを網羅し、
-- 任意の入力に対して部分関数や例外を用いず全域で安全に結果を返す。
parseMarkdown :: Text -> [MarkdownBlock]
parseMarkdown = map (.block) . parseMarkdownLocated

-- | Markdown テキストをソース行範囲 (1 始まり) 付きブロック AST リストへ O(L) で純粋にパースする。
parseMarkdownLocated :: Text -> [LocatedMarkdownBlock]
parseMarkdownLocated input = parseBlocksLocated 1 (splitNormalizedLines input)

-- | ソース行範囲付きブロック AST からトップレベル見出し一覧を抽出し、
-- プレビュー DOM ('renderMarkdownBlocks') と完全に同一の重複連番付きアンカー ID を付与する。
-- 引用ブロック ('MdBlockQuote') 内の見出しはアウトライン項目には含めないが、
-- プレビュー DOM との ID 一致を保つため使用済みスラグ集合へ反映する。
extractOutlineHeadings :: [LocatedMarkdownBlock] -> [OutlineHeading]
extractOutlineHeadings = go Set.empty
  where
    go :: Set Text -> [LocatedMarkdownBlock] -> [OutlineHeading]
    go _    []          = []
    go used (lb : rest) = case lb.block of
        MdHeading lvl inlines ->
            let plainTitle :: Text
                plainTitle = inlinesPlainText inlines

                (uniqueSlug, nextUsed) = assignUniqueSlug used plainTitle

                entry :: OutlineHeading
                entry = OutlineHeading
                    { level      = max 1 (min 6 lvl)
                    , title      = plainTitle
                    , anchorId   = toHeadingAnchorId uniqueSlug
                    , sourceLine = lb.startLine
                    }
            in  entry : go nextUsed rest
        MdBlockQuote innerBlocks ->
            go (consumeBlockSlugs used innerBlocks) rest
        _ ->
            go used rest

    consumeBlockSlugs :: Set Text -> [MarkdownBlock] -> Set Text
    consumeBlockSlugs = foldl' stepSlug
      where
        stepSlug :: Set Text -> MarkdownBlock -> Set Text
        stepSlug acc (MdHeading _ inlines) =
            snd (assignUniqueSlug acc (inlinesPlainText inlines))
        stepSlug acc (MdBlockQuote inner) =
            consumeBlockSlugs acc inner
        stepSlug acc _ =
            acc

-- | Markdown 本文からトップレベル見出し一覧を軽量スキャンで抽出する。
-- 段落・リスト・テーブル・コードブロック本体の AST 構築およびインラインパースを省略しつつ、
-- ブロック境界および引用ブロック内見出しのスラグ消費を 'parseMarkdownLocated' + 'extractOutlineHeadings' と
-- 完全に一致させる（'ModeEdit' でアウトラインパネルのみ開いている際の再計算負荷を低減する）。
extractOutlineHeadingsFast :: Text -> [OutlineHeading]
extractOutlineHeadingsFast input =
    let rawLines :: [Text]
        rawLines = splitNormalizedLines input
    in  fst (scanOutlineHeadings True (any (Txt.isInfixOf "-->") rawLines) 1 Set.empty rawLines)
  where
    scanOutlineHeadings :: Bool -> Bool -> Int -> Set Text -> [Text] -> ([OutlineHeading], Set Text)
    scanOutlineHeadings _ _ _ used [] = ([], used)
    scanOutlineHeadings emitHeadings hasClose lineNo used (line : rest)
        | Txt.null (Txt.strip line) =
            let nextLn :: Int
                nextLn = lineNo + 1
            in  nextLn `seq` scanOutlineHeadings emitHeadings hasClose nextLn used rest
        | hasClose && startsHtmlComment line =
            case consumeHtmlCommentBlockCount True line rest of
                Just (consumed, afterComment) ->
                    let nextLn :: Int
                        nextLn = lineNo + consumed
                    in  nextLn `seq` scanOutlineHeadings emitHeadings True nextLn used afterComment
                Nothing ->
                    let (consumed, afterPara, _) = skipParagraphLinesCount False (line : rest)
                        nextLn :: Int
                        nextLn = lineNo + consumed
                    in  nextLn `seq` scanOutlineHeadings emitHeadings False nextLn used afterPara
        | Just (fenceChar, fenceLen, _) <- parseFenceOpen line =
            let (bodyPlusClose, afterFence) = skipFencedCodeCount fenceChar fenceLen rest
                nextLn :: Int
                nextLn = lineNo + bodyPlusClose + 1
            in  nextLn `seq` scanOutlineHeadings emitHeadings hasClose nextLn used afterFence
        | isThematicBreak line =
            let nextLn :: Int
                nextLn = lineNo + 1
            in  nextLn `seq` scanOutlineHeadings emitHeadings hasClose nextLn used rest
        | Just (lvl, headingBody) <- parseAtxHeading line =
            let nextLn :: Int
                nextLn = lineNo + 1
                plainTitle :: Text
                plainTitle = inlinesPlainText (parseInlines headingBody)
                (uniqueSlug, nextUsed) = assignUniqueSlug used plainTitle
            in  nextLn `seq`
                    if emitHeadings
                        then
                            let entry :: OutlineHeading
                                entry = OutlineHeading
                                    { level      = max 1 (min 6 lvl)
                                    , title      = plainTitle
                                    , anchorId   = toHeadingAnchorId uniqueSlug
                                    , sourceLine = lineNo
                                    }
                                (more, finalUsed) = scanOutlineHeadings True hasClose nextLn nextUsed rest
                            in  (entry : more, finalUsed)
                        else scanOutlineHeadings False hasClose nextLn nextUsed rest
        | isBlockQuoteLine line =
            let (quoteLines, afterQuote) = span isBlockQuoteLine (line : rest)
                nextLn :: Int
                nextLn = lineNo + length quoteLines
                stripped :: [Text]
                stripped = map stripQuotePrefix quoteLines
                (_, nextUsed) = scanOutlineHeadings False (any (Txt.isInfixOf "-->") stripped) 1 used stripped
            in  nextLn `seq` scanOutlineHeadings emitHeadings hasClose nextLn nextUsed afterQuote
        | Just afterHeader <- skipTableStart line rest =
            let (rowLines, afterTable) = span isTableRowLine afterHeader
                nextLn :: Int
                nextLn = lineNo + 2 + length rowLines
            in  nextLn `seq` scanOutlineHeadings emitHeadings hasClose nextLn used afterTable
        | Just (ind, kind) <- parseTopLevelListHeader line =
            let (consumed, afterList, nextHc) = skipListBlockCount hasClose 0 ind kind rest
                nextLn :: Int
                nextLn = lineNo + consumed
            in  nextLn `seq` scanOutlineHeadings emitHeadings nextHc nextLn used afterList
        | otherwise =
            let (consumed, afterPara, nextHc) = skipParagraphLinesCount hasClose (line : rest)
                nextLn :: Int
                nextLn = lineNo + consumed
            in  nextLn `seq` scanOutlineHeadings emitHeadings nextHc nextLn used afterPara

    skipFencedCodeCount :: Char -> Int -> [Text] -> (Int, [Text])
    skipFencedCodeCount fenceChar fenceLen = goSkip (0 :: Int)
      where
        goSkip :: Int -> [Text] -> (Int, [Text])
        goSkip n [] = (n, [])
        goSkip n (l : ls)
            | isFenceClose fenceChar fenceLen l = (n + 1, ls)
            | otherwise =
                let nextN :: Int
                    nextN = n + 1
                in  nextN `seq` goSkip nextN ls

    skipParagraphLinesCount :: Bool -> [Text] -> (Int, [Text], Bool)
    skipParagraphLinesCount hc [] = (0, [], hc)
    skipParagraphLinesCount initHasClose (_ : rest) = goPara initHasClose (1 :: Int) rest
      where
        goPara :: Bool -> Int -> [Text] -> (Int, [Text], Bool)
        goPara hc n [] = (n, [], hc)
        goPara hc n (l : ls)
            | hc && startsHtmlComment l =
                case consumeHtmlCommentBlock True l ls of
                    Just _  -> (n, l : ls, True)
                    Nothing ->
                        if startsNewBlockFast False l ls
                            then (n, l : ls, False)
                            else
                                let nextN :: Int
                                    nextN = n + 1
                                in  nextN `seq` goPara False nextN ls
            | startsNewBlockFast hc l ls = (n, l : ls, hc)
            | otherwise =
                let nextN :: Int
                    nextN = n + 1
                in  nextN `seq` goPara hc nextN ls

    startsNewBlockFast :: Bool -> Text -> [Text] -> Bool
    startsNewBlockFast hc l ls =
        Txt.null (Txt.strip l)
            || isJust (consumeHtmlCommentBlock hc l ls)
            || isJust (parseFenceOpen l)
            || isThematicBreak l
            || isJust (parseAtxHeading l)
            || isBlockQuoteLine l
            || isJust (skipTableStart l ls)
            || isJust (parseTopLevelListHeader l)

    skipListBlockCount :: Bool -> Int -> Int -> ListKind -> [Text] -> (Int, [Text], Bool)
    skipListBlockCount hasClose depth firstIndent firstKind rest =
        let (contCount, afterCont, hc1) = skipListContLines hasClose firstIndent rest
            (childConsumed, afterChildren, hc2) = skipChildLists hc1 depth firstIndent afterCont
            (moreConsumed, afterList, hc3) = skipListItems hc2 depth firstIndent firstKind afterChildren
            totalConsumed :: Int
            totalConsumed = 1 + contCount + childConsumed + moreConsumed
        in  totalConsumed `seq` (totalConsumed, afterList, hc3)

    skipListContLines :: Bool -> Int -> [Text] -> (Int, [Text], Bool)
    skipListContLines initHc itemIndent = goCont initHc (0 :: Int)
      where
        goCont :: Bool -> Int -> [Text] -> (Int, [Text], Bool)
        goCont hc n [] = (n, [], hc)
        goCont hc n (l : ls)
            | hc && startsHtmlComment l =
                case consumeHtmlCommentBlock True l ls of
                    Just _  -> (n, l : ls, True)
                    Nothing ->
                        if isListContFast False itemIndent l ls
                            then
                                let nextN :: Int
                                    nextN = n + 1
                                in  nextN `seq` goCont False nextN ls
                            else (n, l : ls, False)
            | isListContFast hc itemIndent l ls =
                let nextN :: Int
                    nextN = n + 1
                in  nextN `seq` goCont hc nextN ls
            | otherwise = (n, l : ls, hc)

        isListContFast :: Bool -> Int -> Text -> [Text] -> Bool
        isListContFast hc baseInd l ls =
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

    skipListItems :: Bool -> Int -> Int -> ListKind -> [Text] -> (Int, [Text], Bool)
    skipListItems initHc depth baseIndent targetKind = goItems initHc (0 :: Int)
      where
        goItems :: Bool -> Int -> [Text] -> (Int, [Text], Bool)
        goItems hc consumed [] = (consumed, [], hc)
        goItems hc consumed (l : ls)
            | Txt.null (Txt.strip l) =
                let (blanks, afterBlanks) = span (Txt.null . Txt.strip) ls
                in  case afterBlanks of
                        (nextL : _) -> case parseListLineHeader nextL of
                            Just (ind, kind)
                                | isSameListLevel depth baseIndent ind && isSameListKind targetKind kind ->
                                    let nextConsumed :: Int
                                        nextConsumed = consumed + 1 + length blanks
                                    in  nextConsumed `seq` goItems hc nextConsumed afterBlanks
                            _ -> (consumed, l : ls, hc)
                        [] -> (consumed, l : ls, hc)
            | otherwise = case parseListLineHeader l of
                Just (ind, kind)
                    | isSameListLevel depth baseIndent ind && isSameListKind targetKind kind ->
                        let (contCount, afterCont, hc1) = skipListContLines hc ind ls
                            (childConsumed, afterChildren, hc2) = skipChildLists hc1 depth baseIndent afterCont
                            nextConsumed :: Int
                            nextConsumed = consumed + 1 + contCount + childConsumed
                        in  nextConsumed `seq` goItems hc2 nextConsumed afterChildren
                _ -> (consumed, l : ls, hc)

    skipChildLists :: Bool -> Int -> Int -> [Text] -> (Int, [Text], Bool)
    skipChildLists hasClose depth parentIndent remainingLines
        | depth >= maxListNestDepth = (0, remainingLines, hasClose)
        | otherwise                 = goChild hasClose (0 :: Int) remainingLines
      where
        goChild :: Bool -> Int -> [Text] -> (Int, [Text], Bool)
        goChild hc consumed [] = (consumed, [], hc)
        goChild hc consumed (l : ls)
            | Txt.null (Txt.strip l) =
                let (blanks, afterBlanks) = span (Txt.null . Txt.strip) ls
                    blankCount :: Int
                    blankCount = 1 + length blanks
                in  case afterBlanks of
                        (nextL : nextRest)
                            | isIndentedChildStartFast parentIndent nextL ->
                                let nextConsumed :: Int
                                    nextConsumed = consumed + blankCount
                                in  nextConsumed `seq` goChild hc nextConsumed afterBlanks
                            | otherwise ->
                                let (paraCount, afterPara, nextHc) = skipIndentedParaLines hc parentIndent (nextL : nextRest)
                                in  if paraCount == 0
                                        then (consumed, l : ls, nextHc)
                                        else
                                            let nextConsumed :: Int
                                                nextConsumed = consumed + blankCount + paraCount
                                            in  nextConsumed `seq` goChild nextHc nextConsumed afterPara
                        _ -> (consumed, l : ls, hc)
            | Just (fenceChar, fenceLen, strippedIndent) <- parseIndentedFenceOpenFast parentIndent l =
                let (bodyPlusClose, afterFence) = skipIndentedFenceCount strippedIndent fenceChar fenceLen ls
                    nextConsumed :: Int
                    nextConsumed = consumed + 1 + bodyPlusClose
                in  nextConsumed `seq` goChild hc nextConsumed afterFence
            | otherwise = case parseListLineHeader l of
                Just (ind, kind)
                    | ind >= parentIndent + 2 ->
                        let (childConsumed, afterChild, nextHc) = skipListBlockCount hc (depth + 1) ind kind ls
                            nextConsumed :: Int
                            nextConsumed = consumed + childConsumed
                        in  nextConsumed `seq` goChild nextHc nextConsumed afterChild
                _ -> (consumed, l : ls, hc)

        isIndentedChildStartFast :: Int -> Text -> Bool
        isIndentedChildStartFast pIndent cand =
            isJust (parseIndentedFenceOpenFast pIndent cand)
                || case parseListLineHeader cand of
                    Just (ind, _) -> ind >= pIndent + 2
                    Nothing       -> False

        parseIndentedFenceOpenFast :: Int -> Text -> Maybe (Char, Int, Int)
        parseIndentedFenceOpenFast pIndent l =
            let (ind, stripped) = measureIndent l
            in  if ind >= pIndent + 2
                    then case parseFenceOpen stripped of
                        Just (fc, fl, _) -> Just (fc, fl, ind)
                        Nothing          -> Nothing
                    else Nothing

        skipIndentedFenceCount :: Int -> Char -> Int -> [Text] -> (Int, [Text])
        skipIndentedFenceCount baseInd fenceChar fenceLen = goCode (0 :: Int)
          where
            goCode :: Int -> [Text] -> (Int, [Text])
            goCode n [] = (n, [])
            goCode n (cl : cls) =
                let dedented :: Text
                    dedented = stripIndentColumnsFast baseInd cl
                in  if isFenceClose fenceChar fenceLen dedented
                        then (n + 1, cls)
                        else
                            let nextN :: Int
                                nextN = n + 1
                            in  nextN `seq` goCode nextN cls

        stripIndentColumnsFast :: Int -> Text -> Text
        stripIndentColumnsFast target = goStrip (0 :: Int)
          where
            goStrip :: Int -> Text -> Text
            goStrip col t
                | col >= target = t
                | otherwise = case Txt.uncons t of
                    Just (' ', r)  -> goStrip (col + 1) r
                    Just ('\t', r) -> goStrip (col + (4 - (col `mod` 4))) r
                    _              -> t

        isIndentedParaFast :: Bool -> Int -> Text -> [Text] -> Bool
        isIndentedParaFast hc pIndent cand candRest =
            let (ind, stripped) = measureIndent cand
            in  ind >= pIndent + 2
                    && not (Txt.null (Txt.strip cand))
                    && isNothing (parseIndentedFenceOpenFast pIndent cand)
                    && isNothing (parseListLineHeader cand)
                    && isNothing (consumeHtmlCommentBlock hc cand candRest)
                    && not (isThematicBreak stripped)
                    && isNothing (parseAtxHeading stripped)
                    && not (isBlockQuoteLine stripped)
                    && isNothing (skipTableStart stripped candRest)

        skipIndentedParaLines :: Bool -> Int -> [Text] -> (Int, [Text], Bool)
        skipIndentedParaLines initHc pIndent = goPara initHc (0 :: Int)
          where
            goPara :: Bool -> Int -> [Text] -> (Int, [Text], Bool)
            goPara hc n [] = (n, [], hc)
            goPara hc n (pl : pls)
                | hc && startsHtmlComment pl =
                    case consumeHtmlCommentBlock True pl pls of
                        Just _  -> (n, pl : pls, True)
                        Nothing ->
                            if isIndentedParaFast False pIndent pl pls
                                then
                                    let nextN :: Int
                                        nextN = n + 1
                                    in  nextN `seq` goPara False nextN pls
                                else (n, pl : pls, False)
                | isIndentedParaFast hc pIndent pl pls =
                    let nextN :: Int
                        nextN = n + 1
                    in  nextN `seq` goPara hc nextN pls
                | otherwise = (n, pl : pls, hc)

-- | 指定されたプレビュー描画対象ブロック列（例: 先頭 @previewRenderLimit@ ブロック）の中に、
-- 目標の見出しアンカー ID (@tt-md-h-...@) が含まれているかを O(blocks) で判定する。
-- 'renderBlocksWithSlugs' と同一の順序でトップレベル見出しおよび引用ブロック内見出しのスラグを消費するため、
-- 大規模文書で先頭側の既描画見出しへジャンプする際の不要な全ブロック展開を防止できる。
hasHeadingAnchorInBlocks :: Text -> [MarkdownBlock] -> Bool
hasHeadingAnchorInBlocks targetAnchorId
    | Txt.null targetAnchorId = const False
    | otherwise               = fst . goBlocks Set.empty
  where
    goBlocks :: Set Text -> [MarkdownBlock] -> (Bool, Set Text)
    goBlocks used [] = (False, used)
    goBlocks used (b : bs) = case b of
        MdHeading _ inlines ->
            let (uniqueSlug, nextUsed) = assignUniqueSlug used (inlinesPlainText inlines)
            in  if toHeadingAnchorId uniqueSlug == targetAnchorId
                    then (True, nextUsed)
                    else goBlocks nextUsed bs
        MdBlockQuote innerBlocks ->
            let (foundInner, nextUsed) = goBlocks used innerBlocks
            in  if foundInner
                    then (True, nextUsed)
                    else goBlocks nextUsed bs
        _ ->
            goBlocks used bs

-- | 現在カーソル行 (1 始まり) が属する見出しの 0 始まりインデックスを返す。
-- 前提: @headings@ は 'extractOutlineHeadings' の出力のように 'sourceLine' 昇順であること。
-- カーソルが最初の見出しより前にある場合または見出しが空の場合は 'Nothing' を返す。
activeOutlineHeadingIndex :: Int -> [OutlineHeading] -> Maybe Int
activeOutlineHeadingIndex cursorLine headings
    | cursorLine <= 0 = Nothing
    | otherwise       = go 0 Nothing headings
  where
    go :: Int -> Maybe Int -> [OutlineHeading] -> Maybe Int
    go _   best [] = best
    go idx best (h : hs)
        | h.sourceLine <= cursorLine =
            let nextIdx :: Int
                nextIdx = idx + 1
            in  nextIdx `seq` go nextIdx (Just idx) hs
        | otherwise =
            best

-- | 改行コード (CRLF / CR) を LF に正規化して行リストへ分割する。
splitNormalizedLines :: Text -> [Text]
splitNormalizedLines raw =
    let normalized :: Text
        normalized = Txt.replace "\r" "\n" (Txt.replace "\r\n" "\n" raw)
    in  if Txt.null normalized
            then []
            else Txt.splitOn "\n" normalized

parseBlocks :: [Text] -> [MarkdownBlock]
parseBlocks = map (.block) . parseBlocksLocated 1

parseBlocksLocated :: Int -> [Text] -> [LocatedMarkdownBlock]
parseBlocksLocated startLn rawLines =
    parseBlocksLocatedWithClose (any (Txt.isInfixOf "-->") rawLines) startLn rawLines

-- | 残余行に HTML コメント閉鎖マーカー (@-->@) が存在し得るか (@hasClose@) と現在ソース行番号 (@lineNo@) を
-- 引き継ぎながらソース行範囲付きブロック AST を構築する。
-- 未閉鎖 @<!--@ に遭遇して末尾まで @-->@ が無いことが確定した時点で @hasClose = False@ へ落とすことで、
-- 大量の未閉鎖 @<!--@ 行でも O(L^2) 劣化を防ぎ O(L) を保つ。
parseBlocksLocatedWithClose :: Bool -> Int -> [Text] -> [LocatedMarkdownBlock]
parseBlocksLocatedWithClose _ _ [] = []
parseBlocksLocatedWithClose hasClose lineNo (line : rest)
    | Txt.null (Txt.strip line) =
        let nextLn :: Int
            nextLn = lineNo + 1
        in  nextLn `seq` parseBlocksLocatedWithClose hasClose nextLn rest
    | hasClose && startsHtmlComment line =
        case consumeHtmlCommentBlockCount True line rest of
            Just (consumed, afterComment) ->
                let nextLn :: Int
                    nextLn = lineNo + consumed
                in  nextLn `seq` parseBlocksLocatedWithClose True nextLn afterComment
            Nothing ->
                let (paraLines, afterPara, _) = collectParagraphLines False (line : rest)
                    consumed :: Int
                    consumed = length paraLines
                    endLn :: Int
                    endLn = lineNo + max 0 (consumed - 1)
                    nextLn :: Int
                    nextLn = lineNo + consumed
                    locBlock :: LocatedMarkdownBlock
                    locBlock = LocatedMarkdownBlock lineNo endLn (MdParagraph (parseParagraphInlines paraLines))
                in  nextLn `seq` (locBlock : parseBlocksLocatedWithClose False nextLn afterPara)
    | Just (fenceChar, fenceLen, mLang) <- parseFenceOpen line =
        let (codeLines, bodyPlusClose, afterFence) = collectFencedCodeCount fenceChar fenceLen rest
            endLn :: Int
            endLn = lineNo + bodyPlusClose
            nextLn :: Int
            nextLn = endLn + 1
            locBlock :: LocatedMarkdownBlock
            locBlock = LocatedMarkdownBlock lineNo endLn (MdCodeBlock mLang (Txt.intercalate "\n" codeLines))
        in  nextLn `seq` (locBlock : parseBlocksLocatedWithClose hasClose nextLn afterFence)
    | isThematicBreak line =
        let nextLn :: Int
            nextLn = lineNo + 1
            locBlock :: LocatedMarkdownBlock
            locBlock = LocatedMarkdownBlock lineNo lineNo MdThematicBreak
        in  nextLn `seq` (locBlock : parseBlocksLocatedWithClose hasClose nextLn rest)
    | Just (level, headingBody) <- parseAtxHeading line =
        let nextLn :: Int
            nextLn = lineNo + 1
            locBlock :: LocatedMarkdownBlock
            locBlock = LocatedMarkdownBlock lineNo lineNo (MdHeading level (parseInlines headingBody))
        in  nextLn `seq` (locBlock : parseBlocksLocatedWithClose hasClose nextLn rest)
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
            locBlock :: LocatedMarkdownBlock
            locBlock = LocatedMarkdownBlock lineNo endLn (MdBlockQuote (parseBlocks stripped))
        in  nextLn `seq` (locBlock : parseBlocksLocatedWithClose hasClose nextLn afterQuote)
    | Just (headers, aligns, afterHeader) <- parseTableStart line rest =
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
            parsedRows = map (parseTableCells colCount) rowLines
            locBlock :: LocatedMarkdownBlock
            locBlock = LocatedMarkdownBlock lineNo endLn (MdTable aligns headers parsedRows)
        in  nextLn `seq` (locBlock : parseBlocksLocatedWithClose hasClose nextLn afterTable)
    | Just firstListLine <- parseTopLevelListLine line =
        let (listBlock, consumed, afterList, nextHc) = parseListBlock hasClose 0 firstListLine rest
            endLn :: Int
            endLn = lineNo + max 0 (consumed - 1)
            nextLn :: Int
            nextLn = lineNo + consumed
            locBlock :: LocatedMarkdownBlock
            locBlock = LocatedMarkdownBlock lineNo endLn listBlock
        in  nextLn `seq` (locBlock : parseBlocksLocatedWithClose nextHc nextLn afterList)
    | otherwise =
        let (paraLines, afterPara, nextHc) = collectParagraphLines hasClose (line : rest)
            consumed :: Int
            consumed = length paraLines
            endLn :: Int
            endLn = lineNo + max 0 (consumed - 1)
            nextLn :: Int
            nextLn = lineNo + consumed
            locBlock :: LocatedMarkdownBlock
            locBlock = LocatedMarkdownBlock lineNo endLn (MdParagraph (parseParagraphInlines paraLines))
        in  nextLn `seq` (locBlock : parseBlocksLocatedWithClose nextHc nextLn afterPara)

parseFenceOpen :: Text -> Maybe (Char, Int, Maybe Text)
parseFenceOpen line =
    let trimmedLeft :: Text
        trimmedLeft = stripUpTo3Spaces line
    in  case Txt.uncons trimmedLeft of
            Just (ch, _)
                | ch == '`' || ch == '~' ->
                    let (fence, afterFence) = Txt.span (== ch) trimmedLeft
                        fenceLen :: Int
                        fenceLen = Txt.length fence

                        info :: Text
                        info = Txt.strip afterFence

                        invalidBacktickInfo :: Bool
                        invalidBacktickInfo = ch == '`' && Txt.any (== '`') info
                    in  if fenceLen >= 3 && not invalidBacktickInfo
                            then Just (ch, fenceLen, if Txt.null info then Nothing else Just (firstWord info))
                            else Nothing
            _ -> Nothing
  where
    firstWord :: Text -> Text
    firstWord = Txt.takeWhile (not . Char.isSpace)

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

isFenceClose :: Char -> Int -> Text -> Bool
isFenceClose fenceChar minLen line =
    let trimmedLeft :: Text
        trimmedLeft = stripUpTo3Spaces line

        (fence, rest) = Txt.span (== fenceChar) trimmedLeft
    in  Txt.length fence >= minLen && Txt.null (Txt.strip rest)

isThematicBreak :: Text -> Bool
isThematicBreak line =
    let compact :: Text
        compact = Txt.filter (\ ch -> ch /= ' ' && ch /= '\t') (stripUpTo3Spaces line)
    in  case Txt.uncons compact of
            Just (ch, _)
                | ch == '-' || ch == '*' || ch == '_' ->
                    Txt.length compact >= 3 && Txt.all (== ch) compact
            _ -> False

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

isBlockQuoteLine :: Text -> Bool
isBlockQuoteLine line =
    Txt.isPrefixOf ">" (stripUpTo3Spaces line)

stripQuotePrefix :: Text -> Text
stripQuotePrefix line =
    let afterAngle :: Text
        afterAngle = Txt.drop 1 (stripUpTo3Spaces line)
    in  case Txt.uncons afterAngle of
            Just (' ', rest) -> rest
            _                -> afterAngle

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

parseTableStart :: Text -> [Text] -> Maybe ([[MarkdownInline]], [TableAlign], [Text])
parseTableStart _ [] = Nothing
parseTableStart headerLine (sepLine : rest)
    | not (hasUnescapedTablePipe headerLine) = Nothing
    | otherwise = do
        aligns <- parseTableSeparator sepLine
        let headerCellsRaw :: [Text]
            headerCellsRaw = splitTableRow headerLine
        if length headerCellsRaw == length aligns && not (null aligns)
            then Just (map parseInlines headerCellsRaw, aligns, rest)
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
-- また、コードスパン外の @\\|@ はバックスラッシュを保持したまま 'parseInlines' へ渡し、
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

parseTableCells :: Int -> Text -> [[MarkdownInline]]
parseTableCells colCount line =
    let rawCells :: [Text]
        rawCells = splitTableRow line

        padded :: [Text]
        padded = take colCount (rawCells <> repeat "")
    in  map parseInlines padded

data ListKind
    = ListUnordered
    | ListOrdered !Int
    deriving (Eq)

data ParsedListLine = ParsedListLine
    { indentWidth :: !Int
    , kind        :: !ListKind
    , item        :: !ListItem
    }

-- | 極端な深さのネスト入力による DOM 肥大化を防ぐため、リストのネスト上限を設ける。
maxListNestDepth :: Int
maxListNestDepth = 32

-- | 行頭の空白およびタブを 4 列単位のタブストップとしてインデント幅へ換算する。
measureIndent :: Text -> (Int, Text)
measureIndent = go (0 :: Int)
  where
    go :: Int -> Text -> (Int, Text)
    go col remaining = case Txt.uncons remaining of
        Just (' ', rest)  ->
            let nextCol :: Int
                nextCol = col + 1
            in  nextCol `seq` go nextCol rest
        Just ('\t', rest) ->
            let nextCol :: Int
                nextCol = col + (4 - (col `mod` 4))
            in  nextCol `seq` go nextCol rest
        _                 -> (col, remaining)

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

parseTopLevelListHeader :: Text -> Maybe (Int, ListKind)
parseTopLevelListHeader line = case parseListLineHeader line of
    Just pair@(ind, _) | ind <= 3 -> Just pair
    _                             -> Nothing

parseTopLevelListLine :: Text -> Maybe ParsedListLine
parseTopLevelListLine line = case parseListLine line of
    Just parsed | parsed.indentWidth <= 3 -> Just parsed
    _                                     -> Nothing

parseListLine :: Text -> Maybe ParsedListLine
parseListLine line
    | isThematicBreak line = Nothing
    | otherwise =
        let (indent, rest) = measureIndent line
        in  case parseUnorderedMarker rest of
                Just itemBody ->
                    Just ParsedListLine
                        { indentWidth = indent
                        , kind        = ListUnordered
                        , item        = buildListItem itemBody
                        }
                Nothing ->
                    case parseOrderedMarker rest of
                        Just (num, itemBody) ->
                            Just ParsedListLine
                                { indentWidth = indent
                                , kind        = ListOrdered num
                                , item        = buildListItem itemBody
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

parseListBlock :: Bool -> Int -> ParsedListLine -> [Text] -> (MarkdownBlock, Int, [Text], Bool)
parseListBlock hasClose depth firstLine rest =
    let (contLines, afterCont, hc1) = collectListContinuationLines hasClose firstLine.indentWidth rest
        firstContent :: [MarkdownInline]
        firstContent = appendListContinuations firstLine.item.content contLines
        (firstChildren, firstChildConsumed, afterFirstChildren, hc2) =
            collectChildLists hc1 depth firstLine.indentWidth afterCont
        firstItem :: ListItem
        firstItem = ListItem
            { taskChecked = firstLine.item.taskChecked
            , content     = firstContent
            , children    = firstChildren
            }
        (moreItems, moreConsumed, afterList, hc3) =
            collectListItems hc2 depth firstLine.indentWidth firstLine.kind afterFirstChildren
        totalConsumed :: Int
        totalConsumed = 1 + length contLines + firstChildConsumed + moreConsumed
        block :: MarkdownBlock
        block = case firstLine.kind of
            ListUnordered       -> MdUnorderedList (firstItem : moreItems)
            ListOrdered startNo -> MdOrderedList startNo (firstItem : moreItems)
    in  totalConsumed `seq` (block, totalConsumed, afterList, hc3)

collectListItems :: Bool -> Int -> Int -> ListKind -> [Text] -> ([ListItem], Int, [Text], Bool)
collectListItems initHasClose depth baseIndent targetKind = go initHasClose (0 :: Int) []
  where
    go :: Bool -> Int -> [ListItem] -> [Text] -> ([ListItem], Int, [Text], Bool)
    go hc consumed acc [] = (reverse acc, consumed, [], hc)
    go hc consumed acc (l : ls)
        | Txt.null (Txt.strip l) =
            let (blanks, afterBlanks) = span (Txt.null . Txt.strip) ls
            in  case afterBlanks of
                    (nextL : _) -> case parseListLine nextL of
                        Just parsed
                            | isSameListLevel depth baseIndent parsed.indentWidth
                                && isSameListKind targetKind parsed.kind ->
                                    let nextConsumed :: Int
                                        nextConsumed = consumed + 1 + length blanks
                                    in  nextConsumed `seq` go hc nextConsumed acc afterBlanks
                        _ -> (reverse acc, consumed, l : ls, hc)
                    [] -> (reverse acc, consumed, l : ls, hc)
        | otherwise = case parseListLine l of
            Just parsed
                | isSameListLevel depth baseIndent parsed.indentWidth
                    && isSameListKind targetKind parsed.kind ->
                        let (contLines, afterCont, hc1) = collectListContinuationLines hc parsed.indentWidth ls
                            itemContent :: [MarkdownInline]
                            itemContent = appendListContinuations parsed.item.content contLines
                            (itemChildren, childConsumed, afterChildren, hc2) =
                                collectChildLists hc1 depth baseIndent afterCont
                            completedItem :: ListItem
                            completedItem = ListItem
                                { taskChecked = parsed.item.taskChecked
                                , content     = itemContent
                                , children    = itemChildren
                                }
                            nextConsumed :: Int
                            nextConsumed = consumed + 1 + length contLines + childConsumed
                        in  nextConsumed `seq` go hc2 nextConsumed (completedItem : acc) afterChildren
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

appendListContinuations :: [MarkdownInline] -> [Text] -> [MarkdownInline]
appendListContinuations baseInlines [] = baseInlines
appendListContinuations baseInlines contLines =
    baseInlines <> [InlineSoftBreak] <> parseParagraphInlines contLines

-- | 親項目より 2 スペース以上深くインデントされた後続リスト・コードブロック・複数段落を
-- 子ブロックとして再帰収集する。
collectChildLists :: Bool -> Int -> Int -> [Text] -> ([MarkdownBlock], Int, [Text], Bool)
collectChildLists hasClose depth parentIndent remainingLines
    | depth >= maxListNestDepth = ([], 0, remainingLines, hasClose)
    | otherwise                 = go hasClose (0 :: Int) [] remainingLines
  where
    go :: Bool -> Int -> [MarkdownBlock] -> [Text] -> ([MarkdownBlock], Int, [Text], Bool)
    go hc consumed acc [] = (reverse acc, consumed, [], hc)
    go hc consumed acc (l : ls)
        | Txt.null (Txt.strip l) =
            let (blanks, afterBlanks) = span (Txt.null . Txt.strip) ls
                blankCount :: Int
                blankCount = 1 + length blanks
            in  case afterBlanks of
                    (nextL : nextRest)
                        | isIndentedChildStart parentIndent nextL ->
                            let nextConsumed :: Int
                                nextConsumed = consumed + blankCount
                            in  nextConsumed `seq` go hc nextConsumed acc afterBlanks
                        | otherwise ->
                            let (paraLines, afterPara, nextHc) = collectIndentedParagraphLines hc parentIndent (nextL : nextRest)
                            in  if null paraLines
                                    then (reverse acc, consumed, l : ls, nextHc)
                                    else
                                        let paraBlock :: MarkdownBlock
                                            paraBlock = MdParagraph (parseParagraphInlines paraLines)
                                            nextConsumed :: Int
                                            nextConsumed = consumed + blankCount + length paraLines
                                        in  nextConsumed `seq` go nextHc nextConsumed (paraBlock : acc) afterPara
                    _ ->
                        (reverse acc, consumed, l : ls, hc)
        | Just (fenceChar, fenceLen, mLang, strippedIndent) <- parseIndentedFenceOpen parentIndent l =
            let (codeLines, bodyPlusClose, afterFence) = collectIndentedFencedCodeCount strippedIndent fenceChar fenceLen ls
                codeBlock :: MarkdownBlock
                codeBlock = MdCodeBlock mLang (Txt.intercalate "\n" codeLines)
                nextConsumed :: Int
                nextConsumed = consumed + 1 + bodyPlusClose
            in  nextConsumed `seq` go hc nextConsumed (codeBlock : acc) afterFence
        | otherwise = case parseListLine l of
            Just parsed
                | parsed.indentWidth >= parentIndent + 2 ->
                    let (childBlock, childConsumed, afterChild, nextHc) = parseListBlock hc (depth + 1) parsed ls
                        nextConsumed :: Int
                        nextConsumed = consumed + childConsumed
                    in  nextConsumed `seq` go nextHc nextConsumed (childBlock : acc) afterChild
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

isSameListLevel :: Int -> Int -> Int -> Bool
isSameListLevel depth baseIndent candidateIndent
    | depth >= maxListNestDepth = candidateIndent >= baseIndent
    | otherwise                 = candidateIndent >= baseIndent && candidateIndent < baseIndent + 2

isSameListKind :: ListKind -> ListKind -> Bool
isSameListKind ListUnordered ListUnordered = True
isSameListKind ListOrdered{} ListOrdered{} = True
isSameListKind _             _             = False

buildListItem :: Text -> ListItem
buildListItem body
    | Just rest <- Txt.stripPrefix "[ ] " body = ListItem (Just False) (parseInlines rest) []
    | Just rest <- Txt.stripPrefix "[x] " body = ListItem (Just True)  (parseInlines rest) []
    | Just rest <- Txt.stripPrefix "[X] " body = ListItem (Just True)  (parseInlines rest) []
    | body == "[ ]"                            = ListItem (Just False) [] []
    | body == "[x]" || body == "[X]"           = ListItem (Just True)  [] []
    | otherwise                                = ListItem Nothing      (parseInlines body) []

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

parseParagraphInlines :: [Text] -> [MarkdownInline]
parseParagraphInlines [] = []
parseParagraphInlines [single] = parseInlines (Txt.stripStart single)
parseParagraphInlines (l : ls) =
    let hasHardBreak :: Bool
        hasHardBreak = Txt.isSuffixOf "  " l || Txt.isSuffixOf "\\" l

        cleanedLine :: Text
        cleanedLine
            | Txt.isSuffixOf "  " l = Txt.stripEnd l
            | Txt.isSuffixOf "\\" l = Txt.dropEnd 1 l
            | otherwise             = Txt.stripEnd l

        breakNode :: MarkdownInline
        breakNode = if hasHardBreak then InlineHardBreak else InlineSoftBreak
    in  parseInlines (Txt.stripStart cleanedLine) <> [breakNode] <> parseParagraphInlines ls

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
parseInlines = parseInlinesWith True

parseInlinesWith :: Bool -> Text -> [MarkdownInline]
parseInlinesWith allowLinks src = mergeAdjacentText (go initScan False 0 "" src)
  where
    initScan :: InlineScanState
    initScan = InlineScanState
        { failedTicks          = IntSet.empty
        , failedDelims         = Set.empty
        , unmatchedOpens       = if allowLinks then computeUnmatchedOpenBrackets src else IntSet.empty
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
                                let scan' = scan { failedTicks = IntSet.insert tickLen scan.failedTicks }
                                in  flushPending pending (InlineText ticks : go scan' False (pos + tickLen) "" afterTicks)
            | ch == '<' ->
                case parseAngleAutolink txt of
                    Just (safeUrl, labelTxt, afterAuto) ->
                        let consumed :: Int
                            consumed = Txt.length txt - Txt.length afterAuto
                        in  flushPending pending (InlineLink safeUrl [InlineText labelTxt] : go scan False (pos + consumed) "" afterAuto)
                    Nothing ->
                        flushPending pending (InlineText "<" : go scan False (pos + 1) "" rest)
            | not prevWord && (Txt.isPrefixOf "https://" txt || Txt.isPrefixOf "http://" txt) ->
                case parseBareAutolink txt of
                    Just (safeUrl, urlTxt, afterAuto) ->
                        let consumed :: Int
                            consumed = Txt.length txt - Txt.length afterAuto
                        in  flushPending pending (InlineLink safeUrl [InlineText urlTxt] : go scan False (pos + consumed) "" afterAuto)
                    Nothing ->
                        flushPending pending (InlineText (Txt.singleton ch) : go scan True (pos + 1) "" rest)
            | ch == '!' && Txt.isPrefixOf "[" rest ->
                if IntSet.member (pos + 1) scan.unmatchedOpens
                    then flushPending pending (InlineText "!" : go scan False (pos + 1) "" rest)
                    else case parseBracketAndParen rest of
                        Just (altText, urlRaw, afterImg) ->
                            let consumed :: Int
                                consumed = Txt.length txt - Txt.length afterImg
                            in  case mkSafeUrl urlRaw of
                                    Just safeUrl -> flushPending pending (InlineImage safeUrl altText : go scan False (pos + consumed) "" afterImg)
                                    Nothing      -> flushPending pending (InlineText altText : go scan False (pos + consumed) "" afterImg)
                        Nothing ->
                            flushPending pending (InlineText "!" : go scan False (pos + 1) "" rest)
            | allowLinks && ch == '[' ->
                if IntSet.member pos scan.unmatchedOpens
                    then flushPending pending (InlineText "[" : go scan False (pos + 1) "" rest)
                    else case parseBracketAndParen txt of
                        Just (labelText, urlRaw, afterLink) ->
                            let consumed :: Int
                                consumed = Txt.length txt - Txt.length afterLink
                                labelNodes :: [MarkdownInline]
                                labelNodes = parseInlinesWith False labelText
                            in  case mkSafeUrl urlRaw of
                                    Just safeUrl -> flushPending pending (InlineLink safeUrl labelNodes : go scan False (pos + consumed) "" afterLink)
                                    Nothing      -> flushPending pending (labelNodes <> go scan False (pos + consumed) "" afterLink)
                        Nothing ->
                            flushPending pending (InlineText "[" : go scan False (pos + 1) "" rest)
            | Txt.isPrefixOf "***" txt ->
                flushPending pending (handleDelim scan pos "***" False (Txt.drop 3 txt) (\ inner -> InlineStrong [InlineEmph (parseInlinesWith allowLinks inner)]))
            | Txt.isPrefixOf "___" txt && not prevWord ->
                flushPending pending (handleDelim scan pos "___" True (Txt.drop 3 txt) (\ inner -> InlineStrong [InlineEmph (parseInlinesWith allowLinks inner)]))
            | Txt.isPrefixOf "**" txt ->
                flushPending pending (handleDelim scan pos "**" False (Txt.drop 2 txt) (InlineStrong . parseInlinesWith allowLinks))
            | Txt.isPrefixOf "__" txt && not prevWord ->
                flushPending pending (handleDelim scan pos "__" True (Txt.drop 2 txt) (InlineStrong . parseInlinesWith allowLinks))
            | Txt.isPrefixOf "~~" txt ->
                flushPending pending (handleDelim scan pos "~~" False (Txt.drop 2 txt) (InlineStrike . parseInlinesWith allowLinks))
            | ch == '*' ->
                flushPending pending (handleDelim scan pos "*" False rest (InlineEmph . parseInlinesWith allowLinks))
            | ch == '_' && not prevWord ->
                flushPending pending (handleDelim scan pos "_" True rest (InlineEmph . parseInlinesWith allowLinks))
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
                            let scan' = scan { noMoreCloseBouten = True }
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
                            let scan' = scan { noMoreCloseRubyAngle = True }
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
                                    let scan' = scan { noMoreCloseRubyAngle = True }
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
                            let scan' = scan { noMoreCloseBrace = True }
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
                        let scan' = scan { failedDelims = Set.insert delim scan.failedDelims }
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
                            then Just (stripCodePadding (Txt.concat (reverse acc1)), afterRun)
                            else findExactClosingTicks targetLen (run : acc1) afterRun

    stripCodePadding :: Text -> Text
    stripCodePadding raw
        | Txt.length raw >= 2
            && Txt.isPrefixOf " " raw
            && Txt.isSuffixOf " " raw
            && not (Txt.all (== ' ') raw) =
            Txt.drop 1 (Txt.dropEnd 1 raw)
        | otherwise = raw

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
        | otherwise      =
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
parseBracketAndParen :: Text -> Maybe (Text, Text, Text)
parseBracketAndParen txt = do
    afterOpenBracket <- Txt.stripPrefix "[" txt
    (label, afterCloseBracket) <- splitBalanced '[' ']' afterOpenBracket
    afterOpenParen <- Txt.stripPrefix "(" afterCloseBracket
    (rawInside, afterCloseParen) <- splitBalanced '(' ')' afterOpenParen
    destUrl <- extractLinkDestination rawInside
    Just (label, destUrl, afterCloseParen)

-- | リンク/画像の @(...)@ 内部からオプションのタイトル部 (@"title"@ / @'title'@ / @(title)@) を
-- 取り除いて URL 部分のみを抽出する。山括弧形式 (@<https://...>@) にも対応する。
extractLinkDestination :: Text -> Maybe Text
extractLinkDestination raw =
    let trimmed :: Text
        trimmed = Txt.strip raw
    in  case Txt.uncons trimmed of
            Nothing -> Nothing
            Just ('<', afterLt) ->
                let (dest, rest) = Txt.break (== '>') afterLt
                in  case Txt.uncons rest of
                        Just ('>', afterGt)
                            | isValidOptionalTitle (Txt.strip afterGt) -> Just dest
                        _ -> Nothing
            _ ->
                let (dest, rest) = Txt.break Char.isSpace trimmed
                    afterSpace :: Text
                    afterSpace = Txt.strip rest
                in  if Txt.null dest || not (isValidOptionalTitle afterSpace)
                        then Nothing
                        else Just dest
  where
    isValidOptionalTitle :: Text -> Bool
    isValidOptionalTitle t
        | Txt.null t                                                            = True
        | Txt.length t >= 2 && Txt.isPrefixOf "\"" t && Txt.isSuffixOf "\"" t   = True
        | Txt.length t >= 2 && Txt.isPrefixOf "'"  t && Txt.isSuffixOf "'"  t   = True
        | Txt.length t >= 2 && Txt.isPrefixOf "("  t && Txt.isSuffixOf ")"  t   = True
        | otherwise                                                             = False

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

stripUpTo3Spaces :: Text -> Text
stripUpTo3Spaces = go (0 :: Int)
  where
    go :: Int -> Text -> Text
    go n s
        | n >= 3    = s
        | otherwise = case Txt.uncons s of
            Just (' ', rest) -> go (n + 1) rest
            _                -> s

-- | プレビュー内フェンスドコードブロックへ言語ラベルおよびコピーボタンを付与するための設定。
data CodeBlockCopyConfig action = CodeBlockCopyConfig
    { copyLabel     :: !Text
      -- ^ コピーボタンの表示ラベル
    , copyAriaLabel :: !Text
      -- ^ コピーボタンの @aria-label@
    , onCopy        :: !(Text -> action)
      -- ^ コピー対象コード本文を受け取る Miso アクション生成関数
    }

-- | Markdown の @#...@ ページ内アンカーリンクを、見出し DOM @id@ 生成規約
-- ('slugifyHeading' + 'toHeadingAnchorId') に一致するよう正規化する。
-- パーセントエンコード済み UTF-8（例: @#%E7%AC%AC1%E7%AB%A0@, @#hello%20world@）や
-- 大文字小文字混在の既付与プレフィックス (@#TT-MD-H-...@) も安全に復元した上で正規化する。
-- 非アンカー URL や空フラグメント (@"#"@) はそのまま返す。
normalizeAnchorHref :: Text -> Text
normalizeAnchorHref rawHref = case Txt.stripPrefix "#" rawHref of
    Just frag | not (Txt.null frag) ->
        let decoded :: Text
            decoded = percentDecodeUtf8Lenient frag

            prefixLen :: Int
            prefixLen = Txt.length headingAnchorPrefix

            rawSlug :: Text
            rawSlug =
                if Txt.toLower (Txt.take prefixLen decoded) == headingAnchorPrefix
                    then Txt.drop prefixLen decoded
                    else decoded
        in  "#" <> toHeadingAnchorId (slugifyHeading rawSlug)
    _ -> rawHref

percentDecodeUtf8Lenient :: Text -> Text
percentDecodeUtf8Lenient raw
    | not (Txt.any (== '%') raw) = raw
    | otherwise =
        TxtEnc.decodeUtf8Lenient (BS.pack (decodeBytes (BS.unpack (TxtEnc.encodeUtf8 raw))))
  where
    decodeBytes :: [Word8] -> [Word8]
    decodeBytes [] = []
    decodeBytes (0x25 : hi : lo : rest)
        | Just h <- hexNibble hi
        , Just l <- hexNibble lo =
            (h * 16 + l) : decodeBytes rest
    decodeBytes (b : rest) = b : decodeBytes rest

    hexNibble :: Word8 -> Maybe Word8
    hexNibble w
        | w >= 0x30 && w <= 0x39 = Just (w - 0x30)
        | w >= 0x41 && w <= 0x46 = Just (w - 0x41 + 10)
        | w >= 0x61 && w <= 0x66 = Just (w - 0x61 + 10)
        | otherwise              = Nothing

-- | パース済み Markdown ブロック AST を安全な Miso 'View' ツリーへレンダリングする。
-- 各見出しへ決定的な @id@ アンカー属性を付与し、TOC リンクと一致させる。
renderMarkdownBlocks :: [MarkdownBlock] -> View context props model action
renderMarkdownBlocks = renderMarkdownBlocksWithCodeCopy Nothing

-- | コードブロックの言語ラベルおよびワンクリックコピー設定を指定して Markdown ブロック AST を描画する。
renderMarkdownBlocksWithCodeCopy ::
       Maybe (CodeBlockCopyConfig action)
    -> [MarkdownBlock]
    -> View context props model action
renderMarkdownBlocksWithCodeCopy mCopyCfg blocks =
    H.div_ [ HP.class_ "tt-md-preview" ] (fst (renderBlocksWithSlugs mCopyCfg False Set.empty blocks))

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

-- | プレビュー専用モード (@ModePreview@) 内検索の検索条件と現在アクティブな一致番号 (1 始まり)。
data PreviewSearchSpec = PreviewSearchSpec
    { psQuery         :: !Text
      -- ^ 検索語文字列 (空文字なら検索無効)
    , psCaseSensitive :: !Bool
      -- ^ 大文字・小文字を区別するか
    , psWholeWord     :: !Bool
      -- ^ 単語単位一致を有効にするか
    , psActiveMatch   :: !Int
      -- ^ 現在強調表示する一致番号 (1 始まり、0 は未選択)
    } deriving (Eq)

-- | プレビュー専用モード内検索の集計結果。
data PreviewSearchResult = PreviewSearchResult
    { psMatchCount     :: !Int
      -- ^ 検出された一致件数 (上限 'maxPreviewSearchMatches')
    , psMatchCapped    :: !Bool
      -- ^ 上限 'maxPreviewSearchMatches' を超える一致が存在したか
    , psActiveBlockIdx :: !(Maybe Int)
      -- ^ 'psActiveMatch' を含むトップレベルブロックの 0 始まりインデックス (250 ブロック制限の自動拡張用)
    } deriving (Eq)

-- | プレビュー内検索でハイライト・計上する一致件数の上限。
maxPreviewSearchMatches :: Int
maxPreviewSearchMatches = 1000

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
-- @mSearch@ が 'Nothing' または空クエリ時はハイライト走査を行わず通常の描画経路を通る。
renderLocatedMarkdownBlocksWithSearch ::
       Maybe (CodeBlockCopyConfig action)
    -> Bool
    -> Maybe PreviewSearchSpec
    -> [LocatedMarkdownBlock]
    -> View context props model action
renderLocatedMarkdownBlocksWithSearch mCopyCfg useTcy mSearch locatedBlocks =
    let activeSearch :: Maybe PreviewSearchSpec
        activeSearch = case mSearch of
            Just spec | not (Txt.null spec.psQuery) -> Just spec
            _                                       -> Nothing
    in  H.div_
            [ HP.class_ (if useTcy then "tt-md-preview tt-md-preview-vertical" else "tt-md-preview") ]
            ( case activeSearch of
                Nothing   -> fst (renderLocatedBlocksWithSlugs mCopyCfg useTcy Set.empty locatedBlocks)
                Just spec -> fst3 (renderLocatedBlocksWithSearch mCopyCfg useTcy spec Set.empty 0 locatedBlocks)
            )
  where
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
        MdHeading _ inlines      -> countInlinesMatches spec cnt capped inlines
        MdParagraph inlines      -> countInlinesMatches spec cnt capped inlines
        MdCodeBlock _ codeBody   -> countTextMatches spec cnt capped codeBody
        MdBlockQuote innerBlocks -> countBlocksMatches spec cnt capped innerBlocks
        MdUnorderedList items    -> countListItemsMatches spec cnt capped items
        MdOrderedList _ items    -> countListItemsMatches spec cnt capped items
        MdTable _ headers rows   ->
            let (c1, cap1) = countCellsMatches spec cnt capped headers
            in  countRowsMatches spec c1 cap1 rows
        MdThematicBreak          -> (cnt, capped)
  where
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
                InlineText t          -> countTextMatches spec cnt capped t
                InlineCode c          -> countTextMatches spec cnt capped c
                InlineEmph xs         -> countInlinesMatches spec cnt capped xs
                InlineStrong xs       -> countInlinesMatches spec cnt capped xs
                InlineStrike xs       -> countInlinesMatches spec cnt capped xs
                InlineLink _ xs       -> countInlinesMatches spec cnt capped xs
                InlineImage _ _       -> (cnt, capped)
                InlineRuby base readT ->
                    let (cb, capb) = countTextMatches spec cnt capped base
                    in  countTextMatches spec cb capb readT
                InlineBouten body     -> countTextMatches spec cnt capped body
                InlineSoftBreak       -> (cnt, capped)
                InlineHardBreak       -> (cnt, capped)
        in  countInlinesMatches spec c1 cap1 rest

renderLocatedBlocksWithSearch ::
       Maybe (CodeBlockCopyConfig action)
    -> Bool
    -> PreviewSearchSpec
    -> Set Text
    -> Int
    -> [LocatedMarkdownBlock]
    -> ([View context props model action], Set Text, Int)
renderLocatedBlocksWithSearch _ _ _ used !cnt [] = ([], used, cnt)
renderLocatedBlocksWithSearch mCopyCfg useTcy spec used !cnt (lb : lbs) =
    let (v, used1, cnt1) = renderBlockWithSearch mCopyCfg useTcy spec (sourceLineAttrs lb.startLine lb.endLine) used cnt lb.block
        (vs, used2, cnt2) = renderLocatedBlocksWithSearch mCopyCfg useTcy spec used1 cnt1 lbs
    in  (v : vs, used2, cnt2)

renderBlocksWithSearch ::
       Maybe (CodeBlockCopyConfig action)
    -> Bool
    -> PreviewSearchSpec
    -> Set Text
    -> Int
    -> [MarkdownBlock]
    -> ([View context props model action], Set Text, Int)
renderBlocksWithSearch _ _ _ used !cnt [] = ([], used, cnt)
renderBlocksWithSearch mCopyCfg useTcy spec used !cnt (b : bs) =
    let (v, used1, cnt1) = renderBlockWithSearch mCopyCfg useTcy spec [] used cnt b
        (vs, used2, cnt2) = renderBlocksWithSearch mCopyCfg useTcy spec used1 cnt1 bs
    in  (v : vs, used2, cnt2)

renderBlockWithSearch ::
       forall context props model action.
       Maybe (CodeBlockCopyConfig action)
    -> Bool
    -> PreviewSearchSpec
    -> [Attribute model action]
    -> Set Text
    -> Int
    -> MarkdownBlock
    -> (View context props model action, Set Text, Int)
renderBlockWithSearch _ useTcy spec extraAttrs used !cnt (MdHeading level inlines) =
    let (uniqueSlug, nextUsed) = assignUniqueSlug used (inlinesPlainText inlines)
        headingAttrs :: [Attribute model action]
        headingAttrs = HP.id_ (ms (toHeadingAnchorId uniqueSlug)) : extraAttrs
        (children, nextCnt) = renderInlinesWithSearch useTcy False spec cnt inlines
        viewNode :: View context props model action
        viewNode = case level of
            1 -> H.h1_ headingAttrs children
            2 -> H.h2_ headingAttrs children
            3 -> H.h3_ headingAttrs children
            4 -> H.h4_ headingAttrs children
            5 -> H.h5_ headingAttrs children
            _ -> H.h6_ headingAttrs children
    in  (viewNode, nextUsed, nextCnt)
renderBlockWithSearch _ useTcy spec extraAttrs used !cnt (MdParagraph inlines) =
    let (children, nextCnt) = renderInlinesWithSearch useTcy False spec cnt inlines
    in  (H.p_ extraAttrs children, used, nextCnt)
renderBlockWithSearch mCopyCfg _ spec extraAttrs used !cnt (MdCodeBlock mLang codeBody) =
    let codeAttrs :: [Attribute model action]
        codeAttrs = case mLang of
            Nothing   -> []
            Just lang -> [ HP.class_ (ms ("language-" <> lang)) ]
        (codeNodes, nextCnt) = renderTextWithSearch False spec cnt codeBody
        preNode :: [Attribute model action] -> View context props model action
        preNode preAttrs =
            H.pre_ (HP.class_ "tt-md-pre" : preAttrs)
                [ H.code_ codeAttrs codeNodes ]
        node :: View context props model action
        node = case mCopyCfg of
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
renderBlockWithSearch mCopyCfg useTcy spec extraAttrs used !cnt (MdBlockQuote innerBlocks) =
    let (innerViews, nextUsed, nextCnt) = renderBlocksWithSearch mCopyCfg useTcy spec used cnt innerBlocks
    in  (H.blockquote_ (HP.class_ "tt-md-quote" : extraAttrs) innerViews, nextUsed, nextCnt)
renderBlockWithSearch mCopyCfg useTcy spec extraAttrs used !cnt (MdUnorderedList items) =
    let (itemViews, nextCnt) = renderListItemsWithSearch mCopyCfg useTcy spec cnt items
    in  (H.ul_ (HP.class_ "tt-md-list" : extraAttrs) itemViews, used, nextCnt)
renderBlockWithSearch mCopyCfg useTcy spec extraAttrs used !cnt (MdOrderedList startNum items) =
    let listAttrs :: [Attribute model action]
        listAttrs =
            (HP.class_ "tt-md-list" : extraAttrs)
                <> [ MP.textProp "start" (ms (Txt.pack (show startNum))) | startNum /= 1 ]
        (itemViews, nextCnt) = renderListItemsWithSearch mCopyCfg useTcy spec cnt items
    in  (H.ol_ listAttrs itemViews, used, nextCnt)
renderBlockWithSearch _ _ spec extraAttrs used !cnt (MdTable aligns headers rows) =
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
        let (cellViews, c1) = renderInlinesWithSearch False False spec c cell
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
        let (cellViews, c1) = renderInlinesWithSearch False False spec c cell
            (moreViews, c2) = renderBodyCells als c1 rest
        in  (H.td_ (tableAlignClassAttr al) cellViews : moreViews, c2)

    tableAlignClassAttr :: TableAlign -> [Attribute model action]
    tableAlignClassAttr AlignDefault = []
    tableAlignClassAttr AlignLeft    = [ HP.class_ "tt-md-align-left" ]
    tableAlignClassAttr AlignCenter  = [ HP.class_ "tt-md-align-center" ]
    tableAlignClassAttr AlignRight   = [ HP.class_ "tt-md-align-right" ]
renderBlockWithSearch _ _ _ extraAttrs used !cnt MdThematicBreak =
    (H.hr_ (HP.class_ "tt-md-hr" : extraAttrs), used, cnt)

renderListItemsWithSearch ::
       forall context props model action.
       Maybe (CodeBlockCopyConfig action)
    -> Bool
    -> PreviewSearchSpec
    -> Int
    -> [ListItem]
    -> ([View context props model action], Int)
renderListItemsWithSearch _ _ _ !cnt [] = ([], cnt)
renderListItemsWithSearch mCopyCfg useTcy spec !cnt (item : rest) =
    let (inlineViews, c1) = renderInlinesWithSearch useTcy False spec cnt item.content
        (childViews, _, c2) = renderBlocksWithSearch mCopyCfg useTcy spec Set.empty c1 item.children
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
                        ( H.input_
                            [ HP.type_ "checkbox"
                            , HP.class_ (ms (taskBoxClassName isDone))
                            , HP.checked_ isDone
                            , HP.disabled_
                            ]
                        : (contentViews <> childViews)
                        )
        (moreNodes, c3) = renderListItemsWithSearch mCopyCfg useTcy spec c2 rest
    in  (itemNode : moreNodes, c3)

renderInlinesWithSearch ::
       Bool
    -> Bool
    -> PreviewSearchSpec
    -> Int
    -> [MarkdownInline]
    -> ([View context props model action], Int)
renderInlinesWithSearch _ _ _ !cnt [] = ([], cnt)
renderInlinesWithSearch useTcy insideLink spec !cnt (inl : rest) =
    let (views, c1) = renderInlineOneWithSearch useTcy insideLink spec cnt inl
        (moreViews, c2) = renderInlinesWithSearch useTcy insideLink spec c1 rest
    in  (views <> moreViews, c2)

renderInlineOneWithSearch ::
       Bool
    -> Bool
    -> PreviewSearchSpec
    -> Int
    -> MarkdownInline
    -> ([View context props model action], Int)
renderInlineOneWithSearch useTcy _ spec !cnt (InlineText txt) =
    renderTextWithSearch useTcy spec cnt txt
renderInlineOneWithSearch _ _ spec !cnt (InlineCode codeText) =
    let (nodes, c1) = renderTextWithSearch False spec cnt codeText
    in  ([ H.code_ [ HP.class_ "tt-md-inline-code" ] nodes ], c1)
renderInlineOneWithSearch useTcy insideLink spec !cnt (InlineEmph inlines) =
    let (nodes, c1) = renderInlinesWithSearch useTcy insideLink spec cnt inlines
    in  ([ H.em_ [] nodes ], c1)
renderInlineOneWithSearch useTcy insideLink spec !cnt (InlineStrong inlines) =
    let (nodes, c1) = renderInlinesWithSearch useTcy insideLink spec cnt inlines
    in  ([ H.strong_ [] nodes ], c1)
renderInlineOneWithSearch useTcy insideLink spec !cnt (InlineStrike inlines) =
    let (nodes, c1) = renderInlinesWithSearch useTcy insideLink spec cnt inlines
    in  ([ H.del_ [] nodes ], c1)
renderInlineOneWithSearch useTcy _ spec !cnt (InlineLink safeUrl labelInlines) =
    let rawHref :: Text
        rawHref = toText safeUrl
        hrefTxt :: Text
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
        (nodes, c1) = renderInlinesWithSearch useTcy True spec cnt labelInlines
    in  ([ H.a_ ([ HP.href_ (ms hrefTxt) ] <> linkTargetAttrs) nodes ], c1)
renderInlineOneWithSearch useTcy insideLink _ !cnt img@(InlineImage _ _) =
    ([ renderInlineWith useTcy insideLink img ], cnt)
renderInlineOneWithSearch useTcy _ spec !cnt (InlineRuby base reading) =
    let (baseNodes, c1)    = renderTextWithSearch useTcy spec cnt base
        (readingNodes, c2) = renderTextWithSearch False spec c1 reading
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
renderInlineOneWithSearch useTcy _ spec !cnt (InlineBouten body) =
    let (nodes, c1) = renderTextWithSearch useTcy spec cnt body
    in  ([ H.span_ [ HP.class_ "tt-md-bouten" ] nodes ], c1)
renderInlineOneWithSearch _ _ _ !cnt InlineSoftBreak =
    ([ text " " ], cnt)
renderInlineOneWithSearch _ _ _ !cnt InlineHardBreak =
    ([ H.br_ [] ], cnt)

renderTextWithSearch ::
       Bool
    -> PreviewSearchSpec
    -> Int
    -> Text
    -> ([View context props model action], Int)
renderTextWithSearch useTcy spec !cnt rawTxt =
    let (segs, nextCnt, _) = splitPreviewTextMatches spec cnt rawTxt
    in  (concatMap renderSeg segs, nextCnt)
  where
    renderPlain :: Text -> [View context props model action]
    renderPlain chunk
        | not useTcy = [ text (ms chunk) ]
        | otherwise  = map renderTcyPart (splitTateChuYoko chunk)

    renderTcyPart :: (Bool, Text) -> View context props model action
    renderTcyPart (True, chunk)  = H.span_ [ HP.class_ "tt-md-tcy" ] [ text (ms chunk) ]
    renderTcyPart (False, chunk) = text (ms chunk)

    renderSeg :: (Maybe Int, Text) -> [View context props model action]
    renderSeg (Nothing, chunk) = renderPlain chunk
    renderSeg (Just idx, hit) =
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
        in  [ H.mark_ markAttrs (renderPlain hit) ]

-- | Markdown テキストを直接安全な Miso 'View' へレンダリングする。
renderMarkdownView :: Text -> View context props model action
renderMarkdownView = renderMarkdownBlocks . parseMarkdown

sourceLineAttrs :: Int -> Int -> [Attribute model action]
sourceLineAttrs startLn endLn =
    let safeStart :: Int
        safeStart = max 1 startLn

        safeEnd :: Int
        safeEnd = max safeStart endLn
    in  [ MP.textProp "data-source-line" (ms (Txt.pack (show safeStart)))
        , MP.textProp "data-source-line-end" (ms (Txt.pack (show safeEnd)))
        ]

renderLocatedBlocksWithSlugs ::
       Maybe (CodeBlockCopyConfig action)
    -> Bool
    -> Set Text
    -> [LocatedMarkdownBlock]
    -> ([View context props model action], Set Text)
renderLocatedBlocksWithSlugs _ _ used [] = ([], used)
renderLocatedBlocksWithSlugs mCopyCfg useTcy used (lb : lbs) =
    let (v, used1) = renderBlockWithSlugs mCopyCfg useTcy (sourceLineAttrs lb.startLine lb.endLine) used lb.block
        (vs, used2) = renderLocatedBlocksWithSlugs mCopyCfg useTcy used1 lbs
    in  (v : vs, used2)

renderBlocksWithSlugs ::
       Maybe (CodeBlockCopyConfig action)
    -> Bool
    -> Set Text
    -> [MarkdownBlock]
    -> ([View context props model action], Set Text)
renderBlocksWithSlugs _ _ used [] = ([], used)
renderBlocksWithSlugs mCopyCfg useTcy used (b : bs) =
    let (v, used1) = renderBlockWithSlugs mCopyCfg useTcy [] used b
        (vs, used2) = renderBlocksWithSlugs mCopyCfg useTcy used1 bs
    in  (v : vs, used2)

renderBlockWithSlugs ::
       forall context props model action.
       Maybe (CodeBlockCopyConfig action)
    -> Bool
    -> [Attribute model action]
    -> Set Text
    -> MarkdownBlock
    -> (View context props model action, Set Text)
renderBlockWithSlugs _ useTcy extraAttrs used (MdHeading level inlines) =
    let (uniqueSlug, nextUsed) = assignUniqueSlug used (inlinesPlainText inlines)

        headingAttrs :: [Attribute model action]
        headingAttrs = HP.id_ (ms (toHeadingAnchorId uniqueSlug)) : extraAttrs

        children :: [View context props model action]
        children = concatMap (renderInlineViews useTcy False) inlines

        viewNode :: View context props model action
        viewNode = case level of
            1 -> H.h1_ headingAttrs children
            2 -> H.h2_ headingAttrs children
            3 -> H.h3_ headingAttrs children
            4 -> H.h4_ headingAttrs children
            5 -> H.h5_ headingAttrs children
            _ -> H.h6_ headingAttrs children
    in  (viewNode, nextUsed)
renderBlockWithSlugs mCopyCfg useTcy extraAttrs used (MdBlockQuote innerBlocks) =
    let (innerViews, nextUsed) = renderBlocksWithSlugs mCopyCfg useTcy used innerBlocks
    in  (H.blockquote_ (HP.class_ "tt-md-quote" : extraAttrs) innerViews, nextUsed)
renderBlockWithSlugs mCopyCfg useTcy extraAttrs used other =
    (renderBlock mCopyCfg useTcy extraAttrs other, used)

-- | パース済みインライン AST リストからプレーンな表示テキストを抽出する。
-- 'TamaTsuzura.Common.Text.stripInlineMarkdownForSlug' と同一の文字列を返し、
-- プレビュー見出し DOM @id@ と TOC アンカーリンクの一致を保証する。
inlinesPlainText :: [MarkdownInline] -> Text
inlinesPlainText = Txt.concat . map go
  where
    go :: MarkdownInline -> Text
    go (InlineText t)        = t
    go (InlineCode t)        = t
    go (InlineEmph xs)       = inlinesPlainText xs
    go (InlineStrong xs)     = inlinesPlainText xs
    go (InlineStrike xs)     = inlinesPlainText xs
    go (InlineLink _ xs)     = inlinesPlainText xs
    go (InlineImage _ alt)   = alt
    go (InlineRuby base _)   = base
    go (InlineBouten body)   = body
    go InlineSoftBreak       = " "
    go InlineHardBreak       = " "

renderBlock ::
       forall context props model action.
       Maybe (CodeBlockCopyConfig action)
    -> Bool
    -> [Attribute model action]
    -> MarkdownBlock
    -> View context props model action
renderBlock mCopyCfg useTcy extraAttrs (MdHeading level inlines) =
    fst (renderBlockWithSlugs mCopyCfg useTcy extraAttrs Set.empty (MdHeading level inlines))
renderBlock _ useTcy extraAttrs (MdParagraph inlines) =
    H.p_ extraAttrs (concatMap (renderInlineViews useTcy False) inlines)
renderBlock mCopyCfg _ extraAttrs (MdCodeBlock mLang codeBody) =
    let codeAttrs :: [Attribute model action]
        codeAttrs = case mLang of
            Nothing   -> []
            Just lang -> [ HP.class_ (ms ("language-" <> lang)) ]

        preNode :: [Attribute model action] -> View context props model action
        preNode preAttrs =
            H.pre_ (HP.class_ "tt-md-pre" : preAttrs)
                [ H.code_ codeAttrs [ text (ms codeBody) ] ]
    in  case mCopyCfg of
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
renderBlock mCopyCfg useTcy extraAttrs (MdBlockQuote innerBlocks) =
    H.blockquote_ (HP.class_ "tt-md-quote" : extraAttrs) (map (renderBlock mCopyCfg useTcy []) innerBlocks)
renderBlock mCopyCfg useTcy extraAttrs (MdUnorderedList items) =
    H.ul_ (HP.class_ "tt-md-list" : extraAttrs) (map (renderListItem mCopyCfg useTcy) items)
renderBlock mCopyCfg useTcy extraAttrs (MdOrderedList startNum items) =
    let listAttrs :: [Attribute model action]
        listAttrs =
            (HP.class_ "tt-md-list" : extraAttrs)
                <> [ MP.textProp "start" (ms (Txt.pack (show startNum))) | startNum /= 1 ]
    in  H.ol_ listAttrs (map (renderListItem mCopyCfg useTcy) items)
renderBlock _ _ extraAttrs (MdTable aligns headers rows) =
    H.div_ (HP.class_ "tt-md-table-wrap" : extraAttrs)
        [ H.table_ [ HP.class_ "tt-md-table" ]
            [ H.thead_ []
                [ H.tr_ [] (zipWith renderHeaderCell paddedAligns headers) ]
            , H.tbody_ []
                (map (renderBodyRow paddedAligns) rows)
            ]
        ]
  where
    paddedAligns :: [TableAlign]
    paddedAligns = aligns <> repeat AlignDefault

    renderHeaderCell :: TableAlign -> [MarkdownInline] -> View context props model action
    renderHeaderCell align cellInlines =
        H.th_ (alignClassAttr align) (concatMap (renderInlineViews False False) cellInlines)

    renderBodyRow :: [TableAlign] -> [[MarkdownInline]] -> View context props model action
    renderBodyRow colAligns cells =
        H.tr_ [] (zipWith renderBodyCell colAligns cells)

    renderBodyCell :: TableAlign -> [MarkdownInline] -> View context props model action
    renderBodyCell align cellInlines =
        H.td_ (alignClassAttr align) (concatMap (renderInlineViews False False) cellInlines)

    alignClassAttr :: TableAlign -> [Attribute model action]
    alignClassAttr AlignDefault = []
    alignClassAttr AlignLeft    = [ HP.class_ "tt-md-align-left" ]
    alignClassAttr AlignCenter  = [ HP.class_ "tt-md-align-center" ]
    alignClassAttr AlignRight   = [ HP.class_ "tt-md-align-right" ]
renderBlock _ _ extraAttrs MdThematicBreak =
    H.hr_ (HP.class_ "tt-md-hr" : extraAttrs)

-- | タスクリスト項目要素に付与する CSS クラス名（チェック状態で分離）。
taskItemClassName :: Bool -> Text
taskItemClassName True  = "tt-md-task-item tt-md-task-item-checked"
taskItemClassName False = "tt-md-task-item tt-md-task-item-unchecked"

-- | タスクリストのチェックボックス要素に付与する CSS クラス名（チェック状態で分離）。
taskBoxClassName :: Bool -> Text
taskBoxClassName True  = "tt-md-task-box tt-md-task-box-checked"
taskBoxClassName False = "tt-md-task-box tt-md-task-box-unchecked"

renderListItem ::
       forall context props model action.
       Maybe (CodeBlockCopyConfig action)
    -> Bool
    -> ListItem
    -> View context props model action
renderListItem mCopyCfg useTcy item =
    let inlineViews :: [View context props model action]
        inlineViews = concatMap (renderInlineViews useTcy False) item.content

        childViews :: [View context props model action]
        childViews = map (renderBlock mCopyCfg useTcy []) item.children
    in  case item.taskChecked of
            Nothing ->
                H.li_ [] (inlineViews <> childViews)
            Just isDone ->
                let contentViews :: [View context props model action]
                    contentViews =
                        [ H.span_ [ HP.class_ "tt-md-task-text" ] inlineViews
                        | not (null inlineViews)
                        ]
                in  H.li_ [ HP.class_ (ms (taskItemClassName isDone)) ]
                        ( H.input_
                            [ HP.type_ "checkbox"
                            , HP.class_ (ms (taskBoxClassName isDone))
                            , HP.checked_ isDone
                            , HP.disabled_
                            ]
                        : (contentViews <> childViews)
                        )

renderInlineViews :: Bool -> Bool -> MarkdownInline -> [View context props model action]
renderInlineViews useTcy _ (InlineText txt)
    | not useTcy = [ text (ms txt) ]
    | otherwise  = map renderTcyPart (splitTateChuYoko txt)
  where
    renderTcyPart :: (Bool, Text) -> View context props model action
    renderTcyPart (True, chunk)  = H.span_ [ HP.class_ "tt-md-tcy" ] [ text (ms chunk) ]
    renderTcyPart (False, chunk) = text (ms chunk)
renderInlineViews useTcy insideLink other =
    [ renderInlineWith useTcy insideLink other ]

renderInlineWith :: Bool -> Bool -> MarkdownInline -> View context props model action
renderInlineWith _ _ (InlineText txt) =
    text (ms txt)
renderInlineWith _ _ (InlineCode codeText) =
    H.code_ [ HP.class_ "tt-md-inline-code" ] [ text (ms codeText) ]
renderInlineWith useTcy insideLink (InlineEmph inlines) =
    H.em_ [] (concatMap (renderInlineViews useTcy insideLink) inlines)
renderInlineWith useTcy insideLink (InlineStrong inlines) =
    H.strong_ [] (concatMap (renderInlineViews useTcy insideLink) inlines)
renderInlineWith useTcy insideLink (InlineStrike inlines) =
    H.del_ [] (concatMap (renderInlineViews useTcy insideLink) inlines)
renderInlineWith useTcy _ (InlineLink safeUrl labelInlines) =
    let rawHref :: Text
        rawHref = toText safeUrl

        hrefTxt :: Text
        hrefTxt = normalizeAnchorHref rawHref

        -- フラグメントアンカー (#...) と mailto: 以外はすべて別タブで開き、
        -- 相対パスリンクによる同一タブ SPA 離脱（未保存状態の喪失等）を防止する。
        openInNewTab :: Bool
        openInNewTab =
            not (Txt.isPrefixOf "#" hrefTxt)
                && not (Txt.isPrefixOf "mailto:" (Txt.toLower hrefTxt))

        linkTargetAttrs :: [Attribute model action]
        linkTargetAttrs =
            if openInNewTab
                then [ HP.target_ "_blank", HP.rel_ "noopener noreferrer" ]
                else []
    in  H.a_ ([ HP.href_ (ms hrefTxt) ] <> linkTargetAttrs) (concatMap (renderInlineViews useTcy True) labelInlines)
renderInlineWith _ insideLink (InlineImage safeUrl altText) =
    let srcTxt :: Text
        srcTxt = toText safeUrl

        imgNode :: View context props model action
        imgNode = H.img_
            [ HP.src_ (ms srcTxt)
            , HP.alt_ (ms altText)
            , HP.class_ "tt-md-img"
            , HP.loading_ "lazy"
            , MP.textProp "referrerpolicy" "no-referrer"
            ]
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
renderInlineWith useTcy _ (InlineRuby base reading) =
    H.nodeHtml "ruby" [ HP.class_ "tt-md-ruby" ]
        ( (if useTcy then renderInlineViews True False (InlineText base) else [ text (ms base) ])
            <> [ H.nodeHtml "rp" [] [ text "（" ]
               , H.nodeHtml "rt" [] [ text (ms reading) ]
               , H.nodeHtml "rp" [] [ text "）" ]
               ]
        )
renderInlineWith useTcy _ (InlineBouten body) =
    H.span_ [ HP.class_ "tt-md-bouten" ]
        (if useTcy then renderInlineViews True False (InlineText body) else [ text (ms body) ])
renderInlineWith _ _ InlineSoftBreak =
    text " "
renderInlineWith _ _ InlineHardBreak =
    H.br_ []

isExternalUrl :: Text -> Bool
isExternalUrl url =
    Txt.isPrefixOf "http://" (Txt.toLower url)
        || Txt.isPrefixOf "https://" (Txt.toLower url)

-- | スタンドアロン HTML 出力時の傍点表現スタイル。
data HtmlBoutenStyle
    = HtmlBoutenCss
      -- ^ CSS @text-emphasis@ 付き @<span class="tt-md-bouten">@ で描画 (既定)
    | HtmlBoutenRubyDots
      -- ^ 傍点 CSS 非対応ビューア向けに 1 文字ずつ @<ruby>字<rp>（</rp><rt>・</rt><rp>）</rp></ruby>@ で描画
    | HtmlBoutenStrip
      -- ^ 傍点装飾を除去し本文テキストのみ描画
    deriving (Eq, Ord, Enum, Bounded)

-- | スタンドアロン HTML 出力時の書字方向レイアウト。
data HtmlWritingDirection
    = HtmlWritingHorizontal
      -- ^ 横書きレイアウト (既定)
    | HtmlWritingVertical
      -- ^ 縦書きレイアウト (@writing-mode: vertical-rl@・縦中横対応・日本語文芸向け)
    deriving (Eq, Ord, Enum, Bounded)

-- | 縦書き組版向けに、テキスト中の独立した 2 桁半角数字 (@00@〜@99@) および
-- 2 文字の感嘆符／疑問符 (@!!@, @!?, @?!@, @??@) を縦中横トークン (@True@) として O(n) 分割する。
-- 英字隣接 (@v12@, @12px@)・3 桁以上 (@2026@, @100@)・小数／桁区切り隣接 (@12.5@, @1,23@)・
-- 3 連以上の記号 (@!!!@) は誤って分割せず、@Txt.concat (map snd (splitTateChuYoko t)) == t@ を常に満たす。
splitTateChuYoko :: Text -> [(Bool, Text)]
splitTateChuYoko raw
    | Txt.null raw = []
    | otherwise    = coalescePlain (go Nothing Nothing [] raw)
  where
    isAsciiDigit :: Char -> Bool
    isAsciiDigit = Char.isDigit

    isAsciiAlpha :: Char -> Bool
    isAsciiAlpha c = Char.isAsciiUpper c || Char.isAsciiLower c

    isAsciiAlphaNum :: Char -> Bool
    isAsciiAlphaNum c = isAsciiDigit c || isAsciiAlpha c

    isBangQuest :: Char -> Bool
    isBangQuest c = c == '!' || c == '?'

    isTrigger :: Char -> Bool
    isTrigger c = isAsciiDigit c || isBangQuest c

    isNumSep :: Char -> Bool
    isNumSep c = c == '.' || c == ','

    lastTwoChars :: Maybe Char -> Maybe Char -> Text -> (Maybe Char, Maybe Char)
    lastTwoChars p2 p1 chunk = case Txt.unsnoc chunk of
        Nothing -> (p2, p1)
        Just (initChunk, c1) -> case Txt.unsnoc initChunk of
            Nothing        -> (p1, Just c1)
            Just (_, c2)   -> (Just c2, Just c1)

    go :: Maybe Char -> Maybe Char -> [(Bool, Text)] -> Text -> [(Bool, Text)]
    go prev2 prev1 acc remTxt
        | Txt.null remTxt = reverse acc
        | otherwise =
            let (plain, rest) = Txt.break isTrigger remTxt
                acc1 :: [(Bool, Text)]
                acc1 = if Txt.null plain then acc else (False, plain) : acc
                (p2, p1) = lastTwoChars prev2 prev1 plain
            in  case Txt.uncons rest of
                    Nothing -> reverse acc1
                    Just (ch, _)
                        | isAsciiDigit ch ->
                            let (digits, afterDigits) = Txt.span isAsciiDigit rest
                                prevBlocked :: Bool
                                prevBlocked = case p1 of
                                    Just c
                                        | isAsciiAlphaNum c -> True
                                        | isNumSep c        -> maybe False isAsciiDigit p2
                                    _ -> False
                                nextBlocked :: Bool
                                nextBlocked = case Txt.uncons afterDigits of
                                    Just (n1, afterN1)
                                        | isAsciiAlpha n1 -> True
                                        | isNumSep n1     -> maybe False (isAsciiDigit . fst) (Txt.uncons afterN1)
                                    _ -> False
                                isTcy :: Bool
                                isTcy = Txt.length digits == 2 && not prevBlocked && not nextBlocked
                                (np2, np1) = lastTwoChars p2 p1 digits
                            in  go np2 np1 ((isTcy, digits) : acc1) afterDigits
                        | otherwise ->
                            let (marks, afterMarks) = Txt.span isBangQuest rest
                                prevBlocked :: Bool
                                prevBlocked = maybe False isBangQuest p1
                                isTcy :: Bool
                                isTcy = Txt.length marks == 2 && not prevBlocked
                                (np2, np1) = lastTwoChars p2 p1 marks
                            in  go np2 np1 ((isTcy, marks) : acc1) afterMarks

    coalescePlain :: [(Bool, Text)] -> [(Bool, Text)]
    coalescePlain [] = []
    coalescePlain xs@(x : rest)
        | fst x     = x : coalescePlain rest
        | otherwise =
            let (plains, afterPlains) = break fst xs
            in  (False, Txt.concat (map snd plains)) : coalescePlain afterPlains

-- | HTML テキストノードおよび属性値向けに @&@, @<@, @>@, @"@, @'@ を厳格にエスケープする。
escapeHtmlText :: Text -> Text
escapeHtmlText = Txt.concatMap escapeChar
  where
    escapeChar :: Char -> Text
    escapeChar '&'  = "&amp;"
    escapeChar '<'  = "&lt;"
    escapeChar '>'  = "&gt;"
    escapeChar '"'  = "&quot;"
    escapeChar '\'' = "&#39;"
    escapeChar ch   = Txt.singleton ch

-- | コードブロック言語名クラス (@language-<lang>@) に安全な ASCII 文字のみを残す。
sanitizeHtmlLangClass :: Text -> Text
sanitizeHtmlLangClass =
    Txt.filter (\ ch -> (Char.isAscii ch && Char.isAlphaNum ch) || ch == '-' || ch == '_')

-- | パース済み Markdown ブロック AST を外部リソース依存のない安全なスタンドアロン HTML5 文書へシリアライズする。
-- テキスト・属性値・見出し ID・言語クラス名をすべて厳格にエスケープし、TOC アンカー ID をプレビューと一致させる。
renderStandaloneHtmlDocument :: Text -> HtmlBoutenStyle -> [MarkdownBlock] -> Text
renderStandaloneHtmlDocument docTitle boutenStyle =
    renderStandaloneHtmlDocumentWithLayout docTitle boutenStyle HtmlWritingHorizontal

-- | 書字方向（横書き／縦書き）を指定して Markdown ブロック AST を安全なスタンドアロン HTML5 文書へシリアライズする。
renderStandaloneHtmlDocumentWithLayout ::
       Text
    -> HtmlBoutenStyle
    -> HtmlWritingDirection
    -> [MarkdownBlock]
    -> Text
renderStandaloneHtmlDocumentWithLayout docTitle boutenStyle writingDir blocks =
    let useTcy :: Bool
        useTcy = writingDir == HtmlWritingVertical

        bodyHtml :: Text
        bodyHtml = Txt.concat (fst (renderHtmlBlocksWithSlugs boutenStyle useTcy Set.empty blocks))
    in  wrapStandaloneHtmlDocument writingDir docTitle bodyHtml

-- | プレーンテキスト文書内のルビ・傍点記法のみを解釈し、安全なスタンドアロン HTML5 文書へ変換する。
-- 空行で段落を分割し、段落内の改行は @<br>@ として保持する。
renderPlainTextAsHtmlDocument :: Text -> HtmlBoutenStyle -> Text -> Text
renderPlainTextAsHtmlDocument docTitle boutenStyle =
    renderPlainTextAsHtmlDocumentWithLayout docTitle boutenStyle HtmlWritingHorizontal

-- | 書字方向（横書き／縦書き）を指定してプレーンテキスト文書を安全なスタンドアロン HTML5 文書へ変換する。
renderPlainTextAsHtmlDocumentWithLayout ::
       Text
    -> HtmlBoutenStyle
    -> HtmlWritingDirection
    -> Text
    -> Text
renderPlainTextAsHtmlDocumentWithLayout docTitle boutenStyle writingDir rawBody =
    let useTcy :: Bool
        useTcy = writingDir == HtmlWritingVertical

        normalized :: Text
        normalized = Txt.replace "\r" "\n" (Txt.replace "\r\n" "\n" rawBody)

        paragraphs :: [[Text]]
        paragraphs = splitNonEmptyParagraphs (Txt.splitOn "\n" normalized)

        renderParagraph :: [Text] -> Text
        renderParagraph pLines =
            "<p>" <> Txt.intercalate "<br>\n" (map (renderPlainLineAsHtml boutenStyle useTcy) pLines) <> "</p>\n"

        bodyHtml :: Text
        bodyHtml = Txt.concat (map renderParagraph paragraphs)
    in  wrapStandaloneHtmlDocument writingDir docTitle bodyHtml
  where
    splitNonEmptyParagraphs :: [Text] -> [[Text]]
    splitNonEmptyParagraphs [] = []
    splitNonEmptyParagraphs ls =
        let restAfterBlanks :: [Text]
            restAfterBlanks = dropWhile (Txt.null . Txt.strip) ls
        in  case break (Txt.null . Txt.strip) restAfterBlanks of
                ([], _)        -> []
                (chunk, later) -> chunk : splitNonEmptyParagraphs later

escapeHtmlTextWithTcy :: Bool -> Text -> Text
escapeHtmlTextWithTcy False txt = escapeHtmlText txt
escapeHtmlTextWithTcy True  txt = Txt.concat (map renderPart (splitTateChuYoko txt))
  where
    renderPart :: (Bool, Text) -> Text
    renderPart (True, chunk)  = "<span class=\"tt-md-tcy\">" <> escapeHtmlText chunk <> "</span>"
    renderPart (False, chunk) = escapeHtmlText chunk

renderPlainLineAsHtml :: HtmlBoutenStyle -> Bool -> Text -> Text
renderPlainLineAsHtml boutenStyle useTcy src =
    Txt.concat (renderSegments (go False False False "" src))
  where
    flushPlain :: Text -> [Either Text Text] -> [Either Text Text]
    flushPlain pending restOut
        | Txt.null pending = restOut
        | otherwise        = Left pending : restOut

    renderSegments :: [Either Text Text] -> [Text]
    renderSegments [] = []
    renderSegments (Right htmlChunk : rest) =
        htmlChunk : renderSegments rest
    renderSegments segs =
        let (leftChunks, afterLefts) = collectLefts segs
            combinedPlain :: Text
            combinedPlain = Txt.concat leftChunks
        in  if Txt.null combinedPlain
                then renderSegments afterLefts
                else escapeHtmlTextWithTcy useTcy combinedPlain : renderSegments afterLefts

    collectLefts :: [Either Text Text] -> ([Text], [Either Text Text])
    collectLefts (Left t : rest) =
        let (ts, remSegs) = collectLefts rest
        in  (t : ts, remSegs)
    collectLefts other = ([], other)

    go :: Bool -> Bool -> Bool -> Text -> Text -> [Either Text Text]
    go _ _ _ pending txt | Txt.null txt = flushPlain pending []
    go noBouten noAngle noBrace pending txt = case Txt.uncons txt of
        Nothing -> flushPlain pending []
        Just ('\\', rest) ->
            case Txt.uncons rest of
                Just (ch, afterEsc) | isRubyEscapeChar ch || ch == '\\' || ch == '|' || ch == '{' || ch == '}' ->
                    flushPlain pending (Right (escapeHtmlText (Txt.singleton ch)) : go noBouten noAngle noBrace "" afterEsc)
                _ ->
                    flushPlain pending (Right "\\" : go noBouten noAngle noBrace "" rest)
        Just ('《', _)
            | Txt.isPrefixOf "《《" txt ->
                if noBouten
                    then flushPlain pending (Left "《《" : go True noAngle noBrace "" (Txt.drop 2 txt))
                    else case matchBoutenAt txt of
                        MatchFound body afterClose ->
                            flushPlain pending (Right (renderHtmlBouten boutenStyle useTcy body) : go noBouten noAngle noBrace "" afterClose)
                        MatchRejected ->
                            flushPlain pending (Left "《《" : go noBouten noAngle noBrace "" (Txt.drop 2 txt))
                        MatchUnclosedEof ->
                            flushPlain pending (Left "《《" : go True noAngle noBrace "" (Txt.drop 2 txt))
            | otherwise ->
                if noAngle
                    then flushPlain pending (Left "《" : go noBouten True noBrace "" (Txt.drop 1 txt))
                    else case matchKanjiShorthandRubyAt pending txt of
                        MatchFound (prefixBeforeKanji, kanjiBase, reading) afterClose ->
                            flushPlain prefixBeforeKanji (Right (renderHtmlRuby useTcy kanjiBase reading) : go noBouten noAngle noBrace "" afterClose)
                        MatchRejected ->
                            flushPlain pending (Left "《" : go noBouten noAngle noBrace "" (Txt.drop 1 txt))
                        MatchUnclosedEof ->
                            flushPlain pending (Left "《" : go noBouten True noBrace "" (Txt.drop 1 txt))
        Just (opener, restAfterOpener)
            | opener == '｜' || opener == '|' ->
                case matchAozoraEscapeAt txt of
                    Just (literalAngle, afterEsc) ->
                        flushPlain pending (Right (escapeHtmlText literalAngle) : go noBouten noAngle noBrace "" afterEsc)
                    Nothing
                        | noAngle ->
                            flushPlain pending (Left (Txt.singleton opener) : go noBouten True noBrace "" restAfterOpener)
                        | otherwise ->
                            case matchExplicitAozoraRubyAt txt of
                                MatchFound (base, reading) afterClose ->
                                    flushPlain pending (Right (renderHtmlRuby useTcy base reading) : go noBouten noAngle noBrace "" afterClose)
                                MatchRejected ->
                                    flushPlain pending (Left (Txt.singleton opener) : go noBouten noAngle noBrace "" restAfterOpener)
                                MatchUnclosedEof ->
                                    flushPlain pending (Left (Txt.singleton opener) : go noBouten True noBrace "" restAfterOpener)
        Just ('{', restAfterBrace) ->
            if noBrace
                then flushPlain pending (Left "{" : go noBouten noAngle True "" restAfterBrace)
                else case matchBraceRubyAt txt of
                    MatchFound (base, reading) afterClose ->
                        flushPlain pending (Right (renderHtmlRuby useTcy base reading) : go noBouten noAngle noBrace "" afterClose)
                    MatchRejected ->
                        flushPlain pending (Left "{" : go noBouten noAngle noBrace "" restAfterBrace)
                    MatchUnclosedEof ->
                        flushPlain pending (Left "{" : go noBouten noAngle True "" restAfterBrace)
        Just (ch, rest) ->
            let (plain, remTxt) = Txt.break isPlainSpecial rest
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
                        in  Left flushHead : go noBouten noAngle noBrace keepTail remTxt
                    else
                        go noBouten noAngle noBrace nextPending remTxt

    isPlainSpecial :: Char -> Bool
    isPlainSpecial c = c == '\\' || c == '《' || c == '｜' || c == '|' || c == '{'

wrapStandaloneHtmlDocument :: HtmlWritingDirection -> Text -> Text -> Text
wrapStandaloneHtmlDocument writingDir docTitle bodyHtml =
    let safeTitle :: Text
        safeTitle = escapeHtmlText (if Txt.null (Txt.strip docTitle) then "Untitled" else Txt.strip docTitle)

        mainClass :: Text
        mainClass = case writingDir of
            HtmlWritingHorizontal -> "tt-md-preview"
            HtmlWritingVertical   -> "tt-md-preview tt-md-preview-vertical"

        standaloneTaskDarkVars :: Text
        standaloneTaskDarkVars =
            "--tt-task-checked-bg: #229144; --tt-task-checked-border: #2ea043; --tt-task-checked-mark: #ffffff; --tt-task-unchecked-bg: #111827; --tt-task-unchecked-border: #94a3b8; --tt-task-checked-text: #9ca3af;"

        standaloneTaskPrintVars :: Text
        standaloneTaskPrintVars =
            "--tt-task-checked-bg: #15803d; --tt-task-checked-border: #15803d; --tt-task-checked-mark: #ffffff; --tt-task-unchecked-bg: #ffffff; --tt-task-unchecked-border: #334155; --tt-task-checked-text: #475569;"

        standaloneTaskBoxCss :: [Text]
        standaloneTaskBoxCss =
            [ ".tt-md-task-box { box-sizing: border-box; -webkit-appearance: none; appearance: none; display: inline-block; position: relative; width: 1.12em; height: 1.12em; margin: 0 0.48rem 0 0; padding: 0; border: 2px solid var(--tt-task-unchecked-border); border-radius: 0.24em; background-color: var(--tt-task-unchecked-bg); font-size: inherit; line-height: 1; vertical-align: -0.18em; flex-shrink: 0; opacity: 1; cursor: default; -webkit-writing-mode: horizontal-tb; writing-mode: horizontal-tb; -webkit-print-color-adjust: exact; print-color-adjust: exact; }\n"
            , ".tt-md-task-box:disabled { opacity: 1; }\n"
            , ".tt-md-task-box::before { content: \"\"; position: absolute; top: 50%; left: 50%; width: 0.68em; height: 0.68em; transform: translate(-50%, -50%) scale(0); background-color: var(--tt-task-checked-mark); -webkit-clip-path: polygon(14% 48%, 2% 60%, 40% 96%, 98% 22%, 85% 10%, 39% 68%); clip-path: polygon(14% 48%, 2% 60%, 40% 96%, 98% 22%, 85% 10%, 39% 68%); -webkit-print-color-adjust: exact; print-color-adjust: exact; }\n"
            , ".tt-md-task-box:checked, .tt-md-task-box-checked { border-color: var(--tt-task-checked-border); background-color: var(--tt-task-checked-bg); }\n"
            , ".tt-md-task-box:checked::before, .tt-md-task-box-checked::before { transform: translate(-50%, -50%) scale(1); }\n"
            , ".tt-md-task-item-checked > .tt-md-task-text, .tt-md-task-item-checked > p { color: var(--tt-task-checked-text); }\n"
            , "@media (forced-colors: active) { .tt-md-task-box { forced-color-adjust: none; background-color: Canvas; border-color: CanvasText; } .tt-md-task-box:checked, .tt-md-task-box-checked { background-color: Highlight; border-color: Highlight; } .tt-md-task-box::before { background-color: HighlightText; } }\n"
            ]

        layoutCss :: [Text]
        layoutCss = case writingDir of
            HtmlWritingHorizontal ->
                [ "body { max-width: 48rem; margin: 2rem auto; padding: 0 1.25rem; line-height: 1.9; font-family: system-ui, -apple-system, sans-serif; color: #1f2937; background: #ffffff; }\n"
                , "h1, h2, h3, h4, h5, h6 { line-height: 1.4; margin-top: 1.6em; }\n"
                , "p { margin: 0.9em 0; }\n"
                , "ul, ol { padding-left: 1.5rem; margin: 0.5em 0; }\n"
                , "li > ul, li > ol { margin: 0.25em 0; }\n"
                , ".tt-md-task-item { list-style: none; margin-left: -1.2rem; }\n"
                , "li > ul > .tt-md-task-item, li > ol > .tt-md-task-item { margin-left: 0; }\n"
                , "pre { overflow-x: auto; padding: 0.85rem 1rem; border-radius: 6px; background: #f3f4f6; color: #1f2937; }\n"
                , "code { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 0.9em; padding: 0.1em 0.3em; border-radius: 4px; background: #f3f4f6; color: #334155; }\n"
                , "pre code { padding: 0; background: transparent; color: inherit; }\n"
                , "blockquote { margin: 1em 0; padding: 0.25rem 1rem; border-left: 3px solid #cbd5e1; color: #4b5563; }\n"
                , ".tt-md-table-wrap { overflow-x: auto; margin: 1em 0; }\n"
                , "table { border-collapse: collapse; width: 100%; }\n"
                , "th, td { border: 1px solid #d1d5db; padding: 0.45rem 0.65rem; }\n"
                , "img { max-width: 100%; height: auto; }\n"
                , ".tt-md-ruby { ruby-position: over; }\n"
                , ".tt-md-ruby rt { font-size: 0.58em; line-height: 1.1; }\n"
                , ".tt-md-bouten { -webkit-text-emphasis: filled dot; text-emphasis: filled dot; -webkit-text-emphasis-position: over right; text-emphasis-position: over right; -webkit-text-emphasis-color: currentColor; text-emphasis-color: currentColor; }\n"
                ]
                    <> standaloneTaskBoxCss
                    <> [ "@media (prefers-color-scheme: dark) { :root { " <> standaloneTaskDarkVars <> " } body { color: #e5e7eb; background: #111827; } a { color: #93c5fd; } pre, code { background: #1f2937; color: #e5e7eb; } blockquote { border-color: #4b5563; color: #d1d5db; } th, td { border-color: #374151; } }\n"
                       , "@media print { :root { color-scheme: light; " <> standaloneTaskPrintVars <> " } body { max-width: none; margin: 0; padding: 0; color: #000000; background: #ffffff; } a { color: #000000; text-decoration: underline; } blockquote { color: #1f2937; border-color: #9ca3af; } th, td { border-color: #d1d5db; } pre { background: #f8fafc; color: #000000; border: 1px solid #d1d5db; white-space: pre-wrap; word-break: break-word; overflow: visible; } code { background: #f3f4f6; color: #000000; } h1, h2, h3, h4, h5, h6 { break-after: avoid; page-break-after: avoid; } pre, blockquote, tr, img { break-inside: avoid; page-break-inside: avoid; } }\n"
                       ]
            HtmlWritingVertical ->
                [ "html { writing-mode: vertical-rl; -webkit-writing-mode: vertical-rl; text-orientation: mixed; height: 100%; }\n"
                , "body { margin: 0; padding: 2rem 2.25rem; box-sizing: border-box; height: 100dvh; line-height: 2.0; font-size: 17px; font-family: \"Hiragino Mincho ProN\", \"BIZ UDPMincho\", \"Yu Mincho\", \"Noto Serif JP\", Georgia, serif; color: #1f2937; background: #ffffff; overflow-x: auto; overflow-y: hidden; }\n"
                , ".tt-md-preview-vertical { max-height: 38rem; margin-block: 0; margin-inline: auto; }\n"
                , "h1, h2, h3, h4, h5, h6 { line-height: 1.5; margin: 0 1.4em 0 0.7em; }\n"
                , "h1 { border-left: 1px solid #cbd5e1; padding-left: 0.4em; }\n"
                , "p { margin: 0 0.9em; text-align: justify; }\n"
                , "ul, ol { padding-left: 0; padding-top: 1.5rem; margin: 0 0.55em; }\n"
                , "li > ul, li > ol { margin: 0 0.25em; }\n"
                , ".tt-md-task-item { list-style: none; margin-left: 0; margin-top: -1.2rem; }\n"
                , "li > ul > .tt-md-task-item, li > ol > .tt-md-task-item { margin-top: 0; }\n"
                , "pre { writing-mode: horizontal-tb; -webkit-writing-mode: horizontal-tb; max-width: min(38rem, 85vw); max-height: 100%; overflow: auto; padding: 0.85rem 1rem; margin: 0 1rem; border-radius: 6px; background: #f3f4f6; color: #1f2937; }\n"
                , "code { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 0.9em; padding: 0.15em 0.1em; border-radius: 4px; background: #f3f4f6; color: #334155; }\n"
                , "pre code { padding: 0; background: transparent; color: inherit; }\n"
                , "blockquote { margin: 0 1em; padding: 0.65rem 0.25rem 0.25rem; border-top: 3px solid #cbd5e1; color: #4b5563; }\n"
                , ".tt-md-table-wrap { writing-mode: horizontal-tb; -webkit-writing-mode: horizontal-tb; max-width: min(40rem, 85vw); max-height: 100%; overflow: auto; margin: 0 1rem; }\n"
                , "table { border-collapse: collapse; width: auto; min-width: 100%; }\n"
                , "th, td { border: 1px solid #d1d5db; padding: 0.45rem 0.65rem; }\n"
                , "hr { border: none; border-left: 1px solid #cbd5e1; width: 1px; height: auto; margin: 0 1.25rem; }\n"
                , "img { writing-mode: horizontal-tb; max-height: 100%; max-width: min(38rem, 85vw); object-fit: contain; }\n"
                , ".tt-md-ruby { ruby-position: over; }\n"
                , ".tt-md-ruby rt { font-size: 0.56em; line-height: 1.1; }\n"
                , ".tt-md-bouten { -webkit-text-emphasis: filled dot; text-emphasis: filled dot; -webkit-text-emphasis-position: over right; text-emphasis-position: over right; -webkit-text-emphasis-color: currentColor; text-emphasis-color: currentColor; }\n"
                , ".tt-md-tcy { -webkit-text-combine: horizontal; text-combine-upright: all; }\n"
                ]
                    <> standaloneTaskBoxCss
                    <> [ ".tt-md-task-box { margin: 0 0 0.48rem 0; vertical-align: middle; }\n"
                       , "@media (prefers-color-scheme: dark) { :root { " <> standaloneTaskDarkVars <> " } body { color: #e5e7eb; background: #111827; } a { color: #93c5fd; } h1 { border-color: #374151; } pre, code { background: #1f2937; color: #e5e7eb; } blockquote { border-color: #4b5563; color: #d1d5db; } th, td { border-color: #374151; } hr { border-color: #374151; } }\n"
                       , "@media print { :root { color-scheme: light; " <> standaloneTaskPrintVars <> " } html, body { height: auto; overflow: visible; padding: 0; color: #000000; background: #ffffff; } .tt-md-preview-vertical { max-height: none; } a { color: #000000; text-decoration: underline; } h1 { border-color: #cbd5e1; } blockquote { color: #1f2937; border-color: #9ca3af; } .tt-md-table-wrap { max-width: none; max-height: none; overflow: visible; } th, td { border-color: #d1d5db; } hr { border-color: #cbd5e1; } pre { background: #f8fafc; color: #000000; border: 1px solid #d1d5db; max-width: none; max-height: none; white-space: pre-wrap; word-break: break-word; overflow: visible; } code { background: #f3f4f6; color: #000000; } h1, h2, h3, h4, h5, h6 { break-after: avoid; page-break-after: avoid; } pre, blockquote, tr, img { break-inside: avoid; page-break-inside: avoid; } }\n"
                       ]
    in  Txt.concat
            ( [ "<!DOCTYPE html>\n<html lang=\"ja\">\n<head>\n<meta charset=\"utf-8\">\n"
              , "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n"
              , "<title>", safeTitle, "</title>\n"
              , "<style>\n"
              , ":root { color-scheme: light dark; --tt-task-checked-bg: #15803d; --tt-task-checked-border: #15803d; --tt-task-checked-mark: #ffffff; --tt-task-unchecked-bg: #ffffff; --tt-task-unchecked-border: #64748b; --tt-task-checked-text: #64748b; }\n"
              ]
                <> layoutCss
                <> [ "</style>\n</head>\n<body>\n<main class=\"", mainClass, "\">\n"
                   , bodyHtml
                   , "</main>\n</body>\n</html>\n"
                   ]
            )

renderHtmlRuby :: Bool -> Text -> Text -> Text
renderHtmlRuby useTcy base reading =
    "<ruby class=\"tt-md-ruby\">"
        <> escapeHtmlTextWithTcy useTcy base
        <> "<rp>（</rp><rt>"
        <> escapeHtmlText reading
        <> "</rt><rp>）</rp></ruby>"

renderHtmlBouten :: HtmlBoutenStyle -> Bool -> Text -> Text
renderHtmlBouten HtmlBoutenCss useTcy body =
    "<span class=\"tt-md-bouten\">" <> escapeHtmlTextWithTcy useTcy body <> "</span>"
renderHtmlBouten HtmlBoutenStrip useTcy body =
    escapeHtmlTextWithTcy useTcy body
renderHtmlBouten HtmlBoutenRubyDots _ body =
    Txt.concatMap renderChar body
  where
    renderChar :: Char -> Text
    renderChar ch
        | Char.isSpace ch = escapeHtmlText (Txt.singleton ch)
        | otherwise       = renderHtmlRuby False (Txt.singleton ch) "・"

renderHtmlBlocksWithSlugs :: HtmlBoutenStyle -> Bool -> Set Text -> [MarkdownBlock] -> ([Text], Set Text)
renderHtmlBlocksWithSlugs _ _ used [] = ([], used)
renderHtmlBlocksWithSlugs bStyle useTcy used (b : bs) =
    let (h, used1) = renderHtmlBlockWithSlugs bStyle useTcy used b
        (hs, used2) = renderHtmlBlocksWithSlugs bStyle useTcy used1 bs
    in  (h : hs, used2)

renderHtmlBlockWithSlugs :: HtmlBoutenStyle -> Bool -> Set Text -> MarkdownBlock -> (Text, Set Text)
renderHtmlBlockWithSlugs bStyle useTcy used (MdHeading level inlines) =
    let (uniqueSlug, nextUsed) = assignUniqueSlug used (inlinesPlainText inlines)
        safeId :: Text
        safeId = escapeHtmlText (toHeadingAnchorId uniqueSlug)
        tagNum :: Text
        tagNum = Txt.pack (show (max 1 (min 6 level)))
        inner :: Text
        inner = Txt.concat (map (renderHtmlInline bStyle useTcy) inlines)
    in  ("<h" <> tagNum <> " id=\"" <> safeId <> "\">" <> inner <> "</h" <> tagNum <> ">\n", nextUsed)
renderHtmlBlockWithSlugs bStyle useTcy used (MdBlockQuote innerBlocks) =
    let (innerHtmls, nextUsed) = renderHtmlBlocksWithSlugs bStyle useTcy used innerBlocks
    in  ("<blockquote>\n" <> Txt.concat innerHtmls <> "</blockquote>\n", nextUsed)
renderHtmlBlockWithSlugs bStyle useTcy used other =
    (renderHtmlBlock bStyle useTcy other, used)

renderHtmlBlock :: HtmlBoutenStyle -> Bool -> MarkdownBlock -> Text
renderHtmlBlock bStyle useTcy (MdHeading level inlines) =
    fst (renderHtmlBlockWithSlugs bStyle useTcy Set.empty (MdHeading level inlines))
renderHtmlBlock bStyle useTcy (MdParagraph inlines) =
    "<p>" <> Txt.concat (map (renderHtmlInline bStyle useTcy) inlines) <> "</p>\n"
renderHtmlBlock _ _ (MdCodeBlock mLang codeBody) =
    let langAttr :: Text
        langAttr = case fmap sanitizeHtmlLangClass mLang of
            Just cleaned | not (Txt.null cleaned) -> " class=\"language-" <> escapeHtmlText cleaned <> "\""
            _                                     -> ""
    in  "<pre><code" <> langAttr <> ">" <> escapeHtmlText codeBody <> "</code></pre>\n"
renderHtmlBlock bStyle useTcy (MdBlockQuote innerBlocks) =
    "<blockquote>\n" <> Txt.concat (map (renderHtmlBlock bStyle useTcy) innerBlocks) <> "</blockquote>\n"
renderHtmlBlock bStyle useTcy (MdUnorderedList items) =
    "<ul>\n" <> Txt.concat (map (renderHtmlListItem bStyle useTcy) items) <> "</ul>\n"
renderHtmlBlock bStyle useTcy (MdOrderedList startNum items) =
    let startAttr :: Text
        startAttr = if startNum /= 1 then " start=\"" <> Txt.pack (show startNum) <> "\"" else ""
    in  "<ol" <> startAttr <> ">\n" <> Txt.concat (map (renderHtmlListItem bStyle useTcy) items) <> "</ol>\n"
renderHtmlBlock bStyle _ (MdTable aligns headers rows) =
    let paddedAligns :: [TableAlign]
        paddedAligns = aligns <> repeat AlignDefault

        alignAttr :: TableAlign -> Text
        alignAttr AlignDefault = ""
        alignAttr AlignLeft    = " style=\"text-align:left\""
        alignAttr AlignCenter  = " style=\"text-align:center\""
        alignAttr AlignRight   = " style=\"text-align:right\""

        renderCell :: Text -> TableAlign -> [MarkdownInline] -> Text
        renderCell tag align cellInlines =
            "<" <> tag <> alignAttr align <> ">"
                <> Txt.concat (map (renderHtmlInline bStyle False) cellInlines)
                <> "</" <> tag <> ">"

        headerRow :: Text
        headerRow = "<tr>" <> Txt.concat (zipWith (renderCell "th") paddedAligns headers) <> "</tr>\n"

        bodyRows :: Text
        bodyRows = Txt.concat
            [ "<tr>" <> Txt.concat (zipWith (renderCell "td") paddedAligns rowCells) <> "</tr>\n"
            | rowCells <- rows
            ]
    in  "<div class=\"tt-md-table-wrap\">\n<table>\n<thead>\n" <> headerRow <> "</thead>\n<tbody>\n" <> bodyRows <> "</tbody>\n</table>\n</div>\n"
renderHtmlBlock _ _ MdThematicBreak =
    "<hr>\n"

renderHtmlListItem :: HtmlBoutenStyle -> Bool -> ListItem -> Text
renderHtmlListItem bStyle useTcy item =
    let inlinesHtml :: Text
        inlinesHtml = Txt.concat (map (renderHtmlInline bStyle useTcy) item.content)
        childrenHtml :: Text
        childrenHtml = Txt.concat (map (renderHtmlBlock bStyle useTcy) item.children)
    in  case item.taskChecked of
            Nothing ->
                "<li>" <> inlinesHtml <> childrenHtml <> "</li>\n"
            Just isDone ->
                let checkedAttr :: Text
                    checkedAttr = if isDone then " checked" else ""
                    textHtml :: Text
                    textHtml =
                        if Txt.null inlinesHtml
                            then ""
                            else "<span class=\"tt-md-task-text\">" <> inlinesHtml <> "</span>"
                in  "<li class=\"" <> taskItemClassName isDone <> "\">"
                        <> "<input type=\"checkbox\" class=\"" <> taskBoxClassName isDone <> "\"" <> checkedAttr <> " disabled>"
                        <> textHtml
                        <> childrenHtml
                        <> "</li>\n"

renderHtmlInline :: HtmlBoutenStyle -> Bool -> MarkdownInline -> Text
renderHtmlInline _ useTcy (InlineText txt) =
    escapeHtmlTextWithTcy useTcy txt
renderHtmlInline _ _ (InlineCode codeText) =
    "<code>" <> escapeHtmlText codeText <> "</code>"
renderHtmlInline bStyle useTcy (InlineEmph inlines) =
    "<em>" <> Txt.concat (map (renderHtmlInline bStyle useTcy) inlines) <> "</em>"
renderHtmlInline bStyle useTcy (InlineStrong inlines) =
    "<strong>" <> Txt.concat (map (renderHtmlInline bStyle useTcy) inlines) <> "</strong>"
renderHtmlInline bStyle useTcy (InlineStrike inlines) =
    "<del>" <> Txt.concat (map (renderHtmlInline bStyle useTcy) inlines) <> "</del>"
renderHtmlInline bStyle useTcy (InlineLink safeUrl labelInlines) =
    let rawHref :: Text
        rawHref = toText safeUrl
        hrefTxt :: Text
        hrefTxt = normalizeAnchorHref rawHref
        safeHref :: Text
        safeHref = escapeHtmlText hrefTxt
        targetAttrs :: Text
        targetAttrs =
            if not (Txt.isPrefixOf "#" hrefTxt) && not (Txt.isPrefixOf "mailto:" (Txt.toLower hrefTxt))
                then " target=\"_blank\" rel=\"noopener noreferrer\""
                else ""
    in  "<a href=\"" <> safeHref <> "\"" <> targetAttrs <> ">"
            <> Txt.concat (map (renderHtmlInline bStyle useTcy) labelInlines)
            <> "</a>"
renderHtmlInline _ _ (InlineImage safeUrl altText) =
    "<img src=\"" <> escapeHtmlText (toText safeUrl) <> "\" alt=\"" <> escapeHtmlText altText <> "\" referrerpolicy=\"no-referrer\">"
renderHtmlInline _ useTcy (InlineRuby base reading) =
    renderHtmlRuby useTcy base reading
renderHtmlInline bStyle useTcy (InlineBouten body) =
    renderHtmlBouten bStyle useTcy body
renderHtmlInline _ _ InlineSoftBreak =
    " "
renderHtmlInline _ _ InlineHardBreak =
    "<br>\n"

-- | パース済み Markdown AST を外部小説サイト投稿向けのプレーンテキストへ直接シリアライズする。
-- 見出し記号・強調・リンク URL 等の Markdown 装飾を除去しつつ、
-- 'MdCodeBlock' / 'InlineCode' 内部の記号は保護し、'InlineRuby' / 'InlineBouten' のみを
-- 指定 'RubyStyle' および 'BoutenConvertMode' へ変換する。
renderBlocksAsNovelPlainText :: RubyStyle -> BoutenConvertMode -> [MarkdownBlock] -> Text
renderBlocksAsNovelPlainText rubyStyle boutenMode blocks =
    let renderedBlocks :: [Text]
        renderedBlocks = filter (not . Txt.null) (map renderNovelBlock blocks)
    in  if null renderedBlocks
            then ""
            else Txt.intercalate "\n\n" renderedBlocks <> "\n"
  where
    renderNovelBlock :: MarkdownBlock -> Text
    renderNovelBlock (MdHeading _ inlines)      = renderNovelInlines inlines
    renderNovelBlock (MdParagraph inlines)      = renderNovelInlines inlines
    renderNovelBlock (MdCodeBlock _ codeBody)   = codeBody
    renderNovelBlock (MdBlockQuote innerBlocks) = Txt.intercalate "\n\n" (filter (not . Txt.null) (map renderNovelBlock innerBlocks))
    renderNovelBlock (MdUnorderedList items)    = Txt.intercalate "\n" (map renderNovelListItem items)
    renderNovelBlock (MdOrderedList _ items)    = Txt.intercalate "\n" (map renderNovelListItem items)
    renderNovelBlock (MdTable _ headers rows)   =
        let renderRow :: [[MarkdownInline]] -> Text
            renderRow cells = Txt.intercalate "\t" (map renderNovelInlines cells)
        in  Txt.intercalate "\n" (renderRow headers : map renderRow rows)
    renderNovelBlock MdThematicBreak            = "―――"

    renderNovelListItem :: ListItem -> Text
    renderNovelListItem item =
        let mainTxt :: Text
            mainTxt = renderNovelInlines item.content
            childTxt :: Text
            childTxt = Txt.intercalate "\n" (filter (not . Txt.null) (map renderNovelBlock item.children))
        in  if Txt.null mainTxt
                then childTxt
                else if Txt.null childTxt
                    then mainTxt
                    else mainTxt <> "\n" <> childTxt

    isAozoraFamily :: Bool
    isAozoraFamily = case rubyStyle of
        RubyMarkdownBrace -> False
        _                 -> True

    updateOpenPipeForRaw :: Bool -> Text -> Bool
    updateOpenPipeForRaw = Txt.foldl' stepPipe
      where
        stepPipe :: Bool -> Char -> Bool
        stepPipe cur ch
            | ch == '｜' || ch == '|' = True
            | ch == '\n' || ch == '\r' || ch == '《' || ch == '》' || ch == '`' = False
            | otherwise = cur

    -- 青空系テキスト出力時に、AST 上でリテラルと確定している '《' / '《《' が
    -- 外部小説サイトで意図せずルビ・傍点化されないよう '｜《' / '｜《《' へ安全にエスケープする。
    emitEscapedNovelText :: Bool -> Maybe Char -> Text -> (Text, Maybe Char, Bool)
    emitEscapedNovelText openPipe0 mPrev0 rawTxt
        | not isAozoraFamily =
            (rawTxt, maybe mPrev0 (Just . snd) (Txt.unsnoc rawTxt), updateOpenPipeForRaw openPipe0 rawTxt)
        | otherwise =
            let (revChunks, finalPrev, finalPipe) = goEsc [] mPrev0 openPipe0 rawTxt
            in  (Txt.concat (reverse revChunks), finalPrev, finalPipe)
      where
        goEsc :: [Text] -> Maybe Char -> Bool -> Text -> ([Text], Maybe Char, Bool)
        goEsc acc mPrev openPipe remTxt
            | Txt.null remTxt = (acc, mPrev, openPipe)
            | otherwise =
                let (plain, rest) = Txt.break (== '《') remTxt
                    acc1 :: [Text]
                    acc1 = if Txt.null plain then acc else plain : acc
                    mPrev1 :: Maybe Char
                    mPrev1 = maybe mPrev (Just . snd) (Txt.unsnoc plain)
                    openPipe1 :: Bool
                    openPipe1 = updateOpenPipeForRaw openPipe plain
                in  if Txt.null rest
                        then (acc1, mPrev1, openPipe1)
                        else if Txt.isPrefixOf "《《" rest
                            then goEsc ("｜《《" : acc1) (Just '《') False (Txt.drop 2 rest)
                            else
                                let needsEscape :: Bool
                                    needsEscape = openPipe1 || maybe False isRubyKanjiChar mPrev1
                                    outAngle :: Text
                                    outAngle = if needsEscape then "｜《" else "《"
                                in  goEsc (outAngle : acc1) (Just '《') False (Txt.drop 1 rest)

    renderNovelInlines :: [MarkdownInline] -> Text
    renderNovelInlines inlines =
        let (revChunks, _, _) = goInlines inlines ([], Nothing, False)
        in  Txt.concat (reverse revChunks)

    goInlines :: [MarkdownInline] -> ([Text], Maybe Char, Bool) -> ([Text], Maybe Char, Bool)
    goInlines [] st = st
    goInlines (node : rest) (acc, mPrev, openPipe) =
        let nextSt :: ([Text], Maybe Char, Bool)
            nextSt = case node of
                InlineText txt ->
                    let (outTxt, mPrev', openPipe') = emitEscapedNovelText openPipe mPrev txt
                    in  (outTxt : acc, mPrev', openPipe')
                InlineCode codeTxt ->
                    (codeTxt : acc, maybe mPrev (Just . snd) (Txt.unsnoc codeTxt), updateOpenPipeForRaw openPipe codeTxt)
                InlineEmph inner ->
                    goInlines inner (acc, mPrev, openPipe)
                InlineStrong inner ->
                    goInlines inner (acc, mPrev, openPipe)
                InlineStrike inner ->
                    goInlines inner (acc, mPrev, openPipe)
                InlineLink _ inner ->
                    goInlines inner (acc, mPrev, openPipe)
                InlineImage _ altTxt ->
                    let (outTxt, mPrev', openPipe') = emitEscapedNovelText openPipe mPrev altTxt
                    in  (outTxt : acc, mPrev', openPipe')
                InlineRuby base reading ->
                    if canFormatRubyInStyle rubyStyle base reading
                        then
                            -- 外部小説サイト向けプレーンテキストでは '\' はエスケープ記号ではないため、
                            -- 直前が '\' であっても通常通りターゲット記法へ変換する
                            let mPrevForFmt :: Maybe Char
                                mPrevForFmt = if mPrev == Just '\\' then Nothing else mPrev
                                outTxt :: Text
                                outTxt = fromMaybe (base <> "（" <> reading <> "）")
                                    (formatRubyTokenWith rubyStyle openPipe mPrevForFmt base reading)
                            in  (outTxt : acc, maybe mPrev (Just . snd) (Txt.unsnoc outTxt), False)
                        else
                            -- ターゲット記法で表現不能な禁止文字を含む親文字/読みは壊れた構文を避け安全な括弧表現へ退避する
                            let (outTxt, mPrev', openPipe') = emitEscapedNovelText openPipe mPrev (base <> "（" <> reading <> "）")
                            in  (outTxt : acc, mPrev', openPipe')
                InlineBouten body ->
                    let mPrevForFmt :: Maybe Char
                        mPrevForFmt = if mPrev == Just '\\' then Nothing else mPrev
                        outTxt :: Text
                        outTxt = formatBoutenTokenWith rubyStyle boutenMode openPipe mPrevForFmt body
                    in  (outTxt : acc, maybe mPrev (Just . snd) (Txt.unsnoc outTxt), updateOpenPipeForRaw openPipe outTxt)
                InlineSoftBreak ->
                    ("\n" : acc, Just '\n', False)
                InlineHardBreak ->
                    ("\n" : acc, Just '\n', False)
        in  goInlines rest nextSt

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show TableAlign
deriving instance Show ListItem
deriving instance Show MarkdownInline
deriving instance Show MarkdownBlock
deriving instance Show LocatedMarkdownBlock
deriving instance Show OutlineHeading
deriving instance Show HtmlBoutenStyle
deriving instance Show HtmlWritingDirection
deriving instance Show PreviewSearchSpec
deriving instance Show PreviewSearchResult
#endif
