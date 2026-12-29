{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | Markdown パーサ・サニタイザ・View 描画・縦書き・ルビ・タスク一覧・ウィキリンクテスト。
module MarkdownViewSpec
    ( spec
    ) where

import           Control.Monad                        (forM_)
import qualified Data.Aeson                           as Aeson
import qualified Data.Aeson.Key                       as AesonKey
import qualified Data.Aeson.KeyMap                    as AesonKeyMap
import qualified Data.ByteString.Lazy                 as LazyBS
import qualified Data.Char                            as Char
import           Data.IORef                           (modifyIORef', newIORef, readIORef, writeIORef)
import qualified Data.Map.Strict                      as Map
import           Data.Maybe                           (isJust, isNothing)
import qualified Data.Set                             as Set
import           Data.Text                            (Text)
import qualified Data.Text                            as Txt
import qualified Data.Text.Encoding                   as TxtEnc
import           Miso.Html.Render                     (toHtmlWith)
import           Miso.String                          (fromMisoString)
import qualified Miso.Types                           as MisoTypes
import           TamaTsuzura.Client.Api
    ( ApiClientError(..)
    , HttpMethod(..)
    , HttpRequest(..)
    , buildGetDocumentBacklinksRequest
    , defaultApiBaseUrl
    , mkHttpResponse
    )
import           TamaTsuzura.Client.App
    ( AccountSettingsState(..)
    , BacklinksState(..)
    , BulkOrganizeState(..)
    , BulkPanelMode(..)
    , ClientAction(..)
    , ClientEnv(..)
    , ClientState(..)
    , ConflictMergeState(..)
    , EditorDraft(..)
    , EditorViewMode(..)
    , FilterState(..)
    , InspectorTab(..)
    , MergeCompareBaseline(..)
    , MergePreviewBaseline(..)
    , MergeSession(..)
    , MergeViewTab(..)
    , MobilePane(..)
    , PendingNavigation(..)
    , RevisionHistoryState(..)
    , SearchPanelState(..)
    , SettingsTab(..)
    , StatusNotice(..)
    , VersionInfoModalState(..)
    , availableSettingsTabs
    , emptyAccountSettingsState
    , emptyBulkOrganizeState
    , applyDocumentCreated
    , applyDocumentLoaded
    , applyDocumentSoftDeleted
    , applyDocumentsResult
    , applyMoreDocumentsResult
    , applyEditorEvent
    , applyHealthResult
    , buildPaletteCommands
    , buildDocLinkCandidatesForState
    , resolveWikiLinkTitleInState
    , currentUserProfile
    , defaultFilterState
    , statusNoticeMessage
    , draftFromDocument
    , editorDraftFromStored
    , emptyAuthFormState
    , emptyRevisionHistoryState
    , emptySearchPanelState
    , initialClientState
    , isCurrentDocumentDirty
    , isExtQuickBarExpanded
    , isMobileBottomToolbarActive
    , isNarrowCompactActive
    , applyPendingSavesToBulkDocs
    , defaultDiffLineLimit
    , defaultPreviewRenderLimit
    , defaultRevBodyDisplayLimit
    , resetWorkspaceForOfflineCached
    , resetWorkspaceForUnauthenticated
    , toStoredDraft
    , PreviewCacheState(..)
    , BridgeSyncState(..)
    , BulkExportState(..)
    , BulkTrashState(..)
    , ActiveBatchJob(..)
    , BulkExportOnlineJob(..)
    , BulkExportOnlineStage(..)
    , BulkTrashJobState(..)
    , BulkStreamTag
    , JsHandle
    , mkJsHandle
    , mkReqSeq
    , mkSessionSeq
    , WritingStatsState(..)
    , PrefsSyncState(..)
    , ExtensionRuntimeState(..)
    , ExportModalAction(..)
    , BackupZipAction(..)
    , BackupZipModalState(..)
    , BackupPlanCache(..)
    , DiffRenderCache(..)
    , DiffRenderSlot(..)
    , DocTimestampsCache(..)
    , ExportModalCache(..)
    , PaletteCandidatesCache(..)
    , AsyncData(..)
    , BacklinksData(..)
    , PublicSharePhase(..)
    , PublicShareRenderCache(..)
    , PublicShareViewState(..)
    , asyncReadyMaybe
    , QuickPaletteState(..)
    , RevisionDiffAction(..)
    , DraftCenterMergeAction(..)
    , ShareAction(..)
    , ViewCacheState(..)
    , initialPublicShareViewState
    , mayAffectDocTimestamps
    , sameSelectedDocumentLightweight
    , syncBackupPlanCache
    , syncDiffRenderCache
    , syncDocTimestampsCache
    , syncMergePreviewCache
    , syncPublicShareCache
    , DisplayAction(..)
    , DocumentsAction(..)
    , EditorAction(..)
    , ExtensionAction(..)
    , LifecycleAction(..)
    , PaletteAction(..)
    , PrefsSyncAction(..)
    )
import           TamaTsuzura.Client.BackupZip
    ( BackupDocumentEntry(..)
    , BackupRestoreConflictPolicy(..)
    , ParsedBackupBundle(..)
    )
import           TamaTsuzura.Client.CodeHighlight
    ( CodeTokenKind(..)
    , HighlightLanguage(..)
    , codeTokenClassName
    , maxHighlightBytes
    , parseHighlightLanguage
    , tokenizeCodeBlock
    )
import           TamaTsuzura.Client.DraftStorage      (DraftStorage(..), DraftSyncState(..), StoredDraft(..), encodeStoredDraftMetaJson)
import           TamaTsuzura.Client.EditorBridge
    ( DocLinkCandidate(..)
    , EditorCommand(..)
    , EditorEvent(..)
    , EditorSearchParams(..)
    , EditorSearchStatus(..)
    , EditorStats(..)
    , EditorSyncPayload(..)
    , LocalCursorContinuity(..)
    , PendingEditorBody(..)
    , TableEditOp(..)
    , WritingStats(..)
    , computeOutlineSectionCharCounts
    , computeTextStats
    , computeTextStatsWithSelection
    , computeWritingStatsWithOptions
    , emptyEditorStats
    , emptyLocalCursorContinuity
    , encodeEditorCommandJson
    , extractNetProseText
    , extractUtf16RangeText
    )
import           TamaTsuzura.Client.ExtensionRegistry (bundledExtensions)
import           TamaTsuzura.Client.FileTransfer
    ( ExportBoutenOption(..)
    , ExportConversionOptions(..)
    , ExportSiteWarningKind(..)
    , ExportSpec(..)
    , ExportTarget(..)
    , FileImportError(..)
    , FilePickResult(..)
    , FileTransferClient(..)
    , ImportedFile(..)
    , buildBulkExportSpec
    , buildConvertedExportSpec
    , buildConvertedRichHtmlPayload
    , collectExportSiteWarnings
    , decodeBulkBeginJson
    , decodeFilePickResultJson
    , defaultExportConversionOptions
    )
import           TamaTsuzura.Client.FolderTree        (FolderSelection(..))
import           TamaTsuzura.Client.I18n
    ( EditorToolsUiMessages(..)
    , UiMessages(..)
    , formatApiClientError
    , formatDocumentFormat
    , formatValidationError
    , jaMessages
    )
import           TamaTsuzura.Client.I18n.En           (enMessages)
import           TamaTsuzura.Client.OfflineSync
    ( CachedDocument(..)
    , CachedDocumentSummary(..)
    , DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , DocumentCursorPosition(..)
    , SyncedDisplaySettings(..)
    , defaultDeviceLayoutPrefs
    , defaultSyncedDisplayPrefs
    , EditorFontSize(..)
    , ExtQuickBarMode(..)
    , LayoutDensity(..)
    , MobileToolbarPosition(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , PreviewWritingDirection(..)
    , ThemeMode(..)
    , UiLocale(..)
    , UserExtensionPrefs(..)
    , computeOfflineBacklinks
    , decodeDisplaySettingsJson
    , decodeUserExtensionPrefsJson
    , defaultDisplaySettings
    , defaultDisplaySettingsFallbackJson
    , defaultUserExtensionPrefs
    , encodeDisplaySettingsJson
    , encodeUserExtensionPrefsJson
    , filterCachedDocumentsByFilter
    , filterCachedSummariesByFilter
    , noopOfflineStore
    , toCachedDocumentSummary
    )
import           TamaTsuzura.Client.Macro             (MacroMarkdownAction(..), MacroStep(..), defaultMacroStore, summarizeMacroStep)
import           TamaTsuzura.Client.Markdown
    ( CodeBlockCopyConfig(..)
    , HtmlBoutenStyle(..)
    , HtmlWritingDirection(..)
    , ListItem(..)
    , LocatedMarkdownBlock(..)
    , MarkdownBlock(..)
    , MarkdownInline(..)
    , MarkdownPreviewOptions(..)
    , OutlineHeading(..)
    , PreviewSearchResult(..)
    , PreviewSearchSpec(..)
    , TableAlign(..)
    , TaskToggleConfig(..)
    , defaultMarkdownPreviewOptions
    , evaluatePreviewSearch
    , extractOutlineHeadingsFast
    , inlinesPlainText
    , mkSafeUrl
    , normalizeAnchorHref
    , parseInlines
    , parseMarkdown
    , parseMarkdownLocated
    , parsePlainTextLocated
    , pretokenizeCodeBlocks
    , renderLocatedMarkdownBlocksWithFullOptions
    , renderBlocksAsNovelPlainText
    , renderPlainTextAsHtmlDocumentWithLayout
    , renderStandaloneHtmlDocumentWithOptions
    , splitTateChuYoko
    , toggleTaskListAtLine
    )
import           TamaTsuzura.Client.QuickPalette      (AppCommandId(..), PaletteCommandKey(..), QuickCommandCandidate(..))
import           TamaTsuzura.Client.Shortcuts
    ( KeyChord(..)
    , KeyToken(..)
    , ShortcutId(..)
    , ShortcutPlatform(..)
    , ShortcutTarget(..)
    , defaultKeyChords
    , findConflictingTargets
    , shortcutIdFromKey
    , shortcutIdToKey
    , shortcutPrimaryKey
    , validateKeyChord
    )
import           TamaTsuzura.Client.View
    ( displayTitle
    , formatLocalTimestamp
    , formatSearchMatchCounter
    , formatUtcTimestamp
    , viewClient
    )
import           TamaTsuzura.Common.Api
    ( ApiErrorCode(..)
    , mkApiError
    , BatchFetchDocumentsResponse(..)
    , DocumentBatchResponse(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderFilter(..)
    , healthOk
    , mkDocumentListResponse
    , mkListCursor
    )
import           TamaTsuzura.Common.Auth              (AuthSessionResponse(..), UserId, UserProfile(..))
import           TamaTsuzura.Common.DocLink
    ( BacklinkItem(..)
    , BacklinksResponse(..)
    , maxBacklinksPerQuery
    , mkBacklinksResponse
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , emptyDocumentTitle
    , emptyTagSet
    , initialRevisionNumber
    , mkDocumentId
    , mkDocumentTitle
    , mkFolderPath
    , mkTag
    , mkTagSet
    , toDocumentSummary
    , withDocumentSummary
    )
import           TamaTsuzura.Common.Merge             (ConflictBlock(..), ConflictChoice(..), MergeOutcome(..), MergeRegion(..))
import           TamaTsuzura.Common.Quantity
    ( clampNonNegativeInt
    , nextConflictIndex
    , nonNegativeIntValue
    , zeroConflictIndex
    , zeroNonNegativeInt
    )
import           TamaTsuzura.Common.Revision          (RevisionSummary(..), mkContentHash, mkRevisionId, mkRevisionNumber)
import           TamaTsuzura.Common.Share             (PublicSharedDocument(..), mkShareToken)
import           TamaTsuzura.Common.Ruby              (BoutenConvertMode(..), RubyStyle(..))
import           TamaTsuzura.Common.Text              (ToText(..), stripInlineMarkdownForSlug)
import           TamaTsuzura.Common.Validation        (DocumentValidationError(..), ValidationError(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId(..)
    , DiagnosticRange(..)
    , DiagnosticSeverity(..)
    , ExtensionDiagnostic(..)
    , ExtensionId(..)
    )
import           Test.Hspec
    ( Spec
    , describe
    , expectationFailure
    , it
    , shouldBe
    , shouldContain
    , shouldNotSatisfy
    , shouldReturn
    , shouldSatisfy
    )
import           Test.QuickCheck                      (elements, forAll, listOf, property)
import           TestHelpers
    ( encodeStrict
    , mkOfflineTestFilter
    , renderMarkdownView
    , setDisplayDevice
    , setRevisionHistoryOpen
    , ActiveEditor(..)
    , ConfirmDialog(..)
    , ActiveModal(..)
    , activeDraftOrEmpty
    , hasPendingBody
    , isActiveBodyDirty
    , isActiveMetaDirty
    , mapActiveEditor
    , mkCleanActiveEditor
    , selectedDocId
    , selectedDocumentMaybe
    , withEditorDoc
    , withEditorDocAndDraft
    , conflictMergeMaybe
    , extParamPromptMaybe
    , isCommandPaletteOpen
    , isExportModalOpen
    , settingsModalTabMaybe
    , confirmSoftDeleteMaybe
    , isConfirmEmptyTrashOpen
    , lruCacheFromList
    , lruCacheSingleton
    , lruMember
    , mkTagsFilter
    , sampleUtcTime
    , sampleLaterUtcTime
    , mkSampleDocument
    , expectRight
    , withDocBody
    , withDocDeletedAt
    , withDocRevision
    , withDocUpdatedAt
    , withDraftBody
    , withDraftFormat
    , withFilterStatus
    , mkTestSearchPanel
    , mkMockClientEnv
    , mkFullMockClientEnv
    , runUpdateStep
    , runActionQueue
    , mkSampleUserId
    , mkSampleAuthSession
    , mkAuthenticatedState
    , mkUnauthenticatedState
    , DeviceState(..)
    , WsAccountState(..)
    , WsCacheState(..)
    , WsCursorState(..)
    , WsDraftState(..)
    , WsEditorState(..)
    , WsListState(..)
    , WsOrganizeState(..)
    , WsSyncState(..)
    , WsToolsState(..)
    , WsTransferState(..)
    , WsUiState(..)
    , WorkspaceState(..)
    , SessionState(..)
    , WorkspaceAuthMode(..)
    , PriorSessionAuth(..)
    , workspaceMaybe
    , modifyWorkspaceMode
    , publicShareViewMaybe
    , isUnauthenticatedSession
    , expectWorkspace
    , withWs
    , withDev
    , wsField
    )

-- | Markdown パーサ・サニタイザ・View 描画・縦書き・ルビ・タスク一覧・ウィキリンクテスト。
spec :: Spec
spec = do
    describe "TamaTsuzura.Client.Markdown pure parser, sanitizer, and Miso renderer" $ do
        it "sanitizes safe URLs and rejects dangerous schemes, backslash bypasses, and control chars" $ do
            fmap toText (mkSafeUrl "  https://example.com/docs?a=1  ") `shouldBe` Just "https://example.com/docs?a=1"
            fmap toText (mkSafeUrl "mailto:user@example.com") `shouldBe` Just "mailto:user@example.com"
            fmap toText (mkSafeUrl "./notes/intro.md") `shouldBe` Just "./notes/intro.md"
            fmap toText (mkSafeUrl "#section-1") `shouldBe` Just "#section-1"
            mkSafeUrl "javascript:alert(1)" `shouldBe` Nothing
            mkSafeUrl "JAVASCRIPT:alert(1)" `shouldBe` Nothing
            mkSafeUrl "java\nscript:alert(1)" `shouldBe` Nothing
            mkSafeUrl "data:text/html,<script>alert(1)</script>" `shouldBe` Nothing
            mkSafeUrl "vbscript:msgbox(1)" `shouldBe` Nothing
            mkSafeUrl "//evil.example/payload" `shouldBe` Nothing
            mkSafeUrl "/\\evil.example/payload" `shouldBe` Nothing
            mkSafeUrl "\\\\evil.example\\payload" `shouldBe` Nothing
            mkSafeUrl "\\/evil.example/payload" `shouldBe` Nothing
            mkSafeUrl "   " `shouldBe` Nothing

        it "parses headings, fenced code, nested quotes, ordered start, task lists, escaped-pipe tables, and inline markup" $ do
            let sampleMd :: Text
                sampleMd = Txt.unlines
                    [ "# 見出し1"
                    , ""
                    , "通常文と **太字** と *斜体* と ~~取消~~ と `code` と snake_case_name と See [note] and [リンク](https://example.com)。"
                    , ""
                    , "- [x] 完了タスク"
                    , "- [ ] 未完了タスク"
                    , ""
                    , "3. 三番目"
                    , "4. 四番目"
                    , ""
                    , "> 外側引用"
                    , "> > 内側引用"
                    , ""
                    , "| 項目 | 値 |"
                    , "| :--- | ---: |"
                    , "| A\\|B | 100 |"
                    , ""
                    , "```haskell"
                    , "main = putStrLn \"hi\""
                    , "```"
                    , ""
                    , "---"
                    ]
                blocks :: [MarkdownBlock]
                blocks = parseMarkdown sampleMd

                renderedHtml :: Text
                renderedHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () () (renderMarkdownView sampleMd)))
            blocks `shouldSatisfy` (\ bs -> length bs == 8)
            case blocks of
                (MdHeading 1 [InlineText "見出し1"] : _) -> pure ()
                other -> expectationFailure ("Expected H1 first, got: " <> show other)
            case parseInlines "**太字** and `x`" of
                [InlineStrong [InlineText "太字"], InlineText " and ", InlineCode "x"] -> pure ()
                other -> expectationFailure ("Unexpected inline AST: " <> show other)
            -- Bracket before link must stay literal text, and snake_case_name must not become <em>
            case parseInlines "See [note] and [link](https://example.com) with snake_case_name" of
                [ InlineText "See [note] and "
                  , InlineLink _ Nothing [InlineText "link"]
                  , InlineText " with snake_case_name"
                  ] -> pure ()
                other -> expectationFailure ("Unexpected bracket/underscore AST: " <> show other)
            case parseMarkdown "- [x] done\n- [ ] todo" of
                [MdUnorderedList [ListItem (Just True) (Just 1) _ [], ListItem (Just False) (Just 2) _ []]] -> pure ()
                other -> expectationFailure ("Unexpected task list AST: " <> show other)
            case parseMarkdown "| L | C | R |\n| :--- | :---: | ---: |\n| 1 | 2 | 3 |" of
                [MdTable [AlignLeft, AlignCenter, AlignRight] _ _] -> pure ()
                other -> expectationFailure ("Unexpected table AST: " <> show other)
            renderedHtml `shouldSatisfy` Txt.isInfixOf "<h1 id=\"tt-md-h-見出し1\""
            renderedHtml `shouldSatisfy` Txt.isInfixOf ">見出し1</h1>"
            renderedHtml `shouldSatisfy` Txt.isInfixOf "<strong>太字</strong>"
            renderedHtml `shouldSatisfy` Txt.isInfixOf "<em>斜体</em>"
            renderedHtml `shouldSatisfy` Txt.isInfixOf "<del>取消</del>"
            renderedHtml `shouldSatisfy` Txt.isInfixOf "snake_case_name"
            renderedHtml `shouldSatisfy` Txt.isInfixOf "See [note] and "
            renderedHtml `shouldSatisfy` Txt.isInfixOf "start=\"3\""
            renderedHtml `shouldSatisfy` Txt.isInfixOf "A|B"
            renderedHtml `shouldSatisfy` Txt.isInfixOf "rel=\"noopener noreferrer\""
            renderedHtml `shouldSatisfy` Txt.isInfixOf "language-haskell"
            renderedHtml `shouldSatisfy` Txt.isInfixOf "<table"

        it "parses and renders nested unordered, ordered, task, and mixed lists across indentation styles" $ do
            let threeSpaceMd :: Text
                threeSpaceMd = Txt.unlines
                    [ "- aaaa"
                    , "   - bbbb"
                    ]
                threeSpaceHtml :: Text
                threeSpaceHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () () (renderMarkdownView threeSpaceMd)))
            parseMarkdown threeSpaceMd `shouldBe`
                [ MdUnorderedList
                    [ ListItem Nothing Nothing [InlineText "aaaa"]
                        [ MdUnorderedList
                            [ ListItem Nothing Nothing [InlineText "bbbb"] []
                            ]
                        ]
                    ]
                ]
            threeSpaceHtml `shouldSatisfy`
                Txt.isInfixOf "<li>aaaa<ul class=\"tt-md-list\"><li>bbbb</li></ul></li>"

            let multiLevelMd :: Text
                multiLevelMd = Txt.unlines
                    [ "- level1"
                    , "  - level2a"
                    , "    - level3"
                    , "  - level2b"
                    , "- level1b"
                    , "\t- tabChild"
                    ]
            parseMarkdown multiLevelMd `shouldBe`
                [ MdUnorderedList
                    [ ListItem Nothing Nothing [InlineText "level1"]
                        [ MdUnorderedList
                            [ ListItem Nothing Nothing [InlineText "level2a"]
                                [ MdUnorderedList
                                    [ ListItem Nothing Nothing [InlineText "level3"] []
                                    ]
                                ]
                            , ListItem Nothing Nothing [InlineText "level2b"] []
                            ]
                        ]
                    , ListItem Nothing Nothing [InlineText "level1b"]
                        [ MdUnorderedList
                            [ ListItem Nothing Nothing [InlineText "tabChild"] []
                            ]
                        ]
                    ]
                ]

            let mixedAndTaskMd :: Text
                mixedAndTaskMd = Txt.unlines
                    [ "1. 親項目"
                    , "   - [x] 子タスク完了"
                    , "     - [ ] 孫タスク未完"
                    , "   2. 子番号付き"
                    , "2. 親項目2"
                    ]
                mixedAndTaskHtml :: Text
                mixedAndTaskHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () () (renderMarkdownView mixedAndTaskMd)))
            parseMarkdown mixedAndTaskMd `shouldBe`
                [ MdOrderedList 1
                    [ ListItem Nothing Nothing [InlineText "親項目"]
                        [ MdUnorderedList
                            [ ListItem (Just True) (Just 2) [InlineText "子タスク完了"]
                                [ MdUnorderedList
                                    [ ListItem (Just False) (Just 3) [InlineText "孫タスク未完"] []
                                    ]
                                ]
                            ]
                        , MdOrderedList 2
                            [ ListItem Nothing Nothing [InlineText "子番号付き"] []
                            ]
                        ]
                    , ListItem Nothing Nothing [InlineText "親項目2"] []
                    ]
                ]
            mixedAndTaskHtml `shouldSatisfy`
                Txt.isInfixOf "<li class=\"tt-md-task-item tt-md-task-item-checked\"><input"
            mixedAndTaskHtml `shouldSatisfy`
                Txt.isInfixOf "class=\"tt-md-task-box tt-md-task-box-checked\""
            mixedAndTaskHtml `shouldSatisfy`
                Txt.isInfixOf "<span class=\"tt-md-task-text\">子タスク完了</span><ul class=\"tt-md-list\"><li class=\"tt-md-task-item tt-md-task-item-unchecked\">"
            mixedAndTaskHtml `shouldSatisfy`
                Txt.isInfixOf "<ol class=\"tt-md-list\" start=\"2\"><li>子番号付き</li></ol>"

            -- Nested list inside a blockquote is also preserved.
            parseMarkdown "> - q1\n>   - q2" `shouldBe`
                [ MdBlockQuote
                    [ MdUnorderedList
                        [ ListItem Nothing Nothing [InlineText "q1"]
                            [ MdUnorderedList
                                [ ListItem Nothing Nothing [InlineText "q2"] []
                                ]
                            ]
                        ]
                    ]
                ]

            -- 1-space drift stays at the same level; standalone 4-space indented line stays paragraph;
            -- thematic break terminates the list instead of becoming a list item.
            parseMarkdown "- a\n - b\n---\n    - not-list" `shouldBe`
                [ MdUnorderedList
                    [ ListItem Nothing Nothing [InlineText "a"] []
                    , ListItem Nothing Nothing [InlineText "b"] []
                    ]
                , MdThematicBreak
                , MdParagraph [InlineText "- not-list"]
                ]

            -- Deeply nested list beyond maxListNestDepth terminates safely, preserves trailing items,
            -- and bounds nesting depth.
            let deepMd :: Text
                deepMd = Txt.unlines
                    [ Txt.replicate (idx * 2) " " <> "- item" <> Txt.pack (show idx)
                    | idx <- [0 .. 40 :: Int]
                    ]
                deepBlocks :: [MarkdownBlock]
                deepBlocks = parseMarkdown deepMd

                deepHtml :: Text
                deepHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () () (renderMarkdownView deepMd)))

                maxListDepth :: [MarkdownBlock] -> Int
                maxListDepth = foldl' (\ acc blk -> max acc (blockListDepth blk)) 0

                blockListDepth :: MarkdownBlock -> Int
                blockListDepth (MdUnorderedList items) = 1 + foldl' (\ acc itm -> max acc (maxListDepth itm.children)) 0 items
                blockListDepth (MdOrderedList _ items) = 1 + foldl' (\ acc itm -> max acc (maxListDepth itm.children)) 0 items
                blockListDepth (MdBlockQuote inner)    = maxListDepth inner
                blockListDepth _                       = 0
            deepBlocks `shouldSatisfy` (not . null)
            maxListDepth deepBlocks `shouldBe` 33
            deepHtml `shouldSatisfy` Txt.isInfixOf "item40"

        it "neutralizes raw HTML tags and javascript: links in AST and rendered preview output" $ do
            let hostile :: Text
                hostile = "<script>alert(1)</script> [click](javascript:alert(1)) ![img](data:text/html,evil)"

                parsed :: [MarkdownBlock]
                parsed = parseMarkdown hostile

                renderedHtml :: Text
                renderedHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () () (renderMarkdownView hostile)))

                wikiMd :: Text
                wikiMd = "[Haskell](https://en.wikipedia.org/wiki/Haskell_(programming_language))\r\nsecond"
            -- Raw HTML stays strictly inside InlineText (rendered via createTextNode in DOM), never as an element,
            -- and unsafe schemes never produce InlineLink / InlineImage nodes.
            parsed `shouldBe` [MdParagraph [InlineText "<script>alert(1)</script> click img"]]
            renderedHtml `shouldSatisfy` (not . Txt.isInfixOf "<a")
            renderedHtml `shouldSatisfy` (not . Txt.isInfixOf "<img")
            renderedHtml `shouldSatisfy` (not . Txt.isInfixOf "javascript:")
            renderedHtml `shouldSatisfy` (not . Txt.isInfixOf "data:text/html")
            case parseMarkdown wikiMd of
                [MdParagraph [InlineLink safeUrl Nothing [InlineText "Haskell"], InlineSoftBreak, InlineText "second"]] ->
                    toText safeUrl `shouldBe` "https://en.wikipedia.org/wiki/Haskell_(programming_language)"
                other ->
                    expectationFailure ("Expected balanced-paren link and CRLF soft break, got: " <> show other)

        it "fixes M11 Markdown syntax edge cases: titled links, ***bold+italic***, table code pipes, multi-backtick spans, and list continuations" $ do
            -- 1. Link / image with optional title and angle-bracket URL (M67 Phase 1 preserves title attribute)
            case parseInlines "[docs](https://example.com/a \"Title\") and ![pic](<https://example.com/b%20c.png> 'Alt')" of
                [ InlineLink linkUrl (Just "Title") [InlineText "docs"]
                  , InlineText " and "
                  , InlineImage imgUrl (Just "Alt") "pic"
                  ] -> do
                    toText linkUrl `shouldBe` "https://example.com/a"
                    toText imgUrl `shouldBe` "https://example.com/b%20c.png"
                other -> expectationFailure ("Unexpected titled link/image AST: " <> show other)

            -- 2. ***bold+italic*** and ___bold+italic___
            parseInlines "***重要*** と ___強調___"
                `shouldBe`
                    [ InlineStrong [InlineEmph [InlineText "重要"]]
                    , InlineText " と "
                    , InlineStrong [InlineEmph [InlineText "強調"]]
                    ]

            -- 3. Table pipe inside inline code span must not split cell (including trailing backslash)
            let pipeTableMd :: Text
                pipeTableMd = Txt.unlines
                    [ "| Expr | Meaning |"
                    , "| --- | --- |"
                    , "| `a | b` | union |"
                    , "| `a\\` | slash |"
                    ]
            case parseMarkdown pipeTableMd of
                [MdTable _ _
                    [ [ [InlineCode "a | b"], [InlineText "union"] ]
                    , [ [InlineCode "a\\"], [InlineText "slash"] ]
                    ]] -> pure ()
                other -> expectationFailure ("Unexpected pipe-in-code table AST: " <> show other)

            -- 4. Multi-backtick code spans with CommonMark single-space stripping and unclosed backtick run safety
            parseInlines "`` `code` `` and ````a `` b````"
                `shouldBe`
                    [ InlineCode "`code`"
                    , InlineText " and "
                    , InlineCode "a `` b"
                    ]
            parseInlines "``code`" `shouldBe` [InlineText "``code`"]

            -- 5. List item continuation lines (indented and lazy continuation)
            let contListMd :: Text
                contListMd = Txt.unlines
                    [ "- 1行目"
                    , "  2行目の継続"
                    , "  - 子項目1行目"
                    , "    子項目2行目"
                    , "- 次の項目"
                    ]
            case parseMarkdown contListMd of
                [MdUnorderedList
                    [ ListItem Nothing Nothing
                        [InlineText "1行目", InlineSoftBreak, InlineText "2行目の継続"]
                        [MdUnorderedList
                            [ ListItem Nothing Nothing
                                [InlineText "子項目1行目", InlineSoftBreak, InlineText "子項目2行目"]
                                []
                            ]
                        ]
                    , ListItem Nothing Nothing [InlineText "次の項目"] []
                    ]] -> pure ()
                other -> expectationFailure ("Unexpected list continuation AST: " <> show other)

        it "memoizes Markdown preview AST in ClientState and handles whole-word search, focus, and EvtCloseSearch" $ do
            doc <- mkSampleDocument "doc-m11-p2" "M11P2"
            authBase <- mkAuthenticatedState
            (env, _, cmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            let startState :: ClientState
                startState =
                    mapActiveEditor (\ ed -> ed { draft = withDraftBody (DocumentBody "# メモ化\n\nテスト") ed.draft })
                        (withWs (\ ws -> ws { editor = ws.editor { editorViewMode = ModeEdit } }) (applyDocumentCreated jaMessages (Right doc) authBase))
            -- In ModeEdit, preview cache stays empty
            (s1, _) <- runActionQueue env [EditorAct (ToggleSearchPanel False)] startState
            ws1 <- expectWorkspace s1
            ws1.editor.previewCache.cachedPreviewBlocks `shouldBe` []
            ws1.editor.searchPanel.isOpen `shouldBe` True
            cmds1 <- readIORef cmdRef
            cmds1 `shouldSatisfy` elem CmdFocusSearchInput

            -- Toggle wholeWord sends CmdApplySearch with wholeWord = True
            writeIORef cmdRef []
            (s2, _) <- runActionQueue env [EditorAct (UpdateSearchQuery "word"), EditorAct ToggleSearchWholeWord] s1
            wsField (.editor.searchPanel.wholeWord) s2 `shouldBe` Just True
            cmds2 <- readIORef cmdRef
            cmds2 `shouldSatisfy` elem (CmdApplySearch EditorSearchParams
                { query         = "word"
                , replacement   = ""
                , caseSensitive = False
                , wholeWord     = True
                , useRegex      = False
                })

            -- EvtCloseSearch closes search panel and dispatches CmdClearSearch
            writeIORef cmdRef []
            (s3, _) <- runActionQueue env [EditorAct (EditorEventReceived EvtCloseSearch)] s2
            wsField (.editor.searchPanel.isOpen) s3 `shouldBe` Just False
            cmds3 <- readIORef cmdRef
            cmds3 `shouldSatisfy` elem CmdClearSearch

            -- Switching to ModePreview populates cachedPreviewSource & cachedPreviewBlocks
            (s4, _) <- runActionQueue env [DocumentsAct (SetEditorViewMode ModePreview)] s3
            ws4 <- expectWorkspace s4
            ws4.editor.previewCache.cachedPreviewSource `shouldBe` "# メモ化\n\nテスト"
            ws4.editor.previewCache.cachedPreviewBlocks `shouldBe` parseMarkdownLocated "# メモ化\n\nテスト"

            -- EvtCursorMoved preserves cache, EvtBodyChanged updates cache, EvtOpenSearch focuses input
            (s5, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtCursorMoved (EditorStats 3 10 3 4 0 0 10 0 1)))] s4
            wsField (.editor.previewCache.cachedPreviewSource) s5 `shouldBe` Just "# メモ化\n\nテスト"
            (s6, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtBodyChanged "# 更新後" (EditorStats 1 5 1 6 0 0 5 0 1) Nothing Nothing))] s5
            ws6 <- expectWorkspace s6
            ws6.editor.previewCache.cachedPreviewSource `shouldBe` "# 更新後"
            ws6.editor.previewCache.cachedPreviewBlocks `shouldBe` parseMarkdownLocated "# 更新後"

            writeIORef cmdRef []
            (s7, _) <- runActionQueue env [DocumentsAct (SetEditorViewMode ModeSplit), EditorAct (EditorEventReceived (EvtOpenSearch True Nothing))] s6
            ws7 <- expectWorkspace s7
            ws7.editor.searchPanel.isOpen `shouldBe` True
            ws7.editor.searchPanel.showReplace `shouldBe` True
            cmds7 <- readIORef cmdRef
            cmds7 `shouldSatisfy` elem CmdFocusSearchInput
            let renderedSearchHtml :: Text
                renderedSearchHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () s7 (viewClient jaMessages s7)))
            renderedSearchHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-search-query-input\""
            renderedSearchHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-replace-input\""
            renderedSearchHtml `shouldSatisfy` Txt.isInfixOf jaMessages.searchWholeWordLabel

        it "handles arbitrary text safely in parseMarkdown and renderMarkdownView (QuickCheck)" $
            property $ \ (rawStr :: String) ->
                let md :: Text
                    md = Txt.pack rawStr

                    rendered :: Text
                    rendered = TxtEnc.decodeUtf8Lenient
                        (LazyBS.toStrict (toHtmlWith () () () (renderMarkdownView md)))
                in  not (Txt.isInfixOf "href=\"javascript:" (Txt.toLower rendered))
                        && not (Txt.isInfixOf "src=\"javascript:" (Txt.toLower rendered))


    describe "TamaTsuzura.Client.I18n and View helpers" $ do
        it "formats titles, formats, timestamps, search counters, and Japanese error messages" $ do
            displayTitle jaMessages emptyDocumentTitle `shouldBe` jaMessages.untitledDocument
            titled <- expectRight (mkDocumentTitle "議事録")
            displayTitle jaMessages titled `shouldBe` "議事録"
            formatDocumentFormat jaMessages FormatMarkdown `shouldBe` "Markdown"
            formatDocumentFormat jaMessages FormatPlainText `shouldBe` "テキスト"
            formatUtcTimestamp sampleUtcTime `shouldBe` "2026-11-20 09:30 UTC"
            formatLocalTimestamp 0 sampleUtcTime `shouldBe` "2026-11-20 09:30"
            formatLocalTimestamp 540 sampleUtcTime `shouldBe` "2026-11-20 18:30"
            formatLocalTimestamp (-300) sampleUtcTime `shouldBe` "2026-11-20 04:30"

        it "persists DisplaySettings, loads preferences on Initialize, guards Markdown helper commands, and renders local timestamps" $ do
            let darkLarge :: DisplaySettings
                darkLarge = defaultDisplaySettings
                    { synced = defaultSyncedDisplayPrefs
                        { theme    = ThemeDark
                        , fontSize = FontLarge
                        }
                    }
                compactCollapsed :: DisplaySettings
                compactCollapsed = defaultDisplaySettings
                    { synced = defaultSyncedDisplayPrefs
                        { theme    = ThemeDark
                        , fontSize = FontLarge
                        }
                    , device = defaultDeviceLayoutPrefs
                        { layoutDensity     = DensityCompact
                        , mdHelperCollapsed = True
                        }
                    }
            decodeDisplaySettingsJson (encodeDisplaySettingsJson darkLarge) `shouldBe` darkLarge
            decodeDisplaySettingsJson (encodeDisplaySettingsJson compactCollapsed) `shouldBe` compactCollapsed
            let standardDs :: DisplaySettings
                standardDs = setDisplayDevice (defaultDeviceLayoutPrefs { layoutDensity = DensityStandard }) defaultDisplaySettings
            decodeDisplaySettingsJson (encodeDisplaySettingsJson standardDs) `shouldBe` standardDs
            -- Legacy JSON without layoutDensity / mdHelperCollapsed falls back to defaults
            decodeDisplaySettingsJson "{\"theme\":\"dark\",\"fontSize\":\"large\"}" `shouldBe` darkLarge
            -- Unknown layoutDensity falls back only for layoutDensity while preserving valid fields
            decodeDisplaySettingsJson "{\"theme\":\"dark\",\"fontSize\":\"large\",\"layoutDensity\":\"invalid\"}" `shouldBe` darkLarge
            decodeDisplaySettingsJson "{}" `shouldBe` defaultDisplaySettings
            decodeDisplaySettingsJson "{\"theme\":\"unknown\",\"fontSize\":\"bad\",\"layoutDensity\":\"invalid\"}" `shouldBe` defaultDisplaySettings
            decodeDisplaySettingsJson "not-json" `shouldBe` defaultDisplaySettings
            encodeEditorCommandJson (CmdInsertMarkdownSnippet "**" "**" False)
                `shouldSatisfy` Txt.isInfixOf "\"isLinePrefix\":false"

            doc <- mkSampleDocument "doc-m11-p3a" "モバイル確認"
            authBase <- mkAuthenticatedState
            savedDsRef <- newIORef ([] :: [DisplaySettings])
            (baseEnv, _, cmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { getTimezoneOffsetMinutes = pure 540
                        , loadDisplaySettings      = pure darkLarge
                        , saveDisplaySettings      = \ ds -> modifyIORef' savedDsRef (<> [ds])
                        }
                    }

            -- Initialize loads tzOffsetMinutes and displaySettings and preserves them across workspace resets
            (initSt, _) <- runActionQueue env [LifecycleAct Initialize] (initialClientState bundledExtensions)
            initSt.device.tzOffsetMinutes `shouldBe` 540
            initSt.device.displaySettings `shouldBe` darkLarge
            let resetSt :: ClientState
                resetSt = resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing initSt
            resetSt.device.tzOffsetMinutes `shouldBe` 540
            resetSt.device.displaySettings `shouldBe` darkLarge

            let startState :: ClientState
                startState = withDev (\ d -> d { tzOffsetMinutes = 540 }) (applyDocumentCreated jaMessages (Right doc) authBase)

            (s1, _) <- runActionQueue env
                [ DisplayAct ToggleDisplaySettings
                , DisplayAct (SetThemeMode ThemeDark)
                , DisplayAct (SetEditorFontSize FontLarge)
                , DisplayAct (SetLayoutDensity DensityCompact)
                , DisplayAct ToggleMdHelperBar
                , EditorAct (ApplyMarkdownSnippet "**" "**" False)
                , EditorAct EditorIndentMore
                , EditorAct EditorIndentLess
                ]
                startState
            settingsModalTabMaybe s1 `shouldBe` Just SettingsTabDisplay
            s1.device.displaySettings `shouldBe` compactCollapsed
            savedList <- readIORef savedDsRef
            savedList `shouldBe`
                [ defaultDisplaySettings { synced = defaultSyncedDisplayPrefs { theme = ThemeDark } }
                , darkLarge
                , setDisplayDevice (darkLarge.device { layoutDensity = DensityCompact }) darkLarge
                , compactCollapsed
                ]
            cmds <- readIORef cmdRef
            cmds `shouldSatisfy` elem (CmdInsertMarkdownSnippet "**" "**" False)
            cmds `shouldSatisfy` elem CmdIndentMore
            cmds `shouldSatisfy` elem CmdIndentLess

            let htmlActive :: Text
                htmlActive = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () s1 (viewClient jaMessages s1)))
            htmlActive `shouldSatisfy` Txt.isInfixOf "tt-settings-modal"
            htmlActive `shouldSatisfy` Txt.isInfixOf "tt-display-segmented"
            htmlActive `shouldSatisfy` Txt.isInfixOf "role=\"group\""
            htmlActive `shouldSatisfy` Txt.isInfixOf "aria-label=\"レイアウト\""
            htmlActive `shouldSatisfy` Txt.isInfixOf "コンパクト"
            -- When mdHelperCollapsed is True, the helper bar is hidden and the toolbar toggle exposes expand aria-label
            htmlActive `shouldSatisfy` (not . Txt.isInfixOf "tt-md-helper-bar")
            htmlActive `shouldSatisfy` Txt.isInfixOf "aria-label=\"Markdown 入力補助を表示\""
            htmlActive `shouldSatisfy` Txt.isInfixOf "aria-label=\"一覧へ\""
            htmlActive `shouldSatisfy` Txt.isInfixOf "aria-label=\"戻す\""
            htmlActive `shouldSatisfy` Txt.isInfixOf "aria-label=\"やり直す\""
            htmlActive `shouldSatisfy` Txt.isInfixOf "aria-label=\"その他\""
            htmlActive `shouldSatisfy` Txt.isInfixOf "2026-11-20 18:30"

            -- ToggleMdHelperBar toggles back to expanded and persists
            (s2, _) <- runActionQueue env [DisplayAct ToggleMdHelperBar, DisplayAct (SetLayoutDensity DensityStandard)] s1
            s2.device.displaySettings `shouldBe` setDisplayDevice (darkLarge.device { layoutDensity = DensityStandard, mdHelperCollapsed = False }) darkLarge
            let htmlExpanded :: Text
                htmlExpanded = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () s2 (viewClient jaMessages s2)))
            htmlExpanded `shouldSatisfy` Txt.isInfixOf "tt-md-helper-bar"
            htmlExpanded `shouldSatisfy` Txt.isInfixOf "aria-label=\"Markdown 入力補助を折りたたむ\""

            -- Guards: trashed (readOnly), PlainText, ModePreview, and open History/Extensions panels block helper commands & hide bar
            let plainState :: ClientState
                plainState = mapActiveEditor (\ ed -> ed { draft = withDraftFormat FormatPlainText ed.draft }) s2
                trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleUtcTime) doc
                trashedState :: ClientState
                trashedState = mapActiveEditor (\ ed -> ed { selectedDoc = trashedDoc }) s2
                previewState :: ClientState
                previewState = withWs (\ ws -> ws { editor = ws.editor { editorViewMode = ModePreview } }) s2
                historyOpenState :: ClientState
                historyOpenState = withWs (\ ws -> ws { tools = ws.tools { revisionHistory = setRevisionHistoryOpen True ws.tools.revisionHistory } }) s2
            mapM_
                ( \ blockedSt -> do
                    writeIORef cmdRef []
                    _ <- runActionQueue env [EditorAct (ApplyMarkdownSnippet "# " "" True)] blockedSt
                    blockedCmds <- readIORef cmdRef
                    blockedCmds `shouldBe` []
                    let blockedHtml :: Text
                        blockedHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () blockedSt (viewClient jaMessages blockedSt)))
                    blockedHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-md-helper-bar")
                    blockedHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-md-helper-toggle-btn")
                )
                [plainState, trashedState, previewState, historyOpenState]
            -- M63 Phase 1: EditorIndentMore / EditorIndentLess work in editable PlainText too,
            -- while still blocked in trashed / preview / history-open contexts.
            writeIORef cmdRef []
            _ <- runActionQueue env [EditorAct EditorIndentMore, EditorAct EditorIndentLess] plainState
            readIORef cmdRef `shouldReturn` [CmdIndentMore, CmdIndentLess]
            mapM_
                ( \ blockedSt -> do
                    writeIORef cmdRef []
                    _ <- runActionQueue env [EditorAct EditorIndentMore, EditorAct EditorIndentLess] blockedSt
                    readIORef cmdRef `shouldReturn` []
                )
                [trashedState, previewState, historyOpenState]

        it "supports M26 compact layout settings, adaptive labels, ARIA status roles, and Markdown helper collapse" $ do
            -- 1. Exhaustive LayoutDensity x mdHelperCollapsed JSON roundtrips and legacy fallback
            let allCombinations :: [DisplaySettings]
                allCombinations =
                    [ defaultDisplaySettings
                        { synced = defaultSyncedDisplayPrefs
                            { theme          = tm
                            , fontSize       = fs
                            , showInvisibles = showInv
                            , locale         = loc
                            }
                        , device = defaultDeviceLayoutPrefs
                            { layoutDensity         = ld
                            , mdHelperCollapsed     = collapsed
                            , extQuickBarMode       = extMode
                            , mobileToolbarPosition = tbPos
                            }
                        }
                    | tm        <- [ThemeSystem, ThemeLight, ThemeDark, ThemeSepia, ThemeHighContrast]
                    , fs        <- [FontSmall, FontMedium, FontLarge, FontXLarge]
                    , ld        <- [DensityAuto, DensityStandard, DensityCompact]
                    , collapsed <- [False, True]
                    , extMode   <- [ExtQuickBarAuto, ExtQuickBarExpanded, ExtQuickBarCollapsed]
                    , tbPos     <- [ToolbarTop, ToolbarBottomRight, ToolbarBottomLeft]
                    , showInv   <- [False, True]
                    , loc       <- [LocaleAuto, LocaleJa, LocaleEn]
                    ]
            mapM_
                (\ ds -> decodeDisplaySettingsJson (encodeDisplaySettingsJson ds) `shouldBe` ds)
                allCombinations
            decodeDisplaySettingsJson "{\"theme\":\"light\",\"fontSize\":\"small\"}"
                `shouldBe` defaultDisplaySettings
                    { synced = defaultSyncedDisplayPrefs
                        { theme    = ThemeLight
                        , fontSize = FontSmall
                        }
                    }

            -- 2. Rendered View checks: adaptive labels, aria-label, role="status", helper toggle, and trashed read-only toolbar
            doc <- mkSampleDocument "doc-m26-view" "コンパクト確認"
            authBase <- mkAuthenticatedState
            let activeSt :: ClientState
                activeSt = withDev (\ d -> d
                    { displaySettings = setDisplayDevice
                        (defaultDeviceLayoutPrefs
                            { layoutDensity     = DensityCompact
                            , mdHelperCollapsed = False
                            })
                        defaultDisplaySettings
                    }) $ withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalSettings SettingsTabDisplay) } }) $
                    applyDocumentCreated jaMessages (Right doc) authBase
                activeHtml :: Text
                activeHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () activeSt (viewClient jaMessages activeSt)))
            activeHtml `shouldSatisfy` Txt.isInfixOf "tt-header-status-strip"
            activeHtml `shouldSatisfy` Txt.isInfixOf "tt-badge-label"
            activeHtml `shouldSatisfy` Txt.isInfixOf "tt-compact-icon-btn"
            activeHtml `shouldSatisfy` Txt.isInfixOf "tt-label-compact"
            activeHtml `shouldSatisfy` Txt.isInfixOf "aria-hidden=\"true\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "＋"
            activeHtml `shouldSatisfy` Txt.isInfixOf "≡"
            activeHtml `shouldSatisfy` Txt.isInfixOf "←"
            activeHtml `shouldSatisfy` Txt.isInfixOf "↶"
            activeHtml `shouldSatisfy` Txt.isInfixOf "↷"
            activeHtml `shouldSatisfy` Txt.isInfixOf "¶"
            activeHtml `shouldSatisfy` Txt.isInfixOf "⋯"
            activeHtml `shouldSatisfy` Txt.isInfixOf "閲覧"
            activeHtml `shouldSatisfy` Txt.isInfixOf "aria-label=\"プレビュー\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "data-keep-editor-focus=\"true\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "tt-state-pill tt-state-saved\" role=\"status\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "tt-state-pill-text"

            -- Trashed (read-only) document renders tt-editor-toolbar-readonly, status role, and compact delete label
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleUtcTime) doc
                trashedSt :: ClientState
                trashedSt = mapActiveEditor (\ ed -> ed { selectedDoc = trashedDoc }) activeSt
                trashedHtml :: Text
                trashedHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () trashedSt (viewClient jaMessages trashedSt)))
            trashedHtml `shouldSatisfy` Txt.isInfixOf "tt-editor-toolbar-readonly"
            trashedHtml `shouldSatisfy` Txt.isInfixOf "tt-state-pill tt-state-readonly\" role=\"status\""
            trashedHtml `shouldSatisfy` Txt.isInfixOf "aria-label=\"復元\""
            trashedHtml `shouldSatisfy` Txt.isInfixOf "aria-label=\"完全削除\""
            trashedHtml `shouldSatisfy` Txt.isInfixOf ">削除<"
            trashedHtml `shouldSatisfy` Txt.isInfixOf "tt-toolbar-action-btn"
            trashedHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-md-helper-toggle-btn")
            trashedHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-md-helper-bar")

        it "supports M27 Phase 1: ExtQuickBarMode codecs, compact viewport detection, effective expansion logic, and ToggleExtQuickBar persistence" $ do
            -- 1. Legacy JSON without extQuickBarMode and invalid extQuickBarMode fall back safely
            let expectedAuto :: DisplaySettings
                expectedAuto = defaultDisplaySettings
                    { synced = defaultSyncedDisplayPrefs
                        { theme    = ThemeDark
                        , fontSize = FontSmall
                        }
                    , device = defaultDeviceLayoutPrefs
                        { layoutDensity     = DensityCompact
                        , mdHelperCollapsed = True
                        , extQuickBarMode   = ExtQuickBarAuto
                        }
                    }
            decodeDisplaySettingsJson
                "{\"theme\":\"dark\",\"fontSize\":\"small\",\"layoutDensity\":\"compact\",\"mdHelperCollapsed\":true}"
                `shouldBe` expectedAuto
            decodeDisplaySettingsJson
                "{\"theme\":\"dark\",\"fontSize\":\"small\",\"layoutDensity\":\"compact\",\"mdHelperCollapsed\":true,\"extQuickBarMode\":\"unknown\"}"
                `shouldBe` expectedAuto
            decodeDisplaySettingsJson
                "{\"extQuickBarMode\":\"expanded\"}"
                `shouldBe` setDisplayDevice (defaultDeviceLayoutPrefs { extQuickBarMode = ExtQuickBarExpanded }) defaultDisplaySettings
            decodeDisplaySettingsJson
                "{\"extQuickBarMode\":\"collapsed\"}"
                `shouldBe` setDisplayDevice (defaultDeviceLayoutPrefs { extQuickBarMode = ExtQuickBarCollapsed }) defaultDisplaySettings

            -- 2. Pure effective narrow-compact & expansion predicates match M26/M27 3-tier breakpoints
            let baseSt :: ClientState
                baseSt = initialClientState bundledExtensions
                mkSt :: LayoutDensity -> Bool -> Bool -> ExtQuickBarMode -> ClientState
                mkSt density narrow compact extMode = withDev (\ d -> d
                    { isNarrowViewport  = narrow
                    , isCompactViewport = compact
                    , displaySettings   = setDisplayDevice
                        (defaultDeviceLayoutPrefs
                            { layoutDensity   = density
                            , extQuickBarMode = extMode
                            })
                        defaultDisplaySettings
                    }) baseSt
            -- Auto density: compact only when width <= 600px
            isNarrowCompactActive (mkSt DensityAuto False False ExtQuickBarAuto) `shouldBe` False
            isNarrowCompactActive (mkSt DensityAuto True  False ExtQuickBarAuto) `shouldBe` False
            isNarrowCompactActive (mkSt DensityAuto True  True  ExtQuickBarAuto) `shouldBe` True
            -- Standard density: never narrow-compact
            isNarrowCompactActive (mkSt DensityStandard True True ExtQuickBarAuto) `shouldBe` False
            -- Manual Compact density: narrow-compact for <= 899px, not on wide desktop (>= 900px)
            isNarrowCompactActive (mkSt DensityCompact False False ExtQuickBarAuto) `shouldBe` False
            isNarrowCompactActive (mkSt DensityCompact True  False ExtQuickBarAuto) `shouldBe` True
            isNarrowCompactActive (mkSt DensityCompact True  True  ExtQuickBarAuto) `shouldBe` True

            -- ExtQuickBarAuto collapses iff narrow-compact is active
            isExtQuickBarExpanded (mkSt DensityAuto     False False ExtQuickBarAuto) `shouldBe` True
            isExtQuickBarExpanded (mkSt DensityAuto     True  False ExtQuickBarAuto) `shouldBe` True
            isExtQuickBarExpanded (mkSt DensityAuto     True  True  ExtQuickBarAuto) `shouldBe` False
            isExtQuickBarExpanded (mkSt DensityStandard True  True  ExtQuickBarAuto) `shouldBe` True
            isExtQuickBarExpanded (mkSt DensityCompact  False False ExtQuickBarAuto) `shouldBe` True
            isExtQuickBarExpanded (mkSt DensityCompact  True  False ExtQuickBarAuto) `shouldBe` False
            isExtQuickBarExpanded (mkSt DensityCompact  True  True  ExtQuickBarAuto) `shouldBe` False
            -- Explicit overrides always win regardless of density / viewport
            isExtQuickBarExpanded (mkSt DensityAuto     True  True  ExtQuickBarExpanded)  `shouldBe` True
            isExtQuickBarExpanded (mkSt DensityCompact  True  True  ExtQuickBarExpanded)  `shouldBe` True
            isExtQuickBarExpanded (mkSt DensityStandard False False ExtQuickBarCollapsed) `shouldBe` False
            isExtQuickBarExpanded (mkSt DensityAuto     False False ExtQuickBarCollapsed) `shouldBe` False

            -- 3. Initialize loads isViewportCompact and Viewport*Changed preserves narrow >= compact invariant
            savedDsRef <- newIORef ([] :: [DisplaySettings])
            (baseEnv, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { isViewportNarrow    = pure True
                        , isViewportCompact   = pure True
                        , saveDisplaySettings = \ ds -> modifyIORef' savedDsRef (<> [ds])
                        }
                    }
            (stInit, _) <- runActionQueue env [LifecycleAct Initialize] baseSt
            stInit.device.isNarrowViewport `shouldBe` True
            stInit.device.isCompactViewport `shouldBe` True
            isExtQuickBarExpanded stInit `shouldBe` False

            -- Growing from <=600px to 700px (compact=False, narrow stays True) -> Auto expands
            (st700, _) <- runActionQueue env [LifecycleAct (ViewportCompactChanged False)] stInit
            st700.device.isCompactViewport `shouldBe` False
            st700.device.isNarrowViewport `shouldBe` True
            isExtQuickBarExpanded st700 `shouldBe` True

            -- Shrinking directly with Compact True alone enforces isNarrowViewport = True
            (stCompactOnly, _) <- runActionQueue env [LifecycleAct (ViewportNarrowChanged False), LifecycleAct (ViewportCompactChanged True)] st700
            stCompactOnly.device.isCompactViewport `shouldBe` True
            stCompactOnly.device.isNarrowViewport `shouldBe` True

            -- Growing to wide desktop (Narrow False) clears isCompactViewport as well
            (stWide, _) <- runActionQueue env [LifecycleAct (ViewportNarrowChanged False)] stCompactOnly
            stWide.device.isNarrowViewport `shouldBe` False
            stWide.device.isCompactViewport `shouldBe` False

            -- 4. ToggleExtQuickBar flips effective state and persists immediately
            -- On compact viewport (Auto -> collapsed), first toggle expands; second collapses
            (stToggled1, _) <- runActionQueue env [DisplayAct ToggleExtQuickBar] stInit
            stToggled1.device.displaySettings.device.extQuickBarMode `shouldBe` ExtQuickBarExpanded
            isExtQuickBarExpanded stToggled1 `shouldBe` True
            (stToggled2, _) <- runActionQueue env [DisplayAct ToggleExtQuickBar] stToggled1
            stToggled2.device.displaySettings.device.extQuickBarMode `shouldBe` ExtQuickBarCollapsed
            isExtQuickBarExpanded stToggled2 `shouldBe` False
            -- On wide desktop (Auto -> expanded), first toggle collapses
            (stWideCollapsed, _) <- runActionQueue env [DisplayAct ToggleExtQuickBar] stWide
            stWideCollapsed.device.displaySettings.device.extQuickBarMode `shouldBe` ExtQuickBarCollapsed
            isExtQuickBarExpanded stWideCollapsed `shouldBe` False
            savedDs <- readIORef savedDsRef
            map (\ ds -> ds.device.extQuickBarMode) savedDs `shouldBe` [ExtQuickBarExpanded, ExtQuickBarCollapsed, ExtQuickBarCollapsed]

            -- 5. Switching to Standard while ExtQuickBarAuto expands automatically without mutating extQuickBarMode;
            --    resetWorkspaceForUnauthenticated preserves extQuickBarMode and isCompactViewport;
            --    ViewportCompactChanged True alone also falls back ModeSplit -> ModeEdit.
            (stStandardFromAuto, _) <- runActionQueue env [DisplayAct (SetLayoutDensity DensityStandard)] stInit
            stStandardFromAuto.device.displaySettings.device.extQuickBarMode `shouldBe` ExtQuickBarAuto
            isExtQuickBarExpanded stStandardFromAuto `shouldBe` True
            let stReset :: ClientState
                stReset = resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing stToggled2
            stReset.device.displaySettings.device.extQuickBarMode `shouldBe` ExtQuickBarCollapsed
            stReset.device.isCompactViewport `shouldBe` True
            authWide <- mkAuthenticatedState
            let stSplitWide :: ClientState
                stSplitWide = withDev (\ d -> d { isNarrowViewport = False, isCompactViewport = False }) $
                    withWs (\ ws -> ws { editor = ws.editor { editorViewMode = ModeSplit } }) authWide
            (stSplitToCompact, _) <- runActionQueue env [LifecycleAct (ViewportCompactChanged True)] stSplitWide
            stSplitToCompact.device.isCompactViewport `shouldBe` True
            stSplitToCompact.device.isNarrowViewport `shouldBe` True
            wsField (.editor.editorViewMode) stSplitToCompact `shouldBe` Just ModeEdit

        it "supports M27 Phase 2: renders collapsible compact extension quick bar, adaptive labels, zero-command hiding, and read-only button guards" $ do
            doc <- mkSampleDocument "doc-m27-view" "下段コンパクト検証"
            authBase <- mkAuthenticatedState
            let renderHtml :: ClientState -> Text
                renderHtml st =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () st (viewClient jaMessages st)))
                extractStatusBar :: Text -> Text
                extractStatusBar fullHtml =
                    let (_, afterFooter) = Txt.breakOn "<footer class=\"tt-statusbar" fullHtml
                        (footerSlice, _) = Txt.breakOn "</footer>" afterFooter
                    in  footerSlice
                baseActive :: ClientState
                baseActive = applyDocumentCreated jaMessages (Right doc) authBase

            -- 1. Narrow compact viewport (Auto + <=600px): collapsed by default with toggle and cursor adaptive label
            let compactAutoSt :: ClientState
                compactAutoSt = withDev (\ d -> d
                    { isNarrowViewport  = True
                    , isCompactViewport = True
                    , displaySettings   = setDisplayDevice
                        (defaultDeviceLayoutPrefs
                            { layoutDensity   = DensityAuto
                            , extQuickBarMode = ExtQuickBarAuto
                            })
                        defaultDisplaySettings
                    }) baseActive
                compactAutoFooter :: Text
                compactAutoFooter = extractStatusBar (renderHtml compactAutoSt)
            compactAutoFooter `shouldSatisfy` Txt.isInfixOf "tt-statusbar tt-statusbar-ext-collapsed"
            compactAutoFooter `shouldSatisfy` Txt.isInfixOf "tt-ext-bar tt-ext-bar-collapsed"
            compactAutoFooter `shouldSatisfy` Txt.isInfixOf "tt-ext-bar-toggle"
            compactAutoFooter `shouldSatisfy` Txt.isInfixOf "aria-expanded=\"false\""
            compactAutoFooter `shouldSatisfy` Txt.isInfixOf "aria-label=\"拡張クイックバーを表示\""
            compactAutoFooter `shouldSatisfy` Txt.isInfixOf "title=\"拡張クイックバーを表示\""
            compactAutoFooter `shouldSatisfy` Txt.isInfixOf "data-keep-editor-focus=\"true\""
            compactAutoFooter `shouldSatisfy` Txt.isInfixOf ">拡張<"
            compactAutoFooter `shouldSatisfy` Txt.isInfixOf "▸"
            compactAutoFooter `shouldSatisfy` Txt.isInfixOf "tt-status-cursor"
            compactAutoFooter `shouldSatisfy` Txt.isInfixOf "tt-status-cursor-btn"
            compactAutoFooter `shouldSatisfy` Txt.isInfixOf "title=\"カーソル 1:1（クリックして指定行へジャンプ）\""
            compactAutoFooter `shouldSatisfy` Txt.isInfixOf "aria-label=\"カーソル 1:1（クリックして指定行へジャンプ）\""
            compactAutoFooter `shouldSatisfy` (not . Txt.isInfixOf "tt-ext-bar-actions")
            compactAutoFooter `shouldSatisfy` (not . Txt.isInfixOf "tt-ext-cmd-btn")

            -- 2. Expanded state on compact viewport renders enabled quick command buttons & collapse aria-label
            let compactExpandedSt :: ClientState
                compactExpandedSt = withDev (\ d -> d
                    { displaySettings = setDisplayDevice
                        (d.displaySettings.device
                            { extQuickBarMode = ExtQuickBarExpanded
                            })
                        d.displaySettings
                    }) compactAutoSt
                compactExpandedFooter :: Text
                compactExpandedFooter = extractStatusBar (renderHtml compactExpandedSt)
                (activeToggleSlice, activeActionsSlice) = Txt.breakOn "tt-ext-bar-actions" compactExpandedFooter
            compactExpandedFooter `shouldSatisfy` Txt.isInfixOf "tt-statusbar tt-statusbar-ext-expanded"
            compactExpandedFooter `shouldSatisfy` Txt.isInfixOf "tt-ext-bar tt-ext-bar-expanded"
            activeToggleSlice `shouldSatisfy` Txt.isInfixOf "tt-ext-bar-toggle"
            activeToggleSlice `shouldSatisfy` Txt.isInfixOf "aria-expanded=\"true\""
            activeToggleSlice `shouldSatisfy` Txt.isInfixOf "aria-label=\"拡張クイックバーを折りたたむ\""
            activeToggleSlice `shouldSatisfy` Txt.isInfixOf "▾"
            activeToggleSlice `shouldSatisfy` (not . Txt.isInfixOf "disabled")
            activeActionsSlice `shouldSatisfy` Txt.isInfixOf "tt-ext-bar-actions"
            activeActionsSlice `shouldSatisfy` Txt.isInfixOf "tt-ext-cmd-btn"
            activeActionsSlice `shouldSatisfy` (not . Txt.isInfixOf "disabled")
            activeActionsSlice `shouldSatisfy` Txt.isInfixOf "行末空白の除去"
            activeActionsSlice `shouldSatisfy` Txt.isInfixOf "Markdown 書式整形"
            activeActionsSlice `shouldSatisfy` Txt.isInfixOf "ルビ・傍点記法を統一"

            -- 3. Standard density on narrow viewport and wide desktop Auto both default to expanded
            let standardNarrowFooter :: Text
                standardNarrowFooter = extractStatusBar $ renderHtml $ withDev (\ d -> d
                    { displaySettings = setDisplayDevice (d.displaySettings.device { layoutDensity = DensityStandard }) d.displaySettings
                    }) compactAutoSt
                wideDesktopFooter :: Text
                wideDesktopFooter = extractStatusBar $ renderHtml $ withDev (\ d -> d
                    { isNarrowViewport  = False
                    , isCompactViewport = False
                    }) baseActive
            standardNarrowFooter `shouldSatisfy` Txt.isInfixOf "tt-statusbar tt-statusbar-ext-expanded"
            standardNarrowFooter `shouldSatisfy` Txt.isInfixOf "tt-ext-cmd-btn"
            wideDesktopFooter `shouldSatisfy` Txt.isInfixOf "tt-statusbar tt-statusbar-ext-expanded"
            wideDesktopFooter `shouldSatisfy` Txt.isInfixOf "tt-ext-cmd-btn"

            -- 4. Zero visible commands (no enabled extensions OR PlainText with only markdownOnly extension) hides bar & toggle
            let noExtFooter :: Text
                noExtFooter = extractStatusBar (renderHtml (withWs (\ ws -> ws { tools = ws.tools { extRuntime = ws.tools.extRuntime { enabledExtensions = Set.empty } } }) baseActive))
                plainMdOnlyFooter :: Text
                plainMdOnlyFooter = extractStatusBar $ renderHtml $
                    mapActiveEditor (\ ed -> ed { draft = withDraftFormat FormatPlainText ed.draft })
                        (withWs (\ ws -> ws { tools = ws.tools { extRuntime = ws.tools.extRuntime { enabledExtensions = Set.singleton (ExtensionId "markdown-formatter") } } }) baseActive)
            noExtFooter `shouldSatisfy` Txt.isInfixOf "tt-statusbar tt-statusbar-no-ext"
            noExtFooter `shouldSatisfy` (not . Txt.isInfixOf "tt-ext-bar-toggle")
            noExtFooter `shouldSatisfy` (not . Txt.isInfixOf "tt-ext-bar-actions")
            plainMdOnlyFooter `shouldSatisfy` Txt.isInfixOf "tt-statusbar tt-statusbar-no-ext"
            plainMdOnlyFooter `shouldSatisfy` (not . Txt.isInfixOf "tt-ext-bar-toggle")
            plainMdOnlyFooter `shouldSatisfy` (not . Txt.isInfixOf "tt-ext-bar-actions")

            -- 5. Trashed (read-only) document keeps toggle interactive while disabling command buttons
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleUtcTime) doc
                trashedExpandedFooter :: Text
                trashedExpandedFooter = extractStatusBar (renderHtml (mapActiveEditor (\ ed -> ed { selectedDoc = trashedDoc }) compactExpandedSt))
                (trashedToggleSlice, trashedActionsSlice) = Txt.breakOn "tt-ext-bar-actions" trashedExpandedFooter
            trashedToggleSlice `shouldSatisfy` Txt.isInfixOf "tt-ext-bar-toggle"
            trashedToggleSlice `shouldSatisfy` (not . Txt.isInfixOf "disabled")
            trashedActionsSlice `shouldSatisfy` Txt.isInfixOf "tt-ext-cmd-btn"
            trashedActionsSlice `shouldSatisfy` Txt.isInfixOf "disabled"

        it "supports M28 Phase 1: MobileToolbarPosition codecs, active predicate, persistence, and display settings UI" $ do
            -- 1. Legacy JSON without mobileToolbarPosition and invalid value fall back safely to ToolbarTop
            let legacyBase :: DisplaySettings
                legacyBase = defaultDisplaySettings
                    { synced = defaultSyncedDisplayPrefs
                        { theme    = ThemeDark
                        , fontSize = FontLarge
                        }
                    , device = defaultDeviceLayoutPrefs
                        { layoutDensity         = DensityCompact
                        , mdHelperCollapsed     = True
                        , extQuickBarMode       = ExtQuickBarExpanded
                        , mobileToolbarPosition = ToolbarTop
                        }
                    }
            decodeDisplaySettingsJson
                "{\"theme\":\"dark\",\"fontSize\":\"large\",\"layoutDensity\":\"compact\",\"mdHelperCollapsed\":true,\"extQuickBarMode\":\"expanded\"}"
                `shouldBe` legacyBase
            decodeDisplaySettingsJson
                "{\"theme\":\"dark\",\"fontSize\":\"large\",\"layoutDensity\":\"compact\",\"mdHelperCollapsed\":true,\"extQuickBarMode\":\"expanded\",\"mobileToolbarPosition\":\"unknown\"}"
                `shouldBe` legacyBase
            decodeDisplaySettingsJson "{\"mobileToolbarPosition\":\"top\"}"
                `shouldBe` setDisplayDevice (defaultDeviceLayoutPrefs { mobileToolbarPosition = ToolbarTop }) defaultDisplaySettings
            decodeDisplaySettingsJson "{\"mobileToolbarPosition\":\"bottom-right\"}"
                `shouldBe` setDisplayDevice (defaultDeviceLayoutPrefs { mobileToolbarPosition = ToolbarBottomRight }) defaultDisplaySettings
            decodeDisplaySettingsJson "{\"mobileToolbarPosition\":\"bottom-left\"}"
                `shouldBe` setDisplayDevice (defaultDeviceLayoutPrefs { mobileToolbarPosition = ToolbarBottomLeft }) defaultDisplaySettings
            encodeDisplaySettingsJson (setDisplayDevice (defaultDeviceLayoutPrefs { mobileToolbarPosition = ToolbarBottomRight }) defaultDisplaySettings)
                `shouldSatisfy` Txt.isInfixOf "\"mobileToolbarPosition\":\"bottom-right\""
            encodeDisplaySettingsJson (setDisplayDevice (defaultDeviceLayoutPrefs { mobileToolbarPosition = ToolbarBottomLeft }) defaultDisplaySettings)
                `shouldSatisfy` Txt.isInfixOf "\"mobileToolbarPosition\":\"bottom-left\""

            -- 2. Pure predicate isMobileBottomToolbarActive is True only on narrow/compact viewports when non-Top
            let baseSt :: ClientState
                baseSt = initialClientState bundledExtensions
                mkPosSt :: Bool -> Bool -> MobileToolbarPosition -> ClientState
                mkPosSt narrow compact pos = withDev (\ d -> d
                    { isNarrowViewport  = narrow
                    , isCompactViewport = compact
                    , displaySettings   = setDisplayDevice (defaultDeviceLayoutPrefs { mobileToolbarPosition = pos }) defaultDisplaySettings
                    }) baseSt
            isMobileBottomToolbarActive (mkPosSt False False ToolbarTop)         `shouldBe` False
            isMobileBottomToolbarActive (mkPosSt False False ToolbarBottomRight) `shouldBe` False
            isMobileBottomToolbarActive (mkPosSt False False ToolbarBottomLeft)  `shouldBe` False
            isMobileBottomToolbarActive (mkPosSt True  False ToolbarTop)         `shouldBe` False
            isMobileBottomToolbarActive (mkPosSt True  False ToolbarBottomRight) `shouldBe` True
            isMobileBottomToolbarActive (mkPosSt True  False ToolbarBottomLeft)  `shouldBe` True
            isMobileBottomToolbarActive (mkPosSt False True  ToolbarBottomRight) `shouldBe` True
            isMobileBottomToolbarActive (mkPosSt True  True  ToolbarBottomLeft)  `shouldBe` True

            -- 3. SetMobileToolbarPosition updates state, persists via saveDisplaySettings, and survives logout reset
            savedDsRef <- newIORef ([] :: [DisplaySettings])
            (baseEnv, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { saveDisplaySettings = \ ds -> modifyIORef' savedDsRef (<> [ds])
                        }
                    }
            authBase <- mkAuthenticatedState
            let st0 :: ClientState
                st0 = withDev (\ d -> d { isNarrowViewport = True }) $
                    withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalSettings SettingsTabDisplay) } }) authBase
            (stRight, _) <- runUpdateStep env (DisplayAct (SetMobileToolbarPosition ToolbarBottomRight)) st0
            stRight.device.displaySettings.device.mobileToolbarPosition `shouldBe` ToolbarBottomRight
            (stLeft, _) <- runUpdateStep env (DisplayAct (SetMobileToolbarPosition ToolbarBottomLeft)) stRight
            stLeft.device.displaySettings.device.mobileToolbarPosition `shouldBe` ToolbarBottomLeft
            (stTop, _) <- runUpdateStep env (DisplayAct (SetMobileToolbarPosition ToolbarTop)) stLeft
            stTop.device.displaySettings.device.mobileToolbarPosition `shouldBe` ToolbarTop
            savedDs <- readIORef savedDsRef
            map (\ ds -> ds.device.mobileToolbarPosition) savedDs `shouldBe` [ToolbarBottomRight, ToolbarBottomLeft, ToolbarTop]
            let stReset :: ClientState
                stReset = resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing stLeft
            stReset.device.displaySettings.device.mobileToolbarPosition `shouldBe` ToolbarBottomLeft

            -- 4. Rendered display settings bar exposes mobile-only group, concise labels, full aria-labels, and pressed state
            let renderSettingsHtml :: ClientState -> Text
                renderSettingsHtml st =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () st (viewClient jaMessages st)))
                rightHtml :: Text
                rightHtml = renderSettingsHtml stRight
            rightHtml `shouldSatisfy` Txt.isInfixOf "tt-display-setting-group tt-mobile-only"
            rightHtml `shouldSatisfy` Txt.isInfixOf "aria-label=\"操作バー\""
            rightHtml `shouldSatisfy` Txt.isInfixOf "aria-label=\"上部（標準）\""
            rightHtml `shouldSatisfy` Txt.isInfixOf "aria-label=\"下部（右手）\""
            rightHtml `shouldSatisfy` Txt.isInfixOf "aria-label=\"下部（左手）\""
            rightHtml `shouldSatisfy` Txt.isInfixOf ">上部<"
            rightHtml `shouldSatisfy` Txt.isInfixOf ">下・右<"
            rightHtml `shouldSatisfy` Txt.isInfixOf ">下・左<"
            rightHtml `shouldSatisfy` Txt.isInfixOf "aria-label=\"下部（右手）\" title=\"下部（右手）\" aria-pressed=\"true\""
            rightHtml `shouldSatisfy` Txt.isInfixOf "aria-label=\"上部（標準）\" title=\"上部（標準）\" aria-pressed=\"false\""

        it "supports M28 Phase 2: bottom fixed dock, mirrored toolbar grouping, accessory-ready guards, and desktop/top preservation" $ do
            doc <- mkSampleDocument "doc-m28-phase2" "片手操作テスト"
            authBase <- mkAuthenticatedState
            let renderHtml :: ClientState -> Text
                renderHtml st =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () st (viewClient jaMessages st)))

                narrowBase :: ClientState
                narrowBase = withDev (\ d -> d
                    { isNarrowViewport  = True
                    , isCompactViewport = True
                    }) $ withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneEditor } }) $
                    applyDocumentCreated jaMessages (Right doc) authBase

                bottomRightSt :: ClientState
                bottomRightSt = withDev (\ d -> d
                    { displaySettings = setDisplayDevice
                        (defaultDeviceLayoutPrefs
                            { mobileToolbarPosition = ToolbarBottomRight
                            , mdHelperCollapsed     = False
                            })
                        defaultDisplaySettings
                    }) narrowBase

                bottomRightHtml :: Text
                bottomRightHtml = renderHtml bottomRightSt
                (beforeDock, dockHtml) = Txt.breakOn "tt-editor-bottom-dock" bottomRightHtml

            -- 1. Narrow bottom-right splits .tt-editor-scroll and .tt-editor-bottom-dock inside .tt-editor-shell
            bottomRightHtml `shouldSatisfy` Txt.isInfixOf "tt-editor-shell tt-editor-shell-bottom tt-editor-shell-bottom-right tt-editor-shell-accessory-ready"
            beforeDock `shouldSatisfy` Txt.isInfixOf "tt-editor-scroll"
            beforeDock `shouldSatisfy` (not . Txt.isInfixOf "tt-md-helper-bar")
            dockHtml `shouldSatisfy` Txt.isInfixOf "tt-editor-bottom-dock tt-editor-bottom-dock-has-md-helper"
            dockHtml `shouldSatisfy` Txt.isInfixOf "tt-md-helper-bar"
            let (_, thumbAndNav) = Txt.breakOn "tt-toolbar-group tt-toolbar-group-thumb" dockHtml
                (thumbSlice, navSlice) = Txt.breakOn "tt-toolbar-group tt-toolbar-group-nav" thumbAndNav
            dockHtml `shouldSatisfy` Txt.isInfixOf "aria-label=\"一覧へ\""
            navSlice `shouldSatisfy` Txt.isInfixOf "tt-toolbar-group tt-toolbar-group-nav"
            navSlice `shouldSatisfy` Txt.isInfixOf "aria-label=\"その他\""
            navSlice `shouldSatisfy` (not . Txt.isInfixOf "tt-save-btn")
            thumbSlice `shouldSatisfy` Txt.isInfixOf "tt-toolbar-group tt-toolbar-group-thumb"
            thumbSlice `shouldSatisfy` Txt.isInfixOf "tt-undo-redo-pair"
            thumbSlice `shouldSatisfy` Txt.isInfixOf "aria-label=\"戻す\""
            thumbSlice `shouldSatisfy` Txt.isInfixOf "aria-label=\"やり直す\""
            thumbSlice `shouldSatisfy` Txt.isInfixOf "tt-save-btn\" aria-label=\"保存\" title=\"保存 (Ctrl+S)\" data-keep-editor-focus=\"true\""
            thumbSlice `shouldSatisfy` (not . Txt.isInfixOf "aria-label=\"一覧へ\"")

            -- 2. Narrow bottom-left sets bottom-left class and keeps accessory-ready
            let bottomLeftHtml :: Text
                bottomLeftHtml = renderHtml $ withDev (\ d -> d
                    { displaySettings = setDisplayDevice (d.displaySettings.device { mobileToolbarPosition = ToolbarBottomLeft }) d.displaySettings
                    }) bottomRightSt
            bottomLeftHtml `shouldSatisfy` Txt.isInfixOf "tt-editor-shell tt-editor-shell-bottom tt-editor-shell-bottom-left tt-editor-shell-accessory-ready"

            -- 3. Collapsed MD helper marks dock as md-collapsed and keeps toggle button inside thumb group for 1-tap re-expansion
            let collapsedHtml :: Text
                collapsedHtml = renderHtml $ withDev (\ d -> d
                    { displaySettings = setDisplayDevice (d.displaySettings.device { mdHelperCollapsed = True }) d.displaySettings
                    }) bottomRightSt
                (_, collapsedDock) = Txt.breakOn "tt-editor-bottom-dock" collapsedHtml
                (_, collapsedThumb) = Txt.breakOn "tt-toolbar-group-thumb" collapsedDock
                (collapsedToggleSlice, _) = Txt.breakOn "tt-undo-redo-pair" collapsedThumb
            collapsedDock `shouldSatisfy` Txt.isInfixOf "tt-editor-bottom-dock tt-editor-bottom-dock-md-collapsed"
            collapsedDock `shouldSatisfy` (not . Txt.isInfixOf "tt-editor-bottom-dock-has-md-helper")
            collapsedDock `shouldSatisfy` (not . Txt.isInfixOf "tt-md-helper-bar")
            collapsedToggleSlice `shouldSatisfy` Txt.isInfixOf "tt-md-helper-toggle-btn"
            collapsedToggleSlice `shouldSatisfy` Txt.isInfixOf "data-keep-editor-focus=\"true\""

            -- 4. Plain-text document stays accessory-ready for pinned Save/Undo/Redo without MD helper markers
            let plainHtml :: Text
                plainHtml = renderHtml $
                    mapActiveEditor (\ ed -> ed { draft = withDraftFormat FormatPlainText ed.draft }) bottomRightSt
            plainHtml `shouldSatisfy` Txt.isInfixOf "tt-editor-shell-accessory-ready"
            plainHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-editor-bottom-dock-has-md-helper")
            plainHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-editor-bottom-dock-md-collapsed")
            plainHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-md-helper-bar")

            -- 5. Non-editable / non-body contexts suppress tt-editor-shell-accessory-ready while keeping bottom dock intact
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleUtcTime) doc
                trashedBottomHtml :: Text
                trashedBottomHtml = renderHtml (mapActiveEditor (\ ed -> ed { selectedDoc = trashedDoc }) bottomRightSt)
                previewBottomHtml :: Text
                previewBottomHtml = renderHtml (withWs (\ ws -> ws { editor = ws.editor { editorViewMode = ModePreview } }) bottomRightSt)
                historyBottomHtml :: Text
                historyBottomHtml = renderHtml $ withWs (\ ws -> ws
                    { tools = ws.tools { revisionHistory = setRevisionHistoryOpen True emptyRevisionHistoryState }
                    }) bottomRightSt
            mapM_
                (\ html -> do
                    html `shouldSatisfy` Txt.isInfixOf "tt-editor-shell-bottom"
                    html `shouldSatisfy` (not . Txt.isInfixOf "tt-editor-shell-accessory-ready")
                )
                [trashedBottomHtml, previewBottomHtml, historyBottomHtml]
            let (_, trashedThumb) = Txt.breakOn "tt-toolbar-group-thumb" trashedBottomHtml
            trashedBottomHtml `shouldSatisfy` Txt.isInfixOf "tt-editor-toolbar-readonly"
            trashedThumb `shouldSatisfy` Txt.isInfixOf "aria-label=\"復元\""
            trashedThumb `shouldSatisfy` Txt.isInfixOf "aria-label=\"完全削除\""

            -- 6. Default ToolbarTop and wide desktop (>= 900px) with ToolbarBottomRight share the single DOM structure without tt-editor-shell-bottom (M78 RF-UI-04)
            let topNarrowHtml :: Text
                topNarrowHtml = renderHtml narrowBase
                wideDesktopHtml :: Text
                wideDesktopHtml = renderHtml $ withDev (\ d -> d
                    { isNarrowViewport  = False
                    , isCompactViewport = False
                    }) bottomRightSt
            mapM_
                (\ html -> do
                    html `shouldSatisfy` Txt.isInfixOf "tt-editor-scroll"
                    html `shouldSatisfy` Txt.isInfixOf "tt-editor-dock"
                    html `shouldSatisfy` Txt.isInfixOf "tt-toolbar-group-thumb"
                    html `shouldSatisfy` Txt.isInfixOf "tt-toolbar-group-nav"
                    html `shouldSatisfy` (not . Txt.isInfixOf "tt-editor-shell-bottom")
                    html `shouldSatisfy` (not . Txt.isInfixOf "tt-editor-shell-accessory-ready")
                )
                [topNarrowHtml, wideDesktopHtml]

        it "supports M11 Phase 3b: datalist autocomplete, bulk export, multi-file import, trash bulk ops, and per-user extension prefs" $ do
            -- 1. Pure codecs: buildBulkExportSpec, selected_many decode, UserExtensionPrefs JSON roundtrip
            doc1 <- mkSampleDocument "doc-bulk-1" "一括テスト1"
            doc2 <- mkSampleDocument "doc-bulk-2" "一括テスト2"
            let bulkSpec :: ExportSpec
                bulkSpec = buildBulkExportSpec sampleUtcTime [doc1, doc2]
            bulkSpec.fileName `shouldBe` "tamatsuzura-backup-2026-11-20.json"
            bulkSpec.mimeType `shouldBe` "application/json;charset=utf-8"
            bulkSpec.content `shouldSatisfy` Txt.isInfixOf "\"document_count\":2"
            bulkSpec.content `shouldSatisfy` Txt.isInfixOf "一括テスト1"

            let multiJson :: Text
                multiJson = "{\"status\":\"selected_many\",\"files\":[{\"fileName\":\"a.md\",\"content\":\"# A\"},{\"fileName\":\"b.txt\",\"content\":\"B\"}],\"errors\":[{\"code\":\"invalid_utf8\",\"message\":\"bad\"}]}"
            decodeFilePickResultJson multiJson `shouldBe`
                FilePickSelectedMany
                    [ ImportedFile "a.md" "# A"
                    , ImportedFile "b.txt" "B"
                    ]
                    [ ImportInvalidUtf8 "bad" ]

            uidAlice <- mkSampleUserId "user-alice"
            uidBob <- mkSampleUserId "user-bob"
            let extId1 :: ExtensionId
                extId1 = ExtensionId "markdown-formatter"
                samplePrefs :: UserExtensionPrefs
                samplePrefs = defaultUserExtensionPrefs
                    { enabledIds    = Set.singleton extId1
                    , commandParams = Map.singleton (extId1, CommandId "insert-toc") (Map.singleton "max_depth" "2")
                    }
                prefsJson :: Text
                prefsJson = encodeUserExtensionPrefsJson uidAlice samplePrefs
                wrappedPrefs :: Text
                wrappedPrefs = "{\"ok\":true,\"prefs\":" <> prefsJson <> "}"
            decodeUserExtensionPrefsJson wrappedPrefs `shouldBe` Right (Just samplePrefs)

            -- Legacy JSON without extensionParams/customShortcuts/keyboardMacros decodes cleanly with empty defaults
            let legacyPrefsJson :: Text
                legacyPrefsJson = "{\"ok\":true,\"prefs\":{\"ownerId\":\"user-alice\",\"enabledExtensions\":[\"markdown-formatter\"]}}"
            decodeUserExtensionPrefsJson legacyPrefsJson
                `shouldBe` Right (Just (defaultUserExtensionPrefs { enabledIds = Set.singleton extId1 }))

            -- 2. Per-user extension prefs persistence & cross-user guard
            authBase <- mkAuthenticatedState
            savedExtPrefsRef <- newIORef ([] :: [(UserId, UserExtensionPrefs)])
            let trashedDoc1 :: Document
                trashedDoc1 = withDocDeletedAt (Just sampleUtcTime) doc1
            (baseEnv, reqRef, _, _, _, exportedRef) <- mkFullMockClientEnv
                (\ req ->
                    case (req.method, req.url) of
                        (MethodGet, u) | Txt.isInfixOf "status=trashed" u ->
                            pure $ Right $ mkHttpResponse 200 $ LazyBS.toStrict $ Aeson.encode DocumentListResponse
                                { documents     = [toDocumentSummary trashedDoc1]
                                , total         = clampNonNegativeInt 1
                                , searchMatches = Map.empty
                                , nextCursor    = Nothing
                                }
                        (MethodGet, u) | u == "/api/documents" || Txt.isPrefixOf "/api/documents?" u ->
                            pure $ Right $ mkHttpResponse 200 $ LazyBS.toStrict $ Aeson.encode DocumentListResponse
                                { documents     = [toDocumentSummary doc1, toDocumentSummary doc2]
                                , total         = clampNonNegativeInt 2
                                , searchMatches = Map.empty
                                , nextCursor    = Nothing
                                }
                        (MethodGet, u) | Txt.isInfixOf "/api/documents/doc-bulk-1" u ->
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode doc1))))
                        (MethodGet, u) | Txt.isInfixOf "/api/documents/doc-bulk-2" u ->
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode doc2))))
                        (MethodPost, u) | Txt.isSuffixOf "/api/documents/batch-fetch" u ->
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode (BatchFetchDocumentsResponse [doc1, doc2] [] [])))))
                        (MethodPost, u) | Txt.isSuffixOf "/api/documents/batch" u ->
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode (DocumentBatchResponse [trashedDoc1.id] [])))))
                        (MethodPost, u) | Txt.isSuffixOf "/restore" u ->
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode doc1))))
                        (MethodDelete, u) | Txt.isSuffixOf "/permanent" u ->
                            pure (Right (mkHttpResponse 204 ""))
                        (MethodPost, u) | Txt.isSuffixOf "/api/documents" u ->
                            pure (Right (mkHttpResponse 201 (LazyBS.toStrict (Aeson.encode doc1))))
                        (MethodGet, u) | Txt.isInfixOf "/api/tags" u ->
                            pure (Right (mkHttpResponse 200 "{\"tags\":[]}"))
                        (MethodGet, u) | Txt.isInfixOf "/api/folders" u ->
                            pure (Right (mkHttpResponse 200 "{\"folders\":[]}"))
                        _ ->
                            pure (Right (mkHttpResponse 200 "{}"))
                )
                (pure (Right []))
                (pure FilePickCancelled)

            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { putUserExtensionPrefs = \ uid s -> modifyIORef' savedExtPrefsRef (<> [(uid, s)])
                        }
                    }

            -- ToggleExtensionEnabled persists for current user (including defaultEnabled=False "text-transform");
            -- UserExtensionPrefsLoaded ignores wrong user and strips unknown extension IDs
            let extDisabledDefault :: ExtensionId
                extDisabledDefault = ExtensionId "text-transform"
                extUnknown :: ExtensionId
                extUnknown = ExtensionId "unknown.ext"
            (sExt1, _) <- runActionQueue env [ExtensionAct (ToggleExtensionEnabled extDisabledDefault)] authBase
            wsExt1 <- expectWorkspace sExt1
            Set.member extDisabledDefault wsExt1.tools.extRuntime.enabledExtensions `shouldBe` True
            savedExt <- readIORef savedExtPrefsRef
            savedExt `shouldBe`
                [ ( uidAlice
                  , UserExtensionPrefs
                        { enabledIds        = wsExt1.tools.extRuntime.enabledExtensions
                        , commandParams     = Map.empty
                        , customShortcuts   = Map.empty
                        , keyboardMacros    = defaultMacroStore
                        , writingGoals      = Map.empty
                        , savedSearches     = []
                        , pinnedQuickCommands = Nothing
                        , saveHookCommands    = []
                        , syncedDisplay     = Nothing
                        , prefsVersion      = 0
                        , prefsDirty        = True
                        , lastSyncedPayload = Nothing
                        }
                  )
                ]

            -- UpdateExtensionParam persists extensionParams per user
            let tocKey :: (ExtensionId, CommandId)
                tocKey = (extId1, CommandId "insert-toc")
            (sExtParam, _) <- runActionQueue env [ExtensionAct (UpdateExtensionParam extId1 (CommandId "insert-toc") "max_depth" "2")] sExt1
            wsExtParam <- expectWorkspace sExtParam
            Map.lookup tocKey wsExtParam.tools.extRuntime.extensionParams `shouldBe` Just (Map.singleton "max_depth" "2")
            savedAfterParam <- readIORef savedExtPrefsRef
            length savedAfterParam `shouldBe` 2
            case reverse savedAfterParam of
                ((u, prefs) : _) -> do
                    u `shouldBe` uidAlice
                    prefs.commandParams `shouldBe` Map.singleton tocKey (Map.singleton "max_depth" "2")
                [] -> expectationFailure "Expected persisted extensionParams"

            (sExtWrongUser, _) <- runActionQueue env [PrefsSyncAct (UserExtensionPrefsLoaded (mkSessionSeq 1) wsExt1.account.prefsSync.userPrefsMutationSeq uidBob (Right (Just (defaultUserExtensionPrefs { enabledIds = Set.singleton extId1 }))))] sExt1
            wsExtWrongUser <- expectWorkspace sExtWrongUser
            wsExtWrongUser.tools.extRuntime.enabledExtensions `shouldBe` wsExt1.tools.extRuntime.enabledExtensions

            let unknownCmdKey :: (ExtensionId, CommandId)
                unknownCmdKey = (extUnknown, CommandId "nope")
                loadedPrefsWithUnknown :: UserExtensionPrefs
                loadedPrefsWithUnknown = defaultUserExtensionPrefs
                    { enabledIds    = Set.fromList [extDisabledDefault, extUnknown]
                    , commandParams = Map.fromList
                        [ (tocKey, Map.singleton "max_depth" "4")
                        , (unknownCmdKey, Map.singleton "k" "v")
                        ]
                    }
            wsAuthBase <- expectWorkspace authBase
            (sExtLoaded, _) <- runActionQueue env
                [ PrefsSyncAct (UserExtensionPrefsLoaded (mkSessionSeq 1) wsAuthBase.account.prefsSync.userPrefsMutationSeq uidAlice (Right (Just loadedPrefsWithUnknown))) ]
                authBase
            wsExtLoaded <- expectWorkspace sExtLoaded
            wsExtLoaded.tools.extRuntime.enabledExtensions `shouldBe` Set.singleton extDisabledDefault
            wsExtLoaded.tools.extRuntime.extensionParams `shouldBe` Map.singleton tocKey (Map.singleton "max_depth" "4")

            -- 3. Bulk export online & in ModeOffline (including 0-doc export)
            (sBulkExp, _) <- runActionQueue env [BackupZipAct RequestBulkExport] authBase
            wsField (.transfer.bulkExport.isBulkExporting) sBulkExp `shouldBe` Just False
            statusNoticeMessage sBulkExp `shouldBe` Just "全 2 件の文書をバックアップへエクスポートしました。"
            exportedSpecs <- readIORef exportedRef
            length exportedSpecs `shouldBe` 1

            sampleSession <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            let offlineCachedBase :: ClientState
                offlineCachedBase = resetWorkspaceForOfflineCached sampleSession.user Nothing authBase
                offlineCachedWithDoc :: ClientState
                offlineCachedWithDoc = withWs (\ ws -> ws
                    { cache = ws.cache { cachedDocLru = lruCacheSingleton doc1.id (CachedDocument uidAlice doc1 sampleUtcTime) }
                    }) offlineCachedBase
            (sBulkOfflineEmpty, _) <- runActionQueue env [BackupZipAct RequestBulkExport] offlineCachedBase
            wsField (.transfer.bulkExport.isBulkExporting) sBulkOfflineEmpty `shouldBe` Just False
            statusNoticeMessage sBulkOfflineEmpty `shouldBe` Just jaMessages.noticeBulkExportEmpty
            (sBulkOffline, _) <- runActionQueue env [BackupZipAct RequestBulkExport] offlineCachedWithDoc
            wsField (.transfer.bulkExport.isBulkExporting) sBulkOffline `shouldBe` Just False
            statusNoticeMessage sBulkOffline `shouldBe` Just "全 1 件の文書をバックアップへエクスポートしました。"

            -- 4. Multi-file import (all-success, partial failure, and all-error)
            (sMultiImp, _) <- runActionQueue env
                [ BackupZipAct (ImportFilePicked (FilePickSelectedMany [ImportedFile "a.md" "# A", ImportedFile "b.txt" "B"] [])) ]
                authBase
            wsField (.list.isImportingDocument) sMultiImp `shouldBe` Just False
            statusNoticeMessage sMultiImp `shouldBe` Just "2 件のファイルをインポートしました。"

            (sMultiPartial, _) <- runActionQueue env
                [ BackupZipAct (ImportFilePicked (FilePickSelectedMany [ImportedFile "a.md" "# A"] [ImportInvalidUtf8 "bad"])) ]
                authBase
            wsField (.list.isImportingDocument) sMultiPartial `shouldBe` Just False
            statusNoticeMessage sMultiPartial `shouldSatisfy` maybe False (Txt.isInfixOf "1 件失敗")

            (sMultiAllFail, _) <- runActionQueue env
                [ BackupZipAct (ImportFilePicked (FilePickSelectedMany [] [ImportInvalidUtf8 "bad"])) ]
                authBase
            wsField (.list.isImportingDocument) sMultiAllFail `shouldBe` Just False
            sMultiAllFail.device.lastError `shouldSatisfy` isJust

            -- 5. Trash bulk restore & empty trash with activeEditor = Just (mkCleanActiveEditor trashedDoc1) (verifies CmdResetEditor & store cleanup)
            deletedPendingRef <- newIORef ([] :: [DocumentId])
            deletedConflictRef <- newIORef ([] :: [DocumentId])
            let envWithDelTracking :: ClientEnv
                envWithDelTracking = env
                    { offlineStore = env.offlineStore
                        { deletePendingSave  = \ _ did -> modifyIORef' deletedPendingRef (<> [did])
                        , deleteSyncConflict = \ _ did -> modifyIORef' deletedConflictRef (<> [did])
                        }
                    }
                trashedListState :: ClientState
                trashedListState = withWs (\ ws -> ws
                    { list   = ws.list
                        { filterState       = withFilterStatus StatusTrashed defaultFilterState
                        , documentSummaries = [toDocumentSummary trashedDoc1]
                        , totalDocuments    = 1
                        }
                    , editor = ws.editor { activeEditor = Just (mkCleanActiveEditor trashedDoc1) }
                    }) authBase
            (sRestoredAll, _) <- runActionQueue envWithDelTracking [DocumentsAct RequestRestoreAllTrash] trashedListState
            wsField (.transfer.bulkTrash.isBulkTrashMutating) sRestoredAll `shouldBe` Just False
            selectedDocumentMaybe sRestoredAll `shouldBe` Nothing
            statusNoticeMessage sRestoredAll `shouldBe` Just "1 件の文書をゴミ箱から復元しました。"

            (sConfirmEmpty, _) <- runActionQueue envWithDelTracking [DocumentsAct RequestEmptyTrash] trashedListState
            isConfirmEmptyTrashOpen sConfirmEmpty `shouldBe` True
            let emptyModalHtml :: Text
                emptyModalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sConfirmEmpty (viewClient jaMessages sConfirmEmpty)))
            emptyModalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmEmptyTrashTitle
            emptyModalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionRestoreAllTrash

            writeIORef reqRef []
            (sEmptied, _) <- runActionQueue envWithDelTracking [DocumentsAct ConfirmEmptyTrash] sConfirmEmpty
            isConfirmEmptyTrashOpen sEmptied `shouldBe` False
            wsField (.transfer.bulkTrash.isBulkTrashMutating) sEmptied `shouldBe` Just False
            selectedDocumentMaybe sEmptied `shouldBe` Nothing
            statusNoticeMessage sEmptied `shouldBe` Just "1 件の文書を完全に削除しました。"
            readIORef deletedPendingRef `shouldReturn` [trashedDoc1.id]
            readIORef deletedConflictRef `shouldReturn` [trashedDoc1.id]

            -- 6. Folder & Tag inline suggestion chips in View (M35 replaced <datalist>)
            sampleFolder <- expectRight (mkFolderPath "work/notes")
            sampleTag <- expectRight (mkTag "メモ")
            let metaState :: ClientState
                metaState = withWs (\ ws -> ws
                    { organize = ws.organize
                        { availableFolders = [sampleFolder]
                        , availableTags    = [sampleTag]
                        }
                    , ui       = ws.ui { inspectorTab = Just InspectorOrganize }
                    }) (applyDocumentCreated jaMessages (Right doc1) authBase)
                metaHtml :: Text
                metaHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () metaState (viewClient jaMessages metaState)))
            metaHtml `shouldSatisfy` Txt.isInfixOf "tt-folder-suggestions"
            metaHtml `shouldSatisfy` Txt.isInfixOf "tt-tag-suggestions"
            metaHtml `shouldSatisfy` (not . Txt.isInfixOf "<datalist")
            metaHtml `shouldSatisfy` Txt.isInfixOf "work/notes"
            metaHtml `shouldSatisfy` Txt.isInfixOf "#メモ"
            metaHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.actionBackupImportUnified
            formatApiClientError jaMessages (ClientApiError 404 (mkApiError ErrNotFound "missing" Nothing))
                `shouldBe` jaMessages.errNotFoundMessage
            formatValidationError jaMessages (DocumentValError TitleContainsControlChar)
                `shouldSatisfy` Txt.isInfixOf jaMessages.errValidationPrefix
            formatSearchMatchCounter jaMessages emptySearchPanelState `shouldBe` ""
            formatSearchMatchCounter jaMessages (mkTestSearchPanel "abc" 0 0 Nothing)
                `shouldBe` jaMessages.searchNoMatches
            formatSearchMatchCounter jaMessages (mkTestSearchPanel "abc" 5 2 Nothing)
                `shouldBe` "2 / 5件"
            formatSearchMatchCounter jaMessages (mkTestSearchPanel "[" 0 0 (Just "bad"))
                `shouldBe` jaMessages.searchInvalidRegex

        it "renders mobile-first Japanese Miso view HTML for editor, preview, search panel, and modals" $ do
            doc <- mkSampleDocument "doc-view-1" "設計メモ"
            authBase <- mkAuthenticatedState
            let onlineState :: ClientState
                onlineState = withWs (\ ws -> ws
                    { editor = ws.editor
                        { editorViewMode = ModeSplit
                        , searchPanel    = SearchPanelState
                        { isOpen        = True
                        , showReplace   = True
                        , query         = "見出し"
                        , replacement   = ""
                        , caseSensitive = False
                        , wholeWord     = False
                        , useRegex      = False
                        , matchCount    = 1
                        , activeMatch   = 1
                        , matchCapped   = False
                        , regexError    = Nothing
                        }
                        }
                    , ui     = ws.ui
                        { inspectorTab  = Just InspectorOrganize
                        , activeConfirm = Just (DlgPendingNav NavReturnToList)
                        }
                    }) (applyDocumentCreated jaMessages (Right doc)
                        (applyHealthResult jaMessages (Right healthOk) authBase))

                onlineHtml :: Text
                onlineHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () onlineState (viewClient jaMessages onlineState)))

                permState :: ClientState
                permState = withWs (\ ws -> ws { ui = ws.ui { activeConfirm = Just (DlgPermanentDelete doc.id) } }) onlineState

                permConfirmHtml :: Text
                permConfirmHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () permState (viewClient jaMessages permState)))

                errState :: ClientState
                errState = applyHealthResult jaMessages (Left (ClientNetworkError "offline")) onlineState

                errHtml :: Text
                errHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () errState (viewClient jaMessages errState)))

            onlineHtml `shouldSatisfy` Txt.isInfixOf jaMessages.appTitle
            onlineHtml `shouldSatisfy` Txt.isInfixOf jaMessages.statusOnline
            onlineHtml `shouldSatisfy` Txt.isInfixOf "設計メモ"
            onlineHtml `shouldSatisfy` Txt.isInfixOf "<tt-codemirror-editor"
            -- Miso 1.15 の Keyed VDOM (MP.key_) 付与時は SSR (toHtmlWith) が属性末尾に 1 スペースを出力する
            onlineHtml `shouldSatisfy` Txt.isInfixOf "<h1 id=\"tt-md-h-見出し\" data-source-line=\"1\" data-source-line-end=\"1\" >見出し</h1>"
            onlineHtml `shouldSatisfy` Txt.isInfixOf jaMessages.searchReplaceAllLabel
            onlineHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmUnsavedTitle
            permConfirmHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmPermanentDelTitle
            errHtml `shouldSatisfy` Txt.isInfixOf jaMessages.statusError
            errHtml `shouldSatisfy` Txt.isInfixOf jaMessages.errNetworkPrefix

            -- Ensure selected <option> stays rendered even when selected folder/tag is absent from available lists
            missingFolder <- expectRight (mkFolderPath "archived/dir")
            missingTag <- expectRight (mkTag "保留")
            let plainFilteredState :: ClientState
                plainFilteredState =
                    mapActiveEditor (\ ed -> ed { draft = withDraftFormat FormatPlainText ed.draft })
                        (withWs (\ ws -> ws
                            { list     = ws.list
                                { filterState = defaultFilterState
                                { folderSelection = FolderSelectPath missingFolder
                                , tagSelection    = mkTagsFilter [missingTag]
                                }
                                }
                            , organize = ws.organize
                                { availableFolders = []
                                , availableTags    = []
                                }
                            }) onlineState)
                plainHtml :: Text
                plainHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () plainFilteredState (viewClient jaMessages plainFilteredState)))
            plainHtml `shouldSatisfy` Txt.isInfixOf "archived/dir"
            plainHtml `shouldSatisfy` Txt.isInfixOf "#保留"
            plainHtml `shouldSatisfy` Txt.isInfixOf "value=\"plain_text\" selected"

        it "renders draft badges, recovery/stale/orphaned banners, sync status, and export/import buttons" $ do
            doc <- mkSampleDocument "doc-view-draft" "ドラフト表示テスト"
            otherId <- expectRight (mkDocumentId "doc-orphan")
            authBase <- mkAuthenticatedState
            uid <- mkSampleUserId "user-alice"
            let sd :: StoredDraft
                sd = toStoredDraft uid doc (withDraftBody (DocumentBody "ローカル変更") (draftFromDocument doc)) sampleLaterUtcTime

                orphanSd :: StoredDraft
                orphanSd = StoredDraft
                    { docId         = otherId
                    , ownerId       = Just uid
                    , titleInput    = "消えた文書"
                    , body          = DocumentBody "救出本文"
                    , format        = FormatMarkdown
                    , folderInput   = ""
                    , tagsInput     = ""
                    , baseUpdatedAt = sampleUtcTime
                    , savedAt       = sampleLaterUtcTime
                    }

                restoredState :: ClientState
                restoredState = withEditorDocAndDraft doc (editorDraftFromStored sd)
                    (withWs (\ ws -> ws
                        { list   = ws.list
                            { documentSummaries = [toDocumentSummary doc]
                            , totalDocuments    = 1
                            }
                        , drafts = ws.drafts
                            { storedDrafts       = Map.singleton doc.id sd
                            , draftSyncState     = DraftSyncSaved sampleLaterUtcTime
                            , restoredDraftDocId = Just doc.id
                            , orphanedDrafts     = Map.singleton orphanSd.docId orphanSd
                            }
                        }) authBase)

                restoredHtml :: Text
                restoredHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () restoredState (viewClient jaMessages restoredState)))

                staleState :: ClientState
                staleState = withWs (\ ws -> ws
                    { drafts = ws.drafts
                        { restoredDraftDocId = Nothing
                        , staleDraftPrompt   = Just sd
                        }
                    }) restoredState

                staleHtml :: Text
                staleHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () staleState (viewClient jaMessages staleState)))
            restoredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionImport
            restoredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionExport
            restoredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.badgeHasDraft
            restoredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.draftStateSaved
            restoredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.draftRestoredBanner
            restoredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.draftOrphanedBanner
            restoredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionRecoverOrphanDraft
            staleHtml `shouldSatisfy` Txt.isInfixOf jaMessages.draftStaleBanner
            staleHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionApplyDraft


    describe "M19 Phase 2: large-doc metadata save, O(N) Markdown inline parser, VDOM pagination/folding, and streaming bulk export" $ do
        it "encodes metadata-only draft JSON without body and routes metadata edits through scheduleSaveDraftMeta" $ do
            authState0 <- mkAuthenticatedState
            uid <- mkSampleUserId "user-alice"
            docId <- expectRight (mkDocumentId "doc-meta-large")
            docTitle <- expectRight (mkDocumentTitle "元タイトル")
            let doc :: Document
                doc = Document
                    { summary = DocumentSummary
                        { id        = docId
                        , title     = docTitle
                        , format    = FormatMarkdown
                        , folder    = Nothing
                        , tags      = emptyTagSet
                        , lifecycle = DocActive False
                        , revision  = initialRevisionNumber
                        , createdAt = sampleUtcTime
                        , updatedAt = sampleUtcTime
                        }
                    , body = DocumentBody (Txt.replicate 2000 "長い本文テキスト\n")
                    }
                sd :: StoredDraft
                sd = toStoredDraft uid doc (draftFromDocument doc) sampleUtcTime
                metaJson :: Text
                metaJson = encodeStoredDraftMetaJson sd
            metaJson `shouldSatisfy` (not . Txt.isInfixOf "\"body\"")
            metaJson `shouldSatisfy` Txt.isInfixOf "\"titleInput\":\"元タイトル\""

            metaCallsRef <- newIORef (0 :: Int)
            fullCallsRef <- newIORef (0 :: Int)
            (envBase, _, _, _, _, _) <- mkFullMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}"))) (pure (Right [])) (pure FilePickCancelled)
            let envSplit :: ClientEnv
                envSplit = envBase
                    { draftStorage = envBase.draftStorage
                        { scheduleSaveDraft     = \ _ -> modifyIORef' fullCallsRef (+ 1)
                        , scheduleSaveDraftMeta = \ _ -> modifyIORef' metaCallsRef (+ 1)
                        }
                    }
                sInit :: ClientState
                sInit = withEditorDoc doc authState0
            (s1, _) <- runActionQueue envSplit [DocumentsAct (UpdateDraftTitle "新タイトル"), DocumentsAct (UpdateDraftFolder "notes"), DocumentsAct (UpdateDraftTags "tag1")] sInit
            isActiveMetaDirty s1 `shouldBe` True
            readIORef metaCallsRef >>= (`shouldBe` 3)
            readIORef fullCallsRef >>= (`shouldBe` 0)

        it "handles adversarial unclosed backticks, delimiters, brackets, and angle brackets in linear time without dropping valid links" $ do
            let manyTicks :: Text
                manyTicks = Txt.concat ["a" <> Txt.replicate k "`" | k <- [1 :: Int .. 80]]
                manyStars :: Text
                manyStars = Txt.replicate 1500 "* a "
                manyOpenBrackets :: Text
                manyOpenBrackets = Txt.replicate 1500 "[" <> "tail"
                manyNestedBrackets :: Text
                manyNestedBrackets = Txt.replicate 1500 "[" <> "a](https://example.com)"
                manyAngles :: Text
                manyAngles = Txt.replicate 3000 "<"
                nestedLinks :: Text
                nestedLinks = Txt.replicate 200 "[" <> "x](https://example.com)" <> Txt.replicate 199 "](https://example.com)"
            parseInlines manyTicks `shouldBe` [InlineText manyTicks]
            parseInlines manyStars `shouldBe` [InlineText manyStars]
            parseInlines manyOpenBrackets `shouldBe` [InlineText manyOpenBrackets]
            parseInlines manyAngles `shouldBe` [InlineText manyAngles]
            -- Trailing valid link after many unclosed '[' MUST still parse as InlineLink (no false negatives)
            [() | InlineLink{} <- parseInlines manyNestedBrackets] `shouldSatisfy` (not . null)
            -- Nested links stay linear and produce valid output
            parseInlines nestedLinks `shouldSatisfy` (not . null)
            parseInlines "**bold *nested*** and `code` and [link](https://example.com)" `shouldSatisfy` (not . null)

        it "folds long MergeClean regions, cycles JumpToNextUnresolvedConflict, and expands preview/revision/diff limits" $ do
            authState0 <- mkAuthenticatedState
            uid <- mkSampleUserId "user-alice"
            docId <- expectRight (mkDocumentId "doc-merge-fold")
            docTitle <- expectRight (mkDocumentTitle "タイトル")
            let cleanBlock :: [Text]
                cleanBlock = map (\ i -> "line-" <> Txt.pack (show i) <> "\n") [1 :: Int .. 20]
                cb0 :: ConflictBlock
                cb0 = ConflictBlock zeroConflictIndex ["b0\n"] ["o0\n"] ["t0\n"]
                cb1 :: ConflictBlock
                cb1 = ConflictBlock (nextConflictIndex zeroConflictIndex) ["b1\n"] ["o1\n"] ["t1\n"]
                outcome :: MergeOutcome
                outcome = MergeOutcome
                    { regions = [MergeClean cleanBlock, MergeConflict cb0, MergeClean cleanBlock, MergeConflict cb1]
                    }
                docSrv :: Document
                docSrv = Document
                    { summary = DocumentSummary
                        { id        = docId
                        , title     = docTitle
                        , format    = FormatMarkdown
                        , folder    = Nothing
                        , tags      = emptyTagSet
                        , lifecycle = DocActive False
                        , revision  = initialRevisionNumber
                        , createdAt = sampleUtcTime
                        , updatedAt = sampleUtcTime
                        }
                    , body = DocumentBody "body"
                    }
                ps :: PendingSyncSave
                ps = PendingSyncSave
                    { docId         = docSrv.id
                    , ownerId       = uid
                    , isLocalCreate = False
                    , title         = docSrv.title
                    , body          = docSrv.body
                    , format        = docSrv.format
                    , folder        = docSrv.folder
                    , tags          = docSrv.tags
                    , isPinned      = Nothing
                    , baseRevision  = docSrv.revision
                    , baseUpdatedAt = Just docSrv.updatedAt
                    , baseMetadata  = Nothing
                    , queuedAt      = sampleLaterUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                ms :: MergeSession
                ms = MergeSession
                    { docId                 = docSrv.id
                    , baseRevision          = docSrv.revision
                    , baseTitle             = docSrv.title
                    , baseFormat            = docSrv.format
                    , serverDocument        = docSrv
                    , localSave             = ps
                    , baseBody              = docSrv.body
                    , mergeOutcome          = outcome
                    , choices               = Map.empty
                    , metadataChoices       = Map.empty
                    , isSavingMerge         = False
                    , isSavingAsNew         = False
                    , expandedCleanRegions  = Set.empty
                    , lastJumpedConflictIdx = Nothing
                    , activeConflictIdx     = Just zeroConflictIndex
                    , mergeViewTab          = MergeTabResolve
                    , compareBaseline       = MergeCompareOursVsTheirs
                    , previewBaseline       = MergePreviewVsServer
                    , previewDiffLineLimit  = defaultDiffLineLimit
                    }
                sMerge :: ClientState
                sMerge = withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalConflictMerge (MergeReady ms)) } }) authState0
            (env0, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            let htmlFolded :: Text
                htmlFolded = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sMerge (viewClient jaMessages sMerge)))
            htmlFolded `shouldSatisfy` Txt.isInfixOf (jaMessages.mergeCleanFoldedPrefix <> "14" <> jaMessages.mergeCleanFoldedSuffix)
            htmlFolded `shouldSatisfy` Txt.isInfixOf jaMessages.mergeActionNextConflict

            (sExp, _) <- runActionQueue env0 [DraftCenterMergeAct (ToggleMergeCleanRegion 0)] sMerge
            case conflictMergeMaybe sExp of
                Just (MergeReady msExp) -> Set.member 0 msExp.expandedCleanRegions `shouldBe` True
                other -> expectationFailure ("Expected MergeReady, got: " <> show other)
            (sJump1, _) <- runActionQueue env0 [DraftCenterMergeAct JumpToNextUnresolvedConflict] sExp
            (sJump2, _) <- runActionQueue env0 [DraftCenterMergeAct JumpToNextUnresolvedConflict] sJump1
            (sJump3, _) <- runActionQueue env0 [DraftCenterMergeAct JumpToNextUnresolvedConflict] sJump2
            case (conflictMergeMaybe sJump1, conflictMergeMaybe sJump2, conflictMergeMaybe sJump3) of
                (Just (MergeReady m1), Just (MergeReady m2), Just (MergeReady m3)) -> do
                    m1.lastJumpedConflictIdx `shouldBe` Just zeroConflictIndex
                    m2.lastJumpedConflictIdx `shouldBe` Just (nextConflictIndex zeroConflictIndex)
                    m3.lastJumpedConflictIdx `shouldBe` Just zeroConflictIndex
                _ -> expectationFailure "Expected MergeReady for jump sequence"

            (sExpanded, _) <- runActionQueue env0
                [ EditorAct (ExpandPreviewBlocks False)
                , RevisionDiffAct (ExpandRevisionBody False)
                , RevisionDiffAct (ExpandRevisionDiff False)
                ]
                sMerge
            wsExpanded <- expectWorkspace sExpanded
            wsExpanded.editor.previewCache.previewRenderLimit `shouldBe` (defaultPreviewRenderLimit * 2)
            wsExpanded.tools.revisionHistory.bodyDisplayLimit `shouldBe` (defaultRevBodyDisplayLimit * 2)
            wsExpanded.tools.revisionHistory.diffLineLimit `shouldBe` (defaultDiffLineLimit * 2)

            (sAllExpanded, _) <- runActionQueue env0
                [ EditorAct (ExpandPreviewBlocks True)
                , RevisionDiffAct (ExpandRevisionBody True)
                , RevisionDiffAct (ExpandRevisionDiff True)
                ]
                sExpanded
            wsAllExpanded <- expectWorkspace sAllExpanded
            wsAllExpanded.editor.previewCache.previewRenderLimit `shouldBe` maxBound
            wsAllExpanded.tools.revisionHistory.bodyDisplayLimit `shouldBe` maxBound
            wsAllExpanded.tools.revisionHistory.diffLineLimit `shouldBe` maxBound

            -- CancelBulkExport and 401 session expiry both invoke abortBulkExport on active handle
            abortedRef <- newIORef ([] :: [JsHandle BulkStreamTag])
            let envAbort :: ClientEnv
                envAbort = env0
                    { fileTransfer = env0.fileTransfer
                        { abortBulkExport = \ h -> modifyIORef' abortedRef (<> [h])
                        }
                    }
                sExporting :: ClientState
                sExporting = withWs (\ ws -> ws
                    { transfer = ws.transfer
                        { bulkExport = ws.transfer.bulkExport { isBulkExporting = True, bulkExportHandle = Just (mkJsHandle 42) }
                        }
                    }) authState0
            (sCancelled, _) <- runActionQueue envAbort [BackupZipAct CancelBulkExport] sExporting
            wsField (.transfer.bulkExport.bulkExportHandle) sCancelled `shouldBe` Just Nothing
            readIORef abortedRef >>= (`shouldBe` [mkJsHandle 42])
            let sExpiring :: ClientState
                sExpiring = withWs (\ ws -> ws
                    { transfer = ws.transfer
                        { bulkExport     = ws.transfer.bulkExport { isBulkExporting = True, bulkExportHandle = Just (mkJsHandle 99) }
                        , activeBatchJob = Just (JobBulkExportOnline (BulkExportOnlineJob (mkReqSeq 0) 0 1 (BulkOnlineStreaming (mkJsHandle 99) [] [])))
                        }
                    }) authState0
            (sExpired, _) <- runActionQueue envAbort [BackupZipAct (BulkExportDocLoaded (mkSessionSeq 1) (mkReqSeq 0) (Left (ClientApiError 401 (mkApiError ErrUnauthorized "expired" Nothing))))] sExpiring
            isUnauthenticatedSession sExpired `shouldBe` True
            workspaceMaybe sExpired `shouldBe` Nothing
            readIORef abortedRef >>= (`shouldBe` [mkJsHandle 42, mkJsHandle 99])

        it "streams bulk export JSON with pendingSaves overlaid and local-* documents included" $ do
            decodeBulkBeginJson "{\"ok\":true,\"handle\":7}" `shouldBe` Right 7
            decodeBulkBeginJson "{\"ok\":false,\"error\":\"boom\"}" `shouldBe` Left "boom"

            authState0 <- mkAuthenticatedState
            uid <- mkSampleUserId "user-alice"
            srvId <- expectRight (mkDocumentId "doc-bulk-srv")
            srvTitle <- expectRight (mkDocumentTitle "サーバ旧題")
            pendingTitle <- expectRight (mkDocumentTitle "未同期新題")
            localId <- expectRight (mkDocumentId "local-unsynced-1")
            localTitle <- expectRight (mkDocumentTitle "ローカル新規文書")
            let srvDoc :: Document
                srvDoc = Document
                    { summary = DocumentSummary
                        { id        = srvId
                        , title     = srvTitle
                        , format    = FormatMarkdown
                        , folder    = Nothing
                        , tags      = emptyTagSet
                        , lifecycle = DocActive False
                        , revision  = initialRevisionNumber
                        , createdAt = sampleUtcTime
                        , updatedAt = sampleUtcTime
                        }
                    , body = DocumentBody "server-old-body"
                    }
                pendingOverlay :: PendingSyncSave
                pendingOverlay = PendingSyncSave
                    { docId         = srvDoc.id
                    , ownerId       = uid
                    , isLocalCreate = False
                    , title         = pendingTitle
                    , body          = DocumentBody "unsynced-updated-body"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = srvDoc.revision
                    , baseUpdatedAt = Just srvDoc.updatedAt
                    , baseMetadata  = Nothing
                    , queuedAt      = sampleLaterUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                pendingLocal :: PendingSyncSave
                pendingLocal = PendingSyncSave
                    { docId         = localId
                    , ownerId       = uid
                    , isLocalCreate = True
                    , title         = localTitle
                    , body          = DocumentBody "local-only-body"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = initialRevisionNumber
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , queuedAt      = sampleLaterUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                pendingMap :: Map.Map DocumentId PendingSyncSave
                pendingMap = Map.fromList [(srvDoc.id, pendingOverlay), (localId, pendingLocal)]
                mergedDocs :: [Document]
                mergedDocs = applyPendingSavesToBulkDocs uid pendingMap [srvDoc]
            length mergedDocs `shouldBe` 2
            any (\ d -> d.id == srvDoc.id && d.body == DocumentBody "unsynced-updated-body") mergedDocs `shouldBe` True
            any (\ d -> d.id == localId && d.body == DocumentBody "local-only-body") mergedDocs `shouldBe` True

            let pageResp :: DocumentListResponse
                pageResp = mkDocumentListResponse [toDocumentSummary srvDoc] 1
            (envBulk, _, _, _, _, exportsRef) <-
                mkFullMockClientEnv
                    (\ req ->
                        if Txt.isInfixOf "/api/documents?" req.url
                            then pure (Right (mkHttpResponse 200 (encodeStrict pageResp)))
                            else if Txt.isSuffixOf "/api/documents/batch-fetch" req.url
                                then pure (Right (mkHttpResponse 200 (encodeStrict (BatchFetchDocumentsResponse [srvDoc] [] []))))
                                else pure (Right (mkHttpResponse 200 (encodeStrict srvDoc)))
                    )
                    (pure (Right []))
                    (pure FilePickCancelled)
            let sBulk :: ClientState
                sBulk = withWs (\ ws -> ws { sync = ws.sync { pendingSaves = pendingMap } }) authState0
            (sDone, _) <- runActionQueue envBulk [BackupZipAct RequestBulkExport] sBulk
            wsField (.transfer.bulkExport.isBulkExporting) sDone `shouldBe` Just False
            sDone.device.lastError `shouldBe` Nothing
            exports <- readIORef exportsRef
            case exports of
                [exportedSpec] -> do
                    exportedSpec.content `shouldSatisfy` Txt.isInfixOf "unsynced-updated-body"
                    exportedSpec.content `shouldSatisfy` Txt.isInfixOf "local-only-body"
                    exportedSpec.content `shouldSatisfy` Txt.isInfixOf "\"document_count\":2"
                    case Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 exportedSpec.content) :: Either String Aeson.Value of
                        Right _  -> pure ()
                        Left err -> expectationFailure ("Invalid streamed bulk export JSON: " <> err)
                other -> expectationFailure ("Expected 1 exported bulk file, got: " <> show (length other))


    describe "M19 Phase 3: Markdown syntax/IDs/links, search shortcuts/cap, trash bulk progress/cancel, unsaved delete confirm, and pagination drift" $ do
        it "prefixes heading DOM ids, opens relative links in new tab, adds fallback link for external images, and fixes Japanese Markdown syntax" $ do
            -- 1. Heading ID prefix + hash link auto-prefixing + relative link new tab + external image fallback link
            let mdHtml :: Text
                mdHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () () (renderMarkdownView "# tt-cm-editor\n\n[jump](#tt-cm-editor)\n[rel](notes/foo.md)\n![logo](https://example.com/logo.png)")))
            mdHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-md-h-tt-cm-editor\""
            mdHtml `shouldSatisfy` Txt.isInfixOf "href=\"#tt-md-h-tt-cm-editor\""
            mdHtml `shouldSatisfy` Txt.isInfixOf "href=\"notes/foo.md\" target=\"_blank\" rel=\"noopener noreferrer\""
            mdHtml `shouldSatisfy` Txt.isInfixOf "tt-md-ext-img-wrap"
            mdHtml `shouldSatisfy` Txt.isInfixOf "referrerpolicy=\"no-referrer\""

            -- 2. Japanese _emphasis_ vs ASCII snake_case, bare URL boundaries, multiline HTML comments, and code block inside list
            parseInlines "日本語の_強調_です" `shouldBe`
                [InlineText "日本語の", InlineEmph [InlineText "強調"], InlineText "です"]
            parseInlines "snake_case_name" `shouldBe` [InlineText "snake_case_name"]
            case parseInlines "詳細はhttps://example.com/pathをご覧ください" of
                [InlineText "詳細は", InlineLink u Nothing [InlineText "https://example.com/path"], InlineText "をご覧ください"] ->
                    toText u `shouldBe` "https://example.com/path"
                other -> expectationFailure ("Unexpected Japanese bare URL parse: " <> show other)
            parseMarkdown "前文\n<!--\n複数行\nコメント\n-->\n後文" `shouldBe`
                [MdParagraph [InlineText "前文"], MdParagraph [InlineText "後文"]]
            case parseMarkdown "- 項目1\n  ```haskell\n  x = 1\n  ```\n- 項目2" of
                [MdUnorderedList [item1, item2]] -> do
                    item1.children `shouldBe` [MdCodeBlock (Just "haskell") "x = 1"]
                    item2.content `shouldBe` [InlineText "項目2"]
                other -> expectationFailure ("Expected single list with nested code block, got: " <> show other)
            case parseMarkdown "- 項目1\n    ```haskell\n    y = 2\n    ```\n- 項目2" of
                [MdUnorderedList [item1, item2]] -> do
                    item1.children `shouldBe` [MdCodeBlock (Just "haskell") "y = 2"]
                    item2.content `shouldBe` [InlineText "項目2"]
                other -> expectationFailure ("Expected 4-space indented code block inside list, got: " <> show other)
            case parseMarkdown "- 項目1\n\t```haskell\n\tz = 3\n\t```\n- 項目2" of
                [MdUnorderedList [item1, item2]] -> do
                    item1.children `shouldBe` [MdCodeBlock (Just "haskell") "z = 3"]
                    item2.content `shouldBe` [InlineText "項目2"]
                other -> expectationFailure ("Expected tab-indented code block inside list, got: " <> show other)

            -- 3. External image inside link must not emit nested <a>
            let imgInLinkHtml :: Text
                imgInLinkHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () () (renderMarkdownView "[![badge](https://example.com/badge.png)](https://example.com)")))
            imgInLinkHtml `shouldSatisfy` Txt.isInfixOf "href=\"https://example.com\""
            imgInLinkHtml `shouldSatisfy` Txt.isInfixOf "src=\"https://example.com/badge.png\""
            imgInLinkHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-md-ext-img-link")

        it "seeds search query from selection, closes search in ModePreview, formats capped match counts, confirms unsaved delete, and avoids pagination drift" $ do
            authState0 <- mkAuthenticatedState
            docId <- expectRight (mkDocumentId "doc-m19-p3")
            docTitle <- expectRight (mkDocumentTitle "検証文書")
            let doc :: Document
                doc = Document
                    { summary = DocumentSummary
                        { id        = docId
                        , title     = docTitle
                        , format    = FormatMarkdown
                        , folder    = Nothing
                        , tags      = emptyTagSet
                        , lifecycle = DocActive False
                        , revision  = initialRevisionNumber
                        , createdAt = sampleUtcTime
                        , updatedAt = sampleUtcTime
                        }
                    , body = DocumentBody "alpha beta gamma"
                    }
                sOpen :: ClientState
                sOpen = withEditorDoc doc authState0
            (env0, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))

            -- Selection-seeded EvtOpenSearch + matchCapped counter formatting
            (sSearch, _) <- runActionQueue env0 [EditorAct (EditorEventReceived (EvtOpenSearch False (Just "beta")))] sOpen
            wsSearch <- expectWorkspace sSearch
            wsSearch.editor.searchPanel.isOpen `shouldBe` True
            wsSearch.editor.searchPanel.query `shouldBe` "beta"
            let sCapped :: ClientState
                sCapped = applyEditorEvent (EvtSearchStatus (EditorSearchStatus 10000 3 True Nothing)) sSearch
            wsCapped <- expectWorkspace sCapped
            formatSearchMatchCounter jaMessages wsCapped.editor.searchPanel `shouldBe` ("3 / 10000+" <> jaMessages.documentsCountUnit)

            -- Switching to ModePreview keeps search panel open (M65 Phase 2 preview search) with replace hidden
            (sPrev, _) <- runActionQueue env0 [DocumentsAct (SetEditorViewMode ModePreview)] sSearch
            wsPrev <- expectWorkspace sPrev
            wsPrev.editor.searchPanel.isOpen `shouldBe` True
            wsPrev.editor.searchPanel.showReplace `shouldBe` False

            -- SoftDeleteDocument on dirty doc opens confirmation modal instead of deleting immediately
            let sDirty :: ClientState
                sDirty = mapActiveEditor (\ ed -> ed { metaDirty = True }) sOpen
            (sConfirm, _) <- runActionQueue env0 [DocumentsAct (SoftDeleteDocument docId)] sDirty
            confirmSoftDeleteMaybe sConfirm `shouldBe` Just docId
            wsField (.editor.mutatingDocumentId) sConfirm `shouldBe` Just Nothing

            -- Cursor pagination: soft-delete keeps documentsNextCursor intact, duplicate page deduplicates and clears nextCursor
            curM19 <- expectRight (mkListCursor "cur_m19_1")
            let sPage1 :: ClientState
                sPage1 = applyDocumentsResult jaMessages (mkReqSeq 0)
                    (Right DocumentListResponse
                        { documents     = [toDocumentSummary doc]
                        , total         = clampNonNegativeInt 2
                        , searchMatches = Map.empty
                        , nextCursor    = Just curM19
                        })
                    authState0
            wsField (.list.documentsNextCursor) sPage1 `shouldBe` Just (Just curM19)
            let sAfterDel :: ClientState
                sAfterDel = applyDocumentSoftDeleted jaMessages doc.id (Right (withDocDeletedAt (Just sampleUtcTime) doc)) sPage1
            wsField (.list.documentsNextCursor) sAfterDel `shouldBe` Just (Just curM19)
            let sPage2 :: ClientState
                sPage2 = applyMoreDocumentsResult jaMessages (mkReqSeq 0) (Right (mkDocumentListResponse [toDocumentSummary doc] 2)) sPage1
            wsPage2 <- expectWorkspace sPage2
            wsPage2.list.documentsNextCursor `shouldBe` Nothing
            length wsPage2.list.documentSummaries `shouldBe` 1

            -- Cancellable bulk trash mutation cleans up already-processed items on partial completion + cancel
            uidTrash <- mkSampleUserId "user-alice"
            docId2 <- expectRight (mkDocumentId "doc-m19-p3-2")
            let sTrashBusy :: ClientState
                sTrashBusy = withWs (\ ws -> ws
                    { editor   = ws.editor { activeEditor = Just (mkCleanActiveEditor doc) }
                    , cache    = ws.cache { cachedDocLru = lruCacheSingleton doc.id (CachedDocument uidTrash doc sampleUtcTime) }
                    , transfer = ws.transfer
                        { bulkTrash      = ws.transfer.bulkTrash
                        { isBulkTrashMutating = True
                        , bulkTrashSeq        = mkReqSeq 3
                        , bulkTrashProgress   = Just (0, 2)
                        }
                        , activeBatchJob = Just (JobBulkTrash (BulkTrashJobState (mkReqSeq 3) True 2 1 [docId2] [] 0))
                        }
                    }) authState0
            (sAfterStep1, _) <- runUpdateStep env0 (DocumentsAct (BulkTrashStepCompleted authState0.device.authSessionSeq (mkReqSeq 3) (Right (DocumentBatchResponse [doc.id] [])))) sTrashBusy
            selectedDocumentMaybe sAfterStep1 `shouldBe` Nothing
            wsField (lruMember doc.id . (.cache.cachedDocLru)) sAfterStep1 `shouldBe` Just False
            (sTrashCancelled, _) <- runActionQueue env0 [DocumentsAct CancelBulkTrash] sAfterStep1
            wsTrashCancelled <- expectWorkspace sTrashCancelled
            wsTrashCancelled.transfer.bulkTrash.isBulkTrashMutating `shouldBe` False
            wsTrashCancelled.transfer.bulkTrash.bulkTrashProgress `shouldBe` Nothing
            wsTrashCancelled.transfer.bulkTrash.bulkTrashSeq `shouldBe` mkReqSeq 4
            statusNoticeMessage sTrashCancelled `shouldBe` Just jaMessages.noticeBulkTrashCancelled


    describe "M21 Phase 3: Unclosed HTML comments, loose/multi-paragraph lists, and Common.Text/Client.Markdown slug parity" $ do
        it "does not swallow the rest of the document on unclosed HTML comment <!--" $ do
            let md :: Text
                md = Txt.unlines
                    [ "# Before"
                    , ""
                    , "<!-- unclosed comment"
                    , ""
                    , "# After"
                    , ""
                    , "Visible paragraph"
                    ]
                blocks :: [MarkdownBlock]
                blocks = parseMarkdown md
            blocks `shouldSatisfy` elem (MdHeading 1 [InlineText "After"])
            blocks `shouldSatisfy` elem (MdParagraph [InlineText "Visible paragraph"])
            -- Closed multiline HTML comments are still hidden
            let closedMd :: Text
                closedMd = "Before\n\n<!--\nhidden\n-->\n\nAfter"
            parseMarkdown closedMd `shouldBe`
                [ MdParagraph [InlineText "Before"]
                , MdParagraph [InlineText "After"]
                ]

        it "parses CommonMark loose lists and multi-paragraph list items into single lists with child paragraphs" $ do
            let looseUl :: Text
                looseUl = "- Item 1\n\n- Item 2\n\n- Item 3"
            parseMarkdown looseUl `shouldBe`
                [ MdUnorderedList
                    [ ListItem Nothing Nothing [InlineText "Item 1"] []
                    , ListItem Nothing Nothing [InlineText "Item 2"] []
                    , ListItem Nothing Nothing [InlineText "Item 3"] []
                    ]
                ]

            let looseOl :: Text
                looseOl = "1. First\n\n2. Second"
            parseMarkdown looseOl `shouldBe`
                [ MdOrderedList 1
                    [ ListItem Nothing Nothing [InlineText "First"] []
                    , ListItem Nothing Nothing [InlineText "Second"] []
                    ]
                ]

            let multiParaList :: Text
                multiParaList = "- First para\n\n  Second para\n\n- Next item"
            parseMarkdown multiParaList `shouldBe`
                [ MdUnorderedList
                    [ ListItem Nothing Nothing [InlineText "First para"] [MdParagraph [InlineText "Second para"]]
                    , ListItem Nothing Nothing [InlineText "Next item"] []
                    ]
                ]

            -- Nested loose list and multi-paragraph + child list combination
            let nestedLoose :: Text
                nestedLoose = "- Parent\n\n  Child para\n\n  - Child 1\n\n  - Child 2"
            parseMarkdown nestedLoose `shouldBe`
                [ MdUnorderedList
                    [ ListItem Nothing Nothing [InlineText "Parent"]
                        [ MdParagraph [InlineText "Child para"]
                        , MdUnorderedList
                            [ ListItem Nothing Nothing [InlineText "Child 1"] []
                            , ListItem Nothing Nothing [InlineText "Child 2"] []
                            ]
                        ]
                    ]
                ]

        it "matches Common.Text.stripInlineMarkdownForSlug with Client.Markdown.inlinesPlainText across edge cases, bare URLs, QuickCheck, and blockquote headings" $ do
            let cases :: [Text]
                cases =
                    [ "[foo](bar baz)"
                    , "[empty]()"
                    , "[[inner](https://a.example)](https://b.example)"
                    , "[[link](https://a.example/_v1_)](https://b.example)"
                    , "[![Logo](logo.png)](https://example.com)"
                    , "See https://example.com/[foo](bar) and API https://example.com/_v1_"
                    , "See https://example.com/![alt](img.png)"
                    , "***unclosed bold italic"
                    , "___unclosed under"
                    , "***both*** and ___both___"
                    , "*\ttabbed\t* and **\tnot bold\t**"
                    , "<mailto:> <mailto:user@example.com> <https://example.com>"
                    , "*a **b** c* and **x *y* z** and *a `b*c` d*"
                    , "日本語の_強調_と snake_case_name と \\*escaped\\*"
                    ]
            mapM_ (\ txt -> stripInlineMarkdownForSlug txt `shouldBe` inlinesPlainText (parseInlines txt)) cases

            -- Blockquote heading + top-level heading anchor IDs match MarkdownFormatter TOC links
            let docTxt :: Text
                docTxt = "> # Title\n\n# Title\n"
                rendered :: Text
                rendered = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () () (renderMarkdownView docTxt)))
            rendered `shouldSatisfy` Txt.isInfixOf "id=\"tt-md-h-title\""
            rendered `shouldSatisfy` Txt.isInfixOf "id=\"tt-md-h-title-1\""

        it "matches Common.Text.stripInlineMarkdownForSlug with Client.Markdown.inlinesPlainText for arbitrary single-line strings (QuickCheck)" $
            property $ \ str ->
                let singleLine :: Text
                    singleLine = Txt.replace "\r" "" (Txt.replace "\n" "" (Txt.pack str))
                in  stripInlineMarkdownForSlug singleLine == inlinesPlainText (parseInlines singleLine)


    describe "M24 Phase 2: Ruby & bouten Markdown parsing, preview rendering, table interaction, and TOC parity" $ do
        it "parses all four ruby notations and Kakuyomu bouten with strict boundary, escape, and code-protection rules" $ do
            parseInlines "｜親文字《ルビ》と|半角《はんかく》と漢字《かんじ》と{東京|とうきょう}と《《強調》》"
                `shouldBe`
                    [ InlineRuby "親文字" "ルビ"
                    , InlineText "と"
                    , InlineRuby "半角" "はんかく"
                    , InlineText "と"
                    , InlineRuby "漢字" "かんじ"
                    , InlineText "と"
                    , InlineRuby "東京" "とうきょう"
                    , InlineText "と"
                    , InlineBouten "強調"
                    ]

            -- Precedence, fallbacks, escapes, and non-plain backward boundaries
            parseInlines "《《《強調》》》" `shouldBe` [InlineText "《《《強調》》》"]
            parseInlines "｜《《テキスト》》" `shouldBe` [InlineText "《《テキスト》》"]
            parseInlines "漢字｜《カッコ》" `shouldBe` [InlineText "漢字《カッコ》"]
            parseInlines "｜《未閉鎖" `shouldBe` [InlineText "《未閉鎖"]
            parseInlines "| 《注記》" `shouldBe` [InlineText "| 《注記》"]
            parseInlines "{a|b|c} と { |r} と {b| }" `shouldBe` [InlineText "{a|b|c} と { |r} と {b| }"]
            parseInlines "**漢字**《かんじ》" `shouldBe` [InlineStrong [InlineText "漢字"], InlineText "《かんじ》"]
            parseInlines "`漢字`《かんじ》" `shouldBe` [InlineCode "漢字", InlineText "《かんじ》"]
            parseInlines "漢字《a》《b》" `shouldBe` [InlineRuby "漢字" "a", InlineText "《b》"]
            parseInlines "《《漢字》》《かんじ》" `shouldBe` [InlineBouten "漢字", InlineText "《かんじ》"]
            parseInlines "![漢字](javascript:alert(1))《かんじ》" `shouldBe` [InlineText "漢字《かんじ》"]
            parseInlines "漢字\\《抑止》 \\｜a《b》 \\|かな《b》 \\{a|b}"
                `shouldBe` [InlineText "漢字《抑止》 ｜a《b》 |かな《b》 {a|b}"]
            parseInlines "昨日｜今日《きょう》"
                `shouldBe` [InlineText "昨日", InlineRuby "今日" "きょう"]

            -- Nesting inside emphasis and links
            parseInlines "**｜重要《じゅうよう》** と **《《強調》》** と [｜序章《プロローグ》](#ch1)"
                `shouldSatisfy` \ nodes ->
                    any (\ n -> n == InlineStrong [InlineRuby "重要" "じゅうよう"]) nodes
                        && any (\ n -> n == InlineStrong [InlineBouten "強調"]) nodes

            -- Code spans and fenced code blocks stay completely untouched
            parseInlines "`｜保護《ほご》 {保護|ほご} 《《保護》》`"
                `shouldBe` [InlineCode "｜保護《ほご》 {保護|ほご} 《《保護》》"]

        it "handles GFM tables with brace ruby, full-width Aozora ruby, escaped pipes, and post-table brace ruby safely" $ do
            let rubyTableMd :: Text
                rubyTableMd = Txt.unlines
                    [ "| 用語 | 読み |"
                    , "| --- | --- |"
                    , "| {東京|とうきょう} | ｜京都《きょうと》 |"
                    , "| \\|かな《ルビ》 | \\{a\\|b} |"
                    , "{大阪|おおさか}です"
                    ]
            case parseMarkdown rubyTableMd of
                [ MdTable _ _
                    [ [ [InlineRuby "東京" "とうきょう"], [InlineRuby "京都" "きょうと"] ]
                    , [ [InlineText "|かな《ルビ》"], [InlineText "{a|b}"] ]
                    ]
                  , MdParagraph [InlineRuby "大阪" "おおさか", InlineText "です"]
                  ] -> pure ()
                other -> expectationFailure ("Unexpected ruby table AST: " <> show other)

        it "renders ruby and bouten safely to Miso DOM with TOC heading anchor parity and preserves HTML-like payloads as plain text AST" $ do
            let md :: Text
                md = Txt.unlines
                    [ "# 第一章 ｜序曲《プロローグ》 《《開始》》"
                    , ""
                    , "｜<script>《alert(1)》 と 《《<b>強調</b>》》"
                    ]
                blocks :: [MarkdownBlock]
                blocks = parseMarkdown md
                rendered :: Text
                rendered = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () () (renderMarkdownView md)))
            blocks `shouldBe`
                [ MdHeading 1
                    [ InlineText "第一章 "
                    , InlineRuby "序曲" "プロローグ"
                    , InlineText " "
                    , InlineBouten "開始"
                    ]
                , MdParagraph
                    [ InlineRuby "<script>" "alert(1)"
                    , InlineText " と "
                    , InlineBouten "<b>強調</b>"
                    ]
                ]
            rendered `shouldSatisfy` Txt.isInfixOf "id=\"tt-md-h-第一章-序曲-開始\""
            rendered `shouldSatisfy` Txt.isInfixOf "<ruby class=\"tt-md-ruby\">"
            rendered `shouldSatisfy` Txt.isInfixOf "<rp>（</rp><rt>プロローグ</rt><rp>）</rp></ruby>"
            rendered `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-md-bouten\">開始</span>"

        it "matches Common.Text.stripInlineMarkdownForSlug with Client.Markdown.inlinesPlainText on ruby/bouten-dense inputs (QuickCheck)" $
            forAll (listOf (elements ("漢字々あa1 ｜|《》{}\\_*~`[]()<>!:/." :: [Char]))) $ \ rawChars ->
                let singleLine :: Text
                    singleLine = Txt.pack rawChars
                in  stripInlineMarkdownForSlug singleLine == inlinesPlainText (parseInlines singleLine)

        it "handles hostile unclosed ruby/bouten markers, over-64-char unclosed openers, and long kanji runs in linear time" $ do
            let manyOpenAngle :: Text
                manyOpenAngle = Txt.replicate 3000 "《"
                manyOpenBouten :: Text
                manyOpenBouten = Txt.replicate 1500 "《《"
                manyOpenBrace :: Text
                manyOpenBrace = Txt.replicate 3000 "{"
                manyKanji :: Text
                manyKanji = Txt.replicate 2000 "漢" <> "《かん》"
                overLimitThenValid :: Text
                overLimitThenValid = "｜" <> Txt.replicate 70 "a" <> "｜漢字《かんじ》" <> "{" <> Txt.replicate 70 "b" <> "{東京|とうきょう}"
                hostileUnclosedPipes :: Text
                hostileUnclosedPipes = Txt.replicate 1000 ("｜" <> Txt.replicate 70 "a")
            parseInlines manyOpenAngle `shouldBe` [InlineText manyOpenAngle]
            parseInlines manyOpenBouten `shouldBe` [InlineText manyOpenBouten]
            parseInlines manyOpenBrace `shouldBe` [InlineText manyOpenBrace]
            parseInlines manyKanji `shouldBe` [InlineText manyKanji]
            parseInlines hostileUnclosedPipes `shouldBe` [InlineText hostileUnclosedPipes]
            parseInlines overLimitThenValid
                `shouldBe`
                    [ InlineText ("｜" <> Txt.replicate 70 "a")
                    , InlineRuby "漢字" "かんじ"
                    , InlineText ("{" <> Txt.replicate 70 "b")
                    , InlineRuby "東京" "とうきょう"
                    ]


    describe "M45 Phase 2: preview anchor normalization, code copy, filtered trash labels, and standalone print CSS" $ do
        it "normalizes heading #anchor links via slugifyHeading and emits print CSS in standalone HTML" $ do
            normalizeAnchorHref "#My-Heading" `shouldBe` "#tt-md-h-my-heading"
            normalizeAnchorHref "#第1章 概要" `shouldBe` "#tt-md-h-第1章-概要"
            normalizeAnchorHref "#%E7%AC%AC1%E7%AB%A0-%E6%A6%82%E8%A6%81" `shouldBe` "#tt-md-h-第1章-概要"
            normalizeAnchorHref "#hello%20world" `shouldBe` "#tt-md-h-hello-world"
            normalizeAnchorHref "#tt-md-h-%E7%AC%AC1%E7%AB%A0" `shouldBe` "#tt-md-h-第1章"
            normalizeAnchorHref "#tt-md-h-My-Heading" `shouldBe` "#tt-md-h-my-heading"
            normalizeAnchorHref "#TT-MD-H-Foo" `shouldBe` "#tt-md-h-foo"
            normalizeAnchorHref "#tt-md-h-見出し-1" `shouldBe` "#tt-md-h-見出し-1"
            normalizeAnchorHref "#my-heading-2" `shouldBe` "#tt-md-h-my-heading-2"
            normalizeAnchorHref "#100%ZZ" `shouldBe` "#tt-md-h-100zz"
            normalizeAnchorHref "#" `shouldBe` "#"
            normalizeAnchorHref "https://example.com" `shouldBe` "https://example.com"

            let srcMd :: Text
                srcMd = "# My Heading\n\n[Jump](#My-Heading)\n\n```haskell\nmain = pure ()\n```\n\n```\nplain code\n```"
                previewHtml :: Text
                previewHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () () (renderMarkdownView srcMd)))
            previewHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-md-h-my-heading\""
            previewHtml `shouldSatisfy` Txt.isInfixOf "href=\"#tt-md-h-my-heading\""

            let copyHtml :: Text
                copyHtml = TxtEnc.decodeUtf8Lenient
                    ( LazyBS.toStrict
                        ( toHtmlWith () () ()
                            ( renderLocatedMarkdownBlocksWithFullOptions
                                defaultMarkdownPreviewOptions
                                    { mpoCodeCopy = Just CodeBlockCopyConfig
                                        { copyLabel     = jaMessages.actionCopyCode
                                        , copyAriaLabel = jaMessages.actionCopyCodeAria
                                        , onCopy        = EditorAct . CopyPreviewCode
                                        }
                                    }
                                (parseMarkdownLocated srcMd)
                            )
                        )
                    )
            copyHtml `shouldSatisfy` Txt.isInfixOf "tt-md-code-block"
            copyHtml `shouldSatisfy` Txt.isInfixOf "tt-md-code-lang"
            copyHtml `shouldSatisfy` Txt.isInfixOf ">haskell<"
            copyHtml `shouldSatisfy` Txt.isInfixOf "tt-md-code-copy-btn"
            copyHtml `shouldSatisfy` Txt.isInfixOf "aria-label=\"コードをコピー\""
            copyHtml `shouldSatisfy` Txt.isInfixOf "tt-md-code-header-nolang"

            let standalone :: Text
                standalone = renderStandaloneHtmlDocumentWithOptions "Test" HtmlBoutenCss HtmlWritingHorizontal False (parseMarkdown srcMd)
            standalone `shouldSatisfy` Txt.isInfixOf "href=\"#tt-md-h-my-heading\""
            standalone `shouldSatisfy` Txt.isInfixOf "@media print"
            standalone `shouldSatisfy` Txt.isInfixOf "blockquote { color: #1f2937;"

        it "dispatches CopyPreviewCode to FileTransferClient.copyText and surfaces toast/error notices" $ do
            copiedRef <- newIORef ([] :: [Text])
            (baseEnv, _, _) <- mkMockClientEnv (\ _ -> pure (Left "offline"))
            let okEnv :: ClientEnv
                okEnv = baseEnv
                    { fileTransfer = baseEnv.fileTransfer
                        { copyText = \ txt -> do
                            modifyIORef' copiedRef (\ xs -> xs <> [txt])
                            pure (Right ())
                        }
                    }
                failEnv :: ClientEnv
                failEnv = baseEnv
                    { fileTransfer = baseEnv.fileTransfer
                        { copyText = \ _ -> pure (Left "clipboard blocked")
                        }
                    }
            authBase <- mkAuthenticatedState
            doc <- mkSampleDocument "doc-copy-check" "コピー確認"
            let sentinelBlocks :: [LocatedMarkdownBlock]
                sentinelBlocks = [LocatedMarkdownBlock 1 1 (MdParagraph [InlineText "sentinel"])]
                copyStart :: ClientState
                copyStart = withDev (\ d -> d { lastError = Just "stale copy error" }) $
                    withWs (\ ws -> ws
                        { editor = ws.editor
                            { activeEditor   = Just (mkCleanActiveEditor doc)
                            , editorViewMode = ModePreview
                            , previewCache   = ws.editor.previewCache
                            { cachedPreviewSource = "stale-source-to-detect-recompute"
                            , cachedPreviewBlocks = sentinelBlocks
                            }
                            }
                        }) authBase
            (stOk, _) <- runActionQueue okEnv [EditorAct (CopyPreviewCode "let x = 1;")] copyStart
            copiedTexts <- readIORef copiedRef
            copiedTexts `shouldBe` ["let x = 1;"]
            fmap (.message) stOk.device.statusNotice `shouldBe` Just jaMessages.noticeCodeCopied
            stOk.device.lastError `shouldBe` Nothing
            isCurrentDocumentDirty stOk `shouldBe` False
            wsField (.editor.previewCache.cachedPreviewBlocks) stOk `shouldBe` Just sentinelBlocks

            (stFail, _) <- runActionQueue failEnv [EditorAct (CopyPreviewCode "let x = 1;")] authBase
            stFail.device.lastError `shouldBe` Just (jaMessages.errCopyFailedPrefix <> "clipboard blocked")

        it "switches bulk trash button and confirmation modal labels when trash search/filter is active" $ do
            doc <- mkSampleDocument "doc-trash-filter" "ゴミ箱文書"
            authBase <- mkAuthenticatedState
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleUtcTime) doc
                trashBase :: ClientState
                trashBase = withWs (\ ws -> ws
                    { list = ws.list
                        { filterState       = withFilterStatus StatusTrashed ws.list.filterState
                        , documentSummaries = [toDocumentSummary trashedDoc]
                        , totalDocuments    = 1
                        }
                    , ui   = ws.ui { activeConfirm = Just DlgEmptyTrash }
                    }) authBase
                renderStateHtml :: ClientState -> Text
                renderStateHtml st =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () st (viewClient jaMessages st)))
                unfilteredHtml :: Text
                unfilteredHtml = renderStateHtml trashBase
                filteredHtml :: Text
                filteredHtml = renderStateHtml $ withWs (\ ws -> ws
                    { list = ws.list { filterState = ws.list.filterState { searchInput = "キーワード" } }
                    }) trashBase
            unfilteredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionRestoreAllTrash
            unfilteredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionEmptyTrash
            unfilteredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmEmptyTrashTitle
            filteredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionRestoreFilteredTrash
            filteredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionEmptyFilteredTrash
            filteredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmEmptyFilteredTrashTitle
            filteredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionConfirmEmptyFilteredTrash

            fpTrash <- expectRight (mkFolderPath "work/archive")
            tagTrash <- expectRight (mkTag "退避")
            let folderFilteredHtml :: Text
                folderFilteredHtml = renderStateHtml $ withWs (\ ws -> ws
                    { list = ws.list { filterState = ws.list.filterState { folderSelection = FolderSelectPath fpTrash } }
                    }) trashBase
                tagFilteredHtml :: Text
                tagFilteredHtml = renderStateHtml $ withWs (\ ws -> ws
                    { list = ws.list { filterState = ws.list.filterState { tagSelection = mkTagsFilter [tagTrash] } }
                    }) trashBase
            folderFilteredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionRestoreFilteredTrash
            folderFilteredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmEmptyFilteredTrashTitle
            tagFilteredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionEmptyFilteredTrash
            tagFilteredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionConfirmEmptyFilteredTrash

            -- Preview expand-all button carries data-preview-expand-all marker for >250 block anchor jump
            let bigMd :: Text
                bigMd = Txt.unlines (map (\ i -> "段落 " <> Txt.pack (show (i :: Int)) <> "\n") [1 .. 260])
                bigDoc :: Document
                bigDoc = withDocBody (DocumentBody bigMd) doc
                previewSt :: ClientState
                previewSt = withWs (\ ws -> ws
                    { editor = ws.editor
                        { activeEditor   = Just (mkCleanActiveEditor bigDoc)
                        , editorViewMode = ModePreview
                        }
                    }) authBase
                bigPreviewHtml :: Text
                bigPreviewHtml = renderStateHtml previewSt
            bigPreviewHtml `shouldSatisfy` Txt.isInfixOf "data-preview-expand-all=\"true\""

        it "matches folder and tag metadata in filterCachedDocumentsByFilter and filterCachedSummariesByFilter" $ do
            uid <- mkSampleUserId "user-offline-search"
            fp <- expectRight (mkFolderPath "Novel/Arc-One")
            tagJp <- expectRight (mkTag "設定資料")
            tagEn <- expectRight (mkTag "DraftTag")
            tagSet <- expectRight (mkTagSet [tagJp, tagEn])
            baseDoc <- mkSampleDocument "doc-meta-search" "無題メモ"
            let docMeta :: Document
                docMeta = withDocumentSummary
                    (\ sm -> sm
                        { folder    = Just fp
                        , tags      = tagSet
                        , lifecycle = sm.lifecycle
                        })
                    (withDocBody (DocumentBody "本文には一致しない文字列") baseDoc)
                cached :: CachedDocument
                cached = CachedDocument uid docMeta sampleUtcTime
                cachedSummary :: CachedDocumentSummary
                cachedSummary = toCachedDocumentSummary cached
            map (.id) (filterCachedDocumentsByFilter uid (mkOfflineTestFilter StatusActive "arc-one" Nothing FolderFilterAll SortUpdatedDesc) [cached])
                `shouldBe` [docMeta.id]
            map (.id) (filterCachedDocumentsByFilter uid (mkOfflineTestFilter StatusActive "drafttag" Nothing FolderFilterAll SortUpdatedDesc) [cached])
                `shouldBe` [docMeta.id]
            map (.id) (filterCachedDocumentsByFilter uid (mkOfflineTestFilter StatusActive "設定資料" Nothing FolderFilterAll SortUpdatedDesc) [cached])
                `shouldBe` [docMeta.id]
            map (.id) (filterCachedSummariesByFilter uid (mkOfflineTestFilter StatusActive "arc-one" Nothing FolderFilterAll SortUpdatedDesc) [cachedSummary])
                `shouldBe` [docMeta.id]
            map (.id) (filterCachedSummariesByFilter uid (mkOfflineTestFilter StatusActive "設定資料" Nothing FolderFilterAll SortUpdatedDesc) [cachedSummary])
                `shouldBe` [docMeta.id]
            filterCachedSummariesByFilter uid (mkOfflineTestFilter StatusActive "nonexistent" Nothing FolderFilterAll SortUpdatedDesc) [cachedSummary]
                `shouldBe` []


    describe "M49 Phase 1: Vertical preview writing direction, tate-chu-yoko, and vertical standalone HTML export" $ do
        it "splits 1-2 digit numbers and 2-char halfwidth/fullwidth !/? pairs for tate-chu-yoko without splitting 3+ runs, letters, decimals, or losing characters" $ do
            splitTateChuYoko "第12章は！？本当に99点!!"
                `shouldBe`
                    [ (False, "第")
                    , (True,  "12")
                    , (False, "章は")
                    , (True,  "！？")
                    , (False, "本当に")
                    , (True,  "99")
                    , (False, "点")
                    , (True,  "!!")
                    ]
            splitTateChuYoko "ASCII!?と?!と??と！！と？？と？！は縦中横、!!!や！！！や!？や2026やv12やv1や1pxや12pxや12.5や1,23は対象外"
                `shouldBe`
                    [ (False, "ASCII")
                    , (True,  "!?")
                    , (False, "と")
                    , (True,  "?!")
                    , (False, "と")
                    , (True,  "??")
                    , (False, "と")
                    , (True,  "！！")
                    , (False, "と")
                    , (True,  "？？")
                    , (False, "と")
                    , (True,  "？！")
                    , (False, "は縦中横、!!!や！！！や!？や2026やv12やv1や1pxや12pxや12.5や1,23は対象外")
                    ]
            splitTateChuYoko "1" `shouldBe` [(True, "1")]
            splitTateChuYoko "第1章9月5日"
                `shouldBe`
                    [ (False, "第")
                    , (True,  "1")
                    , (False, "章")
                    , (True,  "9")
                    , (False, "月")
                    , (True,  "5")
                    , (False, "日")
                    ]
            splitTateChuYoko "00" `shouldBe` [(True, "00")]
            splitTateChuYoko "" `shouldBe` []
            -- Additional decimal, thousands-separator, and punctuation-run edge cases
            splitTateChuYoko "1.23と1,000と12,345と!?!!と！！？は対象外"
                `shouldBe` [(False, "1.23と1,000と12,345と!?!!と！！？は対象外")]
            -- Linear O(n) stress check with thousands of non-TCY triggers (regression guard against O(K^2) coalescePlain)
            let bigInput :: Text
                bigInput = Txt.replicate 3000 "2026 ! 1.5 "
            Txt.concat (map snd (splitTateChuYoko bigInput)) `shouldBe` bigInput
            splitTateChuYoko bigInput `shouldBe` [(False, bigInput)]

        it "preserves exact original text on concatenation for arbitrary inputs (QuickCheck)" $
            property $ forAll
                (listOf (elements ("あいう1234567890!?！？.,abAB \n" :: String)))
                (\ rawStr ->
                    let txt :: Text
                        txt = Txt.pack rawStr
                        parts :: [(Bool, Text)]
                        parts = splitTateChuYoko txt
                        isValidTcySeg :: Text -> Bool
                        isValidTcySeg seg =
                            Txt.length seg == 2
                                || (Txt.length seg == 1 && Txt.all Char.isDigit seg)
                    in  Txt.concat (map snd parts) == txt
                        && all (\ (isTcy, seg) -> not (Txt.null seg) && (not isTcy || isValidTcySeg seg)) parts
                )

        it "emits .tt-md-tcy only in vertical preview and skips inline code, code blocks, GFM tables, and ruby readings" $ do
            let md :: Text
                md = Txt.unlines
                    [ "# 第12話 決戦!?"
                    , ""
                    , "｜漢字《99》と《《傍点12》》と`42`の本文25文字。"
                    , ""
                    , "```txt"
                    , "code 88 !?"
                    , "```"
                    , ""
                    , "| 番号 | メモ |"
                    , "| --- | --- |"
                    , "| 77 | OK!? |"
                    ]
                located :: [LocatedMarkdownBlock]
                located = parseMarkdownLocated md
                horizHtml :: Text
                horizHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () () (renderLocatedMarkdownBlocksWithFullOptions defaultMarkdownPreviewOptions located)))
                vertHtml :: Text
                vertHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () () (renderLocatedMarkdownBlocksWithFullOptions defaultMarkdownPreviewOptions { mpoUseTcy = True } located)))

            horizHtml `shouldNotSatisfy` Txt.isInfixOf "tt-md-preview-vertical"
            horizHtml `shouldNotSatisfy` Txt.isInfixOf "tt-md-tcy"

            vertHtml `shouldSatisfy` Txt.isInfixOf "tt-md-preview-vertical"
            vertHtml `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-md-tcy\">12</span>"
            vertHtml `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-md-tcy\">!?</span>"
            vertHtml `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-md-tcy\">25</span>"
            -- Inline code, fenced code block, table cells, and ruby <rt> must NOT contain tt-md-tcy
            vertHtml `shouldSatisfy` Txt.isInfixOf "<code class=\"tt-md-inline-code\">42</code>"
            vertHtml `shouldSatisfy` Txt.isInfixOf "code 88 !?"
            vertHtml `shouldSatisfy` Txt.isInfixOf "<td>77</td>"
            vertHtml `shouldSatisfy` Txt.isInfixOf "<td>OK!?</td>"
            vertHtml `shouldSatisfy` Txt.isInfixOf "<rt>99</rt>"

        it "generates standalone vertical HTML for Markdown and PlainText with vertical-rl CSS, tate-chu-yoko, ruby/bouten, and dark/print rules" $ do
            let md :: Text
                md = "# 第一章\n\n｜銀河《ぎんが》の12隻が《《発進》》!!\n\n| 列A | 列B |\n| --- | --- |\n| 12 | OK |\n\n```hs\nx = 99\n```"
                vertMdHtml :: Text
                vertMdHtml = renderStandaloneHtmlDocumentWithOptions "銀河紀行" HtmlBoutenCss HtmlWritingVertical False (parseMarkdown md)
                horizMdHtml :: Text
                horizMdHtml = renderStandaloneHtmlDocumentWithOptions "銀河紀行" HtmlBoutenCss HtmlWritingHorizontal False (parseMarkdown md)
                vertPlainHtml :: Text
                vertPlainHtml = renderPlainTextAsHtmlDocumentWithLayout "覚え書き" HtmlBoutenCss HtmlWritingVertical "12月24日のメモ!?"

            horizMdHtml `shouldNotSatisfy` Txt.isInfixOf "writing-mode: vertical-rl"
            horizMdHtml `shouldNotSatisfy` Txt.isInfixOf "tt-md-tcy"
            horizMdHtml `shouldNotSatisfy` Txt.isInfixOf "<script"

            vertMdHtml `shouldSatisfy` Txt.isInfixOf "<!DOCTYPE html>"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "writing-mode: vertical-rl;"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "line-break: strict;"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "<header class=\"tt-print-doc-title\">銀河紀行</header>"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "text-combine-upright: all;"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "-webkit-text-combine: horizontal;"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-md-tcy\">12</span>"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-md-tcy\">!!</span>"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "<ruby class=\"tt-md-ruby\">銀河<rp>（</rp><rt>ぎんが</rt><rp>）</rp></ruby>"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-md-bouten\">発進</span>"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "<div class=\"tt-md-table-wrap\">\n<table>"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "<td>12</td>"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "x = <span class=\"tt-syn-literal\">99</span>"
            vertMdHtml `shouldNotSatisfy` Txt.isInfixOf "<span class=\"tt-md-tcy\">99</span>"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "@media (prefers-color-scheme: dark)"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "@media print"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "blockquote { color: #1f2937; border-color: #9ca3af; }"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "addEventListener(\"wheel\""
            vertMdHtml `shouldNotSatisfy` Txt.isInfixOf "<script src="

            vertPlainHtml `shouldSatisfy` Txt.isInfixOf "writing-mode: vertical-rl;"
            vertPlainHtml `shouldSatisfy` Txt.isInfixOf "<header class=\"tt-print-doc-title\">覚え書き</header>"
            vertPlainHtml `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-md-tcy\">12</span>"
            vertPlainHtml `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-md-tcy\">24</span>"
            vertPlainHtml `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-md-tcy\">!?</span>"

            -- PlainText > 256-char line: TCY tokens straddling the internal chunk flush boundary are classified identically to short lines
            let longPlainLine :: Text
                longPlainLine = Txt.replicate 235 "あ" <> "2026年12月!?と12.5と!!!" <> Txt.replicate 40 "い"
                longVertHtml :: Text
                longVertHtml = renderPlainTextAsHtmlDocumentWithLayout "長文テスト" HtmlBoutenCss HtmlWritingVertical longPlainLine
            longVertHtml `shouldSatisfy` Txt.isInfixOf "2026年<span class=\"tt-md-tcy\">12</span>月<span class=\"tt-md-tcy\">!?</span>と12.5と!!!"
            longVertHtml `shouldNotSatisfy` Txt.isInfixOf "<span class=\"tt-md-tcy\">20</span>"
            longVertHtml `shouldNotSatisfy` Txt.isInfixOf "<span class=\"tt-md-tcy\">26</span>"

            -- XSS escaping around TCY tokens in vertical standalone HTML (Markdown & PlainText)
            let xssVertMd :: Text
                xssVertMd = renderStandaloneHtmlDocumentWithOptions "<script>12</script>" HtmlBoutenCss HtmlWritingVertical False (parseMarkdown "<script>12</script> & 34")
                xssVertPlain :: Text
                xssVertPlain = renderPlainTextAsHtmlDocumentWithLayout "XSS" HtmlBoutenCss HtmlWritingVertical "<script>12</script> & 34"
            xssVertMd `shouldNotSatisfy` Txt.isInfixOf "<script>12"
            xssVertMd `shouldSatisfy` Txt.isInfixOf "<header class=\"tt-print-doc-title\">&lt;script&gt;12&lt;/script&gt;</header>"
            xssVertMd `shouldSatisfy` Txt.isInfixOf "&lt;script&gt;<span class=\"tt-md-tcy\">12</span>&lt;/script&gt; &amp; <span class=\"tt-md-tcy\">34</span>"
            xssVertPlain `shouldNotSatisfy` Txt.isInfixOf "<script>12"
            xssVertPlain `shouldSatisfy` Txt.isInfixOf "&lt;script&gt;<span class=\"tt-md-tcy\">12</span>&lt;/script&gt; &amp; <span class=\"tt-md-tcy\">34</span>"

            -- Bouten styles (RubyDots / Strip) & FormatPlainText vertical HTML via FileTransfer.buildConvertedExportSpec
            let dotsVert :: Text
                dotsVert = renderStandaloneHtmlDocumentWithOptions "傍点" HtmlBoutenRubyDots HtmlWritingVertical False (parseMarkdown "《《重要12》》")
                stripVert :: Text
                stripVert = renderStandaloneHtmlDocumentWithOptions "傍点除去" HtmlBoutenStrip HtmlWritingVertical False (parseMarkdown "《《重要12》》")
            dotsVert `shouldSatisfy` Txt.isInfixOf "<rt>・</rt>"
            dotsVert `shouldNotSatisfy` Txt.isInfixOf "<span class=\"tt-md-bouten\">"
            stripVert `shouldSatisfy` Txt.isInfixOf "重要<span class=\"tt-md-tcy\">12</span>"
            stripVert `shouldNotSatisfy` Txt.isInfixOf "<span class=\"tt-md-bouten\">"

            let specVert :: ExportSpec
                specVert = buildConvertedExportSpec
                    "縦書き出力"
                    (DocumentBody md)
                    FormatMarkdown
                    defaultExportConversionOptions
                        { target               = ExportHtml
                        , htmlBoutenStyle      = HtmlBoutenCss
                        , htmlWritingDirection = HtmlWritingVertical
                        }
                specVertPlain :: ExportSpec
                specVertPlain = buildConvertedExportSpec
                    "縦書きメモ"
                    (DocumentBody "第12回会議!?")
                    FormatPlainText
                    defaultExportConversionOptions
                        { target               = ExportHtml
                        , htmlBoutenStyle      = HtmlBoutenCss
                        , htmlWritingDirection = HtmlWritingVertical
                        }
            specVert.fileName `shouldBe` "縦書き出力.html"
            specVert.content `shouldSatisfy` Txt.isInfixOf "writing-mode: vertical-rl;"
            specVert.content `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-md-tcy\">12</span>"
            specVertPlain.fileName `shouldBe` "縦書きメモ.html"
            specVertPlain.content `shouldSatisfy` Txt.isInfixOf "writing-mode: vertical-rl;"
            specVertPlain.content `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-md-tcy\">12</span>"
            specVertPlain.content `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-md-tcy\">!?</span>"

        it "roundtrips previewWritingDirection in DisplaySettings, updates MVU actions, disables scroll-sync in vertical ModeSplit, and renders export HTML writing direction option" $ do
            -- 1. DisplaySettings JSON roundtrip & backward-compatible default
            let customDs :: DisplaySettings
                customDs = defaultDisplaySettings { synced = defaultSyncedDisplayPrefs { previewWritingDirection = WritingVertical } }
            decodeDisplaySettingsJson (encodeDisplaySettingsJson customDs) `shouldBe` customDs
            (decodeDisplaySettingsJson "{\"theme\":\"dark\"}").synced.previewWritingDirection `shouldBe` WritingHorizontal
            (decodeDisplaySettingsJson "{\"previewWritingDirection\":\"unknown\"}").synced.previewWritingDirection `shouldBe` WritingHorizontal

            -- 2. MVU SetPreviewWritingDirection & SetExportHtmlWritingDirection + View integration
            savedDsRef <- newIORef ([] :: [DisplaySettings])
            (baseEnv, _, _, _, _, exportsRef) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 204 "")))
                (pure (Right []))
                (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { saveDisplaySettings = \ ds -> modifyIORef' savedDsRef (<> [ds])
                        }
                    }
            authBase <- mkAuthenticatedState
            doc <- mkSampleDocument "doc-m49-p1" "縦書き検証"
            let stBase :: ClientState
                stBase = withWs (\ ws -> ws
                    { ui = ws.ui { activeModal = Just (ModalSettings SettingsTabDisplay) }
                    }) (applyDocumentCreated jaMessages (Right doc) authBase)

            -- ModeEdit omits vertical toggle button
            let editHtml :: Text
                editHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () stBase (viewClient jaMessages stBase)))
            editHtml `shouldNotSatisfy` Txt.isInfixOf "tt-vertical-preview-btn"
            editHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.displayPreviewWritingLabel

            -- ModeSplit + WritingVertical renders active vertical button and disables scroll-sync button while preserving scrollSyncEnabled
            (stVertSplit, _) <- runActionQueue env
                [ DocumentsAct (SetEditorViewMode ModeSplit)
                , DisplayAct (SetPreviewWritingDirection WritingVertical)
                ]
                stBase
            stVertSplit.device.displaySettings.synced.previewWritingDirection `shouldBe` WritingVertical
            stVertSplit.device.displaySettings.synced.scrollSyncEnabled `shouldBe` True
            savedDs <- readIORef savedDsRef
            map (\ ds -> ds.synced.previewWritingDirection) savedDs `shouldBe` [WritingVertical]

            let vertSplitHtml :: Text
                vertSplitHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () stVertSplit (viewClient jaMessages stVertSplit)))
            vertSplitHtml `shouldSatisfy` Txt.isInfixOf "tt-vertical-preview-btn tt-btn-active"
            vertSplitHtml `shouldSatisfy` Txt.isInfixOf "tt-md-preview-vertical"
            vertSplitHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.actionScrollSyncPausedVertical
            vertSplitHtml `shouldSatisfy` Txt.isInfixOf "tt-scroll-sync-btn\" aria-label"
            vertSplitHtml `shouldSatisfy` Txt.isInfixOf ("disabled>" <> jaMessages.editorToolsUi.actionScrollSyncShort <> "</button>")

            -- Returning to WritingHorizontal restores active non-disabled scroll-sync button while preserving scrollSyncEnabled
            (stHorizSplit, _) <- runActionQueue env [DisplayAct (SetPreviewWritingDirection WritingHorizontal)] stVertSplit
            stHorizSplit.device.displaySettings.synced.scrollSyncEnabled `shouldBe` True
            let horizSplitHtml :: Text
                horizSplitHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () stHorizSplit (viewClient jaMessages stHorizSplit)))
            horizSplitHtml `shouldSatisfy` Txt.isInfixOf "tt-scroll-sync-btn tt-btn-active"
            horizSplitHtml `shouldNotSatisfy` Txt.isInfixOf ("disabled>" <> jaMessages.editorToolsUi.actionScrollSyncShort <> "</button>")

            -- Export modal renders HTML writing direction select only when ExportHtml is chosen and exports vertical HTML
            (stExportModal, _) <- runActionQueue env
                [ ExportModalAct OpenExportModal
                , ExportModalAct (SetExportTarget ExportHtml)
                , ExportModalAct (SetExportHtmlWritingDirection HtmlWritingVertical)
                ]
                stVertSplit
            stExportModal.device.exportOptions.htmlWritingDirection `shouldBe` HtmlWritingVertical
            let modalHtml :: Text
                modalHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () stExportModal (viewClient jaMessages stExportModal)))
            modalHtml `shouldSatisfy` Txt.isInfixOf "tt-export-html-writing-select"
            modalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.exportHtmlWritingVertical

            (stNarouModal, _) <- runActionQueue env [ExportModalAct (SetExportTarget ExportNarou)] stExportModal
            let narouModalHtml :: Text
                narouModalHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () stNarouModal (viewClient jaMessages stNarouModal)))
            narouModalHtml `shouldNotSatisfy` Txt.isInfixOf "tt-export-html-writing-select"

            (_, _) <- runActionQueue env [ExportModalAct ExecuteConvertedExport] stExportModal
            exported <- readIORef exportsRef
            length exported `shouldBe` 1
            case exported of
                [sp] -> sp.content `shouldSatisfy` Txt.isInfixOf "writing-mode: vertical-rl;"
                _    -> expectationFailure "Expected exactly one exported HTML spec"


    describe "M59 Markdown task checkbox visibility" $ do
        it "renders distinct checked/unchecked state classes, checkbox attributes, and scoped text wrappers in Miso preview" $ do
            let taskMd :: Text
                taskMd = Txt.unlines
                    [ "- [x] 完了タスク **強調** と `code`"
                    , ""
                    , "  完了タスクの2段落目"
                    , ""
                    , "  - [ ] 未完了サブタスク"
                    , ""
                    , "    子タスクの2段落目"
                    , "  - 通常の小項目"
                    , "- [X] 大文字チェック完了"
                    , "- [ ] 未完了タスク"
                    , "- [x]"
                    , "- [ ]"
                    , "- 通常項目"
                    , ""
                    , "1. [x] 番号付き完了タスク"
                    , "2. [ ] 番号付き未完了タスク"
                    , ""
                    , "> - [x] 引用内完了"
                    , "> - [ ] 引用内未完了"
                    ]
                previewHtml :: Text
                previewHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () () (renderMarkdownView taskMd)))
                checkedInputTag :: Text
                checkedInputTag = "<input type=\"checkbox\" class=\"tt-md-task-box tt-md-task-box-checked\" checked disabled/>"
                uncheckedInputTag :: Text
                uncheckedInputTag = "<input type=\"checkbox\" class=\"tt-md-task-box tt-md-task-box-unchecked\"  disabled/>"
            previewHtml `shouldSatisfy`
                Txt.isInfixOf ("<li class=\"tt-md-task-item tt-md-task-item-checked\">" <> checkedInputTag)
            previewHtml `shouldSatisfy`
                Txt.isInfixOf ("<li class=\"tt-md-task-item tt-md-task-item-unchecked\">" <> uncheckedInputTag)
            -- Multi-paragraph loose checked task emits direct child <p>, while nested unchecked child stays inside child <ul>
            previewHtml `shouldSatisfy`
                Txt.isInfixOf
                    ( "<span class=\"tt-md-task-text\">完了タスク <strong>強調</strong> と <code class=\"tt-md-inline-code\">code</code></span>"
                        <> "<p>完了タスクの2段落目</p>"
                        <> "<ul class=\"tt-md-list\"><li class=\"tt-md-task-item tt-md-task-item-unchecked\">"
                        <> uncheckedInputTag
                        <> "<span class=\"tt-md-task-text\">未完了サブタスク</span><p>子タスクの2段落目</p></li><li>通常の小項目</li></ul></li>"
                    )
            previewHtml `shouldSatisfy`
                Txt.isInfixOf (checkedInputTag <> "<span class=\"tt-md-task-text\">大文字チェック完了</span>")
            previewHtml `shouldSatisfy`
                Txt.isInfixOf (uncheckedInputTag <> "<span class=\"tt-md-task-text\">未完了タスク</span>")
            -- Empty task items must not emit empty text wrapper spans
            previewHtml `shouldSatisfy`
                Txt.isInfixOf ("<li class=\"tt-md-task-item tt-md-task-item-checked\">" <> checkedInputTag <> "</li>")
            previewHtml `shouldSatisfy`
                Txt.isInfixOf ("<li class=\"tt-md-task-item tt-md-task-item-unchecked\">" <> uncheckedInputTag <> "</li>")
            previewHtml `shouldSatisfy`
                (not . Txt.isInfixOf "<span class=\"tt-md-task-text\"></span>")
            -- Normal list items do not get task classes
            previewHtml `shouldSatisfy`
                Txt.isInfixOf "<li>通常項目</li>"
            -- Ordered task items also receive state classes and attributes
            previewHtml `shouldSatisfy`
                Txt.isInfixOf "<ol class=\"tt-md-list\""
            previewHtml `shouldSatisfy`
                Txt.isInfixOf ("<li class=\"tt-md-task-item tt-md-task-item-checked\">" <> checkedInputTag <> "<span class=\"tt-md-task-text\">番号付き完了タスク</span></li>")
            previewHtml `shouldSatisfy`
                Txt.isInfixOf ("<li class=\"tt-md-task-item tt-md-task-item-unchecked\">" <> uncheckedInputTag <> "<span class=\"tt-md-task-text\">番号付き未完了タスク</span></li></ol>")
            -- Quoted tasks also carry state classes
            previewHtml `shouldSatisfy`
                Txt.isInfixOf "<blockquote class=\"tt-md-quote\""
            previewHtml `shouldSatisfy`
                Txt.isInfixOf ("<ul class=\"tt-md-list\"><li class=\"tt-md-task-item tt-md-task-item-checked\">" <> checkedInputTag <> "<span class=\"tt-md-task-text\">引用内完了</span></li>")
            previewHtml `shouldSatisfy`
                Txt.isInfixOf (uncheckedInputTag <> "<span class=\"tt-md-task-text\">引用内未完了</span>")
            -- Vertical Miso preview with tate-chu-yoko preserves task wrapper and TCY inside .tt-md-task-text
            let verticalPreviewHtml :: Text
                verticalPreviewHtml = TxtEnc.decodeUtf8Lenient
                    ( LazyBS.toStrict
                        ( toHtmlWith () () ()
                            (renderLocatedMarkdownBlocksWithFullOptions defaultMarkdownPreviewOptions { mpoUseTcy = True } (parseMarkdownLocated "- [x] 12章の校正\n- [ ] 34頁の確認"))
                        )
                    )
            verticalPreviewHtml `shouldSatisfy`
                Txt.isInfixOf (checkedInputTag <> "<span class=\"tt-md-task-text\"><span class=\"tt-md-tcy\">12</span>章の校正</span>")
            verticalPreviewHtml `shouldSatisfy`
                Txt.isInfixOf (uncheckedInputTag <> "<span class=\"tt-md-task-text\"><span class=\"tt-md-tcy\">34</span>頁の確認</span>")

        it "exports matching high-visibility green task checkbox markup and CSS in horizontal and vertical standalone HTML" $ do
            let taskMd :: Text
                taskMd = Txt.unlines
                    [ "- [x] 親タスク完了 `code`"
                    , ""
                    , "  親タスク2段落目"
                    , ""
                    , "  - [ ] 子タスク未完了"
                    , "- [ ] 単独未完了"
                    , "- [x]"
                    , "- 通常箇条書き"
                    , ""
                    , "1. [x] 番号付き完了"
                    , "2. [ ] 番号付き未完了"
                    ]
                blocks :: [MarkdownBlock]
                blocks = parseMarkdown taskMd
                horizHtml :: Text
                horizHtml = renderStandaloneHtmlDocumentWithOptions "タスク確認" HtmlBoutenCss HtmlWritingHorizontal False blocks
                vertHtml :: Text
                vertHtml = renderStandaloneHtmlDocumentWithOptions "縦タスク確認" HtmlBoutenCss HtmlWritingVertical False blocks
            -- Markup structure and CSS in both horizontal and vertical exports
            horizHtml `shouldSatisfy`
                Txt.isInfixOf "<li class=\"tt-md-task-item tt-md-task-item-checked\"><input type=\"checkbox\" class=\"tt-md-task-box tt-md-task-box-checked\" checked disabled><span class=\"tt-md-task-text\">親タスク完了 <code>code</code></span><p>親タスク2段落目</p>"
            vertHtml `shouldSatisfy`
                Txt.isInfixOf "<li class=\"tt-md-task-item tt-md-task-item-checked\"><input type=\"checkbox\" class=\"tt-md-task-box tt-md-task-box-checked\" checked disabled><span class=\"tt-md-task-text\">親タスク完了 <code>code</code></span><p>親タスク<span class=\"tt-md-tcy\">2</span>段落目</p>"
            forM_ [horizHtml, vertHtml] $ \ htmlDoc -> do
                htmlDoc `shouldSatisfy`
                    Txt.isInfixOf "<li class=\"tt-md-task-item tt-md-task-item-unchecked\"><input type=\"checkbox\" class=\"tt-md-task-box tt-md-task-box-unchecked\" disabled><span class=\"tt-md-task-text\">子タスク未完了</span>"
                htmlDoc `shouldSatisfy`
                    Txt.isInfixOf "<li class=\"tt-md-task-item tt-md-task-item-checked\"><input type=\"checkbox\" class=\"tt-md-task-box tt-md-task-box-checked\" checked disabled></li>"
                htmlDoc `shouldSatisfy`
                    Txt.isInfixOf "<li>通常箇条書き</li>"
                htmlDoc `shouldSatisfy`
                    Txt.isInfixOf "<ol>\n<li class=\"tt-md-task-item tt-md-task-item-checked\"><input type=\"checkbox\" class=\"tt-md-task-box tt-md-task-box-checked\" checked disabled><span class=\"tt-md-task-text\">番号付き完了</span></li>"
                htmlDoc `shouldSatisfy`
                    Txt.isInfixOf "<li class=\"tt-md-task-item tt-md-task-item-unchecked\"><input type=\"checkbox\" class=\"tt-md-task-box tt-md-task-box-unchecked\" disabled><span class=\"tt-md-task-text\">番号付き未完了</span></li>\n</ol>"
                -- Green palette tokens, dark mode, print exact color adjust & light color-scheme, forced-colors, inline code contrast, no data: URI, no strikethrough
                htmlDoc `shouldSatisfy` Txt.isInfixOf "--tt-task-checked-bg: #15803d;"
                htmlDoc `shouldSatisfy` Txt.isInfixOf "--tt-task-checked-bg: #229144;"
                htmlDoc `shouldSatisfy` Txt.isInfixOf "--tt-task-unchecked-bg: #111827;"
                htmlDoc `shouldSatisfy` Txt.isInfixOf "--tt-task-checked-text: #9ca3af;"
                htmlDoc `shouldSatisfy` Txt.isInfixOf "color-scheme: light; --tt-task-checked-bg: #15803d;"
                htmlDoc `shouldSatisfy` Txt.isInfixOf "--tt-task-unchecked-border: #334155;"
                htmlDoc `shouldSatisfy` Txt.isInfixOf "--tt-task-checked-text: #475569;"
                htmlDoc `shouldSatisfy` Txt.isInfixOf "background: #f3f4f6; color: #334155;"
                htmlDoc `shouldSatisfy` Txt.isInfixOf "pre code { padding: 0; background: transparent; color: inherit; }"
                htmlDoc `shouldSatisfy` Txt.isInfixOf "pre, code { background: #1f2937; color: #e5e7eb; }"
                htmlDoc `shouldSatisfy` Txt.isInfixOf "clip-path: polygon("
                htmlDoc `shouldSatisfy` Txt.isInfixOf "print-color-adjust: exact;"
                htmlDoc `shouldSatisfy` Txt.isInfixOf "@media (forced-colors: active)"
                htmlDoc `shouldSatisfy` Txt.isInfixOf ".tt-md-task-item-checked > .tt-md-task-text, .tt-md-task-item-checked > p { color: var(--tt-task-checked-text); }"
                htmlDoc `shouldSatisfy` Txt.isInfixOf "-webkit-writing-mode: horizontal-tb; writing-mode: horizontal-tb;"
                htmlDoc `shouldSatisfy` (not . Txt.isInfixOf "data:image/svg+xml")
                htmlDoc `shouldSatisfy` (not . Txt.isInfixOf "line-through")
                -- Dark media block must come AFTER base code rule and BEFORE @media print so cascade overrides work properly
                let (beforeDark, afterDark) = Txt.breakOn "@media (prefers-color-scheme: dark)" htmlDoc
                beforeDark `shouldSatisfy` Txt.isInfixOf "background: #f3f4f6; color: #334155;"
                afterDark  `shouldSatisfy` Txt.isInfixOf "@media print"
            -- Writing-direction-specific task alignment CSS (including nested list rules)
            horizHtml `shouldSatisfy` Txt.isInfixOf ".tt-md-task-item { list-style: none; margin-left: -1.2rem; }"
            horizHtml `shouldSatisfy` Txt.isInfixOf "li > ul > .tt-md-task-item, li > ol > .tt-md-task-item { margin-left: 0; }"
            vertHtml  `shouldSatisfy` Txt.isInfixOf ".tt-md-task-item { list-style: none; margin-left: 0; margin-top: -1.2rem; }"
            vertHtml  `shouldSatisfy` Txt.isInfixOf "li > ul > .tt-md-task-item, li > ol > .tt-md-task-item { margin-top: 0; }"
            vertHtml  `shouldSatisfy` Txt.isInfixOf ".tt-md-task-box { margin: 0 0 0.48rem 0; vertical-align: middle; }"


    describe "M67 Phase 1: PlainText preview, extended Markdown, interactive task toggle, and syntax highlighting" $ do
        it "tokenizes all 13 CodeHighlight language families losslessly, enforces the 128 KiB cap, and satisfies QuickCheck roundtrip" $ do
            parseHighlightLanguage (Just "ts") `shouldBe` Just LangJavaScript
            parseHighlightLanguage (Just "ts title=demo.ts") `shouldBe` Just LangJavaScript
            parseHighlightLanguage (Just "json") `shouldBe` Just LangJson
            parseHighlightLanguage (Just "html") `shouldBe` Just LangHtml
            parseHighlightLanguage (Just "css") `shouldBe` Just LangCss
            parseHighlightLanguage (Just "py") `shouldBe` Just LangPython
            parseHighlightLanguage (Just "hs") `shouldBe` Just LangHaskell
            parseHighlightLanguage (Just "bash") `shouldBe` Just LangShell
            parseHighlightLanguage (Just "sql") `shouldBe` Just LangSql
            parseHighlightLanguage (Just "yml") `shouldBe` Just LangYaml
            parseHighlightLanguage (Just "rs") `shouldBe` Just LangRust
            parseHighlightLanguage (Just "golang") `shouldBe` Just LangGo
            parseHighlightLanguage (Just "cpp") `shouldBe` Just LangCLike
            parseHighlightLanguage (Just "patch") `shouldBe` Just LangDiff
            parseHighlightLanguage (Just "unknown-lang") `shouldBe` Nothing
            parseHighlightLanguage Nothing `shouldBe` Nothing

            let hsToks = tokenizeCodeBlock (Just "haskell") "module Main where\n-- comment\nmain = putStrLn \"hi\""
            Txt.concat (map snd hsToks) `shouldBe` "module Main where\n-- comment\nmain = putStrLn \"hi\""
            map fst hsToks `shouldContain` [TokKeyword]
            map fst hsToks `shouldContain` [TokType]
            map fst hsToks `shouldContain` [TokComment]
            map fst hsToks `shouldContain` [TokString]
            codeTokenClassName TokKeyword `shouldBe` Just "tt-syn-keyword"
            codeTokenClassName TokPlain `shouldBe` Nothing

            let diffToks = tokenizeCodeBlock (Just "diff") "@@ -1,2 +1,2 @@\n-old\n+new\n ctx"
            Txt.concat (map snd diffToks) `shouldBe` "@@ -1,2 +1,2 @@\n-old\n+new\n ctx"
            map fst diffToks `shouldContain` [TokMeta]
            map fst diffToks `shouldContain` [TokDiffDel]
            map fst diffToks `shouldContain` [TokDiffAdd]

            -- CSS url(https://...) is not mistaken for a // comment; Go raw backtick strings do not escape \" or \`
            let cssToks = tokenizeCodeBlock (Just "css") "background: url(https://example.com/a.png);"
            Txt.concat (map snd cssToks) `shouldBe` "background: url(https://example.com/a.png);"
            map fst cssToks `shouldNotSatisfy` elem TokComment
            let goToks = tokenizeCodeBlock (Just "go") "s := `raw\\` + \"ok\""
            Txt.concat (map snd goToks) `shouldBe` "s := `raw\\` + \"ok\""
            goToks `shouldContain` [(TokString, "`raw\\`")]
            goToks `shouldContain` [(TokString, "\"ok\"")]

            let hugeSrc :: Text
                hugeSrc = Txt.replicate (maxHighlightBytes + 64) "a"
            tokenizeCodeBlock (Just "js") hugeSrc `shouldBe` [(TokPlain, hugeSrc)]

        it "reconstructs arbitrary strings losslessly from tokenizeCodeBlock across all languages (QuickCheck)" $
            property $ \ (rawStr :: String) (langIdx :: Int) ->
                let allLangs :: [Maybe Text]
                    allLangs =
                        [ Nothing, Just "js", Just "json", Just "html", Just "css"
                        , Just "python", Just "haskell", Just "bash", Just "sql"
                        , Just "yaml", Just "rust", Just "go", Just "c", Just "diff"
                        ]
                    chosen :: Maybe Text
                    chosen = case drop (abs langIdx `mod` length allLangs) allLangs of
                        (l : _) -> l
                        []      -> Nothing
                    srcTxt :: Text
                    srcTxt = Txt.pack rawStr
                in  Txt.concat (map snd (tokenizeCodeBlock chosen srcTxt)) == srcTxt

        it "parses and renders YAML Frontmatter, CJK soft-break suppression, GFM breaks, footnotes, callouts, ref links, [TOC], link titles, and code highlighting" $ do
            let richMd :: Text
                richMd = Txt.unlines
                    [ "---"
                    , "title: \"テスト記事\""
                    , "tags:"
                    , "  - 小説"
                    , "  - Haskell"
                    , "---"
                    , ""
                    , "[TOC]"
                    , ""
                    , "# 第一章"
                    , ""
                    , "日本語の"
                    , "文章と"
                    , "English"
                    , "words[^a]と[参照][ref1]および![図][img1]。"
                    , ""
                    , "> [!WARNING] 注意タイトル"
                    , "> 本文の[リンク](https://example.com/a \"詳細説明\")です[^b]。"
                    , ""
                    , "```haskell"
                    , "let x = 42 -- 答え"
                    , "```"
                    , ""
                    , "[ref1]: https://example.com/ref \"参照タイトル\""
                    , "[img1]: https://example.com/img.png \"画像タイトル\""
                    , "[evil]: javascript:alert(1)"
                    , "[^b]: 二番目の脚注"
                    , "[^a]: 最初の脚注"
                    , "  継続行です"
                    , "[^unused]: 未使用の脚注"
                    ]
                blocks :: [LocatedMarkdownBlock]
                blocks = parseMarkdownLocated richMd

                misoHtml :: Text
                misoHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () () (renderLocatedMarkdownBlocksWithFullOptions defaultMarkdownPreviewOptions blocks)))

                misoGfmHtml :: Text
                misoGfmHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () () (renderLocatedMarkdownBlocksWithFullOptions (defaultMarkdownPreviewOptions { mpoGfmBreaks = True }) blocks)))

                standaloneHtml :: Text
                standaloneHtml = renderStandaloneHtmlDocumentWithOptions "テスト" HtmlBoutenCss HtmlWritingHorizontal False (map (.block) blocks)

                standaloneGfmHtml :: Text
                standaloneGfmHtml = renderStandaloneHtmlDocumentWithOptions "テスト" HtmlBoutenCss HtmlWritingHorizontal True (map (.block) blocks)

            -- 1. YAML Frontmatter card & non-false-positive on thematic break
            case blocks of
                (LocatedMarkdownBlock 1 6 (MdFrontmatter fields) : _) ->
                    fields `shouldBe` [("title", "テスト記事"), ("tags", "小説, Haskell")]
                other -> expectationFailure ("Expected MdFrontmatter first, got: " <> show (take 2 other))
            take 1 (parseMarkdown "---\n普通の段落\nKey: value\n---") `shouldBe` [MdThematicBreak]

            -- 2. CJK soft-break suppression (no space between 日本語の & 文章と, space preserved between English & words)
            misoHtml `shouldSatisfy` Txt.isInfixOf "日本語の文章と"
            misoHtml `shouldNotSatisfy` Txt.isInfixOf "日本語の 文章と"
            misoHtml `shouldSatisfy` Txt.isInfixOf "English words"
            standaloneHtml `shouldSatisfy` Txt.isInfixOf "日本語の文章と"
            standaloneHtml `shouldSatisfy` Txt.isInfixOf "English words"
            -- GFM breaks mode inserts <br> (Miso serializes void <br/>, standalone HTML emits <br>)
            misoGfmHtml `shouldSatisfy` Txt.isInfixOf "日本語の<br/>"
            standaloneGfmHtml `shouldSatisfy` Txt.isInfixOf "日本語の<br>"

            -- 3. Footnotes ordered by first reference ([^a] -> 1, [^b] -> 2), unused omitted, backref present
            misoHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-md-fnref-1\""
            misoHtml `shouldSatisfy` Txt.isInfixOf "href=\"#tt-md-fn-1\">[1]</a>"
            misoHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-md-fn-1\""
            misoHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-md-fn-2\""
            misoHtml `shouldSatisfy` Txt.isInfixOf "href=\"#tt-md-fnref-1\""
            misoHtml `shouldNotSatisfy` Txt.isInfixOf "未使用の脚注"
            standaloneHtml `shouldSatisfy` Txt.isInfixOf "tt-md-footnotes"

            -- 4. Callout, [TOC], reference links/images, title attribute, XSS safe rejection
            misoHtml `shouldSatisfy` Txt.isInfixOf "tt-md-callout tt-md-callout-warning"
            misoHtml `shouldSatisfy` Txt.isInfixOf "注意タイトル"
            misoHtml `shouldSatisfy` Txt.isInfixOf "class=\"tt-md-toc\""
            misoHtml `shouldSatisfy` Txt.isInfixOf "href=\"#tt-md-h-第一章\""
            misoHtml `shouldSatisfy` Txt.isInfixOf "href=\"https://example.com/ref\" title=\"参照タイトル\""
            misoHtml `shouldSatisfy` Txt.isInfixOf "title=\"画像タイトル\""
            misoHtml `shouldSatisfy` Txt.isInfixOf "title=\"詳細説明\""
            parseMarkdown "[bad][evil]\n\n[evil]: javascript:alert(1)" `shouldBe` [MdParagraph [InlineText "[bad][evil]"]]

            -- 5. Code block syntax highlighting in Miso preview, standalone HTML, and cross-token search overlay
            misoHtml `shouldSatisfy` Txt.isInfixOf "class=\"tt-syn-keyword\">let</span>"
            misoHtml `shouldSatisfy` Txt.isInfixOf "class=\"tt-syn-literal\">42</span>"
            misoHtml `shouldSatisfy` Txt.isInfixOf "class=\"tt-syn-comment\">-- 答え</span>"
            standaloneHtml `shouldSatisfy` Txt.isInfixOf "class=\"tt-syn-keyword\">let</span>"

            let searchSpec :: PreviewSearchSpec
                searchSpec = PreviewSearchSpec
                    { psQuery         = "let x"
                    , psCaseSensitive = False
                    , psWholeWord     = False
                    , psActiveMatch   = 1
                    }
                searchRes :: PreviewSearchResult
                searchRes = evaluatePreviewSearch searchSpec blocks
                searchHtml :: Text
                searchHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () () (renderLocatedMarkdownBlocksWithFullOptions (defaultMarkdownPreviewOptions { mpoSearchSpec = Just searchSpec }) blocks)))
            searchRes.psMatchCount `shouldBe` 1
            Txt.count "<mark " searchHtml `shouldBe` 1
            searchHtml `shouldSatisfy` Txt.isInfixOf "data-preview-match-active=\"true\""
            searchHtml `shouldSatisfy` Txt.isInfixOf "class=\"tt-syn-keyword\">let</span>"

            -- 6. Novel plain text omits Frontmatter and [TOC]
            let novelTxt :: Text
                novelTxt = renderBlocksAsNovelPlainText RubyAozoraAuto BoutenToRubyDots (map (.block) blocks)
            novelTxt `shouldNotSatisfy` Txt.isInfixOf "テスト記事"
            novelTxt `shouldSatisfy` Txt.isInfixOf "第一章"

            -- 7. Multi-line footnotes with task items NEVER receive interactive taskSourceLine; duplicate citations emit unique ref IDs
            let multiFnMd :: Text
                multiFnMd = Txt.unlines
                    [ "本文[^1]と再参照[^1]"
                    , ""
                    , "[^1]: 脚注先頭"
                    , "  - [ ] 脚注内タスク1"
                    , "  - [x] 脚注内タスク2"
                    ]
                multiFnBlocks :: [LocatedMarkdownBlock]
                multiFnBlocks = parseMarkdownLocated multiFnMd
                multiFnHtml :: Text
                multiFnHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () ()
                        (renderLocatedMarkdownBlocksWithFullOptions
                            (defaultMarkdownPreviewOptions
                                { mpoTaskToggle = Just (TaskToggleConfig (const "toggle") (EditorAct . TogglePreviewTaskCheckbox))
                                })
                            multiFnBlocks)))
            multiFnHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-md-fnref-1\""
            multiFnHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-md-fnref-1-2\""
            multiFnHtml `shouldNotSatisfy` Txt.isInfixOf "tt-md-task-box-interactive"
            multiFnHtml `shouldSatisfy` Txt.isInfixOf "disabled"

        it "parses PlainText with ruby/bouten only, toggles task checkboxes directly with Undo preservation, and persists markdownGfmBreaks" $ do
            -- 1. parsePlainTextLocated ignores Markdown syntax while rendering ruby/bouten & source lines
            let plainBody :: Text
                plainBody = "# 見出しではない\n｜漢字《かんじ》と《《傍点》》\n\n二段落目"
                plainBlocks :: [LocatedMarkdownBlock]
                plainBlocks = parsePlainTextLocated plainBody
            plainBlocks `shouldBe`
                [ LocatedMarkdownBlock 1 2 (MdParagraph
                    [ InlineText "# 見出しではない"
                    , InlineHardBreak
                    , InlineRuby "漢字" "かんじ"
                    , InlineText "と"
                    , InlineBouten "傍点"
                    ])
                , LocatedMarkdownBlock 4 4 (MdParagraph [InlineText "二段落目"])
                ]

            -- 2. toggleTaskListAtLine preserves line endings, indentation, blockquotes, and rejects non-tasks
            toggleTaskListAtLine 1 "- [ ] todo\r\n- [x] done" `shouldBe` Just "- [x] todo\r\n- [x] done"
            toggleTaskListAtLine 2 "- [ ] todo\r\n  1. [X] done" `shouldBe` Just "- [ ] todo\r\n  1. [ ] done"
            toggleTaskListAtLine 1 "> - [ ] quoted" `shouldBe` Just "> - [x] quoted"
            toggleTaskListAtLine 1 "- [ ]\ttabbed" `shouldBe` Just "- [x]\ttabbed"
            case parseMarkdown "- [ ]\ttabbed" of
                [MdUnorderedList [ListItem (Just False) (Just 1) [InlineText "tabbed"] []]] -> pure ()
                other -> expectationFailure ("Expected tabbed task list item, got: " <> show other)
            toggleTaskListAtLine 1 "- regular item" `shouldBe` Nothing
            toggleTaskListAtLine 0 "- [ ] zero" `shouldBe` Nothing

            -- 3. MVU TogglePreviewTaskCheckbox toggles draft body, syncs CodeMirror with resetHistory=False, and guards read-only
            doc <- mkSampleDocument "doc-m67-task" "タスク文書"
            let taskDoc :: Document
                taskDoc = withDocBody (DocumentBody "- [ ] 項目1\n- [x] 項目2") doc
            authBase <- mkAuthenticatedState
            savedDsRef <- newIORef ([] :: [DisplaySettings])
            (baseEnv, _, cmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { saveDisplaySettings = \ ds -> modifyIORef' savedDsRef (\ xs -> xs <> [ds])
                        }
                    }
            (stSplitTask, _) <- runActionQueue env
                [ DocumentsAct (SetEditorViewMode ModeSplit) ]
                (withEditorDoc taskDoc authBase)
            let editablePreviewHtml :: Text
                editablePreviewHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () stSplitTask (viewClient jaMessages stSplitTask)))
            editablePreviewHtml `shouldSatisfy` Txt.isInfixOf "tt-md-task-box-interactive"
            editablePreviewHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.previewTaskMarkDoneAria

            writeIORef cmdRef []
            (stToggled, _) <- runActionQueue env [EditorAct (TogglePreviewTaskCheckbox 1)] stSplitTask
            toText (activeDraftOrEmpty stToggled).body `shouldBe` "- [x] 項目1\n- [x] 項目2"
            isActiveBodyDirty stToggled `shouldBe` True
            stToggled.device.editorSyncVersion `shouldBe` (stSplitTask.device.editorSyncVersion + 1)
            cmdsToggle <- readIORef cmdRef
            case cmdsToggle of
                [CmdSyncDocument payload] -> do
                    payload.body `shouldBe` "- [x] 項目1\n- [x] 項目2"
                    payload.resetHistory `shouldBe` False
                other -> expectationFailure ("Expected single CmdSyncDocument with resetHistory=False, got: " <> show other)

            -- Trashed (read-only) document disables interactive task toggle in view and ignores action
            let trashedTaskDoc :: Document
                trashedTaskDoc = withDocDeletedAt (Just sampleUtcTime) taskDoc
                stTrashedTask :: ClientState
                stTrashedTask = mapActiveEditor (\ ed -> ed { selectedDoc = trashedTaskDoc }) stSplitTask
                trashedHtml :: Text
                trashedHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () stTrashedTask (viewClient jaMessages stTrashedTask)))
            trashedHtml `shouldNotSatisfy` Txt.isInfixOf "tt-md-task-box-interactive"
            (stTrashedAfter, _) <- runActionQueue env [EditorAct (TogglePreviewTaskCheckbox 1)] stTrashedTask
            toText (activeDraftOrEmpty stTrashedAfter).body `shouldBe` "- [ ] 項目1\n- [x] 項目2"

            -- Pending debounced editor body MUST be flushed before TogglePreviewTaskCheckbox runs (no lost keystrokes)
            let pendingEditBody :: PendingEditorBody
                pendingEditBody = PendingEditorBody
                    { body        = "追加した見出し\n- [ ] 項目1\n- [x] 項目2"
                    , stats       = computeTextStats "追加した見出し\n- [ ] 項目1\n- [x] 項目2"
                    , docId       = Just (toText taskDoc.id)
                    , syncVersion = Just stSplitTask.device.editorSyncVersion
                    }
                flushTaskEnv :: ClientEnv
                flushTaskEnv = env { consumePendingBody = pure (Just pendingEditBody) }
            (stFlushedToggle, _) <- runActionQueue flushTaskEnv
                [ EditorAct (TogglePreviewTaskCheckbox 2) ]
                (mapActiveEditor (\ ed -> ed { hasPendingEditorBody = True }) stSplitTask)
            hasPendingBody stFlushedToggle `shouldBe` False
            toText (activeDraftOrEmpty stFlushedToggle).body `shouldBe` "追加した見出し\n- [x] 項目1\n- [x] 項目2"

            -- 4. SetMarkdownGfmBreaks persists device-local DisplaySettings, roundtrips JSON, and flows into ExportHtml
            exportsRef <- newIORef ([] :: [ExportSpec])
            let exportEnv :: ClientEnv
                exportEnv = env
                    { fileTransfer = env.fileTransfer
                        { exportFile = \ sp -> do
                            modifyIORef' exportsRef (\ xs -> xs <> [sp])
                            pure (Right ())
                        }
                    }
            (stGfmOn, _) <- runActionQueue exportEnv [DisplayAct (SetMarkdownGfmBreaks True)] stSplitTask
            stGfmOn.device.displaySettings.device.markdownGfmBreaks `shouldBe` True
            savedDs <- readIORef savedDsRef
            map (\ ds -> ds.device.markdownGfmBreaks) savedDs `shouldBe` [True]
            decodeDisplaySettingsJson (encodeDisplaySettingsJson stGfmOn.device.displaySettings) `shouldBe` stGfmOn.device.displaySettings
            (decodeDisplaySettingsJson "{}").device.markdownGfmBreaks `shouldBe` False

            let stExportGfm :: ClientState
                stExportGfm =
                    mapActiveEditor (\ ed -> ed { draft = withDraftBody (DocumentBody "一行目\n二行目") ed.draft })
                        (withDev (\ d -> d { exportOptions = d.exportOptions { target = ExportHtml } }) stGfmOn)
            (_, _) <- runActionQueue exportEnv [ExportModalAct ExecuteConvertedExport] stExportGfm
            exportedSpecs <- readIORef exportsRef
            case exportedSpecs of
                [sp] -> sp.content `shouldSatisfy` Txt.isInfixOf "一行目<br>\n二行目"
                other -> expectationFailure ("Expected 1 exported HTML spec, got: " <> show (length other))

            -- 5. UpdateDraftFormat Markdown <-> PlainText in ModeSplit & ModePreview updates cachedPreviewFormat,
            -- preserves docViewModes, and updates preview search matches cleanly
            let stFmtSearch :: ClientState
                stFmtSearch =
                    mapActiveEditor (\ ed -> ed { draft = withDraftBody (DocumentBody "# タイトル\n本文語") ed.draft })
                        (withWs (\ ws -> ws
                            { editor = ws.editor
                                { editorViewMode = ModePreview
                                , searchPanel    = mkTestSearchPanel "#" 0 0 Nothing
                                }
                            , cache  = ws.cache { docViewModes = Map.singleton taskDoc.id ModePreview }
                            }) stSplitTask)
            (stSwitchedPlain, _) <- runActionQueue env [DocumentsAct (UpdateDraftFormat FormatPlainText)] stFmtSearch
            wsSwitchedPlain <- expectWorkspace stSwitchedPlain
            wsSwitchedPlain.editor.editorViewMode `shouldBe` ModePreview
            wsSwitchedPlain.editor.previewCache.cachedPreviewFormat `shouldBe` FormatPlainText
            Map.lookup taskDoc.id wsSwitchedPlain.cache.docViewModes `shouldBe` Just ModePreview
            wsSwitchedPlain.editor.searchPanel.matchCount `shouldBe` 1
            (stSwitchedBackMd, _) <- runActionQueue env [DocumentsAct (UpdateDraftFormat FormatMarkdown)] stSwitchedPlain
            wsSwitchedBackMd <- expectWorkspace stSwitchedBackMd
            wsSwitchedBackMd.editor.editorViewMode `shouldBe` ModePreview
            wsSwitchedBackMd.editor.previewCache.cachedPreviewFormat `shouldBe` FormatMarkdown
            wsSwitchedBackMd.editor.searchPanel.matchCount `shouldBe` 0

            -- 5. PlainText vertical preview renders mode switch, vertical button, ruby, and TCY
            let plainDoc :: Document
                plainDoc = withDocumentSummary
                    (\ sm -> sm
                        { format    = FormatPlainText
                        , lifecycle = DocActive False
                        })
                    (withDocBody (DocumentBody "第12章\n｜漢字《かんじ》と《《強調》》") taskDoc)
            (stPlainVert, _) <- runActionQueue env
                [ DocumentsAct (SetEditorViewMode ModePreview) ]
                (withDev (\ d -> d { displaySettings = defaultDisplaySettings { synced = defaultSyncedDisplayPrefs { previewWritingDirection = WritingVertical } } }) $
                    withWs (\ ws -> ws { editor = ws.editor { activeEditor = Just (mkCleanActiveEditor plainDoc) } }) authBase)
            let plainVertHtml :: Text
                plainVertHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () stPlainVert (viewClient jaMessages stPlainVert)))
                plainPalCmds :: [QuickCommandCandidate ClientAction]
                plainPalCmds = buildPaletteCommands jaMessages stPlainVert
                findCmdDisabled :: AppCommandId -> Maybe Bool
                findCmdDisabled targetId =
                    case filter (\ c -> c.key == PalKeyApp targetId) plainPalCmds of
                        (c : _) -> Just c.isDisabled
                        []      -> Nothing
            plainVertHtml `shouldSatisfy` Txt.isInfixOf "tt-mode-switch"
            plainVertHtml `shouldSatisfy` Txt.isInfixOf "tt-md-preview-vertical"
            plainVertHtml `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-md-tcy\">12</span>"
            plainVertHtml `shouldSatisfy` Txt.isInfixOf "<ruby class=\"tt-md-ruby\">漢字"
            plainVertHtml `shouldSatisfy` Txt.isInfixOf "tt-md-bouten"
            findCmdDisabled AppCmdModePreview `shouldBe` Just False
            findCmdDisabled AppCmdToggleVerticalPreview `shouldBe` Just False
            findCmdDisabled AppCmdToggleOutline `shouldBe` Just True


    describe "M67 Phase 2: Vertical paragraph indent, ScToggleTaskDone, table/list commands, and helper bar" $ do
        it "marks dialogue and fullwidth-space paragraphs with tt-md-p-noindent while leaving prose paragraphs indentable" $ do
            let md :: Text
                md = Txt.unlines
                    [ "通常の地の文段落です。"
                    , ""
                    , "「会話文は字下げしない」"
                    , ""
                    , "　すでに全角空白で字下げ済みの段落。"
                    , ""
                    , "｜漢字《かんじ》で始まる地の文。"
                    ]
                htmlOut :: Text
                htmlOut = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () () (renderLocatedMarkdownBlocksWithFullOptions defaultMarkdownPreviewOptions { mpoUseTcy = True } (parseMarkdownLocated md))))
            htmlOut `shouldSatisfy` Txt.isInfixOf "<p data-source-line=\"1\" data-source-line-end=\"1\" >通常の地の文段落です。</p>"
            htmlOut `shouldSatisfy` Txt.isInfixOf "<p class=\"tt-md-p-noindent\" data-source-line=\"3\" data-source-line-end=\"3\" >「会話文は字下げしない」</p>"
            htmlOut `shouldSatisfy` Txt.isInfixOf "<p class=\"tt-md-p-noindent\" data-source-line=\"5\" data-source-line-end=\"5\" >　すでに全角空白で字下げ済みの段落。</p>"
            htmlOut `shouldSatisfy` Txt.isInfixOf "<p data-source-line=\"7\" data-source-line-end=\"7\" ><ruby"

        it "integrates ScToggleTaskDone (Mod+Alt+9) conflict-free alongside ScChecklist and encodes table/task/list commands & macros" $ do
            shortcutIdToKey ScToggleTaskDone `shouldBe` "toggle_task_done"
            shortcutIdFromKey "toggle_task_done" `shouldBe` Just ScToggleTaskDone
            shortcutPrimaryKey PlatformStandard ScToggleTaskDone `shouldBe` "Ctrl+Alt+9"
            shortcutPrimaryKey PlatformMac ScToggleTaskDone `shouldBe` "⌘⌥9"
            forM_ [PlatformStandard, PlatformMac] $ \ plat -> do
                let chords = defaultKeyChords plat ScToggleTaskDone
                chords `shouldBe` [KeyChord True True False (KeyDigit 9)]
                forM_ chords $ \ ch -> do
                    validateKeyChord plat ch `shouldBe` Right ()
                    findConflictingTargets plat Map.empty Set.empty (TargetBuiltin ScToggleTaskDone) ch `shouldBe` []
            encodeEditorCommandJson CmdToggleTaskDone `shouldBe` "{\"type\":\"toggleTaskDone\"}"
            encodeEditorCommandJson CmdInsertMarkdownTable `shouldBe` "{\"type\":\"insertMarkdownTable\"}"
            encodeEditorCommandJson (CmdTableEdit TableAddRowBelow) `shouldBe` "{\"op\":\"addRowBelow\",\"type\":\"tableEdit\"}"
            encodeEditorCommandJson (CmdTableEdit TableDeleteColumn) `shouldBe` "{\"op\":\"deleteColumn\",\"type\":\"tableEdit\"}"
            encodeEditorCommandJson CmdRenumberOrderedList `shouldBe` "{\"type\":\"renumberOrderedList\"}"
            Aeson.eitherDecode (Aeson.encode (MacroMarkdownCmd MacroToggleTaskDone))
                `shouldBe` Right (MacroMarkdownCmd MacroToggleTaskDone)
            summarizeMacroStep (MacroMarkdownCmd MacroToggleTaskDone) `shouldBe` "md:toggle-task-done"

        it "persists verticalParagraphIndent device-locally and dispatches table/task/list actions via MVU and command palette" $ do
            savedDsRef <- newIORef ([] :: [DisplaySettings])
            (baseEnv, _, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 204 "")))
                (pure (Right []))
                (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { saveDisplaySettings = \ ds ->
                            modifyIORef' savedDsRef (\ xs -> xs <> [ds])
                        }
                    }
            authBase <- mkAuthenticatedState
            baseDoc <- mkSampleDocument "doc-m67-p2" "M67 Phase 2 テスト"
            let mdDoc :: Document
                mdDoc = withDocBody (DocumentBody "- [ ] タスク\n1. 項目") baseDoc
                stEdit :: ClientState
                stEdit = withWs (\ ws -> ws
                    { editor = ws.editor
                        { activeEditor   = Just (mkCleanActiveEditor mdDoc)
                        , editorViewMode = ModeEdit
                        }
                    }) authBase
            -- 1. SetVerticalParagraphIndent persists device-local setting and roundtrips JSON
            (stIndentOn, _) <- runActionQueue env [DisplayAct (SetVerticalParagraphIndent True)] stEdit
            stIndentOn.device.displaySettings.device.verticalParagraphIndent `shouldBe` True
            savedDs <- readIORef savedDsRef
            map (\ ds -> ds.device.verticalParagraphIndent) savedDs `shouldBe` [True]
            decodeDisplaySettingsJson (encodeDisplaySettingsJson stIndentOn.device.displaySettings) `shouldBe` stIndentOn.device.displaySettings
            (decodeDisplaySettingsJson "{}").device.verticalParagraphIndent `shouldBe` False

            -- 2. Helper bar renders Table button and MVU dispatches task/table/list commands
            let editHtml :: Text
                editHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () stIndentOn (viewClient jaMessages stIndentOn)))
            editHtml `shouldSatisfy` Txt.isInfixOf ">表</button>"

            (_, _) <- runActionQueue env
                [ EditorAct ToggleTaskDone
                , EditorAct InsertMarkdownTable
                , EditorAct (ApplyTableEdit TableAddRowBelow)
                , EditorAct (ApplyTableEdit TableDeleteRow)
                , EditorAct (ApplyTableEdit TableAddColumnRight)
                , EditorAct (ApplyTableEdit TableDeleteColumn)
                , EditorAct RenumberOrderedList
                ]
                stIndentOn
            sentCmds <- readIORef cmdRef
            sentCmds `shouldBe`
                [ CmdToggleTaskDone
                , CmdInsertMarkdownTable
                , CmdTableEdit TableAddRowBelow
                , CmdTableEdit TableDeleteRow
                , CmdTableEdit TableAddColumnRight
                , CmdTableEdit TableDeleteColumn
                , CmdRenumberOrderedList
                ]

            -- 3. Palette commands enabled in editable Markdown and disabled in PlainText or ModePreview
            let mdCmds :: [QuickCommandCandidate ClientAction]
                mdCmds = buildPaletteCommands jaMessages stIndentOn
                plainCmds :: [QuickCommandCandidate ClientAction]
                plainCmds = buildPaletteCommands jaMessages (mapActiveEditor (\ ed -> ed { draft = withDraftFormat FormatPlainText ed.draft }) stIndentOn)
                isDisabledIn :: [QuickCommandCandidate ClientAction] -> AppCommandId -> Maybe Bool
                isDisabledIn cs cid = case filter (\ c -> c.key == PalKeyApp cid) cs of
                    (c : _) -> Just c.isDisabled
                    []      -> Nothing
            forM_
                [ AppCmdToggleTaskDone
                , AppCmdInsertTable
                , AppCmdTableAddRow
                , AppCmdTableDeleteRow
                , AppCmdTableAddColumn
                , AppCmdTableDeleteColumn
                , AppCmdRenumberOrderedList
                ]
                $ \ cid -> do
                    isDisabledIn mdCmds cid `shouldBe` Just False
                    isDisabledIn plainCmds cid `shouldBe` Just True


    describe "M67 Phase 3: Prose writing stats, export preview/warnings/rich HTML, wiki-links, and backlinks" $ do
        it "strips Markdown syntax, frontmatter, URLs, HTML comments, and ruby/bouten in Markdown prose stats while preserving PlainText symbols" $ do
            let mdSample :: Text
                mdSample = Txt.unlines
                    [ "---"
                    , "title: 無視されるフロントマター"
                    , "---"
                    , "# 第一章"
                    , "<!-- コメントは無視 -->"
                    , "**重要**な[リンク](https://example.com/very/long/url)と｜東京《とうきょう》と《《秘密》》。"
                    , "「こんにちは」と言った。"
                    ]
                mdStats :: WritingStats
                mdStats = computeWritingStatsWithOptions FormatMarkdown 500 mdSample
                -- Lines:
                -- "第一章" (3)
                -- "重要なリンクと東京と秘密。" (13)
                -- "「こんにちは」と言った。" (12)
                -- Total net prose = 28 chars
            mdStats.netBodyChars `shouldBe` 28
            mdStats.nonWhitespaceChars `shouldSatisfy` (> mdStats.netBodyChars)
            mdStats.kanjiChars `shouldSatisfy` (> 0)
            mdStats.kanjiRatioPercent `shouldSatisfy` (\ p -> p > 0 && p <= 100)
            -- Dialogue: "「こんにちは」" = 7 chars -> round(700/28) = 25%
            mdStats.dialogueChars `shouldBe` 7
            mdStats.dialogueRatioPercent `shouldBe` 25

            -- Unclosed bracket must NOT bleed across blank-line paragraphs
            let unclosedSample :: Text
                unclosedSample = "「閉じ忘れの段落\n\n次の地の文段落"
                unclosedStats :: WritingStats
                unclosedStats = computeWritingStatsWithOptions FormatMarkdown 500 unclosedSample
            unclosedStats.dialogueChars `shouldBe` 0

            -- Review-fix edge cases: mid-word foohttps:// is NOT stripped, unclosed <!-- preserves trailing prose
            extractNetProseText FormatMarkdown "foohttps://example.com と https://example.com"
                `shouldBe` "foohttps://example.com と "
            extractNetProseText FormatMarkdown "前文\n<!-- 未閉鎖コメント\n本文が残る"
                `shouldSatisfy` Txt.isInfixOf "本文が残る"

            -- PlainText keeps Markdown markers like '#' and '**' while stripping ruby/bouten markup
            let plainStats :: WritingStats
                plainStats = computeWritingStatsWithOptions FormatPlainText 500 "# **文字**と｜漢《かん》"
            -- "#**文字**と漢" = 9 chars
            plainStats.netBodyChars `shouldBe` 9

            -- Reading speed customization adjusts minutes
            let body1000 :: Text
                body1000 = Txt.replicate 1000 "あ"
            (computeWritingStatsWithOptions FormatMarkdown 400 body1000).readingTimeMinutes `shouldBe` 3
            (computeWritingStatsWithOptions FormatMarkdown 500 body1000).readingTimeMinutes `shouldBe` 2
            (computeWritingStatsWithOptions FormatMarkdown 800 body1000).readingTimeMinutes `shouldBe` 2

        it "QuickCheck: computeWritingStatsWithOptions satisfies strict monotonicity and percentage bounds" $
            property $ \ (rawStr :: String) ->
                let txt :: Text
                    txt = Txt.pack rawStr
                    stMd :: WritingStats
                    stMd = computeWritingStatsWithOptions FormatMarkdown 500 txt
                    stPt :: WritingStats
                    stPt = computeWritingStatsWithOptions FormatPlainText 600 txt
                in  0 <= stMd.netBodyChars
                        && stMd.netBodyChars <= stMd.nonWhitespaceChars
                        && stMd.nonWhitespaceChars <= stMd.totalCodePoints
                        && stMd.kanjiRatioPercent >= 0 && stMd.kanjiRatioPercent <= 100
                        && stMd.dialogueRatioPercent >= 0 && stMd.dialogueRatioPercent <= 100
                        && 0 <= stPt.netBodyChars
                        && stPt.netBodyChars <= stPt.nonWhitespaceChars
                        && stPt.nonWhitespaceChars <= stPt.totalCodePoints

        it "computes outline section character counts across nested headings and extracts UTF-16 selection slices safely" $ do
            let docTxt :: Text
                docTxt = Txt.unlines
                    [ "# 第一章"
                    , "導入の本文"
                    , "## 第一節"
                    , "節の本文十文字ほど。"
                    , "# 第二章"
                    , "二章本文"
                    ]
                hs :: [OutlineHeading]
                hs = extractOutlineHeadingsFast docTxt
                counts :: [Int]
                counts = computeOutlineSectionCharCounts FormatMarkdown docTxt (map (\ h -> (h.level, h.sourceLine)) hs)
            -- H1 (# 第一章) includes 導入の本文 (5) + 節の本文十文字ほど。 (10) = 15
            -- H2 (## 第一節) includes 節の本文十文字ほど。 (10)
            -- H1 (# 第二章) includes 二章本文 (4)
            counts `shouldBe` [15, 10, 4]

            -- Surrogate pair UTF-16 slice: "😀あいう" -> 😀 is 2 UTF-16 units, あ is index 2..3
            extractUtf16RangeText "😀あいう" 0 2 `shouldBe` "😀"
            extractUtf16RangeText "😀あいう" 2 4 `shouldBe` "あい"

        it "protects 《 inside code blocks/inline code in novel export, detects site warnings, and generates clean rich HTML fragments" $ do
            let mdCode :: Text
                mdCode = Txt.unlines
                    [ "本文の｜漢字《かんじ》と `foo《bar》`。"
                    , ""
                    , "```"
                    , "x = a《b》 + 《《c》》"
                    , "```"
                    ]
                narouSpec :: ExportSpec
                narouSpec = buildConvertedExportSpec "test" (DocumentBody mdCode) FormatMarkdown defaultExportConversionOptions
                    { target        = ExportNarou
                    , stripMarkdown = True
                    }
            -- Inline code and fenced code 《 are escaped with ｜《 so Narou does not misparse them as ruby
            narouSpec.content `shouldSatisfy` Txt.isInfixOf "foo｜《bar》"
            narouSpec.content `shouldSatisfy` Txt.isInfixOf "x = a｜《b》"
            narouSpec.content `shouldSatisfy` Txt.isInfixOf "｜《《c》》"

            -- Site warnings: Narou base > 10, reading > 20, unsupported Kakuyomu bouten
            let warnText :: Text
                warnText = "｜一二三四五六七八九十一《よみ》と｜漢《あいうえおかきくけこさしすせそたちつてとな》と《《強調》》"
                narouWarns :: [ExportSiteWarningKind]
                narouWarns = collectExportSiteWarnings ExportNarou warnText
            narouWarns `shouldContain` [WarnNarouRubyBaseTooLong 1]
            narouWarns `shouldContain` [WarnNarouRubyReadingTooLong 1]
            narouWarns `shouldContain` [WarnNarouKakuyomuBoutenUnsupported 1]
            collectExportSiteWarnings ExportHtml warnText `shouldBe` []

            -- Rich HTML body fragment contains semantic HTML without full document wrapper or script tags
            let (htmlFrag, plainFallback) = buildConvertedRichHtmlPayload False (DocumentBody "# 見出し\n\n｜東京《とうきょう》の**物語**") FormatMarkdown defaultExportConversionOptions { target = ExportHtml }
            htmlFrag `shouldSatisfy` Txt.isInfixOf "<h1"
            htmlFrag `shouldSatisfy` Txt.isInfixOf "<ruby"
            htmlFrag `shouldNotSatisfy` Txt.isInfixOf "<!DOCTYPE"
            htmlFrag `shouldNotSatisfy` Txt.isInfixOf "<script"
            plainFallback `shouldSatisfy` Txt.isInfixOf "東京"

        it "persists readingSpeedCpm and lastExportOptions, copies rich HTML, and renders stats popover and export modal preview/warnings" $ do
            savedDsRef <- newIORef ([] :: [DisplaySettings])
            richCopyRef <- newIORef ([] :: [(Text, Text)])
            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 204 "")))
                (pure (Right []))
                (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { saveDisplaySettings = \ ds -> modifyIORef' savedDsRef (\ xs -> xs <> [ds])
                        }
                    , fileTransfer = baseEnv.fileTransfer
                        { copyRichHtml = \ h p -> do
                            modifyIORef' richCopyRef (\ xs -> xs <> [(h, p)])
                            pure (Right ())
                        }
                    }
            authBase <- mkAuthenticatedState
            doc <- mkSampleDocument "doc-m67-p3-stats" "統計テスト"
            let richDoc :: Document
                richDoc = withDocBody (DocumentBody "# 第一章\n「会話テスト」\n｜一二三四五六七八九十一《よみ》と《《傍点》》") doc
                stInit :: ClientState
                stInit = mapActiveEditor
                    (\ ed -> ed
                        { editorStats = emptyEditorStats
                            { lineCount          = 3
                            , charCount          = 36
                            , selectedCodePoints = 7
                            , selectionCount     = 1
                            , selectionStart     = 6
                            , selectionEnd       = 13
                            }
                        })
                    (withEditorDoc richDoc authBase)
            -- 1. Open stats popover and switch reading speed to 800 cpm (reading speed controls now live in Settings -> Display tab per M78 RF-UI-01)
            (stStats, _) <- runActionQueue env [EditorAct ToggleStatsPopover, DisplayAct (SetReadingSpeedCpm 800)] stInit
            stStats.device.displaySettings.device.readingSpeedCpm `shouldBe` 800
            wsField (.editor.writingStats.cachedWritingStatsSpeed) stStats `shouldBe` Just 800
            let statsHtml :: Text
                statsHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stStats (viewClient jaMessages stStats)))
            statsHtml `shouldSatisfy` Txt.isInfixOf "800字/分"
            statsHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-stats-speed-row")
            statsHtml `shouldSatisfy` Txt.isInfixOf "漢字率"
            statsHtml `shouldSatisfy` Txt.isInfixOf "会話文比率"
            statsHtml `shouldSatisfy` Txt.isInfixOf "原稿用紙"
            let stStatsDisplay :: ClientState
                stStatsDisplay = withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalSettings SettingsTabDisplay) } }) stStats
                dispHtml :: Text
                dispHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stStatsDisplay (viewClient jaMessages stStatsDisplay)))
            dispHtml `shouldSatisfy` Txt.isInfixOf "tt-display-reading-speed-group"
            dispHtml `shouldSatisfy` Txt.isInfixOf "data-reading-speed=\"800\""

            -- 2. Export modal persists lastExportOptions, shows preview & site warnings, and supports CopyConvertedRichHtml
            (stExpNarou, _) <- runActionQueue env [ExportModalAct OpenExportModal, ExportModalAct (SetExportTarget ExportNarou), ExportModalAct (SetExportBoutenOption ExportBoutenKakuyomu)] stStats
            stExpNarou.device.exportOptions.target `shouldBe` ExportNarou
            stExpNarou.device.displaySettings.device.lastExportOptions.target `shouldBe` ExportNarou
            let expNarouHtml :: Text
                expNarouHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stExpNarou (viewClient jaMessages stExpNarou)))
            expNarouHtml `shouldSatisfy` Txt.isInfixOf "tt-export-preview\""
            expNarouHtml `shouldSatisfy` Txt.isInfixOf "tt-export-preview-meta"
            expNarouHtml `shouldSatisfy` Txt.isInfixOf "tt-export-preview-code"
            expNarouHtml `shouldSatisfy` Txt.isInfixOf "tt-export-warnings"

            -- Restoring via ClientPreferencesLoaded restores lastExportOptions & readingSpeedCpm
            let persistedDs :: DisplaySettings
                persistedDs = decodeDisplaySettingsJson (encodeDisplaySettingsJson stExpNarou.device.displaySettings)
            persistedDs.device.readingSpeedCpm `shouldBe` 800
            persistedDs.device.lastExportOptions.target `shouldBe` ExportNarou
            (stReloaded, _) <- runActionQueue env [LifecycleAct (ClientPreferencesLoaded 540 persistedDs)] stInit
            stReloaded.device.exportOptions.target `shouldBe` ExportNarou
            stReloaded.device.displaySettings.device.readingSpeedCpm `shouldBe` 800

            -- HTML target renders Rich HTML copy button and invokes copyRichHtml
            (stExpHtml, _) <- runActionQueue env [ExportModalAct OpenExportModal, ExportModalAct (SetExportTarget ExportHtml)] stStats
            let expHtmlModal :: Text
                expHtmlModal = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stExpHtml (viewClient jaMessages stExpHtml)))
            expHtmlModal `shouldSatisfy` Txt.isInfixOf "tt-export-copy-rich-btn"
            (stCopiedRich, _) <- runActionQueue env [ExportModalAct CopyConvertedRichHtml] stExpHtml
            statusNoticeMessage stCopiedRich `shouldBe` Just jaMessages.editorToolsUi.noticeRichHtmlCopied
            richCopies <- readIORef richCopyRef
            length richCopies `shouldBe` 1
            savedDs <- readIORef savedDsRef
            length savedDs `shouldSatisfy` (>= 3)

        it "parses/renders [[WikiLinks]] and /documents/<id> SPA links, syncs candidates, and loads online & offline backlinks" $ do
            docTarget <- mkSampleDocument "doc-m67-target" "世界観設定"
            docSourceRaw <- mkSampleDocument "doc-m67-source" "第一章"
            let docSource :: Document
                docSource = withDocBody (DocumentBody ("詳しくは[[世界観設定]]と[IDリンク](/documents/" <> toText docTarget.id <> ")および[[未作成メモ]]を参照。")) docSourceRaw
                sampleBacklinkItem :: BacklinkItem
                sampleBacklinkItem = BacklinkItem
                    { id        = docSource.id
                    , title     = docSource.title
                    , folder    = docSource.folder
                    , format    = docSource.format
                    , updatedAt = docSource.updatedAt
                    , snippet   = "詳しくは[[世界観設定]]を参照。"
                    }
                sampleBacklinkResp :: BacklinksResponse
                sampleBacklinkResp = mkBacklinksResponse [sampleBacklinkItem] False
            (env, reqRef, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ req ->
                    if "/backlinks" `Txt.isSuffixOf` req.url
                        then pure (Right (mkHttpResponse 200 (encodeStrict sampleBacklinkResp)))
                        else if toText docTarget.id `Txt.isSuffixOf` req.url
                            then pure (Right (mkHttpResponse 200 (encodeStrict docTarget)))
                            else pure (Right (mkHttpResponse 200 (encodeStrict docSource)))
                )
                (pure (Right []))
                (pure FilePickCancelled)
            authBase <- mkAuthenticatedState
            let summaries :: [DocumentSummary]
                summaries = [toDocumentSummary docTarget, toDocumentSummary docSource]
                stWithDocs :: ClientState
                stWithDocs = withWs (\ ws -> ws
                    { list   = ws.list { documentSummaries = summaries }
                    , editor = ws.editor
                        { activeEditor   = Just (mkCleanActiveEditor docSource)
                        , editorViewMode = ModePreview
                        }
                    }) authBase
            -- 1. Preview renders resolved wiki-link, /documents/<id> SPA link, and unresolved wiki-link button
            let prevHtml :: Text
                prevHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stWithDocs (viewClient jaMessages stWithDocs)))
            prevHtml `shouldSatisfy` Txt.isInfixOf "tt-md-wikilink-resolved"
            prevHtml `shouldSatisfy` Txt.isInfixOf "tt-md-internal-link"
            prevHtml `shouldSatisfy` Txt.isInfixOf "tt-md-wikilink-unresolved"
            prevHtml `shouldSatisfy` Txt.isInfixOf ("/documents/" <> toText docTarget.id)

            -- 2. resolveWikiLinkTitleInState and buildDocLinkCandidatesForState
            resolveWikiLinkTitleInState stWithDocs "  世界観設定 " `shouldBe` Just docTarget.id
            resolveWikiLinkTitleInState stWithDocs "存在しない文書" `shouldBe` Nothing
            map (.docId) (buildDocLinkCandidatesForState stWithDocs) `shouldContain` [toText docTarget.id, toText docSource.id]

            -- 3. Unresolved wiki-link click shows notice; resolved click opens target doc and syncs DocLinkCandidates
            (stMissing, _) <- runActionQueue env [DocumentsAct (OpenWikiLinkTitle "未作成メモ")] stWithDocs
            statusNoticeMessage stMissing `shouldBe` Just (jaMessages.editorToolsUi.backlinksUnresolvedNoticePrefix <> "未作成メモ")

            (stOpenedTarget, _) <- runActionQueue env [DocumentsAct (OpenWikiLinkTitle "世界観設定")] stWithDocs
            selectedDocId stOpenedTarget `shouldBe` Just docTarget.id
            cmdsAfterOpen <- readIORef cmdRef
            let hasNonEmptyCandidates :: EditorCommand -> Bool
                hasNonEmptyCandidates (CmdSyncDocLinkCandidates cs) = not (null cs)
                hasNonEmptyCandidates _                             = False
            any hasNonEmptyCandidates cmdsAfterOpen `shouldBe` True

            -- 4. Opening metadata panel fetches online backlinks via GET /api/documents/{id}/backlinks
            (stMetaOpen, _) <- runActionQueue env [DocumentsAct ToggleMetadataPanel] stOpenedTarget
            wsMetaOpen <- expectWorkspace stMetaOpen
            fmap (.returnedCount) (asyncReadyMaybe wsMetaOpen.drafts.backlinksState.backlinksData) `shouldBe` Just 1
            fmap (.truncated) (asyncReadyMaybe wsMetaOpen.drafts.backlinksState.backlinksData) `shouldBe` Just False
            fmap (.fromCache) (asyncReadyMaybe wsMetaOpen.drafts.backlinksState.backlinksData) `shouldBe` Just False
            fmap (map (.id) . (.items)) (asyncReadyMaybe wsMetaOpen.drafts.backlinksState.backlinksData) `shouldBe` Just [docSource.id]
            reqs <- readIORef reqRef
            any (\ r -> r.method == MethodGet && ("/api/documents/" <> toText docTarget.id <> "/backlinks") `Txt.isSuffixOf` r.url) reqs `shouldBe` True
            let metaHtml :: Text
                metaHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stMetaOpen (viewClient jaMessages stMetaOpen)))
            metaHtml `shouldSatisfy` Txt.isInfixOf "tt-backlinks-section"
            metaHtml `shouldSatisfy` Txt.isInfixOf "tt-backlinks-head-meta"
            metaHtml `shouldSatisfy` Txt.isInfixOf "tt-backlinks-count\">1<"
            metaHtml `shouldNotSatisfy` Txt.isInfixOf "tt-backlinks-truncated"
            metaHtml `shouldSatisfy` Txt.isInfixOf "tt-backlinks-item-btn"
            metaHtml `shouldSatisfy` Txt.isInfixOf "tt-backlinks-item-snippet"
            metaHtml `shouldSatisfy` Txt.isInfixOf "第一章"

            -- SelectedDocumentRefreshed and PendingBodySynced trigger CmdSyncDocLinkCandidates when candidates change
            docTargetRenamed <- mkSampleDocument "doc-m67-target" "世界観設定・改"
            wsOpenedTarget <- expectWorkspace stOpenedTarget
            writeIORef cmdRef []
            (stRefreshed, _) <- runActionQueue env
                [ DocumentsAct (SelectedDocumentRefreshed stOpenedTarget.device.authSessionSeq wsOpenedTarget.editor.selectedRefreshSeq docTarget.id (Right docTargetRenamed)) ]
                stOpenedTarget
            cmdsAfterRefresh <- readIORef cmdRef
            let hasRenamedCandidate :: EditorCommand -> Bool
                hasRenamedCandidate (CmdSyncDocLinkCandidates cs) = any (\ c -> c.title == "世界観設定・改") cs
                hasRenamedCandidate _                             = False
            any hasRenamedCandidate cmdsAfterRefresh `shouldBe` True

            writeIORef cmdRef []
            let stUnsyncedPending :: ClientState
                stUnsyncedPending = withDev (\ d -> d { bridgeSync = d.bridgeSync { lastSyncedDocLinkCandidates = [] } }) stRefreshed
            _ <- runActionQueue env
                [ PendingBodySynced (DocumentsAct (DocumentLoaded stRefreshed.device.authSessionSeq docTarget.id (Right docTargetRenamed))) Nothing ]
                stUnsyncedPending
            cmdsAfterPending <- readIORef cmdRef
            any hasRenamedCandidate cmdsAfterPending `shouldBe` True

            -- 5. Offline backlinks fallback computes backlinks from cachedDocuments + pendingSaves
            uid <- case currentUserProfile authBase of
                Just prof -> pure prof.id
                Nothing   -> expectationFailure "expected authenticated profile" >> fail "unauthenticated"
            let stOffline :: ClientState
                stOffline = withDev (\ d -> d { networkStatus = NetworkOffline }) $
                    withWs (\ ws -> ws
                        { cache = ws.cache
                            { cachedDocLru = lruCacheFromList
                            [ (docSource.id, CachedDocument uid docSource sampleUtcTime)
                            , (docTarget.id, CachedDocument uid docTarget sampleUtcTime)
                            ]
                            }
                        }) stOpenedTarget
            (stOfflineMeta, _) <- runActionQueue env [DocumentsAct ToggleMetadataPanel] stOffline
            wsOfflineMeta <- expectWorkspace stOfflineMeta
            fmap (.fromCache) (asyncReadyMaybe wsOfflineMeta.drafts.backlinksState.backlinksData) `shouldBe` Just True
            fmap (.returnedCount) (asyncReadyMaybe wsOfflineMeta.drafts.backlinksState.backlinksData) `shouldBe` Just 1
            fmap (.truncated) (asyncReadyMaybe wsOfflineMeta.drafts.backlinksState.backlinksData) `shouldBe` Just False
            fmap (map (.id) . (.items)) (asyncReadyMaybe wsOfflineMeta.drafts.backlinksState.backlinksData) `shouldBe` Just [docSource.id]

            -- 6. buildGetDocumentBacklinksRequest builds expected URL path
            (buildGetDocumentBacklinksRequest defaultApiBaseUrl docTarget.id).url
                `shouldBe` ("/api/documents/" <> toText docTarget.id <> "/backlinks")

            -- 7. Truncated backlinks UI renders "200+" count badge and truncation hint in JA & EN;
            --    computeOfflineBacklinks sets truncated = True iff more than maxBacklinksPerQuery docs match
            let stTruncatedBl :: ClientState
                stTruncatedBl = withWs (\ ws -> ws
                    { drafts = ws.drafts
                        { backlinksState = ws.drafts.backlinksState
                        { backlinksDocId = Just docTarget.id
                        , backlinksData  = AsyncReady BacklinksData
                            { items         = [sampleBacklinkItem]
                            , returnedCount = maxBacklinksPerQuery
                            , truncated     = True
                            , fromCache     = False
                            }
                        }
                        }
                    , ui     = ws.ui { inspectorTab = Just InspectorOrganize }
                    }) stOpenedTarget
                truncJaHtml :: Text
                truncJaHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stTruncatedBl (viewClient jaMessages stTruncatedBl)))
                truncEnHtml :: Text
                truncEnHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stTruncatedBl (viewClient enMessages stTruncatedBl)))
            truncJaHtml `shouldSatisfy` Txt.isInfixOf "tt-backlinks-count\">200+<"
            truncJaHtml `shouldSatisfy` Txt.isInfixOf "tt-backlinks-truncated"
            truncJaHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.backlinksTruncatedNote
            truncEnHtml `shouldSatisfy` Txt.isInfixOf "tt-backlinks-count\">200+<"
            truncEnHtml `shouldSatisfy` Txt.isInfixOf enMessages.editorToolsUi.backlinksTruncatedNote

            manyLinkingDocs <- traverse
                (\ idx ->
                    withDocBody (DocumentBody "[[世界観設定]]")
                        <$> mkSampleDocument ("doc-bl-src-" <> Txt.pack (show idx)) ("参照元" <> Txt.pack (show idx))
                )
                [1 .. maxBacklinksPerQuery + 1]
            let exactBlRes :: BacklinksResponse
                exactBlRes = computeOfflineBacklinks docTarget.id docTarget.title (take maxBacklinksPerQuery manyLinkingDocs)
                overflowBlRes :: BacklinksResponse
                overflowBlRes = computeOfflineBacklinks docTarget.id docTarget.title manyLinkingDocs
            length exactBlRes.backlinks `shouldBe` maxBacklinksPerQuery
            nonNegativeIntValue exactBlRes.returnedCount `shouldBe` maxBacklinksPerQuery
            exactBlRes.truncated `shouldBe` False
            length overflowBlRes.backlinks `shouldBe` maxBacklinksPerQuery
            nonNegativeIntValue overflowBlRes.returnedCount `shouldBe` maxBacklinksPerQuery
            overflowBlRes.truncated `shouldBe` True

    describe "M75 Phase 3: View hot-path memoization, Keyed VDOM, SWR guard, and fallback JSON parity" $ do
        it "RF-WEB-04 / RF-UI-05: defaultDisplaySettingsFallbackJson separates synced (12) and device (13) sections and roundtrips defaultDisplaySettings" $ do
            decodeDisplaySettingsJson defaultDisplaySettingsFallbackJson `shouldBe` defaultDisplaySettings
            case Aeson.decodeStrict' (TxtEnc.encodeUtf8 defaultDisplaySettingsFallbackJson) of
                Just (Aeson.Object obj) -> case (AesonKeyMap.lookup (AesonKey.fromText "synced") obj, AesonKeyMap.lookup (AesonKey.fromText "device") obj) of
                    (Just (Aeson.Object syncedObj), Just (Aeson.Object deviceObj)) -> do
                        AesonKeyMap.member (AesonKey.fromText "locale") syncedObj `shouldBe` True
                        AesonKeyMap.size syncedObj `shouldBe` 12
                        AesonKeyMap.member (AesonKey.fromText "lastExportOptions") deviceObj `shouldBe` True
                        AesonKeyMap.size deviceObj `shouldBe` 13
                    other -> expectationFailure ("Expected {synced, device} sections, got: " <> show other)
                other -> expectationFailure ("Expected JSON Object, got: " <> show other)

        it "RF-UI-04: viewListBottomDock disables new-document button while isSwrPending is True" $ do
            authBase <- mkAuthenticatedState
            docSwr <- mkSampleDocument "doc-swr-1" "SWR テスト"
            prof <- case currentUserProfile authBase of
                Just p  -> pure p
                Nothing -> expectationFailure "expected profile" >> fail "no profile"
            let baseBottom :: ClientState
                baseBottom =
                    withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneList } }) $
                        withDev (\ d -> d
                            { isNarrowViewport = True
                            , displaySettings  = setDisplayDevice
                                (d.displaySettings.device { mobileToolbarPosition = ToolbarBottomRight })
                                d.displaySettings
                            })
                            authBase
                extractCreateBtn :: Text -> Text
                extractCreateBtn html =
                    case Txt.breakOn "tt-list-bottom-create-btn" html of
                        (_, rest) -> Txt.takeWhile (/= '>') rest
                stPending :: ClientState
                stPending = modifyWorkspaceMode (const (ModeSwrPending prof docSwr.id)) baseBottom
                stInactive :: ClientState
                stInactive = baseBottom
                pendingHtml :: Text
                pendingHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stPending (viewClient jaMessages stPending)))
                settledHtml :: Text
                settledHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stInactive (viewClient jaMessages stInactive)))
            extractCreateBtn pendingHtml `shouldSatisfy` Txt.isInfixOf "disabled"
            extractCreateBtn settledHtml `shouldNotSatisfy` Txt.isInfixOf "disabled"

        it "RF-CLH-07: sameSelectedDocumentLightweight ignores body bytes while detecting metadata and revision changes" $ do
            docA <- mkSampleDocument "doc-light-1" "軽量比較テスト"
            rev2 <- expectRight (mkRevisionNumber 2)
            newTitle <- expectRight (mkDocumentTitle "タイトル変更")
            let docDifferentBody :: Document
                docDifferentBody = withDocBody (DocumentBody (Txt.replicate 50000 "本文変更")) docA
                docDifferentRev :: Document
                docDifferentRev = withDocRevision rev2 docA
                docDifferentUpd :: Document
                docDifferentUpd = withDocUpdatedAt sampleLaterUtcTime docA
                docDifferentTitle :: Document
                docDifferentTitle = withDocumentSummary (\ sm -> sm { title = newTitle, lifecycle = sm.lifecycle }) docA
                docPinned :: Document
                docPinned = withDocumentSummary (\ sm -> sm { lifecycle = DocActive True }) docA
            sameSelectedDocumentLightweight Nothing Nothing `shouldBe` True
            sameSelectedDocumentLightweight (Just docA) Nothing `shouldBe` False
            sameSelectedDocumentLightweight (Just docA) (Just docDifferentBody) `shouldBe` True
            sameSelectedDocumentLightweight (Just docA) (Just docDifferentRev) `shouldBe` False
            sameSelectedDocumentLightweight (Just docA) (Just docDifferentUpd) `shouldBe` False
            sameSelectedDocumentLightweight (Just docA) (Just docDifferentTitle) `shouldBe` False
            sameSelectedDocumentLightweight (Just docA) (Just docPinned) `shouldBe` False

        it "RF-CLH-07: memoizes all 8 View hot paths in state and releases caches when panels or modals close" $ do
            authBase <- mkAuthenticatedState
            (env, _, _) <- mkMockClientEnv (\ _ -> pure (Left "unused"))
            doc1 <- mkSampleDocument "doc-cache-1" "キャッシュ検証"
            doc2 <- mkSampleDocument "doc-cache-2" "別文書"
            rev2 <- expectRight (mkRevisionNumber 2)
            tok32 <- expectRight (mkShareToken "tok_0123456789abcdef0123456789ab")
            let mdWithCode :: Text
                mdWithCode = Txt.unlines
                    [ "# 第一章"
                    , ""
                    , "```haskell"
                    , "main = putStrLn \"hi\""
                    , "```"
                    , ""
                    , "> ```python"
                    , "> print(1)"
                    , "> ```"
                    ]
                docCode :: Document
                docCode = withDocBody (DocumentBody mdWithCode) doc1
                stBase :: ClientState
                stBase = withDev (\ d -> d { tzOffsetMinutes = 540 }) $
                    withWs (\ ws -> ws
                        { list   = ws.list { documentSummaries = [toDocumentSummary docCode, toDocumentSummary doc2] }
                        , editor = ws.editor { activeEditor = Just (mkCleanActiveEditor docCode) }
                        }) authBase

            -- 1. Preview headings + nested code block pre-tokenization
            (stPreview, _) <- runActionQueue env [DocumentsAct (SetEditorViewMode ModePreview)] stBase
            wsPreview <- expectWorkspace stPreview
            map (.title) wsPreview.editor.previewCache.cachedPreviewHeadings `shouldBe` ["第一章"]
            Map.size wsPreview.editor.previewCache.cachedPreviewCodeTokens `shouldBe` 2
            Map.size (pretokenizeCodeBlocks (parseMarkdownLocated mdWithCode)) `shouldBe` 2
            (stPlain, _) <- runActionQueue env [DocumentsAct (UpdateDraftFormat FormatPlainText)] stPreview
            wsPlain <- expectWorkspace stPlain
            wsPlain.editor.previewCache.cachedPreviewHeadings `shouldBe` []
            Map.null wsPlain.editor.previewCache.cachedPreviewCodeTokens `shouldBe` True

            -- 2. Export modal cache: populated on open, invalidated on target change, cleared on close
            (stExpOpen, _) <- runActionQueue env [ExportModalAct OpenExportModal] stBase
            wsField (fmap (.emcOptions.target) . (.account.viewCache.vcExportModal)) stExpOpen `shouldBe` Just (Just ExportHtml)
            (stExpTarget, _) <- runActionQueue env [ExportModalAct (SetExportTarget ExportNarou)] stExpOpen
            wsField (fmap (.emcOptions.target) . (.account.viewCache.vcExportModal)) stExpTarget `shouldBe` Just (Just ExportNarou)
            (stExpClosed, _) <- runActionQueue env [ExportModalAct CloseExportModal] stExpTarget
            wsField (.account.viewCache.vcExportModal) stExpClosed `shouldBe` Just Nothing

            -- 3. Backup plan cache: populated, frozen during isRestoring, cleared on close
            let sampleBundle :: ParsedBackupBundle
                sampleBundle = ParsedBackupBundle
                    { version            = 1
                    , exportedAt         = Just sampleUtcTime
                    , totalCount         = 1
                    , trashedCount       = 0
                    , totalRevisionCount = 0
                    , validEntries       =
                        [ BackupDocumentEntry
                            { sourceId      = Nothing
                            , title         = doc1.title
                            , body          = doc1.body
                            , format        = FormatMarkdown
                            , folder        = Nothing
                            , tags          = emptyTagSet
                            , isPinned      = False
                            , createdAt     = Just sampleUtcTime
                            , updatedAt     = Just sampleUtcTime
                            , deletedAt     = Nothing
                            , revisionCount = 0
                            }
                        ]
                    , entryIssues        = []
                    }
                stBackupOpen :: ClientState
                stBackupOpen = syncBackupPlanCache $ withWs (\ ws -> ws
                    { ui       = ws.ui { activeModal = Just ModalBackupZip }
                    , transfer = ws.transfer
                        { backupZip = ws.transfer.backupZip
                        { parsedBundle      = Just sampleBundle
                        , conflictPolicy    = BackupConflictSkipDuplicate
                        , existingSummaries = Just [toDocumentSummary doc2]
                        }
                        }
                    }) stBase
            wsField (fmap (\ c -> (c.bpcFrozenForRestore, c.bpcStats)) . (.account.viewCache.vcBackupPlan)) stBackupOpen
                `shouldBe` Just (Just (False, (1, 1, 1, 0, [])))
            let stBackupRestoring :: ClientState
                stBackupRestoring = syncBackupPlanCache $ withWs (\ ws -> ws
                    { transfer = ws.transfer
                        { backupZip = ws.transfer.backupZip
                        { isRestoring       = True
                        , existingSummaries = Just [toDocumentSummary doc1, toDocumentSummary doc2]
                        }
                        }
                    }) stBackupOpen
            -- Frozen snapshot preserves pre-restore importCount=1 during restore progress ticks
            wsField (fmap (\ c -> (c.bpcFrozenForRestore, c.bpcStats)) . (.account.viewCache.vcBackupPlan)) stBackupRestoring
                `shouldBe` Just (Just (True, (1, 1, 1, 0, [])))
            let stBackupDone :: ClientState
                stBackupDone = syncBackupPlanCache $ withWs (\ ws -> ws
                    { transfer = ws.transfer { backupZip = ws.transfer.backupZip { isRestoring = False } }
                    }) stBackupRestoring
            -- Once restore ends, cache recomputes with updated existingSummaries (now skipped=1, import=0)
            wsField (fmap (\ c -> (c.bpcFrozenForRestore, c.bpcStats)) . (.account.viewCache.vcBackupPlan)) stBackupDone
                `shouldBe` Just (Just (False, (1, 1, 0, 1, [])))
            -- Existing summary format change (Markdown -> PlainText) invalidates cache (no longer duplicate)
            let doc1Sum :: DocumentSummary
                doc1Sum = toDocumentSummary doc1
                doc1PlainSummary :: DocumentSummary
                doc1PlainSummary = doc1Sum { format = FormatPlainText, lifecycle = doc1Sum.lifecycle }
                stBackupFormatChanged :: ClientState
                stBackupFormatChanged = syncBackupPlanCache $ withWs (\ ws -> ws
                    { transfer = ws.transfer
                        { backupZip = ws.transfer.backupZip { existingSummaries = Just [doc1PlainSummary, toDocumentSummary doc2] }
                        }
                    }) stBackupDone
            wsField (fmap (\ c -> (c.bpcFrozenForRestore, c.bpcStats)) . (.account.viewCache.vcBackupPlan)) stBackupFormatChanged
                `shouldBe` Just (Just (False, (1, 1, 1, 0, [])))
            -- Existing summary trashed status change (deletedAt Nothing -> Just) invalidates cache
            let doc1TrashedSummary :: DocumentSummary
                doc1TrashedSummary = toDocumentSummary (withDocDeletedAt (Just sampleLaterUtcTime) doc1)
                stBackupTrashed :: ClientState
                stBackupTrashed = syncBackupPlanCache $ withWs (\ ws -> ws
                    { transfer = ws.transfer
                        { backupZip = ws.transfer.backupZip { existingSummaries = Just [doc1TrashedSummary, toDocumentSummary doc2] }
                        }
                    }) stBackupDone
            wsField (fmap (\ c -> (c.bpcFrozenForRestore, c.bpcStats)) . (.account.viewCache.vcBackupPlan)) stBackupTrashed
                `shouldBe` Just (Just (False, (1, 1, 1, 0, [])))
            -- Second bundle with exportedAt = Nothing, identical counts/filename, but different entry title invalidates cache
            let sampleBundleNoDate1 :: ParsedBackupBundle
                sampleBundleNoDate1 = sampleBundle { exportedAt = Nothing }
                sampleBundleNoDate2 :: ParsedBackupBundle
                sampleBundleNoDate2 = sampleBundleNoDate1
                    { validEntries =
                        [ BackupDocumentEntry
                            { sourceId      = Nothing
                            , title         = doc2.title
                            , body          = doc2.body
                            , format        = FormatMarkdown
                            , folder        = Nothing
                            , tags          = emptyTagSet
                            , isPinned      = False
                            , createdAt     = Just sampleUtcTime
                            , updatedAt     = Just sampleUtcTime
                            , deletedAt     = Nothing
                            , revisionCount = 0
                            }
                        ]
                    }
                stBundleNoDate1 :: ClientState
                stBundleNoDate1 = syncBackupPlanCache $ withWs (\ ws -> ws
                    { ui       = ws.ui { activeModal = Just ModalBackupZip }
                    , transfer = ws.transfer
                        { backupZip = ws.transfer.backupZip
                        { selectedFileName  = Just "backup.json"
                        , parsedBundle      = Just sampleBundleNoDate1
                        , conflictPolicy    = BackupConflictSkipDuplicate
                        , existingSummaries = Just [toDocumentSummary doc2]
                        }
                        }
                    }) stBase
                stBundleNoDate2 :: ClientState
                stBundleNoDate2 = syncBackupPlanCache $ withWs (\ ws -> ws
                    { transfer = ws.transfer { backupZip = ws.transfer.backupZip { parsedBundle = Just sampleBundleNoDate2 } }
                    }) stBundleNoDate1
            wsField (fmap (.bpcStats) . (.account.viewCache.vcBackupPlan)) stBundleNoDate1 `shouldBe` Just (Just (1, 1, 1, 0, []))
            wsField (fmap (.bpcStats) . (.account.viewCache.vcBackupPlan)) stBundleNoDate2 `shouldBe` Just (Just (1, 1, 0, 1, []))

            -- 4. Command palette cache: populated on open, preserved on PaletteMoveSelection, cleared on close
            (stPalOpen, _) <- runActionQueue env [PaletteAct ToggleCommandPalette] stBase
            wsPalOpen <- expectWorkspace stPalOpen
            isJust wsPalOpen.account.viewCache.vcPalette `shouldBe` True
            let cachedPalBefore :: Maybe PaletteCandidatesCache
                cachedPalBefore = wsPalOpen.account.viewCache.vcPalette
            (stPalMoved, _) <- runActionQueue env [PaletteAct (PaletteMoveSelection 1)] stPalOpen
            wsPalMoved <- expectWorkspace stPalMoved
            wsPalMoved.tools.quickPalette.paletteActiveIndex `shouldBe` 1
            wsPalMoved.account.viewCache.vcPalette `shouldBe` cachedPalBefore
            (stPalClosed, _) <- runActionQueue env [PaletteAct CloseCommandPalette] stPalMoved
            wsField (.account.viewCache.vcPalette) stPalClosed `shouldBe` Just Nothing

            -- 5. Public share render cache: populated with blocks/headings/codeTokens, preserved on writing toggle
            let pubDoc :: PublicSharedDocument
                pubDoc = PublicSharedDocument
                    { title     = docCode.title
                    , body      = docCode.body
                    , format    = FormatMarkdown
                    , updatedAt = sampleUtcTime
                    , expiresAt = Nothing
                    }
                pubView0 :: PublicShareViewState
                pubView0 = (initialPublicShareViewState (mkReqSeq 1) WritingHorizontal tok32)
                    { phase = PublicShareReady pubDoc
                    }
                stPub :: ClientState
                stPub = syncPublicShareCache stBase
                    { session = SessionPublicShare pubView0 PriorBooting Nothing
                    }
            case publicShareViewMaybe stPub >>= (.renderCache) of
                Nothing -> expectationFailure "Expected PublicShareViewState.renderCache to be populated"
                Just psCache -> do
                    map (.title) psCache.psrcHeadings `shouldBe` ["第一章"]
                    Map.size psCache.psrcCodeTokens `shouldBe` 2
            (stPubVert, _) <- runActionQueue env [ShareAct SharePublicToggleWritingDirection] stPub
            (publicShareViewMaybe stPubVert >>= (.renderCache))
                `shouldBe` (publicShareViewMaybe stPub >>= (.renderCache))

            -- 6. Merge preview + Diff render cache (SaveDiff & MergePreview slots)
            let stDirty :: ClientState
                stDirty = mapActiveEditor (\ ed -> ed { draft = withDraftBody (DocumentBody "# 第一章\n変更行\n") ed.draft }) stBase
            (stSaveDiff, _) <- runActionQueue env [RevisionDiffAct OpenDiffBeforeSaveModal] stDirty
            wsSaveDiff <- expectWorkspace stSaveDiff
            Map.member DiffSlotSaveDiff wsSaveDiff.account.viewCache.vcDiffRender `shouldBe` True
            let saveDiffEntryBefore :: Maybe DiffRenderCache
                saveDiffEntryBefore = Map.lookup DiffSlotSaveDiff wsSaveDiff.account.viewCache.vcDiffRender
            (stTypedNote, _) <- runActionQueue env [RevisionDiffAct (SetDiffBeforeSaveNote "メモ入力")] stSaveDiff
            wsTypedNote <- expectWorkspace stTypedNote
            Map.lookup DiffSlotSaveDiff wsTypedNote.account.viewCache.vcDiffRender `shouldBe` saveDiffEntryBefore
            (stSaveDiffClosed, _) <- runActionQueue env [RevisionDiffAct CloseDiffBeforeSaveModal] stTypedNote
            wsField (Map.member DiffSlotSaveDiff . (.account.viewCache.vcDiffRender)) stSaveDiffClosed `shouldBe` Just False

            uid <- case currentUserProfile authBase of
                Just prof -> pure prof.id
                Nothing   -> expectationFailure "expected profile" >> fail "no profile"
            let mergeSess :: MergeSession
                mergeSess = MergeSession
                    { docId                 = doc1.id
                    , baseRevision          = initialRevisionNumber
                    , baseTitle             = doc1.title
                    , baseFormat            = FormatMarkdown
                    , serverDocument        = withDocRevision rev2 (withDocBody (DocumentBody "line1\nserver\n") doc1)
                    , localSave             = PendingSyncSave
                        { docId         = doc1.id
                        , ownerId       = uid
                        , title         = doc1.title
                        , body          = DocumentBody "line1\nlocal\n"
                        , format        = FormatMarkdown
                        , folder        = Nothing
                        , tags          = emptyTagSet
                        , isPinned      = Just False
                        , baseRevision  = initialRevisionNumber
                        , baseUpdatedAt = Just sampleUtcTime
                        , baseMetadata  = Nothing
                        , isLocalCreate = False
                        , queuedAt      = sampleLaterUtcTime
                        , revisionNote  = Nothing
                        , snapshotLabel = Nothing
                        }
                    , baseBody              = DocumentBody "line1\nbase\n"
                    , mergeOutcome          = MergeOutcome
                        { regions =
                            [ MergeClean ["line1\n"]
                            , MergeConflict ConflictBlock
                                { conflictIndex = zeroConflictIndex
                                , baseLines     = ["base\n"]
                                , oursLines     = ["local\n"]
                                , theirsLines   = ["server\n"]
                                }
                            ]
                        }
                    , choices               = Map.singleton zeroConflictIndex ChooseOurs
                    , metadataChoices       = Map.empty
                    , isSavingMerge         = False
                    , isSavingAsNew         = False
                    , expandedCleanRegions  = Set.empty
                    , lastJumpedConflictIdx = Nothing
                    , activeConflictIdx     = Just zeroConflictIndex
                    , mergeViewTab          = MergeTabPreview
                    , compareBaseline       = MergeCompareOursVsTheirs
                    , previewBaseline       = MergePreviewVsServer
                    , previewDiffLineLimit  = defaultDiffLineLimit
                    }
                stMerge :: ClientState
                stMerge = syncDiffRenderCache jaMessages (syncMergePreviewCache jaMessages (withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalConflictMerge (MergeReady mergeSess)) } }) stBase))
            wsMerge <- expectWorkspace stMerge
            isJust wsMerge.account.viewCache.vcMergePreview `shouldBe` True
            Map.member DiffSlotMergePreview wsMerge.account.viewCache.vcDiffRender `shouldBe` True
            let stMergeResolve :: ClientState
                stMergeResolve = syncDiffRenderCache jaMessages (syncMergePreviewCache jaMessages (withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalConflictMerge (MergeReady mergeSess { mergeViewTab = MergeTabResolve })) } }) stMerge))
            wsMergeResolve <- expectWorkspace stMergeResolve
            isNothing wsMergeResolve.account.viewCache.vcMergePreview `shouldBe` True
            Map.member DiffSlotMergePreview wsMergeResolve.account.viewCache.vcDiffRender `shouldBe` False

            -- 7. Document list timestamps cache: populated, reused, invalidated on tz change
            let stTs1 :: ClientState
                stTs1 = syncDocTimestampsCache jaMessages stBase
            wsTs1 <- expectWorkspace stTs1
            Map.size wsTs1.account.viewCache.vcDocTimestamps.dtcEntries `shouldBe` 2
            wsTs1.account.viewCache.vcDocTimestamps.dtcTzOffset `shouldBe` 540
            let stTsUtc :: ClientState
                stTsUtc = syncDocTimestampsCache jaMessages (withDev (\ d -> d { tzOffsetMinutes = 0 }) stTs1)
            wsTsUtc <- expectWorkspace stTsUtc
            wsTsUtc.account.viewCache.vcDocTimestamps.dtcTzOffset `shouldBe` 0
            fmap (\ (_, _, t) -> t) (Map.lookup doc1.id wsTsUtc.account.viewCache.vcDocTimestamps.dtcEntries)
                `shouldBe` Just (formatLocalTimestamp 0 doc1.updatedAt)
            -- Offline sidebar search clear / debounce must trigger timestamp sync while non-empty typing stays O(1)
            mayAffectDocTimestamps (DocumentsAct (UpdateListSearchInput "abc")) `shouldBe` False
            mayAffectDocTimestamps (DocumentsAct (UpdateListSearchInput "")) `shouldBe` True
            mayAffectDocTimestamps (DocumentsAct (UpdateListSearchInput "   ")) `shouldBe` True
            mayAffectDocTimestamps (DocumentsAct (ListSearchDebounceFired (mkSessionSeq 1) (mkReqSeq 1))) `shouldBe` True

        it "RF-CLH-07: attaches Miso 1.15 key_ to all 5 repeated lists while keeping .tt-shell and #tt-cm-editor unkeyed" $ do
            authBase <- mkAuthenticatedState
            doc1 <- mkSampleDocument "doc-key-1" "キー検証1"
            doc2 <- mkSampleDocument "doc-key-2" "キー検証2"
            revId1 <- expectRight (mkRevisionId "rev-k1")
            revId2 <- expectRight (mkRevisionId "rev-k2")
            rev2 <- expectRight (mkRevisionNumber 2)
            hash1 <- expectRight (mkContentHash (Txt.replicate 64 "a"))
            let mdBody :: Text
                mdBody = "# 見出し1\n\n本文段落\n\n## 見出し2\n"
                docMd :: Document
                docMd = withDocBody (DocumentBody mdBody) doc1
                revSum1 :: RevisionSummary
                revSum1 = RevisionSummary
                    { id               = revId1
                    , documentId       = docMd.id
                    , revision         = initialRevisionNumber
                    , parentRevisionId = Nothing
                    , title            = docMd.title
                    , format           = FormatMarkdown
                    , contentHash      = hash1
                    , createdAt        = sampleUtcTime
                    , note             = Nothing
                    , snapshotLabel    = Nothing
                    , addedLines       = clampNonNegativeInt 2
                    , removedLines     = zeroNonNegativeInt
                    }
                revSum2 :: RevisionSummary
                revSum2 = RevisionSummary
                    { id               = revId2
                    , documentId       = revSum1.documentId
                    , revision         = rev2
                    , parentRevisionId = revSum1.parentRevisionId
                    , title            = revSum1.title
                    , format           = revSum1.format
                    , contentHash      = revSum1.contentHash
                    , createdAt        = revSum1.createdAt
                    , note             = revSum1.note
                    , snapshotLabel    = revSum1.snapshotLabel
                    , addedLines       = revSum1.addedLines
                    , removedLines     = revSum1.removedLines
                    }
                diag1 :: ExtensionDiagnostic
                diag1 = ExtensionDiagnostic
                    { ruleId   = "test-rule"
                    , severity = DiagWarning
                    , range    = DiagnosticRange 0 2 1 1
                    , message  = "警告テスト"
                    , quickFix = Nothing
                    }
                extractNodeKey :: [MisoTypes.Attribute m a] -> Maybe Text
                extractNodeKey [] = Nothing
                extractNodeKey (attr@(MisoTypes.Property propName _) : rest)
                    | fromMisoString propName == ("key" :: Text) = Just (Txt.pack (show attr))
                    | otherwise = extractNodeKey rest
                extractNodeKey (_ : rest) = extractNodeKey rest

                hasClass :: Text -> [MisoTypes.Attribute m a] -> Bool
                hasClass targetCls = any matchAttr
                  where
                    matchAttr :: MisoTypes.Attribute m a -> Bool
                    matchAttr (MisoTypes.ClassList clsList) =
                        any (\ c -> targetCls `elem` Txt.words (fromMisoString c)) clsList
                    matchAttr attr =
                        case Txt.stripPrefix "class=\"" (Txt.pack (show attr)) of
                            Just rest -> targetCls `elem` Txt.words (Txt.takeWhile (/= '"') rest)
                            Nothing   -> False

                collectKeysByClass :: Text -> MisoTypes.View () () ClientState ClientAction -> [Maybe Text]
                collectKeysByClass targetCls (MisoTypes.VNode _ _ attrs children _) =
                    let here :: [Maybe Text]
                        here = [extractNodeKey attrs | hasClass targetCls attrs]
                    in  here <> concatMap (collectKeysByClass targetCls) children
                collectKeysByClass _ _ = []

                collectDirectChildKeysByClass :: Text -> MisoTypes.View () () ClientState ClientAction -> [Maybe Text]
                collectDirectChildKeysByClass targetCls (MisoTypes.VNode _ _ attrs children _) =
                    let here :: [Maybe Text]
                        here =
                            if hasClass targetCls attrs
                                then [extractNodeKey cAttrs | MisoTypes.VNode _ _ cAttrs _ _ <- children]
                                else []
                    in  here <> concatMap (collectDirectChildKeysByClass targetCls) children
                collectDirectChildKeysByClass _ _ = []

                stEditor :: ClientState
                stEditor = withWs (\ ws -> ws
                    { list   = ws.list { documentSummaries = [toDocumentSummary docMd, toDocumentSummary doc2] }
                    , editor = ws.editor
                        { activeEditor   = Just (mkCleanActiveEditor docMd)
                        , editorViewMode = ModeSplit
                        }
                    , ui     = ws.ui { inspectorTab = Just InspectorOutline }
                    , tools  = ws.tools { extRuntime = ws.tools.extRuntime { lintDiagnostics = [diag1] } }
                    }) authBase
                viewEd = viewClient jaMessages stEditor
                viewEdLint = viewClient jaMessages (withWs (\ ws -> ws { ui = ws.ui { inspectorTab = Just InspectorDiagnostics } }) stEditor)

                stHistory :: ClientState
                stHistory = withWs (\ ws -> ws
                    { tools = ws.tools
                        { revisionHistory = ws.tools.revisionHistory
                        { isOpen         = True
                        , documentId     = Just docMd.id
                        , revisions      = [revSum2, revSum1]
                        , totalRevisions = 2
                        }
                        }
                    }) stEditor
                viewHist = viewClient jaMessages stHistory

            -- 1. Document list rows keyed by doc ID
            collectKeysByClass "tt-doc-item" viewEd
                `shouldBe` [Just "key=\"doc:doc-key-1\"", Just "key=\"doc:doc-key-2\""]
            -- 2. Outline items keyed in unified Document Inspector Outline tab
            let outlineKeys :: [Maybe Text]
                outlineKeys = collectKeysByClass "tt-outline-li" viewEd
            length outlineKeys `shouldBe` 2
            all isJust outlineKeys `shouldBe` True
            -- 3. Lint diagnostics keyed in unified Document Inspector Diagnostics tab
            collectKeysByClass "tt-lint-item" viewEdLint
                `shouldBe` [Just "key=\"diag:0:1:1:test-rule\""]
            -- 4. Markdown preview top-level blocks keyed
            let mdKeys :: [Maybe Text]
                mdKeys = collectDirectChildKeysByClass "tt-md-preview" viewEd
            length mdKeys `shouldBe` 3
            all isJust mdKeys `shouldBe` True
            -- 5. Revision list rows keyed by revision number
            collectKeysByClass "tt-rev-item" viewHist
                `shouldBe` [Just "key=\"rev:2\"", Just "key=\"rev:1\""]
            -- 6. CodeMirror 6 DOM stability invariant: .tt-shell and .tt-workspace children remain unkeyed
            all isNothing (collectDirectChildKeysByClass "tt-shell" viewEd) `shouldBe` True
            all isNothing (collectDirectChildKeysByClass "tt-workspace" viewEd) `shouldBe` True
            all isNothing (collectKeysByClass "tt-cm-host" viewEd) `shouldBe` True


    describe "M78 Phase 3: Unified Settings modal, Document Inspector drawer, rationalized toolbar, and datalist-free bulk folder chips" $ do
        it "switches Settings tabs cleanly, cycles theme via CycleThemeMode, keeps .tt-cm-pane at invariant child index 1 across all Inspector tabs, and renders bulk folder chips without <datalist>" $ do
            authBase <- mkAuthenticatedState
            docMd <- withDocBody (DocumentBody "# 第一章\n本文") <$> mkSampleDocument "doc-m78-p3" "M78統合確認"
            docPlain <- withDocumentSummary (\ sm -> sm { format = FormatPlainText, lifecycle = sm.lifecycle })
                <$> mkSampleDocument "doc-m78-plain" "プレーン確認"
            fNovel <- expectRight (mkFolderPath "novel/ch1")
            (env, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))

            -- 1. availableSettingsTabs adapts to Auth / Unauth / PublicShare
            availableSettingsTabs authBase
                `shouldBe` [SettingsTabDisplay, SettingsTabExtensions, SettingsTabShortcuts, SettingsTabAccount, SettingsTabAbout]
            let unauthSt :: ClientState
                unauthSt = mkUnauthenticatedState
            availableSettingsTabs unauthSt `shouldBe` [SettingsTabDisplay, SettingsTabAbout]

            -- 2. OpenSettingsModal -> SwitchSettingsTab -> CycleThemeMode -> CloseSettingsModal
            (stSet1, _) <- runActionQueue env [DisplayAct (OpenSettingsModal SettingsTabDisplay), DisplayAct (SwitchSettingsTab SettingsTabExtensions)] authBase
            settingsModalTabMaybe stSet1 `shouldBe` Just SettingsTabExtensions
            (stSet2, _) <- runActionQueue env [DisplayAct CycleThemeMode, DisplayAct CloseSettingsModal] stSet1
            stSet2.device.displaySettings.synced.theme `shouldBe` ThemeLight
            settingsModalTabMaybe stSet2 `shouldBe` Nothing

            -- 3. Unified Document Inspector preserves .tt-cm-pane at invariant child index 1 of .tt-workspace across all tabs
            let hasCls :: Text -> [MisoTypes.Attribute m a] -> Bool
                hasCls targetCls = any matchAttr
                  where
                    matchAttr :: MisoTypes.Attribute m a -> Bool
                    matchAttr (MisoTypes.ClassList clsList) =
                        any (\ c -> targetCls `elem` Txt.words (fromMisoString c)) clsList
                    matchAttr attr =
                        case Txt.stripPrefix "class=\"" (Txt.pack (show attr)) of
                            Just rest -> targetCls `elem` Txt.words (Txt.takeWhile (/= '"') rest)
                            Nothing   -> False

                findWorkspaceChildren :: MisoTypes.View () () ClientState ClientAction -> [[MisoTypes.Attribute ClientState ClientAction]]
                findWorkspaceChildren (MisoTypes.VNode _ _ attrs children _) =
                    if hasCls "tt-workspace" attrs
                        then [cAttrs | MisoTypes.VNode _ _ cAttrs _ _ <- children]
                        else concatMap findWorkspaceChildren children
                findWorkspaceChildren _ = []

                stDocBase :: ClientState
                stDocBase = withWs (\ ws -> ws { organize = ws.organize { availableFolders = [fNovel] } }) (applyDocumentCreated jaMessages (Right docMd) authBase)
            forM_ [Nothing, Just InspectorOutline, Just InspectorOrganize, Just InspectorDiagnostics] $ \ mTab -> do
                let childAttrsList :: [[MisoTypes.Attribute ClientState ClientAction]]
                    childAttrsList = findWorkspaceChildren (viewClient jaMessages (withWs (\ ws -> ws { ui = ws.ui { inspectorTab = mTab } }) stDocBase))
                length childAttrsList `shouldBe` 4
                take 1 (drop 1 childAttrsList) `shouldSatisfy` any (hasCls "tt-cm-pane")

            -- 4. ToggleInspector remembers lastInspectorTab on Markdown and falls back from Outline -> Organize on PlainText
            (stInsp1, _) <- runActionQueue env [DisplayAct (OpenInspectorTab InspectorOrganize), DisplayAct ToggleInspector, DisplayAct ToggleInspector] stDocBase
            wsField (.ui.inspectorTab) stInsp1 `shouldBe` Just (Just InspectorOrganize)
            let stPlainWithLastOutline :: ClientState
                stPlainWithLastOutline = withWs (\ ws -> ws { ui = ws.ui { lastInspectorTab = InspectorOutline } }) (applyDocumentCreated jaMessages (Right docPlain) authBase)
            (stPlainInsp, _) <- runActionQueue env [DisplayAct ToggleInspector] stPlainWithLastOutline
            wsField (.ui.inspectorTab) stPlainInsp `shouldBe` Just (Just InspectorOrganize)

            -- 5. Bulk folder move renders inline folder suggestion chips with zero <datalist> and toolbar "..." button is visible on PC too (no tt-mobile-only)
            let stBulkFolder :: ClientState
                stBulkFolder = withWs (\ ws -> ws
                    { organize = ws.organize
                        { bulkOrganize = emptyBulkOrganizeState
                        { bulkSelectMode = True
                        , selectedDocIds = Set.singleton docMd.id
                        , activePanel    = BulkPanelMoveFolder
                        }
                        }
                    }) stDocBase
                bulkHtml :: Text
                bulkHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stBulkFolder (viewClient jaMessages stBulkFolder)))
            bulkHtml `shouldSatisfy` (not . Txt.isInfixOf "<datalist")
            bulkHtml `shouldSatisfy` Txt.isInfixOf "tt-folder-suggestions"
            bulkHtml `shouldSatisfy` Txt.isInfixOf "novel/ch1"
            bulkHtml `shouldSatisfy` Txt.isInfixOf "tt-toolbar-more-btn"
            bulkHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-mobile-only tt-compact-icon-btn tt-toolbar-more-btn")

            -- 6. OpenExtensionParamPrompt from SettingsTabExtensions closes settingsModalTab so prompt modal is not obscured (C1)
            let stExtTab :: ClientState
                stExtTab = withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalSettings SettingsTabExtensions) } }) stDocBase
            (stPrompt, _) <- runActionQueue env [ExtensionAct (OpenExtensionParamPrompt (ExtensionId "ruby-tools") (CommandId "normalize-ruby"))] stExtTab
            settingsModalTabMaybe stPrompt `shouldBe` Nothing
            isJust (extParamPromptMaybe stPrompt) `shouldBe` True

            -- 7. Busy Settings modal blocks Close/Switch/BrowserPopState/ToggleRevisionHistory/ToggleZenMode/OpenExportModal/ToggleCommandPalette (C2)
            let stBusyAbout :: ClientState
                stBusyAbout = withDev (\ d -> d { versionInfo = d.versionInfo { isRebuildingCache = True } }) $
                    withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalSettings SettingsTabAbout) } }) stDocBase
            (stAfterBusyOps, _) <- runActionQueue env
                [ DisplayAct CloseSettingsModal
                , DisplayAct (SwitchSettingsTab SettingsTabDisplay)
                , LifecycleAct (BrowserPopState "/")
                , RevisionDiffAct ToggleRevisionHistory
                , DisplayAct ToggleZenMode
                , ExportModalAct OpenExportModal
                , PaletteAct ToggleCommandPalette
                ]
                stBusyAbout
            wsAfterBusyOps <- expectWorkspace stAfterBusyOps
            settingsModalTabMaybe stAfterBusyOps `shouldBe` Just SettingsTabAbout
            wsAfterBusyOps.tools.revisionHistory.isOpen `shouldBe` False
            wsAfterBusyOps.ui.zenModeActive `shouldBe` False
            isExportModalOpen stAfterBusyOps `shouldBe` False
            isCommandPaletteOpen stAfterBusyOps `shouldBe` False

            -- 8. Active Settings tab re-click is an idempotent no-op preserving typed inputs & fetchSeq (C3), and InspectorOrganize re-click skips redundant backlinks fetch (M2)
            let stAccTyped :: ClientState
                stAccTyped = withWs (\ ws -> ws
                    { ui      = ws.ui { activeModal = Just (ModalSettings SettingsTabAccount) }
                    , account = ws.account
                        { accountSettings = emptyAccountSettingsState
                        { accountDisplayNameInput = "入力中の名前"
                        , sessionsFetchSeq        = mkReqSeq 7
                        }
                        }
                    }) stDocBase
            (stAccReclick, _) <- runActionQueue env [DisplayAct (SwitchSettingsTab SettingsTabAccount)] stAccTyped
            wsAccReclick <- expectWorkspace stAccReclick
            wsAccReclick.account.accountSettings.accountDisplayNameInput `shouldBe` "入力中の名前"
            wsAccReclick.account.accountSettings.sessionsFetchSeq `shouldBe` mkReqSeq 7

            let stAboutActive :: ClientState
                stAboutActive = withDev
                    (\ d -> d
                        { versionInfo = VersionInfoModalState
                            { clientBuildInfo        = d.versionInfo.clientBuildInfo
                            , serverState            = d.versionInfo.serverState
                            , swStatus               = d.versionInfo.swStatus
                            , runtimeDiagnostics     = d.versionInfo.runtimeDiagnostics
                            , runtimeDiagCopyOutcome = d.versionInfo.runtimeDiagCopyOutcome
                            , isCheckingSw           = d.versionInfo.isCheckingSw
                            , swCheckOutcome         = d.versionInfo.swCheckOutcome
                            , confirmingCacheRebuild = d.versionInfo.confirmingCacheRebuild
                            , isRebuildingCache      = d.versionInfo.isRebuildingCache
                            , cacheRebuildOutcome    = d.versionInfo.cacheRebuildOutcome
                            , fetchSeq               = mkReqSeq 9
                            }
                        }) $
                    withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalSettings SettingsTabAbout) } }) stDocBase
            (stAboutReclick, _) <- runActionQueue env [DisplayAct (SwitchSettingsTab SettingsTabAbout)] stAboutActive
            stAboutReclick.device.versionInfo.fetchSeq `shouldBe` mkReqSeq 9

            let stOrgOpen :: ClientState
                stOrgOpen = withWs (\ ws -> ws
                    { drafts = ws.drafts
                        { backlinksState = ws.drafts.backlinksState
                        { backlinksDocId = Just docMd.id
                        , backlinksData  = AsyncReady BacklinksData { items = [], returnedCount = 0, truncated = False, fromCache = False }
                        , backlinksSeq   = mkReqSeq 5
                        }
                        }
                    , ui     = ws.ui { inspectorTab = Just InspectorOrganize }
                    }) stDocBase
            (stOrgReclick, _) <- runActionQueue env [DisplayAct (OpenInspectorTab InspectorOrganize)] stOrgOpen
            wsField (.drafts.backlinksState.backlinksSeq) stOrgReclick `shouldBe` Just (mkReqSeq 5)

            -- 9. ARIA: Public Share Settings modal omits dangling role="tabpanel", while Auth Settings & Inspector emit roving tabindex (M4)
            tokPub <- expectRight (mkShareToken "m78pubtoken1234567890abcdefghijk")
            let stPubSettings :: ClientState
                stPubSettings = (initialClientState bundledExtensions)
                    { session = SessionPublicShare
                        (initialPublicShareViewState (mkReqSeq 1) WritingHorizontal tokPub)
                        PriorBooting
                        (Just SettingsTabDisplay)
                    }
                pubSettingsHtml :: Text
                pubSettingsHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stPubSettings (viewClient jaMessages stPubSettings)))
                stDocDisplay :: ClientState
                stDocDisplay = withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalSettings SettingsTabDisplay) } }) stDocBase
                authSettingsHtml :: Text
                authSettingsHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stDocDisplay (viewClient jaMessages stDocDisplay)))
                stDocOutline :: ClientState
                stDocOutline = withWs (\ ws -> ws { ui = ws.ui { inspectorTab = Just InspectorOutline } }) stDocBase
                inspHtml :: Text
                inspHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stDocOutline (viewClient jaMessages stDocOutline)))
            pubSettingsHtml `shouldSatisfy` (not . Txt.isInfixOf "role=\"tabpanel\"")
            authSettingsHtml `shouldSatisfy` Txt.isInfixOf "tabindex=\"0\""
            authSettingsHtml `shouldSatisfy` Txt.isInfixOf "tabindex=\"-1\""
            inspHtml `shouldSatisfy` Txt.isInfixOf "tabindex=\"0\""
            inspHtml `shouldSatisfy` Txt.isInfixOf "tabindex=\"-1\""

            -- 10. M88 Phase 2: <tt-codemirror-editor> reflects data-view-mode="edit|split|preview" while staying permanently inside .tt-cm-pane (index 1 of .tt-workspace)
            let renderDocModeHtml :: EditorViewMode -> Maybe InspectorTab -> Text
                renderDocModeHtml vm mTab =
                    let stVm :: ClientState
                        stVm = withWs
                            (\ ws -> ws
                                { editor = ws.editor { editorViewMode = vm }
                                , ui     = ws.ui { inspectorTab = mTab }
                                }
                            )
                            stDocBase
                    in  TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stVm (viewClient jaMessages stVm)))
            renderDocModeHtml ModeEdit Nothing `shouldSatisfy` Txt.isInfixOf "data-view-mode=\"edit\""
            renderDocModeHtml ModeSplit (Just InspectorOutline) `shouldSatisfy` Txt.isInfixOf "data-view-mode=\"split\""
            renderDocModeHtml ModePreview Nothing `shouldSatisfy` Txt.isInfixOf "data-view-mode=\"preview\""
            renderDocModeHtml ModePreview (Just InspectorOrganize) `shouldSatisfy` Txt.isInfixOf "<div class=\"tt-cm-pane\"><tt-codemirror-editor"

            -- 11. M88 Phase 2: computeTextStatsWithSelection & applyDocumentLoaded populate editorStats from saved cursorPositions so selection-scoped extensions work in deferred ModePreview without EvtCursorMoved
            computeTextStatsWithSelection "😀x\nyz" 2 5 `shouldBe` EditorStats
                { lineCount          = 2
                , charCount          = 6
                , cursorLine         = 2
                , cursorCol          = 2
                , selectionStart     = 2
                , selectionEnd       = 5
                , codePointCount     = 5
                , selectedCodePoints = 3
                , selectionCount     = 1
                }
            docSel <- mkSampleDocument "doc-m88-deferred-sel" "選択範囲保持テスト"
            fallbackUid <- mkSampleUserId "u-fallback"
            let docSelWithSpaces :: Document
                docSelWithSpaces = withDocBody (DocumentBody "keep1  \ntrim2  \nkeep3  ") docSel
                ownerUid :: UserId
                ownerUid = maybe fallbackUid (.id) (currentUserProfile stDocBase)
                savedSelPos :: DocumentCursorPosition
                savedSelPos = DocumentCursorPosition
                    { ownerId      = ownerUid
                    , docId        = docSelWithSpaces.id
                    , cursorOffset = 15
                    , scrollTop    = 120
                    , updatedAt    = sampleUtcTime
                    , continuity   = emptyLocalCursorContinuity { selectionAnchor = Just 8 }
                    }
                stOpeningPreview :: ClientState
                stOpeningPreview = withWs
                    (\ ws -> ws
                        { editor      = ws.editor { openingDocumentId = Just docSelWithSpaces.id }
                        , cache       = ws.cache { docViewModes = Map.singleton docSelWithSpaces.id ModePreview }
                        , cursorState = ws.cursorState { cursorPositions = Map.singleton docSelWithSpaces.id savedSelPos }
                        }
                    )
                    stDocBase
                stLoadedDeferred :: ClientState
                stLoadedDeferred = applyDocumentLoaded jaMessages docSelWithSpaces.id (Right docSelWithSpaces) stOpeningPreview
            wsField (\ ws -> fmap (.editorStats) ws.editor.activeEditor) stLoadedDeferred `shouldBe` Just (Just EditorStats
                { lineCount          = 3
                , charCount          = 23
                , cursorLine         = 2
                , cursorCol          = 8
                , selectionStart     = 8
                , selectionEnd       = 15
                , codePointCount     = 23
                , selectedCodePoints = 7
                , selectionCount     = 1
                })
            (selEnv, _, selCmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            (stAfterPreviewTrim, _) <- runActionQueue
                selEnv
                [ExtensionAct (RunExtensionCommand (ExtensionId "trim-trailing-spaces") (CommandId "trim"))]
                stLoadedDeferred
            toText (activeDraftOrEmpty stAfterPreviewTrim).body `shouldBe` "keep1  \ntrim2\nkeep3  "
            wsField (\ ws -> fmap (.editorStats) ws.editor.activeEditor) stAfterPreviewTrim `shouldBe` Just (Just EditorStats
                { lineCount          = 3
                , charCount          = 21
                , cursorLine         = 2
                , cursorCol          = 6
                , selectionStart     = 8
                , selectionEnd       = 13
                , codePointCount     = 21
                , selectedCodePoints = 5
                , selectionCount     = 1
                })
            cmdsAfterTrim <- readIORef selCmdRef
            case [p | CmdSyncDocument p <- cmdsAfterTrim] of
                [p] -> p.selection `shouldBe` Just (8, 13)
                other -> expectationFailure ("Expected 1 CmdSyncDocument with updated selection, got: " <> show (length other))

