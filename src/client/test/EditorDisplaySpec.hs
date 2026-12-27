{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE LambdaCase            #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | エディタ連携・カーソル復元・執筆統計・折りたたみ・アウトライン・表示設定・モバイル UX・i18n テスト。
module EditorDisplaySpec
    ( spec
    ) where

import           Control.Monad                        (forM_)
import qualified Data.Aeson                           as Aeson
import qualified Data.ByteString.Lazy                 as LazyBS
import           Data.IORef
    ( atomicModifyIORef'
    , modifyIORef'
    , newIORef
    , readIORef
    , writeIORef
    )
import           Data.List.NonEmpty                   (NonEmpty(..))
import qualified Data.List.NonEmpty                   as NE
import qualified Data.Map.Strict                      as Map
import qualified Data.Set                             as Set
import           Data.Text                            (Text)
import qualified Data.Text                            as Txt
import qualified Data.Text.Encoding                   as TxtEnc
import           Data.Time.Clock                      (UTCTime(..), addUTCTime)
import           Miso.Html.Render                     (toHtmlWith)
import           Miso.String                          (fromMisoString)
import           TamaTsuzura.Client.Api
    ( ApiClientError(..)
    , HttpMethod(..)
    , HttpRequest(..)
    , buildListTagsRequestWithStatus
    , defaultApiBaseUrl
    , mkHttpResponse
    )
import           TamaTsuzura.Client.App
    ( BackupZipModalState(..)
    , ClientAction(..)
    , ClientEnv(..)
    , ClientState(..)
    , EditorDraft(..)
    , EditorViewMode(..)
    , FilterState(..)
    , InspectorTab(..)
    , MobilePane(..)
    , NoticePersistence(..)
    , NoticeTimerClient(..)
    , RevisionDetailTab(..)
    , RevisionHistoryState(..)
    , SearchPanelState(..)
    , SettingsTab(..)
    , StatusNotice(..)
    , applyDocumentCreated
    , applyDocumentLoaded
    , applyExtensionCommand
    , buildEditorSyncPayload
    , buildEditorSyncPayloadForOpen
    , buildEditorSyncPayloadForOpenWithResume
    , defaultFilterState
    , defaultNoticeAutoDismissMs
    , dismissNotice
    , expireNoticeIfMatches
    , setAutoDismissNotice
    , setNoticePaused
    , setStickyNotice
    , statusNoticeMessage
    , draftFromDocument
    , emptyRevisionHistoryState
    , emptySearchPanelState
    , initialClientState
    , lookupClampedCursorPosition
    , shouldAutoFocusEditorOnOpen
    , shouldAutoFocusModalInput
    , defaultPreviewRenderLimit
    , resolveDocumentViewMode
    , mergeLoadedDocViewModes
    , resolveStateLocale
    , resolveStateMessages
    , PreviewCacheState(..)
    , OutlineEntry(..)
    , OutlineState(..)
    , BulkTrashState(..)
    , ActiveBatchJob(..)
    , BulkTrashJobState(..)
    , NoticeTag
    , ReqSeq(..)
    , SessionSeq(..)
    , UserPrefsMutationTag
    , mkReqSeq
    , mkSessionSeq
    , nextReqSeq
    , WritingStatsState(..)
    , setWritingGoals
    , PrefsSyncState(..)
    , RoutingState(..)
    , QuickPaletteState(..)
    , ExportModalAction(..)
    , MacroAction(..)
    , BackupZipAction(..)
    , DraftCenterMergeAction(..)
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
import           TamaTsuzura.Client.BackupZip         (BackupEntryError(..), BackupEntryIssue(..))
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    , EditorEvent(..)
    , EditorSearchParams(..)
    , EditorSearchStatus(..)
    , EditorStats(..)
    , EditorSyncPayload(..)
    , LocalCursorContinuity(..)
    , PendingEditorBody(..)
    , ShortcutSyncPayload(..)
    , WritingStats(..)
    , computeGoalProgressPercent
    , computeTextStats
    , computeWritingStats
    , countCodePointsInUtf16Range
    , decodeEditorEventJson
    , emptyEditorStats
    , emptyLocalCursorContinuity
    , emptyWritingStats
    , encodeEditorCommandJson
    , maxStoredWritingGoals
    , parseWritingGoalInput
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
    , buildConvertedExportSpec
    , decodeFilePickResultJson
    , defaultExportConversionOptions
    , unwrapFileImportError
    , withImportFileName
    )
import           TamaTsuzura.Client.FolderTree        (FolderSelection(..))
import           TamaTsuzura.Client.I18n
    ( BackupZipUiMessages(..)
    , DiffUiMessages(..)
    , EditorToolsUiMessages(..)
    , LocaleFormatter(..)
    , MacroUiMessages(..)
    , OrganizeUiMessages(..)
    , PaletteUiMessages(..)
    , ResolvedLocale(..)
    , ShareUiMessages(..)
    , ShortcutUiMessages(..)
    , StaticUiLabels(..)
    , TemplateUiMessages(..)
    , UiMessages(..)
    , VersionUiMessages(..)
    , WritingStatsUiMessages(..)
    , enStaticLabels
    , formatApiErrorReason
    , formatBackupEntryIssue
    , formatBulkSelectedCount
    , formatCountEn
    , formatDocumentsCount
    , formatExportSiteWarning
    , formatFileImportError
    , formatFilterActiveAria
    , formatGoToLineConfirm
    , formatGoToLinePrompt
    , formatLintFixAllNotice
    , formatListItems
    , formatMacroExtStepLabel
    , formatMacroRecordStoppedNotice
    , formatExtensionSummary
    , formatMacroReplayNotice
    , formatMacroStep
    , formatManuscriptPages
    , formatMergeCleanFolded
    , formatPaletteMatchesCount
    , formatParen
    , formatQuoted
    , formatReadingTime
    , formatRecStepsCount
    , formatRestoreIssuesMore
    , formatSearchHitCount
    , jaMessages
    , jaStaticLabels
    , localeCode
    , localeFormatterFor
    , localizeText
    , parseBrowserLocale
    , resolveLocaleFormatter
    , resolveStaticLabels
    , staticLabelsFor
    )
import           TamaTsuzura.Client.I18n.En           (enMessages, resolveUiMessages)
import           TamaTsuzura.Client.OfflineSync
    ( BaseMetadataSnapshot(..)
    , CachedAuthProfile(..)
    , CachedDocument(..)
    , CachedDocumentSummary(..)
    , ConflictKind(..)
    , DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , SyncedDisplaySettings(..)
    , DocumentCursorPosition(..)
    , DocumentViewMode(..)
    , EditorContentWidth(..)
    , EditorFontFamily(..)
    , EditorFontSize(..)
    , EditorLineHeight(..)
    , MobileToolbarPosition(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , SyncConflict(..)
    , TabDeleteKind(..)
    , TabSyncEvent(..)
    , ThemeMode(..)
    , UiLocale(..)
    , UserExtensionPrefs(..)
    , applySyncedDisplaySettings
    , clampCursorOffsetToBody
    , clampCursorPositionToBody
    , clampLocalCursorContinuityToBodyWithLineCount
    , clampSplitRatioPercent
    , countLogicalLinesFast
    , decodeDisplaySettingsJson
    , decodeDocumentCursorPositionListJson
    , decodeDocumentViewModeListJson
    , decodeTabSyncEventJson
    , decodeUserExtensionPrefsJson
    , defaultDeviceLayoutPrefs
    , defaultDisplaySettings
    , defaultSplitRatioPercent
    , defaultSyncedDisplayPrefs
    , defaultUserExtensionPrefs
    , encodeDisplaySettingsJson
    , encodeDocumentCursorPositionJson
    , encodeDocumentViewModeJson
    , encodeTabSyncEventJson
    , encodeUserExtensionPrefsJson
    , extractSyncedDisplaySettings
    , filterCursorPositionsForUser
    , filterDocViewModesForUser
    , maxStoredCursorPositions
    , maxStoredDocViewModes
    , maxSyncRetryAttempts
    , mergeServerCursorPositions
    , noopOfflineStore
    , normalizeScrollTop
    , renameCursorPositionInMap
    , toSyncedCursorPosition
    , renameDocViewModeInMap
    , renameWritingGoalInMap
    , resetSyncedDisplayToBaseline
    , resolveUiLocale
    , sanitizeWritingGoalsMap
    , sortDocumentSummaries
    , syncRetryDelayMs
    , toCachedDocumentSummary
    , upsertWritingGoal
    )
import qualified TamaTsuzura.Common.Preferences       as Prefs
import           TamaTsuzura.Client.Macro
    ( MacroSlot(..)
    , MacroSlotId(..)
    , MacroStep(..)
    , MacroStore(..)
    , defaultMacroStore
    , formatMacroStepLocalized
    )
import           TamaTsuzura.Client.Markdown
    ( CodeBlockCopyConfig(..)
    , HtmlBoutenStyle(..)
    , LocatedMarkdownBlock(..)
    , MarkdownBlock(..)
    , MarkdownInline(..)
    , MarkdownPreviewOptions(..)
    , OutlineHeading(..)
    , activeOutlineHeadingIndex
    , defaultMarkdownPreviewOptions
    , extractOutlineHeadings
    , extractOutlineHeadingsFast
    , hasHeadingAnchorInBlocks
    , parseMarkdown
    , parseMarkdownLocated
    , renderLocatedMarkdownBlocksWithFullOptions
    )
import           TamaTsuzura.Client.QuickPalette      (AppCommandId(..), PaletteMode(..))
import           TamaTsuzura.Client.Shortcuts
    ( ShortcutEntry(..)
    , ShortcutId(..)
    , ShortcutPlatform(..)
    , ShortcutSection(..)
    , ShortcutTarget(..)
    , defaultKeyChords
    , encodeKeyChord
    , encodeShortcutTarget
    , findConflictingTargets
    , parseShortcutTarget
    , shortcutCatalog
    , shortcutIdFromKey
    , shortcutIdToKey
    )
import           TamaTsuzura.Client.View              (viewClient)
import           TamaTsuzura.Common.Api
    ( ApiErrorCode(..)
    , ApiErrorReason(..)
    , mkApiError
    , DocumentBatchResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderCountEntry(..)
    , FolderListResponse(..)
    , emptyFolderListResponse
    , emptyTagListResponse
    , healthOk
    , mkDocumentListResponse
    , mkSimpleTagListResponse
    )
import           TamaTsuzura.Common.Auth              (AuthSessionResponse(..), UserId, UserProfile(..), mkUserId)
import           TamaTsuzura.Common.Diff              (emptyUnifiedDiff)
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , DocumentTitle
    , emptyTagSet
    , initialRevisionNumber
    , mkDocumentId
    , mkFolderPath
    , mkTag
    , nextRevisionNumber
    , toDocumentSummary
    , withDocumentSummary
    )
import           TamaTsuzura.Common.Quantity          (clampNonNegativeInt, zeroNonNegativeInt)
import           TamaTsuzura.Common.Revision
    ( RevisionDetail(..)
    , RevisionSummary(..)
    , mkContentHash
    , mkRevisionId
    , toRevisionSummary
    )
import           TamaTsuzura.Common.Text              (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandFormatScope(..)
    , CommandId(..)
    , Extension(..)
    , ExtensionCategory(..)
    , ExtensionCommand(..)
    , ExtensionContext(..)
    , ExtensionId(..)
    , ExtensionMetadata(..)
    , ExtensionParamSpec(..)
    , ExtensionParamType(..)
    , ExtensionResult(..)
    , TextSelection(..)
    , defaultExtensionCommand
    , defaultExtensionResult
    , defaultExtensionVersion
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
import           Test.QuickCheck
    ( Gen
    , elements
    , forAll
    , listOf
    , property
    , resize
    )
import           TestHelpers
    ( encodeStrict
    , renderMarkdownView
    , setDisplayDevice
    , setRevisionHistoryOpen
    , setSearchPanelOpen
    , ActiveEditor(..)
    , ActiveMenu(..)
    , ActiveModal(..)
    , activeDraftOrEmpty
    , activeEditorStatsOrEmpty
    , hasPendingBody
    , mapActiveEditor
    , mkCleanActiveEditor
    , selectedDocId
    , selectedDocumentMaybe
    , withEditorDoc
    , withEditorDocAndDraft
    , isCommandPaletteOpen
    , isExportModalOpen
    , isMacroManagerModalOpen
    , isMenuOpen
    , isStatsPopoverOpen
    , settingsModalTabMaybe
    , lruCacheSingleton
    , mkActiveSaveOp
    , sampleUtcTime
    , sampleLaterUtcTime
    , mkSampleDocument
    , expectRight
    , isLeftEither
    , withDocBody
    , withDocDeletedAt
    , withDraftBody
    , withDraftFormat
    , mkMockClientEnv
    , mkFullMockClientEnv
    , runUpdateStep
    , runActionQueue
    , mkSampleUserId
    , mkSampleAuthSession
    , DeviceState(..)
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
    , WsAccountState(..)
    , WorkspaceState(..)
    , expectWorkspace
    , isUnauthenticatedSession
    , mkUnauthenticatedState
    , withDev
    , withWs
    , workspaceMaybe
    , wsField
    , mkAuthenticatedState
    , mkAuthenticatedStateFor
    )

-- | エディタ連携・カーソル復元・執筆統計・折りたたみ・アウトライン・表示設定・モバイル UX・i18n テスト。
spec :: Spec
spec = do
    describe "TamaTsuzura.Client.EditorBridge pure JSON protocol" $ do
        it "encodes sync, reset, search, and editing commands to valid JSON" $ do
            let syncCmd :: EditorCommand
                syncCmd = CmdSyncDocument EditorSyncPayload
                    { docId                    = "doc-1"
                    , version                  = 3
                    , body                     = "こんにちは\n世界"
                    , format                   = FormatMarkdown
                    , readOnly                 = False
                    , placeholder              = "入力"
                    , resetHistory             = True
                    , selection                = Nothing
                    , initialCursorOffset      = Nothing
                    , initialSelectionAnchor   = Nothing
                    , initialScrollTop         = Nothing
                    , initialTopVisibleLine    = Nothing
                    , initialPreviewScrollTop  = Nothing
                    , initialPreviewScrollLeft = Nothing
                    , initialPreviewSourceLine = Nothing
                    , initialFoldedRanges      = []
                    , autoFocus                = False
                    , isPreviewOnlyMode        = False
                    , resumeHighlight          = False
                    , showResumeFocusChip      = False
                    , resumeChipLabel          = ""
                    }

                searchCmd :: EditorCommand
                searchCmd = CmdApplySearch EditorSearchParams
                    { query         = "世界"
                    , replacement   = "TamaTsuzura"
                    , caseSensitive = True
                    , wholeWord     = True
                    , useRegex      = False
                    }
            encodeEditorCommandJson syncCmd `shouldSatisfy` Txt.isInfixOf "\"syncDocument\""
            encodeEditorCommandJson syncCmd `shouldSatisfy` Txt.isInfixOf "\"resetHistory\":true"
            encodeEditorCommandJson syncCmd `shouldSatisfy` Txt.isInfixOf "\"markdown\""
            encodeEditorCommandJson CmdResetEditor `shouldBe` "{\"type\":\"resetEditor\"}"
            encodeEditorCommandJson searchCmd `shouldSatisfy` Txt.isInfixOf "\"applySearch\""
            encodeEditorCommandJson searchCmd `shouldSatisfy` Txt.isInfixOf "\"wholeWord\":true"
            encodeEditorCommandJson CmdFocusSearchInput `shouldBe` "{\"type\":\"focusSearchInput\"}"
            encodeEditorCommandJson (CmdInsertMarkdownSnippet "# " "" True)
                `shouldSatisfy` Txt.isInfixOf "\"insertMarkdownSnippet\""
            encodeEditorCommandJson CmdIndentMore `shouldBe` "{\"type\":\"indentMore\"}"
            encodeEditorCommandJson CmdIndentLess `shouldBe` "{\"type\":\"indentLess\"}"
            encodeEditorCommandJson CmdFindNext `shouldBe` "{\"type\":\"findNext\"}"
            encodeEditorCommandJson CmdReplaceAll `shouldBe` "{\"type\":\"replaceAll\"}"
            encodeEditorCommandJson CmdUndo `shouldBe` "{\"type\":\"undo\"}"
            encodeEditorCommandJson CmdRedo `shouldBe` "{\"type\":\"redo\"}"

        it "decodes all CodeMirror editor events and rejects malformed JSON" $ do
            decodeEditorEventJson "{\"type\":\"builtinShortcut\",\"shortcutId\":\"save\"}" `shouldBe` Right (EvtBuiltinShortcut ScSave)
            decodeEditorEventJson "{\"type\":\"openSearch\",\"showReplace\":true}" `shouldBe` Right (EvtOpenSearch True Nothing)
            decodeEditorEventJson "{\"type\":\"openSearch\",\"showReplace\":false,\"initialQuery\":\"hello\"}" `shouldBe` Right (EvtOpenSearch False (Just "hello"))
            decodeEditorEventJson "{\"type\":\"closeSearch\"}" `shouldBe` Right EvtCloseSearch
            decodeEditorEventJson "{\"type\":\"historyState\",\"canUndo\":true,\"canRedo\":false}"
                `shouldBe` Right (EvtHistoryState True False)
            decodeEditorEventJson "{\"type\":\"searchStatus\",\"matchCount\":5,\"activeMatch\":2,\"regexError\":null}"
                `shouldBe` Right (EvtSearchStatus (EditorSearchStatus 5 2 False Nothing))
            decodeEditorEventJson "{\"type\":\"searchStatus\",\"matchCount\":1000,\"activeMatch\":1,\"matchCapped\":true,\"regexError\":null}"
                `shouldBe` Right (EvtSearchStatus (EditorSearchStatus 1000 1 True Nothing))
            decodeEditorEventJson
                "{\"type\":\"bodyChanged\",\"body\":\"abc\",\"stats\":{\"lineCount\":1,\"charCount\":3,\"cursorLine\":1,\"cursorCol\":4}}"
                `shouldBe` Right (EvtBodyChanged "abc" (EditorStats 1 3 1 4 0 0 3 0 1) Nothing Nothing)
            decodeEditorEventJson "{\"type\":\"builtinShortcut\",\"shortcutId\":\"command_palette\"}" `shouldBe` Right (EvtBuiltinShortcut ScCommandPalette)
            decodeEditorEventJson "{\"type\":\"unknownEvent\"}" `shouldSatisfy` isLeftEither
            decodeEditorEventJson "{broken" `shouldSatisfy` isLeftEither

        it "computes line and LF-normalized character statistics purely" $ do
            computeTextStats "" `shouldBe` EditorStats 1 0 1 1 0 0 0 0 1
            computeTextStats "一行目\r\n二行目\n三行目" `shouldBe` EditorStats 3 11 1 1 0 0 11 0 1


    describe "M29 Phase 1: DocumentCursorPosition persistence model" $ do
        it "round-trips DocumentCursorPosition JSON and sanitizes negative or malformed numeric fields" $ do
            uidAlice <- expectRight (mkUserId "user-alice-cursor")
            docId1   <- expectRight (mkDocumentId "doc-cursor-1")
            let pos :: DocumentCursorPosition
                pos = DocumentCursorPosition
                    { ownerId      = uidAlice
                    , docId        = docId1
                    , cursorOffset = 128
                    , scrollTop    = 420
                    , updatedAt    = sampleUtcTime
                    , continuity   = emptyLocalCursorContinuity
                    }
                encoded :: Text
                encoded = encodeDocumentCursorPositionJson pos
                wrapped :: Text
                wrapped = "{\"ok\":true,\"items\":[" <> encoded <> "]}"
            decodeDocumentCursorPositionListJson wrapped `shouldBe` Right [pos]

            let malformedNumbers :: Text
                malformedNumbers =
                    "{\"ok\":true,\"items\":[{\"ownerId\":\"user-alice-cursor\",\"docId\":\"doc-cursor-1\",\"cursorOffset\":-25,\"scrollTop\":14.6,\"updatedAt\":\"2026-11-20T09:30:00Z\"},{\"ownerId\":\"user-alice-cursor\",\"docId\":\"doc-cursor-1\",\"cursorOffset\":\"bad\",\"scrollTop\":999999999999,\"updatedAt\":\"2026-11-20T09:35:00Z\"},{\"ownerId\":\"user-alice-cursor\",\"docId\":\"doc-cursor-1\",\"cursorOffset\":null,\"updatedAt\":\"2026-11-20T09:35:00Z\"}]}"
            decoded <- expectRight (decodeDocumentCursorPositionListJson malformedNumbers)
            map (\ p -> (p.cursorOffset, p.scrollTop)) decoded `shouldBe` [(0, 15), (0, 100000000), (0, 0)]

            isLeftEither (decodeDocumentCursorPositionListJson "{\"ok\":false,\"error\":\"IDB unavailable\"}") `shouldBe` True
            maxStoredCursorPositions `shouldSatisfy` (> 0)

        it "satisfies QuickCheck bounds and idempotence for clampCursorOffsetToBody" $
            property $ \ (rawStr :: String) (rawOffset :: Int) ->
                let body :: Text
                    body = Txt.pack rawStr
                    clamped :: Int
                    clamped = clampCursorOffsetToBody body rawOffset
                    normalizedLen :: Int
                    normalizedLen = (computeTextStats body).charCount
                in  clamped >= 0
                        && clamped <= normalizedLen
                        && clampCursorOffsetToBody body clamped == clamped

        it "clamps UTF-16 cursor offsets safely across CRLF/CR line endings and surrogate pair boundaries" $ do
            clampCursorOffsetToBody "" 10 `shouldBe` 0
            clampCursorOffsetToBody "hello" (-3) `shouldBe` 0
            clampCursorOffsetToBody "hello" 3 `shouldBe` 3
            clampCursorOffsetToBody "hello" 50 `shouldBe` 5

            -- CodeMirror 6 normalizes CRLF and CR to single LF code units
            clampCursorOffsetToBody "a\r\nb\rc" 100 `shouldBe` 5
            clampCursorOffsetToBody "a\r\nb\rc" 2 `shouldBe` 2
            clampCursorOffsetToBody "a\r\nb\rc" 3 `shouldBe` 3

            -- Supplementary plane emoji (UTF-16 surrogate pair = 2 code units):
            -- "a" [0,1), "😀" [1,3), "b" [3,4)
            clampCursorOffsetToBody "a\x1F600\&b" 1 `shouldBe` 1
            clampCursorOffsetToBody "a\x1F600\&b" 2 `shouldBe` 1
            clampCursorOffsetToBody "a\x1F600\&b" 3 `shouldBe` 3
            clampCursorOffsetToBody "a\x1F600\&b" 4 `shouldBe` 4
            clampCursorOffsetToBody "a\x1F600\&b" 99 `shouldBe` 4

            uidAlice <- expectRight (mkUserId "user-alice-clamp")
            docId1   <- expectRight (mkDocumentId "doc-clamp-1")
            let rawPos :: DocumentCursorPosition
                rawPos = DocumentCursorPosition
                    { ownerId      = uidAlice
                    , docId        = docId1
                    , cursorOffset = 2
                    , scrollTop    = -40
                    , updatedAt    = sampleUtcTime
                    , continuity   = emptyLocalCursorContinuity
                    }
                clamped :: DocumentCursorPosition
                clamped = clampCursorPositionToBody "a\x1F600\&b" rawPos
            clamped.cursorOffset `shouldBe` 1
            clamped.scrollTop `shouldBe` 0
            normalizeScrollTop (-12) `shouldBe` 0

        it "isolates cursor positions per owner and migrates local-* IDs on promotion" $ do
            uidAlice <- expectRight (mkUserId "user-alice-iso")
            uidBob   <- expectRight (mkUserId "user-bob-iso")
            localId  <- expectRight (mkDocumentId "local-shared-1")
            serverId <- expectRight (mkDocumentId "doc-server-99")
            let aliceOld :: DocumentCursorPosition
                aliceOld = DocumentCursorPosition uidAlice localId 10 100 sampleUtcTime emptyLocalCursorContinuity
                aliceNew :: DocumentCursorPosition
                aliceNew = DocumentCursorPosition uidAlice localId 45 250 sampleLaterUtcTime emptyLocalCursorContinuity
                bobSameId :: DocumentCursorPosition
                bobSameId = DocumentCursorPosition uidBob localId 99 500 sampleLaterUtcTime emptyLocalCursorContinuity

                aliceMap :: Map.Map DocumentId DocumentCursorPosition
                aliceMap = filterCursorPositionsForUser uidAlice [aliceOld, bobSameId, aliceNew]
                aliceMapReversed :: Map.Map DocumentId DocumentCursorPosition
                aliceMapReversed = filterCursorPositionsForUser uidAlice [aliceNew, bobSameId, aliceOld]
            Map.keys aliceMap `shouldBe` [localId]
            fmap (\ p -> (p.ownerId, p.cursorOffset, p.scrollTop)) (Map.lookup localId aliceMap)
                `shouldBe` Just (uidAlice, 45, 250)
            aliceMapReversed `shouldBe` aliceMap

            -- Renaming migrates local-* to serverId for matching owner and drops old key
            let renamed :: Map.Map DocumentId DocumentCursorPosition
                renamed = renameCursorPositionInMap uidAlice localId serverId aliceMap
            Map.lookup localId renamed `shouldBe` Nothing
            fmap (\ p -> (p.docId, p.cursorOffset, p.scrollTop)) (Map.lookup serverId renamed)
                `shouldBe` Just (serverId, 45, 250)

            -- Renaming with mismatched owner leaves the map untouched
            renameCursorPositionInMap uidBob localId serverId aliceMap `shouldBe` aliceMap
            renameCursorPositionInMap uidAlice localId localId aliceMap `shouldBe` aliceMap


    describe "M29 Phase 2: EditorBridge and App cursor restoration integration" $ do
        it "encodes cursor restore fields in CmdSyncDocument and decodes EvtCursorPositionChanged" $ do
            let syncCmd :: EditorCommand
                syncCmd = CmdSyncDocument EditorSyncPayload
                    { docId                    = "doc-restore"
                    , version                  = 5
                    , body                     = "line1\nline2"
                    , format                   = FormatMarkdown
                    , readOnly                 = False
                    , placeholder              = ""
                    , resetHistory             = False
                    , selection                = Nothing
                    , initialCursorOffset      = Just 7
                    , initialSelectionAnchor   = Nothing
                    , initialScrollTop         = Just 180
                    , initialTopVisibleLine    = Nothing
                    , initialPreviewScrollTop  = Nothing
                    , initialPreviewScrollLeft = Nothing
                    , initialPreviewSourceLine = Nothing
                    , initialFoldedRanges      = []
                    , autoFocus                = True
                    , isPreviewOnlyMode        = False
                    , resumeHighlight          = False
                    , showResumeFocusChip      = False
                    , resumeChipLabel          = ""
                    }
                encoded :: Text
                encoded = encodeEditorCommandJson syncCmd
            Txt.isInfixOf "\"initialCursorOffset\":7" encoded `shouldBe` True
            Txt.isInfixOf "\"initialScrollTop\":180" encoded `shouldBe` True
            Txt.isInfixOf "\"autoFocus\":true" encoded `shouldBe` True

            decodeEditorEventJson "{\"type\":\"cursorPositionChanged\",\"docId\":\"doc-restore\",\"cursorOffset\":42,\"scrollTop\":310}"
                `shouldBe` Right (EvtCursorPositionChanged "doc-restore" 42 310 emptyLocalCursorContinuity False Nothing)
            decodeEditorEventJson "{\"type\":\"cursorPositionChanged\",\"docId\":\"doc-restore\",\"cursorOffset\":42,\"scrollTop\":310,\"immediate\":true,\"updatedAt\":\"2026-11-20T09:30:00Z\"}"
                `shouldBe` Right (EvtCursorPositionChanged "doc-restore" 42 310 emptyLocalCursorContinuity True (Just sampleUtcTime))

        it "evaluates shouldAutoFocusEditorOnOpen and buildEditorSyncPayloadForOpen across PC, mobile, read-only, preview, and modal states" $ do
            sessionAlice <- mkSampleAuthSession "user-alice-focus" "alice_focus" Nothing
            let userAlice = sessionAlice.user
            uidBob <- expectRight (mkUserId "user-bob-focus")
            doc    <- mkSampleDocument "doc-focus-1" "Focus Doc"
            let shortBodyDoc :: Document
                shortBodyDoc = withDocBody (DocumentBody "a\x1F600\&b") doc
                posSaved :: DocumentCursorPosition
                posSaved = DocumentCursorPosition userAlice.id shortBodyDoc.id 2 240 sampleUtcTime emptyLocalCursorContinuity
                posOtherOwner :: DocumentCursorPosition
                posOtherOwner = DocumentCursorPosition uidBob shortBodyDoc.id 3 999 sampleUtcTime emptyLocalCursorContinuity
                baseState :: ClientState
                baseState = withWs
                    (\ ws -> ws
                        { editor  = ws.editor { activeEditor = Just (mkCleanActiveEditor shortBodyDoc) }
                        , cursorState = ws.cursorState { cursorPositions = Map.singleton shortBodyDoc.id posSaved }
                        })
                    (mkAuthenticatedStateFor sessionAlice)
            -- Desktop wide non-coarse editable -> autoFocus = True and clamped cursor (2 inside emoji -> 1)
            shouldAutoFocusEditorOnOpen baseState `shouldBe` True
            lookupClampedCursorPosition shortBodyDoc.id "a\x1F600\&b" baseState `shouldBe` Just (1, 240)
            case buildEditorSyncPayloadForOpen jaMessages False baseState of
                Just payload -> do
                    payload.initialCursorOffset `shouldBe` Just 1
                    payload.initialScrollTop `shouldBe` Just 240
                    payload.autoFocus `shouldBe` True
                Nothing -> expectationFailure "Expected Just EditorSyncPayload"

            -- Non-open buildEditorSyncPayload does not inject restore offset or autoFocus
            case buildEditorSyncPayload jaMessages False baseState of
                Just payload -> do
                    payload.initialCursorOffset `shouldBe` Nothing
                    payload.initialScrollTop `shouldBe` Nothing
                    payload.autoFocus `shouldBe` False
                Nothing -> expectationFailure "Expected Just EditorSyncPayload"

            -- Owner mismatch prevents cursor leakage
            lookupClampedCursorPosition shortBodyDoc.id "a\x1F600\&b" (withWs (\ ws -> ws { cursorState = ws.cursorState { cursorPositions = Map.singleton shortBodyDoc.id posOtherOwner } }) baseState)
                `shouldBe` Nothing

            -- Mobile narrow / coarse pointer / read-only / preview / panels / modals suppress autoFocus
            shouldAutoFocusEditorOnOpen (withDev (\ d -> d { isNarrowViewport = True }) baseState) `shouldBe` False
            shouldAutoFocusEditorOnOpen (withDev (\ d -> d { hasCoarsePointer = True }) baseState) `shouldBe` False
            shouldAutoFocusEditorOnOpen (mapActiveEditor (\ ed -> ed { selectedDoc = withDocDeletedAt (Just sampleUtcTime) shortBodyDoc }) baseState) `shouldBe` False
            shouldAutoFocusEditorOnOpen (withWs (\ ws -> ws { editor = ws.editor { editorViewMode = ModePreview } }) baseState) `shouldBe` False
            shouldAutoFocusEditorOnOpen (withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalSettings SettingsTabExtensions) } }) baseState) `shouldBe` False
            shouldAutoFocusEditorOnOpen (withWs (\ ws -> ws { tools = ws.tools { revisionHistory = setRevisionHistoryOpen True ws.tools.revisionHistory } }) baseState) `shouldBe` False
            shouldAutoFocusEditorOnOpen (withWs (\ ws -> ws { editor = ws.editor { searchPanel = setSearchPanelOpen True ws.editor.searchPanel } }) baseState) `shouldBe` False
            shouldAutoFocusEditorOnOpen (withWs (\ ws -> ws { ui = ws.ui { activeModal = Just ModalCommandPalette } }) baseState) `shouldBe` False
            shouldAutoFocusEditorOnOpen (withWs (\ ws -> ws { ui = ws.ui { activeModal = Just ModalExport } }) baseState) `shouldBe` False
            shouldAutoFocusEditorOnOpen (withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalSettings SettingsTabAccount) } }) baseState) `shouldBe` False

        it "waits for CursorPositionsLoaded before opening initial deep-link document and restores saved cursor/scroll" $ do
            sessionAlice <- mkSampleAuthSession "user-alice-boot" "alice_boot" Nothing
            let userAlice = sessionAlice.user
            docDeep   <- mkSampleDocument "doc-deep-cursor" "Deep Doc"
            let longDoc :: Document
                longDoc = withDocBody (DocumentBody "0123456789\nabcdefghij\nklmnopqrst") docDeep
                savedPos :: DocumentCursorPosition
                savedPos = DocumentCursorPosition userAlice.id longDoc.id 15 320 sampleUtcTime emptyLocalCursorContinuity
                cachedRec :: CachedDocument
                cachedRec = CachedDocument userAlice.id longDoc sampleUtcTime
            (baseEnv, _, cmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 (encodeStrict longDoc))))
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { isCoarsePointer     = pure True
                        , listCursorPositions = \ _ -> pure (Right [savedPos])
                        }
                    }
                bootState :: ClientState
                bootState = withDev
                    (\ d -> d
                        { authSessionSeq = mkSessionSeq 2
                        , routing        = d.routing
                            { initialRoutePending  = False
                            , pendingDeepLinkDocId = Just longDoc.id
                            }
                        })
                    $ withWs
                        (\ ws -> ws
                            { drafts  = ws.drafts { draftsLoading = True }
                            , cache   = ws.cache
                                { offlineStoreLoading = True
                                , cachedDocLru        = lruCacheSingleton longDoc.id cachedRec
                                }
                            , cursorState = ws.cursorState { cursorPositionsLoading = True }
                            })
                        (mkAuthenticatedStateFor sessionAlice)
            -- OfflineSummariesLoaded + DraftsLoaded arrive first -> still waiting on CursorPositionsLoaded
            (sWaiting, _) <- runActionQueue env
                [ OfflineSyncAct (OfflineSummariesLoaded (mkSessionSeq 2) (Right [toCachedDocumentSummary cachedRec]) (Right []) (Right []))
                , OfflineSyncAct (DraftsLoaded (mkSessionSeq 2) (Right []))
                ]
                bootState
            selectedDocumentMaybe sWaiting `shouldBe` Nothing
            wsField (.cursorState.cursorPositionsLoading) sWaiting `shouldBe` Just True

            -- Now CursorPositionsLoaded arrives -> deep-link doc opens with restored cursor & scroll (autoFocus = True on PC)
            (sOpened, _) <- runActionQueue env [OfflineSyncAct (CursorPositionsLoaded (mkSessionSeq 2) userAlice.id (Right [savedPos]))] sWaiting
            selectedDocId sOpened `shouldBe` Just longDoc.id
            wsField (.cursorState.cursorPositionsLoading) sOpened `shouldBe` Just False
            cmds <- readIORef cmdRef
            let restoredSyncs :: [EditorSyncPayload]
                restoredSyncs = [ p | CmdSyncDocument p <- cmds, p.docId == toText longDoc.id ]
            case restoredSyncs of
                (p : _) -> do
                    p.initialCursorOffset `shouldBe` Just 15
                    p.initialScrollTop `shouldBe` Just 320
                    p.autoFocus `shouldBe` True
                [] -> expectationFailure "Expected CmdSyncDocument with restored cursor/scroll"

            -- Initialize also loads hasCoarsePointer
            (sInit, _) <- runActionQueue env [LifecycleAct Initialize] (initialClientState bundledExtensions)
            sInit.device.hasCoarsePointer `shouldBe` True

        it "persists cursor updates, syncs active cursor context, migrates on local-* promotion, and cleans up only on permanent delete" $ do
            sessionAlice <- mkSampleAuthSession "user-alice-life" "alice_life" Nothing
            let userAlice = sessionAlice.user
            localDoc  <- mkSampleDocument "local-cursor-1" "Local Doc"
            serverDoc <- mkSampleDocument "doc-promoted-1" "Local Doc"
            let docB = localDoc
            putsRef    <- newIORef ([] :: [DocumentCursorPosition])
            flushesRef <- newIORef ([] :: [DocumentCursorPosition])
            renamesRef <- newIORef ([] :: [(UserId, DocumentId, DocumentId)])
            deletesRef <- newIORef ([] :: [(UserId, DocumentId)])
            ctxRef     <- newIORef ([] :: [Maybe (UserId, DocumentId)])
            (baseEnv, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 (encodeStrict serverDoc))))
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { putCursorPosition      = \ p -> modifyIORef' putsRef (\ xs -> xs <> [p])
                        , flushCursorPosition    = \ p -> modifyIORef' flushesRef (\ xs -> xs <> [p])
                        , renameCursorPosition   = \ u o n -> modifyIORef' renamesRef (\ xs -> xs <> [(u, o, n)])
                        , deleteCursorPosition   = \ u d -> modifyIORef' deletesRef (\ xs -> xs <> [(u, d)])
                        , setActiveCursorContext = \ m -> modifyIORef' ctxRef (\ xs -> xs <> [m])
                        }
                    }
                startState :: ClientState
                startState = withWs (\ ws -> ws { editor = ws.editor { activeEditor = Just (mkCleanActiveEditor docB) } })
                    (mkAuthenticatedStateFor sessionAlice)
            -- Debounced cursor move persists via putCursorPosition and registers activeCursorContext
            (sMoved, _) <- runActionQueue env
                [ EditorAct (EditorEventReceived (EvtCursorPositionChanged (toText docB.id) 5 120 emptyLocalCursorContinuity False Nothing)) ]
                startState
            wsMoved <- expectWorkspace sMoved
            fmap (\ p -> (p.cursorOffset, p.scrollTop)) (Map.lookup docB.id wsMoved.cursorState.cursorPositions)
                `shouldBe` Just (5, 120)
            puts <- readIORef putsRef
            map (\ p -> (p.docId, p.cursorOffset, p.scrollTop)) puts `shouldBe` [(docB.id, 5, 120)]
            ctxs <- readIORef ctxRef
            ctxs `shouldSatisfy` elem (Just (userAlice.id, docB.id))

            -- Immediate cursor move persists via flushCursorPosition
            (sFlushed, _) <- runActionQueue env
                [ EditorAct (EditorEventReceived (EvtCursorPositionChanged (toText docB.id) 6 140 emptyLocalCursorContinuity True Nothing)) ]
                sMoved
            flushes <- readIORef flushesRef
            map (\ p -> (p.docId, p.cursorOffset, p.scrollTop)) flushes `shouldBe` [(docB.id, 6, 140)]

            -- Multi-tab local-* promotion migrates cursorPositions and calls renameCursorPosition
            (sPromoted, _) <- runActionQueue env
                [ OfflineSyncAct (TabEventReceived (TabDocSaved userAlice.id (Just docB.id) serverDoc.id initialRevisionNumber)) ]
                sFlushed
            wsPromoted <- expectWorkspace sPromoted
            Map.lookup docB.id wsPromoted.cursorState.cursorPositions `shouldBe` Nothing
            fmap (\ p -> (p.docId, p.cursorOffset, p.scrollTop)) (Map.lookup serverDoc.id wsPromoted.cursorState.cursorPositions)
                `shouldBe` Just (serverDoc.id, 6, 140)
            renames <- readIORef renamesRef
            renames `shouldBe` [(userAlice.id, docB.id, serverDoc.id)]

            -- Soft delete in another tab preserves cursor position
            (sSoftDeleted, _) <- runActionQueue env
                [ OfflineSyncAct (TabEventReceived (TabDocDeleted userAlice.id serverDoc.id (TabSoftDelete (Just sampleUtcTime)))) ]
                sPromoted
            wsField (Map.member serverDoc.id . (.cursorState.cursorPositions)) sSoftDeleted `shouldBe` Just True
            deletesAfterSoft <- readIORef deletesRef
            deletesAfterSoft `shouldBe` []

            -- Permanent delete in another tab removes cursor position and calls deleteCursorPosition
            (sPermDeleted, _) <- runActionQueue env
                [ OfflineSyncAct (TabEventReceived (TabDocDeleted userAlice.id serverDoc.id TabPermanentDelete)) ]
                sSoftDeleted
            wsField (Map.member serverDoc.id . (.cursorState.cursorPositions)) sPermDeleted `shouldBe` Just False
            deletesAfterPerm <- readIORef deletesRef
            deletesAfterPerm `shouldBe` [(userAlice.id, serverDoc.id)]

            -- Regression (Critical #1): stray EvtCursorPositionChanged arriving while activeEditor == Nothing
            -- (e.g. from unmount after permanent delete or account switch) must not resurrect deleted records
            let clearedState :: ClientState
                clearedState = withWs (\ ws -> ws { editor = ws.editor { activeEditor = Nothing } }) sPermDeleted
            (sAfterStray, _) <- runActionQueue env
                [ EditorAct (EditorEventReceived (EvtCursorPositionChanged (toText serverDoc.id) 6 140 emptyLocalCursorContinuity True Nothing)) ]
                clearedState
            wsField (Map.member serverDoc.id . (.cursorState.cursorPositions)) sAfterStray `shouldBe` Just False

        it "preserves cursor across Doc A -> Doc B -> Doc A switches, updates preview on CursorPositionsLoaded open, and handles direct delete/promotion paths" $ do
            sessionAlice <- mkSampleAuthSession "user-alice-flow" "alice_flow" Nothing
            let userAlice = sessionAlice.user
            rawDocA <- mkSampleDocument "doc-flow-a" "Doc A"
            rawDocB <- mkSampleDocument "doc-flow-b" "Doc B"
            rawLocal <- mkSampleDocument "local-flow-1" "Local Flow"
            rawPromoted <- mkSampleDocument "doc-flow-promoted" "Local Flow"
            let docA = withDocBody (DocumentBody "# Heading A\n0123456789\nline 3") rawDocA
                docB = withDocBody (DocumentBody "# Heading B\nsecond document body") rawDocB
                docAV2 = withDocBody (DocumentBody "# Heading A\n0123456789\nline 3 updated") docA
                savedPosA = DocumentCursorPosition userAlice.id docA.id 16 210 sampleUtcTime emptyLocalCursorContinuity
                cachedA = CachedDocument userAlice.id docA sampleUtcTime
            renamesRef <- newIORef ([] :: [(UserId, DocumentId, DocumentId)])
            deletesRef <- newIORef ([] :: [(UserId, DocumentId)])
            docARef <- newIORef docA
            (baseEnv, _, cmdRef) <- mkMockClientEnv $ \ req ->
                if req.method == MethodGet && Txt.isSuffixOf (toText docA.id) req.url
                    then do
                        d <- readIORef docARef
                        pure (Right (mkHttpResponse 200 (encodeStrict d)))
                    else if req.method == MethodGet && Txt.isSuffixOf (toText docB.id) req.url
                        then pure (Right (mkHttpResponse 200 (encodeStrict docB)))
                        else if req.method == MethodDelete
                            then pure (Right (mkHttpResponse 204 ""))
                            else pure (Right (mkHttpResponse 200 (encodeStrict rawPromoted)))
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { renameCursorPosition = \ u o n -> modifyIORef' renamesRef (\ xs -> xs <> [(u, o, n)])
                        , deleteCursorPosition = \ u d -> modifyIORef' deletesRef (\ xs -> xs <> [(u, d)])
                        }
                    }
                -- 1. Major #1 regression: CursorPositionsLoaded opening cached doc synchronously in ModeSplit updates preview cache
                bootSplit :: ClientState
                bootSplit = withDev
                    (\ d -> d
                        { networkStatus = NetworkOffline
                        , routing       = d.routing
                            { initialRoutePending  = False
                            , pendingDeepLinkDocId = Just docA.id
                            }
                        })
                    $ withWs
                        (\ ws -> ws
                            { editor  = ws.editor { editorViewMode = ModeSplit }
                            , drafts  = ws.drafts { draftsLoading = False }
                            , cache   = ws.cache
                                { docViewModes        = Map.singleton docA.id ModeSplit
                                , offlineStoreLoading = False
                                , cachedDocLru        = lruCacheSingleton docA.id cachedA
                                }
                            , cursorState = ws.cursorState { cursorPositionsLoading = True }
                            })
                        (mkAuthenticatedStateFor sessionAlice)
            (sSplitOpened, _) <- runActionQueue env [OfflineSyncAct (CursorPositionsLoaded (mkSessionSeq 1) userAlice.id (Right [savedPosA]))] bootSplit
            selectedDocId sSplitOpened `shouldBe` Just docA.id
            wsSplitOpened <- expectWorkspace sSplitOpened
            wsSplitOpened.editor.previewCache.hasCachedPreview `shouldBe` True
            null wsSplitOpened.editor.previewCache.cachedPreviewBlocks `shouldBe` False

            -- 2. Move cursor in Doc A -> switch to Doc B -> switch back to Doc A restores Doc A's cursor/scroll
            let sOnlineA = withDev (\ d -> d { networkStatus = NetworkOnline })
                    $ withWs (\ ws -> ws { editor = ws.editor { editorViewMode = ModeEdit } }) sSplitOpened
            (sMovedA, _) <- runActionQueue env
                [ EditorAct (EditorEventReceived (EvtCursorPositionChanged (toText docA.id) 18 260 emptyLocalCursorContinuity False Nothing)) ]
                sOnlineA
            (sOpenedB, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument docB.id)] sMovedA
            selectedDocId sOpenedB `shouldBe` Just docB.id
            writeIORef cmdRef []
            (sReopenedA, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument docA.id)] sOpenedB
            selectedDocId sReopenedA `shouldBe` Just docA.id
            cmdsReopen <- readIORef cmdRef
            case [ p | CmdSyncDocument p <- cmdsReopen, p.docId == toText docA.id ] of
                (p : _) -> do
                    p.initialCursorOffset `shouldBe` Just 18
                    p.initialScrollTop `shouldBe` Just 260
                    p.autoFocus `shouldBe` True
                [] -> expectationFailure "Expected CmdSyncDocument when reopening Doc A"

            -- 3. SelectedDocumentRefreshed never sets autoFocus = True
            writeIORef cmdRef []
            writeIORef docARef docAV2
            wsReopenedA <- expectWorkspace sReopenedA
            let nextRefSeq = wsReopenedA.editor.selectedRefreshSeq
            (sRefreshed, _) <- runActionQueue env
                [ DocumentsAct (SelectedDocumentRefreshed (mkSessionSeq 1) nextRefSeq docA.id (Right docAV2)) ]
                sReopenedA
            cmdsRefresh <- readIORef cmdRef
            null [ p | CmdSyncDocument p <- cmdsRefresh, p.autoFocus ] `shouldBe` True
            (activeDraftOrEmpty sRefreshed).body `shouldBe` docAV2.body

            -- 4. Direct permanent delete and bulk empty trash remove cursorPositions and call deleteCursorPosition
            let posLocal = DocumentCursorPosition userAlice.id rawLocal.id 4 50 sampleUtcTime emptyLocalCursorContinuity
                posDocB  = DocumentCursorPosition userAlice.id docB.id 7 90 sampleUtcTime emptyLocalCursorContinuity
                sWithMany = withWs
                    (\ ws -> ws
                        { cursorState  = ws.cursorState
                            { cursorPositions = Map.fromList
                            [ (docA.id, savedPosA)
                            , (docB.id, posDocB)
                            , (rawLocal.id, posLocal)
                            ]
                            }
                        , transfer = ws.transfer
                            { bulkTrash      = ws.transfer.bulkTrash
                            { isBulkTrashMutating = True
                            , bulkTrashSeq        = mkReqSeq 3
                            }
                            , activeBatchJob = Just (JobBulkTrash (BulkTrashJobState (mkReqSeq 3) True 1 1 [] [] 0))
                            }
                        })
                    sRefreshed
            (sAfterPurgeA, _) <- runActionQueue env [DocumentsAct (DocumentPermanentlyDeleted (mkSessionSeq 1) docA.id (Right ()))] sWithMany
            wsField (Map.member docA.id . (.cursorState.cursorPositions)) sAfterPurgeA `shouldBe` Just False
            (sAfterBulkB, _) <- runActionQueue env
                [ DocumentsAct (BulkTrashStepCompleted (mkSessionSeq 1) (mkReqSeq 3) (Right (DocumentBatchResponse [docB.id] []))) ]
                sAfterPurgeA
            wsField (Map.member docB.id . (.cursorState.cursorPositions)) sAfterBulkB `shouldBe` Just False
            dels <- readIORef deletesRef
            dels `shouldSatisfy` elem (userAlice.id, docA.id)
            dels `shouldSatisfy` elem (userAlice.id, docB.id)

            -- 5. Direct explicit save of local-* document migrates cursor position to server ID
            let sSavingLocal = withWs
                    (\ ws -> ws
                        { editor = ws.editor
                            { activeEditor = Just (mkCleanActiveEditor rawLocal)
                            , activeSave   = Just (mkActiveSaveOp rawLocal (draftFromDocument rawLocal))
                            }
                        })
                    sAfterBulkB
            (sSavedPromoted, _) <- runActionQueue env [DocumentsAct (DocumentSaved (mkSessionSeq 1) rawLocal.id (Right rawPromoted))] sSavingLocal
            wsSavedPromoted <- expectWorkspace sSavedPromoted
            Map.lookup rawLocal.id wsSavedPromoted.cursorState.cursorPositions `shouldBe` Nothing
            fmap (.cursorOffset) (Map.lookup rawPromoted.id wsSavedPromoted.cursorState.cursorPositions) `shouldBe` Just 4
            rens <- readIORef renamesRef
            rens `shouldSatisfy` elem (userAlice.id, rawLocal.id, rawPromoted.id)


    describe "M36 floating toast notifications" $ do
        it "enforces generation tokens, pause guard, and sticky immunity in pure notice transitions" $ do
            authBase <- mkAuthenticatedState
            let s1 :: ClientState
                s1 = setAutoDismissNotice jaMessages.noticeSaved authBase
                seq1 :: ReqSeq NoticeTag
                seq1 = s1.device.noticeSeqCounter
            statusNoticeMessage s1 `shouldBe` Just jaMessages.noticeSaved
            fmap (.persistence) s1.device.statusNotice `shouldBe` Just NoticeAutoDismiss
            fmap (.noticeSeq) s1.device.statusNotice `shouldBe` Just seq1
            -- Stale generation token is ignored
            expireNoticeIfMatches (mkReqSeq (seq1.unWrap - 1)) s1 `shouldBe` s1
            expireNoticeIfMatches (nextReqSeq seq1) s1 `shouldBe` s1
            -- Paused auto-dismiss notice is not dismissed by matching timer expiration
            let sPaused :: ClientState
                sPaused = setNoticePaused True s1
            fmap (.isPaused) sPaused.device.statusNotice `shouldBe` Just True
            expireNoticeIfMatches seq1 sPaused `shouldBe` sPaused
            -- Resuming allows matching generation expiration to dismiss
            let sResumed :: ClientState
                sResumed = setNoticePaused False sPaused
            (expireNoticeIfMatches seq1 sResumed).device.statusNotice `shouldBe` Nothing
            -- Overwriting with a new notice increments noticeSeq so old timer cannot dismiss new notice
            let s2 :: ClientState
                s2 = setAutoDismissNotice jaMessages.noticeMovedToTrash s1
            s2.device.noticeSeqCounter `shouldBe` nextReqSeq seq1
            (expireNoticeIfMatches seq1 s2).device.statusNotice `shouldBe` s2.device.statusNotice
            (expireNoticeIfMatches (nextReqSeq seq1) s2).device.statusNotice `shouldBe` Nothing
            -- Sticky notice ignores pause toggle and timer expiration, and only closes on dismissNotice
            let sSticky :: ClientState
                sSticky = setStickyNotice jaMessages.noticeOtherTabUpdated s2
                seqSticky :: ReqSeq NoticeTag
                seqSticky = sSticky.device.noticeSeqCounter
            fmap (.persistence) sSticky.device.statusNotice `shouldBe` Just NoticeSticky
            setNoticePaused True sSticky `shouldBe` sSticky
            expireNoticeIfMatches seqSticky sSticky `shouldBe` sSticky
            (dismissNotice sSticky).device.statusNotice `shouldBe` Nothing

        it "synchronizes NoticeTimerClient across auto-dismiss start, pause, resume, overwrite, sticky switch, and manual dismiss" $ do
            doc <- mkSampleDocument "doc-m36-timer" "保存テスト"
            timerLogRef <- newIORef ([] :: [Text])
            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 (encodeStrict doc))))
                (pure (Right []))
                (pure FilePickCancelled)
            let recordingTimer :: NoticeTimerClient
                recordingTimer = NoticeTimerClient
                    { startTimer  = \ seqNo ms -> modifyIORef' timerLogRef (\ xs -> xs <> ["start:" <> Txt.pack (show seqNo) <> ":" <> Txt.pack (show ms)])
                    , pauseTimer  = \ seqNo -> modifyIORef' timerLogRef (\ xs -> xs <> ["pause:" <> Txt.pack (show seqNo)])
                    , resumeTimer = \ seqNo -> modifyIORef' timerLogRef (\ xs -> xs <> ["resume:" <> Txt.pack (show seqNo)])
                    , cancelTimer = modifyIORef' timerLogRef (\ xs -> xs <> ["cancel"])
                    }
                env :: ClientEnv
                env = baseEnv { noticeTimer = recordingTimer }
            authBase <- mkAuthenticatedState
            let stDoc :: ClientState
                stDoc = withWs
                    (\ ws -> ws { editor = ws.editor { activeSave = Just (mkActiveSaveOp doc (draftFromDocument doc)) } })
                    (applyDocumentCreated jaMessages (Right doc) authBase)
            -- 1. Saving document issues auto-dismiss notice and starts timer
            (sSaved, _) <- runUpdateStep env (DocumentsAct (DocumentSaved stDoc.device.authSessionSeq doc.id (Right doc))) stDoc
            let seq1 :: ReqSeq NoticeTag
                seq1 = sSaved.device.noticeSeqCounter
            statusNoticeMessage sSaved `shouldBe` Just jaMessages.noticeSaved
            fmap (.persistence) sSaved.device.statusNotice `shouldBe` Just NoticeAutoDismiss
            readIORef timerLogRef `shouldReturn` ["start:" <> Txt.pack (show seq1) <> ":" <> Txt.pack (show defaultNoticeAutoDismissMs)]
            -- 2. Pause and resume notify timer client
            (sPaused, _) <- runUpdateStep env (DisplayAct PauseNoticeAutoDismiss) sSaved
            (sResumed, _) <- runUpdateStep env (DisplayAct ResumeNoticeAutoDismiss) sPaused
            readIORef timerLogRef `shouldReturn`
                [ "start:" <> Txt.pack (show seq1) <> ":" <> Txt.pack (show defaultNoticeAutoDismissMs)
                , "pause:" <> Txt.pack (show seq1)
                , "resume:" <> Txt.pack (show seq1)
                ]
            -- 3. Typing body clears auto-dismiss notice and cancels timer
            writeIORef timerLogRef []
            (sEdited, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBodyChanged "変更" emptyEditorStats (Just (toText doc.id)) (Just sResumed.device.editorSyncVersion)))) sResumed
            sEdited.device.statusNotice `shouldBe` Nothing
            readIORef timerLogRef `shouldReturn` ["cancel"]
            -- 4. Other-tab update on dirty doc issues sticky notice without starting timer, and further edits preserve it
            writeIORef timerLogRef []
            (sSticky, _) <- runUpdateStep env (OfflineSyncAct (TabDocReloaded sEdited.device.authSessionSeq doc.id False (Right doc))) sEdited
            statusNoticeMessage sSticky `shouldBe` Just jaMessages.noticeOtherTabUpdated
            fmap (.persistence) sSticky.device.statusNotice `shouldBe` Just NoticeSticky
            readIORef timerLogRef `shouldReturn` []
            (sEditedSticky, _) <- runUpdateStep env (DocumentsAct (UpdateDraftTitle "更新中タイトル")) sSticky
            statusNoticeMessage sEditedSticky `shouldBe` Just jaMessages.noticeOtherTabUpdated
            fmap (.persistence) sEditedSticky.device.statusNotice `shouldBe` Just NoticeSticky
            -- 5. Switching from auto-dismiss to sticky cancels the auto-dismiss timer
            let sAutoAgain :: ClientState
                sAutoAgain = setAutoDismissNotice jaMessages.noticeSaved sEdited
            writeIORef timerLogRef []
            (sSwitchedSticky, _) <- runUpdateStep env (OfflineSyncAct (TabDocReloaded sAutoAgain.device.authSessionSeq doc.id False (Right doc))) sAutoAgain
            fmap (.persistence) sSwitchedSticky.device.statusNotice `shouldBe` Just NoticeSticky
            readIORef timerLogRef `shouldReturn` ["cancel"]
            -- 6. DismissNotice closes sticky toast without redundant cancel
            writeIORef timerLogRef []
            (sDismissed, _) <- runUpdateStep env (DisplayAct DismissNotice) sSwitchedSticky
            sDismissed.device.statusNotice `shouldBe` Nothing
            readIORef timerLogRef `shouldReturn` []
            -- 7. Auto -> Auto overwrite restarts timer with incremented seq, and NoticeAutoDismissExpired clears matching seq only
            writeIORef timerLogRef []
            let stOverBase :: ClientState
                stOverBase = withWs (\ ws -> ws { editor = ws.editor { activeSave = Just (mkActiveSaveOp doc (draftFromDocument doc)) } }) sDismissed
            (sAuto1, _) <- runUpdateStep env (DocumentsAct (DocumentSaved stOverBase.device.authSessionSeq doc.id (Right doc))) stOverBase
            let autoSeq1 :: ReqSeq NoticeTag
                autoSeq1 = sAuto1.device.noticeSeqCounter
            (sAuto2, _) <- runUpdateStep env (DocumentsAct (DocumentRestored sAuto1.device.authSessionSeq doc.id (Right doc))) sAuto1
            let autoSeq2 :: ReqSeq NoticeTag
                autoSeq2 = sAuto2.device.noticeSeqCounter
            autoSeq2 `shouldBe` nextReqSeq autoSeq1
            readIORef timerLogRef `shouldReturn`
                [ "start:" <> Txt.pack (show autoSeq1) <> ":" <> Txt.pack (show defaultNoticeAutoDismissMs)
                , "start:" <> Txt.pack (show autoSeq2) <> ":" <> Txt.pack (show defaultNoticeAutoDismissMs)
                ]
            writeIORef timerLogRef []
            (sAfterStaleExpire, _) <- runUpdateStep env (DisplayAct (NoticeAutoDismissExpired autoSeq1)) sAuto2
            statusNoticeMessage sAfterStaleExpire `shouldBe` Just jaMessages.noticeRestored
            (sAfterMatchExpire, _) <- runUpdateStep env (DisplayAct (NoticeAutoDismissExpired autoSeq2)) sAfterStaleExpire
            sAfterMatchExpire.device.statusNotice `shouldBe` Nothing
            readIORef timerLogRef `shouldReturn` ["cancel"]
            -- 8. Sticky notices survive applyDocumentLoaded (e.g. offline boot auto-open) while auto-dismiss notices clear
            let stWithSticky :: ClientState
                stWithSticky = withWs (\ ws -> ws { editor = ws.editor { openingDocumentId = Just doc.id } })
                    (setStickyNotice jaMessages.noticeOfflineAuthRestored authBase)
                stLoadedSticky :: ClientState
                stLoadedSticky = applyDocumentLoaded jaMessages doc.id (Right doc) stWithSticky
            statusNoticeMessage stLoadedSticky `shouldBe` Just jaMessages.noticeOfflineAuthRestored
            fmap (.persistence) stLoadedSticky.device.statusNotice `shouldBe` Just NoticeSticky
            let stWithAuto :: ClientState
                stWithAuto = withWs (\ ws -> ws { editor = ws.editor { openingDocumentId = Just doc.id } })
                    (setAutoDismissNotice jaMessages.noticeSaved authBase)
                stLoadedAuto :: ClientState
                stLoadedAuto = applyDocumentLoaded jaMessages doc.id (Right doc) stWithAuto
            stLoadedAuto.device.statusNotice `shouldBe` Nothing

        it "classifies partial-failure bulk operations and attention notices as sticky while clean operations remain auto-dismiss" $ do
            doc <- mkSampleDocument "doc-m36-cls" "分類テスト"
            (env, _, _, _, _, _) <- mkFullMockClientEnv (\ _ -> pure (Left "unused")) (pure (Right [])) (pure FilePickCancelled)
            authBase <- mkAuthenticatedState
            -- Clean bulk trash restore -> auto-dismiss
            (sBulkClean, _) <- runUpdateStep env (DocumentsAct (BulkRestoreAllTrashFinished authBase.device.authSessionSeq (Right ([doc.id], 0)))) authBase
            fmap (.persistence) sBulkClean.device.statusNotice `shouldBe` Just NoticeAutoDismiss
            -- Partial failure bulk trash restore -> sticky
            (sBulkPartial, _) <- runUpdateStep env (DocumentsAct (BulkRestoreAllTrashFinished authBase.device.authSessionSeq (Right ([doc.id], 2)))) authBase
            fmap (.persistence) sBulkPartial.device.statusNotice `shouldBe` Just NoticeSticky
            -- Clean multi-import -> auto-dismiss
            (sImpClean, _) <- runUpdateStep env (BackupZipAct (MultiImportFinished authBase.device.authSessionSeq (Right ([doc], 0, Nothing)))) authBase
            fmap (.persistence) sImpClean.device.statusNotice `shouldBe` Just NoticeAutoDismiss
            -- Partial failure multi-import -> sticky
            (sImpPartial, _) <- runUpdateStep env (BackupZipAct (MultiImportFinished authBase.device.authSessionSeq (Right ([doc], 1, Just "too large")))) authBase
            fmap (.persistence) sImpPartial.device.statusNotice `shouldBe` Just NoticeSticky
            -- Offline auth restored -> sticky (via OfflineAuthProfileLoaded)
            offlineSess <- mkSampleAuthSession "user-m36-off" "m36off" Nothing
            let checkingSt :: ClientState
                checkingSt = initialClientState []
                cachedProf :: CachedAuthProfile
                cachedProf = CachedAuthProfile
                    { user             = offlineSess.user
                    , cachedAt         = sampleUtcTime
                    , sessionExpiresAt = Nothing
                    }
            (sOfflineBoot, _) <- runUpdateStep env (AuthAct (OfflineAuthProfileLoaded checkingSt.device.authSessionSeq sampleLaterUtcTime (Right (Just cachedProf)))) checkingSt
            statusNoticeMessage sOfflineBoot `shouldBe` Just jaMessages.noticeOfflineAuthRestored
            fmap (.persistence) sOfflineBoot.device.statusNotice `shouldBe` Just NoticeSticky

        it "renders layout-neutral floating toast region with ARIA live attributes, sticky distinction, and saved-pill highlight without .tt-banner-notice" $ do
            doc <- mkSampleDocument "doc-m36-view" "トースト描画"
            authBase <- mkAuthenticatedState
            let baseDocSt :: ClientState
                baseDocSt = applyDocumentCreated jaMessages (Right doc) authBase
                -- Empty notice still mounts persistent aria-live toast region with no toast card
                emptyHtml :: Text
                emptyHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () baseDocSt (viewClient jaMessages baseDocSt)))
            emptyHtml `shouldSatisfy` Txt.isInfixOf "tt-toast-region"
            emptyHtml `shouldSatisfy` Txt.isInfixOf "aria-live=\"polite\""
            emptyHtml `shouldSatisfy` Txt.isInfixOf "aria-atomic=\"true\""
            emptyHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-toast-auto")
            emptyHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-banner-notice")
            -- Auto-dismiss save notice renders floating auto toast and recent-saved pill class
            let savedSt :: ClientState
                savedSt = setAutoDismissNotice jaMessages.noticeSaved baseDocSt
                savedHtml :: Text
                savedHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () savedSt (viewClient jaMessages savedSt)))
            savedHtml `shouldSatisfy` Txt.isInfixOf "tt-toast tt-toast-auto"
            savedHtml `shouldSatisfy` Txt.isInfixOf "data-toast-persistence=\"auto\""
            savedHtml `shouldSatisfy` Txt.isInfixOf "data-toast-close=\"true\""
            savedHtml `shouldSatisfy` Txt.isInfixOf "data-keep-editor-focus=\"true\""
            savedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionDismissNotice
            savedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.noticeSaved
            savedHtml `shouldSatisfy` Txt.isInfixOf "tt-state-saved-recent"
            savedHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-banner-notice")
            -- Sticky notice renders distinct sticky class and persistence attribute
            let stickySt :: ClientState
                stickySt = setStickyNotice jaMessages.noticeOtherTabUpdated baseDocSt
                stickyHtml :: Text
                stickyHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stickySt (viewClient jaMessages stickySt)))
            stickyHtml `shouldSatisfy` Txt.isInfixOf "tt-toast tt-toast-sticky"
            stickyHtml `shouldSatisfy` Txt.isInfixOf "data-toast-persistence=\"sticky\""
            stickyHtml `shouldSatisfy` Txt.isInfixOf jaMessages.noticeOtherTabUpdated
            stickyHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-state-saved-recent")
            stickyHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-banner-notice")


    describe "M46 Phase 1: Writing statistics, selection counts, goal persistence, and popover UI" $ do
        it "computes Unicode code points, whitespace/ruby/bouten-excluded body counts, 20x20 manuscript pages, and reading time" $ do
            computeWritingStats "" `shouldBe` emptyWritingStats
            computeWritingStats "  \t\n\x3000" `shouldBe` WritingStats
                { totalCodePoints      = 5
                , nonWhitespaceChars   = 0
                , netBodyChars         = 0
                , manuscriptLines20    = 0
                , manuscriptPages400   = 0
                , readingTimeMinutes   = 0
                , kanjiChars           = 0
                , kanjiRatioPercent    = 0
                , dialogueChars        = 0
                , dialogueRatioPercent = 0
                }
            -- Surrogate pairs (CJK Ext B 𠀋 and emoji 😀) count as 1 code point each
            computeWritingStats "𠀋😀\r\nあ" `shouldBe` WritingStats
                { totalCodePoints      = 4
                , nonWhitespaceChars   = 3
                , netBodyChars         = 3
                , manuscriptLines20    = 2
                , manuscriptPages400   = 1
                , readingTimeMinutes   = 1
                , kanjiChars           = 1
                , kanjiRatioPercent    = 33
                , dialogueChars        = 0
                , dialogueRatioPercent = 0
                }
            -- Ruby readings & markers and bouten delimiters are excluded while bouten base words remain counted
            let rubySample :: Text
                rubySample = "｜東京《とうきょう》の《《秘密》》と{銀河|ぎんが}と漢字《かんじ》　|渋谷《しぶや》"
                rubyStats :: WritingStats
                rubyStats = computeWritingStats rubySample
            -- Net body: "東京の秘密と銀河と漢字渋谷" = 13 chars (fullwidth space excluded)
            rubyStats.netBodyChars `shouldBe` 13
            rubyStats.nonWhitespaceChars `shouldSatisfy` (> rubyStats.netBodyChars)
            rubyStats.manuscriptLines20 `shouldBe` 1
            rubyStats.manuscriptPages400 `shouldBe` 1
            rubyStats.readingTimeMinutes `shouldBe` 1

            -- 400-char (20x20) manuscript paper boundaries and 500-chars/min reading time
            let chars400 :: Text
                chars400 = Txt.replicate 400 "あ"
                chars401 :: Text
                chars401 = Txt.replicate 401 "あ"
                chars501 :: Text
                chars501 = Txt.replicate 501 "あ"
                lines21 :: Text
                lines21 = Txt.intercalate "\n" (replicate 21 "台詞")
            (computeWritingStats chars400).manuscriptLines20 `shouldBe` 20
            (computeWritingStats chars400).manuscriptPages400 `shouldBe` 1
            (computeWritingStats chars400).readingTimeMinutes `shouldBe` 1
            (computeWritingStats chars401).manuscriptLines20 `shouldBe` 21
            (computeWritingStats chars401).manuscriptPages400 `shouldBe` 2
            (computeWritingStats chars501).readingTimeMinutes `shouldBe` 2
            (computeWritingStats lines21).manuscriptLines20 `shouldBe` 21
            (computeWritingStats lines21).manuscriptPages400 `shouldBe` 2
            -- Trailing newline does not add a phantom blank manuscript line
            (computeWritingStats "あ\n").manuscriptLines20 `shouldBe` 1

        it "decodes EditorStats Unicode code points/selection and parses writing goals defensively" $ do
            let jsonExplicit :: Text
                jsonExplicit = "{\"type\":\"cursorMoved\",\"stats\":{\"lineCount\":1,\"charCount\":4,\"cursorLine\":1,\"cursorCol\":5,\"selectionStart\":0,\"selectionEnd\":4,\"codePointCount\":2,\"selectedCodePoints\":2}}"
            decodeEditorEventJson jsonExplicit
                `shouldBe` Right (EvtCursorMoved (EditorStats 1 4 1 5 0 4 2 2 1))
            parseWritingGoalInput "" `shouldBe` Just Nothing
            parseWritingGoalInput "   " `shouldBe` Just Nothing
            parseWritingGoalInput "\x3000\t" `shouldBe` Just Nothing
            parseWritingGoalInput "," `shouldBe` Nothing
            parseWritingGoalInput "，" `shouldBe` Nothing
            parseWritingGoalInput " , " `shouldBe` Nothing
            parseWritingGoalInput "1" `shouldBe` Just (Just 1)
            parseWritingGoalInput "10000000" `shouldBe` Just (Just 10000000)
            parseWritingGoalInput "3,000" `shouldBe` Just (Just 3000)
            parseWritingGoalInput "００５，０００" `shouldBe` Just (Just 5000)
            parseWritingGoalInput "0" `shouldBe` Nothing
            parseWritingGoalInput "-10" `shouldBe` Nothing
            parseWritingGoalInput "10000001" `shouldBe` Nothing
            parseWritingGoalInput "abc" `shouldBe` Nothing
            computeGoalProgressPercent 1500 3000 `shouldBe` 50
            computeGoalProgressPercent 3300 3000 `shouldBe` 110
            computeGoalProgressPercent 100 0 `shouldBe` 0
            computeGoalProgressPercent 30000000 10000000 `shouldBe` 300

            -- countCodePointsInUtf16Range handles surrogate pairs, reversed ranges, mid-surrogate bounds, and CRLF
            countCodePointsInUtf16Range "a😀b" 0 4 `shouldBe` 3
            countCodePointsInUtf16Range "a😀b" 1 3 `shouldBe` 1
            countCodePointsInUtf16Range "a😀b" 4 1 `shouldBe` 2
            countCodePointsInUtf16Range "a😀b" 1 2 `shouldBe` 1
            countCodePointsInUtf16Range "a😀b" 2 4 `shouldBe` 2
            countCodePointsInUtf16Range "a\r\n𠀋" 0 4 `shouldBe` 3
            countCodePointsInUtf16Range "a😀b" 2 2 `shouldBe` 0
            countCodePointsInUtf16Range "a😀b" 10 20 `shouldBe` 0

            -- UserExtensionPrefs writingGoals roundtrip, defensive decode, cap upsert, and local-* key migration
            uidAlice <- mkSampleUserId "user-alice"
            docIdA <- expectRight (mkDocumentId "doc-goal-a")
            docIdB <- expectRight (mkDocumentId "doc-goal-b")
            localDocId <- expectRight (mkDocumentId "local-99999999-m46")
            let prefsWithGoals :: UserExtensionPrefs
                prefsWithGoals = defaultUserExtensionPrefs
                    { enabledIds   = Set.empty
                    , writingGoals = Map.singleton docIdA 3000
                    }
                wrapped :: Text
                wrapped = "{\"ok\":true,\"prefs\":" <> encodeUserExtensionPrefsJson uidAlice prefsWithGoals <> "}"
            decodeUserExtensionPrefsJson wrapped `shouldBe` Right (Just prefsWithGoals)
            renameWritingGoalInMap docIdA docIdB prefsWithGoals.writingGoals
                `shouldBe` Map.singleton docIdB 3000
            sanitizeWritingGoalsMap (Map.fromList [(docIdA, 3000), (docIdB, 0)])
                `shouldBe` Map.singleton docIdA 3000

            -- upsertWritingGoal retains newly added local-* doc even when 500 lexicographically smaller UUIDs exist
            fullUuidIds <- mapM (\ i -> expectRight (mkDocumentId ("00000000-0000-0000-0000-" <> Txt.pack (show (100000000000 + i))))) [1 .. maxStoredWritingGoals]
            let fullGoalsMap :: Map.Map DocumentId Int
                fullGoalsMap = Map.fromList [ (did, 1000) | did <- fullUuidIds ]
                upsertedMap :: Map.Map DocumentId Int
                upsertedMap = upsertWritingGoal localDocId 4200 fullGoalsMap
            Map.size upsertedMap `shouldBe` maxStoredWritingGoals
            Map.lookup localDocId upsertedMap `shouldBe` Just 4200

            let corruptGoals :: Text
                corruptGoals =
                    "{\"ok\":true,\"prefs\":{\"ownerId\":\"user-alice\",\"enabledExtensions\":[],"
                        <> "\"writingGoals\":{\"doc-goal-a\":2500,\"bad id!\":1000,\"doc-zero\":0,\"doc-str\":\"3000\",\"doc-huge\":99999999}}}"
            case decodeUserExtensionPrefsJson corruptGoals of
                Right (Just decoded) -> decoded.writingGoals `shouldBe` Map.singleton docIdA 2500
                other -> expectationFailure ("Expected defensive writingGoals decode, got: " <> show other)

        it "lazily computes writing stats on popover/goal, persists goals per doc, cleans up on delete, and renders popover UI" $ do
            uidAlice <- mkSampleUserId "user-alice"
            doc <- mkSampleDocument "doc-m46-stats" "執筆統計文書"
            authBase <- mkAuthenticatedState
            savedPrefsRef <- newIORef ([] :: [(UserId, UserExtensionPrefs)])
            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 204 "")))
                (pure (Right []))
                (pure FilePickCancelled)
            let bodyTxt :: Text
                bodyTxt = "｜東京《とうきょう》の《《夜》》は𠀋静か"
                fullDoc :: Document
                fullDoc = withDocBody (DocumentBody bodyTxt) doc
                env :: ClientEnv
                env = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { putUserExtensionPrefs = \ u p -> modifyIORef' savedPrefsRef (<> [(u, p)])
                        }
                    }
                stOpen :: ClientState
                stOpen = mapActiveEditor
                    (\ ed -> ed
                        { editorStats = (computeTextStats bodyTxt)
                            { selectionStart     = 0
                            , selectionEnd       = 4
                            , selectedCodePoints = 3
                            }
                        })
                    (applyDocumentCreated jaMessages (Right fullDoc) authBase)

            -- Cursor move must NOT trigger WritingStats recomputation when popover is closed and no goal is set
            let sentinelStats :: WritingStats
                sentinelStats = WritingStats 99 99 99 9 9 9 0 0 0 0
                stWithSentinel :: ClientState
                stWithSentinel = withWs
                    (\ ws -> ws
                        { editor = ws.editor
                            { writingStats = ws.editor.writingStats
                            { cachedWritingStatsSource = "stale-source"
                            , cachedWritingStats       = sentinelStats
                            }
                            }
                        })
                    stOpen
            (stAfterCursor, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtCursorMoved (activeEditorStatsOrEmpty stOpen)))] stWithSentinel
            wsField (.editor.writingStats.cachedWritingStats) stAfterCursor `shouldBe` Just sentinelStats

            -- Opening popover lazily computes WritingStats and renders metrics + selection count
            (stPopover, _) <- runActionQueue env [EditorAct ToggleStatsPopover] stAfterCursor
            isStatsPopoverOpen stPopover `shouldBe` True
            wsField (.editor.writingStats.cachedWritingStats) stPopover `shouldBe` Just (computeWritingStats bodyTxt)
            let popoverHtml :: Text
                popoverHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stPopover (viewClient jaMessages stPopover)))
            popoverHtml `shouldSatisfy` Txt.isInfixOf "tt-stats-popover"
            popoverHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-stats-popover\""
            popoverHtml `shouldSatisfy` Txt.isInfixOf "aria-haspopup=\"dialog\""
            popoverHtml `shouldSatisfy` Txt.isInfixOf "aria-controls=\"tt-stats-popover\""
            popoverHtml `shouldSatisfy` Txt.isInfixOf "inputmode=\"numeric\""
            popoverHtml `shouldSatisfy` Txt.isInfixOf "選択 3"
            popoverHtml `shouldSatisfy` Txt.isInfixOf "400字原稿用紙"
            popoverHtml `shouldSatisfy` Txt.isInfixOf "推定読了時間"
            -- WCAG 2.5.3: trigger accessible name starts with visible char count metric
            popoverHtml `shouldSatisfy` Txt.isInfixOf ("aria-label=\"" <> Txt.pack (show (computeTextStats bodyTxt).codePointCount) <> "文字")

            -- Invalid goal sets validation error with aria-invalid/aria-describedby without persisting
            (stBadGoal, _) <- runActionQueue env [EditorAct (UpdateWritingGoalInput "0"), EditorAct ApplyWritingGoal] stPopover
            wsField (.editor.writingStats.goalInputError) stBadGoal `shouldBe` Just (Just jaMessages.writingStatsUi.statsGoalInvalidError)
            readIORef savedPrefsRef `shouldReturn` []
            let badGoalHtml :: Text
                badGoalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stBadGoal (viewClient jaMessages stBadGoal)))
            badGoalHtml `shouldSatisfy` Txt.isInfixOf "aria-invalid=\"true\""
            badGoalHtml `shouldSatisfy` Txt.isInfixOf "aria-describedby=\"tt-stats-goal-error\""
            badGoalHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-stats-goal-error\""

            -- Valid goal persists in UserExtensionPrefs and renders progress bar + statusbar pill
            (stGoalSet, _) <- runActionQueue env [EditorAct (UpdateWritingGoalInput "20"), EditorAct ApplyWritingGoal] stBadGoal
            wsGoalSet <- expectWorkspace stGoalSet
            wsGoalSet.editor.writingStats.goalInputError `shouldBe` Nothing
            Map.lookup doc.id wsGoalSet.editor.writingStats.writingGoals `shouldBe` Just 20
            saved1 <- readIORef savedPrefsRef
            fmap (\ (_, p) -> p.writingGoals) saved1 `shouldBe` [Map.singleton doc.id 20]
            let goalHtml :: Text
                goalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stGoalSet (viewClient jaMessages stGoalSet)))
            goalHtml `shouldSatisfy` Txt.isInfixOf "tt-stats-goal-progress"
            goalHtml `shouldSatisfy` Txt.isInfixOf "aria-valuetext="
            goalHtml `shouldSatisfy` Txt.isInfixOf "tt-status-goal"

            -- Preset & ClearGoal update and persist cleanly
            (stPreset, _) <- runActionQueue env [EditorAct (SetWritingGoalPreset 5000)] stGoalSet
            wsField (Map.lookup doc.id . (.editor.writingStats.writingGoals)) stPreset `shouldBe` Just (Just 5000)
            let presetHtml :: Text
                presetHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stPreset (viewClient jaMessages stPreset)))
            presetHtml `shouldSatisfy` Txt.isInfixOf "aria-pressed=\"true\""
            (stCleared, _) <- runActionQueue env [EditorAct ClearWritingGoal] stPreset
            wsField (Map.lookup doc.id . (.editor.writingStats.writingGoals)) stCleared `shouldBe` Just Nothing

            -- Opening header/toolbar overflow menu automatically closes statsPopoverOpen
            (stPopoverReopen, _) <- runActionQueue env [EditorAct ToggleStatsPopover] stCleared
            isStatsPopoverOpen stPopoverReopen `shouldBe` False
            (stPopoverOpenAgain, _) <- runActionQueue env [EditorAct ToggleStatsPopover] stPopoverReopen
            isStatsPopoverOpen stPopoverOpenAgain `shouldBe` True
            (stMenuOpened, _) <- runActionQueue env [DisplayAct ToggleHeaderMenu] stPopoverOpenAgain
            isMenuOpen MenuHeader stMenuOpened `shouldBe` True
            isStatsPopoverOpen stMenuOpened `shouldBe` False
            (stPopoverAgain2, _) <- runActionQueue env [EditorAct ToggleStatsPopover] stMenuOpened
            isStatsPopoverOpen stPopoverAgain2 `shouldBe` True
            isMenuOpen MenuHeader stPopoverAgain2 `shouldBe` False
            (stToolbarMenuOpened, _) <- runActionQueue env [DisplayAct ToggleToolbarMenu] stPopoverAgain2
            isMenuOpen MenuEditorToolbar stToolbarMenuOpened `shouldBe` True
            isStatsPopoverOpen stToolbarMenuOpened `shouldBe` False

            -- EvtBodyDirty does NOT recompute WritingStats even with an active goal, while EvtBodyChanged DOES
            (stGoalClosed, _) <- runActionQueue env [EditorAct CloseStatsPopover, EditorAct (SetWritingGoalPreset 200)] stToolbarMenuOpened
            let stGoalWithSentinel :: ClientState
                stGoalWithSentinel = withWs
                    (\ ws -> ws
                        { editor = ws.editor
                            { writingStats = ws.editor.writingStats
                            { cachedWritingStatsSource = "stale-dirty-source"
                            , cachedWritingStats       = sentinelStats
                            }
                            }
                        })
                    stGoalClosed
            (stAfterDirty, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtBodyDirty (activeEditorStatsOrEmpty stGoalClosed) (Just (toText doc.id)) (Just stGoalClosed.device.editorSyncVersion)))] stGoalWithSentinel
            wsField (.editor.writingStats.cachedWritingStats) stAfterDirty `shouldBe` Just sentinelStats
            let updatedBodyTxt :: Text
                updatedBodyTxt = "あいうえおかきくけこ"
            (stAfterChanged, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtBodyChanged updatedBodyTxt (computeTextStats updatedBodyTxt) (Just (toText doc.id)) (Just stGoalClosed.device.editorSyncVersion)))] stAfterDirty
            wsField (.editor.writingStats.cachedWritingStats) stAfterChanged `shouldBe` Just (computeWritingStats updatedBodyTxt)

            -- Permanent delete removes stored writing goal and persists updated prefs
            (stWithGoalAgain, _) <- runActionQueue env [EditorAct (SetWritingGoalPreset 2000)] stAfterChanged
            writeIORef savedPrefsRef []
            (stDeleted, _) <- runActionQueue env [DocumentsAct (DocumentPermanentlyDeleted stWithGoalAgain.device.authSessionSeq doc.id (Right ()))] stWithGoalAgain
            wsField (Map.member doc.id . (.editor.writingStats.writingGoals)) stDeleted `shouldBe` Just False
            savedAfterDel <- readIORef savedPrefsRef
            fmap (\ (u, p) -> (u, p.writingGoals)) savedAfterDel `shouldBe` [(uidAlice, Map.empty)]

        it "flushes pending editor body on ToggleStatsPopover, updates selectedCodePoints on extensions, increments mutationSeq on local-* promotion, and cleans goals on cross-tab delete" $ do
            uidAlice <- mkSampleUserId "user-alice"
            localDoc <- mkSampleDocument "local-m46-promo" "ローカル執筆文書"
            serverDoc <- mkSampleDocument "server-m46-promo" "ローカル執筆文書"
            authBase <- mkAuthenticatedState
            let flushedBody :: Text
                flushedBody = "𠀋新しい本文テスト"
            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 204 "")))
                (pure (Right []))
                (pure FilePickCancelled)
            let envFlush :: ClientEnv
                envFlush = baseEnv
                    { consumePendingBody = pure (Just PendingEditorBody
                        { body        = flushedBody
                        , stats       = computeTextStats flushedBody
                        , docId       = Just (toText localDoc.id)
                        , syncVersion = Just 1
                        })
                    }
                stLocal :: ClientState
                stLocal = mapActiveEditor (\ ed -> ed { hasPendingEditorBody = True })
                    $ withDev (\ d -> d { editorSyncVersion = 1 })
                    $ withWs (\ ws -> ws { editor = ws.editor { writingStats = setWritingGoals (Map.singleton localDoc.id 3000) ws.editor.writingStats } })
                    $ applyDocumentCreated jaMessages (Right localDoc) authBase

            -- ToggleStatsPopover flushes pending body before computing WritingStats
            (stFlushedPop, _) <- runActionQueue envFlush [EditorAct ToggleStatsPopover] stLocal
            isStatsPopoverOpen stFlushedPop `shouldBe` True
            (activeDraftOrEmpty stFlushedPop).body `shouldBe` DocumentBody flushedBody
            wsFlushedPop <- expectWorkspace stFlushedPop
            wsFlushedPop.editor.writingStats.cachedWritingStats `shouldBe` computeWritingStats flushedBody

            -- DocumentSaved local-* promotion increments userPrefsMutationSeq so stale UserExtensionPrefsLoaded cannot revert migrated goal
            let preSaveSeq :: ReqSeq UserPrefsMutationTag
                preSaveSeq = wsFlushedPop.account.prefsSync.userPrefsMutationSeq
                stSaving :: ClientState
                stSaving = withWs (\ ws -> ws { editor = ws.editor { activeSave = Just (mkActiveSaveOp localDoc (activeDraftOrEmpty stFlushedPop)) } }) stFlushedPop
            (stPromoted, _) <- runActionQueue envFlush [DocumentsAct (DocumentSaved stSaving.device.authSessionSeq localDoc.id (Right serverDoc))] stSaving
            wsPromoted <- expectWorkspace stPromoted
            Map.lookup serverDoc.id wsPromoted.editor.writingStats.writingGoals `shouldBe` Just 3000
            Map.member localDoc.id wsPromoted.editor.writingStats.writingGoals `shouldBe` False
            wsPromoted.account.prefsSync.userPrefsMutationSeq `shouldSatisfy` (> preSaveSeq)
            let stalePrefs :: UserExtensionPrefs
                stalePrefs = defaultUserExtensionPrefs
                    { enabledIds   = Set.empty
                    , writingGoals = Map.singleton localDoc.id 3000
                    }
            (stAfterStalePrefs, _) <- runActionQueue envFlush [PrefsSyncAct (UserExtensionPrefsLoaded stPromoted.device.authSessionSeq preSaveSeq uidAlice (Right (Just stalePrefs)))] stPromoted
            wsField (Map.lookup serverDoc.id . (.editor.writingStats.writingGoals)) stAfterStalePrefs `shouldBe` Just (Just 3000)

            -- SyncItemCompleted local-* promotion also increments userPrefsMutationSeq
            let localPending :: PendingSyncSave
                localPending = PendingSyncSave
                    { docId         = localDoc.id
                    , ownerId       = uidAlice
                    , title         = localDoc.title
                    , body          = localDoc.body
                    , format        = localDoc.format
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = initialRevisionNumber
                    , baseUpdatedAt = Just sampleUtcTime
                    , baseMetadata  = Nothing
                    , isLocalCreate = True
                    , queuedAt      = sampleUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                stSyncing :: ClientState
                stSyncing = withWs
                    (\ ws -> ws
                        { sync = ws.sync
                            { pendingSaves = Map.singleton localDoc.id localPending
                            , syncingDocId = Just localDoc.id
                            }
                        })
                    stLocal
            wsSyncing <- expectWorkspace stSyncing
            let preSyncSeq :: ReqSeq UserPrefsMutationTag
                preSyncSeq = wsSyncing.account.prefsSync.userPrefsMutationSeq
            (stSyncPromoted, _) <- runActionQueue envFlush [OfflineSyncAct (SyncItemCompleted stSyncing.device.authSessionSeq localDoc.id (Right serverDoc))] stSyncing
            wsSyncPromoted <- expectWorkspace stSyncPromoted
            Map.lookup serverDoc.id wsSyncPromoted.editor.writingStats.writingGoals `shouldBe` Just 3000
            wsSyncPromoted.account.prefsSync.userPrefsMutationSeq `shouldSatisfy` (> preSyncSeq)

            -- Cross-tab permanent delete & TabDocReloaded 404 remove writingGoals
            (stTabDeleted, _) <- runActionQueue envFlush [OfflineSyncAct (TabEventReceived (TabDocDeleted uidAlice serverDoc.id TabPermanentDelete))] stPromoted
            wsField (Map.member serverDoc.id . (.editor.writingStats.writingGoals)) stTabDeleted `shouldBe` Just False
            let notFoundErr :: ApiClientError
                notFoundErr = ClientApiError 404 (mkApiError ErrNotFound "not found" Nothing)
            (stReload404, _) <- runActionQueue envFlush [OfflineSyncAct (TabDocReloaded stPromoted.device.authSessionSeq serverDoc.id True (Left notFoundErr))] stPromoted
            wsField (Map.member serverDoc.id . (.editor.writingStats.writingGoals)) stReload404 `shouldBe` Just False

            -- applyExtensionCommand accurately recomputes selectedCodePoints across body-changed & body-unchanged branches
            let mkMockExt :: ExtensionId -> CommandId -> (DocumentBody -> ExtensionResult) -> Extension
                mkMockExt eid cid fn = Extension
                    { metadata = ExtensionMetadata
                        { extensionId    = eid
                        , name           = "mock"
                        , description    = "mock"
                        , version        = defaultExtensionVersion
                        , category       = CategoryTextTransform
                        , defaultEnabled = True
                        }
                    , commands =
                        defaultExtensionCommand
                            cid
                            "mock"
                            "mock"
                            AnyFormat
                            []
                            (\ ctx -> Right (fn ctx.body))
                        :| []
                    }
                extChangeBody :: Extension
                extChangeBody = mkMockExt (ExtensionId "mock-ext") (CommandId "select-emoji") $
                    const ((defaultExtensionResult (DocumentBody "a😀𠀋b")) { nextSelection = Just (TextSelection 1 5) })
                extSameBodyCollapse :: Extension
                extSameBodyCollapse = mkMockExt (ExtensionId "mock-ext") (CommandId "collapse") (\ b ->
                    (defaultExtensionResult b) { nextSelection = Just (TextSelection 1 1) })
                extKeepSelOnNewBody :: Extension
                extKeepSelOnNewBody = mkMockExt (ExtensionId "mock-ext") (CommandId "replace-keep-sel") (\ _ ->
                    defaultExtensionResult (DocumentBody "😀𠀋xyz"))
                stInitExt :: ClientState
                stInitExt = mapActiveEditor (\ ed -> ed { draft = withDraftBody (DocumentBody "a😀𠀋b") ed.draft }) stLocal
            case applyExtensionCommand [extChangeBody] (ExtensionId "mock-ext") (CommandId "select-emoji") stLocal of
                Right (stExt1, _, _) -> do
                    (activeEditorStatsOrEmpty stExt1).selectionStart `shouldBe` 1
                    (activeEditorStatsOrEmpty stExt1).selectionEnd `shouldBe` 5
                    (activeEditorStatsOrEmpty stExt1).selectedCodePoints `shouldBe` 2
                    case applyExtensionCommand [extKeepSelOnNewBody] (ExtensionId "mock-ext") (CommandId "replace-keep-sel") stExt1 of
                        Right (stExtKeep, _, _) -> do
                            (activeEditorStatsOrEmpty stExtKeep).selectionStart `shouldBe` 1
                            (activeEditorStatsOrEmpty stExtKeep).selectionEnd `shouldBe` 5
                            -- "😀𠀋xyz" [1, 5): lone low surrogate of 😀 + 𠀋 + 'x' = 3 code points
                            (activeEditorStatsOrEmpty stExtKeep).selectedCodePoints `shouldBe` 3
                        Left err -> expectationFailure ("Unexpected extension error: " <> show err)
                    case applyExtensionCommand [extSameBodyCollapse] (ExtensionId "mock-ext") (CommandId "collapse") stExt1 of
                        Right (stExt2, _, _) -> (activeEditorStatsOrEmpty stExt2).selectedCodePoints `shouldBe` 0
                        Left err             -> expectationFailure ("Unexpected extension error: " <> show err)
                Left err -> expectationFailure ("Unexpected extension error: " <> show err)
            case applyExtensionCommand [extChangeBody] (ExtensionId "mock-ext") (CommandId "select-emoji") stInitExt of
                Right (stExtSame, _, _) -> (activeEditorStatsOrEmpty stExtSame).selectedCodePoints `shouldBe` 2
                Left err                -> expectationFailure ("Unexpected extension error: " <> show err)

        it "satisfies QuickCheck invariants for computeWritingStats" $
            property $ forAll (listOf (elements ['a', 'あ', ' ', '\x3000', '\n', '｜', '《', '》', '😀', '𠀋'])) $ \ chars ->
                let body :: Text
                    body = Txt.pack chars
                    ws :: WritingStats
                    ws = computeWritingStats body
                    wsCrlf :: WritingStats
                    wsCrlf = computeWritingStats (Txt.replace "\n" "\r\n" body)
                in  ws.netBodyChars >= 0
                        && ws.netBodyChars <= ws.nonWhitespaceChars
                        && ws.nonWhitespaceChars <= ws.totalCodePoints
                        && ((ws.manuscriptPages400 == 0) == (ws.manuscriptLines20 == 0))
                        && ((ws.manuscriptLines20 == 0) == (ws.netBodyChars == 0))
                        && ((ws.readingTimeMinutes == 0) == (ws.netBodyChars == 0))
                        && wsCrlf == ws


    describe "M46 Phase 2: Export conversion modal clipboard copy" $ do
        it "renders copy button, flushes pending editor body, copies converted output for each target, and reports success/error/session guards" $ do
            doc <- mkSampleDocument "doc-m46-export-copy" "形式変換コピー検証"
            authBase <- mkAuthenticatedState
            copiedRef <- newIORef ([] :: [Text])
            copyResultRef <- newIORef (Right () :: Either Text ())
            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 204 "")))
                (pure (Right []))
                (pure FilePickCancelled)
            let pendingBody :: Text
                pendingBody = "# 第一章\n｜東京《とうきょう》の《《秘密》》と{銀河|ぎんが}"
                env :: ClientEnv
                env = baseEnv
                    { consumePendingBody = pure (Just PendingEditorBody
                        { body        = pendingBody
                        , stats       = computeTextStats pendingBody
                        , docId       = Just (toText doc.id)
                        , syncVersion = Just 1
                        })
                    , fileTransfer = baseEnv.fileTransfer
                        { copyText = \ txt -> do
                            modifyIORef' copiedRef (<> [txt])
                            readIORef copyResultRef
                        }
                    }
                stDoc :: ClientState
                stDoc = withDev
                    (\ d -> d
                        { editorSyncVersion = 1
                        , lastError         = Just "stale-error"
                        })
                    (applyDocumentCreated jaMessages (Right doc) authBase)

            -- Opening export modal (default HTML target) renders both Rich HTML copy and HTML source copy buttons (M67 Phase 3)
            (stModalOpen, _) <- runActionQueue env [ExportModalAct OpenExportModal] stDoc
            isExportModalOpen stModalOpen `shouldBe` True
            let modalHtml :: Text
                modalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stModalOpen (viewClient jaMessages stModalOpen)))
            modalHtml `shouldSatisfy` Txt.isInfixOf "tt-export-copy-btn"
            modalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.actionCopyHtmlSource
            modalHtml `shouldSatisfy` Txt.isInfixOf "tt-export-copy-rich-btn"
            modalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.actionCopyRichHtml
            let stModalNarou :: ClientState
                stModalNarou = withDev (\ d -> d { exportOptions = d.exportOptions { target = ExportNarou } }) stModalOpen
                modalNarouHtml :: Text
                modalNarouHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stModalNarou (viewClient jaMessages stModalNarou)))
            modalNarouHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionCopyConvertedExport

            -- CopyConvertedExport flushes pending body, converts with selected target (Narou + stripMarkdown), closes modal, clears lastError, and shows toast
            let stPendingNarou :: ClientState
                stPendingNarou = mapActiveEditor (\ ed -> ed { hasPendingEditorBody = True })
                    $ withDev
                        (\ d -> d
                            { exportOptions = defaultExportConversionOptions
                                { target          = ExportNarou
                                , boutenOption    = ExportBoutenPreset
                                , htmlBoutenStyle = HtmlBoutenCss
                                , stripMarkdown   = True
                                }
                            })
                        stModalOpen
            (stCopiedNarou, _) <- runActionQueue env [ExportModalAct CopyConvertedExport] stPendingNarou
            isExportModalOpen stCopiedNarou `shouldBe` False
            stCopiedNarou.device.lastError `shouldBe` Nothing
            statusNoticeMessage stCopiedNarou `shouldBe` Just jaMessages.noticeConvertedExportCopied
            copied1 <- readIORef copiedRef
            let expectedNarou :: ExportSpec
                expectedNarou = buildConvertedExportSpec (activeDraftOrEmpty stPendingNarou).titleInput (DocumentBody pendingBody) FormatMarkdown stPendingNarou.device.exportOptions
            copied1 `shouldBe` [expectedNarou.content]
            expectedNarou.content `shouldSatisfy` Txt.isInfixOf "秘《・》密《・》"
            expectedNarou.content `shouldSatisfy` Txt.isInfixOf "銀河《ぎんが》"
            expectedNarou.content `shouldNotSatisfy` Txt.isInfixOf "# 第一章"

            -- Original, Kakuyomu, Aozora, and PlainNoBouten targets all copy matching converted output
            forM_ [ExportOriginal, ExportKakuyomu, ExportAozora, ExportPlainNoBouten] $ \ tgt -> do
                writeIORef copiedRef []
                (stTgt, _) <- runActionQueue env
                    [ ExportModalAct OpenExportModal
                    , ExportModalAct (SetExportTarget tgt)
                    , ExportModalAct CopyConvertedExport
                    ] stCopiedNarou
                isExportModalOpen stTgt `shouldBe` False
                copiedTgt <- readIORef copiedRef
                let curDraft :: EditorDraft
                    curDraft = activeDraftOrEmpty stTgt
                    expectedTgt :: ExportSpec
                    expectedTgt = buildConvertedExportSpec curDraft.titleInput curDraft.body curDraft.format stTgt.device.exportOptions
                copiedTgt `shouldBe` [expectedTgt.content]

            -- Standalone HTML export copy copies full standalone HTML document
            writeIORef copiedRef []
            (stCopiedHtml, _) <- runActionQueue env
                [ ExportModalAct OpenExportModal
                , ExportModalAct (SetExportTarget ExportHtml)
                , ExportModalAct CopyConvertedExport
                ] stCopiedNarou
            isExportModalOpen stCopiedHtml `shouldBe` False
            copiedHtml <- readIORef copiedRef
            case copiedHtml of
                [htmlOut] -> do
                    htmlOut `shouldSatisfy` Txt.isInfixOf "<!DOCTYPE html>"
                    htmlOut `shouldSatisfy` Txt.isInfixOf "<ruby class=\"tt-md-ruby\">"
                    htmlOut `shouldSatisfy` Txt.isInfixOf "class=\"tt-md-bouten\""
                other -> expectationFailure ("Expected single HTML copy payload, got: " <> show (length other))

            -- Copy failure closes modal and surfaces errCopyFailedPrefix error
            writeIORef copyResultRef (Left "Clipboard permission denied")
            (stCopyErr, _) <- runActionQueue env [ExportModalAct OpenExportModal, ExportModalAct CopyConvertedExport] stCopiedHtml
            isExportModalOpen stCopyErr `shouldBe` False
            stCopyErr.device.lastError `shouldBe` Just (jaMessages.errCopyFailedPrefix <> "Clipboard permission denied")

            -- Stale authSessionSeq ConvertedExportCopied response is ignored
            (stStaleIgnored, _) <- runActionQueue env [ExportModalAct (ConvertedExportCopied (mkSessionSeq (stCopyErr.device.authSessionSeq.unWrap + 99)) (Right ()))] stCopyErr
            stStaleIgnored.device.lastError `shouldBe` Just (jaMessages.errCopyFailedPrefix <> "Clipboard permission denied")

            -- CopyConvertedExport is a safe no-op when no document is selected
            writeIORef copiedRef []
            (stNoDoc, _) <- runActionQueue env [ExportModalAct CopyConvertedExport] authBase
            isExportModalOpen stNoDoc `shouldBe` False
            readIORef copiedRef `shouldReturn` []


    describe "M47 Phase 1: Code folding commands and invisible whitespace visibility toggle" $ do
        it "roundtrips showInvisibles in DisplaySettings, encodes fold/invisibles commands, persists toggle, guards fold commands, and renders UI controls" $ do
            -- 1. DisplaySettings showInvisibles backward-compatible JSON codec
            decodeDisplaySettingsJson "{}" `shouldBe` defaultDisplaySettings
            defaultDisplaySettings.synced.showInvisibles `shouldBe` False
            let dsInvOn :: DisplaySettings
                dsInvOn = defaultDisplaySettings { synced = defaultSyncedDisplayPrefs { showInvisibles = True } }
            decodeDisplaySettingsJson (encodeDisplaySettingsJson dsInvOn) `shouldBe` dsInvOn
            encodeDisplaySettingsJson dsInvOn `shouldSatisfy` Txt.isInfixOf "\"showInvisibles\":true"
            decodeDisplaySettingsJson "{\"showInvisibles\":\"not-a-bool\"}" `shouldBe` defaultDisplaySettings

            -- 2. EditorCommand JSON encoding for invisibles & fold commands
            encodeEditorCommandJson (CmdSetShowInvisibles True)
                `shouldBe` "{\"enabled\":true,\"type\":\"setShowInvisibles\"}"
            encodeEditorCommandJson (CmdSetShowInvisibles False)
                `shouldBe` "{\"enabled\":false,\"type\":\"setShowInvisibles\"}"
            encodeEditorCommandJson CmdFoldAll `shouldBe` "{\"type\":\"foldAll\"}"
            encodeEditorCommandJson CmdUnfoldAll `shouldBe` "{\"type\":\"unfoldAll\"}"

            -- 3. App state updates, persistence, editor command dispatch, and format/mode guards
            mdDoc <- mkSampleDocument "doc-m47-p1-md" "折りたたみ文書"
            let plainDoc :: Document
                plainDoc = withDocumentSummary (\ sm -> sm { format = FormatPlainText, lifecycle = sm.lifecycle }) mdDoc
            authBase <- mkAuthenticatedState
            savedDsRef <- newIORef ([] :: [DisplaySettings])
            (baseEnv, _, cmdsRef, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 204 "")))
                (pure (Right []))
                (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { saveDisplaySettings = \ ds -> modifyIORef' savedDsRef (<> [ds])
                        }
                    }

            -- ClientPreferencesLoaded syncs showInvisibles and editor options to editor bridge immediately
            (stLoaded, _) <- runActionQueue env [LifecycleAct (ClientPreferencesLoaded 540 dsInvOn)] authBase
            stLoaded.device.displaySettings.synced.showInvisibles `shouldBe` True
            readIORef cmdsRef `shouldReturn`
                [ CmdSetShowInvisibles True
                , CmdSetEditorOptions True True False
                ]

            -- SetShowInvisibles persists DisplaySettings and dispatches CmdSetShowInvisibles
            writeIORef cmdsRef []
            writeIORef savedDsRef []
            let stMdOpen :: ClientState
                stMdOpen = withWs
                    (\ ws -> ws
                        { ui = ws.ui
                            { activeModal = Just (ModalSettings SettingsTabDisplay)
                            , activeMenu  = Just MenuEditorToolbar
                            }
                        })
                    (applyDocumentCreated jaMessages (Right mdDoc) stLoaded)
            (stInvOff, _) <- runActionQueue env [DisplayAct (SetShowInvisibles False)] stMdOpen
            stInvOff.device.displaySettings.synced.showInvisibles `shouldBe` False
            savedDs1 <- readIORef savedDsRef
            map (\ ds -> ds.synced.showInvisibles) savedDs1 `shouldBe` [False]
            readIORef cmdsRef `shouldReturn` [CmdSetShowInvisibles False]

            -- FoldAllEditor / UnfoldAllEditor dispatch on Markdown Edit/Split when Settings modal is closed and close overflow menu
            let stMdClosed :: ClientState
                stMdClosed = withWs (\ ws -> ws { ui = ws.ui { activeModal = Nothing } }) stInvOff
            writeIORef cmdsRef []
            (stFolded, _) <- runActionQueue env [EditorAct FoldAllEditor, EditorAct UnfoldAllEditor] stMdClosed
            isMenuOpen MenuEditorToolbar stFolded `shouldBe` False
            readIORef cmdsRef `shouldReturn` [CmdFoldAll, CmdUnfoldAll]

            -- Guarded in Preview mode, History/Settings modals, narrow PaneList, no-doc, and PlainText documents
            writeIORef cmdsRef []
            (stPrev, _) <- runActionQueue env [EditorAct FoldAllEditor, EditorAct UnfoldAllEditor] (withWs (\ ws -> ws { editor = ws.editor { editorViewMode = ModePreview } }) stMdClosed)
            isMenuOpen MenuEditorToolbar stPrev `shouldBe` False
            readIORef cmdsRef `shouldReturn` []

            let stHistoryOpen :: ClientState
                stHistoryOpen = withWs (\ ws -> ws { tools = ws.tools { revisionHistory = setRevisionHistoryOpen True ws.tools.revisionHistory } }) stMdClosed
                stExtOpen :: ClientState
                stExtOpen = withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalSettings SettingsTabExtensions) } }) stMdClosed
                stNarrowList :: ClientState
                stNarrowList = withDev (\ d -> d { isNarrowViewport = True })
                    $ withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneList } }) stMdClosed
            forM_ [stHistoryOpen, stExtOpen, stNarrowList, authBase] $ \ guardedSt -> do
                writeIORef cmdsRef []
                (_, _) <- runActionQueue env [EditorAct FoldAllEditor, EditorAct UnfoldAllEditor] guardedSt
                readIORef cmdsRef `shouldReturn` []

            let stPlain :: ClientState
                stPlain = applyDocumentCreated jaMessages (Right plainDoc) stMdClosed
            writeIORef cmdsRef []
            (_, _) <- runActionQueue env [EditorAct FoldAllEditor, EditorAct UnfoldAllEditor] stPlain
            readIORef cmdsRef `shouldReturn` []

            -- 4. Rendered HTML includes invisible-char toggle in Settings modal and fold buttons only in Markdown Edit/Split
            let settingsHtml :: Text
                settingsHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stMdOpen (viewClient jaMessages stMdOpen)))
                mdHtml :: Text
                mdHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stMdClosed (viewClient jaMessages stMdClosed)))
            settingsHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.displayInvisiblesLabel
            mdHtml `shouldSatisfy` Txt.isInfixOf "tt-fold-all-btn"
            mdHtml `shouldSatisfy` Txt.isInfixOf "tt-unfold-all-btn"
            forM_ [stPlain, stPrev, stHistoryOpen, stExtOpen] $ \ hiddenSt -> do
                let hiddenHtml :: Text
                    hiddenHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () hiddenSt (viewClient jaMessages hiddenSt)))
                hiddenHtml `shouldNotSatisfy` Txt.isInfixOf "tt-fold-all-btn"
                hiddenHtml `shouldNotSatisfy` Txt.isInfixOf "tt-unfold-all-btn"


    describe "M47 Phase 2: Live outline panel, located Markdown AST, jump commands, and outline shortcut" $ do
        it "tracks exact 1-based line ranges in parseMarkdownLocated across blocks and extracts outline headings matching preview slugs" $ do
            let sampleMd :: Text
                sampleMd = Txt.intercalate "\n"
                    [ "<!--"
                    , "comment"
                    , "-->"
                    , "# 第一章 *導入*"
                    , ""
                    , "段落 1"
                    , "段落 2"
                    , ""
                    , "```markdown"
                    , "# コード内見出し（無視）"
                    , "```"
                    , ""
                    , "> # 引用見出し"
                    , "> 本文"
                    , ""
                    , "## 引用見出し"
                    , ""
                    , "| A | B |"
                    , "| - | - |"
                    , "| 1 | 2 |"
                    , ""
                    , "- 項目 1"
                    , "  - 子項目"
                    , ""
                    , "  - 続き"
                    , ""
                    , "### {漢字|かんじ}と《《傍点》》"
                    , "---"
                    ]
                located :: [LocatedMarkdownBlock]
                located = parseMarkdownLocated sampleMd
            map (.block) located `shouldBe` parseMarkdown sampleMd
            map (\ lb -> (lb.startLine, lb.endLine)) located
                `shouldBe`
                    [ (4, 4)
                    , (6, 7)
                    , (9, 11)
                    , (13, 14)
                    , (16, 16)
                    , (18, 20)
                    , (22, 25)
                    , (27, 27)
                    , (28, 28)
                    ]

            let headings :: [OutlineHeading]
                headings = extractOutlineHeadings located
            headings `shouldBe`
                [ OutlineHeading 1 "第一章 導入" "tt-md-h-第一章-導入" 4
                , OutlineHeading 2 "引用見出し" "tt-md-h-引用見出し-1" 16
                , OutlineHeading 3 "漢字と傍点" "tt-md-h-漢字と傍点" 27
                ]

            -- Rendered preview HTML contains the exact same anchor IDs (including blockquote slug offset)
            let previewHtml :: Text
                previewHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () () (renderMarkdownView sampleMd)))
            forM_ headings $ \ h ->
                previewHtml `shouldSatisfy` Txt.isInfixOf ("id=\"" <> h.anchorId <> "\"")

            -- CRLF line normalization preserves 1-based line numbers
            let crlfHeadings :: [OutlineHeading]
                crlfHeadings = extractOutlineHeadings (parseMarkdownLocated "# A\r\n\r\n## B\r\n")
            map (.sourceLine) crlfHeadings `shouldBe` [1, 3]

            -- activeOutlineHeadingIndex boundary checks
            activeOutlineHeadingIndex 0 headings `shouldBe` Nothing
            activeOutlineHeadingIndex 3 headings `shouldBe` Nothing
            activeOutlineHeadingIndex 4 headings `shouldBe` Just 0
            activeOutlineHeadingIndex 15 headings `shouldBe` Just 0
            activeOutlineHeadingIndex 16 headings `shouldBe` Just 1
            activeOutlineHeadingIndex 26 headings `shouldBe` Just 1
            activeOutlineHeadingIndex 27 headings `shouldBe` Just 2
            activeOutlineHeadingIndex 99 headings `shouldBe` Just 2
            activeOutlineHeadingIndex 5 ([] :: [OutlineHeading]) `shouldBe` Nothing

        it "maintains parseMarkdownLocated block parity, strictly increasing non-overlapping line ranges, and exact heading source lines (QuickCheck)" $
            property $
                forAll
                    (listOf (elements
                        [ ""
                        , "# H1"
                        , "## H2"
                        , "plain text"
                        , "```"
                        , "```hs"
                        , "# inside"
                        , "> quote"
                        , "> # qh"
                        , "- item"
                        , "  - nested"
                        , "  ```"
                        , "  code"
                        , "  para"
                        , "1. ordered"
                        , "| a | b |"
                        , "| - | - |"
                        , "---"
                        , "<!-- c -->"
                        , "<!--"
                        , "-->"
                        ]))
                    (\ ls ->
                        let raw :: Text
                            raw = Txt.intercalate "\n" ls
                            totalLines :: Int
                            totalLines = max 1 (length ls)
                            located :: [LocatedMarkdownBlock]
                            located = parseMarkdownLocated raw
                            headings :: [OutlineHeading]
                            headings = extractOutlineHeadings located
                            lineMap :: Map.Map Int Text
                            lineMap = Map.fromList (zip [1 :: Int ..] ls)
                            validRange :: LocatedMarkdownBlock -> Bool
                            validRange lb =
                                lb.startLine >= 1
                                    && lb.startLine <= lb.endLine
                                    && lb.endLine <= totalLines
                            strictlyOrdered :: [LocatedMarkdownBlock] -> Bool
                            strictlyOrdered (a : b : rest) =
                                a.endLine < b.startLine && strictlyOrdered (b : rest)
                            strictlyOrdered _ = True
                            headingLineMatches :: OutlineHeading -> Bool
                            headingLineMatches h = case Map.lookup h.sourceLine lineMap of
                                Nothing -> False
                                Just ln ->
                                    let trimmed :: Text
                                        trimmed = Txt.dropWhile (== ' ') ln
                                        (hashes, afterHashes) = Txt.span (== '#') trimmed
                                    in  Txt.length hashes == h.level
                                            && (Txt.null afterHashes || Txt.isPrefixOf " " afterHashes || Txt.isPrefixOf "\t" afterHashes)
                        in  map (.block) located == parseMarkdown raw
                                && all validRange located
                                && strictlyOrdered located
                                && all headingLineMatches headings
                    )

        it "integrates ScToggleOutline in shortcut catalog and EditorBridge codecs with zero conflicts" $ do
            shortcutIdToKey ScToggleOutline `shouldBe` "toggle_outline"
            shortcutIdFromKey "toggle_outline" `shouldBe` Just ScToggleOutline
            encodeShortcutTarget (TargetBuiltin ScToggleOutline) `shouldBe` "builtin:toggle_outline"
            parseShortcutTarget "builtin:toggle_outline" `shouldBe` Just (TargetBuiltin ScToggleOutline)

            forM_ [PlatformStandard, PlatformMac] $ \ plat -> do
                let chords = defaultKeyChords plat ScToggleOutline
                map encodeKeyChord chords `shouldBe` ["Mod+Alt+O"]
                forM_ chords $ \ ch ->
                    findConflictingTargets plat Map.empty Set.empty (TargetBuiltin ScToggleOutline) ch
                        `shouldBe` []
                let allIds :: [ShortcutId]
                    allIds = concatMap (map (.shortcutId) . (.entries)) (shortcutCatalog jaMessages plat)
                ScToggleOutline `shouldSatisfy` (`elem` allIds)

            let scrollCmdJson = encodeEditorCommandJson (CmdScrollToLine 42 True)
            scrollCmdJson `shouldSatisfy` Txt.isInfixOf "\"type\":\"scrollToLine\""
            scrollCmdJson `shouldSatisfy` Txt.isInfixOf "\"line\":42"
            scrollCmdJson `shouldSatisfy` Txt.isInfixOf "\"focus\":true"

            let anchorCmdJson = encodeEditorCommandJson (CmdScrollPreviewToAnchor "tt-md-h-intro")
            anchorCmdJson `shouldSatisfy` Txt.isInfixOf "\"type\":\"scrollPreviewToAnchor\""
            anchorCmdJson `shouldSatisfy` Txt.isInfixOf "\"anchorId\":\"tt-md-h-intro\""

            decodeEditorEventJson "{\"type\":\"builtinShortcut\",\"shortcutId\":\"toggle_outline\"}" `shouldBe` Right (EvtBuiltinShortcut ScToggleOutline)

        it "toggles live outline, jumps across Edit/Split/Preview (including >250-block expansion), respects guards, and renders outline UI" $ do
            (env, _, cmdsRef, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 204 "")))
                (pure (Right []))
                (pure FilePickCancelled)
            authBase <- mkAuthenticatedState
            docBase <- mkSampleDocument "doc-m47-p2" "Outline Doc"
            let mdBody :: Text
                mdBody = "# 第一章\n本文\n\n## 第一節\n詳細\n\n# \n末尾"
                mdDoc :: Document
                mdDoc = withDocBody (DocumentBody mdBody) docBase
                plainDoc :: Document
                plainDoc = withDocumentSummary
                    (\ sm -> sm { format = FormatPlainText, lifecycle = sm.lifecycle })
                    (withDocBody (DocumentBody "# Not markdown") docBase)
                stMd :: ClientState
                stMd = withWs (\ ws -> ws { ui = ws.ui { activeMenu = Just MenuEditorToolbar } })
                    (applyDocumentCreated jaMessages (Right mdDoc) authBase)

            -- 1. ToggleOutlinePanel opens unified Inspector on Outline tab, closes overflow menus, and caches headings
            (stOpen, _) <- runActionQueue env [DisplayAct ToggleOutlinePanel] stMd
            wsOpen <- expectWorkspace stOpen
            wsOpen.ui.inspectorTab `shouldBe` Just InspectorOutline
            isMenuOpen MenuEditorToolbar stOpen `shouldBe` False
            isMenuOpen MenuHeader stOpen `shouldBe` False
            wsOpen.editor.outline.hasCachedOutline `shouldBe` True
            map (\ e -> e.heading.sourceLine) wsOpen.editor.outline.cachedOutlineEntries `shouldBe` [1, 4, 7]

            -- 2. JumpToOutlineHeading in ModeEdit (desktop): updates cursorLine, focuses editor, no preview command
            writeIORef cmdsRef []
            (stJumpedEdit, _) <- runActionQueue env [DisplayAct (JumpToOutlineHeading 4 "tt-md-h-第一節")] stOpen
            (activeEditorStatsOrEmpty stJumpedEdit).cursorLine `shouldBe` 4
            readIORef cmdsRef `shouldReturn` [CmdScrollToLine 4 True]

            -- 3. Rendered HTML highlights active heading (L4) and shows untitled fallback for bare '#'
            let openHtml :: Text
                openHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stJumpedEdit (viewClient jaMessages stJumpedEdit)))
            openHtml `shouldSatisfy` Txt.isInfixOf "tt-workspace-has-outline"
            openHtml `shouldSatisfy` Txt.isInfixOf "tt-outline-panel"
            openHtml `shouldSatisfy` Txt.isInfixOf "tt-outline-level-2 tt-outline-item-active"
            openHtml `shouldSatisfy` Txt.isInfixOf "aria-current=\"location\""
            openHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.outlineUntitledHeading

            -- 4. JumpToOutlineHeading in ModeSplit with >250 blocks keeps 250-block cap for early headings
            --    and only expands previewRenderLimit to maxBound when targeting a truncated late heading
            let bigBlocksBody :: Text
                bigBlocksBody = Txt.intercalate "\n\n"
                    (["# 冒頭"] <> [ "段落 " <> Txt.pack (show i) | i <- [1 :: Int .. 260] ] <> ["## 最終節"])
                bigDoc :: Document
                bigDoc = withDocBody (DocumentBody bigBlocksBody) docBase
                stBig :: ClientState
                stBig = applyDocumentCreated jaMessages (Right bigDoc) authBase
            (stBigSplit, _) <- runActionQueue env [DocumentsAct (SetEditorViewMode ModeSplit), DisplayAct ToggleOutlinePanel] stBig
            wsBigSplit <- expectWorkspace stBigSplit
            wsBigSplit.editor.previewCache.previewRenderLimit `shouldBe` 250
            hasHeadingAnchorInBlocks "tt-md-h-冒頭" (map (.block) (take 250 wsBigSplit.editor.previewCache.cachedPreviewBlocks)) `shouldBe` True
            hasHeadingAnchorInBlocks "tt-md-h-最終節" (map (.block) (take 250 wsBigSplit.editor.previewCache.cachedPreviewBlocks)) `shouldBe` False

            writeIORef cmdsRef []
            (stBigEarly, _) <- runActionQueue env [DisplayAct (JumpToOutlineHeading 1 "tt-md-h-冒頭")] stBigSplit
            wsField (.editor.previewCache.previewRenderLimit) stBigEarly `shouldBe` Just 250
            readIORef cmdsRef `shouldReturn`
                [ CmdScrollToLine 1 True
                , CmdScrollPreviewToAnchor "tt-md-h-冒頭"
                ]

            writeIORef cmdsRef []
            (stBigJumped, _) <- runActionQueue env [DisplayAct (JumpToOutlineHeading 523 "tt-md-h-最終節")] stBigEarly
            wsField (.editor.previewCache.previewRenderLimit) stBigJumped `shouldBe` Just maxBound
            readIORef cmdsRef `shouldReturn`
                [ CmdScrollToLine 523 True
                , CmdScrollPreviewToAnchor "tt-md-h-最終節"
                ]

            -- 5. JumpToOutlineHeading in ModePreview does NOT focus hidden editor, still syncs cursor + preview scroll
            (stPrev, _) <- runActionQueue env [DocumentsAct (SetEditorViewMode ModePreview)] stOpen
            writeIORef cmdsRef []
            (stPrevJumped, _) <- runActionQueue env [DisplayAct (JumpToOutlineHeading 4 "tt-md-h-第一節")] stPrev
            (activeEditorStatsOrEmpty stPrevJumped).cursorLine `shouldBe` 4
            readIORef cmdsRef `shouldReturn`
                [ CmdScrollToLine 4 False
                , CmdScrollPreviewToAnchor "tt-md-h-第一節"
                ]

            -- 6. Narrow/coarse mobile jump does NOT force focus (avoids unwanted virtual keyboard popup)
            let stMobile :: ClientState
                stMobile = withDev (\ d -> d { isNarrowViewport = True, hasCoarsePointer = True })
                    $ withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneEditor } }) stOpen
            writeIORef cmdsRef []
            (_, _) <- runActionQueue env [DisplayAct (JumpToOutlineHeading 4 "tt-md-h-第一節")] stMobile
            readIORef cmdsRef `shouldReturn` [CmdScrollToLine 4 False]

            -- 7. Shortcut EvtBuiltinShortcut ScToggleOutline toggles closed, and CloseOutlinePanel closes cleanly
            (stClosedByShortcut, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtBuiltinShortcut ScToggleOutline))] stOpen
            wsField (.ui.inspectorTab) stClosedByShortcut `shouldBe` Just Nothing
            (stReopened, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtBuiltinShortcut ScToggleOutline))] stClosedByShortcut
            wsField (.ui.inspectorTab) stReopened `shouldBe` Just (Just InspectorOutline)
            (stClosed, _) <- runActionQueue env [DisplayAct CloseOutlinePanel] stReopened
            wsField (.ui.inspectorTab) stClosed `shouldBe` Just Nothing

            -- 8. Guards block ToggleOutlinePanel and JumpToOutlineHeading for PlainText, History, Extensions, PaneList, unauthenticated
            let stPlain :: ClientState
                stPlain = applyDocumentCreated jaMessages (Right plainDoc) authBase
                stHistory :: ClientState
                stHistory = withWs (\ ws -> ws { tools = ws.tools { revisionHistory = setRevisionHistoryOpen True ws.tools.revisionHistory } }) stMd
                stExt :: ClientState
                stExt = withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalSettings SettingsTabExtensions) } }) stMd
                stNarrowList :: ClientState
                stNarrowList = withDev (\ d -> d { isNarrowViewport = True })
                    $ withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneList } }) stMd
            forM_ [stPlain, stHistory, stExt, stNarrowList, authBase] $ \ guardedSt -> do
                writeIORef cmdsRef []
                (stAfterToggle, _) <- runActionQueue env [DisplayAct ToggleOutlinePanel, DisplayAct (JumpToOutlineHeading 1 "tt-md-h-x")] guardedSt
                wsField (.ui.inspectorTab) stAfterToggle `shouldBe` Just Nothing
                readIORef cmdsRef `shouldReturn` []

            -- 9. Empty Markdown document shows outline empty hint when open; PlainText shows plain-text hint when explicitly opening Outline tab
            let emptyMdDoc :: Document
                emptyMdDoc = withDocBody (DocumentBody "見出しなしの本文のみ") docBase
                stEmptyMd :: ClientState
                stEmptyMd = applyDocumentCreated jaMessages (Right emptyMdDoc) authBase
            (stEmptyOpen, _) <- runActionQueue env [DisplayAct ToggleOutlinePanel] stEmptyMd
            let emptyHtml :: Text
                emptyHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stEmptyOpen (viewClient jaMessages stEmptyOpen)))
            emptyHtml `shouldSatisfy` Txt.isInfixOf "tt-outline-empty"
            emptyHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.outlineEmptyHint
            let plainHtml :: Text
                plainHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stPlain (viewClient jaMessages stPlain)))
            plainHtml `shouldNotSatisfy` Txt.isInfixOf "tt-inspector-drawer"
            (stPlainOutline, _) <- runActionQueue env [DisplayAct (OpenInspectorTab InspectorOutline)] stPlain
            let plainOutlineHtml :: Text
                plainOutlineHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stPlainOutline (viewClient jaMessages stPlainOutline)))
            plainOutlineHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.inspectorOutlinePlainTextHint


    describe "M48 Phase 1: Writing typography settings, editor options, and Zen mode" $ do
        it "roundtrips M48 DisplaySettings fields with backward-compatible defaults and integrates ScToggleZenMode with zero conflicts" $ do
            -- 1. DisplaySettings M48 typography & editor option JSON codecs
            defaultDisplaySettings.synced.fontFamily `shouldBe` FontFamilyMono
            defaultDisplaySettings.synced.lineHeight `shouldBe` LineHeightNormal
            defaultDisplaySettings.synced.contentWidth `shouldBe` ContentWidthFull
            defaultDisplaySettings.synced.showLineNumbers `shouldBe` True
            defaultDisplaySettings.synced.lineWrapping `shouldBe` True
            defaultDisplaySettings.synced.typewriterScroll `shouldBe` False

            let m48Combinations :: [DisplaySettings]
                m48Combinations =
                    [ defaultDisplaySettings
                        { synced = defaultSyncedDisplayPrefs
                            { fontFamily       = fam
                            , lineHeight       = lh
                            , contentWidth     = cw
                            , showLineNumbers  = ln
                            , lineWrapping     = wr
                            , typewriterScroll = tw
                            }
                        }
                    | fam <- [minBound .. maxBound]
                    , lh  <- [minBound .. maxBound]
                    , cw  <- [minBound .. maxBound]
                    , ln  <- [False, True]
                    , wr  <- [False, True]
                    , tw  <- [False, True]
                    ]
            forM_ m48Combinations $ \ ds ->
                decodeDisplaySettingsJson (encodeDisplaySettingsJson ds) `shouldBe` ds

            -- Invalid/legacy JSON falls back cleanly to safe defaults
            decodeDisplaySettingsJson "{\"fontFamily\":\"unknown\",\"lineHeight\":\"huge\",\"contentWidth\":\"tiny\"}"
                `shouldBe` defaultDisplaySettings
            -- Lenient enum fallback preserves valid sibling fields while rejecting wrong JSON types
            (Aeson.decode "{\"theme\":\"neon\",\"fontSize\":\"large\"}" :: Maybe DisplaySettings)
                `shouldBe` Just (defaultDisplaySettings { synced = defaultSyncedDisplayPrefs { fontSize = FontLarge } })
            (Aeson.decode "{\"theme\":123,\"fontSize\":\"large\"}" :: Maybe DisplaySettings)
                `shouldBe` Nothing
            Aeson.decode (Aeson.encode defaultDisplaySettings)
                `shouldBe` Just (Aeson.toJSON defaultDisplaySettings)
            decodeDisplaySettingsJson "{\"showLineNumbers\":false,\"lineWrapping\":false,\"typewriterScroll\":true}"
                `shouldBe` defaultDisplaySettings
                    { synced = defaultSyncedDisplayPrefs
                        { showLineNumbers  = False
                        , lineWrapping     = False
                        , typewriterScroll = True
                        }
                    }

            -- 2. ScToggleZenMode shortcut catalog, default chord, and EditorBridge codecs
            shortcutIdToKey ScToggleZenMode `shouldBe` "toggle_zen_mode"
            shortcutIdFromKey "toggle_zen_mode" `shouldBe` Just ScToggleZenMode
            encodeShortcutTarget (TargetBuiltin ScToggleZenMode) `shouldBe` "builtin:toggle_zen_mode"
            parseShortcutTarget "builtin:toggle_zen_mode" `shouldBe` Just (TargetBuiltin ScToggleZenMode)
            forM_ [PlatformStandard, PlatformMac] $ \ plat -> do
                let chords = defaultKeyChords plat ScToggleZenMode
                map encodeKeyChord chords `shouldBe` ["Mod+Alt+Z"]
                forM_ chords $ \ ch ->
                    findConflictingTargets plat Map.empty Set.empty (TargetBuiltin ScToggleZenMode) ch
                        `shouldBe` []
                let allIds :: [ShortcutId]
                    allIds = concatMap (map (.shortcutId) . (.entries)) (shortcutCatalog jaMessages plat)
                ScToggleZenMode `shouldSatisfy` (`elem` allIds)

            let optsJson = encodeEditorCommandJson (CmdSetEditorOptions False False True)
            optsJson `shouldSatisfy` Txt.isInfixOf "\"type\":\"setEditorOptions\""
            optsJson `shouldSatisfy` Txt.isInfixOf "\"showLineNumbers\":false"
            optsJson `shouldSatisfy` Txt.isInfixOf "\"lineWrapping\":false"
            optsJson `shouldSatisfy` Txt.isInfixOf "\"typewriterScroll\":true"
            decodeEditorEventJson "{\"type\":\"builtinShortcut\",\"shortcutId\":\"toggle_zen_mode\"}" `shouldBe` Right (EvtBuiltinShortcut ScToggleZenMode)

        it "persists M48 display settings, toggles advanced display bar, manages Zen mode on Markdown/PlainText, and enforces auto-exit invariants" $ do
            savedDsRef <- newIORef ([] :: [DisplaySettings])
            (baseEnv, _, cmdsRef, _, _, _) <- mkFullMockClientEnv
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
            mdDoc <- mkSampleDocument "doc-m48-p1" "Zen執筆テスト"
            let plainDoc :: Document
                plainDoc = withDocumentSummary
                    (\ sm -> sm { format = FormatPlainText, lifecycle = sm.lifecycle })
                    (withDocBody (DocumentBody "プレーンテキスト本文") mdDoc)
                stMd :: ClientState
                stMd = withWs
                    (\ ws -> ws
                        { ui = ws.ui
                            { activeModal  = Just (ModalSettings SettingsTabDisplay)
                            , inspectorTab = Just InspectorOrganize
                            , activeMenu   = Just MenuEditorToolbar
                            }
                        })
                    (applyDocumentCreated jaMessages (Right mdDoc) authBase)

            -- 1. Unified Settings Display tab renders all typography & editor controls directly without an extra Advanced sub-sheet
            let expandedHtml :: Text
                expandedHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stMd (viewClient jaMessages stMd)))
            expandedHtml `shouldSatisfy` Txt.isInfixOf "tt-settings-modal"
            expandedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.displayFontFamilyLabel
            expandedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.displayLineHeightLabel
            expandedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.displayContentWidthLabel
            expandedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.displayLineNumbersLabel
            expandedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.displayLineWrapLabel
            expandedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.displayTypewriterAria

            (stBarClosed, _) <- runActionQueue env [DisplayAct ToggleDisplaySettings] stMd
            settingsModalTabMaybe stBarClosed `shouldBe` Nothing

            -- 2. Typography & editor option setters persist DisplaySettings and dispatch CmdSetEditorOptions
            writeIORef cmdsRef []
            writeIORef savedDsRef []
            (stCustomized, _) <- runActionQueue env
                [ DisplayAct (SetEditorFontFamily FontFamilySerif)
                , DisplayAct (SetEditorLineHeight LineHeightRelaxed)
                , DisplayAct (SetEditorContentWidth ContentWidthReadable)
                , DisplayAct (SetShowLineNumbers False)
                , DisplayAct (SetLineWrapping False)
                , DisplayAct (SetTypewriterScroll True)
                ]
                stMd
            stCustomized.device.displaySettings.synced.fontFamily `shouldBe` FontFamilySerif
            stCustomized.device.displaySettings.synced.lineHeight `shouldBe` LineHeightRelaxed
            stCustomized.device.displaySettings.synced.contentWidth `shouldBe` ContentWidthReadable
            stCustomized.device.displaySettings.synced.showLineNumbers `shouldBe` False
            stCustomized.device.displaySettings.synced.lineWrapping `shouldBe` False
            stCustomized.device.displaySettings.synced.typewriterScroll `shouldBe` True
            savedList <- readIORef savedDsRef
            length savedList `shouldBe` 6
            readIORef cmdsRef `shouldReturn`
                [ CmdSetEditorOptions False True False
                , CmdSetEditorOptions False False False
                , CmdSetEditorOptions False False True
                ]

            -- 3. ToggleZenMode enters Zen mode, closes competing modals/inspector/popovers, renders tt-app-zen & exit button
            (stZen, _) <- runActionQueue env [DisplayAct ToggleZenMode] stCustomized
            wsZen <- expectWorkspace stZen
            wsZen.ui.zenModeActive `shouldBe` True
            settingsModalTabMaybe stZen `shouldBe` Nothing
            wsZen.ui.inspectorTab `shouldBe` Nothing
            isStatsPopoverOpen stZen `shouldBe` False
            isMenuOpen MenuEditorToolbar stZen `shouldBe` False
            let zenHtml :: Text
                zenHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stZen (viewClient jaMessages stZen)))
            zenHtml `shouldSatisfy` Txt.isInfixOf "tt-app-zen"
            zenHtml `shouldSatisfy` Txt.isInfixOf "data-zen-exit=\"true\""

            -- 4. ExitZenMode and EvtBuiltinShortcut ScToggleZenMode toggle cleanly; Zen mode also works on PlainText
            (stExited, _) <- runActionQueue env [DisplayAct ExitZenMode] stZen
            wsField (.ui.zenModeActive) stExited `shouldBe` Just False
            (stViaShortcut, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtBuiltinShortcut ScToggleZenMode))] stExited
            wsField (.ui.zenModeActive) stViaShortcut `shouldBe` Just True
            (stOffShortcut, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtBuiltinShortcut ScToggleZenMode))] stViaShortcut
            wsField (.ui.zenModeActive) stOffShortcut `shouldBe` Just False

            let stPlain :: ClientState
                stPlain = applyDocumentCreated jaMessages (Right plainDoc) authBase
            (stPlainZen, _) <- runActionQueue env [DisplayAct ToggleZenMode] stPlain
            wsField (.ui.zenModeActive) stPlainZen `shouldBe` Just True

            -- 5. Auto-exit invariant: leaving editor or opening History/Extensions exits Zen mode automatically
            (stAfterReturn, _) <- runActionQueue env [DocumentsAct ReturnToList]
                (withDev (\ d -> d { isNarrowViewport = True }) $ withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneEditor } }) stZen)
            wsField (.ui.zenModeActive) stAfterReturn `shouldBe` Just False
            (stAfterExt, _) <- runActionQueue env [ExtensionAct ToggleExtensionsPanel] stZen
            wsField (.ui.zenModeActive) stAfterExt `shouldBe` Just False
            (stUnauthBlocked, _) <- runActionQueue env [DisplayAct ToggleZenMode] authBase
            wsField (.ui.zenModeActive) stUnauthBlocked `shouldBe` Just False


    describe "M48 Phase 2: Split pane resize, desktop sidebar collapse, AST source-line attributes, and scroll sync" $ do
        it "roundtrips M48 Phase 2 DisplaySettings with split ratio clamping and attaches data-source-line to every top-level Markdown block" $ do
            -- 1. DisplaySettings Phase 2 defaults, clamping, and backward-compatible JSON codecs
            defaultDisplaySettings.device.sidebarCollapsed `shouldBe` False
            defaultDisplaySettings.device.splitRatioPercent `shouldBe` defaultSplitRatioPercent
            defaultDisplaySettings.synced.scrollSyncEnabled `shouldBe` True
            clampSplitRatioPercent 5 `shouldBe` 20
            clampSplitRatioPercent 50 `shouldBe` 50
            clampSplitRatioPercent 95 `shouldBe` 80

            let customDs :: DisplaySettings
                customDs = defaultDisplaySettings
                    { synced = defaultSyncedDisplayPrefs { scrollSyncEnabled = False }
                    , device = defaultDeviceLayoutPrefs
                        { sidebarCollapsed  = True
                        , splitRatioPercent = 65
                        }
                    }
            decodeDisplaySettingsJson (encodeDisplaySettingsJson customDs) `shouldBe` customDs
            decodeDisplaySettingsJson "{\"sidebarCollapsed\":true,\"splitRatioPercent\":5,\"scrollSyncEnabled\":false}"
                `shouldBe` defaultDisplaySettings
                    { synced = defaultSyncedDisplayPrefs { scrollSyncEnabled = False }
                    , device = defaultDeviceLayoutPrefs
                        { sidebarCollapsed  = True
                        , splitRatioPercent = 20
                        }
                    }
            decodeDisplaySettingsJson "{\"splitRatioPercent\":99}"
                `shouldBe` setDisplayDevice (defaultDeviceLayoutPrefs { splitRatioPercent = 80 }) defaultDisplaySettings
            decodeEditorEventJson "{\"type\":\"splitRatioChanged\",\"ratio\":62}"
                `shouldBe` Right (EvtSplitRatioChanged 62)

            -- 2. renderLocatedMarkdownBlocksWithFullOptions attaches accurate source-line attrs with/without code copy
            let sampleDoc :: Text
                sampleDoc = Txt.unlines
                    [ "# 見出し1"
                    , ""
                    , "段落の1行目"
                    , "段落の2行目"
                    , ""
                    , "```haskell"
                    , "main = pure ()"
                    , "```"
                    , ""
                    , "> # 引用内見出し"
                    , "> 引用2行目"
                    , ""
                    , "- 箇条書きA"
                    , "  - ネスト項目"
                    , "- 箇条書きB"
                    , ""
                    , "1. 番号1"
                    , "2. 番号2"
                    , ""
                    , "| 列A | 列B |"
                    , "| --- | --- |"
                    , "| 値1 | 値2 |"
                    , ""
                    , "---"
                    ]
                locatedBlocks :: [LocatedMarkdownBlock]
                locatedBlocks = parseMarkdownLocated sampleDoc
                copyCfg :: CodeBlockCopyConfig ClientAction
                copyCfg = CodeBlockCopyConfig
                    { copyLabel     = "コピー"
                    , copyAriaLabel = "コードをコピー"
                    , onCopy        = EditorAct . CopyPreviewCode
                    }
                renderedNoCopy :: Text
                renderedNoCopy = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () (initialClientState bundledExtensions) (renderLocatedMarkdownBlocksWithFullOptions defaultMarkdownPreviewOptions locatedBlocks)))
                renderedWithCopy :: Text
                renderedWithCopy = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () (initialClientState bundledExtensions) (renderLocatedMarkdownBlocksWithFullOptions defaultMarkdownPreviewOptions { mpoCodeCopy = Just copyCfg } locatedBlocks)))

            -- Heading (line 1..1), paragraph (3..4), code block (6..8), quote (10..11),
            -- unordered list with nested child (13..15), ordered list (17..18), table (20..22), thematic break (24..24)
            forM_ [renderedNoCopy, renderedWithCopy] $ \ html -> do
                html `shouldSatisfy` Txt.isInfixOf "id=\"tt-md-h-見出し1\""
                html `shouldSatisfy` Txt.isInfixOf "id=\"tt-md-h-引用内見出し\""
                html `shouldSatisfy` Txt.isInfixOf "data-source-line=\"1\""
                html `shouldSatisfy` Txt.isInfixOf "data-source-line=\"3\""
                html `shouldSatisfy` Txt.isInfixOf "data-source-line-end=\"4\""
                html `shouldSatisfy` Txt.isInfixOf "data-source-line=\"6\""
                html `shouldSatisfy` Txt.isInfixOf "data-source-line-end=\"8\""
                html `shouldSatisfy` Txt.isInfixOf "data-source-line=\"10\""
                html `shouldSatisfy` Txt.isInfixOf "data-source-line-end=\"11\""
                html `shouldSatisfy` Txt.isInfixOf "data-source-line=\"13\""
                html `shouldSatisfy` Txt.isInfixOf "data-source-line-end=\"15\""
                html `shouldSatisfy` Txt.isInfixOf "data-source-line=\"17\""
                html `shouldSatisfy` Txt.isInfixOf "data-source-line-end=\"18\""
                html `shouldSatisfy` Txt.isInfixOf "data-source-line=\"20\""
                html `shouldSatisfy` Txt.isInfixOf "data-source-line-end=\"22\""
                html `shouldSatisfy` Txt.isInfixOf "data-source-line=\"24\""
            -- Top-level block count equals data-source-line attribute count (nested quoted headings & nested lists do not duplicate)
            Txt.count "data-source-line=\"" renderedWithCopy `shouldBe` length locatedBlocks

        it "toggles desktop sidebar collapse, persists split pane ratios and scroll sync, and renders split resizer only in Markdown ModeSplit" $ do
            savedDsRef <- newIORef ([] :: [DisplaySettings])
            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv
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
            doc <- mkSampleDocument "doc-m48-p2" "分割ペイン検証"
            let stBase :: ClientState
                stBase = withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalSettings SettingsTabDisplay) } })
                    (applyDocumentCreated jaMessages (Right doc) authBase)

            -- 1. ToggleDesktopSidebar persists collapsed/expanded state and renders accessible header button + sidebar id
            (stCollapsed, _) <- runActionQueue env [DisplayAct ToggleDesktopSidebar] stBase
            stCollapsed.device.displaySettings.device.sidebarCollapsed `shouldBe` True
            let collapsedHtml :: Text
                collapsedHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () stCollapsed (viewClient jaMessages stCollapsed)))
            collapsedHtml `shouldSatisfy` Txt.isInfixOf "tt-sidebar-toggle-btn"
            collapsedHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-doc-sidebar\""
            collapsedHtml `shouldSatisfy` Txt.isInfixOf "aria-expanded=\"false\""
            collapsedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.actionExpandSidebar
            -- ModeEdit omits split resizer and toolbar scroll-sync quick button
            collapsedHtml `shouldNotSatisfy` Txt.isInfixOf "data-split-resizer=\"true\""
            collapsedHtml `shouldNotSatisfy` Txt.isInfixOf "tt-scroll-sync-btn"

            -- 2. Split ratio setters, ResetSplitRatio, EvtSplitRatioChanged, and SetScrollSyncEnabled
            writeIORef savedDsRef []
            (stSplit, _) <- runActionQueue env
                [ DocumentsAct (SetEditorViewMode ModeSplit)
                , DisplayAct (SetSplitRatioPercent 92)
                , EditorAct (EditorEventReceived (EvtSplitRatioChanged 35))
                , DisplayAct (SetScrollSyncEnabled False)
                ]
                stCollapsed
            stSplit.device.displaySettings.device.splitRatioPercent `shouldBe` 35
            stSplit.device.displaySettings.synced.scrollSyncEnabled `shouldBe` False
            savedSteps <- readIORef savedDsRef
            map (\ ds -> ds.device.splitRatioPercent) savedSteps `shouldBe` [80, 35, 35]
            map (\ ds -> ds.synced.scrollSyncEnabled) savedSteps `shouldBe` [True, True, False]

            -- Duplicate EvtSplitRatioChanged with identical ratio does not trigger redundant storage write
            writeIORef savedDsRef []
            (stSameRatio, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtSplitRatioChanged 35))] stSplit
            stSameRatio.device.displaySettings.device.splitRatioPercent `shouldBe` 35
            readIORef savedDsRef `shouldReturn` []

            -- ModeSplit renders split resizer with ARIA range, scroll-sync toggle button, and data-source-line preview blocks
            let splitHtml :: Text
                splitHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () stSplit (viewClient jaMessages stSplit)))
            splitHtml `shouldSatisfy` Txt.isInfixOf "data-split-resizer=\"true\""
            splitHtml `shouldSatisfy` Txt.isInfixOf "role=\"separator\""
            splitHtml `shouldSatisfy` Txt.isInfixOf "aria-valuenow=\"35\""
            splitHtml `shouldSatisfy` Txt.isInfixOf "tt-scroll-sync-btn"
            splitHtml `shouldSatisfy` Txt.isInfixOf "data-source-line=\"1\""
            splitHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.displayScrollSyncLabel

            -- 3. ResetSplitRatio restores 50%; PlainText also renders split resizer and scroll-sync toggle (M67 Phase 1)
            (stReset, _) <- runActionQueue env [DisplayAct ResetSplitRatio] stSplit
            stReset.device.displaySettings.device.splitRatioPercent `shouldBe` 50
            let stPlainSplit :: ClientState
                stPlainSplit = mapActiveEditor (\ ed -> ed { draft = withDraftFormat FormatPlainText ed.draft }) stReset
                plainSplitHtml :: Text
                plainSplitHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () stPlainSplit (viewClient jaMessages stPlainSplit)))
            plainSplitHtml `shouldSatisfy` Txt.isInfixOf "data-split-resizer=\"true\""
            plainSplitHtml `shouldSatisfy` Txt.isInfixOf "tt-scroll-sync-btn"


    describe "M62 per-document local Markdown preview mode persistence" $ do
        it "roundtrips rememberDocViewMode as device-local DisplaySettings and validates DocumentViewMode / TabDocViewModeUpdated / resolveDocumentViewMode" $ do
            -- 1. rememberDocViewMode defaults True, roundtrips JSON, and stays device-local across synced display updates & logout scrub
            defaultDisplaySettings.device.rememberDocViewMode `shouldBe` True
            (decodeDisplaySettingsJson "{}").device.rememberDocViewMode `shouldBe` True
            let dsOff :: DisplaySettings
                dsOff = setDisplayDevice (defaultDeviceLayoutPrefs { rememberDocViewMode = False }) defaultDisplaySettings
            (decodeDisplaySettingsJson (encodeDisplaySettingsJson dsOff)).device.rememberDocViewMode `shouldBe` False
            let syncedFromServer = extractSyncedDisplaySettings (defaultDisplaySettings { synced = defaultSyncedDisplayPrefs { theme = ThemeDark } })
            (applySyncedDisplaySettings syncedFromServer dsOff).device.rememberDocViewMode `shouldBe` False
            (resetSyncedDisplayToBaseline defaultDisplaySettings dsOff).device.rememberDocViewMode `shouldBe` False

            -- 2. DocumentViewMode JSON & owner-isolated filtering / rename / merge helpers
            maxStoredDocViewModes `shouldBe` 500
            uidAlice <- mkSampleUserId "user-alice"
            uidBob   <- mkSampleUserId "user-bob"
            doc1Id   <- expectRight (mkDocumentId "doc-m62-1")
            doc2Id   <- expectRight (mkDocumentId "doc-m62-2")
            localId  <- expectRight (mkDocumentId "local-m62-1")
            let recOld :: DocumentViewMode
                recOld = DocumentViewMode uidAlice doc1Id ModeSplit sampleUtcTime
                recNew :: DocumentViewMode
                recNew = DocumentViewMode uidAlice doc1Id ModePreview sampleLaterUtcTime
                recBob :: DocumentViewMode
                recBob = DocumentViewMode uidBob doc1Id ModeEdit sampleLaterUtcTime
                listJson :: Text
                listJson =
                    "{\"ok\":true,\"items\":["
                        <> encodeDocumentViewModeJson recOld
                        <> ","
                        <> encodeDocumentViewModeJson recNew
                        <> ","
                        <> encodeDocumentViewModeJson recBob
                        <> "]}"
            decoded <- expectRight (decodeDocumentViewModeListJson listJson)
            filterDocViewModesForUser uidAlice decoded `shouldBe` Map.singleton doc1Id ModePreview
            filterDocViewModesForUser uidBob decoded `shouldBe` Map.singleton doc1Id ModeEdit
            decodeDocumentViewModeListJson "{\"ok\":true,\"items\":[{\"ownerId\":\"user-alice\",\"docId\":\"doc-1\",\"viewMode\":\"unknown\",\"updatedAt\":\"2026-11-20T09:30:00Z\"}]}"
                `shouldSatisfy` isLeftEither

            mergeLoadedDocViewModes (Map.singleton doc1Id ModeSplit) (Map.fromList [(doc1Id, ModePreview), (doc2Id, ModePreview)])
                `shouldBe` Map.fromList [(doc1Id, ModeSplit), (doc2Id, ModePreview)]

            -- renameDocViewModeInMap migrates local -> server id and keeps existing server entry if already set
            renameDocViewModeInMap localId doc1Id (Map.singleton localId ModeSplit)
                `shouldBe` Map.singleton doc1Id ModeSplit
            renameDocViewModeInMap localId doc1Id (Map.fromList [(localId, ModeEdit), (doc1Id, ModePreview)])
                `shouldBe` Map.singleton doc1Id ModePreview

            -- TabDocViewModeUpdated JSON roundtrip
            let tabEv :: TabSyncEvent
                tabEv = TabDocViewModeUpdated uidAlice doc1Id ModeSplit
            decodeTabSyncEventJson (encodeTabSyncEventJson tabEv) `shouldBe` Just tabEv

            -- 3. resolveDocumentViewMode pure contract
            let vmMap :: Map.Map DocumentId EditorViewMode
                vmMap = Map.fromList [(doc1Id, ModeSplit), (doc2Id, ModePreview)]
            resolveDocumentViewMode defaultDisplaySettings False vmMap doc1Id FormatMarkdown `shouldBe` (ModeSplit, False)
            resolveDocumentViewMode defaultDisplaySettings True  vmMap doc1Id FormatMarkdown `shouldBe` (ModeEdit, True)
            resolveDocumentViewMode defaultDisplaySettings True  vmMap doc2Id FormatMarkdown `shouldBe` (ModePreview, False)
            resolveDocumentViewMode defaultDisplaySettings False vmMap localId FormatMarkdown `shouldBe` (ModeEdit, False)
            resolveDocumentViewMode defaultDisplaySettings False vmMap doc1Id FormatPlainText `shouldBe` (ModeSplit, False)
            resolveDocumentViewMode defaultDisplaySettings True  vmMap doc1Id FormatPlainText `shouldBe` (ModeEdit, True)
            resolveDocumentViewMode dsOff False vmMap doc1Id FormatMarkdown `shouldBe` (ModeEdit, False)
            resolveDocumentViewMode dsOff False vmMap doc1Id FormatPlainText `shouldBe` (ModeEdit, False)

        it "remembers preview modes per Markdown document via explicit switches, opens unremembered docs in ModeEdit, and never overwrites memory on plain-text or narrow fallbacks" $ do
            sessionAlice <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            docA <- mkSampleDocument "doc-m62-a" "文書A"
            docB <- mkSampleDocument "doc-m62-b" "文書B"
            docPBase <- mkSampleDocument "doc-m62-p" "プレーン文書"
            let docP :: Document
                docP = withDocumentSummary
                    (\ sm -> sm { format = FormatPlainText, lifecycle = sm.lifecycle })
                    (withDocBody (DocumentBody "plain text body") docPBase)
            savedVmRef <- newIORef ([] :: [DocumentViewMode])
            tabEvRef   <- newIORef ([] :: [TabSyncEvent])
            (baseEnv, _, cmdRef) <- mkMockClientEnv $ \ req ->
                if Txt.isSuffixOf (toText docA.id) req.url
                    then pure (Right (mkHttpResponse 200 (encodeStrict docA)))
                    else if Txt.isSuffixOf (toText docB.id) req.url
                        then pure (Right (mkHttpResponse 200 (encodeStrict docB)))
                        else if Txt.isSuffixOf (toText docP.id) req.url
                            then pure (Right (mkHttpResponse 200 (encodeStrict docP)))
                            else pure (Right (mkHttpResponse 200 "{\"documents\":[],\"total\":0}"))
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { putDocViewMode    = \ rec -> modifyIORef' savedVmRef (\ xs -> xs <> [rec])
                        , broadcastTabEvent = \ ev -> modifyIORef' tabEvRef (\ xs -> xs <> [ev])
                        }
                    }
                st0 :: ClientState
                st0 = mkAuthenticatedStateFor sessionAlice

            -- Open Doc A (unremembered -> ModeEdit, no write), switch to ModeSplit -> persisted & broadcast
            (stA0, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument docA.id)] st0
            wsField (.editor.editorViewMode) stA0 `shouldBe` Just ModeEdit
            readIORef savedVmRef `shouldReturn` []

            (stASplit, _) <- runActionQueue env [DocumentsAct (SetEditorViewMode ModeSplit)] stA0
            wsASplit <- expectWorkspace stASplit
            wsASplit.editor.editorViewMode `shouldBe` ModeSplit
            Map.lookup docA.id wsASplit.cache.docViewModes `shouldBe` Just ModeSplit
            saved1 <- readIORef savedVmRef
            map (\ r -> (r.docId, r.viewMode)) saved1 `shouldBe` [(docA.id, ModeSplit)]
            tabEvs1 <- readIORef tabEvRef
            tabEvs1 `shouldContain` [TabDocViewModeUpdated sessionAlice.user.id docA.id ModeSplit]

            -- Switch to unremembered Doc B -> opens in ModeEdit (no spurious write), then toggle via shortcut twice -> ModePreview
            writeIORef savedVmRef []
            (stB0, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument docB.id)] stASplit
            wsField (.editor.editorViewMode) stB0 `shouldBe` Just ModeEdit
            readIORef savedVmRef `shouldReturn` []
            (stBPrev, _) <- runActionQueue env
                [ EditorAct (EditorEventReceived (EvtBuiltinShortcut ScTogglePreview))
                , EditorAct (EditorEventReceived (EvtBuiltinShortcut ScTogglePreview))
                ]
                stB0
            wsBPrev <- expectWorkspace stBPrev
            wsBPrev.editor.editorViewMode `shouldBe` ModePreview
            Map.lookup docB.id wsBPrev.cache.docViewModes `shouldBe` Just ModePreview

            -- Switch back to Doc A -> restores ModeSplit with preview cache; switch to Doc B -> restores ModePreview without autoFocus & closes search
            writeIORef savedVmRef []
            (stARestored, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument docA.id)] stBPrev
            wsARestored <- expectWorkspace stARestored
            wsARestored.editor.editorViewMode `shouldBe` ModeSplit
            wsARestored.editor.previewCache.hasCachedPreview `shouldBe` True
            readIORef savedVmRef `shouldReturn` []

            let stARestoredWithSearch :: ClientState
                stARestoredWithSearch = withWs (\ ws -> ws { editor = ws.editor { searchPanel = setSearchPanelOpen True ws.editor.searchPanel } }) stARestored
            writeIORef cmdRef []
            (stBRestored, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument docB.id)] stARestoredWithSearch
            wsBRestored <- expectWorkspace stBRestored
            wsBRestored.editor.editorViewMode `shouldBe` ModePreview
            wsBRestored.editor.searchPanel.isOpen `shouldBe` True
            wsBRestored.editor.searchPanel.showReplace `shouldBe` False
            cmdsB <- readIORef cmdRef
            case cmdsB of
                (CmdClearSearch : CmdSyncDocument p : _) | p.docId == toText docB.id ->
                    p.autoFocus `shouldBe` False
                other -> expectationFailure ("Expected CmdClearSearch followed by CmdSyncDocument (autoFocus=False), got: " <> show other)

            -- Plain-text format switch preserves current ModeSplit and remembered memory (M67 Phase 1),
            -- and PlainText documents independently remember their own preview mode
            writeIORef savedVmRef []
            (stAPlain, _) <- runActionQueue env [DocumentsAct (UpdateDraftFormat FormatPlainText)] stARestored
            wsAPlain <- expectWorkspace stAPlain
            wsAPlain.editor.editorViewMode `shouldBe` ModeSplit
            wsAPlain.editor.previewCache.cachedPreviewFormat `shouldBe` FormatPlainText
            Map.lookup docA.id wsAPlain.cache.docViewModes `shouldBe` Just ModeSplit
            readIORef savedVmRef `shouldReturn` []
            (stABackMd, _) <- runActionQueue env [DocumentsAct (UpdateDraftFormat FormatMarkdown)] stAPlain
            wsABackMd <- expectWorkspace stABackMd
            wsABackMd.editor.editorViewMode `shouldBe` ModeSplit
            wsABackMd.editor.previewCache.cachedPreviewFormat `shouldBe` FormatMarkdown
            readIORef savedVmRef `shouldReturn` []

            (stP, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument docP.id)] stARestored
            wsField (.editor.editorViewMode) stP `shouldBe` Just ModeEdit
            (stPPrev, _) <- runActionQueue env [DocumentsAct (SetEditorViewMode ModePreview)] stP
            wsPPrev <- expectWorkspace stPPrev
            wsPPrev.editor.editorViewMode `shouldBe` ModePreview
            Map.lookup docP.id wsPPrev.cache.docViewModes `shouldBe` Just ModePreview
            writeIORef savedVmRef []
            (stAAfterP, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument docA.id)] stPPrev
            wsField (.editor.editorViewMode) stAAfterP `shouldBe` Just ModeSplit
            readIORef savedVmRef `shouldReturn` []
            (stPRestored, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument docP.id)] stAAfterP
            wsPRestored <- expectWorkspace stPRestored
            wsPRestored.editor.editorViewMode `shouldBe` ModePreview
            wsPRestored.editor.previewCache.cachedPreviewFormat `shouldBe` FormatPlainText
            readIORef savedVmRef `shouldReturn` []

            -- Narrow viewport resize temporarily falls back ModeSplit -> ModeEdit without overwriting memory,
            -- blocks explicit ModeSplit writes on narrow, and restores ModeSplit on widening back
            (stNarrow, _) <- runActionQueue env [LifecycleAct (ViewportNarrowChanged True)] stARestored
            wsNarrow <- expectWorkspace stNarrow
            wsNarrow.editor.editorViewMode `shouldBe` ModeEdit
            wsNarrow.editor.splitFallbackSuppressed `shouldBe` True
            Map.lookup docA.id wsNarrow.cache.docViewModes `shouldBe` Just ModeSplit
            readIORef savedVmRef `shouldReturn` []

            (stNarrowBlocked, _) <- runActionQueue env [DocumentsAct (SetEditorViewMode ModeSplit)] stNarrow
            wsNarrowBlocked <- expectWorkspace stNarrowBlocked
            wsNarrowBlocked.editor.editorViewMode `shouldBe` ModeEdit
            Map.lookup docA.id wsNarrowBlocked.cache.docViewModes `shouldBe` Just ModeSplit
            readIORef savedVmRef `shouldReturn` []

            (stWideAgain, _) <- runActionQueue env [LifecycleAct (ViewportNarrowChanged False)] stNarrowBlocked
            wsWideAgain <- expectWorkspace stWideAgain
            wsWideAgain.editor.editorViewMode `shouldBe` ModeSplit
            wsWideAgain.editor.splitFallbackSuppressed `shouldBe` False
            wsWideAgain.editor.previewCache.hasCachedPreview `shouldBe` True

            -- Opening a ModeSplit-remembered doc directly while narrow falls back safely and keeps memory intact
            let stNarrowIdle :: ClientState
                stNarrowIdle = withDev (\ d -> d { isNarrowViewport = True })
                    $ withWs (\ ws -> ws { editor = ws.editor { activeEditor = Nothing, editorViewMode = ModeEdit } }) stARestored
            (stOpenedNarrow, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument docA.id)] stNarrowIdle
            wsOpenedNarrow <- expectWorkspace stOpenedNarrow
            wsOpenedNarrow.editor.editorViewMode `shouldBe` ModeEdit
            wsOpenedNarrow.editor.splitFallbackSuppressed `shouldBe` True
            Map.lookup docA.id wsOpenedNarrow.cache.docViewModes `shouldBe` Just ModeSplit

        it "toggles device-local rememberDocViewMode in advanced display settings UI without mutating stored records or server prefs sync" $ do
            sessionAlice <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            docA <- mkSampleDocument "doc-m62-toggle" "切替テスト"
            savedDsRef <- newIORef ([] :: [DisplaySettings])
            savedVmRef <- newIORef ([] :: [DocumentViewMode])
            (baseEnv, _, _) <- mkMockClientEnv $ \ req ->
                if Txt.isSuffixOf (toText docA.id) req.url
                    then pure (Right (mkHttpResponse 200 (encodeStrict docA)))
                    else pure (Right (mkHttpResponse 200 "{\"documents\":[],\"total\":0}"))
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { saveDisplaySettings = \ ds -> modifyIORef' savedDsRef (\ xs -> xs <> [ds])
                        , putDocViewMode      = \ rec -> modifyIORef' savedVmRef (\ xs -> xs <> [rec])
                        }
                    }
                st0 :: ClientState
                st0 = withWs
                    (\ ws -> ws
                        { cache = ws.cache { docViewModes = Map.singleton docA.id ModeSplit }
                        , ui    = ws.ui { activeModal = Just (ModalSettings SettingsTabDisplay) }
                        })
                    (mkAuthenticatedStateFor sessionAlice)

            -- UI renders the device-local remember toggle in advanced display settings
            let htmlOn :: Text
                htmlOn = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () st0 (viewClient jaMessages st0)))
            htmlOn `shouldSatisfy` Txt.isInfixOf "tt-display-remember-view-mode-group"
            htmlOn `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.displayRememberViewModeLabel
            htmlOn `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.displayRememberViewModeOn
            htmlOn `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.displayRememberViewModeOff

            -- Turning OFF saves DisplaySettings locally without marking server prefs dirty
            (stOff, _) <- runActionQueue env [DisplayAct (SetRememberDocViewMode False)] st0
            stOff.device.displaySettings.device.rememberDocViewMode `shouldBe` False
            wsField (.account.prefsSync.prefsDirty) stOff `shouldBe` Just False
            savedDs <- readIORef savedDsRef
            map (\ ds -> ds.device.rememberDocViewMode) savedDs `shouldBe` [False]

            -- While OFF, opening Doc A opens in ModeEdit, and manual switches do NOT overwrite stored ModeSplit
            (stOffOpened, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument docA.id)] stOff
            wsField (.editor.editorViewMode) stOffOpened `shouldBe` Just ModeEdit
            (stOffSwitched, _) <- runActionQueue env [DocumentsAct (SetEditorViewMode ModePreview)] stOffOpened
            wsOffSwitched <- expectWorkspace stOffSwitched
            wsOffSwitched.editor.editorViewMode `shouldBe` ModePreview
            Map.lookup docA.id wsOffSwitched.cache.docViewModes `shouldBe` Just ModeSplit
            readIORef savedVmRef `shouldReturn` []

            -- Turning ON again and reopening Doc A (after leaving Doc A) restores the preserved ModeSplit
            (stBackOn, _) <- runActionQueue env [DisplayAct (SetRememberDocViewMode True)] stOffSwitched
            (stRestored, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument docA.id)] (withWs (\ ws -> ws { editor = ws.editor { activeEditor = Nothing } }) stBackOn)
            wsField (.editor.editorViewMode) stRestored `shouldBe` Just ModeSplit

        it "waits for DocViewModesLoaded at bootstrap, applies delayed loads to untouched open docs, and protects already-touched docs" $ do
            sessionAlice <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            docA <- mkSampleDocument "doc-m62-boot" "起動ディープリンク"
            (baseEnv, _, cmdRef) <- mkMockClientEnv $ \ req ->
                if Txt.isSuffixOf (toText docA.id) req.url
                    then pure (Right (mkHttpResponse 200 (encodeStrict docA)))
                    else pure (Right (mkHttpResponse 200 "{\"documents\":[],\"total\":0}"))
            let savedVm :: DocumentViewMode
                savedVm = DocumentViewMode sessionAlice.user.id docA.id ModePreview sampleUtcTime
                bootState :: ClientState
                bootState = withDev
                    (\ d -> d
                        { routing = d.routing
                            { initialRoutePending  = False
                            , pendingDeepLinkDocId = Just docA.id
                            }
                        })
                    $ withWs
                        (\ ws -> ws
                            { drafts  = ws.drafts { draftsLoading = True }
                            , cache   = ws.cache
                                { offlineStoreLoading = True
                                , docViewModesLoading = True
                                }
                            , cursorState = ws.cursorState { cursorPositionsLoading = True }
                            })
                        (mkAuthenticatedStateFor sessionAlice)

            -- Waiting on DocViewModesLoaded even after offline/drafts/cursors arrive
            (stStillWaiting, _) <- runActionQueue baseEnv
                [ OfflineSyncAct (OfflineSummariesLoaded (mkSessionSeq 1) (Right []) (Right []) (Right []))
                , OfflineSyncAct (DraftsLoaded (mkSessionSeq 1) (Right []))
                , OfflineSyncAct (CursorPositionsLoaded (mkSessionSeq 1) sessionAlice.user.id (Right []))
                ]
                bootState
            selectedDocumentMaybe stStillWaiting `shouldBe` Nothing
            wsField (.cache.docViewModesLoading) stStillWaiting `shouldBe` Just True

            -- Once DocViewModesLoaded arrives, deep-link doc opens immediately in remembered ModePreview
            (stBootOpened, _) <- runActionQueue baseEnv
                [ OfflineSyncAct (DocViewModesLoaded (mkSessionSeq 1) sessionAlice.user.id (Right [savedVm])) ]
                stStillWaiting
            wsBootOpened <- expectWorkspace stBootOpened
            wsBootOpened.cache.docViewModesLoading `shouldBe` False
            selectedDocId stBootOpened `shouldBe` Just docA.id
            wsBootOpened.editor.editorViewMode `shouldBe` ModePreview
            wsBootOpened.editor.previewCache.hasCachedPreview `shouldBe` True

            -- Delayed DocViewModesLoaded after manual open applies to untouched doc (retaining preview search with replace hidden)
            let stManualOpen :: ClientState
                stManualOpen = withWs
                    (\ ws -> ws
                        { editor = ws.editor
                            { activeEditor   = Just (mkCleanActiveEditor docA)
                            , editorViewMode = ModeEdit
                            , searchPanel    = setSearchPanelOpen True emptySearchPanelState
                            }
                        , cache  = ws.cache { docViewModesLoading = True }
                        })
                    (mkAuthenticatedStateFor sessionAlice)
            writeIORef cmdRef []
            (stDelayedApplied, _) <- runActionQueue baseEnv
                [ OfflineSyncAct (DocViewModesLoaded (mkSessionSeq 1) sessionAlice.user.id (Right [savedVm])) ]
                stManualOpen
            wsDelayedApplied <- expectWorkspace stDelayedApplied
            wsDelayedApplied.editor.editorViewMode `shouldBe` ModePreview
            wsDelayedApplied.editor.searchPanel.isOpen `shouldBe` True
            wsDelayedApplied.editor.searchPanel.showReplace `shouldBe` False
            wsDelayedApplied.editor.previewCache.hasCachedPreview `shouldBe` True
            readIORef cmdRef `shouldReturn` [CmdClearSearch]

            -- If user already switched mode manually before DocViewModesLoaded arrives, delayed load must NOT overwrite
            let stManualTouched :: ClientState
                stManualTouched = withWs
                    (\ ws -> ws
                        { editor = ws.editor { editorViewMode = ModeSplit }
                        , cache  = ws.cache
                            { docViewModes          = Map.singleton docA.id ModeSplit
                            , viewModeTouchedDocIds = Set.singleton docA.id
                            }
                        })
                    stManualOpen
            (stProtected, _) <- runActionQueue baseEnv
                [ OfflineSyncAct (DocViewModesLoaded (mkSessionSeq 1) sessionAlice.user.id (Right [savedVm])) ]
                stManualTouched
            wsProtected <- expectWorkspace stProtected
            wsProtected.editor.editorViewMode `shouldBe` ModeSplit
            Map.lookup docA.id wsProtected.cache.docViewModes `shouldBe` Just ModeSplit

        it "handles local-* ID promotion rename, soft-delete retention, permanent-delete cleanup, multi-tab sync, and logout reset" $ do
            sessionAlice <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            localId <- expectRight (mkDocumentId "local-m62-promo")
            promotedDoc <- mkSampleDocument "doc-m62-promoted" "昇格後文書"
            trashedDocBase <- mkSampleDocument "doc-m62-trashed" "ゴミ箱文書"
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleLaterUtcTime) trashedDocBase
                localDoc :: Document
                localDoc = Document
                    { summary = DocumentSummary
                        { id        = localId
                        , title     = promotedDoc.title
                        , format    = FormatMarkdown
                        , folder    = Nothing
                        , tags      = emptyTagSet
                        , lifecycle = DocActive False
                        , revision  = initialRevisionNumber
                        , createdAt = sampleUtcTime
                        , updatedAt = sampleUtcTime
                        }
                    , body = promotedDoc.body
                    }
            renamesRef <- newIORef ([] :: [(UserId, DocumentId, DocumentId)])
            deletesRef <- newIORef ([] :: [(UserId, DocumentId)])
            clearedRef <- newIORef ([] :: [UserId])
            (baseEnv, _, _) <- mkMockClientEnv $ \ req ->
                if req.method == MethodDelete || Txt.isSuffixOf "/logout" req.url
                    then pure (Right (mkHttpResponse 204 ""))
                    else if Txt.isSuffixOf (toText trashedDoc.id) req.url
                        then pure (Right (mkHttpResponse 200 (encodeStrict trashedDoc)))
                        else pure (Right (mkHttpResponse 200 (encodeStrict promotedDoc)))
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { renameDocViewMode    = \ u o n -> modifyIORef' renamesRef (\ xs -> xs <> [(u, o, n)])
                        , deleteDocViewMode    = \ u d -> modifyIORef' deletesRef (\ xs -> xs <> [(u, d)])
                        , clearUserOfflineData = \ u -> modifyIORef' clearedRef (\ xs -> xs <> [u])
                        }
                    }
                stLocal :: ClientState
                stLocal = withDev
                    (\ d -> d { displaySettings = setDisplayDevice (defaultDeviceLayoutPrefs { rememberDocViewMode = False }) defaultDisplaySettings })
                    $ withWs
                        (\ ws -> ws
                            { editor = ws.editor
                                { activeEditor   = Just (mkCleanActiveEditor localDoc)
                                , editorViewMode = ModeSplit
                                }
                            , cache  = ws.cache { docViewModes = Map.fromList [(localId, ModeSplit), (trashedDoc.id, ModePreview)] }
                            })
                        (mkAuthenticatedStateFor sessionAlice)

            -- 1. local-* -> server id promotion renames docViewModes in state and IndexedDB
            (stPromoted, _) <- runActionQueue env
                [ DocumentsAct (DocumentSaved (mkSessionSeq 1) localId (Right promotedDoc)) ]
                stLocal
            wsPromoted <- expectWorkspace stPromoted
            Map.lookup localId wsPromoted.cache.docViewModes `shouldBe` Nothing
            Map.lookup promotedDoc.id wsPromoted.cache.docViewModes `shouldBe` Just ModeSplit
            readIORef renamesRef `shouldReturn` [(sessionAlice.user.id, localId, promotedDoc.id)]

            -- 2. Soft-deleted (trashed) Markdown document retains and restores its remembered ModePreview when enabled
            let stForTrash :: ClientState
                stForTrash = withDev
                    (\ d -> d { displaySettings = setDisplayDevice (defaultDeviceLayoutPrefs { rememberDocViewMode = True }) defaultDisplaySettings })
                    stPromoted
            (stTrashedOpened, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument trashedDoc.id)] stForTrash
            wsField (.editor.editorViewMode) stTrashedOpened `shouldBe` Just ModePreview

            -- 3. Multi-tab TabDocViewModeUpdated updates map without forcing current tab's active editorViewMode
            (stAfterTabEv, _) <- runActionQueue env
                [ OfflineSyncAct (TabEventReceived (TabDocViewModeUpdated sessionAlice.user.id trashedDoc.id ModeEdit)) ]
                stTrashedOpened
            wsAfterTabEv <- expectWorkspace stAfterTabEv
            wsAfterTabEv.editor.editorViewMode `shouldBe` ModePreview
            Map.lookup trashedDoc.id wsAfterTabEv.cache.docViewModes `shouldBe` Just ModeEdit

            -- 4. Permanent delete cleans up state map & calls deleteDocViewMode
            (stAfterPermDel, _) <- runActionQueue env
                [ DocumentsAct (DocumentPermanentlyDeleted (mkSessionSeq 1) promotedDoc.id (Right ())) ]
                stAfterTabEv
            wsField (Map.lookup promotedDoc.id . (.cache.docViewModes)) stAfterPermDel `shouldBe` Just Nothing
            readIORef deletesRef `shouldReturn` [(sessionAlice.user.id, promotedDoc.id)]

            -- 5. Logout drops WorkspaceState (including docViewModes), invokes clearUserOfflineData, and preserves device-local rememberDocViewMode
            let stBeforeLogout :: ClientState
                stBeforeLogout = withDev
                    (\ d -> d { displaySettings = setDisplayDevice (defaultDeviceLayoutPrefs { rememberDocViewMode = False }) defaultDisplaySettings })
                    stAfterPermDel
            (stLoggedOut, _) <- runActionQueue env [AuthAct RequestLogout] stBeforeLogout
            isUnauthenticatedSession stLoggedOut `shouldBe` True
            workspaceMaybe stLoggedOut `shouldBe` Nothing
            stLoggedOut.device.displaySettings.device.rememberDocViewMode `shouldBe` False
            readIORef clearedRef `shouldReturn` [sessionAlice.user.id]

        it "guards InitialRouteLoaded and offline sync until DocViewModesLoaded, handles palette vertical toggle, conflict apply/merge, bulk trash, local discard, TabDocSaved/TabDocDeleted, and 401 expiry" $ do
            sessionAlice <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            docA <- mkSampleDocument "doc-m62-reg-a" "回帰文書A"
            docB <- mkSampleDocument "doc-m62-reg-b" "回帰文書B"
            localId <- expectRight (mkDocumentId "local-m62-sync")
            promotedDoc <- mkSampleDocument "doc-m62-sync-srv" "同期昇格文書"
            localDiscardId <- expectRight (mkDocumentId "local-m62-discard")
            let mkLocalDoc :: DocumentId -> Document
                mkLocalDoc did = Document
                    { summary = DocumentSummary
                        { id        = did
                        , title     = promotedDoc.title
                        , format    = FormatMarkdown
                        , folder    = Nothing
                        , tags      = emptyTagSet
                        , lifecycle = DocActive False
                        , revision  = initialRevisionNumber
                        , createdAt = sampleUtcTime
                        , updatedAt = sampleUtcTime
                        }
                    , body = promotedDoc.body
                    }
                localDoc :: Document
                localDoc = mkLocalDoc localId
                mkPending :: DocumentId -> Bool -> DocumentTitle -> DocumentBody -> PendingSyncSave
                mkPending did isLocal t b = PendingSyncSave
                    { docId         = did
                    , ownerId       = sessionAlice.user.id
                    , title         = t
                    , body          = b
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = initialRevisionNumber
                    , baseUpdatedAt = Just sampleUtcTime
                    , baseMetadata  = Nothing
                    , isLocalCreate = isLocal
                    , queuedAt      = sampleUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                pendingLocal :: PendingSyncSave
                pendingLocal = mkPending localId True localDoc.title localDoc.body
                conflictB :: SyncConflict
                conflictB = SyncConflict
                    { docId      = docB.id
                    , ownerId    = sessionAlice.user.id
                    , localSave  = mkPending docB.id False docB.title (DocumentBody "# ローカル競合版")
                    , detectedAt = sampleLaterUtcTime
                    , reason     = "revision mismatch"
                    , kind       = ConflictRevisionMismatch
                    }
            savedVmRef <- newIORef ([] :: [DocumentViewMode])
            renamesRef <- newIORef ([] :: [(UserId, DocumentId, DocumentId)])
            deletesRef <- newIORef ([] :: [(UserId, DocumentId)])
            clearedRef <- newIORef ([] :: [UserId])
            httpReqsRef <- newIORef ([] :: [HttpRequest])
            (baseEnv, _, cmdRef) <- mkMockClientEnv $ \ req -> do
                modifyIORef' httpReqsRef (\ xs -> xs <> [req])
                if Txt.isSuffixOf "/api/documents" req.url && req.method == MethodPost
                    then pure (Right (mkHttpResponse 201 (encodeStrict promotedDoc)))
                    else if Txt.isSuffixOf (toText docA.id) req.url
                        then pure (Right (mkHttpResponse 200 (encodeStrict docA)))
                        else if Txt.isSuffixOf (toText docB.id) req.url
                            then pure (Right (mkHttpResponse 200 (encodeStrict docB)))
                            else pure (Right (mkHttpResponse 200 "{\"documents\":[],\"total\":0}"))
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { putDocViewMode       = \ rec -> modifyIORef' savedVmRef (\ xs -> xs <> [rec])
                        , renameDocViewMode    = \ u o n -> modifyIORef' renamesRef (\ xs -> xs <> [(u, o, n)])
                        , deleteDocViewMode    = \ u d -> modifyIORef' deletesRef (\ xs -> xs <> [(u, d)])
                        , clearUserOfflineData = \ u -> modifyIORef' clearedRef (\ xs -> xs <> [u])
                        }
                    }
                savedVmA :: DocumentViewMode
                savedVmA = DocumentViewMode sessionAlice.user.id docA.id ModePreview sampleUtcTime
                savedVmLocal :: DocumentViewMode
                savedVmLocal = DocumentViewMode sessionAlice.user.id localId ModeSplit sampleUtcTime

            -- 1. Critical #1: InitialRouteLoaded arriving while docViewModesLoading=True must wait for DocViewModesLoaded
            let stBootRoute :: ClientState
                stBootRoute = withDev (\ d -> d { routing = d.routing { initialRoutePending = True } })
                    $ withWs
                        (\ ws -> ws
                            { drafts  = ws.drafts { draftsLoading = False }
                            , cache   = ws.cache
                                { offlineStoreLoading = False
                                , docViewModesLoading = True
                                }
                            , cursorState = ws.cursorState { cursorPositionsLoading = False }
                            })
                        (mkAuthenticatedStateFor sessionAlice)
            (stAfterRoute, _) <- runActionQueue env [LifecycleAct (InitialRouteLoaded ("/documents/" <> toText docA.id))] stBootRoute
            selectedDocumentMaybe stAfterRoute `shouldBe` Nothing
            stAfterRoute.device.routing.pendingDeepLinkDocId `shouldBe` Just docA.id
            (stAfterVmBoot, _) <- runActionQueue env [OfflineSyncAct (DocViewModesLoaded (mkSessionSeq 1) sessionAlice.user.id (Right [savedVmA]))] stAfterRoute
            selectedDocId stAfterVmBoot `shouldBe` Just docA.id
            wsField (.editor.editorViewMode) stAfterVmBoot `shouldBe` Just ModePreview

            -- 2. Critical #2: Offline sync (NetworkOnline / TriggerSyncQueue) must wait for docViewModesLoading=False,
            --    then promote local-* -> server id and migrate docViewModes & viewModeTouchedDocIds cleanly
            writeIORef httpReqsRef []
            writeIORef renamesRef []
            let stPendingBoot :: ClientState
                stPendingBoot = withDev
                    (\ d -> d
                        { routing       = d.routing { initialRoutePending = False }
                        , networkStatus = NetworkOffline
                        })
                    $ withWs
                        (\ ws -> ws
                            { drafts  = ws.drafts { draftsLoading = False }
                            , cache   = ws.cache
                                { offlineStoreLoading   = False
                                , docViewModesLoading   = True
                                , cachedDocLru          = lruCacheSingleton localId (CachedDocument sessionAlice.user.id localDoc sampleUtcTime)
                                , cachedDocSummaries    = Map.singleton localId (CachedDocumentSummary sessionAlice.user.id (toDocumentSummary localDoc) sampleUtcTime)
                                , viewModeTouchedDocIds = Set.singleton localId
                                }
                            , sync    = ws.sync { pendingSaves = Map.singleton localId pendingLocal }
                            , cursorState = ws.cursorState { cursorPositionsLoading = False }
                            })
                        (mkAuthenticatedStateFor sessionAlice)
            (stBlockedSync, _) <- runActionQueue env [OfflineSyncAct (NetworkStatusChanged NetworkOnline), OfflineSyncAct TriggerSyncQueue] stPendingBoot
            wsField (.sync.syncingDocId) stBlockedSync `shouldBe` Just Nothing
            reqsWhileWaiting <- readIORef httpReqsRef
            any (\ r -> r.method == MethodPost && Txt.isSuffixOf "/api/documents" r.url) reqsWhileWaiting `shouldBe` False

            (stAfterSyncVm, _) <- runActionQueue env [OfflineSyncAct (DocViewModesLoaded (mkSessionSeq 1) sessionAlice.user.id (Right [savedVmLocal]))] stBlockedSync
            wsAfterSyncVm <- expectWorkspace stAfterSyncVm
            Map.lookup localId wsAfterSyncVm.cache.docViewModes `shouldBe` Nothing
            Map.lookup promotedDoc.id wsAfterSyncVm.cache.docViewModes `shouldBe` Just ModeSplit
            Set.member promotedDoc.id wsAfterSyncVm.cache.viewModeTouchedDocIds `shouldBe` True
            readIORef renamesRef `shouldReturn` [(sessionAlice.user.id, localId, promotedDoc.id)]

            -- 3. TabDocSaved promotion also renames docViewModes & viewModeTouchedDocIds
            writeIORef renamesRef []
            let stTabPromote :: ClientState
                stTabPromote = withWs
                    (\ ws -> ws
                        { cache = ws.cache
                            { docViewModes          = Map.singleton localId ModePreview
                            , viewModeTouchedDocIds = Set.singleton localId
                            }
                        })
                    (mkAuthenticatedStateFor sessionAlice)
            (stAfterTabPromote, _) <- runActionQueue env
                [ OfflineSyncAct (TabEventReceived (TabDocSaved sessionAlice.user.id (Just localId) promotedDoc.id initialRevisionNumber)) ]
                stTabPromote
            wsAfterTabPromote <- expectWorkspace stAfterTabPromote
            Map.lookup localId wsAfterTabPromote.cache.docViewModes `shouldBe` Nothing
            Map.lookup promotedDoc.id wsAfterTabPromote.cache.docViewModes `shouldBe` Just ModePreview
            Set.member promotedDoc.id wsAfterTabPromote.cache.viewModeTouchedDocIds `shouldBe` True
            readIORef renamesRef `shouldReturn` [(sessionAlice.user.id, localId, promotedDoc.id)]

            -- 4. Major #2: ApplyConflictLocalCopy from another doc never leaks ModePreview or splitFallbackSuppressed;
            --    ConflictMergeSaved opening fresh doc restores remembered view mode & clears search if ModePreview
            let stConflictFromOther :: ClientState
                stConflictFromOther = withWs
                    (\ ws -> ws
                        { editor = ws.editor
                            { activeEditor            = Just (mkCleanActiveEditor docA)
                            , editorViewMode          = ModePreview
                            , splitFallbackSuppressed = True
                            }
                        , cache  = ws.cache
                            { cachedDocLru = lruCacheSingleton docB.id (CachedDocument sessionAlice.user.id docB sampleUtcTime)
                            }
                        , sync   = ws.sync { syncConflicts = Map.singleton docB.id conflictB }
                        })
                    (mkAuthenticatedStateFor sessionAlice)
            (stAppliedConflict, _) <- runActionQueue env [OfflineSyncAct (ApplyConflictLocalCopy docB.id)] stConflictFromOther
            selectedDocId stAppliedConflict `shouldBe` Just docB.id
            wsAppliedConflict <- expectWorkspace stAppliedConflict
            wsAppliedConflict.editor.editorViewMode `shouldBe` ModeEdit
            wsAppliedConflict.editor.splitFallbackSuppressed `shouldBe` False

            let stMergeFresh :: ClientState
                stMergeFresh = withWs
                    (\ ws -> ws
                        { editor = ws.editor
                            { activeEditor = Nothing
                            , searchPanel  = setSearchPanelOpen True emptySearchPanelState
                            }
                        , cache  = ws.cache { docViewModes = Map.singleton docB.id ModePreview }
                        })
                    (mkAuthenticatedStateFor sessionAlice)
            writeIORef cmdRef []
            (stMergeOpened, _) <- runActionQueue env [DraftCenterMergeAct (ConflictMergeSaved (mkSessionSeq 1) docB.id (Right docB))] stMergeFresh
            selectedDocId stMergeOpened `shouldBe` Just docB.id
            wsMergeOpened <- expectWorkspace stMergeOpened
            wsMergeOpened.editor.editorViewMode `shouldBe` ModePreview
            wsMergeOpened.editor.searchPanel.isOpen `shouldBe` True
            wsMergeOpened.editor.searchPanel.showReplace `shouldBe` False
            cmdsMerge <- readIORef cmdRef
            cmdsMerge `shouldContain` [CmdClearSearch]

            -- 5. Command palette AppCmdToggleVerticalPreview persists ModeEdit -> ModePreview switch
            writeIORef savedVmRef []
            let stVertBase :: ClientState
                stVertBase = withWs
                    (\ ws -> ws
                        { editor = ws.editor
                            { activeEditor   = Just (mkCleanActiveEditor docA)
                            , editorViewMode = ModeEdit
                            }
                        })
                    (mkAuthenticatedStateFor sessionAlice)
            (stVertAfter, _) <- runActionQueue env [PaletteAct (ExecutePaletteAppCommand AppCmdToggleVerticalPreview)] stVertBase
            wsVertAfter <- expectWorkspace stVertAfter
            wsVertAfter.editor.editorViewMode `shouldBe` ModePreview
            Map.lookup docA.id wsVertAfter.cache.docViewModes `shouldBe` Just ModePreview
            savedVert <- readIORef savedVmRef
            map (\ r -> (r.docId, r.viewMode)) savedVert `shouldBe` [(docA.id, ModePreview)]

            -- 6. Bulk trash empty, local unsynced discard, and TabDocDeleted (soft retain vs permanent remove)
            writeIORef deletesRef []
            let stCleanupBase :: ClientState
                stCleanupBase = withWs
                    (\ ws -> ws
                        { cache    = ws.cache
                            { docViewModes       = Map.fromList
                            [ (docA.id, ModeSplit)
                            , (docB.id, ModePreview)
                            , (localDiscardId, ModeSplit)
                            ]
                            , cachedDocSummaries = Map.singleton localDiscardId (CachedDocumentSummary sessionAlice.user.id (toDocumentSummary (mkLocalDoc localDiscardId)) sampleUtcTime)
                            }
                        , sync     = ws.sync
                            { pendingSaves = Map.singleton localDiscardId (mkPending localDiscardId True localDoc.title localDoc.body)
                            }
                        , transfer = ws.transfer
                            { bulkTrash      = ws.transfer.bulkTrash
                            { isBulkTrashMutating = True
                            , bulkTrashSeq        = mkReqSeq 5
                            }
                            , activeBatchJob = Just (JobBulkTrash (BulkTrashJobState (mkReqSeq 5) True 1 1 [] [] 0))
                            }
                        })
                    (mkAuthenticatedStateFor sessionAlice)
            (stAfterBulk, _) <- runActionQueue env
                [ DocumentsAct (BulkTrashStepCompleted (mkSessionSeq 1) (mkReqSeq 5) (Right (DocumentBatchResponse [docA.id] []))) ]
                stCleanupBase
            wsField (Map.lookup docA.id . (.cache.docViewModes)) stAfterBulk `shouldBe` Just Nothing

            -- Soft delete via TabDocDeleted preserves docB; permanent delete removes docB
            (stAfterTabSoft, _) <- runActionQueue env
                [ OfflineSyncAct (TabEventReceived (TabDocDeleted sessionAlice.user.id docB.id (TabSoftDelete (Just sampleLaterUtcTime)))) ]
                stAfterBulk
            wsField (Map.lookup docB.id . (.cache.docViewModes)) stAfterTabSoft `shouldBe` Just (Just ModePreview)
            (stAfterTabPerm, _) <- runActionQueue env
                [ OfflineSyncAct (TabEventReceived (TabDocDeleted sessionAlice.user.id docB.id TabPermanentDelete)) ]
                stAfterTabSoft
            wsField (Map.lookup docB.id . (.cache.docViewModes)) stAfterTabPerm `shouldBe` Just Nothing

            -- Local unsynced discard removes localDiscardId
            (stAfterDiscard, _) <- runActionQueue env
                [ DocumentsAct (SoftDeleteDocument localDiscardId)
                , DocumentsAct (ConfirmSoftDeleteDocument localDiscardId)
                ]
                stAfterTabPerm
            wsField (Map.lookup localDiscardId . (.cache.docViewModes)) stAfterDiscard `shouldBe` Just Nothing
            dels <- readIORef deletesRef
            dels `shouldContain` [(sessionAlice.user.id, docA.id)]
            dels `shouldContain` [(sessionAlice.user.id, docB.id)]
            dels `shouldContain` [(sessionAlice.user.id, localDiscardId)]

            -- 7. 401 session expiry drops WorkspaceState (including docViewModes) without calling clearUserOfflineData and preserves rememberDocViewMode
            writeIORef clearedRef []
            let st401Base :: ClientState
                st401Base = withDev
                    (\ d -> d { displaySettings = setDisplayDevice (defaultDeviceLayoutPrefs { rememberDocViewMode = False }) defaultDisplaySettings })
                    $ withWs
                        (\ ws -> ws
                            { editor = ws.editor { openingDocumentId = Just docA.id }
                            , cache  = ws.cache { docViewModes = Map.singleton docA.id ModeSplit }
                            })
                        (mkAuthenticatedStateFor sessionAlice)
            (st401After, _) <- runActionQueue env
                [ DocumentsAct (DocumentLoaded (mkSessionSeq 1) docA.id (Left (ClientApiError 401 (mkApiError ErrUnauthorized "expired" Nothing)))) ]
                st401Base
            isUnauthenticatedSession st401After `shouldBe` True
            workspaceMaybe st401After `shouldBe` Nothing
            st401After.device.displaySettings.device.rememberDocViewMode `shouldBe` False
            readIORef clearedRef `shouldReturn` []


    describe "M63 Phase 1: Print expansion, multi-cursor stats, PlainText indent, and Markdown parser boundary fixes" $ do
        it "preserves trailing escaped pipe in GFM table rows instead of stripping it as a closing delimiter" $ do
            let md :: Text
                md = Txt.unlines
                    [ "| Key | Value |"
                    , "| --- | --- |"
                    , "| a | b \\|"
                    , "| c | d \\\\|"
                    ]
            case parseMarkdown md of
                [MdTable _ _ rows] ->
                    rows `shouldBe`
                        [ [ [InlineText "a"], [InlineText "b |"] ]
                        , [ [InlineText "c"], [InlineText "d \\"] ]
                        ]
                other -> expectationFailure ("Expected single MdTable, got: " <> show other)

        it "preserves trailing text after single-line and multi-line HTML comment closures with accurate line numbers" $ do
            let singleLine :: Text
                singleLine = "<!-- memo --> 後ろの本文"
            parseMarkdownLocated singleLine `shouldBe`
                [ LocatedMarkdownBlock 1 1 (MdParagraph [InlineText "後ろの本文"]) ]

            let multiComments :: Text
                multiComments = "<!-- a --> <!-- b --> 続き"
            parseMarkdownLocated multiComments `shouldBe`
                [ LocatedMarkdownBlock 1 1 (MdParagraph [InlineText "続き"]) ]

            let multiLine :: Text
                multiLine = Txt.unlines
                    [ "先頭"
                    , "<!-- start"
                    , "middle"
                    , "end --> 閉じ行の後ろ"
                    , "最終行"
                    ]
            parseMarkdownLocated multiLine `shouldBe`
                [ LocatedMarkdownBlock 1 1 (MdParagraph [InlineText "先頭"])
                , LocatedMarkdownBlock 4 5 (MdParagraph [InlineText "閉じ行の後ろ", InlineSoftBreak, InlineText "最終行"])
                ]

            -- Closed comment followed by heading, whitespace-only trailing, or unclosed comment on same line
            parseMarkdownLocated "<!-- a --> # 見出し" `shouldBe`
                [ LocatedMarkdownBlock 1 1 (MdHeading 1 [InlineText "見出し"]) ]
            parseMarkdownLocated "<!-- a -->   " `shouldBe` []
            parseMarkdownLocated "<!-- a --> <!-- unclosed" `shouldBe`
                [ LocatedMarkdownBlock 1 1 (MdParagraph [InlineText "<!-- unclosed"]) ]

        it "decodes multi-cursor selectionCount in EditorStats with default 1 and renders status indicator and print button" $ do
            let jsonDefault :: Text
                jsonDefault = "{\"type\":\"cursorMoved\",\"stats\":{\"lineCount\":3,\"charCount\":10,\"cursorLine\":1,\"cursorCol\":1}}"
                jsonMulti :: Text
                jsonMulti = "{\"type\":\"cursorMoved\",\"stats\":{\"lineCount\":3,\"charCount\":10,\"cursorLine\":2,\"cursorCol\":4,\"selectedCodePoints\":6,\"selectionCount\":3}}"
            case decodeEditorEventJson jsonDefault of
                Right (EvtCursorMoved st) -> st.selectionCount `shouldBe` 1
                other                     -> expectationFailure ("Unexpected decode: " <> show other)
            case decodeEditorEventJson jsonMulti of
                Right (EvtCursorMoved st) -> do
                    st.selectionCount `shouldBe` 3
                    st.selectedCodePoints `shouldBe` 6
                other -> expectationFailure ("Unexpected decode: " <> show other)

            sessionAlice <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            docBase <- mkSampleDocument "doc-m63-view" "表示確認"
            let stSingle :: ClientState
                stSingle = mapActiveEditor (\ ed -> ed { editorStats = emptyEditorStats { selectionCount = 1 } })
                    $ withEditorDoc docBase
                    $ withWs (\ ws -> ws { ui = ws.ui { activeMenu = Just MenuEditorToolbar } }) (mkAuthenticatedStateFor sessionAlice)
                stMulti :: ClientState
                stMulti = mapActiveEditor (\ ed -> ed { editorStats = emptyEditorStats { selectionCount = 3, selectedCodePoints = 6 } }) stSingle
                htmlSingle :: Text
                htmlSingle = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stSingle (viewClient jaMessages stSingle)))
                htmlMulti :: Text
                htmlMulti = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stMulti (viewClient jaMessages stMulti)))
            htmlSingle `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.actionPrintDocument
            htmlSingle `shouldSatisfy` (not . Txt.isInfixOf "tt-status-multicursor")
            htmlMulti `shouldSatisfy` Txt.isInfixOf "tt-status-multicursor"
            htmlMulti `shouldSatisfy` Txt.isInfixOf ("3" <> jaMessages.writingStatsUi.statsMultiCursorUnit)

        it "expands all preview blocks before CmdPrintWindow (including pending split body) and warns only on long ModeEdit printing" $ do
            (env0, _reqRef, cmdRef) <- mkMockClientEnv (\ _ -> pure (Left "unexpected"))
            sessionAlice <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            docBase <- mkSampleDocument "doc-m63-print" "長文印刷テスト"
            let longBody :: DocumentBody
                longBody = DocumentBody (Txt.intercalate "\n\n" (map (\ n -> "段落 " <> Txt.pack (show n)) ([1 .. 300] :: [Int])))
                docLong :: Document
                docLong = withDocBody longBody docBase
                envWithPending :: ClientEnv
                envWithPending = env0
                    { consumePendingBody = pure (Just (PendingEditorBody (toText longBody) emptyEditorStats (Just (toText docLong.id)) (Just 1)))
                    }
                stSplitPending :: ClientState
                stSplitPending = mapActiveEditor (\ ed -> ed { hasPendingEditorBody = True })
                    $ withDev (\ d -> d { editorSyncVersion = 1 })
                    $ withWs
                        (\ ws -> ws
                            { editor = ws.editor
                                { activeEditor   = Just (mkCleanActiveEditor docBase)
                                , editorViewMode = ModeSplit
                                , previewCache   = ws.editor.previewCache
                                { previewRenderLimit = defaultPreviewRenderLimit
                                , previewDebounceSeq = mkReqSeq 7
                                }
                                }
                            , ui     = ws.ui { activeMenu = Just MenuEditorToolbar }
                            })
                        (mkAuthenticatedStateFor sessionAlice)
            (stAfterSplitPrint, _) <- runActionQueue envWithPending [EditorAct PrintCurrentDocument] stSplitPending
            wsAfterSplitPrint <- expectWorkspace stAfterSplitPrint
            wsAfterSplitPrint.editor.previewCache.previewRenderLimit `shouldBe` maxBound
            wsAfterSplitPrint.editor.previewCache.previewDebounceSeq `shouldBe` mkReqSeq 8
            isMenuOpen MenuEditorToolbar stAfterSplitPrint `shouldBe` False
            length wsAfterSplitPrint.editor.previewCache.cachedPreviewBlocks `shouldBe` 300
            readIORef cmdRef `shouldReturn` [CmdPrintWindow]

            -- Short ModeEdit (lineCount <= 200) does not show long-edit warning
            writeIORef cmdRef []
            let stShortEdit :: ClientState
                stShortEdit = mapActiveEditor (\ ed -> ed { editorStats = emptyEditorStats { lineCount = 200 } })
                    $ withWs
                        (\ ws -> ws
                            { editor = ws.editor
                                { activeEditor   = Just (mkCleanActiveEditor docLong)
                                , editorViewMode = ModeEdit
                                }
                            })
                        (mkAuthenticatedStateFor sessionAlice)
            (stAfterShortEdit, _) <- runActionQueue env0 [EditorAct PrintCurrentDocument] stShortEdit
            stAfterShortEdit.device.statusNotice `shouldBe` Nothing
            readIORef cmdRef `shouldReturn` [CmdPrintWindow]

            -- Long ModeEdit printing emits recommendation notice
            writeIORef cmdRef []
            let stLongEdit :: ClientState
                stLongEdit = mapActiveEditor (\ ed -> ed { editorStats = emptyEditorStats { lineCount = 250 } }) stShortEdit
            (stAfterEditPrint, _) <- runActionQueue env0 [PaletteAct (ExecutePaletteAppCommand AppCmdPrintDocument)] stLongEdit
            fmap (.message) stAfterEditPrint.device.statusNotice `shouldBe` Just jaMessages.editorToolsUi.noticePrintEditModeLongHint
            readIORef cmdRef `shouldReturn` [CmdPrintWindow]

        it "allows EditorIndentMore and EditorIndentLess in PlainText documents as well as Markdown" $ do
            (env, _reqRef, cmdRef) <- mkMockClientEnv (\ _ -> pure (Left "unexpected"))
            sessionAlice <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            docBase <- mkSampleDocument "doc-m63-plain" "プレーン文書"
            let docPlain :: Document
                docPlain = withDocumentSummary
                    (\ sm -> sm { format = FormatPlainText, lifecycle = sm.lifecycle })
                    (withDocBody (DocumentBody "一行目") docBase)
                stPlain :: ClientState
                stPlain = withWs
                    (\ ws -> ws
                        { editor = ws.editor
                            { activeEditor   = Just (mkCleanActiveEditor docPlain)
                            , editorViewMode = ModeEdit
                            }
                        })
                    (mkAuthenticatedStateFor sessionAlice)
            _ <- runActionQueue env [EditorAct EditorIndentMore, EditorAct EditorIndentLess] stPlain
            readIORef cmdRef `shouldReturn` [CmdIndentMore, CmdIndentLess]


    describe "M63 Phase 2: Import file names, trash tags/deletedAt sort, shortcut reset confirmations, dynamic extension summary, and offline sync recovery" $ do
        it "preserves fileName in FileImportError decoding/formatting and surfaces failing file names in multi-file & backup imports" $ do
            let singleErrJson :: Text
                singleErrJson = "{\"status\":\"error\",\"code\":\"invalid_utf8\",\"message\":\"bad bytes\",\"fileName\":\"broken.bin\"}"
            decodeFilePickResultJson singleErrJson
                `shouldBe` FilePickError (ImportFileErrorWithName "broken.bin" (ImportInvalidUtf8 "bad bytes"))
            formatFileImportError jaMessages (ImportFileErrorWithName "broken.bin" (ImportInvalidUtf8 "bad bytes"))
                `shouldBe` ("broken.bin: " <> jaMessages.errImportInvalidUtf8)
            unwrapFileImportError (ImportFileErrorWithName "broken.bin" (ImportInvalidUtf8 "bad bytes"))
                `shouldBe` ImportInvalidUtf8 "bad bytes"
            withImportFileName "   " (ImportInvalidUtf8 "bad") `shouldBe` ImportInvalidUtf8 "bad"

            let multiErrJson :: Text
                multiErrJson =
                    "{\"status\":\"selected_many\",\"files\":[{\"fileName\":\"ok.md\",\"content\":\"# OK\"}],"
                        <> "\"errors\":[{\"code\":\"invalid_utf8\",\"message\":\"bad\",\"fileName\":\"bad.bin\"},"
                        <> "{\"code\":\"too_large\",\"actualBytes\":6000000,\"maxBytes\":5242880,\"fileName\":\"huge.md\"}]}"
            let decodedMany :: FilePickResult
                decodedMany = decodeFilePickResultJson multiErrJson
            decodedMany `shouldBe` FilePickSelectedMany
                [ ImportedFile "ok.md" "# OK" ]
                [ ImportFileErrorWithName "bad.bin" (ImportInvalidUtf8 "bad")
                , ImportFileErrorWithName "huge.md" (ImportFileTooLarge 6000000 5242880)
                ]

            authBase <- mkAuthenticatedState
            okDoc <- mkSampleDocument "doc-imp-ok" "OK"
            (envOnline, _, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodPost, "/api/documents") -> pure (Right (mkHttpResponse 201 (encodeStrict okDoc)))
                (MethodGet, url)
                    | "/api/tags" `Txt.isPrefixOf` url    -> pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    | "/api/folders" `Txt.isPrefixOf` url -> pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                _ -> pure (Left "unexpected")
            (sPartial, _) <- runActionQueue envOnline [BackupZipAct (ImportFilePicked decodedMany)] authBase
            statusNoticeMessage sPartial `shouldSatisfy` maybe False (Txt.isInfixOf "bad.bin")
            statusNoticeMessage sPartial `shouldSatisfy` maybe False (Txt.isInfixOf "huge.md")

            -- Backup file too large preserves fileName
            (sBackupErr, _) <- runActionQueue envOnline
                [BackupZipAct (BackupJsonFilePicked authBase.device.authSessionSeq (FilePickError (ImportFileErrorWithName "oversized-backup.json" (ImportFileTooLarge 60000000 52428800))))]
                authBase
            wsField (.transfer.backupZip.parseError) sBackupErr
                `shouldBe` Just (Just ("oversized-backup.json: " <> jaMessages.backupZipUi.errBackupFileTooLarge))

        it "queries /api/tags?status=..., guards stale TagsLoaded by status, displays deletedAt and deleted_desc/asc sort in trash, and resets deleted sort when leaving trash" $ do
            (buildListTagsRequestWithStatus defaultApiBaseUrl StatusActive).url `shouldBe` "/api/tags"
            (buildListTagsRequestWithStatus defaultApiBaseUrl StatusTrashed).url `shouldBe` "/api/tags?status=trashed"
            (buildListTagsRequestWithStatus defaultApiBaseUrl StatusAll).url `shouldBe` "/api/tags?status=all"

            authBase <- mkAuthenticatedState
            tagActive <- expectRight (mkTag "active-tag")
            tagTrash <- expectRight (mkTag "trash-tag")
            docTrOld <- mkSampleDocument "doc-tr-old" "古い削除"
            docTrNew <- mkSampleDocument "doc-tr-new" "新しい削除"
            let tOldDel :: UTCTime
                tOldDel = addUTCTime 60 sampleUtcTime
                tNewDel :: UTCTime
                tNewDel = addUTCTime 600 sampleUtcTime
                sumTrOld :: DocumentSummary
                sumTrOld = toDocumentSummary (withDocDeletedAt (Just tOldDel) docTrOld)
                sumTrNew :: DocumentSummary
                sumTrNew = toDocumentSummary (withDocDeletedAt (Just tNewDel) docTrNew)

            -- Offline sortDocumentSummaries orders SortDeletedDesc / SortDeletedAsc by deletedAt
            map (.id) (sortDocumentSummaries SortDeletedDesc [sumTrOld, sumTrNew]) `shouldBe` [sumTrNew.id, sumTrOld.id]
            map (.id) (sortDocumentSummaries SortDeletedAsc [sumTrNew, sumTrOld]) `shouldBe` [sumTrOld.id, sumTrNew.id]

            (envTrash, reqRef, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodGet, url)
                    | "/api/documents" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [sumTrNew, sumTrOld] 2))))
                    | url == "/api/tags?status=trashed" ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkSimpleTagListResponse [tagTrash]))))
                    | url == "/api/tags" ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkSimpleTagListResponse [tagActive]))))
                    | "/api/folders" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                _ -> pure (Left "unexpected")

            (sTrash, _) <- runActionQueue envTrash [DocumentsAct (RequestStatusFilter StatusTrashed)] authBase
            reqsTrash <- readIORef reqRef
            any (\ r -> r.url == "/api/tags?status=trashed") reqsTrash `shouldBe` True
            wsField (.organize.availableTags) sTrash `shouldBe` Just [tagTrash]

            -- Stale TagsLoaded for StatusActive must be ignored while on StatusTrashed
            (sAfterStaleTag, _) <- runUpdateStep envTrash
                (DocumentsAct (TagsLoaded sTrash.device.authSessionSeq StatusActive (Right (mkSimpleTagListResponse [tagActive]))))
                sTrash
            wsField (.organize.availableTags) sAfterStaleTag `shouldBe` Just [tagTrash]

            -- Trash list renders deletedAt prefix and (with detail filters expanded) deleted_desc / deleted_asc sort options
            let sTrashExpanded :: ClientState
                sTrashExpanded = withWs (\ ws -> ws { organize = ws.organize { listFiltersExpandedOverride = Just True } }) sTrash
                htmlTrash :: Text
                htmlTrash = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sTrashExpanded (viewClient jaMessages sTrashExpanded)))
            htmlTrash `shouldSatisfy` Txt.isInfixOf jaMessages.organizeUi.docDeletedAtPrefix
            htmlTrash `shouldSatisfy` Txt.isInfixOf jaMessages.organizeUi.sortDeletedDesc
            htmlTrash `shouldSatisfy` Txt.isInfixOf jaMessages.organizeUi.sortDeletedAsc

            -- Selecting SortDeletedDesc in Trash and switching back to StatusActive resets sortOrder to SortUpdatedDesc
            (sTrashSorted, _) <- runActionQueue envTrash [DocumentsAct (SelectSortOrder SortDeletedDesc)] sTrash
            wsField (.list.filterState.sortOrder) sTrashSorted `shouldBe` Just SortDeletedDesc
            (sBackActive, _) <- runActionQueue envTrash [DocumentsAct (RequestStatusFilter StatusActive)] sTrashSorted
            wsBackActive <- expectWorkspace sBackActive
            wsBackActive.list.filterState.sortOrder `shouldBe` SortUpdatedDesc
            wsBackActive.organize.availableTags `shouldBe` [tagActive]

        it "prefers dynamic ExtensionResult.summary in formatExtensionSummary and falls back when Nothing or blank" $ do
            formatExtensionSummary jaMessages (Just (jaEnText "動的サマリ: 3 件" "Dynamic summary: 3 items"))
                `shouldBe` "動的サマリ: 3 件"
            formatExtensionSummary enMessages (Just (jaEnText "動的サマリ: 3 件" "Dynamic summary: 3 items"))
                `shouldBe` "Dynamic summary: 3 items"
            formatExtensionSummary jaMessages (Just "   ")
                `shouldBe` jaMessages.noticeExtensionApplied
            formatExtensionSummary jaMessages Nothing
                `shouldBe` jaMessages.noticeExtensionApplied

        it "recovers from transient ClientNetworkError when navigator.onLine is true and retries 5xx/429 sync failures with exponential backoff" $ do
            maxSyncRetryAttempts `shouldBe` 5
            map syncRetryDelayMs [1, 2, 3, 4, 5] `shouldBe` [2000, 4000, 8000, 16000, 30000]

            authBase <- mkAuthenticatedState
            doc <- mkSampleDocument "doc-m63-sync" "自動復旧文書"
            let docRev2 :: Document
                docRev2 = withDocumentSummary
                    (\ sm -> sm
                        { lifecycle = DocActive False
                        , revision  = nextRevisionNumber doc.revision
                        , updatedAt = sampleLaterUtcTime
                        })
                    (withDocBody (DocumentBody "復旧後本文") doc)

            -- 1. Transient network error on SaveCurrentDocument while browser online:
            --    1st PUT fails with network error, 1st health probe fails, 2nd health probe succeeds -> online + PUT succeeds!
            putAttemptsRef <- newIORef (0 :: Int)
            healthAttemptsRef <- newIORef (0 :: Int)
            delaysRef <- newIORef ([] :: [Int])
            (envBase, _, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodPut, "/api/documents/doc-m63-sync") -> do
                    n <- atomicModifyIORef' putAttemptsRef (\ k -> (k + 1, k + 1))
                    if n == 1
                        then pure (Left "transient socket reset")
                        else pure (Right (mkHttpResponse 200 (encodeStrict docRev2)))
                (MethodGet, "/api/health") -> do
                    h <- atomicModifyIORef' healthAttemptsRef (\ k -> (k + 1, k + 1))
                    if h == 1
                        then pure (Left "still restarting")
                        else pure (Right (mkHttpResponse 200 "{\"status\":\"ok\",\"registration_enabled\":true}"))
                (MethodGet, url)
                    | "/api/documents" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary docRev2] 1))))
                    | "/api/tags" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    | "/api/folders" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                _ -> pure (Left "unexpected")
            let envRecover :: ClientEnv
                envRecover = envBase
                    { delayMs = \ ms -> modifyIORef' delaysRef (\ xs -> xs <> [ms])
                    }
                stEditing :: ClientState
                stEditing = mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    (withEditorDocAndDraft doc (withDraftBody (DocumentBody "復旧後本文") (draftFromDocument doc)) authBase)
            (sRecovered, _) <- runActionQueue envRecover [DocumentsAct SaveCurrentDocument] stEditing
            sRecovered.device.networkStatus `shouldBe` NetworkOnline
            wsRecovered <- expectWorkspace sRecovered
            Map.null wsRecovered.sync.pendingSaves `shouldBe` True
            wsRecovered.sync.syncRetryAttempt `shouldBe` 0
            readIORef delaysRef `shouldReturn` [2000, 4000]
            readIORef healthAttemptsRef `shouldReturn` 2
            readIORef putAttemptsRef `shouldReturn` 2

            -- 2. Browser genuinely offline (isBrowserOnline == False): no background probe loop
            healthOffRef <- newIORef (0 :: Int)
            (envTrueOffBase, _, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodGet, "/api/health") -> do
                    modifyIORef' healthOffRef (+ 1)
                    pure (Left "offline")
                _ -> pure (Left "offline")
            let envTrueOff :: ClientEnv
                envTrueOff = envTrueOffBase
                    { offlineStore = noopOfflineStore { isBrowserOnline = pure False }
                    }
            (sTrueOff, _) <- runActionQueue envTrueOff [DocumentsAct SaveCurrentDocument] stEditing
            sTrueOff.device.networkStatus `shouldBe` NetworkOffline
            readIORef healthOffRef `shouldReturn` 0

            -- 3. 429 rate-limited sync item automatically retries with backoff and drains queue on recovery
            uid <- mkSampleUserId "user-alice"
            rateAttemptsRef <- newIORef (0 :: Int)
            rateDelaysRef <- newIORef ([] :: [Int])
            (env429Base, _, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodPut, "/api/documents/doc-m63-sync") -> do
                    n <- atomicModifyIORef' rateAttemptsRef (\ k -> (k + 1, k + 1))
                    if n <= 2
                        then pure (Right (mkHttpResponse 429 "{\"error\":\"rate_limited\",\"message\":\"slow down\"}"))
                        else pure (Right (mkHttpResponse 200 (encodeStrict docRev2)))
                (MethodGet, url)
                    | "/api/documents" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary docRev2] 1))))
                    | "/api/tags" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    | "/api/folders" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                _ -> pure (Left "unexpected")
            let env429 :: ClientEnv
                env429 = env429Base
                    { delayMs = \ ms -> modifyIORef' rateDelaysRef (\ xs -> xs <> [ms])
                    }
                pending429 :: PendingSyncSave
                pending429 = PendingSyncSave
                    { docId         = doc.id
                    , ownerId       = uid
                    , title         = doc.title
                    , body          = DocumentBody "復旧後本文"
                    , format        = doc.format
                    , folder        = doc.folder
                    , tags          = doc.tags
                    , isPinned      = Nothing
                    , baseRevision  = doc.revision
                    , baseUpdatedAt = Just doc.updatedAt
                    , baseMetadata  = Just (BaseMetadataSnapshot doc.folder doc.tags (Just False))
                    , isLocalCreate = False
                    , queuedAt      = sampleUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                stQueued429 :: ClientState
                stQueued429 = withDev (\ d -> d { networkStatus = NetworkOnline })
                    $ withWs (\ ws -> ws { sync = ws.sync { pendingSaves = Map.singleton doc.id pending429 } }) authBase
            (sAfter429, _) <- runActionQueue env429 [OfflineSyncAct TriggerSyncQueue] stQueued429
            wsAfter429 <- expectWorkspace sAfter429
            Map.null wsAfter429.sync.pendingSaves `shouldBe` True
            wsAfter429.sync.syncRetryAttempt `shouldBe` 0
            readIORef rateAttemptsRef `shouldReturn` 3
            readIORef rateDelaysRef `shouldReturn` [2000, 4000]

            -- 4. Multi-item queue resets syncRetryAttempt on every item success so item 2 still gets retries
            --    even after item 1 consumed maxSyncRetryAttempts retries, and empty-queue SyncReconnectProbed resets retry count
            docTwo <- mkSampleDocument "doc-m63-sync-2" "自動復旧文書2"
            let docTwoRev2 :: Document
                docTwoRev2 = withDocumentSummary
                    (\ sm -> sm
                        { lifecycle = DocActive False
                        , revision  = nextRevisionNumber docTwo.revision
                        , updatedAt = sampleLaterUtcTime
                        })
                    (withDocBody (DocumentBody "復旧後本文2") docTwo)
                pendingDocTwo :: PendingSyncSave
                pendingDocTwo = pending429
                    { docId    = docTwo.id
                    , title    = docTwo.title
                    , body     = DocumentBody "復旧後本文2"
                    , queuedAt = sampleLaterUtcTime
                    }
            doc1AttRef <- newIORef (0 :: Int)
            doc2AttRef <- newIORef (0 :: Int)
            (envTwoBase, _, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodPut, "/api/documents/doc-m63-sync") -> do
                    n <- atomicModifyIORef' doc1AttRef (\ k -> (k + 1, k + 1))
                    if n <= 5
                        then pure (Right (mkHttpResponse 503 "{\"error\":\"internal_error\",\"message\":\"busy\"}"))
                        else pure (Right (mkHttpResponse 200 (encodeStrict docRev2)))
                (MethodPut, "/api/documents/doc-m63-sync-2") -> do
                    n <- atomicModifyIORef' doc2AttRef (\ k -> (k + 1, k + 1))
                    if n <= 2
                        then pure (Right (mkHttpResponse 429 "{\"error\":\"rate_limited\",\"message\":\"slow\"}"))
                        else pure (Right (mkHttpResponse 200 (encodeStrict docTwoRev2)))
                (MethodGet, url)
                    | "/api/documents" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary docRev2, toDocumentSummary docTwoRev2] 2))))
                    | "/api/tags" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    | "/api/folders" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                _ -> pure (Left "unexpected")
            let stTwoQueued :: ClientState
                stTwoQueued = withDev (\ d -> d { networkStatus = NetworkOnline })
                    $ withWs
                        (\ ws -> ws
                            { sync = ws.sync
                                { syncRetryAttempt = maxSyncRetryAttempts
                                , pendingSaves     = Map.fromList [(doc.id, pending429), (docTwo.id, pendingDocTwo)]
                                }
                            })
                        authBase
            -- Item 1 succeeds while item 2 fails with 429 twice -> item 1 success resets syncRetryAttempt so item 2 retries and succeeds!
            writeIORef doc1AttRef 5
            (sAfterTwo, _) <- runActionQueue envTwoBase
                [OfflineSyncAct (SyncItemCompleted authBase.device.authSessionSeq doc.id (Right docRev2))]
                (withWs (\ ws -> ws { sync = ws.sync { syncingDocId = Just doc.id, syncingItem = Just pending429 } }) stTwoQueued)
            wsAfterTwo <- expectWorkspace sAfterTwo
            Map.null wsAfterTwo.sync.pendingSaves `shouldBe` True
            wsAfterTwo.sync.syncRetryAttempt `shouldBe` 0
            readIORef doc2AttRef `shouldReturn` 3

            -- Empty-queue SyncReconnectProbed (Right healthOk) resets syncRetryAttempt to 0
            let stStuckRetryEmpty :: ClientState
                stStuckRetryEmpty = withDev (\ d -> d { networkStatus = NetworkOffline })
                    $ withWs
                        (\ ws -> ws
                            { sync = ws.sync
                                { syncRetryAttempt = maxSyncRetryAttempts
                                , syncRetrySeq     = mkReqSeq 7
                                , pendingSaves     = Map.empty
                                }
                            })
                        authBase
            (sEmptyProbed, _) <- runUpdateStep envTwoBase
                (OfflineSyncAct (SyncReconnectProbed authBase.device.authSessionSeq (mkReqSeq 7) maxSyncRetryAttempts (Right healthOk)))
                stStuckRetryEmpty
            sEmptyProbed.device.networkStatus `shouldBe` NetworkOnline
            wsField (.sync.syncRetryAttempt) sEmptyProbed `shouldBe` Just 0


    describe "M63 Phase 3: Accessibility landmarks, skip link, roving tabindex, and ARIA wiring" $ do
        it "renders skip-to-main-content link and #tt-main-content landmark across SessionBooting, SessionUnauthenticated, and SessionWorkspace views" $ do
            let renderHtml :: ClientState -> Text
                renderHtml st =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () st (viewClient jaMessages st)))

                stChecking :: ClientState
                stChecking = initialClientState bundledExtensions

                stUnauth :: ClientState
                stUnauth = mkUnauthenticatedState
            stAuth <- mkAuthenticatedState
            doc <- mkSampleDocument "doc-m63-a11y" "A11yテスト"
            let stWithDoc :: ClientState
                stWithDoc = withWs
                    (\ ws -> ws
                        { list   = ws.list
                            { documentSummaries = [toDocumentSummary doc]
                            , totalDocuments    = 1
                            }
                        , editor = ws.editor
                            { activeEditor   = Just (mkCleanActiveEditor doc)
                            , editorViewMode = ModeSplit
                            }
                        })
                    stAuth

                htmlChecking :: Text
                htmlChecking = renderHtml stChecking

                htmlUnauth :: Text
                htmlUnauth = renderHtml stUnauth

                htmlAuth :: Text
                htmlAuth = renderHtml stWithDoc

            forM_ [htmlChecking, htmlUnauth, htmlAuth] $ \ html -> do
                html `shouldSatisfy` Txt.isInfixOf "class=\"tt-skip-link\""
                html `shouldSatisfy` Txt.isInfixOf "href=\"#tt-main-content\""
                html `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.skipToMainContent
                html `shouldSatisfy` Txt.isInfixOf "id=\"tt-main-content\""
                html `shouldSatisfy` Txt.isInfixOf "tabindex=\"-1\""

            -- Auth screen tablist aria-label & roving tabindex
            htmlUnauth `shouldSatisfy` Txt.isInfixOf ("aria-label=\"" <> jaMessages.editorToolsUi.tablistAuthModeAria <> "\"")
            htmlUnauth `shouldSatisfy` Txt.isInfixOf "aria-selected=\"true\" tabindex=\"0\""
            htmlUnauth `shouldSatisfy` Txt.isInfixOf "aria-selected=\"false\" tabindex=\"-1\""

            -- Authenticated sidebar status tabs, tabpanel pairing, and editor mode tabs
            htmlAuth `shouldSatisfy` Txt.isInfixOf "id=\"tt-doc-sidebar\" tabindex=\"-1\""
            htmlAuth `shouldSatisfy` Txt.isInfixOf ("aria-label=\"" <> jaMessages.editorToolsUi.tablistStatusAria <> "\"")
            htmlAuth `shouldSatisfy` Txt.isInfixOf "aria-controls=\"tt-doc-list-panel\""
            htmlAuth `shouldSatisfy` Txt.isInfixOf "id=\"tt-doc-list-panel\" role=\"tabpanel\""
            htmlAuth `shouldSatisfy` Txt.isInfixOf ("aria-label=\"" <> jaMessages.editorToolsUi.tablistEditorModeAria <> "\"")

            -- Empty & loading document list states also render #tt-doc-list-panel tabpanel
            let htmlEmpty :: Text
                htmlEmpty = renderHtml (withWs (\ ws -> ws { list = ws.list { documentSummaries = [], totalDocuments = 0, isLoadingDocuments = False } }) stAuth)
                htmlLoading :: Text
                htmlLoading = renderHtml (withWs (\ ws -> ws { list = ws.list { documentSummaries = [], totalDocuments = 0, isLoadingDocuments = True } }) stAuth)
            htmlEmpty `shouldSatisfy` Txt.isInfixOf "id=\"tt-doc-list-panel\" role=\"tabpanel\""
            htmlLoading `shouldSatisfy` Txt.isInfixOf "id=\"tt-doc-list-panel\" role=\"tabpanel\""

        it "renders roving tabindex and aria-label on revision detail tabs, command palette tabs, and folder tree with collapsed fallback" $ do
            stAuth <- mkAuthenticatedState
            doc <- mkSampleDocument "doc-m63-a11y-2" "A11yツリー"
            fpWork <- expectRight (mkFolderPath "work")
            fpSub <- expectRight (mkFolderPath "work/sub")
            revId <- expectRight (mkRevisionId "rev-m63-a11y-1")
            revHash <- expectRight (mkContentHash (Txt.replicate 64 "a"))
            let renderHtml :: ClientState -> Text
                renderHtml st =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () st (viewClient jaMessages st)))

                folderResp :: FolderListResponse
                folderResp = FolderListResponse
                    { folderCounts =
                        [ FolderCountEntry fpWork (clampNonNegativeInt 1)
                        , FolderCountEntry fpSub (clampNonNegativeInt 1)
                        ]
                    , totalCount   = clampNonNegativeInt 2
                    , rootCount    = zeroNonNegativeInt
                    }

                revDetail :: RevisionDetail
                revDetail = RevisionDetail
                    { summary = RevisionSummary
                        { id               = revId
                        , documentId       = doc.id
                        , revision         = doc.revision
                        , parentRevisionId = Nothing
                        , title            = doc.title
                        , format           = doc.format
                        , contentHash      = revHash
                        , createdAt        = sampleUtcTime
                        , note             = Nothing
                        , snapshotLabel    = Nothing
                        , addedLines       = zeroNonNegativeInt
                        , removedLines     = zeroNonNegativeInt
                        }
                    , body = doc.body
                    , diff = emptyUnifiedDiff
                    }

                -- Revision panel open -> revision detail tablist
                stRev :: ClientState
                stRev = withWs
                    (\ ws -> ws
                        { editor = ws.editor { activeEditor = Just (mkCleanActiveEditor doc) }
                        , tools  = ws.tools
                            { revisionHistory = emptyRevisionHistoryState
                            { isOpen           = True
                            , documentId       = Just doc.id
                            , revisions        = [toRevisionSummary revDetail]
                            , totalRevisions   = 1
                            , selectedRevision = Just doc.revision
                            , revisionDetail   = Just revDetail
                            , activeTab        = RevTabDiff
                            }
                            }
                        })
                    stAuth
                htmlRev :: Text
                htmlRev = renderHtml stRev

                -- Command palette open -> palette tabs roving tabindex
                stPal :: ClientState
                stPal = withWs
                    (\ ws -> ws
                        { ui    = ws.ui { activeModal = Just ModalCommandPalette }
                        , tools = ws.tools
                            { quickPalette = ws.tools.quickPalette
                            { paletteMode = PaletteModeCommands
                            }
                            }
                        })
                    stAuth
                htmlPal :: Text
                htmlPal = renderHtml stPal

                -- Folder tree with visible selected child vs collapsed parent fallback
                stTreeVisible :: ClientState
                stTreeVisible = withWs
                    (\ ws -> ws
                        { list     = ws.list { filterState = defaultFilterState { folderSelection = FolderSelectPath fpSub } }
                        , organize = ws.organize
                            { folderCountsResponse        = folderResp
                            , listFiltersExpandedOverride = Just True
                            }
                        })
                    stAuth
                htmlTreeVisible :: Text
                htmlTreeVisible = renderHtml stTreeVisible

                stTreeCollapsed :: ClientState
                stTreeCollapsed = withWs (\ ws -> ws { organize = ws.organize { collapsedFolders = Set.singleton fpWork } }) stTreeVisible
                htmlTreeCollapsed :: Text
                htmlTreeCollapsed = renderHtml stTreeCollapsed

            htmlRev `shouldSatisfy` Txt.isInfixOf ("aria-label=\"" <> jaMessages.editorToolsUi.tablistRevisionDetailAria <> "\"")
            htmlRev `shouldSatisfy` Txt.isInfixOf "aria-selected=\"true\" tabindex=\"0\""
            htmlRev `shouldSatisfy` Txt.isInfixOf "aria-selected=\"false\" tabindex=\"-1\""

            htmlPal `shouldSatisfy` Txt.isInfixOf "aria-selected=\"false\" tabindex=\"-1\" class=\"tt-palette-tab\""
            htmlPal `shouldSatisfy` Txt.isInfixOf "aria-selected=\"true\" tabindex=\"0\" class=\"tt-palette-tab tt-palette-tab-active\""

            -- Folder toggle button is excluded from Tab order (-1) while selected child owns tabindex="0"
            htmlTreeVisible `shouldSatisfy` Txt.isInfixOf "class=\"tt-folder-tree-toggle\" tabindex=\"-1\""
            htmlTreeVisible `shouldSatisfy` Txt.isInfixOf "class=\"tt-folder-tree-btn tt-folder-tree-btn-active\" tabindex=\"0\""
            -- When selected child is hidden under collapsed parent, FolderSelectAll falls back to tabindex="0"
            htmlTreeCollapsed `shouldNotSatisfy` Txt.isInfixOf "data-folder-path=\"work/sub\""
            htmlTreeCollapsed `shouldSatisfy` Txt.isInfixOf "class=\"tt-folder-tree-btn\" tabindex=\"0\""


    describe "M64 Phase 1: Lightweight outline scan, ModeEdit outline debounce, and deferred hidden writing stats" $ do
        it "extractOutlineHeadingsFast matches extractOutlineHeadings . parseMarkdownLocated on edge cases" $ do
            let trickyMd :: Text
                trickyMd = Txt.unlines
                    [ "# 見出しA"
                    , ""
                    , "> # 見出しA"
                    , "> > ## ネスト引用"
                    , ""
                    , "# 見出しA"
                    , "```markdown"
                    , "# フェンス内は無視"
                    , "```"
                    , "- リスト項目"
                    , "  ```"
                    , "  # リスト内フェンスも無視"
                    , "  ```"
                    , "<!--"
                    , "# コメント内も無視"
                    , "--> # 閉じ行後続見出し"
                    , "| col1 | col2 |"
                    , "| --- | --- |"
                    , "| # 表セル | val |"
                    , "## **太字** と ｜漢字《かんじ》"
                    , "<!-- 未閉鎖コメント"
                    , "### 未閉鎖後の見出し"
                    ]
            extractOutlineHeadingsFast trickyMd
                `shouldBe` extractOutlineHeadings (parseMarkdownLocated trickyMd)

        it "extractOutlineHeadingsFast matches extractOutlineHeadings . parseMarkdownLocated for arbitrary Markdown (QuickCheck)" $
            let lineGen :: Gen Text
                lineGen = elements
                    [ ""
                    , "# 見出し"
                    , "## 見出し"
                    , "### **強調** 見出し"
                    , "> # 引用見出し"
                    , "> > ## 深い引用"
                    , "```"
                    , "~~~"
                    , "  ```"
                    , "- リスト項目"
                    , "1. 番号リスト"
                    , "  継続テキスト"
                    , "| a | b |"
                    , "| --- | --- |"
                    , "<!-- コメント -->"
                    , "<!--"
                    , "--> # 後続"
                    , "---"
                    , "通常段落テキスト"
                    ]
            in  property $ forAll (resize 25 (listOf lineGen)) $ \ ls ->
                let docTxt :: Text
                    docTxt = Txt.intercalate "\n" ls
                in  extractOutlineHeadingsFast docTxt == extractOutlineHeadings (parseMarkdownLocated docTxt)

        it "debounces ModeEdit outline updates via FlushSplitPreview without populating preview AST, and debounces hidden writing stats via FlushWritingStats" $ do
            (env, _, _) <- mkMockClientEnv (\ _ -> pure (Left "unexpected"))
            authBase <- mkAuthenticatedState
            doc <- mkSampleDocument "doc-m64-p1" "M64 Phase 1"
            let stOpen :: ClientState
                stOpen = withWs
                    (\ ws -> ws
                        { editor = ws.editor
                            { editorViewMode = ModeEdit
                            , writingStats   = ws.editor.writingStats
                            { writingGoals   = Map.singleton doc.id 100
                            , goalInputError = Nothing
                            }
                            }
                        , ui     = ws.ui { inspectorTab = Just InspectorOutline }
                        })
                    (applyDocumentCreated jaMessages (Right doc) authBase)
                stSynced0 :: ClientState
                stSynced0 = withWs
                    (\ ws -> ws
                        { editor = ws.editor
                            { previewCache = ws.editor.previewCache
                            { hasCachedPreview    = False
                            , cachedPreviewBlocks = []
                            }
                            , outline      = ws.editor.outline
                            { hasCachedOutline     = True
                            , cachedOutlineSource  = toText doc.body
                            , cachedOutlineEntries = map (`OutlineEntry` 0) (extractOutlineHeadingsFast (toText doc.body))
                            }
                            , writingStats = ws.editor.writingStats
                            { cachedWritingStatsSource = toText doc.body
                            , cachedWritingStats       = computeWritingStats (toText doc.body)
                            }
                            }
                        })
                    stOpen
                newBody :: Text
                newBody = "# 新章1\n\n長い本文段落\n\n## 新節2"
                evt :: ClientAction
                evt = EditorAct (EditorEventReceived (EvtBodyChanged newBody (computeTextStats newBody) (Just (toText doc.id)) (Just stSynced0.device.editorSyncVersion)))

            -- 1. Single EvtBodyChanged in ModeEdit with outline open & hidden writing goal:
            --    must NOT synchronously recompute outline or writing stats, and must emit both Flush actions.
            (stAfterStep, emitted) <- runUpdateStep env evt stSynced0
            wsAfterStep <- expectWorkspace stAfterStep
            wsAfterStep.editor.previewCache.hasCachedPreview `shouldBe` False
            wsAfterStep.editor.outline.cachedOutlineSource `shouldBe` toText doc.body
            wsAfterStep.editor.writingStats.cachedWritingStatsSource `shouldBe` toText doc.body
            emitted `shouldContain` [EditorAct (FlushSplitPreview wsAfterStep.editor.previewCache.previewDebounceSeq)]
            emitted `shouldContain` [EditorAct (FlushWritingStats wsAfterStep.editor.writingStats.writingStatsDebounceSeq)]

            -- 2. Stale sequence numbers are ignored
            (stAfterStale, _) <- runUpdateStep env (EditorAct (FlushSplitPreview (mkReqSeq (wsAfterStep.editor.previewCache.previewDebounceSeq.unWrap - 1)))) stAfterStep
            wsField (.editor.outline.cachedOutlineSource) stAfterStale `shouldBe` Just (toText doc.body)
            (stAfterStaleStats, _) <- runUpdateStep env (EditorAct (FlushWritingStats (mkReqSeq (wsAfterStep.editor.writingStats.writingStatsDebounceSeq.unWrap - 1)))) stAfterStale
            wsField (.editor.writingStats.cachedWritingStatsSource) stAfterStaleStats `shouldBe` Just (toText doc.body)

            -- 3. Matching FlushSplitPreview updates outline via fast scanner without populating preview AST
            (stFlushedOutline, _) <- runUpdateStep env (EditorAct (FlushSplitPreview wsAfterStep.editor.previewCache.previewDebounceSeq)) stAfterStep
            wsFlushedOutline <- expectWorkspace stFlushedOutline
            wsFlushedOutline.editor.previewCache.hasCachedPreview `shouldBe` False
            wsFlushedOutline.editor.previewCache.cachedPreviewBlocks `shouldBe` []
            wsFlushedOutline.editor.outline.hasCachedOutline `shouldBe` True
            wsFlushedOutline.editor.outline.cachedOutlineSource `shouldBe` newBody
            map (.heading) wsFlushedOutline.editor.outline.cachedOutlineEntries `shouldBe` extractOutlineHeadingsFast newBody

            -- 4. Matching FlushWritingStats updates cachedWritingStats
            (stFlushedStats, _) <- runUpdateStep env (EditorAct (FlushWritingStats wsAfterStep.editor.writingStats.writingStatsDebounceSeq)) stFlushedOutline
            wsFlushedStats <- expectWorkspace stFlushedStats
            wsFlushedStats.editor.writingStats.cachedWritingStatsSource `shouldBe` newBody
            wsFlushedStats.editor.writingStats.cachedWritingStats `shouldBe` computeWritingStats newBody

            -- 5. Opening stats popover before debounce fires computes stats synchronously
            let body2 :: Text
                body2 = "# すぐ開く\n本文テスト"
                evt2 :: ClientAction
                evt2 = EditorAct (EditorEventReceived (EvtBodyChanged body2 (computeTextStats body2) (Just (toText doc.id)) (Just stFlushedStats.device.editorSyncVersion)))
            (stPending2, _) <- runUpdateStep env evt2 stFlushedStats
            wsField (.editor.writingStats.cachedWritingStatsSource) stPending2 `shouldBe` Just newBody
            (stOpenedPopover, _) <- runUpdateStep env (EditorAct ToggleStatsPopover) stPending2
            isStatsPopoverOpen stOpenedPopover `shouldBe` True
            wsOpenedPopover <- expectWorkspace stOpenedPopover
            wsOpenedPopover.editor.writingStats.cachedWritingStatsSource `shouldBe` body2
            wsOpenedPopover.editor.writingStats.cachedWritingStats `shouldBe` computeWritingStats body2


    describe "M70 Phase 1: Mobile List One-Handed Bottom Dock, Structured Overflow, Advanced Sheet, Keyboard Quick Actions & Touch Modal Focus" $ do
        it "renders mobile list bottom dock only in narrow non-Top modes, switches right/left classes, moves tabs without duplication, and manages upward menu lifecycle" $ do
            authBase <- mkAuthenticatedState
            (env, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
                (pure (Right []))
                (pure FilePickCancelled)
            let renderHtml :: ClientState -> Text
                renderHtml s = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () s (viewClient jaMessages s)))

                mkListSt :: Bool -> MobileToolbarPosition -> ClientState
                mkListSt isNarrow pos = withDev
                    (\ d -> d
                        { isNarrowViewport = isNarrow
                        , displaySettings  = setDisplayDevice (defaultDeviceLayoutPrefs { mobileToolbarPosition = pos }) defaultDisplaySettings
                        })
                    $ withWs
                        (\ ws -> ws
                            { list   = ws.list { filterState = defaultFilterState { onlyPinned = True } }
                            , editor = ws.editor { mobilePane = PaneList }
                            })
                        authBase

            -- 1. Desktop wide & narrow ToolbarTop omit tt-sidebar-bottom (single-DOM list tabs bar controlled by CSS)
            let htmlDesktop :: Text
                htmlDesktop = renderHtml (mkListSt False ToolbarBottomRight)
                htmlTop :: Text
                htmlTop = renderHtml (mkListSt True ToolbarTop)
            Txt.isInfixOf "tt-sidebar-bottom" htmlDesktop `shouldBe` False
            Txt.isInfixOf "tt-sidebar-bottom" htmlTop `shouldBe` False
            Txt.isInfixOf "tt-sidebar-tabs-bar" htmlDesktop `shouldBe` True
            Txt.isInfixOf "tt-sidebar-tabs-bar" htmlTop `shouldBe` True

            -- 2. Narrow Bottom-Right & Bottom-Left render list bottom dock with handedness classes, active badge, and single tablist
            let stRight :: ClientState
                stRight = mkListSt True ToolbarBottomRight
                htmlRight :: Text
                htmlRight = renderHtml stRight
            Txt.isInfixOf "tt-sidebar-bottom-right" htmlRight `shouldBe` True
            Txt.isInfixOf "tt-list-bottom-dock" htmlRight `shouldBe` True
            Txt.isInfixOf "tt-list-bottom-filter-badge" htmlRight `shouldBe` True
            Txt.isInfixOf "tt-list-bottom-quick-btn" htmlRight `shouldBe` True
            Txt.isInfixOf "tt-list-bottom-create-btn" htmlRight `shouldBe` True
            Txt.isInfixOf "tt-list-bottom-menu-panel" htmlRight `shouldBe` False
            -- Exactly one status tablist (moved to bottom dock, not duplicated)
            length (Txt.splitOn ("aria-label=\"" <> jaMessages.editorToolsUi.tablistStatusAria <> "\"") htmlRight) `shouldBe` 2

            let htmlLeft :: Text
                htmlLeft = renderHtml (mkListSt True ToolbarBottomLeft)
            Txt.isInfixOf "tt-sidebar-bottom-left" htmlLeft `shouldBe` True
            Txt.isInfixOf "tt-list-bottom-dock" htmlLeft `shouldBe` True

            -- 3. ToggleListBottomMenu opens upward panel, yields to HeaderMenu/CloseOverflowMenus/Desktop/ToolbarTop
            (stMenuOpen, _) <- runActionQueue env [DisplayAct ToggleListBottomMenu] stRight
            isMenuOpen MenuListBottom stMenuOpen `shouldBe` True
            let htmlMenuOpen :: Text
                htmlMenuOpen = renderHtml stMenuOpen
            Txt.isInfixOf "tt-list-bottom-menu-panel" htmlMenuOpen `shouldBe` True
            Txt.isInfixOf "aria-expanded=\"true\"" htmlMenuOpen `shouldBe` True

            (stAfterHeader, _) <- runActionQueue env [DisplayAct ToggleHeaderMenu] stMenuOpen
            isMenuOpen MenuListBottom stAfterHeader `shouldBe` False
            isMenuOpen MenuHeader stAfterHeader `shouldBe` True

            (stReopen, _) <- runActionQueue env [DisplayAct ToggleListBottomMenu] stAfterHeader
            isMenuOpen MenuListBottom stReopen `shouldBe` True
            isMenuOpen MenuHeader stReopen `shouldBe` False

            (stClosed, _) <- runActionQueue env [DisplayAct CloseOverflowMenus] stReopen
            isMenuOpen MenuListBottom stClosed `shouldBe` False

            (stWide, _) <- runActionQueue env [LifecycleAct (ViewportNarrowChanged False)] stReopen
            isMenuOpen MenuListBottom stWide `shouldBe` False

            (stResetTop, _) <- runActionQueue env [DisplayAct (SetMobileToolbarPosition ToolbarTop)] stReopen
            isMenuOpen MenuListBottom stResetTop `shouldBe` False

        it "structures editor overflow menu with category headings, renders mobile advanced sheet header/backdrop, and exposes keyboard accessory Preview/Search" $ do
            docMd <- mkSampleDocument "doc-m70p1-md" "Markdown 文書"
            let docPlain :: Document
                docPlain = withDocumentSummary (\ sm -> sm { format = FormatPlainText, lifecycle = sm.lifecycle }) docMd
                docTrashed :: Document
                docTrashed = withDocDeletedAt (Just sampleUtcTime) docMd
            authBase <- mkAuthenticatedState
            let renderHtml :: ClientState -> Text
                renderHtml s = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () s (viewClient jaMessages s)))

                stEditableBottom :: ClientState
                stEditableBottom = withDev
                    (\ d -> d
                        { isNarrowViewport = True
                        , displaySettings  = setDisplayDevice (defaultDeviceLayoutPrefs { mobileToolbarPosition = ToolbarBottomRight }) defaultDisplaySettings
                        })
                    $ withWs
                        (\ ws -> ws
                            { editor = ws.editor
                                { mobilePane   = PaneEditor
                                , activeEditor = Just (mkCleanActiveEditor docMd)
                                }
                            , ui     = ws.ui
                                { activeMenu  = Just MenuEditorToolbar
                                , activeModal = Just (ModalSettings SettingsTabDisplay)
                                }
                            })
                        authBase
                htmlEditable :: Text
                htmlEditable = renderHtml stEditableBottom

            -- Structured overflow menu headings & dividers (5 categories for editable doc)
            Txt.isInfixOf "tt-overflow-group-heading" htmlEditable `shouldBe` True
            Txt.isInfixOf "tt-overflow-divider" htmlEditable `shouldBe` True
            Txt.isInfixOf "表示・移動" htmlEditable `shouldBe` True
            Txt.isInfixOf "編集・ツール" htmlEditable `shouldBe` True
            Txt.isInfixOf "マクロ" htmlEditable `shouldBe` True
            Txt.isInfixOf "出力・印刷" htmlEditable `shouldBe` True
            Txt.isInfixOf "文書操作" htmlEditable `shouldBe` True

            -- Read-only trashed doc omits 文書操作 category heading
            let htmlTrashed :: Text
                htmlTrashed = renderHtml (withEditorDoc docTrashed stEditableBottom)
            Txt.isInfixOf "表示・移動" htmlTrashed `shouldBe` True
            Txt.isInfixOf "文書操作" htmlTrashed `shouldBe` False

            -- Unified tabbed Settings modal markup replaces the legacy mobile advanced bottom sheet
            Txt.isInfixOf "tt-settings-modal" htmlEditable `shouldBe` True
            Txt.isInfixOf "tt-settings-tabs" htmlEditable `shouldBe` True
            Txt.isInfixOf "tt-display-advanced-backdrop" htmlEditable `shouldBe` False
            let htmlModalClosed :: Text
                htmlModalClosed = renderHtml (withWs (\ ws -> ws { ui = ws.ui { activeModal = Nothing } }) stEditableBottom)
            Txt.isInfixOf "tt-settings-modal" htmlModalClosed `shouldBe` False

            -- Keyboard accessory Search & Preview inside .tt-md-helper-bar when expanded
            Txt.isInfixOf "tt-kb-search-btn" htmlEditable `shouldBe` True
            Txt.isInfixOf "tt-kb-preview-btn" htmlEditable `shouldBe` True
            Txt.isInfixOf "tt-kb-quick-actions" htmlEditable `shouldBe` False

            -- PlainText or collapsed MD helper renders .tt-kb-quick-actions with Search & Preview
            let htmlPlainBottom :: Text
                htmlPlainBottom = renderHtml (withEditorDoc docPlain stEditableBottom)
                htmlCollapsedBottom :: Text
                htmlCollapsedBottom = renderHtml $ withDev
                    (\ d -> d
                        { displaySettings = setDisplayDevice
                            (defaultDeviceLayoutPrefs
                                { mobileToolbarPosition = ToolbarBottomRight
                                , mdHelperCollapsed     = True
                                })
                            defaultDisplaySettings
                        })
                    stEditableBottom
                htmlTopMode :: Text
                htmlTopMode = renderHtml $ withDev
                    (\ d -> d { displaySettings = setDisplayDevice (defaultDeviceLayoutPrefs { mobileToolbarPosition = ToolbarTop }) defaultDisplaySettings })
                    stEditableBottom
            Txt.isInfixOf "tt-kb-quick-actions" htmlPlainBottom `shouldBe` True
            Txt.isInfixOf "tt-kb-search-btn" htmlPlainBottom `shouldBe` True
            Txt.isInfixOf "tt-kb-preview-btn" htmlPlainBottom `shouldBe` True
            Txt.isInfixOf "tt-kb-quick-actions" htmlCollapsedBottom `shouldBe` True
            Txt.isInfixOf "tt-kb-search-btn" htmlTopMode `shouldBe` False
            Txt.isInfixOf "tt-kb-quick-actions" htmlTopMode `shouldBe` False

        it "suppresses modal input auto-focus commands on touch devices without external keyboard while preserving desktop and external-keyboard focus" $ do
            doc <- mkSampleDocument "doc-m70p1-focus" "フォーカス検証"
            authBase <- mkAuthenticatedState
            (env, _, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
                (pure (Right []))
                (pure FilePickCancelled)
            let macroSlot :: MacroSlot
                macroSlot = MacroSlot (MacroSlotId "slot-1") "テスト" [MacroInsertText "x"]
                baseSt :: ClientState
                baseSt = withWs
                    (\ ws -> ws
                        { editor = ws.editor { activeEditor = Just (mkCleanActiveEditor doc) }
                        , tools  = ws.tools { macroStore = defaultMacroStore { slots = [macroSlot], activeSlotId = macroSlot.slotId } }
                        })
                    authBase
                touchSt :: ClientState
                touchSt = withDev
                    (\ d -> d
                        { isNarrowViewport    = True
                        , hasCoarsePointer    = True
                        , hasExternalKeyboard = False
                        })
                    $ withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneEditor } }) baseSt
                touchExtKbdSt :: ClientState
                touchExtKbdSt = withDev (\ d -> d { hasExternalKeyboard = True }) touchSt

            shouldAutoFocusModalInput baseSt        `shouldBe` True
            shouldAutoFocusModalInput touchSt       `shouldBe` False
            shouldAutoFocusModalInput touchExtKbdSt `shouldBe` True

            -- Touch without external keyboard: OpenQuickSwitcher / ToggleCommandPalette / OpenMacroRepeatModal / CloseMacroRepeatModal emit no focus commands
            writeIORef cmdRef []
            (stPalTouch, _) <- runActionQueue env [PaletteAct OpenQuickSwitcher] touchSt
            isCommandPaletteOpen stPalTouch `shouldBe` True
            cmdsTouchPal <- readIORef cmdRef
            elem CmdFocusCommandPaletteInput cmdsTouchPal `shouldBe` False

            writeIORef cmdRef []
            (stRepTouch, _) <- runActionQueue env [MacroAct (OpenMacroRepeatModal Nothing)] touchSt
            isMacroManagerModalOpen stRepTouch `shouldBe` True
            cmdsTouchRep <- readIORef cmdRef
            elem CmdFocusMacroRepeatInput cmdsTouchRep `shouldBe` False

            writeIORef cmdRef []
            (stRepClosed, _) <- runActionQueue env [MacroAct CloseMacroRepeatModal] stRepTouch
            isMacroManagerModalOpen stRepClosed `shouldBe` False
            cmdsTouchClose <- readIORef cmdRef
            elem CmdFocusFromModal cmdsTouchClose `shouldBe` False
            elem CmdFocus cmdsTouchClose `shouldBe` False

            -- Desktop & Touch+ExternalKeyboard still emit focus commands as expected
            let focusFromModalJson :: Text
                focusFromModalJson = encodeEditorCommandJson CmdFocusFromModal
            focusFromModalJson `shouldSatisfy` Txt.isInfixOf "\"type\":\"focus\""
            focusFromModalJson `shouldSatisfy` Txt.isInfixOf "\"fromModal\":true"
            writeIORef cmdRef []
            (_, _) <- runActionQueue env [PaletteAct ToggleCommandPalette] baseSt
            cmdsDeskPal <- readIORef cmdRef
            elem CmdFocusCommandPaletteInput cmdsDeskPal `shouldBe` True

            writeIORef cmdRef []
            (stExtRepOpen, _) <- runActionQueue env [PaletteAct OpenQuickSwitcher] touchExtKbdSt
            cmdsExtPal <- readIORef cmdRef
            elem CmdFocusCommandPaletteInput cmdsExtPal `shouldBe` True

            writeIORef cmdRef []
            (stExtRep, _) <- runActionQueue env [MacroAct (OpenMacroRepeatModal Nothing)] stExtRepOpen
            cmdsExtRep <- readIORef cmdRef
            elem CmdFocusMacroRepeatInput cmdsExtRep `shouldBe` True

            writeIORef cmdRef []
            (_, _) <- runActionQueue env [MacroAct CloseMacroRepeatModal] stExtRep
            cmdsExtClose <- readIORef cmdRef
            elem CmdFocusFromModal cmdsExtClose `shouldBe` True


    describe "M70 Phase 2 (Sepia / High-Contrast themes & XL font size)" $ do
        it "round-trips ThemeSepia, ThemeHighContrast, and FontXLarge across local JSON, M54 sync conversion, theme cycling, and display settings view" $ do
            -- 1. Local DisplaySettings JSON wire format & M54 SyncedDisplaySettings conversion
            let sepiaXl :: DisplaySettings
                sepiaXl = defaultDisplaySettings
                    { synced = defaultSyncedDisplayPrefs
                        { theme    = ThemeSepia
                        , fontSize = FontXLarge
                        }
                    }
                hcXl :: DisplaySettings
                hcXl = defaultDisplaySettings
                    { synced = defaultSyncedDisplayPrefs
                        { theme    = ThemeHighContrast
                        , fontSize = FontXLarge
                        }
                    }
                sepiaJson :: Text
                sepiaJson = encodeDisplaySettingsJson sepiaXl
                hcJson :: Text
                hcJson = encodeDisplaySettingsJson hcXl
            sepiaJson `shouldSatisfy` Txt.isInfixOf "\"theme\":\"sepia\""
            sepiaJson `shouldSatisfy` Txt.isInfixOf "\"fontSize\":\"xlarge\""
            hcJson `shouldSatisfy` Txt.isInfixOf "\"theme\":\"high-contrast\""
            decodeDisplaySettingsJson sepiaJson `shouldBe` sepiaXl
            decodeDisplaySettingsJson hcJson `shouldBe` hcXl

            let syncedSepia :: Prefs.SyncedDisplaySettings
                syncedSepia = extractSyncedDisplaySettings sepiaXl
                syncedHc :: Prefs.SyncedDisplaySettings
                syncedHc = extractSyncedDisplaySettings hcXl
            syncedSepia.theme `shouldBe` ThemeSepia
            syncedSepia.fontSize `shouldBe` FontXLarge
            syncedHc.theme `shouldBe` ThemeHighContrast
            syncedHc.fontSize `shouldBe` FontXLarge
            applySyncedDisplaySettings syncedSepia defaultDisplaySettings `shouldBe` sepiaXl
            applySyncedDisplaySettings syncedHc defaultDisplaySettings `shouldBe` hcXl

            -- 2. Command palette theme cycle walks all 5 themes and wraps back to ThemeSystem
            authBase <- mkAuthenticatedState
            (env, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
                (pure (Right []))
                (pure FilePickCancelled)
            (st1, _) <- runActionQueue env [PaletteAct (ExecutePaletteAppCommand AppCmdCycleTheme)] authBase
            st1.device.displaySettings.synced.theme `shouldBe` ThemeLight
            (st2, _) <- runActionQueue env [PaletteAct (ExecutePaletteAppCommand AppCmdCycleTheme)] st1
            st2.device.displaySettings.synced.theme `shouldBe` ThemeDark
            (st3, _) <- runActionQueue env [PaletteAct (ExecutePaletteAppCommand AppCmdCycleTheme)] st2
            st3.device.displaySettings.synced.theme `shouldBe` ThemeSepia
            (st4, _) <- runActionQueue env [PaletteAct (ExecutePaletteAppCommand AppCmdCycleTheme)] st3
            st4.device.displaySettings.synced.theme `shouldBe` ThemeHighContrast
            (st5, _) <- runActionQueue env [PaletteAct (ExecutePaletteAppCommand AppCmdCycleTheme)] st4
            st5.device.displaySettings.synced.theme `shouldBe` ThemeSystem

            -- 3. Display settings bar renders Sepia, High-Contrast, XL buttons with wrapping group and active aria-pressed
            let renderHtml :: ClientState -> Text
                renderHtml s = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () s (viewClient jaMessages s)))
                buttonAttrsFor :: Text -> Text -> Text
                buttonAttrsFor lbl html = case Txt.splitOn (">" <> lbl <> "</button>") html of
                    (prefix : _ : _) -> snd (Txt.breakOnEnd "<button" prefix)
                    _                -> ""
                htmlSepia :: Text
                htmlSepia = renderHtml
                    $ withDev (\ d -> d { displaySettings = sepiaXl })
                    $ withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalSettings SettingsTabDisplay) } }) authBase
                htmlHc :: Text
                htmlHc = renderHtml
                    $ withDev (\ d -> d { displaySettings = hcXl })
                    $ withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalSettings SettingsTabDisplay) } }) authBase
            Txt.isInfixOf "tt-display-theme-segmented" htmlSepia `shouldBe` True
            buttonAttrsFor jaMessages.editorToolsUi.displayThemeSepia htmlSepia `shouldSatisfy` Txt.isInfixOf "aria-pressed=\"true\""
            buttonAttrsFor jaMessages.editorToolsUi.displayThemeSepia htmlSepia `shouldSatisfy` Txt.isInfixOf "tt-seg-btn-active"
            buttonAttrsFor jaMessages.editorToolsUi.displayFontXLarge htmlSepia `shouldSatisfy` Txt.isInfixOf "aria-pressed=\"true\""
            buttonAttrsFor jaMessages.editorToolsUi.displayThemeHighContrast htmlSepia `shouldSatisfy` Txt.isInfixOf "aria-pressed=\"false\""
            buttonAttrsFor jaMessages.editorToolsUi.displayThemeHighContrast htmlHc `shouldSatisfy` Txt.isInfixOf "aria-pressed=\"true\""
            buttonAttrsFor jaMessages.editorToolsUi.displayThemeSepia htmlHc `shouldSatisfy` Txt.isInfixOf "aria-pressed=\"false\""


    describe "M70 Phase 3 (Multilingual i18n: JA / EN)" $ do
        it "resolves browser/override locales, round-trips UiLocale in local/synced settings, and switches messages dynamically in updateClient" $ do
            -- 1. Locale parsing & resolution
            parseBrowserLocale "en-US" `shouldBe` ResolvedLocaleEn
            parseBrowserLocale "en_GB" `shouldBe` ResolvedLocaleEn
            parseBrowserLocale "ja-JP" `shouldBe` ResolvedLocaleJa
            parseBrowserLocale "fr-FR" `shouldBe` ResolvedLocaleJa
            parseBrowserLocale "" `shouldBe` ResolvedLocaleJa
            resolveUiLocale LocaleAuto ResolvedLocaleEn `shouldBe` ResolvedLocaleEn
            resolveUiLocale LocaleAuto ResolvedLocaleJa `shouldBe` ResolvedLocaleJa
            resolveUiLocale LocaleJa ResolvedLocaleEn `shouldBe` ResolvedLocaleJa
            resolveUiLocale LocaleEn ResolvedLocaleJa `shouldBe` ResolvedLocaleEn
            localeCode ResolvedLocaleJa `shouldBe` "ja"
            localeCode ResolvedLocaleEn `shouldBe` "en"
            (resolveUiMessages ResolvedLocaleJa).uiLocale `shouldBe` ResolvedLocaleJa
            (resolveUiMessages ResolvedLocaleEn).uiLocale `shouldBe` ResolvedLocaleEn

            -- 2. DisplaySettings JSON & M54 SyncedDisplaySettings round-trip
            let enSettings :: DisplaySettings
                enSettings = defaultDisplaySettings { synced = defaultSyncedDisplayPrefs { theme = ThemeSystem, locale = LocaleEn } }
                jaSettings :: DisplaySettings
                jaSettings = defaultDisplaySettings { synced = defaultSyncedDisplayPrefs { theme = ThemeSystem, locale = LocaleJa } }
                enJson :: Text
                enJson = encodeDisplaySettingsJson enSettings
            enJson `shouldSatisfy` Txt.isInfixOf "\"locale\":\"en\""
            decodeDisplaySettingsJson enJson `shouldBe` enSettings
            decodeDisplaySettingsJson "{\"theme\":\"light\"}" `shouldBe` defaultDisplaySettings { synced = defaultSyncedDisplayPrefs { theme = ThemeLight, locale = LocaleAuto } }
            (extractSyncedDisplaySettings enSettings).locale `shouldBe` LocaleEn
            (extractSyncedDisplaySettings jaSettings).locale `shouldBe` LocaleJa
            (extractSyncedDisplaySettings defaultDisplaySettings).locale `shouldBe` LocaleAuto
            applySyncedDisplaySettings (extractSyncedDisplaySettings enSettings) defaultDisplaySettings `shouldBe` enSettings

            -- 3. Dynamic updateClient switching (BrowserLocaleDetected, SetUiLocale, AppCmdCycleLocale) + CodeMirror re-sync
            doc <- mkSampleDocument "doc-m70-i18n" "Locale Switch Doc"
            authBase <- mkAuthenticatedState
            let editingBase :: ClientState
                editingBase = mapActiveEditor (\ ed -> ed { hasPendingEditorBody = True })
                    (applyDocumentCreated jaMessages (Right doc) authBase)
            (env, _, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
                (pure (Right []))
                (pure FilePickCancelled)

            -- BrowserLocaleDetected switches Auto -> English and refreshes CodeMirror placeholder/compartments
            -- via CmdSyncShortcuts without bumping editorSyncVersion or overwriting unflushed editor edits
            writeIORef cmdRef []
            (stAutoEn, _) <- runActionQueue env [LifecycleAct (BrowserLocaleDetected ResolvedLocaleEn)] editingBase
            resolveStateLocale stAutoEn `shouldBe` ResolvedLocaleEn
            (resolveStateMessages stAutoEn).uiLocale `shouldBe` ResolvedLocaleEn
            stAutoEn.device.editorSyncVersion `shouldBe` editingBase.device.editorSyncVersion
            hasPendingBody stAutoEn `shouldBe` True
            cmdsAfterAuto <- readIORef cmdRef
            any (\ case
                CmdSyncShortcuts p -> Txt.isPrefixOf enMessages.shortcutUi.editorPlaceholderPlain p.placeholder
                _                  -> False
                ) cmdsAfterAuto `shouldBe` True
            any (\ case
                CmdSyncDocument{} -> True
                _                 -> False
                ) cmdsAfterAuto `shouldBe` False

            -- AppCmdCycleLocale cycles Auto -> Ja -> En -> Auto
            (stJa, _) <- runActionQueue env [PaletteAct (ExecutePaletteAppCommand AppCmdCycleLocale)] stAutoEn
            stJa.device.displaySettings.synced.locale `shouldBe` LocaleJa
            resolveStateLocale stJa `shouldBe` ResolvedLocaleJa
            (stEn, _) <- runActionQueue env [PaletteAct (ExecutePaletteAppCommand AppCmdCycleLocale)] stJa
            stEn.device.displaySettings.synced.locale `shouldBe` LocaleEn
            resolveStateLocale stEn `shouldBe` ResolvedLocaleEn
            (stBackAuto, _) <- runActionQueue env [PaletteAct (ExecutePaletteAppCommand AppCmdCycleLocale)] stEn
            stBackAuto.device.displaySettings.synced.locale `shouldBe` LocaleAuto
            resolveStateLocale stBackAuto `shouldBe` ResolvedLocaleEn

            -- Explicit SetUiLocale LocaleJa while in ModePreview updates placeholder via CmdSyncShortcuts
            -- without bumping editorSyncVersion (preserving CodeMirror Undo/Redo preservedMountState)
            let previewEn :: ClientState
                previewEn = withWs (\ ws -> ws { editor = ws.editor { editorViewMode = ModePreview } }) stEn
            writeIORef cmdRef []
            (stExplicitJa, _) <- runActionQueue env [DisplayAct (SetUiLocale LocaleJa)] previewEn
            resolveStateLocale stExplicitJa `shouldBe` ResolvedLocaleJa
            stExplicitJa.device.editorSyncVersion `shouldBe` previewEn.device.editorSyncVersion
            cmdsAfterJa <- readIORef cmdRef
            any (\ case
                CmdSyncShortcuts p -> Txt.isPrefixOf jaMessages.shortcutUi.editorPlaceholderPlain p.placeholder
                _                  -> False
                ) cmdsAfterJa `shouldBe` True
            any (\ case
                CmdSyncDocument{} -> True
                _                 -> False
                ) cmdsAfterJa `shouldBe` False

        it "renders English workspace/display-bar/preview chrome cleanly and formats pluralized/localized strings without Japanese leakage" $ do
            -- 1. Pluralization and word-order formatters
            formatCountEn 1 "item" "items" `shouldBe` "1 item"
            formatCountEn 2 "item" "items" `shouldBe` "2 items"
            formatParen enMessages "3" `shouldBe` " (3)"
            formatParen jaMessages "3" `shouldBe` "（3）"
            formatQuoted enMessages "Test" `shouldBe` "\"Test\""
            formatQuoted jaMessages "テスト" `shouldBe` "「テスト」"
            formatFilterActiveAria enMessages "Tags" 2 `shouldBe` "Tags (2 active)"
            formatFilterActiveAria jaMessages "タグ" 2 `shouldBe` "タグ（2件適用中）"
            formatMacroExtStepLabel enMessages "Trim" "Whitespace" (Just 1) `shouldBe` "Extension: Trim (Whitespace) [1 arg]"
            formatMacroExtStepLabel enMessages "Trim" "Whitespace" (Just 3) `shouldBe` "Extension: Trim (Whitespace) [3 args]"
            formatMacroExtStepLabel jaMessages "整形" "空白" (Just 2) `shouldBe` "拡張: 整形 (空白) [引数 2件]"
            formatDocumentsCount enMessages 1 `shouldBe` "1 doc"
            formatDocumentsCount enMessages 4 `shouldBe` "4 docs"
            formatBulkSelectedCount enMessages 2 `shouldBe` "2 selected"
            formatSearchHitCount enMessages 1 `shouldBe` "1 match"
            formatSearchHitCount enMessages 5 `shouldBe` "5 matches"
            formatPaletteMatchesCount enMessages 1 `shouldBe` "1 match"
            formatPaletteMatchesCount enMessages 3 `shouldBe` "3 matches"
            formatRecStepsCount enMessages 1 `shouldBe` "1 step"
            formatRecStepsCount enMessages 4 `shouldBe` "4 steps"
            formatMacroRecordStoppedNotice enMessages 1 False `shouldBe` "Macro saved (1 step)."
            formatMacroRecordStoppedNotice enMessages 3 True `shouldBe` "Macro saved (3 steps). (step limit reached; extra steps omitted)"
            formatMacroReplayNotice enMessages "completed" 2 "" `shouldBe` "Macro replayed 2 times."
            formatMacroReplayNotice enMessages "extension_error" 0 "" `shouldSatisfy` Txt.isInfixOf enMessages.errExtensionFailedPrefix
            formatLintFixAllNotice enMessages 1 `shouldBe` "Applied 1 quick fix."
            formatLintFixAllNotice enMessages 4 `shouldBe` "Applied 4 quick fixes."
            formatMergeCleanFolded enMessages 1 `shouldBe` "... 1 unchanged line folded"
            formatMergeCleanFolded enMessages 5 `shouldBe` "... 5 unchanged lines folded"
            formatGoToLinePrompt enMessages 12 3 `shouldBe` "Enter a line number from 1 to 12 (currently line 3)"
            formatGoToLineConfirm enMessages 7 Nothing `shouldBe` "Jump to line 7"
            formatGoToLineConfirm enMessages 99 (Just 12) `shouldBe` "Jump to line 99 (moves to last line 12)"
            formatRestoreIssuesMore enMessages 2 `shouldBe` "...and 2 more errors"
            formatReadingTime enMessages 3 `shouldBe` "~3 mins"
            enMessages.writingStatsUi.statsSpeedUnit `shouldBe` " chars/min"
            formatManuscriptPages enMessages "2.5" 10 `shouldBe` "2.5 pages (10 lines)"
            formatExportSiteWarning enMessages (WarnLongBodyChars 50000 30000) `shouldSatisfy` Txt.isInfixOf "50000"
            formatBackupEntryIssue enMessages (BackupEntryIssue 1 (Just "a.md") (BackupEntryMissingField "title"))
                `shouldSatisfy` Txt.isInfixOf "#1 \"a.md\":"
            formatMacroStepLocalized True (MacroInsertText "hello") `shouldBe` "Type \"hello\""
            formatMacroStepLocalized True (MacroEditorCmd "moveLineUp") `shouldBe` "Move line up"

            -- 2. All 8 bundled extensions provide English & Japanese names, commands, and parameter placeholders via LocalizedText
            forM_ bundledExtensions $ \ ext -> do
                let enName :: Text
                    enName = localizeText enMessages ext.metadata.name
                Txt.null enName `shouldBe` False
                forM_ ext.commands $ \ cmd -> do
                    let enCmdLbl :: Text
                        enCmdLbl = localizeText enMessages cmd.label
                    Txt.null enCmdLbl `shouldBe` False
            let ngPlaceholders :: [Text]
                ngPlaceholders =
                    [ localizeText enMessages ph
                    | ext <- bundledExtensions
                    , ext.metadata.extensionId == ExtensionId "japanese-prose-lint"
                    , cmd <- NE.toList ext.commands
                    , cmd.commandId == CommandId "lint-japanese-prose"
                    , pSpec <- cmd.paramSpecs
                    , pSpec.paramKey == "custom_ng_words"
                    , ParamText _ _ (Just ph) <- [pSpec.paramType]
                    ]
            ngPlaceholders `shouldBe` ["e.g. very,extremely"]

            -- 3. English View rendering: display bar Language selector + Markdown Preview TOC/Footnotes/WikiLink
            docBase <- mkSampleDocument "doc-en-view" "English Preview Doc"
            let docWithFeatures :: Document
                docWithFeatures = withDocBody
                    (DocumentBody "---\ntitle: Spec\n---\n\n[TOC]\n\n# Overview\n\nSee [[Missing Note]] and footnote[^1].\n\n[^1]: Note details.\n")
                    docBase
            authBase <- mkAuthenticatedState
            let enState :: ClientState
                enState = withDev (\ d -> d { displaySettings = defaultDisplaySettings { synced = defaultSyncedDisplayPrefs { theme = ThemeSystem, locale = LocaleEn } } })
                    $ withWs
                        (\ ws -> ws
                            { editor = ws.editor { editorViewMode = ModeSplit }
                            , ui     = ws.ui { activeModal = Just (ModalSettings SettingsTabDisplay) }
                            })
                        (applyDocumentCreated enMessages (Right docWithFeatures) authBase)
                enHtml :: Text
                enHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () enState (viewClient enMessages enState)))
            enHtml `shouldSatisfy` Txt.isInfixOf "Language"
            enHtml `shouldSatisfy` Txt.isInfixOf ">Auto<"
            enHtml `shouldSatisfy` Txt.isInfixOf ">日本語<"
            enHtml `shouldSatisfy` Txt.isInfixOf ">English<"
            enHtml `shouldSatisfy` Txt.isInfixOf "Table of Contents"
            enHtml `shouldSatisfy` Txt.isInfixOf "aria-label=\"Footnotes\""
            enHtml `shouldSatisfy` Txt.isInfixOf "aria-label=\"Back to footnote reference\""
            enHtml `shouldSatisfy` Txt.isInfixOf "Unmatched document link: Missing Note"
            -- No leaked Japanese labels in English preview chrome
            enHtml `shouldNotSatisfy` Txt.isInfixOf "aria-label=\"目次\""
            enHtml `shouldNotSatisfy` Txt.isInfixOf "aria-label=\"脚注\""
            enHtml `shouldNotSatisfy` Txt.isInfixOf "未作成リンク:"

        it "dispatches LocaleFormatter and pre-encoded StaticUiLabels consistently with UiMessages for JA and EN" $ do
            -- 1. LocaleFormatter dispatch, list separator, macro step, API error reason, export warnings
            let jaFmt :: LocaleFormatter
                jaFmt = resolveLocaleFormatter ResolvedLocaleJa
                enFmt :: LocaleFormatter
                enFmt = resolveLocaleFormatter ResolvedLocaleEn
            (localeFormatterFor jaMessages).fmtListSep `shouldBe` "・"
            (localeFormatterFor enMessages).fmtListSep `shouldBe` ", "
            jaFmt.fmtListSep `shouldBe` "・"
            enFmt.fmtListSep `shouldBe` ", "
            formatListItems jaMessages ["2 スロット", "5 ステップ"] `shouldBe` "2 スロット・5 ステップ"
            formatListItems enMessages ["2 slot(s)", "5 step(s)"] `shouldBe` "2 slot(s), 5 step(s)"
            formatListItems enMessages ["only"] `shouldBe` "only"
            formatListItems jaMessages [] `shouldBe` ""

            formatMacroStep jaMessages (MacroInsertText "hello") `shouldBe` "文字入力「hello」"
            formatMacroStep enMessages (MacroInsertText "hello") `shouldBe` "Type \"hello\""
            formatMacroStep jaMessages (MacroEditorCmd "moveLineUp") `shouldBe` "行を上へ移動"
            formatMacroStep enMessages (MacroEditorCmd "moveLineUp") `shouldBe` "Move line up"

            formatApiErrorReason jaMessages ReasonRevisionConflict `shouldBe` jaMessages.errConflictMessage
            formatApiErrorReason enMessages ReasonRevisionConflict `shouldBe` enMessages.errConflictMessage
            formatApiErrorReason jaMessages ReasonDocumentInTrash `shouldSatisfy` Txt.isInfixOf "ゴミ箱"
            formatApiErrorReason enMessages ReasonDocumentInTrash `shouldSatisfy` Txt.isInfixOf "trash"
            formatApiErrorReason jaMessages ReasonQuotaDocumentsExceeded `shouldSatisfy` Txt.isInfixOf "文書数"
            formatApiErrorReason enMessages ReasonQuotaDocumentsExceeded `shouldSatisfy` Txt.isInfixOf "quota"

            formatExportSiteWarning jaMessages (WarnNarouRubyBaseTooLong 2) `shouldSatisfy` Txt.isInfixOf "2 件"
            formatExportSiteWarning enMessages (WarnNarouRubyBaseTooLong 1) `shouldSatisfy` Txt.isInfixOf "1 ruby base exceeds"
            formatExportSiteWarning enMessages (WarnNarouRubyBaseTooLong 3) `shouldSatisfy` Txt.isInfixOf "3 ruby bases exceed"

            -- 2. StaticUiLabels CAF dispatch and 1:1 parity with UiMessages for JA and EN
            resolveStaticLabels ResolvedLocaleJa `shouldBe` jaStaticLabels
            resolveStaticLabels ResolvedLocaleEn `shouldBe` enStaticLabels
            staticLabelsFor jaMessages `shouldBe` jaStaticLabels
            staticLabelsFor enMessages `shouldBe` enStaticLabels

            let checkStaticParity :: UiMessages -> IO ()
                checkStaticParity msgs = do
                    let lbls :: StaticUiLabels
                        lbls = staticLabelsFor msgs
                    fromMisoString lbls.lblAppTitle `shouldBe` msgs.appTitle
                    fromMisoString lbls.lblAppSubtitle `shouldBe` msgs.appSubtitle
                    fromMisoString lbls.lblStatusOnline `shouldBe` msgs.statusOnline
                    fromMisoString lbls.lblStatusOffline `shouldBe` msgs.statusOffline
                    fromMisoString lbls.lblActionNewDocument `shouldBe` msgs.actionNewDocument
                    fromMisoString lbls.lblActionSave `shouldBe` msgs.actionSave
                    fromMisoString lbls.lblActionSaving `shouldBe` msgs.actionSaving
                    fromMisoString lbls.lblActionOpenVersionInfo `shouldBe` msgs.versionUi.actionOpenVersionInfo
                    fromMisoString lbls.lblActionOpenTemplateModal `shouldBe` msgs.templateUi.actionOpenTemplateModal
                    fromMisoString lbls.lblActionOpenDraftCenter `shouldBe` msgs.diffUi.actionOpenDraftCenter
                    fromMisoString lbls.lblActionOpenBackupZipModalAria `shouldBe` msgs.backupZipUi.actionOpenBackupZipModalAria
                    fromMisoString lbls.lblUntitledDocument `shouldBe` msgs.untitledDocument
                    fromMisoString lbls.lblFormatMarkdown `shouldBe` msgs.formatMarkdownLabel
                    fromMisoString lbls.lblFormatPlainText `shouldBe` msgs.formatPlainTextLabel
                    fromMisoString lbls.lblBadgeHasDraft `shouldBe` msgs.badgeHasDraft
                    fromMisoString lbls.lblBadgePendingSync `shouldBe` msgs.badgePendingSync
                    fromMisoString lbls.lblBadgeLocalUnsynced `shouldBe` msgs.badgeLocalUnsynced
                    fromMisoString lbls.lblBadgeSyncConflict `shouldBe` msgs.badgeSyncConflict
                    fromMisoString lbls.lblActionPinDocument `shouldBe` msgs.organizeUi.actionPinDocument
                    fromMisoString lbls.lblActionUnpinDocument `shouldBe` msgs.organizeUi.actionUnpinDocument
                    fromMisoString lbls.lblActionDuplicateDocument `shouldBe` msgs.organizeUi.actionDuplicateDocument
                    fromMisoString lbls.lblActionDocRowMenuAria `shouldBe` msgs.organizeUi.actionDocRowMenuAria
                    fromMisoString lbls.lblActionRestore `shouldBe` msgs.actionRestore
                    fromMisoString lbls.lblActionPermanentDelete `shouldBe` msgs.actionPermanentDelete
                    fromMisoString lbls.lblModeEdit `shouldBe` msgs.modeEditLabel
                    fromMisoString lbls.lblModeSplit `shouldBe` msgs.modeSplitLabel
                    fromMisoString lbls.lblModePreview `shouldBe` msgs.modePreviewLabel
                    fromMisoString lbls.lblMdHelperBarAria `shouldBe` msgs.mdHelperBarAriaLabel
                    fromMisoString lbls.lblCmdInsertTable `shouldBe` msgs.paletteUi.cmdInsertTable
                    fromMisoString lbls.lblActionOpenShareModal `shouldBe` msgs.shareUi.actionOpenShareModal
                    fromMisoString lbls.lblRecIndicatorLabel `shouldBe` msgs.macroUi.recIndicatorLabel
                    fromMisoString lbls.lblStatsDetailButtonAria `shouldBe` msgs.writingStatsUi.statsDetailButtonAria
                    fromMisoString lbls.lblStatsCursorPrefixSpace `shouldBe` msgs.statsCursorPrefix <> " "
                    fromMisoString lbls.lblInspectorDrawerAria `shouldBe` msgs.editorToolsUi.inspectorDrawerAria

            checkStaticParity jaMessages
            checkStaticParity enMessages

    describe "M85 Phase 2: LocalCursorContinuity persistence, clamping, LWW continuity preservation, and resume UX payload" $ do
        it "round-trips LocalCursorContinuity JSON, omits default fields, clamps against body/lines, preserves continuity on same-offset server merge, and emits resume UX flags" $ do
            uidAlice <- expectRight (mkUserId "user-alice-m85-cont")
            docId1   <- expectRight (mkDocumentId "doc-m85-cont-1")
            let richCont :: LocalCursorContinuity
                richCont = LocalCursorContinuity
                    { selectionAnchor   = Just 3
                    , topVisibleLine    = Just 2.5
                    , previewScrollTop  = Just 410
                    , previewScrollLeft = Just (-380)
                    , previewSourceLine = Just 3.25
                    , foldedRanges      = [(1, 2), (3, 4)]
                    }
                richPos :: DocumentCursorPosition
                richPos = DocumentCursorPosition
                    { ownerId      = uidAlice
                    , docId        = docId1
                    , cursorOffset = 14
                    , scrollTop    = 190
                    , updatedAt    = sampleUtcTime
                    , continuity   = richCont
                    }
                encodedRich :: Text
                encodedRich = encodeDocumentCursorPositionJson richPos
            encodedRich `shouldSatisfy` Txt.isInfixOf "\"selectionAnchor\":3"
            encodedRich `shouldSatisfy` Txt.isInfixOf "\"previewScrollLeft\":-380"
            encodedRich `shouldSatisfy` Txt.isInfixOf "\"foldedRanges\":[[1,2],[3,4]]"
            decodeDocumentCursorPositionListJson ("{\"ok\":true,\"items\":[" <> encodedRich <> "]}")
                `shouldBe` Right [richPos]

            -- Empty continuity omits all optional keys
            let plainPos :: DocumentCursorPosition
                plainPos = richPos { continuity = emptyLocalCursorContinuity }
                encodedPlain :: Text
                encodedPlain = encodeDocumentCursorPositionJson plainPos
            encodedPlain `shouldNotSatisfy` Txt.isInfixOf "selectionAnchor"
            encodedPlain `shouldNotSatisfy` Txt.isInfixOf "foldedRanges"

            -- Clamping against a 3-line body with surrogate-pair emoji ("a😀b\n# H\nend")
            -- Line 1: "a😀b" (UTF-16 len 4), '\n' at 4, Line 2: "# H" (5..8), '\n' at 8, Line 3: "end" (9..12)
            let sampleBody :: Text
                sampleBody = "a\x1F600\&b\n# H\nend"
                outOfBoundsPos :: DocumentCursorPosition
                outOfBoundsPos = DocumentCursorPosition
                    { ownerId      = uidAlice
                    , docId        = docId1
                    , cursorOffset = 99
                    , scrollTop    = 120
                    , updatedAt    = sampleUtcTime
                    , continuity   = LocalCursorContinuity
                        { selectionAnchor   = Just 2 -- middle of surrogate pair -> clamps to 1
                        , topVisibleLine    = Just 25.0 -- > 3 lines -> clamps to 3.0
                        , previewScrollTop  = Just 80
                        , previewScrollLeft = Just (-240)
                        , previewSourceLine = Just 12.0 -- > 3 lines -> clamps to 3.0
                        , foldedRanges      = [(2, 3), (2, 10), (5, 8)]
                        }
                    }
                clampedPos :: DocumentCursorPosition
                clampedPos = clampCursorPositionToBody sampleBody outOfBoundsPos
            clampedPos.cursorOffset `shouldBe` 12
            clampedPos.continuity.selectionAnchor `shouldBe` Just 1
            clampedPos.continuity.topVisibleLine `shouldBe` Just 4.0
            clampedPos.continuity.previewScrollLeft `shouldBe` Just (-240)
            clampedPos.continuity.previewSourceLine `shouldBe` Just 4.0
            clampedPos.continuity.foldedRanges `shouldBe` [(2, 3)]

            -- LWW merge: same (cursorOffset, scrollTop) from server preserves local continuity; different position resets continuity
            let localWithCont :: Map.Map DocumentId DocumentCursorPosition
                localWithCont = Map.singleton docId1 richPos
                (mergedSame, _) =
                    mergeServerCursorPositions
                        uidAlice
                        [toSyncedCursorPosition (DocumentCursorPosition uidAlice docId1 14 190 sampleLaterUtcTime emptyLocalCursorContinuity)]
                        localWithCont
            fmap (.continuity) (Map.lookup docId1 mergedSame) `shouldBe` Just richCont

            -- Discard-resume open payload injects continuity + localized resume chip when editor was focused before discard on mobile
            sessionAlice <- mkSampleAuthSession "user-alice-m85-cont" "alice_cont" Nothing
            rawDoc <- mkSampleDocument "doc-m85-cont-1" "Resume UX Doc"
            let docWithBody :: Document
                docWithBody = withDocBody (DocumentBody sampleBody) rawDoc
                mobileDiscardedSt :: ClientState
                mobileDiscardedSt = withDev
                    (\ d -> d
                        { isNarrowViewport = True
                        , hasCoarsePointer = True
                        , wasPageDiscarded = True
                        }
                    )
                    $ withWs
                        (\ ws -> ws
                            { editor      = ws.editor { activeEditor = Just (mkCleanActiveEditor docWithBody) }
                            , cursorState = ws.cursorState { cursorPositions = Map.singleton docWithBody.id clampedPos }
                            }
                        )
                        (mkAuthenticatedStateFor sessionAlice)
            case buildEditorSyncPayloadForOpenWithResume jaMessages False True True mobileDiscardedSt of
                Just pJa -> do
                    pJa.autoFocus `shouldBe` False
                    pJa.initialCursorOffset `shouldBe` Just 12
                    pJa.initialSelectionAnchor `shouldBe` Just 1
                    pJa.initialTopVisibleLine `shouldBe` Just 4.0
                    pJa.initialPreviewScrollLeft `shouldBe` Just (-240)
                    pJa.initialFoldedRanges `shouldBe` [(2, 3)]
                    pJa.resumeHighlight `shouldBe` True
                    pJa.showResumeFocusChip `shouldBe` True
                    pJa.resumeChipLabel `shouldBe` "続きを入力"
                    let cmdJson :: Text
                        cmdJson = encodeEditorCommandJson (CmdSyncDocument pJa)
                    cmdJson `shouldSatisfy` Txt.isInfixOf "\"initialSelectionAnchor\":1"
                    cmdJson `shouldSatisfy` Txt.isInfixOf "\"initialFoldedRanges\":[[2,3]]"
                    cmdJson `shouldSatisfy` Txt.isInfixOf "\"resumeHighlight\":true"
                    cmdJson `shouldSatisfy` Txt.isInfixOf "\"showResumeFocusChip\":true"
                Nothing -> expectationFailure "Expected Just EditorSyncPayload for JA discard resume"
            let mobileEnSt :: ClientState
                mobileEnSt = withDev
                    (\ d -> d { browserLocale = ResolvedLocaleEn })
                    mobileDiscardedSt
            case buildEditorSyncPayloadForOpenWithResume enMessages False True True mobileEnSt of
                Just pEn -> pEn.resumeChipLabel `shouldBe` "Continue typing"
                Nothing  -> expectationFailure "Expected Just EditorSyncPayload for EN discard resume"

            -- ModePreview open sets isPreviewOnlyMode=True directly on CmdSyncDocument so JS defers hidden scroll before syncKeyContext
            let mobilePreviewSt :: ClientState
                mobilePreviewSt = withWs
                    (\ ws -> ws { editor = ws.editor { editorViewMode = ModePreview } })
                    mobileDiscardedSt
            case buildEditorSyncPayloadForOpenWithResume jaMessages False True False mobilePreviewSt of
                Just pPrev -> do
                    pPrev.isPreviewOnlyMode `shouldBe` True
                    encodeEditorCommandJson (CmdSyncDocument pPrev) `shouldSatisfy` Txt.isInfixOf "\"isPreviewOnlyMode\":true"
                Nothing -> expectationFailure "Expected Just EditorSyncPayload for ModePreview discard resume"

        it "satisfies QuickCheck parity between countLogicalLinesFast and computeTextStats across arbitrary CR/LF/CRLF inputs" $
            property $ \ (rawStr :: String) (rawHead :: Int) (rawTop :: Double) ->
                let body :: Text
                    body = Txt.pack rawStr

                    expectedLines :: Int
                    expectedLines = (computeTextStats body).lineCount

                    fastLines :: Int
                    fastLines = countLogicalLinesFast body

                    clampedHead :: Int
                    clampedHead = clampCursorOffsetToBody body rawHead

                    cont :: LocalCursorContinuity
                    cont = emptyLocalCursorContinuity
                        { topVisibleLine    = Just (max 1.0 (min 5000.0 (abs rawTop + 1.0)))
                        , previewSourceLine = Just 9999.0
                        , foldedRanges      = [(1, 2), (1, max 2 expectedLines)]
                        }
                in  fastLines == expectedLines
                        && clampLocalCursorContinuityToBodyWithLineCount (Just expectedLines) body clampedHead cont
                            == clampLocalCursorContinuityToBodyWithLineCount Nothing body clampedHead cont


