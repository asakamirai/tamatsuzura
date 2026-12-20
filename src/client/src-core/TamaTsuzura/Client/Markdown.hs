-- | Markdown AST・パーサ・アウトライン抽出・Miso／HTML／小説プレーンテキストレンダラの公開ファサード。
-- 各責務は @TamaTsuzura.Client.Markdown.*@ サブモジュールに分割し、本モジュールから既存の公開 API をすべて再エクスポートする。
module TamaTsuzura.Client.Markdown
    ( -- * 安全な URL 型
      SafeUrl
    , mkSafeUrl
      -- * Markdown AST 型
    , TableAlign(..)
    , CalloutKind(..)
    , FootnoteItem(..)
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
    , TaskToggleConfig(..)
    , InternalLinkConfig(..)
    , MarkdownPreviewOptions(..)
    , defaultMarkdownPreviewOptions
    , parseMarkdown
    , parseMarkdownLocated
    , parsePlainTextLocated
    , parsePlainTextInlines
    , toggleTaskListAtLine
    , extractOutlineHeadings
    , extractOutlineHeadingsFast
    , hasHeadingAnchorInBlocks
    , activeOutlineHeadingIndex
    , parseInlines
    , inlinesPlainText
    , normalizeAnchorHref
    , pretokenizeCodeBlocks
    , renderMarkdownBlocks
    , renderMarkdownBlocksWithCodeCopy
    , renderLocatedMarkdownBlocks
    , renderLocatedMarkdownBlocksWithCodeCopy
    , renderLocatedMarkdownBlocksWithOptions
    , renderLocatedMarkdownBlocksWithSearch
    , renderLocatedMarkdownBlocksWithFullOptions
    , renderMarkdownView
      -- * スタンドアロン HTML / 小説サイト向け AST シリアライザ
    , HtmlBoutenStyle(..)
    , HtmlWritingDirection(..)
    , splitTateChuYoko
    , escapeHtmlText
    , renderStandaloneHtmlDocument
    , renderStandaloneHtmlDocumentWithLayout
    , renderStandaloneHtmlDocumentWithOptions
    , renderHtmlBodyFragmentWithOptions
    , renderPlainTextAsHtmlDocument
    , renderPlainTextAsHtmlDocumentWithLayout
    , renderPlainTextAsHtmlBodyFragmentWithOptions
    , renderBlocksAsNovelPlainText
    ) where

import TamaTsuzura.Client.Markdown.Ast
    ( CalloutKind(..)
    , CodeBlockCopyConfig(..)
    , FootnoteItem(..)
    , HtmlBoutenStyle(..)
    , HtmlWritingDirection(..)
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
    , defaultMarkdownPreviewOptions
    , inlinesPlainText
    , mkSafeUrl
    , normalizeAnchorHref
    , splitTateChuYoko
    )
import TamaTsuzura.Client.Markdown.Outline
    ( activeOutlineHeadingIndex
    , extractOutlineHeadings
    , extractOutlineHeadingsFast
    , hasHeadingAnchorInBlocks
    )
import TamaTsuzura.Client.Markdown.Parser
    ( parseMarkdown
    , parseMarkdownLocated
    , parsePlainTextLocated
    , toggleTaskListAtLine
    )
import TamaTsuzura.Client.Markdown.Parser.Inline
    ( parseInlines
    , parsePlainTextInlines
    )
import TamaTsuzura.Client.Markdown.Render.Html
    ( escapeHtmlText
    , renderHtmlBodyFragmentWithOptions
    , renderPlainTextAsHtmlBodyFragmentWithOptions
    , renderPlainTextAsHtmlDocument
    , renderPlainTextAsHtmlDocumentWithLayout
    , renderStandaloneHtmlDocument
    , renderStandaloneHtmlDocumentWithLayout
    , renderStandaloneHtmlDocumentWithOptions
    )
import TamaTsuzura.Client.Markdown.Render.Miso
    ( evaluatePreviewSearch
    , firstPreviewMatchForLine
    , maxPreviewSearchMatches
    , pretokenizeCodeBlocks
    , renderLocatedMarkdownBlocks
    , renderLocatedMarkdownBlocksWithCodeCopy
    , renderLocatedMarkdownBlocksWithFullOptions
    , renderLocatedMarkdownBlocksWithOptions
    , renderLocatedMarkdownBlocksWithSearch
    , renderMarkdownBlocks
    , renderMarkdownBlocksWithCodeCopy
    , renderMarkdownView
    )
import TamaTsuzura.Client.Markdown.Render.Novel
    ( renderBlocksAsNovelPlainText
    )
