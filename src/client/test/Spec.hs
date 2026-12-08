{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE ScopedTypeVariables   #-}

module Main
    ( main
    ) where

import           Control.Monad                        (foldM, foldM_, forM_)
import qualified Data.Aeson                           as Aeson
import           Data.ByteString                      (ByteString)
import qualified Data.ByteString                      as BS
import qualified Data.ByteString.Lazy                 as LazyBS
import           Data.IORef                           (IORef, modifyIORef', newIORef, readIORef, writeIORef)
import qualified Data.Map.Strict                      as Map
import           Data.Maybe                           (fromMaybe, isJust, isNothing)
import qualified Data.Set                             as Set
import           Data.Text                            (Text)
import qualified Data.Text                            as Txt
import qualified Data.Text.Encoding                   as TxtEnc
import           Data.Time.Calendar                   (fromGregorian)
import           Data.Time.Clock                      (UTCTime(..), addUTCTime, secondsToDiffTime)
import           Miso                                 (Component(..))
import           Miso.DSL                             (jsNull)
import           Miso.Effect                          (Schedule(..), mkComponentInfo, runEffect)
import           Miso.Html.Render                     (toHtmlWith)
import           TamaTsuzura.Client.Api
    ( ApiBaseUrl
    , ApiClient(..)
    , ApiClientError(..)
    , AppBasePath
    , HttpMethod(..)
    , HttpRequest(..)
    , HttpResponse(..)
    , HttpTransport(..)
    , buildCompareRevisionsRequest
    , buildCreateDocumentRequest
    , buildDocumentListQueryString
    , buildGetCurrentUserRequest
    , buildGetDocumentRequest
    , buildGetRevisionRequest
    , buildGetSystemVersionRequest
    , buildHealthRequest
    , buildListDocumentsRequest
    , buildListFoldersRequest
    , buildListRevisionsRequest
    , buildListTagsRequest
    , buildLoginRequest
    , buildLogoutRequest
    , buildPermanentDeleteDocumentRequest
    , buildRegisterRequest
    , buildRestoreDocumentRequest
    , buildRestoreRevisionRequest
    , buildRevisionListQueryString
    , buildSoftDeleteDocumentRequest
    , buildUpdateDocumentRequest
    , compareDocumentRevisions
    , createDocument
    , csrfHeaderName
    , defaultApiBaseUrl
    , defaultAppBasePath
    , deriveApiBaseFromPathname
    , deriveAppBaseFromPathname
    , fetchHealth
    , fetchSystemVersion
    , getCurrentUser
    , getDocument
    , getDocumentRevision
    , isAuthMismatchError
    , isUnauthorizedError
    , listDocumentRevisions
    , listDocuments
    , listFolders
    , listTags
    , loginUser
    , logoutUser
    , mkApiBaseUrl
    , mkHttpResponse
    , parseAppBasePath
    , parseJsonResponse
    , parseNoContentResponse
    , percentEncodeQueryComponent
    , permanentDeleteDocument
    , registerUser
    , resolveApiBaseUrl
    , resolveApiBaseUrlWithAppBase
    , resolveAppBasePath
    , restoreDocument
    , restoreDocumentRevision
    , softDeleteDocument
    , updateDocument
    , withExpectedUserId
    )
import           TamaTsuzura.Client.App
    ( AccountSettingsState(..)
    , AuthFormMode(..)
    , AuthFormState(..)
    , AuthState(..)
    , ClientAction(..)
    , ClientEnv(..)
    , ClientState(..)
    , ConflictMergeState(..)
    , ConnectionStatus(..)
    , DraftReconcileResult(..)
    , EditorDraft(..)
    , EditorViewMode(..)
    , FilterState(..)
    , FolderSuggestionItem(..)
    , MergeSession(..)
    , MetadataChoice(..)
    , MetadataField(..)
    , MobilePane(..)
    , NoticePersistence(..)
    , NoticeTimerClient(..)
    , PendingNavigation(..)
    , PendingShortcutConflict(..)
    , RevisionDetailTab(..)
    , RevisionHistoryState(..)
    , SearchPanelState(..)
    , ShortcutEditorOp(..)
    , ShortcutEditorState(..)
    , MacroUiState(..)
    , StatusNotice(..)
    , TagSuggestionItem(..)
    , emptyShortcutEditorState
    , applyAuthSessionChecked
    , applyAuthSubmitted
    , applyDocumentCreated
    , applyDocumentLoaded
    , applyDocumentPermanentlyDeleted
    , applyDocumentRestored
    , applyDocumentSaved
    , applyDocumentSoftDeleted
    , applyDocumentsResult
    , applyMoreDocumentsResult
    , applyDraftStorageEvent
    , applyDraftsLoaded
    , applyNetworkStatusChanged
    , applyOfflineStoreLoaded
    , applyEditorEvent
    , applyExtensionCommand
    , applyFolderSuggestion
    , applyFoldersResult
    , applyHealthResult
    , applyRevisionCompareLoaded
    , applyRevisionDetailLoaded
    , applyRevisionListLoaded
    , applyRevisionRestored
    , applySessionExpired
    , applyTagSuggestion
    , applyTagsResult
    , buildEditorSyncPayload
    , buildEditorSyncPayloadForOpen
    , buildFolderSuggestionItems
    , buildShortcutSyncPayload
    , buildTagSuggestionItems
    , buildListQueryFromFilter
    , buildRecoveryRequestFromStoredDraft
    , currentAuthSession
    , currentUserProfile
    , currentUserId
    , defaultFilterState
    , defaultNoticeAutoDismissMs
    , dismissError
    , dismissNotice
    , expireNoticeIfMatches
    , noopNoticeTimerClient
    , noopSystemDiagnosticsClient
    , SystemDiagnosticsClient(..)
    , ServerVersionLoadState(..)
    , VersionComparison(..)
    , VersionInfoModalState(..)
    , compareClientAndServerVersion
    , setAutoDismissNotice
    , setNoticePaused
    , setStickyNotice
    , statusNoticeMessage
    , draftFromDocument
    , editorDraftFromStored
    , emptyAccountSettingsState
    , emptyAuthFormState
    , emptyEditorDraft
    , emptyRevisionHistoryState
    , emptySearchPanelState
    , formatTagsInput
    , hasActiveFilters
    , initialClientState
    , initialMergeMetadataChoices
    , isCurrentDocumentDirty
    , isDraftDirty
    , lookupClampedCursorPosition
    , shouldAutoFocusEditorOnOpen
    , isExtQuickBarExpanded
    , isListFiltersExpanded
    , activeDetailFilterCount
    , isMobileBottomToolbarActive
    , isNarrowCompactActive
    , shouldGuardUnload
    , applyPendingSavesToBulkDocs
    , defaultDiffLineLimit
    , defaultPreviewRenderLimit
    , defaultRevBodyDisplayLimit
    , mergeDraftAfterSave
    , mkClientComponent
    , nextEditorViewModeForToggle
    , parseDisplayNameInput
    , parseFolderInput
    , parseTagsInput
    , reconcileDocumentWithDraft
    , resetRevisionHistory
    , resetWorkspaceForOfflineCached
    , resetWorkspaceForUnauthenticated
    , toStoredDraft
    , updateClient
    , validateEditorDraft
    , validateLoginForm
    , validateRegisterForm
    )
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorage(..)
    , DraftStorageEvent(..)
    , DraftSyncState(..)
    , StoredDraft(..)
    , decodeDraftStorageEventJson
    , decodeStoredDraftListJson
    , encodeStoredDraftJson
    , encodeStoredDraftMetaJson
    , latestStoredDraft
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    , EditorEvent(..)
    , EditorSearchParams(..)
    , EditorSearchStatus(..)
    , EditorStats(..)
    , EditorSyncPayload(..)
    , HeadingLevel(..)
    , InlineFormatKind(..)
    , ListFormatKind(..)
    , PendingEditorBody(..)
    , ShortcutSyncPayload(..)
    , WritingStats(..)
    , computeGoalProgressPercent
    , computeTextStats
    , computeWritingStats
    , countCodePointsInUtf16Range
    , decodeEditorEventJson
    , decodePendingBodyJson
    , emptyEditorStats
    , emptyWritingStats
    , encodeEditorCommandJson
    , maxStoredWritingGoals
    , parseWritingGoalInput
    )
import           TamaTsuzura.Client.ExtensionRegistry (bundledExtensions)
import           TamaTsuzura.Client.Ffi
    ( ClientBuildInfo(..)
    , RawFetchResult(..)
    , ServiceWorkerStatus(..)
    , SwUpdateCheckResult(..)
    , SwUpdateOutcome(..)
    , decodeClientBuildInfoJson
    , decodeFetchEnvelope
    , decodeFetchResultJson
    , decodeServiceWorkerStatusJson
    , decodeSwUpdateCheckResultJson
    , defaultFetchTimeoutMs
    , emptyClientBuildInfo
    , emptyServiceWorkerStatus
    , encodeFetchMetaJson
    , encodeFetchOptionsJson
    )
import           TamaTsuzura.Client.FileTransfer
    ( ExportBoutenOption(..)
    , ExportConversionOptions(..)
    , ExportSpec(..)
    , ExportTarget(..)
    , FileImportError(..)
    , FilePickResult(..)
    , FileTransferClient(..)
    , ImportedFile(..)
    , buildBulkExportFileName
    , buildBulkExportSpec
    , buildConvertedExportFileName
    , buildConvertedExportSpec
    , buildExportFileName
    , buildExportSpec
    , decodeBulkBeginJson
    , decodeExportResultJson
    , decodeFilePickResultJson
    , defaultExportConversionOptions
    , deriveTitleFromFileName
    , encodeBulkExportDocJson
    , encodeBulkExportFooter
    , encodeBulkExportHeader
    , exportMimeType
    , inferDocumentFormatFromFileName
    , prepareImportedDocumentRequest
    , resolveEffectiveBoutenMode
    , sanitizeExportBaseName
    , stripUtf8Bom
    )
import           TamaTsuzura.Client.I18n
    ( EditorToolsMessages(..)
    , ShortcutUiMessages(..)
    , UiMessages(..)
    , VersionUiMessages(..)
    , WritingStatsMessages(..)
    , formatApiClientError
    , formatDocumentFormat
    , formatExtensionCategory
    , formatExtensionError
    , formatFileImportError
    , formatLoginApiError
    , formatRegisterApiError
    , formatValidationError
    , jaMessages
    , localizeExtensionSummary
    )
import           TamaTsuzura.Client.OfflineSync
    ( BaseMetadataSnapshot(..)
    , CachedAuthProfile(..)
    , CachedDocument(..)
    , CachedDocumentSummary(..)
    , ConflictKind(..)
    , DisplaySettings(..)
    , DocumentCursorPosition(..)
    , EditorContentWidth(..)
    , EditorFontFamily(..)
    , EditorFontSize(..)
    , EditorLineHeight(..)
    , ExtQuickBarMode(..)
    , LayoutDensity(..)
    , MobileToolbarPosition(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , PreviewWritingDirection(..)
    , SyncConflict(..)
    , SyncStatus(..)
    , TabDeleteKind(..)
    , TabSyncEvent(..)
    , ThemeMode(..)
    , UserExtensionPrefs(..)
    , buildConflictRecoveryRequest
    , buildSyncCreateRequest
    , buildSyncUpdateRequest
    , cachedAuthEffectiveExpiry
    , clampCursorOffsetToBody
    , clampCursorPositionToBody
    , clampSplitRatioPercent
    , computeSyncStatus
    , decodeCachedAuthProfileJson
    , decodeCachedDocumentListJson
    , decodeCachedDocumentMaybeJson
    , decodeCachedDocumentSummaryListJson
    , decodeDisplaySettingsJson
    , decodeDocumentCursorPositionListJson
    , decodePendingSyncSaveListJson
    , decodeStoreWriteJson
    , decodeSyncConflictListJson
    , decodeTabSyncEventJson
    , decodeUserExtensionPrefsJson
    , defaultDisplaySettings
    , defaultMaxOfflineAuthTtlSeconds
    , defaultSplitRatioPercent
    , encodeCachedAuthProfileJson
    , encodeCachedDocumentJson
    , encodeDisplaySettingsJson
    , encodeDocumentCursorPositionJson
    , encodePendingSyncSaveJson
    , encodeSyncConflictJson
    , encodeTabSyncEventJson
    , encodeUserExtensionPrefsJson
    , enqueuePendingSave
    , filterCachedDocuments
    , filterCachedSummariesSorted
    , filterCursorPositionsForUser
    , insertCachedDocumentLru
    , isCachedAuthProfileExpired
    , isLocalDocumentId
    , isMergeableConflict
    , isPermanentSyncError
    , maxStoredCursorPositions
    , mergeLoadedPendingSaves
    , mkLocalDocumentId
    , nextPendingSyncSave
    , nextPendingSyncSaveExcluding
    , noopOfflineStore
    , normalizeScrollTop
    , renameCursorPositionInMap
    , renameWritingGoalInMap
    , sanitizeWritingGoalsMap
    , toCachedDocumentSummary
    , upsertWritingGoal
    )
import           TamaTsuzura.Client.Macro
    ( MacroMarkdownAction(..)
    , MacroPlayMode(..)
    , MacroReplayExtResult(..)
    , MacroReplayFinishedPayload(..)
    , MacroReplayRequest(..)
    , MacroSlot(..)
    , MacroSlotId(..)
    , MacroStep(..)
    , MacroStopReason(..)
    , MacroStore(..)
    , defaultMacroStore
    , deleteMacroSlot
    , encodeMacroStoreValue
    , findMacroSlot
    , getActiveMacroSlot
    , maxMacroRepeatCount
    , maxMacroSlots
    , maxMacroSteps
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
    ( CodeBlockCopyConfig(..)
    , HtmlBoutenStyle(..)
    , HtmlWritingDirection(..)
    , ListItem(..)
    , LocatedMarkdownBlock(..)
    , MarkdownBlock(..)
    , MarkdownInline(..)
    , OutlineHeading(..)
    , TableAlign(..)
    , activeOutlineHeadingIndex
    , escapeHtmlText
    , extractOutlineHeadings
    , hasHeadingAnchorInBlocks
    , inlinesPlainText
    , mkSafeUrl
    , normalizeAnchorHref
    , parseInlines
    , parseMarkdown
    , parseMarkdownLocated
    , renderLocatedMarkdownBlocks
    , renderLocatedMarkdownBlocksWithCodeCopy
    , renderLocatedMarkdownBlocksWithOptions
    , renderBlocksAsNovelPlainText
    , renderMarkdownBlocksWithCodeCopy
    , renderMarkdownView
    , renderPlainTextAsHtmlDocumentWithLayout
    , renderStandaloneHtmlDocument
    , renderStandaloneHtmlDocumentWithLayout
    , splitTateChuYoko
    )
import           TamaTsuzura.Client.QuickPalette
    ( AppCommandCategory(..)
    , AppCommandId(..)
    , PaletteCommandKey(..)
    , PaletteMode(..)
    , PaletteUiState(..)
    , QuickCommandCandidate(..)
    , QuickDocCandidate(..)
    , clampActiveIndex
    , initialPaletteUiState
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
import           TamaTsuzura.Client.Routing
    ( AppRoute(..)
    , BrowserRouter(..)
    , HistoryMode(..)
    , RouteParseResult(..)
    , formatAppRoute
    , noopBrowserRouter
    , parseAppRoute
    )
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
    , defaultKeyChords
    , effectiveKeyChords
    , effectivePrimaryKey
    , effectiveShortcutDisplayKeys
    , encodeKeyChord
    , encodeShortcutTarget
    , findConflictingTargets
    , findResetConflicts
    , formatEditorPlaceholder
    , formatEditorPlaceholderWithCustom
    , formatKeyChordCodeMirror
    , formatKeyChordDisplay
    , formatTitleWithCustomShortcut
    , formatTitleWithShortcut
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
import           TamaTsuzura.Client.View
    ( displayTitle
    , displayUserLabel
    , formatIsoTimestampLocal
    , formatLocalTimestamp
    , formatSearchMatchCounter
    , formatUtcTimestamp
    , viewClient
    )
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , CreateDocumentRequest(..)
    , DocumentListQuery(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderListResponse(..)
    , HealthStatus(..)
    , SystemVersionInfo(..)
    , TagListResponse(..)
    , UpdateDocumentRequest(..)
    , defaultCreateDocumentRequest
    , defaultDocumentListQuery
    , emptySystemVersionInfo
    , healthOk
    , mkListLimit
    , mkListOffset
    , mkSearchQuery
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , CsrfToken
    , LoginRequest(..)
    , RegisterRequest(..)
    , RevokeSessionsResponse(..)
    , UserId
    , UserProfile(..)
    , mkCsrfToken
    , mkDisplayName
    , mkPassword
    , mkUserId
    , mkUsername
    )
import           TamaTsuzura.Common.Diff              (UnifiedDiff(..), emptyUnifiedDiff, generateUnifiedDiff)
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentSummary(..)
    , FolderPath
    , RevisionNumber
    , Tag
    , TagSet
    , emptyDocumentTitle
    , emptyTagSet
    , initialRevisionNumber
    , isTrashed
    , mkDocumentId
    , mkDocumentTitle
    , mkFolderPath
    , mkRevisionNumber
    , mkTag
    , mkTagSet
    , mkTagSetFromTexts
    , nextRevisionNumber
    , toDocumentSummary
    )
import           TamaTsuzura.Common.Merge
    ( ConflictBlock(..)
    , ConflictChoice(..)
    , MergeOutcome(..)
    , MergeRegion(..)
    )
import           TamaTsuzura.Common.Revision
    ( RestoreRevisionRequest(..)
    , RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionListResponse(..)
    , RevisionSummary(..)
    , mkContentHash
    , mkRevisionId
    , toRevisionSummary
    )
import           TamaTsuzura.Common.Ruby              (BoutenConvertMode(..), RubyStyle(..))
import           TamaTsuzura.Common.Text              (ToText(..), stripInlineMarkdownForSlug)
import           TamaTsuzura.Common.Validation        (ValidationError(..), maxDocumentBodyBytes)
import           TamaTsuzura.ExtensionApi             (CommandId(..), CommandName(..), Extension(..), ExtensionCategory(..), ExtensionCommand(..), ExtensionContext(..), ExtensionError(..), ExtensionId(..), ExtensionMetadata(..), ExtensionName(..), ExtensionResult(..), TextSelection(..), defaultExtensionVersion, validateExtensionRegistry)
import           Test.Hspec                           (Spec, describe, expectationFailure, hspec, it, shouldBe, shouldNotSatisfy, shouldReturn, shouldSatisfy)
import           Test.QuickCheck                      (elements, forAll, listOf, property)

main :: IO ()
main = hspec spec

spec :: Spec
spec = do
    describe "TamaTsuzura.Client.Ffi pure JSON bridge" $ do
        it "encodes request options distinguishing Nothing vs empty body" $ do
            let noBodyJson :: Text
                noBodyJson = encodeFetchOptionsJson "GET" [("Accept", "application/json")] Nothing

                emptyBodyJson :: Text
                emptyBodyJson = encodeFetchOptionsJson "POST" [] (Just "")
            noBodyJson `shouldSatisfy` Txt.isInfixOf "\"body\":null"
            emptyBodyJson `shouldSatisfy` Txt.isInfixOf "\"body\":\"\""

        it "decodes ok and error JSFFI fetch payloads" $ do
            decodeFetchResultJson "{\"ok\":true,\"status\":200,\"body\":\"{\\\"status\\\":\\\"ok\\\"}\"}"
                `shouldBe` RawFetchOk 200 Nothing "{\"status\":\"ok\"}"
            decodeFetchResultJson "{\"ok\":true,\"status\":204,\"body\":\"\"}"
                `shouldBe` RawFetchOk 204 Nothing ""
            decodeFetchResultJson "{\"ok\":false,\"error\":\"Failed to fetch\"}"
                `shouldBe` RawFetchFailed "Failed to fetch"

        it "rejects malformed JSFFI payloads safely" $ do
            case decodeFetchResultJson "not-json" of
                RawFetchFailed msg -> msg `shouldSatisfy` Txt.isInfixOf "Malformed"
                RawFetchOk{}       -> expectationFailure "Expected RawFetchFailed"
            case decodeFetchResultJson "{\"ok\":true}" of
                RawFetchFailed msg -> msg `shouldSatisfy` Txt.isInfixOf "Missing HTTP status"
                RawFetchOk{}       -> expectationFailure "Expected RawFetchFailed"

    describe "TamaTsuzura.Client.Api URL encoding and request builders" $ do
        it "normalizes trailing slashes in ApiBaseUrl" $ do
            toText defaultApiBaseUrl `shouldBe` ""
            toText (mkApiBaseUrl "  /notes/// ") `shouldBe` "/notes"
            toText (mkApiBaseUrl "http://127.0.0.1:8080/") `shouldBe` "http://127.0.0.1:8080"

        it "derives subdirectory API base from location pathname and prioritizes explicit configuration" $ do
            toText (deriveApiBaseFromPathname "") `shouldBe` ""
            toText (deriveApiBaseFromPathname "/") `shouldBe` ""
            toText (deriveApiBaseFromPathname "///") `shouldBe` ""
            toText (deriveApiBaseFromPathname "/index.html") `shouldBe` ""
            toText (deriveApiBaseFromPathname "editor/index.html") `shouldBe` ""
            toText (deriveApiBaseFromPathname "/editor/") `shouldBe` "/editor"
            toText (deriveApiBaseFromPathname "//editor/") `shouldBe` "/editor"
            toText (deriveApiBaseFromPathname "//evil.com/index.html") `shouldBe` "/evil.com"
            toText (deriveApiBaseFromPathname "/editor/index.html") `shouldBe` "/editor"
            toText (deriveApiBaseFromPathname "/tools/editor/index.html?doc=1#top") `shouldBe` "/tools/editor"
            toText (resolveApiBaseUrl "" "/editor/") `shouldBe` "/editor"
            toText (resolveApiBaseUrl "   " "/editor/index.html") `shouldBe` "/editor"
            toText (resolveApiBaseUrl "/" "/editor/") `shouldBe` ""
            toText (resolveApiBaseUrl "/custom/" "/editor/") `shouldBe` "/custom"
            toText (resolveApiBaseUrl "http://127.0.0.1:8080/" "/editor/") `shouldBe` "http://127.0.0.1:8080"
            (buildHealthRequest (resolveApiBaseUrl "" "/editor/")).url `shouldBe` "/editor/api/health"
            -- Per-document deep-link paths strip /documents/<docId>[/] cleanly
            toText (deriveApiBaseFromPathname "/documents/550e8400-e29b-41d4-a716-446655440000") `shouldBe` ""
            toText (deriveApiBaseFromPathname "/documents/doc_1/") `shouldBe` ""
            toText (deriveApiBaseFromPathname "/editor/documents/550e8400-e29b-41d4-a716-446655440000") `shouldBe` "/editor"
            toText (deriveApiBaseFromPathname "/editor/documents/doc_1/") `shouldBe` "/editor"
            toText (deriveApiBaseFromPathname "/tools/editor/documents/doc-1?x=1#heading") `shouldBe` "/tools/editor"
            -- A subdirectory literally named /documents/ is not mistaken for a document route
            toText (deriveApiBaseFromPathname "/documents/") `shouldBe` "/documents"
            toText (deriveApiBaseFromPathname "/documents/index.html") `shouldBe` "/documents"
            toText (deriveApiBaseFromPathname "/documents/documents/doc-1") `shouldBe` "/documents"
            (buildHealthRequest (resolveApiBaseUrl "" "/editor/documents/doc-1")).url `shouldBe` "/editor/api/health"

        it "separates same-origin AppBasePath from cross-origin ApiBaseUrl safely" $ do
            toText defaultAppBasePath `shouldBe` ""
            fmap toText (parseAppBasePath "/") `shouldBe` Just ""
            fmap toText (parseAppBasePath "/editor/") `shouldBe` Just "/editor"
            fmap toText (parseAppBasePath "/tools/editor") `shouldBe` Just "/tools/editor"
            parseAppBasePath "" `shouldBe` Nothing
            parseAppBasePath "   " `shouldBe` Nothing
            parseAppBasePath "http://127.0.0.1:8080" `shouldBe` Nothing
            parseAppBasePath "https://example.com/editor" `shouldBe` Nothing
            parseAppBasePath "//evil.com/editor" `shouldBe` Nothing
            parseAppBasePath "/\\evil.com" `shouldBe` Nothing
            parseAppBasePath "editor" `shouldBe` Nothing
            toText (deriveAppBaseFromPathname "/editor/documents/doc-1") `shouldBe` "/editor"
            toText (deriveAppBaseFromPathname "/documents/documents/doc-1") `shouldBe` "/documents"
            toText (deriveAppBaseFromPathname "/\\evil.com/index.html") `shouldBe` ""
            -- Explicit meta > module-derived > pathname-derived, ignoring cross-origin config
            toText (resolveAppBasePath "/meta-base/" "/module-base/" "/other/documents/doc-1") `shouldBe` "/meta-base"
            toText (resolveAppBasePath "/" "/module-base/" "/other/documents/doc-1") `shouldBe` ""
            toText (resolveAppBasePath "" "/module-base/" "/other/documents/doc-1") `shouldBe` "/module-base"
            toText (resolveAppBasePath "https://api.example.com" "/module-base/" "/other/documents/doc-1") `shouldBe` "/module-base"
            toText (resolveAppBasePath "//evil.com" "https://evil.com" "/editor/documents/doc-1") `shouldBe` "/editor"
            toText (resolveAppBasePath "" "" "/editor/documents/doc-1") `shouldBe` "/editor"
            let appBase :: AppBasePath
                appBase = resolveAppBasePath "" "/editor/" "/editor/documents/doc-1"
            toText (resolveApiBaseUrlWithAppBase "" appBase) `shouldBe` "/editor"
            toText (resolveApiBaseUrlWithAppBase "http://127.0.0.1:8080/" appBase) `shouldBe` "http://127.0.0.1:8080"

        it "percent-encodes UTF-8 Japanese and reserved query characters" $ do
            percentEncodeQueryComponent "abc-123_.~" `shouldBe` "abc-123_.~"
            percentEncodeQueryComponent "a&b=c d+e%f" `shouldBe` "a%26b%3Dc%20d%2Be%25f"
            percentEncodeQueryComponent "仕事/メモ" `shouldBe` "%E4%BB%95%E4%BA%8B%2F%E3%83%A1%E3%83%A2"

        it "never emits unencoded query delimiter characters (QuickCheck)" $
            property $ \ (rawStr :: String) ->
                let encoded :: Text
                    encoded = percentEncodeQueryComponent (Txt.pack rawStr)
                in  not (Txt.any (`elem` ['&', '=', '?', '#', ' ', '+']) encoded)

        it "omits default parameters in DocumentListQuery and encodes non-default ones" $ do
            buildDocumentListQueryString defaultDocumentListQuery `shouldBe` ""
            tagVal    <- expectRight (mkTag "仕事")
            folderVal <- expectRight (mkFolderPath "work/notes")
            searchVal <- expectRight (mkSearchQuery "検索 & テスト")
            limitVal  <- expectRight (mkListLimit 20)
            offsetVal <- expectRight (mkListOffset 40)

            let query :: DocumentListQuery
                query = DocumentListQuery
                    { status            = StatusTrashed
                    , tag               = Just tagVal
                    , folder            = Just folderVal
                    , includeSubfolders = True
                    , search            = searchVal
                    , sort              = SortTitleAsc
                    , limit             = limitVal
                    , offset            = offsetVal
                    }
                qs :: Text
                qs = buildDocumentListQueryString query
            qs `shouldBe`
                "?status=trashed&tag=%E4%BB%95%E4%BA%8B&folder=work%2Fnotes&include_subfolders=true&q=%E6%A4%9C%E7%B4%A2%20%26%20%E3%83%86%E3%82%B9%E3%83%88&sort=title_asc&limit=20&offset=40"

        it "does not emit include_subfolders when folder is Nothing" $ do
            let query :: DocumentListQuery
                query = DocumentListQuery
                    { status            = defaultDocumentListQuery.status
                    , tag               = defaultDocumentListQuery.tag
                    , folder            = Nothing
                    , includeSubfolders = True
                    , search            = defaultDocumentListQuery.search
                    , sort              = defaultDocumentListQuery.sort
                    , limit             = defaultDocumentListQuery.limit
                    , offset            = defaultDocumentListQuery.offset
                    }
            buildDocumentListQueryString query `shouldBe` ""

        it "builds accurate HTTP requests for all M1/M3 endpoints and attaches X-CSRF-Token on state changes" $ do
            docId <- expectRight (mkDocumentId "doc-123")
            csrf  <- mkSampleCsrfToken
            uname <- expectRight (mkUsername "alice_01")
            pass  <- expectRight (mkPassword "secret-pass-123")
            let base :: ApiBaseUrl
                base = mkApiBaseUrl "/app/"

                healthReq :: HttpRequest
                healthReq = buildHealthRequest base

                meReq :: HttpRequest
                meReq = buildGetCurrentUserRequest base

                loginReq :: HttpRequest
                loginReq = buildLoginRequest base (LoginRequest uname pass)

                logoutReq :: HttpRequest
                logoutReq = buildLogoutRequest base csrf

                listReq :: HttpRequest
                listReq = buildListDocumentsRequest base defaultDocumentListQuery

                getReq :: HttpRequest
                getReq = buildGetDocumentRequest base docId

                softDelReq :: HttpRequest
                softDelReq = buildSoftDeleteDocumentRequest base csrf docId

                restoreReq :: HttpRequest
                restoreReq = buildRestoreDocumentRequest base csrf docId

                permDelReq :: HttpRequest
                permDelReq = buildPermanentDeleteDocumentRequest base csrf docId

                tagsReq :: HttpRequest
                tagsReq = buildListTagsRequest base

                foldersReq :: HttpRequest
                foldersReq = buildListFoldersRequest base

            (healthReq.method, healthReq.url) `shouldBe` (MethodGet, "/app/api/health")
            (meReq.method, meReq.url) `shouldBe` (MethodGet, "/app/api/auth/me")
            (loginReq.method, loginReq.url) `shouldBe` (MethodPost, "/app/api/auth/login")
            (logoutReq.method, logoutReq.url) `shouldBe` (MethodPost, "/app/api/auth/logout")
            lookup csrfHeaderName logoutReq.headers `shouldBe` Just (toText csrf)
            (listReq.method, listReq.url) `shouldBe` (MethodGet, "/app/api/documents")
            (getReq.method, getReq.url) `shouldBe` (MethodGet, "/app/api/documents/doc-123")
            (softDelReq.method, softDelReq.url) `shouldBe` (MethodDelete, "/app/api/documents/doc-123")
            lookup csrfHeaderName softDelReq.headers `shouldBe` Just (toText csrf)
            (restoreReq.method, restoreReq.url) `shouldBe` (MethodPost, "/app/api/documents/doc-123/restore")
            lookup csrfHeaderName restoreReq.headers `shouldBe` Just (toText csrf)
            (permDelReq.method, permDelReq.url) `shouldBe` (MethodDelete, "/app/api/documents/doc-123/permanent")
            lookup csrfHeaderName permDelReq.headers `shouldBe` Just (toText csrf)
            (tagsReq.method, tagsReq.url) `shouldBe` (MethodGet, "/app/api/tags")
            (foldersReq.method, foldersReq.url) `shouldBe` (MethodGet, "/app/api/folders")

            regReq <- expectRight (buildRegisterRequest base (RegisterRequest uname Nothing pass))
            regReq.method `shouldBe` MethodPost
            regReq.url `shouldBe` "/app/api/auth/register"
            regReq.body `shouldSatisfy` (/= Nothing)

            shortPass <- expectRight (mkPassword "short")
            buildRegisterRequest base (RegisterRequest uname Nothing shortPass)
                `shouldBe` Left (PasswordTooShort 5 8)

            createReq <- expectRight (buildCreateDocumentRequest base csrf defaultCreateDocumentRequest)
            createReq.method `shouldBe` MethodPost
            createReq.url `shouldBe` "/app/api/documents"
            createReq.body `shouldSatisfy` (/= Nothing)
            lookup csrfHeaderName createReq.headers `shouldBe` Just (toText csrf)

            updateReq <- expectRight $ buildUpdateDocumentRequest base csrf docId UpdateDocumentRequest
                { title        = emptyDocumentTitle
                , body         = DocumentBody "updated"
                , format       = FormatPlainText
                , folder       = Nothing
                , tags         = emptyTagSet
                , baseRevision = Nothing
                , baseUpdatedAt = Nothing
                }
            updateReq.method `shouldBe` MethodPut
            updateReq.url `shouldBe` "/app/api/documents/doc-123"
            lookup csrfHeaderName updateReq.headers `shouldBe` Just (toText csrf)

        it "rejects oversized document body and short register password before hitting transport" $ do
            csrf <- mkSampleCsrfToken
            uname <- expectRight (mkUsername "alice_01")
            shortPass <- expectRight (mkPassword "short")
            let hugeBody :: DocumentBody
                hugeBody = DocumentBody (Txt.replicate (maxDocumentBodyBytes + 1) "a")

                req :: CreateDocumentRequest
                req = CreateDocumentRequest
                    { title  = emptyDocumentTitle
                    , body   = hugeBody
                    , format = FormatMarkdown
                    , folder = Nothing
                    , tags   = emptyTagSet
                    }

                client :: ApiClient
                client = ApiClient
                    { baseUrl        = defaultApiBaseUrl
                    , transport      = HttpTransport (\ _ -> pure (Left "must not be called"))
                    , expectedUserId = Nothing
                    }
            regRes <- registerUser client (RegisterRequest uname Nothing shortPass)
            case regRes of
                Left (ClientValidationError PasswordTooShort{}) -> pure ()
                other -> expectationFailure ("Expected PasswordTooShort, got: " <> show other)

            res <- createDocument client csrf req
            case res of
                Left (ClientValidationError BodyTooLarge{}) -> pure ()
                other -> expectationFailure ("Expected ClientValidationError BodyTooLarge, got: " <> show other)

            docId <- expectRight (mkDocumentId "doc-huge")
            let updReq :: UpdateDocumentRequest
                updReq = UpdateDocumentRequest
                    { title        = emptyDocumentTitle
                    , body         = hugeBody
                    , format       = FormatMarkdown
                    , folder       = Nothing
                    , tags         = emptyTagSet
                    , baseRevision = Nothing
                    , baseUpdatedAt = Nothing
                    }
            updRes <- updateDocument client csrf docId updReq
            case updRes of
                Left (ClientValidationError BodyTooLarge{}) -> pure ()
                other -> expectationFailure ("Expected ClientValidationError BodyTooLarge on update, got: " <> show other)

    describe "TamaTsuzura.Client.Api response parsing and transport execution" $ do
        it "parses structured ApiError JSON on 4xx/5xx responses" $ do
            let apiErr :: ApiError
                apiErr = ApiError
                    { code    = ErrConflict
                    , message = "Cannot update trashed document"
                    , field   = Nothing
                    }
                res :: HttpResponse
                res = HttpResponse
                    { statusCode = 409
                    , body       = encodeStrict apiErr
                    , authUserId = Nothing
                    }
            (parseJsonResponse 200 res :: Either ApiClientError Document)
                `shouldBe` Left (ClientApiError 409 apiErr)

        it "falls back to ClientHttpError on non-JSON HTTP errors and handles 204 No Content" $ do
            let htmlErr :: HttpResponse
                htmlErr = HttpResponse
                    { statusCode = 502
                    , body       = "Bad Gateway"
                    , authUserId = Nothing
                    }

                redirectRes :: HttpResponse
                redirectRes = HttpResponse
                    { statusCode = 302
                    , body       = "Found"
                    , authUserId = Nothing
                    }

                malformedOk :: HttpResponse
                malformedOk = HttpResponse
                    { statusCode = 200
                    , body       = "{invalid-json"
                    , authUserId = Nothing
                    }
            (parseJsonResponse 200 htmlErr :: Either ApiClientError Document)
                `shouldBe` Left (ClientHttpError 502 "Bad Gateway")
            (parseJsonResponse 200 redirectRes :: Either ApiClientError Document)
                `shouldBe` Left (ClientHttpError 302 "Found")
            case (parseJsonResponse 200 malformedOk :: Either ApiClientError Document) of
                Left ClientDecodeError{} -> pure ()
                other -> expectationFailure ("Expected ClientDecodeError, got: " <> show other)
            parseNoContentResponse (mkHttpResponse 204 "") `shouldBe` Right ()
            parseNoContentResponse htmlErr `shouldBe` Left (ClientHttpError 502 "Bad Gateway")

        it "executes all high-level auth and document API operations against injected HttpTransport" $ do
            sampleDoc <- mkSampleDocument "doc-1" "執筆メモ"
            sampleTag <- expectRight (mkTag "メモ")
            sampleFolder <- expectRight (mkFolderPath "diary/2026")
            session <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            pass <- expectRight (mkPassword "secret-password-123")
            let csrf :: CsrfToken
                csrf = session.csrfToken

                sampleSummary :: DocumentSummary
                sampleSummary = toDocumentSummary sampleDoc

                sampleList :: DocumentListResponse
                sampleList = DocumentListResponse
                    { documents = [sampleSummary]
                    , total     = 1
                    }

                sampleTags :: TagListResponse
                sampleTags = TagListResponse { tags = [sampleTag] }

                sampleFolders :: FolderListResponse
                sampleFolders = FolderListResponse { folders = [sampleFolder] }

            lastReqRef <- newIORef (Nothing :: Maybe HttpRequest)
            let mkClient :: HttpResponse -> ApiClient
                mkClient fixedRes = ApiClient
                    { baseUrl        = defaultApiBaseUrl
                    , transport      = recordingTransport lastReqRef (Right fixedRes)
                    , expectedUserId = Nothing
                    }

            eHealth <- fetchHealth (mkClient (mkHttpResponse 200 (encodeStrict healthOk)))
            eHealth `shouldBe` Right healthOk

            eReg <- registerUser (mkClient (mkHttpResponse 201 (encodeStrict session)))
                (RegisterRequest session.user.username session.user.displayName pass)
            eReg `shouldBe` Right session

            eLogin <- loginUser (mkClient (mkHttpResponse 200 (encodeStrict session)))
                (LoginRequest session.user.username pass)
            eLogin `shouldBe` Right session

            eMe <- getCurrentUser (mkClient (mkHttpResponse 200 (encodeStrict session)))
            eMe `shouldBe` Right session

            eLogout <- logoutUser (mkClient (mkHttpResponse 204 "")) csrf
            eLogout `shouldBe` Right ()

            eList <- listDocuments (mkClient (mkHttpResponse 200 (encodeStrict sampleList))) defaultDocumentListQuery
            eList `shouldBe` Right sampleList

            eCreated <- createDocument (mkClient (mkHttpResponse 201 (encodeStrict sampleDoc))) csrf defaultCreateDocumentRequest
            eCreated `shouldBe` Right sampleDoc

            eGot <- getDocument (mkClient (mkHttpResponse 200 (encodeStrict sampleDoc))) sampleDoc.id
            eGot `shouldBe` Right sampleDoc

            let updReq :: UpdateDocumentRequest
                updReq = UpdateDocumentRequest
                    { title        = sampleDoc.title
                    , body         = DocumentBody "更新本文"
                    , format       = FormatMarkdown
                    , folder       = Nothing
                    , tags         = emptyTagSet
                    , baseRevision = Nothing
                    , baseUpdatedAt = Nothing
                    }
            eUpdated <- updateDocument (mkClient (mkHttpResponse 200 (encodeStrict sampleDoc))) csrf sampleDoc.id updReq
            eUpdated `shouldBe` Right sampleDoc

            eSoftDel <- softDeleteDocument (mkClient (mkHttpResponse 200 (encodeStrict sampleDoc))) csrf sampleDoc.id
            eSoftDel `shouldBe` Right sampleDoc

            eRestored <- restoreDocument (mkClient (mkHttpResponse 200 (encodeStrict sampleDoc))) csrf sampleDoc.id
            eRestored `shouldBe` Right sampleDoc

            ePermDel <- permanentDeleteDocument (mkClient (mkHttpResponse 204 "")) csrf sampleDoc.id
            ePermDel `shouldBe` Right ()

            eTags <- listTags (mkClient (mkHttpResponse 200 (encodeStrict sampleTags)))
            eTags `shouldBe` Right sampleTags

            eFolders <- listFolders (mkClient (mkHttpResponse 200 (encodeStrict sampleFolders)))
            eFolders `shouldBe` Right sampleFolders

            mLastReq <- readIORef lastReqRef
            fmap (\ r -> r.url) mLastReq `shouldBe` Just "/api/folders"

            isUnauthorizedError (ClientApiError 401 (ApiError ErrUnauthorized "unauth" Nothing)) `shouldBe` True
            isUnauthorizedError (ClientHttpError 401 "Unauthorized") `shouldBe` True
            isUnauthorizedError (ClientApiError 403 (ApiError ErrForbidden "csrf" Nothing)) `shouldBe` False
            isUnauthorizedError (ClientNetworkError "offline") `shouldBe` False

        it "propagates network transport failures as ClientNetworkError" $ do
            let failClient :: ApiClient
                failClient = ApiClient
                    { baseUrl        = defaultApiBaseUrl
                    , transport      = HttpTransport (\ _ -> pure (Left "offline"))
                    , expectedUserId = Nothing
                    }
            res <- fetchHealth failClient
            res `shouldBe` Left (ClientNetworkError "offline")

    describe "TamaTsuzura.Client.App state transitions and bundled extensions" $ do
        it "initializes empty document state with injected bundled extension metadata" $ do
            let state :: ClientState
                state = initialClientState bundledExtensions
            state.connectionStatus `shouldBe` ConnChecking
            state.mobilePane `shouldBe` PaneList
            state.editorViewMode `shouldBe` ModeEdit
            state.draft `shouldBe` emptyEditorDraft
            length state.extensionCatalog `shouldBe` 4
            Set.size state.enabledExtensions `shouldBe` 3
            fmap length (validateExtensionRegistry bundledExtensions) `shouldBe` Right 4

        it "applies a bundled extension command, bumps sync version, and rejects unknown ids" $ do
            doc <- mkSampleDocument "doc-ext" "拡張テスト"
            let base :: ClientState
                base = (initialClientState bundledExtensions)
                    { selectedDocument = Just doc
                    , draft            = withDraftBody (DocumentBody "line1   \nline2\t\n") emptyEditorDraft
                    }
            case applyExtensionCommand bundledExtensions (ExtensionId "trim-trailing-spaces") (CommandId "trim") base of
                Right (updated, _, _) -> do
                    updated.draft.body `shouldBe` DocumentBody "line1\nline2\n"
                    updated.editorSyncVersion `shouldBe` base.editorSyncVersion + 1
                Left err -> expectationFailure ("Expected Right, got: " <> show err)
            applyExtensionCommand bundledExtensions (ExtensionId "non-existent") (CommandId "trim") base
                `shouldBe` Left (ExtensionCommandNotFound (ExtensionId "non-existent") (CommandId "trim"))

        it "parses folder/tags inputs and validates EditorDraft into UpdateDocumentRequest" $ do
            parseFolderInput "   " `shouldBe` Right Nothing
            expectedFolder <- expectRight (mkFolderPath "work/notes")
            parseFolderInput " /work/notes/ " `shouldBe` Right (Just expectedFolder)
            parseFolderInput "a/../b" `shouldSatisfy` isLeftEither

            parsedTags <- expectRight (parseTagsInput "メモ, アイデア、作業，メモ ")
            formatTagsInput parsedTags `shouldBe` "アイデア, メモ, 作業"

            let validDraft :: EditorDraft
                validDraft = EditorDraft
                    { titleInput  = "  設計書  "
                    , body        = DocumentBody "# タイトル\n本文"
                    , format      = FormatMarkdown
                    , folderInput = "work/notes"
                    , tagsInput   = "設計, メモ"
                    }
            req <- expectRight (validateEditorDraft validDraft)
            toText req.title `shouldBe` "設計書"
            req.folder `shouldBe` Just expectedFolder
            formatTagsInput req.tags `shouldBe` "メモ, 設計"

            let invalidTitleDraft :: EditorDraft
                invalidTitleDraft = withDraftTitle "bad\ntitle" validDraft
            validateEditorDraft invalidTitleDraft `shouldBe` Left TitleContainsControlChar

            let oversizedDraft :: EditorDraft
                oversizedDraft = withDraftBody (DocumentBody (Txt.replicate (maxDocumentBodyBytes + 1) "a")) validDraft
            validateEditorDraft oversizedDraft
                `shouldBe` Left (BodyTooLarge (maxDocumentBodyBytes + 1) maxDocumentBodyBytes)

        it "detects unsaved dirty state accurately for active and trashed documents" $ do
            doc <- mkSampleDocument "doc-dirty" "元のタイトル"
            let cleanDraft :: EditorDraft
                cleanDraft = draftFromDocument doc
            isDraftDirty doc cleanDraft `shouldBe` False
            isDraftDirty doc (withDraftTitle "  元のタイトル  " cleanDraft) `shouldBe` False
            isDraftDirty doc (withDraftBody (DocumentBody "変更後") cleanDraft) `shouldBe` True
            isDraftDirty doc (withDraftFormat FormatPlainText cleanDraft) `shouldBe` True
            isDraftDirty doc (withDraftFolder "work/sub" cleanDraft) `shouldBe` True
            isDraftDirty doc (withDraftFolder "../invalid" cleanDraft) `shouldBe` True
            isDraftDirty doc (withDraftTags "新規タグ" cleanDraft) `shouldBe` True
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleUtcTime) doc
            isDraftDirty trashedDoc (withDraftBody (DocumentBody "ignored") cleanDraft) `shouldBe` False

        it "builds DocumentListQuery from FilterState and checks active filter presence" $ do
            hasActiveFilters defaultFilterState `shouldBe` False
            tagA <- expectRight (mkTag "メモ")
            folderA <- expectRight (mkFolderPath "work/docs")
            let flt :: FilterState
                flt = FilterState
                    { status            = StatusTrashed
                    , searchInput       = "  検索語  "
                    , selectedTag       = Just tagA
                    , selectedFolder    = Just folderA
                    , includeSubfolders = True
                    , sortOrder         = SortUpdatedDesc
                    }
            hasActiveFilters flt `shouldBe` True
            q <- expectRight (buildListQueryFromFilter flt)
            q.status `shouldBe` StatusTrashed
            q.tag `shouldBe` Just tagA
            q.folder `shouldBe` Just folderA
            q.includeSubfolders `shouldBe` True
            fmap toText q.search `shouldBe` Just "検索語"
            buildListQueryFromFilter (flt { searchInput = "bad\nquery" })
                `shouldBe` Left SearchQueryContainsControlChar

        it "transitions document loading with stale-response guard, save, soft-delete, restore, and permanent delete" $ do
            docA <- mkSampleDocument "doc-a" "文書A"
            docB <- mkSampleDocument "doc-b" "文書B"
            let s0 :: ClientState
                s0 = (initialClientState bundledExtensions)
                    { openingDocumentId = Just docB.id
                    }
                -- Stale response for docA must be ignored while waiting for docB
                afterStale :: ClientState
                afterStale = applyDocumentLoaded jaMessages docA.id (Right docA) s0

                afterLoadB :: ClientState
                afterLoadB = applyDocumentLoaded jaMessages docB.id (Right docB) afterStale

                edited :: ClientState
                edited =
                    let modified :: ClientState
                        modified = applyEditorEvent (EvtBodyChanged "更新本文" emptyEditorStats Nothing Nothing) afterLoadB
                    in  modified
                            { savingDocument = Just (docB.id, modified.draft)
                            }

                savedDocB :: Document
                savedDocB = withDocBody (DocumentBody "更新本文") docB

                afterSave :: ClientState
                afterSave = applyDocumentSaved jaMessages docB.id (Right savedDocB) edited

                trashedDocB :: Document
                trashedDocB = withDocDeletedAt (Just sampleUtcTime) savedDocB

                afterTrash :: ClientState
                afterTrash = applyDocumentSoftDeleted jaMessages docB.id (Right trashedDocB) afterSave

                inTrashView :: ClientState
                inTrashView = afterTrash
                    { filterState       = withFilterStatus StatusTrashed defaultFilterState
                    , documentSummaries = [toDocumentSummary trashedDocB]
                    , totalDocuments    = 1
                    , selectedDocument  = Just trashedDocB
                    , draft             = draftFromDocument trashedDocB
                    }

                afterRestore :: ClientState
                afterRestore = applyDocumentRestored jaMessages docB.id (Right savedDocB) inTrashView

                afterPermDel :: ClientState
                afterPermDel = applyDocumentPermanentlyDeleted jaMessages docB.id (Right ()) inTrashView
            afterStale.selectedDocument `shouldBe` Nothing
            afterLoadB.selectedDocument `shouldBe` Just docB
            afterLoadB.mobilePane `shouldBe` PaneEditor
            isCurrentDocumentDirty edited `shouldBe` True
            isCurrentDocumentDirty afterSave `shouldBe` False
            statusNoticeMessage afterSave `shouldBe` Just jaMessages.noticeSaved
            dismissNotice afterSave `shouldSatisfy` (isNothing . (.statusNotice))
            afterTrash.selectedDocument `shouldBe` Nothing
            afterTrash.mobilePane `shouldBe` PaneList
            statusNoticeMessage afterTrash `shouldBe` Just jaMessages.noticeMovedToTrash
            afterRestore.documentSummaries `shouldBe` []
            afterRestore.selectedDocument `shouldBe` Just savedDocB
            statusNoticeMessage afterRestore `shouldBe` Just jaMessages.noticeRestored
            afterPermDel.documentSummaries `shouldBe` []
            afterPermDel.selectedDocument `shouldBe` Nothing
            statusNoticeMessage afterPermDel `shouldBe` Just jaMessages.noticePermanentlyDeleted

        it "preserves concurrent edits typed during in-flight save and prevents stale/trash list corruption" $ do
            doc <- mkSampleDocument "doc-race" "初期"
            let sentDraft :: EditorDraft
                sentDraft = withDraftTitle "  送信タイトル  " (draftFromDocument doc)

                typedDuringSave :: EditorDraft
                typedDuringSave = withDraftBody (DocumentBody "保存中に追記した本文") sentDraft

                inFlightState :: ClientState
                inFlightState = (initialClientState bundledExtensions)
                    { selectedDocument  = Just doc
                    , draft             = typedDuringSave
                    , savingDocument    = Just (doc.id, sentDraft)
                    , documentSummaries = [toDocumentSummary doc]
                    , totalDocuments    = 1
                    }

            savedTitle <- expectRight (mkDocumentTitle "送信タイトル")
            let serverDoc :: Document
                serverDoc = Document
                    { id        = doc.id
                    , title     = savedTitle
                    , body      = sentDraft.body
                    , format    = doc.format
                    , folder    = doc.folder
                    , tags      = doc.tags
                    , revision  = doc.revision
                    , createdAt = doc.createdAt
                    , updatedAt = doc.updatedAt
                    , deletedAt = Nothing
                    }

                afterSave :: ClientState
                afterSave = applyDocumentSaved jaMessages doc.id (Right serverDoc) inFlightState

                merged :: EditorDraft
                merged = mergeDraftAfterSave sentDraft (draftFromDocument serverDoc) typedDuringSave

                inTrashTab :: ClientState
                inTrashTab = inFlightState
                    { filterState       = withFilterStatus StatusTrashed defaultFilterState
                    , documentSummaries = []
                    }

                afterSaveInTrash :: ClientState
                afterSaveInTrash = applyDocumentSaved jaMessages doc.id (Right serverDoc) inTrashTab
            merged.titleInput `shouldBe` "送信タイトル"
            merged.body `shouldBe` DocumentBody "保存中に追記した本文"
            afterSave.draft `shouldBe` merged
            -- Concurrent body edit keeps dirty flag True so user can save again without data loss
            isCurrentDocumentDirty afterSave `shouldBe` True
            -- Saving an active doc while viewing Trash must not inject it into the Trash list
            afterSaveInTrash.documentSummaries `shouldBe` []

        it "ignores stale DocumentsLoaded responses with outdated request sequence numbers" $ do
            docNew <- mkSampleDocument "doc-latest" "最新一覧"
            docOld <- mkSampleDocument "doc-stale" "古い一覧"
            let s0 :: ClientState
                s0 = (initialClientState bundledExtensions)
                    { listRequestSeq     = 3
                    , isLoadingDocuments = True
                    }

                afterStale :: ClientState
                afterStale = applyDocumentsResult jaMessages 2 (Right (DocumentListResponse [toDocumentSummary docOld] 1)) s0

                afterFresh :: ClientState
                afterFresh = applyDocumentsResult jaMessages 3 (Right (DocumentListResponse [toDocumentSummary docNew] 1)) afterStale
            afterStale.documentSummaries `shouldBe` []
            afterStale.isLoadingDocuments `shouldBe` True
            afterFresh.documentSummaries `shouldBe` [toDocumentSummary docNew]
            afterFresh.isLoadingDocuments `shouldBe` False

        it "applies CodeMirror editor events and ignores body changes on read-only trashed documents" $ do
            doc <- mkSampleDocument "doc-evt" "編集対象"
            let base :: ClientState
                base = (initialClientState bundledExtensions)
                    { selectedDocument = Just doc
                    , draft            = draftFromDocument doc
                    }
                stats :: EditorStats
                stats = EditorStats 3 12 2 5 0 0 12 0

                afterBody :: ClientState
                afterBody = applyEditorEvent (EvtBodyChanged "新しい本文" stats Nothing Nothing) base

                afterSearchOpen :: ClientState
                afterSearchOpen = applyEditorEvent (EvtOpenSearch True Nothing) afterBody

                afterSearchStat :: ClientState
                afterSearchStat = applyEditorEvent (EvtSearchStatus (EditorSearchStatus 4 2 False Nothing)) afterSearchOpen

                afterHist :: ClientState
                afterHist = applyEditorEvent (EvtHistoryState True False) afterSearchStat

                trashed :: ClientState
                trashed = base { selectedDocument = Just (withDocDeletedAt (Just sampleUtcTime) doc) }

                trashedAfterBody :: ClientState
                trashedAfterBody = applyEditorEvent (EvtBodyChanged "改ざん" stats Nothing Nothing) trashed
            afterBody.draft.body `shouldBe` DocumentBody "新しい本文"
            afterBody.editorStats `shouldBe` stats
            afterSearchOpen.searchPanel.isOpen `shouldBe` True
            afterSearchOpen.searchPanel.showReplace `shouldBe` True
            afterSearchStat.searchPanel.matchCount `shouldBe` 4
            afterSearchStat.searchPanel.activeMatch `shouldBe` 2
            afterHist.canUndo `shouldBe` True
            afterHist.canRedo `shouldBe` False
            trashedAfterBody.draft.body `shouldBe` doc.body
            fmap (.readOnly) (buildEditorSyncPayload jaMessages False trashed) `shouldBe` Just True

        it "updates available tags and folders while keeping existing values on error" $ do
            tagA <- expectRight (mkTag "メモ")
            folderA <- expectRight (mkFolderPath "work")
            let s0 :: ClientState
                s0 = initialClientState bundledExtensions

                s1 :: ClientState
                s1 = applyFoldersResult (Right (FolderListResponse [folderA]))
                    (applyTagsResult (Right (TagListResponse [tagA])) s0)

                s2 :: ClientState
                s2 = applyFoldersResult (Left (ClientNetworkError "offline"))
                    (applyTagsResult (Left (ClientNetworkError "offline")) s1)
            s1.availableTags `shouldBe` [tagA]
            s1.availableFolders `shouldBe` [folderA]
            s2.availableTags `shouldBe` [tagA]
            s2.availableFolders `shouldBe` [folderA]

        it "transitions connection status and document list across API results" $ do
            doc <- mkSampleDocument "doc-new" "新しいメモ"
            let s0 :: ClientState
                s0 = initialClientState bundledExtensions

                s1 :: ClientState
                s1 = applyHealthResult jaMessages (Right healthOk) s0

                listRes :: DocumentListResponse
                listRes = DocumentListResponse
                    { documents = []
                    , total     = 0
                    }

                s2 :: ClientState
                s2 = applyDocumentsResult jaMessages 0 (Right listRes) s1

                s3 :: ClientState
                s3 = applyDocumentCreated jaMessages (Right doc) s2

                sErr :: ClientState
                sErr = applyHealthResult jaMessages (Left (ClientNetworkError "timeout")) s3
            s1.connectionStatus `shouldBe` ConnOnline
            s2.totalDocuments `shouldBe` 0
            s3.totalDocuments `shouldBe` 1
            length s3.documentSummaries `shouldBe` 1
            s3.selectedDocument `shouldBe` Just doc
            case sErr.connectionStatus of
                ConnError msg -> msg `shouldSatisfy` Txt.isInfixOf jaMessages.errNetworkPrefix
                other         -> expectationFailure ("Expected ConnError, got: " <> show other)

        it "preserves health error banner across concurrent list completion and handles failure/dismiss transitions" $ do
            let base :: ClientState
                base = (initialClientState bundledExtensions)
                    { isLoadingDocuments = True
                    , isCreatingDocument = True
                    }

                afterHealthErr :: ClientState
                afterHealthErr = applyHealthResult jaMessages (Left (ClientNetworkError "down")) base

                -- Concurrent DocumentsLoaded (Right) arriving after HealthChecked (Left) must not clear lastError
                afterListOk :: ClientState
                afterListOk = applyDocumentsResult jaMessages 0 (Right (DocumentListResponse [] 0)) afterHealthErr

                afterDismiss :: ClientState
                afterDismiss = dismissError afterListOk

                afterListErr :: ClientState
                afterListErr = applyDocumentsResult jaMessages 0 (Left (ClientHttpError 503 "Unavailable")) afterDismiss

                afterCreateErr :: ClientState
                afterCreateErr = applyDocumentCreated jaMessages (Left (ClientApiError 409 (ApiError ErrConflict "conflict" Nothing))) afterListErr

            afterListOk.isLoadingDocuments `shouldBe` False
            afterListOk.lastError `shouldBe` afterHealthErr.lastError
            afterDismiss.lastError `shouldBe` Nothing
            afterListErr.isLoadingDocuments `shouldBe` False
            afterListErr.lastError `shouldSatisfy` (/= Nothing)
            afterCreateErr.isCreatingDocument `shouldBe` False
            afterCreateErr.lastError `shouldBe` Just jaMessages.errConflictMessage

    describe "TamaTsuzura.Client.App MVU updateClient orchestration" $ do
        it "guards unsaved changes, resets history on discard, and resets editor on tab switch" $ do
            docA <- mkSampleDocument "doc-mvu-a" "文書A"
            docB <- mkSampleDocument "doc-mvu-b" "文書B"
            authBase <- mkAuthenticatedState
            (env, reqRef, cmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [] 0)))))
            let dirtyState :: ClientState
                dirtyState = authBase
                    { selectedDocument = Just docA
                    , draft            = withDraftBody (DocumentBody "未保存編集") (draftFromDocument docA)
                    , draftBodyDirty   = True
                    , mobilePane       = PaneEditor
                    }
            -- Requesting another doc while dirty prompts confirmation without firing HTTP requests
            (sGuard, acts1) <- runUpdateStep env (RequestOpenDocument docB.id) dirtyState
            sGuard.pendingNavigation `shouldBe` Just (NavOpenDocument docB.id)
            acts1 `shouldBe` []
            readIORef reqRef >>= (`shouldBe` [])

            -- Canceling clears pending navigation and preserves draft
            (sCancel, _) <- runUpdateStep env CancelPendingNavigation sGuard
            sCancel.pendingNavigation `shouldBe` Nothing
            sCancel.draft.body `shouldBe` DocumentBody "未保存編集"

            -- Discarding on ReturnToList reverts draft and sends CmdSyncDocument with resetHistory=True
            (sRetGuard, _) <- runUpdateStep env ReturnToList sCancel
            sRetGuard.pendingNavigation `shouldBe` Just NavReturnToList
            (sDiscarded, _) <- runUpdateStep env ConfirmDiscardNavigation sRetGuard
            sDiscarded.mobilePane `shouldBe` PaneList
            sDiscarded.draft `shouldBe` draftFromDocument docA
            cmdsAfterDiscard <- readIORef cmdRef
            case reverse cmdsAfterDiscard of
                (CmdSyncDocument payload : _) -> payload.resetHistory `shouldBe` True
                other -> expectationFailure ("Expected CmdSyncDocument with resetHistory=True, got: " <> show other)

            -- Switching to Trash tab clears selectedDocument and emits CmdResetEditor
            writeIORef cmdRef []
            (sTrashTab, _) <- runUpdateStep env (RequestStatusFilter StatusTrashed) sDiscarded
            sTrashTab.selectedDocument `shouldBe` Nothing
            sTrashTab.filterState.status `shouldBe` StatusTrashed
            cmdsTrash <- readIORef cmdRef
            cmdsTrash `shouldSatisfy` elem CmdResetEditor

        it "validates before saving, blocks trash during in-flight save, and defers list reload on create from Trash" $ do
            doc <- mkSampleDocument "doc-mvu-save" "保存対象"
            authBase <- mkAuthenticatedState
            (env, reqRef, cmdRef) <- mkMockClientEnv $ \ req ->
                if req.method == MethodPost && req.url == "/api/documents"
                    then pure (Right (mkHttpResponse 201 (encodeStrict doc)))
                    else if req.method == MethodGet && Txt.isPrefixOf "/api/documents" req.url
                        then pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [toDocumentSummary doc] 1))))
                        else if req.url == "/api/tags"
                            then pure (Right (mkHttpResponse 200 (encodeStrict (TagListResponse []))))
                            else if req.url == "/api/folders"
                                then pure (Right (mkHttpResponse 200 (encodeStrict (FolderListResponse []))))
                                else pure (Right (mkHttpResponse 200 (encodeStrict doc)))

            -- Invalid title blocks PUT and records localized validation error
            let badDraftState :: ClientState
                badDraftState = authBase
                    { selectedDocument = Just doc
                    , draft            = withDraftTitle "bad\ntitle" (draftFromDocument doc)
                    }
            (sValErr, actsErr) <- runUpdateStep env SaveCurrentDocument badDraftState
            actsErr `shouldBe` []
            sValErr.savingDocument `shouldBe` Nothing
            sValErr.lastError `shouldSatisfy` maybe False (Txt.isInfixOf jaMessages.valTitleControlChar)
            readIORef reqRef >>= (`shouldBe` [])

            -- Valid save records savingDocument and blocks SoftDeleteDocument while in flight
            let goodDirty :: ClientState
                goodDirty = badDraftState { draft = withDraftBody (DocumentBody "更新内容") (draftFromDocument doc) }
            (sSaving, _) <- runUpdateStep env SaveCurrentDocument goodDirty
            sSaving.savingDocument `shouldSatisfy` (/= Nothing)
            writeIORef reqRef []
            (sBlockedTrash, _) <- runUpdateStep env (SoftDeleteDocument doc.id) sSaving
            sBlockedTrash.mutatingDocumentId `shouldBe` Nothing
            readIORef reqRef >>= (`shouldBe` [])

            -- Creating a document from Trash tab issues POST first and only fetches list after DocumentCreated
            let trashState :: ClientState
                trashState = authBase
                    { filterState = withFilterStatus StatusTrashed defaultFilterState
                    }
            writeIORef reqRef []
            (sCreating, createActs) <- runUpdateStep env RequestCreateDocument trashState
            sCreating.pendingListReloadAfterCreate `shouldBe` True
            -- Filter stays on StatusTrashed until POST succeeds so failure does not desync tab and list
            sCreating.filterState.status `shouldBe` StatusTrashed
            reqsBeforeCreated <- readIORef reqRef
            map (.method) reqsBeforeCreated `shouldBe` [MethodPost]

            writeIORef reqRef []
            writeIORef cmdRef []
            (sCreated, _) <- case createActs of
                (act : _) -> runUpdateStep env act sCreating
                []        -> expectationFailure "Expected DocumentCreated action" >> pure (sCreating, [])
            sCreated.pendingListReloadAfterCreate `shouldBe` False
            sCreated.filterState.status `shouldBe` StatusActive
            reqsAfterCreated <- readIORef reqRef
            any (\ r -> r.method == MethodGet && r.url == "/api/documents") reqsAfterCreated `shouldBe` True
            cmdsAfterCreated <- readIORef cmdRef
            cmdsAfterCreated `shouldSatisfy` elem CmdFocus

        it "dispatches search, format normalization, extension sync, and clears openingDocumentId on same-doc select" $ do
            doc <- mkSampleDocument "doc-mvu-ops" "操作テスト"
            otherId <- expectRight (mkDocumentId "doc-other")
            authBase <- mkAuthenticatedState
            (env, _reqRef, cmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            let base :: ClientState
                base = authBase
                    { selectedDocument  = Just doc
                    , openingDocumentId = Just otherId
                    , draft             = withDraftBody (DocumentBody "abc   \n") (draftFromDocument doc)
                    , editorViewMode    = ModePreview
                    }
            -- Selecting already-selected doc cancels stale openingDocumentId
            (sSame, _) <- runUpdateStep env (RequestOpenDocument doc.id) base
            sSame.openingDocumentId `shouldBe` Nothing
            sSame.mobilePane `shouldBe` PaneEditor

            -- Switching format to PlainText normalizes view mode back to ModeEdit and syncs editor
            writeIORef cmdRef []
            (sPlain, _) <- runUpdateStep env (UpdateDraftFormat FormatPlainText) sSame
            sPlain.editorViewMode `shouldBe` ModeEdit
            cmdsFmt <- readIORef cmdRef
            length cmdsFmt `shouldBe` 1

            -- Search panel open, query update, next match, close
            writeIORef cmdRef []
            (sSearch1, _) <- runUpdateStep env (ToggleSearchPanel False) sPlain
            (sSearch2, _) <- runUpdateStep env (UpdateSearchQuery "abc") sSearch1
            (sSearch3, _) <- runUpdateStep env FindNextMatch sSearch2
            (sSearch4, _) <- runUpdateStep env CloseSearchPanel sSearch3
            sSearch4.searchPanel.isOpen `shouldBe` False
            cmdsSearch <- readIORef cmdRef
            cmdsSearch `shouldSatisfy` elem CmdFindNext
            cmdsSearch `shouldSatisfy` elem CmdClearSearch

            -- Unknown extension emits error; known extension command transforms and syncs
            writeIORef cmdRef []
            (sExtUnknown, _) <- runUpdateStep env (RunExtensionCommand (ExtensionId "does-not-exist") (CommandId "trim")) sSearch4
            sExtUnknown.statusNotice `shouldBe` Nothing
            readIORef cmdRef >>= (`shouldBe` [])

            (sExtKnown, _) <- runUpdateStep env (RunExtensionCommand (ExtensionId "trim-trailing-spaces") (CommandId "trim")) sExtUnknown
            sExtKnown.draft.body `shouldBe` DocumentBody "abc\n"
            sExtKnown.statusNotice `shouldSatisfy` (/= Nothing)
            cmdsExt <- readIORef cmdRef
            length cmdsExt `shouldBe` 1

    describe "TamaTsuzura.Client.EditorBridge pure JSON protocol" $ do
        it "encodes sync, reset, search, and editing commands to valid JSON" $ do
            let syncCmd :: EditorCommand
                syncCmd = CmdSyncDocument EditorSyncPayload
                    { docId               = "doc-1"
                    , version             = 3
                    , body                = "こんにちは\n世界"
                    , format              = FormatMarkdown
                    , readOnly            = False
                    , placeholder         = "入力"
                    , resetHistory        = True
                    , selection           = Nothing
                    , initialCursorOffset = Nothing
                    , initialScrollTop    = Nothing
                    , autoFocus           = False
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
            decodeEditorEventJson "{\"type\":\"saveShortcut\"}" `shouldBe` Right EvtSaveShortcut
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
                `shouldBe` Right (EvtBodyChanged "abc" (EditorStats 1 3 1 4 0 0 3 0) Nothing Nothing)
            decodeEditorEventJson "{\"type\":\"openCommandPalette\"}" `shouldBe` Right EvtOpenCommandPalette
            decodeEditorEventJson "{\"type\":\"unknownEvent\"}" `shouldSatisfy` isLeftEither
            decodeEditorEventJson "{broken" `shouldSatisfy` isLeftEither

        it "computes line and LF-normalized character statistics purely" $ do
            computeTextStats "" `shouldBe` EditorStats 1 0 1 1 0 0 0 0
            computeTextStats "一行目\r\n二行目\n三行目" `shouldBe` EditorStats 3 11 1 1 0 0 11 0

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
                  , InlineLink _ [InlineText "link"]
                  , InlineText " with snake_case_name"
                  ] -> pure ()
                other -> expectationFailure ("Unexpected bracket/underscore AST: " <> show other)
            case parseMarkdown "- [x] done\n- [ ] todo" of
                [MdUnorderedList [ListItem (Just True) _ [], ListItem (Just False) _ []]] -> pure ()
                other -> expectationFailure ("Unexpected task list AST: " <> show other)
            case parseMarkdown "| L | C | R |\n| :--- | :---: | ---: |\n| 1 | 2 | 3 |" of
                [MdTable [AlignLeft, AlignCenter, AlignRight] _ _] -> pure ()
                other -> expectationFailure ("Unexpected table AST: " <> show other)
            renderedHtml `shouldSatisfy` Txt.isInfixOf "<h1 id=\"tt-md-h-見出し1\">見出し1</h1>"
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
                    [ ListItem Nothing [InlineText "aaaa"]
                        [ MdUnorderedList
                            [ ListItem Nothing [InlineText "bbbb"] []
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
                    [ ListItem Nothing [InlineText "level1"]
                        [ MdUnorderedList
                            [ ListItem Nothing [InlineText "level2a"]
                                [ MdUnorderedList
                                    [ ListItem Nothing [InlineText "level3"] []
                                    ]
                                ]
                            , ListItem Nothing [InlineText "level2b"] []
                            ]
                        ]
                    , ListItem Nothing [InlineText "level1b"]
                        [ MdUnorderedList
                            [ ListItem Nothing [InlineText "tabChild"] []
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
                    [ ListItem Nothing [InlineText "親項目"]
                        [ MdUnorderedList
                            [ ListItem (Just True) [InlineText "子タスク完了"]
                                [ MdUnorderedList
                                    [ ListItem (Just False) [InlineText "孫タスク未完"] []
                                    ]
                                ]
                            ]
                        , MdOrderedList 2
                            [ ListItem Nothing [InlineText "子番号付き"] []
                            ]
                        ]
                    , ListItem Nothing [InlineText "親項目2"] []
                    ]
                ]
            mixedAndTaskHtml `shouldSatisfy`
                Txt.isInfixOf "<li class=\"tt-md-task-item\"><input"
            mixedAndTaskHtml `shouldSatisfy`
                Txt.isInfixOf "子タスク完了<ul class=\"tt-md-list\"><li class=\"tt-md-task-item\">"
            mixedAndTaskHtml `shouldSatisfy`
                Txt.isInfixOf "<ol class=\"tt-md-list\" start=\"2\"><li>子番号付き</li></ol>"

            -- Nested list inside a blockquote is also preserved.
            parseMarkdown "> - q1\n>   - q2" `shouldBe`
                [ MdBlockQuote
                    [ MdUnorderedList
                        [ ListItem Nothing [InlineText "q1"]
                            [ MdUnorderedList
                                [ ListItem Nothing [InlineText "q2"] []
                                ]
                            ]
                        ]
                    ]
                ]

            -- 1-space drift stays at the same level; standalone 4-space indented line stays paragraph;
            -- thematic break terminates the list instead of becoming a list item.
            parseMarkdown "- a\n - b\n---\n    - not-list" `shouldBe`
                [ MdUnorderedList
                    [ ListItem Nothing [InlineText "a"] []
                    , ListItem Nothing [InlineText "b"] []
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
                [MdParagraph [InlineLink safeUrl [InlineText "Haskell"], InlineSoftBreak, InlineText "second"]] ->
                    toText safeUrl `shouldBe` "https://en.wikipedia.org/wiki/Haskell_(programming_language)"
                other ->
                    expectationFailure ("Expected balanced-paren link and CRLF soft break, got: " <> show other)

        it "fixes M11 Markdown syntax edge cases: titled links, ***bold+italic***, table code pipes, multi-backtick spans, and list continuations" $ do
            -- 1. Link / image with optional title and angle-bracket URL
            case parseInlines "[docs](https://example.com/a \"Title\") and ![pic](<https://example.com/b%20c.png> 'Alt')" of
                [ InlineLink linkUrl [InlineText "docs"]
                  , InlineText " and "
                  , InlineImage imgUrl "pic"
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
                    [ ListItem Nothing
                        [InlineText "1行目", InlineSoftBreak, InlineText "2行目の継続"]
                        [MdUnorderedList
                            [ ListItem Nothing
                                [InlineText "子項目1行目", InlineSoftBreak, InlineText "子項目2行目"]
                                []
                            ]
                        ]
                    , ListItem Nothing [InlineText "次の項目"] []
                    ]] -> pure ()
                other -> expectationFailure ("Unexpected list continuation AST: " <> show other)

        it "memoizes Markdown preview AST in ClientState and handles whole-word search, focus, and EvtCloseSearch" $ do
            doc <- mkSampleDocument "doc-m11-p2" "M11P2"
            authBase <- mkAuthenticatedState
            (env, _, cmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            let startState :: ClientState
                startState =
                    (applyDocumentCreated jaMessages (Right doc) authBase)
                        { editorViewMode = ModeEdit
                        , draft          = withDraftBody (DocumentBody "# メモ化\n\nテスト") (draftFromDocument doc)
                        }
            -- In ModeEdit, preview cache stays empty
            (s1, _) <- runActionQueue env [ToggleSearchPanel False] startState
            s1.cachedPreviewBlocks `shouldBe` []
            s1.searchPanel.isOpen `shouldBe` True
            cmds1 <- readIORef cmdRef
            cmds1 `shouldSatisfy` elem CmdFocusSearchInput

            -- Toggle wholeWord sends CmdApplySearch with wholeWord = True
            writeIORef cmdRef []
            (s2, _) <- runActionQueue env [UpdateSearchQuery "word", ToggleSearchWholeWord] s1
            s2.searchPanel.wholeWord `shouldBe` True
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
            (s3, _) <- runActionQueue env [EditorEventReceived EvtCloseSearch] s2
            s3.searchPanel.isOpen `shouldBe` False
            cmds3 <- readIORef cmdRef
            cmds3 `shouldSatisfy` elem CmdClearSearch

            -- Switching to ModePreview populates cachedPreviewSource & cachedPreviewBlocks
            (s4, _) <- runActionQueue env [SetEditorViewMode ModePreview] s3
            s4.cachedPreviewSource `shouldBe` "# メモ化\n\nテスト"
            s4.cachedPreviewBlocks `shouldBe` parseMarkdownLocated "# メモ化\n\nテスト"

            -- EvtCursorMoved preserves cache, EvtBodyChanged updates cache, EvtOpenSearch focuses input
            (s5, _) <- runActionQueue env [EditorEventReceived (EvtCursorMoved (EditorStats 3 10 3 4 0 0 10 0))] s4
            s5.cachedPreviewSource `shouldBe` "# メモ化\n\nテスト"
            (s6, _) <- runActionQueue env [EditorEventReceived (EvtBodyChanged "# 更新後" (EditorStats 1 5 1 6 0 0 5 0) Nothing Nothing)] s5
            s6.cachedPreviewSource `shouldBe` "# 更新後"
            s6.cachedPreviewBlocks `shouldBe` parseMarkdownLocated "# 更新後"

            writeIORef cmdRef []
            (s7, _) <- runActionQueue env [SetEditorViewMode ModeSplit, EditorEventReceived (EvtOpenSearch True Nothing)] s6
            s7.searchPanel.isOpen `shouldBe` True
            s7.searchPanel.showReplace `shouldBe` True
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
                    { theme    = ThemeDark
                    , fontSize = FontLarge
                    }
                compactCollapsed :: DisplaySettings
                compactCollapsed = defaultDisplaySettings
                    { theme             = ThemeDark
                    , fontSize          = FontLarge
                    , layoutDensity     = DensityCompact
                    , mdHelperCollapsed = True
                    }
            decodeDisplaySettingsJson (encodeDisplaySettingsJson darkLarge) `shouldBe` darkLarge
            decodeDisplaySettingsJson (encodeDisplaySettingsJson compactCollapsed) `shouldBe` compactCollapsed
            let standardDs :: DisplaySettings
                standardDs = defaultDisplaySettings { layoutDensity = DensityStandard }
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
            (initSt, _) <- runActionQueue env [Initialize] (initialClientState bundledExtensions)
            initSt.tzOffsetMinutes `shouldBe` 540
            initSt.displaySettings `shouldBe` darkLarge
            let resetSt :: ClientState
                resetSt = resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing initSt
            resetSt.tzOffsetMinutes `shouldBe` 540
            resetSt.displaySettings `shouldBe` darkLarge

            let startState :: ClientState
                startState = (applyDocumentCreated jaMessages (Right doc) authBase)
                    { tzOffsetMinutes = 540
                    }

            (s1, _) <- runActionQueue env
                [ ToggleDisplaySettings
                , SetThemeMode ThemeDark
                , SetEditorFontSize FontLarge
                , SetLayoutDensity DensityCompact
                , ToggleMdHelperBar
                , ApplyMarkdownSnippet "**" "**" False
                , EditorIndentMore
                , EditorIndentLess
                ]
                startState
            s1.displaySettingsOpen `shouldBe` True
            s1.displaySettings `shouldBe` compactCollapsed
            savedList <- readIORef savedDsRef
            savedList `shouldBe`
                [ defaultDisplaySettings { theme = ThemeDark }
                , darkLarge
                , darkLarge { layoutDensity = DensityCompact }
                , compactCollapsed
                ]
            cmds <- readIORef cmdRef
            cmds `shouldSatisfy` elem (CmdInsertMarkdownSnippet "**" "**" False)
            cmds `shouldSatisfy` elem CmdIndentMore
            cmds `shouldSatisfy` elem CmdIndentLess

            let htmlActive :: Text
                htmlActive = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () s1 (viewClient jaMessages s1)))
            htmlActive `shouldSatisfy` Txt.isInfixOf "tt-display-settings-bar"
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
            (s2, _) <- runActionQueue env [ToggleMdHelperBar, SetLayoutDensity DensityStandard] s1
            s2.displaySettings `shouldBe` darkLarge { layoutDensity = DensityStandard, mdHelperCollapsed = False }
            let htmlExpanded :: Text
                htmlExpanded = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () s2 (viewClient jaMessages s2)))
            htmlExpanded `shouldSatisfy` Txt.isInfixOf "tt-md-helper-bar"
            htmlExpanded `shouldSatisfy` Txt.isInfixOf "aria-label=\"Markdown 入力補助を折りたたむ\""

            -- Guards: trashed (readOnly), PlainText, ModePreview, and open History/Extensions panels block helper commands & hide bar
            let plainState :: ClientState
                plainState = s2 { draft = withDraftFormat FormatPlainText s2.draft }
                trashedDoc :: Document
                trashedDoc = Document
                    { id        = doc.id
                    , title     = doc.title
                    , body      = doc.body
                    , format    = doc.format
                    , folder    = doc.folder
                    , tags      = doc.tags
                    , revision  = doc.revision
                    , createdAt = doc.createdAt
                    , updatedAt = doc.updatedAt
                    , deletedAt = Just sampleUtcTime
                    }
                trashedState :: ClientState
                trashedState = s2 { selectedDocument = Just trashedDoc }
                previewState :: ClientState
                previewState = s2 { editorViewMode = ModePreview }
                historyOpenState :: ClientState
                historyOpenState = s2 { revisionHistory = s2.revisionHistory { isHistoryOpen = True } }
            mapM_
                ( \ blockedSt -> do
                    writeIORef cmdRef []
                    _ <- runActionQueue env [ApplyMarkdownSnippet "# " "" True, EditorIndentMore, EditorIndentLess] blockedSt
                    blockedCmds <- readIORef cmdRef
                    blockedCmds `shouldBe` []
                    let blockedHtml :: Text
                        blockedHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () blockedSt (viewClient jaMessages blockedSt)))
                    blockedHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-md-helper-bar")
                    blockedHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-md-helper-toggle-btn")
                )
                [plainState, trashedState, previewState, historyOpenState]

        it "supports M26 compact layout settings, adaptive labels, ARIA status roles, and Markdown helper collapse" $ do
            -- 1. Exhaustive LayoutDensity x mdHelperCollapsed JSON roundtrips and legacy fallback
            let allCombinations :: [DisplaySettings]
                allCombinations =
                    [ defaultDisplaySettings
                        { theme                 = tm
                        , fontSize              = fs
                        , layoutDensity         = ld
                        , mdHelperCollapsed     = collapsed
                        , extQuickBarMode       = extMode
                        , mobileToolbarPosition = tbPos
                        , showInvisibles        = showInv
                        }
                    | tm        <- [ThemeSystem, ThemeLight, ThemeDark]
                    , fs        <- [FontSmall, FontMedium, FontLarge]
                    , ld        <- [DensityAuto, DensityStandard, DensityCompact]
                    , collapsed <- [False, True]
                    , extMode   <- [ExtQuickBarAuto, ExtQuickBarExpanded, ExtQuickBarCollapsed]
                    , tbPos     <- [ToolbarTop, ToolbarBottomRight, ToolbarBottomLeft]
                    , showInv   <- [False, True]
                    ]
            mapM_
                (\ ds -> decodeDisplaySettingsJson (encodeDisplaySettingsJson ds) `shouldBe` ds)
                allCombinations
            decodeDisplaySettingsJson "{\"theme\":\"light\",\"fontSize\":\"small\"}"
                `shouldBe` defaultDisplaySettings
                    { theme    = ThemeLight
                    , fontSize = FontSmall
                    }

            -- 2. Rendered View checks: adaptive labels, aria-label, role="status", helper toggle, and trashed read-only toolbar
            doc <- mkSampleDocument "doc-m26-view" "コンパクト確認"
            authBase <- mkAuthenticatedState
            let activeSt :: ClientState
                activeSt = (applyDocumentCreated jaMessages (Right doc) authBase)
                    { displaySettingsOpen = True
                    , displaySettings     = defaultDisplaySettings
                        { layoutDensity     = DensityCompact
                        , mdHelperCollapsed = False
                        }
                    }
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
                trashedDoc = Document
                    { id        = doc.id
                    , title     = doc.title
                    , body      = doc.body
                    , format    = doc.format
                    , folder    = doc.folder
                    , tags      = doc.tags
                    , revision  = doc.revision
                    , createdAt = doc.createdAt
                    , updatedAt = doc.updatedAt
                    , deletedAt = Just sampleUtcTime
                    }
                trashedSt :: ClientState
                trashedSt = activeSt { selectedDocument = Just trashedDoc }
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
                    { theme             = ThemeDark
                    , fontSize          = FontSmall
                    , layoutDensity     = DensityCompact
                    , mdHelperCollapsed = True
                    , extQuickBarMode   = ExtQuickBarAuto
                    }
            decodeDisplaySettingsJson
                "{\"theme\":\"dark\",\"fontSize\":\"small\",\"layoutDensity\":\"compact\",\"mdHelperCollapsed\":true}"
                `shouldBe` expectedAuto
            decodeDisplaySettingsJson
                "{\"theme\":\"dark\",\"fontSize\":\"small\",\"layoutDensity\":\"compact\",\"mdHelperCollapsed\":true,\"extQuickBarMode\":\"unknown\"}"
                `shouldBe` expectedAuto
            decodeDisplaySettingsJson
                "{\"extQuickBarMode\":\"expanded\"}"
                `shouldBe` defaultDisplaySettings { extQuickBarMode = ExtQuickBarExpanded }
            decodeDisplaySettingsJson
                "{\"extQuickBarMode\":\"collapsed\"}"
                `shouldBe` defaultDisplaySettings { extQuickBarMode = ExtQuickBarCollapsed }

            -- 2. Pure effective narrow-compact & expansion predicates match M26/M27 3-tier breakpoints
            let baseSt :: ClientState
                baseSt = initialClientState bundledExtensions
                mkSt :: LayoutDensity -> Bool -> Bool -> ExtQuickBarMode -> ClientState
                mkSt density narrow compact extMode = baseSt
                    { isNarrowViewport  = narrow
                    , isCompactViewport = compact
                    , displaySettings   = defaultDisplaySettings
                        { layoutDensity   = density
                        , extQuickBarMode = extMode
                        }
                    }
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
            (stInit, _) <- runActionQueue env [Initialize] baseSt
            stInit.isNarrowViewport `shouldBe` True
            stInit.isCompactViewport `shouldBe` True
            isExtQuickBarExpanded stInit `shouldBe` False

            -- Growing from <=600px to 700px (compact=False, narrow stays True) -> Auto expands
            (st700, _) <- runActionQueue env [ViewportCompactChanged False] stInit
            st700.isCompactViewport `shouldBe` False
            st700.isNarrowViewport `shouldBe` True
            isExtQuickBarExpanded st700 `shouldBe` True

            -- Shrinking directly with Compact True alone enforces isNarrowViewport = True
            (stCompactOnly, _) <- runActionQueue env [ViewportNarrowChanged False, ViewportCompactChanged True] st700
            stCompactOnly.isCompactViewport `shouldBe` True
            stCompactOnly.isNarrowViewport `shouldBe` True

            -- Growing to wide desktop (Narrow False) clears isCompactViewport as well
            (stWide, _) <- runActionQueue env [ViewportNarrowChanged False] stCompactOnly
            stWide.isNarrowViewport `shouldBe` False
            stWide.isCompactViewport `shouldBe` False

            -- 4. ToggleExtQuickBar flips effective state and persists immediately
            -- On compact viewport (Auto -> collapsed), first toggle expands; second collapses
            (stToggled1, _) <- runActionQueue env [ToggleExtQuickBar] stInit
            stToggled1.displaySettings.extQuickBarMode `shouldBe` ExtQuickBarExpanded
            isExtQuickBarExpanded stToggled1 `shouldBe` True
            (stToggled2, _) <- runActionQueue env [ToggleExtQuickBar] stToggled1
            stToggled2.displaySettings.extQuickBarMode `shouldBe` ExtQuickBarCollapsed
            isExtQuickBarExpanded stToggled2 `shouldBe` False
            -- On wide desktop (Auto -> expanded), first toggle collapses
            (stWideCollapsed, _) <- runActionQueue env [ToggleExtQuickBar] stWide
            stWideCollapsed.displaySettings.extQuickBarMode `shouldBe` ExtQuickBarCollapsed
            isExtQuickBarExpanded stWideCollapsed `shouldBe` False
            savedDs <- readIORef savedDsRef
            map (.extQuickBarMode) savedDs `shouldBe` [ExtQuickBarExpanded, ExtQuickBarCollapsed, ExtQuickBarCollapsed]

            -- 5. Switching to Standard while ExtQuickBarAuto expands automatically without mutating extQuickBarMode;
            --    resetWorkspaceForUnauthenticated preserves extQuickBarMode and isCompactViewport;
            --    ViewportCompactChanged True alone also falls back ModeSplit -> ModeEdit.
            (stStandardFromAuto, _) <- runActionQueue env [SetLayoutDensity DensityStandard] stInit
            stStandardFromAuto.displaySettings.extQuickBarMode `shouldBe` ExtQuickBarAuto
            isExtQuickBarExpanded stStandardFromAuto `shouldBe` True
            let stReset :: ClientState
                stReset = resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing stToggled2
            stReset.displaySettings.extQuickBarMode `shouldBe` ExtQuickBarCollapsed
            stReset.isCompactViewport `shouldBe` True
            let stSplitWide :: ClientState
                stSplitWide = stWide { editorViewMode = ModeSplit }
            (stSplitToCompact, _) <- runActionQueue env [ViewportCompactChanged True] stSplitWide
            stSplitToCompact.isCompactViewport `shouldBe` True
            stSplitToCompact.isNarrowViewport `shouldBe` True
            stSplitToCompact.editorViewMode `shouldBe` ModeEdit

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
                compactAutoSt = baseActive
                    { isNarrowViewport  = True
                    , isCompactViewport = True
                    , displaySettings   = defaultDisplaySettings
                        { layoutDensity   = DensityAuto
                        , extQuickBarMode = ExtQuickBarAuto
                        }
                    }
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
            compactAutoFooter `shouldSatisfy` Txt.isInfixOf "title=\"カーソル 1:1\""
            compactAutoFooter `shouldSatisfy` (not . Txt.isInfixOf "aria-label=\"カーソル 1:1\"")
            compactAutoFooter `shouldSatisfy` (not . Txt.isInfixOf "tt-ext-bar-actions")
            compactAutoFooter `shouldSatisfy` (not . Txt.isInfixOf "tt-ext-cmd-btn")

            -- 2. Expanded state on compact viewport renders enabled quick command buttons & collapse aria-label
            let compactExpandedSt :: ClientState
                compactExpandedSt = compactAutoSt
                    { displaySettings = compactAutoSt.displaySettings
                        { extQuickBarMode = ExtQuickBarExpanded
                        }
                    }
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
                standardNarrowFooter = extractStatusBar $ renderHtml compactAutoSt
                    { displaySettings = compactAutoSt.displaySettings { layoutDensity = DensityStandard }
                    }
                wideDesktopFooter :: Text
                wideDesktopFooter = extractStatusBar $ renderHtml baseActive
                    { isNarrowViewport  = False
                    , isCompactViewport = False
                    }
            standardNarrowFooter `shouldSatisfy` Txt.isInfixOf "tt-statusbar tt-statusbar-ext-expanded"
            standardNarrowFooter `shouldSatisfy` Txt.isInfixOf "tt-ext-cmd-btn"
            wideDesktopFooter `shouldSatisfy` Txt.isInfixOf "tt-statusbar tt-statusbar-ext-expanded"
            wideDesktopFooter `shouldSatisfy` Txt.isInfixOf "tt-ext-cmd-btn"

            -- 4. Zero visible commands (no enabled extensions OR PlainText with only markdownOnly extension) hides bar & toggle
            let noExtFooter :: Text
                noExtFooter = extractStatusBar (renderHtml baseActive { enabledExtensions = Set.empty })
                plainMdOnlyFooter :: Text
                plainMdOnlyFooter = extractStatusBar $ renderHtml baseActive
                    { enabledExtensions = Set.singleton (ExtensionId "markdown-formatter")
                    , draft             = withDraftFormat FormatPlainText baseActive.draft
                    }
            noExtFooter `shouldSatisfy` Txt.isInfixOf "tt-statusbar tt-statusbar-no-ext"
            noExtFooter `shouldSatisfy` (not . Txt.isInfixOf "tt-ext-bar-toggle")
            noExtFooter `shouldSatisfy` (not . Txt.isInfixOf "tt-ext-bar-actions")
            plainMdOnlyFooter `shouldSatisfy` Txt.isInfixOf "tt-statusbar tt-statusbar-no-ext"
            plainMdOnlyFooter `shouldSatisfy` (not . Txt.isInfixOf "tt-ext-bar-toggle")
            plainMdOnlyFooter `shouldSatisfy` (not . Txt.isInfixOf "tt-ext-bar-actions")

            -- 5. Trashed (read-only) document keeps toggle interactive while disabling command buttons
            let trashedDoc :: Document
                trashedDoc = Document
                    { id        = doc.id
                    , title     = doc.title
                    , body      = doc.body
                    , format    = doc.format
                    , folder    = doc.folder
                    , tags      = doc.tags
                    , revision  = doc.revision
                    , createdAt = doc.createdAt
                    , updatedAt = doc.updatedAt
                    , deletedAt = Just sampleUtcTime
                    }
                trashedExpandedFooter :: Text
                trashedExpandedFooter = extractStatusBar (renderHtml compactExpandedSt { selectedDocument = Just trashedDoc })
                (trashedToggleSlice, trashedActionsSlice) = Txt.breakOn "tt-ext-bar-actions" trashedExpandedFooter
            trashedToggleSlice `shouldSatisfy` Txt.isInfixOf "tt-ext-bar-toggle"
            trashedToggleSlice `shouldSatisfy` (not . Txt.isInfixOf "disabled")
            trashedActionsSlice `shouldSatisfy` Txt.isInfixOf "tt-ext-cmd-btn"
            trashedActionsSlice `shouldSatisfy` Txt.isInfixOf "disabled"

        it "supports M28 Phase 1: MobileToolbarPosition codecs, active predicate, persistence, and display settings UI" $ do
            -- 1. Legacy JSON without mobileToolbarPosition and invalid value fall back safely to ToolbarTop
            let legacyBase :: DisplaySettings
                legacyBase = defaultDisplaySettings
                    { theme                 = ThemeDark
                    , fontSize              = FontLarge
                    , layoutDensity         = DensityCompact
                    , mdHelperCollapsed     = True
                    , extQuickBarMode       = ExtQuickBarExpanded
                    , mobileToolbarPosition = ToolbarTop
                    }
            decodeDisplaySettingsJson
                "{\"theme\":\"dark\",\"fontSize\":\"large\",\"layoutDensity\":\"compact\",\"mdHelperCollapsed\":true,\"extQuickBarMode\":\"expanded\"}"
                `shouldBe` legacyBase
            decodeDisplaySettingsJson
                "{\"theme\":\"dark\",\"fontSize\":\"large\",\"layoutDensity\":\"compact\",\"mdHelperCollapsed\":true,\"extQuickBarMode\":\"expanded\",\"mobileToolbarPosition\":\"unknown\"}"
                `shouldBe` legacyBase
            decodeDisplaySettingsJson "{\"mobileToolbarPosition\":\"top\"}"
                `shouldBe` defaultDisplaySettings { mobileToolbarPosition = ToolbarTop }
            decodeDisplaySettingsJson "{\"mobileToolbarPosition\":\"bottom-right\"}"
                `shouldBe` defaultDisplaySettings { mobileToolbarPosition = ToolbarBottomRight }
            decodeDisplaySettingsJson "{\"mobileToolbarPosition\":\"bottom-left\"}"
                `shouldBe` defaultDisplaySettings { mobileToolbarPosition = ToolbarBottomLeft }
            encodeDisplaySettingsJson (defaultDisplaySettings { mobileToolbarPosition = ToolbarBottomRight })
                `shouldSatisfy` Txt.isInfixOf "\"mobileToolbarPosition\":\"bottom-right\""
            encodeDisplaySettingsJson (defaultDisplaySettings { mobileToolbarPosition = ToolbarBottomLeft })
                `shouldSatisfy` Txt.isInfixOf "\"mobileToolbarPosition\":\"bottom-left\""

            -- 2. Pure predicate isMobileBottomToolbarActive is True only on narrow/compact viewports when non-Top
            let baseSt :: ClientState
                baseSt = initialClientState bundledExtensions
                mkPosSt :: Bool -> Bool -> MobileToolbarPosition -> ClientState
                mkPosSt narrow compact pos = baseSt
                    { isNarrowViewport  = narrow
                    , isCompactViewport = compact
                    , displaySettings   = defaultDisplaySettings { mobileToolbarPosition = pos }
                    }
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
                st0 = authBase { isNarrowViewport = True, displaySettingsOpen = True }
            (stRight, _) <- runUpdateStep env (SetMobileToolbarPosition ToolbarBottomRight) st0
            stRight.displaySettings.mobileToolbarPosition `shouldBe` ToolbarBottomRight
            (stLeft, _) <- runUpdateStep env (SetMobileToolbarPosition ToolbarBottomLeft) stRight
            stLeft.displaySettings.mobileToolbarPosition `shouldBe` ToolbarBottomLeft
            (stTop, _) <- runUpdateStep env (SetMobileToolbarPosition ToolbarTop) stLeft
            stTop.displaySettings.mobileToolbarPosition `shouldBe` ToolbarTop
            savedDs <- readIORef savedDsRef
            map (.mobileToolbarPosition) savedDs `shouldBe` [ToolbarBottomRight, ToolbarBottomLeft, ToolbarTop]
            let stReset :: ClientState
                stReset = resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing stLeft
            stReset.displaySettings.mobileToolbarPosition `shouldBe` ToolbarBottomLeft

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
                narrowBase = (applyDocumentCreated jaMessages (Right doc) authBase)
                    { isNarrowViewport  = True
                    , isCompactViewport = True
                    , mobilePane        = PaneEditor
                    }

                bottomRightSt :: ClientState
                bottomRightSt = narrowBase
                    { displaySettings = defaultDisplaySettings
                        { mobileToolbarPosition = ToolbarBottomRight
                        , mdHelperCollapsed     = False
                        }
                    }

                bottomRightHtml :: Text
                bottomRightHtml = renderHtml bottomRightSt
                (beforeDock, dockHtml) = Txt.breakOn "tt-editor-bottom-dock" bottomRightHtml

            -- 1. Narrow bottom-right splits .tt-editor-scroll and .tt-editor-bottom-dock inside .tt-editor-shell
            bottomRightHtml `shouldSatisfy` Txt.isInfixOf "tt-editor-shell tt-editor-shell-bottom tt-editor-shell-bottom-right tt-editor-shell-accessory-ready"
            beforeDock `shouldSatisfy` Txt.isInfixOf "tt-editor-scroll"
            beforeDock `shouldSatisfy` (not . Txt.isInfixOf "tt-md-helper-bar")
            dockHtml `shouldSatisfy` Txt.isInfixOf "tt-editor-bottom-dock tt-editor-bottom-dock-has-md-helper"
            dockHtml `shouldSatisfy` Txt.isInfixOf "tt-md-helper-bar"
            let (_, navAndThumb) = Txt.breakOn "tt-toolbar-group tt-toolbar-group-nav" dockHtml
                (navSlice, thumbSlice) = Txt.breakOn "tt-toolbar-group tt-toolbar-group-thumb" navAndThumb
            navSlice `shouldSatisfy` Txt.isInfixOf "tt-toolbar-group tt-toolbar-group-nav"
            navSlice `shouldSatisfy` Txt.isInfixOf "aria-label=\"一覧へ\""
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
                bottomLeftHtml = renderHtml bottomRightSt
                    { displaySettings = bottomRightSt.displaySettings { mobileToolbarPosition = ToolbarBottomLeft }
                    }
            bottomLeftHtml `shouldSatisfy` Txt.isInfixOf "tt-editor-shell tt-editor-shell-bottom tt-editor-shell-bottom-left tt-editor-shell-accessory-ready"

            -- 3. Collapsed MD helper marks dock as md-collapsed and keeps toggle button inside thumb group for 1-tap re-expansion
            let collapsedHtml :: Text
                collapsedHtml = renderHtml bottomRightSt
                    { displaySettings = bottomRightSt.displaySettings { mdHelperCollapsed = True }
                    }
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
                plainHtml = renderHtml bottomRightSt
                    { draft = withDraftFormat FormatPlainText bottomRightSt.draft
                    }
            plainHtml `shouldSatisfy` Txt.isInfixOf "tt-editor-shell-accessory-ready"
            plainHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-editor-bottom-dock-has-md-helper")
            plainHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-editor-bottom-dock-md-collapsed")
            plainHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-md-helper-bar")

            -- 5. Non-editable / non-body contexts suppress tt-editor-shell-accessory-ready while keeping bottom dock intact
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleUtcTime) doc
                trashedBottomHtml :: Text
                trashedBottomHtml = renderHtml bottomRightSt { selectedDocument = Just trashedDoc }
                previewBottomHtml :: Text
                previewBottomHtml = renderHtml bottomRightSt { editorViewMode = ModePreview }
                historyBottomHtml :: Text
                historyBottomHtml = renderHtml bottomRightSt
                    { revisionHistory = emptyRevisionHistoryState { isHistoryOpen = True }
                    }
                extBottomHtml :: Text
                extBottomHtml = renderHtml bottomRightSt { extensionsPanelOpen = True }
            mapM_
                (\ html -> do
                    html `shouldSatisfy` Txt.isInfixOf "tt-editor-shell-bottom"
                    html `shouldSatisfy` (not . Txt.isInfixOf "tt-editor-shell-accessory-ready")
                )
                [trashedBottomHtml, previewBottomHtml, historyBottomHtml, extBottomHtml]
            let (_, trashedThumb) = Txt.breakOn "tt-toolbar-group-thumb" trashedBottomHtml
            trashedBottomHtml `shouldSatisfy` Txt.isInfixOf "tt-editor-toolbar-readonly"
            trashedThumb `shouldSatisfy` Txt.isInfixOf "aria-label=\"復元\""
            trashedThumb `shouldSatisfy` Txt.isInfixOf "aria-label=\"完全削除\""

            -- 6. Default ToolbarTop and wide desktop (>= 900px) with ToolbarBottomRight preserve legacy top structure
            let topNarrowHtml :: Text
                topNarrowHtml = renderHtml narrowBase
                wideDesktopHtml :: Text
                wideDesktopHtml = renderHtml bottomRightSt
                    { isNarrowViewport  = False
                    , isCompactViewport = False
                    }
            mapM_
                (\ html -> do
                    html `shouldSatisfy` Txt.isInfixOf "tt-toolbar-group-primary"
                    html `shouldSatisfy` Txt.isInfixOf "tt-toolbar-group-secondary"
                    html `shouldSatisfy` (not . Txt.isInfixOf "tt-editor-shell-bottom")
                    html `shouldSatisfy` (not . Txt.isInfixOf "tt-editor-scroll")
                    html `shouldSatisfy` (not . Txt.isInfixOf "tt-editor-bottom-dock")
                    html `shouldSatisfy` (not . Txt.isInfixOf "tt-toolbar-group-nav")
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
                samplePrefs = UserExtensionPrefs
                    { enabledIds      = Set.singleton extId1
                    , commandParams   = Map.singleton (extId1, CommandId "insert-toc") (Map.singleton "max_depth" "2")
                    , customShortcuts = Map.empty
                    , keyboardMacros  = defaultMacroStore
                    , writingGoals    = Map.empty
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
                `shouldBe` Right (Just (UserExtensionPrefs (Set.singleton extId1) Map.empty Map.empty defaultMacroStore Map.empty))

            -- 2. Per-user extension prefs persistence & cross-user guard
            authBase <- mkAuthenticatedState
            savedExtPrefsRef <- newIORef ([] :: [(UserId, UserExtensionPrefs)])
            let trashedDoc1 :: Document
                trashedDoc1 = Document
                    { id        = doc1.id
                    , title     = doc1.title
                    , body      = doc1.body
                    , format    = doc1.format
                    , folder    = doc1.folder
                    , tags      = doc1.tags
                    , revision  = doc1.revision
                    , createdAt = doc1.createdAt
                    , updatedAt = doc1.updatedAt
                    , deletedAt = Just sampleUtcTime
                    }
            (baseEnv, reqRef, _, _, _, exportedRef) <- mkFullMockClientEnv
                (\ req ->
                    case (req.method, req.url) of
                        (MethodGet, u) | Txt.isInfixOf "status=trashed" u ->
                            pure $ Right $ mkHttpResponse 200 $ LazyBS.toStrict $ Aeson.encode DocumentListResponse
                                { documents = [toDocumentSummary trashedDoc1]
                                , total     = 1
                                }
                        (MethodGet, u) | u == "/api/documents" || Txt.isPrefixOf "/api/documents?" u ->
                            pure $ Right $ mkHttpResponse 200 $ LazyBS.toStrict $ Aeson.encode DocumentListResponse
                                { documents = [toDocumentSummary doc1, toDocumentSummary doc2]
                                , total     = 2
                                }
                        (MethodGet, u) | Txt.isInfixOf "/api/documents/doc-bulk-1" u ->
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode doc1))))
                        (MethodGet, u) | Txt.isInfixOf "/api/documents/doc-bulk-2" u ->
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode doc2))))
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
            (sExt1, _) <- runActionQueue env [ToggleExtensionEnabled extDisabledDefault] authBase
            Set.member extDisabledDefault sExt1.enabledExtensions `shouldBe` True
            savedExt <- readIORef savedExtPrefsRef
            savedExt `shouldBe` [(uidAlice, UserExtensionPrefs sExt1.enabledExtensions Map.empty Map.empty defaultMacroStore Map.empty)]

            -- UpdateExtensionParam persists extensionParams per user
            let tocKey :: (ExtensionId, CommandId)
                tocKey = (extId1, CommandId "insert-toc")
            (sExtParam, _) <- runActionQueue env [UpdateExtensionParam extId1 (CommandId "insert-toc") "max_depth" "2"] sExt1
            Map.lookup tocKey sExtParam.extensionParams `shouldBe` Just (Map.singleton "max_depth" "2")
            savedAfterParam <- readIORef savedExtPrefsRef
            length savedAfterParam `shouldBe` 2
            case reverse savedAfterParam of
                ((u, prefs) : _) -> do
                    u `shouldBe` uidAlice
                    prefs.commandParams `shouldBe` Map.singleton tocKey (Map.singleton "max_depth" "2")
                [] -> expectationFailure "Expected persisted extensionParams"

            (sExtWrongUser, _) <- runActionQueue env [UserExtensionPrefsLoaded 1 sExt1.userPrefsMutationSeq uidBob (Right (Just (UserExtensionPrefs (Set.singleton extId1) Map.empty Map.empty defaultMacroStore Map.empty)))] sExt1
            sExtWrongUser.enabledExtensions `shouldBe` sExt1.enabledExtensions

            let unknownCmdKey :: (ExtensionId, CommandId)
                unknownCmdKey = (extUnknown, CommandId "nope")
                loadedPrefsWithUnknown :: UserExtensionPrefs
                loadedPrefsWithUnknown = UserExtensionPrefs
                    { enabledIds      = Set.fromList [extDisabledDefault, extUnknown]
                    , commandParams   = Map.fromList
                        [ (tocKey, Map.singleton "max_depth" "4")
                        , (unknownCmdKey, Map.singleton "k" "v")
                        ]
                    , customShortcuts = Map.empty
                    , keyboardMacros  = defaultMacroStore
                    , writingGoals    = Map.empty
                    }
            (sExtLoaded, _) <- runActionQueue env
                [ UserExtensionPrefsLoaded 1 authBase.userPrefsMutationSeq uidAlice (Right (Just loadedPrefsWithUnknown)) ]
                authBase
            sExtLoaded.enabledExtensions `shouldBe` Set.singleton extDisabledDefault
            sExtLoaded.extensionParams `shouldBe` Map.singleton tocKey (Map.singleton "max_depth" "4")

            -- 3. Bulk export online & in AuthOfflineCached mode (including 0-doc export)
            (sBulkExp, _) <- runActionQueue env [RequestBulkExport] authBase
            sBulkExp.isBulkExporting `shouldBe` False
            statusNoticeMessage sBulkExp `shouldBe` Just "全 2 件の文書をバックアップへエクスポートしました。"
            exportedSpecs <- readIORef exportedRef
            length exportedSpecs `shouldBe` 1

            sampleSession <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            let offlineCachedBase :: ClientState
                offlineCachedBase = resetWorkspaceForOfflineCached sampleSession.user Nothing authBase
                offlineCachedWithDoc :: ClientState
                offlineCachedWithDoc = offlineCachedBase
                    { cachedDocuments = Map.singleton doc1.id (CachedDocument uidAlice doc1 sampleUtcTime)
                    }
            (sBulkOfflineEmpty, _) <- runActionQueue env [RequestBulkExport] offlineCachedBase
            sBulkOfflineEmpty.isBulkExporting `shouldBe` False
            statusNoticeMessage sBulkOfflineEmpty `shouldBe` Just jaMessages.noticeBulkExportEmpty
            (sBulkOffline, _) <- runActionQueue env [RequestBulkExport] offlineCachedWithDoc
            sBulkOffline.isBulkExporting `shouldBe` False
            statusNoticeMessage sBulkOffline `shouldBe` Just "全 1 件の文書をバックアップへエクスポートしました。"

            -- 4. Multi-file import (all-success, partial failure, and all-error)
            (sMultiImp, _) <- runActionQueue env
                [ ImportFilePicked (FilePickSelectedMany [ImportedFile "a.md" "# A", ImportedFile "b.txt" "B"] []) ]
                authBase
            sMultiImp.isImportingDocument `shouldBe` False
            statusNoticeMessage sMultiImp `shouldBe` Just "2 件のファイルをインポートしました。"

            (sMultiPartial, _) <- runActionQueue env
                [ ImportFilePicked (FilePickSelectedMany [ImportedFile "a.md" "# A"] [ImportInvalidUtf8 "bad"]) ]
                authBase
            sMultiPartial.isImportingDocument `shouldBe` False
            statusNoticeMessage sMultiPartial `shouldSatisfy` maybe False (Txt.isInfixOf "1 件失敗")

            (sMultiAllFail, _) <- runActionQueue env
                [ ImportFilePicked (FilePickSelectedMany [] [ImportInvalidUtf8 "bad"]) ]
                authBase
            sMultiAllFail.isImportingDocument `shouldBe` False
            sMultiAllFail.lastError `shouldSatisfy` isJust

            -- 5. Trash bulk restore & empty trash with selectedDocument = Just trashedDoc1 (verifies CmdResetEditor & store cleanup)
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
                trashedListState = authBase
                    { filterState       = FilterState
                        { status            = StatusTrashed
                        , searchInput       = defaultFilterState.searchInput
                        , selectedTag       = defaultFilterState.selectedTag
                        , selectedFolder    = defaultFilterState.selectedFolder
                        , includeSubfolders = defaultFilterState.includeSubfolders
                        , sortOrder         = defaultFilterState.sortOrder
                        }
                    , selectedDocument  = Just trashedDoc1
                    , draft             = draftFromDocument trashedDoc1
                    , documentSummaries = [toDocumentSummary trashedDoc1]
                    , totalDocuments    = 1
                    }
            (sRestoredAll, _) <- runActionQueue envWithDelTracking [RequestRestoreAllTrash] trashedListState
            sRestoredAll.isBulkTrashMutating `shouldBe` False
            sRestoredAll.selectedDocument `shouldBe` Nothing
            statusNoticeMessage sRestoredAll `shouldBe` Just "1 件の文書をゴミ箱から復元しました。"

            (sConfirmEmpty, _) <- runActionQueue envWithDelTracking [RequestEmptyTrash] trashedListState
            sConfirmEmpty.confirmEmptyTrash `shouldBe` True
            let emptyModalHtml :: Text
                emptyModalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sConfirmEmpty (viewClient jaMessages sConfirmEmpty)))
            emptyModalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmEmptyTrashTitle
            emptyModalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionRestoreAllTrash

            writeIORef reqRef []
            (sEmptied, _) <- runActionQueue envWithDelTracking [ConfirmEmptyTrash] sConfirmEmpty
            sEmptied.confirmEmptyTrash `shouldBe` False
            sEmptied.isBulkTrashMutating `shouldBe` False
            sEmptied.selectedDocument `shouldBe` Nothing
            statusNoticeMessage sEmptied `shouldBe` Just "1 件の文書を完全に削除しました。"
            readIORef deletedPendingRef `shouldReturn` [trashedDoc1.id]
            readIORef deletedConflictRef `shouldReturn` [trashedDoc1.id]

            -- 6. Folder & Tag inline suggestion chips in View (M35 replaced <datalist>)
            sampleFolder <- expectRight (mkFolderPath "work/notes")
            sampleTag <- expectRight (mkTag "メモ")
            let metaState :: ClientState
                metaState = (applyDocumentCreated jaMessages (Right doc1) authBase)
                    { metadataPanelOpen = True
                    , availableFolders  = [sampleFolder]
                    , availableTags     = [sampleTag]
                    }
                metaHtml :: Text
                metaHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () metaState (viewClient jaMessages metaState)))
            metaHtml `shouldSatisfy` Txt.isInfixOf "tt-folder-suggestions"
            metaHtml `shouldSatisfy` Txt.isInfixOf "tt-tag-suggestions"
            metaHtml `shouldSatisfy` (not . Txt.isInfixOf "<datalist")
            metaHtml `shouldSatisfy` Txt.isInfixOf "work/notes"
            metaHtml `shouldSatisfy` Txt.isInfixOf "#メモ"
            metaHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionBulkExport
            formatApiClientError jaMessages (ClientApiError 404 (ApiError ErrNotFound "missing" Nothing))
                `shouldBe` jaMessages.errNotFoundMessage
            formatValidationError jaMessages TitleContainsControlChar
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
                onlineState =
                    (applyDocumentCreated jaMessages (Right doc)
                        (applyHealthResult jaMessages (Right healthOk) authBase))
                        { editorViewMode         = ModeSplit
                        , metadataPanelOpen      = True
                        , searchPanel            = SearchPanelState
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
                        , pendingNavigation      = Just NavReturnToList
                        , confirmPermanentDelete = Just doc.id
                        }

                onlineHtml :: Text
                onlineHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () onlineState (viewClient jaMessages onlineState)))

                errState :: ClientState
                errState = applyHealthResult jaMessages (Left (ClientNetworkError "offline")) onlineState

                errHtml :: Text
                errHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () errState (viewClient jaMessages errState)))

            onlineHtml `shouldSatisfy` Txt.isInfixOf jaMessages.appTitle
            onlineHtml `shouldSatisfy` Txt.isInfixOf jaMessages.statusOnline
            onlineHtml `shouldSatisfy` Txt.isInfixOf "設計メモ"
            onlineHtml `shouldSatisfy` Txt.isInfixOf "<tt-codemirror-editor"
            onlineHtml `shouldSatisfy` Txt.isInfixOf "<h1 id=\"tt-md-h-見出し\" data-source-line=\"1\" data-source-line-end=\"1\">見出し</h1>"
            onlineHtml `shouldSatisfy` Txt.isInfixOf jaMessages.searchReplaceAllLabel
            onlineHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmUnsavedTitle
            onlineHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmPermanentDelTitle
            errHtml `shouldSatisfy` Txt.isInfixOf jaMessages.statusError
            errHtml `shouldSatisfy` Txt.isInfixOf jaMessages.errNetworkPrefix

            -- Ensure selected <option> stays rendered even when selected folder/tag is absent from available lists
            missingFolder <- expectRight (mkFolderPath "archived/dir")
            missingTag <- expectRight (mkTag "保留")
            let plainFilteredState :: ClientState
                plainFilteredState = onlineState
                    { filterState      = defaultFilterState
                        { selectedFolder = Just missingFolder
                        , selectedTag    = Just missingTag
                        }
                    , availableFolders = []
                    , availableTags    = []
                    , draft            = withDraftFormat FormatPlainText onlineState.draft
                    }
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
                restoredState = authBase
                    { documentSummaries  = [toDocumentSummary doc]
                    , totalDocuments     = 1
                    , selectedDocument   = Just doc
                    , draft              = editorDraftFromStored sd
                    , storedDrafts       = Map.singleton doc.id sd
                    , draftSyncState     = DraftSyncSaved sampleLaterUtcTime
                    , restoredDraftDocId = Just doc.id
                    , orphanedDrafts     = Map.singleton orphanSd.docId orphanSd
                    }

                restoredHtml :: Text
                restoredHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () restoredState (viewClient jaMessages restoredState)))

                staleState :: ClientState
                staleState = restoredState
                    { restoredDraftDocId = Nothing
                    , staleDraftPrompt   = Just sd
                    }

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

    describe "TamaTsuzura.Client.DraftStorage pure serialization and selection" $ do
        it "round-trips StoredDraft through JSON list payloads and selects latest draft deterministically" $ do
            doc1 <- mkSampleDocument "doc-d1" "一番目"
            doc2 <- mkSampleDocument "doc-d2" "二番目"
            uid  <- mkSampleUserId "user-alice"
            let sd1 :: StoredDraft
                sd1 = toStoredDraft uid doc1 (withDraftBody (DocumentBody "draft1") (draftFromDocument doc1)) sampleUtcTime

                sd2 :: StoredDraft
                sd2 = toStoredDraft uid doc2 (withDraftBody (DocumentBody "draft2") (draftFromDocument doc2)) sampleLaterUtcTime

                listJson :: Text
                listJson = "{\"ok\":true,\"drafts\":[" <> encodeStoredDraftJson sd1 <> "," <> encodeStoredDraftJson sd2 <> "]}"

                legacyJson :: Text
                legacyJson = "{\"ok\":true,\"drafts\":[{\"docId\":\"doc-d1\",\"titleInput\":\"一番目\",\"body\":\"old\",\"format\":\"markdown\",\"folderInput\":\"\",\"tagsInput\":\"\",\"baseUpdatedAt\":\"2026-11-20T09:30:00Z\",\"savedAt\":\"2026-11-20T09:30:00Z\"}]}"
            decodeStoredDraftListJson listJson `shouldBe` Right [sd1, sd2]
            case decodeStoredDraftListJson legacyJson of
                Right [legacySd] -> legacySd.ownerId `shouldBe` Nothing
                other            -> expectationFailure ("Expected legacy draft with Nothing ownerId, got: " <> show other)
            decodeStoredDraftListJson "{\"ok\":false,\"error\":\"QuotaExceededError\"}"
                `shouldBe` Left "QuotaExceededError"
            decodeStoredDraftListJson "{broken" `shouldSatisfy` isLeftEither
            latestStoredDraft [] `shouldBe` Nothing
            latestStoredDraft [sd1, sd2] `shouldBe` Just sd2
            let sd1SameTime :: StoredDraft
                sd1SameTime = sd1 { savedAt = sampleLaterUtcTime }
            latestStoredDraft [sd1SameTime, sd2] `shouldBe` Just sd2
            latestStoredDraft [sd2, sd1SameTime] `shouldBe` Just sd2

        it "decodes draft storage events including empty or missing docId on failure" $ do
            docId <- expectRight (mkDocumentId "doc-evt-1")
            decodeDraftStorageEventJson
                "{\"type\":\"draftSaved\",\"docId\":\"doc-evt-1\",\"savedAt\":\"2026-11-20T09:30:00Z\"}"
                `shouldBe` Right (DraftEvtSaved docId sampleUtcTime)
            decodeDraftStorageEventJson
                "{\"type\":\"draftSaveFailed\",\"docId\":\"doc-evt-1\",\"error\":\"quota\"}"
                `shouldBe` Right (DraftEvtSaveFailed (Just docId) "quota")
            decodeDraftStorageEventJson
                "{\"type\":\"draftSaveFailed\",\"docId\":\"\",\"error\":\"parse\"}"
                `shouldBe` Right (DraftEvtSaveFailed Nothing "parse")
            decodeDraftStorageEventJson "{\"type\":\"unknown\"}" `shouldSatisfy` isLeftEither

    describe "TamaTsuzura.Client.FileTransfer pure export/import logic" $ do
        it "sanitizes export file names, avoids duplicate extensions, and sets UTF-8 MIME types" $ do
            sanitizeExportBaseName "  議事録 2026/11:20?  " `shouldBe` "議事録 2026_11_20"
            sanitizeExportBaseName "   ...   " `shouldBe` "untitled"
            sanitizeExportBaseName "a\nb\tc" `shouldBe` "a_b_c"
            buildExportFileName "議事録" FormatMarkdown `shouldBe` "議事録.md"
            buildExportFileName "README.md" FormatMarkdown `shouldBe` "README.md"
            buildExportFileName "notes.MARKDOWN" FormatMarkdown `shouldBe` "notes.MARKDOWN"
            buildExportFileName "メモ" FormatPlainText `shouldBe` "メモ.txt"
            buildExportFileName "memo.txt" FormatPlainText `shouldBe` "memo.txt"
            exportMimeType FormatMarkdown `shouldBe` "text/markdown;charset=utf-8"
            exportMimeType FormatPlainText `shouldBe` "text/plain;charset=utf-8"
            let exportSpec :: ExportSpec
                exportSpec = buildExportSpec "" (DocumentBody "hello") FormatMarkdown
            exportSpec `shouldBe` ExportSpec "untitled.md" "text/markdown;charset=utf-8" "hello"

        it "never emits forbidden OS filename characters or control chars from sanitizeExportBaseName (QuickCheck)" $
            property $ \ (rawStr :: String) ->
                let sanitized :: Text
                    sanitized = sanitizeExportBaseName (Txt.pack rawStr)
                in  not (Txt.null sanitized)
                        && not (Txt.any (`elem` ['/', '\\', ':', '*', '?', '"', '<', '>', '|']) sanitized)
                        && not (Txt.any (\ ch -> ch < ' ' || ch == '\DEL') sanitized)

        it "infers format, derives title, strips UTF-8 BOM, and validates imported documents" $ do
            inferDocumentFormatFromFileName "README.md" `shouldBe` FormatMarkdown
            inferDocumentFormatFromFileName "notes.MARKDOWN" `shouldBe` FormatMarkdown
            inferDocumentFormatFromFileName "memo.txt" `shouldBe` FormatPlainText
            inferDocumentFormatFromFileName "plain-no-ext" `shouldBe` FormatPlainText

            deriveTitleFromFileName "dir/sub/設計メモ.md" `shouldBe` "設計メモ"
            deriveTitleFromFileName "C:\\notes\\todo.TXT" `shouldBe` "todo"
            deriveTitleFromFileName "  trailing.md  " `shouldBe` "trailing"
            deriveTitleFromFileName "bad\ntitle.md" `shouldBe` "bad title"
            Txt.length (deriveTitleFromFileName (Txt.replicate 300 "あ" <> ".md")) `shouldBe` 255
            stripUtf8Bom "\xFEFF# 見出し" `shouldBe` "# 見出し"
            stripUtf8Bom "# 見出し" `shouldBe` "# 見出し"

            folderVal <- expectRight (mkFolderPath "work/imports")
            tagVal <- expectRight (mkTag "取込")
            let imported :: ImportedFile
                imported = ImportedFile
                    { fileName = "週次メモ.md"
                    , content  = "\xFEFF# 週次\n本文"
                    }
            req <- expectRight (prepareImportedDocumentRequest imported (Just folderVal) (expectPureTagSet tagVal))
            toText req.title `shouldBe` "週次メモ"
            req.format `shouldBe` FormatMarkdown
            req.body `shouldBe` DocumentBody "# 週次\n本文"
            req.folder `shouldBe` Just folderVal

            let hugeImported :: ImportedFile
                hugeImported = ImportedFile
                    { fileName = "huge.txt"
                    , content  = Txt.replicate (maxDocumentBodyBytes + 1) "x"
                    }
            case prepareImportedDocumentRequest hugeImported Nothing emptyTagSet of
                Left (ImportValidationFailed BodyTooLarge{}) -> pure ()
                other -> expectationFailure ("Expected BodyTooLarge, got: " <> show other)

        it "decodes export and file-pick JSFFI JSON results and formats Japanese import errors" $ do
            decodeExportResultJson "{\"ok\":true}" `shouldBe` Right ()
            decodeExportResultJson "{\"ok\":false,\"error\":\"blocked\"}" `shouldBe` Left "blocked"
            decodeFilePickResultJson "{\"status\":\"cancelled\"}" `shouldBe` FilePickCancelled
            decodeFilePickResultJson "{\"status\":\"selected\",\"fileName\":\"a.md\",\"content\":\"hi\"}"
                `shouldBe` FilePickSelected (ImportedFile "a.md" "hi")
            decodeFilePickResultJson "{\"status\":\"error\",\"code\":\"too_large\",\"actualBytes\":6000000,\"maxBytes\":5242880}"
                `shouldBe` FilePickError (ImportFileTooLarge 6000000 5242880)
            decodeFilePickResultJson "{\"status\":\"error\",\"code\":\"invalid_utf8\",\"message\":\"bad\"}"
                `shouldBe` FilePickError (ImportInvalidUtf8 "bad")
            formatFileImportError jaMessages (ImportInvalidUtf8 "bad") `shouldBe` jaMessages.errImportInvalidUtf8
            formatFileImportError jaMessages (ImportFileTooLarge 10 5) `shouldBe` jaMessages.errPayloadTooLarge

    describe "TamaTsuzura.Client.App Phase 3 draft autosave, recovery, and file transfer MVU" $ do
        it "reconciles server documents against local drafts and builds safe recovery requests" $ do
            doc <- mkSampleDocument "doc-rec" "照合対象"
            uid <- mkSampleUserId "user-alice"
            let cleanSd :: StoredDraft
                cleanSd = toStoredDraft uid doc (draftFromDocument doc) sampleLaterUtcTime

                dirtySd :: StoredDraft
                dirtySd = toStoredDraft uid doc (withDraftBody (DocumentBody "未保存追記") (draftFromDocument doc)) sampleLaterUtcTime

                staleDoc :: Document
                staleDoc = withDocUpdatedAt sampleLaterUtcTime doc

                staleSd :: StoredDraft
                staleSd = StoredDraft dirtySd.docId dirtySd.ownerId dirtySd.titleInput dirtySd.body dirtySd.format dirtySd.folderInput dirtySd.tagsInput sampleUtcTime dirtySd.savedAt

                trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleLaterUtcTime) doc
            reconcileDocumentWithDraft doc Nothing `shouldBe` NoLocalDraft
            reconcileDocumentWithDraft doc (Just cleanSd) `shouldBe` RedundantLocalDraft
            reconcileDocumentWithDraft doc (Just dirtySd) `shouldBe` RestoreLocalDraft dirtySd
            reconcileDocumentWithDraft staleDoc (Just staleSd) `shouldBe` PromptStaleLocalDraft staleSd
            reconcileDocumentWithDraft trashedDoc (Just dirtySd) `shouldBe` PromptStaleLocalDraft dirtySd

            let brokenMetaSd :: StoredDraft
                brokenMetaSd = StoredDraft
                    { docId         = dirtySd.docId
                    , ownerId       = Just uid
                    , titleInput    = "bad\ntitle"
                    , body          = dirtySd.body
                    , format        = dirtySd.format
                    , folderInput   = "../bad"
                    , tagsInput     = "bad\ntag"
                    , baseUpdatedAt = dirtySd.baseUpdatedAt
                    , savedAt       = dirtySd.savedAt
                    }
            recReq <- expectRight (buildRecoveryRequestFromStoredDraft brokenMetaSd)
            recReq.body `shouldBe` DocumentBody "未保存追記"
            recReq.title `shouldBe` emptyDocumentTitle
            recReq.folder `shouldBe` Nothing
            recReq.tags `shouldBe` emptyTagSet

        it "autosaves dirty edits to IndexedDB, clears on clean revert/save/discard/trash, and resaves concurrent edits" $ do
            doc <- mkSampleDocument "doc-auto" "自動退避"
            authBase <- mkAuthenticatedState
            uid <- mkSampleUserId "user-alice"
            let savedDoc :: Document
                savedDoc = withDocUpdatedAt sampleLaterUtcTime (withDocBody (DocumentBody "編集中1") doc)
            (env, _reqRef, _cmdRef, savedDraftsRef, deletedIdsRef, _exportsRef) <-
                mkFullMockClientEnv
                    (\ _ -> pure (Right (mkHttpResponse 200 (encodeStrict savedDoc))))
                    (pure (Right []))
                    (pure FilePickCancelled)

            let base :: ClientState
                base = authBase
                    { selectedDocument = Just doc
                    , draft            = draftFromDocument doc
                    }

            -- Editing body queues local draft and marks pending
            (sEdited, _) <- runUpdateStep env (EditorEventReceived (EvtBodyChanged "編集中1" (EditorStats 1 4 1 5 0 0 4 0) Nothing Nothing)) base
            sEdited.draftSyncState `shouldBe` DraftSyncPending
            Map.member doc.id sEdited.storedDrafts `shouldBe` True
            saved1 <- readIORef savedDraftsRef
            length saved1 `shouldBe` 1

            -- Receiving storage confirmation transitions to DraftSyncSaved
            let sConfirmed :: ClientState
                sConfirmed = applyDraftStorageEvent (DraftEvtSaved doc.id sampleLaterUtcTime) sEdited
            sConfirmed.draftSyncState `shouldBe` DraftSyncSaved sampleLaterUtcTime

            -- Reverting body back to server version deletes local draft
            (sReverted, _) <- runUpdateStep env (EditorEventReceived (EvtBodyChanged (toText doc.body) (EditorStats 2 8 1 1 0 0 8 0) Nothing Nothing)) sConfirmed
            sReverted.draftSyncState `shouldBe` DraftSyncIdle
            Map.member doc.id sReverted.storedDrafts `shouldBe` False
            readIORef deletedIdsRef >>= (`shouldBe` [doc.id])

            -- Explicit save clears draft when clean; concurrent edit during save re-schedules with new baseUpdatedAt
            writeIORef savedDraftsRef []
            writeIORef deletedIdsRef []
            let sentDraft :: EditorDraft
                sentDraft = withDraftBody (DocumentBody "編集中1") (draftFromDocument doc)

                cleanInFlight :: ClientState
                cleanInFlight = base
                    { draft          = sentDraft
                    , storedDrafts   = Map.singleton doc.id (toStoredDraft uid doc sentDraft sampleUtcTime)
                    , savingDocument = Just (doc.id, sentDraft)
                    }
            (sSavedClean, _) <- runUpdateStep env (DocumentSaved authBase.authSessionSeq doc.id (Right savedDoc)) cleanInFlight
            sSavedClean.draftSyncState `shouldBe` DraftSyncIdle
            Map.member doc.id sSavedClean.storedDrafts `shouldBe` False
            readIORef deletedIdsRef >>= (`shouldBe` [doc.id])

            writeIORef savedDraftsRef []
            writeIORef deletedIdsRef []
            let concurrentInFlight :: ClientState
                concurrentInFlight = cleanInFlight
                    { draft = withDraftBody (DocumentBody "保存中にさらに追記") sentDraft
                    }
            (sSavedConcurrent, _) <- runUpdateStep env (DocumentSaved authBase.authSessionSeq doc.id (Right savedDoc)) concurrentInFlight
            sSavedConcurrent.draftSyncState `shouldBe` DraftSyncPending
            resaved <- readIORef savedDraftsRef
            case resaved of
                [sd] -> do
                    sd.ownerId `shouldBe` Just uid
                    sd.baseUpdatedAt `shouldBe` savedDoc.updatedAt
                    sd.body `shouldBe` DocumentBody "保存中にさらに追記"
                other -> expectationFailure ("Expected 1 re-saved draft, got: " <> show other)

            -- ConfirmDiscardNavigation, SoftDelete, and PermanentDelete all purge local draft
            writeIORef deletedIdsRef []
            let pendingDiscard :: ClientState
                pendingDiscard = sEdited { pendingNavigation = Just NavReturnToList }
            (sAfterDiscard, _) <- runUpdateStep env ConfirmDiscardNavigation pendingDiscard
            Map.member doc.id sAfterDiscard.storedDrafts `shouldBe` False
            readIORef deletedIdsRef >>= (`shouldBe` [doc.id])

            writeIORef deletedIdsRef []
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleLaterUtcTime) doc
            (sAfterSoftDel, _) <- runUpdateStep env (DocumentSoftDeleted authBase.authSessionSeq doc.id (Right trashedDoc)) sEdited
            Map.member doc.id sAfterSoftDel.storedDrafts `shouldBe` False
            readIORef deletedIdsRef >>= (`shouldBe` [doc.id])

            writeIORef deletedIdsRef []
            (sAfterPermDel, _) <- runUpdateStep env (DocumentPermanentlyDeleted authBase.authSessionSeq doc.id (Right ())) sEdited
            Map.member doc.id sAfterPermDel.storedDrafts `shouldBe` False
            readIORef deletedIdsRef >>= (`shouldBe` [doc.id])

            -- Saving docA after switching to docB preserves docB's draft status and recovery banners
            docB <- mkSampleDocument "doc-other-open" "別文書"
            let sdB :: StoredDraft
                sdB = toStoredDraft uid docB (withDraftBody (DocumentBody "docB未保存") (draftFromDocument docB)) sampleLaterUtcTime

                switchedDuringSave :: ClientState
                switchedDuringSave = authBase
                    { selectedDocument   = Just docB
                    , draft              = editorDraftFromStored sdB
                    , storedDrafts       = Map.fromList [(doc.id, toStoredDraft uid doc sentDraft sampleUtcTime), (docB.id, sdB)]
                    , draftSyncState     = DraftSyncSaved sampleLaterUtcTime
                    , restoredDraftDocId = Just docB.id
                    , staleDraftPrompt   = Just sdB
                    , savingDocument     = Just (doc.id, sentDraft)
                    }
                afterBgSave :: ClientState
                afterBgSave = applyDocumentSaved jaMessages doc.id (Right savedDoc) switchedDuringSave
            afterBgSave.draftSyncState `shouldBe` DraftSyncSaved sampleLaterUtcTime
            afterBgSave.restoredDraftDocId `shouldBe` Just docB.id
            afterBgSave.staleDraftPrompt `shouldBe` Just sdB
            Map.member doc.id afterBgSave.storedDrafts `shouldBe` False
            Map.member docB.id afterBgSave.storedDrafts `shouldBe` True

            -- DraftsLoaded failure and DraftEvtSaveFailed (matching / non-matching / Nothing)
            let sLoadFail :: ClientState
                sLoadFail = applyDraftsLoaded jaMessages (Left "idb-blocked") sEdited

                sOtherFail :: ClientState
                sOtherFail = applyDraftStorageEvent (DraftEvtSaveFailed (Just docB.id) "other-err") sConfirmed

                sMatchFail :: ClientState
                sMatchFail = applyDraftStorageEvent (DraftEvtSaveFailed (Just doc.id) "quota") sConfirmed

                sGlobalFail :: ClientState
                sGlobalFail = applyDraftStorageEvent (DraftEvtSaveFailed Nothing "parse") sConfirmed
            sLoadFail.draftSyncState `shouldBe` DraftSyncFailed "idb-blocked"
            sOtherFail.draftSyncState `shouldBe` DraftSyncSaved sampleLaterUtcTime
            sMatchFail.draftSyncState `shouldBe` DraftSyncFailed "quota"
            sGlobalFail.draftSyncState `shouldBe` DraftSyncFailed "parse"

        it "auto-opens and restores latest draft on reload, handles late DraftsLoaded, stale conflicts, and 404 orphan recovery" $ do
            doc <- mkSampleDocument "doc-recover" "復元対象"
            orphanId <- expectRight (mkDocumentId "doc-deleted-remote")
            recoveredDoc <- mkSampleDocument "doc-new-recovered" "孤立復元"
            authBase <- mkAuthenticatedState
            uid <- mkSampleUserId "user-alice"
            let storedForDoc :: StoredDraft
                storedForDoc = toStoredDraft uid doc (withDraftBody (DocumentBody "リロード前ドラフト") (draftFromDocument doc)) sampleLaterUtcTime

                orphanSd :: StoredDraft
                orphanSd = StoredDraft
                    { docId         = orphanId
                    , ownerId       = Just uid
                    , titleInput    = "孤立復元"
                    , body          = storedForDoc.body
                    , format        = storedForDoc.format
                    , folderInput   = storedForDoc.folderInput
                    , tagsInput     = storedForDoc.tagsInput
                    , baseUpdatedAt = storedForDoc.baseUpdatedAt
                    , savedAt       = storedForDoc.savedAt
                    }

            (env, _reqRef, cmdRef, _savedRef, deletedIdsRef, _exportsRef) <-
                mkFullMockClientEnv
                    (\ req ->
                        if req.method == MethodGet && req.url == "/api/documents/doc-recover"
                            then pure (Right (mkHttpResponse 200 (encodeStrict doc)))
                            else if req.method == MethodGet && req.url == "/api/documents/doc-deleted-remote"
                                then pure (Right (mkHttpResponse 404 (encodeStrict (ApiError ErrNotFound "not found" Nothing))))
                                else if req.method == MethodPost && req.url == "/api/documents"
                                    then pure (Right (mkHttpResponse 201 (encodeStrict recoveredDoc)))
                                    else pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [] 0))))
                    )
                    (pure (Right [storedForDoc]))
                    (pure FilePickCancelled)

            -- DraftsLoaded triggers auto-open GET and DocumentLoaded restores draft automatically
            (sAutoOpen, autoActs) <- runUpdateStep env (DraftsLoaded authBase.authSessionSeq (Right [storedForDoc])) authBase
            sAutoOpen.autoOpeningDraftId `shouldBe` Just doc.id
            (sRestored, _) <- case autoActs of
                (act : _) -> runUpdateStep env act sAutoOpen
                []        -> expectationFailure "Expected DocumentLoaded action" >> pure (sAutoOpen, [])
            sRestored.draft.body `shouldBe` DocumentBody "リロード前ドラフト"
            sRestored.restoredDraftDocId `shouldBe` Just doc.id
            statusNoticeMessage sRestored `shouldBe` Just jaMessages.noticeDraftRestored

            -- DiscardCurrentDraft is blocked while save is in flight to prevent stale merge resurrection
            writeIORef deletedIdsRef []
            let savingRestored :: ClientState
                savingRestored = sRestored { savingDocument = Just (doc.id, sRestored.draft) }
            (sBlockedDiscard, _) <- runUpdateStep env DiscardCurrentDraft savingRestored
            sBlockedDiscard.draft `shouldBe` sRestored.draft
            readIORef deletedIdsRef >>= (`shouldBe` [])

            -- DiscardCurrentDraft reverts to server version, resets history, and deletes from IndexedDB
            writeIORef cmdRef []
            writeIORef deletedIdsRef []
            (sDiscarded, _) <- runUpdateStep env DiscardCurrentDraft sRestored
            sDiscarded.draft `shouldBe` draftFromDocument doc
            sDiscarded.restoredDraftDocId `shouldBe` Nothing
            readIORef deletedIdsRef >>= (`shouldBe` [doc.id])
            cmdsDiscard <- readIORef cmdRef
            case reverse cmdsDiscard of
                (CmdSyncDocument payload : _) -> payload.resetHistory `shouldBe` True
                other -> expectationFailure ("Expected resetHistory=True sync, got: " <> show other)

            -- DiscardCurrentDraft on staleDraftPrompt (e.g. trashed read-only doc) clears prompt without overwriting editor
            writeIORef deletedIdsRef []
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleLaterUtcTime) doc

                trashedWithStale :: ClientState
                trashedWithStale = authBase
                    { selectedDocument = Just trashedDoc
                    , draft            = draftFromDocument trashedDoc
                    , storedDrafts     = Map.singleton doc.id storedForDoc
                    , staleDraftPrompt = Just storedForDoc
                    }
            (sTrashedCleared, _) <- runUpdateStep env DiscardCurrentDraft trashedWithStale
            sTrashedCleared.staleDraftPrompt `shouldBe` Nothing
            Map.member doc.id sTrashedCleared.storedDrafts `shouldBe` False
            readIORef deletedIdsRef >>= (`shouldBe` [doc.id])

            -- Late DraftsLoaded arriving after user already opened clean doc still restores
            let alreadyOpenClean :: ClientState
                alreadyOpenClean = authBase
                    { selectedDocument = Just doc
                    , draft            = draftFromDocument doc
                    }
                sLateRestored :: ClientState
                sLateRestored = applyDraftsLoaded jaMessages (Right [storedForDoc]) alreadyOpenClean
            sLateRestored.draft.body `shouldBe` DocumentBody "リロード前ドラフト"
            sLateRestored.restoredDraftDocId `shouldBe` Just doc.id

            -- Stale conflict (server updated newer than draft baseUpdatedAt) prompts without overwriting, then ApplyStaleDraft applies
            let newerServerDoc :: Document
                newerServerDoc = withDocUpdatedAt sampleLaterUtcTime doc

                staleStored :: StoredDraft
                staleStored = StoredDraft storedForDoc.docId storedForDoc.ownerId storedForDoc.titleInput storedForDoc.body storedForDoc.format storedForDoc.folderInput storedForDoc.tagsInput sampleUtcTime storedForDoc.savedAt

                waitingLoad :: ClientState
                waitingLoad = authBase
                    { openingDocumentId = Just doc.id
                    , storedDrafts      = Map.singleton doc.id staleStored
                    }
                sStale :: ClientState
                sStale = applyDocumentLoaded jaMessages doc.id (Right newerServerDoc) waitingLoad
            sStale.draft.body `shouldBe` newerServerDoc.body
            sStale.staleDraftPrompt `shouldBe` Just staleStored
            (sAppliedStale, _) <- runUpdateStep env ApplyStaleDraft sStale
            sAppliedStale.draft.body `shouldBe` DocumentBody "リロード前ドラフト"
            sAppliedStale.staleDraftPrompt `shouldBe` Nothing

            -- Auto-open 404 surfaces orphanedDrafts; RecoverOrphanedDraft guards dirty doc, recovers, and DiscardOrphanedDraft purges
            writeIORef deletedIdsRef []
            (sOrphanOpen, orphanActs) <- runUpdateStep env (DraftsLoaded authBase.authSessionSeq (Right [orphanSd])) authBase
            (sOrphaned, _) <- case orphanActs of
                (act : _) -> runUpdateStep env act sOrphanOpen
                []        -> expectationFailure "Expected DocumentLoaded 404 action" >> pure (sOrphanOpen, [])
            sOrphaned.orphanedDrafts `shouldBe` Map.singleton orphanId orphanSd
            sOrphaned.mobilePane `shouldBe` PaneList

            -- Dirty current doc triggers NavRecoverOrphanedDraft guard first
            let dirtyWithOrphan :: ClientState
                dirtyWithOrphan = sOrphaned
                    { selectedDocument = Just doc
                    , draft            = withDraftBody (DocumentBody "他文書編集") (draftFromDocument doc)
                    , draftBodyDirty   = True
                    }
            (sOrphanGuard, _) <- runUpdateStep env (RecoverOrphanedDraft orphanId) dirtyWithOrphan
            sOrphanGuard.pendingNavigation `shouldBe` Just (NavRecoverOrphanedDraft orphanId)

            -- DiscardOrphanedDraft removes orphan banner and IndexedDB key
            writeIORef deletedIdsRef []
            (sOrphanDiscarded, _) <- runUpdateStep env (DiscardOrphanedDraft orphanId) sOrphaned
            sOrphanDiscarded.orphanedDrafts `shouldBe` Map.empty
            statusNoticeMessage sOrphanDiscarded `shouldBe` Just jaMessages.noticeDraftDiscarded
            readIORef deletedIdsRef >>= (`shouldBe` [orphanId])

            writeIORef deletedIdsRef []
            (sRecovering, recActs) <- runUpdateStep env (RecoverOrphanedDraft orphanId) sOrphaned
            (sRecovered, _) <- case recActs of
                (act : _) -> runUpdateStep env act sRecovering
                []        -> expectationFailure "Expected OrphanDraftRecovered action" >> pure (sRecovering, [])
            sRecovered.orphanedDrafts `shouldBe` Map.empty
            sRecovered.selectedDocument `shouldBe` Just recoveredDoc
            readIORef deletedIdsRef >>= (`shouldBe` [orphanId])

        it "exports active drafts and imports Markdown/text files with unsaved guard and filter inheritance" $ do
            doc <- mkSampleDocument "doc-io" "入出力テスト"
            importedDoc <- mkSampleDocument "doc-imported" "取り込みメモ"
            authBase <- mkAuthenticatedState
            folderVal <- expectRight (mkFolderPath "work/import")
            tagVal <- expectRight (mkTag "取込")
            let picked :: FilePickResult
                picked = FilePickSelected ImportedFile
                    { fileName = "取り込みメモ.md"
                    , content  = "\xFEFF# 取り込み\n本文"
                    }
            (env, reqRef, cmdRef, _savedRef, _delRef, exportsRef) <-
                mkFullMockClientEnv
                    (\ req ->
                        if req.method == MethodPost && req.url == "/api/documents"
                            then pure (Right (mkHttpResponse 201 (encodeStrict importedDoc)))
                            else if req.url == "/api/tags"
                                then pure (Right (mkHttpResponse 200 (encodeStrict (TagListResponse []))))
                                else if req.url == "/api/folders"
                                    then pure (Right (mkHttpResponse 200 (encodeStrict (FolderListResponse []))))
                                    else pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [] 0))))
                    )
                    (pure (Right []))
                    (pure picked)

            let activeState :: ClientState
                activeState = authBase
                    { selectedDocument = Just doc
                    , draft            = withDraftBody (DocumentBody "エクスポート本文") (draftFromDocument doc)
                    , draftBodyDirty   = True
                    , filterState      = defaultFilterState
                        { selectedFolder = Just folderVal
                        , selectedTag    = Just tagVal
                        }
                    }

            -- Export dispatches ExportSpec with current draft content and shows notice
            (sExp1, expActs) <- runUpdateStep env ExportCurrentDocument activeState
            exports <- readIORef exportsRef
            exports `shouldBe` [ExportSpec "入出力テスト.md" "text/markdown;charset=utf-8" "エクスポート本文"]
            (sExp2, _) <- case expActs of
                (act : _) -> runUpdateStep env act sExp1
                []        -> expectationFailure "Expected ExportFinished action" >> pure (sExp1, [])
            statusNoticeMessage sExp2 `shouldBe` Just (jaMessages.noticeExportedPrefix <> "入出力テスト.md")

            -- RequestImportDocument guards dirty state before launching file picker
            (sImportGuard, _) <- runUpdateStep env RequestImportDocument activeState
            sImportGuard.pendingNavigation `shouldBe` Just NavImportDocument

            -- ConfirmDiscardNavigation defers draft discard until import actually succeeds (M18 Phase 1)
            writeIORef reqRef []
            writeIORef cmdRef []
            (sAfterConfirm, pickActs) <- runUpdateStep env ConfirmDiscardNavigation sImportGuard
            isCurrentDocumentDirty sAfterConfirm `shouldBe` True
            sAfterConfirm.pendingImportDiscardDocId `shouldBe` Just doc.id
            (sImporting, createActs) <- case pickActs of
                (act : _) -> runUpdateStep env act sAfterConfirm
                []        -> expectationFailure "Expected ImportFilePicked action" >> pure (sAfterConfirm, [])
            sImporting.isImportingDocument `shouldBe` True
            reqs <- readIORef reqRef
            map (.method) reqs `shouldBe` [MethodPost]
            (sImported, _) <- case createActs of
                (act : _) -> runUpdateStep env act sImporting
                []        -> expectationFailure "Expected DocumentImported action" >> pure (sImporting, [])
            sImported.isImportingDocument `shouldBe` False
            sImported.pendingImportDiscardDocId `shouldBe` Nothing
            sImported.selectedDocument `shouldBe` Just importedDoc
            statusNoticeMessage sImported `shouldBe` Just (jaMessages.noticeImportedPrefix <> "取り込みメモ.md")
            cmdsAfterImport <- readIORef cmdRef
            cmdsAfterImport `shouldSatisfy` elem CmdFocus

            -- Cancelled picker produces no error; export/import failures set localized errors
            (sCancelPick, _) <- runUpdateStep env (ImportFilePicked FilePickCancelled) sImported
            sCancelPick.lastError `shouldBe` Nothing
            (sErrPick, _) <- runUpdateStep env (ImportFilePicked (FilePickError (ImportInvalidUtf8 "bad"))) sImported
            sErrPick.lastError `shouldBe` Just jaMessages.errImportInvalidUtf8
            (sExpFail, _) <- runUpdateStep env (ExportFinished "a.md" (Left "blocked")) sImported
            sExpFail.lastError `shouldSatisfy` maybe False (Txt.isInfixOf jaMessages.errExportFailedPrefix)
            (sImpFail, _) <- runUpdateStep env (DocumentImported authBase.authSessionSeq "a.md" (Left (ClientNetworkError "offline"))) sImporting
            sImpFail.isImportingDocument `shouldBe` False
            sImpFail.lastError `shouldSatisfy` maybe False (Txt.isInfixOf jaMessages.errNetworkPrefix)

            -- Importing from Trash tab switches back to StatusActive and reloads list only on success
            writeIORef reqRef []
            let trashImportState :: ClientState
                trashImportState = authBase
                    { filterState = withFilterStatus StatusTrashed defaultFilterState
                    }
            (sTrashImp1, trashImpActs) <- runUpdateStep env (ImportFilePicked picked) trashImportState
            sTrashImp1.pendingListReloadAfterImport `shouldBe` True
            sTrashImp1.filterState.status `shouldBe` StatusTrashed
            writeIORef reqRef []
            (sTrashImp2, _) <- case trashImpActs of
                (act : _) -> runUpdateStep env act sTrashImp1
                []        -> expectationFailure "Expected DocumentImported from trash" >> pure (sTrashImp1, [])
            sTrashImp2.filterState.status `shouldBe` StatusActive
            trashReqs <- readIORef reqRef
            any (\ r -> r.method == MethodGet && r.url == "/api/documents") trashReqs `shouldBe` True

    describe "TamaTsuzura.Client M3 authentication UI, CSRF, 401 handling, and multi-user isolation" $ do
        it "validates login/register forms, formats auth errors, and builds user display labels" $ do
            parseDisplayNameInput "   " `shouldBe` Right Nothing
            dn <- expectRight (mkDisplayName "アリス")
            parseDisplayNameInput " アリス " `shouldBe` Right (Just dn)
            parseDisplayNameInput "bad\nname" `shouldBe` Left DisplayNameContainsControlChar

            let validLogin :: AuthFormState
                validLogin = emptyAuthFormState
                    { usernameInput = "  Alice_01 "
                    , passwordInput = "password123"
                    }
            loginReq <- expectRight (validateLoginForm jaMessages validLogin)
            toText loginReq.username `shouldBe` "alice_01"

            validateLoginForm jaMessages emptyAuthFormState `shouldSatisfy` isLeftEither
            validateLoginForm jaMessages (validLogin { passwordInput = "" })
                `shouldSatisfy` either (Txt.isInfixOf jaMessages.valEmptyPassword) (const False)

            let baseRegister :: AuthFormState
                baseRegister = emptyAuthFormState
                    { mode                 = AuthModeRegister
                    , usernameInput        = "bob-99"
                    , displayNameInput     = "ボブ"
                    , passwordInput        = "strong-pass-123"
                    , passwordConfirmInput = "strong-pass-123"
                    }
            regReq <- expectRight (validateRegisterForm jaMessages baseRegister)
            toText regReq.username `shouldBe` "bob-99"
            fmap toText regReq.displayName `shouldBe` Just "ボブ"

            validateRegisterForm jaMessages (baseRegister { passwordInput = "short", passwordConfirmInput = "short" })
                `shouldSatisfy` either (Txt.isInfixOf jaMessages.valPasswordTooShort) (const False)
            validateRegisterForm jaMessages (baseRegister { passwordConfirmInput = "different-pass" })
                `shouldSatisfy` either (Txt.isInfixOf jaMessages.valPasswordMismatch) (const False)

            formatLoginApiError jaMessages (ClientApiError 401 (ApiError ErrUnauthorized "invalid" Nothing))
                `shouldBe` jaMessages.errInvalidCredentials
            formatRegisterApiError jaMessages (ClientApiError 409 (ApiError ErrConflict "dup" Nothing))
                `shouldBe` jaMessages.errUsernameAlreadyExists
            formatRegisterApiError jaMessages (ClientApiError 403 (ApiError ErrForbidden "closed" Nothing))
                `shouldBe` jaMessages.errRegistrationDisabled

            aliceSession <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            bobSession   <- mkSampleAuthSession "user-bob" "bob" Nothing
            displayUserLabel aliceSession.user `shouldBe` "アリス"
            displayUserLabel bobSession.user `shouldBe` "@bob"

        it "bootstraps with /api/health and /api/auth/me, handles 401 login gate, register, and CSRF-authenticated workspace" $ do
            aliceSession <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            aliceDoc <- mkSampleDocument "doc-alice-1" "アリスのメモ"
            (env, reqRef, _cmdRef, _savedRef, _delRef, _exportsRef) <-
                mkFullMockClientEnv
                    (\ req -> case (req.method, req.url) of
                        (MethodGet, "/api/health") ->
                            pure (Right (mkHttpResponse 200 (encodeStrict healthOk)))
                        (MethodGet, "/api/auth/me") ->
                            pure (Right (mkHttpResponse 401 (encodeStrict (ApiError ErrUnauthorized "Authentication required" Nothing))))
                        (MethodPost, "/api/auth/register") ->
                            pure (Right (mkHttpResponse 201 (encodeStrict aliceSession)))
                        (MethodGet, "/api/documents") ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [toDocumentSummary aliceDoc] 1))))
                        (MethodGet, "/api/tags") ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (TagListResponse []))))
                        (MethodGet, "/api/folders") ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (FolderListResponse []))))
                        (MethodPost, "/api/documents") ->
                            pure (Right (mkHttpResponse 201 (encodeStrict aliceDoc)))
                        _ ->
                            pure (Right (mkHttpResponse 200 (encodeStrict aliceDoc)))
                    )
                    (pure (Right []))
                    (pure FilePickCancelled)

            -- Initialize only calls /api/health and /api/auth/me (no document/draft fetches before auth)
            (sBoot, bootActs) <- runUpdateStep env Initialize (initialClientState bundledExtensions)
            sBoot.authState `shouldBe` AuthChecking
            bootReqs <- readIORef reqRef
            map (\ r -> (r.method, r.url)) bootReqs
                `shouldBe` [(MethodGet, "/api/health"), (MethodGet, "/api/auth/me")]

            -- Receiving 401 from /api/auth/me transitions cleanly to login screen without error banner
            (sAfterBoot, _) <- runActionQueue env bootActs sBoot
            case sAfterBoot.authState of
                AuthUnauthenticated form -> do
                    form.mode `shouldBe` AuthModeLogin
                    form.formError `shouldBe` Nothing
                other -> expectationFailure ("Expected AuthUnauthenticated, got: " <> show other)
            sAfterBoot.lastError `shouldBe` Nothing
            sAfterBoot.connectionStatus `shouldBe` ConnOnline

            -- Switch to register tab, fill valid fields, submit -> authenticated & workspace loaded
            writeIORef reqRef []
            (sReg1, _) <- runUpdateStep env (SwitchAuthMode AuthModeRegister) sAfterBoot
            (sReg2, _) <- runUpdateStep env (UpdateAuthUsername "Alice") sReg1
            (sReg3, _) <- runUpdateStep env (UpdateAuthDisplayName "アリス") sReg2
            (sReg4, _) <- runUpdateStep env (UpdateAuthPassword "alice-secret-123") sReg3
            (sReg5, _) <- runUpdateStep env (UpdateAuthPasswordConfirm "alice-secret-123") sReg4
            (sSubmitting, submitActs) <- runUpdateStep env SubmitAuthForm sReg5
            (sAuthed, _) <- runActionQueue env submitActs sSubmitting
            currentAuthSession sAuthed `shouldBe` Just aliceSession
            statusNoticeMessage sAuthed `shouldBe` Just jaMessages.noticeRegistered
            sAuthed.totalDocuments `shouldBe` 1

            -- Creating a document attaches session's X-CSRF-Token header
            writeIORef reqRef []
            (sCreating, createActs) <- runUpdateStep env RequestCreateDocument sAuthed
            createReqs <- readIORef reqRef
            case createReqs of
                [postReq] -> do
                    postReq.method `shouldBe` MethodPost
                    postReq.url `shouldBe` "/api/documents"
                    lookup csrfHeaderName postReq.headers `shouldBe` Just (toText aliceSession.csrfToken)
                other -> expectationFailure ("Expected single POST /api/documents, got: " <> show other)
            (sCreated, _) <- runActionQueue env createActs sCreating
            sCreated.selectedDocument `shouldBe` Just aliceDoc

        it "expires session to login screen on 401 while preserving IndexedDB drafts and protecting active login input" $ do
            doc <- mkSampleDocument "doc-401" "作業中メモ"
            authBase <- mkAuthenticatedState
            uid <- mkSampleUserId "user-alice"
            let localSd :: StoredDraft
                localSd = toStoredDraft uid doc (withDraftBody (DocumentBody "未保存の重要本文") (draftFromDocument doc)) sampleLaterUtcTime

                dirtyState :: ClientState
                dirtyState = authBase
                    { documentSummaries = [toDocumentSummary doc]
                    , totalDocuments    = 1
                    , selectedDocument  = Just doc
                    , draft             = editorDraftFromStored localSd
                    , storedDrafts      = Map.singleton doc.id localSd
                    , mobilePane        = PaneEditor
                    }
            (env, _reqRef, cmdRef, _savedRef, deletedIdsRef, _exportsRef) <-
                mkFullMockClientEnv
                    (\ _ -> pure (Right (mkHttpResponse 401 (encodeStrict (ApiError ErrUnauthorized "Session expired" Nothing)))))
                    (pure (Right [localSd]))
                    (pure FilePickCancelled)

            -- Saving triggers 401 -> clears workspace, resets CodeMirror, shows session expired error, keeps IndexedDB draft
            (sSaving, saveActs) <- runUpdateStep env SaveCurrentDocument dirtyState
            (sExpired, _) <- runActionQueue env saveActs sSaving
            case sExpired.authState of
                AuthUnauthenticated{} -> pure ()
                other -> expectationFailure ("Expected AuthUnauthenticated after 401, got: " <> show other)
            sExpired.lastError `shouldBe` Just jaMessages.errSessionExpired
            sExpired.documentSummaries `shouldBe` []
            sExpired.selectedDocument `shouldBe` Nothing
            sExpired.storedDrafts `shouldBe` Map.empty
            sExpired.mobilePane `shouldBe` PaneList
            readIORef cmdRef >>= (`shouldSatisfy` elem CmdResetEditor)
            readIORef deletedIdsRef >>= (`shouldBe` [])

            -- Late 401 response from previous session must not wipe user's active login form input
            (sTyping, _) <- runUpdateStep env (UpdateAuthUsername "alice") sExpired
            (sAfterLate401, _) <- runUpdateStep env
                (TagsLoaded authBase.authSessionSeq (Left (ClientApiError 401 (ApiError ErrUnauthorized "expired" Nothing))))
                sTyping
            case sAfterLate401.authState of
                AuthUnauthenticated form -> form.usernameInput `shouldBe` "alice"
                other -> expectationFailure ("Expected login form preserved, got: " <> show other)

        it "guards dirty document on logout, sends CSRF token to /api/auth/logout, and isolates IndexedDB drafts per user" $ do
            docAlice <- mkSampleDocument "doc-alice-iso" "アリス文書"
            docBob   <- mkSampleDocument "doc-bob-iso" "ボブ文書"
            docLeg   <- mkSampleDocument "doc-legacy-iso" "旧形式文書"
            aliceSession <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            bobSession   <- mkSampleAuthSession "user-bob" "bob" (Just "ボブ")

            let sdAlice :: StoredDraft
                sdAlice = toStoredDraft aliceSession.user.id docAlice
                    (withDraftBody (DocumentBody "アリス未保存") (draftFromDocument docAlice))
                    sampleLaterUtcTime

                sdBob :: StoredDraft
                sdBob = toStoredDraft bobSession.user.id docBob
                    (withDraftBody (DocumentBody "ボブ未保存") (draftFromDocument docBob))
                    sampleUtcTime

                sdLegacy :: StoredDraft
                sdLegacy =
                    let base :: StoredDraft
                        base = toStoredDraft aliceSession.user.id docLeg
                            (withDraftBody (DocumentBody "旧未保存") (draftFromDocument docLeg))
                            sampleLaterUtcTime
                    in  StoredDraft
                            { docId         = base.docId
                            , ownerId       = Nothing
                            , titleInput    = base.titleInput
                            , body          = base.body
                            , format        = base.format
                            , folderInput   = base.folderInput
                            , tagsInput     = base.tagsInput
                            , baseUpdatedAt = base.baseUpdatedAt
                            , savedAt       = base.savedAt
                            }

            (env, reqRef, cmdRef, _savedRef, deletedIdsRef, _exportsRef) <-
                mkFullMockClientEnv
                    (\ req -> case (req.method, req.url) of
                        (MethodPost, "/api/auth/logout") ->
                            pure (Right (mkHttpResponse 204 ""))
                        (MethodGet, "/api/documents/doc-bob-iso") ->
                            pure (Right (mkHttpResponse 200 (encodeStrict docBob)))
                        _ ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [] 0))))
                    )
                    (pure (Right [sdAlice, sdBob, sdLegacy]))
                    (pure FilePickCancelled)

            -- Dirty doc triggers NavLogout guard before sending POST /api/auth/logout
            let aliceDirty :: ClientState
                aliceDirty = (mkAuthenticatedStateFor aliceSession)
                    { selectedDocument = Just docAlice
                    , draft            = editorDraftFromStored sdAlice
                    , draftBodyDirty   = True
                    , storedDrafts     = Map.singleton docAlice.id sdAlice
                    }
            (sLogoutGuard, actsGuard) <- runUpdateStep env RequestLogout aliceDirty
            sLogoutGuard.pendingNavigation `shouldBe` Just NavLogout
            actsGuard `shouldBe` []
            readIORef reqRef >>= (`shouldBe` [])

            -- Confirming discard deletes Alice's discarded draft, calls POST /api/auth/logout with CSRF, and resets editor
            (sLoggingOut, logoutActs) <- runUpdateStep env ConfirmDiscardNavigation sLogoutGuard
            readIORef deletedIdsRef >>= (`shouldBe` [docAlice.id])
            logoutReqs <- readIORef reqRef
            case logoutReqs of
                [logoutReq] -> do
                    logoutReq.method `shouldBe` MethodPost
                    logoutReq.url `shouldBe` "/api/auth/logout"
                    lookup csrfHeaderName logoutReq.headers `shouldBe` Just (toText aliceSession.csrfToken)
                other -> expectationFailure ("Expected POST /api/auth/logout, got: " <> show other)
            (sLoggedOut, _) <- runActionQueue env logoutActs sLoggingOut
            case sLoggedOut.authState of
                AuthUnauthenticated{} -> pure ()
                other -> expectationFailure ("Expected AuthUnauthenticated after logout, got: " <> show other)
            statusNoticeMessage sLoggedOut `shouldBe` Just jaMessages.noticeLoggedOut
            readIORef cmdRef >>= (`shouldSatisfy` elem CmdResetEditor)

            -- When Bob logs in, DraftsLoaded filters strictly by Bob's userId (Alice's newer draft and legacy Nothing ownerId are hidden)
            let bobState :: ClientState
                bobState = mkAuthenticatedStateFor bobSession
            (sBobDrafts, bobActs) <- runUpdateStep env
                (DraftsLoaded bobState.authSessionSeq (Right [sdAlice, sdBob, sdLegacy]))
                bobState
            Map.keys sBobDrafts.storedDrafts `shouldBe` [docBob.id]
            sBobDrafts.autoOpeningDraftId `shouldBe` Just docBob.id
            (sBobRestored, _) <- runActionQueue env bobActs sBobDrafts
            sBobRestored.selectedDocument `shouldBe` Just docBob
            sBobRestored.draft.body `shouldBe` DocumentBody "ボブ未保存"

        it "handles login 401 failure, ignores RefreshAll/duplicate submit while submitting, and handles logout 401/network errors" $ do
            (env, reqRef, cmdRef) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodPost, "/api/auth/login") ->
                    pure (Right (mkHttpResponse 401 (encodeStrict (ApiError ErrUnauthorized "Invalid credentials" Nothing))))
                (MethodPost, "/api/auth/logout") ->
                    pure (Left "network-offline")
                _ ->
                    pure (Right (mkHttpResponse 200 (encodeStrict healthOk)))

            let loginFormState :: ClientState
                loginFormState = resetWorkspaceForUnauthenticated
                    (emptyAuthFormState { usernameInput = "alice", passwordInput = "wrong-pass" })
                    Nothing
                    Nothing
                    (initialClientState bundledExtensions)

            -- Submit enters isSubmitting=True; duplicate submit and RefreshAll are ignored while in flight
            (sSubmitting, submitActs) <- runUpdateStep env SubmitAuthForm loginFormState
            writeIORef reqRef []
            (sDupSubmit, dupActs) <- runUpdateStep env SubmitAuthForm sSubmitting
            dupActs `shouldBe` []
            sDupSubmit `shouldBe` sSubmitting
            (sDuringRefresh, refActs) <- runUpdateStep env RefreshAll sSubmitting
            refActs `shouldBe` []
            sDuringRefresh `shouldBe` sSubmitting
            readIORef reqRef >>= (`shouldBe` [])

            -- Receiving 401 login failure clears isSubmitting and shows invalid credentials error
            (sLoginFailed, _) <- runActionQueue env submitActs sSubmitting
            case sLoginFailed.authState of
                AuthUnauthenticated form -> do
                    form.isSubmitting `shouldBe` False
                    form.formError `shouldBe` Just jaMessages.errInvalidCredentials
                other -> expectationFailure ("Expected AuthUnauthenticated with error, got: " <> show other)

            -- Logout network failure keeps user authenticated and resets isLoggingOut
            authBase <- mkAuthenticatedState
            (sLogoutStart, logoutNetActs) <- runUpdateStep env RequestLogout authBase
            sLogoutStart.isLoggingOut `shouldBe` True
            -- RefreshAll while logging out is ignored
            writeIORef reqRef []
            (sRefreshWhileLogout, _) <- runUpdateStep env RefreshAll sLogoutStart
            sRefreshWhileLogout `shouldBe` sLogoutStart
            readIORef reqRef >>= (`shouldBe` [])
            (sLogoutNetErr, _) <- runActionQueue env logoutNetActs sLogoutStart
            sLogoutNetErr.isLoggingOut `shouldBe` False
            currentAuthSession sLogoutNetErr `shouldSatisfy` (/= Nothing)
            sLogoutNetErr.lastError `shouldSatisfy` maybe False (Txt.isInfixOf jaMessages.errNetworkPrefix)

            -- Logout returning 401 (already expired server-side) still transitions cleanly to unauthenticated
            writeIORef cmdRef []
            (sLogout401, _) <- runUpdateStep env
                (LoggedOut authBase.authSessionSeq (Left (ClientApiError 401 (ApiError ErrUnauthorized "expired" Nothing))))
                sLogoutStart
            case sLogout401.authState of
                AuthUnauthenticated{} -> pure ()
                other -> expectationFailure ("Expected AuthUnauthenticated on logout 401, got: " <> show other)
            statusNoticeMessage sLogout401 `shouldBe` Just jaMessages.noticeLoggedOut
            readIORef cmdRef >>= (`shouldSatisfy` elem CmdResetEditor)

        it "renders auth checking, login/register screens, authenticated user badge, logout button, and logout confirm modal" $ do
            let checkingState :: ClientState
                checkingState = initialClientState bundledExtensions

                checkingHtml :: Text
                checkingHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () checkingState (viewClient jaMessages checkingState)))

                loginState :: ClientState
                loginState = resetWorkspaceForUnauthenticated
                    (emptyAuthFormState { formError = Just jaMessages.errInvalidCredentials })
                    (Just jaMessages.errSessionExpired)
                    Nothing
                    checkingState

                loginHtml :: Text
                loginHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () loginState (viewClient jaMessages loginState)))

                registerState :: ClientState
                registerState = resetWorkspaceForUnauthenticated
                    (emptyAuthFormState { mode = AuthModeRegister })
                    Nothing
                    Nothing
                    checkingState

                registerHtml :: Text
                registerHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () registerState (viewClient jaMessages registerState)))

            authStateSample <- mkAuthenticatedState
            let logoutModalState :: ClientState
                logoutModalState = authStateSample
                    { pendingNavigation = Just NavLogout
                    , draftBodyDirty    = True
                    }

                authedHtml :: Text
                authedHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () logoutModalState (viewClient jaMessages logoutModalState)))

            checkingHtml `shouldSatisfy` Txt.isInfixOf jaMessages.authCheckingMessage
            checkingHtml `shouldSatisfy` (not . Txt.isInfixOf jaMessages.actionLogout)

            loginHtml `shouldSatisfy` Txt.isInfixOf jaMessages.authLoginHeading
            loginHtml `shouldSatisfy` Txt.isInfixOf jaMessages.errInvalidCredentials
            loginHtml `shouldSatisfy` Txt.isInfixOf jaMessages.errSessionExpired
            loginHtml `shouldSatisfy` (not . Txt.isInfixOf jaMessages.authPasswordConfirmLabel)

            registerHtml `shouldSatisfy` Txt.isInfixOf jaMessages.authRegisterHeading
            registerHtml `shouldSatisfy` Txt.isInfixOf jaMessages.authDisplayNameLabel
            registerHtml `shouldSatisfy` Txt.isInfixOf jaMessages.authPasswordConfirmLabel
            registerHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionRegister

            authedHtml `shouldSatisfy` Txt.isInfixOf "アリス"
            authedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionLogout
            authedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmUnsavedLogoutBody
            authedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionDiscardAndLogout

        it "handles pure auth state transitions (applyAuthSessionChecked, applyAuthSubmitted, applySessionExpired, currentUserId)" $ do
            session <- mkSampleAuthSession "user-pure" "pureuser" Nothing
            let s0 :: ClientState
                s0 = initialClientState bundledExtensions

                sAuthed :: ClientState
                sAuthed = applyAuthSessionChecked jaMessages 0 (Right session) s0

                sExpired :: ClientState
                sExpired = applySessionExpired jaMessages sAuthed

                sSubmitted :: ClientState
                sSubmitted = applyAuthSubmitted jaMessages sExpired.authSessionSeq AuthModeLogin (Right session) sExpired
            currentUserId s0 `shouldBe` Nothing
            currentUserId sAuthed `shouldBe` Just session.user.id
            currentUserId sExpired `shouldBe` Nothing
            sExpired.lastError `shouldBe` Just jaMessages.errSessionExpired
            currentUserId sSubmitted `shouldBe` Just session.user.id
            statusNoticeMessage sSubmitted `shouldBe` Just jaMessages.noticeLoggedIn

    describe "M4 Phase 3: Revision history API, MVU flow, and View" $ do
        it "builds revision list/detail/restore requests with query encoding and CSRF header" $ do
            docId <- expectRight (mkDocumentId "doc-rev")
            rev2  <- expectRight (mkRevisionNumber 2)
            rev3  <- expectRight (mkRevisionNumber 3)
            lim   <- expectRight (mkListLimit 10)
            off   <- expectRight (mkListOffset 5)
            csrf  <- mkSampleCsrfToken
            let base :: ApiBaseUrl
                base = mkApiBaseUrl "/app/"

                listDefaultReq :: HttpRequest
                listDefaultReq = buildListRevisionsRequest base docId Nothing Nothing

                listPagedReq :: HttpRequest
                listPagedReq = buildListRevisionsRequest base docId (Just lim) (Just off)

                detailReq :: HttpRequest
                detailReq = buildGetRevisionRequest base docId rev2

                restoreReq :: HttpRequest
                restoreReq = buildRestoreRevisionRequest base csrf docId rev2 (RestoreRevisionRequest (Just rev3))

            buildRevisionListQueryString Nothing Nothing `shouldBe` ""
            buildRevisionListQueryString (Just lim) (Just off) `shouldBe` "?limit=10&offset=5"
            (listDefaultReq.method, listDefaultReq.url) `shouldBe` (MethodGet, "/app/api/documents/doc-rev/revisions")
            (listPagedReq.method, listPagedReq.url) `shouldBe` (MethodGet, "/app/api/documents/doc-rev/revisions?limit=10&offset=5")
            (detailReq.method, detailReq.url) `shouldBe` (MethodGet, "/app/api/documents/doc-rev/revisions/2")
            (restoreReq.method, restoreReq.url) `shouldBe` (MethodPost, "/app/api/documents/doc-rev/revisions/2/restore")
            lookup csrfHeaderName restoreReq.headers `shouldBe` Just (toText csrf)
            restoreReq.body `shouldSatisfy` maybe False (Txt.isInfixOf "\"base_revision\":3" . TxtEnc.decodeUtf8Lenient)

        it "executes listDocumentRevisions, getDocumentRevision, and restoreDocumentRevision against HttpTransport" $ do
            doc <- mkSampleDocument "doc-rev-io" "最新タイトル"
            revId1 <- expectRight (mkRevisionId "rev-1")
            hash1  <- expectRight (mkContentHash (Txt.replicate 64 "a"))
            csrf   <- mkSampleCsrfToken
            let detail1 :: RevisionDetail
                detail1 = RevisionDetail
                    { id               = revId1
                    , documentId       = doc.id
                    , revision         = initialRevisionNumber
                    , parentRevisionId = Nothing
                    , title            = doc.title
                    , body             = doc.body
                    , format           = doc.format
                    , diff             = generateUnifiedDiff "" (toText doc.body)
                    , contentHash      = hash1
                    , createdAt        = sampleUtcTime
                    }
                listRes :: RevisionListResponse
                listRes = RevisionListResponse
                    { revisions = [toRevisionSummary detail1]
                    , total     = 1
                    }
                mkClient :: HttpResponse -> ApiClient
                mkClient fixed = ApiClient
                    { baseUrl        = defaultApiBaseUrl
                    , transport      = HttpTransport (\ _ -> pure (Right fixed))
                    , expectedUserId = Nothing
                    }
            eList <- listDocumentRevisions (mkClient (mkHttpResponse 200 (encodeStrict listRes))) doc.id Nothing Nothing
            eList `shouldBe` Right listRes
            eDetail <- getDocumentRevision (mkClient (mkHttpResponse 200 (encodeStrict detail1))) doc.id initialRevisionNumber
            eDetail `shouldBe` Right detail1
            eRestored <- restoreDocumentRevision
                (mkClient (mkHttpResponse 200 (encodeStrict doc)))
                csrf
                doc.id
                initialRevisionNumber
                (RestoreRevisionRequest (Just doc.revision))
            eRestored `shouldBe` Right doc

        it "handles pure revision state transitions with stale-sequence guards and resetRevisionHistory" $ do
            doc1 <- mkSampleDocument "doc-pure-rev" "版2タイトル"
            rev2 <- expectRight (mkRevisionNumber 2)
            rev3 <- expectRight (mkRevisionNumber 3)
            revId1 <- expectRight (mkRevisionId "rev-p1")
            revId2 <- expectRight (mkRevisionId "rev-p2")
            hash1  <- expectRight (mkContentHash (Txt.replicate 64 "1"))
            hash2  <- expectRight (mkContentHash (Txt.replicate 64 "2"))
            let docAtRev2 :: Document
                docAtRev2 = withDocRevision rev2 doc1

                detail1 :: RevisionDetail
                detail1 = RevisionDetail
                    { id               = revId1
                    , documentId       = doc1.id
                    , revision         = initialRevisionNumber
                    , parentRevisionId = Nothing
                    , title            = doc1.title
                    , body             = DocumentBody "初版本文"
                    , format           = FormatMarkdown
                    , diff             = generateUnifiedDiff "" "初版本文"
                    , contentHash      = hash1
                    , createdAt        = sampleUtcTime
                    }

                detail2 :: RevisionDetail
                detail2 = RevisionDetail
                    { id               = revId2
                    , documentId       = doc1.id
                    , revision         = rev2
                    , parentRevisionId = Just revId1
                    , title            = doc1.title
                    , body             = DocumentBody "第2版本文"
                    , format           = FormatMarkdown
                    , diff             = generateUnifiedDiff "初版本文" "第2版本文"
                    , contentHash      = hash2
                    , createdAt        = sampleLaterUtcTime
                    }

                listRes :: RevisionListResponse
                listRes = RevisionListResponse
                    { revisions = [toRevisionSummary detail2, toRevisionSummary detail1]
                    , total     = 2
                    }

                sOpen :: ClientState
                sOpen = (initialClientState bundledExtensions)
                    { selectedDocument = Just docAtRev2
                    , draft            = draftFromDocument docAtRev2
                    , revisionHistory  = emptyRevisionHistoryState
                        { isHistoryOpen  = True
                        , documentId     = Just doc1.id
                        , listRequestSeq = 1
                        , isLoadingList  = True
                        }
                    }

                -- Stale list sequence must be ignored
                sStaleList :: ClientState
                sStaleList = applyRevisionListLoaded jaMessages 999 doc1.id False (Right listRes) sOpen

                -- Closed panel response must be ignored without touching lastError
                sClosedPanel :: ClientState
                sClosedPanel = applyRevisionListLoaded
                    jaMessages
                    1
                    doc1.id
                    False
                    (Left (ClientNetworkError "closed"))
                    (sOpen { revisionHistory = sOpen.revisionHistory { isHistoryOpen = False }, lastError = Just "keep-me" })

                sListLoaded :: ClientState
                sListLoaded = applyRevisionListLoaded jaMessages 1 doc1.id False (Right listRes) sOpen

                sDetailWait :: ClientState
                sDetailWait = sListLoaded
                    { revisionHistory = sListLoaded.revisionHistory
                        { detailRequestSeq = 2
                        , isLoadingDetail  = True
                        }
                    }

                -- Stale detail sequence must be ignored
                sStaleDetail :: ClientState
                sStaleDetail = applyRevisionDetailLoaded jaMessages 1 doc1.id rev2 (Right detail2) sDetailWait

                sDetailLoaded :: ClientState
                sDetailLoaded = applyRevisionDetailLoaded jaMessages 2 doc1.id rev2 (Right detail2) sDetailWait

                restoredDoc :: Document
                restoredDoc = withDocRevision rev3 (withDocBody (DocumentBody "初版本文") docAtRev2)

                -- Unmatched restoringRevisionDoc must be ignored
                sStaleRestore :: ClientState
                sStaleRestore = applyRevisionRestored jaMessages doc1.id (Right restoredDoc) sDetailLoaded

                sRestored :: ClientState
                sRestored = applyRevisionRestored
                    jaMessages
                    doc1.id
                    (Right restoredDoc)
                    (sDetailLoaded { restoringRevisionDoc = Just doc1.id })

                rhReset :: RevisionHistoryState
                rhReset = resetRevisionHistory sDetailLoaded.revisionHistory
            sStaleList.revisionHistory.revisions `shouldBe` []
            sClosedPanel.lastError `shouldBe` Just "keep-me"
            sListLoaded.revisionHistory.totalRevisions `shouldBe` 2
            sListLoaded.revisionHistory.selectedRevision `shouldBe` Just rev2
            sStaleDetail.revisionHistory.revisionDetail `shouldBe` Nothing
            sDetailLoaded.revisionHistory.revisionDetail `shouldBe` Just detail2
            fmap (.revision) sStaleRestore.selectedDocument `shouldBe` Just rev2
            fmap (.revision) sRestored.selectedDocument `shouldBe` Just rev3
            sRestored.restoringRevisionDoc `shouldBe` Nothing
            sRestored.draft.body `shouldBe` DocumentBody "初版本文"
            statusNoticeMessage sRestored `shouldBe` Just jaMessages.noticeRevisionRestored
            rhReset.isHistoryOpen `shouldBe` False
            rhReset.listRequestSeq `shouldBe` sDetailLoaded.revisionHistory.listRequestSeq + 1
            rhReset.detailRequestSeq `shouldBe` sDetailLoaded.revisionHistory.detailRequestSeq + 1

        it "runs full MVU revision browse, detail inspect, restore, and save auto-refresh flow" $ do
            baseState <- mkAuthenticatedState
            docBase <- mkSampleDocument "doc-mvu-rev" "v2 タイトル"
            titleV1 <- expectRight (mkDocumentTitle "v1 タイトル")
            rev2 <- expectRight (mkRevisionNumber 2)
            rev3 <- expectRight (mkRevisionNumber 3)
            revId1 <- expectRight (mkRevisionId "rev-m1")
            revId2 <- expectRight (mkRevisionId "rev-m2")
            revId3 <- expectRight (mkRevisionId "rev-m3")
            hash1  <- expectRight (mkContentHash (Txt.replicate 64 "a"))
            hash2  <- expectRight (mkContentHash (Txt.replicate 64 "b"))
            hash3  <- expectRight (mkContentHash (Txt.replicate 64 "c"))

            let docV2 :: Document
                docV2 = withDocRevision rev2 (withDocBody (DocumentBody "line1\nline2-v2\n") docBase)

                docV3 :: Document
                docV3 = Document
                    { id        = docV2.id
                    , title     = titleV1
                    , body      = DocumentBody "line1\nline2-v1\n"
                    , format    = FormatMarkdown
                    , folder    = docV2.folder
                    , tags      = docV2.tags
                    , revision  = rev3
                    , createdAt = docV2.createdAt
                    , updatedAt = sampleLaterUtcTime
                    , deletedAt = Nothing
                    }

                detail1 :: RevisionDetail
                detail1 = RevisionDetail
                    { id               = revId1
                    , documentId       = docV2.id
                    , revision         = initialRevisionNumber
                    , parentRevisionId = Nothing
                    , title            = titleV1
                    , body             = DocumentBody "line1\nline2-v1\n"
                    , format           = FormatMarkdown
                    , diff             = generateUnifiedDiff "" "line1\nline2-v1\n"
                    , contentHash      = hash1
                    , createdAt        = sampleUtcTime
                    }

                detail2 :: RevisionDetail
                detail2 = RevisionDetail
                    { id               = revId2
                    , documentId       = docV2.id
                    , revision         = rev2
                    , parentRevisionId = Just revId1
                    , title            = docV2.title
                    , body             = docV2.body
                    , format           = FormatMarkdown
                    , diff             = generateUnifiedDiff "line1\nline2-v1\n" "line1\nline2-v2\n"
                    , contentHash      = hash2
                    , createdAt        = sampleLaterUtcTime
                    }

                detail3 :: RevisionDetail
                detail3 = RevisionDetail
                    { id               = revId3
                    , documentId       = docV2.id
                    , revision         = rev3
                    , parentRevisionId = Just revId2
                    , title            = titleV1
                    , body             = DocumentBody "line1\nline2-v1\n"
                    , format           = FormatMarkdown
                    , diff             = generateUnifiedDiff "line1\nline2-v2\n" "line1\nline2-v1\n"
                    , contentHash      = hash3
                    , createdAt        = sampleLaterUtcTime
                    }

            restoredFlagRef <- newIORef False
            let handler :: HttpRequest -> IO (Either Text HttpResponse)
                handler req
                    | req.method == MethodGet && req.url == "/api/documents/doc-mvu-rev/revisions" = do
                        wasRestored <- readIORef restoredFlagRef
                        let summaries :: [RevisionSummary]
                            summaries =
                                if wasRestored
                                    then [toRevisionSummary detail3, toRevisionSummary detail2, toRevisionSummary detail1]
                                    else [toRevisionSummary detail2, toRevisionSummary detail1]
                            res :: RevisionListResponse
                            res = RevisionListResponse
                                { revisions = summaries
                                , total     = length summaries
                                }
                        pure (Right (mkHttpResponse 200 (encodeStrict res)))
                    | req.method == MethodGet && req.url == "/api/documents/doc-mvu-rev/revisions/1" =
                        pure (Right (mkHttpResponse 200 (encodeStrict detail1)))
                    | req.method == MethodGet && req.url == "/api/documents/doc-mvu-rev/revisions/2" =
                        pure (Right (mkHttpResponse 200 (encodeStrict detail2)))
                    | req.method == MethodGet && req.url == "/api/documents/doc-mvu-rev/revisions/3" =
                        pure (Right (mkHttpResponse 200 (encodeStrict detail3)))
                    | req.method == MethodPost && req.url == "/api/documents/doc-mvu-rev/revisions/1/restore" = do
                        writeIORef restoredFlagRef True
                        pure (Right (mkHttpResponse 200 (encodeStrict docV3)))
                    | req.method == MethodPut && req.url == "/api/documents/doc-mvu-rev" =
                        pure (Right (mkHttpResponse 200 (encodeStrict docV3)))
                    | req.method == MethodGet && req.url == "/api/tags" =
                        pure (Right (mkHttpResponse 200 (encodeStrict (TagListResponse []))))
                    | req.method == MethodGet && req.url == "/api/folders" =
                        pure (Right (mkHttpResponse 200 (encodeStrict (FolderListResponse []))))
                    | otherwise =
                        pure (Left ("unexpected request: " <> showMethodUrl req))

                showMethodUrl :: HttpRequest -> Text
                showMethodUrl r = toText r.method <> " " <> r.url

            (env, reqRef, cmdRef, _, deletedDraftsRef, _) <-
                mkFullMockClientEnv handler (pure (Right [])) (pure FilePickCancelled)

            let s0 :: ClientState
                s0 = baseState
                    { documentSummaries = [toDocumentSummary docV2]
                    , totalDocuments    = 1
                    , selectedDocument  = Just docV2
                    , draft             = draftFromDocument docV2
                    , mobilePane        = PaneEditor
                    }

            -- 1. Open history panel -> loads list and auto-fetches latest revision detail (r2)
            (s1, _) <- runActionQueue env [ToggleRevisionHistory] s0
            s1.revisionHistory.isHistoryOpen `shouldBe` True
            s1.revisionHistory.totalRevisions `shouldBe` 2
            s1.revisionHistory.selectedRevision `shouldBe` Just rev2
            s1.revisionHistory.revisionDetail `shouldBe` Just detail2

            -- 2. Requesting restore on current revision (r2) is a no-op
            (s1Noop, _) <- runActionQueue env [RequestRestoreRevision rev2] s1
            s1Noop.revisionHistory.confirmRestoreRev `shouldBe` Nothing

            -- 3. Select older revision (r1) -> fetches detail1 and opens restore confirmation modal
            (s2, _) <- runActionQueue env
                [ SelectRevision initialRevisionNumber
                , SetRevisionDetailTab RevTabDiff
                , RequestRestoreRevision initialRevisionNumber
                ]
                s1
            s2.revisionHistory.selectedRevision `shouldBe` Just initialRevisionNumber
            s2.revisionHistory.revisionDetail `shouldBe` Just detail1
            s2.revisionHistory.activeTab `shouldBe` RevTabDiff
            s2.revisionHistory.confirmRestoreRev `shouldBe` Just initialRevisionNumber

            -- Verify view renders history panel, diff lines, and confirmation modal
            let htmlWithModal :: Text
                htmlWithModal =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () s2 (viewClient jaMessages s2)))
            htmlWithModal `shouldSatisfy` Txt.isInfixOf jaMessages.historyHeading
            htmlWithModal `shouldSatisfy` Txt.isInfixOf jaMessages.historyCurrentBadge
            htmlWithModal `shouldSatisfy` Txt.isInfixOf "tt-diff-add"
            htmlWithModal `shouldSatisfy` Txt.isInfixOf jaMessages.confirmRestoreRevTitle
            htmlWithModal `shouldSatisfy` Txt.isInfixOf "r2"

            -- 4. Confirm restore -> calls POST restore, updates doc to r3, resets editor, reloads list (3 items)
            (s3, _) <- runActionQueue env [ConfirmRestoreRevision initialRevisionNumber] s2
            fmap (.revision) s3.selectedDocument `shouldBe` Just rev3
            s3.draft.body `shouldBe` DocumentBody "line1\nline2-v1\n"
            s3.draft.titleInput `shouldBe` "v1 タイトル"
            s3.revisionHistory.totalRevisions `shouldBe` 3
            s3.revisionHistory.selectedRevision `shouldBe` Just rev3
            s3.revisionHistory.revisionDetail `shouldBe` Just detail3
            statusNoticeMessage s3 `shouldBe` Just jaMessages.noticeRevisionRestored

            deletedIds <- readIORef deletedDraftsRef
            deletedIds `shouldSatisfy` elem docV2.id

            let isResetSyncCmd :: EditorCommand -> Bool
                isResetSyncCmd (CmdSyncDocument payload) =
                    payload.resetHistory && payload.body == "line1\nline2-v1\n"
                isResetSyncCmd _ = False
            cmds <- readIORef cmdRef
            cmds `shouldSatisfy` any isResetSyncCmd

            reqs <- readIORef reqRef
            reqs `shouldSatisfy` any (\ r ->
                r.method == MethodPost
                    && r.url == "/api/documents/doc-mvu-rev/revisions/1/restore"
                    && maybe False (Txt.isInfixOf "\"base_revision\":2" . TxtEnc.decodeUtf8Lenient) r.body)

            -- 5. CancelRestoreRevision and RefreshRevisionHistory work cleanly, and SaveCurrentDocument auto-refreshes open history
            (s3Cancel, _) <- runActionQueue env
                [ RequestRestoreRevision initialRevisionNumber
                , CancelRestoreRevision
                , RefreshRevisionHistory
                ]
                s3
            s3Cancel.revisionHistory.confirmRestoreRev `shouldBe` Nothing

            writeIORef reqRef []
            (sSaved, _) <- runActionQueue env
                [ UpdateDraftTitle "v3 保存タイトル"
                , SaveCurrentDocument
                ]
                s3Cancel
            reqsAfterSave <- readIORef reqRef
            reqsAfterSave `shouldSatisfy` any (\ r ->
                r.method == MethodGet && r.url == "/api/documents/doc-mvu-rev/revisions")

            -- 6. Close history panel
            (s4, _) <- runActionQueue env [ToggleRevisionHistory] sSaved
            s4.revisionHistory.isHistoryOpen `shouldBe` False

        it "handles pagination (LoadMoreRevisions), 409 conflict, 401 expiry, and in-flight restore doc-switch race safely" $ do
            baseState <- mkAuthenticatedState
            doc1 <- mkSampleDocument "doc-page" "ページ文書"
            doc2 <- mkSampleDocument "doc-other" "別文書"
            rev2 <- expectRight (mkRevisionNumber 2)
            rev3 <- expectRight (mkRevisionNumber 3)
            revId1 <- expectRight (mkRevisionId "rev-pg1")
            revId2 <- expectRight (mkRevisionId "rev-pg2")
            hash1  <- expectRight (mkContentHash (Txt.replicate 64 "e"))
            hash2  <- expectRight (mkContentHash (Txt.replicate 64 "f"))
            let doc1V2 :: Document
                doc1V2 = withDocRevision rev2 doc1

                detail1 :: RevisionDetail
                detail1 = RevisionDetail
                    { id               = revId1
                    , documentId       = doc1.id
                    , revision         = initialRevisionNumber
                    , parentRevisionId = Nothing
                    , title            = doc1.title
                    , body             = DocumentBody "v1-no-nl"
                    , format           = FormatMarkdown
                    , diff             = generateUnifiedDiff "" "v1-no-nl"
                    , contentHash      = hash1
                    , createdAt        = sampleUtcTime
                    }

                detail2 :: RevisionDetail
                detail2 = RevisionDetail
                    { id               = revId2
                    , documentId       = doc1.id
                    , revision         = rev2
                    , parentRevisionId = Just revId1
                    , title            = doc1.title
                    , body             = DocumentBody "lineA\nv2"
                    , format           = FormatMarkdown
                    , diff             = generateUnifiedDiff "lineA\nv1" "lineA\nv2"
                    , contentHash      = hash2
                    , createdAt        = sampleLaterUtcTime
                    }

                page1 :: RevisionListResponse
                page1 = RevisionListResponse { revisions = [toRevisionSummary detail2], total = 2 }

                page2 :: RevisionListResponse
                page2 = RevisionListResponse { revisions = [toRevisionSummary detail1], total = 2 }

                conflictErr :: ApiError
                conflictErr = ApiError ErrConflict "base_revision mismatch" Nothing

                unauthErr :: ApiError
                unauthErr = ApiError ErrUnauthorized "session expired" Nothing

            let pageHandler :: HttpRequest -> IO (Either Text HttpResponse)
                pageHandler req
                    | req.method == MethodGet && req.url == "/api/documents/doc-page/revisions" =
                        pure (Right (mkHttpResponse 200 (encodeStrict page1)))
                    | req.method == MethodGet && req.url == "/api/documents/doc-page/revisions?offset=1" =
                        pure (Right (mkHttpResponse 200 (encodeStrict page2)))
                    | req.method == MethodGet && req.url == "/api/documents/doc-page/revisions/2" =
                        pure (Right (mkHttpResponse 200 (encodeStrict detail2)))
                    | req.method == MethodPost && req.url == "/api/documents/doc-page/revisions/1/restore" =
                        pure (Right (mkHttpResponse 409 (encodeStrict conflictErr)))
                    | otherwise =
                        pure (Right (mkHttpResponse 401 (encodeStrict unauthErr)))

            (env, _, cmdRef, _, _, _) <- mkFullMockClientEnv pageHandler (pure (Right [])) (pure FilePickCancelled)

            let s0 :: ClientState
                s0 = baseState
                    { selectedDocument = Just doc1V2
                    , draft            = draftFromDocument doc1V2
                    }

            -- Page 1 loads 1/2 revisions and renders load-more button + diff lines (ctx/del/add)
            (s1, _) <- runActionQueue env [ToggleRevisionHistory, SetRevisionDetailTab RevTabDiff] s0
            length s1.revisionHistory.revisions `shouldBe` 1
            let htmlPage1 :: Text
                htmlPage1 = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () s1 (viewClient jaMessages s1)))
            htmlPage1 `shouldSatisfy` Txt.isInfixOf "1 / 2件"
            htmlPage1 `shouldSatisfy` Txt.isInfixOf jaMessages.actionLoadMoreHistory
            htmlPage1 `shouldSatisfy` Txt.isInfixOf "tt-diff-ctx"
            htmlPage1 `shouldSatisfy` Txt.isInfixOf "tt-diff-del"
            htmlPage1 `shouldSatisfy` Txt.isInfixOf "tt-diff-add"
            htmlPage1 `shouldSatisfy` Txt.isInfixOf jaMessages.diffNoTrailingNewline

            -- LoadMoreRevisions appends page 2
            (s2, _) <- runActionQueue env [LoadMoreRevisions] s1
            length s2.revisionHistory.revisions `shouldBe` 2
            s2.revisionHistory.totalRevisions `shouldBe` 2

            -- 409 Conflict clears restoringRevisionDoc and reports conflict error
            (sConflict, _) <- runActionQueue env [ConfirmRestoreRevision initialRevisionNumber] s2
            sConflict.restoringRevisionDoc `shouldBe` Nothing
            sConflict.lastError `shouldBe` Just jaMessages.errConflictMessage

            -- In-flight restore arriving after switching to doc2 must NOT reset doc2's editor history
            writeIORef cmdRef []
            let sSwitched :: ClientState
                sSwitched = baseState
                    { selectedDocument     = Just doc2
                    , draft                = draftFromDocument doc2
                    , restoringRevisionDoc = Just doc1.id
                    }
                doc1V3 :: Document
                doc1V3 = withDocRevision rev3 doc1
            (sAfterLateRestore, _) <- runUpdateStep env (RevisionRestored baseState.authSessionSeq doc1.id (Right doc1V3)) sSwitched
            sAfterLateRestore.restoringRevisionDoc `shouldBe` Nothing
            fmap (.id) sAfterLateRestore.selectedDocument `shouldBe` Just doc2.id
            cmdsAfterLate <- readIORef cmdRef
            cmdsAfterLate `shouldBe` []

            -- 401 Unauthorized on revision detail expires session
            (s401, _) <- runActionQueue env [SelectRevision initialRevisionNumber] s2
            currentUserId s401 `shouldBe` Nothing
            s401.lastError `shouldBe` Just jaMessages.errSessionExpired

            -- Empty diff and malformed diff fallback rendering
            let detailEmptyDiff :: RevisionDetail
                detailEmptyDiff = detail2 { diff = emptyUnifiedDiff }

                detailBadDiff :: RevisionDetail
                detailBadDiff = detail2 { diff = UnifiedDiff "not-a-valid-unified-diff" }

                stEmptyDiff :: ClientState
                stEmptyDiff = s1 { revisionHistory = s1.revisionHistory { revisionDetail = Just detailEmptyDiff, activeTab = RevTabDiff } }

                stBadDiff :: ClientState
                stBadDiff = s1 { revisionHistory = s1.revisionHistory { revisionDetail = Just detailBadDiff, activeTab = RevTabDiff } }

                htmlEmptyDiff :: Text
                htmlEmptyDiff = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stEmptyDiff (viewClient jaMessages stEmptyDiff)))

                htmlBadDiff :: Text
                htmlBadDiff = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stBadDiff (viewClient jaMessages stBadDiff)))
            htmlEmptyDiff `shouldSatisfy` Txt.isInfixOf jaMessages.historyDiffEmpty
            htmlBadDiff `shouldSatisfy` Txt.isInfixOf "tt-diff-raw"

        it "shows read-only restore hint for trashed documents in revision history view" $ do
            baseState <- mkAuthenticatedState
            doc <- mkSampleDocument "doc-rev-trash" "ゴミ箱文書"
            rev2 <- expectRight (mkRevisionNumber 2)
            revId1 <- expectRight (mkRevisionId "rev-t1")
            hash1  <- expectRight (mkContentHash (Txt.replicate 64 "d"))
            let trashedDoc :: Document
                trashedDoc = withDocRevision rev2 (withDocDeletedAt (Just sampleUtcTime) doc)

                detail1 :: RevisionDetail
                detail1 = RevisionDetail
                    { id               = revId1
                    , documentId       = doc.id
                    , revision         = initialRevisionNumber
                    , parentRevisionId = Nothing
                    , title            = doc.title
                    , body             = doc.body
                    , format           = FormatMarkdown
                    , diff             = generateUnifiedDiff "" (toText doc.body)
                    , contentHash      = hash1
                    , createdAt        = sampleUtcTime
                    }

                st :: ClientState
                st = baseState
                    { selectedDocument = Just trashedDoc
                    , draft            = draftFromDocument trashedDoc
                    , revisionHistory  = emptyRevisionHistoryState
                        { isHistoryOpen    = True
                        , documentId       = Just doc.id
                        , revisions        = [toRevisionSummary detail1]
                        , totalRevisions   = 1
                        , selectedRevision = Just initialRevisionNumber
                        , revisionDetail   = Just detail1
                        }
                    }

                htmlText :: Text
                htmlText =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () st (viewClient jaMessages st)))
            htmlText `shouldSatisfy` Txt.isInfixOf jaMessages.historyTrashedRestoreHint
            htmlText `shouldSatisfy` (not . Txt.isInfixOf jaMessages.actionRestoreRevision)

    describe "M5 Phase 2: Bundled extension registry, enable/disable UI, and command execution" $ do
        it "toggles extensions panel mutually exclusively with revision history and toggles enabled state" $ do
            baseState <- mkAuthenticatedState
            doc <- mkSampleDocument "doc-ext-mvu" "拡張検証"
            (env, _, _, _, _, _) <- mkFullMockClientEnv (\ _ -> pure (Left "no-http")) (pure (Right [])) (pure FilePickCancelled)
            let s0 :: ClientState
                s0 = baseState
                    { selectedDocument = Just doc
                    , draft            = withDraftBody (DocumentBody "#見出し\n* 項目\nＴａｍａ　１２３\n") (draftFromDocument doc)
                    , revisionHistory  = emptyRevisionHistoryState { isHistoryOpen = True, documentId = Just doc.id }
                    }
            -- Opening extensions panel closes revision history panel
            (sOpen, _) <- runActionQueue env [ToggleExtensionsPanel] s0
            sOpen.extensionsPanelOpen `shouldBe` True
            sOpen.revisionHistory.isHistoryOpen `shouldBe` False

            -- Disabled opt-in extension (text-transform) is rejected before execution
            (sRejected, _) <- runActionQueue env [RunExtensionCommand (ExtensionId "text-transform") (CommandId "normalize-fullwidth-alnum")] sOpen
            sRejected.lastError `shouldBe` Just jaMessages.errExtensionNotEnabled
            sRejected.draft.body `shouldBe` sOpen.draft.body

            -- Enabling text-transform allows running its commands and updates view/status bar
            (sEnabled, _) <- runActionQueue env [ToggleExtensionEnabled (ExtensionId "text-transform")] sRejected
            Set.member (ExtensionId "text-transform") sEnabled.enabledExtensions `shouldBe` True

            let htmlPanel :: Text
                htmlPanel = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sEnabled (viewClient jaMessages sEnabled)))
            htmlPanel `shouldSatisfy` Txt.isInfixOf jaMessages.extensionsPanelHeading
            htmlPanel `shouldSatisfy` Txt.isInfixOf "4 / 4件"
            htmlPanel `shouldSatisfy` Txt.isInfixOf jaMessages.extensionsMarkdownOnly
            htmlPanel `shouldSatisfy` Txt.isInfixOf "行をソート"

            -- Closing extensions panel
            (sClosed, _) <- runActionQueue env [ToggleExtensionsPanel] sEnabled
            sClosed.extensionsPanelOpen `shouldBe` False

        it "executes markdown formatter, TOC generator, and text transform commands with sync/draft side effects and error handling" $ do
            baseState <- mkAuthenticatedState
            doc <- mkSampleDocument "doc-ext-run" "整形検証"
            (env, _, cmdRef, savedDraftsRef, _, _) <- mkFullMockClientEnv (\ _ -> pure (Left "no-http")) (pure (Right [])) (pure FilePickCancelled)
            let s0 :: ClientState
                s0 = baseState
                    { selectedDocument  = Just doc
                    , draft             = withDraftBody (DocumentBody "#   見出し   \n* 項目\nＴａｍａ　１２３\n") (draftFromDocument doc)
                    , enabledExtensions = Set.insert (ExtensionId "text-transform") baseState.enabledExtensions
                    }
            (s1, _) <- runActionQueue env
                [ RunExtensionCommand (ExtensionId "markdown-formatter") (CommandId "format-markdown")
                , RunExtensionCommand (ExtensionId "text-transform") (CommandId "normalize-fullwidth-alnum")
                ]
                s0
            s1.draft.body `shouldBe` DocumentBody "# 見出し\n- 項目\nTama 123\n"
            s1.lastError `shouldBe` Nothing
            statusNoticeMessage s1 `shouldBe` Just "全角英数字を半角へ統一しました。"
            cmds <- readIORef cmdRef
            cmds `shouldSatisfy` (not . null)
            savedDrafts <- readIORef savedDraftsRef
            savedDrafts `shouldSatisfy` (not . null)

            -- Plain text format blocks markdownOnly command with localized error
            let sPlain :: ClientState
                sPlain = s1 { draft = withDraftFormat FormatPlainText s1.draft }
            (sFmtErr, _) <- runActionQueue env [RunExtensionCommand (ExtensionId "markdown-formatter") (CommandId "format-markdown")] sPlain
            sFmtErr.lastError `shouldBe` Just jaMessages.errExtensionUnsupportedFmt

            -- ExtensionCommandFailed (insert-toc without headings) surfaces localized error
            let sNoHeadings :: ClientState
                sNoHeadings = s1 { draft = withDraftBody (DocumentBody "見出しなし") s1.draft }
            (sTocErr, _) <- runActionQueue env [RunExtensionCommand (ExtensionId "markdown-formatter") (CommandId "insert-toc")] sNoHeadings
            sTocErr.lastError `shouldSatisfy` maybe False (Txt.isPrefixOf jaMessages.errExtensionFailedPrefix)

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
                        pure (Right (mkHttpResponse 200 (encodeStrict (RevisionListResponse [] 0))))
                    | req.method == MethodGet && req.url == "/api/documents?status=trashed" =
                        pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [] 0))))
                    | otherwise =
                        pure (Left "unexpected")
            (env, _, cmdRef, savedDraftsRef, _, _) <- mkFullMockClientEnv handler (pure (Right [])) (pure FilePickCancelled)

            let sOpen :: ClientState
                sOpen = baseState
                    { selectedDocument    = Just doc1
                    , draft               = draftFromDocument doc1
                    , extensionsPanelOpen = True
                    , enabledExtensions   = Set.insert (ExtensionId "text-transform") baseState.enabledExtensions
                    }

            -- Reverse mutual exclusion: opening revision history closes extensions panel
            (sRevOpen, _) <- runActionQueue env [ToggleRevisionHistory] sOpen
            sRevOpen.revisionHistory.isHistoryOpen `shouldBe` True
            sRevOpen.extensionsPanelOpen `shouldBe` False

            -- Unknown extension ID does not pollute enabledExtensions
            (sUnknownToggle, _) <- runActionQueue env [ToggleExtensionEnabled (ExtensionId "unknown-ext")] sOpen
            sUnknownToggle.enabledExtensions `shouldBe` sOpen.enabledExtensions

            -- Document load / create / soft-delete / permanent-delete / status switch close extensionsPanelOpen
            let sAfterLoad :: ClientState
                sAfterLoad = applyDocumentLoaded jaMessages doc2.id (Right doc2) (sOpen { openingDocumentId = Just doc2.id })

                sAfterCreate :: ClientState
                sAfterCreate = applyDocumentCreated jaMessages (Right doc2) sOpen

                sAfterSoftDel :: ClientState
                sAfterSoftDel = applyDocumentSoftDeleted jaMessages doc1.id (Right (withDocDeletedAt (Just sampleUtcTime) doc1)) sOpen

                sAfterPermDel :: ClientState
                sAfterPermDel = applyDocumentPermanentlyDeleted jaMessages doc1.id (Right ()) sOpen

                sExpired :: ClientState
                sExpired = applySessionExpired jaMessages sOpen
            sAfterLoad.extensionsPanelOpen `shouldBe` False
            sAfterCreate.extensionsPanelOpen `shouldBe` False
            sAfterSoftDel.extensionsPanelOpen `shouldBe` False
            sAfterPermDel.extensionsPanelOpen `shouldBe` False
            sExpired.extensionsPanelOpen `shouldBe` False
            Set.size sExpired.enabledExtensions `shouldBe` 3

            (sSwitchedTab, _) <- runActionQueue env [RequestStatusFilter StatusTrashed] sOpen
            sSwitchedTab.extensionsPanelOpen `shouldBe` False

            -- Safety guards: trashed, saving, mutating, restoring, and Nothing selectedDocument block RunExtensionCommand
            let runTrimCmd :: ClientAction
                runTrimCmd = RunExtensionCommand (ExtensionId "trim-trailing-spaces") (CommandId "trim")

                blockedStates :: [ClientState]
                blockedStates =
                    [ sOpen { selectedDocument = Just (withDocDeletedAt (Just sampleUtcTime) doc1) }
                    , sOpen { savingDocument = Just (doc1.id, sOpen.draft) }
                    , sOpen { mutatingDocumentId = Just doc1.id }
                    , sOpen { restoringRevisionDoc = Just doc1.id }
                    , sOpen { selectedDocument = Nothing }
                    ]
            mapM_ (\ st -> do
                writeIORef cmdRef []
                writeIORef savedDraftsRef []
                (after, _) <- runActionQueue env [runTrimCmd] st
                after.draft.body `shouldBe` st.draft.body
                readIORef cmdRef >>= (`shouldBe` [])
                readIORef savedDraftsRef >>= (`shouldBe` [])
                ) blockedStates

            -- View: open extensions panel keeps CodeMirror mounted, plain_text hides MD quick action, trashed shows hint
            let htmlOpen :: Text
                htmlOpen = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sOpen (viewClient jaMessages sOpen)))

                sPlain :: ClientState
                sPlain = sOpen { draft = withDraftFormat FormatPlainText sOpen.draft, extensionsPanelOpen = False }

                htmlPlain :: Text
                htmlPlain = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sPlain (viewClient jaMessages sPlain)))

                sTrashed :: ClientState
                sTrashed = sOpen { selectedDocument = Just (withDocDeletedAt (Just sampleUtcTime) doc1) }

                htmlTrashed :: Text
                htmlTrashed = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sTrashed (viewClient jaMessages sTrashed)))
            htmlOpen `shouldSatisfy` Txt.isInfixOf "tt-extensions-open"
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
            formatExtensionError jaMessages (ExtensionCommandFailed "boom")
                `shouldBe` (jaMessages.errExtensionFailedPrefix <> " (boom)")

    describe "TamaTsuzura.Client.OfflineSync pure logic and MVU offline sync orchestration" $ do
        it "round-trips CachedDocument, PendingSyncSave, and SyncConflict JSON and preserves baseRevision on enqueue" $ do
            uid <- mkSampleUserId "user-alice"
            doc <- mkSampleDocument "doc-off-1" "オフラインメモ"
            let rev1 :: RevisionNumber
                rev1 = initialRevisionNumber

                rev2 :: RevisionNumber
                rev2 = nextRevisionNumber rev1

                cached :: CachedDocument
                cached = CachedDocument
                    { ownerId  = uid
                    , document = doc
                    , cachedAt = sampleUtcTime
                    }

                pending1 :: PendingSyncSave
                pending1 = PendingSyncSave
                    { docId         = doc.id
                    , ownerId       = uid
                    , title         = doc.title
                    , body          = DocumentBody "オフライン編集1"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , baseRevision  = rev1
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleUtcTime
                    }

                pending2 :: PendingSyncSave
                pending2 = PendingSyncSave
                    { docId         = pending1.docId
                    , ownerId       = pending1.ownerId
                    , title         = pending1.title
                    , body          = DocumentBody "オフライン編集2"
                    , format        = pending1.format
                    , folder        = pending1.folder
                    , tags          = pending1.tags
                    , baseRevision  = rev2
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleLaterUtcTime
                    }

                conflict :: SyncConflict
                conflict = SyncConflict
                    { docId      = doc.id
                    , ownerId    = uid
                    , localSave  = pending1
                    , detectedAt = sampleLaterUtcTime
                    , reason     = jaMessages.errSyncConflictReason
                    , kind       = ConflictRevisionMismatch
                    }

            decodeCachedDocumentListJson ("{\"ok\":true,\"items\":[" <> encodeCachedDocumentJson cached <> "]}")
                `shouldBe` Right [cached]
            decodePendingSyncSaveListJson ("{\"ok\":true,\"items\":[" <> encodePendingSyncSaveJson pending1 <> "]}")
                `shouldBe` Right [pending1]
            decodeSyncConflictListJson ("{\"ok\":true,\"items\":[" <> encodeSyncConflictJson conflict <> "]}")
                `shouldBe` Right [conflict]

            -- Re-enqueuing the same docId updates content while preserving the original baseRevision
            let queued :: Map.Map DocumentId PendingSyncSave
                queued = enqueuePendingSave pending2 (enqueuePendingSave pending1 Map.empty)
            fmap (.body) (Map.lookup doc.id queued) `shouldBe` Just (DocumentBody "オフライン編集2")
            fmap (.baseRevision) (Map.lookup doc.id queued) `shouldBe` Just rev1
            nextPendingSyncSave queued `shouldBe` Map.lookup doc.id queued

            -- buildSyncUpdateRequest attaches base_revision for optimistic concurrency
            let updReq :: UpdateDocumentRequest
                updReq = buildSyncUpdateRequest pending1
            updReq.baseRevision `shouldBe` Just rev1

            -- buildConflictRecoveryRequest appends suffix safely
            recReq <- expectRight (buildConflictRecoveryRequest jaMessages.conflictTitleSuffix conflict)
            toText recReq.title `shouldBe` "オフラインメモ (競合退避)"
            recReq.body `shouldBe` DocumentBody "オフライン編集1"

            -- computeSyncStatus prioritizes conflict > syncing > pending > idle
            computeSyncStatus Nothing Map.empty Map.empty `shouldBe` SyncIdle
            computeSyncStatus Nothing queued Map.empty `shouldBe` SyncPending 1
            computeSyncStatus (Just doc.id) queued Map.empty `shouldBe` SyncSyncing 1
            computeSyncStatus (Just doc.id) queued (Map.singleton doc.id conflict) `shouldBe` SyncConflictDetected 1

        it "filters cached documents by owner, status, folder, tag, and search query" $ do
            aliceId <- mkSampleUserId "user-alice"
            bobId   <- mkSampleUserId "user-bob"
            workFp  <- expectRight (mkFolderPath "work")
            subFp   <- expectRight (mkFolderPath "work/notes")
            tagImp  <- expectRight (mkTag "重要")
            docA    <- mkSampleDocument "doc-cache-a" "仕事メモ"
            docB    <- mkSampleDocument "doc-cache-b" "他ユーザー文書"
            let docAFull :: Document
                docAFull = Document
                    { id        = docA.id
                    , title     = docA.title
                    , body      = DocumentBody "オフライン検索対象キーワード"
                    , format    = docA.format
                    , folder    = Just subFp
                    , tags      = expectPureTagSet tagImp
                    , revision  = docA.revision
                    , createdAt = docA.createdAt
                    , updatedAt = sampleLaterUtcTime
                    , deletedAt = docA.deletedAt
                    }

                cachedItems :: [CachedDocument]
                cachedItems =
                    [ CachedDocument aliceId docAFull sampleLaterUtcTime
                    , CachedDocument bobId docB sampleUtcTime
                    ]
            map (.id) (filterCachedDocuments aliceId StatusActive "検索対象" (Just tagImp) (Just workFp) True cachedItems)
                `shouldBe` [docA.id]
            filterCachedDocuments aliceId StatusActive "" Nothing (Just workFp) False cachedItems
                `shouldBe` []
            map (.id) (filterCachedDocuments bobId StatusActive "" Nothing Nothing True cachedItems)
                `shouldBe` [docB.id]

        it "queues saves while offline, serves cached docs offline, and auto-syncs on reconnect" $ do
            doc <- mkSampleDocument "doc-sync-ok" "同期テスト"
            let syncedDoc :: Document
                syncedDoc = Document
                    { id        = doc.id
                    , title     = doc.title
                    , body      = DocumentBody "オフライン追記内容"
                    , format    = doc.format
                    , folder    = doc.folder
                    , tags      = doc.tags
                    , revision  = nextRevisionNumber doc.revision
                    , createdAt = doc.createdAt
                    , updatedAt = sampleLaterUtcTime
                    , deletedAt = doc.deletedAt
                    }
            authBase <- mkAuthenticatedState
            putPendingRef  <- newIORef []
            delPendingRef  <- newIORef []
            putCachedRef   <- newIORef []
            (baseEnv, reqRef, _) <- mkMockClientEnv $ \ req ->
                if req.method == MethodPut && req.url == "/api/documents/doc-sync-ok"
                    then pure (Right (mkHttpResponse 200 (encodeStrict syncedDoc)))
                    else if req.url == "/api/health"
                        then pure (Right (mkHttpResponse 200 "{\"status\":\"ok\"}"))
                        else if req.method == MethodGet && Txt.isPrefixOf "/api/documents" req.url
                            then pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [toDocumentSummary syncedDoc] 1))))
                            else if req.url == "/api/tags"
                                then pure (Right (mkHttpResponse 200 "{\"tags\":[]}"))
                                else if req.url == "/api/folders"
                                    then pure (Right (mkHttpResponse 200 "{\"folders\":[]}"))
                                    else pure (Left "unexpected request")
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { putPendingSave    = \ ps  -> modifyIORef' putPendingRef (\ xs -> xs <> [ps]) >> pure (Right ())
                        , deletePendingSave = \ _ did -> modifyIORef' delPendingRef (\ xs -> xs <> [did])
                        , putCachedDocument = \ cd  -> modifyIORef' putCachedRef (\ xs -> xs <> [cd]) >> pure (Right ())
                        }
                    }

                offlineState :: ClientState
                offlineState = authBase
                    { networkStatus    = NetworkOffline
                    , selectedDocument = Just doc
                    , draft            = withDraftBody (DocumentBody "オフライン追記内容") (draftFromDocument doc)
                    }

            -- 1. Save while offline enqueues without making HTTP requests
            (sQueued, actsOffline) <- runUpdateStep env SaveCurrentDocument offlineState
            actsOffline `shouldBe` [PendingSavePersisted authBase.authSessionSeq doc.id sampleLaterUtcTime (Right ()) (Right ())]
            readIORef reqRef >>= (`shouldBe` [])
            Map.member doc.id sQueued.pendingSaves `shouldBe` True
            fmap (.revision) sQueued.selectedDocument `shouldBe` Just doc.revision
            fmap (.body) sQueued.selectedDocument `shouldBe` Just (DocumentBody "オフライン追記内容")
            statusNoticeMessage sQueued `shouldBe` Just jaMessages.noticeSavedOffline
            readIORef putPendingRef >>= (\ xs -> length xs `shouldBe` 1)
            readIORef putCachedRef >>= (\ xs -> length xs `shouldBe` 1)

            -- 2. Opening a cached document while offline succeeds from local cache without HTTP
            let closedOffline :: ClientState
                closedOffline = sQueued { selectedDocument = Nothing, draft = emptyEditorDraft }
            (sReopened, actsReopen) <- runUpdateStep env (RequestOpenDocument doc.id) closedOffline
            actsReopen `shouldBe` []
            fmap (.body) sReopened.selectedDocument `shouldBe` Just (DocumentBody "オフライン追記内容")
            statusNoticeMessage sReopened `shouldBe` Just jaMessages.noticeOpenedFromCache

            -- 3. Reconnecting triggers automatic sync with base_revision and clears queue
            (sSynced, _) <- runActionQueue env [NetworkStatusChanged NetworkOnline] sQueued
            sSynced.networkStatus `shouldBe` NetworkOnline
            sSynced.pendingSaves `shouldBe` Map.empty
            sSynced.syncConflicts `shouldBe` Map.empty
            fmap (.revision) sSynced.selectedDocument `shouldBe` Just (nextRevisionNumber doc.revision)
            readIORef delPendingRef >>= (`shouldBe` [doc.id])
            reqs <- readIORef reqRef
            let putReqs :: [HttpRequest]
                putReqs = filter (\ r -> r.method == MethodPut) reqs
            length putReqs `shouldBe` 1
            case putReqs of
                [putReq] -> case putReq.body of
                    Just rawBody -> case Aeson.eitherDecodeStrict' rawBody :: Either String UpdateDocumentRequest of
                        Right decoded -> decoded.baseRevision `shouldBe` Just doc.revision
                        Left err      -> expectationFailure ("Failed to decode PUT body: " <> err)
                    Nothing -> expectationFailure "Expected JSON body on sync PUT"
                _ -> expectationFailure "Expected exactly one PUT request"

        it "stashes 409 sync conflict safely without overwriting server and allows recovery as new document" $ do
            doc <- mkSampleDocument "doc-sync-conflict" "競合文書"
            recoveredDoc <- mkSampleDocument "doc-sync-recovered" "競合文書 (競合退避)"
            authBase <- mkAuthenticatedState
            putConflictRef <- newIORef []
            delConflictRef <- newIORef []
            (baseEnv, _, _) <- mkMockClientEnv $ \ req ->
                if req.method == MethodPut && req.url == "/api/documents/doc-sync-conflict"
                    then pure (Right (mkHttpResponse 409 "{\"error\":\"conflict\",\"message\":\"revision mismatch\"}"))
                    else if req.method == MethodPost && req.url == "/api/documents"
                        then pure (Right (mkHttpResponse 201 (encodeStrict recoveredDoc)))
                        else if req.url == "/api/health"
                            then pure (Right (mkHttpResponse 200 "{\"status\":\"ok\"}"))
                            else if req.url == "/api/tags"
                                then pure (Right (mkHttpResponse 200 "{\"tags\":[]}"))
                                else if req.url == "/api/folders"
                                    then pure (Right (mkHttpResponse 200 "{\"folders\":[]}"))
                                    else pure (Left "unexpected request")
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { putSyncConflict    = \ sc  -> modifyIORef' putConflictRef (\ xs -> xs <> [sc]) >> pure (Right ())
                        , deleteSyncConflict = \ _ did -> modifyIORef' delConflictRef (\ xs -> xs <> [did])
                        }
                    }

                offlineState :: ClientState
                offlineState = authBase
                    { networkStatus    = NetworkOffline
                    , selectedDocument = Just doc
                    , draft            = withDraftBody (DocumentBody "ローカル競合本文") (draftFromDocument doc)
                    }

            -- Queue offline save, then reconnect into a 409 conflict
            (sQueued, _) <- runUpdateStep env SaveCurrentDocument offlineState
            (sConflicted, _) <- runActionQueue env [NetworkStatusChanged NetworkOnline] sQueued
            sConflicted.pendingSaves `shouldBe` Map.empty
            Map.member doc.id sConflicted.syncConflicts `shouldBe` True
            readIORef putConflictRef >>= (\ xs -> length xs `shouldBe` 1)

            -- Recover conflict as a new document clears the conflict record
            (sRecovered, _) <- runActionQueue env [RecoverConflictAsNewDocument doc.id] sConflicted
            sRecovered.syncConflicts `shouldBe` Map.empty
            fmap (.id) sRecovered.selectedDocument `shouldBe` Just recoveredDoc.id
            statusNoticeMessage sRecovered `shouldBe` Just jaMessages.noticeConflictRecovered
            readIORef delConflictRef >>= (`shouldBe` [doc.id])

        it "isolates offline cache, pending saves, and sync conflicts across users" $ do
            aliceId <- mkSampleUserId "user-alice"
            bobId   <- mkSampleUserId "user-bob"
            docA    <- mkSampleDocument "doc-iso-a" "Alice文書"
            docB    <- mkSampleDocument "doc-iso-b" "Bob文書"
            authAlice <- mkAuthenticatedState
            let cachedAll :: [CachedDocument]
                cachedAll =
                    [ CachedDocument aliceId docA sampleUtcTime
                    , CachedDocument bobId docB sampleUtcTime
                    ]

                pendingAll :: [PendingSyncSave]
                pendingAll =
                    [ PendingSyncSave docA.id aliceId docA.title docA.body docA.format Nothing emptyTagSet initialRevisionNumber Nothing Nothing False sampleUtcTime
                    , PendingSyncSave docB.id bobId docB.title docB.body docB.format Nothing emptyTagSet initialRevisionNumber Nothing Nothing False sampleUtcTime
                    ]

                loaded :: ClientState
                loaded = applyOfflineStoreLoaded (Right cachedAll) (Right pendingAll) (Right []) authAlice
            Map.keys loaded.cachedDocuments `shouldBe` [docA.id]
            Map.keys loaded.pendingSaves `shouldBe` [docA.id]

            -- NetworkStatusChanged updates state cleanly
            (applyNetworkStatusChanged NetworkOffline loaded).networkStatus `shouldBe` NetworkOffline

        it "round-trips CachedAuthProfile JSON, generates local IDs, and preserves isLocalCreate on enqueue" $ do
            session <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            let cap :: CachedAuthProfile
                cap = CachedAuthProfile
                    { user             = session.user
                    , cachedAt         = sampleUtcTime
                    , sessionExpiresAt = Just (addUTCTime 3600 sampleUtcTime)
                    }
            decodeCachedAuthProfileJson ("{\"ok\":true,\"profile\":" <> encodeCachedAuthProfileJson cap <> "}")
                `shouldBe` Right (Just cap)
            decodeCachedAuthProfileJson "{\"ok\":true,\"profile\":null}"
                `shouldBe` Right Nothing

            localId <- expectRight (mkLocalDocumentId sampleUtcTime 1)
            isLocalDocumentId localId `shouldBe` True

            doc <- mkSampleDocument "doc-server-normal" "通常文書"
            isLocalDocumentId doc.id `shouldBe` False

            let pCreate :: PendingSyncSave
                pCreate = PendingSyncSave
                    { docId         = localId
                    , ownerId       = session.user.id
                    , title         = doc.title
                    , body          = DocumentBody "初稿"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , baseRevision  = initialRevisionNumber
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = True
                    , queuedAt      = sampleUtcTime
                    }

                pFollowUp :: PendingSyncSave
                pFollowUp = PendingSyncSave
                    { docId         = pCreate.docId
                    , ownerId       = pCreate.ownerId
                    , title         = pCreate.title
                    , body          = DocumentBody "追記後"
                    , format        = pCreate.format
                    , folder        = pCreate.folder
                    , tags          = pCreate.tags
                    , baseRevision  = pCreate.baseRevision
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleLaterUtcTime
                    }

                queued :: Map.Map DocumentId PendingSyncSave
                queued = enqueuePendingSave pFollowUp (enqueuePendingSave pCreate Map.empty)
            fmap (.isLocalCreate) (Map.lookup localId queued) `shouldBe` Just True
            fmap (.body) (Map.lookup localId queued) `shouldBe` Just (DocumentBody "追記後")
            (buildSyncCreateRequest pCreate).body `shouldBe` DocumentBody "初稿"

        it "restores offline auth profile on network error, clears it on 401, and revalidates seamlessly on reconnect" $ do
            session <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            doc <- mkSampleDocument "doc-cached-boot" "キャッシュ済み文書"
            onlineRef <- newIORef False
            authClearedRef <- newIORef False
            let cachedProfile :: CachedAuthProfile
                cachedProfile = CachedAuthProfile session.user sampleUtcTime Nothing

                cachedDoc :: CachedDocument
                cachedDoc = CachedDocument session.user.id doc sampleUtcTime

            (baseEnv, _, _) <- mkMockClientEnv $ \ httpReq -> do
                isOn <- readIORef onlineRef
                case (httpReq.method, httpReq.url) of
                    (MethodGet, "/api/health")
                        | isOn      -> pure (Right (mkHttpResponse 200 "{\"status\":\"ok\",\"version\":\"0.1.0\"}"))
                        | otherwise -> pure (Left "offline")
                    (MethodGet, "/api/auth/me")
                        | isOn      -> pure (Right (mkHttpResponse 200 (encodeStrict session)))
                        | otherwise -> pure (Left "offline")
                    (MethodGet, url)
                        | isOn && "/api/documents" `Txt.isPrefixOf` url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [toDocumentSummary doc] 1))))
                        | isOn && url == "/api/tags" ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (TagListResponse []))))
                        | isOn && url == "/api/folders" ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (FolderListResponse []))))
                        | otherwise -> pure (Left "offline")
                    _ -> pure (Left "unexpected")

            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { loadCachedAuthProfile       = pure (Right (Just cachedProfile))
                        , deleteCachedAuthProfile     = writeIORef authClearedRef True
                        , listCachedDocuments         = pure (Right [cachedDoc])
                        , listCachedDocumentSummaries = pure (Right [toCachedDocumentSummary cachedDoc])
                        , getCachedDocument           = \ _ did -> pure (Right (if did == cachedDoc.document.id then Just cachedDoc else Nothing))
                        , isBrowserOnline             = readIORef onlineRef
                        }
                    }

            -- 1. Offline boot restores AuthOfflineCached and displays cached documents
            (sBoot, _) <- runActionQueue env [Initialize] (initialClientState [])
            sBoot.authState `shouldBe` AuthOfflineCached session.user
            sBoot.isServingOfflineCache `shouldBe` True
            map (.id) sBoot.documentSummaries `shouldBe` [doc.id]

            -- 2. Reconnecting online revalidates via GET /api/auth/me and upgrades to AuthAuthenticated
            writeIORef onlineRef True
            (sOnline, _) <- runActionQueue env [NetworkStatusChanged NetworkOnline] sBoot
            sOnline.authState `shouldBe` AuthAuthenticated session
            sOnline.networkStatus `shouldBe` NetworkOnline
            readIORef authClearedRef `shouldReturn` False

            -- 3. HTTP 401 on boot clears cached auth profile and stays unauthenticated
            (env401Base, _, _) <- mkMockClientEnv $ \ httpReq ->
                case (httpReq.method, httpReq.url) of
                    (MethodGet, "/api/auth/me") -> pure (Right (mkHttpResponse 401 "{\"error\":\"unauthorized\",\"message\":\"expired\"}"))
                    (MethodGet, "/api/health")  -> pure (Right (mkHttpResponse 200 "{\"status\":\"ok\",\"version\":\"0.1.0\"}"))
                    _                           -> pure (Left "unexpected")
            let env401 :: ClientEnv
                env401 = env401Base
                    { offlineStore = noopOfflineStore
                        { loadCachedAuthProfile   = pure (Right (Just cachedProfile))
                        , deleteCachedAuthProfile = writeIORef authClearedRef True
                        }
                    }
            (s401, _) <- runActionQueue env401 [Initialize] (initialClientState [])
            case s401.authState of
                AuthUnauthenticated{} -> pure ()
                other                 -> expectationFailure ("Expected AuthUnauthenticated on 401, got: " <> show other)
            readIORef authClearedRef `shouldReturn` True

        it "creates local documents offline, edits them, and reconciles IDs on online sync" $ do
            serverDoc <- mkSampleDocument "doc-server-assigned" "オフライン作成タイトル"
            let serverDocWithBody :: Document
                serverDocWithBody = withDocBody (DocumentBody "オフライン本文") serverDoc

            createCountRef <- newIORef (0 :: Int)
            deletedPendingRef <- newIORef []
            deletedCachedRef <- newIORef []
            (baseEnv, _, _) <- mkMockClientEnv $ \ httpReq ->
                case (httpReq.method, httpReq.url) of
                    (MethodGet, "/api/health") ->
                        pure (Right (mkHttpResponse 200 "{\"status\":\"ok\",\"version\":\"0.1.0\"}"))
                    (MethodPost, "/api/documents") -> do
                        modifyIORef' createCountRef (+ 1)
                        pure (Right (mkHttpResponse 201 (encodeStrict serverDocWithBody)))
                    (MethodGet, url)
                        | "/api/documents" `Txt.isPrefixOf` url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [toDocumentSummary serverDocWithBody] 1))))
                        | url == "/api/tags" ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (TagListResponse []))))
                        | url == "/api/folders" ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (FolderListResponse []))))
                        | otherwise -> pure (Left "unexpected")
                    _ -> pure (Left "unexpected")

            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { deletePendingSave    = \ _ did -> modifyIORef' deletedPendingRef (did :)
                        , deleteCachedDocument = \ _ did -> modifyIORef' deletedCachedRef (did :)
                        }
                    }

            authOffline <- (\ s -> s { networkStatus = NetworkOffline }) <$> mkAuthenticatedState

            -- Create offline -> generates local- ID and queues create
            (sCreated, _) <- runActionQueue env [RequestCreateDocument] authOffline
            localId <- case sCreated.selectedDocument of
                Just d -> do
                    isLocalDocumentId d.id `shouldBe` True
                    pure d.id
                Nothing -> do
                    expectationFailure "Expected locally created document to be selected"
                    expectRight (mkDocumentId "fallback")
            Map.member localId sCreated.cachedDocuments `shouldBe` True
            fmap (.isLocalCreate) (Map.lookup localId sCreated.pendingSaves) `shouldBe` Just True

            -- Edit and save offline -> updates pending item while preserving isLocalCreate = True
            (sEdited, _) <- runActionQueue env
                [ UpdateDraftTitle "オフライン作成タイトル"
                , EditorEventReceived (EvtBodyChanged "オフライン本文" emptyEditorStats Nothing Nothing)
                , SaveCurrentDocument
                ]
                sCreated
            fmap (.isLocalCreate) (Map.lookup localId sEdited.pendingSaves) `shouldBe` Just True
            fmap (.body) (Map.lookup localId sEdited.pendingSaves) `shouldBe` Just (DocumentBody "オフライン本文")

            -- Go online -> POST /api/documents once, reconciles localId -> serverDocWithBody.id
            (sSynced, _) <- runActionQueue env [NetworkStatusChanged NetworkOnline] sEdited
            readIORef createCountRef `shouldReturn` 1
            fmap (.id) sSynced.selectedDocument `shouldBe` Just serverDocWithBody.id
            Map.null sSynced.pendingSaves `shouldBe` True
            Map.member localId sSynced.cachedDocuments `shouldBe` False
            Map.member serverDocWithBody.id sSynced.cachedDocuments `shouldBe` True
            delPending <- readIORef deletedPendingRef
            delCached <- readIORef deletedCachedRef
            (localId `elem` delPending) `shouldBe` True
            (localId `elem` delCached) `shouldBe` True

            -- Soft-deleting an unsynced local document prompts confirmation and then discards it locally without server calls
            (sLocal2, _) <- runActionQueue env [RequestCreateDocument] authOffline
            localId2 <- case sLocal2.selectedDocument of
                Just d  -> pure d.id
                Nothing -> expectationFailure "Expected second local doc" >> expectRight (mkDocumentId "fallback2")
            (sConfirmLocal, _) <- runActionQueue env [SoftDeleteDocument localId2] sLocal2
            sConfirmLocal.confirmSoftDelete `shouldBe` Just localId2
            (sDiscarded, _) <- runActionQueue env [ConfirmSoftDeleteDocument localId2] sConfirmLocal
            sDiscarded.selectedDocument `shouldBe` Nothing
            Map.member localId2 sDiscarded.pendingSaves `shouldBe` False
            Map.member localId2 sDiscarded.cachedDocuments `shouldBe` False

        it "decodes legacy PendingSyncSave JSON without isLocalCreate, preserves non-selected local drafts on sync, and handles offline auth edge cases" $ do
            -- 1. Legacy JSON without isLocalCreate defaults to False
            uid <- mkSampleUserId "user-alice"
            doc <- mkSampleDocument "doc-legacy-1" "レガシー"
            let legacyJson :: Text
                legacyJson =
                    "{\"ok\":true,\"items\":[{\"docId\":\"doc-legacy-1\",\"ownerId\":\"user-alice\","
                        <> "\"title\":\"レガシー\",\"body\":\"本文\",\"format\":\"markdown\","
                        <> "\"folder\":null,\"tags\":[],\"baseRevision\":1,"
                        <> "\"queuedAt\":\"2026-11-20T09:30:00Z\"}]}"
            decodedLegacy <- expectRight (decodePendingSyncSaveListJson legacyJson)
            map (.isLocalCreate) decodedLegacy `shouldBe` [False]

            -- 2. Offline boot with stored draft auto-restores draft and ignores late HealthChecked network error
            aliceSession <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            bobSession   <- mkSampleAuthSession "user-bob"   "bob"   (Just "ボブ")
            let cachedAlice :: CachedAuthProfile
                cachedAlice = CachedAuthProfile aliceSession.user sampleUtcTime Nothing

                cachedDoc :: CachedDocument
                cachedDoc = CachedDocument uid doc sampleUtcTime

                storedDraft :: StoredDraft
                storedDraft = StoredDraft
                    { docId         = doc.id
                    , ownerId       = Just uid
                    , titleInput    = "復元タイトル"
                    , body          = DocumentBody "未保存ドラフト本文"
                    , format        = FormatMarkdown
                    , folderInput   = ""
                    , tagsInput     = ""
                    , baseUpdatedAt = doc.updatedAt
                    , savedAt       = sampleLaterUtcTime
                    }
            (envOffBase, _, cmdRefOff, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Left "offline"))
                (pure (Right [storedDraft]))
                (pure FilePickCancelled)
            let envOff :: ClientEnv
                envOff = envOffBase
                    { offlineStore = noopOfflineStore
                        { loadCachedAuthProfile       = pure (Right (Just cachedAlice))
                        , listCachedDocuments         = pure (Right [cachedDoc])
                        , listCachedDocumentSummaries = pure (Right [toCachedDocumentSummary cachedDoc])
                        , getCachedDocument           = \ _ did -> pure (Right (if did == cachedDoc.document.id then Just cachedDoc else Nothing))
                        , isBrowserOnline             = pure False
                        }
                    }
            (sOffBoot, _) <- runActionQueue envOff [Initialize] (initialClientState [])
            fmap (.id) sOffBoot.selectedDocument `shouldBe` Just doc.id
            sOffBoot.draft.body `shouldBe` DocumentBody "未保存ドラフト本文"
            sOffBoot.lastError `shouldBe` Nothing

            -- Manual RefreshAll failure in AuthOfflineCached reports error to user
            (sManualFail, _) <- runActionQueue envOff [RefreshAll] sOffBoot
            sManualFail.lastError `shouldSatisfy` isJust

            -- AuthSessionRevalidated with different user resets workspace and emits CmdResetEditor
            (sSwitched, _) <- runUpdateStep envOff (AuthSessionRevalidated sOffBoot.authSessionSeq False (Right bobSession)) sOffBoot
            sSwitched.authState `shouldBe` AuthAuthenticated bobSession
            Map.null sSwitched.cachedDocuments `shouldBe` True
            cmdsOff <- readIORef cmdRefOff
            (CmdResetEditor `elem` cmdsOff) `shouldBe` True

            -- Offline logout prompts confirmation, and confirming erases all local offline data (M33 Phase 1)
            clearedUsersRef <- newIORef ([] :: [UserId])
            let envOffLogout :: ClientEnv
                envOffLogout = envOff
                    { offlineStore = envOff.offlineStore
                        { clearUserOfflineData = \ targetUid -> modifyIORef' clearedUsersRef (<> [targetUid])
                        }
                    }
            (sLogoutPrompt, _) <- runActionQueue envOffLogout [RequestLogout] sOffBoot
            sLogoutPrompt.pendingNavigation `shouldBe` Just NavLogout
            case sLogoutPrompt.authState of
                AuthOfflineCached{} -> pure ()
                other               -> expectationFailure ("Expected AuthOfflineCached while awaiting confirmation, got: " <> show other)
            readIORef clearedUsersRef `shouldReturn` []
            (sLoggedOut, _) <- runActionQueue envOffLogout [ConfirmDiscardNavigation] sLogoutPrompt
            case sLoggedOut.authState of
                AuthUnauthenticated{} -> pure ()
                other                 -> expectationFailure ("Expected AuthUnauthenticated after offline local logout confirm, got: " <> show other)
            statusNoticeMessage sLoggedOut `shouldBe` Just jaMessages.noticeOfflineLocalLoggedOut
            readIORef clearedUsersRef `shouldReturn` [aliceSession.user.id]

            -- 3. Non-selected local document with stored draft migrates draft to server ID on SyncItemCompleted
            localId <- expectRight (mkLocalDocumentId sampleUtcTime 9)
            serverDoc <- mkSampleDocument "doc-migrated-server" "同期済みタイトル"
            otherDoc  <- mkSampleDocument "doc-other-selected"  "別文書"
            let localPending :: PendingSyncSave
                localPending = PendingSyncSave
                    { docId         = localId
                    , ownerId       = uid
                    , title         = serverDoc.title
                    , body          = serverDoc.body
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , baseRevision  = initialRevisionNumber
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = True
                    , queuedAt      = sampleUtcTime
                    }

                localDraft :: StoredDraft
                localDraft = StoredDraft
                    { docId         = localId
                    , ownerId       = Just uid
                    , titleInput    = "未反映ローカル下書き"
                    , body          = DocumentBody "絶対に消えてはいけない下書き"
                    , format        = FormatMarkdown
                    , folderInput   = ""
                    , tagsInput     = ""
                    , baseUpdatedAt = sampleUtcTime
                    , savedAt       = sampleLaterUtcTime
                    }
            (envSyncBase, _, _, savedDraftsRef, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [] 0)))))
                (pure (Right []))
                (pure FilePickCancelled)
            authSt <- mkAuthenticatedState
            let preSyncState :: ClientState
                preSyncState = authSt
                    { selectedDocument = Just otherDoc
                    , draft            = draftFromDocument otherDoc
                    , syncingDocId     = Just localId
                    , pendingSaves     = Map.singleton localId localPending
                    , storedDrafts     = Map.singleton localId localDraft
                    }
            (sPostSync, _) <- runUpdateStep envSyncBase (SyncItemCompleted preSyncState.authSessionSeq localId (Right serverDoc)) preSyncState
            Map.member localId sPostSync.storedDrafts `shouldBe` False
            fmap (.body) (Map.lookup serverDoc.id sPostSync.storedDrafts) `shouldBe` Just (DocumentBody "絶対に消えてはいけない下書き")
            migratedDrafts <- readIORef savedDraftsRef
            any (\ sd -> sd.docId == serverDoc.id && sd.body == DocumentBody "絶対に消えてはいけない下書き") migratedDrafts `shouldBe` True

            -- 4. Online POST network failure falls back to local offline document creation
            (envPostFail, _, _) <- mkMockClientEnv (\ _ -> pure (Left "network down"))
            authOnline <- mkAuthenticatedState
            (sFallbackCreate, _) <- runActionQueue envPostFail [RequestCreateDocument] authOnline
            sFallbackCreate.networkStatus `shouldBe` NetworkOffline
            case sFallbackCreate.selectedDocument of
                Just createdDoc -> isLocalDocumentId createdDoc.id `shouldBe` True
                Nothing         -> expectationFailure "Expected local fallback document on POST network error"

            -- 5. Online SaveCurrentDocument on local- document uses POST and reconciles ID
            (envOnlineSave, reqRefSave, _) <- mkMockClientEnv $ \ httpReq ->
                case (httpReq.method, httpReq.url) of
                    (MethodPost, "/api/documents") -> pure (Right (mkHttpResponse 201 (encodeStrict serverDoc)))
                    (MethodGet, "/api/tags")       -> pure (Right (mkHttpResponse 200 (encodeStrict (TagListResponse []))))
                    (MethodGet, "/api/folders")    -> pure (Right (mkHttpResponse 200 (encodeStrict (FolderListResponse []))))
                    _                              -> pure (Left "unexpected")
            let onlineWithLocal :: ClientState
                onlineWithLocal = sFallbackCreate { networkStatus = NetworkOnline }
            (sDirectSaved, _) <- runActionQueue envOnlineSave [SaveCurrentDocument] onlineWithLocal
            fmap (.id) sDirectSaved.selectedDocument `shouldBe` Just serverDoc.id
            reqsSave <- readIORef reqRefSave
            any (\ r -> r.method == MethodPost && r.url == "/api/documents") reqsSave `shouldBe` True

        it "toggles beforeunload guard, reports IndexedDB write failures, and fixes startup cache race / pending overwrite / head-of-line blocking / offline recovery" $ do
            -- 1. decodeStoreWriteJson & isPermanentSyncError pure checks
            decodeStoreWriteJson "pending_saves" "{\"ok\":true}" `shouldBe` Right ()
            decodeStoreWriteJson "pending_saves" "{\"ok\":false,\"error\":\"quota\"}" `shouldBe` Left "quota"
            isPermanentSyncError (ClientApiError 413 (ApiError ErrPayloadTooLarge "too large" Nothing)) `shouldBe` True
            isPermanentSyncError (ClientApiError 500 (ApiError ErrInternalServer "boom" Nothing)) `shouldBe` False
            isPermanentSyncError (ClientApiError 409 (ApiError ErrConflict "conflict" Nothing)) `shouldBe` False

            -- 2. beforeunload guard transitions on dirty edit -> offline save, and surfaces IndexedDB write failure
            uid <- mkSampleUserId "user-alice"
            doc1 <- mkSampleDocument "doc-p2-1" "文書1"
            doc2 <- mkSampleDocument "doc-p2-2" "文書2"
            guardEventsRef <- newIORef []
            (envGuardBase, _, _) <- mkMockClientEnv (\ _ -> pure (Left "offline"))
            let envGuard :: ClientEnv
                envGuard = envGuardBase
                    { offlineStore = noopOfflineStore
                        { setBeforeUnloadGuard = \ b -> modifyIORef' guardEventsRef (\ xs -> xs <> [b])
                        , putPendingSave       = \ _ -> pure (Left "QuotaExceededError")
                        }
                    }
            authBase <- mkAuthenticatedState
            let cleanSt :: ClientState
                cleanSt = authBase
                    { networkStatus    = NetworkOffline
                    , selectedDocument = Just doc1
                    , draft            = draftFromDocument doc1
                    }
            shouldGuardUnload cleanSt `shouldBe` False
            (sDirty, _) <- runActionQueue envGuard [UpdateDraftTitle "未保存タイトル"] cleanSt
            shouldGuardUnload sDirty `shouldBe` True
            (sSavedFail, _) <- runActionQueue envGuard [SaveCurrentDocument] sDirty
            -- M15 Phase 2: QuotaExceededError keeps beforeunload guard active instead of dropping protection
            shouldGuardUnload sSavedFail `shouldBe` True
            sSavedFail.lastError `shouldSatisfy` isJust
            readIORef guardEventsRef `shouldReturn` [True]
            let envGuardOk :: ClientEnv
                envGuardOk = envGuard
                    { offlineStore = envGuard.offlineStore
                        { putPendingSave = \ _ -> pure (Right ())
                        }
                    }
            (sSavedOk, _) <- runActionQueue envGuardOk [SaveCurrentDocument] sSavedFail
            shouldGuardUnload sSavedOk `shouldBe` False
            readIORef guardEventsRef `shouldReturn` [True, False]

            -- 3. Startup cache race: DocumentsLoaded network error arrives BEFORE OfflineStoreLoaded
            let cachedDoc1 :: CachedDocument
                cachedDoc1 = CachedDocument uid doc1 sampleUtcTime
            (sDocsFailed, _) <- runUpdateStep envGuardBase
                (DocumentsLoaded authBase.authSessionSeq authBase.listRequestSeq (Left (ClientNetworkError "offline")))
                authBase
            sDocsFailed.isServingOfflineCache `shouldBe` True
            (sAfterCache, _) <- runUpdateStep envGuardBase
                (OfflineStoreLoaded authBase.authSessionSeq (Right [cachedDoc1]) (Right []) (Right []))
                sDocsFailed
            map (.id) sAfterCache.documentSummaries `shouldBe` [doc1.id]
            sAfterCache.lastError `shouldBe` Nothing

            -- 4. mergeLoadedPendingSaves preserves baseRevision and isLocalCreate from IndexedDB
            localId <- expectRight (mkLocalDocumentId sampleUtcTime 42)
            let rev1 = initialRevisionNumber
                rev2 = nextRevisionNumber rev1
                dbPending :: PendingSyncSave
                dbPending = PendingSyncSave localId uid doc1.title (DocumentBody "old") FormatMarkdown Nothing emptyTagSet rev1 Nothing Nothing True sampleUtcTime
                memPending :: PendingSyncSave
                memPending = PendingSyncSave localId uid doc1.title (DocumentBody "new") FormatMarkdown Nothing emptyTagSet rev2 Nothing Nothing False sampleLaterUtcTime
                mergedPending :: Map.Map DocumentId PendingSyncSave
                mergedPending = mergeLoadedPendingSaves (Map.singleton localId memPending) (Map.singleton localId dbPending)
            fmap (.body) (Map.lookup localId mergedPending) `shouldBe` Just (DocumentBody "new")
            fmap (.baseRevision) (Map.lookup localId mergedPending) `shouldBe` Just rev1
            fmap (.isLocalCreate) (Map.lookup localId mergedPending) `shouldBe` Just True

            -- 5. Head-of-line blocking: 500 on doc1 skips to doc2; 413 on doc1 stashes to syncConflicts and continues to doc2
            let p1 :: PendingSyncSave
                p1 = PendingSyncSave doc1.id uid doc1.title (DocumentBody "edit1") FormatMarkdown Nothing emptyTagSet rev1 Nothing Nothing False sampleUtcTime
                p2 :: PendingSyncSave
                p2 = PendingSyncSave doc2.id uid doc2.title (DocumentBody "edit2") FormatMarkdown Nothing emptyTagSet rev1 Nothing Nothing False sampleLaterUtcTime
                doc2Rev2 :: Document
                doc2Rev2 = withDocRevision rev2 (withDocBody (DocumentBody "edit2") doc2)
            failModeRef <- newIORef (500 :: Int)
            (envHol, _, _) <- mkMockClientEnv $ \ req -> do
                mode <- readIORef failModeRef
                case (req.method, req.url) of
                    (MethodGet, "/api/health") ->
                        pure (Right (mkHttpResponse 200 "{\"status\":\"ok\",\"version\":\"0.1.0\"}"))
                    (MethodPut, "/api/documents/doc-p2-1")
                        | mode == 500 -> pure (Right (mkHttpResponse 500 "{\"error\":\"internal_error\",\"message\":\"temp\"}"))
                        | otherwise   -> pure (Right (mkHttpResponse 413 "{\"error\":\"payload_too_large\",\"message\":\"too big\"}"))
                    (MethodPut, "/api/documents/doc-p2-2") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict doc2Rev2)))
                    (MethodGet, url)
                        | "/api/documents" `Txt.isPrefixOf` url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [toDocumentSummary doc2Rev2] 1))))
                        | url == "/api/tags" ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (TagListResponse []))))
                        | url == "/api/folders" ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (FolderListResponse []))))
                        | otherwise -> pure (Left "unexpected")
                    _ -> pure (Left "unexpected")

            -- 5a. 500 temporary error on doc1 still allows doc2 to sync!
            let queuedTwoMap :: Map.Map DocumentId PendingSyncSave
                queuedTwoMap = Map.fromList [(doc1.id, p1), (doc2.id, p2)]
            fmap (.docId) (nextPendingSyncSaveExcluding (Set.singleton doc1.id) queuedTwoMap) `shouldBe` Just doc2.id
            let queuedTwo :: ClientState
                queuedTwo = authBase
                    { networkStatus = NetworkOnline
                    , pendingSaves  = queuedTwoMap
                    }
            (sAfter500, _) <- runActionQueue envHol [TriggerSyncQueue] queuedTwo
            Map.member doc2.id sAfter500.pendingSaves `shouldBe` False
            Map.member doc1.id sAfter500.pendingSaves `shouldBe` True
            Set.member doc1.id sAfter500.syncSkippedDocIds `shouldBe` True

            -- 5b. 413 permanent error stashes doc1 to syncConflicts instead of blocking queue
            writeIORef failModeRef 413
            (sAfter413, _) <- runActionQueue envHol [TriggerSyncQueue] sAfter500
            Map.null sAfter413.pendingSaves `shouldBe` True
            Map.member doc1.id sAfter413.syncConflicts `shouldBe` True

            -- 6. Recovery from stuck NetworkOffline via manual TriggerSyncQueue (HealthChecked -> NetworkOnline -> sync)
            let stuckOffline :: ClientState
                stuckOffline = authBase
                    { networkStatus = NetworkOffline
                    , pendingSaves  = Map.singleton doc2.id p2
                    }
            (sRecovered, _) <- runActionQueue envHol [TriggerSyncQueue] stuckOffline
            sRecovered.networkStatus `shouldBe` NetworkOnline
            Map.null sRecovered.pendingSaves `shouldBe` True

            -- 7. Boundary checks for isPermanentSyncError and safe IndexedDB delete ordering on putSyncConflict failure
            isPermanentSyncError (ClientApiError 400 (ApiError ErrValidation "bad" Nothing)) `shouldBe` True
            isPermanentSyncError (ClientApiError 403 (ApiError ErrForbidden "denied" Nothing)) `shouldBe` True
            isPermanentSyncError (ClientHttpError 408 "timeout") `shouldBe` False
            isPermanentSyncError (ClientHttpError 429 "rate limited") `shouldBe` False

            delPendingOnFailRef <- newIORef []
            (envFailConflictBase, _, _) <- mkMockClientEnv (\ _ -> pure (Left "offline"))
            let envFailConflict :: ClientEnv
                envFailConflict = envFailConflictBase
                    { offlineStore = noopOfflineStore
                        { putSyncConflict   = \ _ -> pure (Left "QuotaExceededError")
                        , deletePendingSave = \ _ did -> modifyIORef' delPendingOnFailRef (did :)
                        }
                    }
                syncingForConflict :: ClientState
                syncingForConflict = setAutoDismissNotice jaMessages.noticeSavedOffline authBase
                    { syncingDocId = Just doc1.id
                    , syncingItem  = Just p1
                    , pendingSaves = Map.singleton doc1.id p1
                    }
            (sConflictFail, _) <- runActionQueue envFailConflict
                [SyncItemCompleted authBase.authSessionSeq doc1.id (Left (ClientApiError 409 (ApiError ErrConflict "conflict" Nothing)))]
                syncingForConflict
            readIORef delPendingOnFailRef `shouldReturn` []
            sConflictFail.lastError `shouldSatisfy` isJust
            sConflictFail.statusNotice `shouldBe` Nothing

            -- 8. SyncItemCompleted preserves newer pendingSaves (mSupersededPending) for both same-ID and local-to-server ID reconciliation
            let p1Newer :: PendingSyncSave
                p1Newer = PendingSyncSave doc1.id uid doc1.title (DocumentBody "同期中に追加保存された本文") FormatMarkdown Nothing emptyTagSet rev1 Nothing Nothing False sampleLaterUtcTime
                doc1Rev2 :: Document
                doc1Rev2 = withDocRevision rev2 (withDocBody (DocumentBody "edit1") doc1)
                syncingSuperseded :: ClientState
                syncingSuperseded = authBase
                    { syncingDocId = Just doc1.id
                    , syncingItem  = Just p1
                    , pendingSaves = Map.singleton doc1.id p1Newer
                    }
            putPendingSupersededRef <- newIORef []
            delPendingSupersededRef <- newIORef []
            let envSuperseded :: ClientEnv
                envSuperseded = envFailConflictBase
                    { offlineStore = noopOfflineStore
                        { putPendingSave    = \ ps  -> modifyIORef' putPendingSupersededRef (ps :) >> pure (Right ())
                        , deletePendingSave = \ _ did -> modifyIORef' delPendingSupersededRef (did :)
                        }
                    }
            (sSupSameId, _) <- runUpdateStep envSuperseded
                (SyncItemCompleted authBase.authSessionSeq doc1.id (Right doc1Rev2))
                syncingSuperseded
            fmap (.body) (Map.lookup doc1.id sSupSameId.pendingSaves) `shouldBe` Just (DocumentBody "同期中に追加保存された本文")
            fmap (.baseRevision) (Map.lookup doc1.id sSupSameId.pendingSaves) `shouldBe` Just rev2
            readIORef delPendingSupersededRef `shouldReturn` []

            let pLocalSent :: PendingSyncSave
                pLocalSent = PendingSyncSave localId uid doc1.title (DocumentBody "初稿") FormatMarkdown Nothing emptyTagSet rev1 Nothing Nothing True sampleUtcTime
                pLocalNewer :: PendingSyncSave
                pLocalNewer = PendingSyncSave localId uid doc1.title (DocumentBody "作成同期中の追記") FormatMarkdown Nothing emptyTagSet rev1 Nothing Nothing True sampleLaterUtcTime
                syncingLocalSup :: ClientState
                syncingLocalSup = authBase
                    { syncingDocId = Just localId
                    , syncingItem  = Just pLocalSent
                    , pendingSaves = Map.singleton localId pLocalNewer
                    }
            (sSupLocalId, _) <- runUpdateStep envSuperseded
                (SyncItemCompleted authBase.authSessionSeq localId (Right doc1Rev2))
                syncingLocalSup
            Map.member localId sSupLocalId.pendingSaves `shouldBe` False
            fmap (.body) (Map.lookup doc1Rev2.id sSupLocalId.pendingSaves) `shouldBe` Just (DocumentBody "作成同期中の追記")
            fmap (.isLocalCreate) (Map.lookup doc1Rev2.id sSupLocalId.pendingSaves) `shouldBe` Just False
            fmap (.baseRevision) (Map.lookup doc1Rev2.id sSupLocalId.pendingSaves) `shouldBe` Just rev2
            readIORef delPendingSupersededRef `shouldReturn` [localId]

        it "prevents self-409 on dirty SyncItemCompleted, blocks concurrent save during sync, and recovers NetworkOnline on HealthChecked" $ do
            doc <- mkSampleDocument "doc-sync-edge" "エッジケース"
            let rev2Doc :: Document
                rev2Doc = Document
                    { id        = doc.id
                    , title     = doc.title
                    , body      = DocumentBody "オフライン保存分"
                    , format    = doc.format
                    , folder    = doc.folder
                    , tags      = doc.tags
                    , revision  = nextRevisionNumber doc.revision
                    , createdAt = doc.createdAt
                    , updatedAt = sampleLaterUtcTime
                    , deletedAt = doc.deletedAt
                    }
            authBase <- mkAuthenticatedState
            (env, reqRef, _) <- mkMockClientEnv $ \ req ->
                if req.method == MethodPut && req.url == "/api/documents/doc-sync-edge"
                    then pure (Right (mkHttpResponse 200 (encodeStrict rev2Doc)))
                    else if req.url == "/api/health"
                        then pure (Right (mkHttpResponse 200 "{\"status\":\"ok\"}"))
                        else if req.method == MethodGet && Txt.isPrefixOf "/api/documents" req.url
                            then pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [toDocumentSummary rev2Doc] 1))))
                            else if req.url == "/api/tags"
                                then pure (Right (mkHttpResponse 200 "{\"tags\":[]}"))
                                else if req.url == "/api/folders"
                                    then pure (Right (mkHttpResponse 200 "{\"folders\":[]}"))
                                    else pure (Left "unexpected request")

            -- Queue offline save, then keep typing additional edits while syncing
            let offlineState :: ClientState
                offlineState = authBase
                    { networkStatus    = NetworkOffline
                    , selectedDocument = Just doc
                    , draft            = withDraftBody (DocumentBody "オフライン保存分") (draftFromDocument doc)
                    }
            (sQueued, _) <- runUpdateStep env SaveCurrentDocument offlineState
            let dirtyDuringSync :: ClientState
                dirtyDuringSync = sQueued
                    { networkStatus = NetworkOnline
                    , syncingDocId  = Just doc.id
                    , draft         = withDraftBody (DocumentBody "オフライン保存分 + 同期中の追記") sQueued.draft
                    }

            -- Concurrent SaveCurrentDocument is blocked while syncingDocId == Just doc.id
            (sBlocked, actsBlocked) <- runUpdateStep env SaveCurrentDocument dirtyDuringSync
            actsBlocked `shouldBe` []
            sBlocked.savingDocument `shouldBe` Nothing

            -- SyncItemCompleted updates selectedDocument.revision to r2 while keeping the extra draft edit
            (sAfterSync, _) <- runUpdateStep env (SyncItemCompleted 1 doc.id (Right rev2Doc)) dirtyDuringSync
            fmap (.revision) sAfterSync.selectedDocument `shouldBe` Just (nextRevisionNumber doc.revision)
            sAfterSync.draft.body `shouldBe` DocumentBody "オフライン保存分 + 同期中の追記"

            -- HealthChecked (Right _) recovers NetworkOnline and auto-syncs pending queue
            writeIORef reqRef []
            (sRecoveredNet, _) <- runActionQueue env [HealthChecked (Right healthOk)] sQueued
            sRecoveredNet.networkStatus `shouldBe` NetworkOnline
            sRecoveredNet.pendingSaves `shouldBe` Map.empty

        it "fetches latest server revision on ApplyConflictLocalCopy, guards unsaved edits, and preserves error on ConnError cache fallback" $ do
            doc <- mkSampleDocument "doc-conf-apply" "競合反映"
            let serverLatest :: Document
                serverLatest = Document
                    { id        = doc.id
                    , title     = doc.title
                    , body      = DocumentBody "サーバ最新本文"
                    , format    = doc.format
                    , folder    = doc.folder
                    , tags      = doc.tags
                    , revision  = nextRevisionNumber doc.revision
                    , createdAt = doc.createdAt
                    , updatedAt = sampleLaterUtcTime
                    , deletedAt = doc.deletedAt
                    }
            authBase <- mkAuthenticatedState
            uid <- mkSampleUserId "user-alice"
            (env, _, _) <- mkMockClientEnv $ \ req ->
                if req.method == MethodGet && req.url == "/api/documents/doc-conf-apply"
                    then pure (Right (mkHttpResponse 200 (encodeStrict serverLatest)))
                    else pure (Left "unexpected request")

            let conflict :: SyncConflict
                conflict = SyncConflict
                    { docId      = doc.id
                    , ownerId    = uid
                    , localSave  = PendingSyncSave doc.id uid doc.title (DocumentBody "退避ローカル本文") FormatMarkdown Nothing emptyTagSet doc.revision Nothing Nothing False sampleUtcTime
                    , detectedAt = sampleLaterUtcTime
                    , reason     = jaMessages.errSyncConflictReason
                    , kind       = ConflictRevisionMismatch
                    }

                dirtyState :: ClientState
                dirtyState = authBase
                    { selectedDocument = Just doc
                    , draft            = withDraftBody (DocumentBody "別の未保存編集") (draftFromDocument doc)
                    , draftBodyDirty   = True
                    , syncConflicts    = Map.singleton doc.id conflict
                    }

            -- Unsaved edits trigger pendingNavigation guard before applying conflict copy
            (sGuarded, actsGuarded) <- runUpdateStep env (ApplyConflictLocalCopy doc.id) dirtyState
            actsGuarded `shouldBe` []
            sGuarded.pendingNavigation `shouldBe` Just (NavApplyConflictLocal doc.id)

            -- Confirming discard fetches latest server revision r2 and loads local conflict body as dirty draft
            (sApplied, _) <- runActionQueue env [ConfirmDiscardNavigation] sGuarded
            fmap (.revision) sApplied.selectedDocument `shouldBe` Just (nextRevisionNumber doc.revision)
            sApplied.draft.body `shouldBe` DocumentBody "退避ローカル本文"
            isCurrentDocumentDirty sApplied `shouldBe` True

            -- DismissSyncConflict clears the conflict record
            (sDismissed, _) <- runUpdateStep env (DismissSyncConflict doc.id) sApplied
            sDismissed.syncConflicts `shouldBe` Map.empty

            -- Cache fallback preserves lastError when connectionStatus is ConnError
            let errState :: ClientState
                errState = authBase
                    { connectionStatus = ConnError "サーバへ接続できませんでした (down)"
                    , lastError        = Just "サーバへ接続できませんでした (down)"
                    , cachedDocuments  = Map.singleton doc.id (CachedDocument uid doc sampleUtcTime)
                    }

                fallbackState :: ClientState
                fallbackState = applyDocumentsResult jaMessages 0 (Left (ClientNetworkError "down")) errState
            fallbackState.isServingOfflineCache `shouldBe` True
            fallbackState.lastError `shouldBe` Just "サーバへ接続できませんでした (down)"

    describe "M7 Phase 2: Revision comparison UI and 3-way conflict merge resolution" $ do
        it "builds and executes GET /api/documents/{id}/revisions/compare and updates RevisionHistoryState" $ do
            doc <- mkSampleDocument "doc-m7-cmp" "比較テスト"
            revId1 <- expectRight (mkRevisionId "rev-m7-1")
            revId2 <- expectRight (mkRevisionId "rev-m7-2")
            hashVal <- expectRight (mkContentHash (Txt.replicate 64 "a"))
            let rev1 :: RevisionNumber
                rev1 = initialRevisionNumber

                rev2 :: RevisionNumber
                rev2 = nextRevisionNumber rev1

                sum1 :: RevisionSummary
                sum1 = RevisionSummary revId1 doc.id rev1 Nothing doc.title FormatMarkdown hashVal sampleUtcTime

                sum2 :: RevisionSummary
                sum2 = RevisionSummary revId2 doc.id rev2 (Just revId1) doc.title FormatMarkdown hashVal sampleLaterUtcTime

                cmpResp :: RevisionCompareResponse
                cmpResp = RevisionCompareResponse
                    { documentId    = doc.id
                    , fromRevision  = sum1
                    , toRevision    = sum2
                    , titleChanged  = False
                    , formatChanged = False
                    , bodyDiff      = generateUnifiedDiff "old\n" "new\n"
                    }

                req :: HttpRequest
                req = buildCompareRevisionsRequest (mkApiBaseUrl "/app") doc.id rev1 rev2
            req.method `shouldBe` MethodGet
            req.url `shouldBe` "/app/api/documents/doc-m7-cmp/revisions/compare?from=1&to=2"

            authBase <- mkAuthenticatedState
            (env, _, _) <- mkMockClientEnv $ \ httpReq ->
                if httpReq.method == MethodGet && httpReq.url == "/api/documents/doc-m7-cmp/revisions/compare?from=1&to=2"
                    then pure (Right (mkHttpResponse 200 (encodeStrict cmpResp)))
                    else pure (Left "unexpected request")

            eCmp <- compareDocumentRevisions env.apiClient doc.id rev1 rev2
            eCmp `shouldBe` Right cmpResp

            let histState :: ClientState
                histState = authBase
                    { selectedDocument = Just doc
                    , revisionHistory  = emptyRevisionHistoryState
                        { isHistoryOpen    = True
                        , documentId       = Just doc.id
                        , revisions        = [sum2, sum1]
                        , totalRevisions   = 2
                        , selectedRevision = Just rev2
                        }
                    }

            -- Switching to RevTabCompare picks default pair (r1 -> r2) and loads comparison automatically
            (sCompared, _) <- runActionQueue env [SetRevisionDetailTab RevTabCompare] histState
            sCompared.revisionHistory.activeTab `shouldBe` RevTabCompare
            sCompared.revisionHistory.compareFromRev `shouldBe` Just rev1
            sCompared.revisionHistory.compareToRev `shouldBe` Just rev2
            sCompared.revisionHistory.compareResult `shouldBe` Just cmpResp

        it "runs full 3-way conflict merge flow: loads base+server, blocks unresolved save, resolves conflict, and saves with server base_revision" $ do
            docBase <- mkSampleDocument "doc-m7-merge" "マージ対象"
            uid <- mkSampleUserId "user-alice"
            revId1 <- expectRight (mkRevisionId "rev-merge-1")
            hashVal <- expectRight (mkContentHash (Txt.replicate 64 "b"))
            let rev1 :: RevisionNumber
                rev1 = initialRevisionNumber

                rev2 :: RevisionNumber
                rev2 = nextRevisionNumber rev1

                rev3 :: RevisionNumber
                rev3 = nextRevisionNumber rev2

                baseDetail :: RevisionDetail
                baseDetail = RevisionDetail
                    { id               = revId1
                    , documentId       = docBase.id
                    , revision         = rev1
                    , parentRevisionId = Nothing
                    , title            = docBase.title
                    , body             = DocumentBody "header\noriginal\nfooter\n"
                    , format           = FormatMarkdown
                    , diff             = generateUnifiedDiff "" "header\noriginal\nfooter\n"
                    , contentHash      = hashVal
                    , createdAt        = sampleUtcTime
                    }

                serverDoc :: Document
                serverDoc = Document
                    { id        = docBase.id
                    , title     = docBase.title
                    , body      = DocumentBody "header\nserver-edit\nfooter\n"
                    , format    = FormatMarkdown
                    , folder    = Nothing
                    , tags      = emptyTagSet
                    , revision  = rev2
                    , createdAt = sampleUtcTime
                    , updatedAt = sampleLaterUtcTime
                    , deletedAt = Nothing
                    }

                mergedSavedDoc :: Document
                mergedSavedDoc = Document
                    { id        = docBase.id
                    , title     = docBase.title
                    , body      = DocumentBody "header\nlocal-edit\nserver-edit\nfooter\n"
                    , format    = FormatMarkdown
                    , folder    = Nothing
                    , tags      = emptyTagSet
                    , revision  = rev3
                    , createdAt = sampleUtcTime
                    , updatedAt = sampleLaterUtcTime
                    , deletedAt = Nothing
                    }

                conflict :: SyncConflict
                conflict = SyncConflict
                    { docId      = docBase.id
                    , ownerId    = uid
                    , localSave  = PendingSyncSave docBase.id uid docBase.title (DocumentBody "header\nlocal-edit\nfooter\n") FormatMarkdown Nothing emptyTagSet rev1 Nothing Nothing False sampleUtcTime
                    , detectedAt = sampleLaterUtcTime
                    , reason     = jaMessages.errSyncConflictReason
                    , kind       = ConflictRevisionMismatch
                    }

            authBase <- mkAuthenticatedState
            delConflictRef <- newIORef []
            (baseEnv, reqRef, _) <- mkMockClientEnv $ \ httpReq ->
                case (httpReq.method, httpReq.url) of
                    (MethodGet, "/api/documents/doc-m7-merge") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict serverDoc)))
                    (MethodGet, "/api/documents/doc-m7-merge/revisions/1") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict baseDetail)))
                    (MethodPut, "/api/documents/doc-m7-merge") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict mergedSavedDoc)))
                    (MethodGet, "/api/tags") ->
                        pure (Right (mkHttpResponse 200 "{\"tags\":[]}"))
                    (MethodGet, "/api/folders") ->
                        pure (Right (mkHttpResponse 200 "{\"folders\":[]}"))
                    _ | httpReq.method == MethodGet && Txt.isPrefixOf "/api/documents" httpReq.url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [toDocumentSummary mergedSavedDoc] 1))))
                    _ -> pure (Left ("unexpected request: " <> httpReq.url))
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { deleteSyncConflict = \ _ did -> modifyIORef' delConflictRef (\ xs -> xs <> [did])
                        }
                    }

                conflictState :: ClientState
                conflictState = authBase
                    { syncConflicts = Map.singleton docBase.id conflict
                    }

            -- 1. OpenConflictMerge loads serverDoc + baseDetail and detects 1 conflict block
            (sReady, _) <- runActionQueue env [OpenConflictMerge docBase.id] conflictState
            case sReady.conflictMerge of
                Just (MergeReady ms) -> do
                    ms.mergeOutcome.hasConflicts `shouldBe` True
                    ms.mergeOutcome.conflictCount `shouldBe` 1
                other -> expectationFailure ("Expected MergeReady, got: " <> show other)

            -- 2. Saving before resolving conflicts returns validation error without PUT
            writeIORef reqRef []
            (sUnresolved, _) <- runUpdateStep env SaveResolvedMerge sReady
            sUnresolved.lastError `shouldBe` Just jaMessages.errMergeUnresolved
            readIORef reqRef >>= (`shouldBe` [])

            -- 3. Selecting ChooseBothOursFirst and saving sends PUT with base_revision = r2 and clears conflict
            (sChosen, _) <- runUpdateStep env (SelectMergeChoice 0 ChooseBothOursFirst) sReady
            (sMerged, _) <- runActionQueue env [SaveResolvedMerge] sChosen
            sMerged.conflictMerge `shouldBe` Nothing
            sMerged.syncConflicts `shouldBe` Map.empty
            fmap (.revision) sMerged.selectedDocument `shouldBe` Just rev3
            statusNoticeMessage sMerged `shouldBe` Just jaMessages.noticeMergeSaved
            readIORef delConflictRef >>= (`shouldBe` [docBase.id])

            putReqs <- filter (\ r -> r.method == MethodPut) <$> readIORef reqRef
            case putReqs of
                [putReq] -> case putReq.body of
                    Just rawBody -> case Aeson.eitherDecodeStrict' rawBody :: Either String UpdateDocumentRequest of
                        Right upd -> do
                            upd.baseRevision `shouldBe` Just rev2
                            upd.body `shouldBe` DocumentBody "header\nlocal-edit\nserver-edit\nfooter\n"
                        Left err -> expectationFailure ("Decode PUT failed: " <> err)
                    Nothing -> expectationFailure "Expected PUT JSON body"
                _ -> expectationFailure "Expected 1 PUT request"

        it "handles compare manual selection, stale/closed/error/401 guards, and renders compare & merge views" $ do
            doc <- mkSampleDocument "doc-m7-edge" "エッジ比較"
            docOther <- mkSampleDocument "doc-m7-other" "別文書"
            uid <- mkSampleUserId "user-alice"
            revId1 <- expectRight (mkRevisionId "rev-edge-1")
            revId2 <- expectRight (mkRevisionId "rev-edge-2")
            hashVal <- expectRight (mkContentHash (Txt.replicate 64 "c"))
            let rev1 :: RevisionNumber
                rev1 = initialRevisionNumber

                rev2 :: RevisionNumber
                rev2 = nextRevisionNumber rev1

                sum1 :: RevisionSummary
                sum1 = RevisionSummary revId1 doc.id rev1 Nothing doc.title FormatMarkdown hashVal sampleUtcTime

                sum2 :: RevisionSummary
                sum2 = RevisionSummary revId2 doc.id rev2 (Just revId1) doc.title FormatPlainText hashVal sampleLaterUtcTime

                cmpResp :: RevisionCompareResponse
                cmpResp = RevisionCompareResponse
                    { documentId    = doc.id
                    , fromRevision  = sum2
                    , toRevision    = sum1
                    , titleChanged  = True
                    , formatChanged = True
                    , bodyDiff      = generateUnifiedDiff "new\n" "old\n"
                    }

                detail2 :: RevisionDetail
                detail2 = RevisionDetail revId2 doc.id rev2 (Just revId1) doc.title (DocumentBody "new\n") FormatPlainText (generateUnifiedDiff "old\n" "new\n") hashVal sampleLaterUtcTime

            authBase <- mkAuthenticatedState
            let histOpen :: ClientState
                histOpen = authBase
                    { selectedDocument = Just doc
                    , revisionHistory  = emptyRevisionHistoryState
                        { isHistoryOpen     = True
                        , documentId        = Just doc.id
                        , revisions         = [sum2, sum1]
                        , totalRevisions    = 2
                        , selectedRevision  = Just rev2
                        , revisionDetail    = Just detail2
                        , compareRequestSeq = 5
                        }
                    }

            -- 1. Pure stale seq / closed panel / docId mismatch / error guards
            (applyRevisionCompareLoaded jaMessages 4 doc.id (Right cmpResp) histOpen).revisionHistory.compareResult
                `shouldBe` Nothing
            (applyRevisionCompareLoaded jaMessages 5 docOther.id (Right cmpResp) histOpen).revisionHistory.compareResult
                `shouldBe` Nothing
            (applyRevisionCompareLoaded jaMessages 5 doc.id (Right cmpResp) (histOpen { revisionHistory = resetRevisionHistory histOpen.revisionHistory })).revisionHistory.compareResult
                `shouldBe` Nothing
            let errCmp :: ClientState
                errCmp = applyRevisionCompareLoaded jaMessages 5 doc.id (Left (ClientNetworkError "timeout")) histOpen
            errCmp.revisionHistory.compareResult `shouldBe` Nothing
            errCmp.lastError `shouldSatisfy` isJust

            -- 2. Manual SetCompareFromRevision / SetCompareToRevision / CompareRevisions and 401 expiry
            (envCmp, _, _) <- mkMockClientEnv $ \ req ->
                if req.method == MethodGet && req.url == "/api/documents/doc-m7-edge/revisions/compare?from=2&to=1"
                    then pure (Right (mkHttpResponse 200 (encodeStrict cmpResp)))
                    else pure (Left "unexpected")
            (sPicked, _) <- runActionQueue envCmp [SetCompareFromRevision rev2, SetCompareToRevision rev1, CompareRevisions] histOpen
            sPicked.revisionHistory.compareResult `shouldBe` Just cmpResp

            let sCompareView :: ClientState
                sCompareView = sPicked { revisionHistory = sPicked.revisionHistory { activeTab = RevTabCompare } }

                htmlCompare :: Text
                htmlCompare = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sCompareView (viewClient jaMessages sCompareView)))
            htmlCompare `shouldSatisfy` Txt.isInfixOf jaMessages.historyCompareTitleChanged
            htmlCompare `shouldSatisfy` Txt.isInfixOf jaMessages.historyCompareFmtChanged

            -- 401 on RevisionsCompared expires session
            (sExpiredCmp, _) <- runUpdateStep envCmp (RevisionsCompared 1 6 doc.id (Left (ClientApiError 401 (ApiError ErrUnauthorized "expired" Nothing)))) sPicked
            case sExpiredCmp.authState of
                AuthUnauthenticated{} -> pure ()
                other                 -> expectationFailure ("Expected AuthUnauthenticated, got: " <> show other)

            -- 3. 3-way merge edge cases: SelectAllMergeChoices, 409 re-conflict, CloseConflictMerge guard, auto-clean merge, and other-doc preservation
            let baseDet :: RevisionDetail
                baseDet = RevisionDetail revId1 doc.id rev1 Nothing doc.title (DocumentBody "a\nb\nc\n") FormatMarkdown (generateUnifiedDiff "" "a\nb\nc\n") hashVal sampleUtcTime

                serverCleanDoc :: Document
                serverCleanDoc = Document doc.id doc.title (DocumentBody "a\nb\nC-SERVER\n") FormatMarkdown Nothing emptyTagSet rev2 sampleUtcTime sampleLaterUtcTime Nothing

                conflictClean :: SyncConflict
                conflictClean = SyncConflict
                    { docId      = doc.id
                    , ownerId    = uid
                    , localSave  = PendingSyncSave doc.id uid doc.title (DocumentBody "A-LOCAL\nb\nc\n") FormatMarkdown Nothing emptyTagSet rev1 Nothing Nothing False sampleUtcTime
                    , detectedAt = sampleLaterUtcTime
                    , reason     = jaMessages.errSyncConflictReason
                    , kind       = ConflictRevisionMismatch
                    }

            (envClean, _, _) <- mkMockClientEnv $ \ req ->
                case (req.method, req.url) of
                    (MethodGet, "/api/documents/doc-m7-edge")             -> pure (Right (mkHttpResponse 200 (encodeStrict serverCleanDoc)))
                    (MethodGet, "/api/documents/doc-m7-edge/revisions/1") -> pure (Right (mkHttpResponse 200 (encodeStrict baseDet)))
                    (MethodPut, "/api/documents/doc-m7-edge")             -> pure (Right (mkHttpResponse 409 "{\"error\":\"conflict\",\"message\":\"stale\"}"))
                    _                                                     -> pure (Left "unexpected")

            -- Auto-clean merge (0 conflicts) allows immediate save; 409 re-conflict keeps modal open and shows error inside modal
            let initConflict :: ClientState
                initConflict = authBase
                    { selectedDocument = Just docOther
                    , draft            = draftFromDocument docOther
                    , syncConflicts    = Map.singleton doc.id conflictClean
                    }
            (sLoading, _) <- runUpdateStep envClean (OpenConflictMerge doc.id) initConflict
            let htmlLoading :: Text
                htmlLoading = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sLoading (viewClient jaMessages sLoading)))
            htmlLoading `shouldSatisfy` Txt.isInfixOf jaMessages.mergeLoadingMessage

            -- Closing while loading invalidates late ConflictMergeLoaded
            (sClosed, _) <- runUpdateStep envClean CloseConflictMerge sLoading
            sClosed.conflictMerge `shouldBe` Nothing
            (sIgnoredLate, _) <- runUpdateStep envClean (ConflictMergeLoaded 1 1 doc.id (Right serverCleanDoc) (Right baseDet)) sClosed
            sIgnoredLate.conflictMerge `shouldBe` Nothing

            -- Load clean merge -> Save -> 409 re-conflict reloads latest server doc & keeps modal open with notice rendered inside modal (M18 Phase 3)
            (sAutoReady, _) <- runActionQueue envClean [OpenConflictMerge doc.id] initConflict
            (sAfter409, _) <- runActionQueue envClean [SaveResolvedMerge] sAutoReady
            case sAfter409.conflictMerge of
                Just (MergeReady ms) -> ms.isSavingMerge `shouldBe` False
                other                -> expectationFailure ("Expected MergeReady after 409, got: " <> show other)
            sAfter409.lastError `shouldBe` Nothing
            statusNoticeMessage sAfter409 `shouldBe` Just jaMessages.noticeMergeReloaded
            let htmlErrModal :: Text
                htmlErrModal = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sAfter409 (viewClient jaMessages sAfter409)))
            htmlErrModal `shouldSatisfy` Txt.isInfixOf "tt-merge-modal"
            htmlErrModal `shouldSatisfy` Txt.isInfixOf jaMessages.noticeMergeReloaded

            -- CloseConflictMerge is blocked while isSavingMerge == True
            let savingModalState :: ClientState
                savingModalState = case sAfter409.conflictMerge of
                    Just (MergeReady ms) -> sAfter409 { conflictMerge = Just (MergeReady ms { isSavingMerge = True }) }
                    _                    -> sAfter409
            (sStillSaving, _) <- runUpdateStep envClean CloseConflictMerge savingModalState
            sStillSaving.conflictMerge `shouldSatisfy` isJust

            -- SelectAllMergeChoices populates all conflicts, and ConflictMergeSaved while another doc is open preserves selectedDocument
            let mergedOtherRes :: Document
                mergedOtherRes = withDocBody (DocumentBody "A-LOCAL\nb\nC-SERVER\n") serverCleanDoc
            (sSavedOther, _) <- runUpdateStep envClean (ConflictMergeSaved 1 doc.id (Right mergedOtherRes)) sAutoReady
            fmap (.id) sSavedOther.selectedDocument `shouldBe` Just docOther.id
            sSavedOther.syncConflicts `shouldBe` Map.empty

            -- 401 on ConflictMergeLoaded expires session
            (sExpiredMerge, _) <- runUpdateStep envClean (ConflictMergeLoaded 1 1 doc.id (Left (ClientApiError 401 (ApiError ErrUnauthorized "expired" Nothing))) (Right baseDet)) sLoading
            case sExpiredMerge.authState of
                AuthUnauthenticated{} -> pure ()
                other                 -> expectationFailure ("Expected AuthUnauthenticated, got: " <> show other)

        it "supports metadata conflict choices, ChooseCustom editing, 404 merge guard, post-save conflict clearing, and revision restore queue cleanup" $ do
            uid <- mkSampleUserId "user-alice"
            docBase <- mkSampleDocument "doc-p3-merge" "ベースタイトル"
            serverTitle <- expectRight (mkDocumentTitle "サーバタイトル")
            localTitle  <- expectRight (mkDocumentTitle "ローカルタイトル")
            serverFolder <- expectRight (mkFolderPath "server/dir")
            localFolder  <- expectRight (mkFolderPath "local/dir")
            serverTag <- expectRight (mkTag "srv")
            localTag  <- expectRight (mkTag "loc")
            revId1    <- expectRight (mkRevisionId "rev-p3-1")
            hash1     <- expectRight (mkContentHash (Txt.replicate 64 "a"))
            let rev1 = initialRevisionNumber
                rev2 = nextRevisionNumber rev1
                rev3 = nextRevisionNumber rev2

                serverDoc :: Document
                serverDoc = Document
                    { id        = docBase.id
                    , title     = serverTitle
                    , body      = DocumentBody "top\nserver-line\nbottom\n"
                    , format    = FormatPlainText
                    , folder    = Just serverFolder
                    , tags      = expectPureTagSet serverTag
                    , revision  = rev2
                    , createdAt = sampleUtcTime
                    , updatedAt = sampleLaterUtcTime
                    , deletedAt = Nothing
                    }

                baseDet :: RevisionDetail
                baseDet = RevisionDetail
                    revId1
                    docBase.id
                    rev1
                    Nothing
                    docBase.title
                    (DocumentBody "top\nbase-line\nbottom\n")
                    FormatMarkdown
                    (generateUnifiedDiff "" "top\nbase-line\nbottom\n")
                    hash1
                    sampleUtcTime

                localPending :: PendingSyncSave
                localPending = PendingSyncSave
                    { docId         = docBase.id
                    , ownerId       = uid
                    , title         = localTitle
                    , body          = DocumentBody "top\nlocal-line\nbottom\n"
                    , format        = FormatMarkdown
                    , folder        = Just localFolder
                    , tags          = expectPureTagSet localTag
                    , baseRevision  = rev1
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleUtcTime
                    }

                conflict409 :: SyncConflict
                conflict409 = SyncConflict docBase.id uid localPending sampleLaterUtcTime jaMessages.errSyncConflictReason ConflictRevisionMismatch

                conflict404 :: SyncConflict
                conflict404 = SyncConflict docBase.id uid localPending sampleLaterUtcTime jaMessages.errSyncNotFoundReason ConflictServerNotFound

            -- 1. Legacy SyncConflict JSON without kind defaults to ConflictRevisionMismatch; 404 is not mergeable
            isMergeableConflict conflict409 `shouldBe` True
            isMergeableConflict conflict404 `shouldBe` False
            let legacyConflictJson :: Text
                legacyConflictJson =
                    "{\"ok\":true,\"items\":[{\"docId\":\"doc-p3-merge\",\"ownerId\":\"user-alice\","
                        <> "\"localSave\":" <> encodePendingSyncSaveJson localPending
                        <> ",\"detectedAt\":\"2026-11-20T09:35:00Z\",\"reason\":\"conflict\"}]}"
            decodedConflicts <- expectRight (decodeSyncConflictListJson legacyConflictJson)
            map (.kind) decodedConflicts `shouldBe` [ConflictRevisionMismatch]

            -- 2. OpenConflictMerge is blocked for 404 conflict
            authBase <- mkAuthenticatedState
            (envNoop, _, _) <- mkMockClientEnv (\ _ -> pure (Left "should not call"))
            let st404 :: ClientState
                st404 = authBase { syncConflicts = Map.singleton docBase.id conflict404 }
            (sAfterOpen404, acts404) <- runUpdateStep envNoop (OpenConflictMerge docBase.id) st404
            sAfterOpen404.conflictMerge `shouldBe` Nothing
            acts404 `shouldBe` []

            -- 3. Metadata selection (title=Theirs, format=Ours, folder=Theirs, tags=Ours) + ChooseCustom body
            let mergedSavedDoc :: Document
                mergedSavedDoc = Document
                    { id        = docBase.id
                    , title     = serverTitle
                    , body      = DocumentBody "top\ncustom-merged-line\nbottom\n"
                    , format    = FormatMarkdown
                    , folder    = Just serverFolder
                    , tags      = expectPureTagSet localTag
                    , revision  = rev3
                    , createdAt = sampleUtcTime
                    , updatedAt = sampleLaterUtcTime
                    , deletedAt = Nothing
                    }
            putBodyRef <- newIORef Nothing
            (envMerge, _, _) <- mkMockClientEnv $ \ req ->
                case (req.method, req.url) of
                    (MethodGet, "/api/documents/doc-p3-merge")             -> pure (Right (mkHttpResponse 200 (encodeStrict serverDoc)))
                    (MethodGet, "/api/documents/doc-p3-merge/revisions/1") -> pure (Right (mkHttpResponse 200 (encodeStrict baseDet)))
                    (MethodPut, "/api/documents/doc-p3-merge") -> do
                        writeIORef putBodyRef req.body
                        pure (Right (mkHttpResponse 200 (encodeStrict mergedSavedDoc)))
                    (MethodGet, url)
                        | "/api/documents" `Txt.isPrefixOf` url -> pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [] 0))))
                        | url == "/api/tags"                    -> pure (Right (mkHttpResponse 200 (encodeStrict (TagListResponse []))))
                        | url == "/api/folders"                 -> pure (Right (mkHttpResponse 200 (encodeStrict (FolderListResponse []))))
                        | otherwise                             -> pure (Left "unexpected")
                    _ -> pure (Left "unexpected")
            let st409 :: ClientState
                st409 = authBase { syncConflicts = Map.singleton docBase.id conflict409 }
            (sMergeOpen, _) <- runActionQueue envMerge [OpenConflictMerge docBase.id] st409
            (sMergeDone, _) <- runActionQueue envMerge
                [ SelectMergeMetadataChoice MetaFieldTitle  MetaChooseTheirs
                , SelectMergeMetadataChoice MetaFieldFolder MetaChooseTheirs
                , SelectMergeChoice 0 (ChooseCustom "custom-merged-line\n")
                , SaveResolvedMerge
                ]
                sMergeOpen
            sMergeDone.conflictMerge `shouldBe` Nothing
            sMergeDone.syncConflicts `shouldBe` Map.empty
            mPutBytes <- readIORef putBodyRef
            case mPutBytes >>= Aeson.decodeStrict' :: Maybe UpdateDocumentRequest of
                Nothing -> expectationFailure "Expected decoded UpdateDocumentRequest"
                Just upd -> do
                    upd.title `shouldBe` serverTitle
                    -- M15 Phase 3: baseDet.format == local.format /= server.format のためサーバ変更 (FormatPlainText) が既定保護される
                    upd.format `shouldBe` FormatPlainText
                    upd.folder `shouldBe` Just serverFolder
                    upd.tags `shouldBe` expectPureTagSet localTag
                    upd.body `shouldBe` DocumentBody "top\ncustom-merged-line\nbottom\n"

            -- 4. DocumentSaved clears syncConflicts automatically (after ApplyConflictLocalCopy -> Save)
            delConflictSaveRef <- newIORef []
            let envSaveClear :: ClientEnv
                envSaveClear = envMerge
                    { offlineStore = noopOfflineStore
                        { deleteSyncConflict = \ _ did -> modifyIORef' delConflictSaveRef (did :)
                        }
                    }
                stManualApply :: ClientState
                stManualApply = authBase
                    { selectedDocument = Just serverDoc
                    , draft            = withDraftBody (DocumentBody "手動調整後") (draftFromDocument serverDoc)
                    , syncConflicts    = Map.singleton docBase.id conflict409
                    }
            (sSavedManual, _) <- runActionQueue envSaveClear [SaveCurrentDocument] stManualApply
            sSavedManual.syncConflicts `shouldBe` Map.empty
            delConfs <- readIORef delConflictSaveRef
            (docBase.id `elem` delConfs) `shouldBe` True

            -- 5. RevisionRestored clears pendingSaves and syncConflicts from memory and IndexedDB
            delPendingRevRef  <- newIORef []
            delConflictRevRef <- newIORef []
            let envRev :: ClientEnv
                envRev = envMerge
                    { offlineStore = noopOfflineStore
                        { deletePendingSave  = \ _ did -> modifyIORef' delPendingRevRef (did :)
                        , deleteSyncConflict = \ _ did -> modifyIORef' delConflictRevRef (did :)
                        }
                    }
                stBeforeRestore :: ClientState
                stBeforeRestore = authBase
                    { restoringRevisionDoc = Just docBase.id
                    , selectedDocument     = Just serverDoc
                    , draft                = draftFromDocument serverDoc
                    , pendingSaves         = Map.singleton docBase.id localPending
                    , syncConflicts        = Map.singleton docBase.id conflict409
                    , syncSkippedDocIds    = Set.singleton docBase.id
                    }
            (sRestored, _) <- runUpdateStep envRev
                (RevisionRestored authBase.authSessionSeq docBase.id (Right mergedSavedDoc))
                stBeforeRestore
            sRestored.pendingSaves `shouldBe` Map.empty
            sRestored.syncConflicts `shouldBe` Map.empty
            sRestored.syncSkippedDocIds `shouldBe` Set.empty
            readIORef delPendingRevRef `shouldReturn` [docBase.id]
            readIORef delConflictRevRef `shouldReturn` [docBase.id]

            -- 6. ConflictKind JSON round-trip, SyncItemCompleted 404/4xx kind assignment, SelectAllMergeChoices metadata sync, and View rendering checks
            let conflictPerm :: SyncConflict
                conflictPerm = SyncConflict docBase.id uid localPending sampleLaterUtcTime "rejected" ConflictPermanentRejected
            isMergeableConflict conflictPerm `shouldBe` False
            decodeSyncConflictListJson ("{\"ok\":true,\"items\":[" <> encodeSyncConflictJson conflict404 <> "," <> encodeSyncConflictJson conflictPerm <> "]}")
                `shouldBe` Right [conflict404, conflictPerm]

            let syncingForKind :: ClientState
                syncingForKind = authBase
                    { syncingDocId = Just docBase.id
                    , syncingItem  = Just localPending
                    , pendingSaves = Map.singleton docBase.id localPending
                    }
            (sKind404, _) <- runUpdateStep envNoop
                (SyncItemCompleted authBase.authSessionSeq docBase.id (Left (ClientApiError 404 (ApiError ErrNotFound "gone" Nothing))))
                syncingForKind
            fmap (.kind) (Map.lookup docBase.id sKind404.syncConflicts) `shouldBe` Just ConflictServerNotFound

            (sKind413, _) <- runUpdateStep envNoop
                (SyncItemCompleted authBase.authSessionSeq docBase.id (Left (ClientApiError 413 (ApiError ErrPayloadTooLarge "too big" Nothing))))
                syncingForKind
            fmap (.kind) (Map.lookup docBase.id sKind413.syncConflicts) `shouldBe` Just ConflictPermanentRejected
            (sPermOpen, _) <- runUpdateStep envNoop (OpenConflictMerge docBase.id) sKind413
            sPermOpen.conflictMerge `shouldBe` Nothing

            -- SelectAllMergeChoices updates all 4 metadata fields
            (sAllTheirs, _) <- runUpdateStep envMerge (SelectAllMergeChoices ChooseTheirs) sMergeOpen
            case sAllTheirs.conflictMerge of
                Just (MergeReady ms) -> do
                    Map.lookup MetaFieldTitle  ms.metadataChoices `shouldBe` Just MetaChooseTheirs
                    Map.lookup MetaFieldFormat ms.metadataChoices `shouldBe` Just MetaChooseTheirs
                    Map.lookup MetaFieldFolder ms.metadataChoices `shouldBe` Just MetaChooseTheirs
                    Map.lookup MetaFieldTags   ms.metadataChoices `shouldBe` Just MetaChooseTheirs
                other -> expectationFailure ("Expected MergeReady, got: " <> show other)

            -- View rendering: 404 banner hides merge button; merge modal renders metadata diff and ChooseCustom textarea
            let html404 :: Text
                html404 = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () st404 (viewClient jaMessages st404)))
            html404 `shouldSatisfy` (not . Txt.isInfixOf jaMessages.actionOpenConflictMerge)

            (sCustomSelected, _) <- runUpdateStep envMerge (SelectMergeChoice 0 (ChooseCustom "編集テスト")) sMergeOpen
            let htmlMerge :: Text
                htmlMerge = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sCustomSelected (viewClient jaMessages sCustomSelected)))
            htmlMerge `shouldSatisfy` Txt.isInfixOf jaMessages.mergeMetadataHeading
            htmlMerge `shouldSatisfy` Txt.isInfixOf "tt-merge-custom-input"

        it "paginates documents via LoadMoreDocuments with deduplication and switches sort order online and offline" $ do
            docA <- mkSampleDocument "doc-pg-a" "Beta"
            docB <- mkSampleDocument "doc-pg-b" "Alpha"
            docC <- mkSampleDocument "doc-pg-c" "Gamma"
            let sA = toDocumentSummary docA
                sB = toDocumentSummary docB
                sC = toDocumentSummary docC
            reqUrlsRef <- newIORef []
            (envPg, _, _) <- mkMockClientEnv $ \ req -> do
                modifyIORef' reqUrlsRef (\ xs -> xs <> [req.url])
                case req.url of
                    "/api/documents?offset=2" ->
                        -- Include duplicate sB to verify deduplication on append
                        pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [sB, sC] 3))))
                    "/api/documents?sort=title_asc" ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [sB, sA, sC] 3))))
                    _ -> pure (Left ("unexpected: " <> req.url))
            authBase <- mkAuthenticatedState
            let page1State :: ClientState
                page1State = authBase
                    { documentSummaries = [sA, sB]
                    , totalDocuments    = 3
                    , serverListOffset  = 2
                    }
            -- View renders Load More button when loaded < total
            let htmlPage1 :: Text
                htmlPage1 = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () page1State (viewClient jaMessages page1State)))
            htmlPage1 `shouldSatisfy` Txt.isInfixOf jaMessages.actionLoadMoreDocuments

            -- LoadMoreDocuments requests offset=2 and appends deduplicated docC
            (sPage2, _) <- runActionQueue envPg [LoadMoreDocuments] page1State
            map (.id) sPage2.documentSummaries `shouldBe` [docA.id, docB.id, docC.id]
            sPage2.totalDocuments `shouldBe` 3
            sPage2.isLoadingMoreDocuments `shouldBe` False

            -- SelectSortOrder triggers sorted API fetch
            (sSorted, _) <- runActionQueue envPg [SelectSortOrder SortTitleAsc] sPage2
            sSorted.filterState.sortOrder `shouldBe` SortTitleAsc
            map (.id) sSorted.documentSummaries `shouldBe` [docB.id, docA.id, docC.id]
            urls <- readIORef reqUrlsRef
            urls `shouldBe` ["/api/documents?offset=2", "/api/documents?sort=title_asc"]

            -- Offline SelectSortOrder re-sorts cachedDocuments locally without HTTP
            uid <- mkSampleUserId "user-alice"
            let offlineSt :: ClientState
                offlineSt = authBase
                    { networkStatus   = NetworkOffline
                    , cachedDocuments = Map.fromList
                        [ (docA.id, CachedDocument uid docA sampleUtcTime)
                        , (docB.id, CachedDocument uid docB sampleUtcTime)
                        , (docC.id, CachedDocument uid docC sampleUtcTime)
                        ]
                    }
            (sOffSorted, _) <- runActionQueue envPg [SelectSortOrder SortTitleDesc] offlineSt
            map (.id) sOffSorted.documentSummaries `shouldBe` [docC.id, docA.id, docB.id]

            -- ClearFilters preserves selected sortOrder, and offline applyLocalCachedList invalidates stale in-flight MoreDocumentsLoaded
            let staleSeq :: Int
                staleSeq = sOffSorted.listRequestSeq - 1
            (sIgnoredStale, _) <- runUpdateStep envPg
                (MoreDocumentsLoaded sOffSorted.authSessionSeq staleSeq 0 (Right (DocumentListResponse [sA] 1)))
                sOffSorted
            map (.id) sIgnoredStale.documentSummaries `shouldBe` [docC.id, docA.id, docB.id]
            (sCleared, _) <- runActionQueue envPg [ClearFilters] (sOffSorted { filterState = sOffSorted.filterState { searchInput = "x" } })
            sCleared.filterState.sortOrder `shouldBe` SortTitleDesc
            sCleared.filterState.searchInput `shouldBe` ""

    describe "M13 closed registration health sync" $ do
        it "forces AuthModeLogin, blocks SwitchAuthMode AuthModeRegister, and hides register tab when registration_enabled is false" $ do
            (env, _, _) <- mkMockClientEnv (\ _ -> pure (Left "unexpected"))
            let baseState :: ClientState
                baseState = (initialClientState bundledExtensions)
                    { authState = AuthUnauthenticated (emptyAuthFormState { mode = AuthModeRegister })
                    }

                closedHealth :: HealthStatus
                closedHealth = HealthStatus
                    { status              = "ok"
                    , registrationEnabled = False
                    }
            (sClosed, _) <- runUpdateStep env (HealthChecked (Right closedHealth)) baseState
            sClosed.registrationEnabled `shouldBe` False
            case sClosed.authState of
                AuthUnauthenticated f -> f.mode `shouldBe` AuthModeLogin
                other                 -> expectationFailure ("Expected AuthUnauthenticated, got: " <> show other)

            (sStillLogin, _) <- runUpdateStep env (SwitchAuthMode AuthModeRegister) sClosed
            case sStillLogin.authState of
                AuthUnauthenticated f -> f.mode `shouldBe` AuthModeLogin
                other                 -> expectationFailure ("Expected AuthUnauthenticated, got: " <> show other)

            let htmlClosed :: Text
                htmlClosed = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sStillLogin (viewClient jaMessages sStillLogin)))
            htmlClosed `shouldSatisfy` (not . Txt.isInfixOf "role=\"tablist\"")

            let htmlOpen :: Text
                htmlOpen = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () baseState (viewClient jaMessages baseState)))
            htmlOpen `shouldSatisfy` Txt.isInfixOf "role=\"tablist\""

            -- HealthChecked (Left ...) preserves registrationEnabled (both True and False)
            (sErrFromTrue, _) <- runUpdateStep env (HealthChecked (Left (ClientNetworkError "offline"))) baseState
            sErrFromTrue.registrationEnabled `shouldBe` True
            (sErrFromFalse, _) <- runUpdateStep env (HealthChecked (Left (ClientNetworkError "offline"))) sStillLogin
            sErrFromFalse.registrationEnabled `shouldBe` False

            -- registrationEnabled = False survives AuthSessionChecked (Left 401) and LoggedOut
            let unauthErr :: ApiClientError
                unauthErr = ClientApiError 401 (ApiError ErrUnauthorized "unauth" Nothing)
            (sAfter401, _) <- runUpdateStep env (AuthSessionChecked sStillLogin.authSessionSeq (Left unauthErr)) sStillLogin
            sAfter401.registrationEnabled `shouldBe` False
            (sAfterLogout, _) <- runUpdateStep env (LoggedOut sStillLogin.authSessionSeq (Right ())) sStillLogin
            sAfterLogout.registrationEnabled `shouldBe` False

            -- HealthChecked (Right healthOk) re-enables register tab
            (sReopened, _) <- runUpdateStep env (HealthChecked (Right healthOk)) sAfterLogout
            sReopened.registrationEnabled `shouldBe` True
            (sCanSwitchReg, _) <- runUpdateStep env (SwitchAuthMode AuthModeRegister) sReopened
            case sCanSwitchReg.authState of
                AuthUnauthenticated f -> f.mode `shouldBe` AuthModeRegister
                other                 -> expectationFailure ("Expected AuthUnauthenticated, got: " <> show other)

    describe "M13 account settings modal (profile, password, revoke-all)" $ do
        it "updates display name, handles password change (including wrong current_password without logout), and revokes all sessions" $ do
            authBase <- mkAuthenticatedState
            rotatedSession <- mkSampleAuthSession "user-alice" "alice" (Just "新アリス")
            newCsrf <- expectRight (mkCsrfToken "99DEQpj8HBSa-_TImW-5JCeuQeRkm5NMpJWZG3hSuZZ")
            let rotatedWithNewCsrf :: AuthSessionResponse
                rotatedWithNewCsrf = rotatedSession { csrfToken = newCsrf }
            (env, _, _) <- mkMockClientEnv $ \ req ->
                case (req.method, req.url) of
                    (MethodPut, "/api/auth/profile") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict rotatedSession.user)))
                    (MethodPut, "/api/auth/password") ->
                        case req.body of
                            Just b | BS.isInfixOf "wrong-cur" b ->
                                pure (Right (mkHttpResponse 401 (encodeStrict (ApiError ErrUnauthorized "bad current" (Just "current_password")))))
                            _ ->
                                pure (Right (mkHttpResponse 200 (encodeStrict rotatedWithNewCsrf)))
                    (MethodPost, "/api/auth/sessions/revoke-all") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (RevokeSessionsResponse 2))))
                    _ -> pure (Left ("unexpected: " <> req.url))

            -- 1. Open modal and verify HTML renders account settings dialog
            (sOpen, _) <- runUpdateStep env ToggleAccountSettings authBase
            sOpen.accountSettings.accountModalOpen `shouldBe` True
            sOpen.accountSettings.accountDisplayNameInput `shouldBe` "アリス"
            let modalHtml :: Text
                modalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sOpen (viewClient jaMessages sOpen)))
            modalHtml `shouldSatisfy` Txt.isInfixOf "tt-account-modal"

            -- 2. Update display name
            (sProf, _) <- runActionQueue env [InputAccountDisplayName "新アリス", SubmitAccountProfile] sOpen
            fmap (fmap toText . (.user.displayName)) (currentAuthSession sProf) `shouldBe` Just (Just "新アリス")
            statusNoticeMessage sProf `shouldBe` Just jaMessages.noticeProfileUpdated

            -- 3. Wrong current password returns 401 field="current_password" and does NOT log out
            (sBadPw, _) <- runActionQueue env
                [ InputCurrentPassword "wrong-cur"
                , InputNewPassword "new-secret-pass-1"
                , InputNewPasswordConfirm "new-secret-pass-1"
                , SubmitChangePassword
                ]
                sProf
            currentAuthSession sBadPw `shouldSatisfy` isJust
            sBadPw.accountSettings.panelError `shouldBe` Just jaMessages.errCurrentPasswordIncorrect

            -- 4. Valid password change updates csrfToken and clears password inputs
            (sGoodPw, _) <- runActionQueue env
                [ InputCurrentPassword "correct-cur"
                , InputNewPassword "new-secret-pass-1"
                , InputNewPasswordConfirm "new-secret-pass-1"
                , SubmitChangePassword
                ]
                sBadPw
            fmap (.csrfToken) (currentAuthSession sGoodPw) `shouldBe` Just newCsrf
            sGoodPw.accountSettings.currentPasswordInput `shouldBe` ""
            sGoodPw.accountSettings.newPasswordInput `shouldBe` ""
            statusNoticeMessage sGoodPw `shouldBe` Just jaMessages.noticePasswordChanged

            -- 5. ConfirmRevokeAllSessions logs out to AuthUnauthenticated
            (sRevoked, _) <- runActionQueue env [RequestRevokeAllSessions, ConfirmRevokeAllSessions] sGoodPw
            case sRevoked.authState of
                AuthUnauthenticated{} -> pure ()
                other                 -> expectationFailure ("Expected AuthUnauthenticated, got: " <> show other)
            statusNoticeMessage sRevoked `shouldBe` Just jaMessages.noticeAllSessionsRevoked

        it "redacts AccountSettingsState passwords, validates client inputs, blocks close while busy, logs out on true 401, and disables button in AuthOfflineCached" $ do
            authBase <- mkAuthenticatedState
            (env, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 401 (encodeStrict (ApiError ErrUnauthorized "session expired" Nothing)))))

            -- Show redacts password inputs
            (sTyped, _) <- runActionQueue env
                [ ToggleAccountSettings
                , InputCurrentPassword "super-secret-cur"
                , InputNewPassword "super-secret-new"
                , InputNewPasswordConfirm "different-new"
                ]
                authBase
            let shownAcc :: Text
                shownAcc = Txt.pack (show sTyped.accountSettings)
            shownAcc `shouldSatisfy` (not . Txt.isInfixOf "super-secret-cur")
            shownAcc `shouldSatisfy` (not . Txt.isInfixOf "super-secret-new")
            shownAcc `shouldSatisfy` (not . Txt.isInfixOf "different-new")

            -- Client-side validation: password mismatch, short password, control-char display name
            (sMismatch, _) <- runUpdateStep env SubmitChangePassword sTyped
            sMismatch.accountSettings.panelError `shouldBe` Just jaMessages.valPasswordMismatch

            (sShortPw, _) <- runActionQueue env [InputNewPassword "short77", InputNewPasswordConfirm "short77", SubmitChangePassword] sTyped
            sShortPw.accountSettings.panelError `shouldSatisfy` isJust

            (sBadDisp, _) <- runActionQueue env [InputAccountDisplayName "bad\nname", SubmitAccountProfile] sTyped
            sBadDisp.accountSettings.panelError `shouldSatisfy` isJust

            -- Closing modal clears passwords, but closing while busy is blocked
            let sBusy :: ClientState
                sBusy = sTyped { accountSettings = sTyped.accountSettings { isSavingProfile = True } }
            (sStillOpen, _) <- runUpdateStep env ToggleAccountSettings sBusy
            sStillOpen.accountSettings.accountModalOpen `shouldBe` True

            (sClosed, _) <- runUpdateStep env ToggleAccountSettings sTyped
            sClosed.accountSettings.accountModalOpen `shouldBe` False
            sClosed.accountSettings.currentPasswordInput `shouldBe` ""

            -- True session-expired 401 (field = Nothing) on PUT /api/auth/password logs out
            (sExpired, _) <- runActionQueue env
                [ ToggleAccountSettings
                , InputCurrentPassword "valid-cur"
                , InputNewPassword "valid-new-123"
                , InputNewPasswordConfirm "valid-new-123"
                , SubmitChangePassword
                ]
                authBase
            case sExpired.authState of
                AuthUnauthenticated{} -> pure ()
                other                 -> expectationFailure ("Expected AuthUnauthenticated on session-expired 401, got: " <> show other)

            -- AuthOfflineCached renders span.tt-user-pill without tt-user-pill-btn
            let offlineAuthSt :: ClientState
                offlineAuthSt = authBase
                    { authState = case authBase.authState of
                        AuthAuthenticated sess -> AuthOfflineCached sess.user
                        other                  -> other
                    }
                offlineHtml :: Text
                offlineHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () offlineAuthSt (viewClient jaMessages offlineAuthSt)))
            offlineHtml `shouldSatisfy` Txt.isInfixOf "tt-user-pill"
            offlineHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-user-pill-btn")

        it "supports M14 Phase 1: bodyDirty debounce flush, incremental dirty flags, and debounced ModeSplit preview" $ do
            -- 1. EditorBridge decodes bodyDirty and pending body payloads with docId/syncVersion
            let dirtyJson :: Text
                dirtyJson = "{\"type\":\"bodyDirty\",\"stats\":{\"lineCount\":2,\"charCount\":9,\"cursorLine\":2,\"cursorCol\":4},\"docId\":\"doc-m14-p1\",\"syncVersion\":1}"
            decodeEditorEventJson dirtyJson
                `shouldBe` Right (EvtBodyDirty (EditorStats 2 9 2 4 0 0 9 0) (Just "doc-m14-p1") (Just 1))
            decodePendingBodyJson "" `shouldBe` Nothing
            decodePendingBodyJson "{\"body\":\"最新の本文\",\"stats\":{\"lineCount\":1,\"charCount\":5,\"cursorLine\":1,\"cursorCol\":6},\"docId\":\"doc-m14-p1\",\"syncVersion\":1}"
                `shouldBe` Just (PendingEditorBody "最新の本文" (EditorStats 1 5 1 6 0 0 5 0) (Just "doc-m14-p1") (Just 1))

            -- 2. EvtBodyDirty marks document dirty immediately and flushes pending body before SaveCurrentDocument
            doc <- mkSampleDocument "doc-m14-p1" "M14P1"
            authBase <- mkAuthenticatedState
            guardLogRef <- newIORef ([] :: [Bool])
            savedBodyRef <- newIORef ("" :: Text)
            let sOpen :: ClientState
                sOpen = applyDocumentCreated jaMessages (Right doc) authBase
            pendingRef <- newIORef (Just (PendingEditorBody "デバウンス中の本文" (EditorStats 1 9 1 10 0 0 9 0) (Just (toText doc.id)) (Just sOpen.editorSyncVersion)))
            (baseEnv, _, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodPut, _) -> do
                    case req.body >>= Aeson.decodeStrict' of
                        Just (Aeson.Object obj) -> case Aeson.fromJSON (Aeson.Object obj) :: Aeson.Result UpdateDocumentRequest of
                            Aeson.Success upd -> writeIORef savedBodyRef (toText upd.body)
                            Aeson.Error _     -> pure ()
                        _ -> pure ()
                    let savedDoc :: Document
                        savedDoc = withDocBody (DocumentBody "デバウンス中の本文") doc
                    pure (Right (mkHttpResponse 200 (encodeStrict savedDoc)))
                _ -> pure (Right (mkHttpResponse 200 "{}"))
            let env :: ClientEnv
                env = baseEnv
                    { consumePendingBody = do
                        mVal <- readIORef pendingRef
                        writeIORef pendingRef Nothing
                        pure mVal
                    , offlineStore = baseEnv.offlineStore
                        { setBeforeUnloadGuard = \ enabled -> modifyIORef' guardLogRef (\ xs -> xs <> [enabled])
                        }
                    }

            -- Stale docId / syncVersion events are ignored so delayed callbacks never corrupt another document
            let staleDocEvt :: ClientState
                staleDocEvt = applyEditorEvent (EvtBodyChanged "別文書" emptyEditorStats (Just "other-doc") (Just sOpen.editorSyncVersion)) sOpen
                staleVerEvt :: ClientState
                staleVerEvt = applyEditorEvent (EvtBodyChanged "旧バージョン" emptyEditorStats (Just (toText doc.id)) (Just (sOpen.editorSyncVersion + 99))) sOpen
            staleDocEvt.draft.body `shouldBe` doc.body
            staleVerEvt.draft.body `shouldBe` doc.body

            -- Trashed document ignores EvtBodyDirty
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleUtcTime) doc
                sTrashed :: ClientState
                sTrashed = applyDocumentCreated jaMessages (Right trashedDoc) authBase
            (applyEditorEvent (EvtBodyDirty emptyEditorStats Nothing Nothing) sTrashed).hasPendingEditorBody `shouldBe` False

            -- First keystroke emits lightweight EvtBodyDirty -> dirty & beforeunload guard immediately True
            (sDirty, _) <- runUpdateStep env (EditorEventReceived (EvtBodyDirty (EditorStats 1 9 1 10 0 0 9 0) (Just (toText doc.id)) (Just sOpen.editorSyncVersion))) sOpen
            sDirty.hasPendingEditorBody `shouldBe` True
            isCurrentDocumentDirty sDirty `shouldBe` True
            sDirty.lastBeforeUnloadGuard `shouldBe` True
            readIORef guardLogRef `shouldReturn` [True]

            -- Clicking Save while body sync is still debounced pulls latest body before PUT
            (sSaved, _) <- runActionQueue env [SaveCurrentDocument] sDirty
            readIORef savedBodyRef `shouldReturn` "デバウンス中の本文"
            sSaved.hasPendingEditorBody `shouldBe` False
            isCurrentDocumentDirty sSaved `shouldBe` False
            sSaved.lastBeforeUnloadGuard `shouldBe` False

            -- Saving while a new debounced edit is pending preserves hasPendingEditorBody
            let sInFlightWithPending :: ClientState
                sInFlightWithPending = sSaved
                    { savingDocument       = Just (doc.id, sSaved.draft)
                    , hasPendingEditorBody = True
                    }
                sSavedKeepPending :: ClientState
                sSavedKeepPending = applyDocumentSaved jaMessages doc.id (Right (withDocBody (DocumentBody "デバウンス中の本文") doc)) sInFlightWithPending
            sSavedKeepPending.hasPendingEditorBody `shouldBe` True
            isCurrentDocumentDirty sSavedKeepPending `shouldBe` True

            -- PendingBodySynced Nothing clears hasPendingEditorBody and proceeds with next action
            (sPendingNothing, _) <- runUpdateStep env (PendingBodySynced (SetEditorViewMode ModePreview) Nothing) sDirty
            sPendingNothing.hasPendingEditorBody `shouldBe` False
            sPendingNothing.editorViewMode `shouldBe` ModePreview

            -- 3. Incremental dirty flags track metadata separately from body
            (sTitleChanged, _) <- runUpdateStep env (UpdateDraftTitle "別タイトル") sSaved
            sTitleChanged.draftMetaDirty `shouldBe` True
            sTitleChanged.draftBodyDirty `shouldBe` False
            isCurrentDocumentDirty sTitleChanged `shouldBe` True
            (sTitleReverted, _) <- runUpdateStep env (UpdateDraftTitle (toText doc.title)) sTitleChanged
            sTitleReverted.draftMetaDirty `shouldBe` False
            isCurrentDocumentDirty sTitleReverted `shouldBe` False

            -- 4. ModeSplit debounces Markdown preview re-parsing via FlushSplitPreview sequence numbers
            (sSplit, _) <- runUpdateStep env (SetEditorViewMode ModeSplit) sTitleReverted
            sSplit.hasCachedPreview `shouldBe` True
            sSplit.cachedPreviewSource `shouldBe` "デバウンス中の本文"
            (sTyped1, emitted1) <- runUpdateStep env (EditorEventReceived (EvtBodyChanged "# 1回目" (EditorStats 1 5 1 6 0 0 5 0) Nothing Nothing)) sSplit
            -- Preview cache is NOT synchronously re-parsed in ModeSplit, and View renders cached AST
            sTyped1.cachedPreviewSource `shouldBe` "デバウンス中の本文"
            let splitHtmlBeforeFlush :: Text
                splitHtmlBeforeFlush = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () sTyped1 (viewClient jaMessages sTyped1)))
            splitHtmlBeforeFlush `shouldSatisfy` Txt.isInfixOf "デバウンス中の本文"
            splitHtmlBeforeFlush `shouldSatisfy` (not . Txt.isInfixOf "<h1>1回目</h1>")

            let seq1 :: Int
                seq1 = sTyped1.previewDebounceSeq
            emitted1 `shouldSatisfy` elem (FlushSplitPreview seq1)

            (sTyped2, emitted2) <- runUpdateStep env (EditorEventReceived (EvtBodyChanged "# 2回目" (EditorStats 1 5 1 6 0 0 5 0) Nothing Nothing)) sTyped1
            let seq2 :: Int
                seq2 = sTyped2.previewDebounceSeq
            seq2 `shouldBe` seq1 + 1
            emitted2 `shouldSatisfy` elem (FlushSplitPreview seq2)

            -- Stale FlushSplitPreview is ignored
            (sAfterStaleFlush, _) <- runUpdateStep env (FlushSplitPreview seq1) sTyped2
            sAfterStaleFlush.cachedPreviewSource `shouldBe` "デバウンス中の本文"

            -- Latest FlushSplitPreview updates cachedPreviewSource & cachedPreviewBlocks
            (sAfterLatestFlush, _) <- runUpdateStep env (FlushSplitPreview seq2) sAfterStaleFlush
            sAfterLatestFlush.cachedPreviewSource `shouldBe` "# 2回目"
            sAfterLatestFlush.cachedPreviewBlocks `shouldBe` parseMarkdownLocated "# 2回目"

        it "supports M14 Phase 2: fetch envelope without double-JSON, timeout meta, on-demand cached_docs, and LRU eviction" $ do
            -- 1. Ffi fetch meta + lightweight envelope (no double-JSON escaping of large bodies)
            let metaJson :: Text
                metaJson = encodeFetchMetaJson "PUT" [("Content-Type", "application/json")] defaultFetchTimeoutMs
            metaJson `shouldSatisfy` Txt.isInfixOf "\"method\":\"PUT\""
            metaJson `shouldSatisfy` Txt.isInfixOf ("\"timeoutMs\":" <> Txt.pack (show defaultFetchTimeoutMs))
            metaJson `shouldSatisfy` (not . Txt.isInfixOf "\"body\"")
            decodeFetchEnvelope "OK\n200\n{\"line1\":\"a\\nb\"}\nsecond"
                `shouldBe` RawFetchOk 200 Nothing (TxtEnc.encodeUtf8 "{\"line1\":\"a\\nb\"}\nsecond")
            decodeFetchEnvelope "OK\n204\n" `shouldBe` RawFetchOk 204 Nothing ""
            decodeFetchEnvelope "OK\n200\n\nbody" `shouldBe` RawFetchOk 200 Nothing "\nbody"
            decodeFetchEnvelope "ERR\nRequest timed out after 30000ms"
                `shouldBe` RawFetchFailed "Request timed out after 30000ms"
            decodeFetchEnvelope "ERR\n" `shouldBe` RawFetchFailed "Network request failed"
            decodeFetchEnvelope "OK\nabc\nbody" `shouldBe` RawFetchFailed "Malformed JSFFI fetch status envelope"
            decodeFetchEnvelope "BAD"
                `shouldBe` RawFetchFailed "Malformed JSFFI fetch envelope"

            -- 2. In-memory LRU eviction tracks access order, protects pinned IDs, and handles boundaries
            uid <- expectRight (mkUserId "user-m14-lru")
            bobUid <- expectRight (mkUserId "user-m14-bob")
            doc1 <- mkSampleDocument "doc-lru-1" "LRU 1"
            doc2 <- mkSampleDocument "doc-lru-2" "LRU 2"
            doc3 <- mkSampleDocument "doc-lru-3" "LRU 3"
            let t1 :: UTCTime
                t1 = UTCTime (fromGregorian 2026 11 20) (secondsToDiffTime 100)
                t2 :: UTCTime
                t2 = UTCTime (fromGregorian 2026 11 20) (secondsToDiffTime 200)
                t3 :: UTCTime
                t3 = UTCTime (fromGregorian 2026 11 20) (secondsToDiffTime 300)
                c1 :: CachedDocument
                c1 = CachedDocument uid doc1 t1
                c2 :: CachedDocument
                c2 = CachedDocument uid doc2 t2
                c3 :: CachedDocument
                c3 = CachedDocument uid doc3 t3
                -- Access order: c1 at tick 1, c2 at tick 2, then re-touch c1 at tick 5 -> inserting c3 with limit 2 evicts c2
                (m1, o1) = insertCachedDocumentLru 2 Set.empty Map.empty 1 c1 Map.empty
                (m2, o2) = insertCachedDocumentLru 2 Set.empty o1 2 c2 m1
                (m2t, o2t) = insertCachedDocumentLru 2 Set.empty o2 5 c1 m2
                (m3, o3) = insertCachedDocumentLru 2 Set.empty o2t 6 c3 m2t
                -- Protect all existing keys: no eviction occurs even if over limit
                (mProtected, _) = insertCachedDocumentLru 1 (Set.fromList [doc1.id, doc2.id]) o2 3 c3 m2
                -- maxEntries <= 0 clamps to 1
                (mClamped, _) = insertCachedDocumentLru 0 Set.empty o2 3 c3 m2
            Map.keysSet m3 `shouldBe` Set.fromList [doc1.id, doc3.id]
            Map.keysSet o3 `shouldBe` Set.fromList [doc1.id, doc3.id]
            Map.keysSet mProtected `shouldBe` Set.fromList [doc1.id, doc2.id, doc3.id]
            Map.keysSet mClamped `shouldBe` Set.singleton doc3.id

            -- 3. Decode cached summary list and single item JSON payloads (including error JSON and owner filtering)
            let cs1 :: CachedDocumentSummary
                cs1 = CachedDocumentSummary uid (toDocumentSummary doc1) t1
                sumJson :: Text
                sumJson = TxtEnc.decodeUtf8Lenient $ LazyBS.toStrict $ Aeson.encode $ Aeson.object
                    [ "ok"    Aeson..= True
                    , "items" Aeson..=
                        [ Aeson.object
                            [ "ownerId"  Aeson..= cs1.ownerId
                            , "cachedAt" Aeson..= cs1.cachedAt
                            , "summary"  Aeson..= cs1.summary
                            ]
                        ]
                    ]
            decodeCachedDocumentSummaryListJson sumJson `shouldBe` Right [cs1]
            decodeCachedDocumentSummaryListJson "{\"ok\":false,\"error\":\"idb err\"}" `shouldBe` Left "idb err"
            map (.id) (filterCachedSummariesSorted uid StatusActive "LRU" Nothing Nothing True SortUpdatedDesc [cs1, toCachedDocumentSummary c2, CachedDocumentSummary bobUid (toDocumentSummary doc3) t3])
                `shouldBe` [doc1.id, doc2.id]
            let itemJson :: Text
                itemJson = TxtEnc.decodeUtf8Lenient $ LazyBS.toStrict $ Aeson.encode $ Aeson.object
                    [ "ok"   Aeson..= True
                    , "item" Aeson..= c1
                    ]
            decodeCachedDocumentMaybeJson itemJson `shouldBe` Right (Just c1)
            decodeCachedDocumentMaybeJson "{\"ok\":true,\"item\":null}" `shouldBe` Right Nothing
            decodeCachedDocumentMaybeJson "{\"ok\":false,\"error\":\"read failed\"}" `shouldBe` Left "read failed"

            -- 4. OfflineSummariesLoaded keeps full cachedDocuments empty and opens documents on-demand via getCachedDocument
            authBase <- mkAuthenticatedState
            let authUid :: UserId
                authUid = fromMaybe uid (currentUserId authBase)
                cAuth1 :: CachedDocument
                cAuth1 = CachedDocument authUid (withDocBody (DocumentBody "オンデマンド取得本文") doc1) t1
                cBob1 :: CachedDocument
                cBob1 = CachedDocument bobUid (withDocBody (DocumentBody "他ユーザー本文") doc1) t1
            fetchedIdsRef <- newIORef ([] :: [DocumentId])
            (baseEnv, _, _, _, _, exportsRef) <- mkFullMockClientEnv (\ _ -> pure (Left "offline")) (pure (Right [])) (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { listCachedDocumentSummaries = pure (Right [toCachedDocumentSummary cAuth1])
                        , listCachedDocuments = pure (Right [cAuth1, CachedDocument authUid (withDocDeletedAt (Just sampleUtcTime) doc2) t2])
                        , getCachedDocument = \ _ did -> do
                            modifyIORef' fetchedIdsRef (\ xs -> xs <> [did])
                            pure (Right (if did == doc1.id then Just cAuth1 else Nothing))
                        }
                    }
                sOffline :: ClientState
                sOffline = authBase
                    { networkStatus         = NetworkOffline
                    , isServingOfflineCache = True
                    }
            (sLoadedSum, _) <- runActionQueue env
                [OfflineSummariesLoaded authBase.authSessionSeq (Right [toCachedDocumentSummary cAuth1]) (Right []) (Right [])]
                sOffline
            Map.size sLoadedSum.cachedDocSummaries `shouldBe` 1
            Map.size sLoadedSum.cachedDocuments `shouldBe` 0
            map (.id) sLoadedSum.documentSummaries `shouldBe` [doc1.id]

            -- Opening document offline fetches full body on demand via getCachedDocument
            (sOpened, _) <- runActionQueue env [RequestOpenDocument doc1.id] sLoadedSum
            readIORef fetchedIdsRef `shouldReturn` [doc1.id]
            fmap (.body) sOpened.selectedDocument `shouldBe` Just (DocumentBody "オンデマンド取得本文")
            Map.member doc1.id sOpened.cachedDocuments `shouldBe` True

            -- CachedDocumentLoaded guards: wrong owner, stale openingDocumentId, stale authSessionSeq, missing item
            (sWrongOwner, _) <- runUpdateStep env
                (CachedDocumentLoaded authBase.authSessionSeq doc1.id False Nothing (Right (Just cBob1)))
                (sLoadedSum { openingDocumentId = Just doc1.id })
            sWrongOwner.selectedDocument `shouldBe` Nothing
            sWrongOwner.lastError `shouldBe` Just jaMessages.errNotFoundMessage

            (sStaleOpen, _) <- runUpdateStep env
                (CachedDocumentLoaded authBase.authSessionSeq doc1.id False Nothing (Right (Just cAuth1)))
                (sLoadedSum { openingDocumentId = Just doc2.id })
            sStaleOpen.selectedDocument `shouldBe` Nothing

            (sStaleSeq, _) <- runUpdateStep env
                (CachedDocumentLoaded (authBase.authSessionSeq + 99) doc1.id False Nothing (Right (Just cAuth1)))
                (sLoadedSum { openingDocumentId = Just doc1.id })
            sStaleSeq.selectedDocument `shouldBe` Nothing

            (sDbErr, _) <- runUpdateStep env
                (CachedDocumentLoaded authBase.authSessionSeq doc1.id False Nothing (Left "disk io error"))
                (sLoadedSum { openingDocumentId = Just doc1.id })
            sDbErr.lastError `shouldSatisfy` maybe False (Txt.isInfixOf "disk io error")

            -- DraftsLoaded arriving before OfflineSummariesLoaded still auto-restores via getCachedDocument
            let storedDraft :: StoredDraft
                storedDraft = StoredDraft
                    { docId         = doc1.id
                    , ownerId       = Just authUid
                    , titleInput    = "復元ドラフト"
                    , body          = DocumentBody "未保存ドラフト内容"
                    , format        = FormatMarkdown
                    , folderInput   = ""
                    , tagsInput     = ""
                    , baseUpdatedAt = doc1.updatedAt
                    , savedAt       = sampleLaterUtcTime
                    }
            (sDraftFirst, _) <- runActionQueue env
                [ DraftsLoaded authBase.authSessionSeq (Right [storedDraft])
                , OfflineSummariesLoaded authBase.authSessionSeq (Right [toCachedDocumentSummary cAuth1]) (Right []) (Right [])
                ]
                sOffline
            fmap (.id) sDraftFirst.selectedDocument `shouldBe` Just doc1.id
            sDraftFirst.draft.body `shouldBe` DocumentBody "未保存ドラフト内容"

            -- Offline RequestBulkExport loads active docs on demand and propagates IndexedDB errors
            (sBulkOk, _) <- runActionQueue env [RequestBulkExport] sLoadedSum
            sBulkOk.lastError `shouldBe` Nothing
            bulkExports <- readIORef exportsRef
            length bulkExports `shouldBe` 1

            let envBulkFail :: ClientEnv
                envBulkFail = env
                    { offlineStore = env.offlineStore { listCachedDocumentSummaries = pure (Left "idb unavailable") }
                    }
            (sBulkErr, _) <- runActionQueue envBulkFail [RequestBulkExport] sLoadedSum
            sBulkErr.lastError `shouldSatisfy` maybe False (Txt.isInfixOf "idb unavailable")

            -- Online GET network error falls back on-demand to IndexedDB when summary is known
            writeIORef fetchedIdsRef []
            let sOnlineWithSummary :: ClientState
                sOnlineWithSummary = sLoadedSum
                    { networkStatus         = NetworkOnline
                    , isServingOfflineCache = False
                    }
            (sFallback, _) <- runActionQueue env [RequestOpenDocument doc1.id] sOnlineWithSummary
            readIORef fetchedIdsRef `shouldReturn` [doc1.id]
            fmap (.body) sFallback.selectedDocument `shouldBe` Just (DocumentBody "オンデマンド取得本文")
            statusNoticeMessage sFallback `shouldBe` Just jaMessages.noticeOpenedFromCache

            -- Opening > maxInMemoryCachedDocs documents keeps in-memory cachedDocuments bounded while preserving all summaries
            manyDocs <- mapM (\ i -> mkSampleDocument ("doc-many-" <> Txt.pack (show i)) ("Many " <> Txt.pack (show i))) ([1 .. 10] :: [Int])
            let manyCachedMap :: Map.Map DocumentId CachedDocument
                manyCachedMap = Map.fromList [ (d.id, CachedDocument authUid d t1) | d <- manyDocs ]
                manySummaries :: [CachedDocumentSummary]
                manySummaries = map toCachedDocumentSummary (Map.elems manyCachedMap)
                envMany :: ClientEnv
                envMany = env
                    { offlineStore = env.offlineStore
                        { getCachedDocument = \ _ did -> pure (Right (Map.lookup did manyCachedMap))
                        }
                    }
            (sManyInit, _) <- runActionQueue envMany
                [OfflineSummariesLoaded authBase.authSessionSeq (Right manySummaries) (Right []) (Right [])]
                sOffline
            sManyFinal <- foldM (\ acc d -> fst <$> runActionQueue envMany [RequestOpenDocument d.id] acc) sManyInit manyDocs
            Map.size sManyFinal.cachedDocSummaries `shouldBe` 10
            Map.size sManyFinal.cachedDocuments `shouldSatisfy` (<= 8)

        it "supports M15 Phase 1: pendingSaves protection on online open, startup barrier sync, CmdRenameDocumentId, and unified queuedAt" $ do
            -- 1. EditorBridge encodes CmdRenameDocumentId
            let renameJson :: Text
                renameJson = encodeEditorCommandJson (CmdRenameDocumentId "local-1-1" "doc-server-1")
            renameJson `shouldSatisfy` Txt.isInfixOf "\"type\":\"renameDocumentId\""
            renameJson `shouldSatisfy` Txt.isInfixOf "\"oldDocId\":\"local-1-1\""
            renameJson `shouldSatisfy` Txt.isInfixOf "\"newDocId\":\"doc-server-1\""

            -- 2. Opening a document with pendingSaves online prefers local unsynced copy and never overwrites with stale server body
            doc <- mkSampleDocument "doc-m15-pend" "M15 Pending"
            authBase <- mkAuthenticatedState
            uid <- case currentUserId authBase of
                Just u  -> pure u
                Nothing -> expectRight (mkUserId "user-m15-fallback")
            let pending :: PendingSyncSave
                pending = PendingSyncSave
                    { docId         = doc.id
                    , ownerId       = uid
                    , title         = doc.title
                    , body          = DocumentBody "未同期ローカル最新版"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , baseRevision  = doc.revision
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleLaterUtcTime
                    }
            getCalledRef <- newIORef False
            (envOnline, _, cmdRef) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodGet, _) -> do
                    writeIORef getCalledRef True
                    pure (Right (mkHttpResponse 200 (encodeStrict (withDocBody (DocumentBody "サーバ旧版") doc))))
                _ -> pure (Right (mkHttpResponse 200 "{}"))
            let sWithPending :: ClientState
                sWithPending = authBase
                    { networkStatus = NetworkOnline
                    , pendingSaves  = Map.singleton doc.id pending
                    }
            (sOpenedPending, _) <- runActionQueue envOnline [RequestOpenDocument doc.id] sWithPending
            readIORef getCalledRef `shouldReturn` False
            fmap (.body) sOpenedPending.selectedDocument `shouldBe` Just (DocumentBody "未同期ローカル最新版")

            -- Even if an in-flight GET response arrives while pendingSaves exists, DocumentLoaded protects local unsynced body
            (sDocLoadedWithPending, _) <- runUpdateStep envOnline
                (DocumentLoaded authBase.authSessionSeq doc.id (Right (withDocBody (DocumentBody "サーバ旧版") doc)))
                (sWithPending { openingDocumentId = Just doc.id })
            fmap (.body) sDocLoadedWithPending.selectedDocument `shouldBe` Just (DocumentBody "未同期ローカル最新版")

            -- 3. Startup race barrier: OfflineSummariesLoaded waits for DraftsLoaded during bootstrap so local-create drafts are not orphaned
            localId <- expectRight (mkLocalDocumentId sampleUtcTime 1)
            let localDoc :: Document
                localDoc = Document
                    { id        = localId
                    , title     = doc.title
                    , body      = DocumentBody "オフライン作成本文"
                    , format    = FormatMarkdown
                    , folder    = Nothing
                    , tags      = emptyTagSet
                    , revision  = initialRevisionNumber
                    , createdAt = sampleUtcTime
                    , updatedAt = sampleUtcTime
                    , deletedAt = Nothing
                    }
                localPending :: PendingSyncSave
                localPending = PendingSyncSave
                    { docId         = localId
                    , ownerId       = uid
                    , title         = doc.title
                    , body          = DocumentBody "オフライン作成本文"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , baseRevision  = initialRevisionNumber
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = True
                    , queuedAt      = sampleUtcTime
                    }
                localDraft :: StoredDraft
                localDraft = StoredDraft
                    { docId         = localId
                    , ownerId       = Just uid
                    , titleInput    = toText doc.title
                    , body          = DocumentBody "オフライン作成後の追記ドラフト"
                    , format        = FormatMarkdown
                    , folderInput   = ""
                    , tagsInput     = ""
                    , baseUpdatedAt = sampleUtcTime
                    , savedAt       = sampleLaterUtcTime
                    }
                promotedDoc :: Document
                promotedDoc = Document
                    { id        = doc.id
                    , title     = localDoc.title
                    , body      = localDoc.body
                    , format    = localDoc.format
                    , folder    = localDoc.folder
                    , tags      = localDoc.tags
                    , revision  = localDoc.revision
                    , createdAt = localDoc.createdAt
                    , updatedAt = localDoc.updatedAt
                    , deletedAt = localDoc.deletedAt
                    }
            (envPromoBase, _, cmdRefPromo) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodPost, "/api/documents") -> pure (Right (mkHttpResponse 201 (encodeStrict promotedDoc)))
                (MethodGet, url)
                    | url == "/api/documents/" <> toText doc.id ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (withDocBody (DocumentBody "サーバ確定最新版") promotedDoc))))
                    | otherwise ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [] 0))))
                _ -> pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [] 0))))
            let envPromo :: ClientEnv
                envPromo = envPromoBase
                    { offlineStore = envPromoBase.offlineStore
                        { getCachedDocument = \ _ did -> pure (Right (if did == localId then Just (CachedDocument uid localDoc sampleUtcTime) else Nothing))
                        }
                    }
                sBooting :: ClientState
                sBooting = authBase
                    { offlineStoreLoading = True
                    , draftsLoading       = True
                    }
            -- OfflineSummariesLoaded arrives first: must NOT start POST sync before DraftsLoaded arrives
            -- (even if HealthChecked arrives in between!)
            (sMid0, midActs) <- runUpdateStep envPromo
                (OfflineSummariesLoaded authBase.authSessionSeq (Right [toCachedDocumentSummary (CachedDocument uid localDoc sampleUtcTime)]) (Right [localPending]) (Right []))
                sBooting
            sMid0.offlineStoreLoading `shouldBe` False
            sMid0.syncingDocId `shouldBe` Nothing
            midActs `shouldBe` []
            (sMid, healthActs) <- runUpdateStep envPromo (HealthChecked (Right healthOk)) sMid0
            sMid.syncingDocId `shouldBe` Nothing
            healthActs `shouldBe` []

            -- Once DraftsLoaded arrives, draft is restored and ID promotion sends CmdRenameDocumentId preserving Undo history
            (sPromoted, _) <- runActionQueue envPromo [DraftsLoaded authBase.authSessionSeq (Right [localDraft])] sMid
            fmap (.id) sPromoted.selectedDocument `shouldBe` Just doc.id
            sPromoted.draft.body `shouldBe` DocumentBody "オフライン作成後の追記ドラフト"
            promoCmds <- readIORef cmdRefPromo
            promoCmds `shouldSatisfy` elem (CmdRenameDocumentId (toText localId) (toText doc.id))

            -- Post-promotion EvtBodyChanged with new docId and current editorSyncVersion passes matchesEditorOrigin
            (sEditedAfterPromo, _) <- runUpdateStep envPromo
                (EditorEventReceived (EvtBodyChanged "昇格後の追加入力" emptyEditorStats (Just (toText doc.id)) (Just sPromoted.editorSyncVersion)))
                sPromoted
            sEditedAfterPromo.draft.body `shouldBe` DocumentBody "昇格後の追加入力"

            -- Reverse startup order (DraftsLoaded before OfflineSummariesLoaded) and error non-deadlock
            (sRev1, revActs1) <- runUpdateStep envPromo (DraftsLoaded authBase.authSessionSeq (Right [localDraft])) sBooting
            sRev1.draftsLoading `shouldBe` False
            revActs1 `shouldBe` []
            (sRev2, _) <- runActionQueue envPromo
                [OfflineSummariesLoaded authBase.authSessionSeq (Left "idb err") (Right []) (Right [])]
                sRev1
            sRev2.offlineStoreLoading `shouldBe` False

            -- After pendingSaves clears, online RequestOpenDocument fetches fresh server version normally
            (sReopened, _) <- runActionQueue envPromo [RequestOpenDocument doc.id] (sPromoted { selectedDocument = Nothing, draft = emptyEditorDraft, draftBodyDirty = False, draftMetaDirty = False })
            fmap (.body) sReopened.selectedDocument `shouldBe` Just (DocumentBody "サーバ確定最新版")

            -- Manual SaveCurrentDocument on local-created doc sends CmdRenameDocumentId
            writeIORef cmdRefPromo []
            let sLocalSelected :: ClientState
                sLocalSelected = (applyDocumentCreated jaMessages (Right localDoc) authBase)
                    { pendingSaves = Map.singleton localId localPending
                    }
            (sManualPromoted, _) <- runActionQueue envPromo [SaveCurrentDocument] sLocalSelected
            fmap (.id) sManualPromoted.selectedDocument `shouldBe` Just doc.id
            manualCmds <- readIORef cmdRefPromo
            manualCmds `shouldSatisfy` elem (CmdRenameDocumentId (toText localId) (toText doc.id))

            -- applyPendingSaveToDocument preserves cached revision while overriding body
            let cachedOlder :: CachedDocument
                cachedOlder = CachedDocument uid (withDocBody (DocumentBody "キャッシュ旧版") doc) sampleUtcTime
                sWithCacheAndPending :: ClientState
                sWithCacheAndPending = sWithPending
                    { cachedDocuments = Map.singleton doc.id cachedOlder
                    }
            (sMergedOpen, _) <- runActionQueue envOnline [RequestOpenDocument doc.id] sWithCacheAndPending
            fmap (.body) sMergedOpen.selectedDocument `shouldBe` Just (DocumentBody "未同期ローカル最新版")
            fmap (.revision) sMergedOpen.selectedDocument `shouldBe` Just doc.revision

            -- 4. Offline save unifies in-memory pendingSaves.queuedAt with getCurrentUtcTime (sampleLaterUtcTime)
            writeIORef cmdRef []
            let sCleanOffline :: ClientState
                sCleanOffline = (applyDocumentCreated jaMessages (Right doc) authBase)
                    { networkStatus = NetworkOffline
                    }
            (sQueued, _) <- runActionQueue envOnline
                [ EditorEventReceived (EvtBodyChanged "オフライン保存で時刻統一" emptyEditorStats Nothing Nothing)
                , SaveCurrentDocument
                ]
                sCleanOffline
            fmap (.queuedAt) (Map.lookup doc.id sQueued.pendingSaves) `shouldBe` Just sampleLaterUtcTime

            -- PendingSavePersisted reports write error and ignores stale authSessionSeq
            (sPersistErr, _) <- runUpdateStep envOnline
                (PendingSavePersisted authBase.authSessionSeq doc.id sampleLaterUtcTime (Left "quota exceeded") (Right ()))
                sQueued
            sPersistErr.lastError `shouldSatisfy` maybe False (Txt.isInfixOf "quota exceeded")
            (sPersistStale, _) <- runUpdateStep envOnline
                (PendingSavePersisted (authBase.authSessionSeq + 99) doc.id sampleUtcTime (Left "ignored") (Right ()))
                sQueued
            sPersistStale.lastError `shouldBe` Nothing

        it "supports M15 Phase 2: IndexedDB failure beforeunload protection, putCachedDocument error handling, and AuthOfflineCached modal/UI safety" $ do
            -- 1. Offline save keeps beforeunload guard active while IndexedDB write is in flight and rolls back cleanly on QuotaExceededError
            doc <- mkSampleDocument "doc-m15-p2" "M15 P2"
            authBase <- mkAuthenticatedState
            guardLogRef <- newIORef ([] :: [Bool])
            (baseEnv, _, _) <- mkMockClientEnv (\ _ -> pure (Left "offline"))
            let envFail :: ClientEnv
                envFail = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { putPendingSave       = \ _ -> pure (Left "QuotaExceededError")
                        , putCachedDocument    = \ _ -> pure (Left "QuotaExceededError")
                        , setBeforeUnloadGuard = \ enabled -> modifyIORef' guardLogRef (\ xs -> xs <> [enabled])
                        }
                    }
                sEditedOffline :: ClientState
                sEditedOffline =
                    let opened :: ClientState
                        opened = (applyDocumentCreated jaMessages (Right doc) authBase) { networkStatus = NetworkOffline }
                    in  applyEditorEvent (EvtBodyChanged "重要データ" emptyEditorStats Nothing Nothing) opened

            -- Step 1: SaveCurrentDocument increments pendingOfflineWrites so beforeunload guard stays True before IndexedDB finishes
            (sSavingIdb, actsIdb) <- runUpdateStep envFail SaveCurrentDocument sEditedOffline
            sSavingIdb.pendingOfflineWrites `shouldBe` 1
            shouldGuardUnload sSavingIdb `shouldBe` True
            sSavingIdb.lastBeforeUnloadGuard `shouldBe` True
            readIORef guardLogRef `shouldReturn` [True]

            -- Step 2: QuotaExceededError rolls back selectedDocument & pendingSaves, keeps dirty even after subsequent editor event, and preserves beforeunload guard
            (sAfterFail, _) <- runActionQueue envFail actsIdb sSavingIdb
            sAfterFail.pendingOfflineWrites `shouldBe` 0
            Set.member doc.id sAfterFail.failedOfflineWriteDocIds `shouldBe` True
            fmap (.body) sAfterFail.selectedDocument `shouldBe` Just doc.body
            isCurrentDocumentDirty sAfterFail `shouldBe` True
            shouldGuardUnload sAfterFail `shouldBe` True
            Map.member doc.id sAfterFail.pendingSaves `shouldBe` False
            sAfterFail.lastError `shouldSatisfy` maybe False (Txt.isInfixOf "QuotaExceededError")
            (sStillDirtyAfterEvt, _) <- runUpdateStep envFail
                (EditorEventReceived (EvtBodyChanged "重要データ" emptyEditorStats Nothing Nothing))
                sAfterFail
            isCurrentDocumentDirty sStillDirtyAfterEvt `shouldBe` True

            -- Step 3: Subsequent successful save clears failedOfflineWriteDocIds and releases beforeunload guard
            let envOk :: ClientEnv
                envOk = envFail
                    { offlineStore = envFail.offlineStore
                        { putPendingSave    = \ _ -> pure (Right ())
                        , putCachedDocument = \ _ -> pure (Right ())
                        }
                    }
            (sRecoveredOk, _) <- runActionQueue envOk [SaveCurrentDocument] sStillDirtyAfterEvt
            Set.member doc.id sRecoveredOk.failedOfflineWriteDocIds `shouldBe` False
            shouldGuardUnload sRecoveredOk `shouldBe` False
            readIORef guardLogRef `shouldReturn` [True, False]

            -- Step 4: putCachedDocument failure is surfaced via CachedDocWriteChecked (and ignores stale authSessionSeq)
            (sCacheErr, _) <- runUpdateStep envFail (CachedDocWriteChecked authBase.authSessionSeq (Left "cache quota")) authBase
            sCacheErr.lastError `shouldSatisfy` maybe False (Txt.isInfixOf "cache quota")
            (sCacheStale, _) <- runUpdateStep envFail (CachedDocWriteChecked (authBase.authSessionSeq + 99) (Left "ignored")) authBase
            sCacheStale.lastError `shouldBe` Nothing

            -- 2. AuthOfflineCached blocks opening online-only modals, never sticks Confirm*, and still allows discarding local- docs
            localId <- expectRight (mkLocalDocumentId sampleUtcTime 7)
            let offlineAuth :: ClientState
                offlineAuth = (applyDocumentCreated jaMessages (Right doc) authBase)
                    { authState = case authBase.authState of
                        AuthAuthenticated sess -> AuthOfflineCached sess.user
                        other                  -> other
                    }
            (sNoPermModal, _) <- runUpdateStep envFail (RequestPermanentDelete doc.id) offlineAuth
            sNoPermModal.confirmPermanentDelete `shouldBe` Nothing
            (sNoRevModal, _) <- runUpdateStep envFail (RequestRestoreRevision (nextRevisionNumber doc.revision)) offlineAuth
            sNoRevModal.revisionHistory.confirmRestoreRev `shouldBe` Nothing

            -- Local-created doc discard remains permitted in AuthOfflineCached
            (sLocalPermModal, _) <- runUpdateStep envFail (RequestPermanentDelete localId) offlineAuth
            sLocalPermModal.confirmPermanentDelete `shouldBe` Just localId
            (sLocalDiscarded, _) <- runUpdateStep envFail (ConfirmPermanentDelete localId) sLocalPermModal
            sLocalDiscarded.confirmPermanentDelete `shouldBe` Nothing

            -- Even if confirm modal was already open before session degraded, confirming closes modal cleanly without sticking
            let stuckPerm :: ClientState
                stuckPerm = offlineAuth { confirmPermanentDelete = Just doc.id }
                stuckRev :: ClientState
                stuckRev = offlineAuth { revisionHistory = offlineAuth.revisionHistory { confirmRestoreRev = Just doc.revision } }
            (sUnstuckPerm, _) <- runUpdateStep envFail (ConfirmPermanentDelete doc.id) stuckPerm
            sUnstuckPerm.confirmPermanentDelete `shouldBe` Nothing
            (sUnstuckRev, _) <- runUpdateStep envFail (ConfirmRestoreRevision doc.revision) stuckRev
            sUnstuckRev.revisionHistory.confirmRestoreRev `shouldBe` Nothing

            -- View disables online-only history & move-to-trash buttons for server docs in AuthOfflineCached
            let offlineToolbarHtml :: Text
                offlineToolbarHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () offlineAuth (viewClient jaMessages offlineAuth)))
            offlineToolbarHtml `shouldSatisfy` Txt.isInfixOf ("disabled>" <> jaMessages.actionHistoryToggle)
            offlineToolbarHtml `shouldSatisfy` Txt.isInfixOf ("disabled>" <> jaMessages.actionMoveToTrash)

        it "enforces M15 Phase 3 multi-tab coordination, idempotency key, 3-way metadata auto-resolution, trash 409, and multi-404 orphan rescue" $ do
            authBase <- mkAuthenticatedState
            uid <- mkSampleUserId "user-alice"
            doc <- mkSampleDocument "doc-m15p3" "元タイトル"
            folderBase <- expectRight (mkFolderPath "notes/base")
            folderServer <- expectRight (mkFolderPath "notes/server")
            tagsBase <- expectRight (mkTagSetFromTexts ["base"])
            tagsServer <- expectRight (mkTagSetFromTexts ["base", "server-tag"])
            titleServer <- expectRight (mkDocumentTitle "サーバ新タイトル")
            revId1 <- expectRight (mkRevisionId "rev-m15-1")
            hash1 <- expectRight (mkContentHash (Txt.replicate 64 "a"))

            -- 1. initialMergeMetadataChoices preserves server-only metadata changes across title/format/folder/tags
            let baseDetail :: RevisionDetail
                baseDetail = RevisionDetail
                    { id               = revId1
                    , documentId       = doc.id
                    , revision         = doc.revision
                    , parentRevisionId = Nothing
                    , title            = doc.title
                    , body             = doc.body
                    , format           = FormatMarkdown
                    , diff             = UnifiedDiff ""
                    , contentHash      = hash1
                    , createdAt        = sampleUtcTime
                    }
                localUnchangedMeta :: PendingSyncSave
                localUnchangedMeta = PendingSyncSave
                    { docId         = doc.id
                    , ownerId       = uid
                    , title         = doc.title
                    , body          = DocumentBody "ローカル本文変更"
                    , format        = FormatMarkdown
                    , folder        = Just folderBase
                    , tags          = tagsBase
                    , baseRevision  = doc.revision
                    , baseUpdatedAt = Just sampleUtcTime
                    , baseMetadata  = Just (BaseMetadataSnapshot (Just folderBase) tagsBase)
                    , isLocalCreate = False
                    , queuedAt      = sampleLaterUtcTime
                    }
                serverChangedMeta :: Document
                serverChangedMeta = Document
                    { id        = doc.id
                    , title     = titleServer
                    , body      = DocumentBody "サーバ本文"
                    , format    = FormatPlainText
                    , folder    = Just folderServer
                    , tags      = tagsServer
                    , revision  = nextRevisionNumber doc.revision
                    , createdAt = doc.createdAt
                    , updatedAt = sampleLaterUtcTime
                    , deletedAt = Nothing
                    }
                autoChoices :: Map.Map MetadataField MetadataChoice
                autoChoices = initialMergeMetadataChoices baseDetail localUnchangedMeta serverChangedMeta
            Map.lookup MetaFieldTitle autoChoices `shouldBe` Just MetaChooseTheirs
            Map.lookup MetaFieldFormat autoChoices `shouldBe` Just MetaChooseTheirs
            Map.lookup MetaFieldFolder autoChoices `shouldBe` Just MetaChooseTheirs
            Map.lookup MetaFieldTags autoChoices `shouldBe` Just MetaChooseTheirs

            -- 2. DocumentInTrash 409 is classified as ConflictInTrash (non-mergeable) with dedicated guidance
            let trash409Resp :: HttpResponse
                trash409Resp = mkHttpResponse 409 $ LazyBS.toStrict $ Aeson.encode ApiError
                    { code    = ErrConflict
                    , message = "Document is in trash and must be restored before editing"
                    , field   = Just "deleted_at"
                    }
            reqLogRef <- newIORef ([] :: [HttpRequest])
            lockAllowedRef <- newIORef True
            broadcastLogRef <- newIORef ([] :: [TabSyncEvent])
            (envBase, _, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> do
                    modifyIORef' reqLogRef (\ xs -> xs <> [req])
                    case (req.method, req.url) of
                        (MethodPost, u) | Txt.isInfixOf "/api/documents" u ->
                            pure (Right (mkHttpResponse 201 (LazyBS.toStrict (Aeson.encode doc))))
                        (MethodPut, _) ->
                            pure (Right trash409Resp)
                        (MethodGet, u) | Txt.isInfixOf "/api/documents/doc-m15p3" u ->
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode serverChangedMeta))))
                        _ ->
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode (DocumentListResponse [toDocumentSummary doc] 1)))))
                )
                (pure (Right []))
                (pure FilePickCancelled)
            let env :: ClientEnv
                env = envBase
                    { offlineStore = envBase.offlineStore
                        { acquireSyncLock   = \ _ -> readIORef lockAllowedRef
                        , releaseSyncLock   = pure ()
                        , broadcastTabEvent = \ ev -> modifyIORef' broadcastLogRef (\ xs -> xs <> [ev])
                        }
                    }
                dirtyDocState :: ClientState
                dirtyDocState = (applyDocumentCreated jaMessages (Right doc) authBase)
                    { draft          = withDraftBody (DocumentBody "ゴミ箱衝突編集") (draftFromDocument doc)
                    , draftBodyDirty = True
                    }
            (sTrashConflict, _) <- runActionQueue env [SaveCurrentDocument] dirtyDocState
            case Map.lookup doc.id sTrashConflict.syncConflicts of
                Nothing -> expectationFailure "Expected ConflictInTrash to be stashed"
                Just sc -> do
                    sc.kind `shouldBe` ConflictInTrash
                    isMergeableConflict sc `shouldBe` False
                    sc.reason `shouldBe` jaMessages.errSyncInTrashReason

            -- 3. Local-create sync sends Idempotency-Key header and respects cross-tab sync lock
            localId <- expectRight (mkLocalDocumentId sampleUtcTime 42)
            let localPending :: PendingSyncSave
                localPending = PendingSyncSave
                    { docId         = localId
                    , ownerId       = uid
                    , title         = doc.title
                    , body          = doc.body
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , baseRevision  = initialRevisionNumber
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = True
                    , queuedAt      = sampleUtcTime
                    }
                withLocalPending :: ClientState
                withLocalPending = authBase { pendingSaves = Map.singleton localId localPending }

            -- When another tab holds the sync lock, no POST is sent
            writeIORef lockAllowedRef False
            writeIORef reqLogRef []
            (sLockDenied, _) <- runActionQueue env [TriggerSyncQueue] withLocalPending
            sLockDenied.syncLockHeld `shouldBe` False
            readIORef reqLogRef `shouldReturn` []

            -- When lock is granted, POST includes Idempotency-Key == localId and broadcasts TabDocSaved
            writeIORef lockAllowedRef True
            writeIORef reqLogRef []
            writeIORef broadcastLogRef []
            (sSynced, _) <- runActionQueue env [TriggerSyncQueue] withLocalPending
            Map.null sSynced.pendingSaves `shouldBe` True
            reqs <- readIORef reqLogRef
            let postHeaders :: [(Text, Text)]
                postHeaders = concatMap (.headers) (filter (\ r -> r.method == MethodPost) reqs)
            lookup "Idempotency-Key" postHeaders `shouldBe` Just (toText localId)
            bcasts <- readIORef broadcastLogRef
            let isPromotedBroadcast :: TabSyncEvent -> Bool
                isPromotedBroadcast (TabDocSaved evUid (Just oldId) newId _) =
                    evUid == uid && oldId == localId && newId == doc.id
                isPromotedBroadcast _ = False
            bcasts `shouldSatisfy` any isPromotedBroadcast

            -- 4. TabEventReceived warns dirty editor without overwriting, reloads clean editor, and clears synced pendingSaves
            let dirtyOtherTab :: ClientState
                dirtyOtherTab = dirtyDocState { pendingSaves = Map.singleton doc.id localUnchangedMeta }
            (sDirtyNotified, _) <- runUpdateStep env (TabEventReceived (TabDocSaved uid Nothing doc.id (nextRevisionNumber doc.revision))) dirtyOtherTab
            statusNoticeMessage sDirtyNotified `shouldBe` Just jaMessages.noticeOtherTabUpdated
            sDirtyNotified.draft.body `shouldBe` DocumentBody "ゴミ箱衝突編集"
            Map.member doc.id sDirtyNotified.pendingSaves `shouldBe` False

            let cleanOtherTab :: ClientState
                cleanOtherTab = applyDocumentCreated jaMessages (Right doc) authBase
            (sCleanReloaded, _) <- runActionQueue env [TabEventReceived (TabDocSaved uid Nothing doc.id (nextRevisionNumber doc.revision))] cleanOtherTab
            fmap (.title) sCleanReloaded.selectedDocument `shouldBe` Just titleServer

            -- 5. Multiple HTTP 404 orphaned drafts are rescued independently, and 404 conflict disables ApplyConflictLocalCopy
            orphanId1 <- expectRight (mkDocumentId "orphan-404-1")
            orphanId2 <- expectRight (mkDocumentId "orphan-404-2")
            let sd1 = StoredDraft orphanId1 (Just uid) "孤立1" (DocumentBody "b1") FormatMarkdown "" "" sampleUtcTime sampleUtcTime
                sd2 = StoredDraft orphanId2 (Just uid) "孤立2" (DocumentBody "b2") FormatMarkdown "" "" sampleUtcTime sampleLaterUtcTime
                withTwoDrafts = authBase { storedDrafts = Map.fromList [(orphanId1, sd1), (orphanId2, sd2)] }
            (sOrph1, _) <- runUpdateStep env (DocumentLoaded authBase.authSessionSeq orphanId1 (Left (ClientHttpError 404 "Not Found"))) (withTwoDrafts { openingDocumentId = Just orphanId1 })
            (sOrph2, _) <- runUpdateStep env (DocumentLoaded authBase.authSessionSeq orphanId2 (Left (ClientHttpError 404 "Not Found"))) (sOrph1 { openingDocumentId = Just orphanId2 })
            Map.keys sOrph2.orphanedDrafts `shouldBe` [orphanId1, orphanId2]

            let conflict404 = SyncConflict orphanId1 uid localUnchangedMeta sampleUtcTime jaMessages.errSyncNotFoundReason ConflictServerNotFound
                state404 = authBase { syncConflicts = Map.singleton orphanId1 conflict404 }
            (sNoApply404, acts404) <- runUpdateStep env (ApplyConflictLocalCopy orphanId1) state404
            acts404 `shouldBe` []
            sNoApply404.pendingNavigation `shouldBe` Nothing
            let html404 :: Text
                html404 = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () state404 (viewClient jaMessages state404)))
            html404 `shouldSatisfy` (not . Txt.isInfixOf jaMessages.actionApplyConflictLocal)
            html404 `shouldSatisfy` Txt.isInfixOf jaMessages.actionRecoverConflictAsNew

            -- 6. ConflictInTrash hides both 3-way merge and apply buttons; DiscardOrphanedDraft removes only target orphan
            let htmlTrashConflict :: Text
                htmlTrashConflict = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sTrashConflict (viewClient jaMessages sTrashConflict)))
            htmlTrashConflict `shouldSatisfy` (not . Txt.isInfixOf jaMessages.actionOpenConflictMerge)
            htmlTrashConflict `shouldSatisfy` (not . Txt.isInfixOf jaMessages.actionApplyConflictLocal)
            (sOrphDiscardOne, _) <- runUpdateStep env (DiscardOrphanedDraft orphanId1) sOrph2
            Map.keys sOrphDiscardOne.orphanedDrafts `shouldBe` [orphanId2]

            -- 7. Cross-tab local-* promotion while dirty promotes selectedDocument.id without losing dirty edits
            let localDocDirty :: Document
                localDocDirty = Document localId doc.title (DocumentBody "v1") FormatMarkdown Nothing emptyTagSet initialRevisionNumber sampleUtcTime sampleUtcTime Nothing
                dirtyLocalState :: ClientState
                dirtyLocalState = (applyDocumentCreated jaMessages (Right localDocDirty) authBase)
                    { draft          = withDraftBody (DocumentBody "v2-dirty-in-tab-b") (draftFromDocument localDocDirty)
                    , draftBodyDirty = True
                    }
            (sPromotedDirty, _) <- runUpdateStep env (TabEventReceived (TabDocSaved uid (Just localId) doc.id initialRevisionNumber)) dirtyLocalState
            fmap (.id) sPromotedDirty.selectedDocument `shouldBe` Just doc.id
            sPromotedDirty.draft.body `shouldBe` DocumentBody "v2-dirty-in-tab-b"
            statusNoticeMessage sPromotedDirty `shouldBe` Just jaMessages.noticeOtherTabUpdated

            -- 8. Stale SyncLockAcquired releases the lock; TabSyncLockReleased triggers retry on waiting tab
            releasedCountRef <- newIORef (0 :: Int)
            let envLockTrack :: ClientEnv
                envLockTrack = env
                    { offlineStore = env.offlineStore
                        { releaseSyncLock = modifyIORef' releasedCountRef (+ 1)
                        }
                    }
            _ <- runUpdateStep envLockTrack (SyncLockAcquired (authBase.authSessionSeq + 99) True) authBase
            readIORef releasedCountRef `shouldReturn` 1
            writeIORef lockAllowedRef True
            writeIORef reqLogRef []
            (sWokenSync, _) <- runActionQueue envLockTrack [TabEventReceived (TabSyncLockReleased uid)] sLockDenied
            Map.null sWokenSync.pendingSaves `shouldBe` True

        it "supports M16 Phase 1 mobile overflow menus, ModeSplit narrow fallback, and data-keep-editor-focus markers" $ do
            authBase <- mkAuthenticatedState
            doc <- mkSampleDocument "doc-m16p1" "モバイル執筆"
            let baseState :: ClientState
                baseState = (applyDocumentCreated jaMessages (Right doc) authBase)
                    { editorViewMode = ModeSplit
                    }
            (env, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode (DocumentListResponse [] 0))))))
                (pure (Right []))
                (pure FilePickCancelled)

            -- 1. Narrow viewport falls back ModeSplit -> ModeEdit and blocks re-entering ModeSplit while narrow
            (sNarrow, _) <- runUpdateStep env (ViewportNarrowChanged True) baseState
            sNarrow.isNarrowViewport `shouldBe` True
            sNarrow.editorViewMode `shouldBe` ModeEdit
            (sBlockedSplit, _) <- runUpdateStep env (SetEditorViewMode ModeSplit) sNarrow
            sBlockedSplit.editorViewMode `shouldBe` ModeEdit

            -- 2. Header and toolbar overflow menus toggle mutually exclusively and close on CloseOverflowMenus
            (sHeaderOpen, _) <- runUpdateStep env ToggleHeaderMenu sNarrow
            sHeaderOpen.headerMenuOpen `shouldBe` True
            sHeaderOpen.toolbarMenuOpen `shouldBe` False
            (sToolbarOpen, _) <- runUpdateStep env ToggleToolbarMenu sHeaderOpen
            sToolbarOpen.headerMenuOpen `shouldBe` False
            sToolbarOpen.toolbarMenuOpen `shouldBe` True
            (sClosed, _) <- runUpdateStep env CloseOverflowMenus sToolbarOpen
            sClosed.headerMenuOpen `shouldBe` False
            sClosed.toolbarMenuOpen `shouldBe` False

            -- 3. Rendered HTML contains overflow menu buttons and data-keep-editor-focus on Undo/Redo/MD helper buttons
            let html :: Text
                html = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sToolbarOpen (viewClient jaMessages sToolbarOpen)))
            html `shouldSatisfy` Txt.isInfixOf jaMessages.actionHeaderMenu
            html `shouldSatisfy` Txt.isInfixOf jaMessages.actionToolbarMore
            html `shouldSatisfy` Txt.isInfixOf "tt-overflow-panel tt-overflow-open"
            html `shouldSatisfy` Txt.isInfixOf "tt-overflow-backdrop"
            html `shouldSatisfy` Txt.isInfixOf "data-keep-editor-focus=\"true\""

            -- 4. PendingBodySynced closes overflow menu and ViewportNarrowChanged False closes open mobile menu
            let pendingOpenState :: ClientState
                pendingOpenState = sToolbarOpen { hasPendingEditorBody = True }
            (sAfterPending, _) <- runActionQueue env [ReturnToList] pendingOpenState
            sAfterPending.toolbarMenuOpen `shouldBe` False
            (sWideAgain, _) <- runUpdateStep env (ViewportNarrowChanged False) sToolbarOpen
            sWideAgain.toolbarMenuOpen `shouldBe` False

        it "supports M16 Phase 2 clean-save guard, Save-and-Navigate, search-clear reload, 2nd+ tag autocomplete, sort preservation, and cancellable bulk export" $ do
            authBase <- mkAuthenticatedState
            docA <- mkSampleDocument "doc-m16p2-a" "Alpha"
            docB <- mkSampleDocument "doc-m16p2-b" "Gamma"
            docMid <- mkSampleDocument "doc-m16p2-m" "Beta"
            reqLogRef <- newIORef ([] :: [HttpRequest])
            exportFailRef <- newIORef False
            (env, _, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> do
                    modifyIORef' reqLogRef (\ xs -> xs <> [req])
                    shouldFail <- readIORef exportFailRef
                    case (req.method, req.url) of
                        (MethodPut, _) ->
                            if shouldFail
                                then pure (Right (mkHttpResponse 500 (LazyBS.toStrict (Aeson.encode (ApiError ErrInternalServer "boom" Nothing)))))
                                else pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode (withDocUpdatedAt sampleLaterUtcTime docA)))))
                        (MethodGet, u) | "/api/documents/doc-m16p2-a" `Txt.isInfixOf` u ->
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode docA))))
                        (MethodGet, u) | "/api/documents/doc-m16p2-b" `Txt.isInfixOf` u ->
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode docB))))
                        (MethodGet, u) | "/api/documents" `Txt.isInfixOf` u ->
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode (DocumentListResponse [toDocumentSummary docA, toDocumentSummary docB] 2)))))
                        (MethodGet, "/api/tags") ->
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode (TagListResponse [])))))
                        (MethodGet, "/api/folders") ->
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode (FolderListResponse [])))))
                        _ ->
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode (DocumentListResponse [] 0)))))
                )
                (pure (Right []))
                (pure FilePickCancelled)

            -- 1. Ctrl+S / SaveCurrentDocument is a no-op when document is clean
            let cleanDocState :: ClientState
                cleanDocState = applyDocumentCreated jaMessages (Right docA) authBase
            writeIORef reqLogRef []
            (sNoSave, actsNoSave) <- runUpdateStep env SaveCurrentDocument cleanDocState
            actsNoSave `shouldBe` []
            sNoSave.savingDocument `shouldBe` Nothing
            readIORef reqLogRef `shouldReturn` []

            -- 2. Unsaved modal "Save and move" saves first then executes pending navigation; keeps draft on failure
            let dirtyNavState :: ClientState
                dirtyNavState = cleanDocState
                    { draft             = withDraftBody (DocumentBody "保存して移動する本文") (draftFromDocument docA)
                    , draftBodyDirty    = True
                    , pendingNavigation = Just NavReturnToList
                    }
            let modalHtml :: Text
                modalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () dirtyNavState (viewClient jaMessages dirtyNavState)))
            modalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionSaveAndContinue
            modalHtml `shouldSatisfy` Txt.isInfixOf "tt-modal-scrim"
            modalHtml `shouldSatisfy` Txt.isInfixOf "data-modal-close=\"true\""

            writeIORef exportFailRef False
            (sSavedAndMoved, _) <- runActionQueue env [ConfirmSaveAndNavigate] dirtyNavState
            sSavedAndMoved.pendingNavigation `shouldBe` Nothing
            sSavedAndMoved.pendingNavAfterSave `shouldBe` Nothing
            sSavedAndMoved.mobilePane `shouldBe` PaneList

            writeIORef exportFailRef True
            (sSaveFailedStay, _) <- runActionQueue env [ConfirmSaveAndNavigate] dirtyNavState
            sSaveFailedStay.pendingNavAfterSave `shouldBe` Nothing
            sSaveFailedStay.mobilePane `shouldBe` PaneEditor
            sSaveFailedStay.draft.body `shouldBe` DocumentBody "保存して移動する本文"

            -- 3. Clearing search input triggers automatic list reload
            writeIORef reqLogRef []
            let searchingState :: ClientState
                searchingState = authBase { filterState = authBase.filterState { searchInput = "Alpha" } }
            (_, searchActs) <- runUpdateStep env (UpdateListSearchInput "") searchingState
            length searchActs `shouldSatisfy` (> 0)

            -- 4. applyDocumentCreated preserves SortTitleAsc order
            let sortedBase :: ClientState
                sortedBase = authBase
                    { filterState       = authBase.filterState { sortOrder = SortTitleAsc }
                    , documentSummaries = [toDocumentSummary docA, toDocumentSummary docB]
                    , totalDocuments    = 2
                    }
                afterCreate :: ClientState
                afterCreate = applyDocumentCreated jaMessages (Right docMid) sortedBase
            map (.id) afterCreate.documentSummaries `shouldBe` [docA.id, docMid.id, docB.id]

            -- 5. 2nd+ tag inline suggestions highlight selected tags and filter partial 2nd+ input (ASCII/fullwidth)
            t1 <- expectRight (mkTag "work")
            t2 <- expectRight (mkTag "haskell")
            let tagState :: ClientState
                tagState = cleanDocState
                    { metadataPanelOpen = True
                    , availableTags     = [t1, t2]
                    , draft             = withDraftTags "work, " (draftFromDocument docA)
                    }
                tagHtml :: Text
                tagHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () tagState (viewClient jaMessages tagState)))
            tagHtml `shouldSatisfy` Txt.isInfixOf "tt-tag-suggestions"
            tagHtml `shouldSatisfy` Txt.isInfixOf "#work"
            tagHtml `shouldSatisfy` Txt.isInfixOf "#haskell"
            let fullwidthTagState :: ClientState
                fullwidthTagState = tagState { draft = withDraftTags "work、" (draftFromDocument docA) }
                fullwidthTagHtml :: Text
                fullwidthTagHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () fullwidthTagState (viewClient jaMessages fullwidthTagState)))
            fullwidthTagHtml `shouldSatisfy` Txt.isInfixOf "#haskell"
            let spacelessTagState :: ClientState
                spacelessTagState = tagState { draft = withDraftTags "work,ha" (draftFromDocument docA) }
                spacelessTagHtml :: Text
                spacelessTagHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () spacelessTagState (viewClient jaMessages spacelessTagState)))
                spacelessTagGroupHtml :: Text
                spacelessTagGroupHtml = fst (Txt.breakOn "</div>" (snd (Txt.breakOn "tt-tag-suggestions" spacelessTagHtml)))
            spacelessTagGroupHtml `shouldSatisfy` Txt.isInfixOf ">#haskell<"
            spacelessTagGroupHtml `shouldSatisfy` (not . Txt.isInfixOf ">#work<")

            -- 6. Incremental bulk export reports progress, cancels cleanly, and discards stale responses
            (sExpStart, expPageActs) <- runUpdateStep env RequestBulkExport authBase
            sExpStart.isBulkExporting `shouldBe` True
            sExpStart.bulkExportProgress `shouldBe` Just (0, 0)
            (sExpStep1, expDocActs) <- case expPageActs of
                (act : _) -> runUpdateStep env act sExpStart
                []        -> expectationFailure "Expected BulkExportPageLoaded" >> pure (sExpStart, [])
            sExpStep1.bulkExportProgress `shouldBe` Just (0, 2)
            (sExpCancelled, _) <- runUpdateStep env CancelBulkExport sExpStep1
            sExpCancelled.isBulkExporting `shouldBe` False
            sExpCancelled.bulkExportProgress `shouldBe` Nothing
            statusNoticeMessage sExpCancelled `shouldBe` Just jaMessages.noticeBulkExportCancelled
            -- Stale doc response after cancel is discarded
            (sAfterStale, staleNextActs) <- case expDocActs of
                (act : _) -> runUpdateStep env act sExpCancelled
                []        -> pure (sExpCancelled, [])
            staleNextActs `shouldBe` []
            sAfterStale.isBulkExporting `shouldBe` False
            statusNoticeMessage sAfterStale `shouldBe` Just jaMessages.noticeBulkExportCancelled

            -- 7. Offline ConfirmSaveAndNavigate navigates only after PendingSavePersisted succeeds
            uid <- expectRight (mkUserId "user-alice")
            let offlineDirty :: ClientState
                offlineDirty = authBase
                    { networkStatus    = NetworkOffline
                    , selectedDocument = Just docA
                    , draft            = withDraftBody (DocumentBody "オフライン保存して移動") (draftFromDocument docA)
                    , draftBodyDirty   = True
                    , cachedDocuments  = Map.singleton docB.id (CachedDocument uid docB sampleUtcTime)
                    }
            (sOffModal, _) <- runUpdateStep env (RequestOpenDocument docB.id) offlineDirty
            sOffModal.pendingNavigation `shouldBe` Just (NavOpenDocument docB.id)
            (sOffDone, _) <- runActionQueue env [ConfirmSaveAndNavigate] sOffModal
            fmap (.id) sOffDone.selectedDocument `shouldBe` Just docB.id
            sOffDone.pendingNavAfterSave `shouldBe` Nothing

        it "supports M16 Phase 3 Markdown preview enhancements, selection-scoped extensions, params UI, and command palette" $ do
            -- 1. Markdown hides <!-- TOC --> comments, assigns unique heading id anchors, parses 1-hyphen tables, nested emphasis, and autolinks
            let mdSample :: Text
                mdSample = Txt.unlines
                    [ "<!-- TOC -->"
                    , "- [見出し](#tt-md-h-見出し)"
                    , "<!-- /TOC -->"
                    , ""
                    , "# 見出し"
                    , ""
                    , "## 見出し"
                    , ""
                    , "## 見出し 1"
                    , ""
                    , "| A | B |"
                    , "| - | -: |"
                    , "| 1 | 2 |"
                    , ""
                    , "**bold *italic* and `*` code and \\*escaped\\***"
                    , ""
                    , "**bold *italic*** and *italic **bold*** and *a **b** c* and **2 * 3**"
                    , ""
                    , "Visit <https://example.com/a> and <MAILTO:user@example.com> and https://example.org/b."
                    ]
                mdHtml :: Text
                mdHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () () (renderMarkdownView mdSample)))
            mdHtml `shouldSatisfy` (not . Txt.isInfixOf "<!-- TOC -->")
            mdHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-md-h-見出し\""
            mdHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-md-h-見出し-1\""
            mdHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-md-h-見出し-1-1\""
            mdHtml `shouldSatisfy` Txt.isInfixOf "href=\"#tt-md-h-見出し\""
            mdHtml `shouldSatisfy` Txt.isInfixOf "<table"
            mdHtml `shouldSatisfy` Txt.isInfixOf "<em>italic</em>"
            mdHtml `shouldSatisfy` Txt.isInfixOf "<strong>bold <em>italic</em></strong>"
            mdHtml `shouldSatisfy` Txt.isInfixOf "<em>italic <strong>bold</strong></em>"
            mdHtml `shouldSatisfy` Txt.isInfixOf "<em>a <strong>b</strong> c</em>"
            mdHtml `shouldSatisfy` Txt.isInfixOf "<strong>2 * 3</strong>"
            mdHtml `shouldSatisfy` Txt.isInfixOf "<code class=\"tt-md-inline-code\">*</code>"
            mdHtml `shouldSatisfy` Txt.isInfixOf "href=\"https://example.com/a\""
            mdHtml `shouldSatisfy` Txt.isInfixOf ">user@example.com</a>"
            mdHtml `shouldSatisfy` Txt.isInfixOf "href=\"https://example.org/b\""

            -- 2. Extension parameters, selection-scoped execution, and Command Palette modal
            authBase <- mkAuthenticatedState
            doc <- mkSampleDocument "doc-m16p3" "拡張実用テスト"
            (env, _, cmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            let sOpen :: ClientState
                sOpen = (applyDocumentCreated jaMessages (Right doc) authBase)
                    { draft             = withDraftBody (DocumentBody "top\nc\na\nb\nbottom") (draftFromDocument doc)
                    , editorStats       = (computeTextStats "top\nc\na\nb\nbottom") { selectionStart = 4, selectionEnd = 9 }
                    , enabledExtensions = Set.insert (ExtensionId "text-transform") authBase.enabledExtensions
                    }
            -- Update parameter (order = desc) and open command palette (auto-focuses input)
            writeIORef cmdRef []
            (sParam, _) <- runUpdateStep env (UpdateExtensionParam (ExtensionId "text-transform") (CommandId "sort-lines") "order" "desc") sOpen
            (sPalette, _) <- runUpdateStep env (EditorEventReceived EvtOpenCommandPalette) sParam
            sPalette.commandPaletteOpen `shouldBe` True
            readIORef cmdRef >>= (`shouldSatisfy` elem CmdFocusCommandPaletteInput)
            (sFiltered, _) <- runUpdateStep env (UpdateCommandPaletteQuery "ソート") sPalette
            let paletteHtml :: Text
                paletteHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sFiltered (viewClient jaMessages sFiltered)))
            paletteHtml `shouldSatisfy` Txt.isInfixOf jaMessages.commandPaletteTitle
            paletteHtml `shouldSatisfy` Txt.isInfixOf "行をソート"
            -- Running command from palette transforms only selected lines in descending order, closes palette, and sends selection in CmdSyncDocument
            writeIORef cmdRef []
            (sRan, _) <- runActionQueue env [RunExtensionCommand (ExtensionId "text-transform") (CommandId "sort-lines")] sFiltered
            sRan.commandPaletteOpen `shouldBe` False
            sRan.draft.body `shouldBe` DocumentBody "top\nc\nb\na\nbottom"
            cmdsAfter <- readIORef cmdRef
            let hasSelSync :: EditorCommand -> Bool
                hasSelSync (CmdSyncDocument p) = p.selection == Just (4, 9)
                hasSelSync _                   = False
            cmdsAfter `shouldSatisfy` any hasSelSync

        it "M18 Phase 1: preserves draft/undo on cancelled unsaved import, blocks offline logout, warns on pending logout, handles 404/LRU save failures, and protects 180ms input on 401" $ do
            -- 1. Unsaved import modal -> discard -> cancel file picker preserves draft, storedDrafts, and undo state
            authBase <- mkAuthenticatedState
            docA <- mkSampleDocument "doc-m18p1-a" "編集中文書"
            docImported <- mkSampleDocument "doc-m18p1-imp" "取り込み文書"
            pickRef <- newIORef FilePickCancelled
            (env0, _, cmdRef, savedDraftsRef, deletedIdsRef, _) <-
                mkFullMockClientEnv
                    (\ req ->
                        if req.method == MethodPost && Txt.isSuffixOf "/api/documents" req.url
                            then pure (Right (mkHttpResponse 201 (encodeStrict docImported)))
                            else if req.method == MethodPut
                                then pure (Right (mkHttpResponse 200 (encodeStrict docA)))
                                else pure (Right (mkHttpResponse 200 "[]"))
                    )
                    (pure (Right []))
                    (readIORef pickRef)
            uid <- expectRight (maybe (Left ("missing uid" :: Text)) Right (currentUserId authBase))
            let editedDraft :: EditorDraft
                editedDraft = withDraftBody (DocumentBody "未保存の大切な文章") (draftFromDocument docA)

                existingStored :: StoredDraft
                existingStored = StoredDraft
                    { docId         = docA.id
                    , ownerId       = Just uid
                    , titleInput    = editedDraft.titleInput
                    , body          = editedDraft.body
                    , format        = editedDraft.format
                    , folderInput   = editedDraft.folderInput
                    , tagsInput     = editedDraft.tagsInput
                    , baseUpdatedAt = docA.updatedAt
                    , savedAt       = sampleLaterUtcTime
                    }

                sDirty :: ClientState
                sDirty = (applyDocumentCreated jaMessages (Right docA) authBase)
                    { draft          = editedDraft
                    , draftBodyDirty = True
                    , canUndo        = True
                    , storedDrafts   = Map.singleton docA.id existingStored
                    }
            -- Request import -> opens unsaved modal
            (sImpModal, _) <- runActionQueue env0 [RequestImportDocument] sDirty
            sImpModal.pendingNavigation `shouldBe` Just NavImportDocument
            -- Confirm discard -> file picker cancels -> draft, storedDrafts, and canUndo remain intact
            writeIORef deletedIdsRef []
            (sImpCancelled, _) <- runActionQueue env0 [ConfirmDiscardNavigation] sImpModal
            sImpCancelled.draft.body `shouldBe` DocumentBody "未保存の大切な文章"
            sImpCancelled.canUndo `shouldBe` True
            Map.member docA.id sImpCancelled.storedDrafts `shouldBe` True
            readIORef deletedIdsRef >>= (`shouldBe` [])
            sImpCancelled.pendingImportDiscardDocId `shouldBe` Nothing
            -- Now pick an actual file -> import succeeds -> old draft is deleted
            writeIORef pickRef (FilePickSelected (ImportedFile "imported.md" "hello"))
            (sImpModal2, _) <- runActionQueue env0 [RequestImportDocument] sImpCancelled
            (sImpDone, _) <- runActionQueue env0 [ConfirmDiscardNavigation] sImpModal2
            fmap (.id) sImpDone.selectedDocument `shouldBe` Just docImported.id
            Map.member docA.id sImpDone.storedDrafts `shouldBe` False
            readIORef deletedIdsRef >>= (`shouldSatisfy` elem docA.id)

            -- 2. Save-and-import notifies user to retry click instead of calling async pickImportFile
            pickCalledRef <- newIORef (0 :: Int)
            let envCountPick :: ClientEnv
                envCountPick = env0
                    { fileTransfer = env0.fileTransfer
                        { pickImportFile = do
                            modifyIORef' pickCalledRef (+ 1)
                            pure FilePickCancelled
                        }
                    }
            (sSaveImpModal, _) <- runActionQueue envCountPick [RequestImportDocument] sDirty
            (sSaveImpDone, _) <- runActionQueue envCountPick [ConfirmSaveAndNavigate] sSaveImpModal
            readIORef pickCalledRef >>= (`shouldBe` 0)
            statusNoticeMessage sSaveImpDone `shouldBe` Just jaMessages.noticeSavedRetryImport

            -- 3. Offline logout is blocked; online logout with pendingSaves opens confirmation modal
            let sOfflineAuth :: ClientState
                sOfflineAuth = case authBase.authState of
                    AuthAuthenticated sess -> resetWorkspaceForOfflineCached sess.user Nothing authBase
                    _                      -> authBase
            (sOffLogout, _) <- runActionQueue env0 [RequestLogout] sOfflineAuth
            case sOffLogout.authState of
                AuthOfflineCached{} -> pure ()
                other               -> expectationFailure ("Expected AuthOfflineCached while awaiting confirmation, got: " <> show other)
            sOffLogout.pendingNavigation `shouldBe` Just NavLogout

            let sOnlineOfflineNet :: ClientState
                sOnlineOfflineNet = authBase { networkStatus = NetworkOffline }
            (sNetOffLogout, _) <- runActionQueue env0 [RequestLogout] sOnlineOfflineNet
            sNetOffLogout.pendingNavigation `shouldBe` Just NavLogout
            sNetOffLogout.isLoggingOut `shouldBe` False

            let samplePending :: PendingSyncSave
                samplePending = PendingSyncSave
                    { docId         = docA.id
                    , ownerId       = uid
                    , title         = docA.title
                    , body          = docA.body
                    , format        = docA.format
                    , folder        = docA.folder
                    , tags          = docA.tags
                    , baseRevision  = docA.revision
                    , baseUpdatedAt = Just docA.updatedAt
                    , baseMetadata  = Just (BaseMetadataSnapshot docA.folder docA.tags)
                    , isLocalCreate = False
                    , queuedAt      = sampleLaterUtcTime
                    }
                sCleanWithPending :: ClientState
                sCleanWithPending = authBase
                    { pendingSaves = Map.singleton docA.id samplePending
                    }
            (sWarnLogout, _) <- runActionQueue env0 [RequestLogout] sCleanWithPending
            sWarnLogout.pendingNavigation `shouldBe` Just NavLogout
            let warnModalHtml :: Text
                warnModalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sWarnLogout (viewClient jaMessages sWarnLogout)))
            warnModalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmLogoutPendingOnlyBody

            -- 4. Explicit save (DocumentSaved) 404 -> stashed as ConflictServerNotFound
            docB <- mkSampleDocument "doc-m18p1-b" "他端末削除文書"
            let notFoundErr :: ApiClientError
                notFoundErr = ClientApiError 404 (ApiError ErrNotFound "not found" Nothing)

                sSaving404 :: ClientState
                sSaving404 = (applyDocumentCreated jaMessages (Right docB) authBase)
                    { savingDocument     = Just (docB.id, withDraftBody (DocumentBody "404保存内容") (draftFromDocument docB))
                    , savingBaseDocument = Just docB
                    }
            (sAfter404, _) <- runActionQueue env0 [DocumentSaved sSaving404.authSessionSeq docB.id (Left notFoundErr)] sSaving404
            case Map.lookup docB.id sAfter404.syncConflicts of
                Just c -> do
                    c.kind `shouldBe` ConflictServerNotFound
                    c.localSave.body `shouldBe` DocumentBody "404保存内容"
                Nothing -> expectationFailure "Expected ConflictServerNotFound to be stashed on 404 save"

            -- 5. Save failure after LRU eviction (doc not in selectedDocument or cachedDocuments) still preserves sentDraft
            docOther <- mkSampleDocument "doc-m18p1-other" "移動先文書"
            let sEvictedSaving :: ClientState
                sEvictedSaving = (applyDocumentCreated jaMessages (Right docOther) authBase)
                    { cachedDocuments    = Map.empty
                    , savingDocument     = Just (docB.id, withDraftBody (DocumentBody "LRU追い出し後保存内容") (draftFromDocument docB))
                    , savingBaseDocument = Just docB
                    }
            (sAfterEvictedNetErr, _) <- runActionQueue env0
                [DocumentSaved sEvictedSaving.authSessionSeq docB.id (Left (ClientNetworkError "timeout"))]
                sEvictedSaving
            case Map.lookup docB.id sAfterEvictedNetErr.pendingSaves of
                Just ps -> ps.body `shouldBe` DocumentBody "LRU追い出し後保存内容"
                Nothing -> expectationFailure "Expected sentDraft to be queued even after LRU eviction"

            -- 6. Background API 401 recovers unsent 180ms editor body via consumePendingBody and saves draft immediately
            writeIORef savedDraftsRef []
            writeIORef cmdRef []
            let pending180 :: PendingEditorBody
                pending180 = PendingEditorBody
                    { body        = "直近180ms以内の未送信テキスト"
                    , stats       = computeTextStats "直近180ms以内の未送信テキスト"
                    , docId       = Just (toText docA.id)
                    , syncVersion = Just sDirty.editorSyncVersion
                    }
                envWithPending :: ClientEnv
                envWithPending = env0 { consumePendingBody = pure (Just pending180) }
                sWith180 :: ClientState
                sWith180 = sDirty { hasPendingEditorBody = True }
                unauthErr :: ApiClientError
                unauthErr = ClientApiError 401 (ApiError ErrUnauthorized "unauthorized" Nothing)
            (sAfter401, _) <- runActionQueue envWithPending [TagsLoaded sWith180.authSessionSeq (Left unauthErr)] sWith180
            case sAfter401.authState of
                AuthUnauthenticated{} -> pure ()
                other                 -> expectationFailure ("Expected AuthUnauthenticated after 401, got: " <> show other)
            savedAfter401 <- readIORef savedDraftsRef
            savedAfter401 `shouldSatisfy` any (\ sd -> sd.docId == docA.id && sd.body == DocumentBody "直近180ms以内の未送信テキスト")
            readIORef cmdRef >>= (`shouldSatisfy` elem CmdResetEditor)

            -- 7. Additional edge cases: import failure clears pendingImportDiscardDocId without discarding draft,
            --    offline transition while NavLogout modal is open protects draft/undo on ConfirmDiscardNavigation,
            --    LRU protects savingDocument across 9+ docs, View renders disabled offline logout & dirty+pending modal,
            --    and setActiveDraftContext syncs only on metadata/doc/auth changes (not body-only edits).
            -- (a) MultiImportFinished with 0 successes & prepareImportedDocumentRequest failure keep draft and clear pendingImportDiscardDocId
            (sImpFailModal, _) <- runActionQueue env0 [RequestImportDocument] sDirty
            writeIORef deletedIdsRef []
            let sPendingImp :: ClientState
                sPendingImp = sImpFailModal { pendingNavigation = Nothing, pendingImportDiscardDocId = Just docA.id }
            (sMultiZero, _) <- runActionQueue env0 [MultiImportFinished sPendingImp.authSessionSeq (Right ([], 1, Just "bad"))] sPendingImp
            sMultiZero.pendingImportDiscardDocId `shouldBe` Nothing
            Map.member docA.id sMultiZero.storedDrafts `shouldBe` True
            readIORef deletedIdsRef >>= (`shouldBe` [])
            (sPrepFail, _) <- runActionQueue env0 [ImportFilePicked (FilePickSelected (ImportedFile "too-big.md" (Txt.replicate (maxDocumentBodyBytes + 1) "a")))] sPendingImp
            sPrepFail.pendingImportDiscardDocId `shouldBe` Nothing
            sPrepFail.lastError `shouldSatisfy` isJust
            Map.member docA.id sPrepFail.storedDrafts `shouldBe` True

            -- (b) NavLogout modal open -> network drops to offline -> ConfirmDiscardNavigation executes offline local logout
            let sLogoutModalOffline :: ClientState
                sLogoutModalOffline = sDirty
                    { pendingNavigation = Just NavLogout
                    , networkStatus     = NetworkOffline
                    }
            clearedOfflineRef <- newIORef ([] :: [UserId])
            let envOffDiscard :: ClientEnv
                envOffDiscard = env0
                    { offlineStore = env0.offlineStore
                        { clearUserOfflineData = \ targetUid -> modifyIORef' clearedOfflineRef (<> [targetUid])
                        }
                    }
            (sAfterOffDiscard, _) <- runActionQueue envOffDiscard [ConfirmDiscardNavigation] sLogoutModalOffline
            sAfterOffDiscard.pendingNavigation `shouldBe` Nothing
            statusNoticeMessage sAfterOffDiscard `shouldBe` Just jaMessages.noticeOfflineLocalLoggedOut
            case sAfterOffDiscard.authState of
                AuthUnauthenticated{} -> pure ()
                other                 -> expectationFailure ("Expected AuthUnauthenticated after offline local logout, got: " <> show other)
            readIORef clearedOfflineRef `shouldReturn` [uid]

            -- (c) View renders enabled offline local logout + tooltip when offline, and dirty+pending logout modal text
            let offBtnHtml :: Text
                offBtnHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sOnlineOfflineNet (viewClient jaMessages sOnlineOfflineNet)))
            offBtnHtml `shouldSatisfy` Txt.isInfixOf jaMessages.tooltipLogoutOfflineLocal
            let sDirtyAndPendingLogout :: ClientState
                sDirtyAndPendingLogout = sDirty
                    { pendingSaves      = Map.singleton docA.id samplePending
                    , pendingNavigation = Just NavLogout
                    }
                dirtyPendingHtml :: Text
                dirtyPendingHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sDirtyAndPendingLogout (viewClient jaMessages sDirtyAndPendingLogout)))
            dirtyPendingHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmUnsavedLogoutPendingBody

            -- (d) insertCachedDocWithLru protects savingDocument even when 10 other docs are cached
            let sWithSaving :: ClientState
                sWithSaving = authBase
                    { savingDocument     = Just (docA.id, draftFromDocument docA)
                    , savingBaseDocument = Just docA
                    , cachedDocuments    = Map.singleton docA.id (CachedDocument uid docA sampleUtcTime)
                    , cacheAccessSeq     = 1
                    , cacheAccessOrder   = Map.singleton docA.id 1
                    }
            extraDocs <- mapM (\ idx -> mkSampleDocument ("doc-lru-extra-" <> Txt.pack (show (idx :: Int))) ("文書" <> Txt.pack (show idx))) [1 .. 10]
            sAfterManyCache <- foldM
                (\ acc d -> do
                    let accOpening = acc { openingDocumentId = Just d.id }
                    (nextAcc, _) <- runActionQueue env0 [DocumentLoaded acc.authSessionSeq d.id (Right d)] accOpening
                    pure nextAcc
                )
                sWithSaving
                extraDocs
            Map.member docA.id sAfterManyCache.cachedDocuments `shouldBe` True

            -- (e) setActiveDraftContext tracks doc/metadata/auth transitions without firing on body-only edits
            ctxLogRef <- newIORef ([] :: [Maybe StoredDraft])
            let envTrackCtx :: ClientEnv
                envTrackCtx = env0
                    { draftStorage = env0.draftStorage
                        { setActiveDraftContext = \ mSd -> modifyIORef' ctxLogRef (\ xs -> xs <> [mSd])
                        }
                    }
            (sCtx1, _) <- runActionQueue envTrackCtx [UpdateDraftTitle "新しいタイトル"] sDirty
            ctx1 <- readIORef ctxLogRef
            length ctx1 `shouldBe` 1
            fmap (.titleInput) (case ctx1 of { [x] -> x; _ -> Nothing }) `shouldBe` Just "新しいタイトル"
            -- Body-only edit must not re-sync activeDraftContext
            writeIORef ctxLogRef []
            let bodyEvt :: EditorEvent
                bodyEvt = EvtBodyChanged "本文だけ更新" (computeTextStats "本文だけ更新") (Just (toText docA.id)) (Just sCtx1.editorSyncVersion)
            (sCtx2, _) <- runActionQueue envTrackCtx [EditorEventReceived bodyEvt] sCtx1
            readIORef ctxLogRef >>= (`shouldBe` [])
            -- Session expiry clears activeDraftContext with Nothing
            (_, _) <- runActionQueue envTrackCtx [TagsLoaded sCtx2.authSessionSeq (Left unauthErr)] sCtx2
            ctx3 <- readIORef ctxLogRef
            ctx3 `shouldSatisfy` elem Nothing

        it "M18 Phase 2: enforces offline UI/import fallback, cached tags/folders & >8-doc search, multi-orphan probing, local-* online retention, and multi-tab/conflict rollback" $ do
            authBase <- mkAuthenticatedState
            uid <- expectRight (maybe (Left ("missing uid" :: Text)) Right (currentUserId authBase))
            doc1 <- mkSampleDocument "doc-m18p2-1" "キャッシュ文書1"
            doc2 <- mkSampleDocument "doc-m18p2-2" "キャッシュ文書2"
            tagA <- expectRight (mkTag "work")
            folderA <- expectRight (mkFolderPath "notes/dev")
            let doc1Tagged :: Document
                doc1Tagged = Document
                    { id        = doc1.id
                    , title     = doc1.title
                    , body      = DocumentBody "秘密の本文キーワード"
                    , format    = doc1.format
                    , folder    = Just folderA
                    , tags      = expectPureTagSet tagA
                    , revision  = doc1.revision
                    , createdAt = doc1.createdAt
                    , updatedAt = doc1.updatedAt
                    , deletedAt = Nothing
                    }
            -- 1. AuthAuthenticated + NetworkOffline: online-only actions blocked, offline import creates local-* doc
            (env0, reqRef, _, _, _, _) <-
                mkFullMockClientEnv
                    (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
                    (pure (Right []))
                    (pure (FilePickSelected (ImportedFile "offline-memo.md" "# オフライン取り込み\n本文")))
            let sAuthOffline :: ClientState
                sAuthOffline = (applyDocumentCreated jaMessages (Right doc1Tagged) authBase)
                    { networkStatus = NetworkOffline
                    }
            -- ToggleAccountSettings, ToggleRevisionHistory, SoftDeleteDocument (non-local) are blocked while NetworkOffline
            (sNoAcc, _) <- runActionQueue env0 [ToggleAccountSettings] sAuthOffline
            sNoAcc.accountSettings.accountModalOpen `shouldBe` False
            (sNoHist, _) <- runActionQueue env0 [ToggleRevisionHistory] sAuthOffline
            sNoHist.revisionHistory.isHistoryOpen `shouldBe` False
            writeIORef reqRef []
            (_, _) <- runActionQueue env0 [SoftDeleteDocument doc1Tagged.id] sAuthOffline
            readIORef reqRef >>= (`shouldBe` [])
            -- Offline import succeeds via local-* fallback without HTTP POST
            (sOffImported, _) <- runActionQueue env0 [RequestImportDocument] sAuthOffline
            readIORef reqRef >>= (`shouldBe` [])
            case sOffImported.selectedDocument of
                Just impDoc -> do
                    isLocalDocumentId impDoc.id `shouldBe` True
                    Map.member impDoc.id sOffImported.pendingSaves `shouldBe` True
                    Map.member impDoc.id sOffImported.cachedDocSummaries `shouldBe` True
                Nothing -> expectationFailure "Expected offline import to create and select a local-* document"

            -- 2. Offline startup aggregates availableTags/availableFolders and >8-doc body search merges IndexedDB hits
            let cs1 :: CachedDocumentSummary
                cs1 = toCachedDocumentSummary (CachedDocument uid doc1Tagged sampleUtcTime)
                cs2 :: CachedDocumentSummary
                cs2 = toCachedDocumentSummary (CachedDocument uid doc2 sampleLaterUtcTime)
            (sOffSummary, _) <- runActionQueue env0
                [OfflineSummariesLoaded authBase.authSessionSeq (Right [cs1, cs2]) (Right []) (Right [])]
                (authBase { networkStatus = NetworkOffline, isServingOfflineCache = True, offlineStoreLoading = True, draftsLoading = True })
            sOffSummary.availableTags `shouldBe` [tagA]
            sOffSummary.availableFolders `shouldBe` [folderA]
            let envSearch :: ClientEnv
                envSearch = env0
                    { offlineStore = env0.offlineStore
                        { searchCachedDocumentIds = \ _ q ->
                            if Txt.isInfixOf "秘密" q
                                then pure (Right [doc1Tagged.id])
                                else pure (Right [])
                        }
                    }
                sSearchInit :: ClientState
                sSearchInit = sOffSummary
                    { cachedDocuments = Map.empty -- doc1Tagged is evicted from 8-doc in-memory LRU
                    , filterState     = sOffSummary.filterState { searchInput = "秘密" }
                    }
            (sSearched, _) <- runActionQueue envSearch [SubmitListSearch] sSearchInit
            map (.id) sSearched.documentSummaries `shouldBe` [doc1Tagged.id]

            -- 3. Multi-orphan draft probing discovers 404 drafts beyond the single latestStoredDraft
            docOrph1 <- mkSampleDocument "doc-orph-1" "孤立1"
            docOrph2 <- mkSampleDocument "doc-orph-2" "孤立2"
            let sdOrph1 :: StoredDraft
                sdOrph1 = StoredDraft docOrph1.id (Just uid) "孤立1" (DocumentBody "b1") FormatMarkdown "" "" sampleUtcTime sampleLaterUtcTime
                sdOrph2 :: StoredDraft
                sdOrph2 = StoredDraft docOrph2.id (Just uid) "孤立2" (DocumentBody "b2") FormatMarkdown "" "" sampleUtcTime sampleUtcTime
            (envProbe, _, _, _, _, _) <-
                mkFullMockClientEnv
                    (\ _ -> pure (Right (mkHttpResponse 404 "{\"error\":\"not_found\",\"message\":\"not found\"}")))
                    (pure (Right [sdOrph1, sdOrph2]))
                    (pure FilePickCancelled)
            let sBootDrafts :: ClientState
                sBootDrafts = authBase { draftsLoading = True, offlineStoreLoading = False }
            (sProbed, _) <- runActionQueue envProbe [DraftsLoaded sBootDrafts.authSessionSeq (Right [sdOrph1, sdOrph2])] sBootDrafts
            Map.member docOrph1.id sProbed.orphanedDrafts `shouldBe` True
            Map.member docOrph2.id sProbed.orphanedDrafts `shouldBe` True

            -- 4. Unsynced local-* documents remain visible in online list responses (applyDocumentsResult)
            localId <- expectRight (mkLocalDocumentId sampleLaterUtcTime 42)
            localTitle <- expectRight (mkDocumentTitle "未同期ローカル文書")
            let localDoc :: Document
                localDoc = Document localId localTitle (DocumentBody "local") FormatMarkdown Nothing emptyTagSet initialRevisionNumber sampleLaterUtcTime sampleLaterUtcTime Nothing
                localPs :: PendingSyncSave
                localPs = PendingSyncSave localId uid localTitle (DocumentBody "local") FormatMarkdown Nothing emptyTagSet initialRevisionNumber (Just sampleLaterUtcTime) Nothing True sampleLaterUtcTime
                sWithLocalPending :: ClientState
                sWithLocalPending = authBase
                    { listRequestSeq     = 1
                    , cachedDocSummaries = Map.singleton localId (toCachedDocumentSummary (CachedDocument uid localDoc sampleLaterUtcTime))
                    , pendingSaves       = Map.singleton localId localPs
                    }
                sOnlineListed :: ClientState
                sOnlineListed = applyDocumentsResult jaMessages 1 (Right (DocumentListResponse [toDocumentSummary doc2] 1)) sWithLocalPending
            map (.id) sOnlineListed.documentSummaries `shouldSatisfy` elem localId
            sOnlineListed.totalDocuments `shouldBe` 2

            -- 5. Multi-tab: TabSyncLockReleased during lock request triggers retry, TabPendingReloaded merges summaries,
            --    conflict write failure rolls back pendingSaves & syncConflicts, and SyncConflictDetected+pending shows sync button
            lockCallRef <- newIORef (0 :: Int)
            let envLockRetry :: ClientEnv
                envLockRetry = env0
                    { offlineStore = env0.offlineStore
                        { acquireSyncLock = \ _ -> do
                            n <- readIORef lockCallRef
                            writeIORef lockCallRef (n + 1)
                            pure (n > 0)
                        }
                    }
                sLockReq :: ClientState
                sLockReq = sWithLocalPending { syncLockRequesting = True }
            (sAfterRel, _) <- runUpdateStep envLockRetry (TabEventReceived (TabSyncLockReleased uid)) sLockReq
            sAfterRel.retrySyncAfterLockFail `shouldBe` True
            (sAfterFail, retryActs) <- runUpdateStep envLockRetry (SyncLockAcquired sAfterRel.authSessionSeq False) sAfterRel
            sAfterFail.retrySyncAfterLockFail `shouldBe` False
            sAfterFail.syncLockRequesting `shouldBe` True
            length retryActs `shouldBe` 1

            -- TabPendingReloaded updates cachedDocSummaries & offline list
            let sOffTab :: ClientState
                sOffTab = authBase { isServingOfflineCache = True, networkStatus = NetworkOffline }
            (sTabMerged, _) <- runActionQueue env0
                [TabPendingReloaded sOffTab.authSessionSeq (Right [cs1]) (Right [localPs]) (Right [])]
                sOffTab
            Map.member doc1Tagged.id sTabMerged.cachedDocSummaries `shouldBe` True
            sTabMerged.availableTags `shouldBe` [tagA]

            -- Conflict write failure rolls back pendingSaves and syncConflicts
            let envFailConflict :: ClientEnv
                envFailConflict = env0
                    { offlineStore = env0.offlineStore
                        { putSyncConflict = \ _ -> pure (Left "QuotaExceededError")
                        }
                    }
                conflictErr :: ApiClientError
                conflictErr = ClientApiError 409 (ApiError ErrConflict "conflict" Nothing)
                sConflictSave :: ClientState
                sConflictSave = (applyDocumentCreated jaMessages (Right doc2) authBase)
                    { savingDocument     = Just (doc2.id, withDraftBody (DocumentBody "競合本文") (draftFromDocument doc2))
                    , savingBaseDocument = Just doc2
                    , pendingSaves       = Map.singleton doc2.id (localPs { docId = doc2.id, isLocalCreate = False })
                    }
            (sRolledConflict, _) <- runActionQueue envFailConflict [DocumentSaved sConflictSave.authSessionSeq doc2.id (Left conflictErr)] sConflictSave
            Map.member doc2.id sRolledConflict.syncConflicts `shouldBe` False
            Map.member doc2.id sRolledConflict.pendingSaves `shouldBe` True
            Set.member doc2.id sRolledConflict.failedOfflineWriteDocIds `shouldBe` True

            -- View shows TriggerSyncQueue button even when both syncConflicts and pendingSaves exist
            let sc :: SyncConflict
                sc = SyncConflict doc2.id uid (localPs { docId = doc2.id, isLocalCreate = False }) sampleLaterUtcTime "conflict" ConflictRevisionMismatch
                sBothConflictAndPending :: ClientState
                sBothConflictAndPending = authBase
                    { pendingSaves  = Map.singleton localId localPs
                    , syncConflicts = Map.singleton doc2.id sc
                    }
                syncBarHtml :: Text
                syncBarHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sBothConflictAndPending (viewClient jaMessages sBothConflictAndPending)))
            syncBarHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionSyncNow

            -- 6. LoadMoreDocuments excludes local-* count from server offset and applyMoreDocumentsResult preserves local count in totalDocuments
            writeIORef reqRef []
            let sPaged :: ClientState
                sPaged = sOnlineListed { totalDocuments = 5 }
            (_, _) <- runUpdateStep env0 LoadMoreDocuments sPaged
            pageReqs <- readIORef reqRef
            case pageReqs of
                (r : _) -> r.url `shouldSatisfy` Txt.isInfixOf "offset=1"
                []      -> expectationFailure "Expected LoadMoreDocuments HTTP request"
            (sMore, _) <- runActionQueue env0
                [MoreDocumentsLoaded sPaged.authSessionSeq sPaged.listRequestSeq 1 (Right (DocumentListResponse [toDocumentSummary doc1Tagged] 4))]
                sPaged
            sMore.totalDocuments `shouldBe` 5

            -- 7. TabDocDeleted updates offline documentSummaries and clears clean selected local doc;
            --    TabPendingReloaded evicts stale in-memory cachedDocuments so updated summaries are not shadowed;
            --    DismissSyncConflict clears conflictWriteRollbacks so late failure cannot resurrect dismissed conflict.
            let sOffSelectedLocal :: ClientState
                sOffSelectedLocal = (applyDocumentCreated jaMessages (Right localDoc) authBase)
                    { networkStatus         = NetworkOffline
                    , isServingOfflineCache = True
                    , cachedDocuments       = Map.singleton localId (CachedDocument uid localDoc sampleLaterUtcTime)
                    , cachedDocSummaries    = Map.singleton localId (toCachedDocumentSummary (CachedDocument uid localDoc sampleLaterUtcTime))
                    , documentSummaries     = [toDocumentSummary localDoc]
                    , totalDocuments        = 1
                    }
            (sAfterTabDel, _) <- runActionQueue env0 [TabEventReceived (TabDocDeleted uid localId TabPermanentDelete)] sOffSelectedLocal
            sAfterTabDel.selectedDocument `shouldBe` Nothing
            sAfterTabDel.documentSummaries `shouldBe` []

            let sStaleCacheTab :: ClientState
                sStaleCacheTab = authBase
                    { isServingOfflineCache = True
                    , networkStatus         = NetworkOffline
                    , cachedDocuments       = Map.singleton doc1Tagged.id (CachedDocument uid doc1 sampleUtcTime)
                    , cachedDocSummaries    = Map.singleton doc1Tagged.id (toCachedDocumentSummary (CachedDocument uid doc1 sampleUtcTime))
                    }
            (sRefreshedTab, _) <- runActionQueue env0 [TabPendingReloaded sStaleCacheTab.authSessionSeq (Right [cs1]) (Right []) (Right [])] sStaleCacheTab
            Map.member doc1Tagged.id sRefreshedTab.cachedDocuments `shouldBe` False
            sRefreshedTab.availableTags `shouldBe` [tagA]

            let sWithRollback :: ClientState
                sWithRollback = authBase
                    { syncConflicts          = Map.singleton doc2.id sc
                    , conflictWriteRollbacks = Map.singleton doc2.id (Just (localPs { docId = doc2.id, isLocalCreate = False }), Nothing)
                    , pendingOfflineWrites   = 1
                    }
            (sDismissed, _) <- runActionQueue env0 [DismissSyncConflict doc2.id, SyncConflictPersisted sWithRollback.authSessionSeq doc2.id (Left "late-err")] sWithRollback
            Map.member doc2.id sDismissed.syncConflicts `shouldBe` False
            Map.member doc2.id sDismissed.pendingSaves `shouldBe` False

        it "M18 Phase 3: normalizes CRLF on import, reloads on consecutive 409 preserving edits, sync-deletes draft on dismiss, skips redundant confirm on recover, blocks trashed conflict merge/apply, and shows BASE + protects unmodified metadata" $ do
            -- 1. CRLF / CR normalization on import prevents full-file 3-way merge conflicts
            impReq <- expectRight (prepareImportedDocumentRequest (ImportedFile "win.md" "\xFEFFline1\r\nline2\rline3\r\n") Nothing emptyTagSet)
            impReq.body `shouldBe` DocumentBody "line1\nline2\nline3\n"

            -- 2. DismissSyncConflict deletes storedDrafts & calls deleteStoredDraft when not dirty-selected
            authBase <- mkAuthenticatedState
            uid <- expectRight (maybe (Left ("missing uid" :: Text)) Right (currentUserId authBase))
            docBase <- mkSampleDocument "doc-m18p3" "元タイトル"
            tagBase <- expectRight (mkTag "base-tag")
            tagSrv  <- expectRight (mkTag "srv-tag")
            folderSrv <- expectRight (mkFolderPath "server-folder")
            revId1 <- expectRight (mkRevisionId "rev-m18p3-1")
            revHash1 <- expectRight (mkContentHash (Txt.replicate 64 "a"))
            srvTitle <- expectRight (mkDocumentTitle "サーバ変更タイトル")
            let baseRevDetail :: RevisionDetail
                baseRevDetail = RevisionDetail
                    { id               = revId1
                    , documentId       = docBase.id
                    , revision         = initialRevisionNumber
                    , parentRevisionId = Nothing
                    , title            = docBase.title
                    , body             = DocumentBody "header\noriginal\nfooter\n"
                    , format           = FormatMarkdown
                    , diff             = UnifiedDiff ""
                    , contentHash      = revHash1
                    , createdAt        = sampleUtcTime
                    }
                serverDoc1 :: Document
                serverDoc1 = Document
                    { id        = docBase.id
                    , title     = srvTitle
                    , body      = DocumentBody "header\nserver-v2\nfooter\n"
                    , format    = FormatMarkdown
                    , folder    = Just folderSrv
                    , tags      = expectPureTagSet tagSrv
                    , revision  = nextRevisionNumber initialRevisionNumber
                    , createdAt = sampleUtcTime
                    , updatedAt = sampleLaterUtcTime
                    , deletedAt = Nothing
                    }
                serverDoc2 :: Document
                serverDoc2 = Document
                    { id        = docBase.id
                    , title     = srvTitle
                    , body      = DocumentBody "header\nserver-v2\nfooter\nserver-v3-tail\n"
                    , format    = FormatMarkdown
                    , folder    = Just folderSrv
                    , tags      = expectPureTagSet tagSrv
                    , revision  = nextRevisionNumber serverDoc1.revision
                    , createdAt = sampleUtcTime
                    , updatedAt = sampleLaterUtcTime
                    , deletedAt = Nothing
                    }
                localPs :: PendingSyncSave
                localPs = PendingSyncSave
                    { docId         = docBase.id
                    , ownerId       = uid
                    , title         = docBase.title -- unmodified locally vs base!
                    , body          = DocumentBody "header\nlocal-v2\nfooter\n"
                    , format        = FormatMarkdown
                    , folder        = Nothing -- unmodified locally vs base!
                    , tags          = expectPureTagSet tagBase -- unmodified locally vs base!
                    , baseRevision  = initialRevisionNumber
                    , baseUpdatedAt = Just sampleUtcTime
                    , baseMetadata  = Just (BaseMetadataSnapshot Nothing (expectPureTagSet tagBase))
                    , isLocalCreate = False
                    , queuedAt      = sampleLaterUtcTime
                    }
                sc :: SyncConflict
                sc = SyncConflict docBase.id uid localPs sampleLaterUtcTime "conflict" ConflictRevisionMismatch
                sd :: StoredDraft
                sd = StoredDraft docBase.id (Just uid) "元タイトル" localPs.body FormatMarkdown "" "" sampleUtcTime sampleLaterUtcTime

            serverStepRef <- newIORef (0 :: Int)
            (envM, _, _, _, deletedIdsRef, _) <-
                mkFullMockClientEnv
                    (\ req ->
                        if req.method == MethodGet && Txt.isInfixOf "/revisions/" req.url
                            then pure (Right (mkHttpResponse 200 (encodeStrict baseRevDetail)))
                            else if req.method == MethodGet
                                then do
                                    step <- readIORef serverStepRef
                                    if step == 0
                                        then pure (Right (mkHttpResponse 200 (encodeStrict serverDoc1)))
                                        else pure (Right (mkHttpResponse 200 (encodeStrict serverDoc2)))
                                else if req.method == MethodPut
                                    then do
                                        step <- readIORef serverStepRef
                                        writeIORef serverStepRef (step + 1)
                                        if step == 0
                                            then pure (Right (mkHttpResponse 409 "{\"error\":\"conflict\",\"message\":\"Revision mismatch\"}"))
                                            else pure (Right (mkHttpResponse 200 (encodeStrict serverDoc2)))
                                    else pure (Right (mkHttpResponse 201 (encodeStrict docBase)))
                    )
                    (pure (Right []))
                    (pure FilePickCancelled)

            let sWithConflict :: ClientState
                sWithConflict = authBase
                    { syncConflicts = Map.singleton docBase.id sc
                    , storedDrafts  = Map.singleton docBase.id sd
                    }
            -- DismissSyncConflict clears storedDrafts + calls deleteStoredDraft
            writeIORef deletedIdsRef []
            (sDismissed, _) <- runActionQueue envM [DismissSyncConflict docBase.id] sWithConflict
            Map.member docBase.id sDismissed.storedDrafts `shouldBe` False
            readIORef deletedIdsRef >>= (`shouldSatisfy` elem docBase.id)

            -- 3. RecoverConflictAsNewDocument on currently selected same doc skips confirm ONLY when draft matches conflict.localSave;
            --    if user edited further after conflict, unsaved confirmation modal is still shown to prevent data loss.
            let sDirtySameMatches :: ClientState
                sDirtySameMatches = (applyDocumentCreated jaMessages (Right docBase) sWithConflict)
                    { draft = EditorDraft
                        { titleInput  = toText localPs.title
                        , body        = localPs.body
                        , format      = localPs.format
                        , folderInput = ""
                        , tagsInput   = formatTagsInput localPs.tags
                        }
                    , draftBodyDirty = True
                    }
            (sRecovered, _) <- runActionQueue envM [RecoverConflictAsNewDocument docBase.id] sDirtySameMatches
            sRecovered.pendingNavigation `shouldBe` Nothing
            Map.member docBase.id sRecovered.syncConflicts `shouldBe` False

            let sDirtySameExtraEdit :: ClientState
                sDirtySameExtraEdit = sDirtySameMatches
                    { draft = withDraftBody (DocumentBody "さらに追記した未保存内容") sDirtySameMatches.draft
                    }
            (sMustConfirm, _) <- runActionQueue envM [RecoverConflictAsNewDocument docBase.id] sDirtySameExtraEdit
            sMustConfirm.pendingNavigation `shouldBe` Just (NavRecoverConflictAsNew docBase.id)

            -- DismissSyncConflict preserves storedDraft when doc is currently dirty-selected
            writeIORef deletedIdsRef []
            (sDismissDirty, _) <- runActionQueue envM [DismissSyncConflict docBase.id] sDirtySameExtraEdit
            Map.member docBase.id sDismissDirty.storedDrafts `shouldBe` True
            readIORef deletedIdsRef >>= (`shouldBe` [])

            -- 4. OpenConflictMerge -> BASE displayed in metadata UI, SelectAllMergeChoices ChooseOurs preserves unmodified server metadata,
            --    and consecutive 409 advances BASE to prevMs.serverDocument so already-resolved conflict does not resurface and re-save succeeds cleanly!
            (sMergeOpen, _) <- runActionQueue envM [OpenConflictMerge docBase.id] sWithConflict
            let modalHtml :: Text
                modalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sMergeOpen (viewClient jaMessages sMergeOpen)))
            modalHtml `shouldSatisfy` Txt.isInfixOf (jaMessages.mergeLabelBase <> ": 元タイトル")
            -- SelectAllMergeChoices ChooseOurs must keep MetaChooseTheirs for title/folder/tags that were unmodified locally
            (sAllOurs, _) <- runActionQueue envM [SelectAllMergeChoices ChooseOurs] sMergeOpen
            case sAllOurs.conflictMerge of
                Just (MergeReady ms) -> do
                    Map.lookup MetaFieldTitle ms.metadataChoices `shouldBe` Just MetaChooseTheirs
                    Map.lookup MetaFieldFolder ms.metadataChoices `shouldBe` Just MetaChooseTheirs
                    Map.lookup MetaFieldTags ms.metadataChoices `shouldBe` Just MetaChooseTheirs
                other -> expectationFailure ("Expected MergeReady, got: " <> show other)
            -- Edit conflict with ChooseCustom (without trailing newline!) and save -> hits 409 -> reloads serverDoc2 with BASE=serverDoc1 (r2),
            -- resulting in 0 conflicts (auto-merged with server-v3-tail!) and allowing immediate SaveResolvedMerge to succeed!
            (sCustomChosen, _) <- runActionQueue envM [SelectMergeChoice 0 (ChooseCustom "hand-edited-line")] sAllOurs
            (sAfter409Reload, _) <- runActionQueue envM [SaveResolvedMerge] sCustomChosen
            sAfter409Reload.lastError `shouldBe` Nothing
            statusNoticeMessage sAfter409Reload `shouldBe` Just jaMessages.noticeMergeReloaded
            case sAfter409Reload.conflictMerge of
                Just (MergeReady reloadedMs) -> do
                    reloadedMs.baseRevision `shouldBe` serverDoc1.revision
                    reloadedMs.serverDocument.revision `shouldBe` serverDoc2.revision
                    reloadedMs.localSave.body `shouldBe` DocumentBody "header\nhand-edited-line\nfooter\n"
                    reloadedMs.mergeOutcome.hasConflicts `shouldBe` False
                    reloadedMs.isSavingMerge `shouldBe` False
                other -> expectationFailure ("Expected MergeReady after consecutive 409 reload, got: " <> show other)
            (sFinalMerged, _) <- runActionQueue envM [SaveResolvedMerge] sAfter409Reload
            sFinalMerged.conflictMerge `shouldBe` Nothing
            statusNoticeMessage sFinalMerged `shouldBe` Just jaMessages.noticeMergeSaved

            -- 5. Trashed document blocks ConflictMergeLoaded and ConflictLocalApplyLoaded, upgrading conflict to ConflictInTrash
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleLaterUtcTime) serverDoc1
            (envTrashed, _, _, _, _, _) <-
                mkFullMockClientEnv
                    (\ req ->
                        if req.method == MethodGet && Txt.isInfixOf "/revisions/" req.url
                            then pure (Right (mkHttpResponse 200 (encodeStrict baseRevDetail)))
                            else pure (Right (mkHttpResponse 200 (encodeStrict trashedDoc)))
                    )
                    (pure (Right []))
                    (pure FilePickCancelled)
            (sMergeTrashed, _) <- runActionQueue envTrashed [OpenConflictMerge docBase.id] sWithConflict
            sMergeTrashed.conflictMerge `shouldBe` Nothing
            fmap (.kind) (Map.lookup docBase.id sMergeTrashed.syncConflicts) `shouldBe` Just ConflictInTrash
            (sApplyTrashed, _) <- runActionQueue envTrashed [ApplyConflictLocalCopy docBase.id] sWithConflict
            sApplyTrashed.selectedDocument `shouldBe` Nothing
            fmap (.kind) (Map.lookup docBase.id sApplyTrashed.syncConflicts) `shouldBe` Just ConflictInTrash

    describe "M19 Phase 2: large-doc metadata save, O(N) Markdown inline parser, VDOM pagination/folding, and streaming bulk export" $ do
        it "encodes metadata-only draft JSON without body and routes metadata edits through scheduleSaveDraftMeta" $ do
            authState0 <- mkAuthenticatedState
            uid <- mkSampleUserId "user-alice"
            docId <- expectRight (mkDocumentId "doc-meta-large")
            docTitle <- expectRight (mkDocumentTitle "元タイトル")
            let doc :: Document
                doc = Document
                    { id        = docId
                    , title     = docTitle
                    , body      = DocumentBody (Txt.replicate 2000 "長い本文テキスト\n")
                    , format    = FormatMarkdown
                    , folder    = Nothing
                    , tags      = emptyTagSet
                    , revision  = initialRevisionNumber
                    , createdAt = sampleUtcTime
                    , updatedAt = sampleUtcTime
                    , deletedAt = Nothing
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
                sInit = authState0
                    { selectedDocument = Just doc
                    , draft            = draftFromDocument doc
                    }
            (s1, _) <- runActionQueue envSplit [UpdateDraftTitle "新タイトル", UpdateDraftFolder "notes", UpdateDraftTags "tag1"] sInit
            s1.draftMetaDirty `shouldBe` True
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
                cb0 = ConflictBlock 0 ["b0\n"] ["o0\n"] ["t0\n"]
                cb1 :: ConflictBlock
                cb1 = ConflictBlock 1 ["b1\n"] ["o1\n"] ["t1\n"]
                outcome :: MergeOutcome
                outcome = MergeOutcome
                    { regions       = [MergeClean cleanBlock, MergeConflict cb0, MergeClean cleanBlock, MergeConflict cb1]
                    , hasConflicts  = True
                    , conflictCount = 2
                    }
                docSrv :: Document
                docSrv = Document
                    { id        = docId
                    , title     = docTitle
                    , body      = DocumentBody "body"
                    , format    = FormatMarkdown
                    , folder    = Nothing
                    , tags      = emptyTagSet
                    , revision  = initialRevisionNumber
                    , createdAt = sampleUtcTime
                    , updatedAt = sampleUtcTime
                    , deletedAt = Nothing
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
                    , baseRevision  = docSrv.revision
                    , baseUpdatedAt = Just docSrv.updatedAt
                    , baseMetadata  = Nothing
                    , queuedAt      = sampleLaterUtcTime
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
                    , expandedCleanRegions  = Set.empty
                    , lastJumpedConflictIdx = Nothing
                    }
                sMerge :: ClientState
                sMerge = authState0 { conflictMerge = Just (MergeReady ms) }
            (env0, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            let htmlFolded :: Text
                htmlFolded = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sMerge (viewClient jaMessages sMerge)))
            htmlFolded `shouldSatisfy` Txt.isInfixOf (jaMessages.mergeCleanFoldedPrefix <> "14" <> jaMessages.mergeCleanFoldedSuffix)
            htmlFolded `shouldSatisfy` Txt.isInfixOf jaMessages.mergeActionNextConflict

            (sExp, _) <- runActionQueue env0 [ToggleMergeCleanRegion 0] sMerge
            case sExp.conflictMerge of
                Just (MergeReady msExp) -> Set.member 0 msExp.expandedCleanRegions `shouldBe` True
                other -> expectationFailure ("Expected MergeReady, got: " <> show other)
            (sJump1, _) <- runActionQueue env0 [JumpToNextUnresolvedConflict] sExp
            (sJump2, _) <- runActionQueue env0 [JumpToNextUnresolvedConflict] sJump1
            (sJump3, _) <- runActionQueue env0 [JumpToNextUnresolvedConflict] sJump2
            case (sJump1.conflictMerge, sJump2.conflictMerge, sJump3.conflictMerge) of
                (Just (MergeReady m1), Just (MergeReady m2), Just (MergeReady m3)) -> do
                    m1.lastJumpedConflictIdx `shouldBe` Just 0
                    m2.lastJumpedConflictIdx `shouldBe` Just 1
                    m3.lastJumpedConflictIdx `shouldBe` Just 0
                _ -> expectationFailure "Expected MergeReady for jump sequence"

            (sExpanded, _) <- runActionQueue env0
                [ ExpandPreviewBlocks False
                , ExpandRevisionBody False
                , ExpandRevisionDiff False
                ]
                sMerge
            sExpanded.previewRenderLimit `shouldBe` (defaultPreviewRenderLimit * 2)
            sExpanded.revisionHistory.bodyDisplayLimit `shouldBe` (defaultRevBodyDisplayLimit * 2)
            sExpanded.revisionHistory.diffLineLimit `shouldBe` (defaultDiffLineLimit * 2)

            (sAllExpanded, _) <- runActionQueue env0
                [ ExpandPreviewBlocks True
                , ExpandRevisionBody True
                , ExpandRevisionDiff True
                ]
                sExpanded
            sAllExpanded.previewRenderLimit `shouldBe` maxBound
            sAllExpanded.revisionHistory.bodyDisplayLimit `shouldBe` maxBound
            sAllExpanded.revisionHistory.diffLineLimit `shouldBe` maxBound

            -- CancelBulkExport and 401 session expiry both invoke abortBulkExport on active handle
            abortedRef <- newIORef ([] :: [Int])
            let envAbort :: ClientEnv
                envAbort = env0
                    { fileTransfer = env0.fileTransfer
                        { abortBulkExport = \ h -> modifyIORef' abortedRef (<> [h])
                        }
                    }
                sExporting :: ClientState
                sExporting = authState0 { isBulkExporting = True, bulkExportHandle = Just 42 }
            (sCancelled, _) <- runActionQueue envAbort [CancelBulkExport] sExporting
            sCancelled.bulkExportHandle `shouldBe` Nothing
            readIORef abortedRef >>= (`shouldBe` [42])
            (sExpired, _) <- runActionQueue envAbort [BulkExportDocLoaded 1 0 99 0 1 [] [] (Left (ClientApiError 401 (ApiError ErrUnauthorized "expired" Nothing)))] (authState0 { isBulkExporting = True, bulkExportHandle = Just 99 })
            sExpired.bulkExportHandle `shouldBe` Nothing
            readIORef abortedRef >>= (`shouldBe` [42, 99])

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
                    { id        = srvId
                    , title     = srvTitle
                    , body      = DocumentBody "server-old-body"
                    , format    = FormatMarkdown
                    , folder    = Nothing
                    , tags      = emptyTagSet
                    , revision  = initialRevisionNumber
                    , createdAt = sampleUtcTime
                    , updatedAt = sampleUtcTime
                    , deletedAt = Nothing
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
                    , baseRevision  = srvDoc.revision
                    , baseUpdatedAt = Just srvDoc.updatedAt
                    , baseMetadata  = Nothing
                    , queuedAt      = sampleLaterUtcTime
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
                    , baseRevision  = initialRevisionNumber
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , queuedAt      = sampleLaterUtcTime
                    }
                pendingMap :: Map.Map DocumentId PendingSyncSave
                pendingMap = Map.fromList [(srvDoc.id, pendingOverlay), (localId, pendingLocal)]
                mergedDocs :: [Document]
                mergedDocs = applyPendingSavesToBulkDocs uid pendingMap [srvDoc]
            length mergedDocs `shouldBe` 2
            any (\ d -> d.id == srvDoc.id && d.body == DocumentBody "unsynced-updated-body") mergedDocs `shouldBe` True
            any (\ d -> d.id == localId && d.body == DocumentBody "local-only-body") mergedDocs `shouldBe` True

            let pageResp :: DocumentListResponse
                pageResp = DocumentListResponse [toDocumentSummary srvDoc] 1
            (envBulk, _, _, _, _, exportsRef) <-
                mkFullMockClientEnv
                    (\ req ->
                        if Txt.isInfixOf "/api/documents?" req.url
                            then pure (Right (mkHttpResponse 200 (encodeStrict pageResp)))
                            else pure (Right (mkHttpResponse 200 (encodeStrict srvDoc)))
                    )
                    (pure (Right []))
                    (pure FilePickCancelled)
            let sBulk :: ClientState
                sBulk = authState0 { pendingSaves = pendingMap }
            (sDone, _) <- runActionQueue envBulk [RequestBulkExport] sBulk
            sDone.isBulkExporting `shouldBe` False
            sDone.lastError `shouldBe` Nothing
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
                [InlineText "詳細は", InlineLink u [InlineText "https://example.com/path"], InlineText "をご覧ください"] ->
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
                    { id        = docId
                    , title     = docTitle
                    , body      = DocumentBody "alpha beta gamma"
                    , format    = FormatMarkdown
                    , folder    = Nothing
                    , tags      = emptyTagSet
                    , revision  = initialRevisionNumber
                    , createdAt = sampleUtcTime
                    , updatedAt = sampleUtcTime
                    , deletedAt = Nothing
                    }
                sOpen :: ClientState
                sOpen = authState0 { selectedDocument = Just doc, draft = draftFromDocument doc }
            (env0, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))

            -- Selection-seeded EvtOpenSearch + matchCapped counter formatting
            (sSearch, _) <- runActionQueue env0 [EditorEventReceived (EvtOpenSearch False (Just "beta"))] sOpen
            sSearch.searchPanel.isOpen `shouldBe` True
            sSearch.searchPanel.query `shouldBe` "beta"
            let sCapped :: ClientState
                sCapped = applyEditorEvent (EvtSearchStatus (EditorSearchStatus 10000 3 True Nothing)) sSearch
            formatSearchMatchCounter jaMessages sCapped.searchPanel `shouldBe` ("3 / 10000+" <> jaMessages.documentsCountUnit)

            -- Switching to ModePreview closes search panel
            (sPrev, _) <- runActionQueue env0 [SetEditorViewMode ModePreview] sSearch
            sPrev.searchPanel.isOpen `shouldBe` False

            -- SoftDeleteDocument on dirty doc opens confirmation modal instead of deleting immediately
            let sDirty :: ClientState
                sDirty = sOpen { draftMetaDirty = True }
            (sConfirm, _) <- runActionQueue env0 [SoftDeleteDocument docId] sDirty
            sConfirm.confirmSoftDelete `shouldBe` Just docId
            sConfirm.mutatingDocumentId `shouldBe` Nothing

            -- Pagination drift: duplicate page advances serverListOffset and soft-delete decrements it
            let sPage1 :: ClientState
                sPage1 = applyDocumentsResult jaMessages 0 (Right (DocumentListResponse [toDocumentSummary doc] 2)) authState0
            sPage1.serverListOffset `shouldBe` 1
            let sAfterDel :: ClientState
                sAfterDel = applyDocumentSoftDeleted jaMessages doc.id (Right (withDocDeletedAt (Just sampleUtcTime) doc)) sPage1
            sAfterDel.serverListOffset `shouldBe` 0
            let sPage2 :: ClientState
                sPage2 = applyMoreDocumentsResult jaMessages 0 1 (Right (DocumentListResponse [toDocumentSummary doc] 2)) sPage1
            sPage2.serverListOffset `shouldBe` 2
            length sPage2.documentSummaries `shouldBe` 1

            -- Cancellable bulk trash mutation cleans up already-processed items on partial completion + cancel
            uidTrash <- mkSampleUserId "user-alice"
            docId2 <- expectRight (mkDocumentId "doc-m19-p3-2")
            let sTrashBusy :: ClientState
                sTrashBusy = authState0
                    { isBulkTrashMutating = True
                    , bulkTrashSeq        = 3
                    , bulkTrashProgress   = Just (0, 2)
                    , selectedDocument    = Just doc
                    , draft               = draftFromDocument doc
                    , cachedDocuments     = Map.singleton doc.id (CachedDocument uidTrash doc sampleUtcTime)
                    }
            (sAfterStep1, _) <- runUpdateStep env0 (BulkTrashStepCompleted authState0.authSessionSeq 3 True 2 [docId2] [] 0 (Right doc.id)) sTrashBusy
            sAfterStep1.selectedDocument `shouldBe` Nothing
            Map.member doc.id sAfterStep1.cachedDocuments `shouldBe` False
            (sTrashCancelled, _) <- runActionQueue env0 [CancelBulkTrash] sAfterStep1
            sTrashCancelled.isBulkTrashMutating `shouldBe` False
            sTrashCancelled.bulkTrashProgress `shouldBe` Nothing
            sTrashCancelled.bulkTrashSeq `shouldBe` 4
            statusNoticeMessage sTrashCancelled `shouldBe` Just jaMessages.noticeBulkTrashCancelled

    describe "M19 Phase 4: Extension params persistence, no-doc extension settings, and I18n localization" $ do
        it "allows opening extension settings without a selected document and localizes extension error/summary via UiMessages" $ do
            authBase <- mkAuthenticatedState
            (env0, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))

            -- ToggleExtensionsPanel works when selectedDocument == Nothing and renders extensionsNoDocHint
            (sNoDocOpen, _) <- runActionQueue env0 [ToggleExtensionsPanel] authBase
            sNoDocOpen.extensionsPanelOpen `shouldBe` True
            sNoDocOpen.mobilePane `shouldBe` PaneEditor
            let noDocHtml :: Text
                noDocHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sNoDocOpen (viewClient jaMessages sNoDocOpen)))
            noDocHtml `shouldSatisfy` Txt.isInfixOf jaMessages.extensionsNoDocHint

            -- Closing returns mobilePane to PaneList when no doc is selected
            (sNoDocClosed, _) <- runActionQueue env0 [ToggleExtensionsPanel] sNoDocOpen
            sNoDocClosed.extensionsPanelOpen `shouldBe` False
            sNoDocClosed.mobilePane `shouldBe` PaneList

            -- formatExtensionError translates "no_headings" via UiMessages, and custom UiMessages localizes panel UI
            let customMsgs :: UiMessages
                customMsgs = jaMessages
                    { errExtensionTocNoHeadings = "No headings found."
                    , extMdName                 = "Custom MD Formatter"
                    , extMdCmdTocLabel          = "Generate TOC"
                    }
            formatExtensionError customMsgs (ExtensionCommandFailed "no_headings")
                `shouldBe` (customMsgs.errExtensionFailedPrefix <> " (No headings found.)")
            let customPanelHtml :: Text
                customPanelHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sNoDocOpen (viewClient customMsgs sNoDocOpen)))
            customPanelHtml `shouldSatisfy` Txt.isInfixOf "Custom MD Formatter"
            customPanelHtml `shouldSatisfy` Txt.isInfixOf "Generate TOC"
            customPanelHtml `shouldSatisfy` Txt.isInfixOf "disabled"

            -- Opening extensions panel from mobile list view while a doc is selected switches mobilePane to PaneEditor
            docMob <- mkSampleDocument "doc-mob-ext" "モバイル文書"
            let sMobList :: ClientState
                sMobList = authBase { selectedDocument = Just docMob, draft = draftFromDocument docMob, mobilePane = PaneList }
            (sMobOpen, _) <- runActionQueue env0 [ToggleExtensionsPanel] sMobList
            sMobOpen.extensionsPanelOpen `shouldBe` True
            sMobOpen.mobilePane `shouldBe` PaneEditor

    describe "M21 Phase 1: Local delete clarity, idempotency replay ghost removal, and TabDocDeleted kind distinction" $ do
        it "labels local-* delete button and confirmation modals clearly as permanent local deletion and closes toolbar menu" $ do
            authBase <- mkAuthenticatedState
            (env0, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            localDoc <- mkSampleDocument "local-m21-del-1" "ローカル文書"
            let sLocal :: ClientState
                sLocal = (applyDocumentCreated jaMessages (Right localDoc) authBase)
                    { confirmSoftDelete = Just localDoc.id }
                htmlSoft :: Text
                htmlSoft = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sLocal (viewClient jaMessages sLocal)))
            htmlSoft `shouldSatisfy` Txt.isInfixOf jaMessages.actionDeleteLocalDoc
            htmlSoft `shouldSatisfy` Txt.isInfixOf jaMessages.confirmLocalDeleteTitle
            htmlSoft `shouldSatisfy` Txt.isInfixOf jaMessages.confirmLocalDeleteBody
            htmlSoft `shouldSatisfy` Txt.isInfixOf jaMessages.actionConfirmLocalDelete
            htmlSoft `shouldNotSatisfy` Txt.isInfixOf jaMessages.confirmSoftDeleteTitle

            let sLocalPerm :: ClientState
                sLocalPerm = sLocal { confirmSoftDelete = Nothing, confirmPermanentDelete = Just localDoc.id }
                htmlPerm :: Text
                htmlPerm = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sLocalPerm (viewClient jaMessages sLocalPerm)))
            htmlPerm `shouldSatisfy` Txt.isInfixOf jaMessages.confirmLocalDeleteTitle
            htmlPerm `shouldSatisfy` Txt.isInfixOf jaMessages.confirmLocalDeleteBody
            htmlPerm `shouldNotSatisfy` Txt.isInfixOf jaMessages.confirmPermanentDelBody

            -- RequestPermanentDelete closes toolbarMenuOpen and ConfirmPermanentDelete discards with noticeLocalDocDiscarded
            let sMenuOpen :: ClientState
                sMenuOpen = (applyDocumentCreated jaMessages (Right localDoc) authBase) { toolbarMenuOpen = True }
            (sReqPerm, _) <- runActionQueue env0 [RequestPermanentDelete localDoc.id] sMenuOpen
            sReqPerm.toolbarMenuOpen `shouldBe` False
            sReqPerm.confirmPermanentDelete `shouldBe` Just localDoc.id
            (sDiscarded, _) <- runActionQueue env0 [ConfirmPermanentDelete localDoc.id] sReqPerm
            sDiscarded.selectedDocument `shouldBe` Nothing
            statusNoticeMessage sDiscarded `shouldBe` Just jaMessages.noticeLocalDocDiscarded

        it "removes local-* ghost row, deduplicates totalDocuments, preserves pending body flag, and cleans IndexedDB on idempotencyReplayMismatch" $ do
            authBase <- mkAuthenticatedState
            deletedConflictsRef <- newIORef ([] :: [DocumentId])
            deletedPendingRef <- newIORef ([] :: [DocumentId])
            (env0, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            let envRec :: ClientEnv
                envRec = env0
                    { offlineStore = env0.offlineStore
                        { deleteSyncConflict = \ _ did -> modifyIORef' deletedConflictsRef (did :)
                        , deletePendingSave  = \ _ did -> modifyIORef' deletedPendingRef (did :)
                        }
                    }
            localDoc <- mkSampleDocument "local-m21-ghost-1" "ローカル初稿"
            serverDoc <- mkSampleDocument "doc-m21-server-1" "別タブ保存済み"
            let baseDraft :: EditorDraft
                baseDraft = draftFromDocument localDoc
                localDraft :: EditorDraft
                localDraft = EditorDraft baseDraft.titleInput (DocumentBody "最新ローカル本文") baseDraft.format baseDraft.folderInput baseDraft.tagsInput
                -- Both local-* and serverDoc exist in documentSummaries (duplicate ghost state)
                sSaving :: ClientState
                sSaving = (applyDocumentCreated jaMessages (Right localDoc) authBase)
                    { draft                = localDraft
                    , savingDocument       = Just (localDoc.id, localDraft)
                    , hasPendingEditorBody = True
                    , openingDocumentId    = Just localDoc.id
                    , restoredDraftDocId   = Just localDoc.id
                    , documentSummaries    = [toDocumentSummary localDoc, toDocumentSummary serverDoc]
                    , totalDocuments       = 2
                    }
            (sAfter, _) <- runActionQueue envRec [DocumentSaved sSaving.authSessionSeq localDoc.id (Right serverDoc)] sSaving
            map (.id) sAfter.documentSummaries `shouldBe` [serverDoc.id]
            sAfter.totalDocuments `shouldBe` 1
            fmap (.id) sAfter.selectedDocument `shouldBe` Just serverDoc.id
            sAfter.openingDocumentId `shouldBe` Just serverDoc.id
            sAfter.restoredDraftDocId `shouldBe` Just serverDoc.id
            sAfter.hasPendingEditorBody `shouldBe` True
            sAfter.draft.body `shouldBe` DocumentBody "最新ローカル本文"
            delConflicts <- readIORef deletedConflictsRef
            delPending <- readIORef deletedPendingRef
            (localDoc.id `elem` delConflicts && serverDoc.id `elem` delConflicts) `shouldBe` True
            (localDoc.id `elem` delPending && serverDoc.id `elem` delPending) `shouldBe` True

        it "distinguishes TabSoftDelete from TabPermanentDelete, preserves syncConflicts/offline trash, and syncs read-only editor" $ do
            authBase <- mkAuthenticatedState
            uid <- mkSampleUserId "user-alice"
            broadcastRef <- newIORef ([] :: [TabSyncEvent])
            (env0, _, cmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            let envRec :: ClientEnv
                envRec = env0
                    { offlineStore = env0.offlineStore
                        { broadcastTabEvent = \ ev -> modifyIORef' broadcastRef (ev :)
                        }
                    }
            doc <- mkSampleDocument "doc-m21-tab-1" "共有文書"

            -- Round-trip JSON for both delete kinds, legacy JSON without deleteKind, and invalid deleteKind rejection
            let softEv :: TabSyncEvent
                softEv = TabDocDeleted uid doc.id (TabSoftDelete (Just sampleLaterUtcTime))
                permEv :: TabSyncEvent
                permEv = TabDocDeleted uid doc.id TabPermanentDelete
            decodeTabSyncEventJson (encodeTabSyncEventJson softEv) `shouldBe` Just softEv
            decodeTabSyncEventJson (encodeTabSyncEventJson permEv) `shouldBe` Just permEv
            let legacyDeletedJson :: Text
                legacyDeletedJson = "{\"type\":\"doc_deleted\",\"ownerId\":\"user-alice\",\"docId\":\"doc-m21-tab-1\"}"
            decodeTabSyncEventJson legacyDeletedJson `shouldBe` Just permEv
            let invalidDeletedJson :: Text
                invalidDeletedJson = "{\"type\":\"doc_deleted\",\"ownerId\":\"user-alice\",\"docId\":\"doc-m21-tab-1\",\"deleteKind\":\"bogus\"}"
            decodeTabSyncEventJson invalidDeletedJson `shouldBe` Nothing

            -- DocumentSoftDeleted broadcasts TabSoftDelete with deletedAt
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleLaterUtcTime) doc
            (_, _) <- runActionQueue envRec [DocumentSoftDeleted authBase.authSessionSeq doc.id (Right trashedDoc)] authBase
            broadcasts <- readIORef broadcastRef
            broadcasts `shouldSatisfy` elem softEv

            -- TabSoftDelete preserves syncConflicts, marks cached doc/summary trashed, and syncs clean selected doc to read-only
            let conflictSave :: PendingSyncSave
                conflictSave = PendingSyncSave
                    { docId         = doc.id
                    , ownerId       = uid
                    , title         = doc.title
                    , body          = DocumentBody "退避本文"
                    , format        = doc.format
                    , folder        = doc.folder
                    , tags          = doc.tags
                    , baseRevision  = doc.revision
                    , baseUpdatedAt = Just doc.updatedAt
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleUtcTime
                    }
                conflict :: SyncConflict
                conflict = SyncConflict
                    { docId      = doc.id
                    , ownerId    = uid
                    , localSave  = conflictSave
                    , detectedAt = sampleUtcTime
                    , reason     = "conflict"
                    , kind       = ConflictRevisionMismatch
                    }
                cachedDoc :: CachedDocument
                cachedDoc = CachedDocument uid doc sampleUtcTime
                sWithConflict :: ClientState
                sWithConflict = authBase
                    { networkStatus         = NetworkOffline
                    , isServingOfflineCache = True
                    , selectedDocument      = Just doc
                    , draft                 = draftFromDocument doc
                    , cachedDocuments       = Map.singleton doc.id cachedDoc
                    , cachedDocSummaries    = Map.singleton doc.id (toCachedDocumentSummary cachedDoc)
                    , syncConflicts         = Map.singleton doc.id conflict
                    , documentSummaries     = [toDocumentSummary doc]
                    , totalDocuments        = 1
                    }
            writeIORef cmdRef []
            (sSoft, _) <- runActionQueue envRec [TabEventReceived softEv] sWithConflict
            Map.member doc.id sSoft.syncConflicts `shouldBe` True
            Map.member doc.id sSoft.cachedDocuments `shouldBe` True
            Map.member doc.id sSoft.cachedDocSummaries `shouldBe` True
            fmap (\ cd -> cd.document.deletedAt) (Map.lookup doc.id sSoft.cachedDocuments) `shouldBe` Just (Just sampleLaterUtcTime)
            fmap (\ cs -> cs.summary.deletedAt) (Map.lookup doc.id sSoft.cachedDocSummaries) `shouldBe` Just (Just sampleLaterUtcTime)
            fmap (.deletedAt) sSoft.selectedDocument `shouldBe` Just (Just sampleLaterUtcTime)
            sSoft.editorSyncVersion `shouldBe` (sWithConflict.editorSyncVersion + 1)
            cmdsAfterSoft <- readIORef cmdRef
            let hasReadOnlySet :: EditorCommand -> Bool
                hasReadOnlySet (CmdSyncDocument payload) = payload.readOnly
                hasReadOnlySet _                         = False
            cmdsAfterSoft `shouldSatisfy` any hasReadOnlySet
            -- Active filter hides trashed summary, while trashed filter displays it from offline cache
            sSoft.documentSummaries `shouldBe` []
            (sTrashView, _) <- runActionQueue envRec [RequestStatusFilter StatusTrashed] sSoft
            map (.id) sTrashView.documentSummaries `shouldBe` [doc.id]

            -- Dirty selected document is protected from overwriting deletedAt on TabSoftDelete
            let sDirtyOffline :: ClientState
                sDirtyOffline = sWithConflict { draftMetaDirty = True }
            (sSoftDirty, _) <- runActionQueue envRec [TabEventReceived softEv] sDirtyOffline
            fmap (.deletedAt) sSoftDirty.selectedDocument `shouldBe` Just Nothing

            -- TabPermanentDelete removes syncConflicts and cached entries
            (sPerm, _) <- runActionQueue envRec [TabEventReceived permEv] sSoft
            Map.member doc.id sPerm.syncConflicts `shouldBe` False
            Map.member doc.id sPerm.cachedDocuments `shouldBe` False
            Map.member doc.id sPerm.cachedDocSummaries `shouldBe` False

    describe "M21 Phase 2: Pagination offset on non-UpdatedDesc create, extension cursor/UTF-16, and NavOpenDocument draft notice" $ do
        it "does not skip server documents on LoadMoreDocuments after creating a doc under non-UpdatedDesc sort" $ do
            doc1 <- mkSampleDocument "doc-p2-1" "Alpha"
            doc2 <- mkSampleDocument "doc-p2-2" "Bravo"
            docNew <- mkSampleDocument "doc-p2-new" "Charlie"
            let s1 = toDocumentSummary doc1
                s2 = toDocumentSummary doc2
            reqUrlsRef <- newIORef ([] :: [Text])
            (envPg, _, _) <- mkMockClientEnv $ \ req -> do
                modifyIORef' reqUrlsRef (\ xs -> xs <> [req.url])
                pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [s2] 3))))
            authBase <- mkAuthenticatedState
            let sTitleAsc :: ClientState
                sTitleAsc = (applyDocumentsResult jaMessages 0 (Right (DocumentListResponse [s1] 2)) authBase)
                    { filterState = defaultFilterState { sortOrder = SortTitleAsc } }
            sTitleAsc.serverListOffset `shouldBe` 1

            -- Creating a new document under SortTitleAsc with unread pages must NOT advance serverListOffset
            let sAfterCreate :: ClientState
                sAfterCreate = applyDocumentCreated jaMessages (Right docNew) sTitleAsc
            sAfterCreate.serverListOffset `shouldBe` 1
            sAfterCreate.totalDocuments `shouldBe` 3
            map (.id) sAfterCreate.documentSummaries `shouldBe` [doc1.id, docNew.id]

            -- LoadMoreDocuments requests offset=1 (not offset=2), avoiding skipping doc2, and re-sorts [Alpha, Bravo, Charlie]
            (sAfterMore, _) <- runActionQueue envPg [LoadMoreDocuments] sAfterCreate
            urls <- readIORef reqUrlsRef
            urls `shouldBe` ["/api/documents?sort=title_asc&offset=1"]
            map (.id) sAfterMore.documentSummaries `shouldBe` [doc1.id, doc2.id, docNew.id]
            sAfterMore.serverListOffset `shouldBe` 2

            -- Creating a document when all server docs are already loaded DOES advance serverListOffset
            let sAllLoaded :: ClientState
                sAllLoaded = (applyDocumentsResult jaMessages 0 (Right (DocumentListResponse [s1] 1)) authBase)
                    { filterState = defaultFilterState { sortOrder = SortTitleAsc } }
                sAllAfterCreate :: ClientState
                sAllAfterCreate = applyDocumentCreated jaMessages (Right docNew) sAllLoaded
            sAllAfterCreate.serverListOffset `shouldBe` 2
            sAllAfterCreate.totalDocuments `shouldBe` 2

        it "preserves cursor position on no-op extension command and clamps selection in UTF-16 units for surrogate pairs" $ do
            authBase <- mkAuthenticatedState
            (env0, _, cmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            -- Surrogate-pair emoji (🎉 = 2 UTF-16 code units, 1 code point)
            let emojiBody :: Text
                emojiBody = "🎉🎉\nabc"
            computeTextStats emojiBody `shouldBe` EditorStats 2 8 1 1 0 0 6 0

            docEmoji <- do
                d <- mkSampleDocument "doc-p2-emoji" "絵文字"
                pure (Document d.id d.title (DocumentBody emojiBody) d.format d.folder d.tags d.revision d.createdAt d.updatedAt d.deletedAt)
            let trimExtId :: ExtensionId
                trimExtId = ExtensionId "trim-trailing-spaces"
                sAtCursor :: ClientState
                sAtCursor = (applyDocumentCreated jaMessages (Right docEmoji) authBase)
                    { enabledExtensions = Set.singleton trimExtId
                    , editorStats       = EditorStats
                        { lineCount          = 2
                        , charCount          = 8
                        , cursorLine         = 2
                        , cursorCol          = 4
                        , selectionStart     = 8
                        , selectionEnd       = 8
                        , codePointCount     = 6
                        , selectedCodePoints = 0
                        }
                    }
            -- No-op TrimTrailingSpaces must keep cursorLine=2, cursorCol=4, selectionEnd=8 and avoid editor sync
            writeIORef cmdRef []
            (sNoop, _) <- runActionQueue env0
                [RunExtensionCommand trimExtId (CommandId "trim")]
                sAtCursor
            sNoop.lastError `shouldBe` Nothing
            sNoop.editorStats.cursorLine `shouldBe` 2
            sNoop.editorStats.cursorCol `shouldBe` 4
            sNoop.editorStats.selectionStart `shouldBe` 8
            sNoop.editorStats.selectionEnd `shouldBe` 8
            sNoop.editorSyncVersion `shouldBe` sAtCursor.editorSyncVersion
            cmdsNoop <- readIORef cmdRef
            cmdsNoop `shouldBe` []

            -- Changing body with emoji keeps UTF-16 selection offset without truncating to codepoint count (6)
            docEmojiTrail <- do
                d <- mkSampleDocument "doc-p2-emoji-2" "絵文字2"
                pure (Document d.id d.title (DocumentBody "🎉🎉\nabc   ") d.format d.folder d.tags d.revision d.createdAt d.updatedAt d.deletedAt)
            let sEmojiTrail :: ClientState
                sEmojiTrail = (applyDocumentCreated jaMessages (Right docEmojiTrail) authBase)
                    { enabledExtensions = Set.singleton trimExtId
                    , editorStats       = EditorStats
                        { lineCount          = 2
                        , charCount          = 11
                        , cursorLine         = 2
                        , cursorCol          = 4
                        , selectionStart     = 8
                        , selectionEnd       = 8
                        , codePointCount     = 9
                        , selectedCodePoints = 0
                        }
                    }
            (sTrimmed, _) <- runActionQueue env0
                [RunExtensionCommand trimExtId (CommandId "trim")]
                sEmojiTrail
            sTrimmed.lastError `shouldBe` Nothing
            sTrimmed.draft.body `shouldBe` DocumentBody "🎉🎉\nabc"
            sTrimmed.editorStats.charCount `shouldBe` 8
            sTrimmed.editorStats.selectionStart `shouldBe` 8
            sTrimmed.editorStats.selectionEnd `shouldBe` 8

            -- No-op command with non-empty selection returns Just nextSelection and dispatches CmdSyncDocument with selection
            let tfExtId :: ExtensionId
                tfExtId = ExtensionId "text-transform"
                sSelNoop :: ClientState
                sSelNoop = sAtCursor
                    { enabledExtensions = Set.singleton tfExtId
                    , editorStats       = sAtCursor.editorStats { selectionStart = 5, selectionEnd = 8 }
                    }
            writeIORef cmdRef []
            (sSelAfter, _) <- runActionQueue env0
                [RunExtensionCommand tfExtId (CommandId "normalize-fullwidth-alnum")]
                sSelNoop
            sSelAfter.lastError `shouldBe` Nothing
            sSelAfter.editorSyncVersion `shouldBe` (sSelNoop.editorSyncVersion + 1)
            sSelAfter.editorStats.selectionStart `shouldBe` 5
            sSelAfter.editorStats.selectionEnd `shouldBe` 8
            cmdsSelNoop <- readIORef cmdRef
            let hasSelSync :: EditorCommand -> Bool
                hasSelSync (CmdSyncDocument payload) = payload.selection == Just (5, 8)
                hasSelSync _                         = False
            cmdsSelNoop `shouldSatisfy` any hasSelSync

        it "preserves noticeDraftRestored instead of overwriting with noticeOpenedFromCache on NavOpenDocument" $ do
            authBase <- mkAuthenticatedState
            uid <- mkSampleUserId "user-alice"
            (env0, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            doc <- mkSampleDocument "doc-p2-nav-1" "キャッシュ文書"
            let stored :: StoredDraft
                stored = StoredDraft
                    { docId         = doc.id
                    , ownerId       = Just uid
                    , titleInput    = toText doc.title
                    , body          = DocumentBody "復元される未保存ドラフト"
                    , format        = doc.format
                    , folderInput   = ""
                    , tagsInput     = ""
                    , baseUpdatedAt = doc.updatedAt
                    , savedAt       = sampleLaterUtcTime
                    }
                cached :: CachedDocument
                cached = CachedDocument uid doc sampleUtcTime
                sOffline :: ClientState
                sOffline = authBase
                    { networkStatus         = NetworkOffline
                    , isServingOfflineCache = True
                    , cachedDocuments       = Map.singleton doc.id cached
                    , cachedDocSummaries    = Map.singleton doc.id (toCachedDocumentSummary cached)
                    , storedDrafts          = Map.singleton doc.id stored
                    }
            (sOpened, _) <- runActionQueue env0 [RequestOpenDocument doc.id] sOffline
            statusNoticeMessage sOpened `shouldBe` Just jaMessages.noticeDraftRestored
            sOpened.draft.body `shouldBe` DocumentBody "復元される未保存ドラフト"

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
                    [ ListItem Nothing [InlineText "Item 1"] []
                    , ListItem Nothing [InlineText "Item 2"] []
                    , ListItem Nothing [InlineText "Item 3"] []
                    ]
                ]

            let looseOl :: Text
                looseOl = "1. First\n\n2. Second"
            parseMarkdown looseOl `shouldBe`
                [ MdOrderedList 1
                    [ ListItem Nothing [InlineText "First"] []
                    , ListItem Nothing [InlineText "Second"] []
                    ]
                ]

            let multiParaList :: Text
                multiParaList = "- First para\n\n  Second para\n\n- Next item"
            parseMarkdown multiParaList `shouldBe`
                [ MdUnorderedList
                    [ ListItem Nothing [InlineText "First para"] [MdParagraph [InlineText "Second para"]]
                    , ListItem Nothing [InlineText "Next item"] []
                    ]
                ]

            -- Nested loose list and multi-paragraph + child list combination
            let nestedLoose :: Text
                nestedLoose = "- Parent\n\n  Child para\n\n  - Child 1\n\n  - Child 2"
            parseMarkdown nestedLoose `shouldBe`
                [ MdUnorderedList
                    [ ListItem Nothing [InlineText "Parent"]
                        [ MdParagraph [InlineText "Child para"]
                        , MdUnorderedList
                            [ ListItem Nothing [InlineText "Child 1"] []
                            , ListItem Nothing [InlineText "Child 2"] []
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
                activeState = authBase
                    { selectedDocument = Just doc
                    , draft            = withDraftBody (DocumentBody "{漢字|かんじ}と《《強調》》") (draftFromDocument doc)
                    }

            -- Helper bar includes both Ruby and Bouten buttons with data-keep-editor-focus="true"
            let htmlActive :: Text
                htmlActive = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () activeState (viewClient jaMessages activeState)))
            htmlActive `shouldSatisfy` Txt.isInfixOf jaMessages.mdHelperRuby
            htmlActive `shouldSatisfy` Txt.isInfixOf jaMessages.mdHelperBouten
            htmlActive `shouldSatisfy` Txt.isInfixOf jaMessages.actionExportConverted

            -- ApplyRubySnippet dispatches CmdInsertRubySnippet
            (_, _) <- runUpdateStep env (ApplyRubySnippet "｜" "《" "》") activeState
            cmds <- readIORef cmdRef
            cmds `shouldSatisfy` elem (CmdInsertRubySnippet "｜" "《" "》")

            -- Run bundled ruby-tools normalize-ruby command (enabled by default)
            Set.member (ExtensionId "ruby-tools") activeState.enabledExtensions `shouldBe` True
            (sNorm, _) <- runActionQueue env
                [ UpdateExtensionParam (ExtensionId "ruby-tools") (CommandId "normalize-ruby") "bouten_mode" "ruby_dots"
                , RunExtensionCommand (ExtensionId "ruby-tools") (CommandId "normalize-ruby")
                ]
                activeState
            sNorm.draft.body `shouldBe` DocumentBody "漢字《かんじ》と強《・》調《・》"
            statusNoticeMessage sNorm `shouldBe` Just jaMessages.extRubyCmdNormSummary
            localizeExtensionSummary jaMessages (ExtensionId "ruby-tools") (CommandId "strip-ruby") (Map.singleton "strip_bouten" "true") Nothing
                `shouldBe` jaMessages.extRubyCmdStripAllSummary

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

            -- Direct renderStandaloneHtmlDocument sanity check
            renderStandaloneHtmlDocument "" HtmlBoutenCss (parseMarkdown "{漢|かん}")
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
            strippedNarouSpec.content `shouldSatisfy` Txt.isInfixOf "{コード保護|こーどほご} 《《保護》》"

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
                activeState = authBase
                    { selectedDocument = Just doc
                    , draft            = withDraftBody (DocumentBody "{漢字|かんじ}と《《強調》》") (draftFromDocument doc)
                    }

            (sOpen, _) <- runUpdateStep env OpenExportModal activeState
            sOpen.exportModalOpen `shouldBe` True
            let modalHtml :: Text
                modalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sOpen (viewClient jaMessages sOpen)))
            modalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.exportModalTitle
            modalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.exportHtmlBoutenLabel

            (sNarou, _) <- runActionQueue env
                [ SetExportTarget ExportNarou
                , SetExportBoutenOption ExportBoutenStrip
                , ToggleExportStripMarkdown
                ]
                sOpen
            let narouModalHtml :: Text
                narouModalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sNarou (viewClient jaMessages sNarou)))
            narouModalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.exportBoutenLabel
            narouModalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.exportStripMarkdownLabel

            (sDone, _) <- runActionQueue env [ExecuteConvertedExport] sNarou
            sDone.exportModalOpen `shouldBe` False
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
            (sReopen, _) <- runUpdateStep env OpenExportModal sDone
            sReopen.exportModalOpen `shouldBe` True
            (sClosed, _) <- runUpdateStep env CloseExportModal sReopen
            sClosed.exportModalOpen `shouldBe` False
            (sReopen2, _) <- runUpdateStep env OpenExportModal sClosed
            (sReturned, _) <- runActionQueue env [ReturnToList, ConfirmDiscardNavigation] sReopen2
            sReturned.exportModalOpen `shouldBe` False

    describe "M25 per-document URL routing, deep-linking, and History API" $ do
        it "parses and formats root and subdirectory document URLs accurately" $ do
            docId <- expectRight (mkDocumentId "550e8400-e29b-41d4-a716-446655440000")
            let subBase :: AppBasePath
                subBase = resolveAppBasePath "/editor/" "" "/"
            formatAppRoute defaultAppBasePath RouteHome `shouldBe` "/"
            formatAppRoute defaultAppBasePath (RouteDocument docId) `shouldBe` "/documents/550e8400-e29b-41d4-a716-446655440000"
            formatAppRoute subBase RouteHome `shouldBe` "/editor/"
            formatAppRoute subBase (RouteDocument docId) `shouldBe` "/editor/documents/550e8400-e29b-41d4-a716-446655440000"

            parseAppRoute defaultAppBasePath "/" `shouldBe` ParsedRoute RouteHome
            parseAppRoute defaultAppBasePath "/index.html" `shouldBe` ParsedRoute RouteHome
            parseAppRoute defaultAppBasePath "/documents/550e8400-e29b-41d4-a716-446655440000" `shouldBe` ParsedRoute (RouteDocument docId)
            parseAppRoute defaultAppBasePath "/documents/550e8400-e29b-41d4-a716-446655440000/?foo=1#tt-md-heading-1" `shouldBe` ParsedRoute (RouteDocument docId)
            parseAppRoute subBase "/editor" `shouldBe` ParsedRoute RouteHome
            parseAppRoute subBase "/editor/" `shouldBe` ParsedRoute RouteHome
            parseAppRoute subBase "/editor/documents/550e8400-e29b-41d4-a716-446655440000/" `shouldBe` ParsedRoute (RouteDocument docId)

            -- Invalid document routes (empty ID, over 64 chars, disallowed char, extra segment)
            parseAppRoute defaultAppBasePath "/documents" `shouldBe` InvalidDocumentRoute ""
            parseAppRoute defaultAppBasePath "/documents/" `shouldBe` InvalidDocumentRoute ""
            parseAppRoute defaultAppBasePath "/documents/bad.js" `shouldBe` InvalidDocumentRoute "bad.js"
            parseAppRoute defaultAppBasePath ("/documents/" <> Txt.replicate 65 "a") `shouldBe` InvalidDocumentRoute (Txt.replicate 65 "a")
            parseAppRoute subBase "/editor/documents/doc-1/extra" `shouldBe` InvalidDocumentRoute "doc-1/extra"

        it "prioritizes startup deep-link over stored draft auto-open and syncs URL via replaceState" $ do
            session <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            docA <- mkSampleDocument "doc-a" "ドラフトA"
            docB <- mkSampleDocument "doc-b" "ディープリンクB"
            let subBase :: AppBasePath
                subBase = resolveAppBasePath "/editor" "" "/editor/documents/doc-b"

                draftA :: StoredDraft
                draftA = StoredDraft
                    { docId         = docA.id
                    , ownerId       = Just session.user.id
                    , titleInput    = "ドラフトA"
                    , body          = DocumentBody "未保存ドラフト"
                    , format        = FormatMarkdown
                    , folderInput   = ""
                    , tagsInput     = ""
                    , baseUpdatedAt = docA.updatedAt
                    , savedAt       = sampleLaterUtcTime
                    }
            navLogRef <- newIORef ([] :: [(HistoryMode, Text)])
            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodGet, "/api/health")          -> pure (Right (mkHttpResponse 200 (encodeStrict healthOk)))
                    (MethodGet, "/api/auth/me")         -> pure (Right (mkHttpResponse 200 (encodeStrict session)))
                    (MethodGet, "/api/tags")            -> pure (Right (mkHttpResponse 200 (encodeStrict (TagListResponse []))))
                    (MethodGet, "/api/folders")         -> pure (Right (mkHttpResponse 200 (encodeStrict (FolderListResponse []))))
                    (MethodGet, "/api/documents/doc-a") -> pure (Right (mkHttpResponse 200 (encodeStrict docA)))
                    (MethodGet, "/api/documents/doc-b") -> pure (Right (mkHttpResponse 200 (encodeStrict docB)))
                    (MethodGet, u) | u == "/api/documents" || "/api/documents?" `Txt.isPrefixOf` u ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [toDocumentSummary docA, toDocumentSummary docB] 2))))
                    _ -> pure (Right (mkHttpResponse 404 (encodeStrict (ApiError ErrNotFound "not found" Nothing))))
                )
                (pure (Right [draftA]))
                (pure FilePickCancelled)
            let envDeep :: ClientEnv
                envDeep = baseEnv
                    { router = BrowserRouter
                        { appBasePath       = subBase
                        , readPathname      = pure "/editor/documents/doc-b/"
                        , updateBrowserPath = \ mode path -> modifyIORef' navLogRef (\ xs -> xs <> [(mode, path)])
                        }
                    }
            (stDeep, _) <- runActionQueue envDeep [Initialize] (initialClientState bundledExtensions)
            fmap (.id) stDeep.selectedDocument `shouldBe` Just docB.id
            stDeep.pendingDeepLinkDocId `shouldBe` Nothing
            deepLog <- readIORef navLogRef
            deepLog `shouldBe` [(HistoryReplace, "/editor/documents/doc-b")]

            -- Launching at app root auto-opens latest draft and replaces URL
            writeIORef navLogRef []
            let envRoot :: ClientEnv
                envRoot = envDeep
                    { router = envDeep.router { readPathname = pure "/editor/" }
                    }
            (stRoot, _) <- runActionQueue envRoot [Initialize] (initialClientState bundledExtensions)
            fmap (.id) stRoot.selectedDocument `shouldBe` Just docA.id
            rootLog <- readIORef navLogRef
            rootLog `shouldBe` [(HistoryReplace, "/editor/documents/doc-a")]

        it "preserves deep-link across login, rejects unauthorized/missing docs to root, and clears on register or invalid URL" $ do
            aliceSession <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            bobSession   <- mkSampleAuthSession "user-bob" "bob" (Just "ボブ")
            aliceDoc     <- mkSampleDocument "doc-alice-1" "アリスの文書"
            trashedDoc   <- withDocDeletedAt (Just sampleLaterUtcTime) <$> mkSampleDocument "doc-alice-trash" "ゴミ箱文書"
            loggedInRef  <- newIORef (Nothing :: Maybe AuthSessionResponse)
            navLogRef    <- newIORef ([] :: [(HistoryMode, Text)])
            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> do
                    mSess <- readIORef loggedInRef
                    case (req.method, req.url) of
                        (MethodGet, "/api/health") ->
                            pure (Right (mkHttpResponse 200 (encodeStrict healthOk)))
                        (MethodGet, "/api/auth/me") -> case mSess of
                            Nothing -> pure (Right (mkHttpResponse 401 (encodeStrict (ApiError ErrUnauthorized "unauth" Nothing))))
                            Just s  -> pure (Right (mkHttpResponse 200 (encodeStrict s)))
                        (MethodPost, "/api/auth/login") ->
                            if "\"bob\"" `Txt.isInfixOf` maybe "" TxtEnc.decodeUtf8Lenient req.body
                                then do
                                    writeIORef loggedInRef (Just bobSession)
                                    pure (Right (mkHttpResponse 200 (encodeStrict bobSession)))
                                else do
                                    writeIORef loggedInRef (Just aliceSession)
                                    pure (Right (mkHttpResponse 200 (encodeStrict aliceSession)))
                        (MethodPost, "/api/auth/register") -> do
                            writeIORef loggedInRef (Just bobSession)
                            pure (Right (mkHttpResponse 201 (encodeStrict bobSession)))
                        (MethodGet, "/api/tags") ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (TagListResponse []))))
                        (MethodGet, "/api/folders") ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (FolderListResponse []))))
                        (MethodGet, u) | u == "/api/documents" || "/api/documents?" `Txt.isPrefixOf` u ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [] 0))))
                        (MethodGet, "/api/documents/doc-alice-1") ->
                            case mSess of
                                Just s | s.user.id == aliceSession.user.id ->
                                    pure (Right (mkHttpResponse 200 (encodeStrict aliceDoc)))
                                _ ->
                                    pure (Right (mkHttpResponse 404 (encodeStrict (ApiError ErrNotFound "not found" Nothing))))
                        (MethodGet, "/api/documents/doc-alice-trash") ->
                            case mSess of
                                Just s | s.user.id == aliceSession.user.id ->
                                    pure (Right (mkHttpResponse 200 (encodeStrict trashedDoc)))
                                _ ->
                                    pure (Right (mkHttpResponse 404 (encodeStrict (ApiError ErrNotFound "not found" Nothing))))
                        _ -> pure (Right (mkHttpResponse 404 (encodeStrict (ApiError ErrNotFound "not found" Nothing))))
                )
                (pure (Right []))
                (pure FilePickCancelled)

            let mkEnvAt :: Text -> ClientEnv
                mkEnvAt initialPath = baseEnv
                    { router = BrowserRouter
                        { appBasePath       = defaultAppBasePath
                        , readPathname      = pure initialPath
                        , updateBrowserPath = \ mode path -> modifyIORef' navLogRef (\ xs -> xs <> [(mode, path)])
                        }
                    }

            -- 1. Unauthenticated deep-link -> login as owner -> opens target document automatically
            let envAlice :: ClientEnv
                envAlice = mkEnvAt "/documents/doc-alice-1"
            (stUnauth, _) <- runActionQueue envAlice [Initialize] (initialClientState bundledExtensions)
            stUnauth.pendingDeepLinkDocId `shouldBe` Just aliceDoc.id
            (stAuthedAlice, _) <- runActionQueue envAlice
                [ UpdateAuthUsername "alice"
                , UpdateAuthPassword "alice-secret-123"
                , SubmitAuthForm
                ]
                stUnauth
            fmap (.id) stAuthedAlice.selectedDocument `shouldBe` Just aliceDoc.id
            stAuthedAlice.pendingDeepLinkDocId `shouldBe` Nothing

            -- 2. Unauthenticated deep-link -> login as different user (Bob) -> 404 rejected, URL reset to root
            writeIORef loggedInRef Nothing
            writeIORef navLogRef []
            (stUnauth2, _) <- runActionQueue envAlice [Initialize] (initialClientState bundledExtensions)
            (stAuthedBob, _) <- runActionQueue envAlice
                [ UpdateAuthUsername "bob"
                , UpdateAuthPassword "bob-secret-123"
                , SubmitAuthForm
                ]
                stUnauth2
            stAuthedBob.selectedDocument `shouldBe` Nothing
            stAuthedBob.lastError `shouldBe` Just jaMessages.errDeepLinkUnavailable
            stAuthedBob.mobilePane `shouldBe` PaneList
            bobLog <- readIORef navLogRef
            bobLog `shouldBe` [(HistoryReplace, "/")]

            -- 3. Unauthenticated deep-link -> register new account -> pending deep-link cleared, URL reset to root
            writeIORef loggedInRef Nothing
            writeIORef navLogRef []
            (stUnauth3, _) <- runActionQueue envAlice [Initialize] (initialClientState bundledExtensions)
            (stReg, _) <- runActionQueue envAlice
                [ SwitchAuthMode AuthModeRegister
                , UpdateAuthUsername "newbob"
                , UpdateAuthPassword "newbob-secret-123"
                , UpdateAuthPasswordConfirm "newbob-secret-123"
                , SubmitAuthForm
                ]
                stUnauth3
            stReg.selectedDocument `shouldBe` Nothing
            stReg.pendingDeepLinkDocId `shouldBe` Nothing
            stReg.lastError `shouldBe` Nothing
            regLog <- readIORef navLogRef
            regLog `shouldBe` [(HistoryReplace, "/")]

            -- 4. Trashed document deep-link owned by user opens cleanly as read-only trashed document
            writeIORef loggedInRef (Just aliceSession)
            writeIORef navLogRef []
            (stTrash, _) <- runActionQueue (mkEnvAt "/documents/doc-alice-trash") [Initialize] (initialClientState bundledExtensions)
            fmap (.id) stTrash.selectedDocument `shouldBe` Just trashedDoc.id
            fmap isTrashed stTrash.selectedDocument `shouldBe` Just True

            -- 5. Invalid document URL resets immediately to root with error banner
            writeIORef navLogRef []
            (stInvalid, _) <- runActionQueue (mkEnvAt "/documents/bad.id") [Initialize] (initialClientState bundledExtensions)
            stInvalid.lastError `shouldBe` Just jaMessages.errInvalidDocumentUrl
            stInvalid.pendingDeepLinkDocId `shouldBe` Nothing
            invalidLog <- readIORef navLogRef
            invalidLog `shouldBe` [(HistoryReplace, "/")]

        it "enforces strict owner matching for offline deep-links and rejects uncached or foreign docs" $ do
            aliceSession <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            bobSession   <- mkSampleAuthSession "user-bob" "bob" (Just "ボブ")
            aliceDoc     <- mkSampleDocument "doc-off-alice" "オフラインアリス"
            bobDoc       <- mkSampleDocument "doc-off-bob" "オフラインボブ"
            navLogRef    <- newIORef ([] :: [(HistoryMode, Text)])
            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Left "offline"))
                (pure (Right []))
                (pure FilePickCancelled)
            let offlineStoreWithDocs :: OfflineStore
                offlineStoreWithDocs = noopOfflineStore
                    { isBrowserOnline      = pure False
                    , loadCachedAuthProfile = pure (Right (Just (CachedAuthProfile aliceSession.user sampleUtcTime Nothing)))
                    , listCachedDocumentSummaries = pure (Right
                        [ CachedDocumentSummary aliceSession.user.id (toDocumentSummary aliceDoc) sampleUtcTime
                        , CachedDocumentSummary bobSession.user.id (toDocumentSummary bobDoc) sampleUtcTime
                        ])
                    , getCachedDocument = \ reqUid did ->
                        if reqUid == aliceSession.user.id && did == aliceDoc.id
                            then pure (Right (Just (CachedDocument aliceSession.user.id aliceDoc sampleUtcTime)))
                            else if reqUid == bobSession.user.id && did == bobDoc.id
                                then pure (Right (Just (CachedDocument bobSession.user.id bobDoc sampleUtcTime)))
                                else pure (Right Nothing)
                    }

                mkOfflineEnv :: Text -> ClientEnv
                mkOfflineEnv initialPath = baseEnv
                    { offlineStore = offlineStoreWithDocs
                    , router       = BrowserRouter
                        { appBasePath       = defaultAppBasePath
                        , readPathname      = pure initialPath
                        , updateBrowserPath = \ mode path -> modifyIORef' navLogRef (\ xs -> xs <> [(mode, path)])
                        }
                    }

            -- Own cached document opens offline
            (stOwn, _) <- runActionQueue (mkOfflineEnv "/documents/doc-off-alice") [Initialize] (initialClientState bundledExtensions)
            fmap (.id) stOwn.selectedDocument `shouldBe` Just aliceDoc.id
            ownLog <- readIORef navLogRef
            ownLog `shouldBe` [(HistoryReplace, "/documents/doc-off-alice")]

            -- Foreign user's cached document is rejected and URL reverts to root
            writeIORef navLogRef []
            (stForeign, _) <- runActionQueue (mkOfflineEnv "/documents/doc-off-bob") [Initialize] (initialClientState bundledExtensions)
            stForeign.selectedDocument `shouldBe` Nothing
            stForeign.lastError `shouldBe` Just jaMessages.errDeepLinkOfflineUnavailable
            stForeign.mobilePane `shouldBe` PaneList
            foreignLog <- readIORef navLogRef
            foreignLog `shouldBe` [(HistoryReplace, "/")]

        it "synchronizes pushState/replaceState across navigation, popstate with unsaved guard, TOC hash, local-* promotion, and multi-tab events" $ do
            session <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            docA    <- mkSampleDocument "doc-a" "文書A"
            docB    <- mkSampleDocument "doc-b" "文書B"
            docC    <- mkSampleDocument "doc-c" "新規文書C"
            localDoc <- mkSampleDocument "local-20261129-1" "新規文書C"
            let localId :: DocumentId
                localId = localDoc.id
            navLogRef <- newIORef ([] :: [(HistoryMode, Text)])
            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodGet, "/api/documents/doc-a") -> pure (Right (mkHttpResponse 200 (encodeStrict docA)))
                    (MethodGet, "/api/documents/doc-b") -> pure (Right (mkHttpResponse 200 (encodeStrict docB)))
                    (MethodPost, "/api/documents")      -> pure (Right (mkHttpResponse 201 (encodeStrict docC)))
                    (MethodDelete, "/api/documents/doc-a") -> pure (Right (mkHttpResponse 200 (encodeStrict (withDocDeletedAt (Just sampleLaterUtcTime) docA))))
                    (MethodPost, "/api/auth/logout")    -> pure (Right (mkHttpResponse 204 ""))
                    (MethodGet, "/api/tags")            -> pure (Right (mkHttpResponse 200 (encodeStrict (TagListResponse []))))
                    (MethodGet, "/api/folders")         -> pure (Right (mkHttpResponse 200 (encodeStrict (FolderListResponse []))))
                    (MethodGet, u) | u == "/api/documents" || "/api/documents?" `Txt.isPrefixOf` u ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [toDocumentSummary docA, toDocumentSummary docB] 2))))
                    _ -> pure (Right (mkHttpResponse 404 (encodeStrict (ApiError ErrNotFound "not found" Nothing))))
                )
                (pure (Right []))
                (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { router = BrowserRouter
                        { appBasePath       = defaultAppBasePath
                        , readPathname      = pure "/"
                        , updateBrowserPath = \ mode path -> modifyIORef' navLogRef (\ xs -> xs <> [(mode, path)])
                        }
                    }

            -- 1. Open A -> Open B -> Create C push history entries
            let s0 :: ClientState
                s0 = mkAuthenticatedStateFor session
            (sA, _) <- runActionQueue env [RequestOpenDocument docA.id] s0
            (sB, _) <- runActionQueue env [RequestOpenDocument docB.id] sA
            (sC, _) <- runActionQueue env [RequestCreateDocument] sB
            fmap (.id) sC.selectedDocument `shouldBe` Just docC.id
            log1 <- readIORef navLogRef
            log1 `shouldBe`
                [ (HistoryPush, "/documents/doc-a")
                , (HistoryPush, "/documents/doc-b")
                , (HistoryPush, "/documents/doc-c")
                ]

            -- 2. Dirty edit on docC + same-path popstate (from Markdown TOC #heading click) does NOT trigger modal or URL rewrite
            writeIORef navLogRef []
            (sDirty, _) <- runActionQueue env [UpdateDraftTitle "未保存タイトル"] sC
            (sAfterTocPop, _) <- runActionQueue env [BrowserPopState "/documents/doc-c"] sDirty
            sAfterTocPop.pendingNavigation `shouldBe` Nothing
            tocLog <- readIORef navLogRef
            tocLog `shouldBe` []

            -- 3. popstate to docA while dirty restores docC URL via replaceState and opens unsaved modal; cancel keeps docC
            (sPopModal, _) <- runActionQueue env [BrowserPopState "/documents/doc-a"] sAfterTocPop
            sPopModal.pendingNavigation `shouldBe` Just (NavPopStateRoute (RouteDocument docA.id))
            popModalLog <- readIORef navLogRef
            popModalLog `shouldBe` [(HistoryReplace, "/documents/doc-c")]

            writeIORef navLogRef []
            (sCancelled, _) <- runActionQueue env [CancelPendingNavigation] sPopModal
            sCancelled.pendingNavigation `shouldBe` Nothing
            fmap (.id) sCancelled.selectedDocument `shouldBe` Just docC.id

            -- 4. Confirming discard navigates to docA and syncs URL via replaceState
            (sPopModal2, _) <- runActionQueue env [BrowserPopState "/documents/doc-a"] sCancelled
            writeIORef navLogRef []
            (sConfirmedA, _) <- runActionQueue env [ConfirmDiscardNavigation] sPopModal2
            fmap (.id) sConfirmedA.selectedDocument `shouldBe` Just docA.id
            confirmLog <- readIORef navLogRef
            confirmLog `shouldBe` [(HistoryReplace, "/documents/doc-a")]

            -- 5. Clean popstate to root clears selection without pushing extra history
            writeIORef navLogRef []
            (sHome, _) <- runActionQueue env [BrowserPopState "/"] sConfirmedA
            sHome.selectedDocument `shouldBe` Nothing
            sHome.mobilePane `shouldBe` PaneList
            homeLog <- readIORef navLogRef
            homeLog `shouldBe` []

            -- 6. Soft-deleting selected document replaces URL back to root
            (sReopenA, _) <- runActionQueue env [RequestOpenDocument docA.id] sHome
            writeIORef navLogRef []
            (sDeleted, _) <- runActionQueue env [SoftDeleteDocument docA.id] sReopenA
            sDeleted.selectedDocument `shouldBe` Nothing
            delLog <- readIORef navLogRef
            delLog `shouldBe` [(HistoryReplace, "/")]

            -- 7. Multi-tab promotion of local-* document updates URL via replaceState, and logout resets URL to root
            let sLocal :: ClientState
                sLocal = sDeleted
                    { selectedDocument = Just localDoc
                    , draft            = draftFromDocument localDoc
                    , mobilePane       = PaneEditor
                    }
            writeIORef navLogRef []
            (sPromoted, _) <- runActionQueue env [TabEventReceived (TabDocSaved session.user.id (Just localId) docC.id initialRevisionNumber)] sLocal
            fmap (.id) sPromoted.selectedDocument `shouldBe` Just docC.id
            promoLog <- readIORef navLogRef
            promoLog `shouldBe` [(HistoryReplace, "/documents/doc-c")]

            writeIORef navLogRef []
            (sLoggedOut, _) <- runActionQueue env [RequestLogout] sPromoted
            sLoggedOut.selectedDocument `shouldBe` Nothing
            logoutLog <- readIORef navLogRef
            logoutLog `shouldBe` [(HistoryReplace, "/")]

        it "covers DocumentSaved local-* promotion, popstate 404/invalid reconciliation, conflict/merge URL sync, DraftsLoaded error, and invalid URL with existing draft" $ do
            session  <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            docA     <- mkSampleDocument "doc-a" "文書A"
            docB     <- mkSampleDocument "doc-b" "文書B"
            localDoc <- mkSampleDocument "local-20261129-2" "文書B"
            navLogRef <- newIORef ([] :: [(HistoryMode, Text)])
            let draftA :: StoredDraft
                draftA = StoredDraft
                    { docId         = docA.id
                    , ownerId       = Just session.user.id
                    , titleInput    = "文書A"
                    , body          = DocumentBody "未保存ドラフト"
                    , format        = FormatMarkdown
                    , folderInput   = ""
                    , tagsInput     = ""
                    , baseUpdatedAt = docA.updatedAt
                    , savedAt       = sampleLaterUtcTime
                    }
            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodGet, "/api/health")          -> pure (Right (mkHttpResponse 200 (encodeStrict healthOk)))
                    (MethodGet, "/api/auth/me")         -> pure (Right (mkHttpResponse 200 (encodeStrict session)))
                    (MethodGet, "/api/tags")            -> pure (Right (mkHttpResponse 200 (encodeStrict (TagListResponse []))))
                    (MethodGet, "/api/folders")         -> pure (Right (mkHttpResponse 200 (encodeStrict (FolderListResponse []))))
                    (MethodGet, "/api/documents/doc-a") -> pure (Right (mkHttpResponse 200 (encodeStrict docA)))
                    (MethodGet, "/api/documents/doc-b") -> pure (Right (mkHttpResponse 200 (encodeStrict docB)))
                    (MethodPost, "/api/documents")      -> pure (Right (mkHttpResponse 201 (encodeStrict docB)))
                    (MethodGet, u) | u == "/api/documents" || "/api/documents?" `Txt.isPrefixOf` u ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [toDocumentSummary docA, toDocumentSummary docB] 2))))
                    _ -> pure (Right (mkHttpResponse 404 (encodeStrict (ApiError ErrNotFound "not found" Nothing))))
                )
                (pure (Right [draftA]))
                (pure FilePickCancelled)

            let mkEnv :: Text -> ClientEnv
                mkEnv p = baseEnv
                    { router = BrowserRouter
                        { appBasePath       = defaultAppBasePath
                        , readPathname      = pure p
                        , updateBrowserPath = \ mode path -> modifyIORef' navLogRef (\ xs -> xs <> [(mode, path)])
                        }
                    }

            -- 1. Invalid initial URL with an existing stored draft suppresses auto-open and preserves error + root URL
            (stBadWithDraft, _) <- runActionQueue (mkEnv "/documents/bad.id") [Initialize] (initialClientState bundledExtensions)
            stBadWithDraft.selectedDocument `shouldBe` Nothing
            stBadWithDraft.lastError `shouldBe` Just jaMessages.errInvalidDocumentUrl
            badDraftLog <- readIORef navLogRef
            badDraftLog `shouldBe` [(HistoryReplace, "/")]

            -- 2. DraftsLoaded failure still opens deep-link document once OfflineSummariesLoaded finishes
            writeIORef navLogRef []
            let envDraftErr :: ClientEnv
                envDraftErr = (mkEnv "/documents/doc-b")
                    { draftStorage = baseEnv.draftStorage { listStoredDrafts = pure (Left "idb failed") }
                    }
            (stDraftErr, _) <- runActionQueue envDraftErr [Initialize] (initialClientState bundledExtensions)
            fmap (.id) stDraftErr.selectedDocument `shouldBe` Just docB.id
            draftErrLog <- readIORef navLogRef
            draftErrLog `shouldBe` [(HistoryReplace, "/documents/doc-b")]

            -- 3. DocumentSaved promoting local-* document updates own tab URL via replaceState
            let envNorm :: ClientEnv
                envNorm = mkEnv "/"

                pendingLocal :: PendingSyncSave
                pendingLocal = PendingSyncSave
                    { docId         = localDoc.id
                    , ownerId       = session.user.id
                    , title         = localDoc.title
                    , body          = localDoc.body
                    , format        = localDoc.format
                    , folder        = localDoc.folder
                    , tags          = localDoc.tags
                    , baseRevision  = initialRevisionNumber
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = True
                    , queuedAt      = sampleUtcTime
                    }

                sLocalOpen :: ClientState
                sLocalOpen = (mkAuthenticatedStateFor session)
                    { selectedDocument = Just localDoc
                    , draft            = draftFromDocument localDoc
                    , mobilePane       = PaneEditor
                    , pendingSaves     = Map.singleton localDoc.id pendingLocal
                    }
            writeIORef navLogRef []
            (sSavedPromoted, _) <- runActionQueue envNorm [SaveCurrentDocument] sLocalOpen
            fmap (.id) sSavedPromoted.selectedDocument `shouldBe` Just docB.id
            savePromoLog <- readIORef navLogRef
            savePromoLog `shouldBe` [(HistoryReplace, "/documents/doc-b")]

            -- 4. Clean popstate to missing document (404) clears selectedDocument and resets URL to root;
            --    dirty popstate to invalid URL preserves current doc and restores its URL.
            writeIORef navLogRef []
            (sPop404, _) <- runActionQueue envNorm [BrowserPopState "/documents/missing-doc-999"] sSavedPromoted
            sPop404.selectedDocument `shouldBe` Nothing
            sPop404.lastError `shouldBe` Just jaMessages.errDeepLinkUnavailable
            pop404Log <- readIORef navLogRef
            pop404Log `shouldBe` [(HistoryReplace, "/")]

            (sOpenB, _) <- runActionQueue envNorm [RequestOpenDocument docB.id] sPop404
            (sDirtyB, _) <- runActionQueue envNorm [UpdateDraftTitle "編集中B"] sOpenB
            writeIORef navLogRef []
            (sDirtyInvalidPop, _) <- runActionQueue envNorm [BrowserPopState "/documents/bad.id"] sDirtyB
            fmap (.id) sDirtyInvalidPop.selectedDocument `shouldBe` Just docB.id
            sDirtyInvalidPop.lastError `shouldBe` Just jaMessages.errInvalidDocumentUrl
            dirtyPopLog <- readIORef navLogRef
            dirtyPopLog `shouldBe` [(HistoryReplace, "/documents/doc-b")]

            -- 5. ApplyConflictLocalCopy and ConflictMergeSaved synchronize URL via pushState
            let conflictItem :: SyncConflict
                conflictItem = SyncConflict
                    { docId      = docA.id
                    , ownerId    = session.user.id
                    , localSave  = pendingLocal { docId = docA.id, isLocalCreate = False }
                    , detectedAt = sampleLaterUtcTime
                    , reason     = jaMessages.errSyncConflictReason
                    , kind       = ConflictRevisionMismatch
                    }

                sWithConflict :: ClientState
                sWithConflict = (mkAuthenticatedStateFor session)
                    { cachedDocuments = Map.singleton docA.id (CachedDocument session.user.id docA sampleUtcTime)
                    , syncConflicts   = Map.singleton docA.id conflictItem
                    }
            writeIORef navLogRef []
            (sAppliedConflict, _) <- runActionQueue envNorm [ApplyConflictLocalCopy docA.id] sWithConflict
            fmap (.id) sAppliedConflict.selectedDocument `shouldBe` Just docA.id
            conflictLog <- readIORef navLogRef
            conflictLog `shouldBe` [(HistoryPush, "/documents/doc-a")]

            writeIORef navLogRef []
            (sMerged, _) <- runActionQueue envNorm [ConflictMergeSaved 1 docB.id (Right docB)] (mkAuthenticatedStateFor session)
            fmap (.id) sMerged.selectedDocument `shouldBe` Just docB.id
            mergeLog <- readIORef navLogRef
            mergeLog `shouldBe` [(HistoryPush, "/documents/doc-b")]

    describe "Cross-device same-document reopen and refresh sync" $ do
        it "refreshes server-updated content when returning to list and reopening the same document online, and on RefreshAll / BrowserPopState" $ do
            session <- mkSampleAuthSession "user-reopen" "reopen" (Just "再取得テスト")
            docV1 <- mkSampleDocument "doc-reopen-1" "初版タイトル"
            v2Title <- expectRight (mkDocumentTitle "PC編集後タイトル")
            let docV2 :: Document
                docV2 = Document
                    { id        = docV1.id
                    , title     = v2Title
                    , body      = DocumentBody "# 更新後\nPCから保存した最新本文"
                    , format    = docV1.format
                    , folder    = docV1.folder
                    , tags      = docV1.tags
                    , revision  = nextRevisionNumber docV1.revision
                    , createdAt = docV1.createdAt
                    , updatedAt = sampleLaterUtcTime
                    , deletedAt = docV1.deletedAt
                    }
            serverDocRef <- newIORef docV1
            (env, reqRef, cmdRef) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodGet, "/api/documents/doc-reopen-1") -> do
                    cur <- readIORef serverDocRef
                    pure (Right (mkHttpResponse 200 (encodeStrict cur)))
                (MethodGet, "/api/health") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict healthOk)))
                (MethodGet, "/api/documents") -> do
                    cur <- readIORef serverDocRef
                    pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [toDocumentSummary cur] 1))))
                (MethodGet, "/api/tags") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict (TagListResponse []))))
                (MethodGet, "/api/folders") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict (FolderListResponse []))))
                _ ->
                    pure (Right (mkHttpResponse 404 (encodeStrict (ApiError ErrNotFound "not found" Nothing))))

            -- 1. Open v1 on smartphone, return to list, then update to v2 on PC
            let s0 :: ClientState
                s0 = (mkAuthenticatedStateFor session)
                    { documentSummaries = [toDocumentSummary docV1]
                    , totalDocuments    = 1
                    }
            (sOpenedV1, _) <- runActionQueue env [RequestOpenDocument docV1.id] s0
            (sList, _) <- runActionQueue env [ReturnToList] sOpenedV1
            sList.mobilePane `shouldBe` PaneList
            fmap (.id) sList.selectedDocument `shouldBe` Just docV1.id

            writeIORef serverDocRef docV2
            writeIORef reqRef []
            writeIORef cmdRef []

            -- 2. Reopening the same document opens editor immediately and refreshes to v2
            (sStep1, stepActs) <- runUpdateStep env (RequestOpenDocument docV1.id) sList
            sStep1.mobilePane `shouldBe` PaneEditor
            (sReopened, _) <- runActionQueue env stepActs sStep1
            fmap (.body) sReopened.selectedDocument `shouldBe` Just docV2.body
            fmap (.title) sReopened.selectedDocument `shouldBe` Just v2Title
            sReopened.draft.body `shouldBe` docV2.body
            sReopened.draft.titleInput `shouldBe` toText v2Title
            map (.title) sReopened.documentSummaries `shouldBe` [v2Title]
            reqs <- readIORef reqRef
            any (\ r -> r.method == MethodGet && r.url == "/api/documents/doc-reopen-1") reqs `shouldBe` True
            cmds <- readIORef cmdRef
            let isV2ResetSync :: EditorCommand -> Bool
                isV2ResetSync (CmdSyncDocument p) = p.body == toText docV2.body && p.resetHistory
                isV2ResetSync _                   = False
            any isV2ResetSync cmds `shouldBe` True

            -- 3. RefreshAll also refreshes the clean selected document, and BrowserPopState from PaneList does the same
            let docV3 :: Document
                docV3 = withDocRevision (nextRevisionNumber docV2.revision) (withDocBody (DocumentBody "RefreshAll最新本文") docV2)
            writeIORef serverDocRef docV3
            writeIORef reqRef []
            (sAfterRefresh, _) <- runActionQueue env [RefreshAll] sReopened
            fmap (.body) sAfterRefresh.selectedDocument `shouldBe` Just docV3.body
            sAfterRefresh.draft.body `shouldBe` docV3.body

            let docV4 :: Document
                docV4 = withDocRevision (nextRevisionNumber docV3.revision) (withDocBody (DocumentBody "PopState最新本文") docV3)
            (sBackToList, _) <- runActionQueue env [ReturnToList] sAfterRefresh
            writeIORef serverDocRef docV4
            (sAfterPop, _) <- runActionQueue env [BrowserPopState "/documents/doc-reopen-1"] sBackToList
            sAfterPop.mobilePane `shouldBe` PaneEditor
            fmap (.body) sAfterPop.selectedDocument `shouldBe` Just docV4.body

        it "opens locally held document immediately without network calls when offline, offline-cached, or pending sync, and never overwrites dirty edits" $ do
            session <- mkSampleAuthSession "user-reopen-off" "reopenoff" (Just "オフライン再オープン")
            docV1 <- mkSampleDocument "doc-reopen-off-1" "ローカル版"
            let docV2 :: Document
                docV2 = withDocRevision (nextRevisionNumber docV1.revision) (withDocBody (DocumentBody "サーバ側更新") docV1)
            (env, reqRef, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodGet, "/api/documents/doc-reopen-off-1") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict docV2)))
                _ ->
                    pure (Left "network unreachable")

            -- 1. Offline reopen opens immediately with zero HTTP requests
            let sOfflineList :: ClientState
                sOfflineList = (mkAuthenticatedStateFor session)
                    { networkStatus    = NetworkOffline
                    , mobilePane       = PaneList
                    , selectedDocument = Just docV1
                    , draft            = draftFromDocument docV1
                    }
            writeIORef reqRef []
            (sOfflineOpened, actsOff) <- runUpdateStep env (RequestOpenDocument docV1.id) sOfflineList
            sOfflineOpened.mobilePane `shouldBe` PaneEditor
            fmap (.body) sOfflineOpened.selectedDocument `shouldBe` Just docV1.body
            actsOff `shouldBe` []
            readIORef reqRef `shouldReturn` []

            -- 2. AuthOfflineCached reopen also opens immediately with zero HTTP requests
            let sAuthCachedList :: ClientState
                sAuthCachedList = sOfflineList
                    { authState     = AuthOfflineCached session.user
                    , networkStatus = NetworkOnline
                    }
            writeIORef reqRef []
            (sCachedOpened, actsCached) <- runUpdateStep env (RequestOpenDocument docV1.id) sAuthCachedList
            sCachedOpened.mobilePane `shouldBe` PaneEditor
            fmap (.body) sCachedOpened.selectedDocument `shouldBe` Just docV1.body
            actsCached `shouldBe` []
            readIORef reqRef `shouldReturn` []

            -- 3. Document with pending local save is never overwritten by server refresh
            let pendingItem :: PendingSyncSave
                pendingItem = PendingSyncSave
                    { docId         = docV1.id
                    , ownerId       = session.user.id
                    , title         = docV1.title
                    , body          = DocumentBody "未同期ローカル本文"
                    , format        = docV1.format
                    , folder        = docV1.folder
                    , tags          = docV1.tags
                    , baseRevision  = docV1.revision
                    , baseUpdatedAt = Just docV1.updatedAt
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleLaterUtcTime
                    }
                sWithPending :: ClientState
                sWithPending = (mkAuthenticatedStateFor session)
                    { mobilePane       = PaneList
                    , selectedDocument = Just (withDocBody (DocumentBody "未同期ローカル本文") docV1)
                    , draft            = draftFromDocument (withDocBody (DocumentBody "未同期ローカル本文") docV1)
                    , pendingSaves     = Map.singleton docV1.id pendingItem
                    }
            writeIORef reqRef []
            (sPendingOpened, actsPending) <- runUpdateStep env (RequestOpenDocument docV1.id) sWithPending
            sPendingOpened.mobilePane `shouldBe` PaneEditor
            sPendingOpened.draft.body `shouldBe` DocumentBody "未同期ローカル本文"
            actsPending `shouldBe` []
            readIORef reqRef `shouldReturn` []

            -- 4. If user starts editing while refresh GET is in flight, arriving response must not overwrite dirty draft
            let sOnlineList :: ClientState
                sOnlineList = (mkAuthenticatedStateFor session)
                    { mobilePane       = PaneList
                    , selectedDocument = Just docV1
                    , draft            = draftFromDocument docV1
                    }
            (sInFlight, refreshActs) <- runUpdateStep env (RequestOpenDocument docV1.id) sOnlineList
            (sEditedMidFlight, _) <- runActionQueue env [UpdateDraftTitle "入力中タイトル"] sInFlight
            (sAfterLateRefresh, _) <- runActionQueue env refreshActs sEditedMidFlight
            sAfterLateRefresh.draft.titleInput `shouldBe` "入力中タイトル"
            sAfterLateRefresh.draft.body `shouldBe` docV1.body

            -- 5. Transient network error on refresh preserves locally held document without error interruption
            (envNetErr, _, _) <- mkMockClientEnv (\ _ -> pure (Left "transient network failure"))
            (sAfterNetErr, _) <- runActionQueue envNetErr [RequestOpenDocument docV1.id] sOnlineList
            sAfterNetErr.mobilePane `shouldBe` PaneEditor
            fmap (.body) sAfterNetErr.selectedDocument `shouldBe` Just docV1.body
            sAfterNetErr.lastError `shouldBe` Nothing

            -- 6. Server 404 on clean refresh clears deleted document and returns to list
            (envNotFound, _, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodGet, "/api/documents/doc-reopen-off-1") ->
                    pure (Right (mkHttpResponse 404 (encodeStrict (ApiError ErrNotFound "Document not found" Nothing))))
                (MethodGet, "/api/documents") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [] 0))))
                _ ->
                    pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [] 0))))
            (sAfter404, _) <- runActionQueue envNotFound [RequestOpenDocument docV1.id] sOnlineList
            sAfter404.selectedDocument `shouldBe` Nothing
            sAfter404.mobilePane `shouldBe` PaneList
            sAfter404.lastError `shouldSatisfy` isJust

        it "handles AuthSessionRevalidated refresh, stale refreshSeq races (save/doc-switch), metadata-only preservation, trash removal, and draft reconciliation" $ do
            session <- mkSampleAuthSession "user-reopen-edge" "reopenedge" (Just "境界検証")
            docA <- mkSampleDocument "doc-reopen-edge-a" "文書A"
            docB <- mkSampleDocument "doc-reopen-edge-b" "文書B"
            metaTitle <- expectRight (mkDocumentTitle "メタのみ更新タイトル")
            let docAV2 :: Document
                docAV2 = Document
                    { id        = docA.id
                    , title     = docA.title
                    , body      = DocumentBody "最新版A本文"
                    , format    = docA.format
                    , folder    = docA.folder
                    , tags      = docA.tags
                    , revision  = nextRevisionNumber docA.revision
                    , createdAt = docA.createdAt
                    , updatedAt = sampleLaterUtcTime
                    , deletedAt = Nothing
                    }

                docAMetaOnly :: Document
                docAMetaOnly = Document
                    { id        = docA.id
                    , title     = metaTitle
                    , body      = docA.body
                    , format    = docA.format
                    , folder    = docA.folder
                    , tags      = docA.tags
                    , revision  = docA.revision
                    , createdAt = docA.createdAt
                    , updatedAt = sampleLaterUtcTime
                    , deletedAt = Nothing
                    }

                docATrashed :: Document
                docATrashed = withDocDeletedAt (Just sampleLaterUtcTime) docA
            serverDocARef <- newIORef docAV2
            (env, _, cmdRef) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodGet, "/api/documents/doc-reopen-edge-a") -> do
                    cur <- readIORef serverDocARef
                    pure (Right (mkHttpResponse 200 (encodeStrict cur)))
                (MethodGet, "/api/documents/doc-reopen-edge-b") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict docB)))
                (MethodPut, "/api/documents/doc-reopen-edge-a") -> do
                    cur <- readIORef serverDocARef
                    pure (Right (mkHttpResponse 200 (encodeStrict cur)))
                (MethodGet, "/api/documents") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [toDocumentSummary docA, toDocumentSummary docB] 2))))
                (MethodGet, "/api/tags") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict (TagListResponse []))))
                (MethodGet, "/api/folders") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict (FolderListResponse []))))
                _ ->
                    pure (Right (mkHttpResponse 404 (encodeStrict (ApiError ErrNotFound "not found" Nothing))))

            -- 1. AuthOfflineCached -> AuthSessionRevalidated with empty pendingSaves refreshes clean selected document
            let sOfflineCached :: ClientState
                sOfflineCached = setAutoDismissNotice jaMessages.noticeOpenedFromCache (mkAuthenticatedStateFor session)
                    { authState        = AuthOfflineCached session.user
                    , networkStatus    = NetworkOffline
                    , selectedDocument = Just docA
                    , draft            = draftFromDocument docA
                    , mobilePane       = PaneEditor
                    }
            writeIORef serverDocARef docAV2
            (sRevalidated, _) <- runActionQueue env [AuthSessionRevalidated 1 False (Right session)] sOfflineCached
            fmap (.body) sRevalidated.selectedDocument `shouldBe` Just docAV2.body
            sRevalidated.draft.body `shouldBe` docAV2.body

            -- 2. Stale SelectedDocumentRefreshed arriving after a newer save does NOT roll back to v1
            let sCleanA :: ClientState
                sCleanA = (mkAuthenticatedStateFor session)
                    { selectedDocument = Just docA
                    , draft            = draftFromDocument docA
                    , mobilePane       = PaneEditor
                    }
            writeIORef serverDocARef docA
            (sAfterFirstReq, staleRefreshActs) <- runUpdateStep env (RequestOpenDocument docA.id) sCleanA
            writeIORef serverDocARef docAV2
            (sSavedV2, _) <- runActionQueue env [UpdateDraftTitle "保存テスト", SaveCurrentDocument] sAfterFirstReq
            fmap (.body) sSavedV2.selectedDocument `shouldBe` Just docAV2.body
            (sAfterStaleSave, _) <- runActionQueue env staleRefreshActs sSavedV2
            fmap (.body) sAfterStaleSave.selectedDocument `shouldBe` Just docAV2.body
            sAfterStaleSave.draft.body `shouldBe` docAV2.body

            -- 3. Stale SelectedDocumentRefreshed arriving after switching A -> B -> A(v2) does NOT roll back
            writeIORef serverDocARef docA
            (sBeforeSwitch, staleSwitchActs) <- runUpdateStep env (RequestOpenDocument docA.id) sCleanA
            writeIORef serverDocARef docAV2
            (sSwitchedBack, _) <- runActionQueue env [RequestOpenDocument docB.id, RequestOpenDocument docA.id] sBeforeSwitch
            fmap (.body) sSwitchedBack.selectedDocument `shouldBe` Just docAV2.body
            (sAfterStaleSwitch, _) <- runActionQueue env staleSwitchActs sSwitchedBack
            fmap (.body) sAfterStaleSwitch.selectedDocument `shouldBe` Just docAV2.body

            -- 4. Duplicate refresh ignores earlier refreshSeq
            writeIORef serverDocARef docA
            (sDup1, dupActs1) <- runUpdateStep env (RequestOpenDocument docA.id) sCleanA
            writeIORef serverDocARef docAV2
            (sDup2, dupActs2) <- runUpdateStep env (RequestOpenDocument docA.id) sDup1
            (sAfterDup2, _) <- runActionQueue env dupActs2 sDup2
            (sAfterDup1, _) <- runActionQueue env dupActs1 sAfterDup2
            fmap (.body) sAfterDup1.selectedDocument `shouldBe` Just docAV2.body

            -- 5. Metadata-only refresh preserves canUndo, canRedo, cursor/editorStats, and skips CmdSyncDocument
            let customStats :: EditorStats
                customStats = EditorStats
                    { lineCount          = 2
                    , charCount          = 6
                    , cursorLine         = 2
                    , cursorCol          = 3
                    , selectionStart     = 5
                    , selectionEnd       = 6
                    , codePointCount     = 6
                    , selectedCodePoints = 1
                    }
                sWithCursor :: ClientState
                sWithCursor = sCleanA
                    { canUndo     = True
                    , canRedo     = True
                    , editorStats = customStats
                    }
            writeIORef serverDocARef docAMetaOnly
            writeIORef cmdRef []
            (sMetaRefreshed, _) <- runActionQueue env [RequestOpenDocument docA.id] sWithCursor
            fmap (.title) sMetaRefreshed.selectedDocument `shouldBe` Just metaTitle
            sMetaRefreshed.draft.titleInput `shouldBe` toText metaTitle
            sMetaRefreshed.canUndo `shouldBe` True
            sMetaRefreshed.canRedo `shouldBe` True
            sMetaRefreshed.editorStats `shouldBe` customStats
            readIORef cmdRef `shouldReturn` []

            -- 6. Remote soft-delete removes doc from active list, decrements totalDocuments and serverListOffset, and syncs readOnly editor
            let sActiveList :: ClientState
                sActiveList = sCleanA
                    { documentSummaries = [toDocumentSummary docA, toDocumentSummary docB]
                    , totalDocuments    = 2
                    , serverListOffset  = 2
                    }
            writeIORef serverDocARef docATrashed
            writeIORef cmdRef []
            (sTrashedRefreshed, _) <- runActionQueue env [RequestOpenDocument docA.id] sActiveList
            map (.id) sTrashedRefreshed.documentSummaries `shouldBe` [docB.id]
            sTrashedRefreshed.totalDocuments `shouldBe` 1
            sTrashedRefreshed.serverListOffset `shouldBe` 1
            fmap (.deletedAt) sTrashedRefreshed.selectedDocument `shouldBe` Just (Just sampleLaterUtcTime)
            cmdsTrash <- readIORef cmdRef
            let isReadOnlySync :: EditorCommand -> Bool
                isReadOnlySync (CmdSyncDocument p) = p.readOnly && not p.resetHistory
                isReadOnlySync _                   = False
            any isReadOnlySync cmdsTrash `shouldBe` True

            -- 7. Unapplied draft on trashed doc: remote restore triggers RestoreLocalDraft, while remote 404 rescues into orphanedDrafts
            let storedDraftA :: StoredDraft
                storedDraftA = StoredDraft
                    { docId         = docA.id
                    , ownerId       = Just session.user.id
                    , titleInput    = toText docA.title
                    , body          = DocumentBody "退避ドラフト本文"
                    , format        = docA.format
                    , folderInput   = ""
                    , tagsInput     = ""
                    , baseUpdatedAt = docA.updatedAt
                    , savedAt       = sampleLaterUtcTime
                    }
                sTrashedWithDraft :: ClientState
                sTrashedWithDraft = sTrashedRefreshed
                    { storedDrafts     = Map.singleton docA.id storedDraftA
                    , staleDraftPrompt = Just storedDraftA
                    }
            writeIORef serverDocARef docA
            (sRestoredDraft, _) <- runActionQueue env [RequestOpenDocument docA.id] sTrashedWithDraft
            sRestoredDraft.draft.body `shouldBe` DocumentBody "退避ドラフト本文"
            sRestoredDraft.restoredDraftDocId `shouldBe` Just docA.id
            sRestoredDraft.staleDraftPrompt `shouldBe` Nothing

            (env404WithDraft, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 404 (encodeStrict (ApiError ErrNotFound "Document not found" Nothing)))))
            (sOrphaned404, _) <- runActionQueue env404WithDraft [RequestOpenDocument docA.id] sTrashedWithDraft
            sOrphaned404.selectedDocument `shouldBe` Nothing
            Map.member docA.id sOrphaned404.orphanedDrafts `shouldBe` True
            Map.member docA.id sOrphaned404.storedDrafts `shouldBe` True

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
                aliceOld = DocumentCursorPosition uidAlice localId 10 100 sampleUtcTime
                aliceNew :: DocumentCursorPosition
                aliceNew = DocumentCursorPosition uidAlice localId 45 250 sampleLaterUtcTime
                bobSameId :: DocumentCursorPosition
                bobSameId = DocumentCursorPosition uidBob localId 99 500 sampleLaterUtcTime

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
                    { docId               = "doc-restore"
                    , version             = 5
                    , body                = "line1\nline2"
                    , format              = FormatMarkdown
                    , readOnly            = False
                    , placeholder         = ""
                    , resetHistory        = False
                    , selection           = Nothing
                    , initialCursorOffset = Just 7
                    , initialScrollTop    = Just 180
                    , autoFocus           = True
                    }
                encoded :: Text
                encoded = encodeEditorCommandJson syncCmd
            Txt.isInfixOf "\"initialCursorOffset\":7" encoded `shouldBe` True
            Txt.isInfixOf "\"initialScrollTop\":180" encoded `shouldBe` True
            Txt.isInfixOf "\"autoFocus\":true" encoded `shouldBe` True

            decodeEditorEventJson "{\"type\":\"cursorPositionChanged\",\"docId\":\"doc-restore\",\"cursorOffset\":42,\"scrollTop\":310}"
                `shouldBe` Right (EvtCursorPositionChanged "doc-restore" 42 310 False)
            decodeEditorEventJson "{\"type\":\"cursorPositionChanged\",\"docId\":\"doc-restore\",\"cursorOffset\":42,\"scrollTop\":310,\"immediate\":true}"
                `shouldBe` Right (EvtCursorPositionChanged "doc-restore" 42 310 True)

        it "evaluates shouldAutoFocusEditorOnOpen and buildEditorSyncPayloadForOpen across PC, mobile, read-only, preview, and modal states" $ do
            sessionAlice <- mkSampleAuthSession "user-alice-focus" "alice_focus" Nothing
            let userAlice = sessionAlice.user
            uidBob <- expectRight (mkUserId "user-bob-focus")
            doc    <- mkSampleDocument "doc-focus-1" "Focus Doc"
            let shortBodyDoc :: Document
                shortBodyDoc = withDocBody (DocumentBody "a\x1F600\&b") doc
                posSaved :: DocumentCursorPosition
                posSaved = DocumentCursorPosition userAlice.id shortBodyDoc.id 2 240 sampleUtcTime
                posOtherOwner :: DocumentCursorPosition
                posOtherOwner = DocumentCursorPosition uidBob shortBodyDoc.id 3 999 sampleUtcTime
                baseState :: ClientState
                baseState = (initialClientState bundledExtensions)
                    { authState        = AuthAuthenticated sessionAlice
                    , selectedDocument = Just shortBodyDoc
                    , draft            = draftFromDocument shortBodyDoc
                    , cursorPositions  = Map.singleton shortBodyDoc.id posSaved
                    }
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
            lookupClampedCursorPosition shortBodyDoc.id "a\x1F600\&b" (baseState { cursorPositions = Map.singleton shortBodyDoc.id posOtherOwner })
                `shouldBe` Nothing

            -- Mobile narrow / coarse pointer / read-only / preview / panels / modals suppress autoFocus
            shouldAutoFocusEditorOnOpen (baseState { isNarrowViewport = True }) `shouldBe` False
            shouldAutoFocusEditorOnOpen (baseState { hasCoarsePointer = True }) `shouldBe` False
            shouldAutoFocusEditorOnOpen (baseState { selectedDocument = Just (withDocDeletedAt (Just sampleUtcTime) shortBodyDoc) }) `shouldBe` False
            shouldAutoFocusEditorOnOpen (baseState { editorViewMode = ModePreview }) `shouldBe` False
            shouldAutoFocusEditorOnOpen (baseState { extensionsPanelOpen = True }) `shouldBe` False
            shouldAutoFocusEditorOnOpen (baseState { revisionHistory = baseState.revisionHistory { isHistoryOpen = True } }) `shouldBe` False
            shouldAutoFocusEditorOnOpen (baseState { searchPanel = baseState.searchPanel { isOpen = True } }) `shouldBe` False
            shouldAutoFocusEditorOnOpen (baseState { commandPaletteOpen = True }) `shouldBe` False
            shouldAutoFocusEditorOnOpen (baseState { exportModalOpen = True }) `shouldBe` False
            shouldAutoFocusEditorOnOpen (baseState { accountSettings = baseState.accountSettings { accountModalOpen = True } }) `shouldBe` False

        it "waits for CursorPositionsLoaded before opening initial deep-link document and restores saved cursor/scroll" $ do
            sessionAlice <- mkSampleAuthSession "user-alice-boot" "alice_boot" Nothing
            let userAlice = sessionAlice.user
            docDeep   <- mkSampleDocument "doc-deep-cursor" "Deep Doc"
            let longDoc :: Document
                longDoc = withDocBody (DocumentBody "0123456789\nabcdefghij\nklmnopqrst") docDeep
                savedPos :: DocumentCursorPosition
                savedPos = DocumentCursorPosition userAlice.id longDoc.id 15 320 sampleUtcTime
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
                bootState = (initialClientState bundledExtensions)
                    { authState              = AuthAuthenticated sessionAlice
                    , authSessionSeq         = 2
                    , initialRoutePending    = False
                    , pendingDeepLinkDocId   = Just longDoc.id
                    , offlineStoreLoading    = True
                    , draftsLoading          = True
                    , cursorPositionsLoading = True
                    , cachedDocuments        = Map.singleton longDoc.id cachedRec
                    }
            -- OfflineSummariesLoaded + DraftsLoaded arrive first -> still waiting on CursorPositionsLoaded
            (sWaiting, _) <- runActionQueue env
                [ OfflineSummariesLoaded 2 (Right [toCachedDocumentSummary cachedRec]) (Right []) (Right [])
                , DraftsLoaded 2 (Right [])
                ]
                bootState
            sWaiting.selectedDocument `shouldBe` Nothing
            sWaiting.cursorPositionsLoading `shouldBe` True

            -- Now CursorPositionsLoaded arrives -> deep-link doc opens with restored cursor & scroll (autoFocus = True on PC)
            (sOpened, _) <- runActionQueue env [CursorPositionsLoaded 2 userAlice.id (Right [savedPos])] sWaiting
            fmap (.id) sOpened.selectedDocument `shouldBe` Just longDoc.id
            sOpened.cursorPositionsLoading `shouldBe` False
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
            (sInit, _) <- runActionQueue env [Initialize] (initialClientState bundledExtensions)
            sInit.hasCoarsePointer `shouldBe` True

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
                startState = (initialClientState bundledExtensions)
                    { authState        = AuthAuthenticated sessionAlice
                    , authSessionSeq   = 1
                    , selectedDocument = Just docB
                    , draft            = draftFromDocument docB
                    }
            -- Debounced cursor move persists via putCursorPosition and registers activeCursorContext
            (sMoved, _) <- runActionQueue env
                [ EditorEventReceived (EvtCursorPositionChanged (toText docB.id) 5 120 False) ]
                startState
            fmap (\ p -> (p.cursorOffset, p.scrollTop)) (Map.lookup docB.id sMoved.cursorPositions)
                `shouldBe` Just (5, 120)
            puts <- readIORef putsRef
            map (\ p -> (p.docId, p.cursorOffset, p.scrollTop)) puts `shouldBe` [(docB.id, 5, 120)]
            ctxs <- readIORef ctxRef
            ctxs `shouldSatisfy` elem (Just (userAlice.id, docB.id))

            -- Immediate cursor move persists via flushCursorPosition
            (sFlushed, _) <- runActionQueue env
                [ EditorEventReceived (EvtCursorPositionChanged (toText docB.id) 6 140 True) ]
                sMoved
            flushes <- readIORef flushesRef
            map (\ p -> (p.docId, p.cursorOffset, p.scrollTop)) flushes `shouldBe` [(docB.id, 6, 140)]

            -- Multi-tab local-* promotion migrates cursorPositions and calls renameCursorPosition
            (sPromoted, _) <- runActionQueue env
                [ TabEventReceived (TabDocSaved userAlice.id (Just docB.id) serverDoc.id initialRevisionNumber) ]
                sFlushed
            Map.lookup docB.id sPromoted.cursorPositions `shouldBe` Nothing
            fmap (\ p -> (p.docId, p.cursorOffset, p.scrollTop)) (Map.lookup serverDoc.id sPromoted.cursorPositions)
                `shouldBe` Just (serverDoc.id, 6, 140)
            renames <- readIORef renamesRef
            renames `shouldBe` [(userAlice.id, docB.id, serverDoc.id)]

            -- Soft delete in another tab preserves cursor position
            (sSoftDeleted, _) <- runActionQueue env
                [ TabEventReceived (TabDocDeleted userAlice.id serverDoc.id (TabSoftDelete (Just sampleUtcTime))) ]
                sPromoted
            Map.member serverDoc.id sSoftDeleted.cursorPositions `shouldBe` True
            deletesAfterSoft <- readIORef deletesRef
            deletesAfterSoft `shouldBe` []

            -- Permanent delete in another tab removes cursor position and calls deleteCursorPosition
            (sPermDeleted, _) <- runActionQueue env
                [ TabEventReceived (TabDocDeleted userAlice.id serverDoc.id TabPermanentDelete) ]
                sSoftDeleted
            Map.member serverDoc.id sPermDeleted.cursorPositions `shouldBe` False
            deletesAfterPerm <- readIORef deletesRef
            deletesAfterPerm `shouldBe` [(userAlice.id, serverDoc.id)]

            -- Regression (Critical #1): stray EvtCursorPositionChanged arriving while selectedDocument == Nothing
            -- (e.g. from unmount after permanent delete or account switch) must not resurrect deleted records
            let clearedState :: ClientState
                clearedState = sPermDeleted { selectedDocument = Nothing }
            (sAfterStray, _) <- runActionQueue env
                [ EditorEventReceived (EvtCursorPositionChanged (toText serverDoc.id) 6 140 True) ]
                clearedState
            Map.member serverDoc.id sAfterStray.cursorPositions `shouldBe` False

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
                savedPosA = DocumentCursorPosition userAlice.id docA.id 16 210 sampleUtcTime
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
                bootSplit = (initialClientState bundledExtensions)
                    { authState              = AuthAuthenticated sessionAlice
                    , authSessionSeq         = 1
                    , editorViewMode         = ModeSplit
                    , networkStatus          = NetworkOffline
                    , initialRoutePending    = False
                    , pendingDeepLinkDocId   = Just docA.id
                    , offlineStoreLoading    = False
                    , draftsLoading          = False
                    , cursorPositionsLoading = True
                    , cachedDocuments        = Map.singleton docA.id cachedA
                    }
            (sSplitOpened, _) <- runActionQueue env [CursorPositionsLoaded 1 userAlice.id (Right [savedPosA])] bootSplit
            fmap (.id) sSplitOpened.selectedDocument `shouldBe` Just docA.id
            sSplitOpened.hasCachedPreview `shouldBe` True
            null sSplitOpened.cachedPreviewBlocks `shouldBe` False

            -- 2. Move cursor in Doc A -> switch to Doc B -> switch back to Doc A restores Doc A's cursor/scroll
            let sOnlineA = sSplitOpened { networkStatus = NetworkOnline, editorViewMode = ModeEdit }
            (sMovedA, _) <- runActionQueue env
                [ EditorEventReceived (EvtCursorPositionChanged (toText docA.id) 18 260 False) ]
                sOnlineA
            (sOpenedB, _) <- runActionQueue env [RequestOpenDocument docB.id] sMovedA
            fmap (.id) sOpenedB.selectedDocument `shouldBe` Just docB.id
            writeIORef cmdRef []
            (sReopenedA, _) <- runActionQueue env [RequestOpenDocument docA.id] sOpenedB
            fmap (.id) sReopenedA.selectedDocument `shouldBe` Just docA.id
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
            let nextRefSeq = sReopenedA.selectedRefreshSeq
            (sRefreshed, _) <- runActionQueue env
                [ SelectedDocumentRefreshed 1 nextRefSeq docA.id (Right docAV2) ]
                sReopenedA
            cmdsRefresh <- readIORef cmdRef
            null [ p | CmdSyncDocument p <- cmdsRefresh, p.autoFocus ] `shouldBe` True
            sRefreshed.draft.body `shouldBe` docAV2.body

            -- 4. Direct permanent delete and bulk empty trash remove cursorPositions and call deleteCursorPosition
            let posLocal = DocumentCursorPosition userAlice.id rawLocal.id 4 50 sampleUtcTime
                posDocB  = DocumentCursorPosition userAlice.id docB.id 7 90 sampleUtcTime
                sWithMany = sRefreshed
                    { cursorPositions = Map.fromList
                        [ (docA.id, savedPosA)
                        , (docB.id, posDocB)
                        , (rawLocal.id, posLocal)
                        ]
                    , isBulkTrashMutating = True
                    , bulkTrashSeq        = 3
                    }
            (sAfterPurgeA, _) <- runActionQueue env [DocumentPermanentlyDeleted 1 docA.id (Right ())] sWithMany
            Map.member docA.id sAfterPurgeA.cursorPositions `shouldBe` False
            (sAfterBulkB, _) <- runActionQueue env
                [ BulkTrashStepCompleted 1 3 True 1 [] [] 0 (Right docB.id) ]
                sAfterPurgeA
            Map.member docB.id sAfterBulkB.cursorPositions `shouldBe` False
            dels <- readIORef deletesRef
            dels `shouldSatisfy` elem (userAlice.id, docA.id)
            dels `shouldSatisfy` elem (userAlice.id, docB.id)

            -- 5. Direct explicit save of local-* document migrates cursor position to server ID
            let sSavingLocal = sAfterBulkB
                    { selectedDocument = Just rawLocal
                    , draft            = draftFromDocument rawLocal
                    , savingDocument   = Just (rawLocal.id, draftFromDocument rawLocal)
                    }
            (sSavedPromoted, _) <- runActionQueue env [DocumentSaved 1 rawLocal.id (Right rawPromoted)] sSavingLocal
            Map.lookup rawLocal.id sSavedPromoted.cursorPositions `shouldBe` Nothing
            fmap (.cursorOffset) (Map.lookup rawPromoted.id sSavedPromoted.cursorPositions) `shouldBe` Just 4
            rens <- readIORef renamesRef
            rens `shouldSatisfy` elem (userAlice.id, rawLocal.id, rawPromoted.id)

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
            all (\ e -> not (null e.keys) && not (any Txt.null e.keys)) stdEntries `shouldBe` True
            all (\ e -> not (null e.keys) && not (any Txt.null e.keys)) macEntries `shouldBe` True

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

            decodeEditorEventJson "{\"type\":\"togglePreview\"}" `shouldBe` Right EvtTogglePreview
            decodeEditorEventJson "{\"type\":\"openShortcutsHelp\"}" `shouldBe` Right EvtOpenShortcutsHelp

        it "detects macOS platform via OfflineStore on Initialize" $ do
            (baseEnv, _, _) <- mkMockClientEnv (\ _ -> pure (Left "offline"))
            let macEnv :: ClientEnv
                macEnv = baseEnv
                    { offlineStore = noopOfflineStore
                        { isMacPlatform = pure True
                        }
                    }
            (stAfterInit, emitted) <- runUpdateStep macEnv Initialize (initialClientState bundledExtensions)
            emitted `shouldSatisfy` elem (PlatformDetected PlatformMac)
            (stMac, _) <- runUpdateStep macEnv (PlatformDetected PlatformMac) stAfterInit
            stMac.shortcutPlatform `shouldBe` PlatformMac

    describe "M30 Phase 2: Shortcut transitions, helper-bar commands, help modal, and OS-aware tooltips" $ do
        it "cycles Edit/Split/Preview cleanly on EvtTogglePreview across wide/narrow viewports and guards plain-text/panels" $ do
            -- Pure transition table
            nextEditorViewModeForToggle False FormatMarkdown ModeEdit `shouldBe` ModeSplit
            nextEditorViewModeForToggle False FormatMarkdown ModeSplit `shouldBe` ModePreview
            nextEditorViewModeForToggle False FormatMarkdown ModePreview `shouldBe` ModeEdit
            nextEditorViewModeForToggle True FormatMarkdown ModeEdit `shouldBe` ModePreview
            nextEditorViewModeForToggle True FormatMarkdown ModePreview `shouldBe` ModeEdit
            nextEditorViewModeForToggle False FormatPlainText ModeEdit `shouldBe` ModeEdit

            (env, _, cmdRef) <- mkMockClientEnv (\ _ -> pure (Left "offline"))
            authSt <- mkAuthenticatedState
            docMd  <- mkSampleDocument "doc-m30-preview" "Preview Doc"
            let baseSt :: ClientState
                baseSt = authSt
                    { selectedDocument = Just docMd
                    , draft            = draftFromDocument docMd
                    , editorViewMode   = ModeEdit
                    , searchPanel      = mkTestSearchPanel "test" 1 1 Nothing
                    }
            -- Wide viewport: Edit -> Split -> Preview (clears search) -> Edit
            (s1, _) <- runUpdateStep env (EditorEventReceived EvtTogglePreview) baseSt
            s1.editorViewMode `shouldBe` ModeSplit
            s1.searchPanel.isOpen `shouldBe` True
            (s2, _) <- runUpdateStep env (EditorEventReceived EvtTogglePreview) s1
            s2.editorViewMode `shouldBe` ModePreview
            s2.searchPanel.isOpen `shouldBe` False
            cmdsAfterPreview <- readIORef cmdRef
            cmdsAfterPreview `shouldSatisfy` elem CmdClearSearch
            (s3, _) <- runUpdateStep env (EditorEventReceived EvtTogglePreview) s2
            s3.editorViewMode `shouldBe` ModeEdit
            -- Returning from ModePreview -> ModeEdit on desktop sends CmdFocus for keyboard continuity
            cmdsAfterReturn <- readIORef cmdRef
            cmdsAfterReturn `shouldSatisfy` elem CmdFocus

            -- Narrow viewport: Edit <-> Preview directly without CmdFocus (no unwanted soft keyboard)
            writeIORef cmdRef []
            (sn1, _) <- runUpdateStep env (EditorEventReceived EvtTogglePreview) (baseSt { isNarrowViewport = True, mobilePane = PaneEditor })
            sn1.editorViewMode `shouldBe` ModePreview
            (sn2, _) <- runUpdateStep env (EditorEventReceived EvtTogglePreview) sn1
            sn2.editorViewMode `shouldBe` ModeEdit
            narrowCmds <- readIORef cmdRef
            narrowCmds `shouldNotSatisfy` elem CmdFocus

            -- Narrow PaneList (hidden editor shell) guards EvtTogglePreview and EvtOpenCommandPalette
            (sListPrev, _) <- runUpdateStep env (EditorEventReceived EvtTogglePreview) (baseSt { isNarrowViewport = True, mobilePane = PaneList })
            sListPrev.editorViewMode `shouldBe` ModeEdit
            (sListPal, _) <- runUpdateStep env (EditorEventReceived EvtOpenCommandPalette) (baseSt { isNarrowViewport = True, mobilePane = PaneList })
            sListPal.commandPaletteOpen `shouldBe` False

            -- Trashed (read-only) Markdown document can still toggle preview (and does not CmdFocus on return)
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleUtcTime) docMd
            (sr1, _) <- runUpdateStep env (EditorEventReceived EvtTogglePreview) (baseSt { selectedDocument = Just trashedDoc })
            sr1.editorViewMode `shouldBe` ModeSplit

            -- Plain text, history panel, and extensions panel ignore EvtTogglePreview
            let plainSt :: ClientState
                plainSt = baseSt { draft = withDraftFormat FormatPlainText baseSt.draft }
            (sp1, _) <- runUpdateStep env (EditorEventReceived EvtTogglePreview) plainSt
            sp1.editorViewMode `shouldBe` ModeEdit
            (sh1, _) <- runUpdateStep env (EditorEventReceived EvtTogglePreview) (baseSt { revisionHistory = baseSt.revisionHistory { isHistoryOpen = True } })
            sh1.editorViewMode `shouldBe` ModeEdit
            (se1, _) <- runUpdateStep env (EditorEventReceived EvtTogglePreview) (baseSt { extensionsPanelOpen = True })
            se1.editorViewMode `shouldBe` ModeEdit

            -- Pending debounced editor body is flushed before EvtTogglePreview updates preview cache
            let pendingBody :: PendingEditorBody
                pendingBody = PendingEditorBody
                    { body        = "# Flushed Heading"
                    , stats       = computeTextStats "# Flushed Heading"
                    , docId       = Just (toText docMd.id)
                    , syncVersion = Just baseSt.editorSyncVersion
                    }
                flushEnv :: ClientEnv
                flushEnv = env { consumePendingBody = pure (Just pendingBody) }
            (sFlushed, _) <- runActionQueue flushEnv
                [ EditorEventReceived EvtTogglePreview ]
                (baseSt { hasPendingEditorBody = True, editorViewMode = ModeSplit })
            sFlushed.editorViewMode `shouldBe` ModePreview
            toText sFlushed.draft.body `shouldBe` "# Flushed Heading"
            sFlushed.cachedPreviewSource `shouldBe` "# Flushed Heading"

        it "dispatches smart Markdown helper commands only when editable Markdown is active" $ do
            (env, _, cmdRef) <- mkMockClientEnv (\ _ -> pure (Left "offline"))
            authSt <- mkAuthenticatedState
            docMd  <- mkSampleDocument "doc-m30-helper" "Helper Doc"
            let mdSt :: ClientState
                mdSt = authSt
                    { selectedDocument = Just docMd
                    , draft            = draftFromDocument docMd
                    , editorViewMode   = ModeEdit
                    }
            _ <- runActionQueue env
                [ ToggleInlineFormat InlineFmtBold
                , SetHeadingLevel Heading2
                , ToggleListFormat ListChecklist
                , ToggleBlockquote
                , InsertLinkSnippet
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
            _ <- runUpdateStep env (ToggleInlineFormat InlineFmtBold) (mdSt { draft = withDraftFormat FormatPlainText mdSt.draft })
            _ <- runUpdateStep env (SetHeadingLevel Heading1) (mdSt { editorViewMode = ModePreview })
            _ <- runUpdateStep env InsertLinkSnippet (mdSt { selectedDocument = Just (withDocDeletedAt (Just sampleUtcTime) docMd) })
            guardedCmds <- readIORef cmdRef
            guardedCmds `shouldBe` []

            -- M45: Ruby and bouten helpers work in PlainText while still guarded in read-only trashed docs
            writeIORef cmdRef []
            let plainEditSt :: ClientState
                plainEditSt = mdSt { draft = withDraftFormat FormatPlainText mdSt.draft, toolbarMenuOpen = True }
            (plainAfter, _) <- runActionQueue env
                [ ApplyRubySnippet "｜" "《" "》"
                , ToggleInlineFormat InlineFmtBouten
                ]
                plainEditSt
            plainAfter.toolbarMenuOpen `shouldBe` False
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
                [ ApplyRubySnippet "｜" "《" "》"
                , ToggleInlineFormat InlineFmtBouten
                ]
                (plainEditSt { selectedDocument = Just (withDocDeletedAt (Just sampleUtcTime) docMd) })
            readOnlyPlainCmds <- readIORef cmdRef
            readOnlyPlainCmds `shouldBe` []

        it "toggles shortcuts help modal when authenticated (even with no document selected) and coordinates with other modals" $ do
            (env, _, _) <- mkMockClientEnv (\ _ -> pure (Left "offline"))
            -- Unauthenticated ignores shortcut help toggle
            let unauthSt :: ClientState
                unauthSt = initialClientState bundledExtensions
            (su, _) <- runUpdateStep env (EditorEventReceived EvtOpenShortcutsHelp) unauthSt
            su.shortcutsModalOpen `shouldBe` False

            -- Authenticated with no document selected can open and close via Mod+/ and CloseShortcutsModal
            authSt <- mkAuthenticatedState
            (sOpen, _) <- runUpdateStep env (EditorEventReceived EvtOpenShortcutsHelp) authSt
            sOpen.shortcutsModalOpen `shouldBe` True
            (sClosed, _) <- runUpdateStep env (EditorEventReceived EvtOpenShortcutsHelp) sOpen
            sClosed.shortcutsModalOpen `shouldBe` False
            (sBtnOpen, _) <- runUpdateStep env ToggleShortcutsModal sClosed
            sBtnOpen.shortcutsModalOpen `shouldBe` True
            (sBtnClosed, _) <- runUpdateStep env CloseShortcutsModal sBtnOpen
            sBtnClosed.shortcutsModalOpen `shouldBe` False

            -- Opening shortcuts modal closes command palette & export modal and suppresses editor auto-focus
            docMd <- mkSampleDocument "doc-m30-modal" "Modal Doc"
            let docSt :: ClientState
                docSt = authSt
                    { selectedDocument   = Just docMd
                    , draft              = draftFromDocument docMd
                    , commandPaletteOpen = True
                    , exportModalOpen    = True
                    }
            (sExcl, _) <- runUpdateStep env ToggleShortcutsModal docSt
            sExcl.shortcutsModalOpen `shouldBe` True
            sExcl.commandPaletteOpen `shouldBe` False
            sExcl.exportModalOpen `shouldBe` False
            shouldAutoFocusEditorOnOpen sExcl `shouldBe` False

            -- Reverse exclusion: opening command palette, export modal, or navigating via BrowserPopState closes shortcuts modal
            (sPal, _) <- runUpdateStep env ToggleCommandPalette sExcl
            sPal.commandPaletteOpen `shouldBe` True
            sPal.shortcutsModalOpen `shouldBe` False
            (sEvtPal, _) <- runUpdateStep env (EditorEventReceived EvtOpenCommandPalette) sExcl
            sEvtPal.commandPaletteOpen `shouldBe` True
            sEvtPal.shortcutsModalOpen `shouldBe` False
            (sExp, _) <- runUpdateStep env OpenExportModal sExcl
            sExp.exportModalOpen `shouldBe` True
            sExp.shortcutsModalOpen `shouldBe` False
            (sPopClean, _) <- runUpdateStep env (BrowserPopState "/") sExcl
            sPopClean.shortcutsModalOpen `shouldBe` False
            let dirtyHelpSt :: ClientState
                dirtyHelpSt = sExcl { draftBodyDirty = True }
            (sPopDirty, _) <- runUpdateStep env (BrowserPopState "/") dirtyHelpSt
            sPopDirty.shortcutsModalOpen `shouldBe` False
            isJust sPopDirty.pendingNavigation `shouldBe` True

            -- Blocking modals (e.g. account settings / confirm empty trash) suppress opening shortcuts help
            let blockingSt :: ClientState
                blockingSt = docSt { confirmEmptyTrash = True }
            (sBlocked, _) <- runUpdateStep env (EditorEventReceived EvtOpenShortcutsHelp) blockingSt
            sBlocked.shortcutsModalOpen `shouldBe` False

            -- Logout / unauthenticated reset clears shortcutsModalOpen
            let sLoggedOut :: ClientState
                sLoggedOut = resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing sExcl
            sLoggedOut.shortcutsModalOpen `shouldBe` False

        it "renders OS-aware button titles without altering aria-label, OS-aware placeholder, and shortcuts help modal" $ do
            authSt <- mkAuthenticatedState
            docMd  <- mkSampleDocument "doc-m30-view" "View Doc"
            let stdSt :: ClientState
                stdSt = authSt
                    { selectedDocument   = Just docMd
                    , draft              = draftFromDocument docMd
                    , shortcutPlatform   = PlatformStandard
                    , shortcutsModalOpen = True
                    }
                macSt :: ClientState
                macSt = stdSt { shortcutPlatform = PlatformMac }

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
            Txt.isInfixOf "title=\"コマンド (Ctrl+Shift+P)\"" stdHtml `shouldBe` True
            Txt.isInfixOf "title=\"ショートカット (Ctrl+/)\"" stdHtml `shouldBe` True

            Txt.isInfixOf "title=\"保存 (⌘S)\"" macHtml `shouldBe` True
            Txt.isInfixOf "title=\"太字 (⌘B)\"" macHtml `shouldBe` True
            Txt.isInfixOf "title=\"リンク (⌘K)\"" macHtml `shouldBe` True
            Txt.isInfixOf "title=\"コマンド (⌘⇧P)\"" macHtml `shouldBe` True
            Txt.isInfixOf "title=\"ショートカット (⌘/)\"" macHtml `shouldBe` True

            -- Shortcuts help modal renders catalog, <kbd> elements, and data-modal-close
            Txt.isInfixOf "tt-shortcuts-modal" stdHtml `shouldBe` True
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
                        chords `shouldSatisfy` (not . null)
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
                prefs = UserExtensionPrefs
                    { enabledIds      = Set.singleton extFmt
                    , commandParams   = Map.singleton (extFmt, CommandId "insert-toc") (Map.singleton "max_depth" "3")
                    , customShortcuts = Map.fromList
                        [ (TargetBuiltin ScBold,   OverrideChord (KeyChord True False True (KeyLetter 'B')))
                        , (TargetBuiltin ScBouten, OverrideDisabled)
                        , (extTarget,              OverrideChord (KeyChord True False True (KeyLetter 'M')))
                        ]
                    , keyboardMacros  = defaultMacroStore
                    , writingGoals    = Map.empty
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
                stMac = authBase
                    { shortcutPlatform = PlatformMac
                    , selectedDocument = Just (withDocBody (DocumentBody "｜漢字《かんじ》") doc)
                    , draft            = draftFromDocument (withDocBody (DocumentBody "｜漢字《かんじ》") doc)
                    }
                loadedWithForbidden :: UserExtensionPrefs
                loadedWithForbidden = UserExtensionPrefs
                    { enabledIds      = Set.singleton (ExtensionId "ruby-tools")
                    , commandParams   = Map.empty
                    , customShortcuts = Map.fromList
                        -- Cmd+H is forbidden on macOS, unknown extension is dropped, Mod+Shift+R is valid
                        [ (TargetBuiltin ScBold, OverrideChord (KeyChord True False False (KeyLetter 'H')))
                        , (TargetExtension (ExtensionId "unknown") (CommandId "x"), OverrideChord (KeyChord True False True (KeyLetter 'J')))
                        , (TargetExtension (ExtensionId "ruby-tools") (CommandId "strip-ruby"), OverrideChord (KeyChord True False True (KeyLetter 'R')))
                        ]
                    , keyboardMacros  = defaultMacroStore
                    , writingGoals    = Map.empty
                    }
            -- Stale mutationSeq is ignored
            (sStale, _) <- runActionQueue baseEnv
                [ UserExtensionPrefsLoaded 1 (stMac.userPrefsMutationSeq + 99) uidAlice (Right (Just loadedWithForbidden)) ]
                stMac
            sStale.customShortcuts `shouldBe` Map.empty

            -- Matching mutationSeq applies sanitized shortcuts and emits CmdSyncShortcuts
            (sLoaded, _) <- runActionQueue baseEnv
                [ UserExtensionPrefsLoaded 1 stMac.userPrefsMutationSeq uidAlice (Right (Just loadedWithForbidden)) ]
                stMac
            sLoaded.customShortcuts `shouldBe` Map.singleton
                (TargetExtension (ExtensionId "ruby-tools") (CommandId "strip-ruby"))
                (OverrideChord (KeyChord True False True (KeyLetter 'R')))
            cmdsAfterLoad <- readIORef cmdRef
            let isSyncShortcutsCmd :: EditorCommand -> Bool
                isSyncShortcutsCmd CmdSyncShortcuts{} = True
                isSyncShortcutsCmd _                  = False
            any isSyncShortcutsCmd cmdsAfterLoad `shouldBe` True
            length (buildShortcutSyncPayload jaMessages sLoaded).bindings `shouldSatisfy` (> 0)

            -- EvtRunExtensionShortcut executes enabled extension command and respects pending body flush
            let pendingEnv :: ClientEnv
                pendingEnv = baseEnv
                    { consumePendingBody = pure (Just (PendingEditorBody "｜猫《ねこ》" emptyEditorStats (Just (toText doc.id)) (Just sLoaded.editorSyncVersion)))
                    }
                stPending :: ClientState
                stPending = sLoaded { hasPendingEditorBody = True }
            (sAfterExt, _) <- runActionQueue pendingEnv
                [ EditorEventReceived (EvtRunExtensionShortcut (ExtensionId "ruby-tools") (CommandId "strip-ruby")) ]
                stPending
            sAfterExt.draft.body `shouldBe` DocumentBody "猫"

            -- Disabled extension shortcut is safely ignored without error
            let stExtDisabled :: ClientState
                stExtDisabled = sLoaded { enabledExtensions = Set.empty }
            (sDisabledRun, _) <- runActionQueue baseEnv
                [ EditorEventReceived (EvtRunExtensionShortcut (ExtensionId "ruby-tools") (CommandId "strip-ruby")) ]
                stExtDisabled
            sDisabledRun.draft.body `shouldBe` DocumentBody "｜漢字《かんじ》"
            sDisabledRun.lastError `shouldBe` Nothing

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
                docPlain = Document
                    { id        = docMd.id
                    , title     = docMd.title
                    , body      = DocumentBody "# heading"
                    , format    = FormatPlainText
                    , folder    = Nothing
                    , tags      = emptyTagSet
                    , revision  = initialRevisionNumber
                    , createdAt = sampleUtcTime
                    , updatedAt = sampleUtcTime
                    , deletedAt = Nothing
                    }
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
                stStart = authBase
                    { customShortcuts    = customInit
                    , shortcutsModalOpen = True
                    }

            -- ToggleExtensionEnabled and UpdateExtensionParam preserve customShortcuts, bump mutationSeq, and broadcast TabUserPrefsUpdated
            (stAfterToggle, _) <- runActionQueue env [ToggleExtensionEnabled (ExtensionId "text-transform")] stStart
            stAfterToggle.customShortcuts `shouldBe` customInit
            stAfterToggle.userPrefsMutationSeq `shouldBe` (stStart.userPrefsMutationSeq + 1)
            (stAfterParam, _) <- runActionQueue env [UpdateExtensionParam extFmt (CommandId "insert-toc") "max_depth" "2"] stAfterToggle
            stAfterParam.customShortcuts `shouldBe` customInit
            stAfterParam.userPrefsMutationSeq `shouldBe` (stStart.userPrefsMutationSeq + 2)
            savedAll <- readIORef savedPrefsRef
            length savedAll `shouldBe` 2
            all (\ (u, p) -> u == uidAlice && p.customShortcuts == customInit) savedAll `shouldBe` True
            bcasts <- readIORef broadcastRef
            bcasts `shouldBe` [TabUserPrefsUpdated uidAlice, TabUserPrefsUpdated uidAlice]

            -- TabUserPrefsUpdated reloads prefs for matching user and ignores other users
            let updatedFromOtherTab :: UserExtensionPrefs
                updatedFromOtherTab = UserExtensionPrefs
                    { enabledIds      = stAfterParam.enabledExtensions
                    , commandParams   = stAfterParam.extensionParams
                    , customShortcuts = Map.singleton (TargetBuiltin ScItalic) OverrideDisabled
                    , keyboardMacros  = defaultMacroStore
                    , writingGoals    = Map.empty
                    }
            writeIORef reloadedPrefsRef (Just updatedFromOtherTab)
            (stOtherUserIgnored, _) <- runActionQueue env [TabEventReceived (TabUserPrefsUpdated uidBob)] stAfterParam
            stOtherUserIgnored.customShortcuts `shouldBe` customInit
            (stReloadedTab, _) <- runActionQueue env [TabEventReceived (TabUserPrefsUpdated uidAlice)] stAfterParam
            stReloadedTab.customShortcuts `shouldBe` Map.singleton (TargetBuiltin ScItalic) OverrideDisabled

            -- Late PlatformDetected PlatformMac re-sanitizes macOS-forbidden Mod+H
            (stMacSanitized, _) <- runActionQueue env [PlatformDetected PlatformMac] stStart
            Map.lookup (TargetBuiltin ScBold) stMacSanitized.customShortcuts `shouldBe` Nothing
            Map.member (TargetExtension extFmt (CommandId "format-markdown")) stMacSanitized.customShortcuts `shouldBe` True

            -- Closing shortcuts modal via CloseShortcutsModal emits CmdSetShortcutRecording False
            writeIORef cmdRef []
            (stClosedModal, _) <- runActionQueue env [CloseShortcutsModal] stStart
            stClosedModal.shortcutsModalOpen `shouldBe` False
            cmdsModalClose <- readIORef cmdRef
            elem (CmdSetShortcutRecording False) cmdsModalClose `shouldBe` True

            -- Logout resets customShortcuts and emits CmdSetShortcutRecording False + CmdSyncShortcuts
            writeIORef cmdRef []
            (stLoggedOut, _) <- runActionQueue env [LoggedOut stStart.authSessionSeq (Right ())] stStart
            stLoggedOut.customShortcuts `shouldBe` Map.empty
            cmdsLogout <- readIORef cmdRef
            elem (CmdSetShortcutRecording False) cmdsLogout `shouldBe` True
            let isSyncCmd :: EditorCommand -> Bool
                isSyncCmd CmdSyncShortcuts{} = True
                isSyncCmd _                  = False
            any isSyncCmd cmdsLogout `shouldBe` True

            -- EvtRunExtensionShortcut respects FormatPlainText (markdownOnly) and read-only trashed document guards
            let stPlain :: ClientState
                stPlain = authBase
                    { enabledExtensions = Set.singleton extFmt
                    , selectedDocument  = Just docPlain
                    , draft             = draftFromDocument docPlain
                    }
            (stPlainAfter, _) <- runActionQueue env
                [ EditorEventReceived (EvtRunExtensionShortcut extFmt (CommandId "format-markdown")) ]
                stPlain
            stPlainAfter.draft.body `shouldBe` docPlain.body
            stPlainAfter.lastError `shouldBe` Nothing

            let stTrashed :: ClientState
                stTrashed = authBase
                    { enabledExtensions = Set.singleton extRuby
                    , selectedDocument  = Just docTrashed
                    , draft             = draftFromDocument docTrashed
                    }
            (stTrashedAfter, _) <- runActionQueue env
                [ EditorEventReceived (EvtRunExtensionShortcut extRuby (CommandId "strip-ruby")) ]
                stTrashed
            stTrashedAfter.draft.body `shouldBe` docTrashed.body
            stTrashedAfter.lastError `shouldBe` Nothing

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
                stOpen = authBase { shortcutsModalOpen = True }

            -- Narrow + coarse pointer (touch smartphone) cannot enter edit mode
            let stMobileTouch :: ClientState
                stMobileTouch = stOpen { isNarrowViewport = True, hasCoarsePointer = True }
            (stMobAfter, _) <- runActionQueue env [ShortcutEditorAct OpToggleEditMode] stMobileTouch
            stMobAfter.shortcutEditor.isEditMode `shouldBe` False

            -- PC toggles edit mode on and starts recording ScBold
            (stEdit, _) <- runActionQueue env [ShortcutEditorAct OpToggleEditMode] stOpen
            stEdit.shortcutEditor.isEditMode `shouldBe` True
            writeIORef cmdRef []
            (stRec, _) <- runActionQueue env [ShortcutEditorAct (OpStartRecording (TargetBuiltin ScBold))] stEdit
            stRec.shortcutEditor.recordingTarget `shouldBe` Just (TargetBuiltin ScBold)
            cmdsRec <- readIORef cmdRef
            elem (CmdSetShortcutRecording True) cmdsRec `shouldBe` True

            -- Cancel recording via Escape event
            writeIORef cmdRef []
            (stCancelled, _) <- runActionQueue env [EditorEventReceived EvtShortcutRecordCancelled] stRec
            stCancelled.shortcutEditor.recordingTarget `shouldBe` Nothing
            cmdsCancel <- readIORef cmdRef
            elem (CmdSetShortcutRecording False) cmdsCancel `shouldBe` True

            -- Unsupported key shows error and ends recording
            (stRec2, _) <- runActionQueue env [ShortcutEditorAct (OpStartRecording (TargetBuiltin ScBold))] stCancelled
            (stUnsup, _) <- runActionQueue env [EditorEventReceived (EvtShortcutRecordUnsupported "Enter")] stRec2
            stUnsup.shortcutEditor.recordingTarget `shouldBe` Nothing
            stUnsup.shortcutEditor.validationError `shouldBe` Just (jaMessages.shortcutUi.errShortcutUnsupportedKey <> "Enter")

            -- Forbidden key (Mod+C) shows reserved key error
            (stRec3, _) <- runActionQueue env [ShortcutEditorAct (OpStartRecording (TargetBuiltin ScBold))] stUnsup
            (stForbid, _) <- runActionQueue env [EditorEventReceived (EvtShortcutKeyRecorded "Mod+C")] stRec3
            stForbid.shortcutEditor.validationError `shouldBe` Just jaMessages.shortcutUi.errShortcutReservedKey
            stForbid.customShortcuts `shouldBe` Map.empty

            -- Non-conflicting key (Mod+Shift+B) applies immediately, persists, broadcasts, and syncs editor
            writeIORef savedPrefsRef []
            writeIORef broadcastRef []
            writeIORef cmdRef []
            (stRec4, _) <- runActionQueue env [ShortcutEditorAct (OpStartRecording (TargetBuiltin ScBold))] stForbid
            (stApplied, _) <- runActionQueue env [EditorEventReceived (EvtShortcutKeyRecorded "Mod+Shift+B")] stRec4
            Map.lookup (TargetBuiltin ScBold) stApplied.customShortcuts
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
            (stConflict, _) <- runActionQueue env [EditorEventReceived (EvtShortcutKeyRecorded "Mod+I")] stRec5
            fmap (.conflictingTargets) stConflict.shortcutEditor.pendingConflict `shouldBe` Just [TargetBuiltin ScItalic]
            Map.lookup (TargetBuiltin ScItalic) stConflict.customShortcuts `shouldBe` Nothing

            -- Cancel conflict clears banner without applying
            (stCancelConf, _) <- runActionQueue env [ShortcutEditorAct OpCancelConflict] stConflict
            stCancelConf.shortcutEditor.pendingConflict `shouldBe` Nothing

            -- Confirm conflict overwrites ScBold -> Mod+I and disables ScItalic
            (stConfirmed, _) <- runActionQueue env [ShortcutEditorAct OpConfirmConflict] stConflict
            stConfirmed.shortcutEditor.pendingConflict `shouldBe` Nothing
            Map.lookup (TargetBuiltin ScBold) stConfirmed.customShortcuts
                `shouldBe` Just (OverrideChord (KeyChord True False False (KeyLetter 'I')))
            Map.lookup (TargetBuiltin ScItalic) stConfirmed.customShortcuts
                `shouldBe` Just OverrideDisabled

            -- ResetShortcutTarget ScItalic restores ScItalic to Mod+I and disables conflicting ScBold
            (stResetOne, _) <- runActionQueue env [ShortcutEditorAct (OpResetTarget (TargetBuiltin ScItalic))] stConfirmed
            Map.lookup (TargetBuiltin ScItalic) stResetOne.customShortcuts `shouldBe` Nothing
            Map.lookup (TargetBuiltin ScBold) stResetOne.customShortcuts `shouldBe` Just OverrideDisabled

            -- DisableShortcutTarget ScSave and then ResetAllShortcuts restores clean Map.empty
            (stDisabledSave, _) <- runActionQueue env [ShortcutEditorAct (OpDisableTarget (TargetBuiltin ScSave))] stResetOne
            Map.lookup (TargetBuiltin ScSave) stDisabledSave.customShortcuts `shouldBe` Just OverrideDisabled
            (stResetAll, _) <- runActionQueue env [ShortcutEditorAct OpResetAll] stDisabledSave
            stResetAll.customShortcuts `shouldBe` Map.empty

            -- Closing modal while recording resets shortcutEditor and sends CmdSetShortcutRecording False
            (stRecClose, _) <- runActionQueue env [ShortcutEditorAct (OpStartRecording (TargetBuiltin ScBold))] stResetAll
            writeIORef cmdRef []
            (stClosed, _) <- runActionQueue env [CloseShortcutsModal] stRecClose
            stClosed.shortcutEditor `shouldBe` emptyShortcutEditorState
            cmdsClosed <- readIORef cmdRef
            elem (CmdSetShortcutRecording False) cmdsClosed `shouldBe` True

            -- Transitioning to narrow + coarse pointer while recording resets shortcutEditor and sends CmdSetShortcutRecording False
            (stRecResize, _) <- runActionQueue env [ShortcutEditorAct (OpStartRecording (TargetBuiltin ScBold))] stResetAll
            writeIORef cmdRef []
            (stNarrowTouch, _) <- runActionQueue env [ViewportNarrowChanged True, CoarsePointerChanged True] stRecResize
            stNarrowTouch.shortcutEditor `shouldBe` emptyShortcutEditorState
            cmdsResize <- readIORef cmdRef
            elem (CmdSetShortcutRecording False) cmdsResize `shouldBe` True

            -- Extension command recording, conflict with inactive extension, and DisableShortcutTarget clearing via Map.delete
            let extText :: ExtensionId
                extText = ExtensionId "text-transform"
                extTextTarget :: ShortcutTarget
                extTextTarget = TargetExtension extText (CommandId "sort-lines")
            (stRecExt, _) <- runActionQueue env [ShortcutEditorAct (OpStartRecording extTextTarget)] stResetAll
            (stBoundExt, _) <- runActionQueue env [EditorEventReceived (EvtShortcutKeyRecorded "Mod+Shift+L")] stRecExt
            Map.lookup extTextTarget stBoundExt.customShortcuts
                `shouldBe` Just (OverrideChord (KeyChord True False True (KeyLetter 'L')))

            -- Assign same key to ScBold while text-transform is disabled -> conflict banner cites inactive extension
            (stRecConflictExt, _) <- runActionQueue env [ShortcutEditorAct (OpStartRecording (TargetBuiltin ScBold))] stBoundExt
            (stConfInactiveExt, _) <- runActionQueue env [EditorEventReceived (EvtShortcutKeyRecorded "Mod+Shift+L")] stRecConflictExt
            fmap (.conflictingTargets) stConfInactiveExt.shortcutEditor.pendingConflict `shouldBe` Just [extTextTarget]
            let htmlConflict :: Text
                htmlConflict = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stConfInactiveExt (viewClient jaMessages stConfInactiveExt)))
            Txt.isInfixOf "tt-shortcuts-conflict-box" htmlConflict `shouldBe` True
            Txt.isInfixOf jaMessages.shortcutUi.shortcutsBadgeExtInactive htmlConflict `shouldBe` True

            -- Clearing extension binding via DisableShortcutTarget deletes the key cleanly (not OverrideDisabled)
            (stClearedExt, _) <- runActionQueue env [ShortcutEditorAct (OpDisableTarget extTextTarget)] stBoundExt
            Map.lookup extTextTarget stClearedExt.customShortcuts `shouldBe` Nothing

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
                stBase = authBase
                    { selectedDocument   = Just doc
                    , draft              = draftFromDocument doc
                    , customShortcuts    = customMap
                    , shortcutsModalOpen = True
                    , shortcutEditor     = ShortcutEditorState
                        { isEditMode      = True
                        , recordingTarget = Just (TargetBuiltin ScItalic)
                        , pendingConflict = Just (PendingShortcutConflict (TargetBuiltin ScBold) (KeyChord True False False (KeyLetter 'I')) [TargetBuiltin ScItalic])
                        , validationError = Just jaMessages.shortcutUi.errShortcutReservedKey
                        }
                    }
                renderClientHtml :: ClientState -> Text
                renderClientHtml s =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () s (viewClient jaMessages s)))

                htmlPc :: Text
                htmlPc = renderClientHtml stBase

            -- Uncustomized view mode keeps M30 clean view (no extension section or reset-all button)
            let stUncustomizedView :: ClientState
                stUncustomizedView = authBase { shortcutsModalOpen = True }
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
                stPalette = stBase
                    { shortcutsModalOpen = False
                    , commandPaletteOpen = True
                    }
                htmlPalette :: Text
                htmlPalette = renderClientHtml stPalette
            Txt.isInfixOf "tt-command-palette-head" htmlPalette `shouldBe` True
            Txt.isInfixOf "<kbd class=\"tt-kbd\">Ctrl+Shift+M</kbd>" htmlPalette `shouldBe` True

            -- Narrow + coarse pointer hides customization controls AND error/conflict banners while keeping read-only catalog
            let stMobileTouch :: ClientState
                stMobileTouch = stBase
                    { isNarrowViewport = True
                    , hasCoarsePointer = True
                    }
                htmlMobile :: Text
                htmlMobile = renderClientHtml stMobileTouch
            Txt.isInfixOf "tt-shortcuts-modal" htmlMobile `shouldBe` True
            Txt.isInfixOf "tt-shortcuts-edit-toggle" htmlMobile `shouldBe` False
            Txt.isInfixOf "tt-shortcuts-reset-all" htmlMobile `shouldBe` False
            Txt.isInfixOf "data-shortcut-recording=\"true\"" htmlMobile `shouldBe` False
            Txt.isInfixOf "tt-shortcuts-error-box" htmlMobile `shouldBe` False
            Txt.isInfixOf "tt-shortcuts-conflict-box" htmlMobile `shouldBe` False

    describe "M33 Phase 1: IndexedDB composite keys, logout/401 erasure, offline auth expiry, and offline local logout" $ do
        it "computes effective offline auth expiry using min(sessionExpiresAt, cachedAt + 7d) and decodes legacy JSON" $ do
            session <- mkSampleAuthSession "user-exp-1" "expuser" (Just "期限テスト")
            let t0 :: UTCTime
                t0 = sampleUtcTime
                twoHoursLater :: UTCTime
                twoHoursLater = addUTCTime (2 * 3600) t0
                tenDaysLater :: UTCTime
                tenDaysLater = addUTCTime (10 * 24 * 3600) t0
                sevenDaysLater :: UTCTime
                sevenDaysLater = addUTCTime defaultMaxOfflineAuthTtlSeconds t0

                capWithShortServerExp :: CachedAuthProfile
                capWithShortServerExp = CachedAuthProfile session.user t0 (Just twoHoursLater)

                capWithLongServerExp :: CachedAuthProfile
                capWithLongServerExp = CachedAuthProfile session.user t0 (Just tenDaysLater)

                capLegacy :: CachedAuthProfile
                capLegacy = CachedAuthProfile session.user t0 Nothing

            cachedAuthEffectiveExpiry capWithShortServerExp `shouldBe` twoHoursLater
            cachedAuthEffectiveExpiry capWithLongServerExp `shouldBe` sevenDaysLater
            cachedAuthEffectiveExpiry capLegacy `shouldBe` sevenDaysLater

            isCachedAuthProfileExpired (addUTCTime 3600 t0) capWithShortServerExp `shouldBe` False
            isCachedAuthProfileExpired twoHoursLater capWithShortServerExp `shouldBe` True
            isCachedAuthProfileExpired (addUTCTime (6 * 24 * 3600) t0) capLegacy `shouldBe` False
            isCachedAuthProfileExpired sevenDaysLater capLegacy `shouldBe` True

            -- Legacy JSON without sessionExpiresAt decodes cleanly as Nothing
            let legacyJson :: Text
                legacyJson = "{\"ok\":true,\"profile\":{\"user\":"
                    <> TxtEnc.decodeUtf8Lenient (encodeStrict session.user)
                    <> ",\"cachedAt\":\"2026-11-20T09:30:00Z\"}}"
            decodeCachedAuthProfileJson legacyJson `shouldBe` Right (Just capLegacy)

        it "erases all user offline data without flushing cursor on LoggedOut and AllSessionsRevoked" $ do
            session <- mkSampleAuthSession "user-wipe-1" "wiper" (Just "消去ユーザー")
            doc <- mkSampleDocument "doc-wipe-1" "機密文書"
            clearedUsersRef <- newIORef ([] :: [UserId])
            flushedCursorsRef <- newIORef ([] :: [DocumentCursorPosition])
            activeDraftCtxRef <- newIORef ([] :: [Maybe StoredDraft])
            activeCursorCtxRef <- newIORef ([] :: [Maybe (UserId, DocumentId)])

            (baseEnv, _, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodPost, "/api/auth/logout")       -> pure (Right (mkHttpResponse 204 ""))
                    (MethodPost, "/api/auth/sessions/revoke-all") -> pure (Right (mkHttpResponse 200 "{\"revoked_count\":2}"))
                    _                                      -> pure (Left "unexpected")
                )
                (pure (Right []))
                (pure FilePickCancelled)

            let env :: ClientEnv
                env = baseEnv
                    { draftStorage = baseEnv.draftStorage
                        { setActiveDraftContext = \ mSd -> modifyIORef' activeDraftCtxRef (<> [mSd])
                        }
                    , offlineStore = baseEnv.offlineStore
                        { clearUserOfflineData   = \ uid -> modifyIORef' clearedUsersRef (<> [uid])
                        , flushCursorPosition    = \ cp -> modifyIORef' flushedCursorsRef (<> [cp])
                        , setActiveCursorContext = \ mCtx -> modifyIORef' activeCursorCtxRef (<> [mCtx])
                        }
                    }

                stAuth :: ClientState
                stAuth = (applyAuthSessionChecked jaMessages 0 (Right session) (initialClientState []))
                    { selectedDocument = Just doc
                    , draft            = draftFromDocument doc
                    }

            -- 1. Online logout wipes all offline data, clears contexts, resets editor, and does NOT flush cursor
            (sOut, _) <- runActionQueue env [RequestLogout] stAuth
            case sOut.authState of
                AuthUnauthenticated{} -> pure ()
                other                 -> expectationFailure ("Expected AuthUnauthenticated after logout, got: " <> show other)
            readIORef clearedUsersRef `shouldReturn` [session.user.id]
            readIORef flushedCursorsRef `shouldReturn` []
            readIORef activeDraftCtxRef >>= (`shouldSatisfy` elem Nothing)
            readIORef activeCursorCtxRef >>= (`shouldSatisfy` elem Nothing)
            readIORef cmdRef >>= (`shouldSatisfy` elem CmdResetEditor)

            -- 2. AllSessionsRevoked wipes all offline data without flushing cursor
            writeIORef clearedUsersRef []
            writeIORef flushedCursorsRef []
            writeIORef activeDraftCtxRef []
            writeIORef activeCursorCtxRef []
            writeIORef cmdRef []
            (sRevoked, _) <- runActionQueue env [ConfirmRevokeAllSessions] stAuth
            case sRevoked.authState of
                AuthUnauthenticated{} -> pure ()
                other                 -> expectationFailure ("Expected AuthUnauthenticated after revoke-all, got: " <> show other)
            statusNoticeMessage sRevoked `shouldBe` Just jaMessages.noticeAllSessionsRevoked
            readIORef clearedUsersRef `shouldReturn` [session.user.id]
            readIORef flushedCursorsRef `shouldReturn` []
            readIORef activeDraftCtxRef >>= (`shouldSatisfy` elem Nothing)
            readIORef activeCursorCtxRef >>= (`shouldSatisfy` elem Nothing)
            readIORef cmdRef >>= (`shouldSatisfy` elem CmdResetEditor)

        it "clears cached_docs on 401 session expiry while preserving dirty unsaved draft" $ do
            session <- mkSampleAuthSession "user-401-wipe" "u401" (Just "失効ユーザー")
            doc <- mkSampleDocument "doc-401-wipe" "編集中文書"
            clearedCacheUsersRef <- newIORef ([] :: [UserId])
            authDeletedRef <- newIORef False

            (baseEnv, _, cmdRef, savedDraftsRef, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Left "unexpected"))
                (pure (Right []))
                (pure FilePickCancelled)

            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { deleteCachedAuthProfile = writeIORef authDeletedRef True
                        , clearUserCachedDocs     = \ uid -> modifyIORef' clearedCacheUsersRef (<> [uid])
                        }
                    }

                stDirty :: ClientState
                stDirty = (applyAuthSessionChecked jaMessages 0 (Right session) (initialClientState []))
                    { selectedDocument = Just doc
                    , draft            = withDraftBody (DocumentBody "401直前の未保存編集") (draftFromDocument doc)
                    , draftBodyDirty   = True
                    }

                unauthErr :: ApiClientError
                unauthErr = ClientApiError 401 (ApiError ErrUnauthorized "unauthorized" Nothing)

            (sExp, _) <- runActionQueue env [TagsLoaded stDirty.authSessionSeq (Left unauthErr)] stDirty
            case sExp.authState of
                AuthUnauthenticated{} -> pure ()
                other                 -> expectationFailure ("Expected AuthUnauthenticated on 401, got: " <> show other)
            readIORef authDeletedRef `shouldReturn` True
            readIORef clearedCacheUsersRef `shouldReturn` [session.user.id]
            readIORef savedDraftsRef >>= (`shouldSatisfy` any (\ sd -> sd.docId == doc.id && sd.body == DocumentBody "401直前の未保存編集"))
            readIORef cmdRef >>= (`shouldSatisfy` elem CmdResetEditor)

        it "rejects expired offline CachedAuthProfile on boot and wipes auth_profile and cached_docs" $ do
            session <- mkSampleAuthSession "user-off-exp" "offexp" (Just "期限切れユーザー")
            let expiredCap :: CachedAuthProfile
                expiredCap = CachedAuthProfile
                    { user             = session.user
                    , cachedAt         = sampleUtcTime
                    , sessionExpiresAt = Just (addUTCTime 60 sampleUtcTime)
                    }
                nowAfterExpiry :: UTCTime
                nowAfterExpiry = addUTCTime 120 sampleUtcTime

            authDeletedRef <- newIORef False
            clearedCacheUsersRef <- newIORef ([] :: [UserId])
            (baseEnv, _, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Left "offline"))
                (pure (Right []))
                (pure FilePickCancelled)

            let env :: ClientEnv
                env = baseEnv
                    { getCurrentUtcTime = pure nowAfterExpiry
                    , offlineStore      = baseEnv.offlineStore
                        { isBrowserOnline         = pure False
                        , loadCachedAuthProfile   = pure (Right (Just expiredCap))
                        , deleteCachedAuthProfile = writeIORef authDeletedRef True
                        , clearUserCachedDocs     = \ uid -> modifyIORef' clearedCacheUsersRef (<> [uid])
                        }
                    }

            (sBoot, _) <- runActionQueue env [Initialize] (initialClientState [])
            case sBoot.authState of
                AuthUnauthenticated{} -> pure ()
                other                 -> expectationFailure ("Expected AuthUnauthenticated when offline auth is expired, got: " <> show other)
            sBoot.lastError `shouldBe` Just jaMessages.errOfflineAuthExpired
            readIORef authDeletedRef `shouldReturn` True
            readIORef clearedCacheUsersRef `shouldReturn` [session.user.id]
            readIORef cmdRef >>= (`shouldSatisfy` elem CmdResetEditor)

            -- Legacy profile without sessionExpiresAt also expires after 7 days
            writeIORef authDeletedRef False
            writeIORef clearedCacheUsersRef []
            let legacyExpiredCap :: CachedAuthProfile
                legacyExpiredCap = CachedAuthProfile session.user sampleUtcTime Nothing
                envLegacy :: ClientEnv
                envLegacy = env
                    { getCurrentUtcTime = pure (addUTCTime defaultMaxOfflineAuthTtlSeconds sampleUtcTime)
                    , offlineStore      = env.offlineStore
                        { loadCachedAuthProfile = pure (Right (Just legacyExpiredCap))
                        }
                    }
            (sBootLegacy, _) <- runActionQueue envLegacy [Initialize] (initialClientState [])
            case sBootLegacy.authState of
                AuthUnauthenticated{} -> pure ()
                other                 -> expectationFailure ("Expected AuthUnauthenticated when legacy 7d TTL expired, got: " <> show other)
            sBootLegacy.lastError `shouldBe` Just jaMessages.errOfflineAuthExpired
            readIORef authDeletedRef `shouldReturn` True
            readIORef clearedCacheUsersRef `shouldReturn` [session.user.id]

        it "ignores foreign-owned CachedDocument during OfflineBulkExportDocLoaded" $ do
            aliceSession <- mkSampleAuthSession "user-export-alice" "expalice" (Just "アリス")
            bobSession   <- mkSampleAuthSession "user-export-bob"   "expbob"   (Just "ボブ")
            foreignDoc   <- mkSampleDocument "doc-foreign-export" "ボブの秘密文書"
            appendedRef  <- newIORef ([] :: [DocumentId])
            finishedRef  <- newIORef False

            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Left "offline"))
                (pure (Right []))
                (pure FilePickCancelled)

            let env :: ClientEnv
                env = baseEnv
                    { fileTransfer = baseEnv.fileTransfer
                        { appendBulkExportDoc = \ _ d -> do
                            modifyIORef' appendedRef (<> [d.id])
                            pure (Right ())
                        , finishBulkExport = \ _ _ -> do
                            writeIORef finishedRef True
                            pure (Right ())
                        }
                    }

                stExporting :: ClientState
                stExporting = (resetWorkspaceForOfflineCached aliceSession.user Nothing (initialClientState []))
                    { isBulkExporting  = True
                    , bulkExportSeq    = 1
                    , bulkExportHandle = Just 1
                    }

                bobCachedDoc :: CachedDocument
                bobCachedDoc = CachedDocument bobSession.user.id foreignDoc sampleUtcTime

            (sAfter, _) <- runActionQueue env
                [OfflineBulkExportDocLoaded stExporting.authSessionSeq 1 1 0 1 foreignDoc.id [] [] (Right (Just bobCachedDoc))]
                stExporting
            sAfter.isBulkExporting `shouldBe` False
            readIORef appendedRef `shouldReturn` []
            readIORef finishedRef `shouldReturn` True

        it "renders distinct offline local logout modal copy for clean vs unsynced states and blocks ConfirmSaveAndNavigate" $ do
            session <- mkSampleAuthSession "user-offmodal" "offmodal" (Just "オフライン")
            doc <- mkSampleDocument "doc-offmodal-1" "作業中"
            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Left "offline"))
                (pure (Right []))
                (pure FilePickCancelled)

            let stCleanOffline :: ClientState
                stCleanOffline = resetWorkspaceForOfflineCached session.user Nothing (initialClientState [])

                stDirtyOffline :: ClientState
                stDirtyOffline = stCleanOffline
                    { selectedDocument = Just doc
                    , draft            = withDraftBody (DocumentBody "未保存変更") (draftFromDocument doc)
                    , draftBodyDirty   = True
                    }

            (sCleanModal, _) <- runActionQueue baseEnv [RequestLogout] stCleanOffline
            sCleanModal.pendingNavigation `shouldBe` Just NavLogout
            let cleanHtml :: Text
                cleanHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sCleanModal (viewClient jaMessages sCleanModal)))
            cleanHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmOfflineLogoutTitle
            cleanHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmOfflineLogoutBody
            cleanHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionOfflineLocalLogout

            (sDirtyModal, _) <- runActionQueue baseEnv [RequestLogout] stDirtyOffline
            sDirtyModal.pendingNavigation `shouldBe` Just NavLogout
            let dirtyHtml :: Text
                dirtyHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sDirtyModal (viewClient jaMessages sDirtyModal)))
            dirtyHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmOfflineLogoutUnsyncedBody

            -- ConfirmSaveAndNavigate must be a no-op for offline NavLogout
            (sIgnoredSave, _) <- runActionQueue baseEnv [ConfirmSaveAndNavigate] sDirtyModal
            sIgnoredSave.pendingNavigation `shouldBe` Just NavLogout
            sIgnoredSave.pendingNavAfterSave `shouldBe` Nothing

            -- Reconnecting online while clean NavLogout modal is open renders clean confirmation (NOT bogus unsaved modal)
            let sReconnectedClean :: ClientState
                sReconnectedClean = (applyAuthSessionChecked jaMessages 0 (Right session) (initialClientState []))
                    { pendingNavigation = Just NavLogout
                    , networkStatus     = NetworkOnline
                    }
                reconnectedHtml :: Text
                reconnectedHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sReconnectedClean (viewClient jaMessages sReconnectedClean)))
            reconnectedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmLogoutCleanBody
            reconnectedHtml `shouldSatisfy` (not . Txt.isInfixOf jaMessages.confirmUnsavedTitle)

        it "prompts logout confirmation when unrecovered storedDrafts or orphanedDrafts exist, and clears cached_docs on boot 401" $ do
            session <- mkSampleAuthSession "user-draftguard" "draftguard" (Just "下書き保護")
            otherDoc <- mkSampleDocument "doc-other-draft" "別文書の未回収ドラフト"
            let otherDraft :: StoredDraft
                otherDraft = StoredDraft
                    { docId         = otherDoc.id
                    , ownerId       = Just session.user.id
                    , titleInput    = "未回収タイトル"
                    , body          = DocumentBody "消えてはいけないドラフト"
                    , format        = FormatMarkdown
                    , folderInput   = ""
                    , tagsInput     = ""
                    , baseUpdatedAt = sampleUtcTime
                    , savedAt       = sampleLaterUtcTime
                    }
            clearedBootCacheRef <- newIORef ([] :: [UserId])
            authBootDeletedRef <- newIORef False
            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodGet, "/api/auth/me") -> pure (Right (mkHttpResponse 401 "{\"error\":\"unauthorized\",\"message\":\"expired\"}"))
                    (MethodGet, "/api/health")  -> pure (Right (mkHttpResponse 200 "{\"status\":\"ok\",\"version\":\"0.1.0\"}"))
                    _                           -> pure (Left "unexpected")
                )
                (pure (Right []))
                (pure FilePickCancelled)

            let stWithOtherDraft :: ClientState
                stWithOtherDraft = (applyAuthSessionChecked jaMessages 0 (Right session) (initialClientState []))
                    { storedDrafts = Map.singleton otherDoc.id otherDraft
                    }
            (sBlocked, _) <- runActionQueue baseEnv [RequestLogout] stWithOtherDraft
            sBlocked.pendingNavigation `shouldBe` Just NavLogout
            sBlocked.isLoggingOut `shouldBe` False
            let blockedHtml :: Text
                blockedHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sBlocked (viewClient jaMessages sBlocked)))
            blockedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmLogoutPendingOnlyBody

            -- Online dirty doc with its own autosaved storedDraft (and no pendingSaves/syncConflicts) uses confirmUnsavedLogoutBody
            let stDirtyWithOwnDraft :: ClientState
                stDirtyWithOwnDraft = stWithOtherDraft
                    { selectedDocument  = Just otherDoc
                    , draftBodyDirty    = True
                    , pendingNavigation = Just NavLogout
                    }
                dirtyOwnDraftHtml :: Text
                dirtyOwnDraftHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stDirtyWithOwnDraft (viewClient jaMessages stDirtyWithOwnDraft)))
            dirtyOwnDraftHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmUnsavedLogoutBody
            dirtyOwnDraftHtml `shouldSatisfy` (not . Txt.isInfixOf jaMessages.confirmUnsavedLogoutPendingBody)

            -- Offline local logout with unrecovered other-document draft shows unsynced warning copy
            let stOfflineWithOrphan :: ClientState
                stOfflineWithOrphan = (resetWorkspaceForOfflineCached session.user Nothing (initialClientState []))
                    { orphanedDrafts = Map.singleton otherDoc.id otherDraft
                    }
            (sOffOrphanModal, _) <- runActionQueue baseEnv [RequestLogout] stOfflineWithOrphan
            let offOrphanHtml :: Text
                offOrphanHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sOffOrphanModal (viewClient jaMessages sOffOrphanModal)))
            offOrphanHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmOfflineLogoutUnsyncedBody

            -- Boot-time 401 deletes auth_profile AND clears cached_docs for the previously cached user
            let envBoot401 :: ClientEnv
                envBoot401 = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { loadCachedAuthProfile   = pure (Right (Just (CachedAuthProfile session.user sampleUtcTime Nothing)))
                        , deleteCachedAuthProfile = writeIORef authBootDeletedRef True
                        , clearUserCachedDocs     = \ uid -> modifyIORef' clearedBootCacheRef (<> [uid])
                        }
                    }
            (sBoot401, _) <- runActionQueue envBoot401 [Initialize] (initialClientState [])
            case sBoot401.authState of
                AuthUnauthenticated{} -> pure ()
                other                 -> expectationFailure ("Expected AuthUnauthenticated on boot 401, got: " <> show other)
            readIORef authBootDeletedRef `shouldReturn` True
            readIORef clearedBootCacheRef `shouldReturn` [session.user.id]

    describe "M33 Phase 2: Multi-tab auth sync, X-TamaTsuzura-User-Id verification, and visibility auth check" $ do
        it "decodes OK2 fetch envelopes with optional X-TamaTsuzura-User-Id and rejects mismatched response owners" $ do
            decodeFetchEnvelope "OK2\n200\nuser-alice\n{\"ok\":true}"
                `shouldBe` RawFetchOk 200 (Just "user-alice") "{\"ok\":true}"
            decodeFetchEnvelope "OK2\n204\n\n"
                `shouldBe` RawFetchOk 204 Nothing ""
            decodeFetchEnvelope "OK\n200\nlegacy"
                `shouldBe` RawFetchOk 200 Nothing "legacy"
            decodeFetchEnvelope "ERR\ntimeout"
                `shouldBe` RawFetchFailed "timeout"

            aliceUid <- expectRight (mkUserId "user-alice")
            doc <- mkSampleDocument "doc-owner-check" "文書"
            let mkAuthClient :: Maybe Text -> ApiClient
                mkAuthClient mHeaderUid = withExpectedUserId (Just aliceUid) ApiClient
                    { baseUrl        = defaultApiBaseUrl
                    , transport      = HttpTransport (\ _ -> pure (Right (HttpResponse 200 (encodeStrict doc) mHeaderUid)))
                    , expectedUserId = Nothing
                    }
            getDocument (mkAuthClient (Just "user-alice")) doc.id `shouldReturn` Right doc
            getDocument (mkAuthClient Nothing) doc.id `shouldReturn` Right doc
            eMismatch <- getDocument (mkAuthClient (Just "user-bob")) doc.id
            eMismatch `shouldBe` Left (ClientAuthMismatch "user-bob")
            isAuthMismatchError (ClientAuthMismatch "user-bob") `shouldBe` True

        it "round-trips TabAuthStateChanged JSON and resets workspace without IndexedDB writes on cross-tab auth change" $ do
            aliceSession <- mkSampleAuthSession "user-tab-alice" "tabalice" (Just "アリス")
            bobSession   <- mkSampleAuthSession "user-tab-bob"   "tabbob"   (Just "ボブ")
            doc <- mkSampleDocument "doc-tab-auth" "作業文書"

            decodeTabSyncEventJson (encodeTabSyncEventJson (TabAuthStateChanged Nothing))
                `shouldBe` Just (TabAuthStateChanged Nothing)
            decodeTabSyncEventJson (encodeTabSyncEventJson (TabAuthStateChanged (Just aliceSession.user.id)))
                `shouldBe` Just (TabAuthStateChanged (Just aliceSession.user.id))

            broadcastRef <- newIORef ([] :: [TabSyncEvent])
            cancelledUsersRef <- newIORef ([] :: [UserId])
            cachedWritesRef <- newIORef ([] :: [CachedDocument])

            (baseEnv, _, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodPost, "/api/auth/logout") -> pure (Right (mkHttpResponse 204 ""))
                    (MethodPost, "/api/auth/login")  -> pure (Right (mkHttpResponse 200 (encodeStrict bobSession)))
                    _                                -> pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [] 0))))
                )
                (pure (Right []))
                (pure FilePickCancelled)

            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { broadcastTabEvent        = \ ev -> modifyIORef' broadcastRef (<> [ev])
                        , cancelPendingLocalWrites = \ uid -> modifyIORef' cancelledUsersRef (<> [uid])
                        , putCachedDocument        = \ cd -> modifyIORef' cachedWritesRef (<> [cd]) >> pure (Right ())
                        }
                    }

                stAlice :: ClientState
                stAlice = (applyAuthSessionChecked jaMessages 0 (Right aliceSession) (initialClientState []))
                    { selectedDocument = Just doc
                    , draft            = draftFromDocument doc
                    }

            -- 1. Logout broadcasts TabAuthStateChanged Nothing
            (_, _) <- runActionQueue env [RequestLogout] stAlice
            readIORef broadcastRef >>= (`shouldSatisfy` elem (TabAuthStateChanged Nothing))

            -- 2. Same-user TabAuthStateChanged is a no-op
            writeIORef cancelledUsersRef []
            writeIORef cmdRef []
            (sSameTab, _) <- runActionQueue env [TabEventReceived (TabAuthStateChanged (Just aliceSession.user.id))] stAlice
            sSameTab.authState `shouldBe` AuthAuthenticated aliceSession
            readIORef cancelledUsersRef `shouldReturn` []

            -- 3. Different-user or logout TabAuthStateChanged resets workspace, cancels pending writes, emits CmdResetEditor
            (sOtherTab, _) <- runActionQueue env [TabEventReceived (TabAuthStateChanged (Just bobSession.user.id))] stAlice
            case sOtherTab.authState of
                AuthUnauthenticated{} -> pure ()
                other                 -> expectationFailure ("Expected AuthUnauthenticated on cross-tab switch, got: " <> show other)
            sOtherTab.lastError `shouldBe` Just jaMessages.errSessionSwitchedOtherTab
            sOtherTab.selectedDocument `shouldBe` Nothing
            readIORef cancelledUsersRef `shouldReturn` [aliceSession.user.id]
            readIORef cmdRef >>= (`shouldSatisfy` elem CmdResetEditor)
            readIORef cachedWritesRef `shouldReturn` []

        it "resets workspace and blocks IndexedDB caching when X-TamaTsuzura-User-Id header mismatches current user" $ do
            aliceSession <- mkSampleAuthSession "user-hdr-alice" "hdralice" (Just "アリス")
            bobDoc <- mkSampleDocument "doc-bob-secret" "ボブの秘密"
            cancelledUsersRef <- newIORef ([] :: [UserId])
            cachedWritesRef <- newIORef ([] :: [CachedDocument])

            (baseEnv, _, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (HttpResponse 200 (encodeStrict bobDoc) (Just "user-hdr-bob"))))
                (pure (Right []))
                (pure FilePickCancelled)

            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { cancelPendingLocalWrites = \ uid -> modifyIORef' cancelledUsersRef (<> [uid])
                        , putCachedDocument        = \ cd -> modifyIORef' cachedWritesRef (<> [cd]) >> pure (Right ())
                        }
                    }

                stAlice :: ClientState
                stAlice = applyAuthSessionChecked jaMessages 0 (Right aliceSession) (initialClientState [])

            (sAfterMismatch, _) <- runActionQueue env [RequestOpenDocument bobDoc.id] stAlice
            case sAfterMismatch.authState of
                AuthUnauthenticated{} -> pure ()
                other                 -> expectationFailure ("Expected AuthUnauthenticated on X-TamaTsuzura-User-Id mismatch, got: " <> show other)
            sAfterMismatch.lastError `shouldBe` Just jaMessages.errSessionSwitchedOtherTab
            sAfterMismatch.selectedDocument `shouldBe` Nothing
            readIORef cancelledUsersRef `shouldReturn` [aliceSession.user.id]
            readIORef cachedWritesRef `shouldReturn` []
            readIORef cmdRef >>= (`shouldSatisfy` elem CmdResetEditor)

        it "performs lightweight /api/auth/me check on TabBecameVisible and resets on user switch or 401" $ do
            aliceSession <- mkSampleAuthSession "user-vis-alice" "visalice" (Just "アリス")
            bobSession   <- mkSampleAuthSession "user-vis-bob"   "visbob"   (Just "ボブ")
            meRespRef    <- newIORef (Right (mkHttpResponse 200 (encodeStrict aliceSession)) :: Either Text HttpResponse)
            clearedCacheRef <- newIORef ([] :: [UserId])

            (baseEnv, _, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodGet, "/api/auth/me") -> readIORef meRespRef
                    _                           -> pure (Left "unexpected")
                )
                (pure (Right []))
                (pure FilePickCancelled)

            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { clearUserCachedDocs = \ uid -> modifyIORef' clearedCacheRef (<> [uid])
                        }
                    }
                stAlice :: ClientState
                stAlice = applyAuthSessionChecked jaMessages 0 (Right aliceSession) (initialClientState [])

            -- Same user on visibility resume -> remains authenticated
            (sSameVis, _) <- runActionQueue env [TabBecameVisible] stAlice
            sSameVis.authState `shouldBe` AuthAuthenticated aliceSession
            sSameVis.isCheckingVisibilityAuth `shouldBe` False

            -- Different user on visibility resume -> resets workspace (both via body and X-TamaTsuzura-User-Id mismatch)
            writeIORef meRespRef (Right (mkHttpResponse 200 (encodeStrict bobSession)))
            (sSwitchVis, _) <- runActionQueue env [TabBecameVisible] stAlice
            case sSwitchVis.authState of
                AuthUnauthenticated{} -> pure ()
                other                 -> expectationFailure ("Expected AuthUnauthenticated when visibility check detects user switch, got: " <> show other)
            sSwitchVis.lastError `shouldBe` Just jaMessages.errSessionSwitchedOtherTab
            readIORef cmdRef >>= (`shouldSatisfy` elem CmdResetEditor)

            writeIORef meRespRef (Right (HttpResponse 200 (encodeStrict aliceSession) (Just (toText bobSession.user.id))))
            (sHeaderSwitchVis, _) <- runActionQueue env [TabBecameVisible] stAlice
            case sHeaderSwitchVis.authState of
                AuthUnauthenticated{} -> pure ()
                other                 -> expectationFailure ("Expected AuthUnauthenticated on visibility X-TamaTsuzura-User-Id mismatch, got: " <> show other)
            sHeaderSwitchVis.lastError `shouldBe` Just jaMessages.errSessionSwitchedOtherTab

            -- Stale VisibilityAuthChecked from an older authSessionSeq must not clear current isCheckingVisibilityAuth
            let stChecking :: ClientState
                stChecking = stAlice { isCheckingVisibilityAuth = True }
            (sStaleVis, _) <- runUpdateStep env (VisibilityAuthChecked (stAlice.authSessionSeq - 1) (Right aliceSession)) stChecking
            sStaleVis.isCheckingVisibilityAuth `shouldBe` True

            -- resetWorkspaceForOfflineCached resets isCheckingVisibilityAuth
            (resetWorkspaceForOfflineCached aliceSession.user Nothing stChecking).isCheckingVisibilityAuth `shouldBe` False

            -- 401 on visibility resume -> handleSessionExpired wipes cached_docs
            writeIORef meRespRef (Right (mkHttpResponse 401 "{\"error\":\"unauthorized\",\"message\":\"expired\"}"))
            (sExpVis, _) <- runActionQueue env [TabBecameVisible] stAlice
            case sExpVis.authState of
                AuthUnauthenticated{} -> pure ()
                other                 -> expectationFailure ("Expected AuthUnauthenticated when visibility check gets 401, got: " <> show other)
            readIORef clearedCacheRef `shouldReturn` [aliceSession.user.id]

            -- Offline cached User A revalidating online as User B clears active draft/cursor contexts
            draftCtxLogRef  <- newIORef ([] :: [Maybe StoredDraft])
            cursorCtxLogRef <- newIORef ([] :: [Maybe (UserId, DocumentId)])
            let envCtx :: ClientEnv
                envCtx = env
                    { draftStorage = env.draftStorage
                        { setActiveDraftContext = \ ctx -> modifyIORef' draftCtxLogRef (<> [ctx])
                        }
                    , offlineStore = env.offlineStore
                        { setActiveCursorContext = \ ctx -> modifyIORef' cursorCtxLogRef (<> [ctx])
                        }
                    }
                stOfflineAlice :: ClientState
                stOfflineAlice = resetWorkspaceForOfflineCached aliceSession.user Nothing (initialClientState [])
            (sRevalSwitch, _) <- runUpdateStep envCtx (AuthSessionRevalidated stOfflineAlice.authSessionSeq False (Right bobSession)) stOfflineAlice
            sRevalSwitch.authState `shouldBe` AuthAuthenticated bobSession
            readIORef draftCtxLogRef >>= (`shouldSatisfy` elem Nothing)
            readIORef cursorCtxLogRef >>= (`shouldSatisfy` elem Nothing)

    describe "M34 Phase 2: Document list link rendering, AppBasePath sync, and local-* button retention" $ do
        it "renders synced active and trashed documents as deep-link anchors while keeping local-* docs as buttons" $ do
            stBase    <- mkAuthenticatedState
            activeDoc <- mkSampleDocument "doc-link-1" "通常文書A"
            otherDoc  <- mkSampleDocument "doc-link-2" "通常文書B"
            trashDoc  <- withDocDeletedAt (Just sampleLaterUtcTime) <$> mkSampleDocument "doc-trash-1" "ゴミ箱文書"
            localDoc  <- mkSampleDocument "local-1763631000000000-1" "オフライン新規文書"

            let stActive :: ClientState
                stActive = stBase
                    { documentSummaries = [toDocumentSummary activeDoc, toDocumentSummary otherDoc, toDocumentSummary localDoc]
                    , totalDocuments    = 3
                    , selectedDocument  = Just activeDoc
                    , draft             = draftFromDocument activeDoc
                    }
                htmlActive :: Text
                htmlActive = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stActive (viewClient jaMessages stActive)))

            htmlActive `shouldSatisfy` Txt.isInfixOf "<a href=\"/documents/doc-link-1\" class=\"tt-doc-select-btn\" draggable=\"false\" aria-current=\"page\" >"
            htmlActive `shouldSatisfy` Txt.isInfixOf "<a href=\"/documents/doc-link-2\" class=\"tt-doc-select-btn\" draggable=\"false\" >"
            htmlActive `shouldSatisfy` (not . Txt.isInfixOf "/documents/local-1763631000000000-1")
            htmlActive `shouldSatisfy` Txt.isInfixOf "<button type=\"button\" class=\"tt-doc-select-btn\" ><div class=\"tt-doc-title\">オフライン新規文書"

            let stLocalSelected :: ClientState
                stLocalSelected = stActive
                    { selectedDocument = Just localDoc
                    , draft            = draftFromDocument localDoc
                    }
                htmlLocalSelected :: Text
                htmlLocalSelected = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stLocalSelected (viewClient jaMessages stLocalSelected)))

            htmlLocalSelected `shouldSatisfy` Txt.isInfixOf "<button type=\"button\" class=\"tt-doc-select-btn\" aria-current=\"page\" ><div class=\"tt-doc-title\">オフライン新規文書"
            htmlLocalSelected `shouldSatisfy` Txt.isInfixOf "<a href=\"/documents/doc-link-1\" class=\"tt-doc-select-btn\" draggable=\"false\" >"

            let stTrash :: ClientState
                stTrash = stBase
                    { filterState       = withFilterStatus StatusTrashed stBase.filterState
                    , documentSummaries = [toDocumentSummary trashDoc]
                    , totalDocuments    = 1
                    }
                htmlTrash :: Text
                htmlTrash = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stTrash (viewClient jaMessages stTrash)))

            htmlTrash `shouldSatisfy` Txt.isInfixOf "<a href=\"/documents/doc-trash-1\" class=\"tt-doc-select-btn\" draggable=\"false\" >"
            htmlTrash `shouldSatisfy` Txt.isInfixOf "tt-doc-row-actions"
            htmlTrash `shouldSatisfy` Txt.isInfixOf jaMessages.actionRestore
            htmlTrash `shouldSatisfy` Txt.isInfixOf jaMessages.actionPermanentDelete

        it "propagates subdirectory AppBasePath via mkClientComponent and Initialize into rendered document list links" $ do
            session <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            subDoc  <- mkSampleDocument "doc-sub-1" "サブディレクトリ文書"
            let subBase :: AppBasePath
                subBase = resolveAppBasePath "/editor" "" "/editor/"
            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodGet, "/api/health")  -> pure (Right (mkHttpResponse 200 (encodeStrict healthOk)))
                    (MethodGet, "/api/auth/me") -> pure (Right (mkHttpResponse 200 (encodeStrict session)))
                    (MethodGet, "/api/tags")    -> pure (Right (mkHttpResponse 200 (encodeStrict (TagListResponse []))))
                    (MethodGet, "/api/folders") -> pure (Right (mkHttpResponse 200 (encodeStrict (FolderListResponse []))))
                    (MethodGet, u) | u == "/api/documents" || "/api/documents?" `Txt.isPrefixOf` u ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [toDocumentSummary subDoc] 1))))
                    _ -> pure (Right (mkHttpResponse 404 (encodeStrict (ApiError ErrNotFound "not found" Nothing))))
                )
                (pure (Right []))
                (pure FilePickCancelled)
            let envSub :: ClientEnv
                envSub = baseEnv
                    { router = (noopBrowserRouter subBase) { readPathname = pure "/editor/" }
                    }
                comp = mkClientComponent envSub viewClient
                compModel :: ClientState
                compModel = comp.model
            compModel.appBasePath `shouldBe` subBase

            (stInit, _) <- runActionQueue envSub [Initialize] (initialClientState bundledExtensions)
            stInit.appBasePath `shouldBe` subBase
            let htmlSub :: Text
                htmlSub = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stInit (viewClient jaMessages stInit)))
            htmlSub `shouldSatisfy` Txt.isInfixOf "<a href=\"/editor/documents/doc-sub-1\" class=\"tt-doc-select-btn\" draggable=\"false\" >"

            let stAfterLogout :: ClientState
                stAfterLogout = resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing stInit
                stAfterOffline :: ClientState
                stAfterOffline = resetWorkspaceForOfflineCached session.user Nothing stAfterLogout
            stAfterLogout.appBasePath `shouldBe` subBase
            stAfterOffline.appBasePath `shouldBe` subBase

    describe "M35 Phase 2: Custom inline metadata suggestion UI for folder and tag inputs" $ do
        it "builds and applies folder suggestion items with exact-match full list, case-insensitive filtering, and toggle-off" $ do
            fWork  <- expectRight (mkFolderPath "work/notes")
            fDiary <- expectRight (mkFolderPath "Diary/2026")
            fIdeas <- expectRight (mkFolderPath "ideas")
            let folders :: [FolderPath]
                folders = [fWork, fDiary, fIdeas]
            -- Empty input shows all folders inactive
            buildFolderSuggestionItems "" folders `shouldBe`
                [ FolderSuggestionItem fWork  False
                , FolderSuggestionItem fDiary False
                , FolderSuggestionItem fIdeas False
                ]
            -- Exact match (including leading/trailing slashes normalization) keeps all folders visible so switching is 1 tap
            buildFolderSuggestionItems " /work/notes/ " folders `shouldBe`
                [ FolderSuggestionItem fWork  True
                , FolderSuggestionItem fDiary False
                , FolderSuggestionItem fIdeas False
                ]
            -- Partial input filters case-insensitively
            buildFolderSuggestionItems "diary" folders `shouldBe`
                [ FolderSuggestionItem fDiary False ]
            -- Non-matching new folder input produces no suggestions
            buildFolderSuggestionItems "brand/new" folders `shouldBe` []
            -- Applying selects inactive folder, switches to another, and toggles off active folder to root
            applyFolderSuggestion "" fWork `shouldBe` "work/notes"
            applyFolderSuggestion "work/notes" fDiary `shouldBe` "Diary/2026"
            applyFolderSuggestion " /work/notes/ " fWork `shouldBe` ""

        it "builds and applies tag suggestion items with multi-tag selection, toggle-off, fullwidth delimiters, and 2nd+ partial completion" $ do
            tWork    <- expectRight (mkTag "work")
            tHaskell <- expectRight (mkTag "Haskell")
            tMemo    <- expectRight (mkTag "メモ")
            let tags :: [Tag]
                tags = [tWork, tHaskell, tMemo]
            -- Empty input lists all tags inactive
            buildTagSuggestionItems "" tags `shouldBe`
                [ TagSuggestionItem tWork    False
                , TagSuggestionItem tHaskell False
                , TagSuggestionItem tMemo    False
                ]
            -- Exact selected tags (ASCII and fullwidth delimiters) show full list with active highlights
            buildTagSuggestionItems "work、メモ" tags `shouldBe`
                [ TagSuggestionItem tWork    True
                , TagSuggestionItem tHaskell False
                , TagSuggestionItem tMemo    True
                ]
            buildTagSuggestionItems "work，メモ" tags `shouldBe`
                [ TagSuggestionItem tWork    True
                , TagSuggestionItem tHaskell False
                , TagSuggestionItem tMemo    True
                ]
            -- Partial trailing fragment filters only unselected matching tags case-insensitively
            buildTagSuggestionItems "work, has" tags `shouldBe`
                [ TagSuggestionItem tHaskell False ]
            buildTagSuggestionItems "work, wo" tags `shouldBe` []
            -- New tag followed by delimiter shows all existing tags again
            buildTagSuggestionItems "新規タグ, " tags `shouldBe`
                [ TagSuggestionItem tWork    False
                , TagSuggestionItem tHaskell False
                , TagSuggestionItem tMemo    False
                ]
            -- Non-matching new trailing tag yields empty suggestions
            buildTagSuggestionItems "work, 全く新規" tags `shouldBe` []
            -- Apply: add, append 2nd+, complete partial fragment, toggle off (including duplicates)
            applyTagSuggestion tags "" tWork `shouldBe` "work"
            applyTagSuggestion tags "work" tMemo `shouldBe` "work, メモ"
            applyTagSuggestion tags "work, has" tHaskell `shouldBe` "work, Haskell"
            applyTagSuggestion tags "新規タグ、メ" tMemo `shouldBe` "新規タグ, メモ"
            applyTagSuggestion tags "新規タグ，メ" tMemo `shouldBe` "新規タグ, メモ"
            applyTagSuggestion tags "work、メモ" tWork `shouldBe` "メモ"
            applyTagSuggestion tags "work, work, メモ" tWork `shouldBe` "メモ"

        it "updates draft metadata and schedules lightweight draft persistence on suggestion actions, while guarding read-only trashed docs" $ do
            doc <- mkSampleDocument "doc-m35-1" "整理テスト"
            fWork <- expectRight (mkFolderPath "work/notes")
            tMemo <- expectRight (mkTag "メモ")
            tIdea <- expectRight (mkTag "アイデア")
            (env, _, _, savedDraftsRef, _, _) <- mkFullMockClientEnv (\ _ -> pure (Left "unused")) (pure (Right [])) (pure FilePickCancelled)
            authBase <- mkAuthenticatedState
            let activeSt :: ClientState
                activeSt = (applyDocumentCreated jaMessages (Right doc) authBase)
                    { metadataPanelOpen = True
                    , availableFolders  = [fWork]
                    , availableTags     = [tMemo, tIdea]
                    }
            -- Folder select -> dirty + draft meta persisted
            (s1, _) <- runUpdateStep env (SelectDraftFolderSuggestion fWork) activeSt
            s1.draft.folderInput `shouldBe` "work/notes"
            isCurrentDocumentDirty s1 `shouldBe` True
            saved1 <- readIORef savedDraftsRef
            length saved1 `shouldBe` 1
            -- Folder re-select -> toggled off back to root (clean again)
            (s2, _) <- runUpdateStep env (SelectDraftFolderSuggestion fWork) s1
            s2.draft.folderInput `shouldBe` ""
            isCurrentDocumentDirty s2 `shouldBe` False
            -- Tag toggle add -> 2nd tag add -> toggle off 1st tag
            (s3, _) <- runUpdateStep env (ToggleDraftTagSuggestion tMemo) s2
            s3.draft.tagsInput `shouldBe` "メモ"
            (s4, _) <- runUpdateStep env (ToggleDraftTagSuggestion tIdea) s3
            s4.draft.tagsInput `shouldBe` "メモ, アイデア"
            (s5, _) <- runUpdateStep env (ToggleDraftTagSuggestion tMemo) s4
            s5.draft.tagsInput `shouldBe` "アイデア"
            -- Read-only trashed document ignores both suggestion actions
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleLaterUtcTime) doc
                trashedSt :: ClientState
                trashedSt = (applyDocumentCreated jaMessages (Right trashedDoc) authBase)
                    { metadataPanelOpen = True
                    , availableFolders  = [fWork]
                    , availableTags     = [tMemo, tIdea]
                    }
            writeIORef savedDraftsRef []
            (sTr1, _) <- runUpdateStep env (SelectDraftFolderSuggestion fWork) trashedSt
            (sTr2, _) <- runUpdateStep env (ToggleDraftTagSuggestion tMemo) sTr1
            sTr2.draft.folderInput `shouldBe` ""
            sTr2.draft.tagsInput `shouldBe` ""
            readIORef savedDraftsRef `shouldReturn` []
            -- Unselected document also ignores both suggestion actions
            let noDocSt :: ClientState
                noDocSt = authBase
                    { metadataPanelOpen = True
                    , availableFolders  = [fWork]
                    , availableTags     = [tMemo]
                    }
            (sNo1, _) <- runUpdateStep env (SelectDraftFolderSuggestion fWork) noDocSt
            (sNo2, _) <- runUpdateStep env (ToggleDraftTagSuggestion tMemo) sNo1
            sNo2.draft.folderInput `shouldBe` ""
            sNo2.draft.tagsInput `shouldBe` ""
            readIORef savedDraftsRef `shouldReturn` []

        it "renders accessible inline suggestion chips without <datalist>, and hides suggestions when read-only or empty" $ do
            doc <- mkSampleDocument "doc-m35-view" "表示テスト"
            fWork <- expectRight (mkFolderPath "work/notes")
            fDiary <- expectRight (mkFolderPath "diary")
            tMemo <- expectRight (mkTag "メモ")
            tIdea <- expectRight (mkTag "アイデア")
            authBase <- mkAuthenticatedState
            let activeSt :: ClientState
                activeSt = (applyDocumentCreated jaMessages (Right doc) authBase)
                    { metadataPanelOpen = True
                    , availableFolders  = [fWork, fDiary]
                    , availableTags     = [tMemo, tIdea]
                    , draft             = withDraftTags "メモ" (withDraftFolder "work/notes" (draftFromDocument doc))
                    }
                activeHtml :: Text
                activeHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () activeSt (viewClient jaMessages activeSt)))
            activeHtml `shouldSatisfy` (not . Txt.isInfixOf "<datalist")
            activeHtml `shouldSatisfy` (not . Txt.isInfixOf "list=\"tt-")
            activeHtml `shouldSatisfy` Txt.isInfixOf "for=\"tt-meta-format-select\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-meta-format-select\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "for=\"tt-meta-folder-input\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-meta-folder-input\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "for=\"tt-meta-tag-input\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-meta-tag-input\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "autocomplete=\"off\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "tt-folder-suggestions"
            activeHtml `shouldSatisfy` Txt.isInfixOf "tt-tag-suggestions"
            activeHtml `shouldSatisfy` Txt.isInfixOf jaMessages.folderSuggestionsAriaLabel
            activeHtml `shouldSatisfy` Txt.isInfixOf jaMessages.tagSuggestionsAriaLabel
            activeHtml `shouldSatisfy` Txt.isInfixOf "tt-suggestion-chip-active"
            activeHtml `shouldSatisfy` Txt.isInfixOf "aria-pressed=\"true\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "aria-pressed=\"false\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "work/notes"
            activeHtml `shouldSatisfy` Txt.isInfixOf "diary"
            activeHtml `shouldSatisfy` Txt.isInfixOf "#メモ"
            activeHtml `shouldSatisfy` Txt.isInfixOf "#アイデア"
            -- Empty available lists omit suggestion groups
            let emptySt :: ClientState
                emptySt = activeSt { availableFolders = [], availableTags = [] }
                emptyHtml :: Text
                emptyHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () emptySt (viewClient jaMessages emptySt)))
            emptyHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-folder-suggestions")
            emptyHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-tag-suggestions")
            -- Trashed (read-only) document omits suggestion groups even when candidates exist
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleLaterUtcTime) doc
                trashedSt :: ClientState
                trashedSt = (applyDocumentCreated jaMessages (Right trashedDoc) authBase)
                    { metadataPanelOpen = True
                    , availableFolders  = [fWork]
                    , availableTags     = [tMemo]
                    }
                trashedHtml :: Text
                trashedHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () trashedSt (viewClient jaMessages trashedSt)))
            trashedHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-folder-suggestions")
            trashedHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-tag-suggestions")

    describe "M36 floating toast notifications" $ do
        it "enforces generation tokens, pause guard, and sticky immunity in pure notice transitions" $ do
            authBase <- mkAuthenticatedState
            let s1 :: ClientState
                s1 = setAutoDismissNotice jaMessages.noticeSaved authBase
                seq1 :: Int
                seq1 = s1.noticeSeqCounter
            statusNoticeMessage s1 `shouldBe` Just jaMessages.noticeSaved
            fmap (.persistence) s1.statusNotice `shouldBe` Just NoticeAutoDismiss
            fmap (.noticeSeq) s1.statusNotice `shouldBe` Just seq1
            -- Stale generation token is ignored
            expireNoticeIfMatches (seq1 - 1) s1 `shouldBe` s1
            expireNoticeIfMatches (seq1 + 1) s1 `shouldBe` s1
            -- Paused auto-dismiss notice is not dismissed by matching timer expiration
            let sPaused :: ClientState
                sPaused = setNoticePaused True s1
            fmap (.isPaused) sPaused.statusNotice `shouldBe` Just True
            expireNoticeIfMatches seq1 sPaused `shouldBe` sPaused
            -- Resuming allows matching generation expiration to dismiss
            let sResumed :: ClientState
                sResumed = setNoticePaused False sPaused
            (expireNoticeIfMatches seq1 sResumed).statusNotice `shouldBe` Nothing
            -- Overwriting with a new notice increments noticeSeq so old timer cannot dismiss new notice
            let s2 :: ClientState
                s2 = setAutoDismissNotice jaMessages.noticeMovedToTrash s1
            s2.noticeSeqCounter `shouldBe` seq1 + 1
            (expireNoticeIfMatches seq1 s2).statusNotice `shouldBe` s2.statusNotice
            (expireNoticeIfMatches (seq1 + 1) s2).statusNotice `shouldBe` Nothing
            -- Sticky notice ignores pause toggle and timer expiration, and only closes on dismissNotice
            let sSticky :: ClientState
                sSticky = setStickyNotice jaMessages.noticeOtherTabUpdated s2
                seqSticky :: Int
                seqSticky = sSticky.noticeSeqCounter
            fmap (.persistence) sSticky.statusNotice `shouldBe` Just NoticeSticky
            setNoticePaused True sSticky `shouldBe` sSticky
            expireNoticeIfMatches seqSticky sSticky `shouldBe` sSticky
            (dismissNotice sSticky).statusNotice `shouldBe` Nothing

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
                stDoc = (applyDocumentCreated jaMessages (Right doc) authBase)
                    { savingDocument = Just (doc.id, draftFromDocument doc)
                    }
            -- 1. Saving document issues auto-dismiss notice and starts timer
            (sSaved, _) <- runUpdateStep env (DocumentSaved stDoc.authSessionSeq doc.id (Right doc)) stDoc
            let seq1 :: Int
                seq1 = sSaved.noticeSeqCounter
            statusNoticeMessage sSaved `shouldBe` Just jaMessages.noticeSaved
            fmap (.persistence) sSaved.statusNotice `shouldBe` Just NoticeAutoDismiss
            readIORef timerLogRef `shouldReturn` ["start:" <> Txt.pack (show seq1) <> ":" <> Txt.pack (show defaultNoticeAutoDismissMs)]
            -- 2. Pause and resume notify timer client
            (sPaused, _) <- runUpdateStep env PauseNoticeAutoDismiss sSaved
            (sResumed, _) <- runUpdateStep env ResumeNoticeAutoDismiss sPaused
            readIORef timerLogRef `shouldReturn`
                [ "start:" <> Txt.pack (show seq1) <> ":" <> Txt.pack (show defaultNoticeAutoDismissMs)
                , "pause:" <> Txt.pack (show seq1)
                , "resume:" <> Txt.pack (show seq1)
                ]
            -- 3. Typing body clears auto-dismiss notice and cancels timer
            writeIORef timerLogRef []
            (sEdited, _) <- runUpdateStep env (EditorEventReceived (EvtBodyChanged "変更" emptyEditorStats (Just (toText doc.id)) (Just sResumed.editorSyncVersion))) sResumed
            sEdited.statusNotice `shouldBe` Nothing
            readIORef timerLogRef `shouldReturn` ["cancel"]
            -- 4. Other-tab update on dirty doc issues sticky notice without starting timer, and further edits preserve it
            writeIORef timerLogRef []
            (sSticky, _) <- runUpdateStep env (TabDocReloaded sEdited.authSessionSeq doc.id False (Right doc)) sEdited
            statusNoticeMessage sSticky `shouldBe` Just jaMessages.noticeOtherTabUpdated
            fmap (.persistence) sSticky.statusNotice `shouldBe` Just NoticeSticky
            readIORef timerLogRef `shouldReturn` []
            (sEditedSticky, _) <- runUpdateStep env (UpdateDraftTitle "更新中タイトル") sSticky
            statusNoticeMessage sEditedSticky `shouldBe` Just jaMessages.noticeOtherTabUpdated
            fmap (.persistence) sEditedSticky.statusNotice `shouldBe` Just NoticeSticky
            -- 5. Switching from auto-dismiss to sticky cancels the auto-dismiss timer
            let sAutoAgain :: ClientState
                sAutoAgain = setAutoDismissNotice jaMessages.noticeSaved sEdited
            writeIORef timerLogRef []
            (sSwitchedSticky, _) <- runUpdateStep env (TabDocReloaded sAutoAgain.authSessionSeq doc.id False (Right doc)) sAutoAgain
            fmap (.persistence) sSwitchedSticky.statusNotice `shouldBe` Just NoticeSticky
            readIORef timerLogRef `shouldReturn` ["cancel"]
            -- 6. DismissNotice closes sticky toast without redundant cancel
            writeIORef timerLogRef []
            (sDismissed, _) <- runUpdateStep env DismissNotice sSwitchedSticky
            sDismissed.statusNotice `shouldBe` Nothing
            readIORef timerLogRef `shouldReturn` []
            -- 7. Auto -> Auto overwrite restarts timer with incremented seq, and NoticeAutoDismissExpired clears matching seq only
            writeIORef timerLogRef []
            let stOverBase :: ClientState
                stOverBase = sDismissed { savingDocument = Just (doc.id, draftFromDocument doc) }
            (sAuto1, _) <- runUpdateStep env (DocumentSaved stOverBase.authSessionSeq doc.id (Right doc)) stOverBase
            let autoSeq1 :: Int
                autoSeq1 = sAuto1.noticeSeqCounter
            (sAuto2, _) <- runUpdateStep env (DocumentRestored sAuto1.authSessionSeq doc.id (Right doc)) sAuto1
            let autoSeq2 :: Int
                autoSeq2 = sAuto2.noticeSeqCounter
            autoSeq2 `shouldBe` autoSeq1 + 1
            readIORef timerLogRef `shouldReturn`
                [ "start:" <> Txt.pack (show autoSeq1) <> ":" <> Txt.pack (show defaultNoticeAutoDismissMs)
                , "start:" <> Txt.pack (show autoSeq2) <> ":" <> Txt.pack (show defaultNoticeAutoDismissMs)
                ]
            writeIORef timerLogRef []
            (sAfterStaleExpire, _) <- runUpdateStep env (NoticeAutoDismissExpired autoSeq1) sAuto2
            statusNoticeMessage sAfterStaleExpire `shouldBe` Just jaMessages.noticeRestored
            (sAfterMatchExpire, _) <- runUpdateStep env (NoticeAutoDismissExpired autoSeq2) sAfterStaleExpire
            sAfterMatchExpire.statusNotice `shouldBe` Nothing
            readIORef timerLogRef `shouldReturn` ["cancel"]
            -- 8. Sticky notices survive applyDocumentLoaded (e.g. offline boot auto-open) while auto-dismiss notices clear
            let stWithSticky :: ClientState
                stWithSticky = (setStickyNotice jaMessages.noticeOfflineAuthRestored authBase)
                    { openingDocumentId = Just doc.id
                    }
                stLoadedSticky :: ClientState
                stLoadedSticky = applyDocumentLoaded jaMessages doc.id (Right doc) stWithSticky
            statusNoticeMessage stLoadedSticky `shouldBe` Just jaMessages.noticeOfflineAuthRestored
            fmap (.persistence) stLoadedSticky.statusNotice `shouldBe` Just NoticeSticky
            let stWithAuto :: ClientState
                stWithAuto = (setAutoDismissNotice jaMessages.noticeSaved authBase)
                    { openingDocumentId = Just doc.id
                    }
                stLoadedAuto :: ClientState
                stLoadedAuto = applyDocumentLoaded jaMessages doc.id (Right doc) stWithAuto
            stLoadedAuto.statusNotice `shouldBe` Nothing

        it "classifies partial-failure bulk operations and attention notices as sticky while clean operations remain auto-dismiss" $ do
            doc <- mkSampleDocument "doc-m36-cls" "分類テスト"
            (env, _, _, _, _, _) <- mkFullMockClientEnv (\ _ -> pure (Left "unused")) (pure (Right [])) (pure FilePickCancelled)
            authBase <- mkAuthenticatedState
            -- Clean bulk trash restore -> auto-dismiss
            (sBulkClean, _) <- runUpdateStep env (BulkRestoreAllTrashFinished authBase.authSessionSeq (Right ([doc.id], 0))) authBase
            fmap (.persistence) sBulkClean.statusNotice `shouldBe` Just NoticeAutoDismiss
            -- Partial failure bulk trash restore -> sticky
            (sBulkPartial, _) <- runUpdateStep env (BulkRestoreAllTrashFinished authBase.authSessionSeq (Right ([doc.id], 2))) authBase
            fmap (.persistence) sBulkPartial.statusNotice `shouldBe` Just NoticeSticky
            -- Clean multi-import -> auto-dismiss
            (sImpClean, _) <- runUpdateStep env (MultiImportFinished authBase.authSessionSeq (Right ([doc], 0, Nothing))) authBase
            fmap (.persistence) sImpClean.statusNotice `shouldBe` Just NoticeAutoDismiss
            -- Partial failure multi-import -> sticky
            (sImpPartial, _) <- runUpdateStep env (MultiImportFinished authBase.authSessionSeq (Right ([doc], 1, Just "too large"))) authBase
            fmap (.persistence) sImpPartial.statusNotice `shouldBe` Just NoticeSticky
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
            (sOfflineBoot, _) <- runUpdateStep env (OfflineAuthProfileLoaded checkingSt.authSessionSeq sampleLaterUtcTime (Right (Just cachedProf))) checkingSt
            statusNoticeMessage sOfflineBoot `shouldBe` Just jaMessages.noticeOfflineAuthRestored
            fmap (.persistence) sOfflineBoot.statusNotice `shouldBe` Just NoticeSticky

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

    describe "M38 version info modal, client/server comparison, and SW diagnostics" $ do
        it "decodes client build info, SW status, and SW update check JSON payloads safely" $ do
            decodeClientBuildInfoJson "{\"commit\":\" 942e559 \",\"commitDate\":\"2026-12-04T12:15:56+09:00\",\"builtAt\":\"2026-12-04T03:20:00Z\",\"cacheVersion\":\"abc123def456\",\"deployedAt\":\"  \"}"
                `shouldBe` ClientBuildInfo
                    { commit       = Just "942e559"
                    , commitDate   = Just "2026-12-04T12:15:56+09:00"
                    , builtAt      = Just "2026-12-04T03:20:00Z"
                    , cacheVersion = Just "abc123def456"
                    , deployedAt   = Nothing
                    }
            decodeClientBuildInfoJson "not-json" `shouldBe` emptyClientBuildInfo

            decodeServiceWorkerStatusJson "{\"supported\":true,\"registered\":true,\"scope\":\"https://example.com/editor/\",\"hasController\":true,\"hasWaitingUpdate\":true,\"hasInstallingUpdate\":false,\"cacheNames\":[\"tamatsuzura-shell-abc123\"]}"
                `shouldBe` ServiceWorkerStatus
                    { supported           = True
                    , registered          = True
                    , scope               = Just "https://example.com/editor/"
                    , hasController       = True
                    , hasWaitingUpdate    = True
                    , hasInstallingUpdate = False
                    , cacheNames          = ["tamatsuzura-shell-abc123"]
                    }
            decodeServiceWorkerStatusJson "broken" `shouldBe` emptyServiceWorkerStatus

            let decodedUpd :: SwUpdateCheckResult
                decodedUpd = decodeSwUpdateCheckResultJson "{\"outcome\":\"error\",\"detail\":\"SecurityError: scope denied\",\"status\":{\"supported\":true,\"registered\":true,\"scope\":\"https://example.com/editor/\",\"hasController\":true,\"hasWaitingUpdate\":false,\"hasInstallingUpdate\":false,\"cacheNames\":[]}}"
            decodedUpd.outcome `shouldBe` SwUpdateFailed "SecurityError: scope denied"
            decodedUpd.status.registered `shouldBe` True
            (decodeSwUpdateCheckResultJson "{\"outcome\":\"up_to_date\"}").outcome `shouldBe` SwUpdateUpToDate
            (decodeSwUpdateCheckResultJson "{\"outcome\":\"update_available\"}").outcome `shouldBe` SwUpdateAvailable
            (decodeSwUpdateCheckResultJson "{\"outcome\":\"offline\"}").outcome `shouldBe` SwUpdateOffline
            (decodeSwUpdateCheckResultJson "{\"outcome\":\"not_registered\"}").outcome `shouldBe` SwUpdateNotRegistered
            (decodeSwUpdateCheckResultJson "{\"outcome\":\"unsupported\"}").outcome `shouldBe` SwUpdateUnsupported

        it "compares client and server versions and formats ISO 8601 timestamps into local timezone" $ do
            let mkCli :: Maybe Text -> Maybe Text -> ClientBuildInfo
                mkCli mCommit mDeploy = ClientBuildInfo
                    { commit       = mCommit
                    , commitDate   = Just "2026-12-04T12:15:56+09:00"
                    , builtAt      = Just "2026-12-04T03:20:00Z"
                    , cacheVersion = Just "abc123def456"
                    , deployedAt   = mDeploy
                    }
                mkSrv :: Maybe Text -> Maybe Text -> SystemVersionInfo
                mkSrv mCommit mDeploy = SystemVersionInfo
                    { commit     = mCommit
                    , commitDate = Just "2026-12-04T12:15:56+09:00"
                    , builtAt    = Just "2026-12-04T03:20:00Z"
                    , deployedAt = mDeploy
                    }
                cli :: ClientBuildInfo
                cli = mkCli (Just "942e559") (Just "2026-12-04T03:25:00Z")
                srvSame :: SystemVersionInfo
                srvSame = mkSrv (Just "942e559") (Just "2026-12-04T03:25:00Z")
            compareClientAndServerVersion cli srvSame `shouldBe` VersionMatch
            compareClientAndServerVersion cli (mkSrv (Just "deadbee") (Just "2026-12-04T03:25:00Z")) `shouldBe` VersionMismatchCommit
            compareClientAndServerVersion cli (mkSrv (Just "942e559") (Just "2026-12-04T04:00:00Z")) `shouldBe` VersionMismatchDeploy
            compareClientAndServerVersion cli (mkSrv (Just "deadbee") (Just "2026-12-04T04:00:00Z")) `shouldBe` VersionMismatchBoth
            compareClientAndServerVersion emptyClientBuildInfo emptySystemVersionInfo `shouldBe` VersionNotComparable
            compareClientAndServerVersion (mkCli (Just "unknown") Nothing) (mkSrv (Just "942e559") Nothing)
                `shouldBe` VersionNotComparable

            formatIsoTimestampLocal 540 "2026-12-04T03:25:00Z" `shouldBe` "2026-12-04 12:25:00"
            formatIsoTimestampLocal 540 "2026-12-04T12:15:56+09:00" `shouldBe` "2026-12-04 12:15:56"
            formatIsoTimestampLocal 0 "not-a-timestamp" `shouldBe` "not-a-timestamp"

        it "opens version modal while unauthenticated or offline without calling /api/system/version and renders modal HTML" $ do
            let sampleBuild :: ClientBuildInfo
                sampleBuild = ClientBuildInfo
                    { commit       = Just "942e559"
                    , commitDate   = Just "2026-12-04T12:15:56+09:00"
                    , builtAt      = Just "2026-12-04T03:20:00Z"
                    , cacheVersion = Just "abc123def456"
                    , deployedAt   = Just "2026-12-04T03:25:00Z"
                    }
                sampleSw :: ServiceWorkerStatus
                sampleSw = ServiceWorkerStatus
                    { supported           = True
                    , registered          = True
                    , scope               = Just "https://example.com/editor/"
                    , hasController       = True
                    , hasWaitingUpdate    = False
                    , hasInstallingUpdate = False
                    , cacheNames          = ["tamatsuzura-shell-abc123def456"]
                    }
            (baseEnv, reqRef, _) <- mkMockClientEnv (\ _ -> pure (Left "must not call server"))
            let env :: ClientEnv
                env = baseEnv
                    { diagnostics = SystemDiagnosticsClient
                        { readClientBuildInfo      = pure sampleBuild
                        , readServiceWorkerStatus  = pure sampleSw
                        , checkServiceWorkerUpdate = pure SwUpdateCheckResult { outcome = SwUpdateUpToDate, status = sampleSw }
                        }
                    }
                unauthSt :: ClientState
                unauthSt = (initialClientState bundledExtensions)
                    { authState           = AuthUnauthenticated emptyAuthFormState
                    , displaySettingsOpen = True
                    , tzOffsetMinutes     = 540
                    }
            -- Display settings bar exposes the version info trigger button even before login
            let barHtml :: Text
                barHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () unauthSt (viewClient jaMessages unauthSt)))
            barHtml `shouldSatisfy` Txt.isInfixOf jaMessages.versionUi.actionOpenVersionInfo

            (sOpened, effOpen) <- runUpdateStep env OpenVersionInfoModal unauthSt
            sOpened.versionInfo.modalOpen `shouldBe` True
            sOpened.versionInfo.serverState `shouldBe` ServerVersionUnauthenticated
            sAfterDiag <- foldM (\ acc act -> fst <$> runUpdateStep env act acc) sOpened effOpen
            readIORef reqRef >>= (`shouldBe` [])
            sAfterDiag.versionInfo.clientBuildInfo `shouldBe` sampleBuild
            sAfterDiag.versionInfo.swStatus `shouldBe` sampleSw

            let modalHtml :: Text
                modalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sAfterDiag (viewClient jaMessages sAfterDiag)))
            modalHtml `shouldSatisfy` Txt.isInfixOf "tt-version-modal"
            modalHtml `shouldSatisfy` Txt.isInfixOf "942e559"
            modalHtml `shouldSatisfy` Txt.isInfixOf "abc123def456"
            modalHtml `shouldSatisfy` Txt.isInfixOf "2026-12-04 12:25:00"
            modalHtml `shouldSatisfy` Txt.isInfixOf "https://example.com/editor/"
            modalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.versionUi.versionServerUnauthenticated
            modalHtml `shouldSatisfy` Txt.isInfixOf "data-modal-close=\"true\""

            -- Offline authenticated state sets ServerVersionOffline without hitting network
            authSt <- mkAuthenticatedState
            let offlineSt :: ClientState
                offlineSt = authSt { networkStatus = NetworkOffline }
            (sOff, effOff) <- runUpdateStep env OpenVersionInfoModal offlineSt
            sOff.versionInfo.serverState `shouldBe` ServerVersionOffline
            foldM_ (\ acc act -> fst <$> runUpdateStep env act acc) sOff effOff
            readIORef reqRef >>= (`shouldBe` [])

        it "fetches authenticated GET /api/system/version, renders mismatch warning, handles manual SW update check, and ignores stale responses after close" $ do
            let cliBuild :: ClientBuildInfo
                cliBuild = ClientBuildInfo
                    { commit       = Just "old1111"
                    , commitDate   = Just "2026-12-01T00:00:00Z"
                    , builtAt      = Just "2026-12-01T00:05:00Z"
                    , cacheVersion = Just "oldcache1234"
                    , deployedAt   = Just "2026-12-01T00:10:00Z"
                    }
                srvInfo :: SystemVersionInfo
                srvInfo = SystemVersionInfo
                    { commit     = Just "new9999"
                    , commitDate = Just "2026-12-04T12:15:56+09:00"
                    , builtAt    = Just "2026-12-04T03:20:00Z"
                    , deployedAt = Just "2026-12-04T03:25:00Z"
                    }
                swBefore :: ServiceWorkerStatus
                swBefore = ServiceWorkerStatus
                    { supported           = True
                    , registered          = True
                    , scope               = Just "https://example.com/"
                    , hasController       = True
                    , hasWaitingUpdate    = False
                    , hasInstallingUpdate = False
                    , cacheNames          = ["tamatsuzura-shell-oldcache1234"]
                    }
                swAfter :: ServiceWorkerStatus
                swAfter = swBefore { hasWaitingUpdate = True }
            (baseEnv, reqRef, _) <- mkMockClientEnv $ \ req ->
                if req.url == "/api/system/version" && req.method == MethodGet
                    then pure (Right (mkHttpResponse 200 (encodeStrict srvInfo)))
                    else pure (Left ("unexpected request: " <> req.url))
            let env :: ClientEnv
                env = baseEnv
                    { diagnostics = SystemDiagnosticsClient
                        { readClientBuildInfo      = pure cliBuild
                        , readServiceWorkerStatus  = pure swBefore
                        , checkServiceWorkerUpdate = pure SwUpdateCheckResult { outcome = SwUpdateAvailable, status = swAfter }
                        }
                    }
            authSt <- mkAuthenticatedState
            (sOpen, effOpen) <- runUpdateStep env OpenVersionInfoModal authSt
            sOpen.versionInfo.serverState `shouldBe` ServerVersionLoading
            sLoaded <- foldM (\ acc act -> fst <$> runUpdateStep env act acc) sOpen effOpen
            reqs <- readIORef reqRef
            map (.url) reqs `shouldBe` ["/api/system/version"]
            sLoaded.versionInfo.serverState `shouldBe` ServerVersionLoaded srvInfo

            let mismatchHtml :: Text
                mismatchHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sLoaded (viewClient jaMessages sLoaded)))
            mismatchHtml `shouldSatisfy` Txt.isInfixOf "tt-version-status-mismatch"
            mismatchHtml `shouldSatisfy` Txt.isInfixOf jaMessages.versionUi.versionMismatchBothWarn
            mismatchHtml `shouldSatisfy` Txt.isInfixOf "new9999"

            -- Manual SW update check transitions isCheckingSw and updates status + outcome
            (sChecking, effCheck) <- runUpdateStep env TriggerSwUpdateCheck sLoaded
            sChecking.versionInfo.isCheckingSw `shouldBe` True
            sChecked <- foldM (\ acc act -> fst <$> runUpdateStep env act acc) sChecking effCheck
            sChecked.versionInfo.isCheckingSw `shouldBe` False
            sChecked.versionInfo.swStatus `shouldBe` swAfter
            sChecked.versionInfo.swCheckOutcome `shouldBe` Just SwUpdateAvailable
            let checkedHtml :: Text
                checkedHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sChecked (viewClient jaMessages sChecked)))
            checkedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.versionUi.versionSwCheckUpdateAvailable

            -- Closing modal increments fetchSeq so stale async responses are ignored
            let staleSeq :: Int
                staleSeq = sChecked.versionInfo.fetchSeq
            (sClosed, _) <- runUpdateStep env CloseVersionInfoModal sChecked
            sClosed.versionInfo.modalOpen `shouldBe` False
            (sAfterStale, _) <- runUpdateStep env (ServerVersionLoadedResult sClosed.authSessionSeq staleSeq (Left (ClientNetworkError "late"))) sClosed
            sAfterStale.versionInfo.serverState `shouldBe` ServerVersionLoaded srvInfo

            -- Auth mismatch on /api/system/version resets workspace safely
            (sOpen2, _) <- runUpdateStep env OpenVersionInfoModal authSt
            (sReset, _) <- runUpdateStep env (ServerVersionLoadedResult sOpen2.authSessionSeq sOpen2.versionInfo.fetchSeq (Left (ClientAuthMismatch "other-user"))) sOpen2
            case sReset.authState of
                AuthUnauthenticated{} -> pure ()
                other                 -> expectationFailure ("Expected workspace reset on auth mismatch, got: " <> show other)
            sReset.versionInfo.modalOpen `shouldBe` False

            -- buildGetSystemVersionRequest & fetchSystemVersion unit check
            let reqSpec :: HttpRequest
                reqSpec = buildGetSystemVersionRequest (mkApiBaseUrl "/editor")
            reqSpec.method `shouldBe` MethodGet
            reqSpec.url `shouldBe` "/editor/api/system/version"
            resDirect <- fetchSystemVersion env.apiClient
            resDirect `shouldBe` Right srvInfo

        it "handles RefreshVersionInfo, 401/error responses, AuthOfflineCached, workspace resets, modal blocking/auto-focus, and SW status race protection" $ do
            doc <- mkSampleDocument "doc-m38-focus" "フォーカス確認"
            authBase <- mkAuthenticatedState
            let docSt :: ClientState
                docSt = applyDocumentCreated jaMessages (Right doc) authBase
            shouldAutoFocusEditorOnOpen docSt `shouldBe` True

            let swInit :: ServiceWorkerStatus
                swInit = ServiceWorkerStatus
                    { supported           = True
                    , registered          = True
                    , scope               = Just "https://example.com/"
                    , hasController       = True
                    , hasWaitingUpdate    = False
                    , hasInstallingUpdate = False
                    , cacheNames          = ["tamatsuzura-shell-v1"]
                    }
                swNewer :: ServiceWorkerStatus
                swNewer = swInit { hasWaitingUpdate = True }
            (baseEnv, reqRef, _) <- mkMockClientEnv $ \ req ->
                if req.url == "/api/system/version"
                    then pure (Right (mkHttpResponse 500 (encodeStrict (ApiError ErrInternalServer "internal failure" Nothing))))
                    else pure (Left "unexpected")
            let env :: ClientEnv
                env = baseEnv
                    { diagnostics = SystemDiagnosticsClient
                        { readClientBuildInfo      = pure emptyClientBuildInfo
                        , readServiceWorkerStatus  = pure swInit
                        , checkServiceWorkerUpdate = pure SwUpdateCheckResult { outcome = SwUpdateAvailable, status = swNewer }
                        }
                    }

            -- Opening version modal suppresses editor auto-focus and blocks conflicting modals
            (sOpen, effOpen) <- runUpdateStep env OpenVersionInfoModal docSt
            shouldAutoFocusEditorOnOpen sOpen `shouldBe` False
            (sBlockedShortcut, _) <- runUpdateStep env ToggleShortcutsModal sOpen
            sBlockedShortcut.shortcutsModalOpen `shouldBe` False

            -- Server error renders ServerVersionError cleanly
            sErr <- foldM (\ acc act -> fst <$> runUpdateStep env act acc) sOpen effOpen
            case sErr.versionInfo.serverState of
                ServerVersionError _ -> pure ()
                other                -> expectationFailure ("Expected ServerVersionError, got: " <> show other)
            let errHtml :: Text
                errHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sErr (viewClient jaMessages sErr)))
            errHtml `shouldSatisfy` Txt.isInfixOf jaMessages.versionUi.versionServerErrorPrefix

            -- RefreshVersionInfo bumps fetchSeq and re-triggers /api/system/version
            let prevSeq :: Int
                prevSeq = sErr.versionInfo.fetchSeq
            (sRefreshed, effRef) <- runUpdateStep env RefreshVersionInfo sErr
            sRefreshed.versionInfo.fetchSeq `shouldBe` prevSeq + 1
            sRefreshed.versionInfo.serverState `shouldBe` ServerVersionLoading
            -- Late diagnostic result after manual SW check completes must not overwrite newer swStatus
            (sChecking, effCheck) <- runUpdateStep env TriggerSwUpdateCheck sRefreshed
            sChecked <- foldM (\ acc act -> fst <$> runUpdateStep env act acc) sChecking effCheck
            sChecked.versionInfo.swStatus.hasWaitingUpdate `shouldBe` True
            (sAfterLateDiag, _) <- runUpdateStep env (VersionDiagnosticsLoaded sChecked.versionInfo.fetchSeq emptyClientBuildInfo swInit) sChecked
            sAfterLateDiag.versionInfo.swStatus.hasWaitingUpdate `shouldBe` True
            foldM_ (\ acc act -> fst <$> runUpdateStep env act acc) sRefreshed effRef

            -- HTTP 401 on /api/system/version resets workspace to unauthenticated and closes modal
            (s401, _) <- runUpdateStep env
                (ServerVersionLoadedResult sOpen.authSessionSeq sOpen.versionInfo.fetchSeq (Left (ClientApiError 401 (ApiError ErrUnauthorized "expired" Nothing))))
                sOpen
            case s401.authState of
                AuthUnauthenticated{} -> pure ()
                other                 -> expectationFailure ("Expected unauthenticated after 401, got: " <> show other)
            s401.versionInfo.modalOpen `shouldBe` False

            -- AuthOfflineCached opens modal without calling /api/system/version and workspace resets close modal
            userProf <- case currentUserProfile authBase of
                Just p  -> pure p
                Nothing -> fail "Expected authenticated user profile"
            let sOfflineReset :: ClientState
                sOfflineReset = resetWorkspaceForOfflineCached userProf Nothing sOpen
            sOfflineReset.versionInfo.modalOpen `shouldBe` False
            writeIORef reqRef []
            (sOffModal, effOffModal) <- runUpdateStep env OpenVersionInfoModal sOfflineReset
            sOffModal.versionInfo.serverState `shouldBe` ServerVersionOffline
            foldM_ (\ acc act -> fst <$> runUpdateStep env act acc) sOffModal effOffModal
            readIORef reqRef >>= (`shouldBe` [])

            -- AuthSessionChecked (resetWorkspaceForAuthenticated) closes open version modal cleanly
            authSess <- case currentAuthSession authBase of
                Just sess -> pure sess
                Nothing   -> fail "Expected authenticated session"
            let sAuthReset :: ClientState
                sAuthReset = applyAuthSessionChecked jaMessages sOffModal.authSessionSeq (Right authSess) sOffModal
            sAuthReset.versionInfo.modalOpen `shouldBe` False

    describe "M39 Phase 1: Document list compact filter collapse state and view rendering" $ do
        it "computes isListFiltersExpanded from layout density, viewport width, and session override" $ do
            stBase <- mkAuthenticatedState
            let stAutoWide :: ClientState
                stAutoWide = stBase
                    { displaySettings   = defaultDisplaySettings { layoutDensity = DensityAuto }
                    , isNarrowViewport  = False
                    , isCompactViewport = False
                    }
                stAutoTablet :: ClientState
                stAutoTablet = stAutoWide
                    { isNarrowViewport  = True
                    , isCompactViewport = False
                    }
                stAutoCompact :: ClientState
                stAutoCompact = stAutoWide
                    { isNarrowViewport  = True
                    , isCompactViewport = True
                    }
                stCompactNarrow :: ClientState
                stCompactNarrow = stAutoWide
                    { displaySettings   = defaultDisplaySettings { layoutDensity = DensityCompact }
                    , isNarrowViewport  = True
                    , isCompactViewport = False
                    }
                stCompactWide :: ClientState
                stCompactWide = stAutoWide
                    { displaySettings   = defaultDisplaySettings { layoutDensity = DensityCompact }
                    , isNarrowViewport  = False
                    , isCompactViewport = False
                    }
                stStandardCompact :: ClientState
                stStandardCompact = stAutoCompact
                    { displaySettings = defaultDisplaySettings { layoutDensity = DensityStandard }
                    }

            isListFiltersExpanded stAutoWide        `shouldBe` True
            isListFiltersExpanded stAutoTablet      `shouldBe` True
            isListFiltersExpanded stAutoCompact     `shouldBe` False
            isListFiltersExpanded stCompactNarrow   `shouldBe` False
            isListFiltersExpanded stCompactWide     `shouldBe` True
            isListFiltersExpanded stStandardCompact `shouldBe` True

            (env, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
                (pure (Right []))
                (pure FilePickCancelled)

            -- ToggleListFilters expands and collapses in narrow compact mode
            (stExpanded, _) <- runUpdateStep env ToggleListFilters stAutoCompact
            stExpanded.listFiltersExpandedOverride `shouldBe` Just True
            isListFiltersExpanded stExpanded `shouldBe` True

            (stCollapsed, _) <- runUpdateStep env ToggleListFilters stExpanded
            stCollapsed.listFiltersExpandedOverride `shouldBe` Just False
            isListFiltersExpanded stCollapsed `shouldBe` False

            -- SetLayoutDensity resets session override cleanly
            (stStandard, _) <- runUpdateStep env (SetLayoutDensity DensityStandard) stExpanded
            stStandard.listFiltersExpandedOverride `shouldBe` Nothing
            isListFiltersExpanded stStandard `shouldBe` True

            -- Workspace resets clear listFiltersExpandedOverride
            let stUnauth :: ClientState
                stUnauth = resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing stExpanded
            stUnauth.listFiltersExpandedOverride `shouldBe` Nothing
            userProf <- case currentUserProfile stBase of
                Just p  -> pure p
                Nothing -> fail "Expected authenticated user profile"
            let stOffReset :: ClientState
                stOffReset = resetWorkspaceForOfflineCached userProf Nothing stExpanded
            stOffReset.listFiltersExpandedOverride `shouldBe` Nothing
            authSess <- case currentAuthSession stBase of
                Just s  -> pure s
                Nothing -> fail "Expected authenticated session"
            let stAuthReset :: ClientState
                stAuthReset = applyAuthSessionChecked jaMessages stExpanded.authSessionSeq (Right authSess) stExpanded
            stAuthReset.listFiltersExpandedOverride `shouldBe` Nothing

        it "counts active detail filters (folder, tag, non-default sort) independently of searchInput" $ do
            fp  <- expectRight (mkFolderPath "work/notes")
            tag <- expectRight (mkTag "memo")
            let fltDefault :: FilterState
                fltDefault = defaultFilterState
                fltSearchOnly :: FilterState
                fltSearchOnly = fltDefault { searchInput = "議事録" }
                fltFolderOnly :: FilterState
                fltFolderOnly = fltDefault { selectedFolder = Just fp }
                fltTagOnly :: FilterState
                fltTagOnly = fltDefault { selectedTag = Just tag }
                fltSortOnly :: FilterState
                fltSortOnly = fltDefault { sortOrder = SortTitleAsc }
                fltAll :: FilterState
                fltAll = fltDefault
                    { selectedFolder = Just fp
                    , selectedTag    = Just tag
                    , sortOrder      = SortCreatedDesc
                    }

            activeDetailFilterCount fltDefault    `shouldBe` 0
            activeDetailFilterCount fltSearchOnly `shouldBe` 0
            activeDetailFilterCount fltFolderOnly `shouldBe` 1
            activeDetailFilterCount fltTagOnly    `shouldBe` 1
            activeDetailFilterCount fltSortOnly   `shouldBe` 1
            activeDetailFilterCount fltAll        `shouldBe` 3

        it "renders collapsible filter toggle, active count badge, and preserves M34 deep-links in viewClient" $ do
            stBase <- mkAuthenticatedState
            doc    <- mkSampleDocument "doc-m39-1" "一覧コンパクト文書"
            fp     <- expectRight (mkFolderPath "work")
            let stNarrowCompact :: ClientState
                stNarrowCompact = stBase
                    { displaySettings   = defaultDisplaySettings { layoutDensity = DensityAuto }
                    , isNarrowViewport  = True
                    , isCompactViewport = True
                    , documentSummaries = [toDocumentSummary doc]
                    , totalDocuments    = 1
                    }
                htmlCollapsed :: Text
                htmlCollapsed = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stNarrowCompact (viewClient jaMessages stNarrowCompact)))

            htmlCollapsed `shouldSatisfy` Txt.isInfixOf "tt-filters tt-filters-collapsed"
            htmlCollapsed `shouldSatisfy` Txt.isInfixOf "tt-filter-toggle-btn"
            htmlCollapsed `shouldSatisfy` Txt.isInfixOf "aria-expanded=\"false\""
            htmlCollapsed `shouldSatisfy` Txt.isInfixOf "aria-controls=\"tt-list-filter-details\""
            htmlCollapsed `shouldSatisfy` Txt.isInfixOf "id=\"tt-list-filter-details\""
            htmlCollapsed `shouldSatisfy` (not . Txt.isInfixOf "tt-filter-selects")
            htmlCollapsed `shouldSatisfy` (not . Txt.isInfixOf "tt-filter-active-badge")
            htmlCollapsed `shouldSatisfy` Txt.isInfixOf "<a href=\"/documents/doc-m39-1\" class=\"tt-doc-select-btn\" draggable=\"false\" >"

            let stFilteredCollapsed :: ClientState
                stFilteredCollapsed = stNarrowCompact
                    { filterState = defaultFilterState
                        { selectedFolder = Just fp
                        , sortOrder      = SortTitleAsc
                        }
                    }
                htmlFilteredCollapsed :: Text
                htmlFilteredCollapsed = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stFilteredCollapsed (viewClient jaMessages stFilteredCollapsed)))

            htmlFilteredCollapsed `shouldSatisfy` Txt.isInfixOf "tt-filter-toggle-active"
            htmlFilteredCollapsed `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-filter-active-badge\">2</span>"
            htmlFilteredCollapsed `shouldSatisfy` Txt.isInfixOf ("aria-label=\"" <> jaMessages.actionExpandListFiltersAria <> "（2" <> jaMessages.filterActiveCountSuffix <> "）\"")
            htmlFilteredCollapsed `shouldSatisfy` Txt.isInfixOf "tt-filter-subrow"
            htmlFilteredCollapsed `shouldSatisfy` Txt.isInfixOf jaMessages.actionClearFilters

            let stExpanded :: ClientState
                stExpanded = stNarrowCompact { listFiltersExpandedOverride = Just True }
                htmlExpanded :: Text
                htmlExpanded = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stExpanded (viewClient jaMessages stExpanded)))

            htmlExpanded `shouldSatisfy` Txt.isInfixOf "aria-expanded=\"true\""
            htmlExpanded `shouldSatisfy` Txt.isInfixOf ("aria-label=\"" <> jaMessages.actionCollapseListFiltersAria <> "\"")
            htmlExpanded `shouldSatisfy` Txt.isInfixOf "tt-filter-selects"

            let stStandard :: ClientState
                stStandard = stNarrowCompact
                    { displaySettings = defaultDisplaySettings { layoutDensity = DensityStandard }
                    }
                htmlStandard :: Text
                htmlStandard = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stStandard (viewClient jaMessages stStandard)))

            htmlStandard `shouldSatisfy` (not . Txt.isInfixOf "tt-filter-toggle-btn")
            htmlStandard `shouldSatisfy` Txt.isInfixOf "tt-filter-selects"

    describe "M43 Phase 1: Keyboard macro model, slots, shortcuts, EditorBridge codecs, and UserExtensionPrefs persistence" $ do
        it "manages quick and named macro slots with limits, sanitization, and JSON roundtrip" $ do
            let step1 :: MacroStep
                step1 = MacroInsertText "- "
                step2 :: MacroStep
                step2 = MacroEditorCmd "cursorLineDown"
                step3 :: MacroStep
                step3 = MacroMarkdownCmd (MacroInlineFormat "bold")
                step4 :: MacroStep
                step4 = MacroSearchMove True
                step5 :: MacroStep
                step5 = MacroExtensionCmd (ExtensionId "text-transform") (CommandId "to-upper")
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
                    , steps    = [MacroInsertText "ok", MacroExtensionCmd (ExtensionId "ruby-tools") (CommandId "strip-ruby")]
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

            decodeEditorEventJson "{\"type\":\"macroToggleRecordShortcut\"}" `shouldBe` Right EvtMacroToggleRecordShortcut
            decodeEditorEventJson "{\"type\":\"macroPlayOnceShortcut\"}" `shouldBe` Right EvtMacroPlayOnceShortcut
            decodeEditorEventJson "{\"type\":\"macroPlayRepeatShortcut\"}" `shouldBe` Right EvtMacroPlayRepeatShortcut
            decodeEditorEventJson "{\"type\":\"macroOpenManagerShortcut\"}" `shouldBe` Right EvtMacroOpenManagerShortcut
            decodeEditorEventJson "{\"type\":\"macroRecordingState\",\"recordId\":2,\"recording\":true,\"stepCount\":3}"
                `shouldBe` Right (EvtMacroRecordingStateChanged 2 True 3)
            decodeEditorEventJson "{\"type\":\"macroRecorded\",\"recordId\":2,\"slotId\":\"quick\",\"steps\":[{\"type\":\"insertText\",\"text\":\"hi\"},{\"type\":\"editorCmd\",\"command\":\"badCmd\"}],\"truncated\":false}"
                `shouldBe` Right (EvtMacroRecorded 2 quickSlotId [MacroInsertText "hi"] False)
            decodeEditorEventJson "{\"type\":\"macroReplayNeedExtension\",\"replayId\":7,\"extensionId\":\"ruby-tools\",\"commandId\":\"strip-ruby\",\"body\":\"abc\",\"anchor\":1,\"head\":2}"
                `shouldBe` Right (EvtMacroReplayNeedExtension 7 (ExtensionId "ruby-tools") (CommandId "strip-ruby") "abc" 1 2)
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
                prefsWithMacros = UserExtensionPrefs
                    { enabledIds      = Set.singleton (ExtensionId "ruby-tools")
                    , commandParams   = Map.empty
                    , customShortcuts = Map.empty
                    , keyboardMacros  = storeWithSlot
                    , writingGoals    = Map.empty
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
                [ TabEventReceived (TabUserPrefsUpdated uidBob) ]
                authBase
            sOtherIgnored.macroStore `shouldBe` defaultMacroStore
            (sTabSynced, _) <- runActionQueue envWithReload
                [ TabEventReceived (TabUserPrefsUpdated uidAlice) ]
                authBase
            sTabSynced.macroStore `shouldBe` storeWithSlot
            (sLoggedOut, _) <- runActionQueue envWithReload [LoggedOut 1 (Right ())] sTabSynced
            sLoggedOut.macroStore `shouldBe` defaultMacroStore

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
                stEditing = authBase
                    { selectedDocument  = Just (withDocBody (DocumentBody "｜漢字《かんじ》") doc1)
                    , draft             = draftFromDocument (withDocBody (DocumentBody "｜漢字《かんじ》") doc1)
                    , enabledExtensions = Set.fromList [ExtensionId "ruby-tools", ExtensionId "markdown-formatter"]
                    }

            -- 1. ToggleMacroRecording starts recording on active quickSlotId with monotonic recordId
            (stRec1, _) <- runActionQueue env [ToggleMacroRecording] stEditing
            stRec1.macroUiState.macroRecording `shouldBe` True
            stRec1.macroUiState.macroActiveRecordId `shouldBe` Just 1
            stRec1.macroUiState.macroRecordingSlot `shouldBe` Just quickSlotId
            cmdsStart <- readIORef cmdRef
            elem (CmdMacroStartRecording 1 quickSlotId) cmdsStart `shouldBe` True

            -- 2. Running an enabled extension while recording emits CmdMacroAppendStep
            writeIORef cmdRef []
            (stRecExt, _) <- runActionQueue env
                [ RunExtensionCommand (ExtensionId "ruby-tools") (CommandId "strip-ruby") ]
                stRec1
            stRecExt.draft.body `shouldBe` DocumentBody "漢字"
            cmdsExt <- readIORef cmdRef
            elem (CmdMacroAppendStep (MacroExtensionCmd (ExtensionId "ruby-tools") (CommandId "strip-ruby"))) cmdsExt
                `shouldBe` True

            -- 3. Switching to ModePreview auto-sends CmdMacroStopRecording and clears recording flag
            writeIORef cmdRef []
            (stPrev, _) <- runActionQueue env [SetEditorViewMode ModePreview] stRecExt
            stPrev.editorViewMode `shouldBe` ModePreview
            stPrev.macroUiState.macroRecording `shouldBe` False
            cmdsPrev <- readIORef cmdRef
            elem CmdMacroStopRecording cmdsPrev `shouldBe` True

            -- 4. Receiving EvtMacroRecorded with matching recordId persists steps into UserExtensionPrefs
            let recordedSteps :: [MacroStep]
                recordedSteps =
                    [ MacroInsertText "- "
                    , MacroExtensionCmd (ExtensionId "ruby-tools") (CommandId "strip-ruby")
                    , MacroEditorCmd "cursorLineDown"
                    ]
            -- Stale recordId is ignored
            (stStaleRec, _) <- runActionQueue env
                [ EditorEventReceived (EvtMacroRecorded 999 quickSlotId recordedSteps False) ]
                stRecExt
            stStaleRec.macroStore `shouldBe` defaultMacroStore

            (stSaved, _) <- runActionQueue env
                [ EditorEventReceived (EvtMacroRecorded 1 quickSlotId recordedSteps False) ]
                stRecExt
            stSaved.macroUiState.macroRecording `shouldBe` False
            stSaved.macroUiState.macroActiveRecordId `shouldBe` Nothing
            fmap (.steps) (getActiveMacroSlot stSaved.macroStore) `shouldBe` Just recordedSteps
            savedPrefs <- readIORef savedPrefsRef
            length savedPrefs `shouldBe` 1
            case savedPrefs of
                ((u, p) : _) -> do
                    u `shouldBe` uidAlice
                    fmap (.steps) (getActiveMacroSlot p.keyboardMacros) `shouldBe` Just recordedSteps
                [] -> expectationFailure "Expected macroStore persisted"

            -- 5. Cooperative replay: PlayActiveMacroOnce -> EvtMacroReplayNeedExtension -> CmdMacroReplayExtResult -> EvtMacroReplayFinished
            writeIORef cmdRef []
            (stPlaying, _) <- runActionQueue env [PlayActiveMacroOnce] stSaved
            stPlaying.macroUiState.macroActiveReplayId `shouldBe` Just 1
            cmdsPlay <- readIORef cmdRef
            elem (CmdMacroPlay (MacroReplayRequest 1 quickSlotId recordedSteps (MacroPlayCount 1))) cmdsPlay
                `shouldBe` True

            writeIORef cmdRef []
            (stNeedExt, _) <- runActionQueue env
                [ EditorEventReceived (EvtMacroReplayNeedExtension 1 (ExtensionId "ruby-tools") (CommandId "strip-ruby") "｜猫《ねこ》" 0 0) ]
                stPlaying
            cmdsExtRes <- readIORef cmdRef
            elem (CmdMacroReplayExtResult (MacroReplayExtResult 1 True (Just "猫") Nothing Nothing)) cmdsExtRes
                `shouldBe` True

            -- Disabled extension returns ok=False in cooperative replay
            let isExtReplayErr :: EditorCommand -> Bool
                isExtReplayErr (CmdMacroReplayExtResult r) = not r.ok
                isExtReplayErr _                           = False
                stExtDisabled :: ClientState
                stExtDisabled = stNeedExt { enabledExtensions = Set.empty }
            writeIORef cmdRef []
            (_, _) <- runActionQueue env
                [ EditorEventReceived (EvtMacroReplayNeedExtension 1 (ExtensionId "ruby-tools") (CommandId "strip-ruby") "｜猫《ねこ》" 0 0) ]
                stExtDisabled
            cmdsExtErr <- readIORef cmdRef
            any isExtReplayErr cmdsExtErr `shouldBe` True

            -- Markdown-only extension returns ok=False on FormatPlainText document
            (stPlain, _) <- runActionQueue env [UpdateDraftFormat FormatPlainText] stNeedExt
            writeIORef cmdRef []
            (_, _) <- runActionQueue env
                [ EditorEventReceived (EvtMacroReplayNeedExtension 1 (ExtensionId "markdown-formatter") (CommandId "format-markdown") "# h" 0 0) ]
                stPlain
            cmdsPlainErr <- readIORef cmdRef
            any isExtReplayErr cmdsPlainErr `shouldBe` True

            -- Replay finished clears active replay ID and shows appropriate notice
            (stFinished, _) <- runActionQueue env
                [ EditorEventReceived (EvtMacroReplayFinished (MacroReplayFinishedPayload 1 quickSlotId 3 MacroStopReachedEnd True)) ]
                stNeedExt
            stFinished.macroUiState.macroActiveReplayId `shouldBe` Nothing
            statusNoticeMessage stFinished `shouldBe` Just "マクロを 3 回再生し、文書末尾まで完了しました。"

            -- Switching documents while recording emits CmdMacroStopRecording (preserving steps)
            (stRecDoc1, _) <- runActionQueue env [ToggleMacroRecording] stFinished
            writeIORef cmdRef []
            (stDoc2, _) <- runActionQueue env [DocumentLoaded 1 doc2.id (Right doc2)] (stRecDoc1 { openingDocumentId = Just doc2.id })
            fmap (.id) stDoc2.selectedDocument `shouldBe` Just doc2.id
            cmdsDocSwitch <- readIORef cmdRef
            elem CmdMacroStopRecording cmdsDocSwitch `shouldBe` True

            -- Slot management actions (save new, rename, select, repeat modal until_end, delete)
            (stSlotOps, _) <- runActionQueue env
                [ OpenMacroManagerModal
                , UpdateMacroNewSlotName "整形マクロ"
                , SaveActiveMacroAsNewSlot
                , OpenMacroRepeatModal Nothing
                , ToggleMacroRepeatUntilEnd
                , ExecuteMacroRepeat
                ]
                stFinished
            stSlotOps.macroUiState.macroRepeatModalOpen `shouldBe` False
            stSlotOps.macroStore.lastRepeatUntilEnd `shouldBe` True
            length stSlotOps.macroStore.slots `shouldBe` 2
            let namedId :: MacroSlotId
                namedId = stSlotOps.macroStore.activeSlotId
            (stRenamedDel, _) <- runActionQueue env
                [ StartRenameMacroSlot namedId
                , UpdateMacroRenameInput "リネーム後"
                , ConfirmRenameMacroSlot
                ]
                stSlotOps
            fmap (.name) (findMacroSlot namedId stRenamedDel.macroStore) `shouldBe` Just "リネーム後"
            (stDeleted, _) <- runActionQueue env [DeleteMacroSlotAct namedId] stRenamedDel
            stDeleted.macroStore.activeSlotId `shouldBe` quickSlotId
            findMacroSlot namedId stDeleted.macroStore `shouldBe` Nothing

            -- C2 regression: DocumentSoftDeleted stops recording BEFORE CmdResetEditor and never sticks macroRecording=True
            (stRecDel, _) <- runActionQueue env [ToggleMacroRecording] stFinished
            let activeRecIdForDel :: Maybe Int
                activeRecIdForDel = stRecDel.macroUiState.macroActiveRecordId
            writeIORef cmdRef []
            (stSoftDeleted, _) <- runActionQueue env
                [ DocumentSoftDeleted 1 doc1.id (Right (withDocDeletedAt (Just sampleUtcTime) doc1)) ]
                stRecDel
            stSoftDeleted.macroUiState.macroRecording `shouldBe` False
            cmdsAfterDel <- readIORef cmdRef
            case break (== CmdMacroStopRecording) cmdsAfterDel of
                (_, CmdMacroStopRecording : restCmds) ->
                    elem CmdResetEditor restCmds `shouldBe` True
                _ ->
                    expectationFailure ("Expected CmdMacroStopRecording before CmdResetEditor, got: " <> show cmdsAfterDel)

            -- C2 regression: Narrow mobile ReturnToList (clean doc, keeping selectedDocument) stops recording automatically
            let cleanDoc1 :: Document
                cleanDoc1 = withDocBody stRecDel.draft.body doc1
                stNarrowRec :: ClientState
                stNarrowRec = stRecDel
                    { isNarrowViewport = True
                    , mobilePane       = PaneEditor
                    , selectedDocument = Just cleanDoc1
                    , draftBodyDirty   = False
                    , draftMetaDirty   = False
                    }
            writeIORef cmdRef []
            (stReturnedList, _) <- runActionQueue env [ReturnToList] stNarrowRec
            stReturnedList.mobilePane `shouldBe` PaneList
            stReturnedList.macroUiState.macroRecording `shouldBe` False
            cmdsReturn <- readIORef cmdRef
            elem CmdMacroStopRecording cmdsReturn `shouldBe` True

            -- M3 regression: Logout discards recording without CmdMacroStopRecording and ignores delayed EvtMacroRecorded
            writeIORef cmdRef []
            (stLoggedOutRec, _) <- runActionQueue env [LoggedOut 1 (Right ())] stRecDel
            stLoggedOutRec.macroUiState.macroRecording `shouldBe` False
            stLoggedOutRec.macroUiState.macroActiveRecordId `shouldBe` Nothing
            cmdsLogout <- readIORef cmdRef
            elem CmdMacroStopRecording cmdsLogout `shouldBe` False
            elem CmdResetEditor cmdsLogout `shouldBe` True
            case activeRecIdForDel of
                Just oldRecId -> do
                    (stAfterDelayed, _) <- runActionQueue env
                        [ EditorEventReceived (EvtMacroRecorded oldRecId quickSlotId recordedSteps False) ]
                        stLoggedOutRec
                    stAfterDelayed.macroStore `shouldBe` defaultMacroStore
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
                    , MacroExtensionCmd (ExtensionId "ruby-tools") (CommandId "strip-ruby")
                    ]
                storeWithSlots :: MacroStore
                storeWithSlots = case saveMacroAsNewSlot "見出し整形" stepsSample (upsertRecordedMacro quickSlotId "クイックスロット" stepsSample defaultMacroStore) of
                    Right (_, st) -> st
                    Left _        -> defaultMacroStore
                stBase :: ClientState
                stBase = authBase
                    { selectedDocument = Just doc
                    , draft            = draftFromDocument doc
                    , macroStore       = storeWithSlots
                    , toolbarMenuOpen  = True
                    }

            -- 1. Recording indicator in statusbar & toolbar overflow menu macro buttons
            let renderStateHtml :: ClientState -> Text
                renderStateHtml st =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () st (viewClient jaMessages st)))
            (stRec, _) <- runActionQueue baseEnv
                [ ToggleMacroRecording
                , EditorEventReceived (EvtMacroRecordingStateChanged 1 True 4)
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
                stPalette = stBase { commandPaletteOpen = True, commandPaletteQuery = "マクロ" }
                htmlPalette :: Text
                htmlPalette = renderStateHtml stPalette
            htmlPalette `shouldSatisfy` Txt.isInfixOf "マクロ録画開始"
            htmlPalette `shouldSatisfy` Txt.isInfixOf "Ctrl+Alt+Shift+R"
            htmlPalette `shouldSatisfy` Txt.isInfixOf "マクロ管理"

            -- 3. Repeat modal renders count input, until-end checkbox, slot selector, and emits CmdFocusMacroRepeatInput
            writeIORef cmdRef []
            (stRepeatOpen, _) <- runActionQueue baseEnv
                [ OpenMacroRepeatModal Nothing
                , UpdateMacroRepeatCountInput "0"
                , ExecuteMacroRepeat
                ]
                stBase
            cmdsFocus <- readIORef cmdRef
            elem CmdFocusMacroRepeatInput cmdsFocus `shouldBe` True
            stRepeatOpen.macroUiState.macroRepeatModalOpen `shouldBe` True
            let htmlRepeat :: Text
                htmlRepeat = renderStateHtml stRepeatOpen
            htmlRepeat `shouldSatisfy` Txt.isInfixOf "tt-macro-repeat-modal"
            htmlRepeat `shouldSatisfy` Txt.isInfixOf "tt-macro-repeat-count-input"
            htmlRepeat `shouldSatisfy` Txt.isInfixOf "tt-macro-repeat-until-end"
            htmlRepeat `shouldSatisfy` Txt.isInfixOf "末尾（最終行）まで繰り返す"
            htmlRepeat `shouldSatisfy` Txt.isInfixOf "1〜10000"

            -- 4. Slot manager modal renders active badge, step preview chips, and inline rename form
            let namedId :: MacroSlotId
                namedId = storeWithSlots.activeSlotId
            (stManager, _) <- runActionQueue baseEnv
                [ OpenMacroManagerModal
                , StartRenameMacroSlot namedId
                ]
                stBase
            let htmlManager :: Text
                htmlManager = renderStateHtml stManager
            htmlManager `shouldSatisfy` Txt.isInfixOf "tt-macro-manager-modal"
            htmlManager `shouldSatisfy` Txt.isInfixOf "見出し整形"
            htmlManager `shouldSatisfy` Txt.isInfixOf "tt-macro-active-badge"
            htmlManager `shouldSatisfy` Txt.isInfixOf "tt-macro-step-chip"
            htmlManager `shouldSatisfy` Txt.isInfixOf "ext:ruby-tools/strip-ruby"
            htmlManager `shouldSatisfy` Txt.isInfixOf "tt-macro-rename-form"
            htmlManager `shouldSatisfy` Txt.isInfixOf "role=\"group\""

            -- 5. Critical regression: deleting quickSlotId while a named slot exists falls back to named slot in repeat modal
            let storeNamedOnly :: MacroStore
                storeNamedOnly = setActiveMacroSlot quickSlotId (deleteMacroSlot quickSlotId storeWithSlots)
                stNamedOnly :: ClientState
                stNamedOnly = stBase { macroStore = storeNamedOnly }
            (stRepeatFallback, _) <- runActionQueue baseEnv [OpenMacroRepeatModal Nothing] stNamedOnly
            stRepeatFallback.macroUiState.macroRepeatSlotId `shouldBe` namedId
            let htmlFallback :: Text
                htmlFallback = renderStateHtml stRepeatFallback
            htmlFallback `shouldSatisfy` Txt.isInfixOf "見出し整形"
            htmlFallback `shouldSatisfy` (not . Txt.isInfixOf "再生できるマクロ操作が記録されていません。")

            -- 6. Empty store shows empty notices and disables repeat run / save-as-new buttons
            let stEmptyStore :: ClientState
                stEmptyStore = stBase { macroStore = defaultMacroStore }
            (stEmptyRepeat, _) <- runActionQueue baseEnv [OpenMacroRepeatModal Nothing] stEmptyStore
            let htmlEmptyRepeat :: Text
                htmlEmptyRepeat = renderStateHtml stEmptyRepeat
            htmlEmptyRepeat `shouldSatisfy` Txt.isInfixOf "再生できるマクロ操作が記録されていません。"
            (stEmptyMgr, _) <- runActionQueue baseEnv [OpenMacroManagerModal] (stEmptyStore { commandPaletteOpen = True, commandPaletteQuery = "abc" })
            stEmptyMgr.commandPaletteOpen `shouldBe` False
            stEmptyMgr.commandPaletteQuery `shouldBe` ""
            let htmlEmptyMgr :: Text
                htmlEmptyMgr = renderStateHtml stEmptyMgr
            htmlEmptyMgr `shouldSatisfy` Txt.isInfixOf "まだ記録されたマクロはありません。"

            -- 7. Read-only / ModePreview guards and auto-closing repeat modal on document leave
            let stTrashed :: ClientState
                stTrashed = stBase { selectedDocument = Just (withDocDeletedAt (Just sampleUtcTime) doc) }
            (stTrashedRepeat, _) <- runActionQueue baseEnv [OpenMacroRepeatModal Nothing] stTrashed
            stTrashedRepeat.macroUiState.macroRepeatModalOpen `shouldBe` False
            (stLeftDoc, _) <- runActionQueue baseEnv [SetEditorViewMode ModePreview] stRepeatOpen
            stLeftDoc.macroUiState.macroRepeatModalOpen `shouldBe` False

    describe "M44 password visibility toggles" $ do
        it "toggles auth form password fields independently, redacts AuthFormState Show, and auto-resets on mode switch and submit" $ do
            (env, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 401 (encodeStrict (ApiError ErrUnauthorized "bad credentials" Nothing)))))
            let unauthBase :: ClientState
                unauthBase =
                    (initialClientState bundledExtensions)
                        { connectionStatus    = ConnOnline
                        , registrationEnabled = True
                        , authState           = AuthUnauthenticated emptyAuthFormState
                        }

            -- 1. AuthFormState Show redacts raw password and confirmation inputs
            (stTyped, _) <- runActionQueue env
                [ SwitchAuthMode AuthModeRegister
                , UpdateAuthUsername "alice_m44"
                , UpdateAuthPassword "secret-auth-pw-123"
                , UpdateAuthPasswordConfirm "secret-confirm-pw-456"
                ]
                unauthBase
            let shownAuth :: Text
                shownAuth = Txt.pack (show stTyped.authState)
            shownAuth `shouldSatisfy` (not . Txt.isInfixOf "secret-auth-pw-123")
            shownAuth `shouldSatisfy` (not . Txt.isInfixOf "secret-confirm-pw-456")
            shownAuth `shouldSatisfy` Txt.isInfixOf "<redacted>"

            -- 2. Register mode toggles password and confirmation independently; mode switch resets both
            (stRegToggled, _) <- runActionQueue env
                [ ToggleAuthPasswordVisibility
                , ToggleAuthPasswordConfirmVisibility
                ]
                stTyped
            case stRegToggled.authState of
                AuthUnauthenticated form -> do
                    form.showPassword `shouldBe` True
                    form.showPasswordConfirm `shouldBe` True
                other -> expectationFailure ("Expected AuthUnauthenticated, got: " <> show other)

            (stRegOneOff, _) <- runUpdateStep env ToggleAuthPasswordVisibility stRegToggled
            case stRegOneOff.authState of
                AuthUnauthenticated form -> do
                    form.showPassword `shouldBe` False
                    form.showPasswordConfirm `shouldBe` True
                other -> expectationFailure ("Expected AuthUnauthenticated, got: " <> show other)

            (stSwitchedLogin, _) <- runUpdateStep env (SwitchAuthMode AuthModeLogin) stRegToggled
            case stSwitchedLogin.authState of
                AuthUnauthenticated form -> do
                    form.mode `shouldBe` AuthModeLogin
                    form.showPassword `shouldBe` False
                    form.showPasswordConfirm `shouldBe` False
                other -> expectationFailure ("Expected AuthUnauthenticated, got: " <> show other)

            -- 3. In login mode, confirm toggle is ignored; password toggle works and SwitchAuthMode resets it
            (stLoginToggled, _) <- runActionQueue env
                [ ToggleAuthPasswordVisibility
                , ToggleAuthPasswordConfirmVisibility
                ]
                stSwitchedLogin
            case stLoginToggled.authState of
                AuthUnauthenticated form -> do
                    form.showPassword `shouldBe` True
                    form.showPasswordConfirm `shouldBe` False
                other -> expectationFailure ("Expected AuthUnauthenticated, got: " <> show other)

            -- 4. Submitting login resets showPassword immediately and blocks toggles while isSubmitting
            (stSubmitting, _) <- runUpdateStep env SubmitAuthForm stLoginToggled
            case stSubmitting.authState of
                AuthUnauthenticated form -> do
                    form.isSubmitting `shouldBe` True
                    form.showPassword `shouldBe` False
                    form.showPasswordConfirm `shouldBe` False
                other -> expectationFailure ("Expected AuthUnauthenticated, got: " <> show other)

            (stBlockedToggle, _) <- runUpdateStep env ToggleAuthPasswordVisibility stSubmitting
            case stBlockedToggle.authState of
                AuthUnauthenticated form -> form.showPassword `shouldBe` False
                other                    -> expectationFailure ("Expected AuthUnauthenticated, got: " <> show other)

            -- 5. applyAuthSubmitted error keeps visibility flags False even if set before call
            let stManualShow :: ClientState
                stManualShow = unauthBase
                    { authState = AuthUnauthenticated emptyAuthFormState
                        { showPassword        = True
                        , showPasswordConfirm = True
                        }
                    }
                stAfterErr :: ClientState
                stAfterErr = applyAuthSubmitted jaMessages 0 AuthModeLogin (Left (ClientNetworkError "offline")) stManualShow
            case stAfterErr.authState of
                AuthUnauthenticated form -> do
                    form.showPassword `shouldBe` False
                    form.showPasswordConfirm `shouldBe` False
                other -> expectationFailure ("Expected AuthUnauthenticated, got: " <> show other)

            -- 6. applyHealthResult with registrationEnabled=False forces login mode and resets both visibility flags
            let closedHealth :: HealthStatus
                closedHealth = HealthStatus
                    { status              = "ok"
                    , registrationEnabled = False
                    }
                stHealthDisabled :: ClientState
                stHealthDisabled = applyHealthResult jaMessages (Right closedHealth) stRegToggled
            case stHealthDisabled.authState of
                AuthUnauthenticated form -> do
                    form.mode `shouldBe` AuthModeLogin
                    form.passwordConfirmInput `shouldBe` ""
                    form.showPassword `shouldBe` False
                    form.showPasswordConfirm `shouldBe` False
                other -> expectationFailure ("Expected AuthUnauthenticated, got: " <> show other)

            -- 7. SubmitAuthForm in register mode resets both flags (both normal submit and registration-disabled fallback)
            (stRegValid, _) <- runActionQueue env
                [ UpdateAuthPassword "secret-auth-pw-123"
                , UpdateAuthPasswordConfirm "secret-auth-pw-123"
                , ToggleAuthPasswordVisibility
                , ToggleAuthPasswordConfirmVisibility
                ]
                stTyped
            (stRegSubmitting, _) <- runUpdateStep env SubmitAuthForm stRegValid
            case stRegSubmitting.authState of
                AuthUnauthenticated form -> do
                    form.isSubmitting `shouldBe` True
                    form.showPassword `shouldBe` False
                    form.showPasswordConfirm `shouldBe` False
                other -> expectationFailure ("Expected AuthUnauthenticated, got: " <> show other)

            (stRegFallback, _) <- runUpdateStep env SubmitAuthForm
                (stRegValid { connectionStatus = stRegValid.connectionStatus, registrationEnabled = False })
            case stRegFallback.authState of
                AuthUnauthenticated form -> do
                    form.mode `shouldBe` AuthModeLogin
                    form.showPassword `shouldBe` False
                    form.showPasswordConfirm `shouldBe` False
                other -> expectationFailure ("Expected AuthUnauthenticated, got: " <> show other)

        it "toggles all three account settings password fields independently and resets on close, submit, and response" $ do
            authBase <- mkAuthenticatedState
            newSession <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            (envOk, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 (encodeStrict newSession))))
            (envBadCur, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 401 (encodeStrict (ApiError ErrUnauthorized "bad current" (Just "current_password"))))))

            -- 1. Toggles ignored while modal is closed
            (stClosedToggle, _) <- runActionQueue envOk
                [ ToggleCurrentPasswordVisibility
                , ToggleNewPasswordVisibility
                , ToggleNewPasswordConfirmVisibility
                ]
                authBase
            stClosedToggle.accountSettings.showCurrentPassword `shouldBe` False
            stClosedToggle.accountSettings.showNewPassword `shouldBe` False
            stClosedToggle.accountSettings.showNewPasswordConfirm `shouldBe` False

            -- 2. Independent toggling when open
            (stOpen, _) <- runActionQueue envOk
                [ ToggleAccountSettings
                , InputCurrentPassword "cur-pass-123"
                , InputNewPassword "new-pass-456"
                , InputNewPasswordConfirm "new-pass-456"
                , ToggleCurrentPasswordVisibility
                , ToggleNewPasswordConfirmVisibility
                ]
                authBase
            stOpen.accountSettings.showCurrentPassword `shouldBe` True
            stOpen.accountSettings.showNewPassword `shouldBe` False
            stOpen.accountSettings.showNewPasswordConfirm `shouldBe` True

            -- 3. Blocked while busy
            let stBusy :: ClientState
                stBusy = stOpen { accountSettings = stOpen.accountSettings { isSavingProfile = True } }
            (stBusyAfter, _) <- runUpdateStep envOk ToggleNewPasswordVisibility stBusy
            stBusyAfter.accountSettings.showNewPassword `shouldBe` False

            -- 4. Closing modal resets all visibility flags
            (stClosed, _) <- runUpdateStep envOk ToggleAccountSettings stOpen
            stClosed.accountSettings.showCurrentPassword `shouldBe` False
            stClosed.accountSettings.showNewPassword `shouldBe` False
            stClosed.accountSettings.showNewPasswordConfirm `shouldBe` False

            -- 5. SubmitChangePassword resets all flags immediately and PasswordChanged (401 current_password and 200) keeps them False
            (stSubmittingPw, _) <- runUpdateStep envBadCur SubmitChangePassword stOpen
            stSubmittingPw.accountSettings.isChangingPassword `shouldBe` True
            stSubmittingPw.accountSettings.showCurrentPassword `shouldBe` False
            stSubmittingPw.accountSettings.showNewPassword `shouldBe` False
            stSubmittingPw.accountSettings.showNewPasswordConfirm `shouldBe` False

            (stBadCurDone, _) <- runActionQueue envBadCur [SubmitChangePassword] stOpen
            stBadCurDone.accountSettings.showCurrentPassword `shouldBe` False
            stBadCurDone.accountSettings.showNewPassword `shouldBe` False
            stBadCurDone.accountSettings.showNewPasswordConfirm `shouldBe` False

            (stGoodDone, _) <- runActionQueue envOk [SubmitChangePassword] stOpen
            stGoodDone.accountSettings.showCurrentPassword `shouldBe` False
            stGoodDone.accountSettings.showNewPassword `shouldBe` False
            stGoodDone.accountSettings.showNewPasswordConfirm `shouldBe` False

            -- 6. Session expiration resets account settings modal and all visibility flags
            let stSessionExpired :: ClientState
                stSessionExpired = applySessionExpired jaMessages stOpen
            stSessionExpired.accountSettings.accountModalOpen `shouldBe` False
            stSessionExpired.accountSettings.showCurrentPassword `shouldBe` False
            stSessionExpired.accountSettings.showNewPassword `shouldBe` False
            stSessionExpired.accountSettings.showNewPasswordConfirm `shouldBe` False

        it "renders accessible per-field password toggles with safe attributes across auth screen and account modal" $ do
            authBase <- mkAuthenticatedState
            let renderStateHtml :: ClientState -> Text
                renderStateHtml st =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () st (viewClient jaMessages st)))

                regDefault :: ClientState
                regDefault =
                    (initialClientState bundledExtensions)
                        { connectionStatus    = ConnOnline
                        , registrationEnabled = True
                        , authState           = AuthUnauthenticated emptyAuthFormState { mode = AuthModeRegister }
                        }

                regPwShown :: ClientState
                regPwShown =
                    regDefault
                        { authState = AuthUnauthenticated emptyAuthFormState
                            { mode         = AuthModeRegister
                            , showPassword = True
                            }
                        }

                htmlRegDefault :: Text
                htmlRegDefault = renderStateHtml regDefault

                htmlRegPwShown :: Text
                htmlRegPwShown = renderStateHtml regPwShown

            -- Auth screen default: both fields masked, label for/id linked, safe attrs present
            htmlRegDefault `shouldSatisfy` Txt.isInfixOf "for=\"tt-auth-password\""
            htmlRegDefault `shouldSatisfy` Txt.isInfixOf "id=\"tt-auth-password\""
            htmlRegDefault `shouldSatisfy` Txt.isInfixOf "for=\"tt-auth-password-confirm\""
            htmlRegDefault `shouldSatisfy` Txt.isInfixOf "id=\"tt-auth-password-confirm\""
            htmlRegDefault `shouldSatisfy` Txt.isInfixOf "autocapitalize=\"none\""
            htmlRegDefault `shouldSatisfy` Txt.isInfixOf "autocomplete=\"new-password\""
            htmlRegDefault `shouldSatisfy` Txt.isInfixOf "aria-label=\"パスワードを表示\""
            htmlRegDefault `shouldSatisfy` Txt.isInfixOf "aria-label=\"パスワード（確認）を表示\""
            htmlRegDefault `shouldSatisfy` Txt.isInfixOf "aria-pressed=\"false\""
            htmlRegDefault `shouldSatisfy` (not . Txt.isInfixOf "tt-password-toggle-btn-active")

            -- Auth screen with main password shown: main switches to text/active while confirm stays masked
            htmlRegPwShown `shouldSatisfy` Txt.isInfixOf "aria-label=\"パスワードを隠す\""
            htmlRegPwShown `shouldSatisfy` Txt.isInfixOf "aria-pressed=\"true\""
            htmlRegPwShown `shouldSatisfy` Txt.isInfixOf "tt-password-toggle-btn-active"
            htmlRegPwShown `shouldSatisfy` Txt.isInfixOf "aria-label=\"パスワード（確認）を表示\""
            htmlRegPwShown `shouldSatisfy` Txt.isInfixOf "type=\"text\""
            htmlRegPwShown `shouldSatisfy` Txt.isInfixOf "type=\"password\""

            -- Account settings modal: 3 independent fields with distinct ids, labels, and aria-labels
            let accShown :: ClientState
                accShown = authBase
                    { accountSettings = emptyAccountSettingsState
                        { accountModalOpen = True
                        , showNewPassword  = True
                        }
                    }
                htmlAcc :: Text
                htmlAcc = renderStateHtml accShown
            htmlAcc `shouldSatisfy` Txt.isInfixOf "for=\"tt-account-current-password\""
            htmlAcc `shouldSatisfy` Txt.isInfixOf "id=\"tt-account-current-password\""
            htmlAcc `shouldSatisfy` Txt.isInfixOf "for=\"tt-account-new-password\""
            htmlAcc `shouldSatisfy` Txt.isInfixOf "id=\"tt-account-new-password\""
            htmlAcc `shouldSatisfy` Txt.isInfixOf "for=\"tt-account-new-password-confirm\""
            htmlAcc `shouldSatisfy` Txt.isInfixOf "id=\"tt-account-new-password-confirm\""
            htmlAcc `shouldSatisfy` Txt.isInfixOf "autocomplete=\"current-password\""
            htmlAcc `shouldSatisfy` Txt.isInfixOf "autocomplete=\"new-password\""
            htmlAcc `shouldSatisfy` Txt.isInfixOf "aria-label=\"現在のパスワードを表示\""
            htmlAcc `shouldSatisfy` Txt.isInfixOf "aria-label=\"新しいパスワードを隠す\""
            htmlAcc `shouldSatisfy` Txt.isInfixOf "aria-label=\"新しいパスワード（確認）を表示\""
            htmlAcc `shouldSatisfy` Txt.isInfixOf "tt-password-toggle-btn-active"

            -- Submitting state disables the toggle button itself as well as inputs (both auth screen and account modal)
            let assertToggleDisabled :: Text -> Text -> IO ()
                assertToggleDisabled ariaLbl htmlText =
                    case Txt.breakOn ("aria-label=\"" <> ariaLbl <> "\"") htmlText of
                        (_, rest)
                            | Txt.null rest ->
                                expectationFailure ("Expected toggle button with aria-label: " <> Txt.unpack ariaLbl)
                            | otherwise ->
                                let buttonTag :: Text
                                    buttonTag = Txt.takeWhile (/= '>') rest
                                in  buttonTag `shouldSatisfy` Txt.isInfixOf "disabled"

                submittingAuth :: ClientState
                submittingAuth = regDefault
                    { authState = AuthUnauthenticated emptyAuthFormState
                        { mode         = AuthModeLogin
                        , isSubmitting = True
                        }
                    }
                htmlSubmitting :: Text
                htmlSubmitting = renderStateHtml submittingAuth

                busyAcc :: ClientState
                busyAcc = authBase
                    { accountSettings = emptyAccountSettingsState
                        { accountModalOpen   = True
                        , isChangingPassword = True
                        }
                    }
                htmlBusyAcc :: Text
                htmlBusyAcc = renderStateHtml busyAcc
            assertToggleDisabled "パスワードを表示" htmlSubmitting
            assertToggleDisabled "現在のパスワードを表示" htmlBusyAcc
            assertToggleDisabled "新しいパスワードを表示" htmlBusyAcc
            assertToggleDisabled "新しいパスワード（確認）を表示" htmlBusyAcc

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
                            ( renderMarkdownBlocksWithCodeCopy
                                ( Just CodeBlockCopyConfig
                                    { copyLabel     = jaMessages.actionCopyCode
                                    , copyAriaLabel = jaMessages.actionCopyCodeAria
                                    , onCopy        = CopyPreviewCode
                                    }
                                )
                                (parseMarkdown srcMd)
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
                standalone = renderStandaloneHtmlDocument "Test" HtmlBoutenCss (parseMarkdown srcMd)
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
                copyStart = authBase
                    { selectedDocument    = Just doc
                    , draft               = draftFromDocument doc
                    , editorViewMode      = ModePreview
                    , cachedPreviewSource = "stale-source-to-detect-recompute"
                    , cachedPreviewBlocks = sentinelBlocks
                    , lastError           = Just "stale copy error"
                    }
            (stOk, _) <- runActionQueue okEnv [CopyPreviewCode "let x = 1;"] copyStart
            copiedTexts <- readIORef copiedRef
            copiedTexts `shouldBe` ["let x = 1;"]
            fmap (.message) stOk.statusNotice `shouldBe` Just jaMessages.noticeCodeCopied
            stOk.lastError `shouldBe` Nothing
            isCurrentDocumentDirty stOk `shouldBe` False
            stOk.cachedPreviewBlocks `shouldBe` sentinelBlocks

            (stFail, _) <- runActionQueue failEnv [CopyPreviewCode "let x = 1;"] authBase
            stFail.lastError `shouldBe` Just (jaMessages.errCopyFailedPrefix <> "clipboard blocked")

        it "switches bulk trash button and confirmation modal labels when trash search/filter is active" $ do
            doc <- mkSampleDocument "doc-trash-filter" "ゴミ箱文書"
            authBase <- mkAuthenticatedState
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleUtcTime) doc
                trashBase :: ClientState
                trashBase = authBase
                    { filterState       = withFilterStatus StatusTrashed authBase.filterState
                    , documentSummaries = [toDocumentSummary trashedDoc]
                    , totalDocuments    = 1
                    , confirmEmptyTrash = True
                    }
                renderStateHtml :: ClientState -> Text
                renderStateHtml st =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () st (viewClient jaMessages st)))
                unfilteredHtml :: Text
                unfilteredHtml = renderStateHtml trashBase
                filteredHtml :: Text
                filteredHtml = renderStateHtml trashBase
                    { filterState = trashBase.filterState { searchInput = "キーワード" }
                    }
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
                folderFilteredHtml = renderStateHtml trashBase
                    { filterState = trashBase.filterState { selectedFolder = Just fpTrash }
                    }
                tagFilteredHtml :: Text
                tagFilteredHtml = renderStateHtml trashBase
                    { filterState = trashBase.filterState { selectedTag = Just tagTrash }
                    }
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
                previewSt = authBase
                    { selectedDocument = Just bigDoc
                    , draft            = withDraftBody (DocumentBody bigMd) (draftFromDocument bigDoc)
                    , editorViewMode   = ModePreview
                    }
                bigPreviewHtml :: Text
                bigPreviewHtml = renderStateHtml previewSt
            bigPreviewHtml `shouldSatisfy` Txt.isInfixOf "data-preview-expand-all=\"true\""

        it "matches folder and tag metadata in filterCachedDocumentsSorted and filterCachedSummariesSorted" $ do
            uid <- mkSampleUserId "user-offline-search"
            fp <- expectRight (mkFolderPath "Novel/Arc-One")
            tagJp <- expectRight (mkTag "設定資料")
            tagEn <- expectRight (mkTag "DraftTag")
            tagSet <- expectRight (mkTagSet [tagJp, tagEn])
            baseDoc <- mkSampleDocument "doc-meta-search" "無題メモ"
            let docMeta :: Document
                docMeta = Document
                    { id        = baseDoc.id
                    , title     = baseDoc.title
                    , body      = DocumentBody "本文には一致しない文字列"
                    , format    = baseDoc.format
                    , folder    = Just fp
                    , tags      = tagSet
                    , revision  = baseDoc.revision
                    , createdAt = baseDoc.createdAt
                    , updatedAt = baseDoc.updatedAt
                    , deletedAt = baseDoc.deletedAt
                    }
                cached :: CachedDocument
                cached = CachedDocument uid docMeta sampleUtcTime
                cachedSummary :: CachedDocumentSummary
                cachedSummary = toCachedDocumentSummary cached
            map (.id) (filterCachedDocuments uid StatusActive "arc-one" Nothing Nothing True [cached])
                `shouldBe` [docMeta.id]
            map (.id) (filterCachedDocuments uid StatusActive "drafttag" Nothing Nothing True [cached])
                `shouldBe` [docMeta.id]
            map (.id) (filterCachedDocuments uid StatusActive "設定資料" Nothing Nothing True [cached])
                `shouldBe` [docMeta.id]
            map (.id) (filterCachedSummariesSorted uid StatusActive "arc-one" Nothing Nothing True SortUpdatedDesc [cachedSummary])
                `shouldBe` [docMeta.id]
            map (.id) (filterCachedSummariesSorted uid StatusActive "設定資料" Nothing Nothing True SortUpdatedDesc [cachedSummary])
                `shouldBe` [docMeta.id]
            filterCachedSummariesSorted uid StatusActive "nonexistent" Nothing Nothing True SortUpdatedDesc [cachedSummary]
                `shouldBe` []

    describe "M46 Phase 1: Writing statistics, selection counts, goal persistence, and popover UI" $ do
        it "computes Unicode code points, whitespace/ruby/bouten-excluded body counts, 20x20 manuscript pages, and reading time" $ do
            computeWritingStats "" `shouldBe` emptyWritingStats
            computeWritingStats "  \t\n\x3000" `shouldBe` WritingStats
                { totalCodePoints    = 5
                , nonWhitespaceChars = 0
                , netBodyChars       = 0
                , manuscriptLines20  = 0
                , manuscriptPages400 = 0
                , readingTimeMinutes = 0
                }
            -- Surrogate pairs (CJK Ext B 𠀋 and emoji 😀) count as 1 code point each
            computeWritingStats "𠀋😀\r\nあ" `shouldBe` WritingStats
                { totalCodePoints    = 4
                , nonWhitespaceChars = 3
                , netBodyChars       = 3
                , manuscriptLines20  = 2
                , manuscriptPages400 = 1
                , readingTimeMinutes = 1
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
                `shouldBe` Right (EvtCursorMoved (EditorStats 1 4 1 5 0 4 2 2))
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
                prefsWithGoals = UserExtensionPrefs
                    { enabledIds      = Set.empty
                    , commandParams   = Map.empty
                    , customShortcuts = Map.empty
                    , keyboardMacros  = defaultMacroStore
                    , writingGoals    = Map.singleton docIdA 3000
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
                stOpen = (applyDocumentCreated jaMessages (Right fullDoc) authBase)
                    { editorStats = (computeTextStats bodyTxt)
                        { selectionStart     = 0
                        , selectionEnd       = 4
                        , selectedCodePoints = 3
                        }
                    }

            -- Cursor move must NOT trigger WritingStats recomputation when popover is closed and no goal is set
            let sentinelStats :: WritingStats
                sentinelStats = WritingStats 99 99 99 9 9 9
                stWithSentinel :: ClientState
                stWithSentinel = stOpen
                    { cachedWritingStatsSource = "stale-source"
                    , cachedWritingStats       = sentinelStats
                    }
            (stAfterCursor, _) <- runActionQueue env [EditorEventReceived (EvtCursorMoved stOpen.editorStats)] stWithSentinel
            stAfterCursor.cachedWritingStats `shouldBe` sentinelStats

            -- Opening popover lazily computes WritingStats and renders metrics + selection count
            (stPopover, _) <- runActionQueue env [ToggleStatsPopover] stAfterCursor
            stPopover.statsPopoverOpen `shouldBe` True
            stPopover.cachedWritingStats `shouldBe` computeWritingStats bodyTxt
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
            (stBadGoal, _) <- runActionQueue env [UpdateWritingGoalInput "0", ApplyWritingGoal] stPopover
            stBadGoal.goalInputError `shouldBe` Just jaMessages.writingStatsUi.statsGoalInvalidError
            readIORef savedPrefsRef `shouldReturn` []
            let badGoalHtml :: Text
                badGoalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stBadGoal (viewClient jaMessages stBadGoal)))
            badGoalHtml `shouldSatisfy` Txt.isInfixOf "aria-invalid=\"true\""
            badGoalHtml `shouldSatisfy` Txt.isInfixOf "aria-describedby=\"tt-stats-goal-error\""
            badGoalHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-stats-goal-error\""

            -- Valid goal persists in UserExtensionPrefs and renders progress bar + statusbar pill
            (stGoalSet, _) <- runActionQueue env [UpdateWritingGoalInput "20", ApplyWritingGoal] stBadGoal
            stGoalSet.goalInputError `shouldBe` Nothing
            Map.lookup doc.id stGoalSet.writingGoals `shouldBe` Just 20
            saved1 <- readIORef savedPrefsRef
            fmap (\ (_, p) -> p.writingGoals) saved1 `shouldBe` [Map.singleton doc.id 20]
            let goalHtml :: Text
                goalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stGoalSet (viewClient jaMessages stGoalSet)))
            goalHtml `shouldSatisfy` Txt.isInfixOf "tt-stats-goal-progress"
            goalHtml `shouldSatisfy` Txt.isInfixOf "aria-valuetext="
            goalHtml `shouldSatisfy` Txt.isInfixOf "tt-status-goal"

            -- Preset & ClearGoal update and persist cleanly
            (stPreset, _) <- runActionQueue env [SetWritingGoalPreset 5000] stGoalSet
            Map.lookup doc.id stPreset.writingGoals `shouldBe` Just 5000
            let presetHtml :: Text
                presetHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stPreset (viewClient jaMessages stPreset)))
            presetHtml `shouldSatisfy` Txt.isInfixOf "aria-pressed=\"true\""
            (stCleared, _) <- runActionQueue env [ClearWritingGoal] stPreset
            Map.lookup doc.id stCleared.writingGoals `shouldBe` Nothing

            -- Opening header/toolbar overflow menu automatically closes statsPopoverOpen
            (stPopoverReopen, _) <- runActionQueue env [ToggleStatsPopover] stCleared
            stPopoverReopen.statsPopoverOpen `shouldBe` False
            (stPopoverOpenAgain, _) <- runActionQueue env [ToggleStatsPopover] stPopoverReopen
            stPopoverOpenAgain.statsPopoverOpen `shouldBe` True
            (stMenuOpened, _) <- runActionQueue env [ToggleHeaderMenu] stPopoverOpenAgain
            stMenuOpened.headerMenuOpen `shouldBe` True
            stMenuOpened.statsPopoverOpen `shouldBe` False
            (stPopoverAgain2, _) <- runActionQueue env [ToggleStatsPopover] stMenuOpened
            stPopoverAgain2.statsPopoverOpen `shouldBe` True
            stPopoverAgain2.headerMenuOpen `shouldBe` False
            (stToolbarMenuOpened, _) <- runActionQueue env [ToggleToolbarMenu] stPopoverAgain2
            stToolbarMenuOpened.toolbarMenuOpen `shouldBe` True
            stToolbarMenuOpened.statsPopoverOpen `shouldBe` False

            -- EvtBodyDirty does NOT recompute WritingStats even with an active goal, while EvtBodyChanged DOES
            (stGoalClosed, _) <- runActionQueue env [CloseStatsPopover, SetWritingGoalPreset 200] stToolbarMenuOpened
            let stGoalWithSentinel :: ClientState
                stGoalWithSentinel = stGoalClosed
                    { cachedWritingStatsSource = "stale-dirty-source"
                    , cachedWritingStats       = sentinelStats
                    }
            (stAfterDirty, _) <- runActionQueue env [EditorEventReceived (EvtBodyDirty stGoalClosed.editorStats (Just (toText doc.id)) (Just stGoalClosed.editorSyncVersion))] stGoalWithSentinel
            stAfterDirty.cachedWritingStats `shouldBe` sentinelStats
            let updatedBodyTxt :: Text
                updatedBodyTxt = "あいうえおかきくけこ"
            (stAfterChanged, _) <- runActionQueue env [EditorEventReceived (EvtBodyChanged updatedBodyTxt (computeTextStats updatedBodyTxt) (Just (toText doc.id)) (Just stGoalClosed.editorSyncVersion))] stAfterDirty
            stAfterChanged.cachedWritingStats `shouldBe` computeWritingStats updatedBodyTxt

            -- Permanent delete removes stored writing goal and persists updated prefs
            (stWithGoalAgain, _) <- runActionQueue env [SetWritingGoalPreset 2000] stAfterChanged
            writeIORef savedPrefsRef []
            (stDeleted, _) <- runActionQueue env [DocumentPermanentlyDeleted stWithGoalAgain.authSessionSeq doc.id (Right ())] stWithGoalAgain
            Map.member doc.id stDeleted.writingGoals `shouldBe` False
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
                stLocal = (applyDocumentCreated jaMessages (Right localDoc) authBase)
                    { hasPendingEditorBody = True
                    , editorSyncVersion    = 1
                    , writingGoals         = Map.singleton localDoc.id 3000
                    }

            -- ToggleStatsPopover flushes pending body before computing WritingStats
            (stFlushedPop, _) <- runActionQueue envFlush [ToggleStatsPopover] stLocal
            stFlushedPop.statsPopoverOpen `shouldBe` True
            stFlushedPop.draft.body `shouldBe` DocumentBody flushedBody
            stFlushedPop.cachedWritingStats `shouldBe` computeWritingStats flushedBody

            -- DocumentSaved local-* promotion increments userPrefsMutationSeq so stale UserExtensionPrefsLoaded cannot revert migrated goal
            let preSaveSeq :: Int
                preSaveSeq = stFlushedPop.userPrefsMutationSeq
                stSaving :: ClientState
                stSaving = stFlushedPop { savingDocument = Just (localDoc.id, stFlushedPop.draft) }
            (stPromoted, _) <- runActionQueue envFlush [DocumentSaved stSaving.authSessionSeq localDoc.id (Right serverDoc)] stSaving
            Map.lookup serverDoc.id stPromoted.writingGoals `shouldBe` Just 3000
            Map.member localDoc.id stPromoted.writingGoals `shouldBe` False
            stPromoted.userPrefsMutationSeq `shouldSatisfy` (> preSaveSeq)
            let stalePrefs :: UserExtensionPrefs
                stalePrefs = UserExtensionPrefs Set.empty Map.empty Map.empty defaultMacroStore (Map.singleton localDoc.id 3000)
            (stAfterStalePrefs, _) <- runActionQueue envFlush [UserExtensionPrefsLoaded stPromoted.authSessionSeq preSaveSeq uidAlice (Right (Just stalePrefs))] stPromoted
            Map.lookup serverDoc.id stAfterStalePrefs.writingGoals `shouldBe` Just 3000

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
                    , baseRevision  = initialRevisionNumber
                    , baseUpdatedAt = Just sampleUtcTime
                    , baseMetadata  = Nothing
                    , isLocalCreate = True
                    , queuedAt      = sampleUtcTime
                    }
                stSyncing :: ClientState
                stSyncing = stLocal
                    { pendingSaves = Map.singleton localDoc.id localPending
                    , syncingDocId = Just localDoc.id
                    }
                preSyncSeq :: Int
                preSyncSeq = stSyncing.userPrefsMutationSeq
            (stSyncPromoted, _) <- runActionQueue envFlush [SyncItemCompleted stSyncing.authSessionSeq localDoc.id (Right serverDoc)] stSyncing
            Map.lookup serverDoc.id stSyncPromoted.writingGoals `shouldBe` Just 3000
            stSyncPromoted.userPrefsMutationSeq `shouldSatisfy` (> preSyncSeq)

            -- Cross-tab permanent delete & TabDocReloaded 404 remove writingGoals
            (stTabDeleted, _) <- runActionQueue envFlush [TabEventReceived (TabDocDeleted uidAlice serverDoc.id TabPermanentDelete)] stPromoted
            Map.member serverDoc.id stTabDeleted.writingGoals `shouldBe` False
            let notFoundErr :: ApiClientError
                notFoundErr = ClientApiError 404 (ApiError ErrNotFound "not found" Nothing)
            (stReload404, _) <- runActionQueue envFlush [TabDocReloaded stPromoted.authSessionSeq serverDoc.id True (Left notFoundErr)] stPromoted
            Map.member serverDoc.id stReload404.writingGoals `shouldBe` False

            -- applyExtensionCommand accurately recomputes selectedCodePoints across body-changed & body-unchanged branches
            let mkMockExt :: ExtensionId -> CommandId -> (DocumentBody -> ExtensionResult) -> Extension
                mkMockExt eid cid fn = Extension
                    { metadata = ExtensionMetadata
                        { extensionId    = eid
                        , name           = ExtensionName "mock"
                        , description    = "mock"
                        , version        = defaultExtensionVersion
                        , category       = CategoryTextTransform
                        , defaultEnabled = True
                        }
                    , commands =
                        [ ExtensionCommand
                            { commandId    = cid
                            , label        = CommandName "mock"
                            , description  = "mock"
                            , markdownOnly = False
                            , paramSpecs   = []
                            , runCommand   = \ ctx -> Right (fn ctx.body)
                            }
                        ]
                    , transformBuffer = id
                    }
                extChangeBody :: Extension
                extChangeBody = mkMockExt (ExtensionId "mock-ext") (CommandId "select-emoji") (\ _ ->
                    ExtensionResult (DocumentBody "a😀𠀋b") Nothing (Just (TextSelection 1 5)))
                extSameBodyCollapse :: Extension
                extSameBodyCollapse = mkMockExt (ExtensionId "mock-ext") (CommandId "collapse") (\ b ->
                    ExtensionResult b Nothing (Just (TextSelection 1 1)))
                extKeepSelOnNewBody :: Extension
                extKeepSelOnNewBody = mkMockExt (ExtensionId "mock-ext") (CommandId "replace-keep-sel") (\ _ ->
                    ExtensionResult (DocumentBody "😀𠀋xyz") Nothing Nothing)
                stInitExt :: ClientState
                stInitExt = stLocal { draft = withDraftBody (DocumentBody "a😀𠀋b") stLocal.draft }
            case applyExtensionCommand [extChangeBody] (ExtensionId "mock-ext") (CommandId "select-emoji") stLocal of
                Right (stExt1, _, _) -> do
                    stExt1.editorStats.selectionStart `shouldBe` 1
                    stExt1.editorStats.selectionEnd `shouldBe` 5
                    stExt1.editorStats.selectedCodePoints `shouldBe` 2
                    case applyExtensionCommand [extKeepSelOnNewBody] (ExtensionId "mock-ext") (CommandId "replace-keep-sel") stExt1 of
                        Right (stExtKeep, _, _) -> do
                            stExtKeep.editorStats.selectionStart `shouldBe` 1
                            stExtKeep.editorStats.selectionEnd `shouldBe` 5
                            -- "😀𠀋xyz" [1, 5): lone low surrogate of 😀 + 𠀋 + 'x' = 3 code points
                            stExtKeep.editorStats.selectedCodePoints `shouldBe` 3
                        Left err -> expectationFailure ("Unexpected extension error: " <> show err)
                    case applyExtensionCommand [extSameBodyCollapse] (ExtensionId "mock-ext") (CommandId "collapse") stExt1 of
                        Right (stExt2, _, _) -> stExt2.editorStats.selectedCodePoints `shouldBe` 0
                        Left err             -> expectationFailure ("Unexpected extension error: " <> show err)
                Left err -> expectationFailure ("Unexpected extension error: " <> show err)
            case applyExtensionCommand [extChangeBody] (ExtensionId "mock-ext") (CommandId "select-emoji") stInitExt of
                Right (stExtSame, _, _) -> stExtSame.editorStats.selectedCodePoints `shouldBe` 2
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
                stDoc = (applyDocumentCreated jaMessages (Right doc) authBase)
                    { editorSyncVersion = 1
                    , lastError         = Just "stale-error"
                    }

            -- Opening export modal renders the clipboard copy button alongside download
            (stModalOpen, _) <- runActionQueue env [OpenExportModal] stDoc
            stModalOpen.exportModalOpen `shouldBe` True
            let modalHtml :: Text
                modalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stModalOpen (viewClient jaMessages stModalOpen)))
            modalHtml `shouldSatisfy` Txt.isInfixOf "tt-export-copy-btn"
            modalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionCopyConvertedExport

            -- CopyConvertedExport flushes pending body, converts with selected target (Narou + stripMarkdown), closes modal, clears lastError, and shows toast
            let stPendingNarou :: ClientState
                stPendingNarou = stModalOpen
                    { hasPendingEditorBody = True
                    , exportOptions        = defaultExportConversionOptions
                        { target          = ExportNarou
                        , boutenOption    = ExportBoutenPreset
                        , htmlBoutenStyle = HtmlBoutenCss
                        , stripMarkdown   = True
                        }
                    }
            (stCopiedNarou, _) <- runActionQueue env [CopyConvertedExport] stPendingNarou
            stCopiedNarou.exportModalOpen `shouldBe` False
            stCopiedNarou.lastError `shouldBe` Nothing
            statusNoticeMessage stCopiedNarou `shouldBe` Just jaMessages.noticeConvertedExportCopied
            copied1 <- readIORef copiedRef
            let expectedNarou :: ExportSpec
                expectedNarou = buildConvertedExportSpec stPendingNarou.draft.titleInput (DocumentBody pendingBody) FormatMarkdown stPendingNarou.exportOptions
            copied1 `shouldBe` [expectedNarou.content]
            expectedNarou.content `shouldSatisfy` Txt.isInfixOf "秘《・》密《・》"
            expectedNarou.content `shouldSatisfy` Txt.isInfixOf "銀河《ぎんが》"
            expectedNarou.content `shouldNotSatisfy` Txt.isInfixOf "# 第一章"

            -- Original, Kakuyomu, Aozora, and PlainNoBouten targets all copy matching converted output
            forM_ [ExportOriginal, ExportKakuyomu, ExportAozora, ExportPlainNoBouten] $ \ tgt -> do
                writeIORef copiedRef []
                (stTgt, _) <- runActionQueue env
                    [ OpenExportModal
                    , SetExportTarget tgt
                    , CopyConvertedExport
                    ] stCopiedNarou
                stTgt.exportModalOpen `shouldBe` False
                copiedTgt <- readIORef copiedRef
                let expectedTgt :: ExportSpec
                    expectedTgt = buildConvertedExportSpec stTgt.draft.titleInput stTgt.draft.body stTgt.draft.format stTgt.exportOptions
                copiedTgt `shouldBe` [expectedTgt.content]

            -- Standalone HTML export copy copies full standalone HTML document
            writeIORef copiedRef []
            (stCopiedHtml, _) <- runActionQueue env
                [ OpenExportModal
                , SetExportTarget ExportHtml
                , CopyConvertedExport
                ] stCopiedNarou
            stCopiedHtml.exportModalOpen `shouldBe` False
            copiedHtml <- readIORef copiedRef
            case copiedHtml of
                [htmlOut] -> do
                    htmlOut `shouldSatisfy` Txt.isInfixOf "<!DOCTYPE html>"
                    htmlOut `shouldSatisfy` Txt.isInfixOf "<ruby class=\"tt-md-ruby\">"
                    htmlOut `shouldSatisfy` Txt.isInfixOf "class=\"tt-md-bouten\""
                other -> expectationFailure ("Expected single HTML copy payload, got: " <> show (length other))

            -- Copy failure closes modal and surfaces errCopyFailedPrefix error
            writeIORef copyResultRef (Left "Clipboard permission denied")
            (stCopyErr, _) <- runActionQueue env [OpenExportModal, CopyConvertedExport] stCopiedHtml
            stCopyErr.exportModalOpen `shouldBe` False
            stCopyErr.lastError `shouldBe` Just (jaMessages.errCopyFailedPrefix <> "Clipboard permission denied")

            -- Stale authSessionSeq ConvertedExportCopied response is ignored
            (stStaleIgnored, _) <- runActionQueue env [ConvertedExportCopied (stCopyErr.authSessionSeq + 99) (Right ())] stCopyErr
            stStaleIgnored.lastError `shouldBe` Just (jaMessages.errCopyFailedPrefix <> "Clipboard permission denied")

            -- CopyConvertedExport is a safe no-op when no document is selected
            writeIORef copiedRef []
            (stNoDoc, _) <- runActionQueue env [CopyConvertedExport] authBase
            stNoDoc.exportModalOpen `shouldBe` False
            readIORef copiedRef `shouldReturn` []

    describe "M47 Phase 1: Code folding commands and invisible whitespace visibility toggle" $ do
        it "roundtrips showInvisibles in DisplaySettings, encodes fold/invisibles commands, persists toggle, guards fold commands, and renders UI controls" $ do
            -- 1. DisplaySettings showInvisibles backward-compatible JSON codec
            decodeDisplaySettingsJson "{}" `shouldBe` defaultDisplaySettings
            defaultDisplaySettings.showInvisibles `shouldBe` False
            let dsInvOn :: DisplaySettings
                dsInvOn = defaultDisplaySettings { showInvisibles = True }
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
                plainDoc = Document
                    { id        = mdDoc.id
                    , title     = mdDoc.title
                    , body      = mdDoc.body
                    , format    = FormatPlainText
                    , folder    = mdDoc.folder
                    , tags      = mdDoc.tags
                    , revision  = mdDoc.revision
                    , createdAt = mdDoc.createdAt
                    , updatedAt = mdDoc.updatedAt
                    , deletedAt = mdDoc.deletedAt
                    }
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
            (stLoaded, _) <- runActionQueue env [ClientPreferencesLoaded 540 dsInvOn] authBase
            stLoaded.displaySettings.showInvisibles `shouldBe` True
            readIORef cmdsRef `shouldReturn`
                [ CmdSetShowInvisibles True
                , CmdSetEditorOptions True True False
                ]

            -- SetShowInvisibles persists DisplaySettings and dispatches CmdSetShowInvisibles
            writeIORef cmdsRef []
            writeIORef savedDsRef []
            let stMdOpen :: ClientState
                stMdOpen = (applyDocumentCreated jaMessages (Right mdDoc) stLoaded)
                    { displaySettingsOpen = True
                    , toolbarMenuOpen     = True
                    }
            (stInvOff, _) <- runActionQueue env [SetShowInvisibles False] stMdOpen
            stInvOff.displaySettings.showInvisibles `shouldBe` False
            savedDs1 <- readIORef savedDsRef
            map (.showInvisibles) savedDs1 `shouldBe` [False]
            readIORef cmdsRef `shouldReturn` [CmdSetShowInvisibles False]

            -- FoldAllEditor / UnfoldAllEditor dispatch on Markdown Edit/Split and close overflow menu
            writeIORef cmdsRef []
            (stFolded, _) <- runActionQueue env [FoldAllEditor, UnfoldAllEditor] stInvOff
            stFolded.toolbarMenuOpen `shouldBe` False
            readIORef cmdsRef `shouldReturn` [CmdFoldAll, CmdUnfoldAll]

            -- Guarded in Preview mode, History/Extensions panels, narrow PaneList, no-doc, and PlainText documents
            writeIORef cmdsRef []
            (stPrev, _) <- runActionQueue env [FoldAllEditor, UnfoldAllEditor] (stInvOff { editorViewMode = ModePreview })
            stPrev.toolbarMenuOpen `shouldBe` False
            readIORef cmdsRef `shouldReturn` []

            let stHistoryOpen :: ClientState
                stHistoryOpen = stInvOff { revisionHistory = stInvOff.revisionHistory { isHistoryOpen = True } }
                stExtOpen :: ClientState
                stExtOpen = stInvOff { extensionsPanelOpen = True }
                stNarrowList :: ClientState
                stNarrowList = stInvOff { isNarrowViewport = True, mobilePane = PaneList }
            forM_ [stHistoryOpen, stExtOpen, stNarrowList, authBase] $ \ guardedSt -> do
                writeIORef cmdsRef []
                (_, _) <- runActionQueue env [FoldAllEditor, UnfoldAllEditor] guardedSt
                readIORef cmdsRef `shouldReturn` []

            let stPlain :: ClientState
                stPlain = applyDocumentCreated jaMessages (Right plainDoc) stInvOff
            writeIORef cmdsRef []
            (_, _) <- runActionQueue env [FoldAllEditor, UnfoldAllEditor] stPlain
            readIORef cmdsRef `shouldReturn` []

            -- 4. Rendered HTML includes invisible-char toggle in display bar and fold buttons only in Markdown Edit/Split
            let mdHtml :: Text
                mdHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stMdOpen (viewClient jaMessages stMdOpen)))
            mdHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.displayInvisiblesLabel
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

            decodeEditorEventJson "{\"type\":\"toggleOutline\"}" `shouldBe` Right EvtToggleOutline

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
                plainDoc = Document
                    { id        = docBase.id
                    , title     = docBase.title
                    , body      = DocumentBody "# Not markdown"
                    , format    = FormatPlainText
                    , folder    = docBase.folder
                    , tags      = docBase.tags
                    , revision  = docBase.revision
                    , createdAt = docBase.createdAt
                    , updatedAt = docBase.updatedAt
                    , deletedAt = docBase.deletedAt
                    }
                stMd :: ClientState
                stMd = (applyDocumentCreated jaMessages (Right mdDoc) authBase)
                    { toolbarMenuOpen = True
                    , headerMenuOpen  = True
                    }

            -- 1. ToggleOutlinePanel opens panel, closes overflow menus, and caches headings
            (stOpen, _) <- runActionQueue env [ToggleOutlinePanel] stMd
            stOpen.outlinePanelOpen `shouldBe` True
            stOpen.toolbarMenuOpen `shouldBe` False
            stOpen.headerMenuOpen `shouldBe` False
            stOpen.hasCachedOutline `shouldBe` True
            map (.sourceLine) stOpen.cachedOutlineHeadings `shouldBe` [1, 4, 7]

            -- 2. JumpToOutlineHeading in ModeEdit (desktop): updates cursorLine, focuses editor, no preview command
            writeIORef cmdsRef []
            (stJumpedEdit, _) <- runActionQueue env [JumpToOutlineHeading 4 "tt-md-h-第一節"] stOpen
            stJumpedEdit.editorStats.cursorLine `shouldBe` 4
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
            (stBigSplit, _) <- runActionQueue env [SetEditorViewMode ModeSplit, ToggleOutlinePanel] stBig
            stBigSplit.previewRenderLimit `shouldBe` 250
            hasHeadingAnchorInBlocks "tt-md-h-冒頭" (map (.block) (take 250 stBigSplit.cachedPreviewBlocks)) `shouldBe` True
            hasHeadingAnchorInBlocks "tt-md-h-最終節" (map (.block) (take 250 stBigSplit.cachedPreviewBlocks)) `shouldBe` False

            writeIORef cmdsRef []
            (stBigEarly, _) <- runActionQueue env [JumpToOutlineHeading 1 "tt-md-h-冒頭"] stBigSplit
            stBigEarly.previewRenderLimit `shouldBe` 250
            readIORef cmdsRef `shouldReturn`
                [ CmdScrollToLine 1 True
                , CmdScrollPreviewToAnchor "tt-md-h-冒頭"
                ]

            writeIORef cmdsRef []
            (stBigJumped, _) <- runActionQueue env [JumpToOutlineHeading 523 "tt-md-h-最終節"] stBigEarly
            stBigJumped.previewRenderLimit `shouldBe` maxBound
            readIORef cmdsRef `shouldReturn`
                [ CmdScrollToLine 523 True
                , CmdScrollPreviewToAnchor "tt-md-h-最終節"
                ]

            -- 5. JumpToOutlineHeading in ModePreview does NOT focus hidden editor, still syncs cursor + preview scroll
            (stPrev, _) <- runActionQueue env [SetEditorViewMode ModePreview] stOpen
            writeIORef cmdsRef []
            (stPrevJumped, _) <- runActionQueue env [JumpToOutlineHeading 4 "tt-md-h-第一節"] stPrev
            stPrevJumped.editorStats.cursorLine `shouldBe` 4
            readIORef cmdsRef `shouldReturn`
                [ CmdScrollToLine 4 False
                , CmdScrollPreviewToAnchor "tt-md-h-第一節"
                ]

            -- 6. Narrow/coarse mobile jump does NOT force focus (avoids unwanted virtual keyboard popup)
            let stMobile :: ClientState
                stMobile = stOpen { isNarrowViewport = True, hasCoarsePointer = True, mobilePane = PaneEditor }
            writeIORef cmdsRef []
            (_, _) <- runActionQueue env [JumpToOutlineHeading 4 "tt-md-h-第一節"] stMobile
            readIORef cmdsRef `shouldReturn` [CmdScrollToLine 4 False]

            -- 7. Shortcut EvtToggleOutline toggles closed, and CloseOutlinePanel closes cleanly
            (stClosedByShortcut, _) <- runActionQueue env [EditorEventReceived EvtToggleOutline] stOpen
            stClosedByShortcut.outlinePanelOpen `shouldBe` False
            (stReopened, _) <- runActionQueue env [EditorEventReceived EvtToggleOutline] stClosedByShortcut
            stReopened.outlinePanelOpen `shouldBe` True
            (stClosed, _) <- runActionQueue env [CloseOutlinePanel] stReopened
            stClosed.outlinePanelOpen `shouldBe` False

            -- 8. Guards block ToggleOutlinePanel and JumpToOutlineHeading for PlainText, History, Extensions, PaneList, unauthenticated
            let stPlain :: ClientState
                stPlain = applyDocumentCreated jaMessages (Right plainDoc) authBase
                stHistory :: ClientState
                stHistory = stMd { revisionHistory = stMd.revisionHistory { isHistoryOpen = True } }
                stExt :: ClientState
                stExt = stMd { extensionsPanelOpen = True }
                stNarrowList :: ClientState
                stNarrowList = stMd { isNarrowViewport = True, mobilePane = PaneList }
            forM_ [stPlain, stHistory, stExt, stNarrowList, authBase] $ \ guardedSt -> do
                writeIORef cmdsRef []
                (stAfterToggle, _) <- runActionQueue env [ToggleOutlinePanel, JumpToOutlineHeading 1 "tt-md-h-x"] guardedSt
                stAfterToggle.outlinePanelOpen `shouldBe` False
                readIORef cmdsRef `shouldReturn` []

            -- 9. Empty Markdown document shows outline empty hint when open; PlainText omits outline UI
            let emptyMdDoc :: Document
                emptyMdDoc = withDocBody (DocumentBody "見出しなしの本文のみ") docBase
                stEmptyMd :: ClientState
                stEmptyMd = applyDocumentCreated jaMessages (Right emptyMdDoc) authBase
            (stEmptyOpen, _) <- runActionQueue env [ToggleOutlinePanel] stEmptyMd
            let emptyHtml :: Text
                emptyHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stEmptyOpen (viewClient jaMessages stEmptyOpen)))
            emptyHtml `shouldSatisfy` Txt.isInfixOf "tt-outline-empty"
            emptyHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.outlineEmptyHint
            let plainHtml :: Text
                plainHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stPlain (viewClient jaMessages stPlain)))
            plainHtml `shouldNotSatisfy` Txt.isInfixOf "tt-outline-toggle-btn"
            plainHtml `shouldNotSatisfy` Txt.isInfixOf "tt-outline-panel"

    describe "M48 Phase 1: Writing typography settings, editor options, and Zen mode" $ do
        it "roundtrips M48 DisplaySettings fields with backward-compatible defaults and integrates ScToggleZenMode with zero conflicts" $ do
            -- 1. DisplaySettings M48 typography & editor option JSON codecs
            defaultDisplaySettings.fontFamily `shouldBe` FontFamilyMono
            defaultDisplaySettings.lineHeight `shouldBe` LineHeightNormal
            defaultDisplaySettings.contentWidth `shouldBe` ContentWidthFull
            defaultDisplaySettings.showLineNumbers `shouldBe` True
            defaultDisplaySettings.lineWrapping `shouldBe` True
            defaultDisplaySettings.typewriterScroll `shouldBe` False

            let m48Combinations :: [DisplaySettings]
                m48Combinations =
                    [ defaultDisplaySettings
                        { fontFamily       = fam
                        , lineHeight       = lh
                        , contentWidth     = cw
                        , showLineNumbers  = ln
                        , lineWrapping     = wr
                        , typewriterScroll = tw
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
            decodeDisplaySettingsJson "{\"showLineNumbers\":false,\"lineWrapping\":false,\"typewriterScroll\":true}"
                `shouldBe` defaultDisplaySettings
                    { showLineNumbers  = False
                    , lineWrapping     = False
                    , typewriterScroll = True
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
            decodeEditorEventJson "{\"type\":\"toggleZenMode\"}" `shouldBe` Right EvtToggleZenMode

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
                plainDoc = Document
                    { id        = mdDoc.id
                    , title     = mdDoc.title
                    , body      = DocumentBody "プレーンテキスト本文"
                    , format    = FormatPlainText
                    , folder    = mdDoc.folder
                    , tags      = mdDoc.tags
                    , revision  = mdDoc.revision
                    , createdAt = mdDoc.createdAt
                    , updatedAt = mdDoc.updatedAt
                    , deletedAt = mdDoc.deletedAt
                    }
                stMd :: ClientState
                stMd = (applyDocumentCreated jaMessages (Right mdDoc) authBase)
                    { displaySettingsOpen = True
                    , metadataPanelOpen   = True
                    , statsPopoverOpen    = True
                    , toolbarMenuOpen     = True
                    }

            -- 1. Advanced display section is collapsed by default, expands via ToggleDisplayAdvancedSettings, and resets on bar close
            let collapsedHtml :: Text
                collapsedHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stMd (viewClient jaMessages stMd)))
            collapsedHtml `shouldSatisfy` Txt.isInfixOf "tt-display-advanced-toggle-btn"
            collapsedHtml `shouldNotSatisfy` Txt.isInfixOf "tt-display-advanced-section"

            (stAdvOpen, _) <- runActionQueue env [ToggleDisplayAdvancedSettings] stMd
            stAdvOpen.displayAdvancedOpen `shouldBe` True
            let expandedHtml :: Text
                expandedHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stAdvOpen (viewClient jaMessages stAdvOpen)))
            expandedHtml `shouldSatisfy` Txt.isInfixOf "tt-display-advanced-section"
            expandedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.displayFontFamilyLabel
            expandedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.displayLineHeightLabel
            expandedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.displayContentWidthLabel
            expandedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.displayLineNumbersLabel
            expandedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.displayLineWrapLabel
            expandedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.displayTypewriterAria

            (stBarClosed, _) <- runActionQueue env [ToggleDisplaySettings] stAdvOpen
            stBarClosed.displaySettingsOpen `shouldBe` False
            stBarClosed.displayAdvancedOpen `shouldBe` False

            -- 2. Typography & editor option setters persist DisplaySettings and dispatch CmdSetEditorOptions
            writeIORef cmdsRef []
            writeIORef savedDsRef []
            (stCustomized, _) <- runActionQueue env
                [ SetEditorFontFamily FontFamilySerif
                , SetEditorLineHeight LineHeightRelaxed
                , SetEditorContentWidth ContentWidthReadable
                , SetShowLineNumbers False
                , SetLineWrapping False
                , SetTypewriterScroll True
                ]
                stAdvOpen
            stCustomized.displaySettings.fontFamily `shouldBe` FontFamilySerif
            stCustomized.displaySettings.lineHeight `shouldBe` LineHeightRelaxed
            stCustomized.displaySettings.contentWidth `shouldBe` ContentWidthReadable
            stCustomized.displaySettings.showLineNumbers `shouldBe` False
            stCustomized.displaySettings.lineWrapping `shouldBe` False
            stCustomized.displaySettings.typewriterScroll `shouldBe` True
            savedList <- readIORef savedDsRef
            length savedList `shouldBe` 6
            readIORef cmdsRef `shouldReturn`
                [ CmdSetEditorOptions False True False
                , CmdSetEditorOptions False False False
                , CmdSetEditorOptions False False True
                ]

            -- 3. ToggleZenMode enters Zen mode, closes competing bars/popovers, renders tt-app-zen & exit button
            (stZen, _) <- runActionQueue env [ToggleZenMode] stCustomized
            stZen.zenModeActive `shouldBe` True
            stZen.displaySettingsOpen `shouldBe` False
            stZen.displayAdvancedOpen `shouldBe` False
            stZen.metadataPanelOpen `shouldBe` False
            stZen.statsPopoverOpen `shouldBe` False
            stZen.toolbarMenuOpen `shouldBe` False
            let zenHtml :: Text
                zenHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stZen (viewClient jaMessages stZen)))
            zenHtml `shouldSatisfy` Txt.isInfixOf "tt-app-zen"
            zenHtml `shouldSatisfy` Txt.isInfixOf "data-zen-exit=\"true\""

            -- 4. ExitZenMode and EvtToggleZenMode toggle cleanly; Zen mode also works on PlainText
            (stExited, _) <- runActionQueue env [ExitZenMode] stZen
            stExited.zenModeActive `shouldBe` False
            (stViaShortcut, _) <- runActionQueue env [EditorEventReceived EvtToggleZenMode] stExited
            stViaShortcut.zenModeActive `shouldBe` True
            (stOffShortcut, _) <- runActionQueue env [EditorEventReceived EvtToggleZenMode] stViaShortcut
            stOffShortcut.zenModeActive `shouldBe` False

            let stPlain :: ClientState
                stPlain = applyDocumentCreated jaMessages (Right plainDoc) authBase
            (stPlainZen, _) <- runActionQueue env [ToggleZenMode] stPlain
            stPlainZen.zenModeActive `shouldBe` True

            -- 5. Auto-exit invariant: leaving editor or opening History/Extensions exits Zen mode automatically
            (stAfterReturn, _) <- runActionQueue env [ReturnToList] (stZen { isNarrowViewport = True, mobilePane = PaneEditor })
            stAfterReturn.zenModeActive `shouldBe` False
            (stAfterExt, _) <- runActionQueue env [ToggleExtensionsPanel] stZen
            stAfterExt.zenModeActive `shouldBe` False
            (stUnauthBlocked, _) <- runActionQueue env [ToggleZenMode] authBase
            stUnauthBlocked.zenModeActive `shouldBe` False

    describe "M48 Phase 2: Split pane resize, desktop sidebar collapse, AST source-line attributes, and scroll sync" $ do
        it "roundtrips M48 Phase 2 DisplaySettings with split ratio clamping and attaches data-source-line to every top-level Markdown block" $ do
            -- 1. DisplaySettings Phase 2 defaults, clamping, and backward-compatible JSON codecs
            defaultDisplaySettings.sidebarCollapsed `shouldBe` False
            defaultDisplaySettings.splitRatioPercent `shouldBe` defaultSplitRatioPercent
            defaultDisplaySettings.scrollSyncEnabled `shouldBe` True
            clampSplitRatioPercent 5 `shouldBe` 20
            clampSplitRatioPercent 50 `shouldBe` 50
            clampSplitRatioPercent 95 `shouldBe` 80

            let customDs :: DisplaySettings
                customDs = defaultDisplaySettings
                    { sidebarCollapsed  = True
                    , splitRatioPercent = 65
                    , scrollSyncEnabled = False
                    }
            decodeDisplaySettingsJson (encodeDisplaySettingsJson customDs) `shouldBe` customDs
            decodeDisplaySettingsJson "{\"sidebarCollapsed\":true,\"splitRatioPercent\":5,\"scrollSyncEnabled\":false}"
                `shouldBe` defaultDisplaySettings
                    { sidebarCollapsed  = True
                    , splitRatioPercent = 20
                    , scrollSyncEnabled = False
                    }
            decodeDisplaySettingsJson "{\"splitRatioPercent\":99}"
                `shouldBe` defaultDisplaySettings { splitRatioPercent = 80 }
            decodeEditorEventJson "{\"type\":\"splitRatioChanged\",\"ratio\":62}"
                `shouldBe` Right (EvtSplitRatioChanged 62)

            -- 2. renderLocatedMarkdownBlocks / renderLocatedMarkdownBlocksWithCodeCopy attach accurate source-line attrs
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
                    , onCopy        = CopyPreviewCode
                    }
                renderedNoCopy :: Text
                renderedNoCopy = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () (initialClientState bundledExtensions) (renderLocatedMarkdownBlocks locatedBlocks)))
                renderedWithCopy :: Text
                renderedWithCopy = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () (initialClientState bundledExtensions) (renderLocatedMarkdownBlocksWithCodeCopy (Just copyCfg) locatedBlocks)))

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
                stBase = (applyDocumentCreated jaMessages (Right doc) authBase)
                    { displaySettingsOpen = True
                    , displayAdvancedOpen = True
                    }

            -- 1. ToggleDesktopSidebar persists collapsed/expanded state and renders accessible header button + sidebar id
            (stCollapsed, _) <- runActionQueue env [ToggleDesktopSidebar] stBase
            stCollapsed.displaySettings.sidebarCollapsed `shouldBe` True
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
                [ SetEditorViewMode ModeSplit
                , SetSplitRatioPercent 92
                , EditorEventReceived (EvtSplitRatioChanged 35)
                , SetScrollSyncEnabled False
                ]
                stCollapsed
            stSplit.displaySettings.splitRatioPercent `shouldBe` 35
            stSplit.displaySettings.scrollSyncEnabled `shouldBe` False
            savedSteps <- readIORef savedDsRef
            map (.splitRatioPercent) savedSteps `shouldBe` [80, 35, 35]
            map (.scrollSyncEnabled) savedSteps `shouldBe` [True, True, False]

            -- Duplicate EvtSplitRatioChanged with identical ratio does not trigger redundant storage write
            writeIORef savedDsRef []
            (stSameRatio, _) <- runActionQueue env [EditorEventReceived (EvtSplitRatioChanged 35)] stSplit
            stSameRatio.displaySettings.splitRatioPercent `shouldBe` 35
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

            -- 3. ResetSplitRatio restores 50%; PlainText omits split resizer even if ModeSplit was previously set
            (stReset, _) <- runActionQueue env [ResetSplitRatio] stSplit
            stReset.displaySettings.splitRatioPercent `shouldBe` 50
            let stPlainSplit :: ClientState
                stPlainSplit = stReset { draft = withDraftFormat FormatPlainText stReset.draft }
                plainSplitHtml :: Text
                plainSplitHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () stPlainSplit (viewClient jaMessages stPlainSplit)))
            plainSplitHtml `shouldNotSatisfy` Txt.isInfixOf "data-split-resizer=\"true\""
            plainSplitHtml `shouldNotSatisfy` Txt.isInfixOf "tt-scroll-sync-btn"

    describe "M49 Phase 1: Vertical preview writing direction, tate-chu-yoko, and vertical standalone HTML export" $ do
        it "splits 2-digit numbers and 2-char !/? pairs for tate-chu-yoko without splitting 3+ runs, letters, decimals, or losing characters" $ do
            splitTateChuYoko "第12章は！？本当に99点!!"
                `shouldBe`
                    [ (False, "第")
                    , (True,  "12")
                    , (False, "章は！？本当に")
                    , (True,  "99")
                    , (False, "点")
                    , (True,  "!!")
                    ]
            splitTateChuYoko "ASCII!?と?!と??は縦中横、!!!や2026やv12や12pxや12.5や1,23は対象外"
                `shouldBe`
                    [ (False, "ASCII")
                    , (True,  "!?")
                    , (False, "と")
                    , (True,  "?!")
                    , (False, "と")
                    , (True,  "??")
                    , (False, "は縦中横、!!!や2026やv12や12pxや12.5や1,23は対象外")
                    ]
            splitTateChuYoko "1" `shouldBe` [(False, "1")]
            splitTateChuYoko "00" `shouldBe` [(True, "00")]
            splitTateChuYoko "" `shouldBe` []
            -- Additional decimal, thousands-separator, and punctuation-run edge cases
            splitTateChuYoko "1.23と1,000と12,345と!?!!は対象外"
                `shouldBe` [(False, "1.23と1,000と12,345と!?!!は対象外")]
            -- Linear O(n) stress check with thousands of non-TCY triggers (regression guard against O(K^2) coalescePlain)
            let bigInput :: Text
                bigInput = Txt.replicate 3000 "1 2026 ! "
            Txt.concat (map snd (splitTateChuYoko bigInput)) `shouldBe` bigInput
            splitTateChuYoko bigInput `shouldBe` [(False, bigInput)]

        it "preserves exact original text on concatenation for arbitrary inputs (QuickCheck)" $
            property $ forAll
                (listOf (elements ("あいう1234567890!?.,abAB \n" :: String)))
                (\ rawStr ->
                    let txt :: Text
                        txt = Txt.pack rawStr
                        parts :: [(Bool, Text)]
                        parts = splitTateChuYoko txt
                    in  Txt.concat (map snd parts) == txt
                        && all (\ (isTcy, seg) -> not (Txt.null seg) && (not isTcy || Txt.length seg == 2)) parts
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
                    (LazyBS.toStrict (toHtmlWith () () () (renderLocatedMarkdownBlocksWithOptions Nothing False located)))
                vertHtml :: Text
                vertHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () () (renderLocatedMarkdownBlocksWithOptions Nothing True located)))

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
                vertMdHtml = renderStandaloneHtmlDocumentWithLayout "銀河紀行" HtmlBoutenCss HtmlWritingVertical (parseMarkdown md)
                horizMdHtml :: Text
                horizMdHtml = renderStandaloneHtmlDocumentWithLayout "銀河紀行" HtmlBoutenCss HtmlWritingHorizontal (parseMarkdown md)
                vertPlainHtml :: Text
                vertPlainHtml = renderPlainTextAsHtmlDocumentWithLayout "覚え書き" HtmlBoutenCss HtmlWritingVertical "12月24日のメモ!?"

            horizMdHtml `shouldNotSatisfy` Txt.isInfixOf "writing-mode: vertical-rl"
            horizMdHtml `shouldNotSatisfy` Txt.isInfixOf "tt-md-tcy"

            vertMdHtml `shouldSatisfy` Txt.isInfixOf "<!DOCTYPE html>"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "writing-mode: vertical-rl;"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "text-combine-upright: all;"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "-webkit-text-combine: horizontal;"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-md-tcy\">12</span>"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-md-tcy\">!!</span>"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "<ruby class=\"tt-md-ruby\">銀河<rp>（</rp><rt>ぎんが</rt><rp>）</rp></ruby>"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-md-bouten\">発進</span>"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "<div class=\"tt-md-table-wrap\">\n<table>"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "<td>12</td>"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "x = 99"
            vertMdHtml `shouldNotSatisfy` Txt.isInfixOf "<span class=\"tt-md-tcy\">99</span>"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "@media (prefers-color-scheme: dark)"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "@media print"
            vertMdHtml `shouldSatisfy` Txt.isInfixOf "blockquote { color: #1f2937; border-color: #9ca3af; }"
            vertMdHtml `shouldNotSatisfy` Txt.isInfixOf "<script"

            vertPlainHtml `shouldSatisfy` Txt.isInfixOf "writing-mode: vertical-rl;"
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
                xssVertMd = renderStandaloneHtmlDocumentWithLayout "<script>12</script>" HtmlBoutenCss HtmlWritingVertical (parseMarkdown "<script>12</script> & 34")
                xssVertPlain :: Text
                xssVertPlain = renderPlainTextAsHtmlDocumentWithLayout "XSS" HtmlBoutenCss HtmlWritingVertical "<script>12</script> & 34"
            xssVertMd `shouldNotSatisfy` Txt.isInfixOf "<script>"
            xssVertMd `shouldSatisfy` Txt.isInfixOf "&lt;script&gt;<span class=\"tt-md-tcy\">12</span>&lt;/script&gt; &amp; <span class=\"tt-md-tcy\">34</span>"
            xssVertPlain `shouldNotSatisfy` Txt.isInfixOf "<script>"
            xssVertPlain `shouldSatisfy` Txt.isInfixOf "&lt;script&gt;<span class=\"tt-md-tcy\">12</span>&lt;/script&gt; &amp; <span class=\"tt-md-tcy\">34</span>"

            -- Bouten styles (RubyDots / Strip) & FormatPlainText vertical HTML via FileTransfer.buildConvertedExportSpec
            let dotsVert :: Text
                dotsVert = renderStandaloneHtmlDocumentWithLayout "傍点" HtmlBoutenRubyDots HtmlWritingVertical (parseMarkdown "《《重要12》》")
                stripVert :: Text
                stripVert = renderStandaloneHtmlDocumentWithLayout "傍点除去" HtmlBoutenStrip HtmlWritingVertical (parseMarkdown "《《重要12》》")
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
                customDs = defaultDisplaySettings { previewWritingDirection = WritingVertical }
            decodeDisplaySettingsJson (encodeDisplaySettingsJson customDs) `shouldBe` customDs
            (decodeDisplaySettingsJson "{\"theme\":\"dark\"}").previewWritingDirection `shouldBe` WritingHorizontal
            (decodeDisplaySettingsJson "{\"previewWritingDirection\":\"unknown\"}").previewWritingDirection `shouldBe` WritingHorizontal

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
                stBase = (applyDocumentCreated jaMessages (Right doc) authBase)
                    { displaySettingsOpen = True
                    , displayAdvancedOpen = True
                    }

            -- ModeEdit omits vertical toggle button
            let editHtml :: Text
                editHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () stBase (viewClient jaMessages stBase)))
            editHtml `shouldNotSatisfy` Txt.isInfixOf "tt-vertical-preview-btn"
            editHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.displayPreviewWritingLabel

            -- ModeSplit + WritingVertical renders active vertical button and disables scroll-sync button while preserving scrollSyncEnabled
            (stVertSplit, _) <- runActionQueue env
                [ SetEditorViewMode ModeSplit
                , SetPreviewWritingDirection WritingVertical
                ]
                stBase
            stVertSplit.displaySettings.previewWritingDirection `shouldBe` WritingVertical
            stVertSplit.displaySettings.scrollSyncEnabled `shouldBe` True
            savedDs <- readIORef savedDsRef
            map (.previewWritingDirection) savedDs `shouldBe` [WritingVertical]

            let vertSplitHtml :: Text
                vertSplitHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () stVertSplit (viewClient jaMessages stVertSplit)))
            vertSplitHtml `shouldSatisfy` Txt.isInfixOf "tt-vertical-preview-btn tt-btn-active"
            vertSplitHtml `shouldSatisfy` Txt.isInfixOf "tt-md-preview-vertical"
            vertSplitHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.actionScrollSyncPausedVertical
            vertSplitHtml `shouldSatisfy` Txt.isInfixOf "tt-scroll-sync-btn\" aria-label"
            vertSplitHtml `shouldSatisfy` Txt.isInfixOf ("disabled>" <> jaMessages.editorToolsUi.actionScrollSyncShort <> "</button>")

            -- Returning to WritingHorizontal restores active non-disabled scroll-sync button while preserving scrollSyncEnabled
            (stHorizSplit, _) <- runActionQueue env [SetPreviewWritingDirection WritingHorizontal] stVertSplit
            stHorizSplit.displaySettings.scrollSyncEnabled `shouldBe` True
            let horizSplitHtml :: Text
                horizSplitHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () stHorizSplit (viewClient jaMessages stHorizSplit)))
            horizSplitHtml `shouldSatisfy` Txt.isInfixOf "tt-scroll-sync-btn tt-btn-active"
            horizSplitHtml `shouldNotSatisfy` Txt.isInfixOf ("disabled>" <> jaMessages.editorToolsUi.actionScrollSyncShort <> "</button>")

            -- Export modal renders HTML writing direction select only when ExportHtml is chosen and exports vertical HTML
            (stExportModal, _) <- runActionQueue env
                [ OpenExportModal
                , SetExportTarget ExportHtml
                , SetExportHtmlWritingDirection HtmlWritingVertical
                ]
                stVertSplit
            stExportModal.exportOptions.htmlWritingDirection `shouldBe` HtmlWritingVertical
            let modalHtml :: Text
                modalHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () stExportModal (viewClient jaMessages stExportModal)))
            modalHtml `shouldSatisfy` Txt.isInfixOf "tt-export-html-writing-select"
            modalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.exportHtmlWritingVertical

            (stNarouModal, _) <- runActionQueue env [SetExportTarget ExportNarou] stExportModal
            let narouModalHtml :: Text
                narouModalHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () stNarouModal (viewClient jaMessages stNarouModal)))
            narouModalHtml `shouldNotSatisfy` Txt.isInfixOf "tt-export-html-writing-select"

            (_, _) <- runActionQueue env [ExecuteConvertedExport] stExportModal
            exported <- readIORef exportsRef
            length exported `shouldBe` 1
            case exported of
                [sp] -> sp.content `shouldSatisfy` Txt.isInfixOf "writing-mode: vertical-rl;"
                _    -> expectationFailure "Expected exactly one exported HTML spec"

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
                    in  DocumentSummary
                            { id        = base.id
                            , title     = base.title
                            , format    = base.format
                            , folder    = mFol
                            , tags      = tSet
                            , revision  = base.revision
                            , createdAt = base.createdAt
                            , updatedAt = upd
                            , deletedAt = mDel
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
            initialPaletteUiState.paletteMode `shouldBe` PaletteModeCommands
            maxRecentCommands `shouldBe` 32

        it "integrates ScQuickSwitcher (Mod+Alt+K) into the 37-shortcut catalog without hijacking Mod+P print or conflicting with any existing binding" $ do
            shortcutIdToKey ScQuickSwitcher `shouldBe` "quick_switcher"
            shortcutIdFromKey "quick_switcher" `shouldBe` Just ScQuickSwitcher
            encodeShortcutTarget (TargetBuiltin ScQuickSwitcher) `shouldBe` "builtin:quick_switcher"
            parseShortcutTarget "builtin:quick_switcher" `shouldBe` Just (TargetBuiltin ScQuickSwitcher)
            decodeEditorEventJson "{\"type\":\"openQuickSwitcher\"}" `shouldBe` Right EvtOpenQuickSwitcher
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
                length allIds `shouldBe` 37

            -- App.hs closes overflow menus and avoids unnecessary preview/stats/selectedDoc work on EvtOpenQuickSwitcher
            (env, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 204 "")))
                (pure (Right []))
                (pure FilePickCancelled)
            authBase <- mkAuthenticatedState
            let stWithMenus :: ClientState
                stWithMenus = authBase { headerMenuOpen = True, toolbarMenuOpen = True }
            (stAfterEvt, _) <- runActionQueue env [EditorEventReceived EvtOpenQuickSwitcher] stWithMenus
            stAfterEvt.headerMenuOpen `shouldBe` False
            stAfterEvt.toolbarMenuOpen `shouldBe` False

recordingTransport ::
       IORef (Maybe HttpRequest)
    -> Either Text HttpResponse
    -> HttpTransport
recordingTransport ref fixedResult = HttpTransport $ \ req -> do
    writeIORef ref (Just req)
    pure fixedResult

encodeStrict :: Aeson.ToJSON a => a -> ByteString
encodeStrict = LazyBS.toStrict . Aeson.encode

sampleUtcTime :: UTCTime
sampleUtcTime = UTCTime (fromGregorian 2026 11 20) (secondsToDiffTime (9 * 3600 + 30 * 60))

sampleLaterUtcTime :: UTCTime
sampleLaterUtcTime = UTCTime (fromGregorian 2026 11 20) (secondsToDiffTime (9 * 3600 + 35 * 60))

mkSampleDocument :: Text -> Text -> IO Document
mkSampleDocument rawId rawTitle = do
    docId    <- expectRight (mkDocumentId rawId)
    docTitle <- expectRight (mkDocumentTitle rawTitle)
    pure Document
        { id        = docId
        , title     = docTitle
        , body      = DocumentBody "# 見出し\n本文"
        , format    = FormatMarkdown
        , folder    = Nothing
        , tags      = emptyTagSet
        , revision  = initialRevisionNumber
        , createdAt = sampleUtcTime
        , updatedAt = sampleUtcTime
        , deletedAt = Nothing
        }

expectRight :: Show e => Either e a -> IO a
expectRight (Right val) = pure val
expectRight (Left err)  = do
    expectationFailure ("Expected Right, got Left: " <> show err)
    fail ("Expected Right, got Left: " <> show err)

isLeftEither :: Either a b -> Bool
isLeftEither (Left _)  = True
isLeftEither (Right _) = False

withDocBody :: DocumentBody -> Document -> Document
withDocBody nextBody doc = Document
    { id        = doc.id
    , title     = doc.title
    , body      = nextBody
    , format    = doc.format
    , folder    = doc.folder
    , tags      = doc.tags
    , revision  = doc.revision
    , createdAt = doc.createdAt
    , updatedAt = doc.updatedAt
    , deletedAt = doc.deletedAt
    }

withDocDeletedAt :: Maybe UTCTime -> Document -> Document
withDocDeletedAt mDel doc = Document
    { id        = doc.id
    , title     = doc.title
    , body      = doc.body
    , format    = doc.format
    , folder    = doc.folder
    , tags      = doc.tags
    , revision  = doc.revision
    , createdAt = doc.createdAt
    , updatedAt = doc.updatedAt
    , deletedAt = mDel
    }

withDocUpdatedAt :: UTCTime -> Document -> Document
withDocUpdatedAt ts doc = Document
    { id        = doc.id
    , title     = doc.title
    , body      = doc.body
    , format    = doc.format
    , folder    = doc.folder
    , tags      = doc.tags
    , revision  = doc.revision
    , createdAt = doc.createdAt
    , updatedAt = ts
    , deletedAt = doc.deletedAt
    }

withDocRevision :: RevisionNumber -> Document -> Document
withDocRevision rev doc = Document
    { id        = doc.id
    , title     = doc.title
    , body      = doc.body
    , format    = doc.format
    , folder    = doc.folder
    , tags      = doc.tags
    , revision  = rev
    , createdAt = doc.createdAt
    , updatedAt = doc.updatedAt
    , deletedAt = doc.deletedAt
    }

expectPureTagSet :: Tag -> TagSet
expectPureTagSet t = case mkTagSet [t] of
    Right ts -> ts
    Left _   -> emptyTagSet

withDraftTitle :: Text -> EditorDraft -> EditorDraft
withDraftTitle nextTitle d = EditorDraft
    { titleInput  = nextTitle
    , body        = d.body
    , format      = d.format
    , folderInput = d.folderInput
    , tagsInput   = d.tagsInput
    }

withDraftBody :: DocumentBody -> EditorDraft -> EditorDraft
withDraftBody nextBody d = EditorDraft
    { titleInput  = d.titleInput
    , body        = nextBody
    , format      = d.format
    , folderInput = d.folderInput
    , tagsInput   = d.tagsInput
    }

withDraftFormat :: DocumentFormat -> EditorDraft -> EditorDraft
withDraftFormat nextFmt d = EditorDraft
    { titleInput  = d.titleInput
    , body        = d.body
    , format      = nextFmt
    , folderInput = d.folderInput
    , tagsInput   = d.tagsInput
    }

withDraftFolder :: Text -> EditorDraft -> EditorDraft
withDraftFolder nextFolder d = EditorDraft
    { titleInput  = d.titleInput
    , body        = d.body
    , format      = d.format
    , folderInput = nextFolder
    , tagsInput   = d.tagsInput
    }

withDraftTags :: Text -> EditorDraft -> EditorDraft
withDraftTags nextTags d = EditorDraft
    { titleInput  = d.titleInput
    , body        = d.body
    , format      = d.format
    , folderInput = d.folderInput
    , tagsInput   = nextTags
    }

withFilterStatus :: DocumentStatusFilter -> FilterState -> FilterState
withFilterStatus nextStatus flt = FilterState
    { status            = nextStatus
    , searchInput       = flt.searchInput
    , selectedTag       = flt.selectedTag
    , selectedFolder    = flt.selectedFolder
    , includeSubfolders = flt.includeSubfolders
    , sortOrder         = flt.sortOrder
    }

mkTestSearchPanel :: Text -> Int -> Int -> Maybe Text -> SearchPanelState
mkTestSearchPanel q cnt act err = SearchPanelState
    { isOpen        = True
    , showReplace   = False
    , query         = q
    , replacement   = ""
    , caseSensitive = False
    , wholeWord     = False
    , useRegex      = False
    , matchCount    = cnt
    , activeMatch   = act
    , matchCapped   = False
    , regexError    = err
    }

mkMockClientEnv ::
       (HttpRequest -> IO (Either Text HttpResponse))
    -> IO (ClientEnv, IORef [HttpRequest], IORef [EditorCommand])
mkMockClientEnv handler = do
    (env, reqRef, cmdRef, _, _, _) <- mkFullMockClientEnv handler (pure (Right [])) (pure FilePickCancelled)
    pure (env, reqRef, cmdRef)

mkFullMockClientEnv ::
       (HttpRequest -> IO (Either Text HttpResponse))
    -> IO (Either Text [StoredDraft])
    -> IO FilePickResult
    -> IO
        ( ClientEnv
        , IORef [HttpRequest]
        , IORef [EditorCommand]
        , IORef [StoredDraft]
        , IORef [DocumentId]
        , IORef [ExportSpec]
        )
mkFullMockClientEnv handler listDraftsIo pickFileIo = do
    reqRef <- newIORef []
    cmdRef <- newIORef []
    savedDraftsRef <- newIORef []
    deletedIdsRef <- newIORef []
    exportsRef <- newIORef []
    bulkStreamRef <- newIORef (1 :: Int, Map.empty :: Map.Map Int (Text, [Text], Int))
    let transport :: HttpTransport
        transport = HttpTransport $ \ req -> do
            modifyIORef' reqRef (\ xs -> xs <> [req])
            handler req

        client :: ApiClient
        client = ApiClient
            { baseUrl        = defaultApiBaseUrl
            , transport      = transport
            , expectedUserId = Nothing
            }

        storage :: DraftStorage
        storage = DraftStorage
            { scheduleSaveDraft     = \ sd -> modifyIORef' savedDraftsRef (\ xs -> xs <> [sd])
            , scheduleSaveDraftMeta = \ sd -> modifyIORef' savedDraftsRef (\ xs -> xs <> [sd])
            , saveDraftImmediately  = \ sd -> modifyIORef' savedDraftsRef (\ xs -> xs <> [sd])
            , setActiveDraftContext = \ _ -> pure ()
            , deleteStoredDraft     = \ _ did -> modifyIORef' deletedIdsRef (\ xs -> xs <> [did])
            , listStoredDrafts      = listDraftsIo
            }

        transfer :: FileTransferClient
        transfer = FileTransferClient
            { exportFile = \ exportSpec -> do
                modifyIORef' exportsRef (\ xs -> xs <> [exportSpec])
                pure (Right ())
            , pickImportFile = pickFileIo
            , beginBulkExport = \ exportedAt -> do
                (nextH, active) <- readIORef bulkStreamRef
                let fName :: Text
                    fName = buildBulkExportFileName exportedAt
                    hdr :: Text
                    hdr = encodeBulkExportHeader exportedAt
                writeIORef bulkStreamRef (nextH + 1, Map.insert nextH (fName, [hdr], 0) active)
                pure (Right nextH)
            , appendBulkExportDoc = \ h doc -> do
                (nextH, active) <- readIORef bulkStreamRef
                case Map.lookup h active of
                    Nothing -> pure (Left "Bulk export session not found")
                    Just (fName, chunks, cnt) -> do
                        let sep :: [Text]
                            sep = ["," | cnt > 0]
                            nextChunks :: [Text]
                            nextChunks = chunks <> sep <> [encodeBulkExportDocJson doc]
                        writeIORef bulkStreamRef (nextH, Map.insert h (fName, nextChunks, cnt + 1) active)
                        pure (Right ())
            , finishBulkExport = \ h docCnt -> do
                (nextH, active) <- readIORef bulkStreamRef
                case Map.lookup h active of
                    Nothing -> pure (Left "Bulk export session not found")
                    Just (fName, chunks, _) -> do
                        writeIORef bulkStreamRef (nextH, Map.delete h active)
                        let fullJson :: Text
                            fullJson = Txt.concat (chunks <> [encodeBulkExportFooter docCnt])
                        modifyIORef' exportsRef (\ xs -> xs <> [ExportSpec fName "application/json;charset=utf-8" fullJson])
                        pure (Right ())
            , abortBulkExport = \ h -> do
                (nextH, active) <- readIORef bulkStreamRef
                writeIORef bulkStreamRef (nextH, Map.delete h active)
            , copyText = \ _ -> pure (Right ())
            }

        env :: ClientEnv
        env = ClientEnv
            { apiClient          = client
            , extensions         = bundledExtensions
            , messages           = jaMessages
            , sendEditorCmd      = \ cmd -> modifyIORef' cmdRef (\ xs -> xs <> [cmd])
            , consumePendingBody = pure Nothing
            , delayMs            = \ _ -> pure ()
            , noticeTimer        = noopNoticeTimerClient
            , diagnostics        = noopSystemDiagnosticsClient
            , draftStorage       = storage
            , offlineStore       = noopOfflineStore
            , fileTransfer       = transfer
            , getCurrentUtcTime  = pure sampleLaterUtcTime
            , router             = noopBrowserRouter defaultAppBasePath
            }
    pure (env, reqRef, cmdRef, savedDraftsRef, deletedIdsRef, exportsRef)

runUpdateStep ::
       ClientEnv
    -> ClientAction
    -> ClientState
    -> IO (ClientState, [ClientAction])
runUpdateStep env action state = do
    let info = mkComponentInfo 0 0 jsNull () ()
        (nextState, schedules) = runEffect (updateClient env action) info state
    emittedRef <- newIORef []
    let sink :: ClientAction -> IO ()
        sink act = modifyIORef' emittedRef (\ xs -> xs <> [act])
    mapM_ (runSchedule sink) schedules
    emitted <- readIORef emittedRef
    pure (nextState, emitted)
  where
    runSchedule :: (ClientAction -> IO ()) -> Schedule () ClientAction -> IO ()
    runSchedule sink (Schedule _ actionIo) = actionIo sink
    runSchedule _    _                     = pure ()

runActionQueue ::
       ClientEnv
    -> [ClientAction]
    -> ClientState
    -> IO (ClientState, [ClientAction])
runActionQueue _ [] state = pure (state, [])
runActionQueue env (act : rest) state = do
    (nextState, emitted) <- runUpdateStep env act state
    runActionQueue env (rest <> emitted) nextState

mkSampleUserId :: Text -> IO UserId
mkSampleUserId = expectRight . mkUserId

mkSampleCsrfToken :: IO CsrfToken
mkSampleCsrfToken = expectRight (mkCsrfToken "47DEQpj8HBSa-_TImW-5JCeuQeRkm5NMpJWZG3hSuFU")

mkSampleAuthSession :: Text -> Text -> Maybe Text -> IO AuthSessionResponse
mkSampleAuthSession rawUid rawUsername mRawDisplay = do
    uid   <- mkSampleUserId rawUid
    uname <- expectRight (mkUsername rawUsername)
    mDisp <- traverse (expectRight . mkDisplayName) mRawDisplay
    csrf  <- mkSampleCsrfToken
    pure AuthSessionResponse
        { user = UserProfile
            { id          = uid
            , username    = uname
            , displayName = mDisp
            , createdAt   = sampleUtcTime
            }
        , csrfToken        = csrf
        , sessionExpiresAt = Nothing
        }

mkAuthenticatedState :: IO ClientState
mkAuthenticatedState = do
    session <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
    pure (mkAuthenticatedStateFor session)

mkAuthenticatedStateFor :: AuthSessionResponse -> ClientState
mkAuthenticatedStateFor session =
    (initialClientState bundledExtensions)
        { connectionStatus = ConnOnline
        , authState        = AuthAuthenticated session
        , authSessionSeq   = 1
        }
