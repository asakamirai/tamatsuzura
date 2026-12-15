{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings   #-}

module Main
    ( main
    ) where

import           Data.Either                               (isLeft)
import           Data.List                                 (sort)
import qualified Data.Map.Strict                           as Map
import qualified Data.Set                                  as Set
import           Data.Text                                 (Text)
import qualified Data.Text                                 as Txt
import           TamaTsuzura.Common.Document               (DocumentBody(..), DocumentFormat(..))
import           TamaTsuzura.Common.Ruby                   (defaultRubyConvertOptions)
import           TamaTsuzura.Common.Text                   (ToText(..))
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
    , defaultExtensionResult
    , findExtensionCommand
    , jaEnText
    , profilePromptsOnRun
    , resolveExtensionError
    , resolveLocalizedText
    , runExtensionCommand
    , validateExtensionRegistry
    )
import           TamaTsuzura.Extensions                    (allBundledExtensions)
import           TamaTsuzura.Extensions.JapaneseManuscriptFormatter
    ( PunctuationStyle(..)
    , addParagraphIndentBody
    , japaneseManuscriptFormatterExtension
    , normalizeNovelSymbolsBody
    , removeParagraphIndentBody
    , unifyPunctuationBody
    )
import           TamaTsuzura.Extensions.JapaneseProseLint
    ( ProseLintOptions(..)
    , defaultProseLintOptions
    , japaneseProseLintExtension
    , lintJapaneseProse
    , maxProseDiagnostics
    )
import           TamaTsuzura.Extensions.MarkdownFormatter
    ( formatMarkdownBody
    , formatMarkdownBodyWithMarker
    , insertOrUpdateToc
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
    , eastAsianTextWidth
    , markdownTableToCsvTsv
    , markdownTableToolsExtension
    )
import           TamaTsuzura.Extensions.RubyTools
    ( normalizeRubyBody
    , rubyToolsExtension
    , stripRubyBody
    )
import           TamaTsuzura.Extensions.TextTransform
    ( dedupeDocumentLines
    , normalizeFullwidthAlnum
    , normalizeFullwidthAlnumWithProtection
    , sortDocumentLines
    , textTransformExtension
    )
import           TamaTsuzura.Extensions.TrimTrailingSpaces
    ( normalizeBlankLines
    , trimTrailingSpaces
    , trimTrailingSpacesExtension
    )
import           Test.Hspec                                (Spec, describe, hspec, it, shouldBe, shouldSatisfy)
import           Test.QuickCheck                           (property)

main :: IO ()
main = hspec spec

spec :: Spec
spec = do
    describe "allBundledExtensions registry invariants" $
        it "passes validateExtensionRegistry with unique IDs and non-empty commands" $
            fmap length (validateExtensionRegistry allBundledExtensions) `shouldBe` Right 8

    describe "trimTrailingSpacesExtension" $ do
        it "removes trailing spaces and tabs, normalizes CRLF, and handles empty/newline boundaries" $ do
            let input :: DocumentBody
                input = DocumentBody "hello   \r\nworld\t \r\n"
                expected :: DocumentBody
                expected = DocumentBody "hello\nworld\n"
            trimTrailingSpaces input `shouldBe` expected
            fmap (.nextBody) (runExtensionCommand trimTrailingSpacesExtension (CommandId "trim") (defaultExtensionContext input FormatPlainText))
                `shouldBe` Right expected
            trimTrailingSpaces (DocumentBody "") `shouldBe` DocumentBody ""
            trimTrailingSpaces (DocumentBody "\n") `shouldBe` DocumentBody "\n"
            trimTrailingSpaces (DocumentBody "no-nl  ") `shouldBe` DocumentBody "no-nl"

        it "collapses excessive blank lines via normalize-blank-lines command including CRLF" $ do
            let ctx :: ExtensionContext
                ctx = defaultExtensionContext (DocumentBody "a\r\n\r\n\r\n\r\nb\r\n\r\n\r\n") FormatPlainText
            fmap (.nextBody) (runExtensionCommand trimTrailingSpacesExtension (CommandId "normalize-blank-lines") ctx)
                `shouldBe` Right (DocumentBody "a\n\nb\n")
            let ctxMax2 :: ExtensionContext
                ctxMax2 = ctx { params = Map.singleton "max_blank_lines" "2" }
            fmap (.nextBody) (runExtensionCommand trimTrailingSpacesExtension (CommandId "normalize-blank-lines") ctxMax2)
                `shouldBe` Right (DocumentBody "a\n\n\nb\n")
            normalizeBlankLines (DocumentBody "") `shouldBe` DocumentBody ""
            normalizeBlankLines (DocumentBody "\n\n") `shouldBe` DocumentBody ""

            -- Blank lines inside fenced code blocks (including indented list code fences) are preserved
            let codeBlankInput :: DocumentBody
                codeBlankInput = DocumentBody "a\n\n\n```text\nline1\n\n\nline2\n```\n\n\n- item\n    ```text\n    c1\n\n\n    c2\n    ```\n\n\nb\n"
            normalizeBlankLines codeBlankInput
                `shouldBe` DocumentBody "a\n\n```text\nline1\n\n\nline2\n```\n\n- item\n    ```text\n    c1\n\n\n    c2\n    ```\n\nb\n"

            -- Selection-scoped normalize-blank-lines preserves trailing blank line so it does not glue onto next paragraph
            let selBlankCtx :: ExtensionContext
                selBlankCtx = (defaultExtensionContext (DocumentBody "p1\n\n\n\np2\n") FormatPlainText)
                    { selection = Just (TextSelection 0 6) }
            fmap (.nextBody) (runExtensionCommand trimTrailingSpacesExtension (CommandId "normalize-blank-lines") selBlankCtx)
                `shouldBe` Right (DocumentBody "p1\n\np2\n")

        it "is idempotent for arbitrary text" $
            property $ \ str ->
                let body :: DocumentBody
                    body = DocumentBody (Txt.pack str)
                in  trimTrailingSpaces (trimTrailingSpaces body) == trimTrailingSpaces body
                        && normalizeBlankLines (normalizeBlankLines body) == normalizeBlankLines body

    describe "markdownFormatterExtension" $ do
        it "normalizes headings and list markers while preserving #define/#tags, thematic breaks, inline backticks, and fenced code blocks" $ do
            let input :: DocumentBody
                input = DocumentBody $ Txt.intercalate "\r\n"
                    [ "#   見出し1   "
                    , "#define MAX_SIZE 100"
                    , "#タグ"
                    , ""
                    , ""
                    , "* * *"
                    , "  - - -"
                    , "```inline```"
                    , "*   項目A"
                    , "    ```c"
                    , "    #define INSIDE_LIST 1"
                    , "    * not a list"
                    , "    ```"
                    , "  + 項目B"
                    , "-   項目C"
                    , "```markdown   "
                    , "#コード内は変更しない"
                    , "    ```"
                    , "* これもそのまま"
                    , "```   "
                    , "##\t末尾見出し"
                    , ""
                    ]
                expected :: DocumentBody
                expected = DocumentBody $ Txt.unlines
                    [ "# 見出し1"
                    , "#define MAX_SIZE 100"
                    , "#タグ"
                    , ""
                    , "* * *"
                    , "  - - -"
                    , "```inline```"
                    , "- 項目A"
                    , "    ```c"
                    , "    #define INSIDE_LIST 1"
                    , "    * not a list"
                    , "    ```"
                    , "  - 項目B"
                    , "- 項目C"
                    , "```markdown"
                    , "#コード内は変更しない"
                    , "    ```"
                    , "* これもそのまま"
                    , "```"
                    , "## 末尾見出し"
                    ]
            formatMarkdownBody input `shouldBe` expected
            fmap (.nextBody) (runExtensionCommand markdownFormatterExtension (CommandId "format-markdown") (defaultExtensionContext input FormatMarkdown))
                `shouldBe` Right expected

        it "rejects markdownOnly commands on plain text documents" $ do
            let plainCtx :: ExtensionContext
                plainCtx = defaultExtensionContext (DocumentBody "# heading") FormatPlainText
            runExtensionCommand markdownFormatterExtension (CommandId "format-markdown") plainCtx
                `shouldBe` Left (ExtensionUnsupportedFormat FormatMarkdown FormatPlainText)
            runExtensionCommand markdownFormatterExtension (CommandId "insert-toc") plainCtx
                `shouldBe` Left (ExtensionUnsupportedFormat FormatMarkdown FormatPlainText)

        it "inserts and idempotently updates a TOC block with anchor links while protecting fenced code and unclosed markers" $ do
            let input :: DocumentBody
                input = DocumentBody $ Txt.unlines
                    [ "<!-- TOC -->"
                    , "- 古い見出し"
                    , "<!-- /TOC -->"
                    , ""
                    , "# 第1章"
                    , "```inline```"
                    , "##\t節 1.1"
                    , "```markdown"
                    , "<!-- TOC -->"
                    , "# コード内見出し"
                    , "<!-- /TOC -->"
                    , "```"
                    , "### 項 1.1.1"
                    ]
                expected :: DocumentBody
                expected = DocumentBody $ Txt.unlines
                    [ "<!-- TOC -->"
                    , "- [第1章](#tt-md-h-第1章)"
                    , "  - [節 1.1](#tt-md-h-節-11)"
                    , "    - [項 1.1.1](#tt-md-h-項-111)"
                    , "<!-- /TOC -->"
                    , ""
                    , "# 第1章"
                    , "```inline```"
                    , "##\t節 1.1"
                    , "```markdown"
                    , "<!-- TOC -->"
                    , "# コード内見出し"
                    , "<!-- /TOC -->"
                    , "```"
                    , "### 項 1.1.1"
                    ]
            insertOrUpdateToc input `shouldBe` Right expected
            (insertOrUpdateToc input >>= insertOrUpdateToc) `shouldBe` Right expected
            fmap (.nextBody) (runExtensionCommand markdownFormatterExtension (CommandId "insert-toc") (defaultExtensionContext input FormatMarkdown))
                `shouldBe` Right expected

            -- Unclosed TOC marker must NOT delete following body text
            let unclosedInput :: DocumentBody
                unclosedInput = DocumentBody "<!-- TOC -->\n# 残る見出し\n本文\n"
            case insertOrUpdateToc unclosedInput of
                Right (DocumentBody out) -> do
                    out `shouldSatisfy` Txt.isInfixOf "# 残る見出し"
                    out `shouldSatisfy` Txt.isInfixOf "本文"
                Left err -> fail ("Expected Right for unclosed TOC, got: " <> show err)

            -- Document without headings returns ExtensionExecutionError via runExtensionCommand
            runExtensionCommand markdownFormatterExtension (CommandId "insert-toc") (defaultExtensionContext (DocumentBody "見出しなしテキスト") FormatMarkdown)
                `shouldSatisfy` isCommandFailed

            -- In-place TOC update preserves placement under H1 and matches inline-formatted heading slugs
            let inPlaceInput :: DocumentBody
                inPlaceInput = DocumentBody $ Txt.unlines
                    [ "# **タイトル** _強調_"
                    , ""
                    , "<!-- TOC -->"
                    , "- old"
                    , "<!-- /TOC -->"
                    , ""
                    , "## `code` セクション"
                    ]
                inPlaceExpected :: DocumentBody
                inPlaceExpected = DocumentBody $ Txt.unlines
                    [ "# **タイトル** _強調_"
                    , ""
                    , "<!-- TOC -->"
                    , "- [タイトル 強調](#tt-md-h-タイトル-強調)"
                    , "  - [code セクション](#tt-md-h-code-セクション)"
                    , "<!-- /TOC -->"
                    , ""
                    , "## `code` セクション"
                    ]
            insertOrUpdateToc inPlaceInput `shouldBe` Right inPlaceExpected

            -- New TOC insertion preserves leading YAML frontmatter
            let fmInput :: DocumentBody
                fmInput = DocumentBody $ Txt.unlines
                    [ "---"
                    , "title: sample"
                    , "---"
                    , ""
                    , "# 章1"
                    ]
                fmExpected :: DocumentBody
                fmExpected = DocumentBody $ Txt.unlines
                    [ "---"
                    , "title: sample"
                    , "---"
                    , ""
                    , "<!-- TOC -->"
                    , "- [章1](#tt-md-h-章1)"
                    , "<!-- /TOC -->"
                    , ""
                    , "# 章1"
                    ]
            insertOrUpdateToc fmInput `shouldBe` Right fmExpected

            -- Leading thematic break + code fence must NOT be misparsed as frontmatter (idempotency counterexample)
            let trickyInput :: DocumentBody
                trickyInput = DocumentBody "---\n# a\n```\n---\n"
            case insertOrUpdateToc trickyInput of
                Right res -> insertOrUpdateToc res `shouldBe` Right res
                Left err  -> fail ("Expected Right for trickyInput, got: " <> show err)

            -- Unclosed <!-- TOC --> before a fenced block containing <!-- /TOC --> must NOT corrupt the fence
            let fenceTocInput :: DocumentBody
                fenceTocInput = DocumentBody "# H1\n\n<!-- TOC -->\n\n```markdown\n<!-- /TOC -->\n```\n"
            case insertOrUpdateToc fenceTocInput of
                Right (DocumentBody out) -> do
                    out `shouldSatisfy` Txt.isInfixOf "```markdown\n<!-- /TOC -->\n```"
                    insertOrUpdateToc (DocumentBody out) `shouldBe` Right (DocumentBody out)
                Left err -> fail ("Expected Right for fenceTocInput, got: " <> show err)

            -- M21 Phase 3: blockquote headings (> # Title) share slug numbering with top-level headings,
            -- while fenced code blocks inside blockquotes are ignored
            let quoteHeadingInput :: DocumentBody
                quoteHeadingInput = DocumentBody $ Txt.unlines
                    [ "> # Title"
                    , "> ```"
                    , "> # Ignored"
                    , "> ```"
                    , ""
                    , "# Title"
                    ]
                quoteHeadingExpected :: DocumentBody
                quoteHeadingExpected = DocumentBody $ Txt.unlines
                    [ "<!-- TOC -->"
                    , "- [Title](#tt-md-h-title)"
                    , "- [Title](#tt-md-h-title-1)"
                    , "<!-- /TOC -->"
                    , ""
                    , "> # Title"
                    , "> ```"
                    , "> # Ignored"
                    , "> ```"
                    , ""
                    , "# Title"
                    ]
            insertOrUpdateToc quoteHeadingInput `shouldBe` Right quoteHeadingExpected

            -- Deeper blockquote line (> ```) inside a top-level code fence must NOT prematurely close the fence
            let quotedFenceInsideCode :: DocumentBody
                quotedFenceInsideCode = DocumentBody $ Txt.unlines
                    [ "# Real"
                    , "```markdown"
                    , "> ```"
                    , "> # Example inside code fence"
                    , "> ```"
                    , "```"
                    ]
                quotedFenceExpected :: DocumentBody
                quotedFenceExpected = DocumentBody $ Txt.unlines
                    [ "<!-- TOC -->"
                    , "- [Real](#tt-md-h-real)"
                    , "<!-- /TOC -->"
                    , ""
                    , "# Real"
                    , "```markdown"
                    , "> ```"
                    , "> # Example inside code fence"
                    , "> ```"
                    , "```"
                    ]
            insertOrUpdateToc quotedFenceInsideCode `shouldBe` Right quotedFenceExpected

            -- Headings containing [, ], or \ are escaped inside TOC link labels (M33 Phase 2)
            let bracketHeadingInput :: DocumentBody
                bracketHeadingInput = DocumentBody $ Txt.unlines
                    [ "# Foo](https://evil.example)[Bar"
                    , "## Path C:\\\\dir\\[1]"
                    ]
                bracketHeadingExpected :: DocumentBody
                bracketHeadingExpected = DocumentBody $ Txt.unlines
                    [ "<!-- TOC -->"
                    , "- [Foo\\](https://evil.example)\\[Bar](#tt-md-h-foohttpsevilexamplebar)"
                    , "  - [Path C:\\\\dir\\[1\\]](#tt-md-h-path-cdir1)"
                    , "<!-- /TOC -->"
                    , ""
                    , "# Foo](https://evil.example)[Bar"
                    , "## Path C:\\\\dir\\[1]"
                    ]
            insertOrUpdateToc bracketHeadingInput `shouldBe` Right bracketHeadingExpected
            (insertOrUpdateToc bracketHeadingInput >>= insertOrUpdateToc) `shouldBe` Right bracketHeadingExpected

        it "M63 Phase 1: aligns empty heading slug consumption with Markdown preview parser" $ do
            let emptyThenSection :: DocumentBody
                emptyThenSection = DocumentBody (Txt.unlines
                    [ "#"
                    , "##   "
                    , "# ###"
                    , "> #"
                    , "# section"
                    ])
                expected :: DocumentBody
                expected = DocumentBody (Txt.unlines
                    [ "<!-- TOC -->"
                    , "- [section](#tt-md-h-section-4)"
                    , "<!-- /TOC -->"
                    , ""
                    , "#"
                    , "##   "
                    , "# ###"
                    , "> #"
                    , "# section"
                    ])
            insertOrUpdateToc emptyThenSection `shouldBe` Right expected
            insertOrUpdateToc (DocumentBody "#\n##   \n") `shouldBe` Left
                (ExtensionExecutionError
                    ExtErrNoTargetFound
                    (jaEnText
                        "見出しが見つからないため目次を生成できません。"
                        "No headings found to generate Table of Contents."))

        it "formatMarkdownBody and insertOrUpdateToc satisfy idempotency properties" $
            property $ \ str ->
                let body :: DocumentBody
                    body = DocumentBody (Txt.pack str)

                    tocIdempotent :: Bool
                    tocIdempotent = case insertOrUpdateToc body of
                        Left _    -> True
                        Right res -> insertOrUpdateToc res == Right res
                in  formatMarkdownBody (formatMarkdownBody body) == formatMarkdownBody body
                        && tocIdempotent

    describe "textTransformExtension" $ do
        it "sorts lines, deduplicates lines preserving order, and normalizes fullwidth alphanumerics including CRLF" $ do
            sortDocumentLines (DocumentBody "c\r\na\r\nb\r\n") `shouldBe` DocumentBody "a\nb\nc\n"
            sortDocumentLines (DocumentBody "") `shouldBe` DocumentBody ""
            dedupeDocumentLines (DocumentBody "b\r\na\r\nb\r\nc\r\na") `shouldBe` DocumentBody "b\na\nc"
            normalizeFullwidthAlnum (DocumentBody "Ｔａｍａ　１２３ＡＢＣテスト")
                `shouldBe` DocumentBody "Tama 123ABCテスト"

            let sortCtx :: ExtensionContext
                sortCtx = defaultExtensionContext (DocumentBody "b\na\n") FormatPlainText

                sortDescCtx :: ExtensionContext
                sortDescCtx = sortCtx { params = Map.singleton "order" "desc" }

                selSortCtx :: ExtensionContext
                selSortCtx = (defaultExtensionContext (DocumentBody "header\nc\na\nb\nfooter") FormatPlainText)
                    { selection = Just (TextSelection 7 12) }

                emojiSelCtx :: ExtensionContext
                emojiSelCtx = (defaultExtensionContext (DocumentBody "📝\nc\na\n") FormatPlainText)
                    { selection = Just (TextSelection 3 6) }

                dedupeCtx :: ExtensionContext
                dedupeCtx = defaultExtensionContext (DocumentBody "x\ny\nx\n") FormatPlainText

                normCtx :: ExtensionContext
                normCtx = defaultExtensionContext (DocumentBody "Ａ１　ｂ２") FormatPlainText
            fmap (.nextBody) (runExtensionCommand textTransformExtension (CommandId "sort-lines") sortCtx)
                `shouldBe` Right (DocumentBody "a\nb\n")
            fmap (.nextBody) (runExtensionCommand textTransformExtension (CommandId "sort-lines") sortDescCtx)
                `shouldBe` Right (DocumentBody "b\na\n")
            runExtensionCommand textTransformExtension (CommandId "sort-lines") selSortCtx
                `shouldBe` Right (defaultExtensionResult (DocumentBody "header\na\nb\nc\nfooter"))
                    { summary       = Just (jaEnText "行を昇順ソートしました。" "Sorted lines in ascending order.")
                    , nextSelection = Just (TextSelection 7 12)
                    }
            runExtensionCommand textTransformExtension (CommandId "sort-lines") emojiSelCtx
                `shouldBe` Right (defaultExtensionResult (DocumentBody "📝\na\nc\n"))
                    { summary       = Just (jaEnText "行を昇順ソートしました。" "Sorted lines in ascending order.")
                    , nextSelection = Just (TextSelection 3 6)
                    }
            fmap (.nextBody) (runExtensionCommand textTransformExtension (CommandId "dedupe-lines") dedupeCtx)
                `shouldBe` Right (DocumentBody "x\ny\n")
            fmap (.nextBody) (runExtensionCommand textTransformExtension (CommandId "normalize-fullwidth-alnum") normCtx)
                `shouldBe` Right (DocumentBody "A1 b2")

        it "protects fenced code, inline code, URLs, and leading fullwidth indents by default and supports protect_context=none with dynamic summary counts" $ do
            let sample :: DocumentBody
                sample = DocumentBody $ Txt.unlines
                    [ "　小説の１行目、ＡＢＣ　ＤＥＦ。"
                    , "参照: [サイト](https://example.com/パスＡ１) と https://ja.wikipedia.org/wiki/Ａ_(Ｂ) と `let Ｘ＝１` を確認。"
                    , "```hs"
                    , "let Ｙ = ２"
                    , "```"
                    , "　最後の３行目。"
                    ]
                expectedProtected :: DocumentBody
                expectedProtected = DocumentBody $ Txt.unlines
                    [ "　小説の1行目、ABC DEF。"
                    , "参照: [サイト](https://example.com/パスＡ１) と https://ja.wikipedia.org/wiki/Ａ_(Ｂ) と `let Ｘ＝１` を確認。"
                    , "```hs"
                    , "let Ｙ = ２"
                    , "```"
                    , "　最後の3行目。"
                    ]
            normalizeFullwidthAlnumWithProtection True sample `shouldBe` expectedProtected

            let ctxDefault :: ExtensionContext
                ctxDefault = defaultExtensionContext sample FormatMarkdown
            resDefault <- either (fail . show) pure $
                runExtensionCommand textTransformExtension (CommandId "normalize-fullwidth-alnum") ctxDefault
            resDefault.nextBody `shouldBe` expectedProtected
            resDefault.summary `shouldBe` Just (jaEnText "全角英数字を半角へ統一しました（9 文字変換）。" "Converted fullwidth alphanumerics to halfwidth (9 characters).")

            let ctxNone :: ExtensionContext
                ctxNone = ctxDefault { params = Map.singleton "protect_context" "none" }
            resNone <- either (fail . show) pure $
                runExtensionCommand textTransformExtension (CommandId "normalize-fullwidth-alnum") ctxNone
            resNone.nextBody `shouldBe` normalizeFullwidthAlnum sample
            fmap (resolveLocalizedText ResolvedLocaleJa) resNone.summary `shouldSatisfy` maybe False (Txt.isInfixOf "文字変換")

            -- Mid-line selection converts leading fullwidth space inside selection; inside-fence selection stays protected
            let midLineDoc :: DocumentBody
                midLineDoc = DocumentBody "前文　Ａ１"
                ctxMidSel :: ExtensionContext
                ctxMidSel = (defaultExtensionContext midLineDoc FormatPlainText)
                    { selection = Just (TextSelection 2 5) }
            fmap (.nextBody) (runExtensionCommand textTransformExtension (CommandId "normalize-fullwidth-alnum") ctxMidSel)
                `shouldBe` Right (DocumentBody "前文 A1")

            let fencedDoc :: DocumentBody
                fencedDoc = DocumentBody "```hs\nlet Ｘ = １\n```\n"
                ctxInFence :: ExtensionContext
                ctxInFence = (defaultExtensionContext fencedDoc FormatMarkdown)
                    { selection = Just (TextSelection 6 15) }
            resInFence <- either (fail . show) pure $
                runExtensionCommand textTransformExtension (CommandId "normalize-fullwidth-alnum") ctxInFence
            resInFence.nextBody `shouldBe` fencedDoc
            resInFence.summary `shouldBe` Just (jaEnText "全角英数字を半角へ統一しました（変換対象なし）。" "No fullwidth alphanumerics to convert.")

            -- Mid-line selection starting with "~~~" outside a fence must not falsely open a fence
            let midTildeDoc :: DocumentBody
                midTildeDoc = DocumentBody "prose ~~~Ａ１\n次の行Ｂ２"
                ctxMidTilde :: ExtensionContext
                ctxMidTilde = (defaultExtensionContext midTildeDoc FormatMarkdown)
                    { selection = Just (TextSelection 6 17) }
            fmap (.nextBody) (runExtensionCommand textTransformExtension (CommandId "normalize-fullwidth-alnum") ctxMidTilde)
                `shouldBe` Right (DocumentBody "prose ~~~A1\n次の行B2")

            -- Mid-line selection starting with "```" inside an open fence must not falsely close the fence
            let midFenceCloseDoc :: DocumentBody
                midFenceCloseDoc = DocumentBody "```\necho ```\nsecret Ｘ\n```"
                ctxMidFenceClose :: ExtensionContext
                ctxMidFenceClose = (defaultExtensionContext midFenceCloseDoc FormatMarkdown)
                    { selection = Just (TextSelection 9 25) }
            fmap (.nextBody) (runExtensionCommand textTransformExtension (CommandId "normalize-fullwidth-alnum") ctxMidFenceClose)
                `shouldBe` Right midFenceCloseDoc

        it "satisfies structural QuickCheck invariants (sortedness, uniqueness, fullwidth elimination, idempotency)" $
            property $ \ str ->
                let body :: DocumentBody
                    body = DocumentBody (Txt.pack str)

                    sortedLines :: [Text]
                    sortedLines = Txt.lines (toText (sortDocumentLines body))

                    dedupedLines :: [Text]
                    dedupedLines = Txt.lines (toText (dedupeDocumentLines body))

                    normalizedTxt :: Text
                    normalizedTxt = toText (normalizeFullwidthAlnum body)
                in  sortedLines == sort sortedLines
                        && length dedupedLines == Set.size (Set.fromList dedupedLines)
                        && not (Txt.any isFullwidthTarget normalizedTxt)
                        && sortDocumentLines (sortDocumentLines body) == sortDocumentLines body
                        && dedupeDocumentLines (dedupeDocumentLines body) == dedupeDocumentLines body
                        && normalizeFullwidthAlnum (normalizeFullwidthAlnum body) == normalizeFullwidthAlnum body

    describe "rubyToolsExtension" $ do
        it "normalizes mixed ruby/bouten styles across both Markdown and PlainText while preserving selection context and code fences" $ do
            let sample :: DocumentBody
                sample = DocumentBody "昨日{今日|きょう}と|魔法《マジック》と《《強調》》と`{保護|ほご}`\n```\n{コード|こーど}\n```\n"

                ctxAuto :: ExtensionContext
                ctxAuto = defaultExtensionContext sample FormatPlainText

                ctxBrace :: ExtensionContext
                ctxBrace = ctxAuto { params = Map.fromList [("ruby_style", "markdown_brace"), ("bouten_mode", "strip")] }

                ctxNarou :: ExtensionContext
                ctxNarou = ctxAuto { params = Map.fromList [("ruby_style", "aozora_auto"), ("bouten_mode", "ruby_dots")] }

                ctxAozoraNote :: ExtensionContext
                ctxAozoraNote = ctxAuto { params = Map.fromList [("ruby_style", "aozora_explicit"), ("bouten_mode", "aozora_note")] }

                ctxHalfPipe :: ExtensionContext
                ctxHalfPipe = ctxAuto { params = Map.fromList [("ruby_style", "half_pipe_aozora"), ("bouten_mode", "keep_kakuyomu")] }

                ctxIncompat :: ExtensionContext
                ctxIncompat = (defaultExtensionContext (DocumentBody "｜a{b}《r》") FormatMarkdown)
                    { params = Map.singleton "ruby_style" "markdown_brace" }

                -- Select only "{今日|きょう}" immediately after kanji "昨日" -> must keep explicit '｜'
                ctxSel :: ExtensionContext
                ctxSel = (defaultExtensionContext (DocumentBody "昨日{今日|きょう}と{明日|あした}") FormatMarkdown)
                    { selection = Just (TextSelection 2 10) }

            fmap (.nextBody) (runExtensionCommand rubyToolsExtension (CommandId "normalize-ruby") ctxAuto)
                `shouldBe` Right (DocumentBody "昨日｜今日《きょう》と魔法《マジック》と《《強調》》と`{保護|ほご}`\n```\n{コード|こーど}\n```\n")
            fmap (.nextBody) (runExtensionCommand rubyToolsExtension (CommandId "normalize-ruby") ctxBrace)
                `shouldBe` Right (DocumentBody "昨日{今日|きょう}と{魔法|マジック}と強調と`{保護|ほご}`\n```\n{コード|こーど}\n```\n")
            fmap (.nextBody) (runExtensionCommand rubyToolsExtension (CommandId "normalize-ruby") ctxNarou)
                `shouldBe` Right (DocumentBody "昨日｜今日《きょう》と魔法《マジック》と強《・》調《・》と`{保護|ほご}`\n```\n{コード|こーど}\n```\n")
            fmap (.nextBody) (runExtensionCommand rubyToolsExtension (CommandId "normalize-ruby") ctxAozoraNote)
                `shouldBe` Right (DocumentBody "昨日｜今日《きょう》と｜魔法《マジック》と強調［＃「強調」に傍点］と`{保護|ほご}`\n```\n{コード|こーど}\n```\n")
            fmap (.nextBody) (runExtensionCommand rubyToolsExtension (CommandId "normalize-ruby") ctxHalfPipe)
                `shouldBe` Right (DocumentBody "昨日|今日《きょう》と|魔法《マジック》と《《強調》》と`{保護|ほご}`\n```\n{コード|こーど}\n```\n")
            fmap (.nextBody) (runExtensionCommand rubyToolsExtension (CommandId "normalize-ruby") ctxIncompat)
                `shouldBe` Right (DocumentBody "｜a{b}《r》")
            runExtensionCommand rubyToolsExtension (CommandId "normalize-ruby") ctxSel
                `shouldBe` Right (defaultExtensionResult (DocumentBody "昨日｜今日《きょう》と{明日|あした}"))
                    { summary       = Just (jaEnText "ルビ・傍点記法を統一しました。" "Normalized ruby and emphasis dot notation.")
                    , nextSelection = Just (TextSelection 2 10)
                    }

        it "strips ruby with optional bouten stripping while keeping code spans protected" $ do
            let input :: DocumentBody
                input = DocumentBody "｜漢字《かんじ》と{東京|とうきょう}と《《強調》》と`{保護|ほご}`"

                ctxKeepBouten :: ExtensionContext
                ctxKeepBouten = defaultExtensionContext input FormatMarkdown

                ctxStripAll :: ExtensionContext
                ctxStripAll = ctxKeepBouten { params = Map.singleton "strip_bouten" "true" }

            fmap (.nextBody) (runExtensionCommand rubyToolsExtension (CommandId "strip-ruby") ctxKeepBouten)
                `shouldBe` Right (DocumentBody "漢字と東京と《《強調》》と`{保護|ほご}`")
            fmap (.nextBody) (runExtensionCommand rubyToolsExtension (CommandId "strip-ruby") ctxStripAll)
                `shouldBe` Right (DocumentBody "漢字と東京と強調と`{保護|ほご}`")
            fst (stripRubyBody True Nothing input) `shouldBe` DocumentBody "漢字と東京と強調と`{保護|ほご}`"
            fst (normalizeRubyBody defaultRubyConvertOptions Nothing (DocumentBody "{東京|とうきょう}"))
                `shouldBe` DocumentBody "東京《とうきょう》"

    describe "japaneseManuscriptFormatterExtension (M69 Phase 1)" $ do
        it "adds and removes paragraph fullwidth indentation while protecting dialogue, frontmatter, headings, lists, and code blocks" $ do
            let input :: DocumentBody
                input = DocumentBody $ Txt.unlines
                    [ "---"
                    , "title: 短編"
                    , "---"
                    , "# 第一章"
                    , ""
                    , "これは地の文である。"
                    , "「会話文は字下げしない」"
                    , "　すでに字下げ済みの段落。"
                    , "- 箇条書き"
                    , "```"
                    , "code line"
                    , "```"
                    ]
                expectedAdded :: DocumentBody
                expectedAdded = DocumentBody $ Txt.unlines
                    [ "---"
                    , "title: 短編"
                    , "---"
                    , "# 第一章"
                    , ""
                    , "　これは地の文である。"
                    , "「会話文は字下げしない」"
                    , "　すでに字下げ済みの段落。"
                    , "- 箇条書き"
                    , "```"
                    , "code line"
                    , "```"
                    ]
            fst (addParagraphIndentBody True True input) `shouldBe` expectedAdded
            fst (addParagraphIndentBody True True expectedAdded) `shouldBe` expectedAdded
            fmap (.nextBody) (runExtensionCommand japaneseManuscriptFormatterExtension (CommandId "add-paragraph-indent") (defaultExtensionContext input FormatMarkdown))
                `shouldBe` Right expectedAdded

            -- skip_dialogue=false indents dialogue lines too
            let ctxIncDialogue :: ExtensionContext
                ctxIncDialogue = (defaultExtensionContext (DocumentBody "「会話」\n地の文\n") FormatPlainText)
                    { params = Map.singleton "skip_dialogue" "false" }
            fmap (.nextBody) (runExtensionCommand japaneseManuscriptFormatterExtension (CommandId "add-paragraph-indent") ctxIncDialogue)
                `shouldBe` Right (DocumentBody "　「会話」\n　地の文\n")

            -- remove-paragraph-indent single vs all
            let indented :: DocumentBody
                indented = DocumentBody "　段落1\n　　段落2\n"
            fst (removeParagraphIndentBody False False indented) `shouldBe` DocumentBody "段落1\n　段落2\n"
            fst (removeParagraphIndentBody False True indented) `shouldBe` DocumentBody "段落1\n段落2\n"

        it "normalizes ellipses/dashes to even counts and inserts fullwidth space after !/? while protecting code and URLs" $ do
            let input :: DocumentBody
                input = DocumentBody $ Txt.unlines
                    [ "静寂…そして...さらに・・・と―と―――。"
                    , "「本当か！すごいな！？待て」"
                    , "`...` と https://example.com/a...b!c は保護。"
                    , "```"
                    , "…と―と！あ"
                    , "```"
                    ]
                expected :: DocumentBody
                expected = DocumentBody $ Txt.unlines
                    [ "静寂……そして……さらに……と――と――――。"
                    , "「本当か！　すごいな！？　待て」"
                    , "`...` と https://example.com/a...b!c は保護。"
                    , "```"
                    , "…と―と！あ"
                    , "```"
                    ]
            fst (normalizeNovelSymbolsBody True True "―" input) `shouldBe` expected
            -- Idempotent on second run
            fst (normalizeNovelSymbolsBody True True "―" expected) `shouldBe` expected
            fmap (.nextBody) (runExtensionCommand japaneseManuscriptFormatterExtension (CommandId "normalize-novel-symbols") (defaultExtensionContext input FormatMarkdown))
                `shouldBe` Right expected

        it "unifies Japanese punctuation styles while protecting code spans and URLs" $ do
            let input :: DocumentBody
                input = DocumentBody "これは，テストです．`keep，code．` https://example.com/a"
            fst (unifyPunctuationBody True PunctToutenKuten input)
                `shouldBe` DocumentBody "これは、テストです。`keep，code．` https://example.com/a"
            fst (unifyPunctuationBody True PunctCommaPeriod (DocumentBody "あ、い。"))
                `shouldBe` DocumentBody "あ，い．"
            fst (unifyPunctuationBody True PunctCommaKuten (DocumentBody "あ、い．"))
                `shouldBe` DocumentBody "あ，い。"

        it "is idempotent for arbitrary text on paragraph indent and novel symbol normalization" $
            property $ \ str ->
                let body :: DocumentBody
                    body = DocumentBody (Txt.pack str)
                    added1 :: DocumentBody
                    added1 = fst (addParagraphIndentBody True True body)
                    norm1 :: DocumentBody
                    norm1 = fst (normalizeNovelSymbolsBody True True "―" body)
                    punct1 :: DocumentBody
                    punct1 = fst (unifyPunctuationBody True PunctToutenKuten body)
                in  fst (addParagraphIndentBody True True added1) == added1
                        && fst (normalizeNovelSymbolsBody True True "―" norm1) == norm1
                        && fst (unifyPunctuationBody True PunctToutenKuten punct1) == punct1

    describe "markdownTableToolsExtension (M69 Phase 1)" $ do
        it "aligns GFM tables using East-Asian display widths, preserves alignment markers, and protects escaped pipes & code blocks" $ do
            eastAsianTextWidth "ABC" `shouldBe` 3
            eastAsianTextWidth "日本語" `shouldBe` 6
            eastAsianTextWidth "A日本1" `shouldBe` 6

            let input :: DocumentBody
                input = DocumentBody $ Txt.unlines
                    [ "| 項目 | 値 | 備考 |"
                    , "| :--- | :---: | ---: |"
                    , "| a | 12 | `x|y` |"
                    , "| 日本語 | 1000 | a\\|b |"
                    , ""
                    , "```"
                    , "| raw | table |"
                    , "| --- | --- |"
                    , "| 1 | 2 |"
                    , "```"
                    ]
                expected :: DocumentBody
                expected = DocumentBody $ Txt.unlines
                    [ "| 項目   |  値   |  備考 |"
                    , "| :----- | :---: | ----: |"
                    , "| a      |  12   | `x|y` |"
                    , "| 日本語 | 1000  |  a\\|b |"
                    , ""
                    , "```"
                    , "| raw | table |"
                    , "| --- | --- |"
                    , "| 1 | 2 |"
                    , "```"
                    ]
            alignMarkdownTablesBody input `shouldBe` expected
            -- Idempotent
            alignMarkdownTablesBody expected `shouldBe` expected
            fmap (.nextBody) (runExtensionCommand markdownTableToolsExtension (CommandId "align-tables") (defaultExtensionContext input FormatMarkdown))
                `shouldBe` Right expected

        it "converts CSV / TSV to aligned GFM tables and back while escaping quotes, commas, and pipes" $ do
            let csvInput :: DocumentBody
                csvInput = DocumentBody "名前,説明,備考\n\"山田, 太郎\",A|B,\"\"\"引用\"\"\"\n"
            case csvTsvToMarkdownTable DelimAuto csvInput of
                Left err -> fail ("Expected CSV->table success, got: " <> show err)
                Right tbl -> do
                    toText tbl `shouldSatisfy` Txt.isInfixOf "山田, 太郎"
                    toText tbl `shouldSatisfy` Txt.isInfixOf "A\\|B"
                    case markdownTableToCsvTsv DelimCsv tbl of
                        Left err2 -> fail ("Expected table->CSV success, got: " <> show err2)
                        Right backCsv -> do
                            toText backCsv `shouldSatisfy` Txt.isInfixOf "\"山田, 太郎\""
                            toText backCsv `shouldSatisfy` Txt.isInfixOf "A|B"
                            toText backCsv `shouldSatisfy` Txt.isInfixOf "\"\"\"引用\"\"\""

            let tsvInput :: DocumentBody
                tsvInput = DocumentBody "Col1\tCol2\nval1\tval2\n"
            case csvTsvToMarkdownTable DelimAuto tsvInput of
                Left err -> fail ("Expected TSV->table success, got: " <> show err)
                Right tbl ->
                    markdownTableToCsvTsv DelimTsv tbl `shouldBe` Right tsvInput

            runExtensionCommand markdownTableToolsExtension (CommandId "table-to-csv-tsv") (defaultExtensionContext (DocumentBody "テーブルなし") FormatMarkdown)
                `shouldSatisfy` isCommandFailed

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

isFullwidthTarget :: Char -> Bool
isFullwidthTarget ch =
    ch == '\x3000'
        || (ch >= '\xFF10' && ch <= '\xFF19')
        || (ch >= '\xFF21' && ch <= '\xFF3A')
        || (ch >= '\xFF41' && ch <= '\xFF5A')
