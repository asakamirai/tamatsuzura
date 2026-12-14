{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | API・URL ルーティング・バージョン情報・タブタイトル同期テスト。
module ApiRoutingSpec
    ( spec
    ) where

import           Control.Monad                        (foldM, foldM_)
import qualified Data.ByteString.Lazy                 as LazyBS
import           Data.IORef                           (modifyIORef', newIORef, readIORef, writeIORef)
import qualified Data.Map.Strict                      as Map
import           Data.Text                            (Text)
import qualified Data.Text                            as Txt
import qualified Data.Text.Encoding                   as TxtEnc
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
    , buildCreateDocumentRequest
    , buildDocumentListQueryString
    , buildGetCurrentUserRequest
    , buildGetDocumentRequest
    , buildGetSystemVersionRequest
    , buildHealthRequest
    , buildListDocumentsRequest
    , buildListFoldersRequest
    , buildListTagsRequest
    , buildLoginRequest
    , buildLogoutRequest
    , buildPermanentDeleteDocumentRequest
    , buildRegisterRequest
    , buildRestoreDocumentRequest
    , buildSoftDeleteDocumentRequest
    , buildUpdateDocumentRequest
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
    , isUnauthorizedError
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
    , softDeleteDocument
    , updateDocument
    )
import           TamaTsuzura.Client.App
    ( AccountSettingsState(..)
    , AuthFormMode(..)
    , AuthState(..)
    , ClientAction(..)
    , ClientEnv(..)
    , ClientState(..)
    , EditorDraft(..)
    , MobilePane(..)
    , PendingNavigation(..)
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
    , emptyAuthFormState
    , initialClientState
    , shouldAutoFocusEditorOnOpen
    , mkClientComponent
    , resetWorkspaceForOfflineCached
    , resetWorkspaceForUnauthenticated
    , BridgeSyncState(..)
    , RoutingState(..)
    , PreviewCacheState(..)
    , BulkExportState(..)
    , BulkTrashState(..)
    , DraftCenterState(..)
    , WritingStatsState(..)
    , PrefsSyncState(..)
    , QuickPaletteState(..)
    , ExtensionRuntimeState(..)
    , RevisionDetailTab(..)
    , ShareAction(..)
    , TemplateAction(..)
    , resetPreviewCacheState
    , resetBulkExportState
    , resetBulkTrashState
    , resetDraftCenterState
    , resetWritingStatsState
    , resetPrefsSyncState
    , resetQuickPaletteState
    , resetRoutingTransientState
    , resetExtensionRuntimeState
    , VersionInfoAction(..)
    , ExportModalAction(..)
    , AccountSettingsAction(..)
    , MacroAction(..)
    , BackupZipAction(..)
    , RevisionDiffAction(..)
    , DraftCenterMergeAction(..)
    , requiresPendingBodyFlush
    , mayAffectPreview
    , mayAffectWritingStats
    , shouldCloseOverflowMenus
    , mayChangeSelectedDocument
    , mayAffectDocLinkCandidates
    )
import           TamaTsuzura.Client.DraftStorage      (DraftStorage(..), StoredDraft(..))
import           TamaTsuzura.Client.EditorBridge      (EditorEvent(..), PendingEditorBody(..), emptyEditorStats)
import           TamaTsuzura.Client.ExtensionRegistry (bundledExtensions)
import           TamaTsuzura.Client.Ffi
    ( CacheRebuildOutcome(..)
    , CacheRebuildResult(..)
    , ClientBuildInfo(..)
    , RawFetchResult(..)
    , ServiceWorkerStatus(..)
    , SwUpdateCheckResult(..)
    , SwUpdateOutcome(..)
    , decodeCacheRebuildResultJson
    , decodeClientBuildInfoJson
    , decodeFetchResultJson
    , decodeServiceWorkerStatusJson
    , decodeSwUpdateCheckResultJson
    , emptyClientBuildInfo
    , emptyServiceWorkerStatus
    , encodeFetchOptionsJson
    )
import           TamaTsuzura.Client.FileTransfer      (FilePickResult(..))
import           TamaTsuzura.Client.I18n              (UiMessages(..), VersionUiMessages(..), jaMessages)
import           TamaTsuzura.Client.OfflineSync
    ( CachedAuthProfile(..)
    , CachedDocument(..)
    , CachedDocumentSummary(..)
    , ConflictKind(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , SyncConflict(..)
    , TabSyncEvent(..)
    , noopOfflineStore
    )
import           TamaTsuzura.Client.QuickPalette      (AppCommandId(..))
import           TamaTsuzura.Client.Routing
    ( AppRoute(..)
    , BrowserRouter(..)
    , HistoryMode(..)
    , RouteParseResult(..)
    , formatAppRoute
    , noopBrowserRouter
    , parseAppRoute
    )
import           TamaTsuzura.Client.View              (formatIsoTimestampLocal, viewClient)
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , CreateDocumentRequest(..)
    , DocumentListQuery(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderFilter(..)
    , FolderListResponse(..)
    , SystemVersionInfo(..)
    , TagFilter(..)
    , TagFilterMode(..)
    , TagListResponse(..)
    , UpdateDocumentRequest(..)
    , defaultCreateDocumentRequest
    , defaultDocumentListQuery
    , emptyFolderListResponse
    , emptySystemVersionInfo
    , emptyTagListResponse
    , healthOk
    , mkDocumentListResponse
    , mkListLimit
    , mkListOffset
    , mkSearchQuery
    , mkSimpleFolderListResponse
    , mkSimpleTagListResponse
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , CsrfToken
    , LoginRequest(..)
    , RegisterRequest(..)
    , UserProfile(..)
    , mkPassword
    , mkUsername
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentSummary(..)
    , emptyDocumentTitle
    , emptyTagSet
    , initialRevisionNumber
    , isTrashed
    , mkDocumentId
    , mkFolderPath
    , mkTag
    , toDocumentSummary
    )
import           TamaTsuzura.Common.Text              (ToText(..))
import           TamaTsuzura.Common.Validation        (ValidationError(..), maxDocumentBodyBytes)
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
import           Test.QuickCheck                      (property)
import           TestHelpers
    ( recordingTransport
    , encodeStrict
    , sampleUtcTime
    , sampleLaterUtcTime
    , mkSampleDocument
    , expectRight
    , withDocDeletedAt
    , expectPureTagSet
    , withDraftTitle
    , withFilterStatus
    , withEnvDiagnostics
    , mkMockClientEnv
    , mkFullMockClientEnv
    , runUpdateStep
    , runActionQueue
    , mkSampleCsrfToken
    , mkSampleAuthSession
    , mkAuthenticatedState
    , mkAuthenticatedStateFor
    )

-- | API・URL ルーティング・バージョン情報・タブタイトル同期テスト。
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
                    { status       = StatusTrashed
                    , tagFilter    = TagFilterTags (expectPureTagSet tagVal) TagModeAnd
                    , folderFilter = FolderFilterPath folderVal True
                    , formatFilter = Nothing
                    , pinnedOnly   = False
                    , search       = searchVal
                    , sort         = SortTitleAsc
                    , limit        = limitVal
                    , offset       = offsetVal
                    }
                qs :: Text
                qs = buildDocumentListQueryString query
            qs `shouldBe`
                "?status=trashed&tag=%E4%BB%95%E4%BA%8B&folder=work%2Fnotes&include_subfolders=true&q=%E6%A4%9C%E7%B4%A2%20%26%20%E3%83%86%E3%82%B9%E3%83%88&sort=title_asc&limit=20&offset=40"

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
                    { documents     = [sampleSummary]
                    , total         = 1
                    , searchMatches = Map.empty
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
                    (MethodGet, "/api/tags")            -> pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    (MethodGet, "/api/folders")         -> pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                    (MethodGet, "/api/documents/doc-a") -> pure (Right (mkHttpResponse 200 (encodeStrict docA)))
                    (MethodGet, "/api/documents/doc-b") -> pure (Right (mkHttpResponse 200 (encodeStrict docB)))
                    (MethodGet, u) | u == "/api/documents" || "/api/documents?" `Txt.isPrefixOf` u ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary docA, toDocumentSummary docB] 2))))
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
            stDeep.routing.pendingDeepLinkDocId `shouldBe` Nothing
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
            stUnauth.routing.pendingDeepLinkDocId `shouldBe` Just aliceDoc.id
            (stAuthedAlice, _) <- runActionQueue envAlice
                [ UpdateAuthUsername "alice"
                , UpdateAuthPassword "alice-secret-123"
                , SubmitAuthForm
                ]
                stUnauth
            fmap (.id) stAuthedAlice.selectedDocument `shouldBe` Just aliceDoc.id
            stAuthedAlice.routing.pendingDeepLinkDocId `shouldBe` Nothing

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
            stReg.routing.pendingDeepLinkDocId `shouldBe` Nothing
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
            stInvalid.routing.pendingDeepLinkDocId `shouldBe` Nothing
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
                    (MethodGet, "/api/tags")            -> pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    (MethodGet, "/api/folders")         -> pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                    (MethodGet, u) | u == "/api/documents" || "/api/documents?" `Txt.isPrefixOf` u ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary docA, toDocumentSummary docB] 2))))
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
                    (MethodGet, "/api/tags")            -> pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    (MethodGet, "/api/folders")         -> pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                    (MethodGet, "/api/documents/doc-a") -> pure (Right (mkHttpResponse 200 (encodeStrict docA)))
                    (MethodGet, "/api/documents/doc-b") -> pure (Right (mkHttpResponse 200 (encodeStrict docB)))
                    (MethodPost, "/api/documents")      -> pure (Right (mkHttpResponse 201 (encodeStrict docB)))
                    (MethodGet, u) | u == "/api/documents" || "/api/documents?" `Txt.isPrefixOf` u ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary docA, toDocumentSummary docB] 2))))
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
                    { draftStorage = baseEnv.draftStorage { listStoredDrafts = \ _ -> pure (Left "idb failed") }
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
            (sMerged, _) <- runActionQueue envNorm [DraftCenterMergeAct (ConflictMergeSaved 1 docB.id (Right docB))] (mkAuthenticatedStateFor session)
            fmap (.id) sMerged.selectedDocument `shouldBe` Just docB.id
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
                    (MethodGet, "/api/tags")    -> pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    (MethodGet, "/api/folders") -> pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                    (MethodGet, u) | u == "/api/documents" || "/api/documents?" `Txt.isPrefixOf` u ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary subDoc] 1))))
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
            compModel.routing.appBasePath `shouldBe` subBase

            (stInit, _) <- runActionQueue envSub [Initialize] (initialClientState bundledExtensions)
            stInit.routing.appBasePath `shouldBe` subBase
            let htmlSub :: Text
                htmlSub = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stInit (viewClient jaMessages stInit)))
            htmlSub `shouldSatisfy` Txt.isInfixOf "<a href=\"/editor/documents/doc-sub-1\" class=\"tt-doc-select-btn\" draggable=\"false\" >"

            let stAfterLogout :: ClientState
                stAfterLogout = resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing stInit
                stAfterOffline :: ClientState
                stAfterOffline = resetWorkspaceForOfflineCached session.user Nothing stAfterLogout
            stAfterLogout.routing.appBasePath `shouldBe` subBase
            stAfterOffline.routing.appBasePath `shouldBe` subBase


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
                        , checkServiceWorkerUpdate = pure SwUpdateCheckResult { outcome = SwUpdateUpToDate, status = sampleSw }
                        , rebuildAppCache          = pure CacheRebuildResult { outcome = CacheRebuildReloaded, unregisteredCount = 1, deletedCaches = ["tamatsuzura-shell-abc123def456"] }
                        }
                    baseEnv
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

            (sOpened, effOpen) <- runUpdateStep env (VersionInfoAct OpenVersionInfoModal) unauthSt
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
            (sOff, effOff) <- runUpdateStep env (VersionInfoAct OpenVersionInfoModal) offlineSt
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
                env = withEnvDiagnostics
                    SystemDiagnosticsClient
                        { readClientBuildInfo      = pure cliBuild
                        , readServiceWorkerStatus  = pure swBefore
                        , checkServiceWorkerUpdate = pure SwUpdateCheckResult { outcome = SwUpdateAvailable, status = swAfter }
                        , rebuildAppCache          = pure CacheRebuildResult { outcome = CacheRebuildReloaded, unregisteredCount = 1, deletedCaches = ["tamatsuzura-shell-oldcache1234"] }
                        }
                    baseEnv
            authSt <- mkAuthenticatedState
            (sOpen, effOpen) <- runUpdateStep env (VersionInfoAct OpenVersionInfoModal) authSt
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
            (sChecking, effCheck) <- runUpdateStep env (VersionInfoAct TriggerSwUpdateCheck) sLoaded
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
            (sClosed, _) <- runUpdateStep env (VersionInfoAct CloseVersionInfoModal) sChecked
            sClosed.versionInfo.modalOpen `shouldBe` False
            (sAfterStale, _) <- runUpdateStep env (VersionInfoAct (ServerVersionLoadedResult sClosed.authSessionSeq staleSeq (Left (ClientNetworkError "late")))) sClosed
            sAfterStale.versionInfo.serverState `shouldBe` ServerVersionLoaded srvInfo

            -- Auth mismatch on /api/system/version resets workspace safely
            (sOpen2, _) <- runUpdateStep env (VersionInfoAct OpenVersionInfoModal) authSt
            (sReset, _) <- runUpdateStep env (VersionInfoAct (ServerVersionLoadedResult sOpen2.authSessionSeq sOpen2.versionInfo.fetchSeq (Left (ClientAuthMismatch "other-user")))) sOpen2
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
                env = withEnvDiagnostics
                    SystemDiagnosticsClient
                        { readClientBuildInfo      = pure emptyClientBuildInfo
                        , readServiceWorkerStatus  = pure swInit
                        , checkServiceWorkerUpdate = pure SwUpdateCheckResult { outcome = SwUpdateAvailable, status = swNewer }
                        , rebuildAppCache          = pure CacheRebuildResult { outcome = CacheRebuildFailed "cache error", unregisteredCount = 0, deletedCaches = [] }
                        }
                    baseEnv

            -- Opening version modal suppresses editor auto-focus and blocks conflicting modals
            (sOpen, effOpen) <- runUpdateStep env (VersionInfoAct OpenVersionInfoModal) docSt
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
            (sRefreshed, effRef) <- runUpdateStep env (VersionInfoAct RefreshVersionInfo) sErr
            sRefreshed.versionInfo.fetchSeq `shouldBe` prevSeq + 1
            sRefreshed.versionInfo.serverState `shouldBe` ServerVersionLoading
            -- Late diagnostic result after manual SW check completes must not overwrite newer swStatus
            (sChecking, effCheck) <- runUpdateStep env (VersionInfoAct TriggerSwUpdateCheck) sRefreshed
            sChecked <- foldM (\ acc act -> fst <$> runUpdateStep env act acc) sChecking effCheck
            sChecked.versionInfo.swStatus.hasWaitingUpdate `shouldBe` True
            (sAfterLateDiag, _) <- runUpdateStep env (VersionInfoAct (VersionDiagnosticsLoaded sChecked.versionInfo.fetchSeq emptyClientBuildInfo swInit)) sChecked
            sAfterLateDiag.versionInfo.swStatus.hasWaitingUpdate `shouldBe` True
            foldM_ (\ acc act -> fst <$> runUpdateStep env act acc) sRefreshed effRef

            -- HTTP 401 on /api/system/version resets workspace to unauthenticated and closes modal
            (s401, _) <- runUpdateStep env
                (VersionInfoAct (ServerVersionLoadedResult sOpen.authSessionSeq sOpen.versionInfo.fetchSeq (Left (ClientApiError 401 (ApiError ErrUnauthorized "expired" Nothing)))))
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
            (sOffModal, effOffModal) <- runUpdateStep env (VersionInfoAct OpenVersionInfoModal) sOfflineReset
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
            (dirtyDocSt, _) <- runUpdateStep env (UpdateDraftTitle "未保存のタイトル") openedSt
            (sOpen, _) <- runUpdateStep env (VersionInfoAct OpenVersionInfoModal) dirtyDocSt
            (sAsk, _) <- runUpdateStep env (VersionInfoAct RequestRebuildAppCache) sOpen
            sAsk.versionInfo.confirmingCacheRebuild `shouldBe` True
            let confirmHtml :: Text
                confirmHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sAsk (viewClient jaMessages sAsk)))
            confirmHtml `shouldSatisfy` Txt.isInfixOf jaMessages.versionUi.versionRebuildConfirmPrompt
            confirmHtml `shouldSatisfy` Txt.isInfixOf jaMessages.versionUi.versionRebuildUnsavedWarn
            confirmHtml `shouldSatisfy` Txt.isInfixOf jaMessages.versionUi.versionRebuildConfirmAction

            -- Cancel closes confirmation without triggering rebuild
            (sCancelled, _) <- runUpdateStep env (VersionInfoAct CancelRebuildAppCache) sAsk
            sCancelled.versionInfo.confirmingCacheRebuild `shouldBe` False
            readIORef rebuildCallsRef >>= (`shouldBe` 0)

            -- Offline state blocks cache rebuild without invoking JS bridge
            (sAskOff, _) <- runUpdateStep env (VersionInfoAct RequestRebuildAppCache) (sOpen { networkStatus = NetworkOffline })
            (sOffBlocked, effOffBlocked) <- runUpdateStep env (VersionInfoAct ConfirmRebuildAppCache) sAskOff
            effOffBlocked `shouldBe` []
            sOffBlocked.versionInfo.isRebuildingCache `shouldBe` False
            sOffBlocked.versionInfo.cacheRebuildOutcome `shouldBe` Just CacheRebuildOffline
            readIORef rebuildCallsRef >>= (`shouldBe` 0)
            let offHtml :: Text
                offHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sOffBlocked (viewClient jaMessages sOffBlocked)))
            offHtml `shouldSatisfy` Txt.isInfixOf jaMessages.versionUi.versionRebuildOutcomeOffline

            -- Online confirmation flushes pending editor body first, then runs diagnostics.rebuildAppCache
            (sPendingFlush, effPending) <- runUpdateStep env (VersionInfoAct ConfirmRebuildAppCache) (sAsk { hasPendingEditorBody = True })
            readIORef rebuildCallsRef >>= (`shouldBe` 0)
            sRebuilding <- case effPending of
                [PendingBodySynced nextAct mPending] -> do
                    readIORef pendingFlushCallsRef >>= (`shouldBe` 1)
                    (sFlushed, effAfterFlush) <- runUpdateStep env (PendingBodySynced nextAct mPending) sPendingFlush
                    sFlushed.versionInfo.isRebuildingCache `shouldBe` True
                    sFlushed.versionInfo.confirmingCacheRebuild `shouldBe` False
                    (sCloseBlocked, _) <- runUpdateStep env (VersionInfoAct CloseVersionInfoModal) sFlushed
                    sCloseBlocked.versionInfo.modalOpen `shouldBe` True
                    (sReopenBlocked, _) <- runUpdateStep env (VersionInfoAct OpenVersionInfoModal) sFlushed
                    sReopenBlocked.versionInfo.isRebuildingCache `shouldBe` True
                    sReopenBlocked.versionInfo.fetchSeq `shouldBe` sFlushed.versionInfo.fetchSeq
                    (sPopBlocked, _) <- runUpdateStep env (BrowserPopState "/") sFlushed
                    sPopBlocked.versionInfo.modalOpen `shouldBe` True
                    sPopBlocked.versionInfo.isRebuildingCache `shouldBe` True
                    (sAccBlocked, _) <- runUpdateStep env (AccountSettingsAct ToggleAccountSettings) sFlushed
                    sAccBlocked.versionInfo.modalOpen `shouldBe` True
                    sAccBlocked.accountSettings.accountModalOpen `shouldBe` False
                    foldM (\ acc act -> fst <$> runUpdateStep env act acc) sFlushed effAfterFlush
                other -> do
                    expectationFailure ("Expected PendingBodySynced before cache rebuild, got: " <> show other)
                    pure sPendingFlush
            readIORef rebuildCallsRef >>= (`shouldBe` 1)
            sRebuilding.versionInfo.isRebuildingCache `shouldBe` False
            sRebuilding.versionInfo.cacheRebuildOutcome `shouldBe` Just CacheRebuildReloaded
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
            sFailed.versionInfo.cacheRebuildOutcome `shouldBe` Just (CacheRebuildFailed "QuotaDenied")
            let failedHtml :: Text
                failedHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sFailed (viewClient jaMessages sFailed)))
            failedHtml `shouldSatisfy` Txt.isInfixOf "QuotaDenied"

            let staleSeq :: Int
                staleSeq = sFailed.versionInfo.fetchSeq
            (sClosed, _) <- runUpdateStep env (VersionInfoAct CloseVersionInfoModal) sFailed
            sClosed.versionInfo.modalOpen `shouldBe` False
            (sAfterStale, _) <- runUpdateStep env (VersionInfoAct (AppCacheRebuildCompleted staleSeq (CacheRebuildResult CacheRebuildReloaded 1 []))) sClosed
            sAfterStale.versionInfo.cacheRebuildOutcome `shouldBe` Just (CacheRebuildFailed "QuotaDenied")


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
                baseOffline = (initialClientState bundledExtensions)
                    { authState = AuthOfflineCached sessionAlice.user
                    }

            -- 1) Unauthenticated states always use default appTitle even if a document were selected
            computeBrowserTitle jaMessages (initialClientState bundledExtensions)
                `shouldBe` "TamaTsuzura"
            computeBrowserTitle jaMessages
                (initialClientState bundledExtensions)
                    { authState        = AuthUnauthenticated emptyAuthFormState
                    , selectedDocument = Just titledDoc
                    , mobilePane       = PaneEditor
                    }
                `shouldBe` "TamaTsuzura"

            -- 2) Authenticated without selected document uses default appTitle
            computeBrowserTitle jaMessages baseAuthed `shouldBe` "TamaTsuzura"

            -- 3) Authenticated / offline-cached with clean titled or untitled document
            computeBrowserTitle jaMessages baseAuthed { selectedDocument = Just titledDoc, mobilePane = PaneEditor }
                `shouldBe` "銀河鉄道の夜 - TamaTsuzura"
            computeBrowserTitle jaMessages baseOffline { selectedDocument = Just titledDoc, mobilePane = PaneEditor }
                `shouldBe` "銀河鉄道の夜 - TamaTsuzura"
            computeBrowserTitle jaMessages baseAuthed { selectedDocument = Just untitledDoc, mobilePane = PaneEditor }
                `shouldBe` "無題 - TamaTsuzura"

            -- 4) Dirty flags prefix with "* " while keeping saved DocumentTitle (ignoring unsaved draft.titleInput)
            let draftEdited :: EditorDraft
                draftEdited = withDraftTitle "保存前の下書きタイトル" (draftFromDocument titledDoc)
            computeBrowserTitle jaMessages baseAuthed
                { selectedDocument = Just titledDoc
                , mobilePane       = PaneEditor
                , draft            = draftEdited
                , draftMetaDirty   = True
                }
                `shouldBe` "* 銀河鉄道の夜 - TamaTsuzura"
            computeBrowserTitle jaMessages baseAuthed
                { selectedDocument = Just titledDoc
                , mobilePane       = PaneEditor
                , draftBodyDirty   = True
                }
                `shouldBe` "* 銀河鉄道の夜 - TamaTsuzura"
            computeBrowserTitle jaMessages baseAuthed
                { selectedDocument     = Just untitledDoc
                , mobilePane           = PaneEditor
                , hasPendingEditorBody = True
                }
                `shouldBe` "* 無題 - TamaTsuzura"

            -- 5) Trashed documents show saved title without dirty indicator
            computeBrowserTitle jaMessages baseAuthed
                { selectedDocument = Just trashedDoc
                , mobilePane       = PaneEditor
                , draftBodyDirty   = True
                }
                `shouldBe` "銀河鉄道の夜 - TamaTsuzura"

            -- 6) Narrow mobile list pane reverts to appTitle; narrow editor pane & desktop keep document title
            computeBrowserTitle jaMessages baseAuthed
                { selectedDocument = Just titledDoc
                , isNarrowViewport = True
                , mobilePane       = PaneList
                }
                `shouldBe` "TamaTsuzura"
            computeBrowserTitle jaMessages baseAuthed
                { selectedDocument = Just titledDoc
                , isNarrowViewport = True
                , mobilePane       = PaneEditor
                }
                `shouldBe` "銀河鉄道の夜 - TamaTsuzura"
            computeBrowserTitle jaMessages baseAuthed
                { selectedDocument = Just titledDoc
                , isNarrowViewport = False
                , mobilePane       = PaneList
                }
                `shouldBe` "銀河鉄道の夜 - TamaTsuzura"

            -- 7) Respects custom UiMessages catalog labels
            let customMsgs :: UiMessages
                customMsgs = jaMessages { appTitle = "MyEditor", untitledDocument = "Untitled" }
            computeBrowserTitle customMsgs baseAuthed `shouldBe` "MyEditor"
            computeBrowserTitle customMsgs baseAuthed { selectedDocument = Just untitledDoc, mobilePane = PaneEditor }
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
                stOpening = stAuthed { openingDocumentId = Just docInitial.id }
            (stOpened, _) <- runUpdateStep env (DocumentLoaded stOpening.authSessionSeq docInitial.id (Right docInitial)) stOpening
            stOpened.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "保存済みタイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn` ["保存済みタイトル - TamaTsuzura"]

            -- 2) Unrelated UI action does not emit a duplicate setDocumentTitle call
            (stToggled, _) <- runUpdateStep env ToggleDisplaySettings stOpened
            readIORef titleLogRef `shouldReturn` ["保存済みタイトル - TamaTsuzura"]

            -- 3) Editing title input adds "* " while keeping saved title; further typing does not duplicate calls
            (stTitleDirty1, _) <- runUpdateStep env (UpdateDraftTitle "入力中の新タイトル") stToggled
            (stTitleDirty2, _) <- runUpdateStep env (UpdateDraftTitle "入力中の新タイトル2") stTitleDirty1
            stTitleDirty2.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "* 保存済みタイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn`
                [ "保存済みタイトル - TamaTsuzura"
                , "* 保存済みタイトル - TamaTsuzura"
                ]

            -- 4) Reverting title input back to saved title clears "* "
            (stReverted, _) <- runUpdateStep env (UpdateDraftTitle "保存済みタイトル") stTitleDirty2
            stReverted.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "保存済みタイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn`
                [ "保存済みタイトル - TamaTsuzura"
                , "* 保存済みタイトル - TamaTsuzura"
                , "保存済みタイトル - TamaTsuzura"
                ]

            -- 5) Immediate editor dirty hint (EvtBodyDirty) prefixes "* " before body debounce completes
            (stBodyPending, _) <- runUpdateStep
                env
                (EditorEventReceived (EvtBodyDirty emptyEditorStats (Just (toText docInitial.id)) (Just stReverted.editorSyncVersion)))
                stReverted
            stBodyPending.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "* 保存済みタイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn`
                [ "保存済みタイトル - TamaTsuzura"
                , "* 保存済みタイトル - TamaTsuzura"
                , "保存済みタイトル - TamaTsuzura"
                , "* 保存済みタイトル - TamaTsuzura"
                ]

            -- 6) Online save completion updates to the newly saved title and removes "* "
            let stBeforeSave :: ClientState
                stBeforeSave = stTitleDirty2
                    { savingDocument     = Just (docInitial.id, draftFromDocument docSaved)
                    , savingBaseDocument = Just docInitial
                    , draft              = draftFromDocument docSaved
                    }
            writeIORef titleLogRef []
            (stSaved, _) <- runUpdateStep env (DocumentSaved stBeforeSave.authSessionSeq docInitial.id (Right docSaved)) stBeforeSave
            stSaved.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "確定後の新タイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn` ["確定後の新タイトル - TamaTsuzura"]

            -- 7) Offline save updates selectedDocument title and clears "* "
            writeIORef titleLogRef []
            let stOfflineEditing :: ClientState
                stOfflineEditing = stSaved { networkStatus = NetworkOffline }
            (stOfflineDirty, _) <- runUpdateStep env (UpdateDraftTitle "オフライン保存タイトル") stOfflineEditing
            readIORef titleLogRef `shouldReturn` ["* 確定後の新タイトル - TamaTsuzura"]
            (stOfflineSaved, _) <- runActionQueue env [SaveCurrentDocument] stOfflineDirty
            stOfflineSaved.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "オフライン保存タイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn`
                [ "* 確定後の新タイトル - TamaTsuzura"
                , "オフライン保存タイトル - TamaTsuzura"
                ]

            -- 8) Multi-tab document reload updates tab title to remote renamed title
            writeIORef titleLogRef []
            (stTabReloaded, _) <- runUpdateStep
                env
                (TabDocReloaded stSaved.authSessionSeq docInitial.id False (Right docRenamed))
                stSaved
            stTabReloaded.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "別タブ更新タイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn` ["別タブ更新タイトル - TamaTsuzura"]

            -- 9) Revision restore updates tab title to restored revision's title
            writeIORef titleLogRef []
            let stRestoring :: ClientState
                stRestoring = stTabReloaded { restoringRevisionDoc = Just docInitial.id }
            (stRestored, _) <- runUpdateStep
                env
                (RevisionDiffAct (RevisionRestored stRestoring.authSessionSeq docInitial.id (Right docRestored)))
                stRestoring
            stRestored.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "復元版タイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn` ["復元版タイトル - TamaTsuzura"]

            -- 10) Narrow mobile ReturnToList reverts to "TamaTsuzura"; popstate / desktop resize restores document title
            writeIORef titleLogRef []
            let stNarrow :: ClientState
                stNarrow = stRestored { isNarrowViewport = True, mobilePane = PaneEditor }
            (stNarrowList, _) <- runUpdateStep env ReturnToList stNarrow
            stNarrowList.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "TamaTsuzura"
            (stNarrowBack, _) <- runUpdateStep env (BrowserPopState ("/documents/" <> toText docInitial.id)) stNarrowList
            stNarrowBack.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "復元版タイトル - TamaTsuzura"
            (stNarrowListAgain, _) <- runUpdateStep env ReturnToList stNarrowBack
            (stWidened, _) <- runUpdateStep env (ViewportNarrowChanged False) stNarrowListAgain
            stWidened.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "復元版タイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn`
                [ "TamaTsuzura"
                , "復元版タイトル - TamaTsuzura"
                , "TamaTsuzura"
                , "復元版タイトル - TamaTsuzura"
                ]

            -- 11) Creating an untitled document sets "無題 - TamaTsuzura"
            writeIORef titleLogRef []
            let stCreating :: ClientState
                stCreating = stWidened { isCreatingDocument = True }
            (stCreated, _) <- runUpdateStep env (DocumentCreated stCreating.authSessionSeq (Right docUntitled)) stCreating
            stCreated.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "無題 - TamaTsuzura"
            readIORef titleLogRef `shouldReturn` ["無題 - TamaTsuzura"]

            -- 12) Logging out reverts document.title to "TamaTsuzura"
            writeIORef titleLogRef []
            (stLoggedOut, _) <- runUpdateStep env (LoggedOut stCreated.authSessionSeq (Right ())) stCreated
            stLoggedOut.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "TamaTsuzura"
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

            -- 1) Boot (AuthChecking -> AuthUnauthenticated / AuthAuthenticated with no doc) emits "TamaTsuzura" once with no duplicates
            let stInit :: ClientState
                stInit = initialClientState bundledExtensions
            (stInitialized, _) <- runUpdateStep env Initialize stInit
            stInitialized.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "TamaTsuzura"
            readIORef titleLogRef `shouldReturn` ["TamaTsuzura"]

            (stUnauth, _) <- runUpdateStep env (AuthSessionChecked stInitialized.authSessionSeq (Left (ClientHttpError 401 "Unauthorized"))) stInitialized
            stUnauth.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "TamaTsuzura"
            (stAuthedBoot, _) <- runUpdateStep env (AuthSessionChecked stUnauth.authSessionSeq (Right sessionAlice)) stUnauth
            stAuthedBoot.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "TamaTsuzura"
            readIORef titleLogRef `shouldReturn` ["TamaTsuzura"]

            -- 2) Pending body flush (hasPendingEditorBody && requiresPendingBodyFlush) avoids duplicate writes and clears "*" on reverted PendingBodySynced
            let stOpening :: ClientState
                stOpening = stAuthedBoot { openingDocumentId = Just docBase.id }
            (stOpened, _) <- runUpdateStep env (DocumentLoaded stOpening.authSessionSeq docBase.id (Right docBase)) stOpening
            (stPending, _) <- runUpdateStep
                env
                (EditorEventReceived (EvtBodyDirty emptyEditorStats (Just (toText docBase.id)) (Just stOpened.editorSyncVersion)))
                stOpened
            stPending.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "* 元の文書 - TamaTsuzura"

            writeIORef titleLogRef []
            writeIORef pendingRef (Just (PendingEditorBody (toText docBase.body) emptyEditorStats (Just (toText docBase.id)) (Just stPending.editorSyncVersion)))
            (stFlushStep, flushActions) <- runUpdateStep env ToggleStatsPopover stPending
            readIORef titleLogRef `shouldReturn` []
            case flushActions of
                [PendingBodySynced ToggleStatsPopover mPendingBody] -> do
                    (stFlushed, _) <- runUpdateStep env (PendingBodySynced ToggleStatsPopover mPendingBody) stFlushStep
                    stFlushed.hasPendingEditorBody `shouldBe` False
                    stFlushed.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "元の文書 - TamaTsuzura"
                    readIORef titleLogRef `shouldReturn` ["元の文書 - TamaTsuzura"]
                other ->
                    expectationFailure ("Expected single PendingBodySynced action, got " <> show (length other) <> " actions")

            -- 3) Recursive dispatch via ExecutePaletteAppCommand emits no duplicate write and updates once when offline saving
            writeIORef titleLogRef []
            (stPaletteTheme, _) <- runActionQueue env [ExecutePaletteAppCommand AppCmdCycleTheme] stOpened
            stPaletteTheme.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "元の文書 - TamaTsuzura"
            readIORef titleLogRef `shouldReturn` []

            let stOfflinePalette :: ClientState
                stOfflinePalette = stOpened { networkStatus = NetworkOffline }
            (stOfflineDirty, _) <- runUpdateStep env (UpdateDraftTitle "パレット保存タイトル") stOfflinePalette
            writeIORef titleLogRef []
            (stPaletteSaved, _) <- runActionQueue env [ExecutePaletteAppCommand AppCmdSaveDocument] stOfflineDirty
            stPaletteSaved.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "パレット保存タイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn` ["パレット保存タイトル - TamaTsuzura"]

            -- 4) 3-way merge save (ConflictMergeSaved) updates tab title to merged title and clears "*"
            writeIORef titleLogRef []
            (stMergeSaved, _) <- runUpdateStep env (DraftCenterMergeAct (ConflictMergeSaved stOfflineDirty.authSessionSeq docBase.id (Right docMerged))) stOfflineDirty
            stMergeSaved.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "マージ後タイトル - TamaTsuzura"
            readIORef titleLogRef `shouldReturn` ["マージ後タイトル - TamaTsuzura"]

            -- 5) Soft delete clears selection -> "TamaTsuzura"; opening trashed doc shows title without "*"; permanent delete reverts to "TamaTsuzura"
            writeIORef titleLogRef []
            (stSoftDeleted, _) <- runUpdateStep env (DocumentSoftDeleted stMergeSaved.authSessionSeq docMerged.id (Right docTrashed)) stMergeSaved
            stSoftDeleted.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "TamaTsuzura"
            let stOpenTrashed :: ClientState
                stOpenTrashed = stSoftDeleted { openingDocumentId = Just docTrashed.id }
            (stTrashedOpened, _) <- runUpdateStep env (DocumentLoaded stOpenTrashed.authSessionSeq docTrashed.id (Right docTrashed)) stOpenTrashed
            stTrashedOpened.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "マージ後タイトル - TamaTsuzura"
            (stPermDeleted, _) <- runUpdateStep env (DocumentPermanentlyDeleted stTrashedOpened.authSessionSeq docTrashed.id (Right ())) stTrashedOpened
            stPermDeleted.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "TamaTsuzura"
            readIORef titleLogRef `shouldReturn`
                [ "TamaTsuzura"
                , "マージ後タイトル - TamaTsuzura"
                , "TamaTsuzura"
                ]

            -- 6) 401 session expiry while a document is open reverts tab title to "TamaTsuzura"
            writeIORef titleLogRef []
            let stExpiredOpening :: ClientState
                stExpiredOpening = stMergeSaved { openingDocumentId = Just docMerged.id }
            (stExpired, _) <- runUpdateStep env (DocumentLoaded stExpiredOpening.authSessionSeq docMerged.id (Left (ClientHttpError 401 "Unauthorized"))) stExpiredOpening
            stExpired.bridgeSync.lastSyncedDocumentTitle `shouldBe` Just "TamaTsuzura"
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
                    , ShareAct ShareActOpenModal
                    , ShareAct ShareActCloseModal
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
                    [ VersionInfoAct (ServerVersionLoadedResult 1 1 (Left err401))
                    , BackupZipAct (BulkExportPageLoaded 1 1 [] (Left err401))
                    , BackupZipAct (BulkExportFinished 1 (Left err401))
                    , BackupZipAct (ZipExportFinished 1 1 (Left err401))
                    , BackupZipAct (BackupRestoreItemCompleted 1 1 1 0 0 0 Nothing [] (Left err401))
                    , BackupZipAct (ZipRestoreItemCompleted 1 1 1 1 0 0 0 Nothing [] (Left err401))
                    , AccountSettingsAct (AccountProfileUpdated 1 (Left err401))
                    , AccountSettingsAct (StorageUsageLoaded 1 sampleUtcTime (Left err401))
                    , AccountSettingsAct (AccountDeleted 1 (Right ()))
                    , AccountSettingsAct (LocalCacheCleared 1 (Right ()))
                    , RevisionDiffAct (RevisionListLoaded 1 1 sampleDocId False (Left err401))
                    , DraftCenterMergeAct (ConflictMergeLoaded 1 1 sampleDocId (Left err401) (Left err401))
                    , ShareAct (ShareActStatusLoaded 1 1 sampleDocId (Left err401))
                    , ShareAct (ShareActSaved 1 1 sampleDocId False (Left err401))
                    , ShareAct (ShareActDeleted 1 1 sampleDocId (Left err401))
                    , ShareAct ShareActPublicExit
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
            requiresPendingBodyFlush (TemplateAct TplActFillFromCurrentDoc) `shouldBe` True
            requiresPendingBodyFlush (TemplateAct TplActOpenModal) `shouldBe` False
            shouldCloseOverflowMenus (AccountSettingsAct ToggleAccountSettings) `shouldBe` True
            shouldCloseOverflowMenus (AccountSettingsAct RefreshStorageUsage) `shouldBe` False
            shouldCloseOverflowMenus (MacroAct OpenMacroManagerModal) `shouldBe` True
            shouldCloseOverflowMenus (MacroAct CloseMacroManagerModal) `shouldBe` False
            shouldCloseOverflowMenus (ShareAct ShareActOpenModal) `shouldBe` True
            shouldCloseOverflowMenus (ShareAct ShareActCloseModal) `shouldBe` False
            shouldCloseOverflowMenus (TemplateAct TplActOpenModal) `shouldBe` True
            shouldCloseOverflowMenus (TemplateAct TplActCloseModal) `shouldBe` False

            -- Password inputs in AccountSettingsAction are redacted in Show output
            let shownPw :: String
                shownPw = show (AccountSettingsAct (InputCurrentPassword "my-secret-pw"))
            shownPw `shouldContain` "<redacted>"
            Txt.pack shownPw `shouldNotSatisfy` Txt.isInfixOf "my-secret-pw"
            show (AccountSettingsAct (InputNewPassword "p1")) `shouldContain` "<redacted>"
            show (AccountSettingsAct (InputNewPasswordConfirm "p2")) `shouldContain` "<redacted>"
            show (AccountSettingsAct (InputDeleteAccountPassword "p3")) `shouldContain` "<redacted>"

        it "resets domain sub-states (including cachedPreviewFormat) via workspace reset helpers while preserving bootstrap routing and catalog" $ do
            deepLinkDocId <- expectRight (mkDocumentId "doc-m72-deeplink")
            let st0 :: ClientState
                st0 = initialClientState bundledExtensions
                stDirty :: ClientState
                stDirty = st0
                    { previewCache = st0.previewCache
                        { hasCachedPreview    = True
                        , cachedPreviewFormat = FormatPlainText
                        , cachedPreviewSource = "plain body"
                        }
                    , routing = st0.routing
                        { pendingDeepLinkDocId = Just deepLinkDocId
                        , openingHistoryMode   = Just HistoryPush
                        , openingFromDeepLink  = True
                        , pendingRouteError    = Just "stale route err"
                        }
                    }
                stReset :: ClientState
                stReset = resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing stDirty
                rtReset :: RoutingState
                rtReset = resetRoutingTransientState stDirty.routing
            -- Direct sub-state reset helpers advance generation counters and clear transient fields
            (resetPreviewCacheState stDirty.previewCache).cachedPreviewFormat `shouldBe` FormatMarkdown
            (resetBulkExportState stDirty.bulkExport).bulkExportSeq `shouldBe` stDirty.bulkExport.bulkExportSeq + 1
            (resetBulkTrashState stDirty.bulkTrash).bulkTrashSeq `shouldBe` stDirty.bulkTrash.bulkTrashSeq + 1
            (resetDraftCenterState stDirty.draftCenter).idleAutoSaveSeq `shouldBe` stDirty.draftCenter.idleAutoSaveSeq + 1
            (resetWritingStatsState stDirty.writingStats).writingStatsDebounceSeq `shouldBe` stDirty.writingStats.writingStatsDebounceSeq + 1
            (resetPrefsSyncState stDirty.prefsSync).userPrefsMutationSeq `shouldBe` stDirty.prefsSync.userPrefsMutationSeq + 1
            (resetQuickPaletteState stDirty.quickPalette).quickSwitcherReqSeq `shouldBe` stDirty.quickPalette.quickSwitcherReqSeq + 1
            (resetQuickPaletteState stDirty.quickPalette).quickSwitcherDebSeq `shouldBe` stDirty.quickPalette.quickSwitcherDebSeq + 1
            (resetExtensionRuntimeState stDirty.extRuntime).extensionCatalog `shouldBe` stDirty.extRuntime.extensionCatalog
            rtReset.pendingDeepLinkDocId `shouldBe` Just deepLinkDocId
            rtReset.openingHistoryMode `shouldBe` Nothing
            rtReset.openingFromDeepLink `shouldBe` False
            rtReset.pendingRouteError `shouldBe` Nothing
            -- Workspace reset actually invokes resetPreviewCacheState (clearing cachedPreviewFormat) and preserves routing/catalog
            stReset.previewCache.previewDebounceSeq `shouldBe` stDirty.previewCache.previewDebounceSeq + 1
            stReset.previewCache.hasCachedPreview `shouldBe` False
            stReset.previewCache.cachedPreviewFormat `shouldBe` FormatMarkdown
            stReset.previewCache.cachedPreviewSource `shouldBe` ""
            stReset.bulkExport.bulkExportSeq `shouldBe` stDirty.bulkExport.bulkExportSeq + 1
            stReset.bulkTrash.bulkTrashSeq `shouldBe` stDirty.bulkTrash.bulkTrashSeq + 1
            stReset.draftCenter.idleAutoSaveSeq `shouldBe` stDirty.draftCenter.idleAutoSaveSeq + 1
            stReset.writingStats.writingStatsDebounceSeq `shouldBe` stDirty.writingStats.writingStatsDebounceSeq + 1
            stReset.prefsSync.userPrefsMutationSeq `shouldBe` stDirty.prefsSync.userPrefsMutationSeq + 1
            stReset.quickPalette.quickSwitcherReqSeq `shouldBe` stDirty.quickPalette.quickSwitcherReqSeq + 1
            stReset.quickPalette.quickSwitcherDebSeq `shouldBe` stDirty.quickPalette.quickSwitcherDebSeq + 1
            stReset.routing.pendingDeepLinkDocId `shouldBe` Just deepLinkDocId
            stReset.routing.openingHistoryMode `shouldBe` Nothing
            stReset.routing.openingFromDeepLink `shouldBe` False
            stReset.routing.pendingRouteError `shouldBe` Nothing
            stReset.lastError `shouldBe` Just "stale route err"
            stReset.extRuntime.extensionCatalog `shouldBe` stDirty.extRuntime.extensionCatalog
            stReset.extRuntime.extensionsPanelOpen `shouldBe` False

