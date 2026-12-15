{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings   #-}

-- | Markdown 構造ツール ('MarkdownStructureTools')、日本語文章校正 ('JapaneseProseLint')、
-- 対話的接頭辞／接尾辞付与、多言語化 (M70/M76 v3)、および病的入力線形時間保証 (M75) の仕様テスト。
module StructureLintSpec
    ( spec
    ) where

import           Data.Either                                        (isLeft)
import qualified Data.Map.Strict                                    as Map
import           Data.Text                                          (Text)
import qualified Data.Text                                          as Txt
import           TamaTsuzura.Common.Document                        (DocumentBody(..), DocumentFormat(..))
import           TamaTsuzura.Common.Text                            (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandExecutionProfile(..)
    , CommandId(..)
    , DiagnosticQuickFix(..)
    , DiagnosticRange(..)
    , DiagnosticSeverity(..)
    , ExtensionCommand(..)
    , ExtensionContext(..)
    , ExtensionDiagnostic(..)
    , ExtensionDocumentMeta(..)
    , ExtensionError(..)
    , ExtensionErrorCode(..)
    , ExtensionMetadataPatch(..)
    , ExtensionResult(..)
    , PatchField(..)
    , ResolvedLocale(..)
    , TextSelection(..)
    , defaultExtensionContext
    , findExtensionCommand
    , profilePromptsOnRun
    , resolveExtensionError
    , resolveLocalizedText
    , runExtensionCommand
    )
import           TamaTsuzura.Extensions.JapaneseManuscriptFormatter
    ( addParagraphIndentBody
    , japaneseManuscriptFormatterExtension
    , normalizeNovelSymbolsBody
    )
import           TamaTsuzura.Extensions.JapaneseProseLint
    ( ProseLintOptions(..)
    , defaultProseLintOptions
    , japaneseProseLintExtension
    , lintJapaneseProse
    , maxProseDiagnostics
    )
import           TamaTsuzura.Extensions.MarkdownFormatter
    ( formatMarkdownBodyWithMarker
    , markdownFormatterExtension
    )
import           TamaTsuzura.Extensions.MarkdownStructureTools
    ( convertInlineLinksToRefsBody
    , markdownStructureToolsExtension
    , shiftMarkdownHeadingsBody
    , stripMarkdownBody
    , syncFrontmatterToMetadataBody
    , syncMetadataToFrontmatterBody
    )
import           TamaTsuzura.Extensions.MarkdownTableTools
    ( TableDelimiter(..)
    , alignMarkdownTablesBody
    , alignMarkdownTablesCounted
    , csvTsvToMarkdownTable
    , markdownTableToCsvTsv
    , markdownTableToolsExtension
    )
import           TamaTsuzura.Extensions.TextTransform
    ( normalizeFullwidthAlnumWithProtection
    , textTransformExtension
    )
import           TamaTsuzura.Extensions.TrimTrailingSpaces          (trimTrailingSpacesExtension)
import           Test.Hspec                                         (Spec, describe, it, shouldBe, shouldSatisfy)

-- | Markdown 構造ツール・日本語文章校正・多言語化・病的入力検証の仕様スイート。
spec :: Spec
spec = do
    describe "markdownStructureToolsExtension (M69 Phase 1)" $ do
        it "shifts ATX heading levels up/down with H1..H6 clamping while protecting tags, frontmatter, and code fences" $ do
            let input :: DocumentBody
                input = DocumentBody $ Txt.unlines
                    [ "---"
                    , "title: demo"
                    , "---"
                    , "# 第一章"
                    , "## 節"
                    , "###### 最深"
                    , "#タグ保護"
                    , "```"
                    , "# code comment"
                    , "```"
                    ]
                demoted :: DocumentBody
                demoted = DocumentBody $ Txt.unlines
                    [ "---"
                    , "title: demo"
                    , "---"
                    , "## 第一章"
                    , "### 節"
                    , "###### 最深"
                    , "#タグ保護"
                    , "```"
                    , "# code comment"
                    , "```"
                    ]
            shiftMarkdownHeadingsBody 1 input `shouldBe` demoted
            shiftMarkdownHeadingsBody (-1) (DocumentBody "# H1\n## H2\n")
                `shouldBe` DocumentBody "# H1\n# H2\n"
            fmap (.nextBody) (runExtensionCommand markdownStructureToolsExtension (CommandId "shift-headings") (defaultExtensionContext input FormatMarkdown))
                `shouldBe` Right demoted
            runExtensionCommand markdownStructureToolsExtension (CommandId "shift-headings") (defaultExtensionContext (DocumentBody "# H1") FormatPlainText)
                `shouldBe` Left (ExtensionUnsupportedFormat FormatMarkdown FormatPlainText)

        it "converts inline links to deduplicated reference links avoiding existing numeric IDs and protecting code & images by default" $ do
            let input :: DocumentBody
                input = DocumentBody $ Txt.unlines
                    [ "参照 [公式](https://example.com) と [再掲](https://example.com) と [別](https://other.test \"T\")。"
                    , "画像 ![図](https://img.test/a.png) と `[code](https://code.test)`。"
                    , ""
                    , "[1]: https://already-used.test"
                    ]
                (out1, linkCnt, defCnt) = convertInlineLinksToRefsBody False input
            linkCnt `shouldBe` 3
            defCnt `shouldBe` 2
            toText out1 `shouldSatisfy` Txt.isInfixOf "[公式][2]"
            toText out1 `shouldSatisfy` Txt.isInfixOf "[再掲][2]"
            toText out1 `shouldSatisfy` Txt.isInfixOf "[別][3]"
            toText out1 `shouldSatisfy` Txt.isInfixOf "![図](https://img.test/a.png)"
            toText out1 `shouldSatisfy` Txt.isInfixOf "`[code](https://code.test)`"
            toText out1 `shouldSatisfy` Txt.isInfixOf "[2]: https://example.com"
            toText out1 `shouldSatisfy` Txt.isInfixOf "[3]: https://other.test \"T\""
            -- Idempotent on second pass
            convertInlineLinksToRefsBody False out1 `shouldBe` (out1, 0, 0)

        it "strips Markdown syntax cleanly while keeping snake_case and optionally keeping or stripping ruby/bouten" $ do
            let input :: DocumentBody
                input = DocumentBody $ Txt.unlines
                    [ "---"
                    , "title: meta"
                    , "---"
                    , "# **見出し** _強調_"
                    , "- [x] タスクと [リンク](https://example.com) と `inline_code`"
                    , "> snake_case_name と ｜漢字《かんじ》と《《傍点》》"
                    , "---"
                    , "<!-- comment -->本文"
                    ]
                keepRubyOut :: Text
                keepRubyOut = toText (stripMarkdownBody True True input)
                stripRubyOut :: Text
                stripRubyOut = toText (stripMarkdownBody True False input)
            keepRubyOut `shouldBe` Txt.unlines
                [ "見出し 強調"
                , "タスクと リンク と inline_code"
                , "snake_case_name と ｜漢字《かんじ》と《《傍点》》"
                , "本文"
                ]
            stripRubyOut `shouldBe` Txt.unlines
                [ "見出し 強調"
                , "タスクと リンク と inline_code"
                , "snake_case_name と 漢字と傍点"
                , "本文"
                ]

        it "handles review edge cases: brackets/colons, brace ruby in tables, blockquotes, exact backticks, selection fence/BOL, emphasis/code, CSV backslash-pipe & multiline quotes" $ do
            -- 1. Unescaped brackets & mid-line colons are NOT misclassified as ref links/defs
            toText (stripMarkdownBody True True (DocumentBody "[配列] と [リンク][1]\n[用語A] について [補足]: 説明\n[1]: https://example.com\n"))
                `shouldBe` "[配列] と リンク\n[用語A] について [補足]: 説明\n"
            fst (addParagraphIndentBody True False (DocumentBody "[用語A] について [補足]: 説明\n[1]: https://example.com\n"))
                `shouldBe` DocumentBody "　[用語A] について [補足]: 説明\n[1]: https://example.com\n"

            -- 2. Brace ruby {親文字|ルビ} and trailing blockquotes in GFM tables
            let rubyTableInput :: DocumentBody
                rubyTableInput = DocumentBody $ Txt.unlines
                    [ "| 語句 | 説明 |"
                    , "| --- | --- |"
                    , "| {東京|とうきょう} | 首都 |"
                    , "> a | b"
                    , "{東京|とうきょう}です"
                    ]
                rubyTableOut :: Text
                rubyTableOut = toText (alignMarkdownTablesBody rubyTableInput)
            rubyTableOut `shouldSatisfy` Txt.isInfixOf "| {東京|とうきょう} | 首都 |"
            rubyTableOut `shouldSatisfy` Txt.isInfixOf "\n> a | b\n"
            rubyTableOut `shouldSatisfy` Txt.isInfixOf "\n{東京|とうきょう}です\n"

            -- 3. Exact backtick run-length protection (`a `` b`) & emphasis/code after !/?
            let symEdge :: DocumentBody
                symEdge = DocumentBody "**すごい！** (本当？) すごい！`code` `a `` ... `` b` `x``y`…\n"
            fst (normalizeNovelSymbolsBody True True "―" symEdge)
                `shouldBe` DocumentBody "**すごい！** (本当？) すごい！　`code` `a `` ... `` b` `x``y`……\n"

            -- 4. Selection inside fenced code block and mid-line selection (startsAtBol=False)
            let fencedDoc :: DocumentBody
                fencedDoc = DocumentBody "```\n# keep\n地の文\n```\n普通の文\n"
                -- Select inside fence: "```\n" is 4 UTF-16 units; "# keep\n地の文" is 10 units
                selInFence :: Maybe TextSelection
                selInFence = Just (TextSelection 4 14)
            fmap (.nextBody) (runExtensionCommand japaneseManuscriptFormatterExtension (CommandId "add-paragraph-indent") ((defaultExtensionContext fencedDoc FormatMarkdown) { selection = selInFence }))
                `shouldBe` Right fencedDoc
            fmap (.nextBody) (runExtensionCommand markdownStructureToolsExtension (CommandId "shift-headings") ((defaultExtensionContext fencedDoc FormatMarkdown) { selection = selInFence }))
                `shouldBe` Right fencedDoc

            -- Mid-line selection must not insert fullwidth indent mid-line
            let midLineDoc :: DocumentBody
                midLineDoc = DocumentBody "これはすごい\n"
                midLineCtx :: ExtensionContext
                midLineCtx = (defaultExtensionContext midLineDoc FormatPlainText) { selection = Just (TextSelection 3 6) }
            fmap (.nextBody) (runExtensionCommand japaneseManuscriptFormatterExtension (CommandId "add-paragraph-indent") midLineCtx)
                `shouldBe` Right midLineDoc

            -- 5. Spaced '*', '***...***', inline code inside emphasis, and code-block ruby protection in strip-markdown
            toText (stripMarkdownBody True False (DocumentBody "2 * 3 と 4 * 5\n***太字斜体*** と **a `b**c` d**\n```\n｜例示《れいじ》と《《傍点》》\n```\n"))
                `shouldBe` "2 * 3 と 4 * 5\n太字斜体 と a b**c d\n｜例示《れいじ》と《《傍点》》\n"

            -- 6. CSV backslash-pipe lossless round-trip, quoted multiline blank lines, and malformed quote error
            let csvBsPipe :: DocumentBody
                csvBsPipe = DocumentBody "K,V\n\"a\\|b\",\"line1\n\nline2\"\n"
            case csvTsvToMarkdownTable DelimCsv csvBsPipe of
                Left err -> fail ("Expected CSV backslash-pipe success, got: " <> show err)
                Right tbl -> do
                    -- Must stay 2 columns (not split on a\\|b)
                    toText tbl `shouldSatisfy` Txt.isInfixOf "a\\\\\\|b"
                    case markdownTableToCsvTsv DelimCsv tbl of
                        Left err2 -> fail ("Expected table->CSV round-trip success, got: " <> show err2)
                        Right back ->
                            toText back `shouldSatisfy` Txt.isInfixOf "a\\|b,line1  line2"
            csvTsvToMarkdownTable DelimCsv (DocumentBody "\"foo\"bar,baz\nnext,row\n")
                `shouldSatisfy` isLeft

    describe "M69 Phase 2: Frontmatter sync, interactive prefix/suffix, and JapaneseProseLint" $ do
        it "syncs YAML Frontmatter bidirectionally with ExtensionDocumentMeta while preserving custom keys" $ do
            let meta :: ExtensionDocumentMeta
                meta = ExtensionDocumentMeta
                    { title  = "第一章 \"旅立ち\""
                    , folder = Just "novel/arc1"
                    , tags   = ["小説", "長編"]
                    }
                docWithCustom :: DocumentBody
                docWithCustom = DocumentBody $ Txt.unlines
                    [ "---"
                    , "title: 旧タイトル"
                    , "author: テスト作者"
                    , "tags:"
                    , "  - 旧タグ"
                    , "custom_note: 保持対象"
                    , "---"
                    , ""
                    , "本文スタート。"
                    ]
                written :: DocumentBody
                written = syncMetadataToFrontmatterBody False meta docWithCustom
            toText written `shouldSatisfy` Txt.isInfixOf "author: テスト作者"
            toText written `shouldSatisfy` Txt.isInfixOf "custom_note: 保持対象"
            toText written `shouldSatisfy` Txt.isInfixOf "folder: \"novel/arc1\""
            toText written `shouldSatisfy` Txt.isInfixOf "  - \"小説\""
            toText written `shouldSatisfy` Txt.isInfixOf "本文スタート。"
            -- Idempotent on second write
            syncMetadataToFrontmatterBody False meta written `shouldBe` written

            -- Read back via sync-frontmatter-to-meta
            case syncFrontmatterToMetadataBody False written of
                Left err -> fail ("Expected Frontmatter parse success, got: " <> show err)
                Right (keptBody, mPatch, fields) -> do
                    keptBody `shouldBe` written
                    map (resolveLocalizedText ResolvedLocaleJa) fields `shouldBe` ["タイトル", "フォルダ", "タグ"]
                    map (resolveLocalizedText ResolvedLocaleEn) fields `shouldBe` ["title", "folder", "tags"]
                    mPatch `shouldBe` Just ExtensionMetadataPatch
                        { patchTitle  = SetField "第一章 \"旅立ち\""
                        , patchFolder = SetField (Just "novel/arc1")
                        , patchTags   = SetField ["小説", "長編"]
                        }

            -- Remove frontmatter option strips header and single blank line
            case syncFrontmatterToMetadataBody True written of
                Left err -> fail ("Expected Frontmatter removal success, got: " <> show err)
                Right (strippedBody, _, _) ->
                    strippedBody `shouldBe` DocumentBody "本文スタート。\n"

            -- Missing or non-YAML thematic break fails cleanly
            let plainMdCtx :: ExtensionContext
                plainMdCtx = defaultExtensionContext (DocumentBody "# 見出しのみ\n") FormatMarkdown
            runExtensionCommand markdownStructureToolsExtension (CommandId "sync-frontmatter-to-meta") plainMdCtx
                `shouldSatisfy` isCommandFailed

            -- Writing frontmatter to a plain body without existing header prepends cleanly
            let freshCtx :: ExtensionContext
                freshCtx = (defaultExtensionContext (DocumentBody "初稿です。\n") FormatMarkdown) { docMeta = Just meta }
            case runExtensionCommand markdownStructureToolsExtension (CommandId "sync-meta-to-frontmatter") freshCtx of
                Left err -> fail ("Expected sync-meta-to-frontmatter success, got: " <> show err)
                Right res -> do
                    toText res.nextBody `shouldSatisfy` Txt.isPrefixOf "---\ntitle: "
                    toText res.nextBody `shouldSatisfy` Txt.isSuffixOf "---\n\n初稿です。\n"

        it "applies interactive prefix-suffix-lines command with InteractiveTransformCommand profile and blank-line skipping" $ do
            fmap (profilePromptsOnRun . (.executionProfile)) (findExtensionCommand textTransformExtension (CommandId "prefix-suffix-lines"))
                `shouldBe` Just True
            fmap (.executionProfile) (findExtensionCommand textTransformExtension (CommandId "prefix-suffix-lines"))
                `shouldBe` Just InteractiveTransformCommand
            let ctx :: ExtensionContext
                ctx = (defaultExtensionContext (DocumentBody "一行目\n\n二行目\n") FormatPlainText)
                    { params = Map.fromList [("prefix", "> "), ("suffix", "。"), ("skip_blank", "true")]
                    }
            fmap (.nextBody) (runExtensionCommand textTransformExtension (CommandId "prefix-suffix-lines") ctx)
                `shouldBe` Right (DocumentBody "> 一行目。\n\n> 二行目。\n")

        it "detects brackets, ranuki (excluding conditionals), repeated endings, long sentences, variants, custom NG words, and respects UTF-16 & Markdown protection" $ do
            -- 1. Unmatched brackets (valid ruby/bouten must NOT trigger; unclosed & stray must trigger)
            let bracketDoc :: DocumentBody
                bracketDoc = DocumentBody "｜漢字《かんじ》と《《傍点》》と「未閉鎖と』です。\n"
                bracketDiags :: [ExtensionDiagnostic]
                bracketDiags = filter (\ d -> d.ruleId == "unmatched-bracket") (lintJapaneseProse defaultProseLintOptions FormatPlainText bracketDoc)
            length bracketDiags `shouldBe` 2
            all (\ d -> d.severity == DiagError) bracketDiags `shouldBe` True

            -- 2. Ranuki kotoba + Quick Fix, while excluding valid conditional forms (見れば/食べれば/来れば)
            let ranukiDoc :: DocumentBody
                ranukiDoc = DocumentBody "😀見れるし食べれないが、見れば食べれば来れば問題ない。\n"
                ranukiDiags :: [ExtensionDiagnostic]
                ranukiDiags = filter (\ d -> d.ruleId == "ranuki-kotoba") (lintJapaneseProse defaultProseLintOptions FormatPlainText ranukiDoc)
            length ranukiDiags `shouldBe` 2
            case ranukiDiags of
                [d1, d2] -> do
                    -- Emoji 😀 takes 2 UTF-16 code units, so 見れる starts at UTF-16 offset 2, col 2!
                    d1.range `shouldBe` DiagnosticRange 2 5 1 2
                    fmap (.replacement) d1.quickFix `shouldBe` Just "見られる"
                    d2.range `shouldBe` DiagnosticRange 6 11 1 6
                    fmap (.replacement) d2.quickFix `shouldBe` Just "食べられない"
                other -> fail ("Expected 2 ranuki diagnostics, got: " <> show other)

            -- 3. Repeated sentence endings & long sentence
            let proseDoc :: DocumentBody
                proseDoc = DocumentBody ("走った。歩いた。笑った。\n\n" <> Txt.replicate 45 "あいう" <> "。\n")
                proseDiags :: [ExtensionDiagnostic]
                proseDiags = lintJapaneseProse defaultProseLintOptions FormatPlainText proseDoc
            length (filter (\ d -> d.ruleId == "repeated-sentence-ending") proseDiags) `shouldBe` 1
            length (filter (\ d -> d.ruleId == "long-sentence") proseDiags) `shouldBe` 1

            -- 4. Orthography variants: mixed triggers Quick Fix to dominant; consistent triggers 0; サーバ vs サーバー respects choon boundary
            let mixedDoc :: DocumentBody
                mixedDoc = DocumentBody "できるし、できるけれど、出来る。サーバーとサーバーとサーバ。\n"
                variantDiags :: [ExtensionDiagnostic]
                variantDiags = filter (\ d -> d.ruleId == "orthography-variant") (lintJapaneseProse defaultProseLintOptions FormatPlainText mixedDoc)
            length variantDiags `shouldBe` 2
            map (fmap (.replacement) . (.quickFix)) variantDiags `shouldBe` [Just "できる", Just "サーバー"]
            -- Consistent usage of サーバー only must NOT trigger サーバ/サーバー false positive!
            let consistentDoc :: DocumentBody
                consistentDoc = DocumentBody "サーバーを構築してサーバーを起動した。\n"
            filter (\ d -> d.ruleId == "orthography-variant") (lintJapaneseProse defaultProseLintOptions FormatPlainText consistentDoc)
                `shouldBe` []

            -- Protected spans with inline code, comments containing backticks, and URLs on one line
            let commentBacktickDoc :: DocumentBody
                commentBacktickDoc = DocumentBody "<!-- ``見れる`` --> https://example.com/見れる `見れる` 見れる\n"
                cbDiags :: [ExtensionDiagnostic]
                cbDiags = filter (\ d -> d.ruleId == "ranuki-kotoba") (lintJapaneseProse defaultProseLintOptions FormatMarkdown commentBacktickDoc)
            length cbDiags `shouldBe` 1

            -- 5. Custom NG words & Markdown code/frontmatter/URL/HTML comment protection
            let mdProtected :: DocumentBody
                mdProtected = DocumentBody $ Txt.unlines
                    [ "---"
                    , "title: 見れる「未閉鎖"
                    , "---"
                    , ""
                    , "```"
                    , "見れる「未閉鎖 とても"
                    , "```"
                    , "本文は `見れる` と https://example.com/とても と <!-- 見れる --> だけで、とても良い。"
                    ]
                lintCtx :: ExtensionContext
                lintCtx = (defaultExtensionContext mdProtected FormatMarkdown)
                    { params = Map.singleton "custom_ng_words" "とても, 非常に"
                    }
            case runExtensionCommand japaneseProseLintExtension (CommandId "lint-japanese-prose") lintCtx of
                Left err -> fail ("Expected lint command success, got: " <> show err)
                Right res -> do
                    res.nextBody `shouldBe` mdProtected
                    map (.ruleId) res.diagnostics `shouldBe` ["custom-ng-word"]
                    fmap (.line) (take 1 (map (.range) res.diagnostics)) `shouldBe` [8]

        it "M70 Phase 3 / M76 v3: localizes extension summaries, structured errors, lint diagnostics, and Quick Fix labels via LocalizedText" $ do
            let baseCtx :: DocumentBody -> DocumentFormat -> ExtensionContext
                baseCtx b fmt = (defaultExtensionContext b fmt) { locale = ResolvedLocaleEn }

            -- defaultExtensionContext defaults to ResolvedLocaleJa
            (defaultExtensionContext (DocumentBody "") FormatPlainText).locale `shouldBe` ResolvedLocaleJa

            -- 1. TrimTrailingSpaces bilingual summary
            case runExtensionCommand trimTrailingSpacesExtension (CommandId "trim") (baseCtx (DocumentBody "abc   \ndef  \n") FormatPlainText) of
                Right res -> do
                    fmap (resolveLocalizedText ResolvedLocaleEn) res.summary `shouldBe` Just "Removed trailing whitespace."
                    fmap (resolveLocalizedText ResolvedLocaleJa) res.summary `shouldBe` Just "行末の不要な空白を除去しました。"
                Left err  -> fail ("Expected success, got: " <> show err)

            -- 2. TextTransform bilingual summary
            let pfxCtx :: ExtensionContext
                pfxCtx = (baseCtx (DocumentBody "one line\n") FormatPlainText)
                    { params = Map.fromList [("prefix", "> "), ("skip_blank", "true")]
                    }
            case runExtensionCommand textTransformExtension (CommandId "prefix-suffix-lines") pfxCtx of
                Right res -> fmap (resolveLocalizedText ResolvedLocaleEn) res.summary `shouldBe` Just "Applied prefix/suffix to lines."
                Left err  -> fail ("Expected success, got: " <> show err)

            -- 3. MarkdownFormatter bilingual summary
            case runExtensionCommand markdownFormatterExtension (CommandId "format-markdown") (baseCtx (DocumentBody "#Heading\n") FormatMarkdown) of
                Right res -> fmap (resolveLocalizedText ResolvedLocaleEn) res.summary `shouldBe` Just "Formatted Markdown."
                Left err  -> fail ("Expected success, got: " <> show err)

            -- 4. MarkdownTableTools bilingual summary & structured error
            case runExtensionCommand markdownTableToolsExtension (CommandId "align-tables") (baseCtx (DocumentBody "no table\n") FormatMarkdown) of
                Right res -> fmap (resolveLocalizedText ResolvedLocaleEn) res.summary `shouldBe` Just "No GFM tables found to align."
                Left err  -> fail ("Expected success, got: " <> show err)
            case runExtensionCommand markdownTableToolsExtension (CommandId "table-to-csv-tsv") (baseCtx (DocumentBody "no table\n") FormatMarkdown) of
                Left err@(ExtensionExecutionError ExtErrNoTargetFound _) ->
                    resolveExtensionError ResolvedLocaleEn err `shouldBe` "No Markdown tables found to convert."
                other -> fail ("Expected structured English table error, got: " <> show other)

            -- 5. MarkdownStructureTools bilingual summary & structured error
            case runExtensionCommand markdownStructureToolsExtension (CommandId "sync-frontmatter-to-meta") (baseCtx (DocumentBody "# Only heading\n") FormatMarkdown) of
                Left err@(ExtensionExecutionError ExtErrNoTargetFound _) ->
                    resolveExtensionError ResolvedLocaleEn err `shouldSatisfy` Txt.isInfixOf "YAML Frontmatter"
                other -> fail ("Expected structured English frontmatter error, got: " <> show other)
            case runExtensionCommand markdownStructureToolsExtension (CommandId "shift-headings") (baseCtx (DocumentBody "# Title\n") FormatMarkdown) of
                Right res -> fmap (resolveLocalizedText ResolvedLocaleEn) res.summary `shouldBe` Just "Shifted heading levels (1 heading)."
                Left err  -> fail ("Expected success, got: " <> show err)

            -- 6. JapaneseProseLint bilingual diagnostics, Quick Fix titles, and summary
            let lintDoc :: DocumentBody
                lintDoc = DocumentBody "見れる。できるし、できるけれど、出来る。「未閉鎖\n"
                diags :: [ExtensionDiagnostic]
                diags = lintJapaneseProse defaultProseLintOptions FormatPlainText lintDoc
            any (\ d -> d.ruleId == "ranuki-kotoba" && Txt.isInfixOf "ra-nuki" (resolveLocalizedText ResolvedLocaleEn d.message)) diags `shouldBe` True
            any (\ d -> d.ruleId == "ranuki-kotoba" && fmap (resolveLocalizedText ResolvedLocaleEn . (.fixTitle)) d.quickFix == Just "Replace with \"見られる\"") diags `shouldBe` True
            any (\ d -> d.ruleId == "unmatched-bracket" && Txt.isInfixOf "Missing closing bracket" (resolveLocalizedText ResolvedLocaleEn d.message)) diags `shouldBe` True
            any (\ d -> d.ruleId == "orthography-variant" && Txt.isInfixOf "Spelling variant" (resolveLocalizedText ResolvedLocaleEn d.message)) diags `shouldBe` True
            case runExtensionCommand japaneseProseLintExtension (CommandId "lint-japanese-prose") (baseCtx lintDoc FormatPlainText) of
                Right res -> do
                    fmap (resolveLocalizedText ResolvedLocaleEn) res.summary `shouldSatisfy` maybe False (Txt.isInfixOf "Lint complete:")
                    all (\ d -> not (Txt.isInfixOf "ら抜き" (resolveLocalizedText ResolvedLocaleEn d.message))) res.diagnostics `shouldBe` True
                Left err -> fail ("Expected English lint success, got: " <> show err)

        it "M75 Phase 2: preserves YAML Frontmatter in MarkdownFormatter even when listMarker is '*'" $ do
            let docWithFm :: DocumentBody
                docWithFm = DocumentBody $ Txt.unlines
                    [ "---"
                    , "title: Frontmatter Test"
                    , "tags:"
                    , "  - alpha"
                    , "  - beta"
                    , "---"
                    , ""
                    , "#  見出し  "
                    , ""
                    , "- 項目1  "
                    , "+ 項目2"
                    ]
                formatted :: DocumentBody
                formatted = formatMarkdownBodyWithMarker "*" docWithFm
            toText formatted `shouldBe` Txt.unlines
                [ "---"
                , "title: Frontmatter Test"
                , "tags:"
                , "  - alpha"
                , "  - beta"
                , "---"
                , ""
                , "# 見出し"
                , ""
                , "* 項目1"
                , "* 項目2"
                ]
            formatMarkdownBodyWithMarker "*" formatted `shouldBe` formatted

        it "M75 Phase 2: handles pathological unclosed Markdown inputs in linear time across structure, transform, and table tools" $ do
            -- Unclosed emphasis delimiters and brackets in stripMarkdownBody & convertInlineLinksToRefsBody
            let unclosedDelims :: DocumentBody
                unclosedDelims = DocumentBody (Txt.replicate 3000 "*a " <> "**bold** " <> Txt.replicate 3000 "[x" <> "\n")
                stripped :: Text
                stripped = toText (stripMarkdownBody True True unclosedDelims)
            stripped `shouldSatisfy` Txt.isInfixOf "bold"
            stripped `shouldSatisfy` (not . Txt.isInfixOf "**bold**")
            -- Escaped backtick run split protects inline code span in stripMarkdownBody
            toText (stripMarkdownBody True True (DocumentBody "\\``*code*`\n")) `shouldBe` "`*code*\n"
            -- Emphasis after HTML comment containing an odd backtick must still be stripped
            toText (stripMarkdownBody True True (DocumentBody "*<!-- ` --> *b*`\n")) `shouldBe` "* b`\n"
            -- Linked image preserves alt text and deeply nested brackets remain linear
            toText (stripMarkdownBody True True (DocumentBody "[![Logo](logo.png)](https://example.com)\n")) `shouldBe` "Logo\n"
            let nestedLinks :: DocumentBody
                nestedLinks = DocumentBody (Txt.replicate 2000 "[" <> "leaf" <> Txt.replicate 2000 "](u)" <> "\n")
            toText (stripMarkdownBody True True nestedLinks) `shouldSatisfy` Txt.isInfixOf "leaf"

            let unclosedLinks :: DocumentBody
                unclosedLinks = DocumentBody (Txt.replicate 3000 "[a" <> "[ok](https://example.com)\n")
                (refDoc, linkCnt, defCnt) = convertInlineLinksToRefsBody False unclosedLinks
            linkCnt `shouldBe` 1
            defCnt `shouldBe` 1
            toText refDoc `shouldSatisfy` Txt.isInfixOf "[ok][1]"

            -- Unclosed backticks in TextTransform
            let unclosedTicks :: DocumentBody
                unclosedTicks = DocumentBody (Txt.replicate 3000 "`Ａ " <> "\n")
                normTicks :: Text
                normTicks = toText (normalizeFullwidthAlnumWithProtection True unclosedTicks)
            normTicks `shouldSatisfy` Txt.isInfixOf "`A "

            -- Wide GFM table (40x40) aligns cleanly and idempotently
            let cols :: Int
                cols = 40
                hdr :: Text
                hdr = "| " <> Txt.intercalate " | " [ "列" <> Txt.pack (show i) | i <- [1 .. cols] ] <> " |"
                sep :: Text
                sep = "| " <> Txt.intercalate " | " (replicate cols "---") <> " |"
                row :: Int -> Text
                row r = "| " <> Txt.intercalate " | " [ Txt.pack (show r) <> "-" <> Txt.pack (show c) | c <- [1 .. cols] ] <> " |"
                wideTable :: DocumentBody
                wideTable = DocumentBody (Txt.unlines (hdr : sep : [ row r | r <- [1 .. cols] ]))
                (aligned1, tblCnt) = alignMarkdownTablesCounted True wideTable
                (aligned2, _) = alignMarkdownTablesCounted True aligned1
            tblCnt `shouldBe` 1
            aligned2 `shouldBe` aligned1

        it "M75 Phase 2: JapaneseProseLint single-pass scanner preserves exact variant totals under diagnostic capping and handles multi-paragraph emoji/ruby accurately" $ do
            -- 260x "できる" and 220x "出来る" -> exact counts 260 & 220 reported even though output is capped at 200
            let variantHeavy :: DocumentBody
                variantHeavy = DocumentBody (Txt.replicate 260 "できる。" <> "\n\n" <> Txt.replicate 220 "出来る。" <> "\n")
                varDiags :: [ExtensionDiagnostic]
                varDiags = lintJapaneseProse defaultProseLintOptions FormatPlainText variantHeavy
            length varDiags `shouldBe` maxProseDiagnostics
            let variantOnly :: [ExtensionDiagnostic]
                variantOnly = filter (\ d -> d.ruleId == "orthography-variant") varDiags
            any (\ d -> Txt.isInfixOf "260回" (resolveLocalizedText ResolvedLocaleJa d.message) && Txt.isInfixOf "220回" (resolveLocalizedText ResolvedLocaleJa d.message)) variantOnly `shouldBe` True

            -- Long sentence with ruby (stripped length <= threshold must NOT warn) vs without ruby (> threshold MUST warn)
            let rubySentence :: Text
                rubySentence = Txt.replicate 30 "｜漢字《かんじかんじ》" <> "。" -- 30*2=60 net chars (<= 120) despite 30*11=330 raw chars
                plainLong :: Text
                plainLong = "😀" <> Txt.replicate 125 "あ" <> "。"
                sentenceDoc :: DocumentBody
                sentenceDoc = DocumentBody (rubySentence <> "\n\n" <> plainLong <> "\n")
                longDiags :: [ExtensionDiagnostic]
                longDiags = filter (\ d -> d.ruleId == "long-sentence") (lintJapaneseProse defaultProseLintOptions FormatPlainText sentenceDoc)
            length longDiags `shouldBe` 1
            case longDiags of
                [d] -> do
                    d.range.line `shouldBe` 3
                    d.range.column `shouldBe` 1
                    -- "😀" (2 UTF-16) + 125 "あ" + "。" (1) = 128 UTF-16 units
                    (d.range.endUtf16 - d.range.startUtf16) `shouldBe` 128
                other -> fail ("Expected 1 long-sentence diagnostic, got: " <> show other)

            -- Mismatched bracket storm (10,000 unclosed '「' followed by 10,000 stray '）') stays linear O(N)
            let bracketStorm :: DocumentBody
                bracketStorm = DocumentBody (Txt.replicate 10000 "「" <> Txt.replicate 10000 "）" <> "\n")
                stormOpts :: ProseLintOptions
                stormOpts = defaultProseLintOptions { maxSentenceChars = 30000 }
                stormDiags :: [ExtensionDiagnostic]
                stormDiags = lintJapaneseProse stormOpts FormatPlainText bracketStorm
            length stormDiags `shouldBe` maxProseDiagnostics
            all (\ d -> d.ruleId == "unmatched-bracket") stormDiags `shouldBe` True

isCommandFailed :: Either ExtensionError ExtensionResult -> Bool
isCommandFailed (Left ExtensionExecutionError{}) = True
isCommandFailed _                                = False
