{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module Main
    ( main
    ) where

import           TamaTsuzura.Common.Document (DocumentBody(..), DocumentFormat(..))
import           TamaTsuzura.Common.Text     (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId(..)
    , CommandName(..)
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
    , ExtensionId(..)
    , ExtensionMetadata(..)
    , ExtensionMetadataPatch(..)
    , ExtensionName(..)
    , ExtensionParamKind(..)
    , ExtensionParamOption(..)
    , ExtensionParamSpec(..)
    , ExtensionRegistryError(..)
    , ExtensionResult(..)
    , TextSelection(..)
    , defaultExtensionCommand
    , defaultExtensionContext
    , defaultExtensionResult
    , defaultExtensionVersion
    , emptyExtensionMetadataPatch
    , findExtensionCommand
    , hasMetadataPatchChanges
    , mkBoolParam
    , mkIntParam
    , mkSelectParam
    , mkSimpleExtension
    , mkTextParam
    , parseBoolParam
    , parseIntParam
    , runExtensionCommand
    , selectionRange
    , toExtensionCommandInfo
    , validateExtensionRegistry
    )
import           Test.Hspec                  (Spec, describe, hspec, it, shouldBe)

main :: IO ()
main = hspec spec

spec :: Spec
spec = do
    describe "ExtensionApi contract" $ do
        it "applies a pure buffer transform via mkSimpleExtension and runExtensionCommand" $ do
            let meta :: ExtensionMetadata
                meta = ExtensionMetadata
                    { extensionId    = ExtensionId "identity"
                    , name           = ExtensionName "Identity"
                    , description    = "No-op extension for contract check"
                    , version        = defaultExtensionVersion
                    , category       = CategoryFormatting
                    , defaultEnabled = True
                    }
                ext :: Extension
                ext = mkSimpleExtension meta (CommandId "run") False id

                ctx :: ExtensionContext
                ctx = defaultExtensionContext (DocumentBody "hello") FormatMarkdown
            toText ext.metadata `shouldBe` "identity: Identity"
            ext.transformBuffer (DocumentBody "hello") `shouldBe` DocumentBody "hello"
            selectionRange (TextSelection 5 2) `shouldBe` (2, 5)
            runExtensionCommand ext (CommandId "run") ctx
                `shouldBe` Right (defaultExtensionResult (DocumentBody "hello"))

        it "enforces markdownOnly format guard and reports missing command IDs" $ do
            let meta :: ExtensionMetadata
                meta = ExtensionMetadata
                    { extensionId    = ExtensionId "md-only"
                    , name           = ExtensionName "MD Only"
                    , description    = "Markdown-only test"
                    , version        = defaultExtensionVersion
                    , category       = CategoryMarkdown
                    , defaultEnabled = True
                    }
                ext :: Extension
                ext = mkSimpleExtension meta (CommandId "fmt") True id

                plainCtx :: ExtensionContext
                plainCtx = defaultExtensionContext (DocumentBody "plain") FormatPlainText

                mdCtx :: ExtensionContext
                mdCtx = defaultExtensionContext (DocumentBody "# ok") FormatMarkdown

                failingExt :: Extension
                failingExt = Extension
                    { metadata = mkMeta "fail-ext"
                    , commands =
                        [ defaultExtensionCommand
                            (CommandId "boom")
                            (CommandName "Boom")
                            "Always fails"
                            False
                            []
                            (\ _ -> Left (ExtensionCommandFailed "failed reason"))
                        ]
                    , transformBuffer = id
                    }
            runExtensionCommand ext (CommandId "fmt") plainCtx
                `shouldBe` Left (ExtensionUnsupportedFormat FormatMarkdown FormatPlainText)
            runExtensionCommand ext (CommandId "fmt") mdCtx
                `shouldBe` Right (defaultExtensionResult (DocumentBody "# ok"))
            runExtensionCommand ext (CommandId "missing") plainCtx
                `shouldBe` Left (ExtensionCommandNotFound (ExtensionId "md-only") (CommandId "missing"))
            runExtensionCommand failingExt (CommandId "boom") plainCtx
                `shouldBe` Left (ExtensionCommandFailed "failed reason")
            fmap toExtensionCommandInfo (findExtensionCommand ext (CommandId "fmt"))
                `shouldBe` Just ExtensionCommandInfo
                    { commandId           = CommandId "fmt"
                    , label               = CommandName "MD Only"
                    , description         = "Markdown-only test"
                    , markdownOnly        = True
                    , paramSpecs          = []
                    , supportsSaveHook    = False
                    , promptOnRun         = False
                    , producesDiagnostics = False
                    }
            fmap toExtensionCommandInfo (findExtensionCommand ext (CommandId "missing"))
                `shouldBe` Nothing

        it "supports v2 typed params, metadata patches, diagnostics, and command capability flags" $ do
            let selSpec :: ExtensionParamSpec
                selSpec = mkSelectParam "mode" "Mode" "a" [ExtensionParamOption "a" "A"]

                txtSpec :: ExtensionParamSpec
                txtSpec = mkTextParam "prefix" "Prefix" "" (Just "> ")

                intSpec :: ExtensionParamSpec
                intSpec = mkIntParam "limit" "Limit" 120 (Just 40) (Just 500)

                boolSpec :: ExtensionParamSpec
                boolSpec = mkBoolParam "strict" "Strict" True

                diag :: ExtensionDiagnostic
                diag = ExtensionDiagnostic
                    { ruleId   = "ranuki-kotoba"
                    , severity = DiagWarning
                    , range    = DiagnosticRange 0 3 1 1
                    , message  = "ら抜き言葉の可能性があります"
                    , quickFix = Just DiagnosticQuickFix
                        { fixTitle    = "「見られる」へ修正"
                        , replacement = "見られる"
                        }
                    }

                patch :: ExtensionMetadataPatch
                patch = emptyExtensionMetadataPatch
                    { patchTitle = Just "同期後タイトル"
                    }

                v2Cmd :: ExtensionCommand
                v2Cmd = ExtensionCommand
                    { commandId           = CommandId "lint-and-sync"
                    , label               = CommandName "Lint & Sync"
                    , description         = "v2 test command"
                    , markdownOnly        = False
                    , paramSpecs          = [selSpec, txtSpec, intSpec, boolSpec]
                    , supportsSaveHook    = True
                    , promptOnRun         = True
                    , producesDiagnostics = True
                    , runCommand          = \ ctx -> Right (defaultExtensionResult ctx.body)
                        { metaPatch   = Just patch
                        , diagnostics = [diag]
                        }
                    }

                v2Ext :: Extension
                v2Ext = Extension
                    { metadata        = (mkMeta "v2-ext") { category = CategoryLint }
                    , commands        = [v2Cmd]
                    , transformBuffer = id
                    }

                ctxWithMeta :: ExtensionContext
                ctxWithMeta = (defaultExtensionContext (DocumentBody "見れる") FormatPlainText)
                    { docMeta = Just ExtensionDocumentMeta
                        { title  = "元タイトル"
                        , folder = Just "novel/ch1"
                        , tags   = ["draft"]
                        }
                    }
            toText CategoryLint `shouldBe` "lint"
            toText DiagInfo `shouldBe` "info"
            toText DiagWarning `shouldBe` "warning"
            toText DiagError `shouldBe` "error"
            selSpec.paramKind `shouldBe` ParamKindSelect
            txtSpec.paramKind `shouldBe` ParamKindText (Just "> ")
            intSpec.paramKind `shouldBe` ParamKindInt (Just 40) (Just 500)
            boolSpec.paramKind `shouldBe` ParamKindBool
            parseBoolParam False "true" `shouldBe` True
            parseBoolParam True "false" `shouldBe` False
            parseBoolParam True "unknown" `shouldBe` True
            parseIntParam (Just 40) (Just 500) 120 "999" `shouldBe` 500
            parseIntParam (Just 40) (Just 500) 120 "10" `shouldBe` 40
            parseIntParam (Just 40) (Just 500) 120 "abc" `shouldBe` 120
            hasMetadataPatchChanges emptyExtensionMetadataPatch `shouldBe` False
            hasMetadataPatchChanges patch `shouldBe` True
            let info :: ExtensionCommandInfo
                info = toExtensionCommandInfo v2Cmd
            info.supportsSaveHook `shouldBe` True
            info.promptOnRun `shouldBe` True
            info.producesDiagnostics `shouldBe` True
            runExtensionCommand v2Ext (CommandId "lint-and-sync") ctxWithMeta
                `shouldBe` Right (defaultExtensionResult (DocumentBody "見れる"))
                    { metaPatch   = Just patch
                    , diagnostics = [diag]
                    }

    describe "validateExtensionRegistry" $ do
        it "accepts empty list and distinct extensions with non-empty distinct commands" $ do
            let extA :: Extension
                extA = mkSimpleExtension (mkMeta "ext-a") (CommandId "cmd-1") False id

                extB :: Extension
                extB = mkSimpleExtension (mkMeta "ext-b") (CommandId "cmd-1") False id
            fmap length (validateExtensionRegistry []) `shouldBe` Right 0
            fmap length (validateExtensionRegistry [extA, extB]) `shouldBe` Right 2

        it "rejects duplicate extension IDs, empty command lists, and duplicate command IDs" $ do
            let extA :: Extension
                extA = mkSimpleExtension (mkMeta "ext-a") (CommandId "cmd-1") False id

                extEmpty :: Extension
                extEmpty = Extension
                    { metadata        = mkMeta "ext-empty"
                    , commands        = []
                    , transformBuffer = id
                    }

                dupCmd :: ExtensionCommand
                dupCmd = defaultExtensionCommand
                    (CommandId "dup")
                    (CommandName "Dup")
                    "dup"
                    False
                    []
                    (\ ctx -> Right (defaultExtensionResult ctx.body))

                extDupCmd :: Extension
                extDupCmd = Extension
                    { metadata        = mkMeta "ext-dup-cmd"
                    , commands        = [dupCmd, dupCmd]
                    , transformBuffer = id
                    }
            fmap length (validateExtensionRegistry [extA, extA])
                `shouldBe` Left (DuplicateExtensionId (ExtensionId "ext-a"))
            fmap length (validateExtensionRegistry [extEmpty])
                `shouldBe` Left (EmptyExtensionCommands (ExtensionId "ext-empty"))
            fmap length (validateExtensionRegistry [extDupCmd])
                `shouldBe` Left (DuplicateCommandId (ExtensionId "ext-dup-cmd") (CommandId "dup"))
  where
    mkMeta :: ExtensionId -> ExtensionMetadata
    mkMeta extId = ExtensionMetadata
        { extensionId    = extId
        , name           = ExtensionName (toText extId)
        , description    = "test"
        , version        = defaultExtensionVersion
        , category       = CategoryTextTransform
        , defaultEnabled = True
        }
