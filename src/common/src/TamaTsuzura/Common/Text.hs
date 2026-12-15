-- | 'ToText' および見出しスラッグ・Wiki リンク解析の後方互換ファサードモジュール。
-- 実体は 'TamaTsuzura.Common.ToText'・'TamaTsuzura.Common.Markdown.Inline'・
-- 'TamaTsuzura.Common.Markdown.Slug' に分離されており、新規・内部コードでは用途別モジュールを直接 import することを推奨する。
module TamaTsuzura.Common.Text
    ( ToText(..)
    , ParsedWikiLink(..)
    , parseWikiLinkAtWithMax
    , slugifyHeading
    , assignUniqueSlug
    , headingAnchorPrefix
    , toHeadingAnchorId
    , stripInlineMarkdownForSlug
    ) where

import           TamaTsuzura.Common.Markdown.Inline
    ( ParsedWikiLink(..)
    , parseWikiLinkAtWithMax
    )
import           TamaTsuzura.Common.Markdown.Slug
    ( assignUniqueSlug
    , headingAnchorPrefix
    , slugifyHeading
    , stripInlineMarkdownForSlug
    , toHeadingAnchorId
    )
import           TamaTsuzura.Common.ToText          (ToText(..))
