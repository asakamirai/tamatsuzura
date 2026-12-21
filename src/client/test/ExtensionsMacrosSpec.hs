{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE LambdaCase            #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 拡張機能レジストリ・ExtensionApi v2・ショートカット・キーボードマクロ・コマンドパレットテスト。
module ExtensionsMacrosSpec
    ( spec
    ) where

import           Control.Monad                        (forM_, when)
import qualified Data.Aeson                           as Aeson
import qualified Data.ByteString.Lazy                 as LazyBS
import           Data.IORef                           (modifyIORef', newIORef, readIORef, writeIORef)
import qualified Data.Map.Strict                      as Map
import           Data.Maybe                           (fromMaybe, isJust)
import qualified Data.Set                             as Set
import           Data.Text                            (Text)
import qualified Data.Text                            as Txt
import qualified Data.Text.Encoding                   as TxtEnc
import           Data.Time.Clock                      (UTCTime(..), addUTCTime)
import           Miso.Html.Render                     (toHtmlWith)
import           TamaTsuzura.Client.Api
    ( HttpMethod(..)
    , HttpRequest(..)
    , HttpResponse(..)
    , defaultAppBasePath
    , mkHttpResponse
    )
import           TamaTsuzura.Client.App
    ( ClientAction(..)
    , ClientEnv(..)
    , ClientState(..)
    , EditorDraft(..)
    , EditorViewMode(..)
    , InspectorTab(..)
    , MobilePane(..)
    , PendingNavigation(..)
    , PendingShortcutConflict(..)
    , RevisionHistoryState(..)
    , SearchPanelState(..)
    , SettingsTab(..)
    , ShortcutEditorAction(..)
    , ShortcutEditorState(..)
    , MacroUiState(..)
    , ExtensionCatalogEntry(..)
    , emptyShortcutEditorState
    , applyDocumentCreated
    , applyDocumentLoaded
    , applyDocumentPermanentlyDeleted
    , applyDocumentSoftDeleted
    , applyExtensionCommand
    , applySessionExpired
    , buildEditorSyncPayloadForOpen
    , buildPaletteCommands
    , buildQuickDocCandidates
    , buildShortcutSyncPayload
    , currentUserId
    , statusNoticeMessage
    , draftFromDocument
    , emptyAuthFormState
    , emptyMacroUiState
    , emptyRevisionHistoryState
    , initialClientState
    , shouldAutoFocusEditorOnOpen
    , effectiveQuickBarCommands
    , nextEditorViewModeForToggle
    , resetWorkspaceForUnauthenticated
    , PreviewCacheState(..)
    , PrefsSyncState(..)
    , QuickPaletteState(..)
    , setRecentDocIds
    , ExtensionRuntimeState(..)
    , ExportModalAction(..)
    , MacroAction(..)
    , RevisionDiffAction(..)
    , ReqSeq(..)
    , mkReqSeq
    , mkSessionSeq
    , nextReqSeq
    , AuthAction(..)
    , DisplayAction(..)
    , DocumentsAction(..)
    , EditorAction(..)
    , ExtensionAction(..)
    , LifecycleAction(..)
    , OfflineSyncAction(..)
    , PaletteAction(..)
    , PrefsSyncAction(..)
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    , EditorEvent(..)
    , EditorStats(..)
    , EditorSyncPayload(..)
    , HeadingLevel(..)
    , InlineFormatKind(..)
    , ListFormatKind(..)
    , PendingEditorBody(..)
    , ShortcutSyncPayload(..)
    , computeTextStats
    , decodeEditorEventJson
    , emptyEditorStats
    , encodeEditorCommandJson
    )
import           TamaTsuzura.Client.ExtensionRegistry (bundledExtensions)
import           TamaTsuzura.Client.FileTransfer
    ( ExportBoutenOption(..)
    , ExportConversionOptions(..)
    , ExportSpec(..)
    , ExportTarget(..)
    , FilePickResult(..)
    , buildConvertedExportFileName
    , buildConvertedExportSpec
    , defaultExportConversionOptions
    , resolveEffectiveBoutenMode
    )
import           TamaTsuzura.Client.I18n
    ( EditorToolsUiMessages(..)
    , PaletteUiMessages(..)
    , ShortcutUiMessages(..)
    , UiMessages(..)
    , formatExtensionCategory
    , formatExtensionError
    , formatExtensionSummary
    , jaMessages
    )
import           TamaTsuzura.Client.I18n.En           (enMessages)
import           TamaTsuzura.Client.OfflineSync
    ( CachedDocumentSummary(..)
    , DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , SyncedDisplaySettings(..)
    , ExtQuickBarMode(..)
    , LayoutDensity(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , PreviewWritingDirection(..)
    , TabDeleteKind(..)
    , TabSyncEvent(..)
    , ThemeMode(..)
    , UiLocale(..)
    , UserExtensionPrefs(..)
    , decodeTabSyncEventJson
    , decodeUserExtensionPrefsJson
    , defaultDeviceLayoutPrefs
    , defaultDisplaySettings
    , defaultUserExtensionPrefs
    , encodeTabSyncEventJson
    , encodeUserExtensionPrefsJson
    , mkLocalDocumentId
    , noopOfflineStore
    , serverPayloadToUserExtensionPrefs
    , userExtensionPrefsToServerPayload
    )
import           TamaTsuzura.Client.PrefsTransfer     (ShortcutImportResult(..), buildShortcutsExportSpec, parseShortcutsImportJson)
import qualified TamaTsuzura.Common.Preferences       as Prefs
import           TamaTsuzura.Client.Macro
    ( MacroMarkdownAction(..)
    , MacroPlayMode(..)
    , MacroReplayExtResult(..)
    , MacroReplayFinishedPayload(..)
    , MacroReplayRequest(..)
    , MacroSearchSnapshot(..)
    , MacroSlot(..)
    , MacroSlotId(..)
    , MacroStep(..)
    , MacroStopReason(..)
    , MacroStore(..)
    , defaultMacroStore
    , deleteMacroSlot
    , deleteMacroStepAt
    , duplicateMacroSlot
    , encodeMacroStoreValue
    , findMacroSlot
    , formatMacroStepJapanese
    , getActiveMacroSlot
    , maxMacroRepeatCount
    , maxMacroSlots
    , maxMacroSteps
    , moveMacroStep
    , parseMacroStoreValue
    , quickSlotId
    , renameMacroSlot
    , sanitizeMacroStore
    , saveMacroAsNewSlot
    , setActiveMacroSlot
    , summarizeMacroStep
    , updateLastRepeatPrefs
    , upsertRecordedMacro
    )
import           TamaTsuzura.Client.Markdown
    ( HtmlBoutenStyle(..)
    , HtmlWritingDirection(..)
    , escapeHtmlText
    , parseMarkdown
    , renderBlocksAsNovelPlainText
    , renderStandaloneHtmlDocumentWithOptions
    )
import           TamaTsuzura.Client.QuickPalette
    ( AppCommandCategory(..)
    , AppCommandId(..)
    , MacroBasicCommand(..)
    , PaletteCommandKey(..)
    , PaletteMode(..)
    , QuickCommandCandidate(..)
    , QuickDocCandidate(..)
    , clampActiveIndex
    , matchFuzzyToken
    , maxRecentCommands
    , maxRecentDocuments
    , mergeQuickDocSummaries
    , moveActiveIndex
    , mruRankBonus
    , rankQuickCommandCandidates
    , rankQuickDocCandidates
    , recordMruItem
    , removeMruItem
    , renameMruItem
    , scoreMultiFieldQuery
    , tokenizePaletteQuery
    )
import           TamaTsuzura.Client.Routing           (BrowserRouter(..), HistoryMode(..))
import           TamaTsuzura.Client.Shortcuts
    ( CustomShortcutMap
    , KeyChord(..)
    , KeyToken(..)
    , ShortcutCategory(..)
    , ShortcutEntry(..)
    , ShortcutId(..)
    , ShortcutOverride(..)
    , ShortcutPlatform(..)
    , ShortcutSection(..)
    , ShortcutSymbol(..)
    , ShortcutSyncBinding(..)
    , ShortcutTarget(..)
    , ShortcutValidationError(..)
    , applyShortcutOverride
    , buildShortcutSyncEntries
    , buildShortcutSyncEntriesWithMacros
    , defaultKeyChords
    , effectiveKeyChords
    , effectivePrimaryKey
    , effectiveShortcutDisplayKeys
    , encodeKeyChord
    , encodeShortcutTarget
    , findConflictingTargets
    , findResetConflicts
    , findTargetsByChord
    , formatEditorPlaceholder
    , formatEditorPlaceholderWithCustom
    , formatKeyChordCodeMirror
    , formatKeyChordDisplay
    , formatTitleWithCustomShortcut
    , formatTitleWithShortcut
    , hasDefaultShortcut
    , parseKeyChord
    , parseShortcutTarget
    , resetShortcutTarget
    , sanitizeCustomShortcuts
    , shortcutCatalog
    , shortcutIdFromKey
    , shortcutIdToKey
    , shortcutKeyBindings
    , shortcutPlatformFromBool
    , shortcutPrimaryKey
    , validateKeyChord
    )
import           TamaTsuzura.Client.View              (viewClient)
import           TamaTsuzura.Common.Api               (DocumentStatusFilter(..), UpdateDocumentRequest(..), mkDocumentListResponse)
import           TamaTsuzura.Common.Auth              (UserId)
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , FolderPath
    , TagSet
    , emptyTagSet
    , initialRevisionNumber
    , mkDocumentId
    , mkFolderPath
    , mkTagSetFromTexts
    , nextRevisionNumber
    , toDocumentSummary
    , withDocumentSummary
    )
import           TamaTsuzura.Common.Quantity          (zeroNonNegativeInt)
import           TamaTsuzura.Common.Revision          (RevisionListResponse(..))
import           TamaTsuzura.Common.Ruby              (BoutenConvertMode(..), RubyStyle(..))
import           TamaTsuzura.Common.Text              (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId(..)
    , ExtensionCategory(..)
    , ExtensionCommandInfo(..)
    , ExtensionError(..)
    , ExtensionErrorCode(..)
    , ExtensionId(..)
    , ExtensionMetadata(..)
    , ResolvedLocale(..)
    , jaEnText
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
    , setDisplayDevice
    , setWsCustomShortcuts
    , setRevisionHistoryOpen
    , ActiveEditor(..)
    , ActiveMenu(..)
    , ConfirmDialog(..)
    , ActiveModal(..)
    , activeDraftOrEmpty
    , activeEditorStatsOrEmpty
    , extParamPromptMaybe
    , isActiveMetaDirty
    , isCommandPaletteOpen
    , isExportModalOpen
    , isMacroManagerModalOpen
    , mapActiveEditor
    , selectedDocId
    , setActiveDraft
    , settingsModalTabMaybe
    , withEditorDoc
    , withEditorDocAndDraft
    , isMenuOpen
    , mkActiveSaveOp
    , pendingNavigationMaybe
    , sampleUtcTime
    , sampleLaterUtcTime
    , mkSampleDocument
    , expectRight
    , isLeftEither
    , withDocBody
    , withDocDeletedAt
    , withDraftBody
    , withDraftFormat
    , mkTestSearchPanel
    , mkMockClientEnv
    , mkFullMockClientEnv
    , runUpdateStep
    , runActionQueue
    , mkSampleUserId
    , mkAuthenticatedState
    , mkUnauthenticatedState
    , DeviceState(..)
    , WsAccountState(..)
    , WsCacheState(..)
    , WsEditorState(..)
    , WsListState(..)
    , WsToolsState(..)
    , WsUiState(..)
    , WorkspaceState(..)
    , SessionResetCounters(..)
    , freshWorkspaceState
    , maxInMemoryCachedDocs
    , workspaceMaybe
    , isUnauthenticatedSession
    , expectWorkspace
    , withWs
    , withDev
    , wsField
    )

-- | 拡張機能レジストリ・ExtensionApi v2・ショートカット・キーボードマクロ・コマンドパレットテスト。
spec :: Spec
spec = do
    describe "M5 Phase 2: Bundled extension registry, enable/disable UI, and command execution" $ do
        it "toggles extensions panel mutually exclusively with revision history and toggles enabled state" $ do
            baseState <- mkAuthenticatedState
            doc <- mkSampleDocument "doc-ext-mvu" "拡張検証"
            (env, _, _, _, _, _) <- mkFullMockClientEnv (\ _ -> pure (Left "no-http")) (pure (Right [])) (pure FilePickCancelled)
            let s0 :: ClientState
                s0 = withWs (\ ws -> ws
                    { tools = ws.tools { revisionHistory = emptyRevisionHistoryState { isOpen = True, documentId = Just doc.id } }
                    })
                    (withEditorDocAndDraft doc (withDraftBody (DocumentBody "#見出し\n* 項目\nＴａｍａ　１２３\n") (draftFromDocument doc)) baseState)
            -- Opening extensions tab in unified Settings modal closes revision history panel
            (sOpen, _) <- runActionQueue env [ExtensionAct ToggleExtensionsPanel] s0
            settingsModalTabMaybe sOpen `shouldBe` Just SettingsTabExtensions
            wsField (.tools.revisionHistory.isOpen) sOpen `shouldBe` Just False

            -- Disabled opt-in extension (text-transform) is rejected before execution
            (sRejected, _) <- runActionQueue env [ExtensionAct (RunExtensionCommand (ExtensionId "text-transform") (CommandId "normalize-fullwidth-alnum"))] sOpen
            sRejected.device.lastError `shouldBe` Just jaMessages.errExtensionNotEnabled
            (activeDraftOrEmpty sRejected).body `shouldBe` (activeDraftOrEmpty sOpen).body

            -- Enabling text-transform allows running its commands and updates view/status bar
            (sEnabled, _) <- runActionQueue env [ExtensionAct (ToggleExtensionEnabled (ExtensionId "text-transform"))] sRejected
            wsField (Set.member (ExtensionId "text-transform") . (.tools.extRuntime.enabledExtensions)) sEnabled `shouldBe` Just True

            let htmlPanel :: Text
                htmlPanel = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sEnabled (viewClient jaMessages sEnabled)))
            htmlPanel `shouldSatisfy` Txt.isInfixOf jaMessages.extensionsPanelHeading
            htmlPanel `shouldSatisfy` Txt.isInfixOf "4 / 8件"
            htmlPanel `shouldSatisfy` Txt.isInfixOf jaMessages.extensionsMarkdownOnly
            htmlPanel `shouldSatisfy` Txt.isInfixOf "行をソート"

            -- Closing extensions tab in unified Settings modal
            (sClosed, _) <- runActionQueue env [ExtensionAct ToggleExtensionsPanel] sEnabled
            settingsModalTabMaybe sClosed `shouldBe` Nothing

        it "executes markdown formatter, TOC generator, and text transform commands with sync/draft side effects and error handling" $ do
            baseState <- mkAuthenticatedState
            doc <- mkSampleDocument "doc-ext-run" "整形検証"
            (env, _, cmdRef, savedDraftsRef, _, _) <- mkFullMockClientEnv (\ _ -> pure (Left "no-http")) (pure (Right [])) (pure FilePickCancelled)
            let s0 :: ClientState
                s0 = withWs (\ ws -> ws
                    { tools = ws.tools
                        { extRuntime = ws.tools.extRuntime { enabledExtensions = Set.insert (ExtensionId "text-transform") ws.tools.extRuntime.enabledExtensions }
                        }
                    })
                    (withEditorDocAndDraft doc (withDraftBody (DocumentBody "#   見出し   \n* 項目\nＴａｍａ　１２３\n") (draftFromDocument doc)) baseState)
            (s1, _) <- runActionQueue env
                [ ExtensionAct (RunExtensionCommand (ExtensionId "markdown-formatter") (CommandId "format-markdown"))
                , ExtensionAct (RunExtensionCommand (ExtensionId "text-transform") (CommandId "normalize-fullwidth-alnum"))
                ]
                s0
            (activeDraftOrEmpty s1).body `shouldBe` DocumentBody "# 見出し\n- 項目\nTama 123\n"
            s1.device.lastError `shouldBe` Nothing
            statusNoticeMessage s1 `shouldBe` Just "全角英数字を半角へ統一しました（8 文字変換）。"
            cmds <- readIORef cmdRef
            cmds `shouldSatisfy` (not . null)
            savedDrafts <- readIORef savedDraftsRef
            savedDrafts `shouldSatisfy` (not . null)

            -- Plain text format blocks markdownOnly command with localized error
            let sPlain :: ClientState
                sPlain = setActiveDraft (withDraftFormat FormatPlainText (activeDraftOrEmpty s1)) s1
            (sFmtErr, _) <- runActionQueue env [ExtensionAct (RunExtensionCommand (ExtensionId "markdown-formatter") (CommandId "format-markdown"))] sPlain
            sFmtErr.device.lastError `shouldBe` Just jaMessages.errExtensionUnsupportedFmt

            -- ExtensionCommandFailed (insert-toc without headings) surfaces localized error
            let sNoHeadings :: ClientState
                sNoHeadings = setActiveDraft (withDraftBody (DocumentBody "見出しなし") (activeDraftOrEmpty s1)) s1
            (sTocErr, _) <- runActionQueue env [ExtensionAct (RunExtensionCommand (ExtensionId "markdown-formatter") (CommandId "insert-toc"))] sNoHeadings
            sTocErr.device.lastError `shouldSatisfy` maybe False (Txt.isPrefixOf jaMessages.errExtensionFailedPrefix)

            -- Pure applyExtensionCommand reports missing command ID cleanly
            applyExtensionCommand bundledExtensions (ExtensionId "markdown-formatter") (CommandId "no-such-cmd") s1
                `shouldBe` Left (ExtensionCommandNotFound (ExtensionId "markdown-formatter") (CommandId "no-such-cmd"))

        it "enforces mutual exclusion, lifecycle resets, safety guards, unknown ID ignore, and view/I18n details" $ do
            baseState <- mkAuthenticatedState
            doc1 <- mkSampleDocument "doc-ext-g1" "文書1"
            doc2 <- mkSampleDocument "doc-ext-g2" "文書2"
            let handler :: HttpRequest -> IO (Either Text HttpResponse)
                handler req
                    | req.method == MethodGet && req.url == "/api/documents/doc-ext-g1/revisions" =
                        pure (Right (mkHttpResponse 200 (encodeStrict (RevisionListResponse [] zeroNonNegativeInt Nothing))))
                    | req.method == MethodGet && req.url == "/api/documents?status=trashed" =
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [] 0))))
                    | otherwise =
                        pure (Left "unexpected")
            (env, _, cmdRef, savedDraftsRef, _, _) <- mkFullMockClientEnv handler (pure (Right [])) (pure FilePickCancelled)

            let sOpen :: ClientState
                sOpen = withWs (\ ws -> ws
                    { ui    = ws.ui { activeModal = Just (ModalSettings SettingsTabExtensions) }
                    , tools = ws.tools
                        { extRuntime = ws.tools.extRuntime
                        { enabledExtensions = Set.insert (ExtensionId "text-transform") ws.tools.extRuntime.enabledExtensions
                        }
                        }
                    }) (withEditorDoc doc1 baseState)
            wsOpen <- expectWorkspace sOpen

            -- Reverse mutual exclusion: opening revision history closes settings/extensions modal
            (sRevOpen, _) <- runActionQueue env [RevisionDiffAct ToggleRevisionHistory] sOpen
            wsField (.tools.revisionHistory.isOpen) sRevOpen `shouldBe` Just True
            settingsModalTabMaybe sRevOpen `shouldBe` Nothing

            -- Unknown extension ID does not pollute enabledExtensions
            (sUnknownToggle, _) <- runActionQueue env [ExtensionAct (ToggleExtensionEnabled (ExtensionId "unknown-ext"))] sOpen
            wsUnknownToggle <- expectWorkspace sUnknownToggle
            wsUnknownToggle.tools.extRuntime.enabledExtensions `shouldBe` wsOpen.tools.extRuntime.enabledExtensions

            -- Document load / create / soft-delete / permanent-delete / status switch close SettingsTabExtensions
            let sAfterLoad :: ClientState
                sAfterLoad = applyDocumentLoaded jaMessages doc2.id (Right doc2) (withWs (\ ws -> ws { editor = ws.editor { openingDocumentId = Just doc2.id } }) sOpen)

                sAfterCreate :: ClientState
                sAfterCreate = applyDocumentCreated jaMessages (Right doc2) sOpen

                sAfterSoftDel :: ClientState
                sAfterSoftDel = applyDocumentSoftDeleted jaMessages doc1.id (Right (withDocDeletedAt (Just sampleUtcTime) doc1)) sOpen

                sAfterPermDel :: ClientState
                sAfterPermDel = applyDocumentPermanentlyDeleted jaMessages doc1.id (Right ()) sOpen

                sExpired :: ClientState
                sExpired = applySessionExpired jaMessages sOpen
            settingsModalTabMaybe sAfterLoad `shouldBe` Nothing
            settingsModalTabMaybe sAfterCreate `shouldBe` Nothing
            settingsModalTabMaybe sAfterSoftDel `shouldBe` Nothing
            settingsModalTabMaybe sAfterPermDel `shouldBe` Nothing
            settingsModalTabMaybe sExpired `shouldBe` Nothing
            isUnauthenticatedSession sExpired `shouldBe` True
            workspaceMaybe sExpired `shouldBe` Nothing
            Set.size (freshWorkspaceState sExpired.device.extensionCatalog sExpired.device.resetCounters False False maxInMemoryCachedDocs).tools.extRuntime.enabledExtensions `shouldBe` 3

            (sSwitchedTab, _) <- runActionQueue env [DocumentsAct (RequestStatusFilter StatusTrashed)] sOpen
            settingsModalTabMaybe sSwitchedTab `shouldBe` Nothing

            -- Safety guards: trashed, saving, mutating, restoring, and Nothing selectedDocument block RunExtensionCommand
            let runTrimCmd :: ClientAction
                runTrimCmd = ExtensionAct (RunExtensionCommand (ExtensionId "trim-trailing-spaces") (CommandId "trim"))

                blockedStates :: [ClientState]
                blockedStates =
                    [ mapActiveEditor (\ ed -> ed { selectedDoc = withDocDeletedAt (Just sampleUtcTime) doc1 }) sOpen
                    , withWs (\ ws -> ws { editor = ws.editor { activeSave = Just (mkActiveSaveOp doc1 (activeDraftOrEmpty sOpen)) } }) sOpen
                    , withWs (\ ws -> ws { editor = ws.editor { mutatingDocumentId = Just doc1.id } }) sOpen
                    , withWs (\ ws -> ws { editor = ws.editor { restoringRevisionDoc = Just doc1.id } }) sOpen
                    , withWs (\ ws -> ws { editor = ws.editor { activeEditor = Nothing } }) sOpen
                    ]
            mapM_ (\ st -> do
                writeIORef cmdRef []
                writeIORef savedDraftsRef []
                (after, _) <- runActionQueue env [runTrimCmd] st
                (activeDraftOrEmpty after).body `shouldBe` (activeDraftOrEmpty st).body
                readIORef cmdRef >>= (`shouldBe` [])
                readIORef savedDraftsRef >>= (`shouldBe` [])
                ) blockedStates

            -- View: open extensions tab in Settings modal keeps CodeMirror mounted, plain_text hides MD quick action, trashed shows hint
            let htmlOpen :: Text
                htmlOpen = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sOpen (viewClient jaMessages sOpen)))

                sPlain :: ClientState
                sPlain = setActiveDraft (withDraftFormat FormatPlainText (activeDraftOrEmpty sOpen)) (withWs (\ ws -> ws { ui = ws.ui { activeModal = Nothing } }) sOpen)

                htmlPlain :: Text
                htmlPlain = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sPlain (viewClient jaMessages sPlain)))

                sTrashed :: ClientState
                sTrashed = mapActiveEditor (\ ed -> ed { selectedDoc = withDocDeletedAt (Just sampleUtcTime) doc1 }) sOpen

                htmlTrashed :: Text
                htmlTrashed = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sTrashed (viewClient jaMessages sTrashed)))
            htmlOpen `shouldSatisfy` Txt.isInfixOf "tt-settings-ext-tab"
            htmlOpen `shouldSatisfy` Txt.isInfixOf "<tt-codemirror-editor"
            htmlPlain `shouldSatisfy` (not . Txt.isInfixOf "Markdown 書式整形")
            htmlTrashed `shouldSatisfy` Txt.isInfixOf jaMessages.extensionsTrashedHint

            -- I18n formatters for extension categories and errors
            formatExtensionCategory jaMessages CategoryFormatting `shouldBe` jaMessages.extensionsCatFormatting
            formatExtensionCategory jaMessages CategoryMarkdown `shouldBe` jaMessages.extensionsCatMarkdown
            formatExtensionCategory jaMessages CategoryTextTransform `shouldBe` jaMessages.extensionsCatTextTransform
            formatExtensionError jaMessages (ExtensionUnsupportedFormat FormatMarkdown FormatPlainText)
                `shouldBe` jaMessages.errExtensionUnsupportedFmt
            formatExtensionError jaMessages (ExtensionCommandNotFound (ExtensionId "e") (CommandId "c"))
                `shouldBe` jaMessages.errExtensionNotFound
            formatExtensionError jaMessages (ExtensionExecutionError ExtErrCommandFailed (jaEnText "boom" "boom"))
                `shouldBe` (jaMessages.errExtensionFailedPrefix <> " (boom)")


    describe "M19 Phase 4: Extension params persistence, no-doc extension settings, and I18n localization" $ do
        it "allows opening extension settings without a selected document and localizes extension error/summary via UiMessages" $ do
            authBase <- mkAuthenticatedState
            (env0, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))

            -- ToggleExtensionsPanel opens unified Settings -> Extensions modal when selectedDocument == Nothing and renders extensionsNoDocHint
            (sNoDocOpen, _) <- runActionQueue env0 [ExtensionAct ToggleExtensionsPanel] authBase
            settingsModalTabMaybe sNoDocOpen `shouldBe` Just SettingsTabExtensions
            let noDocHtml :: Text
                noDocHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sNoDocOpen (viewClient jaMessages sNoDocOpen)))
            noDocHtml `shouldSatisfy` Txt.isInfixOf jaMessages.extensionsNoDocHint

            -- Closing Settings -> Extensions keeps mobilePane intact
            (sNoDocClosed, _) <- runActionQueue env0 [ExtensionAct ToggleExtensionsPanel] sNoDocOpen
            settingsModalTabMaybe sNoDocClosed `shouldBe` Nothing
            wsField (.editor.mobilePane) sNoDocClosed `shouldBe` Just PaneList

            -- formatExtensionError resolves LocalizedText per locale, and enMessages renders extension panel in English via LocalizedText
            formatExtensionError enMessages (ExtensionExecutionError ExtErrNoTargetFound (jaEnText "見出しがありません。" "No headings found."))
                `shouldBe` (enMessages.errExtensionFailedPrefix <> " (No headings found.)")
            let enPanelHtml :: Text
                enPanelHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sNoDocOpen (viewClient enMessages sNoDocOpen)))
            enPanelHtml `shouldSatisfy` Txt.isInfixOf "Markdown Formatter"
            enPanelHtml `shouldSatisfy` Txt.isInfixOf "Generate / update TOC"
            enPanelHtml `shouldSatisfy` Txt.isInfixOf "disabled"

            -- Opening extensions modal from mobile list view while a doc is selected opens SettingsTabExtensions overlay cleanly
            docMob <- mkSampleDocument "doc-mob-ext" "モバイル文書"
            let sMobList :: ClientState
                sMobList = withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneList } }) (withEditorDoc docMob authBase)
            (sMobOpen, _) <- runActionQueue env0 [ExtensionAct ToggleExtensionsPanel] sMobList
            settingsModalTabMaybe sMobOpen `shouldBe` Just SettingsTabExtensions


    describe "M24 Phase 3: ruby-tools bundled extension, helper bar ruby/bouten snippets, and HTML/novel-site exports" $ do
        it "encodes CmdInsertRubySnippet, renders helper bar ruby/bouten buttons, and runs ruby-tools via MVU with I18n summaries" $ do
            encodeEditorCommandJson (CmdInsertRubySnippet "｜" "《" "》")
                `shouldSatisfy` \ j ->
                    Txt.isInfixOf "\"insertRubySnippet\"" j
                        && Txt.isInfixOf "\"opener\":\"｜\"" j
                        && Txt.isInfixOf "\"readOpen\":\"《\"" j
                        && Txt.isInfixOf "\"readClose\":\"》\"" j

            (env, _reqRef, cmdRef) <- mkMockClientEnv (const (pure (Left "unused")))
            doc <- mkSampleDocument "doc-ruby-m24" "ルビ執筆"
            authBase <- mkAuthenticatedState
            let activeState :: ClientState
                activeState = withEditorDocAndDraft doc (withDraftBody (DocumentBody "{漢字|かんじ}と《《強調》》") (draftFromDocument doc)) authBase

            -- Helper bar includes both Ruby and Bouten buttons with data-keep-editor-focus="true"
            let htmlActive :: Text
                htmlActive = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () activeState (viewClient jaMessages activeState)))
            htmlActive `shouldSatisfy` Txt.isInfixOf jaMessages.mdHelperRuby
            htmlActive `shouldSatisfy` Txt.isInfixOf jaMessages.mdHelperBouten
            htmlActive `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.actionExportUnified

            -- ApplyRubySnippet dispatches CmdInsertRubySnippet
            (_, _) <- runUpdateStep env (EditorAct (ApplyRubySnippet "｜" "《" "》")) activeState
            cmds <- readIORef cmdRef
            cmds `shouldSatisfy` elem (CmdInsertRubySnippet "｜" "《" "》")

            -- Run bundled ruby-tools normalize-ruby command (enabled by default)
            wsField (Set.member (ExtensionId "ruby-tools") . (.tools.extRuntime.enabledExtensions)) activeState `shouldBe` Just True
            (sNorm, _) <- runActionQueue env
                [ ExtensionAct (UpdateExtensionParam (ExtensionId "ruby-tools") (CommandId "normalize-ruby") "bouten_mode" "ruby_dots")
                , ExtensionAct (RunExtensionCommand (ExtensionId "ruby-tools") (CommandId "normalize-ruby"))
                ]
                activeState
            (activeDraftOrEmpty sNorm).body `shouldBe` DocumentBody "漢字《かんじ》と強《・》調《・》"
            statusNoticeMessage sNorm `shouldBe` Just "ルビ・傍点記法を統一しました。"
            formatExtensionSummary jaMessages (Just (jaEnText "ルビと傍点を除去しました。" "Stripped ruby and emphasis dots."))
                `shouldBe` "ルビと傍点を除去しました。"
            formatExtensionSummary enMessages (Just (jaEnText "ルビと傍点を除去しました。" "Stripped ruby and emphasis dots."))
                `shouldBe` "Stripped ruby and emphasis dots."

        it "builds standalone HTML exports with strict XSS escaping, TOC anchor alignment, and all three HTML bouten styles" $ do
            let rawTitle :: Text
                rawTitle = "第一章 <script>\"'&"
                mdBody :: DocumentBody
                mdBody = DocumentBody $ Txt.unlines
                    [ "# 序章 ｜幕開け《プロローグ》"
                    , ""
                    , "- [序章へ](#序章-幕開け)"
                    , ""
                    , "｜<script>《alert(\"x\")》 と 《《強調》》 と [Link](https://example.com/?a=1&b=\"2\")"
                    , ""
                    , "```hs\" onclick=alert(1)"
                    , "main = putStrLn \"<tag>\""
                    , "```"
                    ]

                cssSpec :: ExportSpec
                cssSpec = buildConvertedExportSpec rawTitle mdBody FormatMarkdown defaultExportConversionOptions

                dotSpec :: ExportSpec
                dotSpec = buildConvertedExportSpec rawTitle mdBody FormatMarkdown
                    (defaultExportConversionOptions { htmlBoutenStyle = HtmlBoutenRubyDots })

                stripSpec :: ExportSpec
                stripSpec = buildConvertedExportSpec rawTitle mdBody FormatMarkdown
                    (defaultExportConversionOptions { htmlBoutenStyle = HtmlBoutenStrip })

            cssSpec.mimeType `shouldBe` "text/html;charset=utf-8"
            cssSpec.fileName `shouldSatisfy` Txt.isSuffixOf ".html"
            -- Strict HTML escaping on title, ruby, link attributes, and code block class/body
            cssSpec.content `shouldSatisfy` Txt.isInfixOf "<title>第一章 &lt;script&gt;&quot;&#39;&amp;</title>"
            cssSpec.content `shouldSatisfy` Txt.isInfixOf "<h1 id=\"tt-md-h-序章-幕開け\">"
            cssSpec.content `shouldSatisfy` Txt.isInfixOf "href=\"#tt-md-h-序章-幕開け\""
            cssSpec.content `shouldSatisfy` Txt.isInfixOf "<ruby class=\"tt-md-ruby\">&lt;script&gt;<rp>（</rp><rt>alert(&quot;x&quot;)</rt><rp>）</rp></ruby>"
            cssSpec.content `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-md-bouten\">強調</span>"
            cssSpec.content `shouldSatisfy` Txt.isInfixOf "href=\"https://example.com/?a=1&amp;b=&quot;2&quot;\""
            cssSpec.content `shouldSatisfy` Txt.isInfixOf "<code class=\"language-hs\">"
            cssSpec.content `shouldSatisfy` (not . Txt.isInfixOf "onclick=")
            cssSpec.content `shouldSatisfy` (not . Txt.isInfixOf "<script>")
            escapeHtmlText "<&>\"'" `shouldBe` "&lt;&amp;&gt;&quot;&#39;"

            -- HTML bouten alternatives
            dotSpec.content `shouldSatisfy` Txt.isInfixOf "<ruby class=\"tt-md-ruby\">強<rp>（</rp><rt>・</rt><rp>）</rp></ruby><ruby class=\"tt-md-ruby\">調<rp>（</rp><rt>・</rt><rp>）</rp></ruby>"
            stripSpec.content `shouldSatisfy` (not . Txt.isInfixOf "<span class=\"tt-md-bouten\">")
            stripSpec.content `shouldSatisfy` Txt.isInfixOf "と 強調 と"

            -- PlainText to HTML also converts ruby/bouten and escapes safely
            let plainHtmlSpec :: ExportSpec
                plainHtmlSpec = buildConvertedExportSpec "小説.txt" (DocumentBody "｜漢字《かんじ》\n《《傍点》》 & <b>") FormatPlainText defaultExportConversionOptions
            plainHtmlSpec.fileName `shouldBe` "小説.html"
            plainHtmlSpec.content `shouldSatisfy` Txt.isInfixOf "<ruby class=\"tt-md-ruby\">漢字<rp>（</rp><rt>かんじ</rt><rp>）</rp></ruby><br>"
            plainHtmlSpec.content `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-md-bouten\">傍点</span> &amp; &lt;b&gt;"

            -- Direct renderStandaloneHtmlDocumentWithOptions sanity check
            renderStandaloneHtmlDocumentWithOptions "" HtmlBoutenCss HtmlWritingHorizontal False (parseMarkdown "{漢|かん}")
                `shouldSatisfy` Txt.isInfixOf "<title>Untitled</title>"

        it "converts external novel-site exports across presets, bouten overrides, and AST-based Markdown stripping" $ do
            let novelMd :: DocumentBody
                novelMd = DocumentBody $ Txt.unlines
                    [ "# 第一章"
                    , ""
                    , "**漢字**《かんじ》 と {東京|とうきょう} と 《《強調》》 と 漢字\\《カッコ》 と `{保護|ほご}`"
                    , ""
                    , "```"
                    , "{コード保護|こーどほご} 《《保護》》"
                    , "```"
                    ]

                narouSpec :: ExportSpec
                narouSpec = buildConvertedExportSpec "物語.md" novelMd FormatMarkdown
                    (defaultExportConversionOptions { target = ExportNarou })

                kakuyomuSpec :: ExportSpec
                kakuyomuSpec = buildConvertedExportSpec "物語.md" novelMd FormatMarkdown
                    (defaultExportConversionOptions { target = ExportKakuyomu })

                aozoraSpec :: ExportSpec
                aozoraSpec = buildConvertedExportSpec "物語.md" novelMd FormatMarkdown
                    (defaultExportConversionOptions { target = ExportAozora })

                noBoutenSpec :: ExportSpec
                noBoutenSpec = buildConvertedExportSpec "物語.md" novelMd FormatMarkdown
                    (defaultExportConversionOptions { target = ExportPlainNoBouten })

                -- Override preset (e.g., Kakuyomu target but explicitly strip bouten)
                overrideStripSpec :: ExportSpec
                overrideStripSpec = buildConvertedExportSpec "物語.md" novelMd FormatMarkdown
                    (defaultExportConversionOptions { target = ExportKakuyomu, boutenOption = ExportBoutenStrip })

                -- AST-based Markdown strip ON: removes `# ` and `**`, keeps code spans/blocks verbatim, does NOT attach `**漢字**《かんじ》`
                strippedNarouSpec :: ExportSpec
                strippedNarouSpec = buildConvertedExportSpec "物語.md" novelMd FormatMarkdown
                    (defaultExportConversionOptions { target = ExportNarou, stripMarkdown = True })

            narouSpec.fileName `shouldBe` "物語-narou.txt"
            narouSpec.content `shouldSatisfy` Txt.isInfixOf "東京《とうきょう》 と 強《・》調《・》 と 漢字｜《カッコ》 と `{保護|ほご}`"
            narouSpec.content `shouldSatisfy` Txt.isInfixOf "{コード保護|こーどほご} 《《保護》》"

            kakuyomuSpec.fileName `shouldBe` "物語-kakuyomu.txt"
            kakuyomuSpec.content `shouldSatisfy` Txt.isInfixOf "東京《とうきょう》 と 《《強調》》"

            aozoraSpec.fileName `shouldBe` "物語-aozora.txt"
            aozoraSpec.content `shouldSatisfy` Txt.isInfixOf "東京《とうきょう》 と 強調［＃「強調」に傍点］"

            noBoutenSpec.fileName `shouldBe` "物語-plain.txt"
            noBoutenSpec.content `shouldSatisfy` Txt.isInfixOf "東京《とうきょう》 と 強調 と"

            overrideStripSpec.content `shouldSatisfy` Txt.isInfixOf "東京《とうきょう》 と 強調 と"

            -- AST-based strip removes Markdown syntax while protecting code and keeping `**漢字**《かんじ》` / `漢字\《カッコ》` non-ruby
            strippedNarouSpec.content `shouldSatisfy` (not . Txt.isInfixOf "# 第一章")
            strippedNarouSpec.content `shouldSatisfy` Txt.isInfixOf "第一章\n\n漢字｜《かんじ》 と 東京《とうきょう》 と 強《・》調《・》 と 漢字｜《カッコ》"
            strippedNarouSpec.content `shouldSatisfy` Txt.isInfixOf "{保護|ほご}"
            -- M67 Phase 3: コードフェンス除去時にコードブロック内のリテラルな 《《 が小説サイトで誤解釈されないよう ｜《《 で保護する
            strippedNarouSpec.content `shouldSatisfy` Txt.isInfixOf "{コード保護|こーどほご} ｜《《保護》》"

            -- Direct renderBlocksAsNovelPlainText edge cases: open pipes, escaped angles/bouten, code boundary, incompatible base fallback
            resolveEffectiveBoutenMode ExportNarou ExportBoutenPreset `shouldBe` BoutenToRubyDots
            resolveEffectiveBoutenMode ExportPlainNoBouten ExportBoutenPreset `shouldBe` BoutenStrip
            buildConvertedExportFileName "sample.md" FormatMarkdown ExportOriginal `shouldBe` "sample.md"
            renderBlocksAsNovelPlainText RubyAozoraAuto BoutenStrip (parseMarkdown "**昨日**｜今日《きょう》")
                `shouldBe` "昨日｜今日《きょう》\n"
            renderBlocksAsNovelPlainText RubyAozoraAuto BoutenKeepKakuyomu (parseMarkdown "｜あ{漢|かん}")
                `shouldBe` "｜あ｜漢《かん》\n"
            renderBlocksAsNovelPlainText RubyAozoraAuto BoutenToRubyDots (parseMarkdown "｜あ《《強調》》")
                `shouldBe` "｜あ｜強《・》調《・》\n"
            renderBlocksAsNovelPlainText RubyAozoraAuto BoutenKeepKakuyomu (parseMarkdown "｜《《非傍点》》 と `漢字`《かんじ》 と {a｜b|r}")
                `shouldBe` "｜《《非傍点》》 と 漢字｜《かんじ》 と a｜b（r）\n"

        it "drives the export conversion modal through MVU actions and triggers converted file downloads" $ do
            (env, _reqRef, _cmdRef, _draftsRef, _delRef, exportsRef) <-
                mkFullMockClientEnv (const (pure (Left "unused"))) (pure (Right [])) (pure FilePickCancelled)
            doc <- mkSampleDocument "doc-export-modal" "小説原稿"
            authBase <- mkAuthenticatedState
            let activeState :: ClientState
                activeState = withEditorDocAndDraft doc (withDraftBody (DocumentBody "{漢字|かんじ}と《《強調》》") (draftFromDocument doc)) authBase

            (sOpen, _) <- runUpdateStep env (ExportModalAct OpenExportModal) activeState
            isExportModalOpen sOpen `shouldBe` True
            let modalHtml :: Text
                modalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sOpen (viewClient jaMessages sOpen)))
            modalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.exportModalTitle
            modalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.exportHtmlBoutenLabel

            (sNarou, _) <- runActionQueue env
                [ ExportModalAct (SetExportTarget ExportNarou)
                , ExportModalAct (SetExportBoutenOption ExportBoutenStrip)
                , ExportModalAct ToggleExportStripMarkdown
                ]
                sOpen
            let narouModalHtml :: Text
                narouModalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sNarou (viewClient jaMessages sNarou)))
            narouModalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.exportBoutenLabel
            narouModalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.exportStripMarkdownLabel

            (sDone, _) <- runActionQueue env [ExportModalAct ExecuteConvertedExport] sNarou
            isExportModalOpen sDone `shouldBe` False
            exports <- readIORef exportsRef
            exports `shouldBe`
                [ ExportSpec
                    { fileName = "小説原稿-narou.txt"
                    , mimeType = "text/plain;charset=utf-8"
                    , content  = "漢字《かんじ》と強調\n"
                    }
                ]
            statusNoticeMessage sDone `shouldBe` Just (jaMessages.noticeExportedPrefix <> "小説原稿-narou.txt")

            -- CloseExportModal and document navigation lifecycle reset exportModalOpen cleanly
            (sReopen, _) <- runUpdateStep env (ExportModalAct OpenExportModal) sDone
            isExportModalOpen sReopen `shouldBe` True
            (sClosed, _) <- runUpdateStep env (ExportModalAct CloseExportModal) sReopen
            isExportModalOpen sClosed `shouldBe` False
            (sReopen2, _) <- runUpdateStep env (ExportModalAct OpenExportModal) sClosed
            (sReturned, _) <- runActionQueue env [DocumentsAct ReturnToList, DocumentsAct ConfirmDiscardNavigation] sReopen2
            isExportModalOpen sReturned `shouldBe` False


    describe "M30 Phase 1: Shortcut catalog, platform detection, and EditorBridge smart-edit protocol" $ do
        it "covers every ShortcutId exactly once in shortcutCatalog with platform-specific bindings" $ do
            let allIds :: [ShortcutId]
                allIds = [minBound .. maxBound]

                stdSections :: [ShortcutSection]
                stdSections = shortcutCatalog jaMessages PlatformStandard

                macSections :: [ShortcutSection]
                macSections = shortcutCatalog jaMessages PlatformMac

                stdEntries :: [ShortcutEntry]
                stdEntries = concatMap (.entries) stdSections

                macEntries :: [ShortcutEntry]
                macEntries = concatMap (.entries) macSections

            map (.category) stdSections
                `shouldBe` [ShortcutCatGeneral, ShortcutCatInline, ShortcutCatBlock, ShortcutCatRuby, ShortcutCatViewTools, ShortcutCatMacro]
            Set.fromList (map (.shortcutId) stdEntries) `shouldBe` Set.fromList allIds
            length stdEntries `shouldBe` length allIds
            Set.fromList (map (.shortcutId) macEntries) `shouldBe` Set.fromList allIds
            all (\ e -> (not (hasDefaultShortcut PlatformStandard e.shortcutId) || not (null e.keys)) && not (any Txt.null e.keys)) stdEntries `shouldBe` True
            all (\ e -> (not (hasDefaultShortcut PlatformMac e.shortcutId) || not (null e.keys)) && not (any Txt.null e.keys)) macEntries `shouldBe` True

            -- Verify Google Docs alignment and Mod+K -> Link / Mod+Shift+P -> Command Palette migration
            shortcutPrimaryKey PlatformStandard ScLink `shouldBe` "Ctrl+K"
            shortcutPrimaryKey PlatformMac ScLink `shouldBe` "⌘K"
            shortcutPrimaryKey PlatformStandard ScCommandPalette `shouldBe` "Ctrl+Shift+P"
            shortcutPrimaryKey PlatformMac ScCommandPalette `shouldBe` "⌘⇧P"
            shortcutPrimaryKey PlatformStandard ScShortcutsHelp `shouldBe` "Ctrl+/"
            shortcutPrimaryKey PlatformMac ScShortcutsHelp `shouldBe` "⌘/"
            shortcutKeyBindings PlatformStandard ScRedo `shouldBe` ["Ctrl+Y", "Ctrl+Shift+Z"]
            shortcutKeyBindings PlatformMac ScRedo `shouldBe` ["⌘⇧Z", "⌘Y"]
            shortcutKeyBindings PlatformStandard ScStrikethrough `shouldBe` ["Alt+Shift+5", "Ctrl+Shift+X"]
            shortcutKeyBindings PlatformMac ScStrikethrough `shouldBe` ["⌘⇧X"]
            shortcutKeyBindings PlatformMac ScReplace `shouldBe` ["⌘⌥F", "⌘⇧H"]
            shortcutPlatformFromBool True `shouldBe` PlatformMac
            shortcutPlatformFromBool False `shouldBe` PlatformStandard

        it "formats button title hints and editor placeholder according to platform" $ do
            formatTitleWithShortcut PlatformStandard "太字" ScBold `shouldBe` "太字 (Ctrl+B)"
            formatTitleWithShortcut PlatformMac "太字" ScBold `shouldBe` "太字 (⌘B)"
            let stdPh :: Text
                stdPh = formatEditorPlaceholder jaMessages PlatformStandard
                macPh :: Text
                macPh = formatEditorPlaceholder jaMessages PlatformMac
            Txt.isInfixOf "Ctrl+S" stdPh `shouldBe` True
            Txt.isInfixOf "Ctrl+/" stdPh `shouldBe` True
            Txt.isInfixOf "⌘S" macPh `shouldBe` True
            Txt.isInfixOf "⌘/" macPh `shouldBe` True

        it "encodes smart Markdown EditorCommands and decodes new shortcut EditorEvents" $ do
            encodeEditorCommandJson (CmdToggleInlineFormat InlineFmtBold)
                `shouldSatisfy` (\ s -> Txt.isInfixOf "\"toggleInlineFormat\"" s && Txt.isInfixOf "\"bold\"" s)
            encodeEditorCommandJson (CmdToggleInlineFormat InlineFmtItalic)
                `shouldSatisfy` (\ s -> Txt.isInfixOf "\"toggleInlineFormat\"" s && Txt.isInfixOf "\"italic\"" s)
            encodeEditorCommandJson (CmdToggleInlineFormat InlineFmtStrikethrough)
                `shouldSatisfy` (\ s -> Txt.isInfixOf "\"toggleInlineFormat\"" s && Txt.isInfixOf "\"strikethrough\"" s)
            encodeEditorCommandJson (CmdToggleInlineFormat InlineFmtCode)
                `shouldSatisfy` (\ s -> Txt.isInfixOf "\"toggleInlineFormat\"" s && Txt.isInfixOf "\"code\"" s)
            encodeEditorCommandJson (CmdToggleInlineFormat InlineFmtBouten)
                `shouldSatisfy` (\ s -> Txt.isInfixOf "\"toggleInlineFormat\"" s && Txt.isInfixOf "\"bouten\"" s)
            mapM_
                (\ (lvl, n) ->
                    encodeEditorCommandJson (CmdSetHeadingLevel lvl)
                        `shouldSatisfy` (\ s -> Txt.isInfixOf "\"setHeadingLevel\"" s && Txt.isInfixOf ("\"level\":" <> Txt.pack (show n)) s)
                )
                [ (HeadingNone, 0 :: Int)
                , (Heading1,    1)
                , (Heading2,    2)
                , (Heading3,    3)
                , (Heading4,    4)
                , (Heading5,    5)
                , (Heading6,    6)
                ]
            encodeEditorCommandJson (CmdToggleListFormat ListBullet)
                `shouldSatisfy` (\ s -> Txt.isInfixOf "\"toggleListFormat\"" s && Txt.isInfixOf "\"bullet\"" s)
            encodeEditorCommandJson (CmdToggleListFormat ListOrdered)
                `shouldSatisfy` (\ s -> Txt.isInfixOf "\"toggleListFormat\"" s && Txt.isInfixOf "\"ordered\"" s)
            encodeEditorCommandJson (CmdToggleListFormat ListChecklist)
                `shouldSatisfy` (\ s -> Txt.isInfixOf "\"toggleListFormat\"" s && Txt.isInfixOf "\"checklist\"" s)
            encodeEditorCommandJson CmdToggleBlockquote
                `shouldSatisfy` Txt.isInfixOf "\"toggleBlockquote\""
            encodeEditorCommandJson CmdInsertLink
                `shouldSatisfy` Txt.isInfixOf "\"insertLink\""

            decodeEditorEventJson "{\"type\":\"builtinShortcut\",\"shortcutId\":\"toggle_preview\"}" `shouldBe` Right (EvtBuiltinShortcut ScTogglePreview)
            decodeEditorEventJson "{\"type\":\"builtinShortcut\",\"shortcutId\":\"shortcuts_help\"}" `shouldBe` Right (EvtBuiltinShortcut ScShortcutsHelp)

        it "detects macOS platform via OfflineStore on Initialize" $ do
            (baseEnv, _, _) <- mkMockClientEnv (\ _ -> pure (Left "offline"))
            let macEnv :: ClientEnv
                macEnv = baseEnv
                    { offlineStore = noopOfflineStore
                        { isMacPlatform = pure True
                        }
                    }
            (stAfterInit, emitted) <- runUpdateStep macEnv (LifecycleAct Initialize) (initialClientState bundledExtensions)
            (stMac, _) <- runActionQueue macEnv emitted stAfterInit
            stMac.device.shortcutPlatform `shouldBe` PlatformMac
            (stDirectMac, _) <- runUpdateStep macEnv (LifecycleAct (PlatformDetected PlatformMac)) stAfterInit
            stDirectMac.device.shortcutPlatform `shouldBe` PlatformMac


    describe "M30 Phase 2: Shortcut transitions, helper-bar commands, help modal, and OS-aware tooltips" $ do
        it "cycles Edit/Split/Preview cleanly on EvtTogglePreview across wide/narrow viewports and guards plain-text/panels" $ do
            -- Pure transition table
            nextEditorViewModeForToggle False FormatMarkdown ModeEdit `shouldBe` ModeSplit
            nextEditorViewModeForToggle False FormatMarkdown ModeSplit `shouldBe` ModePreview
            nextEditorViewModeForToggle False FormatMarkdown ModePreview `shouldBe` ModeEdit
            nextEditorViewModeForToggle True FormatMarkdown ModeEdit `shouldBe` ModePreview
            nextEditorViewModeForToggle True FormatMarkdown ModePreview `shouldBe` ModeEdit
            nextEditorViewModeForToggle False FormatPlainText ModeEdit `shouldBe` ModeSplit
            nextEditorViewModeForToggle False FormatPlainText ModeSplit `shouldBe` ModePreview
            nextEditorViewModeForToggle False FormatPlainText ModePreview `shouldBe` ModeEdit
            nextEditorViewModeForToggle True FormatPlainText ModeEdit `shouldBe` ModePreview

            (env, _, cmdRef) <- mkMockClientEnv (\ _ -> pure (Left "offline"))
            authSt <- mkAuthenticatedState
            docMd  <- mkSampleDocument "doc-m30-preview" "Preview Doc"
            let baseSt :: ClientState
                baseSt = withWs (\ ws -> ws
                    { editor = ws.editor
                        { editorViewMode = ModeEdit
                        , searchPanel    = mkTestSearchPanel "test" 1 1 Nothing
                        }
                    }) (withEditorDoc docMd authSt)
            -- Wide viewport: Edit -> Split -> Preview (keeps search open for preview search) -> Edit
            (s1, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBuiltinShortcut ScTogglePreview))) baseSt
            ws1 <- expectWorkspace s1
            ws1.editor.editorViewMode `shouldBe` ModeSplit
            ws1.editor.searchPanel.isOpen `shouldBe` True
            (s2, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBuiltinShortcut ScTogglePreview))) s1
            ws2 <- expectWorkspace s2
            ws2.editor.editorViewMode `shouldBe` ModePreview
            ws2.editor.searchPanel.isOpen `shouldBe` True
            ws2.editor.searchPanel.showReplace `shouldBe` False
            cmdsAfterPreview <- readIORef cmdRef
            cmdsAfterPreview `shouldSatisfy` elem CmdClearSearch
            (s3, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBuiltinShortcut ScTogglePreview))) s2
            ws3 <- expectWorkspace s3
            ws3.editor.editorViewMode `shouldBe` ModeEdit
            ws3.editor.searchPanel.isOpen `shouldBe` True
            -- Returning from ModePreview -> ModeEdit on desktop sends CmdFocus for keyboard continuity
            cmdsAfterReturn <- readIORef cmdRef
            cmdsAfterReturn `shouldSatisfy` elem CmdFocus

            -- Narrow viewport: Edit <-> Preview directly without CmdFocus (no unwanted soft keyboard)
            writeIORef cmdRef []
            (sn1, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBuiltinShortcut ScTogglePreview))) (withDev (\ d -> d { isNarrowViewport = True }) (withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneEditor } }) baseSt))
            wsField (.editor.editorViewMode) sn1 `shouldBe` Just ModePreview
            (sn2, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBuiltinShortcut ScTogglePreview))) sn1
            wsField (.editor.editorViewMode) sn2 `shouldBe` Just ModeEdit
            narrowCmds <- readIORef cmdRef
            narrowCmds `shouldNotSatisfy` elem CmdFocus

            -- Narrow PaneList (hidden editor shell) keeps ScTogglePreview guarded,
            -- while M50 allows ScCommandPalette on any authenticated screen including mobile PaneList
            (sListPrev, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBuiltinShortcut ScTogglePreview))) (withDev (\ d -> d { isNarrowViewport = True }) (withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneList } }) baseSt))
            wsField (.editor.editorViewMode) sListPrev `shouldBe` Just ModeEdit
            (sListPal, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBuiltinShortcut ScCommandPalette))) (withDev (\ d -> d { isNarrowViewport = True }) (withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneList } }) baseSt))
            isCommandPaletteOpen sListPal `shouldBe` True
            wsField (.tools.quickPalette.paletteMode) sListPal `shouldBe` Just PaletteModeCommands

            -- Trashed (read-only) Markdown document can still toggle preview (and does not CmdFocus on return)
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleUtcTime) docMd
            (sr1, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBuiltinShortcut ScTogglePreview))) (mapActiveEditor (\ ed -> ed { selectedDoc = trashedDoc }) baseSt)
            wsField (.editor.editorViewMode) sr1 `shouldBe` Just ModeSplit

            -- Plain text cycles preview too (M67 Phase 1), while history panel and extensions panel ignore ScTogglePreview
            let plainSt :: ClientState
                plainSt = setActiveDraft (withDraftFormat FormatPlainText (activeDraftOrEmpty baseSt)) baseSt
            (sp1, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBuiltinShortcut ScTogglePreview))) plainSt
            wsField (.editor.editorViewMode) sp1 `shouldBe` Just ModeSplit
            (sp2, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBuiltinShortcut ScTogglePreview))) sp1
            wsField (.editor.editorViewMode) sp2 `shouldBe` Just ModePreview
            (sh1, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBuiltinShortcut ScTogglePreview))) (withWs (\ ws -> ws { tools = ws.tools { revisionHistory = setRevisionHistoryOpen True ws.tools.revisionHistory } }) baseSt)
            wsField (.editor.editorViewMode) sh1 `shouldBe` Just ModeEdit
            (se1, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBuiltinShortcut ScTogglePreview))) (withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalSettings SettingsTabExtensions) } }) baseSt)
            wsField (.editor.editorViewMode) se1 `shouldBe` Just ModeEdit

            -- Pending debounced editor body is flushed before ScTogglePreview updates preview cache
            let pendingBody :: PendingEditorBody
                pendingBody = PendingEditorBody
                    { body        = "# Flushed Heading"
                    , stats       = computeTextStats "# Flushed Heading"
                    , docId       = Just (toText docMd.id)
                    , syncVersion = Just baseSt.device.editorSyncVersion
                    }
                flushEnv :: ClientEnv
                flushEnv = env { consumePendingBody = pure (Just pendingBody) }
            (sFlushed, _) <- runActionQueue flushEnv
                [ EditorAct (EditorEventReceived (EvtBuiltinShortcut ScTogglePreview)) ]
                (mapActiveEditor (\ ed -> ed { hasPendingEditorBody = True }) (withWs (\ ws -> ws { editor = ws.editor { editorViewMode = ModeSplit } }) baseSt))
            wsFlushed <- expectWorkspace sFlushed
            wsFlushed.editor.editorViewMode `shouldBe` ModePreview
            toText (activeDraftOrEmpty sFlushed).body `shouldBe` "# Flushed Heading"
            wsFlushed.editor.previewCache.cachedPreviewSource `shouldBe` "# Flushed Heading"

        it "dispatches smart Markdown helper commands only when editable Markdown is active" $ do
            (env, _, cmdRef) <- mkMockClientEnv (\ _ -> pure (Left "offline"))
            authSt <- mkAuthenticatedState
            docMd  <- mkSampleDocument "doc-m30-helper" "Helper Doc"
            let mdSt :: ClientState
                mdSt = withWs (\ ws -> ws
                    { editor = ws.editor { editorViewMode = ModeEdit }
                    }) (withEditorDoc docMd authSt)
            _ <- runActionQueue env
                [ EditorAct (ToggleInlineFormat InlineFmtBold)
                , EditorAct (SetHeadingLevel Heading2)
                , EditorAct (ToggleListFormat ListChecklist)
                , EditorAct ToggleBlockquote
                , EditorAct InsertLinkSnippet
                ]
                mdSt
            cmds <- readIORef cmdRef
            cmds `shouldBe`
                [ CmdToggleInlineFormat InlineFmtBold
                , CmdSetHeadingLevel Heading2
                , CmdToggleListFormat ListChecklist
                , CmdToggleBlockquote
                , CmdInsertLink
                ]

            -- Guarded in plain text (Markdown-only formats), ModePreview, and trashed read-only documents
            writeIORef cmdRef []
            _ <- runUpdateStep env (EditorAct (ToggleInlineFormat InlineFmtBold)) (setActiveDraft (withDraftFormat FormatPlainText (activeDraftOrEmpty mdSt)) mdSt)
            _ <- runUpdateStep env (EditorAct (SetHeadingLevel Heading1)) (withWs (\ ws -> ws { editor = ws.editor { editorViewMode = ModePreview } }) mdSt)
            _ <- runUpdateStep env (EditorAct InsertLinkSnippet) (mapActiveEditor (\ ed -> ed { selectedDoc = withDocDeletedAt (Just sampleUtcTime) docMd }) mdSt)
            guardedCmds <- readIORef cmdRef
            guardedCmds `shouldBe` []

            -- M45: Ruby and bouten helpers work in PlainText while still guarded in read-only trashed docs
            writeIORef cmdRef []
            let plainEditSt :: ClientState
                plainEditSt = setActiveDraft (withDraftFormat FormatPlainText (activeDraftOrEmpty mdSt)) (withWs (\ ws -> ws { ui = ws.ui { activeMenu = Just MenuEditorToolbar } }) mdSt)
            (plainAfter, _) <- runActionQueue env
                [ EditorAct (ApplyRubySnippet "｜" "《" "》")
                , EditorAct (ToggleInlineFormat InlineFmtBouten)
                ]
                plainEditSt
            isMenuOpen MenuEditorToolbar plainAfter `shouldBe` False
            plainCmds <- readIORef cmdRef
            plainCmds `shouldBe`
                [ CmdInsertRubySnippet "｜" "《" "》"
                , CmdToggleInlineFormat InlineFmtBouten
                ]
            let plainViewHtml :: Text
                plainViewHtml =
                    TxtEnc.decodeUtf8Lenient
                        (LazyBS.toStrict (toHtmlWith () () plainEditSt (viewClient jaMessages plainEditSt)))
            plainViewHtml `shouldSatisfy` Txt.isInfixOf ">ルビ</button>"
            plainViewHtml `shouldSatisfy` Txt.isInfixOf ">傍点</button>"
            writeIORef cmdRef []
            _ <- runActionQueue env
                [ EditorAct (ApplyRubySnippet "｜" "《" "》")
                , EditorAct (ToggleInlineFormat InlineFmtBouten)
                ]
                (mapActiveEditor (\ ed -> ed { selectedDoc = withDocDeletedAt (Just sampleUtcTime) docMd }) plainEditSt)
            readOnlyPlainCmds <- readIORef cmdRef
            readOnlyPlainCmds `shouldBe` []

        it "toggles shortcuts help modal when authenticated (even with no document selected) and coordinates with other modals" $ do
            (env, _, _) <- mkMockClientEnv (\ _ -> pure (Left "offline"))
            -- Unauthenticated ignores shortcut help toggle
            let unauthSt :: ClientState
                unauthSt = initialClientState bundledExtensions
            (su, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBuiltinShortcut ScShortcutsHelp))) unauthSt
            settingsModalTabMaybe su `shouldBe` Nothing

            -- Authenticated with no document selected can open and close via Mod+/ and CloseShortcutsModal
            authSt <- mkAuthenticatedState
            (sOpen, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBuiltinShortcut ScShortcutsHelp))) authSt
            settingsModalTabMaybe sOpen `shouldBe` Just SettingsTabShortcuts
            (sClosed, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBuiltinShortcut ScShortcutsHelp))) sOpen
            settingsModalTabMaybe sClosed `shouldBe` Nothing
            (sBtnOpen, _) <- runUpdateStep env (DisplayAct ToggleShortcutsModal) sClosed
            settingsModalTabMaybe sBtnOpen `shouldBe` Just SettingsTabShortcuts
            (sBtnClosed, _) <- runUpdateStep env (DisplayAct CloseShortcutsModal) sBtnOpen
            settingsModalTabMaybe sBtnClosed `shouldBe` Nothing

            -- Opening shortcuts modal closes command palette & export modal and suppresses editor auto-focus
            docMd <- mkSampleDocument "doc-m30-modal" "Modal Doc"
            let docSt :: ClientState
                docSt = withWs (\ ws -> ws
                    { ui = ws.ui { activeModal = Just ModalCommandPalette }
                    }) (withEditorDoc docMd authSt)
            (sExcl, _) <- runUpdateStep env (DisplayAct ToggleShortcutsModal) docSt
            settingsModalTabMaybe sExcl `shouldBe` Just SettingsTabShortcuts
            isCommandPaletteOpen sExcl `shouldBe` False
            isExportModalOpen sExcl `shouldBe` False
            shouldAutoFocusEditorOnOpen sExcl `shouldBe` False

            -- Reverse exclusion: opening command palette, export modal, or navigating via BrowserPopState closes shortcuts modal
            (sPal, _) <- runUpdateStep env (PaletteAct ToggleCommandPalette) sExcl
            isCommandPaletteOpen sPal `shouldBe` True
            settingsModalTabMaybe sPal `shouldBe` Nothing
            (sEvtPal, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBuiltinShortcut ScCommandPalette))) sExcl
            isCommandPaletteOpen sEvtPal `shouldBe` True
            settingsModalTabMaybe sEvtPal `shouldBe` Nothing
            (sExp, _) <- runUpdateStep env (ExportModalAct OpenExportModal) sExcl
            isExportModalOpen sExp `shouldBe` True
            settingsModalTabMaybe sExp `shouldBe` Nothing
            (sPopClean, _) <- runUpdateStep env (LifecycleAct (BrowserPopState "/")) sExcl
            settingsModalTabMaybe sPopClean `shouldBe` Nothing
            let dirtyHelpSt :: ClientState
                dirtyHelpSt = mapActiveEditor (\ ed -> ed { bodyDirty = True }) sExcl
            (sPopDirty, _) <- runUpdateStep env (LifecycleAct (BrowserPopState "/")) dirtyHelpSt
            settingsModalTabMaybe sPopDirty `shouldBe` Nothing
            isJust (pendingNavigationMaybe sPopDirty) `shouldBe` True

            -- Blocking modals (e.g. confirm empty trash) suppress opening shortcuts help
            let blockingSt :: ClientState
                blockingSt = withWs (\ ws -> ws { ui = ws.ui { activeConfirm = Just DlgEmptyTrash } }) docSt
            (sBlocked, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBuiltinShortcut ScShortcutsHelp))) blockingSt
            settingsModalTabMaybe sBlocked `shouldBe` Nothing

            -- Logout / unauthenticated reset clears settingsModalTab
            let sLoggedOut :: ClientState
                sLoggedOut = resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing sExcl
            settingsModalTabMaybe sLoggedOut `shouldBe` Nothing

        it "renders OS-aware button titles without altering aria-label, OS-aware placeholder, and shortcuts help modal" $ do
            authSt <- mkAuthenticatedState
            docMd  <- mkSampleDocument "doc-m30-view" "View Doc"
            let stdSt :: ClientState
                stdSt = withDev (\ d -> d { shortcutPlatform = PlatformStandard }) $
                    withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalSettings SettingsTabShortcuts) } }) $
                        withEditorDoc docMd authSt
                macSt :: ClientState
                macSt = withDev (\ d -> d { shortcutPlatform = PlatformMac }) stdSt

                stdHtml :: Text
                stdHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stdSt (viewClient jaMessages stdSt)))
                macHtml :: Text
                macHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () macSt (viewClient jaMessages macSt)))

            -- Button titles carry OS shortcut hints while aria-label stays unchanged for E2E/a11y parity
            Txt.isInfixOf "aria-label=\"保存\"" stdHtml `shouldBe` True
            Txt.isInfixOf "title=\"保存 (Ctrl+S)\"" stdHtml `shouldBe` True
            Txt.isInfixOf "aria-label=\"戻す\"" stdHtml `shouldBe` True
            Txt.isInfixOf "title=\"戻す (Ctrl+Z)\"" stdHtml `shouldBe` True
            Txt.isInfixOf "title=\"太字 (Ctrl+B)\"" stdHtml `shouldBe` True
            Txt.isInfixOf "title=\"リンク (Ctrl+K)\"" stdHtml `shouldBe` True
            Txt.isInfixOf "title=\"検索・コマンド (Ctrl+Alt+K)\"" stdHtml `shouldBe` True

            Txt.isInfixOf "title=\"保存 (⌘S)\"" macHtml `shouldBe` True
            Txt.isInfixOf "title=\"太字 (⌘B)\"" macHtml `shouldBe` True
            Txt.isInfixOf "title=\"リンク (⌘K)\"" macHtml `shouldBe` True
            Txt.isInfixOf "title=\"検索・コマンド (⌘⌥K)\"" macHtml `shouldBe` True

            -- Unified Settings -> Shortcuts tab renders catalog, <kbd> elements, and data-modal-close
            Txt.isInfixOf "tt-settings-modal-shortcuts" stdHtml `shouldBe` True
            Txt.isInfixOf "<kbd class=\"tt-kbd\">Ctrl+K</kbd>" stdHtml `shouldBe` True
            Txt.isInfixOf "<kbd class=\"tt-kbd\">Ctrl+Shift+P</kbd>" stdHtml `shouldBe` True
            Txt.isInfixOf "<kbd class=\"tt-kbd\">⌘K</kbd>" macHtml `shouldBe` True
            Txt.isInfixOf "<kbd class=\"tt-kbd\">⌘⇧P</kbd>" macHtml `shouldBe` True
            Txt.isInfixOf "data-modal-close=\"true\"" stdHtml `shouldBe` True

            -- EditorSyncPayload placeholder reflects shortcutPlatform
            fmap (.placeholder) (buildEditorSyncPayloadForOpen jaMessages False stdSt)
                `shouldSatisfy` maybe False (Txt.isInfixOf "Ctrl+S")
            fmap (.placeholder) (buildEditorSyncPayloadForOpen jaMessages False macSt)
                `shouldSatisfy` maybe False (Txt.isInfixOf "⌘S")


    describe "M31 Phase 2: Custom shortcut model, validation, defensive persistence, and sync protocol" $ do
        it "roundtrips KeyChord and ShortcutTarget encodings and validates all 30 defaults on both platforms" $ do
            let allIds :: [ShortcutId]
                allIds = [minBound .. maxBound]

                checkPlatform :: ShortcutPlatform -> IO ()
                checkPlatform plat = mapM_
                    (\ scId -> do
                        let chords :: [KeyChord]
                            chords = defaultKeyChords plat scId
                        when (hasDefaultShortcut plat scId) (chords `shouldSatisfy` (not . null))
                        mapM_ (\ c -> do
                            parseKeyChord (encodeKeyChord c) `shouldBe` Just c
                            validateKeyChord plat c `shouldBe` Right ()
                            ) chords
                    )
                    allIds
            checkPlatform PlatformStandard
            checkPlatform PlatformMac

            parseKeyChord "Mod+Shift+P" `shouldBe` Just (KeyChord True False True (KeyLetter 'P'))
            parseKeyChord "Alt+Shift+5" `shouldBe` Just (KeyChord False True True (KeyDigit 5))
            parseKeyChord "F3" `shouldBe` Just (KeyChord False False False (KeyFunction 3))
            parseKeyChord "Mod+]" `shouldBe` Just (KeyChord True False False (KeySymbol SymBracketRight))
            parseKeyChord "Mod+Mod+B" `shouldBe` Nothing
            parseKeyChord "Mod+-" `shouldBe` Nothing
            parseKeyChord "Mod+=" `shouldBe` Nothing
            parseKeyChord "Tab" `shouldBe` Nothing
            parseKeyChord "F03" `shouldBe` Nothing
            parseKeyChord "F13" `shouldBe` Nothing

            let extTarget :: ShortcutTarget
                extTarget = TargetExtension (ExtensionId "ruby-tools") (CommandId "normalize-ruby")
            parseShortcutTarget (encodeShortcutTarget (TargetBuiltin ScBold)) `shouldBe` Just (TargetBuiltin ScBold)
            parseShortcutTarget (encodeShortcutTarget extTarget) `shouldBe` Just extTarget
            parseShortcutTarget "ext:bad/a/b" `shouldBe` Nothing
            parseShortcutTarget "builtin:unknown" `shouldBe` Nothing

            formatKeyChordDisplay PlatformStandard (KeyChord True False True (KeyLetter 'P')) `shouldBe` "Ctrl+Shift+P"
            formatKeyChordDisplay PlatformMac (KeyChord True False True (KeyLetter 'P')) `shouldBe` "⌘⇧P"
            formatKeyChordCodeMirror PlatformStandard (KeyChord True False True (KeyLetter 'P')) `shouldBe` "Mod-Shift-p"
            formatKeyChordCodeMirror PlatformMac (KeyChord True True False (KeyDigit 1)) `shouldBe` "Mod-Alt-1"

        it "enforces platform-specific forbidden keys, bracket modifier rules, and Tab fixed retention" $ do
            -- Unmodified / Shift-only / Alt-only letters are forbidden
            validateKeyChord PlatformStandard (KeyChord False False False (KeyLetter 'A')) `shouldBe` Left ErrMissingModifier
            validateKeyChord PlatformStandard (KeyChord False False True (KeyLetter 'A')) `shouldBe` Left ErrMissingModifier
            validateKeyChord PlatformStandard (KeyChord False True False (KeyLetter 'A')) `shouldBe` Left ErrAltOnlyNotAllowed

            -- Alt+Shift allowed on Standard, forbidden on macOS
            validateKeyChord PlatformStandard (KeyChord False True True (KeyDigit 5)) `shouldBe` Right ()
            validateKeyChord PlatformMac (KeyChord False True True (KeyDigit 5)) `shouldBe` Left ErrAltShiftMacNotAllowed

            -- Brackets only allow Mod+[ / Mod+] without Shift or Alt
            validateKeyChord PlatformStandard (KeyChord True False False (KeySymbol SymBracketLeft)) `shouldBe` Right ()
            validateKeyChord PlatformStandard (KeyChord True False True (KeySymbol SymBracketLeft)) `shouldBe` Left ErrBracketModifierNotAllowed
            validateKeyChord PlatformMac (KeyChord True True False (KeySymbol SymBracketRight)) `shouldBe` Left ErrBracketModifierNotAllowed

            -- Reserved browser/OS keys and macOS Cmd+H / Cmd+M
            validateKeyChord PlatformStandard (KeyChord True False False (KeyLetter 'C')) `shouldBe` Left ErrReservedBrowserKey
            validateKeyChord PlatformStandard (KeyChord True False False (KeyDigit 0)) `shouldBe` Left ErrReservedBrowserKey
            validateKeyChord PlatformStandard (KeyChord True False False (KeyLetter 'H')) `shouldBe` Right ()
            validateKeyChord PlatformMac (KeyChord True False False (KeyLetter 'H')) `shouldBe` Left ErrReservedBrowserKey
            validateKeyChord PlatformMac (KeyChord True False False (KeyLetter 'M')) `shouldBe` Left ErrReservedBrowserKey
            validateKeyChord PlatformStandard (KeyChord False False False (KeyFunction 5)) `shouldBe` Left ErrReservedBrowserKey
            validateKeyChord PlatformStandard (KeyChord False False False (KeyFunction 2)) `shouldBe` Right ()

            -- ScIndentMore / ScIndentLess always retain Tab / Shift+Tab even when Mod+] / Mod+[ is disabled
            let disabledIndent :: CustomShortcutMap
                disabledIndent = Map.fromList
                    [ (TargetBuiltin ScIndentMore, OverrideDisabled)
                    , (TargetBuiltin ScIndentLess, OverrideDisabled)
                    ]
            effectiveKeyChords PlatformStandard disabledIndent (TargetBuiltin ScIndentMore) `shouldBe` []
            effectiveShortcutDisplayKeys PlatformStandard disabledIndent ScIndentMore `shouldBe` ["Tab"]
            effectiveShortcutDisplayKeys PlatformMac disabledIndent ScIndentLess `shouldBe` ["⇧Tab"]

        it "detects conflicts across disabled extensions, resolves overrides, and formats empty-key fallbacks" $ do
            let extKey :: (ExtensionId, CommandId)
                extKey = (ExtensionId "text-transform", CommandId "sort-lines")
                knownCmds :: Set.Set (ExtensionId, CommandId)
                knownCmds = Set.singleton extKey
                extTarget :: ShortcutTarget
                extTarget = uncurry TargetExtension extKey
                chordModShiftL :: KeyChord
                chordModShiftL = KeyChord True False True (KeyLetter 'L')
                chordModB :: KeyChord
                chordModB = KeyChord True False False (KeyLetter 'B')

                -- Assign Mod+Shift+L to extension, then detect conflict even when assigning to ScBold
                m1 :: CustomShortcutMap
                m1 = applyShortcutOverride PlatformStandard Map.empty knownCmds extTarget (OverrideChord chordModShiftL)
            findConflictingTargets PlatformStandard m1 knownCmds (TargetBuiltin ScBold) chordModShiftL
                `shouldBe` [extTarget]

            -- Overriding ScBold with Mod+Shift+L deletes extension binding cleanly (no OverrideDisabled for extensions)
            let m2 :: CustomShortcutMap
                m2 = applyShortcutOverride PlatformStandard m1 knownCmds (TargetBuiltin ScBold) (OverrideChord chordModShiftL)
            Map.lookup extTarget m2 `shouldBe` Nothing
            Map.lookup (TargetBuiltin ScBold) m2 `shouldBe` Just (OverrideChord chordModShiftL)

            -- Overriding extension with Mod+B (already default for ScBold) disables ScBold
            let m3 :: CustomShortcutMap
                m3 = applyShortcutOverride PlatformStandard Map.empty knownCmds extTarget (OverrideChord chordModB)
            Map.lookup (TargetBuiltin ScBold) m3 `shouldBe` Just OverrideDisabled
            Map.lookup extTarget m3 `shouldBe` Just (OverrideChord chordModB)

            -- Clearing extension binding removes the key rather than storing OverrideDisabled
            let m4 :: CustomShortcutMap
                m4 = applyShortcutOverride PlatformStandard m3 knownCmds extTarget OverrideDisabled
            Map.lookup extTarget m4 `shouldBe` Nothing
            resetShortcutTarget PlatformStandard m4 knownCmds (TargetBuiltin ScBold) `shouldBe` Map.empty

            -- Resetting a builtin clears any target currently occupying its default chord (M1)
            let mConflictReset :: CustomShortcutMap
                mConflictReset = Map.fromList
                    [ (TargetBuiltin ScBold, OverrideDisabled)
                    , (TargetBuiltin ScItalic, OverrideChord chordModB)
                    ]
            findResetConflicts PlatformStandard mConflictReset knownCmds (TargetBuiltin ScBold)
                `shouldBe` [TargetBuiltin ScItalic]
            let mAfterReset :: CustomShortcutMap
                mAfterReset = resetShortcutTarget PlatformStandard mConflictReset knownCmds (TargetBuiltin ScBold)
            Map.lookup (TargetBuiltin ScBold) mAfterReset `shouldBe` Nothing
            Map.lookup (TargetBuiltin ScItalic) mAfterReset `shouldBe` Just OverrideDisabled
            effectiveKeyChords PlatformStandard mAfterReset (TargetBuiltin ScBold) `shouldBe` [chordModB]
            effectiveKeyChords PlatformStandard mAfterReset (TargetBuiltin ScItalic) `shouldBe` []

            -- Empty-key fallbacks for tooltip and editor placeholder
            let allPhDisabled :: CustomShortcutMap
                allPhDisabled = Map.fromList
                    [ (TargetBuiltin ScSave,          OverrideDisabled)
                    , (TargetBuiltin ScFind,          OverrideDisabled)
                    , (TargetBuiltin ScShortcutsHelp, OverrideDisabled)
                    ]
            effectivePrimaryKey PlatformStandard allPhDisabled ScSave `shouldBe` Nothing
            formatTitleWithCustomShortcut PlatformStandard allPhDisabled "保存" ScSave `shouldBe` "保存"
            formatEditorPlaceholderWithCustom jaMessages PlatformStandard allPhDisabled
                `shouldBe` jaMessages.shortcutUi.editorPlaceholderPlain
            let onlyFindEnabled :: CustomShortcutMap
                onlyFindEnabled = Map.delete (TargetBuiltin ScFind) allPhDisabled
            formatEditorPlaceholderWithCustom jaMessages PlatformStandard onlyFindEnabled
                `shouldBe` "ここに本文を入力してください（Ctrl+F で検索）"

        it "decodes UserExtensionPrefs defensively when customShortcuts has malformed entries and syncs TabUserPrefsUpdated" $ do
            uidAlice <- mkSampleUserId "user-alice"
            let extFmt :: ExtensionId
                extFmt = ExtensionId "markdown-formatter"
                extTarget :: ShortcutTarget
                extTarget = TargetExtension extFmt (CommandId "format-markdown")
                prefs :: UserExtensionPrefs
                prefs = defaultUserExtensionPrefs
                    { enabledIds      = Set.singleton extFmt
                    , commandParams   = Map.singleton (extFmt, CommandId "insert-toc") (Map.singleton "max_depth" "3")
                    , customShortcuts = Map.fromList
                        [ (TargetBuiltin ScBold,   OverrideChord (KeyChord True False True (KeyLetter 'B')))
                        , (TargetBuiltin ScBouten, OverrideDisabled)
                        , (extTarget,              OverrideChord (KeyChord True False True (KeyLetter 'M')))
                        ]
                    }
                encoded :: Text
                encoded = "{\"ok\":true,\"prefs\":" <> encodeUserExtensionPrefsJson uidAlice prefs <> "}"
            decodeUserExtensionPrefsJson encoded `shouldBe` Right (Just prefs)

            -- Malformed customShortcuts entries must NOT drop enabledExtensions or extensionParams
            let partiallyCorrupt :: Text
                partiallyCorrupt =
                    "{\"ok\":true,\"prefs\":{\"ownerId\":\"user-alice\",\"enabledExtensions\":[\"markdown-formatter\"],"
                        <> "\"extensionParams\":{\"markdown-formatter/insert-toc\":{\"max_depth\":\"3\"}},"
                        <> "\"customShortcuts\":{\"builtin:bold\":\"Mod+Shift+B\",\"builtin:bad\":\"Mod+B\","
                        <> "\"builtin:italic\":123,\"ext:markdown-formatter/format-markdown\":null,\"builtin:save\":\"Invalid+Key\"}}}"
            case decodeUserExtensionPrefsJson partiallyCorrupt of
                Right (Just decoded) -> do
                    decoded.enabledIds `shouldBe` Set.singleton extFmt
                    decoded.commandParams `shouldBe` Map.singleton (extFmt, CommandId "insert-toc") (Map.singleton "max_depth" "3")
                    decoded.customShortcuts `shouldBe` Map.singleton (TargetBuiltin ScBold) (OverrideChord (KeyChord True False True (KeyLetter 'B')))
                other -> expectationFailure ("Expected defensive decode success, got: " <> show other)

            -- TabUserPrefsUpdated roundtrip
            let tabEv :: TabSyncEvent
                tabEv = TabUserPrefsUpdated uidAlice
            decodeTabSyncEventJson (encodeTabSyncEventJson tabEv) `shouldBe` Just tabEv

        it "encodes/decodes M31 EditorCommands/EditorEvents, sanitizes prefs on load, and runs extension shortcuts with guards" $ do
            uidAlice <- mkSampleUserId "user-alice"
            let syncPayload :: ShortcutSyncPayload
                syncPayload = ShortcutSyncPayload
                    { bindings    = [ShortcutSyncBinding "Mod+Shift+M" "ext:markdown-formatter/format-markdown" True]
                    , guardKeys   = ["Mod-Shift-m"]
                    , placeholder = "placeholder-test"
                    }
            encodeEditorCommandJson (CmdSyncShortcuts syncPayload)
                `shouldSatisfy` (\ s -> Txt.isInfixOf "\"syncShortcuts\"" s && Txt.isInfixOf "\"Mod+Shift+M\"" s)
            encodeEditorCommandJson (CmdSetShortcutRecording True)
                `shouldSatisfy` (\ s -> Txt.isInfixOf "\"setShortcutRecording\"" s && Txt.isInfixOf "true" s)
            decodeEditorEventJson "{\"type\":\"runExtensionShortcut\",\"extensionId\":\"ruby-tools\",\"commandId\":\"strip-ruby\"}"
                `shouldBe` Right (EvtRunExtensionShortcut (ExtensionId "ruby-tools") (CommandId "strip-ruby"))
            decodeEditorEventJson "{\"type\":\"shortcutKeyRecorded\",\"chord\":\"Mod+Shift+B\"}"
                `shouldBe` Right (EvtShortcutKeyRecorded "Mod+Shift+B")
            decodeEditorEventJson "{\"type\":\"shortcutRecordCancelled\"}"
                `shouldBe` Right EvtShortcutRecordCancelled
            decodeEditorEventJson "{\"type\":\"shortcutRecordUnsupported\",\"rawKey\":\"Enter\"}"
                `shouldBe` Right (EvtShortcutRecordUnsupported "Enter")

            -- buildShortcutSyncEntries omits disabled extension commands
            let extFmt :: ExtensionId
                extFmt = ExtensionId "markdown-formatter"
                extCmd :: CommandId
                extCmd = CommandId "format-markdown"
                customMap :: CustomShortcutMap
                customMap = Map.singleton (TargetExtension extFmt extCmd) (OverrideChord (KeyChord True False True (KeyLetter 'M')))
                (bsDisabled, _) = buildShortcutSyncEntries PlatformStandard customMap []
                (bsEnabled, gksEnabled) = buildShortcutSyncEntries PlatformStandard customMap [(extFmt, extCmd, True)]
            any (\ b -> b.actionTarget == "ext:markdown-formatter/format-markdown") bsDisabled `shouldBe` False
            any (\ b -> b.actionTarget == "ext:markdown-formatter/format-markdown" && b.markdownOnly) bsEnabled `shouldBe` True
            elem "Mod-Shift-m" gksEnabled `shouldBe` True

            -- App integration: sanitizeCustomShortcuts on UserExtensionPrefsLoaded, mutationSeq race guard, and EvtRunExtensionShortcut
            authBase <- mkAuthenticatedState
            doc <- mkSampleDocument "doc-m31-1" "M31 Doc"
            (baseEnv, _, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
                (pure (Right []))
                (pure FilePickCancelled)
            let stMac :: ClientState
                stMac = withDev (\ d -> d { shortcutPlatform = PlatformMac })
                    (withEditorDoc (withDocBody (DocumentBody "｜漢字《かんじ》") doc) authBase)
                loadedWithForbidden :: UserExtensionPrefs
                loadedWithForbidden = defaultUserExtensionPrefs
                    { enabledIds      = Set.singleton (ExtensionId "ruby-tools")
                    , customShortcuts = Map.fromList
                        -- Cmd+H is forbidden on macOS, unknown extension is dropped, Mod+Shift+R is valid
                        [ (TargetBuiltin ScBold, OverrideChord (KeyChord True False False (KeyLetter 'H')))
                        , (TargetExtension (ExtensionId "unknown") (CommandId "x"), OverrideChord (KeyChord True False True (KeyLetter 'J')))
                        , (TargetExtension (ExtensionId "ruby-tools") (CommandId "strip-ruby"), OverrideChord (KeyChord True False True (KeyLetter 'R')))
                        ]
                    }
            wsMac <- expectWorkspace stMac
            -- Stale mutationSeq is ignored
            (sStale, _) <- runActionQueue baseEnv
                [ PrefsSyncAct (UserExtensionPrefsLoaded (mkSessionSeq 1) (mkReqSeq (wsMac.account.prefsSync.userPrefsMutationSeq.unWrap + 99)) uidAlice (Right (Just loadedWithForbidden))) ]
                stMac
            wsField (.tools.customShortcuts) sStale `shouldBe` Just Map.empty

            -- Matching mutationSeq applies sanitized shortcuts and emits CmdSyncShortcuts
            (sLoaded, _) <- runActionQueue baseEnv
                [ PrefsSyncAct (UserExtensionPrefsLoaded (mkSessionSeq 1) wsMac.account.prefsSync.userPrefsMutationSeq uidAlice (Right (Just loadedWithForbidden))) ]
                stMac
            wsField (.tools.customShortcuts) sLoaded `shouldBe` Just (Map.singleton
                (TargetExtension (ExtensionId "ruby-tools") (CommandId "strip-ruby"))
                (OverrideChord (KeyChord True False True (KeyLetter 'R'))))
            cmdsAfterLoad <- readIORef cmdRef
            let isSyncShortcutsCmd :: EditorCommand -> Bool
                isSyncShortcutsCmd CmdSyncShortcuts{} = True
                isSyncShortcutsCmd _                  = False
            any isSyncShortcutsCmd cmdsAfterLoad `shouldBe` True
            length (buildShortcutSyncPayload jaMessages sLoaded).bindings `shouldSatisfy` (> 0)

            -- EvtRunExtensionShortcut executes enabled extension command and respects pending body flush
            let pendingEnv :: ClientEnv
                pendingEnv = baseEnv
                    { consumePendingBody = pure (Just (PendingEditorBody "｜猫《ねこ》" emptyEditorStats (Just (toText doc.id)) (Just sLoaded.device.editorSyncVersion)))
                    }
                stPending :: ClientState
                stPending = mapActiveEditor (\ ed -> ed { hasPendingEditorBody = True }) sLoaded
            (sAfterExt, _) <- runActionQueue pendingEnv
                [ EditorAct (EditorEventReceived (EvtRunExtensionShortcut (ExtensionId "ruby-tools") (CommandId "strip-ruby"))) ]
                stPending
            (activeDraftOrEmpty sAfterExt).body `shouldBe` DocumentBody "猫"

            -- Disabled extension shortcut is safely ignored without error
            let stExtDisabled :: ClientState
                stExtDisabled = withWs (\ ws -> ws { tools = ws.tools { extRuntime = ws.tools.extRuntime { enabledExtensions = Set.empty } } }) sLoaded
            (sDisabledRun, _) <- runActionQueue baseEnv
                [ EditorAct (EditorEventReceived (EvtRunExtensionShortcut (ExtensionId "ruby-tools") (CommandId "strip-ruby"))) ]
                stExtDisabled
            (activeDraftOrEmpty sDisabledRun).body `shouldBe` DocumentBody "｜漢字《かんじ》"
            sDisabledRun.device.lastError `shouldBe` Nothing

            -- sanitizeCustomShortcuts guarantees uniqueness even when a rejected builtin's default chord collides (C1)
            let assertNoDuplicateChords :: ShortcutPlatform -> Set.Set (ExtensionId, CommandId) -> CustomShortcutMap -> IO ()
                assertNoDuplicateChords plat extSet cmap = do
                    let allTargets :: [ShortcutTarget]
                        allTargets =
                            [ TargetBuiltin scId | scId <- [minBound .. maxBound] ]
                                <> [ uncurry TargetExtension ek | ek <- Set.toList extSet ]
                        allChords :: [KeyChord]
                        allChords = concatMap (effectiveKeyChords plat cmap) allTargets
                    length allChords `shouldBe` Set.size (Set.fromList allChords)

                chordModI :: KeyChord
                chordModI = KeyChord True False False (KeyLetter 'I')
                chordModShiftK :: KeyChord
                chordModShiftK = KeyChord True False True (KeyLetter 'K')

                -- Counterexample A: ScBold -> Mod+I, ScItalic -> Mod+I
                dupA :: CustomShortcutMap
                dupA = sanitizeCustomShortcuts PlatformStandard Set.empty $ Map.fromList
                    [ (TargetBuiltin ScBold,   OverrideChord chordModI)
                    , (TargetBuiltin ScItalic, OverrideChord chordModI)
                    ]
            Map.lookup (TargetBuiltin ScBold) dupA `shouldBe` Just (OverrideChord chordModI)
            Map.lookup (TargetBuiltin ScItalic) dupA `shouldBe` Just OverrideDisabled
            assertNoDuplicateChords PlatformStandard Set.empty dupA

            -- Counterexample B: ScBold -> Mod+Shift+K, ScItalic -> Mod+Shift+K, ScLink -> Mod+I
            let dupB :: CustomShortcutMap
                dupB = sanitizeCustomShortcuts PlatformStandard Set.empty $ Map.fromList
                    [ (TargetBuiltin ScBold,   OverrideChord chordModShiftK)
                    , (TargetBuiltin ScItalic, OverrideChord chordModShiftK)
                    , (TargetBuiltin ScLink,   OverrideChord chordModI)
                    ]
            assertNoDuplicateChords PlatformStandard Set.empty dupB

        it "preserves customShortcuts across extension pref writes, syncs TabUserPrefsUpdated, re-sanitizes on PlatformDetected, and enforces guards" $ do
            uidAlice <- mkSampleUserId "user-alice"
            uidBob <- mkSampleUserId "user-bob"
            docMd <- mkSampleDocument "doc-m31-guard-1" "Guard MD"
            let docPlain :: Document
                docPlain = withDocumentSummary
                    (\ sm -> sm
                        { format    = FormatPlainText
                        , folder    = Nothing
                        , tags      = emptyTagSet
                        , lifecycle = DocActive False
                        , revision  = initialRevisionNumber
                        , createdAt = sampleUtcTime
                        , updatedAt = sampleUtcTime
                        })
                    (withDocBody (DocumentBody "# heading") docMd)
                docTrashed :: Document
                docTrashed = withDocDeletedAt (Just sampleUtcTime) docMd
            authBase <- mkAuthenticatedState
            savedPrefsRef <- newIORef ([] :: [(UserId, UserExtensionPrefs)])
            broadcastRef <- newIORef ([] :: [TabSyncEvent])
            reloadedPrefsRef <- newIORef (Nothing :: Maybe UserExtensionPrefs)
            (baseEnv, _, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
                (pure (Right []))
                (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { putUserExtensionPrefs = \ u p -> modifyIORef' savedPrefsRef (<> [(u, p)])
                        , loadUserExtensionPrefs = \ _ -> Right <$> readIORef reloadedPrefsRef
                        , broadcastTabEvent = \ ev -> modifyIORef' broadcastRef (<> [ev])
                        }
                    }
                extFmt :: ExtensionId
                extFmt = ExtensionId "markdown-formatter"
                extRuby :: ExtensionId
                extRuby = ExtensionId "ruby-tools"
                customInit :: CustomShortcutMap
                customInit = Map.fromList
                    [ (TargetBuiltin ScBold, OverrideChord (KeyChord True False False (KeyLetter 'H')))
                    , (TargetExtension extFmt (CommandId "format-markdown"), OverrideChord (KeyChord True False True (KeyLetter 'M')))
                    ]
                stStart :: ClientState
                stStart = withWs (\ ws -> ws
                    { ui    = ws.ui { activeModal = Just (ModalSettings SettingsTabShortcuts) }
                    , tools = setWsCustomShortcuts customInit ws.tools
                    }) authBase
            wsStart <- expectWorkspace stStart

            -- ToggleExtensionEnabled and UpdateExtensionParam preserve customShortcuts, bump mutationSeq, and broadcast TabUserPrefsUpdated
            (stAfterToggle, _) <- runActionQueue env [ExtensionAct (ToggleExtensionEnabled (ExtensionId "text-transform"))] stStart
            wsAfterToggle <- expectWorkspace stAfterToggle
            wsAfterToggle.tools.customShortcuts `shouldBe` customInit
            wsAfterToggle.account.prefsSync.userPrefsMutationSeq `shouldBe` nextReqSeq wsStart.account.prefsSync.userPrefsMutationSeq
            (stAfterParam, _) <- runActionQueue env [ExtensionAct (UpdateExtensionParam extFmt (CommandId "insert-toc") "max_depth" "2")] stAfterToggle
            wsAfterParam <- expectWorkspace stAfterParam
            wsAfterParam.tools.customShortcuts `shouldBe` customInit
            wsAfterParam.account.prefsSync.userPrefsMutationSeq `shouldBe` nextReqSeq (nextReqSeq wsStart.account.prefsSync.userPrefsMutationSeq)
            savedAll <- readIORef savedPrefsRef
            length savedAll `shouldBe` 2
            all (\ (u, p) -> u == uidAlice && p.customShortcuts == customInit) savedAll `shouldBe` True
            bcasts <- readIORef broadcastRef
            bcasts `shouldBe` [TabUserPrefsUpdated uidAlice, TabUserPrefsUpdated uidAlice]

            -- TabUserPrefsUpdated reloads prefs for matching user and ignores other users
            let updatedFromOtherTab :: UserExtensionPrefs
                updatedFromOtherTab = defaultUserExtensionPrefs
                    { enabledIds      = wsAfterParam.tools.extRuntime.enabledExtensions
                    , commandParams   = wsAfterParam.tools.extRuntime.extensionParams
                    , customShortcuts = Map.singleton (TargetBuiltin ScItalic) OverrideDisabled
                    }
            writeIORef reloadedPrefsRef (Just updatedFromOtherTab)
            (stOtherUserIgnored, _) <- runActionQueue env [OfflineSyncAct (TabEventReceived (TabUserPrefsUpdated uidBob))] stAfterParam
            wsField (.tools.customShortcuts) stOtherUserIgnored `shouldBe` Just customInit
            (stReloadedTab, _) <- runActionQueue env [OfflineSyncAct (TabEventReceived (TabUserPrefsUpdated uidAlice))] stAfterParam
            wsField (.tools.customShortcuts) stReloadedTab `shouldBe` Just (Map.singleton (TargetBuiltin ScItalic) OverrideDisabled)

            -- Late PlatformDetected PlatformMac re-sanitizes macOS-forbidden Mod+H
            (stMacSanitized, _) <- runActionQueue env [LifecycleAct (PlatformDetected PlatformMac)] stStart
            wsMacSanitized <- expectWorkspace stMacSanitized
            Map.lookup (TargetBuiltin ScBold) wsMacSanitized.tools.customShortcuts `shouldBe` Nothing
            Map.member (TargetExtension extFmt (CommandId "format-markdown")) wsMacSanitized.tools.customShortcuts `shouldBe` True

            -- Closing shortcuts modal via CloseShortcutsModal emits CmdSetShortcutRecording False
            writeIORef cmdRef []
            (stClosedModal, _) <- runActionQueue env [DisplayAct CloseShortcutsModal] stStart
            settingsModalTabMaybe stClosedModal `shouldBe` Nothing
            cmdsModalClose <- readIORef cmdRef
            elem (CmdSetShortcutRecording False) cmdsModalClose `shouldBe` True

            -- Logout resets customShortcuts and emits CmdSetShortcutRecording False + CmdSyncShortcuts
            writeIORef cmdRef []
            (stLoggedOut, _) <- runActionQueue env [AuthAct (LoggedOut stStart.device.authSessionSeq (Right ()))] stStart
            isUnauthenticatedSession stLoggedOut `shouldBe` True
            workspaceMaybe stLoggedOut `shouldBe` Nothing
            cmdsLogout <- readIORef cmdRef
            elem (CmdSetShortcutRecording False) cmdsLogout `shouldBe` True
            let isSyncCmd :: EditorCommand -> Bool
                isSyncCmd CmdSyncShortcuts{} = True
                isSyncCmd _                  = False
            any isSyncCmd cmdsLogout `shouldBe` True

            -- EvtRunExtensionShortcut respects FormatPlainText (markdownOnly) and read-only trashed document guards
            let stPlain :: ClientState
                stPlain = withWs (\ ws -> ws
                    { tools = ws.tools { extRuntime = ws.tools.extRuntime { enabledExtensions = Set.singleton extFmt } }
                    }) (withEditorDoc docPlain authBase)
            (stPlainAfter, _) <- runActionQueue env
                [ EditorAct (EditorEventReceived (EvtRunExtensionShortcut extFmt (CommandId "format-markdown"))) ]
                stPlain
            (activeDraftOrEmpty stPlainAfter).body `shouldBe` docPlain.body
            stPlainAfter.device.lastError `shouldBe` Nothing

            let stTrashed :: ClientState
                stTrashed = withWs (\ ws -> ws
                    { tools = ws.tools { extRuntime = ws.tools.extRuntime { enabledExtensions = Set.singleton extRuby } }
                    }) (withEditorDoc docTrashed authBase)
            (stTrashedAfter, _) <- runActionQueue env
                [ EditorAct (EditorEventReceived (EvtRunExtensionShortcut extRuby (CommandId "strip-ruby"))) ]
                stTrashed
            (activeDraftOrEmpty stTrashedAfter).body `shouldBe` docTrashed.body
            stTrashedAfter.device.lastError `shouldBe` Nothing


    describe "M31 Phase 3: Shortcuts modal customization UI, conflict confirmation, and dynamic view labels" $ do
        it "handles edit mode, recording, validation errors, conflict confirm/cancel, disable, reset, and modal-close cleanup" $ do
            uidAlice <- mkSampleUserId "user-alice"
            authBase <- mkAuthenticatedState
            savedPrefsRef <- newIORef ([] :: [(UserId, UserExtensionPrefs)])
            broadcastRef <- newIORef ([] :: [TabSyncEvent])
            (baseEnv, _, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
                (pure (Right []))
                (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { putUserExtensionPrefs = \ u p -> modifyIORef' savedPrefsRef (<> [(u, p)])
                        , broadcastTabEvent     = \ ev -> modifyIORef' broadcastRef (<> [ev])
                        }
                    }
                stOpen :: ClientState
                stOpen = withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalSettings SettingsTabShortcuts) } }) authBase

            -- Narrow + coarse pointer (touch smartphone) cannot enter edit mode
            let stMobileTouch :: ClientState
                stMobileTouch = withDev (\ d -> d { isNarrowViewport = True, hasCoarsePointer = True }) stOpen
            (stMobAfter, _) <- runActionQueue env [ShortcutEditorAct OpToggleEditMode] stMobileTouch
            wsField (.tools.shortcutEditor.isEditMode) stMobAfter `shouldBe` Just False

            -- PC toggles edit mode on and starts recording ScBold
            (stEdit, _) <- runActionQueue env [ShortcutEditorAct OpToggleEditMode] stOpen
            wsField (.tools.shortcutEditor.isEditMode) stEdit `shouldBe` Just True
            writeIORef cmdRef []
            (stRec, _) <- runActionQueue env [ShortcutEditorAct (OpStartRecording (TargetBuiltin ScBold))] stEdit
            wsField (.tools.shortcutEditor.recordingTarget) stRec `shouldBe` Just (Just (TargetBuiltin ScBold))
            cmdsRec <- readIORef cmdRef
            elem (CmdSetShortcutRecording True) cmdsRec `shouldBe` True

            -- Cancel recording via Escape event
            writeIORef cmdRef []
            (stCancelled, _) <- runActionQueue env [EditorAct (EditorEventReceived EvtShortcutRecordCancelled)] stRec
            wsField (.tools.shortcutEditor.recordingTarget) stCancelled `shouldBe` Just Nothing
            cmdsCancel <- readIORef cmdRef
            elem (CmdSetShortcutRecording False) cmdsCancel `shouldBe` True

            -- Unsupported key shows error and ends recording
            (stRec2, _) <- runActionQueue env [ShortcutEditorAct (OpStartRecording (TargetBuiltin ScBold))] stCancelled
            (stUnsup, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtShortcutRecordUnsupported "Enter"))] stRec2
            wsUnsup <- expectWorkspace stUnsup
            wsUnsup.tools.shortcutEditor.recordingTarget `shouldBe` Nothing
            wsUnsup.tools.shortcutEditor.validationError `shouldBe` Just (jaMessages.shortcutUi.errShortcutUnsupportedKey <> "Enter")

            -- Forbidden key (Mod+C) shows reserved key error
            (stRec3, _) <- runActionQueue env [ShortcutEditorAct (OpStartRecording (TargetBuiltin ScBold))] stUnsup
            (stForbid, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtShortcutKeyRecorded "Mod+C"))] stRec3
            wsForbid <- expectWorkspace stForbid
            wsForbid.tools.shortcutEditor.validationError `shouldBe` Just jaMessages.shortcutUi.errShortcutReservedKey
            wsForbid.tools.customShortcuts `shouldBe` Map.empty

            -- Non-conflicting key (Mod+Shift+B) applies immediately, persists, broadcasts, and syncs editor
            writeIORef savedPrefsRef []
            writeIORef broadcastRef []
            writeIORef cmdRef []
            (stRec4, _) <- runActionQueue env [ShortcutEditorAct (OpStartRecording (TargetBuiltin ScBold))] stForbid
            (stApplied, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtShortcutKeyRecorded "Mod+Shift+B"))] stRec4
            wsApplied <- expectWorkspace stApplied
            Map.lookup (TargetBuiltin ScBold) wsApplied.tools.customShortcuts
                `shouldBe` Just (OverrideChord (KeyChord True False True (KeyLetter 'B')))
            saved1 <- readIORef savedPrefsRef
            length saved1 `shouldBe` 1
            bcast1 <- readIORef broadcastRef
            bcast1 `shouldBe` [TabUserPrefsUpdated uidAlice]
            cmdsApplied <- readIORef cmdRef
            let isSyncCmd :: EditorCommand -> Bool
                isSyncCmd CmdSyncShortcuts{} = True
                isSyncCmd _                  = False
            any isSyncCmd cmdsApplied `shouldBe` True

            -- Conflicting key (Mod+I, owned by ScItalic) enters pendingConflict without mutating customShortcuts
            (stRec5, _) <- runActionQueue env [ShortcutEditorAct (OpStartRecording (TargetBuiltin ScBold))] stApplied
            (stConflict, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtShortcutKeyRecorded "Mod+I"))] stRec5
            wsConflict <- expectWorkspace stConflict
            fmap (.conflictingTargets) wsConflict.tools.shortcutEditor.pendingConflict `shouldBe` Just [TargetBuiltin ScItalic]
            Map.lookup (TargetBuiltin ScItalic) wsConflict.tools.customShortcuts `shouldBe` Nothing

            -- Cancel conflict clears banner without applying
            (stCancelConf, _) <- runActionQueue env [ShortcutEditorAct OpCancelConflict] stConflict
            wsField (.tools.shortcutEditor.pendingConflict) stCancelConf `shouldBe` Just Nothing

            -- Confirm conflict overwrites ScBold -> Mod+I and disables ScItalic
            (stConfirmed, _) <- runActionQueue env [ShortcutEditorAct OpConfirmConflict] stConflict
            wsConfirmed <- expectWorkspace stConfirmed
            wsConfirmed.tools.shortcutEditor.pendingConflict `shouldBe` Nothing
            Map.lookup (TargetBuiltin ScBold) wsConfirmed.tools.customShortcuts
                `shouldBe` Just (OverrideChord (KeyChord True False False (KeyLetter 'I')))
            Map.lookup (TargetBuiltin ScItalic) wsConfirmed.tools.customShortcuts
                `shouldBe` Just OverrideDisabled

            -- ResetShortcutTarget ScItalic detects conflict with ScBold (Mod+I) and prompts before disabling ScBold
            (stResetPrompt, _) <- runActionQueue env [ShortcutEditorAct (OpResetTarget (TargetBuiltin ScItalic))] stConfirmed
            wsResetPrompt <- expectWorkspace stResetPrompt
            wsResetPrompt.tools.shortcutEditor.pendingConflict `shouldBe` Just PendingShortcutConflict
                { conflictTarget     = TargetBuiltin ScItalic
                , conflictChord      = KeyChord True False False (KeyLetter 'I')
                , conflictingTargets = [TargetBuiltin ScBold]
                , conflictIsReset    = True
                }
            Map.lookup (TargetBuiltin ScBold) wsResetPrompt.tools.customShortcuts
                `shouldBe` Just (OverrideChord (KeyChord True False False (KeyLetter 'I')))
            let htmlResetConflict :: Text
                htmlResetConflict = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stResetPrompt (viewClient jaMessages stResetPrompt)))
            htmlResetConflict `shouldSatisfy` Txt.isInfixOf jaMessages.shortcutUi.shortcutsActionConfirmReset
            (stResetOne, _) <- runActionQueue env [ShortcutEditorAct OpConfirmConflict] stResetPrompt
            wsResetOne <- expectWorkspace stResetOne
            wsResetOne.tools.shortcutEditor.pendingConflict `shouldBe` Nothing
            Map.lookup (TargetBuiltin ScItalic) wsResetOne.tools.customShortcuts `shouldBe` Nothing
            Map.lookup (TargetBuiltin ScBold) wsResetOne.tools.customShortcuts `shouldBe` Just OverrideDisabled

            -- DisableShortcutTarget ScSave -> OpRequestResetAll prompts, OpCancelResetAll aborts, OpResetAll restores Map.empty
            (stDisabledSave, _) <- runActionQueue env [ShortcutEditorAct (OpDisableTarget (TargetBuiltin ScSave))] stResetOne
            wsDisabledSave <- expectWorkspace stDisabledSave
            Map.lookup (TargetBuiltin ScSave) wsDisabledSave.tools.customShortcuts `shouldBe` Just OverrideDisabled
            (stConfirmResetAll, _) <- runActionQueue env [ShortcutEditorAct OpRequestResetAll] stDisabledSave
            wsField (.tools.shortcutEditor.confirmingResetAll) stConfirmResetAll `shouldBe` Just True
            let htmlConfirmResetAll :: Text
                htmlConfirmResetAll = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stConfirmResetAll (viewClient jaMessages stConfirmResetAll)))
            htmlConfirmResetAll `shouldSatisfy` Txt.isInfixOf "tt-shortcuts-reset-all-confirm"
            htmlConfirmResetAll `shouldSatisfy` Txt.isInfixOf jaMessages.shortcutUi.shortcutsResetAllConfirmAction
            (stCancelResetAll, _) <- runActionQueue env [ShortcutEditorAct OpCancelResetAll] stConfirmResetAll
            wsCancelResetAll <- expectWorkspace stCancelResetAll
            wsCancelResetAll.tools.shortcutEditor.confirmingResetAll `shouldBe` False
            Map.lookup (TargetBuiltin ScSave) wsCancelResetAll.tools.customShortcuts `shouldBe` Just OverrideDisabled
            (stResetAll, _) <- runActionQueue env [ShortcutEditorAct OpResetAll] stConfirmResetAll
            wsResetAll <- expectWorkspace stResetAll
            wsResetAll.tools.shortcutEditor.confirmingResetAll `shouldBe` False
            wsResetAll.tools.customShortcuts `shouldBe` Map.empty

            -- Closing modal while recording resets shortcutEditor and sends CmdSetShortcutRecording False
            (stRecClose, _) <- runActionQueue env [ShortcutEditorAct (OpStartRecording (TargetBuiltin ScBold))] stResetAll
            writeIORef cmdRef []
            (stClosed, _) <- runActionQueue env [DisplayAct CloseShortcutsModal] stRecClose
            wsField (.tools.shortcutEditor) stClosed `shouldBe` Just emptyShortcutEditorState
            cmdsClosed <- readIORef cmdRef
            elem (CmdSetShortcutRecording False) cmdsClosed `shouldBe` True

            -- Transitioning to narrow + coarse pointer while recording resets shortcutEditor and sends CmdSetShortcutRecording False
            (stRecResize, _) <- runActionQueue env [ShortcutEditorAct (OpStartRecording (TargetBuiltin ScBold))] stResetAll
            writeIORef cmdRef []
            (stNarrowTouch, _) <- runActionQueue env [LifecycleAct (ViewportNarrowChanged True), LifecycleAct (CoarsePointerChanged True)] stRecResize
            wsField (.tools.shortcutEditor) stNarrowTouch `shouldBe` Just emptyShortcutEditorState
            cmdsResize <- readIORef cmdRef
            elem (CmdSetShortcutRecording False) cmdsResize `shouldBe` True

            -- Extension command recording, conflict with inactive extension, and DisableShortcutTarget clearing via Map.delete
            let extText :: ExtensionId
                extText = ExtensionId "text-transform"
                extTextTarget :: ShortcutTarget
                extTextTarget = TargetExtension extText (CommandId "sort-lines")
            (stRecExt, _) <- runActionQueue env [ShortcutEditorAct (OpStartRecording extTextTarget)] stResetAll
            (stBoundExt, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtShortcutKeyRecorded "Mod+Shift+L"))] stRecExt
            wsBoundExt <- expectWorkspace stBoundExt
            Map.lookup extTextTarget wsBoundExt.tools.customShortcuts
                `shouldBe` Just (OverrideChord (KeyChord True False True (KeyLetter 'L')))

            -- Assign same key to ScBold while text-transform is disabled -> conflict banner cites inactive extension
            (stRecConflictExt, _) <- runActionQueue env [ShortcutEditorAct (OpStartRecording (TargetBuiltin ScBold))] stBoundExt
            (stConfInactiveExt, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtShortcutKeyRecorded "Mod+Shift+L"))] stRecConflictExt
            wsField (fmap (.conflictingTargets) . (.tools.shortcutEditor.pendingConflict)) stConfInactiveExt `shouldBe` Just (Just [extTextTarget])
            let htmlConflict :: Text
                htmlConflict = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stConfInactiveExt (viewClient jaMessages stConfInactiveExt)))
            Txt.isInfixOf "tt-shortcuts-conflict-box" htmlConflict `shouldBe` True
            Txt.isInfixOf jaMessages.shortcutUi.shortcutsBadgeExtInactive htmlConflict `shouldBe` True

            -- Clearing extension binding via DisableShortcutTarget deletes the key cleanly (not OverrideDisabled)
            (stClearedExt, _) <- runActionQueue env [ShortcutEditorAct (OpDisableTarget extTextTarget)] stBoundExt
            wsClearedExt <- expectWorkspace stClearedExt
            Map.lookup extTextTarget wsClearedExt.tools.customShortcuts `shouldBe` Nothing

        it "renders dynamic tooltips (empty-key safe), extension shortcuts in modal/command palette, and hides edit toggle on narrow touch devices" $ do
            authBase <- mkAuthenticatedState
            doc <- mkSampleDocument "doc-m31-view" "View Test"
            let extFmt :: ExtensionId
                extFmt = ExtensionId "markdown-formatter"
                cmdFmt :: CommandId
                cmdFmt = CommandId "format-markdown"
                extTarget :: ShortcutTarget
                extTarget = TargetExtension extFmt cmdFmt
                customMap :: CustomShortcutMap
                customMap = Map.fromList
                    [ (TargetBuiltin ScSave,       OverrideDisabled)
                    , (TargetBuiltin ScIndentMore, OverrideDisabled)
                    , (TargetBuiltin ScBold,       OverrideChord (KeyChord True False True (KeyLetter 'B')))
                    , (extTarget,                  OverrideChord (KeyChord True False True (KeyLetter 'M')))
                    ]
                stBase :: ClientState
                stBase = withWs (\ ws -> ws
                    { ui    = ws.ui { activeModal = Just (ModalSettings SettingsTabShortcuts) }
                    , tools = ws.tools
                        { customShortcuts = customMap
                        , shortcutEditor  = emptyShortcutEditorState
                        { isEditMode         = True
                        , recordingTarget    = Just (TargetBuiltin ScItalic)
                        , pendingConflict    = Just (PendingShortcutConflict (TargetBuiltin ScBold) (KeyChord True False False (KeyLetter 'I')) [TargetBuiltin ScItalic] False)
                        , validationError    = Just jaMessages.shortcutUi.errShortcutReservedKey
                        , confirmingResetAll = False
                        }
                        }
                    }) (withEditorDoc doc authBase)
                renderClientHtml :: ClientState -> Text
                renderClientHtml s =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () s (viewClient jaMessages s)))

                htmlPc :: Text
                htmlPc = renderClientHtml stBase

            -- Uncustomized view mode keeps M30 clean view (no extension section or reset-all button)
            let stUncustomizedView :: ClientState
                stUncustomizedView = withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalSettings SettingsTabShortcuts) } }) authBase
                htmlUncustomized :: Text
                htmlUncustomized = renderClientHtml stUncustomizedView
            Txt.isInfixOf "tt-shortcuts-modal" htmlUncustomized `shouldBe` True
            Txt.isInfixOf "tt-shortcuts-ext-section" htmlUncustomized `shouldBe` False
            Txt.isInfixOf "tt-shortcuts-reset-all" htmlUncustomized `shouldBe` False

            -- Disabled ScSave omits empty parens in title; custom ScBold shows Ctrl+Shift+B; aria-label preserved
            Txt.isInfixOf "title=\"保存\"" htmlPc `shouldBe` True
            Txt.isInfixOf "title=\"保存 ()\"" htmlPc `shouldBe` False
            Txt.isInfixOf "title=\"太字 (Ctrl+Shift+B)\"" htmlPc `shouldBe` True
            -- Disabled ScIndentMore keeps Tab fixed badge and fixed-indent note
            Txt.isInfixOf "tt-shortcuts-badge-fixed" htmlPc `shouldBe` True
            Txt.isInfixOf jaMessages.shortcutUi.shortcutsNoteIndentFixed htmlPc `shouldBe` True
            -- Shortcuts modal shows edit toggle, reset all, recording attribute, and extension section
            Txt.isInfixOf "tt-shortcuts-edit-toggle" htmlPc `shouldBe` True
            Txt.isInfixOf "tt-shortcuts-reset-all" htmlPc `shouldBe` True
            Txt.isInfixOf "data-shortcut-recording=\"true\"" htmlPc `shouldBe` True
            Txt.isInfixOf "tt-shortcuts-ext-section" htmlPc `shouldBe` True
            Txt.isInfixOf "<kbd class=\"tt-kbd\">Ctrl+Shift+M</kbd>" htmlPc `shouldBe` True

            -- Command palette renders custom shortcut kbd badge for bound extension command
            let stPalette :: ClientState
                stPalette = withWs (\ ws -> ws
                    { ui = ws.ui { activeModal = Just ModalCommandPalette }
                    }) stBase
                htmlPalette :: Text
                htmlPalette = renderClientHtml stPalette
            Txt.isInfixOf "tt-command-palette-head" htmlPalette `shouldBe` True
            Txt.isInfixOf "<kbd class=\"tt-kbd\">Ctrl+Shift+M</kbd>" htmlPalette `shouldBe` True

            -- Narrow + coarse pointer hides customization controls AND error/conflict banners while keeping read-only catalog
            let stMobileTouch :: ClientState
                stMobileTouch = withDev (\ d -> d
                    { isNarrowViewport = True
                    , hasCoarsePointer = True
                    }) stBase
                htmlMobile :: Text
                htmlMobile = renderClientHtml stMobileTouch
            Txt.isInfixOf "tt-shortcuts-modal" htmlMobile `shouldBe` True
            Txt.isInfixOf "tt-shortcuts-edit-toggle" htmlMobile `shouldBe` False
            Txt.isInfixOf "tt-shortcuts-reset-all" htmlMobile `shouldBe` False
            Txt.isInfixOf "data-shortcut-recording=\"true\"" htmlMobile `shouldBe` False
            Txt.isInfixOf "tt-shortcuts-error-box" htmlMobile `shouldBe` False
            Txt.isInfixOf "tt-shortcuts-conflict-box" htmlMobile `shouldBe` False


    describe "M43 Phase 1: Keyboard macro model, slots, shortcuts, EditorBridge codecs, and UserExtensionPrefs persistence" $ do
        it "manages quick and named macro slots with limits, sanitization, and JSON roundtrip" $ do
            let step1 :: MacroStep
                step1 = MacroInsertText "- "
                step2 :: MacroStep
                step2 = MacroEditorCmd "cursorLineDown"
                step3 :: MacroStep
                step3 = MacroMarkdownCmd (MacroInlineFormat "bold")
                step4 :: MacroStep
                step4 = MacroSearchMove True Nothing
                step5 :: MacroStep
                step5 = MacroExtensionCmd (ExtensionId "text-transform") (CommandId "to-upper") Nothing
                recorded :: [MacroStep]
                recorded = [step1, step2, step3, step4, step5]

                -- Empty recording must not overwrite or create a slot
                sEmpty :: MacroStore
                sEmpty = upsertRecordedMacro quickSlotId "クイックスロット" [] defaultMacroStore
            sEmpty.slots `shouldBe` []

            let sQuick :: MacroStore
                sQuick = upsertRecordedMacro quickSlotId "クイックスロット" recorded defaultMacroStore
            fmap (.steps) (getActiveMacroSlot sQuick) `shouldBe` Just recorded
            sQuick.activeSlotId `shouldBe` quickSlotId

            -- Save as named slot, rename, switch active, update repeat prefs, delete
            case saveMacroAsNewSlot "  箇条書き化  " recorded sQuick of
                Left err -> expectationFailure ("Expected Right, got Left: " <> Txt.unpack err)
                Right (savedSlot, sNamed) -> do
                    savedSlot.name `shouldBe` "箇条書き化"
                    sNamed.activeSlotId `shouldBe` savedSlot.slotId
                    let sRenamed :: MacroStore
                        sRenamed = renameMacroSlot savedSlot.slotId "リスト整形" sNamed
                    fmap (.name) (findMacroSlot savedSlot.slotId sRenamed) `shouldBe` Just "リスト整形"

                    let sBackQuick :: MacroStore
                        sBackQuick = setActiveMacroSlot quickSlotId sRenamed
                        sPrefs :: MacroStore
                        sPrefs = updateLastRepeatPrefs 99999 True sBackQuick
                    sPrefs.activeSlotId `shouldBe` quickSlotId
                    sPrefs.lastRepeatCount `shouldBe` maxMacroRepeatCount
                    sPrefs.lastRepeatUntilEnd `shouldBe` True

                    -- JSON roundtrip
                    parseMacroStoreValue (Just (encodeMacroStoreValue sPrefs)) `shouldBe` sPrefs

                    -- Deleting active named slot falls back to quickSlotId
                    let sActiveNamed :: MacroStore
                        sActiveNamed = setActiveMacroSlot savedSlot.slotId sPrefs
                        sDeleted :: MacroStore
                        sDeleted = deleteMacroSlot savedSlot.slotId sActiveNamed
                    sDeleted.activeSlotId `shouldBe` quickSlotId
                    findMacroSlot savedSlot.slotId sDeleted `shouldBe` Nothing

            -- Reject empty name or empty steps; enforce maxMacroSlots (reserving 1 slot for quickSlotId when absent)
            saveMacroAsNewSlot "   " recorded sQuick `shouldBe` Left "empty_name"
            saveMacroAsNewSlot "valid" [] sQuick `shouldBe` Left "empty_steps"
            let namedAtCap :: [MacroSlot]
                namedAtCap =
                    [ MacroSlot (MacroSlotId ("slot-" <> Txt.pack (show i))) ("Slot " <> Txt.pack (show i)) [step1]
                    | i <- [1 .. maxMacroSlots - 1]
                    ]
                storeWithoutQuickAtCap :: MacroStore
                storeWithoutQuickAtCap = sanitizeMacroStore (defaultMacroStore { slots = namedAtCap })
            saveMacroAsNewSlot "overflow-no-quick" [step1] storeWithoutQuickAtCap `shouldBe` Left "slot_limit_reached"
            let storeAfterQuickRec :: MacroStore
                storeAfterQuickRec = upsertRecordedMacro quickSlotId "クイックスロット" [step1] storeWithoutQuickAtCap
            length storeAfterQuickRec.slots `shouldBe` maxMacroSlots
            saveMacroAsNewSlot "overflow-with-quick" [step1] storeAfterQuickRec `shouldBe` Left "slot_limit_reached"

            -- Roundtrip all 8 MacroMarkdownAction constructors
            let allMdActions :: [MacroMarkdownAction]
                allMdActions =
                    [ MacroInlineFormat "bold"
                    , MacroHeading 3
                    , MacroListFormat "checklist"
                    , MacroToggleBlockquote
                    , MacroInsertLink
                    , MacroInsertRuby "｜" "《" "》"
                    , MacroInsertSnippet "> " "" True
                    , MacroWrapSelection "(" ")"
                    ]
            forM_ allMdActions $ \ act ->
                Aeson.eitherDecode (Aeson.encode (MacroMarkdownCmd act)) `shouldBe` Right (MacroMarkdownCmd act)

            -- Sanitize caps steps and deduplicates slotIds
            let hugeSteps :: [MacroStep]
                hugeSteps = replicate (maxMacroSteps + 10) step2
                dirtyStore :: MacroStore
                dirtyStore = MacroStore
                    { activeSlotId       = MacroSlotId "nonexistent"
                    , slots              = [MacroSlot quickSlotId "Q" hugeSteps, MacroSlot quickSlotId "Dup" [step1]]
                    , lastRepeatCount    = -5
                    , lastRepeatUntilEnd = False
                    }
                cleaned :: MacroStore
                cleaned = sanitizeMacroStore dirtyStore
            cleaned.activeSlotId `shouldBe` quickSlotId
            length cleaned.slots `shouldBe` 1
            fmap (length . (.steps)) (findMacroSlot quickSlotId cleaned) `shouldBe` Just maxMacroSteps
            cleaned.lastRepeatCount `shouldBe` 1

            summarizeMacroStep step1 `shouldBe` "\"- \""
            summarizeMacroStep step5 `shouldBe` "ext:text-transform/to-upper"

        it "validates M43 macro shortcuts cleanly across Standard and Mac without collisions" $ do
            let macroIds :: [ShortcutId]
                macroIds = [ScMacroToggleRecord, ScMacroPlayOnce, ScMacroPlayRepeat, ScMacroManager]
            forM_ [PlatformStandard, PlatformMac] $ \ plat -> do
                forM_ macroIds $ \ scId -> do
                    let chords :: [KeyChord]
                        chords = defaultKeyChords plat scId
                    length chords `shouldBe` 1
                    forM_ chords $ \ ch -> validateKeyChord plat ch `shouldBe` Right ()
                let allChords :: [KeyChord]
                    allChords = concatMap (defaultKeyChords plat) [minBound .. maxBound]
                length allChords `shouldBe` Set.size (Set.fromList allChords)

            shortcutPrimaryKey PlatformStandard ScMacroToggleRecord `shouldBe` "Ctrl+Alt+Shift+R"
            shortcutPrimaryKey PlatformMac ScMacroToggleRecord `shouldBe` "⌘⌥⇧R"
            shortcutPrimaryKey PlatformStandard ScMacroPlayOnce `shouldBe` "Ctrl+Alt+X"
            shortcutPrimaryKey PlatformMac ScMacroPlayOnce `shouldBe` "⌘⌥X"
            shortcutPrimaryKey PlatformStandard ScMacroPlayRepeat `shouldBe` "Ctrl+Alt+Shift+X"
            shortcutPrimaryKey PlatformMac ScMacroPlayRepeat `shouldBe` "⌘⌥⇧X"
            shortcutPrimaryKey PlatformStandard ScMacroManager `shouldBe` "Ctrl+Alt+Shift+M"
            shortcutPrimaryKey PlatformMac ScMacroManager `shouldBe` "⌘⌥⇧M"
            -- macOS Cmd+Option+Q is reserved to avoid quitting Safari/Cocoa
            validateKeyChord PlatformMac (KeyChord True True False (KeyLetter 'Q')) `shouldBe` Left ErrReservedBrowserKey
            validateKeyChord PlatformMac (KeyChord True True True (KeyLetter 'Q')) `shouldBe` Left ErrReservedBrowserKey

        it "encodes/decodes M43 EditorCommands, EditorEvents, and defensive UserExtensionPrefs keyboardMacros" $ do
            let replayReq :: MacroReplayRequest
                replayReq = MacroReplayRequest
                    { replayId = 7
                    , slotId   = quickSlotId
                    , steps    = [MacroInsertText "ok", MacroExtensionCmd (ExtensionId "ruby-tools") (CommandId "strip-ruby") Nothing]
                    , playMode = MacroPlayUntilEnd
                    }
            encodeEditorCommandJson (CmdMacroStartRecording 1 quickSlotId)
                `shouldSatisfy` (\ s -> Txt.isInfixOf "\"macroStartRecording\"" s && Txt.isInfixOf "\"quick\"" s && Txt.isInfixOf "\"recordId\":1" s)
            encodeEditorCommandJson CmdMacroStopRecording `shouldSatisfy` Txt.isInfixOf "\"macroStopRecording\""
            encodeEditorCommandJson CmdMacroCancelRecording `shouldSatisfy` Txt.isInfixOf "\"macroCancelRecording\""
            encodeEditorCommandJson (CmdMacroPlay replayReq)
                `shouldSatisfy` (\ s -> Txt.isInfixOf "\"macroPlay\"" s && Txt.isInfixOf "\"until_end\"" s)
            encodeEditorCommandJson (CmdMacroReplayExtResult (MacroReplayExtResult 7 True (Just "next") (Just (1, 2)) Nothing))
                `shouldSatisfy` (\ s -> Txt.isInfixOf "\"macroReplayExtResult\"" s && Txt.isInfixOf "\"next\"" s)
            encodeEditorCommandJson CmdMacroCancelReplay `shouldSatisfy` Txt.isInfixOf "\"macroCancelReplay\""

            decodeEditorEventJson "{\"type\":\"builtinShortcut\",\"shortcutId\":\"macro_toggle_record\"}" `shouldBe` Right (EvtBuiltinShortcut ScMacroToggleRecord)
            decodeEditorEventJson "{\"type\":\"builtinShortcut\",\"shortcutId\":\"macro_play_once\"}" `shouldBe` Right (EvtBuiltinShortcut ScMacroPlayOnce)
            decodeEditorEventJson "{\"type\":\"builtinShortcut\",\"shortcutId\":\"macro_play_repeat\"}" `shouldBe` Right (EvtBuiltinShortcut ScMacroPlayRepeat)
            decodeEditorEventJson "{\"type\":\"builtinShortcut\",\"shortcutId\":\"macro_manager\"}" `shouldBe` Right (EvtBuiltinShortcut ScMacroManager)
            decodeEditorEventJson "{\"type\":\"macroRecordingState\",\"recordId\":2,\"recording\":true,\"stepCount\":3}"
                `shouldBe` Right (EvtMacroRecordingStateChanged 2 True 3)
            decodeEditorEventJson "{\"type\":\"macroRecorded\",\"recordId\":2,\"slotId\":\"quick\",\"steps\":[{\"type\":\"insertText\",\"text\":\"hi\"},{\"type\":\"editorCmd\",\"command\":\"badCmd\"}],\"truncated\":false}"
                `shouldBe` Right (EvtMacroRecorded 2 quickSlotId [MacroInsertText "hi"] False)
            decodeEditorEventJson "{\"type\":\"macroReplayNeedExtension\",\"replayId\":7,\"extensionId\":\"ruby-tools\",\"commandId\":\"strip-ruby\",\"body\":\"abc\",\"anchor\":1,\"head\":2}"
                `shouldBe` Right (EvtMacroReplayNeedExtension 7 (ExtensionId "ruby-tools") (CommandId "strip-ruby") Nothing "abc" 1 2)
            decodeEditorEventJson "{\"type\":\"macroReplayFinished\",\"payload\":{\"replayId\":7,\"slotId\":\"quick\",\"completedIterations\":4,\"stopReason\":\"reached_end\",\"changed\":true}}"
                `shouldBe` Right (EvtMacroReplayFinished (MacroReplayFinishedPayload 7 quickSlotId 4 MacroStopReachedEnd True))
            decodeEditorEventJson "{\"type\":\"macroReplayFinished\",\"payload\":{\"replayId\":8,\"slotId\":\"quick\",\"completedIterations\":1,\"stopReason\":\"extension_error\",\"error\":\"unsupported\",\"changed\":false}}"
                `shouldBe` Right (EvtMacroReplayFinished (MacroReplayFinishedPayload 8 quickSlotId 1 (MacroStopExtensionError "unsupported") False))
            decodeEditorEventJson "{\"type\":\"macroReplayFinished\",\"payload\":{\"replayId\":9,\"slotId\":\"quick\",\"completedIterations\":0,\"stopReason\":\"cancelled\",\"changed\":false}}"
                `shouldBe` Right (EvtMacroReplayFinished (MacroReplayFinishedPayload 9 quickSlotId 0 MacroStopCancelled False))
            isLeftEither (decodeEditorEventJson "{\"type\":\"macroReplayFinished\",\"payload\":{\"replayId\":10,\"slotId\":\"quick\",\"completedIterations\":0,\"stopReason\":\"bogus_reason\",\"changed\":false}}")
                `shouldBe` True

            -- Defensive UserExtensionPrefs decode: malformed keyboardMacros metadata must preserve valid slots
            uidAlice <- mkSampleUserId "user-alice"
            uidBob <- mkSampleUserId "user-bob"
            let storeWithSlot :: MacroStore
                storeWithSlot = upsertRecordedMacro quickSlotId "クイックスロット" [MacroInsertText "hello"] defaultMacroStore
                prefsWithMacros :: UserExtensionPrefs
                prefsWithMacros = defaultUserExtensionPrefs
                    { enabledIds     = Set.singleton (ExtensionId "ruby-tools")
                    , keyboardMacros = storeWithSlot
                    }
                wrapped :: Text
                wrapped = "{\"ok\":true,\"prefs\":" <> encodeUserExtensionPrefsJson uidAlice prefsWithMacros <> "}"
            decodeUserExtensionPrefsJson wrapped `shouldBe` Right (Just prefsWithMacros)

            let corruptMacrosJson :: Text
                corruptMacrosJson =
                    "{\"ok\":true,\"prefs\":{\"ownerId\":\"user-alice\",\"enabledExtensions\":[\"ruby-tools\"],"
                        <> "\"keyboardMacros\":{\"activeSlotId\":123,\"lastRepeatCount\":\"bad\",\"slots\":[123,{\"slotId\":\"s1\",\"name\":\"ok\",\"steps\":[{\"type\":\"insertText\",\"text\":\"x\"},{\"type\":\"unknown\"}]}]}}}"
            case decodeUserExtensionPrefsJson corruptMacrosJson of
                Right (Just decoded) -> do
                    decoded.enabledIds `shouldBe` Set.singleton (ExtensionId "ruby-tools")
                    decoded.keyboardMacros.activeSlotId `shouldBe` quickSlotId
                    decoded.keyboardMacros.lastRepeatCount `shouldBe` 1
                    fmap (.steps) (findMacroSlot (MacroSlotId "s1") decoded.keyboardMacros)
                        `shouldBe` Just [MacroInsertText "x"]
                other -> expectationFailure ("Expected defensive decode, got: " <> show other)

            -- App integration: UserExtensionPrefsLoaded restores keyboardMacros, TabUserPrefsUpdated syncs same user only, and logout resets macroStore
            authBase <- mkAuthenticatedState
            reloadedRef <- newIORef (Just prefsWithMacros :: Maybe UserExtensionPrefs)
            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
                (pure (Right []))
                (pure FilePickCancelled)
            let envWithReload :: ClientEnv
                envWithReload = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { loadUserExtensionPrefs = \ _ -> Right <$> readIORef reloadedRef
                        }
                    }
            (sOtherIgnored, _) <- runActionQueue envWithReload
                [ OfflineSyncAct (TabEventReceived (TabUserPrefsUpdated uidBob)) ]
                authBase
            wsField (.tools.macroStore) sOtherIgnored `shouldBe` Just defaultMacroStore
            (sTabSynced, _) <- runActionQueue envWithReload
                [ OfflineSyncAct (TabEventReceived (TabUserPrefsUpdated uidAlice)) ]
                authBase
            wsField (.tools.macroStore) sTabSynced `shouldBe` Just storeWithSlot
            (sLoggedOut, _) <- runActionQueue envWithReload [AuthAct (LoggedOut (mkSessionSeq 1) (Right ()))] sTabSynced
            isUnauthenticatedSession sLoggedOut `shouldBe` True
            workspaceMaybe sLoggedOut `shouldBe` Nothing


    describe "M43 Phase 2: Macro recording lifecycle, extension cooperative replay, and slot persistence" $ do
        it "records steps including bundled extension commands, persists slots, and auto-stops on preview/doc switch" $ do
            uidAlice <- mkSampleUserId "user-alice"
            doc1 <- mkSampleDocument "doc-macro-1" "Macro Doc 1"
            doc2 <- mkSampleDocument "doc-macro-2" "Macro Doc 2"
            authBase <- mkAuthenticatedState
            savedPrefsRef <- newIORef ([] :: [(UserId, UserExtensionPrefs)])
            (baseEnv, _, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
                (pure (Right []))
                (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { putUserExtensionPrefs = \ u p -> modifyIORef' savedPrefsRef (<> [(u, p)])
                        }
                    }
                stEditing :: ClientState
                stEditing = withWs (\ ws -> ws
                    { tools = ws.tools
                        { extRuntime = ws.tools.extRuntime { enabledExtensions = Set.fromList [ExtensionId "ruby-tools", ExtensionId "markdown-formatter"] }
                        }
                    }) (withEditorDoc (withDocBody (DocumentBody "｜漢字《かんじ》") doc1) authBase)

            -- 1. ToggleMacroRecording starts recording on active quickSlotId with monotonic recordId
            (stRec1, _) <- runActionQueue env [MacroAct ToggleMacroRecording] stEditing
            wsRec1 <- expectWorkspace stRec1
            wsRec1.tools.macroUiState.recording `shouldBe` True
            wsRec1.tools.macroUiState.activeRecordId `shouldBe` Just 1
            wsRec1.tools.macroUiState.recordingSlot `shouldBe` Just quickSlotId
            cmdsStart <- readIORef cmdRef
            elem (CmdMacroStartRecording 1 quickSlotId) cmdsStart `shouldBe` True

            -- 2. Running an enabled extension while recording emits CmdMacroAppendStep
            writeIORef cmdRef []
            (stRecExt, _) <- runActionQueue env
                [ ExtensionAct (RunExtensionCommand (ExtensionId "ruby-tools") (CommandId "strip-ruby")) ]
                stRec1
            (activeDraftOrEmpty stRecExt).body `shouldBe` DocumentBody "漢字"
            cmdsExt <- readIORef cmdRef
            elem (CmdMacroAppendStep (MacroExtensionCmd (ExtensionId "ruby-tools") (CommandId "strip-ruby") Nothing)) cmdsExt
                `shouldBe` True

            -- 3. Switching to ModePreview auto-sends CmdMacroStopRecording and clears recording flag
            writeIORef cmdRef []
            (stPrev, _) <- runActionQueue env [DocumentsAct (SetEditorViewMode ModePreview)] stRecExt
            wsPrev <- expectWorkspace stPrev
            wsPrev.editor.editorViewMode `shouldBe` ModePreview
            wsPrev.tools.macroUiState.recording `shouldBe` False
            cmdsPrev <- readIORef cmdRef
            elem CmdMacroStopRecording cmdsPrev `shouldBe` True

            -- 4. Receiving EvtMacroRecorded with matching recordId persists steps into UserExtensionPrefs
            let recordedSteps :: [MacroStep]
                recordedSteps =
                    [ MacroInsertText "- "
                    , MacroExtensionCmd (ExtensionId "ruby-tools") (CommandId "strip-ruby") Nothing
                    , MacroEditorCmd "cursorLineDown"
                    ]
            -- Stale recordId is ignored
            (stStaleRec, _) <- runActionQueue env
                [ EditorAct (EditorEventReceived (EvtMacroRecorded 999 quickSlotId recordedSteps False)) ]
                stRecExt
            wsField (.tools.macroStore) stStaleRec `shouldBe` Just defaultMacroStore

            (stSaved, _) <- runActionQueue env
                [ EditorAct (EditorEventReceived (EvtMacroRecorded 1 quickSlotId recordedSteps False)) ]
                stRecExt
            wsSaved <- expectWorkspace stSaved
            wsSaved.tools.macroUiState.recording `shouldBe` False
            wsSaved.tools.macroUiState.activeRecordId `shouldBe` Nothing
            fmap (.steps) (getActiveMacroSlot wsSaved.tools.macroStore) `shouldBe` Just recordedSteps
            savedPrefs <- readIORef savedPrefsRef
            length savedPrefs `shouldBe` 1
            case savedPrefs of
                ((u, p) : _) -> do
                    u `shouldBe` uidAlice
                    fmap (.steps) (getActiveMacroSlot p.keyboardMacros) `shouldBe` Just recordedSteps
                [] -> expectationFailure "Expected macroStore persisted"

            -- 5. Cooperative replay: PlayActiveMacroOnce -> EvtMacroReplayNeedExtension -> CmdMacroReplayExtResult -> EvtMacroReplayFinished
            writeIORef cmdRef []
            (stPlaying, _) <- runActionQueue env [MacroAct PlayActiveMacroOnce] stSaved
            wsField (.tools.macroUiState.activeReplayId) stPlaying `shouldBe` Just (Just 1)
            cmdsPlay <- readIORef cmdRef
            elem (CmdMacroPlay (MacroReplayRequest 1 quickSlotId recordedSteps (MacroPlayCount 1))) cmdsPlay
                `shouldBe` True

            writeIORef cmdRef []
            (stNeedExt, _) <- runActionQueue env
                [ EditorAct (EditorEventReceived (EvtMacroReplayNeedExtension 1 (ExtensionId "ruby-tools") (CommandId "strip-ruby") Nothing "｜猫《ねこ》" 0 0)) ]
                stPlaying
            cmdsExtRes <- readIORef cmdRef
            elem (CmdMacroReplayExtResult (MacroReplayExtResult 1 True (Just "猫") Nothing Nothing)) cmdsExtRes
                `shouldBe` True

            -- Disabled extension returns ok=False in cooperative replay
            let isExtReplayErr :: EditorCommand -> Bool
                isExtReplayErr (CmdMacroReplayExtResult r) = not r.ok
                isExtReplayErr _                           = False
                stExtDisabled :: ClientState
                stExtDisabled = withWs (\ ws -> ws { tools = ws.tools { extRuntime = ws.tools.extRuntime { enabledExtensions = Set.empty } } }) stNeedExt
            writeIORef cmdRef []
            (_, _) <- runActionQueue env
                [ EditorAct (EditorEventReceived (EvtMacroReplayNeedExtension 1 (ExtensionId "ruby-tools") (CommandId "strip-ruby") Nothing "｜猫《ねこ》" 0 0)) ]
                stExtDisabled
            cmdsExtErr <- readIORef cmdRef
            any isExtReplayErr cmdsExtErr `shouldBe` True

            -- Markdown-only extension returns ok=False on FormatPlainText document
            (stPlain, _) <- runActionQueue env [DocumentsAct (UpdateDraftFormat FormatPlainText)] stNeedExt
            writeIORef cmdRef []
            (_, _) <- runActionQueue env
                [ EditorAct (EditorEventReceived (EvtMacroReplayNeedExtension 1 (ExtensionId "markdown-formatter") (CommandId "format-markdown") Nothing "# h" 0 0)) ]
                stPlain
            cmdsPlainErr <- readIORef cmdRef
            any isExtReplayErr cmdsPlainErr `shouldBe` True

            -- Replay finished clears active replay ID and shows appropriate notice
            (stFinished, _) <- runActionQueue env
                [ EditorAct (EditorEventReceived (EvtMacroReplayFinished (MacroReplayFinishedPayload 1 quickSlotId 3 MacroStopReachedEnd True))) ]
                stNeedExt
            wsField (.tools.macroUiState.activeReplayId) stFinished `shouldBe` Just Nothing
            statusNoticeMessage stFinished `shouldBe` Just "マクロを 3 回再生し、文書末尾まで完了しました。"

            -- Switching documents while recording emits CmdMacroStopRecording (preserving steps)
            (stRecDoc1, _) <- runActionQueue env [MacroAct ToggleMacroRecording] stFinished
            writeIORef cmdRef []
            (stDoc2, _) <- runActionQueue env [DocumentsAct (DocumentLoaded (mkSessionSeq 1) doc2.id (Right doc2))] (withWs (\ ws -> ws { editor = ws.editor { openingDocumentId = Just doc2.id } }) stRecDoc1)
            selectedDocId stDoc2 `shouldBe` Just doc2.id
            cmdsDocSwitch <- readIORef cmdRef
            elem CmdMacroStopRecording cmdsDocSwitch `shouldBe` True

            -- Slot management actions (save new, rename, select, repeat modal until_end, delete)
            (stSlotOps, _) <- runActionQueue env
                [ MacroAct OpenMacroManagerModal
                , MacroAct (UpdateMacroNewSlotName "整形マクロ")
                , MacroAct SaveActiveMacroAsNewSlot
                , MacroAct (OpenMacroRepeatModal Nothing)
                , MacroAct ToggleMacroRepeatUntilEnd
                , MacroAct ExecuteMacroRepeat
                ]
                stFinished
            wsSlotOps <- expectWorkspace stSlotOps
            isMacroManagerModalOpen stSlotOps `shouldBe` False
            wsSlotOps.tools.macroStore.lastRepeatUntilEnd `shouldBe` True
            length wsSlotOps.tools.macroStore.slots `shouldBe` 2
            let namedId :: MacroSlotId
                namedId = wsSlotOps.tools.macroStore.activeSlotId
            (stRenamedDel, _) <- runActionQueue env
                [ MacroAct (StartRenameMacroSlot namedId)
                , MacroAct (UpdateMacroRenameInput "リネーム後")
                , MacroAct ConfirmRenameMacroSlot
                ]
                stSlotOps
            wsRenamedDel <- expectWorkspace stRenamedDel
            fmap (.name) (findMacroSlot namedId wsRenamedDel.tools.macroStore) `shouldBe` Just "リネーム後"
            (stDeleted, _) <- runActionQueue env [MacroAct (DeleteMacroSlot namedId)] stRenamedDel
            wsDeleted <- expectWorkspace stDeleted
            wsDeleted.tools.macroStore.activeSlotId `shouldBe` quickSlotId
            findMacroSlot namedId wsDeleted.tools.macroStore `shouldBe` Nothing

            -- C2 regression: DocumentSoftDeleted stops recording BEFORE CmdResetEditor and never sticks recording=True
            (stRecDel, _) <- runActionQueue env [MacroAct ToggleMacroRecording] stFinished
            wsRecDel <- expectWorkspace stRecDel
            let activeRecIdForDel :: Maybe Int
                activeRecIdForDel = wsRecDel.tools.macroUiState.activeRecordId
            writeIORef cmdRef []
            (stSoftDeleted, _) <- runActionQueue env
                [ DocumentsAct (DocumentSoftDeleted (mkSessionSeq 1) doc1.id (Right (withDocDeletedAt (Just sampleUtcTime) doc1))) ]
                stRecDel
            wsField (.tools.macroUiState.recording) stSoftDeleted `shouldBe` Just False
            cmdsAfterDel <- readIORef cmdRef
            case break (== CmdMacroStopRecording) cmdsAfterDel of
                (_, CmdMacroStopRecording : restCmds) ->
                    elem CmdResetEditor restCmds `shouldBe` True
                _ ->
                    expectationFailure ("Expected CmdMacroStopRecording before CmdResetEditor, got: " <> show cmdsAfterDel)

            -- C2 regression: Narrow mobile ReturnToList (clean doc, keeping selectedDocument) stops recording automatically
            let cleanDoc1 :: Document
                cleanDoc1 = withDocBody (activeDraftOrEmpty stRecDel).body doc1
                stNarrowRec :: ClientState
                stNarrowRec =
                    withDev (\ d -> d { isNarrowViewport = True }) $
                        withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneEditor } }) $
                            mapActiveEditor
                                (\ ed -> ed
                                    { selectedDoc = cleanDoc1
                                    , bodyDirty   = False
                                    , metaDirty   = False
                                    })
                                stRecDel
            writeIORef cmdRef []
            (stReturnedList, _) <- runActionQueue env [DocumentsAct ReturnToList] stNarrowRec
            wsReturnedList <- expectWorkspace stReturnedList
            wsReturnedList.editor.mobilePane `shouldBe` PaneList
            wsReturnedList.tools.macroUiState.recording `shouldBe` False
            cmdsReturn <- readIORef cmdRef
            elem CmdMacroStopRecording cmdsReturn `shouldBe` True

            -- M3 regression: Logout discards recording without CmdMacroStopRecording and ignores delayed EvtMacroRecorded
            writeIORef cmdRef []
            (stLoggedOutRec, _) <- runActionQueue env [AuthAct (LoggedOut (mkSessionSeq 1) (Right ()))] stRecDel
            isUnauthenticatedSession stLoggedOutRec `shouldBe` True
            workspaceMaybe stLoggedOutRec `shouldBe` Nothing
            cmdsLogout <- readIORef cmdRef
            elem CmdMacroStopRecording cmdsLogout `shouldBe` False
            elem CmdResetEditor cmdsLogout `shouldBe` True
            case activeRecIdForDel of
                Just oldRecId -> do
                    stLoggedOutRec.device.resetCounters.rcMacroRecordSeq `shouldSatisfy` (> oldRecId)
                    (stAfterDelayed, _) <- runActionQueue env
                        [ EditorAct (EditorEventReceived (EvtMacroRecorded oldRecId quickSlotId recordedSteps False)) ]
                        stLoggedOutRec
                    isUnauthenticatedSession stAfterDelayed `shouldBe` True
                Nothing -> expectationFailure "Expected activeRecIdForDel"


    describe "M43 Phase 3: Macro recording indicator, repeat modal, slot manager modal, and palette UI" $ do
        it "renders REC indicator, toolbar/palette macro entries, repeat modal, and slot manager modal in viewClient" $ do
            doc <- mkSampleDocument "doc-macro-ui-1" "UI Doc"
            authBase <- mkAuthenticatedState
            (baseEnv, _, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
                (pure (Right []))
                (pure FilePickCancelled)
            let stepsSample :: [MacroStep]
                stepsSample =
                    [ MacroInsertText "- "
                    , MacroEditorCmd "cursorLineDown"
                    , MacroExtensionCmd (ExtensionId "ruby-tools") (CommandId "strip-ruby") Nothing
                    ]
                storeWithSlots :: MacroStore
                storeWithSlots = case saveMacroAsNewSlot "見出し整形" stepsSample (upsertRecordedMacro quickSlotId "クイックスロット" stepsSample defaultMacroStore) of
                    Right (_, st) -> st
                    Left _        -> defaultMacroStore
                stBase :: ClientState
                stBase = withWs (\ ws -> ws
                    { ui    = ws.ui { activeMenu = Just MenuEditorToolbar }
                    , tools = ws.tools { macroStore = storeWithSlots }
                    }) (withEditorDoc doc authBase)

            -- 1. Recording indicator in statusbar & toolbar overflow menu macro buttons
            let renderStateHtml :: ClientState -> Text
                renderStateHtml st =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () st (viewClient jaMessages st)))
            (stRec, _) <- runActionQueue baseEnv
                [ MacroAct ToggleMacroRecording
                , EditorAct (EditorEventReceived (EvtMacroRecordingStateChanged 1 True 4))
                ]
                stBase
            let htmlRec :: Text
                htmlRec = renderStateHtml stRec
            htmlRec `shouldSatisfy` Txt.isInfixOf "tt-macro-rec-indicator"
            htmlRec `shouldSatisfy` Txt.isInfixOf "REC"
            htmlRec `shouldSatisfy` Txt.isInfixOf "4 操作"
            htmlRec `shouldSatisfy` Txt.isInfixOf "録画停止"
            htmlRec `shouldSatisfy` Txt.isInfixOf "マクロ管理"

            -- 2. Command palette includes macro entries with shortcut hints
            let stPalette :: ClientState
                stPalette = withWs (\ ws -> ws
                    { ui    = ws.ui { activeModal = Just ModalCommandPalette }
                    , tools = ws.tools { quickPalette = ws.tools.quickPalette { commandPaletteQuery = "マクロ" } }
                    }) stBase
                htmlPalette :: Text
                htmlPalette = renderStateHtml stPalette
            htmlPalette `shouldSatisfy` Txt.isInfixOf "マクロ録画開始"
            htmlPalette `shouldSatisfy` Txt.isInfixOf "Ctrl+Alt+Shift+R"
            htmlPalette `shouldSatisfy` Txt.isInfixOf "マクロ管理"

            -- 3. Integrated repeat playback section inside Macro Manager modal renders count input, until-end checkbox, slot selector, and emits CmdFocusMacroRepeatInput
            writeIORef cmdRef []
            (stRepeatOpen, _) <- runActionQueue baseEnv
                [ MacroAct (OpenMacroRepeatModal Nothing)
                , MacroAct (UpdateMacroRepeatCountInput "0")
                , MacroAct ExecuteMacroRepeat
                ]
                stBase
            cmdsFocus <- readIORef cmdRef
            elem CmdFocusMacroRepeatInput cmdsFocus `shouldBe` True
            isMacroManagerModalOpen stRepeatOpen `shouldBe` True
            let htmlRepeat :: Text
                htmlRepeat = renderStateHtml stRepeatOpen
            htmlRepeat `shouldSatisfy` Txt.isInfixOf "tt-macro-repeat-section"
            htmlRepeat `shouldSatisfy` Txt.isInfixOf "tt-macro-repeat-count-input"
            htmlRepeat `shouldSatisfy` Txt.isInfixOf "tt-macro-repeat-until-end"
            htmlRepeat `shouldSatisfy` Txt.isInfixOf "末尾（最終行）まで繰り返す"
            htmlRepeat `shouldSatisfy` Txt.isInfixOf "1〜10000"

            -- 4. Slot manager modal renders active badge, step preview chips, and inline rename form
            let namedId :: MacroSlotId
                namedId = storeWithSlots.activeSlotId
            (stManager, _) <- runActionQueue baseEnv
                [ MacroAct OpenMacroManagerModal
                , MacroAct (StartRenameMacroSlot namedId)
                ]
                stBase
            let htmlManager :: Text
                htmlManager = renderStateHtml stManager
            htmlManager `shouldSatisfy` Txt.isInfixOf "tt-macro-manager-modal"
            htmlManager `shouldSatisfy` Txt.isInfixOf "見出し整形"
            htmlManager `shouldSatisfy` Txt.isInfixOf "tt-macro-active-badge"
            htmlManager `shouldSatisfy` Txt.isInfixOf "tt-macro-step-chip"
            htmlManager `shouldSatisfy` Txt.isInfixOf "ルビを一括除去"
            htmlManager `shouldSatisfy` Txt.isInfixOf "tt-macro-rename-form"
            htmlManager `shouldSatisfy` Txt.isInfixOf "role=\"group\""

            -- 5. Critical regression: deleting quickSlotId while a named slot exists falls back to named slot in repeat modal
            let storeNamedOnly :: MacroStore
                storeNamedOnly = setActiveMacroSlot quickSlotId (deleteMacroSlot quickSlotId storeWithSlots)
                stNamedOnly :: ClientState
                stNamedOnly = withWs (\ ws -> ws { tools = ws.tools { macroStore = storeNamedOnly } }) stBase
            (stRepeatFallback, _) <- runActionQueue baseEnv [MacroAct (OpenMacroRepeatModal Nothing)] stNamedOnly
            wsField (.tools.macroUiState.repeatSlotId) stRepeatFallback `shouldBe` Just namedId
            let htmlFallback :: Text
                htmlFallback = renderStateHtml stRepeatFallback
            htmlFallback `shouldSatisfy` Txt.isInfixOf "見出し整形"
            htmlFallback `shouldSatisfy` (not . Txt.isInfixOf "再生できるマクロ操作が記録されていません。")

            -- 5b. Deleting the currently selected repeat slot inside the unified Macro Manager modal
            -- updates repeatSlotId to the surviving slot and ExecuteMacroRepeat replays it cleanly (M78 RF-UI-02)
            (stDelSelectedRepeat, _) <- runActionQueue baseEnv
                [ MacroAct (OpenMacroRepeatModal (Just namedId))
                , MacroAct (DeleteMacroSlot namedId)
                ]
                stBase
            isMacroManagerModalOpen stDelSelectedRepeat `shouldBe` True
            wsField (.tools.macroUiState.repeatSlotId) stDelSelectedRepeat `shouldBe` Just quickSlotId
            (stExecFallbackRepeat, _) <- runActionQueue baseEnv
                [ MacroAct (UpdateMacroRepeatCountInput "2")
                , MacroAct ExecuteMacroRepeat
                ]
                stDelSelectedRepeat
            wsExecFallbackRepeat <- expectWorkspace stExecFallbackRepeat
            isMacroManagerModalOpen stExecFallbackRepeat `shouldBe` False
            wsExecFallbackRepeat.tools.macroUiState.repeatSlotId `shouldBe` quickSlotId
            wsExecFallbackRepeat.tools.macroUiState.activeReplayId `shouldSatisfy` isJust
            stExecFallbackRepeat.device.lastError `shouldBe` Nothing

            -- 6. Empty store shows empty notices and disables repeat run / save-as-new buttons
            let stEmptyStore :: ClientState
                stEmptyStore = withWs (\ ws -> ws { tools = ws.tools { macroStore = defaultMacroStore } }) stBase
            (stEmptyRepeat, _) <- runActionQueue baseEnv [MacroAct (OpenMacroRepeatModal Nothing)] stEmptyStore
            let htmlEmptyRepeat :: Text
                htmlEmptyRepeat = renderStateHtml stEmptyRepeat
            htmlEmptyRepeat `shouldSatisfy` Txt.isInfixOf "再生できるマクロ操作が記録されていません。"
            (stEmptyMgr, _) <- runActionQueue baseEnv [MacroAct OpenMacroManagerModal] (withWs (\ ws -> ws
                { ui    = ws.ui { activeModal = Just ModalCommandPalette }
                , tools = ws.tools { quickPalette = ws.tools.quickPalette { commandPaletteQuery = "abc" } }
                }) stEmptyStore)
            isCommandPaletteOpen stEmptyMgr `shouldBe` False
            wsField (.tools.quickPalette.commandPaletteQuery) stEmptyMgr `shouldBe` Just ""
            let htmlEmptyMgr :: Text
                htmlEmptyMgr = renderStateHtml stEmptyMgr
            htmlEmptyMgr `shouldSatisfy` Txt.isInfixOf "まだ記録されたマクロはありません。"

            -- 7. Read-only / ModePreview guards prevent OpenMacroRepeatModal from opening and disable repeat run in ModePreview
            let stTrashed :: ClientState
                stTrashed = mapActiveEditor (\ ed -> ed { selectedDoc = withDocDeletedAt (Just sampleUtcTime) doc }) stBase
            (stTrashedRepeat, _) <- runActionQueue baseEnv [MacroAct (OpenMacroRepeatModal Nothing)] stTrashed
            isMacroManagerModalOpen stTrashedRepeat `shouldBe` False
            (stLeftDoc, _) <- runActionQueue baseEnv [DocumentsAct (SetEditorViewMode ModePreview)] stRepeatOpen
            wsField (.tools.macroUiState.repeatError) stLeftDoc `shouldBe` Just Nothing


    describe "M50 Phase 1: Quick switcher & command palette data model, fuzzy/MRU ranking, and ScQuickSwitcher shortcut" $ do
        it "tokenizes ASCII/full-width whitespace and ranks exact > prefix > boundary > substring > fuzzy subsequence matches" $ do
            tokenizePaletteQuery "  小説\x3000第一章  draft  " `shouldBe` ["小説", "第一章", "draft"]
            tokenizePaletteQuery "   \x3000  " `shouldBe` []

            let sExact = matchFuzzyToken "alpha" "alpha"
                sPrefix = matchFuzzyToken "alpha" "alphabet"
                sBoundary = matchFuzzyToken "alpha" "novel/alpha-v2"
                sSubstr = matchFuzzyToken "alpha" "xxalphaxx"
                sFuzzy = matchFuzzyToken "alp" "a_long_path"
                sMiss = matchFuzzyToken "xyz" "alphabet"
            sExact `shouldSatisfy` isJust
            sPrefix `shouldSatisfy` isJust
            sBoundary `shouldSatisfy` isJust
            sSubstr `shouldSatisfy` isJust
            sFuzzy `shouldSatisfy` isJust
            sMiss `shouldBe` Nothing
            sExact `shouldSatisfy` (> sPrefix)
            sPrefix `shouldSatisfy` (> sBoundary)
            sBoundary `shouldSatisfy` (> sSubstr)
            sSubstr `shouldSatisfy` (> sFuzzy)
            -- Strictly disjoint score bands even for a late substring (pos >= 50) vs a high-scoring fuzzy subsequence
            let sLateSubstr = matchFuzzyToken "abcdef" (Txt.replicate 60 "x" <> "abcdef")
                sStrongFuzzy = matchFuzzyToken "abcdef" "a_bcdef"
            sLateSubstr `shouldSatisfy` isJust
            sStrongFuzzy `shouldSatisfy` isJust
            sLateSubstr `shouldSatisfy` (> sStrongFuzzy)
            -- Boundary occurrence later in string outranks earlier non-boundary substring (breakOnAll)
            matchFuzzyToken "art" "cart/art" `shouldSatisfy` (> matchFuzzyToken "art" "cart/other")
            -- Case-insensitive ASCII & Japanese fuzzy match
            matchFuzzyToken "MD" "markdown" `shouldSatisfy` isJust
            matchFuzzyToken "一章" "第一の章" `shouldSatisfy` isJust
            -- Single-char non-substring returns Nothing
            matchFuzzyToken "z" "abc" `shouldBe` Nothing

        it "satisfies QuickCheck reflexivity and empty-query matching for matchFuzzyToken" $
            property $ forAll
                (listOf (elements ("abc123あいう/- " :: String)))
                (\ rawStr ->
                    let txt :: Text
                        txt = Txt.pack rawStr
                    in  (Txt.null txt || isJust (matchFuzzyToken txt txt))
                            && isJust (matchFuzzyToken "" txt)
                )

        it "satisfies QuickCheck bounded-length, deduplication, and recency properties for recordMruItem" $
            property $ forAll
                (listOf (elements ([1 .. 10] :: [Int])))
                (\ xs ->
                    let mru :: [Int]
                        mru = foldl' (flip (recordMruItem 4)) [] xs
                    in  length mru <= 4
                            && length mru == Set.size (Set.fromList mru)
                            && take 1 mru == take 1 (reverse xs)
                )

        it "satisfies QuickCheck bounds invariants for clampActiveIndex and moveActiveIndex" $
            property $ forAll
                (elements ([0 .. 20] :: [Int]))
                (\ cnt ->
                    all (\ idx ->
                            let c = clampActiveIndex cnt idx
                                m1 = moveActiveIndex cnt idx 1
                                m2 = moveActiveIndex cnt idx (-1)
                            in  if cnt <= 0
                                    then c == 0 && m1 == 0 && m2 == 0
                                    else c >= 0 && c < cnt && m1 >= 0 && m1 < cnt && m2 >= 0 && m2 < cnt
                        )
                        [-30, -3, -1, 0, 1, cnt - 1, cnt, cnt + 5]
                )

        it "handles negative count and large negative delta safely in clampActiveIndex and moveActiveIndex" $ do
            clampActiveIndex (-5) 2 `shouldBe` 0
            moveActiveIndex (-5) 2 (-10) `shouldBe` 0
            moveActiveIndex 5 1 (-7) `shouldBe` 4
            moveActiveIndex 5 4 2 `shouldBe` 1

        it "manages MRU rename/remove/boost, merges active server+cached summaries without stale trashed docs, and ranks docs & commands accurately" $ do
            -- 1. MRU operations including offline local-* -> server ID promotion
            docIdA <- expectRight (mkDocumentId "doc-a")
            docIdB <- expectRight (mkDocumentId "doc-b")
            docIdC <- expectRight (mkDocumentId "doc-c")
            localId <- expectRight (mkDocumentId "local-123")
            let mru1 = recordMruItem maxRecentDocuments docIdA []
                mru2 = recordMruItem maxRecentDocuments localId mru1
                mru3 = recordMruItem maxRecentDocuments docIdB mru2
                mruPromoted = renameMruItem localId docIdC mru3
            mruPromoted `shouldBe` [docIdB, docIdC, docIdA]
            renameMruItem docIdC docIdB mruPromoted `shouldBe` [docIdB, docIdA]
            removeMruItem docIdB mruPromoted `shouldBe` [docIdC, docIdA]
            mruRankBonus mruPromoted docIdB `shouldSatisfy` (> mruRankBonus mruPromoted docIdC)
            mruRankBonus mruPromoted docIdC `shouldSatisfy` (> mruRankBonus mruPromoted docIdA)
            mruRankBonus mruPromoted localId `shouldBe` 0

            -- 2. mergeQuickDocSummaries prefers fresher (updatedAt, revision) and equal-timestamp precedence (mSelected > serverDocs > cachedDocs)
            rawDocA <- mkSampleDocument "doc-a" "銀河鉄道の夜"
            rawDocB <- mkSampleDocument "doc-b" "設計メモ"
            rawDocC <- mkSampleDocument "doc-c" "銀河旅行記"
            rawDocUuid <- mkSampleDocument "550e8400-e29b-41d4-a716-44665544cafe" "春の随筆"
            rawDocUntitled <- mkSampleDocument "doc-untitled" ""
            folderNovel <- expectRight (mkFolderPath "小説/SF")
            folderWork <- expectRight (mkFolderPath "仕事/メモ")
            tagsSf <- expectRight (mkTagSetFromTexts ["SF", "長編"])
            tagsNote <- expectRight (mkTagSetFromTexts ["設計"])
            let mkSum :: Document -> Maybe FolderPath -> TagSet -> UTCTime -> Maybe UTCTime -> DocumentSummary
                mkSum d mFol tSet upd mDel =
                    let base = toDocumentSummary d
                    in  base
                            { folder    = mFol
                            , tags      = tSet
                            , updatedAt = upd
                            , lifecycle = maybe (DocActive base.isPinned) DocTrashed mDel
                            }
                sumA = mkSum rawDocA (Just folderNovel) tagsSf sampleUtcTime Nothing
                sumB = mkSum rawDocB (Just folderWork) tagsNote sampleLaterUtcTime Nothing
                sumC = mkSum rawDocC (Just folderNovel) tagsSf sampleUtcTime Nothing
                sumUuid = mkSum rawDocUuid Nothing emptyTagSet sampleUtcTime Nothing
                sumUntitled = mkSum rawDocUntitled Nothing emptyTagSet sampleUtcTime Nothing
                sumBTrashedNewer = mkSum rawDocB (Just folderWork) tagsNote (addUTCTime 60 sampleLaterUtcTime) (Just (addUTCTime 60 sampleLaterUtcTime))
                sumATrashedSameTime = mkSum rawDocA (Just folderNovel) tagsSf sampleUtcTime (Just sampleUtcTime)
                merged = mergeQuickDocSummaries [sumA, sumB] [sumBTrashedNewer, sumC] Nothing
            map (.id) merged `shouldBe` [docIdA, docIdC]
            -- Equal updatedAt: active serverDocs overrides stale trashed cachedDocs; active mSelected is included; trashed mSelected is excluded
            map (.id) (mergeQuickDocSummaries [sumA] [sumATrashedSameTime] (Just sumC)) `shouldBe` [docIdA, docIdC]
            map (.id) (mergeQuickDocSummaries [sumA] [] (Just sumATrashedSameTime)) `shouldBe` []

            -- 3. rankQuickDocCandidates: empty query puts MRU first; multi-word query matches across title + folder + tags; UUIDv4 IDs do NOT trigger false positives
            let activeDocs = [sumA, sumB, sumC]
                rankedEmpty = rankQuickDocCandidates "" "無題" [docIdC, docIdA] (Just docIdA) (Set.singleton docIdC) activeDocs
            map (.summary.id) rankedEmpty `shouldBe` [docIdC, docIdA, docIdB]
            map (.isRecent) rankedEmpty `shouldBe` [True, True, False]
            map (.isCurrent) rankedEmpty `shouldBe` [False, True, False]
            map (.isCached) rankedEmpty `shouldBe` [True, False, False]

            let rankedMulti = rankQuickDocCandidates "小説　長編 鉄道" "無題" [] Nothing Set.empty activeDocs
            map (.summary.id) rankedMulti `shouldBe` [docIdA]

            let rankedFuzzy = rankQuickDocCandidates "sf 銀河" "無題" [docIdC] Nothing Set.empty activeDocs
            map (.summary.id) rankedFuzzy `shouldBe` [docIdC, docIdA]

            -- Regression guard: opaque UUIDv4 DocumentId must not cause false matches on hex digits or "cafe"
            rankQuickDocCandidates "4" "無題" [] Nothing Set.empty [sumUuid] `shouldBe` []
            rankQuickDocCandidates "cafe" "無題" [] Nothing Set.empty [sumUuid] `shouldBe` []
            -- Blank-titled document matches untitledLabel fallback
            map (.summary.id) (rankQuickDocCandidates "無題" "無題" [] Nothing Set.empty [sumUuid, sumUntitled])
                `shouldBe` [sumUntitled.id]

            -- 4. rankQuickCommandCandidates: enabled before disabled, MRU prioritized, multi-field keyword search
            let cmdNew = QuickCommandCandidate
                    { key          = PalKeyApp AppCmdNewDocument
                    , category     = PalCatDocument
                    , categoryName = "文書"
                    , label        = "新規文書を作成"
                    , description  = "新しい空の文書を作成する"
                    , keywords     = ["new", "create"]
                    , shortcutId   = Nothing
                    , isDisabled   = False
                    , isRecent     = False
                    , action       = "new" :: Text
                    }
                cmdPrint = QuickCommandCandidate
                    { key          = PalKeyApp AppCmdPrintDocument
                    , category     = PalCatDocument
                    , categoryName = "文書"
                    , label        = "現在の文書を印刷"
                    , description  = "ブラウザ印刷ダイアログを開く"
                    , keywords     = ["print", "pdf"]
                    , shortcutId   = Nothing
                    , isDisabled   = False
                    , isRecent     = False
                    , action       = "print" :: Text
                    }
                cmdSaveDisabled = QuickCommandCandidate
                    { key          = PalKeyApp AppCmdSaveDocument
                    , category     = PalCatDocument
                    , categoryName = "文書"
                    , label        = "現在の文書を保存"
                    , description  = "サーバへ明示保存する"
                    , keywords     = ["save"]
                    , shortcutId   = Just ScSave
                    , isDisabled   = True
                    , isRecent     = False
                    , action       = "save" :: Text
                    }
                rankedCmds = rankQuickCommandCandidates "" [PalKeyApp AppCmdPrintDocument, PalKeyApp AppCmdSaveDocument] [cmdNew, cmdSaveDisabled, cmdPrint]
            map (.action) rankedCmds `shouldBe` ["print", "new", "save"]
            map (.isRecent) rankedCmds `shouldBe` [True, False, True]
            map (.action) (rankQuickCommandCandidates "pdf 印刷" [] [cmdNew, cmdPrint, cmdSaveDisabled]) `shouldBe` ["print"]
            scoreMultiFieldQuery ["missing"] [(3, "label")] `shouldBe` Nothing
            maxRecentCommands `shouldBe` 32

        it "integrates ScQuickSwitcher (Mod+Alt+K) into the 37-shortcut catalog without hijacking Mod+P print or conflicting with any existing binding" $ do
            shortcutIdToKey ScQuickSwitcher `shouldBe` "quick_switcher"
            shortcutIdFromKey "quick_switcher" `shouldBe` Just ScQuickSwitcher
            encodeShortcutTarget (TargetBuiltin ScQuickSwitcher) `shouldBe` "builtin:quick_switcher"
            parseShortcutTarget "builtin:quick_switcher" `shouldBe` Just (TargetBuiltin ScQuickSwitcher)
            decodeEditorEventJson "{\"type\":\"builtinShortcut\",\"shortcutId\":\"quick_switcher\"}" `shouldBe` Right (EvtBuiltinShortcut ScQuickSwitcher)
            shortcutPrimaryKey PlatformStandard ScQuickSwitcher `shouldBe` "Ctrl+Alt+K"
            shortcutPrimaryKey PlatformMac ScQuickSwitcher `shouldBe` "⌘⌥K"
            forM_ [PlatformStandard, PlatformMac] $ \ plat -> do
                let chords = defaultKeyChords plat ScQuickSwitcher
                chords `shouldBe` [KeyChord True True False (KeyLetter 'K')]
                forM_ chords $ \ ch -> do
                    validateKeyChord plat ch `shouldBe` Right ()
                    findConflictingTargets plat Map.empty Set.empty (TargetBuiltin ScQuickSwitcher) ch `shouldBe` []
                -- Native Mod+P print is untouched by default, while users may optionally rebind ScQuickSwitcher to Mod+P in M31
                let modP = KeyChord True False False (KeyLetter 'P')
                validateKeyChord plat modP `shouldBe` Right ()
                findConflictingTargets plat Map.empty Set.empty (TargetBuiltin ScQuickSwitcher) modP `shouldBe` []
                let allIds = concatMap (map (.shortcutId) . (.entries)) (shortcutCatalog jaMessages plat)
                ScQuickSwitcher `shouldSatisfy` (`elem` allIds)
                ScToggleTaskDone `shouldSatisfy` (`elem` allIds)
                length allIds `shouldBe` 46

            -- App.hs closes overflow menus and avoids unnecessary preview/stats/selectedDoc work on EvtOpenQuickSwitcher
            (env, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 204 "")))
                (pure (Right []))
                (pure FilePickCancelled)
            authBase <- mkAuthenticatedState
            let stWithMenus :: ClientState
                stWithMenus = withWs (\ ws -> ws { ui = ws.ui { activeMenu = Just MenuHeader } }) authBase
            (stAfterEvt, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtBuiltinShortcut ScQuickSwitcher))] stWithMenus
            isMenuOpen MenuHeader stAfterEvt `shouldBe` False
            isMenuOpen MenuEditorToolbar stAfterEvt `shouldBe` False


    describe "M50 Phase 2: Quick switcher unselected launch, expanded app/macro palette commands, ARIA combobox HTML, and EditorBridge codecs" $ do
        it "encodes CmdScrollActivePaletteOption / CmdPrintWindow and decodes EvtPaletteKeyNav JSON cleanly" $ do
            encodeEditorCommandJson CmdScrollActivePaletteOption `shouldBe` "{\"type\":\"scrollActivePaletteOption\"}"
            encodeEditorCommandJson CmdPrintWindow `shouldBe` "{\"type\":\"printWindow\"}"
            decodeEditorEventJson "{\"type\":\"paletteKeyNav\",\"nav\":\"next\"}" `shouldBe` Right (EvtPaletteKeyNav "next")
            decodeEditorEventJson "{\"type\":\"paletteKeyNav\",\"nav\":\"prev\"}" `shouldBe` Right (EvtPaletteKeyNav "prev")
            decodeEditorEventJson "{\"type\":\"paletteKeyNav\",\"nav\":\"confirm\"}" `shouldBe` Right (EvtPaletteKeyNav "confirm")
            decodeEditorEventJson "{\"type\":\"paletteKeyNav\"}" `shouldSatisfy` isLeftEither

        it "opens Quick Switcher & Command Palette with no document selected, respects blocking modals, switches modes, and navigates via keyboard events" $ do
            (env, _, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 204 "")))
                (pure (Right []))
                (pure FilePickCancelled)
            authBase <- mkAuthenticatedState
            docA <- mkSampleDocument "m50-p2-doc-a" "銀河鉄道の夜"
            docB <- mkSampleDocument "m50-p2-doc-b" "注文の多い料理店"
            let stNoDoc :: ClientState
                stNoDoc = withWs (\ ws -> ws
                    { list   = ws.list { documentSummaries = [toDocumentSummary docA, toDocumentSummary docB] }
                    , editor = ws.editor
                        { activeEditor = Nothing
                        , mobilePane   = PaneList
                        }
                    }) authBase

            -- 1. Unselected document + mobile PaneList can launch Quick Switcher and Command Palette
            (stQuick, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtBuiltinShortcut ScQuickSwitcher))] stNoDoc
            wsQuick <- expectWorkspace stQuick
            isCommandPaletteOpen stQuick `shouldBe` True
            wsQuick.tools.quickPalette.paletteMode `shouldBe` PaletteModeQuickSwitcher
            wsQuick.tools.quickPalette.paletteActiveIndex `shouldBe` 0
            cmdsOpen <- readIORef cmdRef
            cmdsOpen `shouldContain` [CmdFocusCommandPaletteInput]

            -- 2. Switching to Commands mode clears query & resets active index; pressing same shortcut again toggles closed
            (stWithQuery, _) <- runActionQueue env [PaletteAct (UpdateCommandPaletteQuery "銀河"), EditorAct (EditorEventReceived (EvtPaletteKeyNav "next"))] stQuick
            wsField (.tools.quickPalette.commandPaletteQuery) stWithQuery `shouldBe` Just "銀河"
            (stCmdMode, _) <- runActionQueue env [PaletteAct (SetPaletteMode PaletteModeCommands)] stWithQuery
            wsCmdMode <- expectWorkspace stCmdMode
            isCommandPaletteOpen stCmdMode `shouldBe` True
            wsCmdMode.tools.quickPalette.paletteMode `shouldBe` PaletteModeCommands
            wsCmdMode.tools.quickPalette.commandPaletteQuery `shouldBe` ""
            wsCmdMode.tools.quickPalette.paletteActiveIndex `shouldBe` 0

            -- 3. ArrowDown / ArrowUp emit CmdScrollActivePaletteOption and wrap safely
            writeIORef cmdRef []
            (stNav1, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtPaletteKeyNav "next"))] stCmdMode
            wsField (.tools.quickPalette.paletteActiveIndex) stNav1 `shouldBe` Just 1
            cmdsNav <- readIORef cmdRef
            cmdsNav `shouldContain` [CmdScrollActivePaletteOption]
            (stNav0, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtPaletteKeyNav "prev"))] stNav1
            wsField (.tools.quickPalette.paletteActiveIndex) stNav0 `shouldBe` Just 0

            -- 4. ToggleCommandPalette while already in PaletteModeCommands closes the palette
            (stClosed, _) <- runActionQueue env [PaletteAct ToggleCommandPalette] stNav0
            isCommandPaletteOpen stClosed `shouldBe` False

            -- 5. Blocking modal (e.g. confirmEmptyTrash) prevents opening palette over destructive confirmation
            let stBlocking :: ClientState
                stBlocking = withWs (\ ws -> ws { ui = ws.ui { activeConfirm = Just DlgEmptyTrash } }) stNoDoc
            (stBlocked, _) <- runActionQueue env [PaletteAct OpenQuickSwitcher] stBlocking
            isCommandPaletteOpen stBlocked `shouldBe` False

        it "merges owner-scoped cached docs, tracks MRU across open/create/delete, and guards dirty switches via pendingNavigation" $ do
            doc1 <- mkSampleDocument "m50-p2-doc-1" "第一話"
            doc2 <- mkSampleDocument "m50-p2-doc-2" "第二話"
            doc3 <- mkSampleDocument "m50-p2-doc-3" "オフライン保存文書"
            docTrash <- mkSampleDocument "m50-p2-doc-trash" "ゴミ箱文書"
            docOther <- mkSampleDocument "m50-p2-doc-other" "他ユーザー文書"
            otherUid <- mkSampleUserId "user-bob"
            authBase <- mkAuthenticatedState
            let aliceUid :: UserId
                aliceUid = fromMaybe otherUid (currentUserId authBase)
                trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleLaterUtcTime) docTrash
                stWithCache :: ClientState
                stWithCache = withWs (\ ws -> ws
                    { list   = ws.list { documentSummaries = [toDocumentSummary doc1, toDocumentSummary doc2, toDocumentSummary trashedDoc] }
                    , editor = ws.editor { openingDocumentId = Just doc2.id }
                    , cache  = ws.cache
                        { cachedDocSummaries = Map.fromList
                        [ (doc3.id, CachedDocumentSummary aliceUid (toDocumentSummary doc3) sampleLaterUtcTime)
                        , (docOther.id, CachedDocumentSummary otherUid (toDocumentSummary docOther) sampleLaterUtcTime)
                        ]
                        }
                    }) authBase

            -- Opening an active doc records MRU; trashed doc is excluded from candidates & MRU
            let stOpened2 :: ClientState
                stOpened2 = applyDocumentLoaded jaMessages doc2.id (Right doc2) stWithCache
            wsField (.tools.quickPalette.recentDocIds) stOpened2 `shouldBe` Just [doc2.id]
            let cands :: [QuickDocCandidate]
                cands = buildQuickDocCandidates jaMessages stOpened2
            Set.fromList (map (\ c -> c.summary.id) cands) `shouldBe` Set.fromList [doc1.id, doc2.id, doc3.id]
            fmap (\ c -> (c.summary.id, c.isCurrent, c.isRecent)) (take 1 cands) `shouldBe` [(doc2.id, True, True)]
            any (\ c -> c.summary.id == doc3.id && c.isCached) cands `shouldBe` True

            -- Soft delete removes document from MRU; create adds to MRU
            let stSoftDel :: ClientState
                stSoftDel = applyDocumentSoftDeleted jaMessages doc2.id (Right (withDocDeletedAt (Just sampleLaterUtcTime) doc2)) stOpened2
            wsField (.tools.quickPalette.recentDocIds) stSoftDel `shouldBe` Just []
            doc4 <- mkSampleDocument "m50-p2-doc-4" "新規作成文書"
            let stCreated :: ClientState
                stCreated = applyDocumentCreated jaMessages (Right doc4) stSoftDel
            wsField (.tools.quickPalette.recentDocIds) stCreated `shouldBe` Just [doc4.id]

            -- Selecting another doc while current draft is dirty opens unsaved navigation confirmation (M18/M25)
            (env, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 204 "")))
                (pure (Right []))
                (pure FilePickCancelled)
            let stDirty :: ClientState
                stDirty = withWs (\ ws -> ws
                    { ui    = ws.ui { activeModal = Just ModalCommandPalette }
                    , tools = ws.tools
                        { quickPalette = ws.tools.quickPalette
                        { paletteMode         = PaletteModeQuickSwitcher
                        , commandPaletteQuery = ""
                        }
                        }
                    }) $ mapActiveEditor
                    (\ ed -> ed
                        { draft     = draftFromDocument (withDocBody (DocumentBody "未保存の編集内容") doc2)
                        , bodyDirty = True
                        })
                    stOpened2
            (stAfterDirtySelect, _) <- runActionQueue env [PaletteAct (SelectQuickSwitcherDocument doc1.id)] stDirty
            isCommandPaletteOpen stAfterDirtySelect `shouldBe` False
            pendingNavigationMaybe stAfterDirtySelect `shouldBe` Just (NavOpenDocument doc1.id)

            -- Selecting the already-open doc returns to PaneEditor and pushes M25 deep-link URL without triggering confirmation
            routeLogRef <- newIORef ([] :: [(HistoryMode, Text)])
            let recordingRouter :: BrowserRouter
                recordingRouter = BrowserRouter
                    { appBasePath       = defaultAppBasePath
                    , readPathname      = pure "/"
                    , updateBrowserPath = \ mode path -> modifyIORef' routeLogRef (\ xs -> xs <> [(mode, path)])
                    }
                envWithRouter :: ClientEnv
                envWithRouter = env { router = recordingRouter }
                stMobileList :: ClientState
                stMobileList = withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneList } }) stDirty
            (stBackToEditor, _) <- runActionQueue envWithRouter [PaletteAct (SelectQuickSwitcherDocument doc2.id)] stMobileList
            wsField (.editor.mobilePane) stBackToEditor `shouldBe` Just PaneEditor
            pendingNavigationMaybe stBackToEditor `shouldBe` Nothing
            pushedRoutes <- readIORef routeLogRef
            pushedRoutes `shouldContain` [(HistoryPush, "/documents/m50-p2-doc-2")]

            -- MRU lifecycle: trashed load, TabDocDeleted, local discard, TabDocSaved ID promotion, and logout reset
            let stTrashedLoad :: ClientState
                stTrashedLoad = applyDocumentLoaded jaMessages doc2.id (Right (withDocDeletedAt (Just sampleLaterUtcTime) doc2))
                    (withWs (\ ws -> ws { editor = ws.editor { openingDocumentId = Just doc2.id } }) stOpened2)
            wsField (.tools.quickPalette.recentDocIds) stTrashedLoad `shouldBe` Just []

            localId <- expectRight (mkLocalDocumentId sampleLaterUtcTime 1)
            let stWithLocalMru :: ClientState
                stWithLocalMru = withWs (\ ws -> ws
                    { ui    = ws.ui { activeModal = Nothing }
                    , tools = ws.tools { quickPalette = setRecentDocIds [localId, doc2.id] ws.tools.quickPalette }
                    }) stOpened2
            (stPromoted, _) <- runActionQueue env [OfflineSyncAct (TabEventReceived (TabDocSaved aliceUid (Just localId) doc1.id initialRevisionNumber))] stWithLocalMru
            wsField (.tools.quickPalette.recentDocIds) stPromoted `shouldBe` Just [doc1.id, doc2.id]

            (stTabDeleted, _) <- runActionQueue env [OfflineSyncAct (TabEventReceived (TabDocDeleted aliceUid doc1.id TabPermanentDelete))] stPromoted
            wsField (.tools.quickPalette.recentDocIds) stTabDeleted `shouldBe` Just [doc2.id]

            localDoc <- mkSampleDocument (toText localId) "オフライン下書き"
            let stLocalSelected :: ClientState
                stLocalSelected = withWs (\ ws -> ws
                    { list  = ws.list { documentSummaries = [toDocumentSummary localDoc] }
                    , tools = ws.tools { quickPalette = setRecentDocIds [localId, doc2.id] ws.tools.quickPalette }
                    }) (withEditorDoc localDoc stOpened2)
            (stLocalDiscarded, _) <- runActionQueue env [DocumentsAct (ConfirmSoftDeleteDocument localId)] stLocalSelected
            wsField (.tools.quickPalette.recentDocIds) stLocalDiscarded `shouldBe` Just [doc2.id]

            let stResetUnauth :: ClientState
                stResetUnauth = resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing
                    (withWs (\ ws -> ws
                        { ui    = ws.ui { activeModal = Nothing }
                        , tools = ws.tools
                            { quickPalette = ws.tools.quickPalette { recentCmdKeys = [PalKeyApp AppCmdPrintDocument], commandPaletteQuery = "" }
                            }
                        }) stOpened2)
            isUnauthenticatedSession stResetUnauth `shouldBe` True
            workspaceMaybe stResetUnauth `shouldBe` Nothing

        it "exposes all 29 app commands, bundled extensions, and non-empty named macro slots, executing app/macro/extension actions with MRU updates" $ do
            (env, _, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 204 "")))
                (pure (Right []))
                (pure FilePickCancelled)
            authBase <- mkAuthenticatedState
            doc <- mkSampleDocument "m50-p2-cmd-doc" "コマンド実行文書"
            let namedSlot :: MacroSlot
                namedSlot = MacroSlot
                    { slotId = MacroSlotId "slot-ruby-wrap"
                    , name   = "括弧一括挿入"
                    , steps  = [MacroInsertText "「」"]
                    }
                emptySlot :: MacroSlot
                emptySlot = MacroSlot
                    { slotId = MacroSlotId "slot-empty"
                    , name   = "空スロット"
                    , steps  = []
                    }
                stReady :: ClientState
                stReady = withWs (\ ws -> ws
                    { editor = ws.editor
                        { editorViewMode = ModeEdit
                        , mobilePane     = PaneList
                        }
                    , tools  = ws.tools
                        { macroStore = defaultMacroStore
                        { activeSlotId = namedSlot.slotId
                        , slots        = [namedSlot, emptySlot]
                        }
                        }
                    }) (withEditorDoc doc authBase)

            -- Every AppCommandId constructor must be present in buildPaletteCommands
            let allCmds :: [QuickCommandCandidate ClientAction]
                allCmds = buildPaletteCommands jaMessages stReady
                allAppIds :: [AppCommandId]
                allAppIds = [minBound .. maxBound]
            forM_ allAppIds $ \ appId ->
                any (\ c -> c.key == PalKeyApp appId) allCmds `shouldBe` True

            -- Non-empty named macro slot is included directly, while empty slot is omitted
            any (\ c -> c.key == PalKeyMacroRunSlot namedSlot.slotId && Txt.isInfixOf "括弧一括挿入" c.label && not c.isDisabled) allCmds
                `shouldBe` True
            any (\ c -> c.key == PalKeyMacroRunSlot emptySlot.slotId) allCmds `shouldBe` False

            -- Without a document selected, doc-scoped commands (e.g. Print, Save) are disabled while global commands stay enabled
            let stNoDoc :: ClientState
                stNoDoc = withWs (\ ws -> ws { editor = ws.editor { activeEditor = Nothing } }) stReady
                noDocCmds :: [QuickCommandCandidate ClientAction]
                noDocCmds = buildPaletteCommands jaMessages stNoDoc
            any (\ c -> c.key == PalKeyApp AppCmdPrintDocument && c.isDisabled) noDocCmds `shouldBe` True
            any (\ c -> c.key == PalKeyApp AppCmdCycleTheme && not c.isDisabled) noDocCmds `shouldBe` True

            -- Executing AppCmdPrintDocument emits CmdPrintWindow and records MRU
            writeIORef cmdRef []
            (stPrinted, _) <- runActionQueue env [PaletteAct (ExecutePaletteAppCommand AppCmdPrintDocument)] stReady
            wsPrinted <- expectWorkspace stPrinted
            cmdsPrint <- readIORef cmdRef
            cmdsPrint `shouldContain` [CmdPrintWindow]
            wsPrinted.editor.mobilePane `shouldBe` PaneEditor
            take 1 wsPrinted.tools.quickPalette.recentCmdKeys `shouldBe` [PalKeyApp AppCmdPrintDocument]

            -- Executing AppCmdCycleTheme & AppCmdCycleLayoutDensity cycle cleanly
            (stTheme1, _) <- runActionQueue env [PaletteAct (ExecutePaletteAppCommand AppCmdCycleTheme)] stReady
            stTheme1.device.displaySettings.synced.theme `shouldBe` ThemeLight
            (stTheme2, _) <- runActionQueue env [PaletteAct (ExecutePaletteAppCommand AppCmdCycleTheme)] stTheme1
            stTheme2.device.displaySettings.synced.theme `shouldBe` ThemeDark
            (stDensity1, _) <- runActionQueue env [PaletteAct (ExecutePaletteAppCommand AppCmdCycleLayoutDensity)] stReady
            stDensity1.device.displaySettings.device.layoutDensity `shouldBe` DensityStandard

            -- Executing AppCmdToggleVerticalPreview switches horizontal -> vertical and ModeEdit -> ModePreview
            (stVert, _) <- runActionQueue env [PaletteAct (ExecutePaletteAppCommand AppCmdToggleVerticalPreview)] stReady
            stVert.device.displaySettings.synced.previewWritingDirection `shouldBe` WritingVertical
            wsField (.editor.editorViewMode) stVert `shouldBe` Just ModePreview

            -- Executing ExecutePaletteMacroSlot starts replay for that specific slot and boosts it in MRU
            writeIORef cmdRef []
            (stSlotRun, _) <- runActionQueue env [PaletteAct (ExecutePaletteMacroSlot namedSlot.slotId)] stReady
            wsField (take 1 . (.tools.quickPalette.recentCmdKeys)) stSlotRun `shouldBe` Just [PalKeyMacroRunSlot namedSlot.slotId]
            cmdsSlot <- readIORef cmdRef
            let isMacroPlayCmd :: EditorCommand -> Bool
                isMacroPlayCmd CmdMacroPlay{} = True
                isMacroPlayCmd _              = False
            any isMacroPlayCmd cmdsSlot `shouldBe` True
            let rankedAfterSlot :: [QuickCommandCandidate ClientAction]
                rankedAfterSlot = buildPaletteCommands jaMessages stSlotRun
            fmap (.key) (take 1 rankedAfterSlot) `shouldBe` [PalKeyMacroRunSlot namedSlot.slotId]

            -- Deleting a macro slot prunes its MRU entry from recentCmdKeys
            (stAfterSlotDelete, _) <- runActionQueue env [MacroAct (DeleteMacroSlot namedSlot.slotId)] stSlotRun
            wsAfterSlotDelete <- expectWorkspace stAfterSlotDelete
            wsAfterSlotDelete.tools.quickPalette.recentCmdKeys `shouldNotSatisfy` elem (PalKeyMacroRunSlot namedSlot.slotId)

            -- AppCmdSyncNow stays enabled while offline (aligned with viewSyncStatusIndicator / TriggerSyncQueue)
            let stOffline :: ClientState
                stOffline = withDev (\ d -> d { networkStatus = NetworkOffline }) stReady
                offlineCmds :: [QuickCommandCandidate ClientAction]
                offlineCmds = buildPaletteCommands jaMessages stOffline
            any (\ c -> c.key == PalKeyApp AppCmdSyncNow && not c.isDisabled) offlineCmds `shouldBe` True

            -- ExecutePaletteExtensionCommand executes enabled extension, closes palette, switches to PaneEditor, and records MRU
            let extIdTrim :: ExtensionId
                extIdTrim = ExtensionId "trim-trailing-spaces"
                cmdIdTrim :: CommandId
                cmdIdTrim = CommandId "trim"
                stWithTrailing :: ClientState
                stWithTrailing = withWs (\ ws -> ws
                    { editor = ws.editor { mobilePane = PaneList }
                    , ui     = ws.ui { activeModal = Just ModalCommandPalette }
                    , tools  = ws.tools
                        { quickPalette = ws.tools.quickPalette
                        { paletteMode         = PaletteModeCommands
                        , commandPaletteQuery = ""
                        }
                        }
                    }) (setActiveDraft (draftFromDocument (withDocBody (DocumentBody "abc   \ndef  ") doc)) stReady)
            (stExtDone, _) <- runActionQueue env [PaletteAct (ExecutePaletteExtensionCommand extIdTrim cmdIdTrim)] stWithTrailing
            wsExtDone <- expectWorkspace stExtDone
            isCommandPaletteOpen stExtDone `shouldBe` False
            wsExtDone.editor.mobilePane `shouldBe` PaneEditor
            (activeDraftOrEmpty stExtDone).body `shouldBe` DocumentBody "abc\ndef"
            take 1 wsExtDone.tools.quickPalette.recentCmdKeys `shouldBe` [PalKeyExt extIdTrim cmdIdTrim]

            -- ExecutePaletteMacroBasic MacroBasicOpenManager opens manager modal and records MRU
            (stMacroMgr, _) <- runActionQueue env [PaletteAct (ExecutePaletteMacroBasic MacroBasicOpenManager)] (withWs (\ ws -> ws { ui = ws.ui { activeModal = Just ModalCommandPalette } }) stReady)
            isCommandPaletteOpen stMacroMgr `shouldBe` False
            isMacroManagerModalOpen stMacroMgr `shouldBe` True
            wsField (take 1 . (.tools.quickPalette.recentCmdKeys)) stMacroMgr `shouldBe` Just [PalKeyMacroOpenManager]

            -- Keyboard confirm (EvtPaletteKeyNav "confirm") executes enabled command and blocks disabled commands without mutating MRU
            let stConfirmEnabled :: ClientState
                stConfirmEnabled = withWs (\ ws -> ws
                    { ui    = ws.ui { activeModal = Just ModalCommandPalette }
                    , tools = ws.tools
                        { quickPalette = ws.tools.quickPalette
                        { paletteMode         = PaletteModeCommands
                        , commandPaletteQuery = "配色テーマ"
                        , paletteActiveIndex  = 0
                        }
                        }
                    }) stNoDoc
            (stConfirmedTheme, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtPaletteKeyNav "confirm"))] stConfirmEnabled
            isCommandPaletteOpen stConfirmedTheme `shouldBe` False
            stConfirmedTheme.device.displaySettings.synced.theme `shouldBe` ThemeLight
            wsField (take 1 . (.tools.quickPalette.recentCmdKeys)) stConfirmedTheme `shouldBe` Just [PalKeyApp AppCmdCycleTheme]

            writeIORef cmdRef []
            let stConfirmDisabled :: ClientState
                stConfirmDisabled = withWs (\ ws -> ws
                    { editor = ws.editor { mobilePane = PaneList }
                    , ui     = ws.ui { activeModal = Just ModalCommandPalette }
                    , tools  = ws.tools
                        { quickPalette = ws.tools.quickPalette
                        { paletteMode         = PaletteModeCommands
                        , commandPaletteQuery = "現在の文書を印刷"
                        , paletteActiveIndex  = 0
                        }
                        }
                    }) stNoDoc
            (stStillOpen, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtPaletteKeyNav "confirm"))] stConfirmDisabled
            wsStillOpen <- expectWorkspace stStillOpen
            isCommandPaletteOpen stStillOpen `shouldBe` True
            wsStillOpen.tools.quickPalette.recentCmdKeys `shouldBe` []
            wsStillOpen.editor.mobilePane `shouldBe` PaneList
            readIORef cmdRef `shouldReturn` []

            -- Direct dispatch of disabled app/extension/macro commands is a complete no-op (no MRU pollution or pane flip)
            let stPreviewNoMacro :: ClientState
                stPreviewNoMacro = withWs (\ ws -> ws
                    { editor = ws.editor
                        { editorViewMode = ModePreview
                        , mobilePane     = PaneList
                        }
                    , ui     = ws.ui { activeModal = Just ModalCommandPalette }
                    , tools  = ws.tools { revisionHistory = setRevisionHistoryOpen True ws.tools.revisionHistory }
                    }) stReady
            (stNoOpApp, _) <- runActionQueue env [PaletteAct (ExecutePaletteAppCommand AppCmdPrintDocument)] (withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneList } }) stNoDoc)
            wsNoOpApp <- expectWorkspace stNoOpApp
            wsNoOpApp.tools.quickPalette.recentCmdKeys `shouldBe` []
            wsNoOpApp.editor.mobilePane `shouldBe` PaneList
            (stNoOpExt, _) <- runActionQueue env [PaletteAct (ExecutePaletteExtensionCommand extIdTrim cmdIdTrim)] stPreviewNoMacro
            wsNoOpExt <- expectWorkspace stNoOpExt
            wsNoOpExt.tools.quickPalette.recentCmdKeys `shouldBe` []
            wsNoOpExt.editor.mobilePane `shouldBe` PaneList
            isCommandPaletteOpen stNoOpExt `shouldBe` True
            (stNoOpMacroBasic, _) <- runActionQueue env [PaletteAct (ExecutePaletteMacroBasic MacroBasicPlayActive)] stPreviewNoMacro
            wsNoOpMacroBasic <- expectWorkspace stNoOpMacroBasic
            wsNoOpMacroBasic.tools.quickPalette.recentCmdKeys `shouldBe` []
            wsNoOpMacroBasic.editor.mobilePane `shouldBe` PaneList
            (stNoOpMacroSlot, _) <- runActionQueue env [PaletteAct (ExecutePaletteMacroSlot emptySlot.slotId)] stReady
            wsNoOpMacroSlot <- expectWorkspace stNoOpMacroSlot
            wsNoOpMacroSlot.tools.quickPalette.recentCmdKeys `shouldBe` []
            wsNoOpMacroSlot.editor.mobilePane `shouldBe` PaneList

        it "renders WAI-ARIA 1.2 combobox/listbox markup, unselected launch triggers, empty-match safety, and custom shortcut/macro items in View.hs" $ do
            authBase <- mkAuthenticatedState
            docA <- mkSampleDocument "m50-p2-view-a" "走れメロス"
            let renderClientHtml :: ClientState -> Text
                renderClientHtml s =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () s (viewClient jaMessages s)))

                namedSlot :: MacroSlot
                namedSlot = MacroSlot
                    { slotId = MacroSlotId "slot-view-test"
                    , name   = "定型挨拶マクロ"
                    , steps  = [MacroInsertText "こんにちは"]
                    }
                stNoDocClosed :: ClientState
                stNoDocClosed = withWs (\ ws -> ws
                    { list   = ws.list { documentSummaries = [toDocumentSummary docA] }
                    , editor = ws.editor { activeEditor = Nothing }
                    }) authBase
                htmlTriggers :: Text
                htmlTriggers = renderClientHtml stNoDocClosed

            -- Unified launcher trigger in header and empty editor (eliminating duplicate Quick Switcher / Command Palette / sidebar triggers)
            Txt.isInfixOf "tt-launcher-trigger-btn" htmlTriggers `shouldBe` True
            Txt.isInfixOf "tt-empty-launcher-btn" htmlTriggers `shouldBe` True
            Txt.isInfixOf "tt-list-quick-switcher-btn" htmlTriggers `shouldBe` False
            Txt.isInfixOf "tt-empty-command-palette-btn" htmlTriggers `shouldBe` False

            -- Quick Switcher modal renders when authenticated even with selectedDocument == Nothing
            let stQuickOpen :: ClientState
                stQuickOpen = withWs (\ ws -> ws
                    { ui    = ws.ui { activeModal = Just ModalCommandPalette }
                    , tools = ws.tools
                        { quickPalette = ws.tools.quickPalette
                        { paletteMode         = PaletteModeQuickSwitcher
                        , paletteActiveIndex  = 0
                        , recentDocIds        = [docA.id]
                        , commandPaletteQuery = ""
                        }
                        }
                    }) stNoDocClosed
                htmlQuick :: Text
                htmlQuick = renderClientHtml stQuickOpen
            Txt.isInfixOf "role=\"combobox\"" htmlQuick `shouldBe` True
            Txt.isInfixOf ("aria-label=\"" <> jaMessages.paletteUi.quickSwitcherPlaceholder <> "\"") htmlQuick `shouldBe` True
            Txt.isInfixOf "aria-expanded=\"true\"" htmlQuick `shouldBe` True
            Txt.isInfixOf "aria-haspopup=\"listbox\"" htmlQuick `shouldBe` True
            Txt.isInfixOf "aria-controls=\"tt-command-palette-listbox\"" htmlQuick `shouldBe` True
            Txt.isInfixOf "aria-activedescendant=\"tt-palette-opt-0\"" htmlQuick `shouldBe` True
            Txt.isInfixOf "id=\"tt-command-palette-listbox\"" htmlQuick `shouldBe` True
            Txt.isInfixOf "role=\"listbox\"" htmlQuick `shouldBe` True
            Txt.isInfixOf "id=\"tt-palette-opt-0\"" htmlQuick `shouldBe` True
            Txt.isInfixOf "role=\"option\"" htmlQuick `shouldBe` True
            Txt.isInfixOf "aria-selected=\"true\"" htmlQuick `shouldBe` True
            Txt.isInfixOf "role=\"status\"" htmlQuick `shouldBe` True
            Txt.isInfixOf "aria-live=\"polite\"" htmlQuick `shouldBe` True
            Txt.isInfixOf "走れメロス" htmlQuick `shouldBe` True
            Txt.isInfixOf jaMessages.paletteUi.badgeRecentItem htmlQuick `shouldBe` True

            -- 0-match query omits aria-activedescendant, marks aria-expanded="false", and retains #tt-command-palette-listbox in DOM
            let stZeroMatch :: ClientState
                stZeroMatch = withWs (\ ws -> ws { tools = ws.tools { quickPalette = ws.tools.quickPalette { commandPaletteQuery = "該当しない文書名xyz" } } }) stQuickOpen
                htmlZero :: Text
                htmlZero = renderClientHtml stZeroMatch
            Txt.isInfixOf "aria-activedescendant=" htmlZero `shouldBe` False
            Txt.isInfixOf "aria-expanded=\"false\"" htmlZero `shouldBe` True
            Txt.isInfixOf "id=\"tt-command-palette-listbox\"" htmlZero `shouldBe` True
            Txt.isInfixOf jaMessages.paletteUi.quickSwitcherEmpty htmlZero `shouldBe` True

            -- Command mode with no doc selected renders aria-disabled="true" on doc-scoped commands
            let stCmdNoDoc :: ClientState
                stCmdNoDoc = withWs (\ ws -> ws
                    { ui    = ws.ui { activeModal = Just ModalCommandPalette }
                    , tools = ws.tools
                        { quickPalette = ws.tools.quickPalette
                        { paletteMode         = PaletteModeCommands
                        , commandPaletteQuery = ""
                        }
                        }
                    }) stNoDocClosed
                htmlCmdNoDoc :: Text
                htmlCmdNoDoc = renderClientHtml stCmdNoDoc
            Txt.isInfixOf "aria-disabled=\"true\"" htmlCmdNoDoc `shouldBe` True

            -- Command mode renders named macro slot item + category badges + keyboard hint
            let stCmdOpen :: ClientState
                stCmdOpen = withWs (\ ws -> ws
                    { ui    = ws.ui { activeModal = Just ModalCommandPalette }
                    , tools = ws.tools
                        { quickPalette = ws.tools.quickPalette
                        { paletteMode         = PaletteModeCommands
                        , commandPaletteQuery = ""
                        }
                        , macroStore   = defaultMacroStore
                        { activeSlotId = namedSlot.slotId
                        , slots        = [namedSlot]
                        }
                        }
                    }) (withEditorDoc docA stNoDocClosed)
                htmlCmd :: Text
                htmlCmd = renderClientHtml stCmdOpen
            Txt.isInfixOf "定型挨拶マクロ" htmlCmd `shouldBe` True
            Txt.isInfixOf "tt-palette-cat-badge" htmlCmd `shouldBe` True
            Txt.isInfixOf jaMessages.paletteUi.cmdPrintDocument htmlCmd `shouldBe` True

            -- Unauthenticated user never renders the palette modal
            let stUnauth :: ClientState
                stUnauth = mkUnauthenticatedState
            Txt.isInfixOf "tt-command-palette" (renderClientHtml stUnauth) `shouldBe` False


    describe "M69 Phase 1: New bundled extensions and customizable Extension Quick Bar" $ do
        it "runs japanese-manuscript-formatter, markdown-table-tools, and markdown-structure-tools through MVU" $ do
            doc <- mkSampleDocument "doc-m69-p1" "M69拡張検証"
            authInit <- mkAuthenticatedState
            (env, _, _) <- mkMockClientEnv (\ _ -> pure (Left "unused"))
            let authBase :: ClientState
                authBase = withEditorDocAndDraft doc
                    (withDraftBody (DocumentBody "地の文。\n「会話！すごい…」\n\n| 項目 | 値 |\n| --- | ---: |\n| 日本語 | 10 |\n\n# 章タイトル\n") (draftFromDocument doc))
                    authInit
                extMs = ExtensionId "japanese-manuscript-formatter"
                extTbl = ExtensionId "markdown-table-tools"
                extStr = ExtensionId "markdown-structure-tools"
            -- All 3 new extensions default to opt-in (disabled)
            wsAuthBase <- expectWorkspace authBase
            Set.member extMs wsAuthBase.tools.extRuntime.enabledExtensions `shouldBe` False
            Set.member extTbl wsAuthBase.tools.extRuntime.enabledExtensions `shouldBe` False
            Set.member extStr wsAuthBase.tools.extRuntime.enabledExtensions `shouldBe` False

            -- Enable all 3 and execute one command from each
            (stAfter, _) <- runActionQueue env
                [ ExtensionAct (ToggleExtensionEnabled extMs)
                , ExtensionAct (ToggleExtensionEnabled extTbl)
                , ExtensionAct (ToggleExtensionEnabled extStr)
                , ExtensionAct (RunExtensionCommand extMs (CommandId "normalize-novel-symbols"))
                , ExtensionAct (RunExtensionCommand extTbl (CommandId "align-tables"))
                , ExtensionAct (RunExtensionCommand extStr (CommandId "shift-headings"))
                ]
                authBase
            let outBody :: Text
                outBody = toText (activeDraftOrEmpty stAfter).body
            outBody `shouldSatisfy` Txt.isInfixOf "「会話！　すごい……」"
            outBody `shouldSatisfy` Txt.isInfixOf "| 日本語 |   10 |"
            outBody `shouldSatisfy` Txt.isInfixOf "## 章タイトル"
            stAfter.device.lastError `shouldBe` Nothing

        it "pins arbitrary non-first extension commands to Quick Bar, reorders across disabled gaps, resets to default, and syncs via IndexedDB & M54" $ do
            doc <- mkSampleDocument "doc-m69-qb" "クイックバー検証"
            authInit <- mkAuthenticatedState
            ownerUid <- maybe (fail "missing user id") pure (currentUserId authInit)
            prefsWrittenRef <- newIORef ([] :: [UserExtensionPrefs])
            (baseEnv, _, _) <- mkMockClientEnv (\ _ -> pure (Left "unused"))
            let recStore :: OfflineStore
                recStore = noopOfflineStore
                    { putUserExtensionPrefs = \ _ p ->
                        modifyIORef' prefsWrittenRef (p :)
                    }
                env :: ClientEnv
                env = baseEnv { offlineStore = recStore }
                authBase :: ClientState
                authBase = withDev (\ d -> d
                    { displaySettings = setDisplayDevice (defaultDeviceLayoutPrefs { extQuickBarMode = ExtQuickBarExpanded }) defaultDisplaySettings
                    }) $ withWs (\ ws -> ws
                        { ui = ws.ui { activeModal = Just (ModalSettings SettingsTabExtensions) }
                        }) (withEditorDoc doc authInit)
                extTrim = ExtensionId "trim-trailing-spaces"
                extMd   = ExtensionId "markdown-formatter"
                extRuby = ExtensionId "ruby-tools"
                cmdTrim = CommandId "trim"
                cmdFmt  = CommandId "format-markdown"
                cmdToc  = CommandId "insert-toc"
                cmdNorm = CommandId "normalize-ruby"

            -- Default mode (Nothing) shows first command per enabled extension (3 items)
            wsField (.tools.extRuntime.pinnedQuickCommands) authBase `shouldBe` Just Nothing
            map (\ (e, c) -> (e.metadata.extensionId, c.commandId)) (effectiveQuickBarCommands authBase)
                `shouldBe` [(extTrim, cmdTrim), (extMd, cmdFmt), (extRuby, cmdNorm)]

            -- Pinning a 2nd command (insert-toc) materializes custom pins and removes take 1 restriction
            (stPinned, _) <- runActionQueue env [ExtensionAct (TogglePinQuickBarCommand extMd cmdToc)] authBase
            wsField (.tools.extRuntime.pinnedQuickCommands) stPinned
                `shouldBe` Just (Just [(extTrim, cmdTrim), (extMd, cmdFmt), (extRuby, cmdNorm), (extMd, cmdToc)])
            let stBarView :: ClientState
                stBarView = withWs (\ ws -> ws { ui = ws.ui { activeModal = Nothing } }) stPinned
                htmlWithBoth :: Text
                htmlWithBoth = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stBarView (viewClient jaMessages stBarView)))
            htmlWithBoth `shouldSatisfy` Txt.isInfixOf "Markdown 書式整形"
            htmlWithBoth `shouldSatisfy` Txt.isInfixOf "目次 (TOC) を生成・更新"

            -- Move insert-toc up once -> swaps with normalize-ruby
            (stMoved, _) <- runActionQueue env [ExtensionAct (MovePinQuickBarCommand extMd cmdToc (-1))] stPinned
            wsField (.tools.extRuntime.pinnedQuickCommands) stMoved
                `shouldBe` Just (Just [(extTrim, cmdTrim), (extMd, cmdFmt), (extMd, cmdToc), (extRuby, cmdNorm)])

            -- Disable markdown-formatter -> hidden from effectiveQuickBarCommands, yet Move up on normalize-ruby skips disabled items without deleting them
            (stSkipDisabled, _) <- runActionQueue env
                [ ExtensionAct (ToggleExtensionEnabled extMd)
                , ExtensionAct (MovePinQuickBarCommand extRuby cmdNorm (-1))
                ]
                stMoved
            wsField (.tools.extRuntime.pinnedQuickCommands) stSkipDisabled
                `shouldBe` Just (Just [(extRuby, cmdNorm), (extMd, cmdFmt), (extMd, cmdToc), (extTrim, cmdTrim)])
            map (\ (e, c) -> (e.metadata.extensionId, c.commandId)) (effectiveQuickBarCommands stSkipDisabled)
                `shouldBe` [(extRuby, cmdNorm), (extTrim, cmdTrim)]

            -- Explicit empty pins (Just []) hides quick bar actions and ResetQuickBarCommands restores Nothing
            (stEmptyQb, _) <- runActionQueue env
                [ ExtensionAct (TogglePinQuickBarCommand extRuby cmdNorm)
                , ExtensionAct (TogglePinQuickBarCommand extTrim cmdTrim)
                ]
                stSkipDisabled
            effectiveQuickBarCommands stEmptyQb `shouldBe` []
            let htmlPanelEmpty :: Text
                htmlPanelEmpty = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stEmptyQb (viewClient jaMessages stEmptyQb)))
            htmlPanelEmpty `shouldSatisfy` Txt.isInfixOf "tt-ext-qb-empty"
            htmlPanelEmpty `shouldSatisfy` Txt.isInfixOf "tt-ext-qb-reset-btn"

            (stReset, _) <- runActionQueue env [ExtensionAct ResetQuickBarCommands] stEmptyQb
            wsField (.tools.extRuntime.pinnedQuickCommands) stReset `shouldBe` Just Nothing

            -- IndexedDB JSON & M54 server payload round-trip
            written <- readIORef prefsWrittenRef
            length written `shouldSatisfy` (>= 4)
            let samplePrefs :: UserExtensionPrefs
                samplePrefs = defaultUserExtensionPrefs
                    { enabledIds          = Set.fromList [extMd, extRuby]
                    , pinnedQuickCommands = Just [(extMd, cmdToc), (extRuby, cmdNorm)]
                    }
                encodedIdb :: Text
                encodedIdb = encodeUserExtensionPrefsJson ownerUid samplePrefs
                wrappedIdb :: Text
                wrappedIdb = "{\"ok\":true,\"prefs\":" <> encodedIdb <> "}"
            case decodeUserExtensionPrefsJson wrappedIdb of
                Right (Just decoded) ->
                    decoded.pinnedQuickCommands `shouldBe` Just [(extMd, cmdToc), (extRuby, cmdNorm)]
                other -> expectationFailure ("Expected decoded pinnedQuickCommands, got: " <> show other)
            let srvPayload :: Prefs.UserPreferencesPayload
                srvPayload = userExtensionPrefsToServerPayload samplePrefs
            srvPayload.quickBarCommands `shouldBe` Just ["markdown-formatter/insert-toc", "ruby-tools/normalize-ruby"]
            let roundTripped :: UserExtensionPrefs
                roundTripped = serverPayloadToUserExtensionPrefs 1 srvPayload Map.empty
            roundTripped.pinnedQuickCommands `shouldBe` Just [(extMd, cmdToc), (extRuby, cmdNorm)]

            -- Fault-isolated decode: corrupted pinnedQuickCommands does not break sibling prefs
            let corruptQbJson :: Text
                corruptQbJson =
                    "{\"ok\":true,\"prefs\":{\"ownerId\":\"user-alice\",\"enabledExtensions\":[\"ruby-tools\"],\"pinnedQuickCommands\":123}}"
            case decodeUserExtensionPrefsJson corruptQbJson of
                Right (Just decCorrupt) -> do
                    decCorrupt.enabledIds `shouldBe` Set.singleton extRuby
                    decCorrupt.pinnedQuickCommands `shouldBe` Nothing
                other -> expectationFailure ("Expected fault-isolated decode, got: " <> show other)


    describe "M69 Phase 2: ExtensionApi v2 (Metadata Sync, Format on Save, Interactive Params, Diagnostics & Quick Fix)" $ do
        it "syncs YAML Frontmatter bidirectionally with draft metadata via RunExtensionCommand" $ do
            doc <- mkSampleDocument "doc-m69-p2-fm" "元のタイトル"
            authBase <- mkAuthenticatedState
            (env, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
                (pure (Right []))
                (pure FilePickCancelled)
            let extStr :: ExtensionId
                extStr = ExtensionId "markdown-structure-tools"
                stBase :: ClientState
                stBase = withWs (\ ws -> ws
                    { tools = ws.tools
                        { extRuntime = ws.tools.extRuntime { enabledExtensions = Set.insert extStr ws.tools.extRuntime.enabledExtensions }
                        }
                    }) $ setActiveDraft
                    EditorDraft
                        { titleInput  = "新タイトル"
                        , body        = DocumentBody "本文です。\n"
                        , format      = doc.format
                        , folderInput = "novels/ch1"
                        , tagsInput   = "小説, 推敲"
                        }
                    (applyDocumentCreated jaMessages (Right doc) authBase)
            -- 1. Metadata -> Frontmatter
            (stWithFm, _) <- runActionQueue env
                [ ExtensionAct (RunExtensionCommand extStr (CommandId "sync-meta-to-frontmatter")) ]
                stBase
            toText (activeDraftOrEmpty stWithFm).body `shouldSatisfy` Txt.isInfixOf "title: \"新タイトル\""
            toText (activeDraftOrEmpty stWithFm).body `shouldSatisfy` Txt.isInfixOf "folder: \"novels/ch1\""
            toText (activeDraftOrEmpty stWithFm).body `shouldSatisfy` Txt.isInfixOf "  - \"小説\""

            -- 2. Frontmatter -> Metadata (updates title/folder/tags in draft and marks draftMetaDirty)
            let editedFmBody :: DocumentBody
                editedFmBody = DocumentBody $ Txt.unlines
                    [ "---"
                    , "title: \"改題後タイトル\""
                    , "folder: \"archive/2026\""
                    , "tags: [\"完稿\", \"公開\"]"
                    , "---"
                    , ""
                    , "本文です。"
                    ]
                stEditedFm :: ClientState
                stEditedFm = setActiveDraft (withDraftBody editedFmBody (activeDraftOrEmpty stWithFm)) stWithFm
            (stSyncedMeta, _) <- runActionQueue env
                [ ExtensionAct (RunExtensionCommand extStr (CommandId "sync-frontmatter-to-meta")) ]
                stEditedFm
            (activeDraftOrEmpty stSyncedMeta).titleInput `shouldBe` "改題後タイトル"
            (activeDraftOrEmpty stSyncedMeta).folderInput `shouldBe` "archive/2026"
            (activeDraftOrEmpty stSyncedMeta).tagsInput `shouldBe` "完稿, 公開"
            isActiveMetaDirty stSyncedMeta `shouldBe` True

        it "executes opt-in Format on Save hooks right before saving, persists saveHookCommands, and handles interactive param prompt modal" $ do
            doc <- mkSampleDocument "doc-m69-p2-save" "保存フックテスト"
            authBase <- mkAuthenticatedState
            ownerUid <- mkSampleUserId "user-alice"
            savedBodiesRef <- newIORef ([] :: [Text])
            (env, _, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodPut, url) | "/api/documents/" `Txt.isPrefixOf` url ->
                        case req.body >>= Aeson.decodeStrict' of
                            Just (updReq :: UpdateDocumentRequest) -> do
                                modifyIORef' savedBodiesRef (<> [toText updReq.body])
                                let savedDoc :: Document
                                    savedDoc = withDocumentSummary
                                        (\ sm -> sm
                                            { revision  = nextRevisionNumber doc.revision
                                            , updatedAt = sampleLaterUtcTime
                                            })
                                        (withDocBody updReq.body doc)
                                pure $ Right $ mkHttpResponse 200 $ encodeStrict savedDoc
                            Nothing -> pure (Right (mkHttpResponse 400 "{}"))
                    _ -> pure (Right (mkHttpResponse 200 "{}"))
                )
                (pure (Right []))
                (pure FilePickCancelled)
            let extTrim :: ExtensionId
                extTrim = ExtensionId "trim-trailing-spaces"
                cmdTrim :: CommandId
                cmdTrim = CommandId "trim"
                extTf :: ExtensionId
                extTf = ExtensionId "text-transform"
                cmdPrefix :: CommandId
                cmdPrefix = CommandId "prefix-suffix-lines"
                stOpen :: ClientState
                stOpen = withWs (\ ws -> ws
                    { tools   = ws.tools
                        { extRuntime = ws.tools.extRuntime { enabledExtensions = Set.insert extTf ws.tools.extRuntime.enabledExtensions }
                        }
                    , account = ws.account
                        { prefsSync = ws.account.prefsSync
                        { prefsLocalLoaded  = True
                        , prefsServerLoaded = True
                        }
                        }
                    }) $ mapActiveEditor
                    (\ ed -> ed
                        { draft     = withDraftBody (DocumentBody "line1   \nline2\t\n") (draftFromDocument doc)
                        , bodyDirty = True
                        })
                    (applyDocumentCreated jaMessages (Right doc) authBase)
            -- Opt in Format on Save hook for trim-trailing-spaces/trim
            (stHookOn, _) <- runActionQueue env [ExtensionAct (ToggleSaveHookCommand extTrim cmdTrim)] stOpen
            wsField (.tools.extRuntime.saveHookCommands) stHookOn `shouldBe` Just [(extTrim, cmdTrim)]

            -- SaveCurrentDocument runs save hook BEFORE sending PUT /api/documents/{id}
            (stAfterSave, _) <- runActionQueue env [DocumentsAct SaveCurrentDocument] stHookOn
            toText (activeDraftOrEmpty stAfterSave).body `shouldBe` "line1\nline2\n"
            savedBodies <- readIORef savedBodiesRef
            savedBodies `shouldBe` ["line1\nline2\n"]

            -- IndexedDB + Server Payload round-trip & fault-isolated decode for saveHookCommands
            let samplePrefs :: UserExtensionPrefs
                samplePrefs = UserExtensionPrefs
                    { enabledIds          = defaultUserExtensionPrefs.enabledIds
                    , commandParams       = defaultUserExtensionPrefs.commandParams
                    , customShortcuts     = defaultUserExtensionPrefs.customShortcuts
                    , keyboardMacros      = defaultUserExtensionPrefs.keyboardMacros
                    , writingGoals        = defaultUserExtensionPrefs.writingGoals
                    , savedSearches       = defaultUserExtensionPrefs.savedSearches
                    , pinnedQuickCommands = defaultUserExtensionPrefs.pinnedQuickCommands
                    , saveHookCommands    = [(extTrim, cmdTrim)]
                    , syncedDisplay       = defaultUserExtensionPrefs.syncedDisplay
                    , prefsVersion        = defaultUserExtensionPrefs.prefsVersion
                    , prefsDirty          = defaultUserExtensionPrefs.prefsDirty
                    , lastSyncedPayload   = defaultUserExtensionPrefs.lastSyncedPayload
                    }
                encIdb :: Text
                encIdb = encodeUserExtensionPrefsJson ownerUid samplePrefs
            case decodeUserExtensionPrefsJson ("{\"ok\":true,\"prefs\":" <> encIdb <> "}") of
                Right (Just dec) -> dec.saveHookCommands `shouldBe` [(extTrim, cmdTrim)]
                other            -> expectationFailure ("Expected decoded saveHookCommands, got: " <> show other)
            case decodeUserExtensionPrefsJson "{\"ok\":true,\"prefs\":{\"ownerId\":\"user-alice\",\"enabledExtensions\":[\"ruby-tools\"],\"saveHookCommands\":999}}" of
                Right (Just decBad) -> decBad.saveHookCommands `shouldBe` []
                other               -> expectationFailure ("Expected fault-isolated saveHookCommands decode, got: " <> show other)

            -- Interactive promptOnRun command opens modal, renders typed inputs, and executes on confirm
            (stPromptOpen, _) <- runActionQueue env [ExtensionAct (RunExtensionCommand extTf cmdPrefix)] stAfterSave
            isJust (extParamPromptMaybe stPromptOpen) `shouldBe` True
            let htmlPrompt :: Text
                htmlPrompt = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stPromptOpen (viewClient jaMessages stPromptOpen)))
            htmlPrompt `shouldSatisfy` Txt.isInfixOf "tt-modal-scrim"
            htmlPrompt `shouldSatisfy` Txt.isInfixOf "tt-modal-card tt-ext-param-modal"
            htmlPrompt `shouldSatisfy` Txt.isInfixOf "data-modal-close=\"true\""
            (stPromptDone, _) <- runActionQueue env
                [ ExtensionAct (UpdateExtensionParamPromptValue "prefix" "> ")
                , ExtensionAct (UpdateExtensionParamPromptValue "suffix" "!")
                , ExtensionAct ConfirmExtensionParamPrompt
                ]
                stPromptOpen
            extParamPromptMaybe stPromptDone `shouldBe` Nothing
            toText (activeDraftOrEmpty stPromptDone).body `shouldBe` "> line1!\n> line2!\n"

            -- Sanitization of free-text (>1024 / NUL) and Int bounds in extensionParams prevents HTTP 400 sync errors
            let extLint :: ExtensionId
                extLint = ExtensionId "japanese-prose-lint"
                cmdLint :: CommandId
                cmdLint = CommandId "lint-japanese-prose"
            (stSanitizedParams, _) <- runActionQueue env
                [ ExtensionAct (UpdateExtensionParam extLint cmdLint "max_sentence_chars" "99999")
                , ExtensionAct (UpdateExtensionParam extLint cmdLint "custom_ng_words" ("foo\0bar" <> Txt.replicate 1100 "x"))
                ]
                stPromptDone
            wsSanitizedParams <- expectWorkspace stSanitizedParams
            let lintParamMap :: Map.Map Text Text
                lintParamMap = Map.findWithDefault Map.empty (extLint, cmdLint) wsSanitizedParams.tools.extRuntime.extensionParams
            Map.lookup "max_sentence_chars" lintParamMap `shouldBe` Just "500"
            fmap Txt.length (Map.lookup "custom_ng_words" lintParamMap) `shouldBe` Just 1024
            fmap (Txt.any (== '\0')) (Map.lookup "custom_ng_words" lintParamMap) `shouldBe` Just False

        it "runs japanese-prose-lint diagnostics, renders lint panel, dispatches squiggles & jump, and applies single/all Quick Fixes" $ do
            doc <- mkSampleDocument "doc-m69-p2-lint" "校正テスト"
            authBase <- mkAuthenticatedState
            (env, _, editorCmdsRef, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
                (pure (Right []))
                (pure FilePickCancelled)
            let extLint :: ExtensionId
                extLint = ExtensionId "japanese-prose-lint"
                cmdLint :: CommandId
                cmdLint = CommandId "lint-japanese-prose"
                stLintBase :: ClientState
                stLintBase = withWs (\ ws -> ws
                    { tools = ws.tools
                        { extRuntime = ws.tools.extRuntime { enabledExtensions = Set.insert extLint ws.tools.extRuntime.enabledExtensions }
                        }
                    }) $ setActiveDraft
                    (withDraftBody (DocumentBody "見れるし食べれない。できるし、できるし、出来る。\n") (draftFromDocument doc))
                    (applyDocumentCreated jaMessages (Right doc) authBase)
            -- Run lint command -> populates diagnostics, opens Inspector on Diagnostics tab, dispatches CmdSetDiagnostics with active locale
            (stLinted, _) <- runActionQueue env [ExtensionAct (RunExtensionCommand extLint cmdLint)] stLintBase
            wsLinted <- expectWorkspace stLinted
            wsLinted.ui.inspectorTab `shouldBe` Just InspectorDiagnostics
            length wsLinted.tools.extRuntime.lintDiagnostics `shouldBe` 3
            cmdsAfterLint <- readIORef editorCmdsRef
            any (\case CmdSetDiagnostics ResolvedLocaleJa ds -> length ds == 3; _ -> False) cmdsAfterLint `shouldBe` True

            -- Runtime UI locale switch while lintDiagnostics is non-empty re-emits CmdSetDiagnostics in the new locale
            writeIORef editorCmdsRef []
            (stLintedEn, _) <- runActionQueue env [DisplayAct (SetUiLocale LocaleEn)] stLinted
            wsLintedEn <- expectWorkspace stLintedEn
            cmdsAfterLocaleSwitch <- readIORef editorCmdsRef
            any (\case CmdSetDiagnostics ResolvedLocaleEn ds -> length ds == 3; _ -> False) cmdsAfterLocaleSwitch `shouldBe` True
            encodeEditorCommandJson (CmdSetDiagnostics ResolvedLocaleEn wsLintedEn.tools.extRuntime.lintDiagnostics)
                `shouldSatisfy` Txt.isInfixOf "ra-nuki"

            -- View renders lint panel & statusbar counter & Quick Fix buttons
            let htmlLint :: Text
                htmlLint = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stLinted (viewClient jaMessages stLinted)))
            htmlLint `shouldSatisfy` Txt.isInfixOf "tt-lint-panel"
            htmlLint `shouldSatisfy` Txt.isInfixOf "tt-lint-quickfix-btn"
            htmlLint `shouldSatisfy` Txt.isInfixOf "tt-lint-fix-all-btn"
            htmlLint `shouldSatisfy` Txt.isInfixOf "tt-lint-status-btn"

            -- JumpToDiagnostic switches out of ModePreview into ModeEdit and dispatches CmdSelectUtf16Range
            writeIORef editorCmdsRef []
            (stJumped, _) <- runActionQueue env [ExtensionAct (JumpToDiagnostic 0)] (withWs (\ ws -> ws { editor = ws.editor { editorViewMode = ModePreview } }) stLinted)
            wsField (.editor.editorViewMode) stJumped `shouldBe` Just ModeEdit
            (activeEditorStatsOrEmpty stJumped).selectionStart `shouldBe` 0
            (activeEditorStatsOrEmpty stJumped).selectionEnd `shouldBe` 3
            cmdsJump <- readIORef editorCmdsRef
            any (\case CmdSelectUtf16Range 0 3 _ -> True; _ -> False) cmdsJump `shouldBe` True

            -- Body edit invalidates stale lintDiagnostics and prevents Quick Fix offset corruption
            writeIORef editorCmdsRef []
            let editedBody :: Text
                editedBody = "あああ見れるし食べれない。できるし、できるし、出来る。\n"
            (stAfterEdit, _) <- runActionQueue env
                [ EditorAct (EditorEventReceived (EvtBodyChanged editedBody (computeTextStats editedBody) (Just (toText doc.id)) (Just stLinted.device.editorSyncVersion)))
                , ExtensionAct (ApplyDiagnosticQuickFix 0)
                ]
                stLinted
            wsField (.tools.extRuntime.lintDiagnostics) stAfterEdit `shouldBe` Just []
            toText (activeDraftOrEmpty stAfterEdit).body `shouldBe` editedBody
            cmdsEditClear <- readIORef editorCmdsRef
            any (\case CmdSetDiagnostics _ [] -> True; _ -> False) cmdsEditClear `shouldBe` True

            -- ToggleLintPanel closes SettingsTabExtensions when opening Inspector Diagnostics tab
            (stLintPanelToggled, _) <- runActionQueue env [ExtensionAct ToggleLintPanel] (withWs (\ ws -> ws { ui = ws.ui { inspectorTab = Nothing, activeModal = Just (ModalSettings SettingsTabExtensions) } }) stLinted)
            wsField (.ui.inspectorTab) stLintPanelToggled `shouldBe` Just (Just InspectorDiagnostics)
            settingsModalTabMaybe stLintPanelToggled `shouldBe` Nothing

            -- Single Quick Fix replaces first ranuki and automatically re-runs lint (remaining 2 diagnostics!)
            (stFixedOne, _) <- runActionQueue env [ExtensionAct (ApplyDiagnosticQuickFix 0)] stJumped
            toText (activeDraftOrEmpty stFixedOne).body `shouldBe` "見られるし食べれない。できるし、できるし、出来る。\n"
            wsField (length . (.tools.extRuntime.lintDiagnostics)) stFixedOne `shouldBe` Just 2

            -- Apply All Quick Fixes fixes remaining 2 items and re-runs lint -> 0 diagnostics!
            (stFixedAll, _) <- runActionQueue env [ExtensionAct ApplyAllDiagnosticQuickFixes] stFixedOne
            toText (activeDraftOrEmpty stFixedAll).body `shouldBe` "見られるし食べられない。できるし、できるし、できる。\n"
            wsField (.tools.extRuntime.lintDiagnostics) stFixedAll `shouldBe` Just []

            -- ClearLintDiagnostics closes diagnostics inspector tab and sends CmdSetDiagnostics []
            writeIORef editorCmdsRef []
            (stCleared, _) <- runActionQueue env [ExtensionAct ClearLintDiagnostics] stLinted
            wsCleared <- expectWorkspace stCleared
            wsCleared.tools.extRuntime.lintDiagnostics `shouldBe` []
            wsCleared.ui.inspectorTab `shouldBe` Nothing
            cmdsClear <- readIORef editorCmdsRef
            any (\case CmdSetDiagnostics _ [] -> True; _ -> False) cmdsClear `shouldBe` True


    describe "M69 Phase 3: Macro Manager Enhancements, TargetMacroSlot, Snapshots & Shortcut Filtering" $ do
        it "supports full macro step operations, Japanese labels, search/replace/params snapshots, and backward-compatible JSON" $ do
            let snap :: MacroSearchSnapshot
                snap = MacroSearchSnapshot
                    { query         = "旧表記"
                    , caseSensitive = True
                    , wholeWord     = False
                    , useRegex      = False
                    }
                extParamsMap :: Map.Map Text Text
                extParamsMap = Map.fromList [("prefix", ">> "), ("suffix", " <<")]
                stepsAll :: [MacroStep]
                stepsAll =
                    [ MacroInsertText "冒頭"
                    , MacroEditorCmd "moveLineUp"
                    , MacroEditorCmd "moveLineDown"
                    , MacroEditorCmd "copyLineUp"
                    , MacroEditorCmd "copyLineDown"
                    , MacroSearchMove True (Just snap)
                    , MacroSearchReplace snap "新表記" False
                    , MacroSearchReplace snap "全置換" True
                    , MacroExtensionCmd (ExtensionId "text-transform") (CommandId "wrap-lines") (Just extParamsMap)
                    ]
                store0 :: MacroStore
                store0 = upsertRecordedMacro quickSlotId "クイックスロット" stepsAll defaultMacroStore
                encoded :: Aeson.Value
                encoded = encodeMacroStoreValue store0
                decoded :: MacroStore
                decoded = parseMacroStoreValue (Just encoded)
            decoded `shouldBe` store0

            -- Japanese step labels cover line move/copy, search snapshot, replace, and extension params
            formatMacroStepJapanese (MacroEditorCmd "moveLineUp") `shouldBe` "行を上へ移動"
            formatMacroStepJapanese (MacroEditorCmd "moveLineDown") `shouldBe` "行を下へ移動"
            formatMacroStepJapanese (MacroEditorCmd "copyLineUp") `shouldBe` "行を上へ複製"
            formatMacroStepJapanese (MacroEditorCmd "copyLineDown") `shouldBe` "行を下へ複製"
            formatMacroStepJapanese (MacroSearchMove True (Just snap)) `shouldSatisfy` Txt.isInfixOf "旧表記"
            formatMacroStepJapanese (MacroSearchReplace snap "新表記" False) `shouldSatisfy` Txt.isInfixOf "新表記"
            formatMacroStepJapanese (MacroSearchReplace snap "全置換" True) `shouldSatisfy` Txt.isInfixOf "全置換"
            formatMacroStepJapanese (MacroExtensionCmd (ExtensionId "text-transform") (CommandId "wrap-lines") (Just extParamsMap))
                `shouldSatisfy` Txt.isInfixOf "prefix=>> "

            -- Slot duplicate, step move up/down, and step delete
            (dupSlot, storeDup) <- expectRight (duplicateMacroSlot quickSlotId "クイックスロット" " (コピー)" store0)
            dupSlot.name `shouldBe` "クイックスロット (コピー)"
            dupSlot.steps `shouldBe` stepsAll
            storeDup.activeSlotId `shouldBe` dupSlot.slotId

            let storeMoved :: MacroStore
                storeMoved = moveMacroStep dupSlot.slotId 0 1 storeDup
            fmap (take 2 . (.steps)) (findMacroSlot dupSlot.slotId storeMoved)
                `shouldBe` Just [MacroEditorCmd "moveLineUp", MacroInsertText "冒頭"]

            let storeDelStep :: MacroStore
                storeDelStep = deleteMacroStepAt dupSlot.slotId 0 storeMoved
            fmap (length . (.steps)) (findMacroSlot dupSlot.slotId storeDelStep)
                `shouldBe` Just (length stepsAll - 1)

        it "supports TargetMacroSlot, 8 new optional-default builtins, reverse lookup, and PrefsTransfer/OfflineSync roundtrip" $ do
            let optBuiltins :: [ShortcutId]
                optBuiltins =
                    [ ScNewDocument
                    , ScDiffBeforeSave
                    , ScFoldAll
                    , ScUnfoldAll
                    , ScToggleVerticalPreview
                    , ScToggleSidebar
                    , ScToggleHistory
                    , ScToggleMetadata
                    ]
                knownExts :: Set.Set (ExtensionId, CommandId)
                knownExts = Set.singleton (ExtensionId "ruby-tools", CommandId "strip-ruby")
                slotTarget :: ShortcutTarget
                slotTarget = TargetMacroSlot (MacroSlotId "slot-1")
                chordF8 :: KeyChord
                chordF8 = KeyChord False False False (KeyFunction 8)
                chordNewDoc :: KeyChord
                chordNewDoc = KeyChord True True False (KeyLetter 'N')

            not (any (hasDefaultShortcut PlatformStandard) optBuiltins) `shouldBe` True
            all (null . defaultKeyChords PlatformStandard) optBuiltins `shouldBe` True
            encodeShortcutTarget slotTarget `shouldBe` "macro:slot-1"
            parseShortcutTarget "macro:slot-1" `shouldBe` Just slotTarget
            parseShortcutTarget "macro:" `shouldBe` Nothing

            -- Assign TargetMacroSlot and optional-default builtin, then verify reverse lookup and sync payload
            let m1 :: CustomShortcutMap
                m1 = applyShortcutOverride PlatformStandard Map.empty knownExts slotTarget (OverrideChord chordF8)
                m2 :: CustomShortcutMap
                m2 = applyShortcutOverride PlatformStandard m1 knownExts (TargetBuiltin ScNewDocument) (OverrideChord chordNewDoc)
            effectiveKeyChords PlatformStandard m2 slotTarget `shouldBe` [chordF8]
            effectiveKeyChords PlatformStandard m2 (TargetBuiltin ScNewDocument) `shouldBe` [chordNewDoc]
            findTargetsByChord PlatformStandard m2 knownExts [MacroSlotId "slot-1"] chordF8 `shouldBe` [slotTarget]
            findTargetsByChord PlatformStandard m2 knownExts [MacroSlotId "slot-1"] chordNewDoc `shouldBe` [TargetBuiltin ScNewDocument]

            -- Disabling optional-default builtin or macro target deletes entry cleanly instead of storing OverrideDisabled
            let mCleared :: CustomShortcutMap
                mCleared = applyShortcutOverride PlatformStandard m2 knownExts (TargetBuiltin ScNewDocument) OverrideDisabled
            Map.lookup (TargetBuiltin ScNewDocument) mCleared `shouldBe` Nothing

            -- Sync payload includes macro slot only when passed in active macroSlotIds
            let syncWithMacro :: [ShortcutSyncBinding]
                syncWithMacro = fst (buildShortcutSyncEntriesWithMacros PlatformStandard m2 [(ExtensionId "ruby-tools", CommandId "strip-ruby", False)] [MacroSlotId "slot-1"])
                syncWithoutMacro :: [ShortcutSyncBinding]
                syncWithoutMacro = fst (buildShortcutSyncEntries PlatformStandard m2 [(ExtensionId "ruby-tools", CommandId "strip-ruby", False)])
            any (\ b -> b.actionTarget == "macro:slot-1" && b.chord == "F8") syncWithMacro `shouldBe` True
            any (\ b -> b.actionTarget == "macro:slot-1") syncWithoutMacro `shouldBe` False

            -- OfflineSync UserExtensionPrefs & PrefsTransfer JSON preserve TargetMacroSlot and new builtins
            uid <- mkSampleUserId "user-m69p3-prefs"
            let prefs :: UserExtensionPrefs
                prefs = defaultUserExtensionPrefs
                    { enabledIds      = defaultUserExtensionPrefs.enabledIds
                    , customShortcuts = m2
                    }
                wrappedPrefsJson :: Text
                wrappedPrefsJson = "{\"ok\":true,\"prefs\":" <> encodeUserExtensionPrefsJson uid prefs <> "}"
            mDecodedPrefs <- expectRight (decodeUserExtensionPrefsJson wrappedPrefsJson)
            fmap (.customShortcuts) mDecodedPrefs `shouldBe` Just m2
            let scExportSpec :: ExportSpec
                scExportSpec = buildShortcutsExportSpec sampleUtcTime m2
            parsedSc <- expectRight (parseShortcutsImportJson PlatformStandard knownExts scExportSpec.content)
            parsedSc.importedShortcuts `shouldBe` m2

        it "renders >8 macro steps in Japanese, enforces 2-step delete with shortcut cleanup, replays param snapshots, and handles replay cancel" $ do
            doc <- mkSampleDocument "doc-m69p3-macro" "マクロ強化テスト"
            let docWithBody :: Document
                docWithBody = withDocBody (DocumentBody "hello") doc
            authBase <- mkAuthenticatedState
            (env, _, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
                (pure (Right []))
                (pure FilePickCancelled)
            let tenSteps :: [MacroStep]
                tenSteps =
                    [ MacroInsertText ("s" <> Txt.pack (show i))
                    | i <- [1 .. 10 :: Int]
                    ]
                store0 :: MacroStore
                store0 = case saveMacroAsNewSlot "長大マクロ" tenSteps defaultMacroStore of
                    Right (_, s) -> s
                    Left _       -> defaultMacroStore
                namedSlotId :: MacroSlotId
                namedSlotId = store0.activeSlotId
                macroChord :: KeyChord
                macroChord = KeyChord False False False (KeyFunction 9)
                st0 :: ClientState
                st0 = withWs (\ ws -> ws
                    { ui    = ws.ui { activeModal = Just ModalMacroManager }
                    , tools = ws.tools
                        { macroStore      = store0
                        , customShortcuts = Map.singleton (TargetMacroSlot namedSlotId) (OverrideChord macroChord)
                        , extRuntime      = ws.tools.extRuntime
                        { enabledExtensions = Set.singleton (ExtensionId "text-transform")
                        , extensionParams   = Map.singleton (ExtensionId "text-transform", CommandId "prefix-suffix-lines") (Map.fromList [("prefix", "【"), ("suffix", "】"), ("skip_blank", "true")])
                        }
                        }
                    }) (withEditorDoc docWithBody authBase)
                renderHtml :: ClientState -> Text
                renderHtml s = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () s (viewClient jaMessages s)))

            -- All 10 steps rendered (no +N truncation), bound shortcut kbd shown on slot card
            let htmlMgr :: Text
                htmlMgr = renderHtml st0
            Txt.isInfixOf "tt-macro-step-list" htmlMgr `shouldBe` True
            Txt.isInfixOf "文字入力「s10」" htmlMgr `shouldBe` True
            Txt.isInfixOf "tt-macro-step-more" htmlMgr `shouldBe` False
            Txt.isInfixOf "tt-macro-slot-kbd" htmlMgr `shouldBe` True
            Txt.isInfixOf "F9" htmlMgr `shouldBe` True

            -- Step reorder & delete actions mutate store
            (stMoved, _) <- runActionQueue env [MacroAct (MoveMacroStep namedSlotId 0 1)] st0
            wsMoved <- expectWorkspace stMoved
            fmap (take 2 . (.steps)) (findMacroSlot namedSlotId wsMoved.tools.macroStore)
                `shouldBe` Just [MacroInsertText "s2", MacroInsertText "s1"]
            (stStepDel, _) <- runActionQueue env [MacroAct (DeleteMacroStep namedSlotId 0)] stMoved
            wsStepDel <- expectWorkspace stStepDel
            fmap (length . (.steps)) (findMacroSlot namedSlotId wsStepDel.tools.macroStore) `shouldBe` Just 9

            -- Slot duplicate creates a new slot
            (stDup, _) <- runActionQueue env [MacroAct (DuplicateMacroSlot namedSlotId)] stStepDel
            wsField (length . (.tools.macroStore.slots)) stDup `shouldBe` Just 2

            -- 2-step delete confirm: Request -> shows banner -> Cancel clears -> Request -> Delete removes slot AND TargetMacroSlot shortcut
            (stAskDel, _) <- runActionQueue env [MacroAct (RequestDeleteMacroSlot namedSlotId)] stDup
            wsField (.tools.macroUiState.confirmDeleteSlotId) stAskDel `shouldBe` Just (Just namedSlotId)
            Txt.isInfixOf "tt-macro-delete-confirm" (renderHtml stAskDel) `shouldBe` True
            (stCancelDel, _) <- runActionQueue env [MacroAct CancelDeleteMacroSlot] stAskDel
            wsField (.tools.macroUiState.confirmDeleteSlotId) stCancelDel `shouldBe` Just Nothing
            (stDeleted, _) <- runActionQueue env [MacroAct (RequestDeleteMacroSlot namedSlotId), MacroAct (DeleteMacroSlot namedSlotId)] stCancelDel
            wsDeleted <- expectWorkspace stDeleted
            findMacroSlot namedSlotId wsDeleted.tools.macroStore `shouldBe` Nothing
            Map.lookup (TargetMacroSlot namedSlotId) wsDeleted.tools.customShortcuts `shouldBe` Nothing

            -- Direct macro slot shortcut triggers CmdMacroPlay for that slot
            writeIORef cmdRef []
            (stSlotPlay, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtMacroPlaySlotShortcut namedSlotId))] st0
            wsField (.tools.macroUiState.activeReplayId) stSlotPlay `shouldBe` Just (Just 1)
            cmdsSlotPlay <- readIORef cmdRef
            any (\case CmdMacroPlay req -> req.slotId == namedSlotId; _ -> False) cmdsSlotPlay `shouldBe` True
            -- Status bar shows replaying pill & CancelMacroReplay sends CmdMacroCancelReplay
            Txt.isInfixOf "tt-macro-replaying-pill" (renderHtml stSlotPlay) `shouldBe` True
            writeIORef cmdRef []
            (stCancelled, _) <- runActionQueue env [MacroAct CancelMacroReplay] stSlotPlay
            wsField (.tools.macroUiState.activeReplayId) stCancelled `shouldBe` Just Nothing
            cmdsCancel <- readIORef cmdRef
            elem CmdMacroCancelReplay cmdsCancel `shouldBe` True

            -- Recording extension command snapshots active params, and replay uses snapshot even if live params change
            writeIORef cmdRef []
            let stRecording :: ClientState
                stRecording = withWs (\ ws -> ws
                    { ui    = ws.ui { activeModal = Nothing }
                    , tools = ws.tools { macroUiState = emptyMacroUiState { recording = True, activeRecordId = Just 1 } }
                    }) st0
            (stRecExt, _) <- runActionQueue env
                [ ExtensionAct (RunExtensionCommand (ExtensionId "text-transform") (CommandId "prefix-suffix-lines"))
                , ExtensionAct ConfirmExtensionParamPrompt
                ]
                stRecording
            cmdsRecExt <- readIORef cmdRef
            let expectedSnap :: Map.Map Text Text
                expectedSnap = Map.fromList [("prefix", "【"), ("suffix", "】"), ("skip_blank", "true")]
            elem (CmdMacroAppendStep (MacroExtensionCmd (ExtensionId "text-transform") (CommandId "prefix-suffix-lines") (Just expectedSnap))) cmdsRecExt
                `shouldBe` True
            -- Change live params to different markers, then replay with recorded snapshot -> must use 【】!
            let stChangedLiveParams :: ClientState
                stChangedLiveParams = withWs (\ ws -> ws
                    { tools = ws.tools
                        { extRuntime   = ws.tools.extRuntime { extensionParams = Map.singleton (ExtensionId "text-transform", CommandId "prefix-suffix-lines") (Map.fromList [("prefix", "("), ("suffix", ")"), ("skip_blank", "true")]) }
                        , macroUiState = emptyMacroUiState { activeReplayId = Just 5 }
                        }
                    }) stRecExt
            writeIORef cmdRef []
            (_, _) <- runActionQueue env
                [ EditorAct (EditorEventReceived (EvtMacroReplayNeedExtension 5 (ExtensionId "text-transform") (CommandId "prefix-suffix-lines") (Just expectedSnap) "line" 0 0)) ]
                stChangedLiveParams
            cmdsSnapReplay <- readIORef cmdRef
            elem (CmdMacroReplayExtResult (MacroReplayExtResult 5 True (Just "【line】") Nothing Nothing)) cmdsSnapReplay
                `shouldBe` True

        it "filters shortcuts modal by query, modified-only, reverse lookup, dispatches new builtin shortcuts, and unlocks narrow-touch external keyboard" $ do
            doc <- mkSampleDocument "doc-m69p3-sc" "ショートカット強化"
            authBase <- mkAuthenticatedState
            (env, _, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
                (pure (Right []))
                (pure FilePickCancelled)
            let macroSlot :: MacroSlot
                macroSlot = MacroSlot (MacroSlotId "slot-a") "定型署名" [MacroInsertText "-- end"]
                macroStore1 :: MacroStore
                macroStore1 = defaultMacroStore { slots = [macroSlot], activeSlotId = macroSlot.slotId }
                customMap :: CustomShortcutMap
                customMap = Map.fromList
                    [ (TargetBuiltin ScToggleSidebar, OverrideChord (KeyChord True True False (KeyLetter 'B')))
                    , (TargetMacroSlot macroSlot.slotId, OverrideChord (KeyChord False False False (KeyFunction 8)))
                    ]
                stModal :: ClientState
                stModal = withWs (\ ws -> ws
                    { ui    = ws.ui { activeModal = Just (ModalSettings SettingsTabShortcuts) }
                    , tools = ws.tools
                        { macroStore      = macroStore1
                        , customShortcuts = customMap
                        }
                    }) (withEditorDoc doc authBase)
                renderHtml :: ClientState -> Text
                renderHtml s = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () s (viewClient jaMessages s)))

            -- Search filter narrows rows; unmatched search shows empty filter notice
            (stSearch, _) <- runActionQueue env [ShortcutEditorAct (OpUpdateSearchQuery "サイドバー")] stModal
            let htmlSearch :: Text
                htmlSearch = renderHtml stSearch
            Txt.isInfixOf "data-shortcut-target=\"builtin:toggle_sidebar\"" htmlSearch `shouldBe` True
            Txt.isInfixOf "data-shortcut-target=\"builtin:bold\"" htmlSearch `shouldBe` False

            (stEmptySearch, _) <- runActionQueue env [ShortcutEditorAct (OpUpdateSearchQuery "存在しないショートカットxyz")] stModal
            Txt.isInfixOf "tt-shortcuts-empty-filter" (renderHtml stEmptySearch) `shouldBe` True

            -- Modified-only filter shows customized builtin and bound macro slot, hides unmodified defaults
            (stModOnly, _) <- runActionQueue env [ShortcutEditorAct OpToggleModifiedOnly] stModal
            let htmlMod :: Text
                htmlMod = renderHtml stModOnly
            Txt.isInfixOf "data-shortcut-target=\"builtin:toggle_sidebar\"" htmlMod `shouldBe` True
            Txt.isInfixOf "data-shortcut-target=\"macro:slot-a\"" htmlMod `shouldBe` True
            Txt.isInfixOf "data-shortcut-target=\"builtin:bold\"" htmlMod `shouldBe` False

            -- Reverse lookup captures chord, filters to matching target, and clears cleanly
            writeIORef cmdRef []
            (stRevWait, _) <- runActionQueue env [ShortcutEditorAct OpToggleReverseLookup] stModal
            wsField (.tools.shortcutEditor.reverseLookupActive) stRevWait `shouldBe` Just True
            cmdsRevOn <- readIORef cmdRef
            elem (CmdSetShortcutRecording True) cmdsRevOn `shouldBe` True
            writeIORef cmdRef []
            (stRevHit, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtShortcutKeyRecorded "F8"))] stRevWait
            wsRevHit <- expectWorkspace stRevHit
            wsRevHit.tools.shortcutEditor.reverseLookupActive `shouldBe` False
            wsRevHit.tools.shortcutEditor.reverseLookupChord `shouldBe` Just (KeyChord False False False (KeyFunction 8))
            let htmlRev :: Text
                htmlRev = renderHtml stRevHit
            Txt.isInfixOf "tt-shortcuts-reverse-banner" htmlRev `shouldBe` True
            Txt.isInfixOf "data-shortcut-target=\"macro:slot-a\"" htmlRev `shouldBe` True
            Txt.isInfixOf "data-shortcut-target=\"builtin:save\"" htmlRev `shouldBe` False
            (stRevClear, _) <- runActionQueue env [ShortcutEditorAct OpClearReverseLookup] stRevHit
            wsField (.tools.shortcutEditor.reverseLookupChord) stRevClear `shouldBe` Just Nothing

            -- Narrow touch hides edit toggle by default but shows opt-in button; opt-in & hardware detect unlock editing
            let stTouch :: ClientState
                stTouch = withDev (\ d -> d { isNarrowViewport = True, hasCoarsePointer = True }) stModal
                htmlTouchBefore :: Text
                htmlTouchBefore = renderHtml stTouch
            Txt.isInfixOf "tt-shortcuts-ext-kbd-enable" htmlTouchBefore `shouldBe` True
            Txt.isInfixOf "tt-shortcuts-edit-toggle" htmlTouchBefore `shouldBe` False

            (stTouchOptIn, _) <- runActionQueue env [ShortcutEditorAct OpEnableTouchKeyboardCustomize] stTouch
            stTouchOptIn.device.hasExternalKeyboard `shouldBe` True
            wsField (.tools.shortcutEditor.isEditMode) stTouchOptIn `shouldBe` Just True
            Txt.isInfixOf "tt-shortcuts-edit-toggle" (renderHtml stTouchOptIn) `shouldBe` True

            (stTouchHwDetect, _) <- runActionQueue env [EditorAct (EditorEventReceived EvtHardwareKeyboardDetected)] stTouch
            stTouchHwDetect.device.hasExternalKeyboard `shouldBe` True
            Txt.isInfixOf "tt-shortcuts-edit-toggle" (renderHtml stTouchHwDetect) `shouldBe` True

            -- New builtin shortcut events dispatch properly
            let stEditor :: ClientState
                stEditor = withWs (\ ws -> ws { ui = ws.ui { activeModal = Nothing } }) stModal
            (stSide, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtBuiltinShortcut ScToggleSidebar))] stEditor
            stSide.device.displaySettings.device.sidebarCollapsed `shouldBe` True
            (stMeta, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtBuiltinShortcut ScToggleMetadata))] stEditor
            wsField (.ui.inspectorTab) stMeta `shouldBe` Just (Just InspectorOrganize)
            (stVert, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtBuiltinShortcut ScToggleVerticalPreview))] stEditor
            stVert.device.displaySettings.synced.previewWritingDirection `shouldBe` WritingVertical
            writeIORef cmdRef []
            (_, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtBuiltinShortcut ScFoldAll)), EditorAct (EditorEventReceived (EvtBuiltinShortcut ScUnfoldAll))] stEditor
            cmdsFold <- readIORef cmdRef
            elem CmdFoldAll cmdsFold `shouldBe` True
            elem CmdUnfoldAll cmdsFold `shouldBe` True

            -- Command palette displays custom shortcut badge for bound macro slot & newly bound builtin
            let stPal :: ClientState
                stPal = withWs (\ ws -> ws { ui = ws.ui { activeModal = Just ModalCommandPalette } }) stEditor
                htmlPal :: Text
                htmlPal = renderHtml stPal
            Txt.isInfixOf "<kbd class=\"tt-kbd\">F8</kbd>" htmlPal `shouldBe` True
            Txt.isInfixOf "<kbd class=\"tt-kbd\">Ctrl+Alt+B</kbd>" htmlPal `shouldBe` True

