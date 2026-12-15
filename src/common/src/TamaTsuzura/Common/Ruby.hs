-- | ルビ（振り仮名）および傍点（圏点）記法の純粋な解析・整形・変換コアを再エクスポートするファサードモジュール。
-- 実体は 'TamaTsuzura.Common.Ruby.Parser'、'TamaTsuzura.Common.Ruby.Format'、
-- および 'TamaTsuzura.Common.Ruby.Transform' へ分割配置されている。
module TamaTsuzura.Common.Ruby
    ( -- * 構文制限・文字種判定
      maxRubyBaseLength
    , maxRubyReadingLength
    , isRubyKanjiChar
    , isRubyEscapeChar
    , isValidAozoraBase
    , isValidAozoraReading
    , isValidBraceBase
    , isValidBraceReading
    , isValidBoutenBody
      -- * 低レベルインラインスキャナ (O(1)〜O(N) 保証)
    , MatchOutcome(..)
    , matchBoutenAt
    , matchAozoraEscapeAt
    , matchExplicitAozoraRubyAt
    , matchBraceRubyAt
    , matchKanjiShorthandRubyAt
    , splitTrailingKanjiBounded
      -- * ルビ・傍点変換スタイルおよび純粋変換関数
    , RubyStyle(..)
    , BoutenConvertMode(..)
    , RubyConvertOptions(..)
    , defaultRubyConvertOptions
    , canFormatRubyInStyle
    , formatRubyToken
    , formatRubyTokenWith
    , formatBoutenToken
    , formatBoutenTokenWith
    , normalizeRubyText
    , normalizeRubyTextInUtf16Range
    , stripRubyText
    , stripRubyTextInUtf16Range
    ) where

import           TamaTsuzura.Common.Ruby.Format
    ( BoutenConvertMode(..)
    , RubyConvertOptions(..)
    , RubyStyle(..)
    , canFormatRubyInStyle
    , defaultRubyConvertOptions
    , formatBoutenToken
    , formatBoutenTokenWith
    , formatRubyToken
    , formatRubyTokenWith
    )
import           TamaTsuzura.Common.Ruby.Parser
    ( MatchOutcome(..)
    , isRubyEscapeChar
    , isRubyKanjiChar
    , isValidAozoraBase
    , isValidAozoraReading
    , isValidBoutenBody
    , isValidBraceBase
    , isValidBraceReading
    , matchAozoraEscapeAt
    , matchBoutenAt
    , matchBraceRubyAt
    , matchExplicitAozoraRubyAt
    , matchKanjiShorthandRubyAt
    , maxRubyBaseLength
    , maxRubyReadingLength
    , splitTrailingKanjiBounded
    )
import           TamaTsuzura.Common.Ruby.Transform
    ( normalizeRubyText
    , normalizeRubyTextInUtf16Range
    , stripRubyText
    , stripRubyTextInUtf16Range
    )
