{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 見出しスラッグ生成・ルビ／傍点コア・共通 Markdown 構文スキャナの仕様テスト。
module MarkdownRubySpec
    ( spec
    ) where

import qualified Data.Char                          as Char
import qualified Data.Set                           as Set
import           Data.Text                          (Text)
import qualified Data.Text                          as Txt
import           TamaTsuzura.Common.DocLink
    ( ExtractedDocLink(..)
    , extractDocumentLinksWithSnippets
    )
import           TamaTsuzura.Common.Document
    ( DocumentFormat(..)
    , emptyTagSet
    , mkFolderPath
    )
import           TamaTsuzura.Common.Markdown.Frontmatter
    ( parseYamlScalar
    , renderYamlDoubleQuoted
    , splitLeadingFrontmatter
    )
import           TamaTsuzura.Common.Markdown.Inline (hasUnclosedBacktick)
import           TamaTsuzura.Common.Quantity        (positiveIntValue)
import           TamaTsuzura.Common.Ruby
    ( BoutenConvertMode(..)
    , MatchOutcome(..)
    , RubyConvertOptions(..)
    , RubyStyle(..)
    , defaultRubyConvertOptions
    , formatBoutenToken
    , formatRubyToken
    , isRubyKanjiChar
    , matchAozoraEscapeAt
    , matchBoutenAt
    , matchBraceRubyAt
    , matchExplicitAozoraRubyAt
    , matchKanjiShorthandRubyAt
    , normalizeRubyText
    , normalizeRubyTextInUtf16Range
    , stripRubyText
    , stripRubyTextInUtf16Range
    )
import           TamaTsuzura.Common.Search
    ( ParsedSearchQuery(..)
    , SearchMatchInfo(..)
    , computeSearchMatchInfo
    , matchesSearchFields
    , maxSearchMatchCountCap
    , parseSearchQueryText
    )
import           TamaTsuzura.Common.Text
    ( assignUniqueSlug
    , headingAnchorPrefix
    , slugifyHeading
    , stripInlineMarkdownForSlug
    , toHeadingAnchorId
    )
import           TamaTsuzura.Common.ToText          (ToText(..))
import           Test.Hspec
    ( Spec
    , describe
    , it
    , shouldBe
    , shouldSatisfy
    )
import           Test.QuickCheck
    ( counterexample
    , elements
    , forAll
    , listOf
    , property
    , withMaxSuccess
    )

-- | 見出しスラッグ・ルビ／傍点・共通 Markdown 構文の仕様スイート。
spec :: Spec
spec = do
    describe "Heading slugification (TamaTsuzura.Common.Text)" $ do
        it "slugifies ASCII/Japanese headings, deduplicates colliding suffixes, and strips inline link URLs" $ do
            slugifyHeading "Hello World!" `shouldBe` "hello-world"
            slugifyHeading "第1章 導入" `shouldBe` "第1章-導入"
            slugifyHeading "   !!!   " `shouldBe` "section"
            stripInlineMarkdownForSlug "[Link](https://example.com) and `code`" `shouldBe` "Link and code"
            stripInlineMarkdownForSlug "***タイトル*** と *a **b** c* と ~~打消~~" `shouldBe` "タイトル と a b c と 打消"
            stripInlineMarkdownForSlug "*a `b*c` d* and *x\\*y*" `shouldBe` "a b*c d and x*y"
            stripInlineMarkdownForSlug "[![Logo](logo.png)](https://example.com) [Wiki](https://en.wikipedia.org/wiki/Foo_(bar))"
                `shouldBe` "Logo Wiki"
            stripInlineMarkdownForSlug "![*alt*](img.png) <mailto:user@example.com> snake_case"
                `shouldBe` "*alt* user@example.com snake_case"
            -- M21 Phase 3: invalid link destinations, nested links, unclosed ***/___, tabs, and angle autolinks
            stripInlineMarkdownForSlug "[foo](bar baz) [empty]() [[inner](https://a.example)](https://b.example)"
                `shouldBe` "[foo](bar baz) [empty]() [inner](https://a.example)"
            stripInlineMarkdownForSlug "***unclosed and ___unclosed"
                `shouldBe` "***unclosed and ___unclosed"
            stripInlineMarkdownForSlug "*\tnot emph\t* <mailto:> <https://example.com>"
                `shouldBe` "*\tnot emph\t* <mailto:> https://example.com"
            let (s1, u1) = assignUniqueSlug Set.empty "Foo"
                (s2, u2) = assignUniqueSlug u1 "Foo"
                (s3, _)  = assignUniqueSlug u2 "Foo 1"
            [s1, s2, s3] `shouldBe` ["foo", "foo-1", "foo-1-1"]

        it "satisfies non-emptiness, safe characters, and idempotency (QuickCheck)" $
            property $ \ str ->
                let slug :: Text
                    slug = slugifyHeading (Txt.pack str)
                in  not (Txt.null slug)
                        && not (Txt.any Char.isControl slug)
                        && not (Txt.any Char.isSpace slug)
                        && slugifyHeading slug == slug

        it "prefixes heading anchor IDs idempotently and handles bare autolinks, escapes, and arbitrary markdown syntax" $ do
            toHeadingAnchorId "intro" `shouldBe` headingAnchorPrefix <> "intro"
            toHeadingAnchorId (headingAnchorPrefix <> "intro") `shouldBe` headingAnchorPrefix <> "intro"
            toHeadingAnchorId (toHeadingAnchorId "第1章-導入") `shouldBe` headingAnchorPrefix <> "第1章-導入"
            stripInlineMarkdownForSlug "See https://example.com/path_(1). and \\*lit\\* and `` `code` ``"
                `shouldBe` "See https://example.com/path_(1). and *lit* and `code`"
            stripInlineMarkdownForSlug "日本語_テスト_文字列 と foo_bar_baz"
                `shouldBe` "日本語テスト文字列 と foo_bar_baz"
            stripInlineMarkdownForSlug "第一章 ｜序曲《プロローグ》 と 漢字《かんじ》 と {東京|とうきょう} と 《《強調》》"
                `shouldBe` "第一章 序曲 と 漢字 と 東京 と 強調"
            stripInlineMarkdownForSlug "漢字｜《カッコ》 と ｜《《非傍点》》 と 漢字\\《抑止》"
                `shouldBe` "漢字《カッコ》 と 《《非傍点》》 と 漢字《抑止》"

        it "handles pathological long malformed headings in linear time without losing subsequent valid syntax (M33 Phase 2)" $ do
            -- Unclosed emphasis, brackets, link parens, and repeated backticks must finish in O(N)
            let manyStars :: Text
                manyStars = Txt.replicate 8000 "*a "
                manyUnderscores :: Text
                manyUnderscores = Txt.replicate 8000 "_a "
                manyTildes :: Text
                manyTildes = Txt.replicate 8000 "~~a "
                manyBrackets :: Text
                manyBrackets = Txt.replicate 8000 "[" <> "[ok](https://example.com)"
                manyOpenParens :: Text
                manyOpenParens = Txt.replicate 4000 "[a](" <> "[ok](https://example.com)"
                manyPairedTicks :: Text
                manyPairedTicks = Txt.replicate 4000 "`a "
                manyMixed :: Text
                manyMixed = Txt.replicate 4000 "` * _ ~~ [ ![ " <> "**end**"
                nestedBalancedBrackets :: Text
                nestedBalancedBrackets = Txt.replicate 4000 "[" <> Txt.replicate 4000 "]"
                nestedInvalidDestParens :: Text
                nestedInvalidDestParens = Txt.replicate 2000 "[a](" <> "x bad" <> Txt.replicate 2000 ")"
                nestedUnclosedAngleDest :: Text
                nestedUnclosedAngleDest = Txt.replicate 2000 "[a](<" <> "no-gt" <> Txt.replicate 2000 ")"
            stripInlineMarkdownForSlug manyStars `shouldBe` manyStars
            stripInlineMarkdownForSlug manyUnderscores `shouldBe` manyUnderscores
            stripInlineMarkdownForSlug manyTildes `shouldBe` manyTildes
            stripInlineMarkdownForSlug manyBrackets `shouldBe` (Txt.replicate 8000 "[" <> "ok")
            stripInlineMarkdownForSlug manyOpenParens `shouldBe` (Txt.replicate 4000 "[a](" <> "ok")
            stripInlineMarkdownForSlug manyPairedTicks `shouldBe` Txt.replicate 2000 "a a "
            Txt.isSuffixOf "end" (stripInlineMarkdownForSlug manyMixed) `shouldBe` True
            stripInlineMarkdownForSlug nestedBalancedBrackets `shouldBe` nestedBalancedBrackets
            stripInlineMarkdownForSlug nestedInvalidDestParens `shouldBe` nestedInvalidDestParens
            stripInlineMarkdownForSlug nestedUnclosedAngleDest `shouldBe` nestedUnclosedAngleDest
            -- Escaped brackets and angle-bracket destinations with valid titles still resolve cleanly
            stripInlineMarkdownForSlug "[foo\\]bar](https://example.com) [ang](<https://example.com/a b> \"t\")"
                `shouldBe` "foo]bar ang"
            -- Early whitespace rejection must not poison subsequent valid emphasis
            stripInlineMarkdownForSlug "* not emph *real*" `shouldBe` "* not emph real"

        it "satisfies toHeadingAnchorId idempotency and stripInlineMarkdownForSlug safety (QuickCheck)" $
            forAll (listOf (elements ("abc日本語漢字々 123*_~`[]()<>\\!:/.-｜|《》{}" :: [Char]))) $ \ rawChars ->
                let rawTxt :: Text
                    rawTxt = Txt.pack rawChars
                    stripped :: Text
                    stripped = stripInlineMarkdownForSlug rawTxt
                    slug :: Text
                    slug = slugifyHeading stripped
                    anchorId :: Text
                    anchorId = toHeadingAnchorId slug
                in  Txt.isPrefixOf headingAnchorPrefix anchorId
                        && toHeadingAnchorId anchorId == anchorId
                        && not (Txt.null slug)
                        && not (Txt.any Char.isControl anchorId)
                        && not (Txt.any Char.isSpace anchorId)

    describe "Ruby and bouten pure core (TamaTsuzura.Common.Ruby)" $ do
        it "classifies BMP, supplementary CJK kanji, and idiomatic symbols accurately" $ do
            isRubyKanjiChar '漢' `shouldBe` True
            isRubyKanjiChar '々' `shouldBe` True
            isRubyKanjiChar '〆' `shouldBe` True
            isRubyKanjiChar '〇' `shouldBe` True
            isRubyKanjiChar 'ヶ' `shouldBe` True
            isRubyKanjiChar 'ヵ' `shouldBe` True
            isRubyKanjiChar '\x2000B' `shouldBe` True  -- CJK Ext B
            isRubyKanjiChar '\x2EBF0' `shouldBe` True  -- CJK Ext I
            isRubyKanjiChar '\x30000' `shouldBe` True  -- CJK Ext G
            isRubyKanjiChar 'あ' `shouldBe` False
            isRubyKanjiChar 'ア' `shouldBe` False
            isRubyKanjiChar 'A' `shouldBe` False

        it "validates low-level bouten, escape, explicit ruby, brace ruby, and kanji shorthand matchers" $ do
            matchBoutenAt "《《強調》》後" `shouldBe` MatchFound "強調" "後"
            matchBoutenAt "《《   》》" `shouldBe` MatchRejected
            matchBoutenAt "《《《強調》》》" `shouldBe` MatchRejected
            matchBoutenAt "《《未閉鎖" `shouldBe` MatchUnclosedEof

            matchAozoraEscapeAt "｜《カッコ》" `shouldBe` Just ("《", "カッコ》")
            matchAozoraEscapeAt "|《《傍点抑止》》" `shouldBe` Just ("《《", "傍点抑止》》")
            matchAozoraEscapeAt "｜《未閉鎖" `shouldBe` Just ("《", "未閉鎖")

            matchExplicitAozoraRubyAt "｜親文字《ルビ》後" `shouldBe` MatchFound ("親文字", "ルビ") "後"
            matchExplicitAozoraRubyAt "|親文字《ルビ》後" `shouldBe` MatchFound ("親文字", "ルビ") "後"
            matchExplicitAozoraRubyAt "| 《注記》" `shouldBe` MatchRejected
            matchExplicitAozoraRubyAt ("｜" <> Txt.replicate 64 "漢" <> "《" <> Txt.replicate 128 "あ" <> "》")
                `shouldBe` MatchFound (Txt.replicate 64 "漢", Txt.replicate 128 "あ") ""
            matchExplicitAozoraRubyAt ("｜" <> Txt.replicate 65 "漢" <> "《r》") `shouldBe` MatchRejected
            matchExplicitAozoraRubyAt ("｜漢《" <> Txt.replicate 129 "あ" <> "》") `shouldBe` MatchRejected

            matchBraceRubyAt "{東京|とうきょう}後" `shouldBe` MatchFound ("東京", "とうきょう") "後"
            matchBraceRubyAt "{a|b|c}" `shouldBe` MatchRejected
            matchBraceRubyAt "{ |r}" `shouldBe` MatchRejected
            matchBraceRubyAt "{b| }" `shouldBe` MatchRejected

            matchKanjiShorthandRubyAt "これは漢字" "《かんじ》です"
                `shouldBe` MatchFound ("これは", "漢字", "かんじ") "です"
            matchKanjiShorthandRubyAt "これはかな" "《ルビ》"
                `shouldBe` MatchRejected
            matchKanjiShorthandRubyAt (Txt.replicate 65 "漢") "《かん》"
                `shouldBe` MatchRejected

        it "normalizes mixed ruby/bouten styles, falls back on incompatible characters, and converts backslash escapes on request" $ do
            let sample :: Text
                sample = "｜漢字《かんじ》と|魔法《マジック》と{超電磁砲|レールガン}と昨日｜今日《きょう》と《《強調》》"
            normalizeRubyText defaultRubyConvertOptions sample
                `shouldBe` "漢字《かんじ》と魔法《マジック》と超電磁砲《レールガン》と昨日｜今日《きょう》と《《強調》》"
            normalizeRubyText (defaultRubyConvertOptions { rubyStyle = RubyAozoraExplicit }) sample
                `shouldBe` "｜漢字《かんじ》と｜魔法《マジック》と｜超電磁砲《レールガン》と昨日｜今日《きょう》と《《強調》》"
            normalizeRubyText (defaultRubyConvertOptions { rubyStyle = RubyHalfPipeAozora }) sample
                `shouldBe` "|漢字《かんじ》と|魔法《マジック》と|超電磁砲《レールガン》と昨日|今日《きょう》と《《強調》》"
            normalizeRubyText (defaultRubyConvertOptions { rubyStyle = RubyMarkdownBrace }) sample
                `shouldBe` "{漢字|かんじ}と{魔法|マジック}と{超電磁砲|レールガン}と昨日{今日|きょう}と《《強調》》"

            -- Bouten modes (including idempotent RubyAozoraAuto + BoutenToRubyDots)
            let narouOpts :: RubyConvertOptions
                narouOpts = RubyConvertOptions RubyAozoraAuto BoutenToRubyDots True
            normalizeRubyText narouOpts "前《《強調》》と漢字\\《カッコ》"
                `shouldBe` "前｜強《・》調《・》と漢字｜《カッコ》"
            normalizeRubyText narouOpts (normalizeRubyText narouOpts "前《《強調》》と漢字\\《カッコ》")
                `shouldBe` "前｜強《・》調《・》と漢字｜《カッコ》"

            normalizeRubyText (defaultRubyConvertOptions { boutenMode = BoutenToAozoraNote }) "これは《《強調》》です"
                `shouldBe` "これは強調［＃「強調」に傍点］です"
            normalizeRubyText (defaultRubyConvertOptions { boutenMode = BoutenStrip }) "これは《《強調》》です"
                `shouldBe` "これは強調です"

            -- Incompatible characters fall back safely instead of producing invalid syntax
            normalizeRubyText (defaultRubyConvertOptions { rubyStyle = RubyMarkdownBrace }) "｜a{b}《r》"
                `shouldBe` "｜a{b}《r》"
            normalizeRubyText (defaultRubyConvertOptions { rubyStyle = RubyAozoraExplicit }) "{a｜b|r}"
                `shouldBe` "{a｜b|r}"
            -- BoutenToRubyDots skips spaces and forbidden base characters for target style
            formatBoutenToken RubyMarkdownBrace BoutenToRubyDots Nothing "a b|"
                `shouldBe` "{a|・} {b|・}|"
            formatRubyToken RubyAozoraAuto (Just '昨') "今日" "きょう"
                `shouldBe` Just "｜今日《きょう》"

            -- Code fences and inline code spans are strictly protected
            let withCode :: Text
                withCode = Txt.unlines
                    [ "本文 {漢字|かんじ} と `{保護|ほご}`"
                    , "```"
                    , "{コード内|こーどない} 《《保護》》 漢字\\《保護》"
                    , "```"
                    , "後続 {東京|とうきょう}"
                    ]
            normalizeRubyText narouOpts withCode
                `shouldBe` Txt.unlines
                    [ "本文 漢字《かんじ》 と `{保護|ほご}`"
                    , "```"
                    , "{コード内|こーどない} 《《保護》》 漢字\\《保護》"
                    , "```"
                    , "後続 東京《とうきょう》"
                    ]

        it "preserves full-document context (preceding kanji, UTF-16 offsets, code fences) for selection-range transforms and stripping" $ do
            -- Selecting only "{今日|きょう}" immediately after kanji "昨日" preserves explicit "｜" under RubyAozoraAuto
            let txt1 :: Text
                txt1 = "昨日{今日|きょう}と{明日|あした}"
                (res1, mNextSel1) = normalizeRubyTextInUtf16Range defaultRubyConvertOptions (Just (2, 10)) txt1
            res1 `shouldBe` "昨日｜今日《きょう》と{明日|あした}"
            mNextSel1 `shouldBe` Just (2, 10)

            -- UTF-16 surrogate pair (emoji = 2 code units) before selection
            let txtEmoji :: Text
                txtEmoji = "📝{漢字|かんじ}"
                (resEmoji, mSelEmoji) = normalizeRubyTextInUtf16Range defaultRubyConvertOptions (Just (2, 10)) txtEmoji
            resEmoji `shouldBe` "📝漢字《かんじ》"
            mSelEmoji `shouldBe` Just (2, 9)

            -- Selection inside fenced code block stays protected
            let fenced :: Text
                fenced = "```\n{保護|ほご}\n```\n"
                (resFenced, _) = normalizeRubyTextInUtf16Range defaultRubyConvertOptions (Just (4, 11)) fenced
            resFenced `shouldBe` fenced

            -- Stripping ruby with/without bouten
            stripRubyText False "｜漢字《かんじ》と{東京|とうきょう}と《《強調》》と`{残す|のこす}`"
                `shouldBe` "漢字と東京と《《強調》》と`{残す|のこす}`"
            stripRubyText True "｜漢字《かんじ》と{東京|とうきょう}と《《強調》》"
                `shouldBe` "漢字と東京と強調"
            let (strippedSel, mStrippedRange) = stripRubyTextInUtf16Range False (Just (0, 8)) "{漢字|かんじ}{東京|とうきょう}"
            strippedSel `shouldBe` "漢字{東京|とうきょう}"
            mStrippedRange `shouldBe` Just (0, 2)

        it "preserves meaning and idempotency after open pipes, escaped backslash pairs, and over-64-char unclosed openers" $ do
            -- Preceding unclosed pipe must prevent RubyAozoraAuto from omitting explicit '｜'
            normalizeRubyText defaultRubyConvertOptions "|あ{漢字|かんじ}"
                `shouldBe` "|あ｜漢字《かんじ》"
            normalizeRubyText defaultRubyConvertOptions "|あ｜漢字《かんじ》"
                `shouldBe` "|あ｜漢字《かんじ》"
            let dotOpts :: RubyConvertOptions
                dotOpts = defaultRubyConvertOptions { boutenMode = BoutenToRubyDots }
            normalizeRubyText dotOpts "|あ《《強》》" `shouldBe` "|あ｜強《・》"
            normalizeRubyText dotOpts "《《| 漢》》" `shouldBe` "| ｜漢《・》"
            formatBoutenToken RubyAozoraAuto BoutenToRubyDots Nothing "| 漢" `shouldBe` "| ｜漢《・》"

            -- Self-contained escaped backslash pair "\\" must not suppress following ruby/bouten formatting
            normalizeRubyText dotOpts "\\\\《《あ》》" `shouldBe` "\\\\｜あ《・》"
            normalizeRubyText (dotOpts { rubyStyle = RubyAozoraExplicit }) "\\\\《《強調》》"
                `shouldBe` "\\\\｜強《・》｜調《・》"
            normalizeRubyText (defaultRubyConvertOptions { rubyStyle = RubyMarkdownBrace }) "\\\\｜漢字《かんじ》"
                `shouldBe` "\\\\{漢字|かんじ}"

            -- Over-64-char unclosed openers must not suppress subsequent valid ruby tokens
            let longPrefixPipe :: Text
                longPrefixPipe = "｜" <> Txt.replicate 70 "a" <> "{漢字|かんじ}"
                longPrefixBrace :: Text
                longPrefixBrace = "{" <> Txt.replicate 70 "a" <> "{漢字|かんじ}"
            normalizeRubyText defaultRubyConvertOptions longPrefixPipe
                `shouldBe` ("｜" <> Txt.replicate 70 "a" <> "｜漢字《かんじ》")
            normalizeRubyText defaultRubyConvertOptions longPrefixBrace
                `shouldBe` ("{" <> Txt.replicate 70 "a" <> "漢字《かんじ》")

            -- Linear-time stress check on hostile long unclosed pipe runs and dense ruby lines
            let hostilePipes :: Text
                hostilePipes = Txt.replicate 500 ("｜" <> Txt.replicate 70 "a")
                denseRuby :: Text
                denseRuby = Txt.replicate 1000 "{漢|a}"
            normalizeRubyText defaultRubyConvertOptions hostilePipes `shouldBe` hostilePipes
            normalizeRubyText defaultRubyConvertOptions denseRuby `shouldBe` Txt.replicate 1000 "漢《a》"

            -- Unclosed '{' before ruby/bouten must not collide with RubyHalfPipeAozora's ASCII '|' into a new brace ruby
            let halfPipeOpts :: RubyConvertOptions
                halfPipeOpts = RubyConvertOptions RubyHalfPipeAozora BoutenToRubyDots False
                halfPipeKeepOpts :: RubyConvertOptions
                halfPipeKeepOpts = RubyConvertOptions RubyHalfPipeAozora BoutenKeepKakuyomu False
                openBraceCollision :: Text
                openBraceCollision = "{a｜1字漢}}《}｜》"
                openBraceChained :: Text
                openBraceChained = "{a｜漢《かん》｜次}《つぎ》"
            normalizeRubyText halfPipeOpts openBraceCollision `shouldBe` openBraceCollision
            normalizeRubyText halfPipeOpts openBraceChained `shouldBe` openBraceChained
            -- BoutenToRubyDots under openBrace falls back to fullwidth '｜' to preserve emphasis without colliding with '{'
            normalizeRubyText halfPipeOpts "{a《《漢》》}" `shouldBe` "{a｜漢《・》}"
            normalizeRubyText halfPipeOpts (normalizeRubyText halfPipeOpts "{a《《漢》》}") `shouldBe` "{a｜漢《・》}"
            -- Bouten containing '{' or '}' tracks token-aware openBrace without leaking '{' from formatted ruby tokens
            normalizeRubyText halfPipeOpts "《《{》》｜漢《かん》" `shouldBe` "|{《・》|漢《かん》"
            normalizeRubyText halfPipeOpts (normalizeRubyText halfPipeOpts "《《{》》｜漢《かん》") `shouldBe` "|{《・》|漢《かん》"
            normalizeRubyText halfPipeOpts "{a《《b}c{》》｜漢《かん》" `shouldBe` "{a｜b《・》｜}《・》|c《・》|{《・》|漢《かん》"
            normalizeRubyText halfPipeOpts (normalizeRubyText halfPipeOpts "{a《《b}c{》》｜漢《かん》") `shouldBe` "{a｜b《・》｜}《・》|c《・》|{《・》|漢《かん》"
            normalizeRubyText halfPipeKeepOpts "《《{》》｜漢《かん》" `shouldBe` "《《{》》|漢《かん》"
            -- Escaped '\{' must not trigger openBrace suppression
            normalizeRubyText halfPipeOpts "\\{《《漢》》}" `shouldBe` "\\{|漢《・》}"
            normalizeRubyText halfPipeOpts "\\{｜漢《かん》}" `shouldBe` "\\{|漢《かん》}"
            -- openBrace reset paths: '}', inline code, ASCII '|', escaped '\}', and '}' across 256-char flush boundary
            normalizeRubyText halfPipeOpts "{a}｜漢《かん》" `shouldBe` "{a}|漢《かん》"
            normalizeRubyText halfPipeOpts "{a`x`｜漢《かん》" `shouldBe` "{a`x`|漢《かん》"
            normalizeRubyText halfPipeOpts "{a|b｜漢《かん》" `shouldBe` "{a|b|漢《かん》"
            normalizeRubyText halfPipeOpts "{a\\}｜漢《かん》" `shouldBe` "{a\\}|漢《かん》"
            let flushedBraceReset :: Text
                flushedBraceReset = "{" <> Txt.replicate 210 "a" <> "}" <> Txt.replicate 80 "b" <> "｜漢《かん》"
            normalizeRubyText halfPipeOpts flushedBraceReset
                `shouldBe` ("{" <> Txt.replicate 210 "a" <> "}" <> Txt.replicate 80 "b" <> "|漢《かん》")

        it "handles bouten idempotency edge cases (nested {a|b}, adjacent backticks, fence creation, and boundary tokens)" $ do
            let allOpts :: [RubyConvertOptions]
                allOpts =
                    [ RubyConvertOptions st bm convBs
                    | st     <- [minBound .. maxBound]
                    , bm     <- [minBound .. maxBound]
                    , convBs <- [False, True]
                    ]
                assertIdempotent :: Text -> IO ()
                assertIdempotent sampleTxt =
                    mapM_
                        (\ opts ->
                            let once = normalizeRubyText opts sampleTxt
                            in  normalizeRubyText opts once `shouldBe` once
                        )
                        allOpts

            -- 1. Nested brace ruby inside bouten under BoutenStrip / BoutenToAozoraNote
            normalizeRubyText (defaultRubyConvertOptions { boutenMode = BoutenStrip }) "《《{a|b}》》"
                `shouldBe` "｜a《b》"
            normalizeRubyText (defaultRubyConvertOptions { boutenMode = BoutenToAozoraNote }) "《《{a|b}》》"
                `shouldBe` "｜a《b》［＃「｜a《b》」に傍点］"
            normalizeRubyText (RubyConvertOptions RubyMarkdownBrace BoutenStrip False) "《《{a|b}》》"
                `shouldBe` "{a|b}"

            -- 2. Backtick inside bouten adjacent to inline code span must preserve code span & stay idempotent
            normalizeRubyText (defaultRubyConvertOptions { boutenMode = BoutenStrip }) "《《`》》`｜漢《かん》`"
                `shouldBe` "《《`》》`｜漢《かん》`"
            normalizeRubyText (defaultRubyConvertOptions { boutenMode = BoutenToRubyDots }) "《《`》》`｜漢《かん》`"
                `shouldBe` "《《`》》`｜漢《かん》`"
            normalizeRubyText (defaultRubyConvertOptions { boutenMode = BoutenToAozoraNote }) "《《`{a|b}》》"
                `shouldBe` "《《`{a|b}》》"

            -- 3. Bouten expansion must never synthesize a new fenced code block delimiter
            let tildeFenceHazard :: Text
                tildeFenceHazard = "《《~~~》》\n~~~\n｜漢《かん》"
            normalizeRubyText (defaultRubyConvertOptions { boutenMode = BoutenStrip }) tildeFenceHazard
                `shouldBe` tildeFenceHazard

            -- 4. Range-limited normalization tracks converged UTF-16 selection accurately
            let rangeSrc :: Text
                rangeSrc = "前《《{a|b}》》後{c|d}"
                (rangeOut, mNextRange) =
                    normalizeRubyTextInUtf16Range
                        (defaultRubyConvertOptions { boutenMode = BoutenStrip })
                        (Just (1, 10))
                        rangeSrc
            rangeOut `shouldBe` "前｜a《b》後{c|d}"
            mNextRange `shouldBe` Just (1, 6)

            -- 5. Strict idempotency across all 32 option combinations for all adversarial edge cases
            mapM_ assertIdempotent
                [ "《《{a|b}》》"
                , "《《{漢|かん}》》"
                , "《《漢《かん》》》"
                , "《《《《強調》》》》"
                , "《《`》》`｜漢《かん》`"
                , "《《`》》a`｜漢《かん》`"
                , "《《```》》\n```\n｜漢《かん》"
                , tildeFenceHazard
                , "《《|》》a《b》"
                , "《《｜a》》《b》"
                , "《《漢》》《かん》"
                , "《《{a》》|b}"
                , "{a《《|b}》》"
                , "{a《《|》》b}"
                , "《《\\》》《"
                , "《《\\》》｜漢《かん》"
                , "《《\\》》《《強調》》"
                , "\\《《《漢|a《b》"
                , "{｜漢《かん》|｜漢《かん》|}漢《かん》"
                , "|《《a》》《b》"
                , "漢《漢《かん》`》|a《b》`"
                , "|a`b`{漢|かん}"
                , "{a|漢《かん》|b}"
                , "{x{漢|かん}|y}"
                , "{a|x{漢|かん}y}"
                , "{a`b|`c|漢《かん》}"
                , "{|漢《かん》|x}"
                , "漢《かん》|\\《｜漢《かん》漢｜``{a|b}》~~~{漢|かん}》`｜漢《かん》｜漢《かん》{》```《《{｜漢《かん》```漢》》``|a《b》"
                ]

        it "normalizes bouten and explicit ruby normally after escaped \\《 without suppressing the rest of the line" $ do
            let braceOpts :: RubyConvertOptions
                braceOpts = RubyConvertOptions RubyMarkdownBrace BoutenStrip False
                dotOpts :: RubyConvertOptions
                dotOpts = RubyConvertOptions RubyAozoraExplicit BoutenToRubyDots False
            normalizeRubyText braceOpts "\\《前置《《強調》》と｜漢字《かんじ》"
                `shouldBe` "\\《前置強調と{漢字|かんじ}"
            normalizeRubyText dotOpts "\\《前置《《強調》》"
                `shouldBe` "\\《前置｜強《・》｜調《・》"
            normalizeRubyText braceOpts "| col | \\《前置｜漢字《かんじ》 |"
                `shouldBe` "| col | \\《前置{漢字|かんじ} |"
            -- Escaped \\《 immediately after | does not parse as a ruby with base \"\\\", while \\\\《 (escaped backslash) does
            matchExplicitAozoraRubyAt "|\\《かん》" `shouldBe` MatchRejected
            matchExplicitAozoraRubyAt "|\\\\《かん》" `shouldBe` MatchFound ("\\\\", "かん") ""

        it "satisfies strict idempotency for normalizeRubyText across all RubyStyle, BoutenConvertMode, and backslash-escape combinations (QuickCheck)" $
            forAll (listOf (elements ("漢字々あa 1｜|《》{}\\_`*\n" :: [Char]))) $ \ rawChars ->
                let txt :: Text
                    txt = Txt.pack rawChars
                    allOpts :: [RubyConvertOptions]
                    allOpts =
                        [ RubyConvertOptions st bm convBs
                        | st     <- [minBound .. maxBound]
                        , bm     <- [minBound .. maxBound]
                        , convBs <- [False, True]
                        ]
                in  all (\ opts -> let once = normalizeRubyText opts txt in normalizeRubyText opts once == once) allOpts

        it "satisfies strict idempotency on adversarial structured bouten/ruby/code-span/fence fragments (QuickCheck)" $
            withMaxSuccess 1000 $
                forAll
                    (listOf (elements
                        [ "《《", "》》", "{a|b}", "{漢|かん}", "｜漢《かん》", "|a《b》", "漢《かん》"
                        , "`", "``", "```", "~~~", "\\", "｜", "|", "{", "}", "《", "》", "漢", "a", " ", "\n"
                        ]))
                    $ \ frags ->
                        let txt :: Text
                            txt = Txt.concat frags
                            allOpts :: [RubyConvertOptions]
                            allOpts =
                                [ RubyConvertOptions st bm convBs
                                | st     <- [minBound .. maxBound]
                                , bm     <- [minBound .. maxBound]
                                , convBs <- [False, True]
                                ]
                            findFailure :: Maybe (RubyConvertOptions, Text, Text)
                            findFailure = foldr step Nothing allOpts
                              where
                                step :: RubyConvertOptions -> Maybe (RubyConvertOptions, Text, Text) -> Maybe (RubyConvertOptions, Text, Text)
                                step opts acc =
                                    let once :: Text
                                        once = normalizeRubyText opts txt
                                        twice :: Text
                                        twice = normalizeRubyText opts once
                                    in  if twice == once then acc else Just (opts, once, twice)
                        in  case findFailure of
                                Nothing -> property True
                                Just (opts, once, twice) ->
                                    counterexample
                                        ("opts=" <> show opts <> "\ntxt=" <> show txt <> "\nonce=" <> show once <> "\ntwice=" <> show twice)
                                        False

    describe "M75 Phase 2 Common.Markdown.* and O(N) scan invariants" $ do
        it "handles escaped backtick run splitting accurately in Common.Ruby without O(N^2) regression" $ do
            -- \`` splits a run of 2 backticks into an escaped ` followed by a live single ` that pairs with the closing `
            stripRubyText True "\\``漢字《かんじ》`" `shouldBe` "\\``漢字《かんじ》`"
            -- \` consumes the only opening backtick, so the trailing ` is unclosed and ruby is stripped
            stripRubyText True "\\`漢字《かんじ》`" `shouldBe` "\\`漢字`"
            -- Backticks inside ruby readings must not desynchronize subsequent inline code spans
            stripRubyText True "｜親《`》`漢字《かんじ》`" `shouldBe` "親`漢字《かんじ》`"
            -- Pathological unclosed backtick runs remain linear
            let manyUnclosed :: Text
                manyUnclosed = Txt.concat [Txt.replicate k "`" <> "x" | k <- [1 .. 60]] <> "漢字《かんじ》"
            stripRubyText True manyUnclosed `shouldSatisfy` Txt.isSuffixOf "漢字"
            hasUnclosedBacktick manyUnclosed `shouldBe` True
            hasUnclosedBacktick (Txt.replicate 2000 "`a` ") `shouldBe` False

        it "does not misclassify horizontal rules as YAML frontmatter in Common.DocLink and round-trips YAML scalars" $ do
            let hrDoc :: Text
                hrDoc = Txt.unlines
                    [ "---"
                    , "[[FirstLink]]"
                    , "---"
                    , "[[SecondLink]]"
                    ]
            map fst (extractDocumentLinksWithSnippets FormatMarkdown hrDoc)
                `shouldBe` [LinkByTitle "FirstLink", LinkByTitle "SecondLink"]
            splitLeadingFrontmatter ["---", "[[FirstLink]]", "---"] `shouldBe` Nothing
            splitLeadingFrontmatter ["---", "title: Sample", "---", "body"]
                `shouldBe` Just (["---", "title: Sample", "---"], ["body"])
            -- YAML 1.2 double-quoted scalar round-trip including quotes, newlines, and line separators
            let tricky :: Text
                tricky = "a \"quoted\" \\line\n\t\x2028\x2029end"
            parseYamlScalar (renderYamlDoubleQuoted tricky) `shouldBe` Just (Just tricky)
            -- Pathological unclosed backticks in DocLink
            let unclosedDoc :: Text
                unclosedDoc = Txt.replicate 3000 "`a " <> "[[TargetDoc]]"
            map fst (extractDocumentLinksWithSnippets FormatMarkdown unclosedDoc)
                `shouldBe` [LinkByTitle "TargetDoc"]

        it "computes bounded search match info with accurate earliest line and snippet when cap is reached" $ do
            let prefix :: Text
                prefix = "intro line\nneedleEarly here\n"
                manyHits :: Text
                manyHits = Txt.replicate 1200 "alpha "
                trailing :: Text
                trailing = Txt.replicate 20000 "z"
                body :: Text
                body = prefix <> manyHits <> trailing
                pq :: ParsedSearchQuery
                pq = parseSearchQueryText "alpha needleEarly"
            case computeSearchMatchInfo pq "タイトル" body Nothing emptyTagSet of
                Nothing -> fail "Expected SearchMatchInfo"
                Just info -> do
                    positiveIntValue info.matchCount `shouldBe` maxSearchMatchCountCap
                    fmap positiveIntValue info.firstHitLine `shouldBe` Just 2
                    info.snippet `shouldSatisfy` Txt.isInfixOf "needleEarly"
                    info.snippet `shouldSatisfy` Txt.isSuffixOf "…"
            matchesSearchFields (parseSearchQueryText "work") "無題" "本文" (either (const Nothing) Just (mkFolderPath "work/notes")) emptyTagSet
                `shouldBe` True

        it "delegates Show to ToText for RubyStyle and BoutenConvertMode (RF-XCT-01)" $ do
            map toText ([minBound .. maxBound] :: [RubyStyle])
                `shouldBe` ["aozora_auto", "aozora_explicit", "half_pipe_aozora", "markdown_brace"]
            map show ([minBound .. maxBound] :: [RubyStyle])
                `shouldBe` ["aozora_auto", "aozora_explicit", "half_pipe_aozora", "markdown_brace"]
            map toText ([minBound .. maxBound] :: [BoutenConvertMode])
                `shouldBe` ["keep_kakuyomu", "ruby_dots", "aozora_note", "strip"]
            map show ([minBound .. maxBound] :: [BoutenConvertMode])
                `shouldBe` ["keep_kakuyomu", "ruby_dots", "aozora_note", "strip"]

