{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings   #-}

-- | Markdown ブロック AST およびプレーンテキスト向けのスタンドアロン HTML5 文書・
-- HTML フラグメントシリアライザ（横書き／縦書き・ルビ／傍点・構文ハイライト対応）。
module TamaTsuzura.Client.Markdown.Render.Html
    ( escapeHtmlText
    , renderStandaloneHtmlDocument
    , renderStandaloneHtmlDocumentWithLayout
    , renderStandaloneHtmlDocumentWithOptions
    , renderHtmlBodyFragmentWithOptions
    , renderPlainTextAsHtmlDocument
    , renderPlainTextAsHtmlDocumentWithLayout
    , renderPlainTextAsHtmlBodyFragmentWithOptions
    ) where

import qualified Data.Char                          as Char
import           Data.Maybe                         (fromMaybe)
import           Data.Set                           (Set)
import qualified Data.Set                           as Set
import           Data.Text                          (Text)
import qualified Data.Text                          as Txt
import           TamaTsuzura.Client.CodeHighlight
    ( CodeTokenKind
    , codeTokenClassName
    , tokenizeCodeBlock
    )
import           TamaTsuzura.Client.Markdown.Ast
    ( FootnoteItem(..)
    , HtmlBoutenStyle(..)
    , HtmlWritingDirection(..)
    , ListItem(..)
    , LocatedMarkdownBlock(..)
    , MarkdownBlock(..)
    , MarkdownInline(..)
    , OutlineHeading(..)
    , TableAlign(..)
    , calloutKindSlug
    , firstVisibleCharInList
    , footnoteRefAnchorId
    , inlinesPlainText
    , lastVisibleInlineChar
    , normalizeAnchorHref
    , shouldSuppressSoftBreak
    , splitTateChuYoko
    , taskBoxClassName
    , taskItemClassName
    )
import           TamaTsuzura.Client.Markdown.Outline (extractOutlineHeadings)
import           TamaTsuzura.Common.Markdown.Slug
    ( assignUniqueSlug
    , toHeadingAnchorId
    )
import           TamaTsuzura.Common.Markdown.Syntax (normalizeLineEndings)
import           TamaTsuzura.Common.Ruby
    ( MatchOutcome(..)
    , isRubyEscapeChar
    , matchAozoraEscapeAt
    , matchBoutenAt
    , matchBraceRubyAt
    , matchExplicitAozoraRubyAt
    , matchKanjiShorthandRubyAt
    , maxRubyBaseLength
    )
import           TamaTsuzura.Common.ToText          (ToText(..))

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
renderStandaloneHtmlDocumentWithLayout docTitle boutenStyle writingDir =
    renderStandaloneHtmlDocumentWithOptions docTitle boutenStyle writingDir False

-- | 書字方向（横書き／縦書き）および GFM 単一改行反映フラグを指定して
-- Markdown ブロック AST を安全なスタンドアロン HTML5 文書へシリアライズする (M67 Phase 1)。
renderStandaloneHtmlDocumentWithOptions ::
       Text
    -> HtmlBoutenStyle
    -> HtmlWritingDirection
    -> Bool
    -> [MarkdownBlock]
    -> Text
renderStandaloneHtmlDocumentWithOptions docTitle boutenStyle writingDir gfmBreaks blocks =
    wrapStandaloneHtmlDocument writingDir docTitle (renderHtmlBodyFragmentWithOptions boutenStyle writingDir gfmBreaks blocks)

-- | リッチテキストコピー (@text/html@) 等に向けて、Markdown ブロック AST を
-- @\<html\>@/@\<script\>@ を含まない安全な HTML フラグメントへシリアライズする (M67 Phase 3)。
renderHtmlBodyFragmentWithOptions ::
       HtmlBoutenStyle
    -> HtmlWritingDirection
    -> Bool
    -> [MarkdownBlock]
    -> Text
renderHtmlBodyFragmentWithOptions boutenStyle writingDir gfmBreaks blocks =
    let useTcy :: Bool
        useTcy = writingDir == HtmlWritingVertical

        tocHeadings :: [OutlineHeading]
        tocHeadings = extractOutlineHeadings (map (LocatedMarkdownBlock 1 1) blocks)
    in  Txt.concat (fst (renderHtmlBlocksWithSlugs boutenStyle useTcy gfmBreaks tocHeadings Set.empty blocks))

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
    wrapStandaloneHtmlDocument writingDir docTitle (renderPlainTextAsHtmlBodyFragmentWithOptions boutenStyle writingDir rawBody)

-- | リッチテキストコピー (@text/html@) 等に向けて、プレーンテキスト文書（ルビ・傍点対応）を
-- 安全な HTML フラグメントへシリアライズする (M67 Phase 3)。
renderPlainTextAsHtmlBodyFragmentWithOptions ::
       HtmlBoutenStyle
    -> HtmlWritingDirection
    -> Text
    -> Text
renderPlainTextAsHtmlBodyFragmentWithOptions boutenStyle writingDir rawBody =
    let useTcy :: Bool
        useTcy = writingDir == HtmlWritingVertical

        normalized :: Text
        normalized = normalizeLineEndings rawBody

        paragraphs :: [[Text]]
        paragraphs = splitNonEmptyParagraphs (Txt.splitOn "\n" normalized)

        renderParagraph :: [Text] -> Text
        renderParagraph pLines =
            "<p>" <> Txt.intercalate "<br>\n" (map (renderPlainLineAsHtml boutenStyle useTcy) pLines) <> "</p>\n"
    in  Txt.concat (map renderParagraph paragraphs)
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
            "--tt-task-checked-bg: #229144; --tt-task-checked-border: #2ea043; --tt-task-checked-mark: #ffffff; --tt-task-unchecked-bg: #111827; --tt-task-unchecked-border: #94a3b8; --tt-task-checked-text: #9ca3af; --tt-syn-keyword: #c4b5fd; --tt-syn-type: #7dd3fc; --tt-syn-string: #86efac; --tt-syn-literal: #fdba74; --tt-syn-comment: #9ca3af; --tt-syn-meta: #cbd5e1; --tt-syn-diff-add: #86efac; --tt-syn-diff-del: #fca5a5;"

        standaloneTaskPrintVars :: Text
        standaloneTaskPrintVars =
            "--tt-task-checked-bg: #15803d; --tt-task-checked-border: #15803d; --tt-task-checked-mark: #ffffff; --tt-task-unchecked-bg: #ffffff; --tt-task-unchecked-border: #334155; --tt-task-checked-text: #475569; --tt-syn-keyword: #5b21b6; --tt-syn-type: #0e7490; --tt-syn-string: #166534; --tt-syn-literal: #9a3412; --tt-syn-comment: #475569; --tt-syn-meta: #334155; --tt-syn-diff-add: #166534; --tt-syn-diff-del: #991b1b;"

        standaloneExtraCss :: [Text]
        standaloneExtraCss =
            [ ".tt-syn-keyword { color: var(--tt-syn-keyword); font-weight: 600; }\n"
            , ".tt-syn-type { color: var(--tt-syn-type); }\n"
            , ".tt-syn-string { color: var(--tt-syn-string); }\n"
            , ".tt-syn-literal { color: var(--tt-syn-literal); }\n"
            , ".tt-syn-comment { color: var(--tt-syn-comment); font-style: italic; }\n"
            , ".tt-syn-meta { color: var(--tt-syn-meta); }\n"
            , ".tt-syn-diff-add { color: var(--tt-syn-diff-add); }\n"
            , ".tt-syn-diff-del { color: var(--tt-syn-diff-del); }\n"
            , ".tt-md-frontmatter { margin: 0 0 1.25rem; padding: 0.75rem 1rem; border: 1px solid #cbd5e1; border-radius: 6px; background: #f8fafc; font-size: 0.9em; }\n"
            , ".tt-md-frontmatter-list { margin: 0; display: grid; gap: 0.3rem; }\n"
            , ".tt-md-frontmatter-row { display: flex; flex-wrap: wrap; gap: 0.5rem; }\n"
            , ".tt-md-frontmatter-key { font-weight: 600; color: #475569; min-width: 6rem; }\n"
            , ".tt-md-frontmatter-val { margin: 0; color: inherit; }\n"
            , ".tt-md-callout { margin: 1em 0; padding: 0.65rem 1rem; border-left: 4px solid #3b82f6; border-radius: 4px; background: #eff6ff; }\n"
            , ".tt-md-callout-title { font-weight: 700; margin-bottom: 0.35em; }\n"
            , ".tt-md-callout-body > :first-child { margin-top: 0; }\n"
            , ".tt-md-callout-body > :last-child { margin-bottom: 0; }\n"
            , ".tt-md-callout-tip { border-left-color: #16a34a; background: #f0fdf4; }\n"
            , ".tt-md-callout-important { border-left-color: #9333ea; background: #faf5ff; }\n"
            , ".tt-md-callout-warning { border-left-color: #d97706; background: #fffbeb; }\n"
            , ".tt-md-callout-caution { border-left-color: #dc2626; background: #fef2f2; }\n"
            , ".tt-md-toc { margin: 1em 0; padding: 0.75rem 1rem; border: 1px solid #e2e8f0; border-radius: 6px; background: #f8fafc; }\n"
            , ".tt-md-toc-list { list-style: none; padding-left: 0; margin: 0; }\n"
            , ".tt-md-toc-item { margin: 0.2em 0; }\n"
            , ".tt-md-toc-level-2 { padding-left: 1rem; }\n"
            , ".tt-md-toc-level-3 { padding-left: 2rem; }\n"
            , ".tt-md-toc-level-4, .tt-md-toc-level-5, .tt-md-toc-level-6 { padding-left: 3rem; }\n"
            , ".tt-md-footnotes { margin-top: 2rem; font-size: 0.92em; }\n"
            , ".tt-md-footnotes-sep { margin-bottom: 0.75rem; }\n"
            , ".tt-md-fn-ref { font-size: 0.8em; line-height: 1; }\n"
            , ".tt-md-fn-backref { margin-left: 0.4rem; text-decoration: none; }\n"
            ]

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
                <> standaloneExtraCss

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
                    <> [ "@media (prefers-color-scheme: dark) { :root { " <> standaloneTaskDarkVars <> " } body { color: #e5e7eb; background: #111827; } a { color: #93c5fd; } pre, code { background: #1f2937; color: #e5e7eb; } blockquote { border-color: #4b5563; color: #d1d5db; } th, td { border-color: #374151; } .tt-md-frontmatter, .tt-md-toc { background: #1f2937; border-color: #374151; } .tt-md-frontmatter-key { color: #9ca3af; } .tt-md-callout { background: #1e293b; border-left-color: #60a5fa; } .tt-md-callout-tip { background: #14261d; border-left-color: #4ade80; } .tt-md-callout-important { background: #261a36; border-left-color: #c084fc; } .tt-md-callout-warning { background: #2c2112; border-left-color: #fbbf24; } .tt-md-callout-caution { background: #2d1619; border-left-color: #f87171; } }\n"
                       , "@media print { :root { color-scheme: light; " <> standaloneTaskPrintVars <> " } body { max-width: none; margin: 0; padding: 0; color: #000000; background: #ffffff; } a { color: #000000; text-decoration: underline; } blockquote { color: #1f2937; border-color: #9ca3af; } th, td { border-color: #d1d5db; } pre { background: #f8fafc; color: #000000; border: 1px solid #d1d5db; white-space: pre-wrap; word-break: break-word; overflow: visible; } code { background: #f3f4f6; color: #000000; } .tt-md-frontmatter, .tt-md-toc, .tt-md-callout { background: #ffffff; color: #000000; border-color: #9ca3af; } h1, h2, h3, h4, h5, h6 { break-after: avoid; page-break-after: avoid; } pre, blockquote, tr, img, .tt-md-callout, .tt-md-frontmatter { break-inside: avoid; page-break-inside: avoid; } }\n"
                       ]
            HtmlWritingVertical ->
                [ "html { writing-mode: vertical-rl; -webkit-writing-mode: vertical-rl; text-orientation: mixed; height: 100%; }\n"
                , "body { margin: 0; padding: 2rem 2.25rem; box-sizing: border-box; height: 100dvh; line-height: 2.0; line-break: strict; font-size: 17px; font-family: \"Hiragino Mincho ProN\", \"BIZ UDPMincho\", \"Yu Mincho\", \"Noto Serif JP\", Georgia, serif; color: #1f2937; background: #ffffff; overflow-x: auto; overflow-y: hidden; }\n"
                , ".tt-md-preview-vertical { max-height: 38rem; margin-block: 0; margin-inline: auto; }\n"
                , ".tt-print-doc-title { display: none; }\n"
                , "h1, h2, h3, h4, h5, h6 { line-height: 1.5; margin: 0 1.4em 0 0.7em; text-align: start; }\n"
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
                       , ".tt-md-frontmatter, .tt-md-toc { writing-mode: horizontal-tb; -webkit-writing-mode: horizontal-tb; max-width: min(36rem, 85vw); margin: 0 1rem; }\n"
                       , ".tt-md-callout { margin: 0 1em; padding: 0.65rem 0.75rem; border-left: none; border-top: 4px solid #3b82f6; }\n"
                       , ".tt-md-callout-tip { border-top-color: #16a34a; }\n"
                       , ".tt-md-callout-important { border-top-color: #9333ea; }\n"
                       , ".tt-md-callout-warning { border-top-color: #d97706; }\n"
                       , ".tt-md-callout-caution { border-top-color: #dc2626; }\n"
                       , ".tt-md-footnotes { margin: 0 1.5rem 0 0; }\n"
                       , "@media (prefers-color-scheme: dark) { :root { " <> standaloneTaskDarkVars <> " } body { color: #e5e7eb; background: #111827; } a { color: #93c5fd; } h1 { border-color: #374151; } pre, code { background: #1f2937; color: #e5e7eb; } blockquote { border-color: #4b5563; color: #d1d5db; } th, td { border-color: #374151; } hr { border-color: #374151; } .tt-md-frontmatter, .tt-md-toc { background: #1f2937; border-color: #374151; } .tt-md-frontmatter-key { color: #9ca3af; } .tt-md-callout { background: #1e293b; border-top-color: #60a5fa; } .tt-md-callout-tip { background: #14261d; border-top-color: #4ade80; } .tt-md-callout-important { background: #261a36; border-top-color: #c084fc; } .tt-md-callout-warning { background: #2c2112; border-top-color: #fbbf24; } .tt-md-callout-caution { background: #2d1619; border-top-color: #f87171; } }\n"
                       , "@media print { :root { color-scheme: light; " <> standaloneTaskPrintVars <> " } html, body { height: auto; overflow: visible; padding: 0; color: #000000; background: #ffffff; } .tt-md-preview-vertical { max-height: none; } .tt-print-doc-title { display: block; font-size: 1.35em; font-weight: 700; line-height: 1.5; margin: 0 0 0 1.2em; padding-left: 0.45em; border-left: 2px solid #94a3b8; color: #000000; break-after: avoid; page-break-after: avoid; } a { color: #000000; text-decoration: underline; } h1 { border-color: #cbd5e1; } blockquote { color: #1f2937; border-color: #9ca3af; } .tt-md-table-wrap, .tt-md-frontmatter, .tt-md-toc { max-width: none; max-height: none; overflow: visible; } .tt-md-frontmatter, .tt-md-toc, .tt-md-callout { background: #ffffff; color: #000000; border-color: #9ca3af; } th, td { border-color: #d1d5db; } hr { border-color: #cbd5e1; } pre { background: #f8fafc; color: #000000; border: 1px solid #d1d5db; max-width: none; max-height: none; white-space: pre-wrap; word-break: break-word; overflow: visible; } code { background: #f3f4f6; color: #000000; } h1, h2, h3, h4, h5, h6 { break-after: avoid; page-break-after: avoid; } pre, blockquote, tr, img, .tt-md-callout, .tt-md-frontmatter { break-inside: avoid; page-break-inside: avoid; } }\n"
                       ]

        printTitleHeader :: [Text]
        printTitleHeader = case writingDir of
            HtmlWritingHorizontal -> []
            HtmlWritingVertical   -> [ "<header class=\"tt-print-doc-title\">", safeTitle, "</header>\n" ]

        verticalWheelScript :: [Text]
        verticalWheelScript = case writingDir of
            HtmlWritingHorizontal -> []
            HtmlWritingVertical ->
                [ "<script>\n"
                , "(function(){\n"
                , "  var sc = document.scrollingElement || document.documentElement;\n"
                , "  document.addEventListener(\"wheel\", function(e){\n"
                , "    if (e.defaultPrevented || e.ctrlKey || e.metaKey) return;\n"
                , "    var dy = e.deltaY, dx = e.deltaX || 0;\n"
                , "    if (!dy || Math.abs(dy) <= Math.abs(dx)) return;\n"
                , "    var el = e.target && e.target.closest ? e.target : (e.target && e.target.parentElement);\n"
                , "    while (el && el !== document.body && el !== document.documentElement) {\n"
                , "      if (el.matches && el.matches(\"pre, .tt-md-table-wrap, .tt-md-frontmatter, .tt-md-toc\")) {\n"
                , "        var ov = (el.scrollHeight || 0) - (el.clientHeight || 0);\n"
                , "        if (ov > 1 && ((dy > 0 && el.scrollTop + el.clientHeight < el.scrollHeight - 1) || (dy < 0 && el.scrollTop > 1))) return;\n"
                , "      }\n"
                , "      el = el.parentElement;\n"
                , "    }\n"
                , "    var px = e.deltaMode === 1 ? dy * 32 : e.deltaMode === 2 ? dy * Math.max(240, window.innerHeight * 0.85) : dy;\n"
                , "    var target = (document.body.scrollWidth > document.body.clientWidth + 1) ? document.body : sc;\n"
                , "    var before = target.scrollLeft;\n"
                , "    target.scrollLeft = before - px;\n"
                , "    if (target.scrollLeft !== before) e.preventDefault();\n"
                , "  }, { passive: false });\n"
                , "})();\n"
                , "</script>\n"
                ]
    in  Txt.concat
            ( [ "<!DOCTYPE html>\n<html lang=\"ja\">\n<head>\n<meta charset=\"utf-8\">\n"
              , "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n"
              , "<title>", safeTitle, "</title>\n"
              , "<style>\n"
              , ":root { color-scheme: light dark; --tt-task-checked-bg: #15803d; --tt-task-checked-border: #15803d; --tt-task-checked-mark: #ffffff; --tt-task-unchecked-bg: #ffffff; --tt-task-unchecked-border: #64748b; --tt-task-checked-text: #64748b; --tt-syn-keyword: #6d28d9; --tt-syn-type: #0369a1; --tt-syn-string: #15803d; --tt-syn-literal: #b45309; --tt-syn-comment: #64748b; --tt-syn-meta: #475569; --tt-syn-diff-add: #15803d; --tt-syn-diff-del: #b91c1c; }\n"
              ]
                <> layoutCss
                <> [ "</style>\n</head>\n<body>\n<main class=\"", mainClass, "\">\n" ]
                <> printTitleHeader
                <> [ bodyHtml
                   , "</main>\n"
                   ]
                <> verticalWheelScript
                <> [ "</body>\n</html>\n" ]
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

renderHtmlHighlightedCode :: Maybe Text -> Text -> Text
renderHtmlHighlightedCode mLang codeBody =
    Txt.concat (map renderTok (tokenizeCodeBlock mLang codeBody))
  where
    renderTok :: (CodeTokenKind, Text) -> Text
    renderTok (kind, chunk) = case codeTokenClassName kind of
        Nothing  -> escapeHtmlText chunk
        Just cls -> "<span class=\"" <> cls <> "\">" <> escapeHtmlText chunk <> "</span>"

renderHtmlBlocksWithSlugs :: HtmlBoutenStyle -> Bool -> Bool -> [OutlineHeading] -> Set Text -> [MarkdownBlock] -> ([Text], Set Text)
renderHtmlBlocksWithSlugs _ _ _ _ used [] = ([], used)
renderHtmlBlocksWithSlugs bStyle useTcy gfmBreaks tocHeadings used (b : bs) =
    let (h, used1)  = renderHtmlBlockWithSlugs bStyle useTcy gfmBreaks tocHeadings used b
        (hs, used2) = renderHtmlBlocksWithSlugs bStyle useTcy gfmBreaks tocHeadings used1 bs
    in  (h : hs, used2)

renderHtmlBlockWithSlugs :: HtmlBoutenStyle -> Bool -> Bool -> [OutlineHeading] -> Set Text -> MarkdownBlock -> (Text, Set Text)
renderHtmlBlockWithSlugs bStyle useTcy gfmBreaks _ used (MdHeading level inlines) =
    let (uniqueSlug, nextUsed) = assignUniqueSlug used (inlinesPlainText inlines)
        safeId :: Text
        safeId = escapeHtmlText (toHeadingAnchorId uniqueSlug)
        tagNum :: Text
        tagNum = Txt.pack (show (max 1 (min 6 level)))
        inner :: Text
        inner = renderHtmlInlineList bStyle useTcy gfmBreaks inlines
    in  ("<h" <> tagNum <> " id=\"" <> safeId <> "\">" <> inner <> "</h" <> tagNum <> ">\n", nextUsed)
renderHtmlBlockWithSlugs bStyle useTcy gfmBreaks tocHeadings used (MdBlockQuote innerBlocks) =
    let (innerHtmls, nextUsed) = renderHtmlBlocksWithSlugs bStyle useTcy gfmBreaks tocHeadings used innerBlocks
    in  ("<blockquote>\n" <> Txt.concat innerHtmls <> "</blockquote>\n", nextUsed)
renderHtmlBlockWithSlugs bStyle useTcy gfmBreaks tocHeadings used (MdCallout kind titleTxt innerBlocks) =
    let (innerHtmls, nextUsed) = renderHtmlBlocksWithSlugs bStyle useTcy gfmBreaks tocHeadings used innerBlocks
        cls :: Text
        cls = "tt-md-callout tt-md-callout-" <> calloutKindSlug kind
    in  ( "<div class=\"" <> cls <> "\" role=\"note\">\n"
            <> "<div class=\"tt-md-callout-title\">" <> escapeHtmlTextWithTcy useTcy titleTxt <> "</div>\n"
            <> "<div class=\"tt-md-callout-body\">\n" <> Txt.concat innerHtmls <> "</div>\n"
            <> "</div>\n"
        , nextUsed
        )
renderHtmlBlockWithSlugs bStyle useTcy gfmBreaks tocHeadings used other =
    (renderHtmlBlock bStyle useTcy gfmBreaks tocHeadings other, used)

renderHtmlBlock :: HtmlBoutenStyle -> Bool -> Bool -> [OutlineHeading] -> MarkdownBlock -> Text
renderHtmlBlock _ _ _ _ (MdFrontmatter fields) =
    let renderRow :: (Text, Text) -> Text
        renderRow (k, v) =
            "<div class=\"tt-md-frontmatter-row\"><dt class=\"tt-md-frontmatter-key\">"
                <> escapeHtmlText k
                <> "</dt><dd class=\"tt-md-frontmatter-val\">"
                <> escapeHtmlText v
                <> "</dd></div>\n"
    in  "<aside class=\"tt-md-frontmatter\" aria-label=\"文書メタデータ\">\n<dl class=\"tt-md-frontmatter-list\">\n"
            <> Txt.concat (map renderRow fields)
            <> "</dl>\n</aside>\n"
renderHtmlBlock bStyle useTcy gfmBreaks tocHeadings (MdHeading level inlines) =
    fst (renderHtmlBlockWithSlugs bStyle useTcy gfmBreaks tocHeadings Set.empty (MdHeading level inlines))
renderHtmlBlock bStyle useTcy gfmBreaks _ (MdParagraph inlines) =
    "<p>" <> renderHtmlInlineList bStyle useTcy gfmBreaks inlines <> "</p>\n"
renderHtmlBlock _ _ _ _ (MdCodeBlock mLang codeBody) =
    let langAttr :: Text
        langAttr = case fmap sanitizeHtmlLangClass mLang of
            Just cleaned | not (Txt.null cleaned) -> " class=\"language-" <> escapeHtmlText cleaned <> "\""
            _                                     -> ""
    in  "<pre><code" <> langAttr <> ">" <> renderHtmlHighlightedCode mLang codeBody <> "</code></pre>\n"
renderHtmlBlock bStyle useTcy gfmBreaks tocHeadings (MdBlockQuote innerBlocks) =
    "<blockquote>\n" <> Txt.concat (map (renderHtmlBlock bStyle useTcy gfmBreaks tocHeadings) innerBlocks) <> "</blockquote>\n"
renderHtmlBlock bStyle useTcy gfmBreaks tocHeadings (MdCallout kind titleTxt innerBlocks) =
    fst (renderHtmlBlockWithSlugs bStyle useTcy gfmBreaks tocHeadings Set.empty (MdCallout kind titleTxt innerBlocks))
renderHtmlBlock bStyle useTcy gfmBreaks tocHeadings (MdUnorderedList items) =
    "<ul>\n" <> Txt.concat (map (renderHtmlListItem bStyle useTcy gfmBreaks tocHeadings) items) <> "</ul>\n"
renderHtmlBlock bStyle useTcy gfmBreaks tocHeadings (MdOrderedList startNum items) =
    let startAttr :: Text
        startAttr = if startNum /= 1 then " start=\"" <> Txt.pack (show startNum) <> "\"" else ""
    in  "<ol" <> startAttr <> ">\n" <> Txt.concat (map (renderHtmlListItem bStyle useTcy gfmBreaks tocHeadings) items) <> "</ol>\n"
renderHtmlBlock bStyle _ gfmBreaks _ (MdTable aligns headers rows) =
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
                <> renderHtmlInlineList bStyle False gfmBreaks cellInlines
                <> "</" <> tag <> ">"

        headerRow :: Text
        headerRow = "<tr>" <> Txt.concat (zipWith (renderCell "th") paddedAligns headers) <> "</tr>\n"

        bodyRows :: Text
        bodyRows = Txt.concat
            [ "<tr>" <> Txt.concat (zipWith (renderCell "td") paddedAligns rowCells) <> "</tr>\n"
            | rowCells <- rows
            ]
    in  "<div class=\"tt-md-table-wrap\">\n<table>\n<thead>\n" <> headerRow <> "</thead>\n<tbody>\n" <> bodyRows <> "</tbody>\n</table>\n</div>\n"
renderHtmlBlock _ _ _ tocHeadings MdToc
    | null tocHeadings = "<nav class=\"tt-md-toc tt-md-toc-empty\" aria-label=\"目次\"></nav>\n"
    | otherwise =
        let renderItem :: OutlineHeading -> Text
            renderItem h =
                "<li class=\"tt-md-toc-item tt-md-toc-level-" <> Txt.pack (show (max 1 (min 6 h.level)))
                    <> "\"><a class=\"tt-md-toc-link\" href=\"#" <> escapeHtmlText h.anchorId
                    <> "\">" <> escapeHtmlText h.title <> "</a></li>\n"
        in  "<nav class=\"tt-md-toc\" aria-label=\"目次\">\n<ul class=\"tt-md-toc-list\">\n"
                <> Txt.concat (map renderItem tocHeadings)
                <> "</ul>\n</nav>\n"
renderHtmlBlock bStyle useTcy gfmBreaks tocHeadings (MdFootnotes fnItems) =
    let renderFn :: FootnoteItem -> Text
        renderFn fn =
            let idxTxt :: Text
                idxTxt = Txt.pack (show fn.fnIndex)
                bodyHtml :: Text
                bodyHtml = Txt.concat (map (renderHtmlBlock bStyle useTcy gfmBreaks tocHeadings) fn.fnContent)
            in  "<li id=\"tt-md-fn-" <> idxTxt <> "\" class=\"tt-md-footnote-item\">\n"
                    <> bodyHtml
                    <> "<a class=\"tt-md-fn-backref\" href=\"#tt-md-fnref-" <> idxTxt
                    <> "\" aria-label=\"本文の脚注参照へ戻る\">↩</a>\n</li>\n"
    in  "<section class=\"tt-md-footnotes\" aria-label=\"脚注\">\n<hr class=\"tt-md-footnotes-sep\">\n<ol class=\"tt-md-footnotes-list\">\n"
            <> Txt.concat (map renderFn fnItems)
            <> "</ol>\n</section>\n"
renderHtmlBlock _ _ _ _ MdThematicBreak =
    "<hr>\n"

renderHtmlListItem :: HtmlBoutenStyle -> Bool -> Bool -> [OutlineHeading] -> ListItem -> Text
renderHtmlListItem bStyle useTcy gfmBreaks tocHeadings item =
    let inlinesHtml :: Text
        inlinesHtml = renderHtmlInlineList bStyle useTcy gfmBreaks item.content
        childrenHtml :: Text
        childrenHtml = Txt.concat (map (renderHtmlBlock bStyle useTcy gfmBreaks tocHeadings) item.children)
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

renderHtmlInlineList :: HtmlBoutenStyle -> Bool -> Bool -> [MarkdownInline] -> Text
renderHtmlInlineList bStyle useTcy gfmBreaks = Txt.concat . go Nothing
  where
    go :: Maybe Char -> [MarkdownInline] -> [Text]
    go _ [] = []
    go mPrev (InlineSoftBreak : rest) =
        let breakTxt :: Text
            breakTxt
                | gfmBreaks = "<br>\n"
                | shouldSuppressSoftBreak mPrev (firstVisibleCharInList rest) = ""
                | otherwise = " "
        in  breakTxt : go Nothing rest
    go _ (inl : rest) =
        renderHtmlInline bStyle useTcy gfmBreaks inl : go (lastVisibleInlineChar inl) rest

renderHtmlInline :: HtmlBoutenStyle -> Bool -> Bool -> MarkdownInline -> Text
renderHtmlInline _ useTcy _ (InlineText txt) =
    escapeHtmlTextWithTcy useTcy txt
renderHtmlInline _ _ _ (InlineCode codeText) =
    "<code>" <> escapeHtmlText codeText <> "</code>"
renderHtmlInline bStyle useTcy gfmBreaks (InlineEmph inlines) =
    "<em>" <> renderHtmlInlineList bStyle useTcy gfmBreaks inlines <> "</em>"
renderHtmlInline bStyle useTcy gfmBreaks (InlineStrong inlines) =
    "<strong>" <> renderHtmlInlineList bStyle useTcy gfmBreaks inlines <> "</strong>"
renderHtmlInline bStyle useTcy gfmBreaks (InlineStrike inlines) =
    "<del>" <> renderHtmlInlineList bStyle useTcy gfmBreaks inlines <> "</del>"
renderHtmlInline bStyle useTcy gfmBreaks (InlineLink safeUrl mTitle labelInlines) =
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
        titleAttr :: Text
        titleAttr = case mTitle of
            Just t | not (Txt.null t) -> " title=\"" <> escapeHtmlText t <> "\""
            _                         -> ""
    in  "<a href=\"" <> safeHref <> "\"" <> titleAttr <> targetAttrs <> ">"
            <> renderHtmlInlineList bStyle useTcy gfmBreaks labelInlines
            <> "</a>"
renderHtmlInline _ _ _ (InlineImage safeUrl mTitle altText) =
    let titleAttr :: Text
        titleAttr = case mTitle of
            Just t | not (Txt.null t) -> " title=\"" <> escapeHtmlText t <> "\""
            _                         -> ""
    in  "<img src=\"" <> escapeHtmlText (toText safeUrl) <> "\" alt=\"" <> escapeHtmlText altText <> "\"" <> titleAttr <> " referrerpolicy=\"no-referrer\">"
renderHtmlInline _ useTcy _ (InlineRuby base reading) =
    renderHtmlRuby useTcy base reading
renderHtmlInline bStyle useTcy _ (InlineBouten body) =
    renderHtmlBouten bStyle useTcy body
renderHtmlInline _ _ _ (InlineFootnoteRef _ fnIdx fnOcc) =
    let idxTxt :: Text
        idxTxt = Txt.pack (show fnIdx)
    in  "<sup id=\"" <> footnoteRefAnchorId fnIdx fnOcc <> "\" class=\"tt-md-fn-ref\"><a class=\"tt-md-fn-link\" href=\"#tt-md-fn-" <> idxTxt <> "\">[" <> idxTxt <> "]</a></sup>"
renderHtmlInline _ useTcy _ (InlineWikiLink targetTitle _ mLabel) =
    let displayTxt :: Text
        displayTxt = fromMaybe targetTitle mLabel
    in  "<span class=\"tt-md-wikilink\">" <> escapeHtmlTextWithTcy useTcy displayTxt <> "</span>"
renderHtmlInline _ _ gfmBreaks InlineSoftBreak =
    if gfmBreaks then "<br>\n" else " "
renderHtmlInline _ _ _ InlineHardBreak =
    "<br>\n"
