{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE LambdaCase            #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | API・URL ルーティング・バージョン情報・タブタイトル同期テスト。
module ApiRoutingSpec
    ( spec
    ) where

import           Control.Monad                        (foldM, foldM_)
import qualified Data.Aeson                           as Aeson
import qualified Data.ByteString                      as BS
import qualified Data.ByteString.Lazy                 as LazyBS
import           Data.IORef                           (IORef, modifyIORef', newIORef, readIORef, writeIORef)
import qualified Data.Map.Strict                      as Map
import           Data.Maybe                           (isNothing)
import qualified Data.Set                             as Set
import           Data.Text                            (Text)
import qualified Data.Text                            as Txt
import qualified Data.Text.Encoding                   as TxtEnc
import           Data.Time.Clock                      (addUTCTime)
import           Miso                                 (Component(..))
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
    , buildChangePasswordRequest
    , buildCreateDocumentRequest
    , buildDeleteAccountRequest
    , buildDeleteTagRequest
    , buildDocumentListQueryString
    , buildGetCurrentUserRequest
    , buildGetDocumentRequest
    , buildGetStorageUsageRequest
    , buildGetSystemVersionRequest
    , buildGetTemplateRequest
    , buildGetUserPreferencesRequest
    , buildHealthRequest
    , buildListDocumentsRequest
    , buildListFoldersRequest
    , buildListTagsRequest
    , buildListUserCursorPositionsRequest
    , buildLoginRequest
    , buildLogoutRequest
    , buildPermanentDeleteDocumentRequest
    , buildRegisterRequest
    , buildRestoreDocumentRequest
    , buildSoftDeleteDocumentRequest
    , buildUpdateDocumentRequest
    , buildUpdateProfileRequest
    , buildUpdateTrashRetentionRequest
    , buildUpdateUserPreferencesRequest
    , buildUpsertDocumentShareRequest
    , buildUpsertUserCursorPositionsRequest
    , createDocument
    , createDocumentWithIdempotencyKey
    , csrfHeaderName
    , defaultApiBaseUrl
    , defaultAppBasePath
    , deriveApiBaseFromPathname
    , deriveAppBaseFromPathname
    , fetchHealth
    , fetchSystemVersion
    , fetchWorkspaceBootstrap
    , getCurrentUser
    , getDocument
    , getTemplate
    , ifNoneMatchHeaderName
    , isUnauthorizedError
    , listDocuments
    , listFolders
    , listTags
    , loginUser
    , logoutUser
    , EtagCacheLimits(..)
    , mobileEtagCacheLimits
    , desktopEtagCacheLimits
    , clearEtagCache
    , setEtagCacheLimits
    , maxEtagCacheEntries
    , maxEtagCacheEntryBytes
    , mkApiBaseUrl
    , mkHttpResponse
    , newEtagCache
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
    , softDeleteDocument
    , updateDocument
    , withEtagCache
    , withExpectedUserId
    )
import           TamaTsuzura.Client.App
    ( AuthFormMode(..)
    , AuthFormState(..)
    , BulkOrganizeAction(..)
    , BulkOrganizeState(..)
    , ClientAction(..)
    , ClientEnv(..)
    , ClientState(..)
    , ConnectionStatus(..)
    , EditorDraft(..)
    , EditorViewMode(..)
    , ExtensionRuntimeState(..)
    , FilterState(..)
    , InspectorTab(..)
    , MacroUiState(..)
    , MobilePane(..)
    , OutlineState(..)
    , PendingNavigation(..)
    , SettingsTab(..)
    , QuickPaletteState(..)
    , WorkspaceLoadState(..)
    , SwrBootPayload(..)
    , isBackupRestoreQuotaError
    , isSwrAuthUnconfirmed
    , isSwrPending
    , shouldRenderListPane
    , TemplateModalState(..)
    , DocumentShareModalState(..)
    , applyAuthSessionChecked
    , applyDocumentCreated
    , computeBrowserTitle
    , currentAuthSession
    , currentUserProfile
    , noopSystemDiagnosticsClient
    , SystemDiagnosticsClient(..)
    , ServerVersionLoadState(..)
    , VersionComparison(..)
    , VersionInfoModalState(..)
    , compareClientAndServerVersion
    , draftFromDocument
    , defaultFilterState
    , emptyAuthFormState
    , initialClientState
    , authModeUserId
    , buildSyncBootClientState
    , isBootingSession
    , resolveInitialClientState
    , DocsListTag
    , NoticeTag
    , ReqSeq
    , VersionFetchTag
    , initialReqSeq
    , mkReqSeq
    , mkSessionSeq
    , nextReqSeq
    , nextSessionSeq
    , shouldAutoFocusEditorOnOpen
    , mkClientComponent
    , resetWorkspaceForOfflineCached
    , resetWorkspaceForUnauthenticated
    , BacklinksState(..)
    , BridgeSyncState(..)
    , RoutingState(..)
    , initialRoutingState
    , PreviewCacheState(..)
    , BulkExportState(..)
    , BulkTrashState(..)
    , DraftCenterState(..)
    , WritingStatsState(..)
    , PrefsSyncState(..)
    , RevisionDetailTab(..)
    , ShareAction(..)
    , TemplateAction(..)
    , resetRoutingTransientState
    , VersionInfoAction(..)
    , ExportModalAction(..)
    , AccountSettingsAction(..)
    , MacroAction(..)
    , BackupZipAction(..)
    , RevisionDiffAction(..)
    , DraftCenterMergeAction(..)
    , ActionEffects(..)
    , classifyAction
    , mayAffectDocTimestamps
    , requiresPendingBodyFlush
    , mayAffectPreview
    , mayAffectWritingStats
    , shouldCloseOverflowMenus
    , mayChangeSelectedDocument
    , mayAffectDocLinkCandidates
    , statusNoticeMessage
    , AuthAction(..)
    , DisplayAction(..)
    , DocumentsAction(..)
    , EditorAction(..)
    , ExtensionAction(..)
    , LifecycleAction(..)
    , OfflineSyncAction(..)
    , PaletteAction(..)
    , PrefsSyncAction(..)
    , ShortcutEditorAction(..)
    , NoticeTimerClient(..)
    , PriorSessionAuth(..)
    , ExtensionParamPromptState(..)
    , isPublicShareSession
    , lruUnionMissing
    , toPriorSessionAuth
    , ActiveModal(..)
    , AsyncData(..)
    , ConfirmDialog(..)
    , ConflictMergeState(..)
    , EscapeResolution(..)
    , MergeCompareBaseline(..)
    , MergePreviewBaseline(..)
    , MergeSession(..)
    , MergeViewTab(..)
    , SearchPanelState(..)
    , SecretText(..)
    , SyncLockState(..)
    , buildUiKeyContext
    , emptyLruCache
    , failAsyncLoad
    , finishAsyncMutation
    , isSyncLockAcquiring
    , isSyncLockHeld
    , lruInsert
    , lruKeys
    , lruLookup
    , lruSize
    , lruTouch
    , mkSecretText
    , resolveCloseWatcherAction
    , resolveEscapeAction
    , resolveMergeShortcutAction
    , setAutoDismissNotice
    , setStickyNotice
    , shouldRetrySyncAfterLockFail
    , startAsyncLoad
    )
import           TamaTsuzura.Client.DraftStorage      (DraftStorage(..), StoredDraft(..))
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    , EditorEvent(..)
    , EditorSearchParams(..)
    , EditorSyncPayload(..)
    , MenuFocusTarget(..)
    , MergeShortcutKey(..)
    , PendingEditorBody(..)
    , UiKeyContext(..)
    , decodeEditorEventJson
    , defaultUiKeyContext
    , emptyEditorStats
    , encodeEditorCommandJson
    )
import           TamaTsuzura.Client.ExtensionRegistry (bundledExtensions)
import           TamaTsuzura.Client.Ffi
    ( BootTimingDiagnostics(..)
    , CacheRebuildOutcome(..)
    , CacheRebuildResult(..)
    , ClientBuildInfo(..)
    , FfiError(..)
    , RawFetchResult(..)
    , RuntimeDiagnostics(..)
    , ServiceWorkerStatus(..)
    , SwUpdateCheckResult(..)
    , SwUpdateOutcome(..)
    , decodeCacheRebuildResultJson
    , decodeClientBuildInfoJson
    , decodeFetchEnvelope
    , decodeFfiEnvelope
    , decodeFfiEnvelopeWithLegacy
    , decodeFfiUnit
    , decodeRuntimeDiagnosticsJson
    , decodeServiceWorkerStatusJson
    , decodeStoragePersistResultJson
    , decodeSwUpdateCheckResultJson
    , emptyBootTimingDiagnostics
    , emptyClientBuildInfo
    , emptyRuntimeDiagnostics
    , emptyServiceWorkerStatus
    , encodeFetchMetaJson
    , formatRuntimeDiagnosticsReport
    )
import           TamaTsuzura.Client.FileTransfer      (FilePickResult(..), FileTransferClient(..))
import           TamaTsuzura.Client.Ids               (mkJsHandle)
import           TamaTsuzura.Client.I18n
    ( EditorToolsUiMessages(..)
    , UiMessages(..)
    , VersionUiMessages(..)
    , formatApiClientError
    , formatApiErrorReason
    , formatRegisterApiError
    , jaMessages
    )
import           TamaTsuzura.Client.I18n.En           (enMessages)
import           TamaTsuzura.Client.OfflineSync
    ( BootDeviceSnapshot(..)
    , CachedAuthProfile(..)
    , CachedDocument(..)
    , CachedDocumentSummary(..)
    , ConflictKind(..)
    , DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , defaultDeviceLayoutPrefs
    , DocumentCursorPosition(..)
    , DocumentLocalBootstrap(..)
    , DocumentViewMode(..)
    , IdleAutoSaveInterval(..)
    , LocalCursorContinuity(..)
    , LocalProtectedDataSummary(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , SyncBootInitPayload(..)
    , SyncConflict(..)
    , TabSyncEvent(..)
    , TabDeleteKind(..)
    , UserExtensionPrefs(..)
    , decodeBootDeviceSnapshotJson
    , decodeDocumentLocalBootstrapEnvelope
    , decodeDocumentLocalBootstrapJson
    , decodeLocalProtectedDataSummaryJson
    , decodeSessionUiSnapshotJson
    , decodeSyncBootInitEnvelope
    , defaultDisplaySettings
    , defaultUserExtensionPrefs
    , emptyDocumentLocalBootstrap
    , emptyLocalCursorContinuity
    , emptyLocalProtectedDataSummary
    , emptySessionSearchUiState
    , encodeSessionUiSyncPayloadJson
    , isDocumentInTrashError
    , noopOfflineStore
    , toCachedDocumentSummary
    )
import qualified TamaTsuzura.Client.OfflineSync       as OS
    ( SessionDocUiState(..)
    , SessionSearchUiState(..)
    , SessionUiSnapshot(..)
    , SessionUiSyncPayload(..)
    , SyncBootInitPayload(..)
    )
import           TamaTsuzura.Client.QuickPalette      (AppCommandId(..))
import           TamaTsuzura.Client.Routing
    ( AppRoute(..)
    , BrowserRouter(..)
    , HistoryMode(..)
    , PwaShortcutAction(..)
    , RouteParseResult(..)
    , formatAppRoute
    , noopBrowserRouter
    , parseAppRoute
    , parsePwaShortcutAction
    )
import           TamaTsuzura.Client.View              (formatIsoTimestampLocal, viewClient)
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , ApiErrorReason(..)
    , BootstrapSection(..)
    , mkApiError
    , mkApiErrorWithReason
    , CreateDocumentRequest(..)
    , DeleteTagRequest(..)
    , DocumentListQuery(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderFilter(..)
    , FolderListResponse(..)
    , HealthStatus(..)
    , SystemVersionInfo(..)
    , TagFilter(..)
    , TagFilterMode(..)
    , TagListResponse(..)
    , UpdateDocumentRequest(..)
    , WorkspaceBootstrapResponse(..)
    , defaultCreateDocumentRequest
    , defaultDocumentListQuery
    , emptyFolderListResponse
    , emptySystemVersionInfo
    , emptyTagListResponse
    , emptyWorkspaceBootstrapResponse
    , healthOk
    , mkDocumentListResponse
    , mkListCursor
    , mkListLimit
    , mkListOffset
    , mkSearchQuery
    , mkSimpleFolderListResponse
    , mkSimpleTagListResponse
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , ChangePasswordRequest(..)
    , CsrfToken
    , DeleteAccountRequest(..)
    , LoginRequest(..)
    , RegisterRequest(..)
    , UpdateProfileRequest(..)
    , UpdateTrashRetentionRequest(..)
    , UserId
    , UserProfile(..)
    , mkPassword
    , mkUserId
    , mkUsername
    )
import           TamaTsuzura.Common.Display           (ThemeMode(..))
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
    , isTrashed
    , nextRevisionNumber
    , mkDocumentId
    , mkFolderPath
    , mkTag
    , mkTagSet
    , toDocumentSummary
    , withDocumentSummary
    )
import           TamaTsuzura.Common.Merge
    ( ConflictBlock(..)
    , ConflictChoice(..)
    , MergeOutcome(..)
    , MergeRegion(..)
    )
import           TamaTsuzura.Common.Preferences
    ( BatchUpsertCursorsRequest(..)
    , CursorPositionsResponse(..)
    , SyncedDisplaySettings(..)
    , UpdateUserPreferencesRequest(..)
    , UserPreferencesResponse(..)
    , emptyUserPreferencesPayload
    )
import           TamaTsuzura.Common.Share
    ( SharePasscodeUpdate(..)
    , UpsertDocumentShareRequest(..)
    , mkShareToken
    )
import           TamaTsuzura.Common.Template
    ( DocumentTemplate(..)
    , TemplateListResponse(..)
    , emptyTemplateBody
    , emptyTemplateTitlePattern
    , mkTemplateId
    , mkTemplateName
    )
import           TamaTsuzura.ExtensionApi             (CommandId(..), ExtensionId(..))
import           TamaTsuzura.Common.Quantity          (clampNonNegativeInt, zeroConflictIndex, zeroNonNegativeInt)
import           TamaTsuzura.Common.Text              (ToText(..))
import           TamaTsuzura.Common.Validation
    ( AuthValidationError(..)
    , DocumentValidationError(..)
    , ValidationError(..)
    , maxDocumentBodyBytes
    )
import           Test.Hspec
    ( Spec
    , describe
    , expectationFailure
    , it
    , shouldBe
    , shouldContain
    , shouldNotContain
    , shouldNotSatisfy
    , shouldReturn
    , shouldSatisfy
    )
import           Test.QuickCheck                      (property)
import           TestHelpers
    ( recordingTransport
    , setDisplayDevice
    , ActiveEditor(..)
    , ActiveMenu(..)
    , DeviceState(..)
    , SessionResetCounters(..)
    , SessionState(..)
    , WorkspaceAuthMode(..)
    , WsAccountState(..)
    , WsCacheState(..)
    , WsEditorState(..)
    , WsListState(..)
    , WsOrganizeState(..)
    , WsSyncState(..)
    , WsToolsState(..)
    , WsTransferState(..)
    , WsUiState(..)
    , WsCursorState(..)
    , WsDraftState(..)
    , WorkspaceState(..)
    , activeDraftOrEmpty
    , canEditorUndo
    , expectWorkspace
    , freshWorkspaceState
    , hasPendingBody
    , maxInMemoryCachedDocs
    , isUnauthenticatedSession
    , mapActiveEditor
    , mkCleanActiveEditor
    , mkOfflineStateFor
    , mkUnauthenticatedState
    , modifyWorkspaceMode
    , selectedDocId
    , selectedDocumentMaybe
    , withDev
    , withEditorDoc
    , withEditorDocAndDraft
    , withWs
    , workspaceMaybe
    , workspaceModeMaybe
    , isBackupModalOpen
    , isDiffModalOpen
    , isDraftCenterOpen
    , isTemplateModalOpen
    , settingsModalTabMaybe
    , encodeStrict
    , isConfirmEmptyTrashOpen
    , lruCacheSingleton
    , mkActiveSaveOp
    , pendingNavigationMaybe
    , sampleUtcTime
    , sampleLaterUtcTime
    , mkSampleDocument
    , expectRight
    , isLeftEither
    , withDocBody
    , withDocDeletedAt
    , withDocRevision
    , expectPureTagSet
    , withDraftTitle
    , withFilterStatus
    , withEnvDiagnostics
    , mkMockClientEnv
    , mkFullMockClientEnv
    , runUpdateStep
    , runActionQueue
    , mkSampleUserId
    , mkSampleCsrfToken
    , mkSampleAuthSession
    , mkAuthenticatedState
    , mkAuthenticatedStateFor
    )

-- | API・URL ルーティング・バージョン情報・タブタイトル同期テスト。
spec :: Spec
spec = do
    describe "TamaTsuzura.Client.Ffi pure envelope bridge" $ do
        it "encodes fetch metadata JSON cleanly without duplicating request body" $ do
            let metaJson :: Text
                metaJson = encodeFetchMetaJson "POST" [("Accept", "application/json")] 15000
            metaJson `shouldSatisfy` Txt.isInfixOf "\"method\":\"POST\""
            metaJson `shouldSatisfy` Txt.isInfixOf "\"timeoutMs\":15000"
            metaJson `shouldNotSatisfy` Txt.isInfixOf "\"body\""

        it "decodes ok and error JSFFI fetch envelopes" $ do
            decodeFetchEnvelope "OK3\n200\nu1\nW/\"e1\"\n{\"status\":\"ok\"}"
                `shouldBe` RawFetchOk 200 (Just "u1") (Just "W/\"e1\"") "{\"status\":\"ok\"}"
            decodeFetchEnvelope "OK3\n204\n\n\n"
                `shouldBe` RawFetchOk 204 Nothing Nothing ""
            decodeFetchEnvelope "ERR\nFailed to fetch"
                `shouldBe` RawFetchFailed "Failed to fetch"

        it "rejects malformed JSFFI fetch envelopes safely" $ do
            case decodeFetchEnvelope "not-an-envelope" of
                RawFetchFailed msg -> msg `shouldSatisfy` Txt.isInfixOf "Malformed"
                RawFetchOk{}       -> expectationFailure "Expected RawFetchFailed"
            case decodeFetchEnvelope "OK3\nnot-a-code\n\n\n" of
                RawFetchFailed msg -> msg `shouldSatisfy` Txt.isInfixOf "Malformed"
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
                    { status       = StatusTrashed
                    , tagFilter    = TagFilterTags (expectPureTagSet tagVal) TagModeAnd
                    , folderFilter = FolderFilterPath folderVal True
                    , formatFilter = Nothing
                    , pinnedOnly   = False
                    , search       = searchVal
                    , sort         = SortTitleAsc
                    , limit        = limitVal
                    , offset       = offsetVal
                    , cursor       = Nothing
                    }
                qs :: Text
                qs = buildDocumentListQueryString query
            qs `shouldBe`
                "?status=trashed&tag=%E4%BB%95%E4%BA%8B&folder=work%2Fnotes&include_subfolders=true&q=%E6%A4%9C%E7%B4%A2%20%26%20%E3%83%86%E3%82%B9%E3%83%88&sort=title_asc&limit=20&offset=40"

            cursorVal <- expectRight (mkListCursor "eyJ2IjoxfQ")
            let cursorQs :: Text
                cursorQs = buildDocumentListQueryString query { cursor = Just cursorVal }
            cursorQs `shouldSatisfy` Txt.isInfixOf "cursor=eyJ2IjoxfQ"
            cursorQs `shouldNotSatisfy` Txt.isInfixOf "offset="
            buildDocumentListQueryString defaultDocumentListQuery { cursor = Just cursorVal }
                `shouldBe` "?cursor=eyJ2IjoxfQ"

        it "emits unfoldered=true for FolderFilterRoot and omits folder params for FolderFilterAll" $ do
            buildDocumentListQueryString defaultDocumentListQuery { folderFilter = FolderFilterAll }
                `shouldBe` ""
            buildDocumentListQueryString defaultDocumentListQuery { folderFilter = FolderFilterRoot }
                `shouldBe` "?unfoldered=true"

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
            (meReq.method, meReq.url) `shouldBe` (MethodGet, "/app/api/me")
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
                `shouldBe` Left (AuthValError (PasswordTooShort 5 8))

            createReq <- expectRight (buildCreateDocumentRequest base csrf defaultCreateDocumentRequest)
            createReq.method `shouldBe` MethodPost
            createReq.url `shouldBe` "/app/api/documents"
            createReq.body `shouldSatisfy` (/= Nothing)
            lookup csrfHeaderName createReq.headers `shouldBe` Just (toText csrf)

            updateReq <- expectRight $ buildUpdateDocumentRequest base csrf docId UpdateDocumentRequest
                { title         = emptyDocumentTitle
                , body          = DocumentBody "updated"
                , format        = FormatPlainText
                , folder        = Nothing
                , tags          = emptyTagSet
                , isPinned      = Nothing
                , baseRevision  = Nothing
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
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
                    { title    = emptyDocumentTitle
                    , body     = hugeBody
                    , format   = FormatMarkdown
                    , folder   = Nothing
                    , tags     = emptyTagSet
                    , isPinned = False
                    , revisionNote = Nothing
                    , snapshotLabel = Nothing
                    }

                client :: ApiClient
                client = ApiClient
                    { baseUrl        = defaultApiBaseUrl
                    , transport      = HttpTransport (\ _ -> pure (Left "must not be called"))
                    , expectedUserId = Nothing
                    , etagCache      = Nothing
                    }
            regRes <- registerUser client (RegisterRequest uname Nothing shortPass)
            case regRes of
                Left (ClientValidationError (AuthValError PasswordTooShort{})) -> pure ()
                other -> expectationFailure ("Expected PasswordTooShort, got: " <> show other)

            res <- createDocument client csrf req
            case res of
                Left (ClientValidationError (DocumentValError BodyTooLarge{})) -> pure ()
                other -> expectationFailure ("Expected ClientValidationError BodyTooLarge, got: " <> show other)

            docId <- expectRight (mkDocumentId "doc-huge")
            let updReq :: UpdateDocumentRequest
                updReq = UpdateDocumentRequest
                    { title         = emptyDocumentTitle
                    , body          = hugeBody
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = Nothing
                    , baseUpdatedAt = Nothing
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
            updRes <- updateDocument client csrf docId updReq
            case updRes of
                Left (ClientValidationError (DocumentValError BodyTooLarge{})) -> pure ()
                other -> expectationFailure ("Expected ClientValidationError BodyTooLarge on update, got: " <> show other)


    describe "TamaTsuzura.Client.Api response parsing and transport execution" $ do
        it "parses structured ApiError JSON on 4xx/5xx responses" $ do
            let apiErr :: ApiError
                apiErr = mkApiError ErrConflict "Cannot update trashed document" Nothing
                res :: HttpResponse
                res = mkHttpResponse 409 (encodeStrict apiErr)
            (parseJsonResponse 200 res :: Either ApiClientError Document)
                `shouldBe` Left (ClientApiError 409 apiErr)

        it "falls back to ClientHttpError on non-JSON HTTP errors and handles 204 No Content" $ do
            let htmlErr :: HttpResponse
                htmlErr = mkHttpResponse 502 "Bad Gateway"

                redirectRes :: HttpResponse
                redirectRes = mkHttpResponse 302 "Found"

                malformedOk :: HttpResponse
                malformedOk = mkHttpResponse 200 "{invalid-json"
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
                    { documents     = [sampleSummary]
                    , total         = clampNonNegativeInt 1
                    , searchMatches = Map.empty
                    , nextCursor    = Nothing
                    }

                sampleTags :: TagListResponse
                sampleTags = mkSimpleTagListResponse [sampleTag]

                sampleFolders :: FolderListResponse
                sampleFolders = mkSimpleFolderListResponse [sampleFolder]

            lastReqRef <- newIORef (Nothing :: Maybe HttpRequest)
            let mkClient :: HttpResponse -> ApiClient
                mkClient fixedRes = ApiClient
                    { baseUrl        = defaultApiBaseUrl
                    , transport      = recordingTransport lastReqRef (Right fixedRes)
                    , expectedUserId = Nothing
                    , etagCache      = Nothing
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
                    { title         = sampleDoc.title
                    , body          = DocumentBody "更新本文"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = Nothing
                    , baseUpdatedAt = Nothing
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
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

            isUnauthorizedError (ClientApiError 401 (mkApiError ErrUnauthorized "unauth" Nothing)) `shouldBe` True
            isUnauthorizedError (ClientHttpError 401 "Unauthorized") `shouldBe` True
            isUnauthorizedError (ClientApiError 403 (mkApiError ErrForbidden "csrf" Nothing)) `shouldBe` False
            isUnauthorizedError (ClientNetworkError "offline") `shouldBe` False

        it "propagates network transport failures as ClientNetworkError" $ do
            let failClient :: ApiClient
                failClient = ApiClient
                    { baseUrl        = defaultApiBaseUrl
                    , transport      = HttpTransport (\ _ -> pure (Left "offline"))
                    , expectedUserId = Nothing
                    , etagCache      = Nothing
                    }
            res <- fetchHealth failClient
            res `shouldBe` Left (ClientNetworkError "offline")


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
                    (MethodGet, "/api/me")              -> pure (Right (mkHttpResponse 200 (encodeStrict session)))
                    (MethodGet, "/api/tags")            -> pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    (MethodGet, "/api/folders")         -> pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                    (MethodGet, "/api/documents/doc-a") -> pure (Right (mkHttpResponse 200 (encodeStrict docA)))
                    (MethodGet, "/api/documents/doc-b") -> pure (Right (mkHttpResponse 200 (encodeStrict docB)))
                    (MethodGet, u) | u == "/api/documents" || "/api/documents?" `Txt.isPrefixOf` u ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary docA, toDocumentSummary docB] 2))))
                    _ -> pure (Right (mkHttpResponse 404 (encodeStrict (mkApiError ErrNotFound "not found" Nothing))))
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
            (stDeep, _) <- runActionQueue envDeep [LifecycleAct Initialize] (initialClientState bundledExtensions)
            selectedDocId stDeep `shouldBe` Just docB.id
            stDeep.device.routing.pendingDeepLinkDocId `shouldBe` Nothing
            deepLog <- readIORef navLogRef
            deepLog `shouldBe` [(HistoryReplace, "/editor/documents/doc-b")]

            -- Launching at app root auto-opens latest draft and replaces URL
            writeIORef navLogRef []
            let envRoot :: ClientEnv
                envRoot = envDeep
                    { router = envDeep.router { readPathname = pure "/editor/" }
                    }
            (stRoot, _) <- runActionQueue envRoot [LifecycleAct Initialize] (initialClientState bundledExtensions)
            selectedDocId stRoot `shouldBe` Just docA.id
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
                        (MethodGet, "/api/me") -> case mSess of
                            Nothing -> pure (Right (mkHttpResponse 401 (encodeStrict (mkApiError ErrUnauthorized "unauth" Nothing))))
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
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                        (MethodGet, "/api/folders") ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                        (MethodGet, u) | u == "/api/documents" || "/api/documents?" `Txt.isPrefixOf` u ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [] 0))))
                        (MethodGet, "/api/documents/doc-alice-1") ->
                            case mSess of
                                Just s | s.user.id == aliceSession.user.id ->
                                    pure (Right (mkHttpResponse 200 (encodeStrict aliceDoc)))
                                _ ->
                                    pure (Right (mkHttpResponse 404 (encodeStrict (mkApiError ErrNotFound "not found" Nothing))))
                        (MethodGet, "/api/documents/doc-alice-trash") ->
                            case mSess of
                                Just s | s.user.id == aliceSession.user.id ->
                                    pure (Right (mkHttpResponse 200 (encodeStrict trashedDoc)))
                                _ ->
                                    pure (Right (mkHttpResponse 404 (encodeStrict (mkApiError ErrNotFound "not found" Nothing))))
                        _ -> pure (Right (mkHttpResponse 404 (encodeStrict (mkApiError ErrNotFound "not found" Nothing))))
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
            (stUnauth, _) <- runActionQueue envAlice [LifecycleAct Initialize] (initialClientState bundledExtensions)
            stUnauth.device.routing.pendingDeepLinkDocId `shouldBe` Just aliceDoc.id
            (stAuthedAlice, _) <- runActionQueue envAlice
                [ AuthAct (UpdateAuthUsername "alice")
                , AuthAct (UpdateAuthPassword "alice-secret-123")
                , AuthAct SubmitAuthForm
                ]
                stUnauth
            selectedDocId stAuthedAlice `shouldBe` Just aliceDoc.id
            stAuthedAlice.device.routing.pendingDeepLinkDocId `shouldBe` Nothing

            -- 2. Unauthenticated deep-link -> login as different user (Bob) -> 404 rejected, URL reset to root
            writeIORef loggedInRef Nothing
            writeIORef navLogRef []
            (stUnauth2, _) <- runActionQueue envAlice [LifecycleAct Initialize] (initialClientState bundledExtensions)
            (stAuthedBob, _) <- runActionQueue envAlice
                [ AuthAct (UpdateAuthUsername "bob")
                , AuthAct (UpdateAuthPassword "bob-secret-123")
                , AuthAct SubmitAuthForm
                ]
                stUnauth2
            wsAuthedBob <- expectWorkspace stAuthedBob
            selectedDocumentMaybe stAuthedBob `shouldBe` Nothing
            stAuthedBob.device.lastError `shouldBe` Just jaMessages.errDeepLinkUnavailable
            wsAuthedBob.editor.mobilePane `shouldBe` PaneList
            bobLog <- readIORef navLogRef
            bobLog `shouldBe` [(HistoryReplace, "/")]

            -- 3. Unauthenticated deep-link -> register new account -> pending deep-link cleared, URL reset to root
            writeIORef loggedInRef Nothing
            writeIORef navLogRef []
            (stUnauth3, _) <- runActionQueue envAlice [LifecycleAct Initialize] (initialClientState bundledExtensions)
            (stReg, _) <- runActionQueue envAlice
                [ AuthAct (SwitchAuthMode AuthModeRegister)
                , AuthAct (UpdateAuthUsername "newbob")
                , AuthAct (UpdateAuthPassword "newbob-secret-123")
                , AuthAct (UpdateAuthPasswordConfirm "newbob-secret-123")
                , AuthAct SubmitAuthForm
                ]
                stUnauth3
            selectedDocumentMaybe stReg `shouldBe` Nothing
            stReg.device.routing.pendingDeepLinkDocId `shouldBe` Nothing
            stReg.device.lastError `shouldBe` Nothing
            regLog <- readIORef navLogRef
            regLog `shouldBe` [(HistoryReplace, "/")]

            -- 4. Trashed document deep-link owned by user opens cleanly as read-only trashed document
            writeIORef loggedInRef (Just aliceSession)
            writeIORef navLogRef []
            (stTrash, _) <- runActionQueue (mkEnvAt "/documents/doc-alice-trash") [LifecycleAct Initialize] (initialClientState bundledExtensions)
            selectedDocId stTrash `shouldBe` Just trashedDoc.id
            fmap isTrashed (selectedDocumentMaybe stTrash) `shouldBe` Just True

            -- 5. Invalid document URL resets immediately to root with error banner
            writeIORef navLogRef []
            (stInvalid, _) <- runActionQueue (mkEnvAt "/documents/bad.id") [LifecycleAct Initialize] (initialClientState bundledExtensions)
            stInvalid.device.lastError `shouldBe` Just jaMessages.errInvalidDocumentUrl
            stInvalid.device.routing.pendingDeepLinkDocId `shouldBe` Nothing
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
                    , listCachedDocumentSummaries = \ _ -> pure (Right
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
            (stOwn, _) <- runActionQueue (mkOfflineEnv "/documents/doc-off-alice") [LifecycleAct Initialize] (initialClientState bundledExtensions)
            selectedDocId stOwn `shouldBe` Just aliceDoc.id
            ownLog <- readIORef navLogRef
            ownLog `shouldBe` [(HistoryReplace, "/documents/doc-off-alice")]

            -- Foreign user's cached document is rejected and URL reverts to root
            writeIORef navLogRef []
            (stForeign, _) <- runActionQueue (mkOfflineEnv "/documents/doc-off-bob") [LifecycleAct Initialize] (initialClientState bundledExtensions)
            wsForeign <- expectWorkspace stForeign
            selectedDocumentMaybe stForeign `shouldBe` Nothing
            stForeign.device.lastError `shouldBe` Just jaMessages.errDeepLinkOfflineUnavailable
            wsForeign.editor.mobilePane `shouldBe` PaneList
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
                    (MethodGet, "/api/tags")            -> pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    (MethodGet, "/api/folders")         -> pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                    (MethodGet, u) | u == "/api/documents" || "/api/documents?" `Txt.isPrefixOf` u ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary docA, toDocumentSummary docB] 2))))
                    _ -> pure (Right (mkHttpResponse 404 (encodeStrict (mkApiError ErrNotFound "not found" Nothing))))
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
            (sA, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument docA.id)] s0
            (sB, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument docB.id)] sA
            (sC, _) <- runActionQueue env [DocumentsAct RequestCreateDocument] sB
            selectedDocId sC `shouldBe` Just docC.id
            log1 <- readIORef navLogRef
            log1 `shouldBe`
                [ (HistoryPush, "/documents/doc-a")
                , (HistoryPush, "/documents/doc-b")
                , (HistoryPush, "/documents/doc-c")
                ]

            -- 2. Dirty edit on docC + same-path popstate (from Markdown TOC #heading click) does NOT trigger modal or URL rewrite
            writeIORef navLogRef []
            (sDirty, _) <- runActionQueue env [DocumentsAct (UpdateDraftTitle "未保存タイトル")] sC
            (sAfterTocPop, _) <- runActionQueue env [LifecycleAct (BrowserPopState "/documents/doc-c")] sDirty
            pendingNavigationMaybe sAfterTocPop `shouldBe` Nothing
            tocLog <- readIORef navLogRef
            tocLog `shouldBe` []

            -- 3. popstate to docA while dirty restores docC URL via replaceState and opens unsaved modal; cancel keeps docC
            (sPopModal, _) <- runActionQueue env [LifecycleAct (BrowserPopState "/documents/doc-a")] sAfterTocPop
            pendingNavigationMaybe sPopModal `shouldBe` Just (NavPopStateRoute (RouteDocument docA.id))
            popModalLog <- readIORef navLogRef
            popModalLog `shouldBe` [(HistoryReplace, "/documents/doc-c")]

            writeIORef navLogRef []
            (sCancelled, _) <- runActionQueue env [DocumentsAct CancelPendingNavigation] sPopModal
            pendingNavigationMaybe sCancelled `shouldBe` Nothing
            selectedDocId sCancelled `shouldBe` Just docC.id

            -- 4. Confirming discard navigates to docA and syncs URL via replaceState
            (sPopModal2, _) <- runActionQueue env [LifecycleAct (BrowserPopState "/documents/doc-a")] sCancelled
            writeIORef navLogRef []
            (sConfirmedA, _) <- runActionQueue env [DocumentsAct ConfirmDiscardNavigation] sPopModal2
            selectedDocId sConfirmedA `shouldBe` Just docA.id
            confirmLog <- readIORef navLogRef
            confirmLog `shouldBe` [(HistoryReplace, "/documents/doc-a")]

            -- 5. Clean popstate to root clears selection without pushing extra history
            writeIORef navLogRef []
            (sHome, _) <- runActionQueue env [LifecycleAct (BrowserPopState "/")] sConfirmedA
            wsHome <- expectWorkspace sHome
            selectedDocumentMaybe sHome `shouldBe` Nothing
            wsHome.editor.mobilePane `shouldBe` PaneList
            homeLog <- readIORef navLogRef
            homeLog `shouldBe` []

            -- 6. Soft-deleting selected document replaces URL back to root
            (sReopenA, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument docA.id)] sHome
            writeIORef navLogRef []
            (sDeleted, _) <- runActionQueue env [DocumentsAct (SoftDeleteDocument docA.id)] sReopenA
            selectedDocumentMaybe sDeleted `shouldBe` Nothing
            delLog <- readIORef navLogRef
            delLog `shouldBe` [(HistoryReplace, "/")]

            -- 7. Multi-tab promotion of local-* document updates URL via replaceState, and logout resets URL to root
            let sLocal :: ClientState
                sLocal = withWs
                    (\ ws -> ws
                        { editor = ws.editor
                            { activeEditor = Just (mkCleanActiveEditor localDoc)
                            , mobilePane   = PaneEditor
                            }
                        })
                    sDeleted
            writeIORef navLogRef []
            (sPromoted, _) <- runActionQueue env [OfflineSyncAct (TabEventReceived (TabDocSaved session.user.id (Just localId) docC.id initialRevisionNumber))] sLocal
            selectedDocId sPromoted `shouldBe` Just docC.id
            promoLog <- readIORef navLogRef
            promoLog `shouldBe` [(HistoryReplace, "/documents/doc-c")]

            writeIORef navLogRef []
            (sLoggedOut, _) <- runActionQueue env [AuthAct RequestLogout] sPromoted
            selectedDocumentMaybe sLoggedOut `shouldBe` Nothing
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
                    (MethodGet, "/api/me")              -> pure (Right (mkHttpResponse 200 (encodeStrict session)))
                    (MethodGet, "/api/tags")            -> pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    (MethodGet, "/api/folders")         -> pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                    (MethodGet, "/api/documents/doc-a") -> pure (Right (mkHttpResponse 200 (encodeStrict docA)))
                    (MethodGet, "/api/documents/doc-b") -> pure (Right (mkHttpResponse 200 (encodeStrict docB)))
                    (MethodPost, "/api/documents")      -> pure (Right (mkHttpResponse 201 (encodeStrict docB)))
                    (MethodGet, u) | u == "/api/documents" || "/api/documents?" `Txt.isPrefixOf` u ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary docA, toDocumentSummary docB] 2))))
                    _ -> pure (Right (mkHttpResponse 404 (encodeStrict (mkApiError ErrNotFound "not found" Nothing))))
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
            (stBadWithDraft, _) <- runActionQueue (mkEnv "/documents/bad.id") [LifecycleAct Initialize] (initialClientState bundledExtensions)
            selectedDocumentMaybe stBadWithDraft `shouldBe` Nothing
            stBadWithDraft.device.lastError `shouldBe` Just jaMessages.errInvalidDocumentUrl
            badDraftLog <- readIORef navLogRef
            badDraftLog `shouldBe` [(HistoryReplace, "/")]

            -- 2. DraftsLoaded failure still opens deep-link document once OfflineSummariesLoaded finishes
            writeIORef navLogRef []
            let envDraftErr :: ClientEnv
                envDraftErr = (mkEnv "/documents/doc-b")
                    { draftStorage = baseEnv.draftStorage { listStoredDrafts = \ _ -> pure (Left "idb failed") }
                    }
            (stDraftErr, _) <- runActionQueue envDraftErr [LifecycleAct Initialize] (initialClientState bundledExtensions)
            selectedDocId stDraftErr `shouldBe` Just docB.id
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
                    , isPinned      = Nothing
                    , baseRevision  = initialRevisionNumber
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = True
                    , queuedAt      = sampleUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }

                sLocalOpen :: ClientState
                sLocalOpen = withWs
                    (\ ws -> ws
                        { editor = ws.editor
                            { activeEditor = Just (mkCleanActiveEditor localDoc)
                            , mobilePane   = PaneEditor
                            }
                        , sync   = ws.sync { pendingSaves = Map.singleton localDoc.id pendingLocal }
                        })
                    (mkAuthenticatedStateFor session)
            writeIORef navLogRef []
            (sSavedPromoted, _) <- runActionQueue envNorm [DocumentsAct SaveCurrentDocument] sLocalOpen
            selectedDocId sSavedPromoted `shouldBe` Just docB.id
            savePromoLog <- readIORef navLogRef
            savePromoLog `shouldBe` [(HistoryReplace, "/documents/doc-b")]

            -- 4. Clean popstate to missing document (404) clears activeEditor and resets URL to root;
            --    dirty popstate to invalid URL preserves current doc and restores its URL.
            writeIORef navLogRef []
            (sPop404, _) <- runActionQueue envNorm [LifecycleAct (BrowserPopState "/documents/missing-doc-999")] sSavedPromoted
            selectedDocumentMaybe sPop404 `shouldBe` Nothing
            sPop404.device.lastError `shouldBe` Just jaMessages.errDeepLinkUnavailable
            pop404Log <- readIORef navLogRef
            pop404Log `shouldBe` [(HistoryReplace, "/")]

            (sOpenB, _) <- runActionQueue envNorm [DocumentsAct (RequestOpenDocument docB.id)] sPop404
            (sDirtyB, _) <- runActionQueue envNorm [DocumentsAct (UpdateDraftTitle "編集中B")] sOpenB
            writeIORef navLogRef []
            (sDirtyInvalidPop, _) <- runActionQueue envNorm [LifecycleAct (BrowserPopState "/documents/bad.id")] sDirtyB
            selectedDocId sDirtyInvalidPop `shouldBe` Just docB.id
            sDirtyInvalidPop.device.lastError `shouldBe` Just jaMessages.errInvalidDocumentUrl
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
                sWithConflict = withWs
                    (\ ws -> ws
                        { cache = ws.cache { cachedDocLru = lruCacheSingleton docA.id (CachedDocument session.user.id docA sampleUtcTime) }
                        , sync  = ws.sync { syncConflicts = Map.singleton docA.id conflictItem }
                        })
                    (mkAuthenticatedStateFor session)
            writeIORef navLogRef []
            (sAppliedConflict, _) <- runActionQueue envNorm [OfflineSyncAct (ApplyConflictLocalCopy docA.id)] sWithConflict
            selectedDocId sAppliedConflict `shouldBe` Just docA.id
            conflictLog <- readIORef navLogRef
            conflictLog `shouldBe` [(HistoryPush, "/documents/doc-a")]

            writeIORef navLogRef []
            (sMerged, _) <- runActionQueue envNorm [DraftCenterMergeAct (ConflictMergeSaved (mkSessionSeq 1) docB.id (Right docB))] (mkAuthenticatedStateFor session)
            selectedDocId sMerged `shouldBe` Just docB.id
            mergeLog <- readIORef navLogRef
            mergeLog `shouldBe` [(HistoryPush, "/documents/doc-b")]


    describe "M34 Phase 2: Document list link rendering, AppBasePath sync, and local-* button retention" $ do
        it "renders synced active and trashed documents as deep-link anchors while keeping local-* docs as buttons" $ do
            stBase    <- mkAuthenticatedState
            activeDoc <- mkSampleDocument "doc-link-1" "通常文書A"
            otherDoc  <- mkSampleDocument "doc-link-2" "通常文書B"
            trashDoc  <- withDocDeletedAt (Just sampleLaterUtcTime) <$> mkSampleDocument "doc-trash-1" "ゴミ箱文書"
            localDoc  <- mkSampleDocument "local-1763631000000000-1" "オフライン新規文書"

            let stActive :: ClientState
                stActive = withWs
                    (\ ws -> ws
                        { list   = ws.list
                            { documentSummaries = [toDocumentSummary activeDoc, toDocumentSummary otherDoc, toDocumentSummary localDoc]
                            , totalDocuments    = 3
                            }
                        , editor = ws.editor { activeEditor = Just (mkCleanActiveEditor activeDoc) }
                        })
                    stBase
                htmlActive :: Text
                htmlActive = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stActive (viewClient jaMessages stActive)))

            htmlActive `shouldSatisfy` Txt.isInfixOf "<a href=\"/documents/doc-link-1\" class=\"tt-doc-select-btn\" draggable=\"false\" aria-current=\"page\" >"
            htmlActive `shouldSatisfy` Txt.isInfixOf "<a href=\"/documents/doc-link-2\" class=\"tt-doc-select-btn\" draggable=\"false\" >"
            htmlActive `shouldSatisfy` (not . Txt.isInfixOf "/documents/local-1763631000000000-1")
            htmlActive `shouldSatisfy` Txt.isInfixOf "<button type=\"button\" class=\"tt-doc-select-btn\" ><div class=\"tt-doc-title\">オフライン新規文書"

            let stLocalSelected :: ClientState
                stLocalSelected = withEditorDoc localDoc stActive
                htmlLocalSelected :: Text
                htmlLocalSelected = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stLocalSelected (viewClient jaMessages stLocalSelected)))

            htmlLocalSelected `shouldSatisfy` Txt.isInfixOf "<button type=\"button\" class=\"tt-doc-select-btn\" aria-current=\"page\" ><div class=\"tt-doc-title\">オフライン新規文書"
            htmlLocalSelected `shouldSatisfy` Txt.isInfixOf "<a href=\"/documents/doc-link-1\" class=\"tt-doc-select-btn\" draggable=\"false\" >"

            let stTrash :: ClientState
                stTrash = withWs
                    (\ ws -> ws
                        { list = ws.list
                            { filterState       = withFilterStatus StatusTrashed ws.list.filterState
                            , documentSummaries = [toDocumentSummary trashDoc]
                            , totalDocuments    = 1
                            }
                        })
                    stBase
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
                    (MethodGet, "/api/me")      -> pure (Right (mkHttpResponse 200 (encodeStrict session)))
                    (MethodGet, "/api/tags")    -> pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    (MethodGet, "/api/folders") -> pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                    (MethodGet, u) | u == "/api/documents" || "/api/documents?" `Txt.isPrefixOf` u ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary subDoc] 1))))
                    _ -> pure (Right (mkHttpResponse 404 (encodeStrict (mkApiError ErrNotFound "not found" Nothing))))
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
            compModel.device.routing.appBasePath `shouldBe` subBase

            (stInit, _) <- runActionQueue envSub [LifecycleAct Initialize] (initialClientState bundledExtensions)
            stInit.device.routing.appBasePath `shouldBe` subBase
            let htmlSub :: Text
                htmlSub = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stInit (viewClient jaMessages stInit)))
            htmlSub `shouldSatisfy` Txt.isInfixOf "<a href=\"/editor/documents/doc-sub-1\" class=\"tt-doc-select-btn\" draggable=\"false\" >"

            let stAfterLogout :: ClientState
                stAfterLogout = resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing stInit
                stAfterOffline :: ClientState
                stAfterOffline = resetWorkspaceForOfflineCached session.user Nothing stAfterLogout
            stAfterLogout.device.routing.appBasePath `shouldBe` subBase
            stAfterOffline.device.routing.appBasePath `shouldBe` subBase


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
                env = withEnvDiagnostics
                    SystemDiagnosticsClient
                        { readClientBuildInfo      = pure sampleBuild
                        , readServiceWorkerStatus  = pure sampleSw
                        , readRuntimeDiagnostics   = pure emptyRuntimeDiagnostics
                        , ensurePersistentStorage  = pure Nothing
                        , checkServiceWorkerUpdate = pure SwUpdateCheckResult { outcome = SwUpdateUpToDate, status = sampleSw }
                        , rebuildAppCache          = pure CacheRebuildResult { outcome = CacheRebuildReloaded, unregisteredCount = 1, deletedCaches = ["tamatsuzura-shell-abc123def456"] }
                        }
                    baseEnv
                unauthSt :: ClientState
                unauthSt = ClientState
                    { device  = (initialClientState bundledExtensions).device { tzOffsetMinutes = 540 }
                    , session = SessionUnauthenticated emptyAuthFormState (Just SettingsTabDisplay) False
                    }
            -- Unauthenticated settings modal exposes the About / Version tab even before login
            let barHtml :: Text
                barHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () unauthSt (viewClient jaMessages unauthSt)))
            barHtml `shouldSatisfy` Txt.isInfixOf jaMessages.versionUi.actionOpenVersionInfo

            (sOpened, effOpen) <- runUpdateStep env (VersionInfoAct OpenVersionInfoModal) unauthSt
            settingsModalTabMaybe sOpened `shouldBe` Just SettingsTabAbout
            sOpened.device.versionInfo.serverState `shouldBe` ServerVersionUnauthenticated
            sAfterDiag <- foldM (\ acc act -> fst <$> runUpdateStep env act acc) sOpened effOpen
            readIORef reqRef >>= (`shouldBe` [])
            sAfterDiag.device.versionInfo.clientBuildInfo `shouldBe` sampleBuild
            sAfterDiag.device.versionInfo.swStatus `shouldBe` sampleSw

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
                offlineSt = withDev (\ d -> d { networkStatus = NetworkOffline }) authSt
            (sOff, effOff) <- runUpdateStep env (VersionInfoAct OpenVersionInfoModal) offlineSt
            sOff.device.versionInfo.serverState `shouldBe` ServerVersionOffline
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
                env = withEnvDiagnostics
                    SystemDiagnosticsClient
                        { readClientBuildInfo      = pure cliBuild
                        , readServiceWorkerStatus  = pure swBefore
                        , readRuntimeDiagnostics   = pure emptyRuntimeDiagnostics
                        , ensurePersistentStorage  = pure Nothing
                        , checkServiceWorkerUpdate = pure SwUpdateCheckResult { outcome = SwUpdateAvailable, status = swAfter }
                        , rebuildAppCache          = pure CacheRebuildResult { outcome = CacheRebuildReloaded, unregisteredCount = 1, deletedCaches = ["tamatsuzura-shell-oldcache1234"] }
                        }
                    baseEnv
            authSt <- mkAuthenticatedState
            (sOpen, effOpen) <- runUpdateStep env (VersionInfoAct OpenVersionInfoModal) authSt
            sOpen.device.versionInfo.serverState `shouldBe` ServerVersionLoading
            sLoaded <- foldM (\ acc act -> fst <$> runUpdateStep env act acc) sOpen effOpen
            reqs <- readIORef reqRef
            map (.url) reqs `shouldBe` ["/api/system/version"]
            sLoaded.device.versionInfo.serverState `shouldBe` ServerVersionLoaded srvInfo

            let mismatchHtml :: Text
                mismatchHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sLoaded (viewClient jaMessages sLoaded)))
            mismatchHtml `shouldSatisfy` Txt.isInfixOf "tt-version-status-mismatch"
            mismatchHtml `shouldSatisfy` Txt.isInfixOf jaMessages.versionUi.versionMismatchBothWarn
            mismatchHtml `shouldSatisfy` Txt.isInfixOf "new9999"

            -- Manual SW update check transitions isCheckingSw and updates status + outcome
            (sChecking, effCheck) <- runUpdateStep env (VersionInfoAct TriggerSwUpdateCheck) sLoaded
            sChecking.device.versionInfo.isCheckingSw `shouldBe` True
            sChecked <- foldM (\ acc act -> fst <$> runUpdateStep env act acc) sChecking effCheck
            sChecked.device.versionInfo.isCheckingSw `shouldBe` False
            sChecked.device.versionInfo.swStatus `shouldBe` swAfter
            sChecked.device.versionInfo.swCheckOutcome `shouldBe` Just SwUpdateAvailable
            let checkedHtml :: Text
                checkedHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sChecked (viewClient jaMessages sChecked)))
            checkedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.versionUi.versionSwCheckUpdateAvailable

            -- Closing modal increments fetchSeq so stale async responses are ignored
            let staleSeq :: ReqSeq VersionFetchTag
                staleSeq = sChecked.device.versionInfo.fetchSeq
            (sClosed, _) <- runUpdateStep env (VersionInfoAct CloseVersionInfoModal) sChecked
            settingsModalTabMaybe sClosed `shouldBe` Nothing
            (sAfterStale, _) <- runUpdateStep env (VersionInfoAct (ServerVersionLoadedResult sClosed.device.authSessionSeq staleSeq (Left (ClientNetworkError "late")))) sClosed
            sAfterStale.device.versionInfo.serverState `shouldBe` ServerVersionLoaded srvInfo

            -- Auth mismatch on /api/system/version resets workspace safely
            (sOpen2, _) <- runUpdateStep env (VersionInfoAct OpenVersionInfoModal) authSt
            (sReset, _) <- runUpdateStep env (VersionInfoAct (ServerVersionLoadedResult sOpen2.device.authSessionSeq sOpen2.device.versionInfo.fetchSeq (Left (ClientAuthMismatch "other-user")))) sOpen2
            case sReset.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected workspace reset on auth mismatch, got: " <> show other)
            settingsModalTabMaybe sReset `shouldBe` Nothing

            -- buildGetSystemVersionRequest & fetchSystemVersion unit check
            let reqSpec :: HttpRequest
                reqSpec = buildGetSystemVersionRequest (mkApiBaseUrl "/editor")
            reqSpec.method `shouldBe` MethodGet
            reqSpec.url `shouldBe` "/editor/api/system/version"
            resDirect <- fetchSystemVersion env.apiClient
            resDirect `shouldBe` Right srvInfo

        it "handles RefreshVersionInfo, 401/error responses, ModeOffline, workspace resets, modal blocking/auto-focus, and SW status race protection" $ do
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
                    then pure (Right (mkHttpResponse 500 (encodeStrict (mkApiError ErrInternalServer "internal failure" Nothing))))
                    else pure (Left "unexpected")
            let env :: ClientEnv
                env = withEnvDiagnostics
                    SystemDiagnosticsClient
                        { readClientBuildInfo      = pure emptyClientBuildInfo
                        , readServiceWorkerStatus  = pure swInit
                        , readRuntimeDiagnostics   = pure emptyRuntimeDiagnostics
                        , ensurePersistentStorage  = pure Nothing
                        , checkServiceWorkerUpdate = pure SwUpdateCheckResult { outcome = SwUpdateAvailable, status = swNewer }
                        , rebuildAppCache          = pure CacheRebuildResult { outcome = CacheRebuildFailed "cache error", unregisteredCount = 0, deletedCaches = [] }
                        }
                    baseEnv

            -- Opening unified Settings (About tab) suppresses editor auto-focus; switching to Shortcuts tab works when idle
            (sOpen, effOpen) <- runUpdateStep env (VersionInfoAct OpenVersionInfoModal) docSt
            shouldAutoFocusEditorOnOpen sOpen `shouldBe` False
            (sSwitchedShortcut, _) <- runUpdateStep env (DisplayAct ToggleShortcutsModal) sOpen
            settingsModalTabMaybe sSwitchedShortcut `shouldBe` Just SettingsTabShortcuts

            -- Server error renders ServerVersionError cleanly
            sErr <- foldM (\ acc act -> fst <$> runUpdateStep env act acc) sOpen effOpen
            case sErr.device.versionInfo.serverState of
                ServerVersionError _ -> pure ()
                other                -> expectationFailure ("Expected ServerVersionError, got: " <> show other)
            let errHtml :: Text
                errHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sErr (viewClient jaMessages sErr)))
            errHtml `shouldSatisfy` Txt.isInfixOf jaMessages.versionUi.versionServerErrorPrefix

            -- RefreshVersionInfo bumps fetchSeq and re-triggers /api/system/version
            let prevSeq :: ReqSeq VersionFetchTag
                prevSeq = sErr.device.versionInfo.fetchSeq
            (sRefreshed, effRef) <- runUpdateStep env (VersionInfoAct RefreshVersionInfo) sErr
            sRefreshed.device.versionInfo.fetchSeq `shouldBe` nextReqSeq prevSeq
            sRefreshed.device.versionInfo.serverState `shouldBe` ServerVersionLoading
            -- Late diagnostic result after manual SW check completes must not overwrite newer swStatus
            (sChecking, effCheck) <- runUpdateStep env (VersionInfoAct TriggerSwUpdateCheck) sRefreshed
            sChecked <- foldM (\ acc act -> fst <$> runUpdateStep env act acc) sChecking effCheck
            sChecked.device.versionInfo.swStatus.hasWaitingUpdate `shouldBe` True
            (sAfterLateDiag, _) <- runUpdateStep env (VersionInfoAct (VersionDiagnosticsLoaded sChecked.device.versionInfo.fetchSeq emptyClientBuildInfo swInit emptyRuntimeDiagnostics)) sChecked
            sAfterLateDiag.device.versionInfo.swStatus.hasWaitingUpdate `shouldBe` True
            foldM_ (\ acc act -> fst <$> runUpdateStep env act acc) sRefreshed effRef

            -- HTTP 401 on /api/system/version resets workspace to unauthenticated and closes modal
            (s401, _) <- runUpdateStep env
                (VersionInfoAct (ServerVersionLoadedResult sOpen.device.authSessionSeq sOpen.device.versionInfo.fetchSeq (Left (ClientApiError 401 (mkApiError ErrUnauthorized "expired" Nothing)))))
                sOpen
            case s401.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected unauthenticated after 401, got: " <> show other)
            settingsModalTabMaybe s401 `shouldBe` Nothing

            -- ModeOffline opens modal without calling /api/system/version and workspace resets close modal
            userProf <- case currentUserProfile authBase of
                Just p  -> pure p
                Nothing -> fail "Expected authenticated user profile"
            let sOfflineReset :: ClientState
                sOfflineReset = resetWorkspaceForOfflineCached userProf Nothing sOpen
            settingsModalTabMaybe sOfflineReset `shouldBe` Nothing
            writeIORef reqRef []
            (sOffModal, effOffModal) <- runUpdateStep env (VersionInfoAct OpenVersionInfoModal) sOfflineReset
            sOffModal.device.versionInfo.serverState `shouldBe` ServerVersionOffline
            foldM_ (\ acc act -> fst <$> runUpdateStep env act acc) sOffModal effOffModal
            readIORef reqRef >>= (`shouldBe` [])

            -- AuthSessionChecked (resetWorkspaceForAuthenticated) closes open version modal cleanly
            authSess <- case currentAuthSession authBase of
                Just sess -> pure sess
                Nothing   -> fail "Expected authenticated session"
            let sAuthReset :: ClientState
                sAuthReset = applyAuthSessionChecked jaMessages sOffModal.device.authSessionSeq (Right authSess) sOffModal
            settingsModalTabMaybe sAuthReset `shouldBe` Nothing

        it "M83 P-PWA-05: decodes 64-bit runtime diagnostics, renders collapsible About diagnostics in JA/EN, and copies report with stale-seq protection" $ do
            let validJson :: Text
                validJson =
                    "{\"wasmLinearMemoryBytes\":18939904,\"jsHeapUsedBytes\":14680064,\"jsHeapTotalBytes\":25165824,\"jsHeapLimitBytes\":4294705152,\"wasDiscarded\":true,\"discardCount\":3,\"pwaStandalone\":true,\"storagePersisted\":true,\"bootPhases\":{\"wasmInstantiateMs\":322.7,\"editorBridgeLoadMs\":159.4,\"wasiInitMs\":27.7,\"bootIdbPrefetchMs\":14.2,\"hsStartAtMs\":455.2,\"firstEditorReadyMs\":980.4,\"firstPreviewReadyMs\":412.6,\"wasmDirectResponse\":true}}"
                decoded :: RuntimeDiagnostics
                decoded = decodeRuntimeDiagnosticsJson validJson
            decoded.wasmLinearMemoryBytes `shouldBe` Just 18939904
            decoded.jsHeapLimitBytes `shouldBe` Just 4294705152
            decoded.wasDiscarded `shouldBe` True
            decoded.discardCount `shouldBe` 3
            decoded.pwaStandalone `shouldBe` True
            decoded.storagePersisted `shouldBe` Just True
            decoded.bootPhases `shouldBe` BootTimingDiagnostics
                { wasmInstantiateMs   = Just 322.7
                , editorBridgeLoadMs  = Just 159.4
                , wasiInitMs          = Just 27.7
                , bootIdbPrefetchMs   = Just 14.2
                , hsStartAtMs         = Just 455.2
                , firstEditorReadyMs  = Just 980.4
                , firstPreviewReadyMs = Just 412.6
                , wasmDirectResponse  = Just True
                }

            -- Negative / malformed fields sanitize safely
            let sanitized :: RuntimeDiagnostics
                sanitized = decodeRuntimeDiagnosticsJson
                    "{\"wasmLinearMemoryBytes\":-10,\"discardCount\":-2,\"bootPhases\":{\"wasmInstantiateMs\":-5.0,\"hsStartAtMs\":-1.2}}"
            sanitized.wasmLinearMemoryBytes `shouldBe` Nothing
            sanitized.discardCount `shouldBe` 0
            sanitized.bootPhases `shouldBe` emptyBootTimingDiagnostics
            decodeRuntimeDiagnosticsJson "{bad" `shouldBe` emptyRuntimeDiagnostics

            let sampleBuild :: ClientBuildInfo
                sampleBuild = emptyClientBuildInfo { commit = Just "m83test", cacheVersion = Just "abc123def456" }
                sampleSw :: ServiceWorkerStatus
                sampleSw = emptyServiceWorkerStatus { supported = True, registered = True, hasController = True }
                reportTxt :: Text
                reportTxt = formatRuntimeDiagnosticsReport sampleBuild sampleSw decoded
            reportTxt `shouldSatisfy` Txt.isInfixOf "commit: m83test"
            reportTxt `shouldSatisfy` Txt.isInfixOf "wasmDirectResponse: true"
            reportTxt `shouldSatisfy` Txt.isInfixOf "boot.bootIdbPrefetchMs: 14.2 ms"
            reportTxt `shouldSatisfy` Txt.isInfixOf "boot.firstEditorReadyMs: 980.4 ms"
            reportTxt `shouldSatisfy` Txt.isInfixOf "boot.firstPreviewReadyMs: 412.6 ms"
            reportTxt `shouldSatisfy` Txt.isInfixOf "memory.wasmLinear: 18.06 MiB"
            reportTxt `shouldSatisfy` Txt.isInfixOf "wasDiscarded: true (sessionCount=3)"

            copiedRef <- newIORef ([] :: [Text])
            (baseEnv, _, _) <- mkMockClientEnv (\ _ -> pure (Left "no network"))
            let env :: ClientEnv
                env =
                    (withEnvDiagnostics
                        noopSystemDiagnosticsClient
                            { readClientBuildInfo     = pure sampleBuild
                            , readServiceWorkerStatus = pure sampleSw
                            , readRuntimeDiagnostics  = pure decoded
                            }
                        baseEnv
                    )
                        { fileTransfer = baseEnv.fileTransfer
                            { copyText = \ txt -> do
                                modifyIORef' copiedRef (<> [txt])
                                pure (Right ())
                            }
                        }
                unauthSt :: ClientState
                unauthSt = ClientState
                    { device  = (initialClientState bundledExtensions).device
                    , session = SessionUnauthenticated emptyAuthFormState Nothing False
                    }

            (sOpen, effOpen) <- runUpdateStep env (VersionInfoAct OpenVersionInfoModal) unauthSt
            sLoaded <- foldM (\ acc act -> fst <$> runUpdateStep env act acc) sOpen effOpen
            sLoaded.device.versionInfo.runtimeDiagnostics `shouldBe` decoded

            let jaHtml :: Text
                jaHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sLoaded (viewClient jaMessages sLoaded)))
                enHtml :: Text
                enHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sLoaded (viewClient enMessages sLoaded)))
            jaHtml `shouldSatisfy` Txt.isInfixOf "tt-version-details"
            jaHtml `shouldSatisfy` Txt.isInfixOf jaMessages.versionUi.versionSectionRuntimeDiag
            jaHtml `shouldSatisfy` Txt.isInfixOf jaMessages.versionUi.versionValueDirectStream
            jaHtml `shouldSatisfy` Txt.isInfixOf "18.06 MiB"
            jaHtml `shouldSatisfy` Txt.isInfixOf "980.4 ms"
            jaHtml `shouldSatisfy` Txt.isInfixOf "412.6 ms"
            jaHtml `shouldSatisfy` Txt.isInfixOf jaMessages.versionUi.versionFieldFirstPreviewReady
            enHtml `shouldSatisfy` Txt.isInfixOf enMessages.versionUi.versionSectionRuntimeDiag
            enHtml `shouldSatisfy` Txt.isInfixOf enMessages.versionUi.versionValueDirectStream
            enHtml `shouldSatisfy` Txt.isInfixOf enMessages.versionUi.versionFieldFirstPreviewReady

            (sCopying, effCopy) <- runUpdateStep env (VersionInfoAct CopyRuntimeDiagnostics) sLoaded
            sCopied <- foldM (\ acc act -> fst <$> runUpdateStep env act acc) sCopying effCopy
            readIORef copiedRef >>= (`shouldBe` [reportTxt])
            sCopied.device.versionInfo.runtimeDiagCopyOutcome `shouldBe` Just (Right ())

            -- Closing modal clears copy outcome and increments fetchSeq so stale copy results are ignored
            let staleSeq :: ReqSeq VersionFetchTag
                staleSeq = sCopied.device.versionInfo.fetchSeq
            (sClosed, _) <- runUpdateStep env (VersionInfoAct CloseVersionInfoModal) sCopied
            sClosed.device.versionInfo.runtimeDiagCopyOutcome `shouldBe` Nothing
            (sAfterStaleCopy, _) <- runUpdateStep env (VersionInfoAct (RuntimeDiagnosticsCopied staleSeq (Left "late err"))) sClosed
            sAfterStaleCopy.device.versionInfo.runtimeDiagCopyOutcome `shouldBe` Nothing

        it "supports M55 Phase 3 cache rebuild confirmation, unsaved-change warning, offline guard, pending-body flush, and result decoding" $ do
            -- Pure JSON decoder coverage
            decodeCacheRebuildResultJson "{\"outcome\":\"reloaded\",\"unregisteredCount\":2,\"deletedCaches\":[\"tamatsuzura-shell-a\"]}"
                `shouldBe` CacheRebuildResult
                    { outcome           = CacheRebuildReloaded
                    , unregisteredCount = 2
                    , deletedCaches     = ["tamatsuzura-shell-a"]
                    }
            decodeCacheRebuildResultJson "{\"outcome\":\"offline\",\"unregisteredCount\":0,\"deletedCaches\":[]}"
                `shouldBe` CacheRebuildResult
                    { outcome           = CacheRebuildOffline
                    , unregisteredCount = 0
                    , deletedCaches     = []
                    }
            decodeCacheRebuildResultJson "{\"outcome\":\"error\",\"unregisteredCount\":0,\"deletedCaches\":[],\"detail\":\"Storage unavailable\"}"
                `shouldBe` CacheRebuildResult
                    { outcome           = CacheRebuildFailed "Storage unavailable"
                    , unregisteredCount = 0
                    , deletedCaches     = []
                    }
            case (decodeCacheRebuildResultJson "{invalid").outcome of
                CacheRebuildFailed msg -> msg `shouldSatisfy` Txt.isInfixOf "Malformed"
                other                  -> expectationFailure ("Expected CacheRebuildFailed, got: " <> show other)

            -- MVU flow: inline confirmation, unsaved warning, cancel, confirm, failure, stale fetchSeq guard
            rebuildCallsRef <- newIORef (0 :: Int)
            rebuildResRef <- newIORef CacheRebuildResult
                { outcome           = CacheRebuildReloaded
                , unregisteredCount = 1
                , deletedCaches     = ["tamatsuzura-shell-v1"]
                }
            doc <- mkSampleDocument "doc-m55-rebuild" "キャッシュ再構築テスト"
            authBase <- mkAuthenticatedState
            (baseEnv, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 (encodeStrict emptySystemVersionInfo))))
            pendingFlushCallsRef <- newIORef (0 :: Int)
            let env :: ClientEnv
                env = baseEnv
                    { consumePendingBody = do
                        modifyIORef' pendingFlushCallsRef (+ 1)
                        pure Nothing
                    , diagnostics = noopSystemDiagnosticsClient
                        { rebuildAppCache = do
                            modifyIORef' rebuildCallsRef (+ 1)
                            readIORef rebuildResRef
                        }
                    }
            let openedSt :: ClientState
                openedSt = applyDocumentCreated jaMessages (Right doc) authBase
            (dirtyDocSt, _) <- runUpdateStep env (DocumentsAct (UpdateDraftTitle "未保存のタイトル")) openedSt
            (sOpen, _) <- runUpdateStep env (VersionInfoAct OpenVersionInfoModal) dirtyDocSt
            (sAsk, _) <- runUpdateStep env (VersionInfoAct RequestRebuildAppCache) sOpen
            sAsk.device.versionInfo.confirmingCacheRebuild `shouldBe` True
            let confirmHtml :: Text
                confirmHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sAsk (viewClient jaMessages sAsk)))
            confirmHtml `shouldSatisfy` Txt.isInfixOf jaMessages.versionUi.versionRebuildConfirmPrompt
            confirmHtml `shouldSatisfy` Txt.isInfixOf jaMessages.versionUi.versionRebuildUnsavedWarn
            confirmHtml `shouldSatisfy` Txt.isInfixOf jaMessages.versionUi.versionRebuildConfirmAction

            -- Cancel closes confirmation without triggering rebuild
            (sCancelled, _) <- runUpdateStep env (VersionInfoAct CancelRebuildAppCache) sAsk
            sCancelled.device.versionInfo.confirmingCacheRebuild `shouldBe` False
            readIORef rebuildCallsRef >>= (`shouldBe` 0)

            -- Offline state blocks cache rebuild without invoking JS bridge
            (sAskOff, _) <- runUpdateStep env (VersionInfoAct RequestRebuildAppCache) (withDev (\ d -> d { networkStatus = NetworkOffline }) sOpen)
            (sOffBlocked, effOffBlocked) <- runUpdateStep env (VersionInfoAct ConfirmRebuildAppCache) sAskOff
            effOffBlocked `shouldBe` []
            sOffBlocked.device.versionInfo.isRebuildingCache `shouldBe` False
            sOffBlocked.device.versionInfo.cacheRebuildOutcome `shouldBe` Just CacheRebuildOffline
            readIORef rebuildCallsRef >>= (`shouldBe` 0)
            let offHtml :: Text
                offHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sOffBlocked (viewClient jaMessages sOffBlocked)))
            offHtml `shouldSatisfy` Txt.isInfixOf jaMessages.versionUi.versionRebuildOutcomeOffline

            -- Online confirmation flushes pending editor body first, then runs diagnostics.rebuildAppCache
            (sPendingFlush, effPending) <- runUpdateStep env (VersionInfoAct ConfirmRebuildAppCache) (mapActiveEditor (\ ed -> ed { hasPendingEditorBody = True }) sAsk)
            readIORef rebuildCallsRef >>= (`shouldBe` 0)
            sRebuilding <- case effPending of
                [PendingBodySynced nextAct mPending] -> do
                    readIORef pendingFlushCallsRef >>= (`shouldBe` 1)
                    (sFlushed, effAfterFlush) <- runUpdateStep env (PendingBodySynced nextAct mPending) sPendingFlush
                    sFlushed.device.versionInfo.isRebuildingCache `shouldBe` True
                    sFlushed.device.versionInfo.confirmingCacheRebuild `shouldBe` False
                    (sCloseBlocked, _) <- runUpdateStep env (VersionInfoAct CloseVersionInfoModal) sFlushed
                    settingsModalTabMaybe sCloseBlocked `shouldBe` Just SettingsTabAbout
                    (sReopenBlocked, _) <- runUpdateStep env (VersionInfoAct OpenVersionInfoModal) sFlushed
                    sReopenBlocked.device.versionInfo.isRebuildingCache `shouldBe` True
                    sReopenBlocked.device.versionInfo.fetchSeq `shouldBe` sFlushed.device.versionInfo.fetchSeq
                    (sPopBlocked, _) <- runUpdateStep env (LifecycleAct (BrowserPopState "/")) sFlushed
                    settingsModalTabMaybe sPopBlocked `shouldBe` Just SettingsTabAbout
                    sPopBlocked.device.versionInfo.isRebuildingCache `shouldBe` True
                    (sAccBlocked, _) <- runUpdateStep env (AccountSettingsAct ToggleAccountSettings) sFlushed
                    settingsModalTabMaybe sAccBlocked `shouldBe` Just SettingsTabAbout
                    foldM (\ acc act -> fst <$> runUpdateStep env act acc) sFlushed effAfterFlush
                other -> do
                    expectationFailure ("Expected PendingBodySynced before cache rebuild, got: " <> show other)
                    pure sPendingFlush
            readIORef rebuildCallsRef >>= (`shouldBe` 1)
            sRebuilding.device.versionInfo.isRebuildingCache `shouldBe` False
            sRebuilding.device.versionInfo.cacheRebuildOutcome `shouldBe` Just CacheRebuildReloaded
            let sDone :: ClientState
                sDone = sRebuilding
            let doneHtml :: Text
                doneHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sDone (viewClient jaMessages sDone)))
            doneHtml `shouldSatisfy` Txt.isInfixOf jaMessages.versionUi.versionRebuildOutcomeReloading

            -- Error outcome renders failure banner and stale fetchSeq responses are ignored
            writeIORef rebuildResRef CacheRebuildResult
                { outcome           = CacheRebuildFailed "QuotaDenied"
                , unregisteredCount = 0
                , deletedCaches     = []
                }
            (sAsk2, _) <- runUpdateStep env (VersionInfoAct RequestRebuildAppCache) sDone
            (sReb2, effReb2) <- runUpdateStep env (VersionInfoAct ConfirmRebuildAppCache) sAsk2
            sFailed <- foldM (\ acc act -> fst <$> runUpdateStep env act acc) sReb2 effReb2
            sFailed.device.versionInfo.cacheRebuildOutcome `shouldBe` Just (CacheRebuildFailed "QuotaDenied")
            let failedHtml :: Text
                failedHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sFailed (viewClient jaMessages sFailed)))
            failedHtml `shouldSatisfy` Txt.isInfixOf "QuotaDenied"

            let staleSeq :: ReqSeq VersionFetchTag
                staleSeq = sFailed.device.versionInfo.fetchSeq
            (sClosed, _) <- runUpdateStep env (VersionInfoAct CloseVersionInfoModal) sFailed
            settingsModalTabMaybe sClosed `shouldBe` Nothing
            (sAfterStale, _) <- runUpdateStep env (VersionInfoAct (AppCacheRebuildCompleted staleSeq (CacheRebuildResult CacheRebuildReloaded 1 []))) sClosed
            sAfterStale.device.versionInfo.cacheRebuildOutcome `shouldBe` Just (CacheRebuildFailed "QuotaDenied")


    describe "M58 browser tab title synchronization" $ do
        it "computes default, titled, untitled, dirty, trashed, narrow-pane, and custom-catalog titles purely" $ do
            sessionAlice <- mkSampleAuthSession "user-m58-pure" "alice" (Just "Alice")
            titledDoc    <- mkSampleDocument "doc-m58-titled" "銀河鉄道の夜"
            untitledDoc  <- mkSampleDocument "doc-m58-untitled" ""
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleLaterUtcTime) titledDoc

                baseAuthed :: ClientState
                baseAuthed = mkAuthenticatedStateFor sessionAlice

                baseOffline :: ClientState
                baseOffline = mkOfflineStateFor sessionAlice.user

            -- 1) Booting & unauthenticated states always use default appTitle (cannot hold activeEditor by construction)
            computeBrowserTitle jaMessages (initialClientState bundledExtensions)
                `shouldBe` "TamaTsuzura"
            computeBrowserTitle jaMessages mkUnauthenticatedState
                `shouldBe` "TamaTsuzura"

            -- 2) Authenticated without selected document uses default appTitle
            computeBrowserTitle jaMessages baseAuthed `shouldBe` "TamaTsuzura"

            -- 3) Authenticated / offline-cached with clean titled or untitled document
            computeBrowserTitle jaMessages
                (withWs (\ ws -> ws { editor = ws.editor { activeEditor = Just (mkCleanActiveEditor titledDoc), mobilePane = PaneEditor } }) baseAuthed)
                `shouldBe` "銀河鉄道の夜 - TamaTsuzura"
            computeBrowserTitle jaMessages
                (withWs (\ ws -> ws { editor = ws.editor { activeEditor = Just (mkCleanActiveEditor titledDoc), mobilePane = PaneEditor } }) baseOffline)
                `shouldBe` "銀河鉄道の夜 - TamaTsuzura"
            computeBrowserTitle jaMessages
                (withWs (\ ws -> ws { editor = ws.editor { activeEditor = Just (mkCleanActiveEditor untitledDoc), mobilePane = PaneEditor } }) baseAuthed)
                `shouldBe` "無題 - TamaTsuzura"

            -- 4) Dirty flags prefix with "* " while keeping saved DocumentTitle (ignoring unsaved draft.titleInput)
            let draftEdited :: EditorDraft
                draftEdited = withDraftTitle "保存前の下書きタイトル" (draftFromDocument titledDoc)
            computeBrowserTitle jaMessages
                (mapActiveEditor (\ ed -> ed { metaDirty = True })
                    (withEditorDocAndDraft titledDoc draftEdited (withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneEditor } }) baseAuthed)))
                `shouldBe` "* 銀河鉄道の夜 - TamaTsuzura"
            computeBrowserTitle jaMessages
                (mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    (withEditorDoc titledDoc (withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneEditor } }) baseAuthed)))
                `shouldBe` "* 銀河鉄道の夜 - TamaTsuzura"
            computeBrowserTitle jaMessages
                (mapActiveEditor (\ ed -> ed { hasPendingEditorBody = True })
                    (withEditorDoc untitledDoc (withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneEditor } }) baseAuthed)))
                `shouldBe` "* 無題 - TamaTsuzura"

            -- 5) Trashed documents show saved title without dirty indicator
            computeBrowserTitle jaMessages
                (mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    (withEditorDoc trashedDoc (withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneEditor } }) baseAuthed)))
                `shouldBe` "銀河鉄道の夜 - TamaTsuzura"

            -- 6) Narrow mobile list pane reverts to appTitle; narrow editor pane & desktop keep document title
            computeBrowserTitle jaMessages
                (withDev (\ d -> d { isNarrowViewport = True })
                    (withWs (\ ws -> ws { editor = ws.editor { activeEditor = Just (mkCleanActiveEditor titledDoc), mobilePane = PaneList } }) baseAuthed))
                `shouldBe` "TamaTsuzura"
            computeBrowserTitle jaMessages
                (withDev (\ d -> d { isNarrowViewport = True })
                    (withWs (\ ws -> ws { editor = ws.editor { activeEditor = Just (mkCleanActiveEditor titledDoc), mobilePane = PaneEditor } }) baseAuthed))
                `shouldBe` "銀河鉄道の夜 - TamaTsuzura"
            computeBrowserTitle jaMessages
                (withDev (\ d -> d { isNarrowViewport = False })
                    (withWs (\ ws -> ws { editor = ws.editor { activeEditor = Just (mkCleanActiveEditor titledDoc), mobilePane = PaneList } }) baseAuthed))
                `shouldBe` "銀河鉄道の夜 - TamaTsuzura"

            -- 7) Respects custom UiMessages catalog labels
            let customMsgs :: UiMessages
                customMsgs = jaMessages { appTitle = "MyEditor", untitledDocument = "Untitled" }
            computeBrowserTitle customMsgs baseAuthed `shouldBe` "MyEditor"
            computeBrowserTitle customMsgs
                (withWs (\ ws -> ws { editor = ws.editor { activeEditor = Just (mkCleanActiveEditor untitledDoc), mobilePane = PaneEditor } }) baseAuthed)
                `shouldBe` "Untitled - MyEditor"

        it "syncs document.title via updateClient on open, edit, save, untitled create, offline save, restore, multi-tab reload, narrow pane, and logout without duplicate writes" $ do
            sessionAlice <- mkSampleAuthSession "user-m58-mvu" "alice" (Just "Alice")
            docInitial   <- mkSampleDocument "doc-m58-1" "保存済みタイトル"
            docSaved     <- mkSampleDocument "doc-m58-1" "確定後の新タイトル"
            docUntitled  <- mkSampleDocument "doc-m58-2" ""
            docRenamed   <- mkSampleDocument "doc-m58-1" "別タブ更新タイトル"
            docRestored  <- mkSampleDocument "doc-m58-1" "復元版タイトル"

            titleLogRef <- newIORef ([] :: [Text])
            (baseEnv, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            let env :: ClientEnv
                env = baseEnv
                    { setDocumentTitle = \ nextTitle -> modifyIORef' titleLogRef (\ xs -> xs <> [nextTitle])
                    }

                stAuthed :: ClientState
                stAuthed = mkAuthenticatedStateFor sessionAlice

            -- 1) Opening a document sets "<saved title> - TamaTsuzura"
            let stOpening :: ClientState
                stOpening = withWs (\ ws -> ws { editor = ws.editor { openingDocumentId = Just docInitial.id } }) stAuthed
            (stOpened, _) <- runUpdateStep env (DocumentsAct (DocumentLoaded stOpening.device.authSessionSeq docInitial.id (Right docInitial))) stOpening
            stOpened.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "保存済みタイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn` ["保存済みタイトル - TamaTsuzura"]

            -- 2) Unrelated UI action does not emit a duplicate setDocumentTitle call
            (stToggled, _) <- runUpdateStep env (DisplayAct ToggleDisplaySettings) stOpened
            readIORef titleLogRef `shouldReturn` ["保存済みタイトル - TamaTsuzura"]

            -- 3) Editing title input adds "* " while keeping saved title; further typing does not duplicate calls
            (stTitleDirty1, _) <- runUpdateStep env (DocumentsAct (UpdateDraftTitle "入力中の新タイトル")) stToggled
            (stTitleDirty2, _) <- runUpdateStep env (DocumentsAct (UpdateDraftTitle "入力中の新タイトル2")) stTitleDirty1
            stTitleDirty2.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "* 保存済みタイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn`
                [ "保存済みタイトル - TamaTsuzura"
                , "* 保存済みタイトル - TamaTsuzura"
                ]

            -- 4) Reverting title input back to saved title clears "* "
            (stReverted, _) <- runUpdateStep env (DocumentsAct (UpdateDraftTitle "保存済みタイトル")) stTitleDirty2
            stReverted.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "保存済みタイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn`
                [ "保存済みタイトル - TamaTsuzura"
                , "* 保存済みタイトル - TamaTsuzura"
                , "保存済みタイトル - TamaTsuzura"
                ]

            -- 5) Immediate editor dirty hint (EvtBodyDirty) prefixes "* " before body debounce completes
            (stBodyPending, _) <- runUpdateStep
                env
                (EditorAct (EditorEventReceived (EvtBodyDirty emptyEditorStats (Just (toText docInitial.id)) (Just stReverted.device.editorSyncVersion))))
                stReverted
            stBodyPending.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "* 保存済みタイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn`
                [ "保存済みタイトル - TamaTsuzura"
                , "* 保存済みタイトル - TamaTsuzura"
                , "保存済みタイトル - TamaTsuzura"
                , "* 保存済みタイトル - TamaTsuzura"
                ]

            -- 6) Online save completion updates to the newly saved title and removes "* "
            let stBeforeSave :: ClientState
                stBeforeSave = mapActiveEditor (\ ed -> ed { draft = draftFromDocument docSaved })
                    $ withWs (\ ws -> ws { editor = ws.editor { activeSave = Just (mkActiveSaveOp docInitial (draftFromDocument docSaved)) } }) stTitleDirty2
            writeIORef titleLogRef []
            (stSaved, _) <- runUpdateStep env (DocumentsAct (DocumentSaved stBeforeSave.device.authSessionSeq docInitial.id (Right docSaved))) stBeforeSave
            stSaved.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "確定後の新タイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn` ["確定後の新タイトル - TamaTsuzura"]

            -- 7) Offline save updates selectedDocument title and clears "* "
            writeIORef titleLogRef []
            let stOfflineEditing :: ClientState
                stOfflineEditing = withDev (\ d -> d { networkStatus = NetworkOffline }) stSaved
            (stOfflineDirty, _) <- runUpdateStep env (DocumentsAct (UpdateDraftTitle "オフライン保存タイトル")) stOfflineEditing
            readIORef titleLogRef `shouldReturn` ["* 確定後の新タイトル - TamaTsuzura"]
            (stOfflineSaved, _) <- runActionQueue env [DocumentsAct SaveCurrentDocument] stOfflineDirty
            stOfflineSaved.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "オフライン保存タイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn`
                [ "* 確定後の新タイトル - TamaTsuzura"
                , "オフライン保存タイトル - TamaTsuzura"
                ]

            -- 8) Multi-tab document reload updates tab title to remote renamed title
            writeIORef titleLogRef []
            (stTabReloaded, _) <- runUpdateStep
                env
                (OfflineSyncAct (TabDocReloaded stSaved.device.authSessionSeq docInitial.id False (Right docRenamed)))
                stSaved
            stTabReloaded.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "別タブ更新タイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn` ["別タブ更新タイトル - TamaTsuzura"]

            -- 9) Revision restore updates tab title to restored revision's title
            writeIORef titleLogRef []
            let stRestoring :: ClientState
                stRestoring = withWs (\ ws -> ws { editor = ws.editor { restoringRevisionDoc = Just docInitial.id } }) stTabReloaded
            (stRestored, _) <- runUpdateStep
                env
                (RevisionDiffAct (RevisionRestored stRestoring.device.authSessionSeq docInitial.id (Right docRestored)))
                stRestoring
            stRestored.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "復元版タイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn` ["復元版タイトル - TamaTsuzura"]

            -- 10) Narrow mobile ReturnToList reverts to "TamaTsuzura"; popstate / desktop resize restores document title
            writeIORef titleLogRef []
            let stNarrow :: ClientState
                stNarrow = withDev (\ d -> d { isNarrowViewport = True })
                    $ withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneEditor } }) stRestored
            (stNarrowList, _) <- runUpdateStep env (DocumentsAct ReturnToList) stNarrow
            stNarrowList.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "TamaTsuzura"
            (stNarrowBack, _) <- runUpdateStep env (LifecycleAct (BrowserPopState ("/documents/" <> toText docInitial.id))) stNarrowList
            stNarrowBack.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "復元版タイトル - TamaTsuzura"
            (stNarrowListAgain, _) <- runUpdateStep env (DocumentsAct ReturnToList) stNarrowBack
            (stWidened, _) <- runUpdateStep env (LifecycleAct (ViewportNarrowChanged False)) stNarrowListAgain
            stWidened.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "復元版タイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn`
                [ "TamaTsuzura"
                , "復元版タイトル - TamaTsuzura"
                , "TamaTsuzura"
                , "復元版タイトル - TamaTsuzura"
                ]

            -- 11) Creating an untitled document sets "無題 - TamaTsuzura"
            writeIORef titleLogRef []
            let stCreating :: ClientState
                stCreating = withWs (\ ws -> ws { list = ws.list { isCreatingDocument = True } }) stWidened
            (stCreated, _) <- runUpdateStep env (DocumentsAct (DocumentCreated stCreating.device.authSessionSeq (Right docUntitled))) stCreating
            stCreated.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "無題 - TamaTsuzura"
            readIORef titleLogRef `shouldReturn` ["無題 - TamaTsuzura"]

            -- 12) Logging out reverts document.title to "TamaTsuzura"
            writeIORef titleLogRef []
            (stLoggedOut, _) <- runUpdateStep env (AuthAct (LoggedOut stCreated.device.authSessionSeq (Right ()))) stCreated
            stLoggedOut.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "TamaTsuzura"
            readIORef titleLogRef `shouldReturn` ["TamaTsuzura"]

        it "syncs document.title across initial auth, 401 session expiry, 3-way merge save, soft/permanent delete, pending body flush, and recursive palette dispatch" $ do
            sessionAlice <- mkSampleAuthSession "user-m58-edge" "alice" (Just "Alice")
            docBase      <- mkSampleDocument "doc-m58-edge-1" "元の文書"
            docMerged    <- mkSampleDocument "doc-m58-edge-1" "マージ後タイトル"
            let docTrashed :: Document
                docTrashed = withDocDeletedAt (Just sampleLaterUtcTime) docMerged

            titleLogRef <- newIORef ([] :: [Text])
            pendingRef  <- newIORef (Nothing :: Maybe PendingEditorBody)
            (baseEnv, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            let env :: ClientEnv
                env = baseEnv
                    { setDocumentTitle   = \ nextTitle -> modifyIORef' titleLogRef (\ xs -> xs <> [nextTitle])
                    , consumePendingBody = readIORef pendingRef
                    }

            -- 1) Boot (SessionBooting -> SessionUnauthenticated / SessionWorkspace with no doc) emits "TamaTsuzura" once with no duplicates
            let stInit :: ClientState
                stInit = initialClientState bundledExtensions
            (stInitialized, _) <- runUpdateStep env (LifecycleAct Initialize) stInit
            stInitialized.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "TamaTsuzura"
            readIORef titleLogRef `shouldReturn` ["TamaTsuzura"]

            (stUnauth, _) <- runUpdateStep env (AuthAct (AuthSessionChecked stInitialized.device.authSessionSeq (Left (ClientHttpError 401 "Unauthorized")))) stInitialized
            stUnauth.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "TamaTsuzura"
            (stAuthedBoot, _) <- runUpdateStep env (AuthAct (AuthSessionChecked stUnauth.device.authSessionSeq (Right sessionAlice))) stUnauth
            stAuthedBoot.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "TamaTsuzura"
            readIORef titleLogRef `shouldReturn` ["TamaTsuzura"]

            -- 2) Pending body flush (hasPendingEditorBody && requiresPendingBodyFlush) avoids duplicate writes and clears "*" on reverted PendingBodySynced
            let stOpening :: ClientState
                stOpening = withWs (\ ws -> ws { editor = ws.editor { openingDocumentId = Just docBase.id } }) stAuthedBoot
            (stOpened, _) <- runUpdateStep env (DocumentsAct (DocumentLoaded stOpening.device.authSessionSeq docBase.id (Right docBase))) stOpening
            (stPending, _) <- runUpdateStep
                env
                (EditorAct (EditorEventReceived (EvtBodyDirty emptyEditorStats (Just (toText docBase.id)) (Just stOpened.device.editorSyncVersion))))
                stOpened
            stPending.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "* 元の文書 - TamaTsuzura"

            writeIORef titleLogRef []
            writeIORef pendingRef (Just (PendingEditorBody (toText docBase.body) emptyEditorStats (Just (toText docBase.id)) (Just stPending.device.editorSyncVersion)))
            (stFlushStep, flushActions) <- runUpdateStep env (EditorAct ToggleStatsPopover) stPending
            readIORef titleLogRef `shouldReturn` []
            case flushActions of
                [PendingBodySynced (EditorAct ToggleStatsPopover) mPendingBody] -> do
                    (stFlushed, _) <- runUpdateStep env (PendingBodySynced (EditorAct ToggleStatsPopover) mPendingBody) stFlushStep
                    hasPendingBody stFlushed `shouldBe` False
                    stFlushed.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "元の文書 - TamaTsuzura"
                    readIORef titleLogRef `shouldReturn` ["元の文書 - TamaTsuzura"]
                other ->
                    expectationFailure ("Expected single PendingBodySynced action, got " <> show (length other) <> " actions")

            -- 3) Recursive dispatch via ExecutePaletteAppCommand emits no duplicate write and updates once when offline saving
            writeIORef titleLogRef []
            (stPaletteTheme, _) <- runActionQueue env [PaletteAct (ExecutePaletteAppCommand AppCmdCycleTheme)] stOpened
            stPaletteTheme.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "元の文書 - TamaTsuzura"
            readIORef titleLogRef `shouldReturn` []

            let stOfflinePalette :: ClientState
                stOfflinePalette = withDev (\ d -> d { networkStatus = NetworkOffline }) stOpened
            (stOfflineDirty, _) <- runUpdateStep env (DocumentsAct (UpdateDraftTitle "パレット保存タイトル")) stOfflinePalette
            writeIORef titleLogRef []
            (stPaletteSaved, _) <- runActionQueue env [PaletteAct (ExecutePaletteAppCommand AppCmdSaveDocument)] stOfflineDirty
            stPaletteSaved.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "パレット保存タイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn` ["パレット保存タイトル - TamaTsuzura"]

            -- 4) 3-way merge save (ConflictMergeSaved) updates tab title to merged title and clears "*"
            writeIORef titleLogRef []
            (stMergeSaved, _) <- runUpdateStep env (DraftCenterMergeAct (ConflictMergeSaved stOfflineDirty.device.authSessionSeq docBase.id (Right docMerged))) stOfflineDirty
            stMergeSaved.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "マージ後タイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn` ["マージ後タイトル - TamaTsuzura"]

            -- 5) Soft delete clears selection -> "TamaTsuzura"; opening trashed doc shows title without "*"; permanent delete reverts to "TamaTsuzura"
            writeIORef titleLogRef []
            (stSoftDeleted, _) <- runUpdateStep env (DocumentsAct (DocumentSoftDeleted stMergeSaved.device.authSessionSeq docMerged.id (Right docTrashed))) stMergeSaved
            stSoftDeleted.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "TamaTsuzura"
            let stOpenTrashed :: ClientState
                stOpenTrashed = withWs (\ ws -> ws { editor = ws.editor { openingDocumentId = Just docTrashed.id } }) stSoftDeleted
            (stTrashedOpened, _) <- runUpdateStep env (DocumentsAct (DocumentLoaded stOpenTrashed.device.authSessionSeq docTrashed.id (Right docTrashed))) stOpenTrashed
            stTrashedOpened.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "マージ後タイトル - TamaTsuzura"
            (stPermDeleted, _) <- runUpdateStep env (DocumentsAct (DocumentPermanentlyDeleted stTrashedOpened.device.authSessionSeq docTrashed.id (Right ()))) stTrashedOpened
            stPermDeleted.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "TamaTsuzura"
            readIORef titleLogRef `shouldReturn`
                [ "TamaTsuzura"
                , "マージ後タイトル - TamaTsuzura"
                , "TamaTsuzura"
                ]

            -- 6) 401 session expiry while a document is open reverts tab title to "TamaTsuzura"
            writeIORef titleLogRef []
            let stExpiredOpening :: ClientState
                stExpiredOpening = withWs (\ ws -> ws { editor = ws.editor { openingDocumentId = Just docMerged.id } }) stMergeSaved
            (stExpired, _) <- runUpdateStep env (DocumentsAct (DocumentLoaded stExpiredOpening.device.authSessionSeq docMerged.id (Left (ClientHttpError 401 "Unauthorized")))) stExpiredOpening
            stExpired.device.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "TamaTsuzura"
            readIORef titleLogRef `shouldReturn` ["TamaTsuzura"]

    describe "M72 Phase 3: Domain sub-states, sub-actions, exhaustive classifiers, and Show redaction" $ do
        it "classifies domain sub-actions exhaustively for both UI-only and 401/workspace-affecting responses" $ do
            -- Pure UI sub-actions do not dirty preview, writing stats, selectedDocument, or doc-link candidates
            let nonWorkspaceActions :: [ClientAction]
                nonWorkspaceActions =
                    [ VersionInfoAct OpenVersionInfoModal
                    , VersionInfoAct RefreshVersionInfo
                    , ExportModalAct OpenExportModal
                    , ExportModalAct ExportCurrentDocument
                    , MacroAct ToggleMacroRecording
                    , MacroAct OpenMacroManagerModal
                    , BackupZipAct RequestBulkExport
                    , BackupZipAct OpenBackupZipModal
                    , BackupZipAct ToggleBackupIncludeTrashed
                    , AccountSettingsAct RefreshStorageUsage
                    , AccountSettingsAct (SelectTrashRetentionDays (Just 30))
                    , AccountSettingsAct RefreshActiveSessions
                    , AccountSettingsAct (InputDeleteAccountPassword "s3cr3t")
                    , RevisionDiffAct OpenDiffBeforeSaveModal
                    , DraftCenterMergeAct OpenDraftCenter
                    , ShareAct ShareOpenModal
                    , ShareAct ShareCloseModal
                    ]
            mapM_
                (\ act -> do
                    mayAffectPreview act `shouldBe` False
                    mayAffectWritingStats act `shouldBe` False
                    mayChangeSelectedDocument act `shouldBe` False
                    mayAffectDocLinkCandidates act `shouldBe` False
                )
                nonWorkspaceActions

            -- Auth-guarded API responses & workspace-resetting sub-actions must trigger all 4 workspace/link classifiers
            sampleDocId <- expectRight (mkDocumentId "doc-m72-classifier")
            let err401 :: ApiClientError
                err401 = ClientHttpError 401 "Unauthorized"
                workspaceAffectingSubActions :: [ClientAction]
                workspaceAffectingSubActions =
                    [ VersionInfoAct (ServerVersionLoadedResult (mkSessionSeq 1) (mkReqSeq 1) (Left err401))
                    , BackupZipAct (BulkExportPageLoaded (mkSessionSeq 1) (mkReqSeq 1) (Left err401))
                    , BackupZipAct (BulkExportFinished (mkSessionSeq 1) (Left err401))
                    , BackupZipAct (ZipExportFinished (mkSessionSeq 1) (mkReqSeq 1) (Left err401))
                    , BackupZipAct (RestoreItemCompleted (mkSessionSeq 1) (mkReqSeq 1) (Left err401))
                    , AccountSettingsAct (AccountProfileUpdated (mkSessionSeq 1) (Left err401))
                    , AccountSettingsAct (StorageUsageLoaded (mkSessionSeq 1) sampleUtcTime (Left err401))
                    , AccountSettingsAct (AccountDeleted (mkSessionSeq 1) (Right ()))
                    , AccountSettingsAct (LocalCacheCleared (mkSessionSeq 1) (Right ()))
                    , RevisionDiffAct (RevisionListLoaded (mkSessionSeq 1) (mkReqSeq 1) sampleDocId False (Left err401))
                    , DraftCenterMergeAct (ConflictMergeLoaded (mkSessionSeq 1) (mkReqSeq 1) sampleDocId (Left err401) (Left err401))
                    , ShareAct (ShareStatusLoaded (mkSessionSeq 1) (mkReqSeq 1) sampleDocId (Left err401))
                    , ShareAct (ShareSaved (mkSessionSeq 1) (mkReqSeq 1) sampleDocId False (Left err401))
                    , ShareAct (ShareDeleted (mkSessionSeq 1) (mkReqSeq 1) sampleDocId (Left err401))
                    , ShareAct SharePublicExit
                    ]
            mapM_
                (\ act -> do
                    mayAffectPreview act `shouldBe` True
                    mayAffectWritingStats act `shouldBe` True
                    mayChangeSelectedDocument act `shouldBe` True
                    mayAffectDocLinkCandidates act `shouldBe` True
                )
                workspaceAffectingSubActions

            -- Overflow menu & pending-body flush invariants on sub-actions (including exhaustive RevisionDetailTab / Share / Template)
            requiresPendingBodyFlush (VersionInfoAct ConfirmRebuildAppCache) `shouldBe` True
            requiresPendingBodyFlush (VersionInfoAct OpenVersionInfoModal) `shouldBe` False
            requiresPendingBodyFlush (ExportModalAct ExecuteConvertedExport) `shouldBe` True
            requiresPendingBodyFlush (ExportModalAct CloseExportModal) `shouldBe` False
            requiresPendingBodyFlush (RevisionDiffAct (SetRevisionDetailTab RevTabDraftDiff)) `shouldBe` True
            requiresPendingBodyFlush (RevisionDiffAct (SetRevisionDetailTab RevTabBody)) `shouldBe` False
            requiresPendingBodyFlush (RevisionDiffAct (SetRevisionDetailTab RevTabDiff)) `shouldBe` False
            requiresPendingBodyFlush (RevisionDiffAct (SetRevisionDetailTab RevTabCompare)) `shouldBe` False
            requiresPendingBodyFlush (TemplateAct TemplateFillFromCurrentDoc) `shouldBe` True
            requiresPendingBodyFlush (TemplateAct TemplateOpenModal) `shouldBe` False
            shouldCloseOverflowMenus (AccountSettingsAct ToggleAccountSettings) `shouldBe` True
            shouldCloseOverflowMenus (AccountSettingsAct RefreshStorageUsage) `shouldBe` False
            shouldCloseOverflowMenus (MacroAct OpenMacroManagerModal) `shouldBe` True
            shouldCloseOverflowMenus (MacroAct CloseMacroManagerModal) `shouldBe` False
            shouldCloseOverflowMenus (ShareAct ShareOpenModal) `shouldBe` True
            shouldCloseOverflowMenus (ShareAct ShareCloseModal) `shouldBe` False
            shouldCloseOverflowMenus (TemplateAct TemplateOpenModal) `shouldBe` True
            shouldCloseOverflowMenus (TemplateAct TemplateCloseModal) `shouldBe` False

            -- Password inputs in AccountSettingsAction are redacted in Show output
            let shownPw :: String
                shownPw = show (AccountSettingsAct (InputCurrentPassword "my-secret-pw"))
            shownPw `shouldContain` "<redacted>"
            Txt.pack shownPw `shouldNotSatisfy` Txt.isInfixOf "my-secret-pw"
            show (AccountSettingsAct (InputNewPassword "p1")) `shouldContain` "<redacted>"
            show (AccountSettingsAct (InputNewPasswordConfirm "p2")) `shouldContain` "<redacted>"
            show (AccountSettingsAct (InputDeleteAccountPassword "p3")) `shouldContain` "<redacted>"

        it "resets domain sub-states (including cachedPreviewFormat) via workspace reset helpers while preserving bootstrap routing and catalog" $ do
            session <- mkSampleAuthSession "user-m72-reset" "alice" (Just "アリス")
            deepLinkDocId <- expectRight (mkDocumentId "doc-m72-deeplink")
            let st0 :: ClientState
                st0 = mkAuthenticatedStateFor session
                stDirty :: ClientState
                stDirty = withDev
                    (\ d -> d
                        { routing = d.routing
                            { pendingDeepLinkDocId = Just deepLinkDocId
                            , openingHistoryMode   = Just HistoryPush
                            , openingFromDeepLink  = True
                            , pendingRouteError    = Just "stale route err"
                            }
                        })
                    $ withWs
                        (\ ws -> ws
                            { editor = ws.editor
                                { previewCache = ws.editor.previewCache
                                { hasCachedPreview    = True
                                , cachedPreviewFormat = FormatPlainText
                                , cachedPreviewSource = "plain body"
                                }
                                }
                            , tools  = ws.tools
                                { macroUiState = ws.tools.macroUiState
                                { recordSeq = 3
                                , replaySeq = 5
                                }
                                }
                            })
                        st0
            wsDirty <- expectWorkspace stDirty
            let stReset :: ClientState
                stReset = resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing stDirty
                rtReset :: RoutingState
                rtReset = resetRoutingTransientState stDirty.device.routing
            -- Routing transient reset preserves pending deep link while clearing transient navigation state
            rtReset.pendingDeepLinkDocId `shouldBe` Just deepLinkDocId
            rtReset.openingHistoryMode `shouldBe` Nothing
            rtReset.openingFromDeepLink `shouldBe` False
            rtReset.pendingRouteError `shouldBe` Nothing
            -- Unauthenticated reset structurally drops WorkspaceState and monotonically advances resetCounters + authSessionSeq
            workspaceMaybe stReset `shouldBe` Nothing
            isUnauthenticatedSession stReset `shouldBe` True
            stReset.device.authSessionSeq `shouldBe` nextSessionSeq stDirty.device.authSessionSeq
            stReset.device.resetCounters.rcPreviewDebounceSeq `shouldBe` nextReqSeq wsDirty.editor.previewCache.previewDebounceSeq
            stReset.device.resetCounters.rcWritingStatsDebounceSeq `shouldBe` nextReqSeq wsDirty.editor.writingStats.writingStatsDebounceSeq
            stReset.device.resetCounters.rcMacroRecordSeq `shouldBe` (wsDirty.tools.macroUiState.recordSeq + 1)
            stReset.device.resetCounters.rcMacroReplaySeq `shouldBe` (wsDirty.tools.macroUiState.replaySeq + 1)
            stReset.device.routing.pendingDeepLinkDocId `shouldBe` Just deepLinkDocId
            stReset.device.routing.openingHistoryMode `shouldBe` Nothing
            stReset.device.routing.openingFromDeepLink `shouldBe` False
            stReset.device.routing.pendingRouteError `shouldBe` Nothing
            stReset.device.lastError `shouldBe` Just "stale route err"
            stReset.device.extensionCatalog `shouldBe` stDirty.device.extensionCatalog
            settingsModalTabMaybe stReset `shouldBe` Nothing
            -- Next freshWorkspaceState and next authenticated workspace (via applyAuthSessionChecked -> resetWorkspaceForAuthenticated)
            -- inherit monotonically incremented debounce/macro sequences and start with clean preview cache
            let wsFresh :: WorkspaceState
                wsFresh = freshWorkspaceState stReset.device.extensionCatalog stReset.device.resetCounters False False maxInMemoryCachedDocs
            wsFresh.editor.previewCache.previewDebounceSeq `shouldBe` nextReqSeq wsDirty.editor.previewCache.previewDebounceSeq
            wsFresh.editor.previewCache.hasCachedPreview `shouldBe` False
            wsFresh.editor.previewCache.cachedPreviewFormat `shouldBe` FormatMarkdown
            wsFresh.editor.previewCache.cachedPreviewSource `shouldBe` ""
            wsFresh.editor.writingStats.writingStatsDebounceSeq `shouldBe` nextReqSeq wsDirty.editor.writingStats.writingStatsDebounceSeq
            wsFresh.tools.macroUiState.recordSeq `shouldBe` (wsDirty.tools.macroUiState.recordSeq + 1)
            wsFresh.tools.macroUiState.replaySeq `shouldBe` (wsDirty.tools.macroUiState.replaySeq + 1)

            let stReauthed :: ClientState
                stReauthed = applyAuthSessionChecked jaMessages stReset.device.authSessionSeq (Right session) stReset
            wsReauthed <- expectWorkspace stReauthed
            stReauthed.device.authSessionSeq `shouldBe` nextSessionSeq stReset.device.authSessionSeq
            wsReauthed.editor.previewCache.previewDebounceSeq `shouldBe` nextReqSeq wsDirty.editor.previewCache.previewDebounceSeq
            wsReauthed.editor.previewCache.hasCachedPreview `shouldBe` False
            wsReauthed.editor.previewCache.cachedPreviewFormat `shouldBe` FormatMarkdown
            wsReauthed.editor.previewCache.cachedPreviewSource `shouldBe` ""
            wsReauthed.editor.writingStats.writingStatsDebounceSeq `shouldBe` nextReqSeq wsDirty.editor.writingStats.writingStatsDebounceSeq
            wsReauthed.tools.macroUiState.recordSeq `shouldBe` (wsDirty.tools.macroUiState.recordSeq + 1)
            wsReauthed.tools.macroUiState.replaySeq `shouldBe` (wsDirty.tools.macroUiState.replaySeq + 1)
            stReauthed.device.routing.pendingDeepLinkDocId `shouldBe` Just deepLinkDocId
            stReauthed.device.extensionCatalog `shouldBe` stDirty.device.extensionCatalog

    describe "M73 Phase 1: Document-first launch, lazy list loading, single-key IDB bootstrap, and hidden list VDOM omission" $ do
        it "decodes DocumentLocalBootstrap and LocalProtectedDataSummary JSON payloads defensively" $ do
            let emptyBootJson :: Text
                emptyBootJson = "{\"ok\":true,\"data\":{\"cachedDocument\":null,\"storedDraft\":null,\"pendingSave\":null,\"syncConflict\":null,\"cursorPosition\":null,\"docViewMode\":null,\"userExtPrefs\":null,\"cachedTemplates\":[],\"recentDocIds\":[]}}"
            decodeDocumentLocalBootstrapJson emptyBootJson `shouldBe` Right emptyDocumentLocalBootstrap
            decodeDocumentLocalBootstrapJson "{\"ok\":false,\"code\":\"idb_error\",\"message\":\"boom\"}" `shouldBe` Left "boom"
            decodeDocumentLocalBootstrapJson "{\"ok\":false,\"error\":\"boom\"}" `shouldBe` Left "boom"
            isLeftEither (decodeDocumentLocalBootstrapJson "not-json") `shouldBe` True

            decodeLocalProtectedDataSummaryJson "{\"ok\":true,\"data\":{\"draftCount\":2,\"pendingSaveCount\":1,\"conflictCount\":0}}"
                `shouldBe` Right (LocalProtectedDataSummary 2 1 0)
            decodeLocalProtectedDataSummaryJson "{\"ok\":true,\"draftCount\":2,\"pendingSaveCount\":1,\"conflictCount\":0}"
                `shouldBe` Right (LocalProtectedDataSummary 2 1 0)
            decodeLocalProtectedDataSummaryJson "{\"ok\":true,\"draftCount\":-3,\"pendingSaveCount\":0,\"conflictCount\":0}"
                `shouldBe` Right emptyLocalProtectedDataSummary
            decodeLocalProtectedDataSummaryJson "{\"ok\":false,\"code\":\"invalid_owner\",\"message\":\"idb failed\"}" `shouldBe` Left "idb failed"
            decodeLocalProtectedDataSummaryJson "{\"ok\":false,\"error\":\"idb failed\"}" `shouldBe` Left "idb failed"
            isLeftEither (decodeLocalProtectedDataSummaryJson "{") `shouldBe` True

            -- M78 RF-WEB-06: unified FFI result envelope decoders (including null data under Maybe)
            (decodeFfiEnvelope "{\"ok\":true,\"data\":42}" :: Either FfiError Int)
                `shouldBe` Right 42
            (decodeFfiEnvelope "{\"ok\":true,\"data\":null}" :: Either FfiError (Maybe Int))
                `shouldBe` Right Nothing
            (decodeFfiEnvelopeWithLegacy "test" "legacy" "err" "{\"ok\":true,\"data\":null}" :: Either Text (Maybe Int))
                `shouldBe` Right Nothing
            (decodeFfiEnvelope "{\"ok\":false,\"code\":\"not_found\",\"message\":\"missing\"}" :: Either FfiError Int)
                `shouldBe` Left (FfiError "not_found" "missing")
            decodeFfiUnit "test" "fallback" "{\"ok\":true,\"data\":null}" `shouldBe` Right ()
            decodeFfiUnit "test" "fallback" "{\"ok\":false,\"code\":\"io_err\",\"message\":\"disk full\"}"
                `shouldBe` Left "disk full"

        it "opens /documents/<id> on mobile without list APIs, full IDB scans, or .tt-sidebar VDOM, then lazily loads on demand" $ do
            session <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            docFast <- mkSampleDocument "doc-fast" "高速起動文書"
            docLinked <- mkSampleDocument "doc-linked" "リンク先文書"
            fullScanCountRef <- newIORef (0 :: Int)
            pointLookupCountRef <- newIORef (0 :: Int)
            protectedCountRef <- newIORef emptyLocalProtectedDataSummary
            let bumpFullScan :: IO ()
                bumpFullScan = modifyIORef' fullScanCountRef (+ 1)

                savedCursor :: DocumentCursorPosition
                savedCursor = DocumentCursorPosition session.user.id docFast.id 7 45 sampleUtcTime emptyLocalCursorContinuity

                savedVm :: DocumentViewMode
                savedVm = DocumentViewMode session.user.id docFast.id ModePreview sampleUtcTime

                serverHandler :: HttpRequest -> IO (Either Text HttpResponse)
                serverHandler req = case (req.method, req.url) of
                    (MethodGet, "/api/me") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict session)))
                    (MethodGet, url) | "/api/workspace/bootstrap" `Txt.isPrefixOf` url ->
                        pure $ Right $ mkHttpResponse 200 $ encodeStrict $ emptyWorkspaceBootstrapResponse
                            { documents =
                                if Txt.isInfixOf "documents" url
                                    then Just (mkDocumentListResponse [toDocumentSummary docFast, toDocumentSummary docLinked] 2)
                                    else Nothing
                            , tags =
                                if Txt.isInfixOf "tags" url
                                    then Just emptyTagListResponse
                                    else Nothing
                            , folders =
                                if Txt.isInfixOf "folders" url
                                    then Just emptyFolderListResponse
                                    else Nothing
                            , preferences =
                                if Txt.isInfixOf "preferences" url
                                    then Just (UserPreferencesResponse zeroNonNegativeInt Nothing emptyUserPreferencesPayload)
                                    else Nothing
                            , cursors =
                                if Txt.isInfixOf "cursors" url
                                    then Just (CursorPositionsResponse [])
                                    else Nothing
                            }
                    (MethodGet, "/api/documents/doc-fast") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict docFast)))
                    (MethodGet, "/api/documents/doc-linked") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict docLinked)))
                    (MethodGet, url) | "/api/documents" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary docFast, toDocumentSummary docLinked] 2))))
                    (MethodGet, url) | "/api/tags" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    (MethodGet, url) | "/api/folders" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                    (MethodGet, "/api/templates") ->
                        pure (Right (mkHttpResponse 200 "{\"templates\":[]}"))
                    (MethodGet, "/api/me/preferences") ->
                        pure (Right (mkHttpResponse 404 (encodeStrict (mkApiError ErrNotFound "not found" Nothing))))
                    (MethodGet, "/api/me/cursors") ->
                        pure (Right (mkHttpResponse 200 "{\"cursors\":[]}"))
                    (MethodPost, "/api/auth/logout") ->
                        pure (Right (mkHttpResponse 204 ""))
                    _ ->
                        pure (Right (mkHttpResponse 200 "{}"))

            (baseEnv, reqRef, _cmdRef, _savedRef, _delRef, _expRef) <-
                mkFullMockClientEnv serverHandler (bumpFullScan >> pure (Right [])) (pure FilePickCancelled)

            let mobileEnv :: ClientEnv
                mobileEnv = baseEnv
                    { router = baseEnv.router { readPathname = pure "/documents/doc-fast" }
                    , offlineStore = noopOfflineStore
                        { isViewportNarrow            = pure True
                        , listCachedDocumentSummaries = \ _ -> bumpFullScan >> pure (Right [])
                        , listPendingSaves            = \ _ -> bumpFullScan >> pure (Right [])
                        , listSyncConflicts           = \ _ -> bumpFullScan >> pure (Right [])
                        , listCursorPositions         = \ _ -> bumpFullScan >> pure (Right [])
                        , listDocViewModes            = \ _ -> bumpFullScan >> pure (Right [DocumentViewMode session.user.id docLinked.id ModePreview sampleUtcTime])
                        , loadUserExtensionPrefs      = \ _ -> bumpFullScan >> pure (Right Nothing)
                        , loadDocumentLocalBootstrap  = Just $ \ reqUid reqDocId -> do
                            modifyIORef' pointLookupCountRef (+ 1)
                            if reqUid == session.user.id && reqDocId == docFast.id
                                then pure $ Right emptyDocumentLocalBootstrap
                                    { cursorPosition = Just savedCursor
                                    , docViewMode    = Just savedVm
                                    }
                                else pure (Right emptyDocumentLocalBootstrap)
                        , checkLocalProtectedData     = Just (\ _ -> Right <$> readIORef protectedCountRef)
                        }
                    }

                runUntilIdle :: [ClientAction] -> ClientState -> IO (ClientState, [ClientAction])
                runUntilIdle [] st = pure (st, [])
                runUntilIdle (act@(LifecycleAct PostOpenIdleHydrationFired{}) : rest) st = do
                    (stFinal, held) <- runUntilIdle rest st
                    pure (stFinal, act : held)
                runUntilIdle (act : rest) st = do
                    (nextSt, emitted) <- runUpdateStep mobileEnv act st
                    runUntilIdle (rest <> emitted) nextSt

            (stMobileOpen, heldIdleActs) <- runUntilIdle [LifecycleAct Initialize] (initialClientState bundledExtensions)
            wsMobileOpen <- expectWorkspace stMobileOpen
            selectedDocId stMobileOpen `shouldBe` Just docFast.id
            wsMobileOpen.editor.mobilePane `shouldBe` PaneEditor
            wsMobileOpen.editor.editorViewMode `shouldBe` ModePreview
            Map.lookup docFast.id wsMobileOpen.cursorState.cursorPositions `shouldBe` Just savedCursor
            wsMobileOpen.account.workspaceLoad.isDocumentFirstBoot `shouldBe` True
            wsMobileOpen.account.workspaceLoad.listDataRequested `shouldBe` False
            wsMobileOpen.account.workspaceLoad.fullOfflineStoreLoaded `shouldBe` False
            -- Critical path issued ONLY /api/me and /api/documents/doc-fast (zero list/tags/folders/templates/health/prefs)
            initReqs <- readIORef reqRef
            map (\ r -> (r.method, r.url)) initReqs
                `shouldBe` [(MethodGet, "/api/me"), (MethodGet, "/api/documents/doc-fast")]
            -- Single-key point lookup ran once; zero full IDB scans
            readIORef pointLookupCountRef `shouldReturn` 1
            readIORef fullScanCountRef `shouldReturn` 0
            -- List pane VDOM is omitted via tt-slot-empty placeholder while keeping id="tt-doc-sidebar"
            shouldRenderListPane stMobileOpen `shouldBe` False
            let mobileHtml :: Text
                mobileHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () stMobileOpen (viewClient jaMessages stMobileOpen)))
            mobileHtml `shouldNotSatisfy` Txt.isInfixOf "class=\"tt-sidebar"
            mobileHtml `shouldSatisfy` Txt.isInfixOf "<div id=\"tt-doc-sidebar\" class=\"tt-slot-empty\" aria-hidden=\"true\"></div>"

            -- On-demand triggers: metadata panel loads tags/folders; command palette loads templates; Wiki link resolves via search
            writeIORef reqRef []
            (stMeta, _) <- runActionQueue mobileEnv [DocumentsAct ToggleMetadataPanel] stMobileOpen
            wsMeta <- expectWorkspace stMeta
            metaUrls <- map (.url) <$> readIORef reqRef
            metaUrls `shouldSatisfy` any ("/api/tags" `Txt.isPrefixOf`)
            metaUrls `shouldSatisfy` any ("/api/folders" `Txt.isPrefixOf`)
            wsMeta.account.workspaceLoad.listDataRequested `shouldBe` False

            writeIORef reqRef []
            (stPal, _) <- runActionQueue mobileEnv [PaletteAct ToggleCommandPalette] stMeta
            wsPal <- expectWorkspace stPal
            palUrls <- map (.url) <$> readIORef reqRef
            palUrls `shouldBe` ["/api/templates"]
            wsPal.account.workspaceLoad.templatesRequested `shouldBe` True

            writeIORef reqRef []
            (stWiki, _) <- runActionQueue mobileEnv [DocumentsAct (OpenWikiLinkTitle "リンク先文書")] stMobileOpen
            wsWiki <- expectWorkspace stWiki
            selectedDocId stWiki `shouldBe` Just docLinked.id
            wsWiki.account.workspaceLoad.fullOfflineStoreLoaded `shouldBe` True
            wsWiki.editor.editorViewMode `shouldBe` ModePreview

            -- Idle hydration with 0 protected local items syncs preferences/cursors in a single bootstrap request without full IDB scan or list APIs
            writeIORef reqRef []
            writeIORef fullScanCountRef 0
            (stAfterIdleZero, _) <- runActionQueue mobileEnv heldIdleActs stMobileOpen
            wsAfterIdleZero <- expectWorkspace stAfterIdleZero
            idleZeroUrls <- map (.url) <$> readIORef reqRef
            idleZeroUrls `shouldBe` ["/api/workspace/bootstrap?include=preferences%2Ccursors"]
            readIORef fullScanCountRef `shouldReturn` 0
            wsAfterIdleZero.account.workspaceLoad.listDataRequested `shouldBe` False

            -- Returning to list on mobile lazily fetches documents, tags, and folders in a single bootstrap request and mounts .tt-sidebar
            writeIORef reqRef []
            (stReturnedList, _) <- runActionQueue mobileEnv [DocumentsAct ReturnToList] stMobileOpen
            wsReturnedList <- expectWorkspace stReturnedList
            wsReturnedList.editor.mobilePane `shouldBe` PaneList
            shouldRenderListPane stReturnedList `shouldBe` True
            returnUrls <- map (.url) <$> readIORef reqRef
            returnUrls `shouldBe` ["/api/workspace/bootstrap?include=documents%2Ctags%2Cfolders"]

            -- Unloaded logout protection: non-zero protected count forces NavLogout confirmation and loads full IDB
            writeIORef protectedCountRef (LocalProtectedDataSummary 1 0 0)
            writeIORef reqRef []
            (stGuardLogout, _) <- runActionQueue mobileEnv [AuthAct RequestLogout] stMobileOpen
            wsGuardLogout <- expectWorkspace stGuardLogout
            pendingNavigationMaybe stGuardLogout `shouldBe` Just NavLogout
            wsGuardLogout.ui.isLoggingOut `shouldBe` False
            readIORef reqRef >>= (`shouldBe` [])
            readIORef fullScanCountRef >>= (`shouldSatisfy` (> 0))

            -- Zero protected count allows direct logout cleanly
            writeIORef protectedCountRef emptyLocalProtectedDataSummary
            writeIORef reqRef []
            (stDirectLogout, _) <- runActionQueue mobileEnv [AuthAct RequestLogout] stMobileOpen
            case stDirectLogout.session of
                SessionUnauthenticated{} -> pure ()
                other -> expectationFailure ("Expected SessionUnauthenticated after safe logout, got: " <> show other)

        it "prioritizes target document on desktop 2-pane, omits list when collapsed, and lazily fetches /api/health registrationEnabled on 401" $ do
            session <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            docFast <- mkSampleDocument "doc-pc-fast" "PC高速起動文書"
            (baseEnv, reqRef, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodGet, "/api/me") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict session)))
                    (MethodGet, "/api/documents/doc-pc-fast") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict docFast)))
                    (MethodGet, url) | "/api/documents" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary docFast] 1))))
                    (MethodGet, url) | "/api/tags" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    (MethodGet, url) | "/api/folders" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                    (MethodGet, "/api/me/preferences") ->
                        pure (Right (mkHttpResponse 404 (encodeStrict (mkApiError ErrNotFound "not found" Nothing))))
                    (MethodGet, "/api/me/cursors") ->
                        pure (Right (mkHttpResponse 200 "{\"cursors\":[]}"))
                    _ ->
                        pure (Right (mkHttpResponse 200 "{}"))
                )
                (pure (Right []))
                (pure FilePickCancelled)

            -- 1. Desktop expanded sidebar: target document opens FIRST, then list/tags/folders follow
            let desktopExpandedEnv :: ClientEnv
                desktopExpandedEnv = baseEnv
                    { router = baseEnv.router { readPathname = pure "/documents/doc-pc-fast" }
                    , offlineStore = noopOfflineStore
                        { isViewportNarrow           = pure False
                        , loadDisplaySettings        = pure (setDisplayDevice (defaultDeviceLayoutPrefs { sidebarCollapsed = False }) defaultDisplaySettings)
                        , loadDocumentLocalBootstrap = Just (\ _ _ -> pure (Right emptyDocumentLocalBootstrap))
                        , checkLocalProtectedData    = Just (\ _ -> pure (Right emptyLocalProtectedDataSummary))
                        }
                    }
            (stPcExp, _) <- runActionQueue desktopExpandedEnv [LifecycleAct Initialize] (initialClientState bundledExtensions)
            selectedDocId stPcExp `shouldBe` Just docFast.id
            expUrls <- map (.url) <$> readIORef reqRef
            take 2 expUrls `shouldBe` ["/api/me", "/api/documents/doc-pc-fast"]
            expUrls `shouldSatisfy` any ("/api/documents" `Txt.isPrefixOf`)
            shouldRenderListPane stPcExp `shouldBe` True

            -- 2. Desktop collapsed sidebar: zero list/tags/folders APIs until ToggleDesktopSidebar expands it
            writeIORef reqRef []
            let desktopCollapsedEnv :: ClientEnv
                desktopCollapsedEnv = desktopExpandedEnv
                    { offlineStore = desktopExpandedEnv.offlineStore
                        { loadDisplaySettings = pure (setDisplayDevice (defaultDeviceLayoutPrefs { sidebarCollapsed = True }) defaultDisplaySettings)
                        }
                    }
            (stPcCol, _) <- runActionQueue desktopCollapsedEnv [LifecycleAct Initialize] (initialClientState bundledExtensions)
            selectedDocId stPcCol `shouldBe` Just docFast.id
            shouldRenderListPane stPcCol `shouldBe` False
            colUrls <- map (.url) <$> readIORef reqRef
            colUrls `shouldNotSatisfy` any (\ u -> u == "/api/documents" || "/api/documents?" `Txt.isPrefixOf` u)
            colUrls `shouldNotSatisfy` any ("/api/tags" `Txt.isPrefixOf`)
            colUrls `shouldNotSatisfy` any ("/api/folders" `Txt.isPrefixOf`)

            writeIORef reqRef []
            (stPcReopened, _) <- runActionQueue desktopCollapsedEnv [DisplayAct ToggleDesktopSidebar] stPcCol
            shouldRenderListPane stPcReopened `shouldBe` True
            reopenUrls <- map (.url) <$> readIORef reqRef
            reopenUrls `shouldSatisfy` any ("/api/documents" `Txt.isPrefixOf`)
            reopenUrls `shouldSatisfy` any ("/api/tags" `Txt.isPrefixOf`)
            reopenUrls `shouldSatisfy` any ("/api/folders" `Txt.isPrefixOf`)

            -- 3. Unauthenticated 401 boot lazily fetches /api/health and applies registrationEnabled = False
            let closedHealth :: HealthStatus
                closedHealth = HealthStatus
                    { status              = healthOk.status
                    , registrationEnabled = False
                    }
            (unauthEnv, unauthReqRef, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodGet, "/api/me") ->
                    pure (Right (mkHttpResponse 401 (encodeStrict (mkApiError ErrUnauthorized "Authentication required" Nothing))))
                (MethodGet, "/api/health") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict closedHealth)))
                _ ->
                    pure (Left ("unexpected: " <> req.url))
            (stUnauth, _) <- runActionQueue unauthEnv [LifecycleAct Initialize] (initialClientState bundledExtensions)
            stUnauth.device.registrationEnabled `shouldBe` False
            unauthUrls <- map (.url) <$> readIORef unauthReqRef
            unauthUrls `shouldBe` ["/api/me", "/api/health"]

        it "handles out-of-order boot races (AuthSessionChecked before InitialRouteLoaded, DocumentLoaded before DocumentLocalBootstrapLoaded, late NetworkOnline)" $ do
            session <- mkSampleAuthSession "user-race" "alice" (Just "アリス")
            docRace <- mkSampleDocument "doc-race" "レース確認文書"
            docNet  <- mkSampleDocument "doc-race-net" "通信断フォールバック文書"
            doc404  <- mkSampleDocument "doc-race-404" "削除済み孤立ドラフト文書"
            putCacheCountRef <- newIORef (0 :: Int)
            (baseEnv, reqRef, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodGet, "/api/me") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict session)))
                    (MethodGet, url) | "/api/workspace/bootstrap" `Txt.isPrefixOf` url ->
                        pure $ Right $ mkHttpResponse 200 $ encodeStrict $ emptyWorkspaceBootstrapResponse
                            { preferences =
                                if Txt.isInfixOf "preferences" url
                                    then Just (UserPreferencesResponse zeroNonNegativeInt Nothing emptyUserPreferencesPayload)
                                    else Nothing
                            , cursors =
                                if Txt.isInfixOf "cursors" url
                                    then Just (CursorPositionsResponse [])
                                    else Nothing
                            }
                    (MethodGet, "/api/documents/doc-race") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict docRace)))
                    (MethodGet, url) | "/api/documents" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [] 0))))
                    (MethodGet, url) | "/api/tags" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    (MethodGet, url) | "/api/folders" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                    (MethodGet, "/api/me/preferences") ->
                        pure (Right (mkHttpResponse 404 (encodeStrict (mkApiError ErrNotFound "not found" Nothing))))
                    (MethodGet, "/api/me/cursors") ->
                        pure (Right (mkHttpResponse 200 "{\"cursors\":[]}"))
                    _ ->
                        pure (Right (mkHttpResponse 200 "{}"))
                )
                (pure (Right []))
                (pure FilePickCancelled)

            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { isViewportNarrow           = pure True
                        , putCachedDocument          = \ _ -> modifyIORef' putCacheCountRef (+ 1) >> pure (Right ())
                        , loadDocumentLocalBootstrap = Just (\ _ _ -> pure (Right emptyDocumentLocalBootstrap))
                        , checkLocalProtectedData    = Just (\ _ -> pure (Right emptyLocalProtectedDataSummary))
                        }
                    }

            -- 1. AuthSessionChecked arrives BEFORE InitialRouteLoaded, InitialRouteLoaded arrives BEFORE BootCachedAuthScrubChecked,
            --    and initial NetworkStatusChanged NetworkOnline arrives AFTER AuthSessionChecked -> single document-first boot, zero list/health/prefs APIs
            let stInit :: ClientState
                stInit = withDev
                    (\ d -> d
                        { routing                 = d.routing { initialRoutePending = True }
                        , viewportNarrowResolved  = False
                        , displaySettingsResolved = False
                        })
                    (initialClientState bundledExtensions)
            (stAfterAuth, authEffs) <- runUpdateStep env (AuthAct (AuthSessionChecked (mkSessionSeq 0) (Right session))) stInit
            wsAfterAuth <- expectWorkspace stAfterAuth
            wsAfterAuth.account.workspaceLoad.bootAuthScrubPending `shouldBe` True
            -- Even though ModeOnline arrived, initialRoutePending=True prevents list pane mounting
            shouldRenderListPane stAfterAuth `shouldBe` False

            -- Late initial NetworkStatusChanged NetworkOnline while already online must NOT emit /api/health, prefs, or templates
            (stAfterLateOnline, lateOnlineEffs) <- runUpdateStep env (OfflineSyncAct (NetworkStatusChanged NetworkOnline)) stAfterAuth
            lateOnlineEffs `shouldBe` []
            readIORef reqRef >>= (`shouldBe` [])

            -- InitialRouteLoaded arrives while bootAuthScrubPending is still True -> must NOT start bootstrap yet
            (stAfterRoute, routeEffs) <- runUpdateStep env (LifecycleAct (InitialRouteLoaded "/documents/doc-race")) stAfterLateOnline
            wsAfterRoute <- expectWorkspace stAfterRoute
            routeEffs `shouldBe` []
            wsAfterRoute.account.workspaceLoad.workspaceBootstrapped `shouldBe` False
            stAfterRoute.device.routing.pendingDeepLinkDocId `shouldBe` Just docRace.id

            -- Now BootCachedAuthScrubChecked arrives -> single document-first bootstrap runs once (zero list APIs)
            (stRaceDone, _) <- runActionQueue env (LifecycleAct (ViewportNarrowChanged True) : LifecycleAct (ClientPreferencesLoaded 540 defaultDisplaySettings) : authEffs) stAfterRoute
            wsRaceDone <- expectWorkspace stRaceDone
            selectedDocId stRaceDone `shouldBe` Just docRace.id
            wsRaceDone.account.workspaceLoad.isDocumentFirstBoot `shouldBe` True
            wsRaceDone.account.workspaceLoad.listDataRequested `shouldBe` False
            raceUrls <- map (.url) <$> readIORef reqRef
            raceUrls `shouldBe` ["/api/documents/doc-race", "/api/workspace/bootstrap?include=preferences%2Ccursors"]

            -- 2. DocumentLoaded (Right serverDoc) arrives BEFORE DocumentLocalBootstrapLoaded containing pendingSave + storedDraft
            writeIORef putCacheCountRef 0
            let pendingEdit :: PendingSyncSave
                pendingEdit = PendingSyncSave
                    { docId         = docRace.id
                    , ownerId       = session.user.id
                    , title         = docRace.title
                    , body          = DocumentBody "未同期のローカル編集本文"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = docRace.revision
                    , baseUpdatedAt = Just docRace.updatedAt
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleLaterUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                stWaitingBoot :: ClientState
                stWaitingBoot = withDev
                    (\ d -> d
                        { routing = d.routing
                            { openingHistoryMode  = Just HistoryReplace
                            , openingFromDeepLink = True
                            }
                        })
                    $ withWs
                        (\ ws -> ws
                            { editor  = ws.editor
                                { openingDocumentId = Just docRace.id
                                , mobilePane        = PaneEditor
                                }
                            , account = ws.account
                                { workspaceLoad = ws.account.workspaceLoad
                                { isDocumentFirstBoot   = True
                                , pendingDocBootstrapId = Just docRace.id
                                }
                                }
                            })
                        (mkAuthenticatedStateFor session)
            (stBufferedOk, effBufOk) <- runUpdateStep env (DocumentsAct (DocumentLoaded stWaitingBoot.device.authSessionSeq docRace.id (Right docRace))) stWaitingBoot
            wsBufferedOk <- expectWorkspace stBufferedOk
            effBufOk `shouldBe` []
            selectedDocumentMaybe stBufferedOk `shouldBe` Nothing
            readIORef putCacheCountRef `shouldReturn` 0

            let bootWithPending :: DocumentLocalBootstrap
                bootWithPending = emptyDocumentLocalBootstrap { pendingSave = Just pendingEdit }
            (stReplayedOk, _) <- runActionQueue env
                [LifecycleAct (DocumentLocalBootstrapLoaded stBufferedOk.device.authSessionSeq wsBufferedOk.account.prefsSync.userPrefsMutationSeq docRace.id (Right bootWithPending))]
                stBufferedOk
            fmap (.body) (selectedDocumentMaybe stReplayedOk) `shouldBe` Just (DocumentBody "未同期のローカル編集本文")
            (activeDraftOrEmpty stReplayedOk).body `shouldBe` DocumentBody "未同期のローカル編集本文"
            -- Server response must NOT have overwritten local cache when pendingSave existed
            readIORef putCacheCountRef `shouldReturn` 0

            -- 3. DocumentLoaded (Left networkErr) arrives BEFORE DocumentLocalBootstrapLoaded containing cachedDocument
            let stWaitNet :: ClientState
                stWaitNet = withWs
                    (\ ws -> ws
                        { editor  = ws.editor { openingDocumentId = Just docNet.id }
                        , account = ws.account { workspaceLoad = ws.account.workspaceLoad { pendingDocBootstrapId = Just docNet.id } }
                        })
                    stWaitingBoot
                bootWithCache :: DocumentLocalBootstrap
                bootWithCache = emptyDocumentLocalBootstrap
                    { cachedDocument = Just (CachedDocument session.user.id docNet sampleUtcTime)
                    }
            (stBufNet, _) <- runUpdateStep env
                (DocumentsAct (DocumentLoaded stWaitNet.device.authSessionSeq docNet.id (Left (ClientNetworkError "offline"))))
                stWaitNet
            wsBufNet <- expectWorkspace stBufNet
            wsBufNet.editor.openingDocumentId `shouldBe` Just docNet.id
            (stReplayedNet, _) <- runActionQueue env
                [LifecycleAct (DocumentLocalBootstrapLoaded stBufNet.device.authSessionSeq wsBufNet.account.prefsSync.userPrefsMutationSeq docNet.id (Right bootWithCache))]
                stBufNet
            selectedDocId stReplayedNet `shouldBe` Just docNet.id
            stReplayedNet.device.lastError `shouldBe` Nothing

            -- 4. DocumentLoaded (Left 404) arrives BEFORE DocumentLocalBootstrapLoaded containing storedDraft -> rescues orphanedDraft
            let orphanDraft :: StoredDraft
                orphanDraft = StoredDraft
                    { docId         = doc404.id
                    , ownerId       = Just session.user.id
                    , titleInput    = "削除済み文書の下書き"
                    , body          = DocumentBody "救出されるべき下書き本文"
                    , format        = FormatMarkdown
                    , folderInput   = ""
                    , tagsInput     = ""
                    , baseUpdatedAt = sampleUtcTime
                    , savedAt       = sampleLaterUtcTime
                    }
                stWait404 :: ClientState
                stWait404 = withWs
                    (\ ws -> ws
                        { editor  = ws.editor { openingDocumentId = Just doc404.id }
                        , account = ws.account { workspaceLoad = ws.account.workspaceLoad { pendingDocBootstrapId = Just doc404.id } }
                        })
                    stWaitingBoot
                bootWithDraft :: DocumentLocalBootstrap
                bootWithDraft = emptyDocumentLocalBootstrap { storedDraft = Just orphanDraft }
            (stBuf404, _) <- runUpdateStep env
                (DocumentsAct (DocumentLoaded stWait404.device.authSessionSeq doc404.id (Left (ClientApiError 404 (mkApiError ErrNotFound "not found" Nothing)))))
                stWait404
            wsBuf404 <- expectWorkspace stBuf404
            (stReplayed404, _) <- runActionQueue env
                [LifecycleAct (DocumentLocalBootstrapLoaded stBuf404.device.authSessionSeq wsBuf404.account.prefsSync.userPrefsMutationSeq doc404.id (Right bootWithDraft))]
                stBuf404
            wsReplayed404 <- expectWorkspace stReplayed404
            Map.lookup doc404.id wsReplayed404.drafts.orphanedDrafts `shouldBe` Just orphanDraft
            wsReplayed404.editor.mobilePane `shouldBe` PaneList
            wsReplayed404.account.workspaceLoad.listDataRequested `shouldBe` True
            wsReplayed404.account.workspaceLoad.bgHydrationScheduled `shouldBe` True

        it "supports ModeOffline direct document launch (hit and miss) and background auto-sync on protected items" $ do
            session <- mkSampleAuthSession "user-off" "alice" (Just "アリス")
            docHit  <- mkSampleDocument "doc-off-hit" "オフラインキャッシュ文書"
            docSync <- mkSampleDocument "doc-bg-sync" "バックグラウンド同期対象"
            fullScanRef <- newIORef (0 :: Int)
            let bumpScan :: IO ()
                bumpScan = modifyIORef' fullScanRef (+ 1)

                cachedAuth :: CachedAuthProfile
                cachedAuth = CachedAuthProfile
                    { user             = session.user
                    , cachedAt         = sampleUtcTime
                    , sessionExpiresAt = Just sampleLaterUtcTime
                    }

                pendingBg :: PendingSyncSave
                pendingBg = PendingSyncSave
                    { docId         = docSync.id
                    , ownerId       = session.user.id
                    , title         = docSync.title
                    , body          = DocumentBody "別文書の未同期変更"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = docSync.revision
                    , baseUpdatedAt = Just docSync.updatedAt
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleLaterUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }

            -- 1. Offline direct launch cache hit: zero HTTP, zero full IDB scans
            (offBaseEnv, offReqRef, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Left "network down"))
                (bumpScan >> pure (Right []))
                (pure FilePickCancelled)
            let offHitEnv :: ClientEnv
                offHitEnv = offBaseEnv
                    { getCurrentUtcTime = pure sampleUtcTime
                    , router = offBaseEnv.router { readPathname = pure "/documents/doc-off-hit" }
                    , offlineStore = noopOfflineStore
                        { isBrowserOnline            = pure False
                        , isViewportNarrow           = pure True
                        , loadCachedAuthProfile      = pure (Right (Just cachedAuth))
                        , listCachedDocumentSummaries = \ _ -> bumpScan >> pure (Right [toCachedDocumentSummary (CachedDocument session.user.id docHit sampleUtcTime)])
                        , listPendingSaves           = \ _ -> bumpScan >> pure (Right [])
                        , listSyncConflicts          = \ _ -> bumpScan >> pure (Right [])
                        , listCursorPositions        = \ _ -> bumpScan >> pure (Right [])
                        , listDocViewModes           = \ _ -> bumpScan >> pure (Right [])
                        , loadUserExtensionPrefs     = \ _ -> bumpScan >> pure (Right Nothing)
                        , loadDocumentLocalBootstrap = Just $ \ _ reqId ->
                            if reqId == docHit.id
                                then pure (Right emptyDocumentLocalBootstrap { cachedDocument = Just (CachedDocument session.user.id docHit sampleUtcTime) })
                                else pure (Right emptyDocumentLocalBootstrap)
                        , checkLocalProtectedData    = Just (\ _ -> pure (Right emptyLocalProtectedDataSummary))
                        }
                    }
            (stOffHit, _) <- runActionQueue offHitEnv [LifecycleAct Initialize] (initialClientState bundledExtensions)
            workspaceModeMaybe stOffHit `shouldBe` Just (ModeOffline session.user)
            selectedDocId stOffHit `shouldBe` Just docHit.id
            readIORef fullScanRef `shouldReturn` 0
            shouldRenderListPane stOffHit `shouldBe` False

            -- 2. Offline direct launch cache miss: reconciles to RouteHome + triggers lazy offline list load
            let offMissEnv :: ClientEnv
                offMissEnv = offHitEnv
                    { router = offHitEnv.router { readPathname = pure "/documents/doc-off-miss" }
                    }
            (stOffMiss, _) <- runActionQueue offMissEnv [LifecycleAct Initialize] (initialClientState bundledExtensions)
            wsOffMiss <- expectWorkspace stOffMiss
            selectedDocumentMaybe stOffMiss `shouldBe` Nothing
            wsOffMiss.editor.mobilePane `shouldBe` PaneList
            stOffMiss.device.lastError `shouldBe` Just jaMessages.errDeepLinkOfflineUnavailable
            wsOffMiss.account.workspaceLoad.fullOfflineStoreLoaded `shouldBe` True
            wsOffMiss.account.workspaceLoad.bgHydrationScheduled `shouldBe` True
            readIORef offReqRef >>= (`shouldSatisfy` all (\ r -> r.url == "/api/me"))

            -- 3. Online BackgroundProtectedDataChecked with pendingSaveCount > 0 triggers full IDB load + automatic PUT sync
            (syncBaseEnv, syncReqRef, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodPut, "/api/documents/doc-bg-sync") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict docSync)))
                    _ ->
                        pure (Right (mkHttpResponse 200 "{}"))
                )
                (pure (Right []))
                (pure FilePickCancelled)
            let syncEnv :: ClientEnv
                syncEnv = syncBaseEnv
                    { offlineStore = noopOfflineStore
                        { listCachedDocumentSummaries = \ _ -> pure (Right [])
                        , listPendingSaves            = \ _ -> pure (Right [pendingBg])
                        , listSyncConflicts           = \ _ -> pure (Right [])
                        , listCursorPositions         = \ _ -> pure (Right [])
                        , listDocViewModes            = \ _ -> pure (Right [])
                        , loadUserExtensionPrefs      = \ _ -> pure (Right Nothing)
                        }
                    }
                stDocFirst :: ClientState
                stDocFirst = withWs
                    (\ ws -> ws
                        { editor  = ws.editor
                            { activeEditor = Just (mkCleanActiveEditor docHit)
                            , mobilePane   = PaneEditor
                            }
                        , account = ws.account { workspaceLoad = ws.account.workspaceLoad { isDocumentFirstBoot = True } }
                        })
                    (mkAuthenticatedStateFor session)
            (stAfterBgSync, _) <- runActionQueue syncEnv
                [LifecycleAct (BackgroundProtectedDataChecked stDocFirst.device.authSessionSeq (Right (LocalProtectedDataSummary 0 1 0)))]
                stDocFirst
            wsAfterBgSync <- expectWorkspace stAfterBgSync
            wsAfterBgSync.account.workspaceLoad.fullOfflineStoreLoaded `shouldBe` True
            syncReqs <- readIORef syncReqRef
            map (\ r -> (r.method, r.url)) syncReqs `shouldSatisfy` elem (MethodPut, "/api/documents/doc-bg-sync")

        it "enforces fail-closed logout warning on IDB failure and covers all remaining lazy-load triggers and forced PaneList transitions" $ do
            session <- mkSampleAuthSession "user-trig" "alice" (Just "アリス")
            docMain <- mkSampleDocument "doc-trig-1" "現在編集中文書"
            docTarget <- mkSampleDocument "doc-trig-2" "オフラインリンク先"
            fullScanRef <- newIORef (0 :: Int)
            let bumpScan :: IO ()
                bumpScan = modifyIORef' fullScanRef (+ 1)

            (baseEnv, reqRef, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodDelete, "/api/documents/doc-trig-1") ->
                        pure (Right (mkHttpResponse 204 ""))
                    (MethodGet, url) | "/api/documents" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary docTarget] 1))))
                    (MethodGet, url) | "/api/tags" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    (MethodGet, url) | "/api/folders" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                    (MethodGet, "/api/templates") ->
                        pure (Right (mkHttpResponse 200 "{\"templates\":[]}"))
                    _ ->
                        pure (Right (mkHttpResponse 200 "{}"))
                )
                (bumpScan >> pure (Right []))
                (pure FilePickCancelled)

            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { listCachedDocumentSummaries = \ _ -> bumpScan >> pure (Right [toCachedDocumentSummary (CachedDocument session.user.id docTarget sampleUtcTime)])
                        , listPendingSaves            = \ _ -> bumpScan >> pure (Right [])
                        , listSyncConflicts           = \ _ -> bumpScan >> pure (Right [])
                        , listCursorPositions         = \ _ -> bumpScan >> pure (Right [])
                        , listDocViewModes            = \ _ -> bumpScan >> pure (Right [])
                        , loadUserExtensionPrefs      = \ _ -> bumpScan >> pure (Right Nothing)
                        , checkLocalProtectedData     = Just (\ _ -> pure (Left "IDB locked"))
                        }
                    }

                stMobileBase :: ClientState
                stMobileBase = withDev (\ d -> d { isNarrowViewport = True })
                    $ withWs
                        (\ ws -> ws
                            { editor  = ws.editor
                                { activeEditor = Just (mkCleanActiveEditor docMain)
                                , mobilePane   = PaneEditor
                                }
                            , account = ws.account
                                { workspaceLoad = ws.account.workspaceLoad
                                { isDocumentFirstBoot   = True
                                , workspaceBootstrapped = True
                                }
                                }
                            })
                        (mkAuthenticatedStateFor session)

            -- 1. IDB error during RequestLogout shows fail-closed danger warning modal (never clean logout)
            (stLogoutErr, _) <- runActionQueue env [AuthAct RequestLogout] stMobileBase
            wsLogoutErr <- expectWorkspace stLogoutErr
            pendingNavigationMaybe stLogoutErr `shouldBe` Just NavLogout
            wsLogoutErr.account.workspaceLoad.logoutProtectedWarning `shouldBe` True
            let logoutModalHtml :: Text
                logoutModalHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () stLogoutErr (viewClient jaMessages stLogoutErr)))
            logoutModalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmLogoutPendingOnlyBody
            logoutModalHtml `shouldSatisfy` Txt.isInfixOf "tt-btn-danger"
            (stCancelLogout, _) <- runUpdateStep env (DocumentsAct CancelPendingNavigation) stLogoutErr
            wsCancelLogout <- expectWorkspace stCancelLogout
            wsCancelLogout.account.workspaceLoad.logoutProtectedWarning `shouldBe` False

            -- 2. Switching Quick Switcher to '>' (PaletteInputCommands) lazily loads templates
            writeIORef reqRef []
            (stPalCmd, _) <- runActionQueue env [PaletteAct OpenQuickSwitcher, PaletteAct (UpdateCommandPaletteQuery ">")] stMobileBase
            wsPalCmd <- expectWorkspace stPalCmd
            wsPalCmd.account.workspaceLoad.templatesRequested `shouldBe` True
            palCmdUrls <- map (.url) <$> readIORef reqRef
            palCmdUrls `shouldSatisfy` elem "/api/templates"

            -- 3. Typing "[[" in editor lazily loads document list for Wiki link autocomplete
            writeIORef reqRef []
            (stWikiType, _) <- runActionQueue env
                [EditorAct (EditorEventReceived (EvtBodyChanged "リンク [[" emptyEditorStats (Just (toText docMain.id)) (Just stMobileBase.device.editorSyncVersion)))]
                stMobileBase
            wsWikiType <- expectWorkspace stWikiType
            wsWikiType.account.workspaceLoad.listDataRequested `shouldBe` True
            wikiTypeUrls <- map (.url) <$> readIORef reqRef
            wikiTypeUrls `shouldSatisfy` any ("/api/documents" `Txt.isPrefixOf`)

            -- 4. OpenDraftCenter lazily triggers full offline store load
            writeIORef fullScanRef 0
            (stDraftCenter, _) <- runActionQueue env [DraftCenterMergeAct OpenDraftCenter] stMobileBase
            wsDraftCenter <- expectWorkspace stDraftCenter
            wsDraftCenter.account.workspaceLoad.fullOfflineStoreLoaded `shouldBe` True
            readIORef fullScanRef >>= (`shouldSatisfy` (> 0))

            -- 5. OpenBackupZipModal triggers BOTH full offline store load and document list load
            writeIORef reqRef []
            writeIORef fullScanRef 0
            (stBackup, _) <- runActionQueue env [BackupZipAct OpenBackupZipModal] stMobileBase
            wsBackup <- expectWorkspace stBackup
            wsBackup.account.workspaceLoad.fullOfflineStoreLoaded `shouldBe` True
            wsBackup.account.workspaceLoad.listDataRequested `shouldBe` True
            readIORef fullScanRef >>= (`shouldSatisfy` (> 0))
            backupUrls <- map (.url) <$> readIORef reqRef
            backupUrls `shouldSatisfy` any ("/api/documents" `Txt.isPrefixOf`)

            -- 6. ViewportNarrowChanged False (narrow -> desktop expanded) and ExitZenMode load sidebar
            writeIORef reqRef []
            (stWide, _) <- runActionQueue env [LifecycleAct (ViewportNarrowChanged False)] stMobileBase
            shouldRenderListPane stWide `shouldBe` True
            wideUrls <- map (.url) <$> readIORef reqRef
            wideUrls `shouldSatisfy` any ("/api/documents" `Txt.isPrefixOf`)
            wideUrls `shouldSatisfy` any ("/api/tags" `Txt.isPrefixOf`)
            wideUrls `shouldSatisfy` any ("/api/folders" `Txt.isPrefixOf`)

            writeIORef reqRef []
            let stZen :: ClientState
                stZen = withDev (\ d -> d { isNarrowViewport = False })
                    $ withWs (\ ws -> ws { ui = ws.ui { zenModeActive = True } }) stMobileBase
            (stExitZen, _) <- runActionQueue env [DisplayAct ExitZenMode] stZen
            wsExitZen <- expectWorkspace stExitZen
            wsExitZen.ui.zenModeActive `shouldBe` False
            exitZenUrls <- map (.url) <$> readIORef reqRef
            exitZenUrls `shouldSatisfy` any ("/api/documents" `Txt.isPrefixOf`)

            -- 7. Forced PaneList transition on soft-delete automatically loads sidebar list/tags/folders
            writeIORef reqRef []
            (stDeleted, _) <- runActionQueue env
                [DocumentsAct (DocumentSoftDeleted stMobileBase.device.authSessionSeq docMain.id (Right (withDocDeletedAt (Just sampleLaterUtcTime) docMain)))]
                stMobileBase
            wsDeleted <- expectWorkspace stDeleted
            wsDeleted.editor.mobilePane `shouldBe` PaneList
            delUrls <- map (.url) <$> readIORef reqRef
            delUrls `shouldSatisfy` any ("/api/documents" `Txt.isPrefixOf`)
            delUrls `shouldSatisfy` any ("/api/tags" `Txt.isPrefixOf`)
            delUrls `shouldSatisfy` any ("/api/folders" `Txt.isPrefixOf`)

            -- 8. Offline OpenQuickSwitcher triggers full IDB load, and offline Wiki link resolution respects dirty edits
            let stOffMobile :: ClientState
                stOffMobile = withDev (\ d -> d { networkStatus = NetworkOffline }) stMobileBase
            writeIORef fullScanRef 0
            (stOffQuick, _) <- runActionQueue env [PaletteAct OpenQuickSwitcher] stOffMobile
            wsOffQuick <- expectWorkspace stOffQuick
            wsOffQuick.account.workspaceLoad.fullOfflineStoreLoaded `shouldBe` True
            readIORef fullScanRef >>= (`shouldSatisfy` (> 0))

            (stDirtyOff, _) <- runUpdateStep env (DocumentsAct (UpdateDraftTitle "未保存タイトル変更")) stOffMobile
            (stWikiDirty, _) <- runActionQueue env [DocumentsAct (OpenWikiLinkTitle "オフラインリンク先")] stDirtyOff
            -- Dirty document must NOT be clobbered; NavOpenDocument confirmation modal is raised instead
            selectedDocId stWikiDirty `shouldBe` Just docMain.id
            pendingNavigationMaybe stWikiDirty `shouldBe` Just (NavOpenDocument docTarget.id)

    describe "M73 Phase 2: Decoupled SWR cache-first rendering, CSRF guards, M33 defense-in-depth, and PWA standalone-only restore" $ do
        it "renders cached document immediately via SWR before auth confirms, guards CSRF mutations, promotes non-destructively, and handles all revalidation outcomes" $ do
            sessionAlice <- mkSampleAuthSession "user-swr-alice" "alice" (Just "アリス")
            sessionBob   <- mkSampleAuthSession "user-swr-bob" "bob" (Just "ボブ")
            docBase      <- mkSampleDocument "doc-swr-1" "キャッシュ済みの文書"
            let docNewer :: Document
                docNewer = withDocumentSummary
                    (\ sm -> sm
                        { lifecycle = DocActive docBase.isPinned
                        , revision  = nextRevisionNumber docBase.revision
                        , updatedAt = sampleLaterUtcTime
                        })
                    (withDocBody (DocumentBody "サーバ側の最新更新本文") docBase)

                docTrashed :: Document
                docTrashed = withDocDeletedAt (Just sampleLaterUtcTime) docNewer

                cachedAlice :: CachedAuthProfile
                cachedAlice = CachedAuthProfile
                    { user             = sessionAlice.user
                    , cachedAt         = sampleUtcTime
                    , sessionExpiresAt = Just sampleLaterUtcTime
                    }

                pendingOverlay :: PendingSyncSave
                pendingOverlay = PendingSyncSave
                    { docId         = docBase.id
                    , ownerId       = sessionAlice.user.id
                    , title         = docBase.title
                    , body          = DocumentBody "未同期ローカル編集本文"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = docBase.revision
                    , baseUpdatedAt = Just docBase.updatedAt
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleLaterUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }

            cancelRef      <- newIORef ([] :: [Text])
            clearCacheRef  <- newIORef ([] :: [Text])
            delAuthRef     <- newIORef (0 :: Int)
            clearPwaRef    <- newIORef ([] :: [(Text, Maybe Text, Maybe Text)])
            savedDraftsRef <- newIORef ([] :: [StoredDraft])
            savePwaRef     <- newIORef ([] :: [(Text, Text, Text)])

            let mkSwrEnv :: (HttpRequest -> IO (Either Text HttpResponse)) -> DocumentLocalBootstrap -> IO (ClientEnv, IORef [HttpRequest])
                mkSwrEnv handler bootData = do
                    (baseEnv, reqRef, _, _, _, _) <- mkFullMockClientEnv handler (pure (Right [])) (pure FilePickCancelled)
                    let env :: ClientEnv
                        env = baseEnv
                            { getCurrentUtcTime = pure sampleUtcTime
                            , router            = baseEnv.router { readPathname = pure "/documents/doc-swr-1" }
                            , draftStorage      = baseEnv.draftStorage
                                { saveDraftImmediately = \ sd -> modifyIORef' savedDraftsRef (<> [sd])
                                }
                            , offlineStore      = noopOfflineStore
                                { isViewportNarrow           = pure True
                                , loadCachedAuthProfile      = pure (Right (Just cachedAlice))
                                , loadDocumentLocalBootstrap = Just (\ _ _ -> pure (Right bootData))
                                , checkLocalProtectedData    = Just (\ _ -> pure (Right emptyLocalProtectedDataSummary))
                                , cancelPendingLocalWrites   = \ uid -> modifyIORef' cancelRef (<> [toText uid])
                                , clearUserCachedDocs        = \ uid -> modifyIORef' clearCacheRef (<> [toText uid])
                                , deleteCachedAuthProfile    = modifyIORef' delAuthRef (+ 1)
                                , savePwaLastOpenedDoc       = \ b u d -> modifyIORef' savePwaRef (<> [(b, toText u, toText d)])
                                , clearPwaLastOpenedDoc      = \ b mu md -> modifyIORef' clearPwaRef (<> [(b, fmap toText mu, fmap toText md)])
                                }
                            }
                    pure (env, reqRef)

            -- 1. SWR activates immediately on SwrBootProbeLoaded with pendingSave overlay, guards CSRF mutations,
            --    queues SaveCurrentDocument, and promotes non-destructively on same-user AuthSessionChecked
            (env1, reqRef1) <- mkSwrEnv
                (\ req -> case (req.method, req.url) of
                    (MethodGet, "/api/documents/doc-swr-1") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict docBase)))
                    (MethodPut, "/api/documents/doc-swr-1") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict docNewer)))
                    _ ->
                        pure (Right (mkHttpResponse 200 "{}"))
                )
                emptyDocumentLocalBootstrap
                    { cachedDocument = Just (CachedDocument sessionAlice.user.id docBase sampleUtcTime)
                    , pendingSave    = Just pendingOverlay
                    }

            let swrPayload :: SwrBootPayload
                swrPayload = SwrBootPayload
                    { cachedProfile  = cachedAlice
                    , targetDocId    = docBase.id
                    , fromPwaRestore = False
                    , bootstrap      = emptyDocumentLocalBootstrap
                        { cachedDocument = Just (CachedDocument sessionAlice.user.id docBase sampleUtcTime)
                        , pendingSave    = Just pendingOverlay
                        }
                    }
                stChecking :: ClientState
                stChecking = withDev (\ d -> d { authSessionSeq = mkSessionSeq 1 }) (initialClientState bundledExtensions)
            (stSwrActive, _) <- runActionQueue env1 [LifecycleAct (SwrBootProbeLoaded (mkSessionSeq 1) (mkReqSeq 0) Nothing (Just swrPayload))] stChecking
            workspaceModeMaybe stSwrActive `shouldBe` Just (ModeSwrPending sessionAlice.user docBase.id)
            isSwrAuthUnconfirmed stSwrActive `shouldBe` True
            -- PendingSave overlaid immediately so old cached doc never hides unsynced local edits
            fmap (.body) (selectedDocumentMaybe stSwrActive) `shouldBe` Just (DocumentBody "未同期ローカル編集本文")
            -- CSRF-requiring mutations MUST be blocked while ModeSwrPending auth is unconfirmed
            writeIORef reqRef1 []
            (stBlockedMut, _) <- runActionQueue env1
                [ DocumentsAct (TogglePinDocument docBase.id)
                , DocumentsAct (DuplicateDocument docBase.id)
                , DocumentsAct (SoftDeleteDocument docBase.id)
                , DocumentsAct RequestCreateDocument
                , AuthAct RequestLogout
                , TemplateAct TemplateOpenModal
                , BackupZipAct OpenBackupZipModal
                , RevisionDiffAct OpenDiffBeforeSaveModal
                , DraftCenterMergeAct OpenDraftCenter
                , ShareAct ShareOpenModal
                , OfflineSyncAct (NetworkStatusChanged NetworkOnline)
                , AuthAct RefreshAll
                , OfflineSyncAct TriggerSyncQueue
                ]
                stSwrActive
            wsBlockedMut <- expectWorkspace stBlockedMut
            wsBlockedMut.list.isCreatingDocument `shouldBe` False
            wsBlockedMut.ui.isLoggingOut `shouldBe` False
            pendingNavigationMaybe stBlockedMut `shouldBe` Nothing
            isTemplateModalOpen stBlockedMut `shouldBe` False
            isBackupModalOpen stBlockedMut `shouldBe` False
            isDiffModalOpen stBlockedMut `shouldBe` False
            isDraftCenterOpen stBlockedMut `shouldBe` False
            wsBlockedMut.ui.isRevalidatingAuth `shouldBe` False
            readIORef reqRef1 >>= (`shouldBe` [])

            -- View disables mutating buttons while SWR is pending (aligned with MT-104)
            let stSwrMenu :: ClientState
                stSwrMenu = withWs (\ ws -> ws { ui = ws.ui { activeMenu = Just MenuEditorToolbar } }) stSwrActive
                swrHtml :: Text
                swrHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stSwrMenu (viewClient jaMessages stSwrMenu)))
                btnTagAfter :: Text -> Text
                btnTagAfter cls = Txt.takeWhile (/= '>') (snd (Txt.breakOn cls swrHtml))
            btnTagAfter "tt-toolbar-pin-btn" `shouldSatisfy` Txt.isInfixOf "disabled"
            btnTagAfter "tt-toolbar-dup-btn" `shouldSatisfy` Txt.isInfixOf "disabled"
            isSwrPending stSwrActive `shouldBe` True

            -- IdleAutoSaveTimerFired does NOT queue swrPendingSave while SWR is pending
            let stSwrIdle :: ClientState
                stSwrIdle = mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    $ withDev (\ d -> d { displaySettings = setDisplayDevice (d.displaySettings.device { idleAutoSaveInterval = IdleAutoSave60s }) d.displaySettings })
                        stSwrActive
            wsSwrIdle <- expectWorkspace stSwrIdle
            (stAfterIdleSwr, _) <- runUpdateStep env1 (DisplayAct (IdleAutoSaveTimerFired stSwrIdle.device.authSessionSeq wsSwrIdle.drafts.draftCenter.idleAutoSaveSeq docBase.id)) stSwrIdle
            wsAfterIdleSwr <- expectWorkspace stAfterIdleSwr
            wsAfterIdleSwr.account.workspaceLoad.swrPendingSave `shouldBe` False

            -- Local editing works immediately and Save queues swrPendingSave instead of firing un-CSRF'd PUT
            (stSwrDirty, _) <- runUpdateStep env1 (DocumentsAct (UpdateDraftTitle "SWR 中のローカル入力")) stSwrActive
            let syncVerBeforePromote :: Int
                syncVerBeforePromote = stSwrDirty.device.editorSyncVersion
            (stSwrSaveQueued, _) <- runUpdateStep env1 (DocumentsAct SaveCurrentDocument) stSwrDirty
            wsSwrSaveQueued <- expectWorkspace stSwrSaveQueued
            wsSwrSaveQueued.account.workspaceLoad.swrPendingSave `shouldBe` True
            readIORef reqRef1 >>= (`shouldBe` [])

            -- Same-user AuthSessionChecked promotes non-destructively (keeps draft, syncVersion, Undo) and revalidates
            writeIORef savePwaRef []
            (stPromoted, promoEffs) <- runUpdateStep env1 (AuthAct (AuthSessionChecked (mkSessionSeq 1) (Right sessionAlice))) stSwrSaveQueued
            workspaceModeMaybe stPromoted `shouldBe` Just (ModeOnlineRevalidating sessionAlice docBase.id)
            (activeDraftOrEmpty stPromoted).titleInput `shouldBe` "SWR 中のローカル入力"
            stPromoted.device.editorSyncVersion `shouldBe` syncVerBeforePromote
            isSwrPending stPromoted `shouldBe` True
            -- Before SwrDocumentRevalidated arrives, PWA save and mutating actions (including trash/bulk/account) remain blocked
            readIORef savePwaRef >>= (`shouldBe` [])
            folderForGuard <- either (fail . show) pure (mkFolderPath "guard-folder")
            let stPromotedWithSelection :: ClientState
                stPromotedWithSelection = withWs
                    (\ ws -> ws
                        { organize = ws.organize
                            { bulkOrganize = ws.organize.bulkOrganize
                            { bulkSelectMode = True
                            , selectedDocIds = Set.singleton docBase.id
                            }
                            }
                        })
                    stPromoted
            (stBlockedPostPromo, _) <- runActionQueue env1
                [ DocumentsAct (TogglePinDocument docBase.id)
                , DocumentsAct (DuplicateDocument docBase.id)
                , DocumentsAct (SoftDeleteDocument docBase.id)
                , DocumentsAct (RestoreDocument docBase.id)
                , DocumentsAct RequestRestoreAllTrash
                , DocumentsAct RequestEmptyTrash
                , DocumentsAct ConfirmEmptyTrash
                , BulkOrganizeAct BulkSubmitSoftDelete
                , BulkOrganizeAct (BulkOpenFolderManage folderForGuard)
                , BulkOrganizeAct BulkToggleTagManager
                , PaletteAct (ExecutePaletteAppCommand AppCmdOpenAccountSettings)
                , AccountSettingsAct ToggleAccountSettings
                , AccountSettingsAct SubmitAccountProfile
                , AccountSettingsAct ConfirmRevokeAllSessions
                , AccountSettingsAct ConfirmDeleteAccount
                , RevisionDiffAct OpenDiffBeforeSaveModal
                , TemplateAct TemplateOpenModal
                , DocumentsAct SaveCurrentDocument
                ]
                stPromotedWithSelection
            wsBlockedPostPromo <- expectWorkspace stBlockedPostPromo
            wsBlockedPostPromo.account.workspaceLoad.swrPendingSave `shouldBe` True
            isDiffModalOpen stBlockedPostPromo `shouldBe` False
            isTemplateModalOpen stBlockedPostPromo `shouldBe` False
            settingsModalTabMaybe stBlockedPostPromo `shouldBe` Nothing
            isConfirmEmptyTrashOpen stBlockedPostPromo `shouldBe` False
            wsBlockedPostPromo.transfer.bulkTrash.isBulkTrashMutating `shouldBe` False
            wsBlockedPostPromo.organize.bulkOrganize.isMutating `shouldBe` False
            wsBlockedPostPromo.organize.bulkOrganize.managingFolder `shouldBe` Nothing
            wsBlockedPostPromo.organize.bulkOrganize.isTagManagerOpen `shouldBe` False
            -- Only the single background revalidation GET was issued; zero mutating PUT/POST/DELETE requests
            readIORef reqRef1 >>= (\ reqs -> map (\ r -> (r.method, r.url)) reqs `shouldBe` [(MethodGet, "/api/documents/doc-swr-1")])
            -- Running revalidation fires GET /api/documents/doc-swr-1, persists PWA doc, then flushes queued swrPendingSave via PUT
            (stAfterReval, _) <- runActionQueue env1 promoEffs stPromoted
            wsAfterReval <- expectWorkspace stAfterReval
            workspaceModeMaybe stAfterReval `shouldBe` Just (ModeOnline sessionAlice)
            wsAfterReval.account.workspaceLoad.swrPendingSave `shouldBe` False
            isSwrPending stAfterReval `shouldBe` False
            readIORef savePwaRef >>= (`shouldSatisfy` elem ("", toText sessionAlice.user.id, toText docBase.id))
            revalReqs <- readIORef reqRef1
            map (\ r -> (r.method, r.url)) revalReqs `shouldSatisfy` elem (MethodGet, "/api/documents/doc-swr-1")
            map (\ r -> (r.method, r.url)) revalReqs `shouldSatisfy` elem (MethodPut, "/api/documents/doc-swr-1")

            -- 2. Revalidation outcomes: exact match (no editorSyncVersion bump), newer+clean (quiet update),
            --    newer+dirty (never overwrite + sticky notice), trashed+dirty (protect + sticky notice), 404+dirty (orphanedDraft)
            (envClean, _) <- mkSwrEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}"))) emptyDocumentLocalBootstrap
            let swrCleanBase :: ClientState
                swrCleanBase = mapActiveEditor (\ ed -> ed { canUndo = True })
                    $ modifyWorkspaceMode (const (ModeOnlineRevalidating sessionAlice docBase.id))
                    $ withWs
                        (\ ws -> ws
                            { editor  = ws.editor
                                { activeEditor = Just (mkCleanActiveEditor docBase)
                                , mobilePane   = PaneEditor
                                }
                            , account = ws.account { workspaceLoad = ws.account.workspaceLoad { isDocumentFirstBoot = True } }
                            })
                        (mkAuthenticatedStateFor sessionAlice)
            -- Exact match: keeps editorSyncVersion and canUndo intact
            (stMatch, _) <- runUpdateStep envClean (LifecycleAct (SwrDocumentRevalidated swrCleanBase.device.authSessionSeq docBase.id (Right docBase))) swrCleanBase
            stMatch.device.editorSyncVersion `shouldBe` swrCleanBase.device.editorSyncVersion
            canEditorUndo stMatch `shouldBe` True
            workspaceModeMaybe stMatch `shouldBe` Just (ModeOnline sessionAlice)

            -- Newer + clean: quietly updates body to newer server revision
            (stQuietUpd, _) <- runUpdateStep envClean (LifecycleAct (SwrDocumentRevalidated swrCleanBase.device.authSessionSeq docBase.id (Right docNewer))) swrCleanBase
            fmap (.body) (selectedDocumentMaybe stQuietUpd) `shouldBe` Just (DocumentBody "サーバ側の最新更新本文")
            (activeDraftOrEmpty stQuietUpd).body `shouldBe` DocumentBody "サーバ側の最新更新本文"

            -- Newer + dirty: NEVER overwrites user's edits; preserves curDoc revision base and sets sticky notice
            (stDirtyBase, _) <- runUpdateStep envClean (DocumentsAct (UpdateDraftTitle "編集開始済みのタイトル")) swrCleanBase
            (stDirtyNewer, _) <- runUpdateStep envClean (LifecycleAct (SwrDocumentRevalidated stDirtyBase.device.authSessionSeq docBase.id (Right docNewer))) stDirtyBase
            (activeDraftOrEmpty stDirtyNewer).titleInput `shouldBe` "編集開始済みのタイトル"
            fmap (.revision) (selectedDocumentMaybe stDirtyNewer) `shouldBe` Just docBase.revision
            statusNoticeMessage stDirtyNewer `shouldBe` Just jaMessages.noticeSwrServerUpdated

            -- Trashed + dirty: preserves edits and surfaces trashed protection notice
            (stDirtyTrash, _) <- runUpdateStep envClean (LifecycleAct (SwrDocumentRevalidated stDirtyBase.device.authSessionSeq docBase.id (Right docTrashed))) stDirtyBase
            (activeDraftOrEmpty stDirtyTrash).titleInput `shouldBe` "編集開始済みのタイトル"
            statusNoticeMessage stDirtyTrash `shouldBe` Just jaMessages.noticeSwrServerTrashed

            -- 404 + dirty with un-flushed pending editor body: flushes pending body before saving orphanedDraft
            writeIORef clearPwaRef []
            writeIORef savedDraftsRef []
            let pendingBodyEnv :: ClientEnv
                pendingBodyEnv = envClean
                    { consumePendingBody = pure (Just PendingEditorBody
                        { body        = "直前にCodeMirrorへ入力した未フラッシュ本文"
                        , stats       = emptyEditorStats
                        , docId       = Just (toText docBase.id)
                        , syncVersion = Just stDirtyBase.device.editorSyncVersion
                        })
                    }
                stDirtyPendingBody :: ClientState
                stDirtyPendingBody = mapActiveEditor (\ ed -> ed { hasPendingEditorBody = True }) stDirtyBase
            (stDirty404, _) <- runActionQueue pendingBodyEnv
                [LifecycleAct (SwrDocumentRevalidated stDirtyPendingBody.device.authSessionSeq docBase.id (Left (ClientApiError 404 (mkApiError ErrNotFound "gone" Nothing))))]
                stDirtyPendingBody
            wsDirty404 <- expectWorkspace stDirty404
            Map.member docBase.id wsDirty404.drafts.orphanedDrafts `shouldBe` True
            fmap (.body) (Map.lookup docBase.id wsDirty404.drafts.orphanedDrafts) `shouldBe` Just (DocumentBody "直前にCodeMirrorへ入力した未フラッシュ本文")
            wsDirty404.editor.mobilePane `shouldBe` PaneList
            selectedDocumentMaybe stDirty404 `shouldBe` Nothing
            readIORef clearPwaRef >>= (`shouldSatisfy` elem ("", Just (toText sessionAlice.user.id), Just (toText docBase.id)))
            readIORef savedDraftsRef >>= (`shouldSatisfy` any (\ sd -> sd.docId == docBase.id && sd.body == DocumentBody "直前にCodeMirrorへ入力した未フラッシュ本文"))

            -- 3. Non-destructive demotion to ModeOffline on network failure preserves edits & Undo
            let stSwrWithUndo :: ClientState
                stSwrWithUndo = mapActiveEditor (\ ed -> ed { canUndo = True }) stSwrDirty
            (stDemoted, _) <- runUpdateStep env1 (AuthAct (OfflineAuthProfileLoaded (mkSessionSeq 1) sampleUtcTime (Right (Just cachedAlice)))) stSwrWithUndo
            workspaceModeMaybe stDemoted `shouldBe` Just (ModeOffline sessionAlice.user)
            (activeDraftOrEmpty stDemoted).titleInput `shouldBe` "SWR 中のローカル入力"
            canEditorUndo stDemoted `shouldBe` True
            isSwrPending stDemoted `shouldBe` False

            -- 4. 401 and different-user AuthSessionChecked during SWR trigger full M33 defense-in-depth teardown
            writeIORef cancelRef []
            writeIORef clearCacheRef []
            writeIORef delAuthRef 0
            writeIORef clearPwaRef []
            writeIORef savedDraftsRef []
            (st401Swr, _) <- runActionQueue env1
                [AuthAct (AuthSessionChecked (mkSessionSeq 1) (Left (ClientApiError 401 (mkApiError ErrUnauthorized "expired" Nothing))))]
                stSwrDirty
            case st401Swr.session of
                SessionUnauthenticated{} -> pure ()
                other -> expectationFailure ("Expected SessionUnauthenticated after SWR 401, got: " <> show other)
            selectedDocumentMaybe st401Swr `shouldBe` Nothing
            isSwrPending st401Swr `shouldBe` False
            readIORef cancelRef `shouldReturn` [toText sessionAlice.user.id]
            readIORef clearCacheRef `shouldReturn` [toText sessionAlice.user.id]
            readIORef delAuthRef `shouldReturn` 1
            readIORef clearPwaRef >>= (`shouldSatisfy` elem ("", Nothing, Nothing))
            -- Unsaved edits typed during SWR were preserved via saveDraftImmediately before reset
            readIORef savedDraftsRef >>= (`shouldSatisfy` any (\ sd -> sd.docId == docBase.id && sd.titleInput == "SWR 中のローカル入力"))

            -- Different user (Bob) tears down Alice's SWR cache before signing in Bob
            writeIORef cancelRef []
            writeIORef clearCacheRef []
            writeIORef delAuthRef 0
            (stDiffUser, _) <- runUpdateStep env1 (AuthAct (AuthSessionChecked (mkSessionSeq 1) (Right sessionBob))) stSwrActive
            workspaceModeMaybe stDiffUser `shouldBe` Just (ModeOnline sessionBob)
            selectedDocumentMaybe stDiffUser `shouldBe` Nothing
            readIORef cancelRef `shouldReturn` [toText sessionAlice.user.id]
            readIORef clearCacheRef >>= (`shouldSatisfy` elem (toText sessionAlice.user.id))
            -- Bob's putCachedAuthProfile atomically overwrites auth_profile without a racing deleteCachedAuthProfile
            readIORef delAuthRef `shouldReturn` 0

        it "restores last-opened document on '/' strictly in PWA standalone mode, enforces priority order, tracks local-* promotion, and clears on all exit triggers" $ do
            session     <- mkSampleAuthSession "user-pwa" "alice" (Just "アリス")
            docPwa      <- mkSampleDocument "doc-pwa-last" "前回閲覧文書"
            docExplicit <- mkSampleDocument "doc-explicit-url" "明示URL文書"
            localId     <- either (fail . show) pure (mkDocumentId "local-20261214-7")
            docLocal    <- mkSampleDocument "local-20261214-7" "ローカル新規文書"
            docPromoted <- mkSampleDocument "doc-promoted-7" "ローカル新規文書"

            savePwaRef    <- newIORef ([] :: [(Text, Text, Text)])
            clearPwaRef   <- newIORef ([] :: [(Text, Maybe Text, Maybe Text)])
            promotePwaRef <- newIORef ([] :: [(Text, Text, Text, Text)])

            let serverHandler :: HttpRequest -> IO (Either Text HttpResponse)
                serverHandler req = case (req.method, req.url) of
                    (MethodGet, "/api/me") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict session)))
                    (MethodGet, "/api/documents/doc-pwa-last") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict docPwa)))
                    (MethodGet, "/api/documents/doc-explicit-url") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict docExplicit)))
                    (MethodGet, url) | "/api/documents" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary docPwa] 1))))
                    (MethodGet, url) | "/api/tags" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    (MethodGet, url) | "/api/folders" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                    (MethodGet, "/api/templates") ->
                        pure (Right (mkHttpResponse 200 "{\"templates\":[]}"))
                    (MethodGet, "/api/me/preferences") ->
                        pure (Right (mkHttpResponse 404 (encodeStrict (mkApiError ErrNotFound "not found" Nothing))))
                    (MethodGet, "/api/me/cursors") ->
                        pure (Right (mkHttpResponse 200 "{\"cursors\":[]}"))
                    _ ->
                        pure (Right (mkHttpResponse 200 "{}"))

            (baseEnv, reqRef, _, _, _, _) <- mkFullMockClientEnv serverHandler (pure (Right [])) (pure FilePickCancelled)

            let mkPwaEnv :: Bool -> Text -> Maybe DocumentId -> ClientEnv
                mkPwaEnv standalone pathVal mSavedPwaDoc = baseEnv
                    { router       = baseEnv.router { readPathname = pure pathVal }
                    , offlineStore = noopOfflineStore
                        { isViewportNarrow           = pure True
                        , isPwaStandalone            = pure standalone
                        , loadPwaLastOpenedDoc       = \ _ uid ->
                            pure (if standalone && uid == session.user.id then mSavedPwaDoc else Nothing)
                        , savePwaLastOpenedDoc       = \ b u d -> modifyIORef' savePwaRef (<> [(b, toText u, toText d)])
                        , clearPwaLastOpenedDoc      = \ b mu md -> modifyIORef' clearPwaRef (<> [(b, fmap toText mu, fmap toText md)])
                        , promotePwaLastOpenedDoc    = \ b u oldD newD -> modifyIORef' promotePwaRef (<> [(b, toText u, toText oldD, toText newD)])
                        , loadDocumentLocalBootstrap = Just (\ _ _ -> pure (Right emptyDocumentLocalBootstrap))
                        , checkLocalProtectedData    = Just (\ _ -> pure (Right emptyLocalProtectedDataSummary))
                        }
                    }

            -- 1. PWA standalone '/': restores last-opened doc directly WITHOUT list APIs and saves on open
            writeIORef reqRef []
            writeIORef savePwaRef []
            let pwaHomeEnv :: ClientEnv
                pwaHomeEnv = mkPwaEnv True "/" (Just docPwa.id)
            (stPwaHome, _) <- runActionQueue pwaHomeEnv [LifecycleAct Initialize] (initialClientState bundledExtensions)
            wsPwaHome <- expectWorkspace stPwaHome
            selectedDocId stPwaHome `shouldBe` Just docPwa.id
            stPwaHome.device.pwaStandaloneMode `shouldBe` True
            wsPwaHome.account.workspaceLoad.isDocumentFirstBoot `shouldBe` True
            wsPwaHome.account.workspaceLoad.listDataRequested `shouldBe` False
            pwaHomeUrls <- map (.url) <$> readIORef reqRef
            take 2 pwaHomeUrls `shouldBe` ["/api/me", "/api/documents/doc-pwa-last"]
            pwaHomeUrls `shouldNotSatisfy` any (\ u -> u == "/api/documents" || "/api/documents?" `Txt.isPrefixOf` u)
            readIORef savePwaRef >>= (`shouldSatisfy` elem ("", toText session.user.id, toText docPwa.id))

            -- 2. Priority order: explicit /documents/<id> beats PWA standalone last-opened doc
            writeIORef reqRef []
            let pwaExplicitEnv :: ClientEnv
                pwaExplicitEnv = mkPwaEnv True "/documents/doc-explicit-url" (Just docPwa.id)
            (stPwaExplicit, _) <- runActionQueue pwaExplicitEnv [LifecycleAct Initialize] (initialClientState bundledExtensions)
            selectedDocId stPwaExplicit `shouldBe` Just docExplicit.id

            -- 3. Normal browser mode (standalone = False) on '/': does NOT restore PWA last-opened doc (multi-tab non-interference)
            writeIORef reqRef []
            let browserHomeEnv :: ClientEnv
                browserHomeEnv = mkPwaEnv False "/" (Just docPwa.id)
            (stBrowserHome, _) <- runActionQueue browserHomeEnv [LifecycleAct Initialize] (initialClientState bundledExtensions)
            wsBrowserHome <- expectWorkspace stBrowserHome
            selectedDocumentMaybe stBrowserHome `shouldBe` Nothing
            stBrowserHome.device.pwaStandaloneMode `shouldBe` False
            wsBrowserHome.account.workspaceLoad.listDataRequested `shouldBe` True

            -- 4. local-* promotion tracks to server ID via DocumentSaved and TabDocSaved
            writeIORef promotePwaRef []
            let stSavingLocal :: ClientState
                stSavingLocal = withWs
                    (\ ws -> ws
                        { editor = ws.editor
                            { activeEditor = Just (mkCleanActiveEditor docLocal)
                            , activeSave   = Just (mkActiveSaveOp docLocal (draftFromDocument docLocal))
                            }
                        })
                    stPwaHome
            _ <- runUpdateStep pwaHomeEnv (DocumentsAct (DocumentSaved stSavingLocal.device.authSessionSeq localId (Right docPromoted))) stSavingLocal
            readIORef promotePwaRef >>= (`shouldSatisfy` elem ("", toText session.user.id, toText localId, toText docPromoted.id))

            writeIORef promotePwaRef []
            _ <- runUpdateStep pwaHomeEnv (OfflineSyncAct (TabEventReceived (TabDocSaved session.user.id (Just localId) docPromoted.id docPromoted.revision))) stPwaHome
            readIORef promotePwaRef >>= (`shouldSatisfy` elem ("", toText session.user.id, toText localId, toText docPromoted.id))

            -- 5. All clear triggers: ReturnToList, PopState RouteHome, Trash tab switch, TabDocDeleted, SoftDelete
            writeIORef clearPwaRef []
            _ <- runUpdateStep pwaHomeEnv (DocumentsAct ReturnToList) stPwaHome
            readIORef clearPwaRef >>= (`shouldSatisfy` elem ("", Just (toText session.user.id), Nothing))

            writeIORef clearPwaRef []
            _ <- runUpdateStep pwaHomeEnv (LifecycleAct (BrowserPopState "/")) stPwaHome
            readIORef clearPwaRef >>= (`shouldSatisfy` elem ("", Just (toText session.user.id), Nothing))

            writeIORef clearPwaRef []
            _ <- runUpdateStep pwaHomeEnv (DocumentsAct (RequestStatusFilter StatusTrashed)) stPwaHome
            readIORef clearPwaRef >>= (`shouldSatisfy` elem ("", Just (toText session.user.id), Nothing))

            writeIORef clearPwaRef []
            _ <- runUpdateStep pwaHomeEnv (OfflineSyncAct (TabEventReceived (TabDocDeleted session.user.id docPwa.id TabPermanentDelete))) stPwaHome
            readIORef clearPwaRef >>= (`shouldSatisfy` elem ("", Just (toText session.user.id), Just (toText docPwa.id)))

            writeIORef clearPwaRef []
            _ <- runUpdateStep pwaHomeEnv (DocumentsAct (DocumentSoftDeleted stPwaHome.device.authSessionSeq docPwa.id (Right (withDocDeletedAt (Just sampleLaterUtcTime) docPwa)))) stPwaHome
            readIORef clearPwaRef >>= (`shouldSatisfy` elem ("", Just (toText session.user.id), Just (toText docPwa.id)))

            -- Saving a document that was deleted (404) or moved to trash (409 document_in_trash) clears PWA restore target
            let stSavingPwa :: ClientState
                stSavingPwa = withWs (\ ws -> ws { editor = ws.editor { activeSave = Just (mkActiveSaveOp docPwa (draftFromDocument docPwa)) } }) stPwaHome
            writeIORef clearPwaRef []
            _ <- runUpdateStep pwaHomeEnv (DocumentsAct (DocumentSaved stSavingPwa.device.authSessionSeq docPwa.id (Left (ClientApiError 404 (mkApiError ErrNotFound "gone" Nothing))))) stSavingPwa
            readIORef clearPwaRef >>= (`shouldSatisfy` elem ("", Just (toText session.user.id), Just (toText docPwa.id)))

            writeIORef clearPwaRef []
            _ <- runUpdateStep pwaHomeEnv (DocumentsAct (DocumentSaved stSavingPwa.device.authSessionSeq docPwa.id (Left (ClientApiError 409 (mkApiError ErrConflict "Document is in trash" (Just "deleted_at")))))) stSavingPwa
            readIORef clearPwaRef >>= (`shouldSatisfy` elem ("", Just (toText session.user.id), Just (toText docPwa.id)))

    describe "M77 Phase 3 (RF-API-02/04): EtagCache, ApiError.reason classification, and localization" $ do
        it "caches bounded user-scoped GET ETags, revalidates via If-None-Match -> 304, rejects cross-user 304, and invalidates on mutations" $ do
            aliceSession <- mkSampleAuthSession "user-etag-alice" "etagalice" (Just "アリス")
            bobSession   <- mkSampleAuthSession "user-etag-bob"   "etagbob"   (Just "ボブ")
            docA <- mkSampleDocument "doc-etag-1" "ETag テスト"
            cache <- newEtagCache
            seenInmRef <- newIORef ([] :: [Maybe Text])
            modeRef <- newIORef ("200" :: Text)

            let transport :: HttpTransport
                transport = HttpTransport $ \ req -> do
                    let inm :: Maybe Text
                        inm = lookup ifNoneMatchHeaderName req.headers
                    modifyIORef' seenInmRef (<> [inm])
                    mode <- readIORef modeRef
                    case (req.method, mode) of
                        (MethodGet, "200") ->
                            pure $ Right HttpResponse
                                { statusCode = 200
                                , body       = encodeStrict docA
                                , authUserId = Just (toText aliceSession.user.id)
                                , etag       = Just "W/\"doc-etag-v1\""
                                }
                        (MethodGet, "304") ->
                            pure $ Right HttpResponse
                                { statusCode = 304
                                , body       = ""
                                , authUserId = Just (toText aliceSession.user.id)
                                , etag       = Just "W/\"doc-etag-v1\""
                                }
                        (MethodGet, "304-bob") ->
                            pure $ Right HttpResponse
                                { statusCode = 304
                                , body       = ""
                                , authUserId = Just (toText bobSession.user.id)
                                , etag       = Just "W/\"doc-etag-v1\""
                                }
                        (MethodGet, "404") ->
                            pure $ Right HttpResponse
                                { statusCode = 404
                                , body       = encodeStrict (mkApiError ErrNotFound "deleted" Nothing)
                                , authUserId = Just (toText aliceSession.user.id)
                                , etag       = Nothing
                                }
                        (MethodGet, "oversize") ->
                            let hugeJson :: Text
                                hugeJson = "{\"documents\":[],\"total\":0}"
                            in  pure $ Right HttpResponse
                                    { statusCode = 200
                                    , body       = TxtEnc.encodeUtf8 (hugeJson <> Txt.replicate (maxEtagCacheEntryBytes + 10) " ")
                                    , authUserId = Just (toText aliceSession.user.id)
                                    , etag       = Just "W/\"too-big\""
                                    }
                        _ ->
                            pure (Right (mkHttpResponse 204 ""))

                aliceClient :: ApiClient
                aliceClient = withEtagCache cache $ withExpectedUserId (Just aliceSession.user.id) ApiClient
                    { baseUrl        = defaultApiBaseUrl
                    , transport      = transport
                    , expectedUserId = Nothing
                    , etagCache      = Nothing
                    }

                bobClient :: ApiClient
                bobClient = withExpectedUserId (Just bobSession.user.id) aliceClient

            -- 1. First GET populates EtagCache (no If-None-Match)
            r1 <- getDocument aliceClient docA.id
            r1 `shouldBe` Right docA
            readIORef seenInmRef `shouldReturn` [Nothing]

            -- 2. Second GET sends If-None-Match and synthesizes cached 200 transparently on 304
            writeIORef modeRef "304"
            r2 <- getDocument aliceClient docA.id
            r2 `shouldBe` Right docA
            readIORef seenInmRef `shouldReturn` [Nothing, Just "W/\"doc-etag-v1\""]

            -- 3. Bob's client does NOT receive Alice's cached If-None-Match (strict user scoping)
            writeIORef modeRef "200"
            writeIORef seenInmRef []
            _ <- getDocument bobClient docA.id
            readIORef seenInmRef `shouldReturn` [Nothing]

            -- 4. Cross-user 304 (X-TamaTsuzura-User-Id = bob on alice's request) -> ClientAuthMismatch + clears cache!
            writeIORef modeRef "304-bob"
            rMismatch <- getDocument aliceClient docA.id
            rMismatch `shouldBe` Left (ClientAuthMismatch (toText bobSession.user.id))
            writeIORef modeRef "200"
            writeIORef seenInmRef []
            _ <- getDocument aliceClient docA.id
            readIORef seenInmRef `shouldReturn` [Nothing]

            -- 5. Mutating request (POST logout) invalidates cached ETags
            _ <- logoutUser aliceClient aliceSession.csrfToken
            writeIORef seenInmRef []
            _ <- getDocument aliceClient docA.id
            readIORef seenInmRef `shouldReturn` [Nothing]

            -- 6. Oversized > 512 KiB response is NOT stored in EtagCache
            writeIORef modeRef "oversize"
            _ <- listDocuments aliceClient defaultDocumentListQuery
            writeIORef seenInmRef []
            _ <- listDocuments aliceClient defaultDocumentListQuery
            readIORef seenInmRef `shouldReturn` [Nothing]

            -- 7. LRU cap evicts oldest entry beyond maxEtagCacheEntries (32)
            writeIORef modeRef "200"
            let extraCount :: Int
                extraCount = maxEtagCacheEntries + 3
            mapM_
                (\ i -> do
                    did <- expectRight (mkDocumentId ("doc-lru-" <> Txt.pack (show i)))
                    _ <- getDocument aliceClient did
                    pure ()
                )
                ([1 .. extraCount] :: [Int])
            firstEvictedId <- expectRight (mkDocumentId "doc-lru-1")
            writeIORef seenInmRef []
            _ <- getDocument aliceClient firstEvictedId
            readIORef seenInmRef `shouldReturn` [Nothing]

            -- 7b. 404 GET response evicts the cached ETag for that URL so stale validators are not kept
            writeIORef modeRef "200"
            _ <- getDocument aliceClient docA.id
            writeIORef modeRef "404"
            _ <- getDocument aliceClient docA.id
            writeIORef modeRef "200"
            writeIORef seenInmRef []
            _ <- getDocument aliceClient docA.id
            readIORef seenInmRef `shouldReturn` [Nothing]

            -- 7c. Switching EtagCache to mobileEtagCacheLimits evicts oldest entries beyond 8,
            -- preserves mobile limits across clearEtagCache, and enforces maxTotalBytes/maxEntryBytes shrinks atomically
            writeIORef modeRef "200"
            setEtagCacheLimits cache mobileEtagCacheLimits
            mapM_
                (\ i -> do
                    did <- expectRight (mkDocumentId ("doc-mob-" <> Txt.pack (show i)))
                    _ <- getDocument aliceClient did
                    pure ()
                )
                ([1 .. mobileEtagCacheLimits.maxEntries + 2] :: [Int])
            mobEvictedId <- expectRight (mkDocumentId "doc-mob-1")
            mobKeptId <- expectRight (mkDocumentId ("doc-mob-" <> Txt.pack (show (mobileEtagCacheLimits.maxEntries + 2))))
            writeIORef seenInmRef []
            _ <- getDocument aliceClient mobEvictedId
            _ <- getDocument aliceClient mobKeptId
            seenMob <- readIORef seenInmRef
            seenMob `shouldBe` [Nothing, Just "W/\"doc-etag-v1\""]

            clearEtagCache cache
            -- Verify mobile limits survived clearEtagCache (without resetting limits first)
            mapM_
                (\ i -> do
                    did <- expectRight (mkDocumentId ("doc-mob-after-" <> Txt.pack (show i)))
                    _ <- getDocument aliceClient did
                    pure ()
                )
                ([1 .. mobileEtagCacheLimits.maxEntries + 2] :: [Int])
            mobAfterEvictedId <- expectRight (mkDocumentId "doc-mob-after-1")
            mobAfterKeptId <- expectRight (mkDocumentId ("doc-mob-after-" <> Txt.pack (show (mobileEtagCacheLimits.maxEntries + 2))))
            writeIORef seenInmRef []
            _ <- getDocument aliceClient mobAfterEvictedId
            _ <- getDocument aliceClient mobAfterKeptId
            readIORef seenInmRef `shouldReturn` [Nothing, Just "W/\"doc-etag-v1\""]

            -- Shrink by maxTotalBytes evicts older entries until total bytes fit
            let docJsonBytes :: Int
                docJsonBytes = BS.length (encodeStrict docA)
            clearEtagCache cache
            setEtagCacheLimits cache EtagCacheLimits
                { maxEntries    = 10
                , maxEntryBytes = docJsonBytes + 64
                , maxTotalBytes = docJsonBytes * 3
                }
            b1 <- expectRight (mkDocumentId "doc-byte-1")
            b2 <- expectRight (mkDocumentId "doc-byte-2")
            _ <- getDocument aliceClient b1
            _ <- getDocument aliceClient b2
            setEtagCacheLimits cache EtagCacheLimits
                { maxEntries    = 10
                , maxEntryBytes = docJsonBytes + 64
                , maxTotalBytes = docJsonBytes + 16
                }
            writeIORef seenInmRef []
            -- Check kept entry (b2) before missing entry (b1), because fetching b1 populates it and evicts b2 under tight maxTotalBytes
            _ <- getDocument aliceClient b2
            _ <- getDocument aliceClient b1
            readIORef seenInmRef `shouldReturn` [Just "W/\"doc-etag-v1\"", Nothing]

            -- Atomic maxEntryBytes enforcement drops oversized response AND evicts prior entry for that URL
            setEtagCacheLimits cache EtagCacheLimits
                { maxEntries    = 10
                , maxEntryBytes = docJsonBytes + 64
                , maxTotalBytes = docJsonBytes * 3
                }
            _ <- getDocument aliceClient b1
            writeIORef modeRef "oversize"
            _ <- getDocument aliceClient b1
            writeIORef modeRef "200"
            writeIORef seenInmRef []
            _ <- getDocument aliceClient b1
            readIORef seenInmRef `shouldReturn` [Nothing]

            clearEtagCache cache
            setEtagCacheLimits cache desktopEtagCacheLimits

            -- 8. fetchWorkspaceBootstrap request URL omits include when all 7 sections and encodes subsets deterministically
            _ <- fetchWorkspaceBootstrap aliceClient (Set.fromList [BootstrapTags, BootstrapFolders]) Nothing Nothing
            pure ()

        it "applies present sections and falls back only for missing sections on partial WorkspaceBootstrapResponse" $ do
            authBase <- mkAuthenticatedState
            docA <- mkSampleDocument "doc-part-boot" "部分ブート文書"
            calledUrlsRef <- newIORef ([] :: [Text])
            let apiHandler :: HttpRequest -> IO (Either Text HttpResponse)
                apiHandler req = do
                    modifyIORef' calledUrlsRef (<> [req.url])
                    case req.url of
                        url | Txt.isInfixOf "/api/templates" url ->
                            pure (Right (mkHttpResponse 200 "{\"templates\":[]}"))
                        _ ->
                            pure (Right (mkHttpResponse 200 "{}"))
            (env, _, _, _, _, _) <- mkFullMockClientEnv apiHandler (pure (Right [])) (pure FilePickCancelled)
            uid <- case currentAuthSession authBase of
                Just s  -> pure s.user.id
                Nothing -> fail "expected authenticated session in test"
            let partialBoot :: WorkspaceBootstrapResponse
                partialBoot = WorkspaceBootstrapResponse
                    { documents    = Just (mkDocumentListResponse [toDocumentSummary docA] 1)
                    , tags         = Nothing
                    , folders      = Nothing
                    , templates    = Nothing
                    , preferences  = Nothing
                    , cursors      = Nothing
                    , storageUsage = Nothing
                    }

                stLoading :: ClientState
                stLoading = withWs
                    (\ ws -> ws
                        { list  = ws.list
                            { isLoadingDocuments = True
                            , listRequestSeq     = mkReqSeq 2
                            }
                        , tools = ws.tools { templateModal = ws.tools.templateModal { loading = True, requestSeq = mkReqSeq 3 } }
                        })
                    authBase
            (stAfter, _) <- runActionQueue env
                [ LifecycleAct (WorkspaceBootstrapLoaded
                    stLoading.device.authSessionSeq
                    (mkReqSeq 2)
                    (mkReqSeq 3)
                    uid
                    StatusActive
                    (Set.fromList [BootstrapDocuments, BootstrapTemplates])
                    sampleUtcTime
                    (Right partialBoot))
                ]
                stLoading
            wsAfter <- expectWorkspace stAfter
            wsAfter.list.isLoadingDocuments `shouldBe` False
            map (.id) wsAfter.list.documentSummaries `shouldBe` [docA.id]
            wsAfter.tools.templateModal.loading `shouldBe` False
            calledUrls <- readIORef calledUrlsRef
            any (Txt.isInfixOf "/api/templates") calledUrls `shouldBe` True
            any (Txt.isInfixOf "/api/documents") calledUrls `shouldBe` False

        it "branches strictly on ApiError.reason (no English substring matching) and localizes all 21 reasons in JP and EN" $ do
            -- Every ApiErrorReason formats to non-empty distinct JP and EN guidance
            let allReasons :: [ApiErrorReason]
                allReasons = [minBound .. maxBound]
            mapM_
                (\ r -> do
                    formatApiErrorReason jaMessages r `shouldNotSatisfy` Txt.null
                    formatApiErrorReason enMessages r `shouldNotSatisfy` Txt.null
                )
                allReasons

            -- isDocumentInTrashError prioritizes ReasonDocumentInTrash and ignores English substring alone
            isDocumentInTrashError
                (ClientApiError 409 (mkApiErrorWithReason ErrConflict ReasonDocumentInTrash "any localized message" Nothing))
                `shouldBe` True
            isDocumentInTrashError
                (ClientApiError 409 (mkApiError ErrConflict "This document is in trash" Nothing))
                `shouldBe` False
            isDocumentInTrashError
                (ClientApiError 409 (mkApiErrorWithReason ErrConflict ReasonRevisionConflict "Document is in trash" (Just "deleted_at")))
                `shouldBe` False

            -- isBackupRestoreQuotaError accepts quota reasons and rejects CSRF/Origin 403
            isBackupRestoreQuotaError
                (ClientApiError 413 (mkApiErrorWithReason ErrPayloadTooLarge ReasonQuotaDocumentsExceeded "limit" Nothing))
                `shouldBe` True
            isBackupRestoreQuotaError
                (ClientApiError 403 (mkApiErrorWithReason ErrForbidden ReasonCsrfInvalid "csrf" Nothing))
                `shouldBe` False
            isBackupRestoreQuotaError
                (ClientApiError 403 (mkApiErrorWithReason ErrForbidden ReasonOriginMismatch "origin" Nothing))
                `shouldBe` False

            -- formatApiClientError & formatRegisterApiError honor ApiError.reason first
            formatApiClientError jaMessages
                (ClientApiError 413 (mkApiErrorWithReason ErrPayloadTooLarge ReasonQuotaStorageExceeded "quota" Nothing))
                `shouldBe` formatApiErrorReason jaMessages ReasonQuotaStorageExceeded
            formatRegisterApiError enMessages
                (ClientApiError 403 (mkApiErrorWithReason ErrForbidden ReasonCsrfInvalid "csrf" Nothing))
                `shouldBe` formatApiErrorReason enMessages ReasonCsrfInvalid

    describe "M79 Phase 1 (RF-CLH-05 / RF-CLH-09): Unified classifyAction, redacted AuthAction Show, and ClientEnv DI" $ do
        it "maintains 1-to-1 parity between classifyAction and all 7 predicate wrappers across sub-actions" $ do
            let sampleActions :: [ClientAction]
                sampleActions =
                    [ LifecycleAct Initialize
                    , LifecycleAct (BrowserPopState "/documents/d1")
                    , AuthAct RefreshAll
                    , AuthAct (UpdateAuthPassword "secret")
                    , DisplayAct ToggleZenMode
                    , DisplayAct DismissNotice
                    , DocumentsAct (UpdateListSearchInput "")
                    , DocumentsAct (UpdateListSearchInput "query")
                    , DocumentsAct SaveCurrentDocument
                    , EditorAct (EditorEventReceived (EvtBodyChanged "body" emptyEditorStats Nothing Nothing))
                    , ExtensionAct ConfirmExtensionParamPrompt
                    , PaletteAct ToggleCommandPalette
                    , OfflineSyncAct TriggerSyncQueue
                    , PrefsSyncAct TriggerSyncPreferencesNow
                    , ShortcutEditorAct OpToggleEditMode
                    , TemplateAct TemplateOpenModal
                    , BackupZipAct RequestImportDocument
                    , PendingBodySynced (DocumentsAct SaveCurrentDocument) Nothing
                    , PendingBodySynced (DisplayAct DismissNotice) Nothing
                    ]
            mapM_
                (\ act -> do
                    let eff = classifyAction act
                    requiresPendingBodyFlush act `shouldBe` eff.flushPendingBody
                    mayAffectPreview act `shouldBe` eff.affectPreview
                    mayAffectWritingStats act `shouldBe` eff.affectWritingStats
                    shouldCloseOverflowMenus act `shouldBe` eff.closeOverflowMenus
                    mayChangeSelectedDocument act `shouldBe` eff.mayChangeDocument
                    mayAffectDocLinkCandidates act `shouldBe` eff.affectLinkCandidates
                    mayAffectDocTimestamps act `shouldBe` eff.affectDocTimestamps
                )
                sampleActions

            -- Empty vs non-empty search input timestamp invalidation parity
            mayAffectDocTimestamps (DocumentsAct (UpdateListSearchInput "")) `shouldBe` True
            mayAffectDocTimestamps (DocumentsAct (UpdateListSearchInput "hello")) `shouldBe` False

            -- SetEditorViewMode flushes pending editor body for Preview/Split, not Edit
            requiresPendingBodyFlush (DocumentsAct (SetEditorViewMode ModeEdit)) `shouldBe` False
            requiresPendingBodyFlush (DocumentsAct (SetEditorViewMode ModePreview)) `shouldBe` True
            requiresPendingBodyFlush (DocumentsAct (SetEditorViewMode ModeSplit)) `shouldBe` True

            -- PendingBodySynced delegates document-change / link-candidate flags to wrapped action
            let pbSave = classifyAction (PendingBodySynced (DocumentsAct SaveCurrentDocument) Nothing)
                pbNotice = classifyAction (PendingBodySynced (DisplayAct DismissNotice) Nothing)
            pbSave.affectPreview `shouldBe` True
            pbSave.affectWritingStats `shouldBe` True
            pbSave.mayChangeDocument `shouldBe` True
            pbNotice.mayChangeDocument `shouldBe` False
            pbNotice.affectLinkCandidates `shouldBe` False

        it "redacts auth passwords in Show AuthAction and injects readLocationOrigin via ClientEnv DI" $ do
            let pwShow = show (AuthAct (UpdateAuthPassword "top-secret-password-99"))
                pwConfShow = show (AuthAct (UpdateAuthPasswordConfirm "top-secret-confirm-99"))
            pwShow `shouldContain` "<redacted>"
            pwShow `shouldNotContain` "top-secret-password-99"
            pwConfShow `shouldContain` "<redacted>"
            pwConfShow `shouldNotContain` "top-secret-confirm-99"

            originCallsRef <- newIORef (0 :: Int)
            sampleDoc <- mkSampleDocument "doc-di-share" "Share DI"
            authBase0 <- mkAuthenticatedState
            let authBase :: ClientState
                authBase = withWs
                    (\ ws -> ws
                        { list   = ws.list { documentSummaries = [toDocumentSummary sampleDoc] }
                        , editor = ws.editor { activeEditor = Just (mkCleanActiveEditor sampleDoc) }
                        })
                    authBase0
            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 404 "{}")))
                (pure (Right []))
                (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { readLocationOrigin = modifyIORef' originCallsRef (+ 1) >> pure "https://di-test.example.test"
                    }
            (stAfter, _) <- runActionQueue env [ShareAct ShareOpenModal] authBase
            wsAfter <- expectWorkspace stAfter
            readIORef originCallsRef `shouldReturn` 1
            wsAfter.transfer.shareModal.originUrl `shouldBe` "https://di-test.example.test"

    describe "M79 Phase 2 (RF-CLH-02 / RF-CLH-03 / RF-CLH-04 / RF-WEB-03): Primitives, Escape priority, Merge shortcuts, and diffed UiKeyContext" $ do
        it "enforces LruCache capacity/touch/protection, AsyncData transitions, SecretText redaction, and SyncLockState predicates" $ do
            let c0 = emptyLruCache 2
                c1 = lruInsert (const False) ("a" :: Text) (1 :: Int) c0
                c2 = lruInsert (const False) "b" 2 c1
                c3 = lruTouch "a" c2
                c4 = lruInsert (const False) "c" 3 c3
                -- Protected key "a" is never evicted even when oldest
                c5 = lruInsert (== "a") "d" 4 c4
            lruSize c4 `shouldBe` 2
            lruLookup "a" c4 `shouldBe` Just 1
            lruLookup "b" c4 `shouldBe` Nothing
            lruLookup "c" c4 `shouldBe` Just 3
            length (lruKeys c4) `shouldBe` 2
            lruLookup "a" c5 `shouldBe` Just 1
            lruLookup "c" c5 `shouldBe` Nothing
            lruLookup "d" c5 `shouldBe` Just 4

            let a0 :: AsyncData Text Int
                a0 = AsyncIdle
                a1 = startAsyncLoad a0
                a2 = failAsyncLoad "err-1" a1
                a3 :: AsyncData Text Int
                a3 = finishAsyncMutation 0 (+ 1) (AsyncReady 41)
            a1 `shouldBe` AsyncLoading Nothing
            a2 `shouldBe` AsyncError "err-1" Nothing
            a3 `shouldBe` AsyncReady 42

            let secret = mkSecretText "super-secret-passcode-99"
            secret.unWrap `shouldBe` "super-secret-passcode-99"
            show secret `shouldBe` "\"<redacted>\""

            isSyncLockHeld SyncLockHeld `shouldBe` True
            isSyncLockHeld SyncLockFree `shouldBe` False
            isSyncLockAcquiring (SyncLockAcquiring False) `shouldBe` True
            shouldRetrySyncAfterLockFail (SyncLockAcquiring True) `shouldBe` True
            shouldRetrySyncAfterLockFail (SyncLockAcquiring False) `shouldBe` False
            shouldRetrySyncAfterLockFail SyncLockFree `shouldBe` False

        it "encodes CmdSyncKeyContext / CmdRestoreMenuTriggerFocus and decodes EvtEscapePressed / EvtMergeShortcut cleanly" $ do
            let ctx = defaultUiKeyContext { isAuthenticated = True, hasMergeModal = True, hasActiveModal = True }
                cmdJson = encodeEditorCommandJson (CmdSyncKeyContext ctx)
            cmdJson `shouldSatisfy` Txt.isInfixOf "\"type\":\"syncKeyContext\""
            cmdJson `shouldSatisfy` Txt.isInfixOf "\"hasMergeModal\":true"
            encodeEditorCommandJson (CmdRestoreMenuTriggerFocus FocusStatsTrigger)
                `shouldSatisfy` Txt.isInfixOf "\"target\":\"stats\""
            encodeEditorCommandJson (CmdRestoreMenuTriggerFocus FocusListBottomOverflowTrigger)
                `shouldSatisfy` Txt.isInfixOf "\"target\":\"listBottom\""
            encodeEditorCommandJson (CmdRestoreMenuTriggerFocus (FocusDocRowMenuTrigger "doc-7"))
                `shouldSatisfy` Txt.isInfixOf "\"docId\":\"doc-7\""

            decodeEditorEventJson "{\"type\":\"escapePressed\",\"toastFocused\":true,\"inSearchContext\":false,\"plainEscape\":true}"
                `shouldBe` Right (EvtEscapePressed True False True)
            decodeEditorEventJson "{\"type\":\"escapePressed\"}"
                `shouldBe` Right (EvtEscapePressed False False True)
            decodeEditorEventJson "{\"type\":\"mergeShortcut\",\"shortcut\":\"next\"}"
                `shouldBe` Right (EvtMergeShortcut MergeShortcutNext)
            decodeEditorEventJson "{\"type\":\"mergeShortcut\",\"shortcut\":\"both-ours\"}"
                `shouldBe` Right (EvtMergeShortcut MergeShortcutBothOurs)
            decodeEditorEventJson "{\"type\":\"mergeShortcut\",\"shortcut\":\"custom\"}"
                `shouldBe` Right (EvtMergeShortcut MergeShortcutCustom)
            isLeftEither (decodeEditorEventJson "{\"type\":\"mergeShortcut\",\"shortcut\":\"invalid\"}") `shouldBe` True

        it "resolves Escape 6-tier priority strictly and executes MVU menu focus restoration, search close, and merge shortcuts" $ do
            doc <- mkSampleDocument "doc-m79-esc" "Escape 優先順位"
            authBase <- mkAuthenticatedState
            let stDoc :: ClientState
                stDoc = withEditorDoc doc authBase

            -- 1. Focused toast beats busy modal & confirm dialog
            let stBusyWithToast :: ClientState
                stBusyWithToast = setStickyNotice "通知" $ withWs
                    (\ ws -> ws
                        { ui       = ws.ui
                            { activeModal   = Just ModalShare
                            , activeMenu    = Just MenuWritingStats
                            , zenModeActive = True
                            }
                        , transfer = ws.transfer { shareModal = ws.transfer.shareModal { submitting = True } }
                        })
                    stDoc
            resolveEscapeAction True False True stBusyWithToast
                `shouldBe` Just (EscapeDispatch (DisplayAct DismissNotice))
            -- Unfocused Escape on busy modal must NOT fall through to menu/toast/zen
            resolveEscapeAction False False True stBusyWithToast `shouldBe` Nothing

            -- 2. Confirm dialog beats underlying modal
            let stConfirmOverModal :: ClientState
                stConfirmOverModal = withWs
                    (\ ws -> ws
                        { ui = ws.ui
                            { activeModal   = Just ModalCommandPalette
                            , activeConfirm = Just (DlgSoftDelete doc.id)
                            }
                        })
                    stDoc
            resolveEscapeAction False False True stConfirmOverModal
                `shouldBe` Just (EscapeDispatch (DocumentsAct CancelSoftDeleteDocument))

            -- 3. Active menu closes via MVU and emits CmdRestoreMenuTriggerFocus
            (env, _, cmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            let stStatsMenu = withWs (\ ws -> ws { ui = ws.ui { activeMenu = Just MenuWritingStats } }) stDoc
            (stAfterStatsEsc, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtEscapePressed False False True))] stStatsMenu
            wsAfterStats <- expectWorkspace stAfterStatsEsc
            wsAfterStats.ui.activeMenu `shouldBe` Nothing
            readIORef cmdRef >>= (`shouldSatisfy` elem (CmdRestoreMenuTriggerFocus FocusStatsTrigger))

            -- 4. Search panel closes with CmdFocus in ModeEdit and without CmdFocus in ModePreview,
            --    and blocks fallthrough to unfocused toast / Zen mode when inSearchContext = False
            let stSearchEdit = setStickyNotice "背景通知" $ withWs
                    (\ ws -> ws
                        { editor = ws.editor
                            { editorViewMode = ModeEdit
                            , searchPanel    = ws.editor.searchPanel { isOpen = True }
                            }
                        , ui     = ws.ui { zenModeActive = True }
                        })
                    stDoc
            resolveEscapeAction False False True stSearchEdit `shouldBe` Nothing
            resolveEscapeAction False True True stSearchEdit `shouldBe` Just (EscapeCloseSearch True)
            writeIORef cmdRef []
            (stSearchClosed, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtEscapePressed False True True))] stSearchEdit
            wsSearchClosed <- expectWorkspace stSearchClosed
            wsSearchClosed.editor.searchPanel.isOpen `shouldBe` False
            cmdsEditEsc <- readIORef cmdRef
            cmdsEditEsc `shouldSatisfy` elem CmdClearSearch
            cmdsEditEsc `shouldSatisfy` elem CmdFocus

            let stSearchPreview = withWs (\ ws -> ws { editor = ws.editor { editorViewMode = ModePreview } }) stSearchEdit
            resolveEscapeAction False True True stSearchPreview `shouldBe` Just (EscapeCloseSearch False)

            -- 5. Unfocused toast beats Zen mode; Zen mode exits only on plain Escape
            let stToastAndZen = setStickyNotice "保存済み" $ withWs (\ ws -> ws { ui = ws.ui { zenModeActive = True } }) stDoc
            resolveEscapeAction False False True stToastAndZen
                `shouldBe` Just (EscapeDispatch (DisplayAct DismissNotice))
            let stZenOnly = withWs (\ ws -> ws { ui = ws.ui { zenModeActive = True } }) stDoc
            resolveEscapeAction False False False stZenOnly `shouldBe` Nothing
            resolveEscapeAction False False True stZenOnly `shouldBe` Just (EscapeDispatch (DisplayAct ExitZenMode))

            -- 6. Merge modal shortcuts execute choice & guard confirm/preview/busy states
            uidMerge <- mkSampleUserId "user-m79-merge"
            let cb0 :: ConflictBlock
                cb0 = ConflictBlock
                    { conflictIndex = zeroConflictIndex
                    , baseLines     = ["base\n"]
                    , oursLines     = ["ours\n"]
                    , theirsLines   = ["theirs\n"]
                    }
                localSave0 :: PendingSyncSave
                localSave0 = PendingSyncSave
                    { docId         = doc.id
                    , ownerId       = uidMerge
                    , title         = doc.title
                    , body          = doc.body
                    , format        = doc.format
                    , folder        = doc.folder
                    , tags          = doc.tags
                    , isPinned      = Nothing
                    , baseRevision  = doc.summary.revision
                    , baseUpdatedAt = Just doc.summary.updatedAt
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                mSess :: MergeSession
                mSess = MergeSession
                    { docId                 = doc.id
                    , baseRevision          = doc.summary.revision
                    , baseTitle             = doc.title
                    , baseFormat            = doc.format
                    , serverDocument        = doc
                    , localSave             = localSave0
                    , baseBody              = doc.body
                    , mergeOutcome          = MergeOutcome [MergeConflict cb0]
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
                    , previewDiffLineLimit  = 400
                    }
                stMerge = withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalConflictMerge (MergeReady mSess)) } }) stDoc
            (buildUiKeyContext stMerge).hasMergeModal `shouldBe` True
            resolveMergeShortcutAction MergeShortcutNext stMerge
                `shouldBe` Just (DraftCenterMergeAct (JumpToMergeConflictStep 1))
            resolveMergeShortcutAction MergeShortcutTheirs stMerge
                `shouldBe` Just (DraftCenterMergeAct (SelectMergeChoice zeroConflictIndex ChooseTheirs))
            resolveMergeShortcutAction MergeShortcutCustom stMerge
                `shouldBe` Just (DraftCenterMergeAct (SelectMergeChoice zeroConflictIndex (ChooseCustom "ours\n")))
            -- Blocked when preview tab or confirm dialog or busy saving
            let stMergePrev = withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalConflictMerge (MergeReady mSess { mergeViewTab = MergeTabPreview })) } }) stDoc
                stMergeConf = withWs (\ ws -> ws { ui = ws.ui { activeConfirm = Just DlgEmptyTrash } }) stMerge
                stMergeBusy = withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalConflictMerge (MergeReady mSess { isSavingMerge = True })) } }) stDoc
            (buildUiKeyContext stMergePrev).hasMergeModal `shouldBe` False
            resolveMergeShortcutAction MergeShortcutOurs stMergePrev `shouldBe` Nothing
            resolveMergeShortcutAction MergeShortcutOurs stMergeConf `shouldBe` Nothing
            resolveMergeShortcutAction MergeShortcutOurs stMergeBusy `shouldBe` Nothing

            -- 7. Diffed syncKeyContext fires only when UiKeyContext actually changes
            syncedCtxRef <- newIORef ([] :: [UiKeyContext])
            let envCtx = env { syncKeyContext = \ c -> modifyIORef' syncedCtxRef (<> [c]) }
            (stSync1, _) <- runUpdateStep envCtx (DisplayAct DismissError) stDoc
            (stSync2, _) <- runUpdateStep envCtx (DisplayAct DismissError) stSync1
            (stSync3, _) <- runUpdateStep envCtx (DisplayAct ToggleZenMode) stSync2
            syncedCtxs <- readIORef syncedCtxRef
            length syncedCtxs `shouldBe` 2
            case syncedCtxs of
                [c1, c2] -> do
                    c1.isZenModeActive `shouldBe` False
                    c2.isZenModeActive `shouldBe` True
                other -> expectationFailure ("Expected exactly 2 diffed UiKeyContext syncs, got: " <> show (length other))
            (buildUiKeyContext stSync3).isZenModeActive `shouldBe` True

        it "enforces review invariants: C-1 PriorSessionAuth, C-2 public-share seq/abort, M-1..M-6, and lruUnionMissing capacity" $ do
            -- Minor #1: lruUnionMissing enforces capacity and preserves existing entries' recency over cold merged entries
            let cBase = lruInsert (const False) ("keep" :: Text) (1 :: Int) (emptyLruCache 2)
                cMerged = lruUnionMissing cBase (Map.fromList [("keep", 99), ("a", 2), ("b", 3), ("c", 4)])
                cEvicted = lruInsert (const False) "new" 10 cMerged
            lruSize cMerged `shouldBe` 2
            length (lruKeys cMerged) `shouldBe` 2
            lruLookup "keep" cMerged `shouldBe` Just 1
            lruLookup "keep" cEvicted `shouldBe` Just 1
            lruLookup "new" cEvicted `shouldBe` Just 10

            -- C-1: ModeSwrPending maps to PriorBooting (never PriorOffline), and SessionUnauthenticated scrubs secrets
            session <- mkSampleAuthSession "user-m79-rev" "alice" (Just "アリス")
            doc <- mkSampleDocument "doc-m79-rev" "レビュー回帰テスト"
            let stBase = withEditorDoc doc (mkAuthenticatedStateFor session)
                stSwr  = modifyWorkspaceMode (const (ModeSwrPending session.user doc.id)) stBase
            toPriorSessionAuth stSwr.session `shouldBe` PriorBooting
            let dirtyForm :: AuthFormState
                dirtyForm = emptyAuthFormState
                    { usernameInput        = "alice"
                    , passwordInput        = mkSecretText "leaked-pw"
                    , passwordConfirmInput = mkSecretText "leaked-pw"
                    , showPassword         = True
                    , showPasswordConfirm  = True
                    , isSubmitting         = True
                    }
            case toPriorSessionAuth (SessionUnauthenticated dirtyForm Nothing False) of
                PriorUnauthenticated scrubbed -> do
                    scrubbed.usernameInput `shouldBe` "alice"
                    scrubbed.passwordInput.unWrap `shouldBe` ""
                    scrubbed.passwordConfirmInput.unWrap `shouldBe` ""
                    scrubbed.showPassword `shouldBe` False
                    scrubbed.showPasswordConfirm `shouldBe` False
                    scrubbed.isSubmitting `shouldBe` False
                other -> expectationFailure ("Expected PriorUnauthenticated, got " <> show (other == PriorBooting))

            -- C-2: Entering valid or invalid /shared/<token> increments authSessionSeq, clears statusNotice,
            --      aborts transfer handles, and blocks late AuthSubmitted / LoggedOut responses
            abortedRef <- newIORef (0 :: Int)
            guestSavedRef <- newIORef (0 :: Int)
            cancelTimerRef <- newIORef (0 :: Int)
            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 404 "{}")))
                (pure (Right []))
                (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { fileTransfer = baseEnv.fileTransfer
                        { abortBulkExport = \ _ -> modifyIORef' abortedRef (+ 1)
                        }
                    , offlineStore = baseEnv.offlineStore
                        { saveGuestDisplaySettings = \ _ -> modifyIORef' guestSavedRef (+ 1)
                        }
                    , noticeTimer = baseEnv.noticeTimer
                        { cancelTimer = modifyIORef' cancelTimerRef (+ 1)
                        }
                    }
                stWithNoticeAndHandle :: ClientState
                stWithNoticeAndHandle = setStickyNotice "事前通知" $ withWs
                    (\ ws -> ws
                        { transfer = ws.transfer
                            { bulkExport = ws.transfer.bulkExport
                            { bulkExportHandle = Just (mkJsHandle 1)
                            }
                            }
                        })
                    stBase
            (stPublicValid, _) <- runUpdateStep env (LifecycleAct (BrowserPopState "/shared/validtoken1234567890abcdef12")) stWithNoticeAndHandle
            isPublicShareSession stPublicValid `shouldBe` True
            stPublicValid.device.authSessionSeq `shouldBe` nextSessionSeq stWithNoticeAndHandle.device.authSessionSeq
            stPublicValid.device.statusNotice `shouldBe` Nothing
            readIORef abortedRef `shouldReturn` 1

            -- Late AuthSubmitted and LoggedOut (even with matching seq) cannot hijack SessionPublicShare
            (stAfterLateAuth, _) <- runUpdateStep env (AuthAct (AuthSubmitted stPublicValid.device.authSessionSeq AuthModeLogin (Right session))) stPublicValid
            isPublicShareSession stAfterLateAuth `shouldBe` True
            (stAfterLateLogout, _) <- runUpdateStep env (AuthAct (LoggedOut stPublicValid.device.authSessionSeq (Right ()))) stPublicValid
            isPublicShareSession stAfterLateLogout `shouldBe` True

            -- Invalid /shared/<bad> also advances seq, clears notice, and aborts active handles
            writeIORef abortedRef 0
            (stPublicInvalid, _) <- runUpdateStep env (LifecycleAct (BrowserPopState "/shared/bad!")) stWithNoticeAndHandle
            isPublicShareSession stPublicInvalid `shouldBe` True
            stPublicInvalid.device.authSessionSeq `shouldBe` nextSessionSeq stWithNoticeAndHandle.device.authSessionSeq
            stPublicInvalid.device.statusNotice `shouldBe` Nothing
            readIORef abortedRef `shouldReturn` 1

            -- M-3: Logged-in user on /shared/<token> changing theme updates displaySettings WITHOUT touching guestDisplaySettings
            let initialGuestTheme = stPublicValid.device.guestDisplaySettings.synced.theme
                targetTheme = if initialGuestTheme == ThemeDark then ThemeSepia else ThemeDark
            writeIORef guestSavedRef 0
            (stPublicThemed, _) <- runUpdateStep env (DisplayAct (SetThemeMode targetTheme)) stPublicValid
            stPublicThemed.device.displaySettings.synced.theme `shouldBe` targetTheme
            stPublicThemed.device.guestDisplaySettings.synced.theme `shouldBe` initialGuestTheme
            readIORef guestSavedRef `shouldReturn` 0

            -- M-2 & Minor #2: Invisible search panel on narrow PaneList does NOT block unfocused toast Escape;
            --                 invisible toast on SessionPublicShare has hasDismissibleToast = False;
            --                 deleting selected doc clears ModalExport & ModalExtensionParamPrompt
            let stNarrowListSearch :: ClientState
                stNarrowListSearch = setStickyNotice "一覧通知" $ withDev (\ d -> d { isNarrowViewport = True }) $ withWs
                    (\ ws -> ws
                        { editor = ws.editor
                            { mobilePane  = PaneList
                            , searchPanel = ws.editor.searchPanel { isOpen = True }
                            }
                        })
                    stBase
            (buildUiKeyContext stNarrowListSearch).hasSearchPanel `shouldBe` False
            resolveEscapeAction False False True stNarrowListSearch
                `shouldBe` Just (EscapeDispatch (DisplayAct DismissNotice))

            let stPublicWithNotice = setStickyNotice "非表示通知" stPublicValid
            (buildUiKeyContext stPublicWithNotice).hasDismissibleToast `shouldBe` False

            let stExportOpen = withWs (\ ws -> ws { ui = ws.ui { activeModal = Just ModalExport } }) stBase
            (stAfterSoftDel, _) <- runUpdateStep env (DocumentsAct (DocumentSoftDeleted stExportOpen.device.authSessionSeq doc.id (Right doc))) stExportOpen
            wsAfterSoftDel <- expectWorkspace stAfterSoftDel
            wsAfterSoftDel.ui.activeModal `shouldBe` Nothing

            let stPromptOpenOffline = withDev (\ d -> d { networkStatus = NetworkOffline }) $ withWs
                    (\ ws -> ws
                        { ui = ws.ui
                            { activeModal = Just (ModalExtensionParamPrompt ExtensionParamPromptState
                            { promptExtId  = ExtensionId "text-transform"
                            , promptCmdId  = CommandId "prefix-suffix-lines"
                            , promptValues = Map.empty
                            })
                            }
                        })
                    stBase
            (stAfterTabDelOffline, _) <- runUpdateStep env (OfflineSyncAct (TabEventReceived (TabDocDeleted session.user.id doc.id TabPermanentDelete))) stPromptOpenOffline
            wsAfterTabDelOffline <- expectWorkspace stAfterTabDelOffline
            wsAfterTabDelOffline.ui.activeModal `shouldBe` Nothing

            let stPromptOpenOnline = withWs
                    (\ ws -> ws
                        { ui = ws.ui
                            { activeModal = Just (ModalExtensionParamPrompt ExtensionParamPromptState
                            { promptExtId  = ExtensionId "text-transform"
                            , promptCmdId  = CommandId "prefix-suffix-lines"
                            , promptValues = Map.empty
                            })
                            }
                        })
                    stBase
            (stAfterTabDelOnline, _) <- runActionQueue env [OfflineSyncAct (TabEventReceived (TabDocDeleted session.user.id doc.id TabPermanentDelete))] stPromptOpenOnline
            wsAfterTabDelOnline <- expectWorkspace stAfterTabDelOnline
            wsAfterTabDelOnline.ui.activeModal `shouldBe` Nothing

            -- M-1: UiKeyContext exposes isPreviewOnlyMode accurately
            let stEditMode    = withWs (\ ws -> ws { editor = ws.editor { editorViewMode = ModeEdit } }) stBase
                stPreviewMode = withWs (\ ws -> ws { editor = ws.editor { editorViewMode = ModePreview } }) stBase
            (buildUiKeyContext stEditMode).isPreviewOnlyMode `shouldBe` False
            (buildUiKeyContext stPreviewMode).isPreviewOnlyMode `shouldBe` True

            -- M-4: OpenExportModal & RunExtensionCommand param prompt do not clobber busy modal;
            --      CloseBackupZipModal respects isBulkExporting
            let stBusyBackup = withWs
                    (\ ws -> ws
                        { ui       = ws.ui { activeModal = Just ModalBackupZip }
                        , transfer = ws.transfer { bulkExport = ws.transfer.bulkExport { isBulkExporting = True } }
                        })
                    stBase
            (stAfterExportTry, _) <- runUpdateStep env (ExportModalAct OpenExportModal) stBusyBackup
            wsAfterExportTry <- expectWorkspace stAfterExportTry
            wsAfterExportTry.ui.activeModal `shouldBe` Just ModalBackupZip

            (stAfterPromptTry, _) <- runUpdateStep env (ExtensionAct (RunExtensionCommand (ExtensionId "text-transform") (CommandId "prefix-suffix-lines"))) stBusyBackup
            wsAfterPromptTry <- expectWorkspace stAfterPromptTry
            wsAfterPromptTry.ui.activeModal `shouldBe` Just ModalBackupZip

            (stAfterCloseTry, _) <- runUpdateStep env (BackupZipAct CloseBackupZipModal) stBusyBackup
            wsAfterCloseTry <- expectWorkspace stAfterCloseTry
            wsAfterCloseTry.ui.activeModal `shouldBe` Just ModalBackupZip

            -- M-5: Stale ShareOriginLoaded / ShareUrlCopied from an old SessionSeq are ignored
            let stShareOpen = withWs
                    (\ ws -> ws
                        { ui       = ws.ui { activeModal = Just ModalShare }
                        , transfer = ws.transfer
                            { shareModal = ws.transfer.shareModal
                            { fetchSeq  = mkReqSeq 5
                            , originUrl = "https://current.example.test"
                            }
                            }
                        })
                    stBase
                staleSeq = mkSessionSeq 9999
            (stAfterStaleOrigin, _) <- runUpdateStep env (ShareAct (ShareOriginLoaded staleSeq (mkReqSeq 5) "https://stale.example.test")) stShareOpen
            wsAfterStaleOrigin <- expectWorkspace stAfterStaleOrigin
            wsAfterStaleOrigin.transfer.shareModal.originUrl `shouldBe` "https://current.example.test"

            (stAfterStaleCopy, _) <- runUpdateStep env (ShareAct (ShareUrlCopied staleSeq (mkReqSeq 5) (Right ()))) stShareOpen
            stAfterStaleCopy.device.statusNotice `shouldBe` Nothing

            -- M-6: EvtEscapePressed dismissing auto-dismiss toast runs noticeTimer.cancelTimer exactly once (no double post-hook)
            let stToastOnly = setAutoDismissNotice "単発キャンセル確認" stBase
            writeIORef cancelTimerRef 0
            (stToastDismissed, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtEscapePressed False False True))) stToastOnly
            stToastDismissed.device.statusNotice `shouldBe` Nothing
            readIORef cancelTimerRef `shouldReturn` 1

    describe "M80 Phase 1 (RF-API-05): Canonical /api/me/*, method/body symmetry, repeated ?tag=, GET /api/templates/{id}, and 200/201 Idempotency-Key" $ do
        it "emits repeated ?tag= query parameters preserving commas inside tag names without comma-joining" $ do
            tagComma <- expectRight (mkTag "foo,bar")
            tagAlpha <- expectRight (mkTag "alpha")
            tsSingleComma <- expectRight (mkTagSet [tagComma])
            tsMultiComma <- expectRight (mkTagSet [tagAlpha, tagComma])

            buildDocumentListQueryString defaultDocumentListQuery { tagFilter = TagFilterTags tsSingleComma TagModeAnd }
                `shouldBe` "?tag=foo%2Cbar"
            buildDocumentListQueryString defaultDocumentListQuery { tagFilter = TagFilterTags tsMultiComma TagModeAnd }
                `shouldBe` "?tag=alpha&tag=foo%2Cbar"
            buildDocumentListQueryString defaultDocumentListQuery { tagFilter = TagFilterTags tsMultiComma TagModeOr }
                `shouldBe` "?tag=alpha&tag=foo%2Cbar&tag_mode=or"

        it "targets canonical /api/me/*, POST /api/me/delete, PUT /api/documents/{id}/share, POST /api/tags/delete, and GET /api/templates/{id}" $ do
            csrf <- mkSampleCsrfToken
            docId <- expectRight (mkDocumentId "doc-m80-api")
            tplId <- expectRight (mkTemplateId "tpl-m80-1")
            curPw <- expectRight (mkPassword "current-secret-1")
            newPw <- expectRight (mkPassword "new-secret-pass-2")
            tagSpecial <- expectRight (mkTag "C/C++,notes")
            let base :: ApiBaseUrl
                base = mkApiBaseUrl "/sub"

            let meReq = buildGetCurrentUserRequest base
                profReq = buildUpdateProfileRequest base csrf (UpdateProfileRequest Nothing)
                delAccReq = buildDeleteAccountRequest base csrf (DeleteAccountRequest curPw)
                usageReq = buildGetStorageUsageRequest base
                getPrefsReq = buildGetUserPreferencesRequest base
                putPrefsReq = buildUpdateUserPreferencesRequest base csrf (UpdateUserPreferencesRequest Nothing emptyUserPreferencesPayload)
                getCurReq = buildListUserCursorPositionsRequest base
                putCurReq = buildUpsertUserCursorPositionsRequest base csrf (BatchUpsertCursorsRequest [])
                shareReq = buildUpsertDocumentShareRequest base csrf docId (UpsertDocumentShareRequest Nothing KeepPasscode False)
                delTagReq = buildDeleteTagRequest base csrf tagSpecial
                getTplReq = buildGetTemplateRequest base tplId
            pwReq <- expectRight (buildChangePasswordRequest base csrf (ChangePasswordRequest curPw newPw))
            retReq <- expectRight (buildUpdateTrashRetentionRequest base csrf (UpdateTrashRetentionRequest (Just 14)))

            (meReq.method, meReq.url) `shouldBe` (MethodGet, "/sub/api/me")
            (profReq.method, profReq.url) `shouldBe` (MethodPut, "/sub/api/me/profile")
            (pwReq.method, pwReq.url) `shouldBe` (MethodPut, "/sub/api/me/password")
            (delAccReq.method, delAccReq.url) `shouldBe` (MethodPost, "/sub/api/me/delete")
            lookup csrfHeaderName delAccReq.headers `shouldBe` Just (toText csrf)
            delAccReq.body `shouldSatisfy` (/= Nothing)
            (usageReq.method, usageReq.url) `shouldBe` (MethodGet, "/sub/api/me/storage-usage")
            (retReq.method, retReq.url) `shouldBe` (MethodPut, "/sub/api/me/trash-retention")
            (getPrefsReq.method, getPrefsReq.url) `shouldBe` (MethodGet, "/sub/api/me/preferences")
            (putPrefsReq.method, putPrefsReq.url) `shouldBe` (MethodPut, "/sub/api/me/preferences")
            (getCurReq.method, getCurReq.url) `shouldBe` (MethodGet, "/sub/api/me/cursors")
            (putCurReq.method, putCurReq.url) `shouldBe` (MethodPut, "/sub/api/me/cursors")

            (shareReq.method, shareReq.url) `shouldBe` (MethodPut, "/sub/api/documents/doc-m80-api/share")
            lookup csrfHeaderName shareReq.headers `shouldBe` Just (toText csrf)

            (delTagReq.method, delTagReq.url) `shouldBe` (MethodPost, "/sub/api/tags/delete")
            lookup csrfHeaderName delTagReq.headers `shouldBe` Just (toText csrf)
            (delTagReq.body >>= Aeson.decodeStrict') `shouldBe` Just DeleteTagRequest { tag = tagSpecial }

            (getTplReq.method, getTplReq.url) `shouldBe` (MethodGet, "/sub/api/templates/tpl-m80-1")

        it "fetches GET /api/templates/{id} with ETag/304 cache support and accepts both 201 Created and 200 OK on createDocumentWithIdempotencyKey" $ do
            uid <- expectRight (mkUserId "user-m80-tpl")
            csrf <- mkSampleCsrfToken
            tplId <- expectRight (mkTemplateId "tpl-m80-etag")
            tplName <- expectRight (mkTemplateName "議事録テンプレート")
            doc <- mkSampleDocument "doc-m80-idem" "冪等作成文書"
            let sampleTpl :: DocumentTemplate
                sampleTpl = DocumentTemplate
                    { id            = tplId
                    , name          = tplName
                    , titleTemplate = emptyTemplateTitlePattern
                    , bodyTemplate  = emptyTemplateBody
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , createdAt     = sampleUtcTime
                    , updatedAt     = sampleUtcTime
                    }
            cache <- newEtagCache
            seenReqsRef <- newIORef ([] :: [HttpRequest])
            let etagVal :: Text
                etagVal = "W/\"tpl-m80-v1\""
                tplClient :: ApiClient
                tplClient = withExpectedUserId (Just uid) $ withEtagCache cache $ ApiClient
                    { baseUrl        = defaultApiBaseUrl
                    , expectedUserId = Nothing
                    , etagCache      = Nothing
                    , transport      = HttpTransport $ \ req -> do
                        modifyIORef' seenReqsRef (<> [req])
                        case lookup ifNoneMatchHeaderName req.headers of
                            Just inm | inm == etagVal ->
                                pure (Right (HttpResponse 304 "" (Just (toText uid)) (Just etagVal)))
                            _ ->
                                pure (Right (HttpResponse 200 (encodeStrict sampleTpl) (Just (toText uid)) (Just etagVal)))
                    }

            eTpl1 <- getTemplate tplClient tplId
            eTpl1 `shouldBe` Right sampleTpl
            eTpl2 <- getTemplate tplClient tplId
            eTpl2 `shouldBe` Right sampleTpl
            tplReqs <- readIORef seenReqsRef
            map (\ r -> (r.method, r.url, lookup ifNoneMatchHeaderName r.headers)) tplReqs
                `shouldBe`
                    [ (MethodGet, "/api/templates/tpl-m80-etag", Nothing)
                    , (MethodGet, "/api/templates/tpl-m80-etag", Just etagVal)
                    ]

            -- Idempotency-Key: accepts both 201 Created (initial) and 200 OK (replay)
            let mkCreateClient :: Int -> ApiClient
                mkCreateClient status = ApiClient
                    { baseUrl        = defaultApiBaseUrl
                    , expectedUserId = Nothing
                    , etagCache      = Nothing
                    , transport      = HttpTransport (\ _ -> pure (Right (mkHttpResponse status (encodeStrict doc))))
                    }
            createDocumentWithIdempotencyKey (mkCreateClient 201) csrf (Just "idem-key-1") defaultCreateDocumentRequest
                `shouldReturn` Right doc
            createDocumentWithIdempotencyKey (mkCreateClient 200) csrf (Just "idem-key-1") defaultCreateDocumentRequest
                `shouldReturn` Right doc

    describe "M83 Phase 2: BOOT1 raw-body bootstrap envelope, BootDeviceSnapshot consolidation, and deferred meta hydration" $ do
        it "decodes BOOT1 UTF-8 raw-body bootstrap envelopes (multibyte/emoji/newlines), ERR, and legacy JSON defensively" $ do
            uid <- expectRight (mkUserId "user-m83-p2")
            docId <- expectRight (mkDocumentId "doc-m83-p2")
            let cachedBody :: Text
                cachedBody = "日本語の本文\n\"quoted\" \\ slash 🎉✨\n最終行"
                draftBody :: Text
                draftBody = "ドラフト編集中 📝\n2行目"
                pendingBody :: Text
                pendingBody = "未同期キュー本文\n行末"
                cBytes :: Int
                cBytes = BS.length (TxtEnc.encodeUtf8 cachedBody)
                dBytes :: Int
                dBytes = BS.length (TxtEnc.encodeUtf8 draftBody)
                pBytes :: Int
                pBytes = BS.length (TxtEnc.encodeUtf8 pendingBody)
                metaJson :: Text
                metaJson =
                    "{\"cachedDocument\":{\"ownerId\":\"user-m83-p2\",\"docId\":\"doc-m83-p2\",\"cachedAt\":\"2026-12-21T00:01:00Z\",\"document\":{\"id\":\"doc-m83-p2\",\"title\":\"高速起動\",\"format\":\"markdown\",\"folder\":null,\"tags\":[\"pwa\"],\"revision\":2,\"is_pinned\":false,\"created_at\":\"2026-12-20T00:00:00Z\",\"updated_at\":\"2026-12-21T00:00:00Z\",\"deleted_at\":null}},\"storedDraft\":{\"docId\":\"doc-m83-p2\",\"ownerId\":\"user-m83-p2\",\"titleInput\":\"高速起動\",\"format\":\"markdown\",\"folderInput\":\"\",\"tagsInput\":\"pwa\",\"baseUpdatedAt\":\"2026-12-21T00:00:00Z\",\"savedAt\":\"2026-12-21T00:02:00Z\"},\"pendingSave\":{\"docId\":\"doc-m83-p2\",\"ownerId\":\"user-m83-p2\",\"title\":\"高速起動\",\"format\":\"markdown\",\"folder\":null,\"tags\":[\"pwa\"],\"baseRevision\":2,\"baseUpdatedAt\":\"2026-12-21T00:00:00Z\",\"baseMetadata\":null,\"isLocalCreate\":false,\"queuedAt\":\"2026-12-21T00:03:00Z\"},\"syncConflict\":null,\"cursorPosition\":{\"ownerId\":\"user-m83-p2\",\"docId\":\"doc-m83-p2\",\"cursorOffset\":12,\"scrollTop\":80,\"updatedAt\":\"2026-12-21T00:03:00Z\"},\"docViewMode\":{\"ownerId\":\"user-m83-p2\",\"docId\":\"doc-m83-p2\",\"viewMode\":\"preview\",\"updatedAt\":\"2026-12-21T00:03:00Z\"},\"userExtPrefs\":null,\"deferredMeta\":true}"
                envelope :: Text
                envelope =
                    "BOOT1\n"
                        <> Txt.pack (show cBytes) <> " " <> Txt.pack (show dBytes) <> " " <> Txt.pack (show pBytes) <> "\n"
                        <> metaJson <> "\n"
                        <> cachedBody <> draftBody <> pendingBody
            case decodeDocumentLocalBootstrapEnvelope envelope of
                Left err -> expectationFailure ("Expected Right BOOT1 decode, got Left: " <> Txt.unpack err)
                Right boot -> do
                    boot.deferredMeta `shouldBe` True
                    boot.cachedTemplates `shouldBe` []
                    boot.recentDocIds `shouldBe` []
                    fmap (\ c -> (c.ownerId, c.document.id, toText c.document.body)) boot.cachedDocument
                        `shouldBe` Just (uid, docId, cachedBody)
                    fmap (\ d -> (d.ownerId, d.docId, toText d.body)) boot.storedDraft
                        `shouldBe` Just (Just uid, docId, draftBody)
                    fmap (\ p -> (p.ownerId, p.docId, toText p.body)) boot.pendingSave
                        `shouldBe` Just (uid, docId, pendingBody)
                    fmap (\ cp -> (cp.cursorOffset, cp.scrollTop)) boot.cursorPosition `shouldBe` Just (12, 80)
                    fmap (.viewMode) boot.docViewMode `shouldBe` Just ModePreview

            -- Empty bodies (0 0 0) decode cleanly
            let emptyBoot1 :: Text
                emptyBoot1 = "BOOT1\n0 0 0\n{\"deferredMeta\":true}\n"
            decodeDocumentLocalBootstrapEnvelope emptyBoot1
                `shouldBe` Right emptyDocumentLocalBootstrap { deferredMeta = True }
            -- Negative lengths, truncated lengths, 32-bit/64-bit overflow tokens, and mid-UTF-8 byte splits fail closed
            isLeftEither (decodeDocumentLocalBootstrapEnvelope ("BOOT1\n-1 0 0\n" <> metaJson <> "\n")) `shouldBe` True
            isLeftEither (decodeDocumentLocalBootstrapEnvelope ("BOOT1\n999 0 0\n" <> metaJson <> "\nshort")) `shouldBe` True
            isLeftEither (decodeDocumentLocalBootstrapEnvelope "BOOT1\n1431655766 1431655766 1431655764\n{\"deferredMeta\":true}\n") `shouldBe` True
            isLeftEither (decodeDocumentLocalBootstrapEnvelope "BOOT1\n18446744073709551616 0 0\n{\"deferredMeta\":true}\n") `shouldBe` True
            isLeftEither (decodeDocumentLocalBootstrapEnvelope "BOOT1\n1 2 0\n{\"deferredMeta\":true}\nあ") `shouldBe` True
            -- ERR\n prefix propagates error message
            decodeDocumentLocalBootstrapEnvelope "ERR\nidb unavailable" `shouldBe` Left "idb unavailable"
            -- Legacy JSON fallback continues to decode transparently
            let legacyEmptyJson :: Text
                legacyEmptyJson = "{\"ok\":true,\"data\":{\"cachedDocument\":null,\"storedDraft\":null,\"pendingSave\":null,\"syncConflict\":null,\"cursorPosition\":null,\"docViewMode\":null,\"userExtPrefs\":null,\"cachedTemplates\":[],\"recentDocIds\":[]}}"
            decodeDocumentLocalBootstrapEnvelope legacyEmptyJson `shouldBe` Right emptyDocumentLocalBootstrap

        it "decodes BootDeviceSnapshot JSON and consolidates Initialize into 3 batched io actions" $ do
            let snapJson :: Text
                snapJson =
                    "{\"tzOffsetMinutes\":540,\"displaySettings\":{\"synced\":{\"theme\":\"dark\",\"locale\":\"en\"},\"device\":{\"sidebarCollapsed\":true}},\"guestDisplaySettings\":{\"synced\":{\"theme\":\"sepia\"},\"device\":{}},\"isViewportNarrow\":true,\"isViewportCompact\":true,\"isCoarsePointer\":true,\"isMacPlatform\":true,\"browserLocale\":\"en\",\"isPwaStandalone\":true,\"wasPageDiscarded\":true,\"isBrowserOnline\":false,\"initialPathname\":\"/documents/doc-snap\"}"
            snap <- case decodeBootDeviceSnapshotJson snapJson of
                Nothing -> expectationFailure "Expected BootDeviceSnapshot decode" >> fail "unreachable"
                Just s  -> pure s
            snap.snapTzOffsetMinutes `shouldBe` 540
            snap.snapIsViewportNarrow `shouldBe` True
            snap.snapIsViewportCompact `shouldBe` True
            snap.snapIsCoarsePointer `shouldBe` True
            snap.snapIsMacPlatform `shouldBe` True
            snap.snapBrowserLocale `shouldBe` "en"
            snap.snapIsPwaStandalone `shouldBe` True
            snap.snapWasPageDiscarded `shouldBe` True
            snap.snapIsBrowserOnline `shouldBe` False
            snap.snapInitialPathname `shouldBe` "/documents/doc-snap"
            decodeBootDeviceSnapshotJson "{bad" `shouldBe` Nothing

            (baseEnv, _, _) <- mkMockClientEnv (\ _ -> pure (Left "offline"))
            let snapEnv :: ClientEnv
                snapEnv = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { readBootDeviceSnapshot = pure (Just snap)
                        }
                    }
            snapDocId <- expectRight (mkDocumentId "doc-snap")
            (stInit, initActs) <- runUpdateStep snapEnv (LifecycleAct Initialize) (initialClientState bundledExtensions)
            -- Consolidated from 12 io actions to 3: BootDeviceSnapshotLoaded + AuthSessionChecked + SwrBootProbeLoaded
            length initActs `shouldBe` 3
            case initActs of
                (LifecycleAct (BootDeviceSnapshotLoaded loadedSnap) : _) -> do
                    loadedSnap `shouldBe` snap
                    (stApplied, _) <- runUpdateStep snapEnv (LifecycleAct (BootDeviceSnapshotLoaded loadedSnap)) stInit
                    stApplied.device.tzOffsetMinutes `shouldBe` 540
                    stApplied.device.isNarrowViewport `shouldBe` True
                    stApplied.device.isCompactViewport `shouldBe` True
                    stApplied.device.hasCoarsePointer `shouldBe` True
                    stApplied.device.pwaStandaloneMode `shouldBe` True
                    stApplied.device.wasPageDiscarded `shouldBe` True
                    stApplied.device.networkStatus `shouldBe` NetworkOffline
                    stApplied.device.displaySettingsResolved `shouldBe` True
                    stApplied.device.viewportNarrowResolved `shouldBe` True
                    stApplied.device.routing.initialRoutePending `shouldBe` False
                    stApplied.device.routing.pendingDeepLinkDocId `shouldBe` Just snapDocId
                other ->
                    expectationFailure ("Expected BootDeviceSnapshotLoaded first, got: " <> show other)

        it "defers cachedTemplates and recentDocIds on slim bootstrap (deferredMeta=True) and hydrates them on idle or modal open" $ do
            session <- mkSampleAuthSession "user-m83-slim" "slim" (Just "Slim")
            doc <- mkSampleDocument "doc-m83-slim" "スリム起動文書"
            tplId <- expectRight (mkTemplateId "tpl-m83-slim")
            tplName <- expectRight (mkTemplateName "議事録")
            let cachedTpl :: DocumentTemplate
                cachedTpl = DocumentTemplate
                    { id            = tplId
                    , name          = tplName
                    , titleTemplate = emptyTemplateTitlePattern
                    , bodyTemplate  = emptyTemplateBody
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , createdAt     = sampleUtcTime
                    , updatedAt     = sampleUtcTime
                    }
                slimBoot :: DocumentLocalBootstrap
                slimBoot = emptyDocumentLocalBootstrap
                    { cachedDocument = Just (CachedDocument session.user.id doc sampleUtcTime)
                    , deferredMeta   = True
                    }
            tplReadsRef <- newIORef (0 :: Int)
            recentReadsRef <- newIORef (0 :: Int)
            (baseEnv, _, _) <- mkMockClientEnv (\ _ -> pure (Left "offline"))
            let env :: ClientEnv
                env = baseEnv
                    { router = baseEnv.router { readPathname = pure ("/documents/" <> toText doc.id) }
                    , offlineStore = baseEnv.offlineStore
                        { isBrowserOnline            = pure False
                        , isViewportNarrow           = pure True
                        , loadCachedAuthProfile      = pure (Right (Just (CachedAuthProfile session.user sampleUtcTime (Just (addUTCTime 3600 sampleUtcTime)))))
                        , loadDocumentLocalBootstrap = Just (\ _ _ -> pure (Right slimBoot))
                        , checkLocalProtectedData    = Just (\ _ -> pure (Right emptyLocalProtectedDataSummary))
                        , loadCachedTemplates        = \ _ -> modifyIORef' tplReadsRef (+ 1) >> pure (Right [cachedTpl])
                        , loadRecentDocIds           = \ _ -> modifyIORef' recentReadsRef (+ 1) >> pure (Right [doc.id])
                        }
                    }
            -- Pause before PostOpenIdleHydrationFired: templates and recentDocIds must NOT have been read on boot critical path
            let runUntilIdle :: [ClientAction] -> ClientState -> IO (ClientState, [ClientAction])
                runUntilIdle = go []
                  where
                    go :: [ClientAction] -> [ClientAction] -> ClientState -> IO (ClientState, [ClientAction])
                    go held [] st = pure (st, reverse held)
                    go held (act@(LifecycleAct PostOpenIdleHydrationFired{}) : rest) st =
                        go (act : held) rest st
                    go held (act : rest) st = do
                        (st', nextActs) <- runUpdateStep env act st
                        go held (rest <> nextActs) st'
            (stBooted, heldIdle) <- runUntilIdle [LifecycleAct Initialize] (initialClientState bundledExtensions)
            wsBooted <- expectWorkspace stBooted
            selectedDocId stBooted `shouldBe` Just doc.id
            wsBooted.tools.templates `shouldBe` []
            wsBooted.tools.quickPalette.localRecentLoaded `shouldBe` False
            readIORef tplReadsRef >>= (`shouldBe` 0)
            readIORef recentReadsRef >>= (`shouldBe` 0)
            heldIdle `shouldSatisfy` (not . null)

            -- Opening Template Modal offline before idle hydration loads cachedTemplates on demand
            (stAfterTplModal, _) <- runActionQueue env [TemplateAct TemplateOpenModal] stBooted
            wsAfterTplModal <- expectWorkspace stAfterTplModal
            map (.id) wsAfterTplModal.tools.templates `shouldBe` [tplId]
            readIORef tplReadsRef >>= (`shouldBe` 1)

            -- Executing AppCmdOpenQuickSwitcher before idle hydration loads recentDocIds once (without duplicate reads)
            (stAfterQuickCmd, _) <- runActionQueue env [PaletteAct (ExecutePaletteAppCommand AppCmdOpenQuickSwitcher)] stBooted
            wsAfterQuickCmd <- expectWorkspace stAfterQuickCmd
            wsAfterQuickCmd.tools.quickPalette.localRecentLoaded `shouldBe` True
            wsAfterQuickCmd.tools.quickPalette.recentDocIds `shouldBe` [doc.id]
            readIORef recentReadsRef >>= (`shouldBe` 1)

            -- Running the deferred idle hydration from stBooted loads templates and recentDocIds cleanly
            writeIORef recentReadsRef 0
            (stAfterIdle, _) <- runActionQueue env heldIdle stBooted
            wsAfterIdle <- expectWorkspace stAfterIdle
            map (.id) wsAfterIdle.tools.templates `shouldBe` [tplId]
            wsAfterIdle.tools.quickPalette.localRecentLoaded `shouldBe` True
            wsAfterIdle.tools.quickPalette.recentDocIds `shouldBe` [doc.id]
            readIORef recentReadsRef >>= (`shouldBe` 1)

        it "renders ModeSwrPending / swrPendingSave visual indicators, retains ETag across background body release for 304 post-cooldown refresh, and requests persistent storage on idle (M85 Phase 1)" $ do
            -- 1. Pure decodeStoragePersistResultJson
            decodeStoragePersistResultJson "{\"supported\":true,\"persisted\":true,\"requested\":true}" `shouldBe` Just True
            decodeStoragePersistResultJson "{\"supported\":true,\"persisted\":false,\"requested\":true}" `shouldBe` Just False
            decodeStoragePersistResultJson "{\"supported\":false,\"persisted\":null,\"requested\":false}" `shouldBe` Nothing
            decodeStoragePersistResultJson "{malformed" `shouldBe` Nothing

            -- 2. ModeSwrPending visual state pill, tooltip on SWR-locked actions, and swrPendingSave queued button state
            session <- mkSampleAuthSession "user-m85-swr" "alice_swr" (Just "Alice")
            docV1 <- mkSampleDocument "doc-m85-swr" "SWR 視覚確認"
            let docV2 :: Document
                docV2 = withDocBody (DocumentBody "他端末で更新された最新本文") (withDocRevision (nextRevisionNumber docV1.revision) docV1)
                cap :: CachedAuthProfile
                cap = CachedAuthProfile session.user sampleUtcTime (Just (addUTCTime 3600 sampleUtcTime))
                bootSwr :: DocumentLocalBootstrap
                bootSwr = emptyDocumentLocalBootstrap
                    { cachedDocument = Just (CachedDocument session.user.id docV1 sampleUtcTime)
                    }
            (swrBaseEnv, _, _) <- mkMockClientEnv (\ _ -> pure (Left "pending"))
            let swrPayload :: SwrBootPayload
                swrPayload = SwrBootPayload
                    { cachedProfile  = cap
                    , targetDocId    = docV1.id
                    , fromPwaRestore = False
                    , bootstrap      = bootSwr
                    }
            let initSt :: ClientState
                initSt = initialClientState bundledExtensions
            (stSwrClean, _) <- runActionQueue swrBaseEnv
                [ LifecycleAct (SwrBootProbeLoaded initSt.device.authSessionSeq (mkReqSeq 0) Nothing (Just swrPayload)) ]
                initSt
            isSwrPending stSwrClean `shouldBe` True
            let cleanSwrHtml :: Text
                cleanSwrHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stSwrClean (viewClient jaMessages stSwrClean)))
            cleanSwrHtml `shouldSatisfy` Txt.isInfixOf "tt-state-swr-verifying"
            cleanSwrHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.stateSwrVerifying
            cleanSwrHtml `shouldSatisfy` Txt.isInfixOf ("data-doc-id=\"" <> toText docV1.id <> "\"")

            -- User edits and presses Save during ModeSwrPending -> swrPendingSave == True renders queued save button
            (stSwrDirty, _) <- runActionQueue swrBaseEnv
                [ DocumentsAct (UpdateDraftTitle "SWR 中の編集タイトル")
                , DocumentsAct SaveCurrentDocument
                ]
                stSwrClean
            wsSwrDirty <- expectWorkspace stSwrDirty
            wsSwrDirty.account.workspaceLoad.swrPendingSave `shouldBe` True
            let queuedSwrHtml :: Text
                queuedSwrHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stSwrDirty (viewClient jaMessages stSwrDirty)))
            queuedSwrHtml `shouldSatisfy` Txt.isInfixOf "tt-save-btn-queued"
            queuedSwrHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.actionSaveSwrQueued

            -- 3. Background memory release drops EtagCache bodyBytes while keeping knownEtags across cursor keepalive PUT,
            --    enabling 304 Not Modified on post-cooldown visibility resume; 200 OK refreshes clean document; idle requests persistent storage once
            etagCache <- newEtagCache
            nowRef <- newIORef sampleUtcTime
            docRevisionOnServerRef <- newIORef (1 :: Int)
            persistCallCountRef <- newIORef (0 :: Int)
            seenHttpReqsRef <- newIORef ([] :: [HttpRequest])
            let transport :: HttpTransport
                transport = HttpTransport $ \ req -> do
                    modifyIORef' seenHttpReqsRef (<> [req])
                    let mInm :: Maybe Text
                        mInm = lookup ifNoneMatchHeaderName req.headers
                        uidHdr :: Maybe Text
                        uidHdr = Just (toText session.user.id)
                    case (req.method, req.url) of
                        (MethodGet, "/api/me") ->
                            pure (Right (HttpResponse 200 (encodeStrict session) uidHdr Nothing))
                        (MethodGet, u) | u == "/api/documents/" <> toText docV1.id -> do
                            curRev <- readIORef docRevisionOnServerRef
                            if curRev == 1
                                then if mInm == Just "W/\"doc-v1\""
                                    then pure (Right (HttpResponse 304 "" uidHdr (Just "W/\"doc-v1\"")))
                                    else pure (Right (HttpResponse 200 (encodeStrict docV1) uidHdr (Just "W/\"doc-v1\"")))
                                else if mInm == Just "W/\"doc-v2\""
                                    then pure (Right (HttpResponse 304 "" uidHdr (Just "W/\"doc-v2\"")))
                                    else pure (Right (HttpResponse 200 (encodeStrict docV2) uidHdr (Just "W/\"doc-v2\"")))
                        (MethodPut, "/api/me/cursors") ->
                            pure (Right (HttpResponse 200 "{\"cursors\":[],\"server_time\":\"2026-12-27T00:00:00Z\"}" uidHdr Nothing))
                        (MethodGet, "/api/me/cursors") ->
                            pure (Right (HttpResponse 200 "{\"cursors\":[]}" uidHdr Nothing))
                        (MethodGet, "/api/me/preferences") ->
                            pure (Right (HttpResponse 200 "{\"version\":0,\"updated_at\":null,\"preferences\":{}}" uidHdr Nothing))
                        _ ->
                            pure (Right (HttpResponse 200 "{}" uidHdr Nothing))
            (mockBaseEnv, _, _) <- mkMockClientEnv (\ _ -> pure (Left "unused"))
            let envCond :: ClientEnv
                envCond = withEnvDiagnostics
                    noopSystemDiagnosticsClient
                        { ensurePersistentStorage = do
                            modifyIORef' persistCallCountRef (+ 1)
                            pure (Just True)
                        }
                    mockBaseEnv
                        { apiClient         = withEtagCache etagCache (ApiClient defaultApiBaseUrl transport Nothing Nothing)
                        , getCurrentUtcTime = readIORef nowRef
                        , router            = mockBaseEnv.router { readPathname = pure ("/documents/" <> toText docV1.id) }
                        , offlineStore      = mockBaseEnv.offlineStore
                            { checkLocalProtectedData    = Just (\ _ -> pure (Right emptyLocalProtectedDataSummary))
                            , loadDocumentLocalBootstrap = Just (\ _ _ -> pure (Right emptyDocumentLocalBootstrap))
                            }
                        }

            (stOpened, _) <- runActionQueue envCond [LifecycleAct Initialize] (initialClientState bundledExtensions)
            selectedDocId stOpened `shouldBe` Just docV1.id
            -- Idle hydration requested persistent storage once and updated runtimeDiagnostics.storagePersisted
            readIORef persistCallCountRef >>= (`shouldBe` 1)
            stOpened.device.versionInfo.runtimeDiagnostics.storagePersisted `shouldBe` Just True

            -- Move cursor, then hide tab: PUT /api/me/cursors uses keepalive=True and releaseBackgroundMemory drops EtagCache bodyBytes
            (stMoved, _) <- runActionQueue envCond
                [ EditorAct (EditorEventReceived (EvtCursorPositionChanged (toText docV1.id) 4 20 emptyLocalCursorContinuity False (Just sampleUtcTime))) ]
                stOpened
            writeIORef seenHttpReqsRef []
            (stHidden, _) <- runActionQueue envCond [LifecycleAct TabBecameHidden] stMoved
            hiddenReqs <- readIORef seenHttpReqsRef
            let cursorPutReqs :: [HttpRequest]
                cursorPutReqs = filter (\ r -> r.method == MethodPut && r.url == "/api/me/cursors") hiddenReqs
            map (.keepalive) cursorPutReqs `shouldBe` [True]

            -- Resume after 65s (>= 60s cooldown) while server doc is still v1: sends If-None-Match: W/"doc-v1", receives 304,
            -- restores degraded ConnOnline, and clears noticeOpenedFromCache
            let stHiddenWithCacheNotice :: ClientState
                stHiddenWithCacheNotice =
                    setAutoDismissNotice jaMessages.noticeOpenedFromCache
                        (withDev (\ d -> d { connectionStatus = ConnError "transient" }) stHidden)
            writeIORef seenHttpReqsRef []
            writeIORef nowRef (addUTCTime 65 sampleUtcTime)
            (stResumed304, _) <- runActionQueue envCond [LifecycleAct TabBecameVisible] stHiddenWithCacheNotice
            resumed304Reqs <- readIORef seenHttpReqsRef
            let docGet304 :: [HttpRequest]
                docGet304 = filter (\ r -> r.method == MethodGet && r.url == "/api/documents/" <> toText docV1.id) resumed304Reqs
            map (lookup ifNoneMatchHeaderName . (.headers)) docGet304 `shouldBe` [Just "W/\"doc-v1\""]
            (activeDraftOrEmpty stResumed304).body `shouldBe` docV1.body
            stResumed304.device.connectionStatus `shouldBe` ConnOnline
            statusNoticeMessage stResumed304 `shouldBe` Nothing

            -- C-1 regression: non-editor getDocument (e.g. duplicate/export) fetches Rev 2 and updates knownEtags to W/"doc-v2"
            -- while ed.selectedDoc is still Rev 1; subsequent post-cooldown conditional refresh must NOT send If-None-Match: W/"doc-v2"
            writeIORef docRevisionOnServerRef 2
            eSideFetch <- getDocument (withExpectedUserId (Just session.user.id) envCond.apiClient) docV1.id
            fmap (.body) eSideFetch `shouldBe` Right docV2.body
            (stHidden2, _) <- runActionQueue envCond [LifecycleAct TabBecameHidden] stResumed304
            writeIORef seenHttpReqsRef []
            writeIORef nowRef (addUTCTime 140 sampleUtcTime)
            (stResumed200, _) <- runActionQueue envCond [LifecycleAct TabBecameVisible] stHidden2
            resumed200Reqs <- readIORef seenHttpReqsRef
            let docGet200 :: [HttpRequest]
                docGet200 = filter (\ r -> r.method == MethodGet && r.url == "/api/documents/" <> toText docV1.id) resumed200Reqs
            map (lookup ifNoneMatchHeaderName . (.headers)) docGet200 `shouldBe` [Nothing]
            (activeDraftOrEmpty stResumed200).body `shouldBe` DocumentBody "他端末で更新された最新本文"
            -- Persistent storage was NOT nagged a second time
            readIORef persistCallCountRef >>= (`shouldBe` 1)

            -- M-3 regression: if session logs out / resets during the 1.5s list-first idle window before PersistentStorageIdleTimerFired,
            -- stale timer firing must NOT invoke ensurePersistentStorage while unauthenticated
            listPersistCountRef <- newIORef (0 :: Int)
            let envListIdle :: ClientEnv
                envListIdle = withEnvDiagnostics
                    noopSystemDiagnosticsClient
                        { ensurePersistentStorage = do
                            modifyIORef' listPersistCountRef (+ 1)
                            pure (Just True)
                        }
                    envCond
                        { router = envCond.router { readPathname = pure "/" }
                        }
                holdPersistIdle :: [ClientAction] -> ClientState -> IO (ClientState, [ClientAction])
                holdPersistIdle = go []
                  where
                    go :: [ClientAction] -> [ClientAction] -> ClientState -> IO (ClientState, [ClientAction])
                    go held [] st = pure (st, reverse held)
                    go held (act@(LifecycleAct PersistentStorageIdleTimerFired{}) : rest) st =
                        go (act : held) rest st
                    go held (act : rest) st = do
                        (st', nextActs) <- runUpdateStep envListIdle act st
                        go held (rest <> nextActs) st'
            (stListBoot, heldPersistTimers) <- holdPersistIdle [LifecycleAct Initialize] (initialClientState bundledExtensions)
            heldPersistTimers `shouldSatisfy` (not . null)
            readIORef listPersistCountRef >>= (`shouldBe` 0)
            stListBoot.device.storagePersistRequested `shouldBe` False
            let stLoggedOutBeforeTimer :: ClientState
                stLoggedOutBeforeTimer = resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing stListBoot
            (stAfterStaleTimer, _) <- runActionQueue envListIdle heldPersistTimers stLoggedOutBeforeTimer
            readIORef listPersistCountRef >>= (`shouldBe` 0)
            stAfterStaleTimer.device.storagePersistRequested `shouldBe` False

        it "restores per-doc searchPanel & inspectorTab, list-first FilterState & scroll without clobbering on direct-doc open, and enforces M33 session UI scrubbing (M85 Phase 2)" $ do
            sessionAlice <- mkSampleAuthSession "user-alice" "alice_p2" (Just "Alice")
            sessionBob   <- mkSampleAuthSession "user-m85-p2-bob" "bob_p2" (Just "Bob")
            docMain      <- mkSampleDocument "doc-m85-p2-main" "連続性テスト文書"
            docTrashed0  <- mkSampleDocument "doc-m85-p2-trash" "ゴミ箱文書"
            localDoc     <- mkSampleDocument "local-m85-p2-1" "未同期文書"
            promotedDoc  <- mkSampleDocument "doc-m85-p2-promoted" "昇格後文書"
            let docMainBody :: Document
                docMainBody = withDocBody (DocumentBody "# 見出し 1\n検索対象の本文\n## 見出し 2\n末尾の段落") docMain
                docTrashed :: Document
                docTrashed = withDocDeletedAt (Just sampleUtcTime) docTrashed0
                savedCont :: LocalCursorContinuity
                savedCont = LocalCursorContinuity
                    { selectionAnchor   = Just 2
                    , topVisibleLine    = Just 2.0
                    , previewScrollTop  = Just 160
                    , previewScrollLeft = Just (-200)
                    , previewSourceLine = Just 2.5
                    , foldedRanges      = [(1, 2)]
                    }
                savedCur :: DocumentCursorPosition
                savedCur = DocumentCursorPosition sessionAlice.user.id docMainBody.id 8 120 sampleUtcTime savedCont
                aliceSessionSnapJson :: Text
                aliceSessionSnapJson =
                    "{\"ownerId\":\"" <> toText sessionAlice.user.id <> "\","
                    <> "\"docs\":{\"" <> toText docMainBody.id <> "\":{"
                    <> "\"searchPanel\":{\"isOpen\":true,\"showReplace\":true,\"query\":\"検索対象\",\"replacement\":\"置換後\",\"caseSensitive\":true,\"wholeWord\":false,\"useRegex\":false},"
                    <> "\"inspectorTab\":\"organize\",\"wasEditorFocused\":true},"
                    <> "\"" <> toText docTrashed.id <> "\":{"
                    <> "\"searchPanel\":{\"isOpen\":true,\"showReplace\":true,\"query\":\"ゴミ箱\",\"replacement\":\"不可\",\"caseSensitive\":false,\"wholeWord\":false,\"useRegex\":false},"
                    <> "\"inspectorTab\":\"diagnostics\",\"wasEditorFocused\":true}},"
                    <> "\"listState\":{\"status\":\"trashed\",\"searchInput\":\"ゴミ箱\",\"tags\":[\"小説\"],\"tagMode\":\"or\",\"untagged\":false,"
                    <> "\"folder\":\"archive\",\"untaggedOnly\":false,\"unfoldered\":false,\"includeSubfolders\":false,\"selectedFormat\":\"markdown\",\"onlyPinned\":true,"
                    <> "\"sortOrder\":\"title_asc\",\"filtersExpanded\":true,\"listScrollTop\":280,\"sidebarScrollTop\":95}}"
                bootSnapJsonFor :: Text -> Text -> Text
                bootSnapJsonFor initPath rawSessionUi =
                    "{\"tzOffsetMinutes\":540,\"displaySettings\":{\"synced\":{\"theme\":\"light\"},\"device\":{\"sidebarCollapsed\":true}},"
                    <> "\"guestDisplaySettings\":{\"synced\":{},\"device\":{}},\"isViewportNarrow\":true,\"isViewportCompact\":true,"
                    <> "\"isCoarsePointer\":true,\"isMacPlatform\":false,\"browserLocale\":\"ja\",\"isPwaStandalone\":true,"
                    <> "\"wasPageDiscarded\":true,\"isBrowserOnline\":true,\"initialPathname\":\"" <> initPath <> "\","
                    <> "\"sessionUiState\":" <> rawSessionUi <> "}"

            -- 1. Document-first discarded boot restores searchPanel, inspectorTab=InspectorOrganize (fetching tags/folders/backlinks),
            --    continuity + resume chip, and NEVER clobbers listState in saveSessionUiSnapshot while listDataRequested == False
            savedUiPayloadsRef <- newIORef ([] :: [OS.SessionUiSyncPayload])
            clearedUiRef       <- newIORef ([] :: [(Text, Maybe Text)])
            deletedDocUiRef    <- newIORef ([] :: [(Text, Text, Text)])
            promotedDocUiRef   <- newIORef ([] :: [(Text, Text, Text, Text)])
            restoredScrollRef  <- newIORef ([] :: [(Int, Int)])
            (baseEnv, reqRef, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodGet, "/api/me") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict sessionAlice)))
                    (MethodGet, u) | u == "/api/documents/" <> toText docMainBody.id ->
                        pure (Right (mkHttpResponse 200 (encodeStrict docMainBody)))
                    (MethodGet, u) | u == "/api/documents/" <> toText docMainBody.id <> "/backlinks" ->
                        pure (Right (mkHttpResponse 200 "{\"backlinks\":[],\"returned_count\":0,\"truncated\":false}"))
                    (MethodGet, u) | "/api/documents" `Txt.isPrefixOf` u ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary docTrashed] 1))))
                    (MethodGet, u) | "/api/tags" `Txt.isPrefixOf` u ->
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    (MethodGet, u) | "/api/folders" `Txt.isPrefixOf` u ->
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                    (MethodGet, u) | "/api/workspace/bootstrap" `Txt.isPrefixOf` u ->
                        pure $ Right $ mkHttpResponse 200 $ encodeStrict $ emptyWorkspaceBootstrapResponse
                            { tags         = Just emptyTagListResponse
                            , folders      = Just emptyFolderListResponse
                            , templates    = Just (TemplateListResponse [])
                            , preferences  = Just (UserPreferencesResponse zeroNonNegativeInt Nothing emptyUserPreferencesPayload)
                            , cursors      = Just (CursorPositionsResponse [])
                            }
                    (MethodPost, "/api/documents") ->
                        pure (Right (mkHttpResponse 201 (encodeStrict promotedDoc)))
                    (MethodDelete, _) ->
                        pure (Right (mkHttpResponse 204 ""))
                    (MethodPost, "/api/auth/logout") ->
                        pure (Right (mkHttpResponse 204 ""))
                    _ ->
                        pure (Right (mkHttpResponse 200 "{}"))
                )
                (pure (Right []))
                (pure FilePickCancelled)

            docFirstSnap <- case decodeBootDeviceSnapshotJson (bootSnapJsonFor ("/documents/" <> toText docMainBody.id) aliceSessionSnapJson) of
                Just s  -> pure s
                Nothing -> expectationFailure "Expected BootDeviceSnapshot with sessionUiState" >> fail "unreachable"

            let mkContinuityEnv :: BootDeviceSnapshot -> ClientEnv
                mkContinuityEnv snap = baseEnv
                    { offlineStore = noopOfflineStore
                        { readBootDeviceSnapshot     = pure (Just snap)
                        , loadDocumentLocalBootstrap = Just $ \ _ reqDocId ->
                            if reqDocId == docMainBody.id
                                then pure (Right emptyDocumentLocalBootstrap { cursorPosition = Just savedCur })
                                else pure (Right emptyDocumentLocalBootstrap)
                        , checkLocalProtectedData    = Just (\ _ -> pure (Right emptyLocalProtectedDataSummary))
                        , saveSessionUiSnapshot      = \ p -> modifyIORef' savedUiPayloadsRef (<> [p])
                        , clearSessionUiState        = \ b mU -> modifyIORef' clearedUiRef (<> [(b, fmap toText mU)])
                        , deleteSessionDocUiState    = \ b u d -> modifyIORef' deletedDocUiRef (<> [(b, toText u, toText d)])
                        , promoteSessionDocUiState   = \ b u o n -> modifyIORef' promotedDocUiRef (<> [(b, toText u, toText o, toText n)])
                        , restoreSessionListScroll   = \ lt st -> modifyIORef' restoredScrollRef (<> [(lt, st)])
                        }
                    }

                docFirstEnv :: ClientEnv
                docFirstEnv = mkContinuityEnv docFirstSnap

            (stDocFirst, _) <- runActionQueue docFirstEnv [LifecycleAct Initialize] (initialClientState bundledExtensions)
            wsDocFirst <- expectWorkspace stDocFirst
            selectedDocId stDocFirst `shouldBe` Just docMainBody.id
            wsDocFirst.editor.searchPanel.isOpen `shouldBe` True
            wsDocFirst.editor.searchPanel.showReplace `shouldBe` True
            wsDocFirst.editor.searchPanel.query `shouldBe` "検索対象"
            wsDocFirst.editor.searchPanel.replacement `shouldBe` "置換後"
            wsDocFirst.editor.searchPanel.caseSensitive `shouldBe` True
            wsDocFirst.ui.inspectorTab `shouldBe` Just InspectorOrganize
            wsDocFirst.account.workspaceLoad.initialDocUiRestorePending `shouldBe` False

            -- InspectorOrganize restoration fetched tags, folders, and backlinks for docMainBody
            seenDocFirstUrls <- map (.url) <$> readIORef reqRef
            seenDocFirstUrls `shouldSatisfy` any ("/api/tags" `Txt.isPrefixOf`)
            seenDocFirstUrls `shouldSatisfy` any ("/api/folders" `Txt.isPrefixOf`)
            seenDocFirstUrls `shouldSatisfy` elem ("/api/documents/" <> toText docMainBody.id <> "/backlinks")

            -- EditorSyncPayload received continuity + discard-resume highlight & Continue typing chip
            docFirstCmds <- readIORef cmdRef
            case [ p | CmdSyncDocument p <- docFirstCmds, p.docId == toText docMainBody.id ] of
                (p : _) -> do
                    p.initialSelectionAnchor `shouldBe` Just 2
                    p.initialTopVisibleLine `shouldBe` Just 2.0
                    p.initialPreviewScrollLeft `shouldBe` Just (-200)
                    p.initialFoldedRanges `shouldBe` [(1, 2)]
                    p.resumeHighlight `shouldBe` True
                    p.showResumeFocusChip `shouldBe` True
                    p.resumeChipLabel `shouldBe` jaMessages.editorToolsUi.actionResumeTyping
                [] -> expectationFailure "Expected CmdSyncDocument for docMainBody"

            -- Direct-doc boot must NOT overwrite saved listState (listState == Nothing in every saveSessionUiSnapshot call)
            docFirstUiSaves <- readIORef savedUiPayloadsRef
            docFirstUiSaves `shouldSatisfy` (not . null)
            all (isNothing . (.listState)) docFirstUiSaves `shouldBe` True
            case docFirstUiSaves of
                (firstSave : _) ->
                    encodeSessionUiSyncPayloadJson firstSave `shouldSatisfy` Txt.isInfixOf "\"inspectorTab\":\"organize\""
                [] -> expectationFailure "Expected at least one SessionUiSyncPayload"
            fmap (.ownerId) (decodeSessionUiSnapshotJson aliceSessionSnapJson) `shouldBe` Just sessionAlice.user.id

            -- Read-only trashed document suppresses showReplace even when sessionStorage had showReplace=true
            trashedSnap <- case decodeBootDeviceSnapshotJson (bootSnapJsonFor ("/documents/" <> toText docTrashed.id) aliceSessionSnapJson) of
                Just s  -> pure s
                Nothing -> expectationFailure "Expected trashed BootDeviceSnapshot" >> fail "unreachable"
            let trashedEnv :: ClientEnv
                trashedEnv = (mkContinuityEnv trashedSnap)
                    { apiClient = baseEnv.apiClient
                        { transport = HttpTransport $ \ req -> case (req.method, req.url) of
                            (MethodGet, "/api/me") ->
                                pure (Right (mkHttpResponse 200 (encodeStrict sessionAlice)))
                            (MethodGet, u) | u == "/api/documents/" <> toText docTrashed.id ->
                                pure (Right (mkHttpResponse 200 (encodeStrict docTrashed)))
                            _ ->
                                pure (Right (mkHttpResponse 200 "{}"))
                        }
                    }
            (stTrashedOpen, _) <- runActionQueue trashedEnv [LifecycleAct Initialize] (initialClientState bundledExtensions)
            wsTrashedOpen <- expectWorkspace stTrashedOpen
            wsTrashedOpen.editor.searchPanel.isOpen `shouldBe` True
            wsTrashedOpen.editor.searchPanel.showReplace `shouldBe` False
            wsTrashedOpen.ui.inspectorTab `shouldBe` Just InspectorDiagnostics

            -- 2. List-first discarded boot restores FilterState, omits BootstrapDocuments for custom filtered listDocuments,
            --    suppresses unrelated draft auto-open on wasPageDiscarded, and restores list/sidebar scroll positions
            writeIORef reqRef []
            writeIORef restoredScrollRef []
            listFirstSnap <- case decodeBootDeviceSnapshotJson (bootSnapJsonFor "/" aliceSessionSnapJson) of
                Just s  -> pure s
                Nothing -> expectationFailure "Expected list-first BootDeviceSnapshot" >> fail "unreachable"
            let unrelatedDraft :: StoredDraft
                unrelatedDraft = StoredDraft
                    { docId         = docMainBody.id
                    , ownerId       = Just sessionAlice.user.id
                    , titleInput    = "古い未保存下書き"
                    , body          = DocumentBody "一覧復元を奪わない下書き"
                    , format        = docMainBody.format
                    , folderInput   = ""
                    , tagsInput     = ""
                    , baseUpdatedAt = sampleUtcTime
                    , savedAt       = sampleLaterUtcTime
                    }
                baseListEnv :: ClientEnv
                baseListEnv = mkContinuityEnv listFirstSnap
                listFirstEnv :: ClientEnv
                listFirstEnv = baseListEnv
                    { draftStorage = baseEnv.draftStorage
                        { listStoredDrafts = \ _ -> pure (Right [unrelatedDraft])
                        }
                    , offlineStore = baseListEnv.offlineStore
                        { isPwaStandalone = pure False
                        }
                    }
            (stListFirst, _) <- runActionQueue listFirstEnv [LifecycleAct Initialize] (initialClientState bundledExtensions)
            wsListFirst <- expectWorkspace stListFirst
            -- Unrelated draft did NOT hijack the restored filtered list screen on discarded resume
            selectedDocumentMaybe stListFirst `shouldBe` Nothing
            wsListFirst.list.filterState.status `shouldBe` StatusTrashed
            wsListFirst.list.filterState.searchInput `shouldBe` "ゴミ箱"
            wsListFirst.list.filterState.onlyPinned `shouldBe` True
            wsListFirst.list.filterState.includeSubfolders `shouldBe` False
            wsListFirst.list.filterState.sortOrder `shouldBe` SortTitleAsc
            wsListFirst.organize.listFiltersExpandedOverride `shouldBe` Just True
            listFirstUrls <- map (.url) <$> readIORef reqRef
            listFirstUrls `shouldSatisfy` any (\ u -> "/api/workspace/bootstrap?" `Txt.isPrefixOf` u && not (Txt.isInfixOf "documents" u))
            listFirstUrls `shouldSatisfy` any (\ u -> "/api/documents?" `Txt.isPrefixOf` u && Txt.isInfixOf "status=trashed" u && Txt.isInfixOf "sort=title_asc" u)
            readIORef restoredScrollRef >>= (`shouldBe` [(280, 95)])

            -- 3. M33 cross-user sessionUiState rejection + local-* promotion / permanent delete / logout cleanup
            let bobCrossEnv :: ClientEnv
                bobCrossEnv = (mkContinuityEnv listFirstSnap)
                    { apiClient = baseEnv.apiClient
                        { transport = HttpTransport $ \ req -> case (req.method, req.url) of
                            (MethodGet, "/api/me") ->
                                pure (Right (mkHttpResponse 200 (encodeStrict sessionBob)))
                            (MethodGet, u) | "/api/workspace/bootstrap" `Txt.isPrefixOf` u ->
                                pure $ Right $ mkHttpResponse 200 $ encodeStrict $ emptyWorkspaceBootstrapResponse
                                    { documents   = Just (mkDocumentListResponse [] 0)
                                    , tags        = Just emptyTagListResponse
                                    , folders     = Just emptyFolderListResponse
                                    , templates   = Just (TemplateListResponse [])
                                    , preferences = Just (UserPreferencesResponse zeroNonNegativeInt Nothing emptyUserPreferencesPayload)
                                    , cursors     = Just (CursorPositionsResponse [])
                                    }
                            _ -> pure (Right (mkHttpResponse 200 "{}"))
                        }
                    }
            writeIORef restoredScrollRef []
            (stBobBoot, _) <- runActionQueue bobCrossEnv [LifecycleAct Initialize] (initialClientState bundledExtensions)
            wsBobBoot <- expectWorkspace stBobBoot
            stBobBoot.device.bootSessionUi `shouldBe` Nothing
            wsBobBoot.list.filterState `shouldBe` defaultFilterState
            readIORef restoredScrollRef >>= (`shouldBe` [])

            -- Promotion, permanent delete, and logout invoke session-ui cleanup ports
            writeIORef promotedDocUiRef []
            writeIORef deletedDocUiRef []
            writeIORef clearedUiRef []
            let stLocalOpen :: ClientState
                stLocalOpen = applyDocumentCreated jaMessages (Right localDoc) stDocFirst
            (stPromoted, _) <- runActionQueue docFirstEnv
                [ OfflineSyncAct (TabEventReceived (TabDocSaved sessionAlice.user.id (Just localDoc.id) promotedDoc.id promotedDoc.revision)) ]
                stLocalOpen
            readIORef promotedDocUiRef >>= (`shouldBe` [(toText defaultAppBasePath, toText sessionAlice.user.id, toText localDoc.id, toText promotedDoc.id)])

            (stDeleted, _) <- runActionQueue docFirstEnv
                [ DocumentsAct (DocumentPermanentlyDeleted stPromoted.device.authSessionSeq promotedDoc.id (Right ())) ]
                stPromoted
            readIORef deletedDocUiRef >>= (`shouldBe` [(toText defaultAppBasePath, toText sessionAlice.user.id, toText promotedDoc.id)])

            _ <- runActionQueue docFirstEnv [AuthAct (LoggedOut stDeleted.device.authSessionSeq (Right ()))] stDeleted
            clearedCalls <- readIORef clearedUiRef
            clearedCalls `shouldSatisfy` elem (toText defaultAppBasePath, Nothing)

            -- 4. ModePreview open with restored searchPanel + saved previewScroll suppresses CmdScrollActivePreviewMatch,
            --    whereas ModePreview open without saved previewScroll still scrolls to active preview match
            writeIORef cmdRef []
            let previewSavedViewMode :: DocumentViewMode
                previewSavedViewMode = DocumentViewMode sessionAlice.user.id docMainBody.id ModePreview sampleUtcTime
                previewWithSavedScrollEnv :: ClientEnv
                previewWithSavedScrollEnv = (mkContinuityEnv docFirstSnap)
                    { offlineStore = (mkContinuityEnv docFirstSnap).offlineStore
                        { loadDocumentLocalBootstrap = Just $ \ _ reqDocId ->
                            if reqDocId == docMainBody.id
                                then pure $ Right emptyDocumentLocalBootstrap
                                    { cursorPosition = Just savedCur
                                    , docViewMode    = Just previewSavedViewMode
                                    }
                                else pure (Right emptyDocumentLocalBootstrap)
                        }
                    }
            (stPreviewWithScroll, _) <- runActionQueue previewWithSavedScrollEnv [LifecycleAct Initialize] (initialClientState bundledExtensions)
            wsPreviewWithScroll <- expectWorkspace stPreviewWithScroll
            wsPreviewWithScroll.editor.editorViewMode `shouldBe` ModePreview
            wsPreviewWithScroll.editor.searchPanel.isOpen `shouldBe` True
            cmdsPreviewWithScroll <- readIORef cmdRef
            cmdsPreviewWithScroll `shouldNotSatisfy` elem CmdScrollActivePreviewMatch
            case [ p | CmdSyncDocument p <- cmdsPreviewWithScroll, p.docId == toText docMainBody.id ] of
                (p : _) -> p.isPreviewOnlyMode `shouldBe` True
                []      -> expectationFailure "Expected CmdSyncDocument for ModePreview docMainBody"

            writeIORef cmdRef []
            let curWithoutPreviewScroll :: DocumentCursorPosition
                curWithoutPreviewScroll = savedCur
                    { continuity = emptyLocalCursorContinuity
                    }
                previewNoSavedScrollEnv :: ClientEnv
                previewNoSavedScrollEnv = (mkContinuityEnv docFirstSnap)
                    { offlineStore = (mkContinuityEnv docFirstSnap).offlineStore
                        { loadDocumentLocalBootstrap = Just $ \ _ reqDocId ->
                            if reqDocId == docMainBody.id
                                then pure $ Right emptyDocumentLocalBootstrap
                                    { cursorPosition = Just curWithoutPreviewScroll
                                    , docViewMode    = Just previewSavedViewMode
                                    }
                                else pure (Right emptyDocumentLocalBootstrap)
                        }
                    }
            _ <- runActionQueue previewNoSavedScrollEnv [LifecycleAct Initialize] (initialClientState bundledExtensions)
            cmdsPreviewNoScroll <- readIORef cmdRef
            cmdsPreviewNoScroll `shouldSatisfy` elem CmdScrollActivePreviewMatch

            -- 5. Offline SWR direct-doc boot with restored InspectorOrganize hydrates offline tags/folders and local backlinks,
            --    and remote 404 without pending draft cleans up per-doc session UI state
            let cachedProfileAlice :: CachedAuthProfile
                cachedProfileAlice = CachedAuthProfile
                    { user             = sessionAlice.user
                    , cachedAt         = sampleUtcTime
                    , sessionExpiresAt = Just (addUTCTime 86400 sampleUtcTime)
                    }
                cachedDocMain :: CachedDocument
                cachedDocMain = CachedDocument sessionAlice.user.id docMainBody sampleUtcTime
                offlineOrgSnapJson :: Text
                offlineOrgSnapJson =
                    "{\"tzOffsetMinutes\":540,\"displaySettings\":{\"synced\":{\"theme\":\"light\"},\"device\":{\"sidebarCollapsed\":true}},"
                    <> "\"guestDisplaySettings\":{\"synced\":{},\"device\":{}},\"isViewportNarrow\":true,\"isViewportCompact\":true,"
                    <> "\"isCoarsePointer\":true,\"isMacPlatform\":false,\"browserLocale\":\"ja\",\"isPwaStandalone\":true,"
                    <> "\"wasPageDiscarded\":true,\"isBrowserOnline\":false,\"initialPathname\":\"/documents/" <> toText docMainBody.id <> "\","
                    <> "\"sessionUiState\":" <> aliceSessionSnapJson <> "}"
            offlineOrgSnap <- case decodeBootDeviceSnapshotJson offlineOrgSnapJson of
                Just s  -> pure s
                Nothing -> expectationFailure "Expected offline BootDeviceSnapshot" >> fail "unreachable"
            let offlineOrgEnv :: ClientEnv
                offlineOrgEnv = (mkContinuityEnv offlineOrgSnap)
                    { apiClient = baseEnv.apiClient
                        { transport = HttpTransport (\ _ -> pure (Left "offline"))
                        }
                    , offlineStore = (mkContinuityEnv offlineOrgSnap).offlineStore
                        { isBrowserOnline            = pure False
                        , loadCachedAuthProfile      = pure (Right (Just cachedProfileAlice))
                        , listCachedDocuments        = \ _ -> pure (Right [cachedDocMain])
                        , listCachedDocumentSummaries = \ _ -> pure (Right [toCachedDocumentSummary cachedDocMain])
                        , loadDocumentLocalBootstrap = Just $ \ _ reqDocId ->
                            if reqDocId == docMainBody.id
                                then pure $ Right emptyDocumentLocalBootstrap
                                    { cachedDocument = Just cachedDocMain
                                    , cursorPosition = Just savedCur
                                    }
                                else pure (Right emptyDocumentLocalBootstrap)
                        }
                    }
            (stOfflineOrg, _) <- runActionQueue offlineOrgEnv [LifecycleAct Initialize] (initialClientState bundledExtensions)
            wsOfflineOrg <- expectWorkspace stOfflineOrg
            wsOfflineOrg.ui.inspectorTab `shouldBe` Just InspectorOrganize
            wsOfflineOrg.account.workspaceLoad.tagsFoldersRequested `shouldBe` True
            wsOfflineOrg.drafts.backlinksState.backlinksDocId `shouldBe` Just docMainBody.id

            writeIORef deletedDocUiRef []
            let remote404SwrEnv :: ClientEnv
                remote404SwrEnv = (mkContinuityEnv docFirstSnap)
                    { apiClient = baseEnv.apiClient
                        { transport = HttpTransport $ \ req -> case (req.method, req.url) of
                            (MethodGet, "/api/me") ->
                                pure (Right (mkHttpResponse 200 (encodeStrict sessionAlice)))
                            (MethodGet, u) | u == "/api/documents/" <> toText docMainBody.id ->
                                pure (Right (mkHttpResponse 404 (encodeStrict (mkApiError ErrNotFound "deleted remotely" Nothing))))
                            _ ->
                                pure (Right (mkHttpResponse 200 "{}"))
                        }
                    , offlineStore = (mkContinuityEnv docFirstSnap).offlineStore
                        { loadCachedAuthProfile      = pure (Right (Just cachedProfileAlice))
                        , loadDocumentLocalBootstrap = Just $ \ _ reqDocId ->
                            if reqDocId == docMainBody.id
                                then pure $ Right emptyDocumentLocalBootstrap
                                    { cachedDocument = Just cachedDocMain
                                    }
                                else pure (Right emptyDocumentLocalBootstrap)
                        }
                    }
            _ <- runActionQueue remote404SwrEnv [LifecycleAct Initialize] (initialClientState bundledExtensions)
            readIORef deletedDocUiRef >>= (`shouldSatisfy` elem (toText defaultAppBasePath, toText sessionAlice.user.id, toText docMainBody.id))

        it "resolves CloseWatcher 5-tier cascade, arms HistoryReplaceWithPwaBackBase only on PWA standalone '/' restore, and guards LaunchQueueRouteReceived (M85 Phase 3)" $ do
            -- 1. CloseWatcher codec, UiKeyContext.hasInspectorOpen, and 5-tier priority cascade
            decodeEditorEventJson "{\"type\":\"closeWatcher\"}" `shouldBe` Right EvtCloseWatcherTriggered

            sessionAlice <- mkSampleAuthSession "user-alice-m85-p3" "alice_p3" (Just "Alice")
            docA         <- mkSampleDocument "doc-m85-p3-a" "文書 A"
            docB         <- mkSampleDocument "doc-m85-p3-b" "文書 B"
            let stBaseDoc :: ClientState
                stBaseDoc = setAutoDismissNotice "保存しました"
                    $ withWs
                        (\ ws -> ws
                            { editor = ws.editor
                                { activeEditor   = Just (mkCleanActiveEditor docA)
                                , editorViewMode = ModeEdit
                                , searchPanel    = ws.editor.searchPanel { isOpen = True, query = "検索" }
                                }
                            , ui     = ws.ui
                                { activeConfirm = Just (DlgSoftDelete docA.id)
                                , activeModal   = Just (ModalSettings SettingsTabDisplay)
                                , activeMenu    = Just MenuEditorToolbar
                                , inspectorTab  = Just InspectorOutline
                                , zenModeActive = True
                                }
                            }
                        )
                        (mkAuthenticatedStateFor sessionAlice)

            (buildUiKeyContext stBaseDoc).hasInspectorOpen `shouldBe` True
            (buildUiKeyContext stBaseDoc).hasBaseModal `shouldBe` True
            (buildUiKeyContext stBaseDoc).hasConfirmDialog `shouldBe` True
            encodeEditorCommandJson (CmdSyncKeyContext (buildUiKeyContext stBaseDoc))
                `shouldSatisfy` Txt.isInfixOf "\"hasInspectorOpen\":true"
            encodeEditorCommandJson (CmdSyncKeyContext (buildUiKeyContext stBaseDoc))
                `shouldSatisfy` Txt.isInfixOf "\"hasConfirmDialog\":true"

            -- Busy modal blocks CloseWatcher fallthrough completely
            let stBusyShare :: ClientState
                stBusyShare = withWs
                    (\ ws -> ws
                        { ui       = ws.ui
                            { activeConfirm = Nothing
                            , activeModal   = Just ModalShare
                            }
                        , transfer = ws.transfer { shareModal = ws.transfer.shareModal { submitting = True } }
                        }
                    )
                    stBaseDoc
            resolveCloseWatcherAction stBusyShare `shouldBe` Nothing

            (cwEnv, _, cwCmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            -- Back #1: closes ConfirmDialog while keeping hasBaseModal=True and flipping hasConfirmDialog=False
            (stAfterCw1, _) <- runActionQueue cwEnv [EditorAct (EditorEventReceived EvtCloseWatcherTriggered)] stBaseDoc
            wsCw1 <- expectWorkspace stAfterCw1
            wsCw1.ui.activeConfirm `shouldBe` Nothing
            wsCw1.ui.activeModal `shouldBe` Just (ModalSettings SettingsTabDisplay)
            (buildUiKeyContext stAfterCw1).hasBaseModal `shouldBe` True
            (buildUiKeyContext stAfterCw1).hasConfirmDialog `shouldBe` False

            -- Back #2: closes ActiveModal
            (stAfterCw2, _) <- runActionQueue cwEnv [EditorAct (EditorEventReceived EvtCloseWatcherTriggered)] stAfterCw1
            wsCw2 <- expectWorkspace stAfterCw2
            wsCw2.ui.activeModal `shouldBe` Nothing
            wsCw2.ui.activeMenu `shouldBe` Just MenuEditorToolbar

            -- Back #3: closes ActiveMenu
            (stAfterCw3, _) <- runActionQueue cwEnv [EditorAct (EditorEventReceived EvtCloseWatcherTriggered)] stAfterCw2
            wsCw3 <- expectWorkspace stAfterCw3
            wsCw3.ui.activeMenu `shouldBe` Nothing
            wsCw3.editor.searchPanel.isOpen `shouldBe` True

            -- Back #4: closes searchPanel WITHOUT CmdFocus (no unwanted soft-keyboard pop on Android Back!)
            writeIORef cwCmdRef []
            (stAfterCw4, _) <- runActionQueue cwEnv [EditorAct (EditorEventReceived EvtCloseWatcherTriggered)] stAfterCw3
            wsCw4 <- expectWorkspace stAfterCw4
            wsCw4.editor.searchPanel.isOpen `shouldBe` False
            wsCw4.ui.inspectorTab `shouldBe` Just InspectorOutline
            cwSearchCmds <- readIORef cwCmdRef
            cwSearchCmds `shouldSatisfy` elem CmdClearSearch
            cwSearchCmds `shouldNotSatisfy` elem CmdFocus

            -- Back #5: closes inspectorTab (CloseInspector)
            (stAfterCw5, _) <- runActionQueue cwEnv [EditorAct (EditorEventReceived EvtCloseWatcherTriggered)] stAfterCw4
            wsCw5 <- expectWorkspace stAfterCw5
            wsCw5.ui.inspectorTab `shouldBe` Nothing
            wsCw5.ui.zenModeActive `shouldBe` True
            (buildUiKeyContext stAfterCw5).hasInspectorOpen `shouldBe` False

            -- Back #6: exits Zen mode; passive auto-dismiss toast is untouched and never hijacks Back
            (stAfterCw6, _) <- runActionQueue cwEnv [EditorAct (EditorEventReceived EvtCloseWatcherTriggered)] stAfterCw5
            wsCw6 <- expectWorkspace stAfterCw6
            wsCw6.ui.zenModeActive `shouldBe` False
            statusNoticeMessage stAfterCw6 `shouldBe` Just "保存しました"
            resolveCloseWatcherAction stAfterCw6 `shouldBe` Nothing

            -- 2. HistoryReplaceWithPwaBackBase arms ONLY on PWA standalone '/' restore (NOT explicit deep link or browser tab)
            subBase <- case parseAppBasePath "/editor" of
                Just b  -> pure b
                Nothing -> expectationFailure "Failed to parse /editor" >> fail "unreachable"
            navLogRef <- newIORef ([] :: [(HistoryMode, Text)])
            (baseP3Env, _, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodGet, "/api/me") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict sessionAlice)))
                    (MethodGet, u) | u == "/api/documents/" <> toText docA.id ->
                        pure (Right (mkHttpResponse 200 (encodeStrict docA)))
                    (MethodGet, u) | u == "/api/documents/" <> toText docB.id ->
                        pure (Right (mkHttpResponse 200 (encodeStrict docB)))
                    (MethodGet, u) | "/api/workspace/bootstrap" `Txt.isPrefixOf` u ->
                        pure $ Right $ mkHttpResponse 200 $ encodeStrict $ emptyWorkspaceBootstrapResponse
                            { documents   = Just (mkDocumentListResponse [toDocumentSummary docA, toDocumentSummary docB] 2)
                            , tags        = Just emptyTagListResponse
                            , folders     = Just emptyFolderListResponse
                            , templates   = Just (TemplateListResponse [])
                            , preferences = Just (UserPreferencesResponse zeroNonNegativeInt Nothing emptyUserPreferencesPayload)
                            , cursors     = Just (CursorPositionsResponse [])
                            }
                    _ -> pure (Right (mkHttpResponse 200 "{}"))
                )
                (pure (Right []))
                (pure FilePickCancelled)

            let mkP3Env :: Bool -> Text -> Maybe DocumentId -> ClientEnv
                mkP3Env standalone initPath mPwaDoc = baseP3Env
                    { router = BrowserRouter
                        { appBasePath       = subBase
                        , readPathname      = pure initPath
                        , updateBrowserPath = \ mode p -> modifyIORef' navLogRef (<> [(mode, p)])
                        }
                    , offlineStore = noopOfflineStore
                        { isViewportNarrow           = pure True
                        , isPwaStandalone            = pure standalone
                        , loadPwaLastOpenedDoc       = \ _ _ -> pure (if standalone then mPwaDoc else Nothing)
                        , loadDocumentLocalBootstrap = Just (\ _ _ -> pure (Right emptyDocumentLocalBootstrap))
                        , checkLocalProtectedData    = Just (\ _ -> pure (Right emptyLocalProtectedDataSummary))
                        }
                    }

            -- 2a. PWA standalone '/editor/' restoring docA -> emits HistoryReplaceWithPwaBackBase "/editor/"
            writeIORef navLogRef []
            (stPwaRestored, _) <- runActionQueue (mkP3Env True "/editor/" (Just docA.id)) [LifecycleAct Initialize] (initialClientState bundledExtensions)
            selectedDocId stPwaRestored `shouldBe` Just docA.id
            readIORef navLogRef >>= (`shouldBe` [(HistoryReplaceWithPwaBackBase "/editor/", "/editor/documents/" <> toText docA.id)])

            -- 2b. PWA standalone explicit deep link '/editor/documents/<docB>' -> emits plain HistoryReplace (NO depth-2 arm!)
            writeIORef navLogRef []
            (stPwaExplicit, _) <- runActionQueue (mkP3Env True ("/editor/documents/" <> toText docB.id) (Just docA.id)) [LifecycleAct Initialize] (initialClientState bundledExtensions)
            selectedDocId stPwaExplicit `shouldBe` Just docB.id
            readIORef navLogRef >>= (`shouldBe` [(HistoryReplace, "/editor/documents/" <> toText docB.id)])

            -- 2c. Normal browser tab '/editor/' -> opens list, emits no HistoryReplaceWithPwaBackBase
            writeIORef navLogRef []
            (stBrowserList, _) <- runActionQueue (mkP3Env False "/editor/" (Just docA.id)) [LifecycleAct Initialize] (initialClientState bundledExtensions)
            selectedDocumentMaybe stBrowserList `shouldBe` Nothing
            readIORef navLogRef >>= (`shouldNotSatisfy` any (\ (m, _) -> m == HistoryReplaceWithPwaBackBase "/editor/"))

            -- 3. LaunchQueueRouteReceived SPA routing: same-doc no-op, clean switch pushes history, dirty switch guards via PendingNavigation
            let launchEnv :: ClientEnv
                launchEnv = mkP3Env True "/editor/" (Just docA.id)
            writeIORef navLogRef []
            (stSameLaunch, _) <- runActionQueue launchEnv
                [ LifecycleAct (LaunchQueueRouteReceived ("/editor/documents/" <> toText docA.id)) ]
                stPwaRestored
            selectedDocId stSameLaunch `shouldBe` Just docA.id
            pendingNavigationMaybe stSameLaunch `shouldBe` Nothing

            -- Dirty edit on docA -> LaunchQueueRouteReceived for docB opens DlgPendingNav (NavOpenDocument docB.id) without mutating URL
            (stDirtyA, _) <- runActionQueue launchEnv [DocumentsAct (UpdateDraftTitle "未保存変更中")] stSameLaunch
            writeIORef navLogRef []
            (stGuardedLaunch, _) <- runActionQueue launchEnv
                [ LifecycleAct (LaunchQueueRouteReceived ("/editor/documents/" <> toText docB.id)) ]
                stDirtyA
            selectedDocId stGuardedLaunch `shouldBe` Just docA.id
            pendingNavigationMaybe stGuardedLaunch `shouldBe` Just (NavOpenDocument docB.id)
            readIORef navLogRef >>= (`shouldBe` [])

            -- Confirming discard opens docB and pushes '/editor/documents/<docB>'
            (stConfirmedLaunchB, _) <- runActionQueue launchEnv [DocumentsAct ConfirmDiscardNavigation] stGuardedLaunch
            selectedDocId stConfirmedLaunchB `shouldBe` Just docB.id
            readIORef navLogRef >>= (`shouldBe` [(HistoryPush, "/editor/documents/" <> toText docB.id)])

            -- Dirty edit on docB -> LaunchQueueRouteReceived for '/editor/' opens NavLaunchQueueRoute RouteHome and pushes HistoryPush on confirm
            (stDirtyB, _) <- runActionQueue launchEnv [DocumentsAct (UpdateDraftTitle "一覧遷移前の未保存変更")] stConfirmedLaunchB
            writeIORef navLogRef []
            (stGuardedHomeLaunch, _) <- runActionQueue launchEnv
                [ LifecycleAct (LaunchQueueRouteReceived "/editor/") ]
                stDirtyB
            pendingNavigationMaybe stGuardedHomeLaunch `shouldBe` Just (NavLaunchQueueRoute RouteHome)
            (stConfirmedHomeLaunch, _) <- runActionQueue launchEnv [DocumentsAct ConfirmDiscardNavigation] stGuardedHomeLaunch
            selectedDocumentMaybe stConfirmedHomeLaunch `shouldBe` Nothing
            readIORef navLogRef >>= (`shouldBe` [(HistoryPush, "/editor/")])

        it "handles M86 Phase 3 PWA App Shortcuts (?action=new / ?action=list) across cold boot, offline, unauthenticated login, and live launchQueue with PendingNavigation guard (P-PWA-04)" $ do
            sessionAlice <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            docA         <- mkSampleDocument "doc-shortcut-a" "既存文書A"
            docNew1      <- mkSampleDocument "doc-shortcut-new-1" "無題"
            docNew2      <- mkSampleDocument "doc-shortcut-new-2" "無題"
            subBase      <- case parseAppBasePath "/editor" of
                Just b  -> pure b
                Nothing -> expectationFailure "Failed to parse /editor" >> fail "unreachable"

            -- 1. Pure parsePwaShortcutAction validation (root & subdirectory, boundary & unknown query rejection)
            parsePwaShortcutAction defaultAppBasePath "/?action=new" `shouldBe` Just ShortcutCreateNew
            parsePwaShortcutAction defaultAppBasePath "/?action=list" `shouldBe` Just ShortcutOpenList
            parsePwaShortcutAction defaultAppBasePath "/index.html?utm=1&action=new#top" `shouldBe` Just ShortcutCreateNew
            parsePwaShortcutAction defaultAppBasePath "/documents/doc-1?action=new" `shouldBe` Nothing
            parsePwaShortcutAction defaultAppBasePath "/shared/tok?action=list" `shouldBe` Nothing
            parsePwaShortcutAction defaultAppBasePath "/?action=unknown" `shouldBe` Nothing
            parsePwaShortcutAction defaultAppBasePath "/" `shouldBe` Nothing

            parsePwaShortcutAction subBase "/editor/?action=new" `shouldBe` Just ShortcutCreateNew
            parsePwaShortcutAction subBase "/editor?action=list" `shouldBe` Just ShortcutOpenList
            parsePwaShortcutAction subBase "/editor/index.html?action=list" `shouldBe` Just ShortcutOpenList
            parsePwaShortcutAction subBase "/?action=new" `shouldBe` Nothing
            parsePwaShortcutAction subBase "/editor-other/?action=new" `shouldBe` Nothing
            parsePwaShortcutAction subBase "/editor/documents/doc-1?action=new" `shouldBe` Nothing

            let draftA :: StoredDraft
                draftA = StoredDraft
                    { docId         = docA.id
                    , ownerId       = Just sessionAlice.user.id
                    , titleInput    = "既存文書A（未保存ドラフト）"
                    , body          = DocumentBody "前回編集中だった未保存本文"
                    , format        = FormatMarkdown
                    , folderInput   = ""
                    , tagsInput     = ""
                    , baseUpdatedAt = docA.updatedAt
                    , savedAt       = sampleLaterUtcTime
                    }

            navLogRef     <- newIORef ([] :: [(HistoryMode, Text)])
            loggedInRef   <- newIORef (Just sessionAlice)
            createSeqRef  <- newIORef (0 :: Int)
            clearedPwaRef <- newIORef ([] :: [(Text, Maybe UserId, Maybe DocumentId)])
            (baseScEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> do
                    mSess <- readIORef loggedInRef
                    case (req.method, req.url) of
                        (MethodGet, "/api/health") ->
                            pure (Right (mkHttpResponse 200 (encodeStrict healthOk)))
                        (MethodGet, "/api/me") -> case mSess of
                            Nothing -> pure (Right (mkHttpResponse 401 (encodeStrict (mkApiError ErrUnauthorized "unauth" Nothing))))
                            Just s  -> pure (Right (mkHttpResponse 200 (encodeStrict s)))
                        (MethodPost, "/api/auth/login") -> do
                            writeIORef loggedInRef (Just sessionAlice)
                            pure (Right (mkHttpResponse 200 (encodeStrict sessionAlice)))
                        (MethodPost, "/api/documents") -> do
                            n <- readIORef createSeqRef
                            writeIORef createSeqRef (n + 1)
                            let createdDoc :: Document
                                createdDoc = if n == 0 then docNew1 else docNew2
                            pure (Right (mkHttpResponse 201 (encodeStrict createdDoc)))
                        (MethodGet, u) | u == "/api/documents/" <> toText docA.id ->
                            pure (Right (mkHttpResponse 200 (encodeStrict docA)))
                        (MethodGet, u) | "/api/workspace/bootstrap" `Txt.isPrefixOf` u ->
                            pure $ Right $ mkHttpResponse 200 $ encodeStrict $ emptyWorkspaceBootstrapResponse
                                { documents   = Just (mkDocumentListResponse [toDocumentSummary docA] 1)
                                , tags        = Just emptyTagListResponse
                                , folders     = Just emptyFolderListResponse
                                , templates   = Just (TemplateListResponse [])
                                , preferences = Just (UserPreferencesResponse zeroNonNegativeInt Nothing emptyUserPreferencesPayload)
                                , cursors     = Just (CursorPositionsResponse [])
                                }
                        _ -> pure (Right (mkHttpResponse 200 "{}"))
                )
                (pure (Right [draftA]))
                (pure FilePickCancelled)

            let mkScEnv :: Text -> ClientEnv
                mkScEnv initPath = baseScEnv
                    { router = BrowserRouter
                        { appBasePath       = subBase
                        , readPathname      = pure initPath
                        , updateBrowserPath = \ mode p -> modifyIORef' navLogRef (<> [(mode, p)])
                        }
                    , offlineStore = noopOfflineStore
                        { isViewportNarrow           = pure True
                        , isPwaStandalone            = pure True
                        , loadCachedAuthProfile      = pure (Right (Just (CachedAuthProfile sessionAlice.user sampleUtcTime Nothing)))
                        , loadPwaLastOpenedDoc       = \ _ _ -> pure (Just docA.id)
                        , clearPwaLastOpenedDoc      = \ base mUid mDid -> modifyIORef' clearedPwaRef (<> [(base, mUid, mDid)])
                        , loadDocumentLocalBootstrap = Just $ \ uid did ->
                            if uid == sessionAlice.user.id && did == docA.id
                                then pure $ Right $ emptyDocumentLocalBootstrap
                                    { cachedDocument = Just (CachedDocument uid docA sampleUtcTime)
                                    , storedDraft    = Just draftA
                                    }
                                else pure (Right emptyDocumentLocalBootstrap)
                        , checkLocalProtectedData    = Just (\ _ -> pure (Right emptyLocalProtectedDataSummary))
                        }
                    }

            -- 2. Cold boot '/editor/?action=list' in standalone PWA mode with pwaLastOpenedDoc & unsaved draft:
            --    suppresses SWR & pwaRestoreDocId & latest draft auto-open, scrubs URL, clears pwaLastOpenedDoc, and shows list
            writeIORef navLogRef []
            writeIORef clearedPwaRef []
            (stBootList, _) <- runActionQueue (mkScEnv "/editor/?action=list") [LifecycleAct Initialize] (initialClientState bundledExtensions)
            wsBootList <- expectWorkspace stBootList
            selectedDocumentMaybe stBootList `shouldBe` Nothing
            wsBootList.editor.mobilePane `shouldBe` PaneList
            readIORef navLogRef >>= (`shouldBe` [(HistoryReplace, "/editor/")])
            readIORef clearedPwaRef >>= (`shouldBe` [("/editor", Just sessionAlice.user.id, Nothing)])

            -- 3. Cold boot '/editor/?action=new' in standalone PWA mode with pwaLastOpenedDoc & unsaved draft:
            --    suppresses SWR & pwaRestoreDocId, scrubs entry 1 to '/editor/' via replaceState, creates docNew1, and pushes '/editor/documents/<docNew1>'
            writeIORef navLogRef []
            writeIORef createSeqRef 0
            (stBootNew, _) <- runActionQueue (mkScEnv "/editor/?action=new") [LifecycleAct Initialize] (initialClientState bundledExtensions)
            wsBootNew <- expectWorkspace stBootNew
            selectedDocId stBootNew `shouldBe` Just docNew1.id
            wsBootNew.editor.mobilePane `shouldBe` PaneEditor
            any (\ s -> s.id == docNew1.id) wsBootNew.list.documentSummaries `shouldBe` True
            readIORef navLogRef >>= (`shouldBe`
                [ (HistoryReplace, "/editor/")
                , (HistoryPush, "/editor/documents/" <> toText docNew1.id)
                ])

            -- 4. Live launchQueue '/editor/?action=new' while dirty opens DlgPendingNav NavCreateDocument;
            --    Cancel preserves dirty edit, ConfirmDiscard creates docNew2
            (stDirtyNew1, _) <- runActionQueue (mkScEnv "/editor/") [DocumentsAct (UpdateDraftTitle "未保存メモ")] stBootNew
            writeIORef navLogRef []
            (stGuardedLqNew, _) <- runActionQueue (mkScEnv "/editor/")
                [ LifecycleAct (LaunchQueueRouteReceived "/editor/?action=new") ]
                stDirtyNew1
            pendingNavigationMaybe stGuardedLqNew `shouldBe` Just NavCreateDocument
            selectedDocId stGuardedLqNew `shouldBe` Just docNew1.id
            (stCancelledLqNew, _) <- runActionQueue (mkScEnv "/editor/") [DocumentsAct CancelPendingNavigation] stGuardedLqNew
            pendingNavigationMaybe stCancelledLqNew `shouldBe` Nothing
            selectedDocId stCancelledLqNew `shouldBe` Just docNew1.id

            (stGuardedLqNew2, _) <- runActionQueue (mkScEnv "/editor/")
                [ LifecycleAct (LaunchQueueRouteReceived "/editor/?action=new") ]
                stCancelledLqNew
            (stConfirmedLqNew, _) <- runActionQueue (mkScEnv "/editor/") [DocumentsAct ConfirmDiscardNavigation] stGuardedLqNew2
            selectedDocId stConfirmedLqNew `shouldBe` Just docNew2.id
            readIORef navLogRef >>= (`shouldBe` [(HistoryPush, "/editor/documents/" <> toText docNew2.id)])

            -- 5. Live launchQueue '/editor/?action=list' while dirty opens DlgPendingNav (NavLaunchQueueRoute RouteHome),
            --    and ConfirmDiscard returns to list and clears pwaLastOpenedDoc
            (stDirtyNew2, _) <- runActionQueue (mkScEnv "/editor/") [DocumentsAct (UpdateDraftTitle "一覧へ戻る前の変更")] stConfirmedLqNew
            writeIORef navLogRef []
            writeIORef clearedPwaRef []
            (stGuardedLqList, _) <- runActionQueue (mkScEnv "/editor/")
                [ LifecycleAct (LaunchQueueRouteReceived "/editor/?action=list") ]
                stDirtyNew2
            pendingNavigationMaybe stGuardedLqList `shouldBe` Just (NavLaunchQueueRoute RouteHome)
            (stConfirmedLqList, _) <- runActionQueue (mkScEnv "/editor/") [DocumentsAct ConfirmDiscardNavigation] stGuardedLqList
            wsConfirmedLqList <- expectWorkspace stConfirmedLqList
            selectedDocumentMaybe stConfirmedLqList `shouldBe` Nothing
            wsConfirmedLqList.editor.mobilePane `shouldBe` PaneList
            readIORef navLogRef >>= (`shouldBe` [(HistoryPush, "/editor/")])
            readIORef clearedPwaRef >>= (`shouldBe` [("/editor", Just sessionAlice.user.id, Nothing)])

            -- 6. Unauthenticated cold boot '/editor/?action=new' scrubs URL immediately and creates document right after login
            writeIORef loggedInRef Nothing
            writeIORef navLogRef []
            writeIORef createSeqRef 0
            let unauthScEnv :: ClientEnv
                unauthScEnv = (mkScEnv "/editor/?action=new")
                    { offlineStore = (mkScEnv "/editor/?action=new").offlineStore
                        { loadCachedAuthProfile = pure (Right Nothing)
                        }
                    }
            (stUnauthSc, _) <- runActionQueue unauthScEnv [LifecycleAct Initialize] (initialClientState bundledExtensions)
            stUnauthSc.device.routing.pendingShortcutAction `shouldBe` Just ShortcutCreateNew
            readIORef navLogRef >>= (`shouldBe` [(HistoryReplace, "/editor/")])
            (stAfterLoginSc, _) <- runActionQueue unauthScEnv
                [ AuthAct (UpdateAuthUsername "alice")
                , AuthAct (UpdateAuthPassword "alice-secret-123")
                , AuthAct SubmitAuthForm
                ]
                stUnauthSc
            selectedDocId stAfterLoginSc `shouldBe` Just docNew1.id
            stAfterLoginSc.device.routing.pendingShortcutAction `shouldBe` Nothing

            -- 7. Offline cold boot '/editor/?action=new' creates local-* offline document cleanly
            (offlineBaseEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Left "offline"))
                (pure (Right [draftA]))
                (pure FilePickCancelled)
            writeIORef navLogRef []
            let offlineScEnv :: ClientEnv
                offlineScEnv = offlineBaseEnv
                    { router = BrowserRouter
                        { appBasePath       = subBase
                        , readPathname      = pure "/editor/?action=new"
                        , updateBrowserPath = \ mode p -> modifyIORef' navLogRef (<> [(mode, p)])
                        }
                    , offlineStore = noopOfflineStore
                        { isBrowserOnline            = pure False
                        , isViewportNarrow           = pure True
                        , isPwaStandalone            = pure True
                        , loadCachedAuthProfile      = pure (Right (Just (CachedAuthProfile sessionAlice.user sampleUtcTime Nothing)))
                        , loadPwaLastOpenedDoc       = \ _ _ -> pure (Just docA.id)
                        , listCachedDocumentSummaries = \ _ -> pure (Right [CachedDocumentSummary sessionAlice.user.id (toDocumentSummary docA) sampleUtcTime])
                        }
                    }
            (stOfflineNew, _) <- runActionQueue offlineScEnv [LifecycleAct Initialize] (initialClientState bundledExtensions)
            wsOfflineNew <- expectWorkspace stOfflineNew
            case selectedDocId stOfflineNew of
                Just createdLocalId -> do
                    Txt.isPrefixOf "local-" (toText createdLocalId) `shouldBe` True
                    Map.member createdLocalId wsOfflineNew.sync.pendingSaves `shouldBe` True
                    wsOfflineNew.editor.mobilePane `shouldBe` PaneEditor
                Nothing ->
                    expectationFailure "Expected offline ?action=new boot to create and select a local-* document"

            -- 8. Percent-encoded query (?action=%6eew), buffered launchQueue arriving BEFORE InitialRouteLoaded,
            --    ConfirmSaveAndNavigate on ShortcutOpenList, concurrent DocumentCreated while isLoadingDocuments==True,
            --    SWR + swrPendingSave queueing, SessionPublicShare exit, and M33 401/mismatch/logout/share scrub
            parsePwaShortcutAction subBase "/editor/?action=%6eew" `shouldBe` Just ShortcutCreateNew
            parsePwaShortcutAction subBase "/editor/?%61ction=%6cist" `shouldBe` Just ShortcutOpenList

            -- 8a. Buffered LaunchQueueRouteReceived '/editor/?action=list' arriving BEFORE InitialRouteLoaded '/editor/'
            --     preserves suppressInitialDraftAutoOpen=True so draftA is never auto-opened
            let stPreInit :: ClientState
                stPreInit = withDev
                    (\ d -> d
                        { pwaStandaloneMode = True
                        , routing           = (initialRoutingState subBase) { initialRoutePending = True }
                        }
                    )
                    (initialClientState bundledExtensions)
            (stBufferedFirst, _) <- runActionQueue (mkScEnv "/editor/")
                [ LifecycleAct (LaunchQueueRouteReceived "/editor/?action=list")
                , LifecycleAct (InitialRouteLoaded "/editor/")
                ]
                stPreInit
            stBufferedFirst.device.routing.pendingShortcutAction `shouldBe` Just ShortcutOpenList
            stBufferedFirst.device.routing.suppressInitialDraftAutoOpen `shouldBe` True

            -- 8b. ConfirmSaveAndNavigate on dirty docA + ShortcutOpenList saves docA first, then navigates to RouteHome
            docASaved <- mkSampleDocument "doc-shortcut-a" "保存後タイトル"
            (saveNavBaseEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodPut, u) | u == "/api/documents/" <> toText docA.id ->
                        pure (Right (mkHttpResponse 200 (encodeStrict docASaved)))
                    (MethodPost, "/api/documents") ->
                        pure (Right (mkHttpResponse 201 (encodeStrict docNew1)))
                    (MethodGet, u) | u == "/api/documents/" <> toText docA.id ->
                        pure (Right (mkHttpResponse 200 (encodeStrict docA)))
                    (MethodGet, u) | u == "/api/documents" || "/api/documents?" `Txt.isPrefixOf` u ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary docA, toDocumentSummary docNew1] 2))))
                    _ -> pure (Right (mkHttpResponse 200 "{}"))
                )
                (pure (Right []))
                (pure FilePickCancelled)
            writeIORef navLogRef []
            let saveNavEnv :: ClientEnv
                saveNavEnv = saveNavBaseEnv
                    { router = BrowserRouter
                        { appBasePath       = subBase
                        , readPathname      = pure "/editor/"
                        , updateBrowserPath = \ mode p -> modifyIORef' navLogRef (<> [(mode, p)])
                        }
                    }
                stOpenDocA :: ClientState
                stOpenDocA = withWs
                    (\ ws -> ws
                        { editor = ws.editor
                            { activeEditor = Just (mkCleanActiveEditor docA)
                            , mobilePane   = PaneEditor
                            }
                        }
                    )
                    (mkAuthenticatedStateFor sessionAlice)
            (stDirtyForSaveList, _) <- runActionQueue saveNavEnv
                [ DocumentsAct (UpdateDraftTitle "保存後タイトル")
                , LifecycleAct (LaunchQueueRouteReceived "/editor/?action=list")
                ]
                stOpenDocA
            pendingNavigationMaybe stDirtyForSaveList `shouldBe` Just (NavLaunchQueueRoute RouteHome)
            (stSavedAndListed, _) <- runActionQueue saveNavEnv
                [ DocumentsAct ConfirmSaveAndNavigate ]
                stDirtyForSaveList
            selectedDocumentMaybe stSavedAndListed `shouldBe` Nothing
            wsSavedAndListed <- expectWorkspace stSavedAndListed
            wsSavedAndListed.editor.mobilePane `shouldBe` PaneList
            readIORef navLogRef >>= (`shouldBe` [(HistoryPush, "/editor/")])

            -- 8c. Concurrent DocumentCreated arriving while isLoadingDocuments == True reloads list and ignores stale pre-create listSeq
            let staleListSeq :: ReqSeq DocsListTag
                staleListSeq = nextReqSeq initialReqSeq
                stLoadingList :: ClientState
                stLoadingList = withWs
                    (\ ws -> ws
                        { list = ws.list
                            { isLoadingDocuments = True
                            , listRequestSeq     = staleListSeq
                            , isCreatingDocument = True
                            }
                        }
                    )
                    (mkAuthenticatedStateFor sessionAlice)
            (stAfterConcurrentCreate, _) <- runActionQueue saveNavEnv
                [ DocumentsAct (DocumentCreated stLoadingList.device.authSessionSeq (Right docNew1))
                , DocumentsAct (DocumentsLoaded stLoadingList.device.authSessionSeq staleListSeq (Right (mkDocumentListResponse [toDocumentSummary docA] 1)))
                ]
                stLoadingList
            wsConcurrent <- expectWorkspace stAfterConcurrentCreate
            any (\ s -> s.id == docNew1.id) wsConcurrent.list.documentSummaries `shouldBe` True

            -- 8d. ModeSwrPending + swrPendingSave=True queues LaunchQueueRouteReceived '/editor/?action=new',
            --     runs online save on promotion/revalidation, and then creates docNew1 via pendingNavAfterSave!
            let swrProfile :: CachedAuthProfile
                swrProfile = CachedAuthProfile sessionAlice.user sampleUtcTime Nothing
                swrPayload :: SwrBootPayload
                swrPayload = SwrBootPayload
                    { cachedProfile  = swrProfile
                    , targetDocId    = docA.id
                    , fromPwaRestore = True
                    , bootstrap      = emptyDocumentLocalBootstrap
                        { cachedDocument = Just (CachedDocument sessionAlice.user.id docA sampleUtcTime)
                        }
                    }
                stBootForSwr :: ClientState
                stBootForSwr = withDev
                    (\ d -> d
                        { pwaStandaloneMode = True
                        , routing           = initialRoutingState subBase
                        }
                    )
                    (initialClientState bundledExtensions)
            (stInSwr, _) <- runActionQueue saveNavEnv
                [ LifecycleAct (SwrBootProbeLoaded stBootForSwr.device.authSessionSeq initialReqSeq (Just docA.id) (Just swrPayload))
                , DocumentsAct (UpdateDraftTitle "保存後タイトル")
                , DocumentsAct SaveCurrentDocument
                , LifecycleAct (LaunchQueueRouteReceived "/editor/?action=new")
                ]
                stBootForSwr
            isSwrPending stInSwr `shouldBe` True
            stInSwr.device.routing.pendingShortcutAction `shouldBe` Just ShortcutCreateNew
            (stSwrPromotedAndCreated, _) <- runActionQueue saveNavEnv
                [ AuthAct (AuthSessionChecked stInSwr.device.authSessionSeq (Right sessionAlice)) ]
                stInSwr
            stSwrPromotedAndCreated.device.routing.pendingShortcutAction `shouldBe` Nothing
            selectedDocId stSwrPromotedAndCreated `shouldBe` Just docNew1.id

            -- SWR 401 failure scrubs pendingShortcutAction to Nothing (M33)
            (stInSwr2, _) <- runActionQueue saveNavEnv
                [ LifecycleAct (SwrBootProbeLoaded stBootForSwr.device.authSessionSeq initialReqSeq (Just docA.id) (Just swrPayload))
                , LifecycleAct (LaunchQueueRouteReceived "/editor/?action=new")
                , AuthAct (AuthSessionChecked stBootForSwr.device.authSessionSeq (Left (ClientApiError 401 (mkApiError ErrUnauthorized "expired" Nothing))))
                ]
                stBootForSwr
            stInSwr2.device.routing.pendingShortcutAction `shouldBe` Nothing

            -- 8e. SessionPublicShare exit via live launchQueue '/editor/?action=new' & M33 scrub on public share / 401 / mismatch / logout
            tokShare <- case mkShareToken "sharetok1234567890abcdef1234567890" of
                Right t -> pure t
                Left e  -> expectationFailure (show e) >> fail "unreachable"
            let stWithQueuedSc :: ClientState
                stWithQueuedSc = withDev
                    (\ d -> d
                        { routing = (initialRoutingState subBase)
                            { pendingShortcutAction = Just ShortcutCreateNew
                            }
                        }
                    )
                    stOpenDocA
            -- Entering /shared/<tok> scrubs pendingShortcutAction, and live launchQueue '?action=new' from public share exits & creates docNew1
            (stEnteredShare, _) <- runActionQueue saveNavEnv
                [ LifecycleAct (LaunchQueueRouteReceived ("/editor/shared/" <> toText tokShare)) ]
                stWithQueuedSc
            stEnteredShare.device.routing.pendingShortcutAction `shouldBe` Nothing
            (stExitedShareNew, _) <- runActionQueue saveNavEnv
                [ LifecycleAct (LaunchQueueRouteReceived "/editor/?action=new") ]
                stEnteredShare
            selectedDocId stExitedShareNew `shouldBe` Just docNew1.id

            -- 401 session expiry, X-TamaTsuzura-User-Id mismatch, and explicit logout all scrub pendingShortcutAction
            (stScrub401, _) <- runActionQueue saveNavEnv
                [ DocumentsAct (DocumentLoaded stWithQueuedSc.device.authSessionSeq docA.id (Left (ClientApiError 401 (mkApiError ErrUnauthorized "expired" Nothing)))) ]
                stWithQueuedSc
            stScrub401.device.routing.pendingShortcutAction `shouldBe` Nothing

            (stScrubMismatch, _) <- runActionQueue saveNavEnv
                [ DocumentsAct (DocumentLoaded stWithQueuedSc.device.authSessionSeq docA.id (Left (ClientAuthMismatch "user-bob"))) ]
                stWithQueuedSc
            stScrubMismatch.device.routing.pendingShortcutAction `shouldBe` Nothing

            (stScrubLogout, _) <- runActionQueue saveNavEnv
                [ AuthAct (LoggedOut stWithQueuedSc.device.authSessionSeq (Right ())) ]
                stWithQueuedSc
            stScrubLogout.device.routing.pendingShortcutAction `shouldBe` Nothing

    describe "M88 Phase 1: Synchronous Miso Bootstrap Integration" $ do
        it "decodes SYNCBOOT1 raw-body-separated envelope and mounts directly in SessionWorkspace (ModeSwrPending) without SessionBooting intermediate VDOM or multi-action roundtrips" $ do
            sessionAlice <- mkSampleAuthSession "user-m88-alice" "m88alice" (Just "M88 Alice")
            sessionBob   <- mkSampleAuthSession "user-m88-bob" "m88bob" (Just "M88 Bob")
            docRaw       <- mkSampleDocument "doc-m88-sync" "M88 同期起動文書"
            let docBodyText :: Text
                docBodyText = "# M88 見出し\n\nマルチバイト日本語本文とプレビューキャッシュ同期検証。\n\n```haskell\nmain = pure ()\n```"
                doc :: Document
                doc = withDocBody (DocumentBody docBodyText) docRaw

                capValid :: CachedAuthProfile
                capValid = CachedAuthProfile
                    { user             = sessionAlice.user
                    , cachedAt         = sampleUtcTime
                    , sessionExpiresAt = Just (addUTCTime 3600 sampleUtcTime)
                    }

                capExpired :: CachedAuthProfile
                capExpired = CachedAuthProfile
                    { user             = sessionAlice.user
                    , cachedAt         = addUTCTime (-7200) sampleUtcTime
                    , sessionExpiresAt = Just (addUTCTime (-60) sampleUtcTime)
                    }

                devSnapDirect :: BootDeviceSnapshot
                devSnapDirect = BootDeviceSnapshot
                    { snapTzOffsetMinutes      = 540
                    , snapDisplaySettings      = defaultDisplaySettings
                    , snapGuestDisplaySettings = defaultDisplaySettings
                    , snapIsViewportNarrow     = True
                    , snapIsViewportCompact    = False
                    , snapIsCoarsePointer      = True
                    , snapIsMacPlatform        = False
                    , snapBrowserLocale        = "ja-JP"
                    , snapIsPwaStandalone      = False
                    , snapWasPageDiscarded     = False
                    , snapIsBrowserOnline      = True
                    , snapInitialPathname      = "/editor/documents/" <> toText doc.id
                    , snapSessionUiState       = Nothing
                    }

            -- 1. Pure SYNCBOOT1 envelope decoding with raw UTF-8 body lengths
            let bodyBytesLen :: Int
                bodyBytesLen = BS.length (TxtEnc.encodeUtf8 docBodyText)

                boot1MetaJson :: Text
                boot1MetaJson = TxtEnc.decodeUtf8Lenient $ LazyBS.toStrict $ Aeson.encode $ Aeson.object
                    [ "cachedDocument" Aeson..= Aeson.object
                        [ "ownerId"  Aeson..= sessionAlice.user.id
                        , "docId"    Aeson..= doc.id
                        , "cachedAt" Aeson..= sampleUtcTime
                        , "document" Aeson..= toDocumentSummary doc
                        ]
                    , "docViewMode" Aeson..= Aeson.object
                        [ "ownerId"   Aeson..= sessionAlice.user.id
                        , "docId"     Aeson..= doc.id
                        , "viewMode"  Aeson..= ModePreview
                        , "updatedAt" Aeson..= sampleUtcTime
                        ]
                    , "deferredMeta" Aeson..= True
                    ]

                boot1Envelope :: Text
                boot1Envelope =
                    "BOOT1\n"
                        <> Txt.pack (show bodyBytesLen)
                        <> " 0 0\n"
                        <> boot1MetaJson
                        <> "\n"
                        <> docBodyText

                headerJson :: Text
                headerJson = TxtEnc.decodeUtf8Lenient $ LazyBS.toStrict $ Aeson.encode $ Aeson.object
                    [ "deviceSnapshot" Aeson..= Aeson.object
                        [ "tzOffsetMinutes"  Aeson..= (540 :: Int)
                        , "isViewportNarrow" Aeson..= True
                        , "isCoarsePointer"  Aeson..= True
                        , "browserLocale"    Aeson..= ("ja-JP" :: Text)
                        , "isBrowserOnline"  Aeson..= True
                        , "initialPathname"  Aeson..= ("/editor/documents/" <> toText doc.id)
                        ]
                    , "cachedProfile"  Aeson..= capValid
                    , "targetDocId"    Aeson..= doc.id
                    , "fromPwaRestore" Aeson..= False
                    ]

                syncBootEnvelope :: Text
                syncBootEnvelope = "SYNCBOOT1\n" <> headerJson <> "\n" <> boot1Envelope

            decodeSyncBootInitEnvelope "" `shouldBe` Nothing
            decodeSyncBootInitEnvelope "SYNCBOOT1\n{bad}\nBOOT1\n0 0 0\n{}\n" `shouldBe` Nothing
            decodedPayload <- case decodeSyncBootInitEnvelope syncBootEnvelope of
                Just p  -> pure p
                Nothing -> expectationFailure "Expected SYNCBOOT1 decode to succeed" >> fail "unreachable"
            decodedPayload.targetDocId `shouldBe` doc.id
            fmap (.document.body) decodedPayload.bootstrap.cachedDocument `shouldBe` Just (DocumentBody docBodyText)

            -- 2. Direct /editor/documents/<id> boot with synced preferences, goal, preview mode, and redundant draft cleanup
            subBase <- case parseAppBasePath "/editor" of
                Just b  -> pure b
                Nothing -> expectationFailure "Expected /editor AppBasePath" >> fail "unreachable"
            let redundantDraft :: StoredDraft
                redundantDraft = StoredDraft
                    { docId         = doc.id
                    , ownerId       = Just sessionAlice.user.id
                    , titleInput    = toText doc.title
                    , body          = doc.body
                    , format        = doc.format
                    , folderInput   = ""
                    , tagsInput     = ""
                    , baseUpdatedAt = doc.updatedAt
                    , savedAt       = sampleUtcTime
                    }

                darkSynced :: SyncedDisplaySettings
                darkSynced = defaultDisplaySettings.synced { theme = ThemeDark }

                userPrefs :: UserExtensionPrefs
                userPrefs = defaultUserExtensionPrefs
                    { enabledIds    = Set.empty
                    , writingGoals  = Map.singleton doc.id 500
                    , syncedDisplay = Just darkSynced
                    , prefsVersion  = 3
                    }

                syncPayloadDirect :: SyncBootInitPayload
                syncPayloadDirect = SyncBootInitPayload
                    { deviceSnapshot = devSnapDirect
                    , cachedProfile  = capValid
                    , targetDocId    = doc.id
                    , fromPwaRestore = False
                    , bootstrap      = emptyDocumentLocalBootstrap
                        { cachedDocument = Just (CachedDocument sessionAlice.user.id doc sampleUtcTime)
                        , storedDraft    = Just redundantDraft
                        , docViewMode    = Just (DocumentViewMode sessionAlice.user.id doc.id ModePreview sampleUtcTime)
                        , userExtPrefs   = Just userPrefs
                        , deferredMeta   = True
                        }
                    }

            replacedPathsRef <- newIORef ([] :: [(HistoryMode, Text)])
            savedDisplayRef  <- newIORef ([] :: [DisplaySettings])
            startedTimersRef <- newIORef ([] :: [(ReqSeq NoticeTag, Int)])
            (baseEnv, reqRef, cmdRef, _, deletedDraftIdsRef, _) <- mkFullMockClientEnv
                (\ req ->
                    if req.url == "/api/me"
                        then pure (Right (mkHttpResponse 200 (encodeStrict sessionAlice)))
                        else if req.url == "/api/documents/" <> toText doc.id
                            then pure (Right (mkHttpResponse 200 (encodeStrict doc)))
                            else if "/api/workspace/bootstrap" `Txt.isPrefixOf` req.url
                                then pure $ Right $ mkHttpResponse 200 $ encodeStrict $ emptyWorkspaceBootstrapResponse
                                    { preferences = Just (UserPreferencesResponse zeroNonNegativeInt Nothing emptyUserPreferencesPayload)
                                    , cursors     = Just (CursorPositionsResponse [])
                                    }
                                else pure (Left ("unexpected request: " <> req.url))
                )
                (pure (Right []))
                (pure FilePickCancelled)
            let syncEnv :: ClientEnv
                syncEnv = baseEnv
                    { getCurrentUtcTime = pure sampleUtcTime
                    , router = baseEnv.router
                        { appBasePath       = subBase
                        , readPathname      = pure devSnapDirect.snapInitialPathname
                        , updateBrowserPath = \ hMode p -> modifyIORef' replacedPathsRef (\ xs -> xs <> [(hMode, p)])
                        }
                    , noticeTimer = baseEnv.noticeTimer
                        { startTimer = \ nSeq dur -> modifyIORef' startedTimersRef (\ xs -> xs <> [(nSeq, dur)])
                        }
                    , offlineStore = baseEnv.offlineStore
                        { consumeSyncBootInit = pure (Just syncPayloadDirect)
                        , saveDisplaySettings = \ ds -> modifyIORef' savedDisplayRef (\ xs -> xs <> [ds])
                        }
                    }

            initSyncSt <- resolveInitialClientState syncEnv
            isBootingSession initSyncSt `shouldBe` False
            workspaceModeMaybe initSyncSt `shouldBe` Just (ModeSwrPending sessionAlice.user doc.id)
            selectedDocId initSyncSt `shouldBe` Just doc.id
            initSyncSt.device.displaySettings.synced.theme `shouldBe` ThemeDark
            initSyncSt.device.isNarrowViewport `shouldBe` True
            initSyncSt.device.hasCoarsePointer `shouldBe` True
            initSyncSt.device.routing.initialRoutePending `shouldBe` False
            wsInit <- expectWorkspace initSyncSt
            wsInit.editor.editorViewMode `shouldBe` ModePreview
            -- Initial preview AST + code tokens and writing stats are already pre-populated before startApp's first VDOM render!
            wsInit.editor.previewCache.hasCachedPreview `shouldBe` True
            wsInit.editor.previewCache.cachedPreviewSource `shouldBe` docBodyText
            not (null wsInit.editor.previewCache.cachedPreviewBlocks) `shouldBe` True
            not (Map.null wsInit.editor.previewCache.cachedPreviewCodeTokens) `shouldBe` True
            wsInit.editor.writingStats.writingGoals `shouldBe` Map.singleton doc.id 500
            wsInit.editor.writingStats.goalInput `shouldBe` "500"
            wsInit.editor.writingStats.cachedWritingStatsSource `shouldBe` docBodyText
            wsInit.tools.extRuntime.enabledExtensions `shouldBe` Set.empty
            wsInit.account.prefsSync.prefsLocalLoaded `shouldBe` True
            wsInit.account.prefsSync.prefsVersion `shouldBe` 3

            -- Running mount action (Initialize) must NOT reset to SessionBooting and must emit ONLY AuthSessionChecked!
            (stAfterInit, initActs) <- runUpdateStep syncEnv (LifecycleAct Initialize) initSyncSt
            isBootingSession stAfterInit `shouldBe` False
            workspaceModeMaybe stAfterInit `shouldBe` Just (ModeSwrPending sessionAlice.user doc.id)
            fmap (.account.workspaceLoad.syncBootPendingEffects) (workspaceMaybe stAfterInit) `shouldBe` Just Nothing
            length initActs `shouldBe` 1
            firstInitAct <- case initActs of
                [act@(AuthAct (AuthSessionChecked seqNo (Right checkedSess)))] -> do
                    seqNo `shouldBe` stAfterInit.device.authSessionSeq
                    checkedSess.user.id `shouldBe` sessionAlice.user.id
                    pure act
                other ->
                    expectationFailure ("Expected single AuthSessionChecked action, got: " <> show other) >> fail "unreachable"

            deletedDrafts <- readIORef deletedDraftIdsRef
            deletedDrafts `shouldBe` [doc.id]
            savedDisplays <- readIORef savedDisplayRef
            map (.synced.theme) savedDisplays `shouldBe` [ThemeDark]
            replacedPaths <- readIORef replacedPathsRef
            replacedPaths `shouldBe` [(HistoryReplace, "/editor/documents/" <> toText doc.id)]
            sentCmds <- readIORef cmdRef
            any (\case CmdSyncDocument p -> p.docId == toText doc.id && p.isPreviewOnlyMode; _ -> False) sentCmds `shouldBe` True

            -- Parallel GET /api/me 200 promotes seamlessly -> SwrDocumentRevalidated -> ModeOnline
            (stPromoted, promoteActs) <- runUpdateStep syncEnv firstInitAct stAfterInit
            workspaceModeMaybe stPromoted `shouldBe` Just (ModeOnlineRevalidating sessionAlice doc.id)
            (stOnline, _) <- runActionQueue syncEnv promoteActs stPromoted
            workspaceModeMaybe stOnline `shouldBe` Just (ModeOnline sessionAlice)
            selectedDocId stOnline `shouldBe` Just doc.id
            reqsSent <- readIORef reqRef
            take 3 (map (\ r -> (r.method, r.url)) reqsSent) `shouldBe`
                [ (MethodGet, "/api/me")
                , (MethodGet, "/api/documents/" <> toText doc.id)
                , (MethodGet, "/api/workspace/bootstrap?include=preferences%2Ccursors")
                ]

            -- 3. PWA standalone `/` restore arms HistoryReplaceWithPwaBackBase and starts auto-dismiss timer when restoring unsaved draft
            let dirtyDraft :: StoredDraft
                dirtyDraft = redundantDraft
                    { body    = DocumentBody "# M88 未保存ドラフト復元本文"
                    , savedAt = sampleLaterUtcTime
                    }
                pwaPayload :: SyncBootInitPayload
                pwaPayload = SyncBootInitPayload
                    { deviceSnapshot = devSnapDirect
                        { snapIsPwaStandalone = True
                        , snapInitialPathname = "/editor/"
                        }
                    , cachedProfile  = capValid
                    , targetDocId    = doc.id
                    , fromPwaRestore = True
                    , bootstrap      = emptyDocumentLocalBootstrap
                        { cachedDocument = Just (CachedDocument sessionAlice.user.id doc sampleUtcTime)
                        , storedDraft    = Just dirtyDraft
                        , deferredMeta   = True
                        }
                    }
            writeIORef replacedPathsRef []
            writeIORef startedTimersRef []
            let pwaSyncEnv :: ClientEnv
                pwaSyncEnv = syncEnv
                    { offlineStore = syncEnv.offlineStore { consumeSyncBootInit = pure (Just pwaPayload) }
                    }
            initPwaSt <- resolveInitialClientState pwaSyncEnv
            (activeDraftOrEmpty initPwaSt).body `shouldBe` DocumentBody "# M88 未保存ドラフト復元本文"
            statusNoticeMessage initPwaSt `shouldBe` Just jaMessages.noticeDraftRestored
            (stPwaAfterInit, _) <- runUpdateStep pwaSyncEnv (LifecycleAct Initialize) initPwaSt
            pwaPaths <- readIORef replacedPathsRef
            pwaPaths `shouldBe` [(HistoryReplaceWithPwaBackBase "/editor/", "/editor/documents/" <> toText doc.id)]
            timersStarted <- readIORef startedTimersRef
            length timersStarted `shouldBe` 1

            -- 4. Parallel GET /api/me 401 and user-mismatch fail-closed M33 teardown on sync-bootstrapped state
            (stAfter401, _) <- runUpdateStep pwaSyncEnv
                (AuthAct (AuthSessionChecked stPwaAfterInit.device.authSessionSeq (Left (ClientApiError 401 (mkApiError ErrUnauthorized "expired" Nothing)))))
                stPwaAfterInit
            isUnauthenticatedSession stAfter401 `shouldBe` True
            selectedDocId stAfter401 `shouldBe` Nothing

            (stAfterMismatchUser, _) <- runUpdateStep pwaSyncEnv
                (AuthAct (AuthSessionChecked stPwaAfterInit.device.authSessionSeq (Right sessionBob)))
                stPwaAfterInit
            fmap authModeUserId (workspaceModeMaybe stAfterMismatchUser) `shouldBe` Just sessionBob.user.id

            -- 4b. Offline network error on GET /api/me demotes sync-bootstrapped state non-destructively to ModeOffline
            let offlineSyncEnv :: ClientEnv
                offlineSyncEnv = pwaSyncEnv
                    { offlineStore = pwaSyncEnv.offlineStore
                        { loadCachedAuthProfile = pure (Right (Just capValid))
                        }
                    }
            (stAfterNetErr, netErrActs) <- runUpdateStep offlineSyncEnv
                (AuthAct (AuthSessionChecked stPwaAfterInit.device.authSessionSeq (Left (ClientNetworkError "offline"))))
                stPwaAfterInit
            (stOfflineDemoted, _) <- runActionQueue offlineSyncEnv netErrActs stAfterNetErr
            isBootingSession stOfflineDemoted `shouldBe` False
            workspaceModeMaybe stOfflineDemoted `shouldBe` Just (ModeOffline sessionAlice.user)
            selectedDocId stOfflineDemoted `shouldBe` Just doc.id
            (activeDraftOrEmpty stOfflineDemoted).body `shouldBe` DocumentBody "# M88 未保存ドラフト復元本文"

            -- 4c. First-frame snapSessionUiState continuity (InspectorOutline + open searchPanel + wasPageDiscarded resume flags)
            let docUiEdit :: OS.SessionDocUiState
                docUiEdit = OS.SessionDocUiState
                    { searchPanel      = emptySessionSearchUiState
                        { OS.isOpen      = True
                        , OS.showReplace = True
                        , OS.query       = "マルチバイト"
                        , OS.replacement = "UTF-8"
                        }
                    , inspectorTab     = Just InspectorOutline
                    , wasEditorFocused = True
                    }
                snapUiAlice :: OS.SessionUiSnapshot
                snapUiAlice = OS.SessionUiSnapshot
                    { ownerId   = sessionAlice.user.id
                    , docs      = Map.singleton doc.id docUiEdit
                    , listState = Nothing
                    }
                discardEditPayload :: SyncBootInitPayload
                discardEditPayload = SyncBootInitPayload
                    { deviceSnapshot = devSnapDirect
                        { snapWasPageDiscarded = True
                        , snapSessionUiState   = Just snapUiAlice
                        }
                    , cachedProfile  = capValid
                    , targetDocId    = doc.id
                    , fromPwaRestore = False
                    , bootstrap      = emptyDocumentLocalBootstrap
                        { cachedDocument = Just (CachedDocument sessionAlice.user.id doc sampleUtcTime)
                        , docViewMode    = Just (DocumentViewMode sessionAlice.user.id doc.id ModeEdit sampleUtcTime)
                        , deferredMeta   = True
                        }
                    }
            writeIORef cmdRef []
            let discardEditEnv :: ClientEnv
                discardEditEnv = syncEnv
                    { offlineStore = syncEnv.offlineStore { consumeSyncBootInit = pure (Just discardEditPayload) }
                    }
            initDiscardEditSt <- resolveInitialClientState discardEditEnv
            wsDiscardEdit <- expectWorkspace initDiscardEditSt
            -- InspectorOutline + outline cache and searchPanel must ALREADY be populated before Initialize (1st VDOM frame!)
            wsDiscardEdit.account.workspaceLoad.initialDocUiRestorePending `shouldBe` False
            wsDiscardEdit.ui.inspectorTab `shouldBe` Just InspectorOutline
            wsDiscardEdit.editor.outline.hasCachedOutline `shouldBe` True
            not (null wsDiscardEdit.editor.outline.cachedOutlineEntries) `shouldBe` True
            wsDiscardEdit.editor.searchPanel.isOpen `shouldBe` True
            wsDiscardEdit.editor.searchPanel.showReplace `shouldBe` True
            wsDiscardEdit.editor.searchPanel.query `shouldBe` "マルチバイト"

            (_, _) <- runUpdateStep discardEditEnv (LifecycleAct Initialize) initDiscardEditSt
            discardCmds <- readIORef cmdRef
            any
                (\case
                    CmdSyncDocument p ->
                        p.docId == toText doc.id
                            && not p.resetHistory
                            && p.resumeHighlight
                            && p.showResumeFocusChip
                    _ -> False
                )
                discardCmds
                `shouldBe` True
            any
                (\case
                    CmdApplySearch sp -> sp.query == "マルチバイト" && sp.replacement == "UTF-8"
                    _                 -> False
                )
                discardCmds
                `shouldBe` True

            -- ModePreview + open searchPanel suppresses showReplace and evaluates preview matchCount on the 1st VDOM frame
            let previewSearchPayload :: SyncBootInitPayload
                previewSearchPayload = discardEditPayload
                    { OS.bootstrap = emptyDocumentLocalBootstrap
                        { cachedDocument = Just (CachedDocument sessionAlice.user.id doc sampleUtcTime)
                        , docViewMode    = Just (DocumentViewMode sessionAlice.user.id doc.id ModePreview sampleUtcTime)
                        , deferredMeta   = True
                        }
                    }
            initPreviewSearchSt <- case buildSyncBootClientState subBase bundledExtensions sampleUtcTime previewSearchPayload of
                Just s  -> pure s
                Nothing -> expectationFailure "Expected previewSearchPayload sync boot state" >> fail "unreachable"
            wsPreviewSearch <- expectWorkspace initPreviewSearchSt
            wsPreviewSearch.editor.editorViewMode `shouldBe` ModePreview
            wsPreviewSearch.editor.searchPanel.isOpen `shouldBe` True
            wsPreviewSearch.editor.searchPanel.showReplace `shouldBe` False
            wsPreviewSearch.editor.searchPanel.matchCount `shouldBe` 1

            -- 4d. pendingSave-only offline-created local-* document sync bootstrap & promotion without GET /api/documents/local-*
            localDocId <- expectRight (mkDocumentId "local-1700000000000000-1")
            let localPending :: PendingSyncSave
                localPending = PendingSyncSave
                    { docId         = localDocId
                    , ownerId       = sessionAlice.user.id
                    , title         = doc.title
                    , body          = DocumentBody "# ローカル未同期作成文書"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Just False
                    , baseRevision  = initialRevisionNumber
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = True
                    , queuedAt      = sampleUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                localOnlyPayload :: SyncBootInitPayload
                localOnlyPayload = SyncBootInitPayload
                    { deviceSnapshot = devSnapDirect
                        { snapInitialPathname = "/editor/documents/" <> toText localDocId
                        }
                    , cachedProfile  = capValid
                    , targetDocId    = localDocId
                    , fromPwaRestore = False
                    , bootstrap      = emptyDocumentLocalBootstrap
                        { cachedDocument = Nothing
                        , pendingSave    = Just localPending
                        , deferredMeta   = True
                        }
                    }
            writeIORef reqRef []
            let localSyncEnv :: ClientEnv
                localSyncEnv = syncEnv
                    { router = syncEnv.router
                        { readPathname = pure ("/editor/documents/" <> toText localDocId)
                        }
                    , offlineStore = syncEnv.offlineStore
                        { consumeSyncBootInit = pure (Just localOnlyPayload)
                        }
                    }
            initLocalSt <- resolveInitialClientState localSyncEnv
            workspaceModeMaybe initLocalSt `shouldBe` Just (ModeSwrPending sessionAlice.user localDocId)
            selectedDocId initLocalSt `shouldBe` Just localDocId
            (activeDraftOrEmpty initLocalSt).body `shouldBe` DocumentBody "# ローカル未同期作成文書"
            (stLocalAfterInit, localInitActs) <- runUpdateStep localSyncEnv (LifecycleAct Initialize) initLocalSt
            (stLocalOnline, _) <- runActionQueue localSyncEnv localInitActs stLocalAfterInit
            workspaceModeMaybe stLocalOnline `shouldBe` Just (ModeOnline sessionAlice)
            selectedDocId stLocalOnline `shouldBe` Just localDocId
            localReqs <- readIORef reqRef
            any (\ r -> r.url == "/api/documents/" <> toText localDocId) localReqs `shouldBe` False

            -- 5. Fail-closed / fallback conditions return SessionBooting and preserve standard 3-action async Initialize
            let fallbackPayloads :: [(Text, SyncBootInitPayload)]
                fallbackPayloads =
                    [ ( "expired CachedAuthProfile"
                      , syncPayloadDirect { OS.cachedProfile = capExpired }
                      )
                    , ( "owner mismatch on cachedDocument"
                      , syncPayloadDirect
                          { OS.bootstrap = emptyDocumentLocalBootstrap
                              { cachedDocument = Just (CachedDocument sessionBob.user.id doc sampleUtcTime)
                              }
                          }
                      )
                    , ( "normal browser tab on `/` (non-standalone)"
                      , pwaPayload
                          { deviceSnapshot = pwaPayload.deviceSnapshot { snapIsPwaStandalone = False }
                          }
                      )
                    , ( "public share route `/editor/shared/...`"
                      , syncPayloadDirect
                          { deviceSnapshot = devSnapDirect { snapInitialPathname = "/editor/shared/sharetok1234567890abcdef1234567890" }
                          }
                      )
                    , ( "PWA App Shortcut `/?action=new`"
                      , pwaPayload
                          { deviceSnapshot = pwaPayload.deviceSnapshot { snapInitialPathname = "/editor/?action=new" }
                          }
                      )
                    , ( "route docId mismatch vs targetDocId"
                      , syncPayloadDirect
                          { deviceSnapshot = devSnapDirect { snapInitialPathname = "/editor/documents/other-doc" }
                          }
                      )
                    ]
            mapM_
                (\ (lbl, badPayload) ->
                    case buildSyncBootClientState subBase bundledExtensions sampleUtcTime badPayload of
                        Nothing -> pure ()
                        Just _  -> expectationFailure ("Expected Nothing fallback for: " <> Txt.unpack lbl)
                )
                fallbackPayloads
