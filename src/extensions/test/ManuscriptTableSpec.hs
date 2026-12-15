{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings   #-}

-- | 日本語原稿整形 ('JapaneseManuscriptFormatter') および
-- GFM テーブル整形／CSV・TSV 相互変換 ('MarkdownTableTools') の仕様テスト。
module ManuscriptTableSpec
    ( spec
    ) where

import qualified Data.Map.Strict                                    as Map
import qualified Data.Text                                          as Txt
import           TamaTsuzura.Common.Document                        (DocumentBody(..), DocumentFormat(..))
import           TamaTsuzura.Common.Text                            (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId(..)
    , ExtensionContext(..)
    , ExtensionError(..)
    , ExtensionResult(..)
    , defaultExtensionContext
    , runExtensionCommand
    )
import           TamaTsuzura.Extensions.JapaneseManuscriptFormatter
    ( PunctuationStyle(..)
    , addParagraphIndentBody
    , japaneseManuscriptFormatterExtension
    , normalizeNovelSymbolsBody
    , removeParagraphIndentBody
    , unifyPunctuationBody
    )
import           TamaTsuzura.Extensions.MarkdownTableTools
    ( TableDelimiter(..)
    , alignMarkdownTablesBody
    , csvTsvToMarkdownTable
    , eastAsianTextWidth
    , markdownTableToCsvTsv
    , markdownTableToolsExtension
    )
import           Test.Hspec                                         (Spec, describe, it, shouldBe, shouldSatisfy)
import           Test.QuickCheck                                    (property)

-- | 日本語原稿整形および Markdown テーブルツールの仕様スイート。
spec :: Spec
spec = do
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

isCommandFailed :: Either ExtensionError ExtensionResult -> Bool
isCommandFailed (Left ExtensionExecutionError{}) = True
isCommandFailed _                                = False
