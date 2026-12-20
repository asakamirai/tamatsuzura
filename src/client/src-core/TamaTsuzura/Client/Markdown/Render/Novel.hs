{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings   #-}

-- | パース済み Markdown ブロック AST を外部小説サイト投稿向けプレーンテキストへ変換するシリアライザ。
module TamaTsuzura.Client.Markdown.Render.Novel
    ( renderBlocksAsNovelPlainText
    ) where

import           Data.Maybe                      (fromMaybe)
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           TamaTsuzura.Client.Markdown.Ast
    ( FootnoteItem(..)
    , ListItem(..)
    , MarkdownBlock(..)
    , MarkdownInline(..)
    )
import           TamaTsuzura.Common.Ruby
    ( BoutenConvertMode
    , RubyStyle(..)
    , canFormatRubyInStyle
    , formatBoutenTokenWith
    , formatRubyTokenWith
    , isRubyKanjiChar
    )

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
    renderNovelBlock MdFrontmatter{}             = ""
    renderNovelBlock (MdHeading _ inlines)       = renderNovelInlines inlines
    renderNovelBlock (MdParagraph inlines)       = renderNovelInlines inlines
    renderNovelBlock (MdCodeBlock _ codeBody)    =
        -- 外部小説サイト向けプレーンテキスト出力ではコードフェンスが除去されるため、
        -- コードブロック内のリテラルな '《' / '《《' が意図せずルビ・傍点化されないよう行ごとに保護する (M67 Phase 3)。
        if isAozoraFamily
            then Txt.intercalate "\n" (map (\ ln -> let (outLn, _, _) = emitEscapedNovelCodeText False Nothing ln in outLn) (Txt.splitOn "\n" codeBody))
            else codeBody
    renderNovelBlock (MdBlockQuote innerBlocks)  = Txt.intercalate "\n\n" (filter (not . Txt.null) (map renderNovelBlock innerBlocks))
    renderNovelBlock (MdCallout _ _ innerBlocks) = Txt.intercalate "\n\n" (filter (not . Txt.null) (map renderNovelBlock innerBlocks))
    renderNovelBlock (MdUnorderedList items)     = Txt.intercalate "\n" (map renderNovelListItem items)
    renderNovelBlock (MdOrderedList _ items)     = Txt.intercalate "\n" (map renderNovelListItem items)
    renderNovelBlock (MdTable _ headers rows)    =
        let renderRow :: [[MarkdownInline]] -> Text
            renderRow cells = Txt.intercalate "\t" (map renderNovelInlines cells)
        in  Txt.intercalate "\n" (renderRow headers : map renderRow rows)
    renderNovelBlock MdToc                       = ""
    renderNovelBlock (MdFootnotes fnItems)       =
        Txt.intercalate "\n"
            [ "※" <> Txt.pack (show fn.fnIndex) <> " " <> Txt.intercalate " " (filter (not . Txt.null) (map renderNovelBlock fn.fnContent))
            | fn <- fnItems
            ]
    renderNovelBlock MdThematicBreak             = "―――"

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

    -- コードブロック／インラインコード内の '《' / '《《' は、直前が英数字や記号であっても
    -- 小説投稿サイト側でルビ・傍点として誤解釈される恐れがあるため、
    -- 直前が既に '｜' でない限りすべて '｜《' / '｜《《' で明示エスケープする (M67 Phase 3)。
    emitEscapedNovelCodeText :: Bool -> Maybe Char -> Text -> (Text, Maybe Char, Bool)
    emitEscapedNovelCodeText openPipe0 mPrev0 rawTxt
        | not isAozoraFamily =
            (rawTxt, maybe mPrev0 (Just . snd) (Txt.unsnoc rawTxt), updateOpenPipeForRaw openPipe0 rawTxt)
        | otherwise =
            let (revChunks, finalPrev, finalPipe) = goCodeEsc [] mPrev0 openPipe0 rawTxt
            in  (Txt.concat (reverse revChunks), finalPrev, finalPipe)
      where
        goCodeEsc :: [Text] -> Maybe Char -> Bool -> Text -> ([Text], Maybe Char, Bool)
        goCodeEsc acc mPrev openPipe remTxt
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
                            then
                                let outDouble :: Text
                                    outDouble = if mPrev1 == Just '｜' then "《《" else "｜《《"
                                in  goCodeEsc (outDouble : acc1) (Just '《') False (Txt.drop 2 rest)
                            else
                                let outAngle :: Text
                                    outAngle = if mPrev1 == Just '｜' then "《" else "｜《"
                                in  goCodeEsc (outAngle : acc1) (Just '《') False (Txt.drop 1 rest)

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
                    -- バッククォート除去後にコード内リテラル '《' / '《《' が外部小説サイトでルビ・傍点誤爆するのを防ぐ (M67 Phase 3)
                    let (outTxt, mPrev', openPipe') = emitEscapedNovelCodeText openPipe mPrev codeTxt
                    in  (outTxt : acc, mPrev', openPipe')
                InlineEmph inner ->
                    goInlines inner (acc, mPrev, openPipe)
                InlineStrong inner ->
                    goInlines inner (acc, mPrev, openPipe)
                InlineStrike inner ->
                    goInlines inner (acc, mPrev, openPipe)
                InlineLink _ _ inner ->
                    goInlines inner (acc, mPrev, openPipe)
                InlineImage _ _ altTxt ->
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
                InlineFootnoteRef _ fnIdx _ ->
                    let marker :: Text
                        marker = "※" <> Txt.pack (show fnIdx)
                    in  (marker : acc, maybe mPrev (Just . snd) (Txt.unsnoc marker), False)
                InlineWikiLink targetTitle _ mLabel ->
                    let (outTxt, mPrev', openPipe') = emitEscapedNovelText openPipe mPrev (fromMaybe targetTitle mLabel)
                    in  (outTxt : acc, mPrev', openPipe')
                InlineSoftBreak ->
                    ("\n" : acc, Just '\n', False)
                InlineHardBreak ->
                    ("\n" : acc, Just '\n', False)
        in  goInlines rest nextSt
