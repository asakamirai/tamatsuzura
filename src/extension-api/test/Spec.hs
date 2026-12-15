{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module Main
    ( main
    ) where

import           Data.Aeson                  (FromJSON, ToJSON, eitherDecode, encode, toJSON)
import qualified Data.Map.Strict             as Map
import           Data.List.NonEmpty          (NonEmpty(..))
import qualified Data.Text                   as Txt
import           TamaTsuzura.Common.Document (DocumentBody(..), DocumentFormat(..))
import           TamaTsuzura.Common.Text     (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandExecutionProfile(..)
    , CommandFormatScope(..)
    , CommandId(..)
    , DiagnosticQuickFix(..)
    , DiagnosticRange(..)
    , DiagnosticSeverity(..)
    , Extension(..)
    , ExtensionCategory(..)
    , ExtensionCommand(..)
    , ExtensionCommandInfo(..)
    , ExtensionContext(..)
    , ExtensionDiagnostic(..)
    , ExtensionDocumentMeta(..)
    , ExtensionError(..)
    , ExtensionErrorCode(..)
    , ExtensionId(..)
    , ExtensionMetadata(..)
    , ExtensionMetadataPatch(..)
    , ExtensionParamOption(..)
    , ExtensionParamSpec(..)
    , ExtensionParamType(..)
    , ExtensionRegistryError(..)
    , ExtensionResult(..)
    , LocalizedText
    , PatchField(..)
    , ResolvedLocale(..)
    , TextSelection(..)
    , defaultExtensionCommand
    , defaultExtensionContext
    , defaultExtensionResult
    , defaultExtensionVersion
    , defaultParamTextMaxLength
    , emptyExtensionMetadataPatch
    , extensionErrorCode
    , findExtensionCommand
    , hasMetadataPatchChanges
    , isMarkdownOnlyScope
    , jaEnText
    , maxExtensionParamValueLength
    , maxExtensionParamsPerCommand
    , mkBoolParam
    , mkIntParam
    , mkSelectParam
    , mkSimpleExtension
    , mkTextParam
    , paramDefaultValueText
    , parseBoolParam
    , parseIntParam
    , plainLocalizedText
    , profileProducesDiagnostics
    , profilePromptsOnRun
    , profileSupportsSaveHook
    , resolveExtensionError
    , resolveLocalizedText
    , runExtensionCommand
    , selectionRange
    , toExtensionCommandInfo
    , validateExtensionRegistry
    , withExecutionProfile
    )
import           Test.Hspec                  (Spec, describe, hspec, it, shouldBe)

main :: IO ()
main = hspec spec

-- | 'encode' ('toEncoding') と 'toJSON' の構造一致および 'eitherDecode' 往復を検証する補助関数。
assertJsonRoundTrip :: (Eq a, Show a, ToJSON a, FromJSON a) => a -> IO ()
assertJsonRoundTrip val = do
    eitherDecode (encode val) `shouldBe` Right val
    eitherDecode (encode val) `shouldBe` Right (toJSON val)

spec :: Spec
spec = do
    describe "ExtensionApi v3 contract" $ do
        it "applies a pure buffer transform via mkSimpleExtension and runExtensionCommand" $ do
            let meta :: ExtensionMetadata
                meta = ExtensionMetadata
                    { extensionId    = ExtensionId "identity"
                    , name           = jaEnText "恒等変換" "Identity"
                    , description    = jaEnText "契約確認用の恒等拡張" "No-op extension for contract check"
                    , version        = defaultExtensionVersion
                    , category       = CategoryFormatting
                    , defaultEnabled = True
                    }
                ext :: Extension
                ext = mkSimpleExtension meta (CommandId "run") AnyFormat id

                ctx :: ExtensionContext
                ctx = defaultExtensionContext (DocumentBody "hello") FormatMarkdown
            toText ext.metadata `shouldBe` "identity: 恒等変換"
            resolveLocalizedText ResolvedLocaleJa ext.metadata.name `shouldBe` "恒等変換"
            resolveLocalizedText ResolvedLocaleEn ext.metadata.name `shouldBe` "Identity"
            resolveLocalizedText ResolvedLocaleEn (plainLocalizedText "Fallback") `shouldBe` "Fallback"
            selectionRange (TextSelection 5 2) `shouldBe` (2, 5)
            runExtensionCommand ext (CommandId "run") ctx
                `shouldBe` Right (defaultExtensionResult (DocumentBody "hello"))

        it "enforces MarkdownOnly format scope, structured errors, and missing command IDs" $ do
            let meta :: ExtensionMetadata
                meta = ExtensionMetadata
                    { extensionId    = ExtensionId "md-only"
                    , name           = jaEnText "MD専用" "MD Only"
                    , description    = jaEnText "Markdown 専用テスト" "Markdown-only test"
                    , version        = defaultExtensionVersion
                    , category       = CategoryMarkdown
                    , defaultEnabled = True
                    }
                ext :: Extension
                ext = mkSimpleExtension meta (CommandId "fmt") MarkdownOnly id

                plainCtx :: ExtensionContext
                plainCtx = defaultExtensionContext (DocumentBody "plain") FormatPlainText

                mdCtx :: ExtensionContext
                mdCtx = defaultExtensionContext (DocumentBody "# ok") FormatMarkdown

                execErr :: ExtensionError
                execErr = ExtensionExecutionError ExtErrNoTargetFound (jaEnText "対象がありません。" "No target found.")

                failingExt :: Extension
                failingExt = Extension
                    { metadata = mkMeta "fail-ext"
                    , commands =
                        defaultExtensionCommand
                            (CommandId "boom")
                            (jaEnText "失敗" "Boom")
                            (jaEnText "常に失敗" "Always fails")
                            AnyFormat
                            []
                            (\ _ -> Left execErr)
                            :| []
                    }
            runExtensionCommand ext (CommandId "fmt") plainCtx
                `shouldBe` Left (ExtensionUnsupportedFormat FormatMarkdown FormatPlainText)
            runExtensionCommand ext (CommandId "fmt") mdCtx
                `shouldBe` Right (defaultExtensionResult (DocumentBody "# ok"))
            runExtensionCommand ext (CommandId "missing") plainCtx
                `shouldBe` Left (ExtensionCommandNotFound (ExtensionId "md-only") (CommandId "missing"))
            runExtensionCommand failingExt (CommandId "boom") plainCtx
                `shouldBe` Left execErr
            extensionErrorCode execErr `shouldBe` ExtErrNoTargetFound
            resolveExtensionError ResolvedLocaleJa execErr `shouldBe` "対象がありません。"
            resolveExtensionError ResolvedLocaleEn execErr `shouldBe` "No target found."
            fmap toExtensionCommandInfo (findExtensionCommand ext (CommandId "fmt"))
                `shouldBe` Just ExtensionCommandInfo
                    { commandId        = CommandId "fmt"
                    , label            = jaEnText "MD専用" "MD Only"
                    , description      = jaEnText "Markdown 専用テスト" "Markdown-only test"
                    , formatScope      = MarkdownOnly
                    , paramSpecs       = []
                    , executionProfile = TransformCommand False
                    }
            fmap toExtensionCommandInfo (findExtensionCommand ext (CommandId "missing"))
                `shouldBe` Nothing

        it "supports v3 typed params, PatchField metadata patches, diagnostics, and exclusive execution profiles" $ do
            let selSpec :: ExtensionParamSpec
                selSpec = mkSelectParam "mode" (jaEnText "モード" "Mode") "a"
                    (ExtensionParamOption "a" (jaEnText "案A" "Option A") :| [])

                txtSpec :: ExtensionParamSpec
                txtSpec = mkTextParam "prefix" (jaEnText "接頭辞" "Prefix") "" 64 (Just (jaEnText "例: > " "e.g. > "))

                intSpec :: ExtensionParamSpec
                intSpec = mkIntParam "limit" (jaEnText "上限" "Limit") 120 (Just 40) (Just 500)

                boolSpec :: ExtensionParamSpec
                boolSpec = mkBoolParam "strict" (jaEnText "厳格" "Strict") True

                diag :: ExtensionDiagnostic
                diag = ExtensionDiagnostic
                    { ruleId   = "ranuki-kotoba"
                    , severity = DiagWarning
                    , range    = DiagnosticRange 0 3 1 1
                    , message  = jaEnText "ら抜き言葉の可能性があります" "Possible ra-nuki verb form"
                    , quickFix = Just DiagnosticQuickFix
                        { fixTitle    = jaEnText "「見られる」へ修正" "Fix to 見られる"
                        , replacement = "見られる"
                        }
                    }

                patch :: ExtensionMetadataPatch
                patch = emptyExtensionMetadataPatch
                    { patchTitle  = SetField "同期後タイトル"
                    , patchFolder = SetField Nothing
                    }

                diagCmd :: ExtensionCommand
                diagCmd = ExtensionCommand
                    { commandId        = CommandId "lint-prose"
                    , label            = jaEnText "校正" "Lint"
                    , description      = jaEnText "v3 診断テスト" "v3 diagnostic test"
                    , formatScope      = AnyFormat
                    , paramSpecs       = [selSpec, txtSpec, intSpec, boolSpec]
                    , executionProfile = DiagnosticCommand
                    , runCommand       = \ ctx -> Right (defaultExtensionResult ctx.body)
                        { summary     = Just (jaEnText "1 件検出しました。" "Found 1 issue.")
                        , metaPatch   = Just patch
                        , diagnostics = [diag]
                        }
                    }

                v3Ext :: Extension
                v3Ext = Extension
                    { metadata = (mkMeta "v3-ext") { category = CategoryLint }
                    , commands = diagCmd :| []
                    }

                ctxWithMeta :: ExtensionContext
                ctxWithMeta = (defaultExtensionContext (DocumentBody "見れる") FormatPlainText)
                    { docMeta = Just ExtensionDocumentMeta
                        { title  = "元タイトル"
                        , folder = Just "novel/ch1"
                        , tags   = ["draft"]
                        }
                    , locale  = ResolvedLocaleEn
                    }
            toText CategoryLint `shouldBe` "lint"
            toText DiagInfo `shouldBe` "info"
            toText DiagWarning `shouldBe` "warning"
            toText DiagError `shouldBe` "error"
            isMarkdownOnlyScope AnyFormat `shouldBe` False
            isMarkdownOnlyScope MarkdownOnly `shouldBe` True
            profileSupportsSaveHook (TransformCommand True) `shouldBe` True
            profileSupportsSaveHook (TransformCommand False) `shouldBe` False
            profileSupportsSaveHook InteractiveTransformCommand `shouldBe` False
            profileSupportsSaveHook DiagnosticCommand `shouldBe` False
            profilePromptsOnRun InteractiveTransformCommand `shouldBe` True
            profilePromptsOnRun (TransformCommand True) `shouldBe` False
            profileProducesDiagnostics DiagnosticCommand `shouldBe` True
            profileProducesDiagnostics InteractiveTransformCommand `shouldBe` False
            paramDefaultValueText selSpec.paramType `shouldBe` "a"
            paramDefaultValueText txtSpec.paramType `shouldBe` ""
            paramDefaultValueText intSpec.paramType `shouldBe` "120"
            paramDefaultValueText boolSpec.paramType `shouldBe` "true"
            parseBoolParam False "YES" `shouldBe` True
            parseBoolParam True "off" `shouldBe` False
            parseBoolParam True "unknown" `shouldBe` True
            parseIntParam (Just 10) (Just 100) 50 "200" `shouldBe` 100
            parseIntParam (Just 10) (Just 100) 50 "5" `shouldBe` 10
            parseIntParam (Just 10) (Just 100) 50 "abc" `shouldBe` 50
            hasMetadataPatchChanges emptyExtensionMetadataPatch `shouldBe` False
            hasMetadataPatchChanges patch `shouldBe` True
            runExtensionCommand v3Ext (CommandId "lint-prose") ctxWithMeta
                `shouldBe` Right ExtensionResult
                    { nextBody      = DocumentBody "見れる"
                    , summary       = Just (jaEnText "1 件検出しました。" "Found 1 issue.")
                    , nextSelection = Nothing
                    , metaPatch     = Just patch
                    , diagnostics   = [diag]
                    }

        it "round-trips all public v3 boundary types through JSON with toEncoding == toJSON parity" $ do
            let meta :: ExtensionMetadata
                meta = ExtensionMetadata
                    { extensionId    = ExtensionId "demo-ext"
                    , name           = jaEnText "デモ拡張" "Demo Extension"
                    , description    = jaEnText "境界テスト" "Boundary test"
                    , version        = defaultExtensionVersion
                    , category       = CategoryMarkdown
                    , defaultEnabled = False
                    }

                cmdInfo :: ExtensionCommandInfo
                cmdInfo = ExtensionCommandInfo
                    { commandId        = CommandId "demo-cmd"
                    , label            = jaEnText "実行" "Run"
                    , description      = jaEnText "デモコマンド" "Demo command"
                    , formatScope      = MarkdownOnly
                    , paramSpecs       =
                        [ mkSelectParam "opt" (jaEnText "選択肢" "Option") "x"
                            ( ExtensionParamOption "x" (jaEnText "X項目" "Item X")
                            :| [ExtensionParamOption "y" (jaEnText "Y項目" "Item Y")]
                            )
                        , mkIntParam "count" (jaEnText "回数" "Count") 3 (Just 1) (Just 10)
                        , mkBoolParam "flag" (jaEnText "フラグ" "Flag") False
                        , mkTextParam "note" (jaEnText "メモ" "Note") "abc" 128 (Just (jaEnText "入力" "Enter"))
                        ]
                    , executionProfile = InteractiveTransformCommand
                    }

                ctx :: ExtensionContext
                ctx = ExtensionContext
                    { body      = DocumentBody "# Title\nBody"
                    , format    = FormatMarkdown
                    , selection = Just (TextSelection 0 7)
                    , params    = Map.fromList [("count", "3")]
                    , docMeta   = Just (ExtensionDocumentMeta "Title" (Just "work/notes") ["tag1"])
                    , locale    = ResolvedLocaleEn
                    }

                patchClearFolder :: ExtensionMetadataPatch
                patchClearFolder = ExtensionMetadataPatch
                    { patchTitle  = KeepField
                    , patchFolder = SetField Nothing
                    , patchTags   = SetField ["alpha", "beta"]
                    }

                res :: ExtensionResult
                res = ExtensionResult
                    { nextBody      = DocumentBody "# Updated\nBody"
                    , summary       = Just (jaEnText "更新しました" "Updated")
                    , nextSelection = Just (TextSelection 2 9)
                    , metaPatch     = Just patchClearFolder
                    , diagnostics   =
                        [ ExtensionDiagnostic
                            { ruleId   = "sample-rule"
                            , severity = DiagInfo
                            , range    = DiagnosticRange 0 5 1 1
                            , message  = jaEnText "情報" "Info"
                            , quickFix = Just (DiagnosticQuickFix (jaEnText "修正" "Fix") "fixed")
                            }
                        ]
                    }

            assertJsonRoundTrip (jaEnText "日本語" "English")
            assertJsonRoundTrip meta
            assertJsonRoundTrip cmdInfo
            assertJsonRoundTrip (TransformCommand True)
            assertJsonRoundTrip (TransformCommand False)
            assertJsonRoundTrip InteractiveTransformCommand
            assertJsonRoundTrip DiagnosticCommand
            assertJsonRoundTrip ctx
            assertJsonRoundTrip emptyExtensionMetadataPatch
            assertJsonRoundTrip patchClearFolder
            assertJsonRoundTrip (ExtensionMetadataPatch (SetField "T") (SetField (Just "f/a")) KeepField)
            assertJsonRoundTrip res
            assertJsonRoundTrip (ExtensionCommandNotFound (ExtensionId "demo-ext") (CommandId "missing"))
            assertJsonRoundTrip (ExtensionUnsupportedFormat FormatMarkdown FormatPlainText)
            assertJsonRoundTrip (ExtensionExecutionError ExtErrInvalidInput (jaEnText "入力不正" "Invalid input"))
            assertJsonRoundTrip (ExtensionExecutionError ExtErrCommandNotFound (jaEnText "未発見" "Not found"))
            assertJsonRoundTrip (ExtensionExecutionError ExtErrUnsupportedFormat (jaEnText "非対応" "Unsupported"))

            -- PatchField 3-state distinction: omitted key => KeepField, null => SetField Nothing, string => SetField (Just v)
            eitherDecode "{\"folder\":null}" `shouldBe` Right ExtensionMetadataPatch
                { patchTitle  = KeepField
                , patchFolder = SetField Nothing
                , patchTags   = KeepField
                }
            eitherDecode "{}" `shouldBe` Right emptyExtensionMetadataPatch
            -- LocalizedText string shorthand decodes to plainLocalizedText
            eitherDecode "\"plain label\"" `shouldBe` Right (plainLocalizedText "plain label")
            -- Strict non-nullable defaulted fields reject explicit null (.:!)
            let isDecodeErr :: Either String a -> Bool
                isDecodeErr (Left _)  = True
                isDecodeErr (Right _) = False
            isDecodeErr (eitherDecode "{\"default\":\"a\",\"translations\":null}" :: Either String LocalizedText) `shouldBe` True
            isDecodeErr (eitherDecode "{\"kind\":\"text\",\"default_value\":\"\",\"max_length\":null}" :: Either String ExtensionParamType) `shouldBe` True
            isDecodeErr (eitherDecode "{\"body\":\"x\",\"format\":\"markdown\",\"params\":null}" :: Either String ExtensionContext) `shouldBe` True
            isDecodeErr (eitherDecode "{\"body\":\"x\",\"format\":\"markdown\",\"locale\":null}" :: Either String ExtensionContext) `shouldBe` True
            isDecodeErr (eitherDecode "{\"next_body\":\"x\",\"diagnostics\":null}" :: Either String ExtensionResult) `shouldBe` True
            isDecodeErr (eitherDecode "{\"kind\":\"transform\",\"supports_save_hook\":null}" :: Either String CommandExecutionProfile) `shouldBe` True
            isDecodeErr (eitherDecode "{\"command_id\":\"c\",\"label\":\"L\",\"description\":\"D\",\"format_scope\":null}" :: Either String ExtensionCommandInfo) `shouldBe` True
            isDecodeErr (eitherDecode "{\"command_id\":\"c\",\"label\":\"L\",\"description\":\"D\",\"param_specs\":null}" :: Either String ExtensionCommandInfo) `shouldBe` True
            isDecodeErr (eitherDecode "{\"command_id\":\"c\",\"label\":\"L\",\"description\":\"D\",\"execution_profile\":null}" :: Either String ExtensionCommandInfo) `shouldBe` True
            -- Invalid ParamSelect / ParamInt / ParamText / ExtensionParamSpec / ExtensionCommandInfo rejected during JSON decode
            (eitherDecode "{\"kind\":\"select\",\"options\":[],\"default_value\":\"a\"}" :: Either String ExtensionParamType)
                `shouldBe` Left "Error in $: ParamSelect requires at least one option"
            (eitherDecode "{\"kind\":\"select\",\"options\":[{\"value\":\"a\",\"label\":\"A\"}],\"default_value\":\"z\"}" :: Either String ExtensionParamType)
                `shouldBe` Left "Error in $: Default value 'z' is not among select options"
            isDecodeErr (eitherDecode "{\"kind\":\"int\",\"min\":10,\"max\":5,\"default_value\":7}" :: Either String ExtensionParamType) `shouldBe` True
            isDecodeErr (eitherDecode "{\"kind\":\"int\",\"min\":10,\"max\":20,\"default_value\":5}" :: Either String ExtensionParamType) `shouldBe` True
            isDecodeErr (eitherDecode "{\"kind\":\"text\",\"default_value\":\"\",\"max_length\":0}" :: Either String ExtensionParamType) `shouldBe` True
            isDecodeErr (eitherDecode "{\"kind\":\"text\",\"default_value\":\"abcd\",\"max_length\":3}" :: Either String ExtensionParamType) `shouldBe` True
            isDecodeErr (eitherDecode "{\"kind\":\"text\",\"default_value\":\"a\\u0000b\",\"max_length\":10}" :: Either String ExtensionParamType) `shouldBe` True
            isDecodeErr (eitherDecode "{\"param_key\":\"bad key\",\"label\":\"L\",\"param_type\":{\"kind\":\"bool\",\"default_value\":true}}" :: Either String ExtensionParamSpec) `shouldBe` True
            isDecodeErr (eitherDecode "{\"command_id\":\"ask\",\"label\":\"Ask\",\"description\":\"D\",\"execution_profile\":{\"kind\":\"interactive_transform\"}}" :: Either String ExtensionCommandInfo) `shouldBe` True
            isDecodeErr (eitherDecode "{\"command_id\":\"dup\",\"label\":\"Dup\",\"description\":\"D\",\"param_specs\":[{\"param_key\":\"k\",\"label\":\"L1\",\"param_type\":{\"kind\":\"bool\",\"default_value\":true}},{\"param_key\":\"k\",\"label\":\"L2\",\"param_type\":{\"kind\":\"bool\",\"default_value\":false}}]}" :: Either String ExtensionCommandInfo) `shouldBe` True

        it "validates registry IDs, command profiles, param keys, and param specs completely" $ do
            let extA :: Extension
                extA = mkSimpleExtension (mkMeta "ext-a") (CommandId "cmd-1") AnyFormat id

                extB :: Extension
                extB = mkSimpleExtension (mkMeta "ext-b") (CommandId "cmd-1") AnyFormat id

                extInvalidId :: Extension
                extInvalidId = mkSimpleExtension (mkMeta "bad/id") (CommandId "cmd-1") AnyFormat id

                extUntrimmedId :: Extension
                extUntrimmedId = mkSimpleExtension (mkMeta " ext-a ") (CommandId "cmd-1") AnyFormat id

                extBadCmdId :: Extension
                extBadCmdId = mkSimpleExtension (mkMeta "ext-cmd") (CommandId "") AnyFormat id

                extDupCmd :: Extension
                extDupCmd = Extension
                    { metadata = mkMeta "ext-dup-cmd"
                    , commands =
                        defaultExtensionCommand (CommandId "dup") "Dup1" "d1" AnyFormat [] (Right . defaultExtensionResult . (.body))
                        :| [ defaultExtensionCommand (CommandId "dup") "Dup2" "d2" AnyFormat [] (Right . defaultExtensionResult . (.body)) ]
                    }

                extBadInteractive :: Extension
                extBadInteractive = Extension
                    { metadata = mkMeta "ext-interactive"
                    , commands =
                        withExecutionProfile InteractiveTransformCommand
                            (defaultExtensionCommand (CommandId "ask") "Ask" "d" AnyFormat [] (Right . defaultExtensionResult . (.body)))
                        :| []
                    }

                extDupParamKey :: Extension
                extDupParamKey = Extension
                    { metadata = mkMeta "ext-dup-param"
                    , commands =
                        defaultExtensionCommand
                            (CommandId "run")
                            "Run"
                            "d"
                            AnyFormat
                            [ mkBoolParam "flag" "F1" True
                            , mkBoolParam "flag" "F2" False
                            ]
                            (Right . defaultExtensionResult . (.body))
                        :| []
                    }

                extBadParamKey :: Extension
                extBadParamKey = Extension
                    { metadata = mkMeta "ext-bad-param-key"
                    , commands =
                        defaultExtensionCommand
                            (CommandId "run")
                            "Run"
                            "d"
                            AnyFormat
                            [ mkBoolParam "bad key" "F1" True ]
                            (Right . defaultExtensionResult . (.body))
                        :| []
                    }

                extBadSelectDefault :: Extension
                extBadSelectDefault = Extension
                    { metadata = mkMeta "ext-bad-select"
                    , commands =
                        defaultExtensionCommand
                            (CommandId "run")
                            "Run"
                            "d"
                            AnyFormat
                            [ mkSelectParam "mode" "Mode" "missing" (ExtensionParamOption "a" "A" :| []) ]
                            (Right . defaultExtensionResult . (.body))
                        :| []
                    }

                extBadIntRange :: Extension
                extBadIntRange = Extension
                    { metadata = mkMeta "ext-bad-int"
                    , commands =
                        defaultExtensionCommand
                            (CommandId "run")
                            "Run"
                            "d"
                            AnyFormat
                            [ mkIntParam "n" "N" 5 (Just 10) (Just 20) ]
                            (Right . defaultExtensionResult . (.body))
                        :| []
                    }

                extBadTextLen :: Extension
                extBadTextLen = Extension
                    { metadata = mkMeta "ext-bad-text"
                    , commands =
                        defaultExtensionCommand
                            (CommandId "run")
                            "Run"
                            "d"
                            AnyFormat
                            [ mkTextParam "p" "P" "too-long" 3 Nothing ]
                            (Right . defaultExtensionResult . (.body))
                        :| []
                    }

                extBadTextNul :: Extension
                extBadTextNul = Extension
                    { metadata = mkMeta "ext-bad-text-nul"
                    , commands =
                        defaultExtensionCommand
                            (CommandId "run")
                            "Run"
                            "d"
                            AnyFormat
                            [ mkTextParam "p" "P" "a\0b" 10 Nothing ]
                            (Right . defaultExtensionResult . (.body))
                        :| []
                    }

                extLongSelectOpt :: Extension
                extLongSelectOpt = Extension
                    { metadata = mkMeta "ext-long-select-opt"
                    , commands =
                        defaultExtensionCommand
                            (CommandId "run")
                            "Run"
                            "d"
                            AnyFormat
                            [ mkSelectParam "m" "M" (Txt.replicate (maxExtensionParamValueLength + 1) "a")
                                (ExtensionParamOption (Txt.replicate (maxExtensionParamValueLength + 1) "a") "A" :| [])
                            ]
                            (Right . defaultExtensionResult . (.body))
                        :| []
                    }

                extTooManyParams :: Extension
                extTooManyParams = Extension
                    { metadata = mkMeta "ext-too-many"
                    , commands =
                        defaultExtensionCommand
                            (CommandId "run")
                            "Run"
                            "d"
                            AnyFormat
                            [ mkBoolParam ("k" <> Txt.pack (show i)) "K" False
                            | i <- [1 .. maxExtensionParamsPerCommand + 1]
                            ]
                            (Right . defaultExtensionResult . (.body))
                        :| []
                    }

            fmap (map (\ e -> e.metadata.extensionId)) (validateExtensionRegistry [extA, extB])
                `shouldBe` Right [ExtensionId "ext-a", ExtensionId "ext-b"]
            fmap length (validateExtensionRegistry [extA, extA])
                `shouldBe` Left (DuplicateExtensionId (ExtensionId "ext-a"))
            case validateExtensionRegistry [extInvalidId] of
                Left (InvalidExtensionId (ExtensionId "bad/id") _) -> pure ()
                other -> fail ("Expected InvalidExtensionId, got: " <> show (fmap length other))
            case validateExtensionRegistry [extUntrimmedId] of
                Left (InvalidExtensionId (ExtensionId " ext-a ") _) -> pure ()
                other -> fail ("Expected InvalidExtensionId for untrimmed ID, got: " <> show (fmap length other))
            case validateExtensionRegistry [extBadCmdId] of
                Left (InvalidCommandId (ExtensionId "ext-cmd") (CommandId "") _) -> pure ()
                other -> fail ("Expected InvalidCommandId, got: " <> show (fmap length other))
            fmap length (validateExtensionRegistry [extDupCmd])
                `shouldBe` Left (DuplicateCommandId (ExtensionId "ext-dup-cmd") (CommandId "dup"))
            case validateExtensionRegistry [extBadInteractive] of
                Left (InvalidCommandProfile (ExtensionId "ext-interactive") (CommandId "ask") _) -> pure ()
                other -> fail ("Expected InvalidCommandProfile, got: " <> show (fmap length other))
            fmap length (validateExtensionRegistry [extDupParamKey])
                `shouldBe` Left (DuplicateParamKey (ExtensionId "ext-dup-param") (CommandId "run") "flag")
            case validateExtensionRegistry [extBadParamKey] of
                Left (InvalidParamKey (ExtensionId "ext-bad-param-key") (CommandId "run") "bad key" _) -> pure ()
                other -> fail ("Expected InvalidParamKey, got: " <> show (fmap length other))
            case validateExtensionRegistry [extBadSelectDefault] of
                Left (InvalidParamSpec (ExtensionId "ext-bad-select") (CommandId "run") "mode" _) -> pure ()
                other -> fail ("Expected InvalidParamSpec for select default, got: " <> show (fmap length other))
            case validateExtensionRegistry [extBadIntRange] of
                Left (InvalidParamSpec (ExtensionId "ext-bad-int") (CommandId "run") "n" _) -> pure ()
                other -> fail ("Expected InvalidParamSpec for int range, got: " <> show (fmap length other))
            case validateExtensionRegistry [extBadTextLen] of
                Left (InvalidParamSpec (ExtensionId "ext-bad-text") (CommandId "run") "p" _) -> pure ()
                other -> fail ("Expected InvalidParamSpec for text maxLength, got: " <> show (fmap length other))
            case validateExtensionRegistry [extBadTextNul] of
                Left (InvalidParamSpec (ExtensionId "ext-bad-text-nul") (CommandId "run") "p" _) -> pure ()
                other -> fail ("Expected InvalidParamSpec for text NUL char, got: " <> show (fmap length other))
            case validateExtensionRegistry [extLongSelectOpt] of
                Left (InvalidParamSpec (ExtensionId "ext-long-select-opt") (CommandId "run") "m" _) -> pure ()
                other -> fail ("Expected InvalidParamSpec for oversized select option, got: " <> show (fmap length other))
            fmap length (validateExtensionRegistry [extTooManyParams])
                `shouldBe` Left (TooManyCommandParams (ExtensionId "ext-too-many") (CommandId "run") (maxExtensionParamsPerCommand + 1) maxExtensionParamsPerCommand)
            defaultParamTextMaxLength `shouldBe` 1024

mkMeta :: ExtensionId -> ExtensionMetadata
mkMeta extId = ExtensionMetadata
    { extensionId    = extId
    , name           = plainLocalizedText (toText extId)
    , description    = "test extension"
    , version        = defaultExtensionVersion
    , category       = CategoryFormatting
    , defaultEnabled = True
    }
