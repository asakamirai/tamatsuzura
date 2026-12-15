{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 日本語文章・小説原稿向けの純粋な校正・診断（Lint）を行う同梱拡張 (M69 Phase 2)。
-- 括弧の対応漏れ、ら抜き言葉、文末連続、長文警告、表記揺れ、カスタム禁止・注意語を検出し、
-- CodeMirror 6 互換の UTF-16 範囲と任意の Quick Fix を 'ExtensionDiagnostic' として返す。
-- Markdown 文書では YAML Frontmatter・フェンスドコードブロック・インラインコード・URL・HTML コメントを保護し、
-- 先頭文字ディスパッチテーブルによる単一パス走査とゼロ 4-タプル文分割で大規模文書でも高速に完結する。
module TamaTsuzura.Extensions.JapaneseProseLint
    ( japaneseProseLintExtension
    , ProseLintOptions(..)
    , defaultProseLintOptions
    , lintJapaneseProse
    , maxProseDiagnostics
    ) where

import           Data.List                                            (sortOn)
import           Data.List.NonEmpty                                   (NonEmpty(..))
import qualified Data.Map.Strict                                      as Map
import           Data.Maybe                                           (fromMaybe)
import           Data.Text                                            (Text)
import qualified Data.Text                                            as Txt
import           TamaTsuzura.Common.Document                          (DocumentBody, DocumentFormat(..))
import           TamaTsuzura.Common.ToText                            (ToText(..))
import           TamaTsuzura.Common.Util                              (dedupPreserveOrder, showInt)
import           TamaTsuzura.ExtensionApi
    ( CommandExecutionProfile(..)
    , CommandFormatScope(..)
    , CommandId(..)
    , DiagnosticRange(..)
    , DiagnosticSeverity(..)
    , Extension(..)
    , ExtensionCategory(..)
    , ExtensionContext(..)
    , ExtensionDiagnostic(..)
    , ExtensionId(..)
    , ExtensionMetadata(..)
    , ExtensionResult(..)
    , LocalizedText
    , defaultExtensionCommand
    , defaultExtensionResult
    , defaultExtensionVersion
    , defaultParamTextMaxLength
    , jaEnText
    , mkBoolParam
    , mkIntParam
    , mkTextParam
    , parseBoolParam
    , parseIntParam
    , withExecutionProfile
    )
import           TamaTsuzura.Extensions.Internal
    ( formatCountEn
    , normalizeLineEndings
    )
import           TamaTsuzura.Extensions.JapaneseProseLint.Indexer       (buildIndexedLines)
import           TamaTsuzura.Extensions.JapaneseProseLint.SegmentRules  (runSegmentRules)
import           TamaTsuzura.Extensions.JapaneseProseLint.SentenceRules (checkParagraphSentences)
import           TamaTsuzura.Extensions.JapaneseProseLint.Types
    ( IndexedLine(..)
    , ProseLintOptions(..)
    , ProseSegment
    , defaultProseLintOptions
    , maxProseDiagnostics
    )

-- | 日本語文章の校正チェック・診断を提供する同梱拡張 (オプトイン既定無効)。
japaneseProseLintExtension :: Extension
japaneseProseLintExtension = Extension
    { metadata = ExtensionMetadata
        { extensionId    = ExtensionId "japanese-prose-lint"
        , name           = jaEnText "日本語文章校正（Lint）" "Japanese Prose Lint"
        , description    = jaEnText
            "括弧対応漏れ・ら抜き言葉・文末連続・長文警告・表記揺れ・カスタム注意語を検出し、波線表示と Quick Fix を提供します。"
            "Detects unmatched brackets, ra-nuki verb forms, repeated sentence endings, long sentences, spelling variants, and custom watchwords with inline underlines and Quick Fixes."
        , version        = defaultExtensionVersion
        , category       = CategoryLint
        , defaultEnabled = False
        }
    , commands =
        withExecutionProfile DiagnosticCommand
            (defaultExtensionCommand
                (CommandId "lint-japanese-prose")
                (jaEnText "日本語文章を校正チェック" "Run Japanese prose lint")
                (jaEnText
                    "本文全体を校正チェックし、括弧漏れ・ら抜き言葉・文末連続・長文・表記揺れ・カスタム注意語を診断パネルと波線で表示します。"
                    "Checks Japanese prose for unmatched brackets, ra-nuki verbs, repeated endings, long sentences, variants, and watchwords.")
                AnyFormat
                [ mkIntParam "max_sentence_chars" (jaEnText "長文警告の文字数しきい値" "Long sentence threshold (chars)") 120 (Just 40) (Just 500)
                , mkIntParam "max_consecutive_endings" (jaEnText "文末連続の警告回数" "Repeated sentence endings threshold") 3 (Just 2) (Just 10)
                , mkBoolParam "check_ranuki" (jaEnText "ら抜き言葉をチェック" "Check ra-nuki verb forms") True
                , mkBoolParam "check_variants" (jaEnText "表記揺れをチェック" "Check spelling variants") True
                , mkTextParam "custom_ng_words" (jaEnText "カスタム注意語（カンマ区切り）" "Custom watchwords (comma-separated)") "" defaultParamTextMaxLength (Just (jaEnText "例: とても,非常に" "e.g. very,extremely"))
                ]
                (\ ctx ->
                    let opts :: ProseLintOptions
                        opts = parseLintOptions ctx.params

                        diags :: [ExtensionDiagnostic]
                        diags = lintJapaneseProse opts ctx.format ctx.body

                        summaryTxt :: LocalizedText
                        summaryTxt = formatLintSummary diags
                    in  Right (defaultExtensionResult ctx.body)
                            { summary     = Just summaryTxt
                            , diagnostics = diags
                            }))
            :| []
    }
  where
    parseLintOptions :: Map.Map Text Text -> ProseLintOptions
    parseLintOptions params = ProseLintOptions
        { maxSentenceChars =
            parseIntParam (Just 40) (Just 500) 120 (fromMaybe "120" (Map.lookup "max_sentence_chars" params))
        , maxConsecutiveEndings =
            parseIntParam (Just 2) (Just 10) 3 (fromMaybe "3" (Map.lookup "max_consecutive_endings" params))
        , checkRanuki =
            parseBoolParam True (fromMaybe "true" (Map.lookup "check_ranuki" params))
        , checkVariants =
            parseBoolParam True (fromMaybe "true" (Map.lookup "check_variants" params))
        , customNgWords =
            parseCustomNgWords (fromMaybe "" (Map.lookup "custom_ng_words" params))
        }

    parseCustomNgWords :: Text -> [Text]
    parseCustomNgWords raw =
        let parts :: [Text]
            parts = Txt.split (\ c -> c == ',' || c == '、' || c == '\n') raw
            cleaned :: [Text]
            cleaned = filter (not . Txt.null) (map Txt.strip parts)
        in  take 32 (dedupPreserveOrder cleaned)

    formatLintSummary :: [ExtensionDiagnostic] -> LocalizedText
    formatLintSummary [] = jaEnText
        "校正チェック完了: 問題は見つかりませんでした。"
        "Lint complete: no issues found."
    formatLintSummary diags =
        let errCnt :: Int
            errCnt = length (filter (\ d -> d.severity == DiagError) diags)
            warnCnt :: Int
            warnCnt = length (filter (\ d -> d.severity == DiagWarning) diags)
            infoCnt :: Int
            infoCnt = length (filter (\ d -> d.severity == DiagInfo) diags)
        in  jaEnText
                ( "校正チェック完了: "
                    <> showInt (length diags)
                    <> " 件の指摘（エラー "
                    <> showInt errCnt
                    <> " / 警告 "
                    <> showInt warnCnt
                    <> " / 情報 "
                    <> showInt infoCnt
                    <> "）"
                )
                ( "Lint complete: "
                    <> formatCountEn (length diags) "issue" "issues"
                    <> " ("
                    <> formatCountEn errCnt "error" "errors"
                    <> " / "
                    <> formatCountEn warnCnt "warning" "warnings"
                    <> " / "
                    <> showInt infoCnt
                    <> " info)"
                )

-- | 本文全体へ日本語校正チェックを実行し、位置順（開始 UTF-16 オフセット昇順）に整列した
-- 多言語 ('LocalizedText') 診断一覧を返す。
lintJapaneseProse ::
       ProseLintOptions
    -> DocumentFormat
    -> DocumentBody
    -> [ExtensionDiagnostic]
lintJapaneseProse opts fmt body =
    let normalized :: Text
        normalized = normalizeLineEndings (toText body)

        indexed :: [IndexedLine]
        indexed = buildIndexedLines (fmt == FormatMarkdown) normalized

        allSegments :: [ProseSegment]
        allSegments = concatMap (.ilSegments) (filter (not . (.ilSkipAll)) indexed)

        segmentDiags :: [ExtensionDiagnostic]
        segmentDiags = runSegmentRules opts allSegments

        sentenceDiags :: [ExtensionDiagnostic]
        sentenceDiags = checkParagraphSentences opts indexed

        combined :: [ExtensionDiagnostic]
        combined = segmentDiags <> sentenceDiags
    in  take maxProseDiagnostics (sortOn (\ d -> (d.range.startUtf16, d.range.endUtf16, d.ruleId)) combined)
